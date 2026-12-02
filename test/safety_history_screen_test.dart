import 'package:agrimind_v2/controllers/pi_controller.dart';
import 'package:agrimind_v2/safety_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Safety history explains privacy and supported detection scope',
      (tester) async {
    final controller = PiController();
    var setupOpened = false;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SafetyHistoryScreen(
          controller: controller,
          onSetup: () => setupOpened = true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Pictures stay on your farm controller'), findsOneWidget);
    expect(
      find.textContaining('cannot recognize every animal'),
      findsOneWidget,
    );
    expect(find.textContaining('not sent to the cloud automatically'),
        findsOneWidget);
    expect(find.text('Connect farm controller'), findsOneWidget);

    await tester.tap(find.text('Connect farm controller'));
    expect(setupOpened, isTrue);
    controller.dispose();
  });
}
