#version 300 es
// float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims, int slicesPerRow, ivec3 minCell, ivec3 maxCell) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-263-sampleTrilinearAtlas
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
// Virtual 64x64 R8 atlas, 4x4 tiles of 16x16 nodes. No texture binding needed.
#define MIXKEY(P) (uint((P).x)*1597334677u ^ uint((P).y)*3812015801u)
#define BYTEAT(P) (((MIXKEY(P) ^ (MIXKEY(P)>>16u))*2246822519u)>>24u)
// Repeat the low face at node 13 inside each tile. Define the read before bundling.
// Remove the texelFetch define to use an equivalent baked iChannel0.
#define ADDRESS(P) ivec2((P).x,(P).y-(((P).y%16==13)?12:0))
#define texelFetch(A,P,L) vec4(float(BYTEAT(ADDRESS(P)))/255.0)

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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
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
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: volume ----
// Map a 3D lattice index idx in [0, dims - 1] to a 2D texture coordinate packed with slicesPerRow z-slices per row.
ivec2 atlasCoord3D(ivec3 idx, ivec3 dims, int slicesPerRow) {
    ivec3 c = clamp(idx, ivec3(0), dims - 1);
    int sx = c.z % slicesPerRow;
    int sy = c.z / slicesPerRow;
    return ivec2(sx * dims.x + c.x, sy * dims.y + c.y);
}
// Sample a trilinearly interpolated scalar density field from a 2D atlas storing (cellDims + 1) lattice nodes in .r. Clamping cell indices to [minCell, maxCell] keeps all 8 corners inside the brick's +1-padded sample block.
float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims,
                           int slicesPerRow, ivec3 minCell, ivec3 maxCell) {
    vec3 u = clamp((p - boxMin) / max(boxMax - boxMin, vec3(1e-6)), vec3(0.0), vec3(1.0)) * vec3(cellDims);
    ivec3 c = clamp(ivec3(floor(u)), minCell, maxCell);
    vec3 f = clamp(u - vec3(c), vec3(0.0), vec3(1.0));
    ivec3 sampleDims = cellDims + 1;
    float c000 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 0, 0), sampleDims, slicesPerRow), 0).r;
    float c100 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 0, 0), sampleDims, slicesPerRow), 0).r;
    float c010 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 1, 0), sampleDims, slicesPerRow), 0).r;
    float c110 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 1, 0), sampleDims, slicesPerRow), 0).r;
    float c001 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 0, 1), sampleDims, slicesPerRow), 0).r;
    float c101 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 0, 1), sampleDims, slicesPerRow), 0).r;
    float c011 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 1, 1), sampleDims, slicesPerRow), 0).r;
    float c111 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 1, 1), sampleDims, slicesPerRow), 0).r;
    float x00 = mix(c000, c100, f.x);
    float x10 = mix(c010, c110, f.x);
    float x01 = mix(c001, c101, f.x);
    float x11 = mix(c011, c111, f.x);
    return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}
float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims, int slicesPerRow) {
    return sampleTrilinearAtlas(atlas, p, boxMin, boxMax, cellDims, slicesPerRow, ivec3(0), cellDims - 1);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// @render time=0.75
// Cinderfall | telephoto across the caldera
const vec2 VENT=vec2(-.21,-.196);
const int STEPS=106;
const vec3 SUN=vec3(-.84,.25,-.48);
float phase, clockAngle, blast;

// Clamp wind-displaced x/z samples to this brick. Its last valid node is (13,13,13).
float lattice(vec3 q){
    q.y=1.0+mod(q.y,12.0);
    return sampleTrilinearAtlas(iChannel0,q,vec3(0),vec3(15),ivec3(15),4,
                                ivec3(2,1,2),ivec3(12))-.5;
}
float lobe(vec3 p, vec3 center,float size){return size-length(p-center);}
float smoke(vec3 p,bool detail){
    float y=p.y;
    p.x-=.32*smoothstep(.08,.83,y);
    p.x+=.023*sin(6.0*y-clockAngle);
    p.y-=.015*sin(8.0*y-clockAngle+.5);
    float shape=max(lobe(p,vec3(.0,.72,.0),.336),
                    lobe(p,vec3(.152,.9,-.04),.235));
    shape=max(shape,lobe(p,vec3(-.225,.85,.04),.198));
    shape=max(shape,lobe(p,vec3(.373,.77,.08),.181));
    shape=max(shape,lobe(p,vec3(-.155,.58,.14),.17));
    shape=max(shape,lobe(p,vec3(.115,.48,.045),.211));
    shape=max(shape,lobe(p,vec3(.025,.255,.0),.165));
    shape=max(shape,.11-length(vec2(length(p.xz),max(0.,abs(p.y-.09)-.08))));
    shape=max(shape,lobe(p,vec3(.086,.86,.22),.169));
    shape=max(shape,lobe(p,vec3(-.181,.691,.205),.147));
    shape=max(shape,lobe(p,vec3(.294,.642,.172),.138));
    if(shape<-.32)return 0.;
    vec3 q=vec3(p.x*.84+.22*y,p.y,p.z)*9.6+vec3(7.,1.,7.);
    q.x+=.48*sin(q.y*.75-clockAngle+q.z*.4);
    q.y-=.45*sin(q.x+clockAngle);
    float scale=.52+.48*smoothstep(.0,.63,y);
    float n=.245*lattice(q);
    q=q*2.0-vec3(7.,12.*phase,7.);
    q.xz=7.+.78*(q.xz-7.);
    n+=.149*lattice(q);
    if(detail){
        // Fine eddies follow periodic displacement, independent of the wrapped row index.
        q.y+=12.*phase-.84*sin(8.*y-clockAngle+q.x*.25);
        q.yz=mat2(.6,.8,-.8,.6)*q.yz;
        q.xz=mat2(.8,.6,-.6,.8)*q.xz;
        n+=.086*(valueNoise(q*1.97)-.5)+.047*(valueNoise(q*4.12)-.5)
          +.023*(valueNoise(q*8.3)-.5);
    }
    return smoothstep(-.028,.067,shape+scale*n);
}
vec3 plume(vec2 u,vec3 bg,float seed){
    if(u.y<-.1||abs(u.x-.39*u.y)>.83)return bg;
    // Front-to-back extinction and four progressively wider light-path intervals.
    float tr=1.;
    vec3 c=vec3(0);
    float ds=1.15/float(STEPS);
    for(int i=0;i<STEPS;i++){
        vec3 p=vec3(u,.59-(float(i)+seed)*ds);
        float den=smoke(p,true);
        if(den<.001)continue;
        float shade=.04*smoke(p+.035*SUN,true)+.08*smoke(p+.093*SUN,true)
                   +.14*smoke(p+.196*SUN,false)+.21*smoke(p+.365*SUN,false);
        float sky=exp(-3.7*max(0.,.97-p.y)-den);
        vec3 light=vec3(.029,.048,.079)*(.24+sky)
                  +vec3(.56,.298,.162)*exp(-29.*shade-1.4*den);
        float d=length(p*vec3(1.35,1.,1.3)-vec3(.0,.13,0.));
        light+=vec3(24.,2.07,.065)*blast*exp(-6.6*d-1.85*den);
        float alpha=1.-exp(-ds*35.*den);
        c+=alpha*tr*light;
        tr*=1.-alpha;
        if(tr<.003)break;
    }
    return c+tr*bg;
}
vec3 skyPlate(vec2 uv){
    vec2 v=uv-vec2(-1.62,-.035);
    float dist=length(v);
    float haze=exp(-2.15*max(0.,uv.y+.23));
    vec3 sky=mix(vec3(.002,.009,.029),vec3(.19,.12,.13),haze);
    sky+=vec3(.96,.28,.092)*exp(-1.86*dist);
    vec2 s=uv*vec2(2.1,9.)+vec2(.035*sin(clockAngle),0.);
    float clouds=fbm(s+fbm(s*.5,4),7);
    sky=mix(sky,vec3(.006,.014,.032)+sky*.29,smoothstep(-.13,.45,clouds)*.92);
    sky+=vec3(1.1,.38,.11)*exp(-5.*dist);
    for(int i=0;i<5;i++){
        float k=float(i);
        float h=-.075-.104*k+.29*fbm(vec2(1.7*uv.x,k+2.),8);
        vec3 layer=vec3(.035,.049,.083)*exp(-.46*k)+sky*.33*exp(-.65*k-5.*max(0.,h-uv.y));
        layer+=vec3(.035,.034,.044)*exp(-6.*abs(uv.y+.33+.06*k));
        float ridge=abs(fbm(vec2(uv.x*16.+uv.y*5.+fbm(uv*8.,4),uv.y*7.+k*11.),6));
        layer*=1.+(ridge-.2)*.56*smoothstep(0.,.14,h-uv.y);
        sky=mix(sky,layer,smoothstep(-.004,.004,h-uv.y));
    }
    return sky;
}
// Rise and fall under constant acceleration. Integrate a short shutter along velocity.
vec3 rain(vec2 u){
    vec3 c=vec3(0);
    if(abs(u.x)>1.15||u.y<-.56||u.y>.94)return c;
    for(int i=0;i<865;i++){
        vec3 h=hash33(vec3(i,17,3));
        float t=fract(phase+h.x);
        float vel=1.15+3.3*pow(h.y,3.);
        float vx=2.9*(h.z-.5)*(1.3-.55*h.y);
        vec2 pos=vec2(vx,vel-5.65*t)*t;
        vec2 d=u-pos;
        if(abs(d.x)>.065||abs(d.y)>.12)continue;
        vec2 trail=.009*vec2(vx,vel-11.3*t);
        float f=clamp(dot(d,trail)/max(.000001,dot(trail,trail)),-1.,0.);
        float r=length(d-trail*f);
        float size=.00175+.0024*pow(hash12(vec2(i,3)),5.);
        float footprint=1.16/iResolution.y;
        float filtered=sqrt(size*size+footprint*footprint);
        float heat=smoothstep(0.,.012,t)*exp(-3.1*t)*(1.-smoothstep(.84,.98,t));
        c+=vec3(10.,.48+1.84*heat,.035)*heat*
           ((size/filtered)*exp(-r*r/(filtered*filtered))+.16*exp(-r*96.));
    }
    return c;
}
// Three diverging channels cut into the talus.
float channel(vec2 p){
    float z=p.y;
    float a=p.x+.59*z+.066*sin(z*7.)+.035;
    float b=p.x-.85*z-.049*sin(z*14.)-.037;
    float d=p.x-.04*z+.105*sin(z*5.)+.07;
    return min(abs(a),min(abs(b)*1.6,abs(d)*2.4+.014));
}
float cone(vec2 p){
    float r=length(p);
    vec2 a=p/(.12+r);
    float folds=fbm(a*10.+p*1.7,5);
    return -.021*exp(-45.*channel(p))-.392*max(0.,r-.105)+.125*folds*smoothstep(0.,.55,r)+
            .068*fbm(p*8.,6)-.068*(1.-smoothstep(.05,.136,r));
}
vec3 ground(vec2 u,vec3 bg){
    if(u.y>.11)return bg;
    float z=max(.36,-u.y*3.85+.42);
    float b=z;
    vec2 p=vec2(u.x,z);
    bool hit=false;
    for(int i=0;i<155;i++){
        p.y=z;
        float gap=u.y+.062*z-cone(p);
        if(gap<0.){hit=true;break;}
        b=z;
        z-=max(.005,gap*.42);
        if(z<-.32)break;
    }
    if(!hit)return bg;

    for(int j=0;j<5;j++){
        float m=.5*(z+b);
        if(cone(vec2(u.x,m))>u.y+.062*m)z=m;else b=m;
    }
    p.y=z;
    vec2 e=vec2(.003,0);
    vec3 n=normalize(vec3(cone(p-e)-cone(p+e),.006,cone(p-e.yx)-cone(p+e.yx)));
    float r=length(p);
    float grain=fbm(p*84.,4);
    // Horizon toward the setting sun, with a finite penumbra.
    float visibility=1.;
    for(int j=1;j<=9;j++){
        float t=.007*float(j*j);
        float clearance=u.y+.062*z+SUN.y*t-cone(p+t*SUN.xz);
        visibility=min(visibility,smoothstep(-.016,.16,clearance/t));
    }
    float sun=visibility*max(0.,dot(n,SUN))*smoothstep(-.05,.42,-p.x);
    vec3 rock=(vec3(.012,.019,.034)*(.45+n.y)+vec3(.14,.072,.041)*sun)*(.44+grain*.55);
    float heat=exp(-5.*max(0.,r-.13))*max(.08,dot(n,normalize(vec3(-p.x,.28+r*.37,-p.y))));
    rock+=vec3(1.3,.103,.013)*heat*blast*(.6+grain);
    float meander=fbm(p*vec2(9.,13.),5);
    float flow=channel(p+vec2(.076*meander+.009*grain,0.));
    float width=.038+.013*sin(z*17.+1.3)-.022*r;
    float hot=width-flow+.016*grain;
    float route=smoothstep(.045,.145,z)*(1.-smoothstep(.66,1.64,r));
    float crust=fbm(vec2(p.x*36.,z*40.-phase*4.),4);
    float crust2=fbm(vec2(p.x*36.,z*40.-(phase-1.)*4.),4);
    crust=mix(crust,crust2,smoothstep(.0,1.,phase));
    float melt=smoothstep(-.005,.005,hot)*smoothstep(-.23,.17,crust+grain*.48);
    rock+=route*vec3(1.,.092,.008)*(exp(-32.*flow)*.65+12.*melt);
    rock+=route*vec3(3.,.84,.034)*melt*smoothstep(.0,.28,crust);
    return max(rock,vec3(0));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    phase=fract(iTime/3.);
    clockAngle=phase*6.2831853;
    blast=1.+.29*sin(clockAngle)+.12*sin(3.*clockAngle+.7);
    vec2 u=(uv-VENT)*1.16;
    vec3 c=plume(u,skyPlate(uv),hash12(fragCoord));
    c+=vec3(2.05,.134,.01)*blast*exp(-6.*length(u*vec2(1.,.82)));
    c+=rain(u);
    c=ground(u,c);
    c+=vec3(1.95,.136,.009)*blast*exp(-11.*length(u));
    c*=1.-.105*dot(uv,uv);
    fragColor=vec4(linearToSrgb(tonemapAgX(max(vec3(0),c)))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
