#version 300 es
// float interleavedGradientNoise(vec2 pixel, int frame) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-062-interleavedGradientNoise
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
// Votive • sandalwood, ash and scattered light
// @render time=0.45
#define SLICES 192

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
// Interleaved gradient noise: cheap per-pixel noise whose 3x3 neighborhoods are nearly stratified. Not a hash. pixel must be integer pixel coordinates (floor(fragCoord)). The frame overload animates it for accumulation and TAA.
float interleavedGradientNoise(vec2 pixel) {
    return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}
float interleavedGradientNoise(vec2 pixel, int frame) {
    return interleavedGradientNoise(pixel + 5.588238 * float(frame % 64));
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
const float R = .147;
const float WIND = .78;
const float HEAT = .91;
float bell(float x){return exp(-x*x);}
mat2 turn(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec3 shrine(vec2 p,float a){
    vec3 c=vec3(.009,.028,.041)*(.08+bell(length(p-vec2(.57,.72))*.97));
    c*=.24+.86*valueNoise(p*vec2(4.,1.1))+.19*valueNoise(p*vec2(12.,2.));
    for(int i=0;i<17;i++){
        vec2 h=hash22(vec2(i,73));
        vec2 b=vec2((i<7?-1.49:1.47)+.82*(h.x-.5),.83-1.84*h.y+.3*(h.x-.5));
        vec2 q=p-b;
        q.x*=1.+.17*b.x*b.x;
        float r=length(q)/(.045+.125*hash12(h*16.));
        float light=.75+.12*sin(a*2.+h.x*26.)+.08*sin(a*3.+h.y*14.);
        c+=vec3(1.,.34,.062)*light*pow(h.x,3.)*
           (.13*exp(-r)+(.41+.17*bell((r-.88)*9.))*(1.-smoothstep(.69,1.14,r)));
    }
    return c;
}
// Positive z faces the lens. A tilted axis exposes the broken end.
vec3 localPoint(vec3 p){
    p.xz=turn(-.35)*p.xz;
    return p;
}
float burn(vec3 p){
    return p.x+.43+.074*valueNoise(p*9.)+.026*valueNoise(p*38.)+.19*p.y;
}
float crust(vec3 p){
    float f=smoothstep(-.10,.04,p.x+.47);
    float lump=valueNoise(p*19.)-.5;
    float chip=valueNoise(p*62.)-.5;
    float r=length(p.yz)-R-(.007+.039*f)*lump-(.004+.015*f)*chip;
    r+=.017*bell((p.x+.45+.056*lump)/.068);
    float cap=p.x-.066*lump-.019*chip+.013;
    // Shallow spalls around the sintered shell.
    r+=f*.007*bell(3.8*sin(77.*p.x+1.6*lump+.57*chip));
    return min(max(r,cap),0.)+length(max(vec2(r,cap),0.))-.005;
}
float rift(vec2 uv){
    vec2 id=floor(uv),v=fract(uv);
    float d=5.,e=5.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 o=vec2(i,j);
        vec2 delta=o+.08+.84*hash22(id+o)-v;
        float s=dot(delta,delta);
        e=min(e,max(d,s));d=min(d,s);
    }
    return sqrt(e)-sqrt(d);
}
vec3 incense(vec2 u,vec3 bg,float a){
    if(abs(u.y)>.187||u.x>.15)return bg;
    float z=.225+.365*u.x;
    vec3 p;
    for(int j=0;j<92;j++){
        p=localPoint(vec3(u,z));
        float d=crust(p);
        if(d<.00055)break;
        z-=.42*d;
        if(z<-.21+.365*u.x)return bg;
    }
    if(crust(p)>.001)return bg;
    vec2 e=vec2(.0024,0.);
    vec3 n=normalize(vec3(crust(p+e.xyy)-crust(p-e.xyy),
        crust(p+e.yxy)-crust(p-e.yxy),crust(p+e.yyx)-crust(p-e.yyx))+vec3(1e-7));
    vec3 l=normalize(vec3(.35,.91,-.23));
    float vis=1.,ao=0.;
    for(int i=1;i<=6;i++){
        float s=float(i)*.006;
        vis=min(vis,clamp(2.5*crust(p+s*l)/s,0.,1.));
        ao+=clamp(crust(p+s*n)/s,0.,1.)/6.;
    }
    float b=burn(p);
    float ash=smoothstep(.003,.084,b);
    float grit=valueNoise(198.*p);
    float flake=valueNoise(p*52.);
    vec2 uv=vec2(p.x-.56*p.z,p.y+.22*p.z);
    float seam=rift(uv*vec2(23.,15.)+.39*flake+.10*grit);
    float plate=smoothstep(.012,.119,seam);
    float grain=valueNoise(p*vec3(66.,230.,204.));
    vec3 bark=vec3(.16,.061,.024)*(.28+1.31*grain*grain)*(.58+.75*valueNoise(p*vec3(10.,125.,125.)));
    vec3 dust=vec3(.64,.62,.58)*(.1+1.36*flake*flake)*(.23+.77*plate);
    vec3 albedo=mix(bark,dust,ash)*(.34+grit)*smoothstep(.018,.111,abs(b));
    vec3 light=vec3(1.4,1.68,2.)*vis*max(dot(l,n),0.)
        +vec3(.19,.22,.27)*(.55+.45*n.y)+vec3(.64,.22,.048)*max(dot(n,vec3(-.8,-.58,0.)),0.);
    float pulse=.76+.18*sin(a+.9)+.06*sin(3.*a+8.*p.y);
    float temp=HEAT*pulse*(.46*bell(b/.097)+bell(b/.042)*(.5+grit)+
        1.27*(1.-plate)*bell((b-.05)/.145))*(.36+.98*flake);
    vec3 emission=vec3(3.8*temp*temp,.41*pow(temp,4.),.035*pow(temp,5.));
    return albedo*light*ao+emission;
}
// Inverse swirl across a rising sheet. The phase delay increases with altitude.
vec3 perfume(vec2 p,vec3 c,float a,float jitter){
    float h=p.y;
    if(h<0.)return c;
    float w=.054+.27*h;
    float phase=5.8*h-a;
    float x=p.x-WIND*h*(.99+.28*sin(phase)+.065*sin(phase*2.+.6));
    if(abs(x)>3.4*w)return c;
    float tau=0.;
    for(int j=0;j<SLICES;j++){
        float z=4.*((float(j)+jitter)/float(SLICES)-.5);
        vec2 q=vec2(x/w,z);
        float s=smoothstep(0.,.72,h);
        q.x+=.46*sin(z*2.1+phase)+.15*sin(z*3.7+phase*2.);
        vec2 v=q-vec2(.48*cos(phase),.34);
        q+=turn((3.9+1.3*sin(phase))*s*exp(-1.55*dot(v,v)))*v-v;
        q.x+=s*(.19*sin(5.*q.y+phase*2.)+.09*sin(8.*q.y+phase*3.));
        float veil=q.x+.53+.25*sin(2.5*q.y+phase);
        float d=.14*bell(12.*veil)*s+bell(9.*q.x)+.4*bell(16.*(q.x-.21))+.16*bell(q.x*2.7);
        tau+=d*bell(1.32*q.y);
    }
    tau*=3.9*smoothstep(0.,.113,h)/(float(SLICES)*(.66+h));
    vec3 scatter=mix(vec3(1.,.43,.16),vec3(.58,.81,1.),smoothstep(.0,.32,h));
    return mix(c,scatter,1.-exp(-tau));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=fract(iTime/3.);
    float a=6.2831853*t;
    // One stratified offset per ray, all 64 phases in one cycle.
    int frame=int(floor(64.*t));
    float jitter=interleavedGradientNoise(floor(fragCoord),frame);
    vec2 q=p-vec2(.17,-.29);
    vec2 u=turn(-.49)*q/1.24;
    vec3 bg=shrine(p,a);
    // The back lip emits smoke. Trace the opaque foreground over its root.
    vec2 fire=u+vec2(.437,0.);
    bg=perfume(1.24*turn(.49)*(fire-vec2(-.057,.075)),bg,a,jitter);
    vec3 c=bg;
    if(abs(u.y)<.205 && u.x<.16){
        // A finite pixel footprint plus defocus along the receding stem.
        float radius=1.14/iResolution.y+.011*smoothstep(.24,1.45,-u.x-.4);
        c=vec3(0.);
        for(int k=0;k<16;k++){
            float angle=2.399963*float(k);
            vec2 offset=vec2(cos(angle),sin(angle))*sqrt((float(k)+.5)/16.);
            c+=incense(u+radius*offset,bg,a)/16.;
        }
    }
    c+=vec3(.21,.028,.002)*(.85+.15*sin(a+.9))*exp(-6.7*length(fire*vec2(1.6,1.)));
    fragColor=vec4(linearToSrgb(tonemapAgX(c*1.65)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
