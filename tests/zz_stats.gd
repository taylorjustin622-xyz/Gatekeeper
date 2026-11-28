extends SceneTree
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const Rng = preload("res://scripts/core/rng.gd")
func _init():
	var db = DB.new(); db.load_all()
	for lv in [10, 20, 35]:
		var by := {}
		for id in db.species:
			var b = Battler.from_species(db.species[id], lv, Rng.new(5))
			var t := int(db.species[id].get("tier", 1))
			if not by.has(t): by[t] = []
			by[t].append([b.max_hp, b.max_mp, b.atk, b.def, b.agl, b.intel])
		for t in range(1, 7):
			var avg := [0, 0, 0, 0, 0, 0]
			for r in by[t]:
				for k in 6: avg[k] += r[k]
			for k in 6: avg[k] = avg[k] / by[t].size()
			print("lv", lv, " tier", t, " HP MP ATK DEF AGL INT ", avg)
	quit()
