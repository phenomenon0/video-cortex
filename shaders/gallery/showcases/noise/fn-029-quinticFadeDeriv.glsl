#version 300 es
// vec2 quinticFadeDeriv(vec2 f) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-029-quinticFadeDeriv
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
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
// First light | orthographic telephoto study, x across, z into scene.
// @render time=1.2
const float wind = 0.52;
const float pitch = 0.14;
const vec3 sunDir = vec3(0.98,0.21,0.08);

// Corner heights, with both partials in lattice units.
vec3 relief(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    vec2 u=quinticFade(f), du=quinticFadeDeriv(f);
    float a=hash12(i), b=hash12(i+vec2(1,0));
    float c=hash12(i+vec2(0,1)), d=hash12(i+1.0);
    return vec3(mix(mix(a,b,u.x),mix(c,d,u.x),u.y),
                du*vec2(mix(b-a,d-c,u.y),mix(c-a,d-b,u.x)));
}

vec3 summit(vec2 p, vec2 center,float h,vec2 slope) {
    vec2 q=(p-center)*slope;
    float r=sqrt(dot(q,q)+0.0003);
    return vec3(h-r,-slope*q/r);
}
vec3 terrain(vec2 p,int count) {
    vec3 v=summit(p,vec2(-0.42,0),0.76,vec2(0.79,1.13));
    vec3 b=summit(p,vec2(1.57,1.17),0.0,vec2(0.56,0.93));
    vec3 c=summit(p,vec2(-1.58,0.72),0.27,vec2(0.73,1.0));
    if(b.x>v.x)v=b;
    if(c.x>v.x)v=c;
    vec3 spur=summit(p,vec2(-0.82,-0.62),0.22,vec2(0.71,1.0));
    if(spur.x>v.x)v=spur;
    vec3 nearRidge=summit(p,vec2(1.86,-1.1),0.08,vec2(0.49,1.03));
    if(nearRidge.x>v.x)v=nearRidge;
    // Differentiate the rounded ridges and transform the row gradient back to world space.
    mat2 M=mat2(2.7,1.2,-1.2,2.7);
    float amp=0.36;
    for(int j=0;j<9;j++) {
        if(j>=count)break;
        vec3 s=relief(M*p+vec2(3.4,9.7));
        float k=s.x-0.46, r=sqrt(k*k+0.0012);
        v+=amp*vec3(0.16-r,-k/r*(s.yz*M));
        M=mat2(1.67,1.19,-1.19,1.67)*M;
        amp*=0.425;
    }
    return v;
}
float plume(vec2 q) {
    float f=0.0, a=0.55;
    for(int i=0;i<6;i++){
        f+=a*relief(q).x;
        q=mat2(1.6,1.3,-1.3,1.6)*q+3.7;
        a*=0.52;
    }
    return f;
}
float vapor(vec2 q,float t) {
    vec2 v=vec2(wind,-0.035);
    return mix(plume(q-v*t),plume(q+v*(1.0-t)),quinticFade(vec2(t)).x);
}
// Lift snow from a fixed lip. The curl of a travelling potential
// folds it into streaks without shifting the release point.
float drift(vec2 p,float t) {
    float x=max(p.x,0.0);
    float width=0.012+0.18*x;
    vec2 q=vec2(p.x,p.y-0.068*(1.0-exp(-5.0*x))+0.18*x*x);
    vec2 a=q*vec2(4.,10.)-vec2(1.1*t,0.0);
    vec2 grad=mix(relief(a+2.7).yz,relief(a+vec2(3.8,2.7)).yz,quinticFade(vec2(t)).x);
    q+=vec2(grad.y,-grad.x)*min(0.025,x*0.22);
    float dust=vapor(q*vec2(6.1,32.0)+14.6,t);
    float r=q.y/width;
    return smoothstep(-0.024,0.03,p.x)*exp(-r*r-3.4*x)*smoothstep(0.21,0.78,dust);
}
vec3 landscape(vec2 uv,float t) {
    vec3 fog=vec3(0.21,0.35,0.59);
    float sky=smoothstep(0.01,1.14,uv.y);
    float glow=exp(0.86*uv.x-1.4*uv.y);
    vec3 col=mix(vec3(1.05,0.39,0.21),vec3(0.025,0.079,0.21),sky);
    float cirrus=vapor(vec2(uv.x,uv.y-0.055*uv.x)*vec2(1.6,12.0),t);
    col+=vec3(1.5,0.54,0.18)*smoothstep(0.39,0.88,cirrus)*exp(-2.5*uv.y);
    col+=vec3(0.6,0.27,0.078)*glow;
    for(int i=0;i<3;i++){
        float k=float(i);
        float ridge=plume(vec2(uv.x*2.4,10.0+k*4.8))*0.38-0.06-0.137*k;
        vec2 foot=vec2(uv.x+0.34*(ridge-uv.y),10.0+k*4.8);
        foot.y+=0.65*uv.y;
        foot.x+=0.055*(plume(foot*8.0)-0.5);
        vec3 face=relief(foot*19.0);
        float flutes=smoothstep(-0.15,0.83,-face.y+0.7*relief(foot*52.).y+0.45*relief(foot*105.).y);
        float wash=exp(-max(0.,ridge-uv.y)*8.);
        col=mix(col,vec3(0.24,0.132,0.07)*flutes*wash+mix(vec3(0.28,0.24,0.32),fog,0.4)+
                vec3(0.55,0.24,0.075)*glow*0.34-k*0.071,smoothstep(-0.003,0.003,ridge-uv.y));
    }
    float z=-2.55;
    for(int j=0;j<150;j++){
        vec2 p=vec2(uv.x,z);
        float h=uv.y-pitch*z;
        float gap=h-terrain(p,6).x;
        if(gap<0.014)gap=h-terrain(p,9).x;
        if(gap<0.001){
            vec3 v=terrain(p,9);
            vec3 coarse=terrain(p,4);
            vec2 slopes=mix(coarse.yz,v.yz,0.55);
            vec3 n=normalize(vec3(-slopes.x,1,-slopes.y));
            float shadow=1.0;
            float d=0.006;
            for(int i=0;i<23;i++){
                float clearance=h+sunDir.y*d-terrain(p+sunDir.xz*d,7).x;
                shadow=min(shadow,smoothstep(-0.06,0.085,(clearance+0.004)/d));
                d*=1.31;
            }
            float snow=smoothstep(0.34,0.59,n.y+0.32*h+0.08*n.x);
            // Thin tilted beds break through steep slopes.
            float seam=h*59.0-17.0*p.x+4.0*coarse.x;
            float bed=0.72+0.46*relief(vec2(seam,p.x*3.)).x;
            float ao=clamp(0.73+8.0*(v.x-terrain(p,3).x),0.15,1.);
            float bank=vapor(p*1.3+6.0,t);
            float shaft=smoothstep(-0.44,0.07,h+0.16*p.x+0.72*(bank-0.5));
            vec3 stone=vec3(0.132,0.112,0.103)*bed;
            vec3 albedo=mix(stone,vec3(0.87,0.94,1),snow);
            col=albedo*(vec3(0.105,0.182,0.295)*ao*(0.26+n.y)
                 +vec3(5.6,1.83,0.51)*shadow*shaft*max(0.0,dot(n,sunDir)));
            float haze=max(0.,z+1.18);
            col=mix(col,fog+vec3(0.28,0.073,0.022)*glow*0.28,0.018+0.074*haze*haze);
            break;
        }
        z+=max(0.0012,0.31*gap);
        if(z>2.0)break;
    }
    float mist=vapor(uv*vec2(2.8,7.0)+21.,t);
    col=mix(col,fog*(0.22+mist)+vec3(0.085,0.038,0.018)*glow,smoothstep(0.41,1.07,0.7*mist-uv.y*0.65)*smoothstep(-1.32,-0.45,z));
    float spray=drift(uv-vec2(-0.406,0.663),t);
    spray+=0.46*drift((uv-vec2(-0.651,0.617))*1.6,fract(t+0.34));
    col=mix(col,vec3(3.8,1.77,0.82),0.86*spray);
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++) {
        vec2 offset=vec2(mod(2.0*float(i)+1.0-floor(float(i)/2.0),4.0),float(i));
        col+=0.25*landscape(uv+(offset-1.5)*0.5/iResolution.y,fract(iTime/3.0));
    }
    fragColor=vec4(linearToSrgb(tonemapAgXPunchy(col))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
