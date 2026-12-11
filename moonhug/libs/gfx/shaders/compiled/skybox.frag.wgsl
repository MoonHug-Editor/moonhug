diagnostic(off, derivative_uniformity);
struct Params {
    inv_view_proj: mat4x4<f32>,
    fog_color: vec4<f32>,
    fog_params: vec4<f32>,
    fog_more: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var env_texture: texture_cube<f32>;
@group(2) @binding(1)
var env_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;

fn main_1() {
    var ndc: vec2<f32>;
    var near: vec4<f32>;
    var far: vec4<f32>;
    var dir: vec3<f32>;
    var c: vec3<f32>;
    var up: f32;

    let _e12 = frag_uv_1;
    let _e19 = frag_uv_1;
    ndc = vec2<f32>(((_e12.x * 2f) - 1f), (1f - (_e19.y * 2f)));
    let _e26 = global.inv_view_proj;
    let _e27 = ndc;
    near = (_e26 * vec4<f32>(_e27.x, _e27.y, 0f, 1f));
    let _e35 = global.inv_view_proj;
    let _e36 = ndc;
    far = (_e35 * vec4<f32>(_e36.x, _e36.y, 1f, 1f));
    let _e44 = far;
    let _e46 = far;
    let _e50 = near;
    let _e52 = near;
    dir = normalize(((_e44.xyz / vec3(_e46.w)) - (_e50.xyz / vec3(_e52.w))));
    let _e59 = dir;
    let _e61 = textureSampleLevel(env_texture, env_sampler, _e59, 0f);
    c = _e61.xyz;
    let _e64 = global.fog_color;
    if (_e64.w > 0.5f) {
        {
            let _e68 = dir;
            up = clamp(_e68.y, 0f, 1f);
            let _e74 = c;
            let _e75 = global.fog_color;
            let _e77 = global.fog_more;
            let _e80 = up;
            let _e84 = up;
            c = mix(_e74, _e75.xyz, vec3(((_e77.y * (1f - _e80)) * (1f - _e84))));
        }
    }
    let _e89 = c;
    out_color = vec4<f32>(_e89.x, _e89.y, _e89.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e19 = out_color;
    return FragmentOutput(_e19);
}
