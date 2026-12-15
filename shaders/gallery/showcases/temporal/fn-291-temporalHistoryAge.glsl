#version 300 es
// float temporalHistoryAge(float prevAge, bool valid, bool reset, float maxAge) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-291-temporalHistoryAge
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

// ---- shader-skills library: temporal ----
// Update temporal history age in frames, clamping to [1, maxAge] and resetting to 1 on cuts or invalid history.
float temporalHistoryAge(float prevAge, bool valid, bool reset, float maxAge) {
    if (reset || !valid) return 1.0;
    return clamp(prevAge + 1.0, 1.0, max(maxAge, 1.0));
}

// ---- shader ----
// Last ferry — through a rain-streaked cabin window
// @render time=1.59
const float TURN=6.2831853;
const float CAP=64.0; // frames at 60 Hz
const float PERIOD=3.15;
float run(float t){
    return t-0.032*sin(TURN*t)+0.016*sin(3.0*TURN*t);
}
float channel(float y){
    return -0.39+0.084*sin(3.4*y)+0.009*sin(19.0*y);
}
// Screen y points down. Reflect the skyline in a rippled harbour.
float spot(vec2 p,float r,float b){
    float d=length(p);
    return (1.0-smoothstep(r-b,r+b,d))*min(1.0,r/b);
}
vec3 harbour(vec2 uv,float blur,float phase){
    vec2 p=uv;
    float sea=smoothstep(0.31-blur,0.31+blur,p.y);
    float waves=valueNoise(p*vec2(9,39)+vec2(cos(phase),sin(phase)));
    waves=mix(waves,valueNoise(p*vec2(17,112)+vec2(sin(phase),cos(phase))),0.42);
    waves=mix(waves,0.5,0.89*smoothstep(0.009,0.096,blur));
    p.y=mix(p.y,0.62-p.y,sea);
    p.x+=sea*(waves-0.5)*0.28;
    vec2 sun=p-vec2(0.67,-0.12);
    float haze=exp(-2.4*abs(p.y-0.05));
    vec3 c=mix(vec3(0.001,0.027,0.062),vec3(1.12,0.23,0.048),haze*haze*haze);
    c+=vec3(1.54,0.34,0.038)*exp(-2.9*length(sun));
    c+=vec3(8,4.1,1.0)*spot(sun,0.105,blur);
    float ridge=0.18-0.17*valueNoise(vec2(p.x*3.0,11))-0.07*valueNoise(vec2(p.x*14.0,8));
    c=mix(c,vec3(0.017,0.027,0.046)+0.11*c,smoothstep(ridge-blur,ridge+blur,p.y));
    // Two towers, deck, catenary and pendant cables
    float u=abs(p.x-0.045);
    float v=abs(u-0.95);
    float cable=0.034-0.54*pow(min(1.0,u/0.95),2.0)+0.51*max(0.0,u-0.95);
    float deck=0.144+0.031*p.x;
    float tower=max(v-0.059+0.016*smoothstep(0.0,0.9,0.32-p.y),-0.55-p.y);
    float dist=min(tower,abs(p.y-deck)-0.028);
    float ink=1.0-smoothstep(-blur,blur,dist);
    ink=max(ink,(1.0-smoothstep(0.0,blur+0.009,abs(p.y-cable)))*min(1.0,0.029/blur));
    float wire=abs(fract(p.x*13.0)-0.5)/13.0;
    ink=max(ink,0.62*(1.0-smoothstep(0.0,blur+0.003,wire))*min(1.0,0.006/blur)*smoothstep(cable,cable+0.02,p.y)*(1.0-smoothstep(deck,deck+0.01,p.y)));
    c=mix(c,vec3(0.006,0.016,0.027)+0.018*c,ink);
    for(int i=0;i<22;i++){
        float x=float(i)*0.173-1.81;
        vec2 q=p-vec2(x,0.103+0.031*x);
        float r=0.012+0.032*blur/0.1;
        c+=vec3(1.0,0.53,0.19)*((0.6+2.6*hash22(vec2(i,94)).x)*spot(q,r,blur*0.45)+0.24*exp(-17.0*length(q)));
    }
    c+=vec3(3.2,0.065,0.012)*spot(vec2(v,p.y+0.55),0.014+0.15*blur,blur*0.48);
    return c*mix(1.0,0.065+0.51*waves*waves,sea);
}
// Local coordinates and radius. Reserve the swept corridor by centre.
vec3 bead(vec2 p,float s,float seed){
    vec2 g=p*s+seed;
    vec2 id=floor(g);
    vec2 h=hash22(id+71.0);
    vec2 centre=(id+0.5+0.46*(h-0.5)-seed)/s;
    float r=(0.022+0.188*pow(hash22(id-57.0).x,3.7))/s;
    if(abs(centre.x-channel(centre.y))<0.177+1.3*r) return vec3(9.0,9.0,1.0);
    vec2 q=(p-centre)/r;
    q.y*=0.83+h.x*0.27;
    q.x+=0.13*sin(2.8*q.y+TURN*h.y);
    return vec3(q,r);
}
vec2 runner(vec2 p,float t){
    float dy=mod(p.y-PERIOD*(run(t)-0.466)+0.5*PERIOD,PERIOD)-0.5*PERIOD;
    float x=p.x-channel(p.y);
    return vec2(x*(1.0+0.36*smoothstep(0.0,0.24,-dy)),dy*0.69)/0.173;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    p.y=-p.y;
    float t=mod(iTime,3.0)/3.0;
    float phase=TURN*t;
    float px=2.0/iResolution.y;
    float age=CAP;
    if(abs(p.x-channel(p.y))<0.18){
        for(int i=63;i>=0;i--){
            vec2 old=runner(p,t-float(i)/180.0);
            age=temporalHistoryAge(age,dot(old,old)>1.0,false,CAP);
        }
    }
    // A taper at the contact line models partial clearing at grazing coverage.
    float edge=smoothstep(0.138,0.173,abs(p.x-channel(p.y)));
    float mist=mix(smoothstep(1.0,CAP,age),1.0,edge);
    float film=valueNoise(p*vec2(6,2))+0.4*valueNoise(p*24.0);
    float blur=mix(0.007,0.053+0.043*film,mist);
    vec3 c=harbour(p,blur,phase);
    c+=mist*(0.004+0.012*film)*vec3(0.46,0.82,1.0);
    // Resolve the dominant meniscus at each point.
    vec3 a=vec3(runner(p,t),0.173);
    for(int i=0;i<3;i++){
        vec3 b=bead(p,i==0?2.7:i==1?7.8:18.0,23.4*float(i)+1.3);
        if(dot(b.xy,b.xy)<dot(a.xy,a.xy)) a=b;
    }
    float d=length(a.xy);
    float foot=length(a.xy-vec2(-0.065,0.062));
    c*=1.0-0.46*exp(-6.0*abs(foot-1.0))*smoothstep(px,4.0*px,a.z);
    float aa=min(0.55,0.6*px/a.z);
    if(d<1.0+aa){
        vec2 n=a.xy;
        float z=sqrt(max(0.0,1.0-dot(n,n)));
        vec2 ray=0.34*p-n*(1.04+0.65*(1.0-z)+0.34*sin(a.z*131.0+0.5));
        vec3 glass=harbour(ray,0.007+0.35*aa,phase);
        float rim=pow(1.0-z,2.0);
        glass*=0.90-0.74*rim;
        glass+=vec3(0.045,0.155,0.23)*rim*(0.6-0.42*n.y);
        glass+=vec3(2.8,1.42,0.58)*spot(n-vec2(0.39,-0.67)+0.12*p,0.058,0.05+aa);
        glass+=vec3(1.5,0.69,0.22)*exp(-52.0*abs(d-0.91))*max(0.0,n.y);
        c=mix(c,glass,1.0-smoothstep(1.0-aa,1.0+aa,d));
    }
    c*=1.12/(1.0+0.49*dot(p,p));
    fragColor=vec4(linearToSrgb(tonemapAgX(c)),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
