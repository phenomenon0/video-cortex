#version 300 es
// vec3 filmGrain(vec3 col, float amount, float n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/post/fn-281-filmGrain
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
// Signal-dependent film grain: noise grows with sqrt(intensity), as photon noise does. n should be zero-mean noise (e.g. hash13(vec3(fragCoord, iFrame)) * 2 - 1). Apply in linear HDR before tonemapping.
vec3 filmGrain(vec3 col, float amount, float n) {
    return col + amount * sqrt(max(col, 0.0)) * n;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// DARK CURRENT • macro study of a pulsed tungsten element
// @render time=0.36
const float GRAIN = 0.021;
const float TURNS = 12.0;
const float WIRE = 0.020;
const float FULL = 6.28318530718;
float heat, phase, sag;
float bell(float x) { return exp(-x*x); }

// The end turns straighten into the two cold lead-ins.
// Orthographic camera, positive depth toward the viewer.
vec3 coil(float u) {
    // Unwind the first and last half turns to keep the lead bend broad.
    float winding = u + 0.047*(1.0-smoothstep(0.0,0.08,u))
                      - 0.047*smoothstep(0.92,1.0,u);
    float a = FULL*TURNS*winding + 0.19*sin(21.0*u);
    float x = 2.0*u-1.0;
    float r = (0.212 + 0.008*sin(19.0*u)+0.003*sin(37.0*u))
            * smoothstep(0.0,0.091,min(u,1.0-u));
    float z = r*sin(a);
    return vec3(x+0.54*z,0.17-sag*(1.0-x*x)-r*cos(a),z-0.54*x);
}
vec3 studio(vec2 p) {
    vec3 c = vec3(0.004,0.009,0.014);
    float glass = p.x+0.22*p.y*p.y+0.12*p.y;
    c+=vec3(0.08,0.27,0.37)*(bell((glass+1.42)*5.0)+0.35*bell((glass+1.2)*31.0)
            +0.18*bell((glass+1.08)*72.0))*smoothstep(-1.0,0.84,p.y);
    c+=vec3(0.08,0.15,0.19)*bell((glass+0.88)*2.3)*bell((p.y-0.85)*3.0);
    c+=vec3(0.25,0.105,0.038)*bell((p.x-1.35+0.22*p.y*p.y)*7.0)*bell((p.y+0.87)*1.7);
    for(int i=0;i<22;i++) {
        vec3 h=hash32(vec2(i,13));
        vec2 q=p-(h.xy-0.5)*vec2(4.5,2.85);
        float r=length(q)/(0.035+0.26*h.z);
        c+=mix(vec3(0.035,0.107,0.154),vec3(0.36,0.136,0.033),step(0.57,h.x))
           *(1.0-smoothstep(0.79,1.16,r))*(0.63+0.37*bell((r-0.88)*8.0))*h.z*h.z;
    }
    return c;
}

// Lathed ferrule, two compression grooves and a rolled lip.
float profile(float y) {
    float w=0.068+0.045*smoothstep(-0.263,-0.245,y);
    w+=0.009*(smoothstep(-0.24,-0.232,y)-smoothstep(-0.21,-0.202,y));
    w-=0.008*(bell((y+0.166)*130.0)+bell((y+0.137)*150.0));
    w-=0.012*bell((y-0.057)*110.0);
    float cap=max(y-0.096,0.0);
    return w-0.042+sqrt(max(0.0,0.042*0.042-cap*cap));
}
vec3 contactMetal(vec2 p,vec3 bg) {
    float side=sign(p.x);
    vec2 q=vec2(p.x-side*1.224,p.y-0.17);
    float w=profile(q.y);
    // Heat-darkened bead around the opening of the swage.
    vec2 socket=(vec2(side*q.x,q.y)+vec2(0.097,0.0))/vec2(0.035,0.046);
    float lip=length(socket);
    if(lip<1.0) {
        float glint=bell((lip-0.81)*9.0)*max(0.0,socket.y-0.4*socket.x);
        return vec3(0.011,0.008,0.006)+(vec3(0.43,0.55,0.63)+
            vec3(2.4,0.52,0.06)*heat*heat)*glint;
    }
    if(abs(q.x)>w || q.y>0.138) return bg;
    float slope=(profile(q.y+0.002)-profile(q.y-0.002))*250.0;
    float x=q.x/w;
    vec2 st=vec2(asin(clamp(x,-1.0,1.0))*w,q.y);
    float oxide=valueNoise(st*29.0)+0.45*valueNoise(st*83.0);
    float lines=valueNoise(st*vec2(17,355))-0.5;
    float pits=valueNoise(st*242.0)-0.5;
    vec3 n=normalize(vec3(x+0.042*pits,-slope+0.08*lines,sqrt(max(0.0,1.0-x*x))));
    vec3 r=reflect(vec3(0,0,-1),n);
    float stripe=r.x+0.13*r.y+0.035*lines;
    vec3 base=mix(vec3(0.055,0.048,0.042),vec3(0.012,0.023,0.034),smoothstep(0.32,1.1,oxide));
    vec3 sky=vec3(0.49,0.75,0.91)*(0.8*bell((stripe+0.81)*5.7)+
             1.7*bell((stripe+0.62)*25.0)+0.53*bell((stripe-0.91)*15.0)+
             0.25*bell((stripe-0.18)*7.0)+1.6*bell((r.y-0.74)*4.0));
    float falloff=bell((q.y+0.12)*2.7);
    float hot=bell((stripe+side*0.87)*4.0)*falloff;
    vec3 light=vec3(1.0,0.255,0.039)*heat*heat*
        (3.1*hot*bell((r.y+0.12)*2.8)+0.37*falloff*(1.0-side*x));
    float ao=1.0-0.94*bell((q.y+0.266)*25.0)-0.48*bell((q.y-0.057)*118.0);
    ao*=1.0-0.9*bell(q.y*26.0)*smoothstep(0.26,1.0,-side*x);
    return (base+(sky+light)*(1.24-0.4*oxide))*(1.0+0.41*lines+0.34*pits)*ao;
}

// Front envelope of finite circular segments, interpolated axial tangent.
void tube(vec2 p,vec3 a,vec3 b,vec3 ta,vec3 tb,float u,float du,
          inout float depth,inout vec3 color,inout float glow) {
    vec3 d=b-a;
    float dd=max(dot(d.xy,d.xy),1e-10);
    float f=dot(p-a.xy,d.xy)/dd;
    vec2 v=p-a.xy-d.xy*clamp(f,0.0,1.0);
    float rr=dot(v,v);
    float power=heat*smoothstep(0.03,0.235,min(u,1.0-u));
    glow+=power*power*exp(-rr*185.0)*length(d);
    if(rr>WIRE*WIRE) return;
    float s=clamp(f+sqrt(max(WIRE*WIRE-rr,0.0))*d.z*inversesqrt(dot(d,d)*dd),0.0,1.0);
    vec3 center=a+s*d;
    vec2 offset=p-center.xy;
    float z=sqrt(max(WIRE*WIRE-dot(offset,offset),0.0));
    if(center.z+z<=depth) return;
    depth=center.z+z;
    vec3 t=normalize(mix(ta,tb,s));
    vec3 n=vec3(offset,z)/WIRE;
    n=normalize(n-t*dot(n,t)+vec3(0,0,1e-6));
    vec3 r=reflect(vec3(0,0,-1),n);
    float along=u+du*s;
    float rough=valueNoise(vec2(along*2900.0,n.z*4.0));
    vec3 alloy=vec3(0.022,0.026,0.031)+vec3(0.27,0.46,0.58)*
       (bell((r.x+0.72)*3.6)+1.8*bell((r.y-0.65)*5.0)+0.35*bell((r.x-0.4)*8.0));
    alloy+=vec3(1.0,0.265,0.045)*heat*heat*(0.08+1.4*bell((r.x+sign(p.x)*0.89)*4.0));
    power=heat*smoothstep(0.025,0.245,min(along,1.0-along));
    power*=0.96+0.04*sin(29.0*along)+0.023*(rough-0.5);
    vec3 emission=vec3(18.0,4.7*power,0.69*power*power)*power*power;
    color=alloy*(0.56+0.64*rough)+emission*(0.33+0.67*max(0.0,n.z));
}
vec3 exposureAt(vec2 p, vec3 background) {
    vec3 color=contactMetal(p,background);
    float depth=-10.0, glow=0.0;
    float side=p.x<0.0?-1.0:1.0;
    vec3 end=coil(0.5+0.5*side);
    vec3 lead=vec3(side*0.137,0,0);
    tube(p,end,end+lead,lead,lead,0.0,0.0,depth,color,glow);
    int base=int(floor((p.x+1.0)*0.5*TURNS));
    const int COUNT=44;
    const float du=1.0/(TURNS*float(COUNT));
    if(abs(p.y)<0.68) for(int i=-2;i<=2;i++){
        int turn=base+i;
        if(turn<0 || turn>=int(TURNS)) continue;
        float u0=float(turn)/TURNS;
        vec3 a=coil(u0), b=coil(u0+du), ta=b-coil(u0-du);
        for(int j=0;j<COUNT;j++){
            float u=u0+float(j)*du;
            vec3 nextPoint=coil(u+2.0*du);
            vec3 tb=nextPoint-a;
            tube(p,a,b,ta,tb,u,du,depth,color,glow);
            a=b; b=nextPoint; ta=tb;
        }
    }
    float halo=bell(p.x*1.25)*bell((p.y-0.04)*2.65);
    return color+vec3(1.0,0.166,0.018)*(glow*1.05+heat*heat*0.48*halo);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    phase=FULL*mod(iTime,3.0)/3.0;
    heat=0.54+0.45*sin(phase);
    sag=0.127+0.031*sin(phase-0.56);
    vec3 total=vec3(0);
    float frame=floor(mod(iTime,3.0)*24.0);
    float n=hash13(vec3(fragCoord,frame))*2.0-1.0;
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=studio(uv);
    // Defocused ghost in the curved lower wall of the envelope.
    float ghostY=uv.y+0.82-0.18*uv.x*uv.x+0.08*uv.x;
    bg+=vec3(0.18,0.043,0.009)*heat*heat*bell(uv.x*1.7)
        *bell(ghostY*9.0)*(0.69+0.31*cos(uv.x*48.0+ghostY*14.0));
    for(int k=0;k<4;k++){
        vec2 sub=vec2(k%2,k/2)*0.5-0.25;
        vec2 p=mat2(0.966,-0.259,0.259,0.966)*(uv+2.0*sub/iResolution.y);
        vec3 col=exposureAt(p,bg);
        col=filmGrain(col,GRAIN,n);
        total+=tonemapAgXPunchy(col);
    }
    fragColor=vec4(linearToSrgb(total*0.25)+ditherTPDF(fragCoord,int(frame)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
