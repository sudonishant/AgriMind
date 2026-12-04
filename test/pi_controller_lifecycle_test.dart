import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/controllers/pi_controller.dart';
import 'package:agrimind_v2/services/pi_api_client.dart';

/// In-memory secure storage so the controller can persist config in a unit test
/// without platform channels (same pattern as cloud_sync_controller_test.dart).
class _MemoryStorage extends FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(
          {required String key,
          IOSOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          MacOsOptions? mOptions,
          WindowsOptions? wOptions}) async =>
      values[key];

  @override
  Future<void> write(
      {required String key,
      required String? value,
      IOSOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      MacOsOptions? mOptions,
      WindowsOptions? wOptions}) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete(
      {required String key,
      IOSOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      MacOsOptions? mOptions,
      WindowsOptions? wOptions}) async {
    values.remove(key);
  }
}

Map<String, dynamic> _status() => <String, dynamic>{
      'service': 'agrimind-pi',
      'contract_version': 1,
      'device_id': 'pi-test',
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'hardware': <String, dynamic>{'pump_output_verified': true},
      'safety': <String, dynamic>{
        'latched': false,
        'interlocks_ok': true,
        'faults': <String>[],
      },
      'pump': <String, dynamic>{'state': 'off', 'state_known': true},
      'sensors': <String, dynamic>{'soil_moisture_15cm_pct': 33.0},
      'camera': <String, dynamic>{
        'connected': false,
        'detection_available': false,
        'detections': <String>[],
      },
    };

void main() {
  late HttpServer server;
  late PiController controller;
  int statusCalls = 0;
  int frameCalls = 0;
  bool disposed = false;

  void disposeController() {
    if (!disposed) {
      disposed = true;
      controller.dispose();
    }
  }

  setUp(() async {
    statusCalls = 0;
    frameCalls = 0;
    disposed = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      if (request.uri.path == '/api/status') {
        statusCalls++;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(_status()));
      } else if (request.uri.path == '/api/camera/annotated-frame') {
        frameCalls++;
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, dynamic>{'error': 'not found'}));
      }
      await request.response.close();
    });

    final api = PiApiClient(storage: _MemoryStorage(), httpClient: HttpClient());
    controller = PiController(api: api);
  });

  tearDown(() async {
    disposeController();
    await server.close(force: true);
  });

  test('connect loads a snapshot and marks the controller connected', () async {
    await controller.connect(
        address: 'http://127.0.0.1:${server.port}', token: 'test-token');
    expect(controller.connected, isTrue);
    expect(controller.snapshot, isNotNull);
    expect(controller.lastError, isNull);
  });

  test('status polling is idempotent and stops after dispose', () async {
    await controller.connect(
        address: 'http://127.0.0.1:${server.port}', token: 'test-token');
    controller.startPolling();
    controller.startPolling(); // must not stack a second timer
    final afterConnect = statusCalls;
    expect(afterConnect, greaterThanOrEqualTo(1));

    disposeController();
    final afterDispose = statusCalls;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(statusCalls, afterDispose, reason: 'dispose must cancel the poller');
  });

  test('camera preview polling can be stopped without leaking a timer', () async {
    await controller.connect(
        address: 'http://127.0.0.1:${server.port}', token: 'test-token');
    controller.startCameraPreviewPolling();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    controller.stopCameraPreviewPolling();
    expect(frameCalls, greaterThanOrEqualTo(1));

    final settled = frameCalls;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(frameCalls, settled, reason: 'stopped preview must not keep fetching');
  });

  test('pump gating follows the snapshot safety contract', () async {
    await controller.connect(
        address: 'http://127.0.0.1:${server.port}', token: 'test-token');
    expect(controller.canStart, isTrue);
    expect(controller.canStop, isTrue);
  });
}
