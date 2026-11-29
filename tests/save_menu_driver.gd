## Drives the title screen, the field menu and save/load; screenshots to /tmp/gk/save_*.png.
##   xvfb-run -a godot --path . -s tests/save_menu_driver.gd --rendering-driver opengl3 --resolution 360x640
extends SceneTree

const SaveGame = preload("res://scripts/core/save_game.gd")

var t := 0
var steps: Array = []
var si := 0

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/save_%s.png" % n)
	print("shot ", n)

func g():
	return root.get_node("Game")

func w():
	return current_scene

func press(bn: String) -> void:
	w()._button(bn, true)
	if w() and w().has_method("_button"):
		w()._button(bn, false)

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/gk")
	SaveGame.dir_override = "user://driver_saves"
	for i in SaveGame.SLOTS:
		SaveGame.delete_slot(i)
	change_scene_to_file("res://scenes/launcher.tscn")
	steps = [
		func(): shot("01_title_fresh"),
		func(): current_scene._new_game(),
		func(): print("map=", g().walk.get("map"), " party=", g().party.size()),
		func(): press("menu"),
		func(): shot("02_menu"),
		func(): press("a"),                     # PARTY
		func(): shot("03_party"),
		func(): press("down"); press("a"),        # 2nd monster options
		func(): shot("04_party_opt"),
		func(): press("a"),                     # STATUS
		func(): shot("05_status"),
		func(): press("a"),                     # moves page
		func(): shot("06_status_moves"),
		func(): g().party[1].talent = "lucky"; press("a"),
		func(): shot("06b_status_profile"),
		func(): press("a"),
		func(): shot("06c_status_traits"),
		func(): press("b"); press("b"),
		func(): press("down"); press("a"),        # BAG
		func(): g().party[0].hp = 4,
		func(): shot("07_bag"),
		func(): press("a"),                     # herb -> pick monster
		func(): shot("08_bag_target"),
		func(): press("a"),
		func(): shot("09_bag_used"),
		func(): print("lead hp after herb: ", g().party[0].hp, " herbs left: ", g().inventory.get("herb", 0)),
		func(): press("a"); press("b"),
		func(): press("down"); press("down"); press("a"),   # SAVE (index 3)
		func(): shot("10_save"),
		func(): press("a"),
		func(): shot("11_saved"),
		func(): press("a"); press("a"),             # slot 1 again -> overwrite?
		func(): shot("12_overwrite_q"),
		func(): press("b"); press("b"),
		func(): g().gold = 777; g().party[0].level = 9,
		func(): press("down"); press("a"),          # TITLE
		func(): shot("13_title_q"),
		func(): press("up"); press("a"),            # YES
		func(): pass,
		func(): shot("14_title_continue"),
		func(): current_scene._show_load(),
		func(): shot("15_load"),
		func(): g().new_game(); print("cleared: party=", g().party.size(), " gold=", g().gold),
		func(): current_scene._load(0),            # autosave
		func(): pass,
		func(): print("loaded autosave: gold=", g().gold, " lead lv=", g().party[0].level, " map=", g().walk["map"], " pos=", g().walk["pos"]),
		func(): shot("16_back_in_game"),
		func():
			for i in SaveGame.SLOTS:
				SaveGame.delete_slot(i)
			quit(),
	]

func _process(_d: float) -> bool:
	t += 1
	if t % 6 == 0 and si < steps.size():
		steps[si].call()
		si += 1
	return false
