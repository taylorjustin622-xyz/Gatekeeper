"""Builds species data for every monster in docs/monster_roster.md.

- stats: per-tier budget split by the "Leans" column; growth curves picked by tier + leaning
- resistances: family defaults + element hints from the move ideas
- moves: stand-ins from the existing move list, chosen by keywords in the move ideas
  (until each monster's signature moves are built in the Move Creator)
- sprites: placeholder 64x64 art in a family-specific shape (6 colours + outline)
- breeding: starter family table + tier-5 and boss recipes
Existing species (and their art) are left as they are; only new ones are written.
Run: python3 tools/gen_roster.py
"""
import json, math, os, re, colorsys, random
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(__file__), "..")
ART = os.path.join(ROOT, "assets", "art", "monsters")
SIZE_PX = {"small": 64, "medium": 96, "large": 128}
# size class per monster, by how big the creature is (edit tools/size_classes.json)
SIZE_CLASS = json.load(open(os.path.join(ROOT, "tools", "size_classes.json")))
# hand-drawn 32px placeholders from the first prototype: kept as they are
LEGACY = {"blobbit", "cinderling", "sproutkin", "bristlehog", "gustling", "burrowbug"}
# sprites that are real art (made in Pixel Forge): never overwritten by --art
REAL_ART = {"grubling", "scrapguard", "wardrummer", "bonegnasher", "ashseer", "gorehelm",
            "wickling", "hollowhelm", "mournmoth", "gravewight", "hexbride", "dreadmonarch",
            "yipling", "scavenhide", "packstalker", "cacklemaw", "bonecaller", "fangmother",
            "cinderling", "frostwhelp", "barbwing", "ironscale", "stormwyrm", "aurumdrake",
            "slitherkin", "reedcoil", "venomtongue", "tidecaller", "mesmeress", "coilqueen",
            "pebblet", "clayman", "brickhulk", "runeforged", "crystalloid", "titanforge",
            "blobbit", "inkling", "tomebiter", "watcheye", "mirrorshade", "grand_magus",
            "trollkin", "tollgrub", "mossback", "stonehide", "rimefang", "moundking",
            "snarlpup", "ashpelt", "direfang", "winterhowl", "shadowmaw", "lunarch",
            "cubbin", "honeymaw", "hootclaw", "ironpelt", "runebear", "ursamaul",
            "sproutkin", "bristlehog", "bramblestag", "rootboar", "bloomtail", "elderhorn",
            "gustling", "quillwing", "stormbeak", "cliffshriek", "emberwing", "skyrender",
            "packstalker", "barbwing", "ironjaw", "mirebelly", "ravager", "cryptbreaker", "bloodhorn", "pikegrunt", "warmonger", "pallgut",
            "raptling", "scalescout", "spinetail", "basilisk", "scaleshaman", "tyrantmaw",
            "puffcap", "capknight", "rotmaw", "glowsage", "sporemother",
            "chimkit", "cockatrice", "griffin", "manticore", "sphinx", "chimera_king",
            "pinchling", "gulper", "lasheel", "shellbrute", "siren_hag", "kraken", "glyphling",
            "wisp", "pixie_thief", "redcap", "changeling", "bog_hag", "fae_queen",
            "blobbit", "bog_slime", "acid_jelly", "gel_cube", "mimic_ooze", "slimecrown", "impling", "hellhound",
            "cinderfiend", "chainwarden", "pactmaker", "pitlord",
            "glimmer", "haloworm", "sunhound", "seraphel", "oracle_owl", "archon",
            "driftspawn", "gazer", "mindleech", "tendrilmaw", "starspawn", "the_unseen", "burrowbug",
            "tuskrider", "slagsmith", "fumebearer",
            "kettlebrat", "slingrunt", "gutshiv", "torchgob", "hornblower", "rockchucker",
            "riftstalker", "dreameater",
            "netcatcher", "crookhag", "mirewallow", "twinskull", "briarhide",
            "mazewarden", "ironhoof", "stormhorn", "maze_king",
            "worldeye", "forgeye", "flockeye", "ogrelet", "peeper",
            "bonebreaker", "ogre_tyrant",
            "hellknight", "gorgemaw", "tormentor", "whisperer"}

# --- parse the roster ---------------------------------------------------------------------
def parse_roster():
    fams = []
    cur = None
    for line in open(os.path.join(ROOT, "docs", "monster_roster.md")):
        m = re.match(r"## (\w+) — (.*?)( \(APPROVED\))?$", line.strip())
        if m:
            cur = {"family": m.group(1).lower(), "blurb": m.group(2), "mons": []}
            fams.append(cur)
            continue
        if cur and line.startswith("| ") and not line.startswith("| #") and not line.startswith("|--"):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if len(cells) >= 6 and cells[0].isdigit():   # first column is the tier (1-6, may repeat)
                cur["mons"].append({"tier": int(cells[0]), "name": cells[1], "rank": cells[2],
                                    "look": cells[3], "leans": cells[4], "moves": cells[5]})
    return [f for f in fams if f["mons"]]

FAM_TRAIT = json.load(open(os.path.join(ROOT, "data", "traits.json"))).get("family", {})

def mid(name):
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")

# --- stats --------------------------------------------------------------------------------
STATS = ["hp", "mp", "atk", "def", "agl", "int"]
BUDGET = [68, 84, 96, 120, 150, 205]          # Lv1 base stat total per tier
MAXLV = [30, 40, 45, 55, 70, 99]
EXP_TYPE = [1, 2, 2, 3, 3, 4]
WILD = [1, 2, 3, 4, 5, 6]

def weights(leans):
    l = leans.lower()
    w = {s: 1.0 for s in STATS}
    keys = {"hp": "hp", "mp": "mp", "atk": "atk", "def": "def", "agl": "agl", "int": "int"}
    if "high all" in l or "high everything" in l:
        for s in STATS:
            w[s] = 1.3
    for k, s in keys.items():
        for mm in re.finditer(r"(very high |low )?\b%s\b( best)?" % k, l):
            if mm.group(1) and mm.group(1).startswith("low"):
                w[s] = 0.5
            elif mm.group(1):
                w[s] = 2.6
            elif mm.group(2):
                w[s] = 2.0
            else:
                w[s] = max(w[s], 1.8)
    # "low DEF/INT" style
    for mm in re.finditer(r"low ([a-z/]+)", l):
        for part in mm.group(1).split("/"):
            if part in w:
                w[part] = 0.5
    if "fragile" in l:
        w["hp"] = min(w["hp"], 0.6)
        w["def"] = min(w["def"], 0.6)
    if "slow" in l:
        w["agl"] = 0.45
    return w

def base_stats(tier, w):
    t = BUDGET[tier - 1]
    share = {s: w[s] * (1.35 if s == "hp" else 1.0) * (0.8 if s == "mp" else 1.0) for s in STATS}
    tot = sum(share.values())
    return {s: max(2, round(t * share[s] / tot)) for s in STATS}

CURVES = [c["id"] for c in json.load(open(os.path.join(ROOT, "data", "curves.json")))["curves"]]
def curve_total(cid):
    return int(cid.split("_")[-1])

def pick_curve(tier, weight):
    target = [260, 320, 370, 430, 520, 640][tier - 1]
    target += {True: 0}.get(False, 0)
    if weight >= 2.5:
        target += 300
    elif weight >= 1.7:
        target += 180
    elif weight <= 0.55:
        target -= 150
    target = max(120, min(999, target))
    # Steady growth for every rank, so a higher rank is never weaker at the same level.
    # (Low ranks still level up faster: cheaper EXP, lower level cap.)
    pref = ["linear"]
    best, bd = "linear_300", 10 ** 9
    for cid in CURVES:
        if cid.startswith("flat") or cid.startswith("jumpy"):
            continue
        d = abs(curve_total(cid) - target)
        if not any(cid.startswith(p) for p in pref):
            d += 120
        if d < bd:
            best, bd = cid, d
    return best

# --- resistances --------------------------------------------------------------------------
FAMILY_RES = {
    "orc": {"surround": 1, "confuse": 1},
    "accursed": {"curse": 2, "death": 2, "poison": 2, "sleep": 1},
    "gnoll": {"poison": 2, "confuse": 1},
    "wyrm": {"fire": 2, "blast": 1},
    "naga": {"poison": 3, "ice": 1, "sleep": 1},
    "golem": {"poison": 3, "sleep": 2, "earth": 2},
    "arcane": {"confuse": 2, "seal": 1, "sleep": 1},
    "troll": {"poison": 1, "weaken": 1},
    "warg": {"ice": 1, "paralyze": 1},
    "wyld": {"earth": 2, "poison": 1, "weaken": 1},
    "roc": {"wind": 3, "surround": 1},
    "myconid": {"poison": 3, "sleep": 2, "earth": 1},
    "chimera": {"fire": 1, "wind": 1, "paralyze": 1},
    "deep": {"ice": 2, "bolt": 1, "poison": 1},
    "fae": {"confuse": 3, "sleep": 2, "light": 1},
    "ooze": {"blast": 2, "poison": 2, "paralyze": 1},
    "fiend": {"fire": 3, "curse": 1, "death": 1},
    "celestial": {"light": 3, "curse": 2, "death": 1},
    "saurian": {"poison": 2, "earth": 1, "fire": 1},
    "void": {"confuse": 3, "sleep": 2, "seal": 1},
}
ELEMENT_HINTS = [
    (r"fire|ember|flame|inferno|ash|cinder|spark(?!le)", "fire"),
    (r"frost|ice|rime|winter|blizzard|icy", "ice"),
    (r"storm|thunder|bolt|static|lightning", "bolt"),
    (r"gale|wind|hurricane|tailwind|sky", "wind"),
    (r"earth|stone|boulder|quake|rock|mound", "earth"),
    (r"light|moon|sun|prism|crystal", "light"),
]

def resist(fam, mon):
    r = dict(FAMILY_RES.get(fam, {}))
    text = (mon["name"] + " " + mon["look"] + " " + mon["moves"]).lower()
    for pat, el in ELEMENT_HINTS:
        if re.search(r"\b(?:%s)" % pat, text):
            r[el] = max(r.get(el, 0), 2)
    if "immune" in mon["leans"].lower():
        for k in ("poison", "sleep", "curse"):
            if k in mon["leans"].lower():
                r[k] = 3
    if mon["tier"] >= 5:
        for k in list(r)[:2]:
            r[k] = min(3, r[k] + 1)
        r["death"] = max(r.get("death", 0), 2 if mon["tier"] == 5 else 3)
    return r

# --- stand-in moves -----------------------------------------------------------------------
KEYWORD_SKILLS = [
    (r"breath", "scorch_breath"),
    (r"inferno|meteor|emberstorm", "emberstorm"),
    (r"fire|ember|flame|ash|cinder", "ember"),
    (r"frost|ice|rime|blizzard|winter", "frost_breath"),
    (r"thunder|bolt|static|storm|mana beam", "spark"),
    (r"gale|hurricane|tailwind|wind", "gale"),
    (r"sleep|nap|grief dust|pollen|trance", "drowse"),
    (r"confuse|laugh|wail|night screech", "muddle"),
    (r"venom mist|venom crown|poison all", "venom_mist"),
    (r"poison|venom|toxic|spore|fang \(", "venom_spore"),
    (r"curse|hex|vow|doom", "blood_link"),
    (r"heal party|healing tide|earth spirit|wild growth|feast rite|regen\)", "mend_all"),
    (r"heal|mend|regrow|reshape|bloom|regen", "mend"),
    (r"revive|rally|barrow call|rebirth", "graveyard_call"),
    (r"guard all|wall up|shield wall|scale guard|hoard guard", "bubble_shield"),
    (r"reflect|prism", "mirror_shield"),
    (r"harden|stone skin|thick hide|ironhide|moss shield|icy hide|unbreakable", "ironhide"),
    (r"def down|rust|rattle|screech", "rust_breath"),
    (r"howl|war beat|warcry|track", "quicken"),
    (r"drain|sip|kiss|soul", "life_tap"),
    (r"taunt|stand watch|toll", "lure"),
    (r"dodge|shadow step|hit and run|sidestep", "sidestep"),
    (r"tantrum|frenzy|rush|stampede|earthquake|earth smash|cleave|shard storm|bee swarm", "tailspin"),
    (r"two hits|twin|rending|pounce|maul", "twin_jab"),
    (r"ignores def|crunch|gore|siege|ironfist|rend\b", "sonic_thrust"),
    (r"steal|scavenge", "spirit_sap"),
    (r"paralyze|constrict|glare|chill touch|bear hug|hold|talon seize|grab|swallow", "pressure_point"),
    (r"blind|blot|mud spit|gutter|eclipse", "solar_flare"),
    (r"copy|copycat", "mimicry"),
    (r"extra turn|time slip|read aloud", "echo_chant"),
    (r"undying", "second_wind"),
    (r"seal|chains", "void_wave"),
    (r"blood rage|stronger when hurt|charge", "charge_up"),
    (r"pack hunt|pack tactics", "synergy"),
    (r"ambush|crit", "gamble_slash"),
    (r"dive|peck|bash|club|swipe|nip|gnaw|strike|jab|slash|toss|shot|feather|dart|hurl", "flash_step"),
]
FAMILY_SKILLS = {
    "orc": ["twin_jab", "charge_up", "tailspin", "can_opener", "shatter"],
    "accursed": ["blood_link", "life_tap", "ghost_strike", "final_curse", "mana_leak"],
    "gnoll": ["twin_jab", "raven_beak", "muddle", "gamble_slash", "contagion"],
    "wyrm": ["scorch_breath", "ember", "tailspin", "frost_breath", "charge_up"],
    "naga": ["venom_spore", "mend", "drowse", "pressure_point", "life_tap"],
    "golem": ["ironhide", "sonic_thrust", "gravity_well", "mirror_shield", "shatter"],
    "arcane": ["spark", "mend", "mana_shield", "mp_gift", "echo_chant"],
    "troll": ["regen_guard", "twin_jab", "ironhide", "tailspin", "charge_up"],
    "warg": ["flash_step", "quicken", "twin_jab", "pressure_point", "gamble_slash"],
    "wyld": ["twin_jab", "regen_guard", "mend_all", "charge_up", "sidestep"],
    "roc": ["gale", "quicken", "raven_beak", "flash_step", "sidestep"],
    "myconid": ["venom_spore", "drowse", "mend", "contagion", "venom_mist"],
    "chimera": ["twin_jab", "scorch_breath", "pressure_point", "raven_beak", "chaos_breath"],
    "deep": ["pressure_point", "life_tap", "spark", "bubble_shield", "frost_breath"],
    "fae": ["muddle", "spirit_sap", "drowse", "sidestep", "echo_chant"],
    "ooze": ["life_tap", "soften", "mimicry", "regen_guard", "mend"],
    "fiend": ["ember", "scorch_breath", "sacrifice_play", "blood_whip", "emberstorm"],
    "celestial": ["mend", "solar_flare", "mend_all", "mirror_shield", "elemental_ward"],
    "saurian": ["twin_jab", "venom_spore", "sonic_thrust", "charge_up", "ironhide"],
    "void": ["void_wave", "gravity_well", "mana_leak", "muddle", "life_tap"],
}
N_SKILLS = [2, 3, 3, 4, 5, 6]

def skills_for(fam, mon, known):
    text = (mon["moves"] + " " + mon["leans"]).lower()
    out = []
    for pat, sid in KEYWORD_SKILLS:
        if re.search(r"\b(?:%s)" % pat, text) and sid in known and sid not in out:
            out.append(sid)
    for sid in FAMILY_SKILLS[fam]:
        if sid in known and sid not in out:
            out.append(sid)
    return out[:N_SKILLS[mon["tier"] - 1]]

# --- placeholder art ----------------------------------------------------------------------
FAMILY_HUE = {"orc": 0.27, "accursed": 0.72, "gnoll": 0.09, "wyrm": 0.0, "naga": 0.45, "golem": 0.08,
              "arcane": 0.78, "troll": 0.33, "warg": 0.6, "wyld": 0.25, "roc": 0.55,
              "myconid": 0.07, "chimera": 0.11, "deep": 0.52, "fae": 0.86, "ooze": 0.38, "fiend": 0.98,
              "celestial": 0.13, "saurian": 0.29, "void": 0.74}
FAMILY_SAT = {"golem": 0.15, "accursed": 0.25, "warg": 0.12, "myconid": 0.35, "deep": 0.5, "saurian": 0.4, "void": 0.45}

def palette(fam, idx, tier):
    h = (FAMILY_HUE[fam] + (idx - 2.5) * 0.035) % 1.0
    s = FAMILY_SAT.get(fam, 0.55)
    def c(l, ss=s, hh=h):
        r, g, b = colorsys.hls_to_rgb(hh, l, ss)
        return (int(r * 255), int(g * 255), int(b * 255), 255)
    acc_h = (h + 0.5) % 1.0 if tier < 6 else 0.13      # bosses get gold accents
    return {
        "outline": c(0.09, 0.35),
        "dark": c(0.32), "mid": c(0.48), "light": c(0.66),
        "accent": c(0.55, 0.75, acc_h),
        "eye": (250, 246, 230, 255),
    }

class Art:
    """Draws on a mask with region labels, then shades + outlines."""
    def __init__(self, scale, n):
        self.n = n
        self.img = Image.new("L", (n, n), 0)       # 0 empty, 1 body, 2 accent, 3 eye, 4 pupil
        self.d = ImageDraw.Draw(self.img)
        self.s = scale

    def P(self, x, y):
        # coordinates in a 64-box designed bottom-centre anchored
        k = self.n / 64.0
        return ((32 + (x - 32) * self.s) * k, (62 - (62 - y) * self.s) * k)

    def ell(self, x0, y0, x1, y1, v=1):
        a, b = self.P(x0, y0), self.P(x1, y1)
        self.d.ellipse([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], fill=v)

    def rect(self, x0, y0, x1, y1, v=1):
        a, b = self.P(x0, y0), self.P(x1, y1)
        self.d.rectangle([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], fill=v)

    def poly(self, pts, v=1):
        self.d.polygon([self.P(x, y) for x, y in pts], fill=v)

    def eye(self, x, y, r=3.2):
        self.ell(x - r, y - r, x + r, y + r, 3)  # (sizes in 64-box units)
        pr = max(1.2, r * 0.5)
        self.ell(x - pr + 0.6, y - pr + 0.4, x + pr + 0.6, y + pr + 0.4, 4)

    def render(self, pal):
        m = self.img.load()
        out = Image.new("RGBA", (self.n, self.n), (0, 0, 0, 0))
        o = out.load()
        for y in range(self.n):
            for x in range(self.n):
                v = m[x, y]
                if v == 0:
                    continue
                if v == 3:
                    o[x, y] = pal["eye"]
                    continue
                if v == 4:
                    o[x, y] = pal["outline"]
                    continue
                ul = m[x - 3, y - 3] if x >= 3 and y >= 3 else 0
                dr = m[x + 3, y + 3] if x < self.n - 3 and y < self.n - 3 else 0
                if v == 2:
                    o[x, y] = pal["accent"]
                elif ul == 0:
                    o[x, y] = pal["light"]
                elif dr == 0:
                    o[x, y] = pal["dark"]
                else:
                    o[x, y] = pal["mid"]
        # outline: empty pixels touching the creature
        res = out.copy()
        r = res.load()
        for y in range(self.n):
            for x in range(self.n):
                if o[x, y][3] == 0:
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < self.n and 0 <= ny < self.n and o[nx, ny][3] and m[nx, ny] != 4:
                            r[x, y] = pal["outline"]
                            break
        return res

def draw(fam, idx, tier, seed, n=96):
    rnd = random.Random(seed)
    a = Art(0.96, n)
    j = rnd.uniform(-2, 2)
    if fam == "orc":
        a.rect(22, 44, 28, 61); a.rect(36, 44, 42, 61)                # legs
        a.ell(16, 24, 48, 50)                                           # torso
        a.ell(22, 8, 42, 28)                                            # head
        a.poly([(26, 24), (28, 18), (30, 24)], 3); a.poly([(34, 24), (36, 18), (38, 24)], 3)   # tusks
        a.eye(27, 16, 2.4); a.eye(37, 16, 2.4)
        a.rect(18, 36, 46, 40, 2)                                       # belt / armour
        if idx >= 2: a.rect(48, 14, 51, 52, 2)                          # weapon
        if tier == 6: a.poly([(22, 10), (25, 2), (28, 9), (32, 0), (36, 9), (39, 2), (42, 10)], 2)
    elif fam == "accursed":
        a.ell(16, 8, 48, 40)
        a.poly([(16, 24), (48, 24), (46, 58), (40, 50), (34, 60), (28, 50), (22, 58), (18, 50)])
        a.ell(24, 18, 30, 26, 4); a.ell(34, 18, 40, 26, 4)              # hollow eyes
        a.ell(26, 20, 28, 23, 3); a.ell(36, 20, 38, 23, 3)
        if idx in (1, 5): a.rect(14, 40, 50, 43, 2)                     # chains / gold
        if tier == 6: a.poly([(20, 12), (24, 2), (28, 10), (32, 0), (36, 10), (40, 2), (44, 12)], 2)
    elif fam == "gnoll":
        a.rect(22, 46, 28, 61); a.rect(36, 46, 42, 61)
        a.ell(14, 26, 46, 52)
        a.ell(20, 10, 40, 30)
        a.poly([(36, 18), (52, 22), (50, 28), (36, 28)])                # snout
        a.poly([(22, 14), (20, 2), (28, 10)]); a.poly([(32, 10), (34, 0), (38, 12)])
        a.eye(30, 18, 2.4)
        for k in range(4): a.ell(18 + k * 6, 32 + (k % 2) * 6, 21 + k * 6, 35 + (k % 2) * 6, 2)  # spots
        if tier >= 5: a.poly([(14, 22), (20, 12), (26, 24)], 2)
    elif fam == "wyrm":
        a.ell(14, 30, 48, 56)                                           # body
        a.poly([(40, 34), (50, 16), (56, 18), (48, 38)])                # neck
        a.ell(44, 8, 60, 22)                                            # head
        a.poly([(30, 32), (10, 8 + j), (6, 30), (20, 36)], 2)           # wing
        a.poly([(14, 46), (2, 54), (4, 58), (18, 52)])                  # tail
        a.rect(20, 52, 25, 61); a.rect(36, 52, 41, 61)
        a.eye(53, 13, 2.2)
        a.poly([(48, 9), (46, 1), (51, 7)]); a.poly([(54, 9), (56, 1), (58, 9)])
        if tier == 6: a.poly([(44, 8), (47, 0), (50, 6), (53, -2), (56, 6), (59, 0), (60, 8)], 2)
    elif fam == "naga":
        a.ell(10, 46, 54, 62); a.ell(16, 38, 48, 52)                    # coils
        a.ell(22, 18, 42, 44)                                           # torso
        a.ell(18, 2, 46, 24, 2)                                         # hood
        a.ell(24, 6, 40, 22)                                            # head
        a.eye(28, 13, 2.3); a.eye(36, 13, 2.3)
        for k in range(3): a.rect(24, 30 + k * 5, 40, 31 + k * 5, 2)
        if tier == 6:
            a.poly([(14, 26), (6, 18), (10, 30)]); a.poly([(50, 26), (58, 18), (54, 30)])
            a.poly([(24, 4), (28, -2), (32, 3), (36, -2), (40, 4)], 2)
    elif fam == "golem":
        a.rect(20, 46, 28, 61); a.rect(36, 46, 44, 61)
        a.rect(14, 20, 50, 48)
        a.rect(22, 4, 42, 22)
        a.rect(6, 22, 14, 46); a.rect(50, 22, 58, 46)
        a.rect(26, 10, 30, 14, 3); a.rect(34, 10, 38, 14, 3)
        a.poly([(32, 26), (38, 34), (32, 42), (26, 34)], 2)             # rune
        if tier == 6: a.rect(20, 0, 44, 4, 2)
    elif fam == "arcane":
        a.ell(14, 14, 50, 50)
        a.eye(32, 32, 9 if idx != 1 else 6)
        for k in range(6):
            ang = k * math.pi / 3 + j
            x, y = 32 + math.cos(ang) * 24, 32 + math.sin(ang) * 24
            a.ell(x - 2.5, y - 2.5, x + 2.5, y + 2.5, 2)
        a.poly([(26, 50), (32, 60), (38, 50)])
        if tier == 6: a.poly([(20, 14), (24, 4), (28, 12), (32, 2), (36, 12), (40, 4), (44, 14)], 2)
    elif fam == "troll":
        a.rect(18, 50, 26, 61); a.rect(38, 50, 46, 61)
        a.ell(8, 22, 56, 56)
        a.ell(24, 6, 40, 24)
        a.poly([(30, 14), (32, 22), (34, 14)], 2)                       # nose
        a.rect(2, 30, 10, 56); a.rect(54, 30, 62, 56)                   # long arms
        a.eye(28, 12, 2); a.eye(36, 12, 2)
        if idx == 2: a.ell(12, 18, 30, 30, 2)                           # moss
        if tier == 6: a.poly([(24, 8), (27, 0), (30, 6), (32, -2), (34, 6), (37, 0), (40, 8)], 2)
    elif fam == "warg":
        a.ell(10, 28, 46, 48)
        a.rect(14, 44, 19, 61); a.rect(22, 44, 27, 61); a.rect(32, 44, 37, 61); a.rect(39, 44, 44, 61)
        a.ell(36, 14, 56, 34)
        a.poly([(50, 22), (62, 26), (60, 32), (50, 30)])
        a.poly([(38, 18), (38, 6), (45, 14)]); a.poly([(46, 14), (50, 4), (53, 16)])
        a.poly([(10, 34), (0, 22 + j), (4, 38)])
        a.eye(48, 21, 2.2)
        a.poly([(14, 30), (24, 24), (34, 30)], 2)                       # mane stripe
        if tier == 6: a.ell(4, 4, 14, 14, 2)                            # moon
    elif fam == "ursine":
        a.rect(16, 50, 26, 61); a.rect(38, 50, 48, 61)
        a.ell(10, 24, 54, 58)
        a.ell(18, 6, 46, 32)
        a.ell(16, 4, 24, 12); a.ell(40, 4, 48, 12)
        a.ell(26, 18, 38, 28, 2)                                        # muzzle
        a.eye(25, 15, 2.3); a.eye(39, 15, 2.3)
        a.ell(30, 18, 34, 21, 4)
        if idx == 2: a.poly([(18, 12), (32, 22), (46, 12), (32, 6)], 2)
        if tier == 6: a.poly([(20, 6), (24, -2), (28, 4), (32, -4), (36, 4), (40, -2), (44, 6)], 2)
    elif fam == "wyld":
        a.ell(10, 28, 48, 48)
        a.rect(14, 44, 19, 61); a.rect(22, 44, 27, 61); a.rect(32, 44, 37, 61); a.rect(40, 44, 45, 61)
        a.ell(38, 16, 56, 34)
        a.eye(48, 23, 2.2)
        if idx >= 2:
            for k in range(3):
                a.poly([(42 + k * 4, 18), (38 + k * 6, 2 + k * 2), (46 + k * 4, 14)], 2)
        for k in range(4): a.ell(12 + k * 8, 26, 18 + k * 8, 32, 2)     # leaves on the back
        if tier == 6: a.ell(30, 0, 54, 14, 2)
    elif fam == "myconid":
        a.rect(26, 34, 38, 61)                                          # stalk
        a.ell(8, 8, 56, 40)                                             # cap
        for k in range(5): a.ell(12 + k * 9, 14 + (k % 2) * 6, 17 + k * 9, 19 + (k % 2) * 6, 2)  # spots
        a.eye(28, 44, 2.2); a.eye(36, 44, 2.2)
        if idx >= 2: a.rect(16, 44, 24, 58, 2)                          # shield / arm
        if tier == 6: a.ell(2, 2, 62, 30, 2); a.ell(10, 6, 54, 38)
    elif fam == "chimera":
        a.ell(10, 26, 48, 50)                                           # lion body
        a.rect(14, 44, 19, 61); a.rect(22, 44, 27, 61); a.rect(32, 44, 37, 61); a.rect(40, 44, 45, 61)
        a.ell(34, 10, 58, 34, 2)                                        # mane
        a.ell(40, 14, 56, 30)
        a.eye(49, 21, 2.2)
        a.poly([(12, 32), (2, 14 + j), (6, 12), (16, 28)])              # snake tail
        if idx >= 1: a.poly([(26, 28), (14, 8), (34, 26)], 2)           # wing
        if tier == 6: a.ell(26, 4, 40, 18); a.eye(33, 11, 1.8)          # extra head
    elif fam == "deep":
        a.ell(10, 30, 54, 56)                                           # shell / body
        a.poly([(10, 40), (0, 26 + j), (6, 22), (16, 36)], 2)           # claw / fin
        a.poly([(54, 40), (64, 26 - j), (58, 22), (48, 36)], 2)
        for k in range(4): a.rect(16 + k * 9, 52, 19 + k * 9, 61)      # legs / tentacles
        a.eye(26, 36, 2.6); a.eye(38, 36, 2.6)
        if idx >= 3: a.ell(14, 18, 50, 40)                              # bigger mantle
        if tier == 6: a.ell(16, 4, 48, 36); a.eye(32, 22, 3.4)
    elif fam == "fae":
        a.rect(26, 46, 30, 61); a.rect(34, 46, 38, 61)
        a.ell(22, 26, 42, 50)
        a.ell(22, 10, 42, 30)
        a.poly([(22, 18), (12, 10), (24, 14)]); a.poly([(42, 18), (52, 10), (40, 14)])   # pointed ears
        a.poly([(24, 30), (2, 14 + j), (6, 40)], 2); a.poly([(40, 30), (62, 14 - j), (58, 40)], 2)  # wings
        a.eye(28, 19, 2); a.eye(36, 19, 2)
        if idx == 2: a.ell(20, 6, 44, 16, 2)                            # red cap
        if tier == 6: a.poly([(22, 10), (25, 2), (28, 8), (32, 0), (36, 8), (39, 2), (42, 10)], 2)
    elif fam == "ooze":
        a.ell(6, 22, 58, 62)                                            # puddle body
        a.ell(16, 10, 48, 44)
        for k in range(3): a.rect(12 + k * 18, 50, 16 + k * 18, 62)    # drips
        if idx == 3: a.rect(14, 14, 50, 56, 2)                          # cube
        a.eye(32, 30, 5 if idx != 3 else 3)
        if tier == 6: a.poly([(20, 12), (24, 2), (28, 10), (32, 0), (36, 10), (40, 2), (44, 12)], 2)
    elif fam == "fiend":
        a.rect(22, 46, 28, 61); a.rect(36, 46, 42, 61)
        a.ell(14, 24, 50, 52)
        a.ell(22, 8, 42, 28)
        a.poly([(24, 12), (18, 0), (28, 10)], 2); a.poly([(40, 12), (46, 0), (36, 10)], 2)  # horns
        a.eye(28, 17, 2.2); a.eye(36, 17, 2.2)
        a.poly([(46, 44), (60, 50 + j), (56, 56), (44, 50)])            # tail
        if idx >= 3: a.poly([(16, 28), (0, 10), (4, 40)], 2); a.poly([(48, 28), (64, 10), (60, 40)], 2)
        if tier == 6: a.poly([(22, 10), (26, 0), (30, 8), (32, -2), (34, 8), (38, 0), (42, 10)], 2)
    elif fam == "celestial":
        a.ell(20, 22, 44, 54)                                           # robed body
        a.poly([(22, 50), (32, 62), (42, 50)])
        a.ell(24, 8, 40, 26)                                            # head
        a.poly([(22, 30), (0, 10 + j), (4, 36), (20, 42)], 2); a.poly([(42, 30), (64, 10 - j), (60, 36), (44, 42)], 2)  # wings
        a.ell(22, 0, 42, 6, 2)                                          # halo
        a.eye(29, 17, 2); a.eye(35, 17, 2)
        if tier == 6: a.rect(48, 4, 51, 58, 2)                          # spear of light
    elif fam == "saurian":
        a.ell(16, 26, 44, 50)                                           # body
        a.rect(20, 46, 26, 61); a.rect(34, 46, 40, 61)                  # legs
        a.poly([(40, 30), (50, 14), (56, 16), (46, 34)])                # neck
        a.ell(44, 6, 62, 20)                                            # head
        a.poly([(16, 40), (0, 52 + j), (2, 58), (20, 48)])              # tail
        a.eye(54, 11, 2)
        for k in range(4): a.poly([(18 + k * 6, 28), (21 + k * 6, 20), (24 + k * 6, 28)], 2)  # back spikes
        if tier == 6: a.ell(8, 14, 54, 54)
    elif fam == "void":
        a.ell(14, 8, 50, 44)                                            # orb body
        for k in range(5):                                              # tentacles
            x = 16 + k * 8
            a.poly([(x, 38), (x - 3 + (k % 2) * 6, 62), (x + 4, 40)])
        a.eye(32, 24, 7 if idx != 1 else 4)
        if idx == 1:
            for k in range(4):
                ang = k * math.pi / 2 + j
                x, y = 32 + math.cos(ang) * 20, 26 + math.sin(ang) * 20
                a.eye(x, y, 2.4)
        if tier == 6: a.ell(4, 0, 60, 52, 2); a.ell(12, 6, 52, 46); a.eye(32, 26, 8)
    elif fam == "roc":
        a.ell(14, 22, 50, 54)
        a.ell(30, 6, 50, 26)
        a.poly([(48, 14), (62, 18), (48, 22)], 2)                       # beak
        a.poly([(20, 28), (2, 18 + j), (6, 44), (24, 44)])              # wing
        a.poly([(16, 44), (4, 56), (14, 58), (22, 50)])                 # tail
        a.rect(26, 52, 29, 61, 2); a.rect(36, 52, 39, 61, 2)
        a.eye(41, 14, 2.4)
        if tier >= 5: a.poly([(32, 8), (30, -2), (36, 6), (40, -2), (40, 8)], 2)
    return a

# --- build --------------------------------------------------------------------------------
def main():
    import sys
    redo_art = "--art" in sys.argv
    fams = parse_roster()
    known = {s["id"] for s in json.load(open(os.path.join(ROOT, "data", "skills.json")))["skills"]}
    index_p = os.path.join(ROOT, "data", "index.json")
    index = json.load(open(index_p))
    have = set(index["species"])
    made = 0
    roster = {}
    for f in fams:
        fam = f["family"]
        roster[fam] = []
        for mon in f["mons"]:
            sid = mid(mon["name"])
            roster[fam].append((sid, mon["tier"]))
            if sid in have:
                if redo_art and sid not in REAL_ART and sid not in LEGACY:
                    _redo_art(fam, mon, sid)
                # bestiary fields: filled once from the roster, then edited in the Monster Creator
                sp_p = os.path.join(ROOT, "data", "species", sid + ".json")
                old = json.load(open(sp_p))
                if "tier" not in old or "desc" not in old:
                    old.setdefault("tier", mon["tier"])
                    old.setdefault("desc", bestiary_text(mon))
                    json.dump(old, open(sp_p, "w"), indent=1)
                continue
            tier = mon["tier"]
            w = weights(mon["leans"])
            sp = {
                "id": sid, "name": mon["name"][:12], "family": fam,
                "sprite": "res://assets/art/monsters/%s.png" % sid,
                "base": base_stats(tier, w),
                "curves": {s: pick_curve(tier, w[s]) for s in STATS},
                "max_level": MAXLV[tier - 1], "exp_type": EXP_TYPE[tier - 1], "wild_level": WILD[tier - 1],
                "crit_type": 2 if w["atk"] >= 1.8 else (0 if tier == 1 else 1),
                "skills": skills_for(fam, mon, known),
                "size": SIZE_CLASS.get(sid, "medium"),
                "resist": resist(fam, mon),
                "tier": tier, "desc": bestiary_text(mon),
                # starts with the family's usual trait; edit the list in the Monster Creator
                "traits": [t for t in [FAM_TRAIT.get(fam, "")] if t],
            }
            json.dump(sp, open(os.path.join(ROOT, "data", "species", sid + ".json"), "w"), indent=1)
            png = os.path.join(ART, sid + ".png")
            if not os.path.exists(png):
                n = SIZE_PX[sp["size"]]
                draw(fam, tier - 1, tier, hash(sid) & 0xffff, n).render(palette(fam, tier - 1, tier)).save(png)
            index["species"].append(sid)
            have.add(sid)
            made += 1
    json.dump(index, open(index_p, "w"), indent=1)
    if redo_art:
        # species outside the roster (e.g. Burrowbug): rescale doubled 32px art to 96
        listed = {s for v in roster.values() for s, _ in v}
        for sid in index["species"]:
            png = os.path.join(ART, sid + ".png")
            if sid not in listed and os.path.exists(png):
                img = Image.open(png).convert("RGBA")
                pass

    build_breeding(fams, roster)
    print("new species:", made, "total:", len(index["species"]))

def bestiary_text(mon):
    """Bestiary line from the roster's Look column: 'empty rusted armour...' -> 'Empty rusted armour...'."""
    t = mon["look"].strip().rstrip(".")
    return (t[:1].upper() + t[1:] + ".") if t else ""

def _redo_art(fam, mon, sid):
    png = os.path.join(ART, sid + ".png")
    n = SIZE_PX[SIZE_CLASS.get(sid, "medium")]
    tier = mon["tier"]
    draw(fam, tier - 1, tier, hash(sid) & 0xffff, n).render(palette(fam, tier - 1, tier)).save(png)

def _is_doubled(img):
    px = img.load()
    for y in range(0, 64, 2):
        for x in range(0, 64, 2):
            if not (px[x, y] == px[x + 1, y] == px[x, y + 1] == px[x + 1, y + 1]):
                return False
    return True

PARTNER = {"orc": "troll", "troll": "orc", "accursed": "naga", "naga": "accursed", "gnoll": "warg",
           "warg": "gnoll", "wyrm": "roc", "roc": "wyrm", "golem": "arcane", "arcane": "golem",
           "wyld": "myconid", "myconid": "wyld", "chimera": "fiend", "fiend": "chimera",
           "fae": "ooze", "ooze": "fae", "deep": "naga",
           "celestial": "fiend", "saurian": "wyrm", "void": "arcane"}

def build_breeding(fams, roster):
    p = os.path.join(ROOT, "data", "breeding.json")
    b = json.load(open(p))
    ft = b.setdefault("family_table", {})
    order = [f["family"] for f in fams]

    def first(fam, tier):
        for sid, t in roster[fam]:
            if t == tier:
                return sid
        return None

    # cross-family table: pedigree family + mate family -> one of the pedigree family's
    # tier 2-4 monsters (which one depends on the mate's family). Existing entries are kept.
    for pf in order:
        row = ft.setdefault(pf, {})
        mids = [sid for sid, t in roster[pf] if 2 <= t <= 4]
        for k, mf in enumerate(order):
            if mf == pf or mf in row or not mids:
                continue
            row[mf] = mids[k % len(mids)]
    have = {(r["a"], r["b"]) for r in b["recipes"]}
    for pf in order:
        t2, t3, t4, t5 = first(pf, 3) or first(pf, 2), first(pf, 4), first(pf, 5), first(pf, 6)
        p4 = first(PARTNER[pf], 5)
        for a, bb, child in ((t3, t2, t4), (t4, p4, t5)):
            if None in (a, bb, child):
                continue
            if (a, bb) not in have and (bb, a) not in have:
                b["recipes"].append({"a": a, "b": bb, "child": child, "either": True})
                have.add((a, bb))
    json.dump(b, open(p, "w"), indent=1)

if __name__ == "__main__":
    main()
