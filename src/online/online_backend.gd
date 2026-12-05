class_name OnlineBackend
extends RefCounted
## The three server calls the online services need (Phase 5.6). NakamaBackend
## implements them over HTTP with the vendored Nakama client; tests use an
## in-memory fake. Every call returns a Dictionary:
##   ok: bool
##   token, refresh_token: String     (authenticate / refresh)
##   payload: String                  (rpc, JSON text)
##   status: int                      (HTTP status, 0 = no response)
##   code: int                        (gRPC code from the server, -1 if none)
##   message: String                  (server message, e.g. "client_update_required")

const CODE_UNAUTHENTICATED := 16


func authenticate_device(_device_id: String, _vars: Dictionary) -> Dictionary:
	return fail(0, -1, "not implemented")


func refresh(_refresh_token: String, _vars: Dictionary) -> Dictionary:
	return fail(0, -1, "not implemented")


func rpc(_token: String, _refresh_token: String, _id: String, _payload: String) -> Dictionary:
	return fail(0, -1, "not implemented")


static func fail(status: int, code: int, message: String) -> Dictionary:
	return {"ok": false, "status": status, "code": code, "message": message}


## True for "the session is not valid": sign in again rather than retry.
static func is_unauthenticated(r: Dictionary) -> bool:
	return not r.ok and (r.get("status", 0) == 401 or r.get("code", -1) == CODE_UNAUTHENTICATED)


## True when the server could not be reached (no HTTP response).
static func is_unreachable(r: Dictionary) -> bool:
	return not r.ok and r.get("status", 0) == 0


## JSON.parse_string without the engine error log on bad input.
static func parse_json(text: String) -> Variant:
	var j := JSON.new()
	return j.data if j.parse(text) == OK else null
