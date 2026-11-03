import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/views/weather_hold_view.dart';
import 'package:agrimind_app/views/wildlife_leaf_view.dart';
import 'package:agrimind_app/views/water_balance_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_tts',
      'plugins.flutter.io/image_picker',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel(name),
            (call) async => name == 'flutter_tts' ? 1 : null,
          );
    }
  });
  final views = <String, Widget Function(AgriMindState)>{
    'Weather': (state) => WeatherHoldView(state: state),
    'Leaf photo and wildlife demo': (state) => WildlifeLeafView(state: state),
    'Water balance': (state) => WaterBalanceView(state: state),
  };
  for (final hi in [true, false]) {
    for (final entry in views.entries) {
      testWidgets(
        '${entry.key} opens offline at 320px in ${hi ? "Hindi" : "English"}',
        (tester) async {
          tester.view.physicalSize = const Size(320, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final state = AgriMindState();
          await state.restorePiConfiguration();
          if (!hi) state.toggleLanguage();
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(body: entry.value(state)),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          state.dispose();
          await tester.pump();
        },
      );
    }
  }
}
