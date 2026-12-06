class_name MenuBackdrop
extends Control
## Phase 6 menu background: the pre-rendered neon arena (assets/ui/bg_menu.png,
## cropped to cover any aspect ratio) with slow drifting light motes.
##
## Battery: menus run in low-processor mode, so this redraws at most
## AMBIENT_FPS and stops after IDLE_STOP seconds without input; any input
## starts it again. `animate = false` keeps it still (tests, captures).

const AMBIENT_FPS := 30.0
const IDLE_STOP := 30.0
const MOTES := 18

var animate := true
var _t := 0.0
var _acc := 0.0
var _idle := 0.0
var _bg := TextureRect.new()
var _motes := []   # [x (0..1), speed, size, colour, phase]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.texture = load(Art.BG_MENU_PATH)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var cols := [Palette.ELECTRIC, Palette.PURPLE, Palette.MAGENTA, Palette.CYAN]
	for i in MOTES:
		_motes.append([rng.randf(), rng.randf_range(0.01, 0.035), rng.randf_range(18.0, 46.0),
				cols[i % cols.size()], rng.randf()])
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey:
		_idle = 0.0


func _process(delta: float) -> void:
	if not animate or _idle > IDLE_STOP:
		_idle += delta
		return
	_idle += delta
	_t += delta
	_acc += delta
	if _acc >= 1.0 / AMBIENT_FPS:
		_acc = 0.0
		queue_redraw()


func _draw() -> void:
	# motes rise slowly over the upper two thirds and fade at the ends
	for m in _motes:
		var y := 1.0 - fmod(m[4] + _t * m[1], 1.0)
		var x: float = m[0] + 0.02 * sin(_t * 0.7 + m[4] * 9.0)
		var fade := sin(y * PI)
		var p := Vector2(x * size.x, y * size.y * 0.7)
		Art.draw(self, "fx_glow", p, m[2], Color(m[3], 0.35 * fade))
		Art.draw(self, "fx_spark", p, m[2] * 0.35, Color(1, 1, 1, 0.5 * fade))
