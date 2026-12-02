import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/bluetooth_speaker_screen.dart';
import 'package:agrimind_v2/controllers/pi_controller.dart';
import 'package:agrimind_v2/models/pi_bluetooth.dart';

class FakePiController extends PiController {
  FakePiController({this.emptyScan = false, this.failedScan = false}) {
    configured = true;
    bluetoothStatus = PiBluetoothStatus(
      address: '00:11:22:33:44:55',
      powered: true,
      pairedDevices: emptyScan
          ? const <PiBluetoothDevice>[]
          : const <PiBluetoothDevice>[
              PiBluetoothDevice(
                address: 'AA:BB:CC:DD:EE:FF',
                name: 'Farm speaker',
                audioSink: true,
                paired: true,
                connected: true,
              ),
            ],
      playbackAvailable: true,
      soundChoices: <PiBluetoothSoundChoice>[
        PiBluetoothSoundChoice(
          id: 'tone_440',
          label: 'Test tone 440 Hz',
          kind: 'tone',
        ),
      ],
    );
  }

  final bool emptyScan;
  final bool failedScan;

  int statusReads = 0;
  int scans = 0;
  int pairs = 0;
  int connects = 0;
  int disconnects = 0;
  int playbacks = 0;

  @override
  Future<void> refreshBluetoothStatus() async {
    statusReads++;
  }

  @override
  Future<void> scanBluetooth() async {
    scans++;
    if (failedScan) {
      bluetoothError =
          'Bluetooth scan failed. Check that the controller is reachable and tap “Find speakers” to retry.';
      bluetoothScanCompleted = false;
    } else {
      bluetoothScanResults = emptyScan
          ? const <PiBluetoothDevice>[]
          : const <PiBluetoothDevice>[
              PiBluetoothDevice(
                address: 'AA:BB:CC:DD:EE:FF',
                name: 'Farm speaker',
                audioSink: true,
                paired: true,
                connected: true,
              ),
            ];
      bluetoothScanCompleted = true;
      bluetoothMessage =
          emptyScan ? null : 'Found 1 speaker(s). Choose Pair or Connect.';
    }
    notifyListeners();
  }

  @override
  Future<void> pairBluetoothDevice(String address) async {
    pairs++;
  }

  @override
  Future<void> connectBluetoothDevice(String address) async {
    connects++;
  }

  @override
  Future<void> disconnectBluetoothDevice(String address) async {
    disconnects++;
  }

  @override
  Future<void> playBluetoothTest(
      String address, PiBluetoothSoundChoice choice) async {
    playbacks++;
  }
}

void main() {
  testWidgets('opening Bluetooth settings never scans, pairs or plays audio',
      (tester) async {
    final controller = FakePiController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: BluetoothSpeakerScreen(controller: controller, onSetup: () {})),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Speaker settings'), findsOneWidget);
    expect(find.textContaining('Nothing plays by itself'), findsOneWidget);
    expect(find.text('Find speakers'), findsOneWidget);
    expect(find.text('Farm speaker'), findsOneWidget);
    expect(controller.statusReads, 1);
    expect(controller.scans, 0);
    expect(controller.pairs, 0);
    expect(controller.connects, 0);
    expect(controller.disconnects, 0);
    expect(controller.playbacks, 0);
    controller.dispose();
  });

  testWidgets('successful empty scan shows no-speaker message', (tester) async {
    final controller = FakePiController(emptyScan: true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: BluetoothSpeakerScreen(controller: controller, onSetup: () {})),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No speaker found.'), findsNothing);
    await tester.ensureVisible(find.text('Find speakers'));
    await tester.tap(find.text('Find speakers'));
    await tester.pump();
    expect(find.textContaining('No speaker found.'), findsOneWidget);
    expect(find.textContaining('Bluetooth scan failed.'), findsNothing);
    controller.dispose();
  });

  testWidgets('failed scan shows one retry message and not no-speaker state',
      (tester) async {
    final controller = FakePiController(failedScan: true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: BluetoothSpeakerScreen(controller: controller, onSetup: () {})),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Find speakers'));
    await tester.tap(find.text('Find speakers'));
    await tester.pump();
    expect(find.textContaining('Bluetooth scan failed.'), findsOneWidget);
    expect(find.textContaining('No speaker found.'), findsNothing);
    expect(find.text('That action did not work.'), findsNothing);
    controller.dispose();
  });
}
