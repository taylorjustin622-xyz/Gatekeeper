## Opens the launcher and Studio, edits moves, saves, and screenshots each step.
##   xvfb-run godot --path . -s tests/studio_driver.gd --rendering-driver opengl3
extends SceneTree

var t := 0
var mc

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/studio_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/launcher.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		10:
			shot("1_launcher")
			change_scene_to_file("res://scenes/studio.tscn")
		25:
			shot("2_moves")
			mc = current_scene.body.get_child(0)
			mc.list.select(8)
			mc._select(8)   # Drowse (status)
		35:
			shot("3_status_move")
			mc._new()
		45:
			mc.f["name"].text = "Thunderclap"
			mc.f["name"].text_changed.emit("Thunderclap")
			mc.f["element"].select(3)  # bolt
			mc.f["element"].item_selected.emit(3)
			mc.f["target"].select(1)
			mc.f["target"].item_selected.emit(1)
			mc.f["power"][0][2].call(14)
			mc.f["power"][0][3].text_submitted.emit("14")
		55:
			shot("4_new_move")
			mc._save()
		65:
			shot("5_saved")
			var db = root.get_node("Data").db
			print("saved ok: ", db.skills.has("new_move"), " name=", db.skills.get("new_move", {}).get("name"),
				" power=", db.skills.get("new_move", {}).get("power"), " total=", db.skills.size())
			print("status: ", mc.status_lbl.text)
			return true
	return false
