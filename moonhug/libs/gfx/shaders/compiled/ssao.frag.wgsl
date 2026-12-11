diagnostic(off, derivative_uniformity);
struct Params {
    proj: mat4x4<f32>,
    inv_proj: mat4x4<f32>,
    params: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_ao: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_ao: vec4<f32>;
@group(2) @binding(0)
var depth_texture: texture_2d<f32>;
@group(2) @binding(1)
var depth_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;
var<private> size: vec2<i32>;
var<private> gl_FragCoord_1: vec4<f32>;

fn view_pos(p: vec2<i32>) -> vec3<f32> {
    var p_1: vec2<i32>;
    var d: f32;
    var uv: vec2<f32>;
    var v: vec4<f32>;

    p_1 = p;
    let _e13 = p_1;
    let _e16 = size;
    p_1 = clamp(_e13, vec2(0i), (_e16 - vec2(1i)));
    let _e21 = p_1;
    let _e23 = textureLoad(depth_texture, _e21, 0i);
    d = _e23.x;
    let _e26 = p_1;
    let _e31 = size;
    uv = ((vec2<f32>(_e26) + vec2(0.5f)) / vec2<f32>(_e31));
    let _e35 = global.inv_proj;
    let _e36 = uv;
    let _e43 = uv;
    let _e48 = d;
    v = (_e35 * vec4<f32>(((_e36.x * 2f) - 1f), (1f - (_e43.y * 2f)), _e48, 1f));
    let _e53 = v;
    let _e55 = v;
    return (_e53.xyz / vec3(_e55.w));
}

fn main_1() {
    var p_2: vec2<i32>;
    var c: vec3<f32>;
    var l: vec3<f32>;
    var r: vec3<f32>;
    var u: vec3<f32>;
    var b: vec3<f32>;
    var local: vec3<f32>;
    var dx: vec3<f32>;
    var local_1: vec3<f32>;
    var dy: vec3<f32>;
    var n: vec3<f32>;
    var noise: f32;
    var angle: f32;
    var rnd: vec3<f32>;
    var local_2: vec3<f32>;
    var t: vec3<f32>;
    var tbn: mat3x3<f32>;
    var radius: f32;
    var count: i32;
    var occluded: f32 = 0f;
    var i: i32 = 0i;
    var fi: f32;
    var z: f32;
    var ring: f32;
    var phi: f32;
    var h: vec3<f32>;
    var scale: f32;
    var s: vec3<f32>;
    var clip: vec4<f32>;
    var uv_1: vec2<f32>;
    var scene_z: f32;
    var reach: f32;
    var local_3: f32;
    var open: f32;

    let _e12 = textureDimensions(depth_texture, 0i);
    size = vec2<i32>(_e12);
    let _e14 = frag_uv_1;
    let _e15 = size;
    let _e21 = size;
    p_2 = clamp(vec2<i32>((_e14 * vec2<f32>(_e15))), vec2(0i), (_e21 - vec2(1i)));
    let _e27 = p_2;
    let _e29 = textureLoad(depth_texture, _e27, 0i);
    if (_e29.x >= 1f) {
        {
            out_ao = vec4<f32>(1f, 10000f, 0f, 1f);
            return;
        }
    }
    let _e38 = p_2;
    let _e39 = view_pos(_e38);
    c = _e39;
    let _e41 = p_2;
    let _e46 = view_pos((_e41 - vec2<i32>(1i, 0i)));
    l = _e46;
    let _e48 = p_2;
    let _e53 = view_pos((_e48 + vec2<i32>(1i, 0i)));
    r = _e53;
    let _e55 = p_2;
    let _e60 = view_pos((_e55 - vec2<i32>(0i, 1i)));
    u = _e60;
    let _e62 = p_2;
    let _e67 = view_pos((_e62 + vec2<i32>(0i, 1i)));
    b = _e67;
    let _e69 = r;
    let _e71 = c;
    let _e75 = c;
    let _e77 = l;
    if (abs((_e69.z - _e71.z)) < abs((_e75.z - _e77.z))) {
        let _e82 = r;
        let _e83 = c;
        local = (_e82 - _e83);
    } else {
        let _e85 = c;
        let _e86 = l;
        local = (_e85 - _e86);
    }
    let _e89 = local;
    dx = _e89;
    let _e91 = b;
    let _e93 = c;
    let _e97 = c;
    let _e99 = u;
    if (abs((_e91.z - _e93.z)) < abs((_e97.z - _e99.z))) {
        let _e104 = b;
        let _e105 = c;
        local_1 = (_e104 - _e105);
    } else {
        let _e107 = c;
        let _e108 = u;
        local_1 = (_e107 - _e108);
    }
    let _e111 = local_1;
    dy = _e111;
    let _e113 = dy;
    let _e114 = dx;
    n = normalize(cross(_e113, _e114));
    let _e118 = n;
    let _e119 = c;
    if (dot(_e118, -(_e119)) < 0f) {
        let _e124 = n;
        n = -(_e124);
    }
    let _e128 = gl_FragCoord_1;
    noise = fract((52.982918f * fract(dot(_e128.xy, vec2<f32>(0.06711056f, 0.00583715f)))));
    let _e138 = noise;
    angle = (_e138 * 6.2831855f);
    let _e142 = angle;
    let _e144 = angle;
    rnd = vec3<f32>(cos(_e142), sin(_e144), 0f);
    let _e149 = rnd;
    let _e150 = n;
    if (abs(dot(_e149, _e150)) > 0.99f) {
        let _e159 = n;
        let _e160 = n;
        local_2 = (vec3<f32>(0f, 1f, 0f) - (_e159 * _e160.y));
    } else {
        let _e164 = rnd;
        let _e165 = n;
        let _e166 = rnd;
        let _e167 = n;
        local_2 = (_e164 - (_e165 * dot(_e166, _e167)));
    }
    let _e172 = local_2;
    t = normalize(_e172);
    let _e175 = t;
    let _e176 = n;
    let _e177 = t;
    let _e178 = cross(_e176, _e177);
    let _e179 = n;
    tbn = mat3x3<f32>(vec3<f32>(_e175.x, _e175.y, _e175.z), vec3<f32>(_e178.x, _e178.y, _e178.z), vec3<f32>(_e179.x, _e179.y, _e179.z));
    let _e194 = global.params;
    radius = _e194.x;
    let _e197 = global.params;
    count = i32((_e197.z + 0.5f));
    loop {
        let _e207 = i;
        let _e208 = count;
        if !((_e207 < _e208)) {
            break;
        }
        {
            let _e214 = i;
            let _e218 = count;
            fi = ((f32(_e214) + 0.5f) / f32(_e218));
            let _e222 = fi;
            z = _e222;
            let _e225 = z;
            let _e226 = z;
            ring = sqrt((1f - (_e225 * _e226)));
            let _e231 = i;
            let _e235 = noise;
            phi = ((f32(_e231) * 2.3999631f) + (_e235 * 6.2831855f));
            let _e240 = ring;
            let _e241 = phi;
            let _e244 = ring;
            let _e245 = phi;
            let _e248 = z;
            h = vec3<f32>((_e240 * cos(_e241)), (_e244 * sin(_e245)), _e248);
            let _e253 = fi;
            let _e254 = fi;
            scale = mix(0.1f, 1f, (_e253 * _e254));
            let _e258 = c;
            let _e259 = tbn;
            let _e260 = h;
            let _e262 = radius;
            let _e263 = scale;
            s = (_e258 + ((_e259 * _e260) * (_e262 * _e263)));
            let _e268 = global.proj;
            let _e269 = s;
            clip = (_e268 * vec4<f32>(_e269.x, _e269.y, _e269.z, 1f));
            let _e277 = clip;
            let _e279 = clip;
            let _e287 = clip;
            let _e289 = clip;
            uv_1 = vec2<f32>((((_e277.x / _e279.w) * 0.5f) + 0.5f), (0.5f - ((_e287.y / _e289.w) * 0.5f)));
            let _e297 = uv_1;
            let _e301 = uv_1;
            let _e306 = uv_1;
            let _e311 = uv_1;
            if ((((_e297.x < 0f) || (_e301.y < 0f)) || (_e306.x > 1f)) || (_e311.y > 1f)) {
                continue;
            }
            let _e316 = uv_1;
            let _e317 = size;
            let _e321 = view_pos(vec2<i32>((_e316 * vec2<f32>(_e317))));
            scene_z = _e321.z;
            let _e326 = radius;
            let _e327 = c;
            let _e329 = scene_z;
            reach = smoothstep(0f, 1f, (_e326 / max(abs((_e327.z - _e329)), 0.0001f)));
            let _e337 = occluded;
            let _e338 = scene_z;
            let _e339 = s;
            let _e342 = radius;
            if (_e338 >= (_e339.z + (0.02f * _e342))) {
                local_3 = 1f;
            } else {
                local_3 = 0f;
            }
            let _e349 = local_3;
            let _e350 = reach;
            occluded = (_e337 + (_e349 * _e350));
        }
        continuing {
            let _e211 = i;
            i = (_e211 + 1i);
        }
    }
    let _e354 = global.params;
    let _e356 = occluded;
    let _e358 = count;
    open = clamp((1f - ((_e354.y * _e356) / f32(max(_e358, 1i)))), 0f, 1f);
    let _e368 = open;
    let _e369 = c;
    out_ao = vec4<f32>(_e368, -(_e369.z), 0f, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @builtin(position) gl_FragCoord: vec4<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    gl_FragCoord_1 = gl_FragCoord;
    main_1();
    let _e21 = out_ao;
    return FragmentOutput(_e21);
}
