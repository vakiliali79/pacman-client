class_name GameMode
extends RefCounted
## Rule hooks. Modes contain only rules; movement/collision live in Simulation.

const END_NONE := 0
const END_TIME := 1
const END_ITEMS := 2
const END_LIVES := 3


func on_setup(_sim: Simulation) -> void:
	pass


func on_pac_killed(_sim: Simulation, _pac: PacState) -> void:
	pass


func on_pac_respawned(_sim: Simulation, _pac: PacState) -> void:
	pass


func can_respawn(_sim: Simulation, _pac: PacState) -> bool:
	return true


## Called when every item is eaten. Return true to continue on the next
## level (the simulation then awards the level bonus and loads it).
func on_level_cleared(_sim: Simulation) -> bool:
	return false


## Returns END_* reason, END_NONE to continue.
func check_end(_sim: Simulation) -> int:
	return END_NONE


## Slots ordered best first (score, then slot).
func placements(sim: Simulation) -> Array[int]:
	var order: Array[int] = []
	for p in sim.state.pacs:
		order.append(p.id)
	order.sort_custom(func(x: int, y: int) -> bool:
		var px := sim.state.pacs[x]
		var py := sim.state.pacs[y]
		return px.score > py.score or (px.score == py.score and x < y))
	return order
