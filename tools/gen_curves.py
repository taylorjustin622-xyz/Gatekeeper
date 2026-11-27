"""Builds data/curves.json: named growth curves. Each curve = 100 per-level increments
(index L = stat gained on reaching level L; 0 and 1 are 0). Named by shape + Lv99 total,
the scheme from the old dev_tools growth_curves.json.  python3 tools/gen_curves.py"""
import json, math, random

def build(weights, total):
    w = [0, 0] + [max(0.0, weights(L)) for L in range(2, 100)]
    s = sum(w)
    out, prev, acc = [0] * 100, 0, 0.0
    for L in range(2, 100):
        acc += w[L]
        c = round(total * acc / s)
        out[L] = c - prev
        prev = c
    return out

shapes = {
    "Linear": lambda L: 1.0,
    "Early Bloom": lambda L: (110 - L) ** 1.2,
    "Late Bloom": lambda L: (L + 10) ** 1.3,
    "Mid Peak": lambda L: math.exp(-((L - 50) / 22.0) ** 2) + 0.15,
    "Early Peak": lambda L: math.exp(-L / 22.0) + 0.05,
    "Plateau": lambda L: 1.0 if L < 45 else 0.25,
    "Hi-Lo": lambda L: 1.4 if (L // 10) % 2 == 0 else 0.6,
}
totals = {"Linear": [100, 200, 300, 400, 500, 600, 700, 850, 999],
          "Early Bloom": [350, 500, 700], "Late Bloom": [500, 700, 900],
          "Mid Peak": [400, 600], "Early Peak": [325, 525, 725],
          "Plateau": [450, 650], "Hi-Lo": [550]}
curves = []
for shape, tl in totals.items():
    for t in tl:
        cid = f"{shape.lower().replace(' ', '_').replace('-', '')}_{t}"
        curves.append({"id": cid, "name": f"{shape} {t}", "data": build(shapes[shape], t)})
rng = random.Random(7)
jumpy = [rng.random() ** 2 for _ in range(100)]
curves.append({"id": "jumpy_250", "name": "Jumpy 250", "data": build(lambda L: jumpy[L], 250)})
curves.append({"id": "flat_50", "name": "Flat 50", "data": build(lambda L: 1.0, 50)})
json.dump({"curves": curves}, open("data/curves.json", "w"), indent=0)

# Map the test monsters' old per-level growth onto curves (roughly the same pace).
def pick(per_level, shape="linear"):
    t = per_level * 98
    best = min((c for c in curves if c["id"].startswith(shape)), key=lambda c: abs(sum(c["data"]) - t))
    return best["id"]
for sid in ["blobbit", "cinderling", "bristlehog", "gustling", "sproutkin", "burrowbug"]:
    p = f"data/species/{sid}.json"
    sp = json.load(open(p))
    g = sp.pop("growth", None)
    if g:
        sp["curves"] = {k: pick(v) for k, v in g.items()}
    json.dump(sp, open(p, "w"), indent=1)
print(len(curves), "curves")
