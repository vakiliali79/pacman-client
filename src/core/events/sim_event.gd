class_name SimEvent
extends RefCounted
## Small immutable event emitted by Simulation.step(). Consumed by views,
## network (reliable channel) and tests. Fields a/b/c meaning depends on type.

## New types are appended only: the numeric values are on the wire.
## Scoring events carry the points awarded in `c` (score == sum of them).
enum Type {
	PELLET_EATEN,      ## a=slot b=tile c=points
	POWER_EATEN,       ## a=slot b=tile c=points
	GHOST_EATEN,       ## a=slot b=ghost c=points
	PAC_DIED,          ## a=slot b=ghost
	PAC_EATEN_BY_PAC,  ## a=hunter b=victim c=points
	PAC_RESPAWNED,     ## a=slot
	GHOST_RESPAWNED,   ## a=ghost (back in the house, or respawned on open levels)
	MATCH_ENDED,       ## a=reason
	BONUS_SPAWNED,     ## a=tile b=tier
	BONUS_EXPIRED,     ## a=tile
	BONUS_EATEN,       ## a=slot b=tile c=points
	LEVEL_CLEARED,     ## a=level index just cleared
	LEVEL_BONUS,       ## a=slot b=level index c=points
	EXTRA_LIFE,        ## a=slot b=lives now
	GHOST_LEFT_HOUSE,  ## a=ghost
	PHASE_CHANGED,     ## a=phase index b=1 if scatter
}

const SCORING := [Type.PELLET_EATEN, Type.POWER_EATEN, Type.GHOST_EATEN, Type.PAC_EATEN_BY_PAC, Type.BONUS_EATEN, Type.LEVEL_BONUS]

var type: int
var a: int
var b: int
var c: int


func _init(t: int, pa: int = 0, pb: int = 0, pc: int = 0) -> void:
	type = t
	a = pa
	b = pb
	c = pc
