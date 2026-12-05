extends TestCase
## Phase 3.4b presentation boundary (design §6.6, D10): the camera and the
## minimap only read. The same seed and inputs give identical per-tick
## hashes with the camera on and off and at different screen sizes and
## orientations; a replay recorded with the camera verifies; the camera and
## minimap sources reference no simulation write path.

const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
## [play area, physical pixel scale]; null = no view at all.
const VIEWS := [null, [Vector2(704, 1108), 1.0], [Vector2(704, 1108), 1.694], [Vector2(2238, 1264), 0.844], [Vector2(704, 1414), 1.5]]


## Runs 1 200 ticks at 60 Hz with scripted human input; with a view, the
## camera and the minimap are updated every frame. Returns tick -> hash.
func _run(view_cfg: Variant) -> Dictionary:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 7)
	setup.seed = 66
	var s := GameSession.new(setup)
	var v: GameView = null
	var mm: Minimap = null
	if view_cfg != null:
		v = GameView.new()
		v.bind(s)
		v.setup_camera(view_cfg[0], view_cfg[1])
		mm = Minimap.new()
		mm.configure(v, 4.0, 10.0, 14.0)
	var hashes := {}
	var rng := DetRng.new(13)
	var on_tick := func(_e: Array[SimEvent]) -> void:
		hashes[s.sim.state.tick] = s.sim.state.hash_hex()
	s.ticked.connect(on_tick)
	s.advance(GameSession.READY_SECONDS + 0.01)
	var f := 0
	while s.sim.state.tick < 1200 and f < 10000:
		if f % 11 == 0:
			s.push_dir(Dir.ORDER[rng.range_n(4)])
		s.advance(1.0 / 60.0)
		if v != null:
			v._process(1.0 / 60.0)
			mm.dot_positions()
			mm.frame_rect()
		f += 1
	s.ticked.disconnect(on_tick)
	if v != null:
		s.replay.finish(s.sim)
		var ver := ReplayVerifier.new()
		ver.allowed_difficulties = ALL
		check(ver.verify(s.replay.to_bytes())["ok"], "replay recorded with the camera verifies (%s)" % str(view_cfg))
		mm.free()
		v.free()
	var out := {}
	for t in hashes:
		if t <= 1200:
			out[t] = hashes[t]
	return out


func test_camera_on_off_and_screen_sizes_same_hashes() -> void:
	var ref := _run(VIEWS[0])
	check_eq(ref.size(), 1200, "1 200 ticks")
	for cfg in VIEWS.slice(1):
		var other := _run(cfg)
		check_eq(other.size(), ref.size())
		var diff := 0
		for t in ref:
			if other.get(t) != ref[t]:
				diff += 1
		check_eq(diff, 0, "identical hash at every tick: %s" % str(cfg))


## The source check of design §6.6: the camera and the minimap never touch
## the simulation's RNG, step it, push input or write simulation state.
func test_source_check() -> void:
	var forbidden := ["rng", "step(", "step_once", "push_dir", "set_held", "advance(", ".state.tick =",
			".items_left =", ".score =", ".alive =", ".tx =", ".ty =", ".prog =", ".dir =", ".power_ticks =", "replay."]
	for path in ["res://src/view/view_camera.gd", "res://src/ui/minimap.gd"]:
		var src := FileAccess.get_file_as_string(path)
		check(src.length() > 100, "%s readable" % path)
		for word in forbidden:
			check(src.find(word) < 0, "%s does not contain '%s'" % [path, word])
	# the camera path in GameView: only reads the session (no writes)
	var gv := FileAccess.get_file_as_string("res://src/view/game_view.gd")
	var start := gv.find("func setup_camera")
	var end := gv.find("func _tile_px")
	var cam_part := gv.substr(start, end - start)
	check(start > 0 and end > start, "camera section found")
	for word in forbidden:
		check(cam_part.find(word) < 0, "GameView camera section does not contain '%s'" % word)
