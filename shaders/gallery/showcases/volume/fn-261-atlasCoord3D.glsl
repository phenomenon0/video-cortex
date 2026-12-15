#version 300 es
// ivec2 atlasCoord3D(ivec3 idx, ivec3 dims, int slicesPerRow) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-261-atlasCoord3D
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
// Midnight crossing
// @render time=1.2
#define DEBUG_MODE 0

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
// Map a 3D lattice index idx in [0, dims - 1] to a 2D texture coordinate packed with slicesPerRow z-slices per row.
ivec2 atlasCoord3D(ivec3 idx, ivec3 dims, int slicesPerRow) {
    ivec3 c = clamp(idx, ivec3(0), dims - 1);
    int sx = c.z % slicesPerRow;
    int sy = c.z / slicesPerRow;
    return ivec2(sx * dims.x + c.x, sy * dims.y + c.y);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const int STEPS = 256;  // line-of-sight integration
const int AA = 3;       // samples along each pixel axis
const float INTENSITY = 1.25;
const float SHORE = 0.97;
float phase;
// Virtual R32F texture: each integer address stores one stable PCG sample.
float voxel(ivec3 idx){
    ivec2 texel=atlasCoord3D(idx,ivec3(512,32,64),8);
    return hash12(vec2(texel));
}
float planeNoise(ivec3 i,vec2 f){
    return mix(mix(voxel(i),voxel(i+ivec3(1,0,0)),f.x),
               mix(voxel(i+ivec3(0,1,0)),voxel(i+ivec3(1,1,0)),f.x),f.y);
}
float plasma(vec3 p){
    ivec3 i=ivec3(floor(p));
    vec3 f=smoothstep(vec3(0),vec3(1),fract(p));
    return mix(planeNoise(i,f.xy),planeNoise(i+ivec3(0,0,1),f.xy),f.z);
}
vec3 curtain(vec2 p){
    vec3 light=vec3(0);
    for(int j=0;j<STEPS;j++){
        float z=0.65+2.8*float(j)/float(STEPS);
        float h=p.y*z-0.88;
        if(h< -0.12) continue;
        float x=p.x*z+0.135*h;
        float bend=phase+2.0*x;
        float fold=1.83+0.57*sin(1.8*x+0.34*sin(bend))+0.28*sin(4.6*x+0.44*cos(bend));
        fold+=0.088*sin(10.0*x+0.72*sin(bend)+z*2.2)+0.029*cos(24.0*x+cos(bend));
        float d=z-fold;
        if(abs(d)>0.84)continue;
        float n=plasma(vec3(256.0+x*27.0+1.5*sin(bend),10.0+h*1.7,18.0+z*5.0+cos(phase)));
        float arc=exp(-151.0*d*d)+0.24*exp(-210.0*(d-0.32)*(d-0.32));
        float a=arc*smoothstep(-0.038,0.047,h)*exp(-2.85*h)*n*n;
        a+=0.024*exp(-11.0*d*d-1.8*h)*smoothstep(-0.12,0.08,h);
        light+=a*mix(vec3(0.045,1.0,0.54),vec3(0.42,0.18,0.52),smoothstep(0.18,0.97,h));
    }
    return light*INTENSITY*42.0/float(STEPS);
}
// Orthographic projection of the far shore. z increases inland.
float summit(vec2 p,vec2 anchor,float height,vec2 grade){
    return height-length((p-anchor)*grade);
}
float massif(vec2 p){
    float m=summit(p,vec2(-1.07,0.82),0.675,vec2(0.81,0.76));
    m=max(m,summit(p,vec2(-0.78,0.97),0.48,vec2(1.4,0.63)));
    m=max(m,summit(p,vec2(-1.69,0.51),0.41,vec2(0.7,0.95)));
    m=max(m,summit(p,vec2(1.52,0.94),0.435,vec2(0.65,0.7)));
    m=max(m,summit(p,vec2(0.93,1.04),0.309,vec2(0.85,0.56)));
    m=max(m,summit(p,vec2(0.48,1.14),0.26,vec2(0.76,0.62)));
    m=max(m,summit(p,vec2(-0.21,1.28),0.23,vec2(0.47,0.58)));
    vec2 q=p*vec2(5.0,3.3)+17.2;
    float amp=0.17;
    for(int j=0;j<7;j++){
        m+=amp*(0.21-abs(valueNoise(q)-0.5));
        q=mat2(1.89,0.81,-0.81,1.89)*q+5.73;
        amp*=0.47;
    }
    return m;
}
vec3 rock(vec2 p,float y){
    vec2 e=vec2(0.002,0);
    vec3 n=normalize(vec3(massif(p-e.xy)-massif(p+e.xy),0.004,massif(p-e.yx)-massif(p+e.yx)));
    vec3 sun=normalize(vec3(0.85,0.46,-0.39));
    float shade=1.0;
    float t=0.009;
    for(int j=0;j<10;j++){
        shade=min(shade,smoothstep(-0.07,0.1,(y+t*sun.y-massif(p+t*sun.xz))/t));
        t*=1.58;
    }
    float snow=smoothstep(0.47,0.77,n.y+0.2*fbm(p*91.0,3)+0.45*y)*smoothstep(0.03,0.26,y);
    vec3 diffuse=vec3(0.021,0.055,0.105)*(0.24+n.y)+vec3(0.27,0.40,0.52)*max(0.0,dot(n,sun))*shade;
    vec3 haze=vec3(0.09,0.16,0.205);
    return mix(diffuse*(0.067+snow),haze,0.67*smoothstep(0.24,1.5,p.y)*exp(-2.6*y));
}
vec3 heavens(vec2 p){
    vec3 c=vec3(0.003,0.008,0.024)+vec3(0.34,0.31,0.33)*exp(-6.0*p.y);
    float cloud=fbm(p*vec2(2.3,4.7),7);
    c+=vec3(0.016,0.023,0.038)*exp(-5.0*abs(p.x+p.y*0.85-1.56+0.26*cloud))*(1.0+cloud);
    for(int j=0;j<2;j++){
        float sc=j==0?36.0:12.0;
        vec2 s=p*sc;
        vec2 delta=(fract(s)-0.5-0.78*(hash22(s)-0.5))/sc;
        float r=dot(delta,delta);
        float bright=pow(hash12(s+54.0),13.0);
        c+=vec3(0.83,0.93,1.0)*bright*(j==0?0.29*exp(-220000.0*r):1.9*exp(-100000.0*r)+0.032*exp(-5500.0*r));
    }
    return c+curtain(p);
}
vec3 landscape(vec2 p){
    vec3 c=vec3(0);
    float z=0.0;
    if(p.y<0.84){
        for(int j=0;j<94;j++){
            float gap=p.y-massif(vec2(p.x,z));
            if(gap<0.0006){c=rock(vec2(p.x,z),p.y);break;}
            z+=clamp(gap*0.42,0.001,0.064);
            if(z>1.5)break;
        }
    }
    if(c.b==0.0)c=heavens(p);
    return c;
}
// Offsets along shore, foundation heights and half widths.
const vec3 huts[8]=vec3[8](
    vec3(-0.352,0.011,0.014),vec3(-0.299,0.016,0.018),
    vec3(-0.172,0.019,0.022),vec3(-0.104,0.027,0.018),
    vec3(-0.032,0.018,0.031),vec3(0.047,0.013,0.023),
    vec3(0.215,0.020,0.022),vec3(0.275,0.014,0.016));
// A row of fishing huts sheltered by a low spit.
vec3 harbor(vec3 c,vec2 p){
    float x=p.x-SHORE;
    if(abs(x)>0.59||p.y>0.24)return c;
    float bank=(0.035+0.021*fbm(vec2(x*8.0,1),6))*(1.0-smoothstep(0.32,0.51,abs(x)));
    vec3 amber=vec3(1.0,0.36,0.075);
    if(p.y<bank)c=vec3(0.008,0.016,0.023)*(0.67+0.6*valueNoise(p*220.0))+vec3(0.04,0.062,0.084)*smoothstep(bank-0.012,bank,p.y);
    vec3 glow=vec3(0);
    for(int j=0;j<8;j++){
        vec2 r=hash22(vec2(j,11));
        vec2 d=vec2(x,p.y)-huts[j].xy;
        float w=huts[j].z;
        if(abs(d.x)<w&&d.y<=0.0)c*=0.34;
        if(j==4&&abs(d.x-0.013)<0.003&&d.y>0.04&&d.y<0.068)c=vec3(0.009);
        float roof=1.91*w-0.75*abs(d.x);
        if(d.y>0.0&&abs(d.x)<w&&d.y<roof)c=vec3(0.031,0.009,0.006)*(0.47+0.58*valueNoise(p*vec2(250,8)));
        if(abs(d.x)<w+0.004&&abs(d.y-roof)<0.004)c=d.x>0.0?vec3(0.135,0.19,0.23):vec3(0.024,0.055,0.086);
        d.y-=w*0.56;
        if(j==3||j==7)continue;
        float rad=dot(d,d);
        float window=length(vec2(abs(d.x)-w*0.51,d.y*0.73));
        glow+=amber*(0.45+0.8*r.y)*(5.0*exp(-80000.0*window*window)+0.24*exp(-5800.0*rad)+0.025*exp(-560.0*rad));
    }
    return c+glow;
}
vec3 exposure(vec2 uv){
    vec2 p=uv+vec2(0,0.285);
    bool wet=p.y<0.0;
    float depth=abs(p.y);
    float ripple=0.0;
    if(wet){
        vec2 q=vec2(p.x*5.0,45.0*log(1.0+2.0*depth));
        ripple=fbm(q+0.44*vec2(cos(phase),sin(phase)),3);
        ripple+=0.14*sin(q.y*2.6+phase+q.x+1.4*ripple);
        p.y=abs(depth+(0.046+0.20*depth)*ripple);
        p.x+=0.023*ripple;
    }
#if DEBUG_MODE == 5
    return curtain(p);
#else
    vec3 c=harbor(landscape(p),p);
    if(wet){
        c=c*vec3(0.37,0.53,0.56)+vec3(0.003,0.008,0.011)*(1.0+0.4*ripple);
        // Long specular tails from the brightest windows on tilted facets.
        for(int j=0;j<8;j++){
            if(j==3||j==7)continue;
            float dx=(p.x-SHORE-huts[j].x)/huts[j].z;
            c+=vec3(0.86,0.30,0.075)*exp(-0.95*dx*dx-11.0*depth)*smoothstep(0.12,0.59,-ripple);
        }
    }
    return tonemapAgXPunchy(c*1.56*exp(-0.19*dot(uv,uv)));
#endif
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.0);
    vec3 c=vec3(0);
    for(int y=0;y<AA;y++)for(int x=0;x<AA;x++){
        vec2 offset=(vec2(x,y)+0.5)/float(AA)-0.5;
        c+=exposure((2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
