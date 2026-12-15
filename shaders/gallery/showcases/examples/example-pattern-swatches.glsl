#version 300 es
// Pattern Swatches | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-pattern-swatches
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;
// Procedural material swatches: six texture-free patterns on one board.
// Shows: two-level domain warping (marble), exact Voronoi borders (cracked earth), hex tiles with bevels,
// Truchet weaves, smooth Voronoi (organic cells) and a box-filtered checker. Each tile uses explicit pixel-size
// filtering instead of fwidth, so it stays valid inside branches.
// @render time=2.0

#define DEBUG_MODE 0   // 0 final | 3 tile ids

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// Screen-filtered 2D fBm with the same spectrum as fbm(p, octaves). Pass the pixel width in input lattice cells. Each octave fades between 4 and 2 pixels per cell. Unresolved bands contribute their mean (zero).
float fbmLod(vec2 p, int octaves, float footprint) {
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    const mat2 rotation = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.01 * (rotation * p) + vec2(17.13, -3.71);
        amplitude *= 0.5;
        width *= 2.01;
    }
    // Normalize by the requested spectrum so removing detail never boosts the remaining bands.
    return 1.4 * sum / (2.0 * (1.0 - exp2(-float(count))));
}
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}
// Two-level domain warp f(p + s*r), r = fbm(p + s*q), q = fbm(p). Writes the intermediate warp vectors so they can drive color. Cost is 5 fBm calls.
float warpedFbm(vec2 p, float strength, int octaves, out vec2 q, out vec2 r) {
    q = vec2(fbm(p, octaves), fbm(p + vec2(3.1, 7.4), octaves));
    r = vec2(fbm(p + strength * q + vec2(9.7, 2.6), octaves),
             fbm(p + strength * q + vec2(6.3, 1.9), octaves));
    return fbm(p + strength * r, octaves);
}
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}
// Smooth Voronoi: a soft-min of distances to feature points. Cells become blobs with no creases. k controls smoothness (large = sharper; around 8-32). Searches 5x5 cells so low k has no seams.
float smoothVoronoi(vec2 p, float k) {
    vec2 ip = floor(p), fp = fract(p);
    float acc = 0.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + hash22(ip + g) - fp;
        acc += exp2(-k * length(r));
    }
    return -log2(acc) / k;
}

// ---- shader-skills library: pattern ----
// Triangle wave, the integral of a square wave. Building block for box-filtered patterns.
vec2 triangleWave(vec2 x) { return 1.0 - 2.0 * abs(fract(x * 0.5) - 0.5); }
// Box-filtered checkerboard with unit squares: 0 or 1 up close, fading to 0.5 where squares are smaller than a pixel. Compute the footprint before any branching: w = fwidth(p) (or max(abs(dFdx(p)), abs(dFdy(p)))).
float filteredChecker(vec2 p, vec2 w) {
    w = max(w, 1e-4);
    vec2 i = (triangleWave(p + 0.5 * w) - triangleWave(p - 0.5 * w)) / w;
    return 0.5 - 0.5 * i.x * i.y;
}
// Box-filtered grid lines (unit cells, line width = 1/n of a cell). Returns 1 on lines, 0 inside cells.
float filteredGrid(vec2 p, vec2 w, float n) {
    w = max(w, 1e-4);
    vec2 a = p + 0.5 * w;
    vec2 b = p - 0.5 * w;
    vec2 i = (floor(a) + min(fract(a) * n, 1.0) - floor(b) - min(fract(b) * n, 1.0)) / (n * w);
    return 1.0 - (1.0 - i.x) * (1.0 - i.y);
}
// Hexagonal tiling with unit spacing between neighboring centers. Neighbors sit left/right, so hexes are pointy-top. Returns vec4(local offset from the hex center, integer-valued hex id).
vec4 hexGrid(vec2 p) {
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 a = mod(p, s) - 0.5 * s;
    vec2 b = mod(p - 0.5 * s, s) - 0.5 * s;
    vec2 local = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 center = p - local;
    vec2 id = floor(vec2(center.x * 2.0, center.y * 1.1547005) + 0.5);
    return vec4(local, id);
}
// Distance from a hexGrid local coordinate to its hexagon's edge (0.5 at the center, 0 on the edge).
float hexEdgeDistance(vec2 local) {
    vec2 a = abs(local);
    return 0.5 - max(a.x, dot(a, vec2(0.5, 0.8660254)));
}
// Truchet tiling of quarter-circle arcs, randomly flipped per cell. Returns signed distance to arcs of half-width w.
float truchetArcs(vec2 p, float w) {
    vec2 id = floor(p);
    vec2 f = fract(p) - 0.5;
    if (hash12(id) < 0.5) f.x = -f.x;
    vec2 q = f - 0.5 * sign(f.x + f.y + 1e-6);
    return abs(length(q) - 0.5) - w;
}

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
// Mix two linear colors in Oklab. Avoids the muddy mid-tones of RGB lerps and the hue detours of HSV.
vec3 mixOklab(vec3 a, vec3 b, float t) {
    return oklabToLinearSrgb(mix(linearSrgbToOklab(a), linearSrgbToOklab(b), t));
}
// OkLCh (lightness, chroma, hue in radians) -> linear sRGB. Hue sweeps keep lightness constant. L about 0.4-0.9, C about 0.05-0.2 stays mostly in gamut.
vec3 oklchToLinearSrgb(vec3 lch) {
    return oklabToLinearSrgb(vec3(lch.x, lch.y * cos(lch.z), lch.y * sin(lch.z)));
}

// ---- shader-skills library: post ----
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Distinct color per integer id.
vec3 debugIdColor(float id) {
    return 0.55 + 0.45 * cos(TAU * (0.618034 * id + vec3(0.0, 0.33, 0.67)));
}

// ---- shader ----
// A sample tray under a swinging strip light. All dimensions below are
// fractions of a slot height, except inside the individual cell lattices.
vec3 key;
float swing;

float bell(float x) { return exp(-x*x); }
float strip(vec2 p) {
    float x = p.x + 0.44*p.y - swing;
    return bell(x*4.5) + 0.36*bell((x-0.25)*27.0);
}

vec3 marble(vec2 p, float px) {
    float reflection = strip(p);
    // Slow mineral ink advection, confined to the polished cut.

    p += 0.05*iTime + vec2(-0.04,0.19);
    vec2 q, r;
    vec2 stone = vec2(p.x + 0.6*p.y, p.y - 0.25*p.x);
    float f = warpedFbm(stone*1.55, 1.35, 5, q, r);
    // Folded dark inclusions with a much thinner seam of pyrite.
    float layer = q.x + 0.61*r.y + 0.24*f + 0.16*sin(3.0*stone.x);
    float w = 2.4*px;
    float ink = smoothstep(0.04,0.32,layer);
    vec3 col = mixOklab(srgbToLinear(vec3(0.99,0.95,0.86)),
                        srgbToLinear(vec3(0.09,0.145,0.18)),ink);
    col *= 0.89 + 0.38*f + 0.12*fbmLod(p*55.0,4,px*55.0);
    col *= 1.0-0.45*bell((layer+0.18)/(0.018+w));
    float seam = bell((layer-0.19)/(0.012+w))*0.022/(0.012+w);
    float ribbons = sin(79.0*layer+2.0*f);
    col *= 1.0+0.17*ribbons*exp(-55.0*px)*smoothstep(0.0,0.24,abs(layer));
    col += vec3(0.12,0.185,0.17)*bell((layer-0.39)*14.0);
    col *= 1.0-0.41*bell((layer+0.32)/(0.007+w));
    return mix(col,vec3(1.0,0.53,0.14)*(0.56+2.5*reflection),saturate(seam))
           + 0.074*reflection;
}

vec3 crackedEarth(vec2 p, float px) {
    vec2 u = p*4.4;
    float w = px*4.4;
    float dust = fbmLod(u*13.0,4,w*13.0);
    u += 0.13*vec2(fbmLod(u*2.3,5,w*2.3),fbmLod(u*2.3+12.7,5,w*2.3)) + 0.035*dust;
    vec3 v = voronoiBorder(u,0.9);
    float tint = hash12(floor(u+v.yz));
    float d = v.x - 0.022 - 0.016*dust;
    // A second border sample toward the lamp distinguishes the lit lip
    // from the wall in shadow. The crack bed stays deep in both cases.
    float toward = voronoiBorder(u+0.016*key.xy,0.9).x;
    float lip = clamp((v.x-toward)/0.016,-1.0,1.0);
    float pits = gradientNoise(u*39.0)*(1.0-smoothstep(0.6,1.9,w*39.0));
    float small = voronoiBorder(u*2.6,0.94).x;
    float hairline = fillAA(small-0.018,2.6*w)*smoothstep(-0.1,0.34,fbm(u*1.5,3));
    vec3 clay = mix(vec3(0.29,0.083,0.034),vec3(0.86,0.45,0.19),tint);
    clay *= max(0.12,0.88 + 0.68*dust + 0.34*pits + 0.33*fbm(u,4)-0.86*hairline);
    clay *= (0.38+0.62*smoothstep(0.0,0.115,d))*(1.0+0.86*lip*bell((d-0.022)*12.0));
    clay += vec3(0.46,0.29,0.13)*bell((d-0.019)/(0.012+0.4*w))*max(lip,0.0);
    return mix(vec3(0.018,0.006,0.004),clay,fillAA(-d,w*1.3));
}

vec3 hexTiles(vec2 p, float px) {
    vec4 h = hexGrid(p*5.05);
    float w = px*5.05;
    float edge = hexEdgeDistance(h.xy);
    float tint = hash12(h.zw+5.0);
    vec3 base = max(vec3(0.003),oklchToLinearSrgb(vec3(0.32+0.44*tint,0.094,3.24+0.95*tint)));
    vec2 a = abs(h.xy);
    vec2 side = sign(h.xy)*(a.x>dot(a,vec2(0.5,0.8660254)) ? vec2(1,0) : vec2(0.5,0.8660254));
    vec3 ripple = gradientNoiseD(p*19.0);
    float bevel = 1.0-smoothstep(0.01,0.105,edge);
    vec2 slope = 0.18*h.xy + side*0.84*bevel + ripple.yz*0.014;
    vec3 n = normalize(vec3(slope,1.0));
    float glaze = fbmLod(p*13.0,5,px*13.0);
    base *= 0.85+0.59*glaze+0.24*dot(n,key);
    base *= 1.0-0.56*bell((edge-0.086)*17.0);
    // Under-glaze crazing follows a warped, fine fracture network.
    vec2 crackUV=p*31.0+0.31*vec2(glaze,fbm(p*24.0+6.0,3));
    float craze=voronoiBorder(crackUV,0.96).x;
    float line=fillAA(craze-0.031,31.0*px);
    base*=1.0-0.38*line*smoothstep(-0.29,0.22,glaze+0.18*tint);
    base+=vec3(0.058,0.089,0.078)*bell((craze-0.061)*25.0)*smoothstep(0.0,0.34,glaze);
    base*=1.0-0.47*bell((edge-0.13)*20.0);
    float shine = strip(p+2.4*slope+0.09*(tint-0.5));
    base += vec3(0.78,0.96,1.0)*(0.23*shine + 1.4*pow(max(dot(n,normalize(key+vec3(0,0,1))),0.0),80.0));
    base += vec3(0.35,0.45,0.42)*bell((edge-0.044)*72.0)*max(0.0,dot(side,key.xy));
    return mix(vec3(0.014,0.021,0.025)*(1.0+glaze),base,fillAA(0.021-edge,w));
}

vec3 truchet(vec2 p, float px) {
    vec2 u = p*4.1+0.5;
    float w = px*4.1;
    float d = truchetArcs(u,0.15);
    float stripe = truchetArcs(u,0.036);
    // Goldwork thread couched on indigo twill. The distance gradient
    // gives a continuous cross section even when adjacent tiles flip.
    vec2 g = (vec2(truchetArcs(u+vec2(0.002,0),0.15),truchetArcs(u+vec2(0,0.002),0.15))-d)/0.002;
    float r = clamp((d+0.057)/0.057,-1.0,1.0);
    vec3 n = normalize(vec3(g*r,sqrt(max(0.001,1.0-r*r))));
    float shadow = truchetArcs(u+key.xy*0.061,0.155);
    float grain = fbmLod(u*23.0,3,w*23.0);
    vec3 cloth = srgbToLinear(vec3(0.09,0.17,0.24))*(0.94+grain);
    // Alternating warp and weft, with the yarn ends exposed at the cut.
    vec2 weave = p*vec2(93.0,89.0);
    float over = mod(floor(weave.x)+floor(weave.y),2.0);
    vec2 thread = sin(6.283185*weave);
    cloth *= 1.5+0.68*mix(thread.x,thread.y,over)*(1.0-smoothstep(0.31,0.75,px*93.0));
    // Unroll each quarter circle to get a fixed number of windings.
    vec2 f=fract(u)-0.5;
    if(hash12(floor(u))<0.5) f.x=-f.x;
    vec2 radius=abs(f-0.5*sign(f.x+f.y+0.000001));
    float arc=atan(radius.y,radius.x+0.00001);
    float phase=arc*56.0+2.5*r;
    float winding=sin(phase)*(1.0-smoothstep(0.024,0.052,w));
    vec3 halfDir = normalize(key+vec3(0,0,1));
    float spec = pow(max(0.0,dot(n,halfDir)),24.0);
    vec3 gold = vec3(0.96,0.51,0.12)*(0.13+0.67*max(dot(n,key),0.0)+0.22*grain+0.28*strip(p));
    gold += vec3(1.0,0.8,0.48)*(2.6*spec+0.53*bell((r+0.79)*8.0));
    vec3 enamel = vec3(0.33,0.039,0.012)*(1.0+grain+strip(p));
    gold*=0.83+0.42*winding+0.23*grain;
    gold+=vec3(1.0,0.84,0.48)*max(0.0,winding)*spec;
    enamel*=0.82+0.37*winding;
    vec3 braid=mix(cloth*(0.17+0.83*smoothstep(-0.03,0.095,shadow)),mix(gold,enamel,fillAA(stripe,w)),fillAA(d,w));
    float selvedge=max(abs(p.x)-0.439,abs(p.y)-0.37);
    braid=mix(braid,cloth*1.18,fillAA(-selvedge,w*0.27));
    float stitch=fillAA(abs(selvedge-0.014)-0.004,px);
    return braid+vec3(0.76,0.41,0.12)*stitch*smoothstep(-0.84,-0.12,sin(268.0*(p.x+p.y)));
}

vec3 organicCells(vec2 p, float px) {
    vec2 u = p*5.2;
    u += 0.09*vec2(sin(u.y*2.1+iTime),cos(u.x*1.6-iTime*0.8));
    // Difference between two soft minima isolates competing cell sites.
    // Use that competition to lift each aril clear of the dark interstices.
    float w=px*5.2;
    float s=smoothVoronoi(u,22.0);
    float seam=max(0.0,s-smoothVoronoi(u,7.0));
    vec2 dx=vec2(w,0.0);
    float sx=smoothVoronoi(u+dx,22.0);
    float sy=smoothVoronoi(u+dx.yx,22.0);
    vec2 grad=(vec2(sx,sy)-s)/w;
    vec2 bend=(vec2(sx-smoothVoronoi(u+dx,7.0),sy-smoothVoronoi(u+dx.yx,7.0))-seam)/w;
    vec3 n=normalize(vec3(grad*s*1.42+3.4*bend,1.0));
    vec3 col=mixOklab(srgbToLinear(vec3(0.97,0.18,0.19)),srgbToLinear(vec3(0.32,0.012,0.11)),smoothstep(0.01,0.64,s));
    float seed=length(grad*s+vec2(0.056,0.064));
    float pulp=fbmLod(15.0*u-2.0*n.xy,3,w*15.0);
    col*=0.61+0.55*dot(n,key)+0.43*pulp;
    col+=vec3(0.85,0.17,0.052)*bell(seed*5.2)*(0.7+pulp);
    col+=vec3(1.0,0.105,0.025)*pow(max(0.0,-dot(n.xy,key.xy)),3.0)*2.1;
    col*=0.15+0.85*(1.0-smoothstep(0.03,0.087,seam));
    vec3 h=normalize(key+vec3(0,0,1));
    float spec=pow(max(dot(h,n),0.0),155.0);
    col+=vec3(1.0,0.84,0.74)*(1.8*spec+0.13*strip(p+1.46*n.xy));
    col+=vec3(0.78,0.17,0.074)*bell((seam-0.072)*138.0)*max(0.0,dot(n,key));
    return col;
}

vec3 checker(vec2 p, float px) {
    float horizon = 0.417;
    float z = 1.0/max(horizon-p.y,0.012);
    vec2 floorUV = vec2(p.x*z*2.65,2.15*z+0.18*iTime);
    // Project the pixel along each axis separately before box filtering.
    vec2 w = px*z*vec2(2.65*(1.0+abs(p.x)*z),2.15*z);
    float c = filteredChecker(floorUV,w);
    float joint = filteredGrid(floorUV+0.009,w,55.0);
    vec3 stone = mix(vec3(0.018,0.028,0.04),vec3(0.84,0.76,0.6),c);
    stone *= (1.0-0.67*joint)*(0.91+0.24*fbmLod(floorUV*3.0,4,3.0*max(w.x,w.y)));
    // End grain alternates orientation with each marquetry square.
    float figure=fbmLod(floorUV*vec2(3,29),3,29.0*w.y);
    float darkFigure=fbmLod(floorUV*vec2(31,4),3,31.0*w.x);
    stone*=mix(vec3(1.0,0.65,0.39)*(1.6+1.4*darkFigure),vec3(1.0,0.91,0.72)*(0.96+0.54*figure),c);
    float window = strip(p);
    float grazing = smoothstep(-0.24,0.42,p.y);
    return mix(stone,vec3(0.18,0.16,0.14),smoothstep(4.0,18.0,z))
         + vec3(0.92,0.78,0.61)*(0.04+0.32*grazing)*window;
}

// Cut edges in tabletop coordinates. The same contour makes the top,
// lower rim and displaced penumbra. Units are one slot height.
float cutBox(vec2 p,vec2 b,float r) {
    vec2 a=abs(p)-b+r;
    return length(max(a,0.0))+min(0.0,max(a.x,a.y))-r;
}
float outline(vec2 p,float k,float px) {
    if (k<0.5) {
        vec2 q=p*vec2(0.88,1.0);
        return length(q)-0.451+0.089*fbmLod(q*3.9+7.6,5,px*3.9);
    }
    if (k<1.5) {
        float fracture=fbmLod(p*6.0,5,px*6.0);
        return max(cutBox(p,vec2(0.47,0.429),0.095),abs(p.x+0.84*p.y)-0.72)+0.073*fracture;
    }
    if (k<2.5) {
        vec4 h=hexGrid(p*5.055);
        vec2 a=abs(h.zw);
        // Two complete rings, retaining the natural stepped perimeter.
        if(max(a.y,(a.x+a.y)*0.5)>2.1) return 0.09;
        return (0.012-hexEdgeDistance(h.xy))/5.05;
    }
    if(k<3.5) {
        vec2 t=p*vec2(96.0,94.0);
        float ends=hash12(floor(abs(p.x)>abs(p.y)+0.07?t.yy:t.xx));
        return cutBox(p,vec2(0.489,0.421),0.025)+0.025*(ends-0.5)+0.013*sin(p.x*11.0+p.y*15.0);
    }
    if(k<4.5) return length(p)-0.467;
    return cutBox(p,vec2(0.49,0.436),0.024);
}

// Slate work surface, with two families of dragged tool marks.
vec3 slate(vec2 p,float px) {
    vec2 u=vec2(p.x+0.56*p.y,p.y-0.56*p.x);
    float lamina=fbmLod(u*vec2(3.0,29.0),5,px*29.0);
    float grit=fbmLod(p*136.0,3,px*136.0);
    float score=0.0;
    for(int i=0;i<2;i++){
        vec2 a=u*vec2(2.0,24.0);
        vec2 cell=floor(a);
        float seed=hash12(cell);
        float mark=abs(fract(a.y)-0.2-0.57*seed-0.14*(fract(a.x)-0.5));
        score+=bell(mark/(px*17.0))*sin(3.14159*fract(a.x))*smoothstep(0.56,1.0,seed);
        u=mat2(0.69,0.724,-0.724,0.69)*u;
    }
    return vec3(0.037,0.057,0.064)*(1.0+0.18*lamina+0.48*grit+0.62*score);
}

vec3 specimen(vec2 p,vec2 world,vec2 drop,float k,float px) {
    float height=0.064;
    if(k>2.5 && k<3.5) height=0.015;
    if(k>1.5 && k<2.5) height=0.041;
    float d=outline(p,k,px);
    vec2 down=drop*height;
    float foot=outline(p+down,k,px);
    float wallD=min(foot,outline(p+0.5*down,k,px));
    float castDist=outline(p+down+height*1.18*key.xy,k,px);
    float blur=height*0.53;
    float occ=(0.24+0.76*smoothstep(-blur,blur,castDist))*(0.24+0.76*smoothstep(0.0,0.035,foot));
    vec3 table=slate(world,px)*occ;
    if (min(wallD,d)>px) return table;
    vec2 g=vec2(outline(p+vec2(px,0),k,px),outline(p+vec2(0,px),k,px))-d;
    g/=max(length(g),0.00001);
    float facing=dot(g,key.xy);
    float chip=fbmLod(p*83.0,3,83.0*px);
    float scuff=gradientNoise(vec2(p.x*95.0,p.y*9.0));
    float width=0.013;
    vec3 col,wall;
    if(k<0.5){
        col=marble(p,px);
        wall=mix(vec3(0.14,0.086,0.042),col,0.4)*(0.9+0.62*scuff);
    }else if(k<1.5){
        col=crackedEarth(p,px);
        wall=col*(0.76+0.86*chip);
        width=0.012+0.008*chip;
    }else if(k<2.5){
        col=hexTiles(p,px);
        wall=vec3(0.037,0.17,0.151)*(1.0+0.7*scuff);
        width=0.003;
    }else if(k<3.5){
        col=truchet(p,px);
        wall=vec3(0.012,0.038,0.059);
        width=0.004;
    }else if(k<4.5){
        col=organicCells(p+vec2(0,0.03*iTime),px);
        float turn=gradientNoise(vec2(d*240.0,p.x*8.0));
        float glint=bell((facing-0.35)*9.0)+0.61*bell((facing+0.72)*18.0);
        vec3 brass=vec3(1.0,0.47,0.15)*(0.13+0.32*facing*facing+1.75*glint)*(1.0+0.42*turn);
        brass*=1.0-0.85*bell((d+0.023)*285.0);
        wall=brass*(0.56+0.41*glint);
        col*=0.21+0.79*smoothstep(0.024,0.051+0.03*max(facing,0.0),-d);
        col=mix(col,brass,fillAA(-d-0.028,px));
        width=0.009;
    }else{
        col=checker(p,px);
        float grain=fbmLod(vec2(p.x*6.0,p.y*133.0),3,133.0*px);
        wall=vec3(0.23,0.085,0.029)*(1.0+0.83*grain);
        float border=fillAA(-d-0.044,px);
        col=mix(col,wall,border);
        col=mix(col,vec3(0.85,0.51,0.17)*(0.72+strip(p)),fillAA(abs(d+0.034)-0.003,px));
    }
    float bevel=1.0-smoothstep(0.0,width,-d);
    col*=1.0+bevel*(1.1*facing-0.16);
    if(k<0.5 || k>3.5) col+=vec3(1.0,0.9,0.73)*bell((d+width*0.58)/(0.002+0.32*px))*max(0.0,facing);
    wall*=max(0.08,0.32+0.31*facing)*mix(0.23,1.0,smoothstep(0.0,height*0.85,-foot));
    return mix(mix(table,wall,fillAA(wallD,px)),col,fillAA(d,px));
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 grid = vec2(3.0,2.0);
    vec2 slot = fragCoord/iResolution.xy*grid;
    vec2 id = floor(slot);
    float k = id.x+3.0*(1.0-id.y);
#if DEBUG_MODE == 3
    vec3 col = debugIdColor(k);
#else
    vec2 size = iResolution.xy/grid;
    float px = 1.0/size.y;
    vec2 world = (slot-0.5*grid)*size*px;
    vec2 p = (fract(slot)-0.5)*size*px;
    p.y = (p.y-0.023)*1.16;
    float angle=0.103*sin(1.7+3.85*k);
    mat2 rot=mat2(cos(angle),sin(angle),-sin(angle),cos(angle));
    swing = 0.37*sin(iTime*0.91-1.5);
    key = normalize(vec3(rot*vec2(-0.87+swing,0.88),0.64));
    float scale=min(0.975,size.x/size.y*0.833);
    // Four fixed subpixel rays stabilize cut edges, filament highlights
    // and small enamel facets. Analytical filtering remains per sample.
    vec3 col=vec3(0.0);
    for(int j=0;j<4;j++){
        vec2 offset=(vec2(j%2,j/2)-0.5)*px*0.5;
        col+=0.25*specimen(rot*(p+offset*vec2(1,1.16))/scale,world+offset,rot*vec2(-0.1,1.0),k,0.65*px/scale);
    }
    float light=world.x+world.y*0.68-swing;
    float falloff=max(0.32,1.0-0.135*dot(world,world));
    col*=falloff*(vec3(0.41,0.53,0.64)+vec3(0.97,0.84,0.66)*(1.0-smoothstep(0.42,1.99,abs(light))));
    vec3 high = max(col-0.65,0.0);
    col = clamp(col,0.0,0.65)+0.35*high/(0.35+high);
#endif
    fragColor = vec4(linearToSrgb(col)+ditherTPDF(fragCoord,iFrame),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
