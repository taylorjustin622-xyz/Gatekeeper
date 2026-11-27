## Deterministic random source. rand(n) returns 0..n-1, like the original's random(n).
extends RefCounted

var _r := RandomNumberGenerator.new()

func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		_r.seed = seed_value
	else:
		_r.randomize()

func rand(n: int) -> int:
	if n <= 0:
		return 0
	return _r.randi_range(0, n - 1)

## True with probability k/256.
func chance256(k: int) -> bool:
	return rand(256) < k

func pick(arr: Array):
	if arr.is_empty():
		return null
	return arr[rand(arr.size())]
