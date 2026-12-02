import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/models/pi_bluetooth.dart';
import 'package:agrimind_v2/models/pi_safety_capture.dart';

void main() {
  test('safety capture page parses person and supported animal detections', () {
    final page = PiSafetyHistoryPage.fromJson(<String, dynamic>{
      'source': 'pi-local',
      'total': 1,
      'next_cursor': null,
      'storage': <String, dynamic>{
        'used_bytes': 120,
        'limit_bytes': 2000,
        'free_bytes': 3000,
        'minimum_free_bytes': 500,
        'saving_enabled': true,
        'warning': null,
      },
      'captures': <Map<String, dynamic>>[
        <String, dynamic>{
          'capture_id': 'c0486d8c-9d81-4739-bb36-2a34d7c0ab12',
          'captured_at': '2026-11-11T10:00:00Z',
          'image_bytes': 120,
          'detections': <Map<String, dynamic>>[
            <String, dynamic>{
              'label': 'person',
              'kind': 'human',
              'confidence': 0.92
            },
            <String, dynamic>{
              'label': 'cow',
              'kind': 'animal',
              'confidence': 0.81
            },
          ],
        },
      ],
    });
    expect(page.total, 1);
    expect(page.captures.single.summary, 'Person · Cow');
    expect(page.storage.savingEnabled, isTrue);
  });

  test(
      'unsupported generic anomaly labels are not accepted as human detections',
      () {
    expect(
      () => PiSafetyDetection.fromJson(<String, dynamic>{
        'label': 'intruder',
        'kind': 'human',
        'confidence': 0.8,
      }),
      throwsFormatException,
    );
  });

  test(
      'Bluetooth status parses paired speakers and user-selectable sounds/voices',
      () {
    final status = PiBluetoothStatus.fromJson(<String, dynamic>{
      'adapter': <String, dynamic>{
        'address': 'AA:BB:CC:DD:EE:FF',
        'powered': true
      },
      'paired_devices': <Map<String, dynamic>>[
        <String, dynamic>{
          'mac': 'aa:bb:cc:dd:ee:ff',
          'name': 'Farm speaker',
          'audio_sink': true,
          'paired': true,
          'connected': true,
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
    });
    expect(status.powered, isTrue);
    expect(status.pairedDevices.single.address, 'AA:BB:CC:DD:EE:FF');
    expect(status.pairedDevices.single.connected, isTrue);
    expect(status.playbackAvailable, isTrue);
    expect(status.soundChoices.map((choice) => choice.kind),
        <String>['tone', 'voice']);
    expect(status.soundChoices.last.voiceId, 'en-gb');
  });

  test('Bluetooth status rejects devices without Audio Sink verification', () {
    expect(
      () => PiBluetoothDevice.fromJson(<String, dynamic>{
        'mac': 'AA:BB:CC:DD:EE:FF',
        'name': 'Keyboard',
        'audio_sink': false,
        'paired': true,
        'connected': true,
      }),
      throwsFormatException,
    );
  });
}
