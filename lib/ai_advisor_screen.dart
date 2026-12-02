import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'controllers/farm_profile_controller.dart';
import 'controllers/pi_controller.dart';
import 'services/openrouter_service.dart';

const _aiGreen = Color(0xFF173D30);
const _aiInk = Color(0xFF20372E);
const _aiMuted = Color(0xFF6A786F);
const _aiLine = Color(0xFFE4EAE2);

/// Builds only conservative, farmer-entered context for an explicit opt-in.
/// Invalid or placeholder-looking values are left out rather than guessed.
String buildSafeAiFieldContext(
    FarmField field, List<SoilTestRecord> soilTests) {
  final lines = <String>[];
  final name = _safeShortLabel(field.name);
  final crop = _safeShortLabel(field.crop);
  final location = _safeShortLabel(field.location);
  final area = _safeArea(field.areaAcres);
  if (name != null) lines.add('Field: $name');
  if (crop != null) lines.add('Crop: $crop');
  if (area != null) lines.add('Area: $area acres');
  if (location != null) lines.add('Location: $location');

  final tests = soilTests
      .where((item) => item.fieldId == field.id)
      .take(3)
      .map(_safeSoilTest)
      .whereType<String>();
  final safeTests = tests.toList(growable: false);
  if (safeTests.isNotEmpty) {
    lines.add('Recent soil tests (entered by farmer):');
    lines.addAll(safeTests);
  }
  return lines.join('\n');
}

String? _safeShortLabel(String raw) {
  final value = raw.trim();
  if (value.length < 2 || value.length > 80) return null;
  if (!RegExp(r"^[\p{L}\p{N}][\p{L}\p{N} .,'()/&-]*$", unicode: true)
      .hasMatch(value)) return null;
  // Very short consonant-only labels are commonly placeholders or typos.
  if (value.length <= 4 && !RegExp(r'[AEIOUaeiou]').hasMatch(value))
    return null;
  if (RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(value)) return null;
  return value;
}

String? _safeArea(String raw) {
  final value = raw.trim();
  final acres = double.tryParse(value);
  if (value.isEmpty ||
      acres == null ||
      !acres.isFinite ||
      acres <= 0 ||
      acres > 100000) {
    return null;
  }
  return value;
}

String? _safeSoilTest(SoilTestRecord test) {
  double? valid(String raw, double min, double max) {
    final value = double.tryParse(raw.trim());
    return value != null && value.isFinite && value >= min && value <= max
        ? value
        : null;
  }

  final ph = valid(test.ph, 0, 14);
  final moisture = valid(test.moisturePercent, 0, 100);
  final depth = valid(test.depthCm, 0, 500);
  if (ph == null && moisture == null && depth == null) return null;
  return 'pH ${ph?.toString() ?? 'not entered'}; moisture ${moisture?.toString() ?? 'not entered'}%; depth ${depth?.toString() ?? 'not entered'} cm';
}

class AiAdvisorScreen extends StatefulWidget {
  const AiAdvisorScreen({required this.profile, this.controller, super.key});
  final FarmProfileController profile;
  final PiController? controller;
  @override
  State<AiAdvisorScreen> createState() => _AiAdvisorScreenState();
}

class _AiAdvisorScreenState extends State<AiAdvisorScreen> {
  final OpenRouterChatService _service = OpenRouterChatService();
  final OpenRouterOAuthService _oauth = OpenRouterOAuthService();
  final _prompt = TextEditingController();
  final _scroll = ScrollController();
  String? _openRouterKey;
  String? _error;
  bool _loading = true;
  bool _connecting = false;
  bool _sending = false;
  bool _shareFieldContext = false;
  String? _attachedImageBase64;
  Uint8List? _attachedImageBytes;
  String? _attachedImageTitle;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final key = await widget.profile.readOpenRouterApiKey();
    if (!mounted) return;
    setState(() {
      _openRouterKey = key;
      _loading = false;
    });
  }

  bool get _ready => _openRouterKey?.isNotEmpty == true;

  @override
  void dispose() {
    _oauth.cancel();
    _prompt.dispose();
    _scroll.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _connectOpenRouter() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final key = await _oauth.connect();
      await widget.profile.saveOpenRouterApiKey(key);
      if (!mounted) return;
      setState(() => _openRouterKey = key);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('AI is connected.')));
    } catch (error) {
      if (mounted)
        setState(() => _error =
            error.toString().replaceFirst('OpenRouterException: ', ''));
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _cancelOpenRouterSignIn() => _oauth.cancel();

  Future<void> _disconnectOpenRouter() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disconnect AI?'),
        content: const Text('This removes the saved sign-in from this phone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep connected')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Disconnect')),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.profile.saveOpenRouterApiKey('');
    if (mounted)
      setState(() {
        _openRouterKey = null;
        _error = null;
      });
  }

  Future<void> _showOpenRouterKeyDialog() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect with a key'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Paste key here'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save securely')),
        ],
      ),
    );
    final key = value?.trim();
    controller.dispose();
    if (key == null || key.isEmpty) return;
    try {
      await widget.profile.saveOpenRouterApiKey(key);
      if (!mounted) return;
      setState(() {
        _openRouterKey = key;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved securely on this phone.')));
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Could not save securely. Try again.');
    }
  }

  Future<void> _showAttachmentDialog() async {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final piEndpoint = widget.controller?.endpoint;
        final scannerUri =
            piEndpoint != null ? Uri.parse('$piEndpoint/ai') : null;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'फ़ोटो या कैमरा जोड़ें (Add Photo / Scanner)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _aiInk,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'फ़ोन कैमरा से लाइव स्कैन करें या फ़ील्ड कैमरा का ताज़ा फ़्रेम जोड़ें:',
                  style: TextStyle(fontSize: 12, color: _aiMuted),
                ),
                const SizedBox(height: 14),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F0D8),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.camera_alt_rounded, color: _aiGreen),
                  ),
                  title: const Text(
                    'फ़ोन कैमरा और गैलरी AI स्कैनर खोलें',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Live Photo/Video AI Scanner (फसल रोग, कीट, जानवर व पक्षी पहचानें)',
                    style: TextStyle(fontSize: 11),
                  ),
                  onTap: scannerUri == null
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          if (await canLaunchUrl(scannerUri)) {
                            await launchUrl(scannerUri,
                                mode: LaunchMode.externalApplication);
                          } else {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text('Could not open $scannerUri')),
                              );
                            }
                          }
                        },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F4EC),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.videocam_outlined, color: _aiGreen),
                  ),
                  title: const Text(
                    'फ़ील्ड कैमरा का वर्तमान फ़्रेम जोड़ें',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Use current farm camera live view frame',
                    style: TextStyle(fontSize: 11),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _attachFieldCameraFrame();
                  },
                ),
                if (_attachedImageBase64 != null)
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.delete_outline, color: Colors.red),
                    ),
                    title: const Text(
                      'संलग्न फ़ोटो हटाएँ (Remove Photo)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Colors.red,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() {
                        _attachedImageBase64 = null;
                        _attachedImageBytes = null;
                        _attachedImageTitle = null;
                      });
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _attachFieldCameraFrame() async {
    if (widget.controller == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Controller not available.')),
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      Uint8List? frame = widget.controller!.cameraFrame;
      frame ??= await widget.controller!.fetchCameraSnapshotBytes();
      final b64 = base64Encode(frame);
      if (mounted) {
        setState(() {
          _attachedImageBase64 = b64;
          _attachedImageBytes = frame;
          _attachedImageTitle =
              'Farm Camera Frame (${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')})';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Farm camera frame attached.')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not fetch camera frame: $e');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send() async {
    final text = _prompt.text.trim();
    final hasImage = _attachedImageBase64 != null;
    if ((text.isEmpty && !hasImage) || _sending || _connecting) return;

    final imageB64ToSend = _attachedImageBase64;
    final userPromptText = text.isNotEmpty
        ? text
        : (hasImage
            ? 'इस तस्वीर की जाँच करें (फसल, कीट, जानवर या पक्षी)'
            : '');

    final usePiVision = hasImage && (widget.controller?.connected ?? false);

    if (!usePiVision && !_ready) {
      await _connectOpenRouter();
      if (!_ready) return;
    }

    setState(() {
      _sending = true;
      _error = null;
      _attachedImageBase64 = null;
      _attachedImageBytes = null;
      _attachedImageTitle = null;
    });
    _prompt.clear();

    try {
      await widget.profile.addChatMessage(LocalChatMessage(
        id: 'chat-${DateTime.now().microsecondsSinceEpoch}',
        text: userPromptText,
        imageBase64: imageB64ToSend,
        isUser: true,
        createdAt: DateTime.now(),
      ));

      String answer;
      if (usePiVision) {
        final res = await widget.controller!.detectOrReadImage(
          imageBase64: imageB64ToSend,
          prompt: userPromptText,
          autoDeter: true,
          language: 'hi',
        );
        final readingHi = (res['reading_hi'] as String?)?.trim();
        final readingEn = (res['reading_en'] as String?)?.trim();
        final status = (res['crop_status'] as String?)?.trim();
        final autoAction = res['automated_action'] as Map<String, dynamic>?;
        final detections = res['detections'] as List<dynamic>?;

        final buffer = StringBuffer();
        if (readingHi != null && readingHi.isNotEmpty) {
          buffer.writeln(readingHi);
        } else if (readingEn != null && readingEn.isNotEmpty) {
          buffer.writeln(readingEn);
        } else {
          buffer.writeln('AI विश्लेषण पूरा हुआ।');
        }

        if (status != null && status.isNotEmpty) {
          buffer.writeln('\n🌱 फसल स्थिति: $status');
        }

        if (autoAction != null && autoAction['triggered'] == true) {
          final snd = autoAction['sound_id'] ?? 'sound';
          buffer.writeln('🛡️ स्वचालित सुरक्षा: $snd स्पीकर पर बजाया गया!');
        }

        if (detections != null && detections.isNotEmpty) {
          final detLabels = detections
              .map((d) => d is Map ? (d['label'] ?? d['category']) : null)
              .whereType<String>()
              .take(4)
              .join(', ');
          if (detLabels.isNotEmpty) {
            buffer.writeln('🔍 पहचाने गए: $detLabels');
          }
        }

        answer = buffer.toString().trim();
      } else {
        final contextText = _shareFieldContext
            ? buildSafeAiFieldContext(
                widget.profile.profile.activeField, widget.profile.soilTests)
            : null;
        final recent = widget.profile.chatMessages
            .map((message) =>
                OpenRouterChatTurn(text: message.text, isUser: message.isUser))
            .toList(growable: false);
        answer = await _service.sendMessage(
            apiKey: _openRouterKey ?? '',
            conversation: recent,
            fieldContext: contextText);
      }

      await widget.profile.addChatMessage(LocalChatMessage(
          id: 'chat-${DateTime.now().microsecondsSinceEpoch}',
          text: answer,
          isUser: false,
          createdAt: DateTime.now()));
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('OpenRouterException: ', ''));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (_scroll.hasClients) {
          await _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut);
        }
      }
    }
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear recent chat?'),
        content: const Text('This deletes the saved chat from this phone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear chat')),
        ],
      ),
    );
    if (confirmed == true) await widget.profile.clearChatHistory();
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.profile.chatMessages;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _aiLine),
                borderRadius: BorderRadius.circular(17)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.auto_awesome, color: _aiGreen),
                SizedBox(width: 8),
                Expanded(
                    child: Text('Farm advice',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, color: _aiInk)))
              ]),
              const SizedBox(height: 6),
              const Text('Ask a farming question in your own words.',
                  style: TextStyle(fontSize: 12, color: _aiMuted)),
              Material(
                color: Colors.transparent,
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  initiallyExpanded: false,
                  title: const Text('AI and privacy',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  children: [
                    Text(
                        _loading
                            ? 'Checking connection…'
                            : _connecting
                                ? 'Finish the sign-in in your browser.'
                                : _ready
                                    ? 'AI is connected. Your question and recent chat are sent to the AI service.'
                                    : 'Connect AI to ask a question.',
                        style: const TextStyle(
                            fontSize: 11.5, color: _aiMuted, height: 1.35)),
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(spacing: 4, children: [
                          if (_connecting)
                            TextButton.icon(
                                onPressed: _cancelOpenRouterSignIn,
                                icon: const Icon(Icons.close, size: 17),
                                label: const Text('Cancel'))
                          else if (_ready)
                            TextButton(
                                onPressed: _disconnectOpenRouter,
                                child: const Text('Disconnect'))
                          else
                            TextButton(
                                onPressed: _loading ? null : _connectOpenRouter,
                                child: const Text('Connect')),
                          TextButton(
                              onPressed: _showOpenRouterKeyDialog,
                              child:
                                  Text(_ready ? 'Replace key' : 'Use a key')),
                        ])),
                    const Text(
                        'Your chat stays on this phone. It is sent to AgriMind cloud only if private backup is enabled. AI can be wrong; use local expert and product-label advice for important decisions.',
                        style: TextStyle(
                            fontSize: 10.5, color: _aiMuted, height: 1.35)),
                    SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _shareFieldContext,
                        onChanged: (value) =>
                            setState(() => _shareFieldContext = value),
                        title: const Text('Include selected field details',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                        subtitle: const Text(
                            'Off by default. Only checked, sensible details are shared.',
                            style: TextStyle(fontSize: 10.5, height: 1.3))),
                  ],
                ),
              ),
            ]),
          ),
          Row(children: [
            const Expanded(
                child: Text('Recent chat is saved on this phone.',
                    style: TextStyle(fontSize: 10.5, color: _aiMuted))),
            if (messages.isNotEmpty)
              TextButton(onPressed: _clearHistory, child: const Text('Clear'))
          ]),
        ]),
      ),
      Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.chat_bubble_outline,
                            size: 36, color: _aiGreen),
                        SizedBox(height: 10),
                        Text('Ask about soil, crops or field work.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: _aiInk)),
                        SizedBox(height: 6),
                        Text(
                            'AI can be wrong. It does not replace local advice or equipment safety.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11.5, color: _aiMuted, height: 1.4))
                      ])))
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                  itemCount: messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_sending && index == messages.length)
                      return const _ChatBubble(text: 'Thinking…', user: false);
                    final message = messages[index];
                    return _ChatBubble(
                        text: message.text,
                        user: message.isUser,
                        imageBase64: message.imageBase64);
                  })),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 7),
            child: Text(_error!,
                style:
                    const TextStyle(color: Color(0xFF87551F), fontSize: 11.5))),
      if (_attachedImageBytes != null || _attachedImageBase64 != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEBF3E8),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFC5DAC0)),
            ),
            child: Row(
              children: [
                if (_attachedImageBytes != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      _attachedImageBytes!,
                      width: 36,
                      height: 36,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  const Icon(Icons.image, size: 28, color: _aiGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _attachedImageTitle ?? 'फ़ोटो संलग्न है (Photo Attached)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _aiInk,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18, color: _aiMuted),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => setState(() {
                    _attachedImageBase64 = null;
                    _attachedImageBytes = null;
                    _attachedImageTitle = null;
                  }),
                ),
              ],
            ),
          ),
        ),
      Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12,
              MediaQuery.of(context).viewInsets.bottom > 0 ? 10 : 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            IconButton(
              icon: Icon(
                _attachedImageBase64 != null
                    ? Icons.add_photo_alternate
                    : Icons.add_a_photo_outlined,
                color: _attachedImageBase64 != null ? _aiGreen : _aiMuted,
              ),
              tooltip: 'फ़ोटो जोड़ें या AI स्कैनर खोलें',
              onPressed: _sending || _connecting ? null : _showAttachmentDialog,
            ),
            Expanded(
                child: TextField(
                    controller: _prompt,
                    enabled: !_sending && !_connecting,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        hintText: 'Ask your question…', isDense: true))),
            const SizedBox(width: 8),
            FilledButton.icon(
                onPressed: _sending || _connecting ? null : _send,
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.send_rounded),
                label: const Text('Ask'),
                style: FilledButton.styleFrom(
                    backgroundColor: _aiGreen, foregroundColor: Colors.white))
          ])),
    ]);
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.text,
    required this.user,
    this.imageBase64,
  });
  final String text;
  final bool user;
  final String? imageBase64;

  @override
  Widget build(BuildContext context) {
    Uint8List? imageBytes;
    if (imageBase64 != null && imageBase64!.isNotEmpty) {
      try {
        imageBytes = base64Decode(imageBase64!);
      } catch (_) {}
    }

    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: user ? const Color(0xFFE7F0D8) : Colors.white,
          border: Border.all(color: _aiLine),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment:
              user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (imageBytes != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  imageBytes,
                  fit: BoxFit.cover,
                  width: 220,
                  height: 140,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              text,
              style: const TextStyle(
                fontSize: 13,
                color: _aiInk,
                height: 1.42,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
