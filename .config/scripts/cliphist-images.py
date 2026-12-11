#!/usr/bin/env python3
"""
cliphist-images.py — Decode cliphist image entries to temp files

Outputs tab-separated lines:
  fullLine\tfilepath\tsize_label

Used by ClipboardOverlay for image preview thumbnails.

Thumbnails are content-addressed: each entry is keyed by a hash of its cliphist
line, so repeated opens reuse already-decoded files instead of wiping the dir
and re-spawning `cliphist decode` for every entry. Stale previews (older than
PRUNE_AGE) are removed lazily.
"""
import hashlib
import os
import re
import subprocess
import sys
import time
from pathlib import Path

PREVIEW_DIR = Path("/tmp/cliphist-preview")
PREVIEW_DIR.mkdir(exist_ok=True)

PRUNE_AGE = 3600  # seconds — drop previews not touched within the last hour
MAX_ENTRIES = 20

# Lazy prune: only remove genuinely stale files, keep the warm cache.
_now = time.time()
for f in PREVIEW_DIR.iterdir():
    try:
        if _now - f.stat().st_mtime > PRUNE_AGE:
            f.unlink()
    except Exception:
        pass


def _key(full_line: str, ext: str) -> Path:
    h = hashlib.sha1(full_line.encode()).hexdigest()[:12]
    return PREVIEW_DIR / f"{h}{ext}"


def main():
    result = subprocess.run(
        ["cliphist", "list"],
        capture_output=True, text=True, timeout=5,
    )
    if result.returncode != 0:
        return

    entries = []
    for line in result.stdout.splitlines():
        if not line:
            continue
        tab = line.find("\t")
        if tab < 0:
            continue
        display = line[tab + 1:]

        # Match binary data entries: [[ binary data 314 KiB png 809x600 ]]
        m = re.match(
            r"\[\[\s*binary data\s+(\d+\s*\S+)\s+"
            r"(png|jpg|jpeg|gif|webp|bmp|svg)\s+(\d+x\d+)\s*\]\]",
            display,
        )
        if not m:
            continue

        size_label = m.group(1)
        fmt = m.group(2).lower()
        dimensions = m.group(3)

        ext_map = {"png": ".png", "jpg": ".jpg", "jpeg": ".jpg", "gif": ".gif",
                   "webp": ".webp", "bmp": ".bmp", "svg": ".svg"}
        ext = ext_map.get(fmt, ".png")

        entries.append((line, size_label + " \u00b7 " + dimensions, ext))

    for full_line, size_label, ext in entries[:MAX_ENTRIES]:
        out_path = _key(full_line, ext)

        if out_path.exists():
            # Warm cache hit — refresh mtime so it survives the next prune.
            try:
                os.utime(out_path, None)
            except Exception:
                pass
            print(f"{full_line}\t{out_path}\t{size_label}")
            continue

        try:
            proc = subprocess.run(
                ["cliphist", "decode"],
                input=full_line.encode(), capture_output=True, text=False,
                timeout=5,
            )
            if proc.returncode == 0 and proc.stdout:
                out_path.write_bytes(proc.stdout)
                print(f"{full_line}\t{out_path}\t{size_label}")
        except Exception:
            pass


if __name__ == "__main__":
    main()
