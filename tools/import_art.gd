## Batch art import: converts pictures with Pixel Forge and saves them as monster sprites,
## at each monster's body size (small 64 / medium 96 / large 128).
##   godot --headless --path . -s tools/import_art.gd -- wickling=/path/a.jpg hollowhelm=/path/b.jpg
## Options (before the pairs): colors=8 outline=0 tol=auto fill=100 cleanup=1 squeeze=1.35 preview=/tmp/sheet.png
extends SceneTree

const Forge = preload("res://scripts/core/pixel_forge.gd")
const DB = preload("res://scripts/core/data_db.gd")

func _init() -> void:
	var db = DB.new()
	db.load_all()
	var opts := {"colors": 8, "outline": false, "cleanup": 1, "fill": 100}
	var preview := ""
	var done := []
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"colors":
				opts["colors"] = int(kv[1])
			"outline":
				opts["outline"] = kv[1] == "1"
			"tol":
				if kv[1] != "auto":
					opts["bg_tol"] = int(kv[1])
			"preview":
				preview = kv[1]
			"fill":
				opts["fill"] = int(kv[1])      # % of the box the monster may fill (painted art: ~75)
			"cleanup":
				opts["cleanup"] = int(kv[1])
			"squeeze":
				opts["squeeze"] = float(kv[1])   # pixel art: allow shrinking by up to this much in one step
			_:
				var id: String = kv[0]
				if not db.species.has(id):
					print("SKIP unknown monster: ", id)
					continue
				var src := Image.load_from_file(kv[1])
				if src == null or src.is_empty():
					print("SKIP unreadable: ", kv[1])
					continue
				var o := opts.duplicate()
				o["size"] = Forge.sprite_px(db.species[id])
				if not o.has("bg_tol"):
					o["bg_tol"] = Forge.auto_tolerance(Forge.prepare(src))
				var r := Forge.forge(src, o)
				if r["error"] != "":
					print("FAIL ", id, ": ", r["error"])
					continue
				var path: String = db.species[id].get("sprite", "res://assets/art/monsters/%s.png" % id)
				r["image"].save_png(ProjectSettings.globalize_path(path))
				done.append(r["image"])
				print("%s: %s %dpx, art grid %.1f, monster %s, %d colours" % [id, db.species[id]["size"],
					o["size"], r["grid"], r["image"].get_used_rect().size, r["palette"].size()])
	if preview != "" and not done.is_empty():
		var sheet := Image.create(done.size() * 132, 132, false, Image.FORMAT_RGBA8)
		sheet.fill(Color8(104, 128, 124))
		for i in done.size():
			var im: Image = done[i]
			sheet.blend_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(i * 132 + (132 - im.get_width()) / 2, 130 - im.get_height()))
		sheet.resize(sheet.get_width() * 3, sheet.get_height() * 3, Image.INTERPOLATE_NEAREST)
		sheet.save_png(preview)
	quit()
