#version 300 es
// void brickDdaStep(inout ivec3 brick, ivec3 stepDir, inout vec3 tNext, vec3 tDelta) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-268-brickDdaStep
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
// ECHO / type foundry
// @render time=1.2
#define DEBUG_MODE 0 // 2 normals, 4 brick transitions
#define AA 4 // square root of camera samples per pixel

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

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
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

// ---- shader-skills library: volume ----
// Initialize Amanatides-Woo 3D DDA brick traversal at ray parameter tEnter inside [boxMin, boxMax]. Sets the starting brick index, integer step sign, distance to next brick boundary tNext, and per-axis step tDelta.
void brickDdaInit(vec3 ro, vec3 rd, float tEnter, vec3 boxMin, vec3 boxMax, ivec3 brickDims,
                  out ivec3 brick, out ivec3 stepDir, out vec3 tNext, out vec3 tDelta) {
    vec3 extent = max(boxMax - boxMin, vec3(1e-6));
    vec3 brickSize = extent / vec3(brickDims);
    vec3 pStart = ro + rd * (tEnter + 1e-5);
    vec3 g = clamp((pStart - boxMin) / brickSize, vec3(0.0), vec3(brickDims) - 1e-4);
    brick = clamp(ivec3(floor(g)), ivec3(0), brickDims - 1);
    for (int a = 0; a < 3; a++) {
        float d = rd[a];
        if (abs(d) < 1e-8) {
            stepDir[a] = 1;
            tDelta[a] = 1e20;
            tNext[a] = 1e20;
        } else if (d > 0.0) {
            stepDir[a] = 1;
            float nextPlane = boxMin[a] + float(brick[a] + 1) * brickSize[a];
            tDelta[a] = brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        } else {
            stepDir[a] = -1;
            float nextPlane = boxMin[a] + float(brick[a]) * brickSize[a];
            tDelta[a] = -brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        }
    }
}
// Ray parameter t where the DDA exits the current brick.
float brickDdaNextT(vec3 tNext) {
    return min(tNext.x, min(tNext.y, tNext.z));
}
// Advance the 3D DDA state by one brick across the nearest exit plane.
void brickDdaStep(inout ivec3 brick, ivec3 stepDir, inout vec3 tNext, vec3 tDelta) {
    if (tNext.x <= tNext.y && tNext.x <= tNext.z) {
        brick.x += stepDir.x;
        tNext.x += tDelta.x;
    } else if (tNext.y <= tNext.z) {
        brick.y += stepDir.y;
        tNext.y += tDelta.y;
    } else {
        brick.z += stepDir.z;
        tNext.z += tDelta.z;
    }
}
// Return true if brick lies inside [0, brickDims - 1].
bool brickInBounds(ivec3 brick, ivec3 brickDims) {
    return all(greaterThanEqual(brick, ivec3(0))) && all(lessThan(brick, brickDims));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const vec3 pitch=vec3(1,1.32,.5);
const ivec3 dims=ivec3(24,19,10);
const vec3 low=vec3(-12,-12.54,-2);
const float travel=.45;
const float aperture=.020;
float phase;
int transitions;

float glyph(vec2 p,int k){
    vec2 a=abs(p);
    float ring=abs(length(vec2(p.x,max(a.y-.15,0.0)))-.28)-.077;
    float stem=sdBox(vec2(a.x-.268,p.y),vec2(.074,.486));
    float bar=sdBox(p,vec2(.29,.069));
    float ends=sdBox(vec2(p.x,a.y-.417),vec2(.336,.069));
    float serif=sdBox(vec2(a.x-.266,a.y-.455),vec2(.134,.031));
    if(k==0){
        float tip=sdBox(vec2(p.x-.301,a.y-.38),vec2(.035,.07));
        return min(tip,min(min(ends,sdBox(p+vec2(.055,0),vec2(.255,.059))),max(stem,p.x)));
    }
    if(k==1)return max(ring,min(p.x-.12,.128-a.y));
    if(k==2)return min(serif,min(stem,bar));
    if(k==3)return ring;
    if(k==4)return min(sdBox(p,vec2(.073,.44)),ends);
    if(k==5)return min(stem,sdBox(vec2(p.x+.53*p.y,p.y),vec2(.076,.486)));
    if(k==6)return min(max(stem,p.x),max(ends,p.y));
    if(k==7)return min(sdBox(p,vec2(.078,.48)),max(ends,-p.y));
    if(k==8)return min(bar,abs(length(vec2(p.x,p.y*.98))-.275)-.069);
    return min(ends,sdBox(vec2(p.x-.59*p.y,p.y),vec2(.08,.45)));
}
// One moving sort can occupy several vertical bricks.
vec4 sortData(ivec2 cell){
    vec2 id=vec2(cell)-vec2(10,9);
    float seed=hash12(vec2(cell));
    bool hero=id.y==0. && id.x>=0. && id.x<4.;
    float w=phase-1.18*id.x-.52*abs(id.y);
    float lift=pow(.5+.5*cos(w),4.);
    float h=hero?.29+travel*lift:-.18+.21*seed+.13*lift;
    return vec4(h,hero?id.x:floor(10.*seed),hero?1.:0.,seed);
}
vec2 metal(vec3 q,vec4 s){
    float body=sdBox(q+vec3(0,0,1.5),vec3(.452,.61,1.465))-.030;
    // Foundry nick on the near wall, cut across the shank.
    body=max(body,.039-length(q.yz+vec2(.643,.235)));
    float letter=glyph(q.xy,int(s.y));
    vec2 v=vec2(letter+.019+min(q.z-.109,0.)*.19,abs(q.z-.070)-.069);
    float face=length(max(v,0.))+min(max(v.x,v.y),0.)-.021;
    return vec2(min(body,face),float(face<body));
}
bool trace(vec3 ro,vec3 rd,out vec3 q,out vec4 s,out float t,out float visibility){
    ivec3 brick,stepDir;
    vec3 tNext,tDelta;
    brickDdaInit(ro,rd,0.,low,low+pitch*vec3(dims),dims,brick,stepDir,tNext,tDelta);
    transitions=0; t=0.; visibility=1.;
    for(int i=0;i<32 && brickInBounds(brick,dims);i++){
        // Each interval is half open. Corner ties can give an empty interval.
        float stop=brickDdaNextT(tNext);
        s=sortData(brick.xy);
        vec3 base=vec3(low.xy+pitch.xy*(vec2(brick.xy)+.5),s.x);
        if(low.z+float(brick.z)*pitch.z<s.x+.161){
            for(int j=0;j<56 && t<stop;j++){
                q=ro+rd*t-base;
                float d=metal(q,s).x;
                if(d<.00035)return true;
                visibility=min(visibility,8.*d/max(.001,t));
                t+=.80*d; // bound the sloping stems and flared bases
            }
        }
        t=stop;
        transitions++;
        brickDdaStep(brick,stepDir,tNext,tDelta);
    }
    return false;
}
vec3 photo(vec2 uv,vec2 lens){
    vec3 rd=normalize(vec3(-.255,.81,-1));
    vec3 right=normalize(cross(rd,vec3(0,0,1)));
    vec3 ro=3.05*(uv.x*right+uv.y*cross(right,rd))*.52+vec3(0,0,.43);
    rd=normalize(rd+.065*(ro-vec3(0,0,.43)));
    // Tilt the focus plane toward the line of type.
    ro+=rd*(.61-ro.z)*.76/rd.z;
    rd=normalize(rd+aperture*(lens.x*right+lens.y*cross(right,rd)));
    ro-=rd*(2.9-ro.z)/(-rd.z);
    vec3 q;vec4 s;float t,vis;
    if(!trace(ro,rd,q,s,t,vis))return vec3(.003);
    if(DEBUG_MODE==4)return vec3(.015,.08,.19)*float(transitions);
    vec3 p=ro+t*rd;
    vec2 e=vec2(.0006,0);
    vec3 n=normalize(vec3(metal(q+e.xyy,s).x-metal(q-e.xyy,s).x,
      metal(q+e.yxy,s).x-metal(q-e.yxy,s).x,metal(q+e.yyx,s).x-metal(q-e.yyx,s).x));
    float face=metal(q,s).y;
    vec3 light=normalize(vec3(-.91,.56,1)+vec3(.11*lens,0.));
    vec3 tmp;vec4 data;float len,sh;
    if(trace(p+n*.002,light,tmp,data,len,sh))sh=0.;
    float ao=clamp(metal(q+.085*n,s).x*11.,.1,1.);
    float top=max(n.z,0.);
    float polish=face*smoothstep(.108,.144,q.z);
    vec2 st=q.xy+q.z*vec2(.24,.47)+s.w*15.;
    vec2 cut=mix(vec2(q.x+q.y,q.z),q.xy,smoothstep(.3,.9,top))+s.w*13.;
    cut.y+=cut.x*(s.w-.5)*.35;
    float grain=valueNoise(cut*vec2(13,181));
    float patina=fbm(st*6.,5);
    float fleck=valueNoise(st*150.);
    float stain=smoothstep(.16,.49,patina+.23*(fleck-.5));
    float pits=smoothstep(.78,.98,fleck);
    vec2 bump=valueNoiseD(st*68.).yz*.013+vec2(.008,.079)*(grain-.5);
    bump+=.055*valueNoiseD(st*5.).yz+.038*pits;
    vec3 r=reflect(rd,normalize(n+vec3(bump,0.)));
    vec3 tint=mix(vec3(.36,.49,.60)*(.65+.48*s.w),vec3(1,.49,.135),s.z);
    float att=mix(.24,1.,s.z)*ao;
    float shine=mix(.053,1.,polish)*mix(.48,1.,s.z);
    float score=smoothstep(.79,.96,valueNoise(cut*vec2(5.,196.)));
    float scuff=smoothstep(.78,.93,valueNoise(vec2(st.x+st.y*.65,st.y-st.x*.65)*vec2(4.,158.)));
    float finish=(1.-.58*score)*(1.-.52*scuff)*(1.-.76*stain)*(1.-.69*pits)*(.69+.62*grain);
    vec3 base=tint*finish;
    // Rectangular skylights and low edge cards reflected in the platen.
    vec3 w=p+r*(3.4-p.z)/max(.15,r.z);
    float panel=1.-smoothstep(.14,1.04,abs(w.x+.35*w.y+.54));
    float rim=1.-smoothstep(.14,.88,abs(w.x+.37*w.y-2.65));
    vec3 env=vec3(.13,.17,.24)+vec3(6.7,6.4,5.65)*panel+vec3(4.7,5.,5.7)*rim;
    env*=smoothstep(.03,.55,r.z);
    env+=vec3(3.,2.6,2.)*smoothstep(.63,.98,-r.x)*smoothstep(-.2,.2,r.z);
    env+=vec3(1.8,2.,2.6)*smoothstep(.72,.99,r.x)*smoothstep(-.2,.2,r.z);
    // Long white edge reflection along the rolled shoulders.
    env+=vec3(6.,5.8,5.)*exp(-90.*(r.z-.29)*(r.z-.29));
    float key=sh*max(dot(n,light),0.);
    float edge=pow(max(0.,1.-abs(dot(rd,n))),3.);
    vec3 col=base*(att*(.028+.049*top)+(.11+.08*s.z+.15*polish)*key);
    col+=mix(base,vec3(1),.32)*edge*ao*(.18+1.2*sh);
    col+=base*env*att*shine*(.38+.62*sh);
    col+=mix(tint,vec3(1.),.4)*pow(max(dot(r,light),0.),35.)*sh*5.;
    col+=tint*finish*.014*exp(min(0.,q.z*4.));
    if(DEBUG_MODE==2)return .5+.5*n;
    return col*exp(-.29*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*(fract(iTime/3.)-.18);
    vec3 c=vec3(0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        vec2 lens=fract(vec2(.75487767,.56984029)*float(i+AA*j)+hash22(fragCoord));
        c+=tonemapAgXPunchy(photo(uv,2.*lens-1.));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
