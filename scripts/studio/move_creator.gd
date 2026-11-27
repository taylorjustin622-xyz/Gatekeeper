## Move Creator: list, create, copy, delete and edit skills in data/skills.json.
## Fields shown depend on the move's kind. A live preview shows the numbers the battle
## engine will produce for each resistance level.
extends VBoxContainer

signal edit_anim(anim_id: String, move_name: String)

const UI = preload("res://scripts/ui/ui_kit.gd")
const F = preload("res://scripts/core/formulas.gd")

const KINDS := ["damage", "heal", "status", "buff", "debuff", "strike", "charge", "guard"]
const TARGETS := ["one_enemy", "all_enemies", "one_ally", "all_allies", "self"]
const ELEMENTS := ["none", "fire", "ice", "bolt", "wind", "blast", "sleep", "confuse",
		"poison", "paralyze", "surround", "weaken", "death"]
const DMG_TYPES := ["Spell", "Breath", "Slash"]
const STATUSES := ["sleep", "confuse", "poison"]
const ACCS := ["a", "b", "c", "d"]
const STATS := ["def", "agl"]
## Which optional rows each kind uses.
const KIND_ROWS := {
	"damage": ["element", "dmg_type", "power", "epower"],
	"heal": ["power", "epower"],
	"status": ["element", "status", "acc"],
	"buff": ["stat"],
	"debuff": ["element", "stat", "acc"],
	"strike": ["hits", "mult", "random"],
	"charge": [],
	"guard": ["priority"],
}

var skills: Array = []      # working copy, in file order
var cur := -1
var dirty := false
var loading := false

var list: ItemList
var status_lbl: Label
var preview: Label
var rows := {}               # row name -> HBoxContainer
var f := {}                  # field name -> control or [container, get, set, line]
var anim_ids: Array = []     # parallel to the Animation dropdown ("" = none)

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_build()
	_load_from_data()

# --- Building -----------------------------------------------------------------------------

func _build() -> void:
	list = ItemList.new()
	list.custom_minimum_size = Vector2(0, 150)
	list.item_selected.connect(_select)
	add_child(list)

	var bar := HBoxContainer.new()
	for spec in [["New", _new], ["Copy", _copy], ["Delete", _delete]]:
		var b := UI.button(spec[0], spec[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(b)
	add_child(bar)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 6)
	scroll.add_child(form)

	f["name"] = LineEdit.new()
	f["name"].max_length = 10
	f["name"].text_changed.connect(func(_t): _changed())
	form.add_child(UI.row("Name", f["name"]))
	f["id"] = UI.label("", 13, UI.ACCENT)
	form.add_child(UI.row("ID", f["id"]))

	_opt(form, "kind", "Kind", KINDS)
	_opt(form, "target", "Target", TARGETS)
	_step(form, "mp", "MP cost", 0, 99, 1)
	_opt(form, "element", "Element", ELEMENTS)
	_opt(form, "dmg_type", "Type", DMG_TYPES)
	_pair(form, "power", "Power", 0, 999)
	_pair(form, "epower", "Enemy pwr", 0, 999)
	_opt(form, "status", "Status", STATUSES)
	_opt(form, "acc", "Accuracy", ACCS)
	_opt(form, "stat", "Stat", STATS)
	_step(form, "hits", "Hits", 1, 8, 1)
	_pair(form, "mult", "ATK x a/b", 1, 16)
	var cb := CheckBox.new()
	cb.text = "random target each hit"
	cb.toggled.connect(func(_on): _changed())
	f["random"] = cb
	rows["random"] = UI.row("", cb)
	form.add_child(rows["random"])
	_step(form, "priority", "Speed bonus", 0, 2048, 256)

	var arow := HBoxContainer.new()
	f["anim"] = UI.option([])
	f["anim"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f["anim"].item_selected.connect(func(_i): _changed())
	arow.add_child(f["anim"])
	arow.add_child(UI.button("Edit", _edit_anim, 40))
	form.add_child(UI.row("Animation", arow))
	refresh_anims()

	preview = UI.label("", 14, UI.ACCENT)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(preview)

	status_lbl = UI.label("", 14, UI.ACCENT)
	add_child(status_lbl)
	var save := UI.button("SAVE MOVES", _save, 50)
	add_child(save)

func _opt(form: Control, key: String, caption: String, items: Array) -> void:
	var o := UI.option(items)
	o.item_selected.connect(func(_i): _changed(key == "kind"))
	f[key] = o
	rows[key] = UI.row(caption, o)
	form.add_child(rows[key])

func _step(form: Control, key: String, caption: String, lo: int, hi: int, step: int) -> void:
	var s := UI.stepper(lo, hi, step)
	s[3].text_submitted.connect(func(_t): _changed())
	s[3].text_changed.connect(func(_t): _changed())
	f[key] = s
	rows[key] = UI.row(caption, s[0])
	form.add_child(rows[key])

## Two steppers on one row, e.g. power base + random spread.
func _pair(form: Control, key: String, caption: String, lo: int, hi: int) -> void:
	var box := VBoxContainer.new()
	var a := UI.stepper(lo, hi, 1)
	var b := UI.stepper(0 if key != "mult" else lo, hi, 1)
	for s in [a, b]:
		s[3].text_submitted.connect(func(_t): _changed())
		s[3].text_changed.connect(func(_t): _changed())
		box.add_child(s[0])
	f[key] = [a, b]
	rows[key] = UI.row(caption, box)
	form.add_child(rows[key])

## Rebuild the Animation dropdown from Data; optionally link `select_id` to the current move.
func refresh_anims(select_id: String = "") -> void:
	anim_ids = [""]
	f["anim"].clear()
	f["anim"].add_item("(none)")
	for id in Data.db.anims:
		anim_ids.append(id)
		f["anim"].add_item(Data.db.anims[id].get("name", id))
	if cur >= 0 and cur < skills.size():
		var want: String = select_id if select_id != "" else skills[cur].get("anim", "")
		f["anim"].select(maxi(0, anim_ids.find(want)))
		if select_id != "" and skills[cur].get("anim", "") != select_id and anim_ids.has(select_id):
			_changed()

func _edit_anim() -> void:
	if cur < 0:
		return
	edit_anim.emit(skills[cur].get("anim", ""), skills[cur].get("name", ""))

# --- Data in/out --------------------------------------------------------------------------

func _load_from_data() -> void:
	skills = []
	for id in Data.db.skills:
		skills.append(Data.db.skills[id].duplicate(true))
	dirty = false
	_refresh_list()
	if not skills.is_empty():
		list.select(0)
		_select(0)

func _refresh_list() -> void:
	var keep := cur
	list.clear()
	for sk in skills:
		var tag := "%s  [%s]" % [sk.get("name", "?"), sk.get("kind", "?")]
		if int(sk.get("mp", 0)) > 0:
			tag += "  %dMP" % int(sk["mp"])
		list.add_item(tag)
	if keep >= 0 and keep < skills.size():
		list.select(keep)

func _select(i: int) -> void:
	cur = i
	loading = true
	var sk: Dictionary = skills[i]
	f["name"].text = sk.get("name", "")
	f["id"].text = sk.get("id", "")
	UI.select_text(f["kind"], sk.get("kind", "damage"))
	UI.select_text(f["target"], sk.get("target", "one_enemy"))
	f["mp"][2].call(int(sk.get("mp", 0)))
	UI.select_text(f["element"], sk.get("element", "none"))
	f["dmg_type"].select(clampi(int(sk.get("dmg_type", 1)) - 1, 0, 2))
	var p: Array = sk.get("power", [0, 0])
	var ep: Array = sk.get("enemy_power", p)
	f["power"][0][2].call(int(p[0]))
	f["power"][1][2].call(int(p[1]))
	f["epower"][0][2].call(int(ep[0]))
	f["epower"][1][2].call(int(ep[1]))
	UI.select_text(f["status"], sk.get("status", "sleep"))
	UI.select_text(f["acc"], sk.get("acc", "b"))
	UI.select_text(f["stat"], sk.get("stat", "def"))
	f["hits"][2].call(int(sk.get("hits", 1)))
	var m: Array = sk.get("mult", [1, 1])
	f["mult"][0][2].call(int(m[0]))
	f["mult"][1][2].call(int(m[1]))
	f["random"].button_pressed = bool(sk.get("random_targets", false))
	f["priority"][2].call(int(sk.get("priority", 0)))
	f["anim"].select(maxi(0, anim_ids.find(sk.get("anim", ""))))
	loading = false
	list.ensure_current_is_visible()
	_update_rows()
	_update_preview()

## Read the form back into the current skill. Only fields the kind uses are kept.
func _changed(kind_changed: bool = false) -> void:
	if loading or cur < 0:
		return
	var sk := {"id": skills[cur]["id"]}
	sk["name"] = f["name"].text.strip_edges()
	var kind: String = f["kind"].get_item_text(f["kind"].selected)
	sk["kind"] = kind
	sk["target"] = f["target"].get_item_text(f["target"].selected)
	sk["mp"] = f["mp"][1].call()
	var used: Array = KIND_ROWS[kind]
	if "element" in used:
		var el: String = f["element"].get_item_text(f["element"].selected)
		if el != "none":
			sk["element"] = el
	if "dmg_type" in used:
		sk["dmg_type"] = f["dmg_type"].selected + 1
	if "power" in used:
		sk["power"] = [f["power"][0][1].call(), f["power"][1][1].call()]
		sk["enemy_power"] = [f["epower"][0][1].call(), f["epower"][1][1].call()]
	if "status" in used:
		sk["status"] = f["status"].get_item_text(f["status"].selected)
	if "acc" in used:
		sk["acc"] = f["acc"].get_item_text(f["acc"].selected)
	if "stat" in used:
		sk["stat"] = f["stat"].get_item_text(f["stat"].selected)
	if "hits" in used:
		sk["hits"] = f["hits"][1].call()
		sk["mult"] = [f["mult"][0][1].call(), maxi(1, f["mult"][1][1].call())]
		if f["random"].button_pressed:
			sk["random_targets"] = true
	if "priority" in used:
		sk["guard"] = "dodge"
		sk["priority"] = f["priority"][1].call()
	var aid: String = anim_ids[f["anim"].selected] if f["anim"].selected >= 0 else ""
	if aid != "":
		sk["anim"] = aid
	skills[cur] = sk
	dirty = true
	status_lbl.text = "Unsaved changes"
	if kind_changed:
		_update_rows()
	list.set_item_text(cur, "%s  [%s]%s" % [sk["name"], kind, ("  %dMP" % sk["mp"]) if sk["mp"] > 0 else ""])
	_update_preview()

func _update_rows() -> void:
	var kind: String = f["kind"].get_item_text(f["kind"].selected)
	var used: Array = KIND_ROWS[kind]
	for key in ["element", "dmg_type", "power", "epower", "status", "acc", "stat", "hits", "mult", "random", "priority"]:
		rows[key].visible = key in used

func _update_preview() -> void:
	if cur < 0:
		preview.text = ""
		return
	var sk: Dictionary = skills[cur]
	var lines := []
	match sk.get("kind", ""):
		"damage":
			var p: Array = sk.get("power", [0, 0])
			var t := int(sk.get("dmg_type", 1))
			var parts := []
			for r in 4:
				parts.append("%d-%d" % [F.resist_scale(int(p[0]), t, r), F.resist_scale(int(p[0]) + int(p[1]), t, r)])
			lines.append("Damage by target resist 0/1/2/3:")
			lines.append("  " + " / ".join(parts))
		"heal":
			var p: Array = sk.get("power", [0, 0])
			lines.append("Heals %d-%d HP." % [int(p[0]), int(p[0]) + int(p[1])])
		"status", "debuff":
			var parts := []
			for r in 4:
				parts.append("%d%%" % int(round(F.status_chance(sk.get("acc", "b"), r) * 100.0 / 256.0)))
			lines.append("Hit chance by resist 0/1/2/3:")
			lines.append("  " + " / ".join(parts))
		"strike":
			var m: Array = sk.get("mult", [1, 1])
			lines.append("%d hit(s) at %d/%d ATK (%.0f%% total)." % [int(sk.get("hits", 1)), int(m[0]), int(m[1]),
				100.0 * int(sk.get("hits", 1)) * int(m[0]) / maxf(1, int(m[1]))])
		"buff":
			lines.append("Raises %s by half its base (caps: DEF 4x, AGL 2x)." % sk.get("stat", "def").to_upper())
		"charge":
			lines.append("Next normal hit does about 2.5x damage.")
		"guard":
			lines.append("Dodges 50% of attacks this turn; acts first.")
	var users := []
	for id in Data.db.species:
		if sk["id"] in Data.db.species[id].get("skills", []):
			users.append(Data.db.species[id]["name"])
	lines.append("Known by: " + (", ".join(users) if not users.is_empty() else "nobody yet"))
	preview.text = "\n".join(lines)

# --- Actions ------------------------------------------------------------------------------

func _unique_id(base: String) -> String:
	var id := base.to_lower().replace(" ", "_")
	var ids := skills.map(func(s): return s["id"])
	if not id in ids:
		return id
	var n := 2
	while "%s_%d" % [id, n] in ids:
		n += 1
	return "%s_%d" % [id, n]

func _new() -> void:
	skills.append({"id": _unique_id("new_move"), "name": "NewMove", "kind": "damage", "target": "one_enemy",
		"mp": 2, "element": "fire", "dmg_type": 1, "power": [8, 4], "enemy_power": [8, 4]})
	cur = skills.size() - 1
	_after_add()

func _copy() -> void:
	if cur < 0:
		return
	var sk: Dictionary = skills[cur].duplicate(true)
	sk["id"] = _unique_id(sk["id"] + "_copy")
	sk["name"] = (String(sk["name"]) + "2").substr(0, 10)
	skills.insert(cur + 1, sk)
	cur += 1
	_after_add()

func _after_add() -> void:
	dirty = true
	_refresh_list()
	list.select(cur)
	_select(cur)
	list.ensure_current_is_visible()
	status_lbl.text = "Unsaved changes"

func _delete() -> void:
	if cur < 0:
		return
	var id: String = skills[cur]["id"]
	for sid in Data.db.species:
		if id in Data.db.species[sid].get("skills", []):
			status_lbl.text = "Can't delete: %s knows it." % Data.db.species[sid]["name"]
			return
	skills.remove_at(cur)
	cur = mini(cur, skills.size() - 1)
	dirty = true
	_refresh_list()
	if cur >= 0:
		list.select(cur)
		_select(cur)
	status_lbl.text = "Deleted. Unsaved changes"

func _save() -> void:
	var names := {}
	for sk in skills:
		if String(sk["name"]).is_empty():
			status_lbl.text = "Every move needs a name."
			return
		if names.has(sk["name"]):
			status_lbl.text = "Two moves are named %s." % sk["name"]
			return
		names[sk["name"]] = true
	var err: String = Data.save_json("skills.json", {"skills": skills})
	if err != "":
		status_lbl.text = err
		return
	Data.reload()
	dirty = false
	status_lbl.text = "Saved %d moves." % skills.size()
