class_name Dir
## Grid directions. Integer constants only (no Vector2 in simulation state).

const NONE := 0
const UP := 1
const RIGHT := 2
const DOWN := 3
const LEFT := 4

const DX: Array[int] = [0, 0, 1, 0, -1]
const DY: Array[int] = [0, -1, 0, 1, 0]
## Fixed tie-break order used everywhere a choice between directions is made.
const ORDER: Array[int] = [UP, LEFT, DOWN, RIGHT]


static func opposite(d: int) -> int:
	return NONE if d == NONE else ((d + 1) % 4) + 1


static func is_valid(d: int) -> bool:
	return d >= NONE and d <= LEFT
