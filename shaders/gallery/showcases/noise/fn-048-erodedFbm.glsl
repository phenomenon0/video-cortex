#version 300 es
// float erodedFbm(vec2 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-048-erodedFbm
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
// Skerries | flood tide on a volcanic headland
// @render time=1.2
#define DEBUG_MODE 0 // 1 bed elevation | 2 normal | 3 foam | 5 shadow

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
// Terrain fBm where each octave is damped by the accumulated slope, so detail settles in valleys and steep slopes stay smooth. This gives an eroded look without simulation.
float erodedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float h = 0.0, amp = 0.5;
    vec2 slope = vec2(0.0);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        vec3 n = gradientNoiseD(p);
        slope += n.yz;
        h += amp * n.x / (1.0 + dot(slope, slope));
        amp *= 0.5;
        p = 2.0 * (octaveRotation * p);
    }
    return 2.0 * h;
}
// Perlin's turbulence: fBm of |noise|. The absolute value folds every zero crossing into a sharp crease, at every scale.
float turbulence(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * abs(gradientNoise(p));
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);   // |2D gradient noise| <= sqrt(2)/2
}
float turbulence(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * min(abs(gradientNoise(p)), 1.0);
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float RELIEF = 0.22;
const float SURGE = 0.026;
const vec3 SUN = normalize(vec3(0.58,0.72,0.58));
const vec3 EYE = vec3(0.0,-0.6,0.8);

float shore(vec2 p) {
    float mainland=p.x+0.91-0.36*p.y+0.2*sin(4.7*p.y);
    vec2 q=p-vec2(0.23,-0.04);
    q.x-=0.34*q.y;
    float needle=length(q*vec2(1.22,0.85))-0.405;
    float reef=length((p-vec2(0.74,-0.61))*vec2(1.0,1.36))-0.18;
    return min(mainland,min(needle,reef));
}

// Cut a shelf into the softer beds. The same rock extends below the surge.
float bed(vec2 p) {
    float d=shore(p);
    float r=erodedFbm(p*3.3+3.45,7);
    float face=d-0.32*r;
    return RELIEF*r - 0.31*max(-0.60,d)+0.23*smoothstep(0.01,0.21,-face)
         -0.124*smoothstep(0.095,0.45,face);
}
float visibility(vec3 p,float offset) {
    float v=1.0;
    float s=0.005+0.009*offset;
    for(int i=0;i<128;i++){
        vec3 q=p+s*SUN;
        v=min(v,smoothstep(-0.13,0.14,(q.z-bed(q.xy)+0.004)/s));
        if(v<0.001 || q.z>0.73) break;
        s+=0.009;
    }
    return v;
}
float wave(vec2 p,float t) {
    return 12.0*dot(p,vec2(1.0,0.28))+t+1.25*gradientNoise(p*2.4)+3.0*shore(p);
}
float seaLevel(vec2 p,float t) {
    float a=wave(p,t);
    return SURGE*(sin(a)-0.21*cos(2.0*a)+0.26*sin(22.0*p.x-8.0*p.y+2.0*t));
}
vec3 cliff(vec3 p,vec3 n,float shade){
    vec2 uv=vec2(p.x+0.57*p.y,p.z-0.18*p.x+0.09*p.y);
    float joint=fbm(uv*vec2(38,7),3);
    uv.y+=0.012*joint+0.008*gradientNoise(uv*31.0);
    float layer=0.82*fbm(uv*vec2(7,59),3)+0.42*joint;
    float crack=1.0-smoothstep(0.01,0.095,abs(gradientNoise(uv*vec2(17,4)+joint*0.25)));
    float grit=fbm(p.xy*83.0+32.0*p.z,3);
    float wet=1.0-smoothstep(0.02,0.12,p.z+grit*0.045);
    vec3 basalt=mix(vec3(0.042,0.039,0.04),vec3(0.29,0.22,0.17),
        smoothstep(-0.28,0.55,layer+0.58*grit-0.24*crack));
    float moss=smoothstep(0.24,0.35,p.z+0.1*grit)*smoothstep(0.49,0.86,n.z);
    vec3 turf=mix(vec3(0.064,0.081,0.014),vec3(0.42,0.226,0.037),
        smoothstep(-0.3,0.32,fbm(p.xy*9.0,4)+grit));
    vec3 base=mix(basalt,turf,moss)*(1.0-0.65*wet);
    float spec=pow(max(dot(n,normalize(SUN+EYE)),0.0),35.0);
    vec3 key=vec3(3.8,2.94,1.94)*shade;
    // Occlusion under ledges and cool light returned by the surf.
    vec2 side=n.xy*0.054;
    float openSky=0.46+0.54*smoothstep(-0.045,0.035,p.z-bed(p.xy+side));
    vec3 bounce=vec3(0.038,0.123,0.132)*(1.0-n.z)*exp(-6.0*p.z);
    return base*(bounce+key*max(dot(n,SUN),0.0)+vec3(0.22,0.31,0.42)*openSky*(0.56+0.44*n.z))
         +key*spec*(0.05+0.52*wet);
}
vec3 sea(vec2 p,float z,float shade,float t){
    float a=wave(p,t);
    vec2 orbit=vec2(cos(a),sin(a));
    vec2 q=p+0.014*orbit;
    vec2 warp=vec2(fbm(q*5.0,4),fbm(q*6.0+17.0,4));
    q+=0.047*warp;
    vec2 slope=gradientNoiseD(q*vec2(17,9)).yz*0.112
              +gradientNoiseD(q*vec2(49,21)+orbit*0.12).yz*0.067
              +gradientNoiseD(q*vec2(94,58)).yz*0.042;
    slope+=vec2(0.081,0.025)*(cos(a)+0.4*sin(2.0*a));
    vec3 n=normalize(vec3(-slope,1));
    float h=bed(p+0.012*slope);
    float depth=max(z-h,0.0);
    float turbulence=fbm(14.0*q,5);
    float fine=fbm(65.0*q,3);
    // Strand widths decay into thin filaments of spent foam.
    float curl=abs(gradientNoise(q*23.0+warp*0.42));
    float veil=1.0-smoothstep(0.0,0.14,curl+0.24*fine);
    float foamDepth=depth+0.12*turbulence+0.081*fine-0.041*sin(a);
    float foam=1.0-smoothstep(-0.026,0.081,foamDepth);
    foam+= (1.0-foam)*(0.18+0.65*veil)*(1.0-smoothstep(0.012,0.182,foamDepth));
    foam=mix(foam,0.89,0.79*(1.0-smoothstep(0.0,0.023,depth)));
    vec3 blue=mix(vec3(0.006,0.245,0.21),vec3(0.001,0.017,0.032),
        smoothstep(0.014,0.40,depth+0.1*turbulence));
    vec3 refl=reflect(-EYE,n);
    float fresnel=0.022+0.978*pow(clamp(1.0-dot(n,EYE),0.0,1.0),5.0);
    vec3 water=blue*(0.18+0.91*shade)*(1.0+0.56*warp.x+0.37*turbulence);
    water+=fresnel*vec3(0.53,0.8,1.05)*(0.46+2.0*max(0.0,1.0-refl.z));
    water+=vec3(1.7,1.4,1.1)*shade*pow(max(0.0,dot(refl,SUN)),65.0);
    vec3 white=(vec3(0.13,0.21,0.3)+shade*vec3(1.5,1.31,1.12))
        *(0.77+0.63*fine+0.43*turbulence+0.46*n.x);
#if DEBUG_MODE == 3
    return vec3(foam);
#endif
    return mix(water,white,foam);
}
vec3 coastView(vec2 uv,float t,float offset){
    vec2 base=uv*vec2(1.0,1.25);
    float level=seaLevel(base,t);
    for(int i=0;i<3;i++) level=seaLevel(base+vec2(0,-0.75*level),t);
    // Descend from the rock envelope along the orthographic sightline.
    float z=0.73;
    float hi=z;
    for(int i=0;i<112;i++){
        float gap=z-bed(base-vec2(0,0.75*z));
        if(gap<0.0 || z<=level)break;
        hi=z;
        z=max(level,z-max(0.0025,0.21*gap));
    }
    bool dry=z>level;
    if(dry){
        for(int i=0;i<6;i++){
            float mid=(z+hi)*0.5;
            if(mid>bed(base-vec2(0,0.75*mid)))hi=mid;
            else z=mid;
        }
    }
    vec3 p=vec3(base-vec2(0,0.75*z),z);
    float shade=visibility(p,offset);
#if DEBUG_MODE == 1
    return vec3(bed(base)+0.42);
#elif DEBUG_MODE == 5
    return vec3(shade);
#endif
    if(!dry)return sea(p.xy,z,shade,t);
    vec2 e=vec2(0.003,0);
    vec3 n=normalize(vec3(bed(p.xy-e.xy)-bed(p.xy+e.xy),
                          bed(p.xy-e.yx)-bed(p.xy+e.yx),2.0*e.x));
#if DEBUG_MODE == 2
    return 0.5+0.5*n;
#endif
    return cliff(p,n,shade);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.0);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 ofs=vec2(0.25,0.75);
        if(i==1)ofs=vec2(-0.75,0.25);
        if(i==2)ofs=vec2(-0.25,-0.75);
        if(i==3)ofs=vec2(0.75,-0.25);
        c+=0.25*tonemapAgX(coastView(uv+ofs/iResolution.y,t,0.25*float(i))*(1.42-0.11*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
