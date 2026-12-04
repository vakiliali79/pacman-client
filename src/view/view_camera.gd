class_name ViewCamera
extends RefCounted
## Camera follow for the Large Arena (design §6.4): pure math, no nodes and
## no game state. Units are canvas units (map pixels at the current cell).
##
## * Per axis: active when the map is larger than the play area on that
##   axis. An inactive axis stays fixed (the play area equals the map there).
## * Smoothing: cam += (target - cam) * (1 - e^(-dt / TAU)) per active axis.
## * Clamp: the camera centre stays in [view / 2, map - view / 2], applied
##   after smoothing on every update, so the visible rectangle never leaves
##   the map.
## * Tunnel wrap: a target jump of more than half the map on an axis eases
##   (ease-out) to the opposite clamped edge in WRAP_EASE seconds (no slow
##   pan across the map).
## * Pixel snap: offset() is rounded to whole physical pixels.
##
## The caller (GameView) supplies the target: the human pac's interpolated
## draw position. It holds the target while the human is dead and handles
## the respawn cut. Nothing here reads or writes the simulation.

const TAU := 0.12          ## smoothing time constant, seconds
const WRAP_EASE := 0.15    ## tunnel wrap: ease to the opposite edge, seconds
const WRAP_EXP := 12.0     ## ease-out steepness: 95 % of the way after 2 / 9 of WRAP_EASE

var map_size := Vector2.ZERO
var view_size := Vector2.ZERO
var active_x := false
var active_y := false
## Canvas -> physical pixel scale (for pixel snapping).
var pixel_scale := 1.0
## Camera centre in map coordinates.
var center := Vector2.ZERO

var _last_target := Vector2.ZERO
var _has_target := false
var _ease_left := Vector2.ZERO        ## seconds of wrap ease left per axis
var _ease_from := Vector2.ZERO


func configure(map_size_: Vector2, view_size_: Vector2, pixel_scale_: float = 1.0) -> void:
	map_size = map_size_
	view_size = Vector2(minf(view_size_.x, map_size_.x), minf(view_size_.y, map_size_.y))
	active_x = map_size.x > view_size.x + 0.01
	active_y = map_size.y > view_size.y + 0.01
	pixel_scale = maxf(pixel_scale_, 0.0001)
	_has_target = false
	center = map_size / 2.0


func is_active() -> bool:
	return active_x or active_y


## The target, clamped to the allowed camera centres.
func clamp_center(p: Vector2) -> Vector2:
	var out := map_size / 2.0
	if active_x:
		out.x = clampf(p.x, view_size.x / 2.0, map_size.x - view_size.x / 2.0)
	if active_y:
		out.y = clampf(p.y, view_size.y / 2.0, map_size.y - view_size.y / 2.0)
	return out


## Jumps to the target (first frame, resize, resume, READY, respawn cut).
func snap(target: Vector2) -> void:
	center = clamp_center(target)
	_last_target = target
	_has_target = true
	_ease_left = Vector2.ZERO


## One frame of follow towards `target` after `dt` seconds.
func update(target: Vector2, dt: float) -> void:
	if not _has_target:
		snap(target)
		return
	var goal := clamp_center(target)
	var k := 1.0 - exp(-maxf(dt, 0.0) / TAU)
	var c := center
	for axis in 2:
		if not (active_x if axis == 0 else active_y):
			continue
		# a jump of more than half the map: a tunnel wrap
		if absf(target[axis] - _last_target[axis]) > map_size[axis] * 0.5:
			_ease_left[axis] = WRAP_EASE
			_ease_from[axis] = c[axis]
		if _ease_left[axis] > 0.0:
			_ease_left[axis] = maxf(0.0, _ease_left[axis] - dt)
			# front-loaded ease-out: the pac re-enters at the far edge, so that
			# edge is on screen by the next frame (design: pac visible within
			# 1 frame); the remaining few pixels settle by WRAP_EASE
			var t := 1.0 - _ease_left[axis] / WRAP_EASE
			t = 1.0 - pow(1.0 - t, WRAP_EXP)
			c[axis] = lerpf(_ease_from[axis], goal[axis], t)
		else:
			c[axis] += (goal[axis] - c[axis]) * k
	_last_target = target
	center = clamp_center(c)


func easing() -> bool:
	return _ease_left.x > 0.0 or _ease_left.y > 0.0


## World node offset inside the play area, snapped to physical pixels.
func offset() -> Vector2:
	var o := view_size / 2.0 - center
	var s := pixel_scale
	var lo := view_size - map_size   # most negative offset: the far map edge
	# rounded, then kept on whole pixels inside [lo, 0] (never past the edge)
	return Vector2(clampf(roundf(o.x * s), ceilf(lo.x * s), 0.0), clampf(roundf(o.y * s), ceilf(lo.y * s), 0.0)) / s


## The part of the map shown, in map coordinates (from the snapped offset).
func visible_rect() -> Rect2:
	return Rect2(-offset(), view_size)
