class_name PerfProbe
extends RefCounted
## Frame-time statistics for the FPS overlay and the device performance test.

var warmup_s := 0.0
var elapsed := 0.0
var frames := PackedFloat32Array()     ## frame times (ms) after warm-up
var steps := PackedFloat32Array()      ## simulation step times (ms)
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
	if session != null:
		input_ms_avg = session.input_latency_ms_avg
		input_ms_max = session.input_latency_ms_max
		inputs = session.inputs_applied
	draw_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	draw_samples += 1
	process_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	mem_peak = maxi(mem_peak, int(Performance.get_monitor(Performance.MEMORY_STATIC)))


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
