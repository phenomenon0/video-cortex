#version 300 es
// vec3 raymarchRefined(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale, float voxelSize, int refineSteps) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-159-raymarchRefined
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
// Last light • Physalis
#define DEBUG_MODE 0 // 2 normals, 4 steps, 5 membrane opacity

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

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
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Conservative step size for a sampled 3D SDF with voxel spacing voxelSize. Uses stepScale * d outside the narrow band and caps steps near zero to avoid skipping thin walls or grazing silhouettes under trilinear interpolation error.
float sdfConservativeStep(float d, float stepScale, float voxelSize, float hitEps) {
    float s = clamp(stepScale, 0.1, 1.0);
    float ad = max(d, 0.0);
    if (ad <= hitEps) return 0.0;
    float baseStep = ad * s;
    if (voxelSize > 0.0 && ad < 1.5 * voxelSize) {
        float bandStep = min(baseStep, 0.35 * voxelSize);
        return max(bandStep, min(0.15 * voxelSize, max(0.5 * ad, hitEps)));
    }
    return max(baseStep, hitEps);
}
// Conservative sphere trace with zero-crossing detection and bisection refinement for sampled distance fields. Returns vec3(t, materialId, stepCount) with t = -1 on a miss. Whenever a step crosses from positive to negative distance, refines the bracket [tPrev, t] with refineSteps bisection iterations so hit depth and normals stay accurate on thin shells and grazing rays.
vec3 raymarchRefined(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale, float voxelSize, int refineSteps) {
    float t = tmin;
    float tPrev = tmin;
    float dPrev = 1e9;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        float hitEps = max(0.0002 * t, 1e-5);
        if (h.x <= 0.0 && dPrev > 0.0 && i > 0) {
            float tLo = tPrev;
            float tHi = t;
            float matId = h.y;
            int nRef = clamp(refineSteps, 0, 12);
            for (int j = ZERO; j < nRef; j++) {
                float tMid = 0.5 * (tLo + tHi);
                vec2 hm = map(ro + rd * tMid);
                if (hm.x > 0.0) {
                    tLo = tMid;
                } else {
                    tHi = tMid;
                    matId = hm.y;
                }
            }
            return vec3(0.5 * (tLo + tHi), matId, float(i + nRef));
        }
        if (abs(h.x) <= hitEps || h.x <= 0.0) {
            return vec3(t, h.y, float(i));
        }
        tPrev = t;
        dPrev = h.x;
        t += sdfConservativeStep(h.x, stepScale, voxelSize, hitEps);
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
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const int refinements=8;
const float wind=.106;
const float pitch=.022;
const float wall=.007;
float phase;
vec3 localPoint(vec3 p){
    p.y-=.61;
    float a=-.31+wind*sin(phase)+.019*sin(2.*phase+.6);
    p.xy=mat2(cos(a),sin(a),-sin(a),cos(a))*p.xy;
    p.y+=.61;
    float b=.08+.145*cos(phase-.45);
    p.xz=mat2(cos(b),sin(b),-sin(b),cos(b))*p.xz;
    return p;
}
// Evaluate a virtual 3D grid in a deformed coordinate frame.
// Each vector holds the four distances in one xy slab.
float sampledBall(vec3 q){
    vec3 u=q/pitch, a=floor(u)*pitch, b=a+pitch, f=fract(u);
    vec4 s=vec4(a.x,b.x,a.x,b.x), t=vec4(a.yy,b.yy);
    vec4 r=s*s+t*t;
    vec4 d=mix(sqrt(r+a.z*a.z),sqrt(r+b.z*b.z),f.z);
    vec2 e=mix(d.xy,d.zw,f.y);
    return mix(e.x,e.y,f.x)-.62;
}
float longitude(vec3 p){
    return atan(p.z,p.x+1e-7)+.23*p.y+.058*sin(p.y*6.+p.x*4.);
}
float skin(vec3 p){
    float u=(p.y+.155)/.815;
    float a=longitude(p);
    float lobe=cos(5.*a);
    float fold=1.+.052*lobe+.038*cos(10.*a)+.016*cos(20.*a)+.02*sin(3.*a);
    float w=max(.24,.85+.48*u)*fold;
    return sampledBall(vec3(p.xz/w,.62*u))*min(w,1.);
}
vec2 map(vec3 p){
    p=localPoint(p);
    float d=abs(skin(p))-wall;
    // Normalize the compressed field near the zero set. The narrow-band
    // step cap still keeps a single advance below the membrane thickness.
    d*=mix(1.82,1.,smoothstep(.009,.03,abs(d)));
    float y=max(0.,p.y-.61);
    float stem=length(vec3(p.x+.62*y*y,p.z,min(0.,p.y-.51)))-.018-.057*exp(-18.*y);
    float collar=length(vec2(length(p.xz)-.054,.96*(p.y-.652)))-.037-.009*cos(5.*longitude(p));
    stem=min(stem,collar);
    return d<stem?vec2(d,1.):vec2(stem,2.);
}
// The canopy is outside the focus plane. Group the discs in sunlit gaps.
vec3 grove(vec2 uv){
    vec2 v=uv+vec2(.036*sin(phase),.012*cos(phase));
    float f=fbm(v*1.65,4);
    float gap=exp(-1.38*dot(v+vec2(1.,-.57),v+vec2(1.,-.57)));
    vec3 c=mix(vec3(.004,.013,.019),vec3(.066,.139,.124),smoothstep(-.52,.62,f+.19*v.y));
    c+=gap*(.52+.42*f)*vec3(.43,.49,.27);
    for(int i=0;i<65;i++){
        vec3 h=hash33(vec3(i,8,25));
        float d=length(v-(h.xy-.5)*vec2(4.,2.5))/(.045+.16*h.z);
        c+=mix(vec3(.03,.075,.066),vec3(1.45,1.36,.68),gap*gap)*
            (.23+.58*h.z)*(1.-smoothstep(.72,1.04,d))*smoothstep(-.25,.54,f+.14);
    }
    // Defocused branch with a younger calyx behind the focus plane.
    vec2 k=v-vec2(1.12,.315);
    k.x-=.13*k.y+.046*sin(phase-.84);
    float stalk=abs(k.x+.53*k.y*k.y-.046);
    c=mix(c,vec3(.009,.019,.008),.7*(1.-smoothstep(.0,.074,stalk))*smoothstep(.2,.39,k.y));
    float shape=length(vec2(k.x/max(.24,.69+.94*k.y),k.y))-.39;
    vec3 distant=mix(vec3(.064,.029,.015),vec3(.72,.214,.041),smoothstep(-.23,.36,k.y-1.65*k.x));
    distant*=.87+.093*cos(k.x*33.-k.y*4.);
    c=mix(c,distant,.75*(1.-smoothstep(-.12,.12,shape)));
    return c;
}
const vec3 seed=vec3(.008,.184,.0);
const float radius=.337;
vec3 fruit(vec3 p,vec3 d,vec3 sun,float t){
    vec3 n=(p+t*d-seed)/radius;
    vec3 g=radius*n;
    vec3 m=normalize(n+.032*(vec3(valueNoise(g*86.),valueNoise(g*83.+9.),valueNoise(g*89.+3.))-.5));
    float wax=fbm(g*27.,3,2.,.5);
    float nv=clamp(-dot(d,n),0.,1.);
    float nl=dot(n,sun);
    vec3 r=reflect(d,m);
    // Project the ribs onto the wax along the incident light.
    float along=dot(g,sun);
    vec3 filterPoint=seed+g+sun*(sqrt(max(0.,along*along+.55*.55-dot(g,g)))-along);
    float slat=pow(.5+.5*cos(10.*longitude(filterPoint)),6.);
    float filterLight=(1.-.78*slat)*(.44+.56*smoothstep(-.45,.46,filterPoint.z+.5));
    float sky=smoothstep(.56,.98,r.y-.22*r.x);
    vec2 window=r.xy-vec2(-.46,.46);
    float shine=exp(-dot(window*vec2(62.,112.),window))*smoothstep(.28,.76,r.z);
    shine*=.35+.65*smoothstep(.003,.029,abs(window.x+.024));
    float rim=pow(1.-nv,3.);
    float mottled=.85+.29*wax+.15*valueNoise(g*122.);
    vec3 c=vec3(.78,.032,.003)*mottled*(.043+.39*max(0.,dot(n,normalize(vec3(-.45,.5,.56))))+filterLight*3.65*pow(max(0.,.72*nl+.36),2.));
    c+=vec3(.98,.065,.005)*rim*(.066+max(0.,nl));
    c+=vec3(.48,.75,.97)*sky*(.107+.31*rim)+vec3(2.9,2.69,2.32)*shine+vec3(.17,.24,.27)*rim*smoothstep(.44,.95,r.x);
    return c*(1.-.76*smoothstep(.65,1.,n.y));
}
// Reticulation follows twisting seams. Corrosion removes whole cells first.
vec4 tissue(vec3 q,float nl,float nv,float back,vec3 sun){
    float a=longitude(q);
    if(a<-.96)a+=6.2831853;
    float u=(q.y+.155)/.815;
    float width=max(.12,.53+.29*u);

    float grain=fbm(q*27.,4,2.08,.56);
    float flake=valueNoise(q*173.);
    float offset=.021*grain+.008*sin(45.*q.y+a*3.);
    float seam=abs(fract(a*1.59155+.5)-.5);
    float rib=1.-smoothstep(.005,.023,.628*seam*width+.002*grain);
    vec2 field=vec2(a*.54,q.y-.11*seam-.02*sin(9.*a));
    vec2 net=field*vec2(19.,14.)+offset*10.+.44*vec2(sin(q.y*22.),cos(a*18.));
    vec4 cell=voronoi(net,.92);
    float edge=cell.y-cell.x;
    float vein=1.-smoothstep(.012,.155,edge);
    vec4 fine=voronoi(net*2.68+grain*.21,.88);
    float capillary=1.-smoothstep(.02,.24,fine.y-fine.x);
    float decay=fbm(q*3.8,4,2.,.62)+.36*hash12(cell.zw);
    float dry=smoothstep(.16,.32,decay+.55*q.x-.4*q.y+.26);
    float torn=smoothstep(.14,.43,q.z+.46*q.y-.13+.34*grain+.21*decay);
    dry=max(dry,torn);
    // Leave short lateral branches attached to the harder ribs.
    float branch=1.-smoothstep(.06,.35,seam+.105*grain+.09*sin(22.*q.y+a*2.));
    float erosion=torn-.53*branch-.31*smoothstep(.28,.49,q.y);
    float lace=max(rib,max(vein*(1.-smoothstep(.55,.91,erosion+.13*grain)),
                           .49*(1.-torn)*capillary));
    float alpha=mix(1.,lace,dry);
    float shadow=smoothstep(.24,.44,length((q-seed)-min(dot(q-seed,sun),0.)*sun));
    float contact=smoothstep(.025,.19,length(q-vec3(0,.66,0)));
    float glow=contact*exp(2.32*nl)*(.19+.81*shadow);
    float stain=smoothstep(.33,.72,grain+.32*flake);
    vec3 orange=mix(vec3(.58,.086,.008),vec3(.99,.45,.074),smoothstep(-.44,.76,q.y+.35*grain));
    orange*=1.+.44*grain-.24*vein-.19*capillary-.55*stain;
    vec3 straw=vec3(.93,.58,.227)*(.56+.52*flake+.32*grain);
    vec3 c=mix(orange,straw,max(.83*rib,dry));
    c*=1.+rib*.44*sin(60.*a+.45*grain);
    c*=.12+glow*(1.3+dry*.66)+.25*max(nl,0.);
    c+=vec3(.19,.23,.26)*pow(1.-nv,3.);
    return vec4(c*mix(1.,.42,back),alpha);
}
vec3 scene(vec2 uv){
    vec3 ro=vec3(.47,-.115,4.3),rd=normalize(vec3(uv,-4.06));
    vec3 h=raymarchRefined(ro,rd,2.96,5.6,.62,pitch,refinements);
    if(DEBUG_MODE==4)return vec3(h.z/95.);
    if(h.x<0.)return grove(uv);
    vec3 p=ro+h.x*rd,n=calcNormal(p,.005);
    if(DEBUG_MODE==2)return .5+.5*n;
    vec3 q=localPoint(p),d=normalize(localPoint(p+rd)-q);
    vec3 l=normalize(vec3(-.84,.61,-.53));
    vec3 sun=localPoint(p+l)-q;
    float nl=dot(n,l);
    if(h.y>1.5){
        float fiber=valueNoise(vec3(q.x+.62*pow(max(0.,q.y-.61),2.),q.y*.1,q.z)*135.);
        return vec3(.32,.205,.052)*(.55+fiber)*(.48+6.*max(nl,0.)+pow(1.-abs(dot(n,rd)),2.));
    }
    vec4 face=tissue(q,nl,abs(dot(n,rd)),0.,sun);
    if(DEBUG_MODE==5)return vec3(face.a);
    if(face.a>.999)return face.rgb;
    float b=dot(d,seed-q);
    float disc=b*b-dot(seed-q,seed-q)+radius*radius;
    vec3 inside;
    if(disc>0. && b>0.)inside=fruit(q,d,sun,b-sqrt(disc));
    else{
        // Trace in reverse to resolve the far membrane independently.
        vec3 farHit=raymarchRefined(ro+rd*6.,-rd,.4,6.-h.x,.62,pitch,refinements);
        inside=grove(uv)*.71;
        if(farHit.x>0.){
            vec3 fp=ro+rd*(6.-farHit.x);
            vec3 fn=calcNormal(fp,.005);
            vec4 rear=tissue(localPoint(fp),dot(fn,l),abs(dot(fn,rd)),1.,sun);
            inside=mix(inside,rear.rgb,rear.a);
        }
    }
    return mix(inside,face.rgb,face.a);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 col=vec3(0.);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(float(j%2),float(j/2))*.5-.25;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=tonemapAgXPunchy(scene(uv)*exp(-.26*dot(uv,uv)))*.25;
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
