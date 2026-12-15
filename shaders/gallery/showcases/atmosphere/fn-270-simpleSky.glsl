#version 300 es
// vec3 simpleSky(vec3 rd, vec3 sunDir) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/atmosphere/fn-270-simpleSky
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

// ---- shader-skills library: atmosphere ----
// Cheap analytic sky: horizon-to-zenith gradient, darker ground below the horizon, sun glow lobes. Returns linear radiance (roughly 0-2; the glow can exceed 1 near the sun).
vec3 simpleSky(vec3 rd, vec3 sunDir) {
    float y = max(rd.y, 0.0);
    vec3 zenith = vec3(0.12, 0.28, 0.62);
    vec3 horizon = vec3(0.62, 0.74, 0.88);
    vec3 col = mix(horizon, zenith, pow(y, 0.5));
    col = mix(col, vec3(0.28, 0.26, 0.24), 1.0 - smoothstep(-0.08, 0.0, rd.y));
    float mu = max(dot(rd, sunDir), 0.0);
    col += vec3(1.0, 0.75, 0.45) * (0.25 * pow(mu, 8.0) + 0.6 * pow(mu, 64.0) + 2.0 * pow(mu, 512.0));
    return col;
}
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// The vermilion passage
const vec2 SUN=vec2(-.206,.437);
const float FOCAL=4.5;
float ink(float d,float w){return 1.-smoothstep(-w,w,d);}
float lineDist(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
const vec3 tar=vec3(.004,.004,.006);
const vec3 brass=vec3(.84,.32,.062);
const float BERTH=.233;

vec3 junk(vec3 c,vec2 p,float t,float w){
    p-=vec2(.51+.018*cos(t),-BERTH+.006*sin(t));
    p.x+=p.y*.035*sin(t+.4);
    if(abs(p.x)>.65||p.y<-.01||p.y>1.23)return c;
    // Shrouds and bowsprit
    float cord=lineDist(p,vec2(-.56,.19),vec2(-.194,.726));
    cord=min(cord,lineDist(p,vec2(-.194,.726),vec2(.105,1.134)));
    cord=min(cord,lineDist(p,vec2(.105,1.134),vec2(.402,.16)));
    cord=min(cord,lineDist(p,vec2(.105,1.134),vec2(-.14,.09)));
    c=mix(c,tar,ink(cord-.0016,w));
    c=mix(c,tar,ink(lineDist(p,vec2(-.56,.19),vec2(-.26,.079))-.005,w));
    for(int j=0;j<2;j++){
        float k=float(j);
        float s=1.-.395*k;
        vec2 q=(p-vec2(.123-.306*k,.096))/s;
        float a=w/s;
        float x=q.x+.018*q.y;
        float v=q.y/(1.+.59*max(x,-.5));
        float flap=sin(15.*v-t*2.+k);
        float span=.224+.049*sin(4.6*v)-.08*v+.006*flap;
        float h=(v-.088-.052*k)/(.807-.052*k);
        float bay=fract(h*10.);
        float rib=min(bay,1.-bay)*.081;
        float billow=4.*bay*(1.-bay);
        float left=-.143+.064*v*v;
        float edge=max(max(-h,h-1.)*.8,max(left-x,x-span)+.007*billow);
        float mast=max(abs(x)-.009,max(-q.y-.035,q.y-1.05));
        c=mix(c,tar+brass*.21*ink(x+.004,a),ink(mast,a));
        // Wind streamer attached to the masthead
        float flag=max(abs(q.y-1.024-.021*sin(x*32.-2.*t)*smoothstep(0.,.12,x))-.023+.095*x,max(-x,x-.209));
        c=mix(c,vec3(.68,.034,.004)*(.75+.25*cos(x*32.-2.*t)),ink(flag,a));
        if(edge<.016){
            float u=(x-left)/(span-left);
            float warp=fbm(vec2(u*8.,h*3.),4);
            float fold=sin(39.*u+3.*warp+flap*.44);
            float crease=sin(83.*u+warp*5.+2.*bay);
            float light=(.46+.41*sin(3.9*u+.7)+.11*fold+.045*crease)*(.45+.51*bay);
            light=max(.022,light)*(.78+.22*billow);
            light*=.82+.18*valueNoise(vec2(floor(h*10.),k));
            light*=.81+.23*warp+.14*valueNoise(q*245.);
            light*=1.-.72*ink(abs(x-.011)-.012,.009);
            light*=1.-.51*ink(abs(fract(5.*u)-.5)-.019,a*10.);
            vec3 silk=vec3(2.12,.108,.012)*light+vec3(.024,.002,.001);
            silk+=brass*.8*ink(x-left-.007,a);
            silk=mix(silk,tar,ink(rib-.0037,a));
            silk=mix(silk,tar,ink(-edge-.005,a));
            c=mix(c,silk,ink(edge,a));
            c=mix(c,tar,ink(max(rib-.003,edge-.012),a));
        }
        float tip=.224+.049*sin(4.6*.895)-.08*.895+.006*sin(15.*.895-t*2.+k);
        float top=.895*(1.+.59*tip);
        vec2 eye=vec2(tip-.018*top,top);
        vec2 cleat=(mix(vec2(.408,.179),vec2(-.046,.108),k)-vec2(.123-.306*k,.096))/s;
        c=mix(c,tar,ink(lineDist(q,eye,cleat)-.00125/s,a));
    }
    // Running lines from the yard tips to the gunwale
    float lines=lineDist(p,vec2(-.24,.606),vec2(-.383,.166));
    lines=min(lines,lineDist(p,vec2(.029,.944),vec2(-.069,.114)));
    c=mix(c,tar,ink(lines-.00125,w));
    // Raised stern house, warm apertures under projecting eaves
    vec2 b=p-vec2(.205,.164);
    float cabin=max(abs(b.x)-.134,abs(b.y)-.05);
    float window=max(abs(fract((b.x+.12)/.04)-.5)*.04-.012,max(abs(b.x)-.117,abs(b.y)-.027));
    vec3 wood=vec3(.038,.013,.006)*(.3+valueNoise(p*vec2(48,260)));
    c=mix(c,mix(wood,brass*(.21+.77*valueNoise(vec2(floor(b.x*25.),1.)))*(.66-.33*sin(104.*b.y)),ink(window,w)),ink(cabin,w));
    c=mix(c,tar,ink(max(abs(b.x)-.16,abs(b.y-.052-.71*b.x*b.x)-.01),w));
    float deck=.098+.43*p.x*p.x;
    float y=p.y-deck;
    float rail=max(abs(p.x)-.407,min(abs(y-.039)-.003,max(abs(y-.02)-.021,abs(fract(p.x*23.)-.5)*.043-.002)));
    c=mix(c,tar,ink(rail,w));
    float hull=max(max(-p.y,y),abs(p.x)-.334-.5*p.y);
    vec3 plank=wood*(.35+smoothstep(.01,.114,p.y))*(.6+.38*sin(374.*y));
    plank+=brass*(.41*ink(abs(y+.008)-.003,w)+.18*ink(abs(y+.043)-.002,w));
    plank*=1.-.87*ink(max(abs(y+.069)-.01,abs(fract(p.x*15.)-.5)-.14),w);
    return mix(c,plank,ink(hull,w));
}
// Tapered, fluted limestone towers. Light reconstructed from projected flank
// and local relief. Each tower has its own waterline and mirrored elevation.
vec3 crag(vec3 c,vec2 p,vec4 form,float air,vec3 haze,vec2 uv,float w){
    float base=form.w;
    bool sea=uv.y < -base;
    if(!sea)p=uv;
    vec2 q=vec2(p.x-form.x,p.y+(sea?-base:base));
    if(abs(q.x)>form.z*1.7||q.y>form.y+.19)return c;
    vec2 st=q+form.x*3.;
    float cut=fbm(st*vec2(9.,4.),6,2.07,.59);
    float teeth=fbm(st*vec2(72.,59.),4);
    float h=q.y/form.y;
    // Profile by elevation along the sides, by polar angle across the crown.
    float ridge=fbm(vec2(form.x*16.,q.y*7.),6,2.07,.58);
    float u=(q.x+.064*sin(7.*h+form.x)+.079*ridge)/form.z;
    float d=(abs(u)*abs(u)+pow(max(h,0.),4.)-1.)*form.z*.43+.024*fbm(vec2(form.x*17.,q.y*51.),4)+.039*ridge;
    vec2 crown=vec2((q.x+.064*sin(7.+form.x))/form.z,max(h,.01));
    float angleKey=normalize(crown).x;
    float canopy=fbm(vec2(angleKey*7.,form.x*93.),6,2.13,.64);
    d+=smoothstep(.71,.95,h)*(.079*canopy+.013*teeth+.043*sin(4.1*angleKey+form.x*6.));
    if(d>w)return c;
    float vein=valueNoise(st*vec2(103.,13.)+cut*2.);
    float side=sign(SUN.x-form.x)*u;
    float lit=smoothstep(.43,1.1,side+.62*cut+.53*(vein-.5));
    float leaf=smoothstep(-.2,.24,teeth+cut+.18*sin(31.*st.y+cut*11.));
    vec3 stone=mix(vec3(.021,.039,.049)*(.43+vein),vec3(.003,.012,.012),leaf);
    stone+=vec3(.48,.191,.044)*lit*(.3+vein)*(1.-.81*leaf);
    stone*=.28+.72*smoothstep(-.01,.072,q.y);
    float fog=air+.12*exp(-max(q.y,0.)*8.)*(.82+cut);
    return mix(c,mix(stone,haze,fog)*(.29+.71*smoothstep(.0,.033,abs(q.y))),ink(d,w));
}
vec3 viewBay(vec2 uv,float t,float w){
    bool sea=uv.y<0.;
    float z=abs(uv.y);
    vec2 p=vec2(uv.x,z);
    float ripple=0.;
    if(sea){
        vec2 a=vec2(uv.x*7.,log(1.+z*4.)*36.);
        vec2 slope=vec2(0.);
        for(int i=0;i<7;i++){
            float k=float(i);
            vec2 dir=vec2(3.1*sin(32.1*k+1.),1.9+.86*k);
            float phase=dot(a,dir)+floor(1.+.51*k)*t+3.*sin(a.x*.74+k);
            slope+=vec2(sin(phase),cos(phase+2.*k))/(4.+k);
        }
        ripple=slope.y;
        slope+=.123*valueNoiseD(a*vec2(1.82,1.21)+vec2(cos(t),sin(t))).yz;
        p+=slope*vec2(.21,.52)*sqrt(z)*smoothstep(0.,.095,z);
    }
    vec3 rd=normalize(vec3(p,FOCAL)),sunDir=normalize(vec3(SUN,FOCAL));
    vec3 sky=simpleSky(rd,sunDir);
    float r=length(p-SUN);
    vec3 haze=sky*vec3(.039,.173,.31)+vec3(.38,.078,.008)*pow(sky.r,2.28);
    haze+=vec3(1.,.37,.054)*.065/(.034+r);
    vec3 c=haze;
    vec2 a=p*vec2(2.7,13.)+vec2(.035*cos(t),0.);
    float vapor=fbm(a+fbm(a*.62,4)*.69,7);
    c*=1.+vapor*.46;
    c=mix(c,vec3(.055,.06,.089)+haze*.4,smoothstep(.084,.55,vapor));
    c+=sunDisk(rd,sunDir,.013,w/FOCAL)*vec3(32.,17.,5.)*(1.-smoothstep(.12,.57,vapor));
    for(int i=0;i<3;i++){
        float k=float(i);
        float base=.003+k*.005;
        float y=p.y+(sea?-base:base);
        float h=.255-.071*k+.13*sin(p.x*6.+k*4.)+.33*fbm(vec2(p.x*3.,k*9.),7);
        vec3 mist=haze*(.47-.155*k+.21*exp(-max(y,0.)*11.))+vec3(.003,.018,.033);
        c=mix(c,mist,ink(y-h,w));
    }
    c=crag(c,p,vec4(-.94,.72,.237,.024),.158,haze,uv,w);
    c=crag(c,p,vec4(1.19,.74,.29,.032),.121,haze,uv,w);
    c=crag(c,p,vec4(-1.52,1.21,.51,.063),.026,haze,uv,w);
    c=crag(c,p,vec4(1.72,1.04,.392,.082),.013,haze,uv,w);
    if(sea){
        float waterline=BERTH-.006*sin(t);
        if(z>waterline)c=junk(c,vec2(p.x,max(p.y-waterline*2.,-waterline)),t,w*1.7);
        float f=.03+.97*pow(max(0.,1.-z/FOCAL),5.);
        c=mix(vec3(.004,.043,.058)*(.85+ripple),c,f*.85);
        float shadow=abs(uv.x-.51-.018*cos(t)-.37*(z-waterline));
        c*=1.-.84*exp(-abs(z-waterline)*17.)*ink(shadow-.36,.084);
    }
    // A trio riding a thermal in the open pass
    if(!sea && uv.y>.49){
        for(int j=0;j<3;j++){
            float k=float(j);
            float turn=t+.83*k;
            vec2 b=uv-vec2(-.54+.137*k+.094*cos(turn),.737+.047*k+.036*sin(turn));
            b.y+=.32*b.x*cos(turn);
            float wing=.037-.006*k;
            float u=abs(b.x)/wing;
            float rise=(.009+.006*sin(3.*t+k))*sin(u*2.64);
            float dist=max(abs(b.y-rise)-.004*(1.-u),abs(b.x)-wing);
            c=mix(c,vec3(.042,.031,.029),ink(dist,w));
        }
    }
    return junk(c,uv,t,w);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=vec2(float(i)-1.5,mod(2.*float(i)+floor(float(i)/2.),4.)-1.5)*.25;
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        vec3 c=viewBay(uv+vec2(0.,.31),t,1.32/iResolution.y);
        sum+=tonemapAgX(c*(1.12-.173*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(.25*sum)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
