class_name ActorsLayer
extends Node2D
## Player drones and enemy mines, interpolated between ticks (see Interp).
## All shapes are original and drawn in code.

var session: GameSession
var cell := 32.0
var t := 0.0
## Short "bite" pulse per pac slot after eating (seconds left).
var bite := PackedFloat32Array()
var _facing := PackedInt32Array()
var _body := PackedVector2Array()     ## unit rounded square
var _spikes := PackedVector2Array()   ## unit spiky body (enemy)
var _fright_body := PackedVector2Array()


func _ready() -> void:
	_body = _rounded_rect(0.36, 0.14, 4)
	for i in 16:
		var a := i * TAU / 16.0
		var r := 0.42 if i % 2 == 0 else 0.31
		_spikes.append(Vector2(cos(a), sin(a)) * r)
	for i in 16:
		var a := i * TAU / 16.0
		_fright_body.append(Vector2(cos(a), sin(a)) * (0.34 + 0.03 * sin(a * 4.0)))


func setup(s: GameSession, c: float) -> void:
	session = s
	cell = c
	var n := s.sim.state.pacs.size() + s.sim.state.ghosts.size()
	bite.resize(s.sim.state.pacs.size())
	bite.fill(0.0)
	_facing.resize(n)
	_facing.fill(Dir.LEFT)


static func _rounded_rect(h: float, r: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [Vector2(h - r, -h + r), Vector2(h - r, h - r), Vector2(-h + r, h - r), Vector2(-h + r, -h + r)]
	for ci in 4:
		var start := -PI / 2.0 + ci * PI / 2.0
		for s in steps + 1:
			var a: float = start + s * (PI / 2.0) / steps
			pts.append(corners[ci] + Vector2(cos(a), sin(a)) * r)
	return pts


## Draw position (tile units, wrapped) of actor `k`: what _draw uses.
func draw_pos(k: int, a: ActorState) -> Vector2:
	return _pos(k, a)


func _pos(k: int, a: ActorState) -> Vector2:
	var pv := session.prev
	var lvl := session.sim.level
	var from := Interp.tile_pos(pv[k * 4], pv[k * 4 + 1], pv[k * 4 + 2], pv[k * 4 + 3])
	var p := Interp.between(from, Interp.of(a), session.alpha(), lvl.width, lvl.height)
	return Interp.wrap(p, lvl.width, lvl.height)


## Draws `fn` at p and again on the other side of the maze while the actor is
## inside a wrap tunnel (the view clips to the maze rectangle).
func _each_copy(p: Vector2, fn: Callable) -> void:
	var w := session.sim.level.width
	var h := session.sim.level.height
	fn.call((p + Vector2(0.5, 0.5)) * cell)
	if p.x < 0.5:
		fn.call((p + Vector2(w + 0.5, 0.5)) * cell)
	elif p.x > w - 1.5:
		fn.call((p + Vector2(-w + 0.5, 0.5)) * cell)
	if p.y < 0.5:
		fn.call((p + Vector2(0.5, h + 0.5)) * cell)
	elif p.y > h - 1.5:
		fn.call((p + Vector2(0.5, -h + 0.5)) * cell)


func _draw() -> void:
	if session == null:
		return
	var st := session.sim.state
	var n_p := st.pacs.size()
	# enemies under players
	for g in st.ghosts:
		var k := n_p + g.id
		if g.dir != Dir.NONE:
			_facing[k] = g.dir
		var p := _pos(k, g)
		_each_copy(p, func(c: Vector2) -> void: _draw_enemy(g, c, _facing[k]))
	for pac in st.pacs:
		if not pac.alive:
			continue
		if pac.dir != Dir.NONE:
			_facing[pac.id] = pac.dir
		var p := _pos(pac.id, pac)
		_each_copy(p, func(c: Vector2) -> void: _draw_pac(pac, c, _facing[pac.id]))
		if pac.id == GameSession.HUMAN and session.controllers[0] == null:
			_draw_intent(p, session.requested_dir())


func _draw_pac(p: PacState, c: Vector2, facing: int) -> void:
	var col := Palette.PACS[p.id % Palette.PACS.size()]
	if p.shield_ticks > 0 and int(t * 12.0) % 2 == 0:
		col.a = 0.35
	var moving := p.dir != Dir.NONE and session.phase == GameSession.Phase.PLAYING
	var b := bite[p.id] if p.id < bite.size() else 0.0
	var s := cell * (1.0 + b * 0.9)
	var squash := 0.06 * sin(t * 22.0) if moving else 0.0
	var ang := Vector2(Dir.DX[facing], Dir.DY[facing]).angle()
	if p.power_ticks > 0:
		var warn := p.power_ticks < 45 and int(t * 8.0) % 2 == 0
		var ring := Palette.GOLD if not warn else Palette.TEXT
		draw_arc(c, cell * 0.58, t * 4.0, t * 4.0 + PI * 1.4, 12, ring, maxf(2.0, cell * 0.07), true)
		draw_circle(c, cell * 0.55, Color(ring, 0.12))
	# thruster flicker behind
	if moving:
		var back := c - Vector2.from_angle(ang) * cell * (0.42 + 0.06 * sin(t * 40.0))
		draw_circle(back, cell * 0.1, Color(Palette.GOLD, 0.8))
	draw_set_transform(c, ang, Vector2(s * (1.0 + squash), s * (1.0 - squash)))
	draw_colored_polygon(_body, col)
	# visor across the front half with a bright eye
	draw_rect(Rect2(Vector2(0.02, -0.25), Vector2(0.26, 0.5)), Color(Palette.BG, 0.85))
	draw_circle(Vector2(0.18, 0.0), 0.085, Color.WHITE)
	draw_set_transform(Vector2.ZERO)


func _draw_enemy(g: GhostState, c: Vector2, facing: int) -> void:
	var look := Vector2(Dir.DX[facing], Dir.DY[facing])
	match g.mode:
		GhostState.MODE_EATEN:
			_eye(c, look, cell * 0.17)
			return
		GhostState.MODE_HOUSE:
			c.y += sin(t * 5.0 + g.id) * cell * 0.12
	var col := Palette.ENEMIES[g.id % Palette.ENEMIES.size()]
	var fright_left := fright_ticks_for_human(session, g)
	if fright_left > 0:
		var flash := fright_left < 45 and int(t * 8.0) % 2 == 0
		draw_set_transform(c, t * 1.5, Vector2(cell, cell))
		draw_colored_polygon(_fright_body, Palette.FRIGHT_FLASH if flash else Palette.FRIGHT)
		draw_set_transform(c, 0.0, Vector2(cell, cell))
		var mouth := Palette.WARN if flash else Palette.FRIGHT_FLASH
		draw_polyline(PackedVector2Array([Vector2(-0.18, 0.1), Vector2(-0.09, 0.04), Vector2(0, 0.1), Vector2(0.09, 0.04), Vector2(0.18, 0.1)]), mouth, 0.05)
		draw_circle(Vector2(-0.1, -0.08), 0.05, mouth)
		draw_circle(Vector2(0.1, -0.08), 0.05, mouth)
		draw_set_transform(Vector2.ZERO)
		return
	draw_set_transform(c, t * 2.0 + g.id, Vector2(cell, cell))
	draw_colored_polygon(_spikes, col)
	draw_set_transform(Vector2.ZERO)
	draw_circle(c, cell * 0.27, col.darkened(0.25))
	_eye(c, look, cell * 0.16)


## Ticks the ghost stays edible for the human, 0 if it is not: the global
## frightened mode, or (v4 Arena, relative fright) any ACTIVE ghost while the
## human is Charged. Display only.
static func fright_ticks_for_human(s: GameSession, g: GhostState) -> int:
	if g.mode == GhostState.MODE_FRIGHTENED:
		return maxi(1, g.mode_ticks)
	if s.sim.ghost_tier >= 0 and g.mode == GhostState.MODE_ACTIVE:
		var h := s.human()
		if h != null and h.alive and h.power_ticks > 0:
			return h.power_ticks
	return 0


func _eye(c: Vector2, look: Vector2, r: float) -> void:
	draw_circle(c, r, Color.WHITE)
	draw_circle(c + look * r * 0.45, r * 0.5, Palette.BG)


## Chevron ahead of the player showing the requested turn (feedback in the
## same frame as the swipe, before the next simulation tick).
func _draw_intent(p: Vector2, d: int) -> void:
	if d == Dir.NONE:
		return
	var v := Vector2(Dir.DX[d], Dir.DY[d])
	var c := (p + Vector2(0.5, 0.5) + v * 0.82) * cell
	var side := Vector2(-v.y, v.x)
	var tip := c + v * cell * 0.2
	var back := tip - v * cell * 0.26
	draw_colored_polygon(PackedVector2Array([tip, back + side * cell * 0.22, back - side * cell * 0.22]), Color(Palette.GOLD, 0.95))
