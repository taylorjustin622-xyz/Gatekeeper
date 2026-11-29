## Save / load: turns the run state (the Game autoload) into JSON and back.
## Slot 0 is the autosave; slots 1-3 are the player's. Files live in user://saves/.
## Everything that comes from the monster's species (art, family, curves, resistances) is
## looked up again on load, so data edits made in the Studio reach old saves too.
extends RefCounted

const Ind = preload("res://scripts/core/individual.gd")
const Battler = preload("res://scripts/core/battler.gd")
const Gates = preload("res://scripts/core/gates.gd")

const VERSION := 1
const SLOTS := 4               # 0 = autosave, 1..3 = manual
const DIR := "user://saves"

static var dir_override := ""  # tests point this at a scratch folder

static func save_dir() -> String:
	return dir_override if dir_override != "" else DIR

static func slot_path(i: int) -> String:
	return "%s/slot_%d.json" % [save_dir(), i]

static func slot_name(i: int) -> String:
	return "AUTOSAVE" if i == 0 else "SLOT %d" % i

# --- monsters -----------------------------------------------------------------------------

static func battler_to_dict(b) -> Dictionary:
	return {
		"species": b.species_id, "name": b.name, "level": b.level, "exp": b.xp, "plus": b.plus,
		"hp": b.hp, "max_hp": b.max_hp, "mp": b.mp, "max_mp": b.max_mp,
		"atk": b.atk, "def": b.def, "agl": b.agl, "int": b.intel,
		"skills": b.skills.duplicate(), "personality": b.personality.duplicate(),
		"wildness": b.wildness, "gender": b.gender, "is_egg": b.is_egg,
		"parents": b.parents.duplicate(true), "poison": b.poison,
		"potential": b.potential.duplicate(), "quirk": b.quirk, "build": b.build, "talent": b.talent,
	}

## Returns null if the species no longer exists (deleted in the Studio).
static func battler_from_dict(d: Dictionary, db):
	var sid: String = d.get("species", "")
	if not db.species.has(sid):
		return null
	var sp: Dictionary = db.species[sid]
	var b = Battler.new()
	b.species_id = sid
	b.name = String(d.get("name", sp["name"]))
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
	b.level = clampi(int(d.get("level", 1)), 1, 99)
	b.xp = maxi(0, int(d.get("exp", 0)))
	b.plus = int(d.get("plus", 0))
	b.max_hp = maxi(1, int(d.get("max_hp", 1)))
	b.hp = clampi(int(d.get("hp", b.max_hp)), 0, b.max_hp)
	b.max_mp = maxi(0, int(d.get("max_mp", 0)))
	b.mp = clampi(int(d.get("mp", b.max_mp)), 0, b.max_mp)
	b.atk = int(d.get("atk", 1))
	b.def = int(d.get("def", 1))
	b.agl = int(d.get("agl", 1))
	b.intel = int(d.get("int", 1))
	# moves that were deleted from the game are dropped
	for s in d.get("skills", []):
		if db.skills.has(s):
			b.skills.append(String(s))
	var pers: Dictionary = d.get("personality", {})
	for k in b.personality:
		b.personality[k] = int(pers.get(k, b.personality[k]))
	b.wildness = int(d.get("wildness", 0))
	b.gender = String(d.get("gender", "+"))
	b.is_egg = bool(d.get("is_egg", false))
	b.parents = d.get("parents", [])
	b.poison = clampi(int(d.get("poison", 0)), 0, 2)
	var pot: Dictionary = d.get("potential", {})
	for k in b.potential:
		b.potential[k] = clampi(int(pot.get(k, 7)), 0, 15)
	b.quirk = String(d.get("quirk", "balanced"))
	if not Ind.QUIRKS.has(b.quirk):
		b.quirk = "balanced"
	b.build = clampi(int(d.get("build", 0)), -1, 1)
	b.talent = String(d.get("talent", ""))
	if b.talent != "" and not Ind.TALENTS.has(b.talent):
		b.talent = ""
	b.reset_battle_stats()
	return b

# --- whole run ----------------------------------------------------------------------------

## JSON can't hold Vector2i: store [x, y].
static func _plain(v):
	if v is Vector2i or v is Vector2:
		return [int(v.x), int(v.y)]
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _plain(v[k])
		return o
	if v is Array:
		return v.map(func(x): return _plain(x))
	return v

static func _vec(v) -> Vector2i:
	if v is Vector2i:
		return v
	if v is Array and v.size() >= 2:
		return Vector2i(int(v[0]), int(v[1]))
	return Vector2i.ZERO

static func snapshot(game, db) -> Dictionary:
	var walk: Dictionary = game.walk.duplicate(true)
	for k in ["from_studio", "wiped"]:
		walk.erase(k)
	var lead := ""
	if not game.party.is_empty():
		lead = game.party[0].species_id
	var mname := ""
	if db.maps.has(walk.get("map", "")):
		mname = db.maps[walk["map"]].get("name", "")
	return {
		"version": VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"play_time": int(game.play_time),
		"summary": {"map": mname, "lead": lead,
			"levels": game.party.map(func(b): return b.level),
			"party": game.party.map(func(b): return b.species_id),
			"owned": game.owned_species.size()},
		"party": game.party.map(func(b): return battler_to_dict(b)),
		"farm": game.farm.map(func(b): return battler_to_dict(b)),
		"inventory": game.inventory.duplicate(),
		"gold": game.gold,
		"owned": game.owned_species.keys(),
		"seen": game.seen_species.keys(),
		"walk": _plain(walk),
		"flags": game.flags.duplicate(true),
	}

## Puts a snapshot back into the Game autoload. Returns a list of warnings (dropped monsters,
## missing maps) - never fails outright, so an old save always opens.
static func apply(game, d: Dictionary, db) -> Array:
	var warn := []
	game.party = []
	game.farm = []
	for key in ["party", "farm"]:
		for md in d.get(key, []):
			var b = battler_from_dict(md, db)
			if b == null:
				warn.append("%s is no longer in the game and was left out." % md.get("name", "A monster"))
				continue
			game.get(key).append(b)
	while game.party.size() > 3:
		game.farm.append(game.party.pop_back())
	if game.party.is_empty() and not game.farm.is_empty():
		game.party.append(game.farm.pop_front())
	game.inventory = {}
	var inv: Dictionary = d.get("inventory", {})
	for k in inv:
		if db.items.has(k) and int(inv[k]) > 0:
			game.inventory[k] = int(inv[k])
	game.gold = maxi(0, int(d.get("gold", 0)))
	game.owned_species = {}
	for s in d.get("owned", []):
		game.owned_species[s] = true
	game.seen_species = {}
	for s in d.get("seen", []):
		game.seen_species[s] = true
	for b in game.party + game.farm:
		game.owned_species[b.species_id] = true
	game.play_time = float(d.get("play_time", 0))
	game.flags = d.get("flags", {})
	var w: Dictionary = d.get("walk", {})
	if w.has("pos"):
		w["pos"] = _vec(w["pos"])
	if w.has("gate") and w["gate"] is Dictionary and w["gate"].has("return"):
		w["gate"]["return"]["pos"] = _vec(w["gate"]["return"].get("pos", [0, 0]))
	for k in ["opened", "beaten"]:
		if not w.has(k) or not w[k] is Dictionary:
			w[k] = {}
	# inside a gate: floors are generated from the saved seed, so build the floor again
	var mid: String = w.get("map", "")
	if mid.begins_with("gate_") and not db.maps.has(mid):
		var g: Dictionary = w.get("gate", {})
		var fl := int(mid.get_slice("_", mid.get_slice_count("_") - 1))
		if db.gates.has(g.get("id", "")):
			var fm: Dictionary = Gates.generate(db.gates[g["id"]], fl, int(g.get("seed", 0)))
			db.maps[fm["id"]] = fm
	if not db.maps.has(w.get("map", "")):
		if w.has("map"):
			warn.append("The saved map is gone; you start at the first map.")
		w.erase("pos")
		w.erase("gate")
		w["map"] = db.maps.keys()[0] if not db.maps.is_empty() else ""
	game.walk = w
	return warn

# --- files --------------------------------------------------------------------------------

static func write_slot(i: int, game, db) -> bool:
	DirAccess.make_dir_recursive_absolute(save_dir())
	var data := snapshot(game, db)
	var tmp := slot_path(i) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, " "))
	f.close()
	# write-then-rename, so a crash mid-save never ruins the old file
	if FileAccess.file_exists(slot_path(i)):
		DirAccess.remove_absolute(slot_path(i))
	return DirAccess.rename_absolute(tmp, slot_path(i)) == OK

static func read_slot(i: int) -> Dictionary:
	if not FileAccess.file_exists(slot_path(i)):
		return {}
	var txt := FileAccess.get_file_as_string(slot_path(i))
	var d = JSON.parse_string(txt)
	if not d is Dictionary or not d.has("version"):
		return {}
	return d

static func load_slot(i: int, game, db) -> Array:
	var d := read_slot(i)
	if d.is_empty():
		return ["That save can't be read."]
	return apply(game, d, db)

static func delete_slot(i: int) -> void:
	if FileAccess.file_exists(slot_path(i)):
		DirAccess.remove_absolute(slot_path(i))

static func has_any() -> bool:
	for i in SLOTS:
		if FileAccess.file_exists(slot_path(i)):
			return true
	return false

## The most recently written slot, or -1.
static func latest() -> int:
	var best := -1
	var t := -1
	for i in SLOTS:
		var d := read_slot(i)
		if not d.is_empty() and int(d.get("saved_at", 0)) > t:
			t = int(d.get("saved_at", 0))
			best = i
	return best

static func format_time(sec: int) -> String:
	return "%d:%02d" % [sec / 3600, (sec / 60) % 60]

## One short line per slot for the menus, e.g. "Rootvale  Lv5 5 4  1:02".
## short: lead's level only, and the map name is cut so the play time always shows.
static func describe(i: int, width: int = 99, short: bool = false) -> String:
	var d := read_slot(i)
	if d.is_empty():
		return "- empty -"
	var s: Dictionary = d.get("summary", {})
	var levels: Array = s.get("levels", [])
	var lv := " ".join(levels.map(func(x): return str(int(x))))
	if short:
		lv = str(int(levels[0])) if not levels.is_empty() else "-"
	var tail := " Lv%s %s" % [lv, format_time(int(d.get("play_time", 0)))]
	var mname := String(s.get("map", "?"))
	return (mname.substr(0, maxi(1, width - tail.length())) + tail).substr(0, width)
