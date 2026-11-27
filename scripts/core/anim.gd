## Move animations: data helpers, rendering and procedural generators.
## An animation is JSON:
##   {id, name, size (16|32), place ("each"|"center"), palette: [4 hex colours, index 0 = clear],
##    frames: [{px: size*size chars '0'-'3', dur: ticks at 30/s, flash: bool, shake: px}]}
extends RefCounted

const PLACES := ["each", "center"]

static func blank_px(size: int) -> String:
	return "0".repeat(size * size)

static func new_anim(id: String, size: int = 16) -> Dictionary:
	return {"id": id, "name": "NewAnim", "size": size, "place": "each",
		"palette": ["#00000000", "#f8f0b0", "#e88030", "#702818"],
		"frames": [{"px": blank_px(size), "dur": 3, "flash": false, "shake": 0}]}

static func palette_colors(anim: Dictionary) -> Array:
	var out := []
	var pal: Array = anim.get("palette", [])
	for i in 4:
		out.append(Color(pal[i]) if i < pal.size() else Color.TRANSPARENT)
	out[0] = Color.TRANSPARENT
	return out

static func frame_image(anim: Dictionary, idx: int) -> Image:
	var size := int(anim.get("size", 16))
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var frames: Array = anim.get("frames", [])
	if idx < 0 or idx >= frames.size():
		return img
	var cols := palette_colors(anim)
	var px: String = frames[idx].get("px", "")
	for i in mini(px.length(), size * size):
		var c := px.unicode_at(i) - 48
		if c > 0 and c < 4:
			img.set_pixel(i % size, i / size, cols[c])
	return img

static func frame_textures(anim: Dictionary) -> Array:
	var out := []
	for i in anim.get("frames", []).size():
		out.append(ImageTexture.create_from_image(frame_image(anim, i)))
	return out

static func total_ticks(anim: Dictionary) -> int:
	var t := 0
	for fr in anim.get("frames", []):
		t += maxi(1, int(fr.get("dur", 3)))
	return t

# --- Generators ---------------------------------------------------------------------------

const GENERATORS := ["burst", "slash", "bolt", "rain", "sparkle", "rise", "swirl"]

## Ready-made palettes for the generator picker.
const PALETTES := {
	"fire": ["#00000000", "#f8f0b0", "#f08030", "#902010"],
	"ice": ["#00000000", "#ffffff", "#90d0f8", "#3060b0"],
	"bolt": ["#00000000", "#ffffff", "#f8e040", "#a06000"],
	"wind": ["#00000000", "#f0fff0", "#a0e0b0", "#408060"],
	"heal": ["#00000000", "#ffffff", "#80f0a0", "#208040"],
	"dark": ["#00000000", "#e0b0ff", "#9040c0", "#301040"],
	"plain": ["#00000000", "#ffffff", "#b0b0b0", "#505050"],
}

static func generate(kind: String, size: int, seed_value: int = 1) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var frames := []
	var k := size / 16.0          # scale factor so shapes look the same at 16 and 32
	var c := size / 2.0
	match kind:
		"burst":
			for r in [1.5, 3.0, 4.5, 6.0, 7.0, 7.5]:
				var rr: float = r * k
				var fn := func(x: int, y: int) -> int:
					var d := Vector2(x + 0.5 - c, y + 0.5 - c).length()
					if d < rr - 2.5 * k:
						return 0 if rr > 4.0 * k else 1
					if d < rr - 1.2 * k:
						return 2
					if d < rr:
						return 3
					return 0
				frames.append(_frame(size, fn, 2, r >= 7.0 and r < 7.5))
		"slash":
			for step in 6:
				var head: float = (step + 1) * size / 4.0
				var fn := func(x: int, y: int) -> int:
					var off := absf(float(x) - (size - 1 - float(y)))
					var pos := float(x)
					if pos > head:
						return 0
					if off <= 1.0 and pos >= head - size * 0.6:
						return 1 if off < 0.5 else 2
					if off <= 2.0 and pos >= head - size * 0.3:
						return 3
					return 0
				frames.append(_frame(size, fn, 2, false))
		"bolt":
			var path := []
			var px := size / 2
			for y in size:
				px = clampi(px + rng.randi_range(-2, 2), 3, size - 4)
				path.append(px)
			for step in 5:
				var reach := mini(size, (step + 1) * size / 3)
				var fn := func(x: int, y: int) -> int:
					if y >= reach or step >= 4:
						return 0
					var a: int = path[y]
					var b: int = path[maxi(0, y - 1)]
					var lo := mini(a, b)
					var hi := maxi(a, b)
					if x >= lo and x <= hi:
						return 1
					if x == lo - 1 or x == hi + 1:
						return 2
					return 0
				frames.append(_frame(size, fn, 2 if step < 3 else 3, step == 2))
		"rain":
			var drops := []
			for i in size / 2:
				drops.append(Vector2i(rng.randi_range(0, size - 1), rng.randi_range(-size, 0)))
			for step in 8:
				var shift := step * size / 6
				var fn := func(x: int, y: int) -> int:
					for d in drops:
						var dy: int = d.y + shift
						if x == d.x and y >= dy and y < dy + 3:
							return 1 if y == dy + 2 else 2
					return 0
				frames.append(_frame(size, fn, 2, false))
		"sparkle":
			var stars := []
			for i in 6:
				stars.append([Vector2i(rng.randi_range(2, size - 3), rng.randi_range(2, size - 3)), rng.randi_range(0, 3)])
			for step in 8:
				var fn := func(x: int, y: int) -> int:
					for st in stars:
						var age: int = step - int(st[1])
						if age < 0 or age > 3:
							continue
						var p: Vector2i = st[0]
						var dx := absi(x - p.x)
						var dy := absi(y - p.y)
						var arm := 2 if age == 1 else 1
						if dx == 0 and dy == 0:
							return 1
						if (dx == 0 and dy <= arm) or (dy == 0 and dx <= arm):
							return 2 if age < 3 else 3
					return 0
				frames.append(_frame(size, fn, 2, false))
		"rise":
			var bits := []
			for i in 5:
				bits.append(Vector2i(rng.randi_range(2, size - 3), rng.randi_range(0, size / 2)))
			for step in 8:
				var lift := step * size / 8
				var fn := func(x: int, y: int) -> int:
					for b in bits:
						var cy: int = size - 1 - b.y - lift + size / 2
						var dx := absi(x - b.x)
						var dy := absi(y - cy)
						if (dx == 0 and dy <= 1) or (dy == 0 and dx <= 1):
							if dx + dy == 0:
								return 1
							return 2 if step < 6 else 3
					return 0
				frames.append(_frame(size, fn, 3, false))
		"swirl":
			for step in 8:
				var ang0 := step * 0.8
				var fn := func(x: int, y: int) -> int:
					var v := Vector2(x + 0.5 - c, y + 0.5 - c)
					var d := v.length() / c
					if d > 1.0 or d < 0.15:
						return 0
					var a := fposmod(v.angle() - ang0 - d * 4.0, TAU)
					if a < 0.5:
						return 1
					if a < 1.1:
						return 2
					if a < 1.6:
						return 3
					return 0
				frames.append(_frame(size, fn, 2, false))
	return frames

## Builds one frame from a pixel function fn(x, y) -> palette index.
static func _frame(size: int, fn: Callable, dur: int = 2, flash: bool = false) -> Dictionary:
	var s := PackedStringArray()
	s.resize(size * size)
	for y in size:
		for x in size:
			s[y * size + x] = str(clampi(int(fn.call(x, y)), 0, 3))
	return {"px": "".join(s), "dur": dur, "flash": flash, "shake": 0}
