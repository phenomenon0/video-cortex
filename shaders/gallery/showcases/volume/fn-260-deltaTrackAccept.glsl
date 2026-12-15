#version 300 es
// bool deltaTrackAccept(float sigmaT, float majorant, float uAccept, inout int randomEvents, inout int boundViolations) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-260-deltaTrackAccept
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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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

// ---- shader-skills library: volume ----
// Exponential free-flight distance -ln(1 - u) / majorant for delta and ratio tracking in bounded media. Clamps u away from 1 and majorant away from 0 to prevent NaN or division by zero.
float deltaTrackFreeFlight(float majorant, float u) {
    float xi = clamp(u, 0.0, 0.999999);
    return -log(max(1.0 - xi, 1e-6)) / max(majorant, 1e-6);
}
// Evaluate one delta-tracking (Woodcock) collision test against uAccept in [0,1). Returns true on a real collision (scatter/absorption) and false on a null collision, while logging events and bound checks.
bool deltaTrackAccept(float sigmaT, float majorant, float uAccept, inout int randomEvents, inout int boundViolations) {
    randomEvents += 1;
    float maj = max(majorant, 1e-6);
    if (sigmaT > maj + 1e-5) boundViolations += 1;
    return clamp(uAccept, 0.0, 0.999999) * maj < max(sigmaT, 0.0);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Last watch / Cascades
// @render time=1.2
const int SAMPLES=96;
const float FOG=.98;
vec2 sun=vec2(-.61,.305);
float phase,px;
float sq(float x){return x*x;}
float edge(float d){return 1.-smoothstep(-px,px,d);}
float rect(vec2 p,vec2 b){return edge(max(abs(p.x)-b.x,abs(p.y)-b.y));}
float rod(vec2 p,vec2 a,vec2 b,float r){
    vec2 v=b-a;
    return edge(length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.))-r);
}
// Poisson points on (distance,acceptance) sorted by acceptance.
// In a constant slab only the smallest mark can change visibility.
float mist(float density,float depth,vec2 fc){
    int events=0, errors=0;
    float hit=0.;
    float jitter=hash12(fc);
    for(int i=0;i<SAMPLES;i++){
        float mark=deltaTrackFreeFlight(depth,(float(i)+jitter)/float(SAMPLES));
        if(mark>=1.)break;
        if(deltaTrackAccept(density,1.,mark,events,errors))hit+=1.;
    }
    return errors>0?-1.:hit/float(SAMPLES);
}
float ridge(float x,float k){
    float h=.28-.155*k+.18*cos(2.6*x+2.8*k);
    if(k>4.5)h=-.74+.47*exp(-sq((x-.69)*1.6));
    return h+(.44-.063*k)*fbm(vec2(x*2.7,k*9.1+8.),8,2.1,.56);
}
// Whorls lean away from the leader. Secondary tips sag below the bough.
float fir(vec2 q,float seed,float h){
    float t=q.y;
    q.x-=t*t*(.04*(hash11(seed)-.5)+.009*sin(phase+seed));
    float x=abs(q.x);
    float trunk=edge(h*max(x-.009*(1.-t),max(-.1-t,t-.997)));
    if(x>.22 || t>1.01 || t<-.18)return trunk;
    float grain=valueNoise(q*vec2(130.,90.)+seed);
    float row=(t+.49*x+.018*grain)*27.+seed+step(0.,q.x)*3.37;
    float f=fract(row);
    float reach=(.19-.176*t)*(.22+.78*hash11(row));
    float twig=.004+.026*(1.-t)*grain;
    float limb=max(x-reach-twig,(abs(f-.55)-.24-.39*grain)/27.);
    limb=min(limb,x-(.018+.072*grain)*(1.-t));
    return max(trunk,edge(h*max(limb,t-1.)));
}
float pine(vec2 p,float k,float size,float layer){
    float id=floor(p.x/size);
    float m=0.;
    for(int i=-1;i<=1;i++){
        float j=id+float(i);
        vec3 r=hash32(vec2(j,k+layer*51.));
        float x=(j+.08+.84*r.x)*size;
        float h=size*(.91+3.45*r.y);
        if(k==5.)h*=.25+.75*smoothstep(.16,.56,abs(x-.68));
        float root=ridge(x,k)-size*(.2+.93*layer);
        if(abs(p.x-x)<.26*h && p.y<root+1.03*h)
            m=max(m,fir((p-vec2(x,root))/h,r.z*243.,h));
    }
    return m;
}
// Projected lookout. The near corner is offset from the roof apex.
vec3 lookout(vec3 c,vec2 p){
    p-=vec2(.647,.122);
    if(abs(p.x)>.44 || p.y>.83 || p.y<-.69)return c;
    vec3 iron=vec3(.007,.012,.016),edgeLit=vec3(.19,.086,.031);
    vec3 wood=vec3(.038,.025,.02);
    // Hot exhaust rises, then bends into the crosswind. The phase
    // advances along the plume instead of translating a noise tile.
    float z=p.y-.35;
    if(z>0.){
        float roll=phase-z*19.;
        float w=.012+.167*z;
        float off=p.x+.128-z*z*2.3-.096*z*sin(roll);
        float curl=fbm(vec2(off*31.+cos(roll),z*16.+sin(roll)),4);
        float steam=exp(-sq(off/w+curl))*exp(-z*7.)*(1.-smoothstep(.29,.44,z))*smoothstep(0.,.027,z);
        c=mix(c,vec3(.27,.18,.105),steam*(.49+.34*curl));
    }
    float glow=exp(-length((p-vec2(-.04,.132))*vec2(8.,16.)));
    float beacon=.15+pow(max(0.,cos(phase*2.)),14.);
    float lamp=length(p-vec2(.099,.575));
    c=mix(c,iron,rod(p,vec2(.099,.29),vec2(.099,.575),.003));
    for(int i=0;i<3;i++){
        float y=.52-.024*float(i);
        c=mix(c,iron,rod(p,vec2(.07,y),vec2(.13,y),.0017));
    }
    c+=vec3(1.,.049,.003)*beacon*(14.*edge(lamp-.006)+1.2*exp(-lamp*63.));
    // Tension stays, far legs, intermediate landings and open stair flights.
    for(int i=0;i<2;i++){
        float s=i==0?-1.:1.;
        c=mix(c,iron,rod(p,vec2(.099,.49),vec2(s*.217,.016),.0012)*.68);
        c=mix(c,iron,rod(p,vec2(s*.132,.032),vec2(s*.201,-.602),.009));
    }
    for(int j=0;j<3;j++){
        float f=float(j),s=j==1?-1.:1.;
        vec2 q=p+vec2(0.,.189*f);
        q.x*=s;
        float diag=q.y+.097-.63*q.x;
        c=mix(c,iron,rect(q-vec2(0.,-.188),vec2(.191,.008)));
        if(abs(q.x)<.15){
            c=mix(c,iron,edge(abs(diag)-.008));
            c=mix(c,wood,edge(abs(q.y+.097-.019*floor(q.x*33.+.5))-.005));
            c=mix(c,iron,edge(abs(diag-.052)-.0025));
            if(diag>.0 && diag<.052)c=mix(c,iron,edge(abs(fract(q.x*16.)-.5)/16.-.002));
        }
        for(int i=0;i<2;i++){
            float a=i==0?-1.:1.;
            c=mix(c,iron,rod(q,vec2(a*.15,0.),vec2(-a*.17,-.187),.004));
        }
    }
    vec2 q=p;
    q.x/=(1.-.51*min(0.,q.y));
    for(int i=0;i<3;i++){
        float x=i==0?-.168:i==1?.064:.166;
        c=mix(c,iron,rect(q-vec2(x,-.29),vec2(.011,.29)));
        c=mix(c,edgeLit*.45,rect(q-vec2(x-.01,-.29),vec2(.0017,.29)));
        c=mix(c,iron,rect(q-vec2(x,-.459),vec2(.021,.082)));
    }
    float side=step(.079,p.x);
    q=p;
    q.y-=abs(p.x-.079)*mix(.083,.171,side);
    float boards=.64+.36*hash11(q.y*93.);
    vec3 wall=mix(wood,iron,side)*boards;
    c=mix(c,wall,rect(q-vec2(0.,.11),vec2(.187,.108)));
    float u=(q.x+.185)*mix(22.7,27.,side);
    float pane=rect(q-vec2(0.,.14),vec2(.18,.058))*edge(abs(fract(u)-.5)/24.-.017);
    vec3 glass=mix(vec3(1.,.399,.089),vec3(.055,.101,.127),side*.96);
    glass*= (.69+.4*hash11(u))*(.52+4.1*glow)*(1.-.57*smoothstep(.14,.2,q.y));
    glass+=vec3(4.,1.52,.35)*exp(-length(q-vec2(-.05,.155))*75.);
    glass*=1.-.8*rect(q-vec2(.017,.094),vec2(.032,.021));
    glass*=1.-.84*rect(q-vec2(-.131,.136),vec2(.012,.065));
    c=mix(c,glass,pane);
    c=mix(c,iron,rect(q-vec2(0.,.172),vec2(.186,.002)));
    c=mix(c,iron,rect(q-vec2(0.,.077),vec2(.19,.006)));
    // Chimney, standing seam hip roof and fascia.
    c=mix(c,iron,rect(p-vec2(-.128,.293),vec2(.014,.06)));
    c=mix(c,iron,rect(p-vec2(-.128,.351),vec2(.022,.005)));
    float roof=max(.208-q.y,p.y-.345+.45*abs(p.x));
    float seam=fract((p.x-.32*(p.y-.24))*49.);
    vec3 tin=mix(vec3(.046,.051,.057),iron,smoothstep(.0,.008,p.x-.66*(.346-p.y)));
    c=mix(c,tin*(.7+.4*seam+.27*valueNoise(p*170.)),edge(roof));
    c=mix(c,iron,rect(q-vec2(0.,.209),vec2(.229,.009)));
    c=mix(c,edgeLit,rod(p,vec2(-.231,.24),vec2(0.,.345),.0027));
    // Deck and guard.
    c=mix(c,iron,rect(q,vec2(.254,.015)));
    for(int i=0;i<3;i++){
        float y=.036*float(i);
        c=mix(c,iron,rect(q-vec2(0.,y),vec2(.251,.003)));
    }
    c=mix(c,iron,rect(vec2((fract(q.x*12.+.5)-.5)/12.,q.y-.037),vec2(.0034,.039))*edge(abs(q.x)-.254));
    return c+vec3(.166,.047,.007)*glow;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    phase=6.2831853*fract(iTime/3.);
    px=1.34/iResolution.y;
    float d=length(p-sun);
    vec2 wind=vec2(cos(phase),sin(phase));
    vec3 gold=vec3(1.,.382,.103);
    vec2 sky=p*vec2(1.9,8.)+.068*wind;
    float clouds=fbm(sky+fbm(sky*.66,4)*.72,8);
    vec3 c=mix(vec3(2.,.69,.243),vec3(.035,.118,.227),smoothstep(.23,1.08,p.y+.52*clouds));
    c+=gold*(3.*exp(-d*3.6)+22.*edge(d-.083));
    // Soft mountain shadow projected away from the sun.
    float shaft=0.;
    for(int i=0;i<7;i++){
        vec2 r=mix(sun,p,.17+.017*float(i));
        shaft+=smoothstep(-.044,.079,r.y-ridge(r.x,0.))/7.;
    }
    for(int i=0;i<6;i++){
        float k=float(i);
        float y=p.y-ridge(p.x,k);
        float mask=edge(y);
        float size=.006*exp(.92*(k-2.));
        if(i>=2 && y<5.*size+.06 && y>-.05)mask=max(mask,pine(p,k,size,0.));
        vec3 mountain=vec3(.012,.033,.052)*(.26+2.1*exp(-k*.63))*(1.+fbm(p*18.,5));
        c=mix(c,mountain,mask);
        if(i>=4 && y<4.*size+.05 && y>-.42)
            c=mix(c,mountain*.46,pine(p,k,size*.81,1.));
        if(i==5){
            c=lookout(c,p);
            // A broken basalt cap occludes the footings below grade.
            vec2 cliff=vec2(p.x+.28*p.y,p.y);
            float strata=fbm(cliff*vec2(13.,5.),5);
            float jag=fbm(cliff*vec2(88.,53.),4);
            float rock=y+.045+.081*strata+.026*jag;
            float ledge=smoothstep(.02,.3,strata+jag*.42)*exp(-abs(rock)*13.);
            vec3 basalt=vec3(.009,.016,.022)*(.86+strata+jag*.38);
            basalt+=vec3(.102,.05,.017)*ledge*exp(-sq((p.x-.37)*2.9));
            c=mix(c,basalt,edge(rock));
            if(y<.25 && y>-.56)
                c=mix(c,vec3(.003,.007,.009),pine(p,5.,.081,2.));
        }
        vec2 drift=vec2(cos(phase+.53*k),sin(phase+.53*k));
        vec2 a=p*vec2(3.,10.)+k*14.+drift*vec2(.324,.124);
        float n=fbm(a+fbm(a*1.4-.21*wind,4),7);
        float rho=clamp(.43-.53*p.y-.057*k+n*.78,0.,1.);
        vec3 light=vec3(.068,.151,.226)+gold*(.12+3.6*exp(-1.95*d))*exp(-.39*k)*(.21+1.23*shaft);
        c=mix(c,light,mist(rho,FOG*(i==5?.093:1.),fragCoord+vec2(0.,k*3171.)));
    }
    c+=gold*.19*exp(-d*4.);
    c*=1.1-.19*dot(p,p);
    fragColor=vec4(linearToSrgb(tonemapACES(c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
