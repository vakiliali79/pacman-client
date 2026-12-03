class_name DetRng
extends RefCounted
## Deterministic PRNG: xoshiro128** with splitmix32 seeding.
## Every operation stays below 2^63, so no signed overflow can occur.
## Never use the engine's randi()/randf() in simulation code.

const M32 := 0xFFFFFFFF

var s0: int
var s1: int
var s2: int
var s3: int


func _init(seed: int = 0) -> void:
	reseed(seed)


func reseed(seed: int) -> void:
	var x := seed & M32
	var y := (seed >> 32) & M32
	s0 = IntMath.mix32(x + 0x9E3779B9)
	s1 = IntMath.mix32(y ^ s0 ^ 0x632BE5AB)
	s2 = IntMath.mix32((x ^ 0x85EBCA6B) + 1 + s1)
	s3 = IntMath.mix32(y + 0xC2B2AE35 + s2)
	if (s0 | s1 | s2 | s3) == 0:
		s0 = 1


func next_u32() -> int:
	var result := IntMath.mul32(IntMath.rotl32(IntMath.mul32(s1, 5), 7), 9)
	var t := (s1 << 9) & M32
	s2 ^= s0
	s3 ^= s1
	s1 ^= s2
	s0 ^= s3
	s2 ^= t
	s3 = IntMath.rotl32(s3, 11)
	return result


## Uniform integer in [0, n). Unbiased (rejection sampling).
func range_n(n: int) -> int:
	assert(n > 0 and n <= 0x100000000)
	var threshold := (0x100000000 - n) % n
	while true:
		var r := next_u32()
		if r >= threshold:
			return r % n
	return 0


func get_state() -> PackedInt32Array:
	return PackedInt32Array([s0, s1, s2, s3])


func write_to(buf: StreamPeerBuffer) -> void:
	buf.put_u32(s0)
	buf.put_u32(s1)
	buf.put_u32(s2)
	buf.put_u32(s3)


func read_from(buf: StreamPeerBuffer) -> void:
	s0 = buf.get_u32()
	s1 = buf.get_u32()
	s2 = buf.get_u32()
	s3 = buf.get_u32()
