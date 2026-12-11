diagnostic(off, derivative_uniformity);
struct Motion {
    to_prev: mat4x4<f32>,
    view_proj: mat4x4<f32>,
    prev_view_proj: mat4x4<f32>,
}

struct FragmentOutput {
    @location(0) out_motion: vec4<f32>,
}

var<private> frag_world_pos_1: vec3<f32>;
var<private> out_motion: vec4<f32>;
@group(3) @binding(1)
var<uniform> global: Motion;

fn to_uv(clip: vec4<f32>) -> vec2<f32> {
    var clip_1: vec4<f32>;

    clip_1 = clip;
    let _e10 = clip_1;
    let _e12 = clip_1;
    let _e20 = clip_1;
    let _e22 = clip_1;
    return vec2<f32>((((_e10.x / _e12.w) * 0.5f) + 0.5f), (0.5f - ((_e20.y / _e22.w) * 0.5f)));
}

fn main_1() {
    var world: vec4<f32>;

    let _e8 = frag_world_pos_1;
    world = vec4<f32>(_e8.x, _e8.y, _e8.z, 1f);
    let _e15 = global.view_proj;
    let _e16 = world;
    let _e18 = to_uv((_e15 * _e16));
    let _e19 = global.prev_view_proj;
    let _e20 = global.to_prev;
    let _e21 = world;
    let _e24 = to_uv((_e19 * (_e20 * _e21)));
    let _e25 = (_e18 - _e24);
    out_motion = vec4<f32>(_e25.x, _e25.y, 0f, 1f);
    return;
}

@fragment
fn main(@location(3) frag_world_pos: vec3<f32>) -> FragmentOutput {
    frag_world_pos_1 = frag_world_pos;
    main_1();
    let _e13 = out_motion;
    return FragmentOutput(_e13);
}
