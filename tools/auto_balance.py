#!/usr/bin/env python3
"""Nudges monsters back into the target win-rate band using the balance tourney.
    python3 tools/auto_balance.py [rounds=3] [levels=10,25,45] [lo=36] [hi=63]
Each round runs tests/balance_tourney.gd at every level, then:
  - duel win% above hi at a level        -> weaker  (that monster's main attack stat, and HP)
  - duel below lo AND team below 45      -> stronger (support monsters are judged by their team win%)
At Lv 10 the base stats move (x0.92 / x1.08); at higher levels the growth curve moves one step
along the linear ladder (linear_100 ... linear_999). Non-linear curves are left alone."""
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT", "/home/claude/tools/godot")
ARGS = dict(a.split("=", 1) for a in sys.argv[1:] if "=" in a)
ROUNDS = int(ARGS.get("rounds", 3))
LEVELS = [int(x) for x in ARGS.get("levels", "10,25,45").split(",")]
LO, HI = float(ARGS.get("lo", 36)), float(ARGS.get("hi", 63))
LADDER = [100, 200, 250, 300, 350, 400, 450, 500, 550, 600, 650, 700, 750, 800, 850, 900, 950, 999]


def tourney(lv):
    env = dict(os.environ, LV=str(lv))
    subprocess.run([GODOT, "--headless", "--path", ROOT, "-s", "tests/balance_tourney.gd"], env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1500)
    out = {}
    for line in open("/tmp/tourney.tsv").read().split("\n")[1:]:
        if line.strip():
            t = line.split("\t")
            out[t[1]] = (float(t[2]), float(t[3]))
    return out


def load(sid):
    p = os.path.join(ROOT, "data", "species", sid + ".json")
    return p, json.load(open(p))


def step_curve(cid, d):
    if not cid.startswith("linear_"):
        return cid
    n = int(cid.split("_")[1])
    i = min(range(len(LADDER)), key=lambda j: abs(LADDER[j] - n))
    i = max(0, min(len(LADDER) - 1, i + d))
    return "linear_%d" % LADDER[i]


def nudge(sid, d, early):
    p, sp = load(sid)
    b = sp["base"]
    main = "atk" if b["atk"] >= b["int"] else "int"
    for st in (main, "hp"):
        if early:
            b[st] = max(1, round(b[st] * (1.08 if d > 0 else 0.92)))
        else:
            cv = sp.setdefault("curves", {})
            if st in cv:
                cv[st] = step_curve(cv[st], d)
    json.dump(sp, open(p, "w"), indent=1)


def main():
    for r in range(ROUNDS):
        res = {lv: tourney(lv) for lv in LEVELS}
        out = 0
        moves = []
        for sid in res[LEVELS[0]]:
            for lv in LEVELS:
                duel, team = res[lv].get(sid, (50, 50))
                if duel > HI:
                    moves.append((sid, -1, lv == LEVELS[0], lv, duel))
                    break
                if duel < LO and team < 45:
                    moves.append((sid, +1, lv == LEVELS[0], lv, duel))
                    break
            out += sum(1 for lv in LEVELS if not LO <= res[lv].get(sid, (50, 50))[0] <= HI)
        print("round %d: %d out-of-band results, nudging %d monsters" % (r + 1, out, len(moves)), flush=True)
        for sid, d, early, lv, duel in moves:
            nudge(sid, d, early)
        if not moves:
            break
    res = {lv: tourney(lv) for lv in LEVELS}
    out = sum(1 for lv in LEVELS for sid in res[lv] if not LO <= res[lv][sid][0] <= HI)
    print("final: %d out-of-band results" % out)
    for lv in LEVELS:
        bad = sorted((sid for sid in res[lv] if not LO <= res[lv][sid][0] <= HI), key=lambda s: res[lv][s][0])
        print(" Lv%d:" % lv, ", ".join("%s %d/%d" % (s, res[lv][s][0], res[lv][s][1]) for s in bad))


if __name__ == "__main__":
    main()
