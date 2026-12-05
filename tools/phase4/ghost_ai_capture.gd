extends SceneTree
## Phase 4.4 media: version 4 ghost AI on the real game scene (Large Arena,
## 1 + 7, player on autopilot). Saves a normal gameplay frame per difficulty
## and, on Normal, the first moments where the player is Charged (relative
## fright: ghosts look frightened to the player only while it is Charged).
##
##   xvfb-run -s "-screen 0 1600x1600x24" godot --rendering-driver opengl3 \
##       --fixed-fps 60 -s tools/phase4/ghost_ai_capture.gd -- --out=DIR

var out := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	await _frames(2)
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("CAPTURE %s" % name)


func _start(d: int, seed_value: int) -> GameScreen:
	for c in root.get_children():
		c.queue_free()
	await _frames(3)
	GameSettings.difficulty = d
	var setup := GameSettings.arena_setup()
	setup.seed = seed_value
	setup.autopilot = true
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	await _frames(10)
	gs.session.advance(GameSession.READY_SECONDS + 0.01)
	return gs


func _run() -> void:
	GameSettings.load_settings()
	GameSettings.show_fps = false
	GameSettings.sound = false
	GameSettings.arena_map = GameSettings.ARENA_LARGE
	GameSettings.arena_bots = 7
	root.get_window().size = Vector2i(720, 1600)
	for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
		var gs: GameScreen = await _start(d, 4400 + d)
		var s := gs.session
		print("tier %d (%s)" % [s.sim.ghost_tier, Difficulty.NAMES[d]])
		if d == Difficulty.NORMAL:
			await _charged_shots(s)
		while s.sim.state.tick < 900 and s.phase == GameSession.Phase.PLAYING:
			s.step_once()
		await _frames(30)
		await _save("4_4_%s_gameplay" % Difficulty.NAMES[d].to_lower())
	GameSettings.save_settings()
	quit()


## The player Charged with a ghost close by (up to two shots).
func _charged_shots(s: GameSession) -> void:
	var shots := 0
	while shots < 2 and s.phase == GameSession.Phase.PLAYING and s.sim.state.tick < 900:
		s.step_once()
		var h := s.human()
		if h.alive and h.power_ticks > 30 and _ghost_near(s, h, 8):
			await _frames(6)
			await _save("4_4_normal_charged_%d" % shots)
			print("  tick %d, power %d" % [s.sim.state.tick, h.power_ticks])
			shots += 1
			while s.human().power_ticks > 0 and s.phase == GameSession.Phase.PLAYING:
				s.step_once()


static func _ghost_near(s: GameSession, h: PacState, r: int) -> bool:
	for g in s.sim.state.ghosts:
		if g.mode == GhostState.MODE_ACTIVE and absi(g.tx - h.tx) + absi(g.ty - h.ty) <= r:
			return true
	return false
