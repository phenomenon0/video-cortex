#version 300 es
// vec3 domTwist(vec3 p, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-153-domTwist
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

// ---- shader-skills library: domain ----
// Twist around Y: rotate XZ by k * y. Divide the resulting distance by L = a/2 + sqrt(1 + a*a/4), a = k * R, where R is the shape's max distance from the Y axis. Without that, the march overshoots.
vec3 domTwist(vec3 p, float k) {
    vec2 xz = rot2(k * p.y) * p.xz;
    return vec3(xz.x, p.y, xz.y);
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
// The passementerie bench | silk under torsion
// @render time=0.32
const float pitch=3.9, tension=.83;
float phase,rate,roll;
float twistL(float r){
    float a=abs(rate)*r;
    return .5*a+sqrt(1.+.25*a*a);
}
float ring(vec2 q,vec2 b,float r){
    vec2 d=abs(q)-b+r;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-r;
}
float ply(vec3 f,float y){
    return atan(f.y,f.x+1.e-7)+y*6.7+.052*sin(9.*y+f.z)+.016*sin(21.*y+3.*f.z);
}
// Evaluate each exposed ply independently so the relief meets at a real crease.
float relief(vec3 f,float y){
    float r=length(f.xy);
    if(r>=.233 || r<=.17)return r-.205;
    float a=ply(f,y);
    float wave=.5+.5*cos(17.*a+.36*sin(5.*a+y*3.));
    float fine=.5+.5*sin(39.*a+.6*cos(6.*a-4.*y));
    return r-.205+(.005*wave*wave+.00155*fine*fine)
           *smoothstep(.17,.19,r)*(1.-smoothstep(.21,.233,r));
}
vec3 yarn(vec3 p,out float d){
    p.xz=rot2(roll)*p.xz;
    vec3 q=domTwist(p,rate);
    vec2 a=q.xz;
    vec2 b=vec2(-.5*a.x+.8660254*a.y,-.8660254*a.x-.5*a.y);
    vec2 c=-a-b;
    vec2 offset=vec2(.213,0.);
    vec3 f=vec3(a-offset,0.);
    vec3 g=vec3(b-offset,1.);
    vec3 h=vec3(c-offset,2.);
    d=relief(f,p.y);
    float dg=relief(g,p.y),dh=relief(h,p.y);
    if(dg<d){d=dg;f=g;}
    if(dh<d){d=dh;f=h;}
    return f;
}
vec2 map(vec3 p){
    float d;
    vec3 f=yarn(p,d);
    // The twist bound covers every ply (.213 + .205 < .42).
    // Additional margin for the varying cross section, then a cylinder skip.
    d/=1.74*twistL(.42);
    d=max(d,length(p.xz)-.419);
    vec2 q=vec2(length(p.xz),abs(p.y)-1.09);
    vec2 m=vec2(max(d,q.y-.06),f.z);
    float h=ring(q-vec2(.244,.22),vec2(.244,.22),.032);
    h=min(h,ring(q-vec2(.25,.058),vec2(.265,.041),.018));
    h=min(h,ring(q-vec2(.25,.36),vec2(.265,.033),.014));
    h=min(h,ring(q-vec2(.25,.134),vec2(.25,.012),.008));
    h=min(h,ring(q-vec2(.25,.29),vec2(.25,.012),.008));
    h=min(h,max(q.x-.409,.4-q.y));
    if(h<m.x)m=vec2(h,3.);
    return m;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00045,0.);
    return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,
        map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x));
}
float shade(vec3 p,vec3 l){
    float v=1.,t=.006;
    for(int i=0;i<32;i++){
        float h=map(p+l*t).x;
        v=min(v,15.*h/t);
        t+=max(.003,h);
        if(v<.01||t>1.3)break;
    }
    return smoothstep(0.,1.,v);
}
// Long softboxes, dark flags and a narrow warm window
vec3 studio(vec3 r,float blur){
    float x=r.x+.18*r.y;
    vec3 c=vec3(.028,.023,.021)+vec3(.31,.21,.13)*smoothstep(-.45,.7,-r.z);
    c+=vec3(5.,3.8,2.8)*smoothstep(.53-blur,.6+blur,x)*(1.-smoothstep(.84-blur,.92+blur,x));
    c+=vec3(.92,1.45,2.)*smoothstep(.4-blur,.78+blur,-x);
    c+=vec3(3.2)*exp(-abs(x-.17)*26./(1.+6.*blur));
    c+=vec3(.95,.59,.32)*exp(-abs(x+.24)*18.);
    return c;
}
vec3 brocade(vec2 q){
    vec2 w=rot2(-.48)*q;
    float line=w.x+.115*sin(w.y*3.+w.x*2.)+.09*sin(w.x*5.);
    float folds=pow(.5+.5*cos(9.*line),2.)+.32;
    float seam=abs(line+.99);
    float thread=exp(-55.*abs(seam-.065))+exp(-49.*seam);
    float oc=smoothstep(.08,1.04,abs(q.x-.31));
    vec3 c=vec3(.012,.043,.054)*folds*(.73+.38*valueNoise(w*12.)+.13*valueNoise(w*33.));
    return (c+thread*vec3(.18,.095,.035))*(.065+.93*oc);
}
vec3 metal(vec3 p,vec3 n,vec3 rd,float ao){
    float y=abs(p.y)-1.09;
    // Rigid chucks follow the field at the two mouths.
    float angle=atan(p.z,p.x)+rate*sign(p.y)*1.09+roll;
    vec2 u=vec2(sin(angle)*1.35+.4*cos(angle),y);
    float turn=valueNoise(u*vec2(4.,390.));
    float tarnish=valueNoise(u*vec2(6.,12.))*.55+.45*valueNoise(u*vec2(31.,68.));
    float bruise=valueNoise(u*vec2(84.,164.));
    vec3 tint=vec3(.92,.51,.19);
    float blur=.026+.085*tarnish;
    float dark=1.;
    if(y>.44){tint=vec3(.075,.115,.145);blur=.16;}
    // Narrow diagonal knurl between the rolled edges.
    if(y>.098 && y<.122){
        float tooth=sin(104.*angle+108.*y);
        n=normalize(n+.32*tooth*vec3(-p.z,sign(p.y)*.25,p.x));
        dark=.71+.22*tooth;
    }
    if(y>.143&&y<.281){
        vec2 g=vec2(fract(angle*4.456338)-.5,(y-.212)*7.3);
        float diamond=abs(g.x)+abs(g.y);
        float wire=1.-smoothstep(.027,.075,abs(diamond-.49));
        wire=max(wire,1.-smoothstep(.086,.127,length(g)));
        tint=mix(vec3(.008,.085,.081),tint,wire);
        dark=.64+.36*wire;
        n=normalize(n+.19*sign(diamond-.49)*wire*vec3(-p.z*sign(g.x),sign(p.y*g.y),p.x*sign(g.x)));
    }
    n=normalize(n+vec3(.044*(bruise-.5),.098*(turn-.5),0.));
    vec3 r=reflect(rd,n);
    float fres=pow(1.-clamp(dot(n,-rd),0.,1.),4.);
    vec3 c=studio(r,blur)*mix(tint,vec3(.92),fres);
    return c*ao*dark*(.71+.37*turn+.19*bruise)*(1.-.46*smoothstep(.62,.89,tarnish));
}
vec3 scene(vec2 uv){
    vec3 p=vec3(rot2(1.262)*uv,1.);
    vec3 rd=vec3(0.,0.,-1.);
    p.yz=rot2(.106)*p.yz;
    rd.yz=rot2(.106)*rd.yz;
    vec2 m;
    for(int i=0;i<220;i++){
        m=map(p);
        if(m.x<.00013||p.z<-.6)break;
        p+=rd*m.x;
    }
    if(m.x>.00026)return brocade(p.xy+rd.xy*(-.56-p.z)/rd.z);
    vec3 n=normalAt(p);
    vec3 l=normalize(vec3(-.86,-.38,.49));
    float sh=shade(p+n*.003,l);
    float ao=clamp(map(p+n*.085).x/.085*mix(1.74*twistL(.42),1.,step(2.5,m.y)),.035,1.);
    if(m.y>2.5)return metal(p,n,rd,ao)*(.66+.34*sh);
    float unusedDistance;
    vec3 f=yarn(p,unusedDistance);
    float a=ply(f,p.y);
    vec2 st=vec2(cos(a),sin(a));
    float fiber=valueNoise(vec3(73.*st,p.y*10.));
    float slub=valueNoise(vec3(st*13.,p.y*4.));
    vec3 dye=f.z<.5?vec3(.64,.019,.007):f.z<1.5?vec3(.91,.51,.19):vec3(.38,.004,.019);
    // Tangent along a filament at constant ply phase
    vec2 v=rot2(2.0943951*f.z-rate*p.y-roll)*f.xy;
    vec3 t=normalize(vec3(rate*p.z+6.7*v.y,1.,-rate*p.x-6.7*v.x));
    vec3 h=normalize(l-rd);
    n=normalize(n+.69*(fiber-.5)*cross(t,n));
    float nl=max(dot(n,l),0.);
    float spec=pow(max(dot(n,h),0.),8.)*exp(-8.*dot(t,h)*dot(t,h));
    float filament=valueNoise(vec3(st*42.,p.y*3.));
    float sheen=pow(1.-clamp(dot(n,-rd),0.,1.),2.);
    vec3 c=dye*(.42+.73*fiber+.32*slub+.39*filament)*(.09+sh*(2.1*nl+.4*spec)+.31*max(n.x,0.));
    c+=mix(dye,vec3(1.),.38)*(.05+.94*fiber)*((1.38*spec+.56*sheen)*sh+.27*sheen);
    return ao*c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    rate=pitch+tension*sin(phase+.43);
    roll=.19*sin(phase-.32);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(1.5707963*float(i))*vec2(.125,.375);
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=.25*tonemapAgX(scene(uv)*1.63*exp(-.22*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
