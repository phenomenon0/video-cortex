#version 300 es
// float sdCone(vec3 p, float h, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-085-sdCone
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
// Resonance | HB on ivory engineering stock
// @render time=1.2
#define DEBUG_MODE 0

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
// Pointed cone with its base disk (radius r) at y = 0 and apex at y = h.
float sdCone(vec3 p, float h, float r) {
    return sdCappedCone(p - vec3(0.0, 0.5 * h, 0.0), 0.5 * h, r, 0.0);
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
const float cycle = 6.283185307;
const float period = 2.4;     // advance per three seconds
const float H = 1.56, R = .414;
const float bevel = .024;
const float core = .108;
vec3 axis,tip;
float travel;

vec3 localP(vec3 p){
    p-=tip;
    return vec3(dot(p,vec3(-axis.y,axis.x,0)),dot(p,axis),p.z);
}
// Intersect the sharpener's cut with a rounded hexagonal blank.
// The barrel continues past the base, with clearance around all six corners.
float pencil(vec3 p){
    vec3 q=localP(p);
    float taper=sdCone(vec3(q.x,H-q.y,q.z),H,R);
    float barrel=sdHexPrism(q.zxy,vec2(.321,8.));
    float continuation=max(H-.08-q.y,length(q.xz)-.38);
    return max(barrel,min(taper,continuation))-bevel;
}
vec3 normalP(vec3 p){
    vec2 e=vec2(.0012,0);
    return normalize(vec3(pencil(p+e.xyy)-pencil(p-e.xyy),
                          pencil(p+e.yxy)-pencil(p-e.yxy),
                          pencil(p+e.yyx)-pencil(p-e.yyx)));
}
float shadowP(vec3 p,vec3 l){
    float s=1.,t=.002;
    for(int i=0;i<38;i++){
        float d=pencil(p+t*l);
        s=min(s,3.4*d/t);
        t+=max(.002,d);
        if(t>4. || d<.0001) break;
    }
    return smoothstep(0.,1.,s);
}
float track(float x){
    float a=cycle*x/period;
    return .285*sin(a)+.113*sin(2.*a+.45)+.038*sin(3.*a);
}
// Paper coordinates wrap only along the direction of feed.
float stock(vec2 p,vec2 f){
    p.x=mod(p.x,period);
    return mix(valueNoise(p*f),valueNoise((p-vec2(period,0))*f),smoothstep(.0,period,p.x));
}
float band(float d,float w,float blur){
    return 1.-smoothstep(w-blur,w+blur,abs(d));
}
vec3 sheet(vec3 p,vec3 l){
    vec2 st=p.xz+vec2(travel,0);
    float blur=.0025+.011*pow(min(2.,abs(p.z-tip.z)),2.);
    float grain=stock(st,vec2(221,164));
    float fibre=stock(st+vec2(0,st.y*.21),vec2(48,109));
    float tooth=mix(.5,.6*grain+.4*fibre,.003/blur);
    vec3 c=vec3(.85,.755,.57)*(.53+.83*tooth+.09*stock(st,vec2(6.)));
    // Printed ruling and compass construction, seen through the focus falloff.
    vec2 grid=abs(mod(st+.1,.2)-.1);
    vec2 center=vec2(mod(st.x+.55,period)-1.2,st.y);
    float radius=length(center);
    float rule=band(min(grid.x,grid.y),.0016,blur)*.0025/blur;
    float arc=band(radius-.67,.003,blur)*.003/blur;
    float dash=band(st.y,.004,blur)*smoothstep(.38,.52,fract(st.x*10.));
    c*=1.-vec3(.62,.31,.14)*min(.85,rule+.88*arc+dash*.6);
    // Soft graphite rides the high fibres. Loose crumbs stay behind the point.
    float delta=st.y-track(st.x);
    float slope=(track(st.x+.003)-track(st.x-.003))/.006;
    float dist=abs(delta)*inversesqrt(1.+slope*slope);
    float past=1.-smoothstep(-.009,.01,p.x-tip.x);
    float width=.013+.012*tooth+.003*sin(st.x*cycle*6./period);
    float mark=band(dist,width,blur+.004);
    float dust=smoothstep(.82,.97,grain)*exp(-15.*dist);
    float smear=.35*exp(-36.*dist)*fibre;
    float ink=clamp(mark*(.63+.64*tooth)+smear+dust,0.,1.)*past;
    c=mix(c,vec3(.013,.017,.022)+.12*(1.-grain)*(1.-grain),ink);
    float sh=shadowP(p,l);
    float ao=1.-.94*exp(-7.*max(.0,pencil(p)));
    float window=.31+.69*smoothstep(-1.65,-.12,p.z-.48*p.x);
    return c*(vec3(.18,.22,.28)*ao+sh*vec3(1.26,1.14,.94)*window);
}
float boxMark(vec2 p,vec2 r){
    vec2 d=abs(p)-r;
    return max(d.x,d.y);
}
// Foil stamp in face coordinates. Two bowls share the vertical stem of B.
float stamp(vec2 uv){
    vec2 v=uv+vec2(.09,0);
    float h=min(boxMark(vec2(abs(v.x)-.048,v.y),vec2(.012,.09)),
                boxMark(v,vec2(.05,.012)));
    v=uv-vec2(.022,0);
    float b=boxMark(v,vec2(.012,.09));
    v.y=abs(v.y)-.042;
    v.x-=.054;
    b=min(b,abs(length(vec2(max(v.x,0.),v.y))-.036)-.012);
    b=max(b,-v.x-.066);
    return min(min(h,b),abs(length(uv*vec2(.66,1.))-.144)-.005);
}
vec3 finishP(vec3 p,vec3 n,vec3 view,vec3 l){
    vec3 q=localP(p);
    float rad=length(q.xz);
    vec2 face=vec2(q.y-1.816,dot(q.xz,vec2(.8660254,-.5)));
    float a=atan(q.z,q.x+.000001);
    vec3 g=q*vec3(130.,6.,115.);
    float broad=valueNoise(g*.37);
    float grain=valueNoise(g+2.*broad);
    float pores=valueNoise(g*2.3);
    float scratch=valueNoise(vec2(q.y*126.,a*2.));
    float paint=sdHexPrism(q.zxy,vec2(.321,8.))-.017+.004*(grain-.5)+.002*(pores-.5);
    bool lead=rad<core+.003*(grain-.5);
    bool enamel=paint>0.;
    float foil=1.-smoothstep(-.002,.002,stamp(face));
    float trim=band(abs(face.y)-.168,.003,.002)*smoothstep(.32,.34,dot(q.xz,vec2(.5,.8660254)));
    foil=max(foil,trim)*smoothstep(.09,.34,pores);
    // Longitudinal cedar cells and transverse blade striations.
    vec3 wood=mix(vec3(.23,.075,.026),vec3(.97,.63,.34),
                  clamp(.23*broad+.54*grain+.22*pores+.18*scratch,0.,1.));
    wood*=1.-.36*smoothstep(.68,.88,grain);
    vec3 c=wood;
    vec3 spec=vec3(.048);
    float rough=.33;
    if(lead){
        c=vec3(.021,.022,.026)*(.45+grain);
        rough=.19;
        spec=vec3(.36,.4,.45)*(.53+.43*pores);
    }else if(enamel){
        c=mix(vec3(.003,.045,.052),vec3(.009,.145,.136),.4*grain+.6*broad);
        c=mix(c,vec3(.45,.22,.046),foil);
        rough=.125;
        spec=mix(vec3(.088),vec3(.95,.58,.19),foil);
    }
    vec3 tangent=normalize(cross(axis,n)+vec3(.00001));
    vec3 cut=tangent*(grain-.5)+axis*(scratch-.5);
    vec3 polish=tangent*(pores-.5)+axis*(broad-.5);
    n=normalize(n+(enamel?.014*polish:lead?.082*cut:.094*cut));
    vec3 refl=reflect(-view,n);
    float key=max(0.,dot(n,l));
    float bounce=max(0.,-n.y);
    float edge=pow(1.-clamp(dot(n,view),0.,1.),4.);
    // Reflected strip lights, flag and the warm desk under the barrel.
    float strip=band(refl.y-.69+.36*p.x,.075,rough);
    float rim=band(refl.y-.93,.05,rough);
    float panel=smoothstep(.15,.94,refl.z+.31*refl.x);
    vec3 env=vec3(.74,.91,1.)*(strip*2.9+rim*3.3+.13*panel)
             +vec3(.43,.35,.23)*max(0.,-refl.y);
    if(lead)env+=vec3(.83,.92,1.)*1.8*band(refl.y-.39,.081,.18);
    env+=vec3(1.,.79,.52)*4.*pow(max(0.,dot(refl,l)),18.);
    vec3 lit=c*(vec3(.14,.18,.23)+vec3(1.74,1.48,1.22)*key+vec3(.69,.43,.21)*bounce);
    lit+=env*(spec+edge*.25)*(enamel?1.:lead?.75:.44);
    lit+=foil*vec3(.71,.36,.08)*(.44+.48*grain);
    if(DEBUG_MODE==2)return .5+.5*n;
    if(DEBUG_MODE==3)return lead?vec3(.08):enamel?vec3(.1,.4,.5):vec3(.8,.4,.2);
    return lit*(1.-.85*exp(-21.*max(p.y,0.)));
}
vec3 photo(vec2 uv){
    vec3 view=vec3(0,.48,.8772685);
    vec3 p=vec3(uv.x,.38+view.z*uv.y,-view.y*uv.y)+view*3.;
    float t=p.y/view.y;
    float a=0.;
    for(int i=0;i<88;i++){
        float d=pencil(p-view*a);
        if(d<.00018||a>=t)break;
        a+=d;
    }
    vec3 l=normalize(vec3(-.88,1.,-.28));
    if(a>=t)return sheet(p-view*t,l);
    p-=view*a;
    return finishP(p,normalP(p),view,l);
}
void mainImage(out vec4 color,in vec2 fragCoord){
    float phase=fract(iTime/3.);
    travel=period*phase;
    axis=normalize(vec3(.81,.586+.043*sin(cycle*phase),0));
    tip=vec3(-.58,bevel,track(travel-.58));
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(.75,.25);
        if(i==1)offset=vec2(-.25,.75);
        if(i>=2)offset=i==2?vec2(-.75,-.25):vec2(.25,-.75);
        offset/=iResolution.y;
        col+=.25*tonemapAgXPunchy(photo(uv+offset)*(1.-.105*dot(uv,uv)));
    }
    color=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
