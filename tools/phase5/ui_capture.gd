extends SceneTree
## Phase 5.7 desktop run: opens the real main menu against the configured
## server (debug default: the local stack), waits for the sign-in, then
## captures the main menu, the Online profile screen (before and after a
## name change) and Settings. Needs a display (xvfb-run on a server):
##
##   xvfb-run -s "-screen 0 720x1280x24" godot --rendering-driver opengl3 \
##       -s tools/phase5/ui_capture.gd -- --out=results/phase5/media_5_7 [--name="Maze Fox"]

var _out := "results/phase5/media_5_7"
var _name := "Maze Fox"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--name="):
			_name = a.trim_prefix("--name=")
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(file: String) -> void:
	await _frames(8)
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(_out)
	img.save_png("%s/%s" % [_out, file])
	print("SHOT %s/%s" % [_out, file])


func _find(n: Node, pred: Callable) -> Node:
	if pred.call(n):
		return n
	for c in n.get_children():
		var f := _find(c, pred)
		if f:
			return f
	return null


func _run() -> void:
	change_scene_to_file("res://scenes/main_menu.tscn")
	await _frames(5)
	var menu := current_scene
	var s := Online.service(self)
	var t0 := Time.get_ticks_msec()
	while (not s.is_online() or Online.profile(self).profile.is_empty()) and Time.get_ticks_msec() - t0 < 15000:
		if s.state in [NakamaService.State.UPDATE_REQUIRED, NakamaService.State.DISABLED]:
			break
		await _frames(5)
	print("STATE %s %s" % [s.state_name(), s.last_error])
	await _shot("1_main_menu.png")
	menu._show_online()
	await _shot("2_profile.png")
	var edit: LineEdit = _find(menu, func(n: Node) -> bool: return n is LineEdit)
	var save: Button = _find(menu, func(n: Node) -> bool: return n is Button and n.text == "Save name")
	if edit and save:
		edit.text = _name
		save.pressed.emit()
		t0 = Time.get_ticks_msec()
		while Online.profile(self).profile.get("display_name") != _name and Time.get_ticks_msec() - t0 < 5000:
			await _frames(3)
		await _shot("3_profile_saved.png")
		print("NAME %s" % Online.profile(self).profile.get("display_name"))
	menu._show_settings()
	await _frames(3)
	var scroll: ScrollContainer = _find(menu, func(n: Node) -> bool: return n is ScrollContainer)
	if scroll:
		scroll.scroll_vertical = 10000
	await _shot("4_settings_server.png")
	quit(0)
