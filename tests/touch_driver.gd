## Simulated finger input on the Studio: drag-scrolls lists/pages without tapping buttons,
## taps still select, dropdowns open the big picker, sliders keep their drags.
extends SceneTree

var t := 0
var mc
var fails := 0

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/touch_%s.png" % n)

func ok(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1

func press(p: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = p
	e.global_position = p
	Input.parse_input_event(e)

func move(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)

var drag_from: Vector2
var drag_to: Vector2
var before := 0.0
var sel_before := -1
var steps := 0

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			mc = current_scene._open("monster", "Monsters")
		25:
			# 1) drag up on the monster list: it scrolls, selection does not change
			var r: Rect2 = mc.list.get_global_rect()
			drag_from = r.position + Vector2(r.size.x / 2, r.size.y - 10)
			drag_to = drag_from - Vector2(0, 90)
			before = mc.list.get_v_scroll_bar().value
			sel_before = mc.cur
			press(drag_from, true)
		26, 27, 28, 29, 30, 31:
			move(drag_from.lerp(drag_to, (t - 25) / 6.0))
		32:
			press(drag_to, false)
		36:
			ok(mc.list.get_v_scroll_bar().value > before + 30, "list scrolled by drag (%d -> %d)" % [before, mc.list.get_v_scroll_bar().value])
			ok(mc.cur == sel_before, "drag did not change the selected monster")
			# 2) a tap on a list row selects it
			var r: Rect2 = mc.list.get_global_rect()
			drag_from = r.position + Vector2(r.size.x / 2, 30)
			press(drag_from, true)
		37:
			press(drag_from, false)
		42:
			ok(mc.cur != sel_before, "tap selected a monster (%d -> %d)" % [sel_before, mc.cur])
			# 3) tap the Family dropdown: big picker opens
			var fam = mc.f["family"]
			var sc = fam.get_parent()
			while not (sc is ScrollContainer):
				sc = sc.get_parent()
			sc.ensure_control_visible(fam)
		44:
			var fam = mc.f["family"]
			sel_before = fam.selected
			drag_from = fam.get_global_rect().get_center()
			press(drag_from, true)
		45:
			press(drag_from, false)
		48:
			var picker = fam_overlay()
			ok(picker != null, "dropdown opened the big picker")
			shot("1_picker")
			if picker:
				var lst: ItemList = find_list(picker)
				var row := maxi(sel_before - 1, 0)
				var rr := lst.get_item_rect(row)
				drag_from = lst.get_global_rect().position + rr.get_center() - Vector2(0, lst.get_v_scroll_bar().value)
				press(drag_from, true)
		49:
			press(drag_from, false)
		54:
			ok(fam_overlay() == null, "picker closed after choosing")
			ok(mc.f["family"].selected != sel_before, "dropdown value changed (%d -> %d)" % [sel_before, mc.f["family"].selected])
			shot("2_after")
			# 4) slider drags still belong to the slider (Pixel Forge hue)
			var pf = current_scene._open("forge", "Pixel Forge")
			pf.edit_monster("yipling")
		62:
			var pf = current_scene.tools["forge"]
			var sl: HSlider = pf.shift_sl["hue"]
			before = sl.value
			var r: Rect2 = sl.get_global_rect()
			drag_from = r.get_center()
			drag_to = drag_from + Vector2(r.size.x * 0.4, 0)
			press(drag_from, true)
		63, 64, 65, 66:
			move(drag_from.lerp(drag_to, (t - 62) / 4.0))
		67:
			press(drag_to, false)
		70:
			var sl: HSlider = current_scene.tools["forge"].shift_sl["hue"]
			ok(sl.value > before + 20, "slider still drags (%d -> %d)" % [before, sl.value])
			shot("3_slider")
			print("FAILS ", fails)
			return true
	return false

func fam_overlay() -> Control:
	for c in root.get_children():
		if c is Control and c != current_scene and c.get_child_count() > 1:
			return c
	return null

func find_list(n: Node) -> ItemList:
	if n is ItemList:
		return n
	for c in n.get_children():
		var r := find_list(c)
		if r:
			return r
	return null
