## Touch scrolling for the Studio: drag anywhere on a scrolling list or page to scroll it, with a
## little momentum. A finger that moves never presses the button underneath it; a finger that
## stays put is replayed as a normal tap. Sliders, scroll bars and drawing canvases (anything
## with its own _gui_input script) keep their drags.
extends Node

const DEADZONE := 14.0         # px of movement before a touch becomes a scroll
const FRICTION := 6.0          # momentum decay per second

var _press: InputEventMouseButton
var _target: Control           # ScrollContainer or ItemList being dragged
var _dragging := false
var _last := Vector2.ZERO
var _vel := Vector2.ZERO       # px per second
var _last_t := 0
var _fling: Control
var _replaying := false

func _ready() -> void:
	process_priority = -100

func _input(ev: InputEvent) -> void:
	if _replaying:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_fling = null
			var t := _scroll_target_at(ev.position)
			if t == null:
				return
			_press = ev.duplicate()
			_target = t
			_dragging = false
			_last = ev.position
			_vel = Vector2.ZERO
			_last_t = Time.get_ticks_msec()
			get_viewport().set_input_as_handled()
		elif _target != null:
			get_viewport().set_input_as_handled()
			if _dragging:
				_fling = _target
			else:
				call_deferred("_replay_tap", _press, ev.duplicate())
			_target = null
	elif ev is InputEventMouseMotion and _target != null:
		get_viewport().set_input_as_handled()
		if not _dragging and ev.position.distance_to(_press.position) > DEADZONE:
			_dragging = true
			_last = ev.position
		if _dragging:
			var d: Vector2 = ev.position - _last
			_scroll(_target, d)
			var now := Time.get_ticks_msec()
			var dt := maxf((now - _last_t) / 1000.0, 0.001)
			_vel = _vel.lerp(d / dt, 0.4)
			_last_t = now
			_last = ev.position

func _process(delta: float) -> void:
	if _fling == null or not is_instance_valid(_fling):
		_fling = null
		return
	_vel = _vel.lerp(Vector2.ZERO, clampf(FRICTION * delta, 0.0, 1.0))
	if _vel.length() < 20.0:
		_fling = null
		return
	_scroll(_fling, _vel * delta)

func _replay_tap(press: InputEventMouseButton, release: InputEventMouseButton) -> void:
	_replaying = true
	var vp := get_viewport()
	vp.push_input(press, true)
	vp.push_input(release, true)
	_replaying = false

static func _scroll(t: Control, d: Vector2) -> void:
	if t is ScrollContainer:
		var s := t as ScrollContainer
		if s.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			s.scroll_vertical -= int(round(d.y))
		if s.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			s.scroll_horizontal -= int(round(d.x))
	elif t is ItemList:
		var bar := (t as ItemList).get_v_scroll_bar()
		bar.value -= d.y

## The scrollable list/page under the finger, or null if the touch belongs to something else.
func _scroll_target_at(p: Vector2) -> Control:
	var hit := _pick(get_tree().root, p)
	var n: Node = hit
	while n != null and n is Control:
		var c := n as Control
		if c is Range or c is TextEdit or _owns_drag(c):
			return null
		if c is ItemList:
			return c if _can_scroll(c) else null
		if c is ScrollContainer:
			if _can_scroll(c):
				return c
		n = n.get_parent()
	return null

static func _owns_drag(c: Control) -> bool:
	var s: Script = c.get_script()
	if s == null:
		return false
	for m in s.get_script_method_list():
		if m["name"] == "_gui_input":
			return true
	return false

static func _can_scroll(c: Control) -> bool:
	if c is ItemList:
		var b := (c as ItemList).get_v_scroll_bar()
		return b.max_value - b.page > 1.0
	var s := c as ScrollContainer
	var kid: Control = null
	for k in s.get_children():
		if k is Control and not (k is ScrollBar):
			kid = k
			break
	if kid == null:
		return false
	var v := s.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and kid.size.y > s.size.y + 1
	var hz := s.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and kid.size.x > s.size.x + 1
	return v or hz

## Deepest visible control under p that takes mouse input (top-most child first).
func _pick(n: Node, p: Vector2) -> Control:
	if n is Window and n != get_tree().root:
		return null
	if n is CanvasItem and not (n as CanvasItem).visible:
		return null
	if n is Control and (n as Control).clip_contents and not (n as Control).get_global_rect().has_point(p):
		return null
	for i in range(n.get_child_count() - 1, -1, -1):
		var r := _pick(n.get_child(i), p)
		if r != null:
			return r
	if n is Control:
		var c := n as Control
		if c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.get_global_rect().has_point(p):
			return c
	return null
