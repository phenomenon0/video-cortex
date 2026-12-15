#version 300 es
// vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-157-raymarch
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
// Cinder • a spent splint in a cross-draft
// @render time=1.2
#define DEBUG_MODE 0 // 2 normals | 3 material | 4 cost
#define AA 3

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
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
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}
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

// ---- shader-skills library: sdf3d ----
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Normal as RGB.
vec3 debugNormal(vec3 n) { return 0.5 + 0.5 * n; }
// Distinct color per integer id.
vec3 debugIdColor(float id) {
    return 0.55 + 0.45 * cos(TAU * (0.618034 * id + vec3(0.0, 0.33, 0.67)));
}
// Heat ramp for a value in [0,1]: black, blue, magenta, orange, yellow, white.
vec3 debugHeat(float t) {
    t = clamp(t, 0.0, 1.0);
    return clamp(vec3(1.5 * t, 1.6 * t * t * t - 0.1, 0.9 * sin(PI * t) + 0.2 * t * t), 0.0, 1.0);
}

// ---- shader ----
const vec2 anchor=vec2(-.67,-.38);
const float scaleStep=.60;
const float wind=.52;
const float exposure=1.12;

vec3 localPoint(vec3 p){
    p.xy=rot2(.0575)*(p.xy-anchor);
    p.yz=rot2(-.53)*p.yz;
    return p;
}
vec2 map(vec3 p){
    vec3 q=localPoint(p);
    float wood=sdRoundBox(q-vec3(1.09,0.,0.),vec3(1.09,.118,.118),.009);
    float h=length(q*vec3(.65,1.,1.))-.266+.045*q.x;
    if(h<.12){
        float crust=.036*(valueNoise(12.*q)-.5)+.009*(valueNoise(35.*q)-.5);
        h+=crust*(1.-smoothstep(.05,.12,h));
    }
    float table=(p.y+.655+.24*p.z)*.97;
    if(table<min(h,wood))return vec2(table,3.);
    return h<wood?vec2(h,1.):vec2(wood,2.);
}
// Distance gap between adjacent ash flakes, plus a persistent flake id.
vec2 fracture(vec3 q){
    vec3 p=q*vec3(11.,15.,14.)+.22*(valueNoise(q*51.)-.5);
    float f1=5.,f2=5.,id=0.;
    for(int z=-1;z<=1;z++) for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        vec3 b=floor(p)+vec3(x,y,z);
        vec3 v=b+.15+.7*hash33(b)-p;
        float d=dot(v,v);
        if(d<f1){f2=f1;f1=d;id=hash13(b);}
        else f2=min(f2,d);
    }
    return vec2(sqrt(f2)-sqrt(f1),id);
}
float flutter(float a){return .11*sin(3.*a)+.065*sin(5.*a+.8)+.032*sin(9.*a);}
vec3 surface(vec3 p,vec3 n,float a,float id){
    vec3 q=localPoint(p);
    float heat=flutter(a);
    vec3 light=vec3(anchor,.13)+vec3(.18+.11*sin(a),.55+heat*.4,0.)-p;
    vec3 l=normalize(light);
    float sh=softShadow(p+n*.004,l,.012,length(light),3.);
    float ao=calcAO(p,n,.18);
    vec3 alb,emit=vec3(0.);
    if(id>2.5){
        vec2 st=p.xz;
        float flake=fbm(st*vec2(10.,18.),4);
        vec3 grit=valueNoiseD(st*vec2(90.,68.));
        vec3 m=normalize(n+vec3(grit.y,.0,grit.z)*.081);
        vec3 h=normalize(l+vec3(0.,0.,1.));
        float spec=pow(max(0.,dot(m,h)),18.);
        vec3 slate=vec3(.058,.065,.074)*(.56+.75*flake+.57*grit.x);
        float b=exp(-3.8*length(st-vec2(anchor.x,0.)));
        vec3 lamp=vec3(5.,1.51,.33)*(1.+heat)*sh*(max(0.,dot(l,m))*slate+.055*spec)/dot(light,light);
        return ao*(lamp+slate*vec3(.16,.28,.47)+vec3(.68,.056,.003)*b);
    }
    if(id<1.5){
        vec2 plate=fracture(q);
        float soot=valueNoise(9.*q);
        float dust=valueNoise(q*125.);
        float fissure=1.-smoothstep(.006,.115,plate.x);
        float hot=smoothstep(-.45,.46,p.y-anchor.y-.35*q.x+.46*(soot-.5)+.08*sin(4.*a+q.x*13.));
        float fire=hot*(.01+.41*fissure+.33*dust+.28*plate.y+.11*soot);
        fire*=.69+.45*valueNoise(q*38.);
        emit=vec3(13.,2.5,.22)*pow(vec3(fire),vec3(3.,5.,8.));
        alb=mix(vec3(.011,.007,.006),vec3(.65,.61,.58),smoothstep(.31,.91,.53*plate.y+.25*soot+.32*dust));
        alb*=.2+.8*smoothstep(.0,.14,plate.x);
        n=normalize(n+.33*(hash33(floor(q*140.))-.5));
    }else{
        vec2 crosscut=q.yz+vec2(.007,.012)*sin(q.x*3.+q.yz*7.);
        float pore=valueNoise(vec3(q.x*9.,crosscut*108.));
        float fibre=valueNoise(vec3(q.x*3.,crosscut*45.));
        float sap=valueNoise(vec3(q.x*23.,crosscut*185.));
        float split=valueNoise(vec3(q.x*5.,crosscut*183.));
        float pits=smoothstep(.64,.91,split)*smoothstep(.18,.75,sap);
        float scorch=q.x+.16*fibre+.07*pore+.017*sap;
        alb=mix(vec3(.44,.19,.061),vec3(.98,.76,.46),fibre)*(.33+.58*pore+.57*sap)*(1.-.78*pits);
        alb=mix(vec3(.024,.012,.009)*(.38+pore),alb,smoothstep(.64,1.24,scorch));
        emit=vec3(1.8,.1,.002)*smoothstep(.72,.94,pore)*sap*sap* (1.-smoothstep(.55,.84,scorch));
        n=normalize(n+vec3(.02*(sap-.5),.32*(pore-.5)+.38*(split-.5),.04*(fibre-.5)));
    }
    vec3 key=vec3(4.2,1.52,.38)*(1.+heat)*sh*max(0.,dot(n,l))/dot(light,light);
    float rim=max(0.,dot(n,normalize(vec3(-.7,.3,-.54))));
    vec3 fill=vec3(.25,.38,.56)*(.68+.32*n.y+3.8*rim);
    float glint=pow(max(dot(n,normalize(l+vec3(0.,0.,1.))),0.),18.);
    return emit+ao*(alb*(max(fill,vec3(.02))+key)+.036*key*glint);
}
// Integrate each circular cross section only as far as the first solid.
float chord(float r,float x,float depth){
    float z=sqrt(max(0.,r*r-x*x));
    return clamp(z-depth,0.,2.*z);
}
float drift(float t,float a){
    return wind*t*t+t*(.15*sin(6.*t-2.*a)+.095*sin(3.*t-a)+.04*sin(13.*t-4.*a));
}
vec3 fire(vec2 p,float depth,float a){
    float t=clamp((p.y+.13)/(1.32+.59*flutter(a)),0.,1.);
    float x=p.x-drift(t,a)-.016*t*sin(28.*t-6.*a);
    float r=.452*sqrt(max(0.,1.-pow(abs(1.53*t-.47),2.)))*(1.-t);
    r*=1.+.048*sin(19.*t-5.*a)+.043*sin(9.*t-3.*a);
    float fade=smoothstep(-.13,.14,p.y)*(1.-smoothstep(.85,1.,t));
    float d=chord(r,x,depth);
    float fringe=exp(-abs(abs(x)-r)*41.)*smoothstep(.16,.42,t);
    // Lean hollow reaction zone. The hot wall flickers before the cooler tip.
    float h=t+.083*sin(9.*x-4.*t+a)+.043*sin(21.*x+12.*t-2.*a);
    float hollow=1.-smoothstep(.23,.74,h);
    float inner=chord(.94*r*hollow,x+.044*sin(12.*t-3.*a)*hollow,depth);
    float lip=d-chord(.964*r,x,depth);
    float gold=max(0.,d-inner)*smoothstep(.13,.47,h);
    float wisp=chord(.65*r,x+.26*r*sin(16.*t-4.*a),depth);
    vec3 c=vec3(49.,17.,2.8)*gold*(.8+.2*sin(14.*t-3.*a))
           +vec3(6.,.94,.018)*lip+vec3(12.,4.,.18)*wisp*smoothstep(.34,.7,t);
    c+=vec3(.011,.39,2.4)*(lip*3.6+.035*d)*(1.-smoothstep(.26,.51,h));
    float bloom=exp(-4.*length(vec2(p.x-.21,p.y-.58)));
    return (c+vec3(.43,.075,.005)*fringe)*fade+vec3(.29,.055,.006)*bloom+vec3(.07,.008,.001)*exp(-6.*length(p));
}
// Specks entrained in the updraft, extinguished before phase wrap.
vec3 sparks(vec2 p,float a){
    float sum=0.;
    for(int i=0;i<14;i++){
        vec3 b=hash33(vec3(27,i,72));
        float u=fract(a/6.2831853+b.x);
        float side=b.y>.5?1.:-1.;
        vec2 pos=vec2(side*(.22+.24*b.z*u)+.41*u*u+.062*sin(7.*u+17.*b.z),.09+1.29*u);
        vec2 d=p-pos;
        d.x-=d.y*(.63*u+.18*side+.34*cos(7.*u+17.*b.z));
        d.y*=.21+.56*b.y;
        float r=length(d)/(.0017+.003*b.z);
        sum+=smoothstep(.01,.2,u)*(1.-smoothstep(.32,.87,u))*(exp(-r*r)+.026*exp(-.23*r));
    }
    return sum*vec3(5.,.93,.059);
}
vec3 night(vec2 uv){
    vec3 c=vec3(.006,.016,.028)*(.8+fbm(uv*1.5,4));
    for(int i=0;i<22;i++){
        vec3 b=hash33(vec3(i,12,9));
        vec2 d=uv-(b.xy-.5)*vec2(4.,2.4);
        float r=.038+.17*b.z;
        c+=vec3(.026,.071,.098)*b.z*b.z*b.z*(1.-smoothstep(.49,1.43,length(d)/r));
    }
    return c;
}
vec3 render(vec2 uv,float a){
    vec3 ro=vec3(uv,3.),rd=vec3(0.,0.,-1.);
    // Conservative stride through the displaced match head. The slate recedes to the far cut.
    vec3 hit=raymarch(ro,rd,.7,6.,scaleStep);
#if DEBUG_MODE == 4
    return debugHeat(hit.z/64.);
#endif
    vec3 c=night(uv);
    if(hit.x>=0.){
        vec3 p=ro+hit.x*rd;
        vec3 n=calcNormal(p,.003);
#if DEBUG_MODE == 2
        return debugNormal(n);
#elif DEBUG_MODE == 3
        return debugIdColor(hit.y);
#endif
        c=mix(surface(p,n,a,hit.y),c,smoothstep(.4,2.4,-p.z));
    }
    c+=sparks(uv-anchor,a);
    c+=fire(uv-anchor,hit.x<0.?-1.:3.-hit.x,a);
    return tonemapAgXPunchy(c*exposure*vignette(uv,2.8));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.);
    for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+aaOffset(i))-iResolution.xy)/iResolution.y;
        sum+=render(uv,6.2831853*fract(iTime/3.));
    }
    fragColor=vec4(linearToSrgb(sum/float(AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
