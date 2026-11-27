## Draws text with the 8x8 bitmap font (assets/fonts/font8x8.png, ASCII 32..127, 16 per row).
extends RefCounted

const FONT_PATH := "res://assets/fonts/font8x8.png"
static var _tex: Texture2D

static func tex() -> Texture2D:
	if _tex == null:
		_tex = load(FONT_PATH)
	return _tex

static func draw(ci: CanvasItem, text: String, pos: Vector2, color: Color = Color.WHITE) -> void:
	var t := tex()
	var x := pos.x
	for ch in text:
		var c := ch.unicode_at(0)
		if c < 32 or c > 127:
			c = 63  # '?'
		var i := c - 32
		if c != 32:
			ci.draw_texture_rect_region(t, Rect2(x, pos.y, 8, 8), Rect2((i % 16) * 8, (i / 16) * 8, 8, 8), color)
		x += 8

## Greedy word wrap to `width` characters.
static func wrap(text: String, width: int) -> Array:
	var out := []
	var line := ""
	for word in text.split(" ", false):
		if line.is_empty():
			line = word
		elif line.length() + 1 + word.length() <= width:
			line += " " + word
		else:
			out.append(line)
			line = word
		while line.length() > width:
			out.append(line.substr(0, width))
			line = line.substr(width)
	if not line.is_empty():
		out.append(line)
	return out
