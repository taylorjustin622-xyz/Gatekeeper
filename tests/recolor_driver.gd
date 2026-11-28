## Drives Monsters > "Edit / recolour art" > Pixel Forge: hue shift, save variant, back to Monsters.
extends SceneTree

var t := 0
var mc
var pf

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/recolor_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			mc = current_scene._open("monster", "Monsters")
			mc.select_id("yipling")
		22:
			shot("1_monster")
			mc._edit_art()
			pf = current_scene.tools["forge"]
		30:
			shot("2_editor")
			print("palette: ", pf.pal_base.size(), " grid ", pf.canvas.grid_size, " back ", pf.back_btn.visible)
			pf.shift_sl["hue"].value = 150
			pf.shift_sl["sat"].value = 1.2
		38:
			shot("3_shifted")
			pf._save_variant()
			print("variant: ", pf.status_lbl.text)
			print("exists: ", FileAccess.file_exists("res://assets/art/monsters/yipling_v2.png"))
			print("yipling still: ", root.get_node("Data").db.species["yipling"]["sprite"])
			pf.back_to_monsters.emit(pf.back_id)
		46:
			shot("4_back")
			print("title: ", current_scene.title.text)
			return true
	return false
