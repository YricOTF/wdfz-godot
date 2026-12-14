"""The final rendered frame belongs to its crossing, even when the model becomes ready."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools" / "benchmarks"))
from campus_load import validate_route


class LoadReportTests(unittest.TestCase):
    def setUp(self):
        outgoing = [f"region{i}" for i in range(23)]
        self.route = []
        origin = "out"
        for target in outgoing + outgoing[-2::-1]:
            self.route.append({"direction": "outbound" if len(self.route) < len(outgoing) else "inbound",
                               "from": origin, "to": target, "model_ms": 30_000,
                               "frames_ms": {"samples": 2, "max": 25_495.9}})
            origin = target

    def test_budget_includes_first_presentation(self):
        validate_route({"route": self.route})
        for duration in (30_000.001, 35_267, float("nan")):
            self.route[9]["model_ms"] = duration
            with self.assertRaisesRegex(ValueError, "budget"):
                validate_route({"route": self.route})

    def test_complete_return_is_required(self):
        with self.assertRaises(ValueError):
            validate_route({"route": self.route[:-1]})
        self.route[-1]["to"] = "other"
        with self.assertRaises(ValueError):
            validate_route({"route": self.route})

    def test_missing_frames_and_discontinuities(self):
        self.route[-1]["frames_ms"]["samples"] = 0
        with self.assertRaisesRegex(ValueError, "frame"):
            validate_route({"route": self.route})
        self.route[3]["from"] = "other"
        with self.assertRaisesRegex(ValueError, "interrupted"):
            validate_route({"route": self.route})
