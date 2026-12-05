class_name IntMath
## Overflow-free integer helpers.
##
## GDScript ints are C++ int64_t. Signed overflow is undefined behaviour in C++,
## so simulation code must never overflow. These helpers keep 32-bit unsigned
## arithmetic inside 49 bits.

const M32 := 0xFFFFFFFF


## (a * b) mod 2^32 for a, b in [0, 2^32).
static func mul32(a: int, b: int) -> int:
	return ((a * (b & 0xFFFF)) + (((a * (b >> 16)) & 0xFFFF) << 16)) & M32


static func rotl32(x: int, k: int) -> int:
	return ((x << k) | (x >> (32 - k))) & M32


## Euclidean modulo (result always in [0, m)).
static func pmod(a: int, m: int) -> int:
	var r := a % m
	return r + m if r < 0 else r


## 32-bit mix (splitmix32 finaliser). Deterministic on every platform.
static func mix32(x: int) -> int:
	var z := x & M32
	z = mul32(z ^ (z >> 16), 0x85EBCA6B)
	z = mul32(z ^ (z >> 13), 0xC2B2AE35)
	return z ^ (z >> 16)


## Combines a 64-bit seed with a stream id into a new 64-bit-safe seed
## (kept below 2^62 so it is safe to store and transmit as a signed int).
static func derive_seed(seed: int, stream: int) -> int:
	var lo := mix32((seed & M32) ^ mix32(stream & M32))
	var hi := mix32(((seed >> 32) & M32) ^ mix32((stream + 0x9E3779B9) & M32))
	return ((hi & 0x3FFFFFFF) << 32) | lo
