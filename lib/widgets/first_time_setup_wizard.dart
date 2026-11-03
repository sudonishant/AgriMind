import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class FirstTimeSetupWizard extends StatefulWidget {
  final AgriMindState state;

  const FirstTimeSetupWizard({super.key, required this.state});

  @override
  State<FirstTimeSetupWizard> createState() => _FirstTimeSetupWizardState();
}

class _FirstTimeSetupWizardState extends State<FirstTimeSetupWizard> {
  late TextEditingController _khetNameCtrl;
  late TextEditingController _acresCtrl;
  late TextEditingController _farmerCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _locationCtrl;
  late TextEditingController _backendCtrl;
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _cropCtrl;
  late TextEditingController _soilCtrl;
  final GlobalKey<FormState> _profileFormKey = GlobalKey<FormState>();
  late bool _alertConsent;
  late bool _alertsEnabled;

  @override
  void initState() {
    super.initState();
    _alertConsent = widget.state.alertConsent;
    _alertsEnabled = widget.state.alertEnabled;
    _khetNameCtrl = TextEditingController(text: widget.state.currentField.name);
    _acresCtrl = TextEditingController(
      text: widget.state.fieldAreaAcres > 0
          ? widget.state.fieldAreaAcres.toStringAsFixed(1)
          : '',
    );
    _farmerCtrl = TextEditingController(text: widget.state.farmerName);
    _emailCtrl = TextEditingController(text: widget.state.alertRecipient);
    _locationCtrl = TextEditingController(text: widget.state.fieldLocation);
    _backendCtrl = TextEditingController(text: widget.state.piEndpoint);
    _apiKeyCtrl = TextEditingController();
    _cropCtrl = TextEditingController(text: widget.state.cropName);
    _soilCtrl = TextEditingController(text: widget.state.soilType);
  }

  @override
  void dispose() {
    _khetNameCtrl.dispose();
    _acresCtrl.dispose();
    _farmerCtrl.dispose();
    _emailCtrl.dispose();
    _locationCtrl.dispose();
    _backendCtrl.dispose();
    _apiKeyCtrl.dispose();
    _cropCtrl.dispose();
    _soilCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final isHi = s.isHindi;
    final step = s.setupWizardStep;

    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Container(
        color: Colors.black.withValues(alpha: 0.88),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                constraints: BoxConstraints(
                  maxWidth: 480,
                  maxHeight:
                      MediaQuery.of(context).size.height - keyboardInset - 48,
                ),
                decoration: AppTheme.glassBox(
                  color: AppTheme.surfaceDark,
                  borderColor: AppTheme.accentGreen,
                  glow: true,
                  radius: 28,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Header wraps when the phone is too narrow for both controls.
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Wrap(
                              children: [
                                Image.asset(
                                  'assets/images/agrimind_logo.png',
                                  width: 32,
                                  height: 32,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isHi
                                      ? "पहला सेटअप (SETUP)"
                                      : "FIRST-TIME SETUP",
                                  style: const TextStyle(
                                    color: AppTheme.accentGreen,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                            InkWell(
                              onTap: () => s.toggleLanguage(),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceCard,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: AppTheme.borderLight,
                                  ),
                                ),
                                child: Text(
                                  isHi ? "English" : "हिन्दी",
                                  style: const TextStyle(
                                    color: AppTheme.accentCyan,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 18),

                        // Wizard Steps Content
                        if (step == 0) ...[
                          _buildStep0(s, isHi),
                        ] else if (step == 1) ...[
                          _buildStep1(s, isHi),
                        ] else if (step == 2) ...[
                          _buildStep2(s, isHi),
                        ] else ...[
                          _buildStep3(s, isHi),
                        ],

                        const SizedBox(height: 22),

                        // Step dots and actions can occupy separate lines on compact screens.
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              children: List.generate(4, (i) {
                                final active = i == step;
                                return Container(
                                  margin: const EdgeInsets.only(right: 6),
                                  width: active ? 22 : 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? AppTheme.accentGreen
                                        : AppTheme.surfaceCardHigh,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                );
                              }),
                            ),
                            Row(
                              children: [
                                if (step > 0)
                                  TextButton(
                                    onPressed: () => s.previousSetupStep(),
                                    child: Text(
                                      isHi ? "पीछे" : "Back",
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: () async {
                                    if (step == 1) {
                                      if (!(_profileFormKey.currentState
                                              ?.validate() ??
                                          false)) {
                                        return;
                                      }
                                      s.setFarmerName(_farmerCtrl.text);
                                      s.setAlertRecipient(_emailCtrl.text);
                                      s.setFieldLocation(_locationCtrl.text);
                                      s.currentField.name =
                                          _khetNameCtrl.text.trim().isEmpty
                                          ? s.currentField.name
                                          : _khetNameCtrl.text.trim();
                                      s.setFieldAreaAcres(
                                        double.parse(_acresCtrl.text.trim()),
                                      );
                                      if (_cropCtrl.text.trim().isNotEmpty) {
                                        s.setCropName(_cropCtrl.text.trim());
                                      }
                                      if (_soilCtrl.text.trim().isNotEmpty) {
                                        s.setSoilType(_soilCtrl.text.trim());
                                      }
                                    }
                                    if (step == 3) {
                                      await _finishSetup(s, isHi);
                                    } else {
                                      s.nextSetupStep();
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.accentGreen,
                                    foregroundColor: Colors.black,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 10,
                                    ),
                                  ),
                                  child: Text(
                                    step == 3
                                        ? (isHi
                                              ? "खेत शुरू करें"
                                              : "Enter Farm")
                                        : (isHi ? "आगे बढ़ें" : "Next"),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStep0(AgriMindState s, bool isHi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isHi ? "AgriMind AI में आपका स्वागत है" : "Welcome to AgriMind AI",
          style: const TextStyle(
            color: AppTheme.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isHi
              ? "सिंचाई योजना खेत की जानकारी और उपलब्ध, ताज़ा सेंसर/मौसम डेटा पर निर्भर करती है।"
              : "Irrigation planning depends on your farm profile and available, current sensor/weather data.",
          style: const TextStyle(
            color: AppTheme.textSecondary,
            fontSize: 12,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.record_voice_over_rounded,
                color: AppTheme.accentGreen,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isHi
                      ? "मापे गए सेंसर और मौसम डेटा उपलब्ध होने पर ही सिंचाई मार्गदर्शन दिखेगा।"
                      : "Irrigation guidance depends on supported, current sensor and weather data being available.",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep1(AgriMindState s, bool isHi) {
    return Form(
      key: _profileFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "चरण 1: अपने खेत और फसल की जानकारी"
                : "Step 1: Farm & Crop Profile",
            style: const TextStyle(
              color: AppTheme.accentGreen,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _farmerCtrl,
            decoration: InputDecoration(
              labelText: isHi ? 'किसान का नाम' : 'Farmer name',
              filled: true,
            ),
            validator: (v) => (v ?? '').trim().isEmpty
                ? (isHi ? 'नाम आवश्यक है' : 'Name is required')
                : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: isHi
                  ? 'ईमेल (अलर्ट चालू करने पर आवश्यक)'
                  : 'Email address (optional unless alerts are enabled)',
              filled: true,
            ),
            validator: (_) => null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _khetNameCtrl,
            validator: (v) => (v ?? '').trim().isEmpty
                ? (isHi ? 'खेत का नाम आवश्यक है' : 'Field name is required')
                : null,
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              labelText: isHi
                  ? "खेत का नाम (उदा. Khet #1 मेन प्लॉट)"
                  : "Field Name",
              labelStyle: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
              ),
              filled: true,
              fillColor: AppTheme.surfaceCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _acresCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              labelText: isHi ? "कुल क्षेत्रफल (एकड़)" : "Total Area (Acres)",
              labelStyle: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
              ),
              filled: true,
              fillColor: AppTheme.surfaceCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            validator: (text) {
              final acres = double.tryParse((text ?? '').trim());
              if (acres == null || !acres.isFinite || acres <= 0) {
                return isHi
                    ? 'शून्य से अधिक वैध क्षेत्रफल दर्ज करें'
                    : 'Enter a finite area greater than zero';
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _cropCtrl,
            validator: (v) => (v ?? '').trim().isEmpty
                ? (isHi ? 'फसल आवश्यक है' : 'Crop is required')
                : null,
            decoration: InputDecoration(
              labelText: isHi ? 'फसल' : 'Crop',
              filled: true,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _soilCtrl,
            validator: (v) => (v ?? '').trim().isEmpty
                ? (isHi
                      ? 'मिट्टी का प्रकार आवश्यक है'
                      : 'Soil type is required')
                : null,
            decoration: InputDecoration(
              labelText: isHi ? 'मिट्टी का प्रकार' : 'Soil type',
              filled: true,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _finishSetup(AgriMindState s, bool isHi) async {
    final recipient = _emailCtrl.text.trim();
    s.setAlertConsent(_alertConsent);
    if (_alertsEnabled) {
      if (!AgriMindState.isValidAlertEmail(recipient) ||
          !s.setAlertRecipient(recipient)) {
        _showSetupError(
          isHi
              ? 'अलर्ट चालू करने के लिए वैध ईमेल आवश्यक है।'
              : 'A valid email is required to enable alerts.',
        );
        return;
      }
      if (!_alertConsent) {
        _showSetupError(
          isHi
              ? 'अलर्ट के लिए AI कैमरा सहमति आवश्यक है।'
              : 'Camera/AI consent is required to enable alerts.',
        );
        return;
      }
      if (!s.setAlertEnabled(true)) {
        _showSetupError(
          isHi ? 'अलर्ट सेटिंग जाँचें।' : 'Check the alert settings.',
        );
        return;
      }
      final configured = await s.configureAlertBackend(
        httpsUrl: _backendCtrl.text,
        apiKey: _apiKeyCtrl.text,
      );
      if (!configured) {
        _showSetupError(
          isHi
              ? 'अलर्ट के लिए सुरक्षित HTTPS URL और owner API credential आवश्यक हैं।'
              : 'Alerts require a valid HTTPS backend URL and owner API credential.',
        );
        return;
      }
      final saved = await s.saveAlertSettings();
      if (!saved) {
        _showSetupError(
          isHi
              ? 'बैकएंड ने अलर्ट सेटिंग सहेजने की पुष्टि नहीं की।'
              : 'The backend did not confirm saving the alert settings.',
        );
        return;
      }
    } else {
      s.setAlertRecipient('');
      s.setAlertEnabled(false);
      // Best-effort remote disable of any previously saved alert config. Email
      // and backend configuration are not required to finish with alerts off.
      if (s.hasApiCredentials) await s.saveAlertSettings();
    }
    s.nextSetupStep();
  }

  void _showSetupError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildStep2(AgriMindState s, bool isHi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isHi
              ? 'चरण 2: वैकल्पिक अलर्ट बैकएंड'
              : 'Step 2: Optional alerts backend',
          style: const TextStyle(
            color: AppTheme.accentCyan,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isHi
              ? 'ईमेल केवल मानव या पहचाने गए जानवर की पहचान अलर्ट के लिए है। फोन नंबर की आवश्यकता नहीं है। अलर्ट बंद हों तो ईमेल और बैकएंड वैकल्पिक हैं।'
              : 'Email is only for human or recognized-animal detection alerts. No phone number is needed. Email and backend are optional when alerts are off.',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 10),
        Material(
          color: AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            leading: const Icon(
              Icons.lock_outline_rounded,
              color: AppTheme.accentGreen,
            ),
            title: Text(
              isHi ? 'HTTPS के लिए क्या चाहिए?' : 'What do I need for HTTPS?',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            children: [
              Text(
                isHi
                    ? 'अलर्ट चालू करने के लिए public HTTPS backend और सुरक्षित database चाहिए। Hosting का HTTPS URL चलेगा; अपना domain वैकल्पिक है। APK खुद server नहीं चलाता। Gemini key और Gmail app password केवल backend पर रखें। नीचे केवल server URL और owner API credential डालें।'
                    : 'To enable alerts, use a running public HTTPS backend with durable storage. A host-provided HTTPS URL works; a custom domain is optional. This APK does not host a server. Keep the Gemini key and Gmail app password on the backend only. Enter only the server URL and owner API credential below.',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _backendCtrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: isHi
                ? 'HTTPS बैकएंड URL (अलर्ट के लिए)'
                : 'HTTPS backend URL (for alerts)',
            hintText: 'https://your-backend.example',
            filled: true,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _apiKeyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: isHi
                ? 'Owner API credential (अलर्ट के लिए)'
                : 'Owner API credential (for alerts)',
            helperText: isHi
                ? 'यह Gemini key या Gmail password नहीं है।'
                : 'Not a Gemini key or Gmail password.',
            filled: true,
          ),
        ),
      ],
    );
  }

  Widget _buildStep3(AgriMindState s, bool isHi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isHi ? "खेत की प्रोफ़ाइल दर्ज हुई" : "Farm profile recorded",
          style: const TextStyle(
            color: AppTheme.accentGreen,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isHi
              ? "खेत की प्रोफ़ाइल दर्ज है। लाइव सेंसर डेटा और हार्डवेयर कनेक्शन उपलब्ध/सत्यापित हों तभी उन पर भरोसा करें।"
              : "Your farm profile is saved. Sensor readings and hardware connectivity have not been verified; enter measurements manually or connect supported devices before relying on recommendations.",
          style: const TextStyle(
            color: AppTheme.textSecondary,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            value: _alertConsent,
            onChanged: (v) {
              setState(() => _alertConsent = v ?? false);
              s.setAlertConsent(v ?? false);
              if (v != true) {
                _alertsEnabled = false;
                s.setAlertEnabled(false);
              }
            },
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              isHi
                  ? 'AI कैमरा स्नैपशॉट अपलोड करने की सहमति'
                  : 'Consent to periodic camera snapshots being uploaded to AI',
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12),
            ),
            subtitle: Text(
              isHi
                  ? 'सहमति: समय-समय पर कैमरा स्नैपशॉट AI प्रदाता को भेजे जा सकते हैं; उपयोग शुल्क लग सकता है। हर जानवर/स्थिति पहचानने की गारंटी नहीं।'
                  : 'Consent: periodic camera snapshots may be uploaded to an AI provider and may incur usage charges. Detection is imperfect; not every animal or event can be identified.',
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 10,
              ),
            ),
          ),
        ),
        CheckboxListTile(
          value: _alertsEnabled,
          onChanged: _alertConsent
              ? (value) => setState(() => _alertsEnabled = value ?? false)
              : null,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            isHi
                ? 'मानव/पहचाने गए जानवर के ईमेल अलर्ट चालू करें'
                : 'Enable email alerts for humans or recognized animals',
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12),
          ),
          subtitle: Text(
            isHi
                ? 'इसके लिए वैध ईमेल, आपकी सहमति और बैकएंड पर सहेजी गई सेटिंग चाहिए।'
                : 'Requires a valid email, your consent, and backend-confirmed saved settings.',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
        ),
        Text(
          isHi
              ? 'ईमेल स्वामित्व सत्यापित नहीं होता; भेजना/इनबॉक्स डिलीवरी भी सुनिश्चित नहीं है।'
              : 'Email ownership is not verified; sending or inbox delivery is not guaranteed.',
          style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
        ),
      ],
    );
  }
}
