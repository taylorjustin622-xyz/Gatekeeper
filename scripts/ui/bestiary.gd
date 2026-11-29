## Bestiary: every monster the player has met, numbered by family and rank. Unseen monsters show
## as ??? silhouettes. Each entry: art, rank, body size, description, base stats, traits,
## signature and other moves, resistances and how to breed it.
## "Show all" reveals every entry (for testing until the full game tracks encounters).
extends Control

const UI = preload("res://scripts/ui/ui_kit.gd")
const E = preload("res://scripts/core/effects.gd")
const Breeding = preload("res://scripts/core/breeding.gd")

const RANKS := ["", "Rookie", "Common", "Uncommon", "Rare", "Elite", "Legendary"]
const STATS := ["hp", "mp", "atk", "def", "agl", "int"]
const STAT_NAMES := {"hp": "HP", "mp": "MP", "atk": "ATK", "def": "DEF", "agl": "AGL", "int": "INT"}
const STAT_COLORS := {"hp": Color8(214, 96, 86), "mp": Color8(98, 140, 214), "atk": Color8(226, 160, 72),
	"def": Color8(150, 160, 120), "agl": Color8(110, 196, 140), "int": Color8(176, 120, 210)}
const RES_WORDS := ["", "Resists", "Strong against", "Immune to"]
const RES_NAMES := {"surround": "blinding", "death": "instant death", "weaken": "weakening", "seal": "sealing",
	"blast": "blast", "bolt": "lightning"}
const EXP_WORDS := ["", "fast", "normal", "slow", "very slow"]

var order: Array = []          # species ids in bestiary order
var shown: Array = []          # indexes into order, after filters
var show_all := false
var list_page: VBoxContainer
var detail_page: VBoxContainer
var list: ItemList
var fam_pick: BigOption
var search: LineEdit
var counter: Label
var detail: VBoxContainer
var detail_scroll: ScrollContainer
var cur := -1                  # index into order
var _sil_cache := {}

func _ready() -> void:
	Game.set_mode("ui")
	Game.counting = false
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UI.bg(self)
	var ts := preload("res://scripts/ui/touch_scroll.gd").new()
	ts.name = "TouchScroll"
	add_child(ts)
	_build_order()
	_build_list()
	_build_detail()
	_refresh_list()

func _build_order() -> void:
	var ids: Array = Data.db.species.keys()
	var idx: Array = Data.db.species.keys()
	ids.sort_custom(func(a, b):
		var sa: Dictionary = Data.db.species[a]
		var sb: Dictionary = Data.db.species[b]
		var fa := E.FAMILIES.find(sa.get("family", ""))
		var fb := E.FAMILIES.find(sb.get("family", ""))
		if fa != fb:
			return fa < fb
		if int(sa.get("tier", 9)) != int(sb.get("tier", 9)):
			return int(sa.get("tier", 9)) < int(sb.get("tier", 9))
		return idx.find(a) < idx.find(b))
	order = ids

func seen(id: String) -> bool:
	return show_all or Game.seen_species.has(id) or Game.owned_species.has(id)

# --- List ---------------------------------------------------------------------------------

func _page() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 8
	v.offset_right = -8
	v.offset_top = 8
	v.offset_bottom = -8
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	return v

func _build_list() -> void:
	list_page = _page()
	var top := HBoxContainer.new()
	top.add_child(UI.button("< Back", _leave, 40))
	var t := UI.label("BESTIARY", 22)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(t)
	list_page.add_child(top)
	counter = UI.label("", 14, UI.ACCENT)
	counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	list_page.add_child(counter)
	var fr := HBoxContainer.new()
	var fams := ["All families"]
	for f in E.FAMILIES:
		fams.append(E.family_name(String(f)))
	fam_pick = UI.option(fams)
	fam_pick.picker_title = "Family"
	fam_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fam_pick.item_selected.connect(func(_i): _refresh_list())
	fr.add_child(fam_pick)
	search = LineEdit.new()
	search.placeholder_text = "Search"
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t): _refresh_list())
	fr.add_child(search)
	list_page.add_child(fr)
	var all := CheckButton.new()
	all.text = "Show all (testing)"
	all.toggled.connect(func(on): show_all = on; _refresh_list())
	list_page.add_child(all)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.fixed_icon_size = Vector2i(44, 44)
	list.icon_mode = ItemList.ICON_MODE_LEFT
	list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	list.add_theme_font_size_override("font_size", 17)
	list.add_theme_constant_override("v_separation", 6)
	list.item_selected.connect(func(i): _open(shown[i]))
	list_page.add_child(list)

func _refresh_list() -> void:
	list.clear()
	shown = []
	var fam := "" if fam_pick.selected <= 0 else String(E.FAMILIES[fam_pick.selected - 1])
	var q := search.text.strip_edges().to_lower()
	var n_seen := 0
	var n_owned := 0
	for i in order.size():
		var id: String = order[i]
		var sp: Dictionary = Data.db.species[id]
		var known := seen(id)
		if known:
			n_seen += 1
		if Game.owned_species.has(id):
			n_owned += 1
		if fam != "" and sp.get("family", "") != fam:
			continue
		if q != "" and not (known and String(sp["name"]).to_lower().contains(q)):
			continue
		shown.append(i)
		if known:
			var mark := "  *" if Game.owned_species.has(id) else ""
			list.add_item("No.%03d  %s%s" % [i + 1, sp["name"], mark], Data.texture(sp.get("sprite", "")))
		else:
			list.add_item("No.%03d  ???" % (i + 1), _silhouette(sp))
	counter.text = "Seen %d   Owned %d   of %d   (* = owned)" % [n_seen, n_owned, order.size()]

## A black cut-out of the sprite for monsters not met yet.
func _silhouette(sp: Dictionary) -> Texture2D:
	var path: String = sp.get("sprite", "")
	if _sil_cache.has(path):
		return _sil_cache[path]
	var tex := Data.texture(path)
	if tex == null:
		return null
	var img := tex.get_image()
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.1:
				img.set_pixel(x, y, Color8(40, 54, 62))
	var out := ImageTexture.create_from_image(img)
	_sil_cache[path] = out
	return out

# --- Entry --------------------------------------------------------------------------------

func _build_detail() -> void:
	detail_page = _page()
	detail_page.visible = false
	var top := HBoxContainer.new()
	top.add_child(UI.button("< List", _close, 40))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(UI.button("<", func(): _step(-1), 40))
	top.add_child(UI.button(">", func(): _step(1), 40))
	detail_page.add_child(top)
	detail_scroll = ScrollContainer.new()
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_page.add_child(detail_scroll)
	detail = VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 6)
	detail_scroll.add_child(detail)

func _leave() -> void:
	var back := Game.return_scene if Game.return_scene != "" else "res://scenes/launcher.tscn"
	Game.return_scene = ""
	Game.goto(back)

func _close() -> void:
	detail_page.visible = false
	list_page.visible = true
	list.deselect_all()

## Next/previous entry within the current filter.
func _step(d: int) -> void:
	var at := shown.find(cur)
	if at < 0 or shown.is_empty():
		return
	_open(shown[(at + d + shown.size()) % shown.size()])

func _open(i: int) -> void:
	cur = i
	list_page.visible = false
	detail_page.visible = true
	for c in detail.get_children():
		c.queue_free()
	var id: String = order[i]
	var sp: Dictionary = Data.db.species[id]
	var known := seen(id)
	_head("No.%03d   %s" % [i + 1, sp["name"] if known else "???"], 24)
	var fam := E.family_name(String(sp.get("family", "")))
	var tier := clampi(int(sp.get("tier", 1)), 1, 6)
	_line("%s family  -  Rank %d %s  -  %s" % [fam, tier, RANKS[tier], String(sp.get("size", "medium")).capitalize()], 14, UI.ACCENT)
	# art panel
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color8(22, 36, 44)
	sb.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	var art := TextureRect.new()
	art.texture = Data.texture(sp.get("sprite", "")) if known else _silhouette(sp)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(0, 230)
	panel.add_child(art)
	detail.add_child(panel)
	if not known:
		_line("Not met yet. Find it in a gate, or breed it.", 15)
		detail_scroll.scroll_vertical = 0
		return
	_line("Owned" if Game.owned_species.has(id) else "Seen, not owned", 13, UI.ACCENT)
	if String(sp.get("desc", "")) != "":
		_line(sp["desc"], 16)

	_head("STATS", 16)
	var base: Dictionary = sp.get("base", {})
	for st in STATS:
		_stat_bar(st, int(base.get(st, 0)))
	_line("Max level %d   -   grows %s" % [int(sp.get("max_level", 40)), EXP_WORDS[clampi(int(sp.get("exp_type", 2)), 1, 4)]], 13, UI.ACCENT)

	_head("TRAITS", 16)
	var tl: Array = Data.db.traits_for(id)
	for tr in tl:
		_entry(tr["name"], tr.get("desc", ""))
	if tl.is_empty():
		_line("None yet.", 14)

	var sigs: Array = sp.get("signature", [])
	if not sp.get("skills", []).is_empty():
		_head("BORN KNOWING", 16)
		for sid in sp.get("skills", []):
			_move(sid, "", sid in sigs)
	if not sp.get("learns", []).is_empty():
		_head("LEARNS", 16)
		for pr in sp.get("learns", []):
			_move(String(pr[1]), "Lv %d  " % int(pr[0]), String(pr[1]) in sigs)

	_head("RESISTANCES", 16)
	var by_level := {1: [], 2: [], 3: []}
	var res: Dictionary = sp.get("resist", {})
	for k in res:
		var lv := clampi(int(res[k]), 0, 3)
		if lv > 0:
			by_level[lv].append(RES_NAMES.get(k, k))
	var any := false
	for lv in [3, 2, 1]:
		if not by_level[lv].is_empty():
			any = true
			_line("%s %s" % [RES_WORDS[lv], ", ".join(by_level[lv])], 15)
	if not any:
		_line("No special resistances.", 15)

	_head("BREEDING", 16)
	var ways: Array = Breeding.ways_to_make(Data.db, id)
	if ways.is_empty():
		_line("Can't be bred; found in the wild only.", 15)
	for w in ways.slice(0, 6):
		_line("%s  +  %s" % [_parent(w["a"]), _parent(w["b"])], 15)
	if ways.size() > 6:
		_line("...and %d more ways." % (ways.size() - 6), 13, UI.ACCENT)
	detail_scroll.scroll_vertical = 0

func _parent(v: String) -> String:
	if Data.db.species.has(v):
		return Data.db.species[v]["name"] if seen(v) else "???"
	return "any " + E.family_name(v)

func _head(text: String, size: int) -> void:
	var l := UI.label(text, size)
	detail.add_child(l)

func _line(text: String, size: int = 15, color: Color = UI.TEXT) -> void:
	var l := UI.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(l)

func _entry(title: String, desc: String) -> void:
	_line(title, 16, UI.ACCENT)
	_line(desc, 14)

func _move(sid: String, prefix: String = "", sig: bool = false) -> void:
	var sk: Dictionary = Data.db.skills.get(sid, {})
	if sk.is_empty():
		return
	var mp := int(sk.get("mp", 0))
	var tag := "%s%s" % [String(sk.get("type", "")), ("  %d MP" % mp) if mp > 0 else ""]
	var desc := String(sk.get("desc", ""))
	var up: Dictionary = sk.get("upgrade", {})
	if not up.is_empty() and Data.db.skills.has(String(up.get("to", ""))):
		desc += " Grows into %s at Lv %d." % [Data.db.skills[up["to"]]["name"], int(up["level"])]
	_entry("%s%s%s   [%s]" % [prefix, sk.get("name", sid), " *" if sig else "", tag], desc)

func _stat_bar(st: String, v: int) -> void:
	var h := HBoxContainer.new()
	var l := UI.label(STAT_NAMES[st], 14, STAT_COLORS[st])
	l.custom_minimum_size = Vector2(42, 0)
	h.add_child(l)
	var n := UI.label(str(v), 14)
	n.custom_minimum_size = Vector2(32, 0)
	h.add_child(n)
	var track := Control.new()
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.custom_minimum_size = Vector2(0, 14)
	var col: Color = STAT_COLORS[st]
	track.draw.connect(func():
		track.draw_rect(Rect2(Vector2(0, 3), Vector2(track.size.x, 8)), Color8(40, 56, 64))
		track.draw_rect(Rect2(Vector2(0, 3), Vector2(track.size.x * clampf(v / 64.0, 0.02, 1.0), 8)), col))
	h.add_child(track)
	detail.add_child(h)
