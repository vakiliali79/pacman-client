extends TestCase
## Pure view and input logic: interpolation (late corners, reversals,
## tunnels, teleports), swipe thresholds and the D-pad.


func _approx(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) < 0.001


func test_straight_interpolation() -> void:
	check(_approx(Interp.between(Vector2(3, 4), Vector2(3.3, 4), 0.5, 21, 24), Vector2(3.15, 4)))
	check(_approx(Interp.tile_pos(3, 4, 512, Dir.RIGHT), Vector2(3.5, 4)))
	check(_approx(Interp.tile_pos(3, 4, 0, Dir.NONE), Vector2(3, 4)))


func test_late_corner_goes_through_the_tile_centre() -> void:
	# previous: 0.1 past centre (5,5) moving right; now 0.2 down from (5,5)
	var a := Interp.tile_pos(5, 5, 102, Dir.RIGHT)
	var b := Interp.tile_pos(5, 5, 205, Dir.DOWN)
	var mid := Interp.between(a, b, 0.33, 21, 24)
	check(is_equal_approx(mid.y, 5.0) or is_equal_approx(mid.x, 5.0), "on the corridor axes, not cutting the corner: %s" % mid)
	var path := a.distance_to(Vector2(5, 5)) + Vector2(5, 5).distance_to(b)
	var at_centre := Interp.between(a, b, a.distance_to(Vector2(5, 5)) / path, 21, 24)
	check(_approx(at_centre, Vector2(5, 5)), "passes the centre: %s" % at_centre)
	check(_approx(Interp.between(a, b, 1.0, 21, 24), b))
	check(_approx(Interp.between(a, b, 0.0, 21, 24), a))


func test_reversal_is_continuous() -> void:
	# moving right 0.4 past (2,2), then reversed: (3,2) moving left 0.5
	var a := Interp.tile_pos(2, 2, 410, Dir.RIGHT)
	var b := Interp.tile_pos(3, 2, 512, Dir.LEFT)
	check(_approx(Interp.between(a, b, 0.0, 21, 24), a))
	var m := Interp.between(a, b, 0.5, 21, 24)
	check(m.x > 2.4 and m.x < 2.5 + 0.01 and is_equal_approx(m.y, 2.0), "between the two: %s" % m)


func test_tunnel_wraps_without_a_jump() -> void:
	# leaving through the left edge: (0,9) moving left 0.3 -> (20,9) moving left 0.0
	var a := Interp.tile_pos(0, 9, 307, Dir.LEFT)
	var b := Interp.tile_pos(20, 9, 0, Dir.LEFT)
	var prev := Interp.wrap(a, 21, 24)
	for k in range(1, 11):
		var p := Interp.wrap(Interp.between(a, b, k / 10.0, 21, 24), 21, 24)
		var step := absf(p.x - prev.x)
		step = minf(step, 21.0 - step)
		check(step < 0.1, "small steps through the tunnel (%s -> %s)" % [prev, p])
		check(p.x >= -0.5 and p.x < 20.5, "wrapped into the maze: %s" % p)
		prev = p


func test_teleport_snaps() -> void:
	check(_approx(Interp.between(Vector2(1, 1), Vector2(10, 18), 0.3, 21, 24), Vector2(10, 18)), "respawn snaps")


func test_swipe_threshold_and_direction() -> void:
	var s := SwipeInput.new()
	var got: Array[int] = []
	s.direction.connect(func(d: int) -> void: got.append(d))
	s.begin_at(Vector2(100, 100))
	check_eq(s.feed_drag(Vector2(110, 103), 20.0), Dir.NONE, "below threshold")
	check_eq(s.feed_drag(Vector2(125, 104), 20.0), Dir.RIGHT)
	check_eq(s.feed_drag(Vector2(128, 140), 20.0), Dir.DOWN, "new anchor: second turn in the same touch")
	check_eq(s.feed_drag(Vector2(90, 135), 20.0), Dir.LEFT)
	check_eq(s.feed_drag(Vector2(92, 100), 20.0), Dir.UP)
	check_eq(got, [Dir.RIGHT, Dir.DOWN, Dir.LEFT, Dir.UP] as Array[int])
	check(SwipeInput.dp_to_viewport() > 0.0)
	s.free()


func test_dpad_directions() -> void:
	var p := DPad.new()
	p.size = Vector2(300, 300)
	check_eq(p.dir_for(Vector2(150, 20)), Dir.UP)
	check_eq(p.dir_for(Vector2(150, 290)), Dir.DOWN)
	check_eq(p.dir_for(Vector2(10, 160)), Dir.LEFT)
	check_eq(p.dir_for(Vector2(290, 140)), Dir.RIGHT)
	check_eq(p.dir_for(Vector2(152, 151)), Dir.NONE, "dead zone keeps the current direction")
	p.free()


func test_hud_number_format() -> void:
	check_eq(Hud._fmt(0), "0")
	check_eq(Hud._fmt(999), "999")
	check_eq(Hud._fmt(12340), "12 340")
	check_eq(Hud._fmt(1234567), "1 234 567")


func test_sound_synthesis() -> void:
	var w := Sfx._tone([[440.0, 440.0, 0.1], [880.0, 440.0, 0.05]], "square", 0.5)
	check_eq(w.data.size(), (int(Sfx.RATE * 0.1) + int(Sfx.RATE * 0.05)) * 2, "16-bit mono samples")
	var peak := 0
	for i in range(0, w.data.size(), 2):
		peak = maxi(peak, absi(w.data.decode_s16(i)))
	check(peak > 8000 and peak <= 32767 / 2 + 1, "volume applied (peak %d)" % peak)
