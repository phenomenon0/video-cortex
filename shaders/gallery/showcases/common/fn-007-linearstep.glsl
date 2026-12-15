#version 300 es
// float linearstep(float a, float b, float x) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-007-linearstep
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
// AFTER THE SQUALL — barred cover feather on wet slate
// @render time=1.15
#define DEBUG_MODE 0  // 5 source visibility
#define AA 3

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Linear ramp from 0 at a to 1 at b, clamped.
float linearstep(float a, float b, float x) {
    return clamp((x - a) / (b - a), 0.0, 1.0);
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

// ---- shader ----
const float PERIOD = 3.0;
const float HALF_WIDTH = .36;
const float SWEEP = .87;
const float TURN = 6.2831853;

float grain(float x){return valueNoise(vec2(x,18.7));}
float sqK(float x){return x*x;}
float arc(float x){return .066-.074*x*x+.018*sin(3.*x);}
float breadth(float x,float side){
    float u=clamp((x+1.19)/2.82,0.,1.);
    return (.51+.07*side)*pow(max(0.,4.*u*(1.-u)),.64)*(1.08-.24*u);
}
// Projected visible fraction of a uniform strip behind a straight edge.
float visibleKey(vec2 p,float phase){
    float s=p.x-.42*p.y-SWEEP*cos(phase);
    return linearstep(-HALF_WIDTH,HALF_WIDTH,s);
}
vec3 slate(vec2 p,float phase){
    vec2 q=mat2(.76,.65,-.65,.76)*p;
    q.y+=.027*fbm(q*3.,4);
    float strata=fbm(q*vec2(4.,28.),5);
    float rough=fbm(q*vec2(78.,145.),3);
    float chips=valueNoise(q*vec2(147.,321.));
    float mica=smoothstep(.78,.98,chips)*smoothstep(.05,.45,rough);
    vec3 bed=mix(vec3(.008,.014,.021),vec3(.052,.061,.063),.53+strata);
    bed*=exp(rough*.81+.54*fbm(q*3.,4));
    bed+=mica*.14;
    // Vane rises off stone toward the tip. Shadow penumbra grows with height.
    float h=.035+.08*smoothstep(-1.1,1.3,p.x);
    vec2 k=p-vec2(.56,-.95)*h;
    float y=k.y-arc(k.x);
    float d=max(abs(y)-breadth(k.x,sign(y))+.02,max(-1.11-k.x,k.x-1.63));
    float shaft=length(vec2(p.x-clamp(p.x,-1.6,1.59),p.y-arc(p.x)+.028))-.025;
    float occ=(.13+.87*smoothstep(-h,h,d))*(.23+.77*smoothstep(-.02,.055,shaft));
    float pool=exp(-.46*dot(p-vec2(-.3,.6),p-vec2(-.3,.6)));
    return bed*(vec3(.21,.36,.5)+visibleKey(p,phase)*vec3(1.9,1.45,1.05)*occ)*(.21+pool)*sqrt(occ);
}
// Loose down. Each strand has its own root, length, curl and lag.
vec4 fluff(vec2 p,float phase,float px){
    vec4 sum=vec4(0.);
    for(int i=0;i<96;i++){
        vec3 seed=hash33(vec3(float(i),4.,7.));
        float side=i%2==0?1.:-1.;
        float base=-1.28+.52*seed.x;
        float span=.22+.53*seed.z;
        float t=(p.x-base)/span;
        if(t<=0.||t>=1.)continue;
        float curl=sin(6.*t+seed.x*8.+.32*sin(phase-3.*t));
        float path=(.25+.43*seed.y)*sqrt(t)*(.8+.23*curl)+.018*t*sin(phase-4.*t+seed.z);
        float d=abs(p.y-arc(base)-side*path);
        float a=(1.-smoothstep(.0,px+.0034*(1.-t),d))*(1.-t*t);
        sum=mix(sum,vec4(mix(vec3(.045,.039,.038),vec3(.61,.46,.32),seed.z),1.),a);
    }
    return sum;
}
vec3 plumage(vec2 p,vec3 bed,float phase,float px){
    float x=p.x,y=p.y-arc(x),r=abs(y),side=sign(y);
    float w=breadth(x,side);
    float f=r/max(.005,w);
    float root=x-r*(.56+.39*r+.22*x)+.012*sin(12.*r+3.*x)*r;
    float id=111.*root+side*42.;
    id+=.84*grain(id*.12)+.25*grain(id*.42)+.2*sin(r*33.+root*7.);
    float hair=floor(id+.5);
    float seed=grain(hair*5.1);
    float comb=grain(.11*id);
    float rag=.034*grain(id)+.05*comb+.011*grain(id*2.);
    float gap=pow(grain(id*.35),10.)*.17;
    gap+=.18*exp(-sqK((id-93.)/1.4))+.22*exp(-sqK((id+117.)/1.1));
    float edge=r-w+.04-rag+gap;
    float vane=(1.-smoothstep(-px,px,edge))*smoothstep(-1.14,-.69,root+.18*seed+.11*comb-.08*grain(id*.36))*step(x,1.63);
    // Uneven transverse pigment bars, with an unpigmented terminal fringe.
    float stripe=root+.026*comb+.018*seed+.12*r*r;
    float bar=sin(15.*stripe+1.5*sin(3.*stripe)+side*.49+2.3*r*r+.41*sin(9.*stripe+3.*r));
    bar+=.14*grain(id*.3)-.19*sin(4.*stripe-6.*r);
    float blue=smoothstep(-.65,-.16,bar);
    float copper=smoothstep(.69,.76,stripe+.24*r);
    float sheen=exp(-sqK((r-.26+.15*x+.12*sin(x*4.+side)+.034*comb)*6.));
    vec3 black=vec3(.003,.005,.009);
    vec3 ink=mix(vec3(.009,.045,.21),vec3(.007,.455,.52),sheen);
    ink=mix(ink,vec3(.035,.21,.13),smoothstep(.57,1.,f));
    vec3 hue=mix(black,ink,blue);
    hue+=vec3(.28,.18,.07)*exp(-sqK((bar+.52)*7.))*smoothstep(.33,.78,comb);
    hue=mix(hue,vec3(.63,.147,.018)*(.54+.73*comb),copper);
    hue=mix(hue,vec3(.74,.56,.32),smoothstep(1.24,1.31,x-.45*r+.038*seed));
    hue=mix(vec3(.072,.048,.033),hue,smoothstep(-1.,-.55,stripe));
    float ridge=.5+.5*cos(TURN*id);
    float glint=pow(.5+.5*cos(TURN*(id-.19*side)),6.);
    float barbules=valueNoise(vec2(hair,r*193.+seed*31.));
    vec3 feather=hue*(.29+.86*ridge)*(.41+.87*seed+.42*barbules);
    feather+=vec3(.49,.74,.93)*(.012+.48*sheen)*glint*(.18+barbules);
    feather*= (.54+.44*smoothstep(.0,.16,r))*(1.-.38*side)*(.74+.46*comb);
    feather*=1.-.67*smoothstep(.68,1.04,f);
    feather*=.42+.77*smoothstep(.03,.37,f);
    feather*=.74+.35*grain(22.*root+3.*r)+.16*sin(11.*r+4.*x);
    feather+=vec3(.17,.22,.21)*smoothstep(.93,1.02,f)*seed*ridge;
    if(x<0.){
        vec4 down=fluff(p,phase,px);
        bed=bed*(1.-down.a)+down.rgb;
    }
    vec3 col=mix(bed,feather,vane);
    // Oval translucent rachis, dark groove and a longitudinal edge reflection.
    float radius=.002+.032*clamp((1.54-x)/3.,0.,1.)*(.91+.12*grain(14.*x));
    float dist=length(vec2(x-clamp(x,-1.59,1.54),y));
    float n=y/radius;
    vec3 horn=mix(vec3(.62,.41,.183),vec3(.035,.012,.005),smoothstep(-1.3,-.24,x));
    horn*=.15+.92*exp(-sqK((n-.37)*1.6))+.41*exp(-sqK((n+.81)*6.));
    horn*=1.-.43*exp(-sqK((n+.27)*9.));
    horn+=vec3(.91,.77,.52)*exp(-sqK((n-.58)*8.))*(.16+.7*grain(x*5.));
    return mix(col,horn,1.-smoothstep(radius-px,radius+px,dist));
}
// Sessile droplets. Return normalized surface coordinates for the nearest cap.
vec2 cap(vec2 p,out float radius){
    vec3 drops[10]=vec3[10](vec3(.27,-.12,.116),vec3(.51,-.196,.043),
        vec3(.108,-.23,.027),vec3(.54,.21,.064),vec3(-.425,.32,.078),
        vec3(-.57,.27,.025),vec3(.662,.182,.021),vec3(.37,-.257,.014),
        vec3(-.26,.39,.017),vec3(.95,-.13,.037));
    vec2 nearQ=vec2(1000.);
    radius=.01;
    for(int i=0;i<10;i++){
        vec2 q=(p-drops[i].xy)/drops[i].z;
        if(dot(q,q)<dot(nearQ,nearQ)){ nearQ=q;radius=drops[i].z; }
    }
    return nearQ;
}
vec3 photo(vec2 p,float phase,float px){
    float key=visibleKey(p,phase);
    if(DEBUG_MODE==5)return vec3(key);
    float radius;
    vec2 q=cap(p,radius);
    float d=length(q);
    float z=sqrt(max(0.,1.-d*d));
    vec2 uv=p;
    if(d<1.) uv-=q*radius*(.38+.14*(1.-z));
    vec3 ambient=vec3(.105,.21,.36);
    vec3 sun=vec3(2.45,1.93,1.46)*key;
    vec3 light=ambient+sun;
    vec3 col=plumage(uv,slate(p,phase)/light,phase,px)*light;
    if(d<2.8){
        vec2 L=vec2(-.52,.854);
        float shadow=length(q+.51*L);
        col*=1.-.82*(1.-smoothstep(.61,1.41,shadow));
        float focus=exp(-sqK((shadow-.73)*10.)-sqK(dot(q,L.yx*vec2(1.,-1.))*1.9));
        col+=key*focus*(.05+col*3.8);
        if(d<1.){
            float fres=.02+.98*pow(1.-z,5.);
            vec3 refl=vec3(2.*z*q,2.*z*z-1.);
            float sky=smoothstep(.1,.65,refl.y);
            vec3 env=mix(vec3(.012,.019,.031),vec3(.6,.91,1.3),sky);
            vec2 h=refl.xy-vec2(-.47,.74);
            float windowLight=(1.-smoothstep(.12,.17,abs(h.x)))*(1.-smoothstep(.052,.081,abs(h.y)))*step(0.,refl.z);
            env+=windowLight*sun*135.;
            env+=vec3(7.,11.,15.)*exp(-sqK(length(refl.xy-vec2(.36,.84))*17.))*step(.0,refl.z);
            col*=.18+1.37*smoothstep(-.51,.8,-dot(q,L));
            col+=light*.19*exp(-sqK((d-.81)*9.)-sqK((dot(q,L)+.85)*3.));
            col*=.45+.55*smoothstep(.0,.42,z);
            col=mix(col,env,fres);
        }
    }
    return tonemapAgX(col*1.12);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.);
    for(int j=0;j<AA;j++) for(int i=0;i<AA;i++){
        vec2 offset=(vec2(i,j)+.5)/float(AA)-.5;
        vec2 p=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        p=mat2(.957,-.29,.29,.957)*p;
        col+=photo(p,TURN*fract(iTime/PERIOD),1.5/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
