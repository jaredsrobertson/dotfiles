#!/usr/bin/env python3
"""
wallpaper-compose.py — Compose a themed wallpaper

Takes a source image, crops/resizes to 50% of monitor resolution,
adds a photo-print border and drop shadow, centers on bg-colored canvas.

Monitor resolution is detected (not hardcoded) so the composed image lands
centered on whatever panel it is shown on:
    1. --monitor-w / --monitor-h flags, or MONITOR_W / MONITOR_H env vars
    2. hyprctl monitors -j  -> the focused monitor's transformed resolution
    3. fallback 2560x1600
theme-switch passes the detected size via env so the detection runs once there
rather than spawning hyprctl twice.

Usage:
    wallpaper-compose.py <source> <bg_hex> <output> [options]

Options:
    --monitor-w INT     Override monitor width  (default: detect)
    --monitor-h INT     Override monitor height (default: detect)
    --tint FLOAT        Tint strength over image 0.0-1.0 (default: 0.12)
    --scale FLOAT       Image scale relative to monitor (default: 0.5)
    --border-color HEX  Border color for photo frame (default: #ffffff)
    --border-width INT  Border width in px (default: 6)
    --shadow-offset INT Shadow offset in px (default: 12)
    --shadow-blur INT   Shadow blur radius in px (default: 25)
    --shadow-opacity FLOAT  Shadow opacity 0.0-1.0 (default: 0.5)
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image, ImageFilter
except ImportError:
    print("Error: Pillow is required. Install with: pip install Pillow", file=sys.stderr)
    sys.exit(1)

FALLBACK_W = 2560
FALLBACK_H = 1600


def detect_monitor() -> tuple[int, int]:
    """Resolve target resolution: env -> hyprctl focused monitor -> fallback."""
    env_w = os.environ.get("MONITOR_W")
    env_h = os.environ.get("MONITOR_H")
    if env_w and env_h:
        try:
            return int(env_w), int(env_h)
        except ValueError:
            pass

    try:
        out = subprocess.run(
            ["hyprctl", "monitors", "-j"],
            capture_output=True, text=True, timeout=3,
        ).stdout
        monitors = json.loads(out)
        focused = next((m for m in monitors if m.get("focused")), None)
        mon = focused or (monitors[0] if monitors else None)
        if mon:
            w = int(mon.get("width", 0))
            h = int(mon.get("height", 0))
            # Account for 90/270 rotation (transform 1,3,5,7 swap axes)
            if int(mon.get("transform", 0)) in (1, 3, 5, 7):
                w, h = h, w
            if w > 0 and h > 0:
                return w, h
    except Exception:
        pass

    return FALLBACK_W, FALLBACK_H


def hex_to_rgb(hex_color: str) -> tuple[int, int, int]:
    h = hex_color.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def luminance(rgb: tuple[int, int, int]) -> float:
    """Relative luminance (0=black, 1=white)."""
    r, g, b = (c / 255.0 for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def crop_center_fill(img: Image.Image, target_w: int, target_h: int) -> Image.Image:
    """Resize and center-crop to exactly fill target dimensions."""
    src_w, src_h = img.size
    target_ratio = target_w / target_h
    src_ratio = src_w / src_h

    if src_ratio > target_ratio:
        new_h = target_h
        new_w = int(src_w * (target_h / src_h))
    else:
        new_w = target_w
        new_h = int(src_h * (target_w / src_w))

    img = img.resize((new_w, new_h), Image.LANCZOS)
    left = (new_w - target_w) // 2
    top = (new_h - target_h) // 2
    return img.crop((left, top, left + target_w, top + target_h))


def apply_tint(img: Image.Image, bg_rgb: tuple[int, int, int], strength: float) -> Image.Image:
    """Overlay a semi-transparent layer of bg color."""
    if strength <= 0:
        return img
    tint = Image.new("RGBA", img.size, (*bg_rgb, int(255 * strength)))
    if img.mode != "RGBA":
        img = img.convert("RGBA")
    return Image.alpha_composite(img, tint)


def make_shadow(
    width: int,
    height: int,
    offset: int,
    blur_radius: int,
    opacity: float,
) -> Image.Image:
    """Create a drop shadow image (RGBA) for a rectangle of given size."""
    pad = blur_radius * 2 + offset
    sw = width + pad * 2
    sh = height + pad * 2

    shadow = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))

    alpha = int(255 * opacity)
    shadow_rect = Image.new("RGBA", (width, height), (0, 0, 0, alpha))

    sx = pad + offset
    sy = pad + offset
    shadow.paste(shadow_rect, (sx, sy))

    r, g, b, a = shadow.split()
    a = a.filter(ImageFilter.GaussianBlur(radius=blur_radius))
    shadow = Image.merge("RGBA", (r, g, b, a))

    return shadow, pad


def compose(
    source_path: str,
    bg_hex: str,
    output_path: str,
    monitor_w: int,
    monitor_h: int,
    tint_strength: float = 0.12,
    scale: float = 0.5,
    border_color_hex: str = "#ffffff",
    border_width: int = 6,
    shadow_offset: int = 12,
    shadow_blur: int = 25,
    shadow_opacity: float = 0.5,
) -> None:
    bg_rgb = hex_to_rgb(bg_hex)
    border_rgb = hex_to_rgb(border_color_hex)
    bg_lum = luminance(bg_rgb)

    # Load and crop source image
    src = Image.open(source_path).convert("RGB")
    inset_w = int(monitor_w * scale)
    inset_h = int(monitor_h * scale)
    inset = crop_center_fill(src, inset_w, inset_h)

    # Apply subtle bg tint
    inset = apply_tint(inset, bg_rgb, tint_strength).convert("RGB")

    # Build the framed image: border around the photo
    frame_w = inset_w + border_width * 2
    frame_h = inset_h + border_width * 2
    frame = Image.new("RGB", (frame_w, frame_h), border_rgb)
    frame.paste(inset, (border_width, border_width))

    # Create full canvas
    canvas = Image.new("RGBA", (monitor_w, monitor_h), (*bg_rgb, 255))

    # Center position for the frame
    cx = (monitor_w - frame_w) // 2
    cy = (monitor_h - frame_h) // 2

    # Add drop shadow if bg is dark enough for it to show
    if bg_lum < 0.02:
        effective_shadow_opacity = shadow_opacity * 0.3
    elif bg_lum < 0.05:
        effective_shadow_opacity = shadow_opacity * 0.6
    else:
        effective_shadow_opacity = shadow_opacity

    if effective_shadow_opacity > 0.05:
        shadow_img, shadow_pad = make_shadow(
            frame_w, frame_h,
            shadow_offset, shadow_blur, effective_shadow_opacity,
        )
        shadow_x = cx - shadow_pad
        shadow_y = cy - shadow_pad
        canvas = Image.alpha_composite(canvas, _place_on_canvas(
            shadow_img, monitor_w, monitor_h, shadow_x, shadow_y,
        ))

    # Paste the framed photo
    frame_rgba = frame.convert("RGBA")
    canvas.paste(frame_rgba, (cx, cy), frame_rgba)

    # Save
    canvas.convert("RGB").save(output_path, "PNG")


def _place_on_canvas(
    img: Image.Image, canvas_w: int, canvas_h: int, x: int, y: int,
) -> Image.Image:
    """Place an RGBA image onto a transparent canvas at (x, y)."""
    result = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    result.paste(img, (x, y))
    return result


def main():
    parser = argparse.ArgumentParser(description="Compose a themed wallpaper")
    parser.add_argument("source", help="Path to source wallpaper image")
    parser.add_argument("bg", help="Background hex color (e.g. #1a1b26)")
    parser.add_argument("output", help="Output path for composed wallpaper")
    parser.add_argument("--monitor-w", type=int, default=0, help="Monitor width override (0 = detect)")
    parser.add_argument("--monitor-h", type=int, default=0, help="Monitor height override (0 = detect)")
    parser.add_argument("--tint", type=float, default=0.12, help="Tint strength 0.0-1.0 (default: 0.12)")
    parser.add_argument("--scale", type=float, default=0.5, help="Image scale relative to monitor (default: 0.5)")
    parser.add_argument("--border-color", default="#ffffff", help="Border hex color (default: #ffffff)")
    parser.add_argument("--border-width", type=int, default=6, help="Border width in px (default: 6)")
    parser.add_argument("--shadow-offset", type=int, default=12, help="Shadow offset in px (default: 12)")
    parser.add_argument("--shadow-blur", type=int, default=25, help="Shadow blur radius (default: 25)")
    parser.add_argument("--shadow-opacity", type=float, default=0.5, help="Shadow opacity 0.0-1.0 (default: 0.5)")
    args = parser.parse_args()

    if not Path(args.source).is_file():
        print(f"Error: Source image not found: {args.source}", file=sys.stderr)
        sys.exit(1)

    if args.monitor_w > 0 and args.monitor_h > 0:
        mon_w, mon_h = args.monitor_w, args.monitor_h
    else:
        mon_w, mon_h = detect_monitor()

    compose(
        args.source, args.bg, args.output,
        monitor_w=mon_w,
        monitor_h=mon_h,
        tint_strength=args.tint,
        scale=args.scale,
        border_color_hex=args.border_color,
        border_width=args.border_width,
        shadow_offset=args.shadow_offset,
        shadow_blur=args.shadow_blur,
        shadow_opacity=args.shadow_opacity,
    )


if __name__ == "__main__":
    main()
