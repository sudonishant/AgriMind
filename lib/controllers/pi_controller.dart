import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/pi_bluetooth.dart';
import '../models/pi_event.dart';
import '../models/pi_safety_capture.dart';
import '../models/pi_snapshot.dart';
import '../services/pi_api_client.dart';

class PiController extends ChangeNotifier {
  PiController({PiApiClient? api}) : _api = api ?? PiApiClient();

  final PiApiClient _api;
  Timer? _poller;
  Timer? _previewPoller;
  bool _previewActive = false;
  PiSnapshot? snapshot;
  List<PiEvent> events = const <PiEvent>[];
  bool configured = false;
  bool connected = false;
  bool busy = false;
  bool initialized = false;
  String? lastError;
  String? eventsError;
  String? message;
  String? endpoint;
  DateTime? checkedAt;
  Uint8List? cameraFrame;
  DateTime? cameraFrameAt;
  bool cameraPreviewLoading = false;
  String? cameraPreviewError;
  List<PiSafetyCapture> safetyCaptures = const <PiSafetyCapture>[];
  int safetyCaptureTotal = 0;
  String? safetyHistoryCursor;
  PiSafetyStorageStatus? safetyStorage;
  bool safetyHistoryLoading = false;
  String? safetyHistoryError;
  final Set<String> safetyDeletingIds = <String>{};
  PiBluetoothStatus? bluetoothStatus;
  List<PiBluetoothDevice> bluetoothScanResults = const <PiBluetoothDevice>[];
  bool bluetoothBusy = false;
  bool bluetoothScanning = false;
  bool bluetoothScanCompleted = false;
  String? bluetoothError;
  String? bluetoothMessage;
  String whatsappQrState = 'disconnected';
  String? whatsappQrDataUrl;
  String? whatsappPhone;
  String whatsappOwnerPhone = '';
  bool whatsappAutoAlert = false;
  bool whatsappReplyAllChats = true;
  bool whatsappBusy = false;
  String? whatsappError;
  String? whatsappLastReply;
  List<Map<String, dynamic>> whatsappHistory = const <Map<String, dynamic>>[];
  double sirenMinConfidence = 0.72;
  int aiKeyCount = 0;
  List<String> aiKeyPreviews = const <String>[];
  String? aiLastModel;
  bool liveMicActive = false;
  String? liveMicStatus;
  StreamSubscription<dynamic>? _micSub;
  static const MethodChannel _micMethod = MethodChannel('com.agrimind/live_mic');
  static const EventChannel _micEvents =
      EventChannel('com.agrimind/live_mic_frames');

  Future<void> toggleLiveMic() async {
    if (liveMicActive) {
      await stopLiveMic();
      return;
    }
    if (!configured) {
      liveMicStatus = 'Connect the farm hub first.';
      notifyListeners();
      return;
    }
    try {
      final res = await _micMethod.invokeMethod<String>('start');
      if (res == 'permission_requested') {
        liveMicStatus = 'Mic permission allow karein, phir dobara tap karein.';
        notifyListeners();
        return;
      }
      if (res != 'started') {
        liveMicStatus = 'Phone microphone start nahi ho saka.';
        notifyListeners();
        return;
      }
      liveMicActive = true;
      liveMicStatus = 'Live Mic ON — Phone se bolen, Farm Speaker par bajega!';
      notifyListeners();
      await _micSub?.cancel();
      _micSub = _micEvents.receiveBroadcastStream().listen(
        (dynamic chunk) async {
          if (!liveMicActive || chunk is! Uint8List || chunk.isEmpty) return;
          try {
            await _api.sendLiveAudioChunk(chunk);
          } catch (e) {
            liveMicStatus = _friendlyError(e);
            notifyListeners();
          }
        },
        onError: (Object err) {
          liveMicStatus = 'Mic stream error: $err';
          stopLiveMic();
        },
      );
    } catch (e) {
      liveMicActive = false;
      liveMicStatus = 'Live Mic error: $e';
      notifyListeners();
    }
  }

  Future<void> stopLiveMic() async {
    liveMicActive = false;
    await _micSub?.cancel();
    _micSub = null;
    try {
      await _micMethod.invokeMethod<String>('stop');
    } catch (_) {}
    liveMicStatus = 'Live Mic OFF';
    notifyListeners();
  }
  bool aiConfigBusy = false;

  bool get canStart => connected && !busy && (snapshot?.canStartPump ?? false);
  bool get canStop => connected && !busy && (snapshot?.canStopPump ?? false);

  Future<void> initialize() async {
    await _api.loadSavedConfig();
    endpoint = _api.endpoint;
    configured = _api.isConfigured;
    initialized = true;
    notifyListeners();
    if (configured) await refresh();
  }

  void startPolling() {
    _poller?.cancel();
    _poller = Timer.periodic(const Duration(seconds: 8), (_) {
      if (configured && !busy) refresh();
    });
  }

  Future<void> connect({required String address, required String token}) async {
    busy = true;
    lastError = null;
    message = null;
    notifyListeners();
    try {
      final normalized = PiApiClient.normalizeEndpoint(address);
      if (token.trim().isEmpty &&
          _api.isConfigured &&
          normalized == _api.endpoint) {
        await _refreshInternal();
      } else {
        await _api.saveConfig(endpoint: address, token: token);
        await _refreshInternal();
      }
      endpoint = _api.endpoint;
      configured = _api.isConfigured;
      if (!connected) {
        throw StateError(lastError ?? 'Could not verify the Pi server.');
      }
      message =
          'Farm controller connected. This does not confirm that the pump, sensors or camera are physically working.';
    } catch (e) {
      connected = false;
      lastError = _friendlyError(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (busy || !configured) return;
    await _refreshInternal();
  }

  void startCameraPreviewPolling() {
    _previewPoller?.cancel();
    _previewActive = true;
    fetchCameraFrame();
    _previewPoller = Timer.periodic(const Duration(milliseconds: 350), (_) {
      if (_previewActive && configured && !cameraPreviewLoading) {
        fetchCameraFrame();
      }
    });
  }

  void stopCameraPreviewPolling() {
    _previewActive = false;
    _previewPoller?.cancel();
    _previewPoller = null;
  }

  Future<void> fetchCameraFrame() async {
    if (!configured || cameraPreviewLoading) return;
    cameraPreviewLoading = true;
    cameraPreviewError = null;
    if (cameraFrame == null) notifyListeners();
    try {
      final frame = await _api.fetchAnnotatedCameraFrame();
      if (!_previewActive) return;
      cameraFrame = frame;
      cameraFrameAt = DateTime.now();
    } catch (e) {
      if (_previewActive) cameraPreviewError = _friendlyError(e);
    } finally {
      cameraPreviewLoading = false;
      if (_previewActive) notifyListeners();
    }
  }

  Future<void> loadSafetyHistory({bool loadMore = false}) async {
    if (!configured || safetyHistoryLoading) return;
    final cursor = loadMore ? safetyHistoryCursor : null;
    if (loadMore && cursor == null) return;
    safetyHistoryLoading = true;
    safetyHistoryError = null;
    notifyListeners();
    try {
      final page = await _api.fetchSafetyHistory(limit: 50, before: cursor);
      safetyCaptures = loadMore
          ? <PiSafetyCapture>[...safetyCaptures, ...page.captures]
          : page.captures;
      safetyCaptureTotal = page.total;
      safetyHistoryCursor = page.nextCursor;
      safetyStorage = page.storage;
    } catch (e) {
      safetyHistoryError = _friendlyError(e);
    } finally {
      safetyHistoryLoading = false;
      notifyListeners();
    }
  }

  Future<Uint8List> fetchSafetyCaptureImage(String captureId) {
    if (!configured) throw StateError('Connect to the Pi first.');
    return _api.fetchSafetyCaptureImage(captureId);
  }

  Future<Uint8List> fetchSafetyCaptureVideo(String captureId) {
    if (!configured) throw StateError('Connect to the Pi first.');
    return _api.fetchSafetyCaptureVideo(captureId);
  }

  Future<void> deleteSafetyCapture(String captureId) async {
    if (!configured) throw StateError('Connect to the Pi first.');
    if (safetyDeletingIds.contains(captureId)) return;
    safetyDeletingIds.add(captureId);
    safetyHistoryError = null;
    notifyListeners();
    try {
      await _api.deleteSafetyCapture(captureId);
      safetyCaptures = safetyCaptures
          .where((capture) => capture.captureId != captureId)
          .toList(growable: false);
      safetyCaptureTotal = safetyCaptureTotal > 0 ? safetyCaptureTotal - 1 : 0;
    } catch (e) {
      safetyHistoryError = _friendlyError(e);
      rethrow;
    } finally {
      safetyDeletingIds.remove(captureId);
      notifyListeners();
    }
  }

  Future<void> refreshBluetoothStatus() async {
    if (!configured || bluetoothBusy) return;
    bluetoothBusy = true;
    bluetoothError = null;
    bluetoothMessage = null;
    notifyListeners();
    try {
      bluetoothStatus = await _api.fetchBluetoothStatus();
    } catch (e) {
      bluetoothError = _friendlyError(e);
    } finally {
      bluetoothBusy = false;
      notifyListeners();
    }
  }

  Future<void> scanBluetooth() async {
    if (!configured || bluetoothBusy) return;
    bluetoothBusy = true;
    bluetoothScanning = true;
    bluetoothScanCompleted = false;
    bluetoothError = null;
    bluetoothMessage = null;
    bluetoothScanResults = const <PiBluetoothDevice>[];
    notifyListeners();
    try {
      bluetoothScanResults = await _api.scanBluetooth(durationSeconds: 6);
      bluetoothScanCompleted = true;
      try {
        bluetoothStatus = await _api.fetchBluetoothStatus();
      } catch (_) {
        // The scan result is still valid. Keep it visible and distinguish a
        // status refresh problem from the scan itself or a device action.
        bluetoothMessage =
            'Scan completed, but speaker status could not be refreshed. Retry status refresh when the controller is reachable.';
      }
      if (bluetoothMessage == null) {
        if (bluetoothScanResults.isNotEmpty) {
          bluetoothMessage =
              'Found ${bluetoothScanResults.length} speaker(s). Choose Pair or Connect.';
        }
      }
    } catch (e) {
      bluetoothError =
          'Bluetooth scan failed. Check that the controller is reachable and tap “Find speakers” to retry.';
    } finally {
      bluetoothBusy = false;
      bluetoothScanning = false;
      notifyListeners();
    }
  }

  Future<void> pairBluetoothDevice(String address) =>
      _runBluetoothAction('pair', address);

  Future<void> connectBluetoothDevice(String address) =>
      _runBluetoothAction('connect', address);

  Future<void> disconnectBluetoothDevice(String address) =>
      _runBluetoothAction('disconnect', address);

  Future<void> _runBluetoothAction(String action, String address) async {
    if (!configured || bluetoothBusy) return;
    bluetoothBusy = true;
    bluetoothError = null;
    bluetoothMessage = null;
    notifyListeners();
    try {
      if (action == 'pair') {
        await _api.pairBluetoothDevice(address);
      } else if (action == 'connect') {
        await _api.connectBluetoothDevice(address);
      } else if (action == 'disconnect') {
        await _api.disconnectBluetoothDevice(address);
      } else {
        throw StateError('Unsupported Bluetooth action.');
      }
      bluetoothStatus = await _api.fetchBluetoothStatus();
      bluetoothMessage = action == 'disconnect'
          ? 'Speaker disconnected.'
          : action == 'pair'
              ? 'Speaker paired. No sound was played.'
              : 'Speaker connected. No sound was played.';
    } catch (e) {
      bluetoothError = _friendlyError(e);
    } finally {
      bluetoothBusy = false;
      notifyListeners();
    }
  }

  Future<void> playBluetoothTest(
      String address, PiBluetoothSoundChoice choice) async {
    if (!configured || bluetoothBusy) return;
    bluetoothBusy = true;
    bluetoothError = null;
    bluetoothMessage = null;
    notifyListeners();
    try {
      await _api.playBluetoothTest(address: address, choice: choice);
      bluetoothMessage = 'Test sound played once. Nothing else was played.';
    } catch (e) {
      bluetoothError = _friendlyError(e);
    } finally {
      bluetoothBusy = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> detectOrReadImage({
    String? imageBase64,
    String? prompt,
    bool autoDeter = true,
    String language = 'hi',
  }) async {
    return _api.detectOrReadImage(
      imageBase64: imageBase64,
      prompt: prompt,
      autoDeter: autoDeter,
      language: language,
    );
  }

  Future<Uint8List> fetchCameraSnapshotBytes() async {
    return _api.fetchCameraFrame();
  }

  Future<void> _refreshInternal() async {
    try {
      final result = await _api.fetchStatus();
      snapshot = result;
      checkedAt = DateTime.now();
      connected = true;
      lastError = null;
      try {
        events = await _api.fetchEvents();
        eventsError = null;
      } catch (e) {
        eventsError = _friendlyError(e);
      }
    } catch (e) {
      connected = false;
      checkedAt = DateTime.now();
      lastError = _friendlyError(e);
    }
    notifyListeners();
  }

  Future<void> sendPumpCommand(String command) async {
    final allowed = command == 'start'
        ? canStart
        : command == 'stop'
            ? canStop
            : false;
    if (!allowed) {
      throw StateError(command == 'start'
          ? 'Start is locked until fresh status, verified output, clear safety latch, safe interlocks, and known OFF state are confirmed.'
          : 'Stop is available only when a fresh Pi report confirms the verified pump output is ON.');
    }
    busy = true;
    lastError = null;
    message = null;
    notifyListeners();
    try {
      await _api.sendPumpCommand(command);
      await _refreshInternal();
      final expected = command == 'start' ? 'on' : 'off';
      final current = snapshot;
      if (!connected ||
          current == null ||
          !current.hasFreshTimestamp ||
          current.pumpState != expected ||
          !current.pumpStateKnown) {
        message =
            'The Pi acknowledged the request, but fresh pump feedback did not confirm the result. Check the motor and relay locally; do not repeat the command yet.';
      } else {
        message = command == 'start'
            ? 'Pump ON is confirmed by fresh Pi feedback. Continue supervising the system locally.'
            : 'Pump OFF is confirmed by fresh Pi feedback. Physical isolation is not verified.';
      }
    } catch (e) {
      lastError = _friendlyError(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    busy = true;
    notifyListeners();
    await _api.clearConfig();
    endpoint = null;
    configured = false;
    connected = false;
    snapshot = null;
    events = const <PiEvent>[];
    safetyCaptures = const <PiSafetyCapture>[];
    safetyCaptureTotal = 0;
    safetyHistoryCursor = null;
    safetyStorage = null;
    safetyHistoryError = null;
    safetyDeletingIds.clear();
    bluetoothStatus = null;
    bluetoothScanResults = const <PiBluetoothDevice>[];
    bluetoothScanCompleted = false;
    bluetoothError = null;
    bluetoothMessage = null;
    whatsappQrState = 'disconnected';
    whatsappQrDataUrl = null;
    whatsappPhone = null;
    whatsappOwnerPhone = '';
    whatsappAutoAlert = false;
    whatsappError = null;
    whatsappLastReply = null;
    whatsappHistory = const <Map<String, dynamic>>[];
    checkedAt = null;
    lastError = null;
    eventsError = null;
    stopCameraPreviewPolling();
    cameraFrame = null;
    cameraFrameAt = null;
    cameraPreviewError = null;
    message = 'Saved farm controller connection removed from this phone.';
    busy = false;
    notifyListeners();
  }

  Future<void> refreshWhatsAppStatus() async {
    if (!configured || whatsappBusy) return;
    whatsappBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      final cfg = await _api.fetchWhatsAppConfig();
      whatsappOwnerPhone = (cfg['owner_phone'] as String?) ?? '';
      whatsappAutoAlert = cfg['auto_alert_enabled'] == true;
      whatsappReplyAllChats = cfg['reply_all_chats'] != false;
      final recents = cfg['recent_commands'];
      if (recents is List) {
        whatsappHistory = recents.whereType<Map<String, dynamic>>().toList();
      }
      final qr = await _api.fetchWhatsAppQrStatus();
      whatsappQrState = (qr['state'] as String?) ?? 'disconnected';
      whatsappQrDataUrl = qr['qr_data_url'] as String?;
      whatsappPhone = qr['phone'] as String?;
      await refreshAiConfig();
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      whatsappBusy = false;
      notifyListeners();
    }
  }

  Future<void> connectWhatsAppQr() async {
    if (!configured || whatsappBusy) return;
    whatsappBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      await _api.connectWhatsAppQr();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final qr = await _api.fetchWhatsAppQrStatus();
      whatsappQrState = (qr['state'] as String?) ?? 'connecting';
      whatsappQrDataUrl = qr['qr_data_url'] as String?;
      whatsappPhone = qr['phone'] as String?;
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      whatsappBusy = false;
      notifyListeners();
    }
  }

  Future<void> disconnectWhatsAppQr() async {
    if (!configured || whatsappBusy) return;
    whatsappBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      await _api.disconnectWhatsAppQr();
      whatsappQrState = 'disconnected';
      whatsappQrDataUrl = null;
      whatsappPhone = null;
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      whatsappBusy = false;
      notifyListeners();
    }
  }

  Future<void> saveWhatsAppSettings({
    String? ownerPhone,
    bool? autoAlertEnabled,
    bool? replyAllChats,
  }) async {
    if (!configured) return;
    whatsappBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      final cfg = await _api.saveWhatsAppConfig(
        ownerPhone: ownerPhone,
        autoAlertEnabled: autoAlertEnabled,
        replyAllChats: replyAllChats,
      );
      whatsappOwnerPhone = (cfg['owner_phone'] as String?) ?? '';
      whatsappAutoAlert = cfg['auto_alert_enabled'] == true;
      whatsappReplyAllChats = cfg['reply_all_chats'] != false;
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      whatsappBusy = false;
      notifyListeners();
    }
  }

  Future<void> refreshAiConfig() async {
    if (!configured) return;
    try {
      final ai = await _api.fetchAiConfig();
      final thresh = ai['siren_min_confidence'];
      if (thresh is num) sirenMinConfidence = thresh.toDouble();
      final kc = ai['key_count'];
      if (kc is int) aiKeyCount = kc;
      final previews = ai['key_previews'];
      if (previews is List) {
        aiKeyPreviews = previews.whereType<String>().toList();
      }
      aiLastModel = ai['last_used_model'] as String?;
      notifyListeners();
    } catch (_) {
      // Optional route on legacy hubs
    }
  }

  Future<void> saveAiSettings({
    String? openrouterKeys,
    double? sirenMinConfidence,
  }) async {
    if (!configured || aiConfigBusy) return;
    aiConfigBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      final ai = await _api.saveAiConfig(
        openrouterKeys: openrouterKeys,
        sirenMinConfidence: sirenMinConfidence,
      );
      final thresh = ai['siren_min_confidence'];
      if (thresh is num) this.sirenMinConfidence = thresh.toDouble();
      final kc = ai['key_count'];
      if (kc is int) aiKeyCount = kc;
      final previews = ai['key_previews'];
      if (previews is List) {
        aiKeyPreviews = previews.whereType<String>().toList();
      }
      aiLastModel = ai['last_used_model'] as String?;
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      aiConfigBusy = false;
      notifyListeners();
    }
  }

  Future<String> executeVoicePrompt(String prompt) async {
    if (!configured) {
      return 'Pehle Farm Hub ko connect karein (Connect farm controller).';
    }
    try {
      final res = await _api.sendAiChat(prompt, language: 'hi');
      final reply = (res['reply'] as String?)?.trim() ?? '';
      await _refreshInternal();
      return reply.isNotEmpty ? reply : 'Command complete.';
    } catch (e) {
      return _friendlyError(e);
    }
  }

  Future<void> sendWhatsAppCommand(String text) async {
    if (!configured || text.trim().isEmpty) return;
    whatsappBusy = true;
    whatsappError = null;
    notifyListeners();
    try {
      final res = await _api.sendWhatsAppCommand(text.trim());
      whatsappLastReply = res['reply'] as String?;
      final cfg = await _api.fetchWhatsAppConfig();
      final recents = cfg['recent_commands'];
      if (recents is List) {
        whatsappHistory = recents.whereType<Map<String, dynamic>>().toList();
      }
      await _refreshInternal();
    } catch (e) {
      whatsappError = _friendlyError(e);
    } finally {
      whatsappBusy = false;
      notifyListeners();
    }
  }

  String _friendlyError(Object error) {
    if (error is SocketException) {
      return 'Could not reach the farm controller. Check that your phone and controller are online and on the same private network.';
    }
    if (error is TimeoutException) {
      return 'The farm controller did not respond in time. Its current status is not confirmed.';
    }
    if (error is FormatException) {
      return 'The farm controller sent a reply this app could not read.';
    }
    if (error is HttpException) {
      final message = error.message.toLowerCase();
      if (message.contains('http 401') || message.contains('http 403')) {
        return 'The connection was not accepted. Check the controller address and private connection key.';
      }
      if (message.contains('http 404')) {
        return 'This feature is not available on the farm controller yet.';
      }
      return 'The farm controller could not complete the request. Check the connection and try again.';
    }
    if (error is StateError) {
      final message = error.message.toString();
      if (message.contains('Start is locked')) {
        return 'Pump start is locked. The controller needs a current status, confirmed pump output, a clear safety lock, passed safety checks and a confirmed OFF state.';
      }
      if (message.contains('Stop is available only')) {
        return 'Pump stop is available only when a current controller report confirms it is ON.';
      }
      if (message.contains('not configured') ||
          message.contains('Save a Pi server')) {
        return 'Connect the farm controller first.';
      }
      if (message.contains('Could not verify')) {
        return 'Could not verify the farm controller connection.';
      }
      return message;
    }
    return 'Could not complete that request. Check the farm controller connection and try again.';
  }

  @override
  void dispose() {
    _poller?.cancel();
    _previewPoller?.cancel();
    _micSub?.cancel();
    _api.dispose();
    super.dispose();
  }
}
