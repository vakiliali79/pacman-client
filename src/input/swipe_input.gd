class_name SwipeInput
extends Node
## Touch input: a direction is emitted as soon as the finger has travelled
## `threshold_dp` density-independent pixels (no need to lift), so several
## turns fit in one touch. Keyboard arrows / WASD for desktop testing.
## Touches already handled by GUI controls (D-pad, buttons) never get here.

signal direction(dir: int)
signal touched(at: Vector2)

@export var threshold_dp := 11.0
var _anchor := Vector2.ZERO
var _finger := -1
## Viewport rectangles where a touch never starts a swipe (Large Arena: the
## minimap and the leaderboard, design §6.5). Empty elsewhere.
var exclude: Array[Rect2] = []
## Touches discarded because they started in an excluded rectangle (tests).
var excluded_touches := 0


## Swipe distance in viewport units for the current screen density.
func threshold_px() -> float:
	return threshold_dp * dp_to_viewport()


static func dp_to_viewport() -> float:
	var dpi := float(DisplayServer.screen_get_dpi())
	if dpi <= 0.0:
		dpi = 160.0
	var win := Vector2(DisplayServer.window_get_size())
	var vp: Vector2 = win
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		vp = tree.root.get_visible_rect().size
	var scale: float = vp.x / maxf(1.0, win.x)
	return dpi / 160.0 * scale


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		# a press on the tracked finger means its release was lost (app switch)
		if event.pressed and _excluded(event.position):
			excluded_touches += 1
			if event.index == _finger:
				_finger = -1
		elif event.pressed and (_finger < 0 or event.index == _finger):
			_finger = event.index
			_anchor = event.position
			touched.emit(event.position)
		elif not event.pressed and event.index == _finger:
			_finger = -1
	elif event is InputEventScreenDrag and event.index == _finger:
		feed_drag(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_UP, KEY_W: direction.emit(Dir.UP)
			KEY_DOWN, KEY_S: direction.emit(Dir.DOWN)
			KEY_LEFT, KEY_A: direction.emit(Dir.LEFT)
			KEY_RIGHT, KEY_D: direction.emit(Dir.RIGHT)


## Drag handling, separate for tests. Returns the emitted direction or NONE.
func feed_drag(pos: Vector2, threshold: float = -1.0) -> int:
	var th := threshold if threshold > 0.0 else threshold_px()
	var delta := pos - _anchor
	if delta.length() < th:
		return Dir.NONE
	var d: int
	if absf(delta.x) > absf(delta.y):
		d = Dir.RIGHT if delta.x > 0 else Dir.LEFT
	else:
		d = Dir.DOWN if delta.y > 0 else Dir.UP
	_anchor = pos
	direction.emit(d)
	return d


func _excluded(p: Vector2) -> bool:
	for r in exclude:
		if r.has_point(p):
			return true
	return false


## Forgets the tracked finger (app in the background).
func reset() -> void:
	_finger = -1


func begin_at(pos: Vector2) -> void:
	_anchor = pos
