## Title / launcher: Play or open the Studio.
extends Control

const UI = preload("res://scripts/ui/ui_kit.gd")

func _ready() -> void:
	Game.set_mode("ui")
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UI.bg(self)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size = Vector2(260, 0)
	c.add_child(v)
	var t := UI.label("GATEKEEPER", 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sprite := TextureRect.new()
	sprite.texture = load("res://assets/art/monsters/blobbit.png")
	sprite.custom_minimum_size = Vector2(96, 96)
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	v.add_child(sprite)
	v.add_child(UI.button("WALK AROUND", func():
		Game.walk = {"map": "rootvale"}
		Game.goto("res://scenes/walk.tscn"), 56))
	v.add_child(UI.button("PLAY TEST BATTLE", func(): Game.pending_foes = []; Game.goto("res://scenes/battle_test.tscn"), 56))
	v.add_child(UI.button("BESTIARY", func(): Game.goto("res://scenes/bestiary.tscn"), 56))
	v.add_child(UI.button("STUDIO", func(): Game.goto("res://scenes/studio.tscn"), 56))
	var note := UI.label("M1 build", 13, UI.ACCENT)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
