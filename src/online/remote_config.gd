class_name RemoteConfig
extends RefCounted
## The server's remote config (config_get, Phase 5.5). Defaults are the
## safe ones: no features, no message, no version limit known.

var min_client_version := "0.0.0"
var latest_client_version := "0.0.0"
var update_url := ""
var features := {}
var message := ""
var sim_version := 0
var server_time := 0


static func from_json(text: String) -> RemoteConfig:
	var c := RemoteConfig.new()
	var d = OnlineBackend.parse_json(text)
	if not d is Dictionary:
		return c
	c.min_client_version = str(d.get("min_client_version", c.min_client_version))
	c.latest_client_version = str(d.get("latest_client_version", c.min_client_version))
	var url := str(d.get("update_url", ""))
	c.update_url = url if url.begins_with("https://") else ""
	c.features = d.get("features", {}) if d.get("features") is Dictionary else {}
	c.message = str(d.get("message", ""))
	c.sim_version = int(d.get("sim_version", 0))
	c.server_time = int(d.get("server_time", 0))
	return c


## A feature switch; unknown features are off.
func feature(name: String) -> bool:
	return features.get(name, false) == true


func update_available(version: String = ClientVersion.current()) -> bool:
	return ClientVersion.update_available(latest_client_version, version)
