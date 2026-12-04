class_name ArenaMazes
## Hand-made ORIGINAL maps for Arena "large_timed" (Phase 3.2,
## docs/phase3-design.md section 2). Each layout is frozen under its own
## reference: any later change gets a new ref, never an edit in place.
##
## arena:large_v1: 29 x 37, mirrored left/right (each line is the left half
## plus the centre column x = 14).
##  - 8 pac spawns ('P'), BFS distance >= 8 to each other and >= 10 to the
##    house exit; items within 12 steps of each spawn differ by <= 15 %
##  - one ghost house (rows 16-19) with a gate at (14, 16), 4 ghost spawns
##  - 2 wrap tunnels (rows 10 and 26), not on the house rows
##  - 8 power orbs, a bonus tile under the house at (14, 20)
##  - no dead ends, no open 2 x 2 block, every item reachable, junctions at
##    most 6 steps apart along any corridor
## Checked by tests/integration/arena_large_map_test.gd.

const REF_LARGE := "arena:large_v1"

const LARGE_V1_HALF: Array[String] = [
	"###############",
	"#..............",
	"#o##.##.##.###.",
	"#.##.##.##.###.",
	"#..............",
	"#.##.##.#######",
	"#.##.##.#######",
	"#..............",
	"####.##.##P###.",
	"####.##o##.###.",
	".....##........",
	"#.##.#####.####",
	"#.##P#####.####",
	"#............._",
	"####.##.######_",
	"####.##._______",
	"####.##.##_###-",
	"####.##.##_#__G",
	"####....##_#G_G",
	"####.##.##_####",
	"####.##.______B",
	"####.##.######_",
	"####.##.######_",
	"#............._",
	"#.##P#####.####",
	"#.##.#####.####",
	".....##........",
	"####.##o##.###.",
	"####.##.##P###.",
	"#..............",
	"#.##.##.#######",
	"#.##.##.#######",
	"#..............",
	"#.##.##.##.###.",
	"#o##.##.##.###.",
	"#..............",
	"###############",
]

## Spawn order by slot (x, y). Slot 0 is the human. The order spreads small
## matches over the map: 1 + 1 uses two diagonally opposite spawns, 1 + 3 the
## four outer ones (x 4 / 24), 1 + 7 all eight.
const LARGE_V1_SPAWNS: Array[Vector2i] = [
	Vector2i(4, 12), Vector2i(24, 24), Vector2i(24, 12), Vector2i(4, 24),
	Vector2i(10, 8), Vector2i(18, 28), Vector2i(18, 8), Vector2i(10, 28),
]


static func large_v1() -> LevelData:
	var lvl := LevelData.from_ascii(PackedStringArray(LARGE_V1_HALF), true)
	var spawns := PackedInt32Array()
	for v in LARGE_V1_SPAWNS:
		spawns.append(lvl.idx(v.x, v.y))
	assert(spawns.size() == lvl.pac_spawns.size(), "large_v1 spawn list")
	lvl.pac_spawns = spawns
	return lvl.finalize()


## Resolves an arena:* level reference. Returns null when unknown.
static func by_ref(ref: String) -> LevelData:
	match ref:
		REF_LARGE:
			return large_v1()
	return null
