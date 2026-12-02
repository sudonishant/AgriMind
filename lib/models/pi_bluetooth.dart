class PiBluetoothDevice {
  const PiBluetoothDevice({
    required this.address,
    required this.name,
    required this.audioSink,
    required this.paired,
    required this.connected,
  });

  final String address;
  final String name;
  final bool audioSink;
  final bool paired;
  final bool connected;

  factory PiBluetoothDevice.fromJson(Map<String, dynamic> json) {
    final address = json['mac'];
    final name = json['name'];
    if (address is! String ||
        !RegExp(r'^[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}$').hasMatch(address) ||
        name is! String ||
        json['audio_sink'] != true) {
      throw const FormatException(
          'The Pi returned an unsupported Bluetooth device.');
    }
    return PiBluetoothDevice(
      address: address.toUpperCase(),
      name: name,
      audioSink: true,
      paired: json['paired'] == true,
      connected: json['connected'] == true,
    );
  }
}

class PiBluetoothSoundChoice {
  const PiBluetoothSoundChoice({
    required this.id,
    required this.label,
    required this.kind,
    this.voiceId,
  });

  final String id;
  final String label;
  final String kind;
  final String? voiceId;

  bool get isVoice => kind == 'voice';

  factory PiBluetoothSoundChoice.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    final kind = json['kind'];
    if (id is! String ||
        id.isEmpty ||
        label is! String ||
        (kind != 'tone' && kind != 'voice')) {
      throw const FormatException('The Pi returned an invalid sound choice.');
    }
    return PiBluetoothSoundChoice(
      id: id,
      label: label,
      kind: kind as String,
      voiceId: json['voice_id'] is String ? json['voice_id'] as String : null,
    );
  }
}

class PiBluetoothStatus {
  const PiBluetoothStatus({
    required this.address,
    required this.powered,
    required this.pairedDevices,
    required this.playbackAvailable,
    required this.soundChoices,
    this.playbackReason,
  });

  final String? address;
  final bool? powered;
  final List<PiBluetoothDevice> pairedDevices;
  final bool playbackAvailable;
  final List<PiBluetoothSoundChoice> soundChoices;
  final String? playbackReason;

  factory PiBluetoothStatus.fromJson(Map<String, dynamic> json) {
    final adapter = json['adapter'];
    final devices = json['paired_devices'];
    final audio = json['audio'];
    if (adapter is! Map<String, dynamic> ||
        devices is! List ||
        audio is! Map<String, dynamic>) {
      throw const FormatException(
          'The Pi returned an invalid Bluetooth status.');
    }
    final choices = audio['choices'];
    if (choices is! List) {
      throw const FormatException(
          'The Pi returned invalid Bluetooth audio options.');
    }
    return PiBluetoothStatus(
      address:
          adapter['address'] is String ? adapter['address'] as String : null,
      powered: adapter['powered'] is bool ? adapter['powered'] as bool : null,
      pairedDevices: List<PiBluetoothDevice>.unmodifiable(
        devices
            .whereType<Map<String, dynamic>>()
            .map(PiBluetoothDevice.fromJson),
      ),
      playbackAvailable: audio['playback_available'] == true,
      playbackReason:
          audio['reason'] is String ? audio['reason'] as String : null,
      soundChoices: List<PiBluetoothSoundChoice>.unmodifiable(
        choices
            .whereType<Map<String, dynamic>>()
            .map(PiBluetoothSoundChoice.fromJson),
      ),
    );
  }
}
