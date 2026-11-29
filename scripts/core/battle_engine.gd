## Pure-logic 3v3 battle. Each call returns a list of events for the UI to play back:
##   {t:"msg", text}  {t:"hp", side, slot, hp, max}  {t:"mp", side, slot, mp, max}
##   {t:"anim", id, targets:[[side, slot]...]}  {t:"hit", side, slot}  {t:"faint", side, slot}
##   {t:"revive", side, slot}  {t:"end", result}
## Moves follow the format documented in effects.gd.
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")
const P = preload("res://scripts/core/personality.gd")
const AI = preload("res://scripts/core/ai.gd")
const E = preload("res://scripts/core/effects.gd")
const Ind = preload("res://scripts/core/individual.gd")

## Tuning assumption (not from the original): FP every defeated wild monster gets at
## victory, before the wild-level multiplier. Makes recruiting possible without meat.
const RECRUIT_BASE_FP := 400
## Timed effects that count down at the end of each turn (key -> message when it ends).
const TIMED := {
	"blind": "%s can see again.", "seal_magic": "%s can cast again.", "seal_breath": "%s can breathe again.",
	"curse": "%s's curse lifted.", "mana_leak": "%s stops leaking mana.", "evasion": "",
	"reflect_magic": "", "reflect_breath": "", "reflect_phys": "", "resist_magic": "", "resist_breath": "",
	"regen_guard": "", "mana_shield": "", "guardian": "", "taunt": "", "covered": "", "invincible": "",
	"counter": "", "imbue": "", "heal_block": "%s can be healed again.", "slow": "%s is no longer slowed.", "haste": "",
	"expose": "%s is no longer exposed.", "provoke": "%s calms down.", "regen": "", "spikes": "", "burn": "%s's burn fades.",
	"seed": "%s shakes off the seed.",
}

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
var field: Dictionary = {}            # gravity / fog / weather -> turns left
var weather_el := ""                  # element boosted by the weather
var pending: Array = []               # delayed spells: {n, b, t, sk}
var _ignore_shields := false          # an unblockable move is resolving
var synergy := [false, false]         # per side: next attack x1.5

func setup(p_db, p_rng, p_party: Array, p_enemies: Array, p_owned: Dictionary = {}) -> void:
	db = p_db
	rng = p_rng
	party = p_party
	enemies = p_enemies
	owned_species = p_owned
	for side in 2:
		var lst: Array = party if side == 0 else enemies
		for i in lst.size():
			var b = lst[i]
			b.side = side
			b.slot = i
			b.reset_battle_stats()
			b.upgrade_moves(db.skills)
			b.set_meta("orig", [b.resist.duplicate(), b.family])
			b.traits = db.traits_for(b.species_id) if db.has_method("traits_for") else []
			var tal: Dictionary = Ind.talent_trait(b)
			if not tal.is_empty():
				b.traits = b.traits + [tal]
			for sid in b.skills:
				var sk: Dictionary = db.skills.get(sid, {})
				for e in sk.get("effects", []):
					if E.info(e.get("id", "")).get("scope", "") == "passive":
						b.fx[e["id"]] = 1

func start() -> Array:
	events = []
	if enemies.size() == 1:
		_msg("A wild %s appeared!" % enemies[0].name)
	else:
		_msg("%d monsters appeared!" % enemies.size())
	_start_traits()
	return events

func living(side: int) -> Array:
	var src: Array = party if side == 0 else enemies
	return src.filter(func(b): return b.alive())

func fallen(side: int) -> Array:
	var src: Array = party if side == 0 else enemies
	return src.filter(func(b): return not b.alive())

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
	return {"kind": "attack", "skill": "", "targets": [rng.pick(living(1))], "why": "disobey"}

func _resolve_command(b, c: Dictionary) -> Dictionary:
	var kind: String = c.get("kind", "attack")
	if kind == "skill":
		var sk: Dictionary = db.skills.get(c.get("skill", ""), {})
		if sk.is_empty():
			kind = "attack"
		else:
			var tgt := []
			match sk.get("target", "one_enemy"):
				"one_enemy", "one_ally":
					var lst: Array = side_list(int(c.get("target_side", 1)))
					var ts := int(c.get("target_slot", 0))
					tgt = [lst[ts]] if ts < lst.size() else []
				_:
					tgt = targets_for(b, sk)
			return {"kind": "skill", "skill": sk["id"], "targets": tgt}
	if kind == "defend":
		return {"kind": "defend", "skill": "", "targets": []}
	var ts2 := int(c.get("target_slot", 0))
	return {"kind": "attack", "skill": "", "targets": [enemies[ts2]] if ts2 < enemies.size() else []}

## Default target list for a move (AI and multi-target commands).
func targets_for(b, sk: Dictionary) -> Array:
	var foes := living(1 - b.side)
	var friends := living(b.side)
	var reviving := E.has_effect(sk, "revive")
	match sk.get("target", "one_enemy"):
		"all_enemies", "random_enemies":
			return foes
		"all_allies":
			return side_list(b.side).duplicate() if reviving else friends
		"self", "none":
			return [b]
		"anyone":
			return [rng.pick(foes + friends)]
		"one_ally":
			if reviving and not fallen(b.side).is_empty():
				return [fallen(b.side)[0]]
	return AI.pick_skill_targets(b, sk, foes, friends, rng)

func _priority(b, a: Dictionary) -> int:
	if a["kind"] == "defend":
		return 1536
	var p := 0
	if b.fx.has("haste"):
		p += 1024
	if b.fx.has("slow"):
		p -= 1024
	for tr in _tr(b, "quick"):
		p += int(tr.get("value", 384))
	if a["kind"] == "skill":
		return p + int(db.skills[a["skill"]].get("priority", 0))
	return p

func _run_actions(actions: Array) -> void:
	for pair in actions:
		pair[0].guard = ""
		if pair[1]["kind"] == "defend":
			pair[0].guard = "defend"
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
	if b.fx.has("stun"):
		b.fx.erase("stun")
		_msg("%s is stunned and can't move!" % b.name)
		return
	if b.fx.has("paralyze"):
		if rng.rand(4) == 0:
			b.fx.erase("paralyze")
			_msg("%s can move again!" % b.name)
		else:
			_msg("%s is paralyzed!" % b.name)
			return
	if b.fx.has("curse") and rng.rand(4) == 0:
		_msg("%s is frozen by a curse!" % b.name)
		return
	if b.fx.has("mana_leak") and b.mp > 0:
		var leak := maxi(1, b.max_mp / 10)
		b.mp = maxi(0, b.mp - leak)
		_msg("Mana leaks from %s!" % b.name)
		_mp(b)
	if b.confused:
		if rng.rand(4) == 0:
			b.confused = false
			_msg("%s came to its senses." % b.name)
		else:
			a = _confused_action(b)
	if b.fx.has("channel") and (a["kind"] != "skill" or String(a.get("skill", "")) != String(b.fx["channel"])):
		b.fx.erase("channel")
	if a["kind"] != "skill":
		b.tflags["last_move"] = a["kind"]
	if b.fx.has("provoke") and a["kind"] in ["skill", "defend"]:
		var by = b.fx.get("provoke_by")
		var tgt = by if by != null and is_instance_valid(by) and by.alive() and by.side != b.side else null
		_msg("%s is provoked and lashes out!" % b.name)
		a = {"kind": "attack", "skill": "", "targets": [tgt] if tgt != null else []}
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
			_attack(b, t, 1, 1, {})
		"skill":
			use_move(b, db.skills[a["skill"]], a["targets"])

func _confused_action(b) -> Dictionary:
	var r: int = rng.rand(4)
	if r < 2:
		_msg("%s is confused!" % b.name)
		return {"kind": "attack", "skill": "", "targets": [rng.pick(living(b.side))]}
	if r == 2:
		return {"kind": "attack", "skill": "", "targets": [rng.pick(living(1 - b.side))]}
	var choices := ["attack"]
	for sid in b.skills:
		var sk: Dictionary = db.skills.get(sid, {})
		if AI.usable_in_battle(sk) and int(sk.get("mp", 0)) <= b.mp:
			choices.append(sid)
	var pick: String = rng.pick(choices)
	if pick == "attack":
		return {"kind": "attack", "skill": "", "targets": [rng.pick(living(1 - b.side))]}
	return {"kind": "skill", "skill": pick, "targets": targets_for(b, db.skills[pick])}

func _retarget(b, targets: Array, side: int):
	if not targets.is_empty() and targets[0] != null and targets[0].alive():
		return targets[0]
	var lst := living(side)
	return null if lst.is_empty() else rng.pick(lst)

## Cover / Guardian / Taunt: a protector on the target's side takes single hits.
func _redirect(attacker, t):
	if t.side == attacker.side:
		return t
	for d in living(t.side):
		if d != t and (d.fx.has("guardian") or (d.fx.has("taunt") and rng.rand(2) == 0)):
			_msg("%s draws the attack!" % d.name)
			return d
	if t.fx.has("covered"):
		var protector = t.fx.get("covered_by")
		if protector != null and protector.alive() and protector != t:
			_msg("%s covers %s!" % [protector.name, t.name])
			return protector
	return t

# --- Physical hits ------------------------------------------------------------------------

## One physical hit. at_num/at_den scale ATK. sk = the move (empty for a plain attack).
## Returns damage dealt (0 = miss or blocked).
func _attack(a, t, at_num: int, at_den: int, sk: Dictionary, scale_pct: int = 100) -> int:
	t = _redirect(a, t)
	if t.fx.has("reflect_phys") and t != a:
		_msg("%s's mirror bounces the attack!" % t.name)
		t = a
	var sure := E.has_effect(sk, "sure_hit")
	if not sure:
		if a.fx.has("blind") and rng.rand(256) < 160:
			_msg("%s can't see and misses!" % a.name)
			return 0
		if t.fx.has("evasion") and rng.rand(2) == 0:
			_msg("%s nimbly dodged!" % t.name)
			return 0
		for tr in _tr(t, "evasive"):
			if rng.rand(100) < int(tr.get("value", 10)):
				_msg("%s slips aside! (%s)" % [t.name, tr["name"]])
				return 0
	var acc := E.get_effect(sk, "accuracy")
	if not acc.is_empty() and rng.rand(100) >= int(acc.get("value", 60)):
		_msg("It missed!")
		a.charged = false
		return 0
	# A move's strength scales the damage, not the attack stat: a 3/4-strength hit always does
	# about 3/4 of a normal hit, even against tough defenses.
	var at: int = a.b_atk
	if E.has_effect(sk, "use_def"):
		at = a.b_def
	elif E.has_effect(sk, "use_agl"):
		at = a.b_agl
	var df: int = t.b_def
	var keen := E.get_effect(sk, "keen_edge")
	var pierce := E.get_effect(sk, "pierce")
	if not pierce.is_empty():
		df = df * (100 - int(pierce.get("value", 50))) / 100
	var dmg := 0
	var com := E.get_effect(sk, "crit_or_miss")
	if not com.is_empty():
		if rng.rand(100) < int(com.get("value", 50)):
			_msg("A critical hit!")
			dmg = F.crit_damage(at, rng)
		else:
			_msg("It missed!")
			return 0
	elif not sure and rng.chance256(F.dodge_chance(t.b_agl)):
		_msg("%s dodged the attack!" % t.name)
		return 0
	elif F.crit_roll(a.crit_type, rng) or _keen_roll(a) \
			or (not keen.is_empty() and rng.rand(100) < int(keen.get("value", 25))):
		_msg("A critical hit!")
		dmg = F.crit_damage(at, rng)
	else:
		dmg = F.normal_damage(at, df, rng)
		if a.charged:
			dmg = F.charged_damage(dmg, rng)
	a.charged = false
	if dmg > 0 and at_num != at_den:
		dmg = maxi(1, dmg * at_num / at_den)
	if not sk.is_empty():
		dmg = _apply_move_modifiers(a, t, sk, dmg)
	dmg = dmg * scale_pct / 100
	dmg = _trait_out(a, t, "physical", dmg)
	dmg = _trait_in(t, "physical", String(sk.get("element", "none")), dmg)
	if t.guard == "defend":
		dmg /= 2
	dmg = F.slot_scale(dmg, a.side, a.slot)
	var dealt := _damage(t, dmg, a, "physical")
	if dealt > 0:
		_after_physical(a, t, dealt)
	return dealt

func _apply_move_modifiers(a, t, sk: Dictionary, dmg: int) -> int:
	var el: String = sk.get("element", "none")
	if el != "none" and sk.get("type", "") == "physical":
		dmg = F.resist_scale(dmg, 3, t.res(el))
	var sl := E.get_effect(sk, "slayer")
	if not sl.is_empty() and t.family == String(sl.get("value", "")):
		dmg = dmg * 3 / 2
	var pa := E.get_effect(sk, "per_ally")
	if not pa.is_empty():
		var n := 0
		for m in living(a.side):
			if m != a and m.family == a.family:
				n += 1
		if n > 0:
			_msg("The pack closes in! (+%d)" % n)
			dmg = dmg * (100 + n * int(pa.get("value", 25))) / 100
	var vs := E.get_effect(sk, "vs_sleep")
	if not vs.is_empty() and t.sleep_turns > 0:
		_msg("It feeds on %s's dreams!" % t.name)
		dmg = dmg * (100 + int(vs.get("value", 100))) / 100
	var es := E.get_effect(sk, "escalate")
	if not es.is_empty():
		var st := mini(3, int(a.tflags.get("streak", 0)))
		if st > 0:
			_msg("The power builds! (x%d)" % (st + 1))
			dmg = dmg * (100 + st * int(es.get("value", 35))) / 100
	if a.tflags.has("overload"):
		var ov := E.get_effect(sk, "overload")
		dmg = dmg * (100 + int(a.tflags["overload"]) * int(ov.get("value", 20)) / 10) / 100
	if a.tflags.has("channeled"):
		_msg("The gathered power is unleashed!")
		dmg = dmg * (100 + int(a.tflags["channeled"])) / 100
	if E.has_effect(sk, "psychic"):
		dmg = dmg * clampi(a.intel * 100 / maxi(1, t.intel), 50, 200) / 100
	var vt := E.get_effect(sk, "vitality")
	if not vt.is_empty() and a.max_hp > 0:
		var lo := int(vt.get("value", 40))
		dmg = dmg * (lo + (100 - lo) * a.hp / a.max_hp) / 100
	var wl := E.get_effect(sk, "wild")
	if not wl.is_empty():
		var hi := maxi(31, int(wl.get("value", 250)))
		var r: int = 30 + rng.rand(hi - 29)
		if r >= 180:
			_msg("The magic surges wildly!")
		elif r <= 60:
			_msg("The magic sputters...")
		dmg = dmg * r / 100
	var wt := E.get_effect(sk, "weight")
	if not wt.is_empty():
		# half steps: a large-for-its-kind monster counts half a size bigger
		var half := (body_size(a) * 2 + int(a.build)) - (body_size(t) * 2 + int(t.build))
		if half != 0:
			_msg("%s's bulk %s!" % [a.name, "crushes down" if half > 0 else "barely counts"])
			dmg = maxi(1, dmg * (200 + half * int(wt.get("value", 30))) / 200)
	var ex := E.get_effect(sk, "execute")
	if not ex.is_empty() and t.max_hp > 0:
		dmg = dmg * (100 + int(ex.get("value", 100)) * (t.max_hp - t.hp) / t.max_hp) / 100
	var de := E.get_effect(sk, "desperation")
	if not de.is_empty() and a.max_hp > 0:
		dmg = dmg * (100 + int(de.get("value", 100)) * (a.max_hp - a.hp) / a.max_hp) / 100
	var va := E.get_effect(sk, "vs_ailing")
	if not va.is_empty() and is_ailing(t):
		_msg("It strikes where %s is weak!" % t.name)
		dmg = dmg * (100 + int(va.get("value", 60))) / 100
	var rv := E.get_effect(sk, "revenge")
	if not rv.is_empty() and int(a.tflags.get("hurt_turn", -1)) == turn:
		_msg("%s strikes back in fury!" % a.name)
		dmg = dmg * (100 + int(rv.get("value", 100))) / 100
	if E.has_effect(sk, "punish_buffs") and _is_buffed(t):
		_msg("It shatters %s's defenses!" % t.name)
		dmg *= 2
		_strip_buffs(t)
	if synergy[a.side]:
		synergy[a.side] = false
		_msg("Synergy boost!")
		dmg = dmg * 3 / 2
	return dmg

## 0 small, 1 medium, 2 large (from the species).
func body_size(b) -> int:
	var sp: Dictionary = db.species.get(b.species_id, {})
	return ["small", "medium", "large"].find(String(sp.get("size", "medium"))) if sp else 1

func is_ailing(t) -> bool:
	if t.sleep_turns > 0 or t.confused or t.poison > 0:
		return true
	for k in E.AILMENTS:
		if t.fx.has(k):
			return true
	return false

func _is_buffed(t) -> bool:
	return t.b_atk > t.atk or t.b_def > t.def or t.b_agl > t.agl or t.charged \
		or t.fx.has("reflect_magic") or t.fx.has("reflect_breath") or t.fx.has("reflect_phys") \
		or t.fx.has("invincible") or t.guard == "defend" or t.fx.has("haste") or t.fx.has("barrier_hp") \
		or t.fx.has("regen") or t.fx.has("reraise")

func _strip_buffs(t) -> void:
	t.b_atk = mini(t.b_atk, t.atk)
	t.b_def = mini(t.b_def, t.def)
	t.b_agl = mini(t.b_agl, t.agl)
	t.charged = false
	for k in ["reflect_magic", "reflect_breath", "reflect_phys", "invincible", "evasion", "regen_guard",
			"mana_shield", "resist_magic", "resist_breath", "echo", "haste", "barrier_hp", "regen", "focus",
			"spikes", "reraise"]:
		t.fx.erase(k)

## Apply damage with shields and on-damage passives. Returns damage dealt.
func _damage(t, dmg: int, source = null, kind: String = "") -> int:
	if t.fx.has("invincible"):
		_msg("%s is unharmed!" % t.name)
		return 0
	if t.fx.has("expose") and kind != "" and kind != "fatal":
		dmg = dmg * (100 + int(t.fx.get("expose_pct", 30))) / 100
	if t.fx.has("barrier_hp") and dmg > 0 and kind != "fatal" and not _ignore_shields:
		var soak := mini(int(t.fx["barrier_hp"]), dmg)
		dmg -= soak
		t.fx["barrier_hp"] = int(t.fx["barrier_hp"]) - soak
		if int(t.fx["barrier_hp"]) <= 0:
			t.fx.erase("barrier_hp")
			_msg("%s's barrier takes %d and shatters!" % [t.name, soak])
		else:
			_msg("%s's barrier absorbs %d." % [t.name, soak])
		if dmg <= 0:
			return 0
	if t.fx.has("mana_shield") and dmg > 0 and t.mp > 0 and not _ignore_shields:
		var absorbed := mini(t.mp, dmg)
		t.mp -= absorbed
		dmg -= absorbed
		_msg("%s's mana shield absorbs %d!" % [t.name, absorbed])
		_mp(t)
	if dmg >= t.hp and t.hp > 1 and not t.tflags.has("undying") and kind != "fatal":
		for tr in _tr(t, "undying"):
			t.tflags["undying"] = true
			dmg = t.hp - 1
			_msg("%s refuses to fall! (%s)" % [t.name, tr["name"]])
			break
	var dealt: int = t.take_damage(dmg)
	if dealt <= 0:
		_msg("%s takes no damage." % t.name)
		return 0
	events.append({"t": "hit", "side": t.side, "slot": t.slot})
	t.tflags["hurt_turn"] = turn
	_msg("%s takes %d damage." % [t.name, dealt])
	if t.alive() and kind == "physical" and t.fx.has("regen_guard"):
		var h: int = t.heal(dealt / 2)
		if h > 0:
			_msg("RegenGuard restores %d HP to %s." % [h, t.name])
	if t.alive() and t.fx.has("second_wind") and t.hp * 10 < t.max_hp:
		t.fx.erase("second_wind")
		t.heal(t.max_hp / 4)
		_msg("%s catches a second wind!" % t.name)
	_hp(t)
	if not t.alive():
		_faint(t, source)
	return dealt

func _faint(t, source) -> void:
	if t.fx.has("reraise"):
		var pct := int(t.fx["reraise"])
		t.fx.erase("reraise")
		t.hp = maxi(1, t.max_hp * pct / 100)
		_msg("%s falls... and rises again!" % t.name)
		events.append({"t": "revive", "side": t.side, "slot": t.slot})
		_hp(t)
		return
	_msg("%s is defeated!" % t.name)
	events.append({"t": "faint", "side": t.side, "slot": t.slot})
	var cursed: bool = t.fx.has("final_curse")
	t.fx.clear()
	for f in living(1 - t.side):
		for tr in _tr(f, "feast"):
			_msg("%s's %s: the party feeds!" % [f.name, tr["name"]])
			for m in living(f.side):
				m.heal(maxi(1, m.max_hp * int(tr.get("value", 10)) / 100))
				_hp(m)
	if source != null and source != t and source.alive() and source.side != t.side:
		for tr in _tr(source, "on_kill"):
			_msg("%s grows stronger! (%s)" % [source.name, tr["name"]])
			for eid in tr.get("list", []):
				_apply_target_effect(source, source, {"id": eid}, {})
	if cursed and source != null and source != t and source.alive():
		var pick: String = rng.pick(["debuff_def", "seal_magic", "debuff_agl"])
		_msg("%s's final curse strikes %s!" % [t.name, source.name])
		_apply_target_effect(t, source, {"id": pick, "value": 4, "chance": 100}, {})

# --- Moves --------------------------------------------------------------------------------

func use_move(b, sk: Dictionary, targets: Array, free: bool = false) -> void:
	var cost := 0 if free else int(sk.get("mp", 0))
	var type: String = sk.get("type", "magic")
	if cost > b.mp:
		_msg("%s tried %s, but lacks MP!" % [b.name, sk["name"]])
		return
	if not AI.usable_in_battle(sk):
		_msg("%s tried %s, but it does nothing here." % [b.name, sk["name"]])
		return
	if type == "magic" and (b.fx.has("seal_magic") or field.has("fog")):
		_msg("%s tries %s, but the magic is sealed!" % [b.name, sk["name"]])
		return
	if type == "breath" and b.fx.has("seal_breath"):
		_msg("%s tries %s, but can't breathe it out!" % [b.name, sk["name"]])
		return
	if field.has("gravity") and (sk.get("element", "") == "wind" or sk.get("airborne", false)):
		_msg("Gravity pins %s down. %s fails!" % [b.name, sk["name"]])
		return
	var ch := E.get_effect(sk, "channel")
	if not ch.is_empty():
		if String(b.fx.get("channel", "")) != String(sk.get("id", "")):
			b.fx["channel"] = String(sk.get("id", ""))
			_msg("%s gathers power for %s..." % [b.name, sk["name"]])
			return
		b.fx.erase("channel")
		b.tflags["channeled"] = int(ch.get("value", 150))
	var sid := String(sk.get("id", ""))
	b.tflags["streak"] = int(b.tflags.get("streak", 0)) + 1 if String(b.tflags.get("last_move", "")) == sid else 0
	b.tflags["last_move"] = sid
	b.mp -= cost
	if E.has_effect(sk, "overload") and b.mp > 0:
		b.tflags["overload"] = b.mp
		_msg("%s pours in every drop of mana! (%d MP)" % [b.name, b.mp])
		b.mp = 0
	if cost > 0 or b.tflags.has("overload"):
		_mp(b)
	_msg("%s %s %s!" % [b.name, "breathes" if type == "breath" else "uses", sk["name"]])
	var live_targets: Array = targets.filter(func(t): return t != null)
	if sk.get("anim", "") != "":
		var spots := []
		for t in live_targets:
			if t.alive() or E.has_effect(sk, "revive"):
				spots.append([t.side, t.slot])
		if not spots.is_empty():
			events.append({"t": "anim", "id": sk["anim"], "targets": spots})

	# Effects on the user / the whole battle happen once.
	for e in sk.get("effects", []):
		var scope: String = E.info(e.get("id", "")).get("scope", "")
		if scope == "self":
			if not _apply_self_effect(b, sk, e):
				return   # e.g. random_move replaced this move
		elif scope == "field":
			_apply_field_effect(b, e)
	if not b.alive():
		return

	_ignore_shields = E.has_effect(sk, "unblockable")
	var repeats := 1
	if type == "magic" and b.fx.has("echo") and E.deals_damage(sk):
		b.fx.erase("echo")
		repeats = 2
	var focused: bool = b.fx.has("focus") and type in ["magic", "breath"] and E.deals_damage(sk)
	if focused:
		_msg("%s's focus sharpens the %s!" % [b.name, "spell" if type == "magic" else "breath"])
	for rep in repeats:
		if rep == 1:
			_msg("%s's spell echoes!" % b.name)
		_move_on_targets(b, sk, live_targets, 50 if rep == 1 else 100)
	if focused:
		b.fx.erase("focus")
	b.tflags.erase("overload")
	b.tflags.erase("channeled")
	_ignore_shields = false

func _move_on_targets(b, sk: Dictionary, targets: Array, scale_pct: int) -> void:
	var damaging := E.deals_damage(sk)
	var type: String = sk.get("type", "magic")
	var decay := E.get_effect(sk, "decay")
	var scale := scale_pct
	var list := targets
	var tgt_kind: String = sk.get("target", "")
	if tgt_kind == "random_enemies":
		list = []
		for i in maxi(1, int(sk.get("hits", 4))):
			list.append(null)   # picked per hit
	for raw in list:
		var t = raw
		if t == null:
			t = rng.pick(living(1 - b.side))
			if t == null:
				break
		if not t.alive() and not E.has_effect(sk, "revive"):
			if damaging and tgt_kind == "one_enemy":
				t = _retarget(b, [], 1 - b.side)
				if t == null:
					break
			else:
				continue
		var dealt := 0
		if damaging:
			if type == "physical":
				var hits := 1 if tgt_kind == "random_enemies" else maxi(1, int(sk.get("hits", 1)))
				var m: Array = sk.get("mult", [1, 1])
				for h in hits:
					if not t.alive():
						if tgt_kind == "one_enemy":
							t = _retarget(b, [], 1 - b.side)
						if t == null or not t.alive():
							break
					dealt += _attack(b, t, int(m[0]), maxi(1, int(m[1])), sk, scale)
			else:
				var tt = _redirect(b, t) if tgt_kind == "one_enemy" else t
				var dl := E.get_effect(sk, "delayed")
				if not dl.is_empty():
					pending.append({"n": maxi(1, int(dl.get("value", 2))), "b": b, "t": tt, "sk": sk, "scale": scale})
					_msg("%s's %s is on its way to %s..." % [b.name, sk["name"], tt.name])
					continue
				if not _ignore_shields:
					tt = _reflect_spell(b, tt, type)
				b.tflags.erase("spill")
				dealt = _spell_damage(b, tt, sk, scale)
				t = tt
				var spill := int(b.tflags.get("spill", 0))
				b.tflags.erase("spill")
				if spill > 0:
					var other = null
					for f in living(1 - b.side):
						if f != t:
							other = f
							break
					if other != null:
						_msg("The excess spills onto %s!" % other.name)
						_damage(other, spill, b, type)
			if dealt > 0:
				_hit_riders(b, t, sk, dealt)
		if t == null:
			break
		for e in sk.get("effects", []):
			var eid: String = e.get("id", "")
			if E.info(eid).get("scope", "") == "target":
				if t.alive() or eid == "revive":
					_apply_target_effect(b, t, e, sk)
			elif eid == "stun_if_faster" and t.alive() and dealt > 0:
				if b.b_agl > t.b_agl and rng.rand(100) < int(e.get("chance", 70)):
					t.fx["stun"] = 1
					_msg("%s is stunned!" % t.name)
		if not decay.is_empty():
			scale = scale * int(decay.get("value", 70)) / 100
		if not b.alive() or over:
			break

func _reflect_spell(b, t, type: String):
	if t == b or t.side == b.side:
		return t
	if type == "magic" and t.fx.has("reflect_magic"):
		_msg("%s's wall reflects the spell!" % t.name)
		return b
	if type == "breath" and t.fx.has("reflect_breath"):
		_msg("%s's wind turns the breath back!" % t.name)
		return b
	return t

func _spell_damage(b, t, sk: Dictionary, scale_pct: int) -> int:
	var d := 0
	var fixed := E.get_effect(sk, "fixed_level")
	var pct := E.get_effect(sk, "hp_percent")
	if not fixed.is_empty():
		d = b.level * int(fixed.get("value", 3))
	elif not pct.is_empty():
		d = maxi(1, t.hp * int(pct.get("value", 10)) / 100)
	else:
		var power: Array = sk.get("power" if b.side == 0 else "enemy_power", sk.get("power", [0, 0]))
		d = F.skill_roll(int(power[0]), int(power[1]), rng)
		d = F.power_scale(d, _power_stat(b, sk))
		var el: String = sk.get("element", "none")
		var pure := E.has_effect(sk, "pure")
		for tr in (_tr(t, "absorb") if not pure else []):
			if el != "none" and String(tr.get("type", "")) == el:
				var h: int = t.heal(maxi(1, d / 2))
				_msg("%s absorbs the %s! (%s) +%d HP" % [t.name, el, tr["name"], h])
				_hp(t)
				return 0
		d = F.resist_scale(d, E.dmg_table_type(sk), t.res(el) if el != "none" and not pure else 0)
		if not _ignore_shields:
			if sk.get("type", "") == "magic" and t.fx.has("resist_magic"):
				d /= 2
			if sk.get("type", "") == "breath" and t.fx.has("resist_breath"):
				d /= 2
		if el != "none" and t.fx.has("imbue") and String(t.fx.get("imbue_el", "")) != el:
			var rn := E.reaction_name(el, String(t.fx["imbue_el"]))
			var rpct := 100 if rn == "Melt" else 60
			_msg("%s! (+%d%%)" % [rn, rpct])
			d = d * (100 + rpct) / 100
			t.fx.erase("imbue")
			t.fx.erase("imbue_el")
			if rn == "Shatter" and rng.rand(100) < 35:
				t.fx["stun"] = 1
				_msg("%s is frozen stiff!" % t.name)
		if weather_el != "" and el != "none":
			if el == weather_el:
				d = d * 3 / 2
			elif String(E.OPPOSITE.get(weather_el, "")) == el:
				d = d * 7 / 10
		d = _apply_move_modifiers(b, t, sk, d)
		if b.fx.has("focus"):
			d = d * 3 / 2
		d = _trait_out(b, t, String(sk.get("type", "magic")), d)
		d = _trait_in(t, String(sk.get("type", "magic")), el, d)
	d = d * scale_pct / 100
	if t.guard == "defend":
		d /= 2
	if d <= 0:
		_msg("%s is unaffected!" % t.name)
		return 0
	if E.has_effect(sk, "overflow") and d > t.hp:
		b.tflags["spill"] = d - t.hp
	return _damage(t, d, b, sk.get("type", ""))

func _num(e: Dictionary, fallback: int) -> int:
	var v = e.get("value", fallback)
	return int(v) if typeof(v) != TYPE_STRING else fallback

func _hit_riders(b, t, sk: Dictionary, dealt: int) -> void:
	for e in sk.get("effects", []):
		var v := _num(e, 0)
		match e.get("id", ""):
			"imbue":
				var iel := String(sk.get("element", "none"))
				if iel != "none" and t.alive():
					t.fx["imbue"] = 4
					t.fx["imbue_el"] = iel
					_msg("%s is charged with %s." % [t.name, iel])
			"drain_hp":
				var h: int = b.heal(mini(200, maxi(1, dealt * v / 100)))
				if h > 0:
					_msg("%s drains %d HP." % [b.name, h])
					_hp(b)
			"steal_mp_hit":
				var stolen := mini(t.mp, maxi(1, dealt * v / 100))
				if stolen > 0:
					t.mp -= stolen
					b.mp = mini(b.max_mp, b.mp + stolen)
					_msg("%s steals %d MP!" % [b.name, stolen])
					_mp(t)
					_mp(b)
			"party_heal":
				var mates := living(b.side)
				if not mates.is_empty():
					var each := maxi(1, dealt * v / 100 / mates.size())
					for m in mates:
						m.heal(each)
						_hp(m)
					_msg("The party heals %d HP each!" % each)
			"recoil":
				if b.alive():
					_msg("%s is hurt by the recoil." % b.name)
					_damage(b, maxi(1, dealt * v / 100), null, "")

func _apply_self_effect(b, sk: Dictionary, e: Dictionary) -> bool:
	var v := _num(e, 1)
	match e.get("id", ""):
		"slip_away":
			b.fx["evasion"] = maxi(int(b.fx.get("evasion", 0)), maxi(1, v))
			_msg("%s slips half out of the world!" % b.name)
		"hp_cost":
			var cost := maxi(1, b.max_hp * maxi(1, v) / 100)
			_msg("%s pays in blood!" % b.name)
			_damage(b, mini(cost, maxi(0, b.hp - 1)), null, "")
		"guardian":
			b.fx["guardian"] = v + 1
			_msg("%s stands guard over the party!" % b.name)
		"taunt":
			b.fx["taunt"] = v + 1
			_msg("%s draws the enemy's attention!" % b.name)
		"sacrifice_nuke":
			_msg("%s gives everything in a final blast!" % b.name)
			var power := maxi(b.max_hp * 2, b.b_atk * 2)
			b.take_damage(b.hp)
			_hp(b)
			_faint(b, null)
			for f in living(1 - b.side):
				_damage(f, F.resist_scale(power, 1, f.res("blast")), null, "")
		"sacrifice_revive":
			_msg("%s offers its life for its friends!" % b.name)
			b.take_damage(b.hp)
			_hp(b)
			_faint(b, null)
			for m in side_list(b.side):
				if m != b:
					if not m.alive():
						m.reset_battle_stats()
						events.append({"t": "revive", "side": m.side, "slot": m.slot})
					m.hp = m.max_hp
					_hp(m)
			_msg("The party is restored!")
		"sacrifice_heal":
			_msg("%s pours out its life force!" % b.name)
			b.take_damage(b.hp)
			_hp(b)
			_faint(b, null)
			for m in living(b.side):
				m.hp = m.max_hp
				_hp(m)
		"random_move":
			var pool := []
			for sid in db.skills:
				var other: Dictionary = db.skills[sid]
				if sid != sk["id"] and AI.usable_in_battle(other) and not E.has_effect(other, "random_move") \
						and not E.has_effect(other, "sacrifice_nuke") and not E.has_effect(other, "sacrifice_revive") \
						and not E.has_effect(other, "sacrifice_heal"):
					pool.append(sid)
			if not pool.is_empty():
				var pick: Dictionary = db.skills[rng.pick(pool)]
				_msg("...and it becomes %s!" % pick["name"])
				use_move(b, pick, targets_for(b, pick), true)
			return false
		"summon":
			var down := fallen(b.side)
			if not down.is_empty() and rng.rand(100) < int(e.get("chance", 50)):
				var m = down[0]
				m.reset_battle_stats()
				m.hp = m.max_hp / 2
				events.append({"t": "revive", "side": m.side, "slot": m.slot})
				_hp(m)
				_msg("%s answers the call!" % m.name)
			else:
				_msg("But no one came!")
	return true

func _apply_field_effect(b, e: Dictionary) -> void:
	var v := _num(e, 3)
	match e.get("id", ""):
		"gravity":
			field["gravity"] = v
			_msg("Gravity grows heavy!")
		"fog":
			field["fog"] = v
			_msg("A thick fog rolls in. Magic is sealed!")
		"weather":
			var el := String(e.get("value", "fire"))
			field["weather"] = 5
			weather_el = el
			var words := {"fire": "The sun blazes down", "ice": "Snow begins to fall", "bolt": "Storm clouds gather",
				"wind": "The wind howls", "earth": "The ground rumbles", "light": "A holy light shines", "blast": "The air crackles"}
			_msg("%s! (%s +50%%)" % [words.get(el, "The weather shifts"), el])
		"synergy":
			synergy[b.side] = true
			_msg("%s's side is in sync!" % b.name)
		"void":
			field.clear()
			synergy = [false, false]
			for m in living(0) + living(1):
				_strip_buffs(m)
			_msg("A void wave washes every effect away!")

func _apply_target_effect(b, t, e: Dictionary, sk: Dictionary) -> void:
	var id: String = e.get("id", "")
	var d := E.info(id)
	var raw = e.get("value", d.get("def_value", 0))
	var v := int(raw) if typeof(raw) != TYPE_STRING else 0
	# Traits that ward off ailments.
	if d.get("group", "") == "Status" and t.side != b.side:
		for tr in _tr(t, "ward"):
			var lst: Array = tr.get("list", ["all"])
			if ("all" in lst or id in lst) and rng.rand(100) < int(tr.get("value", 100)):
				_msg("%s shrugs it off! (%s)" % [t.name, tr["name"]])
				return
	# Hostile ailments roll against resistance.
	if d.get("group", "") in ["Status", "Debuff"] and d.get("chance", false):
		var res_key: String = d.get("res", "")
		var res: int = t.res(res_key) if res_key != "" else 0
		if not E.status_roll(int(e.get("chance", 100)), res, rng):
			_msg("%s resisted!" % t.name)
			return
	match id:
		"sleep":
			if t.sleep_turns == 0:
				t.sleep_turns = 1
				_msg("%s fell asleep!" % t.name)
		"confuse":
			t.confused = true
			_msg("%s became confused!" % t.name)
		"poison", "deadly_poison":
			var lvl := 2 if id == "deadly_poison" else 1
			if t.poison < lvl:
				t.poison = lvl
				_msg("%s was %s!" % [t.name, "badly poisoned" if lvl == 2 else "poisoned"])
		"paralyze":
			t.fx["paralyze"] = 1
			_msg("%s is paralyzed!" % t.name)
		"stun":
			t.fx["stun"] = 1
			_msg("%s is stunned!" % t.name)
		"doom":
			if not t.fx.has("doom"):
				t.fx["doom"] = maxi(1, v)
				_msg("A sentence of doom hangs over %s! (%d)" % [t.name, t.fx["doom"]])
		"blind", "seal_magic", "seal_breath", "curse", "mana_leak":
			t.fx[id] = maxi(1, v) + 1
			var words := {"blind": "is blinded", "seal_magic": "can't cast magic", "seal_breath": "can't use breath",
				"curse": "is cursed", "mana_leak": "is leaking mana"}
			_msg("%s %s!" % [t.name, words[id]])
		"random_status":
			var pick: String = rng.pick(["sleep", "confuse", "poison", "paralyze", "blind", "curse"])
			_apply_target_effect(b, t, {"id": pick, "value": 4, "chance": 100}, sk)
		"burn":
			t.fx["burn"] = 4
			t.fx["burn_pct"] = maxi(1, v)
			_msg("%s is burning!" % t.name)
		"seed":
			t.fx["seed"] = 6
			t.fx["seed_pct"] = maxi(1, v)
			t.fx["seed_by"] = b
			_msg("A seed takes root in %s!" % t.name)
		"drowsy":
			if t.sleep_turns == 0 and not t.fx.has("drowsy"):
				t.fx["drowsy"] = 1
				_msg("%s grows drowsy..." % t.name)
		"heal_block":
			t.fx["heal_block"] = maxi(1, v) + 1
			_msg("%s's wounds won't close!" % t.name)
		"slow":
			t.fx["slow"] = maxi(1, v) + 1
			t.fx.erase("haste")
			_msg("%s slows down!" % t.name)
		"expose":
			t.fx["expose"] = 4
			t.fx["expose_pct"] = maxi(int(t.fx.get("expose_pct", 0)) if t.fx.has("expose") else 0, maxi(1, v))
			_msg("%s is exposed!" % t.name)
		"provoke":
			t.fx["provoke"] = maxi(1, v) + 1
			t.fx["provoke_by"] = b
			_msg("%s is provoked!" % t.name)
		"pilfer":
			var took := false
			if t.b_atk > t.atk:
				b.b_atk = mini(b.b_atk + t.b_atk - t.atk, b.atk * 2)
				t.b_atk = t.atk
				took = true
			if t.b_def > t.def:
				b.b_def = mini(b.b_def + t.b_def - t.def, b.def * 2)
				t.b_def = t.def
				took = true
			if t.b_agl > t.agl:
				b.b_agl = mini(b.b_agl + t.b_agl - t.agl, b.agl * 2)
				t.b_agl = t.agl
				took = true
			_msg(("%s steals %s's power!" % [b.name, t.name]) if took else ("%s has nothing to steal." % t.name))
		"heal_pct":
			var hp_: int = t.heal(maxi(1, t.max_hp * maxi(1, v) / 100))
			_msg("%s recovers %d HP." % [t.name, hp_])
			_hp(t)
		"regen":
			t.fx["regen"] = 5
			t.fx["regen_pct"] = maxi(1, v)
			_msg("%s begins to regenerate." % t.name)
		"transfuse":
			if t == b:
				return
			var give: int = mini(b.hp - 1, maxi(1, b.hp * maxi(1, v) / 100))
			if give <= 0:
				return
			var got: int = t.heal(give * 3 / 2)
			b.hp -= give
			_msg("%s pours %d HP into %s (+%d)!" % [b.name, give, t.name, got])
			_hp(b)
			_hp(t)
		"barrier":
			t.fx["barrier_hp"] = maxi(int(t.fx.get("barrier_hp", 0)), maxi(1, t.max_hp * maxi(1, v) / 100))
			_msg("A barrier surrounds %s!" % t.name)
		"reraise":
			t.fx["reraise"] = maxi(1, v)
			_msg("A spark of life guards %s!" % t.name)
		"haste":
			t.fx["haste"] = maxi(1, v) + 1
			t.fx.erase("slow")
			_msg("%s speeds up!" % t.name)
		"focus":
			t.fx["focus"] = 1
			_msg("%s focuses its mind!" % t.name)
		"buff_all":
			t.b_atk = mini(t.b_atk + t.atk / 3, t.atk * 2)
			t.b_def = F.def_up(t.b_def, t.def, t.side == 0)
			t.b_agl = F.agl_up(t.b_agl, t.agl)
			_msg("%s is empowered all over!" % t.name)
		"spikes":
			t.fx["spikes"] = 4
			t.fx["spikes_pct"] = maxi(1, v)
			_msg("Spikes bristle from %s!" % t.name)
		"instant_death":
			_msg("%s is struck down!" % t.name)
			_damage(t, t.hp, b, "fatal")
		"heal":
			var power: Array = sk.get("power" if b.side == 0 else "enemy_power", sk.get("power", [20, 5]))
			var h: int = t.heal(F.heal_scale(F.skill_roll(int(power[0]), int(power[1]), rng), b.intel))
			_msg("%s recovers %d HP." % [t.name, h])
			_hp(t)
		"heal_full":
			var h2: int = t.heal(t.max_hp)
			_msg("%s recovers %d HP." % [t.name, h2])
			_hp(t)
		"revive":
			if t.alive():
				return
			if rng.rand(100) >= int(e.get("chance", 100)):
				_msg("%s didn't wake..." % t.name)
				return
			t.reset_battle_stats()
			t.hp = maxi(1, t.max_hp * maxi(1, v) / 100)
			events.append({"t": "revive", "side": t.side, "slot": t.slot})
			_msg("%s is revived!" % t.name)
			_hp(t)
		"cure":
			if _cure(t, String(raw)):
				_msg("%s is cured!" % t.name)
		"cure_all":
			var any := false
			for s in E.AILMENTS:
				any = _cure(t, s) or any
			if any:
				_msg("%s is cured of all ailments!" % t.name)
		"mp_restore":
			t.mp = mini(t.max_mp, t.mp + v)
			_msg("%s's MP is restored." % t.name)
			_mp(t)
		"mp_gift":
			var cost: int = maxi(1, b.hp * v / 100)
			if b.hp > cost:
				b.hp -= cost
				var gift: int = maxi(1, t.max_mp / 5)
				t.mp = mini(t.max_mp, t.mp + gift)
				_msg("%s gives %d HP to restore %d MP!" % [b.name, cost, gift])
				_hp(b)
				_mp(t)
		"equalize_hp":
			var mates := living(t.side)
			if mates.is_empty() or t != mates[0]:
				return   # all_allies reaches each ally; share only once
			var total := 0
			for m in mates:
				total += m.hp
			var avg: int = total / mates.size()
			for m in mates:
				m.hp = mini(m.max_hp, avg)
				_hp(m)
			_msg("Life force is shared: %d HP each." % avg)
		"buff_atk":
			t.b_atk = mini(t.b_atk + t.atk / 2, t.atk * 2)
			_msg("%s's attack rose!" % t.name)
		"buff_def":
			t.b_def = F.def_up(t.b_def, t.def, t.side == 0)
			_msg("%s's defense rose!" % t.name)
		"buff_agl":
			t.b_agl = F.agl_up(t.b_agl, t.agl)
			_msg("%s's agility rose!" % t.name)
		"counter":
			t.fx["counter"] = maxi(1, v) + 1
			_msg("%s braces to strike back!" % t.name)
		"evasion", "reflect_magic", "reflect_breath", "reflect_phys", "resist_magic", "resist_breath", \
				"regen_guard", "mana_shield":
			t.fx[id] = maxi(1, v) + 1
			var words2 := {"evasion": "moves like the wind", "reflect_magic": "is shielded from magic",
				"reflect_breath": "is shielded from breath", "reflect_phys": "is shielded by a mirror",
				"resist_magic": "resists magic", "resist_breath": "resists breath",
				"regen_guard": "gains RegenGuard", "mana_shield": "raises a mana shield"}
			_msg("%s %s!" % [t.name, words2[id]])
		"invincible":
			t.fx["invincible"] = 1
			_msg("%s turns to iron!" % t.name)
		"echo":
			t.fx["echo"] = 1
			_msg("%s's next spell will echo!" % t.name)
		"charge":
			t.charged = true
			_msg("%s is gathering power!" % t.name)
		"debuff_atk":
			t.b_atk = F.stat_down(t.b_atk)
			_msg("%s's attack fell!" % t.name)
		"debuff_def":
			t.b_def = F.stat_down(t.b_def)
			_msg("%s's defense fell!" % t.name)
		"debuff_agl":
			t.b_agl = F.stat_down(t.b_agl)
			_msg("%s's agility fell!" % t.name)
		"debuff_all":
			t.b_atk = F.stat_down(t.b_atk)
			t.b_def = F.stat_down(t.b_def)
			t.b_agl = F.stat_down(t.b_agl)
			_msg("%s is weakened all over!" % t.name)
		"dispel":
			_strip_buffs(t)
			_msg("%s's buffs vanished!" % t.name)
		"mp_drain", "mp_steal":
			var amt: int = mini(t.mp, v + rng.rand(maxi(1, v / 2)))
			t.mp -= amt
			_mp(t)
			if id == "mp_steal":
				b.mp = mini(b.max_mp, b.mp + amt)
				_mp(b)
				_msg("%s steals %d MP!" % [b.name, amt])
			else:
				_msg("%s loses %d MP!" % [t.name, amt])
		"steal_atk":
			var taken: int = t.b_atk - F.stat_down(t.b_atk)
			t.b_atk -= taken
			b.b_atk = mini(b.b_atk + taken, b.atk * 2)
			_msg("%s saps %s's strength!" % [b.name, t.name])
		"contagion":
			var moved := false
			if b.poison > 0 and t.poison == 0:
				t.poison = b.poison
				b.poison = 0
				moved = true
			for s in ["paralyze", "blind", "seal_magic", "seal_breath", "curse", "mana_leak"]:
				if b.fx.has(s):
					t.fx[s] = b.fx[s]
					b.fx.erase(s)
					moved = true
			if b.confused:
				b.confused = false
				t.confused = true
				moved = true
			_msg(("%s passes its ailments to %s!" % [b.name, t.name]) if moved else "There was nothing to pass on.")
		"copy_resists":
			b.resist = t.resist.duplicate()
			b.family = t.family
			_msg("%s mimics %s's resistances!" % [b.name, t.name])
		"cover":
			if t == b:
				return
			t.fx["covered"] = maxi(1, v) + 1
			t.fx["covered_by"] = b
			_msg("%s will protect %s!" % [b.name, t.name])

func _cure(t, status: String) -> bool:
	match status:
		"sleep":
			if t.sleep_turns > 0:
				t.sleep_turns = 0
				return true
		"confuse":
			if t.confused:
				t.confused = false
				return true
		"poison":
			if t.poison > 0:
				t.poison = 0
				return true
		_:
			if t.fx.has(status):
				t.fx.erase(status)
				return true
	return false

func _end_of_turn() -> void:
	for b in party + enemies:
		b.guard = ""
		if not b.alive():
			continue
		if b.poison > 0:
			_msg("%s is hurt by %s." % [b.name, "deadly poison" if b.poison == 2 else "poison"])
			_damage(b, F.poison_damage(b.max_hp, b.poison == 2, rng))
		if not b.alive():
			continue
		if b.fx.has("burn"):
			_msg("%s burns." % b.name)
			_damage(b, maxi(1, b.max_hp * int(b.fx.get("burn_pct", 8)) / 100))
			if not b.alive():
				continue
		if b.fx.has("seed"):
			var sd := mini(b.hp, maxi(1, b.max_hp * int(b.fx.get("seed_pct", 8)) / 100))
			var by = b.fx.get("seed_by")
			_msg("The seed saps %s." % b.name)
			var got := _damage(b, sd)
			if by != null and is_instance_valid(by) and by.alive() and got > 0:
				var hh: int = by.heal(got)
				if hh > 0:
					_msg("%s drinks %d HP." % [by.name, hh])
					_hp(by)
			if not b.alive():
				continue
		if b.fx.has("regen"):
			var rh: int = b.heal(maxi(1, b.max_hp * int(b.fx.get("regen_pct", 10)) / 100))
			if rh > 0:
				_msg("%s regenerates %d HP." % [b.name, rh])
				_hp(b)
		if b.fx.has("drowsy"):
			b.fx["drowsy"] = int(b.fx["drowsy"]) - 1
			if int(b.fx["drowsy"]) <= 0:
				b.fx.erase("drowsy")
				if b.sleep_turns == 0:
					b.sleep_turns = 1
					_msg("%s nods off to sleep." % b.name)
		if b.fx.has("doom"):
			b.fx["doom"] -= 1
			if b.fx["doom"] <= 0:
				b.fx.erase("doom")
				_msg("%s's sentence is carried out!" % b.name)
				_damage(b, b.hp, null, "fatal")
				if not b.alive():
					continue
			else:
				_msg("%s's doom draws near... (%d)" % [b.name, b.fx["doom"]])
		if b.sleep_turns > 0:
			for f in living(1 - b.side):
				for tr in _tr(f, "nightmare"):
					var nd := maxi(1, b.max_hp * int(tr.get("value", 5)) / 100)
					_msg("%s writhes in a nightmare! (%s)" % [b.name, tr["name"]])
					_damage(b, mini(nd, b.hp), null, "")
			if not b.alive():
				continue
		for tr in _tr(b, "regen"):
			var h: int = b.heal(maxi(1, b.max_hp * int(tr.get("value", 5)) / 100))
			if h > 0:
				_msg("%s recovers %d HP. (%s)" % [b.name, h, tr["name"]])
				_hp(b)
		for tr in _tr(b, "mp_regen"):
			var m := mini(b.max_mp - b.mp, maxi(1, b.max_mp * int(tr.get("value", 5)) / 100))
			if m > 0:
				b.mp += m
				_msg("%s recovers %d MP. (%s)" % [b.name, m, tr["name"]])
				_mp(b)
		for k in TIMED:
			if b.fx.has(k) and typeof(b.fx[k]) == TYPE_INT:
				b.fx[k] -= 1
				if b.fx[k] <= 0:
					b.fx.erase(k)
					if k == "covered":
						b.fx.erase("covered_by")
					if TIMED[k] != "" and b.alive():
						_msg(TIMED[k] % b.name)
	var still := []
	for p in pending:
		p["n"] -= 1
		if p["n"] > 0:
			still.append(p)
			continue
		var tt = p["t"]
		if tt == null or not tt.alive():
			tt = rng.pick(living(tt.side if tt != null else 1 - p["b"].side))
		if tt == null:
			continue
		_msg("%s's %s crashes down!" % [p["b"].name, p["sk"]["name"]])
		var dd: int = _spell_damage(p["b"], tt, p["sk"], int(p.get("scale", 100)))
		if dd > 0 and tt.alive():
			_hit_riders(p["b"], tt, p["sk"], dd)
		if over:
			break
	pending = still
	for k in field.keys():
		field[k] -= 1
		if field[k] <= 0:
			field.erase(k)
			_msg("The %s fades." % ({"gravity": "gravity", "fog": "fog", "weather": "weather"}.get(k, k)))
			if k == "weather":
				weather_el = ""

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
		var was: int = b.level
		var lv: Array = b.gain_exp(total, rng)
		if not lv.is_empty():
			_msg("%s grew to level %d!" % [b.name, b.level])
			_hp(b)
			for nid in b.learn_moves(db.species.get(b.species_id, {}), was, b.level):
				_msg("%s learned %s!" % [b.name, db.skills.get(nid, {}).get("name", nid)])
			for ch in b.upgrade_moves(db.skills):
				_msg("%s's %s grew into %s!" % [b.name, ch[0], ch[1]])
		P.train(b.personality, plan, b.level)
	_msg("Each monster earned %d EXP." % total)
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
	# Copy Resists and similar only last for the battle.
	for b in party + enemies:
		if b.has_meta("orig"):
			var o: Array = b.get_meta("orig")
			b.resist = o[0]
			b.family = o[1]
			b.remove_meta("orig")
	over = true
	result = r
	events.append({"t": "end", "result": r})

## The stat that powers a spell or breath: INT for magic, the average of ATK and INT for breath.
func _power_stat(b, sk: Dictionary) -> int:
	if sk.get("type", "") == "breath":
		return (b.b_atk + b.intel) / 2
	return b.intel

# --- Traits -------------------------------------------------------------------------------

## The battler's traits of one kind.
func _tr(b, kind: String) -> Array:
	var out := []
	for tr in b.traits:
		if String(tr.get("kind", "")) == kind:
			out.append(tr)
	return out

func _type_match(want: String, kind: String, el: String = "") -> bool:
	return want == "any" or want == kind or (el != "" and el != "none" and want == el)

func _start_traits() -> void:
	for b in party + enemies:
		if not b.alive():
			continue
		for tr in _tr(b, "rally"):
			_msg("%s's %s rouses its allies!" % [b.name, tr["name"]])
			for m in living(b.side):
				for eid in tr.get("list", []):
					_apply_target_effect(b, m, {"id": eid}, {})
		for tr in _tr(b, "opener"):
			_msg("%s's %s!" % [b.name, tr["name"]])
			for eid in tr.get("list", []):
				_apply_target_effect(b, b, {"id": eid}, {})
		for tr in _tr(b, "intimidate"):
			_msg("%s's %s unnerves its foes!" % [b.name, tr["name"]])
			for f in living(1 - b.side):
				for eid in tr.get("list", []):
					_apply_target_effect(b, f, {"id": eid, "chance": int(tr.get("value", 70))}, {})

func _keen_roll(a) -> bool:
	for tr in _tr(a, "keen"):
		if rng.rand(100) < int(tr.get("value", 10)):
			return true
	return false

## Outgoing damage from the attacker's traits.
func _trait_out(a, t, kind: String, dmg: int) -> int:
	for tr in a.traits:
		match String(tr.get("kind", "")):
			"berserk":
				if _type_match(String(tr.get("type", "any")), kind) and a.hp * 100 < a.max_hp * int(tr.get("below", 50)):
					dmg = dmg * (100 + int(tr.get("value", 25))) / 100
			"empower":
				if _type_match(String(tr.get("type", "any")), kind):
					dmg = dmg * (100 + int(tr.get("value", 15))) / 100
			"pack":
				var n := 0
				for m in living(a.side):
					if m != a and m.family == a.family:
						n += 1
				dmg = dmg * (100 + n * int(tr.get("value", 10))) / 100
			"slayer":
				if t.family == String(tr.get("type", "")):
					dmg = dmg * (100 + int(tr.get("value", 50))) / 100
	return dmg

## Incoming damage after the target's traits.
func _trait_in(t, kind: String, el: String, dmg: int) -> int:
	for tr in _tr(t, "hide"):
		if _type_match(String(tr.get("type", "any")), kind, el):
			dmg = dmg * (100 - int(tr.get("value", 15))) / 100
	return dmg

var _countering := false

## After a physical hit lands: thorns, venom, leech and counters.
func _after_physical(a, t, dealt: int) -> void:
	if a == t:
		return
	for tr in _tr(a, "leech"):
		var h: int = a.heal(maxi(1, dealt * int(tr.get("value", 20)) / 100))
		if h > 0:
			_msg("%s drinks %d HP. (%s)" % [a.name, h, tr["name"]])
			_hp(a)
	if a.side == t.side:
		return
	if t.fx.has("spikes") and a.alive():
		_msg("%s is cut by %s's spikes!" % [a.name, t.name])
		_damage(a, maxi(1, dealt * int(t.fx.get("spikes_pct", 35)) / 100), t, "")
	for tr in _tr(t, "thorns"):
		if a.alive():
			_msg("%s is cut by %s's %s!" % [a.name, t.name, tr["name"]])
			_damage(a, maxi(1, dealt * int(tr.get("value", 20)) / 100), t, "")
	for tr in _tr(t, "venom_touch"):
		if a.alive() and rng.rand(100) < int(tr.get("value", 30)):
			var st := String(tr.get("status", "poison"))
			_msg("%s's %s!" % [t.name, tr["name"]])
			_apply_target_effect(t, a, {"id": st, "chance": 100}, {})
	if _countering or not t.alive() or not a.alive():
		return
	var chance := 0
	for tr in _tr(t, "counter"):
		chance = maxi(chance, int(tr.get("value", 25)))
	if t.fx.has("counter"):
		chance = 100
	if chance > 0 and rng.rand(100) < chance:
		_countering = true
		_msg("%s strikes back!" % t.name)
		_attack(t, a, 1, 1, {})
		_countering = false

# --- Event helpers ------------------------------------------------------------------------

func _msg(text: String) -> void:
	events.append({"t": "msg", "text": text})

func _hp(b) -> void:
	events.append({"t": "hp", "side": b.side, "slot": b.slot, "hp": b.hp, "max": b.max_hp})

func _mp(b) -> void:
	events.append({"t": "mp", "side": b.side, "slot": b.slot, "mp": b.mp, "max": b.max_mp})
