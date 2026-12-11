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

fn main_1() {
    let _e4 = frag_uv_1;
    let _e5 = textureSample(tex_texture, tex_sampler, _e4);
    out_color = _e5;
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e11 = out_color;
    return FragmentOutput(_e11);
}
