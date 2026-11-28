## Move Creator: build moves from the effect library (data/skills.json).
## A move = type, target, element, MP, power (or ATK multiplier and hits) + a list of
## effects, each with its own chance and value. Search, New/Copy/Delete, animation link,
## live summary, and a data check before anything is saved.
extends VBoxContainer

signal edit_anim(anim_id: String, move_name: String)

const UI = preload("res://scripts/ui/ui_kit.gd")
const F = preload("res://scripts/core/formulas.gd")
const E = preload("res://scripts/core/effects.gd")
const DB = preload("res://scripts/core/data_db.gd")
const AI = preload("res://scripts/core/ai.gd")

const SPEEDS := ["normal", "fast (+1024)", "first (+1536)"]
const SPEED_VALUES := [0, 1024, 1536]

var skills: Array = []      # working copy, in file order
var cur := -1
var dirty := false
var loading := false

var list: ItemList
var search: LineEdit
var shown: Array = []       # list row -> index in skills
var status_lbl: Label
var preview: Label
var rows := {}
var f := {}
var anim_ids: Array = []
var effects_box: VBoxContainer
var add_group: BigOption
var add_effect: BigOption
var group_effects: Array = []

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_build()
	_load_from_data()

# --- Building -----------------------------------------------------------------------------

func _build() -> void:
	search = LineEdit.new()
	search.placeholder_text = "Search moves..."
	search.clear_button_enabled = true
	search.text_changed.connect(func(_t): _refresh_list())
	add_child(search)

	list = ItemList.new()
	list.custom_minimum_size = Vector2(0, 130)
	list.item_selected.connect(func(i): _select(shown[i]))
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
	f["name"].max_length = 13
	f["name"].text_changed.connect(func(_t): _changed())
	form.add_child(UI.row("Name", f["name"]))
	f["desc"] = LineEdit.new()
	f["desc"].max_length = 60
	f["desc"].placeholder_text = "Short description"
	f["desc"].text_changed.connect(func(_t): _changed())
	form.add_child(UI.row("About", f["desc"]))
	f["id"] = UI.label("", 13, UI.ACCENT)
	form.add_child(UI.row("ID", f["id"]))

	_opt(form, "type", "Type", E.TYPES)
	_opt(form, "target", "Target", E.TARGETS)
	_opt(form, "element", "Element", E.ELEMENTS)
	_step(form, "mp", "MP cost", 0, 255, 1)
	_pair(form, "power", "Power", 0, 999)
	_pair(form, "epower", "Enemy pwr", 0, 999)
	_pair(form, "mult", "ATK x a/b", 1, 16)
	_step(form, "hits", "Hits", 1, 8, 1)
	_opt(form, "speed", "Speed", SPEEDS)
	var air := CheckBox.new()
	air.text = "airborne"
	air.tooltip_text = "Grounded by Gravity"
	air.toggled.connect(func(_on): _changed())
	f["airborne"] = air
	form.add_child(UI.row("", air))

	var arow := HBoxContainer.new()
	f["anim"] = UI.option([])
	f["anim"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f["anim"].item_selected.connect(func(_i): _changed())
	arow.add_child(f["anim"])
	arow.add_child(UI.button("Edit", _edit_anim, 40))
	form.add_child(UI.row("Animation", arow))
	refresh_anims()

	form.add_child(UI.label("EFFECTS", 16))
	effects_box = VBoxContainer.new()
	effects_box.add_theme_constant_override("separation", 4)
	form.add_child(effects_box)
	var addrow := HBoxContainer.new()
	add_group = UI.option(E.GROUP_ORDER)
	add_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_group.item_selected.connect(func(_i): _fill_effect_picker())
	add_effect = UI.option([])
	add_effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addrow.add_child(add_group)
	addrow.add_child(add_effect)
	form.add_child(addrow)
	form.add_child(UI.button("+ Add effect", _add_effect, 44))
	_fill_effect_picker()

	preview = UI.label("", 14, UI.ACCENT)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(preview)

	status_lbl = UI.label("", 14, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	add_child(UI.button("SAVE MOVES", _save, 50))

func _opt(form: Control, key: String, caption: String, items: Array) -> void:
	var o := UI.option(items)
	o.item_selected.connect(func(_i): _changed(true))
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

func _fill_effect_picker() -> void:
	add_effect.clear()
	group_effects = []
	var g: String = add_group.get_item_text(add_group.selected)
	for id in E.LIB:
		if E.LIB[id]["group"] == g:
			group_effects.append(id)
			add_effect.add_item(E.LIB[id]["label"])

# --- Data in/out --------------------------------------------------------------------------

func _load_from_data() -> void:
	skills = []
	for id in Data.db.skills:
		skills.append(Data.db.skills[id].duplicate(true))
	dirty = false
	_refresh_list()
	if not skills.is_empty():
		_select(0)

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
	if cur >= 0:
		edit_anim.emit(skills[cur].get("anim", ""), skills[cur].get("name", ""))

func _row_text(sk: Dictionary) -> String:
	var t := "%s  [%s]" % [sk.get("name", "?"), sk.get("type", "?")]
	if int(sk.get("mp", 0)) > 0:
		t += " %dMP" % int(sk["mp"])
	if String(sk.get("signature", "")) != "":
		t += "  SIG: %s" % Data.db.species.get(sk["signature"], {}).get("name", sk["signature"])
	return t

func _refresh_list() -> void:
	list.clear()
	shown = []
	var q := search.text.strip_edges().to_lower()
	for i in skills.size():
		var sk: Dictionary = skills[i]
		if q != "" and not (String(sk.get("name", "")).to_lower().contains(q) or String(sk.get("type", "")).contains(q) \
				or String(sk.get("desc", "")).to_lower().contains(q)):
			continue
		shown.append(i)
		list.add_item(_row_text(sk))
		if i == cur:
			list.select(shown.size() - 1)

func _select(i: int) -> void:
	cur = i
	loading = true
	var sk: Dictionary = skills[i]
	f["name"].text = sk.get("name", "")
	f["desc"].text = sk.get("desc", "")
	f["id"].text = sk.get("id", "")
	UI.select_text(f["type"], sk.get("type", "magic"))
	UI.select_text(f["target"], sk.get("target", "one_enemy"))
	UI.select_text(f["element"], sk.get("element", "none"))
	f["mp"][2].call(int(sk.get("mp", 0)))
	var p: Array = sk.get("power", [0, 0])
	var ep: Array = sk.get("enemy_power", p)
	f["power"][0][2].call(int(p[0]))
	f["power"][1][2].call(int(p[1]))
	f["epower"][0][2].call(int(ep[0]))
	f["epower"][1][2].call(int(ep[1]))
	var m: Array = sk.get("mult", [1, 1])
	f["mult"][0][2].call(int(m[0]))
	f["mult"][1][2].call(int(m[1]))
	f["hits"][2].call(int(sk.get("hits", 1)))
	f["speed"].select(maxi(0, SPEED_VALUES.find(int(sk.get("priority", 0)))))
	f["airborne"].button_pressed = bool(sk.get("airborne", false))
	f["anim"].select(maxi(0, anim_ids.find(sk.get("anim", ""))))
	loading = false
	var idx := shown.find(i)
	if idx >= 0:
		list.select(idx)
		list.ensure_current_is_visible()
	_update_rows()
	_rebuild_effects()
	_update_preview()

## Read the form back into the current move.
func _changed(layout: bool = false) -> void:
	if loading or cur < 0:
		return
	var old: Dictionary = skills[cur]
	var sk := {"id": old["id"], "name": f["name"].text.strip_edges(), "desc": f["desc"].text.strip_edges()}
	if String(old.get("signature", "")) != "":
		sk["signature"] = old["signature"]   # set from the Monster Creator
	var type: String = f["type"].get_item_text(f["type"].selected)
	sk["type"] = type
	sk["element"] = f["element"].get_item_text(f["element"].selected)
	sk["target"] = f["target"].get_item_text(f["target"].selected)
	sk["mp"] = f["mp"][1].call()
	if type == "physical":
		sk["mult"] = [f["mult"][0][1].call(), maxi(1, f["mult"][1][1].call())]
		if f["hits"][1].call() > 1:
			sk["hits"] = f["hits"][1].call()
	else:
		var pw := [f["power"][0][1].call(), f["power"][1][1].call()]
		var ep := [f["epower"][0][1].call(), f["epower"][1][1].call()]
		if pw[0] + pw[1] > 0:
			sk["power"] = pw
			if ep != pw:
				sk["enemy_power"] = ep
	if sk["target"] == "random_enemies" and not sk.has("hits"):
		sk["hits"] = f["hits"][1].call()
	var pr: int = SPEED_VALUES[f["speed"].selected]
	if pr > 0:
		sk["priority"] = pr
	if f["airborne"].button_pressed:
		sk["airborne"] = true
	var aid: String = anim_ids[f["anim"].selected] if f["anim"].selected >= 0 else ""
	if aid != "":
		sk["anim"] = aid
	sk["effects"] = old.get("effects", [])
	skills[cur] = sk
	_mark_dirty()
	if layout:
		_update_rows()
	var idx := shown.find(cur)
	if idx >= 0:
		list.set_item_text(idx, _row_text(sk))
	_update_preview()

func _mark_dirty() -> void:
	dirty = true
	status_lbl.text = "Unsaved changes"

func _update_rows() -> void:
	var physical: bool = f["type"].get_item_text(f["type"].selected) == "physical"
	var tgt: String = f["target"].get_item_text(f["target"].selected)
	rows["power"].visible = not physical
	rows["epower"].visible = not physical
	rows["mult"].visible = physical
	rows["hits"].visible = physical or tgt == "random_enemies"

# --- Effects list -------------------------------------------------------------------------

func _rebuild_effects() -> void:
	for c in effects_box.get_children():
		c.queue_free()
	if cur < 0:
		return
	var effs: Array = skills[cur].get("effects", [])
	if effs.is_empty():
		effects_box.add_child(UI.label("No effects. Pick one below and tap + Add effect.", 13, UI.ACCENT))
	for i in effs.size():
		effects_box.add_child(_effect_row(i, effs[i]))

func _effect_row(i: int, e: Dictionary) -> Control:
	var d := E.info(e.get("id", ""))
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI.PANEL
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	var title := UI.label("%s · %s" % [d.get("group", "?"), d.get("label", e.get("id", "?"))], 15)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(title)
	var x := UI.button("X", func(): _remove_effect(i), 36)
	x.custom_minimum_size.x = 40
	top.add_child(x)
	v.add_child(top)
	if d.get("chance", false):
		var s := UI.stepper(0, 100, 5)
		s[2].call(int(e.get("chance", d.get("def_chance", 100))))
		var setc := func(_t):
			e["chance"] = s[1].call()
			_mark_dirty()
			_update_preview()
		s[3].text_changed.connect(setc)
		s[3].text_submitted.connect(setc)
		v.add_child(UI.row("Chance %", s[0]))
	var vk: String = d.get("value", "")
	if vk == "family" or vk == "status" or vk == "element":
		var opts: Array = E.FAMILIES if vk == "family" else (E.AILMENTS if vk == "status" else E.ELEMENTS.slice(1))
		var o := UI.option(opts.map(func(x): return E.family_name(x)) if vk == "family" else opts)
		o.select(maxi(0, opts.find(String(e.get("value", opts[0])))))
		o.item_selected.connect(func(k):
			e["value"] = opts[k]
			_mark_dirty()
			_update_preview())
		v.add_child(UI.row(vk.capitalize(), o))
	elif vk != "":
		var s2 := UI.stepper(0, 999, 1)
		s2[2].call(int(e.get("value", d.get("def_value", 1))))
		var setv := func(_t):
			e["value"] = s2[1].call()
			_mark_dirty()
			_update_preview()
		s2[3].text_changed.connect(setv)
		s2[3].text_submitted.connect(setv)
		v.add_child(UI.row(vk.capitalize(), s2[0]))
	return panel

func _add_effect() -> void:
	if cur < 0 or add_effect.selected < 0:
		return
	var id: String = group_effects[add_effect.selected]
	var effs: Array = skills[cur].get("effects", [])
	for e in effs:
		if e.get("id", "") == id:
			status_lbl.text = "This move already has that effect."
			return
	effs.append(E.default_entry(id))
	skills[cur]["effects"] = effs
	_mark_dirty()
	_rebuild_effects()
	_update_preview()

func _remove_effect(i: int) -> void:
	var effs: Array = skills[cur].get("effects", [])
	if i < effs.size():
		effs.remove_at(i)
	_mark_dirty()
	_rebuild_effects()
	_update_preview()

# --- Summary ------------------------------------------------------------------------------

func _update_preview() -> void:
	if cur < 0:
		preview.text = ""
		return
	var sk: Dictionary = skills[cur]
	var lines := []
	var tgt_words := {"one_enemy": "one foe", "all_enemies": "all foes", "random_enemies": "random foes",
		"one_ally": "one ally", "all_allies": "the party", "self": "itself", "anyone": "anyone", "none": "the field"}
	var head: String = "%s · %s · %d MP" % [String(sk.get("type", "")).capitalize(),
		tgt_words.get(sk.get("target", ""), "?"), int(sk.get("mp", 0))]
	if sk.get("element", "none") != "none":
		head += " · " + String(sk["element"]).capitalize()
	lines.append(head)
	if E.deals_damage(sk):
		if sk.get("type", "") == "physical":
			var m: Array = sk.get("mult", [1, 1])
			var hits := int(sk.get("hits", 1))
			lines.append("Hits %dx at %d/%d ATK (%.0f%% total)." % [hits, int(m[0]), int(m[1]),
				100.0 * hits * int(m[0]) / maxf(1, int(m[1]))])
		elif sk.has("power"):
			var p: Array = sk["power"]
			var t := E.dmg_table_type(sk)
			var parts := []
			for r in 4:
				parts.append("%d-%d" % [F.resist_scale(int(p[0]), t, r), F.resist_scale(int(p[0]) + int(p[1]), t, r)])
			lines.append("Damage by resist 0/1/2/3: " + " / ".join(parts))
	for e in sk.get("effects", []):
		lines.append("• " + E.describe(e))
	if not AI.usable_in_battle(sk):
		lines.append("(Not used in battle: passive or overworld.)")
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
	skills.append({"id": _unique_id("new_move"), "name": "NewMove", "desc": "", "type": "magic", "element": "fire",
		"target": "one_enemy", "mp": 2, "power": [8, 4], "effects": []})
	cur = skills.size() - 1
	_after_add()

func _copy() -> void:
	if cur < 0:
		return
	var sk: Dictionary = skills[cur].duplicate(true)
	sk["id"] = _unique_id(sk["id"] + "_copy")
	sk["name"] = (String(sk["name"]) + "2").substr(0, 13)
	skills.insert(cur + 1, sk)
	cur += 1
	_after_add()

func _after_add() -> void:
	search.text = ""
	_mark_dirty()
	_refresh_list()
	_select(cur)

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
	_mark_dirty()
	_refresh_list()
	if cur >= 0:
		_select(cur)

func _save() -> void:
	# Check the edited moves against everything else before writing anything.
	var check = Data.db.clone_refs()
	check.skills = {}
	for sk in skills:
		check.skills[sk["id"]] = sk
	var problems: Array = check.validate()
	if not problems.is_empty():
		status_lbl.text = "Not saved. Fix first:\n- " + "\n- ".join(problems.slice(0, 4))
		return
	var err: String = Data.save_json("skills.json", {"skills": skills})
	if err != "":
		status_lbl.text = err
		return
	Data.reload()
	dirty = false
	status_lbl.text = "Saved %d moves. Data check passed." % skills.size()
