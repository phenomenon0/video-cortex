#version 300 es
// float phaseRayleigh(float mu) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-246-phaseRayleigh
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
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;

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

// ---- shader-skills library: volume ----
// Rayleigh phase function.
float phaseRayleigh(float mu) { return 3.0 / (16.0 * PI) * (1.0 + mu * mu); }

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Typhoon at the terminator — night pass
// @render time=0.25
const float altitude=310.0;
const float arc=0.022; // solar elevation excursion in radians
const float R = 6371.0;
const vec3 beta = vec3(0.0058,0.0135,0.0331);
float field(vec2 p){
    float h=0.0, w=0.5;
    for(int i=0;i<8;i++){
        h+=w*(valueNoise(p)-0.5);
        p=mat2(1.71,1.09,-1.09,1.71)*p+21.5;
        w*=0.57;
    }
    return h;
}

// Spiral rain bands tighten into a raised eyewall. Distances in km.
float weather(vec2 p,float t){
    vec2 d=p-vec2(-109,534);
    float r=length(d);
    float vapor=field(p/24.0+16.2);
    float billow=field(p/9.1+4.0);
    float angle=2.38*log(1.0+r/55.0)+0.021*sin(t);
    d+=smoothstep(8.0,105.0,r)*vec2(vapor,field(p/39.0))*19.0;
    vec2 q=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*d;
    float folds=field(q/vec2(130,51)+35.0);

    float stream=field(q/vec2(80,22)+14.0);
    float ring=r+vapor*7.0+folds*8.0+billow*4.0;
    float wall=exp(-abs(ring-21.0)*0.086);
    float cover=0.77-0.004*r+1.14*folds+0.54*vapor+0.31*billow+0.58*stream;
    float deck=field(p/vec2(225,90)+1.0)*1.55+vapor*0.63+0.22*billow-0.135;
    float density=max(0.0,max(cover+wall*0.81,deck)*smoothstep(8.5,17.0,ring));
    return density/(1.0+0.19*density);
}
vec3 globe(vec2 p,float t,float px){
    float land=field(p/330.0+12.0)+0.055;
    land-=0.48*(1.0-smoothstep(95.0,245.0,length(p-vec2(-110,545))));
    float town=field(p/49.0+4.0);
    float hub=smoothstep(0.0,0.016,land)*exp(-13.0*abs(land-0.028))*smoothstep(-0.04,0.34,town);
    float streets=abs(field(p/14.0+1.0));
    float build=valueNoise(p*0.64);
    float lights=hub*(0.043+1.55*pow(build,5.0)+0.38*exp(-46.0*streets));
    lights=mix(lights,hub*0.164,smoothstep(1.5,6.0,px));
    vec3 night=mix(vec3(0.001,0.005,0.013),vec3(0.003,0.006,0.01),smoothstep(-0.01,0.01,land));
    night+=lights*vec3(3.4,1.05,0.22)+hub*hub*vec3(0.11,0.032,0.012);
    vec2 c=p*0.974+vec2(1.3*cos(t),0.65*sin(t));
    float h=weather(c,t);
    vec2 key=vec2(0.56,0.83);
    float slope=h-weather(c+key*2.1,t);
    float shadow=weather(c+key*10.0,t);
    float bright=clamp(0.27+1.9*slope+0.86*(h-shadow),0.03,1.68);
    vec3 cloud=vec3(0.01,0.022,0.053)+vec3(0.21,0.31,0.49)*bright*(0.35+h);
    // A longer, softer penumbra from the neighbouring cloud bank.
    float bank=weather(c+key*23.0,t);
    cloud*=exp(-0.78*max(0.0,bank-h));
    cloud+=vec3(0.097,0.063,0.041)*bright*bright*smoothstep(0.35,1.28,h);
    cloud+=vec3(0.20,0.066,0.016)*hub*exp(-2.5*h);
    return mix(night*exp(-shadow),cloud,1.0-exp(-3.8*h));
}
vec3 stars(vec2 uv){
    vec2 cell=uv*49.0;
    vec2 id=floor(cell);
    float r=length(fract(cell)-0.2-0.6*hash22(id))*11.0;
    float power=pow(hash12(id+7.1),29.0);
    return vec3(0.71,0.82,1.0)*power*(0.065*exp(-r*r*1.9)+0.009*exp(-r*r*0.26));
}
vec3 orbit(vec2 uv,float t){
    float pitch=0.426;
    vec3 up=vec3(0.0,cos(pitch),sin(pitch));
    vec3 forward=vec3(0.0,-sin(pitch),cos(pitch));
    vec3 rd=normalize(forward*1.38+up*uv.y+vec3(uv.x,0,0));
    vec3 ro=vec3(0,R+altitude,0);
    float sx=0.257+0.011*cos(t);
    float dep=acos(R/ro.y)-0.012-arc*sin(t);
    vec3 sun=vec3(sin(sx)*cos(dep),-sin(dep),cos(sx)*cos(dep));
    float b=-dot(ro,rd), disc=b*b-(ro.y-R)*(ro.y+R);
    float span=sqrt(max(0.0,disc+2.0*R*90.0+8100.0));
    float start=b-span, end=b+span;
    vec3 back=vec3(0.0004,0.0008,0.002)+stars(uv);
    float a=length(rd-sun);
    if(disc>0.0){
        end=b-sqrt(disc);
        back=globe((ro+rd*end).xz+vec2(4.0*sin(t),2.0*cos(t)),t,end*R/(1.38*iResolution.y*sqrt(disc)));
    }else{
        back+=vec3(1.0,0.89,0.68)*(1.0-smoothstep(0.004,0.005,a))*300.0;
    }
    vec3 tr=vec3(1), air=vec3(0);
    float ds=(end-start)/32.0;
    // Angle is constant along the camera ray. Integrate both optical paths.
    float phase=phaseRayleigh(dot(rd,sun));
    for(int i=0;i<32;i++){
        vec3 x=ro+rd*(start+(float(i)+0.5)*ds);
        float h=length(x)-R;
        float depth=ds*exp(-max(h,0.0)/8.0);
        float below=max(-dot(x,sun),0.0);
        float clearance=length(x+below*sun)-R;
        float vis=smoothstep(-0.005*below,0.005*below+0.01,clearance);
        vec3 light=vec3(0);
        for(int j=0;j<12;j++){
            float z=length(x+sun*(float(j)+0.5)*45.0)-R;
            light+=beta*45.0*exp(-max(z,-20.0)/8.0);
        }
        vec3 trans=exp(-beta*depth);
        air+=tr*(1.0-trans)*vis*exp(-light)*phase*27.0*vec3(0.59,0.92,1.6);
        tr*=trans;
    }

    float rise=acos(R/ro.y)-dep;
    float flash=smoothstep(-0.004,0.019,rise);
    vec2 delta=vec2(rd.x-sun.x,rd.y-sun.y);
    vec3 rel=rd/dot(rd,forward)-sun/dot(sun,forward);
    float dy=dot(rel,up)*0.968-0.251*rel.x;
    float streak=exp(-abs(dy)*525.0-abs(delta.x)*9.0);
    float spikes=pow(abs(cos(6.0*atan(dy,abs(dot(rel,vec3(0.968,0,0))+0.251*dot(rel,up))+0.00001))),14.0);
    float glare=spikes*1.18*exp(-a*44.0)+0.00066/(a*a+0.000018)+streak*0.27;
    vec3 bloom=mix(vec3(1,0.19,0.025),vec3(1,0.60,0.24),flash);
    return air+tr*back+bloom*glare*flash;
}
void mainImage(out vec4 fragColor, in vec2 fragCoord){
    vec2 uv=(fragCoord-0.5*iResolution.xy)/iResolution.y;
    uv=mat2(0.968,0.251,-0.251,0.968)*uv;
    vec3 c=vec3(0);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(0.125,0.375);
        if(j==1) offset=vec2(-0.375,0.125);
        if(j==2) offset=vec2(-0.125,-0.375);
        if(j==3) offset=vec2(0.375,-0.125);
        c+=0.25*tonemapAgX(orbit(uv+offset/iResolution.y,2.0*PI*fract(iTime/3.0)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
