class_name BotProfile
extends RefCounted
## Data for UtilityBot (docs/phase4-plan.md 4.5): skill by difficulty, style
## by personality. Profiles are plain data; the bot reads them, so tuning
## never touches the bot's code. Bots run outside the simulation (their
## inputs are recorded in replays), so profiles never affect verification.

enum Skill { EASY, NORMAL, HARD, EXPERT }
enum Style { BALANCED, GLUTTON, COWARD, PREDATOR }
const SKILL_NAMES: Array[String] = ["Easy", "Normal", "Hard", "Expert"]
const STYLE_NAMES: Array[String] = ["Balanced", "Glutton", "Coward", "Predator"]

var skill := Skill.NORMAL
var style := Style.BALANCED

# --- skill ---------------------------------------------------------------
## Tiles of path the bot plans over (items farther away are only a fallback).
var lookahead := 20
## A tile is safe when the bot arrives this many tiles before any danger.
var margin := 1
## Percent chance per new tile of a random (non-reversing) move.
var mistake_pct := 5
## Uses power orbs on purpose when danger is near (power play).
var power_play := false
## Hunts while Charged: ghosts it can reach in time, and with
## `hunt_rivals` uncharged rival pacs.
var hunts := true
var hunt_rivals := false
## Charge ticks kept in reserve when deciding whether prey is reachable.
var hunt_reserve := 45
## Treats Charged rivals as danger (they can eat it).
var fears_rivals := true
## Ghosts farther than this (path tiles) are not noticed (Easy: careless).
var danger_horizon := 999
## Discounts items a rival reaches first (race awareness).
var contest := false
## Safety by arrival time at the real pac and ghost speeds instead of a
## flat tile margin (a pac is faster than a ghost, so this finds more room).
var exact_timing := false
## Sees items beyond `lookahead` when none is nearer (Hard, Expert); the
## others wander until an item comes into view.
var sees_far := false
## Prefers items with more items next to them (efficient routes; Expert).
var clusters := false

# --- style (utility weights) -----------------------------------------------
var w_pellet := 10
var w_power := 25
var w_bonus := 60
var w_hunt := 60
## Extra caution (tiles added to the margin).
var caution := 0


static func make(skill_: int, style_: int = Style.BALANCED) -> BotProfile:
	var p := BotProfile.new()
	p.skill = skill_
	p.style = style_
	match skill_:
		Skill.EASY:
			p.lookahead = 6
			p.margin = 0
			p.mistake_pct = 30
			p.hunts = false
			p.fears_rivals = false
			p.danger_horizon = 5
		Skill.NORMAL:
			p.lookahead = 12
			p.margin = 1
			p.mistake_pct = 6
		Skill.HARD:
			p.lookahead = 18
			p.margin = 1
			p.sees_far = true
			p.exact_timing = true
			p.clusters = true
			p.mistake_pct = 4
			p.power_play = true
			p.hunt_rivals = true
			p.contest = true
		_:   # EXPERT
			p.lookahead = 40
			p.margin = 0
			p.sees_far = true
			p.clusters = true
			p.mistake_pct = 0
			p.power_play = true
			p.hunt_rivals = true
			p.hunt_reserve = 30
			p.contest = true
			p.exact_timing = true
	match style_:
		Style.GLUTTON:
			p.w_pellet = 16
			p.w_hunt = 30
			p.caution = -1
		Style.COWARD:
			p.w_hunt = 20
			p.caution = 2
		Style.PREDATOR:
			p.w_power = 50
			p.w_hunt = 120
			p.hunts = true
	p.margin = maxi(0, p.margin + p.caution)
	return p


## The profile for an offline difficulty preset (Easy, Normal, Hard) or
## Expert (bot-only, P6), with a style.
static func for_difficulty(d: int, style_: int = Style.BALANCED) -> BotProfile:
	return make(clampi(d, Skill.EASY, Skill.EXPERT), style_)


func label() -> String:
	return "%s %s" % [SKILL_NAMES[skill], STYLE_NAMES[style]]
