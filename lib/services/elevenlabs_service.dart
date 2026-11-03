import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Legacy service name retained for existing callers. Speech is on-device TTS;
/// no cloud voice provider or API credential is configured by the mobile app.
class ElevenLabsService {
  static final ElevenLabsService _instance = ElevenLabsService._internal();
  factory ElevenLabsService() => _instance;
  ElevenLabsService._internal() {
    _initTts();
  }

  static const String voiceAlice = 'device-default';
  static const String voiceSarah = 'device-default';
  static const String voiceBrian = 'device-default';
  String currentVoiceId = voiceAlice;

  final FlutterTts _tts = FlutterTts();
  bool _isSpeaking = false;
  bool _ready = false;
  String? _lastError;
  bool get isSpeaking => _isSpeaking;
  bool get isAvailable => _ready;
  String? get lastError => _lastError;
  final ValueNotifier<bool> speakingNotifier = ValueNotifier<bool>(false);

  Future<void> _initTts() async {
    try {
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _tts.setStartHandler(() {
        _isSpeaking = true;
        speakingNotifier.value = true;
      });
      _tts.setCompletionHandler(() {
        _isSpeaking = false;
        speakingNotifier.value = false;
      });
      _tts.setCancelHandler(() {
        _isSpeaking = false;
        speakingNotifier.value = false;
      });
      _tts.setErrorHandler((error) {
        _lastError = 'Device speech failed: $error';
        _isSpeaking = false;
        speakingNotifier.value = false;
      });
      _ready = true;
    } catch (error) {
      _ready = false;
      _lastError = 'Device text-to-speech is unavailable: $error';
      if (kDebugMode) debugPrint(_lastError);
    }
  }

  /// Reads text with the installed device speech engine. Returns without claiming
  /// success when the platform TTS engine is missing or errors.
  Future<void> speak({
    required String text,
    required bool isHindi,
    String? voiceId,
  }) async {
    await stop();
    _lastError = null;
    final cleanText = text
        .replaceAll(RegExp(r'[*_#`~]'), '')
        .replaceAll(RegExp(r'\n+'), ' ')
        .trim();
    if (cleanText.isEmpty) return;
    if (!_ready) await _initTts();
    if (!_ready) {
      _lastError ??= 'Device text-to-speech is unavailable.';
      return;
    }

    try {
      await _tts.setLanguage(isHindi ? 'hi-IN' : 'en-IN');
      final result = await _tts.speak(
        cleanText.length > 2000 ? cleanText.substring(0, 2000) : cleanText,
      );
      if (result == 0 || result == false) {
        _lastError = 'The device speech engine could not start playback.';
      }
    } catch (error) {
      _lastError = 'Device speech failed: $error';
      _isSpeaking = false;
      speakingNotifier.value = false;
      if (kDebugMode) debugPrint(_lastError);
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (error) {
      _lastError = 'Could not stop device speech: $error';
    } finally {
      _isSpeaking = false;
      speakingNotifier.value = false;
    }
  }
}
