class_name SimEvent
extends RefCounted
## Small immutable event emitted by Simulation.step(). Consumed by views,
## network (reliable channel) and tests. Fields a/b/c meaning depends on type.

enum Type { PELLET_EATEN, POWER_EATEN, GHOST_EATEN, PAC_DIED, PAC_EATEN_BY_PAC, PAC_RESPAWNED, GHOST_RESPAWNED, MATCH_ENDED }

var type: int
var a: int
var b: int
var c: int


func _init(t: int, pa: int = 0, pb: int = 0, pc: int = 0) -> void:
	type = t
	a = pa
	b = pb
	c = pc
