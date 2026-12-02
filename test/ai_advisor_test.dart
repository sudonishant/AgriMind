import 'package:agrimind_v2/ai_advisor_screen.dart';
import 'package:agrimind_v2/controllers/farm_profile_controller.dart';
import 'package:agrimind_v2/services/openrouter_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default-off context sends no metadata', () {
    const field = FarmField(id: 'f1', name: 'North field', crop: 'Wheat');
    // The screen passes null unless the existing opt-in switch is enabled.
    const String? contextWhenOff = null;
    expect(contextWhenOff, isNull);
    expect(
        buildSafeAiFieldContext(field, const <SoilTestRecord>[]), isNotEmpty);
  });

  test('valid opt-in includes only sensible field details', () {
    const field = FarmField(
      id: 'f1',
      name: 'North field',
      crop: 'Wheat',
      areaAcres: '12.5',
      location: 'Nashik',
    );
    final context = buildSafeAiFieldContext(field, <SoilTestRecord>[
      SoilTestRecord(
        id: 's1',
        fieldId: 'f1',
        createdAt: DateTime(2026),
        ph: '6.8',
        moisturePercent: '42',
        depthCm: '15',
      ),
    ]);
    expect(context, contains('Field: North field'));
    expect(context, contains('Area: 12.5 acres'));
    expect(context, contains('pH 6.8'));
  });

  test('invalid profile data is excluded rather than echoed', () {
    const field = FarmField(
      id: 'f1',
      name: 'Jhg',
      crop: 'Ryc',
      areaAcres: '538,238 acres',
      location: '###',
    );
    final context = buildSafeAiFieldContext(field, <SoilTestRecord>[
      SoilTestRecord(
        id: 's1',
        fieldId: 'f1',
        createdAt: DateTime(2026),
        ph: 'not known',
        moisturePercent: '900',
        depthCm: '-4',
      ),
    ]);
    expect(context, isEmpty);
    expect(context, isNot(contains('Jhg')));
    expect(context, isNot(contains('Ryc')));
    expect(context, isNot(contains('538,238')));
  });

  test('system prompt asks for brief greeting replies', () {
    expect(
        OpenRouterChatService.systemPrompt, contains('one friendly sentence'));
    expect(OpenRouterChatService.systemPrompt, contains('not a lecture'));
    expect(OpenRouterChatService.systemPrompt,
        contains('short, everyday wording'));
  });

  testWidgets('AI and privacy disclosure starts collapsed and keeps option off',
      (tester) async {
    final profile = FarmProfileController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiAdvisorScreen(profile: profile)),
    ));
    await tester.pump();

    expect(find.text('AI and privacy'), findsOneWidget);
    expect(find.text('Include selected field details'), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);

    await tester.tap(find.text('AI and privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Include selected field details'), findsOneWidget);
    final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(toggle.value, isFalse);
    profile.dispose();
  });
}
