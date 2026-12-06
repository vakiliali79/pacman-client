class_name MetaMenu
extends RefCounted
## Phase 7 screens of the main menu (docs/phase7-plan.md): progress and
## achievements, friends, and the account (move to another device, delete).
## Builders only: MainMenu clears its root, calls one, and calls it again when
## the data it shows changes. Each returns the controls tests need.

const CARD_BG := Color(0.06, 0.07, 0.16, 0.85)


static func _heading(root: Control, text: String) -> void:
	root.add_child(UiTheme.label(text, 56, Palette.ACCENT))


static func _text(text: String, size: int = 24, color: Color = Palette.TEXT_DIM, left := false) -> Label:
	var l := UiTheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if left:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


static func _card(root: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = CARD_BG
	sb.border_color = Color(Palette.ELECTRIC, 0.45)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	root.add_child(panel)
	return box


static func _bar(fraction: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = fraction
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 26)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(Palette.BG_PANEL, 0.9)
	bg.set_corner_radius_all(13)
	bg.border_color = Color(Palette.ELECTRIC, 0.5)
	bg.set_border_width_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Palette.GOLD
	fill.set_corner_radius_all(13)
	fill.shadow_color = Color(Palette.GOLD, 0.45)
	fill.shadow_size = 6
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


static func fmt(n: int) -> String:
	return Hud._fmt(n)


static func play_time(ticks: int) -> String:
	var minutes := ticks / (30 * 60)
	if minutes < 60:
		return "%d min" % minutes
	return "%d h %d min" % [minutes / 60, minutes % 60]


# --- Progress -----------------------------------------------------------------

## `prog.progress` must be loaded (empty: a loading line is shown).
static func build_progress(root: Control, prog: ProgressService, runs: RunUploader, back: Callable) -> Dictionary:
	_heading(root, "PROGRESS")
	var p := prog.progress
	var ui := {}
	if p.is_empty():
		root.add_child(_text("Loading..."))
		root.add_child(UiTheme.button("Back", back, 80))
		return ui
	var lvl := int(p.get("account_level", 1))
	var top := _card(root)
	var level := UiTheme.label("Level %d" % lvl, 44, Palette.GOLD)
	top.add_child(level)
	top.add_child(_bar(ProgressService.level_fraction(p)))
	var xp := int(p.get("xp", 0))
	var nxt := int(p.get("next_level_xp", 0))
	var xp_line := "%s XP" % fmt(xp) if nxt <= int(p.get("level_xp", 0)) else "%s / %s XP to level %d" % [fmt(xp), fmt(nxt), lvl + 1]
	top.add_child(_text(xp_line, 24, Palette.TEXT))
	top.add_child(_text("Today %s / %s XP" % [fmt(int(p.get("xp_today", 0))), fmt(int(p.get("daily_cap", 0)))], 22))
	ui["level"] = level
	var waiting := runs.queued_count() if runs else 0   # not sent yet; sent ones are in pending_runs
	var sync := _text(sync_text(waiting, int(p.get("pending_runs", 0))), 22)
	top.add_child(sync)
	ui["sync"] = sync

	root.add_child(UiTheme.label("Statistics", 30, Palette.TEXT))
	var stats: Dictionary = p.get("stats", {})
	for m in ProgressService.MODES:
		var st: Dictionary = stats.get(m, {})
		var c := _card(root)
		c.add_child(_text(ProgressService.MODE_TITLES[m], 28, Palette.ELECTRIC, true))
		var games := int(st.get("matches_played", 0))
		if games == 0:
			c.add_child(_text("No verified games yet", 22, Palette.TEXT_DIM, true))
			continue
		var lines := ["Games %d" % games]
		if m != "classic":
			lines.append("Wins %d  -  Top 3: %d" % [int(st.get("wins", 0)), int(st.get("top3", 0))])
		lines.append("Best score %s" % fmt(int(st.get("best_score", 0))))
		if m == "classic":
			lines.append("Highest level %d" % int(st.get("highest_level", 0)))
		lines.append("Items %s  -  Enemies caught %s" % [fmt(int(st.get("pellets", 0))), fmt(int(st.get("ghosts_eaten", 0)))])
		lines.append("Play time %s" % play_time(int(st.get("play_ticks", 0))))
		for line in lines:
			c.add_child(_text(line, 22, Palette.TEXT, true))

	root.add_child(UiTheme.label("Achievements", 30, Palette.TEXT))
	var list := _card(root)
	var unlocked := 0
	for a in p.get("achievements", []):
		var done: bool = a.get("unlocked_at") != null
		unlocked += 1 if done else 0
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var icon := TextureRect.new()
		icon.texture = Art.frame_texture("icon_crown")
		icon.custom_minimum_size = Vector2(52, 52)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.modulate = Palette.GOLD if done else Color(1, 1, 1, 0.18)
		row.add_child(icon)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(_text(ProgressService.text(str(a.get("name_key", ""))), 24, Palette.GOLD if done else Palette.TEXT, true))
		var target := int(a.get("target", 1))
		var desc := ProgressService.text(str(a.get("description_key", "")))
		if not done and target > 1:
			desc += "  (%s / %s)" % [fmt(int(a.get("progress", 0))), fmt(target)]
		col.add_child(_text(desc, 20, Palette.TEXT_DIM, true))
		row.add_child(col)
		list.add_child(row)
	ui["achievements"] = unlocked

	if runs and not runs.recent().is_empty():
		root.add_child(UiTheme.label("Recent results", 30, Palette.TEXT))
		var rc := _card(root)
		for e in runs.recent().slice(0, 8):
			rc.add_child(_text(result_line(e), 22, Palette.GOLD if e.state == "verified" else Palette.TEXT_DIM, true))
	root.add_child(_text("Games count once the server has re-played them. Results from offline play are sent when you are online.", 20))
	root.add_child(UiTheme.button("Back", back, 80))
	return ui


static func sync_text(waiting_here: int, verifying: int) -> String:
	if waiting_here == 0 and verifying == 0:
		return "All results synced"
	var parts := []
	if waiting_here > 0:
		parts.append("%d result%s waiting to sync" % [waiting_here, "" if waiting_here == 1 else "s"])
	if verifying > 0:
		parts.append("%d being verified" % verifying)
	return ", ".join(parts)


static func result_line(e: Dictionary) -> String:
	var mode: String = ProgressService.MODE_TITLES.get(e.get("mode", ""), str(e.get("mode", "")))
	match str(e.get("state", "")):
		"verified":
			return "%s  -  +%d XP" % [mode, int(e.get("xp", 0))] if int(e.get("xp", 0)) > 0 else "%s  -  verified (daily XP limit reached)" % mode
		"rejected":
			return "%s  -  not counted (%s)" % [mode, str(e.get("reason", ""))]
		"duplicate":
			return "%s  -  already sent" % mode
	return "%s  -  not counted" % mode


# --- Friends ------------------------------------------------------------------

## `my_code`: this account's friend code (its username). `refresh` rebuilds
## the screen; `viewing` is a friend profile to show at the top ({} for none).
static func build_friends(root: Control, social: SocialService, my_code: String, back: Callable, refresh: Callable,
		viewing: Dictionary = {}) -> Dictionary:
	_heading(root, "FRIENDS")
	var ui := {}
	var message := _text("", 22, Palette.TEXT_DIM)
	ui["message"] = message
	if not viewing.is_empty():
		var v := _card(root)
		v.add_child(_text(_name(viewing), 32, Palette.GOLD))
		v.add_child(_text("Level %d  -  %d / %d achievements" % [int(viewing.get("account_level", 1)),
				int(viewing.get("achievements_unlocked", 0)), int(viewing.get("achievements_total", 0))], 22, Palette.TEXT))
		for m in ProgressService.MODES:
			var st: Dictionary = viewing.get("stats", {}).get(m, {})
			var games := int(st.get("matches_played", 0))
			var line := "%s: %s" % [ProgressService.MODE_TITLES[m], "no games" if games == 0 else "%d games, best %s%s" % [games,
					fmt(int(st.get("best_score", 0))), "" if m == "classic" else ", %d wins" % int(st.get("wins", 0))]]
			v.add_child(_text(line, 22, Palette.TEXT, true))
		v.add_child(UiTheme.button("Close", func() -> void: refresh.call({}), 70))
	var mine := _card(root)
	mine.add_child(_text("Your friend code", 22))
	var code := UiTheme.label(my_code, 34, Palette.ELECTRIC)
	mine.add_child(code)
	ui["my_code"] = code
	mine.add_child(UiTheme.button("Copy code", func() -> void:
		DisplayServer.clipboard_set(my_code)
		message.text = "Copied", 70))
	var add_box := _card(root)
	add_box.add_child(_text("Add a friend by their code", 22))
	var edit := LineEdit.new()
	edit.placeholder_text = "Friend code"
	edit.max_length = 128
	edit.custom_minimum_size = Vector2(0, 76)
	edit.add_theme_font_size_override("font_size", 28)
	add_box.add_child(edit)
	var add := UiTheme.button("Send invite", func() -> void: pass, 80)
	add.pressed.connect(func() -> void:
		add.disabled = true
		var r := await social.add(edit.text)
		if not is_instance_valid(add):
			return
		add.disabled = false
		if r.ok:
			refresh.call({})
		else:
			message.text = r.message)
	add_box.add_child(add)
	add_box.add_child(message)
	ui["edit"] = edit
	ui["add"] = add

	var groups := {SocialService.State.RECEIVED: [], SocialService.State.FRIEND: [], SocialService.State.SENT: []}
	for f in social.friends:
		var st := int(f.get("state", -1))
		if groups.has(st):
			groups[st].append(f)
	var act := func(job: Callable) -> void:
		var r: Dictionary = await job.call()
		if r.ok:
			refresh.call({})
		elif is_instance_valid(message):
			message.text = r.message
	if not groups[SocialService.State.RECEIVED].is_empty():
		root.add_child(UiTheme.label("Invites", 30, Palette.TEXT))
		for f in groups[SocialService.State.RECEIVED]:
			var row := _row(root, _name(f), "")
			row.add_child(_small("Accept", func() -> void: act.call(func() -> Dictionary: return await social.add(str(f.username)))))
			row.add_child(_small("Decline", func() -> void: act.call(func() -> Dictionary: return await social.remove(str(f.user_id)))))
	root.add_child(UiTheme.label("Friends (%d)" % groups[SocialService.State.FRIEND].size(), 30, Palette.TEXT))
	if groups[SocialService.State.FRIEND].is_empty():
		root.add_child(_text("No friends yet. Share your code, or add theirs."))
	for f in groups[SocialService.State.FRIEND]:
		var row := _row(root, _name(f), "Level %d" % int(f.get("account_level", 1)))
		row.add_child(_small("View", func() -> void:
			var r := await social.profile(str(f.user_id))
			if r.ok:
				refresh.call(r.profile)
			elif is_instance_valid(message):
				message.text = r.message))
		row.add_child(_small("Remove", func() -> void: act.call(func() -> Dictionary: return await social.remove(str(f.user_id)))))
		row.add_child(_small("Block", func() -> void: act.call(func() -> Dictionary: return await social.block(str(f.user_id)))))
	if not groups[SocialService.State.SENT].is_empty():
		root.add_child(UiTheme.label("Waiting for an answer", 26, Palette.TEXT_DIM))
		for f in groups[SocialService.State.SENT]:
			var row := _row(root, _name(f), "")
			row.add_child(_small("Cancel", func() -> void: act.call(func() -> Dictionary: return await social.remove(str(f.user_id)))))
	ui["groups"] = groups
	root.add_child(UiTheme.button("Back", back, 80))
	return ui


static func _name(f: Dictionary) -> String:
	var n := str(f.get("display_name", ""))
	return n if n != "" else str(f.get("username", "?"))


static func _row(root: Control, title: String, sub: String) -> HBoxContainer:
	var box := _card(root)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_text(title, 26, Palette.TEXT, true))
	if sub != "":
		col.add_child(_text(sub, 20, Palette.GOLD, true))
	row.add_child(col)
	box.add_child(row)
	return row


static func _small(text: String, on_press: Callable) -> Button:
	var b := UiTheme.button(text, on_press, 64)
	b.add_theme_font_size_override("font_size", 22)
	b.custom_minimum_size.x = 120
	return b


# --- Account ------------------------------------------------------------------

## `confirm_delete`: show the deletion confirmation step.
static func build_account(root: Control, acc: AccountService, back: Callable, refresh: Callable, confirm_delete := false) -> Dictionary:
	_heading(root, "ACCOUNT")
	var ui := {}
	var message := _text("", 22, Palette.TEXT_DIM)
	ui["message"] = message
	if confirm_delete:
		var c := _card(root)
		c.add_child(_text("Delete this account?", 32, Palette.MAGENTA))
		c.add_child(_text("Your level, XP, statistics, achievements and friends are removed from the server for good. This cannot be undone. Games on this phone keep working offline.", 22, Palette.TEXT, true))
		c.add_child(_text("Type DELETE to confirm", 22))
		var edit := LineEdit.new()
		edit.custom_minimum_size = Vector2(0, 76)
		edit.add_theme_font_size_override("font_size", 28)
		c.add_child(edit)
		var del := UiTheme.button("Delete permanently", func() -> void: pass, 84)
		del.disabled = true
		edit.text_changed.connect(func(t: String) -> void: del.disabled = t.strip_edges() != "DELETE")
		del.pressed.connect(func() -> void:
			del.disabled = true
			message.text = "Deleting..."
			var r := await acc.delete_account()
			if not is_instance_valid(del):
				return
			if r.ok:
				refresh.call(false)
			else:
				del.disabled = false
				message.text = r.message)
		c.add_child(del)
		c.add_child(message)
		c.add_child(UiTheme.button("Cancel", func() -> void: refresh.call(false), 76))
		ui["confirm_edit"] = edit
		ui["delete"] = del
		return ui

	var move := _card(root)
	move.add_child(_text("Move to another phone", 30, Palette.TEXT))
	move.add_child(_text("Get a code here, then enter it on the new phone (Account - Use a code). The code works once, for 10 minutes. Both phones then use this account.", 22, Palette.TEXT_DIM, true))
	var code_label := UiTheme.label("", 44, Palette.GOLD)
	move.add_child(code_label)
	var get_code := UiTheme.button("Get a transfer code", func() -> void: pass, 80)
	get_code.pressed.connect(func() -> void:
		get_code.disabled = true
		var r := await acc.create_code()
		if not is_instance_valid(get_code):
			return
		get_code.disabled = false
		if r.ok:
			code_label.text = r.code
			message.text = "Valid for %d minutes" % (int(r.ttl_s) / 60)
		else:
			message.text = r.message)
	move.add_child(get_code)
	ui["code"] = code_label
	ui["get_code"] = get_code

	var use := _card(root)
	use.add_child(_text("Use a code", 30, Palette.TEXT))
	use.add_child(_text("On a new or reinstalled phone: enter the code from your other phone to continue with that account.", 22, Palette.TEXT_DIM, true))
	var edit := LineEdit.new()
	edit.placeholder_text = "ABCDE-FGHJK"
	edit.max_length = 16
	edit.custom_minimum_size = Vector2(0, 76)
	edit.add_theme_font_size_override("font_size", 30)
	use.add_child(edit)
	var claim := UiTheme.button("Use code", func() -> void: pass, 80)
	claim.pressed.connect(func() -> void:
		claim.disabled = true
		message.text = "Checking..."
		var r := await acc.claim(edit.text)
		if not is_instance_valid(claim):
			return
		claim.disabled = false
		message.text = "Done: this phone now uses the moved account" if r.ok else r.message)
	use.add_child(claim)
	ui["claim_edit"] = edit
	ui["claim"] = claim
	root.add_child(message)

	root.add_child(UiTheme.button("Delete account", func() -> void: refresh.call(true), 76))
	root.add_child(UiTheme.button("Back", back, 80))
	return ui
