## Rootvale south exit -> Mossy Cave floor 1 -> stairs -> floor 2 -> back out via floor 1? (exit portal on 1F)
extends SceneTree

var t := 0

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/gatewalk_%s.png" % n)

func _initialize() -> void:
	root.get_node("Game").walk = {"map": "rootvale", "pos": Vector2i(10, 16), "face": "down"}
	change_scene_to_file("res://scenes/walk.tscn")

func go(w, d: String) -> void:
	w._try_move(d)
	if w.moving:
		w.move_t = 1.0
		w._process(0.0)

func _find(w, pred: Callable) -> Dictionary:
	for e in w.map["entities"]:
		if pred.call(e):
			return e
	return {}

func _process(_d: float) -> bool:
	t += 1
	var w = current_scene
	match t:
		20:
			go(w, "down")
			print("after south exit: ", w.map["id"], " ", w.pos, " text: ", w.text_lines)
		26:
			shot("1_cave_f1")
			w.text_lines = []
			# jump next to the stairs and take them
			var st := _find(w, func(e): return e["type"] == "warp" and int(e.get("floor", 0)) == 2)
			w.pos = Vector2i(int(st["x"]), int(st["y"]) - 1)
			go(w, "down")
			if w.map["id"].ends_with("_1"):
				w.pos = Vector2i(int(st["x"]) - 1, int(st["y"]))
				go(w, "right")
			print("after stairs: ", w.map["name"], " text: ", w.text_lines)
		32:
			shot("2_cave_f2")
			w.text_lines = []
			# back out: simulate the floor-1 exit portal
			w._gate_warp({"gate": "mossy_cave", "floor": 0, "note": "You left the gate."})
			print("after exit: ", w.map["id"], " ", w.pos, " gate state: ", root.get_node("Game").walk.get("gate", "none"))
		38:
			shot("3_back_home")
			return true
	return false
