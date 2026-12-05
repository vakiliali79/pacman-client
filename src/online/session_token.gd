class_name SessionToken
extends RefCounted
## Reads the claims of a Nakama session or refresh token (JWT). No signature
## check: the client only needs the expiry and user id of tokens the server
## gave it; the server verifies every token it receives.


static func claims(token: String) -> Dictionary:
	var parts := token.split(".")
	if parts.size() != 3:
		return {}
	var b64 := parts[1].replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var raw := Marshalls.base64_to_raw(b64)
	if raw.is_empty():
		return {}
	var d = JSON.parse_string(raw.get_string_from_utf8())
	return d if d is Dictionary else {}


## Expiry in Unix seconds, 0 if unreadable.
static func expires_at(token: String) -> int:
	return int(claims(token).get("exp", 0))


static func user_id(token: String) -> String:
	return str(claims(token).get("uid", ""))
