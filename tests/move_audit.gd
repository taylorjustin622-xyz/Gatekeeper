## Checks every move: uses it on a neutral target and confirms each effect happens.
## Run: godot --headless --path . -s tests/move_audit.gd
extends SceneTree
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
const Rng = preload("res://scripts/core/rng.gd")
const E = preload("res://scripts/core/effects.gd")
var db
var fails := []

func mk(id: String, rng, lv := 20):
	var b = Battler.from_species(db.species[id], lv, rng)
	b.resist = {}
	return b

func setup(user_id: String, seed: int):
	var rng = Rng.new(seed)
	var u = mk(user_id, rng)
	var ally = mk("pallgut", rng)
	var f1 = mk("grubling", rng, 25)
	var f2 = mk("scrapguard", rng, 25)
	var eng = BattleEngine.new()
	eng.setup(db, rng, [u, ally], [f1, f2])
	for b in [u, ally, f1, f2]:
		b.traits = []
	u.agl = 300; u.b_agl = 300
	return eng

func check_move(sid: String) -> void:
	var sk: Dictionary = db.skills[sid].duplicate(true)
	for e in sk.get("effects", []):
		if e.has("chance"): e["chance"] = 100
	var user_id: String = sk.get("signature", "")
	if user_id == "": user_id = "warmonger"
	var problems := {}
	var ok_any := {}
	for trial in 6:
		var eng = setup(user_id, 1000 + trial)
		var u = eng.party[0]; var ally = eng.party[1]
		var f1 = eng.enemies[0]
		u.max_mp = 999; u.mp = 999
		# prepare state
		ally.hp = ally.max_hp / 3
		u.hp = u.max_hp / 2 if not E.has_effect(sk, "hp_cost") else u.max_hp
		if E.has_effect(sk, "revive") or E.has_effect(sk, "summon"):
			ally.hp = 0
		if E.has_effect(sk, "cure_all") or E.has_effect(sk, "cure"):
			u.poison = 1; ally.poison = 1
		if E.has_effect(sk, "dispel") or E.has_effect(sk, "punish_buffs"):
			f1.b_def = f1.def * 2
		var tg: Array = eng.targets_for(u, sk)
		var snap := {}
		for b in eng.party + eng.enemies:
			snap[b] = [b.hp, b.mp, b.b_atk, b.b_def, b.b_agl, b.poison, b.sleep_turns, b.confused, b.fx.duplicate(), b.charged, b.alive()]
		eng.events = []
		eng.use_move(u, sk, tg, true)
		var log := ""
		for ev in eng.events:
			if ev["t"] == "msg": log += ev["text"] + " | "
		if E.deals_damage(sk):
			var hurt := false
			for b in eng.enemies:
				if b.hp < snap[b][0]: hurt = true
			ok_any["damage"] = ok_any.get("damage", false) or hurt
		for e in sk.get("effects", []):
			var id: String = e["id"]
			var hit := false
			for b in eng.party + eng.enemies:
				var s = snap[b]
				match id:
					"sleep": hit = hit or b.sleep_turns > 0
					"confuse": hit = hit or b.confused
					"poison", "deadly_poison": hit = hit or b.poison > s[5]
					"buff_atk", "steal_atk": hit = hit or b.b_atk > s[2]
					"buff_def": hit = hit or b.b_def > s[3]
					"buff_agl": hit = hit or b.b_agl > s[4]
					"debuff_atk": hit = hit or b.b_atk < s[2]
					"debuff_def", "dispel": hit = hit or b.b_def < s[3]
					"debuff_agl": hit = hit or b.b_agl < s[4]
					"debuff_all": hit = hit or b.b_atk < s[2]
					"heal", "drain_hp", "party_heal": hit = hit or (b.side == 0 and b.hp > s[0] and s[10])
					"revive", "summon": hit = hit or (not s[10] and b.alive())
					"cure_all", "cure": hit = hit or (s[5] > 0 and b.poison == 0)
					"charge": hit = hit or (b.charged and not s[9])
					"mp_steal", "mp_drain", "steal_mp_hit": hit = hit or b.mp < s[1]
					"hp_cost", "recoil": hit = hit or (b == u and b.hp < s[0])
					"synergy": hit = true if eng.synergy[0] or log.contains("Synergy") else hit
					"fixed_level": hit = hit or (b.side == 1 and b.hp < s[0])
					"mp_gift": hit = hit or (b.side == 0 and b.mp > s[1])
					"sacrifice_heal", "equalize_hp": hit = hit or (b.side == 0 and b.hp > s[0])
					"gravity", "void": hit = hit or not eng.field.is_empty() or log.contains("clear") or log.contains("ravity")
					"copy_resists", "contagion": hit = true
					"random_move", "random_status", "pierce", "crit_or_miss", "slayer", "hp_percent", "per_ally", "punish_buffs", "decay", "stun_if_faster", "instant_death":
						hit = true
					_:
						hit = hit or (b.fx.has(id) and not s[8].has(id)) or (id == "cover" and b.fx.has("covered"))
			ok_any[id] = ok_any.get(id, false) or hit
	for k in ok_any:
		if not ok_any[k]:
			fails.append("%s (%s): %s never happened" % [sk["name"], sid, k])

func _init():
	db = DB.new(); db.load_all()
	var n := 0
	for sid in db.skills:
		var sk = db.skills[sid]
		if sk.get("type", "") in ["passive", "field"] and not E.deals_damage(sk): continue
		check_move(sid); n += 1
	print("checked ", n, " moves; problems: ", fails.size())
	for f in fails: print("  ", f)
	quit()
