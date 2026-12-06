class_name NakamaService
extends Node
## Sign-in and session upkeep for the meta-game (Phase 5.6,
## docs/02-directory-structure.md `online/`). Offline play never waits for or
## depends on this node.
##
## * Device sign-in with a random device id kept in user://online/device.cfg
##   (not a hardware id). Linking Google comes later (D4, switched off).
## * The session and refresh tokens are stored per server, so dev and other
##   servers never mix. A stored session is reused; a session that expires
##   within REFRESH_MARGIN is refreshed first; an unusable refresh token
##   falls back to device sign-in (same device id, same account).
## * Every sign-in and refresh sends session var "client_version"; a server
##   answer "client_update_required", or a remote config whose
##   min_client_version is newer than this build, gives UPDATE_REQUIRED.
## * call_rpc() refreshes when needed and, when the server rejects the
##   session, signs in again and retries once.
## * While ONLINE, a timer refreshes ahead of expiry; while UNAVAILABLE it
##   retries the sign-in.

enum State { OFFLINE, SIGNING_IN, ONLINE, UPDATE_REQUIRED, UNAVAILABLE, DISABLED }
const STATE_NAMES := ["offline", "signing_in", "online", "update_required", "unavailable", "disabled"]

signal state_changed(state: int)
signal _settled

const REFRESH_MARGIN := 300 # s: refresh when the session expires sooner
const CHECK_EVERY := 30.0 # s: expiry check / retry interval

var server: ServerProfile
var backend: OnlineBackend
var store_dir := "user://online"
var client_version := ClientVersion.current()
## Unix seconds; replaced in tests.
var now_fn: Callable = func() -> int: return int(Time.get_unix_time_from_system())

var state := State.OFFLINE
var last_error := ""
var token := ""
var refresh_token := ""
var user_id := ""
var config := RemoteConfig.new()

## Counters for tests and diagnostics.
var sign_ins := 0
var refreshes := 0

var _busy := false
var _timer: Timer


func setup(p_server: ServerProfile, p_backend: OnlineBackend = null) -> void:
	server = p_server
	backend = p_backend
	if backend == null and server.configured():
		backend = NakamaBackend.new(server, self)
	if _timer == null:
		_timer = Timer.new()
		_timer.wait_time = CHECK_EVERY
		_timer.timeout.connect(_on_tick)
		add_child(_timer)


func _exit_tree() -> void:
	if backend is NakamaBackend:
		backend.close()


func state_name() -> String:
	return STATE_NAMES[state]


func is_online() -> bool:
	return state == State.ONLINE


## Signs in (or restores the stored session), then reads the remote config.
## Returns the new state.
func start() -> int:
	if server == null or not server.configured() or backend == null:
		_set_state(State.DISABLED, "no server configured")
		return state
	if state == State.UPDATE_REQUIRED:
		return state
	_set_state(State.SIGNING_IN)
	_load_session()
	if not await _ensure_session():
		return state
	var r := await _raw_rpc("config_get", "{}")
	if not r.ok:
		_fail_from(r)
		return state
	config = RemoteConfig.from_json(r.payload)
	if not ClientVersion.allowed(config.min_client_version, client_version):
		_set_state(State.UPDATE_REQUIRED, ClientVersion.ERR_UPDATE_REQUIRED)
		return state
	_set_state(State.ONLINE)
	if _timer and _timer.is_inside_tree():
		_timer.start()
	return state


## start(), then `after` when online (e.g. the profile fetch). The service
## node outlives menu screens, so callers do not await this.
func start_then(after: Callable) -> void:
	await start()
	if is_online() and after.is_valid():
		await after.call()


## Runs `job` (a coroutine such as ProfileService.fetch) on this node, which
## outlives menu screens, so the screen that asked does not await it.
func run(job: Callable) -> void:
	await job.call()


## Calls a server RPC with a valid session. `payload` is sent as JSON.
## The result is the backend's Dictionary; `data` holds the decoded payload.
func call_rpc(id: String, payload: Dictionary = {}) -> Dictionary:
	if state in [State.DISABLED, State.UPDATE_REQUIRED, State.OFFLINE]:
		return OnlineBackend.fail(0, -1, "not signed in (%s)" % state_name())
	var r := await _raw_rpc(id, JSON.stringify(payload))
	if OnlineBackend.is_unauthenticated(r):
		token = "" # rejected: refresh or sign in again, then retry once
		r = await _raw_rpc(id, JSON.stringify(payload))
	if r.ok:
		var d = OnlineBackend.parse_json(r.payload) if r.payload != "" else {}
		r["data"] = d if d is Dictionary or d is Array else {}
		if state == State.UNAVAILABLE:
			_set_state(State.ONLINE)
	elif OnlineBackend.is_unreachable(r):
		_set_state(State.UNAVAILABLE, r.message)
	return r


## Forces a refresh now (tests, and the integration check). Returns success.
func refresh_now() -> bool:
	if refresh_token == "":
		return false
	token = ""
	return await _ensure_session()


## Forgets the stored session (not the device id): the next start signs in
## with the same device and gets the same account.
func sign_out() -> void:
	token = ""
	refresh_token = ""
	user_id = ""
	_save_session()
	if _timer:
		_timer.stop()
	_set_state(State.OFFLINE)


## Signs in again from scratch with the same device id (after the server
## moved this device to another account, Phase 7).
func restart_session() -> int:
	sign_out()
	return await start()


## Forgets this device's id and session (after the account was deleted):
## the next sign-in creates a new, empty account.
func forget_device() -> void:
	sign_out()
	var path := store_dir + "/device.cfg"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


# --- internals ---

func _raw_rpc(id: String, payload: String) -> Dictionary:
	if not await _ensure_session():
		return OnlineBackend.fail(0 if state == State.UNAVAILABLE else 401, -1, last_error)
	return await backend.rpc(token, refresh_token, id, payload)


## Makes `token` valid for at least REFRESH_MARGIN seconds. One sign-in or
## refresh at a time; concurrent callers wait for it.
func _ensure_session() -> bool:
	while _busy:
		await _settled
	if token != "" and SessionToken.expires_at(token) - now_fn.call() > REFRESH_MARGIN:
		return true
	_busy = true
	var ok := await _renew()
	_busy = false
	_settled.emit()
	return ok


func _renew() -> bool:
	var vars := {ClientVersion.VAR_NAME: client_version}
	if refresh_token != "" and SessionToken.expires_at(refresh_token) > now_fn.call():
		var r := await backend.refresh(refresh_token, vars)
		if r.ok:
			refreshes += 1
			_take(r)
			return true
		if _is_update_required(r) or OnlineBackend.is_unreachable(r):
			_fail_from(r)
			return false
		# Refresh token refused (expired, revoked, other server): sign in.
	var a := await backend.authenticate_device(_device_id(), vars)
	if a.ok:
		sign_ins += 1
		_take(a)
		return true
	_fail_from(a)
	return false


func _take(r: Dictionary) -> void:
	token = r.token
	refresh_token = r.refresh_token
	user_id = SessionToken.user_id(token)
	_save_session()


func _fail_from(r: Dictionary) -> void:
	if _is_update_required(r):
		_set_state(State.UPDATE_REQUIRED, ClientVersion.ERR_UPDATE_REQUIRED)
	else:
		_set_state(State.UNAVAILABLE, str(r.get("message", "error")))
		if _timer and _timer.is_inside_tree():
			_timer.start() # retry later


static func _is_update_required(r: Dictionary) -> bool:
	return str(r.get("message", "")).contains(ClientVersion.ERR_UPDATE_REQUIRED)


func _on_tick() -> void:
	match state:
		State.ONLINE:
			if SessionToken.expires_at(token) - now_fn.call() <= REFRESH_MARGIN:
				if not await _ensure_session():
					return
		State.UNAVAILABLE:
			await start()


func _set_state(s: int, err: String = "") -> void:
	last_error = err
	if s == state:
		return
	state = s
	state_changed.emit(s)


# --- storage ---

func _session_path() -> String:
	return "%s/session_%s.cfg" % [store_dir, server.url().md5_text().left(12)]


func _load_session() -> void:
	var c := ConfigFile.new()
	if c.load(_session_path()) != OK:
		return
	token = str(c.get_value("session", "token", ""))
	refresh_token = str(c.get_value("session", "refresh_token", ""))
	user_id = SessionToken.user_id(token)


func _save_session() -> void:
	DirAccess.make_dir_recursive_absolute(store_dir)
	var c := ConfigFile.new()
	c.set_value("session", "server", server.url())
	c.set_value("session", "token", token)
	c.set_value("session", "refresh_token", refresh_token)
	c.save(_session_path())


func _device_id() -> String:
	var path := store_dir + "/device.cfg"
	var c := ConfigFile.new()
	if c.load(path) == OK:
		var id := str(c.get_value("device", "id", ""))
		if id.length() >= 10:
			return id
	var new_id := "pa-" + Crypto.new().generate_random_bytes(16).hex_encode()
	DirAccess.make_dir_recursive_absolute(store_dir)
	c.set_value("device", "id", new_id)
	c.save(path)
	return new_id
