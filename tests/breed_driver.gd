## Drives the Breeding editor: comma-list add with a typo, table, tester, tree, rules, save.
extends SceneTree

var t := 0
var be

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/breed_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("breed", "Breeding")
			be = current_scene.tools["breed"]
		25:
			shot("1_recipes")
			print("min width: ", be.get_combined_minimum_size().x)
			be.in_a.text = "Gustling, roc*"
			be.lock_a.button_pressed = true
			be.in_b.text = "Blobbit, Sprotkin, Arcane"
			be.in_child.select(be.species_ids.find("burrowbug"))
			be._add_recipes()
			print("add: ", be.status_lbl.text)
			print("in_a kept (locked): ", be.in_a.text)
		32:
			shot("2_added")
			be._show_page("Table")
			be.t_fam.select(0)
			be._refresh_table()
		40:
			shot("3_table")
			be._show_page("Tester")
			be.ts_a.select(be.species_ids.find("blobbit"))
			be.ts_b.select(be.species_ids.find("sproutkin"))
			be._run_tester()
		48:
			shot("4_tester")
			be._show_page("Tree")
			be.tr_pick.select(be.species_ids.find("burrowbug"))
			be._run_tree()
		56:
			shot("5_tree")
			be._show_page("Rules")
		62:
			shot("6_rules")
			be._save()
			print("save: ", be.status_lbl.text)
			print("recipes on disk: ", root.get_node("Data").db.breeding["recipes"].size())
		70:
			return true
	return false
