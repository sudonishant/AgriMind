import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/services/gemini_live_service.dart';

class FakeAudio implements LiveAudio {
  bool stopped = false;
  final List<Uint8List> played = <Uint8List>[];
  @override
  Future<Stream<Uint8List>> startMicrophone() async =>
      const Stream<Uint8List>.empty();
  @override
  Future<void> startSpeaker() async {}
  @override
  Future<void> play(Uint8List pcm) async {
    played.add(pcm);
  }

  @override
  Future<void> flush() async {}
  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class NoEmailTestState extends AgriMindState {}

class FakeWire implements LiveWire {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  final List<String> sent = <String>[];
  bool closed = false;
  @override
  Stream<dynamic> get messages => controller.stream;
  @override
  Future<void> send(String message) async {
    sent.add(message);
  }

  @override
  Future<void> close() async {
    closed = true;
    await controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('GeminiLiveService safeguards', () {
    test('PCM base64 decoding preserves signed 16-bit little-endian bytes', () {
      final pcm = GeminiLiveService.decodePcm('AP8=');
      expect(pcm, Uint8List.fromList([0, 255]));
    });
    test('rejects oversized and odd-length PCM frames', () {
      expect(
        () => GeminiLiveService.decodePcm('AAE=', maxBytes: 1),
        throwsFormatException,
      );
      expect(() => GeminiLiveService.decodePcm('AA=='), throwsFormatException);
    });
    test('websocket URL only accepts the exact Google constrained endpoint and appends token', () {
      const path =
          'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';
      final uri = GeminiLiveService.safeWebSocketUri(path, 'temporary-token');
      expect(uri.host, 'generativelanguage.googleapis.com');
      expect(uri.queryParameters['access_token'], 'temporary-token');
      expect(
        () =>
            GeminiLiveService.safeWebSocketUri('wss://evil.example/$path', 'x'),
        throwsFormatException,
      );
      expect(
        () => GeminiLiveService.safeWebSocketUri(
          '$path?redirect=https://evil.example',
          'x',
        ),
        throwsFormatException,
      );
      expect(
        () => GeminiLiveService.safeWebSocketUri(path, ''),
        throwsFormatException,
      );
    });
    test(
      'offline start reports a safe local error and disposal stops audio',
      () async {
        final audio = FakeAudio();
        final service = GeminiLiveService(state: AgriMindState(), audio: audio);
        await service.start(consent: true, context: 'Field profile');
        expect(service.status, GeminiLiveStatus.error);
        expect(service.error, isNot(contains('https://')));
        expect(service.error, isNot(contains('token')));
        service.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(audio.stopped, isTrue);
      },
    );
    test('rejects start without consent before any network call', () async {
      var requested = false;
      final service = GeminiLiveService(
        state: AgriMindState(),
        audio: FakeAudio(),
        requestSession: (_) async {
          requested = true;
          return <String, dynamic>{};
        },
      );
      await expectLater(
        service.start(consent: false, context: ''),
        throwsStateError,
      );
      expect(requested, isFalse);
      service.dispose();
    });
    test('reports connected only after setupComplete and parses transcripts and audio', () async {
      final state = NoEmailTestState();
      final audio = FakeAudio();
      final wire = FakeWire();
      Map<String, dynamic>? posted;
      final service = GeminiLiveService(
        state: state,
        audio: audio,
        requestSession: (body) async {
          posted = body;
          return <String, dynamic>{
            'token': 'ephemeral-test-token',
            'model': 'gemini-3.1-flash-live-preview',
            'websocket_url': 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained',
            'setup': <String, dynamic>{
              'model': 'models/gemini-3.1-flash-live-preview',
              'generationConfig': <String, dynamic>{
                'responseModalities': <String>['AUDIO'],
              },
              'systemInstruction': <String, dynamic>{
                'parts': <Map<String, String>>[
                  {'text': 'Farm helper'},
                ],
              },
              'inputAudioTranscription': <String, dynamic>{},
              'outputAudioTranscription': <String, dynamic>{},
            },
          };
        },
        connect: (uri) async {
          expect(uri.queryParameters['access_token'], 'ephemeral-test-token');
          return wire;
        },
      );
      await service.start(consent: true, context: 'Farm profile');
      expect(posted!.keys.toSet(), {'language', 'context', 'consent'});
      expect(posted!['language'], 'hi');
      expect(service.status, GeminiLiveStatus.connecting);
      final sentSetup = jsonDecode(wire.sent.single) as Map<String, dynamic>;
      expect(sentSetup.containsKey('setup'), isTrue);
      expect(GeminiLiveService.maxSessionSeconds, 300);
      wire.controller.add(jsonEncode({'setupComplete': <String, dynamic>{}}));
      await Future<void>.delayed(Duration.zero);
      expect(service.status, GeminiLiveStatus.connected);
      wire.controller.add(
        jsonEncode({
          'serverContent': {
            'inputTranscription': {'text': 'नमस्ते'},
            'outputTranscription': {'text': 'नमस्कार'},
            'modelTurn': {
              'parts': [
                {
                  'inlineData': {
                    'mimeType': 'audio/pcm;rate=24000',
                    'data': 'AP8=',
                  },
                },
              ],
            },
          },
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(service.inputCaption, 'नमस्ते');
      expect(service.outputCaption, 'नमस्कार');
      expect(audio.played.single, Uint8List.fromList([0, 255]));
      await service.stop();
      expect(wire.closed, isTrue);
      expect(audio.stopped, isTrue);
    });

    test('stop during delayed session request prevents socket and microphone resurrection', () async {
      final gate = Completer<Map<String, dynamic>>();
      final audio = FakeAudio();
      var connected = false;
      final service = GeminiLiveService(
        state: NoEmailTestState(),
        audio: audio,
        requestSession: (_) => gate.future,
        connect: (_) async {
          connected = true;
          return FakeWire();
        },
      );
      final starting = service.start(consent: true, context: 'Farm');
      await Future<void>.delayed(Duration.zero);
      await service.stop();
      gate.complete(<String, dynamic>{});
      await starting;
      expect(connected, isFalse);
      expect(audio.stopped, isTrue);
      expect(service.status, GeminiLiveStatus.ended);
      service.dispose();
    });

    test(
      'dispose while start request is pending cannot resurrect a call',
      () async {
        final gate = Completer<Map<String, dynamic>>();
        var connected = false;
        final service = GeminiLiveService(
          state: NoEmailTestState(),
          audio: FakeAudio(),
          requestSession: (_) => gate.future,
          connect: (_) async {
            connected = true;
            return FakeWire();
          },
        );
        final starting = service.start(consent: true, context: 'Farm');
        await Future<void>.delayed(Duration.zero);
        service.dispose();
        gate.complete(<String, dynamic>{});
        await starting;
        expect(connected, isFalse);
        expect(service.status, isNot(GeminiLiveStatus.connected));
      },
    );
  });
}
