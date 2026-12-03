class_name LocalSession
extends Node2D
## Offline session: owns a Simulation, feeds it local input + bot intents at a
## fixed 30 Hz, and draws interpolated state. Placeholder vector graphics only
## (final art is original and comes in Phase 9).

const BG := Color("0b0d1a")
const WALL := Color("2f5bff")
const PELLET := Color("f4e9c1")
const PAC_COLORS: Array[Color] = [Color("ffd23f"), Color("3ddc97"), Color("ff6b6b"), Color("4cc9f0"), Color("c77dff"), Color("ff9f1c"), Color("e0e0e0"), Color("80ed99")]
const GHOST := Color("ef476f")
const FRIGHT := Color("5e60ce")

@export var players := 4
@export var seed := 12345

var sim: Simulation
var bots: Array[Controller] = []
var pending_dir := Dir.NONE
var replay := Replay.new()
var _accum := 0.0
var _prev: SimState
var _cell := 32.0
var _origin := Vector2.ZERO


func _ready() -> void:
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_FFA
	cfg.seed = seed
	cfg.player_count = players
	cfg.ghost_count = 4
	sim = Simulation.new(cfg, TestMazes.arena_8p())
	replay.begin(sim, TestMazes.REF_ARENA_8P)
	for i in players:
		bots.append(SimpleBot.new() if i > 0 else Controller.new())
	_prev = sim.state.clone()
	var input := SwipeInput.new()
	add_child(input)
	input.direction.connect(func(d: int) -> void: pending_dir = d)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var vp := get_viewport_rect().size
	var lvl := sim.level
	_cell = floorf(minf(vp.x / lvl.width, (vp.y - 120.0) / lvl.height))
	_origin = Vector2((vp.x - _cell * lvl.width) / 2.0, 100.0)


func _process(delta: float) -> void:
	_accum += delta
	var steps := 0
	while _accum >= 1.0 / Simulation.HZ and steps < 4:
		_accum -= 1.0 / Simulation.HZ
		steps += 1
		_prev = sim.state.clone()
		var f := InputFrame.new(players)
		f.set_dir(0, pending_dir)
		pending_dir = Dir.NONE
		for i in range(1, players):
			f.set_dir(i, bots[i].decide(sim, i))
		replay.record(sim.state.tick, f)
		sim.step(f)
		replay.after_step(sim)
	queue_redraw()


func _actor_pos(a: ActorState, b: ActorState, alpha: float) -> Vector2:
	var pa := _tile_pos(a)
	var pb := _tile_pos(b)
	if pa.distance_to(pb) > _cell * 2.0:   # wrapped through a tunnel: don't smear
		return pb
	return pa.lerp(pb, alpha)


func _tile_pos(a: ActorState) -> Vector2:
	var t := float(a.prog) / Movement.TILE
	return _origin + (Vector2(a.tx, a.ty) + Vector2(Dir.DX[a.dir], Dir.DY[a.dir]) * t + Vector2(0.5, 0.5)) * _cell


func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), BG)
	var lvl := sim.level
	for y in lvl.height:
		for x in lvl.width:
			var i := lvl.idx(x, y)
			var r := Rect2(_origin + Vector2(x, y) * _cell, Vector2(_cell, _cell))
			if lvl.tiles[i] == LevelData.WALL:
				draw_rect(r.grow(-_cell * 0.12), WALL, false, 2.0)
			elif lvl.tiles[i] == LevelData.GATE:
				draw_line(r.position + Vector2(0, _cell * 0.5), r.position + Vector2(_cell, _cell * 0.5), Color("ff9ad5"), 3.0)
			elif i == lvl.bonus_tile and sim.state.bonus_ticks > 0:
				draw_rect(r.grow(-_cell * 0.25), Color("ffd84a"))
			elif sim.state.items[i] == LevelData.ITEM_PELLET:
				draw_circle(r.get_center(), _cell * 0.09, PELLET)
			elif sim.state.items[i] == LevelData.ITEM_POWER:
				draw_circle(r.get_center(), _cell * 0.25, PELLET)
	var alpha := clampf(_accum * Simulation.HZ, 0.0, 1.0)
	for i in sim.state.pacs.size():
		var p := sim.state.pacs[i]
		if not p.alive:
			continue
		var pos := _actor_pos(_prev.pacs[i], p, alpha)
		var col := PAC_COLORS[i % PAC_COLORS.size()]
		if p.shield_ticks > 0 and (p.shield_ticks / 4) % 2 == 0:
			col.a = 0.4
		draw_circle(pos, _cell * (0.48 if p.power_ticks > 0 else 0.4), col)
	for i in sim.state.ghosts.size():
		var g := sim.state.ghosts[i]
		var pos := _actor_pos(_prev.ghosts[i], g, alpha)
		if g.mode == GhostState.MODE_EATEN:   # eyes only
			draw_circle(pos + Vector2(-_cell * 0.15, 0), _cell * 0.1, Color.WHITE)
			draw_circle(pos + Vector2(_cell * 0.15, 0), _cell * 0.1, Color.WHITE)
			continue
		draw_rect(Rect2(pos - Vector2(_cell, _cell) * 0.38, Vector2(_cell, _cell) * 0.76), FRIGHT if g.mode == GhostState.MODE_FRIGHTENED else GHOST)
	var font := ThemeDB.fallback_font
	var y := 40.0
	for p in sim.state.pacs:
		draw_string(font, Vector2(20 + p.id * 160, y), "P%d %d" % [p.id + 1, p.score], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, PAC_COLORS[p.id])
	draw_string(font, Vector2(20, 80), "tick %d  hash %s" % [sim.state.tick, sim.state.hash_hex() if sim.state.tick % 30 == 0 else ""], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.GRAY)
