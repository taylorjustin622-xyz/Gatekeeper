#!/usr/bin/env python3
"""Pre-clean an AI-generated monster picture before import_art.gd converts it.

    python3 tools/clean_art.py <src> <dst.png> [shadow=0.12] [cut=Y] [wipe=x0,y0,x1,y1 ...] [gap=x,y ...] [keep=x,y ...]

Writes a PNG with a TRANSPARENT background, so Pixel Forge uses this mask as-is and never
mistakes white fur, armour or highlights for background.

- Background: near-white / corner-coloured pixels reachable from the border become plain white;
  pale parts inside the outline (white fur, armour, highlights) are kept.
- shadow=F : in the bottom F of the monster's height, greyish mid-tone pixels (a ground
  shadow or dirt patch) are turned to background. 0 turns this off.
- cut=Y    : everything at or below source row Y is wiped (for stubborn ground lines).
- wipe=... : wipe a rectangle (watermarks, stray sparks).
- Gaps: pale patches boxed in by the monster count as background only when they are ringed by
  the dark outline (a gap between legs); pale patches fading into body shades stay.
  gap=x,y forces the patch under that source pixel out, keep=x,y forces it to stay.
- Specks: little islands of colour (< 0.02% of the image) floating away from the body are removed.
"""
import colorsys
import sys
from PIL import Image

WHITE = (255, 255, 255)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    shadow, cut, wipes, force_gap, force_keep = 0.12, None, [], [], []
    for a in sys.argv[3:]:
        k, v = a.split("=", 1)
        if k == "shadow":
            shadow = float(v)
        elif k == "cut":
            cut = int(v)
        elif k in ("gap", "keep"):
            (force_gap if k == "gap" else force_keep).append(tuple(int(n) for n in v.split(",")))
        elif k == "wipe":
            wipes.append(tuple(int(n) for n in v.split(",")))
    im = Image.open(src).convert("RGB")
    W, H = im.size
    px = im.load()
    corners = [px[0, 0], px[W - 1, 0], px[0, H - 1], px[W - 1, H - 1]]
    bg = tuple(sorted(c[i] for c in corners)[2] for i in range(3))

    def is_bg(c):
        return sum(abs(c[i] - bg[i]) for i in range(3)) < 60 or min(c) > 235

    # background = near-white reachable from the border (never pale parts inside the monster)
    seen = bytearray(W * H)
    stack = [(x, y) for x in range(W) for y in (0, H - 1)] + [(x, y) for y in range(H) for x in (0, W - 1)]
    while stack:
        x, y = stack.pop()
        if seen[y * W + x] or not is_bg(px[x, y]):
            continue
        seen[y * W + x] = 1
        px[x, y] = WHITE
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < W and 0 <= ny < H and not seen[ny * W + nx]:
                stack.append((nx, ny))
    if cut is not None:
        for y in range(cut, H):
            for x in range(W):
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
    # enclosed pale patches: gap or body?
    outside = bytearray(W * H)
    stack = [(x, y) for x in range(W) for y in (0, H - 1)] + [(x, y) for y in range(H) for x in (0, W - 1)]
    while stack:
        x, y = stack.pop()
        if outside[y * W + x] or px[x, y] != WHITE:
            continue
        outside[y * W + x] = 1
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < W and 0 <= ny < H:
                stack.append((nx, ny))
    pale = lambda c: min(c) >= 235
    seen = bytearray(W * H)
    min_gap = W * H // 2000
    for y in range(H):
        for x in range(W):
            i = y * W + x
            if outside[i] or seen[i] or not pale(px[x, y]):
                continue
            comp, ring = [(x, y)], set()
            seen[i] = 1
            k = 0
            while k < len(comp):
                cx, cy = comp[k]
                k += 1
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    if not (0 <= nx < W and 0 <= ny < H):
                        continue
                    j = ny * W + nx
                    if seen[j]:
                        continue
                    if not outside[j] and pale(px[nx, ny]):
                        seen[j] = 1
                        comp.append((nx, ny))
                    else:
                        ring.add((nx, ny))
            cs = set(comp)
            forced_gap = any(p in cs for p in force_gap)
            forced_keep = any(p in cs for p in force_keep)
            is_gap = False
            if forced_gap:
                is_gap = True
            elif not forced_keep and len(comp) >= min_gap and ring:
                dark = 0
                for rx, ry in ring:
                    d = min(sum(px[min(W - 1, max(0, rx + dx)), min(H - 1, max(0, ry + dy))]) / 3
                            for dx in (-3, 0, 3) for dy in (-3, 0, 3))
                    dark += d < 70
                is_gap = dark >= 0.75 * len(ring)
            if is_gap:
                for p in comp:
                    outside[p[1] * W + p[0]] = 1
    out = Image.new("RGBA", (W, H))
    op = out.load()
    for y in range(H):
        for x in range(W):
            op[x, y] = (0, 0, 0, 0) if outside[y * W + x] else px[x, y] + (255,)
    out.save(dst)


if __name__ == "__main__":
    main()
