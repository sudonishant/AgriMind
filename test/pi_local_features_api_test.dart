import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/pi_api_client.dart';

const _captureId = 'c0486d8c-9d81-4739-bb36-2a34d7c0ab12';
const _speaker = 'AA:BB:CC:DD:EE:FF';

void main() {
  late HttpServer server;
  late PiApiClient api;
  final requests = <String>[];
  final bodies = <String, Map<String, dynamic>>{};

  setUp(() async {
    requests.clear();
    bodies.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(
          '${request.method} $path ${request.headers.value(HttpHeaders.authorizationHeader)}');
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) {
        bodies['${request.method} $path'] =
            jsonDecode(raw) as Map<String, dynamic>;
      }

      if (path == '/api/safety/history' && request.method == 'GET') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, dynamic>{
          'source': 'pi-local',
          'total': 1,
          'next_cursor': null,
          'storage': <String, dynamic>{
            'used_bytes': 120,
            'limit_bytes': 2048,
            'free_bytes': 4096,
            'minimum_free_bytes': 512,
            'saving_enabled': true,
            'warning': null,
          },
          'captures': <Map<String, dynamic>>[
            <String, dynamic>{
              'capture_id': _captureId,
              'captured_at': '2026-11-11T10:00:00Z',
              'image_bytes': 120,
              'detections': <Map<String, dynamic>>[
                <String, dynamic>{
                  'label': 'person',
                  'kind': 'human',
                  'confidence': 0.9
                },
              ],
            },
          ],
        }));
      } else if (path == '/api/safety/history/$_captureId/image' &&
          request.method == 'GET') {
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(<int>[0xff, 0xd8, 0xff, 0x01, 0xff, 0xd9]);
      } else if (path == '/api/safety/history/$_captureId' &&
          request.method == 'DELETE') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(
            <String, dynamic>{'deleted': true, 'capture_id': _captureId}));
      } else if (path == '/api/bluetooth/status' && request.method == 'GET') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, dynamic>{
          'adapter': <String, dynamic>{
            'address': '00:11:22:33:44:55',
            'powered': true
          },
          'paired_devices': <Map<String, dynamic>>[
            <String, dynamic>{
              'mac': _speaker,
              'name': 'Farm speaker',
              'audio_sink': true,
              'paired': true,
              'connected': true
            },
          ],
          'audio': <String, dynamic>{
            'playback_available': true,
            'reason': null,
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'tone_440',
                'label': 'Test tone 440 Hz',
                'kind': 'tone'
              },
              <String, dynamic>{
                'id': 'voice_en-gb',
                'label': 'Voice en-gb',
                'kind': 'voice',
                'voice_id': 'en-gb'
              },
            ],
          },
          'automatic_alerts_enabled': false,
          'hardware_triggers_enabled': false,
        }));
      } else if (path == '/api/bluetooth/scan' && request.method == 'POST') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, dynamic>{
          'scan_seconds': 6,
          'devices': <Map<String, dynamic>>[
            <String, dynamic>{
              'mac': _speaker,
              'name': 'Farm speaker',
              'audio_sink': true,
              'paired': true,
              'connected': true
            },
          ],
        }));
      } else if (path.startsWith('/api/bluetooth/') &&
          request.method == 'POST') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, dynamic>{
          'ok': true,
          'played': path.endsWith('/test-play')
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"error":"not found"}');
      }
      await request.response.close();
    });
    api = PiApiClient.testing(
      endpoint: 'http://127.0.0.1:${server.port}',
      token: 'test-owner-token',
      httpClient: HttpClient(),
    );
  });

  tearDown(() async {
    api.dispose();
    await server.close(force: true);
  });

  test(
      'Safety history images and manual deletion stay authenticated and Pi-local',
      () async {
    final page = await api.fetchSafetyHistory(limit: 5);
    expect(page.captures.single.summary, 'Person');
    expect(page.storage.savingEnabled, isTrue);
    expect(await api.fetchSafetyCaptureImage(_captureId),
        <int>[0xff, 0xd8, 0xff, 0x01, 0xff, 0xd9]);
    await api.deleteSafetyCapture(_captureId);

    expect(requests, hasLength(3));
    expect(requests.every((line) => line.endsWith('Bearer test-owner-token')),
        isTrue);
    expect(
        requests.every((line) => line.contains('/api/safety/history')), isTrue);
    expect(requests.any((line) => line.contains('/api/camera/frame')), isFalse);
  });

  test(
      'Bluetooth status and manual controls call explicit authenticated Pi routes',
      () async {
    final status = await api.fetchBluetoothStatus();
    expect(status.playbackAvailable, isTrue);
    expect(status.pairedDevices.single.connected, isTrue);
    expect(status.soundChoices.last.voiceId, 'en-gb');

    final scan = await api.scanBluetooth(durationSeconds: 6);
    expect(scan.single.address, _speaker);
    await api.pairBluetoothDevice(_speaker);
    await api.connectBluetoothDevice(_speaker);
    await api.disconnectBluetoothDevice(_speaker);
    await api.playBluetoothTest(
      address: _speaker,
      choice: status.soundChoices.last,
    );

    expect(requests.where((line) => line.contains('/api/bluetooth/test-play')),
        hasLength(1));
    expect(bodies['POST /api/bluetooth/test-play'], <String, dynamic>{
      'address': _speaker,
      'sound_id': 'voice_en-gb',
      'voice_id': 'en-gb',
    });
    expect(requests.every((line) => line.endsWith('Bearer test-owner-token')),
        isTrue);
  });

  test(
      'invalid capture and Bluetooth values are rejected before network access',
      () async {
    final count = requests.length;
    await expectLater(
        api.fetchSafetyCaptureImage('../bad'), throwsArgumentError);
    await expectLater(api.deleteSafetyCapture('../bad'), throwsArgumentError);
    await expectLater(
        api.scanBluetooth(durationSeconds: 2), throwsArgumentError);
    await expectLater(
      api.pairBluetoothDevice('not-a-mac'),
      throwsArgumentError,
    );
    expect(requests.length, count);
  });
}
