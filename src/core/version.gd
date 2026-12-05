class_name SimVersion
## Version constants. Bump SIM_VERSION whenever any golden state hash changes
## or the simulation gains a rule set, GEN_VERSION whenever generated level
## bytes change, PROTOCOL_VERSION whenever the wire format changes.
##
## Version 3 = version 2 + mode 2 (Arena large_timed). For modes 0 and 1 both
## versions run the same code and give byte-identical states, so version 2
## replays and golden results stay valid (docs/phase3-design.md §4).
## Version 4 = version 3 + ghost AI tiers and relative fright in the Arena
## modes (1, 2) (docs/phase4-plan.md, P1-P4). Classic (mode 0) is identical
## in versions 2, 3 and 4.

const SIM_VERSION := 4          ## recorded by every new match
const GEN_VERSION := 1
const PROTOCOL_VERSION := 1

## Versions this build can simulate and verify.
const SUPPORTED: Array[int] = [2, 3, 4]

const ERR_VERSION := "sim_version_mismatch"
const ERR_UNKNOWN_MODE := "unknown_mode"
const ERR_MODE_NOT_IN_VERSION := "mode_not_in_version"


## Mode ids (MatchConfig.MODE_*), repeated here as plain numbers so this
## class depends on no other class (it is used by MatchConfig, Simulation and
## the verifier; a class reference would make a dependency cycle).
const KNOWN_MODES: Array[int] = [0, 1, 2]   ## classic, arena_ffa, arena_timed


## Modes that exist in a simulation version (empty when unsupported).
static func modes_for(version: int) -> Array[int]:
	match version:
		2:
			return [0, 1]
		3, 4:
			return [0, 1, 2]
	return []


## "" when (version, mode) can be simulated, else one of the ERR_* codes.
## Version 2 with mode 2 is rejected, so no valid artifact carries it: an old
## client (version 2 only) rejects every mode 2 match as a version mismatch
## and can never run it as the old Arena mode.
static func check(version: int, mode: int) -> String:
	if not version in SUPPORTED:
		return ERR_VERSION
	if not mode in KNOWN_MODES:
		return ERR_UNKNOWN_MODE
	if not mode in modes_for(version):
		return ERR_MODE_NOT_IN_VERSION
	return ""
