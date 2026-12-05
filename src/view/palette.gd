class_name Palette
## Visual identity (original placeholder art): deep navy night, neon maze
## lines that change hue per level, a teal "drone" player and spiky "mine"
## enemies with a single eye. Every shape is drawn in code; no image assets.

const BG := Color("0a0c1f")
const BG_PANEL := Color("12163a")
const WALL_FILL := Color("10143a")
## Wall line colours, one per level (cycled).
const WALLS: Array[Color] = [Color("39a0ff"), Color("b05cff"), Color("2fe0b0"), Color("ff6fa8")]
const GATE := Color("ff9ad5")
const PELLET := Color("ffe9b8")
const ORB := Color("fff3d1")
const TEXT := Color("e8ecff")
const TEXT_DIM := Color("8a90c0")
const ACCENT := Color("3ef2d0")
const WARN := Color("ff5470")
const GOLD := Color("ffd166")

## Player first, then AI rivals.
const PACS: Array[Color] = [Color("3ef2d0"), Color("ffb347"), Color("c792ff"), Color("ff6b8b"),
		Color("8fd14f"), Color("5ab0ff"), Color("f2f27a"), Color("e0e0e0")]
const ENEMIES: Array[Color] = [Color("ff4d6d"), Color("ff8fd8"), Color("49d6ff"), Color("ffa24c")]
const FRIGHT := Color("3b3fb8")
const FRIGHT_FLASH := Color("f0f0ff")
const BONUS: Array[Color] = [Color("ff5470"), Color("ffd166"), Color("06d6a0"), Color("4cc9f0"),
		Color("c77dff"), Color("ff9f1c"), Color("80ed99"), Color("ffffff")]


static func wall(level_index: int) -> Color:
	return WALLS[level_index % WALLS.size()]
