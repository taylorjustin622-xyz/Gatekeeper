## Draws a growth curve (cumulative to Lv99) with draggable keyframe handles.
## Can also draw extra faint curves for comparison.
extends Control

signal keyframe_dragged(level: int, value: int)
signal drag_finished

const C = preload("res://scripts/core/curves.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var data: Array = []
var ghosts: Array = []        # [[data, Color], ...]
var editable := true
var max_value := 1000
var _drag := -1

func _init() -> void:
	custom_minimum_size = Vector2(320, 220)
	mouse_filter = Control.MOUSE_FILTER_STOP

func set_data(d: Array) -> void:
	data = d
	queue_redraw()

func _plot_rect() -> Rect2:
	return Rect2(Vector2(36, 12), size - Vector2(48, 36))

func _max_v() -> int:
	var m := 100
	for d in [data] + ghosts.map(func(g): return g[0]):
		if not d.is_empty():
			m = maxi(m, C.total(d))
	return m if _drag < 0 else max_value

func _pt(level: int, value: int, r: Rect2, mv: int) -> Vector2:
	return Vector2(r.position.x + r.size.x * (level - 1) / 98.0, r.end.y - r.size.y * value / float(mv))

func _draw() -> void:
	var r := _plot_rect()
	var mv := _max_v()
	draw_rect(Rect2(Vector2.ZERO, size), Color8(8, 14, 18))
	var font := get_theme_default_font()
	for i in 5:
		var y := r.end.y - r.size.y * i / 4.0
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(1, 1, 1, 0.06))
		draw_string(font, Vector2(2, y + 4), str(mv * i / 4), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.ACCENT)
	for lv in [1, 25, 50, 75, 99]:
		var x: float = r.position.x + r.size.x * (lv - 1) / 98.0
		draw_string(font, Vector2(x - 8, r.end.y + 16), str(lv), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.ACCENT)
	for g in ghosts:
		_draw_curve(g[0], r, mv, g[1], 1.5)
	if data.is_empty():
		return
	_draw_curve(data, r, mv, UI.TEXT, 2.0)
	if editable:
		var cum := C.cumulative(data)
		for lv in C.KEYFRAMES:
			var p := _pt(lv, cum[lv], r, mv)
			draw_circle(p, 7.0 if lv == _drag else 5.0, Color8(240, 120, 80) if lv == _drag else UI.ACCENT)
	draw_string(font, Vector2(r.end.x - 90, 26), "Lv99: %d" % C.total(data), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.TEXT)

func _draw_curve(d: Array, r: Rect2, mv: int, col: Color, w: float) -> void:
	var cum := C.cumulative(d)
	var pts := PackedVector2Array()
	for lv in range(1, 100):
		pts.append(_pt(lv, cum[lv], r, mv))
	draw_polyline(pts, col, w, true)

func _gui_input(ev: InputEvent) -> void:
	if not editable or data.is_empty():
		return
	var r := _plot_rect()
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			var mv := _max_v()
			var cum := C.cumulative(data)
			var best := -1
			var best_d := 28.0
			for lv in C.KEYFRAMES:
				var dist: float = _pt(lv, cum[lv], r, mv).distance_to(ev.position)
				if dist < best_d:
					best_d = dist
					best = lv
			if best > 0:
				max_value = maxi(mv, 100)
				_drag = best
				accept_event()
		elif _drag >= 0:
			_drag = -1
			drag_finished.emit()
			queue_redraw()
			accept_event()
	elif ev is InputEventMouseMotion and _drag >= 0:
		var v := int((r.end.y - ev.position.y) / r.size.y * max_value)
		keyframe_dragged.emit(_drag, maxi(0, v))
		accept_event()
