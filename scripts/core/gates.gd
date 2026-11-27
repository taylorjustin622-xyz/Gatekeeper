## Gates: generated dungeons (from the old dungeon_gen presets + dungeon_chunk_editor).
## data/gates.json = {gates: [preset...]}, preset = {
##   id, name, tileset, floors, cols, rows (screens per floor, each 10x9 tiles),
##   base_level, growth (levels per floor), rate, min, max,
##   pool: [{species, weight, from, to}],          # floors where it appears
##   tiles: {floor, wall, stairs, gate, void, pillar}, # tile indices in the tileset
##   boss: {species, bonus (levels above the last floor), text},
##   chunks: [{name, rows: [9 strings x 10 chars]}]  # W wall . floor P pillar X void
## }
## A floor: screens joined by a random spanning tree (+ a few loops). Each screen uses a
## hand-made chunk whose exits match exactly, or a procedural room. Start screen is random;
## stairs (or the boss + return gate on the last floor) go in the farthest screen.
extends RefCounted

const M = preload("res://scripts/core/maps.gd")
const Rng = preload("res://scripts/core/rng.gd")

const CW := 10      # chunk = one screen
const CH := 9
const DOOR_X := [4, 5]       # N/S openings
const DOOR_Y := [4]          # E/W opening
const SIDES := {"N": Vector2i(0, -1), "S": Vector2i(0, 1), "E": Vector2i(1, 0), "W": Vector2i(-1, 0)}
const OPP := {"N": "S", "S": "N", "E": "W", "W": "E"}
const CHUNK_CHARS := {"W": "wall", ".": "floor", "P": "pillar", "X": "void"}

static func new_preset(id: String, name: String) -> Dictionary:
	return {"id": id, "name": name, "tileset": "cave", "floors": 3, "cols": 3, "rows": 3,
		"base_level": 3, "growth": 2, "rate": 10, "min": 1, "max": 3, "pool": [],
		"tiles": {"floor": 0, "wall": 1, "stairs": 2, "gate": 3, "void": 4, "pillar": 5},
		"boss": {"species": "", "bonus": 2, "text": "You dare enter my gate?"}, "chunks": []}

static func blank_chunk(name: String = "room") -> Dictionary:
	var rows := []
	for y in CH:
		var r := ""
		for x in CW:
			r += "W" if x == 0 or y == 0 or x == CW - 1 or y == CH - 1 else "."
		rows.append(r)
	return {"name": name, "rows": rows}

## Which sides of a chunk are open (floor at the door cells on that edge).
static func chunk_exits(c: Dictionary) -> String:
	var rows: Array = c["rows"]
	var out := ""
	if rows[0][DOOR_X[0]] != "W" and rows[0][DOOR_X[0]] != "X":
		out += "N"
	if rows[CH - 1][DOOR_X[0]] != "W" and rows[CH - 1][DOOR_X[0]] != "X":
		out += "S"
	if rows[DOOR_Y[0]][CW - 1] != "W" and rows[DOOR_Y[0]][CW - 1] != "X":
		out += "E"
	if rows[DOOR_Y[0]][0] != "W" and rows[DOOR_Y[0]][0] != "X":
		out += "W"
	return out

static func _sorted(s: String) -> String:
	var a := []
	for ch in s:
		a.append(ch)
	a.sort()
	return "".join(a)

## Procedural room with openings on the given sides, as chunk rows.
static func proc_chunk(exits: String, rng) -> Array:
	var g := []
	for y in CH:
		var row := []
		row.resize(CW)
		row.fill("W")
		g.append(row)
	# room rectangle inside the border
	var rw: int = 4 + rng.rand(4)          # 4..7 wide
	var rh: int = 3 + rng.rand(4)          # 3..6 tall
	var rx: int = 1 + rng.rand(CW - 2 - rw + 1)
	var ry: int = 1 + rng.rand(CH - 2 - rh + 1)
	for y in range(ry, ry + rh):
		for x in range(rx, rx + rw):
			g[y][x] = "."
	var cx: int = rx + rw / 2
	var cy: int = ry + rh / 2
	# corridors from each opening to the room centre
	for side in exits:
		match side:
			"N":
				for x in DOOR_X:
					for y in range(0, cy + 1):
						g[y][x] = "."
				for x in range(mini(DOOR_X[0], cx), maxi(DOOR_X[1], cx) + 1):
					g[cy][x] = "."
			"S":
				for x in DOOR_X:
					for y in range(cy, CH):
						g[y][x] = "."
				for x in range(mini(DOOR_X[0], cx), maxi(DOOR_X[1], cx) + 1):
					g[cy][x] = "."
			"E":
				for x in range(cx, CW):
					g[DOOR_Y[0]][x] = "."
				for y in range(mini(DOOR_Y[0], cy), maxi(DOOR_Y[0], cy) + 1):
					g[y][cx] = "."
			"W":
				for x in range(0, cx + 1):
					g[DOOR_Y[0]][x] = "."
				for y in range(mini(DOOR_Y[0], cy), maxi(DOOR_Y[0], cy) + 1):
					g[y][cx] = "."
	# a pillar now and then in bigger rooms
	if rw >= 6 and rh >= 5 and rng.rand(3) == 0:
		g[cy][cx] = "P"
		g[cy - 1][cx] = "." if cy - 1 >= ry else g[cy - 1][cx]
	return g.map(func(r): return "".join(r))

## Screen layout: spanning tree over cols x rows via randomized DFS, plus loops.
static func layout(cols: int, rows: int, rng) -> Dictionary:
	var links := {}      # Vector2i -> String of sides
	for y in rows:
		for x in cols:
			links[Vector2i(x, y)] = ""
	var start: Vector2i = Vector2i(rng.rand(cols), rng.rand(rows))
	var seen := {start: true}
	var stack := [start]
	while not stack.is_empty():
		var c: Vector2i = stack[-1]
		var opts := []
		for s in SIDES:
			var n: Vector2i = c + SIDES[s]
			if links.has(n) and not seen.has(n):
				opts.append(s)
		if opts.is_empty():
			stack.pop_back()
			continue
		var s: String = opts[rng.rand(opts.size())]
		var n: Vector2i = c + SIDES[s]
		links[c] += s
		links[n] += OPP[s]
		seen[n] = true
		stack.append(n)
	# extra loops: about one per 4 screens
	for i in (cols * rows) / 4:
		var c: Vector2i = Vector2i(rng.rand(cols), rng.rand(rows))
		var s: String = SIDES.keys()[rng.rand(4)]
		var n: Vector2i = c + SIDES[s]
		if links.has(n) and not s in links[c]:
			links[c] += s
			links[n] += OPP[s]
	# farthest screen from start (BFS over links)
	var dist := {start: 0}
	var q := [start]
	var far := start
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		if dist[c] > dist[far]:
			far = c
		for s in links[c]:
			var n: Vector2i = c + SIDES[s]
			if not dist.has(n):
				dist[n] = dist[c] + 1
				q.append(n)
	return {"links": links, "start": start, "end": far, "dist": dist}

static func floor_level_range(p: Dictionary, floor_n: int) -> Array:
	var lo := int(p["base_level"]) + (floor_n - 1) * int(p["growth"])
	return [lo, lo + maxi(1, int(p["growth"]))]

static func floor_map_id(gate_id: String, floor_n: int) -> String:
	return "gate_%s_%d" % [gate_id, floor_n]

## Builds one floor as a normal map (maps.gd format). Deterministic for (preset, floor, seed).
static func generate(p: Dictionary, floor_n: int, seed_value: int) -> Dictionary:
	var rng = Rng.new(absi(seed_value * 7919 + floor_n * 104729 + hash(p["id"]) % 100000))
	var cols := int(p.get("cols", 3))
	var rows := int(p.get("rows", 3))
	var lay := layout(cols, rows, rng)
	var tiles: Dictionary = p.get("tiles", {})
	var tmap := {"wall": int(tiles.get("wall", 1)), "floor": int(tiles.get("floor", 0)),
		"pillar": int(tiles.get("pillar", tiles.get("wall", 1))), "void": int(tiles.get("void", tiles.get("wall", 1)))}
	var m := M.new_map(floor_map_id(p["id"], floor_n), "%s %dF" % [p["name"], floor_n], p["tileset"],
		cols * CW, rows * CH, tmap["wall"])
	# templates by exit set
	var by_exits := {}
	for c in p.get("chunks", []):
		var k := _sorted(chunk_exits(c))
		if not by_exits.has(k):
			by_exits[k] = []
		by_exits[k].append(c["rows"])
	for cell in lay["links"]:
		var ex := _sorted(lay["links"][cell])
		var rows_s: Array
		if by_exits.has(ex) and rng.rand(4) != 0:     # 3 in 4: use a hand-made room when one fits
			rows_s = by_exits[ex][rng.rand(by_exits[ex].size())]
		else:
			rows_s = proc_chunk(ex, rng)
		for y in CH:
			for x in CW:
				var ch: String = rows_s[y][x]
				M.set_cell(m, "ground", cell.x * CW + x, cell.y * CH + y, tmap[CHUNK_CHARS.get(ch, "floor")])
	# Pick spots only where the player can actually walk: seal off any enclosed pockets
	# (e.g. the middle of a ring of pillars) so nothing is ever placed inside one.
	var start := _open_spot(m, lay["start"], tmap["floor"])
	var walk := _flood(m, start, tmap["floor"])
	for y in int(m["h"]):
		for x in int(m["w"]):
			if M.get_cell(m, "ground", x, y) == tmap["floor"] and not walk.has(Vector2i(x, y)):
				M.set_cell(m, "ground", x, y, tmap["pillar"])
	var end := _open_spot(m, lay["end"], tmap["floor"], start)
	m["entities"].append({"type": "spawn", "x": start.x, "y": start.y})
	var floors := int(p["floors"])
	var lv := floor_level_range(p, floor_n)
	if floor_n == 1:
		# way back out, next to the start
		var back := _neighbour_floor(m, start, tmap["floor"])
		M.set_cell(m, "ground", back.x, back.y, int(tiles.get("gate", 3)))
		m["entities"].append({"type": "warp", "x": back.x, "y": back.y, "gate": p["id"], "floor": 0, "note": "Leave the gate"})
	if floor_n < floors:
		M.set_cell(m, "ground", end.x, end.y, int(tiles.get("stairs", 2)))
		m["entities"].append({"type": "warp", "x": end.x, "y": end.y, "gate": p["id"], "floor": floor_n + 1})
	else:
		M.set_cell(m, "ground", end.x, end.y, int(tiles.get("gate", 3)))
		m["entities"].append({"type": "warp", "x": end.x, "y": end.y, "gate": p["id"], "floor": 0, "note": "The gate is cleared!"})
		var boss: Dictionary = p.get("boss", {})
		if boss.get("species", "") != "":
			# the boss stands guard in front of the return gate
			var guard := _neighbour_floor(m, end, tmap["floor"], start)
			m["entities"].append({"type": "monster", "x": guard.x, "y": guard.y, "species": boss["species"],
				"level": lv[1] + int(boss.get("bonus", 2)), "boss": true, "text": boss.get("text", "")})
	var pool := {}
	for e in p.get("pool", []):
		if floor_n >= int(e.get("from", 1)) and floor_n <= int(e.get("to", 99)):
			pool[e["species"]] = int(pool.get(e["species"], 0)) + int(e.get("weight", 10))
	m["encounters"] = {"rate": int(p.get("rate", 10)), "min": int(p.get("min", 1)), "max": int(p.get("max", 3)),
		"lv": lv, "pool": pool, "everywhere": true}
	return m

## A floor cell near the middle of a screen (spiral search), not `avoid`.
static func _open_spot(m: Dictionary, screen: Vector2i, floor_tile: int, avoid: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	var c := Vector2i(screen.x * CW + CW / 2, screen.y * CH + CH / 2)
	for r in range(0, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := c + Vector2i(dx, dy)
				if p != avoid and M.get_cell(m, "ground", p.x, p.y) == floor_tile and M.entity_at(m, p.x, p.y) < 0:
					return p
	return c

static func _neighbour_floor(m: Dictionary, at: Vector2i, floor_tile: int, avoid: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1)]:
		var p: Vector2i = at + d
		if p != avoid and M.get_cell(m, "ground", p.x, p.y) == floor_tile and M.entity_at(m, p.x, p.y) < 0:
			return p
	return at + Vector2i(0, 1)

static func _flood(m: Dictionary, from: Vector2i, floor_tile: int) -> Dictionary:
	var seen := {from: true}
	var q := [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for d in M.DIRS.values():
			var n: Vector2i = c + d
			if not seen.has(n) and M.get_cell(m, "ground", n.x, n.y) == floor_tile:
				seen[n] = true
				q.append(n)
	return seen

## Every floor cell reachable from the start? (used by tests and the editor preview)
static func reachable(m: Dictionary, ts: Dictionary, from: Vector2i) -> Dictionary:
	var seen := {from: true}
	var q := [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for d in M.DIRS.values():
			var n: Vector2i = c + d
			if seen.has(n) or not M.inside(m, n.x, n.y):
				continue
			var e := M.entity_at(m, n.x, n.y)
			# warps lead on; a monster (boss) can be beaten, so the way past it counts too
			if e >= 0 and m["entities"][e]["type"] in ["warp", "monster"]:
				seen[n] = true
				q.append(n)
				continue
			if not M.blocked(m, ts, n.x, n.y):
				seen[n] = true
				q.append(n)
	return seen

static func validate(p: Dictionary, db) -> Array:
	var out := []
	var nm: String = p.get("name", p.get("id", "?"))
	if not db.tilesets.has(p.get("tileset", "")):
		out.append("Gate %s uses a missing tileset." % nm)
	else:
		var n: int = db.tilesets[p["tileset"]]["tiles"].size()
		for k in p.get("tiles", {}):
			if int(p["tiles"][k]) >= n:
				out.append("Gate %s: '%s' tile %d is not in the tileset." % [nm, k, int(p["tiles"][k])])
	if int(p.get("floors", 0)) < 1:
		out.append("Gate %s needs at least 1 floor." % nm)
	for e in p.get("pool", []):
		if not db.species.has(e.get("species", "")):
			out.append("Gate %s: pool has unknown monster '%s'." % [nm, e.get("species", "")])
	var boss: String = p.get("boss", {}).get("species", "")
	if boss != "" and not db.species.has(boss):
		out.append("Gate %s: boss '%s' is not a monster." % [nm, boss])
	for c in p.get("chunks", []):
		var rows: Array = c.get("rows", [])
		if rows.size() != CH or rows.any(func(r): return String(r).length() != CW):
			out.append("Gate %s: chunk '%s' is not 10x9." % [nm, c.get("name", "?")])
		elif chunk_exits(c) == "":
			out.append("Gate %s: chunk '%s' has no exits." % [nm, c.get("name", "?")])
	return out
