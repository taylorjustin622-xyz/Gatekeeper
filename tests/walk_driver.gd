## Drives the walk-test step by step: sign, house (door warp), healer across the counter,
## back out, chest, then tall grass until a wild battle starts.
extends SceneTree

var t := 0
var w
var steps := []
var shots := 0

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/walk_%s.png" % n)

func _initialize() -> void:
	root.get_node("Game").walk = {"map": "rootvale"}
	change_scene_to_file("res://scenes/walk.tscn")
	var path := "dddd" + "lU"           # to (9,10): face the sign at (8,10) -> 'l' then read
	steps = ["shot:1_start", "D", "D", "D", "D", "L", "face:left", "A", "shot:2_sign", "A", "A",
		"U", "U", "U", "R", "U", "U", "U", "shot:3_house_inside", "U", "U", "U", "A", "shot:4_healer", "A",
		"D", "D", "D", "shot:5_back_out", "pos",
		"grass"]

func go(d: String) -> void:
	w._try_move(d)
	if w.moving:
		w.move_t = 1.0
		w._process(0.0)

func _process(_d: float) -> bool:
	t += 1
	if t < 20 or t % 4 != 0:
		return false
	w = current_scene
	if steps.is_empty():
		return true
	var s: String = steps[0]
	if s == "grass":
		if w.name != "Walk":
			shot("7_battle")
			print("battle foes: ", w.eng.enemies.map(func(b): return "%s Lv%d" % [b.name, b.level]))
			return true
		if w.flash > 0:
			if shots == 0:
				shot("6_flash")
				shots = 1
			return false
		# walk into the tall grass (3..7, 13..15) and pace
		var target := Vector2i(5, 14)
		if w.pos.y < 11:
			go("down")
		elif w.pos.x > 5 and w.pos.y == 11:
			go("left")
		elif w.pos.y < 14:
			go("down")
		else:
			go("up" if w.pos.y == 15 else "down")
		return false
	steps.pop_front()
	match s:
		"U": go("up")
		"D": go("down")
		"L": go("left")
		"R": go("right")
		"A": w._button("a", true)
		"pos": print("at ", w.map["id"], " ", w.pos)
		_:
			if s.begins_with("shot:"):
				shot(s.substr(5))
				print(s, " -> ", w.map.get("id", ""), " ", w.pos, " text: ", w.text_lines)
			elif s.begins_with("face:"):
				w.face = s.substr(5)
				w.queue_redraw()
	return false
