#version 300 es
// float domRepeat(float p, float s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-142-domRepeat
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

// ---- shader-skills library: sdf3d ----
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ---- shader-skills library: domain ----
// Cell index for repetition with period s (integer-valued; use with hash functions).
float domRepeatId(float p, float s) { return floor(p / s + 0.5); }
vec2 domRepeatId(vec2 p, vec2 s) { return floor(p / s + 0.5); }
vec3 domRepeatId(vec3 p, vec3 s) { return floor(p / s + 0.5); }
// Infinite repetition with period s. Returns the local coordinate centered in its cell. Exact only while each instance stays inside its own cell. For instances that vary per cell or overhang, evaluate the 2 or 3 neighboring cells too (see references/sdf-library-guide.md).
float domRepeat(float p, float s) { return p - s * floor(p / s + 0.5); }
vec2 domRepeat(vec2 p, vec2 s) { return p - s * floor(p / s + 0.5); }
vec3 domRepeat(vec3 p, vec3 s) { return p - s * floor(p / s + 0.5); }

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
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
// SIX AIRS | a miniature repeating music cylinder
// @render time=1.2
const float pitch=.46;
const float R=3.5;
const float sector=TAU/6.;
const int samples=24;
float turn;
// IDs: 1 drum, 2 reed, 3 peg, 4 seat, 5 felt, 6 clamp,
// 7 screw, 8 backing plate, 9 soundboard.

// One strike per lane in each sixth of the barrel.
float phase(float lane){
    return domRepeat(turn-fract(lane*.382+.16+.14*(hash12(vec2(lane,8.))-.5)),1.)*sector;
}
float lift(float a){
    // Follow the leading rim of the pin until it clears the reed.
    float y=3.75*sin(a);
    float t=max(y-.067,0.);
    float edge=min(y+.056,0.);
    float height=.136+edge*.4+min(y,0.)*(-.133*y-.014);
    float lever=max(.48,1.+edge/1.83);
    return max(0.,height)/(lever*lever)*exp(-10.*t)*cos(41.*t)*(1.-smoothstep(.9,1.4,t));
}
float fillet(vec2 q,float b){
    q+=b;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-b;
}
void addPart(inout vec2 h,float d,float id){
    if(d<h.x)h=vec2(d,id);
}
vec2 map(vec3 p){
    float x=domRepeat(p.x,pitch);
    float lane=domRepeatId(p.x,pitch);
    vec2 yz=p.yz+vec2(0,R);
    float r=length(yz);
    // Lathe-cut scribe lines at track boundaries.
    float groove=abs(abs(x)-.191);
    vec2 hit=vec2(max(r-R,.011-length(vec2(groove,r-R))),1.);
    float theta=atan(yz.x,max(.001,yz.y));
    float bend=pow(max(0.,1.+min(p.y,0.)/1.83),2.);
    for(int i=-1;i<=1;i++){
        float a=phase(lane+float(i));
        float dx=x-pitch*float(i);
        float u=domRepeat(theta-a,sector);
        vec2 q=vec2(length(vec2(dx,r*sin(u))),r*cos(u)-R);
        addPart(hit,fillet(vec2(q.x-.066,abs(q.y-.115)-.135),.016),3.);
        addPart(hit,fillet(vec2(q.x-.113,abs(q.y)-.033),.014),4.);
        // The ground tips narrow to a small picking finger.
        float w=.167-.078*smoothstep(-.34,-.05,p.y);
        vec3 b=vec3(dx,p.y+1.03,p.z-.17+.4*p.y-bend*lift(a));
        addPart(hit,.80*sdRoundBox(b,vec3(w,1.03,.055),.017),2.);
    }
    // Clamp, liner and slotted fasteners in the inclined comb plane.
    vec2 v=vec2(p.y+1.93,p.z-.942);
    v=mat2(.9285,.3714,-.3714,.9285)*v;
    addPart(hit,fillet(abs(v-vec2(0,.095))-vec2(.37,.044),.015),5.);
    addPart(hit,fillet(abs(v-vec2(0,.225))-vec2(.32,.09),.034),6.);
    vec2 s=vec2(domRepeat(p.x,5.*pitch),v.x);
    float head=fillet(vec2(length(s)-.222,abs(v.y-.34)-.07),.035);
    float spin=3.*hash12(vec2(domRepeatId(p.x,5.*pitch),2.));
    float slot=abs(dot(s,vec2(cos(spin),sin(spin))))-.03;
    addPart(hit,max(head,min(v.y-.363,-slot)),7.);
    addPart(hit,fillet(abs(v-vec2(0.,-.136))-vec2(.4,.085),.021),8.);
    addPart(hit,fillet(abs(v-vec2(-.74,-.39))-vec2(1.35,.17),.065),9.);
    return hit;
}
float sq(float a){return a*a;}
vec3 studio(vec3 v,float rough){
    float key=exp(-sq((v.y-.49+.18*v.x)/(.104+rough)))*smoothstep(-1.,-.3,v.x);
    float strip=exp(-sq((v.y+.19)/(.045+rough)));
    float blue=exp(-sq((v.x+.59)/(.14+rough)))*smoothstep(-.2,.35,v.y);
    return vec3(.022,.026,.034)+vec3(6.1,4.9,3.6)*key+vec3(3.,3.8,5.)*blue
        +vec3(1.2,.93,.65)*strip+vec3(1.8,1.2,.76)*smoothstep(.72,.94,v.x);
}
vec3 shade(vec3 p,vec3 rd,float id){
    vec3 n=calcNormal(p,.0007);
    float ao=calcAO(p,n,.24)*calcAO(p,n,.64);
    vec3 l=normalize(vec3(-.36,.82,.57));
    float sh=softShadow(p+.003*n,l,.005,2.,6.);
    bool barrel=id==1.||id==3.||id==4.;
    float a=atan(p.y,p.z+R);
    float angle=(TAU/sector)*a-TAU*turn;
    // Periodic material coordinates are locked to the rotating metal.
    vec3 m=barrel?vec3(p.x,.59*sin(angle),.59*cos(angle)):p;
    float patina=valueNoise(m*4.)*.65+valueNoise(m*16.)*.35;
    float grain=valueNoise(m*125.)-.5;
    float brush=valueNoise(m*vec3(142.,3.,3.))-.5;
    if(id==6.)brush=valueNoise(m*vec3(2.,130.,3.))-.5;
    if(id==7.)brush=valueNoise(vec2(length(vec2(domRepeat(p.x,5.*pitch),.9285*(p.y+1.93)-.3714*(p.z-.942)))*145.,2.))-.5;
    float cut=valueNoise(m*vec3(69.,1.,1.))-.5;
    if(id==6.||id==7.)cut=0.;
    float wear=smoothstep(.54,.84,patina+grain*.22);
    vec3 metal=vec3(.86,.408,.117);
    if(id==2.)metal=vec3(.43,.54,.65)*(.7+.6*hash12(vec2(domRepeatId(p.x,pitch),4.)));
    if(id==3.)metal=vec3(.86,.68,.38);
    if(id==4.)metal=vec3(.42,.19,.052);
    if(id==6.)metal=vec3(.046,.058,.072);
    if(id==7.)metal=vec3(.76,.49,.19);
    // Oblique finite polishing marks on the steel, independent of its lengthwise draw.
    if(id==2.||id==6.){
        vec2 polish=rot2(id==2.?-.64:.24)*p.xy;
        float streak=smoothstep(.74,.94,valueNoise(polish*vec2(6.,148.)));
        metal*=1.-.37*streak;
        grain+=streak*.55;
    }
    metal*=1.+.32*brush+.24*grain+.21*cut-.44*wear;
    vec3 nn=normalize(n+vec3(.055*brush+.024*cut,.035*grain,.01*grain));
    // A slight transverse crown catches a softbox across each ground face.
    if(id==2.){
        float x=domRepeat(p.x,pitch);
        nn=normalize(nn+vec3(.24*x,.078*p.y+.042*cut+.035*brush,0.));
    }
    vec3 v=reflect(rd,nn);
    float fres=pow(clamp(1.+dot(nn,rd),0.,1.),5.);
    vec3 c=mix(metal,vec3(1.),fres)*studio(v,.035+.115*wear);
    if(id==2.||id==6.||id==7.){
        float window=exp(-sq((v.x+.65-.08*v.y)/.077));
        float edge=exp(-sq((v.x+.84)/.048));
        vec3 room=vec3(.032,.043,.058)+vec3(2.4,3.,3.4)*window+vec3(3.,1.65,.62)*edge;
        room+=vec3(.65,.36,.17)*smoothstep(.2,.65,v.x);
        room+=vec3(2.7)*exp(-sq((v.y-.06)/.074));
        c=mix(metal,vec3(1.),fres)*room;
    }
    // Short-range occlusion of the reflected light on the drum.
    if(id==1.){
        float track=smoothstep(.13,.19,abs(domRepeat(p.x,pitch)));
        c*=mix(1.,.68,track);
        c*=.30+.70*softShadow(p+.005*n,v,.01,.66,4.);
    }
    c*=ao*mix(.12,1.,sh);
    c+=metal*(.065+.11*max(dot(l,n),0.)*sh)*ao;
    if(id==5.)c=vec3(.58,.018,.012)*(.5+grain)*ao*(.4+sh);
    if(id==9.){
        float burl=valueNoise(p.xy*2.);
        float figure=valueNoise(vec2(p.x*2.,p.y*57.+burl*4.));
        c=vec3(.21,.045,.017)*(.25+figure+.32*grain)*ao*(.32+.68*sh);
    }
    return c;
}
vec3 scene(vec2 uv,vec2 lens){
    uv=rot2(-.11)*uv;
    vec3 ro=vec3(6.25,2.65,7.3);
    vec3 f=normalize(vec3(0.,-.54,.14)-ro);
    vec3 side=normalize(cross(f,vec3(0,1,0)));
    vec3 up=cross(side,f);
    vec3 offset=.055*(lens.x*side+lens.y*up);
    vec3 rd=normalize(f*5.92+uv.x*side+uv.y*up-offset*.59);
    ro+=offset;
    float t=(2.1-ro.z)/rd.z;
    vec2 h;
    for(int i=0;i<125;i++){
        h=map(ro+t*rd);
        if(h.x<.00045 || t>16.)break;
        t+=h.x;
    }
    if(t>16.||h.x>.003)return vec3(.04,.012,.007);
    return shade(ro+t*rd,rd,h.y);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    turn=fract(iTime/3.);
    vec3 color=vec3(0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    for(int i=0;i<samples;i++){
        float j=float(i)+.5;
        vec2 lens=sqrt(j/float(samples))*vec2(cos(2.4*j),sin(2.4*j));
        vec2 jitter=fract(j*vec2(.75488,.56984))-.5;
        color+=tonemapAgXPunchy(scene(uv+2.*jitter/iResolution.y,lens)*exp(-.22*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(color/float(samples))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
