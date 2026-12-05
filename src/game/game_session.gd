class_name GameSession
extends RefCounted
## Offline game driver: a fixed 30 Hz simulation step fed from a variable
## frame rate, plus the game flow around it (ready, pause, level clear, game
## over, restart) and replay recording. No rendering or Node access, so it
## runs unchanged in headless tests.
##
## Determinism: the simulation only sees InputFrames, one per tick, and every
## frame is recorded in the replay. Frame rate, pauses and interstitials
## change when ticks run, never what they compute.

signal ticked(events: Array[SimEvent])
signal phase_changed(phase: int)
## Emitted exactly once per match, when it ends (after the replay is saved).
signal match_ended(result: MatchResult)

enum Phase { READY, PLAYING, PAUSED, LEVEL_CLEAR, GAME_OVER }

const DT := 1.0 / Simulation.HZ
## Catch-up limit: after a long frame the game slows down instead of jumping.
const MAX_STEPS_PER_FRAME := 4
const READY_SECONDS := 1.5
const LEVEL_CLEAR_SECONDS := 2.2
const REPLAY_DIR := "user://replays"
const REPLAYS_KEPT := 20
const HUMAN := 0

var setup: GameSetup
var sim: Simulation
var replay: Replay
## Per slot; null = the human player.
var controllers: Array[Controller] = []
var phase: int = Phase.READY
var phase_time := 0.0                  ## seconds left in READY / LEVEL_CLEAR
var cleared_level := -1
var level_bonus := 0
var saved_replay_path := ""
## Final snapshot of the finished match (null while it runs). Set once.
var result: MatchResult = null
## Interpolation: actor positions before the last step (tx, ty, prog, dir per
## actor; pacs first, then ghosts).
var prev := PackedInt32Array()

# input
var _pending := Dir.NONE
var _pending_usec := 0
var _held := Dir.NONE

# timing
var _accum := 0.0
var _resume_to: int = Phase.PLAYING
var _alpha_frozen := 1.0

# diagnostics
var step_usec := 0
## Controller (bot) decision time of the last tick, microseconds.
var ai_usec := 0
var step_usec_avg := 0.0
var input_latency_ms_avg := 0.0
var input_latency_ms_max := 0.0
var inputs_applied := 0
var total_steps := 0


func _init(s: GameSetup) -> void:
	setup = s
	_build()


func _build() -> void:
	var cfg := MatchConfig.new()
	cfg.sim_version = setup.sim_version
	cfg.mode = setup.mode
	cfg.ruleset = Difficulty.ruleset(setup.mode, setup.difficulty, setup.sim_version)
	cfg.seed = setup.seed
	cfg.player_count = 1 + setup.ai_count
	cfg.ghost_count = setup.ghost_count
	sim = LevelCatalog.new_simulation(cfg, setup.level_ref)
	replay = Replay.new()
	replay.begin(sim, setup.level_ref)
	controllers.clear()
	for i in cfg.player_count:
		if i == HUMAN and not setup.autopilot:
			controllers.append(null)
		else:
			controllers.append(make_bot(setup, i))
	_pending = Dir.NONE
	_held = Dir.NONE
	_accum = 0.0
	_alpha_frozen = 1.0
	cleared_level = -1
	saved_replay_path = ""
	result = null
	_snapshot_prev()
	_set_phase(Phase.READY)
	phase_time = READY_SECONDS


## The controller of AI slot `i`. The autopilot (the player's slot in tests
## and demos) plays well with the reference bot. Arena opponents from version
## 4 are UtilityBots at the chosen skill with mixed styles (slot i: style
## (i - 1) % 4); Classic rivals and versions 2/3 keep SimpleBot (P4, and the
## Phase 3 baselines).
static func make_bot(s: GameSetup, i: int) -> Controller:
	var seed_value := s.seed * 31 + i
	if i == HUMAN:
		return SimpleBot.with_skill(Difficulty.HARD, seed_value)
	if s.mode != MatchConfig.MODE_CLASSIC and s.sim_version >= 4:
		var skill := s.bot_skill if s.bot_skill >= 0 else s.difficulty
		return UtilityBot.with_profile(skill, (i - 1) % BotProfile.Style.size(), seed_value)
	return SimpleBot.with_skill(s.difficulty, seed_value)


# --- control -------------------------------------------------------------------

## Starts the same setup again. A new seed gives a different (but still
## reproducible) game; pass false to replay exactly the same ghost behaviour.
func restart(new_seed: bool = true) -> void:
	if phase != Phase.GAME_OVER and sim.state.tick > 0:
		save_replay()   # keep the abandoned run
	if new_seed:
		setup.seed = (setup.seed * 1103515245 + 12345) & 0x7FFFFFFF
	_build()


func pause() -> void:
	if phase == Phase.PLAYING or phase == Phase.READY or phase == Phase.LEVEL_CLEAR:
		_resume_to = phase
		_alpha_frozen = alpha()
		_set_phase(Phase.PAUSED)


func resume() -> void:
	if phase == Phase.PAUSED:
		_set_phase(_resume_to)


func is_paused() -> bool:
	return phase == Phase.PAUSED


## One-shot direction (swipe, key press). Applied on the next tick.
func push_dir(d: int) -> void:
	if not Dir.is_valid(d) or d == Dir.NONE:
		return
	_pending = d
	_pending_usec = Time.get_ticks_usec()


## Held direction (on-screen D-pad): re-sent every tick while held.
func set_held(d: int) -> void:
	_held = d if Dir.is_valid(d) else Dir.NONE
	if _held != Dir.NONE:
		push_dir(_held)


## Direction the player has asked for but the simulation has not taken yet
## (for immediate visual feedback).
func requested_dir() -> int:
	if _pending != Dir.NONE:
		return _pending
	if _held != Dir.NONE:
		return _held
	var p := human()
	return p.want if p != null else Dir.NONE


func human() -> PacState:
	return sim.state.pacs[HUMAN]


# --- frame driver --------------------------------------------------------------

## Advances by `delta` seconds of wall time. Returns the number of ticks run.
func advance(delta: float) -> int:
	match phase:
		Phase.READY, Phase.LEVEL_CLEAR:
			phase_time -= delta
			if phase_time <= 0.0:
				_accum = 0.0
				_set_phase(Phase.PLAYING)
			return 0
		Phase.PLAYING:
			_accum += delta
			var n := 0
			while _accum >= DT and n < MAX_STEPS_PER_FRAME and phase == Phase.PLAYING:
				_accum -= DT
				step_once()
				n += 1
			if _accum >= DT:
				_accum = fmod(_accum, DT)   # drop the backlog
			return n
	return 0


## Interpolation factor between `prev` and the current state.
func alpha() -> float:
	if phase == Phase.PAUSED:
		return _alpha_frozen
	if phase != Phase.PLAYING:
		return 1.0
	return clampf(_accum / DT, 0.0, 1.0)


## Runs exactly one simulation tick (also used directly by tests).
func step_once() -> Array[SimEvent]:
	if sim.state.ended:
		return []   # a finished match takes no more input frames (the replay is final)
	_snapshot_prev()
	var n := sim.state.pacs.size()
	var f := InputFrame.new(n)
	var d := Dir.NONE
	if _pending != Dir.NONE:
		# touch -> tick latency (also measured on autopilot, for the perf test)
		var ms := (Time.get_ticks_usec() - _pending_usec) / 1000.0
		inputs_applied += 1
		input_latency_ms_avg += (ms - input_latency_ms_avg) / mini(inputs_applied, 60)
		input_latency_ms_max = maxf(input_latency_ms_max, ms)
	var t_ai := Time.get_ticks_usec()
	if controllers[HUMAN] == null:
		d = _pending if _pending != Dir.NONE else _held
	else:
		d = controllers[HUMAN].decide(sim, HUMAN)
	_pending = Dir.NONE
	f.set_dir(HUMAN, d)
	for i in range(1, n):
		f.set_dir(i, controllers[i].decide(sim, i))
	ai_usec = Time.get_ticks_usec() - t_ai
	replay.record(sim.state.tick, f)
	var t0 := Time.get_ticks_usec()
	var events := sim.step(f)
	step_usec = Time.get_ticks_usec() - t0
	total_steps += 1
	step_usec_avg += (step_usec - step_usec_avg) / mini(total_steps, 120)
	replay.after_step(sim)
	ticked.emit(events)
	for e in events:
		match e.type:
			SimEvent.Type.LEVEL_CLEARED:
				cleared_level = e.a
				level_bonus = 0
			SimEvent.Type.LEVEL_BONUS:
				if e.a == HUMAN:
					level_bonus = e.c
	if sim.state.ended or _human_out():
		_game_over()
	elif phase == Phase.PLAYING and _just_cleared(events):
		phase_time = LEVEL_CLEAR_SECONDS
		_set_phase(Phase.LEVEL_CLEAR)
	return events


func _just_cleared(events: Array[SimEvent]) -> bool:
	for e in events:
		if e.type == SimEvent.Type.LEVEL_CLEARED:
			return true
	return false


## Classic with AI rivals: the game is over for the player when they are out
## of lives, even if rivals play on (the replay is then a partial run).
func _human_out() -> bool:
	if setup.mode != MatchConfig.MODE_CLASSIC:
		return false
	var p := human()
	return not p.alive and p.lives <= 0


func _game_over() -> void:
	if result != null:
		return   # match-end handling runs exactly once
	save_replay()
	result = MatchResult.build(sim, setup, HUMAN, saved_replay_path)
	_set_phase(Phase.GAME_OVER)
	match_ended.emit(result)


func _set_phase(p: int) -> void:
	if phase == p and p != Phase.READY:
		return
	phase = p
	phase_changed.emit(p)


func _snapshot_prev() -> void:
	var s := sim.state
	prev.resize((s.pacs.size() + s.ghosts.size()) * 4)
	var k := 0
	for a: ActorState in s.pacs:
		prev[k] = a.tx; prev[k + 1] = a.ty; prev[k + 2] = a.prog; prev[k + 3] = a.dir
		k += 4
	for a: ActorState in s.ghosts:
		prev[k] = a.tx; prev[k + 1] = a.ty; prev[k + 2] = a.prog; prev[k + 3] = a.dir
		k += 4


# --- replays -------------------------------------------------------------------

## Finishes the replay at the current tick and writes it. Returns the path
## ("" if writing failed or nothing was played).
func save_replay() -> String:
	if sim.state.tick == 0:
		return ""
	replay.finish(sim)
	var bytes := replay.to_bytes()
	DirAccess.make_dir_recursive_absolute(REPLAY_DIR)
	var name := "%s_%s_s%d_t%d.parp" % [
		"classic" if setup.mode == MatchConfig.MODE_CLASSIC else "arena",
		Time.get_datetime_string_from_system().replace(":", "").replace("-", ""),
		setup.seed, sim.state.tick]
	var path := REPLAY_DIR + "/" + name
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	saved_replay_path = path
	_prune_replays()
	return path


static func _prune_replays() -> void:
	var files := Array(DirAccess.get_files_at(REPLAY_DIR)).filter(func(f: String) -> bool: return f.ends_with(".parp"))
	if files.size() <= REPLAYS_KEPT:
		return
	files.sort_custom(func(a: String, b: String) -> bool:
		return FileAccess.get_modified_time(REPLAY_DIR + "/" + a) < FileAccess.get_modified_time(REPLAY_DIR + "/" + b))
	for i in files.size() - REPLAYS_KEPT:
		DirAccess.remove_absolute(REPLAY_DIR + "/" + files[i])


# --- results -------------------------------------------------------------------

## Player's placement (1 = best): by score; in Large Arena the shared
## competition rank of ranks() (score, then items; ties share a rank).
func human_rank() -> int:
	if setup.mode == MatchConfig.MODE_ARENA_TIMED:
		return sim.mode.ranks(sim)[HUMAN]
	return sim.mode.placements(sim).find(HUMAN) + 1


## Whole seconds of match time left, -1 in Classic. Small Arena: rounded
## down (unchanged). Large Arena: rounded up, so 3:00 at the start and 0:00
## only at the end (design §6.2). Only ticks count: READY, pauses and the
## background do not.
func seconds_left() -> int:
	var left := maxi(0, sim.config.ruleset.match_ticks - sim.state.tick)
	match setup.mode:
		MatchConfig.MODE_ARENA_FFA:
			return left / Simulation.HZ
		MatchConfig.MODE_ARENA_TIMED:
			return (left + Simulation.HZ - 1) / Simulation.HZ
	return -1


## Live standings in display order (Large Arena: equal to ranks() every
## tick). Each row: slot, rank, score, items.
func standings() -> Array[Dictionary]:
	var ranks := sim.mode.ranks(sim)
	var items: PackedInt32Array = sim.state.items_collected
	var out: Array[Dictionary] = []
	for slot in sim.mode.placements(sim):
		out.append({"slot": slot, "rank": ranks[slot], "score": sim.state.pacs[slot].score,
				"items": items[slot] if slot < items.size() else sim.state.pacs[slot].pellets_eaten})
	return out
