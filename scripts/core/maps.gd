## Maps (from the old map_editor.py: VISUAL + LOGIC layers, entities, screen guide).
## data/maps/<id>.json = {
##   id, name, tileset, w, h,
##   ground: [w*h tile index], deco: [w*h tile index or -1], logic: [w*h 0 auto|1 block|2 open],
##   entities: [{type: npc|warp|sign|spawn|chest|monster, x, y, ...}],
##   encounters: {rate (0-100 % per step on encounter tiles, or every tile if everywhere), min, max,
##                lv: [lo, hi], pool: {species: weight}, everywhere?}
## }
## Walking: a cell is blocked if logic==1, or (logic==0 and its ground/deco tile is solid or water),
## or an npc/sign/chest/monster stands there. logic==2 forces walkable.
extends RefCounted

const SCREEN_W := 10        # tiles per screen (320 / 32)
const SCREEN_H := 9         # map view is 320x288
const ENTITY_TYPES := ["npc", "warp", "sign", "spawn", "chest", "monster"]
const NPC_ROLES := ["talk", "healer", "shop", "farm", "breeder", "boss"]
const FACING := ["down", "up", "left", "right"]
const DIRS := {"up": Vector2i(0, -1), "down": Vector2i(0, 1), "left": Vector2i(-1, 0), "right": Vector2i(1, 0)}

static func new_map(id: String, name: String, tileset: String, w: int = SCREEN_W, h: int = SCREEN_H, fill: int = 0) -> Dictionary:
	var n := w * h
	var g := []
	var d := []
	var l := []
	g.resize(n)
	d.resize(n)
	l.resize(n)
	g.fill(fill)
	d.fill(-1)
	l.fill(0)
	return {"id": id, "name": name, "tileset": tileset, "w": w, "h": h, "ground": g, "deco": d, "logic": l,
		"entities": [], "encounters": {"rate": 0, "min": 1, "max": 3, "lv": [1, 5], "pool": {}}}

static func idx(m: Dictionary, x: int, y: int) -> int:
	return y * int(m["w"]) + x

static func inside(m: Dictionary, x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < int(m["w"]) and y < int(m["h"])

static func get_cell(m: Dictionary, layer: String, x: int, y: int) -> int:
	if not inside(m, x, y):
		return -1
	return int(m[layer][idx(m, x, y)])

static func set_cell(m: Dictionary, layer: String, x: int, y: int, v: int) -> void:
	if inside(m, x, y):
		m[layer][idx(m, x, y)] = v

static func rect_fill(m: Dictionary, layer: String, a: Vector2i, b: Vector2i, v: int) -> void:
	for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
			set_cell(m, layer, x, y, v)

static func flood_fill(m: Dictionary, layer: String, start: Vector2i, v: int) -> int:
	if not inside(m, start.x, start.y):
		return 0
	var target := get_cell(m, layer, start.x, start.y)
	if target == v:
		return 0
	var n := 0
	var stack := [start]
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if not inside(m, p.x, p.y) or get_cell(m, layer, p.x, p.y) != target:
			continue
		set_cell(m, layer, p.x, p.y, v)
		n += 1
		for d in DIRS.values():
			stack.append(p + d)
	return n

## Resize keeping the top-left content; new cells get `fill`.
static func resize(m: Dictionary, w: int, h: int, fill: int = 0) -> void:
	var ow := int(m["w"])
	var oh := int(m["h"])
	for layer in ["ground", "deco", "logic"]:
		var dflt: int = fill if layer == "ground" else (-1 if layer == "deco" else 0)
		var out := []
		out.resize(w * h)
		for y in h:
			for x in w:
				out[y * w + x] = m[layer][y * ow + x] if x < ow and y < oh else dflt
		m[layer] = out
	m["w"] = w
	m["h"] = h
	m["entities"] = m["entities"].filter(func(e): return int(e["x"]) < w and int(e["y"]) < h)

static func entity_at(m: Dictionary, x: int, y: int) -> int:
	for i in m["entities"].size():
		var e: Dictionary = m["entities"][i]
		if int(e["x"]) == x and int(e["y"]) == y:
			return i
	return -1

static func spawn(m: Dictionary) -> Vector2i:
	for e in m["entities"]:
		if e["type"] == "spawn":
			return Vector2i(int(e["x"]), int(e["y"]))
	# fall back to the first open cell
	return Vector2i(int(m["w"]) / 2, int(m["h"]) / 2)

static func tile_flags(ts: Dictionary, tile: int) -> Dictionary:
	if tile < 0 or ts.is_empty() or tile >= ts["tiles"].size():
		return {}
	return ts["tiles"][tile].get("flags", {})

static func has_flag(m: Dictionary, ts: Dictionary, x: int, y: int, flag: String) -> bool:
	return tile_flags(ts, get_cell(m, "ground", x, y)).get(flag, false) \
		or tile_flags(ts, get_cell(m, "deco", x, y)).get(flag, false)

## Can the player step from `from` in direction `dir`? Returns {ok, to, jump}.
static func step(m: Dictionary, ts: Dictionary, from: Vector2i, dir: String, can_swim: bool = false) -> Dictionary:
	var to: Vector2i = from + DIRS[dir]
	if not inside(m, to.x, to.y):
		return {"ok": false, "to": from, "jump": false}
	# ledges: walk onto them only going down, and hop over to the cell below
	if has_flag(m, ts, to.x, to.y, "ledge") and get_cell(m, "logic", to.x, to.y) != 2:
		if dir != "down":
			return {"ok": false, "to": from, "jump": false}
		var land: Vector2i = to + Vector2i(0, 1)
		if blocked(m, ts, land.x, land.y, can_swim):
			return {"ok": false, "to": from, "jump": false}
		return {"ok": true, "to": land, "jump": true}
	if blocked(m, ts, to.x, to.y, can_swim):
		return {"ok": false, "to": from, "jump": false}
	return {"ok": true, "to": to, "jump": false}

static func blocked(m: Dictionary, ts: Dictionary, x: int, y: int, can_swim: bool = false) -> bool:
	if not inside(m, x, y):
		return true
	var lg := get_cell(m, "logic", x, y)
	if lg == 1:
		return true
	var e := entity_at(m, x, y)
	if e >= 0 and m["entities"][e]["type"] in ["npc", "sign", "chest", "monster"]:
		return true
	if lg == 2:
		return false
	if has_flag(m, ts, x, y, "solid"):
		return true
	if has_flag(m, ts, x, y, "water") and not can_swim:
		return true
	return false

## What's in front of the player for the A button (talk across counters too).
static func facing_entity(m: Dictionary, ts: Dictionary, pos: Vector2i, dir: String) -> int:
	var f: Vector2i = pos + DIRS[dir]
	var e := entity_at(m, f.x, f.y)
	if e >= 0:
		return e
	if has_flag(m, ts, f.x, f.y, "counter"):
		var f2: Vector2i = f + DIRS[dir]
		return entity_at(m, f2.x, f2.y)
	return -1

## Rolls a wild encounter after a step. Returns [] or [{species, level}...].
static func roll_encounter(m: Dictionary, ts: Dictionary, pos: Vector2i, rng) -> Array:
	var enc: Dictionary = m.get("encounters", {})
	var pool: Dictionary = enc.get("pool", {})
	if pool.is_empty() or int(enc.get("rate", 0)) <= 0:
		return []
	if not enc.get("everywhere", false) and not has_flag(m, ts, pos.x, pos.y, "encounter"):
		return []
	if rng.rand(100) >= int(enc["rate"]):
		return []
	var total := 0
	for k in pool:
		total += int(pool[k])
	var lo := int(enc.get("min", 1))
	var hi := maxi(lo, int(enc.get("max", 3)))
	var lv: Array = enc.get("lv", [1, 5])
	var out := []
	for i in lo + rng.rand(hi - lo + 1):
		var r: int = rng.rand(maxi(1, total))
		for k in pool:
			r -= int(pool[k])
			if r < 0:
				out.append({"species": k, "level": int(lv[0]) + rng.rand(maxi(1, int(lv[1]) - int(lv[0]) + 1))})
				break
	return out

static func validate(m: Dictionary, db) -> Array:
	var out := []
	var nm: String = m.get("name", m.get("id", "?"))
	var n := int(m["w"]) * int(m["h"])
	for layer in ["ground", "deco", "logic"]:
		if m.get(layer, []).size() != n:
			out.append("Map %s: %s layer has the wrong size." % [nm, layer])
	if not db.tilesets.has(m.get("tileset", "")):
		out.append("Map %s uses a missing tileset '%s'." % [nm, m.get("tileset", "")])
	else:
		var nt: int = db.tilesets[m["tileset"]]["tiles"].size()
		for layer in ["ground", "deco"]:
			for v in m.get(layer, []):
				if int(v) >= nt:
					out.append("Map %s: %s uses tile %d, the tileset has %d." % [nm, layer, int(v), nt])
					break
	var spawns := 0
	for e in m.get("entities", []):
		if not e.get("type", "") in ENTITY_TYPES:
			out.append("Map %s: unknown entity type '%s'." % [nm, e.get("type", "")])
			continue
		if not inside(m, int(e["x"]), int(e["y"])):
			out.append("Map %s: a %s is outside the map." % [nm, e["type"]])
		match e["type"]:
			"spawn":
				spawns += 1
			"warp":
				var to: String = e.get("to", "")
				if e.has("gate"):
					if not db.gates.has(e["gate"]):
						out.append("Map %s: warp at %d,%d leads to missing gate '%s'." % [nm, int(e["x"]), int(e["y"]), e["gate"]])
				elif to != "" and to != m["id"] and not db.maps.has(to):
					out.append("Map %s: warp at %d,%d goes to missing map '%s'." % [nm, int(e["x"]), int(e["y"]), to])
			"monster":
				if not db.species.has(e.get("species", "")):
					out.append("Map %s: monster at %d,%d is not a real monster." % [nm, int(e["x"]), int(e["y"])])
			"chest":
				if e.get("item", "") != "" and not db.items.has(e["item"]):
					out.append("Map %s: chest at %d,%d holds unknown item '%s'." % [nm, int(e["x"]), int(e["y"]), e["item"]])
	if spawns > 1:
		out.append("Map %s has %d player starts (max 1)." % [nm, spawns])
	for sid in m.get("encounters", {}).get("pool", {}):
		if not db.species.has(sid):
			out.append("Map %s: encounter pool has unknown monster '%s'." % [nm, sid])
	return out
