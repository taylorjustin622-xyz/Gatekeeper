## Loads all JSON game data. Used by the Data autoload and directly by tests.
extends RefCounted

var species: Dictionary = {}
var skills: Dictionary = {}
var items: Dictionary = {}
var anims: Dictionary = {}

func load_all(root: String = "res://data") -> void:
	var index = _read(root + "/index.json")
	for id in index.get("species", []):
		var s = _read("%s/species/%s.json" % [root, id])
		if s:
			s["wild_level"] = s.get("wild_level", 3)
			species[id] = s
	for sk in _read(root + "/skills.json").get("skills", []):
		skills[sk["id"]] = sk
	for it in _read(root + "/items.json").get("items", []):
		items[it["id"]] = it
	if FileAccess.file_exists(root + "/anims.json"):
		for an in _read(root + "/anims.json").get("anims", []):
			anims[an["id"]] = an

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Data: cannot open " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Data: bad JSON in " + path)
		return {}
	return parsed
