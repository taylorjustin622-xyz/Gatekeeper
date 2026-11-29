## The in-game menu on the map (MENU button): Party, Bag, Monsters (Bestiary), Save, Title.
## Drawn in the 160x144 game view in the same chunky pixel style as battles.
## The walk screen forwards D-pad / A / B presses to press(); press() returns an action for the
## walk screen to carry out ("close", "bestiary", "title") or "".
extends RefCounted

const T = preload("res://scripts/ui/pixel_text.gd")
const Field = preload("res://scripts/core/field.gd")
const SaveGame = preload("res://scripts/core/save_game.gd")
const E = preload("res://scripts/core/effects.gd")
const Ind = preload("res://scripts/core/individual.gd")
const PAGES := 4                 # status: stats, moves, profile, traits

const C0 := Color8(15, 26, 32)
const C1 := Color8(48, 72, 80)
const C2 := Color8(139, 176, 160)
const C3 := Color8(232, 240, 216)
const MAIN := ["PARTY", "BAG", "MONSTERS", "SAVE", "TITLE", "CLOSE"]
const STAT_ROWS := [["HP", "max_hp"], ["MP", "max_mp"], ["ATK", "atk"], ["DEF", "def"], ["AGL", "agl"], ["INT", "intel"]]
const RANKS := ["", "ROOKIE", "COMMON", "UNCOMMON", "RARE", "ELITE", "LEGEND"]

var state := "main"
var cur := 0                   # cursor in the current list
var sub := 0                   # cursor in a small pop-up (party options, yes/no)
var sel := 0                   # chosen party member / item index / slot
var page := 0                  # status page
var item_id := ""
var msg_lines: Array = []
var msg_back := "main"
var confirm_q := ""
var confirm_do: Callable
var confirm_back := "main"
var tex_cache := {}

func open() -> void:
	state = "main"
	cur = 0

# --- input ------------------------------------------------------------------------------

func press(bn: String) -> String:
	if state == "msg":
		if bn in ["a", "b"]:
			state = msg_back
		return ""
	if state == "confirm":
		match bn:
			"up", "down", "left", "right":
				sub = 1 - sub
			"a":
				if sub == 0:
					return confirm_do.call()
				state = confirm_back
			"b":
				state = confirm_back
		return ""
	match state:
		"main":
			if _move_cursor(bn, MAIN.size()):
				return ""
			if bn == "b":
				return "close"
			if bn == "a":
				match MAIN[cur]:
					"PARTY":
						_enter("party")
					"BAG":
						_enter("bag")
					"MONSTERS":
						return "bestiary"
					"SAVE":
						_enter("save")
					"TITLE":
						_confirm("Back to the title? Your game is autosaved.", func(): return "title", "main")
					"CLOSE":
						return "close"
		"party":
			if _move_cursor(bn, Game.party.size()):
				return ""
			if bn == "b":
				_enter("main", 0)
			elif bn == "a" and not Game.party.is_empty():
				sel = cur
				sub = 0
				state = "party_opt"
		"party_opt":
			match bn:
				"up":
					sub = (sub + 2) % 3
				"down":
					sub = (sub + 1) % 3
				"b":
					state = "party"
				"a":
					match sub:
						0:
							page = 0
							state = "status"
						1:
							Field.make_lead(Game.party, sel)
							cur = 0
							state = "party"
						2:
							state = "party"
		"status":
			var n := Game.party.size()
			match bn:
				"left":
					sel = (sel + n - 1) % n
				"right":
					sel = (sel + 1) % n
				"down", "a":
					page = (page + 1) % PAGES
				"up":
					page = (page + PAGES - 1) % PAGES
				"b":
					cur = sel
					state = "party"
		"bag":
			var items := _items()
			if _move_cursor(bn, items.size()):
				return ""
			if bn == "b":
				_enter("main", 1)
			elif bn == "a" and not items.is_empty():
				item_id = items[cur]
				sub = 0
				state = "bag_target"
		"bag_target":
			var n := Game.party.size()
			match bn:
				"up":
					sub = (sub + n - 1) % n
				"down":
					sub = (sub + 1) % n
				"b":
					state = "bag"
				"a":
					var r := Field.use_item(Game.inventory, item_id, Game.party[sub], Data.db, Game.rng)
					cur = mini(cur, maxi(0, _items().size() - 1))
					_say(r["msg"], "bag")
		"save":
			if _move_cursor(bn, 3):
				return ""
			if bn == "b":
				_enter("main", 3)
			elif bn == "a":
				var slot := cur + 1
				if SaveGame.read_slot(slot).is_empty():
					_do_save(slot)
				else:
					_confirm("Write over SLOT %d?" % slot, func(): return _do_save(slot), "save")
	return ""

func _move_cursor(bn: String, n: int) -> bool:
	if n <= 0:
		return false
	if bn == "up":
		cur = (cur + n - 1) % n
		return true
	if bn == "down":
		cur = (cur + 1) % n
		return true
	return false

func _enter(s: String, c: int = 0) -> void:
	state = s
	cur = c

func _items() -> Array:
	var out := []
	for k in Game.inventory:
		if int(Game.inventory[k]) > 0 and Data.db.items.has(k):
			out.append(k)
	return out

func _say(text: String, back: String) -> void:
	msg_lines = T.wrap(text, 18)
	msg_back = back
	state = "msg"

func _confirm(q: String, then: Callable, back: String) -> void:
	confirm_q = q
	confirm_do = then
	confirm_back = back
	sub = 1    # default NO, so a stray tap never overwrites
	state = "confirm"

func _do_save(slot: int) -> String:
	if SaveGame.write_slot(slot, Game, Data.db):
		_say("Saved to SLOT %d." % slot, "save")
	else:
		_say("The save failed. Is the storage full?", "save")
	return ""

# --- drawing ------------------------------------------------------------------------------

func _box(ci: CanvasItem, r: Rect2) -> void:
	ci.draw_rect(r, C0)
	ci.draw_rect(r.grow(-1), C3, false, 1.0)
	ci.draw_rect(r.grow(-3), C2, false, 1.0)

func _tex(b) -> Texture2D:
	if not tex_cache.has(b.sprite):
		tex_cache[b.sprite] = Data.texture(b.sprite)
	return tex_cache[b.sprite]

## Draws a monster sprite at half size (1 art pixel = 1 screen pixel), bottom-centred in r.
func _sprite(ci: CanvasItem, b, r: Rect2) -> void:
	var t := _tex(b)
	if t == null:
		return
	var s := Vector2(t.get_size()) / 2.0
	var k := minf(1.0, minf(r.size.x / s.x, r.size.y / s.y))
	s *= k
	ci.draw_texture_rect(t, Rect2(r.position + Vector2((r.size.x - s.x) / 2, r.size.y - s.y), s), false)

func draw(ci: CanvasItem) -> void:
	match state:
		"main":
			_draw_main(ci)
		"party", "party_opt":
			_draw_party(ci)
			if state == "party_opt":
				_draw_list_box(ci, Rect2(88, 4 + sel * 44, 68, 40), ["STATUS", "LEAD", "BACK"], sub)
		"status":
			_draw_status(ci)
		"bag", "bag_target":
			_draw_bag(ci)
			if state == "bag_target":
				_draw_list_box(ci, Rect2(20, 34, 140, 14 + Game.party.size() * 11),
					Game.party.map(func(b): return "%-8s%3d/%d" % [b.name.substr(0, 8), b.hp, b.max_hp]), sub)
		"save":
			_draw_save(ci)
		"msg":
			_draw_under(ci, msg_back)
			_draw_msg(ci, msg_lines)
		"confirm":
			_draw_under(ci, confirm_back)
			var lines := T.wrap(confirm_q, 18)
			_draw_msg(ci, lines)
			_draw_list_box(ci, Rect2(104, 72, 52, 30), ["YES", "NO"], sub)

func _draw_under(ci: CanvasItem, s: String) -> void:
	match s:
		"save":
			_draw_save(ci)
		"bag":
			_draw_bag(ci)
		_:
			_draw_main(ci)

func _draw_list_box(ci: CanvasItem, r: Rect2, items: Array, at: int) -> void:
	_box(ci, r)
	for i in items.size():
		var y := r.position.y + 7 + i * 11
		T.draw(ci, (">" if i == at else " ") + String(items[i]), Vector2(r.position.x + 4, y), C3)

func _draw_msg(ci: CanvasItem, lines: Array) -> void:
	var box := Rect2(0, 100, 160, 44)
	_box(ci, box)
	for i in mini(3, lines.size()):
		T.draw(ci, lines[i], Vector2(7, 106 + i * 11), C3)

func _draw_main(ci: CanvasItem) -> void:
	_draw_list_box(ci, Rect2(84, 0, 76, 14 + MAIN.size() * 11), MAIN, cur)
	var info := Rect2(0, 100, 84, 44)
	_box(ci, info)
	T.draw(ci, "G%6d" % Game.gold, Vector2(6, 107), C3)
	T.draw(ci, "T %s" % SaveGame.format_time(int(Game.play_time)), Vector2(6, 118), C3)
	T.draw(ci, "MON %3d" % Game.owned_species.size(), Vector2(6, 129), C2)

func _draw_party(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 160, 144), C0)
	for i in Game.party.size():
		var b = Game.party[i]
		var r := Rect2(0, i * 44, 160, 44)
		_box(ci, r)
		_sprite(ci, b, Rect2(6, r.position.y + 5, 34, 34))
		var col := C3 if b.hp > 0 else C1
		if i == cur and state == "party":
			T.draw(ci, ">", Vector2(3, r.position.y + 18), C3)
		T.draw(ci, b.name.substr(0, 9), Vector2(44, r.position.y + 6), col)
		T.draw(ci, "Lv%2d" % b.level, Vector2(124, r.position.y + 6), C2)
		T.draw(ci, "H%3d/%3d" % [b.hp, b.max_hp], Vector2(56, r.position.y + 18), col)
		T.draw(ci, "M%3d/%3d" % [b.mp, b.max_mp], Vector2(56, r.position.y + 29), col)
		if b.poison > 0:
			T.draw(ci, "PSN", Vector2(132, r.position.y + 29), C2)
	if Game.party.is_empty():
		T.draw(ci, "NO MONSTERS", Vector2(36, 60), C3)

func _draw_status(ci: CanvasItem) -> void:
	var b = Game.party[sel]
	var sp: Dictionary = Data.db.species.get(b.species_id, {})
	ci.draw_rect(Rect2(0, 0, 160, 144), C0)
	_box(ci, Rect2(0, 0, 160, 144))
	if page == 0:
		_sprite(ci, b, Rect2(6, 6, 64, 64))
		T.draw(ci, b.name.substr(0, 10), Vector2(74, 7), C3)
		T.draw(ci, "Lv%d" % b.level, Vector2(74, 18), C3)
		T.draw(ci, E.family_name(String(b.family)).to_upper().substr(0, 10), Vector2(74, 29), C2)
		T.draw(ci, RANKS[clampi(int(sp.get("tier", 1)), 1, 6)], Vector2(74, 40), C2)
		if b.plus > 0:
			T.draw(ci, "+%d" % b.plus, Vector2(74, 51), C3)
		if b.poison > 0:
			T.draw(ci, "POISON", Vector2(106, 51), C2)
		for i in STAT_ROWS.size():
			var row: Array = STAT_ROWS[i]
			var x := 7 if i % 2 == 0 else 84
			var y := 76 + (i / 2) * 11
			var v = b.get(row[1])
			var txt := "%-3s%4d" % [row[0], v]
			if row[0] == "HP":
				txt = "HP %3d/%d" % [b.hp, v]
			elif row[0] == "MP":
				txt = "MP %3d/%d" % [b.mp, v]
			T.draw(ci, txt.substr(0, 9), Vector2(x, y), C3)
		var nxt := Field.exp_to_next(b)
		T.draw(ci, ("NEXT %d" % nxt) if nxt > 0 else "MAX LEVEL", Vector2(7, 112), C2)
		T.draw(ci, "<>MON  A:MORE", Vector2(7, 128), C1.lightened(0.4))
	elif page == 1:
		T.draw(ci, b.name.substr(0, 10) + " MOVES", Vector2(7, 6), C2)
		var y := 17
		for s in b.skills.slice(0, 12):
			var sk: Dictionary = Data.db.skills.get(s, {})
			var mp := int(sk.get("mp", 0))
			T.draw(ci, String(sk.get("name", s)).substr(0, 13), Vector2(7, y), C3)
			if mp > 0:
				T.draw(ci, "%2d" % mp, Vector2(136, y), C2)
			y += 10
	elif page == 2:
		T.draw(ci, b.name.substr(0, 10) + " PROFILE", Vector2(7, 6), C2)
		T.draw(ci, "BUILD", Vector2(7, 19), C2)
		T.draw(ci, Ind.build_text(b).to_upper(), Vector2(62, 19), C3)
		var q: Array = Ind.QUIRKS.get(b.quirk, Ind.QUIRKS["balanced"])
		T.draw(ci, "QUIRK", Vector2(7, 30), C2)
		T.draw(ci, String(q[0]).to_upper(), Vector2(62, 30), C3)
		if q[1] != "":
			T.draw(ci, "+%s -%s" % [Ind.STAT_NAMES[q[1]], Ind.STAT_NAMES[q[2]]], Vector2(62, 41), C2)
		T.draw(ci, "TALENT", Vector2(7, 52), C2)
		var tal: Dictionary = Ind.TALENTS.get(b.talent, {})
		T.draw(ci, String(tal.get("name", "NONE")).to_upper().substr(0, 12), Vector2(62, 52), C3 if not tal.is_empty() else C1.lightened(0.4))
		T.draw(ci, "POTENTIAL", Vector2(7, 67), C2)
		var ks := ["hp", "atk", "def", "mp", "agl", "int"]
		for i in ks.size():
			var x := 7 if i < 3 else 84
			var yy := 78 + (i % 3) * 11
			T.draw(ci, "%-3s %s" % [Ind.STAT_NAMES[ks[i]], Ind.grade(int(b.potential.get(ks[i], 7))).to_upper()], Vector2(x, yy), C3)
		T.draw(ci, "<>MON  A:MORE", Vector2(7, 128), C1.lightened(0.4))
	else:
		T.draw(ci, b.name.substr(0, 10) + " TRAITS", Vector2(7, 6), C2)
		var lines := []
		var trs: Array = Data.db.traits_for(b.species_id).duplicate()
		var tal2: Dictionary = Ind.talent_trait(b)
		if not tal2.is_empty():
			trs.append(tal2)
		for t in trs:
			lines.append([String(t["name"]).to_upper(), C3])
			for w in T.wrap(String(t.get("desc", "")), 18).slice(0, 3):
				lines.append([w, C2])
		var y2 := 18
		for ln in lines.slice(0, 12):
			T.draw(ci, ln[0], Vector2(7, y2), ln[1])
			y2 += 10

func _draw_bag(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 160, 144), C0)
	_box(ci, Rect2(0, 0, 160, 100))
	T.draw(ci, "BAG", Vector2(7, 6), C2)
	var items := _items()
	if items.is_empty():
		T.draw(ci, "EMPTY", Vector2(14, 22), C3)
	for i in items.size():
		var it: Dictionary = Data.db.items[items[i]]
		T.draw(ci, ("> " if i == cur else "  ") + String(it["name"]).substr(0, 10), Vector2(7, 19 + i * 11), C3)
		T.draw(ci, "x%2d" % int(Game.inventory[items[i]]), Vector2(128, 19 + i * 11), C3)
	_box(ci, Rect2(0, 100, 160, 44))
	if not items.is_empty() and state == "bag":
		var it: Dictionary = Data.db.items[items[mini(cur, items.size() - 1)]]
		var desc := {"heal": "Restores some HP.", "cure": "Cures poison.", "meat": "Wild monsters love it. Helps them join you."}
		var lines := T.wrap(desc.get(it.get("kind", ""), ""), 18)
		for i in mini(3, lines.size()):
			T.draw(ci, lines[i], Vector2(7, 106 + i * 11), C3)

func _draw_save(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 160, 144), C0)
	_box(ci, Rect2(0, 0, 160, 100))
	T.draw(ci, "SAVE GAME", Vector2(7, 6), C2)
	for i in 3:
		var y := 20 + i * 26
		T.draw(ci, ("> " if i == cur else "  ") + "SLOT %d" % (i + 1), Vector2(7, y), C3)
		T.draw(ci, SaveGame.describe(i + 1, 17, true), Vector2(23, y + 10), C2)
	_box(ci, Rect2(0, 100, 160, 44))
	T.draw(ci, "The game also", Vector2(7, 106), C3)
	T.draw(ci, "autosaves as you", Vector2(7, 117), C3)
	T.draw(ci, "travel.", Vector2(7, 128), C3)
