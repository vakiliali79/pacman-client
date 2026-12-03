class_name ScriptedController
extends Controller
## Seeded pseudo-random "human" used by determinism tests and load tests:
## changes direction at random intervals. Uses its own DetRng, never the sim's.

var rng: DetRng
var next_change: int = 0


func _init(seed: int) -> void:
	rng = DetRng.new(seed)


func decide(sim: Simulation, _slot: int) -> int:
	if sim.state.tick < next_change:
		return Dir.NONE
	next_change = sim.state.tick + 3 + rng.range_n(25)
	return 1 + rng.range_n(4)
