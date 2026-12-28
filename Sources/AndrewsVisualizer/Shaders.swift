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
    float4 drops;       // start times of the four most recent kicks
    float4 currents;    // smoothed treble, mid, bass, beat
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

    // 6. Looking across a tilted orbital plane. The near arc passes in front
    // of the planet, while the far arc disappears behind it.
    float3 orbit(float2 p) {
        float t = u.view.z;
        float px = 2.0 / u.view.y;
        float3 ice = mix(tint(1.0), float3(0.42, 0.72, 1.0), 0.32);
        float3 fire = mix(tint(0.0), float3(1.0, 0.46, 0.23), 0.25);
        float cloud = fbm(p * 2.7 + float2(0.012 * t, 7.0), 5);
        float dust = exp(-3.5 * abs(p.y + 0.55 * p.x + cloud - 0.52));
        float3 col = u.ground.rgb * 0.42 + ice * (0.015 + 0.64 * dust * pow(cloud, 3.0));
        for (int i = 0; i < 2; ++i) {
            float2 cell = (p + float2(0.002 * t, 0.0)) * (i == 0 ? 50.0 : 14.0);
            float id = hash(floor(cell));
            if (id < 0.86) continue;
            float2 pos = fract(cell) - 0.22 - 0.56 * float2(hash(floor(cell) + 7), hash(floor(cell) - 3));
            float d = length(pos) * (i == 0 ? 1.0 : 2.2);
            float light = exp(-d * d * 110.0) + 0.18 * exp(-d * 9.0);
            col += mix(ice, float3(1), id) * light * (id - 0.86) * (3.8 + 1.5 * sin(t + id * 700.0) + 5.0 * u.levels.z);
        }

        float zoom = clamp(u.view.x / u.view.y * 0.78, 0.56, 1.0);
        p /= zoom;
        px /= zoom;
        float tilt = 0.32 + 0.09 * sin(0.12 * t);
        float2 axis = float2(cos(tilt), sin(tilt));
        float2 q = float2(dot(p, axis), dot(p, float2(-axis.y, axis.x)));
        float open = 0.34 + 0.08 * sin(0.16 * t);
        float2 plane = float2(q.x, q.y / open);
        float r = length(plane);
        float dist = length(p);
        float radius = 0.465 + 0.018 * u.levels.x;
        float halo = max(0.0, dist - radius);
        col += mix(fire, ice, smoothstep(-0.45, 0.45, p.y)) *
               (0.25 * exp(-5.0 * halo) + (0.55 + u.levels.w * 0.4) * exp(-58.0 * halo));
        if (dist < radius + px) {
            float3 n = float3(q / radius, sqrt(saturate(1.0 - dist * dist / (radius * radius))));
            float diffuse = smoothstep(-0.28, 0.95, dot(n, float3(-0.55, 0.64, 0.54)));
            float2 uv = float2(atan2(n.x, n.z), asin(clamp(n.y, -1.0, 1.0))) / PI;
            float b = fbm(uv * float2(3.0, 9.0) + float2(0.05 * t, 1.0), 5);
            float stripes = fbm(float2(uv.x - t * 0.026, uv.y * 26.0 + b * 1.4), 4);
            float3 gas = mix(fire, ice, smoothstep(-0.19, 0.20, uv.y + 0.22 * (b - 0.5)));
            gas = mix(gas, tint(0.5), smoothstep(0.48, 0.85, stripes) * 0.8);
            float2 face = float2(p.x, -p.y) / radius * (0.5 - 0.1 * n.z) + 0.5;
            float3 globe = mix(gas, cover(face, 0.0), 0.74) * (0.65 + 0.8 * stripes);
            float artWeight = mix(u.scenes.w, u.view.w, smoothstep(0.0, 1.0, u.scenes.z));
            globe = mix(gas * (0.4 + 1.13 * stripes), globe, artWeight);
            globe *= 0.09 + 1.15 * diffuse;
            globe += ice * pow(1.0 - n.z, 3.0) * (0.38 + diffuse);
            col = mix(col, globe, 1.0 - smoothstep(radius - px, radius + px, dist));
        }

        // Concentric particle lanes advance more slowly at larger radii.
        if (r > 0.55 && r < 1.38 && (q.y < 0.0 || dist > radius)) {
            float angle = atan2(plane.y, plane.x);
            float lane = floor((r - 0.55) * 64.0);
            float seed = hash(float2(lane, 8.0));
            float orbitR = 0.55 + (lane + 0.5) / 64.0;
            float freq = saturate((orbitR - 0.6) / 0.7);
            float energy = heardSoft(freq, u.motion.x - 14.0 * (1.0 + cos(angle)));
            float phase = angle - t * 0.39 / pow(orbitR, 1.5) + seed * 20.0;
            float thickness = abs(r - orbitR) * length(float2(cos(angle) * open, sin(angle)));
            float beam = exp(-thickness * 420.0);
            float3 color = mix(tint(freq), float3(1), 0.14 + 0.36 * energy);
            float belt = smoothstep(0.57, 0.68, r) * (1.0 - smoothstep(1.15, 1.37, r));
            belt *= 0.14 + 0.86 * smoothstep(0.014, 0.034, abs(r - 0.93));
            float grains = noise(float2(cos(phase), sin(phase)) * 60.0 + lane);
            float trail = pow(0.5 + 0.5 * cos(phase), 32.0);
            float glow = (0.045 + beam * (0.12 + seed * seed * 0.60) + 0.55 * pow(grains, 5.0));
            col += color * belt * (glow * (0.62 + 1.8 * energy) + beam * trail * (1.0 + u.levels.y));
        }
        for (int i = 0; i < 3; ++i) {
            float a = float(i) * 2.16 + t * (0.55 - float(i) * 0.14) + 0.23;
            float2 delta = q - float2(cos(a), open * sin(a)) * (0.70 + 0.30 * float(i));
            float size = 0.019 + 0.009 * float(i);
            float d = length(delta);
            if (d > 0.25 || (sin(a) > 0.0 && dist < radius)) continue;
            float3 light = tint(float(i) * 0.5);
            col += light * exp(-d * 20.0) * (0.55 + u.levels[i]);
            float3 normal = float3(delta / size, sqrt(saturate(1.0 - d * d / (size * size))));
            float sun = saturate(dot(normal, float3(-0.7, 0.6, 0.38)));
            col = mix(col, light * (0.12 + sun) + sun * 0.5, 1.0 - smoothstep(size - px, size + px, d));
        }
        return col;
    }

    // 7. Backtrace a sheet of pigment through pairs of counter-rotating
    // vortices. Each radial twist preserves area and stretches the dye into curls.
    float2 eddy(float2 p, float2 center, float scale, float spin) {
        float2 offset = p - center;
        float a = spin * exp(-dot(offset, offset) / (scale * scale));
        float c = cos(a), s = sin(a);
        return center + float2(c * offset.x - s * offset.y, s * offset.x + c * offset.y);
    }

    float3 ink(float2 p) {
        float t = u.view.z * 0.17;
        float2 q = p;
        q.y += 0.12 * sin(2.6 * q.x + t) - 0.08 * q.x;
        // Start with small, local whorls, then work back to the larger currents.
        for (int i = 0; i < 4; ++i) {
            float k = float(i);
            float radius = 0.11 + 0.11 * k;
            float a = t * (1.15 - 0.17 * k) + k * 4.2;
            float2 center = float2(0.68 + 0.41 * cos(a), 0.35 * sin(a * 1.7));
            float band = u.currents[i];
            float spin = 2.6 + 1.3 * sin(a) + 0.46 * band;
            q = eddy(q, center, radius, spin);
            q = eddy(q, -center + float2(0.08, 0.23 * cos(a)), radius, -spin * 1.12);
        }
        q = eddy(q, float2(0.18 * sin(t), -0.09), 0.54, 3.8 + 1.15 * sin(t) + 0.12 * u.currents.y);
        float2 grain = float2(fbm(q * 4.7 + t * 0.17, 5), fbm(q * 5.6 - t * 0.23 + 71.0, 5)) - 0.5;
        q += 0.23 * grain;
        float folds = fbm(q * float2(2.0, 7.0) + 0.8 * grain + float2(t * 0.3, 0), 5);
        float fiber = fbm(q * 32.0, 3);
        float h = q.y + 0.43 * (folds - 0.5) + 0.06 * (fiber - 0.5);
        float pulse = heardSoft(0.035, u.motion.x - abs(h) * 140.0);
        float width = 0.52 + 0.13 * sin(q.x * 3.0 + t) + 0.14 * pulse;
        float edge = width - abs(h);
        float wash = smoothstep(-0.17, 0.16, edge);
        float valley = h + 0.15 * sin(q.x * 2.0 - t) + 0.08 * sin(14.0 * h + folds * 9.0);
        float3 paper = float3(0.95, 0.92, 0.84);
        float3 dark = mix(float3(0.025, 0.09, 0.16), u.ground.rgb, 0.3);
        float3 blue = mix(tint(1.0), float3(0.025, 0.33, 0.49), 0.55);
        float3 red = mix(tint(0.0), float3(0.85, 0.16, 0.08), 0.37);
        float3 gold = mix(tint(0.5), float3(1.0, 0.65, 0.19), 0.38);
        float aa = clamp(fwidth(valley), 0.02, 0.15);
        float3 dye = mix(blue, red, smoothstep(-aa, aa, valley));
        float density = 0.6 * folds + 0.4 * fiber;
        dye = mix(dye, dark, smoothstep(0.47, 0.70, density) * (1.0 - 0.35 * smoothstep(-aa, aa, valley)));
        float vein = valley + 0.16 * sin(q.x * 3.2 + t);
        float line = 0.014 + 0.015 * u.levels.z;
        float blur = max(0.008, 0.5 * fwidth(vein));
        dye = mix(dye, gold, (1.0 - smoothstep(line - blur, line + blur, abs(vein))) * min(1.0, line / blur));
        dye = mix(dye, paper, 0.52 * smoothstep(0.56, 0.76, folds) * smoothstep(0.03, 0.16, abs(h)));
        float3 col = mix(paper, dye, wash);
        col *= 1.0 - 0.32 * exp(-abs(edge) * 48.0);
        // Drops diffuse along the wet edge, leaving a darker rim.
        for (int i = 0; i < 4; ++i) {
            float stamp = u.drops[i];
            float age = u.view.z - stamp;
            if (age >= 0.85) break;
            float2 seed = float2(hash(float2(stamp, 3)), hash(float2(stamp, 17)));
            float2 spot = float2((seed.x - 0.5) * u.view.x / u.view.y * 1.7, seed.y < 0.5 ? -0.64 : 0.64);
            float d = length(p - spot + 0.045 * grain);
            float r = (0.04 + 0.11 * seed.y) * (1.0 - exp(-age * 6.0));
            float ring = exp(-abs(d - r) * 98.0);
            float drop = 1.0 - smoothstep(r * 0.6, r + 0.018, d);
            float fade = smoothstep(0.0, 0.05, age) * (1.0 - smoothstep(0.14, 0.85, age));
            col = mix(col, seed.y < 0.5 ? blue : red, (0.38 * drop + 0.42 * ring) * fade);
        }
        col += 0.045 * (hash(floor(p * u.view.y)) - 0.5);
        return col;
    }

    // 8. Fold the view into twelve bays. A rose window anchors the centre
    // while successive tiers of lancet arches pass the viewer.
    float3 cathedral(float2 p) {
        float t = u.view.z;
        p /= clamp(u.view.x / u.view.y, 0.62, 1.0);
        float r = max(length(p), 0.0001);
        float theta = atan2(p.y, p.x) + 0.047 * t;
        float sector = PI / 6.0;
        float a = abs(fract(theta / sector + 0.5) - 0.5) * sector;
        float2 q = float2(sin(a), cos(a)) * r;
        float px = 2.0 / u.view.y;
        float3 gold = mix(float3(1.0, 0.68, 0.29), tint(0.5), 0.32);
        float3 ruby = mix(float3(0.85, 0.04, 0.17), tint(0.0), 0.32);
        float3 sapphire = mix(float3(0.055, 0.12, 0.62), tint(1.0), 0.36);
        float3 turquoise = mix(float3(0.02, 0.78, 0.84), tint(1.0), 0.44);
        float3 lead = float3(0.016, 0.012, 0.035);
        float audio = heardSoft(saturate(0.06 + 0.56 * r), u.motion.x - r * 33.0);
        float3 glass;
        float seam, rib, trim, light;
        float2 uv;
        if (r < 0.55) {
            // Twelve petals, inset quatrefoils and an outer string of jewels.
            float petal = length((q - float2(0, 0.294)) * float2(2.55, 1.0));
            float2 leaf = q - float2(0.0, 0.298);
            float flower = length(float2(max(abs(leaf.y), leaf.x) - 0.020, min(abs(leaf.y), leaf.x))) - 0.021;
            float bead = length(q - float2(0, 0.487));
            float rim = abs(r - 0.524);
            float spoke = sin(0.5 * sector - a) * r;
            rib = min(min(abs(petal - 0.15) * 0.62, abs(r - 0.105)), min(abs(rim - 0.017), abs(r - 0.45)));
            if (r > 0.105 && r < 0.51) rib = min(rib, spoke);
            trim = min(abs(rib - 0.008), abs(bead - 0.022));
            seam = min(abs(flower), abs(petal - 0.116) * 0.55);
            if (r < 0.105) seam = abs(r - 0.055 - 0.009 * cos(12.0 * theta));
            glass = petal < 0.15 ? (petal < 0.116 ? ruby : turquoise) : sapphire;
            if (flower < 0.0 || bead < 0.022) glass = gold * 1.35;
            if (r < 0.105) glass = mix(gold, float3(1.0), exp(-18.0 * r));
            light = 0.83 + 0.29 * cos(45.0 * petal - t) + 0.5 * u.levels.x;
            uv = float2(q.x * 4.0, q.y * 1.7);
        } else {
            // Logarithmic depth keeps the arch pattern seamless as it expands.
            float depth = log(r / 0.55) / 0.86 - t * 0.115;
            float x = a * 2.0 / sector;
            float y = fract(depth);
            float arch = length(float2((x + 0.48) * 0.46, max(0.0, y - 0.36))) - 0.607;
            float lancet = length(float2((abs(x - 0.38) + 0.15) * 0.46, max(0.0, y - 0.27))) - 0.21;
            float eye = length(float2(x * 0.36, y - 0.625));
            float join = min(y, 1.0 - y);
            float frame = min(abs(arch), min(join, (1.0 - x) * 0.32));
            rib = min(frame, min(abs(eye - 0.115), abs(lancet))) * r * 0.82;
            trim = min(abs(frame - 0.025), abs(eye - 0.088)) * r * 0.82;
            float2 cut = float2(x * 3.0, y * 8.0);
            float2 diamonds = abs(fract(float2(cut.x + cut.y, cut.x - cut.y)) - 0.5);
            seam = min(diamonds.x, diamonds.y) * r * 0.078;
            if (eye < 0.115) seam = abs(eye - 0.06) * r;
            glass = arch < 0.0 ? sapphire : ruby * 0.58;
            if (lancet < 0.0) glass = mix(turquoise, sapphire, 0.5 + 0.5 * sin(floor(cut.y) + 1.2));
            if (eye < 0.115) glass = eye < 0.06 ? gold : ruby;
            if (frame < 0.025) glass = lead;
            light = smoothstep(0.55, 0.69, r) * (0.63 + 0.42 * y + 0.28 * u.levels.y);
            uv = float2(x, y);
        }
        float frost = noise(uv * 35.0) * 0.36 + noise(uv * 11.0) * 0.44 + 0.56;
        glass *= mix(float3(1), cover(uv, 1.6) * 1.55 + 0.24, 0.48);
        float3 col = glass * frost * (light + 0.88 * audio);
        col = mix(lead, col, smoothstep(0.0008, 0.0018 + px, seam) * smoothstep(0.003, 0.005 + px, rib));
        col += gold * (0.55 + audio) * exp(-trim * 470.0);
        col += gold * exp(-6.5 * r) * (0.78 + 0.48 * u.levels.w);
        col += gold * exp(-abs(r - 0.55) * 130.0) * 0.65;
        return col;
    }

    float starLink(float2 a, float2 b, float energy, float px) {
        float2 delta = b - a;
        float len2 = dot(delta, delta);
        float f = saturate(-dot(a, delta) / max(0.0001, len2));
        float2 offset = a + f * delta;
        float width = px * 1.15 + 0.002;
        if (dot(offset, offset) > width * width) return 0.0;
        float link = 1.0 - smoothstep(0.82, 1.20 + 0.44 * energy, sqrt(len2));
        float pulse = pow(0.5 + 0.5 * cos(6.28 * f - u.view.z * 3.0), 10.0);
        return link * (1.0 - smoothstep(0.0, width, length(offset))) * (0.36 + energy + 0.16 * pulse);
    }

    // 9. A moving star chart. Keep each star in its own patch of sky so
    // neighbouring patches agree on the same endpoints as the camera drifts.
    float3 constellation(float2 p) {
        float t = u.view.z;
        float2 sky = p + float2(t * 0.013, 0.06 * sin(t * 0.11));
        float3 blue = mix(float3(0.25, 0.57, 1.0), tint(1), 0.36);
        float3 amber = mix(float3(1.0, 0.77, 0.45), tint(0.5), 0.47);
        float3 violet = mix(float3(0.52, 0.16, 0.86), tint(0.0), 0.26);
        float3 col = u.ground.rgb * 0.44 + float3(0.0, 0.006, 0.046);
        float2 clouds = p + float2(t * 0.004, 0);
        float mist = fbm(clouds * 1.6 + 27.3, 5);
        float veil = fbm(clouds * 3.7 + 2.3 * mist, 6);
        float stream = clouds.y - 0.43 * clouds.x + 0.92 * (mist - 0.5);
        float dust = exp(-abs(stream) * 2.6);
        float3 cloudColor = mix(blue, violet, smoothstep(0.25, 0.74, mist));
        col += cloudColor * pow(veil, 2.8) * (0.19 + dust * 1.65);
        col += amber * dust * pow(veil, 7.0) * (2.4 + u.levels.y);
        for (int i = 0; i < 2; ++i) {
            float2 grid = (p + float2(t * (0.005 + 0.004 * i), 0)) * (i == 0 ? 112.0 : 41.0);
            float id = hash(floor(grid) + 51.0);
            if (id < 0.75) continue;
            float2 d = fract(grid) - 0.2 - 0.6 * float2(hash(floor(grid)), hash(floor(grid) + 7.0));
            float sparkle = 0.65 + 0.28 * sin(t * 1.8 + id * 150.0) + 0.6 * u.levels.z;
            col += mix(blue, float3(1), id) * smoothstep(0.75, 0.94, id + 0.13 * dust) * sparkle * pow(id, 9.0) * exp(-dot(d, d) * (i == 0 ? 29.0 : 115.0));
        }

        float2 grid = sky * 3.25;
        float px = 6.5 / u.view.y;
        float2 base = floor(grid + 0.5) - 1.0;
        float2 pos[9];
        float strength[9];
        #pragma clang loop unroll(full)
        for (int i = 0; i < 9; ++i) {
            float2 cell = base + float2(i % 3, i / 3);
            float seed = hash(cell + 19.3);
            float2 drift = float2(sin(t * 0.24 + 47.0 * seed), cos(t * 0.19 + 137.0 * seed));
            float2 offset = float2(hash(cell + 37.1), hash(cell - 17.8)) - 0.5;
            pos[i] = cell + offset * 0.80 + drift * 0.085 - grid;
            float v = heardSoft(0.03 + 0.93 * seed, u.motion.x - 2.0);
            strength[i] = v;
            float d = length(pos[i]);
            if (d > 0.45) continue;
            float size = (0.011 + 0.022 * pow(seed, 3.0) + 0.022 * v);
            float lum = 0.64 + 0.23 * sin(47.0 * seed + t * 1.4) + v * 1.8;
            float3 hue = mix(blue, amber, smoothstep(0.34, 0.73, seed));
            float2 ray = abs(pos[i]);
            float star = exp(-min(ray.x, ray.y) * 170.0 - d * 16.0);
            col += hue * lum * (0.62 * exp(-d * 11.0) + star * 0.85);
            col += mix(hue, float3(1), 0.82) * (1.0 - smoothstep(size - px, size + px, d));
        }
        // Each edge appears once. Fade the diagonals through a tie instead
        // of flipping them abruptly when two stars drift past each other.
        float lines = 0;
        #pragma clang loop unroll(full)
        for (int i = 0; i < 9; ++i) {
            if (i % 3 != 2) lines += starLink(pos[i], pos[i+1], (strength[i] + strength[i+1]) * 0.5, px);
            if (i < 6) lines += starLink(pos[i], pos[i+3], (strength[i] + strength[i+3]) * 0.5, px);
            if (i < 6 && i % 3 != 2) {
                float diff = distance(pos[i], pos[i+4]) - distance(pos[i+1], pos[i+3]);
                lines += mix(starLink(pos[i], pos[i+4], (strength[i] + strength[i+4]) * 0.5, px),
                             starLink(pos[i+1], pos[i+3], (strength[i+1] + strength[i+3]) * 0.5, px),
                             smoothstep(-0.08, 0.08, diff));
            }
        }
        col += mix(blue, float3(1), 0.55) * lines;
        // Kicks launch short meteor trails at different heights.
        for (int i = 0; i < 4; ++i) {
            float age = t - u.drops[i];
            if (age > 0.8) break;
            float2 origin = float2(hash(float2(u.drops[i], 12)) * 2.4 - 0.65, hash(float2(u.drops[i], 7)) * 1.6 - 0.35);
            float2 delta = p - origin + age * float2(1.28, 0.64);
            float tail = length(delta - float2(1.0, 0.5) * clamp(dot(delta, float2(0.8, 0.4)), 0.0, 0.42));
            float fade = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.14, 0.8, age));
            col += amber * fade * (exp(-tail * 360.0 - length(delta) * 7.0) + exp(-length(delta) * 84.0));
        }
        return col;
    }

    float3 draw(float scene, float2 p) {
        if (scene < 0.5) return grooves(p);
        if (scene < 1.5) return ridges(p);
        if (scene < 2.5) return melt(p);
        if (scene < 3.5) return aurora(p);
        if (scene < 4.5) return skyline(p);
        if (scene < 5.5) return orbit(p);
        if (scene < 6.5) return ink(p);
        if (scene < 7.5) return cathedral(p);
        return constellation(p);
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
