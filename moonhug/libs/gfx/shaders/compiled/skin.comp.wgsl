diagnostic(off, derivative_uniformity);
struct Bind {
    bind: array<u32>,
}

struct Skin {
    skin: array<u32>,
}

struct Palette {
    palette: array<mat4x4<f32>>,
}

struct Out {
    posed: array<u32>,
}

struct Params {
    vertex_count: u32,
    joint_count: u32,
}

const VERTEX_WORDS: u32 = 15u;
const SKIN_WORDS: u32 = 6u;

@group(0) @binding(0)
var<storage> global: Bind;
@group(0) @binding(1)
var<storage> global_1: Skin;
@group(0) @binding(2)
var<storage> global_2: Palette;
@group(1) @binding(0)
var<storage, read_write> global_3: Out;
@group(2) @binding(0)
var<uniform> global_4: Params;
var<private> gl_GlobalInvocationID_1: vec3<u32>;

fn main_1() {
    var i: u32;
    var vb: u32;
    var p: vec3<f32>;
    var n: vec3<f32>;
    var t: vec3<f32>;
    var sb: u32;
    var j01_: u32;
    var j23_: u32;
    var joints: array<u32, 4>;
    var pos: vec3<f32> = vec3(0f);
    var nrm: vec3<f32> = vec3(0f);
    var tan_: vec3<f32> = vec3(0f);
    var total: f32 = 0f;
    var k: u32 = 0u;
    var w: f32;
    var m: mat4x4<f32>;
    var len: f32;
    var local: vec3<f32>;
    var tlen: f32;
    var local_1: vec3<f32>;

    let _e15 = gl_GlobalInvocationID_1;
    i = _e15.x;
    let _e18 = i;
    let _e19 = global_4.vertex_count;
    if (_e18 >= _e19) {
        return;
    }
    let _e21 = i;
    vb = (_e21 * VERTEX_WORDS);
    let _e24 = vb;
    let _e29 = global.bind[(_e24 + 0u)];
    let _e31 = vb;
    let _e36 = global.bind[(_e31 + 1u)];
    let _e38 = vb;
    let _e43 = global.bind[(_e38 + 2u)];
    p = vec3<f32>(bitcast<f32>(_e29), bitcast<f32>(_e36), bitcast<f32>(_e43));
    let _e47 = vb;
    let _e52 = global.bind[(_e47 + 3u)];
    let _e54 = vb;
    let _e59 = global.bind[(_e54 + 4u)];
    let _e61 = vb;
    let _e66 = global.bind[(_e61 + 5u)];
    n = vec3<f32>(bitcast<f32>(_e52), bitcast<f32>(_e59), bitcast<f32>(_e66));
    let _e70 = vb;
    let _e75 = global.bind[(_e70 + 9u)];
    let _e77 = vb;
    let _e82 = global.bind[(_e77 + 10u)];
    let _e84 = vb;
    let _e89 = global.bind[(_e84 + 11u)];
    t = vec3<f32>(bitcast<f32>(_e75), bitcast<f32>(_e82), bitcast<f32>(_e89));
    let _e93 = i;
    sb = (_e93 * SKIN_WORDS);
    let _e96 = sb;
    let _e101 = global_1.skin[(_e96 + 0u)];
    j01_ = _e101;
    let _e103 = sb;
    let _e108 = global_1.skin[(_e103 + 1u)];
    j23_ = _e108;
    let _e110 = j01_;
    let _e113 = j01_;
    let _e117 = j23_;
    let _e120 = j23_;
    joints = array<u32, 4>((_e110 & 65535u), (_e113 >> 16u), (_e117 & 65535u), (_e120 >> 16u));
    loop {
        let _e140 = k;
        if !((_e140 < 4u)) {
            break;
        }
        {
            let _e148 = sb;
            let _e152 = k;
            let _e155 = global_1.skin[((_e148 + 2u) + _e152)];
            w = bitcast<f32>(_e155);
            let _e158 = w;
            let _e161 = k;
            let _e163 = joints[_e161];
            let _e164 = global_4.joint_count;
            if ((_e158 <= 0f) || (_e163 >= _e164)) {
                continue;
            }
            let _e167 = k;
            let _e169 = joints[_e167];
            let _e171 = global_2.palette[_e169];
            m = _e171;
            let _e173 = pos;
            let _e174 = w;
            let _e175 = m;
            let _e176 = p;
            pos = (_e173 + (_e174 * (_e175 * vec4<f32>(_e176.x, _e176.y, _e176.z, 1f)).xyz));
            let _e186 = nrm;
            let _e187 = w;
            let _e188 = m;
            let _e198 = n;
            nrm = (_e186 + (_e187 * (mat3x3<f32>(_e188[0].xyz, _e188[1].xyz, _e188[2].xyz) * _e198)));
            let _e202 = tan_;
            let _e203 = w;
            let _e204 = m;
            let _e214 = t;
            tan_ = (_e202 + (_e203 * (mat3x3<f32>(_e204[0].xyz, _e204[1].xyz, _e204[2].xyz) * _e214)));
            let _e218 = total;
            let _e219 = w;
            total = (_e218 + _e219);
        }
        continuing {
            let _e145 = k;
            k = (_e145 + 1u);
        }
    }
    let _e221 = total;
    if (_e221 > 0f) {
        {
            let _e224 = pos;
            let _e225 = total;
            p = (_e224 / vec3(_e225));
            let _e228 = nrm;
            len = length(_e228);
            let _e231 = len;
            if (_e231 > 0f) {
                let _e234 = nrm;
                let _e235 = len;
                local = (_e234 / vec3(_e235));
            } else {
                local = vec3(0f);
            }
            let _e241 = local;
            n = _e241;
            let _e242 = tan_;
            tlen = length(_e242);
            let _e245 = tlen;
            if (_e245 > 0f) {
                let _e248 = tan_;
                let _e249 = tlen;
                local_1 = (_e248 / vec3(_e249));
            } else {
                local_1 = vec3(0f);
            }
            let _e255 = local_1;
            t = _e255;
        }
    }
    let _e256 = vb;
    let _e261 = p;
    global_3.posed[(_e256 + 0u)] = bitcast<u32>(_e261.x);
    let _e264 = vb;
    let _e269 = p;
    global_3.posed[(_e264 + 1u)] = bitcast<u32>(_e269.y);
    let _e272 = vb;
    let _e277 = p;
    global_3.posed[(_e272 + 2u)] = bitcast<u32>(_e277.z);
    let _e280 = vb;
    let _e285 = n;
    global_3.posed[(_e280 + 3u)] = bitcast<u32>(_e285.x);
    let _e288 = vb;
    let _e293 = n;
    global_3.posed[(_e288 + 4u)] = bitcast<u32>(_e293.y);
    let _e296 = vb;
    let _e301 = n;
    global_3.posed[(_e296 + 5u)] = bitcast<u32>(_e301.z);
    let _e304 = vb;
    let _e309 = vb;
    let _e314 = global.bind[(_e309 + 6u)];
    global_3.posed[(_e304 + 6u)] = _e314;
    let _e315 = vb;
    let _e320 = vb;
    let _e325 = global.bind[(_e320 + 7u)];
    global_3.posed[(_e315 + 7u)] = _e325;
    let _e326 = vb;
    let _e331 = vb;
    let _e336 = global.bind[(_e331 + 8u)];
    global_3.posed[(_e326 + 8u)] = _e336;
    let _e337 = vb;
    let _e342 = t;
    global_3.posed[(_e337 + 9u)] = bitcast<u32>(_e342.x);
    let _e345 = vb;
    let _e350 = t;
    global_3.posed[(_e345 + 10u)] = bitcast<u32>(_e350.y);
    let _e353 = vb;
    let _e358 = t;
    global_3.posed[(_e353 + 11u)] = bitcast<u32>(_e358.z);
    let _e361 = vb;
    let _e366 = vb;
    let _e371 = global.bind[(_e366 + 12u)];
    global_3.posed[(_e361 + 12u)] = _e371;
    let _e372 = vb;
    let _e377 = vb;
    let _e382 = global.bind[(_e377 + 13u)];
    global_3.posed[(_e372 + 13u)] = _e382;
    let _e383 = vb;
    let _e388 = vb;
    let _e393 = global.bind[(_e388 + 14u)];
    global_3.posed[(_e383 + 14u)] = _e393;
    return;
}

@compute @workgroup_size(64, 1, 1)
fn main(@builtin(global_invocation_id) gl_GlobalInvocationID: vec3<u32>) {
    gl_GlobalInvocationID_1 = gl_GlobalInvocationID;
    main_1();
    return;
}
