#version 300 es
// float slabTransmittance(float sigmaT, float distance) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-254-slabTransmittance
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

// ---- shader-skills library: volume ----
// Analytic uniform slab transmission exp(-sigmaT * distance) for scalar extinction sigmaT >= 0. Negative inputs are clamped to zero so homogeneous analytical baselines never exceed 1.
float slabTransmittance(float sigmaT, float distance) {
    return exp(-max(sigmaT, 0.0) * max(distance, 0.0));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Sanguinello — transmission study on a circular light stage
// @render time=0.25
const float cutMM = 2.8;
vec3 through(vec3 sigma, float mm) {
    return vec3(slabTransmittance(sigma.r, mm),
                slabTransmittance(sigma.g, mm),
                slabTransmittance(sigma.b, mm));
}
// Distances to the nearest two vesicle sites and a pigment seed.
vec3 sacs(vec2 p) {
    vec3 hit = vec3(9.);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 id = floor(p)+vec2(i,j);
        vec2 v = id + .14 + .72*hash22(id) - p;
        float d = length(v);
        if(d<hit.x) hit=vec3(d,hit.x,hash12(id+65.));
        else hit.y=min(hit.y,d);
    }
    return hit;
}
const float tilt=.76;
const float sweep=.82;
float small(float x,float y,float k){
    float h=max(k-abs(x-y),0.);
    return min(x,y)-h*h*.25/k;
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float peel(vec2 p){
    return length(p*vec2(.982,1.012))+.038*fbm(p*3.,4)+.009*fbm(p*23.,3);
}
struct Cut {
    float height;
    float edge;
    float flesh;
    float pore;
    float pit;
    float juice;
    float fibre;
    float vein;
    float tint;
};
Cut sampleCut(vec2 p,float lime){
    Cut c;
    float r=peel(p);
    float n=fbm(p*7.,4);
    float grain=fbm(p*85.,3);
    vec2 q=p+vec2(.036,-.024)+.031*vec2(n,fbm(p*6.+13.,4));
    float a=atan(q.y,q.x+1e-7);
    float angle=6.2831853/(12.-2.*lime);
    // Distort the radial divisions while holding their common origin.
    a+=.079*sin(4.*a+lime)+.044*sin(3.*a+1.)+.032*sin(2.*a+length(q)*7.);
    float index=floor(a/angle+.5);
    float b=mod(index,12.-2.*lime)*angle;
    vec2 u=vec2(cos(b),sin(b));
    vec2 s=length(q)*vec2(cos(a-b),sin(a-b));
    vec2 grid=vec2(s.x,s.y*(1.24-.56*s.x)+.044*sin(s.x*5.+b*2.));
    vec3 v=sacs(grid*vec2(9.,38.)+u*42.+.36*n+.084*grain);
    float border=v.y-v.x;
    float wall=s.x*tan(angle*.5)-abs(s.y);
    float rim=.906-r+.042*n+.006*grain+.016*lime;
    float gap=small(wall-.007-.005*n,rim,.14);
    gap=small(gap,length(q)-.056-.055*hash12(vec2(mod(index,12.-2.*lime),71.)),.05);
    c.edge=1.-r;
    c.flesh=smoothstep(-.006,.006,gap+.005*grain);
    c.pit=1.-smoothstep(.022,.04,length(q)-.16*abs(sin(6.*a))*.15+.049*n+.013*grain);
    c.juice=smoothstep(.0,.49,border);
    c.fibre=bell((wall+.003)/.004);
    c.tint=.51+.51*n+.23*(v.z-.5)+.18*sin(3.*b)+.14*fbm(p*19.,3);
    c.vein=smoothstep(.0,.058,gap);
    c.pore=grain;
    float relief=.009*c.juice+.004*v.z+.0013*grain;
    c.height=mix(.004*grain+.005*n,relief,c.flesh)
        -.021*c.pit-.026*sq(1.-smoothstep(.0,.026,c.edge))
        -.004*bell((gap+.002)/.007)+.003*fbm(p*29.,3);
    return c;
}
vec2 lightOffset;
vec3 key;
vec3 gloss(vec3 normal,float rough){
    vec3 h=normalize(key+vec3(0.,-.65,tilt));
    float d=1.-max(0.,dot(normal,h));
    return vec3(1.,.94,.8)*(2.9*exp(-d/rough)+.16*exp(-d/.082));
}
vec3 sliceColor(vec3 base,vec2 p,float lime,float px){
    float t=.093+.014*lime;
    float r=length(p);
    if(r>1.52) return base;
    float foot=peel(p+vec2(0.,t));
    float shade=smoothstep(.91,1.32,peel(p+vec2(-.093,t+.087)));
    base*=mix(.29,1.,shade)*mix(.23,1.,smoothstep(.986,1.08,foot));
    if(min(r,length(p+vec2(0.,t)))>1.065) return base;
    Cut c=sampleCut(p,lime);
    vec2 dir=p/max(.001,r);
    float oil=fbm(p*vec2(102.,64.),3);
    float side=clamp((1.-foot)/t,0.,1.);
    float gland=sacs(vec2(dir.x*48.,dir.y*47.+side*3.)).x;
    vec3 rind=mix(vec3(.9,.13,.003),vec3(.14,.32,.005),lime);
    vec3 surface=rind*(.5+.42*oil+.18*fbm(p*14.,3));
    surface*=.86+.27*smoothstep(.06,.28,gland);
    surface*=.24+.76*max(0.,-dir.x)*(.4+.6*side);
    surface*=.31+.69*smoothstep(0.,.45,side);
    surface+=vec3(.025,.064,.095)*bell((dir.x-.83+oil*.063)/.12)*side;
    base=mix(base,surface,1.-smoothstep(1.-px,1.+px,foot));
    if(c.edge < -px) return base;
    vec2 dh=vec2(sampleCut(p+vec2(.003,0.),lime).height,
                 sampleCut(p+vec2(0.,.003),lime).height)-c.height;
    vec3 normal=normalize(vec3(-dh,.0056));
    float diffuse=max(0.,dot(normal,key));
    float fleck=fbm(p*158.,2);
    float path=cutMM*(1.+.12*p.x)*mix(.76,1.14,c.juice)*(1.+.12*c.pore);
    vec3 sigma=mix(vec3(.12,.89,2.35),vec3(1.21,3.18,3.7),smoothstep(.18,.9,c.tint));
    sigma=mix(sigma,vec3(.79,.56,1.58)*(.82+.7*c.tint),lime);
    vec2 delta=p-lightOffset;
    float slant=sqrt(1.+1.16*dot(delta,delta));
    // Two matched light ports. The same offset changes both the ray
    // length inside each cut and the irradiance at its entrance.
    vec3 beam=through(sigma,path*slant)*13./(slant*slant*slant);
    vec3 juice=beam*(.39+.61*c.vein)+mix(vec3(.044,.002,.001),vec3(.046,.074,.003),lime)*diffuse;
    vec3 pith=mix(vec3(1.,.68,.33),vec3(.79,.91,.42),lime);
    pith*=(.22+.66*diffuse+.17*c.pore+.11*fleck);
    pith*=.64+.46*smoothstep(.032,.12,c.edge);
    pith*=1.-.96*c.pit;
    pith*=1.-.42*c.fibre;
    pith+=vec3(.27,.115,.022)*bell((c.edge-.06)/.035)*max(0.,-dir.x);
    pith*=.78+.22*smoothstep(.0,.15,r);
    vec3 face=mix(pith,juice,c.flesh);
    face=mix(face,rind*(.37+.58*diffuse+.34*oil),1.-smoothstep(.023,.048,c.edge+.01*c.pore));
    face+=gloss(normal,.0026)*mix(.07,.51,c.flesh)*(.65+.48*c.pore);
    return mix(base,face,smoothstep(-px,px,c.edge));
}
// A sparse field of pinned spherical caps. Distort only the plate or
// cut interior, so no ray crosses the unsupported edge of a slice.
vec3 bead(vec2 p,float scale,float salt){
    vec2 g=p*scale+salt;
    vec2 id=floor(g);
    vec2 h=hash22(id+123.2);
    float size=.022+.215*pow(hash12(id+2.),4.);
    vec2 v=fract(g)-.32-.36*h;
    v.x*=.91+.23*h.y;
    return vec3(v/scale,size/scale);
}
vec3 drops(vec2 p){
    vec3 a=bead(p,4.9,13.67);
    vec3 b=bead(p,13.,71.65);
    if(length(a.xy)<a.z*1.52) return a;
    return b;
}
vec3 meniscus(vec3 color, vec3 drop, float px, float wet){
    vec2 v=drop.xy/drop.z;
    float d=length(v);
    float aa=min(.42,px/drop.z);
    float mask=1.-smoothstep(1.-aa,1.+aa,d);
    float shadowDist=length(v+key.xy*.39);
    color*=1.-wet*.58*(1.-smoothstep(.83,1.29,shadowDist));
    vec3 n=vec3(.9*v,sqrt(max(.0,1.-.81*d*d)));
    vec3 h=normalize(vec3(key.xy,1.+key.z));
    float spot=length((n.xy-h.xy)*vec2(.76,1.4));
    vec3 reflection=vec3(1.,.94,.77)*(3.9*bell(spot/(.086+.22*aa))+.105*bell(spot/.29));
    reflection+=vec3(.18,.29,.36)*bell((d-.91)/.075)*max(0.,v.y);
    float focus=bell((length(v+key.xy*.84))/.24);
    vec3 body=color*(1.05-.63*pow(min(1.,d),4.)+focus*4.);
    return mix(color,body+reflection+vec3(.094,.16,.145)*focus,wet*mask);
}
vec3 photograph(vec2 uv,float phase){
    vec2 p=uv/vec2(1.,tilt);
    vec2 orange=vec2(-.65,.174);
    vec2 lime=vec2(1.025,-.389);
    const float R=.984;
    const float L=.606;
    vec3 drop=drops(p);
    vec2 center=p-drop.xy;
    float clearance=min(length(center-orange)-R,length(center-lime)-L);
    float wet=max(smoothstep(.14,.24,clearance),1.-smoothstep(-.24,-.17,clearance));
    wet*=smoothstep(.003,.01,drop.z);
    wet*=smoothstep(.41,.67,valueNoise(center*3.4+2.));
    wet*=1.-smoothstep(.87,.97,max(abs(center.x)/1.77778,abs(center.y)*tilt));
    float rad=length(drop.xy)/drop.z;
    p-=drop.xy*wet*.49*(1.-smoothstep(.67,1.,rad));
    lightOffset=vec2(sweep*sin(phase),.42*cos(phase));
    key=normalize(vec3(-.46+.23*sin(phase),.82,.73+.14*cos(phase)));
    float px=1.1/iResolution.y;
    float stone=fbm(p*3.,5)+.32*fbm(p*vec2(42.,89.),3);
    vec3 col=vec3(.026,.053,.068)*(.58+.49*stone)*(.91+.36*p.y);
    col+=vec3(.14,.26,.28)*bell((p.x-.09-.63*p.y)/.59)*smoothstep(-.4,1.6,p.y)*(.75+.51*stone);
    col=sliceColor(col,(p-lime)/L,1.,px/L);
    col=sliceColor(col,(p-orange)/R,0.,px/R);
    return meniscus(col,drop,px,wet)*(1.-.118*dot(uv,uv));
}
void mainImage(out vec4 fragColor, in vec2 fragCoord){
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 p=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=.25*tonemapAgX(photograph(p,6.2831853*mod(iTime,3.)/3.));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
