## Balance tournament: 1v1 round robin + random 3v3 teams within each rank, all at the same level.
## Run: LV=25 godot --headless --path . -s tests/balance_tourney.gd   (writes /tmp/tourney.tsv)
## A healthy rank has every monster winning roughly 35-65%.
extends SceneTree
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Rng = preload("res://scripts/core/rng.gd")
var db
var LV := int(OS.get_environment("LV")) if OS.get_environment("LV") != "" else 25
func fight(pa: Array, pb: Array, seed: int) -> int:
	var rng = Rng.new(seed)
	var p := []; var f := []
	for id in pa: p.append(Battler.from_species(db.species[id], LV, rng))
	for id in pb: f.append(Battler.from_species(db.species[id], LV, rng, true))
	var eng = BattleEngine.new(); eng.setup(db, rng, p, f); eng.start()
	var n := 0
	while not eng.over and n < 60:
		eng.play_turn(["mixed", "charge"][seed % 2]); n += 1
	if eng.result == "win": return 1
	if eng.result == "lose": return -1
	return 0
func _init():
	db = DB.new(); db.load_all()
	var out := []
	for tier in range(1, 7):
		var ids := []
		for id in db.species:
			if int(db.species[id].get("tier", 1)) == tier: ids.append(id)
		var w := {}; var g := {}
		for id in ids: w[id] = 0.0; g[id] = 0
		# 1v1 round robin, both sides, 4 seeds
		for i in ids.size():
			for j in ids.size():
				if i == j: continue
				for s in 4:
					var r := fight([ids[i]], [ids[j]], i * 1000 + j * 10 + s)
					g[ids[i]] += 1; g[ids[j]] += 1
					if r == 1: w[ids[i]] += 1
					elif r == -1: w[ids[j]] += 1
					else: w[ids[i]] += 0.5; w[ids[j]] += 0.5
		var w3 := {}; var g3 := {}
		for id in ids: w3[id] = 0.0; g3[id] = 0
		var rng = Rng.new(tier * 77)
		for s in 400:
			var pool := ids.duplicate()
			var ta := []; var tb := []
			for k in 3:
				ta.append(pool.pop_at(rng.rand(pool.size())))
				tb.append(pool.pop_at(rng.rand(pool.size())))
			var r := fight(ta, tb, 50000 + s)
			for id in ta:
				g3[id] += 1
				w3[id] += 1.0 if r == 1 else (0.5 if r == 0 else 0.0)
			for id in tb:
				g3[id] += 1
				w3[id] += 1.0 if r == -1 else (0.5 if r == 0 else 0.0)
		for id in ids:
			out.append("%d\t%s\t%.0f\t%.0f" % [tier, id, 100.0 * w[id] / maxf(1, g[id]), 100.0 * w3[id] / maxf(1, g3[id])])
	var f = FileAccess.open("/tmp/tourney.tsv", FileAccess.WRITE)
	f.store_string("tier\tid\tduel\tteam\n" + "\n".join(out))
	f.close()
	print("done")
	quit()
