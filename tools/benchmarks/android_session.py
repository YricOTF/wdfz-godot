#!/usr/bin/env python3
"""Observe an already running Godot Android build over ADB without changing it.

Measure SurfaceView presentation, not the host activity's UI frames. Never
clear device counters or persist unrelated layer names, logs or serial IDs.
Missing counters and discontinuities are explicit. This is not a GPU timer.
"""
import argparse
import json
import math
from pathlib import Path
import re
import shlex
import subprocess
import time


PACKAGES = ("org.wdfz.godot.debug", "org.wdfz.godot")
PENDING = (1 << 63) - 1


def surface(text, package):
    token = re.compile(r"(?<![\w.])" + re.escape(package) + r"(?![\w.])")
    matches = [s.strip() for s in text.splitlines()
               if "SurfaceView" in s and token.search(s) and "Background for" not in s]
    # BLAST exposes both a parent and a buffer-bearing child on Android 12+.
    buffers = [s for s in matches if "BLAST" in s]
    choices = buffers or matches
    return choices[0] if len(choices) == 1 else None


def presentations(text):
    """Second column is actualPresentTime (nanoseconds, monotonic)."""
    frames = set()
    for line in text.splitlines():
        fields = line.split()
        if len(fields) == 3 and all(f.isdecimal() for f in fields):
            at = int(fields[1])
            if 0 < at < PENDING:
                frames.add(at)
    return sorted(frames)


def memory_kib(text):
    match = re.search(r"TOTAL PSS:\s*(\d+)", text) or re.search(r"^\s*TOTAL\s+(\d+)\s+", text, re.M)
    return int(match[1]) if match else None


def thermal(text):
    # Ignore thresholds and histories. Record the maximum observed sensor
    # for each Android temperature type, not a guessed CPU core frequency.
    status = re.search(r"Thermal Status:\s*(\d+)", text, re.I)
    readings = {}
    # AOSP prints cached events before the live HAL section, and threshold
    # information afterwards. Never match stale Temperature entries.
    section = re.search(r"^\s*Current temperatures(?: from HAL)?\s*:\s*$", text, re.I | re.M)
    if section:
        text = re.split(r"^\s*[^{}\n]+:\s*$", text[section.end():], maxsplit=1, flags=re.M)[0]
    else:
        text = ""
    for value, kind in re.findall(r"Temperature\{mValue=(-?[0-9]+(?:\.[0-9]+)?),\s*mType=([0-3]),", text):
        name = ("cpu", "gpu", "battery", "skin")[int(kind)]
        readings[name] = max(readings.get(name, -math.inf), float(value))
    return {"thermal_status": int(status[1]) if status else None, "temperatures_c": readings}


class Timeline:
    def __init__(self):
        self.intervals = []
        self.last = None
        self.layer = None
        self.gaps = 0
        self.empty = 0

    def observe(self, layer, frames):
        # The first dump predates this measurement. It only sets a watermark.
        # Do not invent a long frame when Android replaces or truncates a ring.
        if not layer or not frames:
            self.empty += 1
            if self.last is not None:
                self.gaps += 1
            self.last = None
            return
        if self.last is not None:
            if self.layer != layer or self.last not in frames:
                self.gaps += 1
            else:
                for at in frames:
                    if at > self.last:
                        self.intervals.append((at - self.last) / 1e6)
                        self.last = at
        self.layer, self.last = layer, frames[-1]

    def summary(self):
        data = sorted(self.intervals)
        out = {"samples": len(data), "gaps": self.gaps, "empty_polls": self.empty}
        if not data:
            return out
        for q in (50, 95, 99):
            out[f"p{q}_ms"] = data[math.ceil(len(data) * q / 100) - 1]
        tail = data[-math.ceil(len(data) / 100):]
        return dict(out, max_ms=data[-1], over_33_ms=sum(d > 33 for d in data),
                    one_percent_low_fps=1000 * len(tail) / sum(tail))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--serial")
    parser.add_argument("--package", choices=PACKAGES, default=PACKAGES[0])
    parser.add_argument("--variant", choices=("Low", "Normal", "Ultra"), required=True)
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.seconds < 1:
        parser.error("seconds must be positive")
    adb = [args.adb] + (["-s", args.serial] if args.serial else [])
    errors = {}

    def read(*cmd):
        try:
            result = subprocess.run([*adb, "shell", shlex.join(cmd)], capture_output=True, text=True, timeout=8)
            if result.returncode == 0:
                return result.stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            pass
        key = " ".join(cmd[:2])
        errors[key] = errors.get(key, 0) + 1
        return ""

    pid = read("pidof", args.package)
    if not pid.isdecimal():
        parser.error("select one authorized Android device with the target game process already running")
    info = {"model": read("getprop", "ro.product.model"), "sdk": read("getprop", "ro.build.version.sdk"),
            "package": args.package, "declared_variant": args.variant}
    timeline, memory = Timeline(), []
    start = next_memory = time.monotonic()
    info["process_changed"] = False
    while True:
        now = time.monotonic()
        if read("pidof", args.package) != pid:
            info["process_changed"] = True
            break
        layer = surface(read("dumpsys", "SurfaceFlinger", "--list"), args.package)
        frames = presentations(read("dumpsys", "SurfaceFlinger", "--latency", layer)) if layer else []
        timeline.observe(layer, frames)
        if now >= next_memory:
            memory.append(dict(seconds=round(now - start, 3), pss_kib=memory_kib(read("dumpsys", "meminfo", pid)),
                               **thermal(read("dumpsys", "thermalservice"))))
            next_memory = now + 5
        elapsed = time.monotonic() - start
        if elapsed >= args.seconds:
            break
        time.sleep(min(0.4, args.seconds - elapsed))
    info.update(seconds=round(time.monotonic() - start, 3), presentation=timeline.summary(),
                peak_pss_kib=max((s["pss_kib"] for s in memory if s["pss_kib"] is not None), default=None),
                samples=memory, read_errors=errors)
    missing = []
    for key in ("pss_kib", "temperatures_c", "thermal_status"):
        if not memory or any(s[key] is None or s[key] == {} for s in memory):
            missing.append(key)
    info["missing_counters"] = missing
    info["complete"] = not (info["process_changed"] or not timeline.intervals or timeline.gaps
                           or timeline.empty or errors or missing)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(info, indent=2) + "\n")
    if not info["complete"]:
        raise SystemExit("Incomplete Android sample. See the report for gaps, missing counters or a process change.")


if __name__ == "__main__":
    main()
