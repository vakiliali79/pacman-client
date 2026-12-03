class_name GhostBrain
## Phase 0 ghost AI (tier 0): at each tile centre pick the open, non-reversing
## neighbour closest (squared distance) to the target pac. Frightened ghosts
## pick randomly from the simulation RNG. Deterministic by construction.


static func choose_dir(sim: Simulation, g: GhostState) -> int:
	var lvl := sim.level
	var options: Array[int] = []
	for d in Dir.ORDER:
		if d != Dir.opposite(g.dir) and lvl.is_open(g.tx + Dir.DX[d], g.ty + Dir.DY[d]):
			options.append(d)
	if options.is_empty():
		var back := Dir.opposite(g.dir)
		return back if back != Dir.NONE and lvl.is_open(g.tx + Dir.DX[back], g.ty + Dir.DY[back]) else Dir.NONE
	if options.size() == 1:
		return options[0]
	var target := _target_pac(sim, g)
	if g.mode == GhostState.MODE_FRIGHTENED or target == null:
		return options[sim.state.rng.range_n(options.size())]
	var best := options[0]
	var best_d := 0x7FFFFFFF
	for d in options:
		var dx := g.tx + Dir.DX[d] - target.tx
		var dy := g.ty + Dir.DY[d] - target.ty
		var dist := dx * dx + dy * dy
		if dist < best_d:
			best_d = dist
			best = d
	return best


static func _target_pac(sim: Simulation, g: GhostState) -> PacState:
	var best: PacState = null
	var best_d := 0x7FFFFFFF
	for p in sim.state.pacs:
		if not p.alive or p.power_ticks > 0:
			continue
		var d := absi(p.tx - g.tx) + absi(p.ty - g.ty)
		if d < best_d:
			best_d = d
			best = p
	return best
