class_name PlayCameraRig
extends Node3D
## The high, tilted, long-lens camera. It leads towards the aim point, shakes by trauma, and cuts a hole
## in anything that stands between it and the player.

var cam: Camera3D
var yaw: float; var pitch: float; var fov: float; var dist: float
var lead_frac: float; var lead_max: float; var follow_hl: float; var lead_hl: float
var trauma_decay: float; var shake_power: float; var shake_off: float; var shake_pitch: float; var shake_roll: float; var shake_freq: float
var kick_scale: float; var kick_hl: float; var cut_radius: float
var focus: Vector3
var lead: Vector3
var trauma: float = 0.0
var kick: Vector3 = Vector3.ZERO
var time: float = 0.0
var dir: Vector3
var cut: PackedFloat32Array = PackedFloat32Array()
var cut_target: PackedFloat32Array = PackedFloat32Array()
var shake_enabled: bool = true
const MAX_FOCI := 4
var foci: PackedVector3Array = PackedVector3Array()      # world points that must stay in view: [0] is the player
var foci_n: int = 1
var holes: PackedVector3Array = PackedVector3Array()     # the same on screen: uv and camera distance
const HEIGHTS: Array[float] = [0.25, 1.0, 1.7]

func setup(data: SimData, arena: SimArena) -> void:
	yaw = deg_to_rad(data.tf("camera.yaw")); pitch = deg_to_rad(data.tf("camera.pitch")); fov = data.tf("camera.fov"); dist = data.tf("camera.distance")
	lead_frac = data.tf("camera.lead_frac"); lead_max = data.tf("camera.lead_max")
	follow_hl = data.tf("camera.follow_halflife_s"); lead_hl = data.tf("camera.lead_halflife_s")
	trauma_decay = data.tf("camera.trauma_decay_per_s"); shake_power = data.tf("camera.shake_power")
	shake_off = data.tf("camera.shake_offset"); shake_pitch = deg_to_rad(data.tf("camera.shake_pitch_deg")); shake_roll = deg_to_rad(data.tf("camera.shake_roll_deg"))
	shake_freq = data.tf("camera.shake_freq_hz"); kick_scale = data.tf("camera.recoil_kick"); kick_hl = data.tf("camera.recoil_return_halflife_s")
	cut_radius = data.tf("camera.cutout_radius_px_frac")
	dir = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	cam = Camera3D.new()
	cam.fov = fov
	cam.near = 1.0
	cam.far = 300.0
	add_child(cam)
	cam.current = true
	cut.resize(arena.n_boxes); cut_target.resize(arena.n_boxes)
	cut.fill(0.0); cut_target.fill(0.0)
	foci.resize(MAX_FOCI); holes.resize(MAX_FOCI)

## Ground-plane directions for "screen up" and "screen right", for turning stick input into world movement.
func ground_forward() -> Vector3:
	return Vector3(-dir.x, 0, -dir.z).normalized()

func ground_right() -> Vector3:
	var f := ground_forward()
	return Vector3(-f.z, 0, f.x)

func snap(player_pos: Vector3) -> void:
	focus = player_pos + Vector3(0, 1.0, 0)
	lead = Vector3.ZERO
	_place(0.0)

func add_trauma(x: float) -> void:
	trauma = minf(1.0, trauma + x)

func add_kick(world_dir: Vector3, amount: float) -> void:
	kick -= Vector3(world_dir.x, 0, world_dir.z) * amount * kick_scale

static func _blend(halflife: float, delta: float) -> float:
	return 1.0 - pow(0.5, delta / maxf(halflife, 0.0001))

func _noise(t: float, k: float) -> float:
	return sin(t * 1.0 + k * 12.9) * 0.5 + sin(t * 2.3 + k * 7.1) * 0.3 + sin(t * 4.1 + k * 3.7) * 0.2

func update(delta: float, player_pos: Vector3, aim_point: Vector3, arena: SimArena, frozen: bool) -> void:
	time += delta
	var want_lead := Vector3(aim_point.x - player_pos.x, 0, aim_point.z - player_pos.z) * lead_frac
	var ll := want_lead.length()
	if ll > lead_max:
		want_lead = want_lead * (lead_max / ll)
	if not frozen:
		lead = lead.lerp(want_lead, _blend(lead_hl, delta))
		focus = focus.lerp(player_pos + Vector3(0, 1.0, 0), _blend(follow_hl, delta))
	kick = kick.lerp(Vector3.ZERO, _blend(kick_hl, delta))
	trauma = maxf(0.0, trauma - trauma_decay * delta)
	_place(delta)
	foci[0] = player_pos
	_occlusion(delta, arena)

func _place(_delta: float) -> void:
	var target := focus + lead + kick
	cam.position = target + dir * dist
	cam.look_at(target)
	if shake_enabled and trauma > 0.0:
		var s := pow(trauma, shake_power)
		var t := time * shake_freq
		cam.position += cam.basis.x * (_noise(t, 1.0) * shake_off * s) + cam.basis.y * (_noise(t, 2.0) * shake_off * s)
		cam.rotation.x += _noise(t, 3.0) * shake_pitch * s
		cam.rotation.z += _noise(t, 4.0) * shake_roll * s

## Which boxes stand between the camera and a focus (the player, and the machines fighting them)? Those get cut.
func _occlusion(delta: float, arena: SimArena) -> void:
	var from := cam.position
	var vp := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)
	for k in foci_n:
		var c := foci[k] + Vector3(0, 1.0, 0)
		var sp := cam.unproject_position(c) if is_inside_tree() else Vector2.ZERO
		holes[k] = Vector3(sp.x / vp.x, sp.y / vp.y, (from - c).length())
	for i in arena.n_boxes:
		var hit := false
		var hy := arena.bh[i] * 0.5
		for k in foci_n:
			for h: float in HEIGHTS:
				var d: Vector3 = foci[k] + Vector3(0, h, 0) - from
				if PlaySim._seg_box(from.x - arena.bx[i], from.y - hy, from.z - arena.bz[i], d.x, d.y, d.z, arena.bhx[i] + 0.15, hy + 0.1, arena.bhz[i] + 0.15) <= 1.0:
					hit = true
					break
			if hit:
				break
		cut_target[i] = 1.0 if hit else 0.0
		cut[i] = move_toward(cut[i], cut_target[i], delta * 9.0)

## True when nothing uncut hides the player.
func player_visible() -> bool:
	for i in cut.size():
		if cut_target[i] > 0.5 and cut[i] < 0.95:
			return false
	return true

func occluding_count() -> int:
	var n := 0
	for i in cut.size():
		if cut_target[i] > 0.5:
			n += 1
	return n

func screen_uv(world: Vector3) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	var p := cam.unproject_position(world)
	return Vector2(p.x / vp.x, p.y / vp.y)
