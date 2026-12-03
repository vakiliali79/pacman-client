class_name TestMazes
## Hand-made ORIGINAL test mazes used until the generator exists (Phase 3),
## plus a small catalog so replays can name the level they were played on.

## 21x19, mirrored. 4 pac spawns, a ghost house with a gate (row 7) and
## 4 ghost spawns, a wrap tunnel on row 9, a bonus tile under the house and a
## few intentional dead ends (allowed by the revised validation rules).
const ARENA_SMALL_HALF: Array[String] = [
	"###########",
	"#P...#.....",
	"#.##.#.###.",
	"#o.........",
	"#.##.#.####",
	"#....#.....",
	"####.#.###.",
	"   #.#.###-",
	"   #.#.#__G",
	".......#_GG",
	"   #.#.####",
	"####.#....B",
	"#....#.###.",
	"#P##.#.....",
	"#.##.#.##.#",
	"#o.........",
	"#.##.###.##",
	"#....#....#",
	"###########",
]

## Open arena without a ghost house: ghosts spawn in the open and respawn by
## timer. Keeps that code path covered.
const OPEN_ARENA_HALF: Array[String] = [
	"###########",
	"#P........G",
	"#.##.###.#.",
	"#o.........",
	"#.##.#.###.",
	"#....#.....",
	"###########",
]

const REF_ARENA_SMALL := "test:arena_small"
const REF_ARENA_8P := "test:arena_8p"
const REF_OPEN_ARENA := "test:open_arena"


static func arena_small() -> LevelData:
	return LevelData.from_ascii(PackedStringArray(ARENA_SMALL_HALF), true)


## 8-player variant of arena_small: 4 extra spawns on the power-orb rows.
static func arena_8p() -> LevelData:
	var lvl := arena_small()
	var extra: Array[int] = [lvl.idx(4, 3), lvl.idx(16, 3), lvl.idx(4, 15), lvl.idx(16, 15)]
	var spawns := Array(lvl.pac_spawns)
	spawns.append_array(extra)
	lvl.pac_spawns = PackedInt32Array(spawns)
	return lvl


static func open_arena() -> LevelData:
	return LevelData.from_ascii(PackedStringArray(OPEN_ARENA_HALF), true)


## Resolves a level reference stored in a replay. Returns null when unknown.
static func by_ref(ref: String) -> LevelData:
	match ref:
		REF_ARENA_SMALL:
			return arena_small()
		REF_ARENA_8P:
			return arena_8p()
		REF_OPEN_ARENA:
			return open_arena()
	return null
