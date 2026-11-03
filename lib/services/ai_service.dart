import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// Errors raised when AgriMind's backend is unavailable or returns no usable result.
class AiServiceException implements Exception {
  final String message;
  const AiServiceException(this.message);

  @override
  String toString() => message;
}

/// Client for the AgriMind HTTPS proxy. No provider credentials belong in the app.
class AiService {
  static String _baseUrl = '';
  static String _apiKey = '';
  static http.Client _client = http.Client();
  static const Duration _timeout = Duration(seconds: 20);

  /// Settings provide the user/gateway-scoped key; [client] is injectable for tests.
  static void configure({
    required String baseUrl,
    required String apiKey,
    http.Client? client,
  }) {
    _baseUrl = baseUrl.trim();
    _apiKey = apiKey.trim();
    if (client != null) _client = client;
  }

  static Uri _endpoint(String path) {
    final base = Uri.tryParse(_baseUrl);
    if (base == null ||
        base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const AiServiceException(
        'AI is not configured. Set the HTTPS AgriMind backend URL in app settings.',
      );
    }
    if (_apiKey.isEmpty) {
      throw const AiServiceException(
        'AI is not configured. Set the backend API key in secure app settings.',
      );
    }
    return base.replace(
      path: '${base.path.replaceFirst(RegExp(r'/+$'), '')}$path',
      query: null,
      fragment: null,
    );
  }

  static Map<String, String> get _headers => {
    'X-API-Key': _apiKey,
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  /// POST /api/ai/chat: {prompt, context, language} -> {answer}.
  static Future<String> chatWithAgriMind({
    required String prompt,
    required String currentContext,
    required bool isHindi,
  }) async {
    final question = prompt.trim();
    if (question.isEmpty) {
      throw const AiServiceException('Enter a question first.');
    }
    if (question.length > 4000) {
      throw const AiServiceException(
        'Question is too long (maximum 4,000 characters).',
      );
    }
    if (currentContext.length > 4000) {
      throw const AiServiceException('Field context is too long to send.');
    }
    final uri = _endpoint('/api/ai/chat');
    try {
      final response = await _client
          .post(
            uri,
            headers: _headers,
            body: jsonEncode({
              'prompt': question,
              'context': currentContext,
              'language': isHindi ? 'hi' : 'en',
            }),
          )
          .timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AiServiceException(
          _httpError(response.statusCode, body: response.body),
        );
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final answer = data is Map ? data['answer'] : null;
      if (answer is! String || answer.trim().isEmpty) {
        throw const AiServiceException(
          'The AI service returned an empty or invalid answer.',
        );
      }
      return answer.trim();
    } on AiServiceException {
      rethrow;
    } on TimeoutException {
      throw const AiServiceException(
        'The AgriMind AI request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const AiServiceException(
        'Could not connect to the AgriMind AI service. Check your connection and try again.',
      );
    } on FormatException {
      throw const AiServiceException(
        'The AgriMind AI service returned an invalid response.',
      );
    } catch (_) {
      throw const AiServiceException(
        'The AgriMind AI request failed. Please try again later.',
      );
    }
  }

  /// POST /api/leaf/diagnose with real image bytes; metadata-only input is forbidden.
  static Future<Map<String, dynamic>> analyzeImage({
    required String imagePath,
    required String fileName,
    required String crop,
    required String context,
    required bool isHindi,
  }) async {
    final normalizedName = fileName
        .replaceAll('\\', '/')
        .split('/')
        .last
        .trim();
    final extension = normalizedName.contains('.')
        ? normalizedName.split('.').last.toLowerCase()
        : '';
    final mediaSubtype = switch (extension) {
      'jpg' || 'jpeg' => 'jpeg',
      'png' => 'png',
      'webp' => 'webp',
      _ => throw const AiServiceException(
        'Image type not supported. Choose a JPEG, PNG, or WebP image.',
      ),
    };
    final file = File(imagePath);
    if (!await file.exists()) {
      throw const AiServiceException(
        'The selected image is no longer available. Choose it again.',
      );
    }
    final length = await file.length();
    if (length == 0) {
      throw const AiServiceException(
        'The selected image is empty. Choose another image.',
      );
    }
    if (length > 5 * 1024 * 1024) {
      throw const AiServiceException(
        'Image exceeds the 5 MB upload limit. Choose a smaller image.',
      );
    }
    final header = await file
        .openRead(0, 12)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
    final validSignature = switch (mediaSubtype) {
      'jpeg' =>
        header.length >= 3 &&
            header[0] == 0xff &&
            header[1] == 0xd8 &&
            header[2] == 0xff,
      'png' =>
        header.length >= 8 &&
            const [
              0x89,
              0x50,
              0x4e,
              0x47,
              0x0d,
              0x0a,
              0x1a,
              0x0a,
            ].indexed.every((entry) => header[entry.$1] == entry.$2),
      'webp' =>
        header.length >= 12 &&
            String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
            String.fromCharCodes(header.sublist(8, 12)) == 'WEBP',
      _ => false,
    };
    if (!validSignature) {
      throw const AiServiceException(
        'Image content does not match its JPEG, PNG, or WebP extension. Choose a valid image.',
      );
    }
    if (crop.length > 80 || context.length > 2000) {
      throw const AiServiceException('Image context is too long.');
    }

    final uri = _endpoint('/api/leaf/diagnose');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll({'X-API-Key': _apiKey, 'Accept': 'application/json'})
      ..fields['crop'] = crop.trim()
      ..fields['context'] = context.trim()
      ..fields['language'] = isHindi ? 'hi' : 'en';
    request.files.add(
      await http.MultipartFile.fromPath(
        'image',
        imagePath,
        filename: normalizedName,
        contentType: MediaType('image', mediaSubtype),
      ),
    );

    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AiServiceException(
          _httpError(response.statusCode, body: response.body),
        );
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['diagnosed'] != true) {
        final detail = data is Map
            ? data['detail'] ?? data['message'] ?? data['code']
            : null;
        throw AiServiceException(
          _detailText(detail) ??
              'The vision model did not diagnose this image.',
        );
      }
      final analysis = data['analysis'];
      if (analysis is! String || analysis.trim().isEmpty) {
        throw const AiServiceException(
          'The vision service returned no analysis.',
        );
      }
      final confidence = data['confidence'];
      final severity = data['severity'];
      if (confidence != null &&
          (confidence is! num ||
              !confidence.toDouble().isFinite ||
              confidence < 0 ||
              confidence > 100)) {
        throw const AiServiceException(
          'The vision service returned an invalid confidence value.',
        );
      }
      if (severity != null &&
          (severity is! num ||
              !severity.toDouble().isFinite ||
              severity < 0 ||
              severity > 100)) {
        throw const AiServiceException(
          'The vision service returned an invalid severity value.',
        );
      }
      final recommendations = data['recommendations'];
      if (recommendations != null &&
          (recommendations is! List ||
              recommendations.any((item) => item is! String))) {
        throw const AiServiceException(
          'The vision service returned invalid recommendations.',
        );
      }
      final caveat = data['caveat'];
      return {
        'success': true,
        'analysis': analysis.trim(),
        'disease': data['disease'],
        'confidence': confidence,
        'severity': severity,
        'recommendations': recommendations ?? const <dynamic>[],
        'caveat': caveat is String && caveat.trim().isNotEmpty ? caveat.trim() : 'AI suggestions are not a definitive diagnosis; consult a qualified local agronomist.',
      };
    } on AiServiceException {
      rethrow;
    } on TimeoutException {
      throw const AiServiceException(
        'Image analysis timed out. Please try again.',
      );
    } on http.ClientException {
      throw const AiServiceException(
        'Could not connect to the AgriMind image-analysis service. Check your internet connection.',
      );
    } on FormatException {
      throw const AiServiceException(
        'The image-analysis service returned an invalid response.',
      );
    } catch (_) {
      throw const AiServiceException(
        'Image analysis failed. Please try again later.',
      );
    }
  }

  /// Explicitly disabled until a real image reaches the vision route.
  static Future<Map<String, dynamic>> analyzeSoilOrCrop({
    required String analysisType,
    required Map<String, dynamic> metadata,
    required bool isHindi,
  }) async => {
    'success': false,
    'error': 'Image analysis is unavailable: no captured image or configured vision endpoint is provided.',
  };

  static String? _detailText(dynamic detail) {
    if (detail is String && detail.trim().isNotEmpty) return detail.trim();
    if (detail is Map) {
      final message = detail['message'] ?? detail['code'];
      if (message is String && message.trim().isNotEmpty) return message.trim();
    }
    return null;
  }

  static String _httpError(int statusCode, {String? body}) {
    if (body != null && body.isNotEmpty) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final detail = _detailText(
            decoded['detail'] ?? decoded['message'] ?? decoded['code'],
          );
          if (detail != null) return detail;
        }
      } catch (_) {}
    }
    if (statusCode == 401 || statusCode == 403) {
      return 'The AgriMind backend rejected its API key (HTTP $statusCode). Check backend configuration.';
    }
    if (statusCode == 404) {
      return 'The AgriMind AI endpoint is not available on this backend (HTTP 404).';
    }
    if (statusCode == 429) {
      return 'The AgriMind AI service is busy. Please wait and try again.';
    }
    if (statusCode >= 500) {
      return 'The AgriMind AI service is temporarily unavailable (HTTP $statusCode).';
    }
    return 'The AgriMind AI request was rejected (HTTP $statusCode).';
  }
}
