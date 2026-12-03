class_name DPad
extends Control
## Optional on-screen D-pad. The direction follows the finger's angle from
## the pad centre, so sliding between arms changes direction without lifting.
## Emits the held direction (Dir.NONE on release).

signal held(dir: int)

var dir := Dir.NONE
var _finger := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger < 0:
			_finger = event.index
			_set_dir(dir_for(event.position))
		elif not event.pressed and event.index == _finger:
			_finger = -1
			_set_dir(Dir.NONE)
		accept_event()
	elif event is InputEventScreenDrag and event.index == _finger:
		_set_dir(dir_for(event.position))
		accept_event()


## Direction for a point in local coordinates (dead zone in the middle).
func dir_for(local: Vector2) -> int:
	var v := local - size / 2.0
	if v.length() < minf(size.x, size.y) * 0.1:
		return dir
	if absf(v.x) > absf(v.y):
		return Dir.RIGHT if v.x > 0 else Dir.LEFT
	return Dir.DOWN if v.y > 0 else Dir.UP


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
