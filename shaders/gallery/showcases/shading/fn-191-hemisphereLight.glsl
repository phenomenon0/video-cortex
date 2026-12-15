#version 300 es
// vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-191-hemisphereLight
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

// ---- shader-skills library: shading ----
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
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
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Last rain | Physalis alkekengi
// @render time=1.2
const float turn=6.283185307;
const vec3 skyColor=vec3(.29,.77,1.47);
const vec3 groundColor=vec3(.31,.072,.019);
const vec3 sun=vec3(1.,.62,.25);
const vec3 key=vec3(-.84,.48,.25);
float phase,twist,px;
mat2 pose;
vec3 localKey;
vec3 world(vec3 n){return vec3(pose*n.xy,n.z);}

float satP(float a){return clamp(a,0.,1.);}
vec3 woods(vec2 p){
    vec2 v=p+vec2(.02*sin(phase-.8),.008*cos(phase));
    float light=exp(-dot(v+vec2(.97,-.54),v+vec2(.97,-.54))*1.7);
    float leaves=valueNoise(v*3.6)+.42*valueNoise(v*7.);
    float stems=valueNoise(vec2(v.x*5.+v.y*1.7,v.y*.84)+4.);
    vec3 c=vec3(.001,.004,.006)+vec3(.033,.113,.12)*leaves*leaves*(.12+stems)*(light*2.+.12);
    c+=vec3(.31,.23,.085)*light*light*stems;
    for(int i=0;i<56;i++){
        vec2 a=hash22(vec2(i,42));
        vec2 h=hash22(vec2(i,119));
        float r=.016+.185*h.x*h.x;
        vec2 center=(a-.5)*vec2(4.2,2.5);
        center.x+=.031*sin(phase+6.*h.x);
        float d=length((v-center)*vec2(1.+.14*abs(center.x),1.))/r;
        float blur=.13+.73*h.y;
        vec3 tint=mix(vec3(.11,.34,.35),vec3(1.,.69,.29),h.y);
        c+=tint*(.018+light*2.3)*pow(h.y,3.)*(1.-smoothstep(1.-blur,1.+blur,d))*(.74+.26*d);
    }
    return c*exp(-.4*dot(p,p));
}
// Radial fluting and a dried, hooked tip
float axisAt(float y){return -.122*pow(max(0.,-y),6.)+.017*sin(5.*y);}
float angle(vec3 p){return atan(p.x-axisAt(p.y),p.z+1e-7)+twist+.16*p.y+.037*sin(6.*p.y);}
float radiusAt(float y){
    return .63*sqrt(max(0.,1.-y*y))*(1.+.61*y)*smoothstep(-1.18,-.53,y);
}
float shell(vec3 p){
    float a=angle(p);
    return length(vec2(p.x-axisAt(p.y),p.z))-radiusAt(p.y)*(1.+.045*cos(10.*a)+.028*sin(3.*a+4.*p.y));
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.001,0.);
    return normalize(vec3(shell(p+e.xyy)-shell(p-e.xyy),shell(p+e.yxy)-shell(p-e.yxy),shell(p+e.yyx)-shell(p-e.yyx)));
}
// Periodic seed positions keep the cell wall continuous at the azimuth seam.
// Retain both sites for a transverse fibre normal.
vec3 cellsP(vec2 u,float period){
    vec2 f=fract(u),a=vec2(9.),b=a;
    for(int j=-1;j<=1;j++)
    for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j),id=floor(u)+g;
        id.x=mod(id.x,period);
        vec2 r=g+.085+.83*hash22(id)-f;
        if(dot(r,r)<dot(a,a)){b=a;a=r;}
        else if(dot(r,r)<dot(b,b))b=r;
    }
    vec2 across=normalize(a-b);
    return vec3(abs(dot(a+b,across))*.5,across);
}
vec2 chart(vec3 p){
    float a=angle(p);
    vec2 t=vec2(a*60./turn,p.y*12.+2.*asin(clamp(p.y,-1.,1.)));
    t.y+=.52*abs(sin(5.*a))+.11*sin(20.*a+9.*p.y);
    return t+.096*sin(t.yx*2.7)+.066*sin(t*5.);
}
vec3 lace(vec3 col,vec3 p,bool front){
    vec3 N=normalAt(p);
    vec2 uv=chart(p);
    float a=angle(p);
    float dry=valueNoise(p*5.3);
    float grain=valueNoise(uv*vec2(19.,3.));
    float rib=sin(5.*a)*(.12*radiusAt(p.y)+.018);
    float width=(.0067+.006*dry+.002*grain)*(.84+.16*cos(10.*a));
    vec3 cell=cellsP(uv,60.);
    float hair=.016+.051*dry*dry+.018*grain;
    float aa=min(.16,px*8./max(abs(N.z),.13))+(front?0.:.052);
    float branch=1.-smoothstep(hair-aa,hair+aa,cell.x);
    float spine=1.-smoothstep(width-.05*aa,width+.05*aa,abs(rib));
    float peel=smoothstep(.63,.91,dry+.14*grain+.09*sin(5.*a));
    vec3 small=cellsP(uv*2.4,144.);
    float tissue=peel*(.75-.63*smoothstep(.05,.29,p.z))*(.45+.52*(1.-smoothstep(.01,.13,small.x)));
    float mask=max(max(branch,spine),tissue);
    vec3 T=normalize(vec3(p.z,0.,axisAt(p.y)-p.x)+vec3(.00001,0.,0.));
    vec3 B=cross(N,T);
    vec3 across=cell.y*T+cell.z*B;
    vec3 ridge=mix(across*satP(cell.x/hair),T*sign(cos(5.*a))*clamp(rib/width,-1.,1.),spine);
    vec3 n=normalize(N+ridge*(1.35+.24*grain));
    vec3 ambient=hemisphereLight(world(n),skyColor,groundColor);
    float side=dot(N,localKey);
    float through=exp(-4.*abs(side));
    float keyTerm=max(0.,dot(n,localKey))*(.11+.89*smoothstep(-.2,.36,side));
    float scatter=(.15+.85*through)*(.28+.72*smoothstep(-.3,.55,side));
    vec3 straw=mix(vec3(.55,.185,.046),vec3(1.,.71,.35),grain*.44+.48*dry);
    float ao=smoothstep(.0,.28,length(p-vec3(0.,.32,0.))-.38);
    vec3 color=straw*(ambient*(.28+.72*ao)*1.24+sun*(4.8*keyTerm+scatter*1.28));
    color*=.65+.35*grain;
    color+=sun*pow(max(0.,dot(n,normalize(localKey+vec3(0.,0.,1.)))),32.)*2.;
    if(!front)color*=.22+.34*max(side,0.);
    return mix(col,color,mask);
}
vec3 berry(vec3 n){
    vec3 p=vec3(0.,.32,0.)+.407*n;
    float t=0.;
    for(int i=0;i<11;i++){
        float stepZ=exp2(-float(i+1));
        if(shell(p+localKey*(t+stepZ))<0.)t+=stepZ;
    }
    vec3 hit=p+t*localKey;
    // Project the husk onto the skin, widening the penumbra with separation.
    float d=cellsP(chart(hit),60.).x;
    float rib=abs(sin(5.*angle(hit)));
    float shade=(.065+.89*smoothstep(.015,.135+t*.24,d))*(.15+.85*smoothstep(.05,.26+t*.3,rib));
    vec3 pores=valueNoiseD(chart(p)*8.);
    vec3 m=normalize(n+.029*vec3(pores.yz,0.));
    vec3 fill=hemisphereLight(world(m),skyColor,groundColor);
    float ndl=dot(m,localKey);
    vec3 skin=vec3(.72,.029,.003)*(.72+.27*pores.x+.3*valueNoise(p*19.));
    vec3 c=skin*(fill*.62+sun*4.*max(ndl,0.)*shade);
    c+=vec3(.39,.016,.001)*pow(satP(.54+.52*ndl),2.);
    vec3 r=reflect(vec3(0.,0.,-1.),m);
    c+=vec3(.16,.28,.42)*smoothstep(.36,.96,world(r).y)*(.16+.84*pow(1.-n.z,3.));
    c+=sun*shade*(8.*pow(satP(dot(r,localKey)),130.)+.35*pow(satP(dot(r,localKey)),10.));
    return c;
}
// Small pendant lens. Its upper meniscus follows the hook, gravity stays vertical.
vec3 dew(vec2 v,vec3 base){
    float neck=smoothstep(0.,1.28,v.y);
    v.x-=.22*(1.-neck)*sin(phase-.68);
    v.x*=1.+1.45*neck;
    v.y*=1.-.35*neck;
    float d=dot(v,v);
    if(d>=1.)return base;
    vec3 n=vec3(v,sqrt(max(0.,1.-d)));
    vec3 r=reflect(vec3(0.,0.,-1.),n);
    vec3 t=refract(vec3(0.,0.,-1.),n,.751);
    vec3 transmitted=woods(vec2(.13,-.11)+t.xy*3.8);
    float fresnel=.021+.979*pow(1.-n.z,5.);
    vec3 env=hemisphereLight(r,vec3(1.8,2.4,2.55),vec3(.025,.01,.003));
    vec3 c=mix(transmitted,env,fresnel);
    c+=sun*(10.*pow(satP(dot(r,key)),43.)+2.6*pow(satP(dot(r,-key)),14.));
    c+=vec3(.5,.84,1.)*smoothstep(.51,.92,r.y)*.42;
    return c;
}
vec3 scene(vec2 uv){
    vec3 col=woods(uv);
    vec2 q=transpose(pose)*(uv-vec2(.68,1.04))*1.23+vec2(0.,1.32);
    vec2 tip=pose*(q-vec2(axisAt(-.998),-.993));
    if(length(tip)<.125)col=dew((tip+vec2(0.,.049))/.042,col);
    float stalk=q.x+.018-.19*sin(3.1*(q.y-.99));
    float w=.024+.064*exp(-abs(q.y-.95)*22.);
    if(q.y>.88 && abs(stalk)<w){
        float u=stalk/w;
        vec3 n=vec3(u,0.,sqrt(max(0.,1.-u*u)));
        col=vec3(.31,.17,.032)*(.5+valueNoise(vec2(20.*u,q.y*8.)))*(hemisphereLight(world(n),skyColor,groundColor)+sun*3.*max(dot(n,localKey),0.));
    }
    if(abs(q.y)>=1.||abs(q.x)>.82)return col;
    float nearZ=-2.,farZ=2.;
    for(int i=1;i<=64;i++){
        float z=.82-.025625*float(i);
        if(shell(vec3(q,z))<0.){
            nearZ=max(nearZ,z+.025625);
            farZ=z-.025625;
        }
    }
    if(nearZ<=farZ)return col;
    for(int i=0;i<8;i++){
        float dz=.025625*exp2(-float(i+1));
        if(shell(vec3(q,nearZ-dz))>0.)nearZ-=dz;
        if(shell(vec3(q,farZ+dz))>0.)farZ+=dz;
    }
    col=lace(col,vec3(q,farZ),false);
    // Narrow pedicel with a spreading calyx and longitudinal grooves
    float stemX=q.x+.019*sin(9.*(q.y-.72));
    float u=stemX/(.026+.092*exp(-24.*abs(q.y-.716))+.043*smoothstep(.83,.99,q.y));
    if(q.y>.68 && abs(u)<1.){
        vec3 n=vec3(u,0.,sqrt(max(0.,1.-u*u)));
        col=vec3(.17,.061,.009)*(.68+.2*sin(21.*u)+.12*sin(37.*u))*
            (hemisphereLight(world(n),skyColor,groundColor)+sun*max(dot(n,localKey),0.));
    }
    vec2 b=(q-vec2(0.,.32))/.407;
    if(dot(b,b)<1.)col=berry(vec3(b,sqrt(1.-dot(b,b))));
    return lace(col,vec3(q,nearZ),true);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=turn*mod(iTime,3.)/3.;
    pose=rot2(-.32+.105*sin(phase)+.017*sin(2.*phase+.4));
    twist=.23+.075*sin(phase-.88);
    localKey=vec3(transpose(pose)*key.xy,key.z);
    px=2.46/iResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<12;i++){
        vec2 uv=(2.*(fragCoord+aaOffset(i))-iResolution.xy)/iResolution.y;
        c+=tonemapAgX(scene(uv)*1.22)/12.;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
