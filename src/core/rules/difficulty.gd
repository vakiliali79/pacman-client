class_name Difficulty
## Offline difficulty presets. Each preset is a fixed ruleset: a replay
## stores it and the verifier accepts it only if it equals one of the allowed
## presets for the replay's version. For versions 2 and 3 (and Classic in
## every version) NORMAL is exactly Ruleset.defaults(mode). From version 4
## the Arena presets also set the ghost tier (Easy 0, Normal 1, Hard 2).

const EASY := 0
const NORMAL := 1
const HARD := 2
const NAMES: Array[String] = ["Easy", "Normal", "Hard"]
const GHOST_TIERS: Array[int] = [0, 1, 2]   ## by difficulty, v4 Arena


## True when (version, mode) uses ghost tiers: version 4+, Arena modes.
static func tiered(mode: int, version: int) -> bool:
	return version >= 4 and mode != MatchConfig.MODE_CLASSIC


static func ruleset(mode: int, d: int, version: int = SimVersion.SIM_VERSION) -> Ruleset:
	var r := Ruleset.defaults(mode)
	if tiered(mode, version):
		r.ghost_tier = GHOST_TIERS[clampi(d, EASY, HARD)]
	match d:
		EASY:
			r.ghost_speed = 270
			r.ghost_fright_speed = 170
			r.ghost_tunnel_speed = 140
			r.fright_ticks = 240
			r.ghost_release_first = 60
			r.ghost_release_step = 150
			if mode == MatchConfig.MODE_CLASSIC:
				r.start_lives = 5
		HARD:
			r.ghost_speed = 320
			r.ghost_fright_speed = 220
			r.ghost_tunnel_speed = 180
			r.fright_ticks = 90
			r.ghost_release_step = 45
			r.bonus_ticks = 210
	return r


## Matching difficulty for a ruleset, or -1 if it is not a preset.
static func identify(mode: int, rules: Ruleset, version: int = SimVersion.SIM_VERSION) -> int:
	var c := rules.checksum()
	for d in [EASY, NORMAL, HARD]:
		if ruleset(mode, d, version).checksum() == c:
			return d
	return -1
