## Phone-friendly dropdown: looks like a button, opens a big full-screen picker list.
## Keeps the OptionButton calls the Studio uses (add_item, clear, select, selected, item_count,
## get_item_text, set_item_text, get_item_id, get_selected_id, item_selected) so it drops in.
class_name BigOption
extends Button

signal item_selected(index: int)

const SEARCH_FROM := 10        # show a search box for lists longer than this

var fit_to_longest_item := false   # accepted for OptionButton compatibility; never widens
var picker_title := ""
var selected: int = -1:
	set(v):
		selected = v if v >= 0 and v < _items.size() else -1
		_refresh()
var item_count: int:
	get: return _items.size()

var _items: Array = []         # [{text, id}]
var _overlay: Control

func _init() -> void:
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	clip_text = true
	pressed.connect(_open)

func add_item(text: String, id: int = -1) -> void:
	_items.append({"text": text, "id": id if id >= 0 else _items.size()})
	if selected < 0:
		selected = 0
	else:
		_refresh()

func clear() -> void:
	_items.clear()
	selected = -1

func select(i: int) -> void:
	selected = i

func get_item_text(i: int) -> String:
	return _items[i]["text"] if i >= 0 and i < _items.size() else ""

func set_item_text(i: int, t: String) -> void:
	if i >= 0 and i < _items.size():
		_items[i]["text"] = t
		_refresh()

func get_item_id(i: int) -> int:
	return _items[i]["id"] if i >= 0 and i < _items.size() else -1

func get_selected_id() -> int:
	return get_item_id(selected)

func _refresh() -> void:
	text = get_item_text(selected)
	queue_redraw()

func _draw() -> void:
	# small ▼ at the right so it still reads as a dropdown
	var s := size
	var c := Color(get_theme_color("font_color"), 0.8)
	var x := s.x - 18.0
	var y := s.y / 2.0
	draw_colored_polygon(PackedVector2Array([Vector2(x - 6, y - 3), Vector2(x + 6, y - 3), Vector2(x, y + 4)]), c)

# --- the picker -----------------------------------------------------------------------------

func _open() -> void:
	if _items.is_empty() or is_instance_valid(_overlay):
		return
	const UI = preload("res://scripts/ui/ui_kit.gd")
	var root := get_tree().root
	_overlay = Control.new()
	_overlay.theme = UI.make_theme()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_close())
	_overlay.add_child(dim)

	var vp := get_viewport().get_visible_rect().size
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI.PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	var w := minf(vp.x - 20.0, 440.0)
	var h := minf(vp.y * 0.82, 120.0 + _items.size() * 52.0)
	panel.position = Vector2((vp.x - w) / 2.0, (vp.y - h) / 2.0)
	panel.size = Vector2(w, h)
	_overlay.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	if picker_title != "":
		col.add_child(UI.label(picker_title, 18, UI.ACCENT))
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size", 20)
	list.add_theme_constant_override("v_separation", 22)
	list.select_mode = ItemList.SELECT_SINGLE
	var search: LineEdit = null
	if _items.size() > SEARCH_FROM:
		search = LineEdit.new()
		search.placeholder_text = "Search..."
		search.custom_minimum_size = Vector2(0, 44)
		search.clear_button_enabled = true
		col.add_child(search)
	col.add_child(list)
	var shown: Array = []   # list row -> item index
	var fill := func(filter: String) -> void:
		list.clear()
		shown.clear()
		for i in _items.size():
			var t: String = _items[i]["text"]
			if filter == "" or t.to_lower().contains(filter.to_lower()):
				list.add_item(t)
				shown.append(i)
				if i == selected:
					list.select(list.item_count - 1)
		if list.is_anything_selected():
			list.ensure_current_is_visible()
	fill.call("")
	if search:
		search.text_changed.connect(func(t): fill.call(t))
	list.item_selected.connect(func(row):
		var i: int = shown[row]
		_close()
		if i != selected:
			selected = i
			item_selected.emit(i))
	col.add_child(UI.button("Cancel", _close, 46))
	root.add_child(_overlay)
	# scroll to the current item once the list has its size
	list.call_deferred("ensure_current_is_visible")

func _close() -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null

func _exit_tree() -> void:
	_close()
