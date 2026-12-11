diagnostic(off, derivative_uniformity);
struct Params {
    reproject: mat4x4<f32>,
    params: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var current_texture: texture_2d<f32>;
@group(2) @binding(1)
var current_sampler: sampler;
@group(2) @binding(2)
var history_texture: texture_2d<f32>;
@group(2) @binding(3)
var history_sampler: sampler;
@group(2) @binding(4)
var depth_texture: texture_2d<f32>;
@group(2) @binding(5)
var depth_sampler: sampler;
@group(2) @binding(6)
var motion_texture: texture_2d<f32>;
@group(2) @binding(7)
var motion_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;

fn to_ycocg(c: vec3<f32>) -> vec3<f32> {
    var c_1: vec3<f32>;

    c_1 = c;
    let _e17 = c_1;
    let _e21 = c_1;
    let _e26 = c_1;
    let _e31 = c_1;
    let _e35 = c_1;
    let _e41 = c_1;
    let _e45 = c_1;
    let _e50 = c_1;
    return vec3<f32>((((0.25f * _e17.x) + (0.5f * _e21.y)) + (0.25f * _e26.z)), ((0.5f * _e31.x) - (0.5f * _e35.z)), (((-0.25f * _e41.x) + (0.5f * _e45.y)) - (0.25f * _e50.z)));
}

fn from_ycocg(c_2: vec3<f32>) -> vec3<f32> {
    var c_3: vec3<f32>;

    c_3 = c_2;
    let _e16 = c_3;
    let _e18 = c_3;
    let _e21 = c_3;
    let _e24 = c_3;
    let _e26 = c_3;
    let _e29 = c_3;
    let _e31 = c_3;
    let _e34 = c_3;
    return vec3<f32>(((_e16.x + _e18.y) - _e21.z), (_e24.x + _e26.z), ((_e29.x - _e31.y) - _e34.z));
}

fn luma(c_4: vec3<f32>) -> f32 {
    var c_5: vec3<f32>;

    c_5 = c_4;
    let _e16 = c_5;
    return dot(_e16, vec3<f32>(0.2126f, 0.7152f, 0.0722f));
}

fn history_catmull_rom(uv: vec2<f32>, size: vec2<f32>) -> vec3<f32> {
    var uv_1: vec2<f32>;
    var size_1: vec2<f32>;
    var pos: vec2<f32>;
    var p1_: vec2<f32>;
    var f: vec2<f32>;
    var w0_: vec2<f32>;
    var w1_: vec2<f32>;
    var w2_: vec2<f32>;
    var w3_: vec2<f32>;
    var w12_: vec2<f32>;
    var p0_: vec2<f32>;
    var p3_: vec2<f32>;
    var p12_: vec2<f32>;
    var c_6: vec3<f32>;
    var w: f32;

    uv_1 = uv;
    size_1 = size;
    let _e18 = uv_1;
    let _e19 = size_1;
    pos = (_e18 * _e19);
    let _e22 = pos;
    p1_ = (floor((_e22 - vec2(0.5f))) + vec2(0.5f));
    let _e31 = pos;
    let _e32 = p1_;
    f = (_e31 - _e32);
    let _e35 = f;
    let _e38 = f;
    let _e41 = f;
    w0_ = (_e35 * (vec2(-0.5f) + (_e38 * (vec2(1f) - (0.5f * _e41)))));
    let _e51 = f;
    let _e52 = f;
    let _e57 = f;
    w1_ = (vec2(1f) + ((_e51 * _e52) * (vec2(-2.5f) + (1.5f * _e57))));
    let _e65 = f;
    let _e67 = f;
    let _e70 = f;
    w2_ = (_e65 * (vec2(0.5f) + (_e67 * (vec2(2f) - (1.5f * _e70)))));
    let _e79 = f;
    let _e80 = f;
    let _e85 = f;
    w3_ = ((_e79 * _e80) * (vec2(-0.5f) + (0.5f * _e85)));
    let _e91 = w1_;
    let _e92 = w2_;
    w12_ = (_e91 + _e92);
    let _e95 = p1_;
    let _e99 = size_1;
    p0_ = ((_e95 - vec2(1f)) / _e99);
    let _e102 = p1_;
    let _e106 = size_1;
    p3_ = ((_e102 + vec2(2f)) / _e106);
    let _e109 = p1_;
    let _e110 = w2_;
    let _e111 = w12_;
    let _e114 = size_1;
    p12_ = ((_e109 + (_e110 / _e111)) / _e114);
    let _e117 = p12_;
    let _e119 = p0_;
    let _e123 = textureSampleLevel(history_texture, history_sampler, vec2<f32>(_e117.x, _e119.y), 0f);
    let _e125 = w12_;
    let _e127 = w0_;
    let _e131 = p0_;
    let _e133 = p12_;
    let _e137 = textureSampleLevel(history_texture, history_sampler, vec2<f32>(_e131.x, _e133.y), 0f);
    let _e139 = w0_;
    let _e141 = w12_;
    let _e146 = p12_;
    let _e148 = textureSampleLevel(history_texture, history_sampler, _e146, 0f);
    let _e150 = w12_;
    let _e152 = w12_;
    let _e157 = p3_;
    let _e159 = p12_;
    let _e163 = textureSampleLevel(history_texture, history_sampler, vec2<f32>(_e157.x, _e159.y), 0f);
    let _e165 = w3_;
    let _e167 = w12_;
    let _e172 = p12_;
    let _e174 = p3_;
    let _e178 = textureSampleLevel(history_texture, history_sampler, vec2<f32>(_e172.x, _e174.y), 0f);
    let _e180 = w12_;
    let _e182 = w3_;
    c_6 = (((((_e123.xyz * (_e125.x * _e127.y)) + (_e137.xyz * (_e139.x * _e141.y))) + (_e148.xyz * (_e150.x * _e152.y))) + (_e163.xyz * (_e165.x * _e167.y))) + (_e178.xyz * (_e180.x * _e182.y)));
    let _e188 = w12_;
    let _e190 = w0_;
    let _e193 = w0_;
    let _e195 = w12_;
    let _e199 = w12_;
    let _e201 = w12_;
    let _e205 = w3_;
    let _e207 = w12_;
    let _e211 = w12_;
    let _e213 = w3_;
    w = (((((_e188.x * _e190.y) + (_e193.x * _e195.y)) + (_e199.x * _e201.y)) + (_e205.x * _e207.y)) + (_e211.x * _e213.y));
    let _e218 = c_6;
    let _e219 = w;
    return max((_e218 / vec3(_e219)), vec3(0f));
}

fn clip_to_box(c_7: vec3<f32>, lo: vec3<f32>, hi: vec3<f32>) -> vec3<f32> {
    var c_8: vec3<f32>;
    var lo_1: vec3<f32>;
    var hi_1: vec3<f32>;
    var centre: vec3<f32>;
    var half_size: vec3<f32>;
    var d: vec3<f32>;
    var unit: vec3<f32>;
    var m: f32;
    var local: vec3<f32>;

    c_8 = c_7;
    lo_1 = lo;
    hi_1 = hi;
    let _e21 = lo_1;
    let _e22 = hi_1;
    centre = (0.5f * (_e21 + _e22));
    let _e27 = hi_1;
    let _e28 = lo_1;
    half_size = max((0.5f * (_e27 - _e28)), vec3(0.00001f));
    let _e35 = c_8;
    let _e36 = centre;
    d = (_e35 - _e36);
    let _e39 = d;
    let _e40 = half_size;
    unit = abs((_e39 / _e40));
    let _e44 = unit;
    let _e46 = unit;
    let _e48 = unit;
    m = max(_e44.x, max(_e46.y, _e48.z));
    let _e53 = m;
    if (_e53 > 1f) {
        let _e56 = centre;
        let _e57 = d;
        let _e58 = m;
        local = (_e56 + (_e57 / vec3(_e58)));
    } else {
        let _e62 = c_8;
        local = _e62;
    }
    let _e64 = local;
    return _e64;
}

fn main_1() {
    var size_2: vec2<i32>;
    var p: vec2<i32>;
    var cur: vec3<f32>;
    var m1_: vec3<f32> = vec3(0f);
    var m2_: vec3<f32> = vec3(0f);
    var nearest: f32 = 1f;
    var nearest_p: vec2<i32>;
    var y: i32 = -1i;
    var x: i32;
    var q: vec2<i32>;
    var c_9: vec3<f32>;
    var d_1: f32;
    var texel: vec2<f32>;
    var uv_2: vec2<f32>;
    var local_1: vec4<f32>;
    var moved: vec4<f32>;
    var prev_uv: vec2<f32>;
    var behind: bool = false;
    var nearest_uv: vec2<f32>;
    var prev: vec4<f32>;
    var mean: vec3<f32>;
    var sigma: vec3<f32>;
    var hist: vec3<f32>;
    var speed: f32;
    var blend: f32;
    var wc: f32;
    var wh: f32;

    let _e15 = textureDimensions(current_texture, 0i);
    size_2 = vec2<i32>(_e15);
    let _e18 = frag_uv_1;
    let _e19 = size_2;
    let _e25 = size_2;
    p = clamp(vec2<i32>((_e18 * vec2<f32>(_e19))), vec2(0i), (_e25 - vec2(1i)));
    let _e31 = p;
    let _e33 = textureLoad(current_texture, _e31, 0i);
    cur = _e33.xyz;
    let _e44 = p;
    nearest_p = _e44;
    loop {
        let _e49 = y;
        if !((_e49 <= 1i)) {
            break;
        }
        {
            x = -1i;
            loop {
                let _e59 = x;
                if !((_e59 <= 1i)) {
                    break;
                }
                {
                    let _e66 = p;
                    let _e67 = x;
                    let _e68 = y;
                    let _e73 = size_2;
                    q = clamp((_e66 + vec2<i32>(_e67, _e68)), vec2(0i), (_e73 - vec2(1i)));
                    let _e79 = q;
                    let _e81 = textureLoad(current_texture, _e79, 0i);
                    let _e83 = to_ycocg(_e81.xyz);
                    c_9 = _e83;
                    let _e85 = m1_;
                    let _e86 = c_9;
                    m1_ = (_e85 + _e86);
                    let _e88 = m2_;
                    let _e89 = c_9;
                    let _e90 = c_9;
                    m2_ = (_e88 + (_e89 * _e90));
                    let _e93 = q;
                    let _e95 = textureLoad(depth_texture, _e93, 0i);
                    d_1 = _e95.x;
                    let _e98 = d_1;
                    let _e99 = nearest;
                    if (_e98 < _e99) {
                        {
                            let _e101 = d_1;
                            nearest = _e101;
                            let _e102 = q;
                            nearest_p = _e102;
                        }
                    }
                }
                continuing {
                    let _e63 = x;
                    x = (_e63 + 1i);
                }
            }
        }
        continuing {
            let _e53 = y;
            y = (_e53 + 1i);
        }
    }
    let _e103 = global.params;
    if (_e103.y < 0.5f) {
        {
            let _e107 = cur;
            out_color = vec4<f32>(_e107.x, _e107.y, _e107.z, 1f);
            return;
        }
    }
    let _e114 = size_2;
    texel = (vec2(1f) / vec2<f32>(_e114));
    let _e119 = p;
    let _e124 = texel;
    uv_2 = ((vec2<f32>(_e119) + vec2(0.5f)) * _e124);
    let _e127 = global.params;
    if (_e127.z > 0.5f) {
        let _e131 = nearest_p;
        let _e133 = textureLoad(motion_texture, _e131, 0i);
        local_1 = _e133;
    } else {
        local_1 = vec4(0f);
    }
    let _e137 = local_1;
    moved = _e137;
    let _e142 = moved;
    if (_e142.w > 0.5f) {
        {
            let _e146 = uv_2;
            let _e147 = moved;
            prev_uv = (_e146 - _e147.xy);
        }
    } else {
        {
            let _e150 = nearest_p;
            let _e155 = texel;
            nearest_uv = ((vec2<f32>(_e150) + vec2(0.5f)) * _e155);
            let _e158 = global.reproject;
            let _e159 = nearest_uv;
            let _e166 = nearest_uv;
            let _e171 = nearest;
            prev = (_e158 * vec4<f32>(((_e159.x * 2f) - 1f), (1f - (_e166.y * 2f)), _e171, 1f));
            let _e176 = prev;
            let _e178 = prev;
            let _e186 = prev;
            let _e188 = prev;
            let _e195 = uv_2;
            let _e196 = nearest_uv;
            prev_uv = (vec2<f32>((((_e176.x / _e178.w) * 0.5f) + 0.5f), (0.5f - ((_e186.y / _e188.w) * 0.5f))) + (_e195 - _e196));
            let _e199 = prev;
            behind = (_e199.w <= 0f);
        }
    }
    let _e203 = behind;
    let _e204 = prev_uv;
    let _e209 = prev_uv;
    let _e214 = prev_uv;
    let _e219 = prev_uv;
    if ((((_e203 || (_e204.x < 0f)) || (_e209.y < 0f)) || (_e214.x > 1f)) || (_e219.y > 1f)) {
        {
            let _e224 = cur;
            out_color = vec4<f32>(_e224.x, _e224.y, _e224.z, 1f);
            return;
        }
    }
    let _e230 = m1_;
    mean = (_e230 / vec3(9f));
    let _e235 = m2_;
    let _e239 = mean;
    let _e240 = mean;
    sigma = sqrt(max(((_e235 / vec3(9f)) - (_e239 * _e240)), vec3(0f)));
    let _e248 = prev_uv;
    let _e249 = size_2;
    let _e251 = history_catmull_rom(_e248, vec2<f32>(_e249));
    hist = _e251;
    let _e253 = hist;
    let _e254 = to_ycocg(_e253);
    let _e255 = mean;
    let _e257 = sigma;
    let _e260 = mean;
    let _e262 = sigma;
    let _e265 = clip_to_box(_e254, (_e255 - (1.25f * _e257)), (_e260 + (1.25f * _e262)));
    let _e266 = from_ycocg(_e265);
    hist = _e266;
    let _e267 = prev_uv;
    let _e268 = uv_2;
    let _e270 = size_2;
    speed = length(((_e267 - _e268) * vec2<f32>(_e270)));
    let _e275 = global.params;
    let _e277 = global.params;
    let _e281 = speed;
    blend = mix(_e275.x, max(_e277.x, 0.25f), clamp((_e281 / 4f), 0f, 1f));
    let _e289 = blend;
    let _e291 = cur;
    let _e292 = luma(_e291);
    wc = (_e289 / (1f + _e292));
    let _e297 = blend;
    let _e300 = hist;
    let _e301 = luma(_e300);
    wh = ((1f - _e297) / (1f + _e301));
    let _e305 = cur;
    let _e306 = wc;
    let _e308 = hist;
    let _e309 = wh;
    let _e312 = wc;
    let _e313 = wh;
    let _e316 = (((_e305 * _e306) + (_e308 * _e309)) / vec3((_e312 + _e313)));
    out_color = vec4<f32>(_e316.x, _e316.y, _e316.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e27 = out_color;
    return FragmentOutput(_e27);
}
