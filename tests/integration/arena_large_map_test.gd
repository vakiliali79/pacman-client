extends TestCase
## Phase 3.2: the Large Arena map arena:large_v1 (docs/phase3-design.md
## sections 2.2 and 2.3). Every layout rule is checked on the level the game
## loads (LevelCatalog), not on the ASCII text.

const REF := "arena:large_v1"
const CHECKSUM := "760855754e93546c"
const W := 29
const H := 37
const PELLETS := 400
const POWER := 8
const MIN_SPAWN_DIST := 8
const MIN_EXIT_DIST := 10
const NEAR_STEPS := 12
const MAX_NEAR_SPREAD := 0.15
const MAX_JUNCTION_GAP := 6
const BASELINE := "res://results/phase3/baseline_capture.json"

const SPAWNS: Array[Vector2i] = [
	Vector2i(4, 12), Vector2i(24, 24), Vector2i(24, 12), Vector2i(4, 24),
	Vector2i(10, 8), Vector2i(18, 28), Vector2i(18, 8), Vector2i(10, 28),
]
const GHOST_SPAWNS: Array[Vector2i] = [Vector2i(14, 17), Vector2i(12, 18), Vector2i(14, 18), Vector2i(16, 18)]
const GATE := Vector2i(14, 16)
const HOUSE_EXIT := Vector2i(14, 15)
const HOUSE_ROWS: Array[int] = [16, 17, 18, 19]
const TUNNEL_ROWS: Array[int] = [10, 26]
const BONUS := Vector2i(14, 20)
const POWER_ORBS: Array[Vector2i] = [
	Vector2i(1, 2), Vector2i(27, 2), Vector2i(7, 9), Vector2i(21, 9),
	Vector2i(7, 27), Vector2i(21, 27), Vector2i(1, 34), Vector2i(27, 34),
]


func _lvl() -> LevelData:
	return LevelCatalog.first_level(REF)


static func _xy(lvl: LevelData, i: int) -> Vector2i:
	return Vector2i(i % lvl.width, i / lvl.width)


## BFS step distances for pacs (walls and the gate block; edges wrap).
static func _dist(lvl: LevelData, from: int) -> PackedInt32Array:
	var d := PackedInt32Array()
	d.resize(lvl.width * lvl.height)
	d.fill(-1)
	d[from] = 0
	var q := PackedInt32Array([from])
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		for dir in Dir.ORDER:
			var x := c % lvl.width + Dir.DX[dir]
			var y := c / lvl.width + Dir.DY[dir]
			var j := lvl.idx(x, y)
			if d[j] < 0 and lvl.is_open(x, y):
				d[j] = d[c] + 1
				q.append(j)
	return d


static func _item_tiles(lvl: LevelData) -> Array[int]:
	var out: Array[int] = []
	for i in lvl.items.size():
		if lvl.items[i] != LevelData.ITEM_NONE:
			out.append(i)
	return out


func test_dimensions_checksum_and_items() -> void:
	var lvl := _lvl()
	check(lvl != null, "arena:large_v1 resolves")
	check_eq(LevelCatalog.ARENA_LARGE, REF)
	check_eq([lvl.width, lvl.height], [W, H], "29 x 37")
	check_eq(lvl.checksum(), CHECKSUM, "frozen layout checksum")
	var pellets := 0
	var power := 0
	for v in lvl.items:
		pellets += 1 if v == LevelData.ITEM_PELLET else 0
		power += 1 if v == LevelData.ITEM_POWER else 0
	check_eq(pellets, PELLETS, "pellets")
	check_eq(power, POWER, "power orbs")
	check_eq(LevelCatalog.max_players(REF), 8, "max players")
	check(not LevelCatalog.source(REF).is_valid(), "single-level set (no reload)")
	check(ReplayVerifier.new().level_resolver.call(REF).checksum() == CHECKSUM, "the replay verifier resolves the ref")
	check(LevelCatalog.first_level("arena:large_v2") == null, "unknown arena ref is not substituted")
	check(LevelCatalog.first_level("arena:large_v1b") == null, "no 27 x 33 fallback map exists")


func test_loading_is_deterministic_and_mirrored() -> void:
	var a := _lvl()
	var b := ArenaMazes.large_v1()
	check_eq(a.checksum(), b.checksum())
	check_eq(a.tiles, b.tiles)
	check_eq(a.items, b.items)
	check_eq(a.pac_spawns, b.pac_spawns)
	check_eq(a.ghost_spawns, b.ghost_spawns)
	check_eq([a.bonus_tile, a.house_exit, a.house_target], [b.bonus_tile, b.house_exit, b.house_target])
	check_eq(a.tunnel, b.tunnel)
	check_eq(a.pac_reachable, b.pac_reachable)
	var mirrored := true
	for y in a.height:
		for x in a.width:
			var i := a.idx(x, y)
			var m := a.idx(a.width - 1 - x, y)
			mirrored = mirrored and a.tiles[i] == a.tiles[m] and a.items[i] == a.items[m]
	check(mirrored, "tiles and items mirrored left/right")


func test_spawn_positions() -> void:
	var lvl := _lvl()
	check_eq(lvl.pac_spawns.size(), 8, "8 pac spawns")
	var seen := {}
	for slot in lvl.pac_spawns.size():
		var s := lvl.pac_spawns[slot]
		check_eq(_xy(lvl, s), SPAWNS[slot], "slot %d spawn" % slot)
		check(lvl.tiles[s] == LevelData.PATH and lvl.pac_reachable[s] == 1, "slot %d open and reachable" % slot)
		check_eq(lvl.items[s], LevelData.ITEM_NONE, "slot %d starts on an empty tile" % slot)
		check(not seen.has(s), "slot %d unique" % slot)
		seen[s] = true
	check_eq(lvl.ghost_spawns.size(), 4, "4 ghost spawns")
	for k in lvl.ghost_spawns.size():
		var g := lvl.ghost_spawns[k]
		check_eq(_xy(lvl, g), GHOST_SPAWNS[k], "ghost spawn %d" % k)
		check(lvl.pac_reachable[g] == 0, "ghost spawn %d is inside the house" % k)
	check_eq(_xy(lvl, lvl.house_target), GHOST_SPAWNS[0], "eaten ghosts return to the first house tile")
	# the simulation puts slot i on spawn i (1 + 7, mode 2)
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	cfg.player_count = 8
	var sim := LevelCatalog.new_simulation(cfg, REF)
	for slot in 8:
		check_eq(Vector2i(sim.state.pacs[slot].tx, sim.state.pacs[slot].ty), SPAWNS[slot], "sim slot %d" % slot)


func test_minimum_spawn_separation() -> void:
	var lvl := _lvl()
	var min_pair := 1 << 30
	var min_exit := 1 << 30
	for i in lvl.pac_spawns.size():
		var d := _dist(lvl, lvl.pac_spawns[i])
		for j in lvl.pac_spawns.size():
			if i != j:
				check(d[lvl.pac_spawns[j]] >= MIN_SPAWN_DIST, "spawns %d-%d: %d steps" % [i, j, d[lvl.pac_spawns[j]]])
				min_pair = mini(min_pair, d[lvl.pac_spawns[j]])
		check(d[lvl.house_exit] >= MIN_EXIT_DIST, "spawn %d to the house exit: %d" % [i, d[lvl.house_exit]])
		min_exit = mini(min_exit, d[lvl.house_exit])
	check_eq(min_pair, 10, "measured minimum spawn separation")
	check_eq(min_exit, 11, "measured minimum distance to the house exit")


func test_every_item_reachable_and_maze_connected() -> void:
	var lvl := _lvl()
	var d := _dist(lvl, lvl.pac_spawns[0])
	var items := _item_tiles(lvl)
	check_eq(items.size(), PELLETS + POWER)
	for t in items:
		check(d[t] >= 0, "item at %s reachable" % _xy(lvl, t))
	# connected: every open tile outside the ghost house is reachable from every spawn
	var house := _house_interior(lvl)
	var open_outside := 0
	for i in lvl.tiles.size():
		if lvl.tiles[i] == LevelData.PATH and not house.has(i):
			open_outside += 1
			check(d[i] >= 0 and lvl.pac_reachable[i] == 1, "open tile %s connected" % _xy(lvl, i))
	check_eq(open_outside, 455, "walkable tiles for pacs")
	for s in lvl.pac_spawns:
		var ds := _dist(lvl, s)
		var n := 0
		for i in ds.size():
			n += 1 if ds[i] >= 0 else 0
		check_eq(n, open_outside, "the whole maze is reachable from spawn %s" % _xy(lvl, s))


## Open tiles enclosed by the house walls (reachable from the ghost spawns
## without the gate).
static func _house_interior(lvl: LevelData) -> Dictionary:
	var out := {}
	var q: Array[int] = []
	for g in lvl.ghost_spawns:
		out[g] = true
		q.append(g)
	while not q.is_empty():
		var c: int = q.pop_back()
		for dir in Dir.ORDER:
			var j := lvl.idx(c % lvl.width + Dir.DX[dir], c / lvl.width + Dir.DY[dir])
			if lvl.tiles[j] == LevelData.PATH and not out.has(j):
				out[j] = true
				q.append(j)
	return out


func test_ghost_house_and_gate() -> void:
	var lvl := _lvl()
	var gates: Array[Vector2i] = []
	for i in lvl.tiles.size():
		if lvl.tiles[i] == LevelData.GATE:
			gates.append(_xy(lvl, i))
	check_eq(gates, [GATE] as Array[Vector2i], "exactly one gate")
	check(lvl.has_house(), "house found")
	check_eq(_xy(lvl, lvl.house_exit), HOUSE_EXIT, "house exit just above the gate")
	var house := _house_interior(lvl)
	check_eq(house.size(), 10, "house interior: 10 tiles (4 ghost spawns + 6 empty)")
	for i in house:
		var p := _xy(lvl, i)
		check(p.y in [17, 18] and p.x >= 12 and p.x <= 16, "interior %s inside the box" % p)
		check(lvl.pac_reachable[i] == 0, "pacs cannot enter at %s" % p)
		check(lvl.dist_to_exit[i] < LevelData.FAR, "ghosts leave from %s" % p)
		check(lvl.dist_to_house[i] < LevelData.FAR, "eaten ghosts reach home from %s" % p)
	# the box: walls on x 11..17 of rows 16 and 19 (gate excepted), x 11 and 17 of rows 17-18
	for x in range(11, 18):
		check(lvl.tiles[lvl.idx(x, 19)] == LevelData.WALL, "bottom wall %d" % x)
		if x != GATE.x:
			check(lvl.tiles[lvl.idx(x, 16)] == LevelData.WALL, "top wall %d" % x)
	for y in [17, 18]:
		check(lvl.tiles[lvl.idx(11, y)] == LevelData.WALL and lvl.tiles[lvl.idx(17, y)] == LevelData.WALL, "side walls row %d" % y)
	# pacs cannot pass the gate; ghosts can
	check(not lvl.is_passable(GATE.x, GATE.y, false) and lvl.is_passable(GATE.x, GATE.y, true), "gate rules")
	# in a real match every ghost leaves the house
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	cfg.player_count = 2
	cfg.seed = 3202
	var sim := LevelCatalog.new_simulation(cfg, REF)
	var left := {}
	for t in 1200:
		sim.step(InputFrame.new(2))
		for g in sim.state.ghosts:
			if lvl.pac_reachable[lvl.idx(g.tx, g.ty)] == 1:
				left[g.id] = true
	check_eq(left.size(), 4, "all 4 ghosts left the house within 40 s")


func test_tunnels_both_directions() -> void:
	var lvl := _lvl()
	var rows: Array[int] = []
	for y in lvl.height:
		if lvl.is_open(0, y) and lvl.is_open(lvl.width - 1, y):
			rows.append(y)
	check_eq(rows, TUNNEL_ROWS, "two horizontal wrap tunnels")
	for x in lvl.width:
		check(not (lvl.is_open(x, 0) and lvl.is_open(x, lvl.height - 1)), "no vertical wrap at x=%d" % x)
	for y in rows:
		check(not y in HOUSE_ROWS, "tunnel row %d is not a house row" % y)
		for x in [0, 1, 2, 26, 27, 28]:
			check_eq(lvl.tunnel[lvl.idx(x, y)], 1, "tunnel speed zone (%d, %d)" % [x, y])
		check_eq(lvl.tunnel[lvl.idx(3, y)], 0, "tunnel zone ends at x=2")
		# leftwards: x 1 -> 0 -> 28 -> 27
		check_eq(_walk(lvl, Vector2i(1, y), Dir.LEFT, 3), [Vector2i(0, y), Vector2i(28, y), Vector2i(27, y)], "row %d right-to-left wrap" % y)
		# rightwards: x 27 -> 28 -> 0 -> 1
		check_eq(_walk(lvl, Vector2i(27, y), Dir.RIGHT, 3), [Vector2i(28, y), Vector2i(0, y), Vector2i(1, y)], "row %d left-to-right wrap" % y)
	# a pac driven by input through the full simulation, both ways (row 10)
	for case in [[Vector2i(2, 10), Dir.LEFT, Vector2i(26, 10)], [Vector2i(26, 10), Dir.RIGHT, Vector2i(2, 10)]]:
		var cfg := MatchConfig.new()
		cfg.mode = MatchConfig.MODE_ARENA_TIMED
		cfg.player_count = 1
		cfg.ghost_count = 1
		var sim := LevelCatalog.new_simulation(cfg, REF)
		var p := sim.state.pacs[0]
		Movement.place_at(p, sim.level, sim.level.idx(case[0].x, case[0].y))
		p.dir = case[1]
		var seen: Array[Vector2i] = []
		for t in 90:
			var f := InputFrame.new(1)
			f.set_dir(0, case[1])
			sim.step(f)
			var at := Vector2i(p.tx, p.ty)
			if seen.is_empty() or seen[-1] != at:
				seen.append(at)
			if at == case[2]:
				break
		check(case[2] in seen, "sim pac from %s reached %s through the tunnel: %s" % [case[0], case[2], seen])
		check(Vector2i(0, 10) in seen and Vector2i(28, 10) in seen, "crossed the edge")
		for at in seen:
			check_eq(at.y, 10, "stayed on the tunnel row")


## Moves an actor tile by tile and returns the tiles it reaches.
static func _walk(lvl: LevelData, from: Vector2i, dir: int, tiles: int) -> Array[Vector2i]:
	var a := PacState.new()
	Movement.place_at(a, lvl, lvl.idx(from.x, from.y))
	a.dir = dir
	a.want = dir
	var out: Array[Vector2i] = []
	for k in tiles:
		var left := Movement.TILE
		while left > 0:
			var before := left
			left = Movement.advance(a, lvl, left)
			if left == before:
				break
		out.append(Vector2i(a.tx, a.ty))
	return out


func test_power_orbs() -> void:
	var lvl := _lvl()
	var got: Array[Vector2i] = []
	for i in lvl.items.size():
		if lvl.items[i] == LevelData.ITEM_POWER:
			got.append(_xy(lvl, i))
	got.sort()
	var want := POWER_ORBS.duplicate()
	want.sort()
	check_eq(got, want, "8 power orbs at the frozen positions")
	var top := 0
	for p in got:
		top += 1 if p.y < 18 else 0
		check(p.x != 14, "orb %s is not on the centre line" % p)
	check_eq(top, 4, "4 orbs in each vertical half (and 4 per side by mirroring)")


func test_spawn_fairness_and_item_distribution() -> void:
	var lvl := _lvl()
	var items := _item_tiles(lvl)
	var near: Array[int] = []
	for s in lvl.pac_spawns:
		var d := _dist(lvl, s)
		var n := 0
		for t in items:
			n += 1 if d[t] >= 0 and d[t] <= NEAR_STEPS else 0
		near.append(n)
	var lo: int = near.min()
	var hi: int = near.max()
	check(float(hi - lo) <= MAX_NEAR_SPREAD * lo, "items within 12 steps differ by <= 15 %%: %s" % [near])
	check_eq(near, [100, 100, 100, 100, 98, 98, 98, 98] as Array[int], "measured per slot (spread 2 %)")
	# quadrant distribution (left/right equal by mirroring; top/bottom within 15 %)
	var quad := [0, 0, 0, 0]
	for t in items:
		var p := _xy(lvl, t)
		if p.x == 14 or p.y == 18:
			continue
		quad[(1 if p.x > 14 else 0) + (2 if p.y > 18 else 0)] += 1
	check_eq(quad[0], quad[1], "top: left = right")
	check_eq(quad[2], quad[3], "bottom: left = right")
	check(absi(quad[0] - quad[2]) <= MAX_NEAR_SPREAD * mini(quad[0], quad[2]), "top/bottom within 15 %%: %s" % [quad])
	# nearest-spawn territory per slot (ties shared): spread within 15 %
	var dists: Array[PackedInt32Array] = []
	for s in lvl.pac_spawns:
		dists.append(_dist(lvl, s))
	var share: Array[float] = []
	share.resize(8)
	share.fill(0.0)
	for t in items:
		var best := 1 << 30
		var who: Array[int] = []
		for k in 8:
			if dists[k][t] < best:
				best = dists[k][t]
				who = [k]
			elif dists[k][t] == best:
				who.append(k)
		for k in who:
			share[k] += 1.0 / who.size()
	var smin: float = share.min()
	var smax: float = share.max()
	check((smax - smin) <= MAX_NEAR_SPREAD * smin, "nearest-spawn territory within 15 %%: %s" % [share])


func test_no_dead_ends_no_open_2x2_and_junction_spacing() -> void:
	var lvl := _lvl()
	var junctions := 0
	for i in lvl.tiles.size():
		if lvl.pac_reachable[i] == 0:
			continue
		var p := _xy(lvl, i)
		check(lvl.degree(p.x, p.y) >= 2, "dead end at %s" % p)
		if lvl.degree(p.x, p.y) >= 3:
			junctions += 1
		var block := true
		for o in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			block = block and lvl.pac_reachable[lvl.idx(p.x + o.x, p.y + o.y)] == 1
		check(not block, "open 2 x 2 block at %s" % p)
	check_eq(junctions, 88, "junctions")
	# walk every corridor from every junction to the next junction
	var worst := 0
	for i in lvl.tiles.size():
		if lvl.pac_reachable[i] == 0 or lvl.degree(i % lvl.width, i / lvl.width) < 3:
			continue
		for dir in Dir.ORDER:
			var prev := i
			var cur := lvl.idx(i % lvl.width + Dir.DX[dir], i / lvl.width + Dir.DY[dir])
			if lvl.tiles[cur] != LevelData.PATH:
				continue
			var steps := 1
			while lvl.degree(cur % lvl.width, cur / lvl.width) < 3 and steps < 100:
				var nxt := -1
				for d2 in Dir.ORDER:
					var j := lvl.idx(cur % lvl.width + Dir.DX[d2], cur / lvl.width + Dir.DY[d2])
					if j != prev and lvl.tiles[j] == LevelData.PATH:
						nxt = j
				prev = cur
				cur = nxt
				steps += 1
			worst = maxi(worst, steps)
	check(worst <= MAX_JUNCTION_GAP, "junctions at most 6 steps apart (worst %d)" % worst)
	check_eq(worst, 6, "measured worst junction gap")


func test_bonus_tile_under_the_house() -> void:
	var lvl := _lvl()
	check_eq(_xy(lvl, lvl.bonus_tile), BONUS)
	check(lvl.pac_reachable[lvl.bonus_tile] == 1, "bonus tile reachable")
	check_eq(lvl.items[lvl.bonus_tile], LevelData.ITEM_NONE, "bonus tile has no pellet")
	check(BONUS.y > HOUSE_ROWS[-1] and BONUS.x == GATE.x, "directly under the house")


## Classic and the existing test mazes keep the checksums recorded in 3.0.
func test_existing_maps_unchanged() -> void:
	var levels: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))["levels"]
	for ref in [TestMazes.REF_ARENA_8P, TestMazes.REF_ARENA_SMALL, TestMazes.REF_OPEN_ARENA, LevelCatalog.CLASSIC]:
		check_eq(LevelCatalog.first_level(ref).checksum(), levels[ref]["checksum"], ref)
	check_eq(ClassicMazes.maze(1).checksum(), levels["classic_maze_b"]["checksum"], "classic maze B")
	check_eq(GameSetup.arena(Difficulty.NORMAL, 7).level_ref, TestMazes.REF_ARENA_8P, "Arena setup still uses the Small map")
