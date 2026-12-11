diagnostic(off, derivative_uniformity);
struct DrawUBO {
    draw_params: vec4<f32>,
    fog_color: vec4<f32>,
    fog_params: vec4<f32>,
    fog_more: vec4<f32>,
    view_pos: vec4<f32>,
    view_proj: mat4x4<f32>,
    probe_pos: vec4<f32>,
    probe_min: vec4<f32>,
    probe_max: vec4<f32>,
    probe2_pos: vec4<f32>,
    probe2_min: vec4<f32>,
    probe2_max: vec4<f32>,
    probe_blend: vec4<f32>,
    draw_layers: vec4<u32>,
    clip_count: vec4<f32>,
    clip_masks: array<vec4<f32>, 40>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> frag_color_1: vec4<f32>;
var<private> frag_normal_1: vec3<f32>;
var<private> frag_world_pos_1: vec3<f32>;
@group(2) @binding(0)
var tex_texture: texture_2d<f32>;
@group(2) @binding(1)
var tex_sampler: sampler;
var<private> out_color: vec4<f32>;
@group(3) @binding(2)
var<uniform> global: DrawUBO;
@group(2) @binding(12)
var ui_clip_tex_texture: texture_2d<f32>;
@group(2) @binding(13)
var ui_clip_tex_sampler: sampler;
var<private> gl_FragCoord_1: vec4<f32>;

fn ui_clip_at(frag: vec2<f32>) -> f32 {
    var frag_1: vec2<f32>;
    var count: i32;
    var textured: i32;
    var tex_uv: vec2<f32> = vec2(0f);
    var a: f32 = 1f;
    var i: i32 = 0i;
    var b: i32;
    var h: vec3<f32>;
    var p: vec2<f32>;
    var half_size: vec2<f32>;
    var soft: f32;
    var radii: vec4<f32>;
    var local: f32;
    var local_1: f32;
    var local_2: f32;
    var r: f32;
    var q: vec2<f32>;
    var d: f32;
    var px: f32;
    var local_3: f32;
    var unit: vec2<f32>;

    frag_1 = frag;
    let _e43 = global.clip_count;
    count = i32((_e43.x + 0.5f));
    let _e49 = global.clip_count;
    textured = (i32((_e49.y + 0.5f)) - 1i);
    loop {
        let _e64 = i;
        let _e65 = count;
        let _e67 = i;
        if !(((_e64 < _e65) && (_e67 < 8i))) {
            break;
        }
        {
            let _e75 = i;
            b = (_e75 * 5i);
            let _e79 = b;
            let _e81 = global.clip_masks[_e79];
            let _e83 = frag_1;
            let _e89 = b;
            let _e93 = global.clip_masks[(_e89 + 1i)];
            let _e95 = frag_1;
            let _e101 = b;
            let _e105 = global.clip_masks[(_e101 + 2i)];
            let _e107 = frag_1;
            h = vec3<f32>(dot(_e81.xyz, vec3<f32>(_e83.x, _e83.y, 1f)), dot(_e93.xyz, vec3<f32>(_e95.x, _e95.y, 1f)), dot(_e105.xyz, vec3<f32>(_e107.x, _e107.y, 1f)));
            let _e115 = h;
            let _e117 = h;
            p = (_e115.xy / vec2(_e117.z));
            let _e122 = b;
            let _e126 = global.clip_masks[(_e122 + 3i)];
            half_size = _e126.xy;
            let _e129 = b;
            let _e133 = global.clip_masks[(_e129 + 3i)];
            soft = _e133.z;
            let _e136 = b;
            let _e140 = global.clip_masks[(_e136 + 4i)];
            radii = _e140;
            let _e142 = p;
            if (_e142.x > 0f) {
                let _e146 = p;
                if (_e146.y > 0f) {
                    let _e150 = radii;
                    local = _e150.y;
                } else {
                    let _e152 = radii;
                    local = _e152.z;
                }
                let _e155 = local;
                local_2 = _e155;
            } else {
                let _e156 = p;
                if (_e156.y > 0f) {
                    let _e160 = radii;
                    local_1 = _e160.x;
                } else {
                    let _e162 = radii;
                    local_1 = _e162.w;
                }
                let _e165 = local_1;
                local_2 = _e165;
            }
            let _e167 = local_2;
            r = _e167;
            let _e169 = r;
            let _e170 = half_size;
            let _e172 = half_size;
            r = min(_e169, min(_e170.x, _e172.y));
            let _e176 = p;
            let _e178 = half_size;
            let _e180 = r;
            q = ((abs(_e176) - _e178) + vec2(_e180));
            let _e184 = q;
            let _e186 = q;
            let _e191 = q;
            let _e197 = r;
            d = ((min(max(_e184.x, _e186.y), 0f) + length(max(_e191, vec2(0f)))) - _e197);
            let _e200 = d;
            let _e201 = fwidth(_e200);
            px = max(_e201, 0.000001f);
            let _e205 = a;
            let _e206 = soft;
            if (_e206 > 0f) {
                let _e209 = d;
                let _e211 = soft;
                let _e212 = px;
                local_3 = clamp((-(_e209) / max(_e211, _e212)), 0f, 1f);
            } else {
                let _e219 = d;
                let _e220 = px;
                local_3 = clamp((0.5f - (_e219 / _e220)), 0f, 1f);
            }
            let _e227 = local_3;
            a = (_e205 * _e227);
            let _e229 = i;
            let _e230 = textured;
            if (_e229 == _e230) {
                {
                    let _e232 = p;
                    let _e235 = half_size;
                    let _e242 = p;
                    let _e245 = half_size;
                    unit = vec2<f32>(((_e232.x / (2f * _e235.x)) + 0.5f), (0.5f - (_e242.y / (2f * _e245.y))));
                    let _e252 = b;
                    let _e254 = global.clip_masks[_e252];
                    let _e256 = b;
                    let _e260 = global.clip_masks[(_e256 + 1i)];
                    let _e263 = unit;
                    let _e264 = b;
                    let _e268 = global.clip_masks[(_e264 + 2i)];
                    let _e270 = b;
                    let _e274 = global.clip_masks[(_e270 + 3i)];
                    tex_uv = (vec2<f32>(_e254.w, _e260.w) + (_e263 * vec2<f32>(_e268.w, _e274.w)));
                }
            }
        }
        continuing {
            let _e72 = i;
            i = (_e72 + 1i);
        }
    }
    let _e279 = textured;
    if (_e279 >= 0i) {
        let _e282 = a;
        let _e283 = tex_uv;
        let _e284 = textureSample(ui_clip_tex_texture, ui_clip_tex_sampler, _e283);
        a = (_e282 * _e284.w);
    }
    let _e287 = a;
    return _e287;
}

fn fog_amount(world_pos: vec3<f32>) -> f32 {
    var world_pos_1: vec3<f32>;
    var mode: i32;
    var d_1: vec3<f32>;
    var dist: f32;
    var h_1: f32 = 1f;
    var k: f32;
    var ky: f32;
    var local_4: f32;
    var f: f32;
    var x: f32;

    world_pos_1 = world_pos;
    let _e43 = global.fog_color;
    mode = i32((_e43.w + 0.5f));
    let _e49 = mode;
    if (_e49 == 0i) {
        return 0f;
    }
    let _e53 = world_pos_1;
    let _e54 = global.view_pos;
    d_1 = (_e53 - _e54.xyz);
    let _e58 = d_1;
    dist = length(_e58);
    let _e63 = global.fog_more;
    if (_e63.x > 0f) {
        {
            let _e67 = global.fog_more;
            k = _e67.x;
            let _e70 = k;
            let _e71 = d_1;
            ky = (_e70 * _e71.y);
            let _e75 = k;
            let _e77 = global.view_pos;
            let _e79 = global.fog_params;
            let _e84 = ky;
            if (abs(_e84) > 0.0001f) {
                let _e89 = ky;
                let _e93 = ky;
                local_4 = ((1f - exp(-(_e89))) / _e93);
            } else {
                local_4 = 1f;
            }
            let _e97 = local_4;
            h_1 = (exp((-(_e75) * (_e77.y - _e79.w))) * _e97);
        }
    }
    let _e100 = mode;
    if (_e100 == 1i) {
        let _e104 = global.fog_params;
        let _e107 = h_1;
        let _e109 = dist;
        f = (1f - exp(((-(_e104.x) * _e107) * _e109)));
    } else {
        let _e113 = mode;
        if (_e113 == 2i) {
            {
                let _e116 = global.fog_params;
                let _e118 = h_1;
                let _e120 = dist;
                x = ((_e116.x * _e118) * _e120);
                let _e124 = x;
                let _e126 = x;
                f = (1f - exp((-(_e124) * _e126)));
            }
        } else {
            let _e130 = dist;
            let _e131 = global.fog_params;
            let _e134 = global.fog_params;
            let _e136 = global.fog_params;
            let _e145 = h_1;
            f = (clamp(((_e130 - _e131.y) / max((_e134.z - _e136.y), 0.0001f)), 0f, 1f) * clamp(_e145, 0f, 1f));
        }
    }
    let _e150 = f;
    return clamp(_e150, 0f, 1f);
}

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    var c_1: vec3<f32>;

    c_1 = c;
    let _e43 = c_1;
    let _e53 = c_1;
    let _e57 = c_1;
    return mix(pow(((_e43 + vec3(0.055f)) / vec3(1.055f)), vec3(2.4f)), (_e53 / vec3(12.92f)), select(vec3(0f), vec3(1f), (_e57 <= vec3(0.04045f))));
}

fn main_1() {
    var t: vec4<f32>;

    let _e41 = frag_uv_1;
    let _e42 = textureSample(tex_texture, tex_sampler, _e41);
    t = _e42;
    let _e44 = t;
    let _e46 = srgb_to_linear(_e44.xyz);
    let _e47 = t;
    let _e53 = frag_color_1;
    out_color = (vec4<f32>(_e46.x, _e46.y, _e46.z, _e47.w) * _e53);
    let _e57 = out_color;
    let _e59 = gl_FragCoord_1;
    let _e61 = ui_clip_at(_e59.xy);
    out_color.w = (_e57.w * _e61);
    let _e63 = out_color;
    let _e65 = global.draw_params;
    if (_e63.w < _e65.x) {
        discard;
    }
    let _e68 = global.draw_params;
    if (_e68.y > 0.5f) {
        {
            let _e72 = frag_normal_1;
            let _e73 = normalize(_e72);
            out_color = vec4<f32>(_e73.x, _e73.y, _e73.z, 1f);
            return;
        }
    }
    let _e79 = out_color;
    let _e81 = out_color;
    let _e83 = global.fog_color;
    let _e85 = frag_world_pos_1;
    let _e86 = fog_amount(_e85);
    let _e88 = mix(_e81.xyz, _e83.xyz, vec3(_e86));
    out_color.x = _e88.x;
    out_color.y = _e88.y;
    out_color.z = _e88.z;
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @location(1) frag_color: vec4<f32>, @location(2) frag_normal: vec3<f32>, @location(3) frag_world_pos: vec3<f32>, @builtin(position) gl_FragCoord: vec4<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    frag_color_1 = frag_color;
    frag_normal_1 = frag_normal;
    frag_world_pos_1 = frag_world_pos;
    gl_FragCoord_1 = gl_FragCoord;
    main_1();
    let _e61 = out_color;
    return FragmentOutput(_e61);
}
