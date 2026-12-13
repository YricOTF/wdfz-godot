"""Offline counter fixtures only. No attached phone is required."""
import json
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools" / "benchmarks"))
import android_session as monitor


DEBUG, RELEASE = monitor.PACKAGES
LAYER = f"SurfaceView[{DEBUG}/org.godotengine.game.GodotApp]#18(BLAST)"
TEMP = """Thermal Status: 0
Cached temperatures:
 Temperature{mValue=99.0, mType=0, mName=CPU, mStatus=6}
Current temperatures from HAL:
 Temperature{mValue=41.2, mType=0, mName=CPU1, mStatus=0}
 Temperature{mValue=40.1, mType=0, mName=CPU2, mStatus=0}
 Temperature{mValue=NaN, mType=1, mName=GPU, mStatus=0}
 Temperature{mValue=31.0, mType=2, mName=battery, mStatus=0}
Current cooling devices from HAL:
 Temperature{mValue=85.0, mType=0, mName=CPU, mStatus=0}
"""


class Counters(unittest.TestCase):
    def test_exact_layer(self):
        listing = f"Background for {LAYER}\nSurfaceView[{DEBUG}/game]\n{LAYER}\nother"
        self.assertIsNone(monitor.surface(listing, RELEASE))
        self.assertEqual(monitor.surface(listing, DEBUG), LAYER)
        self.assertIsNone(monitor.surface(listing + "\n" + LAYER.replace("18", "22"), DEBUG))

    def test_latency(self):
        rows = f"16666666\n1 0 2\n2 {monitor.PENDING} 1\n7 42 3\n2 9 6\n6 42 2\n-1 -2 -3"
        self.assertEqual(monitor.presentations(rows), [9, 42])

    def test_watermark_and_tail(self):
        history = monitor.Timeline()
        history.observe(LAYER, [1, 60_000_000])
        history.observe(LAYER, [60_000_000, 70_000_000, 120_000_000])
        history.observe(LAYER, [70_000_000, 120_000_000])
        self.assertEqual(history.summary(), dict(samples=2, gaps=0, empty_polls=0, p50_ms=10, p95_ms=50,
                                                p99_ms=50, max_ms=50, over_33_ms=1, one_percent_low_fps=20))

    def test_discontinuities(self):
        history = monitor.Timeline()
        history.observe(LAYER, [3])
        history.observe(LAYER, [9, 12])
        history.observe("new", [12, 14])
        history.observe("new", [])
        history.observe("new", [31])
        self.assertEqual(history.summary(), dict(samples=0, gaps=3, empty_polls=1))

    def test_memory(self):
        self.assertEqual(monitor.memory_kib("TOTAL PSS:  153122 TOTAL RSS: 161515"), 153122)
        self.assertEqual(monitor.memory_kib("  TOTAL  54321   988"), 54321)
        self.assertIsNone(monitor.memory_kib("TOTAL RSS: 50"))

    def test_live_thermal_only(self):
        self.assertEqual(monitor.thermal(TEMP),
                         dict(thermal_status=0, temperatures_c=dict(cpu=41.2, battery=31.0)))
        self.assertEqual(monitor.thermal(TEMP.split("Current temperatures")[0])["temperatures_c"], {})

    def simulate(self, no_thermal=False, restart=False):
        frame_time = iter(("1 10000000 1", "1 10000000 1\n2 25000000 2"))
        pids = iter(["152", "152", "263" if restart else "152"])

        def shell(args, **kwargs):
            self.assertEqual(args[:4], ["adb", "-s", "private", "shell"])
            cmd = shlex.split(args[-1])
            if cmd == ["pidof", DEBUG]:
                out = next(pids)
            elif cmd == ["dumpsys", "SurfaceFlinger", "--latency", LAYER]:
                out = next(frame_time)
            else:
                out = {"dumpsys SurfaceFlinger --list": LAYER + "\nUnrelated",
                       "getprop ro.product.model": "Test Device", "getprop ro.build.version.sdk": "34",
                       "dumpsys meminfo 152": "TOTAL PSS: 4567",
                       "dumpsys thermalservice": "" if no_thermal else TEMP}[" ".join(cmd)]
            return subprocess.CompletedProcess(args, 0, out, "")

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "out.json"
            argv = ["session", "--serial", "private", "--output", str(path), "--variant", "Low", "--seconds", "1"]
            with patch.object(sys, "argv", argv), patch.object(subprocess, "run", shell), \
                    patch.object(monitor.time, "monotonic", side_effect=[0, 0, 0.25, 0.5, 1, 1]), \
                    patch.object(monitor.time, "sleep"):
                if no_thermal or restart:
                    with self.assertRaisesRegex(SystemExit, "Incomplete"):
                        monitor.main()
                else:
                    monitor.main()
            report = path.read_text()
            for hidden in ("private", "Unrelated", LAYER):
                self.assertNotIn(hidden, report)
            return json.loads(report)

    def test_report(self):
        report = self.simulate()
        self.assertTrue(report["complete"])
        self.assertEqual(report["peak_pss_kib"], 4567)
        self.assertEqual(report["presentation"]["max_ms"], 15)

    def test_unavailable_counter_fails(self):
        report = self.simulate(no_thermal=True)
        self.assertFalse(report["complete"])
        self.assertEqual(report["missing_counters"], ["temperatures_c", "thermal_status"])

    def test_process_change_fails(self):
        report = self.simulate(restart=True)
        self.assertTrue(report["process_changed"])
        self.assertFalse(report["complete"])


if __name__ == "__main__":
    unittest.main()
