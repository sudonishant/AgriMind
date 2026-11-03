import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter/material.dart';

import 'farm_field.dart';
import '../services/audio_service.dart';
import '../services/ai_service.dart';
import '../services/weather_service.dart';

enum FaultType { none, dryRun, burstPipe, cloggedValve, phaseDrop }

enum DecisionStatus {
  irrigate,
  holdRain,
  skipOptimal,
  emergencyTrip,
  sensorUnavailable,
}

class DecisionRecord {
  final String timestamp;
  final String khetName;
  final String crop;
  final double moisture;
  final int rainProb;
  final DecisionStatus status;
  final int litres;
  final int minutes;
  final String why;
  final bool isHumanUnlikely;

  DecisionRecord({
    required this.timestamp,
    required this.khetName,
    required this.crop,
    required this.moisture,
    required this.rainProb,
    required this.status,
    required this.litres,
    required this.minutes,
    required this.why,
    this.isHumanUnlikely = false,
  });
}

class WildlifeEvent {
  final String animal;
  final String time;
  final int timeToRetreatSec;
  final String actionTaken;

  WildlifeEvent({
    required this.animal,
    required this.time,
    required this.timeToRetreatSec,
    required this.actionTaken,
  });
}

class AgriMindState extends ChangeNotifier {
  final AudioService audio = AudioService();
  bool _disposed = false;
  void _notifyIfAlive() {
    if (!_disposed) super.notifyListeners();
  }

  // ----------------------------------------------------
  // LANGUAGE & ONBOARDING / FIRST-TIME SETUP STATE
  // ----------------------------------------------------
  bool _isHindi = true; // Default to Hindi as preferred by Indian farmers
  bool get isHindi => _isHindi;
  void toggleLanguage() {
    _isHindi = !_isHindi;
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  bool _showSetupWizard = true;
  bool get showSetupWizard => _showSetupWizard;
  int _setupWizardStep = 0;
  String _farmerName = '';
  String get farmerName => _farmerName;
  String _fieldLocation = '';
  String get fieldLocation => _fieldLocation;
  int get setupWizardStep => _setupWizardStep;
  int get onboardingStep => _setupWizardStep;

  void nextSetupStep() {
    if (_setupWizardStep < 3) {
      _setupWizardStep++;
      _persistUserState();
    } else {
      _showSetupWizard = false;
      _persistUserState();
      speakActiveDecision();
    }
    _notifyIfAlive();
  }

  void nextOnboardingStep() => nextSetupStep();

  void previousSetupStep() {
    if (_setupWizardStep > 0) {
      _setupWizardStep--;
      _notifyIfAlive();
    }
  }

  void previousOnboardingStep() => previousSetupStep();

  void openSetupWizard() {
    _showSetupWizard = true;
    _setupWizardStep = 0;
    _persistUserState();
    _notifyIfAlive();
  }

  void dismissSetupWizard() {
    _showSetupWizard = false;
    _persistUserState();
    _notifyIfAlive();
  }

  // ----------------------------------------------------
  // MULTI-KHET (MULTIPLE FIELDS) MANAGEMENT
  // ----------------------------------------------------
  // An unconfigured profile is not a measured or sample farm.
  final List<FarmField> _fields = [
    FarmField(
      id: 'khet_1',
      name: 'My field / मेरा खेत',
      areaAcres: 0,
      cropName: '',
      cropStage: '',
      soilType: '',
      soilMoisture15cm: 0,
      soilMoisture30cm: 0,
      soilPh: 0,
      waterSource: '',
      waterLevelMeters: 0,
    ),
  ];

  List<FarmField> get fields => _fields;
  int _currentFieldIndex = 0;
  int get currentFieldIndex => _currentFieldIndex;
  FarmField get currentField => _fields[_currentFieldIndex];

  void switchField(int index) {
    if (index >= 0 && index < _fields.length) {
      if (_isPumpRunning || _pumpCommandPending) return;
      _currentFieldIndex = index;
      _persistUserState();
      _recalculateDecision();
      _notifyIfAlive();
    }
  }

  void addNewField({
    required String name,
    required double areaAcres,
    required String cropName,
    required String soilType,
    required double soilPh,
  }) {
    if (name.trim().isEmpty ||
        !areaAcres.isFinite ||
        areaAcres <= 0 ||
        !soilPh.isFinite ||
        soilPh < 0 ||
        soilPh > 14) {
      return;
    }
    final newId = "khet_${_fields.length + 1}";
    final newField = FarmField(
      id: newId,
      name: name,
      areaAcres: areaAcres,
      cropName: cropName,
      cropStage: "Vegetative",
      soilType: soilType,
      soilMoisture15cm: 25.0,
      soilMoisture30cm: 30.0,
      soilPh: soilPh,
    );
    _fields.add(newField);
    _currentFieldIndex = _fields.length - 1;
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  // Active Field Getters and Setters
  String get cropName => currentField.cropName;
  void setCropName(String val) {
    if (val.trim().isEmpty) return;
    currentField.cropName = val.trim();
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  String get cropStage => currentField.cropStage;
  void setCropStage(String val) {
    if (val.trim().isEmpty) return;
    currentField.cropStage = val.trim();
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  String get soilType => currentField.soilType;
  void setSoilType(String val) {
    if (val.trim().isEmpty) return;
    currentField.soilType = val.trim();
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  double get fieldAreaAcres => currentField.areaAcres;
  void setFieldAreaAcres(double val) {
    if (!val.isFinite || val <= 0 || val > 100000) return;
    currentField.areaAcres = val;
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
  }

  double get soilMoisture15cm => currentField.soilMoisture15cm;
  bool setSoilMoisture15cm(double val, {DateTime? observedAt}) {
    if (!val.isFinite || val < 0 || val > 100) return false;
    currentField.soilMoisture15cm = val;
    currentField.moisture15cmUpdatedAt = observedAt ?? _clock();
    currentField.moistureDataSource = 'manual measurement';
    _recalculateDecision();
    _notifyIfAlive();
    return true;
  }

  double get soilMoisture30cm => currentField.soilMoisture30cm;
  bool setSoilMoisture30cm(double val, {DateTime? observedAt}) {
    if (!val.isFinite || val < 0 || val > 100) return false;
    currentField.soilMoisture30cm = val;
    currentField.moisture30cmUpdatedAt = observedAt ?? _clock();
    currentField.moistureDataSource = 'manual measurement';
    _recalculateDecision();
    _notifyIfAlive();
    return true;
  }

  double get soilPh => currentField.soilPh;
  void setSoilPh(double val) {
    if (!val.isFinite || val < 0 || val > 14) return;
    currentField.soilPh = val;
    _persistUserState();
    _notifyIfAlive();
  }

  bool get currentFieldSensorDataFresh =>
      currentField.hasFreshMoistureReadings(_clock(), sensorMaxAge);
  bool get currentFieldSensorDataSample => !currentFieldSensorDataFresh;
  String get currentFieldSensorDataSource => currentField.moistureDataSource;
  bool get currentFieldSensorDataSimulated =>
      currentField.moistureDataSource.toLowerCase().contains('simulation');
  double get averageMoisture => currentField.averageMoisture;
  double get rootZoneDepletionDr => currentField.rootZoneDepletionDr;
  double get cropKc =>
      currentField.cropStage.contains("Flowering") ? 1.15 : 0.75;
  double get etcDaily => 4.2 * cropKc;

  // ----------------------------------------------------
  // WEATHER INTERLOCK (P3) WITH REAL GEO-LOCATION & OPENWEATHERMAP
  // ----------------------------------------------------
  final WeatherService weather = WeatherService();

  String _weatherCity = "Location not verified";
  String get weatherCity => _weatherCity;

  String _weatherRegion = "Unavailable";
  String get weatherRegion => _weatherRegion;

  double _weatherLat = double.nan;
  double get weatherLat => _weatherLat;

  double _weatherLon = double.nan;
  double get weatherLon => _weatherLon;
  bool get hasWeatherLocation => _weatherLat.isFinite && _weatherLon.isFinite;

  double _weatherTempC = 0;
  double get weatherTempC => _weatherTempC;

  int _weatherHumidity = 0;
  int get weatherHumidity => _weatherHumidity;

  String _weatherCondition = "Unavailable";
  String get weatherCondition => _weatherCondition;

  String _weatherSource = "Unavailable";
  String get weatherSource => _weatherSource;

  bool _isWeatherLoading = false;
  bool get isWeatherLoading => _isWeatherLoading;
  String? _weatherError;
  String? get weatherError => _weatherError;

  List<WeatherHourlyPoint> _weatherTimeline = [];
  List<WeatherHourlyPoint> get weatherTimeline => _weatherTimeline;

  int _rainProbability72h = 0;
  int get rainProbability72h => _rainProbability72h;
  void setRainProbability72h(int val) {
    if (val < 0 || val > 100) return;
    _rainProbability72h = val;
    _weatherAvailable = false;
    _weatherUpdatedAt = null;
    _weatherSource = 'Manual simulation — not provider data';
    _recalculateDecision();
    _notifyIfAlive();
  }

  double _rainForecastMm = 0.0;
  double get rainForecastMm => _rainForecastMm;
  void setRainForecastMm(double val) {
    if (!val.isFinite || val < 0 || val > 2000) return;
    _rainForecastMm = val;
    _weatherAvailable = false;
    _weatherUpdatedAt = null;
    _weatherSource = 'Manual simulation — not provider data';
    _recalculateDecision();
    _notifyIfAlive();
  }

  Future<void> syncRealWeatherAndLocation({
    double? manualLat,
    double? manualLon,
    String? manualCity,
  }) async {
    _isWeatherLoading = true;
    _weatherError = null;
    _notifyIfAlive();

    try {
      final res = await weather.fetchRealWeather(
        manualLat: manualLat,
        manualLon: manualLon,
        manualCity: manualCity,
      );

      if (!res.latitude.isFinite ||
          res.latitude < -90 ||
          res.latitude > 90 ||
          !res.longitude.isFinite ||
          res.longitude < -180 ||
          res.longitude > 180 ||
          !res.currentTempC.isFinite ||
          res.currentTempC < -90 ||
          res.currentTempC > 65 ||
          res.currentHumidity < 0 ||
          res.currentHumidity > 100 ||
          res.maxRainProbability72h < 0 ||
          res.maxRainProbability72h > 100 ||
          !res.totalRainMm72h.isFinite ||
          res.totalRainMm72h < 0 ||
          res.totalRainMm72h > 2000) {
        throw const FormatException('Weather payload outside valid ranges');
      }
      _weatherCity = res.city;
      _weatherRegion = res.region;
      _weatherLat = res.latitude;
      _weatherLon = res.longitude;
      _weatherTempC = res.currentTempC;
      _weatherHumidity = res.currentHumidity;
      _weatherCondition = res.condition;
      _weatherSource = res.providerSource;
      _weatherTimeline = res.timeline72h;
      _weatherAvailable = true;
      _rainProbability72h = res.maxRainProbability72h;
      _rainForecastMm = res.totalRainMm72h;
      _weatherUpdatedAt = _clock();
      _weatherError = null;

      _recalculateDecision();
    } catch (error) {
      _weatherAvailable = false;
      _weatherUpdatedAt = null;
      _weatherTimeline = [];
      _weatherCity = 'Location not verified';
      _weatherRegion = 'Unavailable';
      _weatherLat = double.nan;
      _weatherLon = double.nan;
      _weatherCondition = 'Unavailable';
      _weatherSource = 'Unavailable';
      _weatherError = error.toString().replaceFirst('Exception: ', '');
      _recalculateDecision();
    } finally {
      _isWeatherLoading = false;
      _notifyIfAlive();
    }
  }

  // ----------------------------------------------------
  // Pump telemetry is observational; controls are sent to the authenticated
  // backend and never optimistically update software state.
  // ----------------------------------------------------
  bool get isPumpRunning => _isPumpRunning;
  bool get pumpStateIsKnown => _pumpStateKnown && isPiConnected;
  bool get pumpCommandPending => _pumpCommandPending;
  bool get singlePumpForAllFields => true;
  bool _pumpCommandPending = false;
  int _pumpCommandVersion = 0;
  bool _isPumpRunning = false;
  final bool _isAutopilot = false;
  bool get isAutopilot => _isAutopilot;
  void toggleAutopilot() {
    /* No backend autopilot route exists. */
  }

  Future<bool> togglePumpManual() => setPumpManual(!_isPumpRunning);
  Future<bool> setPumpManual(bool desired) async {
    if (_pumpCommandPending || (_hasTripped && desired)) return false;
    if (desired &&
        (!_safetyStateRestored ||
            !isPiConnected ||
            !_pumpStateKnown ||
            (!isSimulationMode && !isHardwareActuationAvailable))) {
      return false;
    }
    _pumpCommandPending = true;
    _pumpCommandVersion++;
    final connectionGeneration = _connectionGeneration;
    _notifyIfAlive();
    try {
      final result = await _apiPost('/api/pump/toggle', {
        'is_running': desired,
      });
      if (_disposed || connectionGeneration != _connectionGeneration) {
        return false;
      }
      if (result == null) {
        _pumpStateKnown = false;
        _piConnectionError = 'Pump command outcome unknown; check controller and physical emergency stop.';
        return false;
      }
      final ackRunning =
          result['is_pump_running'] ??
          (result['mode'] == 'hardware' ? result['is_running'] : null);
      if (ackRunning != desired ||
          result['simulated'] != isSimulationMode ||
          result['physical_output_verified'] != false ||
          result['mode'] != (isSimulationMode ? 'simulation' : 'hardware')) {
        _pumpStateKnown = false;
        _piConnectionError =
            'Pump acknowledgement was invalid; physical output is unverified.';
        return false;
      }
      _isPumpRunning = desired;
      _pumpStateKnown = true;
      _pumpStateSimulated = result['simulated'] as bool;
      _physicalPumpOutputVerified = false;
      return true;
    } finally {
      _pumpCommandPending = false;
      _notifyIfAlive();
    }
  }

  static const Duration sensorMaxAge = Duration(minutes: 15);
  static const double litresPerMmAcre = 4046.8564224;
  static const double defaultApplicationEfficiency = 0.75;

  static double computeGrossIrrigationLitres({
    required double netDepthMm,
    required double areaAcres,
    double efficiency = defaultApplicationEfficiency,
  }) {
    if (!netDepthMm.isFinite ||
        netDepthMm < 0 ||
        netDepthMm > 1000 ||
        !areaAcres.isFinite ||
        areaAcres <= 0 ||
        areaAcres > 100000 ||
        !efficiency.isFinite ||
        efficiency <= 0 ||
        efficiency > 1) {
      throw ArgumentError(
        'Irrigation depth, area, and efficiency must be finite and in valid ranges',
      );
    }
    return netDepthMm * areaAcres * litresPerMmAcre / efficiency;
  }

  static int computeIrrigationRuntimeMinutes({
    required double targetLitres,
    required double flowRateLpm,
  }) {
    if (!targetLitres.isFinite ||
        targetLitres < 0 ||
        !flowRateLpm.isFinite ||
        flowRateLpm <= 0) {
      throw ArgumentError(
        'Target litres must be nonnegative and verified flow must be positive',
      );
    }
    return (targetLitres / flowRateLpm).ceil();
  }

  double _configuredPlanningFlowLpm = 0;
  double get configuredPlanningFlowLpm => _configuredPlanningFlowLpm;
  double get irrigationPlanningFlowLpm =>
      flowRateLpm > 0 ? flowRateLpm : _configuredPlanningFlowLpm;
  bool setConfiguredPlanningFlowLpm(double value) {
    if (!value.isFinite || value <= 0 || value > 10000) return false;
    _configuredPlanningFlowLpm = value;
    _persistUserState();
    _recalculateDecision();
    _notifyIfAlive();
    return true;
  }

  double get flowRateLpm =>
      _verifiedFlowRateLpm != null &&
          _flowTelemetryAt != null &&
          !_clock().isBefore(_flowTelemetryAt!) &&
          _clock().difference(_flowTelemetryAt!) <= sensorMaxAge
      ? _verifiedFlowRateLpm!
      : 0;
  double _pressureBar = 0;
  double get pressureBar => _pressureBar;
  double _motorCurrentAmps = 0;
  double get motorCurrentAmps => _motorCurrentAmps;
  double _supplyVoltage = 0;
  double get supplyVoltage => _supplyVoltage;
  DateTime? _electricalTelemetryAt;
  bool get safetyTelemetryFresh =>
      _electricalTelemetryAt != null &&
      !_clock().isBefore(_electricalTelemetryAt!) &&
      _clock().difference(_electricalTelemetryAt!) <= sensorMaxAge;
  final int _litresPumpedToday = 0;
  int get litresPumpedToday => _litresPumpedToday;
  final double _kwhUsedToday = 0;
  double get kwhUsedToday => _kwhUsedToday;

  FaultType _activeFault = FaultType.none;
  FaultType get activeFault => _activeFault;
  bool _hasTripped = false;
  bool get hasTripped => _hasTripped;
  int _faultCountdown = 0;
  int get faultCountdown => _faultCountdown;
  Timer? _faultTimer;
  String? _latchedFieldId;
  bool _safetyStateRestored = false;

  Future<void> _persistTripLatch() async {
    try {
      final prefs = await _preferencesProvider();
      await prefs.setBool('agrimind.safety.latched', _hasTripped);
      if (_hasTripped) {
        await prefs.setString('agrimind.safety.fault', _activeFault.name);
        if (_latchedFieldId != null) {
          await prefs.setString('agrimind.safety.field_id', _latchedFieldId!);
        }
      } else {
        await prefs.remove('agrimind.safety.fault');
        await prefs.remove('agrimind.safety.field_id');
      }
    } catch (_) {
      // A persisted latch is an additional safeguard; command starts still
      // require backend state/acknowledgement and never bypass this latch.
    }
  }

  void triggerFault(FaultType fault) {
    if (fault == FaultType.none || !isSimulationMode) return;
    _faultTimer?.cancel();
    _activeFault = fault;
    _hasTripped = true;
    _faultCountdown = 0;
    _latchedFieldId = currentField.id;
    _isPumpRunning = false;
    _pumpStateKnown = false;
    _verifiedFlowRateLpm = null;
    _flowTelemetryAt = null;
    _persistTripLatch();
    _decisionStatus = DecisionStatus.emergencyTrip;
    _decisionDurationMinutes = 0;
    _decisionLitres = 0;
    _decisionWhy = _isHindi
        ? "सिमुलेशन सुरक्षा इंटरलॉक: ${_faultNameHindi(fault)}। पंप कमांड बंद है; वास्तविक हार्डवेयर स्थिति सत्यापित नहीं।"
        : "Simulated safety interlock: ${_faultName(fault)}. Pump command blocked; physical hardware state is unverified.";
    _addDecisionRecord(
      DecisionRecord(
        timestamp: _clock().toIso8601String(),
        khetName: currentField.name,
        crop: currentField.cropName,
        moisture: averageMoisture,
        rainProb: _rainProbability72h,
        status: DecisionStatus.emergencyTrip,
        litres: 0,
        minutes: 0,
        why: _decisionWhy,
        isHumanUnlikely: true,
      ),
    );
    _notifyIfAlive();
    final backendFault = switch (fault) {
      FaultType.dryRun => 'DRY_RUN',
      FaultType.burstPipe => 'BURST_PIPE',
      FaultType.cloggedValve => 'CLOGGED_VALVE',
      FaultType.phaseDrop => 'PHASE_DROP',
      FaultType.none => null,
    };
    if (backendFault != null) {
      _apiPost('/api/pump/fault-test', {'fault_type': backendFault});
    }
  }

  /// Explicitly acknowledge the physical inspection, then ask the authenticated
  /// backend to reset its software latch. No pump start is performed here.
  Future<bool> resetFault({bool hardwareConfirmedSafe = false}) async {
    if (!_hasTripped ||
        !hardwareConfirmedSafe ||
        _latchedFieldId == null ||
        !_safetyStateRestored ||
        !isPiConnected ||
        !safetyTelemetryFresh ||
        (!isSimulationMode && !_hardwareSensorDataFresh)) {
      return false;
    }
    final generation = _connectionGeneration;
    final result = await _apiPost('/api/pump/reset-fault', {
      'confirm_safe': true,
    });
    if (result == null ||
        _disposed ||
        generation != _connectionGeneration ||
        (isSimulationMode
            ? result['status'] != 'reset_complete'
            : result['has_tripped'] != false) ||
        result['simulated'] != isSimulationMode ||
        result['is_pump_running'] != false ||
        result['physical_output_verified'] != false) {
      return false;
    }
    _faultTimer?.cancel();
    _activeFault = FaultType.none;
    _hasTripped = false;
    _latchedFieldId = null;
    _isPumpRunning = false;
    _pumpStateKnown = true;
    _pumpStateSimulated = result['simulated'] == true;
    _physicalPumpOutputVerified = false;
    _persistTripLatch();
    _recalculateDecision();
    _notifyIfAlive();
    return true;
  }

  String _faultName(FaultType f) {
    switch (f) {
      case FaultType.dryRun:
        return "Dry Run";
      case FaultType.burstPipe:
        return "Pipe Burst";
      case FaultType.cloggedValve:
        return "Clogged Line";
      case FaultType.phaseDrop:
        return "Voltage Drop";
      case FaultType.none:
        return _hasTripped ? 'Controller safety interlock' : 'Normal';
    }
  }

  String _faultNameHindi(FaultType f) {
    switch (f) {
      case FaultType.dryRun:
        return "ड्राई रन (बोरवेल खाली)";
      case FaultType.burstPipe:
        return "पाइप फटना";
      case FaultType.cloggedValve:
        return "वाल्व चोक";
      case FaultType.phaseDrop:
        return "फेज ड्रॉप";
      case FaultType.none:
        return _hasTripped ? 'कंट्रोलर सुरक्षा इंटरलॉक' : 'सामान्य';
    }
  }

  // ----------------------------------------------------
  // WILDLIFE SENTRY (P6)
  // ----------------------------------------------------
  bool _wildlifeDetectionActive = false;
  bool get wildlifeDetectionActive => _wildlifeDetectionActive;
  String _detectedAnimal = "None";
  String get detectedAnimal => _detectedAnimal;

  bool _isUltrasonicPlaying = false;
  bool get isUltrasonicPlaying => _isUltrasonicPlaying;

  bool _isPredatorCallPlaying = false;
  bool get isPredatorCallPlaying => _isPredatorCallPlaying;

  bool _isStrobeFlashing = false;
  bool get isStrobeFlashing => _isStrobeFlashing;

  final List<WildlifeEvent> _wildlifeLog = [];
  List<WildlifeEvent> get wildlifeLog => _wildlifeLog;

  void simulateWildlifeEncounter(String animal) {
    if (animal.trim().isEmpty) return;
    _wildlifeDetectionActive = false;
    _detectedAnimal = 'SIMULATION: ${animal.trim()}';
    _isUltrasonicPlaying = false;
    _isPredatorCallPlaying = false;
    _isStrobeFlashing = false;
    _wildlifeLog.insert(
      0,
      WildlifeEvent(
        animal: _detectedAnimal,
        time: _clock().toIso8601String(),
        timeToRetreatSec: 0,
        actionTaken:
            'SIMULATION ONLY — no real detection, output or measured retreat',
      ),
    );
    audio.speak(
      text: _isHindi
          ? 'यह $animal का डेमो है। कोई वास्तविक पहचान या डिटरेंट सक्रिय नहीं हुआ।'
          : 'This is a demo of $animal. No real detection or deterrent was activated.',
      isHindi: _isHindi,
    );
    _notifyIfAlive();
  }

  // ----------------------------------------------------
  // Backend API configuration (not physical Pi connectivity). The API is
  // reached only over HTTPS; writes use the user-supplied X-API-Key.
  // ----------------------------------------------------
  bool _isPiConnected = false;
  bool get isPiConnected =>
      _isPiConnected &&
      _piTelemetryUpdatedAt != null &&
      !_clock().isBefore(_piTelemetryUpdatedAt!) &&
      _clock().difference(_piTelemetryUpdatedAt!) <=
          const Duration(seconds: 30);
  String _piIpAddress = '';
  String get piIpAddress => _piIpAddress;
  String get piEndpoint => _piIpAddress;
  bool get hasApiCredentials =>
      _piBearerToken?.isNotEmpty == true &&
      _isSecureEndpoint(Uri.tryParse(_piIpAddress) ?? Uri());
  String _piHostname = 'Not verified';
  String get piHostname => _piHostname;
  String _piDeviceModel = 'API not verified';
  String get piDeviceModel => _piDeviceModel;
  final double _piCpuTemp = 0;
  double get piCpuTemp => _piCpuTemp;
  int _piPingMs = 0;
  int get piPingMs => isPiConnected ? _piPingMs : 0;
  bool _isPiStrobeOn = false;
  bool get isPiStrobeOn => isPiConnected && _isPiStrobeOn;
  String _piStrobeMode = 'UNKNOWN';
  String get piStrobeMode => _piStrobeMode;
  bool _isPiHornOn = false;
  bool get isPiHornOn => isPiConnected && _isPiHornOn;
  String _piLastDetectedAnimal = 'No verified detection';
  String get piLastDetectedAnimal => _piLastDetectedAnimal;
  double _piDetectionConfidence = 0;
  double get piDetectionConfidence => _piDetectionConfidence;
  String _piDetectionTime = '—';
  String get piDetectionTime => _piDetectionTime;
  bool _isPiScanning = false;
  bool get isPiScanning => _isPiScanning;
  String? _piConnectionError;
  String? get piConnectionError => _piConnectionError;
  String? _piBearerToken;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final FlutterSecureStorage _secureStorage;
  final Future<SharedPreferences> Function() _preferencesProvider;
  final DateTime Function() _clock;
  DateTime? _piTelemetryUpdatedAt;
  Timer? _piPollingTimer;
  int _connectionGeneration = 0;
  String _alertRecipient = '';
  String get alertRecipient => _alertRecipient;
  bool _alertEnabled = false;
  bool get alertEnabled => _alertEnabled;
  bool _alertConsent = false;
  bool get alertConsent => _alertConsent;
  bool _alertReady = false;
  bool get alertReady => _alertReady;
  bool _alertMonitorActive = false;
  bool get alertMonitorActive => _alertMonitorActive;
  String? _alertLastError;
  String? get alertLastError => _alertLastError;
  String _alertStatus = 'Not configured';
  String get alertStatus => _alertStatus;
  String? _alertLastDetectionAt;
  String? get alertLastDetectionAt => _alertLastDetectionAt;
  String? _alertLastEmailAt;
  String? get alertLastEmailAt => _alertLastEmailAt;
  String _alertEmailSyncStatus = 'Not synced';
  String get alertEmailSyncStatus => _alertEmailSyncStatus;
  int _alertIntervalSeconds = 60;
  int get alertIntervalSeconds => _alertIntervalSeconds;
  int _alertCooldownSeconds = 300;
  int get alertCooldownSeconds => _alertCooldownSeconds;
  bool _alertSettingsExplicitlySaved = false;
  bool _alertPrefsModified = false;
  bool _alertSyncPending = false;
  bool get alertSyncPending => _alertSyncPending;
  bool _apiSimulationMode = true;
  bool get isSimulationMode => _apiSimulationMode;
  bool _apiHardwareAvailable = false;
  bool get isHardwareActuationAvailable => _apiHardwareAvailable;
  bool get piStatusIsSimulated => _apiSimulationMode;
  bool _hardwareSensorDataFresh = false;
  bool get hardwareSensorDataFresh => _hardwareSensorDataFresh;
  bool _pumpStateKnown = false;
  bool get pumpStateKnown => _pumpStateKnown && isPiConnected;
  bool _pumpStateSimulated = true;
  bool get pumpStateIsSimulated => _pumpStateSimulated;
  bool _physicalPumpOutputVerified = false;
  bool get physicalPumpOutputVerified => _physicalPumpOutputVerified;
  DateTime? _flowTelemetryAt;
  double? _verifiedFlowRateLpm;
  bool _weatherAvailable = false;
  bool get isWeatherDataFresh =>
      _weatherAvailable &&
      _weatherUpdatedAt != null &&
      !_clock().isBefore(_weatherUpdatedAt!) &&
      _clock().difference(_weatherUpdatedAt!) <= const Duration(hours: 3);

  String leafDiseaseName = 'MODEL_UNAVAILABLE';
  int leafSeverityPercent = 0;

  FaultType _faultFromName(String name) {
    final normalized = name.toUpperCase().replaceAll('_', '');
    for (final fault in FaultType.values) {
      if (fault.name.toUpperCase() == normalized) return fault;
    }
    return FaultType.none;
  }

  Future<void> _persistUserState() async {
    try {
      final prefs = await _preferencesProvider();
      if (_disposed) return;
      await prefs.setDouble(
        'agrimind.profile.planning_flow_lpm',
        _configuredPlanningFlowLpm,
      );
      await prefs.setString(
        'agrimind.profile.fields',
        jsonEncode(_fields.map((f) => f.toProfileMap()).toList()),
      );
      await prefs.setInt('agrimind.profile.selected_field', _currentFieldIndex);
      await prefs.setBool('agrimind.profile.is_hindi', _isHindi);
      await prefs.setBool('agrimind.profile.show_setup', _showSetupWizard);
      await prefs.setInt('agrimind.profile.setup_step', _setupWizardStep);
      await prefs.setString('agrimind.profile.farmer_name', _farmerName);
      await prefs.setString('agrimind.profile.field_location', _fieldLocation);
      await prefs.setString('agrimind.alerts.recipient', _alertRecipient);
      await prefs.setBool('agrimind.alerts.enabled', _alertEnabled);
      await prefs.setBool('agrimind.alerts.consent', _alertConsent);
      await prefs.setBool(
        'agrimind.alerts.explicit',
        _alertSettingsExplicitlySaved,
      );
    } catch (_) {
      /* Keep current in-memory profile; retry on the next edit. */
    }
  }

  Future<void>? _restoreFuture;
  Future<void> restorePiConfiguration() =>
      _restoreFuture ??= _restorePiConfiguration();

  Future<void> _restorePiConfiguration() async {
    try {
      final prefs = await _preferencesProvider();
      if (_disposed) return;
      final planningFlow = prefs.getDouble(
        'agrimind.profile.planning_flow_lpm',
      );
      if (planningFlow != null &&
          planningFlow.isFinite &&
          planningFlow > 0 &&
          planningFlow <= 10000) {
        _configuredPlanningFlowLpm = planningFlow;
      }
      final rawFields = prefs.getString('agrimind.profile.fields');
      if (rawFields != null) {
        final decoded = jsonDecode(rawFields);
        if (decoded is List) {
          for (final raw in decoded) {
            if (raw is Map<String, dynamic>) {
              var found = false;
              for (final field in _fields) {
                if (field.id == raw['id']) {
                  field.applyProfileMap(raw);
                  found = true;
                }
              }
              if (!found) {
                final restored = FarmField.fromProfileMap(raw);
                if (restored != null) _fields.add(restored);
              }
            }
          }
        }
      }
      _currentFieldIndex =
          (prefs.getInt('agrimind.profile.selected_field') ?? 0).clamp(
            0,
            _fields.length - 1,
          );
      _farmerName = prefs.getString('agrimind.profile.farmer_name') ?? '';
      _fieldLocation = prefs.getString('agrimind.profile.field_location') ?? '';
      // Remove legacy OTP verification markers; email ownership is not verified.
      await prefs.remove('agrimind.email.verified_for');
      await prefs.remove('agrimind.email.verified_endpoint');
      _isHindi = prefs.getBool('agrimind.profile.is_hindi') ?? _isHindi;
      _showSetupWizard =
          prefs.getBool('agrimind.profile.show_setup') ?? _showSetupWizard;
      _setupWizardStep =
          (prefs.getInt('agrimind.profile.setup_step') ?? _setupWizardStep)
              .clamp(0, 3);
      if (!_alertPrefsModified) {
        final savedAlertEmail =
            prefs.getString('agrimind.alerts.recipient') ?? '';
        _alertRecipient = isValidAlertEmail(savedAlertEmail)
            ? savedAlertEmail.trim()
            : '';
        _alertConsent = prefs.getBool('agrimind.alerts.consent') ?? false;
        _alertEnabled =
            _alertConsent &&
            _alertRecipient.isNotEmpty &&
            (prefs.getBool('agrimind.alerts.enabled') ?? false);
        _alertSettingsExplicitlySaved =
            prefs.getBool('agrimind.alerts.explicit') ?? false;
      }
      final endpoint = prefs.getString('agrimind.api.https_endpoint');
      final token = await _secureStorage.read(key: 'agrimind.api.key');
      if (_disposed) return;
      final uri = endpoint == null ? null : Uri.tryParse(endpoint);
      if (uri != null &&
          _isSecureEndpoint(uri) &&
          token != null &&
          token.isNotEmpty) {
        _piIpAddress = uri.toString();
        _piBearerToken = token;
        AiService.configure(baseUrl: uri.toString(), apiKey: token);
        WeatherService.configure(baseUrl: uri.toString(), apiKey: token);
        _notifyIfAlive();
      } else {
        AiService.configure(baseUrl: '', apiKey: '');
        WeatherService.configure(baseUrl: '', apiKey: '');
      }
      _hasTripped =
          _hasTripped || (prefs.getBool('agrimind.safety.latched') ?? false);
      final faultName = prefs.getString('agrimind.safety.fault');
      if (_hasTripped && faultName != null) {
        _activeFault = _faultFromName(faultName);
        _latchedFieldId = prefs.getString('agrimind.safety.field_id');
        if (_activeFault == FaultType.none) _hasTripped = true;
      }
      _safetyStateRestored = true;
      _recalculateDecision();
      _notifyIfAlive();
    } catch (_) {
      _safetyStateRestored = false;
      _disconnectPi(
        'Unable to restore saved configuration; disconnected',
        notify: false,
      );
      _recalculateDecision();
      _notifyIfAlive();
    }
  }

  void setFarmerName(String value) {
    _farmerName = value.trim();
    _persistUserState();
    _notifyIfAlive();
  }

  void setFieldLocation(String value) {
    _fieldLocation = value.trim();
    _persistUserState();
    _notifyIfAlive();
  }

  Future<bool> configureAlertBackend({
    required String httpsUrl,
    String? apiKey,
  }) async {
    final key = apiKey?.trim().isNotEmpty == true
        ? apiKey!.trim()
        : (_piBearerToken ?? '');
    return configurePiConnection(httpsUrl: httpsUrl, bearerToken: key);
  }

  static bool isValidAlertEmail(String value) {
    final email = value.trim();
    if (email.isEmpty ||
        email.length > 254 ||
        email.contains(RegExp(r'[\r\n,]')) ||
        email.contains(RegExp(r'\s'))) {
      return false;
    }
    final at = email.indexOf('@');
    if (at <= 0 || at != email.lastIndexOf('@') || at == email.length - 1) {
      return false;
    }
    final local = email.substring(0, at);
    final domain = email.substring(at + 1);
    return local.length <= 64 &&
        !local.startsWith('.') &&
        !local.endsWith('.') &&
        !local.contains('..') &&
        domain.contains('.') &&
        !domain.startsWith('.') &&
        !domain.endsWith('.') &&
        !domain.contains('..') &&
        RegExp(r"^[A-Za-z0-9.!#$%&'*/+=?^_`{|}~-]+$").hasMatch(local) &&
        RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(domain);
  }

  bool setAlertRecipient(String value) {
    final clean = value.trim();
    if (clean.isNotEmpty && !isValidAlertEmail(clean)) return false;
    _alertPrefsModified = true;
    _alertRecipient = clean;
    if (_alertRecipient.isEmpty) _alertEnabled = false;
    _persistUserState();
    _notifyIfAlive();
    return true;
  }

  void setAlertConsent(bool consent) {
    _alertPrefsModified = true;
    _alertConsent = consent;
    if (!consent) _alertEnabled = false;
    _persistUserState();
    _notifyIfAlive();
  }

  bool setAlertEnabled(bool enabled) {
    if (enabled && (!_alertConsent || !isValidAlertEmail(_alertRecipient))) {
      return false;
    }
    _alertPrefsModified = true;
    _alertEnabled = enabled;
    _persistUserState();
    _notifyIfAlive();
    return true;
  }

  Future<bool> saveAlertSettings() async {
    _alertPrefsModified = true;
    _alertSettingsExplicitlySaved = true;
    _alertSyncPending = true;
    _alertEmailSyncStatus = 'Saved locally; sync pending';
    _persistUserState();
    _notifyIfAlive();
    if (_alertEnabled &&
        (!_alertConsent || !isValidAlertEmail(_alertRecipient))) {
      return false;
    }
    return _syncAlertSettings();
  }

  Future<bool> _syncAlertSettings() async {
    if (!_alertSettingsExplicitlySaved ||
        !hasApiCredentials ||
        (_alertEnabled &&
            (!_alertConsent || !isValidAlertEmail(_alertRecipient)))) {
      _alertEmailSyncStatus = 'Saved locally; sync pending';
      return false;
    }
    final data = await _apiPost('/api/alerts/settings', {
      'recipient_email': _alertRecipient,
      'enabled': _alertEnabled,
      'consent_periodic_ai': _alertConsent,
    }, timeout: const Duration(seconds: 25));
    if (data == null) {
      _alertSyncPending = true;
      _alertEmailSyncStatus = 'Sync unavailable; saved locally';
      _alertLastError =
          'Alert settings could not be synced; verify backend availability.';
      _notifyIfAlive();
      return false;
    }
    if (!_applyAlertSettings(data)) {
      _alertSyncPending = true;
      _alertEmailSyncStatus = 'Sync pending; backend recipient did not match';
      _notifyIfAlive();
      return false;
    }
    _alertSyncPending = false;
    _alertEmailSyncStatus = 'Settings synced; delivery not verified';
    _notifyIfAlive();
    return true;
  }

  bool _applyAlertSettings(Map<String, dynamic> data) {
    final email = data['recipient_email'];
    final enabled = data['enabled'];
    final ready = data['ready'];
    final active = data['monitor_active'];
    if (email is! String ||
        email.trim().toLowerCase() != _alertRecipient.toLowerCase()) {
      _alertStatus = 'Backend returned settings for a different email; local settings were not changed.';
      _alertReady = false;
      _alertMonitorActive = false;
      return false;
    }
    if (enabled is bool) _alertEnabled = enabled;
    if (ready is bool) _alertReady = ready;
    if (active is bool) _alertMonitorActive = active;
    if (data['status'] is String) _alertStatus = data['status'] as String;
    _alertLastError = data['last_error'] is String
        ? data['last_error'] as String
        : null;
    _alertLastDetectionAt = data['last_detection_at']?.toString();
    _alertLastEmailAt = data['last_email_at']?.toString();
    if (data['interval_seconds'] is int &&
        (data['interval_seconds'] as int) > 0) {
      _alertIntervalSeconds = data['interval_seconds'] as int;
    }
    if (data['cooldown_seconds'] is int &&
        (data['cooldown_seconds'] as int) >= 0) {
      _alertCooldownSeconds = data['cooldown_seconds'] as int;
    }
    return true;
  }

  Future<bool> refreshAlertSettings() async {
    if (!hasApiCredentials) return false;
    final data = _alertRecipient.isEmpty
        ? null
        : await _apiGet(
            '/api/alerts/settings?email=${Uri.encodeQueryComponent(_alertRecipient)}',
            timeout: const Duration(seconds: 25),
          );
    if (data == null) {
      _alertStatus = 'Unavailable — backend alert endpoint not available';
      _alertReady = false;
      _alertMonitorActive = false;
      _alertLastError = 'Could not read alert status from backend.';
      _notifyIfAlive();
      return false;
    }
    if (!_applyAlertSettings(data)) {
      _notifyIfAlive();
      return false;
    }
    _notifyIfAlive();
    return true;
  }

  Future<Map<String, dynamic>?> checkAlertsNow() async {
    if (!hasApiCredentials ||
        !_alertSettingsExplicitlySaved ||
        !_alertConsent ||
        !isValidAlertEmail(_alertRecipient) ||
        !_alertEnabled ||
        !_alertReady) {
      _alertEmailSyncStatus =
          'Unavailable — consented, saved, ready alert settings required';
      _notifyIfAlive();
      return null;
    }
    final result = await _apiPost('/api/alerts/check-now', {
      'recipient_email': _alertRecipient,
    }, timeout: const Duration(seconds: 90));
    if (result == null) {
      _alertEmailSyncStatus = 'Check unavailable; no email delivery confirmed';
      _alertLastError = 'Alert check endpoint unavailable or request failed.';
    } else {
      final count = result['emails_sent'];
      final sent =
          (count is int && count > 0) ||
          result['email_sent'] == true ||
          result['sent'] == true;
      _alertEmailSyncStatus = sent
          ? 'Mail server accepted email for delivery; inbox delivery unverified'
          : 'Check completed; no email delivery confirmed';
      if (result['last_email_at'] != null) {
        _alertLastEmailAt = result['last_email_at'].toString();
      }
      if (result['last_error'] is String) {
        _alertLastError = result['last_error'] as String;
      }
    }
    _notifyIfAlive();
    return result;
  }

  bool _isSecureEndpoint(Uri uri) =>
      uri.isAbsolute &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      !uri.hasQuery;

  Future<bool> configurePiConnection({
    required String httpsUrl,
    required String bearerToken,
  }) async {
    final uri = Uri.tryParse(httpsUrl.trim());
    if (uri == null || !_isSecureEndpoint(uri) || bearerToken.trim().isEmpty) {
      _disconnectPi('HTTPS API URL and API key required');
      return false;
    }
    _connectionGeneration++;
    _piPollingTimer?.cancel();
    try {
      final prefs = await _preferencesProvider();
      await prefs.setString('agrimind.api.https_endpoint', uri.toString());
      await _secureStorage.write(
        key: 'agrimind.api.key',
        value: bearerToken.trim(),
      );
      if (_disposed) return false;
      _piIpAddress = uri.toString();
      _piBearerToken = bearerToken.trim();
      AiService.configure(baseUrl: uri.toString(), apiKey: bearerToken.trim());
      WeatherService.configure(
        baseUrl: uri.toString(),
        apiKey: bearerToken.trim(),
      );
      _disconnectPi(null);
      return true;
    } catch (_) {
      _disconnectPi('Could not securely save API configuration');
      return false;
    }
  }

  Uri? _apiUri(String path) {
    final base = Uri.tryParse(_piIpAddress);
    if (base == null || !_isSecureEndpoint(base)) return null;
    final basePath = base.path.replaceFirst(RegExp(r'/$'), '');
    final p = path.startsWith('/') ? path : '/$path';
    final relative = Uri.tryParse(p);
    if (relative == null ||
        relative.hasScheme ||
        relative.hasAuthority ||
        relative.hasFragment) {
      return null;
    }
    return base.replace(
      path: '$basePath${relative.path}',
      query: relative.hasQuery ? relative.query : null,
    );
  }

  Future<Map<String, dynamic>?> _apiGet(
    String path, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final uri = _apiUri(path);
    final token = _piBearerToken;
    if (uri == null || token == null || token.isEmpty) return null;
    try {
      final response = await _httpClient
          .get(uri, headers: {'X-API-Key': token, 'Accept': 'application/json'})
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _apiPost(
    String path,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final uri = _apiUri(path);
    final token = _piBearerToken;
    if (uri == null || token == null || token.isEmpty) return null;
    try {
      final response = await _httpClient
          .post(
            uri,
            headers: {
              'X-API-Key': token,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> scanAndConnectPi({
    String? ip,
    String? url,
    String? bearerToken,
  }) async {
    final endpoint = (url ?? ip ?? _piIpAddress).trim();
    if (bearerToken != null || endpoint != _piIpAddress) {
      final configured = await configurePiConnection(
        httpsUrl: endpoint,
        bearerToken: bearerToken ?? _piBearerToken ?? '',
      );
      if (!configured || _disposed) return;
    }
    _disconnectPi(null, notify: false);
    final generation = ++_connectionGeneration;
    _isPiScanning = true;
    _notifyIfAlive();
    try {
      await _refreshApiStatus(generation);
      if (_disposed || generation != _connectionGeneration) return;
      if (_isPiConnected) {
        if (_alertSettingsExplicitlySaved) {
          await _syncAlertSettings();
        }
        await refreshAlertSettings();
        _piPollingTimer?.cancel();
        _piPollingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
          _refreshApiStatus(generation);
        });
      }
    } finally {
      if (!_disposed && generation == _connectionGeneration) {
        _isPiScanning = false;
        _notifyIfAlive();
      }
    }
  }

  Future<void> _refreshApiStatus(int generation) async {
    final watch = Stopwatch()..start();
    final commandVersion = _pumpCommandVersion;
    final data = await _apiGet('/api/status');
    if (_disposed ||
        generation != _connectionGeneration ||
        _pumpCommandPending ||
        commandVersion != _pumpCommandVersion) {
      return;
    }
    if (data == null ||
        data['mode'] is! String ||
        data['simulated'] is! bool ||
        data['hardware_actuation_available'] is! bool) {
      _disconnectPi('HTTPS API status unavailable or malformed');
      _piPollingTimer?.cancel();
      _notifyIfAlive();
      return;
    }
    final mode = data['mode'] as String;
    if (!{'simulation', 'hardware'}.contains(mode) ||
        (mode == 'simulation') != data['simulated']) {
      _disconnectPi('Inconsistent API simulation metadata');
      _piPollingTimer?.cancel();
      _notifyIfAlive();
      return;
    }
    _apiSimulationMode = data['simulated'] as bool;
    _apiHardwareAvailable = data['hardware_actuation_available'] as bool;
    _pumpStateSimulated = _apiSimulationMode;
    _physicalPumpOutputVerified = false;
    _piDeviceModel = _apiSimulationMode
        ? 'AgriMind API — SIMULATION'
        : 'AgriMind API — HARDWARE MODE';
    _piHostname = Uri.parse(_piIpAddress).host;
    _isPiConnected = true; // API reachability only, not Pi connectivity.
    _piTelemetryUpdatedAt = _clock();
    _piPingMs = watch.elapsedMilliseconds;

    // Hardware status reports pump state from edge_status.pump and freshness
    // metadata from edge_status.sensor_telemetry, but no soil/numeric readings.
    if (mode == 'hardware') {
      final edge = data['edge_status'];
      final pump = edge is Map<String, dynamic> ? edge['pump'] : null;
      final sensor = edge is Map<String, dynamic>
          ? edge['sensor_telemetry']
          : null;
      if (pump is! Map<String, dynamic> ||
          pump['is_running'] is! bool ||
          pump['has_tripped'] is! bool) {
        _disconnectPi('Hardware edge status unavailable or malformed');
        _piPollingTimer?.cancel();
        _notifyIfAlive();
        return;
      }
      _pumpStateKnown = data['pump_state_known'] == true;
      _isPumpRunning = pump['is_running'] as bool;
      _pumpStateSimulated = false;
      _hardwareSensorDataFresh =
          sensor is Map<String, dynamic> && sensor['fresh'] == true;
      if (pump['has_tripped'] == true) {
        _hasTripped = true;
        _activeFault = _faultFromName(pump['active_fault']?.toString() ?? '');
        _latchedFieldId ??= currentField.id;
        _persistTripLatch();
      }
      _verifiedFlowRateLpm = null;
      _flowTelemetryAt = null;
      _electricalTelemetryAt = null;
      final rawObservedAt = data['telemetry_updated_at'];
      final observedAt = rawObservedAt is String
          ? DateTime.tryParse(rawObservedAt)?.toLocal()
          : null;
      if (_hardwareSensorDataFresh &&
          observedAt != null &&
          !_clock().isBefore(observedAt) &&
          _clock().difference(observedAt) <= sensorMaxAge) {
        _electricalTelemetryAt = observedAt;
      }
      _recalculateDecision();
      _notifyIfAlive();
      return;
    }
    if (data['pump'] is! Map<String, dynamic> ||
        data['telemetry'] is! Map<String, dynamic>) {
      _disconnectPi('HTTPS API status unavailable or malformed');
      _piPollingTimer?.cancel();
      _notifyIfAlive();
      return;
    }
    final pump = data['pump'] as Map<String, dynamic>;
    final telemetry = data['telemetry'] as Map<String, dynamic>;
    if (pump['is_running'] is! bool ||
        pump['has_tripped'] is! bool ||
        telemetry['soil_15cm'] is! num ||
        telemetry['soil_30cm'] is! num ||
        telemetry['flow_lpm'] is! num ||
        !(telemetry['flow_lpm'] as num).toDouble().isFinite ||
        telemetry['pressure_bar'] is! num ||
        telemetry['motor_current_a'] is! num ||
        telemetry['voltage_v'] is! num ||
        !(telemetry['pressure_bar'] as num).toDouble().isFinite ||
        !(telemetry['motor_current_a'] as num).toDouble().isFinite ||
        !(telemetry['voltage_v'] as num).toDouble().isFinite ||
        (telemetry['soil_15cm'] as num).toDouble() < 0 ||
        (telemetry['soil_15cm'] as num).toDouble() > 100 ||
        (telemetry['soil_30cm'] as num).toDouble() < 0 ||
        (telemetry['soil_30cm'] as num).toDouble() > 100) {
      _disconnectPi('API telemetry invalid');
      _piPollingTimer?.cancel();
      _notifyIfAlive();
      return;
    }
    final source = data['telemetry_source'];
    _hardwareSensorDataFresh = false;
    _isPumpRunning = pump['is_running'] as bool;
    _pumpStateKnown = true;
    _pressureBar = (telemetry['pressure_bar'] as num).toDouble();
    _motorCurrentAmps = (telemetry['motor_current_a'] as num).toDouble();
    _supplyVoltage = (telemetry['voltage_v'] as num).toDouble();
    if (pump['has_tripped'] == true) {
      _hasTripped = true;
      final fault = pump['active_fault'];
      _activeFault = _faultFromName(fault?.toString() ?? '');
      _latchedFieldId ??= currentField.id;
      _persistTripLatch();
    }
    // The server's synthetic demo defaults are intentionally not used as live
    // sensor readings. Until telemetry includes explicit timestamp metadata,
    // only separately timestamped validated inputs can drive recommendations.
    final rawObservedAt = data['telemetry_updated_at'];
    final observedAt = rawObservedAt is String
        ? DateTime.tryParse(rawObservedAt)?.toLocal()
        : null;
    if (source is String &&
        source != 'synthetic_demo' &&
        observedAt != null &&
        !_clock().isBefore(observedAt) &&
        _clock().difference(observedAt) <= sensorMaxAge) {
      final now = observedAt;
      _electricalTelemetryAt = now;
      currentField.soilMoisture15cm = (telemetry['soil_15cm'] as num)
          .toDouble();
      currentField.soilMoisture30cm = (telemetry['soil_30cm'] as num)
          .toDouble();
      currentField.moisture15cmUpdatedAt = now;
      currentField.moisture30cmUpdatedAt = now;
      currentField.moistureDataSource = _apiSimulationMode
          ? 'simulation: $source'
          : source;
      final flow = (telemetry['flow_lpm'] as num).toDouble();
      // The backend reports zero flow while OFF. Never treat a contradictory
      // nonzero value from an OFF pump as verified flow for a start decision.
      if (pump['is_running'] == true && flow > 0 && flow <= 10000) {
        _verifiedFlowRateLpm = flow;
        _flowTelemetryAt = now;
      } else {
        _verifiedFlowRateLpm = null;
        _flowTelemetryAt = now;
      }
    }
    final weatherStatus = data['weather'];
    if (weatherStatus is Map<String, dynamic> &&
        weatherStatus['available'] == true &&
        weatherStatus['simulated'] == false &&
        weatherStatus['rain_prob_72h'] is int &&
        weatherStatus['rain_mm'] is num &&
        (weatherStatus['rain_prob_72h'] as int) >= 0 &&
        (weatherStatus['rain_prob_72h'] as int) <= 100 &&
        (weatherStatus['rain_mm'] as num).toDouble().isFinite &&
        (weatherStatus['rain_mm'] as num) >= 0) {
      _rainProbability72h = weatherStatus['rain_prob_72h'] as int;
      _rainForecastMm = (weatherStatus['rain_mm'] as num).toDouble();
      _weatherAvailable = true;
      _weatherUpdatedAt = _clock();
    }
    _recalculateDecision();
    _notifyIfAlive();
  }

  void _disconnectPi(String? reason, {bool notify = true}) {
    _connectionGeneration++;
    _piPollingTimer?.cancel();
    _isPiConnected = false;
    _piPingMs = 0;
    _piTelemetryUpdatedAt = null;
    _isPiStrobeOn = false;
    _isPiHornOn = false;
    _piConnectionError = reason;
    if (notify) _notifyIfAlive();
  }

  Future<http.Response> authenticatedApiGet(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final uri = _apiUri(path);
    final token = _piBearerToken;
    if (uri == null || token == null || token.isEmpty) {
      throw StateError('HTTPS API key settings are required');
    }
    final requestUri = queryParameters == null
        ? uri
        : uri.replace(queryParameters: queryParameters);
    final response = await _httpClient
        .get(
          requestUri,
          headers: {'X-API-Key': token, 'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('API request failed (HTTP ${response.statusCode})');
    }
    return response;
  }

  /// Opens an authenticated HTTPS response stream without buffering its body.
  /// The caller owns the returned response subscription, not the shared client.
  Future<http.StreamedResponse> authenticatedApiStream(String path) async {
    final uri = _apiUri(path);
    final token = _piBearerToken;
    if (uri == null || token == null || token.isEmpty) {
      throw StateError('HTTPS API key settings are required');
    }
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll({
        'X-API-Key': token,
        'Accept': 'multipart/x-mixed-replace; boundary=agrimindframe',
      });
    return _httpClient.send(request).timeout(const Duration(seconds: 8));
  }

  Future<http.Response> authenticatedApiPost(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    final uri = _apiUri(path);
    final token = _piBearerToken;
    if (uri == null || token == null || token.isEmpty) {
      throw StateError('HTTPS API key settings are required');
    }
    final response = await _httpClient
        .post(
          uri,
          headers: {
            'X-API-Key': token,
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw StateError('API request failed (HTTP ${response.statusCode})');
    }
    return response;
  }

  Future<http.Response> authenticatedPiGet(
    String path, {
    Map<String, String>? queryParameters,
  }) => authenticatedApiGet(path, queryParameters: queryParameters);

  Future<Uint8List?> fetchAuthenticatedPiSnapshot() async {
    final uri = _apiUri('/api/pi/camera/frame');
    final token = _piBearerToken;
    if (!isPiConnected || uri == null || token == null || token.isEmpty) {
      return null;
    }
    try {
      final response = await _httpClient
          .get(uri, headers: {'X-API-Key': token, 'Accept': 'image/jpeg'})
          .timeout(const Duration(seconds: 5));
      final contentType = response.headers['content-type']?.toLowerCase() ?? '';
      if (response.statusCode != 200 ||
          !contentType.startsWith('image/jpeg') ||
          response.bodyBytes.length < 3 ||
          response.bodyBytes.length > 6 * 1024 * 1024 ||
          response.bodyBytes[0] != 0xff ||
          response.bodyBytes[1] != 0xd8 ||
          response.bodyBytes[2] != 0xff) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  Future<bool> togglePiStrobe({bool? forceValue}) async {
    if (!isPiConnected) return false;
    final desired = forceValue ?? !_isPiStrobeOn;
    final result = await _apiPost('/api/pi/light/toggle', {
      'is_on': desired,
      'mode': _piStrobeMode == 'UNKNOWN' ? 'MANUAL' : _piStrobeMode,
    });
    if (result == null ||
        result['is_on'] != desired ||
        result['simulated'] is! bool ||
        result['physical_output_verified'] != false) {
      return false;
    }
    _isPiStrobeOn = desired;
    _piStrobeMode = (result['mode'] as String?) ?? 'MANUAL';
    _notifyIfAlive();
    return true;
  }

  Future<bool> setPiStrobeMode(String mode) async {
    const allowed = {'AUTOMATIC', 'MANUAL', 'STROBE_BURST'};
    if (!allowed.contains(mode) || !isPiConnected) return false;
    final result = await _apiPost('/api/pi/light/toggle', {
      'is_on': _isPiStrobeOn,
      'mode': mode,
    });
    if (result == null ||
        result['is_on'] != _isPiStrobeOn ||
        result['mode'] != mode ||
        result['simulated'] is! bool ||
        result['physical_output_verified'] != false) {
      return false;
    }
    _piStrobeMode = mode;
    _notifyIfAlive();
    return true;
  }

  Future<bool> togglePiHorn({bool? forceValue}) async =>
      false; // Backend has no horn route.

  Future<bool> simulatePiAnimalEncounter(String animal) async {
    if (!isPiConnected || animal.trim().isEmpty) return false;
    final result = await _apiPost('/api/pi/detect/simulate', {
      'animal': animal.trim(),
    });
    if (result == null ||
        result['status'] != 'SIMULATION_ONLY' ||
        result['simulated'] != true ||
        result['light_active'] != false ||
        result['horn_active'] != false) {
      return false;
    }
    _piLastDetectedAnimal = 'Simulation only: $animal';
    _piDetectionConfidence = 0;
    _piDetectionTime =
        (result['detection'] is Map
                ? (result['detection']['timestamp'] ?? 'Simulation only')
                : 'Simulation only')
            .toString();
    _wildlifeLog.insert(
      0,
      WildlifeEvent(
        animal: 'Simulation: $animal',
        time: _piDetectionTime,
        timeToRetreatSec: 0,
        actionTaken: 'SIMULATION ONLY — no physical detection or deterrent',
      ),
    );
    _notifyIfAlive();
    return true;
  }

  // ----------------------------------------------------
  // DECISION ENGINE (IRRIGATE? HOW LONG? HOW MUCH? WHY?)
  // ----------------------------------------------------
  DecisionStatus _decisionStatus = DecisionStatus.irrigate;
  DecisionStatus get decisionStatus => _decisionStatus;

  int _decisionDurationMinutes = 45;
  int get decisionDurationMinutes => _decisionDurationMinutes;

  int _decisionLitres = 8100;
  int get decisionLitres => _decisionLitres;

  String _decisionWhy = "";
  String get decisionWhy => _decisionWhy;

  final List<DecisionRecord> _decisionHistory = [];
  List<DecisionRecord> get decisionHistory => _decisionHistory;

  void _addDecisionRecord(DecisionRecord record) {
    _decisionHistory.insert(0, record);
    if (_decisionHistory.length > 50) {
      _decisionHistory.removeLast();
    }
  }

  void speakActiveDecision() {
    audio.speak(text: _decisionWhy, isHindi: _isHindi);
  }

  void _recalculateDecision() {
    if (_hasTripped) {
      _decisionStatus = DecisionStatus.emergencyTrip;
      _decisionDurationMinutes = 0;
      _decisionLitres = 0;
      _decisionWhy = _isHindi
          ? "सिस्टम आपातकालीन सुरक्षा में है। फॉल्ट रीसेट करें।"
          : "System in emergency safe-trip state. Reset hardware interlock.";
      return;
    }

    if (!_safetyStateRestored ||
        !currentField.hasFreshMoistureReadings(_clock(), sensorMaxAge) ||
        !isWeatherDataFresh ||
        irrigationPlanningFlowLpm <= 0) {
      _decisionStatus = DecisionStatus.sensorUnavailable;
      _decisionDurationMinutes = 0;
      _decisionLitres = 0;
      _decisionWhy = _isHindi
          ? "ताज़ा नमी, मौसम और सेट किया हुआ फ्लो दर चाहिए। यह केवल योजना का अनुमान है, पंप आदेश नहीं।"
          : "Fresh soil/weather data and a configured flow rate are required. Planning estimates are not pump commands.";
      return;
    }

    if (_rainProbability72h >= 60 && _rainForecastMm >= 8.0) {
      _decisionStatus = DecisionStatus.holdRain;
      _decisionDurationMinutes = 0;
      _decisionLitres = 0;
      _decisionWhy = _isHindi
          ? "72 घंटे में ${_rainForecastMm.toStringAsFixed(0)} मिमी बारिश की $_rainProbability72h% संभावना है। सिंचाई रोकी गई (Hold)। ~${(fieldAreaAcres * 3500).toInt()}L पानी बचाया।"
          : "Rain forecast ${_rainForecastMm.toStringAsFixed(0)}mm at $_rainProbability72h% probability within 72h. Irrigation held. Saved ~${(fieldAreaAcres * 3500).toInt()}L.";
      return;
    }

    if (averageMoisture >= 36.0) {
      _decisionStatus = DecisionStatus.skipOptimal;
      _decisionDurationMinutes = 0;
      _decisionLitres = 0;
      _decisionWhy = _isHindi
          ? "जड़ों में नमी पर्याप्त (${averageMoisture.toStringAsFixed(1)}%) है। अधिक पानी से खाद लीचिंग रोकने हेतु सिंचाई नहीं होगी।"
          : "Root-zone moisture is optimal (${averageMoisture.toStringAsFixed(1)}%). Skipping watering to prevent root drowning.";
      return;
    }

    _decisionStatus = DecisionStatus.irrigate;
    final depthNeededMm = ((35.0 - averageMoisture) / 100.0 * 300.0).clamp(
      0.0,
      300.0,
    );
    const litresPerMmAcre = 4046.8564224;
    const applicationEfficiency = 0.75;
    final grossLitres =
        depthNeededMm *
        fieldAreaAcres *
        litresPerMmAcre /
        applicationEfficiency;
    _decisionLitres = grossLitres.round();
    final flow = irrigationPlanningFlowLpm;
    if (!flow.isFinite || flow <= 0) {
      _decisionStatus = DecisionStatus.sensorUnavailable;
      _decisionDurationMinutes = 0;
      _decisionLitres = 0;
      _decisionWhy = _isHindi
          ? "योजना के लिए मान्य फ्लो दर सेट करें।"
          : "Configure a valid planning flow rate to estimate duration.";
      return;
    }
    _decisionDurationMinutes = computeIrrigationRuntimeMinutes(
      targetLitres: grossLitres,
      flowRateLpm: flow,
    );

    _decisionWhy = _isHindi
        ? "${currentField.name}: योजना का अनुमान $_decisionLitres लीटर, $decisionDurationMinutes मिनट (${flow.toStringAsFixed(1)} लीटर/मिनट)। मॉडल: 300 मिमी जड़ क्षेत्र, 35% नमी लक्ष्य, 75% दक्षता। वास्तविक प्रवाह/खेत के अनुसार कैलिब्रेशन ज़रूरी है; यह पंप आदेश नहीं।"
        : "${currentField.name}: Planning estimate ${_decisionLitres}L, $decisionDurationMinutes min at ${flow.toStringAsFixed(1)} L/min. Assumptions: 300mm root zone, 35% moisture target, 75% efficiency. Field/flow calibration is required; this is not a pump command.";
  }

  AgriMindState({
    http.Client? httpClient,
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences> Function()? preferencesProvider,
    DateTime Function()? clock,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _secureStorage = secureStorage ?? const FlutterSecureStorage(),
       _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance,
       _clock = clock ?? DateTime.now {
    _recalculateDecision();
    // Restoring settings never marks a device connected; a fresh authenticated
    // HTTPS handshake is required separately.
    restorePiConfiguration();
  }

  DateTime? _weatherUpdatedAt;

  @override
  void dispose() {
    _disposed = true;
    _faultTimer?.cancel();
    _piPollingTimer?.cancel();
    if (_ownsHttpClient) _httpClient.close();
    super.dispose();
  }
}
