import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/pi_bluetooth.dart';
import '../models/pi_event.dart';
import '../models/pi_safety_capture.dart';
import '../models/pi_snapshot.dart';

class PiApiClient {
  PiApiClient({FlutterSecureStorage? storage, HttpClient? httpClient})
      : _storage = storage ?? const FlutterSecureStorage(),
        _http = httpClient ??
            (HttpClient()..connectionTimeout = const Duration(seconds: 8));

  PiApiClient.testing({
    required String endpoint,
    required String token,
    required HttpClient httpClient,
  })  : _storage = const FlutterSecureStorage(),
        _http = httpClient,
        _endpoint = endpoint,
        _token = token;

  static const _endpointKey = 'agrimind.v2.pi.endpoint';
  static const _tokenKey = 'agrimind.v2.pi.owner_token';
  final FlutterSecureStorage _storage;
  final HttpClient _http;
  String? _endpoint;
  String? _token;

  String? get endpoint => _endpoint;
  bool get isConfigured => _endpoint != null && _token != null;

  Future<void> loadSavedConfig() async {
    _endpoint = await _storage.read(key: _endpointKey);
    _token = await _storage.read(key: _tokenKey);
  }

  Future<void> saveConfig(
      {required String endpoint, required String token}) async {
    final normalized = normalizeEndpoint(endpoint);
    if (token.trim().isEmpty) {
      throw const FormatException('Enter the Pi owner API key.');
    }
    await _storage.write(key: _endpointKey, value: normalized);
    await _storage.write(key: _tokenKey, value: token.trim());
    _endpoint = normalized;
    _token = token.trim();
  }

  Future<void> clearConfig() async {
    await _storage.delete(key: _endpointKey);
    await _storage.delete(key: _tokenKey);
    _endpoint = null;
    _token = null;
  }

  static String normalizeEndpoint(String input) {
    final raw = input.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      throw const FormatException(
          'Enter a full server address, such as https://pi.example.com.');
    }
    if (uri.userInfo.isNotEmpty ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      throw const FormatException(
          'The server address must not contain a username, password, query, or fragment.');
    }
    if (uri.path.isNotEmpty && uri.path != '/') {
      throw const FormatException(
          'Enter only the server origin, without an API path.');
    }
    if (uri.scheme == 'https') {
      return uri.replace(path: '').toString().replaceFirst(RegExp(r'/$'), '');
    }
    if (uri.scheme != 'http') {
      throw const FormatException(
          'Use HTTPS to connect from anywhere, or HTTP on your local Wi-Fi.');
    }
    if (!_isPrivateLanHost(uri.host)) {
      throw const FormatException(
          'HTTP is allowed only for a private LAN address (.local or private IP). Use HTTPS to connect from anywhere.');
    }
    return uri.replace(path: '').toString().replaceFirst(RegExp(r'/$'), '');
  }

  static bool _isPrivateLanHost(String host) {
    final normalized = host.toLowerCase();
    if (normalized.endsWith('.local') ||
        normalized.endsWith('.home.arpa') ||
        normalized.endsWith('.ts.net')) {
      return true;
    }
    final ip = InternetAddress.tryParse(normalized);
    if (ip == null) return false;
    if (ip.type == InternetAddressType.IPv4) {
      final b = ip.rawAddress;
      return b[0] == 10 ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
          b[0] == 127;
    }
    final b = ip.rawAddress;
    return b.isNotEmpty &&
        ((b[0] & 0xfe) == 0xfc || (b[0] == 0xfe && (b[1] & 0xc0) == 0x80));
  }

  Future<PiSnapshot> fetchStatus() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/status');
    if (payload is! Map<String, dynamic>) {
      throw const FormatException(
          'The Pi status response is not a JSON object.');
    }
    return PiSnapshot.fromJson(payload);
  }

  Future<List<PiEvent>> fetchEvents() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/events');
    if (payload is! Map<String, dynamic> || payload['events'] is! List) {
      throw const FormatException(
          'The Pi event response is not a valid event list.');
    }
    return (payload['events'] as List)
        .whereType<Map<String, dynamic>>()
        .map(PiEvent.fromJson)
        .toList(growable: false);
  }

  /// Fetches person/known-animal captures from the authenticated Pi-local archive.
  Future<PiSafetyHistoryPage> fetchSafetyHistory(
      {int limit = 50, String? before}) async {
    _requireConfigured();
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 100.');
    }
    final query = <String, String>{'limit': '$limit'};
    if (before != null) query['before'] = before;
    final path =
        Uri(path: '/api/safety/history', queryParameters: query).toString();
    final payload = await _request('GET', path);
    if (payload is! Map<String, dynamic> || payload['source'] != 'pi-local') {
      throw const FormatException(
          'The Pi did not return a local safety history.');
    }
    return PiSafetyHistoryPage.fromJson(payload);
  }

  Future<Uint8List> fetchSafetyCaptureImage(String captureId) async {
    _requireConfigured();
    _validateCaptureId(captureId);
    return _requestBytes(
      'GET',
      '/api/safety/history/$captureId/image',
      resource: 'Safety capture image',
    );
  }

  Future<Uint8List> fetchSafetyCaptureVideo(String captureId) async {
    _requireConfigured();
    _validateCaptureId(captureId);
    return _requestBytes(
      'GET',
      '/api/safety/history/$captureId/video',
      resource: 'Safety capture video',
    );
  }

  Future<void> deleteSafetyCapture(String captureId) async {
    _requireConfigured();
    _validateCaptureId(captureId);
    final result = await _request('DELETE', '/api/safety/history/$captureId');
    if (result is! Map<String, dynamic> ||
        result['deleted'] != true ||
        result['capture_id'] != captureId) {
      throw const HttpException(
          'The Pi did not confirm deletion of this capture.');
    }
  }

  Future<PiBluetoothStatus> fetchBluetoothStatus() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/bluetooth/status');
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('The Pi Bluetooth response is invalid.');
    }
    return PiBluetoothStatus.fromJson(payload);
  }

  Future<List<PiBluetoothDevice>> scanBluetooth(
      {int durationSeconds = 6}) async {
    _requireConfigured();
    if (durationSeconds < 4 || durationSeconds > 8) {
      throw ArgumentError.value(
          durationSeconds, 'durationSeconds', 'Must be 4 through 8.');
    }
    final payload = await _request('POST', '/api/bluetooth/scan',
        body: <String, dynamic>{'duration_seconds': durationSeconds});
    if (payload is! Map<String, dynamic> || payload['devices'] is! List) {
      throw const FormatException('The Pi Bluetooth scan response is invalid.');
    }
    return (payload['devices'] as List)
        .whereType<Map<String, dynamic>>()
        .map(PiBluetoothDevice.fromJson)
        .toList(growable: false);
  }

  Future<void> pairBluetoothDevice(String address) =>
      _bluetoothAction('pair', address);

  Future<void> connectBluetoothDevice(String address) =>
      _bluetoothAction('connect', address);

  Future<void> disconnectBluetoothDevice(String address) =>
      _bluetoothAction('disconnect', address);

  Future<void> _bluetoothAction(String action, String address) async {
    _requireConfigured();
    if (!_validBluetoothAddress.hasMatch(address)) {
      throw ArgumentError.value(
          address, 'address', 'Bluetooth address is invalid.');
    }
    final result = await _request('POST', '/api/bluetooth/$action',
        body: <String, dynamic>{'address': address.toUpperCase()});
    if (result is! Map<String, dynamic> || result['ok'] != true) {
      throw HttpException(
          'The Pi did not verify the Bluetooth $action action.');
    }
  }

  Future<void> playBluetoothTest({
    required String address,
    required PiBluetoothSoundChoice choice,
  }) async {
    _requireConfigured();
    if (!_validBluetoothAddress.hasMatch(address) || choice.id.isEmpty) {
      throw ArgumentError('Bluetooth device or sound selection is invalid.');
    }
    final result = await _request('POST', '/api/bluetooth/test-play',
        body: <String, dynamic>{
          'address': address.toUpperCase(),
          'sound_id': choice.id,
          if (choice.voiceId != null) 'voice_id': choice.voiceId,
        });
    if (result is! Map<String, dynamic> || result['ok'] != true) {
      throw const HttpException(
          'The Pi did not confirm the manual speaker test.');
    }
  }

  static final RegExp _validCaptureId = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
  static final RegExp _validBluetoothAddress =
      RegExp(r'^[0-9a-fA-F]{2}(?::[0-9a-fA-F]{2}){5}$');

  static void _validateCaptureId(String captureId) {
    if (!_validCaptureId.hasMatch(captureId)) {
      throw ArgumentError.value(
          captureId, 'captureId', 'Capture ID is invalid.');
    }
  }

  /// Fetch one authenticated still without changing any Pi status flags.
  Future<Uint8List> fetchCameraFrame() async {
    _requireConfigured();
    return _requestBytes('GET', '/api/camera/frame');
  }

  /// Fetch annotated live frame with 80-class YOLOX boxes and Leaf Health HUD.
  Future<Uint8List> fetchAnnotatedCameraFrame() async {
    _requireConfigured();
    try {
      return await _requestBytes('GET', '/api/camera/annotated-frame');
    } catch (_) {
      return fetchCameraFrame();
    }
  }

  /// Send image to Pi's Gemini Vision backend for detection and crop diagnosis
  Future<Map<String, dynamic>> detectOrReadImage({
    String? imageBase64,
    String? prompt,
    bool autoDeter = true,
    String language = 'hi',
  }) async {
    _requireConfigured();
    final result = await _request(
      'POST',
      '/api/ai/detect-frame',
      body: <String, dynamic>{
        if (imageBase64 != null) 'image_base64': imageBase64,
        if (prompt != null) 'prompt': prompt,
        'auto_deter': autoDeter,
        'language': language,
      },
      timeout: const Duration(seconds: 35),
    );
    if (result is! Map<String, dynamic>) {
      throw const FormatException('Invalid AI analysis response from controller.');
    }
    return result;
  }

  Future<Map<String, dynamic>> fetchWhatsAppConfig() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/whatsapp/config');
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> saveWhatsAppConfig({
    String? ownerPhone,
    bool? autoAlertEnabled,
    bool? replyAllChats,
  }) async {
    _requireConfigured();
    final body = <String, dynamic>{};
    if (ownerPhone != null) {
      body['owner_phone'] = ownerPhone.trim();
      body['allowed_phones'] = ownerPhone.trim();
    }
    if (autoAlertEnabled != null) {
      body['auto_alert_enabled'] = autoAlertEnabled;
    }
    if (replyAllChats != null) {
      body['reply_all_chats'] = replyAllChats;
    }
    final payload = await _request('POST', '/api/whatsapp/config', body: body);
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchAiConfig() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/ai/config');
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> saveAiConfig({
    String? openrouterKeys,
    double? sirenMinConfidence,
  }) async {
    _requireConfigured();
    final body = <String, dynamic>{};
    if (openrouterKeys != null && openrouterKeys.trim().isNotEmpty) {
      body['openrouter_keys'] = openrouterKeys.trim();
    }
    if (sirenMinConfidence != null) {
      body['siren_min_confidence'] = sirenMinConfidence;
    }
    final payload = await _request('POST', '/api/ai/config', body: body);
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> sendAiChat(String prompt,
      {String language = 'hi'}) async {
    _requireConfigured();
    final payload = await _request(
      'POST',
      '/api/ai/chat',
      body: <String, dynamic>{'prompt': prompt, 'language': language},
      timeout: const Duration(seconds: 35),
    );
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchWhatsAppQrStatus() async {
    _requireConfigured();
    final payload = await _request('GET', '/api/whatsapp/qr-status');
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> connectWhatsAppQr() async {
    _requireConfigured();
    final payload =
        await _request('POST', '/api/whatsapp/qr-connect', body: const {});
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> disconnectWhatsAppQr() async {
    _requireConfigured();
    final payload =
        await _request('POST', '/api/whatsapp/qr-disconnect', body: const {});
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> sendWhatsAppCommand(String text) async {
    _requireConfigured();
    final payload = await _request('POST', '/api/whatsapp/command',
        body: <String, dynamic>{'text': text, 'sender': 'mobile-app'});
    return payload is Map<String, dynamic> ? payload : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> sendLiveAudioChunk(Uint8List wavBytes) async {
    _requireConfigured();
    final base = _endpoint!;
    final token = _token!;
    final uri = Uri.parse(base).resolve('/api/audio/talk');
    final request =
        await _http.openUrl('POST', uri).timeout(const Duration(seconds: 10));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set(HttpHeaders.contentTypeHeader, 'audio/wav');
    request.add(wavBytes);
    final response = await request.close().timeout(const Duration(seconds: 12));
    final text = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Live Mic upload HTTP ${response.statusCode}',
          uri: uri);
    }
    final decoded = text.trim().isEmpty ? null : jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<void> sendPumpCommand(String command) async {
    _requireConfigured();
    if (command != 'start' && command != 'stop') {
      throw ArgumentError.value(command, 'command', 'Must be start or stop.');
    }
    final requestId =
        '${DateTime.now().toUtc().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    final result = await _request(
      'POST',
      '/api/pump/command',
      body: <String, dynamic>{'command': command, 'request_id': requestId},
    );
    if (result is! Map<String, dynamic> ||
        result['request_id'] != requestId ||
        result['accepted'] != true) {
      throw const HttpException(
          'The Pi did not acknowledge the command. Verify the motor state locally before retrying.');
    }
  }

  Future<dynamic> _request(String method, String path,
      {Map<String, dynamic>? body, Duration? timeout}) async {
    final reqTimeout = timeout ?? const Duration(seconds: 15);
    final base = _endpoint;
    final token = _token;
    if (base == null || token == null) {
      throw StateError('Pi connection is not configured.');
    }
    final uri = Uri.parse(base).resolve(path);
    final request =
        await _http.openUrl(method, uri).timeout(const Duration(seconds: 12));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(reqTimeout);
    final text = await utf8.decoder
        .bind(response)
        .join()
        .timeout(reqTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final status = response.statusCode;
      final hint = status == 401 || status == 403
          ? ' Check the owner API key.'
          : status == 404
              ? ' The Pi backend endpoint is not installed.'
              : '';
      throw HttpException('Pi server returned HTTP $status.$hint', uri: uri);
    }
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      throw const FormatException('The Pi server returned invalid JSON.');
    }
  }

  Future<Uint8List> _requestBytes(String method, String path,
      {String resource = 'camera frame'}) async {
    final base = _endpoint;
    final token = _token;
    if (base == null || token == null) {
      throw StateError('Pi connection is not configured.');
    }
    final uri = Uri.parse(base).resolve(path);
    final request =
        await _http.openUrl(method, uri).timeout(const Duration(seconds: 10));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'image/jpeg');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final status = response.statusCode;
      final hint = status == 401 || status == 403
          ? ' Check the owner API key.'
          : status == 404
              ? ' The Pi $resource endpoint is not installed.'
              : '';
      throw HttpException('Pi server returned HTTP $status.$hint', uri: uri);
    }
    if (response.headers.contentType?.mimeType != 'image/jpeg') {
      throw FormatException('The Pi did not return a JPEG $resource.');
    }
    const maxBytes = 2 * 1024 * 1024;
    if (response.contentLength > maxBytes) {
      throw FormatException('The $resource is larger than 2 MB.');
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 12))) {
      if (bytes.length + chunk.length > maxBytes) {
        throw FormatException('The $resource is larger than 2 MB.');
      }
      bytes.addAll(chunk);
    }
    if (bytes.length < 4 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9) {
      throw FormatException('The Pi returned an invalid JPEG $resource.');
    }
    return Uint8List.fromList(bytes);
  }

  void _requireConfigured() {
    if (!isConfigured) {
      throw StateError('Save a Pi server address and owner API key first.');
    }
  }

  void dispose() => _http.close(force: true);
}
