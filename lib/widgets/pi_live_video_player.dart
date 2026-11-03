import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';

class PiLiveVideoPlayer extends StatefulWidget {
  final AgriMindState state;
  final bool isHindi;

  const PiLiveVideoPlayer({
    super.key,
    required this.state,
    required this.isHindi,
  });

  @override
  State<PiLiveVideoPlayer> createState() => _PiLiveVideoPlayerState();
}

class _PiLiveVideoPlayerState extends State<PiLiveVideoPlayer> {
  Uint8List? _frame;
  bool _streaming = true;
  bool _loading = false;
  String? _error;
  int _fps = 0;
  int _framesThisSecond = 0;
  int? _latencyMs;
  Timer? _streamTimer;
  Timer? _fpsTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_fetchFrame());
    _streamTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _fetchFrame(),
    );
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _fps = _framesThisSecond;
          _framesThisSecond = 0;
        });
      }
    });
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _fpsTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchFrame() async {
    if (!mounted || !_streaming || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final watch = Stopwatch()..start();
    try {
      final bytes = await widget.state.fetchAuthenticatedPiSnapshot();
      watch.stop();
      if (!mounted) return;
      setState(() {
        _frame = bytes;
        _latencyMs = bytes == null ? null : watch.elapsedMilliseconds;
        if (bytes != null) _framesThisSecond++;
        if (bytes == null) {
          _error = widget.isHindi
              ? 'Pi कैमरा फीड उपलब्ध नहीं।'
              : 'Pi camera feed unavailable.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _frame = null;
          _latencyMs = null;
          _error = widget.isHindi
              ? 'फीड उपलब्ध नहीं। कनेक्शन जांचें।'
              : 'Feed unavailable. Check the connection.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hi = widget.isHindi;
    final connected = widget.state.isPiConnected;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    connected
                        ? (hi ? 'Pi कैमरा' : 'Pi camera')
                        : (hi ? 'Pi कनेक्ट नहीं' : 'Pi not connected'),
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _frame == null
                      ? (hi ? 'उपलब्ध नहीं' : 'Unavailable')
                      : '$_fps FPS • $_latencyMs ms',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 230,
            child: _frame == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          connected ? Icons.videocam_off : Icons.cloud_off,
                          color: AppTheme.textMuted,
                          size: 40,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _error ??
                              (connected
                                  ? (hi
                                        ? 'लाइव फ्रेम की प्रतीक्षा'
                                        : 'Waiting for a live frame')
                                  : (hi
                                        ? 'कॉन्फ़िगर किया गया Pi कनेक्ट करें'
                                        : 'Connect the configured Pi')),
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  )
                : Image.memory(
                    _frame!,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => Center(
                      child: Text(
                        hi ? 'फ्रेम पढ़ा नहीं जा सका' : 'Could not read frame',
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _streaming = !_streaming;
                      if (_streaming) {
                        _streamTimer ??= Timer.periodic(
                          const Duration(seconds: 2),
                          (_) => _fetchFrame(),
                        );
                        unawaited(_fetchFrame());
                      } else {
                        _streamTimer?.cancel();
                        _streamTimer = null;
                      }
                    }),
                    icon: Icon(_streaming ? Icons.pause : Icons.play_arrow),
                    label: Text(
                      _streaming
                          ? (hi ? 'रोकें' : 'Pause')
                          : (hi ? 'फिर शुरू करें' : 'Resume'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loading ? null : _fetchFrame,
                    icon: const Icon(Icons.refresh),
                    label: Text(hi ? 'ताज़ा करें' : 'Refresh'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
