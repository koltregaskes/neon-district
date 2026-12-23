extends RefCounted
## Pose solver for the fitter. Pure maths: no nodes and no engine state, so the same state sequence always
## gives the same poses and every numeric check can run headless.
##
## Conventions: metres, radians, Godot axes. Yaw 0 faces +Z and the actor's left is +X.
## Index 0 is the left limb, 1 the right. Output transforms are in world space, one per rigid part.
##
## Design rules that the checks rely on:
##  * A planted foot's transform is computed only from its plant record (position, yaw) and a roll angle
##    about a fixed contact point, so a planted foot cannot slide: there is no code path that moves it.
##  * The pelvis gives way to the planted feet (it drops or is drawn back) so leg IK always reaches.
##  * The weapon is placed first, exactly on the aim line; the hands are fixed to the weapon and the arms
##    are solved back to the shoulders, so both hands are always on the weapon.
##  * History is used only for smoothing, gait phase and foot locks. With no history the solver starts
##    from a stateless pose built from the state alone (_cold).

class Foot:
	var planted := true
	var p0 := Vector3.ZERO      # ankle position with the foot flat, where it is (or will be) planted
	var yaw := 0.0
	var u := 0.0                # swing progress 0..1
	var a := 0.5                # stance progress 0..1
	var lift_p := Vector3.ZERO
	var lift_yaw := 0.0
	var span := 0.0             # signed turn the swinging foot makes from lift to landing; it keeps its sense when the target moves
	var lift_pitch := 0.0
	var idle := false           # this swing is a corrective step, timed in seconds
	var T := 0.3
	var since := 0.0            # seconds since this foot last landed
	var t_rem := 0.0            # seconds until a swinging foot lands
	var s := 0.0                # how far along its path the swinging foot is, 0..1
	# solved this frame
	var ankle := Vector3.ZERO
	var pitch := 0.0
	var cyaw := 0.0
	var contact := Vector3.ZERO # world point that carries the weight (heel, toe or under the ankle)
	var clearance := 0.0        # lowest sole point above the ground
	var dash_rel := Vector3.ZERO # where the foot was, relative to the actor, when a dash began

const SIDE := ["l", "r"]
var R := {}
var g := {}
var bp := {}
var weapons := {}
var gd := {}                    # gait data: swing, stance and pelvis curves measured from captured motion
var route := "plan"             # "plan": foot planner shaped by the data; "clip": direct playback of a captured
                                # cycle; "keys": the same cycle reduced to eight key poses and splined
var ground := Callable()        # optional func(x, z) -> height; flat at the root height when unset

var hip_off: Array[Vector3] = []
var thigh: Array[Vector3] = []
var shin: Array[Vector3] = []
var heel: Array[Vector3] = []
var toe: Array[Vector3] = []
var sh_off: Array[Vector3] = []
var uarm: Array[Vector3] = []
var farm: Array[Vector3] = []
var grip_off: Array[Vector3] = []
var L1 := 0.0
var L2 := 0.0
var LA1 := 0.0
var LA2 := 0.0
var ankle_h := 0.0
var torso_off := Vector3.ZERO
var neck_off := Vector3.ZERO
var pack_off := Vector3.ZERO
var muzzle_off := Vector3.ZERO
var gripl_off := Vector3.ZERO
var lamp_off := Vector3.ZERO

# ---- history (smoothing, gait, foot locks)
var has_hist := false
var feet: Array[Foot] = [Foot.new(), Foot.new()]
var phase := 0.0
var moving := false
var idle_time := 0.0
var prev_pos := Vector3.ZERO
var prev_vel := Vector3.ZERO
var acc := Vector3.ZERO
var hips_yaw := 0.0
var dash_on := false
var turn_w := 0.0
var hy_prev := 0.0
var lean_s := Vector3.ZERO
var hips_yaw_v := 0.0
var torso_yaw := 0.0
var torso_yaw_v := 0.0
var head_yaw := 0.0
var head_yaw_v := 0.0
var head_pitch := 0.0
var head_pitch_v := 0.0
var base_y := 0.0
var base_y_v := 0.0
var rec := 0.0
var rec_v := 0.0
var recb := 0.0
var recb_v := 0.0
var drop := 0.0
var pull := Vector3.ZERO
var aim_wy := 0.0
var look_prev := 0.0
var aim_wp := 0.0

# ---- outputs
var xf := {}
var info := {}

func setup(rig: Dictionary, motion: Dictionary, gait_data: Dictionary = {}) -> void:
	gd = gait_data
	for k in rig["parts"]:
		R[k] = _v(rig["parts"][k]["pos"])
	var mk := {}
	for k in rig["markers"]:
		mk[k] = _v(rig["markers"][k]["pos"])
	var pt := {}
	for k in rig["points"]:
		pt[k] = _v(rig["points"][k])
	g = motion["gait"]
	bp = motion["body"]
	weapons = motion["weapons"]
	for s in SIDE:
		hip_off.append(R["leg_%s_upper" % s] - R["pelvis"])
		thigh.append(R["leg_%s_lower" % s] - R["leg_%s_upper" % s])
		shin.append(R["foot_%s" % s] - R["leg_%s_lower" % s])
		heel.append(pt["heel_" + s] - R["foot_" + s])
		toe.append(pt["toe_" + s] - R["foot_" + s])
		sh_off.append(R["arm_%s_upper" % s] - R["torso"])
		uarm.append(R["arm_%s_fore" % s] - R["arm_%s_upper" % s])
		farm.append(R["hand_" + s] - R["arm_%s_fore" % s])
		grip_off.append(pt["grip_" + s] - R["hand_" + s])
	L1 = thigh[0].length()
	L2 = shin[0].length()
	LA1 = uarm[0].length()
	LA2 = farm[0].length()
	ankle_h = R["foot_l"].y
	torso_off = R["torso"] - R["pelvis"]
	neck_off = R["head"] - R["torso"]
	pack_off = R["backpack"] - R["torso"]
	muzzle_off = mk["muzzle"] - R["weapon"]
	gripl_off = mk["grip_l"] - R["weapon"]
	lamp_off = mk["head_lamp"] - R["head"]

func reset() -> void:
	has_hist = false

# ------------------------------------------------------------------ small maths

static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func _sm(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

static func _sm5(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)

static func _wrap(a: float) -> float:
	return wrapf(a, -PI, PI)

static func _yawb(y: float) -> Basis:
	return Basis(Vector3.UP, y)

static func _h(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

## Critically damped spring towards a target (exact for any step).
static func _spring(x: float, v: float, target: float, omega: float, dt: float) -> Vector2:
	var d := x - target
	var t := (v + omega * d) * dt
	var e := exp(-omega * dt)
	return Vector2(target + (d + t) * e, (v - omega * t) * e)

func _gh(x: float, z: float, fallback: float) -> float:
	return ground.call(x, z) if ground.is_valid() else fallback

## Orthonormal frame with Y along dir and X as close as possible to axis.
static func _frame(dir: Vector3, axis: Vector3) -> Basis:
	var y := dir.normalized()
	var x := axis - y * axis.dot(y)
	if x.length_squared() < 1e-10:
		x = y.cross(Vector3.FORWARD)
		if x.length_squared() < 1e-10:
			x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y))

## Analytic two-bone IK. Returns the middle joint; pole is the direction the joint bends towards.
static func _ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var n := t - a
	var d := clampf(n.length(), absf(l1 - l2) + 1e-4, l1 + l2 - 1e-5)
	n = n.normalized()
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var p := pole - n * pole.dot(n)
	if p.length_squared() < 1e-10:
		p = n.cross(Vector3.RIGHT)
	p = p.normalized()
	return a + n * (l1 * ca) + p * (l1 * sqrt(maxf(0.0, 1.0 - ca * ca)))

# ------------------------------------------------------------------ gait

## Curve lookups: a clamped one over [0, 1] and a periodic one.
static func _cu(a: Array, x: float) -> float:
	var n := a.size() - 1
	var t := clampf(x, 0.0, 1.0) * n
	var i := mini(int(t), n - 1)
	return lerpf(a[i], a[i + 1], t - i)

static func _cp(a: Array, x: float) -> float:
	var n := a.size()
	var t := fposmod(x, 1.0) * n
	var i := int(t) % n
	return lerpf(a[i], a[(i + 1) % n], t - int(t))

## Periodic Catmull-Rom through k evenly spaced keys taken from the curve.
static func _ck(a: Array, x: float, k: int) -> float:
	var t := fposmod(x, 1.0) * k
	var i := int(t)
	var f := t - i
	var p0 := _cp(a, float(i - 1) / k)
	var p1 := _cp(a, float(i) / k)
	var p2 := _cp(a, float(i + 1) / k)
	var p3 := _cp(a, float(i + 2) / k)
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f * f * f)

func _wr(key: String, x: float, periodic: bool) -> float:
	var sh: Dictionary = gd["shapes"]
	var a: float = _cp(sh["walk"][key], x) if periodic else _cu(sh["walk"][key], x)
	if _rw <= 0.0:
		return a
	var b: float = _cp(sh["run"][key], x) if periodic else _cu(sh["run"][key], x)
	return lerpf(a, b, _rw)

var _cad := 1.5
var _duty := 0.62
var _stride_T := 1.0
var _mw := 0.0     # moving weight 0..1
var _rw := 0.0     # running weight 0..1
var _lim := 1.0    # how far a planted foot may travel under the body in the current direction
var _amp := 0.0    # how fully the foot rolls and lifts: small steps are flatter

func _gait(speed: float, vdir: Vector3, hyaw: float) -> void:
	_cad = float(g["cad0"]) + float(g["cad1"]) * speed
	_mw = _sm((speed - 0.12) / 0.7)
	_rw = _sm((speed - float(g["run_lo"])) / (float(g["run_hi"]) - float(g["run_lo"])))
	var dw := clampf(float(g["duty0"]) - float(g["duty1"]) * speed, float(g["duty_min"]), float(g["duty_max"]))
	var dr := clampf(float(g["duty_run0"]) - float(g["duty_run1"]) * speed, 0.18, 0.5)
	_duty = lerpf(dw, dr, _rw)
	# a leg can only sweep so far under the body in each direction; beyond that the cadence rises
	var l := _yawb(-hyaw) * vdir
	var lz: float = g["reach_fwd"] if l.z >= 0.0 else g["reach_back"]
	_lim = 1.0 / sqrt(pow(l.x / float(g["reach_side"]), 2.0) + pow(l.z / lz, 2.0) + 1e-9) if speed > 1e-4 else 1.0
	var travel := speed * _duty * 2.0 / _cad
	if travel > _lim:
		_cad *= travel / _lim
	_stride_T = 2.0 / _cad
	_amp = clampf(speed / float(g["full_step_speed"]), 0.0, 1.0)

func _width(vdir: Vector3, hyaw: float) -> float:
	var l := _yawb(-hyaw) * vdir
	return lerpf(float(g["width"]), float(g["width_side"]), absf(l.x) * _mw)

func _stance_pitch(a: float, fz: float) -> float:
	var sh: Dictionary = gd["shapes"]
	var p := maxf(fz, 0.0) * _wr("st_p", a, false) + maxf(-fz, 0.0) * float(g["back_roll"]) * _cu(sh["back"]["st_p"], a)
	return deg_to_rad(p) * _amp

func _foot_ankle(i: int, p0: Vector3, yaw: float, pitch: float) -> Vector3:
	if absf(pitch) < 1e-6:
		return p0
	var by := _yawb(yaw)
	var c: Vector3 = heel[i] if pitch < 0.0 else toe[i]
	return p0 + by * c - by * (Basis(Vector3.RIGHT, pitch) * c)

func _home(i: int, pos: Vector3, hyaw: float, width: float) -> Vector3:
	var sx := 1.0 if i == 0 else -1.0
	var p := pos + _yawb(hyaw) * Vector3(sx * width, 0.0, sx * float(g["stance_stagger"]) * (1.0 - _mw))
	return Vector3(p.x, _gh(p.x, p.z, pos.y) + ankle_h, p.z)

func _lift(f: Foot, idle: bool, T: float) -> void:
	f.planted = false
	f.u = 0.0
	f.s = 0.0
	f.lift_p = f.ankle
	f.lift_yaw = f.cyaw
	f.span = _wrap(f.yaw - f.cyaw)
	f.lift_pitch = f.pitch
	f.idle = idle
	f.T = T

func _land(f: Foot, p0: Vector3, yaw: float) -> void:
	f.planted = true
	f.p0 = p0
	f.yaw = yaw
	f.a = 0.0
	f.u = 0.0
	f.idle = false
	f.since = 0.0

## Stateless start: where the feet would be if the actor had always been moving like this.
func _cold(pos: Vector3, vh: Vector3, speed: float, hyaw: float) -> void:
	var vdir := vh / speed if speed > 1e-4 else Vector3.ZERO
	_gait(speed, vdir, hyaw)
	moving = speed > float(g["v_min"])
	idle_time = 10.0
	turn_w = 0.0
	hy_prev = hyaw
	var w := _width(vdir, hyaw)
	for i in 2:
		var f := feet[i]
		f.since = 1.0
		f.idle = false
		var home := _home(i, pos, hyaw, w)
		var sx := 1.0 if i == 0 else -1.0
		var yaw := hyaw + sx * deg_to_rad(float(g["toe_flare"])) * (1.0 - _mw)
		if not moving:
			_land(f, home, yaw)
			f.a = 0.5
			continue
		var ph := fposmod(Vector3(pos.x, 0, pos.z).dot(vdir) / (speed * _stride_T) + 0.5 * i, 1.0)
		if i == 0:
			phase = ph
		var Tst := _duty * _stride_T
		var Tsw := _stride_T - Tst
		var fz := vdir.dot(_yawb(yaw) * Vector3.BACK)
		if ph < _duty:
			var a := ph / _duty
			_land(f, home + vh * Tst * (0.5 - a) - vdir * (float(g["run_trail"]) * _rw), yaw)
			f.a = a
		else:
			var u := (ph - _duty) / (1.0 - _duty)
			f.planted = false
			f.u = u
			f.s = u
			f.T = Tsw
			f.t_rem = (1.0 - u) * Tsw
			f.yaw = yaw
			var trail := vdir * (float(g["run_trail"]) * _rw)
			var land := _home(i, pos + vh * f.t_rem, hyaw, w) + vh * (Tst * 0.5) - trail
			f.p0 = Vector3(land.x, _gh(land.x, land.z, pos.y) + ankle_h, land.z)
			var lp := home - vh * (u * Tsw) - vh * Tst * 0.5 - trail
			f.lift_pitch = _stance_pitch(1.0, fz)
			f.lift_p = _foot_ankle(i, lp, yaw, f.lift_pitch)
			f.lift_yaw = yaw
			f.span = 0.0

## Where a foot is in its own cycle: stance takes [0, duty), swing takes [duty, 1).
func _cyc(f: Foot) -> float:
	return f.a * _duty if f.planted else _duty + clampf(f.u, 0.0, 1.0) * (1.0 - _duty)

func _step_feet(pos: Vector3, vh: Vector3, speed: float, hyaw_t: float, dt: float) -> void:
	var vdir := vh / speed if speed > 1e-4 else Vector3.ZERO
	_gait(speed, vdir, hyaw_t)
	var vmin: float = g["v_min"]
	var was := moving
	moving = speed > (vmin * 0.6 if moving else vmin)
	var w := _width(vdir, hyaw_t)
	var Tst := _duty * _stride_T
	var Tsw := _stride_T - Tst
	var flare := deg_to_rad(float(g["toe_flare"])) * (1.0 - _mw)
	# a fast turn on the spot is taken in quicker steps, so neither foot is left far behind the hips
	var tr_raw := clampf(_wrap(hyaw_t - hy_prev) / maxf(dt, 1e-4), -30.0, 30.0)
	turn_w = lerpf(turn_w, tr_raw, 1.0 - exp(-20.0 * dt))
	hy_prev = hyaw_t
	var quick := clampf(absf(turn_w) / 7.0, 0.0, 1.0) * (0.0 if moving else 1.0)
	var step_T := lerpf(float(g["idle_step_T"]), 0.17, quick)
	if moving and not was:
		# start: the trailing foot goes first, the other is set half a cycle behind it
		var first := 0 if (feet[0].p0 - pos).dot(vdir) < (feet[1].p0 - pos).dot(vdir) else 1
		if not feet[first].planted:
			first = 1 - first
		var ff := feet[first]
		var fo := feet[1 - first]
		if ff.planted and fo.planted:
			ff.a = 1.0
			fo.a = clampf((_duty - 0.5) / _duty, 0.0, 0.9)
		elif ff.planted:
			ff.a = clampf(fposmod(_cyc(fo) - 0.5, 1.0) / _duty, 0.0, 0.95)
	if not moving and was:
		for f in feet:
			if not f.planted and not f.idle:
				f.idle = true
				f.T = maxf(0.1, (1.0 - f.u) * Tsw) / maxf(1.0 - f.u, 0.05)
		idle_time = 0.0
	if moving:
		idle_time = 0.0
	else:
		idle_time += dt
	# each foot runs its own clock; the two are drawn towards opposite phase, so timing changes never jump
	var e := wrapf(_cyc(feet[1]) - _cyc(feet[0]) - 0.5, -0.5, 0.5)
	for i in 2:
		var f := feet[i]
		var o := feet[1 - i]
		var sx := 1.0 if i == 0 else -1.0
		var rate := clampf(1.0 + (e if i == 0 else -e) * 2.0, 0.6, 1.6)
		if o.idle or f.idle:
			rate = 1.0
		f.since += dt
		if f.planted:
			if moving:
				f.a += dt / Tst * rate
				if f.a >= 1.0:
					f.a = 1.0
					if (o.planted or _duty < 0.5) and f.since > 0.06:
						_lift(f, false, Tsw)
			else:
				f.a = 0.5
		if not f.planted:
			var t_rem := 0.0
			if f.idle:
				f.u += dt / f.T
				t_rem = (1.0 - f.u) * f.T
			else:
				# the swing keeps the tempo it set off with and only drifts towards the current one
				f.T = lerpf(f.T, Tsw, 1.0 - exp(-5.0 * dt))
				f.u += dt / f.T * rate
				t_rem = (1.0 - f.u) * f.T
			f.t_rem = maxf(t_rem, 0.0)
			var yaw_t := hyaw_t + sx * flare
			var home := _home(i, pos + vh * maxf(t_rem, 0.0), hyaw_t, w)
			var half := vh * (Tst * 0.5) * _mw
			if half.length() > _lim * 0.5:
				half = half.normalized() * _lim * 0.5
			# a runner's foot lands only a little ahead of the hip and leaves well behind it
			var tgt := home + half - vdir * (float(g["run_trail"]) * _rw)
			tgt.y = _gh(tgt.x, tgt.z, pos.y) + ankle_h
			if f.u >= 1.0:
				_land(f, f.p0, f.yaw)      # it lands where it was heading, not on a new target
			elif f.s < 0.8:
				# retarget without moving the foot: the start of the path shifts so the foot stays where it is
				var dl := _h(tgt - f.p0)
				f.lift_p -= dl * (f.s / (1.0 - f.s))
				f.p0 = tgt
				f.span += _wrap(yaw_t - f.yaw)
				f.yaw = yaw_t
	phase = _cyc(feet[0])
	if not moving and feet[0].planted and feet[1].planted:
		# corrective steps: square the stance up, one foot at a time
		var worst := -1
		var worst_e := 0.0
		var thr: float = g["settle_err"] if idle_time > float(g["settle_after"]) else g["idle_err"]
		for i in 2:
			var f := feet[i]
			var sx := 1.0 if i == 0 else -1.0
			var home := _home(i, pos, hyaw_t, w)
			var er := _h(f.p0 - home).length() / thr
			er = maxf(er, absf(_wrap(f.yaw - hyaw_t - sx * flare)) / deg_to_rad(float(g["idle_yaw_err"])))
			if er > 1.0 and er > worst_e:
				worst = i
				worst_e = er
		# the foot that is further out goes next; it waits for the other to settle rather than letting the
		# nearer foot step twice in a row
		if worst >= 0 and feet[1 - worst].since > lerpf(0.12, 0.04, quick):
			_lift(feet[worst], true, step_T)

func _pose_foot(i: int, f: Foot, vdir: Vector3, base: float) -> void:
	if f.planted:
		var fz := vdir.dot(_yawb(f.yaw) * Vector3.BACK)
		f.pitch = _stance_pitch(f.a, fz)
		f.cyaw = f.yaw
		f.ankle = _foot_ankle(i, f.p0, f.yaw, f.pitch)
	else:
		var u := clampf(f.u, 0.0, 1.0)
		var fz := vdir.dot(_yawb(f.yaw) * Vector3.BACK)
		var end_pitch := _stance_pitch(0.0, fz)
		var end := _foot_ankle(i, f.p0, f.yaw, end_pitch)
		var dist := _h(end - f.lift_p).length()
		if f.idle:
			var s := _sm5(u)
			f.s = s
			var H: float = 0.03 + 0.1 * minf(dist, 0.5)
			f.ankle = f.lift_p.lerp(end, s) + Vector3.UP * (H * sin(PI * pow(u, 0.9)))
			f.cyaw = f.lift_yaw + f.span * s
			f.pitch = lerpf(f.lift_pitch, end_pitch, _sm(u * 1.25))
		else:
			# the arc of the swing comes from captured motion: forward walk and run, backward and sideways
			var sh: Dictionary = gd["shapes"]
			var wf := maxf(fz, 0.0) * maxf(fz, 0.0)
			var wb := maxf(-fz, 0.0) * maxf(-fz, 0.0)
			var ws := maxf(1.0 - wf - wb, 0.0)
			var side_s := _sm5(u)
			var s: float = wf * _wr("sw_s", u, false) + wb * _cu(sh["back"]["sw_s"], u) + ws * side_s
			var hh: float = wf * _wr("sw_h", u, false) + wb * (_cu(sh["back"]["sw_h"], u) + float(g["back_lift"]) * (0.4 + _rw) * sin(PI * u)) + ws * float(g["side_lift"]) * sin(PI * pow(u, 0.85))
			var pp: float = wf * _wr("sw_p", u, false) + wb * float(g["back_roll"]) * _cu(sh["back"]["sw_p"], u)
			# the foot leaves and meets the ground with no speed over it, whatever the captured arc does at its ends
			s = lerpf(s, 1.0, _sm((u - 0.76) / 0.24)) * _sm(u / 0.06)
			f.s = clampf(s, 0.0, 1.0)
			var amp_h := lerpf(clampf(dist / float(g["full_step_len"]), 0.25, 1.0), 1.0, _rw)
			f.ankle = f.lift_p.lerp(end, s) + Vector3.UP * ((L1 + L2) * hh * amp_h * float(g["swing_h"]) + 0.012 * sin(PI * u))
			f.cyaw = f.lift_yaw + f.span * side_s
			var p_t := deg_to_rad(pp) * _amp
			var p0 := _stance_pitch(1.0, fz)
			f.pitch = p_t + (f.lift_pitch - p0) * (1.0 - _sm(u * 3.0))
	# never through the ground
	var b := _yawb(f.cyaw) * Basis(Vector3.RIGHT, f.pitch)
	var hw := f.ankle + b * heel[i]
	var tw := f.ankle + b * toe[i]
	var gy := _gh(f.ankle.x, f.ankle.z, base)
	var low := minf(hw.y, tw.y) - gy
	if not f.planted:
		# a swinging foot keeps clear of the ground except at the very start and end, so a toe never drags
		var need := (0.012 if f.idle else 0.03) * minf(_sm(f.u / 0.12), _sm((1.0 - f.u) / 0.1))
		if low < need:
			f.ankle.y += need - low
			low = need
	f.clearance = low
	if f.pitch < -1e-4:
		f.contact = f.ankle + b * heel[i]
	elif f.pitch > 1e-4:
		f.contact = f.ankle + b * toe[i]
	else:
		f.contact = f.ankle - Vector3.UP * ankle_h

## Comparison routes: a captured cycle played straight onto the legs (ankles relative to the hip joints,
## pelvis from the clip), either sample by sample or through eight splined key poses.
func _clip(pos: Vector3, vdir: Vector3, speed: float, Bh: Basis) -> Dictionary:
	var c: Dictionary = gd["cycles"]["run" if speed > 2.4 else "walk"]
	var legL := L1 + L2
	var ph := fposmod(Vector3(pos.x, 0, pos.z).dot(vdir) / (float(c["stride"]) * legL), 1.0)
	var keys := route == "keys"
	var q := func(a: Array) -> float: return _ck(a, ph, 8) if keys else _cp(a, ph)
	var yaw := deg_to_rad(q.call(c["pel_yaw"]))
	var roll := deg_to_rad(q.call(c["pel_roll"]))
	var Bp := Bh * _yawb(yaw) * Basis(Vector3.RIGHT, deg_to_rad(q.call(c["pel_pitch"]))) * Basis(Vector3.BACK, roll)
	var hip_y: float = pos.y + ankle_h + legL * q.call(c["pel_h"])
	var pel := Vector3(pos.x, hip_y + R["pelvis"].y - R["leg_l_upper"].y, pos.z) + Bh * Vector3(q.call(c["pel_x"]), 0, q.call(c["pel_z"])) * legL
	for i in 2:
		var f := feet[i]
		var k: String = SIDE[i]
		var a: Array = c["ank_" + k]
		var hip := pel + Bp * hip_off[i]
		f.ankle = hip + Bh * Vector3(q.call(a[0]), q.call(a[1]), q.call(a[2])) * legL
		f.pitch = deg_to_rad(q.call(c["pitch_" + k]))
		f.cyaw = atan2(Bh.z.x, Bh.z.z) + deg_to_rad(q.call(c["yaw_" + k])) * 0.5
		f.planted = int(c["contact_" + k][int(ph * int(c["n"])) % int(c["n"])]) == 1
		var b := _yawb(f.cyaw) * Basis(Vector3.RIGHT, f.pitch)
		var low := minf((f.ankle + b * heel[i]).y, (f.ankle + b * toe[i]).y) - pos.y
		if low < 0.0:
			f.ankle.y -= low
			low = 0.0
		f.clearance = low
		f.contact = f.ankle + b * (toe[i] if f.pitch > 0.0 else heel[i])
		f.p0 = f.ankle
		f.yaw = f.cyaw
	phase = ph
	return {"pel": pel, "Bp": Bp, "yaw": yaw, "roll": roll}

# ------------------------------------------------------------------ main

func _hip_offset(th: float) -> float:
	var a := absf(th)
	var s := signf(th)
	var q := PI / 4.0
	if a <= q:
		return th
	if a <= 3.0 * q:
		return s * (2.0 * q - a)
	return s * (a - PI)

func solve(st: Dictionary, events: Array, dt: float) -> void:
	var pos: Vector3 = st["pos"]
	var vel: Vector3 = st.get("vel", Vector3.ZERO)
	var facing: float = st.get("facing", 0.0)
	var aim: Vector3 = st.get("aim", pos + _yawb(facing) * Vector3(0, 1.2, 10))
	var aw: float = clampf(st.get("aim_weight", 0.0), 0.0, 1.0)
	var time: float = st.get("time", 0.0)
	var wname: String = String(st.get("weapon", "driver"))
	var wp: Dictionary = weapons.get(wname, weapons["driver"])
	var vh := _h(vel)
	var speed := vh.length()
	var vdir := vh / speed if speed > 1e-4 else Vector3.ZERO
	var cold := not has_hist or dt <= 0.0 or (pos - prev_pos).length() > maxf(1.0, speed * dt * 4.0 + 0.5)
	if cold:
		dt = 0.0

	# ---- where the hips point: along the travel when that is near the aim, square to the aim when strafing,
	# backwards-facing when backpedalling; never further from the aim than the spine can twist
	var aim_yaw := facing
	var ah := _h(aim - pos)
	# a target at the actor's feet gives no direction to aim in: inside aim_near the aim eases round to the facing
	var aim_near: float = bp["aim_near"]
	var aim_ok := ah.length() >= aim_near
	if not aim_ok:
		var fd := _yawb(facing) * Vector3.BACK
		var kn := _sm((ah.length() - 0.3) / (aim_near - 0.3))
		var dir := fd.lerp(ah.normalized(), kn) if ah.length() > 1e-4 else fd
		dir = fd if dir.length() < 1e-3 else dir.normalized()
		aim = Vector3(pos.x, lerpf(pos.y + 1.2, aim.y, kn), pos.z) + dir * aim_near
		ah = _h(aim - pos)
	if ah.length() > 0.3:
		aim_yaw = atan2(ah.x, ah.z)
	var look_yaw := facing + _wrap(aim_yaw - facing) * aw
	if not cold:
		# the body turns to a new aim at a finite rate, like the weapon, so a target that jumps cannot snap the spine
		var ls := deg_to_rad(float(bp["aim_slew"])) * dt
		look_yaw = look_prev + clampf(_wrap(look_yaw - look_prev), -ls, ls)
	look_prev = look_yaw
	_mw = _sm((speed - 0.12) / 0.7)
	var hyaw_t := facing
	if speed > 0.05:
		hyaw_t = facing + _hip_offset(_wrap(atan2(vdir.x, vdir.z) - facing)) * _mw
	var tw_max := deg_to_rad(float(bp["twist_max"]))
	var hip_max := deg_to_rad(float(bp["hips_max"]))
	hyaw_t = look_yaw - clampf(_wrap(look_yaw - hyaw_t), -hip_max, hip_max)
	if cold:
		hips_yaw = hyaw_t
		hips_yaw_v = 0.0
	else:
		var r := _spring(_wrap(hips_yaw - hyaw_t), hips_yaw_v, 0.0, float(bp["hips_omega"]), dt)
		hips_yaw = hyaw_t + r.x
		hips_yaw_v = r.y
	hips_yaw = look_yaw - clampf(_wrap(look_yaw - hips_yaw), -hip_max, hip_max)

	# ---- acceleration (for lean)
	if cold:
		acc = Vector3.ZERO
	else:
		var raw := (vh - _h(prev_vel)) / dt
		if raw.length() > 30.0:
			raw = raw.normalized() * 30.0
		acc = acc.lerp(raw, 1.0 - exp(-8.0 * dt))

	# ---- feet
	var use_clip := route != "plan" and speed > 0.8
	if cold:
		_cold(pos, vh, speed, hyaw_t)
		base_y = pos.y
		base_y_v = 0.0
		rec = 0.0; rec_v = 0.0; recb = 0.0; recb_v = 0.0
		drop = 0.0
	# a dash covers ground far faster than legs can step: both feet leave the ground and travel with the body,
	# one leading and one trailing, and come down as the dash ends
	var dash := String(st.get("action", "idle")) == "dodge" and String(st.get("action_phase", "")) == "active" and speed > 6.0
	var dash_t: float = clampf(st.get("action_t", 0.0), 0.0, 1.0)
	if dash:
		var dw := _width(vdir, hyaw_t)
		var lead := 0 if vdir.dot(_yawb(hyaw_t) * Vector3.RIGHT) >= -0.01 else 1
		for i in 2:
			var f: Foot = feet[i]
			var sx := 1.0 if i == 0 else -1.0
			var pose := _yawb(hyaw_t) * Vector3(sx * dw, 0.0, 0.0) + vdir * (0.2 if i == lead else -0.24)
			if cold:
				f.dash_rel = pose
				f.cyaw = hyaw_t
			elif not dash_on:
				f.dash_rel = _h(f.ankle - prev_pos)
			var rel := f.dash_rel.lerp(pose, _sm(dash_t / 0.4))
			var gp := pos + rel
			_land(f, Vector3(gp.x, _gh(gp.x, gp.z, pos.y) + ankle_h, gp.z), f.cyaw)
			f.a = 0.5
		dash_on = true
	else:
		dash_on = false
		if not cold and not use_clip:
			_step_feet(pos, vh, speed, hyaw_t, dt)
	if not use_clip:
		for i in 2:
			_pose_foot(i, feet[i], vdir, pos.y)
	if dash:
		for f in feet:
			f.ankle.y += 0.014 + 0.07 * sin(PI * dash_t)

	# ---- pelvis
	var by_t := 0.0
	for f in feet:
		by_t += (f.p0.y - ankle_h) * 0.5
	if cold:
		base_y = by_t
	else:
		var rb := _spring(base_y, base_y_v, by_t, 14.0, dt)
		base_y = rb.x
		base_y_v = rb.y
	var legL := L1 + L2
	var psi := fposmod(phase * 2.0, 1.0)
	# ---- actions: posed from action, phase and action_t alone (the simulation owns the clock)
	var act := String(st.get("action", "idle"))
	var aph := String(st.get("action_phase", "active"))
	var at: float = clampf(st.get("action_t", 0.0), 0.0, 1.0)
	var act_drop := 0.0
	var act_pitch := 0.0
	match act:
		"spawn":
			var e := 1.0 - _sm(at)
			act_drop = 0.3 * e
			act_pitch = 0.55 * e
			aw *= _sm((at - 0.5) / 0.5)
		"shutdown":
			var e2 := _sm(at / 0.7) if aph != "done" else 1.0
			act_drop = 0.34 * e2
			act_pitch = 0.62 * e2
			aw *= 1.0 - _sm(at / 0.35) if aph != "done" else 0.0
		"dodge":
			# a dash: sink on the wind-up, stay low and driven through the travel, rise on the recovery
			var d := 0.0
			match aph:
				"windup": d = 0.5 * _sm(at)
				"active": d = 0.5 + 0.5 * sin(PI * minf(at * 1.6, 1.0) * 0.5)
				_: d = 1.0 - _sm(at) * 0.7
			act_drop = 0.13 * d
			act_pitch = 0.16 * d
		"stagger":
			var k := sin(PI * sqrt(at)) * (1.0 - at * 0.4)
			act_drop = 0.07 * k
			act_pitch = -0.2 * k
	# hip height above the ankle, pelvis sway, roll and yaw all follow the captured curves for the gait
	var hip_h := lerpf(legL - float(g["crouch_idle"]), legL * (_wr("pel_h", psi, true) * float(g["pel_h_scale"]) + float(g["pel_h_off"])), _mw) - act_drop
	var sway := _mw * legL * _wr("pel_sway", phase, true)
	var roll_g := _mw * deg_to_rad(_wr("pel_roll", phase, true)) * float(g["pel_roll_scale"])
	var fwd_frac := vdir.dot(_yawb(hips_yaw) * Vector3.BACK)
	var yaw_osc := _mw * deg_to_rad(_wr("pel_yaw", phase, true)) * fwd_frac * float(g["pel_yaw_scale"])
	# breathing and a slow weight shift when standing
	var breath := sin(time * TAU * 0.27)
	var shift := sin(time * TAU * 0.07 + 1.3) * (1.0 - _mw)
	sway += 0.012 * shift
	var lean_w := vh * deg_to_rad(float(g["lean_v"])) + acc * deg_to_rad(float(g["lean_a"]))
	var lmax := deg_to_rad(float(g["lean_max"]))
	if lean_w.length() > lmax:
		lean_w = lean_w.normalized() * lmax
	# the lean builds over a few frames, never in one (a dash starts at full speed in a single tick)
	lean_s = lean_w if cold else lean_s.lerp(lean_w, 1.0 - exp(-14.0 * dt))
	lean_w = lean_s
	var lp := _yawb(-hips_yaw) * lean_w
	var Bh := _yawb(hips_yaw)
	var Bp := _yawb(hips_yaw + yaw_osc) * Basis(Vector3.RIGHT, lp.z * 0.35) * Basis(Vector3.BACK, roll_g - lp.x * 0.35 + 0.012 * shift)
	var pel := Vector3(pos.x, base_y + ankle_h + hip_h + R["pelvis"].y - R["leg_l_upper"].y, pos.z) + Bh * Vector3(sway, 0, 0)
	if use_clip:
		var cr: Dictionary = _clip(pos, vdir, speed, Bh)
		pel = cr["pel"]
		Bp = cr["Bp"]
		yaw_osc = cr["yaw"]
		roll_g = cr["roll"]
	# the pelvis rides the planted feet: it gives way so that every planted leg can reach
	var leg_max := (L1 + L2) * 0.985    # never the last 1.5 per cent of reach: the knee would snap straight
	# the pelvis may be drawn towards a foot that is planted too far away; it is let back gently, never snapped
	pull = Vector3.ZERO if cold else pull.move_toward(Vector3.ZERO, 0.6 * dt) * exp(-5.0 * dt)
	pel += pull
	var want_drop := 0.0
	for i in (0 if use_clip else 2):
		var f := feet[i]
		var hip := pel + Bp * hip_off[i]
		# a foot about to land counts too, so the body starts to sink before the leg has to reach
		var k := 1.0 if f.planted else _sm((f.u - 0.45) / 0.55)
		# the landing point is judged against where the hip will be when the foot comes down
		var tgt := f.ankle if f.planted else f.p0 - vh * f.t_rem
		var d := tgt - hip
		if k > 0.0 and d.length() > leg_max:
			var dh2 := d.x * d.x + d.z * d.z
			var room := leg_max * leg_max - dh2
			var floor_h := 0.45
			if room < floor_h * floor_h:
				if f.planted:
					var dh := sqrt(dh2)
					var dp := Vector3(d.x, 0, d.z) / dh * (dh - sqrt(leg_max * leg_max - floor_h * floor_h))
					pel += dp
					pull += dp
					if moving and feet[1 - i].planted:
						f.a = 1.0      # too far behind to stand on: lift it
				room = floor_h * floor_h
			want_drop = maxf(want_drop, ((hip.y - tgt.y) - sqrt(room)) * k)
	# sink at once when a leg needs it, rise again gently
	drop = want_drop if cold else maxf(want_drop, drop - 0.9 * dt - (drop - want_drop) * minf(1.0, 6.0 * dt))
	pel.y -= drop
	for i in 2:
		var f := feet[i]
		if not f.planted:
			var hip := pel + Bp * hip_off[i]
			var d := f.ankle - hip
			if d.length() > leg_max:
				f.ankle = hip + d.normalized() * leg_max

	# ---- recoil
	for e in events:
		if String(e.get("type", "")) == "fire":
			var rc: Dictionary = wp["recoil"]
			rec_v += float(rc["kick"]) * sqrt(float(rc["k"])) * 2.0
			recb_v += sqrt(float(rc["body_k"])) * 2.0
	if dt > 0.0:
		var rc: Dictionary = wp["recoil"]
		var n := 2
		for _i in n:
			var h := dt / n
			rec_v += (-float(rc["k"]) * rec - float(rc["c"]) * rec_v) * h
			rec += rec_v * h
			recb_v += (-float(rc["body_k"]) * recb - float(rc["body_c"]) * recb_v) * h
			recb += recb_v * h
	var rcd: Dictionary = wp["recoil"]
	var rec_n := rec / float(rcd["kick"])

	# ---- torso
	var torso_p := pel + Bp * torso_off
	var ty_t := look_yaw + deg_to_rad(float(wp["torso_yaw"])) * aw
	var pel_yaw := hips_yaw + yaw_osc
	ty_t = pel_yaw + clampf(_wrap(ty_t - pel_yaw), -tw_max, tw_max)
	if cold:
		torso_yaw = ty_t
		torso_yaw_v = 0.0
	else:
		var r2 := _spring(_wrap(torso_yaw - ty_t), torso_yaw_v, 0.0, float(bp["torso_omega"]), dt)
		torso_yaw = ty_t + r2.x
		torso_yaw_v = r2.y
	# the upper body is what aims the weapon: it may lag the aim only a little, or the arms could not follow
	var band := deg_to_rad(lerpf(40.0, float(bp["torso_band"]), aw))
	torso_yaw = ty_t + clampf(_wrap(torso_yaw - ty_t), -band, band)
	torso_yaw = pel_yaw + clampf(_wrap(torso_yaw - pel_yaw), -tw_max, tw_max)
	var ty := torso_yaw - yaw_osc * 0.6 * (1.0 - 0.6 * aw) + deg_to_rad(float(rcd["twist"])) * -recb
	var chest := torso_p + Vector3.UP * float(bp["aim_origin_y"])
	var ad := aim - chest
	var aim_pitch := clampf(atan2(ad.y, maxf(_h(ad).length(), 0.3)), -deg_to_rad(float(bp["aim_pitch_max"])), deg_to_rad(float(bp["aim_pitch_max"])))
	var lt := _yawb(-ty) * lean_w
	var t_pitch := act_pitch + lt.z - aim_pitch * float(bp["torso_pitch_share"]) * aw - deg_to_rad(float(rcd["pitch"])) * recb + 0.006 * breath
	var Bt := _yawb(ty) * Basis(Vector3.RIGHT, t_pitch) * Basis(Vector3.BACK, -lt.x - roll_g * 0.5)
	var sh: Array[Vector3] = [torso_p + Bt * sh_off[0], torso_p + Bt * sh_off[1]]
	var C := torso_p + Bt * Vector3(0, float(bp["aim_origin_y"]), 0)

	# ---- weapon: exactly on the aim line, pivoting about the rear grip; then the hands, fixed to the weapon.
	# If an arm cannot reach, the whole weapon is drawn in towards that shoulder and the aim is solved again.
	var grip_a := _v(wp["grip"])
	var pmax := deg_to_rad(float(bp["aim_pitch_max"]))
	var arm_max := (LA1 + LA2) * 0.985
	var adj := Vector3.ZERO
	var wy := aim_yaw
	var wpitch := 0.0
	var Pg := C
	var Bw_r := Basis.IDENTITY
	var hr := Basis.IDENTITY
	var hl := Basis.IDENTITY
	var wr := C
	var wl := C
	var in_limits := true
	var slewed := false
	for _it in 4:
		for _k in 4:
			Pg = C + _yawb(wy) * grip_a + adj
			var Bw0 := _yawb(wy) * Basis(Vector3.RIGHT, -wpitch)
			var bore := Pg + Bw0 * Vector3(muzzle_off.x, muzzle_off.y, 0.0)
			var d := aim - bore
			wy = atan2(d.x, d.z)
			wpitch = atan2(d.y, maxf(_h(d).length(), 1e-3))
		if not cold:
			# the weapon cannot swing faster than aim_slew, so a target that jumps is followed over a few frames
			var ms := deg_to_rad(float(bp["aim_slew"])) * dt
			var cy := aim_wy + clampf(_wrap(wy - aim_wy), -ms, ms)
			var cp := aim_wp + clampf(wpitch - aim_wp, -ms, ms)
			slewed = absf(_wrap(cy - wy)) > 1e-5 or absf(cp - wpitch) > 1e-5
			wy = cy
			wpitch = cp
		in_limits = absf(wpitch) <= pmax and aim_ok and not slewed
		wpitch = clampf(wpitch, -pmax, pmax)
		var Bw := _yawb(wy) * Basis(Vector3.RIGHT, -wpitch)
		if aw < 1.0:
			var Br := _yawb(ty + deg_to_rad(float(wp["ready_yaw"]))) * Basis(Vector3.RIGHT, -deg_to_rad(float(wp["ready_pitch"])))
			var Pr := C + _yawb(ty) * _v(wp["ready_grip"]) + adj
			var k := _sm(aw)
			Bw = Basis(Br.get_rotation_quaternion().slerp(Bw.get_rotation_quaternion(), k))
			Pg = Pr.lerp(Pg, k)
		# recoil: straight back along the bore, a small rise about the rear grip
		Bw_r = Bw * Basis(Vector3.RIGHT, -deg_to_rad(float(rcd["rise"])) * rec_n)
		Pg -= Bw.z * rec
		hr = Bw_r * Basis(Vector3.RIGHT, -PI * 0.5 + deg_to_rad(float(wp["grip_rake"])))
		wr = Pg - hr * grip_off[1]
		var Pl := Pg + Bw_r * gripl_off
		# the left hand turns about the carry handle so the wrist points back up the arm
		var dl := Bw_r.inverse() * (sh[0] - Pl)
		var roll_l := clampf(atan2(-dl.x, dl.y), deg_to_rad(-85.0), deg_to_rad(-5.0))
		hl = Bw_r * Basis(Vector3.BACK, roll_l)
		wl = Pl - hl * grip_off[0]
		var over_r := maxf((wr - sh[1]).length() - arm_max, 0.0)
		var over_l := maxf((wl - sh[0]).length() - arm_max, 0.0)
		info["reach_over"] = over_r + over_l
		if over_r + over_l < 1e-5:
			break
		adj -= (wr - sh[1]).normalized() * over_r + (wl - sh[0]).normalized() * over_l
	var muzzle := Pg + Bw_r * muzzle_off
	aim_wy = wy
	aim_wp = wpitch

	# ---- head: leads the turn, looks where the weapon points
	var hy_t := ty + clampf(_wrap(look_yaw - ty), -deg_to_rad(float(bp["head_yaw_max"])), deg_to_rad(float(bp["head_yaw_max"])))
	var hp_t := aim_pitch * 0.7 * aw
	if cold:
		head_yaw = hy_t; head_yaw_v = 0.0; head_pitch = hp_t; head_pitch_v = 0.0
	else:
		var r3 := _spring(_wrap(head_yaw - hy_t), head_yaw_v, 0.0, float(bp["head_omega"]), dt)
		head_yaw = hy_t + r3.x
		head_yaw_v = r3.y
		var r4 := _spring(head_pitch, head_pitch_v, hp_t, float(bp["head_omega"]), dt)
		head_pitch = r4.x
		head_pitch_v = r4.y
	head_yaw = ty + clampf(_wrap(head_yaw - ty), -deg_to_rad(float(bp["head_yaw_max"])), deg_to_rad(float(bp["head_yaw_max"])))
	var Bhd := _yawb(head_yaw) * Basis(Vector3.RIGHT, -head_pitch + t_pitch * 0.3)

	# ---- write parts
	xf["pelvis"] = Transform3D(Bp, pel)
	xf["torso"] = Transform3D(Bt, torso_p)
	xf["head"] = Transform3D(Bhd, torso_p + Bt * neck_off)
	xf["backpack"] = Transform3D(Bt, torso_p + Bt * pack_off)
	xf["weapon"] = Transform3D(Bw_r, Pg)
	xf["hand_r"] = Transform3D(hr, wr)
	xf["hand_l"] = Transform3D(hl, wl)
	var poles: Array[Vector3] = [Bt * _v(wp["pole_l"]), Bt * _v(wp["pole_r"])]
	var wrists: Array[Vector3] = [wl, wr]
	var hands: Array[Basis] = [hl, hr]
	for i in 2:
		var s: String = SIDE[i]
		var el := _ik(sh[i], wrists[i], LA1, LA2, poles[i])
		var ax := (el - sh[i]).cross(wrists[i] - el)
		if ax.length_squared() < 1e-9:
			ax = (el - sh[i]).cross(poles[i])
		var bu := _frame(el - sh[i], ax) * _frame(uarm[i], Vector3.LEFT).inverse()
		var bf := _frame(wrists[i] - el, ax) * _frame(farm[i], Vector3.LEFT).inverse()
		xf["arm_%s_upper" % s] = Transform3D(bu, sh[i])
		xf["arm_%s_fore" % s] = Transform3D(bf, el)
		var straight := (wrists[i] - sh[i]).length() / (LA1 + LA2)
		info["elbow_%s" % s] = rad_to_deg((el - sh[i]).angle_to(wrists[i] - el))
		info["arm_ext_%s" % s] = straight
		info["wrist_%s" % s] = rad_to_deg((bf * farm[i].normalized()).angle_to(hands[i] * farm[i].normalized()))
		info["wrist_err_%s" % s] = (el + bf * farm[i] - wrists[i]).length()
	for i in 2:
		var s: String = SIDE[i]
		var f := feet[i]
		var sx := 1.0 if i == 0 else -1.0
		var hip := pel + Bp * hip_off[i]
		# the knee points between the hips and the foot. Summing the two directions, with the hips weighted a
		# little more, matches halving the angle in the normal range but cannot flip sides when a fast turn
		# leaves a foot facing the other way
		var kd := _wrap(f.cyaw - hips_yaw - yaw_osc)
		var kyaw := (hips_yaw + yaw_osc) + atan2(sin(kd), 1.25 + cos(kd))
		var pole := _yawb(kyaw) * Vector3(sx * 0.1, 0.0, 1.0)
		var kn := _ik(hip, f.ankle, L1, L2, pole)
		var ax := (kn - hip).cross(f.ankle - kn)
		if ax.length_squared() < 1e-9:
			ax = _yawb(kyaw) * Vector3.RIGHT
		var bu := _frame(kn - hip, ax) * _frame(thigh[i], Vector3.RIGHT).inverse()
		var bl := _frame(f.ankle - kn, ax) * _frame(shin[i], Vector3.RIGHT).inverse()
		xf["leg_%s_upper" % s] = Transform3D(bu, hip)
		xf["leg_%s_lower" % s] = Transform3D(bl, kn)
		xf["foot_" + s] = Transform3D(_yawb(f.cyaw) * Basis(Vector3.RIGHT, f.pitch), f.ankle)
		var fwd := _yawb(kyaw) * Vector3.BACK
		var mid := hip.lerp(f.ankle, 0.5)
		info["knee_%s" % s] = rad_to_deg((kn - hip).angle_to(f.ankle - kn)) * signf((kn - mid).dot(fwd) + 1e-9)
		info["leg_err_%s" % s] = (kn + bl * shin[i] - f.ankle).length()
		info["planted_%s" % s] = f.planted and not dash_on
		info["contact_%s" % s] = f.contact
		info["clear_%s" % s] = f.clearance
		info["foot_pitch_%s" % s] = rad_to_deg(f.pitch)
	info["muzzle"] = muzzle
	info["bore"] = Bw_r.z
	info["aim_err"] = rad_to_deg(Bw_r.z.angle_to(aim - muzzle))
	info["in_limits"] = in_limits and aw >= 1.0
	info["aim_steady"] = aim_ok and not slewed
	info["twist"] = rad_to_deg(_wrap(ty - pel_yaw))
	info["dbg"] = [rad_to_deg(wy), rad_to_deg(wpitch), adj.length(), rad_to_deg(ty), rad_to_deg(hips_yaw), rad_to_deg(look_yaw), rad_to_deg(head_yaw)]
	info["phase"] = phase
	info["moving"] = moving
	info["drop"] = drop
	info["lamp"] = xf["head"] * lamp_off
	info["cold"] = cold
	has_hist = true
	prev_pos = pos
	prev_vel = vel
