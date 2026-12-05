class_name Modes
## Factory for game modes.


## Returns null for an unknown mode id (no fallback: an unknown mode must
## never run as another mode).
static func create(mode_id: int) -> GameMode:
	match mode_id:
		MatchConfig.MODE_CLASSIC:
			return ClassicMode.new()
		MatchConfig.MODE_ARENA_FFA:
			return ArenaFfaMode.new()
		MatchConfig.MODE_ARENA_TIMED:
			return ArenaTimedMode.new()
	return null


static func is_known(mode_id: int) -> bool:
	return mode_id in SimVersion.KNOWN_MODES


## Classic Endless: lives, extra life every N points, level after level.
## With a single player, the ghosts return to the house when the pac respawns.
class ClassicMode extends GameMode:
	func on_setup(sim: Simulation) -> void:
		var r := sim.config.ruleset
		for p in sim.state.pacs:
			p.lives = r.start_lives
			p.next_life_at = r.extra_life_every

	func on_pac_killed(_sim: Simulation, pac: PacState) -> void:
		pac.lives -= 1

	func on_pac_respawned(sim: Simulation, _pac: PacState) -> void:
		if sim.state.pacs.size() == 1:
			sim.reset_ghosts()

	func can_respawn(_sim: Simulation, pac: PacState) -> bool:
		return pac.lives > 0

	func on_level_cleared(_sim: Simulation) -> bool:
		return true

	func check_end(sim: Simulation) -> int:
		for p in sim.state.pacs:
			if p.alive or p.lives > 0:
				return END_NONE
		return END_LIVES


## Arena FFA: unlimited respawns; ends on time or when the maze is empty.
class ArenaFfaMode extends GameMode:
	func check_end(sim: Simulation) -> int:
		if sim.state.items_left == 0:
			return END_ITEMS
		if sim.state.tick >= sim.config.ruleset.match_ticks:
			return END_TIME
		return END_NONE


## Arena large_timed (sim version 3): unlimited respawns, exactly
## `match_ticks` steps (5 400 = 180 s), never ends on an empty maze and never
## reloads the level. Ranked by score, then items collected (pellets + power
## orbs); players equal on both share a rank.
class ArenaTimedMode extends GameMode:
	func on_setup(sim: Simulation) -> void:
		sim.state.items_collected.resize(sim.state.pacs.size())
		sim.state.items_collected.fill(0)

	func on_item_collected(sim: Simulation, pac: PacState, _item: int) -> void:
		sim.state.items_collected[pac.id] += 1

	## check_end runs before the tick counter advances: ending in the step
	## where tick == match_ticks - 1 makes exactly match_ticks steps.
	func check_end(sim: Simulation) -> int:
		if sim.state.tick + 1 >= sim.config.ruleset.match_ticks:
			return END_TIME
		return END_NONE

	## Score, then items collected, both descending; then slot (display
	## order only: equal players share a rank, see ranks()).
	func placements(sim: Simulation) -> Array[int]:
		var order: Array[int] = []
		for p in sim.state.pacs:
			order.append(p.id)
		var items: PackedInt32Array = sim.state.items_collected
		order.sort_custom(func(x: int, y: int) -> bool:
			var sx: int = sim.state.pacs[x].score
			var sy: int = sim.state.pacs[y].score
			if sx != sy:
				return sx > sy
			if items[x] != items[y]:
				return items[x] > items[y]
			return x < y)
		return order

	## Competition ranking: equal score and items give the same rank and the
	## next rank is skipped (1, 2, 2, 4).
	func ranks(sim: Simulation) -> Array[int]:
		var out: Array[int] = []
		out.resize(sim.state.pacs.size())
		var order := placements(sim)
		var items: PackedInt32Array = sim.state.items_collected
		for i in order.size():
			var s: int = order[i]
			if i > 0:
				var prev: int = order[i - 1]
				if sim.state.pacs[prev].score == sim.state.pacs[s].score and items[prev] == items[s]:
					out[s] = out[prev]
					continue
			out[s] = i + 1
		return out
