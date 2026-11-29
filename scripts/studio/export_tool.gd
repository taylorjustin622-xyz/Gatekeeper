## Export (Studio): finds every data/art file that differs from the game as shipped
## (export_manifest.json) and packs them into one ZIP to send to Claude. Can scan this game
## folder or another one, e.g. the old folder after unzipping an update somewhere new.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui_kit.gd")
const DIRS := ["data", "assets"]
const SKIP_EXT := ["import", "uid"]

var manifest := {}
var known := {}               # path -> every md5 ever shipped (older copies aren't your edits)
var root_dir := ""            # folder being scanned (absolute)
var changed: Array = []       # [rel path, "new" | "changed"]
var info: Label
var list_lbl: Label
var make_btn: Button
var picker: VBoxContainer
var pick_dir := ""
var pick_lbl: Label
var pick_list: VBoxContainer
var main_box: VBoxContainer

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	main_box = VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 8)
	main_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(main_box)
	var intro := UI.label("Packs everything you changed in the Studio (sprites, monsters, moves, maps...) into one ZIP. Attach that ZIP in the chat with Claude.", 15)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main_box.add_child(intro)
	var row := HBoxContainer.new()
	for spec in [["Scan this game", scan_this], ["Scan another folder", _open_picker]]:
		var b := UI.button(spec[0], spec[1], 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	main_box.add_child(row)
	info = UI.label("", 15, UI.ACCENT)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main_box.add_child(info)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_lbl = UI.label("", 13)
	list_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list_lbl)
	main_box.add_child(sc)
	make_btn = UI.button("MAKE ZIP", make_zip, 50)
	make_btn.disabled = true
	main_box.add_child(make_btn)
	_build_picker()
	manifest = load_manifest()
	known = load_manifest("known")
	if manifest.is_empty():
		info.text = "This copy of the game has no export_manifest.json, so it can't tell what changed."
	else:
		scan_this()

static func load_manifest(part: String = "files") -> Dictionary:
	var f := FileAccess.open("res://export_manifest.json", FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d.get(part, {}) if d is Dictionary else {}

func scan_this() -> void:
	scan(ProjectSettings.globalize_path("res://"))

## Finds new and changed files under root. Returns the list (also kept in `changed`).
func scan(root: String) -> Array:
	root_dir = root.trim_suffix("/")
	changed = []
	for d in DIRS:
		_walk(root_dir + "/" + d, d)
	changed.sort_custom(func(a, b): return a[0] < b[0])
	var n_new := changed.filter(func(c): return c[1] == "new").size()
	if changed.is_empty():
		info.text = "No changes found in %s." % root_dir
	else:
		info.text = "%d changed and %d new files in %s." % [changed.size() - n_new, n_new, root_dir]
	list_lbl.text = "\n".join(changed.map(func(c): return ("+ " if c[1] == "new" else "* ") + c[0]))
	make_btn.disabled = changed.is_empty()
	return changed

func _walk(abs_dir: String, rel: String) -> void:
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.include_hidden = false
	for sub in da.get_directories():
		_walk(abs_dir + "/" + sub, rel + "/" + sub)
	for f in da.get_files():
		if f.get_extension() in SKIP_EXT:
			continue
		var r := rel + "/" + f
		var md5 := FileAccess.get_md5(abs_dir + "/" + f)
		if not manifest.has(r) and not known.has(r):
			changed.append([r, "new"])
		elif String(manifest.get(r, "")) != md5 and not md5 in known.get(r, []):
			changed.append([r, "changed"])

## Writes the ZIP next to the game folder's parent (e.g. Documents) and inside the game folder.
func make_zip() -> String:
	if changed.is_empty():
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_").substr(0, 13)
	var name := "Gatekeeper_changes_%s.zip" % stamp
	var targets := [root_dir.get_base_dir() + "/" + name, ProjectSettings.globalize_path("res://") + name]
	var written := ""
	for path in targets:
		var zp := ZIPPacker.new()
		if zp.open(path) != OK:
			continue
		for c in changed:
			var bytes := FileAccess.get_file_as_bytes(root_dir + "/" + c[0])
			zp.start_file(c[0])
			zp.write_file(bytes)
			zp.close_file()
		zp.close()
		written = path
		break
	if written == "":
		info.text = "Couldn't write the ZIP (no permission?)."
	else:
		info.text = "Made %s with %d files. In the chat with Claude, tap attach and pick this file." % [written, changed.size()]
	return written

# --- folder picker ------------------------------------------------------------------------

func _build_picker() -> void:
	picker = VBoxContainer.new()
	picker.visible = false
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picker.add_theme_constant_override("separation", 6)
	add_child(picker)
	var top := HBoxContainer.new()
	top.add_child(UI.button("Up", func(): _browse(pick_dir.get_base_dir()), 42))
	pick_lbl = UI.label("", 13, UI.ACCENT)
	pick_lbl.clip_text = true
	pick_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(pick_lbl)
	top.add_child(UI.button("X", _close_picker, 42))
	picker.add_child(top)
	picker.add_child(UI.label("Open the old game folder (the one with project.godot), then tap Use.", 13))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pick_list = VBoxContainer.new()
	pick_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(pick_list)
	picker.add_child(sc)
	picker.add_child(UI.button("USE THIS FOLDER", _use_folder, 48))

func _open_picker() -> void:
	if OS.get_name() == "Android":
		OS.request_permissions()
	var start := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if not DirAccess.dir_exists_absolute(start):
		start = "/storage/emulated/0"
	main_box.visible = false
	picker.visible = true
	_browse(start)

func _close_picker() -> void:
	picker.visible = false
	main_box.visible = true

func _browse(d: String) -> void:
	if d == "":
		d = "/"
	pick_dir = d
	pick_lbl.text = d
	for c in pick_list.get_children():
		c.queue_free()
	var da := DirAccess.open(d)
	if da == null:
		pick_list.add_child(UI.label("Can't open this folder.", 14))
		return
	var subs := Array(da.get_directories())
	subs.sort()
	for s in subs:
		if s.begins_with("."):
			continue
		var b := UI.button(s + ("   (game)" if FileAccess.file_exists(d + "/" + s + "/project.godot") else ""),
			_browse.bind(d.trim_suffix("/") + "/" + s), 42)
		pick_list.add_child(b)

func _use_folder() -> void:
	if not FileAccess.file_exists(pick_dir + "/project.godot"):
		pick_lbl.text = "That folder has no project.godot. Open the game folder itself."
		return
	_close_picker()
	scan(pick_dir)
