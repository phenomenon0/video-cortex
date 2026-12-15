#version 300 es
// float sdCappedCone(vec3 p, float h, float r1, float r2) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-084-sdCappedCone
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
// Carmine / The solar ephemeris
// @render time=1.94
#define AA 3

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Capped cone (frustum) from y = -h (radius r1) to y = +h (radius r2). Set r2 = 0 for a pointed cone. Exact everywhere, including the base cap. Points below the base are outside.
float sdCappedCone(vec3 p, float h, float r1, float r2) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 top = vec2(r2, h);
    vec2 side = vec2(r2 - r1, 2.0 * h);
    vec2 toCap = vec2(q.x - min(q.x, (q.y < 0.0) ? r1 : r2), abs(q.y) - h);
    vec2 toSide = q - top + side * clamp(dot(top - q, side) / dot2(side), 0.0, 1.0);
    float s = (toSide.x < 0.0 && toCap.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot2(toCap), dot2(toSide)));
}
// Hexagonal prism along Z. h.x = inradius of the hexagon, h.y = half-length.
float sdHexPrism(vec3 p, vec2 h) {
    const vec3 k = vec3(-0.8660254, 0.5, 0.57735027);
    p = abs(p);
    p.xy -= 2.0 * min(dot(k.xy, p.xy), 0.0) * k.xy;
    vec2 d = vec2(length(p.xy - vec2(clamp(p.x, -k.z * h.x, k.z * h.x), h.x)) * sign(p.y - h.x),
                  p.z - h.y);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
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
const float tau=6.2831853;
vec3 tip,axis,U,V;
float phase;
const vec2 center=vec2(-.78,0.);
const float orbit=.48;
float focus(vec3 p){
    return .001+.019*smoothstep(.28,2.6,abs(p.z-tip.z));
}
vec3 localPoint(vec3 p){
    p-=tip;
    return vec3(dot(U,p),dot(axis,p),dot(V,p));
}
// Single sharpening cut through a rounded hexagon. The core ends in
// a small disk. Rounding is applied after the intersection.
float blade(vec3 q){
    return sdCappedCone(q-vec3(0,1.35,0),1.35,.028,.678);
}
float hexBody(vec3 q){
    return sdHexPrism(q.xzy,vec2(.417,8.))-.028;
}
float pencil(vec3 p){
    vec3 q=localPoint(p);
    return max(hexBody(q),min(blade(q),2.48-q.y))-.005;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.0003,0);
    return normalize(vec3(pencil(p+e.xyy)-pencil(p-e.xyy),pencil(p+e.yxy)-pencil(p-e.yxy),pencil(p+e.yyx)-pencil(p-e.yyx)));
}
float shade(vec3 p,vec3 l){
    float t=.001,s=1.;
    for(int i=0;i<56;i++){
        float d=pencil(p+t*l);
        s=min(s,3.3*d/t);
        t+=max(.0003,d*.7);
        if(s<.001||t>6.)break;
    }
    return clamp(s,0.,1.);
}
float line(float d,float w,float blur){
    return (1.-smoothstep(max(0.,w-blur),w+blur,abs(d)))*min(1.,1.6*w/blur);
}
// Blue cotton rag with a two-colour celestial chart
vec3 paper(vec3 p,vec3 l){
    vec2 u=p.xz-center;
    float r=length(u), a=atan(u.y,u.x+.000001);
    float blur=focus(p)+1.18/iResolution.y;
    float fibre=valueNoise(p.xz*vec2(90,166)+valueNoise(p.xz*33.)*2.);
    float fine=valueNoise(p.xz*218.);
    float tooth=mix(.5,.65*fibre+.35*fine,min(1.,.004/blur));
    float stain=valueNoise(p.xz*3.)+.45*valueNoise(p.xz*14.);
    vec3 c=vec3(.012,.039,.069)*(.47+.49*stain+.57*tooth);
    // Parallels, ecliptic, right ascension and minute divisions
    vec2 v=u-vec2(.12,-2.08);
    float R=length(v), A=atan(v.x,v.y+.00001);
    float grid=line(fract(R*2.4)-.5,.005,2.4*blur);
    grid+=line(sin(12.*A)*R/12.,.0018,blur);
    float rim=line(R-2.88,.005,blur)+line(R-3.02,.002,blur);
    float tick=mod(A*240./tau+.5,1.)-.5;
    float mark=1.-smoothstep(.04,.045,abs(mod(A*48./tau+.5,1.)-.5));
    rim+=line(tick*R*tau/240.,.003,blur)*(1.-smoothstep(.028,.028+blur,abs(R-2.925)-.024*mark));
    c+=vec3(.12,.24,.31)*grid*.42+vec3(.49,.30,.119)*rim;
    // Printed stars with varied ink coverage
    vec2 st=p.xz*3.4;
    vec2 id=floor(st);
    vec2 d=(fract(st)-.18-.64*hash22(id))/3.4;
    float w=hash12(id+14.);
    float radius=.003+.023*pow(w,8.);
    float star=line(length(d),radius,blur);
    if(w>.96)star+=line(min(abs(d.x),abs(d.y)),.003,blur)*line(length(d),.049,blur);
    c+=vec3(.86,.76,.53)*star;
    float rings=line(r-.57,.003,blur)+line(r-.605,.0016,blur);
    rings+=line(r-.24,.002,blur)+line(r-.205,.004,blur);
    float rays=sin(12.*a)*r/12.;
    rings+=line(rays,.004,blur)*line(r-.126,.052+.025*cos(12.*a),blur);
    c+=vec3(.85,.49,.155)*(rings+.84*line(r,.055,blur));
    c*=.65+.7*tooth;
    // Fresh wax burnishes the existing line, fading as the tool returns
    float age=fract((phase-a)/tau);
    float fresh=exp(-4.*age)+smoothstep(.985,1.,age)*(1.-exp(-4.));
    float dr=r-orbit+.003*sin(8.*a)+.002*sin(19.*a);
    float ink=line(dr,.014+.006*fresh+.008*sin(a*2.+1.),blur+.004);
    ink*=smoothstep(.17,.55,tooth+.11*fresh);
    c=mix(c,vec3(1.55,.114,.018)*(.65+tooth+fresh),ink);
    float dust=valueNoise(p.xz*124.);
    c+=vec3(1.,.085,.008)*smoothstep(.76,.95,dust)*exp(-abs(dr)*18.);
    float vis=shade(p,l);
    float light=exp(-.27*pow(abs(p.z+.44*p.x-.04),2.));
    return c*(vec3(.115,.17,.25)+vis*vec3(1.5,1.34,1.16)*light)*(1.-.94*exp(-9.*pencil(p)));
}
vec3 paint(vec3 p,vec3 rd,vec3 l){
    vec3 q=localPoint(p);
    vec3 n=normalAt(p);
    float a=atan(q.z,q.x+1.e-8);
    float grain=valueNoise(q*135.);
    // Longitudinal cedar fibres, cut across growth rings
    vec2 g=q.xz+vec2(.013,-.03)*q.y;
    float strata=length(g+vec2(.49,-.21))+.007*valueNoise(g*19.);
    float growth=valueNoise(vec2(strata*103.,q.y*1.7));
    float pores=valueNoise(g*184.+.8*valueNoise(q*12.));
    float tool=sin(214.*q.y+4.*a+2.*valueNoise(q*21.));
    vec3 c=mix(vec3(.32,.108,.025),vec3(1.24,.79,.41),growth*.55+pores*.45);
    c*=.78+.36*grain+.063*tool;
    float rough=.35, foil=0.;
    float edge=min(blade(q),2.48-q.y)-hexBody(q)+.006*(grain-.5);
    if(length(q.xz)<.151+.004*(grain-.5)){
        c=vec3(1.12,.044,.007)*(.44+grain+.11*tool);
        rough=.26;
    }else if(edge<.0){
        c=vec3(.78,.025,.005)*(.84+.24*grain);
        rough=.175;
        // Hot stamped double rule and lozenge on each facet
        float f=cos(3.*a)*.148;
        float gold=line(abs(q.y-2.34)-.061,.009,.003);
        gold+=line(abs(f)+abs(q.y-2.34)-.038,.008,.003);
        gold*=smoothstep(.08,.28,grain);
        c=mix(c,vec3(1.34,.68,.134),gold);
        foil=gold;
        rough-=.05*gold;
    }
    n=normalize(n+(vec3(grain,valueNoise(q*64.),valueNoise(q*43.))-.5)*rough*.14);
    vec3 refl=reflect(rd,n);
    float key=max(0.,dot(n,l));
    float rim=pow(max(0.,dot(n,normalize(vec3(-.2,.48,-1)))),3.);
    vec3 diffuse=c*(vec3(.16,.153,.165)+key*vec3(1.52,1.29,1.05)+rim*vec3(1.3,.7,.34));
    float strip=exp(-abs(refl.y-.78)/(rough*.85));
    float side=exp(-abs(refl.y+.57)/(rough*.42));
    vec3 spec=(vec3(1.,.92,.77)*strip+vec3(.32,.46,.61)*side)*(.048/rough);
    // A long softbox reflected across the rolled arris
    float bar=exp(-pow(abs(refl.y-.25)/(.045+.29*rough),2.));
    spec+=vec3(1.,.87,.69)*bar*.014/(rough*rough);
    spec+=foil*vec3(1.,.56,.11)*(.22+.7*abs(refl.y));
    return (diffuse+spec)*(.19+.81*smoothstep(0.,.24,p.y));
}
vec3 photo(vec2 uv){
    vec3 rd=normalize(vec3(0,-.77,-1));
    vec3 ro=vec3(0,.57,0)-rd*5.+1.21*vec3(uv.x,-rd.z*uv.y,rd.y*uv.y);
    vec3 l=normalize(vec3(-.69,1.,-.46));
    float end=-ro.y/rd.y,t=0.;
    for(int i=0;i<100;i++){
        vec3 p=ro+t*rd;
        float d=pencil(p);
        if(d<.00025)return paint(p,rd,l);
        t+=d;
        if(t>end)break;
    }
    return paper(ro+rd*end,l);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=tau*fract(iTime/3.);
    axis=normalize(vec3(.86,.55+.038*sin(phase),.05+.066*cos(phase)));
    U=normalize(cross(axis,vec3(0,0,1)));
    V=cross(U,axis);
    float roll=.23+.091*sin(phase+.7);
    U=U*cos(roll)+V*sin(roll);
    V=cross(U,axis);
    // Lowest point on the rim follows the pigment path even as the grip rolls.
    vec3 low=normalize(axis*axis.y-vec3(0,1,0));
    tip=vec3(center.x,.005,0)-.028*low+orbit*vec3(cos(phase),0,sin(phase));
    vec3 c=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        c+=tonemapAgXPunchy(photo(uv)*max(.18,1.38-.21*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
