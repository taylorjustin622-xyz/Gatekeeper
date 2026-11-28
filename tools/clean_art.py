#!/usr/bin/env python3
"""Pre-clean an AI-generated monster picture before import_art.gd converts it.

    python3 tools/clean_art.py <src> <dst> [shadow=0.12] [cut=Y] [wipe=x0,y0,x1,y1 ...]

- Background: anything close to the corner colour (and near-white) becomes plain white.
- shadow=F : in the bottom F of the monster's height, greyish mid-tone pixels (a ground
  shadow or dirt patch) are turned to background. 0 turns this off.
- cut=Y    : everything at or below source row Y is wiped (for stubborn ground lines).
- wipe=... : wipe a rectangle (watermarks, stray sparks).
- Specks: little islands of colour (< 0.02% of the image) floating away from the body are removed.
"""
import colorsys
import sys
from PIL import Image

WHITE = (255, 255, 255)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    shadow, cut, wipes = 0.12, None, []
    for a in sys.argv[3:]:
        k, v = a.split("=", 1)
        if k == "shadow":
            shadow = float(v)
        elif k == "cut":
            cut = int(v)
        elif k == "wipe":
            wipes.append(tuple(int(n) for n in v.split(",")))
    im = Image.open(src).convert("RGB")
    W, H = im.size
    px = im.load()
    corners = [px[0, 0], px[W - 1, 0], px[0, H - 1], px[W - 1, H - 1]]
    bg = tuple(sorted(c[i] for c in corners)[2] for i in range(3))

    def is_bg(c):
        return sum(abs(c[i] - bg[i]) for i in range(3)) < 60 or min(c) > 235

    for y in range(H):
        for x in range(W):
            if is_bg(px[x, y]) or (cut is not None and y >= cut):
                px[x, y] = WHITE
    for x0, y0, x1, y1 in wipes:
        for y in range(max(0, y0), min(H, y1)):
            for x in range(max(0, x0), min(W, x1)):
                px[x, y] = WHITE

    def bbox():
        ys = [y for y in range(H) if any(px[x, y] != WHITE for x in range(0, W, 2))]
        return (ys[0], ys[-1]) if ys else (0, H - 1)

    if shadow > 0:
        top, bot = bbox()
        y0 = int(bot - (bot - top) * shadow)
        for y in range(y0, H):
            for x in range(W):
                c = px[x, y]
                if c == WHITE:
                    continue
                h, s, v = colorsys.rgb_to_hsv(*(n / 255 for n in c))
                if s < 0.22 and 0.22 < v < 0.8:
                    px[x, y] = WHITE

    # specks: flood-fill islands of non-white and drop the tiny ones
    seen = bytearray(W * H)
    limit = max(12, W * H // 5000)
    for y in range(H):
        for x in range(W):
            if seen[y * W + x] or px[x, y] == WHITE:
                continue
            comp = [(x, y)]
            seen[y * W + x] = 1
            i = 0
            while i < len(comp):
                cx, cy = comp[i]
                i += 1
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    if 0 <= nx < W and 0 <= ny < H and not seen[ny * W + nx] and px[nx, ny] != WHITE:
                        seen[ny * W + nx] = 1
                        comp.append((nx, ny))
            if len(comp) < limit:
                for p in comp:
                    px[p] = WHITE
    im.save(dst)


if __name__ == "__main__":
    main()
