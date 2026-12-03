class_name Interp
## Smooth on-screen motion between two simulation ticks. Positions are in tile
## units (tile centre = integer coordinates), unwrapped near tunnels.
##
## * Late cornering: the simulation moves an actor from "past the centre in
##   the old direction" to "past the centre in the new direction" in one tick.
##   Straight interpolation would cut the corner, so the path goes through the
##   tile centre.
## * Reversals are straight lines and need nothing special.
## * Tunnels: the previous position is unwrapped next to the current one, so
##   the actor slides out of one edge and in at the other.
## * Teleports (respawn, level change): snap.


static func tile_pos(tx: int, ty: int, prog: int, dir: int) -> Vector2:
	var p := Vector2(tx, ty)
	if dir != Dir.NONE and prog != 0:
		p += Vector2(Dir.DX[dir], Dir.DY[dir]) * (float(prog) / Movement.TILE)
	return p


static func of(a: ActorState) -> Vector2:
	return tile_pos(a.tx, a.ty, a.prog, a.dir)


## Position at `t` (0..1) between a (previous tick) and b (current tick).
static func between(a: Vector2, b: Vector2, t: float, w: int, h: int) -> Vector2:
	if a.x - b.x > w * 0.5:
		a.x -= w
	elif b.x - a.x > w * 0.5:
		a.x += w
	if a.y - b.y > h * 0.5:
		a.y -= h
	elif b.y - a.y > h * 0.5:
		a.y += h
	if absf(a.x - b.x) + absf(a.y - b.y) > 2.5:
		return b
	if not is_equal_approx(a.x, b.x) and not is_equal_approx(a.y, b.y):
		var c := Vector2(b.x, a.y)
		if not (_whole(c.x) and _whole(c.y)):
			c = Vector2(a.x, b.y)
		var d1 := a.distance_to(c)
		var d2 := c.distance_to(b)
		var s := t * (d1 + d2)
		return a.move_toward(c, s) if s <= d1 else c.move_toward(b, s - d1)
	return a.lerp(b, t)


static func _whole(v: float) -> bool:
	return is_equal_approx(v, roundf(v))


## Wraps an interpolated position back into the maze: x in [-0.5, w - 0.5).
static func wrap(p: Vector2, w: int, h: int) -> Vector2:
	return Vector2(fposmod(p.x + 0.5, w) - 0.5, fposmod(p.y + 0.5, h) - 0.5)
