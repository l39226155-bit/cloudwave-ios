#!/usr/bin/env python3
"""Generate the 1024x1024 app icon deterministically.

Reproducible on purpose: the icon is drawn from a fixed specification, so
regenerating it on any machine yields byte-identical pixel content.

Usage:  python scripts/make-icon.py
Output: Cloudwave/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
"""

from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
OUT = pathlib.Path(__file__).resolve().parent.parent / (
    "Cloudwave/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
)

# SoundCloud-adjacent orange, kept as our own palette.
TOP = (255, 128, 56)
BOTTOM = (206, 54, 4)
GLOW = (255, 175, 110)

# Waveform bar heights as a fraction of the icon size.
BARS = [0.16, 0.30, 0.46, 0.62, 0.78, 0.58, 0.36, 0.22, 0.14]


def gradient() -> Image.Image:
    image = Image.new("RGB", (SIZE, SIZE), BOTTOM)
    draw = ImageDraw.Draw(image)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        # Ease the blend so the light area sits slightly above centre.
        eased = t ** 1.6
        colour = tuple(
            int(round(TOP[i] + (BOTTOM[i] - TOP[i]) * eased)) for i in range(3)
        )
        draw.line([(0, y), (SIZE, y)], fill=colour)
    return image


def add_glow(image: Image.Image) -> None:
    glow = Image.new("RGB", (SIZE, SIZE), (0, 0, 0))
    draw = ImageDraw.Draw(glow)
    cx, cy = int(SIZE * 0.32), int(SIZE * 0.22)
    radius = int(SIZE * 0.62)
    steps = 60
    for i in range(steps, 0, -1):
        r = int(radius * i / steps)
        strength = (1 - i / steps) ** 2
        colour = tuple(int(round(c * strength * 0.5)) for c in GLOW)
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour)
    glow = glow.filter(ImageFilter.GaussianBlur(60))
    image.paste(Image.blend(image, glow, 0.32), (0, 0))


def add_waveform(image: Image.Image) -> None:
    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    bar_width = int(SIZE * 0.052)
    gap = int(SIZE * 0.030)
    total_width = len(BARS) * bar_width + (len(BARS) - 1) * gap
    start_x = (SIZE - total_width) // 2
    centre_y = SIZE // 2

    for index, fraction in enumerate(BARS):
        height = int(SIZE * fraction)
        x0 = start_x + index * (bar_width + gap)
        x1 = x0 + bar_width
        y0 = centre_y - height // 2
        y1 = centre_y + height // 2
        draw.rounded_rectangle(
            [x0, y0, x1, y1],
            radius=bar_width // 2,
            fill=(255, 255, 255, 255),
        )

    image.paste(Image.alpha_composite(image.convert("RGBA"), overlay).convert("RGB"), (0, 0))


def main() -> None:
    image = gradient()
    add_glow(image)
    add_waveform(image)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, format="PNG", optimize=True)
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes, {image.size[0]}x{image.size[1]})")


if __name__ == "__main__":
    main()
