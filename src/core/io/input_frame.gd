class_name InputFrame
extends RefCounted
## Direction intents for one tick, one byte per player slot (Dir.NONE = no new input).

var dirs := PackedByteArray()


func _init(player_count: int = 0) -> void:
	dirs.resize(player_count)


func set_dir(slot: int, d: int) -> void:
	if Dir.is_valid(d):
		dirs[slot] = d
