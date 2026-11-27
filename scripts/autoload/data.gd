## Global game data (species, skills, items). The Studio edits these files and calls reload().
extends Node

const DB = preload("res://scripts/core/data_db.gd")

var db = DB.new()

func _ready() -> void:
	reload()

func reload() -> void:
	db = DB.new()
	db.load_all()
	_tex_cache.clear()

var _tex_cache := {}

## Loads a sprite. Falls back to reading the PNG directly, so art made in Pixel Forge works
## before Godot has imported it.
func texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tex: Texture2D = null
	# Use Godot's imported copy only if it is newer than the PNG (Pixel Forge may have just
	# re-saved the file while the game is running).
	var imported := FileAccess.file_exists(path + ".import") and ResourceLoader.exists(path) \
		and FileAccess.get_modified_time(path + ".import") >= FileAccess.get_modified_time(path)
	if imported:
		tex = load(path)
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_tex_cache[path] = tex
	return tex

## Lists monster sprite paths (imported or not).
func sprite_paths(dir: String = "res://assets/art/monsters") -> Array:
	var out := {}
	for fn in DirAccess.get_files_at(dir):
		var n: String = fn.trim_suffix(".import").trim_suffix(".remap")
		if n.ends_with(".png"):
			out[dir + "/" + n] = true
	var arr := out.keys()
	arr.sort()
	return arr

func forget_texture(path: String) -> void:
	_tex_cache.erase(path)

## Writes JSON to res://data/<rel>. Works when running from the Godot editor (phone or PC).
func save_json(rel: String, value) -> String:
	var path := "res://data/" + rel
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Could not write %s (error %d)" % [path, FileAccess.get_open_error()]
	f.store_string(JSON.stringify(_clean(value), " ", false))
	f.close()
	return ""

## JSON parsing turns every number into a float; write whole numbers back as ints.
func _clean(v):
	match typeof(v):
		TYPE_FLOAT:
			return int(v) if v == floorf(v) else v
		TYPE_ARRAY:
			return v.map(func(x): return _clean(x))
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[k] = _clean(v[k])
			return d
	return v
