class_name MatchResult
extends RefCounted
## Final result of one match: a snapshot taken once, when the match ends
## (GameSession.match_ended). Plain values only, copied out of the
## simulation, so later steps, restarts or a new session cannot change it.
##
## Ranking comes from the mode's ranks() (design §3.3): in Large Arena
## (mode 2) score descending, then items collected descending; equal on both
## share a rank and the next rank is skipped (1, 2, 2, 4). `rows` is in the
## mode's display order (placements(): ties listed by slot). Deaths, ghosts
## and rivals eaten are personal statistics; they do not affect the rank.

var mode: int = 0
var level_ref := ""
var difficulty: int = 0
var seed: int = 0
var sim_version: int = 0
var ticks: int = 0
var end_reason: int = 0
var human_slot: int = 0
var replay_path := ""
## Display order. Each row: slot, rank, score, items, deaths, ghosts_eaten,
## rivals_eaten, bonuses_eaten, human.
var rows: Array[Dictionary] = []


static func build(sim: Simulation, setup: GameSetup, human: int, replay_path_: String) -> MatchResult:
	var r := MatchResult.new()
	r.mode = sim.config.mode
	r.level_ref = setup.level_ref
	r.difficulty = setup.difficulty
	r.seed = setup.seed
	r.sim_version = sim.config.sim_version
	r.ticks = sim.state.tick
	r.end_reason = sim.state.end_reason
	r.human_slot = human
	r.replay_path = replay_path_
	var ranks := sim.mode.ranks(sim)
	var items: PackedInt32Array = sim.state.items_collected
	for slot in sim.mode.placements(sim):
		var p := sim.state.pacs[slot]
		r.rows.append({"slot": slot, "rank": ranks[slot], "score": p.score,
				"items": items[slot] if slot < items.size() else p.pellets_eaten,
				"deaths": p.deaths, "ghosts_eaten": p.ghosts_eaten, "rivals_eaten": p.rivals_eaten,
				"bonuses_eaten": p.bonuses_eaten, "human": slot == human})
	return r


func player_count() -> int:
	return rows.size()


## The row of `slot` ({} if absent).
func row_for(slot: int) -> Dictionary:
	for row in rows:
		if row["slot"] == slot:
			return row
	return {}


func rank_of(slot: int) -> int:
	return row_for(slot).get("rank", 0)


## True when another player has the same rank as `slot` ("2=").
func is_shared(slot: int) -> bool:
	var rank := rank_of(slot)
	for row in rows:
		if row["slot"] != slot and row["rank"] == rank:
			return true
	return false


func seconds_played() -> float:
	return ticks / float(Simulation.HZ)


func to_dict() -> Dictionary:
	return {"mode": mode, "level_ref": level_ref, "difficulty": difficulty, "seed": seed,
			"sim_version": sim_version, "ticks": ticks, "end_reason": end_reason,
			"human_slot": human_slot, "replay_path": replay_path, "rows": rows.duplicate(true)}
