## Pure-logic 3v3 battle. Each call returns a list of events for the UI to play back:
##   {t:"msg", text}  {t:"hp", side, slot, hp, max}  {t:"mp", side, slot, mp, max}
##   {t:"anim", id, targets:[[side, slot]...]}  {t:"hit", side, slot}  {t:"faint", side, slot}  {t:"end", result}
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")
const AI = preload("res://scripts/core/ai.gd")

## Tuning assumption (not from the original): FP every defeated wild monster gets at
## victory, before the wild-level multiplier. Makes recruiting possible without meat.
const RECRUIT_BASE_FP := 400

var db
var rng
var party: Array = []
var enemies: Array = []
var owned_species: Dictionary = {}
var turn := 0
var over := false
var result := ""          # "win", "lose", "run"
var run_attempts := 0
var plan_counts: Dictionary = {}
var recruit = null        # enemy battler that wants to join, after a win
var events: Array = []

func setup(p_db, p_rng, p_party: Array, p_enemies: Array, p_owned: Dictionary = {}) -> void:
	db = p_db
	rng = p_rng
	party = p_party
	enemies = p_enemies
	owned_species = p_owned
	for i in party.size():
		party[i].side = 0
		party[i].slot = i
		party[i].reset_battle_stats()
	for i in enemies.size():
		enemies[i].side = 1
		enemies[i].slot = i
		enemies[i].reset_battle_stats()

func start() -> Array:
	events = []
	if enemies.size() == 1:
		_msg("A wild %s appeared!" % enemies[0].name)
	else:
		_msg("%d monsters appeared!" % enemies.size())
	return events

func living(side: int) -> Array:
	var src: Array = party if side == 0 else enemies
	return src.filter(func(b): return b.alive())

func side_list(side: int) -> Array:
	return party if side == 0 else enemies

# --- Turn ---------------------------------------------------------------------------------

## plan: "charge" | "mixed" | "cautious" | "command".
## commands (Command plan only): slot -> {kind, skill, target_side, target_slot}.
## item (optional): {id, side, slot} used by the tamer before monsters act.
func play_turn(plan: String, commands: Dictionary = {}, item: Dictionary = {}) -> Array:
	events = []
	if over:
		return events
	turn += 1
	plan_counts[plan] = int(plan_counts.get(plan, 0)) + 1
	if not item.is_empty():
		_use_item(item)
	var actions := []
	for b in living(0):
		actions.append([b, _ally_action(b, plan, commands)])
	for e in living(1):
		actions.append([e, AI.choose(e, P.natural_plan(e.personality), self)])
	_run_actions(actions)
	return events

## Try to flee. On failure the enemies get a free round.
func try_run() -> Array:
	events = []
	if over:
		return events
	run_attempts += 1
	var top_p := 0
	for b in party:
		top_p = maxi(top_p, b.level)
	var top_e := 0
	for e in enemies:
		top_e = maxi(top_e, e.level)
	_msg("You tried to run away...")
	if F.run_succeeds(run_attempts, top_p, top_e, rng):
		_msg("...and got away!")
		for b in living(0):
			P.train(b.personality, "run", b.level)
		_finish("run")
		return events
	_msg("...but couldn't escape!")
	turn += 1
	var actions := []
	for e in living(1):
		actions.append([e, AI.choose(e, P.natural_plan(e.personality), self)])
	_run_actions(actions)
	return events

func _ally_action(b, plan: String, commands: Dictionary) -> Dictionary:
	var verdict := P.obedience(b.personality, b.wildness, plan, rng)
	if verdict == "obey":
		if plan == "command" and commands.has(b.slot):
			return _resolve_command(b, commands[b.slot])
		var p := plan if plan != "command" else P.natural_plan(b.personality)
		return AI.choose(b, p, self)
	match verdict:
		"idle":
			return {"kind": "idle", "skill": "", "targets": [], "why": "disobey"}
		"defend":
			return {"kind": "defend", "skill": "", "targets": [], "why": "disobey"}
	var foes := living(1)
	return {"kind": "attack", "skill": "", "targets": [rng.pick(foes)], "why": "disobey"}

func _resolve_command(b, c: Dictionary) -> Dictionary:
	var kind: String = c.get("kind", "attack")
	if kind == "skill":
		var sk: Dictionary = db.skills.get(c.get("skill", ""), {})
		if sk.is_empty():
			kind = "attack"
		else:
			var foes := living(1)
			var friends := living(0)
			var tgt := []
			match sk.get("target", "one_enemy"):
				"all_enemies":
					tgt = foes
				"all_allies":
					tgt = friends
				"self":
					tgt = [b]
				_:
					var lst: Array = side_list(int(c.get("target_side", 1)))
					var ts := int(c.get("target_slot", 0))
					tgt = [lst[ts]] if ts < lst.size() else []
			return {"kind": "skill", "skill": sk["id"], "targets": tgt}
	if kind == "defend":
		return {"kind": "defend", "skill": "", "targets": []}
	var ts2 := int(c.get("target_slot", 0))
	return {"kind": "attack", "skill": "", "targets": [enemies[ts2]] if ts2 < enemies.size() else []}

func _priority(b, a: Dictionary) -> int:
	if a["kind"] == "defend":
		return 1536
	if a["kind"] == "skill":
		return int(db.skills[a["skill"]].get("priority", 0))
	return 0

func _run_actions(actions: Array) -> void:
	# Guards take effect before anyone moves.
	for pair in actions:
		var b = pair[0]
		var a: Dictionary = pair[1]
		b.guard = ""
		if a["kind"] == "defend":
			b.guard = "defend"
		elif a["kind"] == "skill" and db.skills[a["skill"]].get("kind", "") == "guard":
			b.guard = String(db.skills[a["skill"]].get("guard", "dodge"))
	var order := []
	for pair in actions:
		var score: int = F.speed_score(pair[0].b_agl, rng) + _priority(pair[0], pair[1])
		order.append([score, pair])
	order.sort_custom(func(x, y): return x[0] > y[0])
	for entry in order:
		if over:
			break
		var b = entry[1][0]
		if not b.alive():
			continue
		_act(b, entry[1][1])
		_check_end()
	if not over:
		_end_of_turn()
		_check_end()

# --- Acting -------------------------------------------------------------------------------

func _act(b, a: Dictionary) -> void:
	if b.sleep_turns > 0:
		if F.wakes(b.sleep_turns, rng):
			b.sleep_turns = 0
			_msg("%s woke up!" % b.name)
		else:
			b.sleep_turns += 1
			_msg("%s is fast asleep." % b.name)
			return
	if b.confused:
		if rng.rand(4) == 0:
			b.confused = false
			_msg("%s came to its senses." % b.name)
		else:
			a = _confused_action(b)
	match a["kind"]:
		"idle":
			if a.get("why", "") == "disobey":
				_msg("%s is ignoring your orders." % b.name)
			else:
				_msg("%s is looking around." % b.name)
		"defend":
			_msg("%s is defending." % b.name)
		"attack":
			var t = _retarget(b, a["targets"], 1 - b.side)
			if t == null:
				return
			_msg("%s attacks!" % b.name)
			_strike(b, t, 1, 1)
		"skill":
			_use_skill(b, db.skills[a["skill"]], a["targets"])

func _confused_action(b) -> Dictionary:
	var r: int = rng.rand(4)
	if r < 2:
		var mates := living(b.side)
		_msg("%s is confused!" % b.name)
		return {"kind": "attack", "skill": "", "targets": [rng.pick(mates)]}
	if r == 2:
		return {"kind": "attack", "skill": "", "targets": [rng.pick(living(1 - b.side))]}
	var choices := ["attack"]
	for sid in b.skills:
		if int(db.skills[sid].get("mp", 0)) <= b.mp:
			choices.append(sid)
	var pick: String = rng.pick(choices)
	if pick == "attack":
		return {"kind": "attack", "skill": "", "targets": [rng.pick(living(1 - b.side))]}
	var sk: Dictionary = db.skills[pick]
	return {"kind": "skill", "skill": pick,
			"targets": AI.pick_skill_targets(b, sk, living(1 - b.side), living(b.side), rng)}

func _retarget(b, targets: Array, side: int):
	if not targets.is_empty() and targets[0] != null and targets[0].alive():
		return targets[0]
	var lst := living(side)
	return null if lst.is_empty() else rng.pick(lst)

## One physical hit. at_num/at_den scale the attacker's ATK (TwinJab 3/4 etc.).
func _strike(a, t, at_num: int, at_den: int) -> void:
	if t.guard == "dodge" and rng.rand(2) == 0:
		_msg("%s nimbly dodged!" % t.name)
		return
	if rng.chance256(F.dodge_chance(t.b_agl)):
		_msg("%s dodged the attack!" % t.name)
		return
	var at: int = a.b_atk * at_num / at_den
	var dmg := 0
	if F.crit_roll(a.crit_type, rng):
		_msg("A critical hit!")
		dmg = F.crit_damage(at, rng)
	else:
		dmg = F.normal_damage(at, t.b_def, rng)
		if a.charged:
			dmg = F.charged_damage(dmg, rng)
	a.charged = false
	if t.guard == "defend":
		dmg /= 2
	dmg = F.slot_scale(dmg, a.side, a.slot)
	_damage(t, dmg)

func _damage(t, dmg: int) -> void:
	var dealt: int = t.take_damage(dmg)
	if dealt <= 0:
		_msg("%s takes no damage." % t.name)
		return
	events.append({"t": "hit", "side": t.side, "slot": t.slot})
	_msg("%s takes %d damage." % [t.name, dealt])
	_hp(t)
	if not t.alive():
		_msg("%s is defeated!" % t.name)
		events.append({"t": "faint", "side": t.side, "slot": t.slot})

func _use_skill(b, sk: Dictionary, targets: Array) -> void:
	var cost := int(sk.get("mp", 0))
	if cost > b.mp:
		_msg("%s tried %s, but lacks MP!" % [b.name, sk["name"]])
		return
	b.mp -= cost
	if cost > 0:
		_mp(b)
	var kind: String = sk.get("kind", "")
	var verb := "breathes" if int(sk.get("dmg_type", 0)) == 2 else "uses"
	_msg("%s %s %s!" % [b.name, verb, sk["name"]])
	if sk.get("anim", "") != "":
		var spots := []
		for t in targets:
			if t != null and t.alive():
				spots.append([t.side, t.slot])
		events.append({"t": "anim", "id": sk["anim"], "targets": spots})
	var power: Array = sk.get("power" if b.side == 0 else "enemy_power", sk.get("power", [0, 0]))
	match kind:
		"damage":
			for t in targets:
				if not t.alive():
					continue
				var d := F.skill_roll(int(power[0]), int(power[1]), rng)
				d = F.resist_scale(d, int(sk.get("dmg_type", 1)), t.res(sk.get("element", "")))
				if t.guard == "defend":
					d /= 2
				if d <= 0:
					_msg("%s is unaffected!" % t.name)
				else:
					_damage(t, d)
		"heal":
			for t in targets:
				if not t.alive():
					continue
				var h: int = t.heal(F.skill_roll(int(power[0]), int(power[1]), rng))
				_msg("%s recovers %d HP." % [t.name, h])
				_hp(t)
		"status":
			var st: String = sk.get("status", "")
			for t in targets:
				if not t.alive():
					continue
				if rng.chance256(F.status_chance(sk.get("acc", "b"), t.res(sk.get("element", "")))):
					_apply_status(t, st)
				else:
					_msg("%s resisted!" % t.name)
		"buff":
			for t in targets:
				if not t.alive():
					continue
				if sk.get("stat", "def") == "def":
					t.b_def = F.def_up(t.b_def, t.def, t.side == 0)
					_msg("%s's defense rose!" % t.name)
				else:
					t.b_agl = F.agl_up(t.b_agl, t.agl)
					_msg("%s's agility rose!" % t.name)
		"debuff":
			for t in targets:
				if not t.alive():
					continue
				if rng.chance256(F.status_chance(sk.get("acc", "a"), t.res(sk.get("element", "")))):
					t.b_def = F.stat_down(t.b_def)
					_msg("%s's defense fell!" % t.name)
				else:
					_msg("%s resisted!" % t.name)
		"strike":
			var hits := int(sk.get("hits", 1))
			var m: Array = sk.get("mult", [1, 1])
			for i in hits:
				var t = rng.pick(living(1 - b.side)) if sk.get("random_targets", false) \
					else _retarget(b, targets, 1 - b.side)
				if t == null:
					break
				_strike(b, t, int(m[0]), int(m[1]))
		"charge":
			b.charged = true
			_msg("%s is gathering power!" % b.name)
		"guard":
			_msg("%s gets ready to dodge." % b.name)

func _apply_status(t, st: String) -> void:
	match st:
		"sleep":
			if t.sleep_turns == 0:
				t.sleep_turns = 1
				_msg("%s fell asleep!" % t.name)
			else:
				_msg("%s is already asleep." % t.name)
		"confuse":
			t.confused = true
			_msg("%s became confused!" % t.name)
		"poison":
			if t.poison == 0:
				t.poison = 1
				_msg("%s was poisoned!" % t.name)
			else:
				_msg("%s is already poisoned." % t.name)

func _end_of_turn() -> void:
	for b in party + enemies:
		b.guard = ""
		if b.alive() and b.poison > 0:
			_msg("%s is hurt by poison." % b.name)
			_damage(b, F.poison_damage(b.max_hp, b.poison == 2, rng))

# --- Items --------------------------------------------------------------------------------

func _use_item(item: Dictionary) -> void:
	var it: Dictionary = db.items.get(item.get("id", ""), {})
	if it.is_empty():
		return
	var lst: Array = side_list(int(item.get("side", 0)))
	var slot := int(item.get("slot", 0))
	if slot >= lst.size():
		return
	var t = lst[slot]
	_msg("You used a %s." % it["name"])
	match it.get("kind", ""):
		"heal":
			var power: Array = it.get("power", [30, 0])
			var h: int = t.heal(F.skill_roll(int(power[0]), int(power[1]), rng))
			_msg("%s recovers %d HP." % [t.name, h])
			_hp(t)
			if t.side == 1:
				t.fp = mini(1600, t.fp + F.scale_fp(h / 2, t.wild_level, owned_species.has(t.species_id)))
		"meat":
			if t.side == 1:
				var gain := F.scale_fp(int(it.get("fp", 30)), t.wild_level, owned_species.has(t.species_id))
				t.fp = mini(1600, t.fp + gain)
				_msg("%s gobbled it up!" % t.name)
			else:
				_msg("%s ate it happily." % t.name)
		"cure":
			if t.poison > 0:
				t.poison = 0
				_msg("%s is no longer poisoned." % t.name)
				if t.side == 1:
					t.fp = mini(1600, t.fp + F.scale_fp(100, t.wild_level, owned_species.has(t.species_id)))
			else:
				_msg("Nothing happened.")

# --- Ending -------------------------------------------------------------------------------

func _check_end() -> void:
	if over:
		return
	if living(1).is_empty():
		_victory()
	elif living(0).is_empty():
		_msg("Your party was wiped out...")
		_finish("lose")

func _victory() -> void:
	_msg("You won!")
	var total := 0
	for e in enemies:
		total += F.enemy_exp(e.level)
	var plan := _main_plan()
	for b in party:
		if not b.alive():
			continue
		var lv: Array = b.gain_exp(total, rng)
		if not lv.is_empty():
			_msg("%s grew to level %d!" % [b.name, b.level])
			_hp(b)
		P.train(b.personality, plan, b.level)
	_msg("Each monster earned %d EXP." % total)
	# The friendliest defeated monster may want to join.
	var best = null
	for e in enemies:
		if best == null or e.fp > best.fp:
			best = e
	if best != null:
		var fp: int = mini(1600, best.fp + F.scale_fp(RECRUIT_BASE_FP, best.wild_level,
				owned_species.has(best.species_id)))
		if rng.chance256(F.join_chance(fp, best.wild_level)):
			recruit = best
			_msg("%s gets up and looks at you. It wants to join!" % best.name)
	_finish("win")

func _main_plan() -> String:
	var best := "charge"
	var n := -1
	for k in plan_counts:
		if int(plan_counts[k]) > n:
			n = int(plan_counts[k])
			best = k
	return best

func _finish(r: String) -> void:
	over = true
	result = r
	events.append({"t": "end", "result": r})

# --- Event helpers ------------------------------------------------------------------------

func _msg(text: String) -> void:
	events.append({"t": "msg", "text": text})

func _hp(b) -> void:
	events.append({"t": "hp", "side": b.side, "slot": b.slot, "hp": b.hp, "max": b.max_hp})

func _mp(b) -> void:
	events.append({"t": "mp", "side": b.side, "slot": b.slot, "mp": b.mp, "max": b.max_mp})
