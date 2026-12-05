class_name LevelData
extends RefCounted
## Immutable level description. Produced by levelgen/ (or test fixtures) and
## never mutated by the simulation. Edges wrap (tunnels) when both sides are open.
##
## Call finalize() after filling the source fields; it computes the derived
## data (tunnel flags, house exit, distance fields) the simulation needs.

const WALL := 0
const PATH := 1
const GATE := 2     ## ghost-house door: ghosts leaving or returning only

const ITEM_NONE := 0
const ITEM_PELLET := 1
const ITEM_POWER := 2

const TUNNEL_DEPTH := 3   ## tiles from a wrapping edge that count as tunnel
const FAR := 0xFFFF

var width: int = 0
var height: int = 0
var tiles := PackedByteArray()
var items := PackedByteArray()        ## initial pellet / power orb layout
var pac_spawns := PackedInt32Array()  ## tile indices
var ghost_spawns := PackedInt32Array()
var bonus_tile: int = -1              ## -1 = choose automatically in finalize()

# --- derived (finalize) ---
var tunnel := PackedByteArray()       ## 1 where ghosts move at tunnel speed
var house_target: int = -1            ## where eaten ghosts return (-1: no house)
var house_exit: int = -1              ## open tile just outside the gate
var dist_to_house := PackedInt32Array()
var dist_to_exit := PackedInt32Array()
var pac_reachable := PackedByteArray()
## Per tile: bit (1 << dir) set when the neighbour in that direction is
## walkable for pacs (PATH) / for ghosts using the gate (not WALL).
var pac_dirs := PackedByteArray()
var ghost_dirs := PackedByteArray()
## Derived AI data (distance fields, junction graph), filled lazily by ai/.
## Not level content: no part of checksum(), never serialized.
var ai_cache := {}


func idx(x: int, y: int) -> int:
	return IntMath.pmod(y, height) * width + IntMath.pmod(x, width)


## Walkable for pacs and for ghosts outside the house.
func is_open(x: int, y: int) -> bool:
	return tiles[idx(x, y)] == PATH


## Walkable for a ghost that may use the gate (leaving or returning home).
## A corridor tile pacs can reach from their spawns (AI pathing).
func is_walkable_tile(t: int) -> bool:
	return tiles[t] == PATH and pac_reachable[t] == 1


func is_ghost_open(x: int, y: int) -> bool:
	return tiles[idx(x, y)] != WALL


func is_passable(x: int, y: int, through_gate: bool) -> bool:
	var t := tiles[idx(x, y)]
	return t == PATH or (through_gate and t == GATE)


func has_house() -> bool:
	return house_exit >= 0


## Number of open neighbours (used by validators and AI).
func degree(x: int, y: int) -> int:
	var n := 0
	for d in Dir.ORDER:
		if is_open(x + Dir.DX[d], y + Dir.DY[d]):
			n += 1
	return n


func checksum() -> String:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.put_u16(width)
	buf.put_u16(height)
	buf.put_data(tiles)
	buf.put_data(items)
	for s in pac_spawns:
		buf.put_u32(s)
	for s in ghost_spawns:
		buf.put_u32(s)
	buf.put_32(bonus_tile)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf.data_array)
	return ctx.finish().hex_encode().substr(0, 16)


func finalize() -> LevelData:
	var n := width * height
	pac_dirs.resize(n)
	ghost_dirs.resize(n)
	for i in n:
		var pm := 0
		var gm := 0
		for d in Dir.ORDER:
			var t := tiles[idx(i % width + Dir.DX[d], i / width + Dir.DY[d])]
			if t == PATH:
				pm |= 1 << d
			if t != WALL:
				gm |= 1 << d
		pac_dirs[i] = pm
		ghost_dirs[i] = gm
	pac_reachable = _flood(pac_spawns[0] if pac_spawns.size() > 0 else 0, false)
	# tunnels: open tiles near an edge whose wrap neighbour is open
	tunnel = PackedByteArray()
	tunnel.resize(n)
	for y in height:
		if is_open(0, y) and is_open(width - 1, y):
			for k in TUNNEL_DEPTH:
				if is_open(k, y): tunnel[idx(k, y)] = 1
				if is_open(width - 1 - k, y): tunnel[idx(width - 1 - k, y)] = 1
	for x in width:
		if is_open(x, 0) and is_open(x, height - 1):
			for k in TUNNEL_DEPTH:
				if is_open(x, k): tunnel[idx(x, k)] = 1
				if is_open(x, height - 1 - k): tunnel[idx(x, height - 1 - k)] = 1
	# ghost house: the gate's neighbour that pacs can reach is the exit
	house_exit = -1
	house_target = -1
	for i in n:
		if tiles[i] != GATE:
			continue
		for d in Dir.ORDER:
			var j := idx(i % width + Dir.DX[d], i / width + Dir.DY[d])
			if tiles[j] == PATH and pac_reachable[j] == 1:
				house_exit = j
				break
		if house_exit >= 0:
			break
	if house_exit >= 0 and ghost_spawns.size() > 0:
		house_target = ghost_spawns[0]
		dist_to_house = _distances(house_target)
		dist_to_exit = _distances(house_exit)
	if bonus_tile < 0:
		bonus_tile = _auto_bonus_tile()
	return self


## Breadth-first distances over ghost-walkable tiles (gate included).
func _distances(from: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(width * height)
	dist.fill(FAR)
	dist[from] = 0
	var queue := PackedInt32Array([from])
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		for d in Dir.ORDER:
			var j := idx(c % width + Dir.DX[d], c / width + Dir.DY[d])
			if tiles[j] != WALL and dist[j] == FAR:
				dist[j] = dist[c] + 1
				queue.append(j)
	return dist


func _flood(from: int, through_gate: bool) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(width * height)
	seen[from] = 1
	var queue := PackedInt32Array([from])
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		for d in Dir.ORDER:
			var x := c % width + Dir.DX[d]
			var y := c / width + Dir.DY[d]
			var j := idx(x, y)
			if seen[j] == 0 and is_passable(x, y, through_gate):
				seen[j] = 1
				queue.append(j)
	return seen


## Open, pac-reachable, item-free tile closest to the maze centre (ties: lowest index).
func _auto_bonus_tile() -> int:
	var best := -1
	var best_d := FAR
	for i in width * height:
		if tiles[i] != PATH or pac_reachable[i] == 0:
			continue
		var d := absi(i % width - width / 2) + absi(i / width - height / 2)
		if items[i] != ITEM_NONE:
			d += 1000
		if d < best_d:
			best_d = d
			best = i
	return best


## Parses an ASCII maze.  '#' wall, ' ' outside (wall), '-' ghost-house gate,
## '.' pellet, 'o' power orb, '_' empty path, 'P' pac spawn, 'G' ghost spawn,
## 'B' bonus-item tile (empty path).
## When mirror is true each line holds the left half plus the centre column and
## is mirrored to the right.
static func from_ascii(lines: PackedStringArray, mirror: bool = false) -> LevelData:
	var rows := PackedStringArray()
	for l in lines:
		if mirror:
			var right := ""
			for i in range(l.length() - 2, -1, -1):
				right += l[i]
			rows.append(l + right)
		else:
			rows.append(l)
	var lvl := LevelData.new()
	lvl.height = rows.size()
	lvl.width = rows[0].length()
	lvl.tiles.resize(lvl.width * lvl.height)
	lvl.items.resize(lvl.width * lvl.height)
	var pacs: Array[int] = []
	var ghosts: Array[int] = []
	for y in lvl.height:
		assert(rows[y].length() == lvl.width, "ragged maze row %d" % y)
		for x in lvl.width:
			var c := rows[y][x]
			var i := y * lvl.width + x
			lvl.tiles[i] = WALL if (c == "#" or c == " ") else (GATE if c == "-" else PATH)
			lvl.items[i] = ITEM_PELLET if c == "." else (ITEM_POWER if c == "o" else ITEM_NONE)
			if c == "P":
				pacs.append(i)
			elif c == "G":
				ghosts.append(i)
			elif c == "B":
				lvl.bonus_tile = i
	lvl.pac_spawns = PackedInt32Array(pacs)
	lvl.ghost_spawns = PackedInt32Array(ghosts)
	return lvl.finalize()
