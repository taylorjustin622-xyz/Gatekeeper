## Map Creator (from the old map_editor.py). The map stays on screen; three tabs below it:
##   Paint: Pen / Rect / Fill / Pick / Hand on the Ground, Deco or Logic layer, tile strip,
##          zoom, screen guide (one game screen = 10x9 tiles), undo.
##   Things: place and edit NPCs (roles), warps, signs, the player start, chests, visible monsters.
##   Map: name, tileset, size, wild encounter table.
## Walk saves the maps and opens the walk-test.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const M = preload("res://scripts/core/maps.gd")
const DB = preload("res://scripts/core/data_db.gd")
const MapView = preload("res://scripts/studio/map_view.gd")

const ZOOMS := [12.0, 18.0, 24.0, 32.0, 48.0]

var maps: Array = []
var cur := 0
var removed: Array = []
var loading := false
var undo_stack: Array = []

var map_pick: OptionButton
var view
var pages := {}
var page_btns := {}
var status_lbl: Label

# paint
var tool := "pen"
var tool_btns := {}
var layer := "ground"
var layer_opt: OptionButton
var brush := 0
var strip: HBoxContainer
var strip_btns: Array = []
var zoom_i := 2

# things
var ent_type: OptionButton
var placing := false
var place_btn: Button
var moving := false
var ent_form: VBoxContainer
var sel_ent := -1

# map page
var f_name: LineEdit
var f_tileset: OptionButton
var f_w: Array
var f_h: Array
var enc_rate: Array
var enc_min: Array
var enc_max: Array
var enc_lo: Array
var enc_hi: Array
var pool_box: VBoxContainer
var pool_pick: OptionButton
var species_ids: Array = []

func _ready() -> void:
	add_theme_constant_override("separation", 5)
	for id in Data.db.maps:
		maps.append(Data.db.maps[id].duplicate(true))
	if maps.is_empty():
		var tsid: String = Data.db.tilesets.keys()[0] if not Data.db.tilesets.is_empty() else ""
		maps.append(M.new_map("map_1", "New map", tsid))
	species_ids = Data.db.species.keys()
	species_ids.sort()
	var top := HBoxContainer.new()
	map_pick = UI.option([])
	map_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_pick.item_selected.connect(func(i): _select(i))
	top.add_child(map_pick)
	for spec in [["New", _new], ["Copy", _copy], ["Del", _delete]]:
		top.add_child(UI.button(spec[0], spec[1], 40))
	add_child(top)
	view = MapView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(0, 150)
	view.cell = ZOOMS[zoom_i]
	view.cell_input.connect(_on_cell)
	add_child(view)
	var tabs := HBoxContainer.new()
	for p in ["Paint", "Things", "Map"]:
		var b := UI.button(p, _show_page.bind(p), 36)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["Paint", "Things", "Map"]:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 5)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("", 13, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	var bottom := HBoxContainer.new()
	var sv := UI.button("SAVE MAPS", _save, 44)
	sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(sv)
	var wk := UI.button("WALK >", _walk, 44)
	wk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(wk)
	add_child(bottom)
	_build_paint(pages["Paint"])
	_build_things(pages["Things"])
	_build_map(pages["Map"])
	_refresh_pick()
	_select(0)
	_show_page("Paint")

func m() -> Dictionary:
	return maps[cur]

func ts() -> Dictionary:
	return Data.db.tilesets.get(m().get("tileset", ""), {})

func _mark(msg: String = "Unsaved changes") -> void:
	status_lbl.text = msg

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	view.show_logic = p == "Paint" and layer == "logic"
	view.hand = p == "Paint" and tool == "hand"
	if p != "Things":
		placing = false
		moving = false
		if place_btn:
			place_btn.set_pressed_no_signal(false)
	view.queue_redraw()

# --- map list -----------------------------------------------------------------------------

func _refresh_pick() -> void:
	map_pick.clear()
	for mp in maps:
		map_pick.add_item("%s (%dx%d)" % [mp["name"], int(mp["w"]), int(mp["h"])])
	map_pick.select(cur)

func _select(i: int) -> void:
	cur = clampi(i, 0, maps.size() - 1)
	map_pick.select(cur)
	undo_stack = []
	sel_ent = -1
	view.selected_entity = -1
	view.set_map(m(), ts())
	_fill_strip()
	_load_map_page()
	_show_entity()
	await get_tree().process_frame
	await get_tree().process_frame
	view.center_on(M.spawn(m()))

func _uid(base: String) -> String:
	var ids := maps.map(func(x): return x["id"])
	var n := 1
	while "%s_%d" % [base, n] in ids:
		n += 1
	return "%s_%d" % [base, n]

func _new() -> void:
	var tsid: String = m().get("tileset", "")
	maps.append(M.new_map(_uid("map"), "New map", tsid))
	_after_change(maps.size() - 1)

func _copy() -> void:
	var c: Dictionary = m().duplicate(true)
	c["id"] = _uid(c["id"])
	c["name"] = String(c["name"]) + " copy"
	maps.append(c)
	_after_change(maps.size() - 1)

func _delete() -> void:
	if maps.size() <= 1:
		_mark("Keep at least one map.")
		return
	var id: String = m()["id"]
	for mp in maps:
		for e in mp["entities"]:
			if e["type"] == "warp" and e.get("to", "") == id and mp["id"] != id:
				_mark("Can't delete: a warp in %s leads here." % mp["name"])
				return
	removed.append(id)
	maps.remove_at(cur)
	_after_change(mini(cur, maps.size() - 1))

func _after_change(i: int) -> void:
	_refresh_pick()
	_select(i)
	_mark()

# --- painting -----------------------------------------------------------------------------

func _build_paint(page: VBoxContainer) -> void:
	var tools := HBoxContainer.new()
	for spec in [["Pen", "pen"], ["Rect", "rect"], ["Fill", "fill"], ["Pick", "pick"], ["Hand", "hand"]]:
		var b := UI.button(spec[0], _set_tool.bind(spec[1]), 36)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		tool_btns[spec[1]] = b
		tools.add_child(b)
	page.add_child(tools)
	var r2 := HBoxContainer.new()
	layer_opt = UI.option(["Ground", "Deco", "Logic"])
	layer_opt.custom_minimum_size = Vector2(112, 0)
	layer_opt.item_selected.connect(func(i):
		layer = ["ground", "deco", "logic"][i]
		view.show_logic = layer == "logic"
		view.dim_deco = false
		brush = 0 if layer != "deco" else -1
		_fill_strip()
		view.queue_redraw())
	r2.add_child(layer_opt)
	for spec in [["Undo", _undo], ["Zoom", _zoom], ["Guide", _toggle_guide]]:
		var b := UI.button(spec[0], spec[1], 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		r2.add_child(b)
	page.add_child(r2)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 52)
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip = HBoxContainer.new()
	sc.add_child(strip)
	page.add_child(sc)
	_set_tool("pen")

func _fill_strip() -> void:
	for c in strip.get_children():
		c.queue_free()
	strip_btns = []
	var entries := []    # [value, texture or null, text]
	if layer == "logic":
		entries = [[0, null, "auto"], [1, null, "block"], [2, null, "open"]]
	else:
		if layer == "deco":
			entries.append([-1, null, "none"])
		for i in view.tex.size():
			entries.append([i, view.tex[i], ""])
	for e in entries:
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(48 if e[1] else 64, 48)
		if e[1]:
			b.icon = e[1]
			b.expand_icon = true
			b.tooltip_text = ts()["tiles"][e[0]].get("name", "")
		else:
			b.text = e[2]
			b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_pick_brush.bind(e[0]))
		strip.add_child(b)
		strip_btns.append([e[0], b])
	_pick_brush(brush)

func _pick_brush(v: int) -> void:
	brush = v
	for sb in strip_btns:
		sb[1].set_pressed_no_signal(sb[0] == v)
	if layer != "logic" and v >= 0 and v < ts().get("tiles", []).size():
		var t: Dictionary = ts()["tiles"][v]
		var fl: Array = t.get("flags", {}).keys()
		_mark("Tile %d %s%s" % [v, t.get("name", ""), ("  [" + ", ".join(fl) + "]") if not fl.is_empty() else ""])

func _set_tool(t: String) -> void:
	tool = t
	view.hand = t == "hand"
	for k in tool_btns:
		tool_btns[k].set_pressed_no_signal(k == t)

func _zoom() -> void:
	zoom_i = (zoom_i + 1) % ZOOMS.size()
	view.set_cell_size(ZOOMS[zoom_i])

func _toggle_guide() -> void:
	view.show_guide = not view.show_guide
	view.queue_redraw()

func _snapshot() -> void:
	undo_stack.append({"ground": m()["ground"].duplicate(), "deco": m()["deco"].duplicate(),
		"logic": m()["logic"].duplicate(), "entities": m()["entities"].duplicate(true)})
	if undo_stack.size() > 30:
		undo_stack.pop_front()

func _undo() -> void:
	if undo_stack.is_empty():
		return
	var s: Dictionary = undo_stack.pop_back()
	for k in s:
		m()[k] = s[k]
	sel_ent = -1
	view.selected_entity = -1
	_show_entity()
	view.queue_redraw()

func _on_cell(c: Vector2i, phase: String) -> void:
	if pages["Things"].visible:
		if phase == "down":
			_things_tap(c)
		return
	if not pages["Paint"].visible:
		return
	match tool:
		"pen":
			if phase == "down":
				_snapshot()
			if phase != "up":
				M.set_cell(m(), layer, c.x, c.y, brush)
				_mark()
		"rect":
			if phase == "down":
				view.rect_from = c
				view.rect_to = c
			elif phase == "drag":
				view.rect_to = c
			elif view.rect_from.x >= 0:
				_snapshot()
				M.rect_fill(m(), layer, _clampc(view.rect_from), _clampc(c), brush)
				view.rect_from = Vector2i(-1, -1)
				_mark()
		"fill":
			if phase == "down":
				_snapshot()
				M.flood_fill(m(), layer, c, brush)
				_mark()
		"pick":
			if phase == "down" and M.inside(m(), c.x, c.y):
				_pick_brush(M.get_cell(m(), layer, c.x, c.y))
				_set_tool("pen")
	view.queue_redraw()

func _clampc(c: Vector2i) -> Vector2i:
	return Vector2i(clampi(c.x, 0, int(m()["w"]) - 1), clampi(c.y, 0, int(m()["h"]) - 1))

# --- things -------------------------------------------------------------------------------

func _build_things(page: VBoxContainer) -> void:
	var r := HBoxContainer.new()
	ent_type = UI.option(M.ENTITY_TYPES)
	ent_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(ent_type)
	place_btn = UI.button("Place", func(): placing = place_btn.button_pressed; moving = false, 38)
	place_btn.toggle_mode = true
	r.add_child(place_btn)
	r.add_child(UI.button("Move", func(): moving = sel_ent >= 0; placing = false; place_btn.set_pressed_no_signal(false); _mark("Tap where it should go." if moving else "Tap a thing first."), 38))
	r.add_child(UI.button("Del", _del_entity, 38))
	page.add_child(r)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 120)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ent_form = VBoxContainer.new()
	ent_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(ent_form)
	page.add_child(sc)

func _things_tap(c: Vector2i) -> void:
	if not M.inside(m(), c.x, c.y):
		return
	if moving and sel_ent >= 0:
		if M.entity_at(m(), c.x, c.y) < 0:
			_snapshot()
			m()["entities"][sel_ent]["x"] = c.x
			m()["entities"][sel_ent]["y"] = c.y
			_mark("Moved.")
		moving = false
		_show_entity()
		view.queue_redraw()
		return
	var e := M.entity_at(m(), c.x, c.y)
	if e >= 0:
		sel_ent = e
	elif placing:
		_snapshot()
		var t: String = M.ENTITY_TYPES[ent_type.selected]
		if t == "spawn":
			m()["entities"] = m()["entities"].filter(func(x): return x["type"] != "spawn")
		m()["entities"].append(_new_entity(t, c))
		sel_ent = m()["entities"].size() - 1
		_mark("Added a %s." % t)
	else:
		sel_ent = -1
		_mark("Tap a thing to edit it, or turn on Place.")
	view.selected_entity = sel_ent
	_show_entity()
	view.queue_redraw()

func _new_entity(t: String, c: Vector2i) -> Dictionary:
	var e := {"type": t, "x": c.x, "y": c.y}
	match t:
		"npc":
			e.merge({"name": "Villager", "role": "talk", "facing": "down", "text": "Hello!"})
		"warp":
			e.merge({"to": m()["id"], "tx": 0, "ty": 0, "face": "down"})
		"sign":
			e["text"] = "A sign."
		"chest":
			e.merge({"item": "herb", "count": 1})
		"monster":
			e.merge({"species": species_ids[0] if not species_ids.is_empty() else "", "level": 5})
	return e

func _del_entity() -> void:
	if sel_ent < 0:
		return
	_snapshot()
	m()["entities"].remove_at(sel_ent)
	sel_ent = -1
	view.selected_entity = -1
	_show_entity()
	view.queue_redraw()
	_mark()

func _show_entity() -> void:
	for c in ent_form.get_children():
		c.queue_free()
	if sel_ent < 0 or sel_ent >= m()["entities"].size():
		sel_ent = -1
		ent_form.add_child(UI.label("Tap a thing on the map. Turn on Place to add one.", 13, UI.ACCENT))
		return
	var e: Dictionary = m()["entities"][sel_ent]
	ent_form.add_child(UI.label("%s at %d,%d" % [String(e["type"]).to_upper(), int(e["x"]), int(e["y"])], 15))
	match e["type"]:
		"npc":
			_f_text(e, "name", "Name", 12)
			_f_opt(e, "role", "Role", M.NPC_ROLES)
			_f_opt(e, "facing", "Facing", M.FACING)
			_f_long(e, "text")
		"warp":
			var ids: Array = maps.map(func(x): return x["id"])
			var names: Array = ["(nowhere yet)"] + maps.map(func(x): return x["name"])
			var gids: Array = Data.db.gates.keys()
			for gid in gids:
				names.append("GATE: " + Data.db.gates[gid]["name"])
			var o := UI.option(names)
			if e.has("gate"):
				o.select(1 + ids.size() + gids.find(e["gate"]))
			else:
				o.select(ids.find(e.get("to", "")) + 1)
			o.item_selected.connect(func(i):
				if i > ids.size():
					e["gate"] = gids[i - 1 - ids.size()]
					e["floor"] = 1
					e["to"] = ""
				else:
					e.erase("gate")
					e.erase("floor")
					e["to"] = ids[i - 1] if i > 0 else ""
				_mark())
			ent_form.add_child(UI.row("Goes to", o))
			_f_num(e, "tx", "Arrive x", 0, 255)
			_f_num(e, "ty", "Arrive y", 0, 255)
			_f_opt(e, "face", "Facing", M.FACING)
		"sign":
			_f_long(e, "text")
		"chest":
			var items: Array = Data.db.items.keys()
			_f_opt(e, "item", "Item", items)
			_f_num(e, "count", "Count", 1, 99)
		"monster":
			_f_opt(e, "species", "Monster", species_ids)
			_f_num(e, "level", "Level", 1, 99)
		"spawn":
			ent_form.add_child(UI.label("The player starts here.", 13, UI.ACCENT))

func _f_text(e: Dictionary, key: String, cap: String, maxlen: int) -> void:
	var le := LineEdit.new()
	le.max_length = maxlen
	le.text = String(e.get(key, ""))
	le.text_changed.connect(func(t): e[key] = t; _mark())
	ent_form.add_child(UI.row(cap, le))

func _f_long(e: Dictionary, key: String) -> void:
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(0, 70)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.text = String(e.get(key, ""))
	te.text_changed.connect(func(): e[key] = te.text; _mark())
	ent_form.add_child(te)

func _f_opt(e: Dictionary, key: String, cap: String, items: Array) -> void:
	var o := UI.option(items)
	o.select(maxi(0, items.find(e.get(key, ""))))
	o.item_selected.connect(func(i): e[key] = items[i]; _mark())
	ent_form.add_child(UI.row(cap, o))

func _f_num(e: Dictionary, key: String, cap: String, lo: int, hi: int) -> void:
	var st := UI.stepper(lo, hi, 1)
	st[2].call(int(e.get(key, lo)))
	var upd := func(_t): e[key] = st[1].call(); _mark(); view.queue_redraw()
	st[3].text_changed.connect(upd)
	st[3].text_submitted.connect(upd)
	ent_form.add_child(UI.row(cap, st[0]))

# --- map page -----------------------------------------------------------------------------

func _build_map(page: VBoxContainer) -> void:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 150)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(sc)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(form)
	f_name = LineEdit.new()
	f_name.max_length = 24
	f_name.text_changed.connect(func(t):
		if not loading:
			m()["name"] = t
			map_pick.set_item_text(cur, "%s (%dx%d)" % [t, int(m()["w"]), int(m()["h"])])
			_mark())
	form.add_child(UI.row("Name", f_name))
	f_tileset = UI.option(Data.db.tilesets.keys())
	f_tileset.item_selected.connect(func(i):
		if loading:
			return
		m()["tileset"] = f_tileset.get_item_text(i)
		view.set_map(m(), ts())
		_fill_strip()
		_mark())
	form.add_child(UI.row("Tileset", f_tileset))
	f_w = UI.stepper(4, 200, 1)
	f_h = UI.stepper(4, 200, 1)
	form.add_child(UI.row("Width", f_w[0]))
	form.add_child(UI.row("Height", f_h[0]))
	form.add_child(UI.button("Resize (keeps top-left)", _resize, 38))
	form.add_child(UI.label("WILD MONSTERS (on encounter tiles)", 14))
	enc_rate = _enc_stepper(form, "rate", "Chance %", 0, 100)
	enc_min = _enc_stepper(form, "min", "Min foes", 1, 3)
	enc_max = _enc_stepper(form, "max", "Max foes", 1, 3)
	enc_lo = _enc_stepper(form, "lo", "Level from", 1, 99)
	enc_hi = _enc_stepper(form, "hi", "Level to", 1, 99)
	pool_box = VBoxContainer.new()
	form.add_child(pool_box)
	var pr := HBoxContainer.new()
	pool_pick = UI.option(species_ids.map(func(i): return Data.db.species[i]["name"]))
	pool_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr.add_child(pool_pick)
	pr.add_child(UI.button("Add", _pool_add, 38))
	form.add_child(pr)

func _enc_stepper(form: Control, key: String, cap: String, lo: int, hi: int) -> Array:
	var st := UI.stepper(lo, hi, 1)
	var upd := func(_t):
		if loading:
			return
		var enc: Dictionary = m()["encounters"]
		var v: int = st[1].call()
		match key:
			"lo":
				enc["lv"] = [v, maxi(v, int(enc.get("lv", [1, 1])[1]))]
			"hi":
				enc["lv"] = [mini(v, int(enc.get("lv", [1, 1])[0])), v]
			_:
				enc[key] = v
		_mark()
	st[3].text_changed.connect(upd)
	st[3].text_submitted.connect(upd)
	form.add_child(UI.row(cap, st[0]))
	return st

func _load_map_page() -> void:
	loading = true
	f_name.text = m()["name"]
	for i in f_tileset.item_count:
		if f_tileset.get_item_text(i) == m()["tileset"]:
			f_tileset.select(i)
	f_w[2].call(int(m()["w"]))
	f_h[2].call(int(m()["h"]))
	var enc: Dictionary = m().get("encounters", {})
	if enc.is_empty():
		m()["encounters"] = {"rate": 0, "min": 1, "max": 1, "lv": [1, 5], "pool": {}}
		enc = m()["encounters"]
	enc_rate[2].call(int(enc.get("rate", 0)))
	enc_min[2].call(int(enc.get("min", 1)))
	enc_max[2].call(int(enc.get("max", 1)))
	enc_lo[2].call(int(enc.get("lv", [1, 5])[0]))
	enc_hi[2].call(int(enc.get("lv", [1, 5])[1]))
	loading = false
	_show_pool()

func _show_pool() -> void:
	for c in pool_box.get_children():
		c.queue_free()
	var pool: Dictionary = m()["encounters"].get("pool", {})
	var total := 0
	for k in pool:
		total += int(pool[k])
	for k in pool:
		var h := HBoxContainer.new()
		var nm: String = Data.db.species[k]["name"] if Data.db.species.has(k) else k + "?"
		var l := UI.label("%s %d%%" % [nm, roundi(100.0 * int(pool[k]) / maxi(1, total))], 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		var st := UI.stepper(1, 100, 5)
		st[0].custom_minimum_size = Vector2(140, 0)
		st[0].size_flags_horizontal = 0
		st[2].call(int(pool[k]))
		var key: String = k
		var upd := func(_t): pool[key] = st[1].call(); _mark()
		st[3].text_submitted.connect(upd)
		st[3].text_changed.connect(upd)
		h.add_child(st[0])
		h.add_child(UI.button("X", func(): pool.erase(key); _show_pool(); _mark(), 36))
		pool_box.add_child(h)

func _pool_add() -> void:
	var enc: Dictionary = m()["encounters"]
	if not enc.has("pool"):
		enc["pool"] = {}
	var sid: String = species_ids[pool_pick.selected]
	enc["pool"][sid] = int(enc["pool"].get(sid, 0)) + 10
	_show_pool()
	_mark()

func _resize() -> void:
	_snapshot()
	M.resize(m(), f_w[1].call(), f_h[1].call(), 0)
	view.set_map(m(), ts())
	view.center_on(M.spawn(m()))
	map_pick.set_item_text(cur, "%s (%dx%d)" % [m()["name"], int(m()["w"]), int(m()["h"])])
	_mark("Resized to %dx%d (%d x %d screens)." % [int(m()["w"]), int(m()["h"]),
		ceili(int(m()["w"]) / float(M.SCREEN_W)), ceili(int(m()["h"]) / float(M.SCREEN_H))])

# --- save / walk --------------------------------------------------------------------------

func _check() -> Array:
	var db = DB.new()
	db.species = Data.db.species
	db.items = Data.db.items
	db.tilesets = Data.db.tilesets
	db.gates = Data.db.gates
	for mp in maps:
		db.maps[mp["id"]] = mp
	var out := []
	for mp in maps:
		out.append_array(M.validate(mp, db))
	return out

func _save() -> bool:
	var probs := _check()
	if not probs.is_empty():
		_mark("Not saved:\n- " + "\n- ".join(probs.slice(0, 4)))
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data/maps"))
	for mp in maps:
		var e: String = Data.save_json("maps/%s.json" % mp["id"], mp)
		if e != "":
			_mark(e)
			return false
	for id in removed:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://data/maps/%s.json" % id))
	removed = []
	Data.reload()
	_mark("Saved %d maps. Data check passed." % maps.size())
	return true

func _walk() -> void:
	if not _save():
		return
	Game.walk = {"map": m()["id"], "from_studio": true}
	Game.goto("res://scenes/walk.tscn")
