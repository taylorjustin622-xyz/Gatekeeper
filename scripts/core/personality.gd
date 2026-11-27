## Personality traits, plan training, affinity and obedience.
## Traits are 0..255: bravery, prudence, caring, motivation.
extends RefCounted

const PLANS := ["charge", "mixed", "cautious", "command"]

## Training deltas [bravery, prudence, caring, motivation] by level band (<10, <20, <30, 30+).
## "lo" = motivation <= 150, "hi" = motivation > 150.
const TRAINING := {
	"charge": {
		"lo": [[7, -1, 0, 3], [5, -1, 0, 2], [3, -1, 0, 1], [2, -1, 0, 1]],
		"hi": [[10, -1, 0, 4], [7, -1, 0, 3], [5, -1, 0, 2], [5, 0, 0, 1]],
	},
	"mixed": {
		"lo": [[0, 7, -2, 3], [0, 5, -2, 2], [0, 4, -1, 1], [0, 3, -1, 1]],
		"hi": [[0, 10, -3, 4], [0, 7, -2, 3], [0, 5, -1, 2], [0, 5, 0, 1]],
	},
	"cautious": {
		"lo": [[-2, 0, 7, 3], [-2, 0, 5, 2], [-1, 0, 4, 1], [-1, 0, 3, 1]],
		"hi": [[-2, 0, 10, 4], [-2, 0, 7, 3], [-1, 0, 5, 2], [0, 0, 5, 1]],
	},
	"command": {
		"lo": [[0, 0, 0, -1], [0, 0, 0, -2], [0, 0, 0, -2], [0, 0, 0, -1]],
		"hi": [[0, 0, 0, -1], [0, 0, 0, -2], [0, 0, 0, -2], [0, 0, 0, -1]],
	},
	"run": {
		"lo": [[-4, 0, 0, -10], [-3, 0, 0, -5], [-2, 0, 0, -3], [-1, 0, 0, -2]],
		"hi": [[-8, 0, 0, -15], [-6, 0, 0, -10], [-4, 0, 0, -5], [-2, 0, 0, -3]],
	},
}

## Affinity rows: [bravery tier, caring tier, prudence tier, charge, mixed, cautious, command].
const AFFINITY := [
	[2,2,2,25,20,20,20],[2,2,1,25,10,5,5],[2,2,0,25,5,5,5],[2,1,2,20,20,20,5],
	[2,1,1,20,5,5,5],[2,1,0,25,10,10,10],[2,0,2,25,15,5,5],[2,0,1,25,10,15,5],
	[2,0,0,25,5,5,5],[1,2,2,20,25,25,25],[1,2,1,15,20,20,15],[1,2,0,10,25,25,10],
	[1,1,2,20,25,25,25],[1,1,1,20,15,20,20],[1,1,0,20,20,20,10],[1,0,2,20,20,20,5],
	[1,0,1,15,20,10,5],[1,0,0,20,10,10,5],[0,2,2,5,25,25,25],[0,2,1,15,15,20,20],
	[0,2,0,10,10,10,15],[0,1,2,20,20,15,20],[0,1,1,10,10,10,20],[0,1,0,10,20,10,25],
	[0,0,2,20,25,15,20],[0,0,1,5,15,25,25],[0,0,0,5,5,5,5],
]

static func tier(v: int) -> int:
	if v <= 63:
		return 0
	if v <= 191:
		return 1
	return 2

static func level_band(level: int) -> int:
	if level < 10:
		return 0
	if level < 20:
		return 1
	if level < 30:
		return 2
	return 3

## Apply one battle's worth of training for the plan used. Also +1 motivation per battle.
static func train(p: Dictionary, plan: String, level: int) -> void:
	if not TRAINING.has(plan):
		return
	var key := "hi" if int(p["motivation"]) > 150 else "lo"
	var d: Array = TRAINING[plan][key][level_band(level)]
	p["bravery"] = clampi(int(p["bravery"]) + d[0], 0, 255)
	p["prudence"] = clampi(int(p["prudence"]) + d[1], 0, 255)
	p["caring"] = clampi(int(p["caring"]) + d[2], 0, 255)
	p["motivation"] = clampi(int(p["motivation"]) + d[3] + 1, 0, 255)

static func affinity(p: Dictionary, plan: String) -> int:
	var b := tier(int(p["bravery"]))
	var c := tier(int(p["caring"]))
	var r := tier(int(p["prudence"]))
	var col := PLANS.find(plan)
	if col < 0:
		col = 0
	for row in AFFINITY:
		if row[0] == b and row[1] == c and row[2] == r:
			return row[3 + col]
	return 5

## Trait that matches a plan (used for obedience term A and AI plan scores).
static func plan_trait(p: Dictionary, plan: String) -> int:
	match plan:
		"charge":
			return int(p["bravery"])
		"mixed":
			return int(p["prudence"])
		"cautious":
			return int(p["caring"])
	return 0

## Returns "obey", or what a disobedient monster does instead: "idle", "defend", "attack".
static func obedience(p: Dictionary, wildness: int, plan: String, rng) -> String:
	if wildness < 15:
		return "obey"
	if wildness >= 240:
		return _disobey(p)
	var a := 0 if plan == "command" else plan_trait(p, plan) / 10
	var b := int(p["motivation"]) / 10
	var c := affinity(p, plan)
	var lhs := wildness / 4
	var rhs: int = rng.rand(5 + (wildness / 32) * 2)
	if a + b + c >= lhs + rhs:
		return "obey"
	return _disobey(p)

static func _disobey(p: Dictionary) -> String:
	var br := int(p["bravery"])
	var ca := int(p["caring"])
	var pr := int(p["prudence"])
	if br < 63 and ca < 63 and pr < 63 and int(p["motivation"]) < 63:
		return "idle"
	if br < maxi(63, maxi(ca, pr)):
		return "defend"
	return "attack"

## Default plan an enemy uses, from its strongest trait.
static func natural_plan(p: Dictionary) -> String:
	var br := int(p["bravery"])
	var pr := int(p["prudence"])
	var ca := int(p["caring"])
	if br >= pr and br >= ca:
		return "charge"
	if pr >= ca:
		return "mixed"
	return "cautious"
