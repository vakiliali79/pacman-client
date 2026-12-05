extends TestCase
## Phase 5.5: client version parsing and the minimum-version rule match the
## server (pacman-backend nakama/internal/remoteconfig).


func test_parse() -> void:
	check_eq(ClientVersion.parse("0.5.0"), [0, 5, 0] as Array[int], "plain")
	check_eq(ClientVersion.parse("1.12.3"), [1, 12, 3] as Array[int], "two digits")
	check_eq(ClientVersion.parse("0.5.0-phase5"), [0, 5, 0] as Array[int], "suffix ignored")
	for bad in ["", "1", "1.2", "1.2.3.4", "v1.2.3", "1.2.x", "1.2.3-", " 1.2.3", "12345.0.0", "1.-2.3", "1.+2.3"]:
		check(ClientVersion.parse(bad).is_empty(), "refuses %s" % bad)


func test_allowed_matches_server_cases() -> void:
	# Same table as remoteconfig_test.go TestCheckClient (min 0.5.0).
	for v in ["0.5.0", "0.5.0-phase5", "0.5.1", "0.10.0", "1.0.0"]:
		check(ClientVersion.allowed("0.5.0", v), "%s allowed" % v)
	for v in ["0.4.9", "0.4.1", "", "abc"]:
		check(not ClientVersion.allowed("0.5.0", v), "%s refused" % v)


func test_update_available() -> void:
	check(ClientVersion.update_available("0.5.1", "0.5.0"), "newer latest")
	check(not ClientVersion.update_available("0.5.0", "0.5.0"), "same")
	check(not ClientVersion.update_available("0.4.0", "0.5.0"), "older latest")


func test_version_matches_export_preset() -> void:
	var cfg := ConfigFile.new()
	check_eq(cfg.load("res://export_presets.cfg"), OK, "presets load")
	var found := false
	for s in cfg.get_sections():
		if cfg.has_section_key(s, "version/name"):
			found = true
			check_eq(str(cfg.get_value(s, "version/name")), ClientVersion.current(), "%s version/name equals project version" % s)
	check(found, "Android preset has version/name")
	check(ClientVersion.parse(ClientVersion.current()).size() == 3, "project version parses")
