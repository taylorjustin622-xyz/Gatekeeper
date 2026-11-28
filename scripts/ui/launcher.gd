## Title screen: Continue / New Game / Load Game, plus the Bestiary, Studio and test battle.
extends Control

const UI = preload("res://scripts/ui/ui_kit.gd")
const SaveGame = preload("res://scripts/core/save_game.gd")

var main_box: VBoxContainer
var load_box: VBoxContainer
var new_btn: Button
var new_armed := false

func _ready() -> void:
	Game.set_mode("ui")
	Game.counting = false
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UI.bg(self)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(280, 0)
	c.add_child(outer)
	main_box = VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 12)
	outer.add_child(main_box)
	load_box = VBoxContainer.new()
	load_box.add_theme_constant_override("separation", 10)
	load_box.visible = false
	outer.add_child(load_box)
	_build_main()

func _build_main() -> void:
	var t := UI.label("GATEKEEPER", 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(t)
	var sprite := TextureRect.new()
	sprite.texture = load("res://assets/art/monsters/blobbit.png")
	sprite.custom_minimum_size = Vector2(96, 96)
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	main_box.add_child(sprite)
	var last := SaveGame.latest()
	if last >= 0:
		var b := UI.button("CONTINUE", func(): _load(last), 56)
		main_box.add_child(b)
		var l := UI.label(SaveGame.slot_name(last) + "  " + SaveGame.describe(last), 13, UI.ACCENT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		main_box.add_child(l)
	new_btn = UI.button("NEW GAME", _new_game, 56)
	main_box.add_child(new_btn)
	if last >= 0:
		main_box.add_child(UI.button("LOAD GAME", _show_load, 50))
	main_box.add_child(UI.button("BESTIARY", func(): Game.return_scene = ""; Game.goto("res://scenes/bestiary.tscn"), 50))
	main_box.add_child(UI.button("STUDIO", func(): Game.goto("res://scenes/studio.tscn"), 50))
	main_box.add_child(UI.button("TEST BATTLE", func(): Game.pending_foes = []; Game.goto("res://scenes/battle_test.tscn"), 44))
	var note := UI.label("M1 build", 13, UI.ACCENT)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(note)

func _new_game() -> void:
	# a new game will replace the autosave: ask for a second tap first
	if FileAccess.file_exists(SaveGame.slot_path(0)) and not new_armed:
		new_armed = true
		new_btn.text = "TAP AGAIN - replaces autosave"
		return
	Game.new_game()
	Game.walk = {"map": "rootvale"}
	Game.goto("res://scenes/walk.tscn")

func _load(i: int) -> void:
	var warn: Array = SaveGame.load_slot(i, Game, Data.db)
	if warn.size() == 1 and warn[0] == "That save can't be read.":
		_show_load()
		return
	for w in warn:
		push_warning(w)
	Game.goto("res://scenes/walk.tscn")

func _show_load() -> void:
	main_box.visible = false
	load_box.visible = true
	for ch in load_box.get_children():
		ch.queue_free()
	var t := UI.label("LOAD GAME", 26)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	load_box.add_child(t)
	for i in SaveGame.SLOTS:
		var d := SaveGame.read_slot(i)
		var b := UI.button("%s\n%s" % [SaveGame.slot_name(i), SaveGame.describe(i)], func(): _load(i), 64)
		b.disabled = d.is_empty()
		load_box.add_child(b)
	load_box.add_child(UI.button("< Back", func():
		load_box.visible = false
		main_box.visible = true, 44))
