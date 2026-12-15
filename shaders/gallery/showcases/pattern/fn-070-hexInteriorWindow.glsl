#version 300 es
// float hexInteriorWindow(vec2 local, float margin) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-070-hexInteriorWindow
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
// Under the canopy | a pit viper in shifting daylight
// @render time=0.65
#define DEBUG_MODE 0 // 2 normals, 5 interior window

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
// Hexagonal tiling with unit spacing between neighboring centers. Neighbors sit left/right, so hexes are pointy-top. Returns vec4(local offset from the hex center, integer-valued hex id).
vec4 hexGrid(vec2 p) {
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 a = mod(p, s) - 0.5 * s;
    vec2 b = mod(p - 0.5 * s, s) - 0.5 * s;
    vec2 local = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 center = p - local;
    vec2 id = floor(vec2(center.x * 2.0, center.y * 1.1547005) + 0.5);
    return vec4(local, id);
}
// Distance from a hexGrid local coordinate to its hexagon's edge (0.5 at the center, 0 on the edge).
float hexEdgeDistance(vec2 local) {
    vec2 a = abs(local);
    return 0.5 - max(a.x, dot(a, vec2(0.5, 0.8660254)));
}
// C2-smooth interior mask on a hexGrid cell: 0 with zero slope at the hex boundary, 1 inside margin from edges. Multiply procedural breakup noise by this window to keep socket profiles continuous across tile joins.
float hexInteriorWindow(vec2 local, float margin) {
    float t = clamp(hexEdgeDistance(local) / max(margin, 1e-4), 0.0, 1.0);
    return clamp(t * t * t * (t * (t * 6.0 - 15.0) + 10.0), 0.0, 1.0);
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const int SAMPLES=12;
const float MARGIN=0.165;
const float KEEL=0.063;
const float EYE=0.229;
float sqrV(float x){return x*x;}
float bellV(float x){return exp(-x*x);}
float spotV(vec2 x){return exp(-dot(x,x));}

// Continuous chart over the cheek. Compress the rows up against the orbit.
vec2 chart(vec2 u){
    float r=length(u);
    vec2 p=u*(1.0+0.49*exp(-3.8*r));
    p=mat2(0.57,0.82,-0.82,0.57)*p*vec2(9.4,6.5);
    p.x+=0.38*sin(p.y*0.96+0.36*p.x);
    p.y+=0.28*sin(p.x*0.91);
    return p+0.26*vec2(gradientNoise(p*1.2),gradientNoise(p*1.13+13.3));
}
// Six shoulders meet at rounded corners. Individual flutes and keels
// die out before they could disturb the common root profile.
float skin(vec2 p){
    vec4 cell=hexGrid(p);
    vec2 q=cell.xy;
    vec2 a=abs(q);
    float base=smoothstep(0.0,0.095,0.5-a.x)
              *smoothstep(0.0,0.115,0.5-abs(dot(q,vec2(0.5,0.8660254))))
              *smoothstep(0.0,0.115,0.5-abs(dot(q,vec2(-0.5,0.8660254))));
    float seed=hash12(cell.zw);
    float w=hexInteriorWindow(q,MARGIN);
    float x=q.x+0.11*(seed-0.5)+0.11*q.y*q.y;
    float ridge=bellV(x/(0.085+0.06*seed));
    float flute=valueNoise(vec2(x*(35.0-13.0*q.y),q.y*6.0)+cell.zw*7.0);
    return 0.032*base+w*(0.071-0.18*dot(q,q)+0.065*q.y+
        KEEL*ridge*(0.4+seed)+0.005*flute+0.006*valueNoise(p*28.0));
}
float orbit(vec2 u){
    return length(u*vec2(0.97,1.06))+0.006*gradientNoise(u*14.0);
}
float heightV(vec2 u){
    float d=orbit(u)-EYE;
    return 0.093*skin(chart(u))*smoothstep(0.009,0.042,d)
        +0.022*bellV((d-0.046)/0.053)+0.004*bellV((d-0.009)/0.007)
        -0.29*u.y*u.y-0.075*u.x*u.x;
}
vec3 cheek(vec2 u,vec3 l,float t,float px){
    vec2 p=chart(u);
    vec4 h=hexGrid(p);
    float w=hexInteriorWindow(h.xy,MARGIN);
    float d=orbit(u)-EYE;
    vec2 e=vec2(max(0.00095,px*0.43),0);
    vec3 n=normalize(vec3(heightV(u-e)-heightV(u+e),
                          heightV(u-e.yx)-heightV(u+e.yx),2.0*e.x));
#if DEBUG_MODE == 5
    return vec3(w);
#elif DEBUG_MODE == 2
    return 0.5+0.5*n;
#endif
    float seed=hash12(h.zw);
    float m=fbm(p*2.7,4);
    float pigment=0.43+0.48*fbm(p*0.43,3)+0.36*(seed-0.5)+0.33*m;
    float band=u.y+0.26*u.x+0.044*fbm(u*8.0,3);
    float stripe=smoothstep(0.065,0.128,abs(band)+0.086*(seed-0.5))*smoothstep(0.1,0.4,u.x);
    vec3 jade=mix(vec3(0.005,0.044,0.037),vec3(0.14,0.52,0.18),smoothstep(0.18,0.65,pigment));
    jade=mix(jade,vec3(0.74,0.69,0.16),smoothstep(0.55,0.86,pigment+0.28*h.y));
    jade=mix(jade,vec3(0.008,0.024,0.019),smoothstep(0.04,0.28,u.x)*(1.0-stripe));
    float edge=hexEdgeDistance(h.xy);
    float ao=0.12+0.88*smoothstep(0.0,0.082,edge);
    // Tiny melanin clusters follow the same material coordinates through motion.
    float pores=smoothstep(0.64,0.89,valueNoise(45.0*p)+0.32*m);
    jade*=1.0-0.63*pores*w;
    jade*=ao*(0.7+0.52*valueNoise(32.0*p)+0.42*m);
    jade=mix(vec3(0.025,0.017,0.006),jade,smoothstep(0.009,0.036,d));
    vec3 v=vec3(0,0,1);
    vec3 r=reflect(-v,n);
    float nl=max(dot(n,l),0.0);
    float beam=0.2+0.8*bellV((u.y-0.44*u.x+0.06*sin(t)-0.06)/0.315);
    // Shallow relief shadows. Increasing sample radius broadens the penumbra.
    float z0=heightV(u);
    float visibility=1.0;
    for(int k=1;k<=5;k++){
        float stepV=0.004*float(k*k);
        float delta=heightV(u+l.xy*stepV)-z0;
        visibility=min(visibility,smoothstep(-0.45,0.36,l.z-delta/stepV));
    }
    beam*=0.22+0.78*visibility;
    float shine=(1.0-0.71*pores*w)*pow(max(0.0,dot(n,normalize(v+l))),55.0);
    vec3 col=jade*(vec3(0.11,0.19,0.24)+vec3(1.75,1.52,0.97)*nl*beam);
    col+=ao*beam*vec3(1.1,1,0.71)*shine*0.59;
    col+=ao*vec3(0.104,0.24,0.36)*spotV((r.xy-vec2(0.54,0.65))*vec2(2.5,6.0));
    float meniscus=bellV((d-0.005)/0.003)*max(0.0,-u.y/EYE);
    return col*smoothstep(-0.005,0.024,d)+vec3(0.12,0.17,0.15)*meniscus;
}
vec3 glassEye(vec2 u,float t){
    vec2 z=u/EYE;
    vec2 gaze=vec2(0.069*sin(t),0.019*cos(t));
    vec2 q=z-gaze;
    q.x-=0.13*q.y;
    float r=length(z);
    float aperture=0.188+0.061*cos(t-0.55);
    float slit=abs(q.x)-aperture*(1.0-sqrV(q.y/0.778));
    float f=slit+0.48*q.y*q.y;
    vec2 fiber=vec2(f*6.0+3.1*q.x,q.y*55.0/(1.0+0.86*f)+17.0*smoothstep(-0.12,0.12,q.x));
    fiber.y+=0.97*fbm(fiber*0.43,3);
    float streak=fbm(fiber,4);
    float fleck=fbm(q*19.0,4);
    float lace=abs(fbm(fiber*vec2(1.3,0.45),3));
    float gold=0.48+0.62*streak+0.65*fleck+0.23*sin(23.0*f+3.0*streak);
    vec3 iris=mix(vec3(0.067,0.017,0.003),vec3(1.06,0.48,0.045),smoothstep(0.02,0.78,gold));
    iris+=vec3(0.37,0.27,0.11)*bellV(lace*14.0);
    iris*=0.22+0.78*smoothstep(0.018,0.12,slit+0.032*fleck);
    iris+=vec3(1.05,0.52,0.09)*bellV((slit-0.025+0.019*streak)/0.012);
    iris*=smoothstep(0.0,0.014,slit);
    // Light enters above left. The brow shades the upper iris, with a
    // concentration of transmitted light at the opposite limbus.
    float rim=orbit(u)/EYE;
    float shade=1.0-smoothstep(0.04,0.87,z.y-0.28*z.x+0.12*sin(t)+0.13*r*r);
    iris*=1.0-smoothstep(0.66,0.974,rim+0.046*fleck);
    iris*=0.062+shade*(0.63+0.84*spotV((z-vec2(0.34,-0.51))*3.0));
    iris*=mix(vec3(0.83,0.33,0.12),vec3(1.0,0.97,0.74),shade);
    iris*=0.49+0.51*smoothstep(0.03,0.27,slit+0.1*fleck);
    vec3 n=normalize(vec3(0.74*z,sqrt(max(0.001,1.0-0.54*r*r))));
    vec3 refl=reflect(vec3(0,0,-1),n);
    vec2 sky=refl.xy+vec2(0.06*sin(t),0.025*cos(t));
    float leaves=fbm(sky*6.0,5);
    float gap=smoothstep(-0.05,0.19,leaves+0.18*sky.y);
    float glint=spotV((sky-vec2(-0.47,0.53))*vec2(3.3,6.4));
    vec3 light=vec3(0.49,0.74,1.0)*(0.002+gap*(0.088+0.81*glint)*smoothstep(-0.1,0.48,sky.y));
    light+=vec3(6.0,5.3,3.8)*spotV((sky-vec2(-0.48,0.49))*vec2(15,26));
    light+=vec3(1.5,1.85,2.0)*spotV((sky-vec2(-0.33,0.54))*vec2(46,38));
    light+=vec3(0.057,0.095,0.16)*spotV((sky-vec2(0.2,0.61))*vec2(1.5,4.2));
    light+=vec3(0.06,0.13,0.15)*bellV((r-0.91)/0.035)*max(0.0,-z.y);
    return iris+(0.0008+light)*(1.0-smoothstep(0.87,1.01,orbit(u)/EYE));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*mod(iTime,3.0)/3.0;
    vec3 l=normalize(vec3(-0.67+0.12*sin(t),0.78,0.72));
    vec3 col=vec3(0);
    // Vogel disk over a tilted focus plane through the eye.
    vec2 center=(fragCoord-0.5*iResolution.xy)/iResolution.y+vec2(0.218,-0.032);
    float blur=0.0045*smoothstep(0.35,1.24,length(center*vec2(1.0,1.51)));
    for(int j=0;j<SAMPLES;j++){
        float angle=float(j)*2.399963;
        vec2 offset=sqrt((float(j)+0.5)/float(SAMPLES))*vec2(cos(angle),sin(angle))*(0.66+blur*iResolution.y);
        vec2 uv=(fragCoord+offset-0.5*iResolution.xy)/iResolution.y;
        vec2 u=uv+vec2(0.218,-0.032);
        u.y+=0.011*sin(t-2.5*u.x);
        u.x+=0.005*cos(t+u.y*4.0);
        vec3 c;
        if(orbit(u)<EYE)c=glassEye(u,t);
        else c=cheek(u,l,t,1.0/iResolution.y);
        col+=tonemapAgX(1.36*c*exp(-1.45*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col/float(SAMPLES))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
