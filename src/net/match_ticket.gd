class_name MatchTicket
extends RefCounted
## Admission ticket issued by Nakama (Go module) and verified by the Arena Server.
## Format: base64(payload_json) + "." + base64(HMAC-SHA256(secret, payload_json_bytes))
## payload: {v, kid, match_id, user_id, slot, server_id, cfg (base64 MatchConfig), exp (unix s), nonce}

var match_id: String
var user_id: String
var slot: int
var server_id: String
var config: MatchConfig
var config_b64: String
var exp: int


static func sign(payload: Dictionary, secret: PackedByteArray) -> String:
	var body := JSON.stringify(payload).to_utf8_buffer()
	var mac := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret, body)
	return Marshalls.raw_to_base64(body) + "." + Marshalls.raw_to_base64(mac)


## Returns null if the ticket is malformed, forged, expired or for another server.
static func verify(ticket: String, secret: PackedByteArray, expected_server_id: String, now_unix: int) -> MatchTicket:
	var parts := ticket.split(".")
	if parts.size() != 2:
		return null
	var body := Marshalls.base64_to_raw(parts[0])
	var mac := Marshalls.base64_to_raw(parts[1])
	var expected := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret, body)
	if mac.size() != expected.size() or not Crypto.new().constant_time_compare(mac, expected):
		return null
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return null
	var t := MatchTicket.new()
	t.match_id = str(data.get("match_id", ""))
	t.user_id = str(data.get("user_id", ""))
	t.slot = int(data.get("slot", -1))
	t.server_id = str(data.get("server_id", ""))
	t.exp = int(data.get("exp", 0))
	t.config_b64 = str(data.get("cfg", ""))
	if t.match_id == "" or t.exp < now_unix or (expected_server_id != "" and t.server_id != expected_server_id):
		return null
	t.config = MatchConfig.from_bytes(Marshalls.base64_to_raw(t.config_b64))
	# any supported version whose modes include the ticket's mode (sim v2
	# tickets from the current backend stay valid; v2 + mode 2 is rejected)
	if t.slot < 0 or t.slot >= t.config.player_count or SimVersion.check(t.config.sim_version, t.config.mode) != "":
		return null
	return t
