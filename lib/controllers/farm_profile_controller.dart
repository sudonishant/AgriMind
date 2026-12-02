import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../services/cloud_sync_service.dart';

class FarmField {
  const FarmField({
    required this.id,
    this.name = '',
    this.crop = '',
    this.areaAcres = '',
    this.location = '',
    this.latitude,
    this.longitude,
  });

  final String id;
  final String name;
  final String crop;
  final String areaAcres;
  final String location;
  final double? latitude;
  final double? longitude;

  bool get hasCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite;

  bool get isConfigured =>
      name.trim().isNotEmpty ||
      crop.trim().isNotEmpty ||
      location.trim().isNotEmpty ||
      hasCoordinates;

  FarmField copyWith({
    String? id,
    String? name,
    String? crop,
    String? areaAcres,
    String? location,
    double? latitude,
    double? longitude,
    bool clearCoordinates = false,
  }) =>
      FarmField(
        id: id ?? this.id,
        name: name ?? this.name,
        crop: crop ?? this.crop,
        areaAcres: areaAcres ?? this.areaAcres,
        location: location ?? this.location,
        latitude: clearCoordinates ? null : (latitude ?? this.latitude),
        longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      );

  factory FarmField.fromJson(Map<String, dynamic> json) => FarmField(
        id: _asString(json['id']).isEmpty
            ? 'field-${DateTime.now().microsecondsSinceEpoch}'
            : _asString(json['id']),
        name: _asString(json['name']),
        crop: _asString(json['crop']),
        areaAcres: _asString(json['areaAcres']),
        location: _asString(json['location']),
        latitude: _asDouble(json['latitude']),
        longitude: _asDouble(json['longitude']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name.trim(),
        'crop': crop.trim(),
        'areaAcres': areaAcres.trim(),
        'location': location.trim(),
        'latitude': latitude,
        'longitude': longitude,
      };
}

class FarmProfile {
  const FarmProfile({
    this.name = '',
    this.crop = '',
    this.areaAcres = '',
    this.location = '',
    this.fields = const <FarmField>[],
    this.activeFieldId = '',
    this.setupLanguage = 'en',
  });

  // The legacy scalar values are retained for migration from the v2.1 profile.
  final String name;
  final String crop;
  final String areaAcres;
  final String location;
  final List<FarmField> fields;
  final String activeFieldId;
  final String setupLanguage;

  List<FarmField> get allFields {
    if (fields.isNotEmpty) return fields;
    final legacy = FarmField(
      id: 'field-default',
      name: name,
      crop: crop,
      areaAcres: areaAcres,
      location: location,
    );
    return legacy.isConfigured ? <FarmField>[legacy] : const <FarmField>[];
  }

  FarmField get activeField {
    final current = allFields;
    for (final field in current) {
      if (field.id == activeFieldId) return field;
    }
    if (current.isNotEmpty) return current.first;
    return const FarmField(id: 'field-default');
  }

  bool get isConfigured => allFields.isNotEmpty;

  factory FarmProfile.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final fields = rawFields is List
        ? rawFields
            .whereType<Map>()
            .map((item) => FarmField.fromJson(Map<String, dynamic>.from(item)))
            .toList(growable: false)
        : const <FarmField>[];
    final language = _asString(json['setupLanguage']);
    if (fields.isNotEmpty) {
      final selected = _asString(json['activeFieldId']);
      return _fromFields(
        fields,
        selected.isEmpty ? fields.first.id : selected,
        setupLanguage: language == 'hi' ? 'hi' : 'en',
      );
    }

    // Migrate the v2.1 single-field record to the new multi-field format.
    final oldField = FarmField(
      id: 'field-default',
      name: _asString(json['name']),
      crop: _asString(json['crop']),
      areaAcres: _asString(json['areaAcres']),
      location: _asString(json['location']),
    );
    return _fromFields(
      oldField.isConfigured ? <FarmField>[oldField] : const <FarmField>[],
      oldField.id,
      setupLanguage: language == 'hi' ? 'hi' : 'en',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'fields': allFields.map((field) => field.toJson()).toList(),
        'activeFieldId': activeField.id,
        'setupLanguage': setupLanguage,
      };

  static FarmProfile fromFields(
    List<FarmField> fields,
    String activeFieldId, {
    String setupLanguage = 'en',
  }) =>
      _fromFields(fields, activeFieldId, setupLanguage: setupLanguage);

  static FarmProfile _fromFields(
    List<FarmField> fields,
    String activeFieldId, {
    required String setupLanguage,
  }) {
    final selected = fields.where((field) => field.id == activeFieldId);
    final current = selected.isEmpty
        ? (fields.isEmpty ? const FarmField(id: 'field-default') : fields.first)
        : selected.first;
    return FarmProfile(
      name: current.name,
      crop: current.crop,
      areaAcres: current.areaAcres,
      location: current.location,
      fields: List<FarmField>.unmodifiable(fields),
      activeFieldId: current.id,
      setupLanguage: setupLanguage == 'hi' ? 'hi' : 'en',
    );
  }
}

class SoilTestRecord {
  const SoilTestRecord({
    required this.id,
    required this.fieldId,
    required this.createdAt,
    this.depthCm = '',
    this.moisturePercent = '',
    this.ph = '',
    this.ec = '',
    this.nitrogen = '',
    this.phosphorus = '',
    this.potassium = '',
    this.notes = '',
  });

  final String id;
  final String fieldId;
  final DateTime createdAt;
  final String depthCm;
  final String moisturePercent;
  final String ph;
  final String ec;
  final String nitrogen;
  final String phosphorus;
  final String potassium;
  final String notes;

  factory SoilTestRecord.fromJson(Map<String, dynamic> json) => SoilTestRecord(
        id: _asString(json['id']),
        fieldId: _asString(json['fieldId']),
        createdAt: DateTime.tryParse(_asString(json['createdAt']))?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
        depthCm: _asString(json['depthCm']),
        moisturePercent: _asString(json['moisturePercent']),
        ph: _asString(json['ph']),
        ec: _asString(json['ec']),
        nitrogen: _asString(json['nitrogen']),
        phosphorus: _asString(json['phosphorus']),
        potassium: _asString(json['potassium']),
        notes: _asString(json['notes']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'fieldId': fieldId,
        'createdAt': createdAt.toIso8601String(),
        'depthCm': depthCm,
        'moisturePercent': moisturePercent,
        'ph': ph,
        'ec': ec,
        'nitrogen': nitrogen,
        'phosphorus': phosphorus,
        'potassium': potassium,
        'notes': notes,
      };
}

class LocalChatMessage {
  const LocalChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.createdAt,
    this.imageBase64,
  });

  final String id;
  final String text;
  final bool isUser;
  final DateTime createdAt;
  final String? imageBase64;

  factory LocalChatMessage.fromJson(Map<String, dynamic> json) =>
      LocalChatMessage(
        id: _asString(json['id']),
        text: _asString(json['text']),
        isUser: json['isUser'] == true,
        createdAt: DateTime.tryParse(_asString(json['createdAt']))?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
        imageBase64: json['imageBase64'] is String ? json['imageBase64'] as String : null,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'text': text,
        'isUser': isUser,
        'createdAt': createdAt.toIso8601String(),
        if (imageBase64 != null) 'imageBase64': imageBase64,
      };
}

class AiConnectionConfig {
  const AiConnectionConfig({
    this.provider = 'openrouter',
    this.baseUrl = '',
    this.model = 'openrouter/free',
  });

  final String provider;
  final String baseUrl;
  final String model;
}

class FarmProfileController extends ChangeNotifier {
  FarmProfileController({
    FlutterSecureStorage? storage,
    CloudSyncService? cloudSyncService,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _cloudSyncService = cloudSyncService ?? CloudSyncService();

  static const _profileKey = 'agrimind.v2.farm_profile';
  static const _soilRecordsKey = 'agrimind.v2.soil_test_records';
  static const _chatHistoryKey = 'agrimind.v2.ai_chat_history';
  static const _dataEnvelopeKey = 'agrimind.v2.user_data_envelope';
  static const _geminiKey = 'agrimind.v2.gemini_api_key';
  static const _openRouterKey = 'agrimind.v2.openrouter_api_key';
  static const _aiProviderKey = 'agrimind.v2.ai_provider';
  static const _freeLlmBaseUrlKey = 'agrimind.v2.freellmapi.base_url';
  static const _freeLlmUnifiedKey = 'agrimind.v2.freellmapi.unified_key';
  static const _aiModelKey = 'agrimind.v2.ai_model';
  static const _cloudSyncTokenKey = 'agrimind.v2.cloud_sync_token';
  static const _cloudSyncEnabledKey = 'agrimind.v2.cloud_sync_enabled';
  static const _cloudSyncDirtyKey = 'agrimind.v2.cloud_sync_dirty';
  static const _cloudSyncLastAtKey = 'agrimind.v2.cloud_sync_last_at';
  final FlutterSecureStorage _storage;
  final CloudSyncService _cloudSyncService;
  Future<void> _localQueue = Future<void>.value();
  Future<void> _syncQueue = Future<void>.value();
  int _clientVersion = 0;

  FarmProfile profile = const FarmProfile();
  List<SoilTestRecord> soilTests = const <SoilTestRecord>[];
  List<LocalChatMessage> chatMessages = const <LocalChatMessage>[];
  bool loaded = false;
  String? error;
  bool cloudSyncEnabled = false;
  bool cloudSyncBusy = false;
  bool _cloudSyncDirty = false;
  DateTime? cloudSyncLastAt;
  String cloudSyncStatus = 'Cloud backup is off.';
  String? cloudSyncError;

  Future<T> _serialLocal<T>(Future<T> Function() operation) {
    final result = _localQueue.then((_) => operation());
    _localQueue = result.then<void>((_) {}, onError: (_, __) {});
    return result;
  }

  Future<void> load() async {
    try {
      final envelopeRaw = await _storage.read(key: _dataEnvelopeKey);
      Map<String, dynamic>? envelope;
      if (envelopeRaw != null && envelopeRaw.isNotEmpty) {
        final decoded = jsonDecode(envelopeRaw);
        if (decoded is Map) envelope = Map<String, dynamic>.from(decoded);
      }
      if (envelope != null && envelope['schema'] == 1) {
        _loadEnvelope(envelope);
      } else {
        await _migrateLegacyData();
      }
      cloudSyncEnabled =
          await _storage.read(key: _cloudSyncEnabledKey) == 'true';
      _cloudSyncDirty = envelope != null && envelope['schema'] == 1
          ? envelope['dirty'] == true
          : await _storage.read(key: _cloudSyncDirtyKey) == 'true';
      cloudSyncLastAt = DateTime.tryParse(
          await _storage.read(key: _cloudSyncLastAtKey) ?? '');
      cloudSyncStatus =
          cloudSyncEnabled ? 'Cloud backup is on.' : 'Cloud backup is off.';
    } catch (_) {
      error = 'Farm data could not be loaded from this phone.';
    }
    loaded = true;
    notifyListeners();
    if (cloudSyncEnabled) unawaited(_resumeCloudSync());
  }

  void _loadEnvelope(Map<String, dynamic> envelope) {
    final rawProfile = envelope['profile'];
    profile = rawProfile is Map
        ? FarmProfile.fromJson(Map<String, dynamic>.from(rawProfile))
        : const FarmProfile();
    soilTests =
        _decodeCloudList(envelope['soilTests'], SoilTestRecord.fromJson);
    chatMessages =
        _decodeCloudList(envelope['chatMessages'], LocalChatMessage.fromJson);
    final version = envelope['clientVersion'];
    _clientVersion = version is int && version >= 0 ? version : 0;
  }

  Future<void> _migrateLegacyData() async {
    final raw = await _storage.read(key: _profileKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        profile = FarmProfile.fromJson(Map<String, dynamic>.from(decoded));
      }
    }
    soilTests = await _readList(_soilRecordsKey, SoilTestRecord.fromJson);
    chatMessages = await _readList(_chatHistoryKey, LocalChatMessage.fromJson);
    final legacyDirty = await _storage.read(key: _cloudSyncDirtyKey) == 'true';
    await _writeEnvelope(
        profile, soilTests, chatMessages, _clientVersion, legacyDirty);
  }

  Future<List<T>> _readList<T>(
      String key, T Function(Map<String, dynamic>) parse) async {
    final raw = await _storage.read(key: key);
    if (raw == null || raw.isEmpty) return <T>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <T>[];
    return decoded
        .whereType<Map>()
        .map((item) => parse(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<void> _writeEnvelope(
      FarmProfile nextProfile,
      List<SoilTestRecord> nextSoil,
      List<LocalChatMessage> nextChat,
      int version,
      bool dirty) async {
    final envelope = <String, dynamic>{
      'schema': 1,
      'profile': nextProfile.toJson(),
      'soilTests': nextSoil.map((item) => item.toJson()).toList(),
      'chatMessages': nextChat.map((item) => item.toJson()).toList(),
      'clientVersion': version < 0 ? 0 : version,
      'dirty': dirty,
    };
    await _storage.write(key: _dataEnvelopeKey, value: jsonEncode(envelope));
  }

  Future<void> _commitLocal(FarmProfile nextProfile,
      List<SoilTestRecord> nextSoil, List<LocalChatMessage> nextChat) async {
    final version = _clientVersion + 1;
    await _writeEnvelope(nextProfile, nextSoil, nextChat, version, true);
    profile = nextProfile;
    soilTests = List<SoilTestRecord>.unmodifiable(nextSoil);
    chatMessages = List<LocalChatMessage>.unmodifiable(nextChat);
    _clientVersion = version;
    _cloudSyncDirty = true;
    error = null;
    notifyListeners();
    if (cloudSyncEnabled) _enqueueCloudPush();
  }

  Future<void> save(FarmProfile value) async {
    final old = profile.activeField;
    await saveField(old.copyWith(
        name: value.name,
        crop: value.crop,
        areaAcres: value.areaAcres,
        location: value.location));
  }

  Future<void> saveField(FarmField field, {bool select = true}) async {
    final acres = field.areaAcres.trim();
    if (acres.isNotEmpty) {
      final parsed = double.tryParse(acres);
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        throw const FormatException('Enter a valid farm area in acres.');
      }
    }
    if (field.latitude != null &&
        (field.latitude! < -90 || field.latitude! > 90)) {
      throw const FormatException('Field latitude must be between -90 and 90.');
    }
    if (field.longitude != null &&
        (field.longitude! < -180 || field.longitude! > 180)) {
      throw const FormatException(
          'Field longitude must be between -180 and 180.');
    }
    final clean = field.copyWith(
        id: field.id.trim().isEmpty ? _newId('field') : field.id.trim(),
        name: field.name.trim(),
        crop: field.crop.trim(),
        areaAcres: acres,
        location: field.location.trim());
    await _serialLocal(() async {
      final fields = [...profile.allFields];
      final index = fields.indexWhere((item) => item.id == clean.id);
      if (index < 0) {
        fields.add(clean);
      } else {
        fields[index] = clean;
      }
      final next = FarmProfile.fromFields(
          fields, select ? clean.id : profile.activeField.id,
          setupLanguage: profile.setupLanguage);
      await _commitLocal(next, soilTests, chatMessages);
    });
  }

  Future<void> addField(FarmField field) => saveField(field);

  Future<void> selectField(String id) async {
    if (!profile.allFields.any((field) => field.id == id)) return;
    await _serialLocal(() => _commitLocal(
        FarmProfile.fromFields(profile.allFields, id,
            setupLanguage: profile.setupLanguage),
        soilTests,
        chatMessages));
  }

  Future<void> removeField(String id) async {
    await _serialLocal(() async {
      final fields =
          profile.allFields.where((field) => field.id != id).toList();
      final activeId = fields.any((field) => field.id == profile.activeFieldId)
          ? profile.activeFieldId
          : (fields.isEmpty ? '' : fields.first.id);
      final next = FarmProfile.fromFields(fields, activeId,
          setupLanguage: profile.setupLanguage);
      final nextSoil =
          soilTests.where((record) => record.fieldId != id).toList();
      await _commitLocal(next, nextSoil, chatMessages);
    });
  }

  Future<void> setSetupLanguage(String language) async {
    await _serialLocal(() => _commitLocal(
        FarmProfile.fromFields(profile.allFields, profile.activeFieldId,
            setupLanguage: language),
        soilTests,
        chatMessages));
  }

  Future<void> addSoilTest(SoilTestRecord record) async {
    for (final item in <String, String>{
      'depth': record.depthCm,
      'moisture': record.moisturePercent,
      'pH': record.ph,
      'EC': record.ec,
      'nitrogen': record.nitrogen,
      'phosphorus': record.phosphorus,
      'potassium': record.potassium
    }.entries) {
      final raw = item.value.trim();
      if (raw.isNotEmpty &&
          (double.tryParse(raw) == null || !double.parse(raw).isFinite)) {
        throw FormatException('Enter a valid ${item.key} value.');
      }
    }
    if (record.fieldId.trim().isEmpty) {
      throw const FormatException('Choose a field for this soil record.');
    }
    await _serialLocal(() => _commitLocal(
        profile, <SoilTestRecord>[record, ...soilTests], chatMessages));
  }

  Future<void> deleteSoilTest(String id) async =>
      _serialLocal(() => _commitLocal(profile,
          soilTests.where((record) => record.id != id).toList(), chatMessages));

  Future<void> addChatMessage(LocalChatMessage message) async =>
      _serialLocal(() => _commitLocal(
          profile, soilTests, <LocalChatMessage>[...chatMessages, message]));

  Future<void> clearChatHistory() async => _serialLocal(
      () => _commitLocal(profile, soilTests, const <LocalChatMessage>[]));

  bool get hasUserData =>
      profile.isConfigured || soilTests.isNotEmpty || chatMessages.isNotEmpty;

  String exportUserDataJson() =>
      const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
        'schema': 1,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'profile': profile.toJson(),
        'soilTests': soilTests.map((item) => item.toJson()).toList(),
        'chatMessages': chatMessages.map((item) => item.toJson()).toList()
      });

  Future<void> enableCloudSync() async {
    if (cloudSyncBusy) return;
    cloudSyncError = null;
    cloudSyncStatus = 'Preparing secure cloud backup…';
    notifyListeners();
    try {
      await _ensureCloudToken();
      cloudSyncEnabled = true;
      await _storage.write(key: _cloudSyncEnabledKey, value: 'true');
      if (_cloudSyncDirty || hasUserData) {
        _cloudSyncDirty = true;
        await _storage.write(key: _cloudSyncDirtyKey, value: 'true');
        await _pushCurrentSnapshot();
      } else {
        await _pullCloudSnapshot();
      }
    } catch (error) {
      cloudSyncError = _friendlyCloudError(error);
      cloudSyncStatus = 'Your phone copy is safe; cloud backup is waiting.';
      notifyListeners();
    }
  }

  Future<void> syncCloudNow() async {
    if (!cloudSyncEnabled || cloudSyncBusy) return;
    if (_cloudSyncDirty) {
      await _pushCurrentSnapshot();
    } else if (!hasUserData) {
      await _pullCloudSnapshot();
    } else {
      cloudSyncStatus = 'No new changes to sync.';
      cloudSyncError = null;
      notifyListeners();
    }
  }

  Future<void> disableCloudSync() async {
    cloudSyncEnabled = false;
    await _storage.write(key: _cloudSyncEnabledKey, value: 'false');
    cloudSyncStatus = 'Cloud backup is off. The existing cloud copy is kept.';
    cloudSyncError = null;
    notifyListeners();
  }

  Future<void> deleteCloudCopy() async {
    if (cloudSyncBusy) return;
    cloudSyncBusy = true;
    cloudSyncError = null;
    cloudSyncStatus = 'Deleting cloud copy…';
    notifyListeners();
    try {
      final token = await _storage.read(key: _cloudSyncTokenKey);
      if (token == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(token)) {
        throw const CloudSyncException(
            'The private backup key is missing or invalid; cloud copy cannot be verified or deleted.');
      }
      await _cloudSyncService.deleteSnapshot(token);
      cloudSyncEnabled = false;
      _cloudSyncDirty = hasUserData;
      cloudSyncLastAt = null;
      await _storage.write(key: _cloudSyncEnabledKey, value: 'false');
      await _storage.delete(key: _cloudSyncTokenKey);
      await _storage.delete(key: _cloudSyncLastAtKey);
      await _storage.write(
          key: _cloudSyncDirtyKey, value: _cloudSyncDirty ? 'true' : 'false');
      cloudSyncStatus = 'Cloud copy deleted. Your phone data is kept.';
    } catch (error) {
      cloudSyncError = _friendlyCloudError(error);
      cloudSyncStatus = 'Cloud copy was not confirmed as deleted.';
    } finally {
      cloudSyncBusy = false;
      notifyListeners();
    }
  }

  Future<void> _resumeCloudSync() async {
    if (!cloudSyncEnabled || cloudSyncBusy) return;
    try {
      await _ensureCloudToken();
      if (_cloudSyncDirty) {
        await _pushCurrentSnapshot();
      } else if (!hasUserData) {
        await _pullCloudSnapshot();
      } else {
        cloudSyncStatus = cloudSyncLastAt == null
            ? 'Cloud backup is on.'
            : 'Synced to AgriMind cloud.';
        notifyListeners();
      }
    } catch (error) {
      cloudSyncError = _friendlyCloudError(error);
      cloudSyncStatus = 'Your phone copy is safe; cloud backup is waiting.';
      notifyListeners();
    }
  }

  void _enqueueCloudPush() {
    if (!cloudSyncEnabled) return;
    _syncQueue = _syncQueue.then((_) => _pushCurrentSnapshot());
    unawaited(_syncQueue);
  }

  Future<void> _pushCurrentSnapshot() async {
    if (!cloudSyncEnabled || cloudSyncBusy) return;
    await _localQueue;
    if (!cloudSyncEnabled || cloudSyncBusy) return;
    cloudSyncBusy = true;
    cloudSyncError = null;
    cloudSyncStatus = 'Syncing to AgriMind cloud…';
    notifyListeners();
    final version = _clientVersion;
    var retryNewerEdit = false;
    final recentChat = chatMessages.length <= 40
        ? chatMessages
        : chatMessages.sublist(chatMessages.length - 40);
    final snapshot = <String, dynamic>{
      'profile': profile.toJson(),
      'soilTests': soilTests.map((item) => item.toJson()).toList(),
      'chatMessages': recentChat.map((item) => item.toJson()).toList()
    };
    try {
      final token = await _ensureCloudToken();
      await _cloudSyncService.uploadSnapshot(token, snapshot,
          clientVersion: version);
      if (cloudSyncEnabled) {
        await _serialLocal(() async {
          if (!cloudSyncEnabled || _clientVersion != version) {
            retryNewerEdit = cloudSyncEnabled;
            return;
          }
          final syncedAt = DateTime.now();
          await _writeEnvelope(
              profile, soilTests, chatMessages, _clientVersion, false);
          _cloudSyncDirty = false;
          cloudSyncLastAt = syncedAt;
          await _storage.write(
              key: _cloudSyncLastAtKey,
              value: syncedAt.toUtc().toIso8601String());
          cloudSyncStatus = 'Synced to AgriMind cloud.';
        });
        if (cloudSyncEnabled && retryNewerEdit) {
          cloudSyncStatus = 'A newer phone edit is waiting to sync.';
        }
      }
    } catch (error) {
      cloudSyncError = _friendlyCloudError(error);
      cloudSyncStatus = 'Sync pending. Your phone copy is unchanged.';
    } finally {
      cloudSyncBusy = false;
      notifyListeners();
      if (retryNewerEdit && cloudSyncEnabled) _enqueueCloudPush();
    }
  }

  Future<void> _pullCloudSnapshot() async {
    if (!cloudSyncEnabled || cloudSyncBusy) return;
    cloudSyncBusy = true;
    cloudSyncError = null;
    cloudSyncStatus = 'Checking AgriMind cloud…';
    notifyListeners();
    final beforeVersion = _clientVersion;
    try {
      final token = await _ensureCloudToken();
      final result = await _cloudSyncService.fetchSnapshot(token);
      if (result.snapshot != null && cloudSyncEnabled) {
        var applied = false;
        await _serialLocal(() async {
          if (!cloudSyncEnabled || _clientVersion != beforeVersion) return;
          final remoteVersion = result.clientVersion;
          if (remoteVersion != null && remoteVersion < beforeVersion) return;
          await _applyCloudSnapshot(
              result.snapshot!, remoteVersion ?? beforeVersion);
          applied = true;
        });
        if (applied) {
          cloudSyncLastAt = DateTime.now();
          await _storage.write(
              key: _cloudSyncLastAtKey,
              value: cloudSyncLastAt!.toUtc().toIso8601String());
          cloudSyncStatus = 'Cloud backup restored to this phone.';
        } else {
          cloudSyncStatus =
              'A newer phone edit was kept; cloud restore skipped.';
        }
      } else if (result.snapshot != null) {
        cloudSyncStatus = 'A newer phone edit was kept; cloud restore skipped.';
      } else {
        cloudSyncStatus = 'Cloud backup is on. No saved copy yet.';
      }
    } catch (error) {
      cloudSyncError = _friendlyCloudError(error);
      cloudSyncStatus = 'Your phone copy is safe; cloud backup is waiting.';
    } finally {
      cloudSyncBusy = false;
      notifyListeners();
    }
  }

  Future<void> _applyCloudSnapshot(
      Map<String, dynamic> snapshot, int version) async {
    final rawProfile = snapshot['profile'];
    final nextProfile = rawProfile is Map
        ? FarmProfile.fromJson(Map<String, dynamic>.from(rawProfile))
        : const FarmProfile();
    final nextSoil =
        _decodeCloudList(snapshot['soilTests'], SoilTestRecord.fromJson);
    final nextChat =
        _decodeCloudList(snapshot['chatMessages'], LocalChatMessage.fromJson);
    await _writeEnvelope(
        nextProfile, nextSoil, nextChat, version < 0 ? 0 : version, false);
    profile = nextProfile;
    soilTests = List<SoilTestRecord>.unmodifiable(nextSoil);
    chatMessages = List<LocalChatMessage>.unmodifiable(nextChat);
    _clientVersion = version < 0 ? 0 : version;
    _cloudSyncDirty = false;
  }

  List<T> _decodeCloudList<T>(
          dynamic raw, T Function(Map<String, dynamic>) parse) =>
      raw is! List
          ? <T>[]
          : raw
              .whereType<Map>()
              .map((item) => parse(Map<String, dynamic>.from(item)))
              .toList(growable: false);

  Future<String> _ensureCloudToken() async {
    var token = await _storage.read(key: _cloudSyncTokenKey);
    if (token != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(token)) {
      return token;
    }
    final enabled = await _storage.read(key: _cloudSyncEnabledKey) == 'true';
    final lastAt = await _storage.read(key: _cloudSyncLastAtKey);
    if (enabled || (lastAt != null && lastAt.isNotEmpty)) {
      throw const CloudSyncException(
          'The private backup key is missing or invalid; cloud backup cannot be verified.');
    }
    token = List<int>.generate(32, (_) => Random.secure().nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    await _storage.write(key: _cloudSyncTokenKey, value: token);
    return token;
  }

  String _friendlyCloudError(Object error) => error
      .toString()
      .replaceFirst('CloudSyncException: ', '')
      .replaceFirst('Exception: ', '');

  @override
  void dispose() {
    _cloudSyncService.close();
    super.dispose();
  }

  Future<String?> readGeminiApiKey() => _storage.read(key: _geminiKey);
  Future<String?> readOpenRouterApiKey() => _storage.read(key: _openRouterKey);
  Future<void> saveOpenRouterApiKey(String value) async {
    final key = value.trim();
    if (key.isEmpty) {
      await _storage.delete(key: _openRouterKey);
    } else {
      await _storage.write(key: _openRouterKey, value: key);
    }
  }

  Future<void> saveGeminiApiKey(String value) async {
    final key = value.trim();
    if (key.isEmpty) {
      await _storage.delete(key: _geminiKey);
    } else {
      await _storage.write(key: _geminiKey, value: key);
    }
  }

  Future<AiConnectionConfig> loadAiConnectionConfig() async =>
      AiConnectionConfig(
          provider: await _storage.read(key: _aiProviderKey) ?? 'openrouter',
          baseUrl: await _storage.read(key: _freeLlmBaseUrlKey) ?? '',
          model: await _storage.read(key: _aiModelKey) ?? 'openrouter/free');
  Future<String?> readFreeLlmUnifiedKey() =>
      _storage.read(key: _freeLlmUnifiedKey);
  Future<void> saveAiConnectionConfig(
      {required String provider,
      required String baseUrl,
      required String model,
      required String unifiedKey}) async {
    if (provider != 'freellmapi' &&
        provider != 'gemini' &&
        provider != 'openrouter') {
      throw const FormatException('Choose a supported AI connection.');
    }
    await _storage.write(key: _aiProviderKey, value: provider);
    await _storage.write(
        key: _aiModelKey,
        value: model.trim().isEmpty
            ? (provider == 'openrouter' ? 'openrouter/free' : 'auto')
            : model.trim());
    if (baseUrl.trim().isEmpty) {
      await _storage.delete(key: _freeLlmBaseUrlKey);
    } else {
      await _storage.write(key: _freeLlmBaseUrlKey, value: baseUrl.trim());
    }
    if (unifiedKey.trim().isEmpty) {
      await _storage.delete(key: _freeLlmUnifiedKey);
    } else {
      await _storage.write(key: _freeLlmUnifiedKey, value: unifiedKey.trim());
    }
  }

  static String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';
}

String _asString(dynamic value) => value is String ? value : '';

double? _asDouble(dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
