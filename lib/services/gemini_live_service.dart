import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:record/record.dart';

import '../models/agrimind_state.dart';

enum GeminiLiveStatus { idle, connecting, connected, stopping, ended, error }

abstract interface class LiveWire {
  Stream<dynamic> get messages;
  Future<void> send(String message);
  Future<void> close();
}

class IoLiveWire implements LiveWire {
  IoLiveWire(this._socket);
  final WebSocket _socket;
  @override
  Stream<dynamic> get messages => _socket;
  @override
  Future<void> send(String message) => _socket
      .addStream(Stream<List<int>>.value(utf8.encode(message)))
      .timeout(const Duration(seconds: 5));
  @override
  Future<void> close() async => _socket.close();
}

abstract interface class LiveAudio {
  Future<Stream<Uint8List>> startMicrophone();
  Future<void> startSpeaker();
  Future<void> play(Uint8List pcm);
  Future<void> flush();
  Future<void> stop();
}

class NativeLiveAudio implements LiveAudio {
  final AudioRecorder _recorder = AudioRecorder();
  bool _speakerReady = false;
  bool _feeding = false;
  int _generation = 0;
  int _micGeneration = 0;
  int _pendingPcmBytes = 0;
  int _nativeQueuedFrames = 0;
  Future<void>? _feedFuture;
  final Queue<Uint8List> _pcmQueue = Queue<Uint8List>();
  static const int _maxPcmQueueBytes = 1440000; // 30s of 24 kHz mono PCM16.
  static const int _chunkBytes = 24000; // half-second chunks.

  @override
  Future<Stream<Uint8List>> startMicrophone() async {
    final generation = _micGeneration;
    if (!await _recorder.hasPermission()) {
      throw StateError('Microphone permission required');
    }
    if (generation != _micGeneration) {
      throw StateError('Microphone start canceled');
    }
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
    );
    if (generation != _micGeneration) {
      try {
        await _recorder.stop();
      } catch (_) {}
      throw StateError('Microphone start canceled');
    }
    return stream;
  }

  @override
  Future<void> startSpeaker() async {
    if (_speakerReady) return;
    final generation = ++_generation;
    await FlutterPcmSound.setup(sampleRate: 24000, channelCount: 1);
    await FlutterPcmSound.setFeedThreshold(12000);
    if (generation != _generation) return;
    _speakerReady = true;
    FlutterPcmSound.setFeedCallback((remainingFrames) {
      if (!_speakerReady || generation != _generation) return;
      _nativeQueuedFrames = remainingFrames;
      unawaited(_feedNext().catchError((Object _) {}));
    });
    FlutterPcmSound.start();
  }

  @override
  Future<void> play(Uint8List pcm) async {
    if (pcm.isEmpty || pcm.length.isOdd || !_speakerReady) return;
    if (_pendingPcmBytes + pcm.length > _maxPcmQueueBytes) {
      throw StateError('Speaker buffer limit reached');
    }
    for (var offset = 0; offset < pcm.length; offset += _chunkBytes) {
      final end = (offset + _chunkBytes).clamp(0, pcm.length);
      final chunk = Uint8List.fromList(pcm.sublist(offset, end));
      _pcmQueue.add(chunk);
      _pendingPcmBytes += chunk.length;
    }
    await _feedNext();
  }

  Future<void> _feedNext() async {
    if (!_speakerReady ||
        _feeding ||
        _pcmQueue.isEmpty ||
        _nativeQueuedFrames >= 12000) {
      return;
    }
    _feeding = true;
    final bytes = _pcmQueue.removeFirst();
    _pendingPcmBytes -= bytes.length;
    final operation = () async {
      try {
        final data = ByteData.sublistView(bytes);
        final samples = List<int>.generate(
          bytes.length ~/ 2,
          (i) => data.getInt16(i * 2, Endian.little),
          growable: false,
        );
        await FlutterPcmSound.feed(PcmArrayInt16.fromList(samples));
        // Feed callbacks report authoritative queued frames and trigger subsequent feeds.
      } finally {
        _feeding = false;
      }
    }();
    _feedFuture = operation;
    await operation;
  }

  @override
  Future<void> flush() async {
    if (!_speakerReady) return;
    final generation = ++_generation;
    _speakerReady = false;
    FlutterPcmSound.setFeedCallback(null);
    try {
      await _feedFuture;
    } catch (_) {}
    await FlutterPcmSound.release();
    _pcmQueue.clear();
    _pendingPcmBytes = 0;
    _nativeQueuedFrames = 0;
    if (generation == _generation) await startSpeaker();
  }

  Future<void> disposePermanently() async {
    await stop();
    await _recorder.dispose();
  }

  @override
  Future<void> stop() async {
    ++_generation;
    ++_micGeneration;
    _speakerReady = false;
    FlutterPcmSound.setFeedCallback(null);
    try {
      await _feedFuture;
    } catch (_) {}
    try {
      await _recorder.stop();
    } catch (_) {}
    try {
      await FlutterPcmSound.release();
    } catch (_) {}
    _pcmQueue.clear();
    _pendingPcmBytes = 0;
    _nativeQueuedFrames = 0;
  }
}

class GeminiLiveService extends ChangeNotifier {
  GeminiLiveService({
    required this.state,
    LiveAudio? audio,
    Future<Map<String, dynamic>> Function(Map<String, dynamic>)? requestSession,
    Future<LiveWire> Function(Uri)? connect,
  }) : _audio = audio ?? NativeLiveAudio(),
       _requestSession = requestSession ?? _stateSession(state),
       _connect = connect ?? _ioConnect;

  final AgriMindState state;
  final LiveAudio _audio;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)
  _requestSession;
  final Future<LiveWire> Function(Uri) _connect;
  LiveWire? _wire;
  StreamSubscription<dynamic>? _wireSub;
  StreamSubscription<Uint8List>? _micSub;
  Timer? _timer;
  Timer? _setupTimer;
  DateTime? _startedAt;
  GeminiLiveStatus status = GeminiLiveStatus.idle;
  String? error;
  String inputCaption = '';
  String outputCaption = '';
  bool muted = false;
  bool cameraOn = false;
  bool _setupDone = false;
  bool _micReady = false;
  bool _disposed = false;
  bool _starting = false;
  int _generation = 0;
  int _outboundBytes = 0;
  Future<void>? _cleanupFuture;
  Future<void> _outboundTail = Future<void>.value();
  static const int maxBufferedBytes = 960000; // 30s of 16 kHz mono PCM16.
  static const int maxSessionSeconds = 300;

  int get secondsRemaining => _startedAt == null
      ? maxSessionSeconds
      : (maxSessionSeconds - DateTime.now().difference(_startedAt!).inSeconds)
            .clamp(0, maxSessionSeconds);

  static Future<Map<String, dynamic>> Function(Map<String, dynamic>)
  _stateSession(AgriMindState state) => (body) async {
    final response = await state.authenticatedApiPost(
      '/api/gemini/live/session',
      body: body,
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Session unavailable');
    }
    return decoded;
  };

  static Future<LiveWire> _ioConnect(Uri uri) async => IoLiveWire(
    await WebSocket.connect(uri.toString())
        .timeout(const Duration(seconds: 15)),
  );

  static Uri safeWebSocketUri(String url, String token) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'wss' ||
        uri.host != 'generativelanguage.googleapis.com' ||
        uri.path !=
            '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained' ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.hasQuery ||
        token.isEmpty ||
        token.length > 4096) {
      throw const FormatException('Invalid live service endpoint');
    }
    return uri.replace(queryParameters: {'access_token': token});
  }

  static Uint8List decodePcm(String base64Data, {int maxBytes = 96000}) {
    final bytes = base64Decode(base64Data);
    if (bytes.length > maxBytes || bytes.length.isOdd) {
      throw const FormatException('Invalid audio frame');
    }
    return bytes;
  }

  Future<void> start({required bool consent, required String context}) async {
    if (!consent) throw StateError('Consent is required');
    if (_disposed ||
        _starting ||
        _cleanupFuture != null ||
        status == GeminiLiveStatus.connecting ||
        status == GeminiLiveStatus.connected) {
      return;
    }
    if (context.length > 3000) {
      throw ArgumentError('Farm context exceeds 3000 characters');
    }
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    _starting = true;
    _change(GeminiLiveStatus.connecting);
    error = null;
    inputCaption = '';
    outputCaption = '';
    _setupDone = false;
    _micReady = false;
    try {
      final session = await _requestSession({
        'language': state.isHindi ? 'hi' : 'en',
        'context': context,
        'consent': true,
      }).timeout(const Duration(seconds: 12));
      if (!current()) return;
      final token = session['token'];
      final endpoint = session['websocket_url'];
      final setup = session['setup'];
      // Backend returns the unprefixed model id; setup uses resource names/models/<id>.
      if (token is! String ||
          endpoint is! String ||
          setup is! Map<String, dynamic> ||
          session['model'] != 'gemini-3.1-flash-live-preview') {
        throw const FormatException('Invalid session response');
      }
      final config = setup['generationConfig'];
      if (setup['model'] != 'models/gemini-3.1-flash-live-preview' ||
          config is! Map ||
          config['responseModalities'] is! List ||
          !(config['responseModalities'] as List).contains('AUDIO')) {
        throw const FormatException('Invalid live model setup');
      }
      final wire = await _connect(safeWebSocketUri(endpoint, token))
          .timeout(const Duration(seconds: 15));
      if (!current()) {
        await wire.close();
        return;
      }
      _wire = wire;
      _wireSub = wire.messages.listen(
        (m) => _receive(m, generation),
        onError: (_) {
          if (current()) _fail('Live connection failed.');
        },
        onDone: () {
          if (current() &&
              (status == GeminiLiveStatus.connecting ||
                  status == GeminiLiveStatus.connected)) {
            _fail('Live connection ended.');
          }
        },
      );
      _queueSend(jsonEncode({'setup': setup}), 0, generation);
      _setupTimer?.cancel();
      _setupTimer = Timer(const Duration(seconds: 15), () {
        if (current() && !_setupDone) _fail('Live setup timed out.');
      });
      await _audio.startSpeaker().timeout(const Duration(seconds: 10));
      if (!current()) {
        await _audio.stop();
        return;
      }
      final mic = await _audio.startMicrophone().timeout(
        const Duration(seconds: 30),
      );
      if (!current()) {
        await _audio.stop();
        return;
      }
      _micReady = true;
      _micSub = mic.listen(
        (bytes) => unawaited(_sendMic(bytes, generation)),
        onError: (_) {
          if (current()) _fail('Microphone stream failed.');
        },
      );
      if (_setupDone) _markConnected(generation);
    } catch (_) {
      if (current()) {
        _fail(
          'Could not start the free live session. Check the backend connection, permissions, and free-tier quota.',
        );
      }
    } finally {
      _starting = false;
    }
  }

  Future<void> _queueSend(String message, int size, int generation) {
    if (_disposed || generation != _generation || _wire == null) {
      return Future<void>.value();
    }
    if (_outboundBytes + size > maxBufferedBytes) {
      _fail('Live connection is congested.');
      return Future<void>.value();
    }
    _outboundBytes += size;
    final wire = _wire!;
    final task = _outboundTail.then((_) async {
      if (_disposed || generation != _generation || !identical(_wire, wire)) {
        return;
      }
      await wire.send(message).timeout(const Duration(seconds: 5));
    });
    _outboundTail = task
        .catchError((Object _) {
          if (generation == _generation) _fail('Live connection failed.');
        })
        .whenComplete(() {
          _outboundBytes = (_outboundBytes - size).clamp(0, maxBufferedBytes);
        });
    return _outboundTail;
  }

  Future<void> _sendMic(Uint8List bytes, int generation) async {
    if (!_setupDone ||
        muted ||
        _wire == null ||
        bytes.isEmpty ||
        _disposed ||
        generation != _generation) {
      return;
    }
    await _queueSend(
      jsonEncode({
        'realtimeInput': {
          'audio': {
            'data': base64Encode(bytes),
            'mimeType': 'audio/pcm;rate=16000',
          },
        },
      }),
      bytes.length,
      generation,
    );
  }

  void sendJpeg(Uint8List jpeg) {
    if (!cameraOn ||
        !_setupDone ||
        _wire == null ||
        jpeg.isEmpty ||
        jpeg.length > 512000) {
      return;
    }
    unawaited(
      _queueSend(
        jsonEncode({
          'realtimeInput': {
            'video': {'data': base64Encode(jpeg), 'mimeType': 'image/jpeg'},
          },
        }),
        jpeg.length,
        _generation,
      ),
    );
  }

  void setCameraEnabled(bool enabled) {
    if (_disposed) return;
    cameraOn = enabled;
    notifyListeners();
  }

  void setMuted(bool value) {
    if (_disposed) return;
    muted = value;
    notifyListeners();
  }

  Future<void> _receive(dynamic raw, int generation) async {
    if (_disposed || generation != _generation) return;
    try {
      final msg = jsonDecode(
        raw is String ? raw : utf8.decode(raw as List<int>),
      );
      if (msg is! Map<String, dynamic>) throw const FormatException();
      if (msg.containsKey('error')) {
        _fail(
          'The live service returned an error. Check availability and free-tier quota.',
        );
        return;
      }
      if (msg.containsKey('setupComplete')) {
        if (status != GeminiLiveStatus.connecting) return;
        _setupDone = true;
        if (_micReady) _markConnected(generation);
        return;
      }
      final server = msg['serverContent'];
      if (server is Map<String, dynamic>) {
        if (server['inputTranscription'] is Map) {
          inputCaption = '${server['inputTranscription']['text'] ?? ''}';
        }
        if (server['outputTranscription'] is Map) {
          outputCaption = '${server['outputTranscription']['text'] ?? ''}';
        }
        if (server['interrupted'] == true) await _audio.flush();
        final turn = server['modelTurn'];
        if (turn is Map && turn['parts'] is List) {
          for (final part in turn['parts'] as List) {
            final data = part is Map ? part['inlineData'] : null;
            if (data is Map &&
                data['mimeType'] is String &&
                (data['mimeType'] as String).startsWith('audio/pcm') &&
                data['data'] is String) {
              final pcm = decodePcm(data['data'] as String);
              await _audio.play(pcm);
            }
          }
        }
        if (!_disposed && generation == _generation) notifyListeners();
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        _fail('Received an invalid live response.');
      }
    }
  }

  void _markConnected(int generation) {
    if (_disposed ||
        generation != _generation ||
        !_setupDone ||
        !_micReady ||
        status != GeminiLiveStatus.connecting) {
      return;
    }
    _setupTimer?.cancel();
    _setupTimer = null;
    _startedAt = DateTime.now();
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: maxSessionSeconds), () {
      if (generation == _generation) unawaited(stop());
    });
    _change(GeminiLiveStatus.connected);
  }

  Future<void> stop() async {
    if (_disposed ||
        status == GeminiLiveStatus.idle ||
        status == GeminiLiveStatus.ended) {
      return;
    }
    ++_generation;
    _change(GeminiLiveStatus.stopping);
    await _cleanup();
    if (!_disposed) _change(GeminiLiveStatus.ended);
  }

  Future<void> _cleanup() {
    final existing = _cleanupFuture;
    if (existing != null) return existing;
    final operation = _doCleanup();
    _cleanupFuture = operation;
    return operation.whenComplete(() {
      if (identical(_cleanupFuture, operation)) _cleanupFuture = null;
    });
  }

  Future<void> _doCleanup() async {
    _timer?.cancel();
    _timer = null;
    _setupTimer?.cancel();
    _setupTimer = null;
    _startedAt = null;
    final mic = _micSub;
    _micSub = null;
    try {
      await mic?.cancel();
    } catch (_) {}
    final subscription = _wireSub;
    _wireSub = null;
    try {
      await subscription?.cancel();
    } catch (_) {}
    final wire = _wire;
    _wire = null;
    try {
      await wire?.close();
    } catch (_) {}
    try {
      await _audio.stop();
    } catch (_) {}
    _setupDone = false;
    _micReady = false;
    cameraOn = false;
    _outboundBytes = 0;
  }

  void _fail(String message) {
    if (_disposed ||
        status == GeminiLiveStatus.error ||
        status == GeminiLiveStatus.ended ||
        status == GeminiLiveStatus.stopping) {
      return;
    }
    ++_generation;
    error = message;
    status = GeminiLiveStatus.error;
    notifyListeners();
    unawaited(_cleanup());
  }

  void _change(GeminiLiveStatus next) {
    if (_disposed) return;
    status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    _timer?.cancel();
    _setupTimer?.cancel();
    unawaited(
      _cleanup().then((_) async {
        if (_audio case final NativeLiveAudio nativeAudio) {
          await nativeAudio.disposePermanently();
        }
      }),
    );
    super.dispose();
  }
}
