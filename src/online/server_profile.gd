class_name ServerProfile
extends RefCounted
## Which Nakama server the client talks to (Phase 5.6; chosen in Settings in
## 5.7). The server key is Nakama's public client key, not a secret.
##   dev:    the local compose stack (deploy/scripts/dev_up.sh)
##   prod:   not configured yet (no production server in Phase 5)
##   custom: any URL, debug builds only (a dev VPS, or a computer on the LAN)

const DEV := "dev"
const PROD := "prod"
const CUSTOM := "custom"
const DEV_KEY := "arena-dev-key"
## The development server reached by IP over plain HTTP. Only the
## development Android build ("Android Dev HTTP" preset, feature tag
## "dev_http") may use cleartext, and only to this address (its network
## security config); every other build is HTTPS-only on Android.
const DEV_HTTP_URL := "http://193.5.44.49"
const DEV_HTTP_FEATURE := "dev_http"

var id := DEV
var scheme := "http"
var host := "127.0.0.1"
var port := 7350
var server_key := DEV_KEY


## Empty host = nothing to connect to.
func configured() -> bool:
	return host != ""


func url() -> String:
	return "%s://%s:%d" % [scheme, host, port] if configured() else ""


static func dev() -> ServerProfile:
	return ServerProfile.new()


static func prod() -> ServerProfile:
	var p := ServerProfile.new()
	p.id = PROD
	p.scheme = "https"
	p.host = "" # set when a production server exists (Phase 10)
	p.port = 443
	p.server_key = ""
	return p


## Parses "http(s)://host[:port]". Returns null for anything else. Without a
## port the scheme's standard one applies (80 / 443), as in a browser; the
## local Nakama port 7350 must be written out.
static func custom(url_text: String, key: String = DEV_KEY) -> ServerProfile:
	var u := url_text.strip_edges()
	var p := ServerProfile.new()
	p.id = CUSTOM
	p.server_key = key
	if u.begins_with("https://"):
		p.scheme = "https"
		p.port = 443
		u = u.trim_prefix("https://")
	elif u.begins_with("http://"):
		p.scheme = "http"
		p.port = 80
		u = u.trim_prefix("http://")
	else:
		return null
	u = u.trim_suffix("/")
	if u.contains("/") or u.contains("@") or u.contains("?") or u.contains("#"):
		return null
	var host_part := u
	if u.contains(":"):
		host_part = u.get_slice(":", 0)
		var port_text := u.get_slice(":", 1)
		if u.count(":") != 1 or not port_text.is_valid_int():
			return null
		p.port = port_text.to_int()
		if p.port < 1 or p.port > 65535:
			return null
	if host_part.is_empty() or not _host_ok(host_part):
		return null
	p.host = host_part
	return p


static func _host_ok(h: String) -> bool:
	for c in h:
		if not (c.is_valid_identifier() or c.is_valid_int() or c == "." or c == "-"):
			return false
	return true


## True in the development HTTP build.
static func dev_http_build() -> bool:
	return OS.has_feature(DEV_HTTP_FEATURE)


## Custom servers are allowed only in debug builds.
static func custom_allowed() -> bool:
	return OS.is_debug_build()
