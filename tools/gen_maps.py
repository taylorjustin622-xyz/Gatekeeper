"""Starter maps: a small town (trees, path, pond, house, tall grass, ledge) and a house interior.
Run: python3 tools/gen_maps.py"""
import json, os

# overworld tile indices
GRASS, TALL, PATH, SAND, WATER, TTL, TTR, TBL, TBR, ROCK, BRICK, ROOF, DOOR, FENCE, LEDGE, SIGN, FLOWERS, BRIDGE = range(18)
# interior
WOOD, STONE, CARPET, WALL, COUNTER, STAIRS, CHEST, DARK = range(8)

def blank(w, h, fill):
    return {"w": w, "h": h, "ground": [fill] * (w * h), "deco": [-1] * (w * h), "logic": [0] * (w * h)}

def put(m, x, y, v, layer="ground"):
    m[layer][y * m["w"] + x] = v

def tree(m, x, y):
    put(m, x, y, TTL); put(m, x + 1, y, TTR); put(m, x, y + 1, TBL); put(m, x + 1, y + 1, TBR)

W, H = 20, 18
town = blank(W, H, GRASS)
# tree border (2x2 trees)
for x in range(0, W, 2):
    tree(town, x, 0)
    tree(town, x, H - 2)
for y in range(2, H - 2, 2):
    tree(town, 0, y)
    tree(town, W - 2, y)
# path from south gap to the house and east
for y in range(5, H - 2):
    put(town, 9, y, PATH)
    put(town, 10, y, PATH)
for x in range(2, W - 2):
    put(town, x, 11, PATH)
# opening in the south trees -> exit warp
for x in (9, 10):
    put(town, x, H - 2, PATH); put(town, x, H - 1, PATH)
# house: roof 2 rows, wall row with door
for x in range(7, 13):
    put(town, x, 2, ROOF); put(town, x, 3, ROOF); put(town, x, 4, BRICK)
put(town, 10, 4, DOOR)
# pond with a bridge
for y in range(6, 10):
    for x in range(13, 17):
        put(town, x, y, WATER)
# tall grass patch (encounters)
for y in range(13, 16):
    for x in range(3, 8):
        put(town, x, y, TALL)
# flowers, rocks, ledge, fence
for x, y in ((4, 6), (5, 7), (15, 14), (16, 13)):
    put(town, x, y, FLOWERS)
put(town, 3, 8, ROCK)
for x in range(12, 18):
    put(town, x, 13, LEDGE)
for x in (3, 4, 6, 7):
    put(town, x, 12, FENCE)
put(town, 8, 10, SIGN)

town.update({
    "name": "Rootvale", "tileset": "overworld",
    "entities": [
        {"type": "spawn", "x": 10, "y": 6},
        {"type": "warp", "x": 10, "y": 4, "to": "rootvale_house", "tx": 4, "ty": 7, "face": "up"},
        {"type": "warp", "x": 9, "y": 17, "to": "", "gate": "mossy_cave", "floor": 1},
        {"type": "warp", "x": 10, "y": 17, "to": "", "gate": "mossy_cave", "floor": 1},
        {"type": "sign", "x": 8, "y": 10, "text": "ROOTVALE\nThe gates sleep beneath the old tree."},
        {"type": "npc", "x": 14, "y": 4, "role": "talk", "facing": "down", "name": "Old Wren",
         "text": "Tall grass hides wild monsters. Walk through it and see!"},
        {"type": "chest", "x": 2, "y": 3, "item": "herb", "count": 2},
        {"type": "monster", "x": 16, "y": 15, "species": "bristlehog", "level": 6},
    ],
    "encounters": {"rate": 12, "min": 1, "max": 2, "lv": [2, 5],
                   "pool": {"blobbit": 20, "sproutkin": 20, "grubling": 20, "yipling": 20, "snarlpup": 15,
                            "pebblet": 15, "cubbin": 10, "burrowbug": 5}},
})

house = blank(10, 9, WOOD)
for x in range(10):
    put(house, x, 0, WALL); put(house, x, 1, WALL)
for y in range(9):
    put(house, 0, y, WALL); put(house, 9, y, WALL)
for x in range(2, 8):
    put(house, x, 3, COUNTER)
for y in range(4, 8):
    put(house, 4, y, CARPET); put(house, 5, y, CARPET)
put(house, 8, 2, CHEST)
put(house, 4, 8, CARPET); put(house, 5, 8, CARPET)
house.update({
    "name": "Rootvale House", "tileset": "interior",
    "entities": [
        {"type": "warp", "x": 4, "y": 8, "to": "rootvale", "tx": 10, "ty": 5, "face": "down"},
        {"type": "warp", "x": 5, "y": 8, "to": "rootvale", "tx": 10, "ty": 5, "face": "down"},
        {"type": "npc", "x": 4, "y": 2, "role": "healer", "facing": "down", "name": "Healer",
         "text": "Rest here. Your monsters are healed!"},
        {"type": "npc", "x": 7, "y": 6, "role": "breeder", "facing": "left", "name": "Mags",
         "text": "Bring two monsters and I'll help them make an egg."},
        {"type": "chest", "x": 8, "y": 2, "item": "jerky", "count": 1},
    ],
    "encounters": {"rate": 0, "min": 1, "max": 1, "lv": [1, 1], "pool": {}},
})

root = os.path.join(os.path.dirname(__file__), "..", "data", "maps")
os.makedirs(root, exist_ok=True)
for mid, m in (("rootvale", town), ("rootvale_house", house)):
    m["id"] = mid
    with open(os.path.join(root, mid + ".json"), "w") as f:
        json.dump(m, f, separators=(",", ":"))
    print(mid, m["w"], "x", m["h"])
