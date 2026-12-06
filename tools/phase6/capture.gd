extends SceneTree
## Phase 6: screenshots and render metrics of the real screens at one window
## size. Needs a display (xvfb on a server):
##
##   xvfb-run -s "-screen 0 2600x2600x24" godot --rendering-driver opengl3 \
##       --resolution 1080x2400 -s tools/phase6/capture.gd -- --out=results/phase6/captures/9x20
##
## The window size comes from --resolution (window_set_size has no effect
## under a bare Xvfb); metrics.json records the size actually rendered.
##
## Shots: main menu; Classic, Arena and Large Arena in play (autopilot, fixed
## seeds), each with draw calls / objects / texture memory averaged over the
## measured frames; and the end screens (--ends). metrics.json goes next to
## the shots. Host numbers only: they compare builds, they are not phone FPS.

var _out := "results/phase6/captures"
var _size := Vector2i(720, 1280)
var _ends := false
var _only := ""
var _metrics := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			_size = Vector2i(int(p[0]), int(p[1]))
		elif a == "--ends":
			_ends = true
		elif a.begins_with("--only="):
			_only = a.trim_prefix("--only=")
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(file: String) -> void:
	await _frames(4)
	var img := root.get_texture().get_image()
	img.save_png("%s/%s.png" % [_out, file])
	print("capture: ", file)


## Averages over the frames in which `gs` (if given) is in the PLAYING
## phase with no menu open, so end screens and pauses do not count as play.
func _measure(key: String, frames: int, gs: Node = null) -> void:
	var dc := 0.0
	var obj := 0.0
	var n := 0
	for i in frames:
		await process_frame
		if gs != null and (gs.session.phase != GameSession.Phase.PLAYING or gs.overlay.menu_open()):
			continue
		n += 1
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		obj += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	_metrics[key] = {
		"frames_measured": n,
		"draw_calls_avg": snappedf(dc / maxi(n, 1), 0.1),
		"objects_avg": snappedf(obj / maxi(n, 1), 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.01),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.01),
	}


func _clear_scene() -> void:
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await _frames(3)


func _game(setup: GameSetup) -> Node:
	await _clear_scene()
	setup.seed = 12345
	setup.autopilot = true
	var gs: Node = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	current_scene = gs
	return gs


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	await _frames(10)
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(40)
	await _shot("menu_main")
	await _measure("menu", 60)

	var modes := [["classic", GameSetup.classic(Difficulty.NORMAL, 0)],
			["arena", GameSetup.arena(Difficulty.NORMAL, 7)],
			["large", GameSetup.arena_large(Difficulty.NORMAL, 7)]]
	for m in modes:
		if _only != "" and m[0] != _only:
			continue
		var gs := await _game(m[1])
		await _frames(150)
		await _measure("play_" + m[0], 300, gs)   # from READY on: play frames only
		await _shot("play_" + m[0])
		await _frames(170)
		await _shot("play_%s_b" % m[0])
		if _ends:
			await _end_screens(gs, m[0])

	var f := FileAccess.open("%s/metrics.json" % _out, FileAccess.WRITE)
	_metrics["window"] = str(DisplayServer.window_get_size())
	_metrics["viewport"] = str(root.get_visible_rect().size)
	f.store_string(JSON.stringify(_metrics, "  "))
	f.close()
	print("capture: done ", _metrics)
	quit(0)


## End screens built from the live session (the same calls the game makes).
func _end_screens(gs: Node, mode: String) -> void:
	if gs.has_method("debug_show_end"):
		for variant in ["victory", "defeat"]:
			gs.debug_show_end(variant)
			await _frames(50)
			await _shot("end_%s_%s" % [mode, variant])
