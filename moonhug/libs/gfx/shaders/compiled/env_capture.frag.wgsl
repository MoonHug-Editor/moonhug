diagnostic(off, derivative_uniformity);
struct Params {
    face_mode: vec4<f32>,
    sky_top: vec4<f32>,
    sky_horizon: vec4<f32>,
    ground: vec4<f32>,
    sun_dir: vec4<f32>,
    sun_color: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

const PI: f32 = 3.1415927f;

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var panorama_texture: texture_2d<f32>;
@group(2) @binding(1)
var panorama_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;

fn face_dir(face: i32, uv: vec2<f32>) -> vec3<f32> {
    var face_1: i32;
    var uv_1: vec2<f32>;
    var p: vec2<f32>;
    var d: vec3<f32>;

    face_1 = face;
    uv_1 = uv;
    let _e5 = uv_1;
    p = ((_e5 * 2f) - vec2(1f));
    let _e13 = face_1;
    if (_e13 == 0i) {
        let _e17 = p;
        let _e20 = p;
        d = vec3<f32>(1f, -(_e17.y), -(_e20.x));
    } else {
        let _e24 = face_1;
        if (_e24 == 1i) {
            let _e29 = p;
            let _e32 = p;
            d = vec3<f32>(-1f, -(_e29.y), _e32.x);
        } else {
            let _e35 = face_1;
            if (_e35 == 2i) {
                let _e38 = p;
                let _e41 = p;
                d = vec3<f32>(_e38.x, 1f, _e41.y);
            } else {
                let _e44 = face_1;
                if (_e44 == 3i) {
                    let _e47 = p;
                    let _e51 = p;
                    d = vec3<f32>(_e47.x, -1f, -(_e51.y));
                } else {
                    let _e55 = face_1;
                    if (_e55 == 4i) {
                        let _e58 = p;
                        let _e60 = p;
                        d = vec3<f32>(_e58.x, -(_e60.y), 1f);
                    } else {
                        let _e65 = p;
                        let _e68 = p;
                        d = vec3<f32>(-(_e65.x), -(_e68.y), -1f);
                    }
                }
            }
        }
    }
    let _e74 = d;
    return normalize(_e74);
}

fn basis(n: vec3<f32>, t: ptr<function, vec3<f32>>, b: ptr<function, vec3<f32>>) {
    var n_1: vec3<f32>;
    var local: vec3<f32>;
    var up: vec3<f32>;

    n_1 = n;
    let _e5 = n_1;
    if (abs(_e5.y) < 0.999f) {
        local = vec3<f32>(0f, 1f, 0f);
    } else {
        local = vec3<f32>(1f, 0f, 0f);
    }
    let _e19 = local;
    up = _e19;
    let _e21 = up;
    let _e22 = n_1;
    (*t) = normalize(cross(_e21, _e22));
    let _e25 = n_1;
    let _e26 = (*t);
    (*b) = cross(_e25, _e26);
    return;
}

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    var c_1: vec3<f32>;

    c_1 = c;
    let _e19 = c_1;
    let _e29 = c_1;
    let _e33 = c_1;
    return mix(pow(((_e19 + vec3(0.055f)) / vec3(1.055f)), vec3(2.4f)), (_e29 / vec3(12.92f)), select(vec3(0f), vec3(1f), (_e33 <= vec3(0.04045f))));
}

fn procedural(d_1: vec3<f32>) -> vec3<f32> {
    var d_2: vec3<f32>;
    var y: f32;
    var local_1: vec3<f32>;
    var c_2: vec3<f32>;
    var mu: f32;
    var above: f32;
    var edge: f32;

    d_2 = d_1;
    let _e19 = d_2;
    y = _e19.y;
    let _e22 = y;
    if (_e22 >= 0f) {
        let _e25 = global.sky_horizon;
        let _e27 = global.sky_top;
        let _e29 = y;
        local_1 = mix(_e25.xyz, _e27.xyz, vec3(pow(_e29, 0.45f)));
    } else {
        let _e34 = global.sky_horizon;
        let _e36 = global.ground;
        let _e38 = y;
        local_1 = mix(_e34.xyz, _e36.xyz, vec3(pow(min((-(_e38) * 4f), 1f), 0.5f)));
    }
    let _e49 = local_1;
    c_2 = _e49;
    let _e51 = d_2;
    let _e52 = global.sun_dir;
    mu = max(dot(_e51, _e52.xyz), 0f);
    let _e61 = y;
    above = smoothstep(-0.02f, 0.02f, _e61);
    let _e64 = c_2;
    let _e65 = global.sun_color;
    let _e68 = mu;
    let _e73 = mu;
    let _e79 = above;
    c_2 = (_e64 + ((_e65.xyz * ((0.06f * pow(_e68, 6f)) + (0.3f * pow(_e73, 96f)))) * _e79));
    let _e83 = global.sun_dir;
    edge = ((1f - _e83.w) * 0.3f);
    let _e89 = c_2;
    let _e90 = global.sun_color;
    let _e94 = global.sun_dir;
    let _e96 = edge;
    let _e98 = global.sun_dir;
    let _e100 = d_2;
    let _e101 = global.sun_dir;
    let _e106 = above;
    c_2 = (_e89 + (((_e90.xyz * 6f) * smoothstep((_e94.w - _e96), _e98.w, dot(_e100, _e101.xyz))) * _e106));
    let _e109 = c_2;
    return _e109;
}

fn panorama_color(d_3: vec3<f32>) -> vec3<f32> {
    var d_4: vec3<f32>;
    var u: f32;
    var v: f32;
    var c_3: vec3<f32>;
    var local_2: vec3<f32>;

    d_4 = d_3;
    let _e19 = d_4;
    let _e21 = d_4;
    let _e30 = global.face_mode;
    u = (((atan2(_e19.z, _e21.x) / 6.2831855f) + 0.5f) + (_e30.z / 6.2831855f));
    let _e38 = d_4;
    v = (acos(clamp(_e38.y, -1f, 1f)) / PI);
    let _e47 = u;
    let _e49 = v;
    let _e52 = textureSampleLevel(panorama_texture, panorama_sampler, vec2<f32>(fract(_e47), _e49), 0f);
    c_3 = _e52.xyz;
    let _e55 = global.sun_color;
    if (_e55.w > 0.5f) {
        let _e59 = c_3;
        local_2 = _e59;
    } else {
        let _e60 = c_3;
        let _e61 = srgb_to_linear(_e60);
        local_2 = _e61;
    }
    let _e63 = local_2;
    return _e63;
}

fn main_1() {
    var d_5: vec3<f32>;
    var mode: i32;
    var local_3: vec3<f32>;
    var local_4: vec3<f32>;
    var c_4: vec3<f32>;

    let _e17 = global.face_mode;
    let _e22 = frag_uv_1;
    let _e23 = face_dir(i32((_e17.x + 0.5f)), _e22);
    d_5 = _e23;
    let _e25 = global.face_mode;
    mode = i32((_e25.y + 0.5f));
    let _e31 = mode;
    if (_e31 == 0i) {
        let _e34 = d_5;
        let _e35 = procedural(_e34);
        local_4 = _e35;
    } else {
        let _e36 = mode;
        if (_e36 == 1i) {
            let _e39 = d_5;
            let _e40 = panorama_color(_e39);
            local_3 = _e40;
        } else {
            let _e41 = global.sky_top;
            local_3 = _e41.xyz;
        }
        let _e44 = local_3;
        local_4 = _e44;
    }
    let _e46 = local_4;
    c_4 = _e46;
    let _e48 = c_4;
    let _e49 = global.face_mode;
    let _e51 = (_e48 * _e49.w);
    out_color = vec4<f32>(_e51.x, _e51.y, _e51.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e25 = out_color;
    return FragmentOutput(_e25);
}
