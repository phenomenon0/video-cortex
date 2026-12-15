#version 300 es
// void shBasisL2(vec3 d, out vec4 b0, out vec4 b1, out float b2) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-196-shBasisL2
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
// Low tide • Pecten
// @render time=2.65
#define DEBUG_MODE 0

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
const float cycle=6.2831853;
float probe(vec3 n,vec3 l){
    vec4 a,b,c,d;
    float e,f;
    shBasisL2(l,a,b,e);
    shBasisL2(n,c,d,f);
    return max(0.0,3.14159265*(a.x*c.x+2.0*dot(a.yzw,c.yzw)/3.0+0.25*(dot(b,d)+e*f)));
}
// Local coordinates start at the hinge. The fan grows in the +Y direction.
vec4 valve(vec2 p){
    float r=length(p);
    float a=atan(p.x,max(p.y,0.0001));
    float phase=a*49.0+0.48*sin(14.0*a)+0.32*sin(7.0*a+3.0*r);
    float rib=0.5+0.5*cos(phase);
    float u=length((p-vec2(0,0.644))*vec2(0.92,1.0));
    float edge=0.772-u+0.037*(rib-0.5)+0.003*sin(123.0*r+a);
    float side=p.y-0.77*abs(p.x)+0.016*sin(7.0*p.x);
    edge=min(edge,side);
    // Flared auricles and rounded hinge lip
    float wing=min(0.37-abs(p.x)-0.38*p.y+0.025*sin(8.0*p.x),
                   min(p.y+0.009,0.255-0.28*abs(p.x)-p.y));
    wing=min(wing,.335-abs(p.x)+.64*p.y);
    wing+=.006*sin(59.0*p.x+22.0*p.y)+.003*sin(122.0*p.y);
    edge=max(edge,wing);
    float mask=smoothstep(0.04,0.38,r)*smoothstep(-0.03,0.16,side);
    float h=0.37*sqrt(max(0.0,1.0-u*u/0.63))*smoothstep(-0.16,0.45,side);
    h+=0.071*mask*mix(rib, smoothstep(0.08,0.8,rib),0.33)*min(r,1.0);
    h=mix(.046+.006*sin(100.0*p.y+11.0*p.x),h,smoothstep(-.14,.15,side));
    h+=0.043*exp(-1400.0*(p.y-0.039)*(p.y-0.039));
    h*=0.55+0.45*smoothstep(0.0,0.048,edge);
    return vec4(edge,h,r,rib);
}
// Mantle growth layers carry both mineral colour and surface relief.
vec4 mineral(vec2 p){
    vec4 s=valve(p);
    float a=atan(p.x,max(p.y,0.001));
    float g=s.z-0.015*s.w*s.z+0.19*a*a*s.z;
    float grain=valueNoise(p*128.0);
    float fault=valueNoise(vec2(a*43.0,g*19.0));
    g+=0.009*fault+0.003*grain;
    float seam=sin(124.0*g+3.0*sin(11.0*g)+0.8*sin(39.0*g));
    float flake=pow(0.5+0.5*seam,5.0);
    float stria=valueNoise(vec2(166.0*a,14.0*g));
    float layer=valueNoise(vec2(g*105.0,3.0*a));
    float blush=valueNoise(vec2(a*12.0,7.0*g))+0.27*valueNoise(vec2(48.0*a,g*14.0))+0.24*sin(17.0*g+sin(3.0*a));
    float dye=blush+0.17*stria+0.13*layer+0.09*grain;
    vec3 rust=mix(vec3(.22,.019,.017),vec3(.92,.21,.054),clamp(.22+0.43*s.w+0.32*sin(8.0*g)+0.19*fault,0.0,1.0));
    vec3 ivory=mix(vec3(.89,.46,.24),vec3(1.0,.91,.74),fault);
    vec3 c=mix(rust,ivory,smoothstep(.91,1.14,dye));
    c=mix(c,ivory,0.61*(1.0-smoothstep(.0,.028,s.x))+.29*(1.0-smoothstep(.0,.3,s.z)));
    c=mix(c,vec3(.34,.085,.035)*(.68+grain*.61),.84*(1.0-smoothstep(.02,.115,p.y)));
    float fade=smoothstep(.12,.5,s.z);
    c*=.63+.29*grain+.24*layer+.16*flake;
    return vec4(c,s.y+fade*(.0022*flake+.0016*stria+.0015*layer)+.0012*grain);
}
// Broken beach aggregate. Each grain occupies a bounded cell with a
// displaced centre, a mineral class, a fracture plane and a lee shadow.
void gravel(vec2 localPoint, vec2 p, float freq, float density, float clearance, vec3 L,
            inout vec3 n,inout vec3 albedo,inout float ao,inout float shine){
    vec2 u=freq*p;
    vec2 id=floor(u);
    vec2 seed=hash22(id);
    if(seed.x>density)return;
    vec2 rnd=hash22(id+91.0);
    float radius=.084+.186*rnd.x*rnd.x;
    if(clearance*freq<2.1 && valve((id+.5-(seed.yx-.5)*(.76-2.0*radius))/freq-(p-localPoint)).x> -1.52*radius/freq)return;
    vec2 q=(fract(u)-.5+(seed.yx-.5)*(.76-2.0*radius))/radius;
    float a=rnd.y*cycle;
    vec2 axis=vec2(cos(a),sin(a));
    vec2 across=vec2(-axis.y,axis.x);
    float aspect=1.1+seed.y;
    vec2 v=vec2(dot(q,axis),dot(q,across)*aspect);
    float r=length(v)+.08*sin(4.0*v.x+2.0*v.y)*sin(3.0*v.y);
    float cover=1.0-smoothstep(.7,1.48,length(q+.31*L.xy));
    ao*=1.0-.78*cover;
    if(r<1.0){
        float grain=valueNoise(p*117.0);
        float k=hash12(id+24.0);
        vec3 stone=mix(vec3(.016,.036,.041),vec3(.15,.093,.058),k);
        if(k>.73)stone=mix(vec3(.32,.19,.081),vec3(.83,.72,.54),seed.y);
        float vein=abs(v.y+(rnd.x-.5)*1.65*v.x+grain*.33-seed.y+.27);
        albedo=stone*(.55+.77*grain)+.12*smoothstep(.53,.88,rnd.y)*(1.0-smoothstep(.0,.13,vein));
        n=normalize(vec3(axis*v.x+across*v.y*aspect+.26*(hash22(id+42.0)-.5),1.32*sqrt(1.02-r*r)));
        ao=.91-.35*r*r;
        shine=.32;
    }
}
// Refracted surface light, warped by two crossing wave trains
float pool(vec2 p,float t){
    vec2 w=p*3.6;
    w+=0.68*sin(w.yx*1.2+vec2(t,-t))+0.25*sin(w.yx*2.7-t);
    float v=sin(w.x+.8*cos(t))+sin(w.y+.7*sin(t))+.52*sin(w.x+w.y+t);
    return .43+.58*smoothstep(-1.1,0.55,v)+1.75*exp(-13.0*v*v);
}
vec3 render(vec2 uv,float t){
    vec2 p=mat2(.806,-.592,.592,.806)*(uv+vec2(.11,-.015))+vec2(0.0,.79);
    vec4 s=valve(p);
    vec3 L=normalize(vec3(-.82+.64*sin(t),.54+.59*cos(t),.72));
    vec3 V=vec3(0,0,1);
    vec3 n,albedo;
    float ao=1.0,shine=0.0,vis=1.0,h=0.0;
    if(s.x>0.0){
        vec2 e=vec2(0.002,0.0);
        n=normalize(vec3(mineral(p-e).w-mineral(p+e).w,mineral(p-e.yx).w-mineral(p+e.yx).w,0.004));
        albedo=mineral(p).rgb;
        ao=.66+.34*s.w;
        shine=.42;
        h=s.y;
    }else{
        vec3 sand=valueNoiseD(p*196.0);
        float drift=valueNoise(p*4.7);
        vec3 grit=valueNoiseD(p*77.0);
        n=normalize(vec3(sand.yz*.22+grit.yz*.25,1.0));
        albedo=mix(vec3(.005,.013,.019),vec3(.049,.081,.085),drift*drift);
        albedo*=.26+1.18*sand.x+.56*grit.x;
        ao=.12+.88*smoothstep(0.0,.15,-s.x);
        shine=.065;
        gravel(p,p+5.0,20.0,.26,-s.x,L,n,albedo,ao,shine);
        gravel(p,p-3.0,6.5,.25,-s.x,L,n,albedo,ao,shine);
        gravel(p,p+1.28,2.4,.31,-s.x,L,n,albedo,ao,shine);
    }
    // Height-field horizon and widening penumbra
    for(int i=1;i<=23;i++){
        float d=.008*float(i)+.0011*float(i*i);
        vec4 q=valve(p+L.xy*d);
        float spread=.006+.22*d;
        float blocker=min(q.x,q.y-h-d*L.z);
        vis=min(vis,1.0-smoothstep(-spread,spread,blocker));
    }
    float flux=pool(p+L.xy*(.57-h)/L.z,t);
    vec3 key=vec3(2.45,2.13,1.65)*probe(n,L)*flux*vis;
    vec3 fill=vec3(.18,.55,.78)*probe(n,normalize(vec3(1,-.7,.7)));
    vec3 light=key+fill+vec3(.048,.082,.095);
    float nh=max(dot(n,normalize(L+V)),0.0);
    vec3 col=ao*(light*albedo+vis*flux*shine*(pow(nh,85.0)+.22*pow(nh,16.0)));
    col+=ao*vec3(.084,.21,.27)*pow(1.0-n.z,3.0);
    if(DEBUG_MODE==2)return 0.5+0.5*n;
    if(DEBUG_MODE==6)return light*0.4;
    return tonemapAgX(col*1.18*exp(-.37*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        sum+=render(uv,cycle*fract(iTime/3.0));
    }
    fragColor=vec4(linearToSrgb(sum*.25),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
