diagnostic(off, derivative_uniformity);
struct Params {
    mode: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var depth_texture: texture_2d<f32>;
@group(2) @binding(1)
var depth_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;

fn main_1() {
    var size: vec2<i32>;
    var d: f32;
    var local: f32;
    var v: f32;

    let _e7 = textureDimensions(depth_texture, 0i);
    size = vec2<i32>(_e7);
    let _e10 = frag_uv_1;
    let _e11 = size;
    let _e17 = size;
    let _e23 = textureLoad(depth_texture, clamp(vec2<i32>((_e10 * vec2<f32>(_e11))), vec2(0i), (_e17 - vec2(1i))), 0i);
    d = _e23.x;
    let _e26 = global.mode;
    if (_e26.x < 0.5f) {
        let _e31 = d;
        local = (1f - _e31);
    } else {
        let _e35 = d;
        local = (1f - clamp((-(log2(max((1f - _e35), 0.0000001f))) / 16f), 0f, 1f));
    }
    let _e48 = local;
    v = _e48;
    let _e50 = v;
    let _e51 = vec3(_e50);
    out_color = vec4<f32>(_e51.x, _e51.y, _e51.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e13 = out_color;
    return FragmentOutput(_e13);
}
