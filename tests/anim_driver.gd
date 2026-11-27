## Exercises the Animation Maker and battle playback; screenshots to /tmp/gk.
##   xvfb-run godot --path . -s tests/anim_driver.gd --rendering-driver opengl3
extends SceneTree

var t := 0
var studio
var maker
var phase := "studio"
var anim_shots := 0

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/anim_%s.png" % n)
	print("shot ", n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	if phase == "studio":
		match t:
			15:
				studio = current_scene
				var mc = studio.tools["move"]
				mc.list.select(0)
				mc._select(0)            # Ember
				mc._edit_anim()           # opens its animation in the maker
			30:
				maker = studio.tools["anim"]
				print("maker opened: ", maker._cur_id(), " frames=", maker.anims[maker.cur]["frames"].size())
				shot("1_maker_top")
			35:
				# Paint a little: draw a line and fill, like a finger would.
				var cv = maker.canvas
				cv.push_undo()
				cv._last = Vector2i(-1, -1)
				for i in 10:
					cv._apply(cv._origin() + Vector2(10 + i * 18, 40 + i * 12))
				cv.painted.emit()
				maker._add_blank()
				maker._generate()
			45:
				var sc: ScrollContainer = maker.get_child(0)
				sc.scroll_vertical = 420
			55:
				shot("2_maker_scrolled")
				maker._revert_generate()
				maker._back_to_moves()
			65:
				var mc = studio.tools["move"]
				print("back on moves; anim link = ", mc.skills[mc.cur].get("anim", ""), " status=", maker.status_lbl.text)
				phase = "battle"
				t = 0
				change_scene_to_file("res://scenes/battle_test.tscn")
	else:
		var bs = current_scene
		if bs == null or not bs.has_method("_press"):
			return false
		if bs.cur_anim != null:
			if bs.anim_frame == 2 and anim_shots < 3:
				shot("battle_%d_%s" % [anim_shots, bs.cur_anim["id"]])
				anim_shots += 1
				bs.anim_frame = 3
			return false
		if t % 6 == 0:
			if bs.state == "main":
				bs._press("a")      # FIGHT with current plan
			elif bs.state == "after":
				bs._press("a")
			elif bs.state == "recruit":
				bs._press("b")
				bs._press("down")
				bs._press("a")
			elif bs.state == "msgs":
				bs._press("a")
		if anim_shots >= 3 or t > 4000:
			print("battle anim shots: ", anim_shots)
			return true
	return false
