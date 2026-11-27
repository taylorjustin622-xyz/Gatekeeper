## Move choice and targeting. v1 implements a subset of the original's ~150 scoring rules:
## SK = base + random(16) + plan bonus - penalties, with the documented normal-attack ladder.
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")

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
		if sk.is_empty() or int(sk.get("mp", 0)) > b.mp:
			continue
		var s := skill_score(b, sk, plan, foes, friends)
		if s <= -100:
			continue
		s += battle.rng.rand(noise)
		if s > best_score:
			best_score = s
			best = {"kind": "skill", "skill": sid, "targets": pick_skill_targets(b, sk, foes, friends, battle.rng)}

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

static func skill_score(b, sk: Dictionary, plan: String, foes: Array, friends: Array) -> int:
	var kind: String = sk.get("kind", "")
	match kind:
		"damage":
			var el: String = sk.get("element", "")
			var best_res := 3
			for f in foes:
				best_res = mini(best_res, f.res(el))
			if best_res >= 3:
				return -100
			var s := 28 - best_res * 8
			if sk.get("target", "") == "all_enemies" and foes.size() > 1:
				s += 6 * (foes.size() - 1)
			if plan == "charge":
				s += 10
			elif plan == "mixed":
				s += 4
			if int(sk.get("mp", 0)) > 0 and plan != "charge":
				s -= int(sk["mp"]) / 2
			return s
		"strike":
			return 24 + (8 if plan == "charge" else 0)
		"heal":
			var worst := 1.0
			for a in friends:
				worst = minf(worst, float(a.hp) / float(a.max_hp))
			if worst > 0.55:
				return -100
			var s := 35 + (25 if worst < 0.25 else 0)
			if plan == "cautious":
				s += 15
			elif plan == "charge":
				s -= 15
			return s
		"status":
			var st: String = sk.get("status", "")
			var open := 0
			for f in foes:
				if f.res(sk.get("element", "")) < 3 and not _has_status(f, st):
					open += 1
			if open == 0:
				return -100
			return 16 + open * 4 + (6 if plan in ["mixed", "cautious"] else -6)
		"buff":
			var stat: String = sk.get("stat", "def")
			if sk.get("target", "") == "self" and _buffed(b, stat):
				return -100
			return 14 + (10 if plan == "cautious" else 0) + (4 if plan == "mixed" else 0)
		"debuff":
			return 14 + (6 if plan == "mixed" else 0)
		"charge":
			if b.charged:
				return -100
			return 12 + (8 if plan == "charge" else 0)
		"guard":
			return 6 + (10 if b.hp * 3 < b.max_hp else 0)
	return -100

static func _has_status(f, st: String) -> bool:
	match st:
		"sleep":
			return f.sleep_turns > 0
		"confuse":
			return f.confused
		"poison":
			return f.poison > 0
	return false

static func _buffed(b, stat: String) -> bool:
	if stat == "def":
		return b.b_def > b.def
	if stat == "agl":
		return b.b_agl > b.agl
	return false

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
		"all_enemies":
			return foes.duplicate()
		"all_allies":
			return friends.duplicate()
		"self":
			return [b]
		"one_ally":
			var best = friends[0]
			for a in friends:
				if float(a.hp) / a.max_hp < float(best.hp) / best.max_hp:
					best = a
			return [best]
	# one_enemy: lowest resistance, ties to highest HP.
	var el: String = sk.get("element", "")
	var best = foes[0]
	for f in foes:
		var sf: int = f.res(el) * 16 * 1000 - f.hp
		var sb: int = best.res(el) * 16 * 1000 - best.hp
		if sf < sb:
			best = f
	return [best]
