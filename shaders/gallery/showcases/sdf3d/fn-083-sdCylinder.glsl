#version 300 es
// float sdCylinder(vec3 p, float h, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-083-sdCylinder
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

// ---- shader-skills library: sdf3d ----
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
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
// Blue note | three piston valves
// @render time=1.2
const float pitch=1.63;
const float travel=.815; // last .012 compresses the felt
const float aperture=.048;
const int samples=12;
float rebound(float u){
    float t=clamp(u/.075,0.,1.);
    return .028*pow(abs(sin(3.141592*t)),2.);
}
vec3 heights;
float stroke(float x){
    float u=fract(x);
    return smoothstep(.03,.11,u)*(1.-smoothstep(.24,.34,u))+
           smoothstep(.61,.67,u)*(1.-smoothstep(.72,.82,u))+rebound(u-.34)+rebound(u-.82);
}
float station(float x){return clamp(floor(x/pitch+.5),-1.,1.);}
float button(float j){return heights[int(j+1.)];}
float blank(vec3 p,float y,float h,float r,float b){
    p.y-=y;
    return sdCylinder(p,h-b,r-b)-b;
}
void addPart(inout vec2 s,float d,float id){if(d<s.x)s=vec2(d,id);}
// Radial fluting with a bounded slope on the grip.
float grip(vec3 q,float y,float h,float r,float count){
    float d=blank(q,y,h,r,.023);
    if(d<.045 && length(q.xz)>r-.028){
        float a=atan(q.z,q.x);
        float cut=.0026*(1.+cos(count*a));
        d=max(d,length(q.xz)-r+cut)*.84;
    }
    return d;
}
vec2 map(vec3 p){
    float j=station(p.x);
    vec3 q=p-vec3(j*pitch,0,0);
    float y=button(j);
    vec2 s=vec2(blank(q,-1.84,1.7,.648,.025),1);
    addPart(s,grip(q,-.12,.122,.737,92.),2.);
    addPart(s,blank(q,.032,.043,.647,.029),1.);
    addPart(s,blank(q,.085,.05,.398,.024),1.);
    float press=max(0.,.387-y);
    addPart(s,blank(q,.147-.5*press,.044-.5*press,.32+.026*sqrt(press),.016),3.);
    addPart(s,blank(q,y-.56,.56,.199,.018),4.);
    addPart(s,blank(q,y-.13,.066,.336,.038),5.);
    addPart(s,grip(q,y,.095,.646,78.),5.);
    addPart(s,blank(q,y+.095,.029,.547,.023),6.);
    addPart(s,blank(p.zxy+vec3(1.2,0,1.14),0.,6.,.433,.02),1.);
    addPart(s,blank(p.zxy+vec3(-.99,0,1.69),0.,6.,.305,.02),1.);
    addPart(s,blank(q,-.262,.043,.712,.021),1.);
    addPart(s,blank(q,-.338,.026,.672,.018),1.);
    addPart(s,blank(q,-1.16,.058,.676,.035),1.);
    addPart(s,blank(q,y-.172,.022,.244,.014),4.);
    addPart(s,blank(q,y+.091,.016,.578,.013),5.);
    addPart(s,blank(q,y-.085,.025,.626,.018),5.);
    addPart(s,blank(p.zxy+vec3(0,0,.82),0.,1.65,.159,.024),1.);
    // Limit the step near the next moving assembly.
    if(abs(j)<.5||q.x*j<0.){
        vec3 gap=vec3(pitch-.74-abs(q.x),p.y-1.315,abs(p.z)-.74);
        s.x=min(s.x,length(max(gap,0.)));
    }
    return s;
}
float bell(float x){return exp(-x*x);}
vec3 room(vec3 v){
    float a=atan(v.z,v.x+.000001);
    float h=v.y;
    vec3 c=vec3(.014,.009,.012)+vec3(.064,.093,.18)*smoothstep(-.45,.6,h);
    c+=vec3(2.9,5.1,8.)*bell(6.8*(v.x+.78))*bell(4.1*(h-.24));
    c+=vec3(4.,2.3,.9)*bell(12.*(v.x-.85))*bell(2.*(h-.12));
    c+=vec3(5,4,3)*bell(10.*(h-.69))*bell(3.2*v.x)*smoothstep(-.1,.44,-v.z);
    c+=vec3(1.1,1.6,2.3)*bell(22.*(h+.48))*(.52+.46*cos(5.*a));
    c+=vec3(6.,5.,4.)*bell(19.*(v.x+.23))*smoothstep(.35,.62,v.z);
    c+=vec3(.65,.91,1.3)*bell(9.*(v.x-.44))*smoothstep(.31,.52,v.z);
    c+=vec3(1.4,1.75,2.25)*bell(10.*(v.x-.58))*bell(7.*(h-.48))*smoothstep(.15,.46,-v.z);
    return c;
}
vec3 reflection(vec3 p,vec3 v){
    float t=.009;
    for(int i=0;i<32;i++){
        vec3 q=p+t*v;
        vec2 m=map(q);
        if(m.x<.002+.002*t){
            vec3 n=calcNormal(q,.008);
            if(m.y==3.)return vec3(.29,.008,.003);
            if(m.y==6.)return vec3(.78,.65,.51);
            vec3 al=m.y==4.?vec3(.62):vec3(.9,.46,.13);
            return al*(.048+.42*room(reflect(v,n)))*smoothstep(.0,.12,t);
        }
        t+=m.x;
        if(t>4.5)break;
    }
    return room(v);
}
vec3 shell(vec2 u,vec3 v){
    u=mat2(.82,.57,-.57,.82)*u;
    vec2 z=u*vec2(3.,6.);
    z+=1.25*vec2(valueNoise(z),valueNoise(z+19.));
    float w=valueNoise(z)+.37*valueNoise(z*2.7)+.15*valueNoise(z*6.9)+.06*valueNoise(z*16.);
    float layer=w*8.+v.x*5.+1.6*u.y;
    vec3 nacre=vec3(.78,.735,.65)+.148*cos(layer+vec3(.7,2.4,4.6));
    return nacre*(.72+.39*w+.065*sin(41.*w))+.11*vec3(1,.82,.64);
}
vec3 shade(vec3 p,vec3 rd,float id){
    vec3 n=calcNormal(p,.002);
    float j=station(p.x);
    vec3 q=p-vec3(pitch*j,id>=4.?button(j):0.,0.);
    float a=atan(q.z,q.x+.000001);
    float r=length(q.xz);

    float grain=mix(valueNoise(vec2(q.y*235.,a*4.)),valueNoise(vec2(r*270.,a*3.)),abs(n.y));
    float ox=valueNoise(q*8.+j*12.)*.58+.26*valueNoise(q*33.)+.16*valueNoise(q*98.);
    float pits=smoothstep(.71,.92,ox);
    vec3 l=normalize(vec3(-.71,1.5,-.68));
    float sh=softShadow(p+n*.006,l,.01,3.,4.);
    float ao=clamp(.09+map(p+n*.125).x*4.4+map(p+n*.38).x*.94,.08,1.);
    vec3 axis=vec3(cos(a),0,sin(a));
    vec3 tangent=axis*n.y-vec3(0,1,0)*length(n.xz);
    n=normalize(n+tangent*((grain-.5)*.041+pits*.054)+vec3(-axis.z,0,axis.x)*(.026*(ox-.5)));
    vec3 v=reflect(rd,n);
    float edge=pow(1.-clamp(dot(-rd,n),0.,1.),5.);
    vec3 reflected=reflection(p+n*.005,v);
    vec3 alloy=id==4.?vec3(.63,.69,.73):vec3(.93,.54,.207);
    vec3 c=(reflected+.009+.021*sh)*mix(alloy,vec3(1),edge);
    if(id==6.){
        c=shell(q.xz+4.*j,v)*(.47+.72*sh)+(.054+edge)*reflected;
    }else if(id==3.){
        c=vec3(.55,.008,.003)*(.34+sh)*(.3+1.5*valueNoise(q*210.));
    }else{
        c*=mix(1.,.24,pits)*(.43+.57*grain+.4*ox);
        c+=vec3(.19,.085,.027)*pits;
    }
    // Occlusion under the overhanging finger disc and along the felt seat.
    if(id<4.){
        float gap=max(0.,button(j)-.095-p.y);
        float cover=1.-smoothstep(.32,.82,r);
        ao*=1.-.77*cover*exp(-gap*1.9);
        if(id==1. && p.y>0.)ao*=.58+.42*smoothstep(.39,.55,r);
    }
    return c*ao;
}
vec3 club(vec2 uv){
    vec3 c=vec3(.006,.009,.019)+vec3(.006,.045,.094)*bell(uv.x+1.)*bell(1.6*uv.y-.7);
    for(int i=0;i<27;i++){
        vec3 h=hash33(vec3(i,4,7));
        vec2 center=(h.xy-.5)*vec2(4.,2.23);
        float d=length(uv-center)/(.061+.17*h.z);
        c+=mix(vec3(.15,.42,.66),vec3(1.,.36,.072),step(.35,h.x))*
            (.043+1.1*pow(h.z,6.))*(1.-smoothstep(.79,1.08,d))*(.7+.36*d*d);
    }
    return c;
}
vec3 shot(vec2 uv,vec2 lens){
    vec3 center=vec3(0,.41,0),eye=center+vec3(-3.9,7.1,9.9);
    vec3 f=normalize(center-eye),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
    vec3 rd=normalize(uv.x*x+uv.y*y+8.18*f);
    // Focus near the moving inlays. Keep the aperture small at this scale.
    vec3 delta=(lens.x*x+lens.y*y)*aperture;
    eye+=delta;
    rd=normalize(rd-delta/12.);
    // Start near the instrument to tighten the distance-relative hit tolerance.
    eye+=8.*rd;
    vec3 h=raymarch(eye,rd,0.,10.,.97);
    vec3 c=h.x<0.?club(uv):shade(eye+h.x*rd,rd,h.y);
    return c*(1.-.12*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=fract(iTime/3.);
    heights=1.19-travel*vec3(stroke(t),stroke(t+.26),stroke(t+.56));
    vec3 c=vec3(0);
    for(int i=0;i<samples;i++){
        float k=float(i)+.5;
        vec2 off=fract(k*vec2(5.,1.)/float(samples))-.5;
        vec2 lens=sqrt(k/float(samples))*vec2(cos(k*2.4),sin(k*2.4));
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        c+=tonemapAgX(shot(uv,lens)*1.31)/float(samples);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
