class_name PlayInput
extends Node
## Turns the mouse, keyboard and controller into one input frame a tick. Both devices are first class:
## whichever was touched last drives. Aim assist (magnetism and stickiness) applies to the controller only.

const ACTIONS := {
	"move_left": [KEY_A, -1, JOY_AXIS_LEFT_X, -1.0], "move_right": [KEY_D, -1, JOY_AXIS_LEFT_X, 1.0],
	"move_up": [KEY_W, -1, JOY_AXIS_LEFT_Y, -1.0], "move_down": [KEY_S, -1, JOY_AXIS_LEFT_Y, 1.0],
	"aim_left": [0, -1, JOY_AXIS_RIGHT_X, -1.0], "aim_right": [0, -1, JOY_AXIS_RIGHT_X, 1.0],
	"aim_up": [0, -1, JOY_AXIS_RIGHT_Y, -1.0], "aim_down": [0, -1, JOY_AXIS_RIGHT_Y, 1.0],
	"fire": [0, MOUSE_BUTTON_LEFT, JOY_AXIS_TRIGGER_RIGHT, 1.0], "alt_fire": [0, MOUSE_BUTTON_RIGHT, JOY_AXIS_TRIGGER_LEFT, 1.0],
	"dodge": [KEY_SPACE, -1, -1, JOY_BUTTON_A], "vent": [KEY_R, -1, -1, JOY_BUTTON_X],
	"weapon_1": [KEY_1, -1, -1, JOY_BUTTON_DPAD_LEFT], "weapon_2": [KEY_2, -1, -1, JOY_BUTTON_DPAD_UP], "weapon_3": [KEY_3, -1, -1, JOY_BUTTON_DPAD_RIGHT],
	"weapon_next": [KEY_Q, -1, -1, JOY_BUTTON_Y], "pause": [KEY_ESCAPE, -1, -1, JOY_BUTTON_START], "restart": [KEY_ENTER, -1, -1, JOY_BUTTON_BACK],
}
const DODGE_ALT_PAD := JOY_BUTTON_RIGHT_SHOULDER

var using_pad: bool = false
var move_dz: float; var move_outer: float; var move_curve: float; var aim_dz: float; var aim_outer: float; var aim_distance: float
var magnet_cos: float; var friction_cos: float; var friction: float; var assist_range: float; var stick_turn: float; var small_bias: float
var magnet_tan: float
var pad_aim_yaw: float = 0.0
var pad_aim_set: bool = false
var assist_actor: int = -1
var assist_part: int = -1
var aim_world: Vector3 = Vector3(0, 1.25, 8)
var last_event_frame: int = -1

static func register_actions() -> void:
	for name: String in ACTIONS.keys():
		if InputMap.has_action(name):
			continue
		var a: Array = ACTIONS[name]
		InputMap.add_action(name, 0.2)
		if int(a[0]) != 0:
			var k := InputEventKey.new(); k.physical_keycode = int(a[0]); InputMap.action_add_event(name, k)
		if int(a[1]) >= 0:
			var mb := InputEventMouseButton.new(); mb.button_index = int(a[1]); InputMap.action_add_event(name, mb)
		if int(a[2]) >= 0:
			var jm := InputEventJoypadMotion.new(); jm.axis = int(a[2]); jm.axis_value = float(a[3]); InputMap.action_add_event(name, jm)
		elif a.size() > 3 and int(a[2]) < 0:
			var jb := InputEventJoypadButton.new(); jb.button_index = int(a[3]); InputMap.action_add_event(name, jb)
	var extra := InputEventJoypadButton.new(); extra.button_index = DODGE_ALT_PAD
	if not InputMap.action_has_event("dodge", extra):
		InputMap.action_add_event("dodge", extra)
	var sh := InputEventKey.new(); sh.physical_keycode = KEY_SHIFT
	if not InputMap.action_has_event("dodge", sh):
		InputMap.action_add_event("dodge", sh)

func setup(data: SimData) -> void:
	register_actions()
	move_dz = data.tf("input.move_deadzone"); move_outer = data.tf("input.move_outer"); move_curve = data.tf("input.move_curve")
	aim_dz = data.tf("input.aim_deadzone"); aim_outer = data.tf("input.aim_outer"); aim_distance = data.tf("input.aim_distance")
	magnet_cos = cos(deg_to_rad(data.tf("input.assist.magnet_cone"))); magnet_tan = tan(deg_to_rad(data.tf("input.assist.magnet_cone")))
	friction_cos = cos(deg_to_rad(data.tf("input.assist.friction_cone")))
	friction = data.tf("input.assist.friction"); assist_range = data.tf("input.assist.range")
	stick_turn = data.tf("input.assist.stick_turn_rate_rad"); small_bias = data.tf("input.assist.small_part_bias")

func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) > 0.35):
		using_pad = true
	elif e is InputEventKey or e is InputEventMouseButton or (e is InputEventMouseMotion and (e as InputEventMouseMotion).relative.length() > 2.0):
		using_pad = false
	last_event_frame = Engine.get_physics_frames()

## Radial dead zone with a response curve: returns the stick reshaped so that it starts at 0 at the inner
## dead zone, reaches 1 at the outer one and follows magnitude ^ curve in between.
static func shape_stick(v: Vector2, inner: float, outer: float, curve: float) -> Vector2:
	var l := v.length()
	if l <= inner:
		return Vector2.ZERO
	var k := clampf((l - inner) / (outer - inner), 0.0, 1.0)
	return v / l * pow(k, curve)

func sample(sim: PlaySim, rig: PlayCameraRig, out: PlaySim.InputFrame) -> void:
	out.clear()
	var raw := Input.get_vector("move_left", "move_right", "move_up", "move_down", 0.0)
	var mv := shape_stick(raw, move_dz, move_outer, move_curve) if using_pad else raw.limit_length(1.0)
	var world := rig.ground_right() * mv.x - rig.ground_forward() * mv.y
	out.mx = clampi(int(roundf(world.x * 127.0)), -127, 127)
	out.mz = clampi(int(roundf(world.z * 127.0)), -127, 127)
	if Input.is_action_pressed("fire"): out.buttons |= PD.B_FIRE
	if Input.is_action_pressed("alt_fire"): out.buttons |= PD.B_ALT
	if Input.is_action_pressed("dodge"): out.buttons |= PD.B_DODGE
	if Input.is_action_pressed("vent"): out.buttons |= PD.B_VENT
	if Input.is_action_pressed("weapon_1"): out.buttons |= PD.B_W1
	if Input.is_action_pressed("weapon_2"): out.buttons |= PD.B_W2
	if Input.is_action_pressed("weapon_3"): out.buttons |= PD.B_W3
	if Input.is_action_pressed("weapon_next"): out.buttons |= PD.B_NEXT
	assist_actor = -1
	assist_part = -1
	if using_pad:
		var stick := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down", 0.0)
		var dirw := Vector3.ZERO
		var have := stick.length() > aim_dz
		if have:
			var w := rig.ground_right() * stick.x - rig.ground_forward() * stick.y
			dirw = w.normalized()
		aim_world = pad_aim(sim, dirw, have, PD.DT)
	else:
		aim_world = mouse_aim(sim, rig, rig.get_viewport().get_mouse_position())
	out.ax = int(roundf(aim_world.x * 1000.0)); out.ay = int(roundf(aim_world.y * 1000.0)); out.az = int(roundf(aim_world.z * 1000.0))

## Mouse: the part under the cursor if there is one, otherwise the point at muzzle height under the cursor.
func mouse_aim(sim: PlaySim, rig: PlayCameraRig, screen: Vector2) -> Vector3:
	var from := rig.cam.project_ray_origin(screen)
	var dir := rig.cam.project_ray_normal(screen)
	if sim.raycast(from, dir, 120.0):
		assist_actor = sim.tr_actor
		assist_part = sim.tr_part
		return from + dir * (120.0 * sim.tr_t)
	if absf(dir.y) < 0.0001:
		return aim_world
	var t := (sim.c_muzzle_h - from.y) / dir.y
	return from + dir * t

## Controller: the stick gives a direction. The aim turns towards it at a capped rate, slower while it is
## passing over a target (stickiness), and if a part lies inside the magnet cone the shot is aimed at that part.
func pad_aim(sim: PlaySim, stick_dir: Vector3, have: bool, dt: float) -> Vector3:
	var p := sim.player
	if not pad_aim_set:
		pad_aim_yaw = p.yaw
		pad_aim_set = true
	var cur := Vector3(sin(pad_aim_yaw), 0, cos(pad_aim_yaw))
	var best_actor := -1
	var best_part := -1
	var best_score := -1.0
	var sticky := false
	var muzzle := sim.p_muzzle
	for i in PlaySim.MAX_MACHINES:
		var m := sim.machines[i]
		if not m.alive:
			continue
		var to_m := m.pos - p.pos
		var dm := to_m.length()
		if dm > assist_range + m.def.bound_r or dm < 0.01:
			continue
		if cur.dot(to_m / dm) < friction_cos - m.def.bound_r / maxf(dm, 1.0):
			continue
		for pi in m.def.n_parts:
			if m.part_on[pi] == 0:
				continue
			var c := sim.part_world(m, pi)
			var to := Vector3(c.x - muzzle.x, 0, c.z - muzzle.z)
			var d := to.length()
			if d < 0.3 or d > assist_range:
				continue
			var cosang := cur.dot(to / d)
			if cosang < friction_cos:
				continue
			sticky = true
			# widen the cone by the part's own angular size so big parts are not harder to magnetise than small ones
			var lateral := absf(cur.x * to.z - cur.z * to.x)
			var allow := d * magnet_tan + m.def.part_bound[pi] * 0.6
			if cosang <= 0.0 or lateral > allow:
				continue
			var score := 1.0 - lateral / allow
			score += small_bias * (1.0 - clampf(m.def.part_bound[pi] / 1.2, 0.0, 1.0))
			if m.def.part_fn[pi] == PD.FN_CORE:
				score -= 0.5
			if score > best_score:
				# it must actually be reachable: the first thing a shot at it would hit
				var full := c - muzzle
				var fl := full.length()
				if sim.arena.segment_hit(muzzle, full) <= 1.0:
					continue
				sim.raycast(muzzle, full / fl, fl + 0.3)
				if sim.tr_actor == i and sim.tr_part == pi:
					best_score = score
					best_actor = i
					best_part = pi
	if have:
		var want := atan2(stick_dir.x, stick_dir.z)
		var rate := stick_turn * (friction if sticky else 1.0)
		pad_aim_yaw = DMath.turn_towards(pad_aim_yaw, want, rate * dt)
	cur = Vector3(sin(pad_aim_yaw), 0, cos(pad_aim_yaw))
	assist_actor = best_actor
	assist_part = best_part
	if best_actor >= 0:
		return sim.part_world(sim.machines[best_actor], best_part)
	return Vector3(p.pos.x + cur.x * aim_distance, sim.c_muzzle_h, p.pos.z + cur.z * aim_distance)
