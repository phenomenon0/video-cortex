#version 300 es
// float opChamferUnion(float a, float b, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-131-opChamferUnion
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
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ---- shader-skills library: operators ----
// Union with a 45-degree chamfer of size r at the seam.
float opChamferUnion(float a, float b, float r) {
    return min(min(a, b), (a + b - r) * 0.70710678);
}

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
// Short wave | a straight key
// @render time=1.25
// Chamfer run and rise in scene units, up to .30 for this footprint.
const float FOOT=.27;
const float STROKE=.133626; // rounded contact tangent at full press
float phase,press,tilt;

mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float drum(vec3 p,float h,float r,float e){
    return sdCylinder(p,h-e,r-e)-e;
}
void take(inout vec2 hit,float d,float m){if(d<hit.x)hit=vec2(d,m);}
vec3 lever(vec3 p){
    p-=vec3(-.55,1.13,0);
    p.xy=turn(tilt)*p.xy;
    return p;
}
float screw(vec3 q,float a,float radius){
    q.xz=turn(a)*q.xz;
    return max(drum(q,.039,radius,.016),-sdRoundBox(q-vec3(0,.04,0),vec3(.017,.029,radius*1.2),.005));
}
float lead(vec3 p){
    return .78*length(vec2(p.y-.406+.843*(smoothstep(-4.83,-3.0,p.x)-1.),abs(p.z)-.748-.34*sin(min(0.,p.x+2.46)*1.69)));
}
vec2 map(vec3 p){
    vec2 h=vec2(p.y+.5,0.);
    take(h,sdRoundBox(p+vec3(0,.25,0),vec3(3.24,.25,1.32),.11),1.);
    // Ogee moulding and inset brass stringing.
    take(h,sdRoundBox(p+vec3(0,.39,0),vec3(3.29,.079,1.37),.06),1.);
    take(h,sdRoundBox(p+vec3(0,.282,0),vec3(3.247,.019,1.327),.009),2.);
    vec3 q=p;
    q.x+=.55;
    q.z=abs(q.z);
    float plate=sdRoundBox(q-vec3(0,.09,0),vec3(1.04,.09,1.04),.038);
    vec3 f=q-vec3(0,1.13,.49);
    vec3 arch=f;
    arch.y=max(0.,arch.y);
    float cheek=max(drum(arch.xzy,.16,.37,.028),.06-p.y);
    take(h,opChamferUnion(plate,cheek,FOOT),2.);
    take(h,drum(f.xzy,.21,.238,.025),3.);
    take(h,drum(q.xzy-vec3(0,0,1.13),.81,.142,.022),2.);
    take(h,screw((f-vec3(0,0,.32)).xzy,.52,.126),3.);
    vec3 bolt=vec3(abs(q.x)-.825,p.y-.187,q.z-.783);
    take(h,screw(bolt,1.+sign(q.x)*.67+sign(p.z)*.39,.122),3.);
    vec3 a=lever(p);
    take(h,sdRoundBox(a-vec3(.68,0,0),vec3(2.32,.101,.192),.022),3.);
    vec3 k=a-vec3(2.92,0,0);
    take(h,drum(k-vec3(0,.21,0),.14,.19,.02),2.);
    take(h,drum(k-vec3(0,.42,0),.103,.585,.065),4.);
    take(h,drum(k-vec3(0,.619,0),.172,.46,.11),4.);
    take(h,drum(k+vec3(0,.104,0),.049,.149,.014),2.);
    take(h,drum(k-vec3(0,.567,0),.021,.472,.012),2.);
    take(h,drum(k-vec3(0,.79,0),.014,.285,.01),2.);
    take(h,drum(k-vec3(0,.804,0),.014,.249,.008),4.);
    // rear travel stop
    vec3 stopP=p-vec3(-1.99,0,0);
    take(h,drum(stopP-vec3(0,.083,0),.083,.29,.021),2.);
    take(h,drum(stopP-vec3(0,.532,0),.47,.107,.012),3.);
    take(h,drum(stopP-vec3(0,.945,0),.084,.18,.018),2.);
    // contact pair
    vec3 c=p-vec3(1.35,0,0);
    take(h,drum(c-vec3(0,.09,0),.09,.29,.03),2.);
    take(h,drum(c-vec3(0,.39,0),.27,.163,.019),2.);
    take(h,drum(a-vec3(1.9,-.15,0),.051,.14,.016),2.);
    take(h,drum(c-vec3(0,.645,0),.016,.132,.009),3.);
    take(h,drum(c-vec3(0,.284,0),.069,.218,.016),2.);
    take(h,screw(a-vec3(1.9,.118,0),.83,.128),2.);
    // return spring
    vec3 s=p-vec3(.775,0,0);
    float top=1.13-.154/cos(tilt)-1.325*tan(tilt);
    take(h,drum(s-vec3(0,.055,0),.055,.249,.019),2.);
    vec3 seat=vec3(s.x,s.y-top,s.z);
    seat.xy=turn(tilt)*seat.xy;
    take(h,drum(seat-vec3(0,.026,0),.027,.247,.01),2.);
    float pitch=(top-.11)/6.;
    float y=s.y-.11-pitch*atan(s.z,s.x+.00001)/6.283185;
    float wire=length(vec2(length(s.xz)-.192,y-pitch*floor(.5+y/pitch)))-.034;
    take(h,max(wire,max(.091-s.y,seat.y-.025)),3.);
    // rear binding posts
    vec3 b=p-vec3(-2.46,0,0);
    b.z=abs(b.z)-.748;
    take(h,drum(b-vec3(0,.08,0),.08,.325,.025),2.);
    take(h,drum(b-vec3(0,.44,0),.35,.154,.018),3.);
    // Straight flutes cut only into the grip band.
    float band=1.-smoothstep(.069,.094,abs(b.y-.72));
    float flute=cos(32.*atan(b.z,abs(b.x)+.00001));
    take(h,drum(b-vec3(0,.72,0),.14,.27-.006*band*(1.+flute),.03),2.);
    take(h,drum(b-vec3(0,.506,0),.038,.24,.012),2.);
    take(h,drum(b-vec3(0,.304,0),.041,.24,.012),2.);
    take(h,screw(b-vec3(0,.864,0),.56*sign(p.z),.15),3.);
    take(h,max(lead(p)-.049,p.x+2.46),5.);
    return h;
}
// Folded softboxes in the reflected hemisphere.
vec3 studio(vec3 r,vec3 p){
    vec3 w=normalize(r+.176*p);
    float left=dot(w,normalize(vec3(-1,.55,.27)));
    float window=smoothstep(.56,.95,left)*(.28+.72*smoothstep(.03,.16,abs(w.y-.33)));
    vec3 l=vec3(.047,.069,.105)+.19*max(r.y,0.);
    l+=vec3(3.7,4.4,5.)*window;
    l+=vec3(6.,3.1,1.25)*smoothstep(.84,.998,dot(w,normalize(vec3(.8,.3,-.65))));
    l+=vec3(2.,2.3,3.)*smoothstep(.67,.94,w.y)*smoothstep(-.12,.2,abs(w.x+.16));
    l+=vec3(2.2,2.3,2.45)*smoothstep(.71,.98,w.z)*smoothstep(.04,.32,w.x+.46)*smoothstep(-.57,-.24,w.y);
    return mix(l,vec3(.135,.092,.065),smoothstep(.19,.66,-r.y));
}
vec3 shade(vec3 ro,vec3 rd){
    float t=0.;
    vec2 h;
    for(int i=0;i<150;i++){
        h=map(ro+t*rd);
        if(h.x<.0006 || t>54.) break;
        t+=.68*h.x;
    }
    vec3 p=ro+t*rd;
    if(h.y==0.)p=ro+rd*((-.5-ro.y)/rd.y);
    vec3 n=h.y==0.?vec3(0,1,0):calcNormal(p,.0025);
    vec3 light=normalize(vec3(-.82,1.,-.72));
    float sh=softShadow(p+n*.004,light,.006,6.,3.7);
    float ao=calcAO(p,n,.55);
    vec3 loc=p;
    vec3 arm=lever(p);
    if(h.y==4. || (abs(p.z)<.2 && abs(arm.y)<.102 && arm.x> -1.64)
       || (arm.x>1.7 && abs(p.z)<.2 && arm.y>-.202))loc=arm;
    float freckle=valueNoise(loc*51.);
    float patina=valueNoise(loc*6.)*.55+valueNoise(loc*17.)*.29+.16*freckle;
    vec3 grain=valueNoiseD(vec2(loc.x*5.+loc.z*9.,(loc.y+loc.z*.16)*88.));
    // Axle face has concentric tool marks, in contrast to the drawn bar.
    vec2 hub=p.xy-vec2(-.55,1.13);
    if(length(hub)<.25 && abs(p.z)>.665)
        grain=valueNoiseD(vec2(5.*hub.x,116.*length(hub)));
    float brush=grain.x;
    vec3 albedo=vec3(.011,.026,.031);
    float coat=.018;
    if(h.y==0.){
        vec2 uv=p.xz;
        float pores=valueNoise(uv*63.);
        float cloud=valueNoise(uv*1.8)*.62+valueNoise(uv*8.)*.38;
        float line=abs(uv.y-.105*uv.x+5.3);
        float gold=.43*(1.-smoothstep(.01,.047,min(line,abs(line-.147))));
        albedo=mix(albedo*(.15+cloud+pores*.5)*(.29+.71*smoothstep(-6.,1.,p.z)),vec3(.45,.229,.06),gold*.8);
        coat=.002+.003*pores;
    }
    if(h.y==1.){
        vec2 v=vec2(loc.x*.95,loc.z+loc.y*1.5);
        float bend=valueNoise(v*2.)+.25*valueNoise(v*6.);
        float ring=v.y*16.+bend*2.1;
        float oak=valueNoise(vec2(v.x*1.6,ring))*.65+valueNoise(vec2(6.*v.x,ring*5.))*.35;
        albedo=vec3(.125,.038,.016)*(.14+oak*oak*2.7)*(.72+.45*patina);
        coat=.014;
    }
    if(h.y==4.){albedo=vec3(.009,.005,.003);coat=.079;}
    if(h.y==5.){
        float braid=.5+.5*sin(79.*p.x+18.*p.y);
        albedo=(p.z>0.?vec3(.4,.029,.009):vec3(.015,.016,.019))*(.48+.7*braid);
    }
    if(h.y==2.||h.y==3.){
        n=normalize(n+vec3(.034*(patina-.5),.017*grain.z,.012*grain.y));
    }
    vec3 r=reflect(rd,n);
    vec3 env=studio(r,p);
    // Short reflection cone gives the shank and bearing their dark contact bands.
    if(h.y>0.){
        float visibility=1.;
        for(int j=0;j<5;j++){
            float travel=.036*exp2(float(j));
            float gap=map(p+.009*n+r*travel).x;
            visibility=min(visibility,smoothstep(-.01,.31*travel,gap));
        }
        env*=mix(vec3(.124,.091,.068),vec3(1.),visibility);
    }
    float fres=pow(1.-clamp(dot(n,-rd),0.,1.),5.);
    vec3 col=albedo*(.32+2.6*sh*max(dot(n,light),0.))+mix(coat,.4,fres)*env;
    if(h.y==2.||h.y==3.){
        vec3 metal=h.y==2.?vec3(.94,.564,.198):vec3(.52,.605,.72);
        float wear=smoothstep(.54,.91,patina);
        col=mix(metal,vec3(.94),fres)*(env+.19*sh*max(dot(n,light),0.))*(.64+.27*brush+.39*freckle)*(1.-wear*.59);
    }
    float edge=exp(-.056*dot(p.xz,p.xz));
    return tonemapAgXPunchy(col*mix(.12,1.,ao*ao)*(.37+edge));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    float clock=phase*3./6.2831853;
    // A (dot dash), including a small elastic return.
    press=smoothstep(.13,.26,clock)-smoothstep(.48,.66,clock)
         +smoothstep(.86,1.01,clock)-smoothstep(1.86,2.06,clock)
         +.055*pow(max(0.,1.-abs(clock-.719)*17.),2.)
         +.055*pow(max(0.,1.-abs(clock-2.12)*17.),2.);
    tilt=STROKE*press;
    vec3 ro=vec3(4.16+.18*sin(phase),5.21+.09*cos(phase),9.6);
    vec3 fw=normalize(vec3(0,.30,0)-ro);
    vec3 rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 uv=(2.*(fragCoord+vec2(i%2,i/2)*.5-.25)-iResolution.xy)/iResolution.y;
        col+=.25*shade(ro,normalize(fw*4.84+uv.x*rt+uv.y*cross(rt,fw)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
