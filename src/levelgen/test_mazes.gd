class_name TestMazes
## Hand-made ORIGINAL test mazes used until the generator exists (Phase 3).

## 21x19, mirrored, 4 pac spawns + 4 ghost spawns, wrap tunnel on row 9,
## a few intentional dead ends (allowed by the revised validation rules).
const ARENA_SMALL_HALF: Array[String] = [
	"###########",
	"#P...#....#",
	"#.##.#.##.#",
	"#o.........",
	"#.##.###.##",
	"#....#....#",
	"####.#.##.#",
	"   #.#...G.",
	"####.#.###.",
	".....#..#..",
	"####.#.###.",
	"   #.#...G.",
	"####.#.##.#",
	"#P...#....#",
	"#.##.#.##.#",
	"#o.........",
	"#.##.###.##",
	"#....#....#",
	"###########",
]


static func arena_small() -> LevelData:
	return LevelData.from_ascii(PackedStringArray(ARENA_SMALL_HALF), true)


## Larger 8-player arena: two small arenas stacked side by side horizontally
## would break symmetry; instead we use the small arena and add 4 extra spawns
## on the central corridor rows. Good enough for Phase 0 load tests.
static func arena_8p() -> LevelData:
	var lvl := arena_small()
	var extra: Array[int] = [lvl.idx(4, 3), lvl.idx(16, 3), lvl.idx(4, 15), lvl.idx(16, 15)]
	var spawns := Array(lvl.pac_spawns)
	spawns.append_array(extra)
	lvl.pac_spawns = PackedInt32Array(spawns)
	return lvl
