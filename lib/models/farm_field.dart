class FarmField {
  final String id;
  String name;
  double areaAcres;
  String cropName;
  String cropStage;
  String soilType;
  double soilMoisture15cm;
  double soilMoisture30cm;
  double soilPh;
  String waterSource;
  double waterLevelMeters;
  bool isPumpRunning;
  DateTime? moisture15cmUpdatedAt;
  DateTime? moisture30cmUpdatedAt;
  String moistureDataSource;

  FarmField({
    required this.id,
    required this.name,
    required this.areaAcres,
    required this.cropName,
    required this.cropStage,
    required this.soilType,
    required this.soilMoisture15cm,
    required this.soilMoisture30cm,
    required this.soilPh,
    this.waterSource = "Borewell (बोरवेल)",
    this.waterLevelMeters = 38.0,
    this.isPumpRunning = false,
    this.moisture15cmUpdatedAt,
    this.moisture30cmUpdatedAt,
    this.moistureDataSource = 'sample/demo',
  });

  bool get hasValidMoistureReadings =>
      soilMoisture15cm.isFinite &&
      soilMoisture15cm >= 0 &&
      soilMoisture15cm <= 100 &&
      soilMoisture30cm.isFinite &&
      soilMoisture30cm >= 0 &&
      soilMoisture30cm <= 100;

  bool hasFreshMoistureReadings(DateTime now, Duration maxAge) {
    if (!hasValidMoistureReadings) return false;
    final first = moisture15cmUpdatedAt;
    final second = moisture30cmUpdatedAt;
    return first != null &&
        second != null &&
        !first.isAfter(now) &&
        !second.isAfter(now) &&
        now.difference(first) <= maxAge &&
        now.difference(second) <= maxAge;
  }

  Map<String, dynamic> toProfileMap() => {
    'id': id,
    'name': name,
    'area_acres': areaAcres,
    'crop_name': cropName,
    'crop_stage': cropStage,
    'soil_type': soilType,
    'soil_ph': soilPh,
    'water_source': waterSource,
    'water_level_meters': waterLevelMeters,
  };

  static FarmField? fromProfileMap(Map<String, dynamic> value) {
    final id = value['id'];
    final name = value['name'];
    final area = value['area_acres'];
    final ph = value['soil_ph'];
    final waterLevel = value['water_level_meters'];
    if (id is! String ||
        id.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        area is! num ||
        !area.toDouble().isFinite ||
        area <= 0 ||
        area > 100000 ||
        ph is! num ||
        !ph.toDouble().isFinite ||
        ph < 0 ||
        ph > 14 ||
        waterLevel is! num ||
        !waterLevel.toDouble().isFinite ||
        waterLevel < 0) {
      return null;
    }
    return FarmField(
      id: id,
      name: name,
      areaAcres: area.toDouble(),
      cropName: value['crop_name'] is String
          ? value['crop_name'] as String
          : 'Unknown crop',
      cropStage: value['crop_stage'] is String
          ? value['crop_stage'] as String
          : 'Unknown stage',
      soilType: value['soil_type'] is String
          ? value['soil_type'] as String
          : 'Unknown soil',
      soilMoisture15cm: 0,
      soilMoisture30cm: 0,
      soilPh: ph.toDouble(),
      waterSource: value['water_source'] is String
          ? value['water_source'] as String
          : 'Unknown source',
      waterLevelMeters: waterLevel.toDouble(),
    );
  }

  void applyProfileMap(Map<String, dynamic> value) {
    final area = value['area_acres'];
    final ph = value['soil_ph'];
    final waterLevel = value['water_level_meters'];
    if (value['id'] != id ||
        area is! num ||
        !area.toDouble().isFinite ||
        area <= 0 ||
        ph is! num ||
        !ph.toDouble().isFinite ||
        ph < 0 ||
        ph > 14 ||
        waterLevel is! num ||
        !waterLevel.toDouble().isFinite) {
      return;
    }
    name = (value['name'] as String?)?.trim().isNotEmpty == true
        ? value['name'] as String
        : name;
    areaAcres = area.toDouble();
    cropName = (value['crop_name'] as String?) ?? cropName;
    cropStage = (value['crop_stage'] as String?) ?? cropStage;
    soilType = (value['soil_type'] as String?) ?? soilType;
    soilPh = ph.toDouble();
    waterSource = (value['water_source'] as String?) ?? waterSource;
    waterLevelMeters = waterLevel.toDouble();
  }

  double get averageMoisture => (soilMoisture15cm + soilMoisture30cm) / 2.0;
  double get rootZoneDepletionDr => (45.0 - averageMoisture).clamp(0.0, 35.0);
}
