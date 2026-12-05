class_name RunUploader
extends RefCounted
## Phase 7: hands finished offline games to the server for verification
## (docs/phase7-plan.md). Games are played with no network; each one the
## player finished is copied into an outbox (user://online/outbox) and
## uploaded when the service is online and the server offers "progression".
##
## * Idempotent: each run has a random id; sending it again returns the
##   stored run. A replay the server already has is dropped ("duplicate").
## * Order: oldest first. At most MAX_QUEUED games wait; the oldest unsent
##   ones go first when the outbox is full.
## * After a successful upload the local replay copy is deleted; the entry
##   stays until the server's verdict (verified / rejected) is known, then it
##   moves to the recent results shown on the progress screen.
## * Survives restarts (outbox.cfg). Retries with back-off on errors.

signal changed

const MAX_QUEUED := 50
const KEEP_RESULTS := 20
const MIN_TICKS := 900          ## 30 s at 30 Hz: shorter games do not count (server rule)
const MODE_NAMES := {MatchConfig.MODE_CLASSIC: "classic", MatchConfig.MODE_ARENA_FFA: "arena", MatchConfig.MODE_ARENA_TIMED: "large_arena"}
const STATUS_BATCH := 50
const BACKOFF_MAX := 600

var service: NakamaService
var dir := "user://online/outbox"
## Unix seconds; replaced in tests.
var now_fn: Callable = func() -> int: return int(Time.get_unix_time_from_system())

## Each entry: run_id, mode, sim_version, bot_skill, claimed_score, ticks,
## created, state ("queued", "pending", "verified", "rejected", "duplicate",
## "invalid"), xp, reason, unlocked, tries, next_try.
var entries: Array[Dictionary] = []
var _syncing := false
var _loaded := false


func _init(p_service: NakamaService) -> void:
	service = p_service


## Whether a finished game counts for progression (the server checks again).
static func eligible(session: GameSession) -> bool:
	return session != null and not session.setup.autopilot and session.saved_replay_path != "" \
			and session.sim.state.tick >= MIN_TICKS and session.setup.sim_version == SimVersion.SIM_VERSION \
			and MODE_NAMES.has(session.setup.mode)


## Queues a finished game. Returns the run id, or "" if it does not count.
func enqueue(session: GameSession) -> String:
	if not eligible(session):
		return ""
	var bytes := FileAccess.get_file_as_bytes(session.saved_replay_path)
	if bytes.is_empty():
		return ""
	_load()
	var id := new_run_id()
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(_file(id), FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	entries.append({"run_id": id, "mode": MODE_NAMES[session.setup.mode], "sim_version": session.setup.sim_version,
			"bot_skill": session.setup.bot_skill if session.setup.mode != MatchConfig.MODE_CLASSIC else -1,
			"claimed_score": session.human().score, "ticks": session.sim.state.tick, "created": now_fn.call(),
			"state": "queued", "xp": 0, "reason": "", "unlocked": [], "tries": 0, "next_try": 0})
	_trim()
	_save()
	changed.emit()
	return id


func queued_count() -> int:
	_load()
	return entries.filter(func(e: Dictionary) -> bool: return e.state == "queued").size()


func pending_count() -> int:
	_load()
	return entries.filter(func(e: Dictionary) -> bool: return e.state in ["queued", "pending"]).size()


## Finished entries, newest first.
func recent() -> Array[Dictionary]:
	_load()
	var out: Array[Dictionary] = []
	for i in range(entries.size() - 1, -1, -1):
		if not entries[i].state in ["queued", "pending"]:
			out.append(entries[i])
	return out


func enabled() -> bool:
	return service != null and service.is_online() and service.config.feature("progression")


## Uploads queued games and reads the verdicts of uploaded ones. Safe to
## call often; one sync runs at a time. Returns true if anything changed.
func sync() -> bool:
	if _syncing or not enabled():
		return false
	_load()
	_syncing = true
	var any := false
	var now: int = now_fn.call()
	for e in entries.duplicate():
		if e.state != "queued" or int(e.next_try) > now:
			continue
		var r := await _submit(e)
		any = true
		if r == "stop":
			break
	var pending := entries.filter(func(e: Dictionary) -> bool: return e.state == "pending")
	for i in range(0, pending.size(), STATUS_BATCH):
		var ids: Array = pending.slice(i, i + STATUS_BATCH).map(func(e: Dictionary) -> String: return e.run_id)
		var r := await service.call_rpc("run_status", {"run_ids": ids})
		if not r.ok:
			break
		for st in r.data.get("runs", []):
			var e := _entry(str(st.get("run_id", "")))
			if e.is_empty():
				continue
			match str(st.get("status", "")):
				"verified", "rejected":
					e.state = st.status
					e.xp = int(st.get("xp_awarded", 0))
					e.reason = str(st.get("reason", ""))
					e.unlocked = st.get("unlocked", []) if st.get("unlocked") is Array else []
					any = true
				"unknown":   # the server lost it (or another account): send again
					e.state = "queued"
					any = true
	_syncing = false
	if any:
		_trim()
		_save()
		changed.emit()
	return any


## "ok", "skip" (this entry is done or waits) or "stop" (try again later).
func _submit(e: Dictionary) -> String:
	var bytes := FileAccess.get_file_as_bytes(_file(e.run_id))
	if bytes.is_empty():
		e.state = "invalid"
		e.reason = "replay_missing"
		return "skip"
	var r := await service.call_rpc("run_submit", {"run_id": e.run_id, "mode": e.mode, "sim_version": e.sim_version,
			"bot_skill": e.bot_skill, "claimed_score": e.claimed_score, "replay": Marshalls.raw_to_base64(bytes)})
	if r.ok:
		e.state = str(r.data.get("status", "pending"))
		if e.state == "verifying":
			e.state = "pending"
		_drop_file(e.run_id)
		return "ok"
	var msg := str(r.get("message", ""))
	match int(r.get("code", -1)):
		6:   # already exists: the replay is on the server under another run
			e.state = "duplicate"
			e.reason = msg
			_drop_file(e.run_id)
			return "skip"
		3:   # refused as invalid: sending it again will not help
			e.state = "invalid"
			e.reason = msg
			_drop_file(e.run_id)
			return "skip"
		8:   # rate limited: later
			e.next_try = now_fn.call() + 300
			return "stop"
	e.tries = int(e.tries) + 1
	e.next_try = now_fn.call() + mini(BACKOFF_MAX, 15 * (1 << mini(int(e.tries), 6)))
	return "stop"


## Removes every queued game and result (account deleted).
func clear() -> void:
	_load()
	for e in entries:
		_drop_file(e.run_id)
	entries.clear()
	_save()
	changed.emit()


func _entry(id: String) -> Dictionary:
	for e in entries:
		if e.run_id == id:
			return e
	return {}


func _trim() -> void:
	var queued := entries.filter(func(e: Dictionary) -> bool: return e.state == "queued")
	while queued.size() > MAX_QUEUED:
		var e: Dictionary = queued.pop_front()
		_drop_file(e.run_id)
		entries.erase(e)
	var done := entries.filter(func(e: Dictionary) -> bool: return not e.state in ["queued", "pending"])
	while done.size() > KEEP_RESULTS:
		entries.erase(done.pop_front())


func _file(id: String) -> String:
	return "%s/%s.parp" % [dir, id]


func _drop_file(id: String) -> void:
	if FileAccess.file_exists(_file(id)):
		DirAccess.remove_absolute(_file(id))


func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(dir + "/outbox.cfg") != OK:
		return
	for e in c.get_value("outbox", "entries", []):
		if e is Dictionary and e.has("run_id") and e.has("state"):
			entries.append(e)


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var c := ConfigFile.new()
	c.set_value("outbox", "entries", entries)
	c.save(dir + "/outbox.cfg")


## Random version-4 UUID, lower case.
static func new_run_id() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]
