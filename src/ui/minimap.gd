class_name Minimap
extends Control
## Large Arena minimap (design §6.5): the whole map as a static texture
## built once per level, one dot per alive pac in its slot colour (the human
## larger, gold ring, drawn last), and the camera frame. Ghosts, pellets and
## the fruit are not shown. Informational only: mouse_filter IGNORE, and
## GameScreen excludes its rectangle from swipes.
##
## It only reads what the renderer reads (the level, the actors' draw
## positions, `alive`, the slot) and the camera's visible rectangle.

const FADED := 0.3
const FADE_SECONDS := 0.2
const GHOST_NEAR := 3          ## tiles: a ghost this close to the human also fades it
const WALL := Color("26458c")   # every slot colour >= 3:1 against it (design §6.5)
const CORRIDOR := Color("05060f")
const FRAME := Color(1, 1, 1, 0.85)

var view: GameView
var tile := 4.0                ## canvas units per map tile
var dot := 10.0                ## pac dot size (canvas units)
var you_dot := 14.0            ## the human's dot
var faded := false             ## the human (or a ghost near it) is under the minimap
var _tex: ImageTexture
var _level := -1
var _alpha := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Sets the scale: `tile_` canvas units per tile, dot sizes for the layout.
func configure(view_: GameView, tile_: float, dot_: float, you_dot_: float) -> void:
	view = view_
	tile = tile_
	dot = dot_
	you_dot = you_dot_
	var lvl := view.session.sim.level
	size = Vector2(lvl.width, lvl.height) * tile
	_level = -1
	_alpha = 1.0
	modulate.a = 1.0
	queue_redraw()


## Minimap tile size (design §6.5): at least 4 canvas units and 4 physical
## pixels, at most `preferred`, capped by the space.
static func tile_for(space: Vector2, map_tiles: Vector2i, pixel_scale: float, preferred: float) -> float:
	var t := maxf(preferred, maxf(4.0, ceilf(4.0 / maxf(pixel_scale, 0.0001))))
	return maxf(1.0, minf(t, floorf(minf(space.x / map_tiles.x, space.y / map_tiles.y))))


func _build_texture() -> void:
	var lvl := view.session.sim.level
	var img := Image.create(lvl.width, lvl.height, false, Image.FORMAT_RGBA8)
	for y in lvl.height:
		for x in lvl.width:
			img.set_pixel(x, y, WALL if lvl.tiles[lvl.idx(x, y)] == LevelData.WALL else CORRIDOR)
	_tex = ImageTexture.create_from_image(img)
	_level = view.session.sim.state.level_index


## Map tile coordinates -> minimap canvas position (tile centre).
func to_minimap(tile_pos: Vector2) -> Vector2:
	return (tile_pos + Vector2(0.5, 0.5)) * tile


## Per frame: dots move every frame; fade when the human (or a ghost within
## GHOST_NEAR tiles of it) is drawn under the minimap rectangle.
func refresh(delta: float) -> void:
	if view == null or not visible:
		return
	var under := false
	var my_rect := get_global_rect()
	var st := view.session.sim.state
	var me := st.pacs[GameSession.HUMAN]
	if me.alive:
		var mp := view.actors.draw_pos(GameSession.HUMAN, me)
		under = my_rect.has_point(_screen_of(mp))
		for g in st.ghosts:
			if under:
				break
			var gp := view.actors.draw_pos(st.pacs.size() + g.id, g)
			if gp.distance_to(mp) <= GHOST_NEAR and my_rect.has_point(_screen_of(gp)):
				under = true
	faded = under
	var goal := FADED if under else 1.0
	_alpha = move_toward(_alpha, goal, delta * (1.0 - FADED) / FADE_SECONDS)
	modulate.a = _alpha
	queue_redraw()


## Screen position of a map tile position (as drawn by the GameView).
func _screen_of(tile_pos: Vector2) -> Vector2:
	return view.get_global_rect().position + view.world.position + (tile_pos + Vector2(0.5, 0.5)) * view.cell


## Dot centres of the pacs shown, by slot (alive only), for tests.
func dot_positions() -> Dictionary:
	var out := {}
	var st := view.session.sim.state
	for p in st.pacs:
		if p.alive:
			out[p.id] = to_minimap(view.actors.draw_pos(p.id, p))
	return out


## The camera frame in minimap coordinates.
func frame_rect() -> Rect2:
	var r := view.camera.visible_rect() if view.camera != null else Rect2(Vector2.ZERO, view.size)
	var k := tile / view.cell
	return Rect2(r.position * k, r.size * k)


func _draw() -> void:
	if view == null:
		return
	if _level != view.session.sim.state.level_index:
		_build_texture()
	var lvl := view.session.sim.level
	draw_texture_rect(_tex, Rect2(Vector2.ZERO, Vector2(lvl.width, lvl.height) * tile), false)   # nearest filter (set in _init)
	draw_rect(frame_rect(), FRAME, false, 1.5)
	var dots := dot_positions()
	for slot: int in dots:
		if slot != GameSession.HUMAN:
			draw_circle(dots[slot], dot / 2.0, Palette.PACS[slot % Palette.PACS.size()])
	if dots.has(GameSession.HUMAN):
		var c: Vector2 = dots[GameSession.HUMAN]
		draw_circle(c, you_dot / 2.0 + 2.5, Palette.GOLD)
		draw_circle(c, you_dot / 2.0, Palette.PACS[0])
