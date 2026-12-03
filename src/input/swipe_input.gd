class_name SwipeInput
extends Node
## Touch input: a direction is emitted as soon as the finger has travelled
## `threshold_px` (no need to lift), so several turns fit in one touch.
## Keyboard arrows / WASD supported for desktop testing.

signal direction(dir: int)

@export var threshold_px := 36.0
var _anchor := Vector2.ZERO
var _touching := false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_touching = event.pressed
		_anchor = event.position
	elif event is InputEventScreenDrag and _touching:
		var delta: Vector2 = event.position - _anchor
		if delta.length() >= threshold_px:
			if absf(delta.x) > absf(delta.y):
				direction.emit(Dir.RIGHT if delta.x > 0 else Dir.LEFT)
			else:
				direction.emit(Dir.DOWN if delta.y > 0 else Dir.UP)
			_anchor = event.position
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_UP, KEY_W: direction.emit(Dir.UP)
			KEY_DOWN, KEY_S: direction.emit(Dir.DOWN)
			KEY_LEFT, KEY_A: direction.emit(Dir.LEFT)
			KEY_RIGHT, KEY_D: direction.emit(Dir.RIGHT)
