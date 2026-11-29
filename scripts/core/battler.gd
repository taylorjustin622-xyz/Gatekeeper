## One monster, in or out of battle.
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")
const Ind = preload("res://scripts/core/individual.gd")

## Growth curves by id (set by the data loader): {id: {name, data: [100 per-level gains]}}.
static var curve_table: Dictionary = {}

var species_id := ""
var name := ""
var family := ""
var sprite := ""
var level := 1
var xp := 0
var exp_type := 1
var max_level := 40
var crit_type := 1
var wild_level := 3

var max_hp := 1
var hp := 1
var max_mp := 0
var mp := 0
# Base (unbuffed) stats; battle copies live in b_* and reset each battle.
var atk := 1
var def := 1
var agl := 1
var intel := 1
var b_atk := 1
var b_def := 1
var b_agl := 1

var resist: Dictionary = {}
var skills: Array = []
var growth: Dictionary = {}     # old format: average gain per level
var curves: Dictionary = {}     # stat -> curve id

var personality := {"bravery": 128, "prudence": 128, "caring": 128, "motivation": 128}
var wildness := 0
var plus := 0
var gender := "+"         # "+" or "-" (breeding needs one of each)
var is_egg := false
var parents: Array = []
var potential: Dictionary = {"hp": 7, "mp": 7, "atk": 7, "def": 7, "agl": 7, "int": 7}   # 0-15, hidden
var quirk := "balanced"
var build := 0           # -1 small, 0 normal, 1 large (for its kind)
var talent := ""         # rare personal trait id ("" = none)

# Battle-only state
var side := 0          # 0 = player party, 1 = enemies
var slot := 0
var sleep_turns := 0   # 0 = awake, else turns slept so far
var confused := false
var poison := 0        # 0 none, 1 poison, 2 deadly
var charged := false
var guard := ""        # "", "defend", "dodge"
var fp := 10           # friendship points toward joining
var fx: Dictionary = {}  # timed battle effects: ailments, shields, reflects, passives...
var traits: Array = []   # trait dicts (family + own), filled in by the battle engine
var tflags: Dictionary = {}  # once-per-battle trait flags (e.g. undying used)
var hits_taken := 0

static func from_species(sp: Dictionary, lvl: int, rng, wild: bool = false):
	var b = new()
	b.species_id = sp["id"]
	b.name = sp["name"]
	b.family = sp.get("family", "")
	b.sprite = sp.get("sprite", "")
	b.exp_type = int(sp.get("exp_type", 1))
	b.max_level = int(sp.get("max_level", 40))
	b.crit_type = int(sp.get("crit_type", 1))
	b.wild_level = int(sp.get("wild_level", 3))
	b.growth = sp.get("growth", {})
	b.curves = sp.get("curves", {})
	for k in sp.get("resist", {}):
		b.resist[k] = int(sp["resist"][k])
	var base: Dictionary = sp["base"]
	b.max_hp = int(base["hp"])
	b.max_mp = int(base["mp"])
	b.atk = int(base["atk"])
	b.def = int(base["def"])
	b.agl = int(base["agl"])
	b.intel = int(base["int"])
	Ind.roll(b, rng)
	Ind.apply_birth(b)
	for i in range(2, lvl + 1):
		b._grow(rng, i)
	b.level = lvl
	b.gender = "+" if rng.rand(2) == 0 else "-"
	b.xp = F.exp_for_level(lvl, b.exp_type)
	if wild:
		# Wild monsters roll 80-100% of their stats.
		b.max_hp = _roll_pct(b.max_hp, rng)
		b.max_mp = _roll_pct(b.max_mp, rng)
		b.atk = _roll_pct(b.atk, rng)
		b.def = _roll_pct(b.def, rng)
		b.agl = _roll_pct(b.agl, rng)
		b.intel = _roll_pct(b.intel, rng)
		for k in ["bravery", "prudence", "caring"]:
			b.personality[k] = 40 + rng.rand(176)
	b.hp = b.max_hp
	b.mp = b.max_mp
	b.skills = sp.get("skills", []).duplicate()
	b.learn_moves(sp, 0, lvl)
	b.reset_battle_stats()
	return b

static func _roll_pct(v: int, rng) -> int:
	return maxi(1, v * (80 + rng.rand(21)) / 100)

## Stat gains for reaching `to_level`: the stat's curve value, with a little wobble.
func _grow(rng, to_level: int) -> Dictionary:
	var g := {}
	for k in ["hp", "mp", "atk", "def", "agl", "int"]:
		var inc := 0
		var cid: String = curves.get(k, "")
		if cid != "" and curve_table.has(cid):
			var data: Array = curve_table[cid]["data"]
			inc = int(data[to_level]) if to_level < data.size() else 0
			if inc >= 2:
				inc += rng.rand(3) - 1
		else:
			inc = maxi(0, int(growth.get(k, 2)) - 1 + rng.rand(3))
		inc += Ind.level_bonus(self, k, rng)
		g[k] = maxi(0, inc)
	max_hp = mini(999, max_hp + g["hp"])
	max_mp = mini(999, max_mp + g["mp"])
	atk = mini(999, atk + g["atk"])
	def = mini(999, def + g["def"])
	agl = mini(999, agl + g["agl"])
	intel = mini(999, intel + g["int"])
	return g

## Adds EXP; returns the list of levels gained.
func gain_exp(amount: int, rng) -> Array:
	var gained := []
	xp += amount
	while level < max_level and xp >= F.exp_for_level(level + 1, exp_type):
		var g := _grow(rng, level + 1)
		level += 1
		hp = mini(max_hp, hp + g["hp"])
		mp = mini(max_mp, mp + g["mp"])
		gained.append(level)
	return gained

const MAX_MOVES := 12

## Learns the species' level-up moves ("learns": [[level, move id], ...]) for levels in
## (from_lv, to_lv]. Moves it already knows (or knows in a grown form) are skipped; a full
## move list (12) learns nothing. Returns the ids learned.
func learn_moves(sp: Dictionary, from_lv: int, to_lv: int) -> Array:
	var got := []
	for pair in sp.get("learns", []):
		var lv := int(pair[0])
		var id := String(pair[1])
		if lv <= from_lv or lv > to_lv or id in skills or skills.size() >= MAX_MOVES:
			continue
		skills.append(id)
		got.append(id)
	return got

## Moves grow into stronger versions at set levels (move "upgrade": {"to", "level"}).
## Returns [[old name, new name], ...] for every move that changed.
func upgrade_moves(skills_db: Dictionary) -> Array:
	var changed := []
	for i in skills.size():
		var guard := 0
		while guard < 5:
			guard += 1
			var sk: Dictionary = skills_db.get(skills[i], {})
			var up: Dictionary = sk.get("upgrade", {})
			if up.is_empty() or level < int(up.get("level", 999)) or not skills_db.has(String(up.get("to", ""))):
				break
			var to := String(up["to"])
			changed.append([String(sk.get("name", skills[i])), String(skills_db[to].get("name", to))])
			skills[i] = to
	# a move it already knew in its grown form leaves a duplicate: drop it
	var seen := {}
	var out := []
	for s in skills:
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	skills = out
	return changed

func reset_battle_stats() -> void:
	b_atk = atk
	b_def = def
	b_agl = agl
	sleep_turns = 0
	confused = false
	charged = false
	guard = ""
	fp = 10
	fx = {}
	tflags = {}

func alive() -> bool:
	return hp > 0

func res(key: String) -> int:
	return int(resist.get(key, 0))

func take_damage(n: int) -> int:
	var d := clampi(n, 0, hp)
	hp -= d
	if hp <= 0:
		sleep_turns = 0
		confused = false
		poison = 0
		charged = false
	return d

func heal(n: int) -> int:
	if fx.has("heal_block") and hp > 0:
		return 0
	var h := clampi(n, 0, max_hp - hp)
	hp += h
	return h

func to_dict() -> Dictionary:
	return {
		"species": species_id, "name": name, "level": level, "exp": xp, "plus": plus,
		"hp": hp, "max_hp": max_hp, "mp": mp, "max_mp": max_mp,
		"atk": atk, "def": def, "agl": agl, "int": intel,
		"skills": skills, "personality": personality, "wildness": wildness,
		"gender": gender, "is_egg": is_egg, "parents": parents,
		"potential": potential, "quirk": quirk, "build": build, "talent": talent,
	}
