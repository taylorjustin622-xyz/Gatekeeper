## Gate editor (from the old dungeon_gen presets + dungeon_chunk_editor).
##   Gate: name, tileset + which tiles to use, floors, screens per floor, levels, encounter
##         rate, boss (monster, extra levels, line of dialogue).
##   Monsters: weighted pool with the floors each monster appears on.
##   Rooms: hand-made 10x9 chunks (W wall, . floor, P pillar, X void); exits are detected
##          from the edges, and the generator uses a chunk wherever its exits fit.
##   Preview: generate any floor with any seed; walk it.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const G = preload("res://scripts/core/gates.gd")
const M = preload("res://scripts/core/maps.gd")
const T = preload("res://scripts/core/tiles.gd")
const DB = preload("res://scripts/core/data_db.gd")
const MapView = preload("res://scripts/studio/map_view.gd")

var gates: Array = []
var cur := 0
var loading := false
var pages := {}
var page_btns := {}
var status_lbl: Label
var gate_pick: OptionButton
var species_ids: Array = []

# gate page
var f := {}
# monsters
var pool_box: VBoxContainer
var pool_pick: OptionButton
# rooms
var chunk_pick: OptionButton
var chunk_name: LineEdit
var chunk_view: Control
var chunk_i := 0
var brush := "W"
var brush_btns := {}
var exits_lbl: Label
var tile_tex := {}
# preview
var pv_view
var pv_floor: Array
var pv_seed := 1
var pv_info: Label

func _ready() -> void:
	add_theme_constant_override("separation", 5)
	for g in Data.db.gates.values():
		gates.append(g.duplicate(true))
	if gates.is_empty():
		gates.append(G.new_preset("gate_1", "New Gate"))
	species_ids = Data.db.species.keys()
	species_ids.sort()
	var top := HBoxContainer.new()
	gate_pick = UI.option([])
	gate_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gate_pick.item_selected.connect(func(i): _select(i))
	top.add_child(gate_pick)
	for spec in [["New", _new], ["Copy", _copy], ["Del", _delete]]:
		top.add_child(UI.button(spec[0], spec[1], 40))
	add_child(top)
	var tabs := HBoxContainer.new()
	for p in ["Gate", "Monsters", "Rooms", "Preview"]:
		var b := UI.button(p, _show_page.bind(p), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 15)
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["Gate", "Monsters", "Rooms", "Preview"]:
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 5)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("", 13, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	add_child(UI.button("SAVE GATES", _save, 44))
	_build_gate(pages["Gate"])
	_build_monsters(pages["Monsters"])
	_build_rooms(pages["Rooms"])
	_build_preview(pages["Preview"])
	_refresh_pick()
	_select(0)
	_show_page("Gate")

func g() -> Dictionary:
	return gates[cur]

func _mark(msg: String = "Unsaved changes") -> void:
	status_lbl.text = msg

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	if p == "Preview":
		_generate()
	if p == "Rooms":
		_load_tile_tex()
		chunk_view.queue_redraw()

func _refresh_pick() -> void:
	gate_pick.clear()
	for x in gates:
		gate_pick.add_item("%s (%d floors)" % [x["name"], int(x["floors"])])
	gate_pick.select(cur)

func _select(i: int) -> void:
	cur = clampi(i, 0, gates.size() - 1)
	gate_pick.select(cur)
	_load_gate_page()
	_show_pool()
	chunk_i = 0
	_refresh_chunks()
	if pages["Preview"].visible:
		_generate()

func _uid(base: String) -> String:
	var ids := gates.map(func(x): return x["id"])
	var n := 1
	while "%s_%d" % [base, n] in ids:
		n += 1
	return "%s_%d" % [base, n]

func _new() -> void:
	gates.append(G.new_preset(_uid("gate"), "New Gate"))
	_after(gates.size() - 1)

func _copy() -> void:
	var c: Dictionary = g().duplicate(true)
	c["id"] = _uid(c["id"])
	c["name"] = String(c["name"]) + " copy"
	gates.append(c)
	_after(gates.size() - 1)

func _delete() -> void:
	if gates.size() <= 1:
		_mark("Keep at least one gate.")
		return
	for mp in Data.db.maps.values():
		for e in mp.get("entities", []):
			if e.get("gate", "") == g()["id"]:
				_mark("Can't delete: a warp in %s leads into this gate." % mp["name"])
				return
	gates.remove_at(cur)
	_after(mini(cur, gates.size() - 1))

func _after(i: int) -> void:
	_refresh_pick()
	_select(i)
	_mark()

# --- Gate page ----------------------------------------------------------------------------

func _build_gate(page: VBoxContainer) -> void:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(sc)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(form)
	f["name"] = LineEdit.new()
	f["name"].max_length = 20
	f["name"].text_changed.connect(func(t):
		if not loading:
			g()["name"] = t
			gate_pick.set_item_text(cur, "%s (%d floors)" % [t, int(g()["floors"])])
			_mark())
	form.add_child(UI.row("Name", f["name"]))
	f["tileset"] = UI.option(Data.db.tilesets.keys())
	f["tileset"].item_selected.connect(func(i):
		if not loading:
			g()["tileset"] = f["tileset"].get_item_text(i)
			_fill_tile_opts()
			_mark())
	form.add_child(UI.row("Tileset", f["tileset"]))
	for k in ["floor", "wall", "stairs", "gate", "pillar", "void"]:
		var o := UI.option([])
		o.item_selected.connect(_set_tile.bind(k))
		f["tile_" + k] = o
		form.add_child(UI.row(k.capitalize() + " tile", o))
	for spec in [["floors", "Floors", 1, 30], ["cols", "Screens wide", 1, 6], ["rows", "Screens tall", 1, 6],
			["base_level", "Floor 1 level", 1, 99], ["growth", "+Levels/floor", 0, 20],
			["rate", "Battle chance %", 0, 50], ["min", "Min foes", 1, 3], ["max", "Max foes", 1, 3]]:
		_num(form, spec[0], spec[1], spec[2], spec[3])
	form.add_child(UI.label("BOSS (last floor, guards the exit)", 14))
	var names := ["(no boss)"] + species_ids.map(func(i): return Data.db.species[i]["name"])
	f["boss"] = UI.option(names)
	f["boss"].item_selected.connect(func(i):
		if not loading:
			g()["boss"]["species"] = species_ids[i - 1] if i > 0 else ""
			_mark())
	form.add_child(UI.row("Boss", f["boss"]))
	var bb := UI.stepper(0, 30, 1)
	bb[3].text_changed.connect(func(_t):
		if not loading:
			g()["boss"]["bonus"] = bb[1].call()
			_mark())
	f["bonus"] = bb
	form.add_child(UI.row("+Levels", bb[0]))
	f["text"] = LineEdit.new()
	f["text"].placeholder_text = "What the boss says"
	f["text"].text_changed.connect(func(t):
		if not loading:
			g()["boss"]["text"] = t
			_mark())
	form.add_child(f["text"])

func _num(form: Control, key: String, cap: String, lo: int, hi: int) -> void:
	var st := UI.stepper(lo, hi, 1)
	var upd := func(_t):
		if loading:
			return
		g()[key] = st[1].call()
		if key == "floors":
			gate_pick.set_item_text(cur, "%s (%d floors)" % [g()["name"], int(g()["floors"])])
		_mark()
	st[3].text_changed.connect(upd)
	st[3].text_submitted.connect(upd)
	f[key] = st
	form.add_child(UI.row(cap, st[0]))

func _fill_tile_opts() -> void:
	var ts: Dictionary = Data.db.tilesets.get(g()["tileset"], {})
	var was := loading
	loading = true
	for k in ["floor", "wall", "stairs", "gate", "pillar", "void"]:
		var o: OptionButton = f["tile_" + k]
		o.clear()
		for i in ts.get("tiles", []).size():
			o.add_item("%d %s" % [i, ts["tiles"][i].get("name", "")])
		o.select(clampi(int(g()["tiles"].get(k, 0)), 0, maxi(0, o.item_count - 1)))
	loading = was
	tile_tex.clear()

func _set_tile(i: int, k: String) -> void:
	if loading:
		return
	g()["tiles"][k] = i
	tile_tex.clear()
	_mark()

func _load_gate_page() -> void:
	loading = true
	f["name"].text = g()["name"]
	for i in f["tileset"].item_count:
		if f["tileset"].get_item_text(i) == g()["tileset"]:
			f["tileset"].select(i)
	_fill_tile_opts()
	loading = true
	for k in ["floors", "cols", "rows", "base_level", "growth", "rate", "min", "max"]:
		f[k][2].call(int(g().get(k, 1)))
	f["boss"].select(species_ids.find(g()["boss"].get("species", "")) + 1)
	f["bonus"][2].call(int(g()["boss"].get("bonus", 2)))
	f["text"].text = g()["boss"].get("text", "")
	loading = false

# --- Monsters -----------------------------------------------------------------------------

func _build_monsters(page: VBoxContainer) -> void:
	var hint := UI.label("Who lives in this gate: name + weight (how often), then the floors (from - to).", 13, UI.ACCENT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hint)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pool_box = VBoxContainer.new()
	pool_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(pool_box)
	page.add_child(sc)
	var r := HBoxContainer.new()
	pool_pick = UI.option(species_ids.map(func(i): return Data.db.species[i]["name"]))
	pool_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(pool_pick)
	r.add_child(UI.button("Add", _pool_add, 40))
	page.add_child(r)

func _show_pool() -> void:
	for c in pool_box.get_children():
		c.queue_free()
	var pool: Array = g()["pool"]
	for i in pool.size():
		var e: Dictionary = pool[i]
		var card := VBoxContainer.new()
		var h := HBoxContainer.new()
		var nm: String = Data.db.species[e["species"]]["name"] if Data.db.species.has(e["species"]) else e["species"] + "?"
		var l := UI.label(nm, 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(_pool_stepper(e, "weight", 1, 100))
		h.add_child(UI.button("X", func(): pool.remove_at(i); _show_pool(); _mark(), 34))
		card.add_child(h)
		var h2 := HBoxContainer.new()
		h2.add_child(_pool_stepper(e, "from", 1, 30))
		h2.add_child(UI.label("to", 13, UI.ACCENT))
		h2.add_child(_pool_stepper(e, "to", 1, 30))
		card.add_child(h2)
		card.add_child(HSeparator.new())
		pool_box.add_child(card)
	if pool.is_empty():
		pool_box.add_child(UI.label("No monsters yet: the gate will be empty.", 14))

func _pool_stepper(e: Dictionary, key: String, lo: int, hi: int) -> Control:
	var st := UI.stepper(lo, hi, 1)
	st[2].call(int(e.get(key, lo)))
	st[0].custom_minimum_size = Vector2(120, 0)
	st[3].custom_minimum_size = Vector2(36, 0)
	st[3].add_theme_constant_override("minimum_character_width", 2)
	st[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var upd := func(_t): e[key] = st[1].call(); _mark()
	st[3].text_changed.connect(upd)
	st[3].text_submitted.connect(upd)
	return st[0]

func _pool_add() -> void:
	g()["pool"].append({"species": species_ids[pool_pick.selected], "weight": 20, "from": 1, "to": int(g()["floors"])})
	_show_pool()
	_mark()

# --- Rooms (chunks) -----------------------------------------------------------------------

func _build_rooms(page: VBoxContainer) -> void:
	var r := HBoxContainer.new()
	chunk_pick = UI.option([])
	chunk_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chunk_pick.item_selected.connect(func(i): chunk_i = i; _show_chunk())
	r.add_child(chunk_pick)
	for spec in [["New", _new_chunk], ["Dup", _dup_chunk], ["Del", _del_chunk]]:
		r.add_child(UI.button(spec[0], spec[1], 38))
	page.add_child(r)
	chunk_name = LineEdit.new()
	chunk_name.max_length = 16
	chunk_name.text_changed.connect(func(t):
		if not loading and not g()["chunks"].is_empty():
			g()["chunks"][chunk_i]["name"] = t
			_mark())
	page.add_child(UI.row("Room name", chunk_name))
	chunk_view = Control.new()
	chunk_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chunk_view.custom_minimum_size = Vector2(0, 160)
	chunk_view.draw.connect(_draw_chunk)
	chunk_view.gui_input.connect(_chunk_input)
	page.add_child(chunk_view)
	var b := HBoxContainer.new()
	for spec in [["Wall", "W"], ["Floor", "."], ["Pillar", "P"], ["Void", "X"]]:
		var bt := UI.button(spec[0], func(): _set_brush(spec[1]), 38)
		bt.toggle_mode = true
		bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		brush_btns[spec[1]] = bt
		b.add_child(bt)
	page.add_child(b)
	exits_lbl = UI.label("", 13, UI.ACCENT)
	exits_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(exits_lbl)
	_set_brush("W")

func _set_brush(c: String) -> void:
	brush = c
	for k in brush_btns:
		brush_btns[k].set_pressed_no_signal(k == c)

func _refresh_chunks() -> void:
	chunk_pick.clear()
	for c in g()["chunks"]:
		chunk_pick.add_item("%s [%s]" % [c["name"], G.chunk_exits(c)])
	if g()["chunks"].is_empty():
		chunk_pick.add_item("(no rooms: all procedural)")
	chunk_i = clampi(chunk_i, 0, maxi(0, g()["chunks"].size() - 1))
	chunk_pick.select(chunk_i)
	_show_chunk()

func _show_chunk() -> void:
	loading = true
	chunk_name.text = g()["chunks"][chunk_i]["name"] if not g()["chunks"].is_empty() else ""
	loading = false
	_update_exits()
	chunk_view.queue_redraw()

func _update_exits() -> void:
	if g()["chunks"].is_empty():
		exits_lbl.text = "Tap New to draw a room. Openings in the middle of an edge become exits (N/S use the two middle columns, E/W the middle row)."
		return
	var c: Dictionary = g()["chunks"][chunk_i]
	var ex := G.chunk_exits(c)
	exits_lbl.text = "Exits: %s. The generator uses this room where a screen needs exactly these exits." % (ex if ex != "" else "none (it will never be used!)")
	chunk_pick.set_item_text(chunk_i, "%s [%s]" % [c["name"], ex])

func _new_chunk() -> void:
	var c := G.blank_chunk("Room %d" % (g()["chunks"].size() + 1))
	# start with all four exits open
	var rows: Array = c["rows"]
	for y in [0, G.CH - 1]:
		var r: String = rows[y]
		for x in G.DOOR_X:
			r = r.substr(0, x) + "." + r.substr(x + 1)
		rows[y] = r
	for x in [0, G.CW - 1]:
		var r2: String = rows[G.DOOR_Y[0]]
		rows[G.DOOR_Y[0]] = r2.substr(0, x) + "." + r2.substr(x + 1)
	g()["chunks"].append(c)
	chunk_i = g()["chunks"].size() - 1
	_refresh_chunks()
	_mark()

func _dup_chunk() -> void:
	if g()["chunks"].is_empty():
		return
	var c: Dictionary = g()["chunks"][chunk_i].duplicate(true)
	c["name"] = String(c["name"]) + "2"
	g()["chunks"].insert(chunk_i + 1, c)
	chunk_i += 1
	_refresh_chunks()
	_mark()

func _del_chunk() -> void:
	if g()["chunks"].is_empty():
		return
	g()["chunks"].remove_at(chunk_i)
	_refresh_chunks()
	_mark()

func _load_tile_tex() -> void:
	if not tile_tex.is_empty():
		return
	var ts: Dictionary = Data.db.tilesets.get(g()["tileset"], {})
	if ts.is_empty():
		return
	var map := {"W": "wall", ".": "floor", "P": "pillar", "X": "void"}
	for ch in map:
		var i := int(g()["tiles"].get(map[ch], 0))
		if i < ts["tiles"].size():
			tile_tex[ch] = ImageTexture.create_from_image(T.tile_image(ts, ts["tiles"][i]))

func _chunk_rect() -> Rect2:
	var cell := floorf(minf(chunk_view.size.x / G.CW, chunk_view.size.y / G.CH))
	var sz := Vector2(G.CW, G.CH) * cell
	return Rect2((chunk_view.size - sz) / 2.0, sz)

func _draw_chunk() -> void:
	chunk_view.draw_rect(Rect2(Vector2.ZERO, chunk_view.size), Color8(8, 14, 18))
	if g()["chunks"].is_empty():
		return
	var r := _chunk_rect()
	var cell := r.size.x / G.CW
	var rows: Array = g()["chunks"][chunk_i]["rows"]
	chunk_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for y in G.CH:
		for x in G.CW:
			var ch: String = rows[y][x]
			var cr := Rect2(r.position + Vector2(x, y) * cell, Vector2(cell, cell))
			if tile_tex.has(ch):
				chunk_view.draw_texture_rect(tile_tex[ch], cr, false)
			else:
				chunk_view.draw_rect(cr, {"W": Color8(80, 70, 60), ".": Color8(180, 170, 150), "P": Color8(110, 100, 90), "X": Color.BLACK}.get(ch, Color.MAGENTA))
	# exit markers
	var ex := G.chunk_exits(g()["chunks"][chunk_i])
	var gc := Color(0.4, 1, 0.5, 0.8)
	if "N" in ex:
		chunk_view.draw_rect(Rect2(r.position + Vector2(G.DOOR_X[0], 0) * cell, Vector2(cell * 2, 4)), gc)
	if "S" in ex:
		chunk_view.draw_rect(Rect2(r.position + Vector2(G.DOOR_X[0] * cell, r.size.y - 4), Vector2(cell * 2, 4)), gc)
	if "W" in ex:
		chunk_view.draw_rect(Rect2(r.position + Vector2(0, G.DOOR_Y[0] * cell), Vector2(4, cell)), gc)
	if "E" in ex:
		chunk_view.draw_rect(Rect2(r.position + Vector2(r.size.x - 4, G.DOOR_Y[0] * cell), Vector2(4, cell)), gc)
	chunk_view.draw_rect(r, Color8(139, 176, 160), false, 1.0)

func _chunk_input(ev: InputEvent) -> void:
	if g()["chunks"].is_empty():
		return
	var pressed: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) \
		or (ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT)
	if not pressed:
		return
	var r := _chunk_rect()
	var c := Vector2i(((ev.position - r.position) / (r.size.x / G.CW)).floor())
	if c.x < 0 or c.y < 0 or c.x >= G.CW or c.y >= G.CH:
		return
	var rows: Array = g()["chunks"][chunk_i]["rows"]
	var row: String = rows[c.y]
	if row[c.x] == brush:
		return
	rows[c.y] = row.substr(0, c.x) + brush + row.substr(c.x + 1)
	_update_exits()
	chunk_view.queue_redraw()
	_mark()

# --- Preview ------------------------------------------------------------------------------

func _build_preview(page: VBoxContainer) -> void:
	var r := HBoxContainer.new()
	pv_floor = UI.stepper(1, 30, 1)
	pv_floor[2].call(1)
	pv_floor[3].text_changed.connect(func(_t): _generate())
	pv_floor[3].text_submitted.connect(func(_t): _generate())
	r.add_child(UI.label("Floor", 14))
	r.add_child(pv_floor[0])
	var nb := UI.button("New seed", func(): pv_seed = randi() % 100000; _generate(), 40)
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(nb)
	page.add_child(r)
	pv_view = MapView.new()
	pv_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv_view.custom_minimum_size = Vector2(0, 160)
	pv_view.hand = true
	pv_view.show_grid = false
	pv_view.cell = 8
	page.add_child(pv_view)
	pv_info = UI.label("", 13, UI.ACCENT)
	pv_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(pv_info)
	page.add_child(UI.button("WALK THIS GATE >", _walk, 42))

func _generate() -> void:
	var p := g()
	var probs := G.validate(p, _db())
	if not probs.is_empty():
		pv_info.text = "Fix first: " + probs[0]
		return
	var fl := clampi(pv_floor[1].call(), 1, int(p["floors"]))
	var m := G.generate(p, fl, pv_seed)
	pv_view.set_map(m, Data.db.tilesets[p["tileset"]])
	var fit := floorf(minf(pv_view.size.x / int(m["w"]), pv_view.size.y / int(m["h"])))
	pv_view.set_cell_size(clampf(fit if fit > 0 else 8.0, 4, 32))
	pv_view.center_on(Vector2i(int(m["w"]) / 2, int(m["h"]) / 2))
	var lv := G.floor_level_range(p, fl)
	var names := []
	for sid in m["encounters"]["pool"]:
		names.append(Data.db.species[sid]["name"] if Data.db.species.has(sid) else sid)
	pv_info.text = "Floor %d/%d · %dx%d tiles · monsters Lv%d-%d: %s%s" % [fl, int(p["floors"]), int(m["w"]), int(m["h"]),
		lv[0], lv[1], ", ".join(names) if not names.is_empty() else "none",
		"\nBoss: %s Lv%d" % [Data.db.species[p["boss"]["species"]]["name"], lv[1] + int(p["boss"]["bonus"])] if fl == int(p["floors"]) and p["boss"]["species"] != "" else ""]

func _db():
	var d = DB.new()
	d.species = Data.db.species
	d.tilesets = Data.db.tilesets
	d.items = Data.db.items
	return d

# --- save / walk --------------------------------------------------------------------------

func _save() -> bool:
	var d = _db()
	for x in gates:
		var probs := G.validate(x, d)
		if not probs.is_empty():
			_mark("Not saved:\n- " + "\n- ".join(probs.slice(0, 4)))
			return false
	var e: String = Data.save_json("gates.json", {"gates": gates})
	if e != "":
		_mark(e)
		return false
	Data.reload()
	_mark("Saved %d gates. Data check passed." % gates.size())
	return true

func _walk() -> void:
	if not _save():
		return
	var p := g()
	var fl := clampi(pv_floor[1].call(), 1, int(p["floors"]))
	var m := G.generate(p, fl, pv_seed)
	Data.db.maps[m["id"]] = m
	Game.walk = {"map": m["id"], "from_studio": true,
		"gate": {"id": p["id"], "seed": pv_seed, "return": {}}}
	Game.goto("res://scenes/walk.tscn")
