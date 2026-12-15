#version 300 es
// float shEvalL2(vec3 d, vec4 c0, vec4 c1, float c2) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-198-shEvalL2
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

// ---- shader-skills library: transfer ----
// Real orthonormal Spherical Harmonics basis for bands L=0 and L=1 (4 coefficients).
vec4 shBasisL1(vec3 d) {
    return vec4(0.28209479, 0.48860251 * d.y, 0.48860251 * d.z, 0.48860251 * d.x);
}
// Real orthonormal Spherical Harmonics basis through order 2 (L=0..2, 9 coefficients packed as b0, b1, b2).
void shBasisL2(vec3 d, out vec4 b0, out vec4 b1, out float b2) {
    b0 = shBasisL1(d);
    b1 = vec4(
        1.09254843 * d.x * d.y,
        1.09254843 * d.y * d.z,
        0.31539157 * (3.0 * d.z * d.z - 1.0),
        1.09254843 * d.x * d.z
    );
    b2 = 0.54627422 * (d.x * d.x - d.y * d.y);
}
// Evaluate a scalar order-2 real Spherical Harmonics signal at unit direction d.
float shEvalL2(vec3 d, vec4 c0, vec4 c1, float c2) {
    vec4 b0, b1;
    float b2;
    shBasisL2(d, b0, b1, b2);
    return dot(c0, b0) + dot(c1, b1) + c2 * b2;
}
// Analytic order-2 SH projection of an unoccluded clamped cosine lobe max(dot(n, w), 0) (artist units). Useful as an analytic diffuse reference and for validating SH reconstruction accuracy.
void shProjectLambertL2(vec3 n, out vec4 c0, out vec4 c1, out float c2) {
    vec4 b0, b1;
    float b2;
    shBasisL2(n, b0, b1, b2);
    // Zonal harmonic weights for max(cos(theta), 0): A0 = pi, A1 = 2*pi/3, A2 = pi/4.
    c0 = vec4(3.14159265 * b0.x, 2.09439510 * b0.yzw);
    c1 = 0.78539816 * b1;
    c2 = 0.78539816 * b2;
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
// Lantern walk • single pass
// @render time=0.15
const float LOOP=6.2831853;
const float SWING=.075;
const float KEY=2.5;
float bell(float x){return exp(-x*x);}
float coat(float x,float w){return 1.-smoothstep(-w,w,x);}
vec2 tilt(vec2 p,float a){return mat2(cos(a),sin(a),-sin(a),cos(a))*p;}

vec3 alley(vec2 p,float t){
    vec3 c=mix(vec3(.001,.004,.009),vec3(.014,.094,.16),smoothstep(-.5,1.2,p.y));
    float street=abs(p.x-.65);
    float roof=p.y-.96*street+.14;
    c*=.09+.91*smoothstep(-.08,.08,roof);
    c+=vec3(.012,.041,.056)*bell((roof+.06)*14.);
    // Distant eaves, window slats and two sagging cables
    c+=vec3(.11,.032,.009)*bell(7.*(roof+.49))*(.54+.36*cos(38.*p.x));
    c*=1.-.6*bell(37.*(p.y-.45-.17*p.x*p.x));
    c*=1.-.45*bell(25.*(p.y-.31-.21*p.x*p.x));
    for(int j=0;j<10;j++){
        float i=float(j);
        float s=1./(1.+.36*floor(i*.5));
        float side=mod(i,2.)*2.-1.;
        vec2 q=(p-vec2(.65,-.27))/s-vec2(side*2.16,1.08+.04*sin(t+i));
        q=tilt(q,.08*sin(t+i));
        float r=length(q*vec2(1.25,1.));
        float a=coat(r-.49,.13/s);
        c=mix(c,vec3(.18,.009,.001)+vec3(2.4,.29,.018)*bell(3.4*r),a);
        c+=vec3(.14,.013,.001)*bell(r*1.6);
    }
    for(int i=0;i<54;i++){
        vec2 h=hash22(vec2(i,17));
        float x=h.x*4.-2.;
        vec2 q=p-vec2(x,-.33+(h.y-.58)*(.54+abs(x-.55)*.48));
        float size=.016+.074*hash12(vec2(3,i));
        float r=length(q)/size;
        vec3 hue=mix(vec3(.075,.53,.76),vec3(1.,.47,.16),step(.44,h.y));
        c+=hue*(.09+.63*h.x)*(.15*bell(.66*r)+.69*coat(r-.9,.21));
    }
    return .49*c;
}
// A brushed bamboo spray in unwrapped paper coordinates
float leaf(vec2 p,vec2 v){
    float u=clamp(dot(p,v)/dot(v,v),0.,1.);
    float w=u*(1.-u);
    return length(p-u*v-.68*w*vec2(-v.y,v.x))-.41*w*length(v);
}
float bamboo(vec2 p){
    float h=p.y+.74;
    float x=p.x+.68-.34*h-.08*h*h;
    float d=abs(x)-.033+.016*h-.009*bell(sin(10.*h)*7.);
    for(int i=0;i<5;i++){
        float k=float(i);
        float a=.31416*(k+1.);
        float side=1.-2.*mod(k,2.);
        vec2 q=vec2((x+(h-a)*(.34+.16*a))*side,h-a);
        float len=.48+.105*cos(4.*k);
        float u=clamp(q.x/len,0.,1.);
        float slope=.38+.23*sin(4.7*k+.6);
        float rise=len*u*(slope-.24*u);
        d=min(d,length(q-vec2(len*u,rise))-.011+.007*u);
        for(int j=0;j<6;j++){
            float f=float(j)*.137+.315;
            vec2 b=q-len*vec2(f,f*(slope-.24*f));
            float dy=mod(float(j),2.)*2.-1.;
            vec2 v=vec2(.048+.155*f,dy*(.15+.069*cos(k*7.+f*20.))-.085*f);
            float jitter=hash12(vec2(k,j));
            v=tilt(v,.68*(jitter-.5))*(.71+.59*hash12(vec2(j,k+9.)));
            d=min(d,leaf(b,v));
        }
    }
    return d;
}
vec3 lacquer(vec2 p,float u,float v){
    float grain=valueNoise(p*vec2(30.,310.));
    float rim=bell((abs(v-.04)-.033)*410.);
    float spec=.05+.85*bell((u+.62)*9.)+.29*bell((u-.37)*6.)+bell((abs(u)-.93)*26.);
    vec3 c=vec3(.007,.004,.003)+vec3(.07,.11,.14)*spec*(.4+.6*grain);
    c+=vec3(1.,.28,.046)*bell((v-.002)*135.)*(.91-.8*u*u);
    c+=vec3(1.,.47,.13)*rim*(.09+spec*1.7)*(.5+grain);
    return c;
}
vec3 shade(vec2 p,float t,vec3 bg){
    float u=p.x/.385;
    float edge=sqrt(max(0.,1.-u*u));
    float y=p.y-.041*edge;
    float v=abs(y)-.68;
    if(abs(u)<1. && v>=0. && v<.08)return lacquer(p,u,v);
    if(y>.74 || y<-.68){
        if(y<-.76 && y>-.76-.082*edge && abs(u)<1.){
            float r=length(vec2(u,(p.y+.76)/.041));
            float ring=bell((r-.84)*39.);
            return vec3(.63,.16,.029)*(.025+.36*ring+.44*bell(2.3*r))
                 +vec3(.06,.026,.01)*bell((r-.97)*56.);
        }
        float cord=abs(p.x)-.013;
        if(y<0.){
            float dx=p.x+.024*sin(5.*(y+.76))*sin(t-.7);
            cord=abs(dx)-.015;
            vec2 knot=vec2(dx,p.y+.85)/vec2(.044,.049);
            if(length(knot)<1.){
                float nz=sqrt(max(0.,1.-dot(knot,knot)));
                return vec3(.55,.034,.005)*(.04+.7*nz*(.75+.53*knot.y))
                     +vec3(.86,.48,.18)*bell(5.*length(knot-vec2(-.41,.48)));
            }
            if(abs(p.y+.901)<.009 && abs(dx)<.026)
                return vec3(.83,.32,.06)*(.21+bell((dx+.013)*158.));
        }
        return mix(bg,vec3(.095,.026,.009)*(.65+.32*sin(260.*p.y+p.x*88.)),coat(cord,.002));
    }
    float w=sqrt(max(.01,1.-1.47*p.y*p.y));
    float x0=clamp(p.x/(.66*w),-1.,1.);
    float z0=sqrt(max(0.,1.-x0*x0));
    float h=p.y-.071*w*z0;
    float phase=LOOP*(17.*h+.025*sin(13.*p.x+7.*h)+.012*sin(49.*h-8.*p.x));
    float radius=.66*w+.003*cos(phase);
    if(abs(p.x)>radius)return bg;
    float x=clamp(p.x/radius,-1.,1.);
    float phi=asin(x);
    float z=sqrt(max(0.,1.-x*x));
    vec2 uv=vec2(.65*phi+.08,h);
    float pulp=valueNoise(uv*31.)-.5;
    float fiber=valueNoise(uv*vec2(87.,329.)+pulp)-.5;
    float grain=valueNoise(uv*242.)-.5;
    float fleck=valueNoise(uv*vec2(230.,49.)+pulp)-.5;
    float density=.25*pulp+.41*fiber+.32*grain+.23*fleck;
    float seam=bell(11.*sin(phi*5.+.83+.07*pulp));
    float rib=bell(4.3*sin(.5*phase));
    float fold=.19*sin(phase)+.07*sin(phase*2.);
    vec3 n=normalize(vec3(x,.97*p.y/w+fold,z)+.06*vec3(fleck,fiber,pulp));
    vec3 d=normalize(vec3(.91*cos(t),.61*sin(t),.62));
    vec4 c0,c1; float c2;
    // Analytic per-point coefficients, fixed in the frame of the paper.
    shProjectLambertL2(n,c0,c1,c2);
    float tr=shEvalL2(d,c0,c1,c2);
    float light=(.14+KEY*max(tr,0.))*(.15+.85*w*z);
    float ink=bamboo(uv+.006*vec2(grain,fiber));
    float sun=length(uv-vec2(.25,.13))-.286+.005*density;
    vec3 dye=mix(vec3(1.,.395,.098),vec3(.66,.013,.002),coat(sun,.003));
    dye=mix(dye,vec3(.009,.004,.003)*(1.+1.7*abs(density)),coat(ink,.003));
    float ao=1.-.83*bell((abs(y)-.68)*21.);
    vec3 c=dye*light*(1.-.61*rib)*(1.-.31*seam)*exp(density)*ao;
    c+=vec3(.014,.044,.06)*pow(max(0.,-x),5.)*(1.+density);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=LOOP*fract(iTime/3.);
    vec3 bg=alley(p,t);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=tilt(vec2(float(i%2),float(i/2))-.5,.46);
        vec2 q=tilt(p+offset/iResolution.y+vec2(.42,-1.14),SWING*sin(t)-.04)+vec2(0.,1.11);
        vec3 c=shade(q,t,bg)+vec3(.046,.009,.001)*bell(length(q)*1.44);
        col+=.25*tonemapAgX(c*max(.2,1.31-.19*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(col),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
