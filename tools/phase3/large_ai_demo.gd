extends SceneTree
## Phase 3.3 visual demo: the real GameScreen running mode 2 on
## arena:large_v1 with 8 AI pacs (the player slot on autopilot). Record with
## Godot's movie maker under Xvfb:
##
##   xvfb-run -s "-screen 0 1080x2400x24" godot --rendering-driver opengl3 \
##     --resolution 1080x2400 --write-movie OUT.avi --fixed-fps 30 \
##     -s tools/phase3/large_ai_demo.gd -- --part=collect --seconds=25 --shots=DIR
##
## --part=collect  starts at the beginning of a match (items being collected)
## --part=roam     fast-forwards the simulation until the maze is empty, plus
##                 5 s, and at least to --at=SECONDS of match time (default 0),
##                 then records the bots roaming
## --shots=DIR     also saves PNG screenshots at fixed moments
##
## Demo harness only, not game UI:
## * the whole map is drawn with today's fit-to-screen view, because camera
##   follow is step 3.4b;
## * the HUD is hidden (its TIME field supports mode 1 only until step 3.4);
##   a caption shows match time, items left and every bot's state instead.
## The simulation, bots and rendering are the shipped code.

const REF := "arena:large_v1"

var gs: GameScreen
var caption := Label.new()
var frames := 0
var limit := 750
var part := "collect"
var shots := ""
var shot_at: Dictionary = {}
var at_seconds := 0.0


func _initialize() -> void:
	var seconds := 25.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = a.trim_prefix("--part=")
		elif a.begins_with("--seconds="):
			seconds = a.trim_prefix("--seconds=").to_float()
		elif a.begins_with("--at="):
			at_seconds = a.trim_prefix("--at=").to_float()
		elif a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	limit = int(seconds * 30.0)
	var setup := GameSetup.new()
	setup.mode = MatchConfig.MODE_ARENA_TIMED
	setup.difficulty = Difficulty.NORMAL
	setup.ai_count = 7
	setup.level_ref = REF
	setup.seed = 3303
	setup.autopilot = true
	gs = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	var layer := CanvasLayer.new()
	layer.layer = 50
	caption.position = Vector2(16, 24)
	caption.add_theme_font_size_override("font_size", 20)
	caption.add_theme_color_override("font_color", Color(1, 1, 1))
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	caption.add_theme_constant_override("outline_size", 6)
	layer.add_child(caption)
	root.add_child(layer)
	_start.call_deferred()


func _start() -> void:
	await process_frame
	gs.hud.visible = false
	var s := gs.session
	s.advance(GameSession.READY_SECONDS + 0.01)
	if part == "roam":
		while s.sim.state.items_left > 0:
			s.step_once()
		for t in 150:
			s.step_once()
		while s.sim.state.tick < int(at_seconds * 30.0):
			s.step_once()
	if part == "collect":
		shot_at = {30: "01_collect_start", 270: "02_collect_8s", 510: "03_collect_17s"}
	else:
		shot_at = {60: "04_empty_maze_roaming", 300: "05_empty_maze_roaming_later", 600: "06_empty_maze_roaming_20s"}
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	frames += 1
	var s := gs.session
	var st := s.sim.state
	var states := ""
	for i in st.pacs.size():
		var b := s.controllers[i] as SimpleBot
		var tag := "dead"
		if st.pacs[i].alive:
			if b.is_recovering():
				tag = "RECOVER"
			elif st.items_left == 0:
				tag = "fruit" if st.bonus_ticks > 0 else "roam"
			else:
				tag = "items"
			if st.pacs[i].power_ticks > 0:
				tag += "+P"
		states += "%d:%s " % [i, tag]
		if i == 3:
			states += "\n      "
	var left := maxi(0, s.sim.config.ruleset.match_ticks - st.tick)
	caption.text = "Phase 3.3 demo (real game, AI only) - arena:large_v1, mode 2\nmatch %d:%02d left  |  items left %d / 408  |  tick %d\nbots %s\nranks  %s\nscores %s" % [
		left / 30 / 60, (left / 30) % 60, st.items_left, st.tick, states,
		str(Array(s.sim.mode.ranks(s.sim))), str(st.pacs.map(func(p: PacState) -> int: return p.score))]
	if shots != "" and shot_at.has(frames):
		DirAccess.make_dir_recursive_absolute(shots)
		root.get_texture().get_image().save_png("%s/%s.png" % [shots, shot_at[frames]])
	if frames == 1 or frames % 150 == 0:
		print("DEMO frame %d tick %d items_left %d %s" % [frames, st.tick, st.items_left, states])
	if frames >= limit:
		quit()
