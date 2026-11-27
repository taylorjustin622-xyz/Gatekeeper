## Headless test runner:  godot --headless --path . -s tests/run_tests.gd
extends SceneTree

const Rng = preload("res://scripts/core/rng.gd")
const DB = preload("res://scripts/core/data_db.gd")
const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Breeding = preload("res://scripts/core/breeding.gd")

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
	test_effects(db)
	test_breeding(db)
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

## Builds a 1v1 (or small) battle with fixed monsters for effect tests.
func duel(db, seed_v: int, a_id: String = "bristlehog", b_id: String = "gustling", lv: int = 10):
	var rng = Rng.new(seed_v)
	var a = Battler.from_species(db.species[a_id], lv, rng)
	var b = Battler.from_species(db.species[b_id], lv, rng)
	var eng = BattleEngine.new()
	eng.setup(db, rng, [a], [b])
	return eng

func msgs(ev: Array) -> String:
	var out := []
	for e in ev:
		if e["t"] == "msg":
			out.append(e["text"])
	return "\n".join(out)

func test_effects(db) -> void:
	check(db.validate().is_empty(), "data validates clean: %s" % str(db.validate()))
	# Status landing and resistance
	var eng = duel(db, 1)
	var a = eng.party[0]
	var t = eng.enemies[0]
	t.resist["sleep"] = 0
	eng.events = []
	eng._apply_target_effect(a, t, {"id": "sleep", "chance": 100}, {})
	check(t.sleep_turns == 1, "sleep lands at 100% vs res 0")
	t.sleep_turns = 0
	t.resist["sleep"] = 3
	eng._apply_target_effect(a, t, {"id": "sleep", "chance": 100}, {})
	check(t.sleep_turns == 0, "res 3 blocks sleep")
	# Drain: LifeTap takes 10% current HP and heals the user
	eng = duel(db, 2)
	a = eng.party[0]
	t = eng.enemies[0]
	a.hp = 5
	var thp: int = t.hp
	eng.events = []
	eng.use_move(a, db.skills["life_tap"], [t])
	check(t.hp == thp - maxi(1, thp / 10), "life tap takes 10%")
	check(a.hp > 5, "life tap heals user")
	# Mirror: reflect physical back at the attacker
	eng = duel(db, 3)
	a = eng.party[0]
	t = eng.enemies[0]
	t.fx["reflect_phys"] = 3
	var ahp: int = a.hp
	eng.events = []
	eng._attack(a, t, 1, 1, {})
	check(msgs(eng.events).contains("mirror"), "mirror message")
	check(t.hp == t.max_hp, "reflected attack spares the target")
	# Gravity blocks wind spells
	eng = duel(db, 4, "gustling", "bristlehog")
	a = eng.party[0]
	eng.field["gravity"] = 3
	eng.events = []
	eng.use_move(a, db.skills["gale"], eng.living(1))
	check(msgs(eng.events).contains("Gravity pins"), "gravity blocks wind")
	# Second Wind passive
	eng = duel(db, 5, "burrowbug", "bristlehog")
	a = eng.party[0]
	check(a.fx.has("second_wind"), "passive picked up at battle start")
	a.hp = a.max_hp / 5
	eng._damage(a, a.hp - 1, null, "physical")
	check(a.alive() and a.hp > 1 and not a.fx.has("second_wind"), "second wind heals once")
	# Void clears buffs and field
	eng = duel(db, 6)
	a = eng.party[0]
	a.b_def = a.def * 2
	eng.field["gravity"] = 3
	eng.events = []
	eng.use_move(eng.enemies[0], db.skills["void_wave"], [eng.enemies[0]], true)
	check(eng.field.is_empty() and a.b_def == a.def, "void wave clears field and buffs")
	# Fog seals magic
	eng.field["fog"] = 2
	eng.events = []
	eng.use_move(a, db.skills["ember"], [eng.enemies[0]], true)
	check(msgs(eng.events).contains("sealed"), "fog seals magic")
	# CanOpener doubles vs buffed and strips
	eng = duel(db, 7)
	a = eng.party[0]
	t = eng.enemies[0]
	t.b_def = t.def * 2
	eng.events = []
	eng._attack(a, t, 1, 1, db.skills["can_opener"])
	check(t.b_def == t.def or msgs(eng.events).contains("dodged"), "can opener strips DEF buff: " + msgs(eng.events))
	# Echo makes a spell hit twice
	eng = duel(db, 8, "cinderling", "gustling")
	a = eng.party[0]
	a.fx["echo"] = 1
	eng.events = []
	eng.use_move(a, db.skills["ember"], [eng.enemies[0]], true)
	check(msgs(eng.events).contains("echoes"), "echo repeats a spell")
	# Sacrifice heal
	eng = duel(db, 9, "blobbit", "gustling")
	var rng9 = Rng.new(9)
	var mate = Battler.from_species(db.species["sproutkin"], 10, rng9)
	eng.party.append(mate)
	mate.side = 0
	mate.slot = 1
	mate.hp = 3
	eng.events = []
	eng.use_move(eng.party[0], db.skills["sacrifice_play"], [eng.party[0]], true)
	check(not eng.party[0].alive() and mate.hp == mate.max_hp, "sacrifice heals the party")
	# GraveyardCall revives a fallen ally
	eng.events = []
	eng.use_move(mate, db.skills["graveyard_call"], [mate], true)
	check(eng.party[0].alive(), "graveyard call revives")
	# Overworld-only moves do nothing in battle
	var ow := {"id": "x", "name": "Peek", "type": "field", "target": "none", "mp": 0, "effects": [{"id": "ow_show_map"}]}
	eng.events = []
	eng.use_move(mate, ow, [mate], true)
	check(msgs(eng.events).contains("does nothing"), "overworld move inert in battle")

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

func test_breeding(db) -> void:
	var rng = Rng.new(7)
	check(Breeding.validate(db).is_empty(), "breeding.json valid: %s" % [Breeding.validate(db)])
	# priority tiers
	check(Breeding.find_child(db, "blobbit", "sproutkin")["child"] == "burrowbug", "species+species recipe")
	check(Breeding.find_child(db, "sproutkin", "blobbit")["child"] == "burrowbug", "either order")
	check(Breeding.find_child(db, "bristlehog", "sproutkin")["rule"] == "mixed", "species+family recipe")
	check(Breeding.find_child(db, "cinderling", "blobbit")["child"] == "cinderling", "family+family recipe")
	check(Breeding.find_child(db, "blobbit", "cinderling")["rule"] != "family", "one-way recipe not reversed")
	check(Breeding.find_child(db, "blobbit", "bristlehog")["child"] == "bristlehog" and Breeding.find_child(db, "blobbit", "bristlehog")["rule"] == "table", "family table")
	check(Breeding.find_child(db, "gustling", "cinderling")["rule"] == "special", "special beats table")
	check(Breeding.find_child(db, "sproutkin", "gustling")["child"] == "sproutkin", "default = pedigree")
	# the pair rules
	var a = Battler.from_species(db.species["blobbit"], 12, rng)
	var b = Battler.from_species(db.species["sproutkin"], 12, rng)
	a.gender = "+"
	b.gender = "-"
	a.plus = 3
	check(Breeding.check_pair(db, a, b) == "", "valid pair")
	check(Breeding.check_pair(db, a, a) != "", "no self-breeding")
	b.gender = "+"
	check(Breeding.check_pair(db, a, b) != "", "same gender refused")
	b.gender = "-"
	var low = Battler.from_species(db.species["gustling"], 5, rng)
	low.gender = "-"
	check(Breeding.check_pair(db, a, low) != "", "level 10 rule")
	var egg = Breeding.breed(db, a, b, rng)
	check(egg.is_egg and egg.species_id == "burrowbug", "egg of the right species")
	check(egg.plus == 4, "plus = max + 1")
	var base: Dictionary = db.species["burrowbug"]["base"]
	check(egg.atk >= int(base["atk"]) + (a.atk + b.atk) / 4 - 1, "stat bonus = parents / 4")
	check(egg.skills.size() <= 8, "skills capped at 8")
	for s in db.species["burrowbug"]["skills"]:
		check(s in egg.skills, "keeps own move " + s)
	check(a.skills[0] in egg.skills, "inherits pedigree move")
	check(Breeding.check_pair(db, egg, b) != "", "eggs can't breed")
	Breeding.hatch(egg)
	check(not egg.is_egg, "hatched")
	check(Breeding.ways_to_make(db, "cinderling").size() >= 2, "ways_to_make finds recipe + table")
	var bad = DB.new()
	bad.species = db.species
	bad.breeding = {"recipes": [{"a": "blobit", "b": "jelly", "child": "nope"}], "family_table": {"jely": {}}}
	check(Breeding.validate(bad).size() == 3, "typo check: %s" % [Breeding.validate(bad)])
