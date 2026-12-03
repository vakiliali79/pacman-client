class_name LevelData
extends RefCounted
## Immutable level description. Produced by levelgen/ (or test fixtures) and
## never mutated by the simulation. Edges wrap (tunnels) when both sides are open.

const WALL := 0
const PATH := 1

const ITEM_NONE := 0
const ITEM_PELLET := 1
const ITEM_POWER := 2

var width: int = 0
var height: int = 0
var tiles := PackedByteArray()
var items := PackedByteArray()        ## initial pellet / power orb layout
var pac_spawns := PackedInt32Array()  ## tile indices
var ghost_spawns := PackedInt32Array()


func idx(x: int, y: int) -> int:
	return IntMath.pmod(y, height) * width + IntMath.pmod(x, width)


func is_open(x: int, y: int) -> bool:
	return tiles[idx(x, y)] == PATH


## Number of open neighbours (used by validators and AI).
func degree(x: int, y: int) -> int:
	var n := 0
	for d in Dir.ORDER:
		if is_open(x + Dir.DX[d], y + Dir.DY[d]):
			n += 1
	return n


func checksum() -> String:
	var buf := StreamPeerBuffer.new()
	buf.put_u16(width)
	buf.put_u16(height)
	buf.put_data(tiles)
	buf.put_data(items)
	for s in pac_spawns:
		buf.put_u32(s)
	for s in ghost_spawns:
		buf.put_u32(s)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf.data_array)
	return ctx.finish().hex_encode().substr(0, 16)


## Parses an ASCII maze.  '#' wall, ' ' outside (wall), '.' pellet,
## 'o' power orb, '_' empty path, 'P' pac spawn, 'G' ghost spawn.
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
			lvl.tiles[i] = WALL if (c == "#" or c == " ") else PATH
			lvl.items[i] = ITEM_PELLET if c == "." else (ITEM_POWER if c == "o" else ITEM_NONE)
			if c == "P":
				pacs.append(i)
			elif c == "G":
				ghosts.append(i)
	lvl.pac_spawns = PackedInt32Array(pacs)
	lvl.ghost_spawns = PackedInt32Array(ghosts)
	return lvl
