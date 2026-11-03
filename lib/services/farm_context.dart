import '../models/agrimind_state.dart';

/// Only sends measured, fresh moisture values; never sends bundled defaults.
String buildFarmAiContext(AgriMindState state) {
  final field = state.currentField;
  final source = state.currentFieldSensorDataSource;
  final sourceLower = source.toLowerCase();
  final hasReadings =
      state.currentFieldSensorDataFresh &&
      !state.currentFieldSensorDataSimulated &&
      !sourceLower.contains('sample') &&
      !sourceLower.contains('demo') &&
      !sourceLower.contains('synthetic');
  final moisture = hasReadings
      ? 'Moisture: ${state.averageMoisture}% (source: $source; user/installation supplied, not independently verified).'
      : 'Moisture: unavailable. No current non-simulated measurement is available. Ask for an actual measurement; never substitute a default value.';
  return 'Farmer-entered profile, not independently verified: '
      'field ${field.name}; area ${field.areaAcres} acres; crop ${field.cropName}; soil ${field.soilType}. '
      '$moisture '
      'Soil pH: unavailable as a verified measurement. '
      'Location: ${state.fieldLocation.isEmpty ? 'not provided' : state.fieldLocation}. '
      'Give cautious practical farming information, ask when uncertain, and never promise a diagnosis. '
      'The assistant cannot control pumps or equipment. Do not invent telemetry or claim a live feed.';
}
