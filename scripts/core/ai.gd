## Move choice and targeting. v1 implements a subset of the original's ~150 scoring rules:
## SK = base + random(16) + plan bonus - penalties, with the documented normal-attack ladder.
## Moves are scored from what they contain (damage, healing, ailments, buffs...), so any
## move made in the Studio is understood without extra AI work.
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")
const E = preload("res://scripts/core/effects.gd")

static func usable_in_battle(sk: Dictionary) -> bool:
	if sk.is_empty() or sk.get("type", "") in ["passive"]:
		return false
	for e in sk.get("effects", []):
		if E.info(e.get("id", "")).get("scope", "") != "overworld":
			return true
	return E.deals_damage(sk)

## Returns an action dictionary: {kind, skill, targets}.
static func choose(b, plan: String, battle) -> Dictionary:
	var foes: Array = battle.living(1 - b.side)
	var friends: Array = battle.living(b.side)
	if foes.is_empty():
		return {"kind": "idle", "skill": "", "targets": []}
	var noise := 16
	if b.intel <= 20:
		noise = 48
	elif b.intel > 180:
		noise = 8

	var best := {"kind": "attack", "skill": "", "targets": [pick_physical_target(b, foes, battle.rng)]}
	var best_score: int = attack_score(b, plan, foes) + battle.rng.rand(noise)

	for sid in b.skills:
		var sk: Dictionary = battle.db.skills.get(sid, {})
		if not usable_in_battle(sk) or int(sk.get("mp", 0)) > b.mp:
			continue
		var s := skill_score(b, sk, plan, foes, friends, battle)
		if String(b.fx.get("channel", "")) == String(sid) and s > -100:
			s += 60   # finish what it started
		if s <= -100:
			continue
		s += battle.rng.rand(noise)
		if s > best_score:
			best_score = s
			best = {"kind": "skill", "skill": sid, "targets": battle.targets_for(b, sk)}

	if plan == "cautious" and best_score < 20:
		var hurt: bool = b.hp * 4 < b.max_hp
		return {"kind": "defend" if hurt else "attack", "skill": "",
				"targets": [] if hurt else [pick_physical_target(b, foes, battle.rng)]}
	return best

static func attack_score(b, plan: String, foes: Array) -> int:
	var s := 20
	if plan == "charge":
		var df := 9999
		for f in foes:
			df = mini(df, f.b_def / 2)
		var at: int = b.b_atk
		for mult in [1.0, 1.5, 2.0, 2.5]:
			if at > df * mult:
				s += 10
		if b.charged:
			s += 30
	elif plan == "cautious":
		s -= 5
	return s

static func skill_score(b, sk: Dictionary, plan: String, foes: Array, friends: Array, battle) -> int:
	var score := -100
	var type: String = sk.get("type", "")
	var mp := int(sk.get("mp", 0))
	if type == "magic" and (b.fx.has("seal_magic") or battle.field.has("fog")):
		return -100
	if type == "breath" and b.fx.has("seal_breath"):
		return -100
	if E.deals_damage(sk):
		var el: String = sk.get("element", "none")
		var best_res := 0
		if el != "none":
			best_res = 3
			for f in foes:
				best_res = mini(best_res, f.res(el))
		if best_res < 3:
			score = (24 if type == "physical" else 28) - best_res * 8
			if sk.get("target", "") in ["all_enemies", "random_enemies"] and foes.size() > 1:
				score += 6 * (foes.size() - 1)
			if plan == "charge":
				score += 10
			elif plan == "mixed":
				score += 4
			if mp > 0 and plan != "charge":
				score -= mp / 2
	for e in sk.get("effects", []):
		score = maxi(score, _effect_score(b, sk, e, plan, foes, friends, battle))
	# Never pay HP for a move when already low.
	if E.has_effect(sk, "hp_cost") and b.hp * 100 < b.max_hp * 35:
		return -100
	return score

static func _effect_score(b, sk: Dictionary, e: Dictionary, plan: String, foes: Array, friends: Array, battle) -> int:
	var id: String = e.get("id", "")
	var d := E.info(id)
	match d.get("group", ""):
		"Status", "Debuff":
			var open := 0
			for f in foes:
				if f.res(d.get("res", "")) < 3 and not _afflicted(f, id):
					open += 1
			if open == 0:
				return -100
			return 16 + open * 4 + (6 if plan in ["mixed", "cautious"] else -6)
		"Restore":
			if id == "revive":
				return 45 if not battle.fallen(b.side).is_empty() else -100
			if id in ["cure", "cure_all"]:
				for a in ([b] if sk.get("target", "") == "self" else friends):
					if a.poison > 0 or a.confused or a.sleep_turns > 0 or a.fx.has("paralyze"):
						return 30
				return -100
			if id == "regen":
				var need := false
				for a in ([b] if sk.get("target", "") == "self" else friends):
					if not a.fx.has("regen") and a.hp * 100 < a.max_hp * 80:
						need = true
				return 28 if need else -100
			if id == "transfuse" and b.hp * 2 < b.max_hp:
				return -100
			if id in ["mp_restore", "mp_gift"]:
				return -100 if b.hp * 2 < b.max_hp else 10
			var worst := 1.0
			var who: Array = [b] if sk.get("target", "") == "self" else friends
			for a in who:
				worst = minf(worst, float(a.hp) / float(a.max_hp))
			if worst > 0.55:
				return -100
			return 35 + (25 if worst < 0.25 else 0) + (15 if plan == "cautious" else (-15 if plan == "charge" else 0))
		"Buff":
			if sk.get("target", "") == "self" and _buffed_with(b, id):
				return -100
			if sk.get("target", "") in ["all_allies", "one_ally"]:
				var open := 0
				for a in friends:
					if not _buffed_with(a, id):
						open += 1
				if open == 0:
					return -100
				if sk.get("target", "") == "all_allies":
					return 12 + open * 4 + (10 if plan == "cautious" else 0) + (4 if plan == "mixed" else 0)
			return 14 + (10 if plan == "cautious" else 0) + (4 if plan == "mixed" else 0)
		"Protect":
			if id in ["guardian", "taunt"] and b.fx.has(id):
				return -100
			if id == "cover":
				var weak := false
				for a in friends:
					if a != b and not a.fx.has("covered") and a.hp * 2 < a.max_hp:
						weak = true
				if not weak:
					return -100
			if friends.size() < 2 and id in ["guardian", "cover"]:
				return -100
			return 10 + (8 if plan == "cautious" else 0)
		"Sacrifice":
			if id == "hp_cost":
				return -100   # never the reason to pick a move
			return 40 if b.hp * 5 < b.max_hp else -100
		"Field":
			if battle.field.has(id) or (id == "synergy" and battle.synergy[b.side]):
				return -100
			if id == "weather":
				return 18
			return 12
		"Special":
			if id == "summon" and battle.fallen(b.side).is_empty():
				return -100
			return 10
	return -100

static func _afflicted(f, id: String) -> bool:
	match id:
		"pilfer":
			return not (f.b_atk > f.atk or f.b_def > f.def or f.b_agl > f.agl)
		"drowsy":
			return f.sleep_turns > 0 or f.fx.has("drowsy")
		"sleep":
			return f.sleep_turns > 0
		"confuse":
			return f.confused
		"poison", "deadly_poison":
			return f.poison > 0
		"debuff_def":
			return f.b_def < f.def
		"debuff_atk":
			return f.b_atk < f.atk
		"debuff_agl":
			return f.b_agl < f.agl
	return f.fx.has(id)

static func _buffed_with(b, id: String) -> bool:
	match id:
		"barrier":
			return b.fx.has("barrier_hp")
		"buff_all":
			return b.b_atk > b.atk and b.b_def > b.def
		"reraise":
			return b.fx.has("reraise")
		"buff_def":
			return b.b_def > b.def
		"buff_agl":
			return b.b_agl > b.agl
		"buff_atk":
			return b.b_atk > b.atk
		"charge":
			return b.charged
	return b.fx.has(id)

## Smart allies (INT > 20) go for whoever dies soonest; others and enemies weight by slot.
static func pick_physical_target(b, foes: Array, rng):
	if foes.size() == 1:
		return foes[0]
	if b.side == 0 and b.intel > 20:
		var best = foes[0]
		var best_v := 1 << 30
		for f in foes:
			var trial := maxi(1, (b.b_atk - f.b_def / 2) / 2)
			var v: int = f.hp - trial
			if v < best_v:
				best_v = v
				best = f
		return best
	var weights := [128, 85, 43] if foes.size() >= 3 else [170, 86]
	var r: int = rng.rand(256)
	var acc := 0
	for i in foes.size():
		acc += weights[mini(i, weights.size() - 1)]
		if r < acc:
			return foes[i]
	return foes[foes.size() - 1]

static func pick_skill_targets(b, sk: Dictionary, foes: Array, friends: Array, rng) -> Array:
	match sk.get("target", "one_enemy"):
		"all_enemies", "random_enemies":
			return foes.duplicate()
		"all_allies":
			return friends.duplicate()
		"self", "none":
			return [b]
		"one_ally":
			var best = friends[0]
			for a in friends:
				if float(a.hp) / a.max_hp < float(best.hp) / best.max_hp:
					best = a
			return [best]
	if foes.is_empty():
		return []
	if sk.get("type", "") == "physical":
		return [pick_physical_target(b, foes, rng)]
	# Spells: lowest resistance, ties to highest HP.
	var el: String = sk.get("element", "none")
	var best2 = foes[0]
	for f in foes:
		var sf: int = (f.res(el) if el != "none" else 0) * 16 * 1000 - f.hp
		var sb: int = (best2.res(el) if el != "none" else 0) * 16 * 1000 - best2.hp
		if sf < sb:
			best2 = f
	return [best2]
