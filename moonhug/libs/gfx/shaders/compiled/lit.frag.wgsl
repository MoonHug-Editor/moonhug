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

struct LitMaterial {
    lit_params: vec4<f32>,
    lit_emission: vec4<f32>,
    lit_uv: vec4<f32>,
    lit_flags: vec4<f32>,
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
@group(3) @binding(1)
var<uniform> global_3: LitMaterial;
@group(2) @binding(2)
var metallic_roughness_map_texture: texture_2d<f32>;
@group(2) @binding(3)
var metallic_roughness_map_sampler: sampler;
@group(2) @binding(4)
var normal_map_texture: texture_2d<f32>;
@group(2) @binding(5)
var normal_map_sampler: sampler;
@group(2) @binding(6)
var occlusion_map_texture: texture_2d<f32>;
@group(2) @binding(7)
var occlusion_map_sampler: sampler;
@group(2) @binding(8)
var emission_map_texture: texture_2d<f32>;
@group(2) @binding(9)
var emission_map_sampler: sampler;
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
    let _e108 = l_3;
    if (_e108.pos_type.w < 0.5f) {
        return 1f;
    }
    let _e114 = l_3;
    range = max(_e114.dir_range.w, 0.0001f);
    let _e120 = dist_2;
    let _e121 = range;
    ratio = (_e120 / _e121);
    let _e125 = ratio;
    let _e126 = ratio;
    a_3 = clamp((1f - (_e125 * _e126)), 0f, 1f);
    let _e133 = a_3;
    let _e134 = a_3;
    a_3 = (_e133 * _e134);
    let _e136 = l_3;
    if (_e136.pos_type.w > 1.5f) {
        {
            let _e141 = to_frag_1;
            let _e142 = l_3;
            cos_a = dot(_e141, _e142.dir_range.xyz);
            let _e147 = l_3;
            inner = _e147.params.x;
            let _e151 = l_3;
            outer = _e151.color_outer.w;
            let _e155 = a_3;
            let _e156 = cos_a;
            let _e157 = outer;
            let _e159 = inner;
            let _e160 = outer;
            a_3 = (_e155 * clamp(((_e156 - _e157) / max((_e159 - _e160), 0.0001f)), 0f, 1f));
        }
    }
    let _e169 = a_3;
    return _e169;
}

fn srgb_to_linear(c_3: vec3<f32>) -> vec3<f32> {
    var c_4: vec3<f32>;

    c_4 = c_3;
    let _e104 = c_4;
    let _e114 = c_4;
    let _e118 = c_4;
    return mix(pow(((_e104 + vec3(0.055f)) / vec3(1.055f)), vec3(2.4f)), (_e114 / vec3(12.92f)), select(vec3(0f), vec3(1f), (_e118 <= vec3(0.04045f))));
}

fn srgb_to_linear_1(c_5: vec4<f32>) -> vec4<f32> {
    var c_6: vec4<f32>;

    c_6 = c_5;
    let _e104 = c_6;
    let _e106 = srgb_to_linear(_e104.xyz);
    let _e107 = c_6;
    return vec4<f32>(_e106.x, _e106.y, _e106.z, _e107.w);
}

fn vertex_normal() -> vec3<f32> {
    var n_4: vec3<f32>;
    var local_5: vec3<f32>;

    let _e102 = frag_normal_1;
    n_4 = normalize(_e102);
    let _e106 = gl_FrontFacing_1;
    if _e106 {
        let _e107 = n_4;
        local_5 = _e107;
    } else {
        let _e108 = n_4;
        local_5 = -(_e108);
    }
    let _e111 = local_5;
    return _e111;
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
    let _e107 = frag_normal_1;
    n_5 = normalize(_e107);
    let _e110 = tangent_normal_1;
    let _e112 = strength_1;
    let _e113 = (_e110.xy * _e112);
    let _e114 = tangent_normal_1;
    tn = vec3<f32>(_e113.x, _e113.y, _e114.z);
    let _e122 = frag_tangent_1;
    let _e124 = frag_tangent_1;
    if (dot(_e122.xyz, _e124.xyz) > 0.00000001f) {
        {
            let _e129 = frag_tangent_1;
            let _e131 = n_5;
            let _e132 = n_5;
            let _e133 = frag_tangent_1;
            t_4 = normalize((_e129.xyz - (_e131 * dot(_e132, _e133.xyz))));
            let _e139 = n_5;
            let _e140 = t_4;
            let _e142 = frag_tangent_1;
            if (_e142.w < 0f) {
                local_6 = -1f;
            } else {
                local_6 = 1f;
            }
            let _e150 = local_6;
            b = (cross(_e139, _e140) * _e150);
        }
    } else {
        {
            let _e152 = frag_world_pos_1;
            let _e153 = dpdx(_e152);
            dp1_ = _e153;
            let _e155 = frag_world_pos_1;
            let _e156 = dpdy(_e155);
            dp2_ = _e156;
            let _e158 = frag_uv_1;
            let _e159 = dpdx(_e158);
            duv1_ = _e159;
            let _e161 = frag_uv_1;
            let _e162 = dpdy(_e161);
            duv2_ = _e162;
            let _e164 = dp2_;
            let _e165 = n_5;
            dp2perp = cross(_e164, _e165);
            let _e168 = n_5;
            let _e169 = dp1_;
            dp1perp = cross(_e168, _e169);
            let _e172 = dp2perp;
            let _e173 = duv1_;
            let _e176 = dp1perp;
            let _e177 = duv2_;
            t_4 = ((_e172 * _e173.x) + (_e176 * _e177.x));
            let _e181 = dp2perp;
            let _e182 = duv1_;
            let _e185 = dp1perp;
            let _e186 = duv2_;
            b = ((_e181 * _e182.y) + (_e185 * _e186.y));
            let _e190 = t_4;
            let _e191 = t_4;
            let _e193 = b;
            let _e194 = b;
            invmax = inverseSqrt(max(max(dot(_e190, _e191), dot(_e193, _e194)), 0.000000000001f));
            let _e201 = t_4;
            let _e202 = invmax;
            t_4 = (_e201 * _e202);
            let _e204 = b;
            let _e205 = invmax;
            b = (_e204 * _e205);
        }
    }
    let _e207 = t_4;
    let _e208 = b;
    let _e209 = n_5;
    let _e223 = tn;
    r_7 = normalize((mat3x3<f32>(vec3<f32>(_e207.x, _e207.y, _e207.z), vec3<f32>(_e208.x, _e208.y, _e208.z), vec3<f32>(_e209.x, _e209.y, _e209.z)) * _e223));
    let _e227 = gl_FrontFacing_1;
    if _e227 {
        let _e228 = r_7;
        local_7 = _e228;
    } else {
        let _e229 = r_7;
        local_7 = -(_e229);
    }
    let _e232 = local_7;
    return _e232;
}

fn perturb_normal_1(tangent_normal_2: vec3<f32>) -> vec3<f32> {
    var tangent_normal_3: vec3<f32>;

    tangent_normal_3 = tangent_normal_2;
    let _e105 = tangent_normal_3;
    let _e107 = perturb_normal(_e105, 1f);
    return _e107;
}

fn toksvig_smoothness(smoothness: f32, len: f32) -> f32 {
    var smoothness_1: f32;
    var len_1: f32;
    var spread: f32;
    var a_4: f32;

    smoothness_1 = smoothness;
    len_1 = len;
    let _e107 = len_1;
    len_1 = clamp(_e107, 0.001f, 1f);
    let _e112 = len_1;
    let _e118 = len_1;
    spread = (max(((1f - _e112) - 0.01f), 0f) / _e118);
    let _e122 = smoothness_1;
    let _e125 = smoothness_1;
    a_4 = ((1f - _e122) * (1f - _e125));
    let _e130 = a_4;
    let _e131 = a_4;
    let _e133 = spread;
    return (1f - sqrt(sqrt(clamp(((_e130 * _e131) + _e133), 0f, 1f))));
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
    let _e107 = n_7;
    let _e108 = dpdx(_e107);
    du = _e108;
    let _e110 = n_7;
    let _e111 = dpdy(_e110);
    dv = _e111;
    let _e114 = du;
    let _e115 = du;
    let _e117 = dv;
    let _e118 = dv;
    variance = (0.15f * (dot(_e114, _e115) + dot(_e117, _e118)));
    let _e124 = variance;
    kernel = min((2f * _e124), 0.2f);
    let _e129 = perceptual_roughness_1;
    let _e130 = perceptual_roughness_1;
    a_5 = (_e129 * _e130);
    let _e133 = a_5;
    let _e134 = a_5;
    let _e136 = kernel;
    return sqrt(sqrt(clamp(((_e133 * _e134) + _e136), 0f, 1f)));
}

fn view_dir() -> vec3<f32> {
    let _e103 = global.cam_pos;
    let _e105 = frag_world_pos_1;
    return normalize((_e103.xyz - _e105));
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
    let _e111 = rect_1;
    let _e113 = texel_1;
    lo = (_e111.xy + vec2((_e113 * 1.5f)));
    let _e119 = rect_1;
    let _e121 = rect_1;
    let _e124 = texel_1;
    hi = ((_e119.xy + _e121.zw) - vec2((_e124 * 1.5f)));
    let _e130 = rect_1;
    let _e132 = uv_2;
    let _e133 = rect_1;
    let _e137 = lo;
    let _e138 = hi;
    let _e140 = texel_1;
    t_5 = ((clamp((_e130.xy + (_e132 * _e133.zw)), _e137, _e138) / vec2(_e140)) - vec2(0.5f));
    let _e147 = t_5;
    f_1 = fract(_e147);
    let _e150 = t_5;
    let _e155 = texel_1;
    first = ((floor(_e150) - vec2(0.5f)) * _e155);
    let _e159 = f_1;
    let _e164 = f_1;
    wx = vec4<f32>((1f - _e159.x), 1f, 1f, _e164.x);
    let _e169 = f_1;
    let _e174 = f_1;
    wy = vec4<f32>((1f - _e169.y), 1f, 1f, _e174.y);
    loop {
        let _e182 = y;
        if !((_e182 < 4i)) {
            break;
        }
        {
            x_1 = 0i;
            loop {
                let _e191 = x_1;
                if !((_e191 < 4i)) {
                    break;
                }
                {
                    let _e198 = first;
                    let _e199 = x_1;
                    let _e200 = y;
                    let _e204 = texel_1;
                    let _e207 = textureSample(shadow_map_texture, shadow_map_sampler, (_e198 + (vec2<f32>(f32(_e199), f32(_e200)) * _e204)));
                    d_3 = _e207.x;
                    let _e210 = lit;
                    let _e211 = x_1;
                    let _e213 = wx[_e211];
                    let _e214 = y;
                    let _e216 = wy[_e214];
                    let _e218 = depth_1;
                    let _e219 = d_3;
                    lit = (_e210 + ((_e213 * _e216) * step(_e218, _e219)));
                }
                continuing {
                    let _e195 = x_1;
                    x_1 = (_e195 + 1i);
                }
            }
        }
        continuing {
            let _e186 = y;
            y = (_e186 + 1i);
        }
    }
    let _e223 = lit;
    return (_e223 / 9f);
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
    let _e111 = rect_3;
    let _e113 = texel_3;
    lo_1 = (_e111.xy + vec2((_e113 * 1.5f)));
    let _e119 = rect_3;
    let _e121 = rect_3;
    let _e124 = texel_3;
    hi_1 = ((_e119.xy + _e121.zw) - vec2((_e124 * 1.5f)));
    let _e130 = rect_3;
    let _e132 = uv_4;
    let _e133 = rect_3;
    let _e137 = lo_1;
    let _e138 = hi_1;
    let _e140 = texel_3;
    t_6 = ((clamp((_e130.xy + (_e132 * _e133.zw)), _e137, _e138) / vec2(_e140)) - vec2(0.5f));
    let _e147 = t_6;
    f_2 = fract(_e147);
    let _e150 = t_6;
    let _e155 = texel_3;
    first_1 = ((floor(_e150) - vec2(0.5f)) * _e155);
    let _e159 = f_2;
    let _e164 = f_2;
    wx_1 = vec4<f32>((1f - _e159.x), 1f, 1f, _e164.x);
    let _e169 = f_2;
    let _e174 = f_2;
    wy_1 = vec4<f32>((1f - _e169.y), 1f, 1f, _e174.y);
    loop {
        let _e182 = y_1;
        if !((_e182 < 4i)) {
            break;
        }
        {
            x_2 = 0i;
            loop {
                let _e191 = x_2;
                if !((_e191 < 4i)) {
                    break;
                }
                {
                    let _e198 = first_1;
                    let _e199 = x_2;
                    let _e200 = y_1;
                    let _e204 = texel_3;
                    let _e207 = textureSample(shadow_atlas_texture, shadow_atlas_sampler, (_e198 + (vec2<f32>(f32(_e199), f32(_e200)) * _e204)));
                    d_4 = _e207.x;
                    let _e210 = lit_1;
                    let _e211 = x_2;
                    let _e213 = wx_1[_e211];
                    let _e214 = y_1;
                    let _e216 = wy_1[_e214];
                    let _e218 = depth_3;
                    let _e219 = d_4;
                    lit_1 = (_e210 + ((_e213 * _e216) * step(_e218, _e219)));
                }
                continuing {
                    let _e195 = x_2;
                    x_2 = (_e195 + 1i);
                }
            }
        }
        continuing {
            let _e186 = y_1;
            y_1 = (_e186 + 1i);
        }
    }
    let _e223 = lit_1;
    return (_e223 / 9f);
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
    let _e107 = global.shadow_params;
    count = i32((_e107.y + 0.5f));
    let _e113 = count;
    if (_e113 == 0i) {
        return 1f;
    }
    let _e117 = global.shadow_params;
    end = _e117.z;
    let _e120 = world_pos_3;
    let _e121 = global.cam_pos;
    dist_3 = length((_e120 - _e121.xyz));
    let _e126 = dist_3;
    let _e127 = end;
    if (_e126 >= _e127) {
        return 1f;
    }
    let _e130 = end;
    let _e133 = end;
    let _e134 = dist_3;
    fade = smoothstep((_e130 * 0.9f), _e133, _e134);
    loop {
        let _e139 = c_7;
        let _e140 = count;
        if !((_e139 < _e140)) {
            break;
        }
        {
            let _e146 = world_pos_3;
            let _e147 = n_9;
            let _e148 = c_7;
            let _e150 = global.cascade_params[_e148];
            let _e152 = global.atlas_params;
            p_6 = (_e146 + (_e147 * (_e150.x * _e152.w)));
            let _e158 = c_7;
            let _e160 = global.cascade_vp[_e158];
            let _e161 = p_6;
            lp = (_e160 * vec4<f32>(_e161.x, _e161.y, _e161.z, 1f));
            let _e169 = lp;
            let _e171 = lp;
            ndc = (_e169.xyz / vec3(_e171.w));
            let _e176 = ndc;
            let _e183 = ndc;
            uv_5 = vec2<f32>(((_e176.x * 0.5f) + 0.5f), (0.5f - (_e183.y * 0.5f)));
            let _e191 = global.shadow_params;
            let _e194 = c_7;
            let _e196 = global.cascade_rects[_e194];
            margin = ((2f * _e191.x) / _e196.z);
            let _e200 = uv_5;
            let _e202 = margin;
            let _e204 = uv_5;
            let _e207 = margin;
            let _e211 = uv_5;
            let _e213 = margin;
            let _e216 = uv_5;
            let _e219 = margin;
            let _e223 = ndc;
            let _e228 = ndc;
            if ((((((_e200.x < _e202) || (_e204.x > (1f - _e207))) || (_e211.y < _e213)) || (_e216.y > (1f - _e219))) || (_e223.z < 0f)) || (_e228.z > 1f)) {
                continue;
            }
            let _e233 = c_7;
            let _e235 = global.cascade_rects[_e233];
            let _e236 = uv_5;
            let _e237 = ndc;
            let _e239 = c_7;
            let _e241 = global.cascade_params[_e239];
            let _e244 = global.shadow_params;
            let _e246 = shadow_pcf_map(_e235, _e236, (_e237.z - _e241.y), _e244.x);
            lit_2 = _e246;
            let _e248 = lit_2;
            let _e250 = fade;
            return mix(_e248, 1f, _e250);
        }
        continuing {
            let _e143 = c_7;
            c_7 = (_e143 + 1i);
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
    let _e109 = l_5;
    count_1 = i32((_e109.params.z + 0.5f));
    let _e116 = count_1;
    if (_e116 == 0i) {
        return 1f;
    }
    let _e120 = l_5;
    tile_2 = i32((_e120.params.y + 0.5f));
    let _e127 = world_pos_5;
    let _e128 = l_5;
    d_5 = (_e127 - _e128.pos_type.xyz);
    let _e133 = count_1;
    if (_e133 == 6i) {
        {
            let _e136 = d_5;
            a_6 = abs(_e136);
            let _e139 = a_6;
            let _e141 = a_6;
            let _e144 = a_6;
            let _e146 = a_6;
            if ((_e139.x >= _e141.y) && (_e144.x >= _e146.z)) {
                let _e150 = tile_2;
                let _e151 = d_5;
                if (_e151.x > 0f) {
                    local_8 = 0i;
                } else {
                    local_8 = 1i;
                }
                let _e158 = local_8;
                tile_2 = (_e150 + _e158);
            } else {
                let _e160 = a_6;
                let _e162 = a_6;
                if (_e160.y >= _e162.z) {
                    let _e165 = tile_2;
                    let _e166 = d_5;
                    if (_e166.y > 0f) {
                        local_9 = 2i;
                    } else {
                        local_9 = 3i;
                    }
                    let _e173 = local_9;
                    tile_2 = (_e165 + _e173);
                } else {
                    let _e175 = tile_2;
                    let _e176 = d_5;
                    if (_e176.z > 0f) {
                        local_10 = 4i;
                    } else {
                        local_10 = 5i;
                    }
                    let _e183 = local_10;
                    tile_2 = (_e175 + _e183);
                }
            }
        }
    }
    let _e185 = tile_2;
    let _e187 = global.tile_params[_e185];
    tp = _e187;
    let _e189 = world_pos_5;
    let _e190 = n_11;
    let _e191 = tp;
    let _e193 = d_5;
    let _e196 = global.atlas_params;
    p_7 = (_e189 + (_e190 * ((_e191.z * length(_e193)) * _e196.z)));
    let _e202 = tile_2;
    let _e204 = global.tile_vp[_e202];
    let _e205 = p_7;
    lp_1 = (_e204 * vec4<f32>(_e205.x, _e205.y, _e205.z, 1f));
    let _e213 = lp_1;
    let _e215 = tp;
    if (_e213.w <= _e215.x) {
        return 1f;
    }
    let _e219 = lp_1;
    let _e221 = lp_1;
    ndc_1 = (_e219.xyz / vec3(_e221.w));
    let _e226 = ndc_1;
    let _e233 = ndc_1;
    uv_6 = vec2<f32>(((_e226.x * 0.5f) + 0.5f), (0.5f - (_e233.y * 0.5f)));
    let _e240 = uv_6;
    let _e244 = uv_6;
    let _e249 = uv_6;
    let _e254 = uv_6;
    let _e259 = ndc_1;
    if (((((_e240.x < 0f) || (_e244.x > 1f)) || (_e249.y < 0f)) || (_e254.y > 1f)) || (_e259.z > 1f)) {
        return 1f;
    }
    let _e265 = lp_1;
    let _e267 = global.atlas_params;
    let _e270 = tp;
    w_2 = max((_e265.w - _e267.y), _e270.x);
    let _e274 = tp;
    let _e276 = tp;
    let _e278 = tp;
    let _e283 = tp;
    let _e285 = w_2;
    depth_4 = ((_e274.y / (_e276.y - _e278.x)) * (1f - (_e283.x / _e285)));
    let _e290 = tile_2;
    let _e292 = global.tile_rects[_e290];
    let _e293 = uv_6;
    let _e294 = depth_4;
    let _e295 = global.atlas_params;
    let _e297 = shadow_pcf_atlas(_e292, _e293, _e294, _e295.x);
    return _e297;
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
    let _e108 = a_8;
    let _e109 = a_8;
    a2_ = (_e108 * _e109);
    let _e112 = NoH_1;
    let _e113 = a2_;
    let _e115 = NoH_1;
    let _e117 = NoH_1;
    f_3 = ((((_e112 * _e113) - _e115) * _e117) + 1f);
    let _e122 = a2_;
    let _e123 = f_3;
    let _e125 = f_3;
    return (_e122 / ((PI * _e123) * _e125));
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
    let _e110 = a_10;
    let _e111 = a_10;
    a2_1 = (_e110 * _e111);
    let _e114 = NoL_1;
    let _e115 = NoV_1;
    let _e116 = NoV_1;
    let _e119 = a2_1;
    let _e122 = a2_1;
    gv = (_e114 * sqrt((((_e115 * _e116) * (1f - _e119)) + _e122)));
    let _e127 = NoV_1;
    let _e128 = NoL_1;
    let _e129 = NoL_1;
    let _e132 = a2_1;
    let _e135 = a2_1;
    gl = (_e127 * sqrt((((_e128 * _e129) * (1f - _e132)) + _e135)));
    let _e141 = gv;
    let _e142 = gl;
    return (0.5f / max((_e141 + _e142), 0.00001f));
}

fn F_Schlick(VoH: f32, f0_: vec3<f32>) -> vec3<f32> {
    var VoH_1: f32;
    var f0_1: vec3<f32>;

    VoH_1 = VoH;
    f0_1 = f0_;
    let _e108 = f0_1;
    let _e110 = f0_1;
    let _e114 = VoH_1;
    return (_e108 + ((vec3(1f) - _e110) * pow((1f - _e114), 5f)));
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
    let _e126 = roughness_5;
    let _e127 = c0_;
    let _e129 = c1_;
    r_8 = ((_e126 * _e127) + _e129);
    let _e132 = r_8;
    let _e134 = r_8;
    let _e139 = NoV_3;
    let _e143 = r_8;
    let _e146 = r_8;
    a004_ = ((min((_e132.x * _e134.x), exp2((-9.28f * _e139))) * _e143.x) + _e146.y);
    let _e154 = a004_;
    let _e156 = r_8;
    ab = ((vec2<f32>(-1.04f, 1.04f) * _e154) + _e156.zw);
    let _e160 = f0_3;
    let _e161 = ab;
    let _e164 = ab;
    return ((_e160 * _e161.x) + vec3(_e164.y));
}

fn lit_map_uv(map_bit: i32) -> vec2<f32> {
    var map_bit_1: i32;
    var uv_7: vec2<f32>;
    var local_11: vec2<f32>;

    map_bit_1 = map_bit;
    let _e106 = global_3.lit_flags;
    let _e109 = map_bit_1;
    if ((i32(_e106.y) & _e109) != 0i) {
        let _e113 = frag_uv2_1;
        return _e113;
    }
    let _e114 = frag_uv_1;
    let _e115 = global_3.lit_uv;
    let _e118 = global_3.lit_uv;
    uv_7 = ((_e114 * _e115.xy) + _e118.zw);
    let _e122 = global_3.lit_flags;
    if (_e122.x > 0.5f) {
        let _e126 = uv_7;
        local_11 = clamp(_e126, vec2(0f), vec2(1f));
    } else {
        let _e132 = uv_7;
        local_11 = _e132;
    }
    let _e134 = local_11;
    return _e134;
}

fn surface_preset() -> Surface {
    var uv_base: vec2<f32>;
    var base: vec4<f32>;
    var s_2: Surface;
    var mr: vec4<f32>;
    var uv_n: vec2<f32>;
    var tn_1: vec3<f32>;
    var full: f32;

    let _e104 = frag_uv_1;
    uv_base = _e104;
    let _e107 = lit_map_uv(1i);
    uv_base = _e107;
    let _e108 = uv_base;
    let _e109 = textureSample(tex_texture, tex_sampler, _e108);
    let _e110 = srgb_to_linear_1(_e109);
    let _e111 = frag_color_1;
    base = (_e110 * _e111);
    let _e116 = base;
    s_2.albedo = _e116.xyz;
    let _e119 = base;
    s_2.alpha = _e119.w;
    let _e122 = vertex_normal();
    s_2.normal = _e122;
    s_2.emissive = vec3(0f);
    s_2.metallic = 0f;
    s_2.smoothness = 0.5f;
    s_2.occlusion = 1f;
    s_2.refraction = 0f;
    let _e135 = global_3.lit_emission;
    s_2.refraction = _e135.w;
    let _e138 = lit_map_uv(2i);
    let _e139 = textureSample(metallic_roughness_map_texture, metallic_roughness_map_sampler, _e138);
    mr = _e139;
    let _e142 = global_3.lit_params;
    let _e144 = mr;
    s_2.metallic = (_e142.x * _e144.z);
    let _e150 = global_3.lit_params;
    let _e153 = mr;
    s_2.smoothness = (1f - ((1f - _e150.y) * _e153.y));
    let _e157 = global_3.lit_params;
    if (_e157.z > 0f) {
        {
            let _e162 = lit_map_uv(4i);
            uv_n = _e162;
            let _e164 = uv_n;
            let _e165 = textureSample(normal_map_texture, normal_map_sampler, _e164);
            tn_1 = ((_e165.xyz * 2f) - vec3(1f));
            let _e174 = tn_1;
            let _e175 = global_3.lit_params;
            let _e177 = perturb_normal(_e174, _e175.z);
            s_2.normal = _e177;
            let _e178 = uv_n;
            let _e180 = textureSampleLevel(normal_map_texture, normal_map_sampler, _e178, 0f);
            full = length(((_e180.xyz * 2f) - vec3(1f)));
            let _e190 = s_2;
            let _e192 = tn_1;
            let _e194 = full;
            let _e198 = toksvig_smoothness(_e190.smoothness, (length(_e192) / max(_e194, 0.001f)));
            s_2.smoothness = _e198;
        }
    }
    let _e202 = lit_map_uv(8i);
    let _e203 = textureSample(occlusion_map_texture, occlusion_map_sampler, _e202);
    let _e205 = global_3.lit_params;
    s_2.occlusion = mix(1f, _e203.x, _e205.w);
    let _e209 = global_3.lit_emission;
    let _e212 = lit_map_uv(16i);
    let _e213 = textureSample(emission_map_texture, emission_map_sampler, _e212);
    let _e215 = srgb_to_linear(_e213.xyz);
    s_2.emissive = (_e209.xyz * _e215);
    let _e217 = s_2;
    return _e217;
}

fn main_1() {
    var s_3: Surface;
    var n_12: vec3<f32>;
    var roughness_6: f32;
    var v_1: vec3<f32>;
    var NoV_4: f32;
    var metallic: f32;
    var a_11: f32;
    var f0_4: vec3<f32>;
    var diffuse_color: vec3<f32>;
    var diffuse: vec3<f32> = vec3(0f);
    var specular: vec3<f32> = vec3(0f);
    var count_2: i32;
    var tile_3: i32;
    var geometric_n: vec3<f32>;
    var w_3: i32 = 0i;
    var bits: u32;
    var i: i32;
    var l_6: GpuLight;
    var L: vec3<f32>;
    var dist_4: f32;
    var d_6: vec3<f32>;
    var to_light: vec3<f32>;
    var NoL_2: f32;
    var atten: f32;
    var h_1: vec3<f32>;
    var NoH_2: f32;
    var VoH_2: f32;
    var F: vec3<f32>;
    var spec: vec3<f32>;
    var kd: vec3<f32>;
    var light: vec3<f32>;
    var screen_ao: vec2<f32>;
    var r_9: vec3<f32>;
    var irradiance: vec3<f32>;
    var reflected: vec3<f32>;
    var screen_1: vec4<f32>;
    var occlusion: f32;
    var env_f: vec3<f32>;
    var alpha: f32;
    var through: vec3<f32>;
    var color: vec3<f32>;

    let _e104 = surface_preset();
    s_3 = _e104;
    surface((&s_3));
    let _e108 = s_3;
    n_12 = normalize(_e108.normal);
    let _e113 = s_3;
    let _e119 = n_12;
    let _e120 = specular_aa(clamp((1f - _e113.smoothness), 0.045f, 1f), _e119);
    roughness_6 = _e120;
    let _e122 = s_3;
    let _e124 = global_1.draw_params;
    if (_e122.alpha < _e124.x) {
        discard;
    }
    let _e127 = global_1.draw_params;
    if (_e127.y > 0.5f) {
        {
            let _e131 = n_12;
            out_color = vec4<f32>(_e131.x, _e131.y, _e131.z, 1f);
            return;
        }
    }
    let _e137 = view_dir();
    v_1 = _e137;
    let _e139 = n_12;
    let _e140 = v_1;
    NoV_4 = max(dot(_e139, _e140), 0.0001f);
    let _e145 = s_3;
    metallic = clamp(_e145.metallic, 0f, 1f);
    let _e151 = roughness_6;
    let _e152 = roughness_6;
    a_11 = (_e151 * _e152);
    let _e157 = s_3;
    let _e159 = metallic;
    f0_4 = mix(vec3(0.04f), _e157.albedo, vec3(_e159));
    let _e163 = s_3;
    let _e166 = metallic;
    diffuse_color = (_e163.albedo * (1f - _e166));
    let _e176 = global.ambient_count;
    count_2 = i32((_e176.y + 0.5f));
    let _e182 = light_tile();
    tile_3 = _e182;
    let _e184 = vertex_normal();
    geometric_n = _e184;
    loop {
        let _e188 = w_3;
        let _e189 = count_2;
        if !((_e188 < ((_e189 + 31i) / 32i))) {
            break;
        }
        {
            let _e199 = tile_3;
            let _e200 = w_3;
            let _e201 = light_tile_word(_e199, _e200);
            bits = _e201;
            loop {
                let _e203 = bits;
                if !((_e203 != 0u)) {
                    break;
                }
                {
                    let _e207 = w_3;
                    let _e210 = bits;
                    i = ((_e207 * 32i) + i32(firstTrailingBit(_e210)));
                    let _e215 = bits;
                    let _e216 = bits;
                    bits = (_e215 & (_e216 - 1u));
                    let _e220 = i;
                    let _e222 = global_2.lights[_e220];
                    l_6 = _e222;
                    let _e224 = l_6;
                    let _e225 = light_lights_draw(_e224);
                    if !(_e225) {
                        continue;
                    }
                    dist_4 = 0f;
                    let _e230 = l_6;
                    if (_e230.pos_type.w < 0.5f) {
                        {
                            let _e235 = l_6;
                            L = _e235.dir_range.xyz;
                        }
                    } else {
                        {
                            let _e238 = frag_world_pos_1;
                            let _e239 = l_6;
                            d_6 = (_e238 - _e239.pos_type.xyz);
                            let _e244 = d_6;
                            dist_4 = length(_e244);
                            let _e246 = d_6;
                            let _e247 = dist_4;
                            L = (_e246 / vec3(max(_e247, 0.000001f)));
                        }
                    }
                    let _e252 = L;
                    to_light = -(_e252);
                    let _e255 = n_12;
                    let _e256 = to_light;
                    NoL_2 = max(dot(_e255, _e256), 0f);
                    let _e261 = NoL_2;
                    if (_e261 <= 0f) {
                        continue;
                    }
                    let _e264 = l_6;
                    let _e265 = L;
                    let _e266 = dist_4;
                    let _e267 = light_attenuation(_e264, _e265, _e266);
                    atten = _e267;
                    let _e269 = atten;
                    if (_e269 <= 0f) {
                        continue;
                    }
                    let _e272 = l_6;
                    if (_e272.pos_type.w < 0.5f) {
                        {
                            let _e277 = i;
                            let _e278 = global.shadow_params;
                            if (_e277 == i32((_e278.w + 0.5f))) {
                                let _e284 = atten;
                                let _e285 = frag_world_pos_1;
                                let _e286 = geometric_n;
                                let _e287 = cascade_shadow(_e285, _e286);
                                atten = (_e284 * _e287);
                            }
                        }
                    } else {
                        {
                            let _e289 = atten;
                            let _e290 = l_6;
                            let _e291 = frag_world_pos_1;
                            let _e292 = geometric_n;
                            let _e293 = punctual_shadow(_e290, _e291, _e292);
                            atten = (_e289 * _e293);
                        }
                    }
                    let _e295 = v_1;
                    let _e296 = to_light;
                    h_1 = normalize((_e295 + _e296));
                    let _e300 = n_12;
                    let _e301 = h_1;
                    NoH_2 = max(dot(_e300, _e301), 0f);
                    let _e306 = v_1;
                    let _e307 = h_1;
                    VoH_2 = max(dot(_e306, _e307), 0f);
                    let _e312 = VoH_2;
                    let _e313 = f0_4;
                    let _e314 = F_Schlick(_e312, _e313);
                    F = _e314;
                    let _e316 = NoH_2;
                    let _e317 = a_11;
                    let _e318 = D_GGX(_e316, _e317);
                    let _e319 = NoV_4;
                    let _e320 = NoL_2;
                    let _e321 = a_11;
                    let _e322 = V_SmithGGXCorrelated(_e319, _e320, _e321);
                    let _e324 = F;
                    spec = min((((_e318 * _e322) * _e324) * PI), vec3(100f));
                    let _e332 = F;
                    let _e335 = diffuse_color;
                    kd = ((vec3(1f) - _e332) * _e335);
                    let _e338 = l_6;
                    let _e341 = NoL_2;
                    let _e342 = atten;
                    light = (_e338.color_outer.xyz * (_e341 * _e342));
                    let _e346 = diffuse;
                    let _e347 = kd;
                    let _e348 = light;
                    diffuse = (_e346 + (_e347 * _e348));
                    let _e351 = specular;
                    let _e352 = spec;
                    let _e353 = light;
                    specular = (_e351 + (_e352 * _e353));
                }
            }
        }
        continuing {
            let _e196 = w_3;
            w_3 = (_e196 + 1i);
        }
    }
    let _e356 = screen_occlusion();
    screen_ao = _e356;
    let _e358 = diffuse;
    let _e359 = screen_ao;
    diffuse = (_e358 * _e359.y);
    let _e362 = specular;
    let _e363 = screen_ao;
    specular = (_e362 * _e363.y);
    let _e366 = v_1;
    let _e368 = n_12;
    r_9 = reflect(-(_e366), _e368);
    let _e371 = n_12;
    let _e372 = env_irradiance_at(_e371);
    irradiance = _e372;
    let _e374 = r_9;
    let _e375 = frag_world_pos_1;
    let _e376 = roughness_6;
    let _e377 = env_reflection(_e374, _e375, _e376);
    reflected = _e377;
    let _e379 = roughness_6;
    let _e380 = screen_reflection(_e379);
    screen_1 = _e380;
    let _e382 = reflected;
    let _e384 = screen_1;
    let _e388 = screen_1;
    reflected = ((_e382 * (1f - _e384.w)) + _e388.xyz);
    let _e391 = s_3;
    let _e393 = screen_ao;
    occlusion = min(_e391.occlusion, _e393.x);
    let _e397 = f0_4;
    let _e398 = roughness_6;
    let _e399 = NoV_4;
    let _e400 = env_brdf_approx(_e397, _e398, _e399);
    env_f = _e400;
    let _e402 = diffuse;
    let _e403 = diffuse_color;
    let _e404 = irradiance;
    let _e406 = occlusion;
    diffuse = (_e402 + ((_e403 * _e404) * _e406));
    let _e409 = specular;
    let _e410 = reflected;
    let _e411 = env_f;
    let _e413 = occlusion;
    specular = (_e409 + ((_e410 * _e411) * _e413));
    let _e416 = s_3;
    alpha = _e416.alpha;
    let _e419 = s_3;
    if (_e419.refraction > 0f) {
        {
            let _e423 = n_12;
            let _e424 = s_3;
            let _e426 = a_11;
            let _e427 = refracted(_e423, _e424.refraction, _e426);
            let _e428 = s_3;
            let _e432 = env_f;
            through = ((_e427 * _e428.albedo) * (vec3(1f) - _e432));
            let _e437 = through;
            let _e438 = diffuse;
            let _e439 = alpha;
            diffuse = mix(_e437, _e438, vec3(_e439));
            alpha = 1f;
        }
    }
    let _e443 = diffuse;
    let _e444 = specular;
    let _e446 = s_3;
    color = min(((_e443 + _e444) + _e446.emissive), vec3(4096f));
    let _e453 = color;
    let _e454 = global_1.fog_color;
    let _e456 = frag_world_pos_1;
    let _e457 = fog_amount(_e456);
    color = mix(_e453, _e454.xyz, vec3(_e457));
    let _e460 = color;
    let _e461 = alpha;
    out_color = vec4<f32>(_e460.x, _e460.y, _e460.z, _e461);
    return;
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
    let _e155 = out_color;
    return FragmentOutput(_e155);
}
