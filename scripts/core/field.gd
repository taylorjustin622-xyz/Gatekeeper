## Outside-battle actions used by the field menu: items on the map, party order.
extends RefCounted

const F = preload("res://scripts/core/formulas.gd")

## Uses one item on a party monster outside battle.
## Returns {ok: bool (item used up), msg: String}.
static func use_item(inv: Dictionary, item_id: String, b, db, rng) -> Dictionary:
	var it: Dictionary = db.items.get(item_id, {})
	if it.is_empty() or int(inv.get(item_id, 0)) <= 0:
		return {"ok": false, "msg": "You don't have that."}
	if b.hp <= 0 and it.get("kind", "") != "revive":
		return {"ok": false, "msg": "%s is down. Rest at a healer." % b.name}
	var msg := ""
	match it.get("kind", ""):
		"heal":
			if b.hp >= b.max_hp:
				return {"ok": false, "msg": "%s's HP is already full." % b.name}
			var power: Array = it.get("power", [30, 0])
			var h: int = b.heal(F.skill_roll(int(power[0]), int(power[1]), rng))
			msg = "%s recovers %d HP." % [b.name, h]
		"cure":
			if b.poison <= 0:
				return {"ok": false, "msg": "%s isn't poisoned." % b.name}
			b.poison = 0
			msg = "%s is no longer poisoned." % b.name
		"meat":
			return {"ok": false, "msg": "Save it for taming wild monsters."}
		_:
			return {"ok": false, "msg": "You can't use that here."}
	inv[item_id] = int(inv[item_id]) - 1
	if int(inv[item_id]) <= 0:
		inv.erase(item_id)
	return {"ok": true, "msg": msg}

## Moves party member i to the front.
static func make_lead(party: Array, i: int) -> void:
	if i <= 0 or i >= party.size():
		return
	var b = party[i]
	party.remove_at(i)
	party.insert(0, b)

## EXP still needed for the next level (0 at max level).
static func exp_to_next(b) -> int:
	if b.level >= b.max_level:
		return 0
	return maxi(0, F.exp_for_level(b.level + 1, b.exp_type) - b.xp)
