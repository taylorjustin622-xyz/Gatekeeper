## Headless test runner:  godot --headless --path . -s tests/run_tests.gd
extends SceneTree

const Rng = preload("res://scripts/core/rng.gd")
const DB = preload("res://scripts/core/data_db.gd")
const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")

var passed := 0
var failed := 0

func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)

func _init() -> void:
	test_formulas()
	test_personality()
	var db = DB.new()
	db.load_all()
	test_data(db)
	test_battles(db)
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func test_formulas() -> void:
	var rng = Rng.new(1)
	# Strong attacker: damage centres on (AT - DF/2)/2.
	var total := 0
	for i in 2000:
		total += F.normal_damage(100, 40, rng)
	var avg := total / 2000.0
	check(absf(avg - 40.0) < 2.5, "normal damage mean ~40 (got %.2f)" % avg)
	# Weak attacker: 0 or 1.
	var ok := true
	for i in 200:
		var d := F.normal_damage(10, 100, rng)
		ok = ok and d >= 0 and d <= 1
	check(ok, "weak attack does 0-1")
	# Middle band: AT between DF and DF*8/7.
	ok = true
	for i in 200:
		var d := F.normal_damage(52, 100, rng)   # DF = 50
		ok = ok and d >= 0 and d <= 3
	check(ok, "middle band small damage")
	check(F.resist_scale(100, 1, 0) == 100, "spell res0 = 100%")
	check(F.resist_scale(100, 1, 3) == 0, "spell res3 immune")
	check(F.resist_scale(64, 3, 0) == 84, "slash res0 = 42/32")
	check(F.status_chance("a", 1) == 256, "status A res1 = 100%")
	check(F.status_chance("b", 2) == 127, "status B res2 = 50%")
	check(F.status_chance("a", 1, true) == 216, "magic wall shifts A->B")
	check(F.def_up(20, 20, true) == 30, "def up +half")
	check(F.def_up(39, 20, false) == 40, "enemy def up caps at 2x")
	check(F.agl_up(500, 300) == 511, "agl cap 511")
	check(F.poison_damage(80, false, rng) == 5, "poison maxHP/16")
	check(F.poison_damage(60, true, rng) == 10, "deadly poison maxHP/6")
	check(F.run_succeeds(1, 20, 10, rng), "auto run when 5+ levels higher")
	check(F.join_chance(9 * 16, 3) == 0, "join 0% at p=9")
	check(F.join_chance(1600, 3) == 230, "join caps at 90%")
	check(F.join_chance(0, 0) == 256, "wild level 0 always joins")
	check(F.join_chance(1600, 7) == 0, "wild level 7 never joins")
	check(F.scale_fp(30, 1, false) == 150, "new species wild1 x5")
	check(F.scale_fp(30, 3, true) == 3, "owned wild3 /8")
	var minspeed := 999
	for i in 500:
		minspeed = mini(minspeed, F.speed_score(1, rng))
	check(minspeed == 2, "speed score floor 2")

func test_personality() -> void:
	var p := {"bravery": 100, "prudence": 100, "caring": 100, "motivation": 100}
	P.train(p, "charge", 5)
	check(p["bravery"] == 107 and p["prudence"] == 99 and p["motivation"] == 104, "charge training lv<10")
	var q := {"bravery": 200, "prudence": 200, "caring": 200, "motivation": 10}
	check(P.affinity(q, "charge") == 25, "affinity row 0 charge")
	var r := {"bravery": 0, "prudence": 0, "caring": 0, "motivation": 0}
	check(P.affinity(r, "command") == 5, "affinity row 26")
	var rng = Rng.new(3)
	check(P.obedience(p, 0, "charge", rng) == "obey", "tame monster obeys")
	check(P.obedience(r, 250, "charge", rng) == "idle", "feral, flat traits idles")

func test_data(db) -> void:
	check(db.species.size() == 6, "6 species loaded")
	check(db.skills.size() >= 16, "16+ skills loaded")
	for id in db.species:
		for sid in db.species[id]["skills"]:
			check(db.skills.has(sid), "%s skill %s exists" % [id, sid])
		check(ResourceLoader.exists(db.species[id]["sprite"]) or FileAccess.file_exists(db.species[id]["sprite"]),
			"%s sprite exists" % id)

func test_battles(db) -> void:
	var wins := 0
	var losses := 0
	var recruits := 0
	var max_turns := 0
	var ids: Array = db.species.keys()
	for seed in 200:
		var rng = Rng.new(seed)
		var party := []
		for i in 3:
			party.append(Battler.from_species(db.species[ids[(seed + i) % 6]], 8, rng))
		var foes := []
		for i in 1 + seed % 3:
			foes.append(Battler.from_species(db.species[ids[(seed * 7 + i) % 6]], 6, rng, true))
		var eng = BattleEngine.new()
		eng.setup(db, rng, party, foes)
		eng.start()
		var plans := ["charge", "mixed", "cautious", "command"]
		while not eng.over and eng.turn < 60:
			var plan: String = plans[seed % 4]
			var cmds := {}
			if plan == "command":
				for b in eng.living(0):
					cmds[b.slot] = {"kind": "attack", "target_slot": 0}
			var item := {}
			if eng.turn == 1 and seed % 5 == 0:
				item = {"id": "jerky", "side": 1, "slot": 0}
			var ev: Array = eng.play_turn(plan, cmds, item)
			check(not ev.is_empty(), "turn produced events")
		max_turns = maxi(max_turns, eng.turn)
		if eng.result == "win":
			wins += 1
			if eng.recruit != null:
				recruits += 1
		elif eng.result == "lose":
			losses += 1
		for b in party + foes:
			check(b.hp >= 0 and b.hp <= b.max_hp and b.mp >= 0, "hp/mp in range")
	print("200 sim battles: %d wins, %d losses, %d recruits, longest %d turns" % [wins, losses, recruits, max_turns])
	check(wins + losses >= 190, "battles resolve")
	check(wins > losses, "Lv8 party beats Lv6 wilds most of the time")
	check(recruits > 0, "recruiting happens")
	# Running
	var rng2 = Rng.new(99)
	var eng2 = BattleEngine.new()
	eng2.setup(db, rng2, [Battler.from_species(db.species["blobbit"], 20, rng2)],
		[Battler.from_species(db.species["gustling"], 3, rng2, true)])
	eng2.start()
	eng2.try_run()
	check(eng2.result == "run", "auto-escape from weak foes")
