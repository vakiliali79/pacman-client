class_name Online
extends RefCounted
## Entry point for the online services (Phase 5.6). Not an autoload: the
## dedicated-server export leaves out src/online/, so nothing outside the
## client UI may reference it at startup. The UI calls Online.service(tree)
## when it wants the meta-game; the node is created on first use.
##
## The chosen server is stored in user://online/settings.cfg:
##   server = "dev" | "prod" | "custom", custom_url = "http://host:port".
## Release builds default to prod (not configured in Phase 5, so online is
## disabled there); the development HTTP build defaults to the development
## server (ServerProfile.DEV_HTTP_URL); other debug builds default to dev.

const NODE_NAME := "OnlineService"
const SETTINGS := "user://online/settings.cfg"


static func service(tree: SceneTree) -> NakamaService:
	var existing := tree.root.get_node_or_null(NODE_NAME)
	if existing:
		return existing
	var s := NakamaService.new()
	s.name = NODE_NAME
	tree.root.add_child(s)
	s.setup(selected_server())
	return s


static func profile(tree: SceneTree) -> ProfileService:
	var s := service(tree)
	if not s.has_meta("profile_service"):
		s.set_meta("profile_service", ProfileService.new(s))
	return s.get_meta("profile_service")


## Phase 7 services, created on first use and kept on the service node.
static func runs(tree: SceneTree) -> RunUploader:
	var s := service(tree)
	if not s.has_meta("run_uploader"):
		var u := RunUploader.new(s)
		s.set_meta("run_uploader", u)
		# Upload and read verdicts while online; a short timer while results wait.
		s.state_changed.connect(func(st: int) -> void:
			if st == NakamaService.State.ONLINE:
				s.run(u.sync))
		var t := Timer.new()
		t.name = "RunSync"
		t.wait_time = 20.0
		t.timeout.connect(func() -> void:
			if u.pending_count() > 0:
				s.run(u.sync))
		s.add_child(t)
		t.start()
	return s.get_meta("run_uploader")


static func progress(tree: SceneTree) -> ProgressService:
	var s := service(tree)
	if not s.has_meta("progress_service"):
		var p := ProgressService.new(s)
		s.set_meta("progress_service", p)
		# fresh numbers whenever a verdict arrives
		runs(tree).changed.connect(func() -> void: s.run(p.fetch))
	return s.get_meta("progress_service")


static func social(tree: SceneTree) -> SocialService:
	var s := service(tree)
	if not s.has_meta("social_service"):
		s.set_meta("social_service", SocialService.new(s))
	return s.get_meta("social_service")


static func account(tree: SceneTree) -> AccountService:
	var s := service(tree)
	if not s.has_meta("account_service"):
		var a := AccountService.new(s, runs(tree))
		s.set_meta("account_service", a)
		# another account now: forget what was shown for the old one
		a.account_changed.connect(func() -> void:
			progress(tree).progress = {}
			social(tree).friends = []
			profile(tree).profile = {}
			s.run(profile(tree).fetch))
	return s.get_meta("account_service")


## A game the player finished (GameSession.match_ended): queued for upload,
## sent at once if online. Offline play never waits for this.
static func record_run(tree: SceneTree, session: GameSession) -> void:
	if not RunUploader.eligible(session):
		return
	var u := runs(tree)
	if u.enqueue(session) != "" and u.enabled():
		service(tree).run(u.sync)


## Starts the sign-in and the profile fetch in the background, unless they
## already ran or are running. Screens follow `state_changed` and
## ProfileService.changed; nothing waits on this.
static func ensure_started(tree: SceneTree) -> void:
	var s := service(tree)
	runs(tree)   # syncs queued games once online
	if s.state in [NakamaService.State.OFFLINE, NakamaService.State.UNAVAILABLE]:
		s.start_then(profile(tree).fetch)


## Replaces the service after the server choice changed (5.7 Settings).
static func reset(tree: SceneTree) -> void:
	var existing := tree.root.get_node_or_null(NODE_NAME)
	if existing:
		tree.root.remove_child(existing)
		existing.queue_free()


static func selected_server() -> ServerProfile:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	var fallback := ServerProfile.PROD
	if ServerProfile.dev_http_build():
		fallback = ServerProfile.CUSTOM
	elif OS.is_debug_build():
		fallback = ServerProfile.DEV
	var choice := str(c.get_value("online", "server", fallback))
	match choice:
		ServerProfile.DEV:
			return ServerProfile.dev()
		ServerProfile.CUSTOM:
			if ServerProfile.custom_allowed():
				var p := ServerProfile.custom(str(c.get_value("online", "custom_url", default_custom_url())))
				if p:
					return p
			return ServerProfile.dev() if OS.is_debug_build() else ServerProfile.prod()
	return ServerProfile.prod()


## Pre-filled custom URL: the development server in the dev HTTP build.
static func default_custom_url() -> String:
	return ServerProfile.DEV_HTTP_URL if ServerProfile.dev_http_build() else ""


static func save_server(choice: String, custom_url: String = "") -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("online", "server", choice)
	c.set_value("online", "custom_url", custom_url)
	c.save(SETTINGS)
