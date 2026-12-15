#version 300 es
// float opUnion(float a, float b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-123-opUnion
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
// Last train | oxblood calfskin, blue twill, antique brass
// @render time=0.86
#define DEBUG_MODE 0
#define SAMPLES 3

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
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
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

// ---- shader-skills library: operators ----
// Union of two shapes.
float opUnion(float a, float b) { return min(a, b); }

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
const float pitch=.56;
float slide, swing, lift;
float spread(float x){
    float t=max(0.,x-slide+.66);
    return .36*t*t/(1.+t);
}
float foldX(float x,float period){
    return x-period*floor(x/period+.5);
}
float press(float contour,float z,float height,float edge){
    vec2 d=vec2(contour,abs(z)-height)+edge;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-edge;
}
float tooth(vec3 p,float side){
    p.y=side*p.y-spread(p.x);
    p.x=foldX(p.x-.25*pitch*side,pitch);
    float crimp=sdBox(p.xy-vec2(0,.462),vec2(.158,.146))-.073;
    float head=sdBox(p.xy-vec2(0,-.094),vec2(.059,.054))-.072;
    float neck=sdBox(p.xy-vec2(0,.148),vec2(.074,.13))-.034;
    float outline=opUnion(crimp,opUnion(head,neck));
    float d=press(outline,p.z-.126,.147,.037);
    // Slightly crowned die stamping and a shallow punch at the root
    d+=.012*pow(min(abs(p.x)*4.,1.),2.);
    return max(d,.099-length(p-vec3(0,.466,.352)));
}
vec3 localTab(vec3 q){
    // Keep the rounded crossbar tangent to the bridge ceiling at z=.746.
    q.z-=.746-.036-.038*cos(lift)-.113*sin(lift);
    q.xy=rot2(-swing)*q.xy;
    q.xz=rot2(lift)*q.xz;
    q.x+=1.16;
    return q;
}
float pullProfile(vec2 r){
    float w=.312+.205*smoothstep(.18,1.12,-r.x);
    float outer=sdBox(r,vec2(1.105,w-.175))-.175;
    float hole=sdBox(r-vec2(.64,0),vec2(.265,.134))-.106;
    float grip=sdBox(r-vec2(-.818,0),vec2(.106,.157))-.122;
    return max(outer,-opUnion(hole,grip));
}
float deck(vec2 q){
    float w=.713+.29*smoothstep(-.56,.96,q.x);
    return sdBox(q,vec2(.79,w-.273))-.273;
}
float metal(vec3 p){
    float chain=opUnion(tooth(p,1.),tooth(p,-1.));
    vec3 q=p-vec3(slide,0,0);

    float edge=deck(q.xy);
    float plate=press(edge,q.z-.377,.083,.044);
    float rim=press(abs(edge+.071)-.059,q.z-.452,.058,.036);
    float arch=sdRoundBox(q-vec3(.034,0,.65),vec3(.496,.153,.231),.122);
    arch=max(arch,-(sdBox(q.xz-vec2(0,.54),vec2(.199,.124))-.082));
    vec3 r=localTab(q);
    float tab=press(pullProfile(r.xy),r.z,.074,.036);
    // Three chased chevrons cut with a round graver.
    vec2 mark=vec2(r.x,abs(r.y));
    float cut=sdSegment(mark,vec2(-.43,0),vec2(-.323,.203));
    cut=min(cut,sdSegment(mark,vec2(-.304,0),vec2(-.217,.166)));
    cut=min(cut,sdSegment(mark,vec2(-.178,0),vec2(-.111,.129)));
    tab=max(tab,.026-length(vec2(cut,r.z-.086)));
    return opUnion(chain,opUnion(opUnion(plate,rim),opUnion(arch,tab)));
}
vec2 map(vec3 p){
    float d=metal(p);
    float y=abs(p.y)-spread(p.x);
    float tape=max(p.z,.45-y);
    float cord=length(vec2(y-.64,p.z))-.163;
    float hide=sdRoundBox(vec3(0,y-5.32,p.z+.14),vec3(2,4,.43),.145);
    float dy=y-1.69;
    hide+=.035*exp(-68.*dy*dy);
    float sx=foldX(p.x+.23*sign(p.y),.525);
    vec3 s=vec3(sx,dy-.034*sx,p.z-.26+1.0*sx*sx);
    s.x-=clamp(s.x,-.249,.249);
    float stitch=length(s)-.042;
    vec2 m=vec2(d,1);
    if(tape<m.x)m=vec2(tape,2);
    if(cord<m.x)m=vec2(cord,3);
    if(hide<m.x)m=vec2(hide,4);
    if(p.z+.36<m.x)m=vec2(p.z+.36,5);
    if(stitch<m.x)m=vec2(stitch,6);
    return m;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.002,0);
    return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x)+vec3(0,0,.0000001));
}
float shadowAt(vec3 p,vec3 L){
    float s=1.,t=.012;
    for(int i=0;i<26;i++){
        float d=map(p+t*L).x;
        s=min(s,3.*d/t);
        t+=max(.008,d*.78);
        if(s<.01||p.z+t*L.z>1.)break;
    }
    return clamp(s,0.,1.);
}
vec3 photograph(vec2 uv){
    vec3 v=normalize(vec3(.19,-.56,1));
    vec3 p=vec3(rot2(-.24)*uv*2.66,0)+v*2.;
    vec2 h;
    for(int i=0;i<96;i++){
        h=map(p);
        if(h.x<.0008)break;
        p-=v*h.x*.69;
    }
    vec3 n=normalAt(p);
    vec3 L=normalize(vec3(-.55,.83,.78));
    float sh=shadowAt(p+n*.004,L);
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.032*float(i*i);
        ao*=.67+.33*clamp(map(p+n*t).x/t,0.,1.);
    }
    float y=abs(p.y)-spread(p.x);
    vec2 st=vec2(p.x,y);
    vec3 col;
    if(h.y==1.){
        vec3 q=p-vec3(slide,0,0);
        vec3 r=localTab(q);
        bool handle=p.z>.528&&q.x<-.47;
        vec2 u=handle?r.xy:(p.z>.29?q.xy:st);
        float oxide=.48+.61*fbm(u*9.,3);
        vec3 brush=valueNoiseD(u*vec2(3.,96.));
        vec3 dent=valueNoiseD(u*24.);
        float pits=smoothstep(.8,.96,valueNoise(u*58.));
        float rub=smoothstep(.08,.7,1.-n.z);
        float patina=clamp((oxide-.52)*1.7+.51*(1.-ao)+.42*pits-.35*rub,0.,.86);
        vec3 tint=mix(vec3(.98,.62,.294),vec3(.32,.113,.032),patina);
        n=normalize(n+vec3(.012*brush.y,.023*brush.z,0)+vec3(dent.yz,0)*(.011+.033*patina));
        vec3 R=reflect(-v,n);
        float F=pow(1.-clamp(dot(n,v),0.,1.),4.);
        // Reflect two long windows, a black flag and a warm bounce card.
        float stripe=R.y-.47*R.x+.109*p.x-.21*p.y;
        float windowLight=smoothstep(.28,.65,stripe)*(1.-smoothstep(.69,.78,stripe));
        float narrow=1.-smoothstep(.023,.085,abs(stripe-.93));
        float sky=smoothstep(.22,.89,-R.x);
        float kick=smoothstep(.33,.79,-R.y);
        vec3 env=vec3(.136,.093,.068)+vec3(.59,.73,1.)*(sky*2.1+kick*.77);
        env+=vec3(1.,.91,.73)*(.55*max(R.x,0.)+sh*(windowLight*3.4+narrow*4.6));
        env+=vec3(6.,5.,4.)*sh*pow(max(dot(R,L),0.),36.);
        col=mix(tint,vec3(1),F)*env*ao*ao*(.87+.23*brush.x);
    }else{
        vec3 dye=vec3(.044,.079,.105);
        vec2 bump=vec2(0);
        float sheen=.045;
        if(h.y==4.){
            vec2 u=st+valueNoiseD(st*4.).yz*.009;
            vec3 pebble=valueNoiseD(u*18.);
            vec3 pore=valueNoiseD(u*53.);
            float cracks=1.-smoothstep(.01,.105,abs(pebble.x-.49));
            float hole=length(vec2(foldX(p.x+.23*sign(p.y)+.2625,.525),y-1.69));
            dye=vec3(.163,.027,.014)*(.91+.58*fbm(st*3.,4))*(1.-.37*cracks)*smoothstep(.001,.068,hole);
            bump=.093*pebble.yz+.069*pore.yz;
            sheen=.073;
        }else if(h.y==6.){
            dye=vec3(.68,.377,.148);
            bump=.155*vec2(1.,-.52)*sin(223.*p.x-111.*y);
        }else{
            if(h.y==5.)dye=vec3(.018,.157,.156)*(.88+.45*sin(11.*p.y+2.*sin(p.x*3.)));
            float warp=sin(137.*st.x+1.8*sin(69.*st.y));
            float weft=sin(119.*st.y+1.6*sin(68.5*st.x));
            bump=vec2(warp,weft)*.19;
            dye*=.91+.21*warp+.24*weft;
        }
        n=normalize(n+vec3(bump.x,bump.y*sign(p.y),0.));
        float spec=pow(max(dot(reflect(-v,n),L),0.),10.);
        col=dye*(vec3(.34,.4,.54)*ao+sh*max(dot(n,L),0.)*1.58);
        col+=vec3(.79,.91,1.)*spec*sheen*sh;
        col*=ao;
    }
    if(DEBUG_MODE==2)return n*.5+.5;
    return tonemapAgXPunchy(col*max(.2,1.36-.29*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=6.2831853*fract(iTime/3.);
    slide=.59-1.09*cos(phase);
    swing=.105*sin(phase-.44);
    lift=.115+.084*sin(phase)*sin(phase);
    vec3 c=vec3(0);
    for(int j=0;j<SAMPLES;j++)
    for(int i=0;i<SAMPLES;i++){
        vec2 offset=(vec2(i,j)+.5)/float(SAMPLES)-.5;
        c+=photograph((2.*(fragCoord+offset)-iResolution.xy)/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(c/float(SAMPLES*SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
