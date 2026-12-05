extends TestCase
## Phase 4.1: pathing services (DistanceField, JunctionGraph) on the Classic,
## Small Arena and Large Arena maps.


static func _maps() -> Dictionary:
	return {
		"classic": ClassicMazes.maze(0),
		"small": TestMazes.arena_8p(),
		"large": LevelCatalog.first_level(LevelCatalog.ARENA_LARGE),
	}


static func _walkable(lvl: LevelData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in lvl.width * lvl.height:
		if lvl.is_walkable_tile(t):
			out.append(t)
	return out


static func _neighbours(lvl: LevelData, t: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for d in Dir.ORDER:
		if lvl.pac_dirs[t] & (1 << d) != 0:
			out.append(lvl.idx(t % lvl.width + Dir.DX[d], t / lvl.width + Dir.DY[d]))
	return out


## Every field is a valid BFS: 0 at the source, each other reached tile has a
## neighbour one closer and none more than one closer (wrap tunnels included).
func test_distance_fields_are_shortest_paths() -> void:
	for name: String in _maps():
		var lvl: LevelData = _maps()[name]
		var walk := _walkable(lvl)
		check(walk.size() > 50, "%s: walkable tiles" % name)
		for k in 6:
			var src := walk[(k * 97) % walk.size()]
			var f := DistanceField.from(lvl, src)
			check_eq(f[src], 0, "%s: source distance" % name)
			var bad := 0
			var unreached := 0
			for t in walk:
				if f[t] >= DistanceField.FAR:
					unreached += 1
					continue
				var best := DistanceField.FAR
				for j in _neighbours(lvl, t):
					best = mini(best, f[j])
				if t != src and best != f[t] - 1:
					bad += 1
			check_eq(bad, 0, "%s: BFS-consistent from %d" % [name, src])
			check_eq(unreached, 0, "%s: maze connected from %d" % [name, src])


func test_symmetry_and_cache_independence() -> void:
	for name: String in _maps():
		var lvl: LevelData = _maps()[name]
		var walk := _walkable(lvl)
		var a := walk[3]
		var b := walk[walk.size() - 5]
		check_eq(DistanceField.between(lvl, a, b), DistanceField.between(lvl, b, a), "%s: symmetric" % name)
		var cached := DistanceField.from(lvl, a)
		lvl.ai_cache.clear()
		check_eq(DistanceField.from(lvl, a), cached, "%s: same field with a cold cache" % name)
		check_eq(DistanceField.multi(lvl, PackedInt32Array([a]))[b], cached[b], "%s: multi with one source" % name)
		var m := DistanceField.multi(lvl, PackedInt32Array([a, b]))
		check_eq(m[a] + m[b], 0, "%s: multi-source zeros" % name)


func test_wrap_tunnel_distance() -> void:
	var lvl := ClassicMazes.maze(0)
	var found := false
	for y in lvl.height:
		var l := lvl.idx(0, y)
		var r := lvl.idx(lvl.width - 1, y)
		if lvl.pac_dirs[l] & (1 << Dir.LEFT) != 0:
			found = true
			check_eq(DistanceField.between(lvl, l, r), 1, "tunnel row %d wraps" % y)
	check(found, "Classic maze has a wrap tunnel")


func test_nearest_walkable() -> void:
	for name: String in _maps():
		var lvl: LevelData = _maps()[name]
		var t := _walkable(lvl)[10]
		check_eq(DistanceField.nearest_walkable(lvl, t % lvl.width, t / lvl.width), t, "%s: a walkable tile is its own nearest" % name)
		for c in [[0, 0], [lvl.width - 1, 0], [0, lvl.height - 1], [lvl.width - 1, lvl.height - 1], [-5, 999]]:
			var n := DistanceField.nearest_walkable(lvl, c[0], c[1])
			check(n >= 0 and lvl.is_walkable_tile(n), "%s: corner %s snaps to a walkable tile" % [name, c])


func test_junction_graph() -> void:
	for name: String in _maps():
		var lvl: LevelData = _maps()[name]
		var jg := JunctionGraph.of(lvl)
		check(JunctionGraph.of(lvl) == jg, "%s: graph cached" % name)
		check(jg.junctions.size() > 4, "%s: junctions found (%d)" % [name, jg.junctions.size()])
		for j in jg.junctions:
			check(JunctionGraph.exits(lvl, j) >= 3, "%s: junction %d has 3+ exits" % [name, j])
		var bad := 0
		for j in jg.junctions:
			for d in Dir.ORDER:
				var w := jg.walk(lvl, j, d)
				if lvl.pac_dirs[j] & (1 << d) == 0:
					if w[1] != 0:
						bad += 1
					continue
				var end := w[0]
				if w[1] < 1 or (jg.is_junction[end] == 0 and JunctionGraph.exits(lvl, end) != 1):
					bad += 1
		check_eq(bad, 0, "%s: corridors end at junctions or dead ends" % name)


## Cost on the Large map: a cold field, and a tick's worth of lookups for
## 8 pacs and 6 ghosts once warm. Printed, with a loose ceiling.
func test_cost_large_map() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	lvl.ai_cache.clear()
	var walk := _walkable(lvl)
	var t0 := Time.get_ticks_usec()
	for k in 20:
		DistanceField.from(lvl, walk[k * 31 % walk.size()])
	var cold := (Time.get_ticks_usec() - t0) / 20.0
	t0 = Time.get_ticks_usec()
	var s := 0
	for k in 1000:
		for p in 8:
			s += DistanceField.from(lvl, walk[p * 31 % walk.size()])[walk[k % walk.size()]]
	var warm := (Time.get_ticks_usec() - t0) / 1000.0
	print("    pathing cost (Large %dx%d): cold field %.0f us, 8 warm lookups %.1f us" % [lvl.width, lvl.height, cold, warm])
	check(cold < 20000.0, "a cold field under 20 ms headless")
	check(s > 0)
