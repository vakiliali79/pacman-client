class_name Overlay
extends Control
## Modal menu (pause, level clear, game over) and a non-modal banner
## ("READY"). Built from code; one instance per game screen.

var _dim := ColorRect.new()
var _center := CenterContainer.new()
var _panel := PanelContainer.new()
var _box := VBoxContainer.new()
var _banner := VBoxContainer.new()
var _banner_panel := PanelContainer.new()
## Phase 6 end screens: mood "victory" (crown, gold, confetti) or "defeat"
## (broken core, magenta); "" keeps the neutral menu style.
var mood := ""
var fx := FxLayer.new()
var _icon: TextureRect
var _t := 0.0
var _burst_left := 0.0
var _rng := RandomNumberGenerator.new()   ## cosmetic only


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.color = Color(Palette.BG_DEEP, 0.78)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	fx.cell = 40.0
	add_child(fx)
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)
	_center.add_child(_panel)
	_box.add_theme_constant_override("separation", 18)
	_box.custom_minimum_size = Vector2(520, 0)
	_panel.add_child(_box)
	var bs := UiTheme._box(Color(Palette.BG_DEEP, 0.80), Color(Palette.ELECTRIC, 0.45), 24, Color(Palette.ELECTRIC, 0.2))
	bs.content_margin_top = 20
	bs.content_margin_bottom = 20
	bs.content_margin_left = 48
	bs.content_margin_right = 48
	_banner_panel.add_theme_stylebox_override("panel", bs)
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_child(_banner)
	_center.add_child(_banner_panel)
	hide_all()


## lines: Array of [text, size, color]; buttons: Array of [text, Callable].
## Optional `content` (e.g. a results table) and `after` lines go between the
## lines and the buttons.
func show_menu(title: String, lines: Array, buttons: Array, content: Control = null, after: Array = [], mood_: String = "") -> void:
	hide_all()
	for c in _box.get_children():
		c.queue_free()
	mood = mood_
	_icon = null
	var title_col := Palette.ACCENT
	var border := Color(Palette.PURPLE, 0.7)
	if mood != "":
		_icon = TextureRect.new()
		_icon.texture = Art.frame_texture("icon_crown" if mood == "victory" else "icon_broken")
		_icon.custom_minimum_size = Vector2(150, 150)
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_box.add_child(_icon)
		title_col = Palette.GOLD if mood == "victory" else Palette.MAGENTA
		border = Color(title_col, 0.85)
	var ps := UiTheme._box(Color(Palette.BG_PANEL, 0.95), border, 26, Color(border, 0.35))
	ps.content_margin_left = 40
	ps.content_margin_right = 40
	ps.content_margin_top = 28
	ps.content_margin_bottom = 28
	_panel.add_theme_stylebox_override("panel", ps)
	var heading := UiTheme.label(title, 60 if mood != "" else 54, title_col)
	_box.add_child(heading)
	_t = 0.0
	fx.clear()
	_burst_left = 1.6 if mood == "victory" else (0.01 if mood == "defeat" else 0.0)
	for l in lines:
		_add_line(l)
	if content != null:
		_box.add_child(content)
	for l in after:
		_add_line(l)
	var first: Button = null
	for b in buttons:
		var btn := UiTheme.button(b[0], b[1])
		_box.add_child(btn)
		if first == null:
			first = btn
	_dim.visible = true
	_panel.visible = true
	visible = true
	if first != null:
		first.grab_focus.call_deferred()


func _process(delta: float) -> void:
	if not _panel.visible:
		return
	_t += delta
	var centre := size / 2.0
	if _burst_left > 0.0:
		var before := _burst_left
		_burst_left -= delta
		if mood == "victory" and int(before * 6.0) != int(_burst_left * 6.0):
			var cols := [Palette.GOLD, Palette.MAGENTA, Palette.CYAN, Palette.PURPLE, Palette.ELECTRIC]
			var at := centre + Vector2(_rng.randf_range(-0.35, 0.35) * size.x, -size.y * _rng.randf_range(0.2, 0.32))
			fx.burst(at, cols[_rng.randi() % cols.size()], 18, 7.0, 1.1, 0.16)
			fx.ring(at, Palette.GOLD, 2.5, 0.6)
		elif mood == "defeat" and _burst_left <= 0.0:
			fx.ring(centre - Vector2(0, size.y * 0.22), Palette.MAGENTA, 6.0, 0.9)
			fx.burst(centre - Vector2(0, size.y * 0.22), Palette.MAGENTA, 14, 3.0, 1.0, 0.12)
	if _icon != null and is_instance_valid(_icon):
		var k := 1.0 + 0.05 * sin(_t * 3.0)
		_icon.pivot_offset = _icon.size / 2.0
		_icon.scale = Vector2(k, k)
	var was := fx.active()
	fx.step(delta)
	if was or fx.active():
		fx.queue_redraw()


func _add_line(l: Array) -> void:
	var lab := UiTheme.label(l[0], l[1], l[2])
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(lab)


## The open menu's content control (null if none), for tests.
func content() -> Control:
	for c in _box.get_children():
		if c is ResultsTable and not c.is_queued_for_deletion():
			return c
	return null


func show_banner(lines: Array) -> void:
	hide_all()
	for c in _banner.get_children():
		c.queue_free()
	for l in lines:
		var lab := UiTheme.label(l[0], l[1], l[2])
		lab.add_theme_constant_override("outline_size", 10)
		lab.add_theme_color_override("font_outline_color", Palette.BG)
		_banner.add_child(lab)
	_banner_panel.visible = true
	visible = true


func hide_all() -> void:
	fx.clear()
	fx.queue_redraw()
	_burst_left = 0.0
	_dim.visible = false
	_panel.visible = false
	_banner_panel.visible = false
	visible = false


func menu_open() -> bool:
	return _panel.visible
