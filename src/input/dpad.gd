class_name DPad
extends Control
## Optional on-screen D-pad. The direction follows the finger's angle from
## the pad centre, so sliding between arms changes direction without lifting.
## Emits the held direction (Dir.NONE on release).

signal held(dir: int)

var dir := Dir.NONE
## Off while a menu is open, so taps reach its buttons (this reads touches
## in _input, before the GUI).
var enabled := true: set = set_enabled
var _finger := -1


func _init() -> void:
	# Raw touches are read in _input (any finger); the emulated mouse events
	# the GUI would get only cover the first finger.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _input(event: InputEvent) -> void:
	if not enabled or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var local: Vector2 = event.position - global_position
		# a press on the tracked finger means its release was lost (app switch)
		if event.pressed and (_finger < 0 or event.index == _finger) and Rect2(Vector2.ZERO, size).has_point(local):
			_finger = event.index
			_set_dir(dir_for(local))
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == _finger:
			_finger = -1
			_set_dir(Dir.NONE)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _finger:
		_set_dir(dir_for(event.position - global_position))
		get_viewport().set_input_as_handled()


## Direction for a point in local coordinates (dead zone in the middle).
func dir_for(local: Vector2) -> int:
	var v := local - size / 2.0
	if v.length() < minf(size.x, size.y) * 0.1:
		return dir
	if absf(v.x) > absf(v.y):
		return Dir.RIGHT if v.x > 0 else Dir.LEFT
	return Dir.DOWN if v.y > 0 else Dir.UP


func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		release()


## Lets go of any held direction (menu opened, app in the background).
func release() -> void:
	_finger = -1
	_set_dir(Dir.NONE)


func _set_dir(d: int) -> void:
	if d != dir:
		dir = d
		held.emit(d)
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) / 2.0
	draw_circle(c, r, Color(Palette.BG_PANEL, 0.55))
	draw_arc(c, r - 2.0, 0, TAU, 40, Color(Palette.ACCENT, 0.35), 3.0, true)
	for d in Dir.ORDER:
		var v := Vector2(Dir.DX[d], Dir.DY[d])
		var side := Vector2(-v.y, v.x)
		var tip := c + v * r * 0.78
		var base := c + v * r * 0.42
		var col := Palette.ACCENT if d == dir else Color(Palette.TEXT, 0.55)
		draw_colored_polygon(PackedVector2Array([tip, base + side * r * 0.22, base - side * r * 0.22]), col)
