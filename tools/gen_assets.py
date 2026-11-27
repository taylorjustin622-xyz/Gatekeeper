#!/usr/bin/env python3
"""Generate placeholder assets for Gatekeeper.

Usage: python3 tools/gen_assets.py path/to/font8x8_basic.h

Outputs (relative to the repo root):
  assets/fonts/font8x8.png      96 ASCII glyphs (32..127), 16 columns x 6 rows of 8x8 cells
  assets/art/monsters/*.png     32x32 placeholder monster sprites, 3 colours + transparent

The font comes from dhepper/font8x8 (public domain).
The monster sprites are throwaway placeholders until Pixel Forge exists.
"""
import os
import re
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def build_font(header_path):
    text = open(header_path, encoding="utf-8", errors="ignore").read()
    rows = re.findall(r"\{\s*((?:0x[0-9A-Fa-f]{2}\s*,\s*){7}0x[0-9A-Fa-f]{2})\s*\}", text)
    glyphs = [[int(v, 16) for v in r.split(",")] for r in rows]
    assert len(glyphs) >= 128, f"expected 128 glyphs, found {len(glyphs)}"
    img = Image.new("RGBA", (16 * 8, 6 * 8), (0, 0, 0, 0))
    px = img.load()
    for code in range(32, 128):
        idx = code - 32
        cx, cy = (idx % 16) * 8, (idx // 16) * 8
        for y, row in enumerate(glyphs[code]):
            for x in range(8):
                if row & (1 << x):  # bit 0 is the leftmost pixel
                    px[cx + x, cy + y] = (255, 255, 255, 255)
    out = os.path.join(ROOT, "assets", "fonts", "font8x8.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("wrote", out)


# Each palette: outline, dark, mid, light  (GBC-style 15-bit friendly colours)
PALETTES = {
    "blobbit": [(40, 16, 40), (136, 56, 120), (216, 112, 184), (255, 216, 240)],
    "cinderling": [(16, 32, 24), (40, 104, 72), (104, 176, 120), (224, 232, 168)],
    "bristlehog": [(32, 24, 16), (112, 72, 40), (176, 128, 72), (240, 208, 160)],
    "gustling": [(16, 32, 32), (40, 128, 112), (96, 200, 168), (216, 248, 224)],
    "sproutkin": [(16, 40, 16), (48, 120, 40), (120, 192, 72), (232, 240, 152)],
    "burrowbug": [(32, 16, 40), (104, 48, 128), (168, 104, 200), (232, 200, 248)],
}


def outline(img, col):
    """Add a 1-pixel outline around every opaque pixel."""
    w, h = img.size
    src = img.copy().load()
    px = img.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] and src[nx, ny][:3] != col:
                        px[x, y] = col + (255,)
                        break


def eyes(d, pal, x1, x2, y):
    for x in (x1, x2):
        d.rectangle([x, y, x + 2, y + 3], fill=pal[3])
        d.rectangle([x + 1, y + 1, x + 2, y + 3], fill=pal[0])


def sprite(name):
    pal = PALETTES[name]
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if name == "blobbit":  # Ooze: a wobbly jelly block with floating bubbles and one big eye
        d.rounded_rectangle([5, 9, 26, 28], radius=6, fill=pal[2])
        d.rounded_rectangle([5, 22, 26, 28], radius=4, fill=pal[1])
        d.ellipse([3, 25, 9, 30], fill=pal[1])
        d.ellipse([22, 25, 28, 30], fill=pal[1])
        for bx, by in ((8, 12), (21, 13), (19, 24)):
            d.ellipse([bx, by, bx + 2, by + 2], fill=pal[3])
        d.ellipse([11, 13, 20, 21], fill=pal[3])
        d.ellipse([14, 15, 18, 20], fill=pal[0])
        d.point((15, 16), fill=pal[3])
    elif name == "cinderling":  # Drake: squat armoured lizard with a club tail and horn crest
        d.ellipse([6, 13, 24, 28], fill=pal[2])
        d.ellipse([14, 6, 28, 18], fill=pal[2])
        d.line([6, 22, 2, 18], fill=pal[1], width=3)
        d.ellipse([0, 14, 5, 19], fill=pal[1])
        for x in (9, 13, 17):
            d.rectangle([x, 12, x + 2, 15], fill=pal[1])
        d.ellipse([10, 20, 21, 27], fill=pal[3])
        d.polygon([(22, 7), (26, 1), (26, 8)], fill=pal[3])
        eyes(d, pal, 18, 23, 10)
        d.line([24, 15, 27, 15], fill=pal[0])
        d.rectangle([9, 27, 12, 30], fill=pal[1])
        d.rectangle([18, 27, 21, 30], fill=pal[1])
    elif name == "bristlehog":  # Beast: spiky back, snout
        d.ellipse([4, 12, 27, 28], fill=pal[2])
        for x in range(5, 26, 4):
            d.polygon([(x, 15), (x + 2, 7), (x + 4, 15)], fill=pal[1])
        d.ellipse([18, 17, 29, 25], fill=pal[3])
        d.rectangle([26, 19, 28, 21], fill=pal[0])
        eyes(d, pal, 15, 20, 15)
        d.rectangle([8, 27, 11, 30], fill=pal[1])
        d.rectangle([19, 27, 22, 30], fill=pal[1])
    elif name == "gustling":  # Wing: bird with big wings
        d.ellipse([9, 9, 23, 25], fill=pal[2])
        d.polygon([(2, 10), (11, 15), (5, 22)], fill=pal[1])
        d.polygon([(30, 10), (21, 15), (27, 22)], fill=pal[1])
        d.ellipse([11, 17, 21, 25], fill=pal[3])
        d.polygon([(15, 15), (19, 15), (17, 19)], fill=(232, 176, 48))
        eyes(d, pal, 12, 18, 11)
        d.polygon([(14, 9), (16, 3), (18, 9)], fill=pal[1])
    elif name == "sproutkin":  # Sprout: bulb with leaves
        d.ellipse([7, 13, 25, 29], fill=pal[2])
        d.ellipse([3, 4, 15, 12], fill=pal[1])
        d.ellipse([17, 4, 29, 12], fill=pal[1])
        d.line([16, 6, 16, 14], fill=pal[1], width=2)
        d.ellipse([10, 22, 22, 29], fill=pal[3])
        eyes(d, pal, 11, 18, 17)
    elif name == "burrowbug":  # Crawler: segmented bug
        for i, x in enumerate((4, 11, 18)):
            d.ellipse([x, 14 - i, x + 10, 26 - i], fill=pal[2] if i < 2 else pal[1])
        d.ellipse([20, 8, 30, 20], fill=pal[2])
        d.line([24, 9, 22, 3], fill=pal[0])
        d.line([27, 9, 29, 3], fill=pal[0])
        for x in (7, 13, 19):
            d.line([x, 25, x - 1, 29], fill=pal[0])
        eyes(d, pal, 22, 26, 12)
    outline(img, pal[0])
    out = os.path.join(ROOT, "assets", "art", "monsters", name + ".png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("wrote", out)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    build_font(sys.argv[1])
    for n in PALETTES:
        sprite(n)
