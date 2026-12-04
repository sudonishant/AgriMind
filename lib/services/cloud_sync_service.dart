import 'dart:async';
import 'dart:convert';
import 'dart:io';

class CloudSyncException implements Exception {
  const CloudSyncException(this.message);
  final String message;

  @override
  String toString() => 'CloudSyncException: $message';
}

class CloudSyncSnapshot {
  const CloudSyncSnapshot(
      {required this.snapshotId, required this.snapshot, this.clientVersion});

  final String? snapshotId;
  final Map<String, dynamic>? snapshot;
  final int? clientVersion;
}

class CloudSyncService {
  CloudSyncService({HttpClient? client, Uri? endpoint})
      : _client = client ?? HttpClient(),
        _endpoint = endpoint ?? defaultEndpoint;

  /// Backup destination.
  ///
  /// Override at build time so a deployment never silently sends farmer data to
  /// somebody else's tenant:
  ///   flutter build apk --dart-define=AGRIMIND_SYNC_URL=https://your-host/sync/
  /// Only HTTPS is accepted; an invalid override falls back to the default.
  static Uri get defaultEndpoint {
    const configured = String.fromEnvironment('AGRIMIND_SYNC_URL');
    if (configured.isNotEmpty) {
      final parsed = Uri.tryParse(configured);
      if (parsed != null && parsed.scheme == 'https' && parsed.host.isNotEmpty) {
        return parsed;
      }
    }
    return Uri.parse(
        'https://agrimind-60090430956.development.catalystserverless.in/server/agrimind_user_sync/');
  }

  final Uri _endpoint;
  final HttpClient _client;
  static const _timeout = Duration(seconds: 18);
  static const _maxResponseBytes = 1024 * 1024;

  Future<CloudSyncSnapshot> fetchSnapshot(String token) async {
    final body = await _request('GET', token);
    final decoded = _decode(body);
    if (decoded['schema'] != 1) {
      throw const CloudSyncException(
          'The cloud backup response was not valid.');
    }
    final raw = decoded['snapshot'];
    final version =
        decoded['clientVersion'] ?? (raw is Map ? raw['clientVersion'] : null);
    return CloudSyncSnapshot(
      snapshotId: decoded['snapshotId'] is String
          ? decoded['snapshotId'] as String
          : null,
      snapshot: raw is Map ? Map<String, dynamic>.from(raw) : null,
      clientVersion: version is int && version >= 0 ? version : null,
    );
  }

  Future<String> uploadSnapshot(String token, Map<String, dynamic> snapshot,
      {int? clientVersion}) async {
    final body = await _request('PUT', token, payload: <String, dynamic>{
      'schema': 1,
      'snapshot': <String, dynamic>{
        ...snapshot,
        if (clientVersion != null && clientVersion >= 0)
          'clientVersion': clientVersion,
      },
    });
    final decoded = _decode(body);
    final id = decoded['snapshotId'];
    if (decoded['accepted'] != true || id is! String || id.isEmpty) {
      throw const CloudSyncException(
          'The cloud backup did not confirm the save.');
    }
    return id;
  }

  Future<void> deleteSnapshot(String token) async {
    final body = await _request('DELETE', token);
    if (_decode(body)['deleted'] != true) {
      throw const CloudSyncException(
          'The cloud backup deletion was not confirmed.');
    }
  }

  Future<String> _request(String method, String token,
      {Map<String, dynamic>? payload}) async {
    try {
      final request =
          await _client.openUrl(method, _endpoint).timeout(_timeout);
      request.headers.set('X-AgriMind-Backup-Key', token);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (payload != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(payload)));
      }
      final response = await request.close().timeout(_timeout);
      final bytes = <int>[];
      await for (final chunk in response.timeout(_timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > _maxResponseBytes) {
          throw const CloudSyncException(
              'The cloud backup response was too large.');
        }
      }
      final responseText = utf8.decode(bytes, allowMalformed: false);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final code = _tryReadErrorCode(responseText);
        if (response.statusCode == 401) {
          throw const CloudSyncException(
              'The private backup key was not accepted. Your phone copy is unchanged.');
        }
        if (response.statusCode == 503) {
          throw const CloudSyncException(
              'The secure cloud service is temporarily unavailable. Your phone copy is unchanged.');
        }
        if (response.statusCode == 413) {
          throw const CloudSyncException(
              'This backup is too large to save. Your phone copy is unchanged.');
        }
        throw CloudSyncException(
            'Cloud backup request failed (${response.statusCode}${code == null ? '' : ': $code'}).');
      }
      return responseText;
    } on CloudSyncException {
      rethrow;
    } on TimeoutException {
      throw const CloudSyncException(
          'Cloud backup timed out. Your phone copy is unchanged.');
    } on SocketException {
      throw const CloudSyncException(
          'No internet connection for cloud backup. Your phone copy is unchanged.');
    } on HandshakeException {
      throw const CloudSyncException(
          'A secure connection to the cloud backup could not be verified.');
    } on FormatException {
      throw const CloudSyncException(
          'The cloud backup response could not be read.');
    } catch (_) {
      throw const CloudSyncException(
          'Cloud backup is unavailable. Your phone copy is unchanged.');
    }
  }

  Map<String, dynamic> _decode(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const CloudSyncException(
          'The cloud backup response was not valid.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  String? _tryReadErrorCode(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } catch (_) {
      // The status code remains sufficient for the user-facing message.
    }
    return null;
  }

  void close() => _client.close(force: true);
}
