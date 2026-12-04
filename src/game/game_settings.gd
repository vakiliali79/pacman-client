class_name GameSettings
## Player preferences and local records, stored in user://settings.cfg.

const PATH := "user://settings.cfg"
const CONTROLS_SWIPE := 0
const CONTROLS_SWIPE_DPAD := 1
## Swipe distance in density-independent pixels per sensitivity level.
const SWIPE_DP: Array[float] = [16.0, 11.0, 7.0]
## Arena map choice (design §6.1): Large (mode 2, 3:00) or Small (0.2.2 Arena).
const ARENA_LARGE := 0
const ARENA_SMALL := 1

static var difficulty: int = Difficulty.NORMAL
static var classic_rivals: int = 0
static var arena_bots: int = 7
static var arena_map: int = ARENA_LARGE    ## default Large, also for upgraded installs
## Arena AI opponents' skill (Phase 4, BotProfile.Skill: Easy..Expert);
## Difficulty sets the ghosts. Expert exists for bots only (P6).
static var arena_ai_skill: int = BotProfile.Skill.NORMAL
static var controls: int = CONTROLS_SWIPE_DPAD
static var swipe_sensitivity: int = 1      ## 0 low, 1 medium, 2 high
static var sound := true
static var vibration := true
static var show_fps := false
static var auto_rotate := true
static var best := {}                      ## "classic_<difficulty>" -> score
static var _loaded := false


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	difficulty = clampi(c.get_value("game", "difficulty", difficulty), 0, 2)
	classic_rivals = clampi(c.get_value("game", "classic_rivals", classic_rivals), 0, 3)
	arena_bots = clampi(c.get_value("game", "arena_bots", arena_bots), 1, 7)
	arena_map = clampi(c.get_value("game", "arena_map", arena_map), ARENA_LARGE, ARENA_SMALL)
	arena_ai_skill = clampi(c.get_value("game", "arena_ai_skill", arena_ai_skill), BotProfile.Skill.EASY, BotProfile.Skill.EXPERT)
	controls = clampi(c.get_value("input", "controls", controls), 0, 1)
	swipe_sensitivity = clampi(c.get_value("input", "swipe_sensitivity", swipe_sensitivity), 0, 2)
	sound = c.get_value("audio", "sound", sound)
	vibration = c.get_value("input", "vibration", vibration)
	show_fps = c.get_value("display", "show_fps", show_fps)
	auto_rotate = c.get_value("display", "auto_rotate", auto_rotate)
	var b = c.get_value("records", "best", {})
	best = b if b is Dictionary else {}


static func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("game", "difficulty", difficulty)
	c.set_value("game", "classic_rivals", classic_rivals)
	c.set_value("game", "arena_bots", arena_bots)
	c.set_value("game", "arena_map", arena_map)
	c.set_value("game", "arena_ai_skill", arena_ai_skill)
	c.set_value("input", "controls", controls)
	c.set_value("input", "swipe_sensitivity", swipe_sensitivity)
	c.set_value("audio", "sound", sound)
	c.set_value("input", "vibration", vibration)
	c.set_value("display", "show_fps", show_fps)
	c.set_value("display", "auto_rotate", auto_rotate)
	c.set_value("records", "best", best)
	c.save(PATH)


static func best_key(setup: GameSetup) -> String:
	return "%s_%d" % ["classic" if setup.mode == MatchConfig.MODE_CLASSIC else "arena", setup.difficulty]


## Records a score; returns true if it is a new best.
static func record_score(setup: GameSetup, score: int) -> bool:
	var k := best_key(setup)
	if score > int(best.get(k, 0)):
		best[k] = score
		save_settings()
		return true
	return false


static func best_for(setup: GameSetup) -> int:
	return int(best.get(best_key(setup), 0))


## The Arena setup chosen in the menu: Large (mode 2) or Small (mode 1).
static func arena_setup() -> GameSetup:
	var s := GameSetup.arena(difficulty, arena_bots) if arena_map == ARENA_SMALL else GameSetup.arena_large(difficulty, arena_bots)
	s.bot_skill = arena_ai_skill
	return s


static func apply_orientation() -> void:
	if not OS.has_feature("mobile"):
		return
	DisplayServer.screen_set_orientation(
		DisplayServer.SCREEN_SENSOR if auto_rotate else DisplayServer.SCREEN_PORTRAIT)
