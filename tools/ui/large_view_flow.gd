extends SceneTree
## Phase 3.4b checks on the real GameScreen (design §7.2 step 3.4b): camera
## follow and minimap of the Large Arena, driven frame by frame.
##
##   godot --headless --fixed-fps 60 -s tools/ui/large_view_flow.gd
##   xvfb-run -s "-screen 0 720x1600x24" godot --rendering-driver opengl3 \
##       --fixed-fps 60 -s tools/ui/large_view_flow.gd -- --shots=DIR
##
## --fixed-fps 60 makes every frame 1/60 s, so the camera smoothing sees the
## same frame times headless as on a 60 Hz phone.
##
##  1. four-edge drive: the human pac is steered by scripted input to each
##     map edge and all four corners, in portrait (D-pad and swipe-only) and
##     landscape; every frame the camera is inside the map and the pac fully
##     inside the play area; screenshots at the corners (with --shots)
##  2. minimap content on every frame of a full 1 + 7 match: dots on the pac
##     tiles (± 1 minimap tile), dead pacs hidden, camera frame = the visible
##     rectangle
##  3. minimap readability at 720 x 1600 (scale 1.0): tile and dot sizes in
##     physical px, 3:1 contrast of every slot colour against walls and
##     corridors, no overlap with the HUD bar, the leaderboard or the D-pad,
##     fade when the human is under it
##  4. inert overlays: taps and swipes on the minimap and the leaderboard
##     push no direction, apply no input, draw no ripple, move no camera
##  5. Classic and the Small Arena: no camera, minimap or leaderboard; the
##     world node at (0, 0)

class ErrorCounter extends Logger:
	var count := 0

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		count += 1
		printerr("LARGE_VIEW error: %s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function])


var shots := ""
var errors := ErrorCounter.new()
var checks := 0
var failed := 0


func _initialize() -> void:
	OS.add_logger(errors)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	if shots != "" and DisplayServer.get_name() == "headless":
		shots = ""
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failed += 1
		printerr("LARGE_VIEW check failed: " + what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots == "":
		return
	await _frames(2)
	root.get_texture().get_image().save_png("%s/%s.png" % [shots, name])


func _clear_root() -> void:
	for c in root.get_children():
		c.queue_free()
	await _frames(2)


func _game(setup: GameSetup) -> GameScreen:
	await _clear_root()
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	await _frames(3)
	return gs


func _set_window(size: Vector2i) -> void:
	root.get_window().size = size
	await _frames(4)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	GameSettings.load_settings()
	GameSettings.show_fps = false
	GameSettings.sound = false
	for mode: String in ["portrait_dpad", "portrait_swipe", "landscape"]:
		GameSettings.controls = GameSettings.CONTROLS_SWIPE if mode == "portrait_swipe" else GameSettings.CONTROLS_SWIPE_DPAD
		await _set_window(Vector2i(1600, 720) if mode == "landscape" else Vector2i(720, 1600))
		await _edge_drive(mode)
	GameSettings.controls = GameSettings.CONTROLS_SWIPE_DPAD
	await _set_window(Vector2i(720, 1600))
	await _minimap_match()
	await _readability()
	await _inert()
	await _classic_small()
	await _clear_root()
	print("LARGE_VIEW %s: %d checks, %d failed, %d errors, %d ms" % [
		"PASS" if failed == 0 and errors.count == 0 else "FAIL", checks, failed, errors.count, Time.get_ticks_msec() - t0])
	quit(0 if failed == 0 and errors.count == 0 else 1)


## --- 1. four-edge drive -----------------------------------------------------

## Nothing blocked (GridBfs needs one byte per tile).
static func _open_grid(lvl: LevelData) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(lvl.width * lvl.height)
	return b


## The open tile nearest to (x, y).
static func _open_near(lvl: LevelData, x: int, y: int) -> Vector2i:
	for r in 20:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) + absi(dy) == r and lvl.is_open(x + dx, y + dy) and x + dx > 0 and x + dx < lvl.width - 1:
					return Vector2i(x + dx, y + dy)
	return Vector2i(x, y)


func _edge_drive(mode: String) -> void:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 1)
	setup.seed = 21
	setup.ghost_count = 0   # nothing chases the driven pac
	var gs := await _game(setup)
	var s := gs.session
	var v := gs.view
	var lvl := s.sim.level
	_check(v.camera_active(), "%s: camera active" % mode)
	var w := lvl.width
	var h := lvl.height
	var targets := [["top_left", 1, 1], ["top", w / 2, 1], ["top_right", w - 2, 1], ["right", w - 2, h / 2],
			["bottom_right", w - 2, h - 2], ["bottom", w / 2, h - 2], ["bottom_left", 1, h - 2], ["left", 1, h / 2]]
	s.advance(GameSession.READY_SECONDS + 0.01)
	var map_rect := Rect2(Vector2.ZERO, v.camera.map_size)
	var outside := 0
	var pac_out := 0
	var frames := 0
	for t in targets:
		var goal := _open_near(lvl, t[1], t[2])
		var goal_idx := lvl.idx(goal.x, goal.y)
		var arrived := false
		for f in 60 * 20:
			var p := s.human()
			if p.alive and lvl.idx(p.tx, p.ty) == goal_idx:
				arrived = true
				break
			var mark := PackedByteArray()
			mark.resize(lvl.width * lvl.height)
			mark[goal_idx] = 1
			var d := GridBfs.first_step_to(lvl, lvl.idx(p.tx, p.ty), mark, _open_grid(lvl))
			if d != Dir.NONE:
				s.set_held(d)
			await process_frame
			frames += 1
			if not map_rect.grow(0.01).encloses(v.camera.visible_rect()):
				outside += 1
			if p.alive and not _pac_inside(v):
				pac_out += 1
		s.set_held(Dir.NONE)
		_check(arrived, "%s: reached %s %s" % [mode, t[0], goal])
		if arrived and String(t[0]).contains("_"):
			await _frames(30)
			await _shot("3_4b_%s_%s" % [mode, t[0]])
	_check(outside == 0, "%s: camera inside the map on all %d frames (%d outside)" % [mode, frames, outside])
	_check(pac_out == 0, "%s: pac fully inside the play area (%d frames not)" % [mode, pac_out])


## The human pac's drawn square (one tile) lies inside the play area.
func _pac_inside(v: GameView) -> bool:
	var c := v.human_draw_px() + v.world.position
	var half := v.cell * 0.5
	return Rect2(Vector2.ZERO, v.size).grow(0.01).encloses(Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0))


## --- 2. minimap content ---------------------------------------------------------

func _minimap_match() -> void:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 7)
	setup.seed = 22
	setup.autopilot = true
	var gs := await _game(setup)
	var s := gs.session
	var mm := gs.minimap
	var lvl := s.sim.level
	_check(mm.visible, "minimap shown with the camera")
	s.advance(GameSession.READY_SECONDS + 0.01)
	var bad_dots := 0
	var dead_shown := 0
	var bad_frame := 0
	var frames := 0
	while s.phase == GameSession.Phase.PLAYING and frames < 60 * 200:
		await process_frame
		frames += 1
		var dots := mm.dot_positions()
		for p in s.sim.state.pacs:
			if not p.alive:
				if dots.has(p.id):
					dead_shown += 1
				continue
			if not dots.has(p.id):
				bad_dots += 1
				continue
			# dot -> map tile; compared with wrap (a pac in a tunnel is drawn
			# at either edge)
			var at: Vector2 = (dots[p.id] as Vector2) / mm.tile - Vector2(0.5, 0.5)
			var dx := absf(at.x - p.tx)
			var dy := absf(at.y - p.ty)
			dx = minf(dx, lvl.width - dx)
			dy = minf(dy, lvl.height - dy)
			if dx > 1.5 or dy > 1.5:
				bad_dots += 1
		var k := mm.tile / gs.view.cell
		var vr := gs.view.camera.visible_rect()
		var fr := mm.frame_rect()
		if not fr.position.is_equal_approx(vr.position * k) or not fr.size.is_equal_approx(vr.size * k):
			bad_frame += 1
	_check(s.phase == GameSession.Phase.GAME_OVER and s.sim.state.tick == 5400, "minimap match played to the end (%d frames)" % frames)
	_check(bad_dots == 0, "minimap dots on the pac tiles every frame (%d off)" % bad_dots)
	_check(dead_shown == 0, "dead pacs hidden (%d shown)" % dead_shown)
	_check(bad_frame == 0, "camera frame = visible rectangle (%d off)" % bad_frame)


## --- 3. readability -----------------------------------------------------------------

static func _lum(c: Color) -> float:
	var f := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * f.call(c.r) + 0.7152 * f.call(c.g) + 0.0722 * f.call(c.b)


static func contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _readability() -> void:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 7)
	setup.seed = 23
	setup.autopilot = true
	var gs := await _game(setup)
	var scale := root.get_final_transform().get_scale().x
	var mm := gs.minimap
	_check(is_equal_approx(scale, 1.0), "720 x 1600 at scale 1.0 (%.3f)" % scale)
	_check(mm.tile * scale >= 4.0, "minimap >= 4 physical px per tile (%.1f)" % (mm.tile * scale))
	_check(mm.dot * scale >= 10.0 and mm.you_dot * scale >= 14.0, "dots >= 10 px, you >= 14 px")
	for i in Palette.PACS.size():
		for bg: Color in [Minimap.WALL, Minimap.CORRIDOR]:
			var cr := contrast(Palette.PACS[i], bg)
			_check(cr >= 3.0, "slot %d colour vs %s: contrast %.2f >= 3" % [i, bg.to_html(false), cr])
	var mr := mm.get_rect()
	var hud_bar := Rect2(gs.hud.position, gs.hud.size)
	var lb := Rect2(gs.leaderboard.position, Vector2(gs.leaderboard.size.x, Leaderboard.ROW_H * (Leaderboard.SHOWN + 1) + 12.0))
	_check(not mr.intersects(hud_bar), "minimap clear of the HUD bar")
	_check(not mr.intersects(lb), "minimap clear of the leaderboard")
	_check(not gs.dpad.visible or not mr.intersects(gs.dpad.get_rect()), "minimap clear of the D-pad")
	_check(gs.view.get_rect().encloses(mr), "minimap inside the play area (portrait)")
	gs.session.advance(GameSession.READY_SECONDS + 0.01)
	await _frames(20)
	await _shot("3_4b_minimap_720x1600")
	# fade: the human at the top-right corner, under the minimap
	var s := gs.session
	s.controllers[0] = null
	var lvl := s.sim.level
	var goal := _open_near(lvl, lvl.width - 2, 1)
	var p := s.human()
	var faded := false
	for f in 60 * 20:
		var mark := PackedByteArray()
		mark.resize(lvl.width * lvl.height)
		mark[lvl.idx(goal.x, goal.y)] = 1
		var d := GridBfs.first_step_to(lvl, lvl.idx(p.tx, p.ty), mark, _open_grid(lvl))
		if d != Dir.NONE:
			s.set_held(d)
		await process_frame
		if mm.faded:
			await _frames(15)
			faded = mm.modulate.a <= Minimap.FADED + 0.01
			break
	_check(faded, "minimap fades to 30 %% with the human under it (a = %.2f)" % mm.modulate.a)


## --- 4. inert overlays ----------------------------------------------------------------

func _push_touch(at: Vector2, v: Vector2) -> void:
	var vp := root
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = at
	down.pressed = true
	vp.push_input(down, true)
	if v != Vector2.ZERO:
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = at + v
		drag.relative = v
		vp.push_input(drag, true)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at + v
	up.pressed = false
	vp.push_input(up, true)


func _inert() -> void:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 1)
	setup.seed = 24
	setup.ghost_count = 0
	var gs := await _game(setup)
	var s := gs.session
	s.advance(GameSession.READY_SECONDS + 0.01)
	# no input: the pac runs into a wall and stops; the camera settles there,
	# so any later movement would come from the touches
	await _frames(60 * 6)
	var clicks := [0]
	var count_clicks := func(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			clicks[0] += 1
	gs.gui_input.connect(count_clicks)
	var rects := {"minimap": gs.minimap.get_rect(), "leaderboard": Rect2(gs.leaderboard.position, Vector2(gs.leaderboard.size.x, 3 * Leaderboard.ROW_H))}
	var th := 60.0   # canvas units, well past the swipe threshold on any phone
	for name: String in rects:
		var r: Rect2 = rects[name]
		for v: Vector2 in [Vector2.ZERO, Vector2(th, 0), Vector2(-th, 0), Vector2(0, th), Vector2(0, -th)]:
			var applied := s.inputs_applied
			var ex := gs.swipe.excluded_touches
			var cam := gs.view.camera.center
			var target_before := gs.view.human_draw_px()
			_push_touch(r.get_center(), v)
			var pending := s._pending
			await _frames(3)
			_check(pending == Dir.NONE and s._held == Dir.NONE, "%s %s: no direction pushed" % [name, v])
			_check(gs.swipe.excluded_touches == ex + 1, "%s %s: touch discarded by the swipe recogniser" % [name, v])
			_check(not gs.touch_fx.active(), "%s %s: no ripple" % [name, v])
			_check(gs.view.camera.center.is_equal_approx(cam) and gs.view.human_draw_px().is_equal_approx(target_before), "%s %s: camera unchanged" % [name, v])
			await _frames(6)
			_check(s.inputs_applied == applied, "%s %s: no input applied" % [name, v])
	_check(clicks[0] == 0, "no mouse clicks from the touches (%d)" % clicks[0])
	# control: the same swipe outside the overlays does steer (headless has no
	# screen DPI, so the threshold is lowered for this one swipe)
	gs.swipe.threshold_dp = 0.001
	var applied0 := s.inputs_applied
	_push_touch(gs.view.get_rect().get_center() + Vector2(0, 200), Vector2(th, 0))
	await _frames(6)
	_check(s.inputs_applied == applied0 + 1, "control: a swipe on the maze is applied")


## --- 5. Classic and the Small Arena ---------------------------------------------------

func _classic_small() -> void:
	for setup: GameSetup in [GameSetup.classic(Difficulty.NORMAL), GameSetup.classic(Difficulty.NORMAL, 3), GameSetup.arena(Difficulty.NORMAL, 7)]:
		setup.seed = 25
		setup.autopilot = true
		var gs := await _game(setup)
		var name := "classic" if setup.mode == MatchConfig.MODE_CLASSIC else "small arena"
		_check(gs.view.camera == null and gs.minimap == null and gs.leaderboard == null, "%s: no camera, minimap or leaderboard" % name)
		gs.session.advance(GameSession.READY_SECONDS + 0.01)
		await _frames(60)
		_check(gs.view.world.position == Vector2.ZERO, "%s: world at (0, 0)" % name)
		var lvl := gs.session.sim.level
		_check(gs.view.size == Vector2(lvl.width, lvl.height) * gs.view.cell, "%s: view = whole maze (fit)" % name)
		_check(gs.swipe.exclude.is_empty(), "%s: no swipe exclusion" % name)
