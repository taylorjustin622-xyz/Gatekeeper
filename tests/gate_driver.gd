## Drives the Gate editor: settings, monster pool, room painting, preview, walk the gate.
extends SceneTree

var t := 0
var ge

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/gate_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("gates", "Gates")
			ge = current_scene.tools["gates"]
		28:
			shot("1_gate")
			print("min width: ", ge.get_combined_minimum_size().x)
			ge._show_page("Monsters")
		36:
			shot("2_monsters")
			ge._show_page("Rooms")
			ge.chunk_i = 2
			ge.chunk_pick.select(2)
			ge._show_chunk()
		44:
			shot("3_rooms_donut")
			ge._new_chunk()
			ge._set_brush("P")
			var r: Rect2 = ge._chunk_rect()
			var cell: float = r.size.x / 10.0
			for p in [Vector2i(3, 3), Vector2i(6, 3), Vector2i(3, 5), Vector2i(6, 5)]:
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				ev.position = r.position + (Vector2(p) + Vector2(0.5, 0.5)) * cell
				ge._chunk_input(ev)
			ge._set_brush("W")
			var ev2 := InputEventMouseButton.new()
			ev2.button_index = MOUSE_BUTTON_LEFT
			ev2.pressed = true
			ev2.position = r.position + Vector2(9.5, 4.5) * cell    # close the east exit
			ge._chunk_input(ev2)
			print("new room exits: ", ge.exits_lbl.text)
		52:
			shot("4_new_room")
			ge._show_page("Preview")
		60:
			shot("5_preview_f1")
			ge.pv_floor[2].call(3)
			ge._generate()
		68:
			shot("6_preview_f3")
			print("preview: ", ge.pv_info.text)
			ge._walk()
			print("walk: ", ge.status_lbl.text)
		90:
			shot("7_walk_gate")
			print("scene ", current_scene.name, " map ", current_scene.map.get("name", ""))
			return true
	return false
