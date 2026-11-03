import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrimind_app/main.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await iconLoader.load();
    final latinLoader = FontLoader('PreviewLatin')
      ..addFont(_fontData('test/goldens/fonts/DejaVuSans.ttf'))
      ..addFont(_fontData('test/goldens/fonts/DejaVuSans-Bold.ttf'));
    await latinLoader.load();
    final hindiLoader = FontLoader('PreviewHindi')
      ..addFont(_fontData('test/goldens/fonts/Lohit-Devanagari.ttf'));
    await hindiLoader.load();
  });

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

  for (final isHindi in [false, true]) {
    testWidgets(
      'Dashboard preview golden at 390x844 (${isHindi ? 'Hindi' : 'English'})',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = AgriMindState();
        state.dismissSetupWizard();
        if (!isHindi) state.toggleLanguage();
        final previewTheme = AppTheme.darkTheme.copyWith(
          textTheme: AppTheme.darkTheme.textTheme.apply(
            fontFamily: 'PreviewLatin',
            fontFamilyFallback: const ['PreviewHindi'],
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: previewTheme,
            home: MainNavigationShell(state: state),
          ),
        );
        final appContext = tester.element(find.byType(MainNavigationShell));
        await tester.runAsync(() async {
          await precacheImage(
            const AssetImage('assets/images/agrimind_logo.png'),
            appContext,
          );
        });
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MainNavigationShell),
          matchesGoldenFile(
            isHindi
                ? 'goldens/dashboard_390_hi.png'
                : 'goldens/dashboard_390_en.png',
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        await tester.pump();
      },
    );
  }
}

Future<ByteData> _fontData(String path) async {
  return ByteData.sublistView(await File(path).readAsBytes());
}
