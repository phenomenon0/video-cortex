#version 300 es
// vec2 opRevolve(vec3 p, float o) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-137-opRevolve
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
// LOW REGISTER | slow-motion excursion study
// @render time=0.33
#define DEBUG_MODE 0
#define AA 2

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
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

// ---- shader-skills library: operators ----
// Revolve around Y. Returns the 2D point to evaluate a profile at. Offset o moves the profile away from the axis.
vec2 opRevolve(vec3 p, float o) { return vec2(length(p.xz) - o, p.y); }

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
const float travel=.082;
float lift, lag;
float squareF(float x){return x*x;}
float band(float x,float w,float blur){return 1.-smoothstep(w-blur,w+blur,abs(x));}

// Fold the bolt circle into one octant, then cut a recessed hex socket.
vec2 boltXY(vec3 p){
    vec2 b=abs(p.xz);
    b=vec2(max(b.x,b.y),min(b.x,b.y));
    if(b.y>.41421356*b.x)b=vec2(b.x+b.y,b.y-b.x)*.70710678;
    return b-vec2(1.107,0);
}
vec2 map(vec3 p){
    vec2 q=opRevolve(p,0.);
    float r=q.x;
    vec2 hit=vec2(max(p.y,1.175-r),1.);
    if(r>.93){
        vec2 a=opRevolve(p,1.095);
        float frame=sdBox(a-vec2(0,.014),vec2(.096,.045))-.012;
        vec2 b=boltXY(p);
        float u=length(b);
        frame=max(frame,-sdBox(vec2(u,p.y-.08),vec2(.055,.032))+.002);
        frame=max(frame,.006-length(a-vec2(.076,.071)));
        if(frame<hit.x)hit=vec2(frame,2.);
        vec2 z=abs(b);
        float socket=max(z.y,dot(z,vec2(.8660254,.5)))-.026;
        float bolt=sdBox(vec2(u,p.y-.051),vec2(.042,.019));
        bolt=max(bolt,min(-socket,p.y-.047))-.007;
        if(bolt<hit.x)hit=vec2(bolt,6.);
        float lip=min(sdSegment(a,vec2(.084,.069),vec2(.096,.069))-.0055,
                      sdSegment(a,vec2(-.094,.07),vec2(-.071,.07))-.0055);
        if(lip<hit.x)hit=vec2(lip,5.);
    }
    // Outer bead anchored at r=1. Inner bead follows the cone at r=.76.
    vec2 s=opRevolve(p,.88);
    float blend=clamp(.5-s.x/.24,0.,1.);
    s.y-=.045+lift*blend+lag*4.*blend*(1.-blend);
    float roll=max(length(s)-.12,-s.y)-.009;
    roll=min(roll,sdBox(q-vec2(.991,.042),vec2(.01,.03))-.005);
    if(roll<hit.x) hit=vec2(roll,3.);
    vec2 m=q-vec2(0,lift);
    float cone=sdSegment(m+vec2(0.,.022*sin(5.984*clamp(r-.235,0.,.525))),vec2(.235,-.24),vec2(.76,.045))-.012;
    if(cone<hit.x)hit=vec2(cone,4.);
    float collar=min(sdSegment(m,vec2(.234,-.4),vec2(.234,-.222))-.012,
                     length(m-vec2(.255,-.217))-.016);
    collar=min(collar,length(m-vec2(.748,.05))-.014);
    if(collar<hit.x)hit=vec2(collar,3.);
    // Rounded ogive and a shallow shoulder on the fixed pole piece.
    float plug=length(vec2(sqrt(r*r+.0025)+.217,max(q.y+.115,0.)))-.44;
    plug=max(plug,.009-length(q-vec2(.22,-.125)));
    if(plug<hit.x)hit=vec2(plug,5.);
    return hit;
}

float shadeRay(vec3 p,vec3 l){
    float t=.005,b=1.;
    for(int i=0;i<38;i++){
        float d=map(p+t*l).x;
        b=min(b,4.2*d/t);
        t+=clamp(d*.84,.004,.22);
        if(b<.005||t>.98)break;
    }
    return smoothstep(0.,1.,b);
}
float powerSpot(vec3 r,vec3 dir,float k){
    return pow(max(0.,dot(r,normalize(dir))),k);
}
// A pair of strip lights, a white overhead card and the amber cone below.
vec3 studio(vec3 r,float rough){
    float w=.055+rough;
    vec3 c=vec3(.036,.046,.065)*(.6+.45*r.y);
    c+=vec3(1.,.85,.66)*band(r.x+.69,.118,w)*smoothstep(-.15,.55,r.y)*3.6;
    c+=vec3(.55,.77,1.)*band(r.x-.82,.067,w)*smoothstep(-.2,.28,r.y)*2.7;
    c+=vec3(1.,.97,.9)*band(r.z+.88,.097,w)*smoothstep(-.26,.3,r.y)*2.2;
    return c;
}
vec3 veneer(vec2 x){
    vec2 u=mat2(.81,.586,-.586,.81)*x;
    u.y+=.065*valueNoise(u*vec2(1.5,2.4))+.009*valueNoise(u*vec2(2,9));
    float g=valueNoise(u*vec2(1.4,28.));
    float line=valueNoise(u*vec2(12,195));
    float pore=valueNoise(u*vec2(57,205));
    float ring=sin(89.*u.y+g*3.+valueNoise(u*6.));
    return vec3(.061,.032,.019)*(.32+g*.37+line*.41+.12*ring+.47*valueNoise(u*3.))
            *(1.-.54*smoothstep(.62,.94,pore));
}
vec3 photo(vec2 uv){
    vec3 ro=vec3(0,2.82,4.3);
    vec3 f=normalize(-ro),right=vec3(1,0,0);
    uv=mat2(.96377,-.26673,.26673,.96377)*uv;
    vec3 rd=normalize(f*5.92+uv.x*right+(uv.y-.112)*cross(right,f));
    float t=2.65;
    vec2 h;
    for(int i=0;i<144;i++){
        h=map(ro+rd*t);
        if(h.x<.00018 || t>11.)break;
        t+=h.x*.79;
    }
    if(t>11.||h.x>.001)return vec3(.0005);
    vec3 p=ro+t*rd,n=calcNormal(p,.00055);
    float rad=length(p.xz);
    vec3 L=normalize(vec3(-.78,1.,-.87)),r=reflect(rd,n);
    float sh=shadeRay(p+.0016*n,L);
    float ao=clamp(.44*map(p+n*.028).x/.028+.56*map(p+n*.135).x/.135,.045,1.);
    float grain=valueNoise(p.xz*258.);
    float brush=valueNoise(vec2(415.*rad,9.*p.x+5.*p.z));
    float fres=pow(1.-clamp(-dot(rd,n),0.,1.),4.);
    vec3 albedo=vec3(.018);
    vec3 spec=vec3(.025);
    float rough=.23;
    if(h.y==1.){
        albedo=veneer(p.xz);
        spec=vec3(.003);
        ao*=smoothstep(1.192,1.23,rad);
    }else if(h.y==2.){
        albedo=vec3(.018,.022,.028)*(.54+.76*brush);
        spec=vec3(.06,.076,.091)*(.42+.84*brush)*(.8+.36*grain);
        rough=.16;
    }else if(h.y==3.){
        albedo=vec3(.013,.015,.019)*(.66+.64*grain);
        spec=vec3(.018+.009*grain);
        rough=.29;
    }else if(h.y==4.){
        vec2 a=mat2(.94,-.341,.341,.94)*p.xz;
        a+=.0018*valueNoise(a*32.);
        float filterW=smoothstep(380.,820.,iResolution.y);
        vec2 thread=sin(183.*a);
        float weave=thread.x*thread.y;
        // Alternating warp and weft, with darker resin in the gaps.
        vec2 yarn=abs(thread);
        float ridge=mix(yarn.x,yarn.y,smoothstep(-.3,.3,weave));
        float fiber=mix(1.,.33+.74*ridge+.31*weave,filterW);
        albedo=vec3(.76,.304,.026)*(.63+.32*grain)*fiber;
        spec=vec3(.085,.053,.02)*fiber*fiber;
        rough=.32;
    }else{
        float lathe=valueNoise(vec2(rad*562.+p.y*351.,p.x*13.));
        spec=vec3(.54,.59,.65)*(.67+.52*lathe);
        albedo=vec3(.009);
        rough=.046;
        if(rad<.4){
            spec*=vec3(1.48,.76,.34);
            rough=.022;
        }
        if(h.y==6.){
            float head=length(boltXY(p));
            spec*= (.54+.41*grain)*(.12+.88*smoothstep(.018,.027,head));
        }
    }
    vec3 diffuse=vec3(1.,.84,.68)*2.5*sh*max(dot(n,L),0.);
    diffuse+=vec3(.19,.27,.41)*(.68+.32*n.y)*ao;
    vec3 env=studio(r,rough);
    if(rad<.4 && h.y==5.){
        // Approximate the moving cone in the curved metal reflection.
        float slope=.543;
        // Only advance along the reflected ray. A ray that clears
        // the mouth of the driver sees the studio instead.
        vec3 bounce=p;
        for(int j=0;j<7;j++){
            float radius=length(bounce.xz);
            float y=lift-.23+slope*(radius-.235)-.022*sin(5.984*clamp(radius-.235,0.,.525));
            bounce+=r*clamp((bounce.y-y)/max(.22,.64-r.y),0.,.3);
        }
        float radius=length(bounce.xz);
        float lit=.5+.5*dot(normalize(bounce.xz+vec2(.0001)),vec2(.75,.66));
        vec3 amber=vec3(.51,.32,.095)*(.08+lit*.94)*smoothstep(.237,.325,radius);
        float visible=(1.-smoothstep(.68,.8,radius))*(1.-smoothstep(.04,.12,bounce.y-lift));
        env=mix(env,amber,visible);
        env+=vec3(.23,.24,.25)*band(r.z-.8,.095,.16);
        env+=vec3(1.8,1.44,1.19)*powerSpot(r,vec3(.28,.56,.87),11.);
        env+=vec3(.46,.54,.65)*band(r.x+.39,.044,.084)*smoothstep(-.5,.25,r.y);
    }
    float shaft=.22+.78*exp(-squareF((p.x-.52*p.z-.14)*1.32));
    if(h.y==1.)shaft*=.48+.52*smoothstep(-1.6,.9,-p.z);
    if(h.y==4.)diffuse+=vec3(.19,.064,.007)*(1.-sh);
    if(h.y==2. || h.y==6.){
        // Anodized flange catches the broad window across its tool marks.
        float glint=powerSpot(r,vec3(-.13,.45,-.89),35.);
        env+=vec3(1.73,1.84,2.02)*glint;
    }
    vec3 c=albedo*diffuse*shaft*sqrt(ao)+env*(spec+fres*.09)*ao*mix(.31,1.,sh)*(.58+.42*shaft);
    c+=vec3(.58,.76,1.)*powerSpot(r,vec3(.82,.5,-.6),14.)*ao*(spec+fres*.11);
    if(h.y==1.)c+=vec3(.033,.049,.069)*pow(max(0.,dot(r,normalize(vec3(-.26,.55,-.87)))),36.)*sh*(.64+.36*grain);
    if(h.y==5. && rad<.4)c*=smoothstep(-.137,-.072,p.y);
    c*=exp(-.39*dot(uv,uv));
    if(DEBUG_MODE==2)return .5+.5*n;
    if(DEBUG_MODE==3)return fract(h.y*vec3(.31,.52,.73));
    if(DEBUG_MODE==6)return vec3(sh,ao,0.);
    return tonemapAgXPunchy(c*1.34);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=6.2831853*fract(iTime/3.);
    lift=travel*(.69*sin(phase*2.)+.31*sin(phase*3.+.42));
    lag=-.007*cos(phase*2.)-.0047*cos(phase*3.+.42);
    vec3 color=vec3(0.);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 sub=(vec2(i,j)+.5)/float(AA)-.5;
        color+=photo((2.*(fragCoord+sub)-iResolution.xy)/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(color/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
