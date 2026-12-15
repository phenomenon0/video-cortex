#version 300 es
// float opExtrude(vec3 p, float d2, float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-136-opExtrude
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
// The Ghost Waltz | player piano, one revolution every six notes
// @render time=1.04
#define DEBUG_MODE 0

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
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: operators ----
// Extrude a 2D distance d2 (evaluated at p.xy) along Z by half-length h.
float opExtrude(vec3 p, float d2, float h) {
    vec2 w = vec2(d2, abs(p.z) - h);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0));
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
// travel in key pitches, aperture in scene units.
const float aperture=.098;
const float travel=.43;
float beat;
float score(float i){
    return i==-3.?0.:i==-1.?1.:i==1.?2.:i==2.?3.:i==0.?4.:i==-2.?5.:-1.;
}
float strike(float i){
    float start=score(i);
    if(start<0.)return 0.;
    float t=mod(beat-start,6.);
    return smoothstep(0.,.19,t)*(1.-smoothstep(.59,1.13,t));
}
bool sharpAt(float i){float k=mod(i+3.,7.);return k!=2. && k!=6.;}
vec3 pivot(vec3 p,float i){
    float a=travel*strike(i)/5.45;
    p.y-=2.75;
    p.yz=mat2(cos(a),-sin(a),sin(a),cos(a))*p.yz;
    p.y+=2.75;
    return p;
}
// Full-width head, with a shoulder cut for each adjacent accidental.
float blank(vec2 q,float i){
    float d=sdBox(q,vec2(.484,2.7));
    if(sharpAt(i))d=max(d,-sdBox(q-vec2(.5,1.4),vec2(.308,1.67)));
    if(sharpAt(i-1.))d=max(d,-sdBox(q-vec2(-.5,1.4),vec2(.308,1.67)));
    return d;
}
void addPart(inout vec2 h,float d,float id){if(d<h.x)h=vec2(d,id);}
vec2 map(vec3 p){
    vec2 h=vec2(p.z+1.32,0.);
    float j=floor(p.x+.5);
    for(int k=-1;k<=1;k++){
        float i=j+float(k);
        vec3 q=pivot(p,i);
        q.x-=i;
        float d=blank(q.xy,i);
        addPart(h,opExtrude(q+vec3(0,0,.065),d+.046,.019)-.046,1.);
        addPart(h,opExtrude(q+vec3(0,0,.475),d+.049,.310)-.035,2.);
    }
    float b=floor(p.x);
    vec3 s=p-vec3(b+.5,1.25,.15);
    if(!sharpAt(b))s.x=abs(s.x)-1.;
    s.x*=1.+.16*clamp(s.z+.10,0.,.53);
    addPart(h,opExtrude(s,sdBox(s.xy,vec2(.19,1.343))-.022,.354)-.067,3.);
    addPart(h,sdBox(p.yz-vec2(3.55,.01),vec2(.62,.92))-.12,4.);
    addPart(h,sdBox(p.yz-vec2(2.81,.566),vec2(.055,.075))-.025,5.);
    addPart(h,length(p.yz-vec2(2.81,.893))-.055,6.);
    addPart(h,3.42-p.y,7.);
    addPart(h,length(p.yz-vec2(3.376,1.31))-.052,6.);
    addPart(h,length(p.yz-vec2(2.83,.746))-.023,6.);
    addPart(h,length(p.yz-vec2(-3.06,-.88))-.032,6.);
    addPart(h,sdBox(p.yz-vec2(-3.32,-1.14),vec2(.38,.18))-.09,4.);
    addPart(h,sdBox(p.yz-vec2(3.369,1.14),vec2(.034,.116))-.021,6.);
    return h;
}
// Soft rectangular source with two muntins, in reflected ceiling coordinates.
float panes(vec2 w,float blur){
    vec2 a=abs(w);
    return (1.-smoothstep(0.,blur,max(a.x-2.6,a.y-1.8)))*
        mix(.18,1.,smoothstep(.01,.075+blur,min(abs(a.x-.87),a.y)));
}
float paper(vec3 p){
    float lane=floor(p.x/.56+.5);
    float phase=score(lane);
    if(phase<0.)return 1.;
    vec2 u=vec2(p.x-lane*.56,(mod((p.z-1.31)/.69+beat-phase+2.6,6.)-3.)*.69);
    return smoothstep(-.012,.012,sdBox(u,vec2(.064,.206))-.03);
}
vec3 shade(vec3 p,vec3 v,float id){
    vec3 n=calcNormal(p,.004);
    if(DEBUG_MODE==2)return n*.5+.5;
    if(DEBUG_MODE==3)return .5+.5*cos(id+vec3(0,2,4));
    vec3 l=normalize(vec3(-1.,.29,.86));
    float sh=softShadow(p+n*.006,l,.009,6.,4.);
    float ao=calcAO(p,n,.65);
    vec3 base=vec3(.014,.007,.004),spec=vec3(.036);
    float i=floor(p.x+.5);
    vec3 q=p;
    if(id==1. || id==2.)q=pivot(p,i);
    vec2 u=vec2(q.x+.11*q.z,q.y+q.z);
    float grain=valueNoise(u*76.);
    float rough=.24;
    if(id==1. || id==2.){
        float age=hash12(vec2(i,41));
        float vein=valueNoise(u*vec2(7,1.7));
        float fiber=valueNoise(vec2(u.x*83.+3.*vein,u.y*2.));
        float worn=smoothstep(.25,.48,abs(q.x-i));
        float seam=1.-smoothstep(.001,.014,abs(q.y+.49));
        base=mix(vec3(.89,.83,.69),vec3(.51,.28,.098),age*.45+.19*fiber+.24*worn+.11*vein);
        base*=1.-.39*seam;
        if(id==2.)base*=vec3(.71,.65,.58);
        rough=.62+.12*grain+.29*vein;
        // Hairline polish marks along the player's reach.
        float scuff=smoothstep(.72,.94,valueNoise(u*vec2(96.,5.)+vein));
        spec*=.88+.45*scuff;
        base*=1.-.15*scuff;
        float edge=smoothstep(2.45,2.68,-q.y);
        float patina=smoothstep(.46,.83,grain*.42+.58*vein);
        base*=1.-vec3(.13,.28,.51)*patina*(edge+.55*worn);
        float split=abs(q.x-i-.52*(age-.5)+.019*valueNoise(q.xy*9.));
        base*=1.-.51*(1.-smoothstep(.001,.009,split))*smoothstep(2.62-age*.39,2.69,-q.y)*step(.83,age)*(2.-id);
        n=normalize(n+vec3(.019*(vein-.5)+.007*(fiber-.5),.007*(grain-.5),0));
    }else if(id==3.){
        float fiber=valueNoise(u*vec2(62,1.8));
        base=vec3(.013,.007,.004)*(.34+fiber);
        rough=.38+.11*grain;
        spec=vec3(.052,.057,.064);
        base+=vec3(.006,.006,.007);
        n=normalize(n+vec3(.012*(fiber-.5),.005*(grain-.5),0));
    }else if(id==4.){
        vec2 wood=u*vec2(.7,6.);
        wood.y+=valueNoise(wood*.32)*3.+.22*valueNoise(wood);
        float pore=valueNoise(wood*vec2(6.,18.));
        float vein=valueNoise(wood*vec2(1.,2.))+.43*pore+.42*valueNoise(wood*.53);
        base=vec3(.087,.016,.006)*(.18+vein*vein);
        rough=.19+.22*pore;
    }else if(id==5.){
        base=vec3(.32,.002,.006)*(.13+1.6*grain);
        spec*=.04;
    }else if(id==6.){
        base=vec3(.21,.092,.014)*(.3+grain);
        spec=vec3(.61,.33,.081)*(.81+.2*grain);
    }else if(id==7.){
        float theta=6.2831853*(p.z/.69+beat)/6.;
        float paperFiber=valueNoise(vec3(p.x*58.,4.*cos(theta),4.*sin(theta)));
        base=vec3(.69,.49,.29)*(.78+.21*paperFiber)*mix(.01,1.,paper(p));
        base*=.58+.42*smoothstep(.01,.032,abs(mod(p.x,.56)-.28));
        spec*=0.;
    }
    vec3 r=reflect(-v,n);
    vec2 w=p.xy+r.xy*(3.3-p.z)/max(.1,r.z);
    float window=panes(w-vec2(.24,5.4),rough)*smoothstep(.05,.5,r.z);
    float refl=1.;
    if(window>.002)refl=softShadow(p+n*.007,r,.016,3.65,4.);
    float fres=pow(1.-clamp(dot(n,v),0.,1.),5.);
    float glint=pow(max(dot(r,l),0.),35.);
    float beam=1.-smoothstep(1.2,3.6,abs(p.x+1.18*p.y+.84*p.z+.1));
    float sun=beam*sh;
    vec3 diffuse=vec3(.118,.172,.264)*(.59+.41*n.z)*ao*ao+
       vec3(3.6,2.29,1.19)*sun*max(dot(l,n),0.)+
       vec3(.54,.26,.114)*max(dot(n,normalize(vec3(.52,-1.,.1))),0.)*ao;
    vec3 env=vec3(.11,.16,.23)+vec3(3.4,4.,5.1)*window*refl+
        vec3(28,17,9)*glint*sun+vec3(3.,1.62,.68)*pow(max(dot(r,normalize(vec3(.48,-.82,.32))),0.),16.);
    // Narrow overhead bounce card above the fallboard.
    float card=exp(-1.22*abs(w.y-4.15)-.066*abs(w.x));
    env+=vec3(1.3,1.59,2.1)*card*smoothstep(.1,.48,r.z);
    env+=vec3(1.5,1.09,.72)*pow(max(0.,dot(r,normalize(vec3(-.85,.13,.51)))),8.);
    return base*diffuse+mix(spec,vec3(1.),fres*.65)*env*ao;
}
vec3 renderKey(vec2 uv,vec2 lens){
    vec3 eye=vec3(-4.65,-10.,7.15);
    vec3 rd=normalize(-eye);
    vec3 rt=normalize(cross(rd,vec3(0,0,1)));
    vec3 ro=eye+vec3(-.53,-.38,.12);
    vec3 up=cross(rt,rd);
    vec3 shift=(rt*lens.x+up*lens.y)*aperture;
    rd=normalize((rd*3.76+rt*uv.x+up*uv.y)*3.28-shift);
    ro+=shift;
    ro+=rd*min((1.42-ro.z)/rd.z,(3.1-ro.y)/max(.001,rd.y));
    vec3 hit=raymarch(ro,rd,0.,16.,.88);
    if(hit.x<0.)return vec3(.01);
    return shade(ro+rd*hit.x,-rd,hit.y);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    beat=mod(iTime,3.)*2.+.34;
    vec3 c=vec3(0.);
    for(int k=0;k<20;k++){
        float a=float(k)*2.39996+.87*hash12(floor(fragCoord));
        vec2 lens=vec2(cos(a),sin(a))*sqrt((float(k)+.5)/20.);
        vec2 offset=vec2((float(k%4)+.5)/4.,(float(k/4)+.5)/5.)-.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        c+=tonemapAgXPunchy(renderKey(uv,lens)*max(.45,1.-.12*dot(uv,uv)))/20.;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
