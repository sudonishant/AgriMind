import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../services/gemini_live_service.dart';
import '../services/farm_context.dart';

class GeminiLiveCallView extends StatefulWidget {
  const GeminiLiveCallView({super.key, required this.state, this.service});
  final AgriMindState state;
  final GeminiLiveService? service;
  @override
  State<GeminiLiveCallView> createState() => _GeminiLiveCallViewState();
}

class _GeminiLiveCallViewState extends State<GeminiLiveCallView>
    with WidgetsBindingObserver {
  late final GeminiLiveService _service;
  late final bool _ownsService;
  bool _consent = false;
  bool _cameraConsent = false;
  CameraController? _camera;
  Timer? _cameraTimer;
  bool _snapshotBusy = false;
  bool _cameraStarting = false;
  int _cameraGeneration = 0;
  bool _handlingTerminal = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsService = widget.service == null;
    _service = widget.service ?? GeminiLiveService(state: widget.state);
    _service.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if ((_service.status == GeminiLiveStatus.error ||
            _service.status == GeminiLiveStatus.ended ||
            _service.status == GeminiLiveStatus.stopping) &&
        (_camera != null || _cameraStarting) &&
        !_handlingTerminal) {
      _handlingTerminal = true;
      unawaited(_stopCamera().whenComplete(() => _handlingTerminal = false));
    }
    setState(() {});
  }

  String _context() {
    final text = buildFarmAiContext(widget.state);
    return text.length > 3000 ? text.substring(0, 3000) : text;
  }

  Future<void> _start() async {
    await widget.state.audio
        .stop(); // Avoid overlapping local TTS and live playback.
    await _service.start(consent: _consent, context: _context());
  }

  Future<void> _enableCamera() async {
    if (!_cameraConsent ||
        _service.status != GeminiLiveStatus.connected ||
        !mounted) {
      return;
    }
    if (_camera != null) {
      await _stopCamera();
      return;
    }
    if (_cameraStarting) return;
    final generation = ++_cameraGeneration;
    setState(() => _cameraStarting = true);
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera found');
      if (!_cameraOperationCurrent(generation)) return;
      controller = CameraController(
        cameras.first,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!_cameraOperationCurrent(generation)) {
        await controller.dispose();
        return;
      }
      _camera = controller;
      _service.setCameraEnabled(true);
      _cameraTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _sendSnapshot(),
      );
      setState(() {});
    } catch (_) {
      try {
        await controller?.dispose();
      } catch (_) {}
      _service.setCameraEnabled(false);
      if (mounted && generation == _cameraGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.state.isHindi
                  ? 'कैमरा उपलब्ध नहीं; आवाज़ जारी रह सकती है।'
                  : 'Camera unavailable; voice may continue.',
            ),
          ),
        );
      }
    } finally {
      if (generation == _cameraGeneration) {
        _cameraStarting = false;
        if (mounted) setState(() {});
      }
    }
  }

  bool _cameraOperationCurrent(int generation) =>
      mounted &&
      generation == _cameraGeneration &&
      _cameraConsent &&
      _service.status == GeminiLiveStatus.connected;

  Future<void> _sendSnapshot() async {
    final camera = _camera;
    if (_snapshotBusy ||
        camera == null ||
        !camera.value.isInitialized ||
        _service.status != GeminiLiveStatus.connected) {
      return;
    }
    _snapshotBusy = true;
    String? path;
    try {
      final shot = await camera.takePicture();
      path = shot.path;
      final file = File(path);
      if (await file.length() <= 512000) {
        _service.sendJpeg(await file.readAsBytes());
      }
    } catch (_) {
      /* camera can fail without disabling voice */
    } finally {
      if (path != null) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
      _snapshotBusy = false;
    }
  }

  Future<void> _stopCamera() async {
    ++_cameraGeneration;
    _cameraStarting = false;
    _cameraTimer?.cancel();
    _cameraTimer = null;
    final camera = _camera;
    _camera = null;
    _service.setCameraEnabled(false);
    try {
      await camera?.dispose();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _end() async {
    await _stopCamera();
    await _service.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android/iOS may emit inactive while presenting a microphone/camera
    // permission dialog. Treat true background/termination as the call boundary.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ++_cameraGeneration;
      unawaited(_end());
    }
  }

  @override
  void dispose() {
    ++_cameraGeneration;
    _cameraStarting = false;
    WidgetsBinding.instance.removeObserver(this);
    _cameraTimer?.cancel();
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.dispose());
    _service.removeListener(_changed);
    if (_ownsService) {
      _service.dispose();
    } else {
      unawaited(_service.stop());
    }
    super.dispose();
  }

  String _statusText() {
    final hi = widget.state.isHindi;
    switch (_service.status) {
      case GeminiLiveStatus.idle:
        return hi
            ? 'तैयार नहीं — शुरू करने से पहले सहमति दें'
            : 'Ready — give consent to start';
      case GeminiLiveStatus.connecting:
        return hi ? 'कनेक्ट हो रहा है…' : 'Connecting…';
      case GeminiLiveStatus.connected:
        return hi ? 'लाइव जुड़ा' : 'Connected live';
      case GeminiLiveStatus.stopping:
        return hi ? 'बंद हो रहा है…' : 'Stopping…';
      case GeminiLiveStatus.ended:
        return hi ? 'कॉल समाप्त' : 'Call ended';
      case GeminiLiveStatus.error:
        return hi ? 'कनेक्शन उपलब्ध नहीं' : 'Connection unavailable';
    }
  }

  @override
  Widget build(BuildContext context) {
    final hi = widget.state.isHindi;
    final active =
        _service.status == GeminiLiveStatus.connected ||
        _service.status == GeminiLiveStatus.connecting;
    return Scaffold(
      appBar: AppBar(
        title: Text(hi ? 'किसान लाइव सलाहकार' : 'Farmer live advisor'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _statusText(),
                      key: const Key('liveStatus'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (active)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${hi ? 'समय सीमा' : 'Time remaining'}: ${_service.secondsRemaining}s',
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      hi
                          ? 'आवाज़/तस्वीर Google के मुफ़्त Gemini Live मॉडल पर भेजी जाती है। मुफ़्त-स्तर की सीमाएँ लागू हैं; कोई paid fallback नहीं। Google मुफ़्त-स्तर के डेटा का उपयोग उत्पाद सुधार के लिए कर सकता है।'
                          : 'Voice/images go to Google’s free-tier Gemini Live model. Free-tier quotas apply; there is no paid fallback. Google may use free-tier data to improve its products.',
                      key: const Key('freeTierNotice'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hi
                          ? 'सलाह त्रुटिपूर्ण हो सकती है; निदान निश्चित नहीं है। सहायक पंप या उपकरण नियंत्रित नहीं कर सकता। कॉल बंद करने पर माइक/कनेक्शन बंद होगा; रिकॉर्डिंग ऐप में सेव नहीं होती।'
                          : 'Advice can be wrong; diagnosis is not guaranteed. The assistant cannot control pumps or equipment. The mic/connection stop when the call ends; no app recording is stored.',
                    ),
                    CheckboxListTile(
                      key: const Key('consentCheck'),
                      value: _consent,
                      onChanged: active
                          ? null
                          : (v) => setState(() => _consent = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        hi
                            ? 'मैं इस लाइव ऑडियो सत्र के लिए सहमति देता/देती हूँ।'
                            : 'I consent to this live audio session.',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    if (!active)
                      FilledButton.icon(
                        key: const Key('startCall'),
                        onPressed:
                            _consent &&
                                _service.status != GeminiLiveStatus.connecting
                            ? _start
                            : null,
                        icon: const Icon(Icons.call),
                        label: Text(
                          hi
                              ? 'लाइव बातचीत शुरू करें'
                              : 'Start live conversation',
                        ),
                      ),
                    if (active)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _service.setMuted(!_service.muted),
                            icon: Icon(
                              _service.muted ? Icons.mic_off : Icons.mic,
                            ),
                            label: Text(
                              _service.muted
                                  ? (hi ? 'माइक चालू' : 'Unmute')
                                  : (hi ? 'म्यूट' : 'Mute'),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('cameraButton'),
                            onPressed: _cameraStarting
                                ? null
                                : () => _camera == null
                                      ? _enableCamera()
                                      : _stopCamera(),
                            icon: Icon(
                              _camera == null
                                  ? Icons.videocam
                                  : Icons.videocam_off,
                            ),
                            label: Text(
                              _camera == null
                                  ? (hi ? 'कैमरा चालू करें' : 'Enable camera')
                                  : (hi ? 'कैमरा बंद करें' : 'Turn camera off'),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _end,
                            icon: const Icon(Icons.call_end),
                            label: Text(hi ? 'कॉल समाप्त करें' : 'End call'),
                          ),
                        ],
                      ),
                    if (_camera != null && _camera!.value.isInitialized)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: AspectRatio(
                          aspectRatio: _camera!.value.aspectRatio,
                          child: CameraPreview(_camera!),
                        ),
                      ),
                    if (_camera != null)
                      CheckboxListTile(
                        value: _cameraConsent,
                        onChanged: null,
                        title: Text(
                          hi
                              ? 'कैमरा स्पष्ट सहमति के बाद चालू है; JPEG स्नैपशॉट लगभग 1/सेकंड भेजे जाते हैं।'
                              : 'Camera is on after explicit consent; JPEG snapshots are sent about once per second.',
                        ),
                      ),
                    if (_camera == null && active)
                      CheckboxListTile(
                        key: const Key('cameraConsent'),
                        value: _cameraConsent,
                        onChanged: (v) =>
                            setState(() => _cameraConsent = v ?? false),
                        title: Text(
                          hi
                              ? 'मैं कैमरा चालू करने और छवियाँ भेजने की अनुमति देता/देती हूँ।'
                              : 'I consent to enabling the camera and sending images.',
                        ),
                      ),
                    if (_service.error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _service.error!,
                          key: const Key('liveError'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      hi ? 'आपने कहा' : 'You said',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SelectableText(
                      _service.inputCaption.isEmpty
                          ? (hi
                                ? 'कैप्शन अभी उपलब्ध नहीं।'
                                : 'Captions will appear when available.')
                          : _service.inputCaption,
                      key: const Key('inputCaption'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hi ? 'सलाहकार' : 'Advisor',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SelectableText(
                      _service.outputCaption.isEmpty
                          ? (hi
                                ? 'कोई उत्तर अभी प्राप्त नहीं हुआ।'
                                : 'No response received yet.')
                          : _service.outputCaption,
                      key: const Key('outputCaption'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
