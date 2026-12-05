class_name Leaderboard
extends Control
## Live leaderboard for Large Arena (design §6.2): the top 3 plus the human
## player, built from GameSession.standings() (= the mode's ranks()). Shared
## ranks read "2=". Display only: it never takes touches.
##
## Refresh: at most MAX_UPDATES_PER_SECOND times per second, and only when a
## shown value changes (rows are cached text, as in the HUD).

const MAX_UPDATES_PER_SECOND := 4
const SHOWN := 3
const ROW_H := 30.0
const FONT := 22

var updates := 0                    ## text rebuilds (tests)
var shown_rows: Array[Dictionary] = []
var _labels: Array[Label] = []
var _swatches: Array[ColorRect] = []
var _since := 1.0
var _key := ""
var _bg := ColorRect.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.color = Color(Palette.BG, 0.62)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	for i in SHOWN + 1:
		var sw := ColorRect.new()
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sw.size = Vector2(14, 14)
		add_child(sw)
		_swatches.append(sw)
		var l := UiTheme.label("", FONT, Palette.TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(l)
		_labels.append(l)
	size = Vector2(240, ROW_H * (SHOWN + 1) + 12)
	_layout_rows()


func _layout_rows() -> void:
	_bg.size = size
	for i in _labels.size():
		_swatches[i].position = Vector2(10, 6 + i * ROW_H + (ROW_H - 14) / 2.0)
		_labels[i].position = Vector2(32, 6 + i * ROW_H)
		_labels[i].size = Vector2(size.x - 40, ROW_H)


## Called every frame; rebuilds the rows only when allowed and changed.
func refresh(s: GameSession, delta: float) -> void:
	_since += delta
	if _since < 1.0 / MAX_UPDATES_PER_SECOND:
		return
	var rows := pick_rows(s.standings(), GameSession.HUMAN)
	var key := str(rows)
	if key == _key:
		return
	_since = 0.0
	_key = key
	shown_rows = rows
	updates += 1
	var all := s.standings()
	for i in _labels.size():
		var vis := i < rows.size()
		_labels[i].visible = vis
		_swatches[i].visible = vis
		if not vis:
			continue
		var r: Dictionary = rows[i]
		var shared := all.filter(func(x: Dictionary) -> bool: return x["rank"] == r["rank"]).size() > 1
		var who := "You" if r["slot"] == GameSession.HUMAN else "AI %d" % r["slot"]
		_labels[i].text = "%d%s %s  %s" % [r["rank"], "=" if shared else "", who, Hud._fmt(r["score"])]
		_labels[i].add_theme_color_override("font_color", Palette.GOLD if r["slot"] == GameSession.HUMAN else Palette.TEXT)
		_swatches[i].color = Palette.PACS[r["slot"] % Palette.PACS.size()]
	var h := ROW_H * rows.size() + 12
	if not is_equal_approx(size.y, h):
		size.y = h
		_bg.size = size


## The top SHOWN rows plus the human's row if it is not among them.
static func pick_rows(standings: Array[Dictionary], human: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in mini(SHOWN, standings.size()):
		out.append(standings[i])
	for r in standings:
		if r["slot"] == human and not out.has(r):
			out.append(r)
	return out
