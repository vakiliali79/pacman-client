class_name LevelCatalog
## Named level sets. A replay stores one of these references; the verifier
## rebuilds the same first level and the same level sequence from it.

const CLASSIC := "classic:v1"           ## alternating mazes A, B, A, B, ...
const CLASSIC_MINI := "test:classic_mini" ## test-only: few items per level
const ARENA_LARGE := ArenaMazes.REF_LARGE  ## "arena:large_v1", Large Arena (Phase 3.2)


## First level of a set (null when unknown).
static func first_level(ref: String) -> LevelData:
	match ref:
		CLASSIC:
			return ClassicMazes.maze(0)
		CLASSIC_MINI:
			return ClassicMazes.mini(0)
	if ref.begins_with("arena:"):
		return ArenaMazes.by_ref(ref)
	return TestMazes.by_ref(ref)


## Callable(level_index) -> LevelData for the set, or an invalid Callable for
## single-level sets (the simulation then repeats its first level).
static func source(ref: String) -> Callable:
	match ref:
		CLASSIC:
			return _cached(func(i: int) -> LevelData: return ClassicMazes.maze(i))
		CLASSIC_MINI:
			return _cached(func(i: int) -> LevelData: return ClassicMazes.mini(i))
	return Callable()


## Builds a simulation for a level set.
static func new_simulation(cfg: MatchConfig, ref: String) -> Simulation:
	var lvl := first_level(ref)
	assert(lvl != null, "unknown level set " + ref)
	return Simulation.new(cfg, lvl, source(ref))


static func max_players(ref: String) -> int:
	var lvl := first_level(ref)
	return 0 if lvl == null else lvl.pac_spawns.size()


## Mazes alternate, so cache the two layouts instead of re-parsing them.
static func _cached(make: Callable) -> Callable:
	var cache := {}
	return func(i: int) -> LevelData:
		var key := i % 2
		if not cache.has(key):
			cache[key] = make.call(key)
		return cache[key]
