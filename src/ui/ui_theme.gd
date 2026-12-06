class_name UiTheme
## One theme for every screen, built in code so there are no theme resources
## to keep in sync. Phase 6: Play for text and numbers, League Spartan for
## headings, neon-edged panels and buttons with a soft glow (StyleBoxFlat
## shadows: no shaders).

static var _theme: Theme
## Labels at or above this size are headings (title font, neon outline).
const HEADING_SIZE := 48


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = Art.font("ui")
	t.default_font_size = 30
	t.set_font("font", "Button", Art.font("ui_bold"))
	t.set_color("font_color", "Label", Palette.TEXT)
	t.set_color("font_color", "Button", Palette.TEXT)
	t.set_color("font_pressed_color", "Button", Palette.BG)
	t.set_color("font_hover_color", "Button", Palette.TEXT)
	t.set_color("font_focus_color", "Button", Palette.TEXT)
	t.set_color("font_hover_pressed_color", "Button", Palette.BG)
	t.set_font_size("font_size", "Button", 32)
	t.set_stylebox("normal", "Button", _box(Color(Palette.BG_PANEL, 0.92), Color(Palette.ELECTRIC, 0.75), 18, Color(Palette.ELECTRIC, 0.22)))
	t.set_stylebox("hover", "Button", _box(Palette.BG_PANEL.lightened(0.08), Palette.ACCENT, 18, Color(Palette.ACCENT, 0.35)))
	t.set_stylebox("pressed", "Button", _box(Palette.ELECTRIC, Palette.ACCENT, 18, Color(Palette.ACCENT, 0.5)))
	t.set_stylebox("hover_pressed", "Button", _box(Palette.ELECTRIC, Palette.ACCENT, 18, Color(Palette.ACCENT, 0.5)))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), Color(Palette.GOLD, 0.85)))
	t.set_stylebox("disabled", "Button", _box(Palette.BG_PANEL.darkened(0.3), Color(Palette.TEXT_DIM, 0.35)))
	t.set_stylebox("panel", "PanelContainer", _box(Color(Palette.BG_PANEL, 0.95), Color(Palette.PURPLE, 0.7), 26, Color(Palette.PURPLE, 0.30)))
	t.set_color("font_pressed_color", "Button", Palette.TEXT)
	t.set_color("font_hover_pressed_color", "Button", Palette.TEXT)
	t.set_color("font_disabled_color", "Button", Palette.TEXT_DIM)
	# LineEdit, CheckButton and scroll bars in the same language
	t.set_stylebox("normal", "LineEdit", _box(Palette.BG_DEEP, Color(Palette.ELECTRIC, 0.6), 14))
	t.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), Palette.ACCENT, 14))
	t.set_color("font_color", "LineEdit", Palette.TEXT)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(Palette.PURPLE, 0.6)
	grab.set_corner_radius_all(6)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	_theme = t
	return t


static func _box(bg: Color, border: Color, radius: int = 18, glow: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 16
	s.content_margin_bottom = 16
	s.anti_aliasing = true
	if glow.a > 0.0:
		s.shadow_color = glow
		s.shadow_size = 10
	return s


static func label(text: String, size: int = 30, color: Color = Palette.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if size >= HEADING_SIZE:
		l.add_theme_font_override("font", Art.font("title"))
		l.add_theme_constant_override("outline_size", 12)
		l.add_theme_color_override("font_outline_color", Color(color, 0.28))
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
