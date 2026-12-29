/// Garden Mode's own shaders, compiled the first time the mode is opened.
let gardenShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4x4 camera;
    float4x4 light;
    float4 sun;       // direction toward the sun, growth
    float4 sunColor;  // rgb, night
    float4 skyTop;    // rgb, dusk
    float4 skyLow;    // rgb, cloud drift
    float4 ambient;   // rgb, beat
    float4 wind;      // phase, breeze, bass, mid
    float4 air;       // treble, seconds, eight-beat sway
    float4 right;     // camera right, width in pixels
    float4 up;        // camera up, height in pixels
    float4 style;     // surface wear, city skyline
    float4 moss;      // rgb, plant glow
    float4 accent[3];
    float4 burst[4];  // where a beat scattered petals, age in seconds (negative if unused)
};
struct Vertex { float4 place, facing, paint, surface; };
struct Part { float4 start, end, root, form, paint; };
struct ShapeVertex { float4 place, facing; };
struct Glow { float4 place, paint; };

float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1.0), f.x), f.y);
}
float cloudy(float2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.3) * 0.3 + noise(p * 4.3 + 1.7) * 0.15; }

float3 painted(float4 paint, constant Uniforms &u) {
    if (paint.a < 0.5) return paint.rgb;
    int i = clamp(int(paint.a) - 1, 0, 2);
    float bright = max(paint.r, max(paint.g, paint.b));
    return mix(paint.rgb, u.accent[i].rgb * mix(1.0, bright, 0.5), fract(paint.a) * 2.0);
}

// MARK: The built world

struct BuiltOut {
    float4 pos [[position]];
    float3 world;
    float3 normal [[flat]];
    float4 paint [[flat]];
    float2 kind [[flat]];     // material, random number
    float2 uv;
    float2 size [[flat]];
};

vertex BuiltOut builtVertex(uint id [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    Vertex a = v[id];
    BuiltOut o;
    o.world = a.place.xyz;
    o.pos = u.camera * float4(a.place.xyz, 1);
    o.normal = a.facing.xyz;
    o.paint = float4(painted(a.paint, u), 1);
    o.kind = float2(a.place.w, a.facing.w);
    o.uv = a.surface.xy;
    o.size = a.surface.zw;
    return o;
}
vertex float4 builtShadow(uint id [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    return u.light * float4(v[id].place.xyz, 1);
}

float sunlight(float3 world, float3 normal, constant Uniforms &u, depth2d<float> shadows) {
    constexpr sampler s(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float4 p = u.light * float4(world + normal * 0.045, 1);
    float2 uv = float2(p.x, -p.y) * 0.5 + 0.5;
    float lit = 0.0, texel = 1.3 / float(shadows.get_width());
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x)
            lit += shadows.sample_compare(s, uv + float2(x, y) * texel, p.z - 0.0012);
    return lit / 9.0;
}

// Darkens the foot of walls and the ground beside them.
float contact(float3 world, texture2d<float> shade) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float around = shade.sample(s, world.xz / 16.0 + 0.5).r;
    return 1.0 - 0.5 * saturate((around - max(world.y, 0.0)) * 0.42);
}

float3 light(float3 color, float3 normal, float3 world, float direct, float ao, constant Uniforms &u) {
    float sky = 0.5 + 0.5 * normal.y;
    float3 ambient = mix(u.ambient.rgb * float3(0.72, 0.62, 0.6), u.ambient.rgb, sky) * ao;
    // A little light from the viewer's side, so the shaded half of the island stays readable.
    float fill = 0.2 * saturate(dot(normal, cross(u.right.xyz, u.up.xyz)));
    return color * (ambient + u.sunColor.rgb * direct + u.skyLow.rgb * fill);
}

// Lower parts sink into the haze.
float3 haze(float3 color, float3 world, constant Uniforms &u) {
    float depth = smoothstep(-0.6, -6.5, world.y) * 0.72;
    return mix(color, mix(u.skyLow.rgb, u.skyTop.rgb, 0.25), depth);
}

float luma(float3 c) { return dot(c, float3(0.3, 0.6, 0.1)); }

struct Surface { float3 color; float glow; float mossy; };

// Every pattern snaps to a grid of 16 texels per unit, so surfaces read as pixel art.
Surface surface(BuiltOut in, constant Uniforms &u) {
    int kind = int(in.kind.x + 0.5);
    float seed = in.kind.y;
    float2 t = floor(in.uv * 16.0), q = (t + 0.5) / 16.0;
    float detail = saturate(1.6 - max(fwidth(in.uv.x), fwidth(in.uv.y)) * 16.0);   // too small to see
    float grain = (hash(t + floor(seed * 911.0)) - 0.5) * detail;
    float3 c = in.paint.rgb;
    Surface s { c, 0.0, 1.0 };
    float stain = noise(q * 1.3 + seed * 40.0);
    switch (kind) {
    case 1: {   // brick
        float row = floor(t.y / 4.0);
        float2 b = float2(floor((t.x + (fmod(row, 2.0) > 0.5 ? 4.0 : 0.0)) / 8.0), row);
        float joint = (fmod(t.y, 4.0) < 0.5 || fmod(t.x + (fmod(row, 2.0) > 0.5 ? 4.0 : 0.0), 8.0) < 0.5) ? 1.0 : 0.0;
        c *= 1.0 + (hash(b + seed * 77.0) - 0.5) * 0.34 * detail;
        c = mix(c, c * 0.72 + 0.08, joint * detail);
        c *= 0.88 + 0.24 * stain;
        break;
    }
    case 2:     // concrete, with streaks of damp
        c *= 1.0 + grain * 0.12;
        c *= 0.86 + 0.24 * noise(float2(q.x * 3.0, q.y * 0.5) + seed * 30.0);
        if (in.size.y > 1.2 && (fmod(t.y, 24.0) < 1.0 || fmod(t.x, 32.0) < 1.0)) c *= 1.0 - 0.14 * detail;
        break;
    case 3:     // asphalt
        c *= 1.0 + grain * 0.35;
        c *= 0.86 + 0.28 * noise(in.world.xz * 0.9);
        if (abs(noise(in.world.xz * 1.7 + 9.0) - 0.5) < 0.018) c *= 0.7;
        break;
    case 4: {   // paving slabs
        float2 w = floor(in.world.xz * 16.0);
        float2 slab = floor(w / 8.0);
        c *= 1.0 + (hash(slab + 3.0) - 0.5) * 0.2 * detail;
        if (fmod(w.x + 1024.0, 8.0) < 0.5 || fmod(w.y + 1024.0, 8.0) < 0.5) c *= 1.0 - 0.26 * detail;
        c *= 1.0 + grain * 0.1;
        break;
    }
    case 5: {   // earth in layers, with stones
        float y = floor((in.world.y + 0.25 * noise(in.world.xz * 1.2)) * 7.0);
        c *= 0.84 + 0.36 * hash(float2(y, 5.0));
        float2 cell = floor(q * 4.0);
        if (hash(cell + seed * 50.0) > 0.9) c = mix(c, float3(0.5, 0.47, 0.43), 0.55);
        c *= 1.0 + grain * 0.25;
        break;
    }
    case 6: {   // boards run along the longer side
        float2 b = in.size.x > in.size.y * 1.4 ? t.yx : t;
        float plank = floor(b.x / 4.0);
        c *= 1.0 + (hash(float2(plank, seed * 60.0)) - 0.5) * 0.3 * detail;
        c *= 1.0 + (hash(float2(b.x, floor(b.y / 6.0)) + seed * 9.0) - 0.5) * 0.16 * detail;
        if (fmod(b.x, 4.0) < 0.5) c *= 1.0 - 0.32 * detail;
        break;
    }
    case 7:     // metal, rusting
        c *= 1.0 + grain * 0.14;
        c = mix(c, float3(0.42, 0.21, 0.11), u.style.x * 0.5 * smoothstep(0.56, 0.74, stain));
        s.mossy = 0.35;
        break;
    case 8: {   // window: sky reflection by day, lamplight at dusk
        float2 pane = in.uv / max(in.size, 0.01);
        float lamps = step(0.5, fract(seed * 7.13)) * smoothstep(0.0, 0.35, u.skyTop.w + u.sunColor.w * 0.7 - fract(seed * 3.7) * 0.6);
        float3 sky = mix(u.skyLow.rgb, u.skyTop.rgb, 0.35 + 0.4 * pane.y);
        float shine = step(0.62, fract((pane.x + pane.y * 0.7) * 0.9 + seed)) * 0.18;
        c = mix(c * 0.55, sky, 0.28 + shine);
        float curtain = step(pane.x, 0.2) + step(0.8, pane.x);
        c = mix(c, float3(1.0, 0.74, 0.38) * (curtain > 0.5 ? 0.72 : 1.05), lamps);
        if (abs(pane.x - 0.5) < 0.04 || abs(pane.y - 0.55) < 0.03) c *= 0.55;
        s.glow = lamps * 0.85;
        s.mossy = 0.0;
        break;
    }
    case 9:     // neon
        s.glow = 0.95;
        c = mix(c, float3(1.0), 0.12 + 0.25 * u.ambient.w);
        s.mossy = 0.0;
        break;
    case 10: {  // dressed stone
        float row = floor(t.y / 6.0), x = t.x + (fmod(row, 2.0) > 0.5 ? 6.0 : 0.0);
        c *= 1.0 + (hash(float2(floor(x / 12.0), row) + seed * 21.0) - 0.5) * 0.18 * detail;
        if (in.size.y > 0.5 && (fmod(t.y, 6.0) < 0.5 || fmod(x, 12.0) < 0.5)) c *= 1.0 - 0.18 * detail;
        c *= 0.9 + 0.18 * stain + grain * 0.07;
        break;
    }
    case 11:    // plaster, flaking low down
        c *= 0.93 + 0.12 * stain + grain * 0.05;
        if (u.style.x > 0.5 && noise(q * 2.4 + seed * 80.0) > 0.76) c = mix(c, float3(0.6, 0.46, 0.38), 0.55);
        break;
    case 12:    // corrugated sheet
        c *= fmod(t.x, 4.0) < 2.0 ? 1.06 : 0.86;
        c = mix(c, float3(0.44, 0.24, 0.13), u.style.x * 0.55 * smoothstep(0.55, 0.72, noise(float2(q.x * 2.0, q.y * 0.7) + seed * 30.0)));
        s.mossy = 0.6;
        break;
    case 13: {  // water
        float2 w = floor(in.world.xz * 12.0) / 12.0;
        float wave = noise(w * 2.2 + float2(u.air.y * 0.22, u.wind.x * 0.12)) + noise(w * 4.5 - float2(u.wind.x * 0.2, u.air.y * 0.15)) * 0.5;
        if (abs(in.normal.y) < 0.5 && in.size.y > 0.1) {
            // Use the same ripples at the waterline, then lose light with depth.
            float depth = saturate(1.0 - in.uv.y / in.size.y);
            float glint = smoothstep(0.65, 1.2, wave);
            c = mix(c * 1.14, float3(0.025, 0.20, 0.32), depth * 0.88);
            c += float3(0.04, 0.18, 0.18) * glint * (1.0 - depth);
            c += float3(0.26, 0.36, 0.33) * (1.0 - smoothstep(0.03, 0.11, depth)) * (0.4 + glint);
            s.glow = 0.47;
            s.mossy = 0.0;
            break;
        }
        c = mix(c * 0.9, u.skyTop.rgb, 0.08 + 0.16 * wave);
        c += step(1.17 - 0.05 * u.wind.w, wave) * 0.28 * (1.0 - 0.5 * u.sunColor.w);
        s.mossy = 0.0;
        break;
    }
    case 14: {  // roofing in rows
        float row = floor(t.y / 4.0);
        c *= 1.0 + (hash(float2(floor((t.x + row * 3.0) / 6.0), row) + seed * 13.0) - 0.5) * 0.24 * detail;
        if (fmod(t.y, 4.0) < 0.5) c *= 1.0 - 0.22 * detail;
        break;
    }
    case 15:    // painted ground, worn through
        c *= 1.0 + grain * 0.16;
        if (noise(in.world.xz * 5.0) > 0.7) c = mix(c, float3(0.36), 0.35);
        break;
    case 16: {  // mural in the album's colours: a low sun over hills
        float2 p = q / max(in.size, 0.01);
        float ratio = in.size.x / max(in.size.y, 0.01);
        float2 d = (p - float2(0.3 + 0.4 * seed, 0.62)) * float2(ratio, 1.0);
        float3 sky = mix(u.accent[1].rgb, u.accent[2].rgb, floor(p.y * 6.0) / 6.0);
        c = length(d) < 0.27 ? mix(float3(1.0, 0.95, 0.85), u.accent[1].rgb, 0.25) : sky;
        if (length(d) < 0.27 && p.y < 0.6 && fmod(floor(p.y * 28.0), 2.0) < 1.0) c = sky;
        for (int i = 0; i < 3; ++i) {
            float hill = 0.44 - 0.13 * float(i) + 0.07 * sin(p.x * ratio * (3.0 + float(i) * 1.7) + seed * 20.0 + float(i) * 2.0);
            if (p.y < hill) c = mix(u.accent[i == 1 ? 0 : 2].rgb, float3(0.1, 0.1, 0.16), 0.2 + 0.25 * float(i));
        }
        c = c * 0.85 * (0.9 + 0.2 * stain);
        break;
    }
    case 17: s.glow = 0.35 + 0.65 * saturate(u.skyTop.w + u.sunColor.w); s.mossy = 0.0; break;   // lamp
    case 18:    // open ground
        c *= 1.0 + grain * 0.3;
        c *= 0.82 + 0.36 * noise(in.world.xz * 1.1);
        break;
    case 19: {  // full-height glazing, tinted reflections and backlit curtains
        float pane = floor(in.uv.x);
        float lit = step(0.59, hash(float2(pane, seed * 911.0)));
        float stripe = fract(in.uv.x);
        float reflectSky = saturate(in.uv.y * 0.45 + stripe * 0.22);
        c = mix(c, u.skyLow.rgb, 0.48 * reflectSky);
        c = mix(c, float3(1.0,0.69,0.37) * (0.85 + grain * 0.05 + 0.08 * cos(t.x * 2.0)), lit);
        s.glow = 0.22 + lit * (0.49 + 0.12 * u.wind.y);
        if (stripe < 0.055) { c *= 0.23; s.glow = 0.0; }
        s.mossy = 0.0;
        break;
    }
    default: c *= 1.0 + grain * 0.05; s.mossy = 0.4; break;
    }
    s.color = c;
    return s;
}

fragment float4 builtFragment(BuiltOut in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                              depth2d<float> shadows [[texture(0)]], texture2d<float> shade [[texture(1)]]) {
    Surface s = surface(in, u);
    float3 n = normalize(in.normal);
    float ao = contact(in.world, shade);
    // Moss creeps out of cracks and shaded corners, then over anything level.
    float3 w = floor(in.world * 16.0) / 16.0;
    float2 m = abs(n.y) > 0.5 ? w.xz : float2(w.x + w.z, w.y);
    float damp = noise(m * 1.5 + 11.0) * 0.6 + noise(m * 5.0) * 0.4;
    float low = in.world.y < 0.05 ? 0.0 : smoothstep(2.6, 0.0, in.world.y);
    float taste = s.mossy * (n.y > 0.97 ? 0.6 + 0.7 * (1.0 - ao) : n.y > 0.5 ? 0.45 : n.y < -0.5 || in.world.y < -0.35 ? 0.25 : 0.16 + 0.5 * low + 0.5 * (1.0 - ao));
    float spread = (0.36 + 0.5 * sqrt(smoothstep(0.05, 1.0, u.sun.w))) * (0.2 + 0.72 * taste) * step(0.05, u.sun.w) * step(0.01, s.mossy);
    if (damp < spread * mix(0.32, 1.0, u.style.x)) {
        s.color = mix(s.color, u.moss.rgb * (0.72 + 0.4 * hash(w.xz * 16.0 + w.y * 7.0)), 0.84);
        // In a neon city, some of it shines.
        s.glow = max(s.glow, 0.7 * u.moss.w * smoothstep(0.52, 0.72, noise(m * 0.9 + 31.0)));
    }
    float direct = saturate(dot(n, u.sun.xyz));
    if (direct > 0.0) direct *= sunlight(in.world, n, u, shadows);
    float3 c = light(s.color, n, in.world, direct, ao, u);
    c = mix(c, s.color, s.glow);
    return float4(haze(c, in.world, u), 1);
}

// MARK: Plants

struct PlantOut {
    float4 pos [[position]];
    float3 world;
    float3 normal;
    float3 color;
    float glow;
};

// Must match GardenGrowth.amount.
float grown(float progress, float birth, float span) {
    float t = saturate((progress - birth) / max(span, 1e-4));
    return t * t * (3.0 - 2.0 * t);
}

// A smooth field, so everything at one spot moves together and leaves stay on their branches.
float3 breeze(float3 p, constant Uniforms &u) {
    // Let a gentle wave cross the block. Only the reach follows loudness.
    float phase = u.air.z - dot(p.xz, float2(0.15, 0.09));
    float strength = 0.32 + 0.72 * u.wind.y + 0.48 * u.wind.z;
    float push = strength * (sin(phase) + 0.10 * sin(2.0 * phase + p.y * 0.4));
    return float3(0.86, -0.12 * abs(push), 0.51) * push;
}

float3 plantPosition(Part a, ShapeVertex v, bool stem, constant Uniforms &u, thread float3 &normal, thread float &size) {
    float whole = a.form.w > 0.0 ? grown(u.sun.w, a.root.w, a.form.w) : 1.0;
    float g = grown(u.sun.w, a.start.w, a.end.w);
    float3 anchor, offset;
    size = g * whole;
    if (stem) {   // extends from its base toward its tip, then thickens
        float3 axis = normalize(a.end.xyz - a.start.xyz + float3(0, 1e-5, 0));
        float3 side = normalize(cross(axis, abs(axis.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
        float3 other = cross(side, axis);
        float thick = a.form.x * mix(0.45, 1.0, grown(u.sun.w, a.start.w, 0.5)) * min(1.0, g * 4.0);
        anchor = mix(a.start.xyz, a.end.xyz, v.place.y * g);
        offset = (side * v.place.x + other * v.place.z) * thick;
        normal = side * v.facing.x + other * v.facing.z;
    } else {
        float3 y = normalize(a.end.xyz);
        float3 t = normalize(cross(abs(y.y) < 0.99 ? float3(0, 1, 0) : float3(1, 0, 0), y)), b = cross(y, t);
        float c = cos(a.form.y), s = sin(a.form.y);
        float3 x = t * c + b * s, z = cross(x, y);
        anchor = a.start.xyz;
        offset = (x * v.place.x + y * v.place.y + z * v.place.z) * a.form.x * g;
        normal = x * v.facing.x + y * v.facing.y + z * v.facing.z;
    }
    anchor = a.root.xyz + (anchor - a.root.xyz) * whole;
    offset *= whole;
    float3 p = anchor + offset, wind = breeze(anchor, u);
    float height = length(anchor - a.root.xyz);
    float lift = stem ? 0.0 : dot(offset, offset) > 0.0 ? length(offset) * v.facing.w : 0.0;
    p += wind * a.form.z * (min(height * height * 0.35, height) + lift);
    if (!stem) p += float3(sin(u.air.z * 3.0 + a.form.y * 9.0 + v.facing.w * 2.0), cos(u.air.z * 2.0 + a.form.y * 7.0), 0.4)
                    * v.facing.w * a.form.x * g * whole * (0.01 + 0.025 * u.wind.y);
    return p;
}

vertex PlantOut plantVertex(uint id [[vertex_id]], uint n [[instance_id]], const device ShapeVertex *shape [[buffer(0)]],
                            constant Uniforms &u [[buffer(1)]], const device Part *parts [[buffer(2)]], constant int &stem [[buffer(3)]]) {
    ShapeVertex v = shape[id];
    Part a = parts[n];
    PlantOut o;
    float size;
    o.world = plantPosition(a, v, stem == 1, u, o.normal, size);
    o.pos = u.camera * float4(o.world, 1);
    float3 own = painted(a.paint, u);
    int part = int(v.place.w + 0.5);
    float3 green = mix(float3(0.26, 0.4, 0.14), u.moss.rgb, 0.4);
    o.color = part == 0 ? own : part == 1 ? green : part == 2 ? (stem == 2 ? own * 0.5 : float3(0.24, 0.14, 0.08)) : float3(0.98, 0.86, 0.42);
    // Loose tips catch more light, and new growth is paler.
    if (stem != 1) o.color *= 0.8 + 0.36 * v.facing.w;
    if (part < 2) o.color = mix(o.color * 1.15 + float3(0.05, 0.07, 0.0), o.color, smoothstep(0.2, 1.0, size));
    o.glow = stem == 1 ? 0.0 : u.moss.w * u.sunColor.w * (a.paint.a > 0.5 ? 0.75 : 0.22 * v.facing.w) * (0.75 + 0.5 * u.ambient.w);
    return o;
}
vertex float4 plantShadow(uint id [[vertex_id]], uint n [[instance_id]], const device ShapeVertex *shape [[buffer(0)]],
                          constant Uniforms &u [[buffer(1)]], const device Part *parts [[buffer(2)]], constant int &stem [[buffer(3)]]) {
    float3 normal; float size;
    return u.light * float4(plantPosition(parts[n], shape[id], stem == 1, u, normal, size), 1);
}

fragment float4 plantFragment(PlantOut in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                              depth2d<float> shadows [[texture(0)]], texture2d<float> shade [[texture(1)]]) {
    float3 n = normalize(in.normal);
    // Light passes through leaves, so even the far side is not black.
    float direct = saturate(dot(n, u.sun.xyz) * 0.62 + 0.38) * sunlight(in.world, u.sun.xyz, u, shadows);
    float3 c = light(in.color, n, in.world, direct, mix(1.0, contact(in.world, shade), 0.6), u);
    c = mix(c, in.color * 1.15, in.glow);
    return float4(haze(c, in.world, u), 1);
}

// MARK: Sky and air

struct SkyOut { float4 pos [[position]]; float2 uv; };
vertex SkyOut skyVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return { float4(p * 2 - 1, 1, 1), p };
}
fragment float4 skyFragment(SkyOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float2 view = float2(u.right.w, u.up.w);
    float cell = max(1.0, floor(view.y / 300.0));
    float2 px = floor(in.pos.xy / cell) * cell, p = px / view.y;
    float y = p.y;                                // 0 at the top
    float3 c = mix(u.skyTop.rgb, u.skyLow.rgb, smoothstep(0.0, 0.95, y));
    float2 sun = float2(0.74 * view.x / view.y, 0.34 + 0.2 * u.skyTop.w);
    c += u.sunColor.rgb * 0.16 * exp(-dot(p - sun, p - sun) * 7.0) * (1.0 - u.sunColor.w);
    // Long, flat clouds with stepped edges.
    float2 q = float2(p.x * 1.5 + u.skyLow.w, p.y * 5.0);
    float cloud = cloudy(q + 3.0), far = cloudy(q * float2(0.6, 1.2) + float2(-u.skyLow.w * 0.5, 20.0));
    float body = floor(smoothstep(0.5, 0.74, cloud) * 4.0) / 4.0, back = floor(smoothstep(0.5, 0.8, far) * 3.0) / 3.0;
    float3 puff = mix(u.skyLow.rgb, float3(1.0), 0.45 * (1.0 - 0.8 * u.sunColor.w));
    c = mix(c, puff, back * 0.16);
    c = mix(c, puff, body * 0.3 * (1.0 - 0.55 * u.sunColor.w));
    float2 cellAt = floor(in.pos.xy / (cell * 2.0));
    float star = step(0.9975, hash(cellAt)) * (0.5 + 0.5 * sin(u.air.y * 1.3 + hash(cellAt + 4.0) * 40.0));
    c += star * 0.7 * u.sunColor.w * (1.0 - y) * (1.0 - body);
    if (u.style.y > 0.5) {
        for (int i = 0; i < 2; ++i) {
            float column = (p.x - 0.5 * view.x / view.y) * (18.0 - 6.0*i);
            float height = hash(float2(floor(column), 17.0 + i));
            float roof = 0.61 + 0.14*i - 0.29*height;
            if (y < roof || fract(column) < 0.06) continue;
            float2 window = float2(column*5.0, (y-roof)*62.0);
            float lamp = step(0.79, hash(floor(window))) * step(0.52,fract(window.x)) * step(0.5,fract(window.y));
            float3 tower = mix(u.skyTop.rgb * 0.48, float3(1,0.71,0.44), lamp * 0.58);
            c = mix(c, tower, (0.26 + 0.2*i) * (1.0 - smoothstep(0.65,1.1,y)));
        }
    }
    return float4(c, 1);
}

struct MoteOut { float4 pos [[position]]; float2 uv; float4 color; float soft [[flat]]; };

// Pollen, fireflies, drifting petals and the petals a beat shakes loose. Positions follow
// from the clock alone, so nothing has to be stored.
vertex MoteOut moteVertex(uint id [[vertex_id]], uint n [[instance_id]], constant Uniforms &u [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2.0 - 1.0;
    float a = hash(float2(n, 1.7)), b = hash(float2(n, 5.1)), c = hash(float2(n, 9.3));
    float time = u.air.y, size, alpha;
    float3 p, color;
    float grow = u.sun.w;
    float soft = 1.0;
    if (n < 130) {            // pollen by day, fireflies by night
        float t = time * (0.02 + 0.02 * b) + a * 7.0;
        p = float3(a * 14.0 - 7.0, 0.4 + b * 6.5, c * 14.0 - 7.0);
        p += float3(sin(t * 5.0 + b * 9.0), sin(t * 7.0 + a * 12.0) * 0.6, cos(t * 4.0 + c * 7.0)) * 0.8;
        float glint = 0.5 + 0.5 * sin(time * (1.0 + 2.0 * c) + a * 40.0);
        float night = saturate(u.sunColor.w + u.skyTop.w * 0.5);
        alpha = smoothstep(0.35, 0.8, grow) * (0.16 + 0.75 * u.air.x * glint + 0.35 * night * glint * glint);
        size = mix(0.035, 0.06, night);
        color = mix(float3(1.0, 0.94, 0.72), float3(0.8, 1.0, 0.45), night);
    } else if (n < 180) {     // petals on the wind
        float t = fract(time * (0.03 + 0.03 * a) + b);
        p = float3(-9.0 + 18.0 * t, 1.0 + 6.0 * c - 2.5 * t + 0.3 * sin(t * 30.0 + a * 9.0), a * 14.0 - 7.0 + sin(t * 9.0 + b * 6.0));
        alpha = smoothstep(0.55, 0.9, grow) * smoothstep(0.0, 0.1, t) * smoothstep(1.0, 0.85, t) * step(a, 0.35 + 0.6 * u.wind.y) * 0.9;
        size = 0.06;
        color = mix(u.accent[n % 3].rgb, float3(1.0), 0.3);
        soft = 0.0;
        corner = float2(corner.x * cos(t * 40.0 + a * 6.0), corner.y);
    } else {                  // a beat
        float4 burst = u.burst[(n - 180) / 14];
        float age = burst.w;
        float3 fly = normalize(float3(a - 0.5, 0.35 + b * 0.5, c - 0.5));
        p = burst.xyz + fly * (1.0 - exp(-age * 2.2)) * (0.45 + 0.5 * c) - float3(0, 0.3 * age * age, 0);
        alpha = age < 0.0 ? 0.0 : smoothstep(1.6, 0.3, age);
        size = 0.05;
        color = mix(u.accent[n % 3].rgb, float3(1.0), 0.35);
        soft = 0.0;
        corner = float2(corner.x * cos(age * 9.0 + a * 6.0), corner.y);
    }
    MoteOut o;
    float3 world = p + (u.right.xyz * corner.x + u.up.xyz * corner.y) * size;
    o.pos = u.camera * float4(world, 1);
    if (alpha < 0.004) o.pos = float4(0, 0, -2, 1);
    o.uv = corner;
    o.color = float4(color, alpha);
    o.soft = soft;
    return o;
}
vertex MoteOut glowVertex(uint id [[vertex_id]], uint n [[instance_id]], const device Glow *glows [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2.0 - 1.0;
    float3 world = glows[n].place.xyz + (u.right.xyz * corner.x + u.up.xyz * corner.y) * glows[n].place.w;
    float on = saturate(u.skyTop.w * 0.7 + u.sunColor.w);
    MoteOut o;
    o.pos = u.camera * float4(world, 1);
    o.uv = corner;
    o.color = float4(painted(glows[n].paint, u), on * (0.34 + 0.12 * u.ambient.w));
    o.soft = 2.0;
    return o;
}
fragment float4 moteFragment(MoteOut in [[stage_in]]) {
    float r = length(in.uv), a = in.color.a;
    if (in.soft > 1.5) a *= pow(saturate(1.0 - r), 2.0);
    else if (in.soft > 0.5) a *= smoothstep(1.0, 0.3, r);
    // Lights add to what is behind them, petals cover it.
    return float4(in.color.rgb * a, in.soft > 0.5 ? 0.0 : a);
}

// MARK: Putting it on screen

struct Finish { float4 size; float4 mist; float4 skyTop; float4 skyLow; };   // width, height, weight, seed; mist, seconds

fragment float4 gardenComposite(SkyOut in [[stage_in]], constant Finish &f [[buffer(0)]], texture2d<float> image [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = in.pos.xy / f.size.xy;
    float3 c = image.sample(s, uv).rgb;
    if (f.mist.x > 0.0) {
        // Banks roll in from the edges and close completely before the world changes.
        float2 p = float2(uv.x * f.size.x / f.size.y, uv.y);
        float bank = cloudy(p * 2.4 + float2(f.mist.y * 0.12, 0.0)) * 0.7 + cloudy(p * 5.0 - float2(f.mist.y * 0.2, 3.0)) * 0.3;
        float cover = smoothstep(0.0, 0.5, f.mist.x * 1.55 - bank - 0.12 + 0.25 * length(uv - 0.5) * f.mist.x);
        cover = f.mist.x >= 1.0 ? 1.0 : cover;
        c = mix(c, mix(f.skyTop.rgb, f.skyLow.rgb, 0.45 + 0.45 * uv.y) * (0.94 + 0.12 * bank), cover);
    }
    float2 e = uv - 0.5;
    c *= 1.0 - 0.32 * dot(e, e);
    c += (hash(in.pos.xy + f.size.w) - 0.5) / 255.0;
    return float4(saturate(c) * f.size.z, 1);
}
"""
