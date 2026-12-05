class_name ProgressService
extends RefCounted
## Phase 7: the player's level, XP, per-mode statistics and achievements
## (progress_get). Read-only: progression is written by the server from
## verified runs only.

signal changed(progress: Dictionary)

const MODES := ["classic", "arena", "large_arena"]
const MODE_TITLES := {"classic": "Classic", "arena": "Arena", "large_arena": "Large Arena"}
## Achievement texts, by the server's keys (achievement.name_key / description_key).
const TEXTS := {
	"ach_first_run": "First Steps", "ach_first_run_desc": "Finish a verified game",
	"ach_runs_50": "Regular", "ach_runs_50_desc": "Finish 50 verified games",
	"ach_classic_10k": "High Voltage", "ach_classic_10k_desc": "Score 10,000 in one Classic game",
	"ach_classic_level_5": "Deep Runner", "ach_classic_level_5_desc": "Reach level 5 in Classic",
	"ach_arena_win": "Arena Champion", "ach_arena_win_desc": "Win an Arena match against 3 or more opponents",
	"ach_large_arena_win": "Grand Champion", "ach_large_arena_win_desc": "Win a Large Arena match against 3 or more opponents",
	"ach_ghosts_100": "Hunter", "ach_ghosts_100_desc": "Catch 100 enemies",
	"ach_pellets_5000": "Collector", "ach_pellets_5000_desc": "Collect 5,000 items",
}

var service: NakamaService
var progress := {}


func _init(p_service: NakamaService) -> void:
	service = p_service


func enabled() -> bool:
	return service != null and service.is_online() and service.config.feature("progression")


## Returns {ok, message}; on success `progress` is updated.
func fetch() -> Dictionary:
	if not enabled():
		return {"ok": false, "message": "progression is not available"}
	var r := await service.call_rpc("progress_get")
	if r.ok and r.get("data") is Dictionary:
		progress = r.data
		changed.emit(progress)
		return {"ok": true, "message": ""}
	return {"ok": false, "message": str(r.get("message", "error"))}


static func text(key: String) -> String:
	return TEXTS.get(key, key)


## Fraction of the current level done (0..1), from a progress_get answer.
static func level_fraction(p: Dictionary) -> float:
	var lo := float(p.get("level_xp", 0))
	var hi := float(p.get("next_level_xp", 0))
	if hi <= lo:
		return 1.0
	return clampf((float(p.get("xp", 0)) - lo) / (hi - lo), 0.0, 1.0)
