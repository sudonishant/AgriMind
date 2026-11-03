import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('email accepts one bounded address and rejects headers/lists', () {
    expect(AgriMindState.isValidAlertEmail('farmer@example.org'), isTrue);
    expect(
      AgriMindState.isValidAlertEmail(' farmer+pi@sub.example.org '),
      isTrue,
    );
    expect(AgriMindState.isValidAlertEmail('a@b.co,second@b.co'), isFalse);
    expect(AgriMindState.isValidAlertEmail('a@b.co\r\nBcc:x@y.co'), isFalse);
    expect(AgriMindState.isValidAlertEmail('not-an-email'), isFalse);
    expect(AgriMindState.isValidAlertEmail('x' * 255 + '@a.co'), isFalse);
  });

  test('alerts default off; enablement requires consent and valid email', () {
    final state = AgriMindState();
    expect(state.alertEnabled, isFalse);
    expect(state.setAlertEnabled(true), isFalse);
    expect(state.setAlertRecipient(''), isTrue);
    state.setAlertConsent(true);
    expect(state.setAlertEnabled(true), isFalse);
    expect(state.setAlertRecipient('a@example.org'), isTrue);
    expect(state.setAlertEnabled(true), isTrue);
    expect(state.alertEnabled, isTrue);
    state.setAlertConsent(false);
    expect(state.alertEnabled, isFalse);
    state.dispose();
  });

  test(
    'locally saved alert preferences restore without ownership claims',
    () async {
      final state = AgriMindState(
        httpClient: MockClient(
          (_) async => throw StateError('unexpected network'),
        ),
      );
      state.setAlertRecipient('farmer@example.org');
      state.setAlertConsent(true);
      state.setAlertEnabled(true);
      expect(await state.saveAlertSettings(), isFalse);
      expect(state.alertEmailSyncStatus, contains('pending'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      state.dispose();

      final restored = AgriMindState(
        httpClient: MockClient(
          (_) async => throw StateError('unexpected network'),
        ),
      );
      await restored.restorePiConfiguration();
      expect(restored.alertRecipient, 'farmer@example.org');
      expect(restored.alertEnabled, isTrue);
      expect(restored.alertConsent, isTrue);
      expect(restored.alertEmailSyncStatus, isNot(contains('verified')));
      restored.dispose();
    },
  );

  test('legacy OTP ownership markers are discarded on restore', () async {
    SharedPreferences.setMockInitialValues({
      'agrimind.email.verified_for': 'owner@example.org',
      'agrimind.email.verified_endpoint': 'https://api.example.test',
    });
    final state = AgriMindState();
    await state.restorePiConfiguration();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('agrimind.email.verified_for'), isFalse);
    expect(prefs.containsKey('agrimind.email.verified_endpoint'), isFalse);
    state.dispose();
  });

  test('location starts unavailable without fictional coordinates', () {
    final state = AgriMindState();
    expect(state.weatherLat.isFinite, isFalse);
    expect(state.weatherLon.isFinite, isFalse);
    expect(state.hasWeatherLocation, isFalse);
    expect(state.weatherRegion, 'Unavailable');
    state.dispose();
  });

  test('onboarding can finish with email and alerts omitted', () {
    final state = AgriMindState();
    state.nextSetupStep();
    state.nextSetupStep();
    state.nextSetupStep();
    state.nextSetupStep();
    expect(state.showSetupWizard, isFalse);
    expect(state.alertRecipient, isEmpty);
    expect(state.alertEnabled, isFalse);
    state.dispose();
  });

  test('check-now offline does not claim an email was sent', () async {
    var requests = 0;
    final state = AgriMindState(
      httpClient: MockClient((_) async {
        requests++;
        throw StateError('unexpected request');
      }),
    );
    final result = await state.checkAlertsNow();
    expect(result, isNull);
    expect(requests, 0);
    expect(state.alertEmailSyncStatus.toLowerCase(), contains('unavailable'));
    expect(
      state.alertEmailSyncStatus,
      isNot(matches(RegExp(r'\bsent\b', caseSensitive: false))),
    );
    state.dispose();
  });

  test(
    'HTTPS alert settings use owner API credential and do not request OTP',
    () async {
      final requests = <http.Request>[];
      final state = AgriMindState(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/api/alerts/settings')) {
            return http.Response(
              '{"recipient_email":"farmer+pi@example.org","enabled":false,"ready":false}',
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await state.restorePiConfiguration();
      expect(
        await state.configurePiConnection(
          httpsUrl: 'https://api.example.test/farm',
          bearerToken: 'test-key',
        ),
        isTrue,
      );
      state.setAlertRecipient('farmer+pi@example.org');
      expect(state.isPiConnected, isFalse);
      expect(await state.refreshAlertSettings(), isTrue);
      final settings = requests.single;
      expect(settings.url.path, '/farm/api/alerts/settings');
      expect(settings.url.queryParameters['email'], 'farmer+pi@example.org');
      expect(settings.url.query, contains('email=farmer%2Bpi%40example.org'));
      expect(settings.url.query, isNot(contains('%3F')));
      expect(settings.headers['X-API-Key'], 'test-key');
      expect(
        requests.any((r) => r.url.path.contains('/api/auth/email/')),
        isFalse,
      );
      state.dispose();
    },
  );

  test(
    'saved recipient settings permit check without email verification',
    () async {
      final requests = <http.Request>[];
      final state = AgriMindState(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/api/alerts/settings')) {
            return http.Response(
              '{"recipient_email":"farmer@example.org","enabled":true,"ready":true,"monitor_active":true}',
              200,
            );
          }
          if (request.url.path.endsWith('/api/alerts/check-now')) {
            return http.Response('{"emails_sent":1}', 200);
          }
          return http.Response('{}', 404);
        }),
      );
      await state.restorePiConfiguration();
      await state.configurePiConnection(
        httpsUrl: 'https://api.example.test',
        bearerToken: 'test-key',
      );
      state.setAlertRecipient('farmer@example.org');
      state.setAlertConsent(true);
      expect(state.setAlertEnabled(true), isTrue);
      expect(await state.saveAlertSettings(), isTrue);
      final result = await state.checkAlertsNow();
      expect(result?['emails_sent'], 1);
      expect(state.alertEmailSyncStatus, contains('accepted'));
      expect(state.alertEmailSyncStatus, contains('inbox delivery unverified'));
      expect(
        state.alertEmailSyncStatus.toLowerCase(),
        isNot(contains('delivered')),
      );
      expect(
        requests.map((r) => r.url.path),
        isNot(contains('/api/auth/email/verify-otp')),
      );
      state.dispose();
    },
  );

  test('wrong-recipient settings acknowledgement stays pending', () async {
    final state = AgriMindState(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/alerts/settings')) {
          return http.Response(
            '{"recipient_email":"attacker@example.org","enabled":false,"ready":true}',
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    await state.restorePiConfiguration();
    await state.configurePiConnection(
      httpsUrl: 'https://api.example.test',
      bearerToken: 'test-key',
    );
    state.setAlertRecipient('owner@example.org');
    state.setAlertConsent(true);
    expect(state.setAlertEnabled(true), isTrue);
    expect(await state.saveAlertSettings(), isFalse);
    expect(state.alertRecipient, 'owner@example.org');
    expect(state.alertEnabled, isTrue);
    expect(state.alertEmailSyncStatus, contains('pending'));
    expect(state.alertStatus, contains('different email'));
    state.dispose();
  });
}
