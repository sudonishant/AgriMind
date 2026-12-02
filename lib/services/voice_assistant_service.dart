import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Pure wakeup-word matcher for Alexa-style hands-free AgriMind activation.
/// Matches "AgriMind", "Hey AgriMind", "OK AgriMind", and phonetic variants like "antimind".
String? extractAgriMindWakeCommand(String spoken) {
  final cleaned = spoken.trim();
  if (cleaned.isEmpty) return null;
  final re = RegExp(
    r'(?:hey|ok|okay|hi|hello|सुनो|अरे)?\s*(?:agri\s*mind|agrimind|antimind|anti\s*mind|agri\s*mine)',
    caseSensitive: false,
  );
  final match = re.firstMatch(cleaned);
  if (match == null) return null;
  return cleaned
      .substring(match.end)
      .replaceFirst(RegExp(r'^[\s,.:;!?]+'), '')
      .trim();
}

class VoiceAssistantController extends ChangeNotifier {
  VoiceAssistantController({
    Future<String> Function(String prompt)? onCommand,
  }) : _onCommand = onCommand;

  Future<String> Function(String prompt)? _onCommand;

  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _sttInitialized = false;
  bool _ttsInitialized = false;
  bool _disposed = false;
  bool _awaitingFollowupCommand = false;
  Timer? _restartTimer;

  bool handsFreeEnabled = false;
  bool speakRepliesEnabled = true;
  bool isListening = false;
  bool isProcessing = false;
  bool isAwake = false;
  String lastHeard = '';
  String lastReply = 'Say "Hey AgriMind" or tap Mic to ask anything.';
  String? error;

  void attachCommandHandler(Future<String> Function(String prompt) handler) {
    _onCommand = handler;
  }

  Future<bool> _ensureStt() async {
    if (_sttInitialized) return true;
    try {
      _sttInitialized = await _stt.initialize(
        onStatus: _handleSttStatus,
        onError: _handleSttError,
      );
      return _sttInitialized;
    } catch (e) {
      error = 'Speech engine unavailable: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> _ensureTts() async {
    if (_ttsInitialized) return;
    _ttsInitialized = true;
    try {
      await _tts.setLanguage('hi-IN');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
    } catch (_) {
      // Ignore in test / headless environments
    }
  }

  Future<void> speak(String text) async {
    if (!speakRepliesEnabled || text.trim().isEmpty) return;
    await _ensureTts();
    try {
      final clean = text
          .replaceAll(RegExp(r'[*`•🌾✅🛑📷🔊⚠️🚨🌿]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final truncated = clean.length > 260 ? clean.substring(0, 260) : clean;
      await _tts.stop();
      await _tts.speak(truncated);
    } catch (_) {
      // Ignore audio errors cleanly
    }
  }

  void _handleSttStatus(String status) {
    if (_disposed) return;
    if (status == 'listening') {
      isListening = true;
      notifyListeners();
    } else if (status == 'notListening' || status == 'done') {
      isListening = false;
      notifyListeners();
      if (handsFreeEnabled && !isProcessing) {
        _scheduleNextListen();
      }
    }
  }

  void _handleSttError(dynamic err) {
    if (_disposed) return;
    isListening = false;
    notifyListeners();
    if (handsFreeEnabled && !isProcessing) {
      _scheduleNextListen(delayMs: 900);
    }
  }

  void _scheduleNextListen({int delayMs = 450}) {
    _restartTimer?.cancel();
    if (!handsFreeEnabled || _disposed) return;
    _restartTimer = Timer(Duration(milliseconds: delayMs), () {
      if (handsFreeEnabled && !isListening && !isProcessing && !_disposed) {
        _startListening(requireWakeWord: !_awaitingFollowupCommand);
      }
    });
  }

  Future<void> toggleHandsFree() async {
    if (handsFreeEnabled) {
      await stopHandsFree();
    } else {
      handsFreeEnabled = true;
      error = null;
      _awaitingFollowupCommand = false;
      notifyListeners();
      final ok = await _ensureStt();
      if (!ok) {
        handsFreeEnabled = false;
        error ??= 'Microphone permission or speech recognition unavailable.';
        notifyListeners();
        return;
      }
      await _startListening(requireWakeWord: true);
    }
  }

  Future<void> stopHandsFree() async {
    handsFreeEnabled = false;
    _awaitingFollowupCommand = false;
    isAwake = false;
    _restartTimer?.cancel();
    try {
      if (_sttInitialized && _stt.isListening) {
        await _stt.stop();
      }
    } catch (_) {}
    isListening = false;
    notifyListeners();
  }

  Future<void> listenOnceNow() async {
    error = null;
    final ok = await _ensureStt();
    if (!ok) {
      error ??= 'Microphone permission needed to speak.';
      notifyListeners();
      return;
    }
    _awaitingFollowupCommand = true;
    isAwake = true;
    notifyListeners();
    await _startListening(requireWakeWord: false);
  }

  Future<void> _startListening({required bool requireWakeWord}) async {
    if (_disposed || isProcessing) return;
    try {
      if (_stt.isListening) await _stt.stop();
      isListening = true;
      notifyListeners();
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.confirmation,
          cancelOnError: true,
          partialResults: false,
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 2),
        ),
        onResult: (result) async {
          if (!result.finalResult || _disposed) return;
          final words = result.recognizedWords.trim();
          if (words.isEmpty) return;
          lastHeard = words;
          notifyListeners();

          if (requireWakeWord) {
            final trailing = extractAgriMindWakeCommand(words);
            if (trailing == null) {
              return;
            }
            if (trailing.isEmpty) {
              _awaitingFollowupCommand = true;
              isAwake = true;
              lastReply = 'Haan boliye, AgriMind sun raha hai...';
              notifyListeners();
              await speak('Haan boliye, main sun raha hoon');
              _scheduleNextListen(delayMs: 650);
              return;
            }
            await runCommand(trailing);
          } else {
            _awaitingFollowupCommand = false;
            final stripped = extractAgriMindWakeCommand(words);
            await runCommand((stripped != null && stripped.isNotEmpty) ? stripped : words);
          }
        },
      );
    } catch (e) {
      isListening = false;
      error = 'Listen error: $e';
      notifyListeners();
    }
  }

  Future<void> runCommand(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || _onCommand == null || isProcessing) return;
    isProcessing = true;
    isAwake = true;
    lastHeard = trimmed;
    error = null;
    notifyListeners();
    try {
      try {
        if (_sttInitialized && _stt.isListening) await _stt.stop();
      } catch (_) {}
      final reply = await _onCommand!(trimmed);
      lastReply = reply;
      await speak(reply);
    } catch (e) {
      error = e.toString();
      lastReply = 'Command failed: $e';
    } finally {
      isProcessing = false;
      isAwake = false;
      notifyListeners();
      if (handsFreeEnabled) {
        _scheduleNextListen(delayMs: 800);
      }
    }
  }

  Future<void> toggleSpeakReplies() async {
    speakRepliesEnabled = !speakRepliesEnabled;
    if (!speakRepliesEnabled) {
      try {
        await _tts.stop();
      } catch (_) {}
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _restartTimer?.cancel();
    try {
      if (_sttInitialized && _stt.isListening) _stt.stop();
    } catch (_) {}
    super.dispose();
  }
}
