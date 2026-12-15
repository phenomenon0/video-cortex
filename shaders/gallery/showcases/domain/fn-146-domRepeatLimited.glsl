#version 300 es
// vec3 domRepeatLimited(vec3 p, vec3 s, vec3 lim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-146-domRepeatLimited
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
// Chroma organ • @render time=1.2
#define DEBUG_MODE 0
#define AA 3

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
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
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

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// ---- shader-skills library: domain ----
// Repetition limited to cells -lim..+lim on each axis (2*lim + 1 copies).
vec2 domRepeatLimited(vec2 p, vec2 s, vec2 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }
vec3 domRepeatLimited(vec3 p, vec3 s, vec3 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }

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
const vec3 pitch=vec3(1.,9.,1.);
const vec3 limits=vec3(5,0,1);
float phase;

vec3 localPoint(vec3 p,out vec3 id){
    vec3 q=domRepeatLimited(p,pitch,limits);
    id=floor((p-q)/pitch+.5);
    return q;
}
float rise(vec3 id){
    float t=phase-.56*id.x+.68*id.z;
    return 3.28-.69*id.z+.49*cos(t)+.14*cos(2.*t-.51)+.48*hash13(id+9.);
}
vec2 spin(vec2 p,float a){
    return mat2(cos(a),sin(a),-sin(a),cos(a))*p;
}
float twist(vec3 id){
    return hash13(id+36.)*1.04+.10*sin(phase-.56*id.x+.68*id.z-.45);
}
float facet(vec2 p){
    p=abs(p);
    return max(p.y,dot(p,vec2(.8660254,.5)));
}
// Return the real surface distance for shading, bounding traversal separately.
vec2 model(vec3 p,out float guard){
    vec3 id,q=localPoint(p,id);
    float r=length(q.xz);
    float y=q.y-rise(id);
    float shaft=sdHexPrism(vec3(spin(q.xz,twist(id)),y+4.),vec2(.347,4.))-.025;
    float cone=(r+.285*y-.031)*.961;
    float pen=max(-smin(-shaft,-cone,.013),-.91-p.y);
    float block=sdRoundBox(p+vec3(0,.56,0),vec3(5.78,.56,1.78),.085);
    block=max(block,min(.446-r,p.y+.91));
    float lip=sdBox(vec2(r-.463,p.y-.007),vec2(.012,.021))-.008;
    // Routed joint and domed brass fasteners.
    block+=.009*(1.-smoothstep(.0,.031,abs(p.y+.86)));
    vec3 bolt=vec3(abs(p.x)-5.34,p.y+.43,p.z-1.73);
    float screw=length(bolt)-.125;
    screw=max(screw,min(.015-abs(dot(bolt.xy,vec2(.8,.6*sign(p.x)))),bolt.z-.096));
    vec2 hit=pen<block?vec2(pen,1):vec2(block,2);
    if(screw<hit.x)hit=vec2(screw,4);
    if(lip<hit.x)hit=vec2(lip,3);
    // Next rim is .517 from the cell centre at its closest.
    vec2 nearest=abs(q.xz);
    if(abs(p.x)>5.5)nearest.x=0.;
    if(abs(p.z)>1.5)nearest.y=0.;
    float span=max(nearest.x,nearest.y);
    guard=min(.573-span,max(.517-span,p.y-.036));
    return hit;
}
vec2 map(vec3 p){
    float guard;
    return model(p,guard);
}
vec3 pigment(vec3 id){
    float x=(id.x+5.+.32*id.z)*.1;
    vec3 c=mix(vec3(.27,.003,.025),vec3(.96,.065,.009),smoothstep(-.06,.23,x));
    c=mix(c,vec3(1.,.61,.047),smoothstep(.22,.4,x));
    c=mix(c,vec3(.005,.37,.21),smoothstep(.4,.575,x));
    c=mix(c,vec3(.007,.27,.41),smoothstep(.57,.7,x));
    c=mix(c,vec3(.018,.041,.245),smoothstep(.69,.87,x));
    return mix(c,vec3(.245,.022,.164),smoothstep(.86,1.06,x))*(.67+.44*hash13(id+5.));
}
float shadow(vec3 p,vec3 l){
    float t=.018,s=1.;
    for(int i=0;i<82;i++){
        float guard;
        float d=model(p+t*l,guard).x;
        s=min(s,5.*d/t);
        if(d<.001||t>5.||p.y+t*l.y>5.3)break;
        t+=min(d,guard);
    }
    return smoothstep(.0,1.,s);
}
float walnut(vec3 p){
    float bend=.08*valueNoise(p.xz*.7)+.012*sin(p.x*3.+p.z);
    bend+=.033*valueNoise(p*vec3(1.4,5,5))+.09*exp(-2.*abs(p.x+2.));
    float ring=length(vec2(p.y+bend-1.3,p.z+.6))+.025*valueNoise(p*vec3(1,6,6));
    return .42+.29*valueNoise(vec2(p.x*.65,ring*26.))+
           .21*sin(48.*ring+.6*sin(ring*65.))+.25*valueNoise(p*vec3(3,86,86));
}
vec3 paint(vec3 p,vec3 v,float m){
    vec3 id,q=localPoint(p,id);
    vec3 n=calcNormal(p,.003);
    vec3 ink=pigment(id);
    q.y-=rise(id);
    q.xz=spin(q.xz,twist(id));
    float r=length(q.xz);
    vec3 u=q+id*5.;
    float pores=valueNoise(u*vec3(79,6,79));
    float grain=valueNoise(u*vec3(23,1.5,23));
    float fiber=valueNoise(u*vec3(131,14,131));
    float stria=sin(97.*q.y+3.*grain);
    float woodTone=.29+.49*pores+.49*grain+.22*fiber+.058*stria;
    vec3 cedar=vec3(.82,.434,.202)*woodTone;
    float cut=(r+.285*q.y-.031)*.961;
    float coat=1.-smoothstep(-.009,-.001,cut+.004*(fiber-.5));
    float core=1.-smoothstep(.14,.151,r+.014*(pores-.5));
    vec3 albedo=mix(cedar,ink*(.85+.22*grain+.13*pores),coat);
    albedo=mix(albedo,ink*(.46+.48*fiber),core);
    // Two foil rules, stamped clear of the scalloped cut.
    float foil=1.-smoothstep(.009,.019,abs(abs(q.y+1.56)-.043));
    foil*=smoothstep(.11,.42,pores);
    // Stamped lozenge beneath the rules on each flat.
    float axis=abs(q.y+1.84);
    float side=sqrt(max(.0,r*r-facet(q.xz)*facet(q.xz)));
    float stamp=abs(axis+side*1.6-.118);
    foil=max(foil,1.-smoothstep(.009,.024,stamp));
    float polish=.04+.86*coat+.13*core;
    float ao=.15+.85*smoothstep(-.09,1.25,p.y);
    ao*=.52+.48*smoothstep(1.45,3.75,p.y+.49*id.z);
    vec3 gold=vec3(.85,.43,.108);
    if(m>1.5){
        albedo=vec3(.09,.029,.011)*pow(max(.01,walnut(p)),1.65);
        polish=.23;
        ao=.35+.65*smoothstep(.38,.64,r);
        if(p.y<-.15)ao=.85;
        if(p.y<-.875)albedo*=.38;
        float seam=smoothstep(.008,.038,abs(p.y+.86));
        ao*=.25+.75*seam;
        polish*=seam;
        if(m>3.5)ao=.85;
        foil=m>2.5?1.:0.;
    }
    albedo=mix(albedo,gold*.52,foil);
    polish=mix(polish,1.45,foil);
    vec3 l=normalize(vec3(-.94,.55,.17));
    vec3 rim=normalize(vec3(.55,.52,-.83));
    float sun=shadow(p+.007*n,l);
    float kick=shadow(p+.007*n,rim);
    vec3 c=albedo*(ao*vec3(.145,.19,.28)+sun*max(dot(n,l),0.)*vec3(3.25,2.65,1.98)
                       +kick*max(dot(n,rim),0.)*vec3(3.6,4.08,4.4));
    vec3 refl=reflect(-v,n);
    float rough=.105+.055*grain+.017*pores;
    if(m>1.5)rough=.32;
    // Narrow reflected window in the clear coat.
    float pane=exp(-pow(abs((refl.x+.59)/.076),2.))*smoothstep(.1,.5,refl.z);
    c+=vec3(.67,.83,1.)*pane*polish*ao*(.055+.15*grain);
    float strip=exp(-pow(abs((refl.x+.85)/rough),2.))*smoothstep(-.48,.1,refl.z);
    float edge=pow(max(dot(refl,normalize(vec3(.72,-.2,-.7))),0.),12.);
    float fres=.08+.92*pow(1.-clamp(dot(v,n),0.,1.),4.);
    c+=mix(vec3(1),gold,foil)*polish*(.7+.55*pores)*
       (vec3(1.,.86,.67)*strip*(.28+fres)*(.17+.83*sun)+
        vec3(.64,.88,1.)*edge*(.28+fres)*(.2+.8*kick)+.085*fres)*ao;
    c+=mix(vec3(1.),gold,foil)*(.015+.13*polish+.95*foil)
       *exp(-65.*pow(abs(refl.z-.82),2.))*smoothstep(-.2,.65,refl.y)*(.12+.88*sun);
    c+=albedo*.105*ao*max(n.z,0.);
    if(DEBUG_MODE==2)return n*.5+.5;
    return c;
}
vec3 studio(vec3 ro,vec3 rd,vec2 uv){
    vec3 p=ro-rd*((ro.y+1.12)/rd.y);
    float d=length(max(abs(p.xz)-vec2(5.7,1.7),0.));
    float fall=smoothstep(3.,16.,-p.z);
    float occlusion=(.1+.9*smoothstep(0.,1.1,d))*(.25+.75*smoothstep(-1.,1.,p.z+.3*p.x));
    float slate=.39+.26*valueNoise(p.xz*1.4)+.16*valueNoise(p.xz*7.)+.19*valueNoise(p.xz*42.);
    float keyVisibility=1.;
    if(d<7.)keyVisibility=mix(shadow(p+vec3(0,.012,0),normalize(vec3(-.94,.55,.17))),1.,smoothstep(3.,7.,d));
    vec3 desk=vec3(.048,.062,.077)*occlusion*slate*(.35+.65*keyVisibility);
    vec3 back=vec3(.007,.016,.022)+vec3(.09,.15,.17)*exp(-1.8*length(uv-vec2(-1.,.51)));
    float window=uv.x-.18*uv.y;
    back*=.45+.55*smoothstep(.03,.23,abs(window+1.4));
    back+=vec3(.29,.163,.077)*exp(-4.*length(uv-vec2(1.58,.8)));
    return mix(desk,back,fall);
}
vec3 sampleRay(vec2 uv){
    vec3 v=normalize(vec3(-.24,.27,1.));
    vec3 right=normalize(cross(vec3(0,1,0),v));
    vec3 ro=vec3(0,1.82,0)+v*32.;
    vec3 rd=normalize(-7.42*v+right*uv.x+cross(v,right)*uv.y);
    float t=26.;
    for(int i=0;i<210;i++){
        vec3 p=ro+rd*t;
        float guard;
        vec2 h=model(p,guard);
        if(h.x<.001)return paint(p,-rd,h.y);
        t+=max(min(h.x*.94,guard),max(abs(p.x)-5.78,abs(p.z)-1.856));
        if(t>38.||p.y< -1.12)break;
    }
    return studio(ro,rd,uv);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 sum=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgX(sampleRay(uv)*1.36/(1.+.13*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
