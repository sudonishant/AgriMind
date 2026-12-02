import 'dart:convert';
import 'package:flutter/material.dart';

import 'controllers/farm_profile_controller.dart';
import 'controllers/pi_controller.dart';
import 'feature_screens.dart';
import 'local_feature_screens.dart';
import 'models/pi_snapshot.dart';
import 'services/voice_assistant_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AgriMindApp());
}

const _forest = Color(0xFF173D30);
const _leaf = Color(0xFFB9E769);
const _paper = Color(0xFFF4F7F1);
const _ink = Color(0xFF20372E);
const _muted = Color(0xFF6A786F);
const _line = Color(0xFFE4EAE2);
final RouteObserver<ModalRoute<dynamic>> _cameraRouteObserver =
    RouteObserver<ModalRoute<dynamic>>();

class AgriMindApp extends StatefulWidget {
  const AgriMindApp({super.key});

  @override
  State<AgriMindApp> createState() => _AgriMindAppState();
}

class _AgriMindAppState extends State<AgriMindApp> with WidgetsBindingObserver {
  late final PiController _controller;
  late final FarmProfileController _profileController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = PiController();
    _profileController = FarmProfileController();
    _controller.initialize();
    _profileController.load();
    _controller.startPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_controller.configured) _controller.refresh();
      if (_profileController.cloudSyncEnabled) {
        _profileController.syncCloudNow();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _profileController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(seedColor: _forest, brightness: Brightness.light)
            .copyWith(
      primary: _forest,
      secondary: _leaf,
      surface: Colors.white,
    );
    return MaterialApp(
      title: 'AgriMind AI',
      debugShowCheckedModeBanner: false,
      navigatorObservers: <NavigatorObserver>[_cameraRouteObserver],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: _paper,
        textTheme: ThemeData.light()
            .textTheme
            .apply(bodyColor: _ink, displayColor: _ink)
            .copyWith(
              bodyMedium: const TextStyle(fontSize: 15, height: 1.4),
              bodySmall: const TextStyle(fontSize: 13, height: 1.4),
            ),
        cardTheme: const CardThemeData(
            color: Colors.white, elevation: 0, margin: EdgeInsets.zero),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: const BorderSide(color: _line)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: const BorderSide(color: _line)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: const BorderSide(color: _forest, width: 1.5)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _forest,
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 52),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
      ),
      home: AnimatedBuilder(
        animation: Listenable.merge([_controller, _profileController]),
        builder: (context, _) => AgriMindShell(
          controller: _controller,
          profileController: _profileController,
        ),
      ),
    );
  }
}

class AgriMindShell extends StatefulWidget {
  const AgriMindShell(
      {required this.controller, required this.profileController, super.key});
  final PiController controller;
  final FarmProfileController profileController;

  @override
  State<AgriMindShell> createState() => _AgriMindShellState();
}

class _AgriMindShellState extends State<AgriMindShell> {
  int _selected = 0;
  late final VoiceAssistantController _voice;

  @override
  void initState() {
    super.initState();
    _voice = VoiceAssistantController(
      onCommand: widget.controller.executeVoicePrompt,
    );
  }

  @override
  void dispose() {
    _voice.dispose();
    super.dispose();
  }

  void _openSetup() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Connect farm controller')),
          body: SafeArea(
              child: SetupScreen(
                  controller: widget.controller,
                  profileController: widget.profileController)),
        ),
      ));

  void _openPump() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Pump')),
          body: SafeArea(
              child: PumpScreen(
                  controller: widget.controller, onSetup: _openSetup)),
        ),
      ));

  void _openWildlife() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Camera watch')),
          body: SafeArea(
              child: WildlifeScreen(
                  controller: widget.controller, onSetup: _openSetup)),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardScreen(controller: widget.controller, onSetup: _openSetup),
      MultiFieldScreen(
        controller: widget.controller,
        profile: widget.profileController,
        onSetup: _openSetup,
        onPump: _openPump,
      ),
      WeatherScreen(profile: widget.profileController, onSetup: _openSetup),
      ToolsHubScreen(
        controller: widget.controller,
        profile: widget.profileController,
        onSetup: _openSetup,
        onPump: _openPump,
        onWildlife: _openWildlife,
      ),
      RecordsScreen(
          controller: widget.controller,
          profile: widget.profileController,
          onSetup: _openSetup),
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _AlexaVoiceBar(voice: _voice, controller: widget.controller),
            Expanded(child: IndexedStack(index: _selected, children: pages)),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        height: 76,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFE5F0D3),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (index) => setState(() => _selected = index),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.grid_view_rounded), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.grass_outlined), label: 'Fields'),
          NavigationDestination(
              icon: Icon(Icons.cloud_outlined), label: 'Weather'),
          NavigationDestination(
              icon: Icon(Icons.widgets_outlined), label: 'Tools'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'History'),
        ],
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader(
      {required this.title, required this.subtitle, this.onSetup, super.key});
  final String title;
  final String subtitle;
  final VoidCallback? onSetup;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 17, 16, 13),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/images/agrimind_logo.png',
                  width: 43, height: 43, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: const TextStyle(fontSize: 14, color: _muted)),
                  ]),
            ),
            if (onSetup != null)
              IconButton(
                tooltip: 'Connect farm controller',
                onPressed: onSetup,
                style: IconButton.styleFrom(
                    backgroundColor: Colors.white, foregroundColor: _forest),
                icon: const Icon(Icons.settings_outlined),
              ),
          ],
        ),
      );
}

class DashboardScreen extends StatelessWidget {
  const DashboardScreen(
      {required this.controller, required this.onSetup, super.key});
  final PiController controller;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageHeader(
            title: 'AgriMind AI',
            subtitle: 'Your farm, at a glance',
            onSetup: onSetup),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 3, 20, 22),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _HeroPanel(
                connected: controller.connected,
                deviceId: data?.deviceId,
                onSetup: onSetup),
            const SizedBox(height: 16),
            if (!controller.connected && controller.lastError != null) ...[
              NoticeCard(
                  text: controller.lastError!,
                  icon: Icons.wifi_off_rounded,
                  tone: NoticeTone.warning),
              const SizedBox(height: 15),
            ],
            Row(children: [
              Expanded(
                  child: _MetricCard(
                icon: Icons.water_drop_outlined,
                label: 'Pump',
                value: data?.pumpStateKnown == true
                    ? _titleCase(data!.pumpState)
                    : 'Not confirmed',
                note: data?.pumpStateKnown == true
                    ? 'Reported by controller'
                    : 'Status not confirmed',
                iconColor: const Color(0xFF4580A2),
              )),
              const SizedBox(width: 12),
              Expanded(
                  child: SoilMoistureCard(
                reading: data?.soilMoistureEstimate,
              )),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: _MetricCard(
                icon: Icons.camera_alt_outlined,
                label: 'Camera watch',
                value: data?.cameraConnected == true
                    ? 'Connected'
                    : 'Not confirmed',
                note: data?.detectionAvailable == true
                    ? 'Animal watch is ready'
                    : 'Animal watch is not active',
                iconColor: const Color(0xFF9775A0),
              )),
              const SizedBox(width: 12),
              Expanded(
                  child: _MetricCard(
                icon: Icons.health_and_safety_outlined,
                label: 'Safety',
                value: data == null ? 'Unknown' : _safetyLabel(data),
                note: data?.hasFreshTimestamp == true
                    ? 'From controller update'
                    : 'No recent safety update',
                iconColor:
                    data != null && data.interlocksOk && !data.safetyLatched
                        ? const Color(0xFF668A44)
                        : const Color(0xFFB87134),
              )),
            ]),
            const SizedBox(height: 18),
            SectionHeading(
                title: 'Controller status',
                actionLabel: controller.busy ? 'Checking…' : 'Refresh',
                onAction: controller.busy ? null : controller.refresh),
            const SizedBox(height: 10),
            _ConnectionCard(controller: controller, onSetup: onSetup),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                  color: const Color(0xFFEAF0E5),
                  borderRadius: BorderRadius.circular(17)),
              child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: _forest, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            'AgriMind shows what your farm controller reports. A connection does not prove that the pump, motor, camera or safety sensors are working.',
                            style: TextStyle(
                                color: _ink, height: 1.4, fontSize: 12.5))),
                  ]),
            ),
          ]),
        ),
      ],
    );
  }
}

class _HeroPanel extends StatelessWidget {
  const _HeroPanel(
      {required this.connected, required this.onSetup, this.deviceId});
  final bool connected;
  final VoidCallback onSetup;
  final String? deviceId;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [_forest, Color(0xFF24513B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(23),
          boxShadow: const [
            BoxShadow(
                color: Color(0x1A173D30), blurRadius: 16, offset: Offset(0, 7))
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(
                child: Text('Your farm',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 19))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: connected
                      ? const Color(0xFF355E40)
                      : const Color(0xFF604937),
                  borderRadius: BorderRadius.circular(30)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle,
                    size: 8,
                    color: connected ? _leaf : const Color(0xFFFFC17B)),
                const SizedBox(width: 6),
                Text(connected ? 'Connected' : 'Not connected',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Text(
            connected
                ? 'Connected to ${deviceId ?? 'your farm controller'}'
                : 'Connect the farm controller to see current field information.',
            style: const TextStyle(
                color: Color(0xFFE3EBDD), height: 1.35, fontSize: 13.5),
          ),
          if (!connected) ...[
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onSetup,
                style: FilledButton.styleFrom(
                  backgroundColor: _leaf,
                  foregroundColor: _forest,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.router_outlined),
                label: const Text('Connect farm controller'),
              ),
            ),
          ],
          const SizedBox(height: 17),
          Row(children: [
            const Icon(Icons.shield_outlined, color: _leaf, size: 17),
            const SizedBox(width: 7),
            Text(
                connected
                    ? 'Connection does not confirm equipment is working'
                    : 'Pump controls stay locked while disconnected',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600)),
          ]),
        ]),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(
      {required this.icon,
      required this.label,
      required this.value,
      required this.note,
      required this.iconColor});
  final IconData icon;
  final String label;
  final String value;
  final String note;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 148),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: _muted,
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 10),
          Text(value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 16,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  color: _ink)),
          const SizedBox(height: 4),
          Text(note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 12.5, color: _muted, height: 1.3)),
        ]),
      );
}

class PumpScreen extends StatelessWidget {
  const PumpScreen(
      {required this.controller, required this.onSetup, super.key});
  final PiController controller;
  final VoidCallback onSetup;

  Future<void> _confirmCommand(BuildContext context, String command) async {
    final start = command == 'start';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(start ? 'Start the pump?' : 'Stop the pump?'),
        content: Text(start
            ? 'This sends a start request to the farm controller. Continue only if the water path is ready and someone can watch the equipment. The controller must pass its safety checks.'
            : 'This sends a stop request to the farm controller. Check that the pump area is safe, then check the equipment after the request.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(start ? 'Send start request' : 'Send stop request')),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
    try {
      await controller.sendPumpCommand(command);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.toString().replaceFirst('Bad state: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    return ListView(padding: EdgeInsets.zero, children: [
      PageHeader(
          title: 'Pump',
          subtitle: 'Check the pump and safety before using controls',
          onSetup: onSetup),
      Padding(
          padding: const EdgeInsets.fromLTRB(20, 3, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(19),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(color: _line)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                              color: const Color(0xFFEAF1E6),
                              borderRadius: BorderRadius.circular(15)),
                          child: const Icon(Icons.water_drop_rounded,
                              color: _forest)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            const Text('Pump state',
                                style: TextStyle(color: _muted, fontSize: 12)),
                            const SizedBox(height: 2),
                            Text(
                                data == null || !data.pumpStateKnown
                                    ? 'NOT CONFIRMED'
                                    : data.pumpState.toUpperCase(),
                                style: const TextStyle(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w900,
                                    color: _ink,
                                    letterSpacing: 0.4)),
                          ])),
                      _Pill(
                          text: controller.connected &&
                                  data?.hasFreshTimestamp == true
                              ? 'CURRENT'
                              : 'NOT CONFIRMED',
                          color: controller.connected &&
                                  data?.hasFreshTimestamp == true
                              ? const Color(0xFFEAF2DE)
                              : const Color(0xFFFFEFD8),
                          foreground: controller.connected &&
                                  data?.hasFreshTimestamp == true
                              ? _forest
                              : const Color(0xFF87551F)),
                    ]),
                    const SizedBox(height: 15),
                    const Divider(color: _line, height: 1),
                    const SizedBox(height: 13),
                    _CheckRow(
                        label: 'Farm controller connected',
                        good: controller.connected),
                    _CheckRow(
                        label: 'Controller confirms pump output',
                        good: data?.pumpOutputVerified == true),
                    _CheckRow(
                        label: 'Current pump state received',
                        good: data?.pumpStateKnown == true &&
                            data?.hasFreshTimestamp == true),
                    _CheckRow(
                        label: 'Safety lock clear and checks passed',
                        good: data != null &&
                            !data.safetyLatched &&
                            data.interlocksOk &&
                            data.faults.isEmpty),
                    const SizedBox(height: 12),
                    Text(
                        data == null
                            ? 'No pump readings are available. Connect a farm controller that reports pump and safety status.'
                            : data.hasFreshTimestamp
                                ? 'Last controller update: ${_formatTime(data.updatedAt)}. A software report does not prove the motor physically changed state.'
                                : 'The latest controller update is old or has no valid time. Controls stay locked until a current update arrives.',
                        style: const TextStyle(
                            color: _muted, fontSize: 12, height: 1.45)),
                  ]),
            ),
            const SizedBox(height: 15),
            Row(children: [
              Expanded(
                  child: FilledButton.icon(
                onPressed: controller.canStart && !controller.busy
                    ? () => _confirmCommand(context, 'start')
                    : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(controller.busy ? 'Working…' : 'Start pump'),
              )),
              const SizedBox(width: 11),
              Expanded(
                  child: OutlinedButton.icon(
                onPressed: controller.canStop && !controller.busy
                    ? () => _confirmCommand(context, 'stop')
                    : null,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop pump'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 52),
                    foregroundColor: const Color(0xFF9C3F32),
                    side: const BorderSide(color: Color(0xFFD9B3AE)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15))),
              )),
            ]),
            const SizedBox(height: 12),
            if (controller.message != null)
              NoticeCard(
                  text: controller.message!,
                  icon: Icons.info_outline,
                  tone: NoticeTone.info),
            if (controller.lastError != null)
              NoticeCard(
                  text: controller.lastError!,
                  icon: Icons.warning_amber_rounded,
                  tone: NoticeTone.warning),
            const SizedBox(height: 12),
            const NoticeCard(
                text:
                    'The app is not an emergency stop. Keep the physical power switch easy to reach, and do not leave a motor running without someone nearby.',
                icon: Icons.priority_high_rounded,
                tone: NoticeTone.warning),
            if (!controller.configured) ...[
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                  onPressed: onSetup,
                  icon: const Icon(Icons.router_outlined),
                  label: const Text('Connect farm controller')),
            ],
          ])),
    ]);
  }
}

class WildlifeScreen extends StatefulWidget {
  const WildlifeScreen(
      {required this.controller, required this.onSetup, super.key});
  final PiController controller;
  final VoidCallback onSetup;

  @override
  State<WildlifeScreen> createState() => _WildlifeScreenState();
}

class _WildlifeScreenState extends State<WildlifeScreen>
    with RouteAware, WidgetsBindingObserver {
  ModalRoute<dynamic>? _route;
  bool _appResumed = true;
  bool _polling = false;
  bool _scanning = false;
  Map<String, dynamic>? _lastScanResult;

  Future<void> _runAnimalWatchScan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final frame = widget.controller.cameraFrame ??
          await widget.controller.fetchCameraSnapshotBytes();
      final b64 = base64Encode(frame);
      final res = await widget.controller.detectOrReadImage(
        imageBase64: b64,
        prompt:
            'Identify any animals (wild boar, nilgai, cow, monkey, elephant, jackal, dog, rodent), birds (crow, parakeet, pigeon, myna), or human intruders. Trigger deterrence.',
        autoDeter: true,
        language: 'hi',
      );
      if (mounted) {
        setState(() {
          _lastScanResult = res;
        });
        await widget.controller.refresh();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Animal watch scan failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      if (_route != null) _cameraRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) _cameraRouteObserver.subscribe(this, route);
    }
    _syncPolling();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _syncPolling() {
    final shouldPoll = _appResumed && (_route?.isCurrent ?? true);
    if (shouldPoll && !_polling) {
      _polling = true;
      widget.controller.startCameraPreviewPolling();
    } else if (!shouldPoll && _polling) {
      _polling = false;
      widget.controller.stopCameraPreviewPolling();
    }
  }

  @override
  void didPush() => _syncPolling();

  @override
  void didPopNext() => _syncPolling();

  @override
  void didPushNext() => _syncPolling();

  @override
  void didPop() => _syncPolling();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncPolling();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _cameraRouteObserver.unsubscribe(this);
    if (_polling) widget.controller.stopCameraPreviewPolling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final data = controller.snapshot;
    final cameraOk = controller.connected && data?.cameraConnected == true;
    final detectionOk = cameraOk &&
        data?.detectionAvailable == true &&
        data?.hasFreshTimestamp == true;
    final frame = controller.cameraFrame;
    final previewText = !controller.configured
        ? 'Connect the farm controller to request a private camera picture.'
        : frame == null
            ? (controller.cameraPreviewLoading
                ? 'Loading camera picture…'
                : 'No camera picture yet.')
            : controller.cameraPreviewError == null
                ? 'Latest private camera picture'
                : 'Showing the last camera picture that loaded';
    return ListView(padding: EdgeInsets.zero, children: [
      PageHeader(
          title: 'Camera watch',
          subtitle: 'Private camera picture',
          onSetup: widget.onSetup),
      Padding(
          padding: const EdgeInsets.fromLTRB(20, 3, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 235,
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: const Color(0xFF20372E),
                  borderRadius: BorderRadius.circular(23)),
              child: frame != null
                  ? Image.memory(frame,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => _previewPlaceholder(
                          'This camera picture could not be shown.'))
                  : _previewPlaceholder(previewText),
            ),
            const SizedBox(height: 9),
            Text(previewText,
                style: const TextStyle(color: _muted, fontSize: 12),
                textAlign: TextAlign.center),
            if (controller.cameraFrameAt != null) ...[
              const SizedBox(height: 3),
              Text('Picture taken ${_formatTime(controller.cameraFrameAt!)}',
                  style: const TextStyle(color: _muted, fontSize: 11),
                  textAlign: TextAlign.center),
            ],
            if (controller.cameraPreviewError != null) ...[
              const SizedBox(height: 8),
              NoticeCard(
                  text: controller.cameraPreviewError!,
                  icon: Icons.warning_amber_rounded,
                  tone: NoticeTone.warning),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _scanning || !cameraOk ? null : _runAnimalWatchScan,
                icon: _scanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.radar_rounded),
                label: Text(
                  _scanning
                      ? 'AI Animal Watch scanning…'
                      : '🔍 Animal Watch — Scan & Deter Now',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _forest,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15)),
                ),
              ),
            ),
            if (_lastScanResult != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _lastScanResult!['has_threat'] == true
                      ? const Color(0xFFFFEBEE)
                      : const Color(0xFFE8F5E9),
                  border: Border.all(
                    color: _lastScanResult!['has_threat'] == true
                        ? const Color(0xFFEF9A9A)
                        : const Color(0xFFA5D6A7),
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _lastScanResult!['has_threat'] == true
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle_outline,
                          color: _lastScanResult!['has_threat'] == true
                              ? const Color(0xFFC62828)
                              : const Color(0xFF2E7D32),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _lastScanResult!['has_threat'] == true
                                ? '🚨 ख़तरा: ${_lastScanResult!['threat_label'] ?? 'Animal'}'
                                : '✅ फ़ील्ड सुरक्षित (No Threat)',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: _lastScanResult!['has_threat'] == true
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFF2E7D32),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_lastScanResult!['automated_action']?['triggered'] == true) ...[
                      const SizedBox(height: 6),
                      Text(
                        '🔊 स्वचालित सुरक्षा: ${_lastScanResult!['automated_action']?['sound_id']} स्पीकर पर बजाया गया!',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: Color(0xFFB71C1C)),
                      ),
                    ],
                    if (_lastScanResult!['reading_hi'] != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _lastScanResult!['reading_hi'],
                        style: const TextStyle(
                            fontSize: 12.5, height: 1.4, color: _ink),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            _StatusLine(
                icon: Icons.camera_alt_outlined,
                title: 'Camera connection',
                status: cameraOk
                    ? 'Controller says connected'
                    : frame != null
                        ? 'Picture received; status not confirmed'
                        : 'Not confirmed',
                good: cameraOk || frame != null),
            _StatusLine(
                icon: Icons.pets_outlined,
                title: 'Animal watch',
                status: detectionOk ? 'Ready' : 'Not active',
                good: detectionOk),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: _line),
                  borderRadius: BorderRadius.circular(18)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('What the camera reported',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 7),
                    if (data?.detections.isNotEmpty == true && detectionOk)
                      ...data!.detections.map((item) => Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(children: [
                            const Icon(Icons.notifications_active_outlined,
                                size: 17, color: _forest),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(item,
                                    style: const TextStyle(fontSize: 13)))
                          ])))
                    else
                      const Text(
                          'No sightings were reported. This does not prove there are no animals nearby.',
                          style: TextStyle(
                              color: _muted, fontSize: 12.5, height: 1.4)),
                  ]),
            ),
            const SizedBox(height: 14),
            const NoticeCard(
                text:
                    'This screen asks the farm controller for a private camera picture. It does not use your phone camera or share a live video. A picture arriving does not mean animal watch is active.',
                icon: Icons.lock_outline,
                tone: NoticeTone.info),
          ])),
    ]);
  }

  Widget _previewPlaceholder(String message) => Container(
      decoration: const BoxDecoration(
          image: DecorationImage(
              image: AssetImage('assets/images/agrimind_logo.png'),
              fit: BoxFit.cover,
              opacity: 0.16)),
      child: Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.videocam_off_outlined,
                    size: 46, color: Colors.white.withValues(alpha: 0.92)),
                const SizedBox(height: 12),
                Text(message,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center),
              ]))));
}

class RecordsScreen extends StatelessWidget {
  const RecordsScreen(
      {required this.controller,
      required this.profile,
      required this.onSetup,
      super.key});
  final PiController controller;
  final FarmProfileController profile;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    return ListView(padding: EdgeInsets.zero, children: [
      PageHeader(
          title: 'History',
          subtitle: 'Controller updates and your soil-test records',
          onSetup: onSetup),
      Padding(
          padding: const EdgeInsets.fromLTRB(20, 3, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _line)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.receipt_long_outlined, color: _forest),
                      const SizedBox(width: 10),
                      const Expanded(
                          child: Text('Controller status',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16)))
                    ]),
                    const SizedBox(height: 14),
                    _RecordRow(
                        label: 'Farm controller',
                        value: controller.connected
                            ? 'Connected'
                            : 'Not connected'),
                    _RecordRow(
                        label: 'Controller ID',
                        value: data?.deviceId ?? 'Not available'),
                    _RecordRow(
                        label: 'Last update',
                        value: data?.updatedAt == null
                            ? 'Not available'
                            : _formatTime(data!.updatedAt)),
                    _RecordRow(
                        label: 'Pump status',
                        value: data?.pumpStateKnown == true
                            ? _titleCase(data!.pumpState)
                            : 'Not confirmed'),
                    _RecordRow(
                        label: 'Pump output',
                        value: data?.pumpOutputVerified == true
                            ? 'Confirmed by controller'
                            : 'Not confirmed'),
                  ]),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _line)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.history_rounded, color: _forest),
                      const SizedBox(width: 9),
                      const Expanded(
                          child: Text('Recent events',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16))),
                      Text('${controller.events.length}',
                          style: const TextStyle(
                              color: _muted, fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 10),
                    if (controller.eventsError != null)
                      Text(
                          'Could not load recent events. Check the controller connection.',
                          style: const TextStyle(
                              color: Color(0xFF87551F),
                              fontSize: 12,
                              height: 1.4))
                    else if (controller.events.isEmpty)
                      const Text(
                          'No events saved yet. This does not mean no field event happened.',
                          style: TextStyle(
                              color: _muted, fontSize: 12, height: 1.4))
                    else
                      ...controller.events.take(25).map((event) => Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                      event.accepted
                                          ? Icons.check_circle_outline
                                          : Icons.block_outlined,
                                      size: 18,
                                      color: event.accepted
                                          ? const Color(0xFF54813F)
                                          : const Color(0xFF9B6529)),
                                  const SizedBox(width: 9),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(
                                            event.actionTaken ??
                                                '${event.event.replaceAll('_', ' ')} · ${event.accepted ? 'accepted' : 'rejected'}',
                                            style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800)),
                                        const SizedBox(height: 2),
                                        Text(
                                            'Why: ${event.reason}${event.requestId == null ? '' : ' · ${event.requestId}'}',
                                            style: const TextStyle(
                                                color: _muted,
                                                fontSize: 11.5,
                                                height: 1.35)),
                                        Text(_formatTime(event.timestamp),
                                            style: const TextStyle(
                                                color: _muted, fontSize: 10.5)),
                                      ])),
                                ]),
                          )),
                  ]),
            ),
            const SizedBox(height: 14),
            SoilTestRecordsSection(profile: profile),
            const SizedBox(height: 12),
            const NoticeCard(
                text:
                    'This list shows events saved on the farm controller. Cloud history is not available in the app yet.',
                icon: Icons.info_outline,
                tone: NoticeTone.info),
            if (controller.lastError != null) ...[
              const SizedBox(height: 12),
              NoticeCard(
                  text: controller.lastError!,
                  icon: Icons.warning_amber_rounded,
                  tone: NoticeTone.warning),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
                onPressed: controller.busy ? null : controller.refresh,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Refresh controller status')),
          ])),
    ]);
  }
}

class SetupScreen extends StatefulWidget {
  const SetupScreen(
      {required this.controller, required this.profileController, super.key});
  final PiController controller;
  final FarmProfileController profileController;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final TextEditingController _address;
  late final TextEditingController _token;
  bool _hideToken = true;

  @override
  void initState() {
    super.initState();
    _address = TextEditingController(text: widget.controller.endpoint ?? '');
    _token = TextEditingController();
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    await widget.controller.connect(address: _address.text, token: _token.text);
    if (!mounted) return;
    if (widget.controller.connected) _token.clear();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isHindi = widget.profileController.profile.setupLanguage == 'hi';
    String text(String english, String hindi) => isHindi ? hindi : english;
    if (_address.text.isEmpty && controller.endpoint != null) {
      _address.text = controller.endpoint!;
    }
    return ListView(padding: EdgeInsets.zero, children: [
      PageHeader(
          title: text('Connect farm controller', 'Farm controller jodein'),
          subtitle: text('Set up a private connection',
              'Private connection set up karein')),
      Padding(
          padding: const EdgeInsets.fromLTRB(20, 3, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                  color: const Color(0xFFE9F0E4),
                  borderRadius: BorderRadius.circular(19)),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.router_outlined, color: _forest),
                const SizedBox(width: 11),
                Expanded(
                    child: Text(
                        text(
                            'Connect from anywhere over HTTPS (Cloudflare Tunnel / Zoho Catalyst) or use http://<hub-ip>:8080 on local Wi-Fi. No Raspberry Pi or Tailscale required.',
                            'Kahin se bhi HTTPS link (Cloudflare / Zoho Catalyst) ya local Wi-Fi IP (http://<ip>:8080) se jodein. Raspberry Pi ya Tailscale ki zaroorat nahi.'),
                        style: const TextStyle(
                            color: _ink, fontSize: 13, height: 1.4))),
              ]),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: isHindi ? 'hi' : 'en',
              decoration: InputDecoration(
                  labelText: text('Language', 'Bhasha'),
                  prefixIcon: const Icon(Icons.language_outlined)),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'hi', child: Text('Hindi')),
              ],
              onChanged: (value) async {
                if (value == null) return;
                await widget.profileController.setSetupLanguage(value);
                if (mounted) setState(() {});
              },
            ),
            const SizedBox(height: 14),
            Text(text('Farm controller address', 'Farm controller ka address'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextField(
              controller: _address,
              autocorrect: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                  hintText: 'https://agrimind.neeshant.in',
                  prefixIcon: Icon(Icons.link_rounded)),
            ),
            const SizedBox(height: 14),
            Text(text('Private connection key', 'Niji connection key'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextField(
              controller: _token,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: _hideToken,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _connect(),
              decoration: InputDecoration(
                hintText: controller.configured
                    ? 'Saved securely — enter again to replace'
                    : 'Ask the person who set up the controller for this key',
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                    tooltip: _hideToken ? 'Show key' : 'Hide key',
                    onPressed: () => setState(() => _hideToken = !_hideToken),
                    icon: Icon(_hideToken
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined)),
              ),
            ),
            const SizedBox(height: 15),
            SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: controller.busy ? null : _connect,
                  icon: controller.busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.sync_rounded),
                  label: Text(controller.busy
                      ? text('Testing connection…',
                          'Connection check ho raha hai…')
                      : text('Save securely & test connection',
                          'Surakshit save karke connection check karein')),
                )),
            if (controller.message != null) ...[
              const SizedBox(height: 12),
              NoticeCard(
                  text: controller.message!,
                  icon: Icons.check_circle_outline,
                  tone: NoticeTone.info),
            ],
            if (controller.lastError != null) ...[
              const SizedBox(height: 12),
              NoticeCard(
                  text: controller.lastError!,
                  icon: Icons.warning_amber_rounded,
                  tone: NoticeTone.warning),
            ],
            const SizedBox(height: 20),
            Text(text('Before connecting', 'Jodne se pehle'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            _SetupStep(
                number: '1',
                title: text(
                    'Enter your AgriMind Hub HTTPS URL (works anywhere on 4G/5G) or your local Wi-Fi address.',
                    'Apna AgriMind Hub HTTPS URL (jo kahin se bhi 4G/5G par chalta hai) ya local Wi-Fi address daalein.')),
            _SetupStep(
                number: '2',
                title: text(
                    'Enter the farm controller address and private connection key.',
                    'Farm controller ka address aur niji connection key daalein.')),
            _SetupStep(
                number: '3',
                title: text(
                    'Tap “Save and test”. Pump controls stay locked until the controller reports current, confirmed safety checks.',
                    '“Save and test” dabayein. Controller ke current aur confirmed safety check bhejne tak pump controls band rahenge.')),
            const SizedBox(height: 14),
            const NoticeCard(
                text:
                    'If the address starts with http://, data is not encrypted. Use it only on a trusted local farm network. HTTPS is safer.',
                icon: Icons.lock_outline,
                tone: NoticeTone.warning),
            if (controller.configured) ...[
              const SizedBox(height: 15),
              OutlinedButton.icon(
                onPressed: controller.busy
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                                  title: const Text('Remove saved connection?'),
                                  content: const Text(
                                      'This deletes the saved address and key from this phone only. It does not change the farm controller.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('Keep')),
                                    FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('Remove'))
                                  ],
                                ));
                        if (confirmed == true) {
                          await controller.disconnect();
                          _address.clear();
                          _token.clear();
                        }
                      },
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('Forget saved connection'),
                style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF9C3F32),
                    minimumSize: const Size(48, 48)),
              ),
            ],
            const SizedBox(height: 10),
            Text(
                'Last checked: ${controller.checkedAt == null ? 'not checked' : _formatTime(controller.checkedAt)}',
                style: const TextStyle(fontSize: 11.5, color: _muted)),
          ])),
    ]);
  }
}

class _SetupStep extends StatelessWidget {
  const _SetupStep({required this.number, required this.title});
  final String number;
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              width: 25,
              height: 25,
              alignment: Alignment.center,
              decoration:
                  const BoxDecoration(color: _forest, shape: BoxShape.circle),
              child: Text(number,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800))),
          const SizedBox(width: 10),
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(title,
                      style: const TextStyle(
                          color: _muted, fontSize: 14, height: 1.45)))),
        ]),
      );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(
      {required this.title, this.actionLabel, this.onAction, super.key});
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800))),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ]);
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.controller, required this.onSetup});
  final PiController controller;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final connected = controller.connected;
    final recent = connected && controller.snapshot?.hasFreshTimestamp == true;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _line)),
      child: Row(children: [
        Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: connected
                    ? const Color(0xFFE8F1DE)
                    : const Color(0xFFFFF0DB),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(
                connected ? Icons.router_rounded : Icons.router_outlined,
                color: connected ? _forest : const Color(0xFF94632B))),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              !connected
                  ? 'Farm controller not connected'
                  : recent
                      ? 'Connected · recent update'
                      : 'Connected · update may be old',
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 3),
          Text(
              connected
                  ? 'Last update ${_formatTime(controller.snapshot?.updatedAt)}'
                  : 'Connect to see current farm information',
              style: const TextStyle(color: _muted, fontSize: 13)),
        ])),
        TextButton(
            onPressed: onSetup, child: Text(connected ? 'Manage' : 'Set up')),
      ]),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.label, required this.good});
  final String label;
  final bool good;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(
              good
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: good ? const Color(0xFF54813F) : const Color(0xFFAB9270)),
          const SizedBox(width: 9),
          Expanded(
              child: Text(label,
                  style: const TextStyle(fontSize: 12.5, color: _ink))),
          Text(good ? 'OK' : 'CHECK',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: good
                      ? const Color(0xFF54813F)
                      : const Color(0xFF9B7650))),
        ]),
      );
}

class _StatusLine extends StatelessWidget {
  const _StatusLine(
      {required this.icon,
      required this.title,
      required this.status,
      required this.good});
  final IconData icon;
  final String title;
  final String status;
  final bool good;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Icon(icon, size: 19, color: _forest),
          const SizedBox(width: 10),
          Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 13))),
          _Pill(
              text: status,
              color: good ? const Color(0xFFE9F2DE) : const Color(0xFFFFEFD8),
              foreground: good ? _forest : const Color(0xFF87551F)),
        ]),
      );
}

class _Pill extends StatelessWidget {
  const _Pill(
      {required this.text, required this.color, required this.foreground});
  final String text;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(30)),
        child: Text(text,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: foreground,
                letterSpacing: 0.35)),
      );
}

enum NoticeTone { info, warning }

class NoticeCard extends StatelessWidget {
  const NoticeCard(
      {required this.text, required this.icon, required this.tone, super.key});
  final String text;
  final IconData icon;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final warning = tone == NoticeTone.warning;
    final bg = warning ? const Color(0xFFFFF2E0) : const Color(0xFFEAF0E5);
    final fg = warning ? const Color(0xFF7D542A) : _forest;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 19, color: fg),
        const SizedBox(width: 9),
        Expanded(
            child: Text(text,
                style: TextStyle(color: fg, fontSize: 14, height: 1.45))),
      ]),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: _muted, fontSize: 12))),
          const SizedBox(width: 12),
          Flexible(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      color: _ink, fontSize: 12, fontWeight: FontWeight.w700))),
        ]),
      );
}

String _titleCase(String value) => value.isEmpty
    ? 'Unknown'
    : '${value[0].toUpperCase()}${value.substring(1).toLowerCase()}';

String _safetyLabel(PiSnapshot data) {
  if (!data.hasFreshTimestamp) return 'Old update';
  if (data.safetyLatched || !data.interlocksOk || data.faults.isNotEmpty) {
    return 'Attention';
  }
  return 'Reported clear';
}

String _formatTime(DateTime? value) {
  if (value == null) return 'Not available';
  final local = value.toLocal();
  final h = local.hour.toString().padLeft(2, '0');
  final m = local.minute.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return '$d/$month/${local.year} $h:$m';
}

class SoilMoistureCard extends StatelessWidget {
  const SoilMoistureCard({super.key, required this.reading});

  final PiSoilMoistureReading? reading;

  @override
  Widget build(BuildContext context) {
    final value = reading;
    final hasEstimate = value != null &&
        value.freshness != PiSoilFreshness.unavailable &&
        value.estimatedPercent != null;
    final isFresh = value?.freshness == PiSoilFreshness.fresh && hasEstimate;
    final isStale = value?.freshness == PiSoilFreshness.stale && hasEstimate;
    final stateColor = isFresh
        ? const Color(0xFF668A44)
        : isStale
            ? const Color(0xFFB87134)
            : _muted;
    final category = switch (value?.category) {
      'dry' => 'Dry range',
      'moist' => 'Moist range',
      'wet' => 'Wet range',
      _ => 'Range not known',
    };
    final age = value?.ageSeconds;
    final updated = age == null
        ? 'Update time unavailable'
        : age <= 1
            ? 'Updated just now'
            : age < 60
                ? 'Updated ${age}s ago'
                : age < 3600
                    ? 'Updated ${age ~/ 60} min ago'
                    : 'Updated ${age ~/ 3600} hr ago';
    final headline = !hasEstimate
        ? 'No fresh reading'
        : isStale
            ? 'Last estimate: ${value.estimatedPercent}%'
            : '${value.estimatedPercent}%';
    final status = !hasEstimate
        ? 'Waiting for sensor data'
        : isStale
            ? 'Stale · $updated'
            : '$category · $updated';
    final calibration = hasEstimate
        ? 'Sensor value ${value.rawAdc} · ${value.wetAdc} wet / ${value.dryAdc} dry calibration'
        : 'No value is filled in when sensor data is missing.';
    final caveat = isStale
        ? 'This is an old estimate, not a current field reading.'
        : 'Estimate only; soil and probe placement affect accuracy.';

    return Container(
      constraints: const BoxConstraints(minHeight: 148),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFF668A44).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(Icons.water_drop_outlined,
                color: Color(0xFF668A44), size: 20),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Soil moisture estimate',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: _muted,
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 10),
        Text(headline,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 16,
                height: 1.2,
                fontWeight: FontWeight.w800,
                color: _ink)),
        const SizedBox(height: 4),
        Text(status,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: stateColor,
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Text(calibration,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style:
                const TextStyle(color: _muted, fontSize: 11.5, height: 1.25)),
        const SizedBox(height: 3),
        Text(caveat,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style:
                const TextStyle(color: _muted, fontSize: 11.5, height: 1.25)),
      ]),
    );
  }
}

class _AlexaVoiceBar extends StatelessWidget {
  const _AlexaVoiceBar({required this.voice, required this.controller});
  final VoiceAssistantController voice;
  final PiController controller;

  Future<void> _openTypePrompt(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hey AgriMind Assistant'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Bol/Likhein: Pump ON, Status, Leaf check, ya sawal',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Ask'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text != null && text.isNotEmpty) {
      await voice.runCommand(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[voice, controller]),
      builder: (context, _) {
        final active = voice.handsFreeEnabled || voice.isListening || voice.isAwake;
        final micLive = controller.liveMicActive;
        return Container(
          margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF173D30) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? _leaf : _line,
              width: active ? 1.5 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x10173D30),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              InkWell(
                onTap: voice.listenOnceNow,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: active ? _leaf : const Color(0xFFE7F0D8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    voice.isProcessing
                        ? Icons.graphic_eq_rounded
                        : (voice.isListening ? Icons.mic_rounded : Icons.mic_none_rounded),
                    color: _forest,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => _openTypePrompt(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        voice.handsFreeEnabled
                            ? (voice.isAwake ? 'AgriMind Awake!' : 'Listening: "Hey AgriMind"')
                            : 'Voice: "Hey AgriMind"',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: active ? Colors.white : _ink,
                        ),
                      ),
                      Text(
                        voice.error ?? voice.lastReply,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: active ? const Color(0xFFDCE7D8) : _muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: micLive
                    ? 'Stop Live Farm Mic'
                    : 'Live Mic: Phone se Farm Speaker par bolen',
                visualDensity: VisualDensity.compact,
                onPressed: controller.toggleLiveMic,
                icon: Icon(
                  micLive ? Icons.campaign_rounded : Icons.campaign_outlined,
                  size: 20,
                  color: micLive
                      ? const Color(0xFFE11D48)
                      : (active ? _leaf : _forest),
                ),
              ),
              IconButton(
                tooltip: voice.speakRepliesEnabled ? 'Mute voice reply' : 'Unmute voice reply',
                visualDensity: VisualDensity.compact,
                onPressed: voice.toggleSpeakReplies,
                icon: Icon(
                  voice.speakRepliesEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  size: 19,
                  color: active ? _leaf : _muted,
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(52, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: voice.handsFreeEnabled ? _leaf : _forest,
                  foregroundColor: voice.handsFreeEnabled ? _forest : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                onPressed: voice.toggleHandsFree,
                child: Text(
                  voice.handsFreeEnabled ? 'Alexa ON' : 'Wake',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
