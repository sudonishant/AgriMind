import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'controllers/farm_profile_controller.dart';
import 'controllers/pi_controller.dart';
import 'ai_advisor_screen.dart';
import 'bluetooth_speaker_screen.dart';
import 'cloud_sync_screen.dart';
import 'local_feature_screens.dart';
import 'safety_history_screen.dart';
import 'services/weather_service.dart';
import 'whatsapp_control_screen.dart';

const _green = Color(0xFF173D30);
const _lime = Color(0xFFB9E769);
const _pale = Color(0xFFF4F7F1);
const _ink = Color(0xFF20372E);
const _muted = Color(0xFF6A786F);
const _line = Color(0xFFE4EAE2);

class FarmScreen extends StatelessWidget {
  const FarmScreen({
    required this.controller,
    required this.profile,
    required this.onSetup,
    required this.onPump,
    super.key,
  });

  final PiController controller;
  final FarmProfileController profile;
  final VoidCallback onSetup;
  final VoidCallback onPump;

  Future<void> _edit(BuildContext context) async {
    final value = await showDialog<FarmProfile>(
      context: context,
      builder: (_) => _FarmProfileEditor(initial: profile.profile),
    );
    if (value == null) return;
    try {
      await profile.save(value);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Farm profile saved on this phone.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(error.toString().replaceFirst('FormatException: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    final fresh = controller.connected && data?.hasFreshTimestamp == true;
    final farm = profile.profile;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _FeatureHeader(
          title: 'My farm',
          subtitle: 'Your fields and soil readings',
          onSetup: onSetup,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [_green, Color(0xFF2D5D3F)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Expanded(
                        child: Text('Farm details',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800)),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Edit farm profile',
                        onPressed: () => _edit(context),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ]),
                    const SizedBox(height: 9),
                    Text(
                      farm.isConfigured
                          ? (farm.name.isEmpty ? 'Your farm' : farm.name)
                          : 'Set up your farm',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (farm.crop.isNotEmpty) farm.crop,
                        if (farm.areaAcres.isNotEmpty)
                          '${farm.areaAcres} acres',
                        if (farm.location.isNotEmpty) farm.location,
                      ].join('  ·  ').isEmpty
                          ? 'Add your crop, field size and village or city to see useful farm information.'
                          : [
                              if (farm.crop.isNotEmpty) farm.crop,
                              if (farm.areaAcres.isNotEmpty)
                                '${farm.areaAcres} acres',
                              if (farm.location.isNotEmpty) farm.location,
                            ].join('  ·  '),
                      style: const TextStyle(
                          color: Color(0xFFE1EBDD), height: 1.4, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 17),
              const _FeatureSectionTitle('Soil readings'),
              const SizedBox(height: 9),
              Row(children: [
                Expanded(
                  child: _FieldMetric(
                    icon: Icons.water_drop_outlined,
                    title: 'Soil • 15 cm',
                    value: _reading(data?.soilMoisture15cm, fresh),
                    caption: fresh && data?.soilMoisture15cm != null
                        ? 'Controller reading'
                        : 'No recent reading',
                    color: const Color(0xFF4F91A8),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: _FieldMetric(
                    icon: Icons.grass_outlined,
                    title: 'Soil • 30 cm',
                    value: _reading(data?.soilMoisture30cm, fresh),
                    caption: fresh && data?.soilMoisture30cm != null
                        ? 'Controller reading'
                        : 'No recent reading',
                    color: const Color(0xFF668A44),
                  ),
                ),
              ]),
              const SizedBox(height: 15),
              if (!controller.connected)
                _NoticeBox(
                  icon: Icons.router_outlined,
                  text:
                      'Connect your farm controller to see soil readings. The app does not fill in missing values.',
                  warning: true,
                )
              else if (data == null ||
                  !fresh ||
                  (data.soilMoisture15cm == null &&
                      data.soilMoisture30cm == null))
                _NoticeBox(
                  icon: Icons.info_outline,
                  text:
                      'There is no recent soil reading. Do not base watering decisions on missing or old readings.',
                )
              else
                _NoticeBox(
                  icon: Icons.check_circle_outline,
                  text:
                      'These readings came from a recent controller update. They do not decide watering time by themselves.',
                ),
              const SizedBox(height: 16),
              _FeatureActionCard(
                icon: Icons.water_drop_rounded,
                title: 'Pump safety and control',
                detail: 'Check the reported pump state and safety checks.',
                trailing: 'Open',
                onTap: onPump,
              ),
              const SizedBox(height: 10),
              _FeatureActionCard(
                icon: Icons.router_outlined,
                title: 'Field controller',
                detail: controller.connected ? 'Connected' : 'Not connected',
                trailing: controller.connected ? 'Manage' : 'Connect',
                onTap: onSetup,
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _reading(double? value, bool fresh) =>
      !fresh || value == null ? '—' : '${value.toStringAsFixed(1)}%';
}

class _FarmProfileEditor extends StatefulWidget {
  const _FarmProfileEditor({required this.initial});
  final FarmProfile initial;

  @override
  State<_FarmProfileEditor> createState() => _FarmProfileEditorState();
}

class _FarmProfileEditorState extends State<_FarmProfileEditor> {
  late final TextEditingController _name;
  late final TextEditingController _crop;
  late final TextEditingController _area;
  late final TextEditingController _location;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial.name);
    _crop = TextEditingController(text: widget.initial.crop);
    _area = TextEditingController(text: widget.initial.areaAcres);
    _location = TextEditingController(text: widget.initial.location);
  }

  @override
  void dispose() {
    _name.dispose();
    _crop.dispose();
    _area.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Farm profile'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration:
                    const InputDecoration(labelText: 'Farm / field name')),
            const SizedBox(height: 10),
            TextField(
                controller: _crop,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Main crop')),
            const SizedBox(height: 10),
            TextField(
                controller: _area,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Area (acres)')),
            const SizedBox(height: 10),
            TextField(
                controller: _location,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Village / city for weather')),
            const SizedBox(height: 8),
            const Text(
                'Saved on this phone only. The location is used to request public weather data.',
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.35)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              FarmProfile(
                  name: _name.text,
                  crop: _crop.text,
                  areaAcres: _area.text,
                  location: _location.text),
            ),
            child: const Text('Save profile'),
          ),
        ],
      );
}

class WeatherScreen extends StatefulWidget {
  const WeatherScreen(
      {required this.profile, required this.onSetup, super.key});
  final FarmProfileController profile;
  final VoidCallback onSetup;

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  final WeatherService _service = WeatherService();
  late final TextEditingController _place;
  late String _activeFieldId;
  WeatherForecast? _forecast;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _activeFieldId = widget.profile.profile.activeField.id;
    _place = TextEditingController(
        text: widget.profile.profile.activeField.location);
  }

  @override
  void dispose() {
    _place.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _loadWeather({String? place}) async {
    final query = (place ?? _place.text).trim();
    final field = widget.profile.profile.activeField;
    final useSavedPin = field.hasCoordinates &&
        (query.isEmpty ||
            query.toLowerCase() == field.location.trim().toLowerCase() ||
            query.toLowerCase() == field.name.trim().toLowerCase());
    if (query.isEmpty && !useSavedPin) {
      setState(() =>
          _error = 'Add a village or city in My farm, or enter one here.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final forecast = useSavedPin
          ? await _service.fetchForecastAtCoordinates(
              latitude: field.latitude!,
              longitude: field.longitude!,
              label: field.name.isNotEmpty
                  ? field.name
                  : (field.location.isNotEmpty
                      ? field.location
                      : 'Saved field location'),
            )
          : await _service.fetchForecast(query);
      if (!mounted) return;
      setState(() => _forecast = forecast);
    } on WeatherServiceException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error =
          'Weather could not be loaded. Check internet access and try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_place.text.isEmpty &&
        widget.profile.profile.activeField.location.isNotEmpty) {
      _place.text = widget.profile.profile.activeField.location;
    }
    final fields = widget.profile.profile.allFields;
    final currentField = widget.profile.profile.activeField;
    if (_activeFieldId != currentField.id) {
      _activeFieldId = currentField.id;
      _place.text = currentField.location;
      _forecast = null;
    }
    final forecast = _forecast;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _FeatureHeader(
            title: 'Weather',
            subtitle: 'Live forecast for your field',
            onSetup: widget.onSetup),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _line)),
              child: Column(children: [
                if (fields.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue: currentField.id,
                    decoration: const InputDecoration(
                        labelText: 'Weather for field',
                        prefixIcon: Icon(Icons.grass_outlined)),
                    items: fields
                        .map((field) => DropdownMenuItem<String>(
                              value: field.id,
                              child: Text(field.name.isEmpty
                                  ? 'Unnamed field'
                                  : field.name),
                            ))
                        .toList(),
                    onChanged: (id) async {
                      if (id == null) return;
                      final field = fields.firstWhere((item) => item.id == id);
                      await widget.profile.selectField(id);
                      if (!mounted) return;
                      setState(() => _place.text = field.location);
                      if (field.hasCoordinates || field.location.isNotEmpty) {
                        _loadWeather(place: field.location);
                      }
                    },
                  ),
                  const SizedBox(height: 9),
                ],
                TextField(
                  controller: _place,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _loadWeather(),
                  decoration: const InputDecoration(
                      labelText: 'Village, city or district',
                      prefixIcon: Icon(Icons.location_on_outlined)),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _loading ? null : () => _loadWeather(),
                    icon: _loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.cloud_sync_outlined),
                    label: Text(
                        _loading ? 'Loading forecast…' : 'Check live weather'),
                  ),
                ),
              ]),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _NoticeBox(
                  icon: Icons.warning_amber_rounded,
                  text: _error!,
                  warning: true),
            ],
            if (forecast != null) ...[
              const SizedBox(height: 15),
              _WeatherNowCard(forecast: forecast),
              const SizedBox(height: 15),
              const _FeatureSectionTitle('7-day outlook'),
              const SizedBox(height: 8),
              ...forecast.daily.map((day) => _WeatherDayTile(day: day)),
              const SizedBox(height: 11),
              const _NoticeBox(
                icon: Icons.info_outline,
                text:
                    'Forecast data are from Open-Meteo. Local rainfall, soil condition, crop stage and field inspection still matter; this forecast is not an automatic irrigation command.',
              ),
            ] else if (_error == null) ...[
              const SizedBox(height: 15),
              const _NoticeBox(
                  icon: Icons.cloud_outlined,
                  text:
                      'Enter a field location to load current weather and the forecast. Weather is fetched directly over HTTPS; no provider key is embedded in the APK.'),
            ],
          ]),
        ),
      ],
    );
  }
}

class _WeatherNowCard extends StatelessWidget {
  const _WeatherNowCard({required this.forecast});
  final WeatherForecast forecast;

  @override
  Widget build(BuildContext context) {
    final now = forecast.current;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_green, Color(0xFF28513A)]),
          borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.location_on_outlined, color: _lime, size: 18),
          const SizedBox(width: 6),
          Expanded(
              child: Text(forecast.location.displayName,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700))),
          const Icon(Icons.wb_cloudy_outlined, color: Colors.white, size: 32),
        ]),
        const SizedBox(height: 12),
        Text('${now.temperature.round()}°',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 48,
                height: 1,
                fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text(_weatherDescription(now.weatherCode),
            style: const TextStyle(
                color: Color(0xFFE2EDDF),
                fontSize: 15,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Feels like ${now.apparentTemperature.round()}°',
            style: const TextStyle(color: Color(0xFFE2EDDF), fontSize: 12)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _WeatherChip(
              icon: Icons.water_drop_outlined,
              text: 'Humidity ${now.humidity.round()}%'),
          _WeatherChip(
              icon: Icons.air, text: 'Wind ${now.windSpeed.round()} km/h'),
          _WeatherChip(
              icon: Icons.umbrella_outlined,
              text: 'Rain ${now.precipitation.toStringAsFixed(1)} mm'),
        ]),
      ]),
    );
  }
}

class _WeatherDayTile extends StatelessWidget {
  const _WeatherDayTile({required this.day});
  final WeatherDaily day;

  @override
  Widget build(BuildContext context) {
    final weekday =
        ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day.date.weekday - 1];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: _line)),
      child: Row(children: [
        SizedBox(
            width: 42,
            child: Text(weekday,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: _green))),
        const Icon(Icons.wb_sunny_outlined, size: 20, color: Color(0xFFB58336)),
        const SizedBox(width: 10),
        Expanded(
            child: Text('Rain ${day.precipitationProbability.round()}%',
                style: const TextStyle(color: _muted, fontSize: 12))),
        Text('${day.temperatureMax.round()}°',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 8),
        Text('${day.temperatureMin.round()}°',
            style: const TextStyle(color: _muted)),
      ]),
    );
  }
}

class _WeatherChip extends StatelessWidget {
  const _WeatherChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
            color: const Color(0x2FFFFFFF),
            borderRadius: BorderRadius.circular(30)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 5),
          Text(text,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
        ]),
      );
}

class ToolsHubScreen extends StatelessWidget {
  const ToolsHubScreen({
    required this.controller,
    required this.profile,
    required this.onSetup,
    required this.onPump,
    required this.onWildlife,
    super.key,
  });

  final PiController controller;
  final FarmProfileController profile;
  final VoidCallback onSetup;
  final VoidCallback onPump;
  final VoidCallback onWildlife;

  void _push(BuildContext context, String title, Widget child) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: _pale,
        appBar: AppBar(
            backgroundColor: _pale,
            title: Text(title),
            foregroundColor: _green),
        body: SafeArea(child: child),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    final cameraReady = controller.connected &&
        data?.cameraConnected == true &&
        data?.detectionAvailable == true;
    return ListView(padding: EdgeInsets.zero, children: [
      _FeatureHeader(
          title: 'Farm tools',
          subtitle: 'Useful farm features in one place',
          onSetup: onSetup),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _FeatureSectionTitle('Your information'),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.cloud_sync_outlined,
              title: 'Back up farm data',
              detail: profile.cloudSyncEnabled
                  ? profile.cloudSyncStatus
                  : 'Optional backup for fields, soil tests and recent chats',
              trailing: profile.cloudSyncEnabled ? 'Manage' : 'Set up',
              onTap: () => _push(context, 'Back up farm data',
                  CloudSyncScreen(profile: profile))),
          const SizedBox(height: 19),
          const _FeatureSectionTitle('Farm controller'),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.chat_rounded,
              title: 'WhatsApp remote control',
              detail:
                  'Link WhatsApp QR (Hermes-style) to check data, camera photos & control pump from WhatsApp',
              trailing: 'Open',
              badge: 'WHATSAPP BOT',
              onTap: () => _push(
                  context,
                  'WhatsApp control',
                  WhatsAppControlScreen(
                      controller: controller, onSetup: onSetup))),
          const SizedBox(height: 9),
          const MotorRelayStatusCard(),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.water_drop_rounded,
              title: 'Pump',
              detail: controller.connected
                  ? 'Pump actions stay locked until safety checks pass'
                  : 'Connect the farm controller to see its status',
              trailing: 'Open',
              onTap: onPump),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.camera_alt_outlined,
              title: 'Camera watch',
              detail: cameraReady
                  ? 'Controller reports the camera watch is ready'
                  : 'Camera watch is not confirmed as ready',
              trailing: 'Open',
              onTap: onWildlife),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.shield_outlined,
              title: 'Saved safety pictures',
              detail:
                  'Pictures of people and some animals stay here until you delete them',
              trailing: 'Open',
              onTap: () => _push(
                  context,
                  'Saved safety pictures',
                  SafetyHistoryScreen(
                      controller: controller, onSetup: onSetup))),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.bluetooth_audio_rounded,
              title: 'Bluetooth speaker',
              detail:
                  'Connect a speaker and play a test sound only when you tap',
              trailing: 'Manage',
              onTap: () => _push(
                  context,
                  'Bluetooth speaker',
                  BluetoothSpeakerScreen(
                      controller: controller, onSetup: onSetup))),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.notifications_active_outlined,
              title: 'Alerts & safety',
              detail: 'See warnings from the farm controller',
              trailing: 'Review',
              onTap: () => _push(context, 'Alerts & safety',
                  AlertsScreen(controller: controller))),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.memory_outlined,
              title: 'Equipment status',
              detail: 'See readings reported by the farm controller',
              trailing: 'Review',
              onTap: () => _push(context, 'Equipment status',
                  HardwareStatusScreen(controller: controller))),
          const SizedBox(height: 19),
          const _FeatureSectionTitle('Farm guides'),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.menu_book_outlined,
              title: 'Watering guides',
              detail: 'Soil and field-check tips; watering is never automatic',
              trailing: 'Read',
              onTap: () => _push(
                  context, 'Learning guides', const IrrigationGuidesScreen())),
          const SizedBox(height: 19),
          const _FeatureSectionTitle('Farm advice'),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.chat_bubble_outline,
              title: 'Ask a farm question',
              detail: 'Get help with crops, soil tests or attach photos',
              trailing: 'Open',
              onTap: () => _push(
                  context, 'Farm advice', AiAdvisorScreen(profile: profile, controller: controller))),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.eco_outlined,
              title: 'Check a leaf photo',
              detail: 'Take a photo of a crop leaf or pest to get Gemini AI diagnosis & remedies',
              trailing: 'Scan',
              badge: 'READY',
              onTap: () {
                final base = controller.endpoint;
                if (base == null || base.isEmpty) {
                  onSetup();
                  return;
                }
                final url = Uri.parse('$base/ai');
                launchUrl(url, mode: LaunchMode.externalApplication);
              }),
          const SizedBox(height: 9),
          _FeatureActionCard(
              icon: Icons.mic_none_rounded,
              title: 'Voice help',
              detail: 'Voice help is not set up yet',
              trailing: 'Status',
              badge: 'NOT CONNECTED',
              onTap: () => _push(
                  context,
                  'Voice help status',
                  const ServiceReadinessScreen(
                      title: 'Voice help',
                      icon: Icons.mic_none_rounded,
                      explanation:
                          'Voice help is not ready yet. This screen will not use your microphone.'))),
          const SizedBox(height: 17),
          const _NoticeBox(
              icon: Icons.verified_user_outlined,
              text:
                  'Some tools are not ready yet. They are marked “Not connected” instead of showing made-up results.'),
        ]),
      ),
    ]);
  }
}

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({required this.controller, super.key});
  final PiController controller;

  List<_AlertItem> _alerts(PiController c) {
    final items = <_AlertItem>[];
    final data = c.snapshot;
    final fresh = c.connected && data?.hasFreshTimestamp == true;
    if (!c.connected || data == null) {
      items.add(const _AlertItem(
          'Farm controller is not connected',
          'A current safety status is not available. Connect to your Hub via HTTPS URL or local Wi-Fi in setup.',
          true));
      return items;
    }
    if (!fresh) {
      items.add(const _AlertItem('Controller update is old',
          'Pump controls stay locked until a current update arrives.', true));
    }
    if (data.safetyLatched) {
      items.add(const _AlertItem(
          'Safety lock is on',
          'The controller reports a safety lock. Do not try to bypass it.',
          true));
    }
    if (!data.pumpOutputVerified) {
      items.add(const _AlertItem(
          'Pump operation is not confirmed',
          'The app cannot confirm that the pump and its wiring are working.',
          true));
    }
    if (!data.interlocksOk) {
      items.add(const _AlertItem(
          'Safety checks need attention',
          'Keep the pump stopped until the equipment has been checked in person.',
          true));
    }
    if (data.faults.isNotEmpty) {
      for (final fault in data.faults) {
        items.add(_AlertItem('Controller warning: $fault',
            'Reported by ${data.deviceId}.', true));
      }
    }
    if (data.soilMoisture15cm == null && data.soilMoisture30cm == null) {
      items.add(const _AlertItem(
          'Soil readings are not available',
          'There are no recent readings, so the app cannot suggest when to water.',
          false));
    }
    if (!data.cameraConnected) {
      items.add(const _AlertItem(
          'Camera is not connected',
          'Animal watch is not confirmed. An empty list does not prove no animals are present.',
          false));
    }
    if (items.isEmpty) {
      items.add(const _AlertItem(
          'No warnings in the latest update',
          'This only means the controller reported no listed fault. It is not a physical inspection.',
          false));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final list = _alerts(controller);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Current alerts',
          style: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w900, color: _ink)),
      const SizedBox(height: 5),
      Text(
          controller.snapshot?.updatedAt == null
              ? 'No update time available'
              : 'Latest controller update: ${_prettyTime(controller.snapshot!.updatedAt!)}',
          style: const TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 15),
      ...list.map((item) => _AlertCard(item: item)),
      if (controller.eventsError != null) ...[
        const SizedBox(height: 8),
        _NoticeBox(
            icon: Icons.history,
            text:
                'Could not load saved events. Check the controller connection.',
            warning: true),
      ],
      const SizedBox(height: 8),
      FilledButton.icon(
          onPressed: controller.busy ? null : controller.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh controller status')),
      const SizedBox(height: 10),
      const _NoticeBox(
          icon: Icons.info_outline,
          text:
              'These warnings appear in the app only. Phone and email alerts are not set up.'),
    ]);
  }
}

class _AlertItem {
  const _AlertItem(this.title, this.detail, this.urgent);
  final String title;
  final String detail;
  final bool urgent;
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.item});
  final _AlertItem item;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: item.urgent ? const Color(0xFFFFF2E0) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: item.urgent ? const Color(0xFFECD7B8) : _line)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(item.urgent ? Icons.warning_amber_rounded : Icons.info_outline,
              color: item.urgent ? const Color(0xFF9B6529) : _green),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(item.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: _ink)),
                const SizedBox(height: 4),
                Text(item.detail,
                    style: const TextStyle(
                        color: _muted, fontSize: 13.5, height: 1.45)),
              ])),
        ]),
      );
}

class IrrigationGuidesScreen extends StatelessWidget {
  const IrrigationGuidesScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(18), children: [
        const Text('Practical field guides',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w900, color: _ink)),
        const SizedBox(height: 6),
        const Text(
            'General education only. Follow local agronomy advice and inspect the field before changing irrigation.',
            style: TextStyle(color: _muted, fontSize: 12.5, height: 1.4)),
        const SizedBox(height: 13),
        const _GuideTile(
            title: 'Use a two-depth soil check',
            icon: Icons.layers_outlined,
            paragraphs: [
              'A shallow reading (about 15 cm) reflects the upper root zone. A deeper reading (about 30 cm) can show whether water is reaching below the surface.',
              'Compare readings over time at the same locations and after irrigation. A single percentage is not a universal threshold: sensor type, soil texture, crop and growth stage change what it means.',
              'If the probe is missing, stale, damaged or implausible, confirm by hand with a soil inspection rather than assuming the field is wet or dry.',
            ]),
        const _GuideTile(
            title: 'Check soil moisture manually',
            icon: Icons.front_hand_outlined,
            paragraphs: [
              'Take a small sample from the crop’s active root zone, not only from the crust. Sandy soil drains quickly; clay soil can feel moist while holding water tightly.',
              'Record the date, depth, location and recent rainfall/irrigation so repeated checks are comparable. Avoid damaging roots and replace the sample carefully.',
            ]),
        const _GuideTile(
            title: 'Read the weather with caution',
            icon: Icons.cloud_outlined,
            paragraphs: [
              'Forecast rainfall probability is not a guarantee that your plot will receive rain. Local showers can vary over a short distance.',
              'Consider forecast timing, soil condition, crop stage and water availability together. The app does not automatically translate a weather forecast into a pump command.',
            ]),
        const _GuideTile(
            title: 'Before starting irrigation',
            icon: Icons.health_and_safety_outlined,
            paragraphs: [
              'Inspect the water source, valves, pipes, electrical enclosure and people/animals near equipment. Confirm a reachable physical isolator.',
              'Never treat an app connection or an accepted API request as proof that a relay or motor changed state. Keep local supervision and follow a qualified electrician’s instructions.',
            ]),
        const SizedBox(height: 10),
        const _NoticeBox(
            icon: Icons.warning_amber_rounded,
            warning: true,
            text:
                'These guides are not crop-specific prescriptions, a disease diagnosis, or a substitute for local extension/agronomy advice.'),
      ]);
}

class _GuideTile extends StatelessWidget {
  const _GuideTile(
      {required this.title, required this.icon, required this.paragraphs});
  final String title;
  final IconData icon;
  final List<String> paragraphs;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(17)),
        child: ExpansionTile(
          leading: Icon(icon, color: _green),
          title: Text(title,
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
          childrenPadding: const EdgeInsets.fromLTRB(17, 0, 17, 15),
          children: paragraphs
              .map((p) => Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(p,
                      style: const TextStyle(
                          color: _muted, fontSize: 12.5, height: 1.45))))
              .toList(),
        ),
      );
}

class ServiceReadinessScreen extends StatelessWidget {
  const ServiceReadinessScreen(
      {required this.title,
      required this.icon,
      required this.explanation,
      super.key});
  final String title;
  final IconData icon;
  final String explanation;

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(20), children: [
        Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: const Color(0xFFFFEFD8),
                borderRadius: BorderRadius.circular(20)),
            child: Icon(icon, color: const Color(0xFF9B6529), size: 34)),
        const SizedBox(height: 15),
        Text(title,
            style: const TextStyle(
                color: _ink, fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        const Text('Not ready yet',
            style: TextStyle(
                color: Color(0xFF87551F),
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                fontSize: 11)),
        const SizedBox(height: 14),
        _NoticeBox(icon: Icons.info_outline, text: explanation),
        const SizedBox(height: 13),
        const _NoticeBox(
            icon: Icons.lock_outline,
            text:
                'No prompt, photo or microphone audio is being sent from this screen.'),
      ]);
}

class _FeatureHeader extends StatelessWidget {
  const _FeatureHeader(
      {required this.title, required this.subtitle, required this.onSetup});
  final String title;
  final String subtitle;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 17, 16, 13),
        child: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/images/agrimind_logo.png',
                  width: 43, height: 43, fit: BoxFit.cover)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: _ink)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: const TextStyle(fontSize: 14, color: _muted)),
              ])),
          IconButton(
              tooltip: 'Connect farm controller',
              onPressed: onSetup,
              style: IconButton.styleFrom(
                  backgroundColor: Colors.white, foregroundColor: _green),
              icon: const Icon(Icons.settings_outlined)),
        ]),
      );
}

class _FeatureSectionTitle extends StatelessWidget {
  const _FeatureSectionTitle(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Text(title,
      style: const TextStyle(
          fontSize: 16, fontWeight: FontWeight.w800, color: _ink));
}

class _FieldMetric extends StatelessWidget {
  const _FieldMetric(
      {required this.icon,
      required this.title,
      required this.value,
      required this.caption,
      required this.color});
  final IconData icon;
  final String title;
  final String value;
  final String caption;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 132),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color),
          const SizedBox(height: 10),
          Text(title,
              style: const TextStyle(
                  fontSize: 13.5, color: _muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(value,
              style: const TextStyle(
                  fontSize: 20, color: _ink, fontWeight: FontWeight.w900)),
          Text(caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: _muted, height: 1.3)),
        ]),
      );
}

class _FeatureActionCard extends StatelessWidget {
  const _FeatureActionCard(
      {required this.icon,
      required this.title,
      required this.detail,
      required this.trailing,
      required this.onTap,
      this.badge});
  final IconData icon;
  final String title;
  final String detail;
  final String trailing;
  final VoidCallback onTap;
  final String? badge;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                border: Border.all(color: _line),
                borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      color: const Color(0xFFEAF1E6),
                      borderRadius: BorderRadius.circular(13)),
                  child: Icon(icon, color: _green, size: 21)),
              const SizedBox(width: 11),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _ink)),
                    const SizedBox(height: 3),
                    Text(detail,
                        style: const TextStyle(
                            fontSize: 14, color: _muted, height: 1.4)),
                    if (badge != null) ...[
                      const SizedBox(height: 6),
                      Text(badge!,
                          style: const TextStyle(
                              fontSize: 12,
                              letterSpacing: 0.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF87551F))),
                    ],
                  ])),
              const SizedBox(width: 7),
              Text(trailing,
                  style: const TextStyle(
                      color: _green,
                      fontSize: 13,
                      fontWeight: FontWeight.w800)),
              const SizedBox(width: 2),
              const Icon(Icons.chevron_right_rounded, color: _muted, size: 19),
            ]),
          ),
        ),
      );
}

class MotorRelayStatusCard extends StatelessWidget {
  const MotorRelayStatusCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey<String>('motor-relay-status-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: const Color(0xFFFFF2E0),
            border: Border.all(color: const Color(0xFFF0D7B0)),
            borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: const Color(0xFFFFE5BF),
                  borderRadius: BorderRadius.circular(13)),
              child: const Icon(Icons.lock_outline_rounded,
                  color: Color(0xFF7D542A), size: 21)),
          const SizedBox(width: 11),
          const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Manual motor switch',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _ink)),
                SizedBox(height: 3),
                Text('Locked until safety check · state unknown',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF7D542A))),
                SizedBox(height: 4),
                Text(
                    'Wiring, relay output and safety checks are not verified. The app cannot confirm ON or OFF.',
                    style: TextStyle(
                        fontSize: 13, color: Color(0xFF7D542A), height: 1.4)),
                SizedBox(height: 4),
                Text(
                    'Keep mains power off. Camera detections and speaker alerts never control the motor.',
                    style: TextStyle(
                        fontSize: 12, color: Color(0xFF7D542A), height: 1.35)),
              ])),
          const SizedBox(width: 6),
          Semantics(
            label: 'Locked manual motor switch. Relay state unknown.',
            child: const Switch(value: false, onChanged: null),
          ),
        ]),
      );
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox(
      {required this.icon, required this.text, this.warning = false});
  final IconData icon;
  final String text;
  final bool warning;
  @override
  Widget build(BuildContext context) {
    final bg = warning ? const Color(0xFFFFF2E0) : const Color(0xFFEAF0E5);
    final fg = warning ? const Color(0xFF7D542A) : _green;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(15)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: fg),
        const SizedBox(width: 9),
        Expanded(
            child: Text(text,
                style: TextStyle(color: fg, fontSize: 14, height: 1.45))),
      ]),
    );
  }
}

String _weatherDescription(int code) {
  if (code == 0) return 'Clear sky';
  if (code <= 3) return 'Partly cloudy';
  if (code == 45 || code == 48) return 'Fog';
  if (code >= 51 && code <= 57) return 'Drizzle';
  if (code >= 61 && code <= 67) return 'Rain';
  if (code >= 71 && code <= 77) return 'Snow';
  if (code >= 80 && code <= 82) return 'Rain showers';
  if (code >= 85 && code <= 86) return 'Snow showers';
  if (code >= 95) return 'Thunderstorm';
  return 'Weather code $code';
}

String _prettyTime(DateTime date) {
  final value = date.toLocal();
  return '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}
