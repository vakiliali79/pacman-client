class_name Movement
## Integer grid movement shared by pacs and ghosts.

const TILE := 1024
const HALF := 512


## Applies the buffered intent. Reversal is immediate, even between centres.
static func apply_reversal(a: ActorState, lvl: LevelData) -> void:
	if a.want != Dir.NONE and a.prog > 0 and a.want == Dir.opposite(a.dir):
		a.tx = IntMath.pmod(a.tx + Dir.DX[a.dir], lvl.width)
		a.ty = IntMath.pmod(a.ty + Dir.DY[a.dir], lvl.height)
		a.prog = TILE - a.prog
		a.dir = a.want
		a.want = Dir.NONE


## Moves `a` by up to `budget` units, stopping early when a tile centre is
## reached so the caller can make a decision there. Returns the unused budget
## (0 when blocked by a wall).
static func advance(a: ActorState, lvl: LevelData, budget: int) -> int:
	if a.prog == 0:
		if a.want != Dir.NONE and lvl.is_open(a.tx + Dir.DX[a.want], a.ty + Dir.DY[a.want]):
			a.dir = a.want
			a.want = Dir.NONE
		if a.dir == Dir.NONE or not lvl.is_open(a.tx + Dir.DX[a.dir], a.ty + Dir.DY[a.dir]):
			return 0
	var step := mini(budget, TILE - a.prog)
	a.prog += step
	if a.prog >= TILE:
		a.tx = IntMath.pmod(a.tx + Dir.DX[a.dir], lvl.width)
		a.ty = IntMath.pmod(a.ty + Dir.DY[a.dir], lvl.height)
		a.prog = 0
	return budget - step


## Tile index the actor currently occupies for collisions and pickups.
static func nearest_tile(a: ActorState, lvl: LevelData) -> int:
	if a.prog * 2 >= TILE and a.dir != Dir.NONE:
		return lvl.idx(a.tx + Dir.DX[a.dir], a.ty + Dir.DY[a.dir])
	return lvl.idx(a.tx, a.ty)


static func place_at(a: ActorState, lvl: LevelData, tile: int) -> void:
	a.tx = tile % lvl.width
	a.ty = tile / lvl.width
	a.prog = 0
	a.dir = Dir.NONE
	a.want = Dir.NONE
	a.want_ttl = 0
	a.prev_tile = tile
