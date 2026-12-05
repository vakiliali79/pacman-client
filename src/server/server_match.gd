class_name ServerMatch
extends RefCounted
## One authoritative match on the Arena Server. Wraps a Simulation; owns the
## mapping slot <-> network peer, input intake, snapshots and the
## disconnect / reconnect policy.

enum Phase { WAITING, RUNNING, ENDED, ABORTED }

const JOIN_TIMEOUT_MS := 15000
const GRACE_MS := 45000
const BOT_TAKEOVER_MS := 3000

var match_id: String
var config: MatchConfig
var sim: Simulation
var phase: int = Phase.WAITING
var created_ms: int
var ended_ms: int = 0
var end_sent: bool = false
var slot_peer: PackedInt32Array      ## -1 = no peer
var slot_last_seq: PackedInt32Array
var slot_pending_dir: PackedByteArray
var slot_disconnected_ms: PackedInt64Array
var slot_user: PackedStringArray
var bots: Dictionary = {}            ## slot -> Controller
var step_usec_total: int = 0
var steps: int = 0


func _init(id: String, cfg: MatchConfig, level: LevelData) -> void:
	match_id = id
	config = cfg
	sim = Simulation.new(cfg, level)
	created_ms = Time.get_ticks_msec()
	var n := cfg.player_count
	slot_peer.resize(n); slot_peer.fill(-1)
	slot_last_seq.resize(n)
	slot_pending_dir.resize(n)
	slot_disconnected_ms.resize(n)
	slot_user.resize(n)


func joined_count() -> int:
	var c := 0
	for p in slot_peer:
		if p != -1:
			c += 1
	return c


func attach(slot: int, peer: int, user_id: String) -> int:
	## Returns the previous peer bound to the slot (or -1); caller drops it.
	var old := slot_peer[slot]
	slot_peer[slot] = peer
	slot_user[slot] = user_id
	slot_disconnected_ms[slot] = 0
	bots.erase(slot)
	return old


func detach_peer(peer: int) -> void:
	for s in slot_peer.size():
		if slot_peer[s] == peer:
			slot_peer[s] = -1
			slot_disconnected_ms[s] = Time.get_ticks_msec()


func on_input(slot: int, bytes: PackedByteArray) -> void:
	var b := NetMsg.reader(bytes)
	b.get_u8()
	b.get_u16()
	var n := b.get_u8()
	for i in n:
		var seq := b.get_u16()
		var d := b.get_u8()
		if seq > slot_last_seq[slot] and Dir.is_valid(d):
			slot_last_seq[slot] = seq
			slot_pending_dir[slot] = d


## Backfill and disconnect-takeover bot for slot `s`: from version 4 a
## Normal UtilityBot with a style by slot; versions 2/3 keep the Phase 3
## server bot (SimpleBot with stable navigation).
static func server_bot(cfg: MatchConfig, s: int) -> Controller:
	if cfg.sim_version >= 4:
		return UtilityBot.with_profile(BotProfile.Skill.NORMAL, s % BotProfile.Style.size(), cfg.seed * 31 + s)
	return SimpleBot.navigator(cfg.seed * 31 + s)


## Called by MatchHost at 30 Hz. Returns events of this tick.
func tick(now_ms: int) -> Array[SimEvent]:
	if phase == Phase.WAITING:
		if joined_count() == 0 and now_ms - created_ms > JOIN_TIMEOUT_MS:
			phase = Phase.ABORTED     # empty match: clean up
			return []
		if joined_count() == config.player_count or now_ms - created_ms > JOIN_TIMEOUT_MS:
			for s in config.player_count:
				if slot_peer[s] == -1:
					bots[s] = server_bot(config, s)
			phase = Phase.RUNNING
		else:
			return []
	if phase != Phase.RUNNING:
		return []
	if _all_humans_gone_for(now_ms, GRACE_MS):
		phase = Phase.ABORTED         # abandoned: nobody to play for
		return []
	var f := InputFrame.new(config.player_count)
	for s in config.player_count:
		if slot_peer[s] == -1 and slot_disconnected_ms[s] > 0 and not bots.has(s) and now_ms - slot_disconnected_ms[s] > BOT_TAKEOVER_MS:
			bots[s] = server_bot(config, s)   # casual policy: bot takeover until the player returns
		if bots.has(s):
			f.dirs[s] = (bots[s] as Controller).decide(sim, s)
		else:
			f.dirs[s] = slot_pending_dir[s]
			slot_pending_dir[s] = Dir.NONE
	var t0 := Time.get_ticks_usec()
	var evs := sim.step(f)
	step_usec_total += Time.get_ticks_usec() - t0
	steps += 1
	if sim.state.ended:
		phase = Phase.ENDED
		ended_ms = now_ms
	return evs


func _all_humans_gone_for(now_ms: int, ms: int) -> bool:
	var had_humans := false
	for s in config.player_count:
		if slot_peer[s] != -1:
			return false
		if slot_user[s] == "":
			continue   # bot-only slot from the start
		had_humans = true
		if now_ms - slot_disconnected_ms[s] < ms:
			return false
	return had_humans


## Final standings in the mode's display order, with the mode's ranks()
## (mode 2: score, then items; ties share a rank and skip the next), the
## same ranking the offline results screen uses. Empty until the match ended.
func result() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if phase != Phase.ENDED:
		return out
	var ranks := sim.mode.ranks(sim)
	var items: PackedInt32Array = sim.state.items_collected
	for slot in sim.mode.placements(sim):
		var p := sim.state.pacs[slot]
		out.append({"slot": slot, "rank": ranks[slot], "score": p.score,
				"items": items[slot] if slot < items.size() else p.pellets_eaten, "user_id": slot_user[slot]})
	return out
