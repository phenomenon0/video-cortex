#version 300 es
// float trilinearCornerMax(float c000, float c100, float c010, float c110, float c001, float c101, float c011, float c111) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-262-trilinearCornerMax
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
// The winter sound
// @render time=1.2
#define DEBUG_MODE 0 // 5 shows occupied cells along each sky ray

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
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

// ---- shader-skills library: volume ----
// Maximum of the 8 corner densities of a trilinear cell, giving its exact trilinear upper bound.
float trilinearCornerMax(float c000, float c100, float c010, float c110,
                         float c001, float c101, float c011, float c111) {
    return max(max(max(c000, c100), max(c010, c110)),
               max(max(c001, c101), max(c011, c111)));
}

// ---- shader-skills library: post ----
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}

// ---- shader ----
const float EXPOSURE = 1.16;
const float WATERLINE = .345;
const float BEACON_X = .71;
float bell(float x){return exp(-x*x);}
float rock(vec2 p){
    float n=0.,a=.5;
    for(int i=0;i<7;i++){
        n+=a*valueNoise(p);
        p=mat2(1.8,1.,-1.,1.8)*p+5.;
        a*=.53;
    }
    return n;
}
// Each column follows a magnetic field line. x varies fastest.
// The grid is in projected coordinates, with z increasing away from us.
vec4 layer(vec2 k,float z,float t){
    vec4 x=k.x+vec4(0,1,0,1)/400.;
    vec4 y=k.y+vec4(0,0,1,1)/120.;
    vec4 u=x+.17*sin(4.*x+z*8.+.2*sin(t))+.07*sin(x*9.-z*12.+.17*cos(t));
    vec4 base=.12+.155*sin(2.65*u+z*4.1-1.)+.87*z+.025*sin(u*12.+t);
    vec4 h=y-base;
    vec4 curtain=z-.54-.23*sin(2.5*u+.22*sin(t))-.13*sin(8.*u-.23*cos(t));
    vec4 ray=.68+.17*sin(80.*u+2.*t)+.15*sin(171.*u+t);
    vec4 fold=z-.28-.19*sin(u*3.2+.25*cos(t))- .08*sin(11.*u+z*5.+.3*sin(t));
    vec4 weight=max(vec4(0),1.-abs(curtain)*16.)+.32*max(vec4(0),1.-abs(fold)*19.);
    return weight*smoothstep(-.06,.025,h)*exp(-max(h,0.)*6.)*ray;
}
vec3 sky(vec2 p,float t){
    float mist=rock(p*vec2(2.,5.)+8.);
    vec3 col=mix(vec3(.095,.155,.23),vec3(.001,.003,.018),smoothstep(-.18,1.+.24*mist,p.y));
    col+=vec3(.34,.108,.038)*bell((p.x-.27)*1.55)*bell((p.y-.15)*4.);
    // Low wind-sheared haze catches the last light below the aurora.
    float cloud=rock(vec2(p.x*2.8,p.y*32.+.38*sin(p.x*4.))+vec2(11.+.06*sin(t),2.));
    col*=1.+.38*(cloud-.52)*bell((p.y-.31)*5.);
    vec2 s=p*50.;
    vec3 r=hash32(floor(s));
    float star=length(fract(s)-.15-.7*r.xy);
    col+=pow(r.z,42.)*(.77*bell(star*13.)+.036*bell(star*4.))*smoothstep(.2,.82,p.y);
    vec2 q=vec2((p.x-.43*p.y)/(1.+.28*p.y),p.y)*vec2(400,120);
    vec2 f=fract(q),k=floor(q)/vec2(400,120);
    vec4 w=vec4(1.-f.x,f.x,1.-f.x,f.x)*vec4(1.-f.y,1.-f.y,f.y,f.y);
    float occupied=0.;
    vec4 a=layer(k,0.,t);
    for(int i=1;i<=64;i++){
        float z=float(i)/64.;
        vec4 b=layer(k,z,t);
        float bound=trilinearCornerMax(a.x,a.y,a.z,a.w,b.x,b.y,b.z,b.w);
        if(bound>0.){
            // The integral in normalized depth equals the midpoint
            // because the ray holds both lateral weights fixed.
            occupied+=1.;
            float rho=dot(w,.5*(a+b));
            vec3 spectrum=mix(vec3(.008,.64,.285),vec3(.51,.058,.57),smoothstep(.24,.65,p.y-.82*z));
            col+=rho*spectrum*(.71+.29*sin(z*17.+t));
        }
        a=b;
    }
    if(DEBUG_MODE==5) return vec3(occupied/64.);
    return col;
}
float ridge(float x, float l){
    float h=.135-.095*l+(.42+.034*l)*bell((x+1.36-.47*l)*(2.7+.39*l))
           +(.335-.11*l)*bell((x-1.46-.26*l)*2.6);
    return h+.45*(rock(vec2(x*3.+15.*l,l*7.))-.42);
}
float relief(vec2 p,float l){
    vec2 q=p+vec2(l*14.,2.);
    q.x+=.077*sin(p.x*5.+l)*p.y+.025*valueNoise(q*9.)+.32*p.y*sin(4.*p.x+l);
    float v=0.,a=.115;
    q*=vec2(4.,1.8);
    for(int i=0;i<6;i++){
        v+=a*abs(valueNoise(q)-.5);
        q=mat2(1.97,.6,-.6,1.97)*q+2.;
        a*=.46;
    }
    return v;
}
vec3 massif(vec2 p,float l,float d){
    vec2 e=vec2(.0025,0.);
    float v=relief(p,l);
    vec2 slope=vec2(relief(p+e,l)-relief(p-e,l),relief(p+e.yx,l)-relief(p-e.yx,l))/.005;
    vec3 n=normalize(vec3(-slope+vec2(0.,.48+.35*exp(-d*18.)),1.));
    float light=max(0.,dot(n,normalize(vec3(-.82,.55,.19))));
    float shadow=1.;
    for(int i=1;i<=5;i++){
        float r=.006*float(i*i);
        shadow=min(shadow,smoothstep(-.55,.24,(v-relief(p+vec2(-.82,.55)*r,l))/r+.19));
    }
    float snow=smoothstep(.23,.68,n.y+.38*p.y+.25*exp(-d*14.)-.14);
    vec3 albedo=mix(vec3(.034,.048,.067),vec3(.52,.73,.94),snow);
    vec3 col=albedo*(vec3(.043,.076,.14)+light*shadow*vec3(.22,.32,.42));
    float fog=exp(-2.3*l)*(.26+.7*exp(-p.y*8.));
    return col+fog*vec3(.105,.151,.22);
}
vec3 viewSound(vec2 p,float t){
    vec3 col=vec3(0);
    bool terrain=false;
    for(int i=0;i<3;i++){
        float l=float(i);
        float d=ridge(p.x,l)-p.y;
        if(d>0.){col=massif(p,l,d); terrain=true;}
    }
    if(!terrain) col=sky(p,t);
    // Schist headland, descending toward the channel.
    float bank=.112*bell((p.x-.81)*3.)+.043*bell((p.x-1.4)*3.)+.082*(rock(vec2(p.x*6.,33.))-.45);
    float b=bank-p.y;
    if(b>0.){
        float stone=rock(vec2(p.x*44.,(p.y-.31*p.x)*68.));
        col=vec3(.011,.021,.032)*(.12+stone*stone);
        col+=vec3(.08,.12,.18)*smoothstep(.42,.72,stone)*exp(-24.*b);
    }
    for(int i=0;i<28;i++){
        vec3 r=hash33(vec3(i,6,4));
        vec2 a=vec2(.63+r.x*.98,.012+.021*r.y);
        vec2 hut=p-a;
        float k=length(hut);
        if(abs(hut.x)<.012 && hut.y>-.012 && hut.y<.015-.67*abs(hut.x))
            col=hut.y>.006 ? vec3(.068,.103,.157) : vec3(.018,.01,.009);
        col+=vec3(1.,.35,.052)*r.z*(2.1*bell(k*350.)+.072*bell(k*78.)+.009*bell(k*14.));
    }
    // A tapered, whitewashed beacon with gallery, cap and a ruby daymark.
    vec2 u=p-vec2(BEACON_X,.313);
    float x=abs(u.x);
    float radius=.023-.065*u.y;
    if(u.y<-.022 && x<radius && b<.008){
        float side=u.x/radius;
        float face=.18+.64*max(0.,.48*sqrt(max(0.,1.-side*side))-.84*side);
        col=vec3(.29,.4,.54)*face*smoothstep(-.01,.024,-b);
        if(abs(u.y+.067)<.021) col*=vec3(.68,.104,.066);
        col+=vec3(.4,.15,.036)*exp(28.*u.y);
        if(abs(u.x+.009)<.004 && abs(u.y+.114)<.009) col=vec3(.013,.017,.028);
    }
    if((x<.035 && abs(u.y+.023)<.005) || (x<.021 && abs(u.y)<.019)
        || (u.y>.015 && u.y<.039-abs(u.x)*.87) || (x<.002 && abs(u.y-.04)<.014))
        col=vec3(.003,.006,.013);
    if(x<.034 && u.y>-.021 && u.y<-.008 &&
       (abs(u.y+.01)<.0013 || fract(x*94.)<.17)) col=vec3(.005,.009,.012);
    if(x<.018 && abs(u.y)<.012 && abs(x-.009)>.0018) col=vec3(7.,3.6,.95);
    float range=length(u);
    vec3 lamp=vec3(1.,.43,.105);
    col+=lamp*(1.75*bell(range*48.)+.32*bell(range*17.)+.072*bell(range*6.));
    col+=lamp*.19*bell((u.y-.025*u.x)/(.006+.052*x))*exp(-x*4.)*smoothstep(.0,.07,-u.x);
    return col;
}
vec3 photograph(vec2 p,float t){
    if(p.y>=0.)return viewSound(p,t);
    float h=-p.y;
    vec2 st=p*vec2(11.,132.)/(h+.6);
    float w=.52*sin(5.2*st.y+.7*st.x-2.*t+5.*valueNoise(st*.54))
           +.28*sin(8.*st.y-.9*st.x-3.*t+6.*valueNoise(st))
           +.2*sin(12.*st.y+1.7*st.x-4.*t+4.*valueNoise(st*1.47));
    // Fade short waves toward the distant shore and at preview resolution.
    float resolved=smoothstep(.0,.29,h)*smoothstep(180.,560.,iResolution.y);
    float swell=valueNoise(st*.89+vec2(.43*sin(t),.72*cos(t)))-.5;
    w=w*(.11+.25*resolved)+.67*swell;
    return viewSound(vec2(p.x+w*.033,abs(h+w*(.008+.24*h))),t)*(.53-.48*h+.13*w);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 p=(2.*(fragCoord+fract((float(i)+.5)*vec2(.25,.75))-.5)-iResolution.xy)/iResolution.y;
        p.y+=WATERLINE;
        vec3 col=photograph(p,TAU*fract(iTime/3.));
        float vignette=1.-.36*dot(p*vec2(.45,.66),p*vec2(.45,.66));
        sum+=tonemapAgX(col*EXPOSURE*max(.38,vignette));
    }
    fragColor=vec4(linearToSrgb(.25*sum),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
