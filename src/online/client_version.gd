class_name ClientVersion
extends RefCounted
## Client build version and the minimum-version check (Phase 5.5).
##
## The version is `application/config/version` in project.godot and must
## equal the Android preset's `version/name` (checked by a test). The client
## sends it as session var "client_version" at sign-in and session refresh;
## the server refuses builds older than its `min_client_version` with
## "client_update_required". Offline play never depends on this.

const VAR_NAME := "client_version"
const ERR_UPDATE_REQUIRED := "client_update_required"


static func current() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## [major, minor, patch], or [] when `v` is not "MAJOR.MINOR.PATCH[-suffix]".
## The suffix is ignored, as on the server.
static func parse(v: String) -> Array[int]:
	var core := v.get_slice("-", 0)
	if v.contains("-") and v.get_slice("-", 1) == "":
		return []
	var parts := core.split(".")
	if parts.size() != 3:
		return []
	var out: Array[int] = []
	for p in parts:
		if p.is_empty() or p.length() > 4 or not p.is_valid_int() or p.begins_with("+") or p.begins_with("-"):
			return []
		out.append(p.to_int())
	return out


## -1, 0 or 1. Unparsable versions compare as older than anything.
static func compare(a: String, b: String) -> int:
	var x := parse(a)
	var y := parse(b)
	if x.is_empty() or y.is_empty():
		return 0 if x.is_empty() == y.is_empty() else (-1 if x.is_empty() else 1)
	for i in 3:
		if x[i] != y[i]:
			return -1 if x[i] < y[i] else 1
	return 0


## True when this build may play online under `min_version`.
static func allowed(min_version: String, version: String = current()) -> bool:
	return parse(version).size() == 3 and compare(version, min_version) >= 0


## True when `latest` is newer than this build (optional update hint).
static func update_available(latest: String, version: String = current()) -> bool:
	return compare(latest, version) > 0
