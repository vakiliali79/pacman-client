class_name RoamMeter
extends RefCounted
## Measures how far alive pacs move once the maze is empty (Phase 3.3,
## mode 2 roaming): per pac, the number of distinct tiles visited in each
## full 10 s window (300 ticks) spent alive on an empty maze. Read-only.

const WINDOW := 300

var empty_ticks := 0
var windows := 0
var min_tiles := 1 << 30      ## lowest count over all completed windows
var _seen: Array = []         ## per pac: Dictionary of tiles
var _count := PackedInt32Array()


func new_game() -> void:
	_seen.clear()
	_count.resize(0)


## Call after every Simulation.step().
func observe(sim: Simulation) -> void:
	var s := sim.state
	if _seen.size() != s.pacs.size():
		_seen.clear()
		for i in s.pacs.size():
			_seen.append({})
		_count.resize(s.pacs.size())
		_count.fill(0)
	if s.items_left > 0:
		return
	empty_ticks += 1
	for p in s.pacs:
		var seen: Dictionary = _seen[p.id]
		if not p.alive:
			seen.clear()
			_count[p.id] = 0
			continue
		seen[sim.level.idx(p.tx, p.ty)] = true
		_count[p.id] += 1
		if _count[p.id] == WINDOW:
			windows += 1
			min_tiles = mini(min_tiles, seen.size())
			seen.clear()
			_count[p.id] = 0
