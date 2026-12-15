#version 300 es
// float fillAA(float d, float px) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/post/fn-277-fillAA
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

// ---- shader-skills library: post ----
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Pelagia | drifting alongside a free swimmer
// @render time=1.2
const vec3 ice=vec3(0.18,0.78,1.0);

const float cycle=6.2831853;

vec3 sea(vec2 p,float t){
    float beam=exp(-1.6*length(p-vec2(-0.05,1.23)));
    vec3 c=vec3(0.0006,0.0018,0.006)+vec3(0.005,0.095,0.22)*beam*
      (0.35+valueNoise(vec2(p.x-0.36*p.y,0.2)*5.0+0.1*sin(t)));
    for(int i=0;i<5;i++){
        float k=float(i);
        float scale=3.0+k*2.2;
        vec2 q=(p+vec2(0.038*sin(t+k),0.023*cos(t-k)))*scale;
        vec3 h=hash32(floor(q)+k);
        float r=length(fract(q)-0.2-0.6*h.xy);
        float w=0.018+0.038*abs(k-3.0);
        c+=ice*pow(h.z,5.0)*0.0016/w*exp(-r*r/(w*w));
    }
    return c;
}

vec3 swimmer(vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float px=1.0/iResolution.y; // half a display pixel per subcell
    float t=cycle*fract(iTime/3.0);
    vec3 c=sea(uv,t);
    float a=0.255+0.038*sin(t);
    vec2 p=mat2(cos(a),-sin(a),sin(a),cos(a))*(uv-vec2(0.51+0.08*sin(t),0.08+0.045*cos(t)));
    float pump=0.5+0.5*cos(t);
    float R=0.68-0.135*pump, A=0.72+0.14*pump;
    float lip=0.34*A;
    vec2 q=p/vec2(A,R);
    // Projected rim. Convert the implicit ellipse to local normal distance.
    vec2 axes=vec2(p.x<0.0?lip:A,R);
    vec2 e=p/axes;
    float phi=atan(e.y,-e.x+1e-7);
    float lobes=cos(24.0*phi+0.4*sin(7.0*phi));
    float edge=(length(e)-1.0)/max(0.01,length(e/axes))+
        (0.011*lobes+0.005*cos(48.0*phi))*(1.0-smoothstep(-0.1,0.06,p.x));
    float shell=fillAA(edge,px);
    float z=sqrt(max(0.0,1.0-dot(q,q)));
    vec3 amber=vec3(1.0,0.116,0.016);
    vec3 white=vec3(0.75,0.93,1.0);
    float back=(length(p/vec2(lip,R))-1.0)*lip;
    c+=shell*(ice*(0.014+0.025*z)+amber*(0.04+0.14*exp(-32.0*abs(back))));
    c+=ice*0.044*exp(-abs(edge)*23.0);
    // Threads on the far side show through the veil. The near fringe
    // overlays the mouth folds. Subtract two ramps to conserve thin widths.
    for(int layer=0;layer<2;layer++){
        for(int i=0;i<27;i++){
            float k=float(i)+27.0*float(layer);
            vec3 h=hash32(vec2(k,13.0));
            float az=cycle*(0.25+0.5*float(layer)+(float(i)+0.35*h.x)/54.0);
            float x=-p.x-lip*cos(az)+0.02;
            float u=x/(0.77+0.97*h.y);
            if(u<0.0||u>1.0)continue;
            float trail=smoothstep(0.0,0.86,x);
            float y=sin(az)*mix(R,0.34+0.08*cos(t-4.0*x),trail);
            y+=trail*(0.105*sin(5.0*x-t+az)+0.071*sin(7.0*x-t+k)+0.035*sin(13.0*x-2.0*t+k)
                +0.008*sin(29.0*x-t+k));
            float beads=pow(0.5+0.5*sin(122.0*x+k+3.0*sin(x*15.0)),4.0);
            float w=(0.0014+0.003*h.x+0.0016*beads)*(1.0-u);
            float d=abs(p.y-y);
            vec3 pigment=mix(ice,vec3(1.0,0.35,0.09),smoothstep(0.12,0.82,h.z));
            float span=px+0.004*(1.0-float(layer));
            float cover=fillAA(d-w,span)-fillAA(d+w,span);
            c*=1.0-0.36*cover;
            c+=pigment*(0.13+0.76*h.x)*(0.42+0.58*float(layer))*
              (cover*(0.5+beads)+0.066*(1.0-u)*exp(-74.0*d));
        }
        if(layer==1)break;
        // Narrow, twisted stems with a pleated membrane on either side.
        for(int i=0;i<7;i++){
            float k=float(i);
            float x=0.39-p.x;
            float u=x/(1.56+0.37*sin(k*4.0));
            if(u<0.0||u>1.0)continue;
            float flow=smoothstep(0.0,0.64,x);
            float y=(k-3.0)*0.094*mix(0.24,1.0,flow)+flow*
                (0.126*sin(5.0*x-t+k)+0.037*sin(13.0*x-t+k*5.0));
            float v=p.y-y;
            if(abs(v)>0.21)continue;
            float twist=14.0*x-t+k+1.1*sin(8.0*x-t+k);
            float width=0.092*sqrt(1.0-u)*smoothstep(0.0,0.33,x);
            float s=x+v*0.45*sin(twist)+v*v*2.4;
            float f=s*(61.0+4.0*k)+2.6*sin(21.0*s+k)+0.7*sin(42.0*s-t+k)+k;
            float n=valueNoise(vec2(s*65.0,v*22.0)+k);
            float fold=0.5+0.5*sin(f+3.35*n);
            float w=width*(0.35+0.42*abs(cos(twist))+0.23*fold+0.32*n);
            float d=(abs(v)-w)*0.54;
            float rim=exp(-145.0*abs(d));
            float stem=exp(-abs(v)*128.0);
            vec3 silk=mix(vec3(0.085,0.014,0.016),vec3(0.72,0.51,0.29),fold*n);
            silk*=0.18+0.65*fold;
            silk+=white*(0.55*rim*(0.25+n)+0.38*stem)+amber*(0.035+0.46*stem);
            float shade=0.21+0.55*smoothstep(-0.18,0.44,x)+0.32*y+0.26*sin(k*7.0+twist);
            c=mix(c,silk*shade,fillAA(d,px)*(0.47+0.4*fold)*smoothstep(0.0,0.14,x));
        }
    }
    if(shell>0.0){
        // Gastric pouches beneath the exumbrella
        for(int i=0;i<5;i++){
            float k=float(i)-2.0;
            vec2 b=(p-vec2(0.35-0.043*k*k,k*0.145*R/0.65))/vec2(A*0.37,R*0.164);
            b.y+=0.29*k*b.x+0.08*sin(10.0*b.x+k);
            float g=length(b)-1.0+0.14*valueNoise(b*7.0);
            c=mix(c,amber*(0.11+0.36*valueNoise(6.0*b)+0.64*exp(-abs(g)*6.0)),0.78*fillAA(g*0.1,px));
        }
        float axial=0.9404*q.x+0.34*z;
        float theta=atan(q.y,0.9404*z-0.34*q.x+1e-7);
        float radial=sqrt(max(0.0,1.0-axial*axial));

        float n=valueNoise(q*14.0)+0.43*valueNoise(q*36.0);
        float flecks=valueNoise(q*88.0);
        float phase=12.0*theta+0.63*sin(7.0*axial)+0.57*n;
        float rib=abs(sin(phase));
        float vein=abs(rib-0.44-0.22*sin(12.0*axial+theta*4.0));
        float canals=(exp(-rib*9.0)+0.42*exp(-vein*17.0))*smoothstep(0.04,0.46,radial);
        float hood=smoothstep(0.04,0.65,axial+0.18*n-0.14);
        float band=exp(-abs(axial-0.125-0.036*sin(phase*2.0))*49.0);
        float mottling=smoothstep(0.81,1.05,flecks*0.57+n*0.48);
        float fres=pow(1.0-z,3.0);
        vec3 normal=normalize(vec3(q,z)+0.048*vec3(n,flecks,0.0));
        float sky=max(0.0,dot(normal,normalize(vec3(0.18,0.84,0.49))));
        float spec=pow(sky,32.0)*(0.61+1.16*flecks);
        float lit=0.43+0.34*q.y+0.16*n;
        vec3 gel=ice*(0.006+0.21*fres+0.074*sky*sky);
        gel+=amber*lit*(0.012+0.08*hood+1.19*canals+0.94*band+
            0.26*mottling+0.28*exp(-max(axial,0.0)*11.0));
        gel+=white*(spec+0.43*mottling*mottling+0.45*fres*flecks+0.54*band*canals+0.19*canals*sky);
        c=mix(c,c*vec3(0.79,0.66,0.59)*(0.85-0.58*canals)+gel,shell);
    }
    c+=(mix(amber,white,smoothstep(-0.1,0.23,p.x))*(0.52+0.25*lobes)+ice*0.29)*exp(-abs(edge)*182.0);
    return tonemapAgX(c*1.26);
}

// Four subcells resolve folds where several translucent edges overlap.
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.0);
    for(int j=0;j<4;j++){
        vec2 offset=0.5*vec2(j%2,j/2)-0.25;
        sum+=swimmer(fragCoord+offset);
    }
    fragColor=vec4(linearToSrgb(sum*0.25)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
