import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

class OpenRouterOAuthService {
  StreamSubscription<HttpRequest>? _subscription;
  Completer<void>? _cancelled;

  void cancel() {
    final cancelled = _cancelled;
    if (cancelled != null && !cancelled.isCompleted) cancelled.complete();
  }

  Future<String> connect() async {
    final cancelled = Completer<void>();
    _cancelled = cancelled;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final verifier = _randomUrlSafe(32);
    final challenge = codeChallengeFor(verifier);
    final state = _randomUrlSafe(24);
    final callbackUri = Uri(
      scheme: 'http',
      host: 'localhost',
      port: server.port,
      path: '/agrimind/openrouter/callback',
      queryParameters: <String, String>{'state': state},
    );
    final callback = Completer<Uri>();

    _subscription = server.listen((request) async {
      if (request.uri.path != '/agrimind/openrouter/callback') {
        request.response
          ..statusCode = HttpStatus.notFound
          ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
          ..write('Not found');
        await request.response.close();
        return;
      }
      final returnedState = request.uri.queryParameters['state'];
      final code = request.uri.queryParameters['code'];
      final error = request.uri.queryParameters['error'];
      if (returnedState != state || code == null || code.isEmpty) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
          ..write(
              '<!doctype html><title>AgriMind</title><p>OpenRouter sign-in did not finish. Return to AgriMind and try again.</p>');
        await request.response.close();
        if (!callback.isCompleted) {
          callback.completeError(OpenRouterException(error == null
              ? 'OpenRouter sign-in returned an invalid callback.'
              : 'OpenRouter sign-in was cancelled or denied.'));
        }
        return;
      }
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..write(
            '<!doctype html><title>AgriMind</title><p>OpenRouter connected. You can return to AgriMind.</p>');
      await request.response.close();
      if (!callback.isCompleted) callback.complete(request.uri);
    });

    try {
      final authUri = Uri.https('openrouter.ai', '/auth', <String, String>{
        'callback_url': callbackUri.toString(),
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      });
      final opened =
          await launchUrl(authUri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw const OpenRouterException(
            'Could not open OpenRouter sign-in in the browser.');
      }

      final returnedUri = await Future.any<Uri>(<Future<Uri>>[
        callback.future,
        cancelled.future.then<Uri>((_) => throw const OpenRouterException(
            'OpenRouter sign-in was cancelled.')),
      ]).timeout(const Duration(minutes: 4), onTimeout: () {
        throw const OpenRouterException(
            'OpenRouter sign-in timed out. Tap Connect and try again.');
      });
      final code = returnedUri.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const OpenRouterException(
            'OpenRouter did not return an authorization code.');
      }
      return await _exchangeCode(code, verifier);
    } on OpenRouterException {
      rethrow;
    } on TimeoutException {
      throw const OpenRouterException(
          'OpenRouter sign-in timed out. Tap Connect and try again.');
    } on SocketException {
      throw const OpenRouterException(
          'Could not complete OpenRouter sign-in. Check the internet connection.');
    } finally {
      await _subscription?.cancel();
      _subscription = null;
      await server.close(force: true);
      _cancelled = null;
    }
  }

  Future<String> _exchangeCode(String code, String verifier) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .postUrl(Uri.https('openrouter.ai', '/api/v1/auth/keys'))
          .timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'application/json')
        ..set(HttpHeaders.acceptHeader, 'application/json');
      request.add(utf8.encode(jsonEncode(<String, String>{
        'code': code,
        'code_challenge_method': 'S256',
        'code_verifier': verifier,
      })));
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      final raw = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      final payload = jsonDecode(raw);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = payload is Map ? payload['error'] : null;
        final message = error is Map ? error['message'] : error;
        throw OpenRouterException(message is String && message.isNotEmpty
            ? 'OpenRouter sign-in failed: $message'
            : 'OpenRouter sign-in failed with HTTP ${response.statusCode}.');
      }
      final key = payload is Map ? payload['key'] : null;
      if (key is! String || key.trim().isEmpty) {
        throw const OpenRouterException(
            'OpenRouter did not return an API credential. No key was saved.');
      }
      return key.trim();
    } on OpenRouterException {
      rethrow;
    } on TimeoutException {
      throw const OpenRouterException(
          'OpenRouter authorization timed out. Try connecting again.');
    } on SocketException {
      throw const OpenRouterException(
          'Could not reach OpenRouter to finish sign-in.');
    } on FormatException {
      throw const OpenRouterException(
          'OpenRouter returned an unreadable sign-in response.');
    } finally {
      client.close(force: true);
    }
  }

  static String _randomUrlSafe(int byteLength) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String codeChallengeFor(String verifier) => base64Url
      .encode(sha256.convert(ascii.encode(verifier)).bytes)
      .replaceAll('=', '');
}

class OpenRouterChatService {
  OpenRouterChatService(
      {HttpClient? client, this.timeout = const Duration(seconds: 45)})
      : _client = client ?? (HttpClient()..connectionTimeout = timeout);

  static const endpoint = 'https://openrouter.ai/api/v1/chat/completions';
  static const requestedModel = 'openrouter/free';
  static const fastFreeFallbackModels = <String>[
    'nvidia/nemotron-3.5-lightning:free',
    'google/gemma-4-26b-a4b-it:free',
    requestedModel,
  ];
  static const systemPrompt =
      'You are AgriMind, a friendly and cautious farm-planning assistant for a non-technical farmer. Use short, everyday wording and answer the question directly. If the user only greets you (for example, Namaste! Aaj kis kheti ki madad chahiye?), reply with one friendly sentence or one clarifying question, not a lecture, list, or field-data summary. Use shared field details only when useful to the question; never repeat unrelated metadata. Do not invent measurements, claim to diagnose disease from text alone, prescribe pesticide doses, or recommend operating/unlocking pumps or other hardware. Ask for missing context and encourage local agronomist or product-label guidance for consequential crop-treatment decisions.';
  final HttpClient _client;
  final Duration timeout;
  bool _closed = false;

  Future<String> sendMessage({
    required String apiKey,
    required List<OpenRouterChatTurn> conversation,
    String? fieldContext,
  }) async {
    if (_closed) throw StateError('OpenRouter service is closed.');
    final keys = apiKey
        .split(RegExp(r'[\n,;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (keys.isEmpty) {
      throw const OpenRouterException('Connect your OpenRouter account first.');
    }
    final recent = conversation.length > 16
        ? conversation.sublist(conversation.length - 16)
        : conversation;
    final messages = <Map<String, String>>[
      const <String, String>{
        'role': 'system',
        'content': OpenRouterChatService.systemPrompt
      },
      if (fieldContext != null && fieldContext.trim().isNotEmpty)
        {
          'role': 'system',
          'content':
              'The user explicitly chose to share this farm context for this chat: $fieldContext. Use it cautiously. Do not invent sensor data, diagnose crop disease from text alone, prescribe pesticide doses, or operate irrigation hardware. Clearly distinguish general guidance from local agronomy advice.'
        },
      ...recent.map((turn) => <String, String>{
            'role': turn.isUser ? 'user' : 'assistant',
            'content': turn.text,
          }),
    ];

    OpenRouterException? lastErr;
    for (final model in fastFreeFallbackModels) {
      for (final key in keys) {
        try {
          return await _postOnce(apiKey: key, model: model, messages: messages);
        } on OpenRouterException catch (e) {
          lastErr = e;
          // Keep trying alternate key / fallback free model cleanly
          continue;
        }
      }
    }
    throw lastErr ??
        const OpenRouterException(
            'OpenRouter returned no answer. Try again later.');
  }

  Future<String> _postOnce({
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
  }) async {
    final body = <String, dynamic>{
      'model': model,
      'messages': messages,
      'temperature': 0.4,
      'max_tokens': 700,
      'stream': false,
    };

    try {
      final request =
          await _client.postUrl(Uri.parse(endpoint)).timeout(timeout);
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'application/json')
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${apiKey.trim()}')
        ..set('X-Title', 'AgriMind');
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(timeout);
      final raw = await utf8.decoder.bind(response).join().timeout(timeout);
      final payload = jsonDecode(raw);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = payload is Map ? payload['error'] : null;
        final details = error is Map ? error['message'] : error;
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw const OpenRouterException(
              'OpenRouter rejected the saved key. Check the in-app key field or connect again.');
        }
        if (response.statusCode == 429) {
          throw const OpenRouterException(
              'OpenRouter free-model rate limit reached. Wait and retry; free access is not unlimited.');
        }
        throw OpenRouterException(details is String && details.isNotEmpty
            ? 'OpenRouter returned HTTP ${response.statusCode}: $details'
            : 'OpenRouter returned HTTP ${response.statusCode}.');
      }
      if (payload is! Map ||
          payload['choices'] is! List ||
          (payload['choices'] as List).isEmpty) {
        throw const OpenRouterException(
            'OpenRouter returned no answer. Try again later.');
      }
      final choice = (payload['choices'] as List).first;
      final message = choice is Map ? choice['message'] : null;
      final content = message is Map ? message['content'] : null;
      final answer = content is String
          ? content.trim()
          : content is List
              ? content
                  .whereType<Map>()
                  .map((part) => part['text'])
                  .whereType<String>()
                  .join('\n')
                  .trim()
              : '';
      if (answer.isEmpty) {
        throw const OpenRouterException('OpenRouter returned an empty answer.');
      }
      return answer;
    } on OpenRouterException {
      rethrow;
    } on TimeoutException {
      throw const OpenRouterException(
          'OpenRouter did not respond in time. Try again shortly.');
    } on SocketException {
      throw const OpenRouterException(
          'Could not connect to OpenRouter. Check internet access.');
    } on FormatException {
      throw const OpenRouterException(
          'OpenRouter returned an unreadable response.');
    } on HttpException {
      throw const OpenRouterException('The OpenRouter request failed.');
    }
  }

  void close() {
    if (!_closed) {
      _closed = true;
      _client.close(force: true);
    }
  }
}

class OpenRouterChatTurn {
  const OpenRouterChatTurn({required this.text, required this.isUser});
  final String text;
  final bool isUser;
}

class OpenRouterException implements Exception {
  const OpenRouterException(this.message);
  final String message;
  @override
  String toString() => message;
}
