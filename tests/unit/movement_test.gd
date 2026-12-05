extends TestCase

const MAZE: Array[String] = [
	"#####",
	"#P..#",
	"#.#.#",
	"_...G",
	"#####",
]


func _lvl() -> LevelData:
	return LevelData.from_ascii(PackedStringArray(MAZE))


func test_moves_and_stops_at_wall() -> void:
	var lvl := _lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(1, 1))
	a.want = Dir.RIGHT
	for i in 20:
		var left := 330
		while left > 0:
			var before := left
			left = Movement.advance(a, lvl, left)
			if left == before:
				break
	check_eq([a.tx, a.ty, a.prog], [3, 1, 0], "should stop against wall at (3,1)")


func test_reversal_is_immediate() -> void:
	var lvl := _lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(1, 1))
	a.want = Dir.RIGHT
	Movement.advance(a, lvl, 300)
	check_eq([a.tx, a.prog, a.dir], [1, 300, Dir.RIGHT])
	a.want = Dir.LEFT
	Movement.apply_reversal(a, lvl)
	check_eq([a.tx, a.prog, a.dir], [2, 1024 - 300, Dir.LEFT])


func test_buffered_turn_executes_at_centre() -> void:
	var lvl := _lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(1, 1))
	a.want = Dir.RIGHT
	Movement.advance(a, lvl, 1)   # start moving right
	a.want = Dir.DOWN             # (2,1)->(2,2) is a wall; (3,1)->(3,2) open
	var left := 2 * 1024
	while left > 0:
		left = Movement.advance(a, lvl, left)
	check_eq([a.tx, a.ty, a.dir], [3, 1, Dir.DOWN], "turn should wait for the first open junction")


func test_wraps_through_tunnel() -> void:
	var lvl := _lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(0, 3))
	a.want = Dir.LEFT
	var left := 1024
	while left > 0:
		left = Movement.advance(a, lvl, left)
	check_eq([a.tx, a.ty], [4, 3], "row 3 wraps from x=0 to x=4")


func test_nearest_tile_switches_at_half() -> void:
	var lvl := _lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(1, 1))
	a.want = Dir.RIGHT
	Movement.advance(a, lvl, 511)
	check_eq(Movement.nearest_tile(a, lvl), lvl.idx(1, 1))
	Movement.advance(a, lvl, 1)
	check_eq(Movement.nearest_tile(a, lvl), lvl.idx(2, 1))


## Corridor maze for cornering: junction at (3,1) with an opening downwards.
const CORNER: Array[String] = [
	"#######",
	"#P....#",
	"###.###",
	"###.###",
	"#######",
]


func _corner_lvl() -> LevelData:
	return LevelData.from_ascii(PackedStringArray(CORNER))


func test_late_turn_inside_window() -> void:
	var lvl := _corner_lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(3, 1))
	a.dir = Dir.RIGHT
	a.prog = 150                     # just passed the junction centre
	a.want = Dir.DOWN
	check_eq(Movement.try_late_turn(a, lvl, 200), Dir.RIGHT, "turn taken")
	check_eq([a.tx, a.ty, a.prog, a.dir], [3, 1, 150, Dir.DOWN], "distance past the centre continues downwards")


func test_late_turn_outside_window_is_refused() -> void:
	var lvl := _corner_lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(3, 1))
	a.dir = Dir.RIGHT
	a.prog = 201
	a.want = Dir.DOWN
	check_eq(Movement.try_late_turn(a, lvl, 200), Dir.NONE)
	check_eq([a.dir, a.want], [Dir.RIGHT, Dir.DOWN], "intent stays buffered")


func test_late_turn_needs_open_direction() -> void:
	var lvl := _corner_lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(2, 1))
	a.dir = Dir.RIGHT
	a.prog = 100
	a.want = Dir.DOWN                # (2,2) is a wall
	check_eq(Movement.try_late_turn(a, lvl, 200), Dir.NONE)


func test_turn_at_centre_keeps_leftover_budget() -> void:
	var lvl := _corner_lvl()
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(2, 1))
	a.dir = Dir.RIGHT
	a.prog = 900
	a.want = Dir.DOWN
	var left := 330
	while left > 0:
		var before := left
		left = Movement.advance(a, lvl, left)
		if left == before:
			break
	check_eq([a.tx, a.ty, a.dir, a.prog], [3, 1, Dir.DOWN, 330 - 124], "turning costs no distance")


func test_pacs_cannot_use_gate_but_ghosts_can() -> void:
	var lvl := LevelData.from_ascii(PackedStringArray(["#####", "#P..#", "##-##", "##G##", "#####"]))
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(2, 1))
	a.want = Dir.DOWN
	check_eq(Movement.advance(a, lvl, 500), 500, "pac blocked by gate")
	var g := GhostState.new()
	Movement.place_at(g, lvl, lvl.idx(2, 1))
	g.dir = Dir.DOWN
	check_eq(Movement.advance(g, lvl, 500, true), 0, "ghost passes the gate")
