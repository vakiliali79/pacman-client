class_name Ruleset
extends RefCounted
## Numeric tuning. Will become a .tres Resource in Phase 1; plain object for now.

var pac_speed: int = 330            ## units per tick (TILE = 1024)
var ghost_speed: int = 300
var ghost_fright_speed: int = 200
var turn_buffer_ticks: int = 9
var fright_ticks: int = 150
var pac_respawn_ticks: int = 90
var spawn_shield_ticks: int = 60
var ghost_respawn_ticks: int = 150
var start_lives: int = 3
var score_pellet: int = 10
var score_power: int = 50
var score_ghost_base: int = 200
var score_rival: int = 500
var match_ticks: int = 30 * 180     ## 3 minutes
