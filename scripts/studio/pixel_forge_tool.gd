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

const PHONE_DIRS := ["/storage/emulated/0/Pictures", "/storage/emulated/0/Download",
	"/storage/emulated/0/DCIM", "/storage/emulated/0"]
const IMG_EXT := ["png", "jpg", "jpeg", "webp", "bmp"]
const PER_PAGE := 9

var pages := {}
var page_btns := {}
var status_lbl: Label

# source
var src_img: Image
var src_name := "sprite"
var crop_view
var browser: VBoxContainer
var br_path: Label
var br_grid: GridContainer
var br_files: Array = []
var br_dir := ""
var br_page := 0
var br_queue: Array = []
var thumbs := {}
var sheet_boxes: Array = []
var sheet_i := -1
var from_mon: OptionButton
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
var size_opt: OptionButton
var clean_opt: OptionButton
var align_opt: OptionButton
var contrast: HSlider
var debounce: Timer

# edit
var canvas
var swatches: Array = []
var pickers: Array = []
var pal: Array = []
var tool_btns := {}
var name_edit: LineEdit
var assign: OptionButton
var assign_ids: Array = []
var confirm_overwrite := ""

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var tabs := HBoxContainer.new()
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

	browser = VBoxContainer.new()
	browser.visible = false
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bh := HBoxContainer.new()
	bh.add_child(UI.button("Up", _browse_up, 40))
	br_path = UI.label("", 12, UI.ACCENT)
	br_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	br_path.clip_text = true
	bh.add_child(br_path)
	bh.add_child(UI.button("X", func(): browser.visible = false; crop_view.visible = true, 40))
	browser.add_child(bh)
	br_grid = GridContainer.new()
	br_grid.columns = 3
	br_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browser.add_child(br_grid)
	var nav := HBoxContainer.new()
	for spec in [["<<", -99], ["<", -1], [">", 1], [">>", 99]]:
		var b := UI.button(spec[0], _browse_page.bind(spec[1]), 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nav.add_child(b)
	browser.add_child(nav)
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
	var sp: Dictionary = Data.db.species[assign_ids[i - 1]]
	var tex: Texture2D = Data.texture(sp.get("sprite", ""))
	from_mon.select(0)
	if tex == null:
		_say("That monster has no sprite yet.")
		return
	var img := tex.get_image()
	# Already pixel art: skip forging, go straight to the editor.
	var d := Forge.from_image(img)
	_to_editor(d["px"], d["size"], d["palette"])
	name_edit.text = String(sp.get("sprite", "")).get_file().get_basename()
	assign.select(assign_ids.find(sp["id"]) + 1)
	src_img = img
	crop_view.set_image(img)
	_show_page("3 Edit")
	_say("Editing %s's sprite." % sp["name"])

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
	if OS.get_name() == "Android":
		OS.request_permissions()
	if br_dir == "":
		for d in PHONE_DIRS + [OS.get_system_dir(OS.SYSTEM_DIR_PICTURES), OS.get_environment("HOME"), "res://"]:
			if d != "" and DirAccess.dir_exists_absolute(d):
				br_dir = d
				break
	browser.visible = true
	crop_view.visible = false
	_browse(br_dir)

func _browse(dir: String) -> void:
	br_dir = dir
	br_page = 0
	br_path.text = dir
	br_files = []
	var da := DirAccess.open(dir)
	if da == null:
		_say("Can't open %s (permission?)." % dir)
		_show_browser_page()
		return
	da.include_hidden = false
	var dirs := Array(da.get_directories())
	dirs.sort()
	for d in dirs:
		br_files.append({"name": d, "dir": true})
	var files := []
	for fn in da.get_files():
		if fn.get_extension().to_lower() in IMG_EXT:
			files.append(fn)
	files.sort()
	for fn in files:
		br_files.append({"name": fn, "dir": false})
	_show_browser_page()

func _browse_up() -> void:
	var up := br_dir.get_base_dir()
	if up != "" and up != br_dir:
		_browse(up)

func _browse_page(d: int) -> void:
	var last := maxi(0, (br_files.size() - 1) / PER_PAGE)
	br_page = clampi(br_page + d, 0, last) if absi(d) < 99 else (0 if d < 0 else last)
	_show_browser_page()

func _show_browser_page() -> void:
	for c in br_grid.get_children():
		c.queue_free()
	br_queue = []
	var start := br_page * PER_PAGE
	for i in range(start, mini(start + PER_PAGE, br_files.size())):
		var e: Dictionary = br_files[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(100, 96)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 11)
		var path := br_dir.path_join(e["name"])
		b.text = ("[%s]" % e["name"]) if e["dir"] else e["name"]
		if e["dir"]:
			b.pressed.connect(_browse.bind(path))
		else:
			b.pressed.connect(load_file.bind(path))
			if thumbs.has(path):
				b.icon = thumbs[path]
			else:
				br_queue.append([path, b])
		br_grid.add_child(b)
	var pages_n := maxi(1, ceili(br_files.size() / float(PER_PAGE)))
	br_path.text = "%s  (%d/%d)" % [br_dir, br_page + 1, pages_n]

## Thumbnails load one per frame so the screen never freezes.
func _process(_d: float) -> void:
	if br_queue.is_empty():
		return
	var job: Array = br_queue.pop_front()
	var b: Button = job[1]
	if not is_instance_valid(b):
		return
	var img := Image.load_from_file(job[0])
	if img == null or img.is_empty():
		return
	var m := maxi(img.get_width(), img.get_height())
	var s := 72.0 / m
	img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)),
		Image.INTERPOLATE_NEAREST if m <= 96 else Image.INTERPOLATE_BILINEAR)
	var tex := ImageTexture.create_from_image(img)
	thumbs[job[0]] = tex
	b.icon = tex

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
	size_opt = UI.option(["32 x 32", "48 x 48"])
	size_opt.item_selected.connect(func(i): opts["size"] = [32, 48][i]; _queue())
	form.add_child(UI.row("Size", size_opt))
	colors_st = UI.stepper(2, 4, 1)
	colors_st[2].call(4)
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
	canvas = PixelCanvas.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(0, 150)
	canvas.picked.connect(func(i):
		if i > 0:
			_slot(i)
		_set_tool("pen"))
	page.add_child(canvas)
	var tools := HBoxContainer.new()
	for spec in [["Pen", "pen"], ["Fill", "fill"], ["Erase", "erase"], ["Pick", "pick"], ["Hand", "hand"]]:
		var b := UI.button(spec[0], _set_tool.bind(spec[1]), 38)
		b.add_theme_font_size_override("font_size", 14)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tool_btns[spec[1]] = b
		tools.add_child(b)
	page.add_child(tools)
	var t2 := HBoxContainer.new()
	for spec in [["Undo", func(): canvas.undo()], ["Mirror", _toggle_mirror], ["Flip", func(): canvas.flip_h()],
			["Outline", _auto_outline], ["Zoom", _cycle_zoom]]:
		var b := UI.button(spec[0], spec[1], 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		t2.add_child(b)
	page.add_child(t2)
	var sw := HBoxContainer.new()
	for i in 4:
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(0, 40)
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp.edit_alpha = false
		cp.toggle_mode = true
		cp.pressed.connect(_slot.bind(i + 1))
		cp.color_changed.connect(_recolor.bind(i + 1))
		pickers.append(cp)
		sw.add_child(cp)
	page.add_child(sw)
	var nr := HBoxContainer.new()
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "file name"
	name_edit.max_length = 24
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(name_edit)
	assign = UI.option(["(no monster)"])
	assign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(assign)
	page.add_child(nr)
	for id in assign_ids:
		assign.add_item("for " + Data.db.species[id]["name"])
	page.add_child(UI.button("SAVE SPRITE", _save, 46))
	_to_editor("0".repeat(32 * 32), 32, [Color8(24, 24, 32), Color8(90, 90, 110), Color8(160, 160, 176), Color8(232, 232, 240)])
	_set_tool("pen")

func _to_editor(px: String, size: int, palette: Array) -> void:
	pal = palette.duplicate()
	while pal.size() < 4:
		pal.append(Color8(232, 232, 240))
	canvas.colors = [Color.TRANSPARENT] + pal
	canvas.set_pixels(px, size)
	canvas.clear_undo()
	for i in 4:
		pickers[i].color = pal[i]
		pickers[i].disabled = i >= palette.size()
	_slot(1 if palette.size() < 2 else 2)

func _slot(i: int) -> void:
	canvas.color_idx = i
	for k in 4:
		pickers[k].set_pressed_no_signal(k + 1 == i)

func _recolor(c: Color, i: int) -> void:
	pal[i - 1] = c
	canvas.colors[i] = c
	canvas.queue_redraw()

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
	canvas.queue_redraw()

func _auto_outline() -> void:
	canvas.push_undo()
	var idx := PackedByteArray(canvas.px)
	canvas.px = Forge.add_outline(idx, canvas.grid_size, 1)
	canvas.queue_redraw()

func _used_palette() -> Array:
	var n := 0
	for i in 4:
		if not pickers[i].disabled:
			n = i + 1
	return pal.slice(0, maxi(n, 1))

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
