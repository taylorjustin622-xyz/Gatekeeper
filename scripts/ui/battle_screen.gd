## Playable 3v3 test battle. Laid out in 160x288 "units" and drawn at 2x on the 320x576
## screen, so text and boxes are chunky while 64px monsters (32 units) show every pixel.
## Top half is the battle view; bottom half holds touch controls (D-pad, A, B).
## Keyboard: arrows, Z/Enter = A, X/Esc = B.
extends Node2D

const T = preload("res://scripts/ui/pixel_text.gd")
const A = preload("res://scripts/core/anim.gd")
const AI = preload("res://scripts/core/ai.gd")
const E = preload("res://scripts/core/effects.gd")
const Battler = preload("res://scripts/core/battler.gd")
const BattleEngine = preload("res://scripts/core/battle_engine.gd")

# 4-colour UI palette (darkest -> lightest).
const C0 := Color8(15, 26, 32)
const C1 := Color8(46, 74, 82)
const C2 := Color8(139, 176, 160)
const C3 := Color8(232, 240, 216)

const BTN := {
	"up": Rect2(28, 178, 24, 24), "down": Rect2(28, 226, 24, 24),
	"left": Rect2(4, 202, 24, 24), "right": Rect2(52, 202, 24, 24),
	"a": Rect2(122, 188, 32, 32), "b": Rect2(84, 212, 32, 32),
	"menu": Rect2(108, 262, 48, 18),
}
const MSG_DELAY := 0.9

var eng
var sprites := {}            # species_id -> Texture2D
var disp_hp := [[], []]      # shown HP per side/slot, updated as events play
var disp_mp := [[], []]
var fainted := [[], []]
var flash := {}              # "side:slot" -> seconds left

var state := "msgs"          # msgs, main, plan, cmd_action, cmd_skill, cmd_target, item, item_target, recruit, after
var queue: Array = []
var log_lines: Array = []
var msg_timer := 0.0
var after_msgs := "main"

var plan := "charge"
var cursor := 0
var menu: Array = []         # [label, value] pairs for the current list menu
var cmd_slot := 0
var commands := {}
var pending := {}            # command or item being built
var pressed := {}

# Move animation playback
var cur_anim = null          # anim dictionary while playing
var anim_tex: Array = []
var anim_frame := 0
var anim_tick := 0.0
var anim_targets: Array = []

const UNIT := 2   # screen pixels per layout unit

func _ready() -> void:
	Game.set_mode("pixel")
	Game.counting = true
	scale = Vector2(UNIT, UNIT)
	for id in Data.db.species:
		sprites[id] = Data.texture(Data.db.species[id]["sprite"])
		if sprites[id]:
			sprite_top[id] = sprites[id].get_image().get_used_rect().position.y
	if Game.party.is_empty():
		for id in ["cinderling", "blobbit", "bristlehog"]:
			var b = Battler.from_species(Data.db.species[id], 5, Game.rng)
			Game.party.append(b)
			Game.owned_species[id] = true
	new_battle()

var from_walk := false

func new_battle() -> void:
	from_walk = not Game.pending_foes.is_empty()
	var foes := []
	if from_walk:
		# overworld battle: party keeps its HP/MP
		for f in Game.pending_foes:
			if Data.db.species.has(f["species"]):
				foes.append(Battler.from_species(Data.db.species[f["species"]], int(f["level"]), Game.rng, true))
	else:
		for b in Game.party:
			b.hp = b.max_hp
			b.mp = b.max_mp
			b.poison = 0
		var ids: Array = Data.db.species.keys()
		for i in 1 + Game.rng.rand(3):
			var lv: int = 3 + Game.rng.rand(4)
			foes.append(Battler.from_species(Data.db.species[Game.rng.pick(ids)], lv, Game.rng, true))
	var seen := {}
	for f in foes:
		seen[f.species_id] = int(seen.get(f.species_id, 0)) + 1
		Game.seen_species[f.species_id] = true
	var used := {}
	for f in foes:
		if seen[f.species_id] > 1:
			var n := int(used.get(f.species_id, 0))
			f.name = f.name + "ABC"[n]
			used[f.species_id] = n + 1
	eng = BattleEngine.new()
	eng.setup(Data.db, Game.rng, Game.party, foes, Game.owned_species)
	for side in 2:
		disp_hp[side] = []
		disp_mp[side] = []
		fainted[side] = []
		for b in eng.side_list(side):
			disp_hp[side].append(b.hp)
			disp_mp[side].append(b.mp)
			fainted[side].append(false)
	log_lines = []
	play(eng.start(), "main")

# --- Event playback -----------------------------------------------------------------------

func play(events: Array, next_state: String) -> void:
	queue += events
	after_msgs = next_state
	state = "msgs"
	msg_timer = 0.0
	_advance()

func _advance() -> void:
	while not queue.is_empty():
		var e: Dictionary = queue.pop_front()
		match e["t"]:
			"msg":
				for line in T.wrap(e["text"], 18):
					log_lines.append(line)
				while log_lines.size() > 4:
					log_lines.pop_front()
				msg_timer = MSG_DELAY
				queue_redraw()
				return
			"hp":
				disp_hp[e["side"]][e["slot"]] = e["hp"]
			"mp":
				disp_mp[e["side"]][e["slot"]] = e["mp"]
			"hit":
				flash["%d:%d" % [e["side"], e["slot"]]] = 0.4
			"anim":
				if Data.db.anims.has(e["id"]) and not e["targets"].is_empty():
					cur_anim = Data.db.anims[e["id"]]
					anim_tex = A.frame_textures(cur_anim)
					anim_frame = 0
					anim_tick = 0.0
					anim_targets = e["targets"]
					queue_redraw()
					return
			"faint":
				fainted[e["side"]][e["slot"]] = true
			"revive":
				fainted[e["side"]][e["slot"]] = false
			"end":
				after_msgs = "recruit" if eng.result == "win" and eng.recruit != null else "after"
	_enter(after_msgs)

func _enter(s: String) -> void:
	state = s
	cursor = 0
	match s:
		"main":
			menu = [["FIGHT", "fight"], ["PLAN", "plan"], ["ITEM", "item"], ["RUN", "run"]]
		"plan":
			menu = [["CHARGE", "charge"], ["MIXED", "mixed"], ["CAUTIOUS", "cautious"], ["COMMAND", "command"]]
			cursor = maxi(0, ["charge", "mixed", "cautious", "command"].find(plan))
		"item":
			menu = []
			for id in Game.inventory:
				if int(Game.inventory[id]) > 0:
					menu.append(["%-8s x%d" % [Data.db.items[id]["name"], Game.inventory[id]], id])
			menu.append(["BACK", ""])
		"recruit":
			menu = [["YES", true], ["NO", false]]
			log_lines = T.wrap("Let %s join?" % eng.recruit.name, 18)
		"after":
			menu = [["CONTINUE", "next"]] if from_walk else [["NEXT BATTLE", "next"]]
	queue_redraw()

func _process(delta: float) -> void:
	var dirty := false
	for k in flash.keys():
		flash[k] -= delta
		if flash[k] <= 0:
			flash.erase(k)
		dirty = true
	if cur_anim != null:
		anim_tick += delta * 30.0
		var dur := maxi(1, int(cur_anim["frames"][anim_frame].get("dur", 3)))
		if anim_tick >= dur:
			anim_tick -= dur
			anim_frame += 1
			if anim_frame >= anim_tex.size():
				_stop_anim()
				return
		queue_redraw()
	elif state == "msgs":
		msg_timer -= delta
		if msg_timer <= 0:
			_advance()
	if dirty:
		queue_redraw()

func _stop_anim() -> void:
	cur_anim = null
	anim_tex = []
	queue_redraw()
	_advance()

func _anim_fx() -> Dictionary:
	if cur_anim == null or anim_frame >= cur_anim["frames"].size():
		return {"flash": false, "shake": 0}
	var fr: Dictionary = cur_anim["frames"][anim_frame]
	return {"flash": bool(fr.get("flash", false)), "shake": int(fr.get("shake", 0))}

const SPRITE := 48     # units: the slot used for move animations and targeting
const GROUND := 101    # units: where every monster's feet stand
var sprite_top := {}   # species -> first non-empty row of its sprite (px), for the target arrow

## Enemies are spread evenly across the screen (1, 2 or 3 columns); sprites are drawn 1:1 at
## their body size (64/96/128 px), so big ones may overlap their neighbours a little.
func _enemy_cx(i: int) -> float:
	var n: int = maxi(1, eng.enemies.size())
	return 160.0 * (i + 0.5) / n

func _enemy_pos(i: int) -> Vector2:
	return Vector2(roundf(_enemy_cx(i) - SPRITE / 2.0), GROUND - SPRITE)

func _draw_anim() -> void:
	if cur_anim == null or anim_frame >= anim_tex.size():
		return
	var tex: Texture2D = anim_tex[anim_frame]
	var spots := []
	if cur_anim.get("place", "each") == "center":
		var side: int = anim_targets[0][0]
		spots.append(Vector2(64, 56) if side == 1 else Vector2(64, 1))
	else:
		for t in anim_targets:
			if t[0] == 1:
				spots.append(_enemy_pos(t[1]) + Vector2(8, 12))
			else:
				spots.append(Vector2(5 + t[1] * 51 + 8, 1))
	for p in spots:
		draw_texture_rect(tex, Rect2(p, Vector2(32, 32)), false)
	if _anim_fx()["flash"]:
		draw_rect(Rect2(0, 0, 160, 150), Color(C3, 0.6))

# --- Input --------------------------------------------------------------------------------

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_UP: _press("up")
			KEY_DOWN: _press("down")
			KEY_LEFT: _press("left")
			KEY_RIGHT: _press("right")
			KEY_Z, KEY_ENTER, KEY_SPACE: _press("a")
			KEY_X, KEY_ESCAPE, KEY_BACKSPACE: _press("b")
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = get_local_mouse_position()
		for bn in BTN:
			if BTN[bn].grow(4).has_point(p):
				if ev.pressed:
					pressed[bn] = true
					_press(bn)
				else:
					pressed.erase(bn)
		if not ev.pressed:
			pressed.clear()
		queue_redraw()

func _press(b: String) -> void:
	if b == "menu":
		if from_walk:
			_back_to_walk()
		else:
			Game.goto("res://scenes/launcher.tscn")
		return
	if state == "msgs":
		if b == "a" or b == "b":
			if cur_anim != null:
				_stop_anim()
			else:
				_advance()
		return
	var n := menu.size()
	var cols := 2 if state in ["main", "cmd_action"] else 1
	match b:
		"up":
			cursor = (cursor - cols + n) % n
		"down":
			cursor = (cursor + cols) % n
		"left":
			if cols == 2:
				cursor = cursor - 1 if cursor % 2 == 1 else cursor
		"right":
			if cols == 2 and cursor % 2 == 0 and cursor + 1 < n:
				cursor += 1
		"a":
			_choose(menu[cursor][1])
		"b":
			_back()
	queue_redraw()

func _back() -> void:
	match state:
		"plan", "item":
			_enter("main")
		"cmd_action":
			if cmd_slot > 0:
				_start_command(cmd_slot - 1)
			else:
				_enter("main")
		"cmd_skill", "cmd_target":
			_enter_cmd_action()
		"item_target":
			_enter("item")

func _choose(v) -> void:
	match state:
		"main":
			match v:
				"fight":
					if plan == "command":
						commands = {}
						_start_command(0)
					else:
						play(eng.play_turn(plan), "main")
				"plan":
					_enter("plan")
				"item":
					_enter("item")
				"run":
					play(eng.try_run(), "main")
		"plan":
			plan = v
			log_lines = ["Plan: " + plan.to_upper()]
			_enter("main")
		"cmd_action":
			match v:
				"attack":
					pending = {"kind": "attack"}
					_enter_targets(1)
				"defend":
					commands[_slot_of(cmd_slot)] = {"kind": "defend"}
					_next_command()
				"skills":
					_enter_cmd_skills()
		"cmd_skill":
			if v == "":
				_enter_cmd_action()
				return
			var sk: Dictionary = Data.db.skills[v]
			pending = {"kind": "skill", "skill": v}
			match sk.get("target", ""):
				"one_enemy":
					_enter_targets(1)
				"one_ally":
					_enter_targets(0, "cmd_target", E.has_effect(sk, "revive"))
				_:
					commands[_slot_of(cmd_slot)] = pending
					_next_command()
		"cmd_target":
			pending["target_side"] = v[0]
			pending["target_slot"] = v[1]
			commands[_slot_of(cmd_slot)] = pending
			_next_command()
		"item":
			if v == "":
				_enter("main")
				return
			pending = {"id": v}
			var side := 1 if Data.db.items[v]["kind"] == "meat" else 0
			_enter_targets(side, "item_target")
		"item_target":
			pending["side"] = v[0]
			pending["slot"] = v[1]
			Game.inventory[pending["id"]] = int(Game.inventory[pending["id"]]) - 1
			play(eng.play_turn(plan if plan != "command" else "mixed", {}, pending), "main")
		"recruit":
			if v:
				var m = eng.recruit
				m.side = 0
				m.hp = m.max_hp
				m.mp = m.max_mp
				m.poison = 0
				m.wildness = 120
				Game.owned_species[m.species_id] = true
				if Game.party.size() < 3:
					Game.party.append(m)
					log_lines = T.wrap("%s joined the party!" % m.name, 18)
				else:
					Game.farm.append(m)
					log_lines = T.wrap("%s was sent to the farm." % m.name, 18)
			else:
				log_lines = T.wrap("%s went away." % eng.recruit.name, 18)
			_enter("after")
		"after":
			if from_walk:
				_back_to_walk()
			else:
				new_battle()

## Back to the map. A beaten visible monster disappears; a lost battle wakes you at the start.
func _back_to_walk() -> void:
	var ent = Game.pending_foes[0].get("entity", "") if not Game.pending_foes.is_empty() else ""
	Game.pending_foes = []
	if eng.result == "win" and ent != "":
		Game.walk["beaten"][ent] = true
	if eng.result == "lose":
		for b in Game.party:
			b.hp = b.max_hp
			b.mp = b.max_mp
			b.poison = 0
		Game.walk["wiped"] = true
	for b in Game.party:
		if b.hp <= 0:
			b.hp = 1
	Game.goto("res://scenes/walk.tscn")

# --- Command plan -------------------------------------------------------------------------

func _living_party() -> Array:
	return eng.living(0)

func _slot_of(i: int) -> int:
	return _living_party()[i].slot

func _start_command(i: int) -> void:
	cmd_slot = i
	_enter_cmd_action()

func _enter_cmd_action() -> void:
	state = "cmd_action"
	cursor = 0
	menu = [["ATTACK", "attack"], ["SKILLS", "skills"], ["DEFEND", "defend"]]
	var b = _living_party()[cmd_slot]
	log_lines = ["%s:" % b.name, "What will it do?"]
	queue_redraw()

func _enter_cmd_skills() -> void:
	state = "cmd_skill"
	cursor = 0
	menu = []
	var b = _living_party()[cmd_slot]
	for sid in b.skills:
		var sk: Dictionary = Data.db.skills[sid]
		if AI.usable_in_battle(sk) and int(sk.get("mp", 0)) <= b.mp:
			menu.append(["%-10s%2d" % [sk["name"], int(sk.get("mp", 0))], sid])
	menu.append(["BACK", ""])
	queue_redraw()

func _enter_targets(side: int, st: String = "cmd_target", fallen_ok: bool = false) -> void:
	state = st
	cursor = 0
	menu = []
	for b in eng.side_list(side):
		if b.alive() or fallen_ok:
			menu.append(["%s" % b.name, [side, b.slot]])
	queue_redraw()

func _next_command() -> void:
	if cmd_slot + 1 < _living_party().size():
		_start_command(cmd_slot + 1)
	else:
		play(eng.play_turn("command", commands), "main")

# --- Drawing ------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(0, 0, 160, 288), C0)
	_draw_party_box()
	_draw_enemies()
	_draw_bottom_box()
	_draw_anim()
	_draw_controls()

func _box(r: Rect2) -> void:
	draw_rect(r, C0)
	draw_rect(r.grow(-1), C3, false, 1.0)
	draw_rect(r.grow(-3), C2, false, 1.0)

func _draw_party_box() -> void:
	_box(Rect2(0, 0, 160, 34))
	for i in eng.party.size():
		var b = eng.party[i]
		var x: int = 5 + i * 51
		var col := C3
		if disp_hp[0][i] <= 0:
			col = C1
		elif disp_hp[0][i] * 4 < b.max_hp:
			col = C2
		if flash.has("0:%d" % i) and int(flash["0:%d" % i] * 20) % 2 == 0:
			col = C1
		T.draw(self, b.name.substr(0, 6), Vector2(x, 5), col)
		T.draw(self, "H%3d" % disp_hp[0][i], Vector2(x, 14), col)
		T.draw(self, "M%3d" % disp_mp[0][i], Vector2(x, 23), col)

const ARENA_TOP := Color8(104, 128, 124)
const ARENA_LOW := Color8(70, 94, 92)

func _draw_enemies() -> void:
	# muted backdrop so dark monsters (black armour, shadows) stay readable
	draw_rect(Rect2(0, 34, 160, 70), ARENA_TOP)
	draw_rect(Rect2(0, 80, 160, 24), ARENA_LOW)
	draw_rect(Rect2(0, 80, 160, 1), Color(ARENA_TOP, 1).lightened(0.1))
	var n: int = eng.enemies.size()
	var shake: int = _anim_fx()["shake"]
	var jitter := Vector2(shake if anim_frame % 2 == 0 else -shake, 0)
	for i in n:
		if fainted[1][i]:
			continue
		var key := "1:%d" % i
		if flash.has(key) and int(flash[key] * 20) % 2 == 0:
			continue
		var b = eng.enemies[i]
		var tex: Texture2D = sprites.get(b.species_id)
		var cx := _enemy_cx(i) + jitter.x
		var head := float(GROUND - SPRITE)
		if tex:
			# drawn 1:1 at its own size, centred, feet on the ground line
			var sz := tex.get_size() / UNIT
			var top_left := Vector2(cx - sz.x / 2.0, GROUND - sz.y).round()
			draw_texture_rect(tex, Rect2(top_left, sz), false)
			head = top_left.y + float(sprite_top.get(b.species_id, 0)) / UNIT
		if state == "cmd_target" or state == "item_target":
			if menu.size() > cursor and menu[cursor][1] is Array and menu[cursor][1][0] == 1 \
					and menu[cursor][1][1] == i:
				T.draw(self, "v", Vector2(roundf(cx) - 4, maxf(35.0, head - 9)), C3)

func _draw_bottom_box() -> void:
	var r := Rect2(0, 104, 160, 46)
	_box(r)
	if state == "msgs":
		_draw_log()
		return
	match state:
		"main":
			if log_lines.is_empty() or log_lines.size() > 1:
				var counts := {}
				for e in eng.living(1):
					var base: String = Data.db.species[e.species_id]["name"]
					counts[base] = int(counts.get(base, 0)) + 1
				var lines := []
				for k in counts:
					lines.append(k if counts[k] == 1 else "%s x%d" % [k, counts[k]])
				_draw_lines(lines.slice(0, 2), Vector2(6, 109))
			else:
				_draw_lines(log_lines, Vector2(6, 109))
			_draw_grid_menu(Vector2(6, 129))
		"cmd_action":
			_draw_lines(log_lines, Vector2(6, 109))
			_draw_grid_menu(Vector2(6, 129))
		_:
			_draw_list_menu(Vector2(6, 109))

func _draw_log() -> void:
	_draw_lines(log_lines, Vector2(6, 109))
	if msg_timer > 0 and int(msg_timer * 4) % 2 == 0:
		T.draw(self, "v", Vector2(146, 142), C2)

func _draw_lines(lines: Array, pos: Vector2) -> void:
	for i in lines.size():
		T.draw(self, lines[i], pos + Vector2(0, i * 10), C3)

func _draw_grid_menu(pos: Vector2) -> void:
	for i in menu.size():
		var p := pos + Vector2((i % 2) * 76, (i / 2) * 10)
		T.draw(self, (">" if i == cursor else " ") + menu[i][0], p, C3 if i == cursor else C2)
	if state == "main":
		T.draw(self, plan.substr(0, 3).to_upper(), Vector2(128, 109), C1)

func _draw_list_menu(pos: Vector2) -> void:
	var top := clampi(cursor - 3, 0, maxi(0, menu.size() - 4))
	var pre: Array = []
	if state == "recruit":
		pre = log_lines
	_draw_lines(pre, pos)
	for i in range(top, mini(top + 4 - pre.size(), menu.size())):
		var p := pos + Vector2(0, (i - top + pre.size()) * 10)
		T.draw(self, (">" if i == cursor else " ") + String(menu[i][0]).substr(0, 17), p, C3 if i == cursor else C2)

func _draw_controls() -> void:
	draw_rect(Rect2(0, 150, 160, 138), C1)
	draw_rect(Rect2(0, 150, 160, 2), C0)
	# D-pad
	draw_rect(Rect2(28, 202, 24, 24), C0)
	for bn in ["up", "down", "left", "right"]:
		draw_rect(BTN[bn], C2 if pressed.has(bn) else C0)
	var arrows := {"up": "^", "down": "v", "left": "<", "right": ">"}
	for bn in arrows:
		T.draw(self, arrows[bn], BTN[bn].position + Vector2(8, 8), C3)
	for bn in ["a", "b"]:
		var r: Rect2 = BTN[bn]
		draw_circle(r.get_center(), 16, C2 if pressed.has(bn) else C0)
		T.draw(self, bn.to_upper(), r.get_center() - Vector2(4, 4), C3)
	T.draw(self, "GATEKEEPER", Vector2(40, 160), C2)
	T.draw(self, "PLAN:" + plan.to_upper(), Vector2(4, 267), C3)
	draw_rect(BTN["menu"], C2 if pressed.has("menu") else C0)
	T.draw(self, "MENU", BTN["menu"].position + Vector2(8, 5), C3)
