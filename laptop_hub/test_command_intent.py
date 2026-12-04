"""Regression tests for command intent detection and WhatsApp authorization.

The previous substring matcher actuated hardware from ordinary questions:
"bandar" contained "band" (pump OFF) and "maize" contained "ai" (camera scan).
"""
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from command_intent import (
    detect_pump_command,
    detect_scan,
    detect_sound_command,
    detect_status,
    detect_stop_sound,
    is_direct_action,
)
from whatsapp_bot import WhatsAppController


class IntentTests(unittest.TestCase):
    def test_questions_never_switch_the_pump(self):
        for question in (
            "bandar ko kaise bhagaye?",
            "bandar khet me aa gaya hai",
            "maize me rog lag gaya",
            "bees palna hai",
            "meri dog bimar hai",
            "how to grow wheat?",
            "khet me nilgai aa gaya hai",
        ):
            with self.subTest(question=question):
                self.assertIsNone(detect_pump_command(question))
                self.assertFalse(is_direct_action(question))

    def test_explicit_pump_orders_still_work(self):
        for text in ("PUMP ON", "pump on karo", "motor chalu karo", "start pump", "chalu"):
            with self.subTest(text=text):
                self.assertEqual(detect_pump_command(text), "start")
        for text in ("PUMP OFF", "motor band karo", "stop motor", "band"):
            with self.subTest(text=text):
                self.assertEqual(detect_pump_command(text), "stop")

    def test_deterrent_requires_an_order_not_a_mention(self):
        self.assertEqual(detect_sound_command("TIGER"), "voice_tiger_roar")
        self.assertEqual(detect_sound_command("tiger bajao"), "voice_tiger_roar")
        self.assertEqual(detect_sound_command("play cracker"), "voice_firecracker")
        self.assertIsNone(detect_sound_command("bees palna hai"))
        self.assertIsNone(detect_sound_command("meri dog bimar hai"))

    def test_scan_and_status_shortcuts(self):
        self.assertTrue(detect_scan("SCAN"))
        self.assertTrue(detect_scan("LEAF"))
        self.assertTrue(detect_scan("camera dikhao"))
        self.assertFalse(detect_scan("maize me rog lag gaya"))
        self.assertTrue(detect_status("STATUS"))
        self.assertTrue(detect_status("status batao"))
        self.assertTrue(detect_stop_sound("stop sound"))
        self.assertTrue(detect_stop_sound("chup"))


class SenderAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.controller = WhatsAppController(config_path=Path(self.tmp.name) / "wa.json")

    def tearDown(self):
        self.tmp.cleanup()

    def test_empty_allowlist_trusts_nobody(self):
        self.assertFalse(self.controller.is_sender_allowed("+919800000001"))
        self.assertFalse(self.controller.is_sender_allowed("919800000001"))

    def test_short_suffix_cannot_impersonate_the_owner(self):
        self.controller.update_config({"allowed_phones": "+919800000001"})
        self.assertFalse(self.controller.is_sender_allowed("43210"))
        self.assertFalse(self.controller.is_sender_allowed("00001"))

    def test_full_number_matches_with_and_without_country_code(self):
        self.controller.update_config({"allowed_phones": "+919800000001"})
        self.assertTrue(self.controller.is_sender_allowed("+919800000001"))
        self.assertTrue(self.controller.is_sender_allowed("919800000001"))
        self.assertTrue(self.controller.is_sender_allowed("whatsapp:+919800000001"))
        self.assertFalse(self.controller.is_sender_allowed("+919000000009"))


if __name__ == "__main__":
    unittest.main()
