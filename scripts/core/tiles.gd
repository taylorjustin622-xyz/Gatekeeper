## Tilesets: 32x32 tiles, each drawn with one 4-colour palette (GBC style: colour 0 is opaque).
## data/tilesets/<id>.json = {id, name, palettes: [[4 hex]...] (max 8),
##   tiles: [{name, pal, px (1024 digits 0-3), flags: {solid, encounter, ...}}]}
## Tile index = position in the list. Maps store indices.
extends RefCounted

const Forge = preload("res://scripts/core/pixel_forge.gd")

const SIZE := 32
const MAX_PALETTES := 8
## Tile behaviour flags (from the old map editor's LOGIC layer + DWM overworld needs).
const FLAGS := {
	"solid": "Blocks walking",
	"encounter": "Wild battles (tall grass)",
	"water": "Water (blocks unless you can swim)",
	"counter": "Talk across (shop counter)",
	"ledge": "Jump down only",
	"damage": "Hurts when walked on",
	"above": "Drawn over the player (tree tops)",
	"slow": "Slow (sand, snow)",
}

static func new_tileset(id: String, name: String) -> Dictionary:
	return {"id": id, "name": name,
		"palettes": [["#e0f0d0", "#88c070", "#346856", "#081820"]],
		"tiles": [new_tile("blank", 0)]}

static func new_tile(name: String, pal: int, px: String = "") -> Dictionary:
	return {"name": name, "pal": pal, "px": px if px.length() == SIZE * SIZE else "0".repeat(SIZE * SIZE), "flags": {}}

static func colors(ts: Dictionary, pal: int) -> Array:
	var p: Array = ts["palettes"][clampi(pal, 0, ts["palettes"].size() - 1)]
	return p.map(func(h): return Color(h))

static func tile_image(ts: Dictionary, t: Dictionary) -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var cols := colors(ts, int(t.get("pal", 0)))
	var px: String = t["px"]
	for i in SIZE * SIZE:
		img.set_pixel(i % SIZE, i / SIZE, cols[clampi(px.unicode_at(i) - 48, 0, 3)])
	return img

## All tiles in one PNG, `cols` per row (for export and for fast drawing).
static func atlas_image(ts: Dictionary, cols: int = 8) -> Image:
	var n: int = ts["tiles"].size()
	var rows := maxi(1, ceili(n / float(cols)))
	var img := Image.create(cols * SIZE, rows * SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in n:
		img.blit_rect(tile_image(ts, ts["tiles"][i]), Rect2i(0, 0, SIZE, SIZE), Vector2i((i % cols) * SIZE, (i / cols) * SIZE))
	return img

## Tiles that look identical (same colours, not just same digits).
static func tile_key(ts: Dictionary, t: Dictionary) -> String:
	var cols := colors(ts, int(t.get("pal", 0)))
	var parts := PackedStringArray()
	var px: String = t["px"]
	for i in SIZE * SIZE:
		parts.append(cols[clampi(px.unicode_at(i) - 48, 0, 3)].to_html(false))
	return "".join(parts).md5_text()

## Finds a palette containing every colour in `need` (exact), or -1.
static func _palette_with(ts: Dictionary, need: Array) -> int:
	for i in ts["palettes"].size():
		var have: Array = colors(ts, i)
		var ok := true
		for c in need:
			var found := false
			for h in have:
				if Forge._dist(c, h) < 0.012:
					found = true
					break
			if not found:
				ok = false
				break
		if ok:
			return i
	return -1

## Cuts a screenshot into tiles (old tileset_slicer), drops duplicates, matches each tile to a
## palette (reusing palettes when they share colours, max 8) and appends new tiles.
## scale: how many screen pixels per game pixel (2 for a doubled screenshot). Returns a report.
static func import_image(ts: Dictionary, src: Image, scale: int = 1, offset: Vector2i = Vector2i.ZERO, flags: Dictionary = {}) -> Dictionary:
	var img: Image = src.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	if scale > 1:
		img.resize(img.get_width() / scale, img.get_height() / scale, Image.INTERPOLATE_NEAREST)
	var cols := (img.get_width() - offset.x) / SIZE
	var rows := (img.get_height() - offset.y) / SIZE
	var seen := {}
	for t in ts["tiles"]:
		seen[tile_key(ts, t)] = true
	var added := 0
	var dupes := 0
	var reduced := 0
	var pal_full := false
	for ry in rows:
		for rx in cols:
			var cell := img.get_region(Rect2i(offset.x + rx * SIZE, offset.y + ry * SIZE, SIZE, SIZE))
			# unique colours in this cell (transparent -> treated as the darkest later)
			var uniq := []
			var pixels := []
			for y in SIZE:
				for x in SIZE:
					var c := cell.get_pixel(x, y)
					c = Color(c.r, c.g, c.b) if c.a >= 0.5 else Color(0, 0, 0)
					pixels.append(c)
					var dup := false
					for u in uniq:
						if Forge._dist(u, c) < 0.012:
							dup = true
							break
					if not dup:
						uniq.append(c)
			var pal4: Array
			if uniq.size() <= 4:
				pal4 = uniq.duplicate()
			else:
				pal4 = Forge.palette(pixels, 4)
				reduced += 1
			# GBC order: light -> dark (colour 0 = lightest, the usual background)
			pal4.sort_custom(func(a, b): return a.get_luminance() > b.get_luminance())
			var pi := _palette_with(ts, pal4)
			if pi < 0:
				if ts["palettes"].size() < MAX_PALETTES:
					var hexes := pal4.map(func(c): return "#" + c.to_html(false))
					while hexes.size() < 4:
						hexes.append(hexes[-1])
					ts["palettes"].append(hexes)
					pi = ts["palettes"].size() - 1
				else:
					pal_full = true
					pi = _closest_palette(ts, pal4)
			var pcols := colors(ts, pi)
			var digits := PackedStringArray()
			for c in pixels:
				digits.append(str(Forge._nearest(c, pcols)))
			var t := new_tile("tile_%d" % ts["tiles"].size(), pi, "".join(digits))
			t["flags"] = flags.duplicate()
			var key := tile_key(ts, t)
			if seen.has(key):
				dupes += 1
				continue
			seen[key] = true
			ts["tiles"].append(t)
			added += 1
	return {"added": added, "duplicates": dupes, "reduced": reduced, "palette_full": pal_full, "cells": cols * rows}

static func _closest_palette(ts: Dictionary, want: Array) -> int:
	var best := 0
	var bd := 1e9
	for i in ts["palettes"].size():
		var have := colors(ts, i)
		var d := 0.0
		for c in want:
			d += Forge._dist(c, have[Forge._nearest(c, have)])
		if d < bd:
			bd = d
			best = i
	return best

## Problems for the data validator.
static func validate(ts: Dictionary) -> Array:
	var out := []
	var nm: String = ts.get("name", ts.get("id", "?"))
	if ts.get("palettes", []).is_empty():
		out.append("Tileset %s has no palettes." % nm)
	if ts["palettes"].size() > MAX_PALETTES:
		out.append("Tileset %s has more than %d palettes." % [nm, MAX_PALETTES])
	for i in ts.get("tiles", []).size():
		var t: Dictionary = ts["tiles"][i]
		if String(t.get("px", "")).length() != SIZE * SIZE:
			out.append("Tileset %s tile %d has the wrong pixel count." % [nm, i])
		if int(t.get("pal", 0)) >= ts["palettes"].size():
			out.append("Tileset %s tile %d uses a missing palette." % [nm, i])
		for f in t.get("flags", {}):
			if not FLAGS.has(f):
				out.append("Tileset %s tile %d has an unknown flag '%s'." % [nm, i, f])
	return out
