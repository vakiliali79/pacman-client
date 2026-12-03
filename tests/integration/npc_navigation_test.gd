extends TestCase
## NPC navigation regressions (Phase 2 stabilisation): AI pacs (SimpleBot)
## and ghosts must keep making progress on every maze, difficulty and mode.
## NavMonitor flags actors that stop moving, circle over a few tiles, or
## fail to leave the ghost house.


static func _game(mode: int, difficulty: int, pacs: int, seed_value: int, legacy: bool = false, maze: int = 0) -> Dictionary:
	var mc := MatchConfig.new()
	mc.mode = mode
	mc.ruleset = Difficulty.ruleset(mode, difficulty)
	mc.seed = seed_value
	mc.player_count = pacs
	var sim: Simulation
	if mode == MatchConfig.MODE_CLASSIC:
		sim = Simulation.new(mc, ClassicMazes.maze(maze), func(i: int) -> LevelData: return ClassicMazes.maze(i + maze))
	else:
		sim = LevelCatalog.new_simulation(mc, TestMazes.REF_ARENA_8P)
	var bots: Array[SimpleBot] = []
	for i in pacs:
		var b := SimpleBot.with_skill(difficulty, seed_value * 31 + i)
		b.stable_nav = not legacy
		bots.append(b)
	return {"sim": sim, "bots": bots}


static func _run(g: Dictionary, ticks: int, mon: NavMonitor) -> void:
	var sim: Simulation = g["sim"]
	var bots: Array[SimpleBot] = g["bots"]
	for t in ticks:
		if sim.state.ended:
			return
		var f := InputFrame.new(bots.size())
		for i in bots.size():
			f.set_dir(i, bots[i].decide(sim, i))
		sim.step(f)
		mon.observe(sim)


## Root cause 1: the bot plans from the next tile centre and the BFS never
## counts its start tile as a goal, so with an item on the tile ahead it
## planned past it and reversed before the pickup point, every tick.
## Arena 1v1 Easy, seed 1: pac 1 shuttled over 2-3 tiles at (8,17).
func test_item_on_tile_ahead_no_longer_shuttles() -> void:
	var legacy := NavMonitor.new("legacy")
	_run(_game(MatchConfig.MODE_ARENA_FFA, Difficulty.EASY, 2, 1, true), 900, legacy)
	check(legacy.circling >= 1, "the Phase 2 bot reproduces the shuttle (%d)" % legacy.circling)
	var fixed := NavMonitor.new("fixed")
	var g := _game(MatchConfig.MODE_ARENA_FFA, Difficulty.EASY, 2, 1)
	_run(g, 900, fixed)
	check_eq(fixed.total(), 0, "no stuck NPC with the fix: %s" % [fixed.samples])
	for b: SimpleBot in g["bots"]:
		check_eq(b.stuck_detected, 0, "the bot never needed its stuck recovery")


## Root cause 2: after a reversal the pac re-crosses the centre behind it in
## the same tick, so the turn its route needs there could never be requested
## in time; planning from the next tile reversed it again, forever. Arena
## 1v7 Hard, seed 2: three bots shuttled across (8,17) for seconds.
func test_turn_after_reversal_is_taken_late() -> void:
	var fixed := NavMonitor.new("fixed")
	var g := _game(MatchConfig.MODE_ARENA_FFA, Difficulty.HARD, 8, 2)
	_run(g, 1800, fixed)
	check_eq(fixed.total(), 0, "no stuck NPC: %s" % [fixed.samples])
	var detected := 0
	for b: SimpleBot in g["bots"]:
		detected += b.stuck_detected
	check_eq(detected, 0, "no bot had to recover (before the late-turn fix: shuttling at tick 274)")


## Both Classic mazes (0 and 3 rivals), the Arena maze (1 and 7 bots), every
## difficulty, 2 minutes of game time each, restarting finished games.
## Ghosts are watched too (frozen, circling, stuck in the house).
func test_npcs_keep_moving_on_all_mazes_and_difficulties() -> void:
	var scan = load("res://tools/ai/stuck_scan.gd")
	var total := 0
	var bot_recoveries := 0
	var configs: Array[Dictionary] = scan.configs()
	check_eq(configs.size(), 18, "3 difficulties x (2 mazes x 2 Classic setups + 2 Arena setups)")
	for cfg in configs:
		var r: Dictionary = scan.run_config(cfg, 2 * 60 * Simulation.HZ)
		total += r["episodes"]
		bot_recoveries += r["bot_stuck_detected"]
		check_eq(r["episodes"], 0, "%s: %s" % [cfg["name"], r["samples"]])
	check_eq(total, 0, "no stuck episodes in 36 minutes of AI play")
	check_eq(bot_recoveries, 0, "no bot needed its stuck recovery")


## The safety net: a bot that stops making progress (here: its pac is held
## still because the simulation is not stepped) detects it, picks a detour
## tile at least RECOVER_MIN_DIST away and walks there through the maze -
## one tick of normal movement at a time, no jumps.
func test_stuck_bot_detects_and_walks_out() -> void:
	var mc := MatchConfig.new()
	mc.mode = MatchConfig.MODE_ARENA_FFA
	mc.ruleset = Difficulty.ruleset(mc.mode, Difficulty.NORMAL)
	mc.seed = 7
	mc.player_count = 1
	mc.ghost_count = 0
	var sim := LevelCatalog.new_simulation(mc, TestMazes.REF_ARENA_8P)
	var bot := SimpleBot.navigator(7)
	for i in SimpleBot.STUCK_STILL + 2:
		bot.decide(sim, 0)   # the pac never moves: no step
	check_eq(bot.stuck_detected, 1, "stuck detected after %d ticks without movement" % SimpleBot.STUCK_STILL)
	check(bot.is_recovering(), "recovery started")
	var lvl := sim.level
	var p := sim.state.pacs[0]
	var max_step := mc.ruleset.pac_speed
	var px := Movement.world_x(p)
	var py := Movement.world_y(p)
	var ticks := 0
	while bot.is_recovering() and ticks < SimpleBot.RECOVER_TICKS:
		var f := InputFrame.new(1)
		f.set_dir(0, bot.decide(sim, 0))
		sim.step(f)
		ticks += 1
		var nx := Movement.world_x(p)
		var ny := Movement.world_y(p)
		var w := lvl.width * Movement.TILE
		var h := lvl.height * Movement.TILE
		var dx := absi(nx - px)
		var dy := absi(ny - py)
		dx = mini(dx, w - dx)   # tunnel wrap
		dy = mini(dy, h - dy)
		check(dx + dy <= max_step, "tick %d: moved %d units, no jump (max %d)" % [ticks, dx + dy, max_step])
		px = nx
		py = ny
	check_eq(bot.recoveries_done, 1, "detour reached in %d ticks" % ticks)
	check(not bot.is_recovering(), "back to normal play")


## The determinism suite's reference controller keeps its exact Phase 0/1
## behaviour (the recorded golden hashes depend on it); every bot the game
## or the server creates has the navigation fixes.
func test_reference_bot_unchanged_game_bots_fixed() -> void:
	check(not SimpleBot.new().stable_nav, "SimpleBot.new() is the frozen reference")
	for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
		check(SimpleBot.with_skill(d, 1).stable_nav, "game bot %d" % d)
	check(SimpleBot.navigator(1).stable_nav, "server bot")
