import 'package:agrimind_app/widgets/ai_processing_bot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'shows a friendly bot and exposes the honest status to semantics',
    (tester) async {
      const status = 'AI is thinking…';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AiProcessingBot(message: status)),
        ),
      );

      expect(find.byIcon(Icons.smart_toy_rounded), findsOneWidget);
      expect(find.text(status), findsOneWidget);
      expect(find.bySemanticsLabel(status), findsOneWidget);
    },
  );

  testWidgets('honors reduced-motion preference without hiding status', (
    tester,
  ) async {
    const status = 'तस्वीर का विश्लेषण हो रहा है…';
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Scaffold(body: AiProcessingBot(message: status)),
        ),
      ),
    );

    final transform = tester.widget<Transform>(find.byType(Transform).first);
    final initialOffset = transform.transform.getTranslation();
    await tester.pump(const Duration(seconds: 2));
    final laterTransform = tester.widget<Transform>(
      find.byType(Transform).first,
    );

    expect(find.text(status), findsOneWidget);
    expect(laterTransform.transform.getTranslation(), initialOffset);
  });
}
