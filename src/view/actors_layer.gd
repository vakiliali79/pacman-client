class_name ActorsLayer
extends Node2D
## Player drones and enemies from the Phase 6 sprite atlas, interpolated
## between ticks (see Interp). Animation frames follow view time only; the
## simulation state is read, never written.

var session: GameSession
var cell := 32.0
var t := 0.0
## Short "bite" pulse per pac slot after eating (seconds left).
var bite := PackedFloat32Array()
var _facing := PackedInt32Array()
## Death animation per pac slot: seconds since death (-1 = none) and where.
var _death_t := PackedFloat32Array()
var _death_at := PackedVector2Array()
var _was_alive := PackedByteArray()
const DEATH_TIME := 0.6
## Sprite frame sizes in cells (the frames include their glow).
const PAC_SIZE := 1.8
const ENEMY_SIZE := 1.75


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func setup(s: GameSession, c: float) -> void:
	session = s
	cell = c
	var n := s.sim.state.pacs.size() + s.sim.state.ghosts.size()
	var n_p := s.sim.state.pacs.size()
	bite.resize(n_p)
	bite.fill(0.0)
	_death_t.resize(n_p)
	_death_t.fill(-1.0)
	_death_at.resize(n_p)
	_was_alive.resize(n_p)
	for i in n_p:
		_was_alive[i] = 1 if s.sim.state.pacs[i].alive else 0
	_facing.resize(n)
	_facing.fill(Dir.LEFT)


## Advances the death animations (view time).
func step_deaths(delta: float) -> void:
	for i in _death_t.size():
		if _death_t[i] >= 0.0 and _death_t[i] < DEATH_TIME:
			_death_t[i] += delta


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
			if _was_alive[pac.id] == 1:
				_was_alive[pac.id] = 0
				_death_t[pac.id] = 0.0
				_death_at[pac.id] = _pos(pac.id, pac)
			if _death_t[pac.id] >= 0.0 and _death_t[pac.id] < DEATH_TIME:
				var k := _death_t[pac.id] / DEATH_TIME
				var col := Palette.PACS[pac.id % Palette.PACS.size()]
				_each_copy(_death_at[pac.id], func(c: Vector2) -> void:
					Art.draw(self, "player_death_%d" % mini(7, int(k * 8.0)), c, cell * 2.2, col))
			continue
		_was_alive[pac.id] = 1
		_death_t[pac.id] = -1.0
		if pac.dir != Dir.NONE:
			_facing[pac.id] = pac.dir
		var p := _pos(pac.id, pac)
		_each_copy(p, func(c: Vector2) -> void: _draw_pac(pac, c, _facing[pac.id]))
		if pac.id == GameSession.HUMAN and session.controllers[0] == null:
			_draw_intent(p, session.requested_dir())


func _draw_pac(p: PacState, c: Vector2, facing: int) -> void:
	var col := Palette.PACS[p.id % Palette.PACS.size()]
	var alpha := 1.0
	if p.shield_ticks > 0 and int(t * 12.0) % 2 == 0:
		alpha = 0.35
	var moving := p.dir != Dir.NONE and session.phase == GameSession.Phase.PLAYING
	var b := bite[p.id] if p.id < bite.size() else 0.0
	var s := cell * PAC_SIZE * (1.0 + b * 0.6)
	var squash := 0.05 * sin(t * 22.0) if moving else 0.0
	if not moving:
		c.y += sin(t * 3.0 + p.id) * cell * 0.04
	if p.power_ticks > 0:
		var warn := p.power_ticks < 45 and int(t * 8.0) % 2 == 0
		var ring := Palette.TEXT if warn else Palette.GOLD
		Art.draw(self, "fx_glow", c, cell * 2.0, Color(ring, 0.30 * alpha))
		Art.draw(self, "power_aura_%d" % (int(t * 10.0) % 4), c, cell * 1.9, Color(ring, alpha))
	# no canvas transforms here: facing by flip/transpose keeps one batch
	var f := int(t * 14.0) % 6
	var along := s * (1.0 + squash)
	var across := s * (1.0 - squash)
	Art.draw_facing(self, "player_body_%d" % f, c, along, across, facing, Color(col, alpha))
	Art.draw_facing(self, "player_detail_%d" % f if moving else "player_detail_idle", c, along, across, facing, Color(1, 1, 1, alpha))


func _draw_enemy(g: GhostState, c: Vector2, facing: int) -> void:
	var look := Vector2(Dir.DX[facing], Dir.DY[facing])
	var kind := g.id % 4
	match g.mode:
		GhostState.MODE_EATEN:
			_eye(c, look, cell * 0.17)
			return
		GhostState.MODE_HOUSE:
			c.y += sin(t * 5.0 + g.id) * cell * 0.12
	var fright_left := fright_ticks_for_human(session, g)
	if fright_left > 0:
		var flash := fright_left < 45 and int(t * 8.0) % 2 == 0
		var wob := Vector2(sin(t * 7.0 + g.id), 0.0) * cell * 0.06
		Art.draw(self, "enemy_%d_%s" % [kind, "flash" if flash else "fright"], c + wob,
				cell * ENEMY_SIZE * 0.95 * (1.0 + 0.05 * sin(t * 11.0)))
		return
	var f := (int(t * 10.0) + g.id * 2) % 6
	Art.draw(self, "enemy_%d_%d" % [kind, f], c, cell * ENEMY_SIZE)
	_eye(c, look, cell * 0.15)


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
	Art.draw(self, "eye_white", c, r * 2.0 / 0.9)
	Art.draw(self, "eye_pupil", c + look * r * 0.45, r / 0.9)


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
