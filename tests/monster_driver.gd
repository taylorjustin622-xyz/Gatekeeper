## Drives the Monster Creator: edit, curves (drag + shape), sim, VS, census, save. Screenshots to /tmp/gk.
extends SceneTree

var t := 0
var mc

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/mon_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("monster", "Monsters")
			mc = current_scene.tools["monster"]
		25:
			shot("1_edit")
			print("min width: ", mc.get_combined_minimum_size().x)
		30:
			for c in mc.pages["Edit"].get_children():
				if c is ScrollContainer:
					c.scroll_vertical = 600
		36:
			shot("2_edit_scrolled")
			mc._show_page("Curves")
		44:
			shot("3_curves")
			var before: int = mc.C.total(mc.curves[mc.cur_curve]["data"])
			mc.graph.keyframe_dragged.emit(50, 300)
			mc.graph.drag_finished.emit()
			print("drag: total ", before, " -> ", mc.C.total(mc.curves[mc.cur_curve]["data"]), " lv50=", mc.C.sum_to(mc.curves[mc.cur_curve]["data"], 50))
		52:
			shot("4_curve_dragged")
			mc.shape_pick.select(2)
			mc.shape_total[2].call(600)
			mc._apply_shape()
			print("shape total: ", mc.C.total(mc.curves[mc.cur_curve]["data"]))
		58:
			shot("5_curve_shape")
			mc._show_page("Sim")
			mc.sim_level.value = 40
		66:
			shot("6_sim")
			mc._show_page("VS")
		74:
			shot("7_vs")
			mc._show_page("Census")
		82:
			shot("8_census")
			print("census rows: ", mc.census_list.item_count)
			mc._show_page("Edit")
			mc._new()
			mc._save_species()
			print("save new: ", mc.status_lbl.text.replace("\n", " | "))
			print("species now: ", root.get_node("Data").db.species.size())
			mc._delete()
			mc._save_species()
			print("save del: ", mc.status_lbl.text, " species ", root.get_node("Data").db.species.size())
		90:
			return true
	return false
