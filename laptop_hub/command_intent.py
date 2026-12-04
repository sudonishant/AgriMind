"""Word-boundary command intent detection for WhatsApp / voice / chat control.

Why this module exists
----------------------
The previous implementation used plain substring checks, so ordinary farmer
questions actuated hardware:

* "bandar ko kaise bhagaye?" contains "band"  -> pump OFF
* "maize me rog lag gaya"     contains "ai"   -> camera scan
* "bees palna hai"            contains "bee"  -> bee deterrent playback

Rules applied here
------------------
1. Keywords match on word boundaries only, never inside a longer word.
2. Actuation (pump / deterrent sound) needs either an explicit command phrase
   ("pump on", "motor band karo", "tiger bajao") or a short bare command
   ("TIGER", "STATUS"). A full question is never treated as an actuation order.
3. Anything that is not clearly a command falls through to AI chat.
"""
from __future__ import annotations

import re

# Only very short messages may be bare commands ("TIGER", "tiger bajao").
# Longer sentences are treated as conversation so a question can never actuate
# hardware just because it happens to contain a keyword.
BARE_COMMAND_MAX_WORDS = 2

PUMP_ON_PHRASES = (
    "pump on", "pump start", "pump chalu", "pump on karo", "pump chalu karo",
    "motor on", "motor start", "motor chalu", "motor on karo", "motor chalu karo",
    "start pump", "start motor", "turn on pump", "turn on motor",
    "on pump", "on motor", "chalu pump", "chalu motor",
)
PUMP_OFF_PHRASES = (
    "pump off", "pump stop", "pump band", "pump off karo", "pump band karo",
    "motor off", "motor stop", "motor band", "motor off karo", "motor band karo",
    "stop pump", "stop motor", "turn off pump", "turn off motor",
    "off pump", "off motor", "band pump", "band motor",
)
STOP_SOUND_PHRASES = (
    "stop sound", "stop audio", "sound off", "audio off", "sound band",
    "stop speaker", "silence speaker", "mute speaker", "awaaz band", "awaz band",
)
# Explicit scan orders vs. soft topic words that only count in a bare command.
SCAN_EXPLICIT_WORDS = ("scan", "camera", "photo", "tasveer", "diagnose")
SCAN_TOPIC_WORDS = ("leaf", "patta", "patti", "rog", "beemari", "fasal")
STATUS_WORDS = ("status", "halat", "report", "soil", "mitti", "nami", "telemetry")

# Deterrent keyword -> sound id. Matched as whole words only.
SOUND_KEYWORDS: dict[str, str] = {
    "tiger": "voice_tiger_roar",
    "roar": "voice_tiger_roar",
    "lion": "voice_predator_roar",
    "dog": "voice_dog_bark",
    "hawk": "voice_hawk_screech",
    "cracker": "voice_firecracker",
    "patakha": "voice_firecracker",
    "firecracker": "voice_firecracker",
    "bomb": "voice_firecracker",
    "cannon": "voice_gas_cannon",
    "dhol": "voice_dhol_beat",
    "bee": "voice_bee_hive_buzz",
    "bees": "voice_bee_hive_buzz",
    "siren": "voice_firecracker",
    "alarm": "voice_hi_animal",
    "intruder": "voice_hi_intruder",
    "bhaag": "voice_hi_intruder",
}
# Verbs that make an explicit "play this deterrent" request.
PLAY_VERBS = ("play", "bajao", "baja", "bajana", "sound", "trigger")
# Words that mark a message as a question/discussion rather than an order.
QUESTION_MARKERS = (
    "?", "kaise", "kese", "kyun", "kyu", "why", "how", "what", "kab", "which",
    "suggest", "advice", "problem", "bimar", "disease",
)
# Note: "batao"/"bataiye" are imperatives ("tell me"), so "status batao" stays a
# command rather than being mistaken for an open-ended question.


def normalize(text: str) -> str:
    return " ".join((text or "").strip().lower().split())


def _has_word(text: str, word: str) -> bool:
    return re.search(rf"(?<!\w){re.escape(word)}(?!\w)", text) is not None


def _has_phrase(text: str, phrase: str) -> bool:
    pattern = r"(?<!\w)" + r"\s+".join(re.escape(part) for part in phrase.split()) + r"(?!\w)"
    return re.search(pattern, text) is not None


def _any_word(text: str, words: tuple[str, ...]) -> bool:
    return any(_has_word(text, word) for word in words)


def _any_phrase(text: str, phrases: tuple[str, ...]) -> bool:
    return any(_has_phrase(text, phrase) for phrase in phrases)


def _is_question(text: str) -> bool:
    return any(marker in text for marker in QUESTION_MARKERS)


def _is_bare_command(text: str) -> bool:
    return len(text.split()) <= BARE_COMMAND_MAX_WORDS and not _is_question(text)


def detect_pump_command(text: str) -> str | None:
    """Return "start"/"stop" only for an explicit pump/motor order."""
    cmd = normalize(text)
    if not cmd:
        return None
    if _any_phrase(cmd, PUMP_ON_PHRASES):
        return "start"
    if _any_phrase(cmd, PUMP_OFF_PHRASES):
        return "stop"
    # Bare "chalu"/"band" is a documented shortcut, but only as a short order.
    if _is_bare_command(cmd):
        if _has_word(cmd, "chalu"):
            return "start"
        if _has_word(cmd, "band"):
            return "stop"
    return None


def detect_stop_sound(text: str) -> bool:
    cmd = normalize(text)
    if _any_phrase(cmd, STOP_SOUND_PHRASES):
        return True
    return _is_bare_command(cmd) and (
        _has_word(cmd, "chup") or _has_word(cmd, "mute") or _has_word(cmd, "silence")
    )


def detect_auto_toggle(text: str) -> bool | None:
    cmd = normalize(text)
    if _has_phrase(cmd, "auto on") or _has_phrase(cmd, "alert on"):
        return True
    if _has_phrase(cmd, "auto off") or _has_phrase(cmd, "alert off"):
        return False
    return None


def detect_sound_command(text: str) -> str | None:
    """Return a deterrent sound id for an explicit play order or bare keyword."""
    cmd = normalize(text)
    if not cmd or _is_question(cmd):
        return None
    has_play_verb = _any_word(cmd, PLAY_VERBS)
    for keyword, sound_id in SOUND_KEYWORDS.items():
        if _has_word(cmd, keyword) and (has_play_verb or _is_bare_command(cmd)):
            return sound_id
    return None


def detect_scan(text: str) -> bool:
    cmd = normalize(text)
    if not cmd:
        return False
    if _any_word(cmd, SCAN_EXPLICIT_WORDS):
        return True
    # "leaf"/"rog"/"fasal" only trigger a scan as a short order, never inside a
    # discussion such as "maize me rog lag gaya hai".
    return _is_bare_command(cmd) and _any_word(cmd, SCAN_TOPIC_WORDS)


def detect_status(text: str) -> bool:
    cmd = normalize(text)
    return bool(cmd) and _any_word(cmd, STATUS_WORDS) and not _is_question(cmd)


def is_direct_action(text: str) -> bool:
    """True when the message should be executed as a command instead of AI chat."""
    cmd = normalize(text)
    if not cmd:
        return False
    if cmd in ("help", "commands", "menu", "/help", "?"):
        return True
    return (
        detect_pump_command(cmd) is not None
        or detect_stop_sound(cmd)
        or detect_auto_toggle(cmd) is not None
        or detect_sound_command(cmd) is not None
        or detect_scan(cmd)
        or detect_status(cmd)
    )
