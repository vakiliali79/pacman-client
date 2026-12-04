extends TestCase
## Phase 3.4b camera follow (design §6.4, §7.2): clamp at every edge and
## corner, centring, smoothness at several frame rates, tunnel wraps,
## death / respawn, pause / resume, and the per-axis decision at both screen
## sizes and orientations. Drives the real GameView (headless) with a real
## GameSession; the pure ViewCamera math is checked directly too.

## Play areas (canvas units) from the GameScreen layout: 720 x 1600 and the
## Xiaomi share the portrait canvas; landscape 2 846 x 1 280.
const PORTRAIT := Vector2(704, 1108)
const PORTRAIT_SWIPE := Vector2(704, 1414)
const LANDSCAPE := Vector2(2238, 1264)
const SCALES := {"720x1600": 1.0, "xiaomi": 1.694}


func _session(seed_value := 5, ghosts := 4, autopilot := true) -> GameSession:
	var s := GameSetup.arena_large(Difficulty.NORMAL, 7)
	s.seed = seed_value
	s.autopilot = autopilot
	s.ghost_count = ghosts
	return GameSession.new(s)


## True if any drawn copy of the human pac (the actors layer also draws it
## on the far side while in a wrap tunnel) overlaps the visible rectangle.
func _pac_visible(v: GameView) -> bool:
	var w := v.session.sim.level.width * v.cell
	var h := v.session.sim.level.height * v.cell
	var vis := v.camera.visible_rect()
	var c := v.human_draw_px()
	for o in [Vector2.ZERO, Vector2(w, 0), Vector2(-w, 0), Vector2(0, h), Vector2(0, -h)]:
		if vis.intersects(Rect2(c + o - Vector2(v.cell, v.cell) * 0.4, Vector2(v.cell, v.cell) * 0.8)):
			return true
	return false


func _view(s: GameSession, avail: Vector2, scale := 1.0) -> GameView:
	var v := GameView.new()
	v.bind(s)
	v.setup_camera(avail, scale)
	return v


func _inside(v: GameView) -> bool:
	var r := v.camera.visible_rect()
	var map := Rect2(Vector2.ZERO, v.camera.map_size)
	return map.encloses(r) and r.size.is_equal_approx(v.size)


func test_axes_decided_per_layout() -> void:
	var s := _session()
	var v := _view(s, PORTRAIT)
	check_eq(v.cell, 33.0, "portrait reference cell = Classic fit (floor(min(704/21, 1108/24)))")
	check(v.camera.active_x and v.camera.active_y, "portrait with D-pad: follows on x and y")
	v.setup_camera(PORTRAIT_SWIPE, 1.0)
	check(v.camera.active_x, "swipe-only portrait: x follows")
	check_eq(v.camera.active_y, Vector2(29, 37).y * v.cell > PORTRAIT_SWIPE.y, "swipe-only portrait: y only if it overflows")
	v.setup_camera(LANDSCAPE, 1.0)
	check(not v.camera.active_x and v.camera.active_y, "landscape: x fixed, y follows")
	check_eq(v.size.x, 29 * v.cell, "fixed axis: play area narrowed to the map")
	# 29 x 37 at Classic's 21 x 24 cell always overflows on Classic's limiting
	# axis, so a fixed camera on both axes only exists in ViewCamera itself
	var c := ViewCamera.new()
	c.configure(Vector2(500, 600), Vector2(800, 900))
	check(not c.is_active() and c.offset() == Vector2.ZERO, "map smaller than the area: fixed, no offset")
	v.free()


## Random targets, including every corner and edge, at both screens and
## orientations: the visible rectangle never leaves the map, every frame.
func test_clamp_random_targets_and_corners() -> void:
	var rng := DetRng.new(17)
	for avail: Vector2 in [PORTRAIT, PORTRAIT_SWIPE, LANDSCAPE]:
		for key: String in SCALES:
			var c := ViewCamera.new()
			var cell := GameView.reference_cell(avail)
			var map := Vector2(29, 37) * cell
			c.configure(map, avail, float(SCALES[key]))
			var targets: Array[Vector2] = [Vector2.ZERO, Vector2(map.x, 0), map, Vector2(0, map.y),
					Vector2(map.x / 2, 0), Vector2(map.x / 2, map.y), Vector2(0, map.y / 2), Vector2(map.x, map.y / 2),
					Vector2(-200, -200), map + Vector2(300, 300)]
			for k in 400:
				targets.append(Vector2(rng.range_n(int(map.x) + 200) - 100, rng.range_n(int(map.y) + 200) - 100))
			var outside := 0
			c.snap(targets[0])
			for t in targets:
				for f in 6:
					c.update(t, 1.0 / 60.0)
					var r := c.visible_rect()
					if not Rect2(Vector2.ZERO, map).grow(0.001).encloses(r):
						outside += 1
					var o: Vector2 = c.offset() * float(SCALES[key])
					if not (is_equal_approx(o.x, roundf(o.x)) and is_equal_approx(o.y, roundf(o.y))):
						outside += 1000   # not on a whole physical pixel
			check_eq(outside, 0, "%s %s: always inside the map, pixel-snapped" % [avail, key])
			c.snap(Vector2.ZERO)
			check(c.visible_rect().position.is_equal_approx(Vector2.ZERO), "top-left corner shows the map corner")
			c.snap(map)
			check(c.visible_rect().end.distance_to(map) < 1.0, "bottom-right corner shows the map corner")


## A real match at 60 Hz: the camera stays inside the map every frame, and
## in straight runs away from clamped edges the pac stays within 1.5 tiles
## of the play-area centre on the followed axes.
func test_follow_real_match_inside_and_centred() -> void:
	var s := _session(9)
	var v := _view(s, PORTRAIT)
	s.advance(GameSession.READY_SECONDS + 0.01)
	v._process(0.0)
	var outside := 0
	var far := 0
	var straight := 0
	var last_dir := -1
	var run := 0
	for f in 60 * 40:
		s.advance(1.0 / 60.0)
		v._process(1.0 / 60.0)
		if not _inside(v):
			outside += 1
		var p := s.human()
		run = run + 1 if p.alive and p.dir == last_dir and p.dir != Dir.NONE else 0
		if run < 20:
			last_dir = p.dir
			continue
		last_dir = p.dir
		if v._fade_in > 0.0 or v._fade_out > 0.0:
			continue
		var t := v.human_draw_px()
		var clamped := v.camera.clamp_center(t)
		for axis in 2:
			var axis_active := v.camera.active_x if axis == 0 else v.camera.active_y
			var moving_on_axis := (axis == 0) == (p.dir == Dir.LEFT or p.dir == Dir.RIGHT)
			if not axis_active or not moving_on_axis or absf(clamped[axis] - t[axis]) > 0.01:
				continue   # fixed axis, not this axis, or near a clamped edge
			if v.camera.easing():
				continue
			straight += 1
			if absf(t[axis] - v.camera.center[axis]) > 1.5 * v.cell:
				far += 1
	check_eq(outside, 0, "no frame outside the map")
	check(straight > 100, "enough straight-run samples (%d)" % straight)
	check_eq(far, 0, "pac within 1.5 tiles of the centre in straight runs")
	v.free()


## Constant-speed run along the top corridor (row 1): per-frame camera step
## σ ≤ 0.5 canvas units (normalised to 1/60 s), never against the motion,
## at 60, 90, 120, 144 Hz and with jittery frames.
func test_smoothness_frame_rates() -> void:
	var r := DetRng.new(4)
	var jitter: Array = []
	for k in 61:
		jitter.append((6 + r.range_n(20)) / 1000.0)
	for pattern: Array in [[1.0 / 60.0], [1.0 / 90.0], [1.0 / 120.0], [1.0 / 144.0], jitter]:
		var s := _session(3, 0, false)
		var p := s.human()
		p.tx = 1
		p.ty = 1
		p.prog = 0
		p.dir = Dir.RIGHT
		p.want = Dir.RIGHT
		p.shield_ticks = 0
		for q in s.sim.state.pacs:
			if q.id != 0:
				q.alive = false
				q.respawn_ticks = 100000
		# no pellets on the row: their slowdown is simulation speed, not camera
		for x in s.sim.level.width:
			s.sim.state.items[s.sim.level.idx(x, 1)] = LevelData.ITEM_NONE
		var v := _view(s, PORTRAIT, 1.694)
		s.advance(GameSession.READY_SECONDS + 0.01)
		s._snapshot_prev()
		v._process(0.0)
		var steps: Array[float] = []
		var against := 0
		var last := v.world.position.x
		var i := 0
		var free_frames := 0
		while p.tx < 26 and i < 2000:
			var dt: float = pattern[i % pattern.size()]
			s.set_held(Dir.RIGHT)
			s.advance(dt)
			v._process(dt)
			i += 1
			var x := v.world.position.x
			var step := last - x          # the world moves left as the camera moves right
			last = x
			var clamped := absf(v.camera.clamp_center(v.human_draw_px()).x - v.human_draw_px().x) > 0.01
			free_frames = 0 if clamped else free_frames + 1
			# steady state: 0.4 s (> 3 tau) after the camera left the clamp
			if free_frames * dt < 0.4:
				continue
			if step < -0.0001:
				against += 1
			# constant frame rate: the raw per-frame step; jittery frames:
			# normalised to a 1/60 s frame (the step grows with the frame time)
			steps.append(step * (1.0 / 60.0) / dt if pattern.size() > 1 else step)
		var mean := 0.0
		for st in steps:
			mean += st
		mean /= maxf(1.0, steps.size())
		var var_ := 0.0
		for st in steps:
			var_ += (st - mean) * (st - mean)
		var sigma := sqrt(var_ / maxf(1.0, steps.size()))
		check(steps.size() > 10, "samples (%d) for %s" % [steps.size(), str(pattern.slice(0, 2))])
		check_eq(against, 0, "no step against the motion (%s)" % str(pattern.slice(0, 2)))
		check(sigma <= 0.5, "step sigma %.3f <= 0.5 canvas units (%s)" % [sigma, str(pattern.slice(0, 2))])
		v.free()


## Both tunnels (rows 10 and 26) both ways: no frame outside the map, the
## camera reaches the opposite clamped edge within 0.15 s (+ 1 frame), the
## pac is visible within 1 frame after the wrap, no long pan.
func test_tunnel_wraps() -> void:
	for row in [10, 26]:
		for dir in [Dir.LEFT, Dir.RIGHT]:
			var s := _session(6, 0, false)
			var p := s.human()
			p.tx = 3 if dir == Dir.LEFT else 25
			p.ty = row
			p.prog = 0
			p.dir = dir
			p.want = dir
			for q in s.sim.state.pacs:
				if q.id != 0:
					q.alive = false
					q.respawn_ticks = 100000
			var v := _view(s, PORTRAIT)
			s.advance(GameSession.READY_SECONDS + 0.01)
			s._snapshot_prev()
			v._process(0.0)
			var wrapped_at := -1
			var reached_at := -1
			var outside := 0
			var invisible_after := 0
			var max_step := 0.0
			var last := v.world.position.x
			for f in 150:
				s.set_held(dir)
				s.advance(1.0 / 60.0)
				var before := v.human_draw_px().x
				v._process(1.0 / 60.0)
				if not _inside(v):
					outside += 1
				var x := v.human_draw_px().x
				if wrapped_at < 0 and v.camera.easing():
					wrapped_at = f
				max_step = maxf(max_step, absf(v.world.position.x - last))
				last = v.world.position.x
				if wrapped_at >= 0:
					var goal := v.camera.clamp_center(Vector2(x, 0)).x
					if reached_at < 0 and absf(v.camera.center.x - goal) < 0.5:
						reached_at = f
					# visible: the pac's draw position inside the shown rectangle
					if f > wrapped_at and not _pac_visible(v):
						invisible_after += 1
				if reached_at >= 0 and f > reached_at + 10:
					break
			var name := "row %d %s" % [row, "left" if dir == Dir.LEFT else "right"]
			check(wrapped_at >= 0, "%s: wrapped" % name)
			check_eq(outside, 0, "%s: no frame outside the map" % name)
			check(reached_at >= 0 and (reached_at - wrapped_at) / 60.0 <= ViewCamera.WRAP_EASE + 1.0 / 60.0 + 0.0001,
					"%s: opposite edge within 0.15 s + 1 frame (%d frames)" % [name, reached_at - wrapped_at])
			check(invisible_after <= 1, "%s: pac visible within 1 frame (%d)" % [name, invisible_after])
			check(max_step < v.camera.map_size.x - v.size.x + 1.0, "%s: no move beyond one edge-to-edge travel" % name)
			v.free()


## The camera holds while the human is dead and reaches the spawn within
## 0.4 s of the respawn (an ease, or a cut after a 0.2 s fade).
func test_death_hold_and_respawn() -> void:
	for far: bool in [false, true]:
		var s := _session(8, 0)
		var v := _view(s, PORTRAIT)
		s.advance(GameSession.READY_SECONDS + 0.01)
		for f in 30:
			s.advance(1.0 / 60.0)
			v._process(1.0 / 60.0)
		var p := s.human()
		p.alive = false
		p.respawn_ticks = 30
		var held := v.camera.center
		for f in 20:
			s.advance(1.0 / 60.0)
			v._process(1.0 / 60.0)
			if not p.alive:
				check(v.camera.center.is_equal_approx(held), "holds while dead")
			if s.sim.state.tick > 0 and not p.alive and p.respawn_ticks <= 1:
				break
		# respawn at a spawn near or across the map
		var spawn: int = s.sim.level.pac_spawns[7 if far else 0]
		p.respawn_ticks = 0
		p.alive = true
		p.tx = spawn % s.sim.level.width
		p.ty = spawn / s.sim.level.width
		p.prog = 0
		s._snapshot_prev()
		var t0 := -1
		for f in 60:
			v._process(1.0 / 60.0)
			var goal := v.camera.clamp_center(v.human_draw_px())
			if t0 < 0 and v.camera.center.distance_to(goal) < v.cell * 0.5 and v._fade_out == 0.0:
				t0 = f
			check(_inside(v), "respawn: inside the map")
		check(t0 >= 0 and (t0 + 1) / 60.0 <= 0.4 + 0.0001, "%s respawn: at the spawn within 0.4 s (%d frames)" % ["far" if far else "near", t0 + 1])
		v.free()


## Paused: no movement; resume snaps. READY: centred on the human's spawn.
func test_pause_resume_ready() -> void:
	var s := _session(2)
	var v := _view(s, PORTRAIT)
	for f in 10:
		s.advance(1.0 / 60.0)
		v._process(1.0 / 60.0)
	check(v.camera.center.is_equal_approx(v.camera.clamp_center(v.human_draw_px())), "READY: on the spawn")
	s.advance(GameSession.READY_SECONDS)
	for f in 90:
		s.advance(1.0 / 60.0)
		v._process(1.0 / 60.0)
	s.pause()
	var c := v.camera.center
	for f in 60:
		s.advance(1.0 / 60.0)
		v._process(1.0 / 60.0)
	check(v.camera.center.is_equal_approx(c), "paused: no movement")
	s.resume()
	s.advance(1.0 / 60.0)
	v._process(1.0 / 60.0)
	check(v.camera.center.is_equal_approx(v.camera.clamp_center(v.human_draw_px())), "resume: snapped")
	v.free()
