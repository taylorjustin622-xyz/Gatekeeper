## Prints one battle's message log:  godot --headless --path . -s tests/print_battle.gd
extends SceneTree
const Rng = preload("res://scripts/core/rng.gd")
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")
func _init() -> void:
	var db = DB.new()
	db.load_all()
	var rng = Rng.new(42)
	var party := [Battler.from_species(db.species["cinderling"], 6, rng),
		Battler.from_species(db.species["blobbit"], 6, rng),
		Battler.from_species(db.species["bristlehog"], 6, rng)]
	var foes := [Battler.from_species(db.species["sproutkin"], 6, rng, true),
		Battler.from_species(db.species["gustling"], 6, rng, true)]
	var eng = BattleEngine.new()
	eng.setup(db, rng, party, foes)
	var all: Array = eng.start()
	while not eng.over and eng.turn < 30:
		all += [{"t": "msg", "text": "-- turn %d --" % (eng.turn + 1)}]
		all += eng.play_turn("mixed")
	for e in all:
		if e["t"] == "msg":
			print(e["text"])
	quit()
