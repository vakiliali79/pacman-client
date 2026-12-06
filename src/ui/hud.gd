class_name Hud
extends Control
## Score, best, level (or time and rank in Arena), lives and the pause button.
## Labels change only when their value changes (no per-frame relayout).

signal pause_pressed

var _score := UiTheme.label("0", 44, Palette.TEXT)
var _left_cap := UiTheme.label("SCORE", 20, Palette.TEXT_DIM)
var _mid := UiTheme.label("", 34, Palette.ACCENT)
var _mid_cap := UiTheme.label("LEVEL", 20, Palette.TEXT_DIM)
var _best := UiTheme.label("0", 30, Palette.GOLD)
var _best_cap := UiTheme.label("BEST", 20, Palette.TEXT_DIM)
var _pause := Button.new()
var _lives := Control.new()
## Large Arena: items collected (the tie-break), in the lives row.
var _items := UiTheme.label("", 22, Palette.TEXT_DIM)
var _cache := {}
var _best_value := 0
var _lives_n := 0
## Large Arena: the timer turns gold and pulses in the last seconds.
const FINAL_SECONDS := 10
## Phase 6: bar panel and timer pill drawn behind the labels; the score
## pulses when it rises (display only).
var _vertical := false
var _score_value := -1
var _score_pulse := 0.0
var _bar_box := UiTheme._box(Color(Palette.BG_DEEP, 0.78), Color(Palette.ELECTRIC, 0.55), 22, Color(Palette.ELECTRIC, 0.18))
var _pill_box := UiTheme._box(Color(Palette.BG_PANEL, 0.9), Color(Palette.ACCENT, 0.7), 30)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for l in [_score, _left_cap, _mid, _mid_cap, _best, _best_cap]:
		add_child(l)
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_left_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_best_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pause.text = "II"
	_pause.add_theme_font_size_override("font_size", 34)
	_pause.pressed.connect(func() -> void: pause_pressed.emit())
	_pause.focus_mode = Control.FOCUS_NONE
	add_child(_pause)
	_lives.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lives.draw.connect(_draw_lives)
	add_child(_lives)
	_items.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_items.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_items.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_items.visible = false
	add_child(_items)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_lives.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for l: Label in [_score, _mid, _best]:
		l.add_theme_font_override("font", Art.font("ui_bold"))
		l.add_theme_constant_override("outline_size", 8)
	_score.add_theme_color_override("font_outline_color", Color(Palette.ELECTRIC, 0.35))
	_mid.add_theme_color_override("font_outline_color", Color(Palette.ACCENT, 0.25))
	_best.add_theme_color_override("font_outline_color", Color(Palette.GOLD, 0.25))
	for l: Label in [_left_cap, _mid_cap, _best_cap]:
		l.add_theme_font_override("font", Art.font("ui_bold"))


func _draw() -> void:
	var r := Rect2(Vector2(6, 4), size - Vector2(12, 8))
	if not _vertical:
		r.size.y = minf(r.size.y, 128.0)
	draw_style_box(_bar_box, r)
	if _mid.visible and _mid.text != "":
		var pill := Rect2(_mid.position + Vector2(_mid.size.x * 0.2, -2), Vector2(_mid.size.x * 0.6, _mid.size.y + 4))
		if _vertical:
			pill = Rect2(_mid.position + Vector2(-8, -2), Vector2(_mid.size.x * 0.7, _mid.size.y + 4))
		draw_style_box(_pill_box, pill)


func _process(delta: float) -> void:
	if _score_pulse > 0.0:
		_score_pulse = maxf(0.0, _score_pulse - delta * 4.0)
		var k := 1.0 + 0.12 * _score_pulse
		_score.pivot_offset = Vector2(0, _score.size.y / 2.0)
		_score.scale = Vector2(k, k)


## Places the HUD in a bar of `bar` size (portrait: top; landscape: side).
func arrange(bar: Rect2, vertical: bool) -> void:
	position = bar.position
	size = bar.size
	var w := bar.size.x
	var pb := 84.0
	_vertical = vertical
	queue_redraw()
	if not vertical:
		_left_cap.position = Vector2(16, 6); _left_cap.size = Vector2(w * 0.4, 24)
		_score.position = Vector2(16, 26); _score.size = Vector2(w * 0.4, 56)
		_mid_cap.position = Vector2(w * 0.35, 6); _mid_cap.size = Vector2(w * 0.3, 24)
		_mid.position = Vector2(w * 0.35, 28); _mid.size = Vector2(w * 0.3, 48)
		_best_cap.position = Vector2(w * 0.55, 6); _best_cap.size = Vector2(w * 0.45 - pb - 32, 24)
		_best.position = Vector2(w * 0.55, 30); _best.size = Vector2(w * 0.45 - pb - 32, 44)
		_pause.position = Vector2(w - pb - 12, 10); _pause.size = Vector2(pb, pb)
		_lives.position = Vector2(16, 86); _lives.size = Vector2(w * 0.6, 34)
		_items.position = _lives.position; _items.size = _lives.size
	else:
		var y := 16.0
		_pause.position = Vector2(w - pb - 12, y); _pause.size = Vector2(pb, pb)
		y += pb + 20
		for pair in [[_left_cap, _score], [_mid_cap, _mid], [_best_cap, _best]]:
			pair[0].position = Vector2(16, y); pair[0].size = Vector2(w - 32, 24)
			pair[1].position = Vector2(16, y + 22); pair[1].size = Vector2(w - 32, 52)
			pair[0].horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			pair[1].horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			y += 96
		_lives.position = Vector2(16, y); _lives.size = Vector2(w - 32, 34)
		_items.position = _lives.position; _items.size = _lives.size
	_cache.clear()


func refresh(s: GameSession, best: int) -> void:
	var p := s.human()
	if p.score > _score_value and _score_value >= 0:
		_score_pulse = 1.0
	_score_value = p.score
	_set_text(_score, "score", _fmt(p.score))
	if s.setup.mode == MatchConfig.MODE_CLASSIC:
		_set_text(_mid_cap, "midcap", "LEVEL")
		_set_text(_mid, "mid", str(s.sim.state.level_index + 1))
		_set_text(_best_cap, "bestcap", "BEST")
		_set_text(_best, "best", _fmt(maxi(best, p.score)))
	elif s.setup.mode == MatchConfig.MODE_ARENA_TIMED:
		_refresh_large(s)
	else:
		_set_text(_mid_cap, "midcap", "TIME")
		var sec := s.seconds_left()
		_set_text(_mid, "mid", "%d:%02d" % [sec / 60, sec % 60])
		_set_text(_best_cap, "bestcap", "RANK")
		_set_text(_best, "best", "%d / %d" % [s.human_rank(), s.sim.state.pacs.size()])
	var lives := p.lives if s.setup.mode == MatchConfig.MODE_CLASSIC else 0
	if lives != _lives_n:
		_lives_n = lives
		_lives.queue_redraw()


## Large Arena: TIME rounded up (3:00 .. 0:00); gold with a pulse once per
## second in the last FINAL_SECONDS; RANK shows shared ranks as "2=".
func _refresh_large(s: GameSession) -> void:
	_set_text(_mid_cap, "midcap", "TIME")
	var sec := s.seconds_left()
	_set_text(_mid, "mid", "%d:%02d" % [sec / 60, sec % 60])
	var final := sec <= FINAL_SECONDS and s.sim.state.tick > 0
	var col := Palette.GOLD if final else Palette.ACCENT
	if _cache.get("midcol", Color.BLACK) != col:
		_cache["midcol"] = col
		_mid.add_theme_color_override("font_color", col)
	# pulse: grows at each new second, settles within the second
	var pulse := 1.0
	if final and s.phase == GameSession.Phase.PLAYING:
		var left := s.sim.config.ruleset.match_ticks - s.sim.state.tick
		var into := float((Simulation.HZ - left % Simulation.HZ) % Simulation.HZ) / Simulation.HZ
		pulse = 1.0 + 0.18 * maxf(0.0, 1.0 - into * 3.0)
	_mid.pivot_offset = _mid.size / 2.0
	_mid.scale = Vector2(pulse, pulse)
	_set_text(_best_cap, "bestcap", "RANK")
	var rank := s.human_rank()
	var shared := s.sim.mode.ranks(s.sim).count(rank) > 1
	_set_text(_best, "best", "%d%s / %d" % [rank, "=" if shared else "", s.sim.state.pacs.size()])
	_items.visible = true
	var items := s.sim.state.items_collected
	_set_text(_items, "items", "ITEMS %d" % (items[GameSession.HUMAN] if items.size() > GameSession.HUMAN else 0))


func _set_text(l: Label, key: String, text: String) -> void:
	if _cache.get(key, "") != text:
		var was_empty: bool = _cache.get(key, "") == ""
		_cache[key] = text
		l.text = text
		if was_empty and l == _mid:
			queue_redraw()


static func _fmt(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


func _draw_lives() -> void:
	var h := _lives.size.y
	for i in mini(_lives_n, 8):
		var c := Vector2(h * 0.6 + i * h * 1.15, h * 0.5)
		Art.draw(_lives, "icon_life", c, h * 1.45)
