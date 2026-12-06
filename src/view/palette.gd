class_name Palette
## Phase 6 visual identity: premium neon arcade. Deep navy and near-black
## grounds; electric blue, purple and magenta neon; gold used sparingly for
## reward (score, power, victory). The player is a "Volt" drone, enemies are
## four original designs (Spiker, Prism, Orbiter, Hexer). Sprites come from
## tools/art/gen_art.py (keep the two palettes in step).

const BG := Color("06071a")
const BG_DEEP := Color("03040c")
const BG_PANEL := Color("10133a")
const WALL_FILL := Color("0c0e2c")
const ELECTRIC := Color("3d8bff")
const CYAN := Color("4fd6ff")
const PURPLE := Color("8a5cff")
const MAGENTA := Color("ff3ea5")
## Wall neon, one per level (cycled): electric blue, purple, magenta, cyan.
const WALLS: Array[Color] = [Color("3d8bff"), Color("8a5cff"), Color("ff3ea5"), Color("4fd6ff")]
const GATE := Color("ff3ea5")
const PELLET := Color("ffe7b0")
const ORB := Color("fff4d6")
const TEXT := Color("eef0ff")
const TEXT_DIM := Color("8d93c8")
## Interface accent (selection, highlights): electric cyan-blue.
const ACCENT := Color("49c6ff")
const WARN := Color("ff4d7a")
const GOLD := Color("ffc94a")

## Player first, then AI rivals: electric cyan, magenta, purple, gold, blue,
## coral, mint, silver (distinct from each other and from the walls).
const PACS: Array[Color] = [Color("49e1ff"), Color("ff3ea5"), Color("a77bff"), Color("ffc94a"),
		Color("5b8cff"), Color("ff7a59"), Color("7dffb0"), Color("e6e8ff")]
## Enemy designs (sprite colours): Spiker, Prism, Orbiter, Hexer.
const ENEMIES: Array[Color] = [Color("ff3b6b"), Color("ff3ec8"), Color("3d8bff"), Color("ffb72e")]
const FRIGHT := Color("2b2fa0")
const FRIGHT_FLASH := Color("f0f2ff")
const BONUS: Array[Color] = [Color("ff5470"), Color("ffd166"), Color("06d6a0"), Color("4cc9f0"),
		Color("c77dff"), Color("ff9f1c"), Color("80ed99"), Color("ffffff")]


static func wall(level_index: int) -> Color:
	return WALLS[level_index % WALLS.size()]
