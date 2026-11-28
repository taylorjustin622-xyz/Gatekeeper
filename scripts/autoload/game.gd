## Global run state (party, inventory, owned species) and screen-mode switching.
extends Node

const Rng = preload("res://scripts/core/rng.gd")

var rng = Rng.new()
var party: Array = []
var farm: Array = []
var inventory := {"herb": 5, "jerky": 3, "antidote": 2}
var owned_species: Dictionary = {}
var seen_species: Dictionary = {}   # met in battle (for the Bestiary)
var gold := 0
## Walk-test / overworld state: {map, pos, face, from_studio, opened: {}, beaten: {}}
var walk: Dictionary = {}
## Set by the overworld before a battle: [{species, level, entity?}]. Empty = random test battle.
var pending_foes: Array = []

## "pixel": the 320x576 game screen (2x a Game Boy-style 160x288 layout), integer-scaled.
## "ui": a 360-wide touch layout for the Studio and menus.
func _ready() -> void:
	# The game is portrait-only. Project settings already say so; asking again at start-up also
	# covers runs launched from the Android editor, which itself only works in landscape.
	if OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_PORTRAIT)

func set_mode(mode: String) -> void:
	var w := get_window()
	if mode == "pixel":
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		w.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
		w.content_scale_size = Vector2i(320, 576)
	else:
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		w.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL
		w.content_scale_size = Vector2i(360, 640)

func goto(scene: String) -> void:
	get_tree().change_scene_to_file(scene)
