## Generates starter animations for the test moves and links them in skills.json.
##   godot --headless --path . -s tools/gen_default_anims.gd
extends SceneTree

const A = preload("res://scripts/core/anim.gd")
const DB = preload("res://scripts/core/data_db.gd")

# move id -> [generator, palette, size, place, flash frame?]
const PLAN := {
	"ember": ["burst", "fire", 32, "each"],
	"emberstorm": ["burst", "fire", 64, "center"],
	"spark": ["bolt", "bolt", 32, "each"],
	"gale": ["swirl", "wind", 64, "center"],
	"scorch_breath": ["swirl", "fire", 64, "center"],
	"frost_breath": ["rain", "ice", 64, "center"],
	"mend": ["rise", "heal", 32, "each"],
	"mend_all": ["rise", "heal", 32, "each"],
	"drowse": ["sparkle", "dark", 32, "each"],
	"muddle": ["swirl", "dark", 32, "each"],
	"venom_spore": ["rain", "dark", 32, "each"],
	"soften": ["rain", "plain", 32, "each"],
	"ironhide": ["sparkle", "plain", 32, "each"],
	"bubble_shield": ["sparkle", "ice", 32, "each"],
	"quicken": ["sparkle", "wind", 32, "each"],
	"twin_jab": ["slash", "plain", 32, "each"],
	"tailspin": ["slash", "fire", 32, "each"],
	"charge_up": ["rise", "fire", 32, "each"],
	"blood_whip": ["slash", "dark", 32, "each"], "life_tap": ["swirl", "dark", 32, "each"],
	"raven_beak": ["slash", "plain", 32, "each"], "sonic_thrust": ["slash", "wind", 32, "each"],
	"can_opener": ["burst", "plain", 32, "each"], "ghost_strike": ["sparkle", "dark", 32, "each"],
	"mirror_shield": ["sparkle", "plain", 32, "each"], "mp_gift": ["rise", "ice", 32, "each"],
	"venom_mist": ["rain", "dark", 64, "center"], "elemental_ward": ["sparkle", "wind", 32, "each"],
	"graveyard_call": ["rise", "dark", 32, "each"], "sacrifice_play": ["rise", "heal", 32, "each"],
	"rust_breath": ["rain", "fire", 64, "center"], "mana_leak": ["rain", "ice", 32, "each"],
	"mana_shield": ["sparkle", "ice", 32, "each"], "solar_flare": ["burst", "bolt", 64, "center"],
	"synergy": ["sparkle", "bolt", 32, "each"], "gravity_well": ["swirl", "dark", 64, "center"],
	"mimicry": ["swirl", "plain", 32, "each"], "blood_link": ["sparkle", "dark", 32, "each"],
	"flash_step": ["slash", "bolt", 32, "each"], "void_wave": ["swirl", "plain", 64, "center"],
	"contagion": ["rain", "heal", 32, "each"], "spirit_sap": ["swirl", "fire", 32, "each"],
	"lure": ["sparkle", "fire", 32, "each"], "chaos_breath": ["swirl", "dark", 64, "center"],
	"gamble_slash": ["slash", "fire", 32, "each"], "echo_chant": ["sparkle", "wind", 32, "each"],
	"pressure_point": ["burst", "plain", 32, "each"], "shatter": ["burst", "ice", 32, "each"],
	"soul_link": ["rise", "heal", 32, "each"], "regen_guard": ["rise", "heal", 32, "each"],
}

func _init() -> void:
	var db = DB.new()
	db.load_all()
	var anims := []
	var seed_v := 7
	for sid in PLAN:
		if not db.skills.has(sid):
			continue
		var p: Array = PLAN[sid]
		var an := A.new_anim(sid + "_fx", p[2])
		an["name"] = String(db.skills[sid]["name"]).substr(0, 12)
		an["place"] = p[3]
		an["palette"] = A.PALETTES[p[1]].duplicate()
		an["frames"] = A.generate(p[0], p[2], seed_v)
		if p[3] == "center":
			an["frames"][mini(2, an["frames"].size() - 1)]["shake"] = 2
		seed_v += 13
		anims.append(an)
		db.skills[sid]["anim"] = an["id"]
	_write("res://data/anims.json", {"anims": anims})
	_write("res://data/skills.json", {"skills": db.skills.values()})
	print("wrote %d animations" % anims.size())
	quit()

func _write(path: String, v) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(_clean(v), " ", false))

func _clean(v):
	match typeof(v):
		TYPE_FLOAT:
			return int(v) if v == floorf(v) else v
		TYPE_ARRAY:
			return v.map(func(x): return _clean(x))
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[k] = _clean(v[k])
			return d
	return v
