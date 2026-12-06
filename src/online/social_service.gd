class_name SocialService
extends RefCounted
## Phase 7: friends, over the server's friend RPCs (Nakama's friend system).
## States: 0 friends, 1 invite sent, 2 invite received, 3 blocked.

signal changed(friends: Array)

enum State { FRIEND, SENT, RECEIVED, BLOCKED }

var service: NakamaService
var friends: Array = []
var max_friends := 100


func _init(p_service: NakamaService) -> void:
	service = p_service


func enabled() -> bool:
	return service != null and service.is_online() and service.config.feature("friends")


func fetch() -> Dictionary:
	if not enabled():
		return {"ok": false, "message": "friends are not available"}
	var r := await service.call_rpc("friend_list")
	if r.ok and r.get("data") is Dictionary:
		friends = r.data.get("friends", [])
		max_friends = int(r.data.get("max", max_friends))
		changed.emit(friends)
		return {"ok": true, "message": ""}
	return {"ok": false, "message": str(r.get("message", "error"))}


## Sends an invite or accepts one. `code` is the other player's friend code.
func add(code: String) -> Dictionary:
	code = code.strip_edges()
	if code == "" or code.length() > 128 or code.contains(" "):
		return {"ok": false, "message": "enter a friend code"}
	return await _then_fetch(await service.call_rpc("friend_add", {"username": code}))


func remove(user_id: String) -> Dictionary:
	return await _then_fetch(await service.call_rpc("friend_remove", {"user_id": user_id}))


func block(user_id: String) -> Dictionary:
	return await _then_fetch(await service.call_rpc("friend_block", {"user_id": user_id}))


## A mutual friend's level and statistics.
func profile(user_id: String) -> Dictionary:
	var r := await service.call_rpc("friend_profile", {"user_id": user_id})
	if r.ok and r.get("data") is Dictionary:
		return {"ok": true, "message": "", "profile": r.data}
	return {"ok": false, "message": message_for(str(r.get("message", "error")))}


func _then_fetch(r: Dictionary) -> Dictionary:
	if not r.ok:
		return {"ok": false, "message": message_for(str(r.get("message", "error")))}
	await fetch()
	return {"ok": true, "message": ""}


## Player-facing text for the server's error words.
static func message_for(m: String) -> String:
	match m:
		"not_found":
			return "No player with that friend code"
		"same_account":
			return "That is your own friend code"
		"too_many_friends":
			return "Your friends list is full"
		"blocked":
			return "You blocked this player"
	return m
