## The effect library: every effect a move can carry. The battle engine implements them;
## the Move Creator lists them (grouped) with what their chance and value mean.
##
## A move:  {id, name, desc, type, element, target, mp, power:[base,spread], mult:[num,den],
##           hits, priority, airborne, anim, families:[...], effects:[{id, chance, value}]}
##   type    physical | magic | breath | support | special | passive | field
##   target  one_enemy | all_enemies | random_enemies | one_ally | all_allies | self | anyone | none
##   Damage happens when the move targets foes and is physical, or has power > 0.
##   power is a roll range (base + random 0..spread); physical moves scale ATK by mult.
extends RefCounted

const TYPES := ["physical", "magic", "breath", "support", "special", "passive", "field"]
const TARGETS := ["one_enemy", "all_enemies", "random_enemies", "one_ally", "all_allies", "self", "anyone", "none"]
const ELEMENTS := ["none", "fire", "ice", "bolt", "wind", "blast", "light", "earth"]
const FAMILIES := ["orc", "accursed", "gnoll", "wyrm", "naga", "golem", "arcane", "troll", "warg", "wyld", "roc",
	"myconid", "chimera", "deep", "fae", "ooze", "fiend", "celestial", "saurian", "void"]
## What players see. Ids stay the same so breeding, saves and moves keep working.
const FAMILY_NAMES := {"orc": "Horde", "troll": "Giant", "wyld": "Beast", "golem": "Construct",
	"myconid": "Verdant", "roc": "Sky", "deep": "Abyss"}
const MAX_TRAITS := 3

static func family_name(id: String) -> String:
	return FAMILY_NAMES.get(id, id.capitalize())

## scope: target = applied to each target · hit = changes/rides on the damage · self = on the user
##        field = whole battle · passive = always on for monsters that know the move
##        overworld = used outside battle
## value: what the number means ("" = unused). chance: whether a % roll applies.
const LIB := {
	# --- Status ailments (resisted by the target's matching resistance) ---
	"sleep": {"group": "Status", "label": "Sleep", "scope": "target", "chance": true, "value": "", "res": "sleep", "def_chance": 75},
	"confuse": {"group": "Status", "label": "Confuse", "scope": "target", "chance": true, "value": "", "res": "confuse", "def_chance": 70},
	"poison": {"group": "Status", "label": "Poison", "scope": "target", "chance": true, "value": "", "res": "poison", "def_chance": 80},
	"deadly_poison": {"group": "Status", "label": "Deadly poison", "scope": "target", "chance": true, "value": "", "res": "poison", "def_chance": 60},
	"paralyze": {"group": "Status", "label": "Paralyze", "scope": "target", "chance": true, "value": "", "res": "paralyze", "def_chance": 60},
	"blind": {"group": "Status", "label": "Blind (attacks miss)", "scope": "target", "chance": true, "value": "turns", "def_value": 4, "res": "surround", "def_chance": 70},
	"stun": {"group": "Status", "label": "Stun (lose a turn)", "scope": "target", "chance": true, "value": "", "res": "paralyze", "def_chance": 50},
	"seal_magic": {"group": "Status", "label": "Seal magic", "scope": "target", "chance": true, "value": "turns", "def_value": 5, "res": "seal", "def_chance": 75},
	"seal_breath": {"group": "Status", "label": "Seal breath", "scope": "target", "chance": true, "value": "turns", "def_value": 5, "res": "seal", "def_chance": 75},
	"curse": {"group": "Status", "label": "Curse (1/4 turns frozen)", "scope": "target", "chance": true, "value": "turns", "def_value": 6, "res": "curse", "def_chance": 60},
	"mana_leak": {"group": "Status", "label": "Mana leak (loses MP when acting)", "scope": "target", "chance": true, "value": "turns", "def_value": 5, "res": "seal", "def_chance": 100},
	"burn": {"group": "Status", "label": "Burn (loses % max HP each turn)", "scope": "target", "chance": true, "value": "% per turn", "def_value": 8, "res": "fire", "def_chance": 75},
	"drowsy": {"group": "Status", "label": "Drowsy (falls asleep next turn)", "scope": "target", "chance": true, "value": "", "res": "sleep", "def_chance": 85},
	"seed": {"group": "Status", "label": "Seed (drains % max HP to the user each turn)", "scope": "target", "chance": true, "value": "% per turn", "def_value": 8, "res": "poison", "def_chance": 85},
	"heal_block": {"group": "Status", "label": "Heal block (can't be healed)", "scope": "target", "chance": true, "value": "turns", "def_value": 4, "res": "curse", "def_chance": 75},
	"random_status": {"group": "Status", "label": "Random ailment", "scope": "target", "chance": true, "value": "", "res": "", "def_chance": 100},
	"doom": {"group": "Status", "label": "Doom (falls when the count runs out)", "scope": "target", "chance": true, "value": "turns", "def_value": 3, "res": "death", "def_chance": 50},
	"instant_death": {"group": "Status", "label": "Instant death", "scope": "target", "chance": true, "value": "", "res": "death", "def_chance": 40},
	# --- Cures & restoring ---
	"heal": {"group": "Restore", "label": "Heal HP (uses Power)", "scope": "target", "chance": false, "value": ""},
	"heal_full": {"group": "Restore", "label": "Heal to full", "scope": "target", "chance": false, "value": ""},
	"revive": {"group": "Restore", "label": "Revive (value = % HP)", "scope": "target", "chance": true, "value": "% HP", "def_value": 50, "def_chance": 100},
	"cure": {"group": "Restore", "label": "Cure one ailment", "scope": "target", "chance": false, "value": "status"},
	"cure_all": {"group": "Restore", "label": "Cure all ailments", "scope": "target", "chance": false, "value": ""},
	"mp_restore": {"group": "Restore", "label": "Restore MP", "scope": "target", "chance": false, "value": "MP", "def_value": 20},
	"mp_gift": {"group": "Restore", "label": "Give MP (costs user % HP)", "scope": "target", "chance": false, "value": "% user HP", "def_value": 25},
	"equalize_hp": {"group": "Restore", "label": "Share HP evenly", "scope": "target", "chance": false, "value": ""},
	"heal_pct": {"group": "Restore", "label": "Heal % of max HP", "scope": "target", "chance": false, "value": "% max HP", "def_value": 30},
	"regen": {"group": "Restore", "label": "Regen: heals % max HP each turn (4 turns)", "scope": "target", "chance": false, "value": "% per turn", "def_value": 10},
	"transfuse": {"group": "Restore", "label": "User gives % of its HP to the target", "scope": "target", "chance": false, "value": "% of user HP", "def_value": 40},
	# --- Buffs on the target ---
	"buff_atk": {"group": "Buff", "label": "Raise ATK", "scope": "target", "chance": false, "value": ""},
	"buff_def": {"group": "Buff", "label": "Raise DEF", "scope": "target", "chance": false, "value": ""},
	"buff_agl": {"group": "Buff", "label": "Raise AGL", "scope": "target", "chance": false, "value": ""},
	"evasion": {"group": "Buff", "label": "Dodge 50% of hits", "scope": "target", "chance": false, "value": "turns", "def_value": 1},
	"reflect_magic": {"group": "Buff", "label": "Reflect magic", "scope": "target", "chance": false, "value": "turns", "def_value": 3},
	"reflect_breath": {"group": "Buff", "label": "Reflect breath", "scope": "target", "chance": false, "value": "turns", "def_value": 3},
	"reflect_phys": {"group": "Buff", "label": "Reflect physical", "scope": "target", "chance": false, "value": "turns", "def_value": 2},
	"resist_magic": {"group": "Buff", "label": "Halve magic damage", "scope": "target", "chance": false, "value": "turns", "def_value": 4},
	"resist_breath": {"group": "Buff", "label": "Halve breath damage", "scope": "target", "chance": false, "value": "turns", "def_value": 4},
	"invincible": {"group": "Buff", "label": "Invincible this turn", "scope": "target", "chance": false, "value": ""},
	"regen_guard": {"group": "Buff", "label": "Heal 50% of physical damage taken", "scope": "target", "chance": false, "value": "turns", "def_value": 3},
	"mana_shield": {"group": "Buff", "label": "Damage drains MP instead", "scope": "target", "chance": false, "value": "turns", "def_value": 3},
	"echo": {"group": "Buff", "label": "Next spell casts twice", "scope": "target", "chance": false, "value": ""},
	"charge": {"group": "Buff", "label": "Next hit ~2.5x", "scope": "target", "chance": false, "value": ""},
	"counter": {"group": "Buff", "label": "Strike back at every physical attacker", "scope": "target", "chance": false, "value": "turns", "def_value": 2},
	"barrier": {"group": "Buff", "label": "Barrier absorbs damage = % max HP", "scope": "target", "chance": false, "value": "% max HP", "def_value": 25},
	"reraise": {"group": "Buff", "label": "Revives once at % HP if felled", "scope": "target", "chance": false, "value": "% HP", "def_value": 25},
	"haste": {"group": "Buff", "label": "Haste: acts first (turns)", "scope": "target", "chance": false, "value": "turns", "def_value": 3},
	"focus": {"group": "Buff", "label": "Next spell or breath x1.5", "scope": "target", "chance": false, "value": ""},
	"buff_all": {"group": "Buff", "label": "Raise ATK, DEF and AGL", "scope": "target", "chance": false, "value": ""},
	"spikes": {"group": "Buff", "label": "Physical attackers take % back (turns)", "scope": "target", "chance": false, "value": "% back", "def_value": 35},
	# --- Debuffs ---
	"debuff_atk": {"group": "Debuff", "label": "Lower ATK", "scope": "target", "chance": true, "value": "", "res": "weaken", "def_chance": 85},
	"debuff_def": {"group": "Debuff", "label": "Lower DEF", "scope": "target", "chance": true, "value": "", "res": "weaken", "def_chance": 85},
	"debuff_agl": {"group": "Debuff", "label": "Lower AGL", "scope": "target", "chance": true, "value": "", "res": "weaken", "def_chance": 85},
	"debuff_all": {"group": "Debuff", "label": "Lower ATK, DEF and AGL", "scope": "target", "chance": true, "value": "", "res": "weaken", "def_chance": 70},
	"slow": {"group": "Debuff", "label": "Slow: acts last (turns)", "scope": "target", "chance": true, "value": "turns", "def_value": 3, "res": "weaken", "def_chance": 80},
	"expose": {"group": "Debuff", "label": "Exposed: takes +% damage (3 turns)", "scope": "target", "chance": true, "value": "% more damage", "def_value": 30, "res": "weaken", "def_chance": 85},
	"provoke": {"group": "Debuff", "label": "Provoke: can only attack the user (turns)", "scope": "target", "chance": true, "value": "turns", "def_value": 2, "res": "confuse", "def_chance": 75},
	"pilfer": {"group": "Debuff", "label": "Steal the target's raised stats", "scope": "target", "chance": false, "value": ""},
	"dispel": {"group": "Debuff", "label": "Remove buffs", "scope": "target", "chance": false, "value": ""},
	"mp_drain": {"group": "Debuff", "label": "Drain MP", "scope": "target", "chance": true, "value": "MP", "def_value": 12, "res": "seal", "def_chance": 100},
	"mp_steal": {"group": "Debuff", "label": "Steal MP", "scope": "target", "chance": true, "value": "MP", "def_value": 12, "res": "seal", "def_chance": 100},
	"steal_atk": {"group": "Debuff", "label": "Steal ATK (lower theirs, raise yours)", "scope": "target", "chance": true, "value": "", "res": "weaken", "def_chance": 80},
	"contagion": {"group": "Debuff", "label": "Pass your ailments to the target", "scope": "target", "chance": false, "value": ""},
	"copy_resists": {"group": "Debuff", "label": "Copy the target's resistances", "scope": "target", "chance": false, "value": ""},
	# --- Damage riders ---
	"pierce": {"group": "Damage", "label": "Ignore part of DEF", "scope": "hit", "chance": false, "value": "% DEF ignored", "def_value": 50},
	"slayer": {"group": "Damage", "label": "x1.5 vs a family", "scope": "hit", "chance": false, "value": "family"},
	"punish_buffs": {"group": "Damage", "label": "x2 vs buffed, strips buffs", "scope": "hit", "chance": false, "value": ""},
	"fixed_level": {"group": "Damage", "label": "Exact damage = level x value", "scope": "hit", "chance": false, "value": "x level", "def_value": 3},
	"crit_or_miss": {"group": "Damage", "label": "Critical or miss", "scope": "hit", "chance": false, "value": "% crit", "def_value": 50},
	"drain_hp": {"group": "Damage", "label": "Heal user by % of damage", "scope": "hit", "chance": false, "value": "%", "def_value": 50},
	"hp_percent": {"group": "Damage", "label": "Damage = % of target HP", "scope": "hit", "chance": false, "value": "%", "def_value": 10},
	"steal_mp_hit": {"group": "Damage", "label": "Steal MP = % of damage", "scope": "hit", "chance": false, "value": "%", "def_value": 50},
	"party_heal": {"group": "Damage", "label": "Damage heals your party", "scope": "hit", "chance": false, "value": "%", "def_value": 100},
	"per_ally": {"group": "Damage", "label": "+% damage per living ally of the same family", "scope": "hit", "chance": false, "value": "% per ally", "def_value": 25},
	"vs_sleep": {"group": "Damage", "label": "+% damage against a sleeping foe", "scope": "hit", "chance": false, "value": "% bonus", "def_value": 100},
	"recoil": {"group": "Damage", "label": "User takes % recoil", "scope": "hit", "chance": false, "value": "%", "def_value": 25},
	"decay": {"group": "Damage", "label": "Each next target takes less", "scope": "hit", "chance": false, "value": "% kept", "def_value": 70},
	"stun_if_faster": {"group": "Damage", "label": "Stun if user is faster", "scope": "hit", "chance": true, "value": "", "def_chance": 70},
	"imbue": {"group": "Damage", "label": "Leaves its element on the target; a different element sets off a reaction", "scope": "hit", "chance": false, "value": ""},
	"escalate": {"group": "Damage", "label": "+% for each repeat cast in a row (max 3)", "scope": "hit", "chance": false, "value": "% per repeat", "def_value": 35},
	"overload": {"group": "Damage", "label": "Spends all MP: +% per 10 extra MP", "scope": "hit", "chance": false, "value": "% per 10 MP", "def_value": 20},
	"channel": {"group": "Damage", "label": "Charges one turn, then fires at +%", "scope": "hit", "chance": false, "value": "% bonus", "def_value": 150},
	"delayed": {"group": "Damage", "label": "Lands after N turns", "scope": "hit", "chance": false, "value": "turns", "def_value": 2},
	"psychic": {"group": "Damage", "label": "Scales with user INT vs target INT", "scope": "hit", "chance": false, "value": ""},
	"vitality": {"group": "Damage", "label": "Weakens as the user gets hurt (down to %)", "scope": "hit", "chance": false, "value": "% at 0 HP", "def_value": 40},
	"wild": {"group": "Damage", "label": "Random power: 30% up to %", "scope": "hit", "chance": false, "value": "% max", "def_value": 250},
	"overflow": {"group": "Damage", "label": "Damage past a kill spills onto another foe", "scope": "hit", "chance": false, "value": ""},
	"unblockable": {"group": "Damage", "label": "Ignores reflects, shields and barriers", "scope": "hit", "chance": false, "value": ""},
	"pure": {"group": "Damage", "label": "Ignores elemental resistance", "scope": "hit", "chance": false, "value": ""},
	"weight": {"group": "Damage", "label": "+/-% per body size bigger/smaller than the target", "scope": "hit", "chance": false, "value": "% per size", "def_value": 30},
	"use_def": {"group": "Damage", "label": "Hits with DEF instead of ATK", "scope": "hit", "chance": false, "value": ""},
	"use_agl": {"group": "Damage", "label": "Hits with AGL instead of ATK", "scope": "hit", "chance": false, "value": ""},
	"accuracy": {"group": "Damage", "label": "Only % chance to hit", "scope": "hit", "chance": false, "value": "% to hit", "def_value": 60},
	"sure_hit": {"group": "Damage", "label": "Never misses (ignores dodge and blind)", "scope": "hit", "chance": false, "value": ""},
	"keen_edge": {"group": "Damage", "label": "% chance of a critical hit", "scope": "hit", "chance": false, "value": "% crit", "def_value": 25},
	"execute": {"group": "Damage", "label": "Up to +% the more hurt the target is", "scope": "hit", "chance": false, "value": "% max bonus", "def_value": 100},
	"desperation": {"group": "Damage", "label": "Up to +% the more hurt the user is", "scope": "hit", "chance": false, "value": "% max bonus", "def_value": 100},
	"vs_ailing": {"group": "Damage", "label": "+% against a foe with an ailment", "scope": "hit", "chance": false, "value": "% bonus", "def_value": 60},
	"revenge": {"group": "Damage", "label": "+% if the user was hurt this turn", "scope": "hit", "chance": false, "value": "% bonus", "def_value": 100},
	# --- On the user ---
	"cover": {"group": "Protect", "label": "Take hits for the target ally", "scope": "target", "chance": false, "value": "turns", "def_value": 1},
	"guardian": {"group": "Protect", "label": "Take every hit for the party", "scope": "self", "chance": false, "value": "turns", "def_value": 2},
	"taunt": {"group": "Protect", "label": "Draw single-target hits", "scope": "self", "chance": false, "value": "turns", "def_value": 3},
	"sacrifice_nuke": {"group": "Sacrifice", "label": "User falls; huge damage to foes", "scope": "self", "chance": false, "value": ""},
	"sacrifice_revive": {"group": "Sacrifice", "label": "User falls; allies fully revived", "scope": "self", "chance": false, "value": ""},
	"sacrifice_heal": {"group": "Sacrifice", "label": "User falls; party fully healed", "scope": "self", "chance": false, "value": ""},
	"slip_away": {"group": "Buff", "label": "User dodges 50% of hits (turns)", "scope": "self", "chance": false, "value": "turns", "def_value": 2},
	"hp_cost": {"group": "Sacrifice", "label": "User pays % of max HP (never fatal)", "scope": "self", "chance": false, "value": "% max HP", "def_value": 10},
	"random_move": {"group": "Special", "label": "Uses a random move", "scope": "self", "chance": false, "value": ""},
	"summon": {"group": "Special", "label": "Calls a fallen ally back (50% HP)", "scope": "self", "chance": true, "value": "", "def_chance": 50},
	# --- Whole battle ---
	"gravity": {"group": "Field", "label": "Gravity: blocks wind & airborne moves", "scope": "field", "chance": false, "value": "turns", "def_value": 3},
	"fog": {"group": "Field", "label": "Fog: nobody can use magic", "scope": "field", "chance": false, "value": "turns", "def_value": 3},
	"weather": {"group": "Field", "label": "Weather: an element +50% (its opposite -30%) for 4 turns", "scope": "field", "chance": false, "value": "element"},
	"synergy": {"group": "Field", "label": "Your side's next attack x1.5", "scope": "field", "chance": false, "value": ""},
	"void": {"group": "Field", "label": "Clear field effects and all buffs", "scope": "field", "chance": false, "value": ""},
	# --- Passive (works while the monster knows the move) ---
	"second_wind": {"group": "Passive", "label": "Once per battle: heal 25% when below 10%", "scope": "passive", "chance": false, "value": ""},
	"final_curse": {"group": "Passive", "label": "When felled, curses the attacker", "scope": "passive", "chance": false, "value": ""},
	# --- Outside battle (stored now, used by the overworld later) ---
	"ow_fewer_encounters": {"group": "Overworld", "label": "Fewer random battles", "scope": "overworld", "chance": false, "value": "steps", "def_value": 100},
	"ow_show_map": {"group": "Overworld", "label": "Reveal the floor map", "scope": "overworld", "chance": false, "value": ""},
	"ow_find_items": {"group": "Overworld", "label": "Show items on the floor", "scope": "overworld", "chance": false, "value": ""},
	"ow_find_monsters": {"group": "Overworld", "label": "Show nearby monsters", "scope": "overworld", "chance": false, "value": ""},
	"ow_safe_steps": {"group": "Overworld", "label": "No damage from floor traps", "scope": "overworld", "chance": false, "value": "steps", "def_value": 100},
	"ow_lure": {"group": "Overworld", "label": "Start a battle now", "scope": "overworld", "chance": false, "value": ""},
	"ow_escape": {"group": "Overworld", "label": "Leave the gate", "scope": "overworld", "chance": false, "value": ""},
}

const GROUP_ORDER := ["Status", "Restore", "Buff", "Debuff", "Damage", "Protect", "Sacrifice", "Special", "Field", "Passive", "Overworld"]

## Statuses that `cure` / `random_status` / `contagion` know about.
const AILMENTS := ["sleep", "confuse", "poison", "paralyze", "blind", "stun", "seal_magic", "seal_breath", "curse", "mana_leak", "doom", "burn", "drowsy", "seed", "heal_block", "slow", "expose", "provoke"]

## Weather opposites: the rival element is weakened.
const OPPOSITE := {"fire": "ice", "ice": "fire", "bolt": "earth", "earth": "bolt", "wind": "earth", "light": "blast", "blast": "light"}
## Named reactions when a second element hits an imbued target (unordered pairs).
const REACTIONS := {"fire+ice": "Melt", "bolt+ice": "Shatter", "fire+wind": "Firestorm", "bolt+wind": "Thunderstorm",
	"earth+fire": "Magma", "bolt+earth": "Grounding", "earth+ice": "Permafrost", "ice+wind": "Frostgale",
	"blast+fire": "Detonation", "light+blast": "Flashpoint"}

static func reaction_name(a: String, b: String) -> String:
	var k := "%s+%s" % ([a, b] if a < b else [b, a])
	return REACTIONS.get(k, REACTIONS.get("%s+%s" % [b, a], "Elemental clash"))

static func info(id: String) -> Dictionary:
	return LIB.get(id, {})

static func default_entry(id: String) -> Dictionary:
	var d: Dictionary = LIB.get(id, {})
	var e := {"id": id}
	if d.get("chance", false):
		e["chance"] = int(d.get("def_chance", 100))
	if d.get("value", "") != "":
		match d["value"]:
			"family":
				e["value"] = "wyrm"
			"status":
				e["value"] = "poison"
			"element":
				e["value"] = "fire"
			_:
				e["value"] = int(d.get("def_value", 1))
	return e

## True when the move damages its targets.
static func deals_damage(sk: Dictionary) -> bool:
	if not String(sk.get("target", "")) in ["one_enemy", "all_enemies", "random_enemies", "anyone"]:
		return false
	if sk.get("type", "") == "physical":
		return true
	var p: Array = sk.get("power", [0, 0])
	if int(p[0]) + int(p[1]) > 0:
		return true
	for e in sk.get("effects", []):
		if e.get("id", "") in ["fixed_level", "hp_percent"]:
			return true
	return false

static func has_effect(sk: Dictionary, id: String) -> bool:
	for e in sk.get("effects", []):
		if e.get("id", "") == id:
			return true
	return false

static func get_effect(sk: Dictionary, id: String) -> Dictionary:
	for e in sk.get("effects", []):
		if e.get("id", "") == id:
			return e
	return {}

## Damage table per move type: physical+element = slash table A, magic = B, breath = C.
static func dmg_table_type(sk: Dictionary) -> int:
	match sk.get("type", ""):
		"breath":
			return 2
		"physical":
			return 3
	return 1

## Status landing chance per 256: the move's chance % times the resistance factor.
const RES_FACTOR := [256, 191, 102, 0]

static func status_roll(chance_pct: int, res: int, rng) -> bool:
	var p: int = chance_pct * RES_FACTOR[clampi(res, 0, 3)] / 100
	return rng.rand(256) < p

## One-line summary for lists and previews.
static func describe(e: Dictionary) -> String:
	var d: Dictionary = LIB.get(e.get("id", ""), {})
	var s: String = d.get("label", e.get("id", "?"))
	if e.has("value") and d.get("value", "") != "":
		s += " (%s %s)" % [str(e["value"]), d["value"] if not d["value"] in ["family", "status", "element"] else ""]
	if d.get("chance", false):
		s += " %d%%" % int(e.get("chance", 100))
	return s.replace(" )", ")")
