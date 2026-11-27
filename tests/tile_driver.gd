## Drives the Tile Creator: browse, flags, paint, palette, import a 2x screenshot, save.
extends SceneTree

var t := 0
var tc

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/tile_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("tiles", "Tiles")
			tc = current_scene.tools["tiles"]
		25:
			shot("1_tiles")
			print("min width: ", tc.get_combined_minimum_size().x)
			tc._select_set(tc.sets.map(func(x): return x["id"]).find("overworld"))
			tc._select_tile(1)
		30:
			shot("2_tallgrass")
			print("tall grass flags: ", tc.ts()["tiles"][1]["flags"])
			tc._show_page("Paint")
		38:
			shot("3_paint")
			tc._select_set(tc.sets.map(func(x): return x["id"]).find("interior"))
			tc._show_page("Import")
			tc.load_import("/tmp/forge_in/room_screenshot.png")
		46:
			shot("4_import")
			print("scale guess: ", tc.imp_scale.selected + 1)
			tc._do_import()
			print("import: ", tc.status_lbl.text)
		52:
			tc._show_page("Tiles")
		58:
			shot("5_after_import")
			tc._save()
			print("save: ", tc.status_lbl.text)
			print("atlas png: ", FileAccess.file_exists("res://assets/art/tiles/interior.png"))
			return true
	return false
