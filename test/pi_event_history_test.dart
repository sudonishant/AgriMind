import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/views/audit_log_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('refresh fetches actual Pi events without requiring live Pi', (
    tester,
  ) async {
    final state = _FakeApiState(
      response: {
        'events': [
          {
            'event_id': 'evt-1',
            'pi_id': 'pi-barn',
            'occurred_at': '2026-05-04T12:30:00Z',
            'label': 'Fox',
            'confidence': 0.82,
            'kind': 'animal',
            'sound_commanded': true,
            'source': 'edge',
          },
        ],
      },
    );
    state.toggleLanguage();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: AuditLogView(state: state)),
      ),
    );

    expect(
      find.text(
        'History has not been loaded. Refresh to check for synced events.',
      ),
      findsOneWidget,
    );
    expect(
      state.requestCount,
      0,
      reason: 'No background polling on initial display',
    );
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();

    expect(state.requestCount, 1);
    expect(state.lastPath, '/api/events');
    expect(state.lastQuery, {'limit': '50'});
    expect(find.text('Fox'), findsOneWidget);
    expect(find.text('Animal'), findsOneWidget);
    expect(find.textContaining('82.0%'), findsOneWidget);
    expect(find.textContaining('Model confidence'), findsOneWidget);
    expect(find.textContaining('Pi reported sound command'), findsOneWidget);
    expect(find.textContaining('emission not verified'), findsOneWidget);
    expect(find.textContaining('pi-barn'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('empty successful response shows no synced events', (
    tester,
  ) async {
    final state = _FakeApiState(response: {'events': []});
    state.toggleLanguage();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: AuditLogView(state: state)),
      ),
    );
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('No synced events.'), findsOneWidget);
    expect(find.textContaining('sample'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('malformed response is shown as an error, not an empty history', (
    tester,
  ) async {
    final state = _FakeApiState(response: {'unexpected': []});
    state.toggleLanguage();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: AuditLogView(state: state)),
      ),
    );
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load history:'), findsOneWidget);
    expect(find.text('No synced events.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}

class _FakeApiState extends AgriMindState {
  _FakeApiState({required this.response});

  final dynamic response;
  int requestCount = 0;
  String? lastPath;
  Map<String, String>? lastQuery;

  @override
  Future<http.Response> authenticatedApiGet(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    requestCount++;
    lastPath = path;
    lastQuery = queryParameters;
    return http.Response(jsonEncode(response), 200);
  }
}
