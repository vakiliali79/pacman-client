class_name ItemsLayer
extends MultiMeshInstance2D
## Pellets: one MultiMesh instance per pellet tile, drawn in a single draw
## call. Eating a pellet hides its instance (alpha 0); the mesh is rebuilt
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
		quad.size = Vector2(cell, cell) * 0.2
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
			mm.set_instance_transform_2d(k, Transform2D(PI / 4.0, c))
		multimesh = mm
	for t in _index:
		multimesh.set_instance_color(_index[t], Palette.PELLET if st.items[t] == LevelData.ITEM_PELLET else Color(0, 0, 0, 0))


func hide_pellet(tile: int) -> void:
	if _index.has(tile):
		multimesh.set_instance_color(_index[tile], Color(0, 0, 0, 0))


## Power orbs and the bonus item: few, animated every frame.
class PulseLayer extends Node2D:
	var session: GameSession
	var cell := 32.0
	var t := 0.0

	func _draw() -> void:
		if session == null:
			return
		var st := session.sim.state
		var lvl := session.sim.level
		var k := 0.5 + 0.5 * sin(t * 6.0)
		for i in st.items.size():
			if st.items[i] != LevelData.ITEM_POWER:
				continue
			var c := Vector2(i % lvl.width + 0.5, i / lvl.width + 0.5) * cell
			draw_circle(c, cell * (0.34 + 0.06 * k), Color(Palette.ORB, 0.18))
			draw_circle(c, cell * 0.22, Palette.ORB)
			draw_arc(c, cell * (0.3 + 0.05 * k), t * 3.0, t * 3.0 + PI * 1.2, 10, Color(Palette.ACCENT, 0.9), maxf(1.5, cell * 0.05), true)
		if st.bonus_ticks > 0 and lvl.bonus_tile >= 0:
			var tier := mini(st.level_index, Palette.BONUS.size() - 1)
			var col := Palette.BONUS[tier]
			var c := Vector2(lvl.bonus_tile % lvl.width + 0.5, lvl.bonus_tile / lvl.width + 0.5) * cell
			c.y += sin(t * 4.0) * cell * 0.06
			var blink := st.bonus_ticks < 60 and int(t * 10.0) % 2 == 0
			if not blink:
				var pts := PackedVector2Array()
				for j in 6:
					var a := PI / 6.0 + j * PI / 3.0
					pts.append(c + Vector2(cos(a), sin(a)) * cell * 0.36)
				draw_colored_polygon(pts, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-0.12, -0.2) * cell, c + Vector2(0.06, -0.24) * cell, c + Vector2(-0.02, -0.04) * cell]), Color(1, 1, 1, 0.7))
				draw_arc(c, cell * (0.46 + 0.05 * k), 0, TAU, 16, Color(col, 0.5), 2.0, true)
