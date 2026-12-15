#version 300 es
// vec4 hexGrid(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-068-hexGrid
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
// Canopy sentinel | the pause between two fixations
// @render time=0.55
#define DEBUG_MODE 0 // 2 normals | 3 cell IDs
#define AA 4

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

// ---- shader-skills library: pattern ----
// Hexagonal tiling with unit spacing between neighboring centers. Neighbors sit left/right, so hexes are pointy-top. Returns vec4(local offset from the hex center, integer-valued hex id).
vec4 hexGrid(vec2 p) {
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 a = mod(p, s) - 0.5 * s;
    vec2 b = mod(p - 0.5 * s, s) - 0.5 * s;
    vec2 local = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 center = p - local;
    vec2 id = floor(vec2(center.x * 2.0, center.y * 1.1547005) + 0.5);
    return vec4(local, id);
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
const float FRAME = 2.84;
const float SCAN = .31;
const vec3 KEY = vec3(-.76,.58,.31);
vec2 aim;
float pupil;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float grain(vec2 p){return valueNoise(p)-.5;}
float crest(vec2 p){
    return 1.82*exp(-.103*dot(p,p))-.028*sq(p.y-.4*p.x);
}
// Three paired supports. A smooth maximum rounds the scale corners.
float roundedCell(vec2 p){
    vec3 a=abs(vec3(p.x,.5*p.x+.8660254*p.y,.5*p.x-.8660254*p.y));
    a*=a;
    a=a*a*a;
    return .51-pow(dot(a,vec3(1)),1./6.);
}
vec4 scales(vec2 p){
    float r=length(p);
    vec2 q=p*(1.52+2.5/(.5+r)) + vec2(.23*p.y,0.);
    q+=.45*vec2(grain(p*1.3),grain(p*1.3+31.))+.095*vec2(grain(p*5.),grain(p*5.+8.));
    return hexGrid(q);
}
float opening(vec2 p){
    return length(p*vec2(.94,1.09))+.026*sin(5.*p.x+1.7*p.y)+.013*grain(p*6.);
}
float hide(vec2 p){
    vec4 h=scales(p);
    float d=roundedCell(h.xy);
    float r=opening(p);
    float fade=smoothstep(1.15,1.62,r);
    float dome=(1.-exp(-max(d,0.)*10.))*(1.-dot(h.xy,h.xy)*1.42);
    float ridges=grain(p/ max(length(p),.3)*24.+r*1.4);
    float rim=.17*bell((r-1.125)*14.)+.085*bell((r-1.31)*14.)-.065*bell((r-1.215)*23.);
    return crest(p)+fade*dome*(.096+.087*hash12(h.zw))+
        (1.-fade)*(rim+.056*ridges)-.08*bell((r-2.83)*4.);
}
float epidermis(vec2 p){
    vec4 h=scales(p);
    vec2 st=p*vec2(35.,48.)+h.xy*1.2;
    return hide(p)+.0045*grain(st)+.0018*grain(p*88.);
}
vec3 skin(vec2 p){
    float z=epidermis(p);
    vec2 e=vec2(.006,0.);
    vec3 n=normalize(vec3(epidermis(p-e)-epidermis(p+e),epidermis(p-e.yx)-epidermis(p+e.yx),2.*e.x));
    vec4 h=scales(p);
    float d=roundedCell(h.xy);
    float id=hash12(h.zw);
    float r=opening(p);
    float u=smoothstep(1.17,1.58,r);
    float ao=mix(.55+.4*bell((r-1.124)*19.),.19+.81*smoothstep(-.012,.17,d),u);
    float shadow=1.;
    for(int i=1;i<=8;i++){
        float t=.024*float(i*i);
        shadow=min(shadow,smoothstep(-.29,.25,(z+.007+KEY.z*t-hide(p+KEY.xy*t))/t));
    }
    float spot=grain(p*7.)+.54*grain(p*18.)+.34*grain(p*46.);
    // Sample the broad stripes near each scale's center, with fine mottling inside.
    vec2 mid=p-h.xy/(1.52+2.5/(.5+length(p)));
    float band=sin(2.35*mid.x-1.4*mid.y+.94*sin(1.7*mid.y)+1.6*grain(mid*1.1));
    vec3 pigment=mix(vec3(.004,.036,.064),vec3(.033,.303,.217),smoothstep(-.9,.67,band+.7*id+.42*spot));
    float gold=smoothstep(.69,1.14,band+.72*(id-.5)+.18*spot+.2*sin(length(mid)*5.));
    pigment=mix(pigment,mix(vec3(.64,.19,.015),vec3(.93,.69,.12),id),gold);
    pigment*=.48+.58*id+.46*spot;
    pigment=mix(pigment,vec3(.62,.83,.58),.68*smoothstep(.46,.68,spot+.22*id)*smoothstep(.08,.3,d));
    pigment=mix(vec3(.11,.048,.018)*(.68+spot*.56+.52*bell((r-1.13)*28.)),pigment,u);
    vec3 H=normalize(KEY+vec3(0,0,1));
    float shine=max(0.,dot(n,H));
    float lambert=max(0.,dot(n,KEY));
    vec3 fill=vec3(.16,.27,.41)*(.58+.42*n.z);
    vec3 c=pigment*ao*(fill+vec3(1.65,1.48,1.13)*shadow*lambert);
    c+=vec3(1.,.95,.75)*shadow*ao*(.085*pow(shine,12.)+.28*pow(shine,85.)+.74*pow(shine,270.));
    c+=vec3(.11,.23,.34)*pow(max(0.,dot(n,normalize(vec3(.8,.42,.57)))),48.)*ao;
    if(DEBUG_MODE==2)return n*.5+.5;
    if(DEBUG_MODE==3)return vec3(id);
    return c;
}
// Canopy gaps reflected by the tear film
vec3 skyLight(vec3 v){
    vec2 q=v.xy/(1.32+v.z);
    float leaves=grain(q*7.)+.6*grain(q*19.)+.34*grain(q*46.);
    float gap=smoothstep(-.12,.14,leaves+.16);
    gap*=smoothstep(.012,.031,abs(q.x+.64*q.y+.19+.025*sin(q.y*18.)));
    return vec3(.59,.83,1.)*gap*(1.3*smoothstep(.05,.62,v.y)+
       11.*bell(length(q-vec2(-.32,.36))*5.4)+190.*bell(length(q-vec2(-.32,.36))*24.));
}
vec3 cornea(vec2 p,float r){
    vec2 v=(p-.52*aim)*.68;
    vec3 n=vec3(v,sqrt(max(.001,1.-dot(v,v))));
    vec3 ray=refract(vec3(0,0,-1),n,.75);
    vec2 q=p-aim+ray.xy*.34;
    q.x*=1.04;
    float radius=length(q);
    vec2 unit=q/max(radius,.001);
    float f=grain(unit*25.+radius*3.)+.64*grain(unit*63.+radius*7.)+.41*grain(unit*121.);
    float rim=radius-pupil;
    // Irregular collarette and outer limbal pigment.
    float seam=rim-.123+.049*f+.075*grain(unit*12.);
    float ring=bell(seam*65.);
    float crypt=grain(unit*42.+radius*16.)+.5*grain(q*60.);
    vec3 iris=mix(vec3(.14,.034,.008),vec3(1.,.54,.075),smoothstep(-.45,.63,f+.22*ring));
    iris=mix(iris,vec3(.046,.18,.14),.76*smoothstep(.72,1.06,radius+.084*f));
    iris*=.67+.53*grain(q*33.)+.54*ring+.41*crypt;
    iris*=.52+.48*smoothstep(.0,.085,rim);
    iris*=1.-.57*bell((seam-.028)*37.)*smoothstep(-.31,.24,crypt);
    iris*=.88+.12*sin(radius*88.+grain(unit*8.)*6.)*smoothstep(.64,.93,radius);
    iris*=smoothstep(-.01,.02,rim+.004*f)*(1.-smoothstep(.87,1.18,radius+.06*f));
    iris*=.05+.95*smoothstep(.0,.48,1.08-r-.29*p.y+.13*p.x);
    vec3 reflected=skyLight(reflect(vec3(0,0,-1),n));
    return (iris+vec3(.0015,.003,.004)+reflected*(.039+.95*pow(1.-n.z,5.)))*(1.-smoothstep(.935,1.046,r));
}
vec3 study(vec2 uv,vec2 lens){
    vec2 p=uv*FRAME+vec2(1.06,-.09);
    p-=aim*.86*exp(-.076*dot(p,p));
    // Thin focus slice through the turret, softening toward the flank.
    float depth=1.82-crest(p);
    p+=lens*.058*smoothstep(.56,2.25,depth);
    p.x-=.22*depth;
    float r=opening(p);
    if(r<1.046)return cornea(p,r);
    return skin(p)*(.0+1.0*smoothstep(1.045,1.125,r));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=iTime*2.0943951;
    aim=SCAN*vec2(tanh(3.*sin(t-.18)),.48*tanh(2.*cos(t+.52)));
    pupil=.485-.054*sin(t-.64);
    vec3 sum=vec3(0.);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        float k=float(j*AA+i);
        vec2 lens=vec2(cos(k*2.4),sin(k*2.4))*sqrt((k+.5)/float(AA*AA));
        sum+=tonemapAgXPunchy(study(uv,lens)*1.9*exp(-.39*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
