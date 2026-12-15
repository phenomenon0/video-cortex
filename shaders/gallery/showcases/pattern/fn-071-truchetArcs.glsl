#version 300 es
// float truchetArcs(vec2 p, float w) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-071-truchetArcs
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
// The Linden Express
// @render time=0.29
// Dimensions in cells. Wheel centers follow the rail gauge.
#define DEBUG_MODE 0 // 1 track distance | 2 normals | 3 material IDs
#define SAMPLES 16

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

// ---- shader-skills library: pattern ----
// Truchet tiling of quarter-circle arcs, randomly flipped per cell. Returns signed distance to arcs of half-width w.
float truchetArcs(vec2 p, float w) {
    vec2 id = floor(p);
    vec2 f = fract(p) - 0.5;
    if (hash12(id) < 0.5) f.x = -f.x;
    vec2 q = f - 0.5 * sign(f.x + f.y + 1e-6);
    return abs(length(q) - 0.5) - w;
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

// ---- shader ----
const float aperture=.038;
const float gauge=.085;
const vec2 origin=vec2(3.);
const float quarter=1.570796327;
vec2 pos[3],dir[3];
float phase;
vec2 perpR(vec2 v){return vec2(-v.y,v.x);}
// The eight tangent arcs around lattice points (3,3) and (4,4).
vec2 route(float s){
    s=mod(s,8.);
    float a=s<1.?2.-s:s<4.?s-2.:s<5.?4.-s:s-4.;
    vec2 c=s<1.?vec2(1,0):s<4.?vec2(1):s<5.?vec2(0,1):vec2(0);
    return origin+c+.5*vec2(cos(a*quarter),sin(a*quarter));
}
void train(float t){
    phase=t*6.283185307;
    for(int i=0;i<3;i++){
        float s=8.*t-.69*float(i);
        // Chord between axles, so both wheelsets sit on the bends.
        vec2 front=route(s+.14),back=route(s-.14);
        pos[i]=.5*(front+back);
        dir[i]=normalize(front-back);
    }
}
float block(vec3 p,vec3 b,float r){
    vec3 d=abs(p)-b+r;
    return length(max(d,0.))+min(max(d.x,max(d.y,d.z)),0.)-r;
}
float drum(vec3 p,float r,float h){
    vec2 d=vec2(length(p.xy)-r,abs(p.z)-h);
    return min(max(d.x,d.y),0.)+length(max(d,0.));
}
void part(inout vec2 hit,float d,float id){
    if(d<hit.x)hit=vec2(d,id);
}
vec3 localCar(vec3 p,int i){
    vec2 v=p.xy-pos[i];
    return vec3(dot(v,dir[i]),dot(v,perpR(dir[i])),p.z);
}
vec2 scene(vec3 p){
    vec2 hit=vec2(p.z,1.);
    // Turned wooden firs in snow outside the right of way.
    vec2 tree=floor(p.xy+.5);
    float seed=hash12(tree+19.);
    vec2 v=p.xy-tree;
    float scale=.44+.65*hash12(tree+7.);
    if(all(equal(tree,vec2(4,3))))seed=0.;
    v+=.12*(hash22(tree+32.)-.5);
    float radius=length(v);
    if(seed>.33){
        if(radius<.29){
            float z=p.z/scale;
            float r=radius/scale;
            part(hit,scale*drum(vec3(v/scale,z-.09),.037,.09),2.);
            for(int j=0;j<3;j++){
                float y=z-.108-.103*float(j);
                float w=.19-.039*float(j);
                float d=(r-w+.76*y)*.79;
                part(hit,scale*(length(max(vec2(d,-y)+.009,0.))-.009),9.);
                part(hit,scale*(length(max(vec2(d-.009,.047-y)+.009,0.))-.009),10.);
            }
            part(hit,scale*(length(vec2(r,z-.48))-.032),11.);
            // Baubles follow the lathed edges. Fold around the local axis.
            float angle=atan(v.y,abs(v.x)<.000001?.000001:v.x)+seed*12.;
            float tier=clamp(floor((z-.065)/.103),0.,2.);
            float phi=mod(angle+1.1*tier,.785398)-.392699;
            vec2 bulb=r*vec2(cos(phi),sin(phi))-vec2(.176-.039*tier,0.);
            if(seed>.54)part(hit,scale*(length(vec3(bulb,z-.13-tier*.103))-.018),12.);
        }else hit.x=min(hit.x,radius-.218);
    }
    if(p.z<.19){
        float rail=truchetArcs(p.xy,gauge);
        float bank=.036*smoothstep(.046,.122,rail);
        part(hit,(p.z-bank)*.79-.001,10.);
        // Angular pitch only. Both running surfaces use the library field.
        vec2 edge=fract(p.xy);
        if(hash12(floor(p.xy))<.5)edge.x=1.-edge.x;
        edge=abs(edge-step(1.,edge.x+edge.y));
        float u=atan(min(edge.x,edge.y),max(.0001,max(edge.x,edge.y)));
        float tie=abs(fract(u*8./quarter+.5)-.5)*.09817;
        part(hit,block(vec3(rail+gauge,tie,p.z-.014),vec3(.143,.028,.014),.004),2.);
        part(hit,block(vec3(rail,0,p.z-.045),vec3(.007,.1,.017),.002),5.);
        part(hit,block(vec3(rail,0,p.z-.056),vec3(.012,.1,.006),.0035),3.);
        part(hit,block(vec3(rail,tie,p.z-.03),vec3(.026,.018,.004),.002),5.);
        part(hit,drum(vec3(rail-.023,tie,p.z-.034),.008,.004),3.);
    }else hit.x=min(hit.x,p.z-.071);
    for(int i=0;i<2;i++){
        vec2 a=pos[i]-.15*dir[i],d=pos[i+1]+.15*dir[i+1]-a;
        vec2 v0=p.xy-a;
        part(hit,length(vec3(v0-d*clamp(dot(v0,d)/dot(d,d),0.,1.),p.z-.153))-.012,5.);
    }
    for(int i=0;i<3;i++){
        vec3 q=localCar(p,i);
        float box=block(q-vec3(0,0,.21),vec3(.25,.154,.18),.0);
        if(box> .02){hit.x=min(hit.x,box);continue;}
        vec3 m=abs(q);
        part(hit,block(q-vec3(0,0,.156),vec3(.195,.106,.025),.006),4.);
        vec3 wheel=vec3(m.x-.109,q.z-.112,m.y-gauge);
        part(hit,drum(wheel,.05,.018),5.);
        part(hit,drum(wheel,.019,.026),3.);
        if(i==0){
            vec2 crank=.022*vec2(cos(20.*phase),-sin(20.*phase));
            part(hit,block(vec3(q.x-crank.x,m.y-.112,q.z-.112-crank.y),vec3(.113,.008,.009),.004),4.);
            part(hit,drum(vec3(abs(q.x-crank.x)-.109,q.z-.112-crank.y,m.y-.112),.011,.012),3.);
        }
        part(hit,drum(wheel,.041,.019),4.);
        part(hit,block(q-vec3(0,0,.173),vec3(.196,.107,.004),.002),3.);
        if(i==0){
            part(hit,drum((q-vec3(.052,0,.241)).yzx,.078,.139),5.);
            part(hit,drum(vec3(q.y,q.z-.241,abs(q.x-.05)-.081),.081,.008),3.);
            part(hit,drum(q-vec3(.121,0,.327),.033,.043),5.);
            part(hit,drum(q-vec3(.121,0,.36),.045,.011),3.);
            part(hit,drum(q-vec3(-.012,0,.317),.037,.024),3.);
            part(hit,drum(vec3(q.y,q.z-.241,q.x-.18),.08,.005),3.);
            part(hit,drum(vec3(q.y,q.z-.241,q.x-.161),.079,.013),5.);
            part(hit,drum((q-vec3(.198,0,.242)).yzx,.045,.009),3.);
            part(hit,drum((q-vec3(.21,0,.242)).yzx,.034,.006),8.);
            part(hit,drum(q-vec3(.121,0,.372),.031,.005),5.);
            q.x+=.126;
        }
        float l=i==0?.061:.174;
        part(hit,block(q-vec3(0,0,.246),vec3(l,.111,.082),.007),i==0?4.:6.);
        float roof=q.z-.353+1.65*q.y*q.y;
        part(hit,.90*block(vec3(q.xy,roof),vec3(l+.016,.125,.014),.007),5.);
        part(hit,block(vec3(q.x,abs(q.y)-.111,q.z-.215),vec3(l,.004,.004),.002),3.);
        if(i>0){
            part(hit,block(vec3(abs(q.x)-l,abs(q.y)-.085,q.z-.255),vec3(.004,.006,.07),.002),3.);
            part(hit,block(vec3(abs(q.x)-l,q.y,q.z-.26),vec3(.004,.043,.059),.003),4.);
            part(hit,block(vec3(abs(q.x)-l-.005,q.y,q.z-.278),vec3(.004,.026,.026),.002),7.);
            float rib=abs(q.x-.06*clamp(floor(q.x/.06+.5),-3.,3.));
            part(hit,.89*block(vec3(rib,q.y,roof-.014),vec3(.003,.12,.003),.002),5.);
            part(hit,drum(vec3(abs(q.x)-.09,q.y,q.z-.37),.023,.012),5.);
            part(hit,drum(vec3(abs(q.x)-.09,q.y,q.z-.381),.028,.004),3.);
        }
        float wx=i==0?q.x:mod(q.x,.08)-.04;
        part(hit,block(vec3(q.x,abs(q.y)-.114,q.z-.285),vec3(l,.004,.003),.002),3.);
        part(hit,block(vec3(wx,abs(q.y)-.11,q.z-.272),vec3(.031,.004,.038),.003)+max(abs(q.x)-l+.018,0.),3.);
        part(hit,block(vec3(wx,abs(q.y)-.111,q.z-.272),vec3(.027,.005,.033),.004)+max(abs(q.x)-l+.018,0.),7.);
    }
    return hit;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00045,0);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x)+vec3(0,0,.000001));
}
float shade(vec3 p,vec3 l){
    float a=.004,b=1.;
    for(int i=0;i<32;i++){
        float h=scene(p+l*a).x;
        b=min(b,4.*h/a);
        a+=max(.002,h);
        if(b<.01||p.z+l.z*a>.56)break;
    }
    return clamp(b,0.,1.);
}
vec3 shoot(vec2 uv,vec2 lens){
    vec2 x=normalize(vec2(1,1.12)),y=perpR(x);
    vec3 f=vec3(y*.82,-.57236),up=vec3(y*.57236,.82);
    vec3 center=vec3(origin+.5,.135);
    vec3 eye=center-f*6.;
    vec3 offset=aperture*(vec3(x,0)*lens.x+up*lens.y);
    eye+=offset;
    vec3 rd=normalize(f*6.+1.78*(vec3(x,0)*uv.x+up*uv.y)-offset);
    float t=(.56-eye.z)/rd.z;
    vec2 h;
    vec3 p;
    for(int i=0;i<130;i++){
        p=eye+t*rd;
        h=scene(p);
        if(h.x<.00025)break;
        t+=h.x*.86;
    }
    vec3 n=normalAt(p);
    vec3 light=normalize(vec3(-.19,1.,.76));
    float shadow=shade(p+n*.0018,light);
    float ao=clamp(.2+.8*scene(p+n*.052).x/.052,.2,1.);
    float id=h.y;
    vec2 wood=vec2(p.x+p.y*.47,p.y-p.x*.47);
    wood.y+=.032*fbm(wood*vec2(1.,4.),3);
    float grain=fbm(wood*vec2(3,65),3);
    float cut=valueNoise(wood*vec2(14,190));
    vec3 base=vec3(.074,.028,.013)*max(.17,.8+grain+.38*cut);
    if(id==2.)base=vec3(.05,.021,.012)*(1.+grain);
    if(id==3.)base=vec3(.9,.46,.117);
    if(id==4.)base=vec3(.59,.015,.006);
    if(id==5.)base=vec3(.014,.022,.034);
    if(id==6.)base=vec3(.006,.135,.107);
    if(id==7.)base=vec3(1.,.39,.066);
    if(id==9.)base=vec3(.009,.126,.069)*(1.+.24*sin(p.z*430.));
    if(id==10.)base=vec3(.68,.8,.98)*(.85+.3*valueNoise(p.xy*170.));
    if(id==11.)base=vec3(.91,.31,.045);
    if(id==12.)base=vec3(.78,.013,.002);
    if(id==10.){
        vec2 crystals=vec2(valueNoise(p.xy*145.),valueNoise(p.xy*171.+12.))-.5;
        n=normalize(n+vec3(crystals*.31,0.));
    }
    if(id==5.||id==3.){
        for(int i=0;i<3;i++){
            vec3 v=localCar(p,i);
            if(abs(v.x)<.22&&abs(v.y)<.14&&p.z>.09){
                float brushed=valueNoise(v.xy*vec2(19.,214.));
                base*=.58+.78*brushed;
                n=normalize(n+vec3(perpR(dir[i])*(brushed-.5)*.09,0.));
            }
        }
    }
    #if DEBUG_MODE == 1
    return vec3(.3+truchetArcs(p.xy,gauge));
    #elif DEBUG_MODE == 2
    return .5+.5*n;
    #elif DEBUG_MODE == 3
    return fract(vec3(.32,.57,.83)*id);
    #endif
    // Broad occlusion from each underframe, beyond the short normal probe.
    float contact=1.;
    for(int i=0;i<3;i++){
        vec3 car=localCar(p,i);
        vec2 outside=max(abs(car.xy)-vec2(.15,.083),0.);
        contact*=1.-.84*exp(-65.*dot(outside,outside))*(1.-smoothstep(.058,.107,p.z));
    }
    vec3 r=reflect(rd,n);
    float spec=pow(max(dot(light,r),0.),45.);
    float pool=exp(-.74*dot(p.xy-origin-.5,p.xy-origin-.5));
    vec3 sky=vec3(.34,.57,1.);
    vec3 warm=vec3(1.,.49,.15);
    vec3 col=base*(sky*(.15+.13*n.z)*ao+sky*(.32+pool*1.45)*shadow*max(0.,dot(n,light)));
    vec3 fill=normalize(vec3(.92,-.16,.52));
    col+=base*vec3(1.,.47,.16)*max(dot(n,fill),0.)*.37*ao;
    float stripe=dot(r,normalize(vec3(-.8,.94,.7)));
    float gloss=pow(max(stripe,0.),16.);
    float strip=exp(-70.*pow(abs(r.x+.27-.25*r.y),2.))*smoothstep(-.2,.4,r.z);
    vec3 env=sky*(gloss*2.+strip*.83+spec*4.)+warm*pow(max(0.,dot(r,normalize(vec3(.95,-.44,.5)))),12.)*2.6;
    col+=(id==3.||id==11.?base:vec3(id==10.?.009:id<=2.?.022:.19))*env*ao*(.3+.7*shadow);
    col*=contact;
    if(id==7.)col+=base*1.94;
    if(id==12.)col+=vec3(.38,.023,.002);
    if(id==11.)col+=vec3(2.8,1.02,.19);
    if(id==8.)col+=vec3(9,5,2);
    vec3 q=localCar(p,0)-vec3(.217,0,.242);
    float beam=smoothstep(.52,.96,q.x/max(.001,length(q)));
    if(beam>.01){
        vec3 lamp=vec3(pos[0]+.22*dir[0],.242);
        vec3 toward=normalize(lamp-p);
        beam*=.12+.88*max(0.,dot(n,toward));
    }
    col+=warm*beam*base*.59/(.02+dot(q,q));
    for(int i=0;i<3;i++){
        vec3 v=localCar(p,i);
        float win=length(vec3(max(abs(v.x)-(i==0?.04:.16),0.),abs(v.y)-.114,v.z-.27));
        col+=warm*.085*exp(-19.*win);
    }
    // Steam dissipates along the previous stack positions.
    for(int i=0;i<6;i++){
        float age=fract(phase*2./6.283185307+float(i)/6.);
        float s=8.*phase/6.283185307-age*.67;
        vec3 puff=vec3(route(s+.153),.38+.37*age);
        puff.xy+=vec2(-.063,.039)*age;
        vec3 delta=puff-eye;
        vec3 miss=delta-rd*min(dot(delta,rd),t);
        float size=.017+.092*age;
        float alpha=.58*exp(-dot(miss,miss)/(size*size))*smoothstep(0.,.17,age)*(1.-age);
        col=mix(col,vec3(.83,1.04,1.27),alpha);
    }
    return col*(.21+pool*1.47);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    train(fract(iTime/3.));
    vec3 col=vec3(0);
    for(int i=0;i<SAMPLES;i++){
        float a=2.39996*float(i);
        vec2 lens=sqrt((float(i)+.5)/float(SAMPLES))*vec2(cos(a),sin(a));
        vec2 uv=(fragCoord+(vec2(i%4,i/4)+.5)/vec2(4.,float(SAMPLES)/4.)-.5-.5*iResolution.xy)/iResolution.x;
        col+=tonemapAgX(shoot(uv*2.,lens)*1.45)/float(SAMPLES);
    }
    fragColor=vec4(linearToSrgb(col),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
