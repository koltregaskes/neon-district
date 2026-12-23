class_name PlanarReflection
extends Node
## Mirror-camera reflection for one horizontal plane (the wet deck). Renders the scene from the main
## camera mirrored through the plane into a half-resolution target that ground materials sample in
## screen space. Ground and anything below the plane live on render layers the mirror camera skips.

const GROUND_LAYER := 2
const BELOW_LAYER := 4
var plane_y := 0.0
var scale := 0.5
var amount := 1.0
var materials: Array[ShaderMaterial] = []
var _vp: SubViewport
var _cam: Camera3D

func _ready() -> void:
	_vp = SubViewport.new()
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.use_hdr_2d = true
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.positional_shadow_atlas_size = 2048
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.cull_mask = 0xFFFFF & ~(GROUND_LAYER | BELOW_LAYER)
	_vp.add_child(_cam)
	process_priority = 100

func set_environment(src: Environment) -> void:
	# cheaper copy for the mirror pass: no screen-space effects, no glow, linear output
	var e: Environment = src.duplicate()
	e.ssr_enabled = false; e.ssao_enabled = false; e.ssil_enabled = false; e.glow_enabled = false
	e.volumetric_fog_enabled = false; e.fog_enabled = false
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.adjustment_enabled = false
	_cam.environment = e

func _process(_dt: float) -> void:
	var vp := get_viewport()
	var main := vp.get_camera_3d()
	if main == null: return
	var want := Vector2i(Vector2(vp.size) * scale)
	if _vp.size != want: _vp.size = want
	var t := main.global_transform
	var pos := t.origin; pos.y = 2.0 * plane_y - pos.y
	var fwd := -t.basis.z; fwd.y = -fwd.y
	var up := t.basis.y; up.y = -up.y
	_cam.global_transform = Transform3D(Basis.looking_at(fwd, up), pos)
	_cam.fov = main.fov; _cam.near = main.near; _cam.far = main.far
	_cam.keep_aspect = main.keep_aspect
	var tex := _vp.get_texture()
	for m in materials:
		m.set_shader_parameter("planar_tex", tex)
		m.set_shader_parameter("planar_amount", amount)
		m.set_shader_parameter("planar_y", plane_y)

static func set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D: n.layers = layers
	for c in n.get_children(): set_layers(c, layers)
