#version 300 es
// vec4 jfaStep2D(sampler2D seedTex, ivec2 pixel, ivec2 texSize, int jumpDist) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-121-jfaStep2D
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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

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
// One 2D Jump Flooding Algorithm (JFA) propagation step over a 3x3 neighborhood at offset jumpDist pixels. seedTex encodes (seedPixelX, seedPixelY, validFlag > 0.5, sign) using nearest-neighbor float storage. Preserves the pixel's own sign in .w while propagating the closest valid seed coordinate in .xy.
vec4 jfaStep2D(sampler2D seedTex, ivec2 pixel, ivec2 texSize, int jumpDist) {
    vec2 p = vec2(pixel) + 0.5;
    vec4 selfSample = texelFetch(seedTex, clamp(pixel, ivec2(0), texSize - 1), 0);
    vec2 bestSeed = selfSample.xy;
    float bestValid = selfSample.z;
    float bestDist2 = (bestValid > 0.5) ? dot2(p - bestSeed) : 1e20;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dy == 0) continue;
            ivec2 q = pixel + ivec2(dx, dy) * jumpDist;
            if (q.x < 0 || q.y < 0 || q.x >= texSize.x || q.y >= texSize.y) continue;
            vec4 cand = texelFetch(seedTex, q, 0);
            if (cand.z > 0.5) {
                float d2 = dot2(p - cand.xy);
                if (d2 < bestDist2) {
                    bestDist2 = d2;
                    bestSeed = cand.xy;
                    bestValid = 1.0;
                }
            }
        }
    }
    return vec4(bestSeed, bestValid, selfSample.w);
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
// Last breath • Image reads Buffer A, 256 square nearest float.
// @render time=0.16
const float HEAT = 1.0;
const float ASH = 0.6;

float grain(vec2 p) {
    return 0.52*valueNoise(p)+0.28*valueNoise(p*2.14)+0.14*valueNoise(p*4.31)+0.06*valueNoise(p*8.7);
}
// Nearest site from the unit JFA pass. Reconstruct subpixel perpendicular
// bisectors against surrounding sites for a continuous bevel profile.
vec3 coal(vec2 p) {
    vec4 seed = jfaStep2D(iChannel0,ivec2(p),ivec2(256),1);
    vec2 cell = floor(seed.xy/23.0);
    float edge = 45.0;
    for(int j=-2;j<=2;j++) for(int i=-2;i<=2;i++){
        if(i==0 && j==0) continue;
        vec2 id=cell+vec2(i,j);
        vec2 q=floor(23.0*(id+0.15+0.70*hash22(id)))+0.5;
        edge=min(edge,dot(0.5*(seed.xy+q)-p,normalize(q-seed.xy)));
    }
    return vec3(max(edge,0.0),hash12(seed.xy),length(seed.xy-p));
}
// A sloping bed of coals seen through a defocused lens.
vec3 hearth(vec2 uv,float t){
    vec2 p=uv*vec2(2.1,3.8);
    float ember=grain(p+0.15*vec2(cos(t),sin(t)));
    float light=pow(max(ember,0.0),5.0)*3.0;
    vec3 col=vec3(0.007,0.009,0.016)+vec3(1.1,0.07,0.002)*light;
    for(int i=0;i<42;i++){
        vec3 r=hash33(vec3(float(i),32,6));
        vec2 v=uv-(r.xy-0.5)*vec2(4.1,2.45);
        float radius=0.04+0.18*r.z;
        float k=length(v)/radius;
        float b=0.5+0.5*sin(t+32.0*r.y);
        col+=vec3(1.0,0.132,0.011)*b*b*r.x*
           (0.65*(1.0-smoothstep(0.72,1.16,k))+0.24*exp(-k*k*0.6));
    }
    return col*vec3(0.28,0.33,0.48);
}
// Spatially correlated fluting, open pores and breached carbon crust.
vec2 planePoint(vec2 p){
    vec2 bend=vec2(grain(p*0.115),grain(p*vec2(0.042,0.123)));
    return p+128.0+9.0*(bend-0.5)+
        1.6*(vec2(valueNoise(p*0.63),valueNoise(p*vec2(0.27,1.23)))-0.5);
}
vec4 surface(vec2 p){
    vec3 c=coal(planePoint(p));
    float f=grain(p*vec2(0.086,1.42));
    float splits=smoothstep(0.58,0.74,f+0.14*(grain(p*0.34)-0.5));
    float d=c.x-0.38-0.65*grain(p*0.38)-0.64*splits;
    float h=(3.5+4.2*c.y-0.11*c.z)*smoothstep(-0.25,2.35,d);
    h+=0.8*f-1.85*splits;
    return vec4(h,d,c.y,f);
}
float skin(vec2 p){
    return 0.17*grain(p*vec2(0.65,4.2))+0.08*valueNoise(p*4.3);
}
vec3 branch(vec2 uv,float t){
    vec2 a=mat2(0.955,-0.296,0.296,0.955)*uv;
    a.y+=0.044*sin(2.4*a.x)+0.048;
    float width=0.565+0.075*sin(2.1*a.x)+0.056*grain(a*7.0);
    float side=a.y/width;
    if(abs(side)>=1.0) return hearth(uv,t);
    float z=sqrt(1.0-side*side);
    vec2 p=vec2(a.x*39.0,asin(side)*41.0);
    // March down to the frontmost char plate. Refine the crossing.
    vec2 slope=vec2(0.17,0.68+0.42*side);
    float hi=9.0,lo=-1.5;
    for(int i=0;i<20;i++){
        float level=9.0-0.525*float(i);
        if(surface(p-slope*level).x>=level){lo=level;break;}
        hi=level;
    }
    for(int i=0;i<5;i++){
        float level=0.5*(lo+hi);
        if(surface(p-slope*level).x>=level)lo=level;
        else hi=level;
    }
    p-=slope*lo;
    vec4 s=surface(p);
    float e=0.135;
    vec2 dx=vec2(e,0.0),dy=dx.yx;
    vec2 grad=vec2(surface(p+dx).x-surface(p-dx).x,surface(p+dy).x-surface(p-dy).x);
    grad+=vec2(skin(p+dx)-skin(p-dx),skin(p+dy)-skin(p-dy))*2.2;
    vec3 n=normalize(vec3(-grad,2.0*e));
    n.yz=mat2(z,-side,side,z)*n.yz;
    vec3 key=normalize(vec3(-0.53,0.81,0.34));
    float shadow=1.0;
    for(int i=1;i<=5;i++){
        float r=0.39*float(i*i);
        float h=surface(p+key.xy*r).x-s.x;
        shadow=min(shadow,smoothstep(-0.28,0.48,0.49+side*0.65-h/r));
    }
    float dust=grain(p*vec2(0.27,0.61));
    float ash=smoothstep(0.51,0.68,0.53*dust+0.27*s.w+0.2*s.z+0.21*(grain(p*2.0)-0.5)+0.25*(grain(p*0.13)-0.5));
    float ao=smoothstep(-0.45,3.5,s.y);
    float lambert=max(dot(n,key),0.0);
    float sheen=pow(max(dot(n,normalize(key+vec3(0,0,1))),0.0),15.0);
    vec3 carbon=vec3(0.52,0.67,0.9)*(0.039+ASH*ash);
    vec3 col=carbon*(0.115+1.35*shadow*lambert)+vec3(0.13,0.17,0.2)*sheen*shadow;
    col*=ao*(0.36+0.9*z)*(0.5+0.96*dust);
    // A travelling oxygen front catches the open seams first.
    float wave=0.5+0.5*cos(t-0.063*p.x-0.027*p.y+1.3*dust);
    float fuel=smoothstep(0.29,0.62,grain(p*0.092)+0.09*(s.w-0.5));
    float heat=HEAT*(0.016+1.35*wave*wave)*(0.049+fuel)*(0.36+0.64*z);
    // Thin longitudinal checks can re-open in the middle of a plate.
    float checkLine=smoothstep(0.65,0.76,s.w)*smoothstep(0.39,0.65,dust);
    float core=heat*(exp(-max(0.0,s.y)*1.53)+checkLine*0.38)*(0.38+1.25*grain(p*1.48));
    col+=vec3(10.4,0.31+1.9*core,0.12*core*core)*core;
    col+=vec3(1.0,0.048,0.004)*heat*exp(-0.45*max(0.0,s.y));
    col+=vec3(0.102,0.012,0.002)*max(0.0,-n.y)*ao*(0.3+wave);
    // Warm light scattered by the smoke close to an exposed edge.
    col+=vec3(0.054,0.005,0.001)*wave*(1.0-ao);
    return col;
}
vec3 sparks(vec2 uv,float t){
    vec3 light=vec3(0);
    for(int i=0;i<26;i++){
        vec3 r=hash33(vec3(i,26,3));
        float age=fract(t/6.2831853+r.x);
        float x=(r.y-0.5)*3.5;
        vec2 pos=vec2(x+age*(0.4+0.13*sin(7.0*age+r.z*18.0)),0.31*x+0.54+age*(0.8+r.z));
        vec2 delta=uv-pos;
        delta.x-=0.28*delta.y;
        float d=length(delta*vec2(1.0,0.48))/(0.0018+0.009*r.z*r.z);
        light+=vec3(5.0,1.3,0.12)*(exp(-d*d)+0.075*exp(-0.3*d))*smoothstep(0.0,0.08,age)*(1.0-age);
    }
    return light;
}
void mainImage(out vec4 color,in vec2 coord){
    float t=6.2831853*fract(iTime/3.0);
    vec3 sum=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 off=vec2(i%2,i/2)*0.5-0.25;
        vec2 uv=(2.0*(coord+off)-iResolution.xy)/iResolution.y;
        vec3 col=branch(uv,t)+sparks(uv,t);
        sum+=tonemapAgX(col*exp(-0.31*dot(uv,uv)));
    }
    color=vec4(linearToSrgb(sum*0.25),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
