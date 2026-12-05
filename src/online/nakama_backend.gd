class_name NakamaBackend
extends OnlineBackend
## OnlineBackend over the vendored Nakama Godot client
## (addons/com.heroiclabs.nakama, see VENDORED.md). The client's automatic
## session refresh is off: it would refresh without the "client_version"
## session var, which the server requires. NakamaService refreshes instead.

var _client: NakamaClient
var _adapter: NakamaHTTPAdapter


## `host_node` keeps the HTTP adapter (a Node) in the scene tree.
func _init(server: ServerProfile, host_node: Node) -> void:
	_adapter = NakamaHTTPAdapter.new()
	_adapter.name = "NakamaHTTPAdapter"
	_adapter.timeout = 5
	_adapter.auto_retry = false # NakamaService decides when to retry
	_adapter.logger = NakamaLogger.new("Nakama", NakamaLogger.LOG_LEVEL.ERROR)
	host_node.add_child(_adapter)
	_client = NakamaClient.new(_adapter, server.server_key, server.scheme, server.host, server.port, 5)
	_client.auto_refresh = false
	_client.auto_retry = false


func close() -> void:
	if is_instance_valid(_adapter):
		_adapter.queue_free()


func authenticate_device(device_id: String, vars: Dictionary) -> Dictionary:
	return _session_result(await _client.authenticate_device_async(device_id, null, true, vars))


func refresh(refresh_token: String, vars: Dictionary) -> Dictionary:
	var s := NakamaSession.new("", false, refresh_token)
	return _session_result(await _client.session_refresh_async(s, vars))


func rpc(token: String, refresh_token: String, id: String, payload: String) -> Dictionary:
	var s := NakamaSession.new(token, false, refresh_token)
	var r = await _client.rpc_async(s, id, payload)
	if r.is_exception():
		return _failure(r.get_exception())
	return {"ok": true, "payload": str(r.payload), "status": 200, "code": -1, "message": ""}


func _session_result(s: NakamaSession) -> Dictionary:
	if s.is_exception():
		return _failure(s.get_exception())
	return {"ok": true, "token": s.token, "refresh_token": s.refresh_token, "created": s.created,
			"status": 200, "code": -1, "message": ""}


static func _failure(e: NakamaException) -> Dictionary:
	# The adapter reports no response as status_code -1 or 0.
	var status := maxi(0, e.status_code)
	var msg := e.message
	# Server errors arrive as {"code":..,"message":".."}; transport ones as text.
	var parsed = OnlineBackend.parse_json(msg) if msg.begins_with("{") else null
	if parsed is Dictionary and parsed.has("message"):
		msg = str(parsed["message"])
	return OnlineBackend.fail(status, e.grpc_status_code, msg)
