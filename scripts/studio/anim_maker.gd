## Animation Maker: frame-by-frame pixel animations for moves (data/anims.json).
## Draw on a 16x16 or 32x32 canvas with 3 colours + clear, onion skin, per-frame timing,
## flash and shake, one-tap generators, and a live preview over a monster.
extends VBoxContainer

signal closed(anim_id: String)

const UI = preload("res://scripts/ui/ui_kit.gd")
const A = preload("res://scripts/core/anim.gd")
const PixelCanvas = preload("res://scripts/studio/pixel_canvas.gd")

var anims: Array = []
var cur := -1
var frame := 0
var dirty := false
var loading := false
var backup_frames = null      # for "Revert" after Generate

var picker: OptionButton
var name_edit: LineEdit
var size_opt: OptionButton
var place_opt: OptionButton
var canvas
var tool_btns := {}
var swatches: Array = []
var color_edit: ColorPickerButton
var strip: HBoxContainer
var dur_step: Array
var shake_step: Array
var flash_cb: CheckBox
var gen_opt: OptionButton
var pal_opt: OptionButton
var preview: Control
var status_lbl: Label

# preview playback
var playing := true
var p_frame := 0
var p_tick := 0.0
var p_tex: Array = []
var p_monster := 0
var p_species: Array = []
var p_sprites: Array = []     # textures loaded up front (loading inside draw gives a blank)

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	p_species = Data.db.species.keys()
	for id in p_species:
		p_sprites.append(Data.texture(Data.db.species[id]["sprite"]))
	_build()
	_load_from_data()

# --- Build --------------------------------------------------------------------------------

func _build() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	scroll.add_child(v)

	# Animation picker
	var top := HBoxContainer.new()
	picker = UI.option([])
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.item_selected.connect(func(i): _select(i))
	top.add_child(picker)
	for spec in [["New", _new], ["Copy", _copy], ["Del", _delete]]:
		top.add_child(UI.button(spec[0], spec[1], 40))
	v.add_child(top)

	name_edit = LineEdit.new()
	name_edit.max_length = 12
	name_edit.text_changed.connect(func(_t): _meta_changed())
	v.add_child(UI.row("Name", name_edit))
	var opts := HBoxContainer.new()
	size_opt = UI.option(["16x16", "32x32"])
	size_opt.item_selected.connect(func(_i): _resize())
	place_opt = UI.option(["on each target", "once, centred"])
	place_opt.item_selected.connect(func(_i): _meta_changed())
	size_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opts.add_child(size_opt)
	opts.add_child(place_opt)
	v.add_child(opts)

	# Preview
	var prev_row := HBoxContainer.new()
	preview = Control.new()
	preview.custom_minimum_size = Vector2(176, 112)
	preview.draw.connect(_draw_preview)
	preview.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_toggle_play())
	prev_row.add_child(preview)
	var pv := VBoxContainer.new()
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.add_child(UI.button("Play/Stop", _toggle_play, 40))
	pv.add_child(UI.button("Monster >", func():
		p_monster = (p_monster + 1) % maxi(1, p_species.size())
		preview.queue_redraw(), 40))
	prev_row.add_child(pv)
	v.add_child(prev_row)

	# Canvas
	canvas = PixelCanvas.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.painted.connect(_canvas_painted)
	v.add_child(canvas)

	# Tools
	var tools := HBoxContainer.new()
	var group := ButtonGroup.new()
	for t in [["Pen", "pen"], ["Fill", "fill"], ["Erase", "erase"], ["Hand", "hand"]]:
		var b := UI.button(t[0], _set_tool.bind(t[1]), 40)
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tool_btns[t[1]] = b
		tools.add_child(b)
	var undo := UI.button("Undo", func():
		if canvas.undo():
			_store_frame(), 40)
	undo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(undo)
	v.add_child(tools)
	tool_btns["pen"].button_pressed = true

	var tools2 := HBoxContainer.new()
	for t in [["Mirror", _toggle_mirror], ["Flip", func(): canvas.flip_h()],
			["<", func(): canvas.shift(Vector2i.LEFT)], [">", func(): canvas.shift(Vector2i.RIGHT)],
			["^", func(): canvas.shift(Vector2i.UP)], ["v", func(): canvas.shift(Vector2i.DOWN)]]:
		var b := UI.button(t[0], t[1], 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tools2.add_child(b)
	v.add_child(tools2)
	var onion := CheckBox.new()
	onion.text = "Onion skin"
	onion.button_pressed = true
	onion.toggled.connect(func(on): canvas.show_onion = on; canvas.queue_redraw())
	var grid := CheckBox.new()
	grid.text = "Grid"
	grid.button_pressed = true
	grid.toggled.connect(func(on): canvas.show_grid = on; canvas.queue_redraw())
	var toggles := HBoxContainer.new()
	toggles.add_child(onion)
	toggles.add_child(grid)
	var zb := Button.new()
	zb.text = "Zoom 1x"
	zb.custom_minimum_size = Vector2(0, 36)
	zb.pressed.connect(func():
		canvas.set_zoom(canvas.zoom % 3 + 1)
		if canvas.zoom == 1:
			canvas.pan = Vector2.ZERO
		zb.text = "Zoom %dx" % canvas.zoom)
	zb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggles.add_child(zb)
	v.add_child(toggles)

	# Palette
	var pal := HBoxContainer.new()
	var sgroup := ButtonGroup.new()
	for i in 4:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = sgroup
		b.text = "clear" if i == 0 else ""
		b.custom_minimum_size = Vector2(52, 44)
		b.pressed.connect(_pick_color.bind(i))
		swatches.append(b)
		pal.add_child(b)
	color_edit = ColorPickerButton.new()
	color_edit.text = "Edit"
	color_edit.custom_minimum_size = Vector2(60, 44)
	color_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_edit.edit_alpha = false
	color_edit.color_changed.connect(_edit_color)
	pal.add_child(color_edit)
	v.add_child(pal)
	swatches[1].button_pressed = true

	# Frames
	v.add_child(UI.label("Frames (tap to edit)", 14, UI.ACCENT))
	var fscroll := ScrollContainer.new()
	fscroll.custom_minimum_size = Vector2(0, 62)
	fscroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip = HBoxContainer.new()
	fscroll.add_child(strip)
	v.add_child(fscroll)
	var fb := HBoxContainer.new()
	for spec in [["+Blank", _add_blank], ["Dup", _dup_frame], ["Del", _del_frame], ["<<", _move_frame.bind(-1)], [">>", _move_frame.bind(1)]]:
		var b := UI.button(spec[0], spec[1], 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_child(b)
	v.add_child(fb)

	dur_step = UI.stepper(1, 30, 1)
	dur_step[3].text_changed.connect(func(_t): _fx_changed())
	dur_step[3].text_submitted.connect(func(_t): _fx_changed())
	v.add_child(UI.row("Frame time", dur_step[0]))
	shake_step = UI.stepper(0, 4, 1)
	shake_step[3].text_changed.connect(func(_t): _fx_changed())
	shake_step[3].text_submitted.connect(func(_t): _fx_changed())
	v.add_child(UI.row("Shake", shake_step[0]))
	flash_cb = CheckBox.new()
	flash_cb.text = "Screen flash on this frame"
	flash_cb.toggled.connect(func(_on): _fx_changed())
	v.add_child(flash_cb)

	# Generators
	v.add_child(UI.label("Quick start: generate frames", 14, UI.ACCENT))
	var g := HBoxContainer.new()
	gen_opt = UI.option(A.GENERATORS)
	pal_opt = UI.option(A.PALETTES.keys())
	gen_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(gen_opt)
	g.add_child(pal_opt)
	v.add_child(g)
	var g2 := HBoxContainer.new()
	var gen_b := UI.button("Generate", _generate, 44)
	gen_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rev_b := UI.button("Revert", _revert_generate, 44)
	rev_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g2.add_child(gen_b)
	g2.add_child(rev_b)
	v.add_child(g2)

	# Fixed bottom bar
	status_lbl = UI.label("", 14, UI.ACCENT)
	add_child(status_lbl)
	var bottom := HBoxContainer.new()
	var back := UI.button("< Moves", _back_to_moves, 50)
	var save := UI.button("SAVE ANIMS", _save, 50)
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(back)
	bottom.add_child(save)
	add_child(bottom)

# --- Data ---------------------------------------------------------------------------------

func _load_from_data() -> void:
	anims = []
	for id in Data.db.anims:
		anims.append(Data.db.anims[id].duplicate(true))
	dirty = false
	_refresh_picker()
	if not anims.is_empty():
		_select(0)
	else:
		_new()

## Open a specific animation (from the Move Creator). Empty id = make a new one named `hint`.
func open_anim(id: String, hint: String = "") -> void:
	for i in anims.size():
		if anims[i]["id"] == id:
			_select(i)
			return
	_new()
	if hint != "":
		name_edit.text = hint.substr(0, 12)
		_meta_changed()

func _cur_id() -> String:
	return anims[cur]["id"] if cur >= 0 and cur < anims.size() else ""

func _refresh_picker() -> void:
	picker.clear()
	for an in anims:
		picker.add_item("%s (%d fr)" % [an.get("name", "?"), an.get("frames", []).size()])
	if cur >= 0 and cur < anims.size():
		picker.select(cur)

func _select(i: int) -> void:
	cur = i
	frame = 0
	backup_frames = null
	var an: Dictionary = anims[i]
	loading = true
	name_edit.text = an.get("name", "")
	size_opt.select(1 if int(an.get("size", 16)) == 32 else 0)
	place_opt.select(1 if an.get("place", "each") == "center" else 0)
	loading = false
	picker.select(i)
	_apply_palette()
	_show_frame()
	_rebuild_strip()
	_restart_preview()

func _apply_palette() -> void:
	var cols := A.palette_colors(anims[cur])
	canvas.colors = cols
	for i in 4:
		var sb := StyleBoxFlat.new()
		sb.bg_color = cols[i] if i > 0 else Color8(26, 38, 44)
		sb.set_border_width_all(3 if swatches[i].button_pressed else 1)
		sb.border_color = UI.TEXT if swatches[i].button_pressed else UI.ACCENT
		sb.set_corner_radius_all(4)
		for st in ["normal", "hover", "pressed"]:
			swatches[i].add_theme_stylebox_override(st, sb)
	color_edit.color = cols[maxi(1, canvas.color_idx)]
	canvas.queue_redraw()

func _show_frame() -> void:
	var an: Dictionary = anims[cur]
	var frames: Array = an["frames"]
	frame = clampi(frame, 0, frames.size() - 1)
	var fr: Dictionary = frames[frame]
	canvas.set_pixels(fr.get("px", ""), int(an.get("size", 16)))
	canvas.set_onion(frames[frame - 1]["px"] if frame > 0 else "")
	canvas.clear_undo()
	loading = true
	dur_step[2].call(int(fr.get("dur", 3)))
	shake_step[2].call(int(fr.get("shake", 0)))
	flash_cb.button_pressed = bool(fr.get("flash", false))
	loading = false

func _rebuild_strip() -> void:
	for c in strip.get_children():
		c.queue_free()
	var texs := A.frame_textures(anims[cur])
	for i in texs.size():
		var b := Button.new()
		b.icon = texs[i]
		b.expand_icon = true
		b.custom_minimum_size = Vector2(52, 52)
		b.text = ""
		b.tooltip_text = "Frame %d" % (i + 1)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color8(26, 38, 44)
		sb.set_border_width_all(3 if i == frame else 1)
		sb.border_color = UI.TEXT if i == frame else UI.ACCENT
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func():
			frame = i
			_show_frame()
			_rebuild_strip())
		strip.add_child(b)

func _mark_dirty() -> void:
	dirty = true
	status_lbl.text = "Unsaved changes"

func _store_frame() -> void:
	anims[cur]["frames"][frame]["px"] = canvas.get_pixels()
	_mark_dirty()
	_rebuild_strip()
	_restart_preview()

func _canvas_painted() -> void:
	_store_frame()

func _meta_changed() -> void:
	if loading or cur < 0:
		return
	anims[cur]["name"] = name_edit.text.strip_edges()
	anims[cur]["place"] = "center" if place_opt.selected == 1 else "each"
	_mark_dirty()
	_refresh_picker()

func _fx_changed() -> void:
	if loading or cur < 0:
		return
	var fr: Dictionary = anims[cur]["frames"][frame]
	fr["dur"] = dur_step[1].call()
	fr["shake"] = shake_step[1].call()
	fr["flash"] = flash_cb.button_pressed
	_mark_dirty()
	_restart_preview()

## Changing size rescales every frame (nearest neighbour).
func _resize() -> void:
	if loading or cur < 0:
		return
	var new_size := 32 if size_opt.selected == 1 else 16
	var an: Dictionary = anims[cur]
	var old := int(an.get("size", 16))
	if new_size == old:
		return
	for fr in an["frames"]:
		var src: String = fr["px"]
		var out := PackedStringArray()
		out.resize(new_size * new_size)
		for y in new_size:
			for x in new_size:
				out[y * new_size + x] = src[(y * old / new_size) * old + (x * old / new_size)]
		fr["px"] = "".join(out)
	an["size"] = new_size
	_mark_dirty()
	_show_frame()
	_rebuild_strip()
	_restart_preview()

# --- Tools --------------------------------------------------------------------------------

func _set_tool(t: String) -> void:
	canvas.tool = t

func _toggle_mirror() -> void:
	canvas.mirror_x = not canvas.mirror_x
	canvas.queue_redraw()
	status_lbl.text = "Mirror drawing " + ("on" if canvas.mirror_x else "off")

func _pick_color(i: int) -> void:
	canvas.color_idx = i
	if i == 0:
		_set_tool("erase")
		tool_btns["erase"].button_pressed = true
	elif canvas.tool == "erase":
		_set_tool("pen")
		tool_btns["pen"].button_pressed = true
	_apply_palette()

func _edit_color(c: Color) -> void:
	if cur < 0 or canvas.color_idx == 0:
		return
	anims[cur]["palette"][canvas.color_idx] = "#" + c.to_html(false)
	_apply_palette()
	_mark_dirty()
	_rebuild_strip()
	_restart_preview()

# --- Frames -------------------------------------------------------------------------------

func _add_blank() -> void:
	var an: Dictionary = anims[cur]
	an["frames"].insert(frame + 1, {"px": A.blank_px(int(an["size"])), "dur": 3, "flash": false, "shake": 0})
	frame += 1
	_frames_changed()

func _dup_frame() -> void:
	var an: Dictionary = anims[cur]
	an["frames"].insert(frame + 1, an["frames"][frame].duplicate(true))
	frame += 1
	_frames_changed()

func _del_frame() -> void:
	var frames: Array = anims[cur]["frames"]
	if frames.size() <= 1:
		status_lbl.text = "An animation needs at least one frame."
		return
	frames.remove_at(frame)
	frame = mini(frame, frames.size() - 1)
	_frames_changed()

func _move_frame(d: int) -> void:
	var frames: Array = anims[cur]["frames"]
	var j := frame + d
	if j < 0 or j >= frames.size():
		return
	var tmp = frames[frame]
	frames[frame] = frames[j]
	frames[j] = tmp
	frame = j
	_frames_changed()

func _frames_changed() -> void:
	_mark_dirty()
	_show_frame()
	_rebuild_strip()
	_refresh_picker()
	_restart_preview()

func _generate() -> void:
	var an: Dictionary = anims[cur]
	backup_frames = [an["frames"].duplicate(true), an["palette"].duplicate()]
	var kind: String = gen_opt.get_item_text(gen_opt.selected)
	an["frames"] = A.generate(kind, int(an["size"]), randi() % 1000)
	an["palette"] = A.PALETTES[pal_opt.get_item_text(pal_opt.selected)].duplicate()
	frame = 0
	_apply_palette()
	_frames_changed()
	status_lbl.text = "Generated %s. Tap Revert to undo." % kind

func _revert_generate() -> void:
	if backup_frames == null:
		return
	anims[cur]["frames"] = backup_frames[0]
	anims[cur]["palette"] = backup_frames[1]
	backup_frames = null
	frame = 0
	_apply_palette()
	_frames_changed()
	status_lbl.text = "Reverted."

# --- List actions -------------------------------------------------------------------------

func _unique_id(base: String) -> String:
	var id := base.to_lower().replace(" ", "_")
	var ids := anims.map(func(a): return a["id"])
	if not id in ids:
		return id
	var n := 2
	while "%s_%d" % [id, n] in ids:
		n += 1
	return "%s_%d" % [id, n]

func _new() -> void:
	var an := A.new_anim(_unique_id("anim"), 16)
	an["frames"] = A.generate("burst", 16, randi() % 1000)
	anims.append(an)
	_mark_dirty()
	_refresh_picker()
	_select(anims.size() - 1)

func _copy() -> void:
	if cur < 0:
		return
	var an: Dictionary = anims[cur].duplicate(true)
	an["id"] = _unique_id(an["id"] + "_copy")
	an["name"] = (String(an["name"]) + "2").substr(0, 12)
	anims.append(an)
	_mark_dirty()
	_refresh_picker()
	_select(anims.size() - 1)

func _delete() -> void:
	if cur < 0:
		return
	var id := _cur_id()
	for sid in Data.db.skills:
		if Data.db.skills[sid].get("anim", "") == id:
			status_lbl.text = "Can't delete: move %s uses it." % Data.db.skills[sid]["name"]
			return
	anims.remove_at(cur)
	_mark_dirty()
	if anims.is_empty():
		_new()
		return
	_refresh_picker()
	_select(mini(cur, anims.size() - 1))

func _back_to_moves() -> void:
	if dirty:
		_save()
		if dirty:
			return   # save failed; message is shown
	closed.emit(_cur_id())

func _save() -> void:
	for an in anims:
		if String(an.get("name", "")).is_empty():
			status_lbl.text = "Every animation needs a name."
			return
	var err: String = Data.save_json("anims.json", {"anims": anims})
	if err != "":
		status_lbl.text = err
		return
	Data.reload()
	dirty = false
	status_lbl.text = "Saved %d animations." % anims.size()

# --- Preview ------------------------------------------------------------------------------

func _restart_preview() -> void:
	if cur < 0:
		return
	p_tex = A.frame_textures(anims[cur])
	p_frame = 0
	p_tick = 0.0
	preview.queue_redraw()

func _toggle_play() -> void:
	playing = not playing
	preview.queue_redraw()

func _process(delta: float) -> void:
	if not playing or cur < 0 or p_tex.is_empty() or not is_visible_in_tree():
		return
	var frames: Array = anims[cur]["frames"]
	p_tick += delta * 30.0
	var dur := maxi(1, int(frames[mini(p_frame, frames.size() - 1)].get("dur", 3)))
	if p_tick >= dur:
		p_tick -= dur
		p_frame += 1
		if p_frame >= p_tex.size() + 8:   # short pause between loops
			p_frame = 0
	preview.queue_redraw()

func _draw_preview() -> void:
	var r := Rect2(Vector2.ZERO, preview.size)
	preview.draw_rect(r, Color8(15, 26, 32))
	preview.draw_rect(r, UI.ACCENT, false, 1.0)
	var showing := p_frame < p_tex.size() and cur >= 0
	var fr: Dictionary = anims[cur]["frames"][p_frame] if showing else {}
	var shake := int(fr.get("shake", 0))
	var jit := Vector2(shake * 2 if p_frame % 2 == 0 else -shake * 2, 0)
	var center := preview.size / 2.0
	if not p_sprites.is_empty():
		var tex: Texture2D = p_sprites[p_monster % p_sprites.size()]
		if tex:
			preview.draw_texture_rect(tex, Rect2(center - Vector2(32, 32) + jit, Vector2(64, 64)), false)
	if showing:
		preview.draw_texture_rect(p_tex[p_frame], Rect2(center - Vector2(32, 32), Vector2(64, 64)), false)
		if fr.get("flash", false):
			preview.draw_rect(r, Color(UI.TEXT, 0.6))
	if not playing:
		preview.draw_string(get_theme_default_font(), Vector2(6, 16), "paused", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.ACCENT)
