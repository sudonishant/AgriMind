import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/views/dashboard_view.dart';
import 'package:agrimind_app/widgets/first_time_setup_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });

  testWidgets('onboarding rejects non-finite area without advancing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AgriMindState();
    state.toggleLanguage(); // English
    state.nextSetupStep(); // Farm profile
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: FirstTimeSetupWizard(state: state)),
      ),
    );
    await tester.pumpAndSettle();

    final farmerName = find.widgetWithText(TextFormField, 'Farmer name');
    final email = find.widgetWithText(
      TextFormField,
      'Email address (optional unless alerts are enabled)',
    );
    final area = find.widgetWithText(TextFormField, 'Total Area (Acres)');
    await tester.ensureVisible(farmerName);
    await tester.enterText(farmerName, 'Test Farmer');
    await tester.ensureVisible(email);
    await tester.enterText(email, 'farmer@example.invalid');
    await tester.ensureVisible(area);
    await tester.enterText(area, 'NaN');
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(state.setupWizardStep, 1);
    expect(find.text('Enter a finite area greater than zero'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('onboarding completes without an email when alerts are off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AgriMindState();
    state.toggleLanguage(); // English
    state.nextSetupStep(); // Farm profile
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: FirstTimeSetupWizard(state: state)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Farmer name'),
      'Test Farmer',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Field Name'),
      'North Field',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Total Area (Acres)'),
      '2',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Crop'), 'Wheat');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Soil type'),
      'Loam',
    );
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(state.setupWizardStep, 2);

    // Rebuild so the step reflects state changes in this isolated widget test.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: FirstTimeSetupWizard(state: state)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Send / resend OTP'), findsNothing);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: FirstTimeSetupWizard(state: state)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter Farm'));
    await tester.pumpAndSettle();
    expect(state.showSetupWizard, isFalse);
    expect(state.alertRecipient, isEmpty);
    expect(state.alertEnabled, isFalse);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('add-field form rejects non-positive area and keeps field list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AgriMindState();
    state.dismissSetupWizard();
    state.toggleLanguage(); // English
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: DashboardView(state: state, onTabChange: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add field').first);
    await tester.pumpAndSettle();
    final fieldCountBefore = state.fields.length;
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Area (acres)'),
      '-1',
    );
    await tester.tap(find.text('Add field').last);
    await tester.pumpAndSettle();

    expect(state.fields.length, fieldCountBefore);
    expect(find.text('Enter a finite area greater than zero'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}
