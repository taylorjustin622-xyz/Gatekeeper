## Drives the battle screen with scripted presses and saves screenshots to /tmp/gk.
##   xvfb-run godot --path . -s tests/ui_driver.gd --rendering-driver opengl3
extends SceneTree

var screen
var t := 0
var step := 0
# Each entry runs once the screen is waiting for input (not playing messages).
# "shot:name" saves a screenshot.
var steps := [
	"shot:main", "right", "a", "shot:plan", "down", "down", "down", "a", "shot:main_cmd",
	"a", "shot:cmd_action", "right", "a", "shot:cmd_skill", "a", "shot:after_skill",
	"a", "a", "a", "a", "a", "a", "a", "a", "a", "a",
	"a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "shot:later",
]
var cooldown := 0

func _initialize() -> void:
	screen = load("res://scenes/battle_test.tscn").instantiate()
	root.add_child(screen)

func _process(_d: float) -> bool:
	t += 1
	if cooldown > 0:
		cooldown -= 1
		return false
	if screen.state == "msgs":
		screen._press("a")
		cooldown = 2
		return false
	if step >= steps.size():
		print("done at frame %d, state=%s result=%s" % [t, screen.state, screen.eng.result])
		return true
	var s: String = steps[step]
	step += 1
	if s.begins_with("shot:"):
		await_frame_shot(s.substr(5))
	else:
		screen._press(s)
	cooldown = 3
	return t > 20000

func await_frame_shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/ui_%02d_%s.png" % [step, n])
	print("shot ", n, " state=", screen.state)
