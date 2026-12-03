class_name Modes
## Factory for game modes.


static func create(mode_id: int) -> GameMode:
	match mode_id:
		MatchConfig.MODE_CLASSIC:
			return ClassicMode.new()
		_:
			return ArenaFfaMode.new()


class ClassicMode extends GameMode:
	func on_setup(sim: Simulation) -> void:
		for p in sim.state.pacs:
			p.lives = sim.config.ruleset.start_lives

	func on_pac_killed(_sim: Simulation, pac: PacState) -> void:
		pac.lives -= 1

	func can_respawn(_sim: Simulation, pac: PacState) -> bool:
		return pac.lives > 0

	func check_end(sim: Simulation) -> int:
		if sim.state.items_left == 0:
			return END_ITEMS
		for p in sim.state.pacs:
			if p.lives > 0:
				return END_NONE
		return END_LIVES


class ArenaFfaMode extends GameMode:
	func check_end(sim: Simulation) -> int:
		if sim.state.items_left == 0:
			return END_ITEMS
		if sim.state.tick >= sim.config.ruleset.match_ticks:
			return END_TIME
		return END_NONE
