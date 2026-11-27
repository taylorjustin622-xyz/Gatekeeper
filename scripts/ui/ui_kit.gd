## Touch-friendly UI helpers shared by the launcher and the Studio tools.
extends RefCounted

const BG := Color8(15, 26, 32)
const PANEL := Color8(30, 46, 54)
const ACCENT := Color8(139, 176, 160)
const TEXT := Color8(232, 240, 216)
const DANGER := Color8(170, 70, 70)

static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color8(46, 74, 82)
	btn.set_corner_radius_all(6)
	btn.content_margin_left = 10
	btn.content_margin_right = 10
	btn.content_margin_top = 8
	btn.content_margin_bottom = 8
	var btn_p := btn.duplicate()
	btn_p.bg_color = ACCENT
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, btn)
		t.set_stylebox("hover", type, btn)
		t.set_stylebox("pressed", type, btn_p)
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_color("font_color", type, TEXT)
		t.set_color("font_pressed_color", type, BG)
	var field := StyleBoxFlat.new()
	field.bg_color = Color8(8, 14, 18)
	field.set_corner_radius_all(4)
	field.content_margin_left = 8
	field.content_margin_right = 8
	field.content_margin_top = 6
	field.content_margin_bottom = 6
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "ItemList", field)
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", BG)
	var sel := StyleBoxFlat.new()
	sel.bg_color = ACCENT
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	t.set_constant("v_separation", "ItemList", 10)
	return t

static func bg(parent: Control) -> void:
	var r := ColorRect.new()
	r.color = BG
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(r)

static func button(text: String, cb: Callable, min_h: int = 44) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_h)
	b.pressed.connect(cb)
	return b

static func label(text: String, size: int = 17, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

## A horizontal "label: control" row.
static func row(caption: String, ctl: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := label(caption, 15, ACCENT)
	l.custom_minimum_size = Vector2(96, 0)
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	return h

static func option(items: Array) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.custom_minimum_size = Vector2(0, 40)
	o.fit_to_longest_item = false   # long names must not widen the phone layout
	o.clip_text = true
	return o

static func select_text(o: OptionButton, text: String) -> void:
	for i in o.item_count:
		if o.get_item_text(i) == text:
			o.select(i)
			return
	o.select(0)

## Big - value + stepper; returns [container, getter, setter].
static func stepper(min_v: int, max_v: int, step: int = 1) -> Array:
	var h := HBoxContainer.new()
	var minus := Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(44, 40)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(44, 40)
	var val := LineEdit.new()
	val.text = str(min_v)
	val.alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(minus)
	h.add_child(val)
	h.add_child(plus)
	var get_v := func() -> int: return clampi(int(val.text), min_v, max_v)
	var set_v := func(v: int) -> void: val.text = str(clampi(v, min_v, max_v))
	minus.pressed.connect(func(): set_v.call(get_v.call() - step); val.text_submitted.emit(val.text))
	plus.pressed.connect(func(): set_v.call(get_v.call() + step); val.text_submitted.emit(val.text))
	val.focus_exited.connect(func(): set_v.call(get_v.call()))
	return [h, get_v, set_v, val]
