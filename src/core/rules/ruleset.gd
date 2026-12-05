class_name Ruleset
extends RefCounted
## Numeric tuning (data, not code). Defaults depend only on (sim_version, mode)
## so the server, clients and replay verifier derive identical values; the
## serialized form is stored in replays and covered by `checksum()`.

const FORMAT := 1
## Format 2 = format 1 + ghost_tier (sim version 4, Arena modes only).
const FORMAT_TIERED := 2

var pac_speed: int = 330            ## units per tick (TILE = 1024)
var ghost_speed: int = 300
var ghost_fright_speed: int = 200
var ghost_tunnel_speed: int = 160
var ghost_eaten_speed: int = 600    ## eyes returning home (never collide)
var ghost_house_speed: int = 150    ## leaving the house
var corner_window: int = 200        ## late turn allowed this far past a centre
var pellet_slow: int = 0            ## units lost on the tick after eating a pellet
var collide_radius: int = 512       ## Manhattan units, sampled along the path
var turn_buffer_ticks: int = 9
var fright_ticks: int = 150
var pac_respawn_ticks: int = 90
var spawn_shield_ticks: int = 60
var ghost_respawn_ticks: int = 150  ## open levels without a house
var ghost_release_first: int = 0    ## ticks until the first ghost leaves
var ghost_release_step: int = 90    ## extra ticks for each further ghost
var ghost_house_return_ticks: int = 30
## Alternating scatter / chase durations, starting with scatter; chase
## forever after the last entry. Paused while any pac is powered.
var phase_schedule := PackedInt32Array([210, 600, 210, 600, 150, 600, 150])
var start_lives: int = 3
var extra_life_every: int = 10000   ## 0 = never
var bonus_at_percent := PackedInt32Array([30, 70])  ## of the level's items eaten
var bonus_ticks: int = 285
var bonus_tier_max: int = 8
var score_pellet: int = 10
var score_power: int = 50
var score_ghost_base: int = 200     ## doubles per ghost in one power period, max x8
var score_bonus_per_tier: int = 100
var score_level_clear: int = 1000   ## x min(level number, level_mult_max)
var level_mult_max: int = 10
var score_rival: int = 500          ## + victim's streak / rival_streak_div
var rival_streak_div: int = 10
var match_ticks: int = 30 * 180     ## timed modes: 3 minutes
## Ghost AI tier (sim version 4, Arena modes): 0 simple (the legacy brain),
## 1 shortest path with personalities, 2 coordinated pincers. -1 = not set:
## the ruleset is written in format 1, byte-identical to versions 2 and 3.
var ghost_tier: int = -1


static func defaults(mode: int) -> Ruleset:
	var r := Ruleset.new()
	if mode == MatchConfig.MODE_CLASSIC:
		r.spawn_shield_ticks = 0     ## the whole board resets on death instead
	else:
		r.extra_life_every = 0       ## lives are not used in FFA
	return r


func to_bytes() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.put_u16(FORMAT if ghost_tier < 0 else FORMAT_TIERED)
	for v in [pac_speed, ghost_speed, ghost_fright_speed, ghost_tunnel_speed, ghost_eaten_speed,
			ghost_house_speed, corner_window, pellet_slow, collide_radius, turn_buffer_ticks,
			fright_ticks, pac_respawn_ticks, spawn_shield_ticks, ghost_respawn_ticks,
			ghost_release_first, ghost_release_step, ghost_house_return_ticks, start_lives,
			extra_life_every, bonus_ticks, bonus_tier_max, score_pellet, score_power,
			score_ghost_base, score_bonus_per_tier, score_level_clear, level_mult_max,
			score_rival, rival_streak_div, match_ticks]:
		buf.put_32(v)
	for arr in [phase_schedule, bonus_at_percent]:
		buf.put_u16(arr.size())
		for v in arr:
			buf.put_32(v)
	if ghost_tier >= 0:
		buf.put_u8(ghost_tier)
	return buf.data_array


static func from_bytes(bytes: PackedByteArray) -> Ruleset:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.data_array = bytes
	if bytes.size() < 2:
		return null
	var format := buf.get_u16()
	if format != FORMAT and format != FORMAT_TIERED:
		return null
	var r := Ruleset.new()
	var names := ["pac_speed", "ghost_speed", "ghost_fright_speed", "ghost_tunnel_speed", "ghost_eaten_speed",
			"ghost_house_speed", "corner_window", "pellet_slow", "collide_radius", "turn_buffer_ticks",
			"fright_ticks", "pac_respawn_ticks", "spawn_shield_ticks", "ghost_respawn_ticks",
			"ghost_release_first", "ghost_release_step", "ghost_house_return_ticks", "start_lives",
			"extra_life_every", "bonus_ticks", "bonus_tier_max", "score_pellet", "score_power",
			"score_ghost_base", "score_bonus_per_tier", "score_level_clear", "level_mult_max",
			"score_rival", "rival_streak_div", "match_ticks"]
	if bytes.size() < 2 + names.size() * 4 + 4:
		return null
	for name in names:
		r.set(name, buf.get_32())
	for name in ["phase_schedule", "bonus_at_percent"]:
		var n := buf.get_u16()
		if buf.get_available_bytes() < n * 4:
			return null
		var arr := PackedInt32Array()
		for i in n:
			arr.append(buf.get_32())
		r.set(name, arr)
	if format == FORMAT_TIERED:
		if buf.get_available_bytes() < 1:
			return null
		r.ghost_tier = buf.get_u8()
		if r.ghost_tier > 2:
			return null
	return r


func checksum() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(to_bytes())
	return ctx.finish().hex_encode().substr(0, 16)
