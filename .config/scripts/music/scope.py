#!/usr/bin/env python3
"""Oscilloscope samples for the music panel visualizer (Visualizer.qml, "scope").

Records raw audio with pacat from the Music output's monitor (argv[1], default
the default output's monitor) and prints one frame per line, 30 per second:
256 integers in -100..100. Each frame starts at a rising zero crossing, so a
steady tone stands still instead of scrolling. Auto-gain follows the loudest
recent peak, with a floor so silence stays flat.

Runs only while the scope is on screen; QuickShell kills it otherwise (pacat
then exits on the closed pipe).
"""

import array
import signal
import subprocess
import sys

RATE = 48000
FPS = 30
WINDOW = 1024          # samples shown per frame (~21 ms)
POINTS = 256
FLOOR = 1200           # minimum peak for gain: quiet noise stays small

device = sys.argv[1] if len(sys.argv) > 1 else "@DEFAULT_MONITOR@"
rec = subprocess.Popen(
    ["pacat", "--record", "-d", device, "--format=s16le", f"--rate={RATE}",
     "--channels=1", "--raw", "--latency-msec=20"],
    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)


def stop(*_):
    rec.terminate()
    sys.exit(0)


signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGINT, stop)

frame_bytes = (RATE // FPS) * 2
step = WINDOW // POINTS
peak_hold = FLOOR
out = sys.stdout

while True:
    data = rec.stdout.read(frame_bytes)
    if not data or len(data) < frame_bytes:
        stop()
    buf = array.array("h")
    buf.frombytes(data)
    if sys.byteorder == "big":
        buf.byteswap()
    # Trigger: first rising zero crossing that leaves room for a full window.
    start, last = 0, len(buf) - WINDOW
    for i in range(1, last):
        if buf[i - 1] < -64 and buf[i] >= 0:
            start = i
            break
    seg = buf[start:start + WINDOW:step]
    peak = max(max(seg), -min(seg), 1)
    peak_hold = max(peak, peak_hold * 0.97, FLOOR)
    scale = 100 / peak_hold
    out.write(";".join(str(int(x * scale)) for x in seg) + "\n")
    out.flush()
