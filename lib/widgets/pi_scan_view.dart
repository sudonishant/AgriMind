import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';

class PiScanFrame {
  const PiScanFrame(this.jpeg, this.capturedAt);
  final Uint8List jpeg;
  final DateTime capturedAt;
}

/// Incremental, bounded parser. JPEG decoding belongs to the image renderer,
/// not the transport loop; awaiting a codec here stalls subsequent video frames.
class PiMjpegParser {
  final List<int> _buffer = [];
  bool _needsBoundary = true;
  static final _boundary = '--agrimindframe\r\n'.codeUnits;

  List<PiScanFrame> add(List<int> chunk) {
    if (_buffer.length + chunk.length > 1024 * 1024) {
      throw const FormatException('Video buffer limit exceeded');
    }
    _buffer.addAll(chunk);
    final frames = <PiScanFrame>[];
    while (true) {
      if (_needsBoundary) {
        final count = _buffer.length < _boundary.length
            ? _buffer.length
            : _boundary.length;
        for (var i = 0; i < count; i++) {
          if (_buffer[i] != _boundary[i]) {
            throw const FormatException('Invalid video boundary');
          }
        }
        if (_buffer.length < _boundary.length) break;
        _buffer.removeRange(0, _boundary.length);
        _needsBoundary = false;
      }
      var headerEnd = -1;
      for (var i = 0; i + 3 < _buffer.length; i++) {
        if (_buffer[i] == 13 &&
            _buffer[i + 1] == 10 &&
            _buffer[i + 2] == 13 &&
            _buffer[i + 3] == 10) {
          headerEnd = i;
          break;
        }
      }
      if (headerEnd < 0) {
        if (_buffer.length > 4096) {
          throw const FormatException('Oversized video headers');
        }
        break;
      }
      if (headerEnd > 4096) {
        throw const FormatException('Oversized video headers');
      }
      final headers = <String, String>{};
      for (final line in String.fromCharCodes(
        _buffer.sublist(0, headerEnd),
      ).split('\r\n')) {
        final colon = line.indexOf(':');
        if (colon < 1) throw const FormatException('Invalid video header');
        final name = line.substring(0, colon).trim().toLowerCase();
        if (headers.containsKey(name)) {
          throw const FormatException('Duplicate video header');
        }
        headers[name] = line.substring(colon + 1).trim();
      }
      final length = int.tryParse(headers['content-length'] ?? '');
      final capturedAt = DateTime.tryParse(headers['x-captured-at'] ?? '');
      if (headers['content-type']?.toLowerCase() != 'image/jpeg' ||
          length == null ||
          length < 4 ||
          length > 700 * 1024 ||
          capturedAt == null ||
          !capturedAt.isUtc) {
        throw const FormatException('Invalid video frame metadata');
      }
      final start = headerEnd + 4;
      final end = start + length;
      if (_buffer.length < end + 2) break;
      if (_buffer[end] != 13 || _buffer[end + 1] != 10) {
        throw const FormatException('Invalid video frame ending');
      }
      final jpeg = Uint8List.fromList(_buffer.sublist(start, end));
      _validateJpeg(jpeg);
      _buffer.removeRange(0, end + 2);
      _needsBoundary = true;
      frames.add(PiScanFrame(jpeg, capturedAt));
    }
    return frames;
  }

  static void _validateJpeg(Uint8List jpeg) {
    if (jpeg[0] != 0xff ||
        jpeg[1] != 0xd8 ||
        jpeg[jpeg.length - 2] != 0xff ||
        jpeg.last != 0xd9) {
      throw const FormatException('Invalid JPEG framing');
    }
    var offset = 2;
    var validDimensions = false;
    while (offset + 3 < jpeg.length) {
      if (jpeg[offset] != 0xff) break;
      while (offset < jpeg.length && jpeg[offset] == 0xff) {
        offset++;
      }
      if (offset >= jpeg.length) break;
      final marker = jpeg[offset++];
      if (marker == 0xda || marker == 0xd9) break;
      if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd7)) continue;
      if (offset + 1 >= jpeg.length) break;
      final length = jpeg[offset] * 256 + jpeg[offset + 1];
      if (length < 2 || offset + length > jpeg.length) break;
      if (const {0xc0, 0xc1, 0xc2}.contains(marker)) {
        if (length < 8) break;
        final height = jpeg[offset + 3] * 256 + jpeg[offset + 4];
        final width = jpeg[offset + 5] * 256 + jpeg[offset + 6];
        validDimensions =
            width > 0 &&
            width <= 960 &&
            height > 0 &&
            height <= 4320 &&
            width * height <= 960 * 4320;
        break;
      }
      offset += length;
    }
    if (!validDimensions) {
      throw const FormatException('Invalid or oversized JPEG dimensions');
    }
  }
}

/// User-started continuous video of real Pi-local OpenCV-annotated frames.
class PiScanView extends StatefulWidget {
  const PiScanView({
    super.key,
    required this.state,
    required this.isHindi,
    this.openStream,
    this.now,
  });
  final AgriMindState state;
  final bool isHindi;
  @visibleForTesting
  final Future<http.StreamedResponse> Function()? openStream;
  @visibleForTesting
  final DateTime Function()? now;

  @override
  State<PiScanView> createState() => _PiScanViewState();
}

class _PiScanViewState extends State<PiScanView> with WidgetsBindingObserver {
  Uint8List? _frame;
  DateTime? _capturedAt;
  StreamSubscription<List<int>>? _subscription;
  Timer? _idleTimer;
  PiMjpegParser _parser = PiMjpegParser();
  int _generation = 0;
  bool _starting = false;
  bool _streaming = false;
  bool _stale = false;
  String? _error;
  bool get _hi => widget.isHindi;
  DateTime get _now => (widget.now?.call() ?? DateTime.now()).toUtc();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (_starting || _streaming)) {
      _stop(showStopped: true);
    }
  }

  Future<void> _start() async {
    if (_starting || _streaming) return;
    final generation = ++_generation;
    setState(() {
      _starting = true;
      _frame = null;
      _capturedAt = null;
      _stale = false;
      _error = null;
      _parser = PiMjpegParser();
    });
    try {
      final response =
          await (widget.openStream?.call() ??
                  widget.state.authenticatedApiStream(
                    '/api/pi/camera/scan/stream',
                  ))
              .timeout(const Duration(seconds: 8));
      if (!mounted || generation != _generation) {
        await response.stream.listen((_) {}).cancel();
        return;
      }
      final type = response.headers['content-type']?.toLowerCase() ?? '';
      if (response.statusCode != 200 ||
          !type.contains('multipart/x-mixed-replace') ||
          !RegExp(r'boundary="?agrimindframe"?(?:\s*;|\s*$)').hasMatch(type)) {
        await response.stream.listen((_) {}).cancel();
        throw const FormatException('Video unavailable');
      }
      _streaming = true;
      _armIdleTimer(generation);
      _subscription = response.stream.listen(
        (bytes) {
          if (!mounted || generation != _generation) return;
          try {
            for (final frame in _parser.add(bytes)) {
              final age = _now.difference(frame.capturedAt);
              if (age > const Duration(seconds: 5) ||
                  age < const Duration(seconds: -5)) {
                _fail(stale: true);
                return;
              }
              if (_capturedAt != null &&
                  !frame.capturedAt.isAfter(_capturedAt!)) {
                continue; // Replayed frames do not renew freshness.
              }
              setState(() {
                _frame = frame.jpeg;
                _capturedAt = frame.capturedAt;
                _starting = false;
                _stale = false;
              });
              _armIdleTimer(generation);
            }
          } catch (_) {
            _fail();
          }
        },
        onError: (_) {
          if (mounted && generation == _generation) _fail();
        },
        onDone: () {
          if (mounted && generation == _generation) _fail();
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (mounted && generation == _generation) _fail();
    }
  }

  void _armIdleTimer(int generation) {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && generation == _generation) _fail(stale: true);
    });
  }

  void _fail({bool stale = false}) {
    if (!mounted) return;
    _generation++;
    _idleTimer?.cancel();
    final sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
    setState(() {
      _starting = false;
      _streaming = false;
      _frame = null;
      _stale = stale;
      _error = _hi
          ? 'Pi स्ट्रीम उपलब्ध नहीं या रुक गई। फिर शुरू करें।'
          : 'Pi stream stopped or is unavailable. Start again.';
    });
  }

  void _stop({bool showStopped = false}) {
    _generation++;
    _idleTimer?.cancel();
    final sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
    if (!mounted) return;
    setState(() {
      _starting = false;
      _streaming = false;
      _frame = null;
      _capturedAt = null;
      _stale = false;
      _error = showStopped
          ? (_hi ? 'लाइव स्कैन रोका गया।' : 'Live scan stopped.')
          : null;
    });
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    final sub = _subscription;
    if (sub != null) unawaited(sub.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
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
                  _hi ? 'Pi स्कैन दृश्य' : 'Pi scan view',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                _streaming && _frame != null
                    ? (_hi ? 'लाइव • स्ट्रीम' : 'Live • stream')
                    : (_hi ? 'लाइव नहीं' : 'Not live'),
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
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _starting
                          ? (_hi
                                ? 'पहले Pi फ्रेम की प्रतीक्षा…'
                                : 'Waiting for first Pi frame…')
                          : _error ??
                                (_hi
                                    ? 'लाइव वीडियो शुरू करने के लिए टैप करें।'
                                    : 'Tap to start the live video stream.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.textSecondary),
                    ),
                  ),
                )
              : Image.memory(
                  _frame!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stack) {
                    final generation = _generation;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && generation == _generation) _fail();
                    });
                    return const Center(
                      child: Icon(Icons.broken_image_outlined),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              const Chip(
                label: Text('YOLOX-Nano'),
                visualDensity: VisualDensity.compact,
              ),
              if (_capturedAt != null)
                Chip(
                  label: Text(
                    '${_hi ? 'फ़्रेम' : 'Frame'}: ${_format(_capturedAt!)}',
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              if (_stale)
                Chip(
                  label: Text(_hi ? 'पुराना — लाइव नहीं' : 'Stale — not live'),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            _hi
                ? 'पहचान बॉक्स, लेबल और confidence Pi के असली OpenCV फ्रेम में हैं। यह सटीकता की गारंटी नहीं। वीडियो data इस्तेमाल करता है।'
                : 'Detection boxes, labels, and confidence are drawn into the real Pi OpenCV frames. Confidence is not guaranteed accuracy. Video uses network data.',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: OutlinedButton.icon(
            onPressed: _starting || _streaming ? _stop : _start,
            icon: Icon(_starting || _streaming ? Icons.stop : Icons.play_arrow),
            label: Text(
              _starting || _streaming
                  ? (_hi ? 'लाइव स्कैन रोकें' : 'Stop live scan')
                  : (_hi
                        ? 'लाइव वीडियो स्कैन शुरू करें'
                        : 'Start live video scan'),
            ),
          ),
        ),
      ],
    ),
  );

  String _format(DateTime value) {
    final t = value.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)} ${p(t.hour)}:${p(t.minute)}:${p(t.second)}';
  }
}
