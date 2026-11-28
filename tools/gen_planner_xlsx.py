#!/usr/bin/env python3
"""Growth-pick planner: every monster's bio, stats, traits and moves, plus a sheet to plan
its level-10 / 20 / 30... picks.  python3 tools/gen_planner_xlsx.py out.xlsx"""
import json
import os
import sys

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/planner.xlsx"
FAMILIES = ["orc", "accursed", "gnoll", "wyrm", "naga", "golem", "arcane", "troll", "warg", "wyld", "roc",
            "myconid", "chimera", "deep", "fae", "ooze", "fiend", "celestial", "saurian", "void"]
NAMES = {"orc": "Horde", "troll": "Giant", "wyld": "Beast", "golem": "Construct",
         "myconid": "Verdant", "roc": "Sky", "deep": "Abyss"}
RANKS = ["", "Rookie", "Common", "Common", "Rare", "Elite", "Legendary"]
TARGETS = {"one_enemy": "1 foe", "all_enemies": "all foes", "random_enemies": "random foes", "self": "self",
           "one_ally": "1 ally", "all_allies": "party", "one_any": "anyone", "field": "field"}
HEAD = PatternFill("solid", fgColor="F3F3F3")
NA = PatternFill("solid", fgColor="E6E6E6")


def fam(f):
    return NAMES.get(f, f.capitalize())


def eff_text(e):
    t = e["id"].replace("_", " ")
    if "chance" in e:
        return "%s %d%%" % (t, e["chance"])
    if "value" in e:
        return "%s %s" % (t, e["value"])
    return t


def power_text(sk):
    if sk.get("type") == "physical" or "mult" in sk:
        m = sk.get("mult", [1, 1])
        hits = sk.get("hits", 1)
        x = "x%.2g" % (m[0] / m[1])
        return x + (" ×%d hits" % hits if hits > 1 else "")
    if "power" in sk:
        p = sk["power"]
        return "%d-%d" % (p[0], p[0] + p[1])
    return ""


def main():
    sp = {}
    for f in os.listdir(os.path.join(ROOT, "data", "species")):
        if f.endswith(".json"):
            d = json.load(open(os.path.join(ROOT, "data", "species", f)))
            sp[d["id"]] = d
    idx = json.load(open(os.path.join(ROOT, "data", "index.json")))["species"]
    idx += [k for k in sp if k not in idx]
    order = sorted(sp, key=lambda i: (FAMILIES.index(sp[i]["family"]), int(sp[i].get("tier", 9)), idx.index(i)))
    skills = {s["id"]: s for s in json.load(open(os.path.join(ROOT, "data", "skills.json")))["skills"]}
    tr = json.load(open(os.path.join(ROOT, "data", "traits.json")))
    traits = {t["id"]: t for t in tr["traits"]}

    wb = Workbook()
    ws = wb.active
    ws.title = "Monsters"
    cols = [("#", 5), ("Monster", 14), ("Family", 11), ("Rank", 10), ("Size", 8), ("Max Lv", 7), ("Picks", 6),
            ("HP", 5), ("MP", 5), ("ATK", 5), ("DEF", 5), ("AGL", 5), ("INT", 5),
            ("Traits", 40), ("Signature moves", 40), ("Other moves", 28), ("Resists", 26), ("Bio", 60)]
    ws.append([c for c, _ in cols])
    for k, (_, w) in enumerate(cols):
        ws.column_dimensions[ws.cell(1, k + 1).column_letter].width = w
    picks = wb.create_sheet("Picks")
    pcols = [("#", 5), ("Monster", 14), ("Family", 11), ("Rank", 10), ("Max Lv", 7)] + \
            [("Lv %d" % lv, 22) for lv in range(10, 100, 10)] + [("Notes", 40)]
    picks.append([c for c, _ in pcols])
    for k, (_, w) in enumerate(pcols):
        picks.column_dimensions[picks.cell(1, k + 1).column_letter].width = w

    for n, sid in enumerate(order, 1):
        s = sp[sid]
        tier = max(1, min(6, int(s.get("tier", 1))))
        mx = int(s.get("max_level", 40))
        npick = len(range(10, mx + 1, 10))
        b = s.get("base", {})
        tl = ["%s: %s" % (traits[t]["name"], traits[t].get("desc", "")) for t in s.get("traits", []) if t in traits]
        sig = s.get("signature", [])
        sigs = ["%s (%s, %s)" % (skills[m]["name"], skills[m].get("type", ""), TARGETS.get(skills[m].get("target", ""), ""))
                for m in sig if m in skills]
        oth = [skills[m]["name"] for m in s.get("skills", []) if m in skills and m not in sig]
        res = ", ".join("%s %d" % (k, v) for k, v in s.get("resist", {}).items() if int(v))
        ws.append([n, s["name"], fam(s["family"]), "%d %s" % (tier, RANKS[tier]), s.get("size", "").capitalize(),
                   mx, npick, b.get("hp", 0), b.get("mp", 0), b.get("atk", 0), b.get("def", 0), b.get("agl", 0),
                   b.get("int", 0), "\n".join(tl), "\n".join(sigs), ", ".join(oth), res, s.get("desc", "")])
        row = [n, s["name"], fam(s["family"]), "%d %s" % (tier, RANKS[tier]), mx] + [None] * 9 + [None]
        picks.append(row)
        r = picks.max_row
        for k, lv in enumerate(range(10, 100, 10)):
            if lv > mx:
                c = picks.cell(r, 6 + k)
                c.value = "-"
                c.fill = NA
                c.alignment = Alignment(horizontal="center")

    mv = wb.create_sheet("Moves")
    mcols = [("Move", 16), ("Signature of", 14), ("Type", 9), ("Element", 8), ("Target", 11), ("MP", 5),
             ("Power", 12), ("Effects", 30), ("Description", 60)]
    mv.append([c for c, _ in mcols])
    for k, (_, w) in enumerate(mcols):
        mv.column_dimensions[mv.cell(1, k + 1).column_letter].width = w
    for m in sorted(skills.values(), key=lambda x: x["name"]):
        owner = sp[m["signature"]]["name"] if m.get("signature") in sp else ""
        mv.append([m["name"], owner, m.get("type", ""), m.get("element", "none"), TARGETS.get(m.get("target", ""), m.get("target", "")),
                   int(m.get("mp", 0)), power_text(m), ", ".join(eff_text(e) for e in m.get("effects", [])), m.get("desc", "")])

    tw = wb.create_sheet("Traits")
    tcols = [("Trait", 18), ("Kind", 12), ("Description", 60), ("Monsters with it", 50)]
    tw.append([c for c, _ in tcols])
    for k, (_, w) in enumerate(tcols):
        tw.column_dimensions[tw.cell(1, k + 1).column_letter].width = w
    users = {}
    for sid in order:
        for t in sp[sid].get("traits", []):
            users.setdefault(t, []).append(sp[sid]["name"])
    for t in sorted(traits.values(), key=lambda x: x["name"]):
        tw.append([t["name"], t["kind"], t.get("desc", ""), ", ".join(users.get(t["id"], [])) or "(unused)"])

    for sh in [ws, picks, mv, tw]:
        sh.freeze_panes = "C2" if sh in (ws, picks) else "B2"
        for c in sh[1]:
            c.fill = HEAD
            c.font = Font(bold=True)
        for row in sh.iter_rows(min_row=2):
            for c in row:
                if isinstance(c.value, str) and len(c.value) > 30:
                    c.alignment = Alignment(wrap_text=True, vertical="top")
                else:
                    c.alignment = Alignment(vertical="top", horizontal=c.alignment.horizontal)
    wb.save(OUT)
    print("wrote", OUT, len(order), "monsters,", len(skills), "moves,", len(traits), "traits")


if __name__ == "__main__":
    main()
