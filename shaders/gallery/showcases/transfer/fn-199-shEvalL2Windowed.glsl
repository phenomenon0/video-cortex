#version 300 es
// float shEvalL2Windowed(vec3 d, vec4 c0, vec4 c1, float c2, float window) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-199-shEvalL2Windowed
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
// Low water | Pecten
// @render time=0.25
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

// ---- shader-skills library: transfer ----
// Real orthonormal Spherical Harmonics basis for bands L=0 and L=1 (4 coefficients).
vec4 shBasisL1(vec3 d) {
    return vec4(0.28209479, 0.48860251 * d.y, 0.48860251 * d.z, 0.48860251 * d.x);
}
// Real orthonormal Spherical Harmonics basis through order 2 (L=0..2, 9 coefficients packed as b0, b1, b2).
void shBasisL2(vec3 d, out vec4 b0, out vec4 b1, out float b2) {
    b0 = shBasisL1(d);
    b1 = vec4(
        1.09254843 * d.x * d.y,
        1.09254843 * d.y * d.z,
        0.31539157 * (3.0 * d.z * d.z - 1.0),
        1.09254843 * d.x * d.z
    );
    b2 = 0.54627422 * (d.x * d.x - d.y * d.y);
}
// Evaluate a scalar order-2 SH signal with Hanning-style band damping (window in [0,1]; 1 = unwindowed). Lowering window suppresses Gibbs ringing and negative lobes under bright grazing lights at the cost of softness.
float shEvalL2Windowed(vec3 d, vec4 c0, vec4 c1, float c2, float window) {
    float w = clamp(window, 0.0, 1.0);
    float w1 = 0.5 + 0.5 * w;
    vec4 b0, b1;
    float b2;
    shBasisL2(d, b0, b1, b2);
    return c0.x * b0.x + w1 * dot(c0.yzw, b0.yzw) + w * (dot(c1, b1) + c2 * b2);
}
// Analytic order-2 SH projection of an unoccluded clamped cosine lobe max(dot(n, w), 0) (artist units). Useful as an analytic diffuse reference and for validating SH reconstruction accuracy.
void shProjectLambertL2(vec3 n, out vec4 c0, out vec4 c1, out float c2) {
    vec4 b0, b1;
    float b2;
    shBasisL2(n, b0, b1, b2);
    // Zonal harmonic weights for max(cos(theta), 0): A0 = pi, A1 = 2*pi/3, A2 = pi/4.
    c0 = vec4(3.14159265 * b0.x, 2.09439510 * b0.yzw);
    c1 = 0.78539816 * b1;
    c2 = 0.78539816 * b2;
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

// ---- shader ----
const float PERIOD = 3.;
const float MIN_WINDOW = .30;
const float TAU_S = 6.2831853;
vec2 localShell(vec2 p){
    return mat2(.8660254,.5,-.5,.8660254)*p+vec2(0,.96);
}
// Radius, angle, corrugation, clearance to growing lip
vec4 fan(vec2 p){
    vec2 q=localShell(p);
    float r=length(q);
    float a=atan(q.x,q.y+1e-7);
    float rib=.5+.5*cos(51.*a+.55*sin(9.*a)+.28*sin(15.*a+3.*r)+.15*sin(34.*r+5.*a));
    float R=1.81-.51*a*a+.044*rib+.022*sin(5.*a)+.008*sin(23.*a);
    float side=(.915+.14*sin(2.64*r)+.009*sin(23.*r)-abs(a))*r;
    float k=max(.18-abs(R-r-side),0.);
    return vec4(r,a,rib,min(R-r,side)-k*k/.72);
}
float relief(vec2 p){
    vec4 f=fan(p);
    vec2 q=localShell(p);
    vec2 l=vec2((q.x+.014)/.44,(q.y-.125-.13*abs(q.x))/.111);
    float ear=1.-pow(abs(l.x),4.)-l.y*l.y+.052*sin(51.*q.x);
    float wing=.113*sqrt(max(0.,ear))*(1.-.4*abs(l.x));
    float k=sqrt(max(0.,f.x*(1.845-.51*f.y*f.y-f.x+.044*f.z+.022*sin(5.*f.y)+.008*sin(23.*f.y))));
    float fanH=(.415+.099*f.z*smoothstep(.10,1.12,f.x))*k;
    fanH*=sqrt(smoothstep(-.002,.34,f.w));
    float body=f.w>0.?(.020+fanH)*smoothstep(.025,.15,f.x):0.;
    return max(wing,body);
}
// Compacted dark grains and a scatter of water polished stones
vec3 beach(vec2 p,vec3 d,out vec3 n,out float gloss){
    vec3 grit=valueNoiseD(p*119.);
    vec3 bed=valueNoiseD(p*32.);
    float cloud=valueNoise(p*3.)+.42*valueNoise(p*11.);
    n=normalize(vec3(-.23*grit.yz-.23*bed.yz,1.));
    vec3 base=mix(vec3(.012,.021,.023),vec3(.078,.084,.073),smoothstep(.43,1.28,cloud));
    base*=.26+.99*grit.x*grit.x+.63*bed.x;
    gloss=.14;
    vec2 u=mat2(.8,-.6,.6,.8)*p*6.7;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(u)+vec2(i,j);
        vec2 rnd=hash22(id);
        vec2 v=u-id-.5- .94*(rnd-.5);
        float seed=hash12(id+37.);
        if(seed<.39)continue;
        float radius=.044+.325*pow(seed,7.);
        v.y+=v.x*(rnd.x-.5);
        v.y*=1.+.65*rnd.y;
        vec2 b=v/radius;
        float l=length(b);
        base*=.36+.64*smoothstep(.67,1.56,length(b+.44*d.xy));
        if(l<1.){
            float z=sqrt(1.-l*l);
            n=normalize(vec3(.75*b+.065*bed.yz+.022*grit.yz,z));
            base=mix(vec3(.018,.026,.035),vec3(.46,.34,.22),pow(rnd.y,4.))*(.45+bed.x+.22*grit.x)*(.3+.7*z);
            gloss=.48;
        }
    }
    return base;
}
vec3 renderBay(vec2 p,float t){
    vec3 d=normalize(vec3(-.76,.32+1.28*sin(t),.29+.09*cos(t)));
    vec4 f=fan(p);
    float h=relief(p);
    vec2 e=vec2(.002,0);
    vec3 n=normalize(vec3(relief(p-e.xy)-relief(p+e.xy),relief(p-e.yx)-relief(p+e.yx),.004));
    float vis=1.,ao=1.;
    for(int i=1;i<=44;i++){
        float s=float(i)*(.004+.00089*float(i));
        vis=min(vis,clamp(.5+2.7*(h+.002+s*d.z-relief(p+d.xy*s))/s,0.,1.));
    }
    vec3 albedo;
    float gloss;
    if(h>0.){
        float r=f.x,a=f.y;
        vec2 uv=vec2(a,r+.19*a*a);
        float marbling=valueNoise(uv*vec2(18.,9.));
        float streak=valueNoise(uv*vec2(174.,12.));
        float mottling=valueNoise(uv*vec2(52.,31.));
        float growth=uv.y+.014*f.z+.016*marbling+.007*mottling;
        float checks=valueNoise(vec2(31.*a,growth*17.));
        float ring=sin(124.*growth+1.8*sin(37.*growth));
        float line=sin(403.*growth+3.*sin(55.*growth));
        float pale=smoothstep(.5,.81,.50*checks+.33*marbling+.18*f.z+.12*streak+.05*ring-.035);
        float bleach=1.-smoothstep(.0,.075+.063*marbling,f.w);
        if(f.w<0.)bleach=.18+.56*mottling;
        albedo=mix(vec3(.33,.032,.017),vec3(.94,.255,.07),marbling);
        albedo=mix(albedo,vec3(.98,.76,.51),max(pale,bleach*.86));
        albedo*=.52+.35*streak+.19*mottling+.13*ring+.1*line;
        vec2 radial=normalize(p-vec2(-.48,-.83138)+1e-7);
        n=normalize(n+vec3(radial*(.061*line+.075*ring)+.04*valueNoiseD(p*117.).yz,0.));
        gloss=.43+.47*streak;
        ao=.66+.34*f.z;
    }else{
        albedo=beach(p,d,n,gloss);
        ao=.23+.77*smoothstep(0.,.13,-f.w);
    }
    vec4 c0,c1;
    float c2;
    shProjectLambertL2(n,c0,c1,c2);
    // Damping peaks when the lamp is lowest. Keep signed transfer until display.
    float window=mix(MIN_WINDOW,1.,.5+.5*cos(t));
    float diffuse=shEvalL2Windowed(d,c0,c1,c2,window);
    float nh=max(0.,dot(n,normalize(d+vec3(0,0,1))));
    float spec=gloss*(.5*pow(nh,26.)+2.*pow(nh,135.));
    vec3 col=albedo*vec3(.115,.21,.34)*ao+vec3(1.,.74,.48)*vis*(4.*albedo*max(0.,diffuse)*ao+spec);
    col+=vec3(.25,.52,.81)*gloss*pow(max(0.,dot(n,normalize(vec3(.35,.6,.75)))),32.)*ao;
    // A thin wash advances from the right. Pocket foam drifts with the crest.
    float reach=.17*cos(t-.7)+.05*sin(2.*t+p.y*4.);
    vec2 water=p+vec2(reach,.05*sin(t));
    vec3 wr=valueNoiseD(water*vec2(5.,3.));
    float edge=water.x-1.34-.24*water.y+.28*(wr.x-.5)+.045*valueNoise(water*17.);
    float wet=smoothstep(-.007,.007,edge);
    vec3 ripple=valueNoiseD(water*vec2(11.,6.)+vec2(.48*cos(t),.31*sin(t)));
    vec3 chop=valueNoiseD(water*vec2(25.,14.)+.2*wr.yz+vec2(.3*sin(t),.5*cos(t)));
    float shine=smoothstep(.38,1.64,wr.y+.54*ripple.y+.22*chop.y+.28*sin(47.*edge));
    col=mix(col,col*vec3(.19,.46,.51)+vec3(.024,.113,.141)*(.55+.55*ripple.x)+vec3(.38,.67,.85)*shine,wet);
    col*=1.-.64*exp(-abs(edge+.016)*64.);
    col+=vec3(.68,.88,1.)*exp(-abs(edge-.009)*170.)*(.16+shine*3.);
    if(edge>-.025 && edge<.50){
        vec2 g=water*31.+.27*ripple.yz;
        float nearest=2.,nextD=2.;
        vec2 v=vec2(0.);
        for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
            vec2 id=floor(g)+vec2(i,j);
            vec2 delta=g-id-.5-.91*(hash22(id)-.5);
            float dist=dot(delta,delta);
            nextD=min(nextD,max(dist,nearest));
            if(dist<nearest){nearest=dist;v=delta;}
        }
        float film=1.-smoothstep(.018,.17,sqrt(nextD)-sqrt(nearest));
        float border=edge+.12*(ripple.x-.5)+.063*(chop.x-.5);
        float foam=(1.-smoothstep(.024,.203,border))*smoothstep(-.01,.017,edge);
        float bead=exp(-21.*dot(v+vec2(.18,-.17),v+vec2(.18,-.17)));
        vec3 froth=vec3(.69,.89,.98)*(.084+film*.52+bead*.84+.17*chop.x);
        col=mix(col,froth,foam);
    }
#if DEBUG_MODE == 1
    return vec3(n*.5+.5);
#elif DEBUG_MODE == 2
    return vec3(max(0.,-diffuse)*24.,max(0.,diffuse),0.);
#endif
    col*=1.-.69*smoothstep(.6,2.1,length(p));
    return tonemapAgX(col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<2;i++)for(int j=0;j<2;j++){
        vec2 p=(2.*fragCoord+vec2(i,j)-.5-iResolution.xy)/iResolution.y;
        c+=.25*renderBay(p*1.14+vec2(.112,-.044),TAU_S*fract(iTime/PERIOD));
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
