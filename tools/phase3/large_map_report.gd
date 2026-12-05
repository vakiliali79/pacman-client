extends SceneTree
## Phase 3.2 measurements for the Large Arena map (docs/phase3-design.md
## sections 2.1, 2.2, 2.4 and 7.2 step 3.2):
##
##   godot --headless -s tools/phase3/large_map_report.gd -- --out=FILE.json [--seeds=10]
##
##  1. map metrics of arena:large_v1 (size, checksum, items, spawns,
##     distances, fairness, junction spacing, tunnels)
##  2. tile scale: the Classic reference cell measured in the real GameScreen
##     layout at 1220 x 2712 and 720 x 1600, portrait and landscape, with and
##     without the D-pad; the Large map at that cell (map size, visible tiles,
##     which camera axes would follow, look-ahead). Presentation only: the
##     camera itself is step 3.4b and is not implemented here.
##  3. clear-time measurement: seeds x {1 + 1, 1 + 3, 1 + 7} x 3 difficulties
##     in mode 2 on arena:large_v1 with the shipped game bots
##     (SimpleBot.with_skill, every slot at the match difficulty); Small Arena
##     (mode 1, test:arena_8p) with the same drivers for comparison.
## Deterministic except the "tile_scale" section, which depends only on the
## layout code. No files other than --out are written.

const REF := "arena:large_v1"
const PROFILES := [
	["xiaomi_portrait", Vector2i(1220, 2712)], ["xiaomi_landscape", Vector2i(2712, 1220)],
	["720x1600_portrait", Vector2i(720, 1600)], ["720x1600_landscape", Vector2i(1600, 720)],
]
const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	var seeds := 10
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seeds="):
			seeds = int(a.trim_prefix("--seeds="))
	var r := {
		"phase": "3.2 Large Arena map",
		"engine": Engine.get_version_info()["string"],
		"arch": Engine.get_architecture_name(),
		"map": map_metrics(LevelCatalog.first_level(REF)),
		"tile_scale": await _tile_scale(),
		"clear_time": clear_time(seeds),
	}
	var text := JSON.stringify(r, "  ", true)
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(text + "\n")
	print(text)
	quit(0)


# --- 1. map metrics ---------------------------------------------------------------

static func _xy(lvl: LevelData, i: int) -> Array:
	return [i % lvl.width, i / lvl.width]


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


static func map_metrics(lvl: LevelData) -> Dictionary:
	var pellets := 0
	var power := 0
	var items: Array[int] = []
	var power_at: Array = []
	for i in lvl.items.size():
		if lvl.items[i] == LevelData.ITEM_PELLET:
			pellets += 1
			items.append(i)
		elif lvl.items[i] == LevelData.ITEM_POWER:
			power += 1
			items.append(i)
			power_at.append(_xy(lvl, i))
	var walkable := 0
	var junctions := 0
	var dead_ends := 0
	var open_2x2 := 0
	for i in lvl.tiles.size():
		if lvl.pac_reachable[i] == 0:
			continue
		walkable += 1
		var x := i % lvl.width
		var y := i / lvl.width
		var deg := lvl.degree(x, y)
		junctions += 1 if deg >= 3 else 0
		dead_ends += 1 if deg < 2 else 0
		if lvl.pac_reachable[lvl.idx(x + 1, y)] == 1 and lvl.pac_reachable[lvl.idx(x, y + 1)] == 1 and lvl.pac_reachable[lvl.idx(x + 1, y + 1)] == 1:
			open_2x2 += 1
	var dists: Array[PackedInt32Array] = []
	for s in lvl.pac_spawns:
		dists.append(_dist(lvl, s))
	var spawns: Array = []
	var min_pair := 1 << 30
	for k in lvl.pac_spawns.size():
		var nearest := 1 << 30
		for j in lvl.pac_spawns.size():
			if j != k:
				nearest = mini(nearest, dists[k][lvl.pac_spawns[j]])
		min_pair = mini(min_pair, nearest)
		var near := 0
		for t in items:
			near += 1 if dists[k][t] >= 0 and dists[k][t] <= 12 else 0
		spawns.append({"slot": k, "tile": _xy(lvl, lvl.pac_spawns[k]), "nearest_spawn_steps": nearest,
				"house_exit_steps": dists[k][lvl.house_exit], "items_within_12": near})
	# nearest-spawn territory (ties shared)
	var share: Array[float] = []
	share.resize(lvl.pac_spawns.size())
	share.fill(0.0)
	for t in items:
		var best := 1 << 30
		var who: Array[int] = []
		for k in dists.size():
			if dists[k][t] < best:
				best = dists[k][t]
				who = [k]
			elif dists[k][t] == best:
				who.append(k)
		for k in who:
			share[k] += 1.0 / who.size()
	var near_counts: Array = spawns.map(func(s: Dictionary) -> int: return s["items_within_12"])
	var quad := [0, 0, 0, 0]
	var cx := lvl.width / 2
	var cy := lvl.height / 2
	for t in items:
		var x := t % lvl.width
		var y := t / lvl.width
		if x != cx and y != cy:
			quad[(1 if x > cx else 0) + (2 if y > cy else 0)] += 1
	var tunnel_rows: Array = []
	for y in lvl.height:
		if lvl.is_open(0, y) and lvl.is_open(lvl.width - 1, y):
			tunnel_rows.append(y)
	var ghosts: Array = []
	for g in lvl.ghost_spawns:
		ghosts.append(_xy(lvl, g))
	var rows: Array = []
	for y in lvl.height:
		var line := ""
		for x in lvl.width:
			var i := lvl.idx(x, y)
			var c := "#" if lvl.tiles[i] == LevelData.WALL else ("-" if lvl.tiles[i] == LevelData.GATE else "_")
			if lvl.items[i] == LevelData.ITEM_PELLET: c = "."
			elif lvl.items[i] == LevelData.ITEM_POWER: c = "o"
			if i in lvl.pac_spawns: c = str(Array(lvl.pac_spawns).find(i))
			elif i in lvl.ghost_spawns: c = "G"
			elif i == lvl.bonus_tile: c = "B"
			if lvl.tiles[i] == LevelData.WALL and lvl.pac_reachable[i] == 0 and c == "#":
				c = "#"
			line += c
		rows.append(line)
	return {
		"ref": REF, "size": [lvl.width, lvl.height], "checksum": lvl.checksum(),
		"items": items.size(), "pellets": pellets, "power_orbs": power, "power_orb_tiles": power_at,
		"walkable_tiles": walkable, "junctions": junctions, "dead_ends": dead_ends, "open_2x2": open_2x2,
		"tunnel_rows": tunnel_rows, "gate": _xy(lvl, Array(lvl.tiles).find(LevelData.GATE)),
		"house_exit": _xy(lvl, lvl.house_exit), "ghost_spawns": ghosts, "bonus_tile": _xy(lvl, lvl.bonus_tile),
		"spawns": spawns, "min_spawn_separation": min_pair,
		"items_within_12_spread": float(near_counts.max() - near_counts.min()) / float(near_counts.min()),
		"territory_items": share, "territory_spread": (share.max() - share.min()) / share.min(),
		"quadrant_items_tl_tr_bl_br": quad,
		"ascii": rows,
	}


# --- 2. tile scale -----------------------------------------------------------------

func _tile_scale() -> Dictionary:
	var res := {}
	var lvl := LevelCatalog.first_level(REF)
	var saved := GameSettings.controls
	for p in PROFILES:
		for dpad in [true, false]:
			root.size = p[1]
			var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
			gs.setup = GameSetup.classic(Difficulty.NORMAL, 3)
			root.add_child(gs)
			for i in 3:
				await process_frame
			GameSettings.controls = GameSettings.CONTROLS_SWIPE_DPAD if dpad else GameSettings.CONTROLS_SWIPE
			gs._layout()
			var canvas := gs.get_viewport_rect().size
			var avail := _play_area(canvas, dpad)
			var cell: float = gs.view.cell
			var scale := float(p[1].x) / canvas.x
			var classic_check := floorf(minf(avail.x / 21.0, avail.y / 24.0))
			var map_px := Vector2(lvl.width, lvl.height) * cell
			var visible := Vector2(minf(avail.x / cell, lvl.width), minf(avail.y / cell, lvl.height))
			var follow_x := map_px.x > avail.x
			var follow_y := map_px.y > avail.y
			res["%s_%s" % [p[0], "dpad" if dpad else "swipe"]] = {
				"window_px": [p[1].x, p[1].y], "canvas": [canvas.x, canvas.y], "stretch_scale": snappedf(scale, 0.001),
				"play_area_canvas": [avail.x, avail.y], "reference_cell_canvas": cell,
				"reference_cell_check": classic_check == cell,
				"tile_physical_px": snappedf(cell * scale, 0.01),
				"large_map_canvas": [map_px.x, map_px.y], "visible_tiles": [snappedf(visible.x, 0.01), snappedf(visible.y, 0.01)],
				"camera_follows_x": follow_x, "camera_follows_y": follow_y,
				"camera_travel_tiles": [snappedf(maxf(0.0, lvl.width - visible.x), 0.01), snappedf(maxf(0.0, lvl.height - visible.y), 0.01)],
				"look_ahead_tiles": [snappedf((visible.x - 1.0) / 2.0, 0.01), snappedf((visible.y - 1.0) / 2.0, 0.01)],
				"shrink_to_fit_cell_rejected": floorf(minf(avail.x / lvl.width, avail.y / lvl.height)),
			}
			gs.queue_free()
			await process_frame
	GameSettings.controls = saved
	return res


## The play area of GameScreen._layout() for a full-canvas safe area (no
## insets in headless runs). Cross-checked: floor(min(w / 21, h / 24)) must
## equal the cell the real layout chose for Classic ("reference_cell_check").
static func _play_area(vp: Vector2, dpad: bool) -> Vector2:
	if vp.x <= vp.y:
		var hud_h := 130.0
		var bottom := 0.0
		if dpad:
			bottom = minf(vp.x * 0.52, 330.0) + 24.0
		return Vector2(vp.x - 16, vp.y - hud_h - bottom - 8)
	var side := 260.0
	var right := 0.0
	if dpad:
		right = minf(vp.y * 0.55, 330.0) + 32.0
	return Vector2(vp.x - side - right - 8, vp.y - 16)


# --- 3. clear time -------------------------------------------------------------------

static func clear_time(seeds: int) -> Dictionary:
	var res := {"drivers": "SimpleBot.with_skill(difficulty, seed * 31 + slot) for every slot", "seeds": seeds, "large": {}, "small_arena": {}}
	for pacs in [2, 4, 8]:
		for d in ALL:
			var key := "%dp_%s" % [pacs, Difficulty.NAMES[d].to_lower()]
			res["large"][key] = _clear_runs(MatchConfig.MODE_ARENA_TIMED, REF, pacs, d, seeds, 3_200_000)
			res["small_arena"][key] = _clear_runs(MatchConfig.MODE_ARENA_FFA, TestMazes.REF_ARENA_8P, pacs, d, seeds, 3_200_000)
	return res


static func _clear_runs(mode: int, ref: String, pacs: int, d: int, seeds: int, base_seed: int) -> Dictionary:
	var ticks: Array = []
	var left: Array = []
	for k in seeds:
		var cfg := MatchConfig.new()
		cfg.mode = mode
		cfg.ruleset = Difficulty.ruleset(mode, d)
		cfg.seed = base_seed + pacs * 1000 + d * 100 + k
		cfg.player_count = pacs
		var sim := LevelCatalog.new_simulation(cfg, ref)
		var bots: Array[Controller] = []
		for i in pacs:
			bots.append(SimpleBot.with_skill(d, cfg.seed * 31 + i))
		var cleared := -1
		while not sim.state.ended and sim.state.tick < cfg.ruleset.match_ticks:
			var f := InputFrame.new(pacs)
			for i in pacs:
				f.set_dir(i, bots[i].decide(sim, i))
			sim.step(f)
			if sim.state.items_left == 0:
				cleared = sim.state.tick
				break
		ticks.append(cleared)
		left.append(sim.state.items_left)
	var done: Array = ticks.filter(func(t: int) -> bool: return t >= 0)
	done.sort()
	var secs: Array = done.map(func(t: int) -> float: return snappedf(t / 30.0, 0.1))
	return {"cleared": done.size(), "of": seeds, "clear_ticks": ticks, "items_left_if_not_cleared": left,
			"seconds_min": secs.front() if not secs.is_empty() else null,
			"seconds_median": secs[secs.size() / 2] if not secs.is_empty() else null,
			"seconds_max": secs.back() if not secs.is_empty() else null}
