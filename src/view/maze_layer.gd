class_name MazeLayer
extends Node2D
## Walls, floor and the ghost-house gate. Static: drawn once per level or
## resize into GameView's maze texture (one textured quad per frame).
##
## Walls are drawn as neon outlines of the wall regions: each wall tile draws
## a line along every side that faces an open tile, inset into the wall, with
## rounded outer and inner corners. Gate tiles count as open, so the house
## outline has a gap where the gate bar sits.
##
## Phase 6: one layer type, three roles (`mode`), composed by GameView:
##   FLOOR  environment tileset: floor variants, house pad, wall interior
##   GLOW   the outlines, wide and opaque, drawn into a low-resolution
##          viewport; scaled back up with bilinear filtering it becomes a
##          soft halo (no shader, baked once)
##   LINES  the sharp neon outline with a hot core, and the gate

enum Mode { FLOOR, GLOW, LINES }

var level: LevelData
var cell := 32.0
var color := Palette.WALLS[0]
var mode := Mode.LINES
var glow_width := 0.3   ## GLOW: line width in cells


func setup(lvl: LevelData, c: float, col: Color) -> void:
	level = lvl
	cell = c
	color = col
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	queue_redraw()


func _wall(x: int, y: int) -> bool:
	return level.tiles[level.idx(x, y)] == LevelData.WALL


func _draw() -> void:
	if level == null:
		return
	if mode == Mode.FLOOR:
		_draw_floor()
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
	var passes: Array = []   # [colour, width]
	if mode == Mode.GLOW:
		passes = [[color, maxf(2.0, cell * glow_width)]]
	else:
		passes = [[color.darkened(0.15), maxf(2.0, cell * 0.14)], [color.lightened(0.35), maxf(1.5, cell * 0.07)],
				[Color(1, 1, 1, 0.75), maxf(1.0, cell * 0.025)]]
	for pass_i in passes:
		var col: Color = pass_i[0]
		var w: float = pass_i[1]
		draw_multiline(segs, col, w, true)
		for a in arcs:
			var q: Vector2 = a[0]
			var v1: Vector2 = a[1]
			var v2: Vector2 = a[2]
			var a1 := v1.angle()
			var a2 := v2.angle()
			var diff := wrapf(a2 - a1, -PI, PI)
			draw_arc(q, r, a1, a1 + diff, 8, col, w, true)
	if mode == Mode.GLOW:
		return
	# gate bars (energy barrier sprite)
	var env := Art.env()
	var gate := Art.env_rect("gate")
	for i in level.width * level.height:
		if level.tiles[i] != LevelData.GATE:
			continue
		var x := i % level.width
		var y := i / level.width
		var p := Vector2(x + 0.5, y + 0.5) * cell
		var vertical_passage := not _wall(x, y - 1) or not _wall(x, y + 1)
		draw_set_transform(p, 0.0 if vertical_passage else PI / 2.0, Vector2.ONE)
		draw_texture_rect_region(env, Rect2(Vector2(-0.5, -0.5) * cell, Vector2(cell, cell)), gate)
	draw_set_transform(Vector2.ZERO)


## Floor variants on open tiles, the house pad inside the ghost house and the
## tinted wall interior, inset where the outline runs.
func _draw_floor() -> void:
	var env := Art.env()
	var inset := cell * 0.22
	var floors := [Art.env_rect("floor_0"), Art.env_rect("floor_1"), Art.env_rect("floor_2"), Art.env_rect("floor_3")]
	var house := Art.env_rect("house")
	var fill := Art.env_rect("wall_fill")
	var fill_col := Color(color, 1.0).darkened(0.62)
	var reach := level.pac_reachable
	for y in level.height:
		for x in level.width:
			var i := level.idx(x, y)
			var r := Rect2(Vector2(x, y) * cell, Vector2(cell, cell))
			if level.tiles[i] == LevelData.WALL:
				# shrink the sides that face open tiles to the outline
				var r2 := r
				if not _wall(x - 1, y): r2 = r2.grow_side(SIDE_LEFT, -inset)
				if not _wall(x + 1, y): r2 = r2.grow_side(SIDE_RIGHT, -inset)
				if not _wall(x, y - 1): r2 = r2.grow_side(SIDE_TOP, -inset)
				if not _wall(x, y + 1): r2 = r2.grow_side(SIDE_BOTTOM, -inset)
				if r2.size.x > 0.0 and r2.size.y > 0.0:
					draw_texture_rect_region(env, r2, Rect2(fill.position, fill.size * (r2.size / cell)), fill_col)
				continue
			var in_house := reach.size() == level.tiles.size() and reach[i] == 0 and level.tiles[i] == LevelData.PATH
			var h := (x * 7 + y * 13 + x * y) % 9
			var src: Rect2 = house if in_house else floors[0 if h < 5 else h - 5]
			draw_texture_rect_region(env, r, src)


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
