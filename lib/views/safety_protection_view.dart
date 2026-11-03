import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';

class SafetyProtectionView extends StatefulWidget {
  final AgriMindState state;
  const SafetyProtectionView({super.key, required this.state});

  @override
  State<SafetyProtectionView> createState() => _SafetyProtectionViewState();
}

class _SafetyProtectionViewState extends State<SafetyProtectionView> {
  bool _resetting = false;

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _confirmSafeReset() async {
    final s = widget.state;
    final hi = s.isHindi;
    var checked = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => AlertDialog(
          title: Text(hi ? 'सुरक्षा लॉक रीसेट' : 'Reset safety latch'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                hi
                    ? 'मौके पर पंप, पाइप और विद्युत सुरक्षा जांचें। रीसेट के लिए ताज़ा हार्डवेयर सेंसर स्थिति और backend अनुमति आवश्यक है। ऐप भौतिक आउटपुट सत्यापित नहीं करता।'
                    : 'Inspect the pump, line and electrical protection on site. Reset requires fresh hardware sensor status and backend authorization. The app cannot verify physical output.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: checked,
                onChanged: (value) => update(() => checked = value ?? false),
                title: Text(
                  hi ? 'मैंने मौके पर उपकरण सुरक्षित जांचा है' : 'I inspected the equipment on site and confirmed it is safe',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(hi ? 'रद्द' : 'Cancel'),
            ),
            FilledButton(
              onPressed: checked
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: Text(hi ? 'रीसेट' : 'Reset'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _resetting = true);
    final ok = await s.resetFault(hardwareConfirmedSafe: true);
    if (!mounted) return;
    setState(() => _resetting = false);
    _message(
      ok
          ? (hi
                ? 'Backend लॉक रीसेट हुआ; पंप शुरू नहीं हुआ। भौतिक आउटपुट सत्यापित नहीं है।'
                : 'Backend latch reset; no pump start was sent. Physical output is unverified.')
          : (hi
                ? 'रीसेट अस्वीकृत। हार्डवेयर कनेक्शन, ताज़ा सुरक्षित सेंसर डेटा और backend प्राधिकरण जांचें।'
                : 'Reset refused. Check hardware connection, fresh safe sensor data and backend authorization.'),
    );
  }

  Widget _card({
    required String title,
    required Widget child,
    Color color = AppTheme.accentCyan,
  }) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: AppTheme.glassBox(
      color: AppTheme.surfaceCard,
      borderColor: color.withValues(alpha: 0.35),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final hi = s.isHindi;
    final connected = s.isPiConnected;
    final hardware = connected && !s.isSimulationMode;
    final pumpKnown = hardware && s.pumpStateKnown && !s.pumpStateIsSimulated;
    final measured =
        hardware && s.safetyTelemetryFresh && s.hardwareSensorDataFresh;
    final pumpStatus = !connected
        ? (hi ? 'कनेक्ट नहीं' : 'Not connected')
        : !pumpKnown
        ? (hi ? 'अज्ञात' : 'Unknown')
        : (hi
              ? 'कंट्रोलर: ${s.isPumpRunning ? "चालू" : "बंद"} • भौतिक आउटपुट अप्रमाणित'
              : 'Controller: ${s.isPumpRunning ? "ON" : "OFF"} • physical output unverified');
    final readings = measured
        ? '${s.flowRateLpm > 0 ? '${s.flowRateLpm.toStringAsFixed(1)} L/min' : '-- L/min'}  •  ${s.pressureBar.toStringAsFixed(1)} bar\n${s.motorCurrentAmps.toStringAsFixed(1)} A  •  ${s.supplyVoltage.toStringAsFixed(0)} V'
        : (connected && s.isSimulationMode
              ? (hi
                    ? 'सिमुलेटेड स्रोत • हार्डवेयर माप उपलब्ध नहीं'
                    : 'Simulated source • hardware measurements unavailable')
              : (hi ? '-- / कनेक्ट नहीं' : '-- / not connected'));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hi ? 'सुरक्षा स्थिति' : 'Safety status',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          _card(
            title: hi ? 'पंप स्थिति' : 'Pump status',
            color: s.hasTripped ? AppTheme.accentRed : AppTheme.accentYellow,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pumpStatus),
                const SizedBox(height: 8),
                Text(
                  s.hasTripped
                      ? (hi ? 'सुरक्षा लॉक सक्रिय' : 'Safety latch active')
                      : (hi
                            ? 'सुरक्षा लॉक की स्थिति: कोई ट्रिप रिपोर्ट नहीं'
                            : 'Safety latch: no trip reported'),
                ),
                if (s.hasTripped && hardware) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _resetting ? null : _confirmSafeReset,
                    icon: const Icon(Icons.restart_alt),
                    label: Text(
                      _resetting
                          ? (hi ? 'जांच…' : 'Checking…')
                          : (hi ? 'निरीक्षण कर रीसेट…' : 'Inspect & reset…'),
                    ),
                  ),
                ],
                if (s.hasTripped && !hardware) ...[
                  const SizedBox(height: 8),
                  Text(
                    hi ? 'रीसेट के लिए वास्तविक हार्डवेयर कनेक्शन आवश्यक है।' : 'A connected hardware controller is required to reset.',
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  hi
                      ? 'लॉक न होना सुरक्षित हार्डवेयर का प्रमाण नहीं है। रीसेट पंप शुरू नहीं करता।'
                      : 'No latch is not proof of safe hardware. Reset never starts the pump.',
                ),
              ],
            ),
          ),
          _card(
            title: hi ? 'सुरक्षा सेंसर' : 'Safety sensors',
            child: Text(readings),
          ),
          _card(
            title: hi ? 'महत्वपूर्ण' : 'Important',
            color: AppTheme.accentRed,
            child: Text(
              hi
                  ? 'यह स्थिति controller/backend की रिपोर्ट है; भौतिक पंप बंद होना या विद्युत अलगाव सत्यापित नहीं। स्वतंत्र emergency stop और hardware interlock रखें।'
                  : 'This is controller/backend status; physical pump shutdown and electrical isolation are not verified. Maintain independent emergency stops and hardware interlocks.',
            ),
          ),
        ],
      ),
    );
  }
}
