#version 300 es
// float beerPowder(float d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-250-beerPowder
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

// ---- shader-skills library: volume ----
// Beer-Powder lighting term for clouds: 2 e^-d (1 - e^-2d), where d is optical depth toward the sun. Darkens cloud edges that face the light like powdered sugar. Not energy-conserving; use it on the direct term only.
float beerPowder(float d) { return 2.0 * exp(-d) * (1.0 - exp(-2.0 * d)); }
// One energy-conserving step of volume integration. sigmaT is extinction per unit length (RGB for tinted media), inScatter is in-scattered radiance at this point (including sigmaS, phase and light), ds is step length. Accumulates into radiance and transmittance. At zero extinction the source contributes inScatter * ds.
void volumeStep(inout vec3 radiance, inout vec3 transmittance, vec3 sigmaT, vec3 inScatter, float ds) {
    vec3 tau = sigmaT * ds;
    vec3 stepT = exp(-tau);
    // (1 - exp(-x)) / x loses precision near zero. Use its Taylor limit per channel.
    vec3 x = min(tau, vec3(0.05));
    vec3 thin = 1.0 + x * (x * (1.0 / 6.0 - x / 24.0) - 0.5);
    vec3 weight = mix(thin, (1.0 - stepT) / max(tau, vec3(0.05)), step(vec3(0.05), tau));
    radiance += transmittance * inScatter * (ds * weight);
    transmittance *= stepT;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Ashfall | The last light on the caldera
// @render time=0.4
const vec3 LIGHT = normalize(vec3(-.54,.18,-.82));
const float EXTINCTION = 23.0;
const float FLOW = .24;
float phase;

float puff(vec3 p,vec3 c,vec3 r){
    return (1.0-length((p-c)/r))*r.z;
}
// The column flares into a sheared cap. Advect the fine structure with the wind
// over each cycle using a pair of staggered, overlapping windows.
float ash(vec3 p,int count){
    float h=p.y;
    float k=.086+.23*h;
    float f=k-length(p.xz-vec2(.23*h*h,0.0));
    f=min(f,.89-h);
    f=max(f,puff(p,vec3(-.027,.71,.05),vec3(.29,.24,.26)));
    f=max(f,puff(p,vec3(.24,.90,-.06),vec3(.36,.30,.35)));
    f=max(f,puff(p,vec3(.55,.82,.06),vec3(.27,.23,.27)));
    f=max(f,puff(p,vec3(.77,.93,-.06),vec3(.38,.18,.21)));
    f=max(f,puff(p,vec3(1.12,.85,-.08),vec3(.39,.12,.14)));
    if(f<-.37||h<-.05)return 0.0;
    vec3 q=p*7.5+vec3(2.4,4.5,9.1);
    float a=phase-7.0*h-4.0*p.x;
    q+=vec3(.15*cos(a),.17*sin(a),.14*cos(a));
    vec3 dir=mix(vec3(.1,1.,.14),vec3(1.,.16,-.1),smoothstep(.45,1.0,h));
    float u=fract(phase/6.2831853),v=fract(u+.5);
    vec3 r=q-(v-.5)*dir*FLOW*7.5;
    q-=(u-.5)*dir*FLOW*7.5;
    float amp=.23*smoothstep(-.32,.55,h)+.064;
    for(int i=0;i<7;i++){
        if(i>=count)break;
        float n=mix(valueNoise(r),valueNoise(q),.5-.5*cos(phase));
        f+=amp*(n-.5);
        q=2.06*q.yzx+vec3(3.7,1.8,9.2);
        r=2.06*r.yzx+vec3(3.7,1.8,9.2);
        amp*=.54;
    }
    return EXTINCTION*smoothstep(-.044,.068,f);
}
vec3 vista(vec2 p){
    float cirrus=fbm(p*vec2(1.7,15.)+vec2(0.,.046*sin(phase)),6);
    vec3 sky=mix(vec3(1.3,.37,.098),vec3(.009,.04,.11),smoothstep(-.29,1.24,p.y+.12*cirrus));
    sky+=vec3(1.4,.5,.12)*exp(-2.0*length(p-vec2(-1.1,.21)));
    sky*=1.+.49*cirrus;
    vec2 sun=p-vec2(-.98,.32);
    float radius=length(sun);
    sky+=vec3(1.,.48,.15)*(14.*(1.-smoothstep(.079,.085,radius))+3.*exp(-7.*radius));
    sky*=exp(-.66*smoothstep(.06,.38,cirrus)*exp(-3.*radius));
    for(int i=0;i<5;i++){
        float j=float(i);
        float y=.008-.108*j+.31*fbm(vec2(p.x*1.6,6.4*j),8);
        vec3 ridge=mix(vec3(.42,.155,.09),vec3(.009,.021,.05),sqrt(.247*j));
        float cut=fbm(vec2(14.*p.x+3.*p.y+cirrus,7.*p.y+12.*j),6);
        ridge*=.84+.21*cut;
        ridge+=vec3(.15,.061,.026)*exp(-10.*abs(y-p.y)-j*.68)*(.65+.65*cut);
        ridge+=vec3(.09,.061,.063)*smoothstep(.02,.22,y-p.y+.11*cirrus+.05*cut);
        sky=mix(sky,ridge,1.0-smoothstep(y-.003,y+.003,p.y));
    }
    // Valley inversions drift below the line of the vent.
    float veil=fbm(p*vec2(3.,24.)+vec2(.07*cos(phase),5.),7);
    sky+=vec3(.15,.085,.064)*smoothstep(-.36,.46,veil)*exp(-6.*abs(p.y+.32));
    return sky+vec3(.52,.15,.034)*exp(-2.8*radius);
}
// xz height field. The two channels displace the same rock that shades them.
vec2 cone(vec2 p){
    float r=length(p);
    vec2 fan=p/(r+.085);
    float wrinkle=fbm(fan*8.+p*1.3,5,2.13,.52);
    float rough=fbm(p*15.,5,2.14,.55);
    float h=.046-.59*max(0.,r-.134)+.078*wrinkle+.033*rough;
    h-=.105*(1.-smoothstep(.06,.15,r));
    float x=p.x+.038*rough+.043*wrinkle+.033*sin(15.*p.y);
    float river=min(abs(x-.39*p.y),abs(x+.72*p.y+.04)-.008*sin(19.*p.y)+.011);
    river=max(river,-p.y+.069);
    h-=.047*exp(-30.*river);
    return vec2(h,river);
}
vec3 basalt(vec2 p,vec2 rock){
    float e=.005;
    vec3 n=normalize(vec3(cone(p-vec2(e,0)).x-cone(p+vec2(e,0)).x,2.*e,
                          cone(p-vec2(0,e)).x-cone(p+vec2(0,e)).x));
    float shade=1.;
    for(int j=1;j<=9;j++){
        float t=.007*float(j*j);
        shade=min(shade,smoothstep(-.012,.014+.13*t,rock.x+t*LIGHT.y-cone(p+t*LIGHT.xz).x));
    }
    float crust=fbm(p*vec2(117.,86.)+vec2(0.,.35*sin(phase-28.*p.y)),4);
    vec3 color=vec3(.012,.019,.032)*(.25+.86*n.y)+vec3(.42,.145,.057)*shade*max(0.,dot(n,LIGHT));
    // Broad sunset skylight wraps onto west-facing stone.
    color+=vec3(.051,.021,.01)*max(0.,dot(n,normalize(vec3(-1.,.35,.12))))*(.25+.75*shade);
    float flow=rock.y+.009*crust+.005*sin(phase-34.*p.y);
    float hot=(1.-smoothstep(.008,.018,flow))*smoothstep(-.45,.1,crust);
    color+=vec3(1.,.047,.002)*exp(-29.*rock.y)*(.32+.21*n.y);
    color+=vec3(6.,.46,.014)*hot*hot*(1.+crust);
    return color;
}
vec3 spray(vec2 p){
    vec3 c=vec3(0.);
    if(p.y<-.16||p.y>.55||abs(p.x)>.64)return c;
    for(int i=0;i<145;i++){
        vec3 seed=hash33(vec3(i,36,84));
        float t=fract(phase/6.2831853+seed.x);
        float vy=.65+1.45*seed.y;
        float vx=1.45*(seed.z-.5);
        vec2 pos=vec2(vx*t,t*(vy-2.3*t));
        vec2 streak=vec2(vx,vy-4.6*t)*.007;
        vec2 d=p-pos;
        d-=streak*clamp(dot(d,streak)/max(dot(streak,streak),1e-7),-1.,1.);
        float r=length(d);
        c+=vec3(7.,.77,.05)*smoothstep(-.16,-.045,p.y)*smoothstep(0.,.08,t)*(1.-smoothstep(.43,.89,t))
            *(exp(-r*r*135000.)+.076*exp(-r*76.));
    }
    return c;
}
vec3 terrain(vec2 p,vec3 background){
    float z=1.4;
    for(int i=0;i<165;i++){
        vec2 rock=cone(vec2(p.x,z));
        float gap=p.y-rock.x;
        if(gap<.001){
            return basalt(vec2(p.x,z),rock);
        }
        z-=max(.003,gap*.34);
        if(z<-.24)break;
    }
    return background;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.0);
    vec2 p=(2.0*fragCoord-iResolution.xy)/iResolution.y+vec2(.38,.44);
    vec3 col=vec3(0.0),tr=vec3(1.0);
    float heat=1.0+.24*sin(phase)+.09*cos(3.*phase);
    const float ds=.012;
    for(int i=0;i<106;i++){
        vec3 q=vec3(p,.636-(float(i)+.5)*ds);
        float s=ash(q,7);
        if(s>0.001){
            // Integrate extinction toward the sun. Only the direct beam uses Beer-Powder.
            float depth=0.0;
            for(int j=0;j<11;j++){
                float stepLength=.018+.012*float(j);
                float start=.012*float(j)+.006*float(j*j);
                depth+=stepLength*ash(q+LIGHT*(start+.5*stepLength),5);
            }
            vec3 light=vec3(5.1,2.05,.71)*beerPowder(depth);
            vec3 glow=heat*vec3(11.,.62,.009)*exp(-7.9*length(q));
            // Diffuse sky visibility and a broad warm multiple-scattering approximation.
            float roof=0.;
            for(int k=1;k<=5;k++){
                float t=float(k);
                roof+=.032*t*ash(q+vec3(.009*t,.016*t*t,.009*t),4);
            }
            vec3 bounce=vec3(.041,.081,.16)*(.16+1.32*exp(-.38*roof));
            bounce+=vec3(.44,.13,.062)*exp(-.31*depth);
            volumeStep(col,tr,vec3(s),s*(light+glow+bounce),ds);
        }
        if(tr.x<.003)break;
    }
    col+=tr*vista(p);
    col+=spray(p)*(.42+.58*tr.x);
    // Four subpixel cone traces integrate the fine sunlit gullies.
    if(p.y<.16){
        vec3 sum=vec3(0.);
        for(int sampleId=0;sampleId<4;sampleId++){
            vec2 offset=vec2(sampleId%2,sampleId/2)-.5;
            vec2 pixel=p+offset/iResolution.y;
            sum+=terrain(pixel,col);
        }
        col=sum*.25;
    }
    col+=heat*vec3(2.3,.134,.002)*exp(-13.0*length(p));
    col*=1.16*exp(-.145*dot(p-vec2(.38,.44),p-vec2(.38,.44)));
    fragColor=vec4(linearToSrgb(tonemapAgX(col))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
