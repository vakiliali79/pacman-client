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


## Called once for each pellet or power orb a pac picks up (not the bonus
## fruit), after the simulation's own bookkeeping. Default: nothing.
func on_item_collected(_sim: Simulation, _pac: PacState, _item: int) -> void:
	pass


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


## Rank per slot (1 = best). Default: the position in placements(), so no
## ranks are shared; modes with tie rules override it.
func ranks(sim: Simulation) -> Array[int]:
	var out: Array[int] = []
	out.resize(sim.state.pacs.size())
	var order := placements(sim)
	for i in order.size():
		out[order[i]] = i + 1
	return out
