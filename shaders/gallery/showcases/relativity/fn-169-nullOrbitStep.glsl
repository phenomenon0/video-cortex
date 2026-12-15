#version 300 es
// vec2 nullOrbitStep(vec2 state, float angle) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/relativity/fn-169-nullOrbitStep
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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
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
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: relativity ----
// Derivative of (u, du/dphi), where u = Schwarzschild radius / ray radius. phi is the orbital angle in radians.
vec2 nullOrbitRate(vec2 state) {
    return vec2(state.y, 1.5 * state.x * state.x - state.x);
}
// Advance a null geodesic by a fixed orbital angle with fourth-order Runge-Kutta.
vec2 nullOrbitStep(vec2 state, float angle) {
    vec2 a = nullOrbitRate(state);
    vec2 b = nullOrbitRate(state + 0.5 * angle * a);
    vec2 c = nullOrbitRate(state + 0.5 * angle * b);
    vec2 d = nullOrbitRate(state + angle * c);
    return state + (angle / 6.0) * (a + 2.0 * b + 2.0 * c + d);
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
// Second light | A grazing conjunction in a crowded stellar nursery.
// @render time=0.22
const float STEP_ANGLE = 0.055;
const float SHELL = 14.0;
const float RADIUS = 2.58;
const float FIELD = 9.25;
const int SAMPLES = 4; // 2 or 4

vec3 pinpoints(vec2 uv, float scale, float keep) {
    vec2 p=uv*scale;
    vec3 id=hash32(floor(p));
    vec2 x=fract(p)-0.23-0.54*id.xy;
    float r2=dot(x,x);
    float power=smoothstep(keep,1.0,id.z);
    return mix(vec3(0.47,0.7,1.0),vec3(1.0,0.67,0.36),id.x)
        *power*power*(exp(-150.0*r2)+0.042*exp(-22.0*r2));
}

// Direction at null infinity. Project the back sky onto a tangent chart.
vec3 nursery(vec3 v) {
    vec2 uv=v.xy/max(0.5,-v.z);
    float dust=fbm(uv*7.0,6,2.12,0.58);
    float w=uv.y+0.54*uv.x-0.073+0.055*dust;
    float lane=exp(-abs(w)*18.0);
    float edge=abs(w+0.025*dust);
    float smoke=fbm(uv*45.0+2.4*dust,5,2.04,0.63);
    float gas=lane*exp(3.5*dust+1.9*smoke)*smoothstep(0.0,0.027,edge);
    vec3 clouds=vec3(0.002,0.004,0.008)*exp(1.9*dust)
             +mix(vec3(0.008,0.04,0.062),vec3(0.14,0.071,0.038),smoothstep(0.17,0.7,dust+0.25*smoke))*gas;
    vec3 stars=pinpoints(uv,96.0,0.94)*2.2+pinpoints(uv,255.0,0.82)*0.45;
    return vec3(0.0008,0.0015,0.003)+smoothstep(0.76,0.97,-v.z)
          *(clouds+stars*(0.29+lane));
}

// A bundle of magnetic loops anchored at two points on the limb.
float arch(vec2 q,vec2 pole,float span,float t) {
    vec2 x=vec2(dot(q,vec2(-pole.y,pole.x)),dot(q,pole)-0.94)/span;
    if(length(x)>2.1) return 0.0;
    x.x+=0.32*x.y*x.y;
    x.y*=0.83+0.08*cos(t);
    float a=atan(x.y,x.x+0.00001);
    float ripple=fbm(x*4.0+0.28*vec2(cos(t),sin(t)),4);
    float r=length(x)+0.113*ripple;
    float thread=valueNoise(vec2(23.0*r,1.7*a));
    float envelope=exp(-9.0*abs(r-0.92))+0.4*exp(-15.0*abs(r-0.64));
    return envelope*(0.09+thread*thread*2.7)*exp(0.8*sin(4.0*a-2.0*t)+ripple);
}

vec3 furnace(vec2 q,float t) {
    float r=length(q);
    vec2 dir=q/max(r,0.0001);
    vec2 cycle=vec2(cos(t),sin(t));
    float h=max(r-1.0,0.0);
    float wind=fbm(dir*5.0+0.45*cycle+h,5,2.1,0.67);
    float plume=fbm(dir*36.0+wind+cycle*0.5+h*3.0,4);
    float haze=exp(-4.6*h+1.9*wind+0.65*plume);
    float loops=arch(q,vec2(0.8,0.6),0.39,t)
               +0.6*arch(q,vec2(-0.6,-0.8),0.19,t+2.0);
    float fringe=exp(-40.0*h+1.4*plume);
    vec3 fire=vec3(1.0,0.116,0.012);
    vec3 color=fire*(0.18*haze+0.73*fringe+5.3*loops+0.029*exp(-1.4*h));
    if(r<1.0) {
        float mu=sqrt(1.0-r*r);
        vec2 u=q*(1.0+0.23*(1.0-mu))+mu*0.07*cycle;
        float eddy=fbm(u*4.5+cycle*0.13,5,2.1,0.63);
        vec2 flow=u+0.04*vec2(eddy,gradientNoise(u*7.0+cycle*0.2));
        float cells=voronoi(flow*27.0,0.95).x;
        float gas=fbm(flow*15.0,4,2.15,0.67);
        float spots=length(flow-vec2(0.17,0.12))+gas*0.064;
        spots=min(spots,length(flow-vec2(-0.05,0.21))*1.55+gas*0.08);
        float heat=exp(2.25*eddy+gas*1.18-1.30*cells);
        heat*=0.012+smoothstep(0.048,0.139,spots);
        // Faculae around the cooler magnetic complex.
        float plage=exp(-6.0*abs(spots-0.19))*smoothstep(-0.25,0.4,gas);
        float flux=(0.105+mu)*heat*(0.84+2.6*plage);
        color=vec3(5.8,0.82,0.045)*flux+vec3(1.4,0.99,0.53)*flux*flux
             +fire*(0.25+0.35*loops)*exp(-26.0*(1.0-r));
    }
    return color;
}

vec3 transit(vec2 p,float t,bool winding) {
    float b=max(length(p),0.0001);
    vec2 axis=p/b;
    vec2 s=vec2(0.0,1.0/b);
    vec3 glow=vec3(0.0);
    if(!winding && b<2.61) return glow;
    for(int i=0;i<254;i++) {
        vec2 n=nullOrbitStep(s,STEP_ANGLE);
        if(n.x>=1.0) break;
        // The source is on the outgoing branch of a finite spherical screen.
        if(n.x<1.0/SHELL && s.x>=1.0/SHELL) {
            float a=STEP_ANGLE*(float(i)+(s.x-1.0/SHELL)/(s.x-n.x));
            vec3 v=vec3(axis*sin(a),cos(a));
            vec2 pos=vec2(2.86+0.83*cos(t),1.53*sin(t)+0.55);
            vec3 center=normalize(vec3(pos,-SHELL));
            vec3 east=normalize(vec3(-center.z,0.0,center.x));
            vec2 q=vec2(dot(v,east),dot(v,cross(east,center)))*SHELL/RADIUS;
            if(dot(v,center)>0.7) {
                // Only the disk-averaged radiance survives at this scale.
                if(winding) {
                    float edge=1.0-smoothstep(0.90,1.10,length(q));
                    float mu=sqrt(max(0.0,1.0-dot(q,q)));
                    return vec3(4.9,1.18,0.26)*edge*(0.27+mu);
                }
                glow=furnace(q,t)*smoothstep(0.70,0.83,dot(v,center));
                if(length(q)<1.0) return glow;
            }
        }
        if(n.x<=0.0) {
            float a=STEP_ANGLE*(float(i)+s.x/(s.x-n.x));
            if(winding) return glow;
            return glow+nursery(vec3(axis*sin(a),cos(a)));
        }
        s=n;
    }
    return glow;
}
// The next image winds once more around the hole. Its width at this
// alignment is much smaller than a pixel. Integrate in impact parameter
// over the narrow band where the outgoing crossing is near 3*pi.
vec3 fineImage(vec2 p,float t) {
    float b=length(p);
    float sigma=0.65*2.0*FIELD/iResolution.y;
    if(abs(b-2.601)>4.0*sigma+0.003) return vec3(0.0);
    vec3 sum=vec3(0.0);
    const float db=0.004/24.0;
    for(int k=0;k<24;k++) {
        float r=2.5995+db*(float(k)+0.5);
        float x=(r-b)/sigma;
        sum+=transit(p*(r/max(b,0.0001)),t,true)*exp(-0.5*x*x);
    }
    return sum*(0.3989423*db/sigma);
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    float t=2.0*PI*mod(iTime,3.0)/3.0;
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec2 center=FIELD*uv-vec2(1.32,0.12);
    vec3 fine=fineImage(center,t);
    vec3 sum=vec3(0.0);
    const vec2 taps[4]=vec2[4](vec2(-0.375,0.125),vec2(0.375,-0.125),
                               vec2(0.125,0.375),vec2(-0.125,-0.375));
    for(int i=0;i<SAMPLES;i++) {
        vec2 p=center+2.0*FIELD*taps[i]/iResolution.y;
        vec3 c=transit(p,t,false)+fine;
        // Broad veiling glare on the side of the larger image.
        vec2 flare=p-vec2(6.0,1.1+2.6*sin(t));
        c+=vec3(0.036,0.007,0.001)*exp(-0.051*dot(flare,flare));
        sum+=tonemapAgX(c/(1.0+0.26*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
