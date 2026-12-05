class_name DPad
extends Control
## Optional on-screen D-pad. The direction follows the finger's angle from
## the pad centre, so sliding between arms changes direction without lifting.
## Emits the held direction (Dir.NONE on release).

signal held(dir: int)

var dir := Dir.NONE
var _tex: Texture2D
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
	# Phase 6 style from assets/ui/dpad.png (one texture, one batch): glass
	# disc with a neon rim, chevron arrows; the held direction lights up.
	# Drawing only; input is unchanged.
	var c := size / 2.0
	var r := minf(size.x, size.y) / 2.0
	if _tex == null:
		_tex = load("res://assets/ui/dpad.png")
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	draw_texture_rect_region(_tex, Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), Rect2(0, 0, 256, 256))
	for d in Dir.ORDER:
		var v := Vector2(Dir.DX[d], Dir.DY[d])
		var at := c + v * r * 0.64
		var on := d == dir
		if on:
			draw_texture_rect_region(_tex, Rect2(at - Vector2(r, r) * 0.5, Vector2(r, r)), Rect2(384, 0, 128, 128), Color(Palette.ACCENT, 0.6))
		draw_set_transform(at, v.angle(), Vector2.ONE)
		var a := r * 0.42
		draw_texture_rect_region(_tex, Rect2(Vector2(-a, -a) * 0.5, Vector2(a, a)), Rect2(256, 0, 128, 128),
				Palette.ACCENT if on else Color(Palette.TEXT, 0.65))
	draw_set_transform(Vector2.ZERO)
