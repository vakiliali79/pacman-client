class_name GameView
extends Control
## The playfield: maze, items, actors and effects for one GameSession, scaled
## to whole-pixel tiles and clipped to the maze (tunnel exits slide out of
## sight). Reacts to simulation events for effects; owns no game state.
##
## All map layers sit in one `world` node. Classic and the Small Arena use
## fit(): the world stays at (0, 0) and this control is the whole map, as
## before. The Large Arena uses setup_camera(): this control becomes the
## clipping play area (at most the map on each axis) and the world node is
## offset by a ViewCamera that follows the human pac (design §6.4). The
## camera only reads what the actors layer draws; it never touches the
## simulation or the session's input.

signal sound(name: String)

var session: GameSession
var cell := 32.0
var maze := MazeLayer.new()
## The static maze is rendered once into a texture (one draw call per frame):
## floor tiles, then two soft glow passes (outlines rendered at 1/4 and 1/8
## resolution and scaled up with bilinear filtering), then the sharp lines.
var _maze_vp := SubViewport.new()
var _maze_tex := TextureRect.new()
var _maze_floor := MazeLayer.new()
var _glow_vps: Array[SubViewport] = []
var _glow_layers: Array[MazeLayer] = []
var _glow_texs: Array[TextureRect] = []
const GLOW_PASSES := [[4, 0.32, 0.75], [8, 0.62, 0.55]]   ## [downscale, width (cells), alpha]
var _maze_bake_frames := 0
var _power_k := 0.0
var items := ItemsLayer.new()
var pulse := ItemsLayer.PulseLayer.new()
var actors := ActorsLayer.new()
var fx := FxLayer.new()
var _level_shown := -1
var _items_dirty := false
var _flash := 0.0
var _pellet_cooldown := 0
var _pellet_toggle := false
## Holds every map layer; the camera moves only this node.
var world := Control.new()
## Large Arena only (null for Classic and the Small Arena).
var camera: ViewCamera
## Respawn cut (design §6.4): fade time left before / after the snap.
const RESPAWN_FADE := 0.2
var _fade_out := 0.0
var _fade_in := 0.0
var _human_alive := true
var _held_target := Vector2.ZERO
var _was_running := false


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_maze_vp.transparent_bg = true
	_maze_vp.disable_3d = true
	_maze_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_maze_floor.mode = MazeLayer.Mode.FLOOR
	_maze_vp.add_child(_maze_floor)
	for gp in GLOW_PASSES:
		var vp := SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var layer := MazeLayer.new()
		layer.mode = MazeLayer.Mode.GLOW
		layer.glow_width = gp[1]
		layer.scale = Vector2.ONE / float(gp[0])
		vp.add_child(layer)
		add_child(vp)
		var tr := TextureRect.new()
		tr.texture = vp.get_texture()
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.modulate.a = gp[2]
		_maze_vp.add_child(tr)
		_glow_vps.append(vp)
		_glow_layers.append(layer)
		_glow_texs.append(tr)
	_maze_vp.add_child(maze)
	add_child(_maze_vp)
	_maze_tex.texture = _maze_vp.get_texture()
	_maze_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(world)
	for layer in [_maze_tex, items, pulse, actors, fx]:
		world.add_child(layer)


func bind(s: GameSession) -> void:
	if session != null and session.ticked.is_connected(_on_ticked):
		session.ticked.disconnect(_on_ticked)
	session = s
	session.ticked.connect(_on_ticked)
	pulse.session = s
	fx.clear()
	_level_shown = -1
	_refresh_layers()
	if camera != null:
		_snap_camera()


## Largest whole-pixel tile size that fits `avail`; returns the view size.
## Classic and the Small Arena (no camera).
func fit(avail: Vector2) -> Vector2:
	camera = null
	world.position = Vector2.ZERO
	var lvl := session.sim.level
	cell = maxf(4.0, floorf(minf(avail.x / lvl.width, avail.y / lvl.height)))
	size = Vector2(lvl.width, lvl.height) * cell
	_level_shown = -1
	_refresh_layers()
	return size


## Reference cell (design §2.1): the tile size fit() gives Classic's 21 x 24
## maze in the same play area.
static func reference_cell(avail: Vector2) -> float:
	return maxf(4.0, floorf(minf(avail.x / 21.0, avail.y / 24.0)))


## Large Arena: the map at the reference cell; on each axis where it is
## larger than `avail` the camera follows, elsewhere the play area is the
## map. Returns the play-area (view) size. Decided again on every layout
## (rotation, resize, D-pad on/off); the camera snaps.
func setup_camera(avail: Vector2, pixel_scale: float) -> Vector2:
	var lvl := session.sim.level
	cell = reference_cell(avail)
	var map_px := Vector2(lvl.width, lvl.height) * cell
	camera = ViewCamera.new()
	camera.configure(map_px, avail.floor(), pixel_scale)
	size = camera.view_size
	_level_shown = -1
	_refresh_layers()
	_snap_camera()
	return size


func camera_active() -> bool:
	return camera != null and camera.is_active()


## The human pac's draw position in map pixels: the same interpolated,
## wrapped position the actors layer draws.
func human_draw_px() -> Vector2:
	var p := session.human()
	return (actors.draw_pos(GameSession.HUMAN, p) + Vector2(0.5, 0.5)) * cell


func _snap_camera() -> void:
	_human_alive = session.human().alive
	_held_target = human_draw_px()
	_fade_out = 0.0
	_fade_in = 0.0
	world.modulate.a = 1.0
	camera.snap(_held_target)
	world.position = camera.offset()


## One frame of camera follow (design §6.4): READY centred on the spawn,
## frozen while paused and snapped on resume, held while the human is dead,
## eased (or, if more than a screen away, cut after a short fade) on respawn.
func _update_camera(delta: float) -> void:
	var ph := session.phase
	var running := ph != GameSession.Phase.PAUSED
	if not running:
		_was_running = false
		return
	if not _was_running or ph == GameSession.Phase.READY:
		_was_running = true
		_snap_camera()
		return
	var alive := session.human().alive
	if alive:
		var t := human_draw_px()
		if not _human_alive:
			# respawn: a cut after a short fade when more than a screen away
			var d := (camera.clamp_center(t) - camera.center).abs()
			if d.x > camera.view_size.x or d.y > camera.view_size.y:
				_fade_out = RESPAWN_FADE
		_held_target = t
	_human_alive = alive
	if _fade_out > 0.0:
		_fade_out = maxf(0.0, _fade_out - delta)
		world.modulate.a = _fade_out / RESPAWN_FADE
		if _fade_out == 0.0:
			camera.snap(_held_target)
			_fade_in = RESPAWN_FADE
	elif _fade_in > 0.0:
		_fade_in = maxf(0.0, _fade_in - delta)
		world.modulate.a = 1.0 - _fade_in / RESPAWN_FADE
		camera.update(_held_target, delta)
	else:
		camera.update(_held_target, delta)
	world.position = camera.offset()


func _refresh_layers() -> void:
	var st := session.sim.state
	if _level_shown != st.level_index:
		_level_shown = st.level_index
		var lvl := session.sim.level
		_maze_vp.size = Vector2i(Vector2(lvl.width, lvl.height) * cell)
		_maze_tex.size = Vector2(_maze_vp.size)
		var wall := Palette.wall(st.level_index)
		maze.setup(lvl, cell, wall)
		_maze_floor.setup(lvl, cell, wall)
		for i in _glow_vps.size():
			var down: int = GLOW_PASSES[i][0]
			_glow_vps[i].size = Vector2i((Vector2(_maze_vp.size) / down).ceil()) + Vector2i.ONE
			_glow_layers[i].setup(lvl, cell, wall)
			_glow_texs[i].size = Vector2(_glow_vps[i].size * down)
			_glow_vps[i].render_target_update_mode = SubViewport.UPDATE_ONCE
		_maze_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		# the glow viewports may render after the maze viewport in this frame:
		# render the maze once more on the next frames
		_maze_bake_frames = 2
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
	if _maze_bake_frames > 0:
		_maze_bake_frames -= 1
		_maze_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if camera != null:
		_update_camera(delta)
	var running := session.phase != GameSession.Phase.PAUSED
	if running:
		actors.t += delta
		pulse.t += delta
		for i in actors.bite.size():
			actors.bite[i] = maxf(0.0, actors.bite[i] - delta)
		actors.step_deaths(delta)
		var was := fx.active()
		fx.step(delta)
		if was or fx.active():
			fx.queue_redraw()
		actors.queue_redraw()
		pulse.queue_redraw()
	# power mode: the maze warms up while the human is charged (display only)
	var h := session.human()
	var target := 1.0 if h != null and h.alive and h.power_ticks > 0 else 0.0
	_power_k = move_toward(_power_k, target, delta * 3.0)
	if _flash <= 0.0 and (_power_k > 0.0 or target > 0.0):
		_maze_tex.modulate = Color.WHITE.lerp(Color(1.25, 1.05, 1.3), _power_k)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		_maze_tex.modulate = Color(1, 1, 1).lerp(Color(2.2, 2.2, 2.2), _flash / 0.6) if int(_flash * 10) % 2 == 0 else Color.WHITE
		if _flash == 0.0:
			_maze_tex.modulate = Color.WHITE
