class_name JunctionGraph
## Junctions (walkable tiles with 3+ exits) and the corridors between them,
## built once per level and cached on it (`LevelData.ai_cache`). Used by the
## tier 2 ghost coordinator (escape junctions) and the utility bot.

## tile -> true for junctions
var is_junction := PackedByteArray()
var junctions := PackedInt32Array()


static func of(lvl: LevelData) -> JunctionGraph:
	var g: JunctionGraph = lvl.ai_cache.get("junctions")
	if g == null:
		g = JunctionGraph.new()
		g._build(lvl)
		lvl.ai_cache["junctions"] = g
	return g


static func exits(lvl: LevelData, tile: int) -> int:
	var m := lvl.pac_dirs[tile]
	var n := 0
	for d in Dir.ORDER:
		if m & (1 << d) != 0:
			n += 1
	return n


func _build(lvl: LevelData) -> void:
	var n := lvl.width * lvl.height
	is_junction.resize(n)
	for t in n:
		if lvl.is_walkable_tile(t) and exits(lvl, t) >= 3:
			is_junction[t] = 1
			junctions.append(t)


## Follows the corridor from `tile` leaving in direction `d` until the next
## junction or dead end. Returns [end_tile, length, last_dir]; [tile, 0, d]
## if `d` is not open. Corridors bend freely (non-junction tiles have at
## most one way forward besides back).
func walk(lvl: LevelData, tile: int, d: int) -> PackedInt32Array:
	if lvl.pac_dirs[tile] & (1 << d) == 0:
		return PackedInt32Array([tile, 0, d])
	var w := lvl.width
	var cur := tile
	var dir := d
	var length := 0
	while true:
		cur = lvl.idx(cur % w + Dir.DX[dir], cur / w + Dir.DY[dir])
		length += 1
		if is_junction[cur] == 1 or length > w * lvl.height:
			break
		var back := Dir.opposite(dir)
		var nxt := Dir.NONE
		for e in Dir.ORDER:
			if e != back and lvl.pac_dirs[cur] & (1 << e) != 0:
				nxt = e
				break
		if nxt == Dir.NONE:
			break   # dead end
		dir = nxt
	return PackedInt32Array([cur, length, dir])
