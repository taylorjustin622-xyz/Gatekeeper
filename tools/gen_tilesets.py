"""Generates original starter tilesets (32x32 tiles, drawn at 16 and doubled as placeholders) (data/tilesets/*.json), in the spirit of the old
PythonProject2 tiles.py (placeholder art made in code). Run: python3 tools/gen_tilesets.py"""
import json, random, math, os

S = 16
random.seed(7)

def grid(v=0):
    return [[v] * S for _ in range(S)]

TILE = 32   # game tile size; these placeholders are drawn at 16 and doubled

def px(g):
    k = TILE // S
    return "".join(str(g[y // k][x // k]) for y in range(TILE) for x in range(TILE))

def speckle(g, val, n, seed):
    r = random.Random(seed)
    for _ in range(n):
        g[r.randrange(S)][r.randrange(S)] = val
    return g

def rect(g, x0, y0, x1, y1, v):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            if 0 <= x < S and 0 <= y < S:
                g[y][x] = v
    return g

def circle(g, cx, cy, r, v, ring=None):
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
            if d <= r:
                g[y][x] = v
                if ring is not None and d > r - 1.2:
                    g[y][x] = ring
    return g

# --- overworld ---------------------------------------------------------------------------
OVER_PALS = [
    ["#e8f8c8", "#98d070", "#48a048", "#183818"],  # 0 grass
    ["#f8f0c8", "#e0c890", "#b08850", "#403020"],  # 1 path / sand
    ["#e0f8f8", "#78c8f0", "#3878c0", "#102040"],  # 2 water
    ["#f0f0e8", "#b0b0a8", "#707068", "#202028"],  # 3 stone
    ["#f8e0c0", "#e09060", "#a04830", "#301810"],  # 4 wood / roof
    ["#f8f8f8", "#f8a0b0", "#48a048", "#183818"],  # 5 flowers
]

def t(name, pal, g, **flags):
    return {"name": name, "pal": pal, "px": px(g), "flags": {k: True for k, v in flags.items() if v}}

def grass():
    return speckle(speckle(grid(1), 2, 14, 1), 0, 6, 2)

def tall_grass():
    g = grid(1)
    for bx in (1, 6, 11):
        for by in (2, 9):
            for i in range(4):
                g[by + 3 - i][bx + (i % 2)] = 3 if i == 0 else 2
                g[by + 3 - i][bx + 2] = 2
    return g

def path():
    return speckle(speckle(grid(1), 2, 10, 3), 0, 8, 4)

def water(frame=0):
    g = grid(2)
    for y in range(0, S, 4):
        for x in range(S):
            if (x + y // 2 + frame) % 8 < 3:
                g[y + 1][x] = 1
    return speckle(g, 0, 3, 5 + frame)

def tree(part):
    # draw a 32x32 tree, then cut out the requested quarter
    big = [[1] * 32 for _ in range(32)]
    for y in range(32):
        for x in range(32):
            X, Y = x + 0.5, y + 0.5
            if 12 <= x <= 19 and y >= 22:
                big[y][x] = 3 if x in (12, 19) or y == 31 else (2 if x < 16 else 1)
            d = math.hypot(X - 16, (Y - 12) * 1.1)
            if d < 13.5 and y < 26:
                if d > 12.3:
                    big[y][x] = 3
                else:
                    shade = (x * 3 + y * 5) % 7 < 3
                    big[y][x] = 2 if (shade or X - 16 + Y - 12 > 6) else 1
                    if (X - 11) ** 2 + (Y - 7) ** 2 < 6:
                        big[y][x] = 0
    ox = 0 if part in ("tl", "bl") else 16
    oy = 0 if part in ("tl", "tr") else 16
    return [[big[oy + y][ox + x] for x in range(S)] for y in range(S)]

def rock():
    g = speckle(grid(1), 2, 6, 9)
    return circle(g, 8, 9, 6.5, 1, ring=3)

def brick():
    g = grid(1)
    for y in range(S):
        for x in range(S):
            if y % 4 == 3 or (x + (4 if (y // 4) % 2 else 0)) % 8 == 7:
                g[y][x] = 2
    return g

def roof():
    g = grid(2)
    for y in range(S):
        for x in range(S):
            if y % 4 == 0:
                g[y][x] = 3
            elif (x + (y // 4) * 3) % 6 == 0:
                g[y][x] = 1
    return g

def door():
    g = brick()
    rect(g, 3, 2, 12, 15, 3)
    rect(g, 4, 3, 11, 15, 2)
    g[9][10] = 0
    return g

def fence():
    g = grass()
    for x in range(S):
        g[5][x] = 3; g[6][x] = 0; g[10][x] = 3; g[11][x] = 0
    for x in (2, 3, 12, 13):
        for y in range(3, 15):
            g[y][x] = 3 if x in (2, 12) else 0
    return g

def ledge():
    g = grass()
    for x in range(S):
        g[11][x] = 3
        g[12][x] = 2
        g[13][x] = 2
    return g

def sign():
    g = grass()
    rect(g, 2, 3, 13, 9, 3)
    rect(g, 3, 4, 12, 8, 0)
    for x in (4, 6, 7, 9, 10):
        g[6][x] = 2
    rect(g, 7, 10, 8, 14, 3)
    return g

def flowers():
    g = speckle(grid(2), 3, 8, 11)
    for fx, fy in ((3, 3), (11, 5), (6, 11), (13, 13)):
        g[fy][fx] = 0
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            g[fy + dy][(fx + dx) % S] = 1
    return g

def bridge():
    g = grid(1)
    for y in range(S):
        if y % 4 == 3:
            for x in range(S):
                g[y][x] = 2
        g[y][0] = g[y][15] = 3
    return g

def sand():
    return speckle(speckle(grid(0), 1, 20, 13), 2, 4, 14)

over = {"id": "overworld", "name": "Overworld", "palettes": OVER_PALS, "tiles": [
    t("grass", 0, grass()),
    t("tall grass", 0, tall_grass(), encounter=True),
    t("path", 1, path()),
    t("sand", 1, sand(), slow=True),
    t("water", 2, water(), water=True),
    t("tree top L", 0, tree("tl"), solid=True, above=True),
    t("tree top R", 0, tree("tr"), solid=True, above=True),
    t("tree base L", 0, tree("bl"), solid=True),
    t("tree base R", 0, tree("br"), solid=True),
    t("rock", 3, rock(), solid=True),
    t("brick wall", 3, brick(), solid=True),
    t("roof", 4, roof(), solid=True),
    t("door", 4, door()),
    t("fence", 0, fence(), solid=True),
    t("ledge", 0, ledge(), ledge=True),
    t("sign", 4, sign(), solid=True),
    t("flowers", 5, flowers()),
    t("bridge", 4, bridge()),
]}

# --- interior ----------------------------------------------------------------------------
IN_PALS = [
    ["#f8e8d0", "#d8b088", "#a07048", "#382010"],  # 0 wood
    ["#f8f0f0", "#e07878", "#a83838", "#401018"],  # 1 carpet red
    ["#f0f0f8", "#b8b8d0", "#787890", "#202030"],  # 2 stone / wall
    ["#f8f8d8", "#e8c840", "#a07818", "#302008"],  # 3 gold
]

def floor_wood():
    g = grid(1)
    for y in range(S):
        for x in range(S):
            if y % 4 == 3:
                g[y][x] = 2
            elif (x + (y // 4) * 5) % 16 == 0:
                g[y][x] = 2
    return speckle(g, 0, 4, 21)

def carpet():
    g = grid(1)
    for x in range(S):
        g[0][x] = g[15][x] = 3
        g[1][x] = g[14][x] = 0
    for y in range(S):
        if (y // 2) % 2 == 0:
            g[y][7] = g[y][8] = 2
    return g

def wall():
    g = grid(1)
    for y in range(S):
        for x in range(S):
            if x % 8 == 0:
                g[y][x] = 2
    for x in range(S):
        g[13][x] = 3; g[14][x] = 2; g[15][x] = 2
    return g

def counter():
    g = grid(1)
    rect(g, 0, 0, 15, 3, 0)
    for x in range(S):
        g[4][x] = 3
    rect(g, 0, 5, 15, 15, 2)
    for x in range(0, S, 4):
        rect(g, x, 6, x, 15, 3)
    return g

def stairs():
    g = grid(0)
    for i in range(4):
        rect(g, 0, i * 4, 15, i * 4 + 1, 1)
        rect(g, 0, i * 4 + 3, 15, i * 4 + 3, 3)
    return g

def chest():
    g = grid(1)
    rect(g, 2, 4, 13, 14, 3)
    rect(g, 3, 5, 12, 8, 1)
    rect(g, 3, 10, 12, 13, 2)
    rect(g, 7, 8, 8, 11, 0)
    return g

def tile_floor():
    g = grid(0)
    for y in range(S):
        for x in range(S):
            if x % 8 == 7 or y % 8 == 7:
                g[y][x] = 1
    return g

inside = {"id": "interior", "name": "Interior", "palettes": IN_PALS, "tiles": [
    t("wood floor", 0, floor_wood()),
    t("stone floor", 2, tile_floor()),
    t("carpet", 1, carpet()),
    t("wall", 2, wall(), solid=True),
    t("counter", 0, counter(), solid=True, counter=True),
    t("stairs", 0, stairs()),
    t("chest", 3, chest(), solid=True),
    t("dark", 2, grid(3), solid=True),
]}

# --- cave (gates) -------------------------------------------------------------------------
CAVE_PALS = [
    ["#d8d0c0", "#a09080", "#605448", "#201810"],  # 0 rock
    ["#e8f0ff", "#90b0f0", "#5060c0", "#181840"],  # 1 crystal / gate
    ["#f0e0b0", "#c0a060", "#806030", "#281808"],  # 2 sand floor
]

def cave_floor():
    return speckle(speckle(grid(1), 2, 12, 31), 0, 5, 32)

def cave_wall():
    g = grid(2)
    for y in range(S):
        for x in range(S):
            if (x * 7 + y * 3) % 11 == 0:
                g[y][x] = 1
            if (x + y * 5) % 13 == 0:
                g[y][x] = 3
    for x in range(S):
        g[S - 1][x] = 3
    return g

def stairs_down():
    g = cave_floor()
    rect(g, 2, 2, 13, 13, 3)
    for i in range(4):
        rect(g, 3 + i, 3 + i * 3, 12 - i, 4 + i * 3, 2 - (i % 2))
    return g

def portal():
    g = grid(3)
    circle(g, 8, 8, 7, 2, ring=0)
    circle(g, 8, 8, 4.5, 1)
    circle(g, 8, 8, 2, 0)
    return g

def pillar():
    g = cave_floor()
    circle(g, 8, 8, 6.5, 2, ring=3)
    circle(g, 7, 6, 2, 1)
    return g

def sand_floor():
    return speckle(speckle(grid(1), 0, 10, 41), 2, 8, 42)

cave = {"id": "cave", "name": "Cave", "palettes": CAVE_PALS, "tiles": [
    t("cave floor", 0, cave_floor()),
    t("cave wall", 0, cave_wall(), solid=True),
    t("stairs down", 0, stairs_down()),
    t("gate portal", 1, portal()),
    t("void", 0, grid(3), solid=True),
    t("pillar", 0, pillar(), solid=True),
    t("sand floor", 2, sand_floor()),
    t("crystal", 1, pillar(), solid=True),
]}

root = os.path.join(os.path.dirname(__file__), "..", "data", "tilesets")
os.makedirs(root, exist_ok=True)
for ts in (over, inside, cave):
    with open(os.path.join(root, ts["id"] + ".json"), "w") as f:
        json.dump(ts, f, indent=1)
    print(ts["id"], len(ts["tiles"]), "tiles")
