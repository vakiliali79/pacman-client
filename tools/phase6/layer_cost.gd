extends SceneTree
## Phase 6 diagnostic: draw calls of Arena play with each screen layer hidden
## in turn (the drop is that layer's cost). Host numbers, same frame window.
##   xvfb-run godot --rendering-driver opengl3 --resolution 1080x2400 -s tools/phase6/layer_cost.gd


func _avg(frames: int) -> float:
	var dc := 0.0
	for i in frames:
		await process_frame
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	return dc / frames


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if "--menu" in OS.get_cmdline_user_args():
		var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
		root.add_child(menu)
		for i in 60:
			await process_frame
		print("LAYER_COST root children with menu: ", root.get_children().map(func(n: Node) -> String: return n.name))
		menu.queue_free()
		for i in 3:
			await process_frame
	var setup := GameSetup.arena(Difficulty.NORMAL, 7)
	setup.seed = 12345
	setup.autopilot = true
	var gs: Node = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	for i in 330:
		await process_frame
	var targets := {"maze": gs.view._maze_tex, "items": gs.view.items, "pulse": gs.view.pulse,
			"actors": gs.view.actors, "fx": gs.view.fx, "hud": gs.hud, "dpad": gs.dpad, "bg": gs._bg}
	var out := {"all": await _avg(60)}
	for k in targets:
		targets[k].visible = false
		out["without_" + k] = await _avg(60)
		targets[k].visible = true
	for ch in gs.get_children():
		if ch is CanvasItem and ch.visible:
			ch.visible = false
			out["without_child_%s_%s" % [ch.name, ch.get_class()]] = await _avg(30)
			ch.visible = true
	out["root_children"] = root.get_children().map(func(n: Node) -> String: return n.name)
	print("LAYER_COST ", out)
	quit(0)
