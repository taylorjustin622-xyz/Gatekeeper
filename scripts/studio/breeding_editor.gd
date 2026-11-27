## Breeding Tree editor (modelled on the old breeding_tool.py).
## Recipes: fast entry with comma lists (every pedigree x every mate -> one child), locks, swap,
##          typo check, either-order flag. Table: family x family defaults. Tester: try a pair.
## Tree: every way to make a monster, a few generations deep, and what it breeds into.
## Rules: level minimum, gender rule, stat divisor, plus cap...
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const E = preload("res://scripts/core/effects.gd")
const B = preload("res://scripts/core/breeding.gd")
const DB = preload("res://scripts/core/data_db.gd")
const Battler = preload("res://scripts/core/battler.gd")
const Rng = preload("res://scripts/core/rng.gd")

var data := {}            # working copy of breeding.json
var pages := {}
var page_btns := {}
var status_lbl: Label

# recipes page
var r_list: ItemList
var r_rows: Array = []    # recipe indices in display order
var in_a: LineEdit
var in_b: LineEdit
var in_child: OptionButton
var lock_a: CheckBox
var lock_child: CheckBox
var either: CheckBox
var pick_a: OptionButton
var pick_b: OptionButton
var r_filter: LineEdit
# table page
var t_fam: OptionButton
var t_box: VBoxContainer
# tester
var ts_a: OptionButton
var ts_b: OptionButton
var ts_view: VBoxContainer
# tree
var tr_pick: OptionButton
var tr_text: RichTextLabel
# rules
var rule_ctl := {}

var species_ids: Array = []

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	data = Data.db.breeding.duplicate(true)
	for k in ["recipes", "family_table", "rules"]:
		if not data.has(k):
			data[k] = [] if k == "recipes" else {}
	species_ids = Data.db.species.keys()
	species_ids.sort_custom(func(a, b): return _nm(a) < _nm(b))
	var tabs := HBoxContainer.new()
	for p in ["Recipes", "Table", "Tester", "Tree", "Rules"]:
		var b := UI.button(p, _show_page.bind(p), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 15)
		page_btns[p] = b
		tabs.add_child(b)
	add_child(tabs)
	for p in ["Recipes", "Table", "Tester", "Tree", "Rules"]:
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 6)
		pages[p] = v
		add_child(v)
	status_lbl = UI.label("", 14, UI.ACCENT)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_lbl)
	add_child(UI.button("SAVE BREEDING", _save, 48))
	_build_recipes(pages["Recipes"])
	_build_table(pages["Table"])
	_build_tester(pages["Tester"])
	_build_tree(pages["Tree"])
	_build_rules(pages["Rules"])
	_show_page("Recipes")

func _nm(id: String) -> String:
	return Data.db.species[id]["name"] if Data.db.species.has(id) else id

## "Blobbit" / "blobbit" / "jelly" / "Jelly family" -> id or family; "" if unknown.
func _resolve(s: String) -> String:
	var t := s.strip_edges().to_lower().trim_suffix(" family").trim_suffix("*")
	if t == "":
		return ""
	if t in E.FAMILIES:
		return t
	for id in Data.db.species:
		if id == t or String(Data.db.species[id]["name"]).to_lower() == t:
			return id
	return ""

func _label(key: String) -> String:
	return "%s*" % key.capitalize() if key in E.FAMILIES else _nm(key)

func _show_page(p: String) -> void:
	for k in pages:
		pages[k].visible = k == p
		page_btns[k].button_pressed = k == p
	match p:
		"Tester":
			_run_tester()
		"Tree":
			_run_tree()

func _mark(msg: String = "Unsaved changes") -> void:
	status_lbl.text = msg

func _pick_list() -> Array:
	var items := ["+ pick..."]
	for f in E.FAMILIES:
		items.append(f.capitalize() + "*")
	for id in species_ids:
		items.append(_nm(id))
	return items

# --- Recipes ------------------------------------------------------------------------------

func _build_recipes(page: VBoxContainer) -> void:
	r_filter = LineEdit.new()
	r_filter.placeholder_text = "Filter recipes..."
	r_filter.clear_button_enabled = true
	r_filter.text_changed.connect(func(_t): _refresh_recipes())
	page.add_child(r_filter)
	r_list = ItemList.new()
	r_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_list.custom_minimum_size = Vector2(0, 120)
	r_list.item_selected.connect(_recipe_selected)
	page.add_child(r_list)

	var ra := HBoxContainer.new()
	in_a = LineEdit.new()
	in_a.placeholder_text = "Pedigree(s), comma list"
	in_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ra.add_child(in_a)
	pick_a = _picker(in_a)
	ra.add_child(pick_a)
	lock_a = CheckBox.new()
	lock_a.text = "lock"
	ra.add_child(lock_a)
	page.add_child(ra)

	var rb := HBoxContainer.new()
	in_b = LineEdit.new()
	in_b.placeholder_text = "Mate(s), comma list"
	in_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	in_b.text_submitted.connect(func(_t): _add_recipes())
	rb.add_child(in_b)
	pick_b = _picker(in_b)
	rb.add_child(pick_b)
	rb.add_child(UI.button("⇅", _swap, 44))
	page.add_child(rb)

	var rc := HBoxContainer.new()
	var cl := UI.label("= Child", 15)
	rc.add_child(cl)
	in_child = UI.option(species_ids.map(func(i): return _nm(i)))
	in_child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rc.add_child(in_child)
	lock_child = CheckBox.new()
	lock_child.text = "lock"
	rc.add_child(lock_child)
	page.add_child(rc)

	var rd := HBoxContainer.new()
	either = CheckBox.new()
	either.text = "either order"
	either.button_pressed = true
	rd.add_child(either)
	var add := UI.button("Add", _add_recipes, 44)
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rd.add_child(add)
	var del := UI.button("Delete", _delete_recipe, 44)
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rd.add_child(del)
	page.add_child(rd)
	_refresh_recipes()

func _picker(target: LineEdit) -> OptionButton:
	var o := UI.option(_pick_list())
	o.custom_minimum_size = Vector2(52, 0)
	o.size_flags_horizontal = 0
	o.item_selected.connect(func(i):
		if i <= 0:
			return
		var nm := o.get_item_text(i)
		var cur := target.text.strip_edges()
		target.text = nm if cur == "" else cur + ", " + nm
		o.select(0))
	return o

func _refresh_recipes() -> void:
	r_list.clear()
	r_rows = []
	var rec: Array = data["recipes"]
	var order := range(rec.size())
	# family recipes first (as in the old tool), then by child name
	order.sort_custom(func(x, y):
		var fx := _family_count(rec[x])
		var fy := _family_count(rec[y])
		if fx != fy:
			return fx > fy
		return _nm(rec[x]["child"]) < _nm(rec[y]["child"]))
	var q := r_filter.text.strip_edges().to_lower()
	for i in order:
		var r: Dictionary = rec[i]
		var txt := "%s %s %s = %s" % [_label(r["a"]), "+" if r.get("either", true) else "→", _label(r["b"]), _nm(r["child"])]
		if q != "" and not txt.to_lower().contains(q):
			continue
		r_rows.append(i)
		r_list.add_item(txt)
	_mark("%d recipes. * = whole family, → = this order only." % rec.size() if status_lbl.text == "" else status_lbl.text)

func _family_count(r: Dictionary) -> int:
	return (1 if r["a"] in E.FAMILIES else 0) + (1 if r["b"] in E.FAMILIES else 0)

func _recipe_selected(i: int) -> void:
	var r: Dictionary = data["recipes"][r_rows[i]]
	in_a.text = _label(r["a"])
	in_b.text = _label(r["b"])
	in_child.select(species_ids.find(r["child"]))
	either.button_pressed = r.get("either", true)

func _swap() -> void:
	var t := in_a.text
	in_a.text = in_b.text
	in_b.text = t

func _split(s: String) -> Array:
	var out := []
	var bad := []
	for part in s.split(","):
		if part.strip_edges() == "":
			continue
		var k := _resolve(part)
		if k == "":
			bad.append(part.strip_edges())
		elif not k in out:
			out.append(k)
	return [out, bad]

func _add_recipes() -> void:
	var a := _split(in_a.text)
	var b := _split(in_b.text)
	if in_child.selected < 0:
		return
	var child: String = species_ids[in_child.selected]
	var added := 0
	var replaced := 0
	for x in a[0]:
		for y in b[0]:
			var found := -1
			for i in data["recipes"].size():
				var r: Dictionary = data["recipes"][i]
				if r["a"] == x and r["b"] == y:
					found = i
			var rec := {"a": x, "b": y, "child": child, "either": either.button_pressed}
			if found >= 0:
				data["recipes"][found] = rec
				replaced += 1
			else:
				data["recipes"].append(rec)
				added += 1
	var msg := "Added %d, updated %d." % [added, replaced]
	var bad: Array = a[1] + b[1]
	if not bad.is_empty():
		msg += " Skipped unknown: " + ", ".join(bad)
	if a[0].is_empty() or b[0].is_empty():
		msg = "Need at least one pedigree and one mate. " + ("Unknown: " + ", ".join(bad) if not bad.is_empty() else "")
	# smart clearing, like the old tool: locked fields stay
	if added + replaced > 0:
		if not lock_a.button_pressed:
			in_a.text = ""
		in_b.text = ""
		if not lock_child.button_pressed:
			in_child.select(0)
	status_lbl.text = ""
	_refresh_recipes()
	_mark(msg)

func _delete_recipe() -> void:
	var sel := r_list.get_selected_items()
	if sel.is_empty():
		_mark("Tap a recipe first.")
		return
	data["recipes"].remove_at(r_rows[sel[0]])
	status_lbl.text = ""
	_refresh_recipes()
	_mark("Deleted.")

# --- Family table -------------------------------------------------------------------------

func _build_table(page: VBoxContainer) -> void:
	var hint := UI.label("When no recipe matches: pedigree family + mate family = child.", 13, UI.ACCENT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hint)
	t_fam = UI.option(E.FAMILIES.map(func(f): return f.capitalize()))
	t_fam.item_selected.connect(func(_i): _refresh_table())
	page.add_child(UI.row("Pedigree", t_fam))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	t_box = VBoxContainer.new()
	t_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(t_box)
	_refresh_table()

func _refresh_table() -> void:
	for c in t_box.get_children():
		c.queue_free()
	var pf: String = E.FAMILIES[t_fam.selected]
	var row: Dictionary = data["family_table"].get(pf, {})
	var items := ["(same as pedigree)"]
	items.append_array(species_ids.map(func(i): return _nm(i)))
	for mf in E.FAMILIES:
		var o := UI.option(items)
		o.select(species_ids.find(row.get(mf, "")) + 1)
		o.item_selected.connect(_set_table.bind(pf, mf))
		t_box.add_child(UI.row("+ " + mf.capitalize(), o))

func _set_table(i: int, pf: String, mf: String) -> void:
	if not data["family_table"].has(pf):
		data["family_table"][pf] = {}
	if i <= 0:
		data["family_table"][pf].erase(mf)
		if data["family_table"][pf].is_empty():
			data["family_table"].erase(pf)
	else:
		data["family_table"][pf][mf] = species_ids[i - 1]
	_mark()

# --- Tester -------------------------------------------------------------------------------

func _build_tester(page: VBoxContainer) -> void:
	var names := species_ids.map(func(i): return _nm(i))
	ts_a = UI.option(names)
	ts_b = UI.option(names)
	if names.size() > 1:
		ts_b.select(1)
	ts_a.item_selected.connect(func(_i): _run_tester())
	ts_b.item_selected.connect(func(_i): _run_tester())
	page.add_child(UI.row("Pedigree", ts_a))
	page.add_child(UI.row("Mate", ts_b))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	ts_view = VBoxContainer.new()
	ts_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(ts_view)

## A throwaway DB that sees the unsaved recipes.
func _work_db():
	var d = DB.new()
	d.species = Data.db.species
	d.skills = Data.db.skills
	d.curves = Data.db.curves
	d.breeding = data
	return d

func _run_tester() -> void:
	for c in ts_view.get_children():
		c.queue_free()
	if ts_a.selected < 0 or ts_b.selected < 0:
		return
	var db = _work_db()
	var a_id: String = species_ids[ts_a.selected]
	var b_id: String = species_ids[ts_b.selected]
	var f := B.find_child(db, a_id, b_id)
	var rule_txt := {"special": "special recipe", "mixed": "monster + family recipe", "family": "family recipe",
		"table": "family table", "default": "no recipe: same as pedigree"}
	var h := HBoxContainer.new()
	var tex := TextureRect.new()
	tex.custom_minimum_size = Vector2(64, 64)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var spr: String = db.species[f["child"]].get("sprite", "")
	if ResourceLoader.exists(spr):
		tex.texture = load(spr)
	h.add_child(tex)
	var v := VBoxContainer.new()
	v.add_child(UI.label("EGG: " + _nm(f["child"]), 18))
	v.add_child(UI.label("by " + rule_txt[f["rule"]], 13, UI.ACCENT))
	h.add_child(v)
	ts_view.add_child(h)
	# sample: two Lv10 parents (+0), opposite genders
	var rng = Rng.new(1)
	var pa = Battler.from_species(db.species[a_id], 10, rng)
	var pb = Battler.from_species(db.species[b_id], 10, rng)
	pa.gender = "+"
	pb.gender = "-"
	var egg = B.breed(db, pa, pb, rng)
	ts_view.add_child(UI.label("From two Lv10 parents, the child starts with:", 13, UI.ACCENT))
	ts_view.add_child(UI.label("HP %d  MP %d  ATK %d\nDEF %d  AGL %d  INT %d  (+%d)" % [egg.max_hp, egg.max_mp, egg.atk,
		egg.def, egg.agl, egg.intel, egg.plus], 15))
	var sk := []
	for s in egg.skills:
		sk.append(db.skills[s]["name"] if db.skills.has(s) else s)
	var skl := UI.label("Moves: " + ", ".join(sk), 14)
	skl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ts_view.add_child(skl)
	var rev := B.find_child(db, b_id, a_id)
	ts_view.add_child(UI.label("Swapped (%s as pedigree): %s" % [_nm(b_id), _nm(rev["child"])], 14, UI.ACCENT))
	var why := UI.label(B.check_pair(db, pa, pb), 13, UI.DANGER)
	ts_view.add_child(why)

# --- Tree ---------------------------------------------------------------------------------

func _build_tree(page: VBoxContainer) -> void:
	tr_pick = UI.option(species_ids.map(func(i): return _nm(i)))
	tr_pick.item_selected.connect(func(_i): _run_tree())
	page.add_child(UI.row("Monster", tr_pick))
	tr_text = RichTextLabel.new()
	tr_text.bbcode_enabled = true
	tr_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tr_text.add_theme_font_size_override("normal_font_size", 15)
	page.add_child(tr_text)

func _run_tree() -> void:
	if tr_pick.selected < 0:
		return
	var db = _work_db()
	var id: String = species_ids[tr_pick.selected]
	var t := "[b]How to make %s[/b]\n" % _nm(id)
	var lines := []
	_tree_lines(db, id, 0, {id: true}, lines)
	t += "\n".join(lines) if not lines.is_empty() else "  (no recipe: only from the wild, or a pedigree of its own kind)"
	t += "\n\n[b]%s breeds into[/b]\n" % _nm(id)
	var into := {}
	for other in species_ids:
		for pair in [[id, other], [other, id]]:
			var f := B.find_child(db, pair[0], pair[1])
			if f["rule"] != "default" and f["child"] != id:
				var k: String = f["child"]
				if not into.has(k):
					into[k] = []
				var w := "with %s" % _nm(other) if pair[0] == id else "as mate of %s" % _nm(other)
				if not w in into[k]:
					into[k].append(w)
	if into.is_empty():
		t += "  (nothing yet)"
	for k in into:
		t += "  [color=#9be8c8]%s[/color]  %s\n" % [_nm(k), ", ".join(into[k].slice(0, 3)) + ("..." if into[k].size() > 3 else "")]
	tr_text.text = t

func _tree_lines(db, id: String, depth: int, seen: Dictionary, lines: Array) -> void:
	if depth > 2:
		return
	for w in B.ways_to_make(db, id):
		var pad := "    ".repeat(depth)
		lines.append("%s• %s + %s" % [pad, _label(w["a"]), _label(w["b"])] + ("  [color=#888](table)[/color]" if w["rule"] == "table" else ""))
		for side in [w["a"], w["b"]]:
			if db.species.has(side) and not seen.has(side):
				seen[side] = true
				var sub := []
				_tree_lines(db, side, depth + 1, seen, sub)
				if not sub.is_empty():
					lines.append("%s    %s from:" % [pad, _nm(side)])
					lines.append_array(sub)

# --- Rules --------------------------------------------------------------------------------

func _build_rules(outer: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 6)
	scroll.add_child(page)
	var r := B.DEFAULT_RULES.duplicate()
	r.merge(data["rules"], true)
	var specs := [["min_level", "Min level", 1, 99, 1], ["stat_divisor", "Stats ÷", 1, 16, 1],
		["max_skills", "Max moves", 1, 8, 1], ["plus_cap", "Plus cap", 1, 99, 1],
		["max_level_per_plus", "MaxLv/plus", 0, 10, 1]]
	for s in specs:
		var st := UI.stepper(s[2], s[3], s[4])
		st[2].call(int(r[s[0]]))
		var key: String = s[0]
		st[3].text_changed.connect(func(_t): _set_rule(key, st[1].call()))
		st[3].text_submitted.connect(func(_t): _set_rule(key, st[1].call()))
		rule_ctl[key] = st
		page.add_child(UI.row(s[1], st[0]))
	var g := CheckBox.new()
	g.text = "Parents must be + and -"
	g.button_pressed = r["opposite_gender"]
	g.toggled.connect(func(on): _set_rule("opposite_gender", on))
	page.add_child(g)
	var help := UI.label("Child stats = its own Lv1 stats + (parent A + parent B) ÷ divisor.\nPlus = higher parent plus + 1.\nMoves: child's own first, then the pedigree's, then the mate's.", 13, UI.ACCENT)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(help)

func _set_rule(key: String, v) -> void:
	data["rules"][key] = v
	_mark()

# --- Save ---------------------------------------------------------------------------------

func _save() -> void:
	var problems: Array = B.validate(_work_db())
	if not problems.is_empty():
		_mark("Not saved. Fix first:\n- " + "\n- ".join(problems.slice(0, 4)))
		return
	var err: String = Data.save_json("breeding.json", data)
	if err != "":
		_mark(err)
		return
	Data.reload()
	_mark("Saved %d recipes. Data check passed." % data["recipes"].size())
