## Touch pixel canvas: pen (with line interpolation), fill, erase, undo, onion skin, grid.
## Pixels are palette indices 0..N (0 = transparent; anims use 0..3, monster sprites 0..4). Reused by the Animation Maker and Pixel Forge.
extends Control

signal painted
signal picked(idx: int)

var grid_size := 16
var px := PackedByteArray()
var colors: Array = [Color.TRANSPARENT, Color.WHITE, Color.GRAY, Color.BLACK]
var onion := PackedByteArray()
var show_onion := true
var show_grid := true
var tool := "pen"            # pen | erase | fill | pick | hand
var opaque_zero := false     # tiles: colour 0 is a real colour
var zoom := 1                # 1..8; with "hand" to pan
var pan := Vector2.ZERO
var color_idx := 1
var mirror_x := false

var _undo: Array = []
var _tex: ImageTexture
var _touches := {}            # finger index -> position (two fingers = pinch zoom / pan)
var _gesture := false
var _g_dist := 1.0
var _g_zoom := 1
var _g_mid := Vector2.ZERO
var _stroking := false
var _last := Vector2i(-1, -1)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(320, 320)

func set_pixels(s: String, size: int) -> void:
	grid_size = size
	px.resize(size * size)
	for i in size * size:
		px[i] = clampi((s.unicode_at(i) - 48) if i < s.length() else 0, 0, 9)
	queue_redraw()

func get_pixels() -> String:
	var out := PackedStringArray()
	out.resize(px.size())
	for i in px.size():
		out[i] = str(px[i])
	return "".join(out)

func set_onion(s: String) -> void:
	onion = PackedByteArray()
	if s.length() == grid_size * grid_size:
		onion.resize(s.length())
		for i in s.length():
			onion[i] = s.unicode_at(i) - 48
	queue_redraw()

func push_undo() -> void:
	_undo.append(px.duplicate())
	if _undo.size() > 40:
		_undo.pop_front()

func undo() -> bool:
	if _undo.is_empty():
		return false
	px = _undo.pop_back()
	queue_redraw()
	painted.emit()
	return true

func clear_undo() -> void:
	_undo.clear()

func _cell() -> float:
	# fill the space: big grids get fractional cells rather than a small sprite with wide margins
	var c := minf(size.x, size.y) / grid_size
	if c >= 6.0:
		c = floorf(c)
	return c * zoom

func _origin() -> Vector2:
	var side := _cell() * grid_size
	return ((size - Vector2(side, side)) / 2.0).floor() + pan

func set_zoom(z: int) -> void:
	zoom = clampi(z, 1, 8)
	_clamp_pan()
	queue_redraw()

func _clamp_pan() -> void:
	var side := _cell() * grid_size
	var lim := Vector2(maxf(0, (side - size.x) / 2.0 + 20), maxf(0, (side - size.y) / 2.0 + 20))
	pan = pan.clamp(-lim, lim)

func _draw() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var c := _cell()
	var o := _origin()
	var side := c * grid_size
	var r := Rect2(o, Vector2(side, side))
	# One image per layer, scaled with nearest filtering: crisp at any size, no seams.
	var img := Image.create(grid_size, grid_size, false, Image.FORMAT_RGBA8)
	for y in grid_size:
		for x in grid_size:
			img.set_pixel(x, y, Color8(26, 38, 44) if (x + y) % 2 == 0 else Color8(34, 48, 56))
	if show_onion and onion.size() == px.size():
		for i in onion.size():
			if onion[i] > 0 and onion[i] < colors.size():
				var bgc: Color = img.get_pixel(i % grid_size, i / grid_size)
				img.set_pixel(i % grid_size, i / grid_size, bgc.lerp(colors[onion[i]], 0.28))
	for i in px.size():
		if (px[i] > 0 or opaque_zero) and px[i] < colors.size():
			var col: Color = colors[px[i]]
			col.a = 1.0
			img.set_pixel(i % grid_size, i / grid_size, col)
	# keep a reference: the texture must outlive this call until it's drawn
	if _tex == null or _tex.get_width() != grid_size:
		_tex = ImageTexture.create_from_image(img)
	else:
		_tex.update(img)
	draw_texture_rect(_tex, r, false)
	if show_grid and c >= 6:
		var gc := Color(1, 1, 1, 0.07)
		for i in grid_size + 1:
			draw_line(o + Vector2(i * c, 0), o + Vector2(i * c, side), gc)
			draw_line(o + Vector2(0, i * c), o + Vector2(side, i * c), gc)
	if mirror_x:
		draw_line(o + Vector2(side / 2, 0), o + Vector2(side / 2, side), Color(1, 0.8, 0.2, 0.5), 1.0)
	draw_rect(r, Color8(139, 176, 160), false, 1.0)

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		_touch(ev)
		return
	if _gesture or _touches.size() >= 2:
		accept_event()
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed and tool == "hand":
			_stroking = true
			_last = Vector2i(int(ev.position.x), int(ev.position.y))
		elif ev.pressed:
			push_undo()
			_stroking = true
			_last = Vector2i(-1, -1)
			_apply(ev.position)
		elif _stroking:
			_stroking = false
			if tool != "hand":
				painted.emit()
		accept_event()
	elif ev is InputEventMouseMotion and _stroking and tool == "hand":
		pan += ev.relative
		_clamp_pan()
		queue_redraw()
		accept_event()
	elif ev is InputEventMouseMotion and _stroking:
		_apply(ev.position)
		accept_event()

## Two fingers: pinch to zoom, drag to pan. A stroke the first finger had started is undone.
func _touch(ev: InputEvent) -> void:
	accept_event()
	if ev is InputEventScreenTouch:
		if ev.pressed:
			_touches[ev.index] = ev.position
			if _touches.size() == 2 and not _gesture:
				if _stroking and tool != "hand":
					undo()
				_stroking = false
				_gesture = true
				var pts: Array = _touches.values()
				_g_dist = maxf(1.0, (pts[0] as Vector2).distance_to(pts[1]))
				_g_zoom = zoom
				_g_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
		else:
			_touches.erase(ev.index)
			if _touches.is_empty():
				_gesture = false
	elif ev is InputEventScreenDrag and _touches.has(ev.index):
		_touches[ev.index] = ev.position
		if _gesture and _touches.size() >= 2:
			var pts: Array = _touches.values()
			var a: Vector2 = pts[0]
			var b: Vector2 = pts[1]
			var z := clampi(roundi(_g_zoom * a.distance_to(b) / _g_dist), 1, 8)
			if z != zoom:
				set_zoom(z)
				if zoom == 1:
					pan = Vector2.ZERO
			var mid := (a + b) / 2.0
			pan += mid - _g_mid
			_g_mid = mid
			_clamp_pan()
			queue_redraw()

func _to_cell(p: Vector2) -> Vector2i:
	var q := (p - _origin()) / _cell()
	return Vector2i(int(floor(q.x)), int(floor(q.y)))

func _apply(p: Vector2) -> void:
	var cell := _to_cell(p)
	if tool == "pick":
		if cell.x >= 0 and cell.y >= 0 and cell.x < grid_size and cell.y < grid_size:
			picked.emit(px[cell.y * grid_size + cell.x])
		return
	if tool == "fill":
		if _last == Vector2i(-1, -1):
			_fill(cell, color_idx)
			_last = cell
		return
	var idx := 0 if tool == "erase" else color_idx
	if _last == Vector2i(-1, -1):
		_put_px(cell, idx)
	else:
		for q in _line(_last, cell):
			_put_px(q, idx)
	_last = cell
	queue_redraw()

func _put_px(c: Vector2i, idx: int) -> void:
	if c.x < 0 or c.y < 0 or c.x >= grid_size or c.y >= grid_size:
		return
	px[c.y * grid_size + c.x] = idx
	if mirror_x:
		px[c.y * grid_size + (grid_size - 1 - c.x)] = idx

func _line(a: Vector2i, b: Vector2i) -> Array:
	var pts := []
	var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in n + 1:
		var t := 0.0 if n == 0 else float(i) / n
		pts.append(Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t))))
	return pts

func _fill(start: Vector2i, idx: int) -> void:
	if start.x < 0 or start.y < 0 or start.x >= grid_size or start.y >= grid_size:
		return
	var target := px[start.y * grid_size + start.x]
	if target == idx:
		return
	var stack := [start]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		if c.x < 0 or c.y < 0 or c.x >= grid_size or c.y >= grid_size:
			continue
		var i := c.y * grid_size + c.x
		if px[i] != target:
			continue
		px[i] = idx
		stack.append(c + Vector2i.RIGHT)
		stack.append(c + Vector2i.LEFT)
		stack.append(c + Vector2i.DOWN)
		stack.append(c + Vector2i.UP)
	queue_redraw()

## Flip / shift helpers for the whole frame.
func flip_h() -> void:
	push_undo()
	var out := px.duplicate()
	for y in grid_size:
		for x in grid_size:
			out[y * grid_size + x] = px[y * grid_size + (grid_size - 1 - x)]
	px = out
	queue_redraw()
	painted.emit()

func shift(d: Vector2i) -> void:
	push_undo()
	var out := PackedByteArray()
	out.resize(px.size())
	for y in grid_size:
		for x in grid_size:
			var sx := x - d.x
			var sy := y - d.y
			if sx >= 0 and sy >= 0 and sx < grid_size and sy < grid_size:
				out[y * grid_size + x] = px[sy * grid_size + sx]
	px = out
	queue_redraw()
	painted.emit()
