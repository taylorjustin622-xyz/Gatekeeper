## Pixel Forge: turns any picture into a GBC-style monster sprite.
## Default output: 96x96, up to 8 colours.
## Pipeline (ideas from the old sprite_editor import, ripper engines G/H and sprite_ripper):
##   crop -> shrink -> background removal (alpha, or flood-fill from the border with a colour
##   tolerance so the same colour inside the monster survives) -> trim -> fit into the sprite
##   size by area coverage -> k-means palette snapped to real colours, sorted dark->light ->
##   cleanup (specks, spurs, pinholes, majority smoothing) -> optional dark outline.
## Pixels are digit strings: 0 = transparent, 1..N = palette slot (1 = darkest).
extends RefCounted

const WORK_MAX := 256
# last pixel-grid reading (the Studio converts the same picture twice per change)
static var _cache_key := ""
static var _cache_grid := 0.0
static var _cache_nat: Image = null
const MAX_COLORS := 8     # monster sprites: up to 8 colours
## Sprite size by how big the creature is (not how strong): pups and imps are small,
## person-sized things medium, hulking and giant things large. Sprites are saved at this size
## and drawn 1:1, all standing on the same ground line.
const SIZE_PX := {"small": 64, "medium": 96, "large": 128}

static func sprite_px(sp: Dictionary) -> int:
	return SIZE_PX.get(String(sp.get("size", "medium")), 96)

static func default_opts() -> Dictionary:
	return {"size": 96, "colors": 8, "fill": 100, "bg_tol": 25, "outline": true, "cleanup": 1, "source": "pixel",
		"crop": Rect2(0, 0, 1, 1), "align": "bottom", "contrast": 0}

## Shrinks and crops the source to a working image (RGBA8).
static func prepare(src: Image, crop: Rect2 = Rect2(0, 0, 1, 1)) -> Image:
	var img: Image = src.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var r := Rect2i(int(crop.position.x * img.get_width()), int(crop.position.y * img.get_height()),
		maxi(1, int(crop.size.x * img.get_width())), maxi(1, int(crop.size.y * img.get_height())))
	r = r.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	if r.size.x < 1 or r.size.y < 1:
		return img
	img = img.get_region(r)
	var m := maxi(img.get_width(), img.get_height())
	if m > WORK_MAX:
		var s := float(WORK_MAX) / m
		img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_BILINEAR)
	return img

static func _dist(a: Color, b: Color) -> float:
	# weighted RGB distance (eyes are most sensitive to green)
	var dr := a.r - b.r
	var dg := a.g - b.g
	var db := a.b - b.b
	return sqrt(2.0 * dr * dr + 4.0 * dg * dg + 3.0 * db * db) / 3.0

## Most common border colour (quantised), used as the background key.
static func border_key(img: Image) -> Color:
	var counts := {}
	var best := Color.WHITE
	var best_n := -1
	for p in _border(img):
		var c := img.get_pixel(p.x, p.y)
		var k := Color8(int(c.r8 / 16) * 16, int(c.g8 / 16) * 16, int(c.b8 / 16) * 16)
		counts[k] = counts.get(k, 0) + 1
		if counts[k] > best_n:
			best_n = counts[k]
			best = c
	return best

static func _border(img: Image) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var out := []
	for x in w:
		out.append(Vector2i(x, 0))
		out.append(Vector2i(x, h - 1))
	for y in range(1, h - 1):
		out.append(Vector2i(0, y))
		out.append(Vector2i(w - 1, y))
	return out

static func has_transparent_border(img: Image) -> bool:
	var n := 0
	var pts := _border(img)
	for p in pts:
		if img.get_pixel(p.x, p.y).a < 0.5:
			n += 1
	return n * 3 > pts.size()

## Suggests a background tolerance from how noisy the border is (old engine G auto-tune).
static func auto_tolerance(img: Image) -> int:
	var key := border_key(img)
	var ds := []
	for p in _border(img):
		ds.append(_dist(img.get_pixel(p.x, p.y), key))
	ds.sort()
	var p75: float = ds[int(ds.size() * 0.75)] if not ds.is_empty() else 0.0
	return clampi(int(p75 * 100.0 * 1.6) + 10, 8, 60)

## Foreground mask (1 = monster). Alpha if the picture has a transparent border,
## otherwise a flood fill from the border through colours close to the background key.
static func mask(img: Image, tol: int) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var m := PackedByteArray()
	m.resize(w * h)
	if has_transparent_border(img):
		for y in h:
			for x in w:
				m[y * w + x] = 1 if img.get_pixel(x, y).a >= 0.4 else 0
		return m
	m.fill(1)
	var key := border_key(img)
	var t := tol / 100.0 * 0.5
	var stack := _border(img)
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
			continue
		var i := p.y * w + p.x
		if m[i] == 0:
			continue
		var c := img.get_pixel(p.x, p.y)
		if c.a >= 0.4 and _dist(c, key) > t:
			continue
		m[i] = 0
		stack.append(p + Vector2i.RIGHT)
		stack.append(p + Vector2i.LEFT)
		stack.append(p + Vector2i.DOWN)
		stack.append(p + Vector2i.UP)
	return m

static func _bbox(m: PackedByteArray, w: int, h: int) -> Rect2i:
	var x0 := w
	var y0 := h
	var x1 := -1
	var y1 := -1
	for y in h:
		for x in w:
			if m[y * w + x] == 1:
				x0 = mini(x0, x)
				y0 = mini(y0, y)
				x1 = maxi(x1, x)
				y1 = maxi(y1, y)
	if x1 < 0:
		return Rect2i()
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)

## Separate sprites on a sheet (old sprite_ripper): connected shapes in reading order,
## returned as crop rects in 0..1 coordinates of the source.
static func find_sprites(src: Image, tol: int = -1, min_area: int = 30) -> Array:
	var img := prepare(src)
	var w := img.get_width()
	var h := img.get_height()
	var m := mask(img, tol if tol >= 0 else auto_tolerance(img))
	var seen := PackedByteArray()
	seen.resize(w * h)
	var boxes := []
	for y in h:
		for x in w:
			var i := y * w + x
			if m[i] == 0 or seen[i] == 1:
				continue
			var x0 := x
			var y0 := y
			var x1 := x
			var y1 := y
			var area := 0
			var stack := [Vector2i(x, y)]
			seen[i] = 1
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				area += 1
				x0 = mini(x0, p.x)
				y0 = mini(y0, p.y)
				x1 = maxi(x1, p.x)
				y1 = maxi(y1, p.y)
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var q := p + Vector2i(dx, dy)
						if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h:
							continue
						var j := q.y * w + q.x
						if m[j] == 1 and seen[j] == 0:
							seen[j] = 1
							stack.append(q)
			if area >= min_area:
				boxes.append(Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1))
	# reading order: rows grouped by vertical overlap, then left to right
	boxes.sort_custom(func(a, b):
		var row_tol := mini(a.size.y, b.size.y) / 2
		if absi(a.get_center().y - b.get_center().y) > row_tol:
			return a.position.y < b.position.y
		return a.position.x < b.position.x)
	var out := []
	for b in boxes:
		var pad := 2
		var r := Rect2i(b.position - Vector2i(pad, pad), b.size + Vector2i(pad * 2, pad * 2)).intersection(Rect2i(0, 0, w, h))
		out.append(Rect2(float(r.position.x) / w, float(r.position.y) / h, float(r.size.x) / w, float(r.size.y) / h))
	return out

## Fits the masked monster into the sprite grid. Returns {cells: Array[Color or null], w}.
static func _downsample(img: Image, m: PackedByteArray, size: int, margin: int, align: String, mode: bool = true, fill: float = 1.0) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var bb := _bbox(m, w, h)
	var cells := []
	cells.resize(size * size)
	if bb.size.x == 0:
		return cells
	var inner := maxi(4, int((size - margin * 2) * clampf(fill, 0.2, 1.0)))
	var scale := float(inner) / maxi(bb.size.x, bb.size.y)
	var ow := clampi(roundi(bb.size.x * scale), 1, inner)
	var oh := clampi(roundi(bb.size.y * scale), 1, inner)
	var ox := (size - ow) / 2
	var oy := size - margin - oh if align == "bottom" else (size - oh) / 2
	for cy in oh:
		for cx in ow:
			var sx0 := bb.position.x + cx / scale
			var sy0 := bb.position.y + cy / scale
			var span := 1.0 / scale
			var steps := clampi(ceili(span), 1, 6)
			var fg := 0
			var tot := 0
			var acc := Vector3()
			var votes := {}
			for j in steps:
				for i in steps:
					var sx := mini(int(sx0 + (i + 0.5) * span / steps), w - 1)
					var sy := mini(int(sy0 + (j + 0.5) * span / steps), h - 1)
					tot += 1
					if m[sy * w + sx] == 1:
						fg += 1
						var c := img.get_pixel(sx, sy)
						acc += Vector3(c.r, c.g, c.b)
						var q := Color8(int(c.r8 / 20) * 20, int(c.g8 / 20) * 20, int(c.b8 / 20) * 20)
						if not votes.has(q):
							votes[q] = [0, Vector3()]
						votes[q][0] += 1
						votes[q][1] += Vector3(c.r, c.g, c.b)
			if fg * 10 >= tot * 4:
				acc /= fg
				if mode and not votes.is_empty():
					# pixel art: keep the most common colour, so outlines don't blur into the fill
					var best_n := 0
					for k in votes:
						if votes[k][0] > best_n:
							best_n = votes[k][0]
							acc = votes[k][1] / votes[k][0]
				cells[(oy + cy) * size + ox + cx] = Color(acc.x, acc.y, acc.z)
	return cells

## k-means with frequency-based distinct seeds; centroids snapped to real sampled colours.
static func palette(colors: Array, k: int) -> Array:
	if colors.is_empty():
		return []
	# seeds: most frequent quantised colours that are far enough apart
	var freq := {}
	var rep := {}
	for c in colors:
		var q := Color8(int(c.r8 / 24) * 24, int(c.g8 / 24) * 24, int(c.b8 / 24) * 24)
		freq[q] = freq.get(q, 0) + 1
		rep[q] = c
	var keys := freq.keys()
	keys.sort_custom(func(a, b): return freq[a] > freq[b])
	var seeds := [rep[keys[0]]]
	while seeds.size() < k and seeds.size() < keys.size():
		var best_q = null
		var best_score := -1.0
		for q in keys:
			if freq[q] * 200 < colors.size():
				continue          # ignore specks (< 0.5% of the sprite)
			var dmin := 99.0
			for sd in seeds:
				dmin = minf(dmin, _dist(rep[q], sd))
			var score := dmin * sqrt(float(freq[q]))
			if score > best_score:
				best_score = score
				best_q = q
		if best_q == null or best_score <= 0.0:
			break
		seeds.append(rep[best_q])
	var cent := seeds.duplicate()
	for _it in 10:
		var sums := []
		var ns := []
		for i in cent.size():
			sums.append(Vector3())
			ns.append(0)
		for c in colors:
			var bi := _nearest(c, cent)
			sums[bi] += Vector3(c.r, c.g, c.b)
			ns[bi] += 1
		for i in cent.size():
			if ns[i] > 0:
				var v: Vector3 = sums[i] / ns[i]
				cent[i] = Color(v.x, v.y, v.z)
	# snap each centroid to the closest real colour in the picture
	for i in cent.size():
		var best: Color = colors[0]
		var bd := 99.0
		for c in colors:
			var d := _dist(c, cent[i])
			if d < bd:
				bd = d
				best = c
		cent[i] = best
	cent.sort_custom(func(a, b): return a.get_luminance() < b.get_luminance())
	# drop exact duplicates
	var out := []
	for c in cent:
		if not c in out:
			out.append(c)
	return out

static func _nearest(c: Color, pal: Array) -> int:
	var bi := 0
	var bd := 99.0
	for i in pal.size():
		var d := _dist(c, pal[i])
		if d < bd:
			bd = d
			bi = i
	return bi

static func outline_color(pal: Array) -> Color:
	if pal.is_empty():
		return Color8(24, 16, 24)
	var d: Color = pal[0]
	return Color(d.r * 0.35, d.g * 0.3, d.b * 0.4)

## The whole pipeline. Returns {px, palette (Color array, slot 1..N), size, image, error}.
static func forge(src: Image, o: Dictionary) -> Dictionary:
	var opts := default_opts()
	opts.merge(o, true)
	var size := int(opts["size"])
	var margin := 1 if opts["outline"] else 0
	var fill := int(opts.get("fill", 100)) / 100.0
	var cells := []
	var grid := 0.0
	if opts.get("source", "pixel") == "pixel":
		# Pixel art: read the picture on its own pixel grid, then shrink only by whole steps,
		# so nothing is stretched or skewed.
		var key := "%d|%s" % [src.get_instance_id(), str(opts["crop"])]
		var nat: Image = null
		if _cache_key == key:
			grid = _cache_grid
			nat = _cache_nat
		else:
			var full := crop_full(src, opts["crop"])
			grid = detect_grid(full)
			nat = native(full, grid) if grid >= 3.0 else null
			_cache_key = key
			_cache_grid = grid
			_cache_nat = nat
		if grid >= 3.0 and nat != null:
			nat = nat.duplicate()
			if int(opts["contrast"]) != 0:
				nat.adjust_bcs(1.0, 1.0 + int(opts["contrast"]) / 100.0, 1.0)
			var nm := mask(nat, int(opts["bg_tol"]))
			if opts.get("gaps", true):
				nm = remove_gaps(nat, nm, int(opts["bg_tol"]))
			nm = defringe(nat, nm)
			cells = _place_whole_steps(nat, nm, size, margin, fill, opts["align"], float(opts.get("squeeze", 1.35)))
	if cells.is_empty():
		var img := prepare(src, opts["crop"])
		if int(opts["contrast"]) != 0:
			img.adjust_bcs(1.0, 1.0 + int(opts["contrast"]) / 100.0, 1.0)
		var m := mask(img, int(opts["bg_tol"]))
		if opts.get("gaps", true) and opts.get("source", "pixel") == "pixel":
			m = remove_gaps(img, m, int(opts["bg_tol"]))
		cells = _downsample(img, m, size, margin, opts["align"], opts.get("source", "pixel") == "pixel", fill)
	var samples := []
	for c in cells:
		if c != null:
			samples.append(c)
	if samples.is_empty():
		return {"error": "Couldn't find a monster - try a lower background tolerance or a tighter crop."}
	var ncol := clampi(int(opts["colors"]), 2, MAX_COLORS)
	var fills := ncol - (1 if opts["outline"] else 0)
	var pal := palette(samples, fills)
	var base := 1 if opts["outline"] else 0
	var idx := PackedByteArray()
	idx.resize(size * size)
	for i in cells.size():
		if cells[i] != null:
			idx[i] = base + 1 + _nearest(cells[i], pal)
	idx = cleanup(idx, size, int(opts["cleanup"]))
	var full := pal.duplicate()
	if opts["outline"]:
		full.push_front(outline_color(pal))
		idx = add_outline(idx, size, 1)
	var px := idx_to_str(idx)
	return {"px": px, "palette": full, "size": size, "image": to_image(px, size, full), "error": "", "grid": grid}

# --- pixel-art grid ----------------------------------------------------------------------

static func crop_full(src: Image, crop: Rect2) -> Image:
	var img: Image = src.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var r := Rect2i(int(crop.position.x * img.get_width()), int(crop.position.y * img.get_height()),
		maxi(1, int(crop.size.x * img.get_width())), maxi(1, int(crop.size.y * img.get_height())))
	r = r.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	return img.get_region(r) if r.size.x > 0 and r.size.y > 0 else img

## Size of one art pixel in screen pixels (0 if the picture isn't clean pixel art).
## Finds strong colour edges along rows and columns and takes the most common spacing.
static func detect_grid(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	if w < 48 or h < 48:
		return 0.0
	var px := _axis_period(img, true)
	var py := _axis_period(img, false)
	if px[0] < 3.0 or py[0] < 3.0 or absf(px[0] - py[0]) > maxf(px[0], py[0]) * 0.12:
		return 0.0
	return (px[0] + py[0]) / 2.0

## [period, phase] along x (cols=true) or y.
## Only the strongest edges vote (JPEG's faint 8x8 block seams would otherwise look like a
## grid), and each candidate size is scored by how well those edges line up with it. Among
## sizes that fit well, the largest wins: half the true size also lines up, double does not.
static func _axis_period(img: Image, cols: bool) -> Array:
	var n := img.get_width() if cols else img.get_height()
	var other := img.get_height() if cols else img.get_width()
	var step := maxi(1, other / 384)
	var diffs := PackedFloat32Array()
	diffs.resize(n)
	for i in range(1, n):
		var sum := 0.0
		var j := 0
		while j < other:
			var a := img.get_pixel(i, j) if cols else img.get_pixel(j, i)
			var b := img.get_pixel(i - 1, j) if cols else img.get_pixel(j, i - 1)
			sum += absf(a.get_luminance() - b.get_luminance()) + absf(a.r - b.r) * 0.3 + absf(a.b - b.b) * 0.3
			j += step
		diffs[i] = sum
	var peaks := []
	for i in range(2, n - 1):
		if diffs[i] > 0.0 and diffs[i] >= diffs[i - 1] and diffs[i] >= diffs[i + 1]:
			peaks.append([i, diffs[i]])
	if peaks.size() < 12:
		return [0.0, 0.0]
	peaks.sort_custom(func(x, y): return x[1] > y[1])
	peaks = peaks.slice(0, maxi(20, peaks.size() / 6))
	var tot := 0.0
	for pk in peaks:
		tot += pk[1]
	var scores := []
	var best := 0.0
	var pp := 4.0
	var top := minf(64.0, n / 6.0)
	while pp <= top:
		var sx := 0.0
		var sy := 0.0
		for pk in peaks:
			var ang: float = TAU * pk[0] / pp
			sx += pk[1] * cos(ang)
			sy += pk[1] * sin(ang)
		var r := sqrt(sx * sx + sy * sy) / tot
		scores.append([pp, r, sx, sy])
		best = maxf(best, r)
		pp += 0.05
	if best < 0.6:
		return [0.0, 0.0]
	var pick: Array = []
	for sc in scores:
		if sc[1] >= best * 0.8:
			pick = sc
	var period: float = pick[0]
	var phase := fposmod(atan2(pick[3], pick[2]) / TAU * period, period)
	return [period, phase]

## One colour per art pixel: the median of a few samples around each cell's centre.
static func native(img: Image, p: float) -> Image:
	var phx: float = _axis_period(img, true)[1]
	var phy: float = _axis_period(img, false)[1]
	var w := img.get_width()
	var h := img.get_height()
	var cols := int((w - phx) / p)
	var rows := int((h - phy) / p)
	var out := Image.create(maxi(1, cols), maxi(1, rows), false, Image.FORMAT_RGBA8)
	var d := maxi(1, int(p / 5.0))
	for y in rows:
		for x in cols:
			var cx := int(phx + (x + 0.5) * p)
			var cy := int(phy + (y + 0.5) * p)
			var rs := []
			var gs := []
			var bs := []
			var a_s := []
			for dy in [-d, 0, d]:
				for dx in [-d, 0, d]:
					var c := img.get_pixel(clampi(cx + dx, 0, w - 1), clampi(cy + dy, 0, h - 1))
					rs.append(c.r)
					gs.append(c.g)
					bs.append(c.b)
					a_s.append(c.a)
			rs.sort()
			gs.sort()
			bs.sort()
			a_s.sort()
			out.set_pixel(x, y, Color(rs[4], gs[4], bs[4], a_s[4]))
	return out

## Background boxed in by the monster (between an arm and the body, inside a banner pole...):
## patches of the background colour that the edge flood fill couldn't reach.
static func remove_gaps(img: Image, m: PackedByteArray, tol: int) -> PackedByteArray:
	if has_transparent_border(img):
		return m
	var w := img.get_width()
	var h := img.get_height()
	var key := border_key(img)
	var t := maxf(0.035, tol / 100.0 * 0.25)
	var out := m.duplicate()
	var seen := PackedByteArray()
	seen.resize(w * h)
	for y in h:
		for x in w:
			var i := y * w + x
			if m[i] == 0 or seen[i] == 1 or _dist(img.get_pixel(x, y), key) > t:
				continue
			var comp := []
			var stack := [Vector2i(x, y)]
			seen[i] = 1
			while not stack.is_empty():
				var q: Vector2i = stack.pop_back()
				comp.append(q)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = q + d
					if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h:
						continue
					var j := n.y * w + n.x
					if m[j] == 1 and seen[j] == 0 and _dist(img.get_pixel(n.x, n.y), key) <= t:
						seen[j] = 1
						stack.append(n)
			# tiny specks are highlights (eye glints). A real gap is ringed by outline or body colour;
			# a pale patch that fades into other pale shades is part of the monster (white fur, armour).
			if comp.size() >= 4 and _ringed_by_colour(img, comp, seen, w, h):
				for q in comp:
					out[q.y * w + q.x] = 0
	return out

static func _ringed_by_colour(img: Image, comp: Array, inside: PackedByteArray, w: int, h: int) -> bool:
	var dark := 0
	var total := 0
	var done := {}
	for q in comp:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = q + d
			if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h or inside[n.y * w + n.x] == 1 or done.has(n):
				continue
			done[n] = true
			total += 1
			if img.get_pixel(n.x, n.y).get_luminance() < 0.45:
				dark += 1
	return total > 0 and dark * 2 >= total

## Soft edge pixels outside the outline (the art tool's blend between a dark outline and the
## white background): pale pixels touching the background with a dark outline pixel beside them.
static func defringe(img: Image, m: PackedByteArray) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var out := m.duplicate()
	for pass_i in 2:
		var src := out.duplicate()
		for y in h:
			for x in w:
				var i := y * w + x
				if src[i] == 0:
					continue
				var c := img.get_pixel(x, y)
				if c.get_luminance() < 0.45:
					continue
				var touches_bg := false
				var by_outline := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = Vector2i(x, y) + d
					if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h or src[n.y * w + n.x] == 0:
						touches_bg = true
					elif img.get_pixel(n.x, n.y).get_luminance() < 0.1:
						by_outline = true
				if touches_bg and by_outline:
					out[i] = 0
	return out

## Fit the monster into the box by shrinking only in whole steps (1x, 2x, 3x...): each output
## pixel is one block of art pixels; a block crossed by a dark line keeps the line.
static func _place_whole_steps(img: Image, m: PackedByteArray, size: int, margin: int, fill: float, align: String, squeeze_max: float = 1.35) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var bb := _bbox(m, w, h)
	var cells := []
	cells.resize(size * size)
	if bb.size.x == 0:
		return []
	var box := size - margin * 2
	var inner := maxi(4, int(box * clampf(fill, 0.2, 1.0)))
	var big := float(maxi(bb.size.x, bb.size.y))
	if big > box and big <= box * squeeze_max and fill >= 0.99:
		# only a little too big: drop a few evenly spaced rows/columns instead of halving it
		var k := box / big
		var nw := maxi(1, int(bb.size.x * k))
		var nh := maxi(1, int(bb.size.y * k))
		var img2 := Image.create(nw, nh, false, Image.FORMAT_RGBA8)
		var m2 := PackedByteArray()
		m2.resize(nw * nh)
		for y in nh:
			for x in nw:
				var sx := bb.position.x + mini(bb.size.x - 1, int((x + 0.5) / k))
				var sy := bb.position.y + mini(bb.size.y - 1, int((y + 0.5) / k))
				img2.set_pixel(x, y, img.get_pixel(sx, sy))
				m2[y * nw + x] = m[sy * w + sx]
		return _place_whole_steps(img2, m2, size, margin, fill, align, squeeze_max)
	# the whole step closest to the wanted size, but never bigger than the box
	var r := maxi(maxi(1, ceili(big / box)), roundi(big / inner))
	var ow := ceili(bb.size.x / float(r))
	var oh := ceili(bb.size.y / float(r))
	var ox := (size - ow) / 2
	var oy := size - margin - oh if align == "bottom" else (size - oh) / 2
	for cy in oh:
		for cx in ow:
			var fg := 0
			var dark := 0
			var darkest := Color(1, 1, 1)
			var votes := {}
			for j in r:
				for i in r:
					var x := bb.position.x + cx * r + i
					var y := bb.position.y + cy * r + j
					if x >= bb.end.x or y >= bb.end.y or m[y * w + x] == 0:
						continue
					fg += 1
					var c := img.get_pixel(x, y)
					if c.get_luminance() < 0.07:
						dark += 1
						if c.get_luminance() < darkest.get_luminance():
							darkest = c
					var q := Color8(int(c.r8 / 16) * 16, int(c.g8 / 16) * 16, int(c.b8 / 16) * 16)
					if not votes.has(q):
						votes[q] = [0, Vector3()]
					votes[q][0] += 1
					votes[q][1] += Vector3(c.r, c.g, c.b)
			if fg * 2 < r * r and dark == 0:
				continue
			var col: Color
			if fg * 2 < r * r:
				# mostly background: an edge block is outline or nothing, never a pale fringe
				col = Color(darkest.r, darkest.g, darkest.b)
			elif dark > 0 and dark * 4 >= r * r:
				col = Color(darkest.r, darkest.g, darkest.b)
			else:
				var best := 0
				var acc := Vector3()
				for k in votes:
					if votes[k][0] > best:
						best = votes[k][0]
						acc = votes[k][1] / votes[k][0]
				col = Color(acc.x, acc.y, acc.z)
			var px := ox + cx
			var py := oy + cy
			if px >= 0 and py >= 0 and px < size and py < size:
				cells[py * size + px] = col
	return cells

## Cleanup passes. 1: remove lone specks + majority smoothing. 2: also spurs and pinholes.
static func cleanup(idx: PackedByteArray, size: int, level: int) -> PackedByteArray:
	if level <= 0:
		return idx
	var out := idx.duplicate()
	var at := func(a: PackedByteArray, x: int, y: int) -> int:
		return 0 if x < 0 or y < 0 or x >= size or y >= size else a[y * size + x]
	for y in size:
		for x in size:
			var v: int = at.call(idx, x, y)
			var n4 := [at.call(idx, x + 1, y), at.call(idx, x - 1, y), at.call(idx, x, y + 1), at.call(idx, x, y - 1)]
			var fg8 := 0
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if (dx != 0 or dy != 0) and at.call(idx, x + dx, y + dy) > 0:
						fg8 += 1
			if v > 0 and fg8 == 0:
				out[y * size + x] = 0           # lone speck
				continue
			if v > 0 and n4.count(n4[0]) == 4 and n4[0] > 0 and n4[0] != v:
				out[y * size + x] = n4[0]       # single odd pixel inside a colour area
				continue
			if level >= 2:
				var fg4 := 4 - n4.count(0)
				if v > 0 and fg4 <= 1 and fg8 <= 2:
					out[y * size + x] = 0       # thin spur
				elif v == 0 and fg4 == 4:
					out[y * size + x] = _majority(n4)   # pinhole
	return out

static func _majority(vals: Array) -> int:
	var best := 0
	var bn := -1
	for v in vals:
		if vals.count(v) > bn:
			bn = vals.count(v)
			best = v
	return best

## Dark outline: every empty cell touching the monster (4-way) becomes slot `slot`.
static func add_outline(idx: PackedByteArray, size: int, slot: int) -> PackedByteArray:
	var out := idx.duplicate()
	for y in size:
		for x in size:
			if idx[y * size + x] != 0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < size and q.y < size and idx[q.y * size + q.x] > slot:
					out[y * size + x] = slot
					break
	return out

static func idx_to_str(idx: PackedByteArray) -> String:
	var s := PackedStringArray()
	s.resize(idx.size())
	for i in idx.size():
		s[i] = str(idx[i])
	return "".join(s)

static func to_image(px: String, size: int, pal: Array) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in mini(px.length(), size * size):
		var v := px.unicode_at(i) - 48
		if v > 0 and v <= pal.size():
			img.set_pixel(i % size, i / size, pal[v - 1])
	return img

## Loads an existing sprite PNG back into pixels + palette (for re-editing).
## Exact if it has <= max_colors colours, otherwise quantised.
static func from_image(img: Image, max_colors: int = MAX_COLORS) -> Dictionary:
	var im: Image = img.duplicate()
	im.convert(Image.FORMAT_RGBA8)
	var size := maxi(im.get_width(), im.get_height())
	var cols := []
	var counts := {}
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y)
			if c.a >= 0.5:
				var o := Color(c.r, c.g, c.b)
				counts[o] = counts.get(o, 0) + 1
				cols.append(o)
	var pal: Array
	if counts.size() <= max_colors:
		pal = counts.keys()
		pal.sort_custom(func(a, b): return a.get_luminance() < b.get_luminance())
	else:
		pal = palette(cols, max_colors)
	var idx := PackedByteArray()
	idx.resize(size * size)
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y)
			if c.a >= 0.5:
				idx[y * size + x] = 1 + _nearest(Color(c.r, c.g, c.b), pal)
	return {"px": idx_to_str(idx), "palette": pal, "size": size}

static func hex(c: Color) -> String:
	return "#" + c.to_html(false)
