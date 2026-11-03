import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/services/farm_context.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_tts',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });
  test('Default sensor values are not sent to AI', () {
    final state = AgriMindState();
    final context = buildFarmAiContext(state);
    expect(context, contains('Moisture: unavailable'));
    expect(context, isNot(contains('${state.averageMoisture}%')));
    expect(context, contains('Soil pH: unavailable'));
    state.dispose();
  });
  test('Fresh manual measurements are clearly attributed', () {
    final state = AgriMindState();
    state.setSoilMoisture15cm(17);
    state.setSoilMoisture30cm(19);
    final context = buildFarmAiContext(state);
    expect(context, contains('Moisture: 18.0%'));
    expect(context, contains('manual measurement'));
    expect(context, contains('not independently verified'));
    state.dispose();
  });
  test('Fresh simulated and sample readings are excluded', () {
    final state = AgriMindState();
    state.setSoilMoisture15cm(17);
    state.setSoilMoisture30cm(19);
    for (final source in [
      'simulation: sensor',
      'sample/demo',
      'synthetic_demo',
    ]) {
      state.currentField.moistureDataSource = source;
      expect(buildFarmAiContext(state), contains('Moisture: unavailable'));
    }
    state.dispose();
  });
}
