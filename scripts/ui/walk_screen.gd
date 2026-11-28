## Walk-test / overworld. Laid out like the battle screen: 160x288 units drawn at 2x.
## Top: 10x9 tiles of map (32px tiles = 16 units). Bottom: D-pad, A, B, MENU.
## Walk on the grid, ledges hop, warps change maps, tall grass rolls wild battles, A talks /
## reads / opens / fights. Keyboard: arrows, Z = A, X = B.
extends Node2D

const T = preload("res://scripts/ui/pixel_text.gd")
const M = preload("res://scripts/core/maps.gd")
const Tiles = preload("res://scripts/core/tiles.gd")
const Battler = preload("res://scripts/core/battler.gd")
const Gates = preload("res://scripts/core/gates.gd")
const FieldMenu = preload("res://scripts/ui/field_menu.gd")

const UNIT := 2
const TILE := 16                 # units per tile (32 screen px)
const VIEW := Vector2(160, 144)
const C0 := Color8(15, 26, 32)
const C1 := Color8(48, 72, 80)
const C2 := Color8(139, 176, 160)
const C3 := Color8(232, 240, 216)
const BTN := {
	"up": Rect2(28, 178, 24, 24), "down": Rect2(28, 226, 24, 24),
	"left": Rect2(4, 202, 24, 24), "right": Rect2(52, 202, 24, 24),
	"a": Rect2(122, 188, 32, 32), "b": Rect2(84, 212, 32, 32),
	"menu": Rect2(108, 262, 48, 18),
}
const STEP_TIME := 0.16

var map: Dictionary = {}
var ts: Dictionary = {}
var tex: Array = []
var above: Dictionary = {}       # tile index -> true if drawn over the player
var pos := Vector2i.ZERO
var face := "down"
var moving := false
var move_t := 0.0
var move_from := Vector2i.ZERO
var jump := false
var held := {}
var text_lines: Array = []       # dialogue box pages
var text_page := 0
var after_text: Callable
var player_tex := {}             # face -> [frame0, frame1]
var npc_tex := {}
var mon_tex := {}
var steps := 0
var anim_step := 0
var flash := 0.0
var pending_battle: Array = []
var menu = FieldMenu.new()
var menu_open := false

func _ready() -> void:
	Game.set_mode("pixel")
	Game.counting = not Game.walk.get("from_studio", false)
	scale = Vector2(UNIT, UNIT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if Game.party.is_empty():
		for id in ["cinderling", "blobbit", "bristlehog"]:
			if Data.db.species.has(id):
				Game.party.append(Battler.from_species(Data.db.species[id], 5, Game.rng))
				Game.owned_species[id] = true
	if not Game.walk.has("map") or not Data.db.maps.has(Game.walk["map"]):
		Game.walk["map"] = Data.db.maps.keys()[0] if not Data.db.maps.is_empty() else ""
	for k in ["opened", "beaten"]:
		if not Game.walk.has(k):
			Game.walk[k] = {}
	player_tex = _make_person(Color8(220, 70, 60), Color8(60, 80, 160))
	npc_tex = _make_person(Color8(90, 150, 90), Color8(150, 110, 70))
	if Game.walk.get("wiped", false):
		Game.walk.erase("wiped")
		Game.walk.erase("pos")
		_load_map(Game.walk["map"], M.spawn(Data.db.maps[Game.walk["map"]]), "down")
		_say("You hurried back to safety. Your monsters recovered.")
	elif Game.walk.has("pos"):
		_load_map(Game.walk["map"], Game.walk["pos"], Game.walk.get("face", "down"))
	else:
		_load_map(Game.walk["map"], M.spawn(Data.db.maps[Game.walk["map"]]), "down")

func _load_map(id: String, at: Vector2i, f: String) -> void:
	map = Data.db.maps[id]
	ts = Data.db.tilesets.get(map["tileset"], {})
	tex = []
	above = {}
	if not ts.is_empty():
		for i in ts["tiles"].size():
			tex.append(ImageTexture.create_from_image(Tiles.tile_image(ts, ts["tiles"][i])))
			if ts["tiles"][i].get("flags", {}).get("above", false):
				above[i] = true
	for e in map["entities"]:
		if e["type"] == "monster" and not mon_tex.has(e.get("species", "")):
			mon_tex[e["species"]] = Data.texture(Data.db.species.get(e["species"], {}).get("sprite", ""))
	pos = at
	face = f
	moving = false
	Game.walk["map"] = id
	_save_pos()
	Game.autosave()
	queue_redraw()

func _save_pos() -> void:
	Game.walk["pos"] = pos
	Game.walk["face"] = face

func _ekey(e: Dictionary) -> String:
	return "%s:%d,%d" % [map["id"], int(e["x"]), int(e["y"])]

## Entities that are gone this session (opened chests stay, beaten monsters vanish).
func _present(e: Dictionary) -> bool:
	return not (e["type"] == "monster" and Game.walk["beaten"].has(_ekey(e)))

# --- placeholder character sprites (16x16, drawn at 32px) ---------------------------------

func _make_person(shirt: Color, pants: Color) -> Dictionary:
	var out := {}
	for f in ["down", "up", "left", "right"]:
		out[f] = []
		for fr in 2:
			var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
			img.fill(Color(0, 0, 0, 0))
			var skin := Color8(248, 208, 168)
			var hair := Color8(70, 45, 30)
			var ink := Color8(24, 20, 28)
			img.fill_rect(Rect2i(4, 1, 8, 7), ink)
			img.fill_rect(Rect2i(5, 2, 6, 5), skin)
			img.fill_rect(Rect2i(5, 1, 6, 2), hair)
			if f == "up":
				img.fill_rect(Rect2i(5, 2, 6, 4), hair)
			elif f == "down":
				img.set_pixel(6, 4, ink)
				img.set_pixel(9, 4, ink)
			else:
				img.set_pixel(5 if f == "left" else 10, 4, ink)
				img.fill_rect(Rect2i(9 if f == "left" else 5, 2, 2, 3), hair)
			img.fill_rect(Rect2i(3, 8, 10, 5), ink)
			img.fill_rect(Rect2i(4, 8, 8, 4), shirt)
			var lx := 1 if fr == 1 else 0
			img.fill_rect(Rect2i(4 + lx, 12, 3, 4), ink)
			img.fill_rect(Rect2i(9 - lx, 12, 3, 4), ink)
			img.fill_rect(Rect2i(5 + lx, 12, 1, 3), pants)
			img.fill_rect(Rect2i(10 - lx, 12, 1, 3), pants)
			out[f].append(ImageTexture.create_from_image(img))
	return out

# --- update -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if flash > 0:
		flash -= delta
		queue_redraw()
		if flash <= 0 and not pending_battle.is_empty():
			Game.pending_foes = pending_battle
			pending_battle = []
			_save_pos()
			Game.goto("res://scenes/battle_test.tscn")
		return
	if moving:
		move_t += delta / STEP_TIME
		if move_t >= 1.0:
			moving = false
			_arrived()
		queue_redraw()
		return
	if text_lines.is_empty() and not menu_open:
		for d in ["up", "down", "left", "right"]:
			if held.has(d):
				_try_move(d)
				break

func _try_move(d: String) -> void:
	face = d
	var r := M.step(map, ts, pos, d)
	if r["ok"]:
		# entities removed this session shouldn't block
		move_from = pos
		pos = r["to"]
		jump = r["jump"]
		moving = true
		move_t = 0.0
		anim_step += 1
	else:
		var f: Vector2i = pos + M.DIRS[d]
		var e := M.entity_at(map, f.x, f.y)
		if e >= 0 and not _present(map["entities"][e]):
			move_from = pos
			pos = f
			moving = true
			move_t = 0.0
			anim_step += 1
	queue_redraw()

func _arrived() -> void:
	steps += 1
	_save_pos()
	var e := M.entity_at(map, pos.x, pos.y)
	if e >= 0 and map["entities"][e]["type"] == "warp" and map["entities"][e].has("gate"):
		_gate_warp(map["entities"][e])
		return
	if e >= 0 and map["entities"][e]["type"] == "warp":
		var w: Dictionary = map["entities"][e]
		var to: String = w.get("to", "")
		if to == "" or not Data.db.maps.has(to):
			_say(w.get("note", "This path doesn't lead anywhere yet."))
			return
		held.clear()
		_load_map(to, Vector2i(int(w.get("tx", 0)), int(w.get("ty", 0))), w.get("face", face))
		return
	if M.has_flag(map, ts, pos.x, pos.y, "damage"):
		for b in Game.party:
			b.hp = maxi(1, b.hp - 1)
	var foes := M.roll_encounter(map, ts, pos, Game.rng)
	if not foes.is_empty():
		held.clear()
		pending_battle = foes
		flash = 0.6

## Gate warps: floor N = go to (or generate) floor N; floor 0 = leave the gate.
func _gate_warp(w: Dictionary) -> void:
	held.clear()
	var gid: String = w["gate"]
	var fl := int(w.get("floor", 1))
	if not Data.db.gates.has(gid):
		_say("This gate is sealed.")
		return
	var p: Dictionary = Data.db.gates[gid]
	var in_gate: bool = Game.walk.get("gate", {}).get("id", "") == gid
	if fl == 0:
		var back: Dictionary = Game.walk.get("gate", {}).get("return", {})
		_clear_gate_maps()
		Game.walk.erase("gate")
		if back.is_empty() or not Data.db.maps.has(back.get("map", "")):
			_load_map(Data.db.maps.keys()[0], M.spawn(Data.db.maps[Data.db.maps.keys()[0]]), "down")
		else:
			_load_map(back["map"], back["pos"], "down")
		if w.has("note"):
			_say(w["note"])
		return
	if not in_gate:
		# entering from outside: remember where to come back to, roll a new layout
		Game.walk["gate"] = {"id": gid, "seed": Game.rng.rand(1000000),
			"return": {"map": map["id"], "pos": move_from}}
	var g: Dictionary = Game.walk["gate"]
	var fm := Gates.generate(p, fl, int(g["seed"]))
	Data.db.maps[fm["id"]] = fm
	_load_map(fm["id"], M.spawn(fm), "down")
	_say("%s  floor %d of %d" % [p["name"], fl, int(p["floors"])] if fl > 1 or not in_gate else "%s  floor %d" % [p["name"], fl])

func _clear_gate_maps() -> void:
	for id in Data.db.maps.keys():
		if String(id).begins_with("gate_"):
			Data.db.maps.erase(id)

# --- input --------------------------------------------------------------------------------

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and not ev.echo:
		var k := {KEY_UP: "up", KEY_DOWN: "down", KEY_LEFT: "left", KEY_RIGHT: "right",
			KEY_Z: "a", KEY_ENTER: "a", KEY_SPACE: "a", KEY_X: "b", KEY_ESCAPE: "b"}
		if k.has(ev.keycode):
			_button(k[ev.keycode], ev.pressed)
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = get_local_mouse_position()
		if not ev.pressed:
			for bn in held.keys():
				_button(bn, false)
			return
		for bn in BTN:
			if BTN[bn].grow(4).has_point(p):
				_button(bn, true)
	elif ev is InputEventMouseMotion and not held.is_empty():
		# slide a finger across the D-pad
		var p: Vector2 = get_local_mouse_position()
		for bn in ["up", "down", "left", "right"]:
			if BTN[bn].grow(4).has_point(p) and not held.has(bn):
				for o in held.keys():
					held.erase(o)
				held[bn] = true
		queue_redraw()

func _button(bn: String, down: bool) -> void:
	if not down:
		held.erase(bn)
		queue_redraw()
		return
	held[bn] = true
	queue_redraw()
	if menu_open and bn != "menu":
		held.erase(bn)
		_menu_action(menu.press(bn))
		return
	match bn:
		"menu":
			held.erase("menu")
			if Game.walk.get("from_studio", false):
				_save_pos()
				Game.goto("res://scenes/studio.tscn")
			elif menu_open:
				menu_open = false
			elif text_lines.is_empty() and not moving and flash <= 0:
				for o in held.keys():
					held.erase(o)
				_save_pos()
				menu.open()
				menu_open = true
		"a":
			held.erase("a")
			if not text_lines.is_empty():
				_next_text()
			elif not moving:
				_interact()
		"b":
			held.erase("b")
			if not text_lines.is_empty():
				text_lines = []
				queue_redraw()

func _menu_action(act: String) -> void:
	match act:
		"close":
			menu_open = false
		"bestiary":
			_save_pos()
			Game.return_scene = "res://scenes/walk.tscn"
			Game.goto("res://scenes/bestiary.tscn")
		"title":
			_save_pos()
			Game.autosave()
			Game.counting = false
			Game.goto("res://scenes/launcher.tscn")
	queue_redraw()

func _interact() -> void:
	var i := M.facing_entity(map, ts, pos, face)
	if i < 0:
		return
	var e: Dictionary = map["entities"][i]
	if not _present(e):
		return
	match e["type"]:
		"sign":
			_say(e.get("text", ""))
		"npc":
			var nm: String = e.get("name", "")
			var msg: String = e.get("text", "...")
			if e.get("role", "") == "healer":
				for b in Game.party:
					b.hp = b.max_hp
					b.mp = b.max_mp
					b.poison = 0
				Game.autosave()
			_say(("%s: " % nm if nm != "" else "") + msg)
		"chest":
			var k := _ekey(e)
			if Game.walk["opened"].has(k):
				_say("It's empty.")
			else:
				Game.walk["opened"][k] = true
				var item: String = e.get("item", "")
				var n := int(e.get("count", 1))
				if Data.db.items.has(item):
					Game.inventory[item] = int(Game.inventory.get(item, 0)) + n
					_say("Found %s x%d!" % [Data.db.items[item]["name"], n])
				else:
					_say("The chest was empty.")
		"monster":
			var sp: Dictionary = Data.db.species.get(e.get("species", ""), {})
			var line: String = e.get("text", "") if e.get("text", "") != "" else "%s blocks the way!" % sp.get("name", "A monster")
			_say(line, func():
				pending_battle = [{"species": e["species"], "level": int(e.get("level", 5)), "entity": _ekey(e)}]
				flash = 0.6)

func _say(text: String, then: Callable = Callable()) -> void:
	var lines := []
	for para in text.split("\n"):
		lines.append_array(T.wrap(para, 18))
	text_lines = []
	for i in range(0, lines.size(), 3):
		text_lines.append(lines.slice(i, i + 3))
	text_page = 0
	after_text = then
	queue_redraw()

func _next_text() -> void:
	text_page += 1
	if text_page >= text_lines.size():
		text_lines = []
		if after_text.is_valid():
			var cb := after_text
			after_text = Callable()
			cb.call()
	queue_redraw()

# --- drawing ------------------------------------------------------------------------------

func _player_units() -> Vector2:
	var p := Vector2(pos)
	if moving:
		p = Vector2(move_from).lerp(Vector2(pos), clampf(move_t, 0, 1))
	return p * TILE

func _camera() -> Vector2:
	var full := Vector2(int(map["w"]), int(map["h"])) * TILE
	var c := _player_units() + Vector2(TILE, TILE) / 2.0 - VIEW / 2.0
	var cam := Vector2(
		clampf(c.x, 0, full.x - VIEW.x) if full.x > VIEW.x else (full.x - VIEW.x) / 2.0,
		clampf(c.y, 0, full.y - VIEW.y) if full.y > VIEW.y else (full.y - VIEW.y) / 2.0)
	return cam.round()

func _draw() -> void:
	draw_rect(Rect2(0, 0, 160, 288), C0)
	if map.is_empty():
		T.draw(self, "NO MAPS YET", Vector2(36, 60), C3)
		_draw_controls()
		return
	var cam := _camera()
	var w := int(map["w"])
	var h := int(map["h"])
	var x0 := maxi(0, floori(cam.x / TILE))
	var y0 := maxi(0, floori(cam.y / TILE))
	var x1 := mini(w - 1, floori((cam.x + VIEW.x) / TILE))
	var y1 := mini(h - 1, floori((cam.y + VIEW.y) / TILE))
	var over := []
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var r := Rect2(Vector2(x, y) * TILE - cam, Vector2(TILE, TILE))
			for layer in ["ground", "deco"]:
				var ti := int(map[layer][y * w + x])
				if ti >= 0 and ti < tex.size():
					if above.has(ti):
						over.append([tex[ti], r])
					draw_texture_rect(tex[ti], r, false)
	for e in map["entities"]:
		if not _present(e):
			continue
		var r := Rect2(Vector2(int(e["x"]), int(e["y"])) * TILE - cam, Vector2(TILE, TILE))
		match e["type"]:
			"npc":
				draw_texture_rect(npc_tex[e.get("facing", "down")][0], r, false)
			"chest":
				if Game.walk["opened"].has(_ekey(e)):
					draw_rect(r.grow(-4), C1)
				else:
					draw_rect(r.grow(-3), Color8(170, 110, 40))
					draw_rect(r.grow(-3), C0, false, 1.0)
					draw_rect(Rect2(r.position + Vector2(7, 7), Vector2(2, 3)), Color8(250, 220, 90))
			"monster":
				var mt: Texture2D = mon_tex.get(e.get("species", ""))
				if mt:
					draw_texture_rect(mt, r, false)
	# player
	var pu := _player_units() - cam
	if moving and jump:
		pu.y -= sin(move_t * PI) * 6
	var fr := (anim_step % 2) if moving else 0
	draw_texture_rect(player_tex[face][fr], Rect2(pu, Vector2(TILE, TILE)), false)
	for o in over:
		draw_texture_rect(o[0], o[1], false)
	# map frame + name
	draw_rect(Rect2(0, 144, 160, 1), C2)
	if flash > 0:
		var on := int(flash * 20) % 2 == 0
		draw_rect(Rect2(Vector2.ZERO, VIEW), C3 if on else C0)
	if not text_lines.is_empty():
		var box := Rect2(0, 100, 160, 44)
		draw_rect(box, C0)
		draw_rect(box.grow(-1), C3, false, 1.0)
		draw_rect(box.grow(-3), C2, false, 1.0)
		var page: Array = text_lines[text_page]
		for i in page.size():
			T.draw(self, page[i], Vector2(7, 106 + i * 11), C3)
		if text_page < text_lines.size() - 1 or after_text.is_valid():
			T.draw(self, "v", Vector2(146, 134), C2)
	if menu_open:
		menu.draw(self)
	_draw_controls()

func _draw_controls() -> void:
	draw_rect(Rect2(0, 145, 160, 143), C1)
	var arrows := {"up": "^", "down": "v", "left": "<", "right": ">"}
	for bn in ["up", "down", "left", "right"]:
		draw_rect(BTN[bn], C2 if held.has(bn) else C0)
		T.draw(self, arrows[bn], BTN[bn].position + Vector2(8, 8), C3)
	draw_rect(Rect2(28, 202, 24, 24), C0)
	for bn in ["a", "b"]:
		var r: Rect2 = BTN[bn]
		draw_circle(r.get_center(), r.size.x / 2, C2 if held.has(bn) else C0)
		T.draw(self, bn.to_upper(), r.get_center() - Vector2(4, 4), C3)
	T.draw(self, String(map.get("name", "")).to_upper().substr(0, 18), Vector2(4, 152), C2)
	T.draw(self, "%d,%d" % [pos.x, pos.y], Vector2(4, 267), C3)
	draw_rect(BTN["menu"], C2 if held.has("menu") else C0)
	T.draw(self, "MENU", BTN["menu"].position + Vector2(8, 5), C3)
