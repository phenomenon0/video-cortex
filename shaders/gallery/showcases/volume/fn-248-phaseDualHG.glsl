#version 300 es
// float phaseDualHG(float mu, float gF, float gB, float w) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-248-phaseDualHG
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


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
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
// Interleaved gradient noise: cheap per-pixel noise whose 3x3 neighborhoods are nearly stratified. Not a hash. pixel must be integer pixel coordinates (floor(fragCoord)). The frame overload animates it for accumulation and TAA.
float interleavedGradientNoise(vec2 pixel) {
    return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}
float interleavedGradientNoise(vec2 pixel, int frame) {
    return interleavedGradientNoise(pixel + 5.588238 * float(frame % 64));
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
// Henyey-Greenstein phase function. g in (-1, 1): > 0 forward (silver linings), < 0 backward.
float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}
// Two-lobe Henyey-Greenstein: a forward lobe gF and a backward lobe gB, mixed by w (weight of the forward lobe). Keeps the silver lining while clouds lit from behind the camera still show detail.
float phaseDualHG(float mu, float gF, float gB, float w) {
    return mix(phaseHG(mu, gB), phaseHG(mu, gF), w);
}

// ---- shader ----
// Cinder weather • telephoto across a caldera
// @render time=0.35
const float WEIGHT=0.68, GF=0.72, GB=-0.48;
const vec3 FIRE=vec3(1.0,0.094,0.004);
const float VENT=-0.39;
float cycle, pulse;

// Rotated lattices in world space keep eddies round in the sheared column.
float turbulence(vec3 q,int oct){
    float a=0.5,n=0.0;
    for(int i=0;i<7;i++){
        if(i>=oct) break;
        n+=a*(valueNoise(q)-0.5);
        q=mat3(0.0,0.8,0.6,-0.8,0.36,-0.48,-0.6,-0.48,0.64)*q*2.09+5.1;
        a*=0.56;
    }
    return n;
}
float ash(vec3 p,int oct){
    float h=p.y;
    if(h<0.0||h>1.41)return 0.0;
    float s=smoothstep(0.22,1.1,h);
    float x=p.x-VENT;
    float d=length(vec3(x-0.44*h*h,p.z,1.6*max(h-0.77,0.0)))-0.14-0.28*s;
    d=min(d,length(vec3((x-0.86)*0.78,h-0.87,p.z-0.08))-0.325);
    d=min(d,length(vec3(x-0.19,h-0.71,p.z-0.24))-0.27);
    if(d>0.31)return 0.0;
    float a=cycle-6.0*h;
    vec3 q=p*5.8+vec3(13.8,1.2,4.8);
    q+=vec3(0.15*sin(a),0.26*cos(a),0.18*sin(a+1.0));
    q+=0.63*vec3(valueNoise(q.yzx),valueNoise(q.zxy+5.0),valueNoise(q+2.1));
    d+=(0.46+0.33*s)*turbulence(q,oct);
    return 27.0*smoothstep(-0.055,0.115,-d)*(1.0-smoothstep(1.3,1.41,h));
}
vec3 distanceView(vec2 p){
    vec2 delta=p-vec2(0.96,0.36);
    float r=length(delta);
    float cirrus=fbm(p*vec2(2.2,12.0)+0.22*fbm(p*3.0,4),7);
    float y=p.y+0.32*cirrus;
    vec3 c=mix(vec3(0.42,0.153,0.058),vec3(0.007,0.024,0.059),smoothstep(0.08,1.32,y));
    c+=vec3(1.0,0.39,0.125)*(0.28/(0.068+6.0*r*r)+0.036/(0.005+r*r)+15.0*(1.0-smoothstep(0.058,0.063,r)))*exp(0.9*cirrus);
    for(int i=0;i<6;i++){
        float k=float(i);
        float h=0.18-0.083*k+0.29*fbm(vec2(p.x*(1.83-0.17*k),5.1*k),8,2.07,0.54)+0.08*abs(p.x);
        float valley=fbm(p*vec2(3.5,14.0)+vec2(k,2.8),6);
        float fog=exp(-0.66*k+3.7*(h-p.y)+0.31*valley);
        vec3 ridge=vec3(0.083,0.086,0.13)+vec3(0.43,0.155,0.046)*exp(-1.65*r);
        ridge*=fog*(0.69+0.15*fbm(p*vec2(23,19)+k,5));
        c=mix(c,ridge,smoothstep(-0.007,0.007,h-p.y));
    }
    return c;
}
// Radially eroded cone, seen a little above the rim.
vec2 terrain(vec2 p){
    float r=length(p);
    float a=atan(p.x,max(0.0001,p.y));
    float warp=fbm(p*6.0,4);
    float u=a+0.054*warp;
    float flute=fbm(vec2(11.0*u,2.2*r),4);
    float rock=fbm(p*35.0,3);
    float h=0.12-0.51*r+0.058*warp+0.083*flute*min(r,1.0)+0.009*rock;
    h-=0.085*(1.0-smoothstep(0.12,0.19,r));
    float path=abs(u-0.48-0.11*sin(r*9.0)-0.14*warp);
    path=min(path,abs(u+0.97+0.17*sin(5.0*r)+0.18*warp)+0.027*r);
    h-=0.012*exp(-42.0*path*r);
    return vec2(h,path*r+0.006*rock);
}
vec3 cone(vec2 p,vec3 sky){
    if(p.y>0.115||abs(p.x)>1.67)return sky;
    float z=1.54;
    for(int i=0;i<185;i++){
        vec2 pos=vec2(p.x,z);
        vec2 t=terrain(pos);
        float gap=p.y+0.105*z-t.x;
        if(gap<0.0){
            // Refine the first crossing, then filter the normal over a rock facet.
            float dz=0.002;
            for(int j=0;j<4;j++){
                pos.y+=dz;
                t=terrain(pos);
                dz=abs(dz)*0.5*sign(t.x-p.y-0.105*pos.y);
            }
            vec2 e=vec2(0.005,0);
            vec3 n=normalize(vec3(terrain(pos-e).x-terrain(pos+e).x,2.0*e.x,terrain(pos-e.yx).x-terrain(pos+e.yx).x));
            float r=length(pos);
            float key=max(dot(n,normalize(vec3(1,0.45,-0.9))),0.0);
            float shade=1.0;
            for(int j=1;j<=7;j++){
                float stepLen=0.006*float(j*j);
                float slope=(terrain(pos+vec2(1,-0.9)*stepLen).x-t.x)/stepLen;
                shade=min(shade,1.0-smoothstep(0.19,0.73,slope));
            }
            key*=0.08+0.92*shade;
            float heat=exp(-65.0*max(t.y,0.0))*exp(-2.0*r);
            // Crossfade two downhill translations where each wrapping copy is dark.
            float f=cycle/TAU;
            float g=fract(f+0.5);
            vec2 uvFlow=vec2(t.y*122.0,r*63.0);
            float flow=mix(fbm(uvFlow-vec2(0,3.0*g),4),fbm(uvFlow-vec2(0,3.0*f),4),
                           0.5-0.5*cos(cycle));
            vec3 c=vec3(0.006,0.011,0.019)*(0.24+0.74*n.y)+vec3(0.115,0.055,0.027)*key;
            c+=FIRE*(heat*(1.2+18.0*max(flow+0.06,0.0))+pulse*exp(-12.0*r)*(0.9+n.y));
            return c;
        }
        z-=clamp(gap*0.56,0.004,0.08);
        if(z< -0.24)break;
    }
    return sky;
}
// Finite exposure along the instantaneous tangent of each ballistic arc.
float ejecta(vec2 p){
    if(abs(p.x)>0.68||p.y>0.53||p.y<0.01)return 0.0;
    float energy=0.0;
    float px=2.0/iResolution.y;
    for(int i=0;i<165;i++){
        vec3 seed=hash33(vec3(float(i),17.0,31.0));
        float age=fract(cycle/TAU+seed.z);
        float height=(0.045+0.36*seed.y*seed.y)*(1.0-0.23*sin(TAU*seed.z));
        float span=(seed.x-0.5)*1.23;
        vec2 v=vec2(span,4.0*height*(1.0-2.0*age));
        vec2 d=p-vec2(span*age,0.028+4.0*height*age*(1.0-age));
        d-=v*clamp(dot(v,d)/max(dot(v,v),0.001),-0.006,0.006);
        float radius=0.0011+0.0017*seed.y*abs(2.0*seed.x-1.0);
        float rr=radius*radius+0.28*px*px;
        energy+=exp(-dot(d,d)/rr)*(radius*radius/rr)*smoothstep(0.0,0.09,age)
            *(1.0-smoothstep(0.51,0.98,age))*exp(-2.0*age);
    }
    return energy*smoothstep(0.01,0.06,p.y);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    cycle=TAU*fract(iTime/3.0);
    pulse=1.0+0.32*sin(cycle)+0.14*cos(cycle*3.0);
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec2 p=uv+vec2(0,0.49);
    // Camera looks down -Z. mu is the view ray dotted with the direction to light.
    vec3 sun=normalize(vec3(0.5,0.23,-1.0));
    vec3 fill=normalize(vec3(-0.65,0.55,1.0));
    vec3 sky=distanceView(p);
    vec3 c=vec3(0);
    float tr=1.0;
    float jitter=0.5+0.23*(interleavedGradientNoise(fragCoord)-0.5);
    for(int i=0;i<180;i++){
        vec3 q=vec3(p,0.85-(float(i)+jitter)*0.009);
        float rho=ash(q,7);
        if(rho<=0.0)continue;
        float a=0.0,b=0.0;
        float t=0.012;
        for(int j=0;j<8;j++){
            float dt=0.022+0.018*float(j);
            a+=ash(q+t*sun,5)*dt;
            b+=ash(q+t*fill,5)*dt;
            t+=dt+0.009;
        }
        vec3 v=q-vec3(VENT,0.052,-0.055);
        vec3 light=vec3(5.7,2.3,0.88)*phaseDualHG(-sun.z,GF,GB,WEIGHT)*exp(-a*0.83);
        light+=vec3(0.61,1.05,1.8)*phaseDualHG(-fill.z,GF,GB,WEIGHT)*exp(-b);
        light+=FIRE*phaseDualHG(v.z/max(length(v),0.001),GF,GB,WEIGHT)*pulse*3.6*exp(-5.0*length(v))/(0.009+dot(v,v));
        float alpha=1.0-exp(-rho*0.009);
        c+=tr*alpha*(light+vec3(0.006,0.008,0.014));
        tr*=1.0-alpha;
        if(tr<0.003)break;
    }
    c+=sky*tr;
    vec2 local=p-vec2(VENT,0.0);
    c+=vec3(15.0,2.35,0.17)*ejecta(local)*(0.56+0.44*tr);
    c=cone(local,c);
    c+=FIRE*pulse*0.8*exp(-12.0*length(local*vec2(0.75,1.0)));
    fragColor=vec4(linearToSrgb(tonemapAgX(c)),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
