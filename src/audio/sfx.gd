class_name Sfx
extends Node
## Original sound effects, synthesized at startup from simple waveforms (no
## audio files, nothing to license). A small player pool; pellet blips get a
## dedicated player so rapid eating restarts one voice instead of stacking.

const RATE := 22050
const POOL := 6

var enabled := true
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _pellet := AudioStreamPlayer.new()
var _next := 0


func _ready() -> void:
	_streams["pellet_a"] = _tone([[620.0, 660.0, 0.045]], "square", 0.16)
	_streams["pellet_b"] = _tone([[500.0, 540.0, 0.045]], "square", 0.16)
	_streams["power"] = _tone([[220.0, 880.0, 0.32]], "triangle", 0.5, 18.0)
	_streams["enemy"] = _tone([[523.0, 523.0, 0.06], [659.0, 659.0, 0.06], [784.0, 784.0, 0.06], [1046.0, 1046.0, 0.12]], "square", 0.28)
	_streams["death"] = _tone([[740.0, 90.0, 0.9]], "saw", 0.4, 9.0)
	_streams["bonus"] = _tone([[988.0, 988.0, 0.08], [1318.0, 1318.0, 0.16]], "triangle", 0.45)
	_streams["life"] = _tone([[523.0, 523.0, 0.09], [659.0, 659.0, 0.09], [784.0, 784.0, 0.09], [1046.0, 1046.0, 0.25]], "triangle", 0.45)
	_streams["level"] = _tone([[392.0, 392.0, 0.12], [523.0, 523.0, 0.12], [659.0, 659.0, 0.12], [784.0, 784.0, 0.12], [659.0, 659.0, 0.12], [1046.0, 1046.0, 0.4]], "square", 0.25)
	_streams["start"] = _tone([[330.0, 330.0, 0.14], [392.0, 392.0, 0.14], [494.0, 494.0, 0.14], [659.0, 659.0, 0.36]], "triangle", 0.4)
	_streams["ui"] = _tone([[880.0, 1200.0, 0.03]], "square", 0.12)
	_streams["tick"] = _tone([[1320.0, 1320.0, 0.035]], "square", 0.14)   # Large Arena last 10 s
	add_child(_pellet)
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func play(name: String) -> void:
	if not enabled or not _streams.has(name):
		return
	if name.begins_with("pellet"):
		_pellet.stream = _streams[name]
		_pellet.play()
		return
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = _streams[name]
	p.play()


func stop_all() -> void:
	_pellet.stop()
	for p in _players:
		p.stop()


## notes: [[freq_from, freq_to, seconds], ...] played in sequence.
static func _tone(notes: Array, wave: String, volume: float, vibrato_hz: float = 0.0) -> AudioStreamWAV:
	var data := PackedByteArray()
	var phase := 0.0
	for n in notes:
		var count := int(RATE * float(n[2]))
		var start := data.size()
		data.resize(start + count * 2)
		for i in count:
			var k := float(i) / count
			var f: float = lerpf(n[0], n[1], k)
			if vibrato_hz > 0.0:
				f *= 1.0 + 0.03 * sin(TAU * vibrato_hz * i / RATE)
			phase = fmod(phase + f / RATE, 1.0)
			var s: float
			match wave:
				"square":
					s = 1.0 if phase < 0.5 else -1.0
				"saw":
					s = phase * 2.0 - 1.0
				_:
					s = 4.0 * absf(phase - 0.5) - 1.0
			# short attack, linear release: no clicks
			var env := minf(1.0, i / (RATE * 0.004)) * (1.0 - k * 0.85)
			data.encode_s16(start + i * 2, int(clampf(s * env * volume, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
