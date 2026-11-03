import 'dart:convert';

import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/views/raspberry_pi_hub_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'editing recipient A to B disables check and saves B disabled before opt-in',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      var settingsWrites = 0;
      final savedBodies = <Map<String, dynamic>>[];
      final state = AgriMindState(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/alerts/settings') &&
              request.method == 'POST') {
            settingsWrites++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            savedBodies.add(body);
            return http.Response(
              jsonEncode({
                'recipient_email': body['recipient_email'],
                'enabled': body['enabled'],
                'ready': true,
                'monitor_active': false,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/api/alerts/settings')) {
            return http.Response(
              '{"recipient_email":"a@example.org","enabled":true,"ready":true,"monitor_active":true}',
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await state.restorePiConfiguration();
      await state.configurePiConnection(
        httpsUrl: 'https://api.example.test/root',
        bearerToken: 'fixture-key',
      );
      state.setAlertRecipient('a@example.org');
      state.setAlertConsent(true);
      state.setAlertEnabled(true);
      expect(await state.saveAlertSettings(), isTrue);
      state.toggleLanguage();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 1000,
              child: RaspberryPiHubView(state: state),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'b@example.org');
      await tester.pumpAndSettle();

      final check = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Check now'),
      );
      expect(check.onPressed, isNull);
      final writesBefore = settingsWrites;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save / sync'));
      await tester.pumpAndSettle();
      expect(settingsWrites, writesBefore + 1);
      expect(savedBodies.last['recipient_email'], 'b@example.org');
      expect(savedBodies.last['enabled'], isFalse);
      expect(state.alertRecipient, 'b@example.org');
      expect(state.alertEnabled, isFalse);
      expect(
        find.textContaining(
          'Last sync: Settings synced; delivery not verified',
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}
