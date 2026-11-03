import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/views/audit_log_view.dart';
import 'package:agrimind_app/views/live_camera_ai_view.dart';
import 'package:agrimind_app/views/safety_protection_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final channel in [
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_tts',
      'plugins.flutter.io/image_picker',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel(channel),
            (call) async => null,
          );
    }
  });

  testWidgets(
    'camera view has real photo actions and clean unavailable state',
    (tester) async {
      final state = AgriMindState();
      await state.restorePiConfiguration();
      state.toggleLanguage();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: LiveCameraAiView(state: state)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Take photo'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
      expect(find.text('No photo selected'), findsOneWidget);
      expect(find.text('Talk with Gemini Live'), findsOneWidget);
      expect(find.textContaining('DEMO'), findsNothing);
      expect(find.textContaining('sample'), findsNothing);
      expect(find.textContaining('Zoom'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );

  testWidgets('Pi feed unavailable state contains no fake status controls', (
    tester,
  ) async {
    final state = AgriMindState();
    await state.restorePiConfiguration();
    state.toggleLanguage();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: LiveCameraAiView(state: state)),
      ),
    );
    await tester.tap(find.text('Pi scan view').first);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Not live'), findsOneWidget);
    expect(find.text('Start live video scan'), findsOneWidget);
    expect(find.text('Status Voice'), findsNothing);
    expect(find.textContaining('animal'), findsNothing);
    expect(find.textContaining('strobe'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
    'safety screen has unavailable readings and no simulation controls',
    (tester) async {
      final state = AgriMindState();
      await state.restorePiConfiguration();
      state.toggleLanguage();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: SafetyProtectionView(state: state)),
        ),
      );
      await tester.pump();
      expect(find.text('-- / not connected'), findsOneWidget);
      expect(find.textContaining('Demo'), findsNothing);
      expect(find.textContaining('simulation'), findsNothing);
      expect(find.textContaining('fault'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );

  testWidgets(
    'audit screen reports empty actual session instead of sample entries',
    (tester) async {
      final state = AgriMindState();
      await state.restorePiConfiguration();
      state.toggleLanguage();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: AuditLogView(state: state)),
        ),
      );
      await tester.pump();
      expect(
        find.text(
          'History has not been loaded. Refresh to check for synced events.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Farmer brother'), findsNothing);
      expect(find.textContaining('CSV export'), findsNothing);
      expect(find.textContaining('sample'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}
