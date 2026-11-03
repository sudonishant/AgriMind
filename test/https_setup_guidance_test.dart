import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/widgets/first_time_setup_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final channel in [
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_tts',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), (_) async => null);
    }
  });
  for (final hindi in [true, false]) {
    testWidgets(
      'HTTPS guidance explains hosting and secrets in ${hindi ? 'Hindi' : 'English'}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = AgriMindState();
        if (!hindi) state.toggleLanguage();
        state.nextSetupStep();
        state.nextSetupStep();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(body: FirstTimeSetupWizard(state: state)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        final heading = find.text(
          hindi ? 'HTTPS के लिए क्या चाहिए?' : 'What do I need for HTTPS?',
        );
        await tester.ensureVisible(heading);
        await tester.tap(heading);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            hindi
                ? 'APK खुद server नहीं चलाता'
                : 'This APK does not host a server',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            hindi
                ? 'यह Gemini key या Gmail password नहीं है।'
                : 'Not a Gemini key or Gmail password.',
          ),
          findsOneWidget,
        );
        expect(find.text('Send / resend OTP'), findsNothing);
        expect(find.text('Enter code'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        await tester.pump();
      },
    );
  }
}
