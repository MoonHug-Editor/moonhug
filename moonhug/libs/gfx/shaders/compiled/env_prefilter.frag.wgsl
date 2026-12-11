diagnostic(off, derivative_uniformity);
struct Params {
    face_rough: vec4<f32>,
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

fn radical_inverse(bits: u32) -> f32 {
    var bits_1: u32;

    bits_1 = bits;
    let _e9 = bits_1;
    let _e12 = bits_1;
    bits_1 = ((_e9 << 16u) | (_e12 >> 16u));
    let _e16 = bits_1;
    let _e21 = bits_1;
    bits_1 = (((_e16 & 1431655765u) << 1u) | ((_e21 & 2863311530u) >> 1u));
    let _e27 = bits_1;
    let _e32 = bits_1;
    bits_1 = (((_e27 & 858993459u) << 2u) | ((_e32 & 3435973836u) >> 2u));
    let _e38 = bits_1;
    let _e43 = bits_1;
    bits_1 = (((_e38 & 252645135u) << 4u) | ((_e43 & 4042322160u) >> 4u));
    let _e49 = bits_1;
    let _e54 = bits_1;
    bits_1 = (((_e49 & 16711935u) << 8u) | ((_e54 & 4278255360u) >> 8u));
    let _e60 = bits_1;
    return (f32(_e60) * 0.00000000023283064f);
}

fn main_1() {
    var n_2: vec3<f32>;
    var roughness: f32;
    var a: f32;
    var t_1: vec3<f32>;
    var b_1: vec3<f32>;
    var count: u32;
    var texel_sa: f32;
    var sum: vec3<f32> = vec3(0f);
    var weight: f32 = 0f;
    var i: u32 = 0u;
    var xi: vec2<f32>;
    var phi: f32;
    var cos_t: f32;
    var sin_t: f32;
    var h: vec3<f32>;
    var l: vec3<f32>;
    var NoL: f32;
    var NoH: f32;
    var a2_: f32;
    var f: f32;
    var D: f32;
    var pdf: f32;
    var sample_sa: f32;
    var mip: f32;

    let _e7 = global.face_rough;
    let _e12 = frag_uv_1;
    let _e13 = face_dir(i32((_e7.x + 0.5f)), _e12);
    n_2 = _e13;
    let _e15 = global.face_rough;
    roughness = _e15.y;
    let _e18 = roughness;
    if (_e18 < 0.001f) {
        {
            let _e21 = n_2;
            let _e23 = textureSampleLevel(source_texture, source_sampler, _e21, 0f);
            let _e24 = _e23.xyz;
            out_color = vec4<f32>(_e24.x, _e24.y, _e24.z, 1f);
            return;
        }
    }
    let _e30 = roughness;
    let _e31 = roughness;
    a = (_e30 * _e31);
    let _e36 = n_2;
    basis(_e36, (&t_1), (&b_1));
    let _e41 = global.face_rough;
    count = u32(_e41.w);
    let _e49 = global.face_rough;
    let _e52 = global.face_rough;
    texel_sa = (12.566371f / ((6f * _e49.z) * _e52.z));
    loop {
        let _e64 = i;
        let _e65 = count;
        if !((_e64 < _e65)) {
            break;
        }
        {
            let _e71 = i;
            let _e73 = count;
            let _e76 = i;
            let _e77 = radical_inverse(_e76);
            xi = vec2<f32>((f32(_e71) / f32(_e73)), _e77);
            let _e83 = xi;
            phi = (6.2831855f * _e83.x);
            let _e88 = xi;
            let _e92 = a;
            let _e93 = a;
            let _e97 = xi;
            cos_t = sqrt(((1f - _e88.y) / (1f + (((_e92 * _e93) - 1f) * _e97.y))));
            let _e105 = cos_t;
            let _e106 = cos_t;
            sin_t = sqrt((1f - (_e105 * _e106)));
            let _e111 = t_1;
            let _e112 = sin_t;
            let _e113 = phi;
            let _e117 = b_1;
            let _e118 = sin_t;
            let _e119 = phi;
            let _e124 = n_2;
            let _e125 = cos_t;
            h = normalize((((_e111 * (_e112 * cos(_e113))) + (_e117 * (_e118 * sin(_e119)))) + (_e124 * _e125)));
            let _e131 = n_2;
            let _e132 = h;
            let _e135 = h;
            let _e137 = n_2;
            l = normalize((((2f * dot(_e131, _e132)) * _e135) - _e137));
            let _e141 = n_2;
            let _e142 = l;
            NoL = dot(_e141, _e142);
            let _e145 = NoL;
            if (_e145 <= 0f) {
                continue;
            }
            let _e148 = n_2;
            let _e149 = h;
            NoH = max(dot(_e148, _e149), 0f);
            let _e154 = a;
            let _e155 = a;
            a2_ = (_e154 * _e155);
            let _e158 = NoH;
            let _e159 = a2_;
            let _e161 = NoH;
            let _e163 = NoH;
            f = ((((_e158 * _e159) - _e161) * _e163) + 1f);
            let _e168 = a2_;
            let _e169 = f;
            let _e171 = f;
            D = (_e168 / ((PI * _e169) * _e171));
            let _e175 = D;
            pdf = ((_e175 * 0.25f) + 0.0001f);
            let _e182 = count;
            let _e184 = pdf;
            sample_sa = (1f / (f32(_e182) * _e184));
            let _e189 = sample_sa;
            let _e190 = texel_sa;
            mip = max(((0.5f * log2((_e189 / _e190))) + 1f), 0f);
            let _e199 = sum;
            let _e200 = l;
            let _e201 = mip;
            let _e202 = textureSampleLevel(source_texture, source_sampler, _e200, _e201);
            let _e204 = NoL;
            sum = (_e199 + (_e202.xyz * _e204));
            let _e207 = weight;
            let _e208 = NoL;
            weight = (_e207 + _e208);
        }
        continuing {
            let _e68 = i;
            i = (_e68 + 1u);
        }
    }
    let _e210 = sum;
    let _e211 = weight;
    let _e215 = (_e210 / vec3(max(_e211, 0.0001f)));
    out_color = vec4<f32>(_e215.x, _e215.y, _e215.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e15 = out_color;
    return FragmentOutput(_e15);
}
