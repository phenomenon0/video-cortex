#version 300 es
// float sdRegularPolygon(vec2 p, float r, int n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-109-sdRegularPolygon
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

// ---- shader-skills library: sdf2d ----
// Regular n-gon with circumradius r, one vertex pointing up.
float sdRegularPolygon(vec2 p, float r, int n) {
    float an = PI / float(n);
    vec2 acs = vec2(cos(an), sin(an));
    float len = length(p);
    if (len < 1e-12) return -r * acs.x;
    float bn = mod(atan(p.x, p.y), 2.0 * an) - an;
    p = len * vec2(cos(bn), abs(sin(bn)));
    p -= r * acs;
    p.y += clamp(-p.y, 0.0, r * acs.y);
    return length(p) * sign(p.x);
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
// Rime • stellar dendrite on the outside of a window
// @render time=1.84
const float radius=.98;
const int AA=2;
vec2 spin(vec2 p,float a){
    return mat2(cos(a),sin(a),-sin(a),cos(a))*p;
}
float hex(vec2 p,float r){return sdRegularPolygon(p,r,6);}
// Long prism with 60 degree cuts at both ends.
float prism(vec2 p,float l,float w){
    w=min(w,l*.49);
    p.y-=clamp(p.y,w,l-w);
    return hex(p,w);
}
float ridge(float d,float w){return 1.-smoothstep(0.,w,abs(d));}
// Distance, height of the upper interface, buried air, basal plate
vec4 ice(vec2 p){
    float a=floor(atan(p.x,dot(p,p)>0.?p.y:1.)*3./PI+.5);
    vec2 q=spin(p,a*PI/3.);
    float side=q.x<0.?-1.:1.;
    q.x=abs(q.x);
    float core=hex(p,.277);
    float d=min(core,prism(q,.984,.045));
    float vein=prism(q-vec2(0,.115),.81,.012);
    d=min(d,hex(q-vec2(0,.914),.086));
    d=min(d,hex(q-vec2(0,.402),.104));
    float pocket=abs(hex(q-vec2(0,.91),.046));
    for(int i=0;i<8;i++){
        float k=float(i);
        vec2 seed=hash22(vec2(k,side*(mod(a+3.,6.)+2.)));
        float y=.232+.09*k+.024*(seed.x-.5);
        float l=min(y-.015,1.02-y)*(.62+.33*seed.y);
        if(i==1||i==5)l*=.47;
        float w=.020+.022*seed.x;
        l=min(l,y-.082); // Keep terminal plates inside the 60 degree sector.
        vec2 v=spin(q-vec2(0,y),PI/3.);
        d=min(d,prism(v,l,w));
        vein=min(vein,prism(v,l-.026,.007));
        if(i==2||i==3||i==4){
            vec2 b=spin(v-vec2(0,l*.62),-PI/3.);
            d=min(d,prism(b,l*.34,.016));
            d=min(d,hex(v-vec2(0,l-.044),.044+.025*seed.x));
            pocket=min(pocket,abs(hex(v-vec2(0,l-.044),.027)));
        }
    }
    // A broad second growth terrace and radial inclusions at the seed.
    float inset=hex(p,.161);
    float bead=hex((q-vec2(0,.202))*vec2(1.86,1.),.043);
    float rim=max(0.,-d);
    float h=.012*smoothstep(0.,.017,rim)+.003*ridge(rim-.023,.006);
    h+=.004*ridge(vein,.006)+.005*ridge(q.x,.034);
    h+=.008*smoothstep(.0,.016,-core)+.004*ridge(core+.022,.009);
    h+=.011*smoothstep(0.,.027,-inset)+.005*ridge(inset+.067,.013);
    h+=.006*ridge(inset+.103,.009)-.007*ridge(bead,.009);
    h+=.006*ridge(abs(.866025*q.x-.5*q.y),.020)*smoothstep(.0,.04,-core);
    h+=.002*ridge(rim-.038,.009);
    h+=.0027*valueNoise(p*21.)+.00048*valueNoise(p*86.);
    h-=.004*ridge(pocket,.006);
    float air=min(min(abs(vein),pocket),abs(bead));
    return vec4(d,h,air,core);
}
// Out-of-focus trees and points of sunlight
vec3 windowLight(vec2 p,float t){
    vec2 s=p-vec2(1.14+.18*cos(t),.49+.15*sin(t));
    float sun=exp(-2.08*length(s));
    float tree=fbm(p*vec2(1.7,.83)+.025*sin(t),4);
    vec3 c=mix(vec3(.002,.005,.014),vec3(.024,.102,.154),smoothstep(-.61,.64,tree+.27*p.y));
    c*=.49+.51*smoothstep(-.9,1.,p.y);
    c+=vec3(3.9,1.54,.5)*sun*sun*(1.2+tree);
    for(int i=0;i<62;i++){
        vec2 u=hash22(vec2(i,72));
        float r=.022+.156*hash12(vec2(i,36));
        vec2 pos=(u-.5)*vec2(4.,2.6);
        pos+=.032*vec2(sin(t+u.y*8.),cos(t+u.x*5.));
        float d=length(p-pos)/r;
        vec3 hue=mix(vec3(.09,.28,.52),vec3(2.,1.03,.28),smoothstep(.12,1.,pos.x));
        float blur=.105+.35*hash12(vec2(i,13));
        c+=hue*(1.-smoothstep(1.-blur,1.+blur,d))*(.08+.37*hash12(vec2(i,2)))*(.35+sun);
    }
    return c;
}
vec3 photo(vec2 uv,float t){
    vec2 p=spin(uv+vec2(.196,.015),.38)/radius;
    p.y*=1.04;
    vec3 bg=windowLight(uv,t);
    if(dot(p,p)>1.21)return bg;
    vec2 warp=vec2(valueNoise(p*38.),valueNoise(p*38.+7.))-.5;
    p+=.003*warp;
    vec4 f=ice(p);
    vec2 offset=vec2(.005,.014);
    vec4 back=ice(p+offset);
    float shade=smoothstep(-.036,.046,ice(p+offset*2.).x);
    bg*=.52+.48*shade;
    float wall=1.-smoothstep(-.002,.002,back.x);
    vec3 rim=vec3(.28,.67,.91)*(.032+1.5*ridge(back.x,.004)+.54*ridge(back.x+.009,.003));
    bg=mix(bg,rim,wall);
    if(f.x>.003)return bg;
    vec2 e=vec2(.002,0);
    vec2 slope=vec2(ice(p+e.xy).y-ice(p-e.xy).y,ice(p+e.yx).y-ice(p-e.yx).y)/.004;
    slope+=.10*warp+.016*valueNoiseD(p*114.).yz;
    vec3 n=normalize(vec3(spin(-slope,-.38),1.));
    vec3 v=reflect(vec3(0,0,-1),n);
    vec2 r=refract(vec3(0,0,-1),n,.763).xy;
    vec3 trans=windowLight(uv+1.85*r,t);
    float internal=ridge(back.x,.011)+.68*ridge(back.z,.005)+.43*ridge(back.w+.066,.008);
    trans*=mix(vec3(.72,.9,1.),vec3(.03,.085,.16),min(1.,internal));
    vec3 sun=normalize(vec3(.59+.53*cos(t),.25+.38*sin(t),.62));
    float flash=exp(-28.*max(0.,1.-dot(v,sun)));
    float sky=smoothstep(.29,.82,v.y+.22*sin(t))*smoothstep(-.52,.04,v.z);
    float softbox=exp(-22.*abs(v.x+.52+.29*cos(t)+.38*v.y));
    vec3 spec=vec3(.48,.84,1.)*(sky*2.25+softbox*5.2)+vec3(26.,11.,2.8)*flash;
    // Fine air inclusions trapped between the two plates
    vec2 cell=p*43.;
    vec2 drop=fract(cell)-.5-.46*(hash22(cell)-.5);
    float size=.173*hash12(floor(cell)+11.);
    float bubble=ridge(length(drop)-size,.081)*smoothstep(.077,.14,size);
    trans*=1.-.85*bubble;
    spec+=vec3(.83,1.4,1.7)*bubble*max(0.,-.18+6.*dot(drop,sun.xy));
    vec3 c=trans+spec+vec3(.16,.41,.54)*(.023+internal*.22+ridge(f.z,.003)*.68);
    return mix(c,bg,smoothstep(-.0015,.0015,f.x));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 pos=fragCoord+(vec2(i,j)+.5)/float(AA)-.5;
        vec2 uv=(2.*pos-iResolution.xy)/iResolution.y;
        c+=tonemapAgX(photo(uv,2.*PI*fract(iTime/3.))*1.23*exp(-.33*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
