## Monster Creator (modelled on the old dev_tools.py): tabs Edit | Curves | Sim | VS | Census.
## Edit: species data (sprite, family, base stats + named growth curve per stat, resistances,
## moves). Curves: named growth curves with a draggable graph, shape builder and "scale to
## total". Sim: stats at any level. VS: two monsters side by side. Census: everyone ranked.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const E = preload("res://scripts/core/effects.gd")
const C = preload("res://scripts/core/curves.gd")
const DB = preload("res://scripts/core/data_db.gd")
const CurveGraph = preload("res://scripts/studio/curve_graph.gd")

const STATS := ["hp", "mp", "atk", "def", "agl", "int"]
const STAT_NAMES := {"hp": "HP", "mp": "MP", "atk": "ATK", "def": "DEF", "agl": "AGL", "int": "INT"}
const STAT_COLORS := {"hp": Color8(232, 96, 96), "mp": Color8(96, 140, 240), "atk": Color8(232, 150, 70),
	"def": Color8(90, 190, 110), "agl": Color8(80, 200, 200), "int": Color8(190, 110, 220)}
const RES_KEYS := ["fire", "ice", "bolt", "wind", "blast", "light", "earth", "sleep", "confuse", "poison",
	"paralyze", "surround", "weaken", "seal", "curse", "death"]
const RES_LEVELS := ["0 normal", "1 resist", "2 strong", "3 immune"]
const EXP_TYPES := ["1 fast", "2 normal", "3 slow", "4 very slow"]
const CRIT_TYPES := ["0 never", "1 rare", "2 normal", "3 often"]
const WILD_LEVELS := ["0 always joins", "1 very easy", "2 easy", "3 normal", "4 hard", "5 very hard", "6 rare", "7 never joins"]

var species: Array = []     # working copies (file order)
var curves: Array = []
var cur := -1
var cur_curve := -1
var loading := false
var dirty := false
var curves_dirty := false
var removed: Array = []     # species ids deleted this session

var pages := {}
var page_btns := {}
var status_lbl: Label
var f := {}
var list: ItemList
var search: LineEdit
var shown: Array = []
var sprite_rect: TextureRect
var sprite_paths: Array = []
var skills_box: VBoxContainer
var trait_ids: Array = []
var fam_trait_lbl: Label
var trait_desc: Label
var sigs_dirty := false
var add_skill: BigOption
var skill_ids: Array = []

# curves page
var curve_pick: BigOption
var curve_name: LineEdit
var graph
var shape_pick: BigOption
var shape_total: Array
var curve_info: Label
# sim / vs / census
var sim_pick: BigOption
var sim_level: HSlider
var sim_view: Control
var vs_a: BigOption
var vs_b: BigOption
var vs_level: HSlider
var vs_view: Control
var census_list: ItemList
var census_level: BigOption

signal edit_art(id: String)

func _edit_art() -> void:
	if cur < 0:
		return
	var id: String = species[cur]["id"]
	if dirty or not Data.db.species.has(id):
		_mark("Save this monster first, then edit its art.")
		return
	edit_art.emit(id)

func select_id(id: String) -> void:
	for i in species.size():
		if species[i]["id"] == id:
			cur = i
			_refresh_list()
			_select(i)
			return

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	visibility_changed.connect(func():
		if visible and f.has("sprite"):
			# Other tools (Pixel Forge) may have changed monsters; pick that up if we have no edits.
			if not dirty and not curves_dirty:
				_load()
				cur = clampi(cur, 0, species.size() - 1)
				_refresh_list()
			_fill_sprites()
			if cur >= 0:
				_select(cur))
	_load()
	var tabs := HBoxContainer.new()
	for p in ["Edit", "Curves", "Sim", "VS", "Census"]:
		var b := UI.button(p, _show_page.bind(p), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["Edit", "Curves", "Sim", "VS", "Census"]:
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 6)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("", 14, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	_build_edit(pages["Edit"])
	_build_curves(pages["Curves"])
	_build_sim(pages["Sim"])
	_build_vs(pages["VS"])
	_build_census(pages["Census"])
	_refresh_list()
	if not species.is_empty():
		_select(0)
	_select_curve(0)
	_show_page("Edit")

func _load() -> void:
	species = []
	for id in Data.db.species:
		species.append(Data.db.species[id].duplicate(true))
	curves = []
	for id in Data.db.curves:
		curves.append(Data.db.curves[id].duplicate(true))

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	match p:
		"Sim":
			_refresh_pickers()
			_update_sim()
		"VS":
			_refresh_pickers()
			vs_view.queue_redraw()
		"Census":
			_run_census()

func _mark(msg: String = "Unsaved changes") -> void:
	status_lbl.text = msg

# --- Edit page ----------------------------------------------------------------------------

func _build_edit(page: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 6)
	scroll.add_child(form)
	search = LineEdit.new()
	search.placeholder_text = "Search monsters..."
	search.clear_button_enabled = true
	search.text_changed.connect(func(_t): _refresh_list())
	form.add_child(search)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(0, 130)
	list.item_selected.connect(func(i): _select(shown[i]))
	form.add_child(list)
	var bar := HBoxContainer.new()
	for spec in [["New", _new], ["Copy", _copy], ["Delete", _delete]]:
		var b := UI.button(spec[0], spec[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(b)
	form.add_child(bar)

	var top := HBoxContainer.new()
	sprite_rect = TextureRect.new()
	sprite_rect.custom_minimum_size = Vector2(72, 72)
	sprite_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	top.add_child(sprite_rect)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f["name"] = LineEdit.new()
	f["name"].max_length = 12
	f["name"].text_changed.connect(func(_t): _changed())
	tv.add_child(f["name"])
	f["id"] = UI.label("", 13, UI.ACCENT)
	tv.add_child(f["id"])
	f["sprite"] = UI.option([])
	f["sprite"].item_selected.connect(func(_i): _changed())
	tv.add_child(f["sprite"])
	tv.add_child(UI.button("Edit / recolour art", _edit_art, 38))
	top.add_child(tv)
	form.add_child(top)
	_fill_sprites()

	_opt(form, "family", "Family", E.FAMILIES.map(func(x): return E.family_name(x)))
	_opt(form, "exp_type", "EXP speed", EXP_TYPES)
	_opt(form, "crit_type", "Crits", CRIT_TYPES)
	_opt(form, "wild_level", "Recruit", WILD_LEVELS)
	var ml := UI.stepper(1, 99, 1)
	ml[3].text_changed.connect(func(_t): _changed())
	ml[3].text_submitted.connect(func(_t): _changed())
	f["max_level"] = ml
	form.add_child(UI.row("Max level", ml[0]))
	_opt(form, "size", "Body size", ["small (64px)", "medium (96px)", "large (128px)"])
	_opt(form, "tier", "Rank", ["1 Rookie", "2 Common", "3 Uncommon", "4 Rare", "5 Elite", "6 Legendary"])
	form.add_child(UI.label("BESTIARY TEXT", 15))
	var bt := TextEdit.new()
	bt.custom_minimum_size = Vector2(0, 70)
	bt.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	bt.text_changed.connect(func(): _changed())
	f["desc"] = bt
	form.add_child(bt)

	form.add_child(UI.label("TRAITS  (1-3, always on in battle)", 15))
	fam_trait_lbl = UI.label("", 13, UI.ACCENT)
	fam_trait_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(fam_trait_lbl)
	trait_ids = Data.db.traits.keys()
	trait_ids.sort_custom(func(a, b): return Data.db.traits[a]["name"] < Data.db.traits[b]["name"])
	var tnames := ["(none)"]
	for tid in trait_ids:
		tnames.append(Data.db.traits[tid]["name"])
	for k in E.MAX_TRAITS:
		_opt(form, "trait%d" % k, "Trait %d" % (k + 1), tnames)
	trait_desc = UI.label("", 13)
	trait_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(trait_desc)

	form.add_child(UI.label("STATS  (base at Lv1 + growth curve)", 15))
	for st in STATS:
		var row := HBoxContainer.new()
		var l := UI.label(STAT_NAMES[st], 15, STAT_COLORS[st])
		l.custom_minimum_size = Vector2(40, 0)
		row.add_child(l)
		var s := UI.stepper(0, 255, 1)
		s[0].custom_minimum_size = Vector2(132, 0)
		s[0].size_flags_horizontal = 0
		s[3].text_changed.connect(func(_t): _changed())
		s[3].text_submitted.connect(func(_t): _changed())
		row.add_child(s[0])
		var o := UI.option([])
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o.item_selected.connect(func(_i): _changed())
		row.add_child(o)
		f["base_" + st] = s
		f["curve_" + st] = o
		form.add_child(row)
	_fill_curve_options()

	form.add_child(UI.label("RESISTANCES", 15))
	var grid := GridContainer.new()
	grid.columns = 2
	for k in RES_KEYS:
		var h := HBoxContainer.new()
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l2 := UI.label(k, 13, UI.ACCENT)
		l2.custom_minimum_size = Vector2(62, 0)
		h.add_child(l2)
		var o2 := UI.option(RES_LEVELS)
		o2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o2.item_selected.connect(func(_i): _changed())
		h.add_child(o2)
		f["res_" + k] = o2
		grid.add_child(h)
	form.add_child(grid)

	form.add_child(UI.label("MOVES  (max 8)", 15))
	var sig_note := UI.label("SIG marks a signature move: its own move, only rarely passed on by breeding.", 12)
	sig_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(sig_note)
	skills_box = VBoxContainer.new()
	form.add_child(skills_box)
	var ar := HBoxContainer.new()
	add_skill = UI.option([])
	add_skill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ar.add_child(add_skill)
	ar.add_child(UI.button("Add", _add_skill, 40))
	form.add_child(ar)
	_fill_skill_picker()

	page.add_child(UI.button("SAVE MONSTERS", _save_species, 50))

func _opt(form: Control, key: String, caption: String, items: Array) -> void:
	var o := UI.option(items)
	o.item_selected.connect(func(_i): _changed())
	f[key] = o
	form.add_child(UI.row(caption, o))

func _fill_sprites() -> void:
	sprite_paths = Data.sprite_paths()
	f["sprite"].clear()
	for p in sprite_paths:
		f["sprite"].add_item(p.get_file().get_basename())

func _fill_curve_options() -> void:
	for st in STATS:
		var o: BigOption = f["curve_" + st]
		var keep := o.selected
		o.clear()
		for c in curves:
			o.add_item("%s" % c["name"])
		if keep >= 0 and keep < o.item_count:
			o.select(keep)

func _fill_skill_picker() -> void:
	add_skill.clear()
	skill_ids = Data.db.skills.keys()
	skill_ids.sort_custom(func(a, b): return Data.db.skills[a]["name"] < Data.db.skills[b]["name"])
	for sid in skill_ids:
		add_skill.add_item("%s [%s]" % [Data.db.skills[sid]["name"], Data.db.skills[sid].get("type", "")])

func _refresh_list() -> void:
	list.clear()
	shown = []
	var q := search.text.strip_edges().to_lower()
	for i in species.size():
		var sp: Dictionary = species[i]
		if q != "" and not (String(sp["name"]).to_lower().contains(q) or String(sp.get("family", "")).contains(q)):
			continue
		shown.append(i)
		var tex = Data.texture(sp.get("sprite", ""))
		list.add_item("%s  [%s]" % [sp["name"], sp.get("family", "?")], tex)
		if i == cur:
			list.select(shown.size() - 1)

func _curve_index(cid: String) -> int:
	for i in curves.size():
		if curves[i]["id"] == cid:
			return i
	return 0

func _select(i: int) -> void:
	cur = i
	loading = true
	var sp: Dictionary = species[i]
	f["name"].text = sp.get("name", "")
	f["id"].text = "id: " + sp.get("id", "")
	f["sprite"].select(maxi(0, sprite_paths.find(sp.get("sprite", ""))))
	sprite_rect.texture = Data.texture(sp.get("sprite", ""))
	f["family"].select(maxi(0, E.FAMILIES.find(String(sp.get("family", "orc")))))
	f["exp_type"].select(clampi(int(sp.get("exp_type", 1)) - 1, 0, 3))
	f["crit_type"].select(clampi(int(sp.get("crit_type", 1)), 0, 3))
	f["wild_level"].select(clampi(int(sp.get("wild_level", 3)), 0, 7))
	f["max_level"][2].call(int(sp.get("max_level", 40)))
	f["size"].select(maxi(0, ["small", "medium", "large"].find(String(sp.get("size", "medium")))))
	var tl: Array = Data.db.trait_ids_for(sp)
	for k in E.MAX_TRAITS:
		f["trait%d" % k].select(trait_ids.find(String(tl[k])) + 1 if k < tl.size() else 0)
	f["tier"].select(clampi(int(sp.get("tier", 1)), 1, 6) - 1)
	f["desc"].text = String(sp.get("desc", ""))
	_show_traits()
	for st in STATS:
		f["base_" + st][2].call(int(sp.get("base", {}).get(st, 10)))
		f["curve_" + st].select(_curve_index(sp.get("curves", {}).get(st, "")))
	for k in RES_KEYS:
		f["res_" + k].select(clampi(int(sp.get("resist", {}).get(k, 0)), 0, 3))
	loading = false
	var idx := shown.find(i)
	if idx >= 0:
		list.select(idx)
		list.ensure_current_is_visible()
	_rebuild_skills()

func _changed() -> void:
	if loading or cur < 0:
		return
	var sp: Dictionary = species[cur]
	sp["name"] = f["name"].text.strip_edges()
	if f["sprite"].selected >= 0 and f["sprite"].selected < sprite_paths.size():
		sp["sprite"] = sprite_paths[f["sprite"].selected]
		sprite_rect.texture = Data.texture(sp["sprite"])
	sp["family"] = E.FAMILIES[maxi(0, f["family"].selected)]
	sp["exp_type"] = f["exp_type"].selected + 1
	sp["crit_type"] = f["crit_type"].selected
	sp["wild_level"] = f["wild_level"].selected
	sp["max_level"] = f["max_level"][1].call()
	sp["size"] = ["small", "medium", "large"][maxi(0, f["size"].selected)]
	sp["tier"] = f["tier"].selected + 1
	sp["desc"] = f["desc"].text.strip_edges()
	var tl2 := []
	for k in E.MAX_TRAITS:
		var s: int = f["trait%d" % k].selected
		if s > 0 and not trait_ids[s - 1] in tl2:
			tl2.append(trait_ids[s - 1])
	sp["traits"] = tl2
	sp.erase("trait")
	_show_traits()
	var base := {}
	var cv := {}
	for st in STATS:
		base[st] = f["base_" + st][1].call()
		cv[st] = curves[f["curve_" + st].selected]["id"] if f["curve_" + st].selected >= 0 else ""
	sp["base"] = base
	sp["curves"] = cv
	var res := {}
	for k in RES_KEYS:
		if f["res_" + k].selected > 0:
			res[k] = f["res_" + k].selected
	sp["resist"] = res
	dirty = true
	var idx := shown.find(cur)
	if idx >= 0:
		list.set_item_text(idx, "%s  [%s]" % [sp["name"], sp["family"]])
	_mark()

func _rebuild_skills() -> void:
	for c in skills_box.get_children():
		c.queue_free()
	if cur < 0:
		return
	var sk_list: Array = species[cur].get("skills", [])
	for i in sk_list.size():
		var sid: String = sk_list[i]
		var h := HBoxContainer.new()
		var nm: String = Data.db.skills[sid]["name"] if Data.db.skills.has(sid) else sid + " (missing!)"
		var is_sig: bool = sid in species[cur].get("signature", [])
		var l := UI.label("%d. %s" % [i + 1, nm], 15, UI.ACCENT if is_sig else Color.WHITE)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UI.button("SIG" if is_sig else "sig", _toggle_sig.bind(i), 44))
		h.add_child(UI.button("^", _move_skill.bind(i, -1), 34))
		h.add_child(UI.button("X", _remove_skill.bind(i), 34))
		skills_box.add_child(h)

func _add_skill() -> void:
	if cur < 0 or add_skill.selected < 0:
		return
	var sk_list: Array = species[cur].get("skills", [])
	var sid: String = skill_ids[add_skill.selected]
	if sid in sk_list:
		_mark("Already knows that move.")
		return
	if sk_list.size() >= 8:
		_mark("A monster can know at most 8 moves.")
		return
	sk_list.append(sid)
	species[cur]["skills"] = sk_list
	dirty = true
	_rebuild_skills()
	_mark()

func _show_traits() -> void:
	if cur < 0:
		return
	var sp: Dictionary = species[cur]
	var ft := String(Data.db.family_traits.get(sp.get("family", ""), ""))
	var fname := E.family_name(String(sp.get("family", "")))
	fam_trait_lbl.text = ("%s family's usual trait: %s" % [fname, Data.db.traits[ft]["name"]]) if Data.db.traits.has(ft) else ""
	var lines := []
	for tid in Data.db.trait_ids_for(sp):
		if Data.db.traits.has(tid):
			lines.append("%s: %s" % [Data.db.traits[tid]["name"], Data.db.traits[tid].get("desc", "")])
	trait_desc.text = "\n".join(lines) if not lines.is_empty() else "No traits yet."

## Marks a move as this monster's signature (or unmarks it). A move can only belong to one
## monster; the owner is stored on the move too, so breeding knows whose it is.
func _toggle_sig(i: int) -> void:
	var sp: Dictionary = species[cur]
	var sid: String = sp["skills"][i]
	var sigs: Array = sp.get("signature", [])
	var sk: Dictionary = Data.db.skills.get(sid, {})
	if sid in sigs:
		sigs.erase(sid)
		sk.erase("signature")
	else:
		var owner := String(sk.get("signature", ""))
		if owner != "" and owner != sp["id"]:
			_mark("%s is already %s's signature move." % [sk.get("name", sid), Data.db.species.get(owner, {}).get("name", owner)])
			return
		sigs.append(sid)
		sk["signature"] = sp["id"]
	if sigs.is_empty():
		sp.erase("signature")
	else:
		sp["signature"] = sigs
	sigs_dirty = true
	dirty = true
	_rebuild_skills()
	_mark()

func _remove_skill(i: int) -> void:
	var gone: String = species[cur]["skills"][i]
	if gone in species[cur].get("signature", []):
		_toggle_sig(i)
	species[cur]["skills"].remove_at(i)
	dirty = true
	_rebuild_skills()
	_mark()

func _move_skill(i: int, d: int) -> void:
	var sk_list: Array = species[cur]["skills"]
	var j := i + d
	if j < 0 or j >= sk_list.size():
		return
	var t = sk_list[i]
	sk_list[i] = sk_list[j]
	sk_list[j] = t
	dirty = true
	_rebuild_skills()

func _unique_id(base: String) -> String:
	var id := base.to_lower().replace(" ", "_")
	var ids := species.map(func(s): return s["id"])
	if not id in ids:
		return id
	var n := 2
	while "%s_%d" % [id, n] in ids:
		n += 1
	return "%s_%d" % [id, n]

func _new() -> void:
	var lin: String = curves[0]["id"] if not curves.is_empty() else ""
	var cv := {}
	for st in STATS:
		cv[st] = lin
	species.append({"id": _unique_id("new_monster"), "name": "NewMon", "family": "orc",
		"sprite": sprite_paths[0] if not sprite_paths.is_empty() else "",
		"base": {"hp": 20, "mp": 5, "atk": 12, "def": 10, "agl": 10, "int": 10}, "curves": cv,
		"max_level": 40, "crit_type": 1, "exp_type": 2, "wild_level": 3, "skills": [], "resist": {}, "size": "medium",
		"traits": [Data.db.family_traits.get("orc", "")].filter(func(x): return x != "")})
	cur = species.size() - 1
	dirty = true
	search.text = ""
	_refresh_list()
	_select(cur)
	_mark()

func _copy() -> void:
	if cur < 0:
		return
	var sp: Dictionary = species[cur].duplicate(true)
	sp["id"] = _unique_id(sp["id"] + "_copy")
	sp["name"] = (String(sp["name"]) + "2").substr(0, 12)
	species.insert(cur + 1, sp)
	cur += 1
	dirty = true
	_refresh_list()
	_select(cur)
	_mark()

func _delete() -> void:
	if cur < 0 or species.size() <= 1:
		return
	var id: String = species[cur]["id"]
	for r in Data.db.breeding.get("recipes", []):
		if id in [r.get("a", ""), r.get("b", ""), r.get("child", "")]:
			_mark("Can't delete: a breeding recipe uses it.")
			return
	removed.append(id)
	species.remove_at(cur)
	cur = mini(cur, species.size() - 1)
	dirty = true
	_refresh_list()
	_select(cur)
	_mark()

func _save_species() -> void:
	var check = Data.db.clone_refs()
	check.curves = {}
	for c in curves:
		check.curves[c["id"]] = c
	check.species = {}
	var names := {}
	for sp in species:
		check.species[sp["id"]] = sp
		if names.has(String(sp["name"]).to_lower()):
			_mark("Not saved: two monsters are named %s." % sp["name"])
			return
		names[String(sp["name"]).to_lower()] = true
	var problems: Array = check.validate()
	if not problems.is_empty():
		_mark("Not saved. Fix first:\n- " + "\n- ".join(problems.slice(0, 4)))
		return
	for sp in species:
		var err: String = Data.save_json("species/%s.json" % sp["id"], sp)
		if err != "":
			_mark(err)
			return
	for id in removed:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://data/species/%s.json" % id))
	removed = []
	Data.save_json("index.json", {"species": species.map(func(s): return s["id"])})
	if curves_dirty:
		Data.save_json("curves.json", {"curves": curves})
		curves_dirty = false
	if sigs_dirty:
		Data.save_json("skills.json", {"skills": Data.db.skills.values()})
		sigs_dirty = false
	Data.reload()
	dirty = false
	_mark("Saved %d monsters. Data check passed." % species.size())

# --- Curves page --------------------------------------------------------------------------

func _build_curves(page: VBoxContainer) -> void:
	var top := HBoxContainer.new()
	curve_pick = UI.option([])
	curve_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	curve_pick.item_selected.connect(func(i): _select_curve(i))
	top.add_child(curve_pick)
	for spec in [["New", _new_curve], ["Copy", _copy_curve], ["Del", _delete_curve]]:
		top.add_child(UI.button(spec[0], spec[1], 40))
	page.add_child(top)
	curve_name = LineEdit.new()
	curve_name.max_length = 24
	curve_name.text_changed.connect(func(t):
		if cur_curve >= 0 and not loading:
			curves[cur_curve]["name"] = t
			curves_dirty = true
			_mark())
	page.add_child(UI.row("Name", curve_name))
	graph = CurveGraph.new()
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.custom_minimum_size = Vector2(0, 150)
	graph.keyframe_dragged.connect(func(lv, val):
		curves[cur_curve]["data"] = C.drag_keyframe(curves[cur_curve]["data"], lv, val)
		graph.set_data(curves[cur_curve]["data"])
		curves_dirty = true)
	graph.drag_finished.connect(func():
		_update_curve_info()
		_mark())
	page.add_child(graph)
	var sh := HBoxContainer.new()
	shape_pick = UI.option(C.SHAPES)
	shape_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(shape_pick)
	shape_total = UI.stepper(10, 999, 25)
	shape_total[2].call(500)
	shape_total[0].custom_minimum_size = Vector2(150, 0)
	sh.add_child(shape_total[0])
	page.add_child(sh)
	var b2 := HBoxContainer.new()
	for spec in [["Shape", _apply_shape], ["Scale", _scale_curve], ["SAVE", _save_curves]]:
		var b := UI.button(spec[0], spec[1], 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b2.add_child(b)
	page.add_child(b2)
	curve_info = UI.label("", 13, UI.ACCENT)
	curve_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(curve_info)
	_refresh_curve_pick()

func _refresh_curve_pick() -> void:
	curve_pick.clear()
	for c in curves:
		curve_pick.add_item("%s (%d)" % [c["name"], C.total(c["data"])])
	if cur_curve >= 0 and cur_curve < curves.size():
		curve_pick.select(cur_curve)

func _select_curve(i: int) -> void:
	if curves.is_empty():
		return
	cur_curve = clampi(i, 0, curves.size() - 1)
	loading = true
	curve_name.text = curves[cur_curve]["name"]
	loading = false
	curve_pick.select(cur_curve)
	graph.set_data(curves[cur_curve]["data"])
	shape_total[2].call(C.total(curves[cur_curve]["data"]))
	_update_curve_info()

func _update_curve_info() -> void:
	var cid: String = curves[cur_curve]["id"]
	var users := []
	for sp in species:
		for st in sp.get("curves", {}):
			if sp["curves"][st] == cid:
				users.append("%s %s" % [sp["name"], STAT_NAMES.get(st, st)])
	var d: Array = curves[cur_curve]["data"]
	curve_info.text = "Drag dots to reshape. Lv10 +%d · Lv30 +%d · Lv50 +%d · Lv99 +%d\nUsed by: %s" % [
		C.sum_to(d, 10), C.sum_to(d, 30), C.sum_to(d, 50), C.total(d),
		", ".join(users) if not users.is_empty() else "nobody"]
	if cur_curve < curve_pick.item_count:
		curve_pick.set_item_text(cur_curve, "%s (%d)" % [curves[cur_curve]["name"], C.total(d)])

func _apply_shape() -> void:
	var shape: String = shape_pick.get_item_text(shape_pick.selected)
	curves[cur_curve]["data"] = C.build(shape, shape_total[1].call())
	curves_dirty = true
	graph.set_data(curves[cur_curve]["data"])
	_update_curve_info()
	_mark()

func _scale_curve() -> void:
	curves[cur_curve]["data"] = C.scale_to(curves[cur_curve]["data"], shape_total[1].call())
	curves_dirty = true
	graph.set_data(curves[cur_curve]["data"])
	_update_curve_info()
	_mark()

func _curve_uid(base: String) -> String:
	var ids := curves.map(func(c): return c["id"])
	var n := 1
	while "%s_%d" % [base, n] in ids:
		n += 1
	return "%s_%d" % [base, n]

func _new_curve() -> void:
	curves.append({"id": _curve_uid("custom"), "name": "Custom", "data": C.build("Linear", 400)})
	curves_dirty = true
	_after_curve_change(curves.size() - 1)

func _copy_curve() -> void:
	var c: Dictionary = curves[cur_curve].duplicate(true)
	c["id"] = _curve_uid(c["id"])
	c["name"] = String(c["name"]) + " copy"
	curves.append(c)
	curves_dirty = true
	_after_curve_change(curves.size() - 1)

func _delete_curve() -> void:
	var cid: String = curves[cur_curve]["id"]
	for sp in species:
		if cid in sp.get("curves", {}).values():
			_mark("Can't delete: %s uses this curve." % sp["name"])
			return
	curves.remove_at(cur_curve)
	curves_dirty = true
	_after_curve_change(mini(cur_curve, curves.size() - 1))

func _after_curve_change(i: int) -> void:
	_refresh_curve_pick()
	_select_curve(i)
	_fill_curve_options()
	if cur >= 0:
		loading = true
		for st in STATS:
			f["curve_" + st].select(_curve_index(species[cur].get("curves", {}).get(st, "")))
		loading = false
	_mark()

func _save_curves() -> void:
	var err: String = Data.save_json("curves.json", {"curves": curves})
	if err != "":
		_mark(err)
		return
	curves_dirty = false
	Data.reload()
	_mark("Saved %d curves." % curves.size())

# --- Sim / VS / Census --------------------------------------------------------------------

func _table() -> Dictionary:
	var t := {}
	for c in curves:
		t[c["id"]] = c
	return t

func _refresh_pickers() -> void:
	for o in [sim_pick, vs_a, vs_b]:
		var keep: int = o.selected
		o.clear()
		for sp in species:
			o.add_item(sp["name"])
		o.select(clampi(keep, 0, species.size() - 1) if keep >= 0 else 0)
	if vs_b.item_count > 1 and vs_b.selected == vs_a.selected:
		vs_b.select(1)

func _level_slider(page: VBoxContainer, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = 1
	s.max_value = 99
	s.value = 20
	s.custom_minimum_size = Vector2(0, 40)
	s.value_changed.connect(func(_v): cb.call())
	return s

func _build_sim(page: VBoxContainer) -> void:
	sim_pick = UI.option([])
	sim_pick.item_selected.connect(func(_i): _update_sim())
	page.add_child(UI.row("Monster", sim_pick))
	sim_level = _level_slider(page, _update_sim)
	page.add_child(UI.row("Level", sim_level))
	sim_view = Control.new()
	sim_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sim_view.draw.connect(_draw_sim)
	page.add_child(sim_view)

func _update_sim() -> void:
	sim_view.queue_redraw()

func _draw_sim() -> void:
	if sim_pick.selected < 0 or species.is_empty():
		return
	var sp: Dictionary = species[sim_pick.selected]
	var lv := int(sim_level.value)
	var st := C.stats_at(sp, lv, _table())
	var font := get_theme_default_font()
	var w := sim_view.size.x
	sim_view.draw_string(font, Vector2(0, 20), "%s at level %d" % [sp["name"], lv], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UI.TEXT)
	var y := 40.0
	var total := 0
	for k in STATS:
		total += int(st[k])
		sim_view.draw_string(font, Vector2(0, y + 18), STAT_NAMES[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, STAT_COLORS[k])
		sim_view.draw_rect(Rect2(48, y + 4, w - 100, 18), Color8(8, 14, 18))
		sim_view.draw_rect(Rect2(48, y + 4, (w - 100) * int(st[k]) / 999.0, 18), STAT_COLORS[k])
		sim_view.draw_string(font, Vector2(w - 46, y + 18), str(st[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.TEXT)
		y += 32
	sim_view.draw_string(font, Vector2(0, y + 20), "Total: %d" % total, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.ACCENT)
	if lv > int(sp.get("max_level", 99)):
		sim_view.draw_string(font, Vector2(0, y + 44), "(above this monster's max level %d)" % int(sp.get("max_level", 99)),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.DANGER)

func _build_vs(page: VBoxContainer) -> void:
	vs_a = UI.option([])
	vs_b = UI.option([])
	vs_a.item_selected.connect(func(_i): vs_view.queue_redraw())
	vs_b.item_selected.connect(func(_i): vs_view.queue_redraw())
	page.add_child(UI.row("Left", vs_a))
	page.add_child(UI.row("Right", vs_b))
	vs_level = _level_slider(page, func(): vs_view.queue_redraw())
	page.add_child(UI.row("Level", vs_level))
	vs_view = Control.new()
	vs_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vs_view.draw.connect(_draw_vs)
	page.add_child(vs_view)

func _draw_vs() -> void:
	if vs_a.selected < 0 or vs_b.selected < 0:
		return
	var lv := int(vs_level.value)
	var a := C.stats_at(species[vs_a.selected], lv, _table())
	var b := C.stats_at(species[vs_b.selected], lv, _table())
	var font := get_theme_default_font()
	var cx := vs_view.size.x / 2.0
	var half := cx - 34
	vs_view.draw_string(font, Vector2(0, 18), "Lv %d" % lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.TEXT)
	var y := 30.0
	for k in STATS:
		var m := maxf(100.0, maxf(a[k], b[k]))
		var la: float = half * a[k] / m
		var lb: float = half * b[k] / m
		vs_view.draw_rect(Rect2(cx - 28 - la, y, la, 24), Color8(220, 110, 110))
		vs_view.draw_rect(Rect2(cx + 28, y, lb, 24), Color8(110, 140, 230))
		vs_view.draw_string(font, Vector2(cx - 18, y + 18), STAT_NAMES[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.TEXT)
		vs_view.draw_string(font, Vector2(cx - 28 - la + 4, y + 18), str(a[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.BG)
		vs_view.draw_string(font, Vector2(cx + 32, y + 18), str(b[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.BG)
		y += 34

func _build_census(page: VBoxContainer) -> void:
	census_level = UI.option(["Lv 99", "Lv 50", "Lv 20", "Own max level"])
	census_level.item_selected.connect(func(_i): _run_census())
	page.add_child(UI.row("Rank at", census_level))
	census_list = ItemList.new()
	census_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	census_list.max_text_lines = 2
	census_list.auto_height = false
	page.add_child(census_list)

func _run_census() -> void:
	census_list.clear()
	var rows := []
	for sp in species:
		var lv: int = [99, 50, 20][census_level.selected] if census_level.selected < 3 else int(sp.get("max_level", 99))
		var st := C.stats_at(sp, lv, _table())
		var total := 0
		for k in STATS:
			total += int(st[k])
		rows.append([total, sp["name"], st])
	rows.sort_custom(func(x, y): return x[0] > y[0])
	for i in rows.size():
		var st: Dictionary = rows[i][2]
		census_list.add_item("%d. %s   total %d" % [i + 1, rows[i][1], rows[i][0]])
		var j := census_list.add_item("    HP%d MP%d A%d D%d S%d I%d" % [st["hp"], st["mp"], st["atk"], st["def"], st["agl"], st["int"]])
		census_list.set_item_selectable(j, false)
		census_list.set_item_custom_fg_color(j, UI.ACCENT)
