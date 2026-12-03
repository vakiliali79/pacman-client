class_name Difficulty
## Offline difficulty presets. NORMAL is exactly Ruleset.defaults(mode), so
## online play, golden hashes and leaderboard checks are unaffected. Each
## preset is a fixed ruleset: a replay stores it and the verifier accepts it
## only if it equals one of the allowed presets.

const EASY := 0
const NORMAL := 1
const HARD := 2
const NAMES: Array[String] = ["Easy", "Normal", "Hard"]


static func ruleset(mode: int, d: int) -> Ruleset:
	var r := Ruleset.defaults(mode)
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
static func identify(mode: int, rules: Ruleset) -> int:
	var c := rules.checksum()
	for d in [EASY, NORMAL, HARD]:
		if ruleset(mode, d).checksum() == c:
			return d
	return -1
