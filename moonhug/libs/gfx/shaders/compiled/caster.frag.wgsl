diagnostic(off, derivative_uniformity);
struct GpuLight {
    pos_type: vec4<f32>,
    dir_range: vec4<f32>,
    color_outer: vec4<f32>,
    params: vec4<f32>,
}

struct LightUBO {
    ambient_count: vec4<f32>,
    cam_pos: vec4<f32>,
    first_lights: array<GpuLight, 8>,
    cluster_params: vec4<f32>,
    cascade_vp: array<mat4x4<f32>, 4>,
    cascade_rects: array<vec4<f32>, 4>,
    cascade_params: array<vec4<f32>, 4>,
    shadow_params: vec4<f32>,
    env_params: vec4<f32>,
    atlas_params: vec4<f32>,
    tile_vp: array<mat4x4<f32>, 48>,
    tile_rects: array<vec4<f32>, 48>,
    tile_params: array<vec4<f32>, 48>,
}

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
}

struct ClusterUBO {
    lights: array<GpuLight, 256>,
    tile_bits: array<vec4<u32>, 288>,
}

struct Surface {
    albedo: vec3<f32>,
    alpha: f32,
    normal: vec3<f32>,
    emissive: vec3<f32>,
    metallic: f32,
    smoothness: f32,
    occlusion: f32,
    refraction: f32,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

const PI: f32 = 3.1415927f;

var<private> frag_uv_1: vec2<f32>;
var<private> frag_color_1: vec4<f32>;
var<private> frag_normal_1: vec3<f32>;
var<private> frag_world_pos_1: vec3<f32>;
var<private> frag_tangent_1: vec4<f32>;
var<private> frag_uv2_1: vec2<f32>;
@group(2) @binding(0)
var tex_texture: texture_2d<f32>;
@group(2) @binding(1)
var tex_sampler: sampler;
@group(3) @binding(0)
var<uniform> global: LightUBO;
@group(3) @binding(2)
var<uniform> global_1: DrawUBO;
@group(3) @binding(3)
var<uniform> global_2: ClusterUBO;
var<private> gl_FragCoord_1: vec4<f32>;
@group(2) @binding(14)
var shadow_map_texture: texture_2d<f32>;
@group(2) @binding(15)
var shadow_map_sampler: sampler;
@group(2) @binding(20)
var shadow_atlas_texture: texture_2d<f32>;
@group(2) @binding(21)
var shadow_atlas_sampler: sampler;
@group(2) @binding(24)
var scene_color_texture: texture_2d<f32>;
@group(2) @binding(25)
var scene_color_sampler: sampler;
@group(2) @binding(22)
var ambient_occlusion_texture: texture_2d<f32>;
@group(2) @binding(23)
var ambient_occlusion_sampler: sampler;
@group(2) @binding(26)
var screen_reflections_texture: texture_2d<f32>;
@group(2) @binding(27)
var screen_reflections_sampler: sampler;
@group(2) @binding(16)
var env_specular_texture: texture_cube<f32>;
@group(2) @binding(17)
var env_specular_sampler: sampler;
@group(2) @binding(18)
var env_irradiance_texture: texture_cube<f32>;
@group(2) @binding(19)
var env_irradiance_sampler: sampler;
@group(2) @binding(28)
var env_specular2_texture: texture_cube<f32>;
@group(2) @binding(29)
var env_specular2_sampler: sampler;
@group(2) @binding(30)
var env_irradiance2_texture: texture_cube<f32>;
@group(2) @binding(31)
var env_irradiance2_sampler: sampler;
var<private> out_color: vec4<f32>;
var<private> gl_FrontFacing_1: bool;

fn light_lights_draw(l: GpuLight) -> bool {
    var l_1: GpuLight;

    l_1 = l;
    let _e68 = l_1;
    let _e72 = global_1.draw_layers;
    return ((bitcast<u32>(_e68.params.w) & _e72.x) != 0u);
}

fn light_tile() -> i32 {
    var t: vec2<i32>;

    let _e67 = gl_FragCoord_1;
    let _e69 = global.cluster_params;
    t = vec2<i32>(((_e67.xy * _e69.xy) * vec2<f32>(16f, 9f)));
    let _e80 = t;
    t = clamp(_e80, vec2(0i), vec2<i32>(15i, 8i));
    let _e91 = t;
    let _e95 = t;
    return ((_e91.y * 16i) + _e95.x);
}

fn light_tile_word(tile: i32, w: i32) -> u32 {
    var tile_1: i32;
    var w_1: i32;
    var v: vec4<u32>;

    tile_1 = tile;
    w_1 = w;
    let _e71 = tile_1;
    let _e74 = w_1;
    let _e80 = global_2.tile_bits[((_e71 * 2i) + (_e74 >> 2u))];
    v = _e80;
    let _e82 = w_1;
    let _e86 = v[(_e82 & 3i)];
    return _e86;
}

fn fog_amount(world_pos: vec3<f32>) -> f32 {
    var world_pos_1: vec3<f32>;
    var mode: i32;
    var d: vec3<f32>;
    var dist: f32;
    var h: f32 = 1f;
    var k: f32;
    var ky: f32;
    var local: f32;
    var f: f32;
    var x: f32;

    world_pos_1 = world_pos;
    let _e73 = global_1.fog_color;
    mode = i32((_e73.w + 0.5f));
    let _e79 = mode;
    if (_e79 == 0i) {
        return 0f;
    }
    let _e83 = world_pos_1;
    let _e84 = global_1.view_pos;
    d = (_e83 - _e84.xyz);
    let _e88 = d;
    dist = length(_e88);
    let _e93 = global_1.fog_more;
    if (_e93.x > 0f) {
        {
            let _e97 = global_1.fog_more;
            k = _e97.x;
            let _e100 = k;
            let _e101 = d;
            ky = (_e100 * _e101.y);
            let _e105 = k;
            let _e107 = global_1.view_pos;
            let _e109 = global_1.fog_params;
            let _e114 = ky;
            if (abs(_e114) > 0.0001f) {
                let _e119 = ky;
                let _e123 = ky;
                local = ((1f - exp(-(_e119))) / _e123);
            } else {
                local = 1f;
            }
            let _e127 = local;
            h = (exp((-(_e105) * (_e107.y - _e109.w))) * _e127);
        }
    }
    let _e130 = mode;
    if (_e130 == 1i) {
        let _e134 = global_1.fog_params;
        let _e137 = h;
        let _e139 = dist;
        f = (1f - exp(((-(_e134.x) * _e137) * _e139)));
    } else {
        let _e143 = mode;
        if (_e143 == 2i) {
            {
                let _e146 = global_1.fog_params;
                let _e148 = h;
                let _e150 = dist;
                x = ((_e146.x * _e148) * _e150);
                let _e154 = x;
                let _e156 = x;
                f = (1f - exp((-(_e154) * _e156)));
            }
        } else {
            let _e160 = dist;
            let _e161 = global_1.fog_params;
            let _e164 = global_1.fog_params;
            let _e166 = global_1.fog_params;
            let _e175 = h;
            f = (clamp(((_e160 - _e161.y) / max((_e164.z - _e166.y), 0.0001f)), 0f, 1f) * clamp(_e175, 0f, 1f));
        }
    }
    let _e180 = f;
    return clamp(_e180, 0f, 1f);
}

fn screen_occlusion() -> vec2<f32> {
    let _e75 = gl_FragCoord_1;
    let _e77 = global.cluster_params;
    let _e80 = textureSample(ambient_occlusion_texture, ambient_occlusion_sampler, (_e75.xy * _e77.xy));
    return _e80.xz;
}

fn screen_reflection(roughness: f32) -> vec4<f32> {
    var roughness_1: f32;
    var r: vec4<f32>;

    roughness_1 = roughness;
    let _e79 = gl_FragCoord_1;
    let _e81 = global.cluster_params;
    let _e84 = roughness_1;
    let _e87 = textureSampleLevel(screen_reflections_texture, screen_reflections_sampler, (_e79.xy * _e81.xy), (_e84 * 5f));
    r = _e87;
    let _e89 = r;
    let _e93 = roughness_1;
    return (_e89 * (1f - smoothstep(0.5f, 0.8f, _e93)));
}

fn box_projected(r_1: vec3<f32>, p: vec3<f32>, centre: vec3<f32>, box_min: vec3<f32>, box_max: vec3<f32>) -> vec3<f32> {
    var r_2: vec3<f32>;
    var p_1: vec3<f32>;
    var centre_1: vec3<f32>;
    var box_min_1: vec3<f32>;
    var box_max_1: vec3<f32>;
    var safe: vec3<f32>;
    var t1_: vec3<f32>;
    var t2_: vec3<f32>;
    var far: vec3<f32>;
    var t_1: f32;

    r_2 = r_1;
    p_1 = p;
    centre_1 = centre;
    box_min_1 = box_min;
    box_max_1 = box_max;
    let _e95 = r_2;
    let _e98 = r_2;
    safe = select(_e95, vec3(0.00001f), (abs(_e98) < vec3(0.00001f)));
    let _e105 = box_max_1;
    let _e106 = p_1;
    let _e108 = safe;
    t1_ = ((_e105 - _e106) / _e108);
    let _e111 = box_min_1;
    let _e112 = p_1;
    let _e114 = safe;
    t2_ = ((_e111 - _e112) / _e114);
    let _e117 = t1_;
    let _e118 = t2_;
    far = max(_e117, _e118);
    let _e121 = far;
    let _e123 = far;
    let _e126 = far;
    t_1 = min(min(_e121.x, _e123.y), _e126.z);
    let _e130 = p_1;
    let _e131 = r_2;
    let _e132 = t_1;
    let _e135 = centre_1;
    return ((_e130 + (_e131 * _e132)) - _e135);
}

fn env_turned(d_1: vec3<f32>) -> vec3<f32> {
    var d_2: vec3<f32>;
    var a: f32;
    var c: f32;
    var s: f32;

    d_2 = d_1;
    let _e87 = global.env_params;
    a = _e87.w;
    let _e90 = a;
    if (_e90 == 0f) {
        let _e93 = d_2;
        return _e93;
    }
    let _e94 = a;
    c = cos(_e94);
    let _e97 = a;
    s = sin(_e97);
    let _e100 = c;
    let _e101 = d_2;
    let _e104 = s;
    let _e105 = d_2;
    let _e109 = d_2;
    let _e111 = s;
    let _e112 = d_2;
    let _e115 = c;
    let _e116 = d_2;
    return vec3<f32>(((_e100 * _e101.x) - (_e104 * _e105.z)), _e109.y, ((_e111 * _e112.x) + (_e115 * _e116.z)));
}

fn env_along(r_3: vec3<f32>, p_2: vec3<f32>, lod: f32) -> vec3<f32> {
    var r_4: vec3<f32>;
    var p_3: vec3<f32>;
    var lod_1: f32;
    var local_1: vec3<f32>;
    var dir: vec3<f32>;
    var c_1: vec3<f32>;
    var local_2: vec3<f32>;
    var dir2_: vec3<f32>;

    r_4 = r_3;
    p_3 = p_2;
    lod_1 = lod;
    let _e91 = global_1.probe_max;
    if (_e91.w < 0.5f) {
        let _e95 = r_4;
        let _e96 = env_turned(_e95);
        let _e97 = lod_1;
        let _e98 = textureSampleLevel(env_specular_texture, env_specular_sampler, _e96, _e97);
        let _e100 = global.env_params;
        return (_e98.xyz * _e100.y);
    }
    let _e103 = global_1.probe_pos;
    if (_e103.w > 0.5f) {
        let _e107 = r_4;
        let _e108 = p_3;
        let _e109 = global_1.probe_pos;
        let _e111 = global_1.probe_min;
        let _e113 = global_1.probe_max;
        let _e115 = box_projected(_e107, _e108, _e109.xyz, _e111.xyz, _e113.xyz);
        local_1 = _e115;
    } else {
        let _e116 = r_4;
        local_1 = _e116;
    }
    let _e118 = local_1;
    dir = _e118;
    let _e120 = dir;
    let _e121 = lod_1;
    let _e122 = textureSampleLevel(env_specular_texture, env_specular_sampler, _e120, _e121);
    let _e124 = global_1.probe_min;
    c_1 = (_e122.xyz * _e124.w);
    let _e128 = global_1.probe_blend;
    if (_e128.x >= 1f) {
        let _e132 = c_1;
        return _e132;
    }
    let _e133 = global_1.probe2_pos;
    if (_e133.w > 0.5f) {
        let _e137 = r_4;
        let _e138 = p_3;
        let _e139 = global_1.probe2_pos;
        let _e141 = global_1.probe2_min;
        let _e143 = global_1.probe2_max;
        let _e145 = box_projected(_e137, _e138, _e139.xyz, _e141.xyz, _e143.xyz);
        local_2 = _e145;
    } else {
        let _e146 = r_4;
        local_2 = _e146;
    }
    let _e148 = local_2;
    dir2_ = _e148;
    let _e150 = dir2_;
    let _e151 = lod_1;
    let _e152 = textureSampleLevel(env_specular2_texture, env_specular2_sampler, _e150, _e151);
    let _e154 = global_1.probe2_min;
    let _e157 = c_1;
    let _e158 = global_1.probe_blend;
    return mix((_e152.xyz * _e154.w), _e157, vec3(_e158.x));
}

fn env_irradiance_at(n: vec3<f32>) -> vec3<f32> {
    var n_1: vec3<f32>;
    var local_3: vec3<f32>;
    var local_4: f32;
    var c_2: vec3<f32>;

    n_1 = n;
    let _e87 = global_1.probe_max;
    if (_e87.w > 1.5f) {
        let _e91 = n_1;
        local_3 = _e91;
    } else {
        let _e92 = n_1;
        let _e93 = env_turned(_e92);
        local_3 = _e93;
    }
    let _e95 = local_3;
    let _e96 = textureSample(env_irradiance_texture, env_irradiance_sampler, _e95);
    let _e98 = global_1.probe_max;
    if (_e98.w > 1.5f) {
        let _e102 = global_1.probe_min;
        local_4 = _e102.w;
    } else {
        let _e104 = global.env_params;
        local_4 = _e104.x;
    }
    let _e107 = local_4;
    c_2 = (_e96.xyz * _e107);
    let _e110 = global_1.probe_max;
    let _e114 = global_1.probe_blend;
    if ((_e110.w < 0.5f) || (_e114.x >= 1f)) {
        let _e119 = c_2;
        return _e119;
    }
    let _e120 = n_1;
    let _e121 = textureSample(env_irradiance2_texture, env_irradiance2_sampler, _e120);
    let _e123 = global_1.probe2_max;
    let _e126 = c_2;
    let _e127 = global_1.probe_blend;
    return mix((_e121.xyz * _e123.w), _e126, vec3(_e127.x));
}

fn env_reflection(r_5: vec3<f32>, p_4: vec3<f32>, roughness_2: f32) -> vec3<f32> {
    var r_6: vec3<f32>;
    var p_5: vec3<f32>;
    var roughness_3: f32;

    r_6 = r_5;
    p_5 = p_4;
    roughness_3 = roughness_2;
    let _e91 = r_6;
    let _e92 = p_5;
    let _e93 = roughness_3;
    let _e94 = global.env_params;
    let _e97 = env_along(_e91, _e92, (_e93 * _e94.z));
    return _e97;
}

fn refracted(n_2: vec3<f32>, t_2: f32, a_1: f32) -> vec3<f32> {
    var n_3: vec3<f32>;
    var t_3: f32;
    var a_2: f32;
    var inside: vec3<f32>;
    var here: vec4<f32>;
    var there: vec4<f32>;
    var uv: vec2<f32>;
    var offset: vec2<f32>;
    var curved: f32;
    var look: vec2<f32>;
    var blur: f32;
    var screen: vec3<f32>;
    var outside: f32;
    var beyond: f32;
    var behind: vec3<f32>;
    var stand_in: vec3<f32>;

    n_3 = n_2;
    t_3 = t_2;
    a_2 = a_1;
    let _e91 = global_1.view_pos;
    let _e93 = frag_world_pos_1;
    let _e97 = n_3;
    inside = refract(-(normalize((_e91.xyz - _e93))), _e97, 0.6666667f);
    let _e103 = global_1.view_proj;
    let _e104 = frag_world_pos_1;
    here = (_e103 * vec4<f32>(_e104.x, _e104.y, _e104.z, 1f));
    let _e112 = global_1.view_proj;
    let _e113 = frag_world_pos_1;
    let _e114 = inside;
    let _e115 = t_3;
    let _e117 = (_e113 + (_e114 * _e115));
    there = (_e112 * vec4<f32>(_e117.x, _e117.y, _e117.z, 1f));
    let _e125 = gl_FragCoord_1;
    let _e127 = global.cluster_params;
    uv = (_e125.xy * _e127.xy);
    let _e131 = there;
    let _e133 = there;
    let _e137 = here;
    let _e139 = here;
    offset = (((_e131.xy / vec2(_e133.w)) - (_e137.xy / vec2(_e139.w))) * vec2<f32>(0.5f, -0.5f));
    let _e152 = offset;
    let _e153 = fwidth(_e152);
    curved = smoothstep(0f, 0.002f, length(_e153));
    let _e157 = uv;
    let _e158 = offset;
    look = (_e157 + _e158);
    let _e161 = curved;
    let _e162 = a_2;
    let _e163 = textureNumLevels(scene_color_texture);
    blur = (_e161 + (_e162 * f32(i32(_e163))));
    let _e169 = look;
    let _e175 = blur;
    let _e176 = textureSampleBias(scene_color_texture, scene_color_sampler, clamp(_e169, vec2(0.001f), vec2(0.999f)), _e175);
    screen = _e176.xyz;
    let _e179 = look;
    let _e182 = look;
    let _e187 = look;
    let _e190 = look;
    outside = max(max(-(_e179.x), (_e182.x - 1f)), max(-(_e187.y), (_e190.y - 1f)));
    let _e200 = outside;
    beyond = smoothstep(-0.02f, 0f, _e200);
    let _e203 = beyond;
    if (_e203 <= 0f) {
        let _e206 = screen;
        return _e206;
    }
    let _e207 = uv;
    let _e208 = blur;
    let _e209 = textureSampleBias(scene_color_texture, scene_color_sampler, _e207, _e208);
    behind = _e209.xyz;
    let _e212 = behind;
    stand_in = _e212;
    let _e214 = global.env_params;
    let _e218 = global_1.probe_max;
    if ((_e214.z > 0f) || (_e218.w > 0.5f)) {
        let _e223 = behind;
        let _e224 = inside;
        let _e225 = frag_world_pos_1;
        let _e226 = inside;
        let _e227 = t_3;
        let _e231 = env_along(_e224, (_e225 + (_e226 * _e227)), 1f);
        let _e232 = curved;
        stand_in = mix(_e223, _e231, vec3(_e232));
    }
    let _e235 = screen;
    let _e236 = stand_in;
    let _e237 = beyond;
    return mix(_e235, _e236, vec3(_e237));
}

fn light_attenuation(l_2: GpuLight, to_frag: vec3<f32>, dist_1: f32) -> f32 {
    var l_3: GpuLight;
    var to_frag_1: vec3<f32>;
    var dist_2: f32;
    var range: f32;
    var ratio: f32;
    var a_3: f32;
    var cos_a: f32;
    var inner: f32;
    var outer: f32;

    l_3 = l_2;
    to_frag_1 = to_frag;
    dist_2 = dist_1;
    let _e92 = l_3;
    if (_e92.pos_type.w < 0.5f) {
        return 1f;
    }
    let _e98 = l_3;
    range = max(_e98.dir_range.w, 0.0001f);
    let _e104 = dist_2;
    let _e105 = range;
    ratio = (_e104 / _e105);
    let _e109 = ratio;
    let _e110 = ratio;
    a_3 = clamp((1f - (_e109 * _e110)), 0f, 1f);
    let _e117 = a_3;
    let _e118 = a_3;
    a_3 = (_e117 * _e118);
    let _e120 = l_3;
    if (_e120.pos_type.w > 1.5f) {
        {
            let _e125 = to_frag_1;
            let _e126 = l_3;
            cos_a = dot(_e125, _e126.dir_range.xyz);
            let _e131 = l_3;
            inner = _e131.params.x;
            let _e135 = l_3;
            outer = _e135.color_outer.w;
            let _e139 = a_3;
            let _e140 = cos_a;
            let _e141 = outer;
            let _e143 = inner;
            let _e144 = outer;
            a_3 = (_e139 * clamp(((_e140 - _e141) / max((_e143 - _e144), 0.0001f)), 0f, 1f));
        }
    }
    let _e153 = a_3;
    return _e153;
}

fn srgb_to_linear(c_3: vec3<f32>) -> vec3<f32> {
    var c_4: vec3<f32>;

    c_4 = c_3;
    let _e88 = c_4;
    let _e98 = c_4;
    let _e102 = c_4;
    return mix(pow(((_e88 + vec3(0.055f)) / vec3(1.055f)), vec3(2.4f)), (_e98 / vec3(12.92f)), select(vec3(0f), vec3(1f), (_e102 <= vec3(0.04045f))));
}

fn srgb_to_linear_1(c_5: vec4<f32>) -> vec4<f32> {
    var c_6: vec4<f32>;

    c_6 = c_5;
    let _e88 = c_6;
    let _e90 = srgb_to_linear(_e88.xyz);
    let _e91 = c_6;
    return vec4<f32>(_e90.x, _e90.y, _e90.z, _e91.w);
}

fn vertex_normal() -> vec3<f32> {
    var n_4: vec3<f32>;
    var local_5: vec3<f32>;

    let _e86 = frag_normal_1;
    n_4 = normalize(_e86);
    let _e90 = gl_FrontFacing_1;
    if _e90 {
        let _e91 = n_4;
        local_5 = _e91;
    } else {
        let _e92 = n_4;
        local_5 = -(_e92);
    }
    let _e95 = local_5;
    return _e95;
}

fn perturb_normal(tangent_normal: vec3<f32>, strength: f32) -> vec3<f32> {
    var tangent_normal_1: vec3<f32>;
    var strength_1: f32;
    var n_5: vec3<f32>;
    var tn: vec3<f32>;
    var t_4: vec3<f32>;
    var b: vec3<f32>;
    var local_6: f32;
    var dp1_: vec3<f32>;
    var dp2_: vec3<f32>;
    var duv1_: vec2<f32>;
    var duv2_: vec2<f32>;
    var dp2perp: vec3<f32>;
    var dp1perp: vec3<f32>;
    var invmax: f32;
    var r_7: vec3<f32>;
    var local_7: vec3<f32>;

    tangent_normal_1 = tangent_normal;
    strength_1 = strength;
    let _e91 = frag_normal_1;
    n_5 = normalize(_e91);
    let _e94 = tangent_normal_1;
    let _e96 = strength_1;
    let _e97 = (_e94.xy * _e96);
    let _e98 = tangent_normal_1;
    tn = vec3<f32>(_e97.x, _e97.y, _e98.z);
    let _e106 = frag_tangent_1;
    let _e108 = frag_tangent_1;
    if (dot(_e106.xyz, _e108.xyz) > 0.00000001f) {
        {
            let _e113 = frag_tangent_1;
            let _e115 = n_5;
            let _e116 = n_5;
            let _e117 = frag_tangent_1;
            t_4 = normalize((_e113.xyz - (_e115 * dot(_e116, _e117.xyz))));
            let _e123 = n_5;
            let _e124 = t_4;
            let _e126 = frag_tangent_1;
            if (_e126.w < 0f) {
                local_6 = -1f;
            } else {
                local_6 = 1f;
            }
            let _e134 = local_6;
            b = (cross(_e123, _e124) * _e134);
        }
    } else {
        {
            let _e136 = frag_world_pos_1;
            let _e137 = dpdx(_e136);
            dp1_ = _e137;
            let _e139 = frag_world_pos_1;
            let _e140 = dpdy(_e139);
            dp2_ = _e140;
            let _e142 = frag_uv_1;
            let _e143 = dpdx(_e142);
            duv1_ = _e143;
            let _e145 = frag_uv_1;
            let _e146 = dpdy(_e145);
            duv2_ = _e146;
            let _e148 = dp2_;
            let _e149 = n_5;
            dp2perp = cross(_e148, _e149);
            let _e152 = n_5;
            let _e153 = dp1_;
            dp1perp = cross(_e152, _e153);
            let _e156 = dp2perp;
            let _e157 = duv1_;
            let _e160 = dp1perp;
            let _e161 = duv2_;
            t_4 = ((_e156 * _e157.x) + (_e160 * _e161.x));
            let _e165 = dp2perp;
            let _e166 = duv1_;
            let _e169 = dp1perp;
            let _e170 = duv2_;
            b = ((_e165 * _e166.y) + (_e169 * _e170.y));
            let _e174 = t_4;
            let _e175 = t_4;
            let _e177 = b;
            let _e178 = b;
            invmax = inverseSqrt(max(max(dot(_e174, _e175), dot(_e177, _e178)), 0.000000000001f));
            let _e185 = t_4;
            let _e186 = invmax;
            t_4 = (_e185 * _e186);
            let _e188 = b;
            let _e189 = invmax;
            b = (_e188 * _e189);
        }
    }
    let _e191 = t_4;
    let _e192 = b;
    let _e193 = n_5;
    let _e207 = tn;
    r_7 = normalize((mat3x3<f32>(vec3<f32>(_e191.x, _e191.y, _e191.z), vec3<f32>(_e192.x, _e192.y, _e192.z), vec3<f32>(_e193.x, _e193.y, _e193.z)) * _e207));
    let _e211 = gl_FrontFacing_1;
    if _e211 {
        let _e212 = r_7;
        local_7 = _e212;
    } else {
        let _e213 = r_7;
        local_7 = -(_e213);
    }
    let _e216 = local_7;
    return _e216;
}

fn perturb_normal_1(tangent_normal_2: vec3<f32>) -> vec3<f32> {
    var tangent_normal_3: vec3<f32>;

    tangent_normal_3 = tangent_normal_2;
    let _e89 = tangent_normal_3;
    let _e91 = perturb_normal(_e89, 1f);
    return _e91;
}

fn toksvig_smoothness(smoothness: f32, len: f32) -> f32 {
    var smoothness_1: f32;
    var len_1: f32;
    var spread: f32;
    var a_4: f32;

    smoothness_1 = smoothness;
    len_1 = len;
    let _e91 = len_1;
    len_1 = clamp(_e91, 0.001f, 1f);
    let _e96 = len_1;
    let _e102 = len_1;
    spread = (max(((1f - _e96) - 0.01f), 0f) / _e102);
    let _e106 = smoothness_1;
    let _e109 = smoothness_1;
    a_4 = ((1f - _e106) * (1f - _e109));
    let _e114 = a_4;
    let _e115 = a_4;
    let _e117 = spread;
    return (1f - sqrt(sqrt(clamp(((_e114 * _e115) + _e117), 0f, 1f))));
}

fn specular_aa(perceptual_roughness: f32, n_6: vec3<f32>) -> f32 {
    var perceptual_roughness_1: f32;
    var n_7: vec3<f32>;
    var du: vec3<f32>;
    var dv: vec3<f32>;
    var variance: f32;
    var kernel: f32;
    var a_5: f32;

    perceptual_roughness_1 = perceptual_roughness;
    n_7 = n_6;
    let _e91 = n_7;
    let _e92 = dpdx(_e91);
    du = _e92;
    let _e94 = n_7;
    let _e95 = dpdy(_e94);
    dv = _e95;
    let _e98 = du;
    let _e99 = du;
    let _e101 = dv;
    let _e102 = dv;
    variance = (0.15f * (dot(_e98, _e99) + dot(_e101, _e102)));
    let _e108 = variance;
    kernel = min((2f * _e108), 0.2f);
    let _e113 = perceptual_roughness_1;
    let _e114 = perceptual_roughness_1;
    a_5 = (_e113 * _e114);
    let _e117 = a_5;
    let _e118 = a_5;
    let _e120 = kernel;
    return sqrt(sqrt(clamp(((_e117 * _e118) + _e120), 0f, 1f)));
}

fn view_dir() -> vec3<f32> {
    let _e87 = global.cam_pos;
    let _e89 = frag_world_pos_1;
    return normalize((_e87.xyz - _e89));
}

fn shadow_pcf_map(rect: vec4<f32>, uv_1: vec2<f32>, depth: f32, texel: f32) -> f32 {
    var rect_1: vec4<f32>;
    var uv_2: vec2<f32>;
    var depth_1: f32;
    var texel_1: f32;
    var lo: vec2<f32>;
    var hi: vec2<f32>;
    var t_5: vec2<f32>;
    var f_1: vec2<f32>;
    var first: vec2<f32>;
    var wx: vec4<f32>;
    var wy: vec4<f32>;
    var lit: f32 = 0f;
    var y: i32 = 0i;
    var x_1: i32;
    var d_3: f32;

    rect_1 = rect;
    uv_2 = uv_1;
    depth_1 = depth;
    texel_1 = texel;
    let _e95 = rect_1;
    let _e97 = texel_1;
    lo = (_e95.xy + vec2((_e97 * 1.5f)));
    let _e103 = rect_1;
    let _e105 = rect_1;
    let _e108 = texel_1;
    hi = ((_e103.xy + _e105.zw) - vec2((_e108 * 1.5f)));
    let _e114 = rect_1;
    let _e116 = uv_2;
    let _e117 = rect_1;
    let _e121 = lo;
    let _e122 = hi;
    let _e124 = texel_1;
    t_5 = ((clamp((_e114.xy + (_e116 * _e117.zw)), _e121, _e122) / vec2(_e124)) - vec2(0.5f));
    let _e131 = t_5;
    f_1 = fract(_e131);
    let _e134 = t_5;
    let _e139 = texel_1;
    first = ((floor(_e134) - vec2(0.5f)) * _e139);
    let _e143 = f_1;
    let _e148 = f_1;
    wx = vec4<f32>((1f - _e143.x), 1f, 1f, _e148.x);
    let _e153 = f_1;
    let _e158 = f_1;
    wy = vec4<f32>((1f - _e153.y), 1f, 1f, _e158.y);
    loop {
        let _e166 = y;
        if !((_e166 < 4i)) {
            break;
        }
        {
            x_1 = 0i;
            loop {
                let _e175 = x_1;
                if !((_e175 < 4i)) {
                    break;
                }
                {
                    let _e182 = first;
                    let _e183 = x_1;
                    let _e184 = y;
                    let _e188 = texel_1;
                    let _e191 = textureSample(shadow_map_texture, shadow_map_sampler, (_e182 + (vec2<f32>(f32(_e183), f32(_e184)) * _e188)));
                    d_3 = _e191.x;
                    let _e194 = lit;
                    let _e195 = x_1;
                    let _e197 = wx[_e195];
                    let _e198 = y;
                    let _e200 = wy[_e198];
                    let _e202 = depth_1;
                    let _e203 = d_3;
                    lit = (_e194 + ((_e197 * _e200) * step(_e202, _e203)));
                }
                continuing {
                    let _e179 = x_1;
                    x_1 = (_e179 + 1i);
                }
            }
        }
        continuing {
            let _e170 = y;
            y = (_e170 + 1i);
        }
    }
    let _e207 = lit;
    return (_e207 / 9f);
}

fn shadow_pcf_atlas(rect_2: vec4<f32>, uv_3: vec2<f32>, depth_2: f32, texel_2: f32) -> f32 {
    var rect_3: vec4<f32>;
    var uv_4: vec2<f32>;
    var depth_3: f32;
    var texel_3: f32;
    var lo_1: vec2<f32>;
    var hi_1: vec2<f32>;
    var t_6: vec2<f32>;
    var f_2: vec2<f32>;
    var first_1: vec2<f32>;
    var wx_1: vec4<f32>;
    var wy_1: vec4<f32>;
    var lit_1: f32 = 0f;
    var y_1: i32 = 0i;
    var x_2: i32;
    var d_4: f32;

    rect_3 = rect_2;
    uv_4 = uv_3;
    depth_3 = depth_2;
    texel_3 = texel_2;
    let _e95 = rect_3;
    let _e97 = texel_3;
    lo_1 = (_e95.xy + vec2((_e97 * 1.5f)));
    let _e103 = rect_3;
    let _e105 = rect_3;
    let _e108 = texel_3;
    hi_1 = ((_e103.xy + _e105.zw) - vec2((_e108 * 1.5f)));
    let _e114 = rect_3;
    let _e116 = uv_4;
    let _e117 = rect_3;
    let _e121 = lo_1;
    let _e122 = hi_1;
    let _e124 = texel_3;
    t_6 = ((clamp((_e114.xy + (_e116 * _e117.zw)), _e121, _e122) / vec2(_e124)) - vec2(0.5f));
    let _e131 = t_6;
    f_2 = fract(_e131);
    let _e134 = t_6;
    let _e139 = texel_3;
    first_1 = ((floor(_e134) - vec2(0.5f)) * _e139);
    let _e143 = f_2;
    let _e148 = f_2;
    wx_1 = vec4<f32>((1f - _e143.x), 1f, 1f, _e148.x);
    let _e153 = f_2;
    let _e158 = f_2;
    wy_1 = vec4<f32>((1f - _e153.y), 1f, 1f, _e158.y);
    loop {
        let _e166 = y_1;
        if !((_e166 < 4i)) {
            break;
        }
        {
            x_2 = 0i;
            loop {
                let _e175 = x_2;
                if !((_e175 < 4i)) {
                    break;
                }
                {
                    let _e182 = first_1;
                    let _e183 = x_2;
                    let _e184 = y_1;
                    let _e188 = texel_3;
                    let _e191 = textureSample(shadow_atlas_texture, shadow_atlas_sampler, (_e182 + (vec2<f32>(f32(_e183), f32(_e184)) * _e188)));
                    d_4 = _e191.x;
                    let _e194 = lit_1;
                    let _e195 = x_2;
                    let _e197 = wx_1[_e195];
                    let _e198 = y_1;
                    let _e200 = wy_1[_e198];
                    let _e202 = depth_3;
                    let _e203 = d_4;
                    lit_1 = (_e194 + ((_e197 * _e200) * step(_e202, _e203)));
                }
                continuing {
                    let _e179 = x_2;
                    x_2 = (_e179 + 1i);
                }
            }
        }
        continuing {
            let _e170 = y_1;
            y_1 = (_e170 + 1i);
        }
    }
    let _e207 = lit_1;
    return (_e207 / 9f);
}

fn cascade_shadow(world_pos_2: vec3<f32>, n_8: vec3<f32>) -> f32 {
    var world_pos_3: vec3<f32>;
    var n_9: vec3<f32>;
    var count: i32;
    var end: f32;
    var dist_3: f32;
    var fade: f32;
    var c_7: i32 = 0i;
    var p_6: vec3<f32>;
    var lp: vec4<f32>;
    var ndc: vec3<f32>;
    var uv_5: vec2<f32>;
    var margin: f32;
    var lit_2: f32;

    world_pos_3 = world_pos_2;
    n_9 = n_8;
    let _e91 = global.shadow_params;
    count = i32((_e91.y + 0.5f));
    let _e97 = count;
    if (_e97 == 0i) {
        return 1f;
    }
    let _e101 = global.shadow_params;
    end = _e101.z;
    let _e104 = world_pos_3;
    let _e105 = global.cam_pos;
    dist_3 = length((_e104 - _e105.xyz));
    let _e110 = dist_3;
    let _e111 = end;
    if (_e110 >= _e111) {
        return 1f;
    }
    let _e114 = end;
    let _e117 = end;
    let _e118 = dist_3;
    fade = smoothstep((_e114 * 0.9f), _e117, _e118);
    loop {
        let _e123 = c_7;
        let _e124 = count;
        if !((_e123 < _e124)) {
            break;
        }
        {
            let _e130 = world_pos_3;
            let _e131 = n_9;
            let _e132 = c_7;
            let _e134 = global.cascade_params[_e132];
            let _e136 = global.atlas_params;
            p_6 = (_e130 + (_e131 * (_e134.x * _e136.w)));
            let _e142 = c_7;
            let _e144 = global.cascade_vp[_e142];
            let _e145 = p_6;
            lp = (_e144 * vec4<f32>(_e145.x, _e145.y, _e145.z, 1f));
            let _e153 = lp;
            let _e155 = lp;
            ndc = (_e153.xyz / vec3(_e155.w));
            let _e160 = ndc;
            let _e167 = ndc;
            uv_5 = vec2<f32>(((_e160.x * 0.5f) + 0.5f), (0.5f - (_e167.y * 0.5f)));
            let _e175 = global.shadow_params;
            let _e178 = c_7;
            let _e180 = global.cascade_rects[_e178];
            margin = ((2f * _e175.x) / _e180.z);
            let _e184 = uv_5;
            let _e186 = margin;
            let _e188 = uv_5;
            let _e191 = margin;
            let _e195 = uv_5;
            let _e197 = margin;
            let _e200 = uv_5;
            let _e203 = margin;
            let _e207 = ndc;
            let _e212 = ndc;
            if ((((((_e184.x < _e186) || (_e188.x > (1f - _e191))) || (_e195.y < _e197)) || (_e200.y > (1f - _e203))) || (_e207.z < 0f)) || (_e212.z > 1f)) {
                continue;
            }
            let _e217 = c_7;
            let _e219 = global.cascade_rects[_e217];
            let _e220 = uv_5;
            let _e221 = ndc;
            let _e223 = c_7;
            let _e225 = global.cascade_params[_e223];
            let _e228 = global.shadow_params;
            let _e230 = shadow_pcf_map(_e219, _e220, (_e221.z - _e225.y), _e228.x);
            lit_2 = _e230;
            let _e232 = lit_2;
            let _e234 = fade;
            return mix(_e232, 1f, _e234);
        }
        continuing {
            let _e127 = c_7;
            c_7 = (_e127 + 1i);
        }
    }
    return 1f;
}

fn punctual_shadow(l_4: GpuLight, world_pos_4: vec3<f32>, n_10: vec3<f32>) -> f32 {
    var l_5: GpuLight;
    var world_pos_5: vec3<f32>;
    var n_11: vec3<f32>;
    var count_1: i32;
    var tile_2: i32;
    var d_5: vec3<f32>;
    var a_6: vec3<f32>;
    var local_8: i32;
    var local_9: i32;
    var local_10: i32;
    var tp: vec4<f32>;
    var p_7: vec3<f32>;
    var lp_1: vec4<f32>;
    var ndc_1: vec3<f32>;
    var uv_6: vec2<f32>;
    var w_2: f32;
    var depth_4: f32;

    l_5 = l_4;
    world_pos_5 = world_pos_4;
    n_11 = n_10;
    let _e93 = l_5;
    count_1 = i32((_e93.params.z + 0.5f));
    let _e100 = count_1;
    if (_e100 == 0i) {
        return 1f;
    }
    let _e104 = l_5;
    tile_2 = i32((_e104.params.y + 0.5f));
    let _e111 = world_pos_5;
    let _e112 = l_5;
    d_5 = (_e111 - _e112.pos_type.xyz);
    let _e117 = count_1;
    if (_e117 == 6i) {
        {
            let _e120 = d_5;
            a_6 = abs(_e120);
            let _e123 = a_6;
            let _e125 = a_6;
            let _e128 = a_6;
            let _e130 = a_6;
            if ((_e123.x >= _e125.y) && (_e128.x >= _e130.z)) {
                let _e134 = tile_2;
                let _e135 = d_5;
                if (_e135.x > 0f) {
                    local_8 = 0i;
                } else {
                    local_8 = 1i;
                }
                let _e142 = local_8;
                tile_2 = (_e134 + _e142);
            } else {
                let _e144 = a_6;
                let _e146 = a_6;
                if (_e144.y >= _e146.z) {
                    let _e149 = tile_2;
                    let _e150 = d_5;
                    if (_e150.y > 0f) {
                        local_9 = 2i;
                    } else {
                        local_9 = 3i;
                    }
                    let _e157 = local_9;
                    tile_2 = (_e149 + _e157);
                } else {
                    let _e159 = tile_2;
                    let _e160 = d_5;
                    if (_e160.z > 0f) {
                        local_10 = 4i;
                    } else {
                        local_10 = 5i;
                    }
                    let _e167 = local_10;
                    tile_2 = (_e159 + _e167);
                }
            }
        }
    }
    let _e169 = tile_2;
    let _e171 = global.tile_params[_e169];
    tp = _e171;
    let _e173 = world_pos_5;
    let _e174 = n_11;
    let _e175 = tp;
    let _e177 = d_5;
    let _e180 = global.atlas_params;
    p_7 = (_e173 + (_e174 * ((_e175.z * length(_e177)) * _e180.z)));
    let _e186 = tile_2;
    let _e188 = global.tile_vp[_e186];
    let _e189 = p_7;
    lp_1 = (_e188 * vec4<f32>(_e189.x, _e189.y, _e189.z, 1f));
    let _e197 = lp_1;
    let _e199 = tp;
    if (_e197.w <= _e199.x) {
        return 1f;
    }
    let _e203 = lp_1;
    let _e205 = lp_1;
    ndc_1 = (_e203.xyz / vec3(_e205.w));
    let _e210 = ndc_1;
    let _e217 = ndc_1;
    uv_6 = vec2<f32>(((_e210.x * 0.5f) + 0.5f), (0.5f - (_e217.y * 0.5f)));
    let _e224 = uv_6;
    let _e228 = uv_6;
    let _e233 = uv_6;
    let _e238 = uv_6;
    let _e243 = ndc_1;
    if (((((_e224.x < 0f) || (_e228.x > 1f)) || (_e233.y < 0f)) || (_e238.y > 1f)) || (_e243.z > 1f)) {
        return 1f;
    }
    let _e249 = lp_1;
    let _e251 = global.atlas_params;
    let _e254 = tp;
    w_2 = max((_e249.w - _e251.y), _e254.x);
    let _e258 = tp;
    let _e260 = tp;
    let _e262 = tp;
    let _e267 = tp;
    let _e269 = w_2;
    depth_4 = ((_e258.y / (_e260.y - _e262.x)) * (1f - (_e267.x / _e269)));
    let _e274 = tile_2;
    let _e276 = global.tile_rects[_e274];
    let _e277 = uv_6;
    let _e278 = depth_4;
    let _e279 = global.atlas_params;
    let _e281 = shadow_pcf_atlas(_e276, _e277, _e278, _e279.x);
    return _e281;
}

fn surface(s_1: ptr<function, Surface>) {
    return;
}

fn D_GGX(NoH: f32, a_7: f32) -> f32 {
    var NoH_1: f32;
    var a_8: f32;
    var a2_: f32;
    var f_3: f32;

    NoH_1 = NoH;
    a_8 = a_7;
    let _e92 = a_8;
    let _e93 = a_8;
    a2_ = (_e92 * _e93);
    let _e96 = NoH_1;
    let _e97 = a2_;
    let _e99 = NoH_1;
    let _e101 = NoH_1;
    f_3 = ((((_e96 * _e97) - _e99) * _e101) + 1f);
    let _e106 = a2_;
    let _e107 = f_3;
    let _e109 = f_3;
    return (_e106 / ((PI * _e107) * _e109));
}

fn V_SmithGGXCorrelated(NoV: f32, NoL: f32, a_9: f32) -> f32 {
    var NoV_1: f32;
    var NoL_1: f32;
    var a_10: f32;
    var a2_1: f32;
    var gv: f32;
    var gl: f32;

    NoV_1 = NoV;
    NoL_1 = NoL;
    a_10 = a_9;
    let _e94 = a_10;
    let _e95 = a_10;
    a2_1 = (_e94 * _e95);
    let _e98 = NoL_1;
    let _e99 = NoV_1;
    let _e100 = NoV_1;
    let _e103 = a2_1;
    let _e106 = a2_1;
    gv = (_e98 * sqrt((((_e99 * _e100) * (1f - _e103)) + _e106)));
    let _e111 = NoV_1;
    let _e112 = NoL_1;
    let _e113 = NoL_1;
    let _e116 = a2_1;
    let _e119 = a2_1;
    gl = (_e111 * sqrt((((_e112 * _e113) * (1f - _e116)) + _e119)));
    let _e125 = gv;
    let _e126 = gl;
    return (0.5f / max((_e125 + _e126), 0.00001f));
}

fn F_Schlick(VoH: f32, f0_: vec3<f32>) -> vec3<f32> {
    var VoH_1: f32;
    var f0_1: vec3<f32>;

    VoH_1 = VoH;
    f0_1 = f0_;
    let _e92 = f0_1;
    let _e94 = f0_1;
    let _e98 = VoH_1;
    return (_e92 + ((vec3(1f) - _e94) * pow((1f - _e98), 5f)));
}

fn env_brdf_approx(f0_2: vec3<f32>, roughness_4: f32, NoV_2: f32) -> vec3<f32> {
    var f0_3: vec3<f32>;
    var roughness_5: f32;
    var NoV_3: f32;
    var c0_: vec4<f32> = vec4<f32>(-1f, -0.0275f, -0.572f, 0.022f);
    var c1_: vec4<f32> = vec4<f32>(1f, 0.0425f, 1.04f, -0.04f);
    var r_8: vec4<f32>;
    var a004_: f32;
    var ab: vec2<f32>;

    f0_3 = f0_2;
    roughness_5 = roughness_4;
    NoV_3 = NoV_2;
    let _e110 = roughness_5;
    let _e111 = c0_;
    let _e113 = c1_;
    r_8 = ((_e110 * _e111) + _e113);
    let _e116 = r_8;
    let _e118 = r_8;
    let _e123 = NoV_3;
    let _e127 = r_8;
    let _e130 = r_8;
    a004_ = ((min((_e116.x * _e118.x), exp2((-9.28f * _e123))) * _e127.x) + _e130.y);
    let _e138 = a004_;
    let _e140 = r_8;
    ab = ((vec2<f32>(-1.04f, 1.04f) * _e138) + _e140.zw);
    let _e144 = f0_3;
    let _e145 = ab;
    let _e148 = ab;
    return ((_e144 * _e145.x) + vec3(_e148.y));
}

fn surface_preset() -> Surface {
    var uv_base: vec2<f32>;
    var base: vec4<f32>;
    var s_2: Surface;

    let _e88 = frag_uv_1;
    uv_base = _e88;
    let _e90 = uv_base;
    let _e91 = textureSample(tex_texture, tex_sampler, _e90);
    let _e92 = srgb_to_linear_1(_e91);
    let _e93 = frag_color_1;
    base = (_e92 * _e93);
    let _e98 = base;
    s_2.albedo = _e98.xyz;
    let _e101 = base;
    s_2.alpha = _e101.w;
    let _e104 = vertex_normal();
    s_2.normal = _e104;
    s_2.emissive = vec3(0f);
    s_2.metallic = 0f;
    s_2.smoothness = 0.5f;
    s_2.occlusion = 1f;
    s_2.refraction = 0f;
    let _e116 = s_2;
    return _e116;
}

fn main_1() {
    var s_3: Surface;

    let _e88 = surface_preset();
    s_3 = _e88;
    surface((&s_3));
    let _e92 = s_3;
    let _e94 = global_1.draw_params;
    if (_e92.alpha < _e94.x) {
        discard;
    } else {
        return;
    }
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @location(1) frag_color: vec4<f32>, @location(2) frag_normal: vec3<f32>, @location(3) frag_world_pos: vec3<f32>, @location(4) frag_tangent: vec4<f32>, @location(5) frag_uv2_: vec2<f32>, @builtin(position) gl_FragCoord: vec4<f32>, @builtin(front_facing) gl_FrontFacing: bool) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    frag_color_1 = frag_color;
    frag_normal_1 = frag_normal;
    frag_world_pos_1 = frag_world_pos;
    frag_tangent_1 = frag_tangent;
    frag_uv2_1 = frag_uv2_;
    gl_FragCoord_1 = gl_FragCoord;
    gl_FrontFacing_1 = gl_FrontFacing;
    main_1();
    let _e131 = out_color;
    return FragmentOutput(_e131);
}
