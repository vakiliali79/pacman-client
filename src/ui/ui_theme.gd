class_name UiTheme
## One theme for every screen (rounded neon buttons on deep navy), built in
## code so there are no theme resources to keep in sync.

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 30
	t.set_color("font_color", "Label", Palette.TEXT)
	t.set_color("font_color", "Button", Palette.TEXT)
	t.set_color("font_pressed_color", "Button", Palette.BG)
	t.set_color("font_hover_color", "Button", Palette.TEXT)
	t.set_color("font_focus_color", "Button", Palette.TEXT)
	t.set_color("font_hover_pressed_color", "Button", Palette.BG)
	t.set_font_size("font_size", "Button", 32)
	t.set_stylebox("normal", "Button", _box(Palette.BG_PANEL, Color(Palette.ACCENT, 0.6)))
	t.set_stylebox("hover", "Button", _box(Palette.BG_PANEL.lightened(0.08), Palette.ACCENT))
	t.set_stylebox("pressed", "Button", _box(Palette.ACCENT, Palette.ACCENT))
	t.set_stylebox("hover_pressed", "Button", _box(Palette.ACCENT, Palette.ACCENT))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), Color(Palette.GOLD, 0.8)))
	t.set_stylebox("disabled", "Button", _box(Palette.BG_PANEL.darkened(0.3), Color(Palette.TEXT_DIM, 0.4)))
	t.set_stylebox("panel", "PanelContainer", _box(Color(Palette.BG_PANEL, 0.96), Color(Palette.ACCENT, 0.5), 24))
	_theme = t
	return t


static func _box(bg: Color, border: Color, radius: int = 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 16
	s.content_margin_bottom = 16
	return s


static func label(text: String, size: int = 30, color: Color = Palette.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, on_press: Callable, min_height: float = 96.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_height)
	b.pressed.connect(on_press)
	return b


## Row of mutually exclusive options. Returns the row.
static func choice(title: String, options: Array, current: int, on_change: Callable) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var l := label(title, 26, Palette.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == current
		b.custom_minimum_size = Vector2(0, 80)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 28)
		var idx := i
		b.pressed.connect(func() -> void: on_change.call(idx))
		row.add_child(b)
	return box
