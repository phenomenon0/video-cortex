#version 300 es
// float sminCubic(float a, float b, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-129-sminCubic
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
// Heather honey
// @render time=0.35
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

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
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader-skills library: sdf3d ----
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// ---- shader-skills library: operators ----
// Smooth union with a C2 (cubic) transition, so specular highlights and normals have no visible seam. Blends where |a - b| < k, with a max bulge of k/6.
float sminCubic(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * h * k * (1.0 / 6.0);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Stephen Hill's ACES fit (RRT + ODT, sRGB primaries). Contrasty and saturated; blues drift purple when very bright. Darker than AgX at the same exposure: multiply the input by about 1.6 to compensate.
vec3 tonemapACES(vec3 c) {
    c = max(c, 0.0) * mat3(0.59719, 0.35458, 0.04823,
                           0.07600, 0.90834, 0.01566,
                           0.02840, 0.13383, 0.83777);
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    c = c * mat3(1.60475, -0.53108, -0.07367,
                 -0.10208, 1.10813, -0.00605,
                 -0.00327, -0.07276, 1.07602);
    return clamp(c, 0.0, 1.0);
}

// ---- shader ----
const float blendWidth=.26;
float phase,tilt,lift,flow;
vec3 woodSpace(vec3 p){
    p.xy-=vec2(-.18,lift);
    p.xy=mat2(cos(tilt),-sin(tilt),sin(tilt),cos(tilt))*p.xy;
    return p;
}
// Turned beech, including both neighbors at the changing radius.
float ring(vec3 q,float i){
    float x=.24*i;
    float radius=.44-.26*x*x;
    vec2 v=vec2(abs(q.x-x)-.039,length(q.yz)-radius+.052);
    return length(max(v,0.))+min(max(v.x,v.y),0.)-.052;
}
float spindle(vec3 q){
    float i=clamp(floor(q.x/.24),-3.,2.);
    float stem=sdCapsule(q,vec3(-.63,0,0),vec3(3,0,0),.135);
    float collar=length(vec2(q.x-.95,length(q.yz)-.135))-.04;
    return min(min(stem,collar),min(ring(q,i),ring(q,i+1.)));
}
vec2 axisOffset(vec3 p){
    return p.xz+vec2(.676-.023*sin(phase-2.+3.*p.y),.012*cos(phase+4.*p.y));
}
float nectar(vec3 p,vec3 q){
    float h=p.y+.71;
    // The radius pulse travels downward while the impact wave travels outward.
    vec2 v=axisOffset(p);
    float w=cos(26.18*q.x);
    float edge=q.y+.022+.025*w+.044*sin(5.*q.x+phase)+.17*q.x;
    float radial=length(vec2(max(abs(q.x)-.58,0.),length(q.yz)));
    float shell=radial-.511+.20*q.x*q.x-.006*w-.012*sin(12.*q.x+flow);
    float coat=-sminCubic(-shell,-edge,.19);
    float stream=length(v)-.063-.018*cos(flow+10.*h)-.26*h*h;
    stream=max(stream,p.y+.015);
    float film=sminCubic(coat,stream,blendWidth);
    float d=length(v);
    float pool=h-.009*sin(19.*d-flow+1.)*exp(-2.15*d);
    return sminCubic(film,pool,.32);
}
vec2 map(vec3 p){
    vec3 q=woodSpace(p);
    float a=spindle(q),b=nectar(p,q);
    return vec2(min(a,b),a<b?1.:2.);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00045,0);
    return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x));
}
float sqrH(float x){return x*x;}
vec3 orchard(vec2 uv){
    vec2 st=uv+vec2(.009*sin(phase),0);
    float sky=fbm(st*2.2+3.,4);
    vec3 c=mix(vec3(.002,.006,.008),vec3(.057,.145,.132),smoothstep(-.32,.55,sky))*(.5+.45*uv.y);
    for(int i=0;i<36;i++){
        vec3 a=hash33(vec3(i,4,9));
        float d=length(st-(a.xy-.5)*vec2(4.,2.3));
        float radius=.026+.11*a.z;
        c+=vec3(.98,.65,.23)*(.02+.14*a.z)*(1.-smoothstep(.75,1.32,d/radius))*smoothstep(-.47,.3,uv.y);
    }
    return c;
}
// Windows, flag and low amber rim reflected in the film.
vec3 studio(vec3 r){
    float x=dot(r,normalize(vec3(-.67,.55,.5)));
    float y=dot(r,normalize(vec3(.74,.15,.65)));
    float a=abs(r.y-.56-.12*r.x);
    float b=abs(r.x-.78+.12*r.y);
    vec3 c=vec3(.35,.52,.61)*smoothstep(.08,.87,r.y);
    c+=vec3(1.,.94,.81)*smoothstep(.55,.9,x)*(14.*exp(-sqrH(a/.074))+4.*exp(-sqrH((a-.14)/.025)));
    c+=vec3(1.,.78,.49)*smoothstep(.61,.87,y)*13.*exp(-sqrH(b/.052));
    c+=vec3(1.,.46,.085)*smoothstep(.05,.98,-r.z)*(.012+6.*exp(-sqrH((r.y-.37)/.18)-sqrH((r.x-.31)/.115)));
    // Slanted soft strip across the front and a low window in the pool.
    float strip=r.y+.27+.23*r.x;
    c+=vec3(1.,.84,.62)*smoothstep(.12,.72,r.z)
        *(5.4*exp(-sqrH(strip/.052))+1.55*exp(-sqrH(strip/.19)))*smoothstep(.18,.84,-r.x+.56);
    c+=vec3(1.,.61,.25)*smoothstep(.6,.97,-r.z)*
        (2.3*exp(-sqrH((r.x+.155)/.091)-sqrH((r.y-.39)/.081))+
        .54*exp(-sqrH((r.x+.12)/.31)-sqrH((r.y-.33)/.15)));
    return c;
}
float occlusion(vec3 p,vec3 n){
    float ao=1.;
    for(int j=1;j<=4;j++){
        float d=.014*float(j*j);
        ao-=.26*(1.-clamp(map(p+n*d).x/d,0.,1.));
    }
    return clamp(ao,.08,1.);
}
vec3 timber(vec3 p,vec3 n,vec3 rd){
    vec3 q=woodSpace(p);
    vec3 cells=q*vec3(3,12,12);
    float swirl=valueNoise(cells);
    float cut=length(q.yz+vec2(.16,.24))+.022*swirl+.012*sin(4.*q.x);
    float rings=fract(41.*cut);
    float fiber=valueNoise(q*vec3(8,113,113)+swirl*1.5);
    float pore=valueNoise(q*vec3(42,210,210));
    float grain=.48+.57*fiber+.24*pore+.32*swirl-.27*exp(-sqrH((rings-.75)/.136));
    vec3 albedo=mix(vec3(.24,.071,.018),vec3(.85,.46,.182),smoothstep(.42,1.55,grain));
    vec3 l=normalize(vec3(-.65,.8,.24));
    float light=max(dot(n,l),0.);
    float shadow=1.;
    for(int j=1;j<=9;j++){
        float t=.022*float(j*j);
        shadow=min(shadow,clamp(3.*spindle(woodSpace(p+n*.005+l*t))/t,0.,1.));
    }
    float ao=occlusion(p,n);
    float spec=pow(max(0.,dot(n,normalize(l-rd))),24.)*(.07+.21*pore);
    return ao*(albedo*(vec3(.235,.26,.29)*(.55+.45*n.y)+vec3(1.5,1.29,1.)*light*shadow
        +vec3(1.,.36,.053)*max(-n.y,0.)*.85)+spec*shadow);
}
vec3 qBubble(vec3 p){
    vec3 q=woodSpace(p);
    return vec3(q.xy*18.+vec2(.14*sin(phase),.26*cos(phase)),0.);
}
vec3 amber(vec3 p,vec3 n,vec3 rd){
    vec3 r=reflect(rd,n),t=refract(rd,n,.672);
    float f=.039+.961*pow(1.-clamp(-dot(rd,n),0.,1.),5.);
    float ao=.17+.83*occlusion(p,n);
    vec3 reflected=studio(r)*ao;
    // Broken reflection of the ribs, stretched by the wave normals.
    if(p.y<-.57 && r.y>0.){
        float start=.018;
        for(int j=0;j<48;j++){
            vec3 hit=p+r*start;
            float d=map(hit).x;
            if(d<.001){
                vec3 hn=normalAt(hit);
                reflected=mix(reflected,vec3(.093,.022,.002)+.20*studio(reflect(r,hn)),.91);
                break;
            }
            if(hit.z< -1. || hit.y>1.)break;
            start+=.79*d;
        }
    }
    float dist=.003;
    vec3 transmitted=vec3(.11,.035,.005);
    for(int i=0;i<44;i++){
        vec3 pos=p+t*dist,q=woodSpace(pos);
        float wood=spindle(q),air=-nectar(pos,q);
        if(wood<.0006){
            transmitted=vec3(.64,.175,.012)*(.65+.48*valueNoise(q*vec3(10,125,125)));
            break;
        }
        if(air<.0006){
            vec3 back=normalAt(pos);
            vec3 outRay=refract(t,-back,1.488);
            float beam=max(0.,dot(outRay,normalize(vec3(-.4,.31,-1))));
            transmitted=vec3(1.,.74,.32)*(.045+.62*pow(beam,5.)+2.*pow(beam,40.));
            transmitted+=studio(outRay)*.28;
            // Finite angular spread close to the critical angle.
            vec3 bounce=reflect(t,back);
            vec3 internal=vec3(.37,.127,.012)*(.36+.58*bounce.y*bounce.y)+.09*studio(bounce);
            transmitted=mix(internal,transmitted,smoothstep(.741,.88,dot(t,back)));
            break;
        }
        dist+=.72*min(wood,air);
        if(dist>1.1)break;
    }
    // Entrained air close to the surface, drifting with the coating.
    vec3 local=qBubble(p+t*.025);
    vec3 id=floor(local);
    vec3 seed=hash33(id);
    vec2 xy=fract(local.xy)-.23-.54*seed.xy;
    float rad=.045+.135*seed.z*seed.z*seed.z;
    float bubble=(1.-smoothstep(rad-.034,rad+.035,length(xy)))*smoothstep(.44,.84,seed.z)
        *smoothstep(.025,.056,dist)*smoothstep(-.61,-.44,p.y)*smoothstep(.15,.48,n.z);
    vec3 volume=transmitted*exp(-vec3(.74,3.6,16.)*dist);
    volume=mix(volume,vec3(.085,.018,.001)+vec3(.67,.22,.02)*smoothstep(.53,.91,length(xy)/rad)+vec3(1.9,1.24,.6)*exp(-6.*sqrH(length(xy/rad-vec2(-.32,.51)))),bubble*.65);
    return mix(volume,reflected,f)+vec3(.021,.002,.0001)*ao;
}
vec3 scene(vec2 uv){
    vec3 rd=normalize(vec3(uv.x*.133,uv.y*.133-.305,-1));
    vec3 p=vec3(0,2.35,7.7)+rd*5.;
    vec2 m;
    for(int i=0;i<190;i++){
        m=map(p);
        if(m.x<.0002||p.z< -3.2)break;
        p+=rd*m.x*.68;
    }
    vec3 bg=orchard(uv);
    if(m.x>.0009||p.z< -3.2)return bg;
    vec3 n=normalAt(p);
    if(DEBUG_MODE==2)return n*.5+.5;
    if(DEBUG_MODE==3)return m.y==1.?vec3(1):vec3(.5,.1,.02);
    vec3 c=m.y==1.?timber(p,n,rd):amber(p,n,rd);
    return mix(c,bg,smoothstep(.12,3.2,-p.z)*smoothstep(.54,.69,-p.y));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*mod(iTime,3.)/3.;
    tilt=.255+.028*sin(phase);
    lift=.27+.043*cos(phase);
    flow=phase*2.;
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i)-1.5,float((i*2+1-i/2)%4)-1.5)*.25;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        sum+=tonemapACES(scene(uv));
    }
    fragColor=vec4(linearToSrgb(sum*.25),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
