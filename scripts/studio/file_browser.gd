## Phone picture browser (like the old ThumbnailFileBrowser): folders + image thumbnails,
## 9 per page, thumbnails load one per frame. Emits file_chosen(path) or closed.
extends VBoxContainer

signal file_chosen(path: String)
signal closed

const UI = preload("res://scripts/ui/ui_kit.gd")
const PHONE_DIRS := ["/storage/emulated/0/Pictures", "/storage/emulated/0/Download",
	"/storage/emulated/0/DCIM", "/storage/emulated/0"]
const IMG_EXT := ["png", "jpg", "jpeg", "webp", "bmp"]
const PER_PAGE := 9

static var last_dir := ""          # shared between tools
static var thumbs := {}

var dir := ""
var files: Array = []
var page := 0
var queue: Array = []
var path_lbl: Label
var grid: GridContainer

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bh := HBoxContainer.new()
	bh.add_child(UI.button("Up", go_up, 40))
	path_lbl = UI.label("", 12, UI.ACCENT)
	path_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_lbl.clip_text = true
	bh.add_child(path_lbl)
	bh.add_child(UI.button("X", func(): closed.emit(), 40))
	add_child(bh)
	grid = GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(grid)
	var nav := HBoxContainer.new()
	for spec in [["<<", -99], ["<", -1], [">", 1], [">>", 99]]:
		var b := UI.button(spec[0], _page.bind(spec[1]), 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nav.add_child(b)
	add_child(nav)

## Opens at the last folder used, or the first phone picture folder that exists.
func open(start: String = "") -> void:
	if OS.get_name() == "Android":
		OS.request_permissions()
	var d := start if start != "" else last_dir
	if d == "" or not DirAccess.dir_exists_absolute(d):
		for c in PHONE_DIRS + [OS.get_system_dir(OS.SYSTEM_DIR_PICTURES), OS.get_environment("HOME"), "res://"]:
			if c != "" and DirAccess.dir_exists_absolute(c):
				d = c
				break
	visible = true
	browse(d)

func browse(d: String) -> void:
	dir = d
	last_dir = d
	page = 0
	files = []
	var da := DirAccess.open(d)
	if da != null:
		da.include_hidden = false
		var dirs := Array(da.get_directories())
		dirs.sort()
		for x in dirs:
			files.append({"name": x, "dir": true})
		var imgs := []
		for fn in da.get_files():
			if fn.get_extension().to_lower() in IMG_EXT:
				imgs.append(fn)
		imgs.sort()
		for fn in imgs:
			files.append({"name": fn, "dir": false})
	_show()
	if da == null:
		path_lbl.text = "Can't open %s (permission?)" % d

func go_up() -> void:
	var up := dir.get_base_dir()
	if up != "" and up != dir:
		browse(up)

func _page(d: int) -> void:
	var last := maxi(0, (files.size() - 1) / PER_PAGE)
	page = clampi(page + d, 0, last) if absi(d) < 99 else (0 if d < 0 else last)
	_show()

func _show() -> void:
	for c in grid.get_children():
		c.queue_free()
	queue = []
	var start := page * PER_PAGE
	for i in range(start, mini(start + PER_PAGE, files.size())):
		var e: Dictionary = files[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(100, 96)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 11)
		var p := dir.path_join(e["name"])
		b.text = ("[%s]" % e["name"]) if e["dir"] else e["name"]
		if e["dir"]:
			b.pressed.connect(browse.bind(p))
		else:
			b.pressed.connect(func(): file_chosen.emit(p))
			if thumbs.has(p):
				b.icon = thumbs[p]
			else:
				queue.append([p, b])
		grid.add_child(b)
	var n := maxi(1, ceili(files.size() / float(PER_PAGE)))
	path_lbl.text = "%s  (%d/%d)" % [dir, page + 1, n]

func _process(_d: float) -> void:
	if queue.is_empty() or not visible:
		return
	var job: Array = queue.pop_front()
	var b: Button = job[1]
	if not is_instance_valid(b):
		return
	var img := Image.load_from_file(job[0])
	if img == null or img.is_empty():
		return
	var m := maxi(img.get_width(), img.get_height())
	var s := 72.0 / m
	img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)),
		Image.INTERPOLATE_NEAREST if m <= 96 else Image.INTERPOLATE_BILINEAR)
	var tex := ImageTexture.create_from_image(img)
	thumbs[job[0]] = tex
	b.icon = tex
