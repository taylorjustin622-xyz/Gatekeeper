## Gatekeeper Studio: in-game creator tools, touch-first and portrait.
extends Control

const UI = preload("res://scripts/ui/ui_kit.gd")
const MoveCreator = preload("res://scripts/studio/move_creator.gd")
const MonsterCreator = preload("res://scripts/studio/monster_creator.gd")
const BreedingEditor = preload("res://scripts/studio/breeding_editor.gd")
const PixelForgeTool = preload("res://scripts/studio/pixel_forge_tool.gd")
const TileCreator = preload("res://scripts/studio/tile_creator.gd")
const MapCreator = preload("res://scripts/studio/map_creator.gd")
const GateEditor = preload("res://scripts/studio/gate_editor.gd")
const AnimMaker = preload("res://scripts/studio/anim_maker.gd")
const ExportTool = preload("res://scripts/studio/export_tool.gd")

const TOOLS := [
	["Moves", "move"], ["Anims", "anim"], ["Monsters", "monster"], ["Breeding", "breed"], ["Maps", "maps"], ["Gates", "gates"], ["Tiles", "tiles"], ["Pixel Forge", "forge"], ["Export", "export"],
]

var body: Control
var title: Label
var tool_bar: HBoxContainer
var top_bar: HBoxContainer
var bar_box: ScrollContainer
var tools := {}               # id -> tool node (kept alive so unsaved work survives switching)

func _ready() -> void:
	Game.set_mode("ui")
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UI.bg(self)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var top := HBoxContainer.new()
	top.add_child(UI.button("< Back", func(): Game.goto("res://scenes/launcher.tscn")))
	title = UI.label("STUDIO", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(title)
	top.add_child(UI.button("Test", func(): Game.goto("res://scenes/battle_test.tscn")))
	root.add_child(top)
	top_bar = top

	var bar_scroll := ScrollContainer.new()
	bar_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bar_scroll.custom_minimum_size = Vector2(0, 46)
	tool_bar = HBoxContainer.new()
	for t in TOOLS:
		var b := UI.button(t[0], _open.bind(t[1], t[0]), 38)
		b.disabled = t[1] == ""
		if b.disabled:
			b.tooltip_text = "Coming soon"
		tool_bar.add_child(b)
	bar_scroll.add_child(tool_bar)
	root.add_child(bar_scroll)
	bar_box = bar_scroll

	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	_open("move", "Moves")
	var ts := preload("res://scripts/ui/touch_scroll.gd").new()
	ts.name = "TouchScroll"
	add_child(ts)

func _open(id: String, name_: String) -> Control:
	if id == "":
		return null
	title.text = name_.to_upper()
	if not tools.has(id):
		var t: Control
		match id:
			"move":
				t = MoveCreator.new()
				t.edit_anim.connect(_on_edit_anim)
			"anim":
				t = AnimMaker.new()
				t.closed.connect(_on_anim_closed)
			"monster":
				t = MonsterCreator.new()
				t.edit_art.connect(_on_edit_art)
			"breed":
				t = BreedingEditor.new()
			"forge":
				t = PixelForgeTool.new()
				t.back_to_monsters.connect(_on_art_done)
				t.focus.connect(_set_focus)
			"tiles":
				t = TileCreator.new()
			"maps":
				t = MapCreator.new()
			"gates":
				t = GateEditor.new()
			"export":
				t = ExportTool.new()
		t.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(t)
		tools[id] = t
	for k in tools:
		tools[k].visible = k == id
	_set_focus(id == "forge" and tools[id].pages["3 Edit"].visible)
	return tools[id]

## Full-screen tools (the sprite editor) hide the Studio's own bars.
func _set_focus(on: bool) -> void:
	if top_bar:
		top_bar.visible = not on
		bar_box.visible = not on

func _on_edit_anim(anim_id: String, move_name: String) -> void:
	var maker = _open("anim", "Anims")
	maker.open_anim(anim_id, move_name)

func _on_anim_closed(anim_id: String) -> void:
	var mc = _open("move", "Moves")
	mc.refresh_anims(anim_id if Data.db.anims.has(anim_id) else "")

func _on_edit_art(id: String) -> void:
	var forge = _open("forge", "Pixel Forge")
	forge.edit_monster(id)

func _on_art_done(id: String) -> void:
	var mc = _open("monster", "Monsters")
	mc.select_id(id)
