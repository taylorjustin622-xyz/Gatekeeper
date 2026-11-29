## Loads all JSON game data. Used by the Data autoload and directly by tests.
extends RefCounted

const E = preload("res://scripts/core/effects.gd")
const Battler = preload("res://scripts/core/battler.gd")
const RESERVED := ["attack", "defend", "run", "item"]

var species: Dictionary = {}
var skills: Dictionary = {}
var items: Dictionary = {}
var anims: Dictionary = {}
var curves: Dictionary = {}       # id -> {id, name, data[100]}
var breeding: Dictionary = {}     # {recipes: [...], family_table: {...}}
var tilesets: Dictionary = {}     # id -> tileset (see core/tiles.gd)
var maps: Dictionary = {}         # id -> map (see core/maps.gd)
var gates: Dictionary = {}        # id -> gate preset (see core/gates.gd)
var traits: Dictionary = {}       # id -> trait (data/traits.json; kinds in "trait_kinds")
var trait_kinds: Dictionary = {}  # kind -> what it does
var family_traits: Dictionary = {}  # family -> suggested trait for new monsters of that family

func load_all(root: String = "res://data") -> void:
	var index = _read(root + "/index.json")
	for id in index.get("species", []):
		var s = _read("%s/species/%s.json" % [root, id])
		if s:
			s["wild_level"] = s.get("wild_level", 3)
			species[id] = s
	for sk in _read(root + "/skills.json").get("skills", []):
		skills[sk["id"]] = sk
	for it in _read(root + "/items.json").get("items", []):
		items[it["id"]] = it
	if FileAccess.file_exists(root + "/curves.json"):
		for c in _read(root + "/curves.json").get("curves", []):
			curves[c["id"]] = c
	Battler.curve_table = curves
	if FileAccess.file_exists(root + "/breeding.json"):
		breeding = _read(root + "/breeding.json")
	if FileAccess.file_exists(root + "/anims.json"):
		for an in _read(root + "/anims.json").get("anims", []):
			anims[an["id"]] = an
	tilesets = _read_dir(root + "/tilesets")
	maps = _read_dir(root + "/maps")
	if FileAccess.file_exists(root + "/gates.json"):
		for g in _read(root + "/gates.json").get("gates", []):
			gates[g["id"]] = g
	if FileAccess.file_exists(root + "/traits.json"):
		var td = _read(root + "/traits.json")
		trait_kinds = td.get("kinds", {})
		family_traits = td.get("family", {})
		for t in td.get("traits", []):
			traits[t["id"]] = t

## A species' traits in battle order (its "traits" list, up to 3).
## Old data without a list: the family's suggested trait, then the single "trait".
func traits_for(species_id: String) -> Array:
	var sp: Dictionary = species.get(species_id, {})
	var out := []
	for tid in trait_ids_for(sp):
		if traits.has(tid):
			out.append(traits[tid])
	return out

static func _dedupe(a: Array) -> Array:
	var out := []
	for x in a:
		if String(x) != "" and not x in out:
			out.append(String(x))
	return out

func trait_ids_for(sp: Dictionary) -> Array:
	if sp.has("traits"):
		return _dedupe(sp["traits"])
	return _dedupe([family_traits.get(sp.get("family", ""), ""), sp.get("trait", "")])

## A copy that shares every table, for "what if" checks before saving: a tool swaps in its
## own unsaved table (e.g. skills) and runs validate() on the whole game's data.
func clone_refs():
	var d = get_script().new()
	d.species = species
	d.skills = skills
	d.items = items
	d.anims = anims
	d.curves = curves
	d.breeding = breeding
	d.tilesets = tilesets
	d.maps = maps
	d.gates = gates
	d.traits = traits
	d.trait_kinds = trait_kinds
	d.family_traits = family_traits
	return d

## Every <id>.json in a folder, keyed by id (file name).
func _read_dir(dir: String) -> Dictionary:
	var out := {}
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var names := Array(DirAccess.get_files_at(dir))
	names.sort()
	for fn in names:
		if fn.ends_with(".json"):
			var d := _read(dir + "/" + fn)
			if not d.is_empty():
				d["id"] = fn.get_basename()
				out[d["id"]] = d
	return out

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Data: cannot open " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Data: bad JSON in " + path)
		return {}
	return parsed

## Checks every reference and rule; returns a list of readable problems (empty = all good).
## The Studio runs this on save, so broken data never reaches the game.
func validate() -> Array:
	var out := []
	var names := {}
	for id in skills:
		var sk: Dictionary = skills[id]
		var nm := String(sk.get("name", ""))
		if nm.strip_edges() == "":
			out.append("Move %s has no name." % id)
		if id.to_lower() in RESERVED or nm.to_lower() in RESERVED:
			out.append("Move %s uses a reserved name (Attack/Defend are built in)." % nm)
		if names.has(nm.to_lower()):
			out.append("Two moves are named %s." % nm)
		names[nm.to_lower()] = true
		if not String(sk.get("type", "")) in E.TYPES:
			out.append("Move %s has an unknown type '%s'." % [nm, sk.get("type", "")])
		if not String(sk.get("target", "")) in E.TARGETS:
			out.append("Move %s has an unknown target '%s'." % [nm, sk.get("target", "")])
		var up: Dictionary = sk.get("upgrade", {})
		if not up.is_empty():
			if not String(up.get("to", "")) in skills or String(up.get("to", "")) == String(sk.get("id", "")):
				out.append("Move %s grows into a missing move '%s'." % [nm, up.get("to", "")])
			elif int(up.get("level", 0)) < 2:
				out.append("Move %s needs a level of 2 or more to grow." % nm)
		if not String(sk.get("element", "none")) in E.ELEMENTS:
			out.append("Move %s has an unknown element '%s'." % [nm, sk.get("element", "")])
		if sk.get("anim", "") != "" and not anims.has(sk["anim"]):
			out.append("Move %s points at a missing animation '%s'." % [nm, sk["anim"]])
		for e in sk.get("effects", []):
			var eid := String(e.get("id", ""))
			if E.info(eid).is_empty():
				out.append("Move %s has an unknown effect '%s'." % [nm, eid])
			elif eid == "slayer" and not String(e.get("value", "")) in E.FAMILIES:
				out.append("Move %s: slayer needs a family, not '%s'." % [nm, e.get("value", "")])
			elif eid == "cure" and not String(e.get("value", "")) in E.AILMENTS:
				out.append("Move %s: cure needs an ailment, not '%s'." % [nm, e.get("value", "")])
	for id in species:
		var sp: Dictionary = species[id]
		var nm := String(sp.get("name", id))
		if not FileAccess.file_exists(String(sp.get("sprite", ""))) and not ResourceLoader.exists(String(sp.get("sprite", ""))):
			out.append("Monster %s is missing its sprite." % nm)
		if not String(sp.get("family", "")) in E.FAMILIES:
			out.append("Monster %s has an unknown family '%s'." % [nm, sp.get("family", "")])
		for st in sp.get("curves", {}):
			if not curves.has(sp["curves"][st]):
				out.append("Monster %s uses a missing curve '%s' for %s." % [nm, sp["curves"][st], st])
		if not String(sp.get("size", "medium")) in ["small", "medium", "large"]:
			out.append("Monster %s has an unknown body size '%s'." % [nm, sp.get("size", "")])
		for tid in trait_ids_for(sp):
			if not traits.has(tid):
				out.append("Monster %s has an unknown trait '%s'." % [nm, tid])
		if trait_ids_for(sp).size() > E.MAX_TRAITS:
			out.append("Monster %s has more than %d traits." % [nm, E.MAX_TRAITS])
		for pair in sp.get("learns", []):
			if typeof(pair) != TYPE_ARRAY or pair.size() != 2 or not skills.has(String(pair[1])):
				out.append("Monster %s learns a missing move '%s'." % [nm, str(pair)])
			elif int(pair[0]) < 2 or int(pair[0]) > int(sp.get("max_level", 99)):
				out.append("Monster %s learns %s at an impossible level %s." % [nm, pair[1], pair[0]])
		for sid in sp.get("signature", []):
			if not skills.has(sid):
				out.append("Monster %s has a missing signature move '%s'." % [nm, sid])
			elif not sid in sp.get("skills", []) and not sp.get("learns", []).any(func(p): return typeof(p) == TYPE_ARRAY and p.size() == 2 and String(p[1]) == sid):
				out.append("Monster %s never gets its own signature move '%s'." % [nm, sid])
		var sk_list: Array = sp.get("skills", [])
		if sk_list.size() > 8:
			out.append("Monster %s knows more than 8 moves." % nm)
		for sid in sk_list:
			if String(sid).to_lower() in RESERVED:
				out.append("Monster %s lists '%s' as a move; it is built in." % [nm, sid])
			elif not skills.has(sid):
				out.append("Monster %s knows a missing move '%s'." % [nm, sid])
	for tid in traits:
		var tr: Dictionary = traits[tid]
		if not trait_kinds.is_empty() and not trait_kinds.has(String(tr.get("kind", ""))):
			out.append("Trait %s has an unknown kind '%s'." % [tr.get("name", tid), tr.get("kind", "")])
	for fam in family_traits:
		if not traits.has(String(family_traits[fam])):
			out.append("Family %s uses a missing trait '%s'." % [fam, family_traits[fam]])
	out.append_array(preload("res://scripts/core/breeding.gd").validate(self))
	for id in tilesets:
		out.append_array(preload("res://scripts/core/tiles.gd").validate(tilesets[id]))
	for id in maps:
		out.append_array(preload("res://scripts/core/maps.gd").validate(maps[id], self))
	for id in gates:
		out.append_array(preload("res://scripts/core/gates.gd").validate(gates[id], self))
	return out
