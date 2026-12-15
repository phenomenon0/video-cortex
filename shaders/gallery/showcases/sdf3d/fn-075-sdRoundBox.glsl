#version 300 es
// float sdRoundBox(vec3 p, vec3 b, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-075-sdRoundBox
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
// Take 07 • interlocked transport
// @render time=1.2
#define AA 12   // 4, 8 or 12 samples per pixel

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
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

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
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
const float APERTURE=.096;
// Cap half-width .465, half-height .36, half-depth .795.
// Keep radius in [.04,.12] to retain the grip land.
const float RADIUS=.113;
const float TRAVEL=.27;
const float EXPOSURE=1.06;
float play,stopKey,level;
float windowPulse(float t,float a,float b){
    return smoothstep(a,a+.14,t)*(1.-smoothstep(b,b+.16,t));
}
float lift(float k){
    return .15-TRAVEL*(k==0.?play:(k==-1.?stopKey:0.));
}
void addPart(inout vec2 hit,float d,float id){
    if(d<hit.x) hit=vec2(d,id);
}
vec2 map(vec3 p){
    float well=sdRoundBox(p,vec3(2.56,.9,.89),.085);
    vec2 hit=vec2(max(p.y,-well-.025),1.);
    addPart(hit,p.y+.71,2.);
    addPart(hit,max(sdRoundBox(p,vec3(2.65,.052,.98),.05),-well),3.);
    // Recessed ventilation bank behind the meter.
    vec3 slot=vec3(p.x-.164*clamp(floor(p.x/.164+.5),-17.,17.),p.y,p.z+2.43);
    float vent=sdRoundBox(slot,vec3(.046,.19,.34),.045);
    hit.x=max(hit.x,-vent);
    vec3 screw=vec3(abs(p.x)-2.9,p.y,abs(p.z+.24)-1.08);
    addPart(hit,length(vec2(length(screw.xz)-.122,screw.y))-.021,11.);
    screw.xz=rot2(sign(p.x)*(.52+.23*sign(p.z+.24)))*screw.xz;
    float head=length(vec2(max(length(screw.xz)-.052,0.),screw.y+.025))-.061;
    addPart(hit,max(head,-max(abs(screw.x)-.014,.009-screw.y)),12.);
    for(int i=-2;i<=2;i++){
        float k=float(i);
        vec3 q=p-vec3(k,lift(k),0.);
        // Compressible backing pad spans from the well floor to the skirt.
        float padH=.5*(lift(k)-.51+.71);
        addPart(hit,sdRoundBox(p-vec3(k,padH-.71,0.),vec3(.31,padH,.51),.025),2.);
        float cap=sdRoundBox(q,vec3(.465,.36,.795),RADIUS);
        // Two transverse thumb ribs with eased ends.
        vec3 grip=q-vec3(0.,.356,.52);
        grip.z=abs(grip.z)-.056;
        float rib=sdRoundBox(grip,vec3(.353,.023,.023),.022);
        addPart(hit,min(cap,rib),6.+k);
        vec3 skirt=q+vec3(0.,.34,0.);
        float sleeve=sdRoundBox(skirt,vec3(.442,.17,.765),.039);
        addPart(hit,sleeve,2.);
    }
    vec3 m=p-vec3(0.,0.,-1.63);
    addPart(hit,sdRoundBox(m,vec3(2.42,.078,.265),.065),9.);
    addPart(hit,sdRoundBox(m,vec3(2.32,.085,.18),.025),10.);
    return hit;
}
float mask(float d){return 1.-smoothstep(-.004,.004,d);}
float glyph(vec2 u,float k){
    if(k==-2.){
        u.x-=.21*step(0.,u.x)-.105;
        return mask(max(u.x-.097,abs(u.y)*.82-u.x-.085));
    }
    if(k==-1.)return mask(max(abs(u.x),abs(u.y))-.142);
    if(k==0.)return mask(max(-u.x-.115,abs(u.y)*1.55+u.x-.21));
    if(k==1.)return mask(max(abs(abs(u.x)-.084)-.046,abs(u.y)-.175));
    return mask(length(u)-.165);
}
// Rectangular strip lights in reflection space.
float strip(vec2 u,vec2 b,float blur){
    vec2 d=abs(u)-b;
    return 1.-smoothstep(-blur,blur,max(d.x,d.y));
}
vec3 studio(vec3 r,float blur){
    vec3 e=vec3(.042,.059,.086)*(.65+.6*r.y);
    vec2 u=r.xy/max(.12,-r.z);
    u.x+=.25*u.y;
    e+=vec3(1.,.83,.62)*strip(u-vec2(-.72,1.14),vec2(.42,.89),blur)*5.4;
    e+=vec3(.62,.84,1.)*strip(u-vec2(.89,1.7),vec2(.19,.8),blur)*3.5;
    u=r.zy/max(.15,r.x);
    e+=vec3(.54,.76,1.)*strip(u-vec2(.35,.65),vec2(.22,1.),blur)*3.;
    u=r.xy/max(.1,r.z);
    e+=vec3(1.,.74,.48)*strip(u-vec2(-.4,.2),vec2(.6,.06),blur)*2.;
    return e;
}
vec3 shade(vec3 p,vec3 v,float id){
    if(id<0.)return vec3(.002);
    vec3 n=calcNormal(p,.001);
    vec3 l=normalize(vec3(-.85,.65,-.32));
    float occ=calcAO(p,n,.32);
    float sh=softShadow(p+n*.003,l,.007,2.,4.);
    vec3 base=vec3(.026,.046,.05);
    vec3 f0=vec3(.045);
    float blur=.24;
    vec3 glow=vec3(0);
    vec2 u=p.xz;
    float brush=valueNoise(u*vec2(3.,122.))-.5;
    float grain=valueNoise(u*vec2(12.,48.))-.5;
    float patina=valueNoise(u*5.);
    if(id==1.){
        base*=.8+.36*patina+.27*brush+.21*grain;
        f0=vec3(.05,.068,.075)*(.8+.21*brush);
        n=normalize(n+vec3(.012*grain,0.,.029*brush));
        blur=.5;
        // Sparse scuffs, each with a different direction, length and feather.
        for(int j=0;j<3;j++){
            vec2 a=rot2(.45*float(j)-.37)*u;
            float h=hash12(vec2(floor(a.y*8.),float(j)));
            float line=abs(fract(a.y*8.)-.1-.8*h);
            float scratch=(1.-smoothstep(.0,.035,line))*
                   (1.-smoothstep(.02,.12+h*.51,abs(a.x-7.*(fract(43.*h)-.5))));
            f0+=.085*scratch;
            base+=.038*scratch;
        }
        // Pad-printed meter scale, grouped in fives.
        float index=floor(p.x*10.);
        float tick=mod(index+22.,5.)==0.?.053:.026;
        if(abs(index+.5)<23.){
            float line=mask(max(abs(fract(p.x*10.)-.5)*.1-.006,abs(p.z+1.314-tick)-tick));
            base=mix(base,p.x>1.3?vec3(.76,.058,.021):vec3(.64,.56,.41),line);
        }
        // Inlaid pinstripes at the leading edge of the fascia.
        base=mix(base,vec3(.37,.25,.1),mask(abs(abs(p.z-1.29)-.026)-.006));
    }
    if(id==2.||id==9.||id==11.){base=vec3(.006);f0=vec3(.022);}
    if(id==3.||id==12.){
        base=vec3(.15,.095,.04);
        f0=vec3(.83,.52,.22)*(.85+.32*brush+.2*grain);
        if(id==12.)f0=vec3(.43);
        blur=.19+.08*patina;
        n=normalize(n+vec3(.012*grain,0.,.042*brush));
    }
    if(id>=4.&&id<=8.){
        float k=id-6.;
        u-=vec2(k,0.);
        vec3 q=p-vec3(k,lift(k),0.);
        bool ivory=k==0.;
        base=ivory?vec3(.82,.68,.43):vec3(.022,.025,.028);
        if(k==2.)base=vec3(.57,.021,.008);
        float pores=valueNoise(q*96.)-.5;
        float oil=valueNoise(q*8.);
        float wear=smoothstep(.29,.46,abs(q.x))+.4*smoothstep(.64,.8,abs(q.z));
        base*=.94+.12*oil+.16*pores;
        base+=wear*vec3(.04,.03,.02)*patina;
        float ink=glyph(u+vec2(0.,.105),k)*step(.96,n.y);
        base=mix(base,ivory?vec3(.007):vec3(.89,.78,.54),ink*(.97+.06*pores));
        blur=.25+.09*oil-.06*wear;
        n=normalize(n+vec3(pores,0.,valueNoise(q*54.)-.5)*.017+.012*vec3(oil,0.,patina));
    }
    if(id==10.){
        u.y+=1.63;
        float bars=mask(max(abs(fract(u.x*10.)-.5)*.1-.033,abs(u.y)-.082));

        float on=smoothstep(-.010,.010,level-(floor(u.x*10.)+23.5)/46.);
        vec3 lamp=u.x>1.3?vec3(6.,.14,.012):vec3(5.,1.67,.18);
        base=vec3(.007)+bars*vec3(.055,.029,.009);
        glow=lamp*on*(bars+.1*exp(-72.*u.y*u.y));
        blur=.11;
    }
    // Amber spill from the active segment bank.

    vec3 toLamp=vec3(clamp(p.x,-2.3,4.6*level-2.3),.13,-1.63)-p;
    vec3 spill=vec3(.26,.063,.008)*smoothstep(0.,.1,level)
        *exp(-3.8*length(toLamp))*(.25+max(dot(n,normalize(toLamp+vec3(0.,.0001,0.))),0.));
    vec3 refl=reflect(-v,n);
    vec3 F=f0+(1.-f0)*pow(1.-clamp(dot(n,v),0.,1.),5.);
    vec3 direct=vec3(2.1,1.68,1.16)*max(dot(l,n),0.)*sh;
    vec3 fill=vec3(.24,.32,.41)*(.76+.24*n.y)*occ*occ;
    vec3 bounced=vec3(.54,.31,.17)*max(0.,n.z)*occ;
    if(id==2.) F*=.035;
    return glow+spill+base*(direct+fill+bounced)+studio(refl,blur)*F*occ;
}
// Absolute tolerance preserves the small ribs at long focal lengths.
vec2 tracePanel(vec3 ro,vec3 rd){
    float t=(.56-ro.y)/rd.y;
    for(int i=0;i<160;i++){
        vec2 h=map(ro+t*rd);
        if(h.x<.00009)return vec2(t,h.y);
        t+=h.x;
    }
    return vec2(t,-1.);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=mod(iTime,3.);
    float phase=6.2831853*t/3.;
    play=windowPulse(t,.27,2.19);
    level=windowPulse(t,.39,2.17)*(.69+.15*sin(phase*5.)+.09*cos(phase*9.));
    stopKey=windowPulse(t,2.08,2.54);
    vec3 eye=vec3(-1.64,8.35,6.9);
    mat3 cam=cameraMatrix(eye,vec3(0.,.13,-.32),0.);
    vec3 col=vec3(0);
    for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i%2,(i/2)%2)-.5)*.5)-iResolution.xy)/iResolution.y;
        vec3 rd=cameraRay(cam,uv,5.45);
        // Fixed lens pattern prevents temporal noise in the brushed finish.
        float angle=2.399963*float(i);
        vec2 lens=vec2(cos(angle),sin(angle))*APERTURE*sqrt((float(i)+.5)/float(AA));
        vec3 ro=eye+cam*vec3(lens,0.);
        rd=normalize(eye-ro+rd*10.7/dot(rd,cam[2]));
        vec2 hit=tracePanel(ro,rd);
        col+=tonemapAgXPunchy(EXPOSURE*exp(-.105*dot(uv,uv))*shade(ro+rd*hit.x,-rd,hit.y));
    }
    fragColor=vec4(linearToSrgb(col/float(AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
