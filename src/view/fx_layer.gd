class_name FxLayer
extends Node2D
## Short-lived effects: particle bursts, shock rings and score pop-ups. Plain
## arrays, drawn only while something is alive (no redraw when idle).
## Phase 6: glow/spark/ring sprites from the actor atlas, pop-ups in the
## game font. MAX_PARTICLES bounds the cost.

const MAX_PARTICLES := 256

var cell := 32.0
# particles: position, velocity (px/s), life left, total life, colour, size
var _pp := PackedVector2Array()
var _pv := PackedVector2Array()
var _pl := PackedFloat32Array()
var _pt := PackedFloat32Array()
var _pc := PackedColorArray()
var _ps := PackedFloat32Array()
# rings: centre, life left, total, colour, max radius
var _rings: Array = []
# pop-ups: [pos, text, life left, colour]
var _texts: Array = []
var _rng := RandomNumberGenerator.new()   ## cosmetic only, never the simulation's


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func burst(at: Vector2, color: Color, count: int, speed: float, life: float, size: float) -> void:
	for i in count:
		if _pp.size() >= MAX_PARTICLES:
			return
		var a := _rng.randf() * TAU
		var v := Vector2.from_angle(a) * speed * cell * _rng.randf_range(0.4, 1.0)
		_pp.append(at)
		_pv.append(v)
		var l := life * _rng.randf_range(0.6, 1.0)
		_pl.append(l)
		_pt.append(l)
		_pc.append(color)
		_ps.append(size * cell * _rng.randf_range(0.6, 1.2))


func ring(at: Vector2, color: Color, radius_cells: float, life: float) -> void:
	_rings.append([at, life, life, color, radius_cells * cell])


func popup(at: Vector2, text: String, color: Color) -> void:
	_texts.append([at, text, 0.9, color])


func active() -> bool:
	return not _pp.is_empty() or not _rings.is_empty() or not _texts.is_empty()


func clear() -> void:
	_pp.clear(); _pv.clear(); _pl.clear(); _pt.clear(); _pc.clear(); _ps.clear()
	_rings.clear()
	_texts.clear()


func step(delta: float) -> void:
	var i := 0
	while i < _pp.size():
		_pl[i] -= delta
		if _pl[i] <= 0.0:
			var last := _pp.size() - 1
			_pp[i] = _pp[last]; _pv[i] = _pv[last]; _pl[i] = _pl[last]
			_pt[i] = _pt[last]; _pc[i] = _pc[last]; _ps[i] = _ps[last]
			_pp.resize(last); _pv.resize(last); _pl.resize(last)
			_pt.resize(last); _pc.resize(last); _ps.resize(last)
			continue
		_pp[i] += _pv[i] * delta
		_pv[i] *= 0.9
		i += 1
	for r in _rings:
		r[1] -= delta
	_rings = _rings.filter(func(r: Array) -> bool: return r[1] > 0.0)
	for tx in _texts:
		tx[2] -= delta
		tx[0].y -= cell * 1.2 * delta
	_texts = _texts.filter(func(tx: Array) -> bool: return tx[2] > 0.0)


func _draw() -> void:
	# Sprites from the actor atlas (one texture: the particles batch). Each
	# particle is a soft glow with a bright spark core while young.
	for i in _pp.size():
		var k := _pl[i] / _pt[i]
		var sz := _ps[i] * (0.6 + 0.6 * k)
		Art.draw(self, "fx_glow", _pp[i], sz * 3.2, Color(_pc[i], k * 0.8))
		if k > 0.35:
			Art.draw(self, "fx_spark", _pp[i], sz * 2.2, Color(_pc[i].lightened(0.5), k))
	for r in _rings:
		var k: float = r[1] / r[2]
		var rad: float = r[4] * (1.0 - k * k)
		Art.draw(self, "fx_ring", r[0], rad * 2.0 / 0.86, Color(r[3], k))
	var font := Art.font("ui_bold")
	var fs := int(maxf(14.0, cell * 0.7))
	# all outlines first, then all fills: two batches instead of two per pop-up
	for pass_i in 2:
		for tx in _texts:
			var k: float = clampf(tx[2] / 0.4, 0.0, 1.0)
			var grow: float = 1.0 + 0.35 * clampf((tx[2] - 0.7) / 0.2, 0.0, 1.0)   # pops in, then settles
			var size := int(fs * grow)
			var w := font.get_string_size(tx[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var at: Vector2 = tx[0] - Vector2(w / 2.0, 0)
			if pass_i == 0:
				draw_string_outline(font, at, tx[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(Palette.BG_DEEP, k))
			else:
				draw_string(font, at, tx[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(tx[3], k))
