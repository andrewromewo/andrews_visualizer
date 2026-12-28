/// Compiled when the app starts, so building needs only the Command Line Tools, not Xcode.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 view;    // width, height, seconds, artwork present
    float4 levels;  // bass, mid, treble, beat
    float4 motion;  // history row (fractional), record angle, scene mix, frame seed
    float4 scenes;  // from, to
    float4 ground;
    float4 accent[3];
};

constant float ROWS = 512.0;
constant float PI = 3.14159265;
constexpr sampler historySampler(filter::linear, s_address::clamp_to_edge, t_address::repeat);
constexpr sampler artSampler(filter::linear, mip_filter::linear, address::mirrored_repeat);

struct VOut { float4 pos [[position]]; };

vertex VOut fullscreen(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return { float4(p * 2 - 1, 0, 1) };
}

struct Scene {
    constant Uniforms &u;
    texture2d<float> history;
    texture2d<float> art;

    // Loudness of a frequency (0 low ... 1 high) at a moment in the past.
    float heard(float freq, float row) { return moment(freq, row).r; }
    // The same with neighbouring frequencies blended, for smooth outlines.
    float heardSoft(float freq, float row) { return moment(freq, row).g; }

    float2 moment(float freq, float row) {
        row = clamp(row, u.motion.x - ROWS + 4.0, floor(u.motion.x));
        return history.sample(historySampler, float2(freq, (row + 0.5) / ROWS), level(0)).rg;
    }

    float3 tint(float t) {
        t = saturate(t) * 2.0;
        return t < 1.0 ? mix(u.accent[0].rgb, u.accent[1].rgb, smoothstep(0.0, 1.0, t))
                       : mix(u.accent[1].rgb, u.accent[2].rgb, smoothstep(0.0, 1.0, t - 1.0));
    }

    float3 cover(float2 uv, float lod) {
        if (u.view.w > 0.5) return art.sample(artSampler, uv, level(lod)).rgb;
        return mix(tint(uv.x), tint(1.0 - uv.y), 0.5) * 0.8;
    }

    // 1. A record cut live: every groove is one moment of the song, drifting outward.
    float3 grooves(float2 p) {
        float px = 2.0 / u.view.y;
        float r = length(p);
        float label = 0.31 + 0.012 * u.levels.w;
        float3 col = u.ground.rgb;

        float sway = 0.12 * sin(u.view.z * 0.11);
        float2 q = float2(p.x * cos(sway) - p.y * sin(sway), p.x * sin(sway) + p.y * cos(sway));
        float freq = abs(atan2(q.x, -q.y)) / PI;

        const float perRow = 0.0036, spacing = 6.0;
        float start = label + 0.035;
        if (r > start) {
            float row = u.motion.x - (r - start) / perRow;
            float ring = floor(row / spacing);
            float across = abs(row / spacing - ring - 0.5);
            float moment = ring * spacing + spacing * 0.5;
            float v = heard(freq * 0.97 + 0.01, moment);
            float kick = heard(0.09, moment);
            float aa = px / (perRow * spacing);
            float width = 0.06 + 0.42 * v;
            float line = 1.0 - smoothstep(width - aa, width + aa, across);
            float age = saturate((u.motion.x - moment) / 490.0);
            float3 c = tint(freq * 1.1 - 0.05);
            float shine = pow(abs(cos(atan2(p.y, p.x) - 0.7 - 0.05 * u.view.z)), 30.0);
            float3 lit = c * (0.14 + 0.18 * kick + 1.5 * v * v + 0.75 * v);
            lit = mix(lit, float3(1.0), 0.55 * smoothstep(0.72, 1.0, v));
            lit += mix(c, float3(1.0), 0.5) * shine * 0.16;
            col += lit * line * pow(1.0 - age, 1.1);
            col += c * v * 0.22 * (1.0 - age);
        }

        float edge = smoothstep(label + px, label - px, r);
        if (edge > 0.0) {
            float a = u.motion.y;
            float2 s = float2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)) / label;
            float3 face = cover(float2(s.x, -s.y) * 0.5 + 0.5, log2(max(px / label * 256.0, 1.0)));
            face *= 1.0 - 0.35 * smoothstep(0.985 - px / label, 0.985, length(s));
            col = mix(col, face, edge);
            col = mix(col, u.ground.rgb, smoothstep(0.014 + px, 0.014 - px, r));
        }
        return col;
    }

    // 2. The song as a mountain range receding under an album-cover sun.
    float3 ridges(float2 p) {
        float px = 2.0 / u.view.y;
        const float spacing = 8.0;
        const int count = 52;
        float2 sun = p - float2(0.0, 0.42);
        float sunR = 0.40 + 0.015 * u.levels.w;
        float d = length(sun);

        float3 col = u.ground.rgb + u.accent[0].rgb * 0.10 * exp(-3.0 * abs(p.y - 0.1));
        col += tint(0.35) * (0.10 + 0.35 * u.levels.x) * exp(-4.5 * max(d - sunR, 0.0));
        float3 disc = cover(float2(sun.x, -sun.y) / sunR * 0.5 + 0.5, log2(max(px / sunR * 256.0, 1.0)));
        col = mix(col, disc, smoothstep(sunR + px, sunR - px, d));

        float base = floor(u.motion.x / spacing);
        float phase = u.motion.x / spacing - base;
        float3 glow = float3(0.0);
        for (int i = 0; i < count; i++) {
            float n = float(i) + phase;
            float z = 1.0 + n * 0.08;
            float y = 0.40 - 1.62 / z;
            float amp = 0.62 / pow(z, 0.8);
            if (p.y > y + amp + 0.02) continue;          // well above this ridge
            float x = abs(p.x) * mix(1.0, z, 0.42) / 1.9;
            float fade = 1.0 - smoothstep(0.55, 1.0, n / float(count));
            // Two samples give the height and its slope.
            const float e = 0.003;
            float when = (base - float(i)) * spacing;
            float reach = (1.0 - smoothstep(0.75, 1.05, x)) * fade;
            float h1 = heardSoft((x - e) * 0.95 + 0.012, when) * reach;
            float h2 = heardSoft((x + e) * 0.95 + 0.012, when) * reach;
            float h = 0.5 * (h1 + h2);
            float slope = (h2 - h1) * amp * mix(1.0, z, 0.42) / (2.0 * e * 1.9);
            float gap = p.y - (y + h * amp);
            float dist = abs(gap) / sqrt(1.0 + slope * slope);
            float3 c = tint(n / float(count) * 0.9 + 0.1 * h);
            float width = px * (0.9 + 1.4 / z);
            float line = 1.0 - smoothstep(width, width + 1.5 * px, dist);
            float3 lit = mix(c, float3(1.0), 0.45 * smoothstep(0.5, 1.0, h)) * (0.35 + 1.1 * h);
            glow += lit * line * fade + c * h * fade * 0.10 * exp(-dist * 38.0);
            if (gap < 0.0) {                              // inside: hides everything behind
                col = u.ground.rgb * 0.7 + c * 0.16 * h * h * fade * exp(gap * 5.0);
                break;
            }
        }
        return col + glow;
    }

    float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
                   mix(hash(i + float2(0, 1)), hash(i + 1.0), f.x), f.y);
    }
    float fbm(float2 p, int octaves) {
        float v = 0.0, a = 0.5;
        for (int i = 0; i < octaves; i++) {
            v += a * noise(p);
            p = float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + 17.0;
            a *= 0.5;
        }
        return v;
    }

    // 3. The cover melted into liquid, with loud frequencies lighting its contours.
    float3 melt(float2 p) {
        float t = u.view.z * 0.07;
        float r = length(p);
        float pulse = heard(0.09, u.motion.x - r * 45.0);      // bass travels out from the middle
        float2 s = p * (1.15 - 0.10 * pulse);
        float2 q = float2(fbm(s + t, 3), fbm(s + float2(5.2, 1.3) - t, 3));
        float2 w = s + (1.5 + 0.5 * u.levels.x) * (q - 0.5);
        float2 k = float2(fbm(w * 1.4 + float2(1.7, 9.2) + t * 1.6, 3), fbm(w * 1.4 + float2(8.3, 2.8) - t * 1.3, 3));
        float3 col = cover(0.5 + (k - 0.47) * 1.9, 4.2);
        float height = fbm(w + 2.2 * k, 3);
        col = pow(col, float3(1.15)) * (0.30 + 0.95 * smoothstep(0.2, 0.8, height) + 0.35 * pulse);

        float v = heard(saturate(height * 1.35 - 0.2), u.motion.x - 1.0);
        float contour = height * 15.0;
        float aa = fwidth(contour);
        float line = abs(fract(contour) - 0.5);
        float width = 0.02 + 0.22 * v;
        line = 1.0 - smoothstep(width, width + max(aa, 0.03), line);
        col += tint(height * 1.5 - 0.25) * line * (0.04 + 1.0 * v);
        col += u.ground.rgb;
        return col / (1.0 + 0.45 * max(col.r, max(col.g, col.b))) * 1.2;   // roll off highlights
    }

    float3 draw(float scene, float2 p) {
        if (scene < 0.5) return grooves(p);
        if (scene < 1.5) return ridges(p);
        return melt(p);
    }

    float3 shade(float2 pixel) {
        float2 p = float2(pixel.x * 2.0 - u.view.x, u.view.y - pixel.y * 2.0) / u.view.y;
        float3 col = draw(u.scenes.y, p);
        if (u.motion.z < 1.0) col = mix(draw(u.scenes.x, p), col, smoothstep(0.0, 1.0, u.motion.z));
        float2 e = pixel / u.view.xy - 0.5;
        col *= 1.0 - 0.55 * dot(e, e);
        col += (hash(pixel + u.motion.w) - 0.5) / 200.0;       // hides banding in dark gradients
        return saturate(col);
    }
};

fragment float4 visualizer(VOut in [[stage_in]],
                           constant Uniforms &u [[buffer(0)]],
                           texture2d<float> history [[texture(0)]],
                           texture2d<float> art [[texture(1)]]) {
    Scene s { u, history, art };
    return float4(s.shade(in.pos.xy), 1.0);
}
"""
