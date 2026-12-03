class_name Modes
## Factory for game modes.


static func create(mode_id: int) -> GameMode:
	match mode_id:
		MatchConfig.MODE_CLASSIC:
			return ClassicMode.new()
		_:
			return ArenaFfaMode.new()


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
