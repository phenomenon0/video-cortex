#version 300 es
// float sdfThickness(vec3 p, vec3 n, float maxDepth) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-163-sdfThickness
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
// King tide | Pecten
// @render time=0.35
#define DEBUG_MODE 0
#define AA 2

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

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Thickness behind a surface point, estimated by sampling the SDF inside along -n (an "inverse AO"). Returns 0 (thin, light passes through) .. 1 (thick). maxDepth is the deepest sample in scene units.
float sdfThickness(vec3 p, vec3 n, float maxDepth) {
    float acc = 0.0;
    for (int i = ZERO; i < 4; i++) {
        float h = maxDepth * (float(i) + 1.0) / 4.0;
        acc += clamp(-map(p - n * h).x / h, 0.0, 1.0);
    }
    return acc / 4.0;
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
const float probe=0.125;
float phase;
vec2 tide;

vec3 fan(vec3 p){
    float a=atan(p.x,max(p.y,0.00001));
    float r=length(p.xy);
    float w=48.0*a+0.54*sin(8.0*a)+0.28*sin(17.0*a+2.0*r)+0.4*r;
    return vec3(a,r,w);
}
float margin(vec3 f){
    return 1.65-0.32*f.x*f.x+0.026*cos(f.z)+0.012*sin(11.0*f.x)
        +0.005*sin(f.z*2.0+0.8)+0.003*sin(f.z*3.0);
}
vec2 map(vec3 p){
    vec3 f=fan(p);
    float r=f.y;
    float rim=margin(f);
    float u=clamp(r/rim,0.0,1.0);
    float rib=cos(f.z);
    float flute=0.029*r*(rib-0.14*cos(2.0*f.z));
    float z=0.49*sin(1.92*r)*cos(1.32*f.x)+flute;
    float wall=mix(0.096,0.016,u)+min(r,rim)*0.008*rib;
    float edge=max(r-rim,0.44*abs(p.x)-p.y+0.028+0.038*sin(6.1*p.x)+0.12*smoothstep(0.82,1.24,abs(p.x)));
    float bevel=min(wall*0.75,0.011);
    vec2 d=vec2(abs(p.z-z)-wall,edge)+bevel;
    return vec2(length(max(d,0.0))+min(max(d.x,d.y),0.0)-bevel,1);
}
// A moving focus from a wave crest, in the plane of the valve
float pool(vec2 q){
    float x=q.x-0.45*q.y+0.18*sin(q.y*5.0+phase)+0.8*tide.x;
    float v=valueNoise(q*2.7+tide*0.41);
    return 0.037+2.15*exp(-4.2*x*x)+0.26*v*v+0.57*exp(-24.0*abs(v-0.55));
}
vec3 water(vec2 uv){
    float x=uv.x-0.56*uv.y;
    float shaft=valueNoise(vec2(4.0*x,0.54*uv.y)+tide*0.14);
    float glow=exp(-1.4*dot(uv-vec2(0.9,1),uv-vec2(0.9,1)));
    vec3 c=vec3(0.002,0.009,0.016)+vec3(0.045,0.33,0.37)*
        (0.11+glow)*(0.1+shaft*shaft*1.6)*smoothstep(-0.92,0.98,uv.y);
    for(int i=0;i<4;i++){
        float j=float(i);
        vec2 grid=uv*(4.0+5.5*j)+j*21.3+0.19*tide*vec2(0.7,1.0)+0.07*sin(phase+3.0*j);
        vec2 id=floor(grid);
        vec2 off=grid-id-0.5+(0.29+0.12*j)*(hash22(id)-0.5);
        float h=hash12(id+13.7);
        float d=length(off);
        float rad=mix(0.29,0.029,j/3.0)*h;
        c+=vec3(0.36,0.74,0.71)*pow(h,14.0)*(0.02+glow)*
            (1.0-smoothstep(rad*0.48,rad+0.052,d))*(0.09+j*0.13);
    }
    return c;
}
float bed(vec2 q){
    return -0.66-0.075*q.x+0.082*valueNoise(vec2(q.x*4.0,1.7))+0.02*valueNoise(q*26.0);
}
// Layered shingle. Compare projected heights so adjacent grains bury each other.
vec4 shingle(vec2 q,float y){
    float hmax=-0.02;
    vec3 normal=vec3(0,1,0);
    vec2 key=vec2(0);
    float size=0.0;
    for(int i=0;i<3;i++){
        float j=float(i);
        float scale=0.029+0.044*j*j;
        vec2 g=q*vec2(1.0,1.52)/scale+17.42*j;
        vec2 base=floor(g);
        for(int x=-1;x<=1;x++)for(int z=-1;z<=1;z++){
            vec2 k=base+vec2(x,z);
            vec2 center=k+0.5+0.77*(hash22(k)-0.5);
            float seed=hash12(k+2.8);
            float r=0.35+0.49*seed;
            vec2 v=g-center;
            v.y+=v.x*(hash12(k-3.5)-0.5);
            v.x*=0.86+0.53*hash12(k+9.0);
            float d=r*r-dot(v,v);
            if(d<=0.0 || seed<0.34*j)continue;
            vec2 origin=(center-17.42*j)*scale/vec2(1.0,1.52);
            if(origin.y>bed(origin)-0.06*scale)continue;
            float h=(sqrt(d)-0.29*j)*scale;
            if(h>hmax){
                hmax=h;
                key=k;
                normal=normalize(vec3(v.x,v.y*1.23,sqrt(d)));
                size=scale;
            }
        }
    }
    float mineral=hash12(key+4.3);
    float mottling=valueNoise(q*79.0)+0.5*valueNoise(q*216.0);
    vec3 n=normalize(normal+0.23*(vec3(mottling,valueNoise(q*100.0),0)-vec3(0.75,0.5,0)));
    float shade=0.12+0.88*smoothstep(-0.011,0.039,hmax);
    float shadow=0.12+0.88*smoothstep(0.04,0.54,length((q-vec2(-0.18,-0.65))*vec2(0.68,1.42)));
    vec3 stone=mix(vec3(0.038,0.083,0.089),vec3(0.56,0.32,0.152),pow(mineral,3.0));
    stone*=0.36+0.83*mottling;
    float l=max(0.0,dot(n,normalize(vec3(0.62,0.76,-0.16))));
    float s=pow(max(0.0,dot(n,normalize(vec3(0.51,0.72,0.52)))),17.0);
    vec3 c=shade*(stone*vec3(0.12,0.23,0.31)+shadow*(0.13+pool(q)*0.53)*(stone*l+vec3(0.76,0.97,1.0)*s*0.55));
    return vec4(c,max(size,-y));
}
vec4 gravel(vec2 q,float y){
    if(y>0.19)return vec4(0);
    vec4 g=shingle(q,y);
    float blur=smoothstep(0.04,0.39,-y);
    if(blur>0.0){
        for(int i=1;i<25;i++){
            float a=float(i)*2.4;
            vec2 d=vec2(cos(a),sin(a))*sqrt(float(i))*0.0037*blur;
            g.rgb+=shingle(q+d,y+d.y).rgb;
        }
        g.rgb/=25.0;
    }
    return g;
}
vec3 shell(vec3 p,vec3 n,vec3 rd,vec2 uv){
    vec3 f=fan(p);
    float lip=1.0-smoothstep(0.0,0.017,margin(f)-f.y);
    float t=sdfThickness(p,n,probe);
    float rib=cos(f.z);
    // Concentric accretion fronts interrupted by pigment laid down along the mantle.
    float age=f.y/(1.65-0.32*f.x*f.x+0.013*sin(11.0*f.x))+0.004*rib;
    age+=0.0025*valueNoise(p.xy*59.0)+0.005*valueNoise(p.xy*15.0);
    float ring=valueNoise(vec2(f.x*4.0,age*34.0));
    float grain=valueNoise(vec2(f.x*290.0,age*18.0));
    float fleck=valueNoise(vec2(f.x*53.0,age*42.0+grain));
    float stripes=sin(age*74.0+sin(17.0*age)+0.85*ring);
    float milk=smoothstep(0.54,0.78,0.34*fleck+0.29*ring+0.11*stripes+0.105*valueNoise(vec2(f.x*7.0,age*13.0))+0.21*grain+0.13*rib);
    float pores=valueNoise(p.xy*180.0);
    float lines=cos(675.0*age+ring*5.0);
    vec3 pigment=mix(vec3(0.15,0.005,0.017),vec3(0.93,0.21,0.038),0.41+0.35*stripes);
    pigment=mix(pigment,vec3(0.94,0.74,0.48),max(milk,lip*0.69));
    pigment*=0.56+0.43*grain+0.16*pores+0.11*lines;
    vec3 radial=vec3(sin(f.x),cos(f.x),0);
    vec3 b=normalize(n+radial*(0.059*lines+0.064*(pores-0.5))+vec3(radial.y,-radial.x,0)*0.1*(grain-0.5));
    vec3 l=normalize(vec3(-0.74,0.63,0.26));
    float diffuse=max(0.0,dot(l,b));
    float occ=0.61+0.34*rib;
    float beam=pool(uv);
    vec3 c=pigment*(vec3(0.064,0.16,0.23)*occ+diffuse*vec3(0.53,0.62,0.68)*occ);
    float trans=pow(1.0-t,2.6);
    c+=beam*trans*vec3(4.8,1.22,0.24)*(vec3(0.055,0.026,0.01)+pigment);
    vec3 ref=reflect(rd,b);
    float sky=pow(max(0.0,ref.y),6.0);
    c+=vec3(0.24,0.58,0.74)*sky*0.24*occ;
    c+=vec3(0.94,0.89,0.74)*pow(max(dot(ref,l),0.0),44.0)*occ*0.77;
    // Narrow surface reflection across the crest of each flute.
    float sheen=exp(-42.0*pow(abs(ref.x+0.31*ref.y-0.14),2.0));
    c+=vec3(0.32,0.52,0.62)*sheen*smoothstep(0.17,0.95,ref.y)*(0.31+pores)*occ;
    c*=smoothstep(-0.065,0.27,uv.y-bed(uv));
#if DEBUG_MODE == 5
    c=vec3(t);
#endif
    return c;
}
vec3 scene(vec2 uv){
    float y=uv.y-bed(uv);
    vec4 stones=gravel(uv,y);
    if(stones.a>0.0)return stones.rgb;
    vec2 q=uv-vec2(-0.05,-0.80);
    q=mat2(0.979,0.205,-0.205,0.979)*q;
    vec3 rd=normalize(vec3(0.29,-0.09,-1.0));
    vec3 ro=vec3(q.x/0.96,q.y,0)-rd*2.0;
    vec3 hit=raymarch(ro,rd,1.28,2.25,0.32);
    if(hit.x<0.0)return water(uv);
    vec3 p=ro+rd*hit.x;
    return shell(p,calcNormal(p,0.0014),rd,uv);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.0);
    tide=vec2(sin(phase),cos(phase));
    vec3 c=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.0*(fragCoord+(vec2(i,j)+0.5)/float(AA)-0.5)-iResolution.xy)/iResolution.y;
        c+=tonemapAgX(scene(uv)*1.22/(1.0+0.29*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
