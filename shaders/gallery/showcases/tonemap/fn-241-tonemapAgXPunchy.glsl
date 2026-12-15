#version 300 es
// vec3 tonemapAgXPunchy(vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/tonemap/fn-241-tonemapAgXPunchy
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
// Canopy jewel — dorsal macro
// @render time=1.2
#define EXPOSURE 1.15
#define AA 3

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
const float tauJ=6.2831853;
float bellJ(float x){ return exp(-x*x); }
float coverJ(float d){return 1.0-smoothstep(-0.002,0.002,d);}
mat2 spinJ(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Out-of-focus layers of leaves and holes in the canopy.
vec3 grove(vec2 p,float t){
    vec2 q=spinJ(.65)*p+.024*vec2(cos(t),sin(t));
    float l=fbm(q*vec2(1.8,.72)+3.7,4);
    float sun=bellJ((p.x+1.17)*.92)*bellJ(p.y-.82);
    vec3 c=mix(vec3(.002,.027,.042),vec3(.21,.53,.074),smoothstep(.36,.86,l));
    c*=.48+sun*2.5;
    for(int i=0;i<5;i++){
        float z=float(i);
        vec2 g=q*(1.22+.54*z)+13.4*z+.02*z*sin(t+.71*z);
        for(int j=0;j<4;j++){
        vec2 id=floor(g-.5)+vec2(j%2,j/2);
        vec2 h=hash22(id);
        float d=length(g-id-.21-.58*h)-.073-.163*h.x;
        float blur=.145-.017*z;
        float glint=(1.-smoothstep(-blur,blur,d))+.15*bellJ(d/blur)*(1.-smoothstep(blur,1.11*blur,d));
        c+=mix(vec3(.055,.31,.23),vec3(4.,2.2,.48),sun)*pow(h.y,3.)*glint;
        }
    }
    return c+vec3(.56,.28,.069)*sun*sun;
}
// Sloping bark. Lower limbs of the insect meet the crest.
float twigY(float x){return .19*x-.056+.031*sin(6.*x)+.007*sin(14.*x);}
vec3 perch(vec3 bg,vec2 p,float flap){
    float y=p.y-twigY(p.x);
    float w=.087-.012*p.x+.018*sin(5.*p.x);
    float blur=.003+.068*smoothstep(.52,1.9,abs(p.x));
    if(abs(y)>w+.17)return bg;
    vec2 uv=vec2(p.x,y)*vec2(5.,37.);
    float knots=fbm(uv*.73,3);
    float f=fbm(uv*3.+2.*knots,3);
    float moss=smoothstep(.46,.76,fbm(p*13.,4)+.2*y/w);
    float focus=bellJ(blur*44.);
    moss=mix(.22,moss,focus);
    f=mix(.53,f,focus);
    knots=mix(.5,knots,focus);
    float h=y/(w+.052*moss+.032*(f-.5));
    float sun=max(0.,.59*sqrt(max(0.,1.-h*h))+.83*min(1.,h));
    vec3 c=mix(vec3(.28,.104,.037)*(.25+1.6*f*f),vec3(.33,.47,.032)*(.25+2.*knots*f),moss);
    float shadow=smoothstep(.82,1.68,abs(p.x)/cos(flap));
    c*=.5+.45*valueNoise(vec2(p.x*6.,y*13.));
    c=mix(c,vec3(.063,.036,.019),.35*(1.-focus));
    c*= (.15+sun*(.27+.93*shadow))*(1.-.9*bellJ(p.x*6.));
    return mix(bg,c,1.-smoothstep(-blur,blur,(abs(h)-1.)*w));
}
// Veins split out of a central closed cell. Pigment and scales stay in wing space.
vec3 wingJ(vec3 bg,vec2 p,float flap,float side,bool fore){
    p.x/=cos(flap);
    p.y-=.042*p.x*sin(flap);
    float a=atan(p.y,max(.000001,p.x));
    float r=length(p);
    float u=fore?(a+.32)/1.065:(a+1.57)/1.79;
    if(u<=0. || u>=1.)return bg;
    float v=u*(fore?10.:12.)+.24*sin(7.*u+2.*r)+.18*sin(16.*u-3.*r);
    float k=abs(fract(v)-.5);
    float extent=fore? (1.03+.68*smoothstep(.0,.87,u))*pow(4.*u*(1.-u),.245):
        ( .89+.27*u)*pow(4.*u*(1.-u),.27);
    extent+=(fore?.009:.023)*cos(tauJ*(v-.5))+.011*sin(26.*u);
    float edge=extent-r;
    if(edge<-.008)return bg;
    float s=r/max(.001,extent);
    vec2 uv=vec2(r,a*r);
    float clump=fbm(uv*vec2(18.,45.),3);
    float dust=valueNoise(p*170.);
    edge+=.009*(dust-.5);
    float scaleRow=r*109.+.4*clump;
    vec2 scaleUV=vec2(scaleRow,a*98.+.5*mod(floor(scaleRow),2.));
    float tile=hash12(floor(scaleUV));
    float scales=.62+.43*tile+.34*clump+.11*cos(scaleRow*tauJ);
    float grain=.053*(clump-.5)+.034*(tile-.5);
    float cell=length(vec2((u-.55)*4.,(r-(fore?.34:.24))*(fore?3.3:4.8)))-1.;
    float vein=min(abs(cell)*.18,max(-cell*.18,(.5-k)*r*.118));
    float branchStart=.69+.12*sin(11.*u);
    float fork=abs(1.-fract(v)-.5*smoothstep(branchStart,branchStart+.17,s))*r*.12;
    vein=min(vein,max(fork,branchStart-s));
    vec3 ink=vec3(.018,.016,.023)*(.55+1.4*clump);
    float tilt=flap-.39+side*.19+.068*sin(15.*u+2.*r)+.22*(s-.5);
    float sheen=bellJ(tilt*4.6);
    vec3 dye=mix(vec3(.033,.018,.46),vec3(.002,.67,1.23),smoothstep(.08,.55,s+.18*sheen+grain));
    dye*=.29+2.5*sheen;
    float band=s+.102*k*k+grain+.043*sin(7.*u);
    if(fore){
        float amber=smoothstep(.44,.485,band+.2*u);
        dye=mix(dye,mix(vec3(1.23,.058,.002),vec3(2.,.76,.024),smoothstep(.41,.8,band+grain))*(.88-side*.38+sheen),amber);
    }
    vec3 c=mix(dye,ink,smoothstep(.636,.697,band));
    float mark=length(vec2((s-.806-.022*sin(9.*u))*1.33,k*.19))-.043-.013*sin(21.*u);
    c=mix(c,vec3(1.42,1.15,.68),coverJ(mark+grain*.4));
    float fringe=length(vec2((edge-.042)*.72,k*.136))-.014;
    c=mix(c,fore?vec3(.9,.55,.2):vec3(.1,.57,.8),coverJ(fringe+grain*.32)*smoothstep(.86,.92,s));
    c=mix(c,ink,coverJ(vein-.0025-.004*(1.-s)));
    c+=vec3(.089,.13,.17)*bellJ((vein-.006)*410.)*sheen;
    if(!fore){
        vec2 spot=spinJ(.26)*(p-vec2(.49,-.49));
        float d=length(spot*vec2(1.,1.13))+grain*.18;
        c=mix(c,ink,coverJ(d-.154));
        c=mix(c,vec3(1.12,.38,.013),coverJ(d-.129));
        c=mix(c,ink*.43,coverJ(d-.102));
        c+=vec3(.006,.29,.86)*bellJ((d-.073)*88.)*smoothstep(-.01,.065,-spot.y);
        c+=vec3(1.,.94,.7)*coverJ(length(spot-vec2(-.023,.038))-.026);
        c*=.32+.68*smoothstep(.01,.15,-p.y-.29*p.x);
    }
    c=mix(c,vec3(.46,.32,.18)*(.33+dust),coverJ(edge-.007));
    c*=scales*(.16+.84*smoothstep(.04,.42,r));
    c+=vec3(.13,.09,.037)*bellJ(edge*82.)*(1.-side*.84);
    // Warm light grazing the fine fringe, strongest on the sunward costa.
    float grazing=fore ? smoothstep(.41,.96,u) : .18;
    c+=vec3(1.6,.68,.14)*(.15+.85*dust)*grazing*(.55-.46*side)*exp(-max(edge,0.)*41.);
    c+=vec3(.08,.04,.017)*grazing*(.66-.58*side)*s;
    return mix(bg,c,coverJ(-edge));
}
float lineJ(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
vec3 insect(vec3 c,vec2 p,float t,float side){
    float y=p.y;
    float bend=.06*sin(t+.7+side*.45);
    float feel=p.x-.026-(.42+bend)*(y-.244)-.56*(y-.244)*(y-.244);
    float tip=.67+.014*sin(t);
    float shaft=max(abs(feel)-.004,abs(y-(tip+.23)*.5)-(tip-.23)*.5);
    shaft=min(shaft,length(vec2(feel,(y-tip)*.39))-.012);
    c=mix(c,vec3(.01,.006,.008)+vec3(.61,.38,.12)*bellJ((feel+.004)*410.),coverJ(shaft));
    float th=bellJ((y-.063)*10.);
    float w=.037+.045*th+.021*bellJ((y-.215)*24.)+.003*sin(121.*y);
    w*=.58+.42*smoothstep(-.45,-.25,y);
    float fuzz=valueNoise(vec2(p.x*80.,(y-.65*p.x)*210.));
    float d=length(vec2(p.x,max(abs(y+.094)-.33,0.)))-w-.023*th*(fuzz-.28);
    float nx=p.x/w;
    float nz=sqrt(max(0.,1.-nx*nx));
    float diffuse=max(0.,.58*nz-.8*nx*side);
    vec3 body=mix(vec3(.022,.017,.019),vec3(.17,.083,.028),th)*(.18+1.8*diffuse)*(.22+2.1*fuzz);
    body+=vec3(.095,.18,.26)*bellJ((nx-.56)*5.)*(.12+fuzz);
    body+=vec3(1.4,.76,.21)*pow(fuzz,3.)*smoothstep(.65,1.,nx)*(.2+th);
    body*=.57+.43*smoothstep(-1.,.0,sin(y*121.)+th);
    c=mix(c,body,coverJ(d));
    vec2 eye=(p-vec2(.043,.218))*vec2(1.,.73);
    vec3 shell=vec3(.015,.009,.008)+vec3(.08,.156,.19)*bellJ((length(eye)-.019)*190.);
    shell+=vec3(3.,2.6,1.9)*bellJ(length(eye-vec2(-side*.009,.011))*205.);
    return mix(c,shell,coverJ(length(eye)-.025));
}
vec3 macroJ(vec2 p,float t){
    vec3 c=grove(p,t);
    p=spinJ(.052)*p*1.112+vec2(.025,.039);
    float side=p.x<0.?-1.:1.;
    float flap=.427+.32*cos(t)+.067*sin(2.*t)+side*.04;
    c=perch(c,p,flap);
    p.x=abs(p.x);
    for(int i=0;i<3;i++){
        float j=float(i);
        vec2 knee=vec2(.113+.034*j,.19-.14*j);
        float foot=.21-.037*j;
        float d=min(lineJ(p,vec2(.03,.13-.057*j),knee),lineJ(p,knee,vec2(foot,twigY(side*foot))));
        c=mix(c,vec3(.018,.012,.008),coverJ(d-.007));
    }
    c=wingJ(c,p+vec2(0.,.012),flap+.061*sin(t),side,false);
    c=wingJ(c,p-vec2(0.,.036),flap,side,true);
    c*=1.-.68*bellJ(p.x*11.)*bellJ(p.y*3.);
    c=insect(c,p,t,side);
    float flare=bellJ((p.x-1.34)*1.6)*bellJ((p.y-.99)*2.)*(.5-.5*side)*smoothstep(0.,.5,p.x);
    return c+vec3(.21,.085,.018)*flare;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.);
    float t=tauJ*fract(iTime/3.);
    for(int x=0;x<AA;x++)for(int y=0;y<AA;y++){
        vec2 offset=(vec2(x,y)+.5)/float(AA)-.5;
        vec2 p=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=tonemapAgXPunchy(EXPOSURE*macroJ(p,t));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
