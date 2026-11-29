## What makes one monster different from another of its kind:
##   potential  per-stat 0-15, rolled at birth (hidden; the status screen gives a hint).
##              Each level, a stat with potential above 7 may gain +1 more; below 7 may gain 1 less.
##   quirk      a small temperament: one stat a bit higher, one a bit lower (some are Balanced).
##   build      -1 small / 0 / +1 large for its kind: large = more HP/ATK, less AGL, hits harder
##              with weight moves; small the reverse.
##   talent     a rare (10%) personal trait on top of the species' traits.
extends RefCounted

const STATS := ["hp", "mp", "atk", "def", "agl", "int"]
const STAT_NAMES := {"hp": "HP", "mp": "MP", "atk": "ATK", "def": "DEF", "agl": "AGL", "int": "INT"}

## id: [name, stat up, stat down]
const QUIRKS := {
	"balanced": ["Balanced", "", ""],
	"brawny": ["Brawny", "atk", "int"],
	"bookish": ["Bookish", "int", "atk"],
	"nimble": ["Nimble", "agl", "def"],
	"stout": ["Stout", "hp", "agl"],
	"sturdy": ["Sturdy", "def", "agl"],
	"spirited": ["Spirited", "mp", "def"],
	"reckless": ["Reckless", "atk", "def"],
	"wary": ["Wary", "def", "atk"],
	"clever": ["Clever", "int", "hp"],
	"restless": ["Restless", "agl", "hp"],
}
const QUIRK_SHIFT := 5        # potential points a quirk moves up/down
const TALENT_CHANCE := 10     # % at birth
const TALENT_INHERIT := 30    # % a hatchling takes a parent's talent

## Talents are trait entries, so the battle engine already knows how to run them.
const TALENTS := {
	"lucky": {"name": "Lucky", "kind": "keen", "value": 8, "desc": "Born lucky: 8% extra chance of a critical hit."},
	"light_step": {"name": "Light Step", "kind": "evasive", "value": 7, "desc": "Born light on its feet: 7% harder to hit."},
	"quick_wit": {"name": "Quick Wit", "kind": "quick", "value": 256, "desc": "Born alert: tends to act a little sooner."},
	"hardy": {"name": "Hardy", "kind": "regen", "value": 3, "desc": "Born hardy: recovers 3% of its HP every turn."},
	"stubborn": {"name": "Stubborn", "kind": "undying", "desc": "Too stubborn to fall: once per battle, survives a fatal blow with 1 HP."},
	"bloodthirst": {"name": "Bloodthirst", "kind": "leech", "value": 8, "desc": "Drinks 8% of the physical damage it deals as HP."},
	"prickly": {"name": "Prickly", "kind": "thorns", "value": 10, "desc": "Physical attackers take 10% of their damage back."},
	"iron_will": {"name": "Iron Will", "kind": "ward", "value": 35, "list": ["sleep", "confuse", "stun"], "desc": "35% chance to shrug off sleep, confusion and stuns."},
	"deep_well": {"name": "Deep Well", "kind": "mp_regen", "value": 3, "desc": "Recovers 3% of its MP every turn."},
	"grudge": {"name": "Grudge", "kind": "counter", "value": 12, "desc": "12% chance to strike back when hit."},
	"fierce": {"name": "Fierce", "kind": "berserk", "value": 15, "below": 50, "type": "physical", "desc": "Hits 15% harder while below half HP."},
	"thick_skin": {"name": "Thick Skin", "kind": "hide", "value": 8, "type": "physical", "desc": "Takes 8% less physical damage."},
}

static func roll(b, rng) -> void:
	b.potential = {}
	for k in STATS:
		b.potential[k] = rng.rand(16)
	var keys := QUIRKS.keys()
	# Balanced is twice as likely as any single quirk
	var pick: int = rng.rand(keys.size() + 1)
	b.quirk = "balanced" if pick >= keys.size() else String(keys[pick])
	var r: int = rng.rand(10)
	b.build = -1 if r < 2 else (1 if r >= 8 else 0)
	b.talent = ""
	if rng.rand(100) < TALENT_CHANCE:
		var tk := TALENTS.keys()
		b.talent = String(tk[rng.rand(tk.size())])

## Effective growth push for a stat: potential centred on 7, plus the quirk.
static func push(b, stat: String) -> int:
	var p := int(b.potential.get(stat, 7)) - 7
	var q: Array = QUIRKS.get(b.quirk, QUIRKS["balanced"])
	if q[1] == stat:
		p += QUIRK_SHIFT
	elif q[2] == stat:
		p -= QUIRK_SHIFT
	if b.build == 1 and stat in ["hp", "atk"]:
		p += 3
	elif b.build == 1 and stat == "agl":
		p -= 3
	elif b.build == -1 and stat in ["hp", "atk"]:
		p -= 3
	elif b.build == -1 and stat == "agl":
		p += 3
	return p

## Extra gain this level (-1, 0 or +1) for one stat.
static func level_bonus(b, stat: String, rng) -> int:
	var p := push(b, stat)
	if p > 0 and rng.rand(30) < p:
		return 1
	if p < 0 and rng.rand(30) < -p:
		return -1
	return 0

## Birth stats get a nudge too: roughly +/-1 per 4 points of push.
static func apply_birth(b) -> void:
	b.max_hp = maxi(1, b.max_hp + push(b, "hp") / 4)
	b.max_mp = maxi(0, b.max_mp + push(b, "mp") / 4)
	b.atk = maxi(1, b.atk + push(b, "atk") / 4)
	b.def = maxi(1, b.def + push(b, "def") / 4)
	b.agl = maxi(1, b.agl + push(b, "agl") / 4)
	b.intel = maxi(1, b.intel + push(b, "int") / 4)

## A hatchling: potential averages the parents with some spread (so good lines breed true),
## talent may pass down, quirk and build are its own.
static func inherit(child, ped, mate, rng) -> void:
	for k in STATS:
		var avg := (int(ped.potential.get(k, 7)) + int(mate.potential.get(k, 7))) / 2
		child.potential[k] = clampi(avg + rng.rand(7) - 2, 0, 15)   # -2..+4: breeding slowly improves
	var tal := []
	for p in [ped, mate]:
		if String(p.talent) != "":
			tal.append(String(p.talent))
	if not tal.is_empty() and rng.rand(100) < TALENT_INHERIT:
		child.talent = String(tal[rng.rand(tal.size())])

static func talent_trait(b) -> Dictionary:
	if String(b.talent) == "" or not TALENTS.has(b.talent):
		return {}
	var t: Dictionary = TALENTS[b.talent].duplicate()
	t["id"] = "talent_" + String(b.talent)
	return t

static func quirk_text(b) -> String:
	var q: Array = QUIRKS.get(b.quirk, QUIRKS["balanced"])
	if q[1] == "":
		return q[0]
	return "%s (+%s -%s)" % [q[0], STAT_NAMES[q[1]], STAT_NAMES[q[2]]]

static func build_text(b) -> String:
	return ["Small", "Normal", "Large"][clampi(int(b.build) + 1, 0, 2)]

## The judge's word for a potential (0-15).
static func grade(p: int) -> String:
	if p >= 14:
		return "Superb"
	if p >= 11:
		return "Great"
	if p >= 7:
		return "Good"
	if p >= 4:
		return "Fair"
	return "Weak"

## The single best stat by potential, for a one-line hint.
static func best_stat(b) -> String:
	var best := "hp"
	for k in STATS:
		if int(b.potential.get(k, 0)) > int(b.potential.get(best, 0)):
			best = k
	return best
