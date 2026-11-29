#!/usr/bin/env python3
"""Print the whole bestiary to a phone-friendly PDF: one page per monster, family intro pages.

    python3 tools/gen_bestiary_pdf.py [out.pdf]
"""
import json
import os
import re
import sys
import tempfile

from PIL import Image
from reportlab.lib.colors import Color
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "docs", "Gatekeeper_Bestiary.pdf")

FAMILIES = ["orc", "accursed", "gnoll", "wyrm", "naga", "golem", "arcane", "troll", "warg", "wyld", "roc",
            "myconid", "chimera", "deep", "fae", "ooze", "fiend", "celestial", "saurian", "void"]
RANKS = ["", "Rookie", "Common", "Uncommon", "Rare", "Elite", "Legendary"]
STATS = ["hp", "mp", "atk", "def", "agl", "int"]
STAT_COL = {"hp": (214, 96, 86), "mp": (98, 140, 214), "atk": (226, 160, 72), "def": (150, 160, 120),
            "agl": (110, 196, 140), "int": (176, 120, 210)}
RES_WORDS = ["", "Resists", "Strong against", "Immune to"]
RES_NAMES = {"surround": "blinding", "death": "instant death", "weaken": "weakening", "seal": "sealing",
             "bolt": "lightning"}
EXP_WORDS = ["", "fast", "normal", "slow", "very slow"]
NAMES = {"orc": "Horde", "troll": "Giant", "wyld": "Beast", "golem": "Construct",
         "myconid": "Verdant", "roc": "Sky", "deep": "Abyss"}


def fname(f):
    return NAMES.get(f, f.capitalize())

W, H = 360, 640            # points: a phone-shaped page
M = 22
BG = (16, 26, 32)
PANEL = (26, 42, 52)
TEXT = (226, 226, 214)
DIM = (150, 168, 168)
ACC = (232, 190, 96)

pdfmetrics.registerFont(TTFont("Sans", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"))
pdfmetrics.registerFont(TTFont("SansB", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"))
pdfmetrics.registerFont(TTFont("Mono", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"))


def col(rgb):
    return Color(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255)


def load():
    sp = {}
    for f in os.listdir(os.path.join(ROOT, "data", "species")):
        if f.endswith(".json"):
            d = json.load(open(os.path.join(ROOT, "data", "species", f)))
            sp[d["id"]] = d
    idx = json.load(open(os.path.join(ROOT, "data", "index.json")))["species"]
    idx += [k for k in sp if k not in idx]
    skills = {s["id"]: s for s in json.load(open(os.path.join(ROOT, "data", "skills.json")))["skills"]}
    tr = json.load(open(os.path.join(ROOT, "data", "traits.json")))
    traits = tr["traits"] if isinstance(tr["traits"], dict) else {t["id"]: t for t in tr["traits"]}
    breeding = json.load(open(os.path.join(ROOT, "data", "breeding.json")))
    blurbs = {}
    for line in open(os.path.join(ROOT, "docs", "monster_roster.md")):
        m = re.match(r"## (\w+) — (.*?)( \(.*\))?$", line.strip())
        if m:
            blurbs[m.group(1).lower()] = m.group(2)
    order = sorted(sp, key=lambda i: (FAMILIES.index(sp[i]["family"]) if sp[i]["family"] in FAMILIES else 99,
                                       int(sp[i].get("tier", 9)), idx.index(i)))
    return sp, order, skills, traits, tr["family"], breeding, blurbs


def ways_to_make(breeding, cid):
    out = [(r["a"], r["b"]) for r in breeding.get("recipes", []) if r.get("child") == cid]
    ft = breeding.get("family_table", {})
    for pf in ft:
        for mf in ft[pf]:
            if ft[pf][mf] == cid:
                out.append((pf, mf))
    return out


def wrap(text, font, size, width):
    lines, cur = [], ""
    for word in text.split():
        t = (cur + " " + word).strip()
        if pdfmetrics.stringWidth(t, font, size) <= width:
            cur = t
        else:
            if cur:
                lines.append(cur)
            cur = word
    if cur:
        lines.append(cur)
    return lines


class Page:
    def __init__(self, c):
        self.c = c
        self.y = H - M

    def bg(self):
        self.c.setFillColor(col(BG))
        self.c.rect(0, 0, W, H, stroke=0, fill=1)

    def text(self, s, size=10, font="Sans", color=TEXT, gap=3, indent=0, width=None):
        width = width or (W - 2 * M - indent)
        self.c.setFont(font, size)
        self.c.setFillColor(col(color))
        for ln in wrap(s, font, size, width):
            self.y -= size
            self.c.drawString(M + indent, self.y, ln)
            self.y -= gap
        return self

    def head(self, s):
        self.y -= 6
        self.c.setFillColor(col(ACC))
        self.c.setFont("Mono", 9)
        self.y -= 9
        self.c.drawString(M, self.y, s)
        self.c.setStrokeColor(col((70, 90, 96)))
        self.c.setLineWidth(0.6)
        self.c.line(M + pdfmetrics.stringWidth(s, "Mono", 9) + 6, self.y + 3, W - M, self.y + 3)
        self.y -= 5


def sprite_reader(path, cache, tmp, box):
    if path in cache:
        return cache[path]
    im = Image.open(path).convert("RGBA")
    k = max(1, box // max(im.size))
    big = im.resize((im.width * k, im.height * k), Image.NEAREST)
    out = os.path.join(tmp, os.path.basename(path))
    big.save(out)
    cache[path] = (ImageReader(out), big.size, im.size)
    return cache[path]


def main():
    sp, order, skills, traits, fam_traits, breeding, blurbs = load()
    tmp = tempfile.mkdtemp()
    cache = {}
    c = canvas.Canvas(OUT, pagesize=(W, H))
    c.setTitle("Gatekeeper Bestiary")
    c.setAuthor("Gatekeeper")

    def art(path):
        return os.path.join(ROOT, path.replace("res://", ""))

    # ---- cover
    p = Page(c)
    p.bg()
    p.y = H - 120
    c.setFillColor(col(ACC))
    c.setFont("Mono", 30)
    c.drawCentredString(W / 2, p.y, "GATEKEEPER")
    c.setFillColor(col(TEXT))
    c.setFont("SansB", 16)
    c.drawCentredString(W / 2, p.y - 30, "Bestiary")
    c.setFont("Sans", 10)
    c.setFillColor(col(DIM))
    c.drawCentredString(W / 2, p.y - 50, "%d monsters in %d families" % (len(order), len(FAMILIES)))
    # mosaic of every sprite
    cols = 12
    cell = (W - 2 * M) / cols
    for i, sid in enumerate(order):
        r, _, small = sprite_reader(art(sp[sid]["sprite"]), cache, tmp, 256)
        cx = M + (i % cols) * cell
        cy = p.y - 90 - (i // cols + 1) * cell
        s = cell * max(small) / 128 * 0.95
        sw = s * small[0] / max(small)
        sh = s * small[1] / max(small)
        c.drawImage(r, cx + (cell - sw) / 2, cy, sw, sh, mask="auto")
    c.showPage()

    # ---- contents
    p = Page(c)
    p.bg()
    p.text("CONTENTS", 16, "Mono", ACC, 10)
    num = 1
    contents_y = p.y
    page_no = 3
    fam_pages = {}
    for f in FAMILIES:
        n = sum(1 for s in order if sp[s]["family"] == f)
        fam_pages[f] = (page_no, num, n)
        page_no += 1 + n
        num += n
    for f in FAMILIES:
        pg, first, n = fam_pages[f]
        c.setFont("SansB", 11)
        c.setFillColor(col(TEXT))
        p.y -= 22
        c.drawString(M, p.y, fname(f))
        c.setFont("Sans", 9)
        c.setFillColor(col(DIM))
        c.drawString(M + 90, p.y, "No.%03d-%03d" % (first, first + n - 1))
        c.drawRightString(W - M, p.y, "page %d" % pg)
        c.linkAbsolute("", f, (M, p.y - 4, W - M, p.y + 12))
    c.showPage()

    num = 0
    for f in FAMILIES:
        members = [s for s in order if sp[s]["family"] == f]
        # ---- family page
        p = Page(c)
        p.bg()
        c.bookmarkPage(f)
        c.addOutlineEntry(fname(f), f, level=0)
        p.y = H - 60
        p.text(fname(f).upper(), 26, "Mono", ACC, 8)
        p.text(blurbs.get(f, "").capitalize(), 12, "Sans", TEXT, 4)
        ft = traits.get(fam_traits.get(f, ""))
        if ft:
            p.head("USUAL TRAIT")
            p.text(ft["name"], 12, "SansB", ACC, 2)
            p.text(ft.get("desc", ""), 10, "Sans", TEXT, 3)
            p.text("Most %s monsters have it; each monster's own page lists its traits." % fname(f), 9, "Sans", DIM, 3)
        p.head("MEMBERS")
        grid_top = p.y - 6
        per_row = 3 if len(members) <= 9 else 4
        cw = (W - 2 * M) / per_row
        rows = -(-len(members) // per_row)
        ch = min(120, (grid_top - M) / rows)
        art_h = min(80, ch - 40)
        for i, sid in enumerate(members):
            r, big, small = sprite_reader(art(sp[sid]["sprite"]), cache, tmp, 256)
            x = M + (i % per_row) * cw
            y = grid_top - (i // per_row + 1) * ch
            c.setFillColor(col(PANEL))
            c.roundRect(x + 3, y + 3, cw - 6, ch - 6, 6, stroke=0, fill=1)
            s = art_h * max(small) / 128
            sw, sh = s * small[0] / max(small), s * small[1] / max(small)
            c.drawImage(r, x + (cw - sw) / 2, y + 30, sw, sh, mask="auto")
            c.setFillColor(col(TEXT))
            c.setFont("SansB", 9)
            c.drawCentredString(x + cw / 2, y + 18, sp[sid]["name"])
            c.setFont("Sans", 7.5)
            c.setFillColor(col(DIM))
            t = int(sp[sid].get("tier", 1))
            c.drawCentredString(x + cw / 2, y + 9, "No.%03d  %s" % (num + i + 1, RANKS[t]))
            c.linkAbsolute("", sid, (x, y, x + cw, y + ch))
        c.showPage()

        for sid in members:
            num += 1
            s = sp[sid]
            p = Page(c)
            p.bg()
            c.bookmarkPage(sid)
            c.addOutlineEntry("%03d %s" % (num, s["name"]), sid, level=1)
            tier = max(1, min(6, int(s.get("tier", 1))))
            c.setFillColor(col(DIM))
            c.setFont("Mono", 10)
            p.y -= 10
            c.drawString(M, p.y, "No.%03d" % num)
            c.drawRightString(W - M, p.y, fname(f).upper())
            p.y -= 4
            p.text(s["name"], 22, "SansB", TEXT, 3)
            p.text("Rank %d %s  ·  %s  ·  max level %d, grows %s" % (
                tier, RANKS[tier], s.get("size", "medium").capitalize(), int(s.get("max_level", 40)),
                EXP_WORDS[max(1, min(4, int(s.get("exp_type", 2))))]), 9, "Sans", ACC, 6)
            # art panel + stats side by side
            top = p.y
            ph = 150
            pw = 150
            c.setFillColor(col(PANEL))
            c.roundRect(M, top - ph, pw, ph, 8, stroke=0, fill=1)
            r, big, small = sprite_reader(art(s["sprite"]), cache, tmp, 256)
            sc = (pw - 16) * max(small) / 128
            sw, sh = sc * small[0] / max(small), sc * small[1] / max(small)
            c.drawImage(r, M + (pw - sw) / 2, top - ph + 8, sw, sh, mask="auto")
            bx = M + pw + 14
            bw = W - M - bx
            base = s.get("base", {})
            yy = top - 6
            for st in STATS:
                v = int(base.get(st, 0))
                c.setFont("Mono", 9)
                c.setFillColor(col(STAT_COL[st]))
                c.drawString(bx, yy - 9, st.upper())
                c.setFillColor(col(TEXT))
                c.drawRightString(bx + 50, yy - 9, str(v))
                tx = bx + 56
                tw = bw - 56
                c.setFillColor(col((40, 58, 66)))
                c.rect(tx, yy - 9, tw, 8, stroke=0, fill=1)
                c.setFillColor(col(STAT_COL[st]))
                c.rect(tx, yy - 9, tw * min(1.0, v / 64), 8, stroke=0, fill=1)
                yy -= 24
            p.y = top - ph - 4
            if s.get("desc"):
                p.y -= 4
                p.text(s["desc"], 10, "Sans", TEXT, 3)
            p.head("TRAITS")
            tl = [traits[i] for i in s.get("traits", []) if i in traits]
            for t in tl:
                p.text(t["name"], 10, "SansB", ACC, 1)
                p.text(t.get("desc", ""), 9, "Sans", TEXT, 3)
            if not tl:
                p.text("None yet.", 9, "Sans", TEXT, 3)
            sigs = s.get("signature", [])

            def move(mid, prefix=""):
                sk = skills.get(mid)
                if not sk:
                    return
                mp = int(sk.get("mp", 0))
                tag = sk.get("type", "") + ("  ·  %d MP" % mp if mp else "")
                star = " *" if mid in sigs else ""
                p.text("%s%s%s   [%s]" % (prefix, sk.get("name", mid), star, tag), 9.5, "SansB", TEXT, 1)
                d = sk.get("desc", "")
                up = sk.get("upgrade")
                if up and up.get("to") in skills:
                    d += " Grows into %s at Lv %d." % (skills[up["to"]]["name"], int(up["level"]))
                p.text(d, 8.5, "Sans", DIM, 2.5, indent=8)

            if s.get("skills"):
                p.head("BORN KNOWING")
                for m in s.get("skills", []):
                    move(m)
            if s.get("learns"):
                p.head("LEARNS  (* signature)")
                for lv, m in s.get("learns", []):
                    move(m, "Lv %d  " % int(lv))
            p.head("RESISTANCES")
            by = {1: [], 2: [], 3: []}
            for k, v in s.get("resist", {}).items():
                v = max(0, min(3, int(v)))
                if v:
                    by[v].append(RES_NAMES.get(k, k))
            lines = ["%s %s" % (RES_WORDS[lv], ", ".join(by[lv])) for lv in (3, 2, 1) if by[lv]]
            for ln in lines or ["No special resistances."]:
                p.text(ln, 9, "Sans", TEXT, 2)
            p.head("BREEDING")
            ways = ways_to_make(breeding, sid)

            def pname(v):
                return sp[v]["name"] if v in sp else "any " + fname(v)

            if not ways:
                p.text("Can't be bred; found in the wild only.", 9, "Sans", TEXT, 2)
            for a, b in ways[:4]:
                p.text("%s  +  %s" % (pname(a), pname(b)), 9, "Sans", TEXT, 2)
            if len(ways) > 4:
                p.text("...and %d more ways." % (len(ways) - 4), 8, "Sans", DIM, 2)
            if p.y < M:
                print("WARNING: %s overflows the page by %d pt" % (sid, M - p.y))
            c.setFont("Sans", 7)
            c.setFillColor(col(DIM))
            c.drawRightString(W - 8, 8, "Gatekeeper Bestiary")
            c.showPage()
    c.save()
    print("wrote", OUT, "-", len(order), "monsters")


if __name__ == "__main__":
    main()
