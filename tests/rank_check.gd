## How often a monster beats one of the rank below at the same level (should be well over half).
## Run: godot --headless --path . -s tests/rank_check.gd
extends SceneTree
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Rng = preload("res://scripts/core/rng.gd")
func _init():
	var db = DB.new(); db.load_all()
	var by := {}
	for id in db.species:
		var t := int(db.species[id]["tier"])
		if not by.has(t): by[t] = []
		by[t].append(id)
	for t in range(1, 6):
		var w := 0; var n := 0
		for s in 400:
			var rng = Rng.new(s * 3 + t)
			var a = Battler.from_species(db.species[by[t + 1][rng.rand(by[t + 1].size())]], 25, rng)
			var b = Battler.from_species(db.species[by[t][rng.rand(by[t].size())]], 25, rng, true)
			var eng = BattleEngine.new(); eng.setup(db, rng, [a], [b]); eng.start()
			var k := 0
			while not eng.over and k < 60:
				eng.play_turn("mixed"); k += 1
			n += 1
			if eng.result == "win": w += 1
		print("rank %d beats rank %d (same level): %d%%" % [t + 1, t, 100 * w / n])
	quit()
