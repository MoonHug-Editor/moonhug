diagnostic(off, derivative_uniformity);
struct VertexOutput {
    @location(0) frag_uv: vec2<f32>,
    @builtin(position) gl_Position: vec4<f32>,
}

var<private> frag_uv: vec2<f32>;
var<private> gl_VertexIndex_1: u32;
var<private> gl_Position: vec4<f32>;

fn main_1() {
    var pos: vec2<f32>;

    let _e2 = gl_VertexIndex_1;
    let _e9 = gl_VertexIndex_1;
    pos = vec2<f32>(f32(((_e2 << 1u) & 2u)), f32((_e9 & 2u)));
    let _e17 = pos;
    frag_uv = _e17;
    let _e19 = pos;
    let _e24 = ((_e19 * 2f) - vec2(1f));
    gl_Position = vec4<f32>(_e24.x, _e24.y, 1f, 1f);
    let _e31 = gl_Position;
    gl_Position.y = -(_e31.y);
    return;
}

@vertex
fn main(@builtin(vertex_index) gl_VertexIndex: u32) -> VertexOutput {
    gl_VertexIndex_1 = gl_VertexIndex;
    main_1();
    let _e5 = frag_uv;
    let _e7 = gl_Position;
    return VertexOutput(_e5, _e7);
}
