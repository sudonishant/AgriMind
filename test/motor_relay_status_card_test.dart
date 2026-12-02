import 'package:agrimind_v2/feature_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('motor relay status card is visible and not interactive',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MotorRelayStatusCard(),
      ),
    ));

    expect(find.byKey(const ValueKey<String>('motor-relay-status-card')),
        findsOneWidget);
    expect(find.text('Manual motor switch'), findsOneWidget);
    expect(
        find.text('Locked until safety check · state unknown'), findsOneWidget);
    expect(
        find.text(
            'Wiring, relay output and safety checks are not verified. The app cannot confirm ON or OFF.'),
        findsOneWidget);
    expect(
        find.text(
            'Keep mains power off. Camera detections and speaker alerts never control the motor.'),
        findsOneWidget);
    expect(find.byType(InkWell), findsNothing);
    expect(find.byType(Switch), findsOneWidget);
    final manualSwitch = tester.widget<Switch>(find.byType(Switch));
    expect(manualSwitch.onChanged, isNull);

    await tester
        .tap(find.byKey(const ValueKey<String>('motor-relay-status-card')));
    await tester.pump();
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
