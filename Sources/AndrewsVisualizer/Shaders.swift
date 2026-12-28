/// Compiled when the app starts, so building needs only the Command Line Tools, not Xcode.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 view;    // width, height, seconds, artwork present
    float4 levels;  // bass, mid, treble, beat
    float4 motion;  // history row (fractional), record angle, reserved, frame seed
    float4 scenes;  // scene, reserved, artwork mix, previous artwork present
    float4 ground;
    float4 accent[3];
};

constant float ROWS = 512.0;
constant int WAVES = 14;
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
    constant float4 *waves;
    texture2d<float> history;
    texture2d<float> art;
    texture2d<float> oldArt;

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
        float3 fallback = mix(tint(uv.x), tint(1.0 - uv.y), 0.5) * 0.8;
        float3 current = u.view.w > 0.5 ? art.sample(artSampler, uv, level(lod)).rgb : fallback;
        if (u.scenes.z >= 1.0) return current;
        float3 previous = u.scenes.w > 0.5 ? oldArt.sample(artSampler, uv, level(lod)).rgb : fallback;
        return mix(previous, current, smoothstep(0.0, 1.0, u.scenes.z));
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

    // 4. Layers of light, each trailing a different moment of the music.
    float3 aurora(float2 p) {
        float t = u.view.z * 0.12;
        float3 col = u.ground.rgb * (0.7 + 0.6 * p.y);
        float2 cell = floor(p * 95.0);
        float star = hash(cell);
        float dist = length(fract(p * 95.0) - 0.5);
        col += smoothstep(0.988, 1.0, star) * exp(-dist * dist * 48.0)
             * (0.36 + 0.22 * sin(t * 9.0 + star * 800.0) + u.levels.z);
        for (int i = 0; i < 3; ++i) {
            float layer = float(i);
            float x = p.x + p.y * (0.16 + layer * 0.08) + 7.0 * layer;
            float fold = fbm(float2(x * 1.3 + t, t * 0.65 + layer), 3);
            float freq = 0.48 + 0.43 * sin(x * 1.65 + 0.6 * fold + t);
            float v = heardSoft(freq, u.motion.x - layer * 75.0 - abs(p.x) * 22.0);
            float base = -0.68 + 0.32 * layer + 0.22 * sin(x * 2.2 + t)
                       + 0.55 * (fold - 0.45) + 0.18 * v;
            float h = p.y - base;
            float shafts = noise(float2(x * 85.0 + fold * 20.0, t + layer));
            float curtain = smoothstep(-0.045, 0.035, h) * exp(-max(h, 0.0) * (4.8 - 2.6 * v));
            float glow = exp(-abs(h) * 13.0);
            float3 light = tint(0.12 + 0.31 * layer + 0.38 * h + 0.14 * sin(x + t));
            col += light * (curtain * (0.22 + shafts * shafts) + glow * 0.24) * (0.48 + v * 1.6);
        }
        return col;
    }

    // The Golden Gate, centred on x = 0, with the Marin hills behind it.
    // Every suspender cable is a note: low in the middle, high at the ends.
    float3 goldenGate(float3 col, float x, float y, float3 night, float3 dusk, float3 gold) {
        const float towers = 31.0, top = 78.0, deck = 19.0;
        float3 orange = float3(1.0, 0.34, 0.13);
        float ax = abs(x);

        float farHill = floor(27.0 + 9.0 * sin(x * 0.045 + 2.2) + 4.0 * sin(x * 0.13));
        float nearHill = floor(15.0 + 8.0 * sin(x * 0.06 + 4.4) + 2.0 * sin(x * 0.21));
        if (y < farHill) col = mix(night, dusk, 0.30);
        if (y < nearHill) col = mix(night, dusk, 0.12) * 0.8;

        // Main cable: a parabola between the towers, falling to the deck outside them.
        float cable = ax <= towers ? deck + 5.0 + (top - deck - 7.0) * (ax / towers) * (ax / towers)
                                   : top - 2.0 - (ax - towers) * 1.75;
        cable = floor(cable);
        float note = heardSoft(0.05 + 0.85 * saturate(ax / 60.0), u.motion.x - 1.0);
        if (y > deck && y < cable && fmod(ax, 4.0) == 1.0)
            col = mix(col, mix(orange, gold, note), 0.30 + 0.70 * note);
        float steep = ax <= towers ? floor(ax * 0.11) : 1.0;
        if (y > deck && y <= cable && y >= cable - steep) col = orange;
        if (y == cable && fmod(ax, 4.0) == 1.0) col = mix(orange, gold + 0.2, 0.35 + 0.65 * note);

        if (y <= deck && y > deck - 4.0) {                     // roadway and its truss
            col = y == deck ? orange : (y == deck - 3.0 || fmod(x + 400.0, 3.0) == 0.0 ? orange * 0.55 : col * 0.6);
        }
        if (y == deck + 1.0 && fmod(ax, 6.0) == 0.0) col = gold * (0.7 + 0.6 * u.levels.x);

        // Towers: two stepped legs joined by struts.
        float tx = ax - towers, side = abs(tx);
        float outer = y > 60.0 ? 3.0 : (y > deck ? 4.0 : 5.0);
        if (y <= top && side <= outer) {
            bool leg = side >= outer - 1.0;
            bool strut = y > top - 4.0 || (y > deck && fmod(top - y, 15.0) < 3.0) || (y < 5.0);
            if (leg || strut) col = orange * (x * tx > 0.0 ? 0.68 : 1.0);
        }
        if (side == 0.0 && y == top + 1.0) col = float3(1.0, 0.25, 0.2) * (0.7 + 0.8 * u.levels.w);
        return col;
    }

    // Salesforce Tower, centred on x = 0: a rounded taper with a video crown.
    float3 salesforceTower(float3 col, float x, float y, float3 night, float3 dusk, float3 gold) {
        const float top = 116.0, crown = 97.0;
        float t = y / (top + 3.0);
        float reach = floor(9.4 * pow(max(1.0 - pow(max(t, 0.0), 3.4), 0.0), 0.55));
        if (y > top || abs(x) > reach) return col;
        float3 glass = mix(float3(0.30, 0.36, 0.56), night, 0.35);
        float3 face = glass * (x > 0.0 ? 1.0 : 0.72);
        if (y >= crown) {
            float v = heardSoft(0.08 + 0.8 * (x + reach) / max(2.0 * reach, 1.0), u.motion.x - (top - y) * 1.5);
            float shimmer = noise(float2(x * 0.35, y * 0.3 - u.view.z * 0.8));
            face = mix(face, tint(shimmer * 0.7 + (y - crown) / 40.0) + 0.15, 0.40 + 0.60 * v);
            if (x == 0.0 && y > crown + 6.0) face *= 0.35;     // the notch in the crown
            if (y == crown) face = glass * 0.4;
        } else {
            if (fmod(y, 3.0) == 0.0) face *= 0.62;             // sunshades
            else if (abs(x) < reach && fmod(x + 30.0, 3.0) != 0.0) {
                float pane = hash(float2(floor((x + 30.0) / 3.0) + 71.0, floor(y / 3.0)));
                float v = heardSoft(0.1 + 0.7 * pane, u.motion.x - 1.0);
                face += gold * smoothstep(0.62, 0.95, pane + 0.5 * v) * (0.45 + 0.5 * v);
            }
        }
        if (x == reach) face = mix(face, gold, 0.6);           // edge facing the sun
        return face;
    }

    // 5. San Francisco in pixels. Reflect the same city coordinates across the quay.
    float3 skyline(float2 p) {
        float2 grid = floor(p * 90.0) + float2(0, 52);
        float t = u.view.z;
        float depth = max(0.0, -grid.y);
        float chop = noise(float2(grid.x * 0.09 + t * 1.4, grid.y * 7.0 + t));
        float x = grid.x, y = grid.y;
        if (depth > 0.0) {
            x += floor((chop - 0.5) * (4.0 + depth * 0.65 + u.levels.x * 9.0));
            y = floor(depth * (1.9 + chop * 0.8));
        }

        float3 night = float3(0.06, 0.045, 0.18) + u.ground.rgb;
        float3 dusk = mix(float3(1.0, 0.19, 0.48), tint(0.0), 0.42);
        float3 gold = mix(float3(1.0, 0.84, 0.42), tint(0.5), 0.4);
        float3 neon = mix(float3(0.12, 0.88, 1.0), tint(1.0), 0.4);
        float sky = floor(saturate((y - 25.0) / 108.0) * 24.0) / 24.0;
        float3 col = mix(dusk, night, smoothstep(0.0, 0.96, sky));
        float star = hash(float2(x, y));
        if (star > 0.994) col += sky * (0.55 + 0.25 * sin(star * 8000.0 + t * 2.0) + u.levels.z);

        float d = length(float2(x, y - 81.0));
        col += dusk * exp(-0.046 * max(d - 33.0, 0.0)) * (0.45 + u.levels.x);
        if (d < 35.0 && (y > 85.0 || fmod(y, 6.0) >= floor((93.0 - y) / 12.0))) {
            col = mix(dusk, gold + 0.18, saturate((y - 53.0) / 60.0));
        }

        // Looking west from the bay: downtown on the left, the bridge on the right.
        float halfWidth = 90.0 * u.view.x / u.view.y;
        float bridge = floor(halfWidth * 0.62);
        float shore = bridge - 49.0;
        float tower = -floor(halfWidth * 0.40);
        if (x > shore - 14.0) col = goldenGate(col, x - bridge, y, night, dusk, gold);

        // Each block listens to a different band. Deeper layers echo earlier notes.
        for (int i = 0; i < 3; i++) {
            if (i == 2) col = salesforceTower(col, x - tower, y, night, dusk, gold);
            float layer = float(i);
            float pitch = 9.0 + layer * 5.0;
            float block = floor((x + 4.0 + 17.0 * layer) / pitch);
            float local = x + 4.0 + 17.0 * layer - block * pitch;
            float middle = x - local + pitch * 0.5;
            if (middle > shore - 4.0) continue;
            float seed = hash(float2(block + 23.0, layer + 5.0));
            float style = hash(float2(block - 9.0, layer + 31.0));
            float band = 0.04 + 0.9 * fract(seed * 8.71);
            float level = heardSoft(band, u.motion.x - (2.0 - layer) * 12.0);
            float rise = smoothstep(13.0, 68.0, abs(block * pitch - 4.0 - 17.0 * layer));
            float roof = floor(14.0 + (0.48 + rise * 0.52) *
                (seed * (i == 1 ? 72.0 : 42.0) + 12.0 * level) - 4.0 * layer);
            if (abs(middle - tower) < 24.0) roof = min(roof, i == 2 ? 30.0 : 58.0);   // room for the tower
            float width = pitch - 1.0 - floor(style * 4.0);
            float center = floor(width * 0.5);
            float side = abs(local - center);
            float3 light = style < 0.4 ? neon : (style < 0.75 ? gold : dusk);
            float3 wall = mix(night + dusk * 0.35, float3(0.025, 0.02, 0.09), layer * 0.5);
            if (y >= roof) {
                if (style > 0.55 && side <= floor(width * 0.24) && y < roof + 4.0) col = wall;
                if (style > 0.72 && side == 0.0 && y <= roof + 13.0)
                    col = y == roof + 13.0 ? dusk * (1.0 + u.levels.w) : wall;
                continue;
            }
            if (local >= width) continue;
            col = wall * (local < center ? 1.0 : 0.76);
            if (i == 0) continue;
            float pane = hash(float2(floor(local / 3.0) + block * 13.0, floor(y / 4.0)));
            if (local > 0.0 && local < width - 1.0 && fmod(local, 3.0) != 0.0 && fmod(y, 4.0) < 2.0)
                col += light * (0.08 + smoothstep(0.65, 0.95, pane + level * 0.55) * (0.65 + level * 0.65));
            if (style < 0.33 && (local == 0.0 || y == roof - 1.0))
                col = light * (0.55 + level);
        }
        if (y < 3.0 && x <= shore) col = y == 2.0 && fmod(abs(x), 5.0) < 2.0 ? gold : night * 0.4;
        if (depth > 0.0) {
            col = night * 0.35 + col * (0.22 + 0.7 * chop) * (1.0 - depth * 0.012);
            if (chop > 0.78) col += neon * 0.25;
        }
        return col;
    }

    float3 draw(float scene, float2 p) {
        if (scene < 0.5) return grooves(p);
        if (scene < 1.5) return ridges(p);
        if (scene < 2.5) return melt(p);
        if (scene < 3.5) return aurora(p);
        return skyline(p);
    }

    float3 shade(float2 pixel) {
        float2 p = float2(pixel.x * 2.0 - u.view.x, u.view.y - pixel.y * 2.0) / u.view.y;
        float2 displacement = 0.0;
        float glint = 0.0;
        for (int i = 0; i < WAVES; ++i) {
            float4 wave = waves[i];                            // x, y, age 0...1, in use
            if (wave.w == 0.0) break;
            float2 delta = p - (wave.xy * 2.0 - 1.0) * float2(u.view.x / u.view.y, 1.0);
            float r = length(delta);
            if (r > 0.5) continue;
            float left = 1.0 - wave.z;
            float d = r - 0.30 * (1.0 - left * left);          // quick at first, then settles
            float amplitude = exp(-420.0 * d * d) * smoothstep(0.0, 0.12, wave.z) * left * left;
            displacement += delta / max(r, 0.02) * (0.012 * amplitude * sin(55.0 * d));
            glint += amplitude;
        }
        p += displacement;
        float3 col = draw(u.scenes.x, p);
        float2 e = pixel / u.view.xy - 0.5;
        col += u.accent[1].rgb * min(glint, 1.5) * 0.07;
        col *= 0.75 + 0.5 * u.ground.w;
        col *= 1.0 - 0.55 * dot(e, e);
        col += (hash(pixel + u.motion.w) - 0.5) / 200.0;       // hides banding in dark gradients
        return saturate(col);
    }
};

fragment float4 compositeScene(VOut in [[stage_in]],
                               constant float4 &params [[buffer(0)]],
                               texture2d<float> layer [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    return float4(layer.sample(linearSampler, in.pos.xy / params.xy).rgb * params.z, 1.0);
}

fragment float4 visualizer(VOut in [[stage_in]],
                           constant Uniforms &u [[buffer(0)]],
                           constant float4 *waves [[buffer(1)]],
                           texture2d<float> history [[texture(0)]],
                           texture2d<float> art [[texture(1)]],
                           texture2d<float> oldArt [[texture(2)]]) {
    Scene s { u, waves, history, art, oldArt };
    return float4(s.shade(in.pos.xy), 1.0);
}
"""
