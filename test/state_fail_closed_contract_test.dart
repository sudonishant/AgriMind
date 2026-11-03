import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrimind_app/models/agrimind_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 1, 10, 12);
  late AgriMindState state;

  Future<void> setUpStorage() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  }

  Map<String, dynamic> statusPayload({bool pumpRunning = false}) => {
    'system': 'AgriMind API',
    'mode': 'simulation',
    'simulated': true,
    'hardware_actuation_available': false,
    'telemetry_source': 'authenticated_simulated_ingest',
    'telemetry_updated_at': now.toIso8601String(),
    'pump': {
      'is_running': pumpRunning,
      'is_autopilot': false,
      'has_tripped': false,
      'active_fault': 'NONE',
    },
    'telemetry': {
      'soil_15cm': 20.0,
      'soil_30cm': 24.0,
      'flow_lpm': 180.0,
      'pressure_bar': 2.8,
      'motor_current_a': 14.2,
      'voltage_v': 415.0,
      'litres_today': 0,
      'kwh_today': 0.0,
    },
    'weather': {
      'available': true,
      'simulated': false,
      'rain_prob_72h': 15,
      'rain_mm': 0.0,
    },
  };

  Map<String, dynamic> hardwareStatusPayload({
    bool pumpRunning = true,
    bool tripped = false,
  }) => {
    'system': 'AgriMind API',
    'mode': 'hardware',
    'simulated': false,
    'hardware_actuation_available': true,
    'is_simulation_mode': false,
    'pump_state_known': true,
    'pump_state_simulated': false,
    'physical_pump_output_verified': false,
    'telemetry_source': 'trusted_sensor_reader',
    'telemetry_updated_at': now.toIso8601String(),
    'sensor_data_fresh': true,
    'edge_status': {
      'connected': true,
      'mode': 'hardware',
      'simulated': false,
      'pump': {
        'connected': true,
        'configured': true,
        'is_running': pumpRunning,
        'has_tripped': tripped,
        'active_fault': tripped ? 'BOOT_INTERLOCK' : null,
        'physical_output_verified': false,
        'unavailable_reason': null,
      },
      'sensor_telemetry': {
        'available': true,
        'fresh': true,
        'observed_at': now.toIso8601String(),
        'source': 'trusted_sensor_reader',
      },
      'camera': {'connected': true, 'configured': true},
      'physical_output_verification': false,
    },
    'decision': {'recommendation_only': true},
  };

  setUp(() async {
    await setUpStorage();
    state = AgriMindState(clock: () => now);
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    state.setFieldAreaAcres(2);
    state.setCropName('Wheat');
    state.addNewField(
      name: 'Fixture field B',
      areaAcres: 3.5,
      cropName: 'Tomato',
      soilType: 'Loam',
      soilPh: 6.5,
    );
    state.switchField(0);
  });

  tearDown(() => state.dispose());

  test(
    'unconfigured field readings and histories are not treated as live data',
    () {
      expect(state.currentFieldSensorDataFresh, isFalse);
      expect(state.decisionStatus, DecisionStatus.sensorUnavailable);
      expect(state.decisionHistory, isEmpty);
      expect(state.wildlifeLog, isEmpty);
      expect(state.isPiConnected, isFalse);
      expect(state.pumpStateKnown, isFalse);
      expect(state.isPumpRunning, isFalse);
    },
  );

  test(
    'invalid and stale moisture readings fail closed without mutating values',
    () {
      final original = state.soilMoisture15cm;
      expect(state.setSoilMoisture15cm(double.nan), isFalse);
      expect(state.setSoilMoisture15cm(100.01), isFalse);
      expect(state.soilMoisture15cm, original);
      expect(
        state.setSoilMoisture15cm(
          20,
          observedAt: now.subtract(const Duration(minutes: 16)),
        ),
        isTrue,
      );
      expect(state.setSoilMoisture30cm(22, observedAt: now), isTrue);
      expect(state.currentFieldSensorDataFresh, isFalse);
      expect(state.decisionStatus, DecisionStatus.sensorUnavailable);
    },
  );

  test(
    'only verified HTTPS settings can connect and API key is never exposed',
    () async {
      expect(
        await state.configurePiConnection(
          httpsUrl: 'http://localhost:8000',
          bearerToken: 'x',
        ),
        isFalse,
      );
      expect(
        await state.configurePiConnection(
          httpsUrl: 'https://api.example.test',
          bearerToken: '',
        ),
        isFalse,
      );
      expect(state.isPiConnected, isFalse);
      expect(state.hasApiCredentials, isFalse);
    },
  );

  test('authenticated API simulation is labeled; field data freshness remains per-field', () async {
    state.dispose();
    state = AgriMindState(
      clock: () => now,
      httpClient: MockClient((request) async {
        expect(request.url.scheme, 'https');
        expect(request.headers['x-api-key'], 'test-key');
        if (request.url.path.endsWith('/api/pi/camera/frame')) {
          expect(request.headers['accept'], 'image/jpeg');
          return http.Response.bytes(
            [0xff, 0xd8, 0xff, 0xd9],
            200,
            headers: {'content-type': 'image/jpeg'},
          );
        }
        return http.Response(
          jsonEncode(statusPayload()),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    expect(
      await state.configurePiConnection(
        httpsUrl: 'https://api.example.test',
        bearerToken: 'test-key',
      ),
      isTrue,
    );
    await state.scanAndConnectPi();
    expect(
      state.isPiConnected,
      isTrue,
    ); // API only; simulated backend, not Pi attachment.
    expect(state.isSimulationMode, isTrue);
    expect(state.isHardwareActuationAvailable, isFalse);
    expect(state.physicalPumpOutputVerified, isFalse);
    expect(state.currentFieldSensorDataFresh, isTrue);
    expect(state.currentFieldSensorDataSimulated, isTrue);
    expect(await state.fetchAuthenticatedPiSnapshot(), [
      0xff,
      0xd8,
      0xff,
      0xd9,
    ]);
    state.switchField(1);
    expect(state.currentFieldSensorDataFresh, isFalse);
    state.switchField(0);
    expect(state.currentFieldSensorDataFresh, isTrue);
  });

  test('pump changes only after acknowledged response; cannot switch fields while pump runs', () async {
    state.dispose();
    state = AgriMindState(
      clock: () => now,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/status')) {
          return http.Response(
            jsonEncode(statusPayload()),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/api/pump/toggle')) {
          expect(request.headers['x-api-key'], 'test-key');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'is_pump_running': body['is_running'],
              'mode': 'simulation',
              'simulated': true,
              'physical_output_verified': false,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('not found', 404);
      }),
    );
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    await state.configurePiConnection(
      httpsUrl: 'https://api.example.test',
      bearerToken: 'test-key',
    );
    await state.scanAndConnectPi();
    // A labeled simulation can start from OFF without pretending that an OFF
    // pump already has live positive flow. It never verifies physical output.
    expect(await state.setPumpManual(true), isTrue);
    expect(state.isPumpRunning, isTrue);
    expect(state.pumpStateIsSimulated, isTrue);
    final fieldIndex = state.currentFieldIndex;
    state.switchField(1);
    expect(state.currentFieldIndex, fieldIndex);
    expect(await state.setPumpManual(false), isTrue);
    expect(state.isPumpRunning, isFalse);
  });

  test('hardware API response decodes nested edge pump status without inventing soil data', () async {
    state.dispose();
    state = AgriMindState(
      clock: () => now,
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode(hardwareStatusPayload()),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    await state.configurePiConnection(
      httpsUrl: 'https://api.example.test',
      bearerToken: 'test-key',
    );
    await state.scanAndConnectPi();
    expect(state.isPiConnected, isTrue);
    expect(state.isSimulationMode, isFalse);
    expect(state.isHardwareActuationAvailable, isTrue);
    expect(state.pumpStateKnown, isTrue);
    expect(state.isPumpRunning, isTrue);
    expect(state.physicalPumpOutputVerified, isFalse);
    expect(state.currentFieldSensorDataFresh, isFalse);
  });

  test('fault latch survives field switching and cannot be cleared by toggling pump', () async {
    state.triggerFault(FaultType.dryRun);
    state.switchField(1);
    expect(state.hasTripped, isTrue);
    expect(state.activeFault, FaultType.dryRun);
    expect(await state.togglePumpManual(), isFalse);
    expect(state.hasTripped, isTrue);
    expect(await state.resetFault(), isFalse);
    expect(
      await state.resetFault(hardwareConfirmedSafe: true),
      isFalse,
    ); // no fresh safe readings
    expect(state.hasTripped, isTrue);
  });

  test(
    'hardware start and stop accept actual edge acknowledgement keys',
    () async {
      state.dispose();
      state = AgriMindState(
        clock: () => now,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/status')) {
            return http.Response(
              jsonEncode(hardwareStatusPayload(pumpRunning: false)),
              200,
            );
          }
          expect(request.url.path, '/api/pump/toggle');
          final desired =
              (jsonDecode(request.body) as Map<String, dynamic>)['is_running'];
          return http.Response(
            jsonEncode({
              'is_running': desired,
              'mode': 'hardware',
              'simulated': false,
              'physical_output_verified': false,
            }),
            200,
          );
        }),
      );
      await state.restorePiConfiguration();
      if (state.fields.length < 2) {
        state.addNewField(
          name: 'Fixture field B',
          areaAcres: 3.5,
          cropName: 'Tomato',
          soilType: 'Loam',
          soilPh: 6.5,
        );
        state.switchField(0);
      }
      await state.configurePiConnection(
        httpsUrl: 'https://api.example.test',
        bearerToken: 'test-key',
      );
      await state.scanAndConnectPi();
      expect(await state.setPumpManual(true), isTrue);
      expect(state.isPumpRunning, isTrue);
      expect(state.pumpStateIsSimulated, isFalse);
      expect(state.physicalPumpOutputVerified, isFalse);
      expect(await state.setPumpManual(false), isTrue);
      expect(state.isPumpRunning, isFalse);
    },
  );

  test('hardware boot interlock resets without inventing soil measurements or starting pump', () async {
    state.dispose();
    state = AgriMindState(
      clock: () => now,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/status')) {
          return http.Response(
            jsonEncode(
              hardwareStatusPayload(pumpRunning: false, tripped: true),
            ),
            200,
          );
        }
        expect(request.url.path, '/api/pump/reset-fault');
        return http.Response(
          jsonEncode({
            'is_running': false,
            'is_pump_running': false,
            'has_tripped': false,
            'mode': 'hardware',
            'simulated': false,
            'physical_output_verified': false,
          }),
          200,
        );
      }),
    );
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    await state.configurePiConnection(
      httpsUrl: 'https://api.example.test',
      bearerToken: 'test-key',
    );
    await state.scanAndConnectPi();
    expect(state.hasTripped, isTrue);
    expect(state.currentFieldSensorDataFresh, isFalse);
    expect(await state.setPumpManual(true), isFalse);
    expect(await state.resetFault(), isFalse);
    expect(await state.resetFault(hardwareConfirmedSafe: true), isTrue);
    expect(state.hasTripped, isFalse);
    expect(state.isPumpRunning, isFalse);
  });

  test('failed pump acknowledgement marks command outcome unknown', () async {
    state.dispose();
    state = AgriMindState(
      clock: () => now,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/status')) {
          return http.Response(
            jsonEncode(hardwareStatusPayload(pumpRunning: false)),
            200,
          );
        }
        return http.Response('controller unreachable', 503);
      }),
    );
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    await state.configurePiConnection(
      httpsUrl: 'https://api.example.test',
      bearerToken: 'test-key',
    );
    await state.scanAndConnectPi();
    expect(state.pumpStateKnown, isTrue);
    expect(await state.setPumpManual(true), isFalse);
    expect(state.pumpStateKnown, isFalse);
    expect(state.piConnectionError, contains('outcome unknown'));
    expect(state.physicalPumpOutputVerified, isFalse);
  });

  test(
    'connection and known pump status expire when API observations are stale',
    () async {
      var currentTime = now;
      state.dispose();
      state = AgriMindState(
        clock: () => currentTime,
        httpClient: MockClient(
          (request) async =>
              http.Response(jsonEncode(hardwareStatusPayload()), 200),
        ),
      );
      await state.restorePiConfiguration();
      if (state.fields.length < 2) {
        state.addNewField(
          name: 'Fixture field B',
          areaAcres: 3.5,
          cropName: 'Tomato',
          soilType: 'Loam',
          soilPh: 6.5,
        );
        state.switchField(0);
      }
      await state.configurePiConnection(
        httpsUrl: 'https://api.example.test',
        bearerToken: 'test-key',
      );
      await state.scanAndConnectPi();
      expect(state.pumpStateKnown, isTrue);
      currentTime = currentTime.add(const Duration(seconds: 31));
      expect(state.isPiConnected, isFalse);
      expect(state.pumpStateKnown, isFalse);
      expect(await state.setPumpManual(true), isFalse);
    },
  );

  test('safety latch remains active after app state reconstruction', () async {
    state.triggerFault(FaultType.dryRun);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    state.dispose();
    state = AgriMindState(clock: () => now);
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    expect(state.hasTripped, isTrue);
    expect(state.activeFault, FaultType.dryRun);
    expect(await state.setPumpManual(true), isFalse);
  });

  test('planning calibration never masquerades as live measured flow', () {
    expect(state.setConfiguredPlanningFlowLpm(double.nan), isFalse);
    expect(state.setConfiguredPlanningFlowLpm(0), isFalse);
    expect(state.setConfiguredPlanningFlowLpm(10001), isFalse);
    expect(state.setConfiguredPlanningFlowLpm(180), isTrue);
    expect(state.irrigationPlanningFlowLpm, 180);
    expect(state.flowRateLpm, 0);
    expect(state.pumpStateKnown, isFalse);
  });

  test(
    'gross litres and runtime use backend units and never silently clamp',
    () {
      final volume = AgriMindState.computeGrossIrrigationLitres(
        netDepthMm: 10,
        areaAcres: 2,
      );
      expect(volume, closeTo(10 * 2 * 4046.8564224 / 0.75, 1e-9));
      expect(
        AgriMindState.computeIrrigationRuntimeMinutes(
          targetLitres: volume,
          flowRateLpm: 180,
        ),
        (volume / 180).ceil(),
      );
      expect(
        () => AgriMindState.computeIrrigationRuntimeMinutes(
          targetLitres: 100,
          flowRateLpm: 0,
        ),
        throwsArgumentError,
      );
    },
  );

  test('farm profile, selected field, language, and onboarding persist without sensor freshness', () async {
    state.addNewField(
      name: 'New field',
      areaAcres: 1.25,
      cropName: 'Maize',
      soilType: 'Loam',
      soilPh: 6.4,
    );
    state.setSoilMoisture15cm(20, observedAt: now);
    state.setSoilMoisture30cm(24, observedAt: now);
    state.setConfiguredPlanningFlowLpm(200);
    state.toggleLanguage();
    state.nextSetupStep();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    state.dispose();

    state = AgriMindState(clock: () => now);
    await state.restorePiConfiguration();
    if (state.fields.length < 2) {
      state.addNewField(
        name: 'Fixture field B',
        areaAcres: 3.5,
        cropName: 'Tomato',
        soilType: 'Loam',
        soilPh: 6.5,
      );
      state.switchField(0);
    }
    expect(state.currentField.name, 'New field');
    expect(state.currentField.cropName, 'Maize');
    expect(state.isHindi, isFalse);
    expect(state.setupWizardStep, 1);
    expect(state.configuredPlanningFlowLpm, 200);
    expect(
      state.currentFieldSensorDataFresh,
      isFalse,
    ); // timestamps/measurements never persisted as live
  });

  test('wildlife demos never claim measured retreat or physical output', () {
    state.simulateWildlifeEncounter('Nilgai');
    expect(state.wildlifeDetectionActive, isFalse);
    expect(state.isUltrasonicPlaying, isFalse);
    expect(state.isPredatorCallPlaying, isFalse);
    expect(state.isStrobeFlashing, isFalse);
    expect(state.wildlifeLog.single.animal, contains('SIMULATION'));
    expect(state.wildlifeLog.single.actionTaken, contains('no real detection'));
    expect(state.wildlifeLog.single.timeToRetreatSec, 0);
  });

  test('manual rainfall cannot masquerade as fresh provider weather', () {
    state.setRainProbability72h(90);
    state.setRainForecastMm(30);
    expect(state.isWeatherDataFresh, isFalse);
    expect(state.weatherSource, contains('Manual simulation'));
    expect(state.decisionLitres, 0);
  });
}
