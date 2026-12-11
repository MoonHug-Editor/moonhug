diagnostic(off, derivative_uniformity);
struct Params {
    face_lod: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

const PI: f32 = 3.1415927f;

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var source_texture: texture_cube<f32>;
@group(2) @binding(1)
var source_sampler: sampler;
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

fn main_1() {
    var n_2: vec3<f32>;
    var t_1: vec3<f32>;
    var b_1: vec3<f32>;
    var sum: vec3<f32> = vec3(0f);
    var count: f32 = 0f;
    var step_phi: f32 = 0.1308997f;
    var step_theta: f32 = 0.09817477f;
    var i: i32 = 0i;
    var phi: f32;
    var j: i32;
    var theta: f32;
    var l: vec3<f32>;

    let _e7 = global.face_lod;
    let _e12 = frag_uv_1;
    let _e13 = face_dir(i32((_e7.x + 0.5f)), _e12);
    n_2 = _e13;
    let _e17 = n_2;
    basis(_e17, (&t_1), (&b_1));
    loop {
        let _e41 = i;
        if !((_e41 < 48i)) {
            break;
        }
        {
            let _e48 = i;
            let _e52 = step_phi;
            phi = ((f32(_e48) + 0.5f) * _e52);
            j = 0i;
            loop {
                let _e57 = j;
                if !((_e57 < 16i)) {
                    break;
                }
                {
                    let _e64 = j;
                    let _e68 = step_theta;
                    theta = ((f32(_e64) + 0.5f) * _e68);
                    let _e71 = t_1;
                    let _e72 = theta;
                    let _e74 = phi;
                    let _e78 = b_1;
                    let _e79 = theta;
                    let _e81 = phi;
                    let _e86 = n_2;
                    let _e87 = theta;
                    l = (((_e71 * (sin(_e72) * cos(_e74))) + (_e78 * (sin(_e79) * sin(_e81)))) + (_e86 * cos(_e87)));
                    let _e92 = sum;
                    let _e93 = l;
                    let _e94 = global.face_lod;
                    let _e96 = textureSampleLevel(source_texture, source_sampler, _e93, _e94.y);
                    let _e98 = theta;
                    let _e101 = theta;
                    sum = (_e92 + ((_e96.xyz * cos(_e98)) * sin(_e101)));
                    let _e105 = count;
                    count = (_e105 + 1f);
                }
                continuing {
                    let _e61 = j;
                    j = (_e61 + 1i);
                }
            }
        }
        continuing {
            let _e45 = i;
            i = (_e45 + 1i);
        }
    }
    let _e108 = sum;
    let _e110 = count;
    let _e112 = ((PI * _e108) / vec3(_e110));
    out_color = vec4<f32>(_e112.x, _e112.y, _e112.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e15 = out_color;
    return FragmentOutput(_e15);
}
