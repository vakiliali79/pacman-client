class_name MazeLayer
extends Node2D
## Walls and the ghost-house gate. Static: drawn once per level or resize
## (Godot caches the draw list until queue_redraw()).
##
## Walls are drawn as neon outlines of the wall regions: each wall tile draws
## a line along every side that faces an open tile, inset into the wall, with
## rounded outer and inner corners. Gate tiles count as open, so the house
## outline has a gap where the gate bar sits.

var level: LevelData
var cell := 32.0
var color := Palette.WALLS[0]


func setup(lvl: LevelData, c: float, col: Color) -> void:
	level = lvl
	cell = c
	color = col
	queue_redraw()


func _wall(x: int, y: int) -> bool:
	return level.tiles[level.idx(x, y)] == LevelData.WALL


func _draw() -> void:
	if level == null:
		return
	var segs := PackedVector2Array()   # pairs
	var arcs: Array = []               # [centre, from_angle, to_angle]
	var inset := cell * 0.22
	var r := cell * 0.2
	var half := cell * 0.5
	for y in level.height:
		for x in level.width:
			if not _wall(x, y):
				continue
			var centre := Vector2(x + 0.5, y + 0.5) * cell
			for d in Dir.ORDER:
				var n := Vector2i(Dir.DX[d], Dir.DY[d])
				if _wall(x + n.x, y + n.y):
					continue
				var nv := Vector2(n)
				var base := centre + nv * (half - inset)
				var ends: Array[Vector2] = []
				for sgn: int in [-1, 1]:
					var e := Vector2i(absi(n.y), absi(n.x)) * sgn   # along the side
					var ev := Vector2(e)
					var side_open := not _wall(x + e.x, y + e.y)
					var diag_open := not _wall(x + e.x + n.x, y + e.y + n.y)
					var end: Vector2
					if side_open:   # convex corner
						end = base + ev * (half - inset - r)
						var q := end - nv * r
						arcs.append([q, nv, ev])
					elif diag_open:  # straight on into the next tile
						end = base + ev * half
					else:            # concave corner
						end = base + ev * (half + inset - r)
						var q2 := end + nv * r
						arcs.append([q2, -nv, ev])
					ends.append(end)
				segs.append(ends[0])
				segs.append(ends[1])
	segs = _merge(segs)
	var glow := Color(color, 0.22)
	var wide := maxf(3.0, cell * 0.3)
	var thin := maxf(1.5, cell * 0.08)
	for pass_i in 2:
		var col := glow if pass_i == 0 else color
		var w := wide if pass_i == 0 else thin
		draw_multiline(segs, col, w, true)
		for a in arcs:
			var q: Vector2 = a[0]
			var v1: Vector2 = a[1]
			var v2: Vector2 = a[2]
			var a1 := v1.angle()
			var a2 := v2.angle()
			var diff := wrapf(a2 - a1, -PI, PI)
			draw_arc(q, r, a1, a1 + diff, 8, col, w, true)
	# gate bars
	for i in level.width * level.height:
		if level.tiles[i] != LevelData.GATE:
			continue
		var x := i % level.width
		var y := i / level.width
		var p := Vector2(x, y) * cell
		var vertical_passage := not _wall(x, y - 1) or not _wall(x, y + 1)
		if vertical_passage:
			draw_rect(Rect2(p + Vector2(0, cell * 0.4), Vector2(cell, cell * 0.2)), Palette.GATE)
		else:
			draw_rect(Rect2(p + Vector2(cell * 0.4, 0), Vector2(cell * 0.2, cell)), Palette.GATE)


## Joins collinear touching segments into one line each, so antialiased line
## ends do not overlap (which shows as bright ticks at every tile boundary).
static func _merge(segs: PackedVector2Array) -> PackedVector2Array:
	var rows := {}   # "h:<y>" / "v:<x>" -> Array of [from, to]
	for i in range(0, segs.size(), 2):
		var a := segs[i]
		var b := segs[i + 1]
		var key: String
		var lo: float
		var hi: float
		if is_equal_approx(a.y, b.y):
			key = "h:%.2f" % a.y
			lo = minf(a.x, b.x); hi = maxf(a.x, b.x)
		else:
			key = "v:%.2f" % a.x
			lo = minf(a.y, b.y); hi = maxf(a.y, b.y)
		if not rows.has(key):
			rows[key] = []
		rows[key].append([lo, hi])
	var out := PackedVector2Array()
	for key: String in rows:
		var spans: Array = rows[key]
		spans.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
		var fixed := key.substr(2).to_float()
		var cur: Array = spans[0].duplicate()
		for k in range(1, spans.size() + 1):
			if k < spans.size() and spans[k][0] <= cur[1] + 0.01:
				cur[1] = maxf(cur[1], spans[k][1])
				continue
			if key.begins_with("h"):
				out.append(Vector2(cur[0], fixed)); out.append(Vector2(cur[1], fixed))
			else:
				out.append(Vector2(fixed, cur[0])); out.append(Vector2(fixed, cur[1]))
			if k < spans.size():
				cur = spans[k].duplicate()
	return out
