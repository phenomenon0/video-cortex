#version 300 es
// float opSubtract(float a, float b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-124-opSubtract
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
// AFTER THE SQUALL | Monstera adansonii, cloud forest
// @render time=0.5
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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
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

// ---- shader-skills library: operators ----
// Shape a with shape b cut out of it.
float opSubtract(float a, float b) { return max(a, -b); }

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
const float BREEZE=.052;
const float WINDOW=.98;
const float EXPOSURE=1.10;
float grain(vec2 p){return valueNoise(p)-.5;}

float bell(float x){return exp(-x*x);}
vec3 grove(vec2 uv,float t){
    vec2 p=uv+vec2(.022*sin(t),.033*cos(t));
    float mist=valueNoise(p*1.95+3.5)+.38*grain(4.8*p)+.095*grain(p*11.);
    float sky=smoothstep(-.5,1.6,p.y+.5*p.x+.75*mist);
    vec3 col=mix(vec3(.001,.006,.009),vec3(.016,.11,.088),mist*mist);
    col+=sky*sky*vec3(.078,.195,.114)*(.3+mist);
    for(int i=0;i<5;i++){
        float k=float(i);
        vec2 u=p*(1.23+k*.63)+12.43*k+.058*sin(t+k);
        vec3 h=hash32(floor(u));
        float r=length(fract(u)-.38-.24*h.xy);
        float radius=.28-.03*k;
        float blur=.065+.025*cos(k*2.);
        float disc=1.-smoothstep(radius-blur,radius+blur,r);
        col+=mix(vec3(.09,.32,.21),vec3(1.9,1.55,.76),sky*sky)*disc*pow(h.z,10.)*(.12+sky);
    }
    return col;
}
float spanLeaf(float x){
    float a=clamp(x/1.47,-1.,1.);
    return .656*sqrt(1.-a*a)*(1.-.39*a-.19*a*a);
}
// y is measured away from the midrib. k indexes the spaces between ribs.
float blade(vec2 p,out vec4 ribs){
    float y=abs(p.y);
    float x=p.x+.134*bell(y/.152)*smoothstep(.9,1.4,-p.x);
    float s=p.y<0.?-1.:1.;
    float u=(p.x-y*(.46+.52*y)-.055*s)/.329;
    float k=floor(u);
    float f=fract(u);
    vec3 h=hash32(vec2(k+19.,s));
    float w=spanLeaf(x);
    float a=max(y-w,abs(x)-1.47);
    a+=smoothstep(.0,.12,w)*(.012*sin(11.*p.x+2.*s)+.027*grain(p*9.)+.008*grain(p*34.));
    float root=(k+.5)*.329+.055*s;
    // Solve for the end of this arch on the outer margin.
    float lo=0.,hi=.76;
    for(int i=0;i<8;i++){
        float m=.5*(lo+hi);
        if(m<spanLeaf(root+m*(.46+.52*m)))lo=m;else hi=m;
    }
    float v=y/max(hi,.01);
    float longAxis=.21+.145*h.y;
    float z=(v-.47-.11*(h.z-.5))/longAxis;
    float taper=clamp(1.+.22*z,.65,1.25);
    float across=(f-.5+.04*sin(7.*v+h.y*4.)+.075*(h.x-.5))/(.21+.145*h.x);
    float b=(length(vec2(across/taper,z))-WINDOW)*.083+.009*grain(p*21.)+.003*grain(p*65.);
    if(k< -4.||k>2.)b=1.;
    ribs=vec4(u,min(f,1.-f)*.329,y,v);
    return opSubtract(a,b);
}
// Reticulate tertiary venation. Keep cells bounded to avoid distant sites.
float areoles(vec2 p){
    vec2 d=vec2(5.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 cell=vec2(i,j);
        vec2 v=cell+.19+.62*hash22(floor(p)+cell)-fract(p);
        float r=dot(v,v);
        d=vec2(min(r,d.x),min(d.y,max(d.x,r)));
    }
    return bell((sqrt(d.y)-sqrt(d.x))*7.);
}
float clearance(vec2 p,float scale,float seed){
    vec2 g=p*scale+seed;
    vec3 h=hash32(floor(g));
    return (length(fract(g)-.29-.42*h.xy)-.056-.176*h.z*h.z)/scale;
}
// Spherical cap on wax. Contact darkening, transmitted focus and a sky reflection.
vec3 water(vec3 c,vec2 p,float scale,float seed,float t){
    vec2 g=p*scale+seed;
    vec3 h=hash32(floor(g));
    float radius=.056+.176*h.z*h.z;
    vec2 q=(fract(g)-.29-.42*h.xy)/radius;
    q.y*=1.09;
    float r=length(q);
    if(r>1.42||h.z<.25)return c;
    vec4 tmp;
    vec2 centre=p-q*vec2(1.,1./1.09)*radius/scale;
    if(scale>4. && clearance(centre,3.35,17.4)<1.31*radius/scale)return c;
    if(scale>10. && clearance(centre,8.51,3.2)<1.31*radius/scale)return c;
    if(blade(centre,tmp)>-1.62*radius/scale)return c;
    float aa=.002*scale/radius;
    vec2 sun=vec2(-.32,.83)+.08*vec2(cos(t),sin(t));
    float shade=bell(length(q+.32*sun)/.93)*(1.-smoothstep(1.08,1.39,r));
    vec3 base=c*(1.-.9*shade);
    float nz=sqrt(max(0.,1.-.94*r*r));
    vec2 refl=q*2.*nz;
    vec3 drop=c*(.17+.5*nz+.38*dot(-q,sun));
    drop+=c*4.3*bell(length((q+sun*.68)*vec2(1.9,2.9)));
    drop+=vec3(.38,.62,.76)*smoothstep(.41,.82,refl.y+.28*refl.x)*(.24+.76*r);
    drop+=vec3(6.,6.,5.)/(1.+8.*aa*aa)*bell(length(q-.57*sun)/(.105+.24*aa));
    drop+=vec3(.42,.63,.56)*bell((r-.93)/.04)*max(0.,-q.y);
    return mix(base,drop,1.-smoothstep(1.-aa,1.+aa,r));
}
vec3 forest(vec2 uv,float t){
    vec3 bg=grove(uv,t);
    vec2 p=mat2(.97,-.243,.243,.97)*(uv-vec2(.015,.095));
    p.y-=BREEZE*sin(t+1.7*p.x)+.079*sin(2.5*p.x);
    p.y*=1.+.075*sin(t+2.*p.x)+.034*sin(9.*p.x+sin(t));
    p.x+=.028*sin(t+3.*p.y);
    vec4 rib;
    float d=blade(p,rib);
    float stemWidth=.017-.008*p.x;
    float stalk=max(p.x+1.21,abs(p.y)-stemWidth);
    d=min(d,stalk);
    if(d>.005)return bg;
    float u=rib.x,y=rib.z;
    float stem=bell(y/stemWidth);
    float mainVein=bell(rib.y/(.005+.006*max(0.,1.-rib.w)));
    float ridges=cos(6.2831853*u);
    float crease=sin(6.2831853*u);
    float fine=grain(p*55.);
    float branch=y*24.+.92*sin(3.14159*fract(u))+.22*grain(p*18.);
    float net=bell((fract(branch)-.5)/.083);
    float lace=areoles(vec2(8.*u,1.35*branch)+.26*grain(p*33.));
    float flank=sign(fract(u)-.5)*bell((rib.y-.012)/.009);
    float side=smoothstep(.009,.045,y);
    float pulp=grain(p*12.)+.57*grain(p*30.)+.42*fine+.31*grain(p*127.);
    vec2 normalXY=vec2(.23*crease,.31*sign(p.y)-.28*crease*sign(p.y));
    normalXY+=.23*cos(5.*p+.6*sin(t))+.07*valueNoiseD(p*41.).yz+.05*valueNoiseD(p*119.).yz;
    normalXY*=side;
    normalXY.x-=.16*flank*side;
    normalXY.y+=.72*p.y/stemWidth*stem;
    vec3 n=normalize(vec3(normalXY,1.));
    float gloss=pow(max(0.,dot(n,normalize(vec3(-.27,.49,1.)))),29.);
    float light=smoothstep(-.68,.64,p.x*.56+p.y+.46*grain(p*2.+.18*sin(t)));
    float thin=.52+.34*pulp+.12*ridges+.098*net+.077*lace;
    vec3 pigment=mix(vec3(.004,.038,.012),vec3(.102,.37,.027),thin);
    vec3 col=pigment*(.32+light*1.31)*(.77+.33*n.y+.29*crease*side);
    col+=vec3(.48,.64,.032)*light*light*thin*thin;
    col+=vec3(.43,.57,.086)*(.21+light)*(.51*mainVein*side+.78*stem+.098*net*side+.046*lace);
    col+=vec3(.27,.42,.51)*gloss*(.29+.44*fine);
    // A translucent margin around a darker rolled lip.
    col*=1.-.42*bell((d+.007)/.006);
    col+=vec3(.74,.56,.086)*exp(-abs(d)*230.)*(.29+light);
    if(DEBUG_MODE==1)return vec3(.5+clamp(6.*d,-.5,.5));
    if(DEBUG_MODE==2)return .5+.5*n;
    col=water(col,p,3.35,17.4,t);
    col=water(col,p,8.51,3.2,t);
    col=water(col,p,15.6,28.3,t);
    return mix(col,bg,smoothstep(-.0022,.0022,d));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float phase=6.2831853*mod(iTime,3.)/3.;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 o=vec2(float(i%2),float(i/2))-.5;
        vec3 sampleColor=forest(uv+o/iResolution.y,phase);
        sampleColor*=EXPOSURE/(1.+.16*dot(uv,uv));
        c+=.25*tonemapAgX(max(sampleColor,vec3(0.)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
