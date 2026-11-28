#!/usr/bin/env python3
"""Gives every monster a level-up learnset ("learns": [[level, move id], ...]) drawn from the
general moves, matched to its stats, elements, size, family and role.

    python3 tools/gen_learnsets.py            # preview
    python3 tools/gen_learnsets.py --write    # save into data/species/*.json
    python3 tools/gen_learnsets.py --write --keep   # only fill monsters that have no learnset yet

Only the first move of each growth line is handed out: the stronger forms come with level.
Hand edits survive if you run with --keep."""
import json
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WRITE = "--write" in sys.argv
KEEP = "--keep" in sys.argv

SKILLS = {s["id"]: s for s in json.load(open(os.path.join(ROOT, "data", "skills.json")))["skills"]}
SPECIES = {}
for f in os.listdir(os.path.join(ROOT, "data", "species")):
    if f.endswith(".json"):
        d = json.load(open(os.path.join(ROOT, "data", "species", f)))
        SPECIES[d["id"]] = (f, d)

GROWN = {s["upgrade"]["to"] for s in SKILLS.values() if s.get("upgrade")}
POOL = [k for k in SKILLS.values() if not k.get("signature") and k["id"] not in GROWN and k.get("type") != "passive"]

# Elements each family leans toward (on top of what its own moves use).
FAM_EL = {"fiend": ["fire"], "celestial": ["light"], "roc": ["wind", "bolt"], "golem": ["earth"], "troll": ["earth"],
          "wyld": ["earth"], "deep": ["ice", "bolt"], "warg": ["ice"], "saurian": ["earth"], "myconid": ["earth"],
          "wyrm": [], "arcane": ["blast"], "void": ["blast"], "accursed": ["ice"], "chimera": [], "fae": ["light"],
          "orc": [], "gnoll": [], "naga": ["ice"], "ooze": []}
# Moves (by effect id) a family is drawn to, and ones it should rarely get.
FAM_LIKE = {
    "fiend": {"burn", "curse", "heal_block", "provoke", "weather", "escalate", "execute"},
    "celestial": {"heal", "heal_pct", "regen", "revive", "cure_all", "reraise", "barrier", "pure", "escalate", "blind"},
    "void": {"psychic", "unblockable", "seal_magic", "confuse", "mp_steal", "overload", "delayed", "wild", "expose"},
    "arcane": {"overload", "channel", "focus", "unblockable", "wild", "seal_magic", "mp_restore", "echo", "imbue"},
    "accursed": {"curse", "drain_hp", "heal_block", "transfuse", "doom", "execute", "seed", "slow"},
    "myconid": {"seed", "regen", "poison", "sleep", "drowsy", "heal_pct", "blind"},
    "fae": {"drowsy", "confuse", "pilfer", "blind", "haste", "sleep", "wild", "regen"},
    "gnoll": {"execute", "vs_ailing", "poison", "pilfer", "revenge", "desperation", "keen_edge"},
    "orc": {"buff_atk", "revenge", "recoil", "provoke", "accuracy", "debuff_def", "weight"},
    "troll": {"weight", "regen", "accuracy", "provoke", "use_def", "stun"},
    "wyld": {"weight", "priority", "buff_atk", "stun", "spikes", "revenge"},
    "warg": {"priority", "use_agl", "keen_edge", "execute", "debuff_agl", "haste"},
    "golem": {"use_def", "barrier", "weight", "spikes", "provoke", "buff_def", "imbue"},
    "roc": {"priority", "haste", "use_agl", "weather", "imbue", "debuff_agl"},
    "wyrm": {"vitality", "weather", "imbue", "breath", "focus"},
    "deep": {"drain_hp", "imbue", "slow", "paralyze", "seed", "weather"},
    "saurian": {"poison", "vs_ailing", "weight", "keen_edge", "debuff_def"},
    "naga": {"poison", "sleep", "drowsy", "confuse", "slow", "heal_pct"},
    "ooze": {"poison", "debuff_def", "expose", "regen", "transfuse", "heal_block"},
    "chimera": {"imbue", "wild", "breath", "keen_edge", "multi"},
}
FAM_COUNT_BY_RANK = {1: 3, 2: 4, 3: 4, 4: 5, 5: 5, 6: 5}
FIRST_LV = {1: 3, 2: 4, 3: 5, 4: 6, 5: 8, 6: 10}
LAST_FRAC = 0.6

HEAL = {"heal", "heal_pct", "heal_full", "regen", "revive", "transfuse", "reraise", "cure", "cure_all"}
BUFF = {"buff_atk", "buff_def", "buff_agl", "buff_all", "barrier", "haste", "focus", "spikes", "evasion", "charge",
        "reflect_magic", "reflect_breath", "reflect_phys", "resist_magic", "resist_breath", "mp_restore", "echo",
        "taunt", "guardian", "cover", "counter", "regen_guard", "mana_shield", "synergy"}


def kind(k):
    ids = {e["id"] for e in k.get("effects", [])}
    t = k.get("type")
    dmg = t == "physical" or (k.get("power") and k["power"][0] > 0 and "enem" in k.get("target", "")) \
        or k.get("target") == "random_enemies" and t != "support"
    if dmg:
        return "phys" if t == "physical" else "spell"
    if ids & HEAL:
        return "heal"
    if ids & BUFF or k.get("target") in ("self", "one_ally", "all_allies"):
        return "buff"
    if k.get("target") in ("one_enemy", "all_enemies"):
        return "disrupt"
    return "field"


def tags(k):
    t = {e["id"] for e in k.get("effects", [])}
    if int(k.get("priority", 0)) > 0:
        t.add("priority")
    if k.get("type") == "breath":
        t.add("breath")
    if int(k.get("hits", 1)) > 1:
        t.add("multi")
    return t


def profile(sp):
    b = sp["base"]
    els = set()
    heals = False
    for m in sp.get("skills", []):
        k = SKILLS.get(m, {})
        if k.get("element", "none") != "none":
            els.add(k["element"])
        if {e["id"] for e in k.get("effects", [])} & HEAL:
            heals = True
    els |= set(FAM_EL.get(sp["family"], []))
    atk, it = b["atk"], b["int"]
    stats = sorted(["hp", "atk", "def", "agl", "int"], key=lambda s: -b[s])
    return {"els": els, "heals": heals, "phys": atk / max(1, atk + it), "top": stats[:2],
            "size": sp.get("size", "medium"), "fam": sp["family"], "tier": int(sp.get("tier", 1))}


def score(k, p, rnd):
    kd = kind(k)
    tg = tags(k)
    el = k.get("element", "none")
    s = rnd.random() * 1.6
    if kd == "phys":
        s += (p["phys"] - 0.5) * 8 + 1
    elif kd == "spell":
        s += (0.5 - p["phys"]) * 8 + 1
    elif kd == "heal":
        s += 2.5 if p["heals"] else (0.5 if "int" in p["top"] else -2)
    elif kd == "buff":
        s += 0.5 if ("def" in p["top"] or "hp" in p["top"]) else 0
    elif kd == "disrupt":
        s += 0.8 if "int" in p["top"] else -0.3
    if el != "none":
        s += 2.5 if el in p["els"] else -3
    like = FAM_LIKE.get(p["fam"], set())
    s += 1.6 * len(tg & like)
    if "weight" in tg:
        s += {"large": 2, "medium": 0, "small": -4}[p["size"]]
    if "use_def" in tg:
        s += 2 if "def" in p["top"] else -3
    if "use_agl" in tg or "priority" in tg:
        s += 1.5 if "agl" in p["top"] else -1
    if "psychic" in tg:
        s += 1.5 if "int" in p["top"] else -3
    if "vitality" in tg or "breath" in tg:
        s += 1 if p["fam"] in ("wyrm", "chimera") else -1
    if "provoke" in tg or "taunt" in tg:
        s += 1.5 if "def" in p["top"] or "hp" in p["top"] else -2
    mp = int(k.get("mp", 0))
    if p["tier"] <= 2 and mp > 6:
        s -= 2
    return s


USES = {}
CAP = 10   # no general move goes to more than this many monsters


def pick(sp):
    p = profile(sp)
    rnd = random.Random(sp["id"])
    want = min(FAM_COUNT_BY_RANK[p["tier"]], 8 - len(sp.get("skills", [])))
    if want <= 0:
        return []
    known = set(sp.get("skills", []))
    cand = [k for k in POOL if k["id"] not in known and USES.get(k["id"], 0) < CAP]
    ranked = sorted(cand, key=lambda k: -(score(k, p, rnd) - 0.35 * USES.get(k["id"], 0)))
    out, kinds, els = [], {}, {}
    for k in ranked:
        kd = kind(k)
        el = k.get("element", "none")
        if kinds.get(kd, 0) >= (3 if kd in ("phys", "spell") else 2):
            continue
        if el != "none" and els.get(el, 0) >= 2:
            continue
        out.append(k)
        USES[k["id"]] = USES.get(k["id"], 0) + 1
        kinds[kd] = kinds.get(kd, 0) + 1
        els[el] = els.get(el, 0) + 1
        if len(out) >= want:
            break
    # cheaper moves first, strongest last
    out.sort(key=lambda k: (int(k.get("mp", 0)), k["name"]))
    lo = FIRST_LV[p["tier"]]
    hi = max(lo + len(out), int(int(sp.get("max_level", 40)) * LAST_FRAC))
    res = []
    for i, k in enumerate(out):
        lv = lo if len(out) == 1 else lo + (hi - lo) * i // (len(out) - 1)
        res.append([int(lv), k["id"]])
    return res


def main():
    counts = {}
    order = sorted(SPECIES.items(), key=lambda x: x[0])
    random.Random(7).shuffle(order)
    picked = {}
    for sid, (f, sp) in order:
        if KEEP and sp.get("learns"):
            continue
        picked[sid] = pick(sp)
    for sid, (f, sp) in sorted(SPECIES.items(), key=lambda x: (x[1][1]["family"], x[1][1]["tier"])):
        if sid not in picked:
            continue
        ls = picked[sid]
        for _, m in ls:
            counts[m] = counts.get(m, 0) + 1
        if not WRITE or "-q" not in sys.argv:
            print("%-8s %d %-14s %s" % (sp["family"][:8], sp["tier"], sp["name"],
                                        ", ".join("%d %s" % (lv, SKILLS[m]["name"]) for lv, m in ls)))
        if WRITE:
            sp["learns"] = ls
            json.dump(sp, open(os.path.join(ROOT, "data", "species", f), "w"), indent=1)
    unused = [k["name"] for k in POOL if k["id"] not in counts]
    print("\nmoves handed out: %d of %d; unused: %s" % (len(counts), len(POOL), ", ".join(sorted(unused))))
    top = sorted(counts.items(), key=lambda x: -x[1])[:10]
    print("most common:", ", ".join("%s x%d" % (SKILLS[m]["name"], n) for m, n in top))


if __name__ == "__main__":
    main()
