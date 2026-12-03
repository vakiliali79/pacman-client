extends TestCase
## Reference values computed independently in Python (arbitrary precision ints).


func test_mul32_matches_reference() -> void:
	check_eq(IntMath.mul32(0xFFFFFFFF, 0xFFFFFFFF), 1)
	check_eq(IntMath.mul32(0x9E3779B9, 0x85EBCA6B), 3238976083)
	check_eq(IntMath.mul32(123456789, 987654321), 4227814277)


func test_rng_matches_reference_vectors() -> void:
	var expected := {
		0: [3975304317, 337550632, 2414049414, 3364286929, 4239988704],
		1: [2539530135, 3515281243, 3394056631, 2936217023, 1111794197],
		123456789: [4243096392, 3466939103, 3280038537, 3636261376, 194606005],
		0x123456789ABC: [307702966, 4232084083, 3812217009, 946014740, 4264652245],
	}
	for seed: int in expected:
		var r := DetRng.new(seed)
		var got: Array = []
		for i in 5:
			got.append(r.next_u32())
		check_eq(got, expected[seed], "seed %d" % seed)


func test_rng_range_is_bounded_and_covers() -> void:
	var r := DetRng.new(42)
	var seen := {}
	for i in 5000:
		var v := r.range_n(7)
		check(v >= 0 and v < 7, "out of range %d" % v)
		seen[v] = true
	check_eq(seen.size(), 7)


func test_rng_state_roundtrip() -> void:
	var a := DetRng.new(99)
	a.next_u32()
	var buf := StreamPeerBuffer.new()
	a.write_to(buf)
	buf.seek(0)
	var b := DetRng.new(0)
	b.read_from(buf)
	check_eq(a.next_u32(), b.next_u32())


func test_dir_opposite() -> void:
	check_eq(Dir.opposite(Dir.UP), Dir.DOWN)
	check_eq(Dir.opposite(Dir.LEFT), Dir.RIGHT)
	check_eq(Dir.opposite(Dir.DOWN), Dir.UP)
	check_eq(Dir.opposite(Dir.RIGHT), Dir.LEFT)
	check_eq(Dir.opposite(Dir.NONE), Dir.NONE)


func test_pmod_negative() -> void:
	check_eq(IntMath.pmod(-1, 21), 20)
	check_eq(IntMath.pmod(21, 21), 0)
