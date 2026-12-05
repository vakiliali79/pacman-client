class_name PerfProbe
extends RefCounted
## Frame-time statistics for the FPS overlay and the device performance test.

var warmup_s := 0.0
var elapsed := 0.0
var frames := PackedFloat32Array()     ## frame times (ms) after warm-up
var steps := PackedFloat32Array()      ## simulation step times (ms)
var ai := PackedFloat32Array()         ## bot decision times per tick (ms)
var timeline: Array = []               ## per 30 s: fps, frame p95, tick ms, memory
var mem_start := 0
var _win_frames := PackedFloat32Array()
var _win_ticks := PackedFloat32Array()
var _win_start := 0.0
var draw_calls := 0
var draw_samples := 0
var mem_peak := 0
var ticks := 0
var process_ms := PackedFloat32Array()  ## script/engine CPU time per frame
var objects_start := -1
var input_ms_avg := 0.0
var input_ms_max := 0.0
var inputs := 0
var objects_end := 0
## Large Arena camera metrics (design §8): frames with the camera outside
## the map, per-frame camera steps (canvas units) and the camera lag: the
## distance (tiles) between the camera centre and where the clamp would put
## the human (0 when centred or held at an edge). Empty for Classic and the
## Small Arena.
var cam_frames := 0
var cam_outside := 0
var cam_steps := PackedFloat32Array()
var cam_dist := PackedFloat32Array()
var _cam_last := Vector2.INF


func _init(warmup: float = 0.0) -> void:
	warmup_s = warmup


func frame(delta: float, session: GameSession, ran_ticks: int) -> void:
	elapsed += delta
	if elapsed < warmup_s:
		return
	frames.append(delta * 1000.0)
	objects_end = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	if objects_start < 0:
		objects_start = objects_end
	ticks += ran_ticks
	if ran_ticks > 0 and session != null:
		steps.append(session.step_usec / 1000.0)
		ai.append(session.ai_usec / 1000.0)
		_win_ticks.append((session.step_usec + session.ai_usec) / 1000.0)
	_win_frames.append(delta * 1000.0)
	if mem_start == 0:
		mem_start = int(Performance.get_monitor(Performance.MEMORY_STATIC))
	if elapsed - warmup_s - _win_start >= TIMELINE_S:
		_close_window()
	if session != null:
		input_ms_avg = session.input_latency_ms_avg
		input_ms_max = session.input_latency_ms_max
		inputs = session.inputs_applied
	draw_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	draw_samples += 1
	process_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	mem_peak = maxi(mem_peak, int(Performance.get_monitor(Performance.MEMORY_STATIC)))


const TIMELINE_S := 30.0


## One timeline entry (frame pacing and tick cost over the last window), to
## see throttling or leaks over a long run.
func _close_window() -> void:
	var f := _win_frames.duplicate()
	f.sort()
	var t := _win_ticks.duplicate()
	t.sort()
	var tot := 0.0
	for v in _win_frames:
		tot += v
	timeline.append({"t_s": roundi(elapsed - warmup_s),
			"fps": snappedf(_win_frames.size() / maxf(0.001, tot / 1000.0), 0.1),
			"frame_ms_p95": snappedf(pct(f, 95), 0.01),
			"tick_ms_p50": snappedf(pct(t, 50), 0.001), "tick_ms_p99": snappedf(pct(t, 99), 0.001),
			"mem_static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
			"battery_temp_c": battery_temp_c()})
	_win_frames.clear()
	_win_ticks.clear()
	_win_start = elapsed - warmup_s


## Battery temperature (°C) where the platform lets an app read it (Android
## sysfs; often blocked), else null. Best effort only.
static func battery_temp_c() -> Variant:
	for path in ["/sys/class/power_supply/battery/temp", "/sys/class/thermal/thermal_zone0/temp"]:
		if FileAccess.file_exists(path):
			var txt := FileAccess.get_file_as_string(path).strip_edges()
			if txt.is_valid_int():
				var v := txt.to_int()
				return v / 10.0 if v < 1000 else v / 1000.0   # tenths (battery) or millidegrees (thermal)
	return null


func measured_seconds() -> float:
	return maxf(0.0, elapsed - warmup_s)


## Called each measured frame of a Large Arena run with an active camera.
func camera_frame(view: GameView) -> void:
	if warmup_s > 0.0 and elapsed < warmup_s:
		return
	var cam := view.camera
	cam_frames += 1
	if not Rect2(Vector2.ZERO, cam.map_size).grow(0.01).encloses(cam.visible_rect()):
		cam_outside += 1
	var o := view.world.position
	if _cam_last != Vector2.INF:
		cam_steps.append((o - _cam_last).length())
	_cam_last = o
	if view.session.human().alive:
		cam_dist.append((cam.clamp_center(view.human_draw_px()) - cam.center).length() / view.cell)


static func pct(sorted: PackedFloat32Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(ceil(p / 100.0 * sorted.size())) - 1, 0, sorted.size() - 1)]


func summary() -> Dictionary:
	var f := frames.duplicate()
	f.sort()
	var s := steps.duplicate()
	s.sort()
	var total := 0.0
	var slow := 0
	for v in frames:
		total += v
		if v > 25.0:   # 1.5 frames at 60 Hz
			slow += 1
	var pr := process_ms.duplicate()
	pr.sort()
	var st := 0.0
	for v in steps:
		st += v
	var out := _summary(f, s, pr, total, slow, st)
	var a := ai.duplicate()
	a.sort()
	var at := 0.0
	for v in ai:
		at += v
	out["ai_ms_avg"] = snappedf(at / maxi(1, ai.size()), 0.001)
	out["ai_ms_p99"] = snappedf(pct(a, 99), 0.001)
	out["ai_ms_max"] = snappedf(pct(a, 100), 0.001)
	out["tick_ms_avg"] = snappedf((st + at) / maxi(1, steps.size()), 0.001)
	out["mem_static_start_mb"] = snappedf(mem_start / 1048576.0, 0.1)
	if not timeline.is_empty():
		out["timeline"] = timeline
	if cam_frames > 0:
		var mean := 0.0
		for v in cam_steps:
			mean += v
		mean /= maxi(1, cam_steps.size())
		var var_ := 0.0
		for v in cam_steps:
			var_ += (v - mean) * (v - mean)
		var d := cam_dist.duplicate()
		d.sort()
		out["camera_frames"] = cam_frames
		out["camera_frames_outside_map"] = cam_outside
		out["camera_step_sigma"] = snappedf(sqrt(var_ / maxi(1, cam_steps.size())), 0.01)
		out["camera_lag_tiles_p50"] = snappedf(pct(d, 50), 0.01)
		out["camera_lag_tiles_p95"] = snappedf(pct(d, 95), 0.01)
	return out


func _summary(f: PackedFloat32Array, s: PackedFloat32Array, pr: PackedFloat32Array, total: float, slow: int, st: float) -> Dictionary:
	return {
		"seconds": snappedf(measured_seconds(), 0.01),
		"frames": frames.size(),
		"fps_avg": snappedf(frames.size() / maxf(0.001, total / 1000.0), 0.1),
		"frame_ms_p50": snappedf(pct(f, 50), 0.01),
		"frame_ms_p95": snappedf(pct(f, 95), 0.01),
		"frame_ms_p99": snappedf(pct(f, 99), 0.01),
		"frame_ms_max": snappedf(pct(f, 100), 0.01),
		"frames_over_25ms_pct": snappedf(100.0 * slow / maxi(1, frames.size()), 0.01),
		"sim_step_ms_avg": snappedf(st / maxi(1, steps.size()), 0.001),
		"sim_step_ms_p99": snappedf(pct(s, 99), 0.001),
		"cpu_process_ms_p50": snappedf(pct(pr, 50), 0.01),
		"cpu_process_ms_p99": snappedf(pct(pr, 99), 0.01),
		"ticks": ticks,
		"swipes_measured": inputs,
		"swipe_to_tick_ms_avg": snappedf(input_ms_avg, 0.1),
		"swipe_to_tick_ms_max": snappedf(input_ms_max, 0.1),
		"objects_start": objects_start,
		"objects_end": objects_end,
		"draw_calls_avg": snappedf(float(draw_calls) / maxi(1, draw_samples), 0.1),
		"mem_static_peak_mb": snappedf(mem_peak / 1048576.0, 0.1),
	}


static func device_info() -> Dictionary:
	return {
		"model": OS.get_model_name(),
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": OS.get_processor_name(),
		"cores": OS.get_processor_count(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"screen": "%dx%d @ %.0f Hz" % [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y, DisplayServer.screen_get_refresh_rate()],
		"engine": Engine.get_version_info()["string"],
		"debug_build": OS.is_debug_build(),
		"sim_version": SimVersion.SIM_VERSION,
	}
