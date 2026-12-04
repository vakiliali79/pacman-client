class_name GhostAI
## Version 4 ghost AI for the Arena modes (docs/phase4-plan.md, P1-P3):
## tier 0 = the legacy simple brain, tier 1 = shortest-path steering with
## personalities, tier 2 = tier 1 + coordinated pincers. Classic and
## versions 2/3 never come here (Simulation.ghost_tier < 0 -> GhostBrain).
## Deterministic: only simulation state and the simulation RNG.


static func choose_dir(sim: Simulation, g: GhostState) -> int:
	return GhostBrain.choose_dir(sim, g)
