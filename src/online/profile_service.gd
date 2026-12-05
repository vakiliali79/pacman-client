class_name ProfileService
extends RefCounted
## The player's online profile (profile_get / profile_update, Phase 5.4).
## Display names are checked locally with the server's rules first, so the
## player sees the reason at once; the server checks again.

signal changed(profile: Dictionary)
signal failed(message: String)

var service: NakamaService
var profile := {}


func _init(p_service: NakamaService) -> void:
	service = p_service


## Returns {ok, message}; on success `profile` is updated.
func fetch() -> Dictionary:
	return _take(await service.call_rpc("profile_get"))


## `fields`: any of display_name, equipped_skin, equipped_trail, country, settings.
func update(fields: Dictionary) -> Dictionary:
	if fields.has("display_name"):
		var err := validate_display_name(str(fields.display_name))
		if err != "":
			return {"ok": false, "message": err}
	return _take(await service.call_rpc("profile_update", fields))


func _take(r: Dictionary) -> Dictionary:
	if r.ok and r.get("data") is Dictionary:
		profile = r.data
		changed.emit(profile)
		return {"ok": true, "message": ""}
	var msg := str(r.get("message", "error"))
	failed.emit(msg)
	return {"ok": false, "message": msg}


## Same rules as the server (pacman-backend internal/auth). "" = valid.
static func validate_display_name(name: String) -> String:
	var n := name.length()
	if n < 3 or n > 20:
		return "display name must be 3 to 20 characters"
	if name.begins_with(" ") or name.ends_with(" ") or name.contains("  "):
		return "display name must not start or end with a space or contain two spaces in a row"
	var letters := 0
	for c in name:
		if _is_letter(c):
			letters += 1
		elif not (c.is_valid_int() or _is_other_digit(c.unicode_at(0)) or c in [" ", "_", "-", "."]):
			return "display name may contain letters, digits, spaces and _ - . only"
	if letters == 0:
		return "display name may contain letters, digits, spaces and _ - . only"
	var low := name.to_lower()
	for w in ["admin", "moderator", "system", "official", "nakama", "support"]:
		if low.contains(w):
			return "display name is reserved"
	return ""


## Instant feedback only; the server's Unicode rules are final. ASCII is
## checked exactly. Outside ASCII, invisible and control characters are
## refused, digits of other scripts count as digits, and everything else
## counts as a letter (the server refuses symbols the client lets through).
static func _is_letter(c: String) -> bool:
	var code := c.unicode_at(0)
	if code < 0x80:
		return (code >= 0x41 and code <= 0x5a) or (code >= 0x61 and code <= 0x7a)
	return not _is_other_digit(code) and not _is_invisible(code)


static func _is_other_digit(code: int) -> bool:
	return (code >= 0x660 and code <= 0x669) or (code >= 0x6f0 and code <= 0x6f9) or (code >= 0x966 and code <= 0x96f) or (code >= 0xff10 and code <= 0xff19)


static func _is_invisible(code: int) -> bool:
	return code <= 0x9f or code == 0xa0 or code == 0xad or (code >= 0x200b and code <= 0x200f) \
			or (code >= 0x2028 and code <= 0x202f) or (code >= 0x2060 and code <= 0x206f) or code == 0xfeff \
			or (code >= 0xfff0 and code <= 0xffff)
