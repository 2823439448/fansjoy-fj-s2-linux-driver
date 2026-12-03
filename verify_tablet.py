#!/usr/bin/env python3
"""Measure the raw tablet range as exposed through libinput.

The tool applies an identity calibration matrix to a temporary libinput
context.  This bypasses KDE rotation and calibration, so the resulting
coordinates show whether the driver exposes the complete hardware area.

Usage:
    python3 verify_tablet.py
"""

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path


INPUT_EVENT = re.compile(r"\b([0-9]+\.[0-9]+)\*?/([0-9]+\.[0-9]+)\*?\b")
DEVICE_SIZE = re.compile(r"\bsize ([0-9]+)x([0-9]+)mm\b")
EVENT_NAME = re.compile(r"\bTABLET_TOOL_(?:AXIS|TIP|PROXIMITY)\b")


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--duration", type=float, default=20.0,
                        help="measurement duration in seconds")
    parser.add_argument("--event",
                        help="event device; autodetected from the tablet by default")
    parser.add_argument("--coverage", type=float, default=90.0,
                        help="minimum acceptable percentage on each axis")
    parser.add_argument("--log", default="verify_tablet.log",
                        help="raw libinput debug-events log")
    return parser.parse_args()


def find_event():
    matches = glob.glob(
        "/dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse")
    if len(matches) != 1:
        raise RuntimeError("could not uniquely find the Fansjoy event device")
    return os.path.realpath(matches[0])


def find_libinput():
    for candidate in (
        shutil.which("libinput-debug-events"),
        "/usr/libexec/libinput/libinput-debug-events",
        "/usr/lib/libinput/libinput-debug-events",
    ):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    raise RuntimeError(
        "libinput-debug-events not found; install it with: "
        "sudo apt install libinput-tools")


def main():
    args = parse_args()
    try:
        event = args.event or find_event()
        tool = find_libinput()
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    command = [
        tool,
        "--device", event,
        "--set-calibration=1.0 0.0 0.0 0.0 1.0 0.0",
    ]
    process = subprocess.Popen(
        command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    print("Move the pen over the complete tablet in this order:")
    print("  left to right, top to bottom, then all four corners.")
    print(f"Measuring for {args.duration:.0f} seconds...\n")

    xs = []
    ys = []
    raw_lines = []
    width = height = None
    deadline = time.monotonic() + args.duration

    try:
        while time.monotonic() < deadline:
            line = process.stdout.readline()
            if not line:
                time.sleep(0.02)
                continue
            raw_lines.append(line)
            size = DEVICE_SIZE.search(line)
            if size:
                width, height = map(int, size.groups())
            if not EVENT_NAME.search(line):
                continue
            match = INPUT_EVENT.search(line)
            if match:
                x, y = map(float, match.groups())
                if x or y:
                    xs.append(x)
                    ys.append(y)
    finally:
        process.terminate()
        try:
            process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            process.kill()

    if not xs:
        print("FAIL: no pen events received")
        return 1
    if not width or not height:
        print("FAIL: device physical size was not reported")
        return 1

    Path(args.log).write_text("".join(raw_lines), encoding="utf-8")

    x_limit = width * 1.05
    y_limit = height * 1.05
    valid = [(x, y) for x, y in zip(xs, ys)
             if -1.0 <= x <= x_limit and -1.0 <= y <= y_limit]
    outliers = len(xs) - len(valid)
    if not valid:
        print("FAIL: no in-range coordinates after filtering outliers")
        return 1

    valid_x = sorted(x for x, _ in valid)
    valid_y = sorted(y for _, y in valid)
    x_min, x_max = valid_x[0], valid_x[-1]
    y_min, y_max = valid_y[0], valid_y[-1]
    x_low, x_high = valid_x[len(valid_x) // 100], valid_x[-1 - len(valid_x) // 100]
    y_low, y_high = valid_y[len(valid_y) // 100], valid_y[-1 - len(valid_y) // 100]
    x_coverage = max(0.0, min(100.0, (x_high - x_low) * 100.0 / width))
    y_coverage = max(0.0, min(100.0, (y_high - y_low) * 100.0 / height))

    print(f"device size: {width} x {height} mm")
    print(f"samples:     {len(xs)}")
    print(f"outliers:    {outliers} coordinates outside 0..{x_limit:.1f} x "
          f"0..{y_limit:.1f} mm")
    print(f"raw X:       {x_min:.2f} .. {x_max:.2f} mm "
          f"({x_coverage:.1f}%)")
    print(f"raw Y:       {y_min:.2f} .. {y_max:.2f} mm "
          f"({y_coverage:.1f}%)")
    print(f"1%-99% X:    {x_low:.2f} .. {x_high:.2f} mm")
    print(f"1%-99% Y:    {y_low:.2f} .. {y_high:.2f} mm")
    print(f"raw log:     {args.log}")

    if (x_low > width * 0.1 or x_high < width * 0.9 or
            y_low > height * 0.1 or y_high < height * 0.9):
        print("FAIL: corner coverage did not reach all four physical edges")
        return 1
    if x_coverage < args.coverage or y_coverage < args.coverage:
        print(f"FAIL: axis coverage is below {args.coverage:.1f}%")
        return 1
    if outliers > max(10, len(xs) // 100):
        print(f"FAIL: too many out-of-range coordinates ({outliers})")
        return 1

    print("PASS: both axes expose the complete physical tablet range")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
