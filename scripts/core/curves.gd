## Growth-curve math: build curves from a shape and a Lv99 total, rescale, reshape by
## keyframes, and compute stats at a level. A curve is 100 per-level gains (index L = gain
## on reaching level L; 0 and 1 unused).
extends RefCounted

const SHAPES := ["Linear", "Early Bloom", "Late Bloom", "Mid Peak", "Early Peak", "Plateau", "Hi-Lo"]
const KEYFRAMES := [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 99]

static func weight(shape: String, L: int) -> float:
	match shape:
		"Early Bloom":
			return pow(110.0 - L, 1.2)
		"Late Bloom":
			return pow(L + 10.0, 1.3)
		"Mid Peak":
			return exp(-pow((L - 50) / 22.0, 2)) + 0.15
		"Early Peak":
			return exp(-L / 22.0) + 0.05
		"Plateau":
			return 1.0 if L < 45 else 0.25
		"Hi-Lo":
			return 1.4 if (L / 10) % 2 == 0 else 0.6
	return 1.0

static func build(shape: String, total: int) -> Array:
	var w := []
	var s := 0.0
	for L in 100:
		var v := 0.0 if L < 2 else maxf(0.0, weight(shape, L))
		w.append(v)
		s += v
	var out := []
	out.resize(100)
	out.fill(0)
	var prev := 0
	var acc := 0.0
	for L in range(2, 100):
		acc += w[L]
		var c := roundi(total * acc / s)
		out[L] = c - prev
		prev = c
	return out

static func total(data: Array) -> int:
	var t := 0
	for v in data:
		t += int(v)
	return t

## Cumulative gain from level 2 up to and including `level`.
static func sum_to(data: Array, level: int) -> int:
	var t := 0
	for L in range(2, mini(level, data.size() - 1) + 1):
		t += int(data[L])
	return t

static func cumulative(data: Array) -> Array:
	var out := [0, 0]
	var c := 0
	for L in range(2, 100):
		c += int(data[L])
		out.append(c)
	return out

## Rescale so the Lv99 total is exactly `target`, keeping the shape.
static func scale_to(data: Array, target: int) -> Array:
	var cum := cumulative(data)
	var old := maxi(1, cum[99])
	var out := []
	out.resize(100)
	out.fill(0)
	var prev := 0
	for L in range(2, 100):
		var c := roundi(float(cum[L]) * target / old)
		out[L] = c - prev
		prev = c
	return out

## Move the cumulative value at keyframe `level` to `value`: gains between the previous
## and next keyframes are spread evenly so later totals are kept.
static func drag_keyframe(data: Array, level: int, value: int) -> Array:
	var cum := cumulative(data)
	var idx := KEYFRAMES.find(level)
	if idx < 0:
		return data
	var prev_l: int = KEYFRAMES[idx - 1] if idx > 0 else 1
	var next_l: int = KEYFRAMES[idx + 1] if idx < KEYFRAMES.size() - 1 else -1
	var lo: int = cum[prev_l]
	var hi: int = cum[next_l] if next_l > 0 else 99999
	value = clampi(value, lo, hi)
	var out := data.duplicate()
	_spread(out, prev_l + 1, level, value - lo)
	if next_l > 0:
		_spread(out, level + 1, next_l, hi - value)
	return out

static func _spread(out: Array, from_l: int, to_l: int, amount: int) -> void:
	var n := to_l - from_l + 1
	if n <= 0:
		return
	var each := amount / n
	var rem := amount % n
	for i in n:
		out[from_l + i] = each + (1 if i < rem else 0)

## A species' stats at a level (no random wobble): base + curve gains.
static func stats_at(sp: Dictionary, level: int, table: Dictionary) -> Dictionary:
	var out := {}
	var base: Dictionary = sp.get("base", {})
	for k in ["hp", "mp", "atk", "def", "agl", "int"]:
		var v := int(base.get(k, 0))
		var cid: String = sp.get("curves", {}).get(k, "")
		if table.has(cid):
			v += sum_to(table[cid]["data"], level)
		out[k] = mini(999, v)
	return out
