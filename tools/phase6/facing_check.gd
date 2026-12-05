extends SceneTree
## Phase 6: renders the player drone facing right, left, down and up (no
## canvas transforms, Art.draw_facing) to check flips and transposes.
##   xvfb-run godot --rendering-driver opengl3 --resolution 512x160 -s tools/phase6/facing_check.gd -- --out=FILE


class Probe extends Node2D:
	func _draw() -> void:
		draw_rect(Rect2(0, 0, 512, 160), Palette.BG)
		var dirs := [Dir.RIGHT, Dir.LEFT, Dir.DOWN, Dir.UP]
		for i in 4:
			var c := Vector2(64 + i * 128, 80)
			Art.draw_facing(self, "player_body_0", c, 120, 120, dirs[i], Palette.PACS[0])
			Art.draw_facing(self, "player_detail_0", c, 120, 120, dirs[i])


func _initialize() -> void:
	var out := "facing.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.add_child(Probe.new())
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out)
	quit(0)
