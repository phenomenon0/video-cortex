#version 300 es
// vec2 domRepeatId(vec2 p, vec2 s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-140-domRepeatId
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

// ---- shader-skills library: domain ----
// Cell index for repetition with period s (integer-valued; use with hash functions).
float domRepeatId(float p, float s) { return floor(p / s + 0.5); }
vec2 domRepeatId(vec2 p, vec2 s) { return floor(p / s + 0.5); }
vec3 domRepeatId(vec3 p, vec3 s) { return floor(p / s + 0.5); }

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
// Mantle | a breath across a peacock's train
// @render time=0.45
const float spanF=1.21;
const float breeze=0.068;
const int samplesF=24;
const vec2 pitchF=vec2(1.0,0.79);
const float tauF=6.2831853;
float sqF(float x){return x*x;}
float threadF(float u,float seed){return valueNoise(vec2(u,seed));}

vec3 train(vec2 p,float t,float px){
    vec3 ink=vec3(0.002,0.005,0.004);
    vec2 grid=domRepeatId(p,pitchF);
    // Back to front. Recompute the horizontal index on each staggered row.
    for(int j=1;j>=-1;j--){
        float row=grid.y+float(j);
        vec2 sheet=p-vec2(0.43*mod(row,2.0),0.0);
        vec2 base=domRepeatId(sheet,pitchF);
        for(int k=-1;k<=1;k++){
            vec2 id=base+vec2(float(k),float(j));
            vec2 seed=hash22(id+17.3);
            float hero=1.0-step(0.5,length(id));
            vec2 q=sheet-id*pitchF-0.11*(seed-0.5)*(1.0-hero);
            if(abs(q.x)>1.02 || abs(q.y)>0.96)continue;
            float phase=t-dot(id,vec2(1.36,1.17))+0.36*seed.x;
            float gust=sin(phase-0.9*q.y);
            float lift=cos(phase-0.9*q.y);
            float flex=sqF(max(0.0,q.y+0.56));
            q.x-=flex*(0.18*(seed.x-0.5)+breeze*gust)+0.019*sin(5.0*q.y+seed.y*5.0);
            q.y+=0.025*flex*lift;
            q.x*=1.0+0.12*q.y;
            float x=abs(q.x);
            float side=sign(q.x);
            float key=seed.x*110.0+side*8.0;
            // Coordinate along the rachis where this barb starts.
            float u=q.y-x*(1.07-0.58*x+0.36*q.y)+0.012*sin(16.0*q.y+7.0*x+key)*x;
            u+=0.009*x*sin(2.0*phase+23.0*u);
            float tuft=threadF(u*23.0,key)-0.5;
            float strand=u*138.0+0.79*tuft+0.36*sin(71.0*u+key);
            float fibre=threadF(2.0*strand,key+1.0);
            float crest=0.5+0.5*cos(tauF*strand);
            float split=smoothstep(0.76,0.99,threadF(u*56.0,key))*smoothstep(0.12,0.39,x);
            float d=length(q*vec2(0.86,0.97))-0.566;
            d+=0.044*tuft+0.018*(fibre-0.5)+0.074*split;
            if(d>0.18)continue;
            float shadow=(1.0-smoothstep(0.12,0.18,d))*exp(-max(d,0.0)/(0.066+0.023*lift));
            ink*=1.0-0.89*shadow;
            if(d>px)continue;
            // Pigment boundaries follow individual barb bundles.
            vec2 eye=q-vec2(0.0,0.101);
            eye.x*=1.03-0.71*eye.y;
            float dye=0.017*tuft+0.011*(fibre-0.5);
            float r=length(eye)+dye+0.012*sin(eye.x*14.0+seed.y*6.0);
            r/=mix(0.85+0.23*seed.y,1.0,hero);
            float pupil=length((eye+vec2(0.0,0.024-0.025*exp(-sqF(eye.x*30.0))))*vec2(0.98,1.08))+dye;
            // Cambered vanes either side of a flexible spine.
            vec3 n=normalize(vec3(1.4*q.x+0.19*gust+0.10*side+tuft*0.15,
                                  q.y*0.85+0.19*lift+0.07*sin(u*27.0),1.0));
            vec3 h=normalize(vec3(-0.29,0.17,1.0));
            float facing=max(0.0,dot(n,h));
            float flash=pow(facing,19.0);
            float sheen=pow(facing,5.0);
            // Short interlocking barbules. Break up the specular lobe along a barb.
            float hook=valueNoise(vec2(x*109.0+strand*0.67,strand*2.7));
            float fleck=valueNoise(vec2(x*24.0,strand*1.43+key));
            float barb=0.1+0.63*fibre+0.72*crest+0.36*tuft+0.39*hook;
            float angle=clamp(sheen+0.3*(fleck-0.5)+0.22*tuft,0.0,1.0);
            vec3 jade=mix(vec3(0.021,0.055,0.052),vec3(0.22,0.34,0.086),angle);
            jade=mix(jade,vec3(0.012,0.54,0.39),smoothstep(0.53,0.99,angle));
            vec3 copper=mix(vec3(0.16,0.055,0.021),vec3(1.19,0.54,0.125),angle);
            vec3 blue=mix(vec3(0.039,0.015,0.14),vec3(0.015,0.14,0.55),angle);
            vec3 lagoon=mix(vec3(0.006,0.078,0.14),vec3(0.006,0.56,0.6),angle);
            vec3 col=jade*(0.17+0.83*smoothstep(0.365,0.435,r));
            col=mix(col,lagoon,0.72*exp(-sqF((r-0.39)*83.0)));
            col=mix(col,copper,1.0-smoothstep(0.342,0.372,r));
            col*=0.34+0.66*smoothstep(0.264,0.35,r);
            col+=vec3(0.75,0.43,0.1)*exp(-sqF((r-0.282)*91.0));
            col=mix(col,lagoon,1.0-smoothstep(0.246,0.271,r));
            col=mix(col,blue,1.0-smoothstep(0.146,0.229,r));
            col=mix(col,vec3(0.003,0.004,0.032),hero*(1.0-smoothstep(0.123,0.138,pupil)));
            // Peripheral plumes carry bronze chevrons instead of miniature eyes.
            float band=exp(-sqF((r-0.39+0.07*seed.x)*22.0));
            vec3 cover=mix(jade,0.64*copper,band);
            cover*=0.36+0.64*smoothstep(0.31,0.47,r);
            col=mix(cover,col,hero);
            col*=max(0.06,barb)*(0.39+0.62*sheen+0.61*flash)*(1.0-0.85*split);
            float glint=pow(max(0.0,hook*fleck),3.0)*crest;
            col+=vec3(0.84,1.16,1.39)*glint*(0.074+1.05*flash)*(1.0-0.87*hero*(1.0-smoothstep(0.12,0.17,pupil)));
            col+=vec3(0.43,0.27,0.083)*sqF(fibre)*smoothstep(-0.061,0.0,d);
            float shaft=1.0-smoothstep(0.0005,0.004,x+0.011*q.y);
            col=mix(col,vec3(0.26,0.16,0.068)*(0.3+0.7*sheen),shaft);
            col*=mix(0.41,1.0,hero);
            ink=mix(ink,col,1.0-smoothstep(-px,px,d));
        }
    }
    return ink;
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=spanF/iResolution.y;
    vec2 uv=(fragCoord-0.5*iResolution.xy)*px;
    vec3 sum=vec3(0.0);
    for(int i=0;i<samplesF;i++){
        float a=float(i)*2.399963;
        float radius=sqrt((float(i)+0.5)/float(samplesF));
        vec2 offset=vec2(cos(a),sin(a))*radius*(0.67*px+0.006*smoothstep(0.33,1.1,length(uv)));
        vec2 p=mat2(0.8,0.6,0.6,-0.8)*(uv+offset)+vec2(0.115,0.102);
        p.x+=0.13*p.y*p.y;
        vec3 c=train(p,tauF*fract(iTime/3.0),px);
        sum+=tonemapAgX(c*1.48*exp(-1.85*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(samplesF))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
