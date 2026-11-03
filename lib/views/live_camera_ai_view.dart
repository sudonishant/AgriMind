import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/agrimind_state.dart';
import '../services/ai_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_processing_bot.dart';
import '../widgets/pi_scan_view.dart';
import 'gemini_live_call_view.dart';

enum _CameraMode { photo, piFeed }

class LiveCameraAiView extends StatefulWidget {
  final AgriMindState state;

  const LiveCameraAiView({super.key, required this.state});

  @override
  State<LiveCameraAiView> createState() => _LiveCameraAiViewState();
}

class _LiveCameraAiViewState extends State<LiveCameraAiView> {
  final ImagePicker _picker = ImagePicker();
  _CameraMode _mode = _CameraMode.photo;
  XFile? _image;
  String? _error;
  String? _analysis;
  bool _picking = false;
  bool _analyzing = false;

  bool get _hi => widget.state.isHindi;

  Future<void> _pick(ImageSource source) async {
    if (_picking || _analyzing) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final selected = await _picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2048,
        maxHeight: 2048,
      );
      if (selected == null) return;
      final ext = selected.name.split('.').last.toLowerCase();
      final size = await selected.length();
      if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext) ||
          size == 0 ||
          size > 5 * 1024 * 1024) {
        setState(
          () => _error = _hi
              ? 'JPEG, PNG या WebP तस्वीर 5 MB तक चुनें।'
              : 'Choose a JPEG, PNG, or WebP photo up to 5 MB.',
        );
        return;
      }
      setState(() {
        _image = selected;
        _analysis = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _hi
              ? 'तस्वीर उपलब्ध नहीं। अनुमति और डिवाइस जांचें।'
              : 'Photo unavailable. Check permissions and device availability.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _analyze() async {
    final image = _image;
    if (image == null || _analyzing) return;
    final consent = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_hi ? 'तस्वीर AI को भेजें?' : 'Send photo to AI?'),
        content: Text(
          _hi
              ? 'आपकी चुनी हुई पत्ती की तस्वीर और फसल संदर्भ कॉन्फ़िगर किए गए AI backend को भेजे जाएंगे। निजी जानकारी न भेजें। परिणाम निदान नहीं है।'
              : 'Your selected leaf photo and crop context will be sent to the configured AI backend. Avoid private information. The result is not a confirmed diagnosis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_hi ? 'रद्द' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_hi ? 'भेजें' : 'Send'),
          ),
        ],
      ),
    );
    if (consent != true || !mounted) return;
    setState(() {
      _analyzing = true;
      _error = null;
      _analysis = null;
    });
    try {
      final result = await AiService.analyzeImage(
        imagePath: image.path,
        fileName: image.name,
        crop: widget.state.cropName,
        context:
            '${widget.state.currentField.name}; ${widget.state.cropName}; leaf photo',
        isHindi: _hi,
      );
      if (mounted) setState(() => _analysis = result['analysis'] as String);
    } on AiServiceException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _hi
              ? 'विश्लेषण उपलब्ध नहीं। फिर कोशिश करें।'
              : 'Analysis unavailable. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _hi ? 'कैमरा और AI' : 'Camera & AI',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            _hi
                ? 'तस्वीर चुनकर पत्ती का विश्लेषण करें, या Pi का लाइव OpenCV स्कैन वीडियो देखें।'
                : 'Choose a photo for leaf analysis, or view the Pi live OpenCV scan video.',
            style: const TextStyle(color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(_hi ? 'तस्वीर' : 'Photo'),
                selected: _mode == _CameraMode.photo,
                onSelected: (_) => setState(() => _mode = _CameraMode.photo),
              ),
              ChoiceChip(
                label: Text(_hi ? 'Pi स्कैन दृश्य' : 'Pi scan view'),
                selected: _mode == _CameraMode.piFeed,
                onSelected: (_) => setState(() => _mode = _CameraMode.piFeed),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_mode == _CameraMode.piFeed) ...[
            PiScanView(state: s, isHindi: _hi),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _picking || _analyzing
                        ? null
                        : () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(_hi ? 'तस्वीर लें' : 'Take photo'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _picking || _analyzing
                        ? null
                        : () => _pick(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(_hi ? 'गैलरी' : 'Gallery'),
                  ),
                ),
              ],
            ),
            if (_picking) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            if (_image case final image?) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(image.path),
                  height: 240,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      _hi ? 'तस्वीर उपलब्ध नहीं' : 'Photo unavailable',
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _analyzing
                    ? null
                    : () => setState(() {
                        _image = null;
                        _analysis = null;
                      }),
                icon: const Icon(Icons.close),
                label: Text(_hi ? 'तस्वीर हटाएँ' : 'Remove photo'),
              ),
              FilledButton.icon(
                onPressed: _analyzing ? null : _analyze,
                icon: const Icon(Icons.search),
                label: Text(
                  _analyzing
                      ? (_hi ? 'विश्लेषण…' : 'Analyzing…')
                      : (_hi ? 'पत्ती का विश्लेषण' : 'Analyze leaf photo'),
                ),
              ),
              if (_analyzing) ...[
                const SizedBox(height: 8),
                AiProcessingBot(
                  message: _hi
                      ? 'तस्वीर का विश्लेषण हो रहा है…'
                      : 'Analyzing your photo…',
                ),
              ],
            ] else
              Container(
                height: 180,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceCard,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _hi ? 'कोई तस्वीर नहीं चुनी गई' : 'No photo selected',
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
              ),
            if (_analysis != null) ...[
              const SizedBox(height: 12),
              SelectableText(_analysis!),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
          ],
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => GeminiLiveCallView(state: s),
              ),
            ),
            icon: const Icon(Icons.graphic_eq),
            label: Text(
              _hi ? 'Gemini Live से बात करें' : 'Talk with Gemini Live',
            ),
          ),
        ],
      ),
    );
  }
}
