class_name Controller
extends RefCounted
## Produces a direction intent for one pac slot each tick.
## Human, bot and network controllers all implement this interface, so bots can
## play offline, back-fill online matches and take over for disconnected players.


func decide(_sim: Simulation, _slot: int) -> int:
	return Dir.NONE
