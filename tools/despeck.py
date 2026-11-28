#!/usr/bin/env python3
"""Remove stray specks (islands smaller than N pixels) from finished monster sprites.

    python3 tools/despeck.py [min=8] <monster_id> [<monster_id> ...]
"""
import sys
from PIL import Image

N8 = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1))


def despeck(path, minimum):
    im = Image.open(path).convert("RGBA")
    px = im.load()
    W, H = im.size
    seen, removed = set(), 0
    for y in range(H):
        for x in range(W):
            if px[x, y][3] == 0 or (x, y) in seen:
                continue
            comp = [(x, y)]
            seen.add((x, y))
            i = 0
            while i < len(comp):
                cx, cy = comp[i]
                i += 1
                for dx, dy in N8:
                    n = (cx + dx, cy + dy)
                    if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and px[n][3] > 0:
                        seen.add(n)
                        comp.append(n)
            if len(comp) < minimum:
                for p in comp:
                    px[p] = (0, 0, 0, 0)
                removed += len(comp)
    im.save(path)
    return removed


if __name__ == "__main__":
    minimum, ids = 8, []
    for a in sys.argv[1:]:
        if a.startswith("min="):
            minimum = int(a[4:])
        else:
            ids.append(a)
    for i in ids:
        print(i, "specks removed:", despeck("assets/art/monsters/%s.png" % i, minimum))
