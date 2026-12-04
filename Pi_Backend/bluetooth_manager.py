"""Fail-closed, testable Bluetooth Audio Sink manager for the Pi."""
from __future__ import annotations

import re
import shutil
import subprocess
import tempfile
import threading
import wave
import math
from pathlib import Path
from typing import Any, Callable, Optional

_MAC_RE = re.compile(r"^[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}$")
_AUDIO_SINK_UUID = "0000110b-0000-1000-8000-00805f9b34fb"
_NAME_LIMIT = 128
_SAFE_ERROR = {
    "invalid_address", "unknown_or_not_audio_sink", "device_not_paired",
    "state_not_verified", "bluetooth_command_failed", "command_timeout",
    "bluetooth_unavailable", "playback_unavailable", "invalid_sound",
    "voice_unavailable", "not_connected", "playback_failed", "busy",
}


class BluetoothAudioManager:
    SOUND_DIR = Path("/opt/agrimind-v2-safe/sounds")

    # Mapping from sound_id or voice_id to local WAV file in SOUND_DIR
    SOUND_FILE_MAP = {
        # Predator calls
        "voice_tiger_roar": "tone_tiger_roar.wav",
        "voice_tiger_growl": "tone_tiger_growl.wav",
        "voice_dog_bark": "tone_dog_bark.wav",
        "voice_jackal_call": "tone_jackal_call.wav",
        "voice_predator_roar": "tone_predator_roar.wav",

        # Bird calls
        "voice_hawk_screech": "tone_hawk_screech.wav",
        "voice_crow_mob": "tone_crow_mob.wav",
        "voice_crow_alarm": "tone_crow_alarm.wav",
        "voice_crow_call": "tone_crow_call.wav",
        "voice_parakeet_alert": "tone_parakeet_alert.wav",
        "voice_parakeet_flock": "tone_parakeet_flock.wav",
        "voice_parakeet_call": "tone_parakeet_call.wav",
        "voice_myna_defence": "tone_myna_defence.wav",
        "voice_myna_call": "tone_myna_call.wav",
        "voice_pigeon_song": "tone_pigeon_song.wav",
        "voice_dove_coo": "tone_dove_coo.wav",
        "voice_peacock_call": "tone_peacock_call.wav",
        "voice_peacock_cry": "tone_peacock_cry.wav",

        # Elephant Deterrents
        "voice_bee_hive_buzz": "tone_bee_hive_buzz.wav",
        "voice_bee_swarm": "tone_bee_swarm.wav",
        "voice_elephant_trumpet": "tone_elephant_trumpet.wav",

        # Noise Cannons & Agricultural Deterrents
        "voice_gas_cannon": "tone_gas_cannon.wav",
        "voice_random_bangs": "tone_random_bangs.wav",
        "voice_dhol_beat": "tone_dhol_beat.wav",
        "voice_firecracker": "tone_firecracker.wav",
        "voice_siren_sweep": "tone_siren_sweep.wav",
        "voice_siren_alarm": "tone_siren_alarm.wav",

        # Wild Boar Proxy
        "voice_pig_oink": "tone_pig_oink.wav",

        # Ultrasonic
        "voice_ultrasonic_boar": "tone_ultrasonic_boar.wav",
        "voice_ultrasonic_monkey": "tone_ultrasonic_monkey.wav",
        "voice_ultrasonic_large_herbivore": "tone_ultrasonic_large_herbivore.wav",
        "voice_ultrasonic_rodent": "tone_ultrasonic_rodent.wav",
        "voice_ultrasonic_pest": "tone_ultrasonic_pest.wav",

        # Hindi Voice Field Alerts
        "voice_hi_animal": "voice_hi_animal.wav",
        "voice_hi_bird": "voice_hi_bird.wav",
        "voice_hi_intruder": "voice_hi_intruder.wav",
        "voice_hi_security": "voice_hi_security.wav",
    }

    # BEEP CHOICES (Sound type: Beep -> Choose a beep)
    BUILTIN_BEEPS = [
        {"id": "tone_440", "label": "Low beep", "kind": "tone"},
        {"id": "tone_660", "label": "Medium beep", "kind": "tone"},
        {"id": "tone_880", "label": "High beep", "kind": "tone"},
    ]

    # VOICE CHOICES (Sound type: Voice -> Choose a voice)
    BUILTIN_VOICES = [
        # Hindi Voice Alerts
        {"id": "voice_hi_animal", "label": "🗣️ सावधान! जंगली जानवर खेत में है", "kind": "voice", "voice_id": "SAVDHAN_JANWAR"},
        {"id": "voice_hi_bird", "label": "🗣️ हटो! पक्षी भगाओ (Bird Alert)", "kind": "voice", "voice_id": "HATO_PAKSHI"},
        {"id": "voice_hi_intruder", "label": "🗣️ सावधान! खेत से तुरंत बाहर जाएं (Intruder)", "kind": "voice", "voice_id": "KHET_SE_BAHAR"},
        {"id": "voice_hi_security", "label": "🗣️ एग्रीमाइंड सुरक्षा प्रणाली सक्रिय है", "kind": "voice", "voice_id": "AGRIMIND_SURAKSHA"},

        # Predator Deterrents
        {"id": "voice_tiger_roar", "label": "🐅 Tiger Roar (Nilgai & Boar Deterrent)", "kind": "voice", "voice_id": "TIGER_ROAR"},
        {"id": "voice_tiger_growl", "label": "🐅 Angry Tiger Growl", "kind": "voice", "voice_id": "TIGER_GROWL"},
        {"id": "voice_dog_bark", "label": "🐕 Guard Dog Bark (Predator Deterrent)", "kind": "voice", "voice_id": "DOG_BARK"},
        {"id": "voice_jackal_call", "label": "🐺 Golden Jackal Call", "kind": "voice", "voice_id": "JACKAL_CALL"},
        {"id": "voice_predator_roar", "label": "🦁 Synthesized Predator Roar", "kind": "voice", "voice_id": "PREDATOR_ROAR"},

        # Bird Deterrents
        {"id": "voice_hawk_screech", "label": "🦅 Hawk / Raptor Screech (Bird Scaring)", "kind": "voice", "voice_id": "HAWK_SCREECH"},
        {"id": "voice_crow_mob", "label": "🦅 Crow Mob / Distress Call", "kind": "voice", "voice_id": "CROW_MOB"},
        {"id": "voice_crow_alarm", "label": "🦅 House Crow Alarm Call", "kind": "voice", "voice_id": "CROW_ALARM"},
        {"id": "voice_parakeet_flock", "label": "🦜 Parakeet Flock Dispersion Call", "kind": "voice", "voice_id": "PARAKEET_FLOCK"},
        {"id": "voice_myna_defence", "label": "🐦 Myna Nest-Defence Alarm", "kind": "voice", "voice_id": "MYNA_DEFENCE"},
        {"id": "voice_peacock_call", "label": "🦚 Indian Peafowl Call", "kind": "voice", "voice_id": "PEACOCK_CALL"},

        # Elephant Deterrent
        {"id": "voice_bee_hive_buzz", "label": "🐝 Honeybee Hive Buzz (Elephant Deterrent)", "kind": "voice", "voice_id": "BEE_HIVE_BUZZ"},
        {"id": "voice_bee_swarm", "label": "🐝 Aggressive Bee Swarm Buzzing", "kind": "voice", "voice_id": "BEE_SWARM"},
        {"id": "voice_elephant_trumpet", "label": "🐘 Asian Elephant Trumpet Alert", "kind": "voice", "voice_id": "ELEPHANT_TRUMPET"},

        # Cannons & Sirens
        {"id": "voice_gas_cannon", "label": "💥 Gas Cannon Bangs (Crop Protection)", "kind": "voice", "voice_id": "GAS_CANNON"},
        {"id": "voice_random_bangs", "label": "💥 Randomized Cannon Bangs", "kind": "voice", "voice_id": "RANDOM_BANGS"},
        {"id": "voice_dhol_beat", "label": "🥁 Dhol Drumbeat (Nilgai Drive)", "kind": "voice", "voice_id": "DHOL_BEAT"},
        {"id": "voice_firecracker", "label": "🧨 Firecracker Burst (Pataka Deterrent)", "kind": "voice", "voice_id": "FIRECRACKER"},
        {"id": "voice_siren_sweep", "label": "🚨 High-Decibel Siren Sweep", "kind": "voice", "voice_id": "SIREN_SWEEP"},

        # Wild Boar Proxy
        {"id": "voice_pig_oink", "label": "🐗 Farmyard Pig / Wild Boar Alert", "kind": "voice", "voice_id": "PIG_OINK"},

        # Ultrasonic
        {"id": "voice_ultrasonic_boar", "label": "📡 Ultrasonic 35kHz (Wild Boar)", "kind": "voice", "voice_id": "ULTRASONIC_BOAR"},
        {"id": "voice_ultrasonic_monkey", "label": "📡 Ultrasonic 25-45kHz (Monkey/Macaque)", "kind": "voice", "voice_id": "ULTRASONIC_MONKEY"},
        {"id": "voice_ultrasonic_rodent", "label": "📡 Ultrasonic 22kHz (Rats & Rodents)", "kind": "voice", "voice_id": "ULTRASONIC_RODENT"},

        # Standard Speech TTS
        {"id": "voice_hi", "label": "🗣️ Hindi Voice (eSpeak TTS)", "kind": "voice", "voice_id": "hi"},
        {"id": "voice_en-us", "label": "🗣️ English Voice (US)", "kind": "voice", "voice_id": "en-us"},
    ]

    def __init__(self, runner: Optional[Callable[..., Any]] = None,
                 lock: Optional[threading.RLock] = None, scan_seconds: int = 6,
                 command_timeout: float = 12.0,
                 executable_finder: Optional[Callable[[str], Optional[str]]] = None):
        if not isinstance(scan_seconds, int) or isinstance(scan_seconds, bool) or not 4 <= scan_seconds <= 8:
            raise ValueError("scan_seconds must be an integer from 4 through 8")
        if command_timeout <= 0:
            raise ValueError("command_timeout must be positive")
        self._runner = runner or subprocess.run
        self._lock = lock or threading.RLock()
        self.scan_seconds = scan_seconds
        self.command_timeout = float(command_timeout)
        self._which = executable_finder or shutil.which
        self._verified: dict[str, dict[str, Any]] = {}
        self._active_proc: Optional[subprocess.Popen] = None

    @staticmethod
    def canonical_mac(mac: str) -> Optional[str]:
        return mac.upper() if isinstance(mac, str) and _MAC_RE.fullmatch(mac) else None

    @staticmethod
    def sanitize_name(name: str) -> str:
        if not isinstance(name, str):
            return ""
        cleaned = "".join(c if c.isprintable() else " " for c in name)
        return " ".join(cleaned.split())[:_NAME_LIMIT]

    @staticmethod
    def parse_controller(text: str) -> dict[str, Any]:
        powered = address = None
        for line in (text or "").splitlines():
            m = re.match(r"^\s*Controller\s+(\S+)", line, re.I)
            if m:
                address = BluetoothAudioManager.canonical_mac(m.group(1))
            if ":" in line:
                key, value = line.split(":", 1)
                key, value = key.strip().lower(), value.strip()
                if key == "powered": powered = value.lower() == "yes" if value else None
                elif key == "controller" and value: address = BluetoothAudioManager.canonical_mac(value.split()[0])
        return {"address": address, "powered": powered}

    @staticmethod
    def parse_devices(text: str) -> list[dict[str, str]]:
        out = []
        for line in (text or "").splitlines():
            m = re.match(r"^\s*Device\s+(\S+)\s*(.*)$", line, re.I)
            if m:
                mac = BluetoothAudioManager.canonical_mac(m.group(1))
                if mac:
                    out.append({"mac": mac, "name": BluetoothAudioManager.sanitize_name(m.group(2))})
        return out

    @staticmethod
    def parse_info(text: str) -> dict[str, Any]:
        result = {"mac": None, "name": "", "paired": None, "connected": None, "audio_sink": False}
        uuids = []
        icon = ""
        device_class = 0
        for line in (text or "").splitlines():
            m = re.match(r"^\s*Device\s+(\S+)", line, re.I)
            if m: result["mac"] = BluetoothAudioManager.canonical_mac(m.group(1)); continue
            if ":" not in line: continue
            key, value = line.split(":", 1); key, value = key.strip().lower(), value.strip()
            if key == "device": result["mac"] = BluetoothAudioManager.canonical_mac(value.split()[0] if value else "")
            elif key in {"alias", "name"} and not result["name"]: result["name"] = BluetoothAudioManager.sanitize_name(value)
            elif key in {"paired", "connected"}: result[key] = value.lower() == "yes" if value else None
            elif key == "uuid": uuids.append(value.lower())
            elif key == "icon": icon = value.lower()
            elif key == "class":
                try:
                    device_class = int(value.split()[0], 0)
                except (ValueError, IndexError):
                    pass
        is_audio = any(_AUDIO_SINK_UUID in u or "audio sink" in u for u in uuids)
        if not is_audio:
            if icon in {"audio-card", "audio-headset", "audio-speaker", "audio-headphones"}:
                is_audio = True
            elif (device_class & 0x1F00) == 0x0400:
                is_audio = True
        result["audio_sink"] = is_audio
        return result

    def _run(self, args: list[str], timeout: Optional[float] = None) -> str:
        cmd = [str(a) for a in args]
        res = self._runner(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, timeout=timeout or self.command_timeout, check=True)
        return res.stdout or ""

    @staticmethod
    def _safe_error(exc: Exception) -> str:
        """Map an exception to a safe, non-leaking error code.

        Static so callers can use it without an instance (the HTTP handler relies
        on this while reporting a failed scan).
        """
        if isinstance(exc, subprocess.TimeoutExpired): return "command_timeout"
        if isinstance(exc, subprocess.CalledProcessError):
            err = (exc.stderr or exc.stdout or "").lower()
            if "not available" in err or "no default controller" in err: return "bluetooth_unavailable"
            if "failed" in err or "error" in err: return "bluetooth_command_failed"
        return "bluetooth_command_failed"

    def controller_status(self) -> dict[str, Any]:
        with self._lock:
            ctl = self._which("bluetoothctl")
            if not ctl: return {"address": None, "powered": None}
            try:
                out = self._run([ctl, "show"])
                return self.parse_controller(out)
            except Exception:
                return {"address": None, "powered": None}

    def _info(self, mac: str) -> dict[str, Any]:
        ctl = self._which("bluetoothctl")
        if not ctl: return {"mac": mac, "name": "", "paired": None, "connected": None, "audio_sink": False}
        out = self._run([ctl, "info", mac])
        info = self.parse_info(out)
        if not info.get("mac"): info["mac"] = mac
        return info

    def _verified_info(self, address: str) -> tuple[Optional[str], Optional[dict[str, Any]]]:
        mac = self.canonical_mac(address)
        if not mac: return None, None
        cached = self._verified.get(mac)
        fresh = self._info(mac)
        if not fresh.get("audio_sink"):
            if cached and cached.get("audio_sink"): fresh["audio_sink"] = True
            else: return mac, None
        self._verified[mac] = fresh
        return mac, fresh

    def paired_devices(self) -> list[dict[str, Any]]:
        with self._lock:
            ctl = self._which("bluetoothctl")
            if not ctl: return []
            try:
                out = self._run([ctl, "devices", "Paired"])
                parsed = self.parse_devices(out)
                results = []
                for item in parsed:
                    mac = item["mac"]
                    info = self._info(mac)
                    if info.get("paired") is not True: continue
                    if not info.get("audio_sink"):
                        cached = self._verified.get(mac)
                        if cached and cached.get("audio_sink"): info["audio_sink"] = True
                        else: continue
                    self._verified[mac] = info
                    results.append({"mac": mac, "name": info["name"] or item["name"],
                                    "paired": True, "connected": bool(info.get("connected")),
                                    "audio_sink": True})
                return results
            except Exception: return []

    def scan(self, duration_seconds: int = 6) -> list[dict[str, Any]]:
        if not isinstance(duration_seconds, int) or isinstance(duration_seconds, bool) or not 4 <= duration_seconds <= 8:
            duration_seconds = self.scan_seconds
        with self._lock:
            ctl = self._which("bluetoothctl")
            if not ctl: raise RuntimeError("bluetooth_unavailable")
            status = self.controller_status()
            if status.get("powered") is not True: raise RuntimeError("bluetooth_unavailable")
            try:
                self._run([ctl, "--timeout", str(duration_seconds), "scan", "on"], timeout=float(duration_seconds) + 1.0)
                out = self._run([ctl, "devices"])
                parsed = self.parse_devices(out)
                results = []
                AUDIO_KEYWORDS = ("blaze", "speaker", "sound", "audio", "vibe", "headset", "earbuds", "headphones", "boat", "noise", "crossbeats", "bt")
                for item in parsed:
                    mac = item["mac"]
                    info = self._info(mac)
                    name_low = (info.get("name") or item.get("name") or "").lower()
                    if not info.get("audio_sink"):
                        if any(k in name_low for k in AUDIO_KEYWORDS):
                            info["audio_sink"] = True
                        else:
                            continue
                    self._verified[mac] = info
                    results.append({"mac": mac, "name": info["name"] or item["name"],
                                    "paired": bool(info.get("paired")), "connected": bool(info.get("connected")),
                                    "audio_sink": True})
                return results
            except Exception as exc:
                raise RuntimeError(self._safe_error(exc))

    def pair(self, address: str) -> dict[str, Any]:
        with self._lock:
            try:
                mac, info = self._verified_info(address)
                if not mac: return {"ok": False, "error": "invalid_address"}
                ctl = self._which("bluetoothctl")
                if not ctl: return {"ok": False, "error": "bluetooth_unavailable"}
                self._run([ctl, "--timeout", str(int(self.command_timeout)), "pair", mac])
                self._run([ctl, "--timeout", str(int(self.command_timeout)), "trust", mac])
                post = self._info(mac)
                # Verify the result instead of trusting the exit code alone: a
                # failed pairing must never be reported to the app as success.
                if post.get("paired") is not True:
                    return {"ok": False, "error": "state_not_verified"}
                self._verified[mac] = post
                return {"ok": True, "mac": mac, "name": post.get("name", "")}
            except Exception as exc: return {"ok": False, "error": self._safe_error(exc)}

    def connect(self, address: str) -> dict[str, Any]:
        with self._lock:
            try:
                mac, info = self._verified_info(address)
                if not mac: return {"ok": False, "error": "invalid_address"}
                # Only an explicitly paired audio sink may be connected. Silently
                # pairing whatever is nearby would let an API call bond arbitrary
                # devices and would report unverified hardware as ready.
                if not info or not info.get("audio_sink"):
                    return {"ok": False, "error": "unknown_or_not_audio_sink"}
                if info.get("paired") is not True:
                    return {"ok": False, "error": "device_not_paired"}
                ctl = self._which("bluetoothctl")
                if not ctl: return {"ok": False, "error": "bluetooth_unavailable"}
                self._run([ctl, "--timeout", str(int(self.command_timeout)), "connect", mac])
                post = self._info(mac)
                if post.get("connected") is not True: return {"ok": False, "error": "state_not_verified"}
                self._verified[mac] = post
                return {"ok": True, "mac": mac, "name": post["name"]}
            except Exception as exc: return {"ok": False, "error": self._safe_error(exc)}

    def disconnect(self, address: str) -> dict[str, Any]:
        with self._lock:
            try:
                mac, info = self._verified_info(address)
                if not mac: return {"ok": False, "error": "invalid_address"}
                if not info or not info.get("audio_sink"): return {"ok": False, "error": "unknown_or_not_audio_sink"}
                ctl = self._which("bluetoothctl")
                if not ctl: return {"ok": False, "error": "bluetooth_unavailable"}
                self.stop_playback()
                self._run([ctl, "--timeout", str(int(self.command_timeout)), "disconnect", mac])
                post = self._info(mac)
                if post.get("connected") is True: return {"ok": False, "error": "state_not_verified"}
                self._verified[mac] = post
                return {"ok": True, "mac": mac, "name": post["name"]}
            except Exception as exc: return {"ok": False, "error": self._safe_error(exc)}

    def _sink_target(self, address: str) -> Optional[dict[str, str]]:
        mac = self.canonical_mac(address)
        if not mac: return None
        pactl = self._which("pactl")
        if pactl:
            try:
                text = self._run([pactl, "list", "sinks"])
                blocks = re.split(r"\n(?=Sink #)", text)
                for block in blocks:
                    low = block.lower()
                    mac_under = mac.lower().replace(":", "_")
                    if (mac.lower() in low or mac_under in low) and ("a2dp" in low or "bluez" in low) and re.search(r"\bname:\s*([^\n]+)", block, re.I):
                        name = re.search(r"\bname:\s*([^\n]+)\b", block, re.I).group(1).strip()
                        player = self._which("paplay") or self._which("pw-play")
                        if player:
                            return {"command": player, "kind": "pactl", "target": name}
            except Exception: pass
        aplay = self._which("aplay")
        if aplay:
            try:
                text = self._run([aplay, "-L"])
                for line in text.splitlines():
                    if mac.lower() in line.lower() and "bluealsa" in line.lower():
                        return {"command": aplay, "kind": "bluealsa", "target": line.strip()}
            except Exception: pass
        return None

    def stop_playback(self) -> None:
        with self._lock:
            if self._active_proc:
                try:
                    self._active_proc.terminate()
                    self._active_proc.wait(timeout=1.0)
                except Exception:
                    try: self._active_proc.kill()
                    except Exception: pass
                finally:
                    self._active_proc = None

    def available_sounds(self) -> dict[str, Any]:
        target = self._sink_target("00:00:00:00:00:00")
        if not target:
            pactl = self._which("pactl")
            if pactl:
                try:
                    text = self._run([pactl, "list", "sinks"])
                    if not ("a2dp" in text.lower() and ("bluez" in text.lower() or "bluetooth" in text.lower())):
                        return {"playback_available": False, "reason": "bluetooth_sink_unavailable", "choices": []}
                    player = self._which("paplay") or self._which("pw-play")
                    if not player:
                        return {"playback_available": False, "reason": "playback_command_unavailable", "choices": []}
                    target = {"command": player, "kind": "pactl", "target": ""}
                except Exception: target = None
        if not target:
            return {"playback_available": False, "reason": "playback_stack_unavailable", "choices": []}

        # Provide choices in BOTH Beep (kind: "tone") and Voice (kind: "voice")
        choices = list(self.BUILTIN_BEEPS) + list(self.BUILTIN_VOICES)
        return {"playback_available": True, "reason": None, "choices": choices}

    def _wav(self, path: str, hz: int) -> None:
        rate, seconds = 22050, 1
        with wave.open(path, "wb") as wav:
            wav.setnchannels(1); wav.setsampwidth(2); wav.setframerate(rate)
            frames = bytearray()
            for i in range(rate * seconds): frames += int(10000 * math.sin(2 * math.pi * hz * i / rate)).to_bytes(2, "little", signed=True)
            wav.writeframes(frames)

    def play_test(self, address: str, sound_id: str, voice_id: Optional[str] = None, blocking: bool = False) -> dict[str, Any]:
        with self._lock:
            try:
                mac, info = self._verified_info(address)
                if not info or info.get("connected") is not True: return {"ok": False, "error": "not_connected"}
                target = self._sink_target(mac)
                if not target: return {"ok": False, "error": "playback_unavailable"}

                self.stop_playback()

                # 1. Resolve WAV file from mapping or direct name
                target_filename = self.SOUND_FILE_MAP.get(sound_id, f"{sound_id}.wav")
                pre_file = self.SOUND_DIR / target_filename
                if not pre_file.is_file() and sound_id.startswith("voice_"):
                    # Fallback check for tone_ prefix
                    alt_name = "tone_" + sound_id[6:] + ".wav"
                    if (self.SOUND_DIR / alt_name).is_file():
                        pre_file = self.SOUND_DIR / alt_name

                if pre_file.is_file():
                    check = self._info(mac)
                    if not check or check.get("connected") is not True or not check.get("audio_sink"):
                        return {"ok": False, "error": "state_not_verified"}
                    if target["kind"] == "pactl":
                        args = [target["command"], "--device=" + target["target"], str(pre_file)]
                    else:
                        args = [target["command"], "-D", target["target"], str(pre_file)]
                    if blocking:
                        self._run(args, timeout=min(self.command_timeout, 30))
                    else:
                        self._active_proc = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    return {"ok": True, "mac": mac, "sound_id": sound_id}

                # 2. Dynamic calibration tones (tone_440, tone_660, tone_880)
                if sound_id.startswith("tone_") and sound_id[5:].isdigit() and int(sound_id[5:]) in {440, 660, 880}:
                    with tempfile.TemporaryDirectory(prefix="agrimind-audio-") as td:
                        wav_path = str(Path(td) / "test.wav")
                        self._wav(wav_path, int(sound_id[5:]))
                        check = self._info(mac)
                        if not check or check.get("connected") is not True or not check.get("audio_sink"):
                            return {"ok": False, "error": "state_not_verified"}
                        if target["kind"] == "pactl":
                            args = [target["command"], "--device=" + target["target"], wav_path]
                        else:
                            args = [target["command"], "-D", target["target"], wav_path]
                        self._run(args, timeout=min(self.command_timeout, 8))
                    return {"ok": True, "mac": mac, "sound_id": sound_id}

                # 3. Dynamic voice alert via espeak (for generic voice_hi / voice_en-us)
                if sound_id.startswith("voice_"):
                    voice = voice_id or sound_id[6:]
                    if not re.fullmatch(r"[A-Za-z0-9_-]+", voice):
                        return {"ok": False, "error": "voice_unavailable"}
                    exe = self._which("espeak-ng") or self._which("espeak")
                    if not exe:
                        return {"ok": False, "error": "voice_unavailable"}
                    with tempfile.TemporaryDirectory(prefix="agrimind-audio-") as td:
                        wav_path = str(Path(td) / "test.wav")
                        text_to_speak = "AgriMind Suraksha Sakriya Hai" if voice == "hi" else "Bluetooth audio test"
                        self._run([exe, "-v", voice, "-w", wav_path, text_to_speak], timeout=min(self.command_timeout, 8))
                        check = self._info(mac)
                        if not check or check.get("connected") is not True or not check.get("audio_sink"):
                            return {"ok": False, "error": "state_not_verified"}
                        if target["kind"] == "pactl":
                            args = [target["command"], "--device=" + target["target"], wav_path]
                        else:
                            args = [target["command"], "-D", target["target"], wav_path]
                        self._run(args, timeout=min(self.command_timeout, 8))
                    return {"ok": True, "mac": mac, "sound_id": sound_id}

                return {"ok": False, "error": "invalid_sound"}
            except Exception as exc: return {"ok": False, "error": self._safe_error(exc)}
