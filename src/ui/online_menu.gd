class_name OnlineMenu
extends RefCounted
## Online parts of the main menu (Phase 5.7): the status line, the Online
## profile screen and the Server section of Settings. Everything here is
## optional: offline modes never wait for it, and a missing or unreachable
## server only changes the status text.
##
## Google linking (D4) has a button that stays disabled until both the
## server's remote config switches "google_link" on and this build has a
## Google client ID (project setting arena/online/google_client_id); neither
## exists in Phase 5.

const GOOGLE_CLIENT_ID_SETTING := "arena/online/google_client_id"
const SERVER_CHOICES := [ServerProfile.DEV, ServerProfile.PROD, ServerProfile.CUSTOM]
const SERVER_NAMES := ["Development", "Production", "Custom URL"]


## One line for the main menu.
static func status_text(s: NakamaService, p: ProfileService) -> String:
	match s.state:
		NakamaService.State.ONLINE:
			var n := str(p.profile.get("display_name", "")) if p else ""
			return "Online%s" % (" as " + n if n != "" else "")
		NakamaService.State.SIGNING_IN:
			return "Signing in..."
		NakamaService.State.UPDATE_REQUIRED:
			return "Update required to play online"
		NakamaService.State.UNAVAILABLE:
			return "Online: server unavailable"
		NakamaService.State.DISABLED:
			return "Online: no server configured"
	return "Offline"


static func status_color(s: NakamaService) -> Color:
	match s.state:
		NakamaService.State.ONLINE:
			return Palette.GOLD
		NakamaService.State.UPDATE_REQUIRED:
			return Palette.ACCENT
	return Palette.TEXT_DIM


static func google_link_available(s: NakamaService) -> bool:
	return s.config.feature("google_link") and str(ProjectSettings.get_setting(GOOGLE_CLIENT_ID_SETTING, "")) != ""


## Builds the profile screen into `root`. `back` returns to the menu.
## Returns the controls tests need: {name, save, google, message}.
## `links` (Phase 7): optional Callables "progress", "friends", "account" that
## open those screens; each button appears only if the server offers it.
static func build_profile(root: Control, s: NakamaService, p: ProfileService, back: Callable, links: Dictionary = {}) -> Dictionary:
	root.add_child(UiTheme.label("ONLINE PROFILE", 56, Palette.ACCENT))
	var status := UiTheme.label(status_text(s, p), 26, status_color(s))
	root.add_child(status)
	var message := UiTheme.label("", 24, Palette.TEXT_DIM)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var ui := {"message": message, "status": status}
	if s.state == NakamaService.State.UPDATE_REQUIRED:
		message.text = "This build (%s) is too old for the server.\nUpdate the app to play online; offline modes still work." % ClientVersion.current()
		root.add_child(message)
		if s.config.update_url != "":
			root.add_child(UiTheme.button("Update", func() -> void: OS.shell_open(s.config.update_url), 90))
		root.add_child(UiTheme.button("Back", back, 80))
		return ui
	if not s.is_online():
		message.text = "Server: %s\n%s" % [s.server.url() if s.server.configured() else "none", s.last_error]
		root.add_child(message)
		root.add_child(UiTheme.button("Retry", func() -> void:
			status.text = "Signing in..."
			s.start_then(p.fetch), 90)) # the menu rebuilds this screen on the state change
		root.add_child(UiTheme.button("Back", back, 80))
		return ui

	var info := UiTheme.label(_info_text(p.profile), 24, Palette.TEXT_DIM)
	root.add_child(info)
	var name_label := UiTheme.label("Display name", 26, Palette.TEXT_DIM)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	root.add_child(name_label)
	var name_edit := LineEdit.new()
	name_edit.text = str(p.profile.get("display_name", ""))
	name_edit.placeholder_text = "3 to 20 characters"
	name_edit.max_length = 20
	name_edit.custom_minimum_size = Vector2(0, 80)
	name_edit.add_theme_font_size_override("font_size", 30)
	root.add_child(name_edit)
	var save := UiTheme.button("Save name", func() -> void: pass, 90)
	ui["name"] = name_edit
	ui["save"] = save
	save.pressed.connect(func() -> void:
		save.disabled = true
		message.text = "Saving..."
		var r := await p.update({"display_name": name_edit.text})
		if not is_instance_valid(save):
			return # screen left or rebuilt meanwhile
		save.disabled = false
		message.text = "Saved" if r.ok else r.message
		message.add_theme_color_override("font_color", Palette.GOLD if r.ok else Palette.ACCENT)
		info.text = _info_text(p.profile)
		status.text = status_text(s, p))
	root.add_child(save)
	root.add_child(message)

	for item in [["progress", "progression", "Progress & achievements"], ["friends", "friends", "Friends"],
			["account", "account_transfer", "Account & devices"]]:
		if links.has(item[0]) and s.config.feature(item[1]):
			var b := UiTheme.button(item[2], links[item[0]], 86)
			ui[item[0]] = b
			root.add_child(b)

	var google := UiTheme.button("Link Google account", func() -> void: pass, 80)
	google.disabled = not google_link_available(s)
	if google.disabled:
		google.text = "Link Google account (not available yet)"
	google.tooltip_text = "Keeps your profile if you reinstall or change phones."
	ui["google"] = google
	root.add_child(google)
	if s.config.message != "":
		root.add_child(UiTheme.label(s.config.message, 22, Palette.TEXT_DIM))
	if s.config.update_available():
		root.add_child(UiTheme.label("A newer version (%s) is available." % s.config.latest_client_version, 22, Palette.TEXT_DIM))
	root.add_child(UiTheme.button("Back", back, 80))
	return ui


static func _info_text(profile: Dictionary) -> String:
	if profile.is_empty():
		return ""
	return "Level %d  -  %d XP\nAccount %s" % [int(profile.get("account_level", 1)), int(profile.get("xp", 0)),
			str(profile.get("username", ""))]


## Server section for Settings. `changed` is called after the choice is
## saved (the caller restarts the online service).
static func build_server_settings(root: Control, changed: Callable) -> void:
	var c := ConfigFile.new()
	c.load(Online.SETTINGS)
	var current := Online.selected_server()
	var names: Array = SERVER_NAMES.slice(0, 3 if ServerProfile.custom_allowed() else 2)
	var url_edit := LineEdit.new()
	url_edit.placeholder_text = "http://192.168.1.20:7350"
	url_edit.text = str(c.get_value("online", "custom_url", Online.default_custom_url()))
	url_edit.custom_minimum_size = Vector2(0, 72)
	url_edit.add_theme_font_size_override("font_size", 26)
	url_edit.visible = current.id == ServerProfile.CUSTOM
	var note := UiTheme.label(_server_note(current), 22, Palette.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(UiTheme.choice("Online server", names, SERVER_CHOICES.find(current.id), func(i: int) -> void:
		url_edit.visible = SERVER_CHOICES[i] == ServerProfile.CUSTOM
		if SERVER_CHOICES[i] != ServerProfile.CUSTOM:
			Online.save_server(SERVER_CHOICES[i], url_edit.text)
			note.text = _server_note(Online.selected_server())
			changed.call()))
	root.add_child(url_edit)
	url_edit.text_submitted.connect(func(t: String) -> void:
		if ServerProfile.custom(t) == null:
			note.text = "Not a valid URL (http://host:port or https://host)"
			return
		Online.save_server(ServerProfile.CUSTOM, t)
		note.text = _server_note(Online.selected_server())
		changed.call())
	root.add_child(note)


static func _server_note(p: ServerProfile) -> String:
	if not p.configured():
		return "No production server yet: online features are off."
	if p.scheme == "http" and OS.get_name() == "Android" and not ServerProfile.dev_http_build():
		# The APK does not allow cleartext traffic (Android 9+ default).
		return "Using %s\nThis build needs an https:// server; plain HTTP works only in the development HTTP build." % p.url()
	return "Using %s" % p.url()
