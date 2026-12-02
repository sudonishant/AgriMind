enum PiSoilFreshness { fresh, stale, unavailable }

class PiSoilMoistureReading {
  const PiSoilMoistureReading({
    required this.freshness,
    this.rawAdc,
    this.estimatedPercent,
    this.category,
    this.updatedAt,
    this.ageSeconds,
    this.wetAdc = 1050,
    this.dryAdc = 4095,
    this.reason,
  });

  static const unavailable = PiSoilMoistureReading(
    freshness: PiSoilFreshness.unavailable,
  );

  final PiSoilFreshness freshness;
  final int? rawAdc;
  final int? estimatedPercent;
  final String? category;
  final DateTime? updatedAt;
  final int? ageSeconds;
  final int wetAdc;
  final int dryAdc;
  final String? reason;

  factory PiSoilMoistureReading.fromJson(dynamic value) {
    if (value is! Map<String, dynamic>) return unavailable;
    final state = switch (value['state']) {
      'fresh' => PiSoilFreshness.fresh,
      'stale' => PiSoilFreshness.stale,
      _ => PiSoilFreshness.unavailable,
    };
    if (state == PiSoilFreshness.unavailable) {
      return PiSoilMoistureReading(
        freshness: state,
        reason: value['reason'] is String ? value['reason'] as String : null,
      );
    }
    final calibration = value['calibration'];
    final wetAdc =
        calibration is Map<String, dynamic> ? calibration['wet_adc'] : null;
    final dryAdc =
        calibration is Map<String, dynamic> ? calibration['dry_adc'] : null;
    final rawAdc = value['raw_adc'];
    final percent = value['estimated_percent'];
    final age = value['age_seconds'];
    final category = value['category'];
    final updatedAtRaw = value['updated_at'];
    final updatedAt =
        updatedAtRaw is String ? DateTime.tryParse(updatedAtRaw) : null;
    if (rawAdc is! int ||
        rawAdc < 0 ||
        rawAdc > 4095 ||
        percent is! int ||
        percent < 0 ||
        percent > 100 ||
        age is! int ||
        age < 0 ||
        wetAdc is! int ||
        dryAdc is! int ||
        wetAdc < 0 ||
        dryAdc > 4095 ||
        wetAdc >= dryAdc ||
        category is! String ||
        !const {'dry', 'moist', 'wet'}.contains(category) ||
        updatedAt == null) {
      return unavailable;
    }
    return PiSoilMoistureReading(
      freshness: state,
      rawAdc: rawAdc,
      estimatedPercent: percent,
      category: category,
      updatedAt: updatedAt,
      ageSeconds: age,
      wetAdc: wetAdc,
      dryAdc: dryAdc,
      reason: value['reason'] is String ? value['reason'] as String : null,
    );
  }
}

class PiSnapshot {
  const PiSnapshot({
    required this.deviceId,
    required this.updatedAt,
    required this.pumpState,
    required this.pumpStateKnown,
    required this.pumpOutputVerified,
    required this.safetyLatched,
    required this.interlocksOk,
    required this.faults,
    required this.cameraConnected,
    required this.detectionAvailable,
    required this.detections,
    required this.soilMoisture15cm,
    required this.soilMoisture30cm,
    this.soilMoistureEstimate = PiSoilMoistureReading.unavailable,
  });

  final String deviceId;
  final DateTime? updatedAt;
  final String pumpState;
  final bool pumpStateKnown;
  final bool pumpOutputVerified;
  final bool safetyLatched;
  final bool interlocksOk;
  final List<String> faults;
  final bool cameraConnected;
  final bool detectionAvailable;
  final List<String> detections;
  final double? soilMoisture15cm;
  final double? soilMoisture30cm;
  final PiSoilMoistureReading soilMoistureEstimate;

  bool get hasFreshTimestamp {
    final time = updatedAt;
    if (time == null) return false;
    final age = DateTime.now().toUtc().difference(time.toUtc());
    return age >= const Duration(seconds: -10) &&
        age <= const Duration(seconds: 30);
  }

  bool get canStartPump =>
      hasFreshTimestamp &&
      pumpOutputVerified &&
      pumpStateKnown &&
      pumpState == 'off' &&
      !safetyLatched &&
      interlocksOk &&
      faults.isEmpty;

  // STOP is deliberately fail-safe and remains requestable with fresh Pi status
  // even if telemetry says the pump state is unknown or a safety latch is set.
  bool get canStopPump => hasFreshTimestamp;

  factory PiSnapshot.fromJson(Map<String, dynamic> json) {
    if (json['service'] != 'agrimind-pi' || json['contract_version'] != 1) {
      throw const FormatException(
        'This server is not using the AgriMind Pi API v1 contract.',
      );
    }

    final deviceId = json['device_id'];
    final hardware = _map(json['hardware']);
    final safety = _map(json['safety']);
    final pump = _map(json['pump']);
    final camera = _map(json['camera']);
    final sensors = _map(json['sensors']);
    if (deviceId is! String || deviceId.trim().isEmpty) {
      throw const FormatException('The Pi status has no device_id.');
    }

    final timestampRaw = json['timestamp'];
    final timestamp =
        timestampRaw is String ? DateTime.tryParse(timestampRaw) : null;

    return PiSnapshot(
      deviceId: deviceId.trim(),
      updatedAt: timestamp,
      pumpState: _string(pump['state'], fallback: 'unknown').toLowerCase(),
      pumpStateKnown: pump['state_known'] == true,
      pumpOutputVerified: hardware['pump_output_verified'] == true,
      safetyLatched: safety['latched'] != false,
      interlocksOk: safety['interlocks_ok'] == true,
      faults: _stringList(safety['faults']),
      cameraConnected:
          camera['connected'] == true || hardware['camera_connected'] == true,
      detectionAvailable: camera['detection_available'] == true,
      detections: _stringList(camera['detections']),
      soilMoisture15cm: _number(
        sensors['soil_moisture_15cm_pct'] ?? sensors['soil_moisture_15cm'],
      ),
      soilMoisture30cm: _number(
        sensors['soil_moisture_30cm_pct'] ?? sensors['soil_moisture_30cm'],
      ),
      soilMoistureEstimate: PiSoilMoistureReading.fromJson(
        sensors['esp32_soil_moisture'],
      ),
    );
  }

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : const <String, dynamic>{};

  static String _string(dynamic value, {required String fallback}) =>
      value is String && value.trim().isNotEmpty ? value.trim() : fallback;

  static List<String> _stringList(dynamic value) {
    if (value is! List) return const <String>[];
    return value
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static double? _number(dynamic value) {
    if (value is num && value.isFinite) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}
