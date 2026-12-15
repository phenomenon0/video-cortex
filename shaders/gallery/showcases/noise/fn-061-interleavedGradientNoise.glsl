#version 300 es
// float interleavedGradientNoise(vec2 pixel) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-061-interleavedGradientNoise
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
// Soundings | A winter night above the tide line
// @render time=0.4
#define DEBUG_MODE 0 // 5 sample offsets, 6 fixed midpoint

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

// ---- shader ----
const int STEPS = 196;
const float HORIZON = 0.295;
float bell(float x) { return exp(-x*x); }
float soft(float d,float aa) { return 1.-smoothstep(-aa,aa,d); }

// Emission through a folded sheet. The field lines lean toward a common vanishing point.
vec3 curtain(vec2 uv, float phase, float shift) {
    vec3 sum = vec3(0);
    float dz=4.0/float(STEPS);
    for(int i=0;i<STEPS;i++){
        float z = 0.6 + (float(i)+shift)*dz;
        vec2 p = uv*z;
        float x = (p.x + 0.34*p.y)/(1.+.16*p.y);
        float fold = x + 0.32*sin(2.4*x+0.32*sin(phase)) + 0.066*sin(6.0*x+phase);
        float d = z - 2.13 - 0.91*sin(1.67*fold-.34) - 0.21*sin(fold*5.0+0.46*cos(phase));
        float h = p.y - 1.13 - .045*sin(4.*x+phase);
        float u=x+.12*z+.023*sin(8.*x-phase);
        float ray = valueNoise(vec2(u*38.,2.0+sin(phase+x)));
        float pulse = .59+.36*sin(4.*x-1.3*z+phase);
        float density = (bell(d/.098)+.15*bell(d/.32))*(.34+ray*ray)*pulse;
        float a=max(0.,h);
        vec3 lines=vec3(.034,1.68,.81)*exp(-a*4.9)+vec3(.157,.03,.31)*bell((h-.47)/.51);
        sum += density*smoothstep(-.046,.063,h)*lines;
    }
    return sum*dz*9.;
}

vec3 heavens(vec2 p,float t,float shift,float blur){
    float dust=fbm(p*3.2,6);
    float veil=bell((p.x-.8*p.y+.13+dust*.48)*3.);
    vec3 sky=vec3(.0015,.005,.017)+vec3(.112,.127,.193)*exp(-p.y*6.);
    sky+=vec3(.021,.027,.042)*veil*max(.0,.55+dust*2.+fbm(p*45.,4));
    vec2 s=p*64.;
    vec2 id=floor(s);
    float mag=hash12(id);
    float r=length(fract(s)-.2-.6*hash22(id));
    float stars=smoothstep(.947-.09*veil,1.,mag);
    sky+=stars*stars*(.39*bell(r*7.)+.019*bell(r*3.9))*mix(vec3(.64,.78,1.),vec3(1.,.81,.63),hash12(id+77.))*(1.-blur);
    return sky+curtain(p,t,shift);
}

// Cross-fjord relief, with progressively finer faulting on the same rock mass.
float relief(vec2 q){
    float x=q.x,z=q.y;
    float peak=max(.64-.72*abs(x+1.14),.34-.52*abs(x-1.52));
    float ridge=.20+.052*sin(x*5.)+.075*sin(x*9.+1.);
    float h=max(peak-.78*abs(z-.53-.14*sin(4.*x)),ridge-.49*abs(z-1.));
    vec2 v=vec2(x,z)*3.7;
    float amp=.255;
    for(int i=0;i<7;i++){
        h-=amp*(abs(gradientNoise(v))-.136);
        v=mat2(1.78,1.01,-1.01,1.78)*v+7.1;
        amp*=.53;
    }
    return h-1.12*max(.31-z,0.);
}
vec3 mountains(vec2 p,vec3 sky,float water){
    if(p.y>.74) return sky;
    float z=-.12;
    for(int i=0;i<125;i++){
        float gap=p.y-relief(vec2(p.x,z));
        if(gap<.0){
            float back=.013;
            for(int j=0;j<5;j++){
                if(relief(vec2(p.x,z-back))>p.y) z-=back;
                back*=.5;
            }
            vec2 q=vec2(p.x,z), e=vec2(.003+.01*water,0.);
            vec3 n=normalize(vec3(relief(q-e)-relief(q+e),2.*e.x,relief(q-e.yx)-relief(q+e.yx)));
            float snow=smoothstep(.34,.72,n.y+.33*n.x+.8*(p.y-.3)+.18*fbm(q*66.,3));
            float key=max(.0,dot(n,normalize(vec3(.87,.49,-.22))));
            float shadow=1.;
            for(int j=1;j<9;j++){
                float l=float(j)*.038;
                shadow=min(shadow,smoothstep(-.04,.025,p.y+.59*l-relief(q+vec2(l,-.23*l))));
            }
            vec3 rock=mix(vec3(.0016,.003,.006),vec3(.045,.078,.115),snow);
            vec3 light=vec3(.43,.54,.64)*(.45+.55*n.y)+vec3(1.25,1.6,1.7)*key*shadow;
            float mist=smoothstep(.18,1.34,z)*(.34+.65*exp(-p.y*8.));
            return mix(rock*light*(1.-.58*water),vec3(.033,.067,.103),mist);
        }
        z+=.013;
    }
    return sky;
}

float boxMask(vec2 p,vec2 radius,float aa){
    vec2 d=abs(p)-radius;
    return soft(max(d.x,d.y),aa);
}

// The sheltered bank. Tree silhouettes grow in clusters on two depth planes.
float bank(float x){
    return .019+.05*bell((x-.85)*3.4)+.092*smoothstep(1.1,1.85,x)+.019*fbm(vec2(x*8.,7.),4);
}
vec3 coast(vec2 p,float aa,vec3 scene,float t){
    if(p.x<.25 || p.y>.63) return scene;
    float g=bank(p.x);
    float edge=smoothstep(.25,.55,p.x);
    float ground=g*edge;
    float grain=fbm(p*vec2(37.,88.),4);
    float spill=bell((p.x-.85)*5.);
    for(int j=0;j<2;j++){
        float layer=float(j);
        float cell=p.x*(19.+layer*8.)+layer*.36;
        float id=floor(cell);
        vec2 seed=hash22(vec2(id,layer+3.));
        float h=(.045+.207*seed.x*seed.x)*smoothstep(.43,.68,p.x)*(1.-.72*spill);
        float y=(p.y-ground-.015+.042*layer)/max(h,.001);
        float w=abs(fract(cell)-.5+.11*(seed.y-.5)+.04*y);
        float tips=fract(11.*y+seed.y+.16*sin(p.x*614.));
        float width=(1.-y)*(.36+.33*tips+.14*grain);
        float tree=soft((w-width)*.04,aa)*soft(y-1.,aa*7.)*smoothstep(.44,.5,p.x);
        scene=mix(scene,vec3(.002,.005,.009)*(1.42-layer)*(.83+.3*tips+grain*.52),tree);
    }
    float rocks=ground+.017*grain;
    vec3 stone=vec3(.002,.004,.007)*(.94+grain);
    float snow=smoothstep(.0,.023,p.y-rocks+.018+.022*grain);
    stone+=snow*(vec3(.022,.044,.064)+vec3(.12,.039,.009)*spill);
    scene=mix(scene,stone,soft(p.y-rocks,aa)*edge);

    // Timber fish house, gable at the near end. Perspective shear recedes to the right.
    vec2 q=p-vec2(.84,.083);
    if(abs(q.x)>.45 || q.y>.57) return scene;
    float end=q.x+.032;
    float u=max(0.,end);
    q.y=(q.y+.083)/(1.-.62*min(.29,u))-.083;
    float rise=q.y-.26;
    if(rise>0.){
        float drift=q.x-.054+.55*rise+.037*sin(rise*28.-t)*smoothstep(.0,.18,rise);
        float steam=bell(drift/(.013+.33*rise))*bell(rise/.127);
        steam*=.53+.68*fbm(vec2(drift*18.,rise*21.)+vec2(sin(t),cos(t)),4);
        scene=mix(scene,vec3(.124,.146,.183),.43*steam);
    }
    float roof=.221-.82*abs(q.x+.135);
    float wall=max(abs(q.x)-.238,max(-q.y,q.y-max(.137,roof)));
    float glow=0.;
    vec3 amber=vec3(1.,.29,.052);
    for(int j=0;j<7;j++){
        float x=q.x+.222-float(j)*.074;
        scene=mix(scene,vec3(.001,.0015,.003),boxMask(vec2(x,q.y+.024),vec2(.008,.035),aa));
    }
    float slat=q.x*64.;
    float seam=soft(fract(slat)-.18,aa*42.);
    float wear=fbm(q*vec2(101.,11.),3);
    vec3 paint=vec3(.103,.012,.006)*(.72+.38*wear-.29*seam+.2*hash12(vec2(floor(slat),4.)));
    if(end>0.) paint*=.48;
    paint*=.35+.65*smoothstep(.0,.037,max(.137,roof)-q.y);
    scene=mix(scene,paint,soft(wall,aa));
    vec3 trim=vec3(.098,.092,.076);
    scene=mix(scene,trim,boxMask(vec2(end,q.y-.066),vec2(.005,.066),aa));
    scene=mix(scene,trim*.48,boxMask(q,vec2(.244,.005),aa));
    // Chimney, sheet roof, fascia and a snow lip
    scene=mix(scene,vec3(.006,.009,.013),boxMask(q-vec2(.054,.219),vec2(.016,.042),aa));
    scene=mix(scene,vec3(.036,.046,.061),boxMask(q-vec2(.054,.26),vec2(.02,.005),aa));
    float cap=max(max(-.135-q.x,q.x-.258+.92*(q.y-.129)),max(q.y-.228,.129-q.y));
    cap=max(cap,roof-q.y);
    vec3 slate=vec3(.034,.059,.086)*(.96+.36*wear+.12*sin(142.*(q.x+q.y)));
    scene=mix(scene,slate,soft(cap,aa));
    scene=mix(scene,vec3(.004,.006,.01),boxMask(vec2(q.x-.106,q.y-.129),vec2(.154,.008),aa));
    scene=mix(scene,trim,soft(max(abs(q.x+.135)-.121,abs(q.y-roof)-.01),aa));
    scene=mix(scene,vec3(.153,.227,.29),soft(max(abs(q.x+.135)-.12,abs(q.y-roof-.011-.006*wear)-.005),aa));
    scene=mix(scene,vec3(.105,.16,.21),boxMask(vec2(q.x-.018,q.y-.228-.006*wear),vec2(.157,.005),aa));
    // Recessed doorway and lantern
    scene=mix(scene,trim*.62,boxMask(q-vec2(-.088,.05),vec2(.027,.05),aa));
    scene=mix(scene,vec3(.008,.005,.004),boxMask(q-vec2(-.088,.048),vec2(.022,.047),aa));
    float lamp=length(q-vec2(-.088,.112));
    scene+=amber*(6.*bell(lamp*165.)+.44*bell(lamp*32.));
    for(int j=0;j<4;j++){
        vec2 w=q-vec2(-.177,.065);
        if(j>0) w=q-vec2(.014+.083*float(j-1),.068);
        float b=max(abs(w.x)-.021,abs(w.y)-.027);
        scene=mix(scene,trim,soft(b-.006,aa));
        float pane=soft(b,aa)*(1.-.78*soft(min(abs(w.x),abs(w.y-.004))-.0026,aa));
        float lit=j==2?.19:1.;
        scene+=amber*lit*pane*(1.57+8.*w.y+.25*wear);
        glow+=lit*(.21*bell(length(w)*24.)+.036*bell(length(w)*9.));
    }
    // Snow settled on the steps, with a warm pool under the porch light.
    for(int j=0;j<4;j++){
        float k=float(j);
        vec2 stair=q-vec2(-.088-k*.007,-.006-k*.011);
        scene=mix(scene,vec3(.027,.012,.008),boxMask(stair,vec2(.043,.006),aa));
        scene=mix(scene,vec3(.21,.115,.067)*exp(-.49*k),boxMask(stair-vec2(0.,.005),vec2(.044,.002),aa));
    }
    return scene+amber*glow;
}
void mainImage(out vec4 fragColor, in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    uv.y+=HORIZON;
    float shift=interleavedGradientNoise(floor(fragCoord));
    if(DEBUG_MODE==6) shift=.5;
    float t=6.2831853*fract(iTime/3.);
    vec2 p=vec2(uv.x,abs(uv.y));
    float water=1.-step(0.,uv.y);
    float aa=1.17/iResolution.y;
    if(uv.y<0.){
        vec2 q=vec2(p.x*7.,86.*log(.32+p.y));
        float wave=fbm(q+vec2(.36*cos(t),.52*sin(t)),3)+.25*sin(q.y*2.+t+4.*sin(q.x));
        p.y=abs(p.y+(.009+.157*p.y)*wave);
        p.x+=wave*.014;
        aa+=.005;
    }
    vec3 c=heavens(p,t,shift,water);
    if(p.y<.76){
        vec3 terrain=vec3(0.);
        for(int k=0;k<4;k++){
            vec2 offset=vec2(.25,.75);
            if(k==1) offset=vec2(-.75,.25);
            if(k==2) offset=vec2(-.25,-.75);
            if(k==3) offset=vec2(.75,-.25);
            terrain+=mountains(p+offset*(1.+water*3.)/iResolution.y,c,water);
        }
        c=terrain*.25;
    }
    c=coast(p,aa,c,t);
    if(uv.y<0.) c=c*.41+vec3(.0007,.002,.003);
    c*=1.63*exp(-.18*dot(uv,uv));
    vec3 rgb=linearToSrgb(tonemapAgX(c));
    if(DEBUG_MODE==5) rgb=vec3(shift);
    fragColor=vec4(rgb,1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
