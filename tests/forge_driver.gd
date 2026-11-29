## Drives Pixel Forge: phone browser, load a photo, crop, forge, use, edit, save + assign; sheet slicing.
extends SceneTree

var t := 0
var pf

func shot(n: String) -> void:
	root.get_texture().get_image().save_png("/tmp/gk/forge_%s.png" % n)

func _initialize() -> void:
	change_scene_to_file("res://scenes/studio.tscn")

func _process(_d: float) -> bool:
	t += 1
	match t:
		15:
			current_scene._open("forge", "Pixel Forge")
			pf = current_scene.tools["forge"]
			pf.crop_view.visible = false
			pf.browser.open("/tmp/forge_in")
		30:
			shot("1_browser")
			print("min width: ", pf.get_combined_minimum_size().x)
			pf.load_file("/tmp/forge_in/drawing.jpg")
			pf.crop_view.crop = Rect2(0.2, 0.05, 0.6, 0.9)
			pf.crop_view.changed.emit()
		38:
			shot("2_source_crop")
			pf._show_page("2 Forge")
		46:
			shot("3_forge")
			print("forge: ", pf.status_lbl.text)
			pf._use("outline")
		50:
			# pinch: two fingers spreading apart zoom in, a stroke started by finger 1 is undone
			var c = pf.canvas
			var before: String = c.get_pixels()
			var t0 := InputEventScreenTouch.new(); t0.index = 0; t0.pressed = true; t0.position = Vector2(150, 150)
			c._gui_input(t0)
			var m := InputEventMouseButton.new(); m.button_index = MOUSE_BUTTON_LEFT; m.pressed = true; m.position = Vector2(150, 150)
			c._gui_input(m)
			var t1 := InputEventScreenTouch.new(); t1.index = 1; t1.pressed = true; t1.position = Vector2(200, 200)
			c._gui_input(t1)
			var d := InputEventScreenDrag.new(); d.index = 1; d.position = Vector2(300, 300)
			c._gui_input(d)
			print("pinch zoom=", c.zoom, " stroke undone=", c.get_pixels() == before)
			for i in [0, 1]:
				var u := InputEventScreenTouch.new(); u.index = i; u.pressed = false
				c._gui_input(u)
			c.set_zoom(1)
			c.pan = Vector2.ZERO
		52:
			pf._open_sheet("colours")
		53:
			shot("4b_colours")
			pf._open_sheet("save")
		54:
			shot("4c_save")
			pf._close_sheets()
		56:
			shot("4_edit")
			pf.name_edit.text = "zz_forge_test"
			pf.assign.select(pf.assign_ids.find("gustling") + 1)
			pf._save()
			print("save: ", pf.status_lbl.text)
			print("gustling sprite: ", root.get_node("Data").db.species["gustling"]["sprite"])
			print("texture ok: ", root.get_node("Data").texture("res://assets/art/monsters/zz_forge_test.png") != null)
			pf.load_file("/tmp/forge_in/sheet.png")
			pf._find_sprites()
			print("sheet: ", pf.status_lbl.text, " boxes ", pf.sheet_boxes.size())
			pf._next_sprite()
		60:
			shot("5_sheet")
			pf._show_page("2 Forge")
		68:
			shot("6_sheet_forge")
			return true
	return false
