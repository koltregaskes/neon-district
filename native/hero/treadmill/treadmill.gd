extends Node3D
## The treadmill: drives the fitter's body with a scripted state sequence under lighting close to the street
## corner's, and exposes shots and clips to the capture harness (game/capture.gd).
##   stills: shot names are "<sequence>@<frame>@<camera>", listed with --shots=a,b,c (user arg)
##   clip:   --clip=<sequence>@<camera> --frames=N [--from=F] [--every=K]
## Cameras: "game" is the game's lens (the street corner's duel shot: yaw 30, pitch 36, 22 m, 24 degrees),
## "close" is a three-quarter close-up, "side" a flat side view for judging gait.

const Seq := preload("res://hero/treadmill/sequences.gd")
const BODY := preload("res://hero/body/fitter.tscn")
const CAMS := {
	"game": {"yaw": 30.0, "pitch": 36.0, "dist": 22.0, "fov": 24.0, "h": 1.0},
	"close": {"yaw": 28.0, "pitch": 14.0, "dist": 5.2, "fov": 30.0, "h": 1.0},
	"side": {"yaw": 90.0, "pitch": 4.0, "dist": 9.0, "fov": 24.0, "h": 0.95},
	"front": {"yaw": 0.0, "pitch": 8.0, "dist": 8.0, "fov": 24.0, "h": 1.0},
	"insp": {"yaw": 35.0, "pitch": 12.0, "dist": 4.2, "fov": 30.0, "h": 1.0},
	"inspb": {"yaw": 215.0, "pitch": 12.0, "dist": 4.2, "fov": 30.0, "h": 1.0},
	"sidec": {"yaw": 90.0, "pitch": 3.0, "dist": 5.0, "fov": 28.0, "h": 0.95},
	"top": {"yaw": 0.0, "pitch": 80.0, "dist": 10.0, "fov": 24.0, "h": 0.8},
}

var cam: Camera3D
var env: Environment
var body: Node3D
var cache := {}
var cur_seq := ""
var cur_frame := -1
var cam_target := Vector3.ZERO
var plain := false
var dark := false       # the judging stage: very dark, hazy, colour carried by light and not by paint

func _ready() -> void:
	plain = Capture.args.has("plain")
	dark = Capture.args.has("dark")
	_environment()
	_ground()
	_lights()
	cam = Camera3D.new()
	add_child(cam)
	cam.current = true
	body = BODY.instantiate()
	add_child(body)
	if Capture.args.has("route"):
		body.solver.route = String(Capture.args["route"])
	print("TREADMILL ready unknown_materials=", Mat.unknown)

func _environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.026)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.22, 0.34)
	env.ambient_light_energy = 0.7 if not plain else 1.6
	if dark:
		env.ambient_light_energy = 0.1
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.45
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	if not plain:
		env.ssr_enabled = true
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_bloom = 0.05
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.008
		env.volumetric_fog_albedo = Color(0.7, 0.8, 0.95)
		if dark:
			env.volumetric_fog_density = 0.028
			env.tonemap_exposure = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

func _mesh(m: Mesh, mat: String, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = at
	mi.set_surface_override_material(0, Mat.get_mat(mat))
	add_child(mi)
	return mi

func _ground() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(120, 120)
	_mesh(pm, "deck", Vector3.ZERO)
	# painted bay lines every two metres: fixed marks to judge foot slide against
	for i in range(-12, 13):
		var a := BoxMesh.new()
		a.size = Vector3(0.06, 0.004, 48.0)
		_mesh(a, "paint_yellow" if i % 5 == 0 else "paint_white", Vector3(i * 2.0, 0.001, 0))
		var b := BoxMesh.new()
		b.size = Vector3(48.0, 0.004, 0.06)
		_mesh(b, "paint_yellow" if i % 5 == 0 else "paint_white", Vector3(0, 0.001, i * 2.0))

func _spot(at: Vector3, to: Vector3, col: Color, energy: float, rng: float, ang: float, shadow := true) -> void:
	var l := SpotLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.spot_range = rng
	l.spot_angle = ang
	l.shadow_enabled = shadow
	add_child(l)
	l.look_at_from_position(at, to, Vector3.UP if absf((to - at).normalized().y) < 0.99 else Vector3.RIGHT)

func _lights() -> void:
	if plain:
		var d := DirectionalLight3D.new()
		d.light_energy = 1.6
		d.shadow_enabled = true
		add_child(d)
		d.rotation_degrees = Vector3(-50, 40, 0)
		return
	# lamp-post pools of warm white on a grid, as on the street corner, and two coloured sign lights
	for x in range(-2, 3):
		for z in range(-2, 3):
			var p := Vector3(x * 9.0 + 2.0, 6.7, z * 9.0 + 1.0)
			if dark and (x + z) % 2 != 0:
				continue
			_spot(p, Vector3(p.x, 0, p.z - 1.2), Color(1.0, 0.9, 0.78), 1.6 if dark else 9.0, 18.0, 64.0, absi(x) + absi(z) < 2)
	for s in [[Vector3(-7, 3.2, 6), Color(0.1, 0.9, 1.0)], [Vector3(11, 3.5, -3), Color(1.0, 0.25, 0.5)], [Vector3(3, 3.0, 14), Color(1.0, 0.6, 0.15)]]:
		var o := OmniLight3D.new()
		o.light_color = s[1]
		o.light_energy = 3.0 if dark else 5.0
		o.omni_range = 16.0
		o.position = s[0]
		add_child(o)

func _frames(seq: String) -> Array:
	if not cache.has(seq):
		cache[seq] = Seq.build(seq)
	return cache[seq]

## Bring the body to frame f of a sequence by replaying from the nearest point; replay is exact and cheap.
func goto(seq: String, f: int) -> Dictionary:
	var fr := _frames(seq)
	f = clampi(f, 0, fr.size() - 1)
	if seq != cur_seq or f < cur_frame:
		body.solver.reset()
		cur_seq = seq
		cur_frame = -1
	while cur_frame < f:
		cur_frame += 1
		body.present(fr[cur_frame]["state"], fr[cur_frame]["events"], Seq.TICK)
	return fr[f]["state"]

func _place(camname: String, st: Dictionary, snap: bool) -> void:
	var c: Dictionary = CAMS[camname]
	var tgt: Vector3 = st["pos"] + Vector3(0, c["h"], 0)
	cam_target = tgt if snap else cam_target.lerp(tgt, 0.12)
	var y := deg_to_rad(float(c["yaw"]))
	var p := deg_to_rad(float(c["pitch"]))
	cam.position = cam_target + Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * float(c["dist"])
	cam.look_at(cam_target)
	cam.fov = c["fov"]
	cam.near = 0.3
	cam.far = 300.0

func get_shots() -> Dictionary:
	var out := {}
	for n in String(Capture.args.get("shots", "gate2@60@close")).split(","):
		out[n] = true
	return out

func apply_shot(n: String) -> void:
	var a := n.split("@")
	var st := goto(a[0], int(a[1]))
	_place(a[2] if a.size() > 2 else "game", st, true)

func clip_tick(n: String, f: int) -> void:
	var a := n.split("@")
	var every := int(Capture.args.get("every", "1"))
	var st := goto(a[0], int(Capture.args.get("from", "0")) + f * every)
	_place(a[1] if a.size() > 1 else "game", st, f == 0)
