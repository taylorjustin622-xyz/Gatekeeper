#!/usr/bin/env python3
"""Win back a bright accent colour (glowing eyes, fire, a beak) that the 8-colour palette dropped.

    python3 tools/restore_accent.py <monster_id> <source_image> [hue_lo hue_hi [min_bright [max_bright [min_sat]]]]

Finds the vivid pixels in the source picture (optionally only within a hue range, 0-360),
maps the converted sprite back onto the source, and repaints matching sprite pixels in one
accent colour. If the sprite already uses 8 colours, the two most similar colours are merged
first so the result stays at 8.
"""
import colorsys
import sys
from PIL import Image

MAX = 8


def vivid(rgb, lo, hi, vmin=0.55, vmax=1.0, smin=0.55):
    h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in rgb))
    hd = h * 360
    in_hue = (lo <= hd <= hi) if lo <= hi else (hd >= lo or hd <= hi)
    return s > smin and vmin < v <= vmax and in_hue


def bbox_src(im):
    px = im.load()
    W, H = im.size
    xs, ys = [], []
    for y in range(0, H, 2):
        for x in range(0, W, 2):
            if min(px[x, y]) < 200:
                xs.append(x)
                ys.append(y)
    return min(xs), min(ys), max(xs), max(ys)


def main():
    mid, src_path = sys.argv[1], sys.argv[2]
    lo, hi = (float(sys.argv[3]), float(sys.argv[4])) if len(sys.argv) > 4 else (0, 360)
    vmin = float(sys.argv[5]) if len(sys.argv) > 5 else 0.55
    vmax = float(sys.argv[6]) if len(sys.argv) > 6 else 1.0
    smin = float(sys.argv[7]) if len(sys.argv) > 7 else 0.55
    path = f"assets/art/monsters/{mid}.png"
    out = Image.open(path).convert("RGBA")
    src = Image.open(src_path).convert("RGB")
    sb, ob = bbox_src(src), out.getbbox()
    sp, op = src.load(), out.load()

    hits, samples = [], []
    for y in range(ob[1], ob[3]):
        for x in range(ob[0], ob[2]):
            if op[x, y][3] == 0:
                continue
            sx = sb[0] + (x - ob[0] + 0.5) / (ob[2] - ob[0]) * (sb[2] - sb[0])
            sy = sb[1] + (y - ob[1] + 0.5) / (ob[3] - ob[1]) * (sb[3] - sb[1])
            c = sp[int(sx), int(sy)]
            if vivid(c, lo, hi, vmin, vmax, smin):
                hits.append((x, y))
                samples.append(c)
    if not hits:
        print(mid, "no vivid accent pixels found")
        return
    samples.sort(key=lambda c: sum(c))
    accent = samples[len(samples) // 2]

    cols = sorted({op[x, y][:3] for y in range(out.height) for x in range(out.width) if op[x, y][3]})
    if len(cols) >= MAX:
        # merge the closest pair to free a slot
        best = None
        for i in range(len(cols)):
            for j in range(i + 1, len(cols)):
                d = sum((a - b) ** 2 for a, b in zip(cols[i], cols[j]))
                if best is None or d < best[0]:
                    best = (d, cols[i], cols[j])
        _, keep, drop = best
        for y in range(out.height):
            for x in range(out.width):
                if op[x, y][3] and op[x, y][:3] == drop:
                    op[x, y] = keep + (255,)
    for x, y in hits:
        op[x, y] = tuple(accent) + (255,)
    out.save(path)
    n = len({op[x, y][:3] for y in range(out.height) for x in range(out.width) if op[x, y][3]})
    print(f"{mid}: accent {accent} on {len(hits)} px, {n} colours")


if __name__ == "__main__":
    main()
