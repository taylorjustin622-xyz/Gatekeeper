## Drives the Move Creator: search, edit effects, save, and the data check. Screenshots to /tmp/gk.
##   xvfb-run godot --path . -s tests/studio_driver.gd --rendering-driver opengl3
extends SceneTree

var t := 0
var mc

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/studio_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/launcher.tscn")

func scroll_form(px: int) -> void:
	for c in mc.get_children():
		if c is ScrollContainer:
			c.scroll_vertical = px

func _process(_d: float) -> bool:
	t += 1
	match t:
		10:
			shot("1_launcher")
			change_scene_to_file("res://scenes/studio.tscn")
		25:
			mc = current_scene.tools["move"]
			mc.search.text = "blood"
			mc.search.text_changed.emit("blood")
			mc._select(mc.shown[0])
		35:
			shot("2_search_bloodwhip")
			mc.search.text = ""
			mc.search.text_changed.emit("")
			var i := -1
			for k in mc.skills.size():
				if mc.skills[k]["id"] == "solar_flare":
					i = k
			mc._select(i)
		45:
			scroll_form(480)
		50:
			shot("3_solarflare_effects")
			mc.add_group.select(0)
			mc._fill_effect_picker()
			mc.add_effect.select(mc.group_effects.find("confuse"))
			mc._add_effect()
		58:
			scroll_form(560)
		62:
			shot("4_added_confuse")
			mc._save()
			print("save 1: ", mc.status_lbl.text)
			print("solar flare effects now: ", root.get_node("Data").db.skills["solar_flare"]["effects"])
			# A bad move must be refused by the data check.
			mc._new()
			mc.f["name"].text = "Attack"
			mc.f["name"].text_changed.emit("Attack")
			mc._save()
			print("save 2: ", mc.status_lbl.text.replace("\n", " | "))
		70:
			shot("5_refused")
			return true
	return false
