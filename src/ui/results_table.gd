class_name ResultsTable
extends VBoxContainer
## Large Arena results table (design §6.3), built once from the final
## MatchResult snapshot: one row per player in the result's display order,
## columns rank ("2=" for a shared rank), player (slot colour), score and
## items. The human row is highlighted. Display only.

const COL_RANK := 70.0
const COL_SCORE := 150.0
const COL_ITEMS := 100.0
const ROW_H := 40.0
const FONT := 26

## Row controls in display order (tests): {slot, rank_text, score_text, items_text, panel}.
var row_info: Array[Dictionary] = []


static func rank_text(res: MatchResult, slot: int) -> String:
	return "%d%s" % [res.rank_of(slot), "=" if res.is_shared(slot) else ""]


static func player_name(slot: int, human: int) -> String:
	return "You" if slot == human else "AI %d" % slot


func _init(res: MatchResult = null) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)
	if res == null:
		return
	add_child(_row(["#", "Player", "Score", "Items"], Palette.TEXT_DIM, Color(0, 0, 0, 0), null, 22))
	for row in res.rows:
		var slot: int = row["slot"]
		var you: bool = row["human"]
		var texts := [rank_text(res, slot), player_name(slot, res.human_slot), Hud._fmt(row["score"]), str(row["items"])]
		var bg := Color(Palette.GOLD, 0.16) if you else Color(0, 0, 0, 0)
		var panel := _row(texts, Palette.GOLD if you else Palette.TEXT, bg, Palette.PACS[slot % Palette.PACS.size()], FONT)
		add_child(panel)
		row_info.append({"slot": slot, "rank_text": texts[0], "score_text": texts[2], "items_text": texts[3], "panel": panel, "human": you})


func _row(texts: Array, color: Color, bg: Color, swatch: Variant, font: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	panel.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.custom_minimum_size = Vector2(0, ROW_H if font == FONT else 30.0)
	h.add_theme_constant_override("separation", 10)
	panel.add_child(h)
	var widths := [COL_RANK, 0.0, COL_SCORE, COL_ITEMS]
	for i in 4:
		if i == 1:
			var sw := ColorRect.new()
			sw.custom_minimum_size = Vector2(16, 16)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sw.color = swatch if swatch != null else Color(0, 0, 0, 0)
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(sw)
		var l := UiTheme.label(texts[i], font, color)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if i <= 1 else HORIZONTAL_ALIGNMENT_RIGHT
		l.custom_minimum_size = Vector2(widths[i], 0)
		if i == 1:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
	return panel
