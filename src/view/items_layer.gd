class_name ItemsLayer
extends MultiMeshInstance2D
## Pellets: one MultiMesh instance per pellet tile (the pellet sprite,
## assets/sprites/pellet.png), drawn in a single draw call. Eating a pellet hides its instance (alpha 0); the mesh is rebuilt
## only when the level changes.

var session: GameSession
var cell := 32.0
var _index := {}          ## tile -> instance
var _level := -1


func setup(s: GameSession, c: float) -> void:
	session = s
	cell = c
	_level = -1
	sync()


## Rebuilds on a new level or size, otherwise hides eaten pellets.
func sync() -> void:
	if session == null:
		return
	var st := session.sim.state
	var lvl := session.sim.level
	if _level != st.level_index or multimesh == null:
		_level = st.level_index
		var tiles := PackedInt32Array()
		for i in lvl.items.size():
			if lvl.items[i] == LevelData.ITEM_PELLET:
				tiles.append(i)
		var quad := QuadMesh.new()
		quad.size = Vector2(cell, cell) * 0.62   # the sprite includes its glow
		texture = load(Art.PELLET_PATH)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.use_colors = true
		mm.mesh = quad
		mm.instance_count = tiles.size()
		_index.clear()
		for k in tiles.size():
			var t := tiles[k]
			_index[t] = k
			var c := Vector2(t % lvl.width + 0.5, t / lvl.width + 0.5) * cell
			mm.set_instance_transform_2d(k, Transform2D(0.0, c))
		multimesh = mm
	for t in _index:
		multimesh.set_instance_color(_index[t], Color.WHITE if st.items[t] == LevelData.ITEM_PELLET else Color(0, 0, 0, 0))


func hide_pellet(tile: int) -> void:
	if _index.has(tile):
		multimesh.set_instance_color(_index[tile], Color(0, 0, 0, 0))


## Power orbs and the bonus item: few, animated every frame.
class PulseLayer extends Node2D:
	var session: GameSession
	var cell := 32.0
	var t := 0.0

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		if session == null:
			return
		var st := session.sim.state
		var lvl := session.sim.level
		var k := 0.5 + 0.5 * sin(t * 6.0)
		var orb := "power_orb_%d" % (int(t * 9.0) % 6)
		for i in st.items.size():
			if st.items[i] != LevelData.ITEM_POWER:
				continue
			var c := Vector2(i % lvl.width + 0.5, i / lvl.width + 0.5) * cell
			Art.draw(self, "fx_glow", c, cell * (1.6 + 0.3 * k), Color(Palette.PURPLE, 0.35))
			Art.draw(self, orb, c, cell * (1.45 + 0.08 * k))
		if st.bonus_ticks > 0 and lvl.bonus_tile >= 0:
			var tier := mini(st.level_index, Palette.BONUS.size() - 1)
			var c := Vector2(lvl.bonus_tile % lvl.width + 0.5, lvl.bonus_tile / lvl.width + 0.5) * cell
			c.y += sin(t * 4.0) * cell * 0.06
			var blink := st.bonus_ticks < 60 and int(t * 10.0) % 2 == 0
			if not blink:
				Art.draw(self, "fx_glow", c, cell * 2.0, Color(Palette.BONUS[tier], 0.35 + 0.15 * k))
				Art.draw(self, "bonus_%d" % tier, c, cell * 1.35)
				# a glint that sweeps across now and then
				var g := fmod(t, 1.6)
				if g < 0.4:
					Art.draw(self, "fx_spark", c + Vector2(-0.25, -0.25) * cell, cell * 0.7 * sin(g / 0.4 * PI), Color(1, 1, 1, 0.9))
