#version 300 es
// vec3 saturate(vec3 x) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-002-saturate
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
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Train | peafowl ocellus, raking skylight
// @render time=0.35
const float TILT = 1.23;
const float ROCK = 0.53;
const float DENSITY = 55.0;

vec3 canopy(vec2 p){
    float n=valueNoise(p*2.6)+0.45*valueNoise(p*5.0);
    vec3 c=vec3(0.007,0.029,0.028)*n*n;
    for(int i=0;i<27;i++){
        vec2 h=hash22(vec2(float(i),28.0));
        float d=length(p-(h-0.5)*vec2(4.0,2.35));
        float r=0.046+0.1*h.y;
        c+=mix(vec3(0.018,0.087,0.08),vec3(0.11,0.083,0.039),h.x*h.x)
          *(1.0-smoothstep(r*0.65,r*1.28,d))*pow(h.y,3.0);
    }
    return c;
}

vec3 plume(vec2 uv,float t,vec3 bg){
    vec2 p = rot2(TILT + 0.026*sin(t))*(uv-vec2(0.14,0.015));
    float y=p.y;
    p.x+=0.071*y*y+0.033*sin(t-1.8*y)+0.014*sin(2.0*t-2.3*y)*smoothstep(-1.7,0.8,y);
    float x=abs(p.x);
    // Side branches fan off the rachis and straighten in the eye.
    float base=max(0.0,-y-0.16);
    float sweep=0.73*base*base/(base+0.24);
    float side=sign(p.x);
    float u=x+sweep+0.103*base*base+0.15*x*y+0.11*x*y*y;
    float merge=smoothstep(0.0,0.19,x+base);
    float clump=valueNoise(vec2(u*14.0,2.0*y+sign(p.x)*10.0));
    float outer=smoothstep(0.49,0.86,u);
    u+=merge*(0.019*(clump-0.5)+0.008*sin(16.0*x-6.0*y)+outer*0.034*sin(10.0*y+3.0*u+t));
    u=u*side*DENSITY+0.5;
    float id=floor(u);
    vec2 seed=hash22(vec2(id,19.0));
    float h=fract(u)-0.5;
    float along=(y+0.54*x)*103.0+seed.x*31.0-abs(h)*1.4;
    // Paired, angled rows of interlocking barbules. Filter at preview scale.
    float fine=smoothstep(260.0,720.0,iResolution.y);
    float hooks=0.5+0.5*cos(TAU*(along*0.94-1.34*abs(h)));
    float cell=valueNoise(vec2(id,along))*(0.76+0.48*mix(0.5,hooks,fine));
    float small=valueNoise(vec2(id,along*0.29));
    float jitter=0.046*(seed.x-0.5)+0.025*(small-0.5);
    float r=length(vec2(x*1.08,y+0.025))+jitter;
    float heart=length(vec2(x*1.12,y-0.11))+0.133*exp(-76.0*x*x)*smoothstep(0.0,0.23,-y+0.12)+jitter*0.58;
    float phase=ROCK*sin(t)+p.x*1.85-y*0.58+0.67*(seed.y-0.5)+0.6*(small-0.5);
    // RGB passband weights for tilted multilayers
    vec3 blue=saturate(1.48*cos(vec3(3.5,1.02,-0.23)+phase*0.82)-0.14);
    vec3 green=saturate(1.32*cos(vec3(1.29,0.36,-1.42)+phase*0.86)-0.25);
    vec3 c=mix(vec3(0.002,0.002,0.012)+blue*0.012,vec3(0.002,0.036,0.17)+0.46*blue,smoothstep(0.285,0.325,heart));
    c=mix(c,vec3(0.006,0.18,0.22)+blue*0.62,smoothstep(0.43,0.50,r));
    c=mix(c,vec3(0.31,0.094,0.021)+green*vec3(0.54,0.12,0.01),smoothstep(0.546,0.58,r));
    c=mix(c,vec3(0.047,0.063,0.012)+green*0.27,smoothstep(0.70,0.76,r));
    c*=1.0-0.83*smoothstep(0.84,1.25,r);
    float tilt=phase+0.25*h+0.09*(cell-0.5);
    float light=exp(-3.4*tilt*tilt);
    float flash=exp(-24.0*tilt*tilt)*small*small;
    c+=flash*(0.45*c+vec3(0.05,0.08,0.085))*smoothstep(0.26,0.39,heart);
    float groove=1.0-smoothstep(0.29,0.53,abs(h));
    float ridge=exp(-84.0*h*h);
    c*=(0.22+1.14*light)*(0.34+seed.x)*(0.44+1.06*cell)*(0.13+groove*(1.0+0.64*h));
    c+=vec3(0.72,0.76,0.64)*ridge*(0.065+light*0.51)*small*smoothstep(0.26,0.4,heart);
    float width=mix(0.62,0.15+0.25*seed.y,outer);
    float tip=1.09-0.45*x*x+0.17*seed.x+0.085*clump;
    float coverage=(1.0-smoothstep(width-0.105,width+0.11,abs(h)))*(1.0-smoothstep(tip-0.14,tip,y));
    coverage*=1.0-outer*smoothstep(0.42,0.91,clump+0.25*seed.x);
    vec3 col=mix(bg,c,coverage);
    float shaft=x/(0.004+0.025*base);
    float root=smoothstep(0.0,0.38,base);
    col*=1.0-0.86*exp(-0.47*shaft*shaft)*root;
    // Longitudinal keratin bundles on a convex shaft, lit from one side.
    float fiber=valueNoise(vec2(side*shaft*8.0,y*4.0));
    float nx=clamp(side*shaft+0.13*(fiber-0.5),-1.0,1.0);
    float nz=sqrt(max(0.0,1.0-nx*nx));
    float key=max(0.0,0.74*nz-0.67*nx);
    float glint=exp(-39.0*(nx+0.39)*(nx+0.39));
    vec3 quill=vec3(0.46,0.255,0.086)*(0.07+key*key)*(0.56+0.58*fiber)
              +vec3(0.44,0.39,0.24)*glint*(0.32+fiber);
    return mix(col,quill,root*(1.0-smoothstep(0.78,1.1,shaft)));
}
void mainImage(out vec4 fragColor, in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=TAU*fract(iTime/3.0);
    vec3 bg=canopy(uv);
    float focus=smoothstep(0.53,1.7,length(uv-vec2(0.18,0.0)));
    vec3 c=vec3(0.0);
    for(int i=0;i<16;i++){
        vec2 off=vec2(i%4,i/4)-1.5;
        c+=tonemapAgX(plume(uv+off*(0.54/iResolution.y+focus*0.003),t,bg)*1.37)/16.0;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
