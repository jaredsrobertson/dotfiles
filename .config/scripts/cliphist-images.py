#!/usr/bin/env python3
"""
cliphist-images.py — Decode cliphist image entries to temp files

Outputs tab-separated lines:
  fullLine\tfilepath\tsize_label

Used by ClipboardOverlay for image preview thumbnails.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

PREVIEW_DIR = Path("/tmp/cliphist-preview")
PREVIEW_DIR.mkdir(exist_ok=True)

# Clean old previews
for f in PREVIEW_DIR.iterdir():
    try:
        f.unlink()
    except Exception:
        pass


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
        m = re.match(r"\[\[\s*binary data\s+(\d+\s*\S+)\s+(png|jpg|jpeg|gif|webp|bmp|svg)\s+(\d+x\d+)\s*\]\]", display)
        if not m:
            continue

        size_label = m.group(1)
        fmt = m.group(2).lower()
        dimensions = m.group(3)

        # Determine extension
        ext_map = {"png": ".png", "jpg": ".jpg", "jpeg": ".jpg", "gif": ".gif",
                   "webp": ".webp", "bmp": ".bmp", "svg": ".svg"}
        ext = ext_map.get(fmt, ".png")

        entries.append((line, size_label + " · " + dimensions, ext))

    # Decode each image (limit to 20 most recent)
    for i, (full_line, size_label, ext) in enumerate(entries[:20]):
        out_path = PREVIEW_DIR / f"{i}{ext}"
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
