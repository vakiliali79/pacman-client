class_name ClassicMazes
## Hand-made ORIGINAL mazes for offline Classic mode (Phase 2), used until
## the generator exists (Phase 3). 21x24, mirrored, portrait friendly.
## Checked by tests/integration/level_catalog_test.gd: no dead ends, no open
## 2x2 blocks, every item reachable, house exit found.
##
## Spawn 0 (the 'P' under the house) is the human player; spawns 1-3 are
## added in code for AI rivals.

const MAZE_A: Array[String] = [
	"###########",
	"#.........#",
	"#o##.####.#",
	"#.##.####.#",
	"#..........",
	"#.##.#.####",
	"#....#....#",
	"####.####_#",
	"   #.#_____",
	"   #.#_###-",
	"####.#_#__G",
	"____.__#G_G",
	"####.#_####",
	"   #.#____B",
	"   #.#_####",
	"####.#.####",
	"#....#....#",
	"#.##.#.##.#",
	"#o........P",
	"#.##.###.##",
	"#........##",
	"#.######.##",
	"#..........",
	"###########",
]

const MAZE_B: Array[String] = [
	"###########",
	"#....#.....",
	"#o##.#.###.",
	"#..........",
	"#.##.###.##",
	"#.##...#..#",
	"#.####.##.#",
	"#......##.#",
	"###.##_____",
	"  #.#__###-",
	"###.#_##__G",
	"___.._##G_G",
	"###.#_#####",
	"  #.#_____B",
	"  #.#_##.##",
	"###.#.##.##",
	"#.....#...#",
	"#.###.#.#.#",
	"#o.#....#.P",
	"##.#.##.#.#",
	"#....##...#",
	"#.#####.###",
	"#..........",
	"###########",
]

## Rival spawns (x, y) per maze, after the human spawn.
const RIVALS_A: Array[Vector2i] = [Vector2i(1, 22), Vector2i(19, 22), Vector2i(10, 4)]
const RIVALS_B: Array[Vector2i] = [Vector2i(1, 22), Vector2i(19, 22), Vector2i(10, 3)]

const MAX_PLAYERS := 4


static func maze(index: int) -> LevelData:
	var a := index % 2 == 0
	var lvl := LevelData.from_ascii(PackedStringArray(MAZE_A if a else MAZE_B), true)
	var spawns := Array(lvl.pac_spawns)
	for v in (RIVALS_A if a else RIVALS_B):
		spawns.append(lvl.idx(v.x, v.y))
	lvl.pac_spawns = PackedInt32Array(spawns)
	return lvl


## Test-only: maze A with only the items within `keep` steps of the player
## spawn, so a bot clears levels in seconds (level-transition tests).
static func mini(index: int, keep: int = 6) -> LevelData:
	var lvl := maze(index)
	var dist := _distances(lvl, lvl.pac_spawns[0])
	for i in lvl.items.size():
		if lvl.items[i] != LevelData.ITEM_NONE and (dist[i] < 0 or dist[i] > keep):
			lvl.items[i] = LevelData.ITEM_NONE
	return lvl


static func _distances(lvl: LevelData, from: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(lvl.width * lvl.height)
	dist.fill(-1)
	dist[from] = 0
	var queue := PackedInt32Array([from])
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		for d in Dir.ORDER:
			var x := c % lvl.width + Dir.DX[d]
			var y := c / lvl.width + Dir.DY[d]
			var j := lvl.idx(x, y)
			if dist[j] < 0 and lvl.is_open(x, y):
				dist[j] = dist[c] + 1
				queue.append(j)
	return dist
