diagnostic(off, derivative_uniformity);
struct Params {
    params: vec4<f32>,
}

struct FragmentOutput {
    @location(0) out_ao: vec4<f32>,
}

var<private> frag_uv_1: vec2<f32>;
var<private> out_ao: vec4<f32>;
@group(2) @binding(0)
var ao_texture: texture_2d<f32>;
@group(2) @binding(1)
var ao_sampler: sampler;
@group(3) @binding(1)
var<uniform> global: Params;

fn main_1() {
    var size: vec2<i32>;
    var p: vec2<i32>;
    var centre: vec2<f32>;
    var weights: array<f32, 5> = array<f32, 5>(0.227027f, 0.1945946f, 0.1216216f, 0.054054f, 0.016216f);
    var sum: f32;
    var total: f32;
    var step_: vec2<i32>;
    var i: i32 = 1i;
    var side: i32;
    var s: vec2<f32>;
    var w: f32;
    var open: f32;

    let _e7 = textureDimensions(ao_texture, 0i);
    size = vec2<i32>(_e7);
    let _e10 = frag_uv_1;
    let _e11 = size;
    let _e17 = size;
    p = clamp(vec2<i32>((_e10 * vec2<f32>(_e11))), vec2(0i), (_e17 - vec2(1i)));
    let _e23 = p;
    let _e25 = textureLoad(ao_texture, _e23, 0i);
    centre = _e25.xy;
    let _e35 = centre;
    let _e39 = weights[0];
    sum = (_e35.x * _e39);
    let _e44 = weights[0];
    total = _e44;
    let _e46 = global.params;
    step_ = vec2<i32>(_e46.xy);
    loop {
        let _e52 = i;
        if !((_e52 <= 4i)) {
            break;
        }
        {
            side = -1i;
            loop {
                let _e62 = side;
                if !((_e62 <= 1i)) {
                    break;
                }
                {
                    let _e69 = p;
                    let _e70 = step_;
                    let _e71 = i;
                    let _e73 = side;
                    let _e78 = size;
                    let _e84 = textureLoad(ao_texture, clamp((_e69 + ((_e70 * _e71) * _e73)), vec2(0i), (_e78 - vec2(1i))), 0i);
                    s = _e84.xy;
                    let _e87 = i;
                    let _e89 = weights[_e87];
                    let _e90 = s;
                    let _e92 = centre;
                    let _e97 = centre;
                    w = (_e89 * exp((-(abs((_e90.y - _e92.y))) / max((_e97.y * 0.1f), 0.001f))));
                    let _e107 = sum;
                    let _e108 = s;
                    let _e110 = w;
                    sum = (_e107 + (_e108.x * _e110));
                    let _e113 = total;
                    let _e114 = w;
                    total = (_e113 + _e114);
                }
                continuing {
                    let _e66 = side;
                    side = (_e66 + 2i);
                }
            }
        }
        continuing {
            let _e56 = i;
            i = (_e56 + 1i);
        }
    }
    let _e116 = sum;
    let _e117 = total;
    open = (_e116 / _e117);
    let _e120 = open;
    let _e121 = centre;
    let _e124 = open;
    let _e125 = global.params;
    out_ao = vec4<f32>(_e120, _e121.y, mix(1f, _e124, _e125.z), 1f);
    return;
}

@fragment
fn main(@location(0) frag_uv: vec2<f32>) -> FragmentOutput {
    frag_uv_1 = frag_uv;
    main_1();
    let _e13 = out_ao;
    return FragmentOutput(_e13);
}
