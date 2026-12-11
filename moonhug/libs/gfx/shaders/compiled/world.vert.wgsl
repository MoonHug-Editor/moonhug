diagnostic(off, derivative_uniformity);
struct UBO {
    view_proj: mat4x4<f32>,
    vert_params: vec4<f32>,
}

struct VertexOutput {
    @location(0) frag_uv: vec2<f32>,
    @location(1) frag_color: vec4<f32>,
    @location(2) frag_normal: vec3<f32>,
    @location(3) frag_world_pos: vec3<f32>,
    @location(4) frag_tangent: vec4<f32>,
    @location(5) frag_uv2_: vec2<f32>,
    @builtin(position) @invariant gl_Position: vec4<f32>,
}

var<private> in_position_1: vec3<f32>;
var<private> in_normal_1: vec3<f32>;
var<private> in_uv_1: vec2<f32>;
var<private> in_color_1: vec4<f32>;
var<private> in_tangent_1: vec4<f32>;
var<private> in_uv2_1: vec2<f32>;
var<private> in_model0_1: vec4<f32>;
var<private> in_model1_1: vec4<f32>;
var<private> in_model2_1: vec4<f32>;
var<private> in_model3_1: vec4<f32>;
var<private> in_tint_1: vec4<f32>;
@group(1) @binding(0)
var<uniform> global: UBO;
var<private> frag_uv: vec2<f32>;
var<private> frag_color: vec4<f32>;
var<private> frag_normal: vec3<f32>;
var<private> frag_world_pos: vec3<f32>;
var<private> frag_tangent: vec4<f32>;
var<private> frag_uv2_: vec2<f32>;
var<private> gl_Position: vec4<f32>;

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    var c_1: vec3<f32>;
    var m: f32;

    c_1 = c;
    let _e24 = c_1;
    let _e26 = c_1;
    let _e29 = c_1;
    m = max(max(_e24.x, _e26.y), max(_e29.z, 1f));
    let _e35 = c_1;
    let _e36 = m;
    c_1 = (_e35 / vec3(_e36));
    let _e39 = m;
    let _e40 = c_1;
    let _e50 = c_1;
    let _e54 = c_1;
    return (_e39 * mix(pow(((_e40 + vec3(0.055f)) / vec3(1.055f)), vec3(2.4f)), (_e50 / vec3(12.92f)), select(vec3(0f), vec3(1f), (_e54 <= vec3(0.04045f)))));
}

fn main_1() {
    var model: mat4x4<f32>;
    var world: vec4<f32>;
    var local: f32;
    var mirror: f32;

    let _e22 = in_model0_1;
    let _e23 = in_model1_1;
    let _e24 = in_model2_1;
    let _e25 = in_model3_1;
    model = mat4x4<f32>(vec4<f32>(_e22.x, _e22.y, _e22.z, _e22.w), vec4<f32>(_e23.x, _e23.y, _e23.z, _e23.w), vec4<f32>(_e24.x, _e24.y, _e24.z, _e24.w), vec4<f32>(_e25.x, _e25.y, _e25.z, _e25.w));
    let _e48 = model;
    let _e49 = in_position_1;
    world = (_e48 * vec4<f32>(_e49.x, _e49.y, _e49.z, 1f));
    let _e57 = global.view_proj;
    let _e58 = world;
    gl_Position = (_e57 * _e58);
    let _e61 = gl_Position;
    let _e63 = global.vert_params;
    let _e65 = gl_Position;
    let _e67 = gl_Position;
    gl_Position.z = (_e61.z - (_e63.x * (_e65.w - _e67.z)));
    let _e72 = in_uv_1;
    frag_uv = _e72;
    let _e73 = in_uv2_1;
    frag_uv2_ = _e73;
    let _e74 = in_color_1;
    let _e76 = srgb_to_linear(_e74.xyz);
    let _e77 = in_tint_1;
    let _e79 = srgb_to_linear(_e77.xyz);
    let _e80 = (_e76 * _e79);
    let _e81 = in_color_1;
    let _e83 = in_tint_1;
    frag_color = vec4<f32>(_e80.x, _e80.y, _e80.z, (_e81.w * _e83.w));
    let _e90 = model;
    let _e100 = in_normal_1;
    frag_normal = (mat3x3<f32>(_e90[0].xyz, _e90[1].xyz, _e90[2].xyz) * _e100);
    let _e102 = world;
    frag_world_pos = _e102.xyz;
    let _e104 = model;
    if (determinant(mat3x3<f32>(_e104[0].xyz, _e104[1].xyz, _e104[2].xyz)) < 0f) {
        local = -1f;
    } else {
        local = 1f;
    }
    let _e121 = local;
    mirror = _e121;
    let _e123 = model;
    let _e133 = in_tangent_1;
    let _e135 = (mat3x3<f32>(_e123[0].xyz, _e123[1].xyz, _e123[2].xyz) * _e133.xyz);
    let _e136 = in_tangent_1;
    let _e138 = mirror;
    frag_tangent = vec4<f32>(_e135.x, _e135.y, _e135.z, (_e136.w * _e138));
    return;
}

@vertex
fn main(@location(0) in_position: vec3<f32>, @location(1) in_normal: vec3<f32>, @location(2) in_uv: vec2<f32>, @location(3) in_color: vec4<f32>, @location(4) in_tangent: vec4<f32>, @location(10) in_uv2_: vec2<f32>, @location(5) in_model0_: vec4<f32>, @location(6) in_model1_: vec4<f32>, @location(7) in_model2_: vec4<f32>, @location(8) in_model3_: vec4<f32>, @location(9) in_tint: vec4<f32>) -> VertexOutput {
    in_position_1 = in_position;
    in_normal_1 = in_normal;
    in_uv_1 = in_uv;
    in_color_1 = in_color;
    in_tangent_1 = in_tangent;
    in_uv2_1 = in_uv2_;
    in_model0_1 = in_model0_;
    in_model1_1 = in_model1_;
    in_model2_1 = in_model2_;
    in_model3_1 = in_model3_;
    in_tint_1 = in_tint;
    main_1();
    let _e62 = frag_uv;
    let _e64 = frag_color;
    let _e66 = frag_normal;
    let _e68 = frag_world_pos;
    let _e70 = frag_tangent;
    let _e72 = frag_uv2_;
    let _e74 = gl_Position;
    return VertexOutput(_e62, _e64, _e66, _e68, _e70, _e72, _e74);
}
