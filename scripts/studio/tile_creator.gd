## Tile Creator: tilesets of 32x32 tiles with GBC-style 4-colour palettes (max 8 per set).
## Tiles: browse the set, add/copy/delete/reorder, name, behaviour flags.
## Paint: pixel canvas with a 3x3 repeat preview (shows seams), palette per tile.
## Import: cut a screenshot into tiles, skip duplicates, match palettes (old tileset_slicer).
## Save writes data/tilesets/<id>.json and a PNG atlas in assets/art/tiles/.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const T = preload("res://scripts/core/tiles.gd")
const PixelCanvas = preload("res://scripts/studio/pixel_canvas.gd")
const FileBrowser = preload("res://scripts/studio/file_browser.gd")

var sets: Array = []        # working copies
var cur_set := 0
var cur_tile := 0
var loading := false
var removed: Array = []
var pages := {}
var page_btns := {}
var status_lbl: Label

var set_pick: OptionButton
var set_name: LineEdit
var atlas
var tile_name: LineEdit
var flag_boxes := {}
var tile_info: Label

var canvas
var preview: Control
var prev_tex: Texture2D
var pal_pick: OptionButton
var pickers: Array = []
var tool_btns := {}

var browser
var imp_view: Control
var imp_img: Image
var imp_tex: Texture2D
var imp_scale: OptionButton
var imp_off: Array = []
var imp_solid: CheckBox
var native: FileDialog

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	for id in Data.db.tilesets:
		sets.append(Data.db.tilesets[id].duplicate(true))
	if sets.is_empty():
		sets.append(T.new_tileset("overworld", "Overworld"))
	var top := HBoxContainer.new()
	set_pick = UI.option([])
	set_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_pick.item_selected.connect(func(i): _select_set(i))
	top.add_child(set_pick)
	for spec in [["New", _new_set], ["Copy", _copy_set], ["Del", _delete_set]]:
		top.add_child(UI.button(spec[0], spec[1], 40))
	add_child(top)
	var tabs := HBoxContainer.new()
	for p in ["Tiles", "Paint", "Import"]:
		var b := UI.button(p, _show_page.bind(p), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["Tiles", "Paint", "Import"]:
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 6)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("", 14, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	add_child(UI.button("SAVE TILESET", _save, 46))
	_build_tiles(pages["Tiles"])
	_build_paint(pages["Paint"])
	_build_import(pages["Import"])
	_refresh_sets()
	_select_set(0)
	_show_page("Tiles")

func ts() -> Dictionary:
	return sets[cur_set]

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	if p == "Paint":
		_load_canvas()

func _mark(msg: String = "Unsaved changes") -> void:
	status_lbl.text = msg

# --- tilesets -----------------------------------------------------------------------------

func _refresh_sets() -> void:
	set_pick.clear()
	for s in sets:
		set_pick.add_item("%s (%d tiles)" % [s["name"], s["tiles"].size()])
	set_pick.select(cur_set)

func _select_set(i: int) -> void:
	cur_set = clampi(i, 0, sets.size() - 1)
	set_pick.select(cur_set)
	loading = true
	set_name.text = ts()["name"]
	loading = false
	_refresh_palettes()
	atlas.invalidate()
	_select_tile(0)

func _uid(base: String) -> String:
	var ids := sets.map(func(s): return s["id"])
	if not base in ids:
		return base
	var n := 2
	while "%s_%d" % [base, n] in ids:
		n += 1
	return "%s_%d" % [base, n]

func _new_set() -> void:
	sets.append(T.new_tileset(_uid("tileset"), "New tiles"))
	_after_set_change(sets.size() - 1)

func _copy_set() -> void:
	var c: Dictionary = ts().duplicate(true)
	c["id"] = _uid(c["id"])
	c["name"] = String(c["name"]) + " copy"
	sets.append(c)
	_after_set_change(sets.size() - 1)

func _delete_set() -> void:
	if sets.size() <= 1:
		_mark("Keep at least one tileset.")
		return
	var id: String = ts()["id"]
	for m in Data.db.maps.values():
		if m.get("tileset", "") == id:
			_mark("Can't delete: map %s uses it." % m.get("name", m["id"]))
			return
	removed.append(id)
	sets.remove_at(cur_set)
	_after_set_change(mini(cur_set, sets.size() - 1))

func _after_set_change(i: int) -> void:
	_refresh_sets()
	_select_set(i)
	_mark()

# --- Tiles page ---------------------------------------------------------------------------

func _build_tiles(page: VBoxContainer) -> void:
	set_name = LineEdit.new()
	set_name.max_length = 24
	set_name.text_changed.connect(func(t):
		if not loading:
			ts()["name"] = t
			set_pick.set_item_text(cur_set, "%s (%d tiles)" % [t, ts()["tiles"].size()])
			_mark())
	page.add_child(UI.row("Set name", set_name))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 80)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	atlas = AtlasView.new()
	atlas.owner_tool = self
	atlas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atlas.tile_tapped.connect(func(i): _select_tile(i))
	atlas.tile_double.connect(func(i): _select_tile(i); _show_page("Paint"))
	scroll.add_child(atlas)
	var ops := HBoxContainer.new()
	for spec in [["+Tile", _add_tile], ["Dup", _dup_tile], ["Del", _del_tile], ["<", _move_tile.bind(-1)], [">", _move_tile.bind(1)]]:
		var b := UI.button(spec[0], spec[1], 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ops.add_child(b)
	page.add_child(ops)
	tile_name = LineEdit.new()
	tile_name.max_length = 20
	tile_name.text_changed.connect(func(t):
		if not loading:
			ts()["tiles"][cur_tile]["name"] = t
			_mark())
	tile_info = UI.label("", 13, UI.ACCENT)
	var nr := HBoxContainer.new()
	tile_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(tile_info)
	nr.add_child(tile_name)
	page.add_child(nr)
	var g := GridContainer.new()
	g.columns = 4
	for f in T.FLAGS:
		var c := Button.new()
		c.toggle_mode = true
		c.text = f
		c.tooltip_text = T.FLAGS[f]
		c.custom_minimum_size = Vector2(0, 34)
		c.add_theme_font_size_override("font_size", 13)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.toggled.connect(_set_flag.bind(f))
		flag_boxes[f] = c
		g.add_child(c)
	page.add_child(g)

func _select_tile(i: int) -> void:
	cur_tile = clampi(i, 0, ts()["tiles"].size() - 1)
	var t: Dictionary = ts()["tiles"][cur_tile]
	loading = true
	tile_name.text = t.get("name", "")
	tile_info.text = "#%d " % cur_tile
	for f in flag_boxes:
		flag_boxes[f].set_pressed_no_signal(t.get("flags", {}).get(f, false))
	loading = false
	atlas.selected = cur_tile
	atlas.queue_redraw()
	if pages["Paint"].visible:
		_load_canvas()

func _set_flag(on: bool, f: String) -> void:
	if loading:
		return
	var t: Dictionary = ts()["tiles"][cur_tile]
	if not t.has("flags"):
		t["flags"] = {}
	if on:
		t["flags"][f] = true
	else:
		t["flags"].erase(f)
	_mark()

func _add_tile() -> void:
	var pal := int(ts()["tiles"][cur_tile].get("pal", 0)) if not ts()["tiles"].is_empty() else 0
	ts()["tiles"].insert(cur_tile + 1, T.new_tile("tile_%d" % ts()["tiles"].size(), pal))
	_tiles_changed(cur_tile + 1)

func _dup_tile() -> void:
	var t: Dictionary = ts()["tiles"][cur_tile].duplicate(true)
	t["name"] = String(t["name"]) + "2"
	ts()["tiles"].insert(cur_tile + 1, t)
	_tiles_changed(cur_tile + 1)

func _del_tile() -> void:
	if ts()["tiles"].size() <= 1:
		return
	for m in Data.db.maps.values():
		if m.get("tileset", "") == ts()["id"]:
			_mark("Note: maps using this set shift tiles after #%d. Check them in the Map Creator." % cur_tile)
	ts()["tiles"].remove_at(cur_tile)
	_tiles_changed(mini(cur_tile, ts()["tiles"].size() - 1))

func _move_tile(d: int) -> void:
	var j := cur_tile + d
	if j < 0 or j >= ts()["tiles"].size():
		return
	var arr: Array = ts()["tiles"]
	var tmp = arr[cur_tile]
	arr[cur_tile] = arr[j]
	arr[j] = tmp
	_tiles_changed(j)

func _tiles_changed(sel: int) -> void:
	atlas.invalidate()
	set_pick.set_item_text(cur_set, "%s (%d tiles)" % [ts()["name"], ts()["tiles"].size()])
	_select_tile(sel)
	_mark()

# --- Paint page ---------------------------------------------------------------------------

func _build_paint(page: VBoxContainer) -> void:
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas = PixelCanvas.new()
	canvas.opaque_zero = true
	canvas.custom_minimum_size = Vector2(200, 170)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.painted.connect(_store_tile)
	canvas.picked.connect(func(i): _slot(i); _set_tool("pen"))
	h.add_child(canvas)
	var side := VBoxContainer.new()
	preview = Control.new()
	preview.custom_minimum_size = Vector2(96, 96)
	preview.draw.connect(_draw_preview)
	side.add_child(preview)
	side.add_child(UI.label("3x3 repeat", 12, UI.ACCENT))
	h.add_child(side)
	page.add_child(h)
	var tools := HBoxContainer.new()
	for spec in [["Pen", "pen"], ["Fill", "fill"], ["Pick", "pick"], ["Hand", "hand"]]:
		var b := UI.button(spec[0], _set_tool.bind(spec[1]), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		tool_btns[spec[1]] = b
		tools.add_child(b)
	var zb := UI.button("Zoom", _zoom, 38)
	zb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zb.add_theme_font_size_override("font_size", 14)
	tools.add_child(zb)
	page.add_child(tools)
	var t2 := HBoxContainer.new()
	for spec in [["Undo", _undo], ["Mirror", func(): canvas.mirror_x = not canvas.mirror_x; canvas.queue_redraw()],
			["Flip", func(): canvas.flip_h(); _store_tile()], ["<", _shift.bind(Vector2i.LEFT)], [">", _shift.bind(Vector2i.RIGHT)],
			["^", _shift.bind(Vector2i.UP)], ["v", _shift.bind(Vector2i.DOWN)]]:
		var b := UI.button(spec[0], spec[1], 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		t2.add_child(b)
	page.add_child(t2)
	var pr := HBoxContainer.new()
	pal_pick = UI.option([])
	pal_pick.custom_minimum_size = Vector2(96, 0)
	pal_pick.size_flags_horizontal = 0
	pal_pick.item_selected.connect(_set_tile_palette)
	pr.add_child(pal_pick)
	for i in 4:
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(0, 40)
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp.edit_alpha = false
		cp.toggle_mode = true
		cp.pressed.connect(_slot.bind(i))
		cp.color_changed.connect(_recolor.bind(i))
		pickers.append(cp)
		pr.add_child(cp)
	page.add_child(pr)
	_set_tool("pen")

func _zoom() -> void:
	canvas.set_zoom(canvas.zoom % 3 + 1)
	if canvas.zoom == 1:
		canvas.pan = Vector2.ZERO

func _undo() -> void:
	if canvas.undo():
		_store_tile()

## Shift wraps around, so seamless tiles stay seamless.
func _shift(d: Vector2i) -> void:
	canvas.push_undo()
	var n: int = canvas.grid_size
	var out := PackedByteArray()
	out.resize(canvas.px.size())
	for y in n:
		for x in n:
			out[y * n + x] = canvas.px[posmod(y - d.y, n) * n + posmod(x - d.x, n)]
	canvas.px = out
	canvas.queue_redraw()
	_store_tile()

func _refresh_palettes() -> void:
	pal_pick.clear()
	for i in ts()["palettes"].size():
		pal_pick.add_item("Pal %d" % (i + 1))
	if ts()["palettes"].size() < T.MAX_PALETTES:
		pal_pick.add_item("+ new")

func _load_canvas() -> void:
	var t: Dictionary = ts()["tiles"][cur_tile]
	var pal := int(t.get("pal", 0))
	canvas.colors = T.colors(ts(), pal)
	canvas.set_pixels(t["px"], T.SIZE)
	canvas.clear_undo()
	pal_pick.select(pal)
	for i in 4:
		pickers[i].color = canvas.colors[i]
	_slot(canvas.color_idx if canvas.color_idx < 4 else 1)
	_update_preview()

func _store_tile() -> void:
	ts()["tiles"][cur_tile]["px"] = canvas.get_pixels()
	atlas.invalidate_tile(cur_tile)
	_update_preview()
	_mark()

## Textures made inside a draw callback come out blank, so build it first.
func _update_preview() -> void:
	var img := T.tile_image(ts(), {"px": canvas.get_pixels(), "pal": ts()["tiles"][cur_tile].get("pal", 0)})
	prev_tex = ImageTexture.create_from_image(img)
	preview.queue_redraw()

func _draw_preview() -> void:
	if prev_tex == null:
		return
	var tex := prev_tex
	var s := preview.size.x / 3.0
	for y in 3:
		for x in 3:
			preview.draw_texture_rect(tex, Rect2(x * s, y * s, s, s), false)

func _slot(i: int) -> void:
	canvas.color_idx = clampi(i, 0, 3)
	for k in 4:
		pickers[k].set_pressed_no_signal(k == canvas.color_idx)

func _set_tool(t: String) -> void:
	canvas.tool = t
	for k in tool_btns:
		tool_btns[k].set_pressed_no_signal(k == t)

func _set_tile_palette(i: int) -> void:
	if i >= ts()["palettes"].size():
		# "+ new": copy the current palette so it can be changed separately
		ts()["palettes"].append(ts()["palettes"][int(ts()["tiles"][cur_tile].get("pal", 0))].duplicate())
		_refresh_palettes()
		i = ts()["palettes"].size() - 1
	ts()["tiles"][cur_tile]["pal"] = i
	atlas.invalidate_tile(cur_tile)
	_load_canvas()
	var users := 0
	for t in ts()["tiles"]:
		if int(t.get("pal", 0)) == i:
			users += 1
	_mark("Palette %d (used by %d tiles). Changing its colours changes all of them." % [i + 1, users])

func _recolor(c: Color, i: int) -> void:
	var pal := int(ts()["tiles"][cur_tile].get("pal", 0))
	ts()["palettes"][pal][i] = "#" + c.to_html(false)
	canvas.colors[i] = c
	canvas.queue_redraw()
	atlas.invalidate()
	_update_preview()
	_mark()

# --- Import page --------------------------------------------------------------------------

func _build_import(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	for spec in [["Phone files", func(): imp_view.visible = false; browser.open()], ["System picker", _open_native]]:
		var b := UI.button(spec[0], spec[1], 42)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	page.add_child(row)
	browser = FileBrowser.new()
	browser.visible = false
	browser.file_chosen.connect(load_import)
	browser.closed.connect(func(): browser.visible = false; imp_view.visible = true)
	page.add_child(browser)
	imp_view = Control.new()
	imp_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	imp_view.custom_minimum_size = Vector2(0, 90)
	imp_view.clip_contents = true
	imp_view.draw.connect(_draw_import)
	page.add_child(imp_view)
	imp_scale = UI.option(["1x size", "2x size", "3x size", "4x size"])
	imp_scale.item_selected.connect(func(_i): imp_view.queue_redraw())
	for k in 2:
		var st := UI.stepper(0, T.SIZE - 1, 1)
		st[3].text_changed.connect(func(_t): imp_view.queue_redraw())
		st[3].text_submitted.connect(func(_t): imp_view.queue_redraw())
		imp_off.append(st)
		page.add_child(UI.row("Offset " + ["x", "y"][k], st[0]))
	var ir := HBoxContainer.new()
	imp_scale.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ir.add_child(imp_scale)
	imp_solid = CheckBox.new()
	imp_solid.text = "solid"
	ir.add_child(imp_solid)
	var go := UI.button("Import", _do_import, 42)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ir.add_child(go)
	page.add_child(ir)

func _open_native() -> void:
	if native == null:
		native = FileDialog.new()
		native.use_native_dialog = true
		native.access = FileDialog.ACCESS_FILESYSTEM
		native.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		native.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
		native.file_selected.connect(load_import)
		add_child(native)
	native.popup_centered_ratio(0.9)

func load_import(path: String) -> void:
	var img := Image.load_from_file(path)
	browser.visible = false
	imp_view.visible = true
	if img == null or img.is_empty():
		_mark("Couldn't open that picture.")
		return
	imp_img = img
	imp_tex = ImageTexture.create_from_image(img)
	# guess the screen scale: our game screen is 320 wide
	var guess := clampi(img.get_width() / 320, 1, 4) if img.get_width() % 320 == 0 else 1
	imp_scale.select(guess - 1)
	imp_view.queue_redraw()
	_mark("%s: %dx%d. Check the grid lines up with the tiles, then Import." % [path.get_file(), img.get_width(), img.get_height()])

func _draw_import() -> void:
	imp_view.draw_rect(Rect2(Vector2.ZERO, imp_view.size), Color8(8, 14, 18))
	if imp_tex == null:
		imp_view.draw_string(get_theme_default_font(), Vector2(10, 30), "Pick a screenshot or tile sheet", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.ACCENT)
		return
	var isz := Vector2(imp_img.get_width(), imp_img.get_height())
	var s := minf(imp_view.size.x / isz.x, imp_view.size.y / isz.y)
	var o := (imp_view.size - isz * s) / 2.0
	imp_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	imp_view.draw_texture_rect(imp_tex, Rect2(o, isz * s), false)
	var cell := T.SIZE * (imp_scale.selected + 1) * s
	var off := Vector2(imp_off[0][1].call(), imp_off[1][1].call()) * (imp_scale.selected + 1) * s
	if cell < 3:
		return
	var gc := Color(1, 0.85, 0.3, 0.55)
	var x := o.x + off.x
	while x <= o.x + isz.x * s + 0.5:
		imp_view.draw_line(Vector2(x, o.y), Vector2(x, o.y + isz.y * s), gc)
		x += cell
	var y := o.y + off.y
	while y <= o.y + isz.y * s + 0.5:
		imp_view.draw_line(Vector2(o.x, y), Vector2(o.x + isz.x * s, y), gc)
		y += cell

func _do_import() -> void:
	if imp_img == null:
		_mark("Pick a picture first.")
		return
	var flags := {"solid": true} if imp_solid.button_pressed else {}
	var before: int = ts()["tiles"].size()
	var r := T.import_image(ts(), imp_img, imp_scale.selected + 1, Vector2i(imp_off[0][1].call(), imp_off[1][1].call()), flags)
	var msg := "Imported %d new tiles from %d cells (%d duplicates skipped)." % [r["added"], r["cells"], r["duplicates"]]
	if r["reduced"] > 0:
		msg += " %d tiles had more than 4 colours and were reduced." % r["reduced"]
	if r["palette_full"]:
		msg += " Palettes were full (8), so some tiles use the closest one."
	_refresh_palettes()
	atlas.invalidate()
	_select_tile(before if r["added"] > 0 else cur_tile)
	set_pick.set_item_text(cur_set, "%s (%d tiles)" % [ts()["name"], ts()["tiles"].size()])
	_mark(msg)

# --- Save ---------------------------------------------------------------------------------

func _save() -> void:
	for s in sets:
		var probs := T.validate(s)
		if not probs.is_empty():
			_mark("Not saved:\n- " + "\n- ".join(probs.slice(0, 4)))
			return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data/tilesets"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/art/tiles"))
	for s in sets:
		var e: String = Data.save_json("tilesets/%s.json" % s["id"], s)
		if e != "":
			_mark(e)
			return
		T.atlas_image(s).save_png(ProjectSettings.globalize_path("res://assets/art/tiles/%s.png" % s["id"]))
	for id in removed:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://data/tilesets/%s.json" % id))
	removed = []
	Data.reload()
	_mark("Saved %d tilesets (+ PNG atlases in assets/art/tiles)." % sets.size())

## Grid of all tiles in the set. Tap to select, double-tap to paint.
class AtlasView extends Control:
	signal tile_tapped(i: int)
	signal tile_double(i: int)
	const TT = preload("res://scripts/core/tiles.gd")
	const COLS := 8
	var owner_tool
	var selected := 0
	var texes := {}

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	func invalidate() -> void:
		texes.clear()
		_resize()
		queue_redraw()

	func invalidate_tile(i: int) -> void:
		texes.erase(i)
		queue_redraw()

	func _cell() -> float:
		return floorf(maxf(size.x, 200) / COLS)

	func _resize() -> void:
		var n: int = owner_tool.ts()["tiles"].size()
		custom_minimum_size = Vector2(0, ceili(n / float(COLS)) * _cell() + 2)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			_resize()

	func _draw() -> void:
		var tsd: Dictionary = owner_tool.ts()
		var c := _cell()
		for i in tsd["tiles"].size():
			if not texes.has(i):
				texes[i] = ImageTexture.create_from_image(TT.tile_image(tsd, tsd["tiles"][i]))
			var r := Rect2((i % COLS) * c + 1, (i / COLS) * c + 1, c - 2, c - 2)
			draw_texture_rect(texes[i], r, false)
			if tsd["tiles"][i].get("flags", {}).get("solid", false):
				draw_rect(Rect2(r.position, Vector2(6, 6)), Color8(220, 80, 80))
			if tsd["tiles"][i].get("flags", {}).get("encounter", false):
				draw_rect(Rect2(r.position + Vector2(7, 0), Vector2(6, 6)), Color8(240, 200, 60))
		var sr := Rect2((selected % COLS) * c, (selected / COLS) * c, c, c)
		draw_rect(sr, Color8(255, 210, 90), false, 3.0)

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
			var c := _cell()
			var i := int(ev.position.y / c) * COLS + int(ev.position.x / c)
			if i >= 0 and i < owner_tool.ts()["tiles"].size():
				if ev.double_click:
					tile_double.emit(i)
				else:
					tile_tapped.emit(i)
