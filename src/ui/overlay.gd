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


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.color = Color(Palette.BG, 0.72)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)
	_center.add_child(_panel)
	_box.add_theme_constant_override("separation", 18)
	_box.custom_minimum_size = Vector2(520, 0)
	_panel.add_child(_box)
	var bs := UiTheme._box(Color(Palette.BG, 0.82), Color(Palette.ACCENT, 0.35), 24)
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
func show_menu(title: String, lines: Array, buttons: Array, content: Control = null, after: Array = []) -> void:
	hide_all()
	for c in _box.get_children():
		c.queue_free()
	_box.add_child(UiTheme.label(title, 54, Palette.ACCENT))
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
	_dim.visible = false
	_panel.visible = false
	_banner_panel.visible = false
	visible = false


func menu_open() -> bool:
	return _panel.visible
