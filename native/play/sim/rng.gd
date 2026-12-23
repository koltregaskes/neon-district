class_name SimRng
extends RefCounted
## Seeded xorshift32. The only source of randomness the simulation may use.
var s: int = 1

func seed_with(v: int) -> void:
	s = (v * 2654435761 + 0x9E3779B9) & 0xFFFFFFFF
	if s == 0:
		s = 0x1234ABCD
	for i in 4:
		u32()

func u32() -> int:
	var x := s
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	s = x & 0xFFFFFFFF
	return s

## Uniform in [0, 1).
func f() -> float:
	return float(u32()) / 4294967296.0

## Uniform in [-1, 1).
func sf() -> float:
	return float(u32()) / 2147483648.0 - 1.0

func range_i(n: int) -> int:
	return u32() % n
