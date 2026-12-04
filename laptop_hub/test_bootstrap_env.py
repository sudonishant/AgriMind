"""First-run env bootstrap must be idempotent and fail-closed."""
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from bootstrap_env import bootstrap


class BootstrapEnvTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.env = Path(self.tmp.name) / ".env.laptop"

    def test_creates_file_with_random_token(self):
        self.assertTrue(bootstrap(self.env))
        text = self.env.read_text(encoding="utf-8")
        self.assertIn("AGRIMIND_PI_TOKEN=", text)
        token = [l for l in text.splitlines() if l.startswith("AGRIMIND_PI_TOKEN=")][0].split("=", 1)[1]
        self.assertGreaterEqual(len(token), 32)
        self.assertNotIn("REPLACE_WITH", token)

    def test_two_runs_produce_different_tokens(self):
        bootstrap(self.env)
        first = self.env.read_text(encoding="utf-8")
        self.env.unlink()
        bootstrap(self.env)
        second = self.env.read_text(encoding="utf-8")
        self.assertNotEqual(first, second)

    def test_existing_file_is_never_overwritten(self):
        self.env.write_text("AGRIMIND_PI_TOKEN=keep-me\n", encoding="utf-8")
        self.assertFalse(bootstrap(self.env))
        self.assertEqual(self.env.read_text(encoding="utf-8"), "AGRIMIND_PI_TOKEN=keep-me\n")

    def test_actuation_and_whatsapp_stay_commented_fail_closed(self):
        bootstrap(self.env)
        text = self.env.read_text(encoding="utf-8")
        for line in text.splitlines():
            if line.startswith("AGRIMIND_ESP32_TOKEN=") or line.startswith("WHATSAPP_ALLOWED_PHONES="):
                self.fail(f"fail-closed knob must stay commented: {line}")
        self.assertIn("# AGRIMIND_ESP32_TOKEN=", text)
        self.assertIn("# WHATSAPP_ALLOWED_PHONES=", text)

    def test_device_id_is_applied(self):
        bootstrap(self.env, device_id="windows-hub-01")
        self.assertIn("AGRIMIND_PI_DEVICE_ID=windows-hub-01", self.env.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
