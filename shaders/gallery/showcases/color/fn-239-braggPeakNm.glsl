#version 300 es
// float braggPeakNm(float periodNm, float n, float cosIncidence) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-239-braggPeakNm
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
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// First-order peak wavelength for a periodic stack in air, using effective index n and layer period in nm.
float braggPeakNm(float periodNm, float n, float cosIncidence) {
    float c = clamp(abs(cosIncidence), 0.0, 1.0);
    return 2.0 * periodNm * sqrt(max(n * n - 1.0 + c * c, 0.0));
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
// ARGUS | train feather, drifting in window light
// @render time=0.04
const float INDEX=1.48;
const float SWAY=0.186;
const float DENSITY=47.0;

float bell(float x){return exp(-x*x);}
float below(float x,float s){return 1.0-smoothstep(-s,s,x);}
vec3 spectral(float nm){
    vec3 v=(nm-vec3(612,536,458))/vec3(40,33,29);
    return exp(-0.5*v*v);
}
// Soft defocused plumage behind the train
vec3 covert(vec2 u,float t){
    vec2 p=rot2(0.35)*(u+vec2(0.02*sin(t),0.0));
    float b=p.y-0.31*p.x+0.39*p.x*p.x;
    float f=gradientNoise(vec2(p.x*1.7,b*16.0));
    float g=gradientNoise(vec2(p.x*0.7,b*3.5));
    vec3 c=mix(vec3(0.002,0.007,0.012),vec3(0.039,0.054,0.024),smoothstep(-0.2,0.72,g));
    return c*(0.52+0.33*f)*smoothstep(0.65,1.9,length(u));
}
vec3 feather(vec2 uv,float t){
    vec2 p=rot2(1.21)*(uv-vec2(0.31,0.065))*1.075;
    p.x+=0.025*sin(2.3*p.y-t)+0.054*p.y*p.y;
    p.y+=0.014*cos(t);
    float x=abs(p.x), y=p.y;
    float side=sign(p.x);
    float z=max(y+0.24,0.0);
    float arch=length(vec2(x,0.92*z));
    float b=arch-0.44*y;
    // Continuous crown coordinate with the split hidden under the shaft
    float s=side*((b-0.1056)*1.55*atan(x,0.92*z+0.00001)-min(y+0.24,0.0)*2.08);
    float drift=gradientNoise(vec2(3.6*p.x,4.8*y));
    float fringe=smoothstep(0.68,1.1,b);
    float split=gradientNoise(vec2(b*14.0,1.6*y+p.x*2.0));
    float row=b*DENSITY+split*(0.58+0.84*fringe)+0.075*sin(13.0*s+9.0*b)+0.41*drift+0.039*gradientNoise(vec2(17.0*s,b*13.0));
    float id=floor(row);
    vec3 h=hash32(vec2(id,7.0));
    float v=fract(row)-0.5;
    float tip=smoothstep(0.76,1.21,b+0.23*h.y+0.13*split);
    float width=0.482-0.29*tip-0.074*h.x+0.056*gradientNoise(vec2(16.0*s,id));
    float f=v/width;
    float strand=below(abs(v)-width,0.082);
    // Hooklets grow diagonally from both sides of each ramus
    float growth=gradientNoise(vec2(s*25.0,id+3.0));
    float along=s*(66.0+16.0*h.x)+(0.76+0.36*growth)*abs(f)+0.42*growth+0.25*drift;
    float tooth=0.5+0.5*cos(TAU*along);
    float barb=gradientNoise(vec2(along,id*6.0));
    float patchiness=gradientNoise(vec2(s*12.0,id*6.0));
    float cut=0.056*patchiness+0.038*(h.x-0.5)+0.022*barb;
    float r=length(vec2(p.x*(1.12-0.17*y),y))+cut;
    float heart=length(vec2(p.x*1.04,y+0.028-0.158*bell(10.0*x)))+cut*0.42;
    float eye=below(heart-0.27,0.023);
    float blue=below(r-0.44,0.012);
    float jade=below(r-0.525,0.015);
    float gold=below(r-0.73,0.022);
    float border=bell((r-0.781)/0.036);
    // Local effective stack spacing in nm, from mantle to eye
    float period=mix(180.0,205.0,border);
    period=mix(period,211.0,gold);
    period=mix(period,184.0,jade);
    period=mix(period,171.0,blue);
    period=mix(period,157.0,eye);
    float bend=SWAY*sin(t-0.78*y)+0.31*p.x+0.115*sin(5.0*y+3.0*p.x)+0.14*drift;
    float incidence=0.48+bend+0.24*(h.y-0.5)+0.1*patchiness+0.033*f;
    // Incidence measured in air against the flexing local stack normal
    float peak=braggPeakNm(period+3.5*barb+2.3*patchiness,INDEX,cos(incidence));
    float softbox=bell((incidence-0.48)/0.28);
    float glint=bell((incidence-0.49+0.21*barb+0.064*f)/0.058);
    float dif=0.09+1.22*bell((uv.x-0.52*uv.y-0.14)/0.84);
    vec3 pigment=mix(vec3(0.021,0.019,0.012),vec3(0.22,0.106,0.029),gold-jade);
    vec3 col=pigment+spectral(peak)*(0.022+0.24*softbox+2.4*glint);
    col*=mix(0.44,1.17,blue+0.45*(1.0-gold));
    col*=1.0-0.984*eye;
    col*=1.0-0.81*bell((r-0.525)/0.018)-0.85*bell((r-0.735)/0.023);
    col*=0.92+0.65*barb+0.38*patchiness-0.48*tooth;
    col*=0.26+0.74*below(abs(f)-0.79,0.39);
    // Narrow warm reflection along the convex central rib
    col=mix(col,vec3(0.044,0.019,0.006)*(0.14+h.z),bell(f*6.5)*0.70);
    col+=vec3(1.0,0.76,0.42)*bell((f+0.11)*10.0)*(0.009+0.31*glint)*h.z;
    // Glints confined to individual barbule facets, suppressed in the melanin core
    float facet=bell((barb+0.35*patchiness+1.8*(incidence-0.44))*9.0);
    col+=vec3(0.84,0.91,1.0)*facet*glint*tooth*tooth*0.43*(1.0-eye);
    col*=dif*(0.52+0.90*h.z)*(1.0-0.87*eye);
    col+=vec3(0.001,0.002,0.008)*eye;
    col*=1.0-0.8*bell((y+0.24)*11.0)*bell(10.0*x);
    col=max(col,vec3(0));
    vec3 bg=covert(uv,t);
    float cover=below(b-1.05-0.19*split-0.22*h.x,0.065);
    vec3 c=mix(bg,col,cover*strand);
    float shaft=0.017*max(0.0,-y-0.24);
    c*=1.0-0.8*below(abs(p.x-0.48*shaft)-shaft-0.007,0.021)*below(y+0.21,0.06);
    float w=p.x/max(0.001,shaft);
    vec3 stem=vec3(0.18,0.082,0.027)*(0.18+0.81*bell((w+0.32)*1.8)+1.4*bell((w+0.51)*7.0));
    stem*=dif*(0.85+0.35*gradientNoise(vec2(w*6.0,7.0*y))+0.23*gradientNoise(vec2(w*17.0,33.0*y)));
    return mix(c,stem,below(x-shaft,0.002)*below(y+0.24,0.03));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 rgb=vec3(0);
    for(int i=0;i<24;i++){
        vec2 screen=(2.0*fragCoord-iResolution.xy)/iResolution.y;
        float coc=1.0+3.1*smoothstep(0.57,1.68,abs(screen.x-0.24+screen.y*0.59));
        vec2 offset=(fract(vec2(0.75487767,0.56984029)*(float(i)+0.5))-0.5)*coc;
        vec2 p=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        rgb+=tonemapAgX(feather(p,TAU*fract(iTime/3.0))*1.95)/24.0;
    }
    fragColor=vec4(linearToSrgb(rgb)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
