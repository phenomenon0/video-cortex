#version 300 es
// vec2 volumeBoxBounds(vec3 ro, vec3 rd, vec3 boxMin, vec3 boxMax, float tMax) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-255-volumeBoxBounds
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

// ---- shader-skills library: intersect ----
// Ray vs axis-aligned box centered at the origin with half-extents b (slab method). Returns vec2(tNear, tFar), or vec2(-1) on a miss. Works when the ray starts inside (tNear < 0 < tFar).
vec2 iBox(vec3 ro, vec3 rd, vec3 b) {
    // Parallel rays on a face are inside that slab. Avoid 0 * infinity at its boundary.
    bvec3 parallel = equal(rd, vec3(0.0));
    if (any(greaterThan(mix(vec3(0.0), abs(ro), parallel), b))) return vec2(-1.0);
    vec3 inv = 1.0 / mix(rd, vec3(1.0), parallel);
    vec3 lo = (-b - ro) * inv, hi = (b - ro) * inv;
    vec3 t1 = mix(min(lo, hi), vec3(-1e30), parallel);
    vec3 t2 = mix(max(lo, hi), vec3(1e30), parallel);
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(tN, tF);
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
// Clip a ray (ro, rd) to the axis-aligned box [boxMin, boxMax] and [0, tMax]. Returns vec2(tEnter, tExit), or vec2(-1.0) when the clipped interval is empty.
vec2 volumeBoxBounds(vec3 ro, vec3 rd, vec3 boxMin, vec3 boxMax, float tMax) {
    vec3 center = 0.5 * (boxMin + boxMax);
    vec3 halfExtents = max(0.5 * (boxMax - boxMin), vec3(1e-6));
    vec2 hit = iBox(ro - center, rd, halfExtents);
    if (hit.y < 0.0) return vec2(-1.0);
    float tEnter = max(hit.x, 0.0);
    float tExit = min(hit.y, tMax);
    if (tExit <= tEnter) return vec2(-1.0);
    return vec2(tEnter, tExit);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Winter crossing | Lofoten, blue hour
// @render time=1.2
const int STEPS=144;
const float ACTIVITY=1.0;
const float EXPOSURE=1.;
float phase;
bool waterRay;
float bell(float x){ return exp(-x*x); }

// A bent sheet of field-aligned filaments. Emission is optically thin.
// Integrate only the part of the ray in the upper atmosphere tile.
vec3 lights(vec3 ro,vec3 rd){
    vec2 span=volumeBoxBounds(ro,rd,vec3(-10,.84,2.3),vec3(10,6,8.2),20.);
    if(span.x<0.)return vec3(0);
    float ds=(span.y-span.x)/float(STEPS);
    vec3 sum=vec3(0);
    for(int i=0;i<STEPS;i++){
        vec3 p=ro+rd*(span.x+(float(i)+.5)*ds);
        float x=p.x+.12*p.y;
        float drift=.21*sin(phase+x*.77);
        float fold=sin(1.16*x+.6+drift);
        float z=4.95+1.48*fold+.38*sin(2.8*x+drift*2.)+.15*sin(5.1*x+.4*cos(phase));
        float d=p.z-z;
        float h=p.y-1.29-.19*sin(x*1.37-1.4)-.055*cos(phase-2.*x);
        float ray=valueNoise(vec2(26.*x+.8*sin(phase),p.z*1.3));
        float streak=valueNoise(vec2(7.*x+drift,p.z*.85));
        float pulse=.69+.40*cos(phase-2.3*x+streak);
        float energy=(.22+ray*ray+.84*streak*streak)*pulse;
        float band=(bell(d*6.)+.22*bell(d*2.2))*energy;
        vec3 c=mix(vec3(.025,1.,.48),vec3(.21,.22,1.),smoothstep(.18,1.25,h));
        c=mix(c,vec3(.94,.12,.58),smoothstep(.9,2.4,h));
        sum+=c*band*exp(-1.48*max(h,0.))*smoothstep(-.11,.14,h)*ds;
    }
    return sum*ACTIVITY*3.1;
}
vec3 stars(vec2 uv,float scale){
    vec2 q=uv*scale;
    vec2 id=floor(q);
    float a=hash12(id+43.);
    vec2 r=(fract(q)-.16-.68*hash22(id))/scale;
    float b=pow(a,53.);
    return mix(vec3(.45,.71,1.),vec3(1.,.72,.48),hash12(id))*
        b*(1.11*bell(length(r)*410.)+.06*b*bell(length(r)*123.));
}
// Slanted ribs break up the snowline on the valley walls.
float relief(vec2 p){
    float x=p.x+.32*p.y;
    float peak=max(.62-.91*abs(x+1.04),.42-.87*abs(x-1.26));
    peak=max(peak,max(.39-abs(x+.54),.31-.7*abs(x-.71)));
    peak=max(peak,.115+.1*sin(7.*x));
    float v=peak-.82*abs(p.y);
    vec2 q=p*4.8;
    float amp=.155;
    for(int i=0;i<8;i++){
        v-=amp*(abs(2.*valueNoise(q)-1.)-.36);
        q=mat2(1.82,1.04,-1.04,1.82)*q+1.2;
        amp*=.53;
    }
    return v;
}
vec3 mountain(vec2 uv,vec3 sky){
    if(uv.y>.85)return sky;
    float z=.94;
    for(int i=0;i<100;i++){
        float gap=uv.y-relief(vec2(uv.x,z));
        if(gap<.001){
            vec2 p=vec2(uv.x,z);
            float radius=waterRay?.012:.003;
            vec2 e=vec2(radius,0);
            vec3 n=normalize(vec3(relief(p-e)-relief(p+e),2.*radius,relief(p-e.yx)-relief(p+e.yx)));
            float snow=smoothstep(.33,.67,n.y+.24*fbm(p*75.,4)+.47*uv.y);
            vec3 l=normalize(vec3(.91,.53,-.28));
            float shade=1.;
            for(int j=1;j<10;j++){
                float t=.009*pow(1.57,float(j));
                shade=min(shade,smoothstep(-.18,.13,(uv.y+t*l.y-relief(p+t*l.xz))/t));
            }
            float key=max(0.,dot(n,l))*shade;
            vec3 stone=mix(vec3(.008,.014,.025),vec3(.11,.19,.29),snow);
            vec3 c=stone*(vec3(.15,.22,.34)+vec3(1.1,1.03,.97)*key);
            c+=vec3(.035,.067,.103)*exp(-3.4*max(z,0.));
            return c;
        }
        z-=max(.003,gap*.32);
        if(z<-.36)break;
    }
    return sky;
}
// The boathouse stands above the tide on piles. Coordinates here are
// angular offsets in the long lens image, y = 0 at the waterline.
vec3 building(vec2 p,vec3 c,float occupied){
    float gable=abs(p.x+.046);
    float ridge=.135-.18*(p.x+.046);
    float roof=min(.145-.82*gable,ridge);
    if(p.x>-.046)roof=max(roof,min(ridge,.133-.82*abs(p.x-.019)));
    float panel=.58+.42*valueNoise(vec2(floor(p.x*141.),2.));
    if(p.y>.022 && p.y<.094 && p.x>-.104 && p.x<.085){
        c=vec3(.123,.016,.006)*panel;
        if(p.x>.011)c*=.34;
        if(abs(p.x-.011)<.003 || p.x<-.099 || p.x>.081)c=vec3(.14,.14,.12);
        vec2 w=vec2(abs(p.x+.046)-.027,p.y-.061);
        if(abs(w.x)<.014 && abs(w.y)<.019){
            c=vec3(.24,.117,.051);
            if(abs(w.x)<.011 && abs(w.y)<.016){
                float sash=abs(w.x)<.0013 || abs(w.y)<.0016 ? .08:1.;
                c=vec3(6.,2.1,.39)*occupied*sash*(.76+.24*sin(w.x*460.));
            }
        }
        if(abs(p.x-.044)<.016 && p.y<.071)c=vec3(.007,.009,.012);
        if(abs(p.x-.067)<.006 && abs(p.y-.061)<.011)c=vec3(1.6,.49,.1)*occupied;
    }
    if(abs(p.x-.025)<.008 && p.y<.152 && p.y>.11)c=vec3(.016,.017,.023);
    if(p.x>-.115 && p.x<.095 && p.y>.086 && p.y<roof){
        c=vec3(.085,.014,.006)*panel;
        if(p.y>.092-.15*p.x && p.x>-.046 && p.y>.141-.82*gable)
            c=vec3(.125,.21,.28)*(.72+.28*valueNoise(p*115.));
        if(p.y>roof-.006 || abs(p.y-.145+.82*gable)<.005)c=vec3(.36,.44,.53);
        if(gable<.009 && abs(p.y-.109)<.009)c=vec3(1.7,.41,.07)*occupied;
    }
    return c+vec3(.24,.054,.006)*occupied*bell(length(p-vec2(-.046,.066))*17.);
}
vec3 coast(vec2 uv,vec3 c){
    if(uv.y>.35)return c;
    float x=uv.x;
    float rock=.026+.075*fbm(vec2(x*4.,1.7),7)+.13*smoothstep(.96,1.76,abs(x));
    rock*=smoothstep(.01,.48,abs(x-.65));
    if(x>.83 || x<-.65){
        for(int i=0;i<3;i++){
            float k=float(i);
            float id=floor(x*17.+k*.37);
            float dx=x-(id+.28+.44*hash12(vec2(id,k))-k*.37)/17.;
            float h=.043+.117*hash12(vec2(id,6.+k));
            float y=(uv.y-rock+.021)/h;
            // Drooping boughs, each tier offset about a leaning trunk.
            dx+=.007*y*(hash11(id)-.5);
            float tier=y*11.+abs(dx)*96.+hash11(id);
            float branch=fract(tier)*(.43+.57*valueNoise(vec2(dx*320.,y*35.)));
            branch+=.22*valueNoise(vec2(id+dx*95.,floor(tier)));
            if(y<1. && y>0. && abs(dx)<h*(1.-y)*(.08+.34*branch))
                c=vec3(.004,.011,.018)*(.59+k*.24+branch*.52);
        }
    }
    if(uv.y<rock)c=vec3(.007,.013,.02)*(.5+valueNoise(uv*116.))+
        vec3(.043,.067,.091)*smoothstep(rock-.018,rock,uv.y)*valueNoise(uv*54.);
    if(x>.22 && x<1.13){
        if(x>.305 && x<.98){
            if(uv.y<.024 && abs(fract(14.*x)-.5)<.069)c=vec3(.003,.004,.006);
            if(abs(uv.y-.022)<.006)c=vec3(.021,.014,.014);
            if(abs(uv.y-.028)<.002)c=vec3(.084,.094,.12);
            if(uv.y>.018 && uv.y<.031)c+=vec3(.57,.19,.038)*
                (bell((x-.58)*18.)+.75*bell((x-.377)*17.))*valueNoise(uv*121.);
        }
        c=building((uv-vec2(.881,.01))/.63,c,.063);
        c=building(uv-vec2(.626,.003),c,1.);
        if(abs(x-.377)<.003 && uv.y<.104)c=vec3(.011,.01,.008);
        float d=length(uv-vec2(.377,.102));
        c+=vec3(1.,.41,.1)*(8.*bell(d*188.)+.32*bell(d*31.)+.058*bell(d*11.));
    }
    return c;
}
vec3 fjord(vec2 uv,bool reflection){
    waterRay=reflection;
    vec3 rd=normalize(vec3(uv,1.86));
    vec3 col=vec3(.003,.006,.024)+vec3(.12,.19,.26)*exp(-4.*uv.y);
    col+=vec3(.32,.11,.047)*bell((uv.x-.72)*1.5)*bell(uv.y*3.6);
    if(!reflection)col+=stars(uv,36.)+stars(uv+3.,68.)*.3;
    float haze=fbm(uv*vec2(2.,15.)+vec2(.03*sin(phase),0.),6);
    col+=vec3(.09,.052,.04)*smoothstep(-.25,.46,haze)*bell((uv.y-.24)*6.);
    col+=lights(vec3(0),rd);
    return coast(uv,mountain(uv,col));
}
vec3 photograph(vec2 uv){
    uv.y+=.38;
    if(uv.y>0.)return fjord(uv,false);
    float depth=-uv.y;
    vec2 p=vec2(uv.x,4.)/(depth+.32);
    float ripple=fbm(p*vec2(4.,11.)+vec2(.42*sin(phase),.42*cos(phase)),4);
    float wave=sin(p.y*23.+phase+2.*ripple);
    uv.y=depth+smoothstep(0.,.035,depth)*(.013+.145*depth)*(ripple+.18*wave);
    uv.x+=ripple*.033;
    return fjord(uv,true)*(.64-.52*depth)+vec3(.003,.008,.014);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*mod(iTime,3.)/3.;
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 jitter=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+jitter)-iResolution.xy)/iResolution.y;
        sum+=tonemapACES(photograph(uv)*EXPOSURE/(1.+.19*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum*.25)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
