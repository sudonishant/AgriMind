import 'package:flutter/foundation.dart';

import 'elevenlabs_service.dart';

class AudioService {
  static final AudioService _instance = AudioService._internal();
  factory AudioService() => _instance;
  AudioService._internal();

  final ElevenLabsService _elevenLabs = ElevenLabsService();

  bool get isSpeaking => _elevenLabs.isSpeaking;
  bool get isAvailable => _elevenLabs.isAvailable;
  String? get lastError => _elevenLabs.lastError;
  ValueNotifier<bool> get speakingNotifier => _elevenLabs.speakingNotifier;

  /// Speaks text using the installed device text-to-speech engine.
  Future<void> speak({
    required String text,
    required bool isHindi,
    String? voiceId,
  }) async {
    await _elevenLabs.speak(text: text, isHindi: isHindi, voiceId: voiceId);
  }

  Future<void> stop() async {
    await _elevenLabs.stop();
  }
}
