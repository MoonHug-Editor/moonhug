diagnostic(off, derivative_uniformity);
struct DrawUBO {
    draw_params: vec4<f32>,
    fog_color: vec4<f32>,
    fog_params: vec4<f32>,
    fog_more: vec4<f32>,
    view_pos: vec4<f32>,
    view_proj: mat4x4<f32>,
    probe_pos: vec4<f32>,
    probe_min: vec4<f32>,
    probe_max: vec4<f32>,
    probe2_pos: vec4<f32>,
    probe2_min: vec4<f32>,
    probe2_max: vec4<f32>,
    probe_blend: vec4<f32>,
    draw_layers: vec4<u32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> frag_color_1: vec4<f32>;
var<private> frag_normal_1: vec3<f32>;
var<private> frag_world_pos_1: vec3<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var tex_texture: texture_2d<f32>;
@group(2) @binding(1)
var tex_sampler: sampler;
@group(3) @binding(2)
var<uniform> global: DrawUBO;

fn main_1() {
    var n: vec3<f32>;

    let _e35 = frag_uv_1;
    let _e36 = textureSample(tex_texture, tex_sampler, _e35);
    let _e38 = global.draw_params;
    if (_e36.w < _e38.x) {
        discard;
    }
    let _e41 = frag_normal_1;
    n = normalize(_e41);
    let _e44 = n;
    let _e49 = ((_e44 * 0.5f) + vec3(0.5f));
    out_color = vec4<f32>(_e49.x, _e49.y, _e49.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @location(1) frag_color: vec4<f32>, @location(2) frag_normal: vec3<f32>, @location(3) frag_world_pos: vec3<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    frag_color_1 = frag_color;
    frag_normal_1 = frag_normal;
    frag_world_pos_1 = frag_world_pos;
    main_1();
    let _e51 = out_color;
    return FragmentOutput(_e51);
}
