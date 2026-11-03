import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrimind_app/main.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_tts'),
          (call) async => 1,
        );
  });
  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    for (final hi in [false, true]) {
      testWidgets(
        'All primary tabs open offline at ${size.width.toInt()}px in ${hi ? "Hindi" : "English"}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final state = AgriMindState();
          state.dismissSetupWizard();
          if (!hi) state.toggleLanguage();
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: MainNavigationShell(state: state),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(state.isPiConnected, isFalse);
          expect(state.isPumpRunning, isFalse);
          final labels = hi
              ? ['पाई 5', 'कैमरा', 'चैट', 'सुरक्षा', 'ऑडिट', 'होम']
              : ['Pi', 'Camera', 'AI Chat', 'Safety', 'Audit', 'Home'];
          for (final label in labels) {
            final tab = find.text(label).last;
            await tester.ensureVisible(tab);
            await tester.tap(tab);
            await tester.pump(const Duration(milliseconds: 300));
            expect(tester.takeException(), isNull, reason: label);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          state.dispose();
          await tester.pump();
        },
      );
    }
    testWidgets('Hindi onboarding opens offline at ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const AgriMindApp());
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('AgriMind'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
