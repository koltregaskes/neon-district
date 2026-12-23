class_name DMath
## Deterministic maths for the simulation. Only + - * / sqrt floor are used, so results do not depend on
## the platform maths library. The simulation must never call sin, cos, atan2, pow, exp or the engine RNG
## directly (tests/lint enforces it).

const PI2 := 6.283185307179586
const HALF_PI := 1.5707963267948966

static func dsin(x: float) -> float:
	# reduce to [-PI, PI], fold to [-PI/2, PI/2], odd polynomial (error below 1e-8)
	x = x - floorf(x / PI2 + 0.5) * PI2
	if x > HALF_PI:
		x = PI - x
	elif x < -HALF_PI:
		x = -PI - x
	var x2 := x * x
	return x * (1.0 + x2 * (-0.16666666666666666 + x2 * (0.008333333333333333 + x2 * (-0.0001984126984126984 + x2 * (0.0000027557319223985893 + x2 * (-0.000000025052108385441720 + x2 * 0.00000000016059043836821613))))))

static func dcos(x: float) -> float:
	return dsin(x + HALF_PI)

static func datan2(y: float, x: float) -> float:
	# octant reduction plus a 9th order odd polynomial (error below 1e-5 rad)
	var ax := absf(x)
	var ay := absf(y)
	if ax + ay == 0.0:
		return 0.0
	var a := minf(ax, ay) / maxf(ax, ay)
	var s := a * a
	var r := ((((0.0208351 * s - 0.0851330) * s + 0.1801410) * s - 0.3302995) * s + 0.9998660) * a
	if ay > ax:
		r = HALF_PI - r
	if x < 0.0:
		r = PI - r
	if y < 0.0:
		r = -r
	return r

static func wrap_angle(a: float) -> float:
	return a - floorf(a / PI2 + 0.5) * PI2

## Move angle a towards b by at most step, along the short way round.
static func turn_towards(a: float, b: float, step: float) -> float:
	var d := wrap_angle(b - a)
	if d > step:
		d = step
	elif d < -step:
		d = -step
	return wrap_angle(a + d)

static func approach(v: float, target: float, step: float) -> float:
	if v < target:
		return minf(v + step, target)
	return maxf(v - step, target)
