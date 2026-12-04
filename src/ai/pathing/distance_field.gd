class_name DistanceField
## Shortest-path distances (in tiles) over the pac-walkable graph of a level
## (`LevelData.pac_dirs`: corridors and wrap-around tunnels; the ghost-house
## gate is not walkable). The maze is static, so the field from a tile is the
## same every tick: fields are cached on the level (`LevelData.ai_cache`) and
## shared by every simulation on that level. Results never depend on the
## cache. Integer only; deterministic.

const FAR := 0xFFFF
const CACHE_MAX := 1024   ## fields kept per level (Large map: about 4 KB each)


## Distances from `tile` to every tile (FAR where unreachable).
static func from(lvl: LevelData, tile: int) -> PackedInt32Array:
	var cache: Dictionary = lvl.ai_cache.get_or_add("dist", {})
	var f: PackedInt32Array = cache.get(tile, PackedInt32Array())
	if f.is_empty():
		if cache.size() >= CACHE_MAX:
			cache.clear()
		f = _bfs(lvl, PackedInt32Array([tile]))
		cache[tile] = f
	return f


## Distances from the nearest of several tiles (not cached: dynamic sources).
static func multi(lvl: LevelData, sources: PackedInt32Array) -> PackedInt32Array:
	return _bfs(lvl, sources)


## Tile distance between two tiles (FAR if unreachable).
static func between(lvl: LevelData, a: int, b: int) -> int:
	return from(lvl, b)[a]


static func _bfs(lvl: LevelData, sources: PackedInt32Array) -> PackedInt32Array:
	var n := lvl.width * lvl.height
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(FAR)
	var queue := PackedInt32Array()
	queue.resize(n)
	var tail := 0
	for s in sources:
		if s >= 0 and s < n and dist[s] == FAR:
			dist[s] = 0
			queue[tail] = s
			tail += 1
	var head := 0
	var w := lvl.width
	while head < tail:
		var c := queue[head]
		head += 1
		var mask := lvl.pac_dirs[c]
		var nd := dist[c] + 1
		for d in Dir.ORDER:
			if mask & (1 << d) == 0:
				continue
			var j := lvl.idx(c % w + Dir.DX[d], c / w + Dir.DY[d])
			if dist[j] == FAR:
				dist[j] = nd
				queue[tail] = j
				tail += 1
	return dist


## The walkable tile nearest to (x, y) (clamped into the map), searching
## (pac-walkable and reachable from the pac spawns), searching
## rings of growing Manhattan radius in a fixed order; -1 if none within 8.
static func nearest_walkable(lvl: LevelData, x: int, y: int) -> int:
	x = clampi(x, 0, lvl.width - 1)
	y = clampi(y, 0, lvl.height - 1)
	for r in 9:
		for dy in range(-r, r + 1):
			var dx := r - absi(dy)
			for sx in ([dx] if dx == 0 else [-dx, dx]):
				var tx: int = x + sx
				var ty: int = y + dy
				if tx < 0 or ty < 0 or tx >= lvl.width or ty >= lvl.height:
					continue
				var t := ty * lvl.width + tx
				if lvl.is_walkable_tile(t):
					return t
	return -1
