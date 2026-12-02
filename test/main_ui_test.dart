import 'package:agrimind_v2/controllers/farm_profile_controller.dart';
import 'package:agrimind_v2/controllers/pi_controller.dart';
import 'package:agrimind_v2/main.dart';
import 'package:agrimind_v2/models/pi_snapshot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home shows a clear controller action and readable navigation',
      (tester) async {
    final controller = PiController();
    final profile = FarmProfileController();

    await tester.pumpWidget(MaterialApp(
      home: AgriMindShell(
        controller: controller,
        profileController: profile,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Connect farm controller'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Fields'), findsOneWidget);
    expect(find.text('Weather'), findsOneWidget);

    await tester.tap(find.text('Fields'));
    await tester.pumpAndSettle();
    expect(find.text('My fields'), findsOneWidget);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect farm controller'));
    await tester.pumpAndSettle();
    expect(find.text('Private connection key'), findsOneWidget);

    controller.dispose();
    profile.dispose();
  });

  testWidgets('soil card shows a fresh calibration-based estimate',
      (tester) async {
    final reading = PiSoilMoistureReading.fromJson({
      'state': 'fresh',
      'raw_adc': 1905,
      'estimated_percent': 71,
      'category': 'wet',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'age_seconds': 3,
      'calibration': {'wet_adc': 1050, 'dry_adc': 4095},
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: SoilMoistureCard(reading: reading),
          ),
        ),
      ),
    ));

    expect(find.text('Soil moisture estimate'), findsOneWidget);
    expect(find.text('71%'), findsOneWidget);
    expect(find.text('Wet range · Updated 3s ago'), findsOneWidget);
    expect(find.textContaining('1050 wet / 4095 dry'), findsOneWidget);
    expect(find.textContaining('Estimate only'), findsOneWidget);
  });

  testWidgets('soil card labels an old estimate as stale, not current',
      (tester) async {
    final reading = PiSoilMoistureReading.fromJson({
      'state': 'stale',
      'raw_adc': 1905,
      'estimated_percent': 71,
      'category': 'wet',
      'updated_at': DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 2))
          .toIso8601String(),
      'age_seconds': 120,
      'calibration': {'wet_adc': 1050, 'dry_adc': 4095},
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: SoilMoistureCard(reading: reading),
          ),
        ),
      ),
    ));

    expect(find.text('Last estimate: 71%'), findsOneWidget);
    expect(find.text('Stale · Updated 2 min ago'), findsOneWidget);
    expect(find.text('This is an old estimate, not a current field reading.'),
        findsOneWidget);
  });

  testWidgets('soil card shows unavailable instead of inventing zero',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: SoilMoistureCard(reading: PiSoilMoistureReading.unavailable),
          ),
        ),
      ),
    ));

    expect(find.text('No fresh reading'), findsOneWidget);
    expect(find.text('Waiting for sensor data'), findsOneWidget);
    expect(find.textContaining('No value is filled in'), findsOneWidget);
    expect(find.textContaining('0%'), findsNothing);
  });
}
