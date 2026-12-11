diagnostic(off, derivative_uniformity);
struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var tex_texture: texture_2d<f32>;
@group(2) @binding(1)
var tex_sampler: sampler;

fn linear_to_srgb(c: vec3<f32>) -> vec3<f32> {
    var c_1: vec3<f32>;
    var lo: vec3<f32>;
    var hi: vec3<f32>;

    c_1 = c;
    let _e6 = c_1;
    c_1 = max(_e6, vec3(0f));
    let _e10 = c_1;
    lo = (_e10 * 12.92f);
    let _e15 = c_1;
    hi = ((1.055f * pow(_e15, vec3(0.41666666f))) - vec3(0.055f));
    let _e26 = hi;
    let _e27 = lo;
    let _e28 = c_1;
    return mix(_e26, _e27, select(vec3(0f), vec3(1f), (_e28 <= vec3(0.0031308f))));
}

fn main_1() {
    var c_2: vec4<f32>;

    let _e4 = frag_uv_1;
    let _e5 = textureSample(tex_texture, tex_sampler, _e4);
    c_2 = _e5;
    let _e7 = c_2;
    let _e9 = linear_to_srgb(_e7.xyz);
    let _e10 = c_2;
    out_color = vec4<f32>(_e9.x, _e9.y, _e9.z, _e10.w);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e11 = out_color;
    return FragmentOutput(_e11);
}
