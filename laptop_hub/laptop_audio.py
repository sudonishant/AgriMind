"""Laptop PipeWire + Bluetooth audio deterrent manager for AgriMind Hub."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import wave
from pathlib import Path
from typing import Any, Callable, Optional

_BUNDLE_PI_DIR = Path("/home/neeshant/Desktop/project/wifi switch/AgriMind_Project_Bundle_download/Pi_Backend")
if str(_BUNDLE_PI_DIR) not in sys.path:
    sys.path.insert(0, str(_BUNDLE_PI_DIR))

from bluetooth_manager import BluetoothAudioManager  # noqa: E402

LAPTOP_SPEAKER_MAC = "00:00:00:00:00:01"
DEFAULT_SOUND_PACK = Path("/home/neeshant/Desktop/project/wifi switch/Bihar_Crop_Deterrent_Sound_Pack/sounds")

# Relative paths inside Bihar_Crop_Deterrent_Sound_Pack/sounds for each sound_id
PACK_FILE_MAP: dict[str, str] = {
    "voice_tiger_roar": "Predator_Calls/tiger_roar_Tiger_Mad_CC-BY-SA-4.0.ogg",
    "voice_tiger_growl": "Predator_Calls/tiger_angry-growl_439280_CC0.wav",
    "voice_jackal_call": "Predator_Calls/jackal_call_Jackal_CC-BY-SA-3.0.ogg",
    "voice_predator_roar": "Predator_Calls/tiger_roar_Tiger_Mad_CC-BY-SA-4.0.ogg",
    "voice_dog_bark": "Predator_Calls/dog_bark_real_CC-BY-SA-3.0.ogg",
    "voice_hawk_screech": "Predator_Calls/sparrowhawk_XC467097_CC-BY-SA-4.0.mp3",
    "voice_crow_mob": "Birds_HouseCrow/housecrow_Sangli-2022_CC-BY-SA-4.0.wav",
    "voice_crow_alarm": "Birds_HouseCrow/housecrow_calls_Corvus-splendens_CC-BY-SA-3.0.ogg",
    "voice_crow_call": "Birds_HouseCrow/housecrow_Corvus-splendens_CC-BY-SA-4.0.ogg",
    "voice_parakeet_alert": "Birds_Parakeet/parakeet_Haripur-Sangli-2013_CC-BY-SA-4.0.wav",
    "voice_parakeet_flock": "Birds_Parakeet/parakeet_Haripur-Sangli-2013_CC-BY-SA-4.0.wav",
    "voice_parakeet_call": "Birds_Parakeet/parakeet_XC516404_CC-BY-SA-4.0.mp3",
    "voice_myna_defence": "Birds_Myna/myna_nest-defence_XC129571_CC-BY-SA-3.0.ogg",
    "voice_myna_call": "Birds_Myna/myna_XC446210_CC-BY-SA-4.0.mp3",
    "voice_pigeon_song": "Birds_Pigeon/bluerose_pigeon_Sangli-2012_CC-BY-SA-4.0.wav",
    "voice_dove_coo": "Birds_Pigeon/dove_cooing_PublicDomain.ogg",
    "voice_peacock_call": "Birds_Peacock/peacock_Pavo-cristatus_CC-BY-SA-4.0.wav",
    "voice_peacock_cry": "Birds_Peacock/indian_peafowl_PublicDomain.ogg",
    "voice_bee_hive_buzz": "Elephant_Deterrent/honeybee_hive_buzz_CC0.ogg",
    "voice_bee_swarm": "Elephant_Deterrent/bee_buzzing_Animal_Sounds_CC-BY-3.0.opus",
    "voice_elephant_trumpet": "Elephant_Deterrent/asian_elephant_trumpet_CC0.ogg",
    "voice_gas_cannon": "Noise_Cannons_Generated/gas_cannon_bangs_3min.wav",
    "voice_random_bangs": "Noise_Cannons_Generated/random_bangs_random_intervals_5min.wav",
    "voice_dhol_beat": "Noise_Cannons_Generated/dhol_drumbeat_deterrent.wav",
    "voice_firecracker": "Noise_Cannons_Generated/firecracker_bursts_CC0.ogg",
    "voice_siren_sweep": "Noise_Cannons_Generated/alarm_siren_sweep.wav",
    "voice_siren_alarm": "Noise_Cannons_Generated/alarm_siren_sweep.wav",
    "voice_pig_oink": "Pig_Proxy/farmyard_pig_oink_Mudchute_CC-BY-SA-3.0.ogg",
    "voice_ultrasonic_boar": "Ultrasonic_Generated/ultrasonic_35kHz_wildboar.wav",
    "voice_ultrasonic_monkey": "Ultrasonic_Generated/ultrasonic_25-45kHz_monkey.wav",
    "voice_ultrasonic_large_herbivore": "Ultrasonic_Generated/ultrasonic_sweep_25-65kHz_general.wav",
    "voice_ultrasonic_rodent": "Ultrasonic_Generated/ultrasonic_22kHz_rodent.wav",
    "voice_ultrasonic_pest": "Ultrasonic_Generated/ultrasonic_30kHz_general.wav",
    "voice_hi_intruder": "AI_Human_Voices/voice_hi_intruder.mp3",
    "voice_hi_animal": "AI_Human_Voices/voice_hi_animal.mp3",
    "voice_hi_bird": "AI_Human_Voices/voice_hi_bird.mp3",
    "voice_hi_security": "AI_Human_Voices/voice_hi_security.mp3",
    "voice_hi": "AI_Human_Voices/voice_hi_security.mp3",
}

HINDI_TTS_TEXT: dict[str, tuple[str, str]] = {
    "voice_hi_animal": ("hi", "सावधान! खेत में जंगली जानवर घुस आया है।"),
    "voice_hi_bird": ("hi", "सावधान! फसल पर पक्षी आए हैं।"),
    "voice_hi_intruder": ("hi", "चेतावनी! आप निगरानी क्षेत्र में हैं, तुरंत बाहर जाएं।"),
    "voice_hi_security": ("hi", "एग्रीमाइंड सुरक्षा प्रणाली सक्रिय है।"),
    "voice_hi": ("hi", "एग्रीमाइंड सुरक्षा अलर्ट सक्रिय है।"),
    "voice_en-us": ("en", "AgriMind security alert is active."),
}


class LaptopAudioManager(BluetoothAudioManager):
    """Extends BluetoothAudioManager for laptop PipeWire speaker + deterrent sound pack."""

    def __init__(
        self,
        sound_pack_dir: Path | str | None = None,
        runner: Optional[Callable[..., Any]] = None,
        lock: Optional[threading.RLock] = None,
        scan_seconds: int = 6,
        command_timeout: float = 12.0,
        executable_finder: Optional[Callable[[str], Optional[str]]] = None,
    ) -> None:
        super().__init__(
            runner=runner,
            lock=lock,
            scan_seconds=scan_seconds,
            command_timeout=command_timeout,
            executable_finder=executable_finder,
        )
        env_dir = os.getenv("AGRIMIND_SOUND_DIR", "").strip()
        self.sound_pack_dir = Path(sound_pack_dir or env_dir or DEFAULT_SOUND_PACK)
        self._talk_lock = threading.Lock()

    def _pipewire_sink_name(self) -> Optional[str]:
        """Return default PipeWire sink description if wpctl/pw-play is available."""
        player = self._which("pw-play") or self._which("paplay")
        if not player:
            return None
        wpctl = self._which("wpctl")
        if wpctl:
            try:
                out = self._run([wpctl, "inspect", "@DEFAULT_AUDIO_SINK@"])
                m = re.search(r'node\.description\s*=\s*"([^"]+)"', out)
                if m:
                    return m.group(1).strip()
            except Exception:
                pass
        return "Laptop Built-in Speaker (PipeWire)"

    def controller_status(self) -> dict[str, Any]:
        base = super().controller_status()
        if base.get("address") is None and self._pipewire_sink_name():
            return {"address": LAPTOP_SPEAKER_MAC, "powered": True, "mode": "laptop_pipewire"}
        return base

    def paired_devices(self) -> list[dict[str, Any]]:
        devices = super().paired_devices()
        if self._pipewire_sink_name():
            laptop_entry = {
                "mac": LAPTOP_SPEAKER_MAC,
                "name": self._pipewire_sink_name() or "Laptop Built-in Speaker",
                "paired": True,
                "connected": True,
                "audio_sink": True,
            }
            if not any(d.get("mac") == LAPTOP_SPEAKER_MAC for d in devices):
                devices.insert(0, laptop_entry)
        return devices

    def scan(self, duration_seconds: int = 6) -> list[dict[str, Any]]:
        try:
            devices = super().scan(duration_seconds)
        except RuntimeError:
            devices = []
        sink_name = self._pipewire_sink_name()
        if sink_name and not any(d.get("mac") == LAPTOP_SPEAKER_MAC for d in devices):
            devices.insert(
                0,
                {
                    "mac": LAPTOP_SPEAKER_MAC,
                    "name": sink_name,
                    "paired": True,
                    "connected": True,
                    "audio_sink": True,
                },
            )
        return devices

    def _sink_target(self, address: str) -> Optional[dict[str, str]]:
        mac = self.canonical_mac(address)
        if mac == LAPTOP_SPEAKER_MAC:
            player = self._which("pw-play") or self._which("paplay")
            if player:
                return {"command": player, "kind": "pipewire_default", "target": ""}
        target = super()._sink_target(address)
        if target:
            return target
        # PipeWire Bluetooth fallback when bluetoothctl says connected
        wpctl = self._which("wpctl")
        player = self._which("pw-play")
        if mac and wpctl and player:
            try:
                out = self._run([wpctl, "status"])
                if "bluez" in out.lower() or mac.lower().replace(":", "_") in out.lower():
                    return {"command": player, "kind": "pipewire_default", "target": ""}
            except Exception:
                pass
        return None

    def available_sounds(self) -> dict[str, Any]:
        if self._pipewire_sink_name():
            choices = list(self.BUILTIN_BEEPS) + list(self.BUILTIN_VOICES)
            return {"playback_available": True, "reason": None, "choices": choices}
        return super().available_sounds()

    def _resolve_pack_file(self, sound_id: str) -> Optional[Path]:
        rel = PACK_FILE_MAP.get(sound_id)
        if rel:
            candidate = self.sound_pack_dir / rel
            if candidate.is_file():
                return candidate
        direct_name = self.SOUND_FILE_MAP.get(sound_id, f"{sound_id}.wav")
        for base in (self.sound_pack_dir, self.SOUND_DIR):
            cand = base / direct_name
            if cand.is_file():
                return cand
        return None

    def _spawn_audio(self, target: dict[str, str], file_path: str, *, blocking: bool) -> None:
        if target["kind"] == "pipewire_default":
            args = [target["command"], file_path]
        elif target["kind"] == "pactl":
            args = [target["command"], "--device=" + target["target"], file_path]
        else:
            args = [target["command"], "-D", target["target"], file_path]
        if blocking:
            self._run(args, timeout=min(self.command_timeout, 25))
        else:
            # Cap background siren clips automatically or let play_test track active proc
            self._active_proc = subprocess.Popen(
                args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )

    def _speak_with_dispatcher(self, sound_id: str, voice_id: Optional[str]) -> bool:
        spd = self._which("spd-say")
        if not spd:
            return False
        lang, phrase = HINDI_TTS_TEXT.get(
            sound_id,
            (voice_id or sound_id.removeprefix("voice_"), "AgriMind alert active"),
        )
        lang_clean = "hi" if lang.startswith("hi") else "en"
        try:
            self._run([spd, "-l", lang_clean, "-w", phrase], timeout=10.0)
            return True
        except Exception:
            return False

    def play_test(
        self,
        address: str,
        sound_id: str,
        voice_id: Optional[str] = None,
        blocking: bool = False,
    ) -> dict[str, Any]:
        with self._lock:
            mac = self.canonical_mac(address) or (
                LAPTOP_SPEAKER_MAC if self._pipewire_sink_name() else None
            )
            if not mac:
                return {"ok": False, "error": "not_connected"}

            is_laptop = mac == LAPTOP_SPEAKER_MAC
            if not is_laptop:
                _, info = self._verified_info(mac)
                if not info or info.get("connected") is not True:
                    return {"ok": False, "error": "not_connected"}

            target = self._sink_target(mac)
            if not target:
                return {"ok": False, "error": "playback_unavailable"}

            self.stop_playback()

            # 1. Sound pack WAV/OGG/MP3/OPUS file
            pack_file = self._resolve_pack_file(sound_id)
            if pack_file:
                try:
                    self._spawn_audio(target, str(pack_file), blocking=blocking)
                    return {"ok": True, "mac": mac, "sound_id": sound_id, "file": pack_file.name}
                except Exception as exc:
                    return {"ok": False, "error": self._safe_error(exc)}

            # 2. Calibration tone beeps (440/660/880 Hz)
            if sound_id.startswith("tone_") and sound_id[5:].isdigit():
                hz = int(sound_id[5:])
                if hz in {440, 660, 880}:
                    try:
                        with tempfile.TemporaryDirectory(prefix="agrimind-tone-") as td:
                            wav_path = str(Path(td) / "tone.wav")
                            self._wav(wav_path, hz)
                            self._spawn_audio(target, wav_path, blocking=True)
                        return {"ok": True, "mac": mac, "sound_id": sound_id}
                    except Exception as exc:
                        return {"ok": False, "error": self._safe_error(exc)}

            # 3. Hindi / English TTS via speech-dispatcher (`spd-say`) or espeak fallback
            if sound_id.startswith("voice_"):
                if is_laptop and self._speak_with_dispatcher(sound_id, voice_id):
                    return {"ok": True, "mac": mac, "sound_id": sound_id, "tts": "spd-say"}
                fallback = super().play_test(mac, sound_id, voice_id, blocking=blocking)
                if fallback.get("ok"):
                    return fallback
                # Final real-audio alert fallback if speech synthesizer unavailable
                cracker = self._resolve_pack_file("voice_firecracker")
                if cracker:
                    try:
                        self._spawn_audio(target, str(cracker), blocking=blocking)
                        return {"ok": True, "mac": mac, "sound_id": sound_id, "fallback": "firecracker"}
                    except Exception:
                        pass

            return {"ok": False, "error": "invalid_sound"}

    def play_talk_bytes(self, audio_bytes: bytes, content_type: str = "audio/wav", address: str | None = None) -> dict[str, Any]:
        """Play streamed live microphone speech bytes cleanly on active speaker without chopping queued chunks."""
        if not audio_bytes or len(audio_bytes) < 64:
            return {"ok": False, "error": "empty_audio"}
        ctype = content_type.split(";", 1)[0].strip().lower()
        ext = ".wav"
        if "ogg" in ctype or "opus" in ctype:
            ext = ".ogg"
        elif "mpeg" in ctype or "mp3" in ctype:
            ext = ".mp3"
        elif "webm" in ctype:
            ext = ".webm"

        mac = self.canonical_mac(address or "") if address else None
        if not mac:
            for dev in self.paired_devices():
                if dev.get("connected") is True and dev.get("audio_sink") is True:
                    mac = dev.get("mac")
                    break
        if not mac and self._pipewire_sink_name():
            mac = LAPTOP_SPEAKER_MAC
        if not mac:
            return {"ok": False, "error": "no_speaker_connected"}

        target = self._sink_target(mac)
        if not target:
            return {"ok": False, "error": "playback_unavailable"}

        with self._talk_lock:
            try:
                with tempfile.TemporaryDirectory(prefix="agrimind-talk-") as td:
                    audio_path = str(Path(td) / f"mic{ext}")
                    Path(audio_path).write_bytes(audio_bytes)
                    self._spawn_audio(target, audio_path, blocking=True)
                return {"ok": True, "mac": mac, "bytes": len(audio_bytes)}
            except Exception as exc:
                return {"ok": False, "error": self._safe_error(exc)}
