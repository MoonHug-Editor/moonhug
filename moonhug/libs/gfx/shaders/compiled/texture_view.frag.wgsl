diagnostic(off, derivative_uniformity);
struct Params {
    uv: vec4<f32>,
    channels: vec4<f32>,
    view: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_color: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_color: vec4<f32>;
@group(2) @binding(0)
var tex_texture: texture_2d<f32>;
@group(2) @binding(1)
var tex_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;
var<private> gl_FragCoord_1: vec4<f32>;

fn main_1() {
    var at: vec2<f32>;
    var c: vec4<f32>;
    var cell: f32;
    var square: vec2<f32>;
    var local: vec3<f32>;
    var checker: vec3<f32>;
    var color_count: f32;
    var rgb: vec3<f32>;
    var alpha: f32 = 1f;
    var local_1: f32;
    var local_2: f32;

    let _e10 = global.uv;
    let _e12 = global.uv;
    let _e14 = frag_uv_1;
    at = mix(_e10.xy, _e12.zw, _e14);
    let _e17 = at;
    let _e18 = global.view;
    let _e20 = textureSampleLevel(tex_texture, tex_sampler, _e17, _e18.x);
    c = _e20;
    let _e22 = global.view;
    cell = max(_e22.y, 1f);
    let _e28 = gl_FragCoord_1;
    let _e30 = cell;
    square = floor((_e28.xy / vec2(_e30)));
    let _e35 = square;
    let _e37 = square;
    let _e39 = (_e35.x + _e37.y);
    if ((_e39 - (floor((_e39 / 2f)) * 2f)) < 0.5f) {
        local = vec3(0.32f);
    } else {
        local = vec3(0.22f);
    }
    let _e52 = local;
    checker = _e52;
    let _e54 = global.channels;
    let _e56 = global.channels;
    let _e59 = global.channels;
    color_count = ((_e54.x + _e56.y) + _e59.z);
    let _e66 = color_count;
    let _e69 = global.channels;
    if ((_e66 == 0f) && (_e69.w > 0.5f)) {
        {
            let _e74 = c;
            rgb = vec3(_e74.w);
        }
    } else {
        let _e77 = color_count;
        if (_e77 == 1f) {
            {
                let _e80 = c;
                let _e82 = global.channels;
                rgb = vec3(dot(_e80.xyz, _e82.xyz));
                let _e86 = global.channels;
                if (_e86.w > 0.5f) {
                    let _e90 = c;
                    local_1 = _e90.w;
                } else {
                    local_1 = 1f;
                }
                let _e94 = local_1;
                alpha = _e94;
            }
        } else {
            {
                let _e95 = c;
                let _e97 = global.channels;
                rgb = (_e95.xyz * _e97.xyz);
                let _e100 = global.channels;
                if (_e100.w > 0.5f) {
                    let _e104 = c;
                    local_2 = _e104.w;
                } else {
                    local_2 = 1f;
                }
                let _e108 = local_2;
                alpha = _e108;
            }
        }
    }
    let _e109 = global.view;
    if (_e109.z < 0.5f) {
        alpha = 1f;
    }
    let _e114 = checker;
    let _e115 = rgb;
    let _e116 = alpha;
    let _e118 = mix(_e114, _e115, vec3(_e116));
    out_color = vec4<f32>(_e118.x, _e118.y, _e118.z, 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>, @builtin(position) gl_FragCoord: vec4<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    gl_FragCoord_1 = gl_FragCoord;
    main_1();
    let _e19 = out_color;
    return FragmentOutput(_e19);
}
