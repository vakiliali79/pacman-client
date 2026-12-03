class_name GameView
extends Control
## The playfield: maze, items, actors and effects for one GameSession, scaled
## to whole-pixel tiles and clipped to the maze (tunnel exits slide out of
## sight). Reacts to simulation events for effects; owns no game state.

signal sound(name: String)

var session: GameSession
var cell := 32.0
var maze := MazeLayer.new()
## The static maze is rendered once into a texture (one draw call per frame).
var _maze_vp := SubViewport.new()
var _maze_tex := TextureRect.new()
var items := ItemsLayer.new()
var pulse := ItemsLayer.PulseLayer.new()
var actors := ActorsLayer.new()
var fx := FxLayer.new()
var _level_shown := -1
var _items_dirty := false
var _flash := 0.0
var _pellet_cooldown := 0
var _pellet_toggle := false


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_maze_vp.transparent_bg = true
	_maze_vp.disable_3d = true
	_maze_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_maze_vp.add_child(maze)
	add_child(_maze_vp)
	_maze_tex.texture = _maze_vp.get_texture()
	_maze_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for layer in [_maze_tex, items, pulse, actors, fx]:
		add_child(layer)


func bind(s: GameSession) -> void:
	if session != null and session.ticked.is_connected(_on_ticked):
		session.ticked.disconnect(_on_ticked)
	session = s
	session.ticked.connect(_on_ticked)
	pulse.session = s
	fx.clear()
	_level_shown = -1
	_refresh_layers()


## Largest whole-pixel tile size that fits `avail`; returns the view size.
func fit(avail: Vector2) -> Vector2:
	var lvl := session.sim.level
	cell = maxf(4.0, floorf(minf(avail.x / lvl.width, avail.y / lvl.height)))
	size = Vector2(lvl.width, lvl.height) * cell
	_level_shown = -1
	_refresh_layers()
	return size


func _refresh_layers() -> void:
	var st := session.sim.state
	if _level_shown != st.level_index:
		_level_shown = st.level_index
		var lvl := session.sim.level
		_maze_vp.size = Vector2i(Vector2(lvl.width, lvl.height) * cell)
		_maze_tex.size = Vector2(_maze_vp.size)
		maze.setup(lvl, cell, Palette.wall(st.level_index))
		_maze_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	items.setup(session, cell)
	pulse.cell = cell
	actors.setup(session, cell)
	fx.cell = cell


func _tile_px(tile: int) -> Vector2:
	var w := session.sim.level.width
	return Vector2(tile % w + 0.5, tile / w + 0.5) * cell


func _actor_px(a: ActorState) -> Vector2:
	return (Interp.of(a) + Vector2(0.5, 0.5)) * cell


func _on_ticked(events: Array[SimEvent]) -> void:
	var st := session.sim.state
	if _pellet_cooldown > 0:
		_pellet_cooldown -= 1
	for e in events:
		match e.type:
			SimEvent.Type.PELLET_EATEN:
				items.hide_pellet(e.b)
				if e.a < actors.bite.size():
					actors.bite[e.a] = 0.12
				if e.a == GameSession.HUMAN and _pellet_cooldown == 0:
					_pellet_toggle = not _pellet_toggle
					sound.emit("pellet_a" if _pellet_toggle else "pellet_b")
					_pellet_cooldown = 2
			SimEvent.Type.POWER_EATEN:
				_items_dirty = true
				fx.ring(_tile_px(e.b), Palette.ACCENT, 3.0, 0.5)
				fx.burst(_tile_px(e.b), Palette.ORB, 14, 4.0, 0.5, 0.1)
				sound.emit("power")
			SimEvent.Type.GHOST_EATEN:
				var g := st.ghosts[e.b]
				fx.burst(_actor_px(g), Palette.ENEMIES[g.id % Palette.ENEMIES.size()], 16, 5.0, 0.5, 0.12)
				fx.popup(_actor_px(g), str(e.c), Palette.ACCENT)
				sound.emit("enemy")
			SimEvent.Type.PAC_DIED, SimEvent.Type.PAC_EATEN_BY_PAC:
				var victim := st.pacs[e.a if e.type == SimEvent.Type.PAC_DIED else e.b]
				var at := _actor_px(victim)
				fx.burst(at, Palette.PACS[victim.id % Palette.PACS.size()], 28, 6.0, 0.9, 0.14)
				fx.ring(at, Palette.WARN, 2.5, 0.6)
				if e.type == SimEvent.Type.PAC_EATEN_BY_PAC:
					fx.popup(at, str(e.c), Palette.PACS[e.a % Palette.PACS.size()])
				if victim.id == GameSession.HUMAN:
					sound.emit("death")
			SimEvent.Type.BONUS_SPAWNED:
				fx.ring(_tile_px(e.a), Palette.GOLD, 1.5, 0.5)
			SimEvent.Type.BONUS_EATEN:
				fx.burst(_tile_px(e.b), Palette.GOLD, 18, 4.0, 0.6, 0.1)
				fx.popup(_tile_px(e.b), str(e.c), Palette.GOLD)
				sound.emit("bonus")
			SimEvent.Type.EXTRA_LIFE:
				if e.a == GameSession.HUMAN:
					fx.popup(_actor_px(st.pacs[e.a]), "+1 LIFE", Palette.ACCENT)
					sound.emit("life")
			SimEvent.Type.LEVEL_CLEARED:
				_flash = 0.6
				fx.clear()
				_items_dirty = true
				sound.emit("level")
			SimEvent.Type.PAC_RESPAWNED:
				fx.ring(_actor_px(st.pacs[e.a]), Palette.ACCENT, 1.5, 0.4)
	if _items_dirty:
		_items_dirty = false
		if _level_shown != st.level_index:
			_refresh_layers()
		else:
			items.sync()


func _process(delta: float) -> void:
	if session == null:
		return
	var running := session.phase != GameSession.Phase.PAUSED
	if running:
		actors.t += delta
		pulse.t += delta
		for i in actors.bite.size():
			actors.bite[i] = maxf(0.0, actors.bite[i] - delta)
		var was := fx.active()
		fx.step(delta)
		if was or fx.active():
			fx.queue_redraw()
		actors.queue_redraw()
		pulse.queue_redraw()
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		_maze_tex.modulate = Color(1, 1, 1).lerp(Color(2.2, 2.2, 2.2), _flash / 0.6) if int(_flash * 10) % 2 == 0 else Color.WHITE
		if _flash == 0.0:
			_maze_tex.modulate = Color.WHITE
