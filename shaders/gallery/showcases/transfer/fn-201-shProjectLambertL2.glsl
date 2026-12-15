#version 300 es
// void shProjectLambertL2(vec3 n, out vec4 c0, out vec4 c1, out float c2) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-201-shProjectLambertL2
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
// ARGUS   /   a breath through the train
// @render time=0.36
#define AA 5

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

// ---- shader-skills library: transfer ----
// Real orthonormal Spherical Harmonics basis for bands L=0 and L=1 (4 coefficients).
vec4 shBasisL1(vec3 d) {
    return vec4(0.28209479, 0.48860251 * d.y, 0.48860251 * d.z, 0.48860251 * d.x);
}
// Real orthonormal Spherical Harmonics basis through order 2 (L=0..2, 9 coefficients packed as b0, b1, b2).
void shBasisL2(vec3 d, out vec4 b0, out vec4 b1, out float b2) {
    b0 = shBasisL1(d);
    b1 = vec4(
        1.09254843 * d.x * d.y,
        1.09254843 * d.y * d.z,
        0.31539157 * (3.0 * d.z * d.z - 1.0),
        1.09254843 * d.x * d.z
    );
    b2 = 0.54627422 * (d.x * d.x - d.y * d.y);
}
// Evaluate a scalar order-2 real Spherical Harmonics signal at unit direction d.
float shEvalL2(vec3 d, vec4 c0, vec4 c1, float c2) {
    vec4 b0, b1;
    float b2;
    shBasisL2(d, b0, b1, b2);
    return dot(c0, b0) + dot(c1, b1) + c2 * b2;
}
// Analytic order-2 SH projection of an unoccluded clamped cosine lobe max(dot(n, w), 0) (artist units). Useful as an analytic diffuse reference and for validating SH reconstruction accuracy.
void shProjectLambertL2(vec3 n, out vec4 c0, out vec4 c1, out float c2) {
    vec4 b0, b1;
    float b2;
    shBasisL2(n, b0, b1, b2);
    // Zonal harmonic weights for max(cos(theta), 0): A0 = pi, A1 = 2*pi/3, A2 = pi/4.
    c0 = vec4(3.14159265 * b0.x, 2.09439510 * b0.yzw);
    c1 = 0.78539816 * b1;
    c2 = 0.78539816 * b2;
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float SWAY=.014;
const float POWER=1.65;


float bell(float x){return exp(-x*x);}
float inside(float r,float w){return 1.0-smoothstep(1.0-w,1.0+w,r);}

// Other plumes well behind the focal plane. Integrate the fine strands
// into broad blurred groups with an occasional defocused reflection.
vec3 train(vec2 p,float t){
    p.y+=.019*sin(t-.8+p.x);
    float v=p.y+.42*p.x-.26*p.x*p.x;
    float f=.51+.72*fbm(vec2(p.x*1.6,6.0*v),4);
    float h=.47+.62*fbm(vec2(p.x*1.3,10.0*v),3);
    vec3 bg=mix(vec3(.001,.003,.006),vec3(.033,.155,.125),f*f*h*2.0);
    bg+=vec3(.16,.08,.019)*pow(max(h,0.0),4.0)*smoothstep(.0,1.5,-p.x);
    for(int i=0;i<19;i++){
        vec2 a=hash22(vec2(i,22));
        float d=length(p-(a-.5)*vec2(3.9,2.4));
        bg+=mix(vec3(.31,.18,.05),vec3(.034,.19,.16),a.y)*inside(d/(.052+.12*a.x),.48)*(.17+.27*h);
    }
    // Out-of-focus crossing streamers of the next tier.
    {
        float line=(p.y+.42*p.x+.35*p.x*p.x+.03*sin(t+p.x))*5.0;
        float id=floor(line);
        vec2 ab=hash22(vec2(id,46));
        float dist=fract(line)-.5+.13*sin(4.0*p.x+ab.x*6.0);
        bg+=mix(vec3(.05,.25,.177),vec3(.25,.135,.032),ab.y)*ab.x*.55*bell(dist/.26)*h;
    }
    return bg*(.16+.51*smoothstep(.68,1.28,length(p-vec2(.32,.04))));
}

// Growth rings share disturbances along individual barbs.
vec3 ocellus(vec2 q,float jitter,float shift){
    q.x+=jitter;
    q.y*=1.0+.18*q.x;
    float r=length(vec2((q.x+.025)*.82,q.y))+.32*jitter;
    vec3 albedo=mix(vec3(.019,.063,.037),vec3(.15,.25,.041),inside(r/.75,.13));
    albedo=mix(albedo,vec3(.014,.185,.109),inside(r/.686,.042));
    albedo=mix(albedo,vec3(.026,.041,.021),inside(r/.63,.045));
    albedo=mix(albedo,mix(vec3(.38,.129,.027),vec3(.54,.355,.066),shift),inside(r/.59,.045));
    albedo=mix(albedo,vec3(.187,.062,.019),inside(r/.504,.095));
    albedo=mix(albedo,vec3(.006,.053,.072),inside(r/.463,.043));
    vec2 eye=vec2((q.x+.069)*.96,q.y);
    float iris=length(eye);
    albedo=mix(albedo,mix(vec3(.003,.26,.49),vec3(.002,.54,.36),shift),inside(iris/.415,.046));
    albedo=mix(albedo,vec3(.002,.034,.29),inside(iris/.336,.082));
    eye.x+=.042-.127*bell(eye.y/.069)*smoothstep(.038,.21,-eye.x);
    float pupil=length(eye*vec2(1.06,1.0));
    return mix(albedo,vec3(.0028,.0023,.016),inside(pupil/.267,.037));
}

vec3 plume(vec2 p,float t,vec3 bg){
    vec2 q=mat2(.925,-.38,.38,.925)*(p-vec2(.297,.056));
    q.y+=.045*q.x*q.x+SWAY*sin(t+1.6*q.x)+.008*sin(2.0*t+3.0*q.x);
    q.x+=.028*sin(4.7*q.y+.65*q.x)+.012*sin(9.0*q.y+3.0*q.x);
    float y=abs(q.y);
    float cap=.012+.31*smoothstep(-.52,.45,q.x);
    float root=q.x-.99*y*y-.63*(length(vec2(y,cap))-cap);
    float r=length(vec2((q.x+.025)*.82,q.y*(1.0+.18*q.x)));
    float loose=smoothstep(.64,.99,r);
    float wind=.013*sin(7.0*q.x+5.0*y+t)*y;
    float bend=valueNoise(vec2(root*6.0,q.y*4.0));
    float u=root+wind+.026*loose*sin(12.0*q.y+5.0*root)+(.022+.055*loose)*(bend-.5);
    // Barbs spread out below the eye, remaining in growth order.
    float k=max(-u-.62,0.0);
    float f=56.0*(u+.94*k*k/(k+.32));
    float id=floor(f);
    float s=fract(f)-.5;
    vec2 seed=hash22(vec2(id,2));
    float w=mix(.52,.043+.096*seed.x,loose);
    float fray=valueNoise(vec2(id*6.0,9.0*q.y));
    w*=1.0-.38*smoothstep(.63,.97,fray)*smoothstep(.3,.85,r);
    float tip=.77+.49*seed.y+.17*max(-u,0.0);
    float mask=(1.0-smoothstep(w-.035,w+.035,abs(s)))*inside(y/tip,.025)*inside((u+.02)/(.96+.18*seed.x),.012);
    float ridge=clamp(s/(w+.001),-1.0,1.0);
    // Sparse fans of free barbules along detached vanes.
    float fringe=loose*bell(s/.33)*(.5+.5*cos(363.0*q.y-7.0*abs(s)+seed.x*13.0));
    mask=max(mask,fringe*.52*inside(y/tip,.05)*inside(u/.92,.03));
    float grain=.65*valueNoise(vec2(id*3.0,q.y*19.0))+.35*valueNoise(vec2(id*2.0,q.y*59.0));
    float fold=valueNoise(vec2(root*4.6,q.y*3.2));
    float twist=.41*(seed.x-.5)+.33*(grain-.5)+.56*(fold-.5);
    vec2 across=normalize(vec2(1.0,-2.0*q.y-.63*q.y/length(vec2(q.y,cap))));
    vec3 n=normalize(vec3(vec2(.54*q.x,.72*q.y)+across*(twist+.29*ridge)+vec2(.14*sin(t),.11*cos(t+q.x)),1));
    vec3 l=normalize(vec3(1.06*cos(t),.6+.18*sin(t),.65+.32*sin(t)));
    vec3 halfV=normalize(l+vec3(0,0,1));
    vec4 a,b; float c;
    shProjectLambertL2(n,a,b,c);
    float key=max(shEvalL2(l,a,b,c),0.0);
    float fill=max(shEvalL2(normalize(vec3(-.6,-.73,.39)),a,b,c),0.0);
    float shine=max(dot(n,halfV),0.0);
    float shift=smoothstep(.45,1.0,shine);
    float jitter=.035*(seed.y-.5)+.014*(grain-.5)+.019*(fold-.5);
    vec3 dye=ocellus(q,jitter,shift);
    vec3 bronze=mix(vec3(.041,.235,.104),vec3(.53,.28,.049),seed.x*seed.x);
    dye=mix(dye,bronze*(.3+1.23*fray),loose);
    // Paired ranks of hooked barbules and their raised central rib.
    float teeth=.5+.5*cos(6.2831853*(q.y*(87.0+19.0*seed.y)-.53*abs(ridge)+seed.x+grain));
    float rib=bell(ridge*7.0);
    float relief=(.38+1.06*grain)*(.58+.76*seed.y)*(.53+.84*teeth);
    relief*=1.0-.45*smoothstep(.69,1.0,abs(ridge));
    vec3 light=vec3(1.0,.91,.75)*POWER*key+vec3(.22,.35,.54)*fill+.085;
    vec3 col=dye*light*(.55+1.1*shift+2.7*pow(shine,24.0))*relief;
    float spark=pow(shine,52.0)*pow(teeth,3.0)*grain*smoothstep(.12,.65,grain);
    spark*=.065+.935*smoothstep(.018,.18,max(dye.r,max(dye.g,dye.b)));
    col+=spark*(.04+1.15*rib+3.2*dye)*relief;
    col=mix(col,col*vec3(.77,.68,.39)+vec3(.006,.004,.002),.8*rib);
    col+=bronze*loose*bell((ridge-.12)*5.0)*(.18+grain)*(.45+shift);
    col=mix(bg,col,mask);
    float radius=max(0.0,-q.x-.29)*.022;
    float z=q.y/(radius+.0001);
    col*=1.0-.74*bell((q.y+.77*radius)/(1.32*radius+.002))*smoothstep(.0,.004,radius);
    if(abs(z)<1.0 && radius>0.0){
        float crown=sqrt(1.0-z*z);
        float fiber=valueNoise(vec2(q.x*4.0,z*8.0))+.28*valueNoise(vec2(q.x*41.0,z*14.0));
        float gloss=bell((z-.39-.17*cos(t))/.17);
        col=vec3(.56,.32,.097)*(.24+.45*fiber)*(.26+.75*crown+.34*z)+gloss*vec3(.41,.31,.19);
    }
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.0);
    vec3 bg=train(p,t);
    vec3 col=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        // Widen a rotated pixel footprint as the train falls out of focus.
        vec2 grid=(2.0*(vec2(i,j)+.5)/float(AA)-1.0);
        float blur=smoothstep(.58,1.68,length((p-vec2(.25,.06))*vec2(.94,1.18)));
        vec2 offset=mat2(.894,.447,-.447,.894)*grid*(1.0+3.8*blur)/iResolution.y;
        col+=tonemapAgXPunchy(plume(p+offset,t,bg)/(1.0+.33*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
