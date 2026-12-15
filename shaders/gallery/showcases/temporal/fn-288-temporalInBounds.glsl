#version 300 es
// bool temporalInBounds(vec2 texUv) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-288-temporalInBounds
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
// Last light • Atlantic headland
// @render time=0.12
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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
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

// ---- shader-skills library: temporal ----
// True when normalized texture UV lies inside the [0, 1]^2 viewport.
bool temporalInBounds(vec2 texUv) {
    return texUv.x >= 0.0 && texUv.x <= 1.0 && texUv.y >= 0.0 && texUv.y <= 1.0;
}

// ---- shader ----
const float cycle = 6.283185307;
const float pan = 0.076;
const vec2 lamp = vec2(-0.247,0.257);
const float sea = -0.212;
float px;
float mask(float d){return 1.0-smoothstep(-px,px,d);}
float box2(vec2 p, vec2 b){vec2 a=abs(p)-b;return max(a.x,a.y);}
float sq(float x){return x*x;}
vec2 cam(float t){return pan*vec2(sin(t),0.11*cos(t));}
float clouds(vec2 p,float t){
    vec2 q=p*vec2(2.8,8.0)+vec2(3.1,5.2);
    q+=0.09*vec2(sin(t+q.y*.2),.23*cos(t+q.x*.5));
    return fbm(q+0.53*fbm(q*.8,4),6);
}
vec3 sky(vec2 p,float t){
    float h=max(p.y-sea,0.0);
    float v=clouds(p,t);
    float g=exp(-6.*h-2.8*sq(p.x-.44));
    float edge=h-.118-.16*v+.12*sq(p.x-.4);
    vec3 dusk=mix(vec3(.037,.084,.13),vec3(5.5,1.38,.26),g);
    float billow=fbm(p*vec2(4.,11.)+v*.65+vec2(sin(t)*.07,0.),5);
    vec3 storm=vec3(.022,.060,.103)*exp(-1.93*v-1.28*billow);
    storm+=vec3(1.55,.51,.16)*g*exp(-abs(edge)*6.-2.*billow);
    return mix(dusk,storm,smoothstep(-.05,.09,edge+billow*.09));
}
float beam(vec2 p,float t){
    vec2 q=p-lamp;
    float d=length(q);
    float dir=cos(t);
    float w=.012+.106*d;
    return exp(-sq((q.y+.037*q.x*sin(t))/w)*1.85-1.58*d)*smoothstep(-.01,.06,q.x*dir)*pow(abs(dir),5.0);
}
// Reconstruct the previous sky pass at each older camera origin.
// The evolving lighting is sampled in that exposure, at the same world point.
vec3 exposure(vec2 p,float t,vec2 size){
    float total=0.0, weight=0.0;
    for(int j=0;j<9;j++){
        float old=t-.082*float(j);
        vec2 prevUV=(p-cam(old))/size+.5;
        if(temporalInBounds(prevUV)){
            vec2 border=min(prevUV,1.-prevUV)*iResolution.xy;
            float w=exp(-.26*float(j))*smoothstep(0.,2.,abs(min(border.x,border.y)));
            if(j==0)w=1.;
            total+=w*beam((prevUV-.5)*size+cam(old),old);
            weight+=w;
        }
    }
    return vec3(3.7,2.39,1.04)*total/max(weight,.001)*max(.12,.62+clouds(p,t));
}
vec3 tower(vec3 c,vec2 p,float t){
    vec2 q=p-lamp;
    float x=q.x,y=q.y;
    float r=max(.023,.041-.068*y);
    // Curve the masonry courses very slightly, looking up at the gallery.
    y-=.006*sqrt(max(0.,1.-sq(x/r)))*smoothstep(-.36,-.10,y);
    float u=x/r;
    float key=sqrt(max(0.0,1.0-u*u));
    float light=max(0.0,.98*u+.24*key);
    vec3 wall=vec3(.038,.072,.097)*(.5+.6*key)+vec3(.96,.41,.14)*light*light;
    if(y<-.161 && y>-.236) wall*=vec3(.51,.08,.055);
    wall*=.79+.38*valueNoise(q*412.0)+.29*fbm(q*vec2(120.,18.),4);
    wall*=.46+.54*smoothstep(-.33,-.25,y);
    wall*=.35+.65*smoothstep(.0,.06,-y-.051);
    vec3 iron=vec3(.007,.012,.019);
    float brick=abs(mod(y+.006,.012)-.006);
    float mortar=mask(brick-.0003)+mask(abs(mod(asin(clamp(u,-1.,1.))+.24*mod(floor(y/.012),2.),.48)-.24)*r-.0002);
    wall*=1.-.13*mortar;
    vec2 win=vec2(x+.012,mod(y+.006,.085)-.0425);
    float window=max(length(vec2(win.x,max(0.,win.y-.006)))-.006,-win.y-.012);
    wall=mix(wall,wall*1.8,mask(window-.0028));
    wall=mix(wall,iron,mask(window));
    wall=mix(wall,vec3(.36,.164,.035)*(.55+.45*sin(y*260.)),mask(window+.0017)*smoothstep(.0003,.0013,abs(win.x)));
    wall=mix(wall,vec3(.021,.024,.026),mask(box2(win+vec2(0,.013),vec2(.009,.0015))));
    c=mix(c,wall,mask(max(abs(x)-r,max(y+.043,-.37-y))));
    q.y-=.0055*sqrt(max(0.,1.-sq(x/.066)));
    y=q.y;
    float trim=min(box2(q+vec2(0,.042),vec2(.065,.005)),box2(q+vec2(0,.021),vec2(.065,.0015)));
    trim=min(trim,max(abs(y+.031)-.01,max(abs(x)-.065,abs(mod(x+.008,.016)-.008)-.001)));
    trim=min(trim,max(abs(x)-.063-1.18*(y+.045),abs(y+.055)-.011));
    trim=min(trim,box2(q,vec2(.034,.036)));
    trim=min(trim,max(abs(x)*.65+y-.058,.03-y));
    trim=min(trim,box2(q-vec2(0,.067),vec2(.0014,.017)));
    c=mix(c,iron,mask(trim));
    float rail=box2(q+vec2(0,.037),vec2(.066,.00095));
    c=mix(c,vec3(.119,.078,.038),mask(rail));
    float dome=max(length(vec2(x,.99*(y-.024)))-.039,.029-y);
    c=mix(c,vec3(.012,.022,.029)+vec3(.201,.085,.025)*pow(max(0.,1.-abs(x-.029)*86.),3.),mask(dome));
    float lip=box2(q-vec2(0,.03),vec2(.044,.002));
    c=mix(c,iron,mask(lip));
    c=mix(c,vec3(.052,.041,.023),mask(length(q-vec2(0,.071))-.004));
    float flash=.46+1.6*pow(max(0.,sin(t)),8.);
    c=mix(c,vec3(1.,.46,.15)*flash*(.31+16.*exp(-length(q*vec2(1.,1.45))*103.))*(.85+.15*cos(y*845.)),mask(box2(q,vec2(.029,.021))));
    c=mix(c,iron,mask(max(abs(y)-.022,abs(abs(x)-.017)-.0016)));
    c+=vec3(1.9,.86,.31)*exp(-abs(y)*163.-abs(x)*18.)*pow(max(0.,sin(t)),16.);
    return c+vec3(1.45,.75,.29)*exp(-length(q)*34.)*flash;
}
float ridge(float x){
    float r=abs(x+.245);
    return -.046-.335*r+.099*fbm(vec2(x*9.,5.),6)*smoothstep(.02,.17,r)
        +.024*fbm(vec2(x*33.,4.),4);
}
// Sloping cleavages in the basalt. Nearest and second nearest cells
// determine the open joint, local facet normal and wet highlight.
vec3 basalt(vec2 p){
    vec2 cell=floor(p), f=fract(p);
    vec2 v=vec2(0.);
    float a=9.,b=9.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=vec2(i,j);
        vec2 q=id+.15+.7*hash22(cell+id)-f;
        float d=dot(q,q);
        if(d<a){b=a;a=d;v=q;}else b=min(b,d);
    }
    return vec3(v,sqrt(b)-sqrt(a));
}
vec3 coast(vec3 c,vec2 p,float t){
    float h=ridge(p.x);
    if(p.y>h+px)return c;
    vec2 q=vec2(p.x-p.y*.51,p.y+.32*p.x);
    float chips=fbm(q*vec2(74.,145.),3);
    vec3 face=basalt(q*vec2(12.,23.)+.29*fbm(q*28.,4)+chips*.18);
    vec3 split=basalt(q*vec2(27.,51.)+chips*.29);
    float light=smoothstep(-.12,.28,dot(face.xy,vec2(-.8,-1.))+split.y*.38+chips*.4);
    float occlusion=smoothstep(.0,.18,face.z)*(.43+.57*smoothstep(.0,.16,split.z));
    float rim=exp(-17.*abs(h-p.y));
    vec3 stone=vec3(.006,.012,.018)*(.33+occlusion)+light*occlusion*
        (vec3(.017,.036,.049)+vec3(.28,.117,.039)*rim*mix(.19,1.,smoothstep(-.43,-.18,p.x)))*max(0.,.68+chips);
    float base=sea-.073+.16*sq(p.x+.25)+.023*fbm(p*vec2(17.,71.),4);
    float foam=fbm(p*vec2(48.,150.)+vec2(sin(t),.55*cos(t)),3);
    float line=base+.008*sin(28.*p.x+t)+.011*foam;
    float wash=exp(-97.*abs(line-p.y))*smoothstep(-.2,.37,foam+.08);
    return mix(c,stone,mask(max(p.y-h,line-p.y)))+vec3(.24,.34,.42)*wash*smoothstep(0.,.018,h-p.y);
}
vec3 house(vec3 c,vec2 p){
    vec2 q=p-vec2(-.133,-.072);
    float x=q.x,y=q.y;
    float side=clamp(x-.029,0.,.052);
    float eave=.032+.15*side;
    float peak=eave+.77*(.033-abs(x-side));
    float grain=valueNoise(p*vec2(144.,439.));
    vec3 plaster=x>.029?vec3(.52,.21,.061):vec3(.039,.061,.073);
    plaster*=(.56+.38*grain+.28*fbm(p*76.,3))*(.21+.79*smoothstep(-.033,.021,y));
    plaster*=.32+.68*smoothstep(.0,.022,peak-y);
    vec2 w=vec2(abs(x)-.014,y-.013);
    if(x>.029)w=vec2(abs(x-.055)-.012,y-.014-.15*side);
    float sash=box2(w,vec2(.006,.009));
    plaster=mix(plaster,vec3(.007,.011,.013),mask(sash-.0019));
    plaster=mix(plaster,vec3(1.08,.41,.072)*(.6+grain),mask(sash)*smoothstep(.0001,.0018,min(abs(w.x),abs(w.y))));
    float walls=max(max(-.033-x,x-.081),max(y-peak,-.105-y));
    c=mix(c,plaster,mask(walls));
    float roof=max(max(-x,x-.088),max(eave-y,y-.058-.16*x));
    roof=max(roof,y-.039-.86*(.088-x));
    vec3 tile=vec3(.036,.021,.019)*(.71+.54*grain+.27*cos(y*802.));
    c=mix(c,tile,mask(roof));
    float trim=max(abs(y+.77*abs(x)-.058)-.0036,abs(x)-.039);
    trim=min(trim,max(abs(y-eave)-.0025,abs(x-.061)-.027));
    float pipe=box2(q-vec2(.044,.06),vec2(.005,.016));
    pipe=min(pipe,box2(q-vec2(.044,.075),vec2(.007,.002)));
    return mix(c,vec3(.009,.011,.013),mask(min(pipe,trim)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=cycle*fract(iTime/3.);
    vec2 size=iResolution.xy/iResolution.y;
    vec2 p=(fragCoord-.5*iResolution.xy)/iResolution.y+cam(t);
    px=.65/iResolution.y;
    vec3 c=sky(p,t)+exposure(p,t,size);
    if(p.y<sea){
        float z=sea-p.y;
        vec2 a=vec2(p.x/(.07+z)*3.,15.*log(.068+z));
        float wave=.5+fbm(a+vec2(.51*cos(t+a.y*.1),.65*sin(t)),3);
        wave=mix(.5,wave,smoothstep(.0,.084,z));
        vec2 ref=vec2(p.x,sea+z+wave*.3);
        c=vec3(.009,.025,.046)+sky(ref,t)*(.08+.47*wave*wave);
        float shade=exp(-6.*z)*smoothstep(-.04,.08,ridge(p.x+.22*(wave-.5))-sea);
        c=mix(c,vec3(.015,.027,.042)*wave,shade);
        c+=vec3(.44,.32,.24)*smoothstep(.72,.96,wave)*exp(-45.*abs(z-.048))*shade;
        c+=vec3(6.,2.6,.67)*(.48+.52*pow(max(0.,sin(t)),6.))*exp(-abs(p.x-lamp.x)*21.)*smoothstep(.65,.92,wave);
    }
    if(p.y>sea){
        for(int i=0;i<3;i++){
            float k=float(i);
            float h=.028+.053*fbm(vec2(p.x*6.,k*7.),6)+(.16-.055*k)*smoothstep(.28,.93,p.x+.08*k);
            c=mix(c,mix(vec3(.012,.026,.038),c,.52-.16*k),mask(p.y-sea-h+.012*k));
        }
    }
    c=house(c,p);
    c=tower(c,p,t);
    c=coast(c,p,t);
    c*=max(.25,1.11-.48*dot(p-cam(t),p-cam(t)));
    if(DEBUG_MODE==5)c=temporalInBounds((p-cam(t-.656))/size+.5)?vec3(.03,.5,.5):vec3(1.,.2,.01);
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
