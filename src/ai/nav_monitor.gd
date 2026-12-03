class_name NavMonitor
extends RefCounted
## Watches every actor of a running Simulation for navigation failures. It
## only reads state, never changes it. Used by the navigation regression
## tests and tools/ai/stuck_scan.gd.
##
## Episodes (each counted once, then the actor's window restarts):
## * frozen:   alive pac / roaming ghost whose position has not changed for
##             FROZEN_TICKS ticks;
## * circling: alive pac / roaming ghost that visited at most CIRCLE_TILES
##             distinct tiles in the last CIRCLE_WINDOW ticks;
## * housed:   ghost that fails to get out of the house: LEAVING for more
##             than LEAVE_TICKS in a row, or still HOUSE after its release
##             timer ran out. (Waiting in the house for its release timer is
##             normal: Classic resets the timers on every death.)

const FROZEN_TICKS := 30          ## 1 s
const CIRCLE_WINDOW := 300        ## 10 s
const CIRCLE_TILES := 4
const LEAVE_TICKS := 10 * 30      ## 10 s (leaving takes about 1 s)

var frozen := 0
var circling := 0
var housed := 0
## Human-readable descriptions of the first episodes (for reports).
var samples: Array[String] = []

var _last_pos := PackedInt64Array()
var _still := PackedInt32Array()
var _windows: Array = []          ## per actor: PackedInt32Array of tile indices
var _in_house := PackedInt32Array()
var _label := ""


func _init(label: String = "") -> void:
	_label = label


func total() -> int:
	return frozen + circling + housed


## Call after every Simulation.step().
func observe(sim: Simulation) -> void:
	var s := sim.state
	var n := s.pacs.size() + s.ghosts.size()
	if _last_pos.size() != n:
		_last_pos.resize(n)
		_last_pos.fill(-1)
		_still.resize(n)
		_still.fill(0)
		_in_house.resize(n)
		_in_house.fill(0)
		_windows.clear()
		for i in n:
			_windows.append(PackedInt32Array())
	var k := 0
	for p in s.pacs:
		_track(sim, k, p, p.alive, "pac %d" % p.id)
		k += 1
	for g in s.ghosts:
		var roaming := g.mode == GhostState.MODE_ACTIVE or g.mode == GhostState.MODE_FRIGHTENED
		_track(sim, k, g, roaming, "ghost %d" % g.id)
		if g.mode == GhostState.MODE_LEAVING or (g.mode == GhostState.MODE_HOUSE and g.mode_ticks == 0):
			_in_house[k] += 1
			if _in_house[k] == LEAVE_TICKS:
				housed += 1
				_sample(sim, "ghost %d not getting out of the house (mode %d) at (%d,%d)" % [g.id, g.mode, g.tx, g.ty])
		else:
			_in_house[k] = 0
		k += 1


func _track(sim: Simulation, k: int, a: ActorState, active: bool, who: String) -> void:
	var w: PackedInt32Array = _windows[k]
	if not active:
		_still[k] = 0
		_last_pos[k] = -1
		w.resize(0)
		_windows[k] = w
		return
	var pos := (int(Movement.world_x(a)) << 32) | (Movement.world_y(a) & 0xFFFFFFFF)
	if pos == _last_pos[k]:
		_still[k] += 1
		if _still[k] == FROZEN_TICKS:
			frozen += 1
			_sample(sim, "%s frozen at (%d,%d) dir %d want %d" % [who, a.tx, a.ty, a.dir, a.want])
	else:
		_still[k] = 0
	_last_pos[k] = pos
	w.append(sim.level.idx(a.tx, a.ty))
	if w.size() >= CIRCLE_WINDOW:
		var seen := {}
		for t in w:
			seen[t] = true
		if seen.size() <= CIRCLE_TILES:
			circling += 1
			_sample(sim, "%s circling over %d tiles around (%d,%d)" % [who, seen.size(), a.tx, a.ty])
			w.resize(0)
		else:
			w = w.slice(CIRCLE_WINDOW / 10)   # slide by 1 s
	_windows[k] = w


func _sample(sim: Simulation, what: String) -> void:
	if samples.size() < 12:
		samples.append("%s tick %d level %d: %s" % [_label, sim.state.tick, sim.state.level_index, what])
