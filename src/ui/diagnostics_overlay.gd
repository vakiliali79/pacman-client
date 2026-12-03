class_name DiagnosticsOverlay
extends Label
## FPS / frame-time overlay (Settings > FPS overlay). Updates twice a second.

var _times := PackedFloat32Array()
var _acc := 0.0
var session: GameSession


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", 20)
	add_theme_color_override("font_color", Palette.GOLD)
	add_theme_constant_override("outline_size", 6)
	add_theme_color_override("font_outline_color", Palette.BG)


func _process(delta: float) -> void:
	_times.append(delta * 1000.0)
	if _times.size() > 120:
		_times = _times.slice(_times.size() - 120)
	_acc += delta
	if _acc < 0.5:
		return
	_acc = 0.0
	var sorted := _times.duplicate()
	sorted.sort()
	var avg := 0.0
	for v in _times:
		avg += v
	avg /= maxi(1, _times.size())
	var sim := "-"
	var lat := "-"
	if session != null:
		sim = "%.2f" % (session.step_usec_avg / 1000.0)
		lat = "%.0f" % session.input_latency_ms_avg
	text = "%d fps  frame %.1f ms (p99 %.1f, max %.1f)\nsim %s ms  draws %d  mem %.0f MB  input->tick %s ms" % [
		Engine.get_frames_per_second(), avg, PerfProbe.pct(sorted, 99), sorted[sorted.size() - 1],
		sim, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, lat]
