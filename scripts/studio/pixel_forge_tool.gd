## Pixel Forge (Studio): 1 Source -> 2 Forge -> 3 Edit & Save.
## Source: browse phone pictures (thumbnail pages, like the old ThumbnailFileBrowser), the system
## picker, or an existing monster sprite; drag a crop box; "Find sprites" slices a sheet.
## Forge: two live previews (clean / outlined, like engine H) with size, colours, background
## tolerance (+auto), cleanup, contrast. Edit: paint on the pixel canvas, then save a PNG and
## optionally give it to a monster.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const Forge = preload("res://scripts/core/pixel_forge.gd")
const PixelCanvas = preload("res://scripts/studio/pixel_canvas.gd")
const FileBrowser = preload("res://scripts/studio/file_browser.gd")


var pages := {}
var page_tabs: HBoxContainer
var page_btns := {}
var status_lbl: Label

# source
var src_img: Image
var src_name := "sprite"
var crop_view
var browser
var sheet_boxes: Array = []
var sheet_i := -1
var from_mon: BigOption
var native: FileDialog

# forge
var opts := Forge.default_opts()
var prev_clean: TextureRect
var prev_line: TextureRect
var res_clean := {}
var res_line := {}
var tol_slider: HSlider
var tol_lbl: Label
var colors_st: Array
var size_opt: BigOption
var for_mon: BigOption
var clean_opt: BigOption
var align_opt: BigOption
var contrast: HSlider
var debounce: Timer

# edit
var canvas
var swatches: Array = []
var pickers: Array = []
var pal: Array = []
var tool_btns := {}
var name_edit: LineEdit
var assign: BigOption
var assign_ids: Array = []
var confirm_overwrite := ""
var pal_base: Array = []      # colours before the Hue/Sat/Light shift
var shift_sl := {}            # hue | sat | lit -> HSlider
var back_btn: Button
var tool_rows: VBoxContainer
var sheet_colours: VBoxContainer
var sheet_save: VBoxContainer
var mirror_btn: Button

signal focus(on: bool)    # the editor wants the whole screen
var back_id := ""

signal back_to_monsters(id: String)

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var tabs := HBoxContainer.new()
	page_tabs = tabs
	for p in ["1 Source", "2 Forge", "3 Edit"]:
		var b := UI.button(p, _show_page.bind(p), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["1 Source", "2 Forge", "3 Edit"]:
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 6)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("Pick a picture: your own drawing, a photo, or a sheet.", 14, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	debounce = Timer.new()
	debounce.one_shot = true
	debounce.wait_time = 0.3
	debounce.timeout.connect(_run_forge)
	add_child(debounce)
	_build_source(pages["1 Source"])
	_build_forge(pages["2 Forge"])
	_build_edit(pages["3 Edit"])
	_show_page("1 Source")

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	# the editor takes the whole screen: hide the page tabs (the Studio hides its own bars)
	page_tabs.visible = p != "3 Edit"
	focus.emit(p == "3 Edit")
	if p == "2 Forge" and src_img != null and res_clean.is_empty():
		_run_forge()

func _say(msg: String) -> void:
	status_lbl.text = msg

# --- 1 Source -----------------------------------------------------------------------------

func _build_source(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	for spec in [["Phone files", _open_browser], ["System picker", _open_native]]:
		var b := UI.button(spec[0], spec[1], 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	page.add_child(row)
	var mr := HBoxContainer.new()
	from_mon = UI.option(["From a monster..."])
	from_mon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	from_mon.item_selected.connect(_load_monster_sprite)
	mr.add_child(from_mon)
	page.add_child(mr)

	browser = FileBrowser.new()
	browser.visible = false
	browser.file_chosen.connect(load_file)
	browser.closed.connect(func(): browser.visible = false; crop_view.visible = true)
	page.add_child(browser)

	crop_view = CropView.new()
	crop_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	crop_view.custom_minimum_size = Vector2(0, 200)
	crop_view.changed.connect(func():
		opts["crop"] = crop_view.crop
		res_clean = {})
	page.add_child(crop_view)
	var cr := HBoxContainer.new()
	for spec in [["Full", _crop_full], ["Find sprites", _find_sprites], ["Next >", _next_sprite]]:
		var b := UI.button(spec[0], spec[1], 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cr.add_child(b)
	page.add_child(cr)
	page.add_child(UI.button("Forge it  >", func(): _show_page("2 Forge"), 44))
	_fill_monster_list()

func _fill_monster_list() -> void:
	from_mon.clear()
	from_mon.add_item("From a monster...")
	assign_ids = Data.db.species.keys()
	assign_ids.sort()
	for id in assign_ids:
		from_mon.add_item(Data.db.species[id]["name"])

func set_source(img: Image, name_hint: String) -> void:
	if img == null or img.is_empty():
		_say("Couldn't open that picture.")
		return
	src_img = img
	src_name = name_hint.get_basename().to_lower().replace(" ", "_").substr(0, 20)
	if src_name == "":
		src_name = "sprite"
	sheet_boxes = []
	sheet_i = -1
	opts["crop"] = Rect2(0, 0, 1, 1)
	opts["bg_tol"] = Forge.auto_tolerance(Forge.prepare(img))
	if tol_slider:
		tol_slider.set_value_no_signal(opts["bg_tol"])
		tol_lbl.text = str(opts["bg_tol"])
	crop_view.set_image(img)
	crop_view.crop = opts["crop"]
	browser.visible = false
	crop_view.visible = true
	res_clean = {}
	name_edit.text = src_name
	_say("%s: %dx%d. Drag the box to crop, or Find sprites on a sheet." % [name_hint.get_file(), img.get_width(), img.get_height()])

func load_file(path: String) -> void:
	var img := Image.load_from_file(path)
	set_source(img, path.get_file())

func _load_monster_sprite(i: int) -> void:
	if i <= 0:
		return
	from_mon.select(0)
	edit_monster(assign_ids[i - 1], false)

## Open a monster's current sprite straight in the editor (used by the Monster Creator too).
func edit_monster(id: String, from_creator: bool = true) -> void:
	_fill_monster_list()
	_refill_assign()
	if not Data.db.species.has(id):
		_say("Save that monster first.")
		return
	var sp: Dictionary = Data.db.species[id]
	var tex: Texture2D = Data.texture(sp.get("sprite", ""))
	back_id = id if from_creator else ""
	back_btn.visible = back_id != ""
	if tex == null:
		_say("That monster has no sprite yet.")
		return
	var img := tex.get_image()
	# Already pixel art: skip forging, go straight to the editor.
	var d := Forge.from_image(img)
	_to_editor(d["px"], d["size"], d["palette"])
	name_edit.text = String(sp.get("sprite", "")).get_file().get_basename()
	assign.select(assign_ids.find(id) + 1)
	for_mon.select(assign_ids.find(id) + 1)
	size_opt.select([64, 96, 128].find(Forge.sprite_px(sp)))
	opts["size"] = Forge.sprite_px(sp)
	src_img = img
	crop_view.set_image(img)
	_show_page("3 Edit")
	_say("Editing %s. Recolour with Hue/Sat/Light or tap a colour; Save keeps it, Save variant makes a copy." % sp["name"])

func _refill_assign() -> void:
	var keep := assign.selected
	assign.clear()
	assign.add_item("(no monster)")
	for id in assign_ids:
		assign.add_item("for " + Data.db.species[id]["name"])
	assign.select(clampi(keep, 0, assign.item_count - 1))

func _open_native() -> void:
	if native == null:
		native = FileDialog.new()
		native.use_native_dialog = true
		native.access = FileDialog.ACCESS_FILESYSTEM
		native.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		native.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
		native.file_selected.connect(load_file)
		add_child(native)
	native.popup_centered_ratio(0.9)

func _open_browser() -> void:
	crop_view.visible = false
	browser.open()

func _crop_full() -> void:
	crop_view.crop = Rect2(0, 0, 1, 1)
	crop_view.queue_redraw()
	crop_view.changed.emit()

func _find_sprites() -> void:
	if src_img == null:
		return
	sheet_boxes = Forge.find_sprites(src_img, int(opts["bg_tol"]))
	sheet_i = -1
	crop_view.boxes = sheet_boxes
	if sheet_boxes.size() <= 1:
		_say("Found %d sprite%s." % [sheet_boxes.size(), "" if sheet_boxes.size() == 1 else "s"])
		if sheet_boxes.size() == 1:
			_next_sprite()
		return
	_say("Found %d sprites. Tap Next to step through them." % sheet_boxes.size())
	_next_sprite()

func _next_sprite() -> void:
	if sheet_boxes.is_empty():
		return
	sheet_i = (sheet_i + 1) % sheet_boxes.size()
	crop_view.crop = sheet_boxes[sheet_i]
	crop_view.queue_redraw()
	crop_view.changed.emit()
	name_edit.text = "%s_%d" % [src_name, sheet_i + 1]
	_say("Sprite %d of %d." % [sheet_i + 1, sheet_boxes.size()])

# --- 2 Forge ------------------------------------------------------------------------------

func _build_forge(page: VBoxContainer) -> void:
	var pv := HBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	for which in ["clean", "outline"]:
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t := TextureRect.new()
		t.custom_minimum_size = Vector2(150, 150)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var bgp := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color8(200, 208, 176)
		bgp.add_theme_stylebox_override("panel", sb)
		bgp.custom_minimum_size = Vector2(150, 150)
		bgp.add_child(t)
		t.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.add_child(bgp)
		v.add_child(UI.button("Use clean" if which == "clean" else "Use outlined", _use.bind(which), 40))
		pv.add_child(v)
		if which == "clean":
			prev_clean = t
		else:
			prev_line = t
	page.add_child(pv)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(form)
	for_mon = UI.option(["(no monster)"] + assign_ids.map(func(i): return Data.db.species[i]["name"]))
	for_mon.item_selected.connect(_pick_for_monster)
	form.add_child(UI.row("For monster", for_mon))
	size_opt = UI.option(["64 x 64 (small)", "96 x 96 (medium)", "128 x 128 (large)"])
	size_opt.select(1)
	size_opt.item_selected.connect(func(i): opts["size"] = [64, 96, 128][i]; _queue())
	form.add_child(UI.row("Sprite box", size_opt))
	colors_st = UI.stepper(2, Forge.MAX_COLORS, 1)
	colors_st[2].call(Forge.MAX_COLORS)
	colors_st[3].text_changed.connect(func(_t): opts["colors"] = colors_st[1].call(); _queue())
	colors_st[3].text_submitted.connect(func(_t): opts["colors"] = colors_st[1].call(); _queue())
	form.add_child(UI.row("Colours", colors_st[0]))
	var tr := HBoxContainer.new()
	tol_slider = HSlider.new()
	tol_slider.min_value = 0
	tol_slider.max_value = 100
	tol_slider.value = opts["bg_tol"]
	tol_slider.custom_minimum_size = Vector2(0, 40)
	tol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tol_slider.value_changed.connect(func(v): opts["bg_tol"] = int(v); tol_lbl.text = str(int(v)); _queue())
	tr.add_child(tol_slider)
	tol_lbl = UI.label(str(opts["bg_tol"]), 15)
	tol_lbl.custom_minimum_size = Vector2(28, 0)
	tr.add_child(tol_lbl)
	tr.add_child(UI.button("Auto", _auto_tol, 40))
	form.add_child(UI.row("Background", tr))
	var src_opt := UI.option(["Pixel art", "Painting / photo"])
	src_opt.item_selected.connect(func(i): opts["source"] = ["pixel", "paint"][i]; _queue())
	form.add_child(UI.row("Source is", src_opt))
	clean_opt = UI.option(["0 off", "1 tidy", "2 strong"])
	clean_opt.select(1)
	clean_opt.item_selected.connect(func(i): opts["cleanup"] = i; _queue())
	form.add_child(UI.row("Cleanup", clean_opt))
	align_opt = UI.option(["bottom", "center"])
	align_opt.item_selected.connect(func(i): opts["align"] = ["bottom", "center"][i]; _queue())
	form.add_child(UI.row("Stand on", align_opt))
	contrast = HSlider.new()
	contrast.min_value = -50
	contrast.max_value = 80
	contrast.value = 0
	contrast.custom_minimum_size = Vector2(0, 40)
	contrast.value_changed.connect(func(v): opts["contrast"] = int(v); _queue())
	form.add_child(UI.row("Contrast", contrast))

## Picking the monster sets its size (rookies small, bosses fill the box) and the save target.
func _pick_for_monster(i: int) -> void:
	assign.select(i)
	if i <= 0:
		return
	var sp: Dictionary = Data.db.species[assign_ids[i - 1]]
	var n := Forge.sprite_px(sp)
	size_opt.select([64, 96, 128].find(n))
	opts["size"] = n
	opts["fill"] = 100
	_queue()
	name_edit.text = String(sp.get("sprite", "")).get_file().get_basename() if sp.get("sprite", "") != "" else sp["id"]

func _queue() -> void:
	debounce.start()

func _auto_tol() -> void:
	if src_img == null:
		return
	var t := Forge.auto_tolerance(Forge.prepare(src_img, opts["crop"]))
	tol_slider.value = t

func _run_forge() -> void:
	if src_img == null:
		_say("Pick a picture first.")
		return
	var o := opts.duplicate()
	o["outline"] = false
	res_clean = Forge.forge(src_img, o)
	o["outline"] = true
	res_line = Forge.forge(src_img, o)
	if res_clean["error"] != "":
		prev_clean.texture = null
		prev_line.texture = null
		_say(res_clean["error"])
		return
	prev_clean.texture = ImageTexture.create_from_image(res_clean["image"])
	prev_line.texture = ImageTexture.create_from_image(res_line["image"])
	_say("Tap Use under the one you like. Slide Background if bits are missing or extra.")

func _use(which: String) -> void:
	if res_clean.is_empty():
		_run_forge()
	var r: Dictionary = res_clean if which == "clean" else res_line
	if r.is_empty() or r.get("error", "") != "":
		return
	_to_editor(r["px"], r["size"], r["palette"])
	_show_page("3 Edit")
	_say("Touch up, then Save.")

# --- 3 Edit & Save ------------------------------------------------------------------------

func _build_edit(page: VBoxContainer) -> void:
	# Full-screen editor laid out like a phone sprite app: a top bar, a big canvas, then tool
	# rows and a big palette at the bottom. Colours and Save open sheets in place of the tools.
	page.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 3)
	for spec in [["< BACK", _leave_edit], ["COLOURS", _open_sheet.bind("colours")], ["SAVE", _open_sheet.bind("save")],
			["GRID", _toggle_grid]]:
		var b := _ebtn(spec[0], spec[1], 40)
		top.add_child(b)
	page.add_child(top)

	canvas = PixelCanvas.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(0, 260)
	canvas.picked.connect(func(i):
		_slot(i)
		_set_tool("pen"))
	page.add_child(canvas)

	tool_rows = VBoxContainer.new()
	tool_rows.add_theme_constant_override("separation", 3)
	page.add_child(tool_rows)
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 3)
	r1.add_child(_ebtn("UNDO", func(): canvas.undo(), 42))
	for spec in [["PEN", "pen"], ["FILL", "fill"], ["GET", "pick"], ["HAND", "hand"]]:
		var b := _ebtn(spec[0], _set_tool.bind(spec[1]), 42)
		b.toggle_mode = true
		tool_btns[spec[1]] = b
		r1.add_child(b)
	tool_rows.add_child(r1)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 3)
	mirror_btn = _ebtn("MIRR", _toggle_mirror, 42)
	mirror_btn.toggle_mode = true
	for b in [_ebtn("OUTLN", _auto_outline, 42), mirror_btn, _ebtn("FLIP", func(): canvas.flip_h(), 42),
			_ebtn("-", _zoom_by.bind(-1), 42), _ebtn("+", _zoom_by.bind(1), 42)]:
		r2.add_child(b)
	tool_rows.add_child(r2)
	var r3 := HBoxContainer.new()
	r3.add_theme_constant_override("separation", 3)
	for i in Forge.MAX_COLORS + 1:
		var sb := Button.new()
		sb.custom_minimum_size = Vector2(0, 50)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.focus_mode = Control.FOCUS_NONE
		sb.text = "T" if i == 0 else ""
		sb.add_theme_font_size_override("font_size", 20)
		sb.pressed.connect(_slot.bind(i))
		swatches.append(sb)
		r3.add_child(sb)
	tool_rows.add_child(r3)

	# --- Colours sheet
	sheet_colours = VBoxContainer.new()
	sheet_colours.add_theme_constant_override("separation", 6)
	sheet_colours.visible = false
	page.add_child(sheet_colours)
	sheet_colours.add_child(UI.label("Tap a colour to change it.", 14, UI.ACCENT))
	var sw := HBoxContainer.new()
	for i in Forge.MAX_COLORS:
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(0, 44)
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp.edit_alpha = false
		cp.color_changed.connect(_recolor.bind(i + 1))
		pickers.append(cp)
		sw.add_child(cp)
	sheet_colours.add_child(sw)
	for spec in [["Hue", "hue", -180.0, 180.0, 0.0], ["Sat", "sat", 0.0, 2.0, 1.0], ["Light", "lit", 0.5, 1.5, 1.0]]:
		var rc := HBoxContainer.new()
		var lb := UI.label(spec[0], 15)
		lb.custom_minimum_size = Vector2(52, 0)
		rc.add_child(lb)
		var sl := HSlider.new()
		sl.min_value = spec[2]
		sl.max_value = spec[3]
		sl.step = 0.01 if spec[1] != "hue" else 1.0
		sl.value = spec[4]
		sl.custom_minimum_size = Vector2(0, 40)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.value_changed.connect(func(_v): _apply_shift())
		shift_sl[spec[1]] = sl
		rc.add_child(sl)
		sheet_colours.add_child(rc)
	var rb := HBoxContainer.new()
	for spec in [["Random", _random_shift], ["Reset", _reset_shift], ["Done", _close_sheets]]:
		rb.add_child(_ebtn(spec[0], spec[1], 44))
	sheet_colours.add_child(rb)

	# --- Save sheet
	sheet_save = VBoxContainer.new()
	sheet_save.add_theme_constant_override("separation", 6)
	sheet_save.visible = false
	page.add_child(sheet_save)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "file name"
	name_edit.max_length = 24
	name_edit.custom_minimum_size = Vector2(0, 44)
	sheet_save.add_child(name_edit)
	assign = UI.option(["(no monster)"])
	sheet_save.add_child(assign)
	for id in assign_ids:
		assign.add_item("for " + Data.db.species[id]["name"])
	var sv := HBoxContainer.new()
	for spec in [["SAVE SPRITE", _save], ["SAVE VARIANT", _save_variant]]:
		sv.add_child(_ebtn(spec[0], spec[1], 48))
	sheet_save.add_child(sv)
	var bk := HBoxContainer.new()
	back_btn = _ebtn("< Monsters", func(): back_to_monsters.emit(back_id), 44)
	back_btn.visible = false
	bk.add_child(back_btn)
	bk.add_child(_ebtn("Done", _close_sheets, 44))
	sheet_save.add_child(bk)

	_to_editor("0".repeat(96 * 96), 96, [Color8(24, 20, 32), Color8(52, 48, 72), Color8(80, 76, 104), Color8(110, 108, 136),
		Color8(142, 140, 166), Color8(176, 174, 196), Color8(210, 208, 226), Color8(244, 242, 250)])
	_set_tool("pen")

func _ebtn(text: String, cb: Callable, h: int) -> Button:
	var b := UI.button(text, cb, h)
	b.add_theme_font_size_override("font_size", 15)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	return b

func _open_sheet(which: String) -> void:
	var opening := not (sheet_colours.visible if which == "colours" else sheet_save.visible)
	_close_sheets()
	if not opening:
		return
	tool_rows.visible = false
	sheet_colours.visible = which == "colours"
	sheet_save.visible = which == "save"

func _close_sheets() -> void:
	sheet_colours.visible = false
	sheet_save.visible = false
	tool_rows.visible = true

func _toggle_grid() -> void:
	canvas.show_grid = not canvas.show_grid
	canvas.queue_redraw()

func _zoom_by(d: int) -> void:
	canvas.set_zoom(canvas.zoom + d)
	if canvas.zoom == 1:
		canvas.pan = Vector2.ZERO
		canvas.queue_redraw()
	elif canvas.tool != "hand":
		_say("Zoom %dx - HAND to move around." % canvas.zoom)

func _leave_edit() -> void:
	_close_sheets()
	if back_id != "":
		back_to_monsters.emit(back_id)
	else:
		_show_page("2 Forge" if src_img != null else "1 Source")

## Paint the palette buttons with the current colours and mark the selected one.
func _refresh_swatches() -> void:
	for i in swatches.size():
		var b: Button = swatches[i]
		var col: Color = Color8(255, 0, 255) if i == 0 else (pal[i - 1] if i - 1 < pal.size() else Color.BLACK)
		var used: bool = i == 0 or not pickers[i - 1].disabled
		b.visible = used
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = col
			var sel: bool = i == canvas.color_idx
			sb.set_border_width_all(4 if sel else 1)
			sb.border_color = Color.WHITE if sel else Color(0, 0, 0, 0.6)
			b.add_theme_stylebox_override(st, sb)
		b.add_theme_color_override("font_color", Color.WHITE if col.get_luminance() < 0.6 else Color.BLACK)

func _to_editor(px: String, size: int, palette: Array) -> void:
	pal = palette.duplicate()
	while pal.size() < Forge.MAX_COLORS:
		pal.append(Color8(232, 232, 240))
	canvas.colors = [Color.TRANSPARENT] + pal
	canvas.set_pixels(px, size)
	canvas.clear_undo()
	pal_base = pal.duplicate()
	for k in shift_sl:
		shift_sl[k].set_value_no_signal(0.0 if k == "hue" else 1.0)
	for i in Forge.MAX_COLORS:
		pickers[i].color = pal[i]
		pickers[i].disabled = i >= palette.size()
	_slot(1 if palette.size() < 2 else 2)

func _slot(i: int) -> void:
	canvas.color_idx = i
	_refresh_swatches()

func _recolor(c: Color, i: int) -> void:
	pal[i - 1] = c
	canvas.colors[i] = c
	canvas.queue_redraw()
	_refresh_swatches()
	# A hand-picked colour becomes the new starting point for the sliders.
	pal_base = pal.duplicate()
	for k in shift_sl:
		shift_sl[k].set_value_no_signal(0.0 if k == "hue" else 1.0)

## Shift every colour's hue / saturation / brightness from pal_base (quick palette swaps).
static func shift_color(c: Color, hue_deg: float, sat: float, lit: float) -> Color:
	return Color.from_hsv(fposmod(c.h + hue_deg / 360.0, 1.0), clampf(c.s * sat, 0.0, 1.0), clampf(c.v * lit, 0.0, 1.0))

func _apply_shift() -> void:
	if pal_base.is_empty():
		return
	for i in pal_base.size():
		if i == 0 and pal_base[0].v < 0.2:
			continue  # keep the near-black outline as it is
		pal[i] = shift_color(pal_base[i], shift_sl["hue"].value, shift_sl["sat"].value, shift_sl["lit"].value)
		canvas.colors[i + 1] = pal[i]
		pickers[i].color = pal[i]
	_refresh_swatches()
	canvas.queue_redraw()

func _random_shift() -> void:
	shift_sl["hue"].set_value_no_signal(fposmod(randf_range(30, 330) + 180.0, 360.0) - 180.0)  # never ~0: a visible change
	shift_sl["sat"].set_value_no_signal(randf_range(0.7, 1.4))
	shift_sl["lit"].set_value_no_signal(randf_range(0.85, 1.15))
	_apply_shift()

func _reset_shift() -> void:
	for k in shift_sl:
		shift_sl[k].set_value_no_signal(0.0 if k == "hue" else 1.0)
	_apply_shift()

func _set_tool(t: String) -> void:
	canvas.tool = t
	for k in tool_btns:
		tool_btns[k].set_pressed_no_signal(k == t)

func _cycle_zoom() -> void:
	canvas.set_zoom(canvas.zoom % 3 + 1)
	if canvas.zoom == 1:
		canvas.pan = Vector2.ZERO
	elif canvas.tool != "hand":
		_say("Zoom %dx - use Hand to move around." % canvas.zoom)

func _toggle_mirror() -> void:
	canvas.mirror_x = not canvas.mirror_x
	mirror_btn.set_pressed_no_signal(canvas.mirror_x)
	canvas.queue_redraw()

func _auto_outline() -> void:
	canvas.push_undo()
	var idx := PackedByteArray(canvas.px)
	canvas.px = Forge.add_outline(idx, canvas.grid_size, 1)
	canvas.queue_redraw()

func _used_palette() -> Array:
	var n := 0
	for i in Forge.MAX_COLORS:
		if not pickers[i].disabled:
			n = i + 1
	return pal.slice(0, maxi(n, 1))

## Save the current colours as a new sprite file, leaving the original (and its monster) alone.
func _save_variant() -> void:
	var base := name_edit.text.strip_edges().to_lower().replace(" ", "_")
	if base == "":
		base = "sprite"
	var m := RegEx.create_from_string("_v\\d+$").search(base)
	if m:
		base = base.substr(0, m.get_start())
	var n := 2
	while FileAccess.file_exists("res://assets/art/monsters/%s_v%d.png" % [base, n]):
		n += 1
	name_edit.text = "%s_v%d" % [base, n]
	assign.select(0)
	_save()
	if FileAccess.file_exists("res://assets/art/monsters/%s.png" % name_edit.text):
		_say("Saved variant %s.png. To use it: Monsters > Copy a monster, then pick this sprite." % name_edit.text)

func _save() -> void:
	var nm := name_edit.text.strip_edges().to_lower().replace(" ", "_")
	if nm == "" or not nm.is_valid_filename():
		_say("Give the sprite a file name (letters, numbers, _).")
		return
	var px: String = canvas.get_pixels()
	if px.count("0") == px.length():
		_say("The canvas is empty.")
		return
	var path := "res://assets/art/monsters/%s.png" % nm
	var mon_id: String = assign_ids[assign.selected - 1] if assign.selected > 0 else ""
	var own_sprite: String = Data.db.species[mon_id].get("sprite", "") if mon_id != "" else ""
	if FileAccess.file_exists(path) and confirm_overwrite != path and own_sprite != path:
		confirm_overwrite = path
		_say("%s.png already exists. Tap Save again to replace it." % nm)
		return
	confirm_overwrite = ""
	var img := Forge.to_image(px, canvas.grid_size, pal)
	var err := img.save_png(ProjectSettings.globalize_path(path))
	if err != OK:
		_say("Couldn't save (error %d)." % err)
		return
	Data.forget_texture(path)
	var msg := "Saved %s.png (%dx%d)." % [nm, canvas.grid_size, canvas.grid_size]
	if mon_id != "":
		var sp: Dictionary = Data.db.species[mon_id].duplicate(true)
		sp["sprite"] = path
		var e2: String = Data.save_json("species/%s.json" % mon_id, sp)
		if e2 != "":
			_say(e2)
			return
		Data.reload()
		msg += " %s now uses it." % sp["name"]
	_say(msg)

## Crop box over the source picture: drag inside to move, drag near a corner to resize.
class CropView extends Control:
	signal changed
	var tex: Texture2D
	var img_size := Vector2.ONE
	var crop := Rect2(0, 0, 1, 1)
	var boxes: Array = []
	var _drag := ""
	var _start := Vector2.ZERO
	var _crop0 := Rect2()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_image(img: Image) -> void:
		tex = ImageTexture.create_from_image(img)
		img_size = Vector2(img.get_width(), img.get_height())
		boxes = []
		queue_redraw()

	func _area() -> Rect2:
		var s := minf(size.x / img_size.x, size.y / img_size.y)
		var d := img_size * s
		return Rect2((size - d) / 2.0, d)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color8(8, 14, 18))
		if tex == null:
			draw_string(get_theme_default_font(), Vector2(12, size.y / 2), "No picture yet", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color8(139, 176, 160))
			return
		var a := _area()
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if img_size.x <= 256 else CanvasItem.TEXTURE_FILTER_LINEAR
		draw_texture_rect(tex, a, false)
		for b in boxes:
			draw_rect(Rect2(a.position + b.position * a.size, b.size * a.size), Color(1, 1, 1, 0.35), false, 1.0)
		var r := Rect2(a.position + crop.position * a.size, crop.size * a.size)
		var shade := Color(0, 0, 0, 0.45)
		draw_rect(Rect2(a.position, Vector2(a.size.x, r.position.y - a.position.y)), shade)
		draw_rect(Rect2(Vector2(a.position.x, r.end.y), Vector2(a.size.x, a.end.y - r.end.y)), shade)
		draw_rect(Rect2(Vector2(a.position.x, r.position.y), Vector2(r.position.x - a.position.x, r.size.y)), shade)
		draw_rect(Rect2(Vector2(r.end.x, r.position.y), Vector2(a.end.x - r.end.x, r.size.y)), shade)
		draw_rect(r, Color8(255, 210, 90), false, 2.0)
		for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
			draw_rect(Rect2(c - Vector2(7, 7), Vector2(14, 14)), Color8(255, 210, 90))

	func _gui_input(ev: InputEvent) -> void:
		if tex == null:
			return
		var a := _area()
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				var r := Rect2(a.position + crop.position * a.size, crop.size * a.size)
				_drag = ""
				var corners := {"tl": r.position, "tr": Vector2(r.end.x, r.position.y), "bl": Vector2(r.position.x, r.end.y), "br": r.end}
				for k in corners:
					if ev.position.distance_to(corners[k]) < 28:
						_drag = k
				if _drag == "" and r.has_point(ev.position):
					_drag = "move"
				_start = ev.position
				_crop0 = crop
			elif _drag != "":
				_drag = ""
				changed.emit()
			accept_event()
		elif ev is InputEventMouseMotion and _drag != "":
			var d: Vector2 = (ev.position - _start) / a.size
			var p0 := _crop0.position
			var p1 := _crop0.end
			match _drag:
				"move":
					var np := (p0 + d).clamp(Vector2.ZERO, Vector2.ONE - _crop0.size)
					crop = Rect2(np, _crop0.size)
				"tl":
					p0 = (p0 + d).clamp(Vector2.ZERO, p1 - Vector2(0.03, 0.03))
					crop = Rect2(p0, p1 - p0)
				"tr":
					p0.y = clampf(p0.y + d.y, 0, p1.y - 0.03)
					p1.x = clampf(p1.x + d.x, p0.x + 0.03, 1)
					crop = Rect2(p0, p1 - p0)
				"bl":
					p0.x = clampf(p0.x + d.x, 0, p1.x - 0.03)
					p1.y = clampf(p1.y + d.y, p0.y + 0.03, 1)
					crop = Rect2(p0, p1 - p0)
				"br":
					p1 = (p1 + d).clamp(p0 + Vector2(0.03, 0.03), Vector2.ONE)
					crop = Rect2(p0, p1 - p0)
			queue_redraw()
			accept_event()
