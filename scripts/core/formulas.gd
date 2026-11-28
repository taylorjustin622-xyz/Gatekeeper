## Battle math, ported from the documented DWM1 formulas. All functions are static and pure
## except for the rng they are handed, so tests can seed them.
extends RefCounted

# --- Normal attack ------------------------------------------------------------------------

## Damage of a normal attack. at = attacker ATK, def = target DEF (halved inside).
static func normal_damage(at: int, def: int, rng) -> int:
	var df := def / 2
	var dd := 0
	if df * 8 / 7 < at:
		var k0: int = rng.rand(at / 8 + 1)
		var c0 := _sign_roll(rng, 120, 120)   # +1 / -1 at 120/256 each, else 0
		var c1 := _sign_roll(rng, 96, 96)     # +1 / -1 at 96/256 each, else 0
		dd = (at - df) / 2 + k0 * c0 + c1
	elif at >= df:
		dd = rng.rand(at / 16)
	else:
		dd = rng.rand(2)
	if dd <= 0:
		dd = rng.rand(2)
	return dd

static func _sign_roll(rng, plus: int, minus: int) -> int:
	var r: int = rng.rand(256)
	if r < plus:
		return 1
	if r < plus + minus:
		return -1
	return 0

## Third ally slot deals 4/5 damage.
static func slot_scale(dmg: int, side: int, slot: int) -> int:
	if side == 0 and slot == 2:
		return dmg * 4 / 5
	return dmg

const CRIT_CHANCE := [0, 1, 2, 4]   # per 256, by crit type 0..3

static func crit_roll(crit_type: int, rng) -> bool:
	return rng.chance256(CRIT_CHANCE[clampi(crit_type, 0, 3)])

static func crit_damage(at: int, rng, quad: bool = false) -> int:
	var base := at / 2 if quad else at
	var spread: int = rng.rand(base / 10 + 1) / 2
	return base + spread if rng.rand(2) == 0 else base - spread

## Probability (per 256) that a target dodges a normal attack, by its AGL.
static func dodge_chance(agl: int) -> int:
	if agl < 32:
		return 2
	if agl < 448:
		return 8
	return 43

## ChargeUp: next hit is 2*DD + random(max(DD/2, 1)).
static func charged_damage(dd: int, rng) -> int:
	return 2 * dd + rng.rand(maxi(dd / 2, 1))

# --- Skills -------------------------------------------------------------------------------

static func skill_roll(dm1: int, dm2: int, rng) -> int:
	return dm1 + rng.rand(1 + dm2)

## Spells and breath grow with the caster: +1% damage per point of INT (breath: avg of ATK and INT),
## so a move's listed power is its strength for a fresh low-level monster.
const POWER_PER_STAT := 60
static func power_scale(d: int, stat: int) -> int:
	return d * (100 + stat * 100 / POWER_PER_STAT) / 100

## Healing grows with INT, a little slower than damage.
static func heal_scale(h: int, intel: int) -> int:
	return h * (100 + intel * 60 / 100) / 100

## Damage multiplier tables, in 32nds, by resistance 0..3.
## A = elemental slashes, B = spells, C = breaths, D = weak effects.
const DMG_TABLE := {
	"A": [42, 37, 24, 10],
	"B": [32, 27, 16, 0],
	"C": [32, 24, 13, 0],
	"D": [24, 16, 8, 0],
}
const DMG_TYPE_TABLE := {1: "B", 2: "C", 3: "A"}

static func resist_scale(dmg: int, dmg_type: int, res: int) -> int:
	var table: String = DMG_TYPE_TABLE.get(dmg_type, "B")
	return dmg * DMG_TABLE[table][clampi(res, 0, 3)] / 32

## Status hit chance per 256 by accuracy letter and resistance 0..3.
const STATUS_TABLE := {
	"a": [256, 256, 191, 0],
	"b": [256, 216, 127, 0],
	"c": [256, 191, 102, 0],
	"d": [191, 127, 63, 0],
}

static func status_chance(letter: String, res: int, magic_wall: bool = false) -> int:
	var order := ["a", "b", "c", "d"]
	var i := order.find(letter)
	if i < 0:
		i = 1
	if magic_wall:
		i = mini(i + 1, 3)
	return STATUS_TABLE[order[i]][clampi(res, 0, 3)]

# --- Buffs --------------------------------------------------------------------------------

## DEF up: +orig/2, capped at min(999, 4x orig for allies, 2x for enemies).
static func def_up(cur: int, orig: int, is_ally: bool) -> int:
	var cap := mini(999, orig * (4 if is_ally else 2))
	return mini(cur + orig / 2, cap)

## AGL up: +orig/2, capped at min(511, 2x orig).
static func agl_up(cur: int, orig: int) -> int:
	return mini(cur + orig / 2, mini(511, orig * 2))

static func stat_down(cur: int) -> int:
	return cur - cur / 2

# --- Turn order ---------------------------------------------------------------------------

static func speed_score(agl: int, rng) -> int:
	return maxi(2, agl - rng.rand(2 + agl * 5 / 16))

# --- Status ticks -------------------------------------------------------------------------

const WAKE_CHANCE := [0, 97, 161, 225, 256]   # index = turns slept (1..4)

static func wakes(turns_slept: int, rng) -> bool:
	return rng.chance256(WAKE_CHANCE[clampi(turns_slept, 0, 4)])

static func poison_damage(max_hp: int, deadly: bool, rng) -> int:
	if deadly:
		return max_hp / 6 if max_hp < 180 else 30 + rng.rand(11)
	return max_hp / 16 if max_hp < 160 else 10 + rng.rand(6)

# --- Running ------------------------------------------------------------------------------

## attempt is 1-based for this battle.
static func run_succeeds(attempt: int, party_top: int, enemy_top: int, rng) -> bool:
	if party_top > enemy_top + 4:
		return true
	return rng.rand(4) < mini(attempt, 4)

# --- Recruiting ---------------------------------------------------------------------------

## FP multiplier by wild level, as [num, den].
const WILD_MULT_NEW := {1: [5, 1], 2: [2, 1], 3: [1, 1], 4: [1, 2], 5: [1, 5], 6: [1, 8]}
const WILD_MULT_OWNED := {1: [1, 4], 2: [1, 4], 3: [1, 8], 4: [1, 8], 5: [1, 8], 6: [1, 20]}

static func scale_fp(points: int, wild_level: int, owned: bool) -> int:
	var t: Dictionary = WILD_MULT_OWNED if owned else WILD_MULT_NEW
	var m: Array = t.get(clampi(wild_level, 1, 6), [1, 1])
	return points * m[0] / m[1]

## Join chance per 256 from friendship points (cap 1600, p = FP/16).
static func join_chance(fp: int, wild_level: int) -> int:
	if wild_level <= 0:
		return 256
	if wild_level >= 7:
		return 0
	var p := mini(fp, 1600) / 16
	var frac := clampf(float(p - 9) / 91.0, 0.0, 1.0)
	return int(frac * 0.9 * 256.0)

# --- Experience ---------------------------------------------------------------------------

static func enemy_exp(level: int) -> int:
	return level * level if level <= 30 else 900 + (level - 30) * 60

## Total EXP needed to reach `level` (curve type 1 fast .. 4 slow).
static func exp_for_level(level: int, exp_type: int) -> int:
	if level <= 1:
		return 0
	var mult: float = [0.8, 1.0, 1.25, 1.5][clampi(exp_type - 1, 0, 3)]
	return int(pow(level - 1, 2.6) * 6.0 * mult)
