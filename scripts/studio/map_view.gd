## Draws a map with its tileset: ground + deco, optional grid, screen guide (10x9 tiles =
## one game screen), logic overlay, entity badges, rect preview. Reports touches as cells.
## Hand tool / pan: drag moves the view. Zoom: cell size in screen pixels.
extends Control

signal cell_input(cell: Vector2i, phase: String)    # "down" | "drag" | "up"

const M = preload("res://scripts/core/maps.gd")
const T = preload("res://scripts/core/tiles.gd")

const BADGE := {"npc": ["N", Color8(90, 160, 240)], "warp": ["W", Color8(240, 200, 60)],
	"sign": ["S", Color8(200, 160, 110)], "spawn": ["P", Color8(110, 230, 140)],
	"chest": ["C", Color8(240, 140, 60)], "monster": ["M", Color8(230, 90, 120)]}

var map: Dictionary = {}
var tileset: Dictionary = {}
var tex: Array = []          # tile textures
var cell := 24.0
var pan := Vector2.ZERO
var hand := false
var show_grid := true
var show_guide := true
var show_logic := false
var dim_deco := false
var selected_entity := -1
var rect_from := Vector2i(-1, -1)
var rect_to := Vector2i(-1, -1)
var _down := false
var _last_cell := Vector2i(-99, -99)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func set_map(m: Dictionary, ts: Dictionary) -> void:
	map = m
	if ts != tileset:
		tileset = ts
		rebuild_textures()
	queue_redraw()

func rebuild_textures() -> void:
	tex = []
	if tileset.is_empty():
		return
	for t in tileset["tiles"]:
		tex.append(ImageTexture.create_from_image(T.tile_image(tileset, t)))

func refresh_tile(i: int) -> void:
	if i >= 0 and i < tex.size():
		tex[i] = ImageTexture.create_from_image(T.tile_image(tileset, tileset["tiles"][i]))

func set_cell_size(c: float) -> void:
	var centre := (size / 2.0 - pan) / cell
	cell = c
	pan = size / 2.0 - centre * cell
	_clamp()
	queue_redraw()

func center_on(c: Vector2i) -> void:
	pan = size / 2.0 - (Vector2(c) + Vector2(0.5, 0.5)) * cell
	_clamp()
	queue_redraw()

func _clamp() -> void:
	if map.is_empty():
		return
	var full := Vector2(int(map["w"]), int(map["h"])) * cell
	var lo := size - full - Vector2(40, 40)
	pan.x = clampf(pan.x, minf(lo.x, 40), 40) if full.x > size.x else (size.x - full.x) / 2.0
	pan.y = clampf(pan.y, minf(lo.y, 40), 40) if full.y > size.y else (size.y - full.y) / 2.0

func to_cell(p: Vector2) -> Vector2i:
	var q := (p - pan) / cell
	return Vector2i(floori(q.x), floori(q.y))

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_clamp()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color8(8, 14, 18))
	if map.is_empty():
		return
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var w := int(map["w"])
	var h := int(map["h"])
	var x0 := maxi(0, floori(-pan.x / cell))
	var y0 := maxi(0, floori(-pan.y / cell))
	var x1 := mini(w - 1, floori((size.x - pan.x) / cell))
	var y1 := mini(h - 1, floori((size.y - pan.y) / cell))
	var g: Array = map["ground"]
	var d: Array = map["deco"]
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var r := Rect2(pan + Vector2(x, y) * cell, Vector2(cell, cell))
			var gi := int(g[y * w + x])
			if gi >= 0 and gi < tex.size():
				draw_texture_rect(tex[gi], r, false)
			var di := int(d[y * w + x])
			if di >= 0 and di < tex.size():
				draw_texture_rect(tex[di], r, false, Color(1, 1, 1, 0.5) if dim_deco else Color.WHITE)
			if show_logic:
				var lg := int(map["logic"][y * w + x])
				var blocked := M.blocked(map, tileset, x, y)
				if lg == 1:
					draw_rect(r, Color(0.9, 0.2, 0.2, 0.45))
				elif lg == 2:
					draw_rect(r, Color(0.2, 0.9, 0.4, 0.45))
				elif blocked:
					draw_rect(r.grow(-cell * 0.3), Color(0.9, 0.3, 0.3, 0.35))
	var full := Rect2(pan, Vector2(w, h) * cell)
	if show_grid and cell >= 12:
		var gc := Color(1, 1, 1, 0.08)
		for x in range(x0, x1 + 2):
			draw_line(pan + Vector2(x * cell, y0 * cell), pan + Vector2(x * cell, (y1 + 1) * cell), gc)
		for y in range(y0, y1 + 2):
			draw_line(pan + Vector2(x0 * cell, y * cell), pan + Vector2((x1 + 1) * cell, y * cell), gc)
	if show_guide:
		var sc := Color(1, 0.8, 0.3, 0.45)
		for x in range(0, w + 1, M.SCREEN_W):
			draw_line(pan + Vector2(x * cell, 0), pan + Vector2(x * cell, h * cell), sc, 2.0)
		for y in range(0, h + 1, M.SCREEN_H):
			draw_line(pan + Vector2(0, y * cell), pan + Vector2(w * cell, y * cell), sc, 2.0)
	draw_rect(full, Color8(139, 176, 160), false, 1.0)
	var font := get_theme_default_font()
	for i in map["entities"].size():
		var e: Dictionary = map["entities"][i]
		var b: Array = BADGE.get(e["type"], ["?", Color.WHITE])
		var r := Rect2(pan + Vector2(int(e["x"]), int(e["y"])) * cell, Vector2(cell, cell)).grow(-cell * 0.15)
		draw_rect(r, Color(b[1], 0.8))
		draw_rect(r, Color.BLACK, false, 1.0)
		var fs := int(clampf(cell * 0.55, 8, 22))
		draw_string(font, r.position + Vector2(r.size.x / 2 - fs * 0.3, r.size.y / 2 + fs * 0.35), b[0],
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.BLACK)
		if i == selected_entity:
			draw_rect(r.grow(cell * 0.12), Color.WHITE, false, 2.0)
	if rect_from.x >= 0:
		var a := Vector2(mini(rect_from.x, rect_to.x), mini(rect_from.y, rect_to.y))
		var bb := Vector2(maxi(rect_from.x, rect_to.x), maxi(rect_from.y, rect_to.y)) + Vector2.ONE
		draw_rect(Rect2(pan + a * cell, (bb - a) * cell), Color(1, 1, 1, 0.9), false, 2.0)

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			set_cell_size(minf(cell + 4, 64))
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			set_cell_size(maxf(cell - 4, 8))
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			_down = ev.pressed
			if not hand:
				var c := to_cell(ev.position)
				_last_cell = c
				cell_input.emit(c, "down" if ev.pressed else "up")
		accept_event()
	elif ev is InputEventMouseMotion and _down:
		if hand:
			pan += ev.relative
			_clamp()
			queue_redraw()
		else:
			var c := to_cell(ev.position)
			if c != _last_cell:
				_last_cell = c
				cell_input.emit(c, "drag")
		accept_event()
	elif ev is InputEventMagnifyGesture:
		set_cell_size(clampf(cell * ev.factor, 8, 64))
	elif ev is InputEventPanGesture:
		pan -= ev.delta * 8
		_clamp()
		queue_redraw()
