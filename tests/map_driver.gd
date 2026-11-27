## Drives the Map Creator: paint, rect, logic layer, things, map page, then walk.
extends SceneTree

var t := 0
var mc

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/map_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("maps", "Maps")
			mc = current_scene.tools["maps"]
		30:
			shot("1_paint")
			print("min width: ", mc.get_combined_minimum_size().x)
			mc._pick_brush(16)   # flowers
			mc._set_tool("rect")
			mc._on_cell(Vector2i(12, 15), "down")
			mc._on_cell(Vector2i(14, 16), "drag")
			mc._on_cell(Vector2i(14, 16), "up")
			print("rect painted: ", mc.m()["ground"][16 * 20 + 13])
		36:
			shot("2_rect")
			mc.layer_opt.select(2)
			mc.layer_opt.item_selected.emit(2)
		42:
			shot("3_logic")
			mc._show_page("Things")
			mc._things_tap(Vector2i(14, 4))
		48:
			shot("4_things_npc")
			mc._things_tap(Vector2i(10, 4))
		54:
			shot("5_things_warp")
			mc._show_page("Map")
		60:
			shot("6_map_page")
			mc._walk()
			print("walk: ", mc.status_lbl.text)
		80:
			shot("7_walk")
			print("scene: ", current_scene.name)
			return true
	return false
