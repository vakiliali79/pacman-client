class_name Movement
## Integer grid movement shared by pacs and ghosts.
##
## Rules (all covered by tests/unit/movement_test.gd):
## * Actors move along corridors only; position = last tile centre + `prog`.
## * A buffered intent turns the actor at the next centre where it is open
##   (turn buffer); budget left after reaching a centre carries on in the new
##   direction, so turning never costs speed.
## * Late cornering: an intent that arrives up to `corner_window` units after
##   passing a centre still takes that turn; the distance travelled past the
##   centre continues in the new direction.
## * Reversal is immediate, even between centres.
## * Pacs stop at walls (keeping their facing); ghosts never stop.

const TILE := 1024
const HALF := 512


## Applies the buffered intent if it is a reversal. Returns true if reversed.
static func apply_reversal(a: ActorState, lvl: LevelData) -> bool:
	if a.want != Dir.NONE and a.prog > 0 and a.want == Dir.opposite(a.dir):
		a.tx = IntMath.pmod(a.tx + Dir.DX[a.dir], lvl.width)
		a.ty = IntMath.pmod(a.ty + Dir.DY[a.dir], lvl.height)
		a.prog = TILE - a.prog
		a.dir = a.want
		a.want = Dir.NONE
		return true
	return false


## Late cornering. Returns the previous direction if the turn was taken,
## Dir.NONE otherwise. The actor keeps its last centre (tx, ty) and its
## progress, which now points along the new direction.
static func try_late_turn(a: ActorState, lvl: LevelData, window: int) -> int:
	if a.want == Dir.NONE or a.dir == Dir.NONE or a.prog == 0 or a.prog > window:
		return Dir.NONE
	if a.want == a.dir or a.want == Dir.opposite(a.dir):
		return Dir.NONE
	if lvl.pac_dirs[a.ty * lvl.width + a.tx] & (1 << a.want) == 0:
		return Dir.NONE
	var old := a.dir
	a.dir = a.want
	a.want = Dir.NONE
	return old


## Moves `a` by up to `budget` units, stopping early when a tile centre is
## reached so the caller can make a decision there. Returns the unused budget
## (unchanged when blocked by a wall).
static func advance(a: ActorState, lvl: LevelData, budget: int, through_gate: bool = false) -> int:
	if a.prog == 0:
		# tx, ty are always within the level (wrapped on every update)
		var mask := lvl.ghost_dirs[a.ty * lvl.width + a.tx] if through_gate else lvl.pac_dirs[a.ty * lvl.width + a.tx]
		if a.want != Dir.NONE and mask & (1 << a.want) != 0:
			a.dir = a.want
			a.want = Dir.NONE
		if a.dir == Dir.NONE or mask & (1 << a.dir) == 0:
			return budget
	var step := mini(budget, TILE - a.prog)
	a.prog += step
	if a.prog >= TILE:
		a.tx = IntMath.pmod(a.tx + Dir.DX[a.dir], lvl.width)
		a.ty = IntMath.pmod(a.ty + Dir.DY[a.dir], lvl.height)
		a.prog = 0
	return budget - step


## Tile index the actor currently occupies for pickups.
static func nearest_tile(a: ActorState, lvl: LevelData) -> int:
	if a.prog * 2 >= TILE and a.dir != Dir.NONE:
		return lvl.idx(a.tx + Dir.DX[a.dir], a.ty + Dir.DY[a.dir])
	return lvl.idx(a.tx, a.ty)


## Distance in units from the centre of nearest_tile().
static func dist_to_centre(a: ActorState) -> int:
	return TILE - a.prog if a.prog * 2 >= TILE else a.prog


## Unwrapped world position in units.
static func world_x(a: ActorState) -> int:
	return a.tx * TILE + (Dir.DX[a.dir] * a.prog if a.dir != Dir.NONE else 0)


static func world_y(a: ActorState) -> int:
	return a.ty * TILE + (Dir.DY[a.dir] * a.prog if a.dir != Dir.NONE else 0)


static func place_at(a: ActorState, lvl: LevelData, tile: int) -> void:
	a.tx = tile % lvl.width
	a.ty = tile / lvl.width
	a.prog = 0
	a.dir = Dir.NONE
	a.want = Dir.NONE
	a.want_ttl = 0
	a.prev_tile = tile
