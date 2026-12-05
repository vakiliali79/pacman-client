class_name GridBfs
## Breadth-first search over the tile grid (with wrap-around). Integer only.


## Returns the first direction of a shortest path from `start` to the nearest
## tile for which `goal[tile] != 0`, avoiding tiles with `blocked[tile] != 0`.
## Returns Dir.NONE if unreachable.
static func first_step_to(lvl: LevelData, start: int, goal: PackedByteArray, blocked: PackedByteArray) -> int:
	var n := lvl.width * lvl.height
	var first := PackedByteArray()
	first.resize(n)
	var seen := PackedByteArray()
	seen.resize(n)
	var queue := PackedInt32Array()
	queue.resize(n)
	var head := 0
	var tail := 0
	seen[start] = 1
	var sx := start % lvl.width
	var sy := start / lvl.width
	for d in Dir.ORDER:
		var t := lvl.idx(sx + Dir.DX[d], sy + Dir.DY[d])
		if lvl.tiles[t] == LevelData.PATH and blocked[t] == 0 and seen[t] == 0:
			seen[t] = 1
			first[t] = d
			if goal[t] != 0:
				return d
			queue[tail] = t
			tail += 1
	while head < tail:
		var cur := queue[head]
		head += 1
		var cx := cur % lvl.width
		var cy := cur / lvl.width
		for d in Dir.ORDER:
			var t := lvl.idx(cx + Dir.DX[d], cy + Dir.DY[d])
			if lvl.tiles[t] != LevelData.PATH or blocked[t] != 0 or seen[t] != 0:
				continue
			seen[t] = 1
			first[t] = first[cur]
			if goal[t] != 0:
				return first[t]
			queue[tail] = t
			tail += 1
	return Dir.NONE
