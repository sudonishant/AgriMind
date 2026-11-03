import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';
import '../widgets/pi_live_video_player.dart';

class RaspberryPiHubView extends StatefulWidget {
  final AgriMindState state;

  const RaspberryPiHubView({super.key, required this.state});

  @override
  State<RaspberryPiHubView> createState() => _RaspberryPiHubViewState();
}

class _RaspberryPiHubViewState extends State<RaspberryPiHubView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _planningFlowController = TextEditingController();
  late final TextEditingController _alertRecipientController;
  bool _alertConsentLocal = false;
  bool _alertBusy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _ipController.text = widget.state.piEndpoint;
    _alertRecipientController = TextEditingController(
      text: widget.state.alertRecipient,
    );
    _alertConsentLocal = widget.state.alertConsent;
    final configuredFlow = widget.state.configuredPlanningFlowLpm;
    if (configuredFlow > 0) {
      _planningFlowController.text = configuredFlow.toString();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ipController.dispose();
    _apiKeyController.dispose();
    _planningFlowController.dispose();
    _alertRecipientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final isHi = s.isHindi;

    return Column(
      children: [
        // Top Raspberry Pi Header & Tab Bar
        _buildHeader(s, isHi),

        // Tab Views
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildWiringAndTelemetryTab(s, isHi),
              _buildCameraAndAnimalDetectionTab(s, isHi),
              _buildStrobeAndHornControlsTab(s, isHi),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.95),
        border: const Border(
          bottom: BorderSide(color: AppTheme.borderSubtle, width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFC51162).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFFF4081).withValues(alpha: 0.4),
                  ),
                ),
                child: const Icon(
                  Icons.memory_rounded,
                  color: Color(0xFFFF4081),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isHi
                                ? "रास्पबेरी पाई 5 सेंट्री हब"
                                : "Raspberry Pi 5 Sentry Hub",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: s.isPiConnected
                                ? AppTheme.accentGreen.withValues(alpha: 0.2)
                                : Colors.red.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: s.isPiConnected
                                  ? AppTheme.accentGreen
                                  : Colors.red,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: s.isPiConnected
                                      ? AppTheme.accentGreen
                                      : Colors.red,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                s.isPiConnected ? "API ONLINE" : "API OFFLINE",
                                style: TextStyle(
                                  color: s.isPiConnected
                                      ? AppTheme.accentGreen
                                      : Colors.red,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      "${s.piEndpoint.isEmpty ? 'HTTPS backend not configured' : s.piEndpoint} • ${s.piDeviceModel}",
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Quick Rescan Button (min 48dp touch target)
              SizedBox(
                height: 48,
                width: 48,
                child: IconButton(
                  onPressed: s.isPiScanning
                      ? null
                      : () => s.scanAndConnectPi(
                          url: _ipController.text.trim().isEmpty
                              ? s.piEndpoint
                              : _ipController.text.trim(),
                          bearerToken: _apiKeyController.text.trim().isEmpty
                              ? null
                              : _apiKeyController.text.trim(),
                        ),
                  icon: s.isPiScanning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.accentGreen,
                          ),
                        )
                      : const Icon(
                          Icons.sync_rounded,
                          color: AppTheme.accentGreen,
                          size: 22,
                        ),
                  tooltip: isHi ? "पुनः स्कैन करें" : "Rescan Pi",
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Custom Styled Mobile Tabs (48dp height minimum for touch)
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: AppTheme.bgDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: AppTheme.accentGreen.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTheme.accentGreen.withValues(alpha: 0.6),
                ),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: AppTheme.accentGreen,
              unselectedLabelColor: AppTheme.textMuted,
              labelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              tabs: [
                Tab(
                  iconMargin: EdgeInsets.zero,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.hub_outlined, size: 15),
                        const SizedBox(width: 4),
                        Text(isHi ? "वायरिंग" : "Wiring"),
                      ],
                    ),
                  ),
                ),
                Tab(
                  iconMargin: EdgeInsets.zero,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.videocam_outlined, size: 15),
                        const SizedBox(width: 4),
                        Text(isHi ? "कैमरा" : "Camera"),
                      ],
                    ),
                  ),
                ),
                Tab(
                  iconMargin: EdgeInsets.zero,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lightbulb_outline_rounded, size: 15),
                        const SizedBox(width: 4),
                        Text(isHi ? "स्ट्रॉब" : "Strobe"),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _persistAlertPreferences(AgriMindState s, bool isHi) async {
    if (!mounted) return;
    setState(() => _alertBusy = true);
    final synced = await s.saveAlertSettings();
    if (!mounted) return;
    setState(() => _alertBusy = false);
    if (!synced) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isHi ? 'सेटिंग्स स्थानीय रूप से सहेजी गईं; सर्वर सिंक लंबित है।' : 'Saved locally; server confirmation is pending. Alerts may remain active on the backend.',
          ),
        ),
      );
    }
  }

  Widget _buildAlertSettingsCard(AgriMindState s, bool isHi) {
    final green = AppTheme.accentGreen;
    final recipientMatches =
        _alertRecipientController.text.trim().toLowerCase() ==
        s.alertRecipient.trim().toLowerCase();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi ? 'ईमेल अलर्ट सेटिंग्स' : 'Email alerts',
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isHi
                ? 'मानव या किसी भी पहचाने गए जानवर के लिए; सीमित सूची नहीं। पहचान पूर्ण नहीं है।'
                : 'For humans or any animal the configured model recognizes (not a fixed species list). Detection is imperfect; no alert is guaranteed for every event.',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _alertRecipientController,
            keyboardType: TextInputType.emailAddress,
            maxLength: 254,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: isHi
                  ? 'एक ईमेल प्राप्तकर्ता'
                  : 'Single email recipient',
              counterText: '',
              filled: true,
            ),
          ),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              value: _alertConsentLocal,
              onChanged: _alertBusy || !recipientMatches
                  ? null
                  : (value) async {
                      final consent = value ?? false;
                      setState(() => _alertConsentLocal = consent);
                      s.setAlertConsent(consent);
                      await _persistAlertPreferences(s, isHi);
                    },
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                isHi ? 'समय-समय पर AI कैमरा स्नैपशॉट की सहमति' : 'I consent to periodic camera snapshots being uploaded to an AI provider',
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 11,
                ),
              ),
              subtitle: Text(
                isHi ? 'AI सेवा उपयोग शुल्क लगा सकती है।' : 'AI-provider usage charges may apply. Consent can be withdrawn here.',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 10,
                ),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              value: s.alertEnabled,
              onChanged:
                  _alertBusy ||
                      !recipientMatches ||
                      (s.alertEnabled == false && !s.alertConsent)
                  ? null
                  : (value) async {
                      if (value == true && !s.alertConsent) return;
                      if (!s.setAlertEnabled(value ?? false)) return;
                      await _persistAlertPreferences(s, isHi);
                    },
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                isHi ? 'ईमेल अलर्ट चालू' : 'Enable email alerts',
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 11,
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _alertBusy
                    ? null
                    : () async {
                        final recipient = _alertRecipientController.text.trim();
                        final changed = !recipientMatches;
                        if ((recipient.isNotEmpty || s.alertEnabled) &&
                            !AgriMindState.isValidAlertEmail(recipient)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isHi ? 'अलर्ट चालू हों तो वैध ईमेल आवश्यक है।' : 'A valid email is required while alerts are enabled.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (changed && s.alertEnabled) {
                          // A new destination is never silently opted in.
                          s.setAlertEnabled(false);
                        }
                        if (!s.setAlertRecipient(recipient)) return;
                        setState(() => _alertBusy = true);
                        final synced = await s.saveAlertSettings();
                        if (mounted) {
                          setState(() => _alertBusy = false);
                          if (!synced) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isHi
                                      ? 'स्थानीय रूप से सहेजा; सर्वर पुष्टि लंबित है।'
                                      : 'Saved locally; backend confirmation is pending.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                icon: const Icon(Icons.save_outlined),
                label: Text(isHi ? 'सहेजें / सिंक' : 'Save / sync'),
              ),
              OutlinedButton.icon(
                onPressed:
                    _alertBusy ||
                        !s.hasApiCredentials ||
                        !recipientMatches ||
                        !s.alertEnabled ||
                        !s.alertReady
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(isHi ? 'अभी जाँचें?' : 'Check now?'),
                            content: Text(
                              isHi
                                  ? 'यह वास्तविक स्नैपशॉट ले सकता है और ${s.alertRecipient} पर वास्तविक ईमेल भेज सकता है। AI सेवा की सीमाएँ और डेटा-उपयोग शर्तें लागू होती हैं।'
                                  : 'This may take a real camera snapshot and send a real email to ${s.alertRecipient}. AI-provider quotas and data-use terms apply.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text(isHi ? 'रद्द करें' : 'Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: Text(isHi ? 'अभी जाँचें' : 'Check now'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true || !mounted) return;
                        if (_alertRecipientController.text
                                .trim()
                                .toLowerCase() !=
                            s.alertRecipient.trim().toLowerCase()) {
                          return;
                        }
                        setState(() => _alertBusy = true);
                        await s.checkAlertsNow();
                        if (mounted) setState(() => _alertBusy = false);
                      },
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(isHi ? 'अभी जाँचें' : 'Check now'),
              ),
            ],
          ),
          if (!recipientMatches)
            Text(
              isHi
                  ? 'सहेजा प्राप्तकर्ता: ${s.alertRecipient} — बदलने पर पहले सहेजें / सिंक करें।'
                  : 'Saved recipient: ${s.alertRecipient}. Save / sync a changed address before using its alert controls.',
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 10),
            ),
          const SizedBox(height: 6),
          Text(
            '${isHi ? 'स्थिति' : 'Status'}: ${s.alertStatus}',
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 11),
          ),
          Text(
            '${isHi ? 'निगरानी' : 'Monitor'}: ${s.alertMonitorActive ? (isHi ? 'सक्रिय' : 'active') : (isHi ? 'निष्क्रिय' : 'inactive')} · ${isHi ? 'तैयार' : 'ready'}: ${s.alertReady ? 'yes' : 'no'}',
            style: TextStyle(
              color: s.alertReady ? green : Colors.orangeAccent,
              fontSize: 11,
            ),
          ),
          Text(
            '${isHi ? 'अंतिम सिंक' : 'Last sync'}: ${s.alertEmailSyncStatus}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
          if (s.alertLastError != null)
            Text(
              '${isHi ? 'त्रुटि' : 'Error'}: ${s.alertLastError}',
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 10),
            ),
          Text(
            '${isHi ? 'अंतिम पहचान' : 'Last detection'}: ${s.alertLastDetectionAt ?? '—'} · ${isHi ? 'अंतिम ईमेल' : 'last email'}: ${s.alertLastEmailAt ?? '—'}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
          if (!s.isPiConnected)
            Text(
              isHi
                  ? 'बैकएंड उपलब्ध नहीं; सेटिंग्स सेव करने पर स्थानीय रूप से रहेंगी और कनेक्शन पर सिंक होंगी।'
                  : 'Backend unavailable. Saving keeps these preferences locally for later sync; no email has been sent.',
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 10),
            ),
          if (s.alertStatus.toLowerCase().contains('smtp') ||
              s.alertStatus.toLowerCase().contains('camera') ||
              !s.alertReady)
            Text(
              isHi
                  ? 'SMTP, AI प्रदाता या कैमरा अनुपलब्ध होने पर स्थिति सर्वर पर निर्भर है; ईमेल भेजे जाने का दावा नहीं है।'
                  : 'If SMTP, vision provider or camera is unavailable, the server reports not-ready; saved settings do not mean an email was sent.',
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 10,
              ),
            ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: HARDWARE WIRING & TELEMETRY
  // ===========================================================================
  Widget _buildWiringAndTelemetryTab(AgriMindState s, bool isHi) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
      children: [
        _buildAlertSettingsCard(s, isHi),
        const SizedBox(height: 12),
        // Pi 5 Live Hardware Specs Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.dns_rounded,
                          color: AppTheme.accentCyan,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isHi
                                ? "रास्पबेरी पाई 5 टेलीमेट्री"
                                : "Raspberry Pi 5 Live Telemetry",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.accentCyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "${s.piPingMs}ms Ping Latency",
                      style: const TextStyle(
                        color: AppTheme.accentCyan,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _buildMetricTile(
                    title: isHi ? "सीपीयू तापमान" : "CPU Temp",
                    value: s.isPiConnected
                        ? "${s.piCpuTemp.toStringAsFixed(1)}°C"
                        : "—",
                    icon: Icons.thermostat_rounded,
                    color: s.piCpuTemp > 65
                        ? Colors.orange
                        : AppTheme.accentGreen,
                  ),
                  const SizedBox(width: 8),
                  _buildMetricTile(
                    title: isHi ? "रैम स्थिति" : "RAM (Free)",
                    value: "Unavailable",
                    icon: Icons.memory_rounded,
                    color: AppTheme.accentCyan,
                  ),
                  const SizedBox(width: 8),
                  _buildMetricTile(
                    title: isHi ? "कैमरा पोर्ट" : "Camera",
                    value: "Not verified",
                    icon: Icons.camera_alt_outlined,
                    color: const Color(0xFFFFB300),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // IP Config Bar (Min 48dp touchable)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.bgDark,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.wifi_tethering,
                            color: AppTheme.textMuted,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _ipController,
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontSize: 13,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                hintText: "https://your-secure-backend.example",
                                hintStyle: TextStyle(color: AppTheme.textMuted),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: s.isPiScanning
                          ? null
                          : () => s.scanAndConnectPi(
                              url: _ipController.text.trim().isEmpty
                                  ? s.piEndpoint
                                  : _ipController.text.trim(),
                              bearerToken: _apiKeyController.text.trim().isEmpty
                                  ? null
                                  : _apiKeyController.text.trim(),
                            ),
                      icon: const Icon(Icons.link, size: 16),
                      label: Text(isHi ? "कनेक्ट" : "Connect"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.accentGreen,
                        foregroundColor: Colors.black,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _apiKeyController,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  prefixIcon: const Icon(
                    Icons.key,
                    color: AppTheme.textMuted,
                    size: 18,
                  ),
                  hintText: isHi
                      ? 'बैकएंड API कुंजी'
                      : 'Backend API key (stored securely)',
                  hintStyle: const TextStyle(color: AppTheme.textMuted),
                  filled: true,
                  fillColor: AppTheme.bgDark,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                ),
              ),
              if (s.isPiConnected) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: s.isSimulationMode
                        ? Colors.amber.withValues(alpha: 0.12)
                        : AppTheme.accentCyan.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    s.isSimulationMode
                        ? 'SIMULATION MODE • pump state is simulated; physical output is not verified.'
                        : 'Backend hardware mode • physical output remains unverified by the API.',
                    style: const TextStyle(
                      color: AppTheme.accentYellow,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (s.piConnectionError != null) ...[
                const SizedBox(height: 6),
                Text(
                  s.piConnectionError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 10),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 3D Hardware Wiring Diagram Card
        Container(
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.alt_route_rounded,
                            color: AppTheme.accentGreen,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isHi
                                  ? "3D हार्डवेयर वायरिंग गाइड (Schematic)"
                                  : "3D Hardware Wiring Diagram",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.accentGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        "12V RELAY + PI 5",
                        style: TextStyle(
                          color: AppTheme.accentGreen,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Visual 3D Diagram Image
              ClipRRect(
                child: Image.asset(
                  'assets/images/pi_hardware_wiring.jpg',
                  width: double.infinity,
                  height: 210,
                  fit: BoxFit.cover,
                  errorBuilder: (ctx, err, stack) => Container(
                    height: 200,
                    color: AppTheme.bgDark,
                    child: const Center(
                      child: Icon(
                        Icons.memory,
                        size: 48,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ),
                ),
              ),

              // Step-by-Step Pin Connections
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isHi
                          ? "पिन कनेक्शन विवरण (Pinout Setup):"
                          : "Pinout & Relay Setup:",
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildPinoutRow(
                      pin: "Pin 12 (GPIO 18)",
                      label: isHi
                          ? "स्ट्रॉब लाइट रिले (Relay IN1)"
                          : "Strobe Light Relay (IN1)",
                      desc: isHi
                          ? "12V आउटडोर फ्लैशर एलईडी से जुड़ा है"
                          : "Triggers 12V High-Power LED Flasher",
                      badgeColor: Colors.amber,
                    ),
                    const SizedBox(height: 8),
                    _buildPinoutRow(
                      pin: "Pin 11 (GPIO 17)",
                      label: isHi
                          ? "अल्ट्रासोनिक हॉर्न रिले (Relay IN2)"
                          : "Ultrasonic Horn Relay (IN2)",
                      desc: isHi
                          ? "120dB सुरक्षित ध्वनिक ट्रांसड्यूसर"
                          : "Triggers 120dB Acoustic Deterrent",
                      badgeColor: AppTheme.accentCyan,
                    ),
                    const SizedBox(height: 8),
                    _buildPinoutRow(
                      pin: "Pin 02 / 04 (5V) & Pin 06 (GND)",
                      label: isHi
                          ? "रिले मॉड्यूल पावर (VCC & GND)"
                          : "Relay Module Power (VCC / GND)",
                      desc: isHi
                          ? "पाई 5 के 5V और ग्राउंड पिन से जोड़ें"
                          : "5V logic rail power for relay board",
                      badgeColor: Colors.orange,
                    ),
                    const SizedBox(height: 8),
                    _buildPinoutRow(
                      pin: "12V 2A DC Adapter",
                      label: isHi
                          ? "स्ट्रॉब व हॉर्न हेतु बाहरी पावर"
                          : "External 12V Power Supply",
                      desc: isHi
                          ? "रिले के COM/NO पोर्ट के माध्यम से 12V लोड"
                          : "Feeds common terminal of relay channels",
                      badgeColor: AppTheme.accentGreen,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Safety Guarantee Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF1B5E20).withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppTheme.accentGreen.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.verified_user_rounded,
                color: AppTheme.accentGreen,
                size: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isHi
                          ? "हार्डवेयर सत्यापित नहीं"
                          : "Hardware status is unverified",
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isHi
                          ? "यह केवल वायरिंग संदर्भ है; वास्तविक उपकरण, आउटपुट या सुरक्षा परिणाम इस ऐप द्वारा सत्यापित नहीं हैं।"
                          : "Reference wiring only. This app does not verify connected devices, outputs, or deterrence outcomes.",
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 2: NIGHT VISION CAMERA & ANIMAL CLASSIFIER
  // ===========================================================================
  Widget _buildCameraAndAnimalDetectionTab(AgriMindState s, bool isHi) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
      children: [
        // Live Camera Video Player (Stream from Pi 5)
        PiLiveVideoPlayer(state: s, isHindi: isHi),

        const SizedBox(height: 14),

        // Classification Summary Card
        Container(
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderLight),
          ),
          child:
              // Classification Summary Footer
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isHi
                              ? "अंतिम पहचान (Last Detected)"
                              : "Latest Detection",
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.piLastDetectedAnimal,
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          isHi ? "समय (Time)" : "Timestamp",
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.piDetectionTime,
                          style: const TextStyle(
                            color: AppTheme.accentCyan,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ),

        const SizedBox(height: 16),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: STROBE LIGHT & ACOUSTIC HORN CONTROLS
  // ===========================================================================
  Widget _buildStrobeAndHornControlsTab(AgriMindState s, bool isHi) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
      children: [
        // Master Strobe Light Control Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: s.isPiStrobeOn
                  ? Colors.amber.withValues(alpha: 0.6)
                  : AppTheme.borderLight,
              width: s.isPiStrobeOn ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: s.isPiStrobeOn
                              ? Colors.amber.withValues(alpha: 0.2)
                              : AppTheme.bgDark,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lightbulb_rounded,
                          color: s.isPiStrobeOn
                              ? Colors.amberAccent
                              : AppTheme.textMuted,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isHi
                                ? "12V आउटडोर स्ट्रॉब लाइट"
                                : "12V Outdoor Strobe Spotlight",
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "GPIO 18 • Relay CH1 • 20W LED",
                            style: TextStyle(
                              color: s.isPiStrobeOn
                                  ? Colors.amberAccent
                                  : AppTheme.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  // Master Switch (Min 48dp target)
                  Switch(
                    value: s.isPiStrobeOn,
                    activeThumbColor: Colors.amberAccent,
                    activeTrackColor: Colors.amber.withValues(alpha: 0.4),
                    onChanged: (val) => s.togglePiStrobe(forceValue: val),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(color: AppTheme.borderSubtle, height: 1),
              const SizedBox(height: 14),

              // Strobe Mode Selector (Automatic vs Burst vs Manual)
              Text(
                isHi ? "फ्लैशिंग मोड (Operation Mode):" : "Operation Mode:",
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),

              // Segmented Buttons (48dp height for mobile touch ergonomics)
              Row(
                children: [
                  _buildModeButton(
                    s: s,
                    modeId: "AUTOMATIC",
                    label: isHi ? "ऑटोमैटिक" : "Automatic",
                    subtitle: isHi ? "रात में एक्टिव" : "Night Interlock",
                    isSelected: s.piStrobeMode == "AUTOMATIC",
                  ),
                  const SizedBox(width: 8),
                  _buildModeButton(
                    s: s,
                    modeId: "STROBE_BURST",
                    label: isHi ? "स्ट्रॉब बर्स्ट" : "Strobe Burst",
                    subtitle: "12Hz Flash",
                    isSelected: s.piStrobeMode == "STROBE_BURST",
                  ),
                  const SizedBox(width: 8),
                  _buildModeButton(
                    s: s,
                    modeId: "MANUAL",
                    label: isHi ? "मैन्युअल" : "Manual",
                    subtitle: isHi ? "स्थिर प्रकाश" : "Constant On",
                    isSelected: s.piStrobeMode == "MANUAL",
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Ultrasonic Acoustic Horn Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: s.isPiHornOn
                  ? AppTheme.accentCyan.withValues(alpha: 0.6)
                  : AppTheme.borderLight,
              width: s.isPiHornOn ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: s.isPiHornOn
                              ? AppTheme.accentCyan.withValues(alpha: 0.2)
                              : AppTheme.bgDark,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.volume_up_rounded,
                          color: s.isPiHornOn
                              ? AppTheme.accentCyan
                              : AppTheme.textMuted,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isHi
                                ? "हॉर्न (API उपलब्ध नहीं)"
                                : "Horn (API unavailable)",
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Horn control disabled — backend route unavailable",
                            style: TextStyle(
                              color: s.isPiHornOn
                                  ? AppTheme.accentCyan
                                  : AppTheme.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Switch(
                    value: s.isPiHornOn,
                    activeThumbColor: AppTheme.accentCyan,
                    activeTrackColor: AppTheme.accentCyan.withValues(
                      alpha: 0.4,
                    ),
                    onChanged: (val) => s.togglePiHorn(forceValue: val),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                isHi
                    ? "बैकएंड अनुबंध में हॉर्न नियंत्रण उपलब्ध नहीं है। स्विच कोई हार्डवेयर कार्रवाई नहीं करता।"
                    : "Horn control is disabled because the backend contract has no horn route; no hardware command can be issued.",
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Helper widget for mode buttons
  Widget _buildModeButton({
    required AgriMindState s,
    required String modeId,
    required String label,
    required String subtitle,
    required bool isSelected,
  }) {
    return Expanded(
      child: InkWell(
        onTap: () => s.setPiStrobeMode(modeId),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.amber.withValues(alpha: 0.18)
                : AppTheme.bgDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? Colors.amber : AppTheme.borderSubtle,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.amberAccent : AppTheme.textPrimary,
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: isSelected
                      ? Colors.amberAccent.withValues(alpha: 0.8)
                      : AppTheme.textMuted,
                  fontSize: 9,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.bgDark,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 10),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPinoutRow({
    required String pin,
    required String label,
    required String desc,
    required Color badgeColor,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.46),
            child: Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: badgeColor.withValues(alpha: 0.5),
                  width: 0.8,
                ),
              ),
              child: Text(
                pin,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                softWrap: true,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                Text(
                  desc,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
