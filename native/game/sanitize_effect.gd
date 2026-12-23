class_name SanitizeEffect extends CompositorEffect
## Runs before depth of field and bloom: replaces invalid (NaN/inf) pixels with the mean of their
## valid neighbours and clamps fireflies, so one bad pixel can never smear across the frame.

const CODE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(push_constant, std430) uniform Params { vec2 size; float max_lum; float pad; } p;
bool bad(vec3 c) { return any(isnan(c)) || any(isinf(c)) || any(lessThan(c, vec3(-1.0))); }
void main() {
	ivec2 uv = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(p.size);
	if (uv.x >= sz.x || uv.y >= sz.y) return;
	vec4 c = imageLoad(color_image, uv);
	bool changed = false;
	if (bad(c.rgb)) {
		vec3 acc = vec3(0.0); float n = 0.0;
		for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
			ivec2 q = clamp(uv + ivec2(i, j), ivec2(0), sz - 1);
			vec3 s = imageLoad(color_image, q).rgb;
			if (!bad(s)) { acc += min(s, vec3(p.max_lum)); n += 1.0; }
		}
		c.rgb = n > 0.0 ? acc / n : vec3(0.0);
		changed = true;
	}
	float l = max(c.r, max(c.g, c.b));
	if (l > p.max_lum) { c.rgb *= p.max_lum / l; changed = true; }
	if (changed) imageStore(color_image, uv, c);
}
"""

@export var max_luminance := 48.0
var rd: RenderingDevice
var shader: RID
var pipeline: RID

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	rd = RenderingServer.get_rendering_device()
	RenderingServer.call_on_render_thread(_setup)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and shader.is_valid():
		RenderingServer.free_rid(shader)

func _setup() -> void:
	if rd == null: return
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = CODE
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		push_error("SanitizeEffect: " + spirv.compile_error_compute)
		return
	shader = rd.shader_create_from_spirv(spirv)
	pipeline = rd.compute_pipeline_create(shader)

func _render_callback(_type: int, render_data: RenderData) -> void:
	if rd == null or not pipeline.is_valid(): return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0: return
	var pc := PackedFloat32Array([size.x, size.y, max_luminance, 0.0]).to_byte_array()
	for view in rsb.get_view_count():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = 0
		u.add_id(rsb.get_color_layer(view))
		var uset := UniformSetCacheRD.get_cache(shader, 0, [u])
		var cl := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cl, pipeline)
		rd.compute_list_bind_uniform_set(cl, uset, 0)
		rd.compute_list_set_push_constant(cl, pc, pc.size())
		rd.compute_list_dispatch(cl, (size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
		rd.compute_list_end()
