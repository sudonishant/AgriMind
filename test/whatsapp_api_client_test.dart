import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/pi_api_client.dart';

const _sampleQrDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

void main() {
  group('PiApiClient WhatsApp and AI Hub endpoints', () {
    late HttpServer server;
    late PiApiClient api;
    final List<String> seen = <String>[];

    setUp(() async {
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        seen.add('${req.method} ${req.uri.path}');
        final raw = await utf8.decoder.bind(req).join();
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/api/whatsapp/config' && req.method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'owner_phone': '+919876543210',
            'auto_alert_enabled': true,
            'reply_all_chats': true,
            'recent_commands': <Map<String, dynamic>>[],
          }));
        } else if (req.uri.path == '/api/whatsapp/config' &&
            req.method == 'POST') {
          final body = jsonDecode(raw) as Map<String, dynamic>;
          req.response.write(jsonEncode(<String, dynamic>{
            'owner_phone': body['owner_phone'] ?? '+919876543210',
            'auto_alert_enabled': body['auto_alert_enabled'] ?? true,
            'reply_all_chats': body['reply_all_chats'] ?? true,
          }));
        } else if (req.uri.path == '/api/whatsapp/qr-status') {
          req.response.write(jsonEncode(<String, dynamic>{
            'state': 'qr_ready',
            'qr_data_url': _sampleQrDataUrl,
            'phone': null,
          }));
        } else if (req.uri.path == '/api/whatsapp/qr-connect') {
          req.response.write(jsonEncode(<String, dynamic>{'started': true}));
        } else if (req.uri.path == '/api/whatsapp/qr-disconnect') {
          req.response.write(jsonEncode(<String, dynamic>{'disconnected': true}));
        } else if (req.uri.path == '/api/whatsapp/command') {
          final body = jsonDecode(raw) as Map<String, dynamic>;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'reply': 'Pump ON verified for ${body['text']}',
          }));
        } else if (req.uri.path == '/api/ai/config') {
          req.response.write(jsonEncode(<String, dynamic>{
            'configured': true,
            'key_count': 2,
            'siren_min_confidence': 0.72,
          }));
        } else if (req.uri.path == '/api/ai/chat') {
          final body = jsonDecode(raw) as Map<String, dynamic>;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'reply': 'Voice handled: ${body['prompt']}',
          }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
          req.response.write('{"error":"not found"}');
        }
        await req.response.close();
      });
      api = PiApiClient.testing(
        endpoint: 'http://127.0.0.1:${server.port}',
        token: 'wa-test-token',
        httpClient: HttpClient(),
      );
    });

    tearDown(() async {
      api.dispose();
      await server.close(force: true);
    });

    test('calls WhatsApp config, QR lifecycle, command, and AI routes',
        () async {
      final cfg = await api.fetchWhatsAppConfig();
      expect(cfg['owner_phone'], '+919876543210');

      final updated = await api.saveWhatsAppConfig(
        ownerPhone: '+911122334455',
        autoAlertEnabled: false,
        replyAllChats: true,
      );
      expect(updated['owner_phone'], '+911122334455');
      expect(updated['auto_alert_enabled'], isFalse);

      final qr = await api.fetchWhatsAppQrStatus();
      expect(qr['state'], 'qr_ready');

      await api.connectWhatsAppQr();
      await api.disconnectWhatsAppQr();

      final cmd = await api.sendWhatsAppCommand('STATUS');
      expect(cmd['ok'], isTrue);
      expect(cmd['reply'], contains('STATUS'));

      final aiCfg = await api.fetchAiConfig();
      expect(aiCfg['key_count'], 2);
      final aiChat = await api.sendAiChat('motor chalu karo');
      expect(aiChat['reply'], contains('motor chalu karo'));

      expect(seen, <String>[
        'GET /api/whatsapp/config',
        'POST /api/whatsapp/config',
        'GET /api/whatsapp/qr-status',
        'POST /api/whatsapp/qr-connect',
        'POST /api/whatsapp/qr-disconnect',
        'POST /api/whatsapp/command',
        'GET /api/ai/config',
        'POST /api/ai/chat',
      ]);
    });
  });
}
