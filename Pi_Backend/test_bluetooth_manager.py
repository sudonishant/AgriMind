import subprocess
import unittest
import wave
from types import SimpleNamespace
from unittest.mock import patch

from bluetooth_manager import BluetoothAudioManager

MAC = "AA:BB:CC:DD:EE:FF"
OTHER = "11:22:33:44:55:66"

# Tests must not depend on the host having BlueZ/PipeWire installed: inject a
# deterministic executable finder so the suite behaves identically on a developer
# laptop, a Raspberry Pi, and a bare CI container.
FAKE_BINARIES = {
    # bluetoothctl resolves to a PATH-style name so the fake runners' command
    # keys stay readable; audio helpers resolve to absolute paths.
    "bluetoothctl": "bluetoothctl",
    "pactl": "/usr/bin/pactl",
    "paplay": "/usr/bin/paplay",
    "pw-play": "/usr/bin/pw-play",
    "aplay": "/usr/bin/aplay",
    "espeak-ng": "/usr/bin/espeak-ng",
    "espeak": "/usr/bin/espeak",
}


def fake_which(name):
    return FAKE_BINARIES.get(name)


CONTROLLER_ON = "Controller AA:BB:CC:DD:EE:00\n\tName: test-host\n\tPowered: yes\n"

SINK_INFO = f"""Device {MAC}\n\tName: Speaker\n\tPaired: yes\n\tConnected: yes\n\tUUID: 0000110b-0000-1000-8000-00805f9b34fb\n"""
NON_SINK = f"Device {OTHER}\n\tName: Keyboard\n\tPaired: yes\n\tConnected: no\n\tUUID: 00001124-0000-1000-8000-00805f9b34fb\n"


class FakeRunner:
    def __init__(self, responses=None):
        self.responses = responses or {}
        self.calls = []

    def __call__(self, args, **kwargs):
        self.calls.append((list(args), kwargs))
        if tuple(args) == ("bluetoothctl", "show"):
            return SimpleNamespace(stdout=self.responses.get(tuple(args), CONTROLLER_ON), returncode=0)
        value = self.responses.get(tuple(args), "")
        if isinstance(value, Exception):
            raise value
        if isinstance(value, tuple):
            if value[1] != 0 and kwargs.get("check"):
                raise subprocess.CalledProcessError(value[1], list(args), output=value[0], stderr="pairing failed")
            return SimpleNamespace(stdout=value[0], returncode=value[1])
        return SimpleNamespace(stdout=value, returncode=0)


class FakeAudioRunner:
    def __init__(self):
        self.calls = []
        self.sink_output = f'''Sink #3
    State: RUNNING
    Name: bluez_output.AA_BB_CC_DD_EE_FF.a2dp-sink
    Description: Test Bluetooth speaker
    Properties:
        api.bluez5.address = "{MAC}"
        device.profile = "a2dp-sink"
'''

    def __call__(self, args, **kwargs):
        self.calls.append((list(args), kwargs))
        if args == ["bluetoothctl", "show"]:
            return SimpleNamespace(stdout=CONTROLLER_ON, returncode=0)
        if args == ["bluetoothctl", "info", MAC]:
            return SimpleNamespace(stdout=SINK_INFO, returncode=0)
        if args == ["/usr/bin/pactl", "list", "sinks"]:
            return SimpleNamespace(stdout=self.sink_output, returncode=0)
        if args == ["/usr/bin/espeak-ng", "--voices"]:
            return SimpleNamespace(
                stdout="Pty Language Age/Gender VoiceName File OtherLangs\n 5 en-gb 2 M English en-gb\n 5 hi 2 M Hindi hi\n",
                returncode=0,
            )
        if args and args[0] == "/usr/bin/espeak-ng" and "-w" in args:
            output_path = args[args.index("-w") + 1]
            with wave.open(output_path, "wb") as audio:
                audio.setnchannels(1)
                audio.setsampwidth(2)
                audio.setframerate(8000)
                audio.writeframes(b"\x00\x00" * 800)
            return SimpleNamespace(stdout="", returncode=0)
        if args and args[0] == "/usr/bin/paplay":
            with wave.open(args[-1], "rb") as audio:
                assert audio.getnframes() > 0
            return SimpleNamespace(stdout="", returncode=0)
        return SimpleNamespace(stdout="", returncode=0)


class DisconnectedAudioRunner(FakeAudioRunner):
    def __call__(self, args, **kwargs):
        if args == ["bluetoothctl", "info", MAC]:
            return SimpleNamespace(stdout=SINK_INFO.replace("Connected: yes", "Connected: no"), returncode=0)
        return super().__call__(args, **kwargs)


class MissingSinkRunner(FakeAudioRunner):
    def __call__(self, args, **kwargs):
        if args == ["/usr/bin/pactl", "list", "sinks"]:
            return SimpleNamespace(stdout="", returncode=0)
        return super().__call__(args, **kwargs)


class BluetoothManagerTests(unittest.TestCase):
    def test_successful_empty_scan_is_distinct_from_command_failure(self):
        empty = FakeRunner({
            ("bluetoothctl", "--timeout", "6", "scan", "on"): "",
            ("bluetoothctl", "devices"): "",
        })
        self.assertEqual(BluetoothAudioManager(runner=empty, executable_finder=fake_which).scan(6), [])

        failed = FakeRunner({
            ("bluetoothctl", "--timeout", "6", "scan", "on"):
                subprocess.TimeoutExpired(["bluetoothctl"], 7),
        })
        with self.assertRaisesRegex(RuntimeError, "command_timeout"):
            BluetoothAudioManager(runner=failed, executable_finder=fake_which).scan(6)

    def test_parse_and_scan_filters_audio_sink_and_sanitizes(self):
        fake = FakeRunner({
            ("bluetoothctl", "--timeout", "6", "scan", "on"): "",
            ("bluetoothctl", "devices"): f"Device {MAC.lower()} Good\nDevice bad Not valid\n",
            ("bluetoothctl", "info", MAC): SINK_INFO,
        })
        manager = BluetoothAudioManager(runner=fake, executable_finder=fake_which)
        found = manager.scan(6)
        self.assertEqual(found[0]["mac"], MAC)
        self.assertTrue(found[0]["audio_sink"])
        scan_calls = [(args, kwargs) for args, kwargs in fake.calls
                      if args == ["bluetoothctl", "--timeout", "6", "scan", "on"]]
        self.assertEqual(len(scan_calls), 1)
        self.assertLessEqual(scan_calls[0][1]["timeout"], 7)

    def test_non_sink_rejected_without_action_and_mac_validated(self):
        fake = FakeRunner({("bluetoothctl", "info", OTHER): NON_SINK})
        manager = BluetoothAudioManager(runner=fake, executable_finder=fake_which)
        self.assertEqual(manager.connect(OTHER), {"ok": False, "error": "unknown_or_not_audio_sink"})
        self.assertEqual(manager.connect("not-a-mac"), {"ok": False, "error": "invalid_address"})
        self.assertFalse(any(call[0][0:3] == ["bluetoothctl", "connect", OTHER] for call in fake.calls))

    def test_pair_verifies_result_and_does_not_leak_stderr(self):
        failed = FakeRunner({("bluetoothctl", "info", MAC): SINK_INFO,
            ("bluetoothctl", "--timeout", "12", "pair", MAC): ("", 1)})
        result = BluetoothAudioManager(runner=failed, executable_finder=fake_which).pair(MAC)
        self.assertEqual(result, {"ok": False, "error": "bluetooth_command_failed"})
        self.assertNotIn("stderr", str(result))

    def test_connect_requires_paired_and_verifies_connected_state(self):
        unpaired = SINK_INFO.replace("Paired: yes", "Paired: no")
        fake = FakeRunner({("bluetoothctl", "info", MAC): unpaired})
        self.assertEqual(BluetoothAudioManager(runner=fake, executable_finder=fake_which).connect(MAC), {"ok": False, "error": "device_not_paired"})
        self.assertFalse(any(" connect " in " ".join(c[0]) for c in fake.calls))

    def test_no_shell_and_bounded_timeout(self):
        fake = FakeRunner({("bluetoothctl", "info", MAC): SINK_INFO,
            ("bluetoothctl", "--timeout", "12", "disconnect", MAC): "",
        })
        BluetoothAudioManager(runner=fake, executable_finder=fake_which).disconnect(MAC)
        for args, kwargs in fake.calls:
            self.assertIsInstance(args, list)
            self.assertNotIn("shell", kwargs)
            self.assertIn("timeout", kwargs)

    def test_unavailable_audio_stack_is_fail_closed(self):
        fake = FakeRunner()
        manager = BluetoothAudioManager(runner=fake, executable_finder=lambda _: None)
        result = manager.available_sounds()
        self.assertFalse(result["playback_available"])
        self.assertEqual(result["choices"], [])

    def test_playback_is_manual_only_and_requires_connected_sink(self):
        fake = FakeRunner({("bluetoothctl", "info", MAC): SINK_INFO})
        # Bluetooth control exists but no audio playback stack is installed.
        manager = BluetoothAudioManager(
            runner=fake, executable_finder=lambda name: "bluetoothctl" if name == "bluetoothctl" else None
        )
        self.assertFalse(any("play" in " ".join(c[0]) for c in fake.calls))
        self.assertEqual(manager.play_test(MAC, "tone_440"), {"ok": False, "error": "playback_unavailable"})
        self.assertFalse(any("play" in " ".join(c[0]) for c in fake.calls))

    def test_parser_does_not_accept_non_audio_uuid(self):
        parsed = BluetoothAudioManager.parse_info(NON_SINK)
        self.assertFalse(parsed["audio_sink"])
        self.assertEqual(BluetoothAudioManager.canonical_mac("aa:bb:cc:dd:ee:ff"), MAC)
        self.assertIsNone(BluetoothAudioManager.canonical_mac("aa:bb:cc"))

    def test_manual_tone_and_voice_only_play_to_explicit_verified_a2dp_sink(self):
        fake = FakeAudioRunner()
        manager = BluetoothAudioManager(runner=fake, executable_finder=fake_which)

        options = manager.available_sounds()
        self.assertTrue(options["playback_available"])
        self.assertIn("tone_440", [choice["id"] for choice in options["choices"]])
        choice_ids = [choice["id"] for choice in options["choices"]]
        self.assertIn("voice_hi_intruder", choice_ids)
        self.assertIn("voice_tiger_roar", choice_ids)
        self.assertFalse(any(args[0] == "/usr/bin/paplay" for args, _ in fake.calls))

        result = manager.play_test(MAC, "voice_hi_intruder", "hi")
        self.assertTrue(result["ok"])
        tone_result = manager.play_test(MAC, "tone_440")
        self.assertTrue(tone_result["ok"])
        playback = [args for args, _ in fake.calls if args[0] == "/usr/bin/paplay"]
        self.assertEqual(len(playback), 2)
        self.assertTrue(playback[0][1].startswith("--device=bluez_output."))
        self.assertTrue(all("shell" not in kwargs for _, kwargs in fake.calls))


if __name__ == "__main__":
    unittest.main()
