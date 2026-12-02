import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/controllers/pi_controller.dart';
import 'package:agrimind_v2/services/voice_assistant_service.dart';
import 'package:agrimind_v2/whatsapp_control_screen.dart';

const _sampleQrDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

class _FakeWhatsAppController extends PiController {
  _FakeWhatsAppController({bool isConfigured = true}) {
    configured = isConfigured;
    whatsappOwnerPhone = '+919876543210';
    whatsappAutoAlert = true;
    whatsappReplyAllChats = true;
    whatsappQrState = 'qr_ready';
    whatsappQrDataUrl = _sampleQrDataUrl;
  }

  int refreshes = 0;
  int connects = 0;
  int disconnects = 0;
  final List<String> sentCommands = <String>[];

  @override
  Future<void> refreshWhatsAppStatus() async {
    refreshes++;
  }

  @override
  Future<void> connectWhatsAppQr() async {
    connects++;
    whatsappQrState = 'connected';
    whatsappPhone = '+919876543210';
    notifyListeners();
  }

  @override
  Future<void> disconnectWhatsAppQr() async {
    disconnects++;
    whatsappQrState = 'disconnected';
    whatsappQrDataUrl = null;
    notifyListeners();
  }

  @override
  Future<void> sendWhatsAppCommand(String text) async {
    sentCommands.add(text);
    whatsappLastReply = 'Executed: $text';
    notifyListeners();
  }
}

void main() {
  group('Alexa-style wake word matcher', () {
    test('extracts command after Hey AgriMind and antimind phonetic variants',
        () {
      expect(extractAgriMindWakeCommand('Hey AgriMind motor chalu karo'),
          'motor chalu karo');
      expect(extractAgriMindWakeCommand('ok antimind status batao'),
          'status batao');
      expect(extractAgriMindWakeCommand('AgriMind'), '');
      expect(extractAgriMindWakeCommand('random farming sentence'), isNull);
    });
  });

  group('WhatsAppControlScreen', () {
    testWidgets('prompts setup when farm hub is not configured', (tester) async {
      var setupCalls = 0;
      final controller = _FakeWhatsAppController(isConfigured: false);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WhatsAppControlScreen(
            controller: controller,
            onSetup: () => setupCalls++,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Connect farm hub first'), findsOneWidget);
      await tester.tap(find.text('Connect farm hub first'));
      expect(setupCalls, 1);
    });

    testWidgets('displays QR state, chips, and sends WhatsApp commands',
        (tester) async {
      final controller = _FakeWhatsAppController();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WhatsAppControlScreen(
            controller: controller,
            onSetup: () {},
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('WhatsApp Status: QR_READY'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      final statusChip = find.widgetWithText(ActionChip, 'STATUS');
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(statusChip);
      await tester.pumpAndSettle();
      await tester.tap(statusChip);
      await tester.pump();
      expect(controller.sentCommands, <String>['STATUS']);
      expect(find.text('Executed: STATUS'), findsOneWidget);

      final linkQrBtn = find.text('Link QR');
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(linkQrBtn);
      await tester.pumpAndSettle();
      await tester.tap(linkQrBtn);
      await tester.pump();
      expect(controller.connects, 1);
      expect(find.textContaining('WhatsApp Linked:'), findsOneWidget);
    });
  });
}
