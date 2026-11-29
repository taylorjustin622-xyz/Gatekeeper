## Headless test runner:  godot --headless --path . -s tests/run_tests.gd
extends SceneTree

const Rng = preload("res://scripts/core/rng.gd")
const Ind = preload("res://scripts/core/individual.gd")
const DB = preload("res://scripts/core/data_db.gd")
const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Breeding = preload("res://scripts/core/breeding.gd")
const Forge = preload("res://scripts/core/pixel_forge.gd")
const Tiles = preload("res://scripts/core/tiles.gd")
const Maps = preload("res://scripts/core/maps.gd")
const Gates = preload("res://scripts/core/gates.gd")
const SaveGame = preload("res://scripts/core/save_game.gd")
const E = preload("res://scripts/core/effects.gd")
const Field = preload("res://scripts/core/field.gd")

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
	test_traits(db)
	test_general_moves(db)
	test_support_moves(db)
	test_spell_moves(db)
	test_individual(db)
	test_breeding(db)
	test_forge(db)
	test_tiles(db)
	test_maps(db)
	test_gates(db)
	test_save(db)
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
	check(db.species.size() >= 72, "full roster loaded (%d)" % db.species.size())
	var per_fam := {}
	for sid in db.species:
		per_fam[db.species[sid]["family"]] = int(per_fam.get(db.species[sid]["family"], 0)) + 1
	check(db.species.values().all(func(sp): return sp.get("size", "") in ["small", "medium", "large"]), "every monster has a body size")
	check(db.species["grubling"]["size"] == "small" and db.species["gorehelm"]["size"] == "large" and db.species["grand_magus"]["size"] == "medium", "size by body, not power")
	var px_ok := true
	for sid in db.species:
		var img := Image.load_from_file(ProjectSettings.globalize_path(db.species[sid]["sprite"]))
		var want: int = Forge.sprite_px(db.species[sid])
		if img == null or img.get_width() != want or img.get_height() != want:
			px_ok = false
			print("  sprite size mismatch: ", sid)
	check(px_ok, "every sprite saved at its body size (48/64/96)")
	check(per_fam.size() == 20 and per_fam.values().all(func(n): return n >= 6), "6+ monsters in each of 20 families %s" % [per_fam])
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
	for x in [a, b]:
		x.build = 0      # keep size-based checks exact
		x.talent = ""
	var eng = BattleEngine.new()
	eng.setup(db, rng, [a], [b])
	return eng

func msgs(ev: Array) -> String:
	var out := []
	for e in ev:
		if e["t"] == "msg":
			out.append(e["text"])
	return "\n".join(out)

func test_traits(db) -> void:
	print("-- traits & signature moves")
	check(db.traits.size() >= 10 and db.family_traits.has("orc"), "traits loaded")
	var tl: Array = db.traits_for("warmonger")
	check(tl.size() == 2 and tl[0]["id"] == "bloodlust" and tl[1]["id"] == "warpath", "family trait first, then own")
	for id in db.species:
		var sp: Dictionary = db.species[id]
		for sid in sp.get("signature", []):
			check(String(db.skills[sid].get("signature", "")) == id, "%s signature %s is marked as its own" % [id, sid])
	# species trait lists: order kept, family trait can be dropped, limits checked
	check(E.family_name("orc") == "Horde" and E.family_name("troll") == "Giant" and E.family_name("void") == "Void", "family display names")
	var spx: Dictionary = db.species["warmonger"].duplicate(true)
	spx["traits"] = ["warpath"]
	check(db.trait_ids_for(spx) == ["warpath"], "a monster can drop its family's trait")
	spx.erase("traits")
	spx["trait"] = "warpath"
	check(db.trait_ids_for(spx) == ["bloodlust", "warpath"], "old saves without a list still get family + own")
	var dbx = db.clone_refs()
	var spy: Dictionary = db.species["grubling"].duplicate(true)
	spy["traits"] = ["scrappy", "bloodlust", "warpath", "thick_gut"]
	dbx.species = db.species.duplicate()
	dbx.species["grubling"] = spy
	check(dbx.validate().any(func(m): return "more than 3 traits" in m), "more than 3 traits is refused")
	spy["traits"] = ["no_such_trait"]
	check(dbx.validate().any(func(m): return "unknown trait" in m), "unknown trait in a list is refused")
	for id in db.species:
		check(db.species[id].has("traits") and not db.species[id].has("trait"), "%s uses a trait list" % id)
	# Bloodlust: +25% physical damage below half HP
	var eng = duel(db, 31, "warmonger", "pallgut")
	var a = eng.party[0]
	var t = eng.enemies[0]
	check(a.traits.size() == 2, "battler gets its traits in battle")
	a.hp = a.max_hp
	var full: int = eng._trait_out(a, t, "physical", 100)
	a.hp = a.max_hp / 4
	check(full == 100 and eng._trait_out(a, t, "physical", 100) == 125, "bloodlust only below half HP")
	check(eng._trait_out(a, t, "magic", 100) == 100, "bloodlust is physical only")
	# Junk Plating: 15% less physical
	eng = duel(db, 32, "scrapguard", "pallgut")
	check(eng._trait_in(eng.party[0], "physical", "none", 100) == 85, "hide trait cuts physical damage")
	check(eng._trait_in(eng.party[0], "magic", "fire", 100) == 100, "hide doesn't touch magic")
	# Thick Skull wards off stun
	eng = duel(db, 33, "bloodhorn", "pallgut")
	a = eng.party[0]
	eng._apply_target_effect(eng.enemies[0], a, {"id": "stun", "chance": 100}, {})
	check(not a.fx.has("stun") and msgs(eng.events).contains("Thick Skull"), "ward blocks stun")
	# Thick Gut regenerates
	eng = duel(db, 34, "pallgut", "grubling")
	a = eng.party[0]
	a.hp = a.max_hp / 2
	var before: int = a.hp
	eng._end_of_turn()
	check(a.hp > before, "regen heals at end of turn")
	# Devour Dream: double damage on a sleeping foe
	eng = duel(db, 61, "dreameater", "grubling")
	a = eng.party[0]
	t = eng.enemies[0]
	var dd: Dictionary = db.skills["devour_dream"]
	check(eng._apply_move_modifiers(a, t, dd, 100) == 100, "devour dream: normal damage on a waking foe")
	t.sleep_turns = 1
	check(eng._apply_move_modifiers(a, t, dd, 100) == 200, "devour dream: double damage on a sleeping foe")
	# Night Terror: sleeping foes lose HP each turn; waking ones don't
	t.hp = t.max_hp
	t.sleep_turns = 0
	eng._end_of_turn()
	check(t.hp == t.max_hp or t.poison > 0, "night terror ignores waking foes")
	t.hp = t.max_hp
	t.sleep_turns = 1
	eng._end_of_turn()
	check(t.hp < t.max_hp and msgs(eng.events).contains("nightmare"), "night terror hurts sleeping foes")
	# Fold: hit, then the user dodges
	eng = duel(db, 62, "riftstalker", "pallgut")
	a = eng.party[0]
	eng.use_move(a, db.skills["fold"], [eng.enemies[0]], true)
	check(a.fx.has("evasion") and int(a.fx["evasion"]) >= 2, "fold: user slips away")
	eng._end_of_turn()
	check(a.fx.has("evasion"), "fold: still slipping next turn")
	eng._end_of_turn()
	check(not a.fx.has("evasion"), "fold: wears off")
	# Ember Soul absorbs fire
	eng = duel(db, 35, "ashseer", "ashseer")
	a = eng.party[0]
	a.hp = a.max_hp / 2
	before = a.hp
	eng.use_move(eng.enemies[0], db.skills["ember"], [a], true)
	check(a.hp > before, "absorb heals from its element")
	# War Rhythm rallies the party at battle start
	eng = duel(db, 36, "wardrummer", "grubling")
	a = eng.party[0]
	eng.start()
	check(a.b_atk > a.atk, "rally trait buffs at battle start")
	# Warpath: kills raise ATK
	eng = duel(db, 37, "warmonger", "grubling")
	a = eng.party[0]
	t = eng.enemies[0]
	var atk0: int = a.b_atk
	eng._damage(t, t.hp + 10, a, "physical")
	check(not t.alive() and a.b_atk > atk0, "on_kill trait raises attack")
	# Pike Wall: counter stance strikes back
	eng = duel(db, 38, "pikegrunt", "bonegnasher")
	a = eng.party[0]
	eng.use_move(a, db.skills["pike_wall"], [a], true)
	check(a.fx.has("counter"), "pike wall sets a counter stance")
	eng.events = []
	a.max_hp = 999
	for i in 6:
		a.hp = a.max_hp
		eng._attack(eng.enemies[0], a, 1, 1, {})
	check(msgs(eng.events).contains("strikes back"), "counter stance strikes back")
	# Blood Rage costs HP but never kills
	eng = duel(db, 39, "bonegnasher", "grubling")
	a = eng.party[0]
	a.hp = 2
	eng.use_move(a, db.skills["blood_rage"], [a], true)
	check(a.alive() and a.charged and a.b_atk > a.atk, "hp_cost move never fatal; buffs apply")
	# Undying (made-up trait for the test)
	eng = duel(db, 40, "grubling", "grubling")
	a = eng.party[0]
	a.traits = [{"id": "x", "name": "Last Breath", "kind": "undying"}]
	a.hp = 10
	eng._damage(a, 500, null, "physical")
	check(a.alive() and a.hp == 1, "undying survives a fatal blow")
	eng._damage(a, 500, null, "physical")
	check(not a.alive(), "undying works once per battle")
	# Signature inheritance: own species always, other species only on the roll
	var own: Array = Breeding.inherit_skills(["tantrum"], ["warcry"], [], 8, db, Rng.new(1), 0, "grubling")
	check("tantrum" in own and not "warcry" in own, "other species' signature blocked at 0%")
	var all_in: Array = Breeding.inherit_skills(["tantrum"], ["warcry"], [], 8, db, Rng.new(1), 100, "grubling")
	check("warcry" in all_in, "signature passes at 100%")
	# Doom: falls when the count runs out; curable
	eng = duel(db, 41, "dreadmonarch", "pallgut")
	t = eng.enemies[0]
	t.traits = []
	eng._apply_target_effect(eng.party[0], t, {"id": "doom", "value": 2, "chance": 100}, {})
	check(t.fx.has("doom"), "doom sentence lands")
	eng._end_of_turn()
	check(t.alive(), "doom: still standing after one turn")
	eng._end_of_turn()
	check(not t.alive(), "doom: falls when the count runs out")
	eng = duel(db, 42, "dreadmonarch", "pallgut")
	t = eng.enemies[0]
	eng._apply_target_effect(eng.party[0], t, {"id": "doom", "value": 2, "chance": 100}, {})
	eng._apply_target_effect(t, t, {"id": "cure_all"}, {})
	check(not t.fx.has("doom"), "cure all lifts doom")
	# Dust Wings puts physical attackers to sleep
	eng = duel(db, 43, "mournmoth", "pallgut")
	a = eng.party[0]
	a.traits = [{"id": "x", "name": "Dust Wings", "kind": "venom_touch", "value": 100, "status": "sleep"}]
	var foe = eng.enemies[0]
	foe.traits = []
	for i in 4:
		a.hp = a.max_hp
		eng._attack(foe, a, 1, 1, {})
	check(foe.sleep_turns > 0, "touch trait inflicts its ailment")
	# Unliving: accursed can't be poisoned or killed outright
	eng = duel(db, 44, "cryptbreaker", "pallgut")
	a = eng.party[0]
	eng._apply_target_effect(eng.enemies[0], a, {"id": "poison", "chance": 100}, {})
	eng._apply_target_effect(eng.enemies[0], a, {"id": "instant_death", "chance": 100}, {})
	check(a.alive() and a.poison == 0, "unliving wards poison and instant death")
	# Leech trait (Grave Hunger, kept for a future monster)
	a.traits = [db.traits["grave_hunger"]]
	a.hp = a.max_hp / 2
	before = a.hp
	eng._after_physical(a, eng.enemies[0], 40)
	check(a.hp > before, "leech family trait heals the attacker")
	# Pack Hunt: +25% per gnoll ally; Feast Rite heals the party when a foe falls
	var r9 = Rng.new(45)
	var g1 = Battler.from_species(db.species["packstalker"], 10, r9)
	var g2 = Battler.from_species(db.species["bonecaller"], 10, r9)
	var foe2 = Battler.from_species(db.species["grubling"], 10, r9, true)
	eng = BattleEngine.new()
	eng.setup(db, r9, [g1, g2], [foe2])
	check(eng._apply_move_modifiers(g1, foe2, db.skills["pack_hunt"], 100) == 125, "pack hunt: +25% per gnoll ally")
	check(eng._trait_out(g1, foe2, "physical", 100) == 110, "pack hunters family trait: +10% per gnoll ally")
	g1.hp = g1.max_hp / 2
	var hp0: int = g1.hp
	eng._damage(foe2, foe2.hp + 5, g1, "physical")
	check(g1.hp > hp0, "feast rite heals the party when a foe falls")
	# Dragonblood: wyrm breath +20%, other attacks unchanged
	eng = duel(db, 46, "stormwyrm", "pallgut")
	check(eng._trait_out(eng.party[0], eng.enemies[0], "breath", 100) == 120 and eng._trait_out(eng.party[0], eng.enemies[0], "physical", 100) == 100, "empower boosts only its type")
	# Wild Hunt (support with buffs + field synergy) works
	eng = duel(db, 47, "fae_queen", "pallgut")
	a = eng.party[0]
	eng.use_move(a, db.skills["wild_hunt"], [a], true)
	check(a.b_agl > a.agl and eng.synergy[0], "wild hunt buffs agility and sets synergy")
	# Copy Resists only lasts for the battle
	eng = duel(db, 48, "mimic_ooze", "pallgut")
	a = eng.party[0]
	var res0: Dictionary = a.resist.duplicate()
	eng._apply_target_effect(a, eng.enemies[0], {"id": "copy_resists"}, {})
	eng._finish("win")
	check(a.resist == res0 and a.family == "ooze", "copied resistances are restored after battle")
	# Doom and instant death bypass survive-a-fatal-blow traits
	eng = duel(db, 49, "dreadmonarch", "cryptbreaker")
	t = eng.enemies[0]
	t.hp = t.max_hp
	t.resist["death"] = 0
	eng._apply_target_effect(eng.party[0], t, {"id": "doom", "value": 1, "chance": 100}, {})
	eng._end_of_turn()
	check(not t.alive(), "doom ignores undying")
	# AI: no party buff when everyone is buffed; self-heal only when the user is hurt
	var AIs = preload("res://scripts/core/ai.gd")
	eng = duel(db, 50, "wardrummer", "pallgut")
	a = eng.party[0]
	a.b_atk = a.atk * 2
	check(AIs.skill_score(a, db.skills["war_beat"], "mixed", eng.enemies, [a], eng) < 0, "AI skips a party buff everyone already has")
	eng = duel(db, 51, "clayman", "pallgut")
	a = eng.party[0]
	check(AIs.skill_score(a, db.skills["reshape"], "mixed", eng.enemies, [a], eng) < 0, "AI doesn't self-heal at full HP")
	a.hp = a.max_hp / 4
	check(AIs.skill_score(a, db.skills["reshape"], "mixed", eng.enemies, [a], eng) > 0, "AI self-heals when hurt")
	eng = duel(db, 52, "bonegnasher", "pallgut")
	a = eng.party[0]
	a.hp = a.max_hp / 5
	check(AIs.skill_score(a, db.skills["blood_rage"], "charge", eng.enemies, [a], eng) < 0, "AI won't pay HP when low")
	var plain: Array = Breeding.inherit_skills([], ["twin_jab"], [], 8, db, Rng.new(1), 0, "grubling")
	check("twin_jab" in plain, "normal moves still inherit")

func test_general_moves(db) -> void:
	# Weight: a large body hits a small one harder, and the reverse
	var eng = duel(db, 71, "maze_king", "grubling")
	var big = eng.party[0]
	var small = eng.enemies[0]
	var bs: Dictionary = db.skills["body_slam"]
	check(eng.body_size(big) == 2 and eng.body_size(small) == 0, "body sizes read from species")
	check(eng._apply_move_modifiers(big, small, bs, 100) == 170, "body slam: +35% per size step bigger")
	check(eng._apply_move_modifiers(small, big, bs, 100) == 30, "body slam: -35% per size step smaller")
	# Execute / desperation scale with missing HP
	var fin: Dictionary = db.skills["finisher"]
	small.hp = small.max_hp
	check(eng._apply_move_modifiers(big, small, fin, 100) == 100, "finisher: no bonus on a healthy foe")
	small.hp = 0 + small.max_hp / 2
	var half: int = eng._apply_move_modifiers(big, small, fin, 100)
	check(half > 160 and half < 190, "finisher: about +75 percent at half HP (%d)" % half)
	small.hp = small.max_hp
	var ls: Dictionary = db.skills["last_stand"]
	big.hp = big.max_hp
	check(eng._apply_move_modifiers(big, small, ls, 100) == 100, "last stand: no bonus at full HP")
	big.hp = 1
	check(eng._apply_move_modifiers(big, small, ls, 100) >= 240, "last stand: near x2.5 when nearly down")
	big.hp = big.max_hp
	# Cheap Shot needs an ailment
	var cs: Dictionary = db.skills["cheap_shot"]
	check(eng._apply_move_modifiers(big, small, cs, 100) == 100, "cheap shot: no bonus on a healthy foe")
	small.poison = 1
	check(eng._apply_move_modifiers(big, small, cs, 100) == 180, "cheap shot: +80% on a poisoned foe")
	small.poison = 0
	# Payback needs the user to have been hurt this turn
	var pb: Dictionary = db.skills["payback"]
	eng.turn = 3
	check(eng._apply_move_modifiers(big, small, pb, 100) == 100, "payback: no bonus unhurt")
	eng._damage(big, 1, small, "physical")
	check(eng._apply_move_modifiers(big, small, pb, 100) == 200, "payback: double after being hit")
	eng.turn = 4
	check(eng._apply_move_modifiers(big, small, pb, 100) == 100, "payback: only counts this turn")
	# Accuracy: Wild Swing misses often but not always; Feint never misses through blind
	var hit := 0
	for i in 200:
		eng = duel(db, 1000 + i, "maze_king", "grubling")
		if eng._attack(eng.party[0], eng.enemies[0], 5, 2, db.skills["wild_swing"]) > 0:
			hit += 1
	check(hit > 50 and hit < 110, "wild swing lands about 40 percent of the time (%d/200)" % hit)
	hit = 0
	for i in 100:
		eng = duel(db, 2000 + i, "maze_king", "grubling")
		eng.party[0].fx["blind"] = 4
		eng.enemies[0].fx["evasion"] = 2
		if eng._attack(eng.party[0], eng.enemies[0], 3, 4, db.skills["feint"]) > 0:
			hit += 1
	check(hit == 100, "feint never misses, even blind against evasion (%d/100)" % hit)
	# Stat swaps: Shield Bash uses DEF, Blitz uses AGL
	eng = duel(db, 72, "maze_king", "maze_king")
	var u = eng.party[0]
	var tt = eng.enemies[0]
	u.b_atk = 1
	u.b_def = 200
	var d1 := 0
	for i in 5:
		tt.hp = tt.max_hp
		d1 = maxi(d1, eng._attack(u, tt, 1, 1, db.skills["shield_bash"]))
	check(d1 > 20, "shield bash hits with DEF (%d)" % d1)
	# Priorities: Rush goes first, Haymaker last
	check(int(db.skills["rush"]["priority"]) > 0 and int(db.skills["haymaker"]["priority"]) < 0, "rush first, haymaker last")
	# Moves grow into stronger versions with level
	var rng2 = Rng.new(5)
	var g = Battler.from_species(db.species["bristlehog"], 10, rng2)
	g.skills = ["ember", "haymaker", "firebolt"]
	check(g.upgrade_moves(db.skills).is_empty(), "no upgrades below the level")
	g.level = 24
	var ch: Array = g.upgrade_moves(db.skills)
	check(ch.size() == 1 and g.skills == ["firebolt", "haymaker"], "ember grows into firebolt; duplicate dropped (%s)" % str(g.skills))
	g.level = 30
	g.upgrade_moves(db.skills)
	check(g.skills == ["firebolt", "titan_fist"], "haymaker grows into titan fist at 26")
	eng = duel(db, 73, "bristlehog", "grubling", 40)
	eng.party[0].skills = ["body_slam"]
	eng.setup(db, eng.rng, eng.party, eng.enemies)
	check(eng.party[0].skills == ["landslide"], "battle setup grows moves for high-level monsters")
	# Learnsets: wild monsters arrive knowing what they'd have learned; level-ups teach the rest
	var lsp: Dictionary = db.species["snarlpup"]
	check(not lsp.get("learns", []).is_empty(), "snarlpup has a learnset")
	var first: Array = lsp["learns"][0]
	var young = Battler.from_species(lsp, maxi(1, int(first[0]) - 1), Rng.new(3))
	check(not String(first[1]) in young.skills, "not learned before its level")
	var grown = Battler.from_species(lsp, int(first[0]), Rng.new(3))
	check(String(first[1]) in grown.skills, "learned at its level")
	check(young.learn_moves(lsp, young.level, int(first[0])) == [String(first[1])], "level-up teaches the move")
	var full = Battler.from_species(lsp, 1, Rng.new(4))
	full.skills = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"]
	check(full.learn_moves(lsp, 0, 99).is_empty(), "a full move list learns nothing")
	var every := true
	var sig_up := 0
	for sid in db.species:
		var spx: Dictionary = db.species[sid]
		if spx.get("learns", []).is_empty():
			every = false
		var all_moves: Array = spx.get("skills", []).duplicate()
		for pr in spx.get("learns", []):
			all_moves.append(String(pr[1]))
		check(not spx.get("signature", []).any(func(x): return x in spx.get("skills", [])), "%s isn't born knowing its signature" % sid)
		check(all_moves.size() - spx.get("skills", []).size() >= 6 and all_moves.size() <= 12, "%s learns 6+ moves and stays within 12" % sid)
		for m in all_moves:
			if db.skills[m].get("signature", "") == sid and db.skills[m].has("upgrade"):
				sig_up += 1
				var to: String = db.skills[m]["upgrade"]["to"]
				check(db.skills[to].get("signature", "") == sid and int(db.skills[m]["upgrade"]["level"]) <= int(spx["max_level"]),
					"%s's %s grows into its own signature move in reach" % [sid, m])
	check(every, "every monster has a learnset")
	check(sig_up >= db.species.size(), "every monster has a growing signature move (%d)" % sig_up)
	# Every new general move is valid and not tied to a monster
	for id in ["firebolt", "blizzard", "quake", "cataclysm", "storm_breath", "skewer", "flurry", "revive", "hex", "terror"]:
		check(db.skills.has(id) and not db.skills[id].has("signature"), "general move %s exists" % id)

func test_support_moves(db) -> void:
	var eng = duel(db, 81, "maze_king", "grubling", 30)
	var a = eng.party[0]
	var f = eng.enemies[0]
	eng.turn = 1
	# Soothe heals a share of max HP
	a.hp = 1
	eng.use_move(a, db.skills["soothe"], [a], true)
	check(a.hp == 1 + a.max_hp * 25 / 100, "soothe heals 25 percent of max HP")
	# Regen ticks at end of turn and wears off
	a.hp = 1
	eng.use_move(a, db.skills["renew"], [a], true)
	eng._end_of_turn()
	check(a.hp > 1, "renew regenerates at end of turn")
	for i in 6:
		eng._end_of_turn()
	check(not a.fx.has("regen"), "regen wears off")
	# Barrier soaks damage, then breaks
	a.hp = a.max_hp
	eng.use_move(a, db.skills["ward"], [a], true)
	var cap: int = a.fx.get("barrier_hp", 0)
	check(cap == a.max_hp * 20 / 100, "ward sets a barrier of 20 percent max HP")
	eng._damage(a, cap - 1, f, "physical")
	check(a.hp == a.max_hp and a.fx.has("barrier_hp"), "barrier absorbs the hit")
	eng._damage(a, 10, f, "physical")
	check(a.hp == a.max_hp - 9 and not a.fx.has("barrier_hp"), "barrier breaks and the rest goes through")
	# Life Spark: gets back up once
	eng.use_move(a, db.skills["life_spark"], [a], true)
	eng._damage(a, a.hp, f, "physical")
	check(a.alive() and a.hp == maxi(1, a.max_hp * 25 / 100), "life spark revives at 25 percent")
	eng._damage(a, a.hp, f, "physical")
	check(not a.alive(), "life spark works only once")
	# Haste / slow change the turn order priority
	eng = duel(db, 82, "maze_king", "grubling", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	var p0: int = eng._priority(a, {"kind": "attack"})
	a.fx["haste"] = 3
	check(eng._priority(a, {"kind": "attack"}) == p0 + 1024, "haste adds priority")
	a.fx.erase("haste")
	a.fx["slow"] = 3
	check(eng._priority(a, {"kind": "attack"}) == p0 - 1024, "slow lowers priority")
	a.fx.erase("slow")
	# Expose raises damage taken
	f.hp = f.max_hp
	eng._apply_target_effect(a, f, {"id": "expose", "chance": 100, "value": 50}, {})
	var before: int = f.hp
	eng._damage(f, 10, a, "physical")
	check(before - f.hp == 15, "exposed foe takes +50 percent")
	# Heal block
	f.hp = 5
	f.resist["curse"] = 0
	f.traits = []
	eng._apply_target_effect(a, f, {"id": "heal_block", "chance": 100, "value": 3}, {})
	check(f.heal(50) == 0 and f.hp == 5, "heal block stops healing")
	# Burn and seed tick; seed heals the user
	eng = duel(db, 83, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.resist["fire"] = 0
	f.resist["poison"] = 0
	eng._apply_target_effect(a, f, {"id": "burn", "chance": 100, "value": 10}, {})
	before = f.hp
	eng._end_of_turn()
	check(before - f.hp == f.max_hp * 10 / 100, "burn takes 10 percent max HP")
	f.fx.erase("burn")
	a.hp = a.max_hp / 2
	var ahp: int = a.hp
	eng._apply_target_effect(a, f, {"id": "seed", "chance": 100, "value": 10}, {})
	before = f.hp
	eng._end_of_turn()
	check(f.hp < before and a.hp > ahp, "seed drains the foe and heals the user")
	# Drowsy: asleep after the next turn ends
	f.fx.erase("seed")
	f.resist["sleep"] = 0
	eng._apply_target_effect(a, f, {"id": "drowsy", "chance": 100}, {})
	check(f.sleep_turns == 0, "drowsy: still awake right away")
	eng._end_of_turn()
	check(f.sleep_turns > 0, "drowsy: asleep after the turn")
	# Provoke: a foe's move becomes an attack on the user
	eng = duel(db, 84, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.resist["confuse"] = 0
	eng._apply_target_effect(a, f, {"id": "provoke", "chance": 100, "value": 2}, {})
	eng.events = []
	eng._act(f, {"kind": "skill", "skill": "ward", "targets": [f]})
	check(msgs(eng.events).contains("provoked and lashes out") and not f.fx.has("barrier_hp"), "provoke forces an attack")
	# Filch steals raised stats
	f.b_atk = f.atk * 3 / 2
	var my: int = a.b_atk
	eng._apply_target_effect(a, f, {"id": "pilfer"}, {})
	check(f.b_atk == f.atk and a.b_atk > my, "filch steals raised ATK")
	# Transfuse gives HP
	eng = duel(db, 85, "maze_king", "maze_king", 30)
	a = eng.party[0]
	var mate = eng.enemies[0]
	mate.hp = 1
	a.hp = a.max_hp
	eng._apply_target_effect(a, mate, {"id": "transfuse", "value": 40}, {})
	check(a.hp < a.max_hp and mate.hp > 1, "transfuse moves HP")
	# Focus boosts the next spell only
	eng = duel(db, 86, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	a.fx["focus"] = 1
	eng.use_move(a, db.skills["firebolt"], [f], true)
	check(not a.fx.has("focus") and msgs(eng.events).contains("focus sharpens"), "focus is spent on the next spell")
	# Lines grow
	check(db.skills["soothe"]["upgrade"]["to"] == "restore" and db.skills["restore"]["upgrade"]["to"] == "miracle", "soothe -> restore -> miracle")

func _avg_spell(db, sid: String, prep: Callable, n: int = 40) -> float:
	var tot := 0
	for i in n:
		var eng = duel(db, 500 + i, "maze_king", "maze_king", 30)
		var a = eng.party[0]
		var f = eng.enemies[0]
		f.max_hp = 99999
		f.hp = 99999
		for k in f.resist:
			f.resist[k] = 0
		prep.call(eng, a, f)
		var before: int = f.hp
		eng.use_move(a, db.skills[sid], [f], true)
		tot += before - f.hp
	return float(tot) / n

func test_spell_moves(db) -> void:
	var none := func(_e, _a, _f): pass
	# Reactions: fire on a frosted foe melts for double
	var plain := _avg_spell(db, "cinder_mark", none)
	var melt := _avg_spell(db, "cinder_mark", func(_e, _a, f): f.fx["imbue"] = 3; f.fx["imbue_el"] = "ice")
	check(melt > plain * 1.8, "melt doubles fire on a frosted foe (%.1f vs %.1f)" % [melt, plain])
	var eng = duel(db, 91, "maze_king", "maze_king", 30)
	var a = eng.party[0]
	var f = eng.enemies[0]
	f.resist["ice"] = 0
	eng.use_move(a, db.skills["frost_mark"], [f], true)
	check(f.fx.get("imbue_el", "") == "ice", "frost mark leaves ice on the foe")
	eng.use_move(a, db.skills["static_mark"], [f], true)
	check(msgs(eng.events).contains("Shatter") and f.fx.get("imbue_el", "") == "bolt", "bolt shatters the frost and leaves its own charge")
	check(E.reaction_name("fire", "wind") == "Firestorm" and E.reaction_name("wind", "fire") == "Firestorm", "reaction names are unordered")
	# Weather
	var sun := _avg_spell(db, "ember", func(e, _a, _f): e.field["weather"] = 3; e.weather_el = "fire")
	var ember := _avg_spell(db, "ember", none)
	check(sun > ember * 1.35, "sun boosts fire (%.1f vs %.1f)" % [sun, ember])
	var cold := _avg_spell(db, "chill", func(e, _a, _f): e.field["weather"] = 3; e.weather_el = "fire")
	var chill := _avg_spell(db, "chill", none)
	check(cold < chill * 0.8, "sun weakens ice (%.1f vs %.1f)" % [cold, chill])
	eng = duel(db, 92, "maze_king", "maze_king", 30)
	eng.use_move(eng.party[0], db.skills["heat_wave"], eng.living(1), true)
	check(eng.weather_el == "fire" and eng.field.has("weather"), "heat wave sets the sun")
	for i in 6:
		eng._end_of_turn()
	check(eng.weather_el == "" and not eng.field.has("weather"), "weather clears")
	# Escalate
	eng = duel(db, 93, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.max_hp = 99999
	f.hp = 99999
	var sk: Dictionary = db.skills["flame_lash"]
	check(eng._apply_move_modifiers(a, f, sk, 100) == 100, "escalate: first cast normal")
	eng.use_move(a, sk, [f], true)
	eng.use_move(a, sk, [f], true)
	check(int(a.tflags["streak"]) == 1 and eng._apply_move_modifiers(a, f, sk, 100) == 135, "escalate: second cast +35")
	eng.use_move(a, db.skills["ember"], [f], true)
	check(int(a.tflags["streak"]) == 0, "escalate resets on a different move")
	# Channel: first use charges for free, second fires big
	eng = duel(db, 94, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.max_hp = 99999
	f.hp = 99999
	var mp0: int = a.mp
	eng.use_move(a, db.skills["volatile_charge"], [f])
	check(f.hp == 99999 and a.mp == mp0 and a.fx.get("channel", "") == "volatile_charge", "channel: gathers power, no cost")
	eng.use_move(a, db.skills["volatile_charge"], [f])
	check(f.hp < 99999 and not a.fx.has("channel"), "channel: fires on the second use")
	# Delayed
	eng = duel(db, 95, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.max_hp = 99999
	f.hp = 99999
	eng.use_move(a, db.skills["falling_star"], [f], true)
	check(f.hp == 99999 and eng.pending.size() == 1, "falling star doesn't hit at once")
	eng._end_of_turn()
	check(f.hp == 99999, "falling star: not yet after 1 turn")
	eng._end_of_turn()
	check(f.hp < 99999 and eng.pending.is_empty(), "falling star lands after 2 turns")
	# Overload spends all MP and scales
	eng = duel(db, 96, "maze_king", "maze_king", 30)
	a = eng.party[0]
	a.mp = 54
	eng.use_move(a, db.skills["mana_burst"], [eng.enemies[0]])
	check(a.mp == 0 and msgs(eng.events).contains("every drop"), "overload empties MP")
	var lo := _avg_spell(db, "mana_burst", func(_e, a2, _f): a2.mp = 4)
	var hi := _avg_spell(db, "mana_burst", func(_e, a2, _f): a2.mp = 54)
	check(hi > lo * 1.8, "overload: 50 extra MP = x2 (%.1f vs %.1f)" % [hi, lo])
	# Psychic: INT vs INT
	var smart := _avg_spell(db, "mind_spike", func(_e, a2, f2): a2.intel = 200; f2.intel = 50)
	var dull := _avg_spell(db, "mind_spike", func(_e, a2, f2): a2.intel = 200; f2.intel = 400)
	check(smart > dull * 3, "psychic: x2 vs a dull foe, x0.5 vs a smarter one")
	# Vitality
	var healthy := _avg_spell(db, "wyrmfire", none)
	var hurt := _avg_spell(db, "wyrmfire", func(_e, a2, _f): a2.hp = 1)
	check(hurt < healthy * 0.5, "vitality: weak when hurt (%.1f vs %.1f)" % [hurt, healthy])
	# Unblockable ignores barriers and reflects
	eng = duel(db, 97, "maze_king", "maze_king", 30)
	a = eng.party[0]
	f = eng.enemies[0]
	f.fx["reflect_magic"] = 3
	f.fx["barrier_hp"] = 9999
	var fh: int = f.hp
	eng.use_move(a, db.skills["arcane_bolt"], [f], true)
	check(f.hp < fh and int(f.fx.get("barrier_hp", 0)) == 9999, "arcane bolt goes through reflect and barrier")
	# Overflow spills onto another foe
	var rng = Rng.new(98)
	var p1 = Battler.from_species(db.species["maze_king"], 40, rng)
	var e1 = Battler.from_species(db.species["grubling"], 3, rng)
	var e2 = Battler.from_species(db.species["grubling"], 3, rng)
	eng = BattleEngine.new()
	eng.setup(db, rng, [p1], [e1, e2])
	e1.hp = 1
	var e2hp: int = e2.hp
	eng.use_move(p1, db.skills["shrapnel"], [e1], true)
	check(not e1.alive() and e2.hp < e2hp, "shrapnel spills onto the next foe")

func test_individual(db) -> void:
	# Two of the same kind at the same level aren't identical
	var sp: Dictionary = db.species["grubling"]
	var differ := 0
	var talents := 0
	var builds := {-1: 0, 0: 0, 1: 0}
	for i in 200:
		var x = Battler.from_species(sp, 9, Rng.new(1000 + i))
		var y = Battler.from_species(sp, 9, Rng.new(5000 + i))
		if [x.max_hp, x.atk, x.def, x.agl, x.intel] != [y.max_hp, y.atk, y.def, y.agl, y.intel]:
			differ += 1
		if x.talent != "":
			talents += 1
		builds[x.build] += 1
		for k in x.potential:
			check(int(x.potential[k]) >= 0 and int(x.potential[k]) <= 15, "potential in 0-15")
	check(differ >= 195, "same-level grublings differ (%d/200)" % differ)
	check(talents > 8 and talents < 40, "about 10 percent have a talent (%d/200)" % talents)
	check(builds[-1] > 20 and builds[1] > 20 and builds[0] > 80, "builds spread 20/60/20 (%s)" % str(builds))
	# High potential grows more than low potential
	var hi_sum := 0
	var lo_sum := 0
	for i in 60:
		var h = Battler.from_species(sp, 1, Rng.new(i))
		var l = Battler.from_species(sp, 1, Rng.new(i))
		for b in [h, l]:
			b.quirk = "balanced"
			b.build = 0
		h.potential["atk"] = 15
		l.potential["atk"] = 0
		var r1 = Rng.new(77 + i)
		var r2 = Rng.new(77 + i)
		for lv in range(2, 31):
			h._grow(r1, lv)
			l._grow(r2, lv)
		hi_sum += h.atk
		lo_sum += l.atk
	check(hi_sum > lo_sum + 60 * 8, "potential 15 out-grows 0 by ~13 ATK over 29 levels (%d vs %d)" % [hi_sum / 60, lo_sum / 60])
	# Quirks push their stats
	var q = Battler.new()
	q.quirk = "brawny"
	check(Ind.push(q, "atk") == 5 and Ind.push(q, "int") == -5, "brawny: +ATK -INT")
	# Talent shows up as a battle trait
	var eng = duel(db, 140, "grubling", "grubling")
	eng.party[0].talent = "lucky"
	eng.setup(db, eng.rng, eng.party, eng.enemies)
	check(eng.party[0].traits.any(func(t): return t.get("id", "") == "talent_lucky"), "talent becomes a trait in battle")
	# Build changes weight moves by half a size step
	eng = duel(db, 141, "maze_king", "maze_king")
	var big = eng.party[0]
	var foe = eng.enemies[0]
	big.build = 1
	check(eng._apply_move_modifiers(big, foe, db.skills["body_slam"], 100) == 117, "large-for-its-kind: +half a step")
	# Save keeps it all
	var x = Battler.from_species(sp, 12, Rng.new(9))
	x.talent = "hardy"
	x.quirk = "nimble"
	x.build = -1
	var back = SaveGame.battler_from_dict(SaveGame.battler_to_dict(x), db)
	check(back.potential == x.potential and back.quirk == "nimble" and back.build == -1 and back.talent == "hardy", "individuality saves")
	var old = SaveGame.battler_from_dict({"species": "grubling", "level": 5}, db)
	check(old.quirk == "balanced" and old.build == 0 and int(old.potential["atk"]) == 7, "old saves load as average")
	# Breeding passes potential down
	var p1 = Battler.from_species(sp, 12, Rng.new(1))
	var p2 = Battler.from_species(sp, 12, Rng.new(2))
	p1.gender = "+"
	p2.gender = "-"
	for k in p1.potential:
		p1.potential[k] = 15
		p2.potential[k] = 15
	var kid = Breeding.breed(db, p1, p2, Rng.new(3))
	check(kid.potential.values().all(func(v): return int(v) >= 13), "two superb parents breed a superb child")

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
	check(t.b_def == t.def or msgs(eng.events).contains("dodged") or msgs(eng.events).contains("slips aside"), "can opener strips DEF buff: " + msgs(eng.events))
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
	var ft_child: String = db.breeding["family_table"]["ooze"]["wyld"]
	check(Breeding.find_child(db, "blobbit", "bristlehog")["child"] == ft_child and Breeding.find_child(db, "blobbit", "bristlehog")["rule"] == "table", "family table")
	check(Breeding.find_child(db, "gustling", "cinderling")["rule"] == "special", "special beats table")
	check(Breeding.find_child(db, "cinderling", "frostwhelp")["child"] == "cinderling", "same family, no recipe: pedigree")
	check(Breeding.find_child(db, "ironscale", "barbwing")["child"] == "stormwyrm", "tier 4 + tier 3 -> tier 5")
	check(Breeding.find_child(db, "stormwyrm", "emberwing")["child"] == "aurumdrake", "boss recipe with partner family")
	check(Breeding.find_child(db, "scrapguard", "yipling")["rule"] == "table", "cross-family table filled")
	check(Breeding.find_child(db, "grubling", "yipling")["child"] == "slingrunt", "orc runt + gnoll makes a Slingrunt")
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
	var plain_moves: Array = a.skills.filter(func(s): return String(db.skills[s].get("signature", "")) == "")
	check(plain_moves.is_empty() or plain_moves[0] in egg.skills, "inherits pedigree move")
	check(Breeding.check_pair(db, egg, b) != "", "eggs can't breed")
	Breeding.hatch(egg)
	check(not egg.is_egg, "hatched")
	check(Breeding.ways_to_make(db, "bristlehog").size() >= 2, "ways_to_make finds recipe + table")
	var bad = DB.new()
	bad.species = db.species
	bad.breeding = {"recipes": [{"a": "blobit", "b": "arcane", "child": "nope"}], "family_table": {"arcan": {}}}
	check(Breeding.validate(bad).size() == 3, "typo check: %s" % [Breeding.validate(bad)])

## A fake "photo": noisy off-white background, a green blob monster with a white belly
## (same colour as the background, inside the body) and dark eyes.
func _fake_photo(w: int, h: int, cx: int, cy: int, r: int, img: Image = null) -> Image:
	if img == null:
		img = Image.create(w, h, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		for y in h:
			for x in w:
				var n := rng.randf_range(-0.03, 0.03)
				img.set_pixel(x, y, Color(0.95 + n, 0.95 + n, 0.93 + n))
	for y in range(cy - r, cy + r):
		for x in range(cx - r, cx + r):
			var d := Vector2(x - cx, y - cy).length()
			if d < r:
				var c := Color(0.2, 0.6, 0.25) if d > r * 0.45 else Color(0.95, 0.95, 0.93)
				if y > cy:
					c = c.darkened(0.25)
				img.set_pixel(x, y, c)
	for e in [-1, 1]:
		img.fill_rect(Rect2i(cx + e * r / 3 - 3, cy - r / 2 - 3, 6, 6), Color(0.1, 0.05, 0.1))
	return img

func test_forge(_db) -> void:
	var photo := _fake_photo(400, 300, 200, 160, 110)
	check(not Forge.has_transparent_border(photo), "photo has a solid background")
	var tol := Forge.auto_tolerance(photo)
	check(tol >= 8 and tol <= 60, "auto tolerance in range: %d" % tol)
	var res := Forge.forge(photo, {"size": 32, "colors": 4, "bg_tol": tol, "outline": true, "cleanup": 1, "source": "paint"})
	check(res["error"] == "", "forge ok: " + str(res.get("error", "")))
	var px: String = res["px"]
	check(px.length() == 32 * 32, "32x32 pixels")
	check(res["palette"].size() <= 4, "at most 4 colours")
	var used := {}
	for ch in px:
		used[ch] = true
	check(used.has("0") and used.has("1"), "has transparency and outline")
	var edge_ok := true
	for i in 32:
		for p in [i, 31 * 32 + i, i * 32, i * 32 + 31]:
			if px.unicode_at(p) - 48 > 1:
				edge_ok = false
	check(edge_ok, "body never touches the edge (outline fits)")
	check(px.substr(31 * 32, 32).contains("1"), "bottom aligned: outline on the last row")
	# belly is background-coloured but enclosed: must survive the flood fill
	var centre: int = px.unicode_at(19 * 32 + 16) - 48
	check(centre > 1, "enclosed belly kept (got %d)" % centre)
	var pal: Array = res["palette"]
	for i in range(1, pal.size()):
		check(pal[i - 1].get_luminance() <= pal[i].get_luminance() + 0.001, "palette dark->light")
	# outline touches every edge of the monster
	var img: Image = res["image"]
	check(img.get_width() == 32 and img.get_pixel(0, 0).a == 0.0, "image transparent corner")
	# defaults: 96px, up to 8 colours
	var r96 := Forge.forge(photo, {"bg_tol": tol})
	check(r96["px"].length() == 96 * 96 and r96["palette"].size() <= 8 and r96["palette"].size() >= 4, "default 96px / 8 colours (%d)" % r96["palette"].size())
	# size by tier: a 55% monster is smaller than a 100% one, and both stand on the bottom
	var small := Forge.forge(photo, {"bg_tol": tol, "fill": 55})
	var big_h := 0
	var small_h := 0
	for y in 96:
		if r96["px"].substr(y * 96, 96).replace("0", "") != "":
			big_h += 1
		if small["px"].substr(y * 96, 96).replace("0", "") != "":
			small_h += 1
	check(small_h < big_h * 0.65 and small_h > big_h * 0.45, "fill 55%% -> about half as tall (%d vs %d)" % [small_h, big_h])
	check(small["px"].substr(95 * 96, 96).replace("0", "") != "", "small monster still stands on the bottom")
	# 48 px and no outline
	var r48 := Forge.forge(photo, {"size": 48, "colors": 3, "bg_tol": tol, "outline": false, "cleanup": 2})
	check(r48["px"].length() == 48 * 48 and r48["palette"].size() <= 3, "48px, 3 colours")
	check(not r48["px"].contains("4"), "no slot above colour count")
	# transparent PNG input uses alpha
	var clear := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	clear.fill(Color(0, 0, 0, 0))
	clear.fill_rect(Rect2i(20, 10, 20, 40), Color(0.8, 0.3, 0.3))
	check(Forge.has_transparent_border(clear), "alpha source detected")
	var rc := Forge.forge(clear, {"size": 32, "outline": true})
	check(rc["error"] == "" and rc["px"].count("0") < 32 * 32, "alpha forge ok")
	# empty picture -> friendly error
	var blank := Image.create(50, 50, false, Image.FORMAT_RGBA8)
	blank.fill(Color.WHITE)
	check(Forge.forge(blank, {})["error"] != "", "blank picture gives an error")
	# sheet slicing: three monsters in reading order
	var sheet := _fake_photo(600, 400, 100, 100, 60)
	sheet = _fake_photo(0, 0, 300, 100, 60, sheet)
	sheet = _fake_photo(0, 0, 200, 300, 60, sheet)
	var boxes := Forge.find_sprites(sheet)
	check(boxes.size() == 3, "found 3 sprites on the sheet (%d)" % boxes.size())
	if boxes.size() == 3:
		check(boxes[0].position.x < boxes[1].position.x and boxes[2].position.y > boxes[0].position.y, "reading order")
		var one := Forge.forge(sheet, {"crop": boxes[2]})
		check(one["error"] == "", "forge from a sheet crop")
	# round trip an existing sprite
	var spr := Image.load_from_file(ProjectSettings.globalize_path("res://assets/art/monsters/blobbit.png"))
	var back := Forge.from_image(spr)
	var again := Forge.to_image(back["px"], back["size"], back["palette"])
	var same := true
	for y in spr.get_height():
		for x in spr.get_width():
			var a := spr.get_pixel(x, y)
			var b := again.get_pixel(x, y)
			if (a.a >= 0.5) != (b.a >= 0.5) or (a.a >= 0.5 and not a.is_equal_approx(Color(b.r, b.g, b.b, a.a))):
				same = false
	check(same, "existing sprite round-trips exactly")
	# palette keeps a minority hue (green skin next to a big brown shield)
	var mix := []
	for i in 300:
		mix.append(Color8(150, 90, 40) if i % 3 else Color8(140, 70, 30))
	for i in 40:
		mix.append(Color8(90, 150, 60))
	for i in 60:
		mix.append(Color8(20, 20, 25))
	var pal3 := Forge.palette(mix, 3)
	check(pal3.any(func(c): return c.g > c.r + 0.1), "distinct green gets its own palette slot")
	# pixel art: a 60x50 sprite drawn with 7px "art pixels" on white, with a boxed-in white gap
	var art := Image.create(560, 560, false, Image.FORMAT_RGBA8)
	art.fill(Color(1, 1, 1))
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 4
	for ay in range(10, 70):
		for ax in range(8, 58):
			# irregular shading, like real art (a regular stripe pattern has its own period)
			var col: Color = [Color8(60, 120, 50), Color8(40, 80, 30), Color8(90, 150, 70)][rng2.randi() % 3]
			if ax == 8 or ax == 57 or ay == 10 or ay == 69:
				col = Color8(10, 10, 16)
			if ax >= 30 and ax <= 36 and ay >= 30 and ay <= 40:
				col = Color(1, 1, 1)          # background showing through a gap
			if ax >= 20 and ax <= 22 and ay == 20:
				col = Color8(240, 240, 200)   # small pale highlight: must survive
			art.fill_rect(Rect2i(ax * 7, ay * 7, 7, 7), col)
	check(absf(Forge.detect_grid(art) - 7.0) < 0.3, "pixel grid detected (%.2f)" % Forge.detect_grid(art))
	var rg := Forge.forge(art, {"size": 96, "fill": 100, "outline": false, "colors": 6})
	check(absf(rg["grid"] - 7.0) < 0.3, "forge used the grid")
	var gimg: Image = rg["image"]
	var gused: Rect2i = gimg.get_used_rect()
	check(gused.size.y == 60 and gused.size.x == 50, "art read 1:1 on its own grid, no stretch (%s)" % [gused.size])
	var gap_ok := gimg.get_pixel(gused.position.x + 25, gused.position.y + 25).a == 0.0
	check(gap_ok, "boxed-in background gap removed")
	check(gimg.get_pixel(gused.position.x + 13, gused.position.y + 10).a > 0.0, "small highlight kept")
	# slightly-too-big art is squeezed a little, not halved
	var tall := Image.create(70, 1050, false, Image.FORMAT_RGBA8)
	tall.fill(Color(1, 1, 1))
	tall.fill_rect(Rect2i(10, 10, 50, 1030), Color8(10, 10, 16))
	tall.fill_rect(Rect2i(20, 20, 30, 1010), Color8(150, 60, 160))
	var tall_big := Image.create(700, 1050, false, Image.FORMAT_RGBA8)
	tall_big.fill(Color(1, 1, 1))
	for ty in 105:
		for tx in 70:
			tall_big.fill_rect(Rect2i(tx * 10, ty * 10, 10, 10), tall.get_pixel(tx, ty * 10))
	var sq := Forge.forge(tall_big, {"size": 96, "outline": false, "colors": 4})
	check(sq["image"].get_used_rect().size.y >= 94, "103px art in a 96 box keeps its size (%s)" % [sq["image"].get_used_rect().size])
	# soft fringe: pale pixels just outside a dark outline get stripped
	var fr := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	fr.fill(Color(1, 1, 1))
	fr.fill_rect(Rect2i(2, 2, 6, 6), Color8(10, 10, 16))
	fr.fill_rect(Rect2i(3, 3, 4, 4), Color8(90, 140, 60))
	fr.set_pixel(1, 4, Color8(200, 200, 205))   # fringe pixel outside the outline
	var fm := PackedByteArray()
	fm.resize(100)
	for y in 10:
		for x in 10:
			fm[y * 10 + x] = 1 if (x >= 2 and x <= 7 and y >= 2 and y <= 7) or (x == 1 and y == 4) else 0
	var dm := Forge.defringe(fr, fm)
	check(dm[4 * 10 + 1] == 0 and dm[4 * 10 + 2] == 1 and dm[5 * 10 + 5] == 1, "fringe outside the outline removed, outline + fill kept")
	var half := Forge.forge(art, {"size": 96, "fill": 33, "outline": false, "colors": 6})
	var hu: Rect2i = half["image"].get_used_rect()
	check(hu.size.y == 30 and hu.size.x == 25, "shrinks by whole steps only (%s)" % [hu.size])
	# cleanup removes a lone speck
	var idx := PackedByteArray()
	idx.resize(64)
	idx[27] = 2
	check(Forge.cleanup(idx, 8, 1)[27] == 0, "lone speck removed")

func test_tiles(db) -> void:
	check(db.tilesets.has("overworld") and db.tilesets.has("interior"), "starter tilesets load")
	for id in db.tilesets:
		check(Tiles.validate(db.tilesets[id]).is_empty(), "tileset %s valid %s" % [id, Tiles.validate(db.tilesets[id])])
		for t in db.tilesets[id]["tiles"]:
			check(String(t["px"]).length() == 32 * 32, "tile is 32x32")
	var ts := Tiles.new_tileset("t", "T")
	check(ts["tiles"].size() == 1 and Tiles.tile_image(ts, ts["tiles"][0]).get_width() == 32, "new tileset")
	# a fake screenshot: 4x3 tiles, two of them identical, one with 6 colours
	var shot := Image.create(128, 96, false, Image.FORMAT_RGBA8)
	shot.fill(Color8(200, 230, 180))
	shot.fill_rect(Rect2i(32, 0, 32, 32), Color8(40, 90, 200))
	shot.fill_rect(Rect2i(36, 4, 8, 8), Color8(240, 240, 255))
	shot.fill_rect(Rect2i(64, 0, 32, 32), Color8(40, 90, 200))
	shot.fill_rect(Rect2i(68, 4, 8, 8), Color8(240, 240, 255))
	for i in 6:
		shot.fill_rect(Rect2i(96 + i * 5, 32, 5, 32), Color8(30 * i, 200 - 25 * i, 60 + 30 * i))
	var r := Tiles.import_image(ts, shot)
	check(r["cells"] == 12, "12 cells")
	# blank (dup of nothing? blank tile is colour 0 of default palette, differs) + grass + water + stripes
	check(r["added"] == 3, "3 unique tiles added (%s)" % [r])
	check(r["duplicates"] == 9, "9 duplicates skipped")
	check(r["reduced"] == 1, "6-colour tile reduced to 4")
	check(Tiles.validate(ts).is_empty(), "imported set valid")
	var again := Tiles.import_image(ts, shot)
	check(again["added"] == 0, "re-import adds nothing")
	# 2x screenshot
	var big := shot.duplicate()
	big.resize(256, 192, Image.INTERPOLATE_NEAREST)
	var ts2 := Tiles.new_tileset("u", "U")
	check(Tiles.import_image(ts2, big, 2)["added"] == 3, "2x screenshot imports the same tiles")
	check(Tiles.atlas_image(ts).get_width() == 8 * 32, "atlas 8 tiles wide")
	ts["tiles"][1]["flags"]["bogus"] = true
	check(not Tiles.validate(ts).is_empty(), "unknown flag caught")

func test_maps(db) -> void:
	check(db.maps.has("rootvale") and db.maps.has("rootvale_house"), "starter maps load")
	for id in db.maps:
		check(Maps.validate(db.maps[id], db).is_empty(), "map %s valid %s" % [id, Maps.validate(db.maps[id], db)])
	var m: Dictionary = db.maps["rootvale"]
	var ts: Dictionary = db.tilesets["overworld"]
	var sp := Maps.spawn(m)
	check(sp == Vector2i(10, 6), "spawn")
	check(Maps.step(m, ts, sp, "down")["ok"], "walk on path")
	check(not Maps.step(m, ts, Vector2i(2, 2), "up")["ok"], "trees block")
	check(not Maps.step(m, ts, Vector2i(12, 7), "right")["ok"], "water blocks")
	check(Maps.step(m, ts, Vector2i(12, 7), "right", true)["ok"], "water ok when swimming")
	var hop := Maps.step(m, ts, Vector2i(14, 12), "down")
	check(hop["ok"] and hop["jump"] and hop["to"] == Vector2i(14, 14), "ledge hop down")
	check(not Maps.step(m, ts, Vector2i(14, 14), "up")["ok"], "ledge blocks going up")
	check(not Maps.step(m, ts, Vector2i(14, 5), "up")["ok"], "npc blocks")
	check(Maps.facing_entity(m, ts, Vector2i(14, 5), "up") >= 0, "face the npc")
	var house: Dictionary = db.maps["rootvale_house"]
	var healer := Maps.facing_entity(house, db.tilesets["interior"], Vector2i(4, 4), "up")
	check(healer >= 0 and house["entities"][healer]["role"] == "healer", "talk across the counter")
	# logic overrides
	var t := Maps.new_map("t", "T", "overworld", 5, 5, 0)
	Maps.set_cell(t, "ground", 2, 1, 9)    # rock
	check(Maps.blocked(t, ts, 2, 1), "rock solid")
	Maps.set_cell(t, "logic", 2, 1, 2)
	check(not Maps.blocked(t, ts, 2, 1), "logic open overrides")
	Maps.set_cell(t, "logic", 1, 1, 1)
	check(Maps.blocked(t, ts, 1, 1), "logic block")
	check(Maps.flood_fill(t, "ground", Vector2i(0, 0), 2) == 24, "flood fill stops at the rock")
	Maps.rect_fill(t, "deco", Vector2i(3, 3), Vector2i(1, 1), 16)
	check(Maps.get_cell(t, "deco", 2, 2) == 16 and Maps.get_cell(t, "deco", 0, 0) == -1, "rect fill any corner order")
	t["entities"].append({"type": "sign", "x": 4, "y": 4, "text": "x"})
	Maps.resize(t, 3, 3)
	check(t["ground"].size() == 9 and t["entities"].is_empty(), "resize crops layers and entities")
	Maps.resize(t, 6, 4, 2)
	check(Maps.get_cell(t, "ground", 5, 3) == 2 and Maps.get_cell(t, "ground", 0, 0) == 2, "resize grows")
	# encounters only on encounter tiles, from the pool, within levels
	var rng = Rng.new(5)
	var hits := 0
	var ok_pool := true
	for i in 400:
		var f := Maps.roll_encounter(m, ts, Vector2i(4, 14), rng)
		if not f.is_empty():
			hits += 1
			for x in f:
				if not db.maps["rootvale"]["encounters"]["pool"].has(x["species"]) or x["level"] < 2 or x["level"] > 5:
					ok_pool = false
			check(f.size() >= 1 and f.size() <= 2, "foe count in range")
	check(hits > 20 and hits < 90, "encounter rate ~12%% (%d/400)" % hits)
	check(ok_pool, "foes from the pool at the right levels")
	check(Maps.roll_encounter(m, ts, Vector2i(10, 8), rng).is_empty(), "no encounters on the path")
	# validator
	var bad := Maps.new_map("bad", "Bad", "nope", 3, 3)
	bad["entities"] = [{"type": "spawn", "x": 0, "y": 0}, {"type": "spawn", "x": 1, "y": 0},
		{"type": "warp", "x": 2, "y": 2, "to": "nowhere"}, {"type": "monster", "x": 1, "y": 1, "species": "x"}]
	check(Maps.validate(bad, db).size() == 4, "validator catches 4 problems: %s" % [Maps.validate(bad, db)])

class FakeGame:
	var party: Array = []
	var farm: Array = []
	var inventory: Dictionary = {}
	var owned_species: Dictionary = {}
	var seen_species: Dictionary = {}
	var gold := 0
	var walk: Dictionary = {}
	var flags: Dictionary = {}
	var play_time := 0.0

func test_save(db) -> void:
	SaveGame.dir_override = "user://test_saves"
	for i in SaveGame.SLOTS:
		SaveGame.delete_slot(i)
	check(not SaveGame.has_any() and SaveGame.latest() == -1, "no saves to start with")
	check(SaveGame.describe(2) == "- empty -", "empty slot described")
	var rng = Rng.new(77)
	var g := FakeGame.new()
	var a = Battler.from_species(db.species["cinderling"], 12, rng)
	a.hp = 5
	a.poison = 1
	a.plus = 3
	a.skills.append("mend")
	a.personality["bravery"] = 200
	var b = Battler.from_species(db.species["blobbit"], 7, rng)
	b.name = "Gloop"
	g.party = [a, b]
	g.farm = [Battler.from_species(db.species["archon"], 30, rng)]
	g.inventory = {"herb": 4, "antidote": 0, "no_such_item": 2}
	g.owned_species = {"cinderling": true, "blobbit": true, "archon": true}
	g.seen_species = {"gazer": true}
	g.gold = 321
	g.play_time = 3725.0
	g.flags = {"arena_rank": "E"}
	var mid: String = db.maps.keys()[0]
	g.walk = {"map": mid, "pos": Vector2i(4, 6), "face": "left", "opened": {"x:1,1": true}, "beaten": {}, "from_studio": false}
	check(SaveGame.write_slot(1, g, db), "save written")
	check(SaveGame.has_any() and SaveGame.latest() == 1, "latest slot found")
	check(SaveGame.describe(1).contains("1:02"), "slot line shows play time (%s)" % SaveGame.describe(1))
	var raw := SaveGame.read_slot(1)
	check(raw.get("version", 0) == SaveGame.VERSION and int(raw["walk"]["pos"][0]) == 4 and int(raw["walk"]["pos"][1]) == 6, "positions stored as plain lists")
	check(not raw["walk"].has("from_studio"), "walk-test marker not saved")
	var h := FakeGame.new()
	var warn: Array = SaveGame.load_slot(1, h, db)
	check(warn.is_empty(), "clean load has no warnings (%s)" % [warn])
	check(h.party.size() == 2 and h.farm.size() == 1, "party and farm restored")
	var a2 = h.party[0]
	check(a2.species_id == "cinderling" and a2.level == 12 and a2.hp == 5 and a2.max_hp == a.max_hp
		and a2.atk == a.atk and a2.intel == a.intel and a2.xp == a.xp, "monster stats restored")
	check(a2.poison == 1 and a2.plus == 3 and a2.personality["bravery"] == 200, "poison, plus and personality restored")
	check(a2.skills == a.skills and a2.skills.has("mend"), "moves restored")
	check(a2.family == a.family and a2.sprite == a.sprite and a2.resist == a.resist and a2.curves == a.curves,
		"species data re-read on load")
	check(h.party[1].name == "Gloop", "nickname kept")
	check(h.inventory == {"herb": 4}, "bag restored; empty and unknown items dropped (%s)" % [h.inventory])
	check(h.gold == 321 and int(h.play_time) == 3725 and h.flags.get("arena_rank") == "E", "gold, time and flags restored")
	check(h.seen_species.has("gazer") and h.owned_species.has("archon"), "seen and owned restored")
	check(h.walk["pos"] == Vector2i(4, 6) and h.walk["face"] == "left" and h.walk["opened"].has("x:1,1"),
		"position and opened chests restored")
	# a monster removed from the game, and a deleted move, don't break the save
	var d2 := raw.duplicate(true)
	d2["party"][1]["species"] = "deleted_mon"
	d2["party"][0]["skills"].append("deleted_move")
	var k := FakeGame.new()
	warn = SaveGame.apply(k, d2, db)
	check(k.party.size() == 1 and warn.size() == 1, "missing species dropped with a warning")
	check(not k.party[0].skills.has("deleted_move"), "missing move dropped")
	# map gone -> first map
	var d3 := raw.duplicate(true)
	d3["walk"]["map"] = "no_such_map"
	k = FakeGame.new()
	warn = SaveGame.apply(k, d3, db)
	check(k.walk["map"] == mid and not k.walk.has("pos") and warn.size() == 1, "missing map falls back to the first map")
	# saved inside a gate: the floor is generated again from the seed
	if not db.gates.is_empty():
		var gid: String = db.gates.keys()[0]
		var fm := Gates.generate(db.gates[gid], 2, 4242)
		var d4 := raw.duplicate(true)
		d4["walk"]["map"] = fm["id"]
		d4["walk"]["gate"] = {"id": gid, "seed": 4242, "return": {"map": mid, "pos": [3, 3]}}
		db.maps.erase(fm["id"])
		k = FakeGame.new()
		warn = SaveGame.apply(k, d4, db)
		check(db.maps.has(fm["id"]) and warn.is_empty(), "gate floor rebuilt on load")
		check(db.maps[fm["id"]]["ground"] == fm["ground"], "rebuilt floor matches the original layout")
		check(k.walk["gate"]["return"]["pos"] == Vector2i(3, 3), "gate return point restored")
		db.maps.erase(fm["id"])
	# party over 3 moves the extras to the farm
	var d5 := raw.duplicate(true)
	d5["party"] = [raw["party"][0], raw["party"][0], raw["party"][1], raw["party"][1]]
	k = FakeGame.new()
	SaveGame.apply(k, d5, db)
	check(k.party.size() == 3 and k.farm.size() == 2, "party capped at 3")
	# corrupt file
	var f := FileAccess.open(SaveGame.slot_path(3), FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	check(SaveGame.read_slot(3).is_empty() and SaveGame.describe(3) == "- empty -", "corrupt save ignored")
	check(not SaveGame.load_slot(3, FakeGame.new(), db).is_empty(), "loading a corrupt save reports it")
	check(SaveGame.write_slot(1, g, db) and SaveGame.read_slot(1).get("gold") == 321, "overwriting a slot works")
	for i in SaveGame.SLOTS:
		SaveGame.delete_slot(i)
	SaveGame.dir_override = ""
	# field menu actions
	var inv := {"herb": 1, "antidote": 1, "jerky": 2}
	var m = Battler.from_species(db.species["cinderling"], 10, rng)
	var r := Field.use_item(inv, "herb", m, db, rng)
	check(not r["ok"] and inv["herb"] == 1, "herb refused at full HP")
	m.hp = 3
	r = Field.use_item(inv, "herb", m, db, rng)
	check(r["ok"] and m.hp > 3 and not inv.has("herb"), "herb heals and is used up")
	r = Field.use_item(inv, "antidote", m, db, rng)
	check(not r["ok"] and inv["antidote"] == 1, "antidote refused when not poisoned")
	m.poison = 2
	r = Field.use_item(inv, "antidote", m, db, rng)
	check(r["ok"] and m.poison == 0, "antidote cures poison")
	r = Field.use_item(inv, "jerky", m, db, rng)
	check(not r["ok"] and inv["jerky"] == 2, "jerky kept for taming")
	m.hp = 0
	inv["herb"] = 1
	check(not Field.use_item(inv, "herb", m, db, rng)["ok"], "no herb on a fallen monster")
	var pt := ["a", "b", "c"]
	Field.make_lead(pt, 2)
	check(pt == ["c", "a", "b"], "make lead moves to the front")
	m.level = m.max_level
	check(Field.exp_to_next(m) == 0, "no EXP needed at max level")

func test_gates(db) -> void:
	check(db.gates.has("mossy_cave"), "starter gates load")
	for id in db.gates:
		check(Gates.validate(db.gates[id], db).is_empty(), "gate %s valid %s" % [id, Gates.validate(db.gates[id], db)])
	var mc: Dictionary = db.gates["mossy_cave"]
	check(Gates.chunk_exits(mc["chunks"][0]) == "NS", "pillar hall exits NS")
	check(Gates.chunk_exits(mc["chunks"][1]) == "EW", "wide hall exits EW")
	check(Gates.chunk_exits(mc["chunks"][2]) == "NSEW", "donut exits NSEW")
	check(Gates.chunk_exits(mc["chunks"][3]) == "N", "dead end N")
	var all_ok := true
	var bad_seed := -1
	for id in db.gates:
		var p: Dictionary = db.gates[id]
		var ts: Dictionary = db.tilesets[p["tileset"]]
		for seed_v in 40:
			for fl in range(1, int(p["floors"]) + 1):
				var m := Gates.generate(p, fl, seed_v)
				var start := Maps.spawn(m)
				var seen := Gates.reachable(m, ts, start)
				# every floor tile must be reachable, and so must every warp
				for y in int(m["h"]):
					for x in int(m["w"]):
						if Maps.get_cell(m, "ground", x, y) == int(p["tiles"]["floor"]) and not seen.has(Vector2i(x, y)) and Maps.entity_at(m, x, y) < 0:
							all_ok = false
							bad_seed = seed_v
				for e in m["entities"]:
					if e["type"] in ["warp", "monster"] and not seen.has(Vector2i(int(e["x"]), int(e["y"]))):
						all_ok = false
						bad_seed = seed_v
				var has_next: bool = m["entities"].any(func(e): return e["type"] == "warp" and int(e.get("floor", 0)) == fl + 1)
				if fl < int(p["floors"]) and not has_next:
					all_ok = false
				if fl == int(p["floors"]):
					var boss: Array = m["entities"].filter(func(e): return e.get("boss", false))
					if boss.size() != 1 or int(boss[0]["level"]) != Gates.floor_level_range(p, fl)[1] + int(p["boss"]["bonus"]):
						all_ok = false
				if not Maps.validate(m, db).is_empty():
					all_ok = false
					print(Maps.validate(m, db))
	check(all_ok, "every floor of every gate fully connected, stairs/boss placed (bad seed %d)" % bad_seed)
	var a := Gates.generate(mc, 2, 9)
	var b := Gates.generate(mc, 2, 9)
	check(a["ground"] == b["ground"], "same seed -> same floor")
	check(Gates.generate(mc, 2, 10)["ground"] != a["ground"], "different seed -> different floor")
	check(a["encounters"]["pool"].has("gustling") and not a["encounters"]["pool"].has("cinderling"), "floor 2 pool")
	check(a["encounters"]["lv"] == [5, 7], "floor 2 levels 5-7 (%s)" % [a["encounters"]["lv"]])
	check(a["encounters"]["everywhere"], "gate floors encounter everywhere")
	var f1 := Gates.generate(mc, 1, 3)
	check(f1["entities"].any(func(e): return e["type"] == "warp" and int(e.get("floor", -1)) == 0), "floor 1 has a way out")
	var rng = Rng.new(1)
	var hit := false
	for i in 200:
		if not Maps.roll_encounter(f1, db.tilesets["cave"], Maps.spawn(f1), rng).is_empty():
			hit = true
	check(hit, "wild monsters anywhere on a gate floor")
	# chunk templates actually get used
	var used := false
	for seed_v in 10:
		var m := Gates.generate(mc, 1, seed_v)
		for y in int(m["h"]) - 8:
			for x in int(m["w"]) - 9:
				if Maps.get_cell(m, "ground", x + 2, y + 2) == 5 and Maps.get_cell(m, "ground", x + 7, y + 2) == 5 and Maps.get_cell(m, "ground", x + 2, y + 6) == 5:
					used = true
	check(used, "hand-made Pillar Hall shows up")
	var bad := Gates.new_preset("x", "X")
	bad["pool"] = [{"species": "nope"}]
	bad["boss"]["species"] = "ghost"
	bad["chunks"] = [{"name": "c", "rows": ["W"]}]
	check(Gates.validate(bad, db).size() == 3, "gate validator: %s" % [Gates.validate(bad, db)])
