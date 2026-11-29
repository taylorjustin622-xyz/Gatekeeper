## Breeding: pedigree (A) + mate (B) -> an Egg that hatches into the child species.
## Data: data/breeding.json
##   recipes:      [{a, b, child, either}]  a/b = species id OR family name ("warg")
##   family_table: {pedigree_family: {mate_family: child species id}}
##   rules:        {min_level, opposite_gender, stat_divisor, max_skills, plus_cap, max_level_per_plus,
##                  signature_pct}  (% chance a parent's signature move passes to another species)
## Priority (first match wins):
##   1. species + species recipe     2. species + family / family + species recipe
##   3. family + family recipe       4. family_table[ped family][mate family]
##   5. default: same species as the pedigree
extends RefCounted

const Ind = preload("res://scripts/core/individual.gd")
const Battler = preload("res://scripts/core/battler.gd")

const DEFAULT_RULES := {"min_level": 10, "opposite_gender": true, "stat_divisor": 4, "max_skills": 8,
	"plus_cap": 99, "max_level_per_plus": 0, "signature_pct": 10}
const STATS := ["hp", "mp", "atk", "def", "agl", "int"]
const RESERVED := ["attack", "defend", "run", "item"]

static func rules(db) -> Dictionary:
	var r := DEFAULT_RULES.duplicate()
	r.merge(db.breeding.get("rules", {}), true)
	return r

static func _is_family(s: String, db) -> bool:
	return not db.species.has(s)

static func _matches(key: String, sp_id: String, fam: String) -> bool:
	return key == sp_id or key == fam

## Which rule fires for this pair. Returns {child, rule, recipe_index}.
static func find_child(db, ped_id: String, mate_id: String) -> Dictionary:
	var ped: Dictionary = db.species.get(ped_id, {})
	var mate: Dictionary = db.species.get(mate_id, {})
	var pf: String = ped.get("family", "")
	var mf: String = mate.get("family", "")
	var recipes: Array = db.breeding.get("recipes", [])
	# tiers: 1 exact, 2 mixed, 3 family+family
	for tier in [1, 2, 3]:
		for i in recipes.size():
			var r: Dictionary = recipes[i]
			var a: String = r.get("a", "")
			var b: String = r.get("b", "")
			var t := (0 if _is_family(a, db) else 1) + (0 if _is_family(b, db) else 1)
			var rt: int = {2: 1, 1: 2, 0: 3}[t]
			if rt != tier:
				continue
			var hit := _matches(a, ped_id, pf) and _matches(b, mate_id, mf)
			if not hit and r.get("either", true):
				hit = _matches(a, mate_id, mf) and _matches(b, ped_id, pf)
			if hit and db.species.has(r.get("child", "")):
				return {"child": r["child"], "rule": ["", "special", "mixed", "family"][tier], "recipe_index": i}
	var ft: Dictionary = db.breeding.get("family_table", {})
	if ft.has(pf) and ft[pf].has(mf) and db.species.has(ft[pf][mf]):
		return {"child": ft[pf][mf], "rule": "table", "recipe_index": -1}
	return {"child": ped_id, "rule": "default", "recipe_index": -1}

## Why a pair can't breed ("" if it can).
static func check_pair(db, ped, mate) -> String:
	var r := rules(db)
	if ped == mate:
		return "A monster can't breed with itself."
	if ped.is_egg or mate.is_egg:
		return "Eggs can't breed."
	if ped.level < int(r["min_level"]) or mate.level < int(r["min_level"]):
		return "Both parents must be level %d or higher." % int(r["min_level"])
	if r["opposite_gender"] and ped.gender == mate.gender:
		return "Parents must be one + and one -."
	return ""

## Build the egg from two parents (does not remove them; the caller does).
static func breed(db, ped, mate, rng):
	var r := rules(db)
	var found := find_child(db, ped.species_id, mate.species_id)
	var sp: Dictionary = db.species[found["child"]]
	var child = Battler.from_species(sp, 1, rng)
	child.plus = mini(int(r["plus_cap"]), maxi(ped.plus, mate.plus) + 1)
	child.max_level = mini(99, child.max_level + child.plus * int(r["max_level_per_plus"]))
	var bonus := parent_bonus(ped, mate, int(r["stat_divisor"]))
	child.max_hp += bonus["hp"]
	child.max_mp += bonus["mp"]
	child.atk += bonus["atk"]
	child.def += bonus["def"]
	child.agl += bonus["agl"]
	child.intel += bonus["int"]
	child.max_hp = mini(child.max_hp, 999)
	child.max_mp = mini(child.max_mp, 999)
	child.atk = mini(child.atk, 999)
	child.def = mini(child.def, 999)
	child.agl = mini(child.agl, 999)
	child.intel = mini(child.intel, 999)
	child.hp = child.max_hp
	child.mp = child.max_mp
	child.skills = inherit_skills(sp.get("skills", []), ped.skills, mate.skills, int(r["max_skills"]),
		db, rng, int(r["signature_pct"]), sp["id"])
	child.gender = "+" if rng.rand(2) == 0 else "-"
	Ind.inherit(child, ped, mate, rng)
	child.is_egg = true
	child.parents = [ped.name, mate.name]
	return child

static func parent_bonus(ped, mate, divisor: int) -> Dictionary:
	var d := maxi(1, divisor)
	return {"hp": (ped.max_hp + mate.max_hp) / d, "mp": (ped.max_mp + mate.max_mp) / d,
		"atk": (ped.atk + mate.atk) / d, "def": (ped.def + mate.def) / d,
		"agl": (ped.agl + mate.agl) / d, "int": (ped.intel + mate.intel) / d}

## Child's own first moves, then pedigree's, then mate's (no duplicates, no basic commands).
## A parent's signature move (a move marked "signature": <species id>) only passes to a
## different species on a sig_pct roll; the child always keeps its own species' signatures.
static func inherit_skills(own: Array, a: Array, b: Array, cap: int, db = null, rng = null,
		sig_pct: int = 10, child_id: String = "") -> Array:
	var out := []
	for src in [own, a, b]:
		for s in src:
			if out.size() >= cap:
				return out
			if s in out or s in RESERVED:
				continue
			if src != own and db != null:
				var owner := String(db.skills.get(s, {}).get("signature", ""))
				if owner != "" and owner != child_id:
					if rng == null or rng.rand(100) >= sig_pct:
						continue
			out.append(s)
	return out

static func hatch(egg) -> void:
	egg.is_egg = false

## Everything a pair could make, for the tester: list of {child, rule}.
static func preview(db, ped_id: String, mate_id: String) -> Dictionary:
	var f := find_child(db, ped_id, mate_id)
	var rev := find_child(db, mate_id, ped_id)
	return {"forward": f, "reverse": rev}

## Every way to make a species: [{a, b, rule}] (recipes + table entries).
static func ways_to_make(db, child_id: String) -> Array:
	var out := []
	for r in db.breeding.get("recipes", []):
		if r.get("child", "") == child_id:
			out.append({"a": r["a"], "b": r["b"], "rule": "recipe"})
	var ft: Dictionary = db.breeding.get("family_table", {})
	for pf in ft:
		for mf in ft[pf]:
			if ft[pf][mf] == child_id:
				out.append({"a": pf, "b": mf, "rule": "table"})
	return out

## Typo / sanity check for the data validator.
static func validate(db) -> Array:
	var out := []
	var fams: Array = preload("res://scripts/core/effects.gd").FAMILIES
	var seen := {}
	var recipes: Array = db.breeding.get("recipes", [])
	for i in recipes.size():
		var r: Dictionary = recipes[i]
		for k in ["a", "b"]:
			var v: String = r.get(k, "")
			if not db.species.has(v) and not v in fams:
				out.append("Recipe %d: '%s' is not a monster or family." % [i + 1, v])
		if not db.species.has(r.get("child", "")):
			out.append("Recipe %d: child '%s' is not a monster." % [i + 1, r.get("child", "")])
		var key := "%s|%s" % [r.get("a", ""), r.get("b", "")]
		if seen.has(key):
			out.append("Recipe %d repeats %s + %s." % [i + 1, r.get("a", ""), r.get("b", "")])
		seen[key] = true
	var ft: Dictionary = db.breeding.get("family_table", {})
	for pf in ft:
		if not pf in fams:
			out.append("Family table: '%s' is not a family." % pf)
		for mf in ft[pf]:
			if not mf in fams:
				out.append("Family table: '%s' is not a family." % mf)
			if not db.species.has(ft[pf][mf]):
				out.append("Family table %s+%s: '%s' is not a monster." % [pf, mf, ft[pf][mf]])
	return out
