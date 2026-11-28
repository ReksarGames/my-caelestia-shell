import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "monitor", Path(__file__).resolve().parents[1] / "modules/electricity/monitor.py")
monitor = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(monitor)


class MonitorTests(unittest.TestCase):
    def test_dates_and_unknown_tomorrow(self):
        result = monitor.normalize({
            "today": {"date": "2026-03-29T00:00:00+02:00", "status": "NoOutages"},
            "tomorrow": {"date": "2026-03-30T00:00:00+03:00", "status": "WaitingForSchedule"}})
        slot, = result["slots"]
        self.assertEqual(slot["end"] - slot["start"], 23 * 3600)
        self.assertEqual(slot["end"], result["days"][1]["start"])

    def test_private_cache_offline_disable_and_change_address(self):
        with tempfile.TemporaryDirectory() as directory:
            config, cache = (Path(directory) / k for k in ("config", "cache"))
            with patch.multiple(monitor, CONFIG=config, CACHE=cache):
                cfg = monitor.DEFAULT | dict(enabled=True)
                cfg.update({key: dict(id=0, value="") for key in monitor.FIELDS})
                monitor.run(dict(op="save", cfg=cfg))
                with patch.object(monitor, "get", side_effect=[
                        {"group": 1, "subgroup": 2},
                        {"1.2": {"today": {"date": "2026-03-29T00:00:00+02:00",
                                           "status": "EmergencyShutdowns"}}}]):
                    data = monitor.run(dict(op="refresh"))["data"]
                with patch.object(monitor, "get", side_effect=TimeoutError):
                    with self.assertRaises(TimeoutError):
                        monitor.run(dict(op="refresh"))
                    self.assertEqual(monitor.run(dict(op="load"))["data"], data)
                    cfg["enabled"] = False
                    monitor.run(dict(op="save", cfg=cfg))
                    self.assertEqual(monitor.run(dict(op="refresh")), {})
                    cfg.update(enabled=True, house=None)
                    monitor.run(dict(op="save", cfg=cfg))
                    self.assertFalse(monitor.run(dict(op="load"))["data"])
                for path in (config, cache):
                    self.assertEqual(path.stat().st_mode & 0o777, 0o600)
