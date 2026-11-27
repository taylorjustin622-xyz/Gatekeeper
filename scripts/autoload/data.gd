## Global game data (species, skills, items). The Studio edits these files and calls reload().
extends Node

const DB = preload("res://scripts/core/data_db.gd")

var db = DB.new()

func _ready() -> void:
	reload()

func reload() -> void:
	db = DB.new()
	db.load_all()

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
