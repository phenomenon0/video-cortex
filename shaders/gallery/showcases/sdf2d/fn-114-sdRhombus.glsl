#version 300 es
// float sdRhombus(vec2 p, vec2 b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-114-sdRhombus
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
// Copper wash | respiration in the coils
// @render time=0.4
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

// ---- shader-skills library: sdf2d ----
// Rhombus with half-diagonals b.
float sdRhombus(vec2 p, vec2 b) {
    p = abs(p);
    vec2 t = b - 2.0 * p;
    float h = clamp((t.x * b.x - t.y * b.y) / dot(b, b), -1.0, 1.0);
    float d = length(p - 0.5 * b * vec2(1.0 - h, 1.0 + h));
    return d * sign(p.x * b.y + p.y * b.x - b.x * b.y);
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
const int SAMPLES=64;
const float APERTURE=.026;
const vec2 pitch=vec2(.226,.133);
float bell(float x){return exp(-x*x);}
float plate(vec2 q,float seed){
    q.y*=1.+.36*q.x;
    q.x+=.31*q.y*q.y;
    return sdRhombus(q*pitch,pitch*vec2(.395,.343))-.027-.004*seed;
}
// Test the four surrounding centres in the staggered lattice.
vec2 cover(vec2 g){
    vec2 id=floor(g+.5);
    float best=10.;
    for(int i=0;i<4;i++){
        float x=.5*floor(2.*g.x)+.5*float(i-1);
        vec2 c=vec2(x,floor(g.y-x+.5)+x);
        float d=plate(g-c,hash12(c));
        float rank=max(0.,d)*350.+x-g.x;
        if(rank<best){best=rank;id=c;}
    }
    return id;
}
float roof(vec2 f,float seed){
    float d=plate(f,seed);
    float keel=bell((f.y+.015*sin(8.*f.x+seed*5.))*10.);
    return .018*(f.x+.36)-.051*f.y*f.y-.023*f.x*f.x
        +.0052*keel*bell((f.x-.08)*2.8)+.0045*smoothstep(-.004,.009,-d);
}
vec3 skin(vec2 uv,vec3 n,vec3 u){
    vec2 g=uv/pitch+.17*(vec2(valueNoise(uv*4.),valueNoise(uv*5.+23.))-.5);
    vec2 id=cover(g),f=g-id;
    float seed=hash12(id),d=plate(f,seed);
    float h=roof(f,seed);
    vec2 slope=(vec2(roof(f+vec2(.007,0),seed),roof(f+vec2(0,.007),seed))-h)/(.007*pitch);
    // Long grooves follow the direction of growth and flare toward the tip.
    vec2 grain=vec2(uv.x*97.,(uv.y+.024*f.x*f.y)*202.);
    vec3 pore=valueNoiseD(grain);
    float fleck=valueNoise(uv*56.);
    slope+=.098*pore.yz+.11*(hash22(id)-.5);
    vec3 m=normalize(n-u*slope.x-cross(n,u)*slope.y);
    vec2 mark=(id+.37*f)*pitch;
    mark.x=mod(mark.x+.805,1.61)-.805;
    float edge=sdRhombus(mark,vec2(.68,.49))+.09*(seed-.5)+.055*(fleck-.5);
    float ink=smoothstep(-.09,-.015,edge)*(1.-smoothstep(.01,.042,edge));
    vec3 pigment=mix(vec3(.083,.025,.009),vec3(.49,.216,.063),smoothstep(.045,.15,edge));
    pigment=mix(pigment,vec3(.017,.008,.005),ink);
    pigment=mix(pigment,vec3(.92,.72,.396),smoothstep(.018,.043,edge)*(1.-smoothstep(.09,.126,edge)));
    pigment*=.6+.76*seed;
    pigment*=.44+.53*pore.x+.59*fleck;
    pigment*=1.-.74*smoothstep(.72,.96,valueNoise(uv*36.)+.21*pore.x);
    float ao=.39+.61*smoothstep(-.002,.009,-d);
    vec3 l=normalize(vec3(-.51,.81,.27));
    vec3 r=reflect(vec3(0,0,-1),m);
    float sky=bell((r.y-.38)*3.)*bell((r.x+.32)*2.1);
    float glint=pow(max(0.,dot(r,l)),32.);
    float rim=bell((r.x-.71)*5.)*bell((r.y+.52)*4.);
    vec3 light=vec3(1.,.84,.61)*3.6*max(0.,dot(m,l))+.22*vec3(.33,.63,1.);
    vec3 spec=vec3(.55,.78,1.)*(.17*sky+.35*rim)+vec3(1.,.81,.49)*2.25*glint;
    if(DEBUG_MODE==2)return .5+.5*m;
    if(DEBUG_MODE==1)return vec3(smoothstep(-.02,0.,d));
    return (pigment*light+spec*(.42+pore.x))*ao;
}
vec3 scene(vec2 p,float t,vec2 lens){
    mat2 camera=mat2(.936,-.352,.352,.936);
    vec2 v=camera*p;
    float breath=sin(t-.83*v.x);
    float radius=.714+.021*breath;
    vec2 polar=v-vec2(.36,-3.16+.033*breath);
    float dist=length(polar)-3.26;
    // Intersect a tilted lens ray in the local circular cross section.
    // At the crown every ray converges. At the silhouette each can miss.
    float k=dot(camera*lens,normalize(polar))/radius;
    float base=dist+radius*k;
    float disc=(1.+k*k)*radius*radius-base*base;
    float depth=(base*k+sqrt(max(0.,disc)))/(1.+k*k);
    polar+=camera*lens*(1.-depth/radius);
    dist=length(polar)-3.26;
    float x=atan(polar.x,polar.y)*3.26;
    bool front=disc>0. && depth>0.;
    float shadow=1.;
    vec2 axis=transpose(camera)*normalize(polar.yx*vec2(1,-1));
    if(!front){
        shadow=smoothstep(-.05,.54,abs(dist)-radius)*.48+.021;
        p+=lens*1.85;
        axis=vec2(.8,-.6);
        x=dot(axis,p)+4.;
        dist=mod(dot(vec2(.6,.8),p)+.88,1.76)-.88;
        radius=.88;
    }
    float s=clamp(dist/radius,-1.,1.),z=sqrt(max(0.,1.-s*s));
    if(front)z=clamp(depth/radius,0.,1.);
    vec3 n=vec3(vec2(-axis.y,axis.x)*s,z);
    vec2 uv=vec2(x+.039*cos(t-.45*x),asin(s)*.72+.06*sin(x*2.-.3)+.016*sin(t-x));
    vec3 c=skin(uv,n,vec3(axis,0.));
    float penumbra=.24+.76*smoothstep(-.65,.56,cos(3.6*p.x-2.1*p.y+.42*sin(p.y*6.)));
    c*=mix(vec3(.22,.45,.73),vec3(1.32,1.08,.91),penumbra);
    if(!front)c*=vec3(.47,.65,.89);
    return c*shadow*(.04+.96*smoothstep(0.,.62,z));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    vec3 sum=vec3(0);
    float spin=6.2831853*hash12(floor(fragCoord));
    for(int i=0;i<SAMPLES;i++){
        float j=float(i)+.5;
        vec2 off=fract(j*vec2(.75487767,.56984029))-.5;
        float a=spin+j*2.399963;
        vec2 lens=APERTURE*sqrt(j/float(SAMPLES))*vec2(cos(a),sin(a));
        vec2 p=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        sum+=scene(p,t,lens)*exp(-.29*dot(p,p));
    }
    fragColor=vec4(linearToSrgb(tonemapAgX(sum/float(SAMPLES)))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
