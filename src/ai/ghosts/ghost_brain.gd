class_name GhostBrain
## Tier-0 ghost AI. At each tile centre an ACTIVE or FRIGHTENED ghost picks
## the open, non-reversing neighbour closest (squared distance) to its target:
## * scatter phase: its home corner (by ghost id);
## * chase phase: the nearest alive, unpowered pac;
## * frightened: random choice from the simulation RNG.
## Ghosts returning to / leaving the house follow precomputed distance fields.
## Deterministic by construction. Personalities and tiers arrive in Phase 4.


static func choose_dir(sim: Simulation, g: GhostState) -> int:
	var lvl := sim.level
	var mask := lvl.pac_dirs[g.ty * lvl.width + g.tx]
	var back := Dir.opposite(g.dir)
	var options: Array[int] = []
	for d in Dir.ORDER:
		if d != back and mask & (1 << d) != 0:
			options.append(d)
	if options.is_empty():
		return back if back != Dir.NONE and mask & (1 << back) != 0 else Dir.NONE
	if options.size() == 1:
		return options[0]
	if g.mode == GhostState.MODE_FRIGHTENED:
		return options[sim.state.rng.range_n(options.size())]
	var tx: int
	var ty: int
	if sim.is_scatter():
		var corner := g.id % 4
		tx = lvl.width - 1 if corner == 0 or corner == 2 else 0
		ty = 0 if corner < 2 else lvl.height - 1
	else:
		var target := _target_pac(sim, g)
		if target == null:
			return options[sim.state.rng.range_n(options.size())]
		tx = target.tx
		ty = target.ty
	var best := options[0]
	var best_d := 0x7FFFFFFF
	for d in options:
		var dx := g.tx + Dir.DX[d] - tx
		var dy := g.ty + Dir.DY[d] - ty
		var dist := dx * dx + dy * dy
		if dist < best_d:
			best_d = dist
			best = d
	return best


## Direction that descends the distance field (gate allowed). Reversing is
## allowed; ties keep the fixed Dir.ORDER.
static func home_dir(lvl: LevelData, g: GhostState, field: PackedInt32Array) -> int:
	var best := Dir.NONE
	var best_d := field[lvl.idx(g.tx, g.ty)]
	for d in Dir.ORDER:
		var nx := g.tx + Dir.DX[d]
		var ny := g.ty + Dir.DY[d]
		if lvl.is_ghost_open(nx, ny) and field[lvl.idx(nx, ny)] < best_d:
			best_d = field[lvl.idx(nx, ny)]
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
