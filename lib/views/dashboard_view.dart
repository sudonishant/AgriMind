import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';
import '../widgets/device_location_card.dart';
import '../widgets/tool_guided_input_sheet.dart';

class DashboardView extends StatelessWidget {
  const DashboardView({
    super.key,
    required this.state,
    required this.onTabChange,
  });

  final AgriMindState state;
  final ValueChanged<int> onTabChange;

  void _showAddKhetModal(BuildContext context, AgriMindState s, bool isHi) {
    final nameCtrl = TextEditingController(
      text: 'Khet #${s.fields.length + 1}',
    );
    final acresCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          top: 20,
          left: 20,
          right: 20,
        ),
        decoration: const BoxDecoration(
          color: AppTheme.surfaceDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isHi ? 'नया खेत जोड़ें' : 'Add a field',
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: isHi ? 'खेत का नाम' : 'Field name',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? (isHi ? 'नाम लिखें' : 'Enter a field name')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: acresCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: isHi ? 'क्षेत्रफल (एकड़)' : 'Area (acres)',
                  ),
                  validator: (value) {
                    final acres = double.tryParse((value ?? '').trim());
                    return acres == null || !acres.isFinite || acres <= 0
                        ? (isHi
                              ? 'शून्य से अधिक क्षेत्रफल दर्ज करें'
                              : 'Enter a finite area greater than zero')
                        : null;
                  },
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      s.addNewField(
                        name: nameCtrl.text.trim(),
                        areaAcres: double.parse(acresCtrl.text.trim()),
                        cropName: '',
                        soilType: '',
                        soilPh: 0,
                      );
                      Navigator.pop(context);
                    },
                    child: Text(isHi ? 'खेत जोड़ें' : 'Add field'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openGuidedMeasurement(
    BuildContext context,
    MeasurementTopic topic,
    AgriMindState s,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ToolGuidedInputSheet(
        topic: topic,
        state: s,
        onValueConfirmed: (value) {
          if (topic == MeasurementTopic.soilMoisture) {
            s.setSoilMoisture15cm(value);
          } else if (topic == MeasurementTopic.soilPh) {
            s.setSoilPh(value);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final isHi = s.isHindi;
    final readingSource = s.currentFieldSensorDataSource.toLowerCase();
    final readingsAreVerified =
        s.currentFieldSensorDataFresh &&
        !s.currentFieldSensorDataSimulated &&
        !readingSource.contains('sample') &&
        !readingSource.contains('demo') &&
        !readingSource.contains('synthetic');

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashboardHeading(isHindi: isHi),
          const SizedBox(height: 22),
          _buildFieldSelector(context, s, isHi),
          const SizedBox(height: 16),
          DeviceLocationCard(
            isHindi: isHi,
            onWeatherRequested: (latitude, longitude) async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(
                    isHi
                        ? 'क्या यह आपके खेत का स्थान है?'
                        : 'Is this your field location?',
                  ),
                  content: Text(
                    isHi
                        ? 'ये coordinates backend और weather provider को भेजे जाएँगे। यह मौसम आपके खेत के निर्णयों में इस्तेमाल होगा। केवल सही खेत का स्थान होने पर पुष्टि करें।'
                        : 'These coordinates will be sent to your backend and weather provider, and the forecast may inform field decisions. Confirm only if this is your field location.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(isHi ? 'नहीं' : 'Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(isHi ? 'हाँ, मेरा खेत' : 'Yes, my field'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || s.isWeatherLoading) return;
              await s.syncRealWeatherAndLocation(
                manualLat: latitude,
                manualLon: longitude,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    s.isWeatherDataFresh
                        ? (isHi
                              ? 'खेत का मौसम अपडेट हुआ'
                              : 'Field weather updated')
                        : (s.weatherError ??
                              (isHi
                                  ? 'मौसम उपलब्ध नहीं'
                                  : 'Weather unavailable')),
                  ),
                ),
              );
            },
            onLocationReceived: (latitude, longitude) async {
              // This only saves the opt-in device fix locally for later setup.
              // It does not start a weather request or act as farm coordinates.
              s.setFieldLocation(
                'Device fix: ${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}',
              );
            },
          ),
          const SizedBox(height: 16),
          _buildReadingsCard(context, s, isHi, readingsAreVerified),
          const SizedBox(height: 16),
          _buildControllerCard(s, isHi),
          if (s.isWeatherDataFresh) ...[
            const SizedBox(height: 16),
            _buildWeatherSummary(s, isHi),
          ],
          const SizedBox(height: 16),
          _buildSafetyLink(isHi),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildFieldSelector(BuildContext context, AgriMindState s, bool isHi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isHi ? 'खेत प्रोफ़ाइल' : 'FIELD PROFILE',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _showAddKhetModal(context, s, isHi),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(isHi ? 'नया खेत' : 'Add field'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: s.fields.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final field = s.fields[index];
              final selected = s.currentFieldIndex == index;
              return Semantics(
                button: true,
                selected: selected,
                child: InkWell(
                  onTap: () => s.switchField(index),
                  borderRadius: BorderRadius.circular(15),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppTheme.accentGreen.withValues(alpha: 0.13)
                          : AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: selected
                            ? AppTheme.accentGreen.withValues(alpha: 0.55)
                            : AppTheme.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.grass_rounded,
                          size: 16,
                          color: selected
                              ? AppTheme.accentGreen
                              : AppTheme.textMuted,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          field.areaAcres > 0
                              ? '${field.name} · ${field.areaAcres.toStringAsFixed(1)} ac'
                              : (isHi
                                    ? 'खेत की जानकारी भरें'
                                    : 'Complete field setup'),
                          style: TextStyle(
                            color: selected
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary,
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildReadingsCard(
    BuildContext context,
    AgriMindState s,
    bool isHi,
    bool readingsAreVerified,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.glassBox(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isHi ? 'मिट्टी की रीडिंग' : 'SOIL READINGS',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                readingsAreVerified
                    ? Icons.check_circle_outline_rounded
                    : Icons.sensors_off_rounded,
                color: readingsAreVerified
                    ? AppTheme.accentGreen
                    : AppTheme.accentYellow,
                size: 20,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            readingsAreVerified
                ? (isHi
                      ? 'हाल की दर्ज रीडिंग • ${s.currentFieldSensorDataSource} • स्वतंत्र सत्यापन नहीं'
                      : 'Recent reading • ${s.currentFieldSensorDataSource} • not independently verified')
                : (isHi
                      ? 'कोई ताज़ा सेंसर रीडिंग उपलब्ध नहीं। सिंचाई निर्णय के लिए नमूना डेटा इस्तेमाल नहीं हो रहा।'
                      : 'No fresh sensor reading available. Sample values are not used to recommend irrigation.'),
            style: TextStyle(
              color: readingsAreVerified
                  ? AppTheme.textSecondary
                  : AppTheme.accentYellow,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          if (readingsAreVerified) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _ReadingValue(
                    label: isHi
                        ? 'ऊपरी मिट्टी · 15 सेमी'
                        : 'Upper soil · 15 cm',
                    value: '${s.soilMoisture15cm.toStringAsFixed(0)}%',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ReadingValue(
                    label: isHi ? 'गहरी जड़ें · 30 सेमी' : 'Deep roots · 30 cm',
                    value: '${s.soilMoisture30cm.toStringAsFixed(0)}%',
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => _openGuidedMeasurement(
              context,
              MeasurementTopic.soilMoisture,
              s,
            ),
            icon: const Icon(Icons.edit_note_rounded),
            label: Text(isHi ? 'माप दर्ज करें' : 'Record a measurement'),
          ),
        ],
      ),
    );
  }

  Widget _buildControllerCard(AgriMindState s, bool isHi) {
    final connected = s.isPiConnected;
    final pumpText = !s.pumpStateIsKnown
        ? (isHi ? 'पंप स्थिति अज्ञात' : 'Pump state unknown')
        : s.isPumpRunning
        ? (isHi
              ? 'कंट्रोलर पंप चालू बताता है'
              : 'Controller reports pump running')
        : (isHi ? 'कंट्रोलर पंप बंद बताता है' : 'Controller reports pump off');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.glassBox(
        radius: 22,
        borderColor: connected
            ? AppTheme.accentGreen.withValues(alpha: 0.4)
            : AppTheme.borderSubtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.memory_rounded,
                color: connected ? AppTheme.accentGreen : AppTheme.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isHi ? 'खेत कंट्रोलर' : 'FIELD CONTROLLER',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _StatusTag(
                text: connected
                    ? (isHi ? 'जुड़ा' : 'CONNECTED')
                    : (isHi ? 'ऑफलाइन' : 'OFFLINE'),
                color: connected ? AppTheme.accentGreen : AppTheme.accentYellow,
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            connected
                ? pumpText
                : (isHi
                      ? 'कंट्रोलर से संपर्क नहीं है। पंप और सेंसर की स्थिति की पुष्टि नहीं हो सकती।'
                      : 'No controller connection. Pump and sensor status cannot be verified.'),
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          if (connected &&
              s.pumpStateIsKnown &&
              !s.physicalPumpOutputVerified) ...[
            const SizedBox(height: 8),
            Text(
              isHi
                  ? 'नोट: भौतिक आउटपुट की स्वतंत्र पुष्टि उपलब्ध नहीं है।'
                  : 'Physical output is not independently verified.',
              style: const TextStyle(
                color: AppTheme.accentYellow,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
          if (connected && s.piConnectionError != null) ...[
            const SizedBox(height: 8),
            Text(
              s.piConnectionError!,
              style: const TextStyle(
                color: AppTheme.accentYellow,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWeatherSummary(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.glassBox(radius: 22),
      child: Row(
        children: [
          const Icon(Icons.cloud_outlined, color: AppTheme.accentCyan),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isHi ? 'मौसम • ताज़ा डेटा' : 'WEATHER • RECENT DATA',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  '${s.weatherCity}, ${s.weatherRegion} · ${s.weatherSource}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${s.rainProbability72h}%',
            style: const TextStyle(
              color: AppTheme.accentCyan,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSafetyLink(bool isHi) {
    return InkWell(
      onTap: () => onTabChange(6),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: AppTheme.glassBox(radius: 18),
        child: Row(
          children: [
            const Icon(Icons.shield_outlined, color: AppTheme.accentGreen),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isHi ? 'सुरक्षा स्थिति' : 'Safety status',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    isHi
                        ? 'इंटरलॉक व सुरक्षा विवरण देखें'
                        : 'Review interlocks and safety details',
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 15,
              color: AppTheme.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardHeading extends StatelessWidget {
  const _DashboardHeading({required this.isHindi});

  final bool isHindi;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        isHindi ? 'खेत का सारांश' : 'FIELD OVERVIEW',
        style: const TextStyle(
          color: AppTheme.accentGreen,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.5,
        ),
      ),
      const SizedBox(height: 7),
      Text(
        isHindi
            ? 'साफ़ जानकारी। सोच-समझकर कार्रवाई।'
            : 'Clear information.\nConfident decisions.',
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 27,
          height: 1.08,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
      ),
    ],
  );
}

class _ReadingValue extends StatelessWidget {
  const _ReadingValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppTheme.surfaceDark,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppTheme.borderSubtle),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            color: AppTheme.accentGreen,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );
}
