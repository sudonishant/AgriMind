"""Hardware-adapter safety tests; all GPIO is an in-memory fake."""
from __future__ import annotations

import math
import threading
import time
import unittest
from datetime import datetime, timezone

from hardware_adapter import (
    CameraSnapshotAdapter,
    HardwareUnavailable,
    PumpAdapter,
    SafeLimits,
    TelemetryError,
)


class FakeGPIO:
    def __init__(self, pin, active_high):
        self.pin = pin
        self.active_high = active_high
        self.on_calls = 0
        self.off_calls = 0
        self.close_calls = 0
        self.is_on = False

    def on(self):
        self.on_calls += 1
        self.is_on = True

    def off(self):
        self.off_calls += 1
        self.is_on = False

    def close(self):
        self.close_calls += 1


class HardwareAdapterTests(unittest.TestCase):
    def setUp(self):
        self.output = None

    def factory(self, pin, active_high):
        self.output = FakeGPIO(pin, active_high)
        return self.output

    @staticmethod
    def reading(**overrides):
        value = {"timestamp": datetime.now(timezone.utc).isoformat(),
                 "pressure_bar": 2.0, "motor_current_a": 4.0,
                 "supply_voltage_v": 230.0, "flow_rate_lpm": 10.0}
        value.update(overrides)
        return value

    @staticmethod
    def limits():
        return SafeLimits(pressure_bar=(0.5, 5.0), motor_current_a=(0.1, 10.0),
                          supply_voltage_v=(200.0, 250.0), flow_rate_lpm=(1.0, 30.0))

    def adapter(self, reader=None, **kwargs):
        options = {"sensor_max_age_seconds": 10.0}
        options.update(kwargs)
        return PumpAdapter(enabled=True, pin=23, active_high=False,
                           telemetry_reader=reader or self.reading,
                           limits=self.limits(), gpio_factory=self.factory,
                           **options)

    def test_missing_configuration_fails_closed_without_gpio_initialization(self):
        calls = []
        adapter = PumpAdapter(enabled=False, pin=23,
                              gpio_factory=lambda *args: calls.append(args))
        self.assertFalse(adapter.available)
        self.assertFalse(adapter.status()["is_running"])
        self.assertFalse(adapter.status()["connected"])
        self.assertEqual(calls, [])
        with self.assertRaises(HardwareUnavailable):
            adapter.start()

    def test_output_initially_off_and_start_obeys_configured_polarity(self):
        adapter = self.adapter()
        self.assertFalse(self.output.is_on)
        self.assertEqual(self.output.pin, 23)
        self.assertFalse(self.output.active_high)
        self.assertTrue(adapter.status()["has_tripped"])
        adapter.reset_trip()
        result = adapter.start()
        self.assertTrue(result["is_running"])
        self.assertTrue(self.output.is_on)
        self.assertFalse(result["physical_output_verified"])
        adapter.stop()
        self.assertFalse(self.output.is_on)
        self.assertFalse(adapter.status()["has_tripped"])
        adapter.close()
        self.assertEqual(self.output.close_calls, 1)

    def test_invalid_or_stale_sensor_data_latches_trip_and_stays_off(self):
        bad_values = [math.nan, math.inf, True, "2"]
        for bad in bad_values:
            with self.subTest(value=bad):
                state = {"pressure": 2.0}
                adapter = self.adapter(reader=lambda: self.reading(pressure_bar=state["pressure"]))
                adapter.reset_trip()
                state["pressure"] = bad
                with self.assertRaises(HardwareUnavailable):
                    adapter.start()
                self.assertTrue(adapter.status()["has_tripped"])
                self.assertFalse(adapter.status()["is_running"])
                self.assertFalse(self.output.is_on)
                with self.assertRaises(HardwareUnavailable):
                    adapter.reset_trip()
                adapter.close()
        old = "2000-01-01T00:00:00+00:00"
        state = {"stale": False}
        adapter = self.adapter(reader=lambda: self.reading(timestamp=old if state["stale"] else datetime.now(timezone.utc).isoformat()))
        adapter.reset_trip()
        state["stale"] = True
        with self.assertRaises(HardwareUnavailable):
            adapter.start()
        self.assertTrue(adapter.status()["has_tripped"])
        self.assertFalse(self.output.is_on)
        adapter.close()

    def test_trip_is_latched_until_explicit_fresh_safe_reset_and_reset_never_starts(self):
        state = {"current": 4.0}
        reader = lambda: self.reading(motor_current_a=state["current"])
        adapter = self.adapter(reader=reader, sensor_max_age_seconds=0.2)
        adapter.reset_trip()
        adapter.start()
        state["current"] = 50.0
        deadline = time.monotonic() + 2.0
        while not adapter.status()["has_tripped"] and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertTrue(adapter.status()["has_tripped"])
        self.assertFalse(self.output.is_on)
        with self.assertRaises(HardwareUnavailable):
            adapter.start()
        state["current"] = 4.0
        result = adapter.reset_trip()
        self.assertFalse(result["has_tripped"])
        self.assertFalse(result["is_running"])
        self.assertFalse(self.output.is_on)
        adapter.close()

    def test_maximum_runtime_watchdog_trips_even_without_caller(self):
        adapter = self.adapter(max_runtime_seconds=0.15, sensor_max_age_seconds=2.0)
        adapter.reset_trip()
        adapter.start()
        deadline = time.monotonic() + 1.5
        while not adapter.status()["has_tripped"] and time.monotonic() < deadline:
            time.sleep(0.02)
        status = adapter.status()
        self.assertTrue(status["has_tripped"])
        self.assertEqual(status["active_fault"], "MAX_RUNTIME_EXCEEDED")
        self.assertFalse(status["is_running"])
        self.assertFalse(self.output.is_on)
        adapter.close()

    def test_sensor_outside_configured_envelope_latches_trip(self):
        adapter = self.adapter(reader=lambda: self.reading(flow_rate_lpm=0.0), startup_grace_seconds=0.05)
        adapter.reset_trip()  # zero flow/current are valid while OFF
        adapter.start()
        deadline = time.monotonic() + 1
        while not adapter.status()["has_tripped"] and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertTrue(adapter.status()["has_tripped"])
        self.assertFalse(self.output.is_on)
        adapter.close()

    def test_boot_requires_explicit_safe_reset_before_first_on(self):
        adapter = self.adapter()
        self.assertTrue(adapter.status()["has_tripped"])
        self.assertEqual(adapter.status()["active_fault"], "BOOT_INTERLOCK_RESET_REQUIRED")
        with self.assertRaises(HardwareUnavailable):
            adapter.start()
        self.assertFalse(self.output.is_on)
        adapter.reset_trip()
        self.assertTrue(adapter.start()["is_running"])
        adapter.close()

    def test_blocked_sensor_cannot_block_off_or_max_runtime_cutoff(self):
        def make_blocked_adapter(max_runtime):
            entered, release = threading.Event(), threading.Event()
            block = threading.Event()

            def reader():
                if block.is_set():
                    entered.set()
                    release.wait(3)
                return self.reading()

            adapter = self.adapter(reader=reader, max_runtime_seconds=max_runtime,
                                   sensor_max_age_seconds=0.2,
                                   sensor_read_timeout_seconds=2.0,
                                   startup_grace_seconds=0)
            adapter.reset_trip()
            adapter.start()
            block.set()
            return adapter, entered, release

        adapter, entered, release = make_blocked_adapter(5.0)
        self.assertTrue(entered.wait(1), "watchdog did not enter blocked sensor callback")
        started = time.monotonic()
        adapter.stop()
        self.assertLess(time.monotonic() - started, 0.2)
        release.set()
        adapter.close()

        # A separate adapter proves runtime cutoff is independent of that callback.
        adapter, entered, release = make_blocked_adapter(1.5)
        self.assertTrue(entered.wait(1), "watchdog did not enter blocked sensor callback")
        deadline = time.monotonic() + 2
        while not adapter.status()["has_tripped"] and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertTrue(adapter.status()["has_tripped"])
        self.assertEqual(adapter.status()["active_fault"], "MAX_RUNTIME_EXCEEDED")
        self.assertFalse(self.output.is_on)
        release.set()
        adapter.close()
        time.sleep(0.05)
        self.assertTrue(all(t.daemon for t in threading.enumerate()
                            if t.name.startswith("agrimind-")))

    def test_camera_unconfigured_has_no_fallback_image(self):
        camera = CameraSnapshotAdapter()
        self.assertFalse(camera.available)
        with self.assertRaises(HardwareUnavailable):
            camera.capture_jpeg()
        camera.close()

    def test_cleanup_is_idempotent_and_thread_safe(self):
        adapter = self.adapter()
        adapter.reset_trip()
        adapter.start()
        workers = [threading.Thread(target=adapter.close) for _ in range(4)]
        for worker in workers:
            worker.start()
        for worker in workers:
            worker.join(timeout=1)
        self.assertFalse(adapter.status()["connected"])
        self.assertFalse(self.output.is_on)
        self.assertEqual(self.output.close_calls, 1)


if __name__ == "__main__":
    unittest.main()
