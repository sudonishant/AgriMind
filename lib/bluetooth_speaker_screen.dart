import 'package:flutter/material.dart';

import 'controllers/pi_controller.dart';
import 'models/pi_bluetooth.dart';

const _btGreen = Color(0xFF173D30);
const _btInk = Color(0xFF20372E);
const _btMuted = Color(0xFF6A786F);
const _btLine = Color(0xFFE4EAE2);

class BluetoothSpeakerScreen extends StatefulWidget {
  const BluetoothSpeakerScreen(
      {required this.controller, required this.onSetup, super.key});

  final PiController controller;
  final VoidCallback onSetup;

  @override
  State<BluetoothSpeakerScreen> createState() => _BluetoothSpeakerScreenState();
}

class _BluetoothSpeakerScreenState extends State<BluetoothSpeakerScreen> {
  String _selectedKind = 'tone';
  String? _selectedChoiceId;
  String? _selectedAddress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.refreshBluetoothStatus();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          final status = controller.bluetoothStatus;
          final devices = _devices(status, controller.bluetoothScanResults);
          final connected = devices.where((item) => item.connected).toList();
          final choices =
              status?.soundChoices ?? const <PiBluetoothSoundChoice>[];
          final kinds = choices.map((item) => item.kind).toSet().toList();
          final kind = kinds.contains(_selectedKind)
              ? _selectedKind
              : kinds.isEmpty
                  ? null
                  : kinds.first;
          final currentChoices = kind == null
              ? const <PiBluetoothSoundChoice>[]
              : choices.where((item) => item.kind == kind).toList();
          final choice = currentChoices
                  .where((item) => item.id == _selectedChoiceId)
                  .firstOrNull ??
              (currentChoices.isEmpty ? null : currentChoices.first);
          final selectedSpeaker = connected
                  .where((item) => item.address == _selectedAddress)
                  .firstOrNull ??
              (connected.isEmpty ? null : connected.first);

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              _infoCard(
                icon: Icons.bluetooth_audio_rounded,
                title: 'Speaker settings',
                text:
                    'Find and connect a Bluetooth speaker here. Nothing plays by itself. Seeing a person or animal will not play a sound or start farm equipment.',
              ),
              const SizedBox(height: 12),
              if (!controller.configured) ...[
                _notice('Connect the farm controller to manage a speaker.',
                    warning: true),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.onSetup,
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Connect farm controller'),
                  ),
                ),
              ] else ...[
                _liveMicCard(controller),
                const SizedBox(height: 12),
                _adapterCard(status, controller),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: controller.bluetoothBusy
                      ? null
                      : controller.scanBluetooth,
                  icon: controller.bluetoothScanning
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.search_rounded),
                  label: Text(controller.bluetoothScanning
                      ? 'Looking for speakers…'
                      : 'Find speakers'),
                ),
                const SizedBox(height: 16),
                const Text('Available speakers',
                    style: TextStyle(
                        color: _btInk,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (controller.bluetoothScanCompleted &&
                    devices.isEmpty &&
                    controller.bluetoothError == null)
                  _notice(
                      'No speaker found. Turn it on and put it in pairing mode, then tap “Find speakers”.')
                else
                  ...devices.map((device) => _deviceCard(device, controller)),
                if (controller.bluetoothError case final error?) ...[
                  const SizedBox(height: 9),
                  _notice(_friendlyBluetoothError(error), warning: true),
                ],
                if (controller.bluetoothMessage case final message?) ...[
                  const SizedBox(height: 9),
                  _notice(message),
                ],
                const SizedBox(height: 18),
                const Text('Choose a sound',
                    style: TextStyle(
                        color: _btInk,
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text(
                  'The speaker plays only when you tap the test button. Connecting, searching and camera sightings never play a sound.',
                  style: TextStyle(color: _btMuted, height: 1.45, fontSize: 14),
                ),
                const SizedBox(height: 10),
                if (status == null)
                  _notice('Loading sound choices…')
                else if (!status.playbackAvailable)
                  _notice(_playbackReason(status.playbackReason), warning: true)
                else if (choices.isEmpty)
                  _notice('No sounds are available on the farm controller.',
                      warning: true)
                else ...[
                  if (kinds.length > 1)
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>('bluetooth-kind-$kind'),
                      initialValue: kind,
                      decoration:
                          const InputDecoration(labelText: 'Sound type'),
                      items: kinds
                          .map((value) => DropdownMenuItem(
                                value: value,
                                child:
                                    Text(value == 'voice' ? 'Voice' : 'Beep'),
                              ))
                          .toList(),
                      onChanged: controller.bluetoothBusy
                          ? null
                          : (value) => setState(() {
                                _selectedKind = value ?? 'tone';
                                _selectedChoiceId = null;
                              }),
                    ),
                  const SizedBox(height: 9),
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>('bluetooth-choice-${choice?.id}'),
                    initialValue: choice?.id,
                    decoration: InputDecoration(
                        labelText: kind == 'voice'
                            ? 'Choose a voice'
                            : 'Choose a beep'),
                    items: currentChoices
                        .map((item) => DropdownMenuItem(
                              value: item.id,
                              child: Text(_friendlyChoiceLabel(item),
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: controller.bluetoothBusy
                        ? null
                        : (value) => setState(() => _selectedChoiceId = value),
                  ),
                  if (connected.length > 1) ...[
                    const SizedBox(height: 9),
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>(
                          'bluetooth-speaker-${selectedSpeaker?.address}'),
                      initialValue: selectedSpeaker?.address,
                      decoration:
                          const InputDecoration(labelText: 'Connected speaker'),
                      items: connected
                          .map((item) => DropdownMenuItem(
                                value: item.address,
                                child: Text(item.name,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: controller.bluetoothBusy
                          ? null
                          : (value) => setState(() => _selectedAddress = value),
                    ),
                  ],
                  const SizedBox(height: 11),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: controller.bluetoothBusy ||
                              selectedSpeaker == null ||
                              choice == null
                          ? null
                          : () => controller.playBluetoothTest(
                              selectedSpeaker.address, choice),
                      icon: const Icon(Icons.volume_up_outlined),
                      label: Text(controller.bluetoothBusy
                          ? 'Please wait…'
                          : 'Play a test sound'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'A short sound will play on the connected speaker. This does not turn on alerts.',
                    style: TextStyle(
                        color: _btMuted, fontSize: 13.5, height: 1.45),
                  ),
                ],
              ],
            ],
          );
        },
      );

  Widget _liveMicCard(PiController controller) {
    final active = controller.liveMicActive;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFFFF1F2) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? const Color(0xFFE11D48) : _btLine,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: active
                    ? const Color(0xFFFFE4E6)
                    : const Color(0xFFEAF1E2),
                foregroundColor:
                    active ? const Color(0xFFE11D48) : _btGreen,
                child: Icon(active ? Icons.mic_rounded : Icons.campaign_rounded),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active
                          ? 'Live Mic ON (Speaking to Farm)'
                          : 'Live Mic (Phone -> Farm Speaker)',
                      style: const TextStyle(
                          color: _btInk, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      controller.liveMicStatus ??
                          'Mic ON karke bolen, awaaz direct hub/speaker par jayegi.',
                      style: const TextStyle(color: _btMuted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor:
                    active ? const Color(0xFFE11D48) : _btGreen,
              ),
              onPressed: controller.toggleLiveMic,
              icon: Icon(active ? Icons.stop_rounded : Icons.mic_rounded),
              label: Text(
                  active ? 'Stop Live Mic' : 'Turn ON Live Mic & Speak'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _adapterCard(PiBluetoothStatus? status, PiController controller) {
    final powered = status?.powered == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _btLine),
      ),
      child: Row(children: [
        Icon(Icons.bluetooth_rounded, color: powered ? _btGreen : _btMuted),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                powered
                    ? 'Bluetooth is on'
                    : status?.powered == false
                        ? 'Bluetooth is off'
                        : 'Could not check Bluetooth',
                style: const TextStyle(
                    color: _btInk, fontWeight: FontWeight.w700)),
          ]),
        ),
        IconButton(
          tooltip: 'Refresh speaker status',
          onPressed: controller.bluetoothBusy
              ? null
              : controller.refreshBluetoothStatus,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ]),
    );
  }

  Widget _deviceCard(PiBluetoothDevice device, PiController controller) {
    final action = device.connected
        ? 'Disconnect'
        : device.paired
            ? 'Connect'
            : 'Pair';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _btLine),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const CircleAvatar(
            backgroundColor: Color(0xFFEAF1E2),
            foregroundColor: _btGreen,
            child: Icon(Icons.speaker_outlined),
          ),
          const SizedBox(width: 11),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(device.name.isEmpty ? 'Bluetooth speaker' : device.name,
                  style: const TextStyle(
                      color: _btInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 15)),
              const SizedBox(height: 3),
              Text(
                device.connected
                    ? 'Connected'
                    : device.paired
                        ? 'Paired · ready to connect'
                        : 'Not paired',
                style: const TextStyle(color: _btMuted, fontSize: 13),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 11),
        SizedBox(
          width: double.infinity,
          child: device.connected
              ? OutlinedButton.icon(
                  onPressed: controller.bluetoothBusy
                      ? null
                      : () => _perform(action, device),
                  icon: const Icon(Icons.link_off_rounded),
                  label:
                      Text(controller.bluetoothBusy ? 'Please wait…' : action),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50)),
                )
              : FilledButton.icon(
                  onPressed: controller.bluetoothBusy
                      ? null
                      : () => _perform(action, device),
                  icon: Icon(device.paired
                      ? Icons.link_rounded
                      : Icons.add_link_rounded),
                  label:
                      Text(controller.bluetoothBusy ? 'Please wait…' : action),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50)),
                ),
        ),
      ]),
    );
  }

  Future<void> _perform(String action, PiBluetoothDevice device) async {
    final controller = widget.controller;
    if (action == 'Pair') {
      await controller.pairBluetoothDevice(device.address);
    } else if (action == 'Connect') {
      await controller.connectBluetoothDevice(device.address);
    } else {
      await controller.disconnectBluetoothDevice(device.address);
    }
  }

  Widget _infoCard(
          {required IconData icon,
          required String title,
          required String text}) =>
      Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _btLine),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: _btGreen, size: 20),
            const SizedBox(width: 8),
            Text(title,
                style:
                    const TextStyle(color: _btInk, fontWeight: FontWeight.w800))
          ]),
          const SizedBox(height: 8),
          Text(text,
              style:
                  const TextStyle(color: _btMuted, height: 1.45, fontSize: 14)),
        ]),
      );

  Widget _notice(String text, {bool warning = false}) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: warning ? const Color(0xFFFFF6E7) : const Color(0xFFEAF1E2),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(warning ? Icons.info_outline : Icons.check_circle_outline,
              size: 18, color: warning ? const Color(0xFF875D16) : _btGreen),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: _btInk, height: 1.45, fontSize: 14))),
        ]),
      );

  static List<PiBluetoothDevice> _devices(
      PiBluetoothStatus? status, List<PiBluetoothDevice> scanned) {
    final values = <String, PiBluetoothDevice>{};
    for (final device in status?.pairedDevices ?? const <PiBluetoothDevice>[]) {
      values[device.address] = device;
    }
    for (final device in scanned) {
      values[device.address] = device;
    }
    return values.values.toList(growable: false);
  }

  static String _playbackReason(String? reason) => switch (reason) {
        'bluetooth_sink_unavailable' =>
          'Connect a Bluetooth speaker to the farm controller before playing a test sound.',
        'playback_command_unavailable' =>
          'Test sounds are not set up on this farm controller yet.',
        'playback_stack_unavailable' =>
          'Test sounds are not ready yet. No sound will play until the controller can confirm the speaker connection.',
        _ =>
          'The controller could not confirm that the speaker is ready. Test sound is unavailable.',
      };

  static String _friendlyBluetoothError(String error) {
    final value = error.toLowerCase();
    if (value.contains('bluetooth scan failed')) {
      return 'Bluetooth scan failed. Check that the controller is reachable and tap “Find speakers” to retry.';
    }
    if (value.contains('socketexception') ||
        value.contains('could not be reached') ||
        value.contains('could not reach the farm controller') ||
        value.contains('did not respond in time') ||
        value.contains('tailscale')) {
      return 'Cannot reach the farm controller. Check that your phone and controller are online.';
    }
    if (value.contains('http 404')) {
      return 'Speaker controls are not ready on the farm controller yet.';
    }
    if (value.contains('http 401') || value.contains('http 403')) {
      return 'The controller did not accept this connection. Check its connection settings.';
    }
    if (value.contains('connection was not accepted')) {
      return 'The controller did not accept this connection. Check its connection settings.';
    }
    if (value.contains('device_not_paired') || value.contains('not paired')) {
      return 'Pair the speaker first, then connect it.';
    }
    if (value.contains('not_connected')) {
      return 'Connect the speaker before playing a test sound.';
    }
    if (value.contains('unknown_or_not_audio_sink') ||
        value.contains('unsupported bluetooth device')) {
      return 'This device could not be confirmed as a speaker. Try another device.';
    }
    if (value.contains('playback') || value.contains('sound')) {
      return 'Could not play the test sound. Check that the speaker is connected.';
    }
    if (value.contains('not available on the farm controller yet')) {
      return 'Speaker controls are not ready on the farm controller yet.';
    }
    if (value.contains('reply this app could not read')) {
      return 'Could not read the controller reply. Refresh speaker status and try again.';
    }
    return 'That action did not work. Check that the speaker is on and try again.';
  }

  static String _friendlyChoiceLabel(PiBluetoothSoundChoice choice) {
    if (choice.isVoice) {
      final id = (choice.voiceId ?? '').toLowerCase();
      const voices = <String, String>{
        'en': 'English voice',
        'en-gb': 'English (UK)',
        'en-us': 'English (US)',
        'hi': 'Hindi voice',
        'bn': 'Bengali voice',
        'gu': 'Gujarati voice',
        'kn': 'Kannada voice',
        'ml': 'Malayalam voice',
        'mr': 'Marathi voice',
        'ne': 'Nepali voice',
        'or': 'Odia voice',
        'pa': 'Punjabi voice',
        'ta': 'Tamil voice',
        'te': 'Telugu voice',
        'ur': 'Urdu voice',
      };
      if (voices.containsKey(id)) return voices[id]!;
      final language = id.split('-').first;
      return voices[language] ?? 'Voice ${id.toUpperCase()}';
    }
    return switch (choice.id) {
      'tone_440' => 'Low beep',
      'tone_660' => 'Medium beep',
      'tone_880' => 'High beep',
      _ => 'Test beep',
    };
  }
}
