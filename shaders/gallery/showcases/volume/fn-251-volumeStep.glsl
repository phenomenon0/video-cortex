#version 300 es
// void volumeStep(inout vec3 radiance, inout vec3 transmittance, vec3 sigmaT, vec3 inScatter, float ds) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-251-volumeStep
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
// Chrysalis — a variable star behind an expanding bipolar outflow
// @render time=0.25
// @variant DEBUG_MODE=5
#define DEBUG_MODE 0 // 5 RGB opacity

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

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
// One energy-conserving step of volume integration. sigmaT is extinction per unit length (RGB for tinted media), inScatter is in-scattered radiance at this point (including sigmaS, phase and light), ds is step length. Accumulates into radiance and transmittance. At zero extinction the source contributes inScatter * ds.
void volumeStep(inout vec3 radiance, inout vec3 transmittance, vec3 sigmaT, vec3 inScatter, float ds) {
    vec3 tau = sigmaT * ds;
    vec3 stepT = exp(-tau);
    // (1 - exp(-x)) / x loses precision near zero. Use its Taylor limit per channel.
    vec3 x = min(tau, vec3(0.05));
    vec3 thin = 1.0 + x * (x * (1.0 / 6.0 - x / 24.0) - 0.5);
    vec3 weight = mix(thin, (1.0 - stepT) / max(tau, vec3(0.05)), step(vec3(0.05), tau));
    radiance += transmittance * inScatter * (ds * weight);
    transmittance *= stepT;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const int SAMPLES = 288;
const float DUST = 1.0;
const float ECHO = 0.82;

float bell(float x) { return exp(-x*x); }
float turbulence(vec3 p) {
    const mat3 m = mat3(0.0,0.8,0.6,-0.8,0.36,-0.48,-0.6,-0.48,0.64);
    float sum = 0.0, weight = 1.0;
    for(int i=0;i<5;i++){
        sum += weight*(valueNoise(p)-0.5);
        p = m*p*2.09+7.1;
        weight *= 0.64;
    }
    return sum;
}
vec3 stars(vec2 p, float scale, float seed) {
    vec2 g = p * scale + seed;
    vec3 h = hash32(floor(g));
    vec2 d = (fract(g)-0.19-0.62*h.xy)/scale;
    float r = length(d);
    float b = pow(h.z,18.0);
    float w = max(0.0023,1.28/iResolution.y);
    b *= min(1.0,0.0025/w);
    return mix(vec3(0.44,0.68,1.0),vec3(1.0,0.67,0.36),h.x) *
        b * (bell(r/w)*1.5 + 0.026*bell(r/0.008));
}
float pulse(float phase) {
    float peak = 0.5+0.5*cos(phase);
    return 1.0+ECHO*(2.5*peak*peak*peak-0.7);
}
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = (2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec2 q = mat2(0.979,-0.204,0.204,0.979)*uv*1.065;
    float t = 6.2831853*fract(iTime/3.0);
    vec3 L = vec3(0.0), T = vec3(1.0);
    float ds = 2.0/float(SAMPLES);
    float jitter = 0.3+0.4*hash12(fragCoord);
    for(int i=0;i<SAMPLES;i++){
        float z = (float(i)+jitter)*ds-1.0;
        vec3 p = vec3(q.x*0.966+z*0.259,q.y,z*0.966-q.x*0.259);
        float d = length(p);
        float x = abs(p.x);
        // Precession gently offsets successive ejections.
        p.y -= 0.095*p.x*sin(3.8*x+0.4);
        float r = length(p.yz);
        if(x>1.75 || r>0.86) continue;
        vec3 dir = p/max(d,0.08);
        float n = turbulence(p*5.1+3.1);
        float f = turbulence(dir*(5.0+6.0*smoothstep(0.1,0.55,d))+0.31*n+1.2*p);
        float knots = turbulence(p*23.0+0.52*f);
        // Flaring outer wall and a nested pair of closed shock fronts.
        float shape = 0.045+0.49*sin(1.68*x);
        float u = r/shape - 0.17*n - 0.18*f;
        float edge = bell((u-1.0)*(9.0+13.0*smoothstep(0.15,0.62,d)));
        float plume = bell((u-0.79)*3.8);
        float fall = 1.0-smoothstep(0.96,1.59,x+0.28*f+0.22*n);
        float front = length(vec2((x-0.57)*1.78,r*3.26))-0.16*n-0.12*f-0.044*knots;
        float arcs = bell((front-1.0)*24.0)+0.42*bell((front-0.84)*33.0);
        float density = exp(3.0*knots+2.0*f+1.4*n);
        float gas = (edge+0.1*plume)*density*fall;
        float dust = DUST*32.0*bell((p.x+0.068*n)/0.054)*bell((r-0.24)/0.15)*exp(3.6*n+1.6*knots);
        // Dense inclusions extinguish background filaments preferentially in blue.
        dust += DUST*54.0*plume*fall*smoothstep(0.32,0.95,knots-0.63*n-0.38*f);
        // Observer at negative z sees an excess light path of d + z.
        float wave = pulse(t-5.2*(d+z));
        vec3 light = mix(vec3(0.06,0.68,1.0),vec3(1.0,0.24,0.054),smoothstep(0.04,0.67,x+0.32*f+0.29*n));
        float shadow = smoothstep(-0.32,0.18,f+0.36*n);
        vec3 source = gas*light*(0.07+shadow*wave)*2.5;
        source += arcs*exp(2.2*knots-1.7*n)*vec3(0.025,0.5,0.98)*0.74*pulse(t-5.2*(d+z)-0.55);
        source += dust*vec3(0.0021,0.00061,0.00014)*wave;
        source /= 0.13+d*d;
        if(i==SAMPLES/2) {
            source += vec3(240.0)*pulse(t)*bell(length(q)/0.01)/ds;
        }
        volumeStep(L,T,gas*2.3+dust*vec3(0.56,0.93,1.4),source,ds);
    }
    vec3 sky = vec3(0.0008,0.0013,0.003)+stars(uv,10.0,11.0)+stars(uv,33.0,29.0)*0.12;
    vec3 col = L + T*sky;
    float rad = length(q);
    col += vec3(1.0,0.55,0.23)*pulse(t)*(2.3*bell(rad/0.031)+0.21*bell(rad/0.094)
        +1.65*bell(min(abs(uv.x),abs(uv.y))/0.0029)*bell(rad/0.17));
#if DEBUG_MODE == 5
    col = 1.0-T;
#endif
    fragColor = vec4(linearToSrgb(tonemapAgX(col))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
