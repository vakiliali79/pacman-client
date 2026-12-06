class_name AccountService
extends RefCounted
## Phase 7: moving the account to another device with a one-time code, and
## deleting the account (docs/phase7-plan.md D2).
##
## * create_code(): on the old device; the code is valid for 10 minutes.
## * claim(code): on the new device, whose own account must still be empty.
##   The server links this device to the code's account; the service then
##   signs in again with the same device id and lands on that account.
## * delete_account(): removes the account on the server, then forgets this
##   device's id, session and outbox, and signs in as a new empty account.

signal account_changed

var service: NakamaService
var uploader: RunUploader


func _init(p_service: NakamaService, p_uploader: RunUploader = null) -> void:
	service = p_service
	uploader = p_uploader


func enabled() -> bool:
	return service != null and service.is_online() and service.config.feature("account_transfer")


## Returns {ok, message, code, ttl_s}.
func create_code() -> Dictionary:
	var r := await service.call_rpc("account_transfer_create")
	if r.ok and r.get("data") is Dictionary:
		return {"ok": true, "message": "", "code": str(r.data.get("code", "")), "ttl_s": int(r.data.get("ttl_s", 600))}
	return {"ok": false, "message": message_for(str(r.get("message", "error")))}


## Returns {ok, message}. On success the service is signed in to the moved account.
func claim(code: String) -> Dictionary:
	var c := code.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if c.length() != 10:
		return {"ok": false, "message": "A code has 10 letters and digits"}
	var r := await service.call_rpc("account_transfer_claim", {"code": c})
	if not r.ok:
		return {"ok": false, "message": message_for(str(r.get("message", "error")))}
	await service.restart_session()
	account_changed.emit()
	return {"ok": service.is_online(), "message": "" if service.is_online() else service.last_error}


## Returns {ok, message}.
func delete_account() -> Dictionary:
	var r := await service.call_rpc("account_delete", {"confirm": "DELETE"})
	if not r.ok:
		return {"ok": false, "message": message_for(str(r.get("message", "error")))}
	if uploader:
		uploader.clear()
	service.forget_device()
	account_changed.emit()
	await service.start()
	return {"ok": true, "message": ""}


static func message_for(m: String) -> String:
	match m:
		"invalid_code":
			return "That code is not valid or has expired"
		"account_not_empty":
			return "This device already has progress. A code can only be used on a new or reinstalled device."
		"same_account":
			return "That code belongs to this account"
		"too_many_devices":
			return "That account is already on 5 devices"
		"rate_limited":
			return "Too many attempts. Try again in an hour."
	return m
