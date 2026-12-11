diagnostic(off, derivative_uniformity);
struct Params {
    proj: mat4x4<f32>,
    inv_proj: mat4x4<f32>,
    view: mat4x4<f32>,
    reproject: mat4x4<f32>,
    params: vec4<f32>,
    params2_: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var depth_texture: texture_2d<f32>;
@group(2) @binding(1)
var depth_sampler: sampler;
@group(2) @binding(2)
var normals_texture: texture_2d<f32>;
@group(2) @binding(3)
var normals_sampler: sampler;
@group(2) @binding(4)
var scene_texture: texture_2d<f32>;
@group(2) @binding(5)
var scene_sampler: sampler;
@group(2) @binding(6)
var back_depth_texture: texture_2d<f32>;
@group(2) @binding(7)
var back_depth_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;
var<private> size: vec2<i32>;
var<private> gl_FragCoord_1: vec4<f32>;

fn unproject(p: vec2<i32>, d: f32) -> vec3<f32> {
    var p_1: vec2<i32>;
    var d_1: f32;
    var uv: vec2<f32>;
    var v: vec4<f32>;

    p_1 = p;
    d_1 = d;
    let _e27 = p_1;
    let _e32 = size;
    uv = ((vec2<f32>(_e27) + vec2(0.5f)) / vec2<f32>(_e32));
    let _e36 = global.inv_proj;
    let _e37 = uv;
    let _e44 = uv;
    let _e49 = d_1;
    v = (_e36 * vec4<f32>(((_e37.x * 2f) - 1f), (1f - (_e44.y * 2f)), _e49, 1f));
    let _e54 = v;
    let _e56 = v;
    return (_e54.xyz / vec3(_e56.w));
}

fn view_pos(p_2: vec2<i32>) -> vec3<f32> {
    var p_3: vec2<i32>;

    p_3 = p_2;
    let _e25 = p_3;
    let _e28 = size;
    p_3 = clamp(_e25, vec2(0i), (_e28 - vec2(1i)));
    let _e33 = p_3;
    let _e34 = p_3;
    let _e36 = textureLoad(depth_texture, _e34, 0i);
    let _e38 = unproject(_e33, _e36.x);
    return _e38;
}

fn inside(s: vec3<f32>, p_4: vec2<i32>) -> bool {
    var s_1: vec3<f32>;
    var p_5: vec2<i32>;
    var dz: f32;
    var b: f32;

    s_1 = s;
    p_5 = p_4;
    let _e27 = p_5;
    let _e30 = size;
    p_5 = clamp(_e27, vec2(0i), (_e30 - vec2(1i)));
    let _e35 = p_5;
    let _e36 = p_5;
    let _e38 = textureLoad(depth_texture, _e36, 0i);
    let _e40 = unproject(_e35, _e38.x);
    let _e42 = s_1;
    dz = (_e40.z - _e42.z);
    let _e46 = dz;
    if (_e46 <= 0f) {
        return false;
    }
    let _e50 = dz;
    let _e51 = global.params;
    if (_e50 < _e51.y) {
        return true;
    }
    let _e55 = global.params2_;
    if (_e55.y < 0.5f) {
        return false;
    }
    let _e60 = p_5;
    let _e62 = textureLoad(back_depth_texture, _e60, 0i);
    b = _e62.x;
    let _e65 = b;
    let _e68 = s_1;
    let _e70 = p_5;
    let _e71 = b;
    let _e72 = unproject(_e70, _e71);
    return ((_e65 < 1f) && (_e68.z >= _e72.z));
}

fn to_uv(p_6: vec3<f32>) -> vec2<f32> {
    var p_7: vec3<f32>;
    var c: vec4<f32>;

    p_7 = p_6;
    let _e25 = global.proj;
    let _e26 = p_7;
    c = (_e25 * vec4<f32>(_e26.x, _e26.y, _e26.z, 1f));
    let _e34 = c;
    let _e36 = c;
    let _e44 = c;
    let _e46 = c;
    return vec2<f32>((((_e34.x / _e36.w) * 0.5f) + 0.5f), (0.5f - ((_e44.y / _e46.w) * 0.5f)));
}

fn off_screen(uv_1: vec2<f32>) -> bool {
    var uv_2: vec2<f32>;

    uv_2 = uv_1;
    let _e25 = uv_2;
    let _e29 = uv_2;
    let _e34 = uv_2;
    let _e39 = uv_2;
    return ((((_e25.x < 0f) || (_e29.y < 0f)) || (_e34.x > 1f)) || (_e39.y > 1f));
}

fn main_1() {
    var px: vec2<i32>;
    var nw: vec3<f32>;
    var p_8: vec3<f32>;
    var n: vec3<f32>;
    var v_1: vec3<f32>;
    var r: vec3<f32>;
    var facing: f32;
    var max_dist: f32;
    var steps: i32;
    var t_max: f32;
    var noise: f32;
    var dt: f32;
    var t_prev: f32 = 0f;
    var t: f32 = 0f;
    var hit: bool = false;
    var i: i32 = 1i;
    var s_2: vec3<f32>;
    var uv_3: vec2<f32>;
    var lo: f32;
    var hi: f32;
    var i_1: i32 = 0i;
    var mid: f32;
    var m: vec3<f32>;
    var s_3: vec3<f32>;
    var uv_4: vec2<f32>;
    var hp: vec2<i32>;
    var hn: vec3<f32>;
    var e: vec2<f32>;
    var local: f32;
    var edge: f32;
    var reach: f32;
    var conf: f32;
    var pc: vec4<f32>;
    var puv: vec2<f32>;

    out_color = vec4(0f);
    let _e25 = global.params2_;
    if (_e25.x < 0.5f) {
        return;
    }
    let _e30 = textureDimensions(depth_texture, 0i);
    size = vec2<i32>(_e30);
    let _e32 = frag_uv_1;
    let _e33 = size;
    let _e39 = size;
    px = clamp(vec2<i32>((_e32 * vec2<f32>(_e33))), vec2(0i), (_e39 - vec2(1i)));
    let _e45 = px;
    let _e47 = textureLoad(depth_texture, _e45, 0i);
    if (_e47.x >= 1f) {
        return;
    }
    let _e51 = px;
    let _e53 = textureLoad(normals_texture, _e51, 0i);
    nw = _e53.xyz;
    let _e56 = nw;
    let _e57 = nw;
    if (dot(_e56, _e57) < 0.25f) {
        return;
    }
    let _e61 = px;
    let _e62 = view_pos(_e61);
    p_8 = _e62;
    let _e64 = global.view;
    let _e74 = nw;
    n = normalize((mat3x3<f32>(_e64[0].xyz, _e64[1].xyz, _e64[2].xyz) * normalize(_e74)));
    let _e79 = p_8;
    v_1 = normalize(-(_e79));
    let _e83 = v_1;
    let _e85 = n;
    r = reflect(-(_e83), _e85);
    let _e91 = r;
    let _e92 = v_1;
    facing = (1f - smoothstep(0f, 0.6f, dot(_e91, _e92)));
    let _e97 = facing;
    if (_e97 <= 0f) {
        return;
    }
    let _e100 = global.params;
    max_dist = _e100.x;
    let _e103 = global.params;
    steps = i32((_e103.z + 0.5f));
    let _e109 = max_dist;
    t_max = _e109;
    let _e111 = r;
    if (_e111.z > 0f) {
        let _e115 = t_max;
        let _e118 = p_8;
        let _e121 = r;
        t_max = min(_e115, ((-0.05f - _e118.z) / _e121.z));
    }
    let _e125 = t_max;
    if (_e125 <= 0f) {
        return;
    }
    let _e130 = gl_FragCoord_1;
    noise = fract((52.982918f * fract(dot(_e130.xy, vec2<f32>(0.06711056f, 0.00583715f)))));
    let _e140 = t_max;
    let _e141 = steps;
    dt = (_e140 / f32(_e141));
    loop {
        let _e153 = i;
        let _e154 = steps;
        if !((_e153 <= _e154)) {
            break;
        }
        {
            let _e160 = dt;
            let _e161 = i;
            let _e163 = noise;
            t = (_e160 * (f32(_e161) + _e163));
            let _e166 = p_8;
            let _e167 = r;
            let _e168 = t;
            s_2 = (_e166 + (_e167 * _e168));
            let _e172 = s_2;
            let _e173 = to_uv(_e172);
            uv_3 = _e173;
            let _e175 = uv_3;
            let _e176 = off_screen(_e175);
            if _e176 {
                return;
            }
            let _e177 = s_2;
            let _e178 = uv_3;
            let _e179 = size;
            let _e183 = inside(_e177, vec2<i32>((_e178 * vec2<f32>(_e179))));
            if _e183 {
                {
                    hit = true;
                    break;
                }
            }
            let _e185 = t;
            t_prev = _e185;
        }
        continuing {
            let _e157 = i;
            i = (_e157 + 1i);
        }
    }
    let _e186 = hit;
    if !(_e186) {
        return;
    }
    let _e188 = t_prev;
    lo = _e188;
    let _e190 = t;
    hi = _e190;
    loop {
        let _e194 = i_1;
        if !((_e194 < 5i)) {
            break;
        }
        {
            let _e202 = lo;
            let _e203 = hi;
            mid = (0.5f * (_e202 + _e203));
            let _e207 = p_8;
            let _e208 = r;
            let _e209 = mid;
            m = (_e207 + (_e208 * _e209));
            let _e213 = m;
            let _e214 = to_uv(_e213);
            let _e215 = size;
            let _e219 = view_pos(vec2<i32>((_e214 * vec2<f32>(_e215))));
            let _e221 = m;
            if ((_e219.z - _e221.z) > 0f) {
                let _e226 = mid;
                hi = _e226;
            } else {
                let _e227 = mid;
                lo = _e227;
            }
        }
        continuing {
            let _e198 = i_1;
            i_1 = (_e198 + 1i);
        }
    }
    let _e228 = p_8;
    let _e229 = r;
    let _e230 = hi;
    s_3 = (_e228 + (_e229 * _e230));
    let _e234 = s_3;
    let _e235 = to_uv(_e234);
    uv_4 = _e235;
    let _e237 = uv_4;
    let _e238 = size;
    let _e244 = size;
    hp = clamp(vec2<i32>((_e237 * vec2<f32>(_e238))), vec2(0i), (_e244 - vec2(1i)));
    let _e250 = s_3;
    let _e251 = hp;
    let _e252 = inside(_e250, _e251);
    if !(_e252) {
        return;
    }
    let _e254 = hp;
    let _e256 = textureLoad(normals_texture, _e254, 0i);
    hn = _e256.xyz;
    let _e259 = hn;
    let _e260 = hn;
    let _e264 = global.view;
    let _e274 = hn;
    let _e277 = r;
    if ((dot(_e259, _e260) > 0.25f) && (dot((mat3x3<f32>(_e264[0].xyz, _e264[1].xyz, _e264[2].xyz) * normalize(_e274)), _e277) > 0f)) {
        return;
    }
    let _e282 = uv_4;
    let _e284 = uv_4;
    e = min(_e282, (vec2(1f) - _e284));
    let _e289 = global.params;
    if (_e289.w > 0f) {
        let _e294 = global.params;
        let _e296 = e;
        let _e298 = e;
        local = smoothstep(0f, _e294.w, min(_e296.x, _e298.y));
    } else {
        local = 1f;
    }
    let _e304 = local;
    edge = _e304;
    let _e309 = hi;
    let _e310 = max_dist;
    reach = (1f - smoothstep(0.7f, 1f, (_e309 / _e310)));
    let _e315 = facing;
    let _e316 = edge;
    let _e318 = reach;
    conf = ((_e315 * _e316) * _e318);
    let _e321 = global.reproject;
    let _e322 = s_3;
    pc = (_e321 * vec4<f32>(_e322.x, _e322.y, _e322.z, 1f));
    let _e330 = pc;
    if (_e330.w <= 0f) {
        return;
    }
    let _e334 = pc;
    let _e336 = pc;
    let _e344 = pc;
    let _e346 = pc;
    puv = vec2<f32>((((_e334.x / _e336.w) * 0.5f) + 0.5f), (0.5f - ((_e344.y / _e346.w) * 0.5f)));
    let _e354 = puv;
    let _e355 = off_screen(_e354);
    if _e355 {
        return;
    }
    let _e356 = puv;
    let _e358 = textureSampleLevel(scene_texture, scene_sampler, _e356, 0f);
    let _e360 = conf;
    let _e361 = (_e358.xyz * _e360);
    let _e362 = conf;
    out_color = vec4<f32>(_e361.x, _e361.y, _e361.z, _e362);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @builtin(position) gl_FragCoord: vec4<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    gl_FragCoord_1 = gl_FragCoord;
    main_1();
    let _e39 = out_color;
    return FragmentOutput(_e39);
}
