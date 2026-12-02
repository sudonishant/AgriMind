import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/models/pi_snapshot.dart';

Map<String, dynamic> status({
  String pumpState = 'off',
  bool stateKnown = true,
  bool outputVerified = true,
  bool latched = false,
  bool interlocksOk = true,
  String? timestamp,
  Map<String, dynamic>? soilEstimate,
}) =>
    <String, dynamic>{
      'service': 'agrimind-pi',
      'contract_version': 1,
      'device_id': 'pi-test',
      'timestamp': timestamp ?? DateTime.now().toUtc().toIso8601String(),
      'hardware': <String, dynamic>{'pump_output_verified': outputVerified},
      'safety': <String, dynamic>{
        'latched': latched,
        'interlocks_ok': interlocksOk,
        'faults': <String>[]
      },
      'pump': <String, dynamic>{'state': pumpState, 'state_known': stateKnown},
      'sensors': <String, dynamic>{
        'soil_moisture_15cm_pct': 33.0,
        if (soilEstimate != null) 'esp32_soil_moisture': soilEstimate,
      },
      'camera': <String, dynamic>{
        'connected': false,
        'detection_available': false,
        'detections': <String>[]
      },
    };

void main() {
  group('PiSnapshot safety gates', () {
    test('fresh verified OFF state can request both start and stop', () {
      final snapshot = PiSnapshot.fromJson(status());
      expect(snapshot.canStartPump, isTrue);
      expect(snapshot.canStopPump, isTrue);
      expect(snapshot.soilMoisture15cm, 33.0);
    });

    test('fresh ESP32 data is parsed as a calibration estimate', () {
      final snapshot = PiSnapshot.fromJson(status(soilEstimate: {
        'state': 'fresh',
        'raw_adc': 1905,
        'estimated_percent': 71,
        'category': 'wet',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'age_seconds': 2,
        'calibration': {'wet_adc': 1050, 'dry_adc': 4095},
      }));

      expect(snapshot.soilMoistureEstimate.freshness, PiSoilFreshness.fresh);
      expect(snapshot.soilMoistureEstimate.rawAdc, 1905);
      expect(snapshot.soilMoistureEstimate.estimatedPercent, 71);
      expect(snapshot.soilMoistureEstimate.category, 'wet');
      expect(snapshot.canStartPump, isTrue);
    });

    test('stale ESP32 estimates remain explicitly stale and do not alter locks',
        () {
      final snapshot = PiSnapshot.fromJson(status(soilEstimate: {
        'state': 'stale',
        'raw_adc': 1905,
        'estimated_percent': 71,
        'category': 'wet',
        'updated_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 2))
            .toIso8601String(),
        'age_seconds': 120,
        'calibration': {'wet_adc': 1050, 'dry_adc': 4095},
      }));

      expect(snapshot.soilMoistureEstimate.freshness, PiSoilFreshness.stale);
      expect(snapshot.soilMoistureEstimate.estimatedPercent, 71);
      expect(snapshot.canStartPump, isTrue);
    });

    test('missing or malformed soil data is unavailable, never zero', () {
      final missing = PiSnapshot.fromJson(status());
      final malformed = PiSnapshot.fromJson(status(soilEstimate: {
        'state': 'fresh',
        'raw_adc': 4095,
        'estimated_percent': 0,
        'category': 'dry',
        'updated_at': 'not-a-time',
        'age_seconds': 0,
        'calibration': {'wet_adc': 1050, 'dry_adc': 4095},
      }));

      expect(
          missing.soilMoistureEstimate.freshness, PiSoilFreshness.unavailable);
      expect(missing.soilMoistureEstimate.estimatedPercent, isNull);
      expect(malformed.soilMoistureEstimate.freshness,
          PiSoilFreshness.unavailable);
      expect(malformed.soilMoistureEstimate.estimatedPercent, isNull);
    });

    test('unknown pump state locks start but a fresh status permits stop', () {
      final snapshot = PiSnapshot.fromJson(status(stateKnown: false));
      expect(snapshot.canStartPump, isFalse);
      expect(snapshot.canStopPump, isTrue);
    });

    test('fresh STOP remains available under a latch or unverified output', () {
      expect(PiSnapshot.fromJson(status(latched: true)).canStopPump, isTrue);
      expect(PiSnapshot.fromJson(status(outputVerified: false)).canStopPump,
          isTrue);
    });

    test(
        'unverified output, safety latch, or unsafe interlocks keep start locked',
        () {
      expect(PiSnapshot.fromJson(status(outputVerified: false)).canStartPump,
          isFalse);
      expect(PiSnapshot.fromJson(status(latched: true)).canStartPump, isFalse);
      expect(PiSnapshot.fromJson(status(interlocksOk: false)).canStartPump,
          isFalse);
    });

    test('stale telemetry cannot enable a start or stop request', () {
      final old = DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 5))
          .toIso8601String();
      final snapshot =
          PiSnapshot.fromJson(status(pumpState: 'on', timestamp: old));
      expect(snapshot.hasFreshTimestamp, isFalse);
      expect(snapshot.canStartPump, isFalse);
      expect(snapshot.canStopPump, isFalse);
    });

    test('a far-future server clock cannot unlock pump controls', () {
      final future = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 2))
          .toIso8601String();
      final snapshot = PiSnapshot.fromJson(status(timestamp: future));
      expect(snapshot.hasFreshTimestamp, isFalse);
      expect(snapshot.canStartPump, isFalse);
      expect(snapshot.canStopPump, isFalse);
    });

    test('server must identify the documented AgriMind contract', () {
      expect(
        () => PiSnapshot.fromJson(
            <String, dynamic>{'service': 'other', 'contract_version': 1}),
        throwsFormatException,
      );
    });
  });
}
