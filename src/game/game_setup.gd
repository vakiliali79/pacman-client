class_name GameSetup
extends RefCounted
## What the player chose in the menu. Everything a GameSession needs to build
## a deterministic match (the seed is the only per-run value).

var mode: int = MatchConfig.MODE_CLASSIC
var difficulty: int = Difficulty.NORMAL
var ai_count: int = 0                 ## AI-controlled pacs besides the player
var seed: int = 1
var level_ref: String = LevelCatalog.CLASSIC
var ghost_count: int = 4
## The player's slot is driven by a bot (benchmarks, demos, tests).
var autopilot := false
## Simulation version of the match (tests and tools only; the game always
## plays the current version).
var sim_version: int = SimVersion.SIM_VERSION
## Arena AI opponents' skill (BotProfile.Skill, Expert included); -1 =
## the difficulty's skill. Classic rivals keep the existing bot (P4).
var bot_skill: int = -1


static func classic(difficulty_: int = Difficulty.NORMAL, rivals: int = 0) -> GameSetup:
	var s := GameSetup.new()
	s.mode = MatchConfig.MODE_CLASSIC
	s.difficulty = difficulty_
	s.ai_count = clampi(rivals, 0, ClassicMazes.MAX_PLAYERS - 1)
	s.level_ref = LevelCatalog.CLASSIC
	return s


static func arena(difficulty_: int = Difficulty.NORMAL, bots: int = 7) -> GameSetup:
	var s := GameSetup.new()
	s.mode = MatchConfig.MODE_ARENA_FFA
	s.difficulty = difficulty_
	s.ai_count = clampi(bots, 1, 7)
	s.level_ref = TestMazes.REF_ARENA_8P
	return s


## Large Arena (mode 2, `large_timed`): 180 s on arena:large_v1, ranked by
## score then items collected. Small Arena (arena()) is unchanged.
static func arena_large(difficulty_: int = Difficulty.NORMAL, bots: int = 7) -> GameSetup:
	var s := GameSetup.new()
	s.mode = MatchConfig.MODE_ARENA_TIMED
	s.difficulty = difficulty_
	s.ai_count = clampi(bots, 1, 7)
	s.level_ref = LevelCatalog.ARENA_LARGE
	return s


func max_ai() -> int:
	return LevelCatalog.max_players(level_ref) - 1


func duplicate_setup() -> GameSetup:
	var s := GameSetup.new()
	s.mode = mode
	s.difficulty = difficulty
	s.ai_count = ai_count
	s.seed = seed
	s.level_ref = level_ref
	s.ghost_count = ghost_count
	s.autopilot = autopilot
	s.bot_skill = bot_skill
	s.sim_version = sim_version
	return s
