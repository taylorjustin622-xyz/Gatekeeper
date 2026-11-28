extends SceneTree
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Rng = preload("res://scripts/core/rng.gd")
func _init():
	var db = DB.new(); db.load_all()
	var ids: Array = db.species.keys()
	var waste := {}
	var uses := {}
	var long := 0
	var plans := ["charge", "mixed", "cautious", "no_mp"]
	for s in 1500:
		var rng = Rng.new(s + 11)
		var p := []; var f := []
		for i in 3:
			p.append(Battler.from_species(db.species[ids[rng.rand(ids.size())]], 20, rng))
			f.append(Battler.from_species(db.species[ids[rng.rand(ids.size())]], 20, rng, true))
		var eng = BattleEngine.new(); eng.setup(db, rng, p, f); eng.start()
		var n := 0
		while not eng.over and n < 80:
			eng.play_turn(plans[s % 4]); n += 1
			var last := ""
			for e in eng.events:
				if e["t"] != "msg": continue
				var t: String = e["text"]
				for w in [" uses ", " breathes "]:
					if w in t:
						last = t.split(w)[1].trim_suffix("!")
						uses[last] = uses.get(last, 0) + 1
				for bad in ["lacks MP", "does nothing", "is unaffected", "unharmed", "takes no damage", "but nothing"]:
					if bad in t and last != "":
						waste[last + " (" + bad + ")"] = waste.get(last + " (" + bad + ")", 0) + 1
		if n >= 80: long += 1
	print("battles over 80 turns: ", long, " / 1500")
	var lst := []
	for k in waste:
		var mv: String = k.split(" (")[0]
		lst.append([float(waste[k]) / maxf(1, uses.get(mv, 1)), waste[k], uses.get(mv, 0), k])
	lst.sort_custom(func(a, b): return a[0] > b[0])
	for x in lst.slice(0, 20): print("  %.0f%% of %d uses wasted: %s" % [x[0] * 100, x[2], x[3]])
	quit()
