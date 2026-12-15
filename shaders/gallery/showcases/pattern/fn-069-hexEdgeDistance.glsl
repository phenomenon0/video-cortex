#version 300 es
// float hexEdgeDistance(vec2 local) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-069-hexEdgeDistance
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
// Last train, first snow — a dendrite on the outside of a carriage window.
// @render time=1.2
#define DEBUG_MODE 0 // 1 distance | 2 surface normals
#define SAMPLES 10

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
// Distance from a hexGrid local coordinate to its hexagon's edge (0.5 at the center, 0 on the edge).
float hexEdgeDistance(vec2 local) {
    vec2 a = abs(local);
    return 0.5 - max(a.x, dot(a, vec2(0.5, 0.8660254)));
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
const vec3 blue=vec3(0.28,0.68,1.12);
const vec3 gold=vec3(1.0,0.35,0.078);
const float SIXTH=1.04719755;
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}

// Extend a point-ended prism between two nuclei.
float needle(vec2 p,float span,float width){
    p.x -= clamp(p.x,0.0,span);
    return width*hexEdgeDistance(p.yx/width);
}
// Distance inside the union, top relief and internal cavity mask.
vec3 crystal(vec2 p){
    float sector=floor(atan(p.y,p.x+1e-8)/SIXTH+0.5);
    vec2 q=spin(-sector*SIXTH)*p;
    float side=sign(q.y);
    q.y=abs(q.y);
    vec2 seed=floor(10.0*vec2(cos(sector*SIXTH),sin(sector*SIXTH))+0.5);
    float end=0.83+0.052*hash12(seed+3.0);
    float core=0.475*hexEdgeDistance(p/0.475);
    float stem=needle(q,end,0.105);
    float tip=needle(q-vec2(end-0.105,0),0.105,0.132);
    float edge=max(tip,stem);
    float vein=needle(q,end+0.03,0.026);
    float air=needle(q-vec2(0.226,0.029),end-0.29,0.012);
    for(int j=0;j<7;j++){
        float f=float(j);
        vec2 k=hash22(seed+vec2(f*7.0,side*5.0));
        vec2 b=spin(-SIXTH)*(q-vec2(0.226+0.087*f+0.016*k.x,0.0));
        float l=(0.197-0.014*f+0.068*sin(f*1.04-1.2))*(0.76+0.39*k.y);
        l=min(l,0.146+f*0.088);
        float w=0.038+0.027*k.x;
        float d=needle(b,l,w);
        d=max(d,needle(b-vec2(l*0.67,0),0.33*l,w*(1.0+0.44*k.y)));
        edge=max(edge,d);
        vein=max(vein,needle(b,l,0.013));
        air=max(air,needle(b-vec2(0.061,0),max(l-0.074,0.0),0.006));
        if(l>0.135 && j>0){
            for(int i=0;i<3;i++){
                vec2 twig=spin(SIXTH)*(b-vec2(l*(0.43+float(i)*0.18),0.0));
                edge=max(edge,needle(twig,0.032+0.036*k.x,0.016+0.008*k.y));
            }
        }
    }
    float e=max(core,edge);
    float h=0.013*smoothstep(0.0,0.009,e)+0.22*min(e,0.035);
    h+=0.005*smoothstep(0.011,0.015,e)+0.006*smoothstep(-0.002,0.009,vein);
    h+=0.008*smoothstep(0.02,0.045,stem);
    float plate=0.265*hexEdgeDistance(p.yx/0.265);
    // Tapered air channels terminate short of the two growth fronts.
    float pore=needle(q-vec2(0.091,0),0.074+0.011*hash12(seed+9.0),0.014+0.18*q.x);
    float rings=sin(core*465.0+1.3*valueNoise(p*16.0));
    float etch=0.00034*rings*(0.3+valueNoise(32.0*p));
    h=mix(h,0.031+etch+0.005*bell((core-0.025)/0.007)+0.004*bell((core-0.046)/0.004)
       +0.012*smoothstep(0.0,0.009,plate)-0.007*smoothstep(0.003,0.011,pore)
       -0.009*smoothstep(0.058,0.068,plate)+0.006*bell((plate-0.094)/0.006),smoothstep(0.0,0.01,core));
    h+=0.00068*valueNoise(p*45.0)+0.00025*valueNoise(p*119.0);
    // Small inclusions along growth steps, kept fixed in crystal space.
    vec2 g=p*42.0;
    vec2 k=hash22(floor(g));
    float bubble=(0.16-length(fract(g)-0.2-0.6*k))/42.0;
    bubble=min(bubble,(0.18-k.x)*0.2);
    return vec3(e,h,max(max(air,pore),bubble));
}
// Condensate on the pane. Each cap gathers the same moving strip light.
vec3 pane(vec2 p,vec3 bg,float lamp,float edge){
    float mist=valueNoise(p*3.5+6.0)*0.65+valueNoise(p*13.0)*0.35;
    float frost=smoothstep(0.59,0.96,mist)+0.63*exp(-abs(edge)*17.0);
    vec3 light=blue*(0.23+0.38*mist)+gold*bell((p.x+0.42*p.y-lamp)*2.4)*(1.0-smoothstep(1.6,2.54,abs(lamp)));
    vec3 c=bg+light*0.052*frost*valueNoise(p*77.0);
    for(int j=0;j<3;j++){
        float z=float(j);
        vec2 g=p*(9.0+18.0*z)+28.4*z;
        vec2 id=floor(g);
        vec2 k=hash22(id);
        float rad=0.048+0.164*sq(k.x);
        vec2 a=(fract(g)-0.24-0.52*hash22(id+8.0))/rad;
        float d=length(a);
        float cap=(1.0-smoothstep(0.81,1.13,d))*smoothstep(0.93,1.03,k.y+0.57*frost+z*0.037);
        float glint=bell(length(a-vec2(-0.38,0.45))*3.9);
        float arc=bell((d-0.8)*5.0)*max(0.0,0.5*a.x-a.y);
        c=mix(c,c*0.43+light*(0.03+0.69*arc+2.7*glint),cap);
    }
    return c;
}
vec3 city(vec2 p,float t){
    float glow=bell((p.x+1.1)*1.6)*bell((p.y-0.49)*1.9);
    vec3 c=blue*(0.004+0.23*glow+0.02*valueNoise(p*2.0));
    for(int j=0;j<4;j++){
        float z=float(j);
        vec2 a=p*(1.4+z)+z*7.2+vec2(0.085*sin(t+0.35*z),0.0);
        vec2 id=floor(a);
        vec2 r=hash22(id);
        float d=length(fract(a)-0.35-0.30*r);
        float s=0.112+0.12*r.x;
        c+=mix(gold,blue,step(0.62,r.y))*pow(r.x,9.0)*(1.0-smoothstep(s-0.115,s+0.115,d))
          *(0.009+glow+0.57*bell((p.x-1.36)*2.2)*bell((p.y+0.39)*3.0));
    }
    // Receding row of station lights, continuous across the film loop.
    vec2 rail=vec2(1.72*p.x-t/6.2831853, p.y+0.24*p.x+0.16);
    float d=length(vec2((fract(rail.x)-0.5)*0.58,rail.y));
    c+=gold*(0.25*bell(rail.y*3.4)+1.6*(1.0-smoothstep(0.048,0.149,d)))*smoothstep(0.4,1.7,p.x);
    return c;
}
vec3 photo(vec2 uv,float t){
    mat2 rot=spin(-0.31);
    vec2 p=rot*(uv+vec2(0.094,0.0));
    p+=0.004*vec2(valueNoise(p*15.0),valueNoise(p*16.0+8.0))+0.0016*valueNoise(p*78.0);
    vec3 m=crystal(p);
    float lamp=2.55*(t/3.14159265-1.0);
    vec3 back=city(uv,t);
    if(DEBUG_MODE==1)return vec3(max(m.x,0.0)*12.0);
    if(m.x<0.0)return pane(uv,back*(1.0-0.45*exp(m.x*165.0)),lamp,m.x);
    vec2 a=vec2(0.0016,0);
    vec2 slope=vec2(crystal(p+a).y-crystal(p-a).y,crystal(p+a.yx).y-crystal(p-a.yx).y)/0.0032;
    vec3 n=normalize(vec3(-slope,1.0));
    if(DEBUG_MODE==2)return n*0.5+0.5;
    vec3 r=reflect(vec3(0,0,-1),n);

    float light=bell((uv.x+uv.y*0.42-lamp)*3.1);
    // Offset the transmitted field and sample strip reflections on the outer face.
    vec3 c=city(uv+n.xy*1.38,t)*0.66;
    c+=blue*(0.025+0.096*bell((uv.y+uv.x*0.35-0.11)*6.0))*smoothstep(0.012,0.086,m.x);
    vec3 scatter=blue*(0.4+0.36*uv.y)+gold*light;
    c+=scatter*(0.023+0.19*exp(-m.x*260.0)+0.22*smoothstep(-0.001,0.003,m.z));
    c+=vec3(0.63,0.89,1.0)*pow(1.0-n.z,2.0)*3.2;
    c+=vec3(0.69,0.88,1.0)*3.7*bell((r.y+0.38*r.x-0.61+uv.y*0.18)*8.0);
    c+=blue*1.7*bell((r.x-0.5*r.y+0.45+uv.x*0.4)*12.0);
    c+=gold*14.0*bell((r.x+0.31*r.y+uv.x*0.92-lamp)*8.0)*smoothstep(0.03,0.38,length(r.xy));
    c+=scatter*1.45*bell((m.z-0.001)*670.0);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    for(int i=0;i<SAMPLES;i++){
        vec2 offset=spin(float(i)*2.39996)*vec2(sqrt((float(i)+0.5)/float(SAMPLES)),0);
        vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
        float defocus=1.0+2.2*smoothstep(0.32,1.05,abs(uv.y-0.32*uv.x));
        uv+=offset*defocus/iResolution.y;
        c+=tonemapAgX(photo(uv,6.2831853*fract(iTime/3.0))*0.94);
    }
    fragColor=vec4(linearToSrgb(c/float(SAMPLES))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
