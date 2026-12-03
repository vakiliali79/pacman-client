extends SceneTree
## Re-runs one fuzz seed and dumps actor states around a tick:
##   godot --headless -s tools/fuzz/debug_seed.gd -- <seed> <tick>
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	InvariantFuzz.debug_tick = int(a[1])
	var c := InvariantFuzz.make_case(int(a[0]))
	var cfg: MatchConfig = c["cfg"]
	print("case: ", c["level_ref"], " mode ", cfg.mode, " players ", cfg.player_count, " ghosts ", cfg.ghost_count, " tuned ", c["tuned"], " pac ", cfg.ruleset.pac_speed, " ghost ", cfg.ruleset.ghost_speed, " fright ", cfg.ruleset.ghost_fright_speed, " corner ", cfg.ruleset.corner_window)
	print(InvariantFuzz.run_seed(int(a[0])))
	quit()
