## Renders every generator to /tmp/gk/anim_generators.png (one row each).
extends SceneTree
const A = preload("res://scripts/core/anim.gd")
func _init():
	var pals := ["fire", "plain", "bolt", "ice", "dark", "heal", "wind"]
	var sheet := Image.create(16 * 8, 16 * A.GENERATORS.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color8(15, 26, 32))
	for gi in A.GENERATORS.size():
		var an := A.new_anim("t", 16)
		an["frames"] = A.generate(A.GENERATORS[gi], 16, 3)
		an["palette"] = A.PALETTES[pals[gi]]
		for i in mini(8, an["frames"].size()):
			sheet.blend_rect(A.frame_image(an, i), Rect2i(0, 0, 16, 16), Vector2i(i * 16, gi * 16))
	sheet.resize(sheet.get_width() * 5, sheet.get_height() * 5, Image.INTERPOLATE_NEAREST)
	sheet.save_png("/tmp/gk/anim_generators.png")
	print("ok")
	quit()
