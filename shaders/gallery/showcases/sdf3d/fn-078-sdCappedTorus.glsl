#version 300 es
// float sdCappedTorus(vec3 p, vec2 sc, float ra, float rb) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-078-sdCappedTorus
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
// Understory | scarlet-legged millipede
// @render time=0.65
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
// Partial torus (arc) in the XY plane, symmetric about +Y. sc = vec2(sin, cos) of the half-aperture angle, ra = major radius, rb = tube radius.
float sdCappedTorus(vec3 p, vec2 sc, float ra, float rb) {
    p.x = abs(p.x);
    float k = (sc.y * p.x > sc.x * p.y) ? dot(p.xy, sc) : length(p.xy);
    return sqrt(max(dot(p, p) + ra * ra - 2.0 * ra * k, 0.0)) - rb;
}
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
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
const float pitch=0.136;
float phase, aperture, radius;
vec2 sc;
vec3 headFrame(vec3 p){
    return vec3(dot(p.xy,sc)-radius,dot(p.xy,vec2(sc.y,-sc.x)),p.z);
}
float feeler(vec3 h,float side){
    vec3 a=vec3(side*0.088,0.14,0.03);
    vec3 b=a+vec3(side*0.085,0.165,0.05+0.035*sin(phase*2.+side));
    vec3 c=b+vec3(side*(0.10+0.066*sin(phase+side)),0.16,-0.10+0.055*cos(phase*2.+side));
    float joint=length(h-b)-0.018;
    float root=sdCapsule(h,a,mix(a,b,0.35),0.021);
    float club=sdCapsule(h,mix(b,c,0.81),c,0.017);
    return min(min(root,joint),min(sdCapsule(h,a,b,0.014),min(sdCapsule(h,b,c,0.010),club)));
}
// Use accumulated arc length so the plates stay registered during flexion.
float arcPos(vec3 p){
    return atan(p.x,p.y+0.000001)*radius;
}
float seam(vec3 p){
    return arcPos(p)/pitch+0.62*p.z+0.055*sin(17.*p.z+2.*p.x);
}
vec2 map(vec3 p){
    float body=sdCappedTorus(p,sc,radius,0.193);
    float s=arcPos(p);
    float f=fract(seam(p)+0.5)-0.5;
    float end=smoothstep(1.94,2.17,abs(s));
    body+=mix(0.009*f+0.013*smoothstep(0.27,0.50,abs(f))-0.004*cos(6.283*f),s<0.?0.024:-0.004,end);
    vec2 d=vec2(body,1);
    vec3 h=headFrame(p);
    float ant=min(feeler(h,1.),feeler(h,-1.));
    if(ant<d.x)d=vec2(ant,3);
    float eye=length(vec3(abs(h.x)-0.145,h.y-0.121,h.z-0.076))-0.039;
    if(eye<d.x)d=vec2(eye,4);
    // Paired palps and a chitinous upper lip under the antenna roots.
    vec3 jaw=vec3(abs(h.x),h.yz);
    float mouth=min(sdCapsule(jaw,vec3(0.078,0.157,-0.042),vec3(0.038,0.206,-0.08),0.026),
                    sdCapsule(jaw,vec3(0.038,0.206,-0.08),vec3(0.019,0.221,-0.057),0.012));
    if(mouth<d.x)d=vec2(mouth,5);
    float i=clamp(floor(s/pitch+0.5),-15.,15.);
    float x=length(p.xy)-radius;
    vec3 q=vec3(abs(x),s-pitch*i,p.z);
    float gait=sin(phase*3.-i*0.74+sign(x));
    float rise=max(0.,cos(phase*3.-i*0.74+sign(x)));
    vec3 k=vec3(0.223+0.014*sin(1.7*i),0.009*gait,-0.10+0.014*rise);
    vec3 ankle=vec3(0.272,0.028*gait,-0.219+0.046*rise);
    vec3 toe=ankle+vec3(0.049,-0.008,-0.021);
    float leg=min(sdCapsule(q,vec3(0.104,-0.016,-0.12),k,0.023),
              min(sdCapsule(q,k,ankle,0.015),sdCapsule(q,ankle,toe,0.010)));
    leg=min(leg,length(q-k)-0.026);
    // Bound the angular stretch on the inside of the bend.
    leg=max(leg*0.66,max(abs(s)-2.125,abs(x)-0.35));
    if(leg<d.x)d=vec2(leg,2);
    return d;
}
float sat(float x){return clamp(x,0.,1.);}
float visibility(vec3 p,vec3 l){
    float t=0.009,r=1.;
    for(int j=0;j<38;j++){
        float d=map(p+l*t).x;
        r=min(r,5.2*d/t);
        t+=max(0.004,0.83*d);
        if(r<0.01||t>1.32)break;
    }
    return smoothstep(0.,1.,r);
}
// Difference between the nearest two cell distances picks out fine areoles.
float cells(vec2 p){
    vec2 id=floor(p), f=fract(p);
    vec2 m=vec2(5);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=vec2(i,j);
        vec2 v=k+0.16+0.68*hash22(id+k)-f;
        float d=dot(v,v);
        m=vec2(min(m.x,d),min(m.y,max(m.x,d)));
    }
    return sqrt(m.y)-sqrt(m.x);
}
vec3 tissue(vec2 p){
    float y=p.y+0.56-0.095*p.x*p.x;
    float a=abs(y);
    float x=p.x-0.83*a-0.18*a*a+0.085*fbm(p*2.,3);
    float side=abs(fract(x*2.35+0.5+0.22*sign(y))-0.5);
    float rib=exp(-a*28.);
    float vein=exp(-side*22.)*exp(-0.67*a);
    float network=exp(-cells(vec2(x*8.,a*11.)+fbm(p*9.,3))*11.);
    float dust=fbm(p*47.,3);
    return vec3(0.028*rib+0.009*vein+0.0016*network+0.0019*dust+0.008*fbm(p*6.,3),
                0.8*rib+0.61*vein+0.18*network, dust);
}
vec3 leafLight(vec3 p,vec3 rd,vec3 l,float vis){
    vec2 v=p.xy;
    vec3 tex=tissue(v);
    vec2 e=vec2(0.004,0);
    vec3 n=normalize(vec3(tex.x-tissue(v+e.xy).x,tex.x-tissue(v+e.yx).x,e.x));
    float cloud=fbm(v*1.7,5);
    float pool=0.15+1.05*smoothstep(-0.26,0.45,cloud+0.16*v.y);
    float ao=smoothstep(-0.025,0.39,sdCappedTorus(p,sc,radius,0.193));
    vec3 pigment=mix(vec3(0.008,0.051,0.023),vec3(0.23,0.34,0.033),sat(tex.y+0.14+0.44*cloud+0.12*tex.z));
    vec3 c=pigment*(vec3(0.13,0.24,0.31)*(0.24+ao)+pool*vis*(0.34+sat(dot(n,l))));
    c+=vec3(0.072,0.14,0.15)*pow(sat(dot(reflect(rd,n),l)),12.)*vis*pool;
    return c;
}
// Shallow spherical caps on the lamina. Trace the exposed half only.
// The small footprint permits a single nearby bead per dispersed cell.
vec3 dew(vec3 base,vec3 p,vec3 rd,vec3 l,float vis){
    vec2 id=floor(p.xy*2.6);
    vec2 center=(id+0.29+0.42*hash22(id+17.))/2.6;
    if(length(center)>0.43 && length(center)<1.53)return base;
    float size=0.012+0.058*pow(hash12(id+123.),3.);
    vec3 v=vec3(p.xy-center,0.25*size)/size;
    float b=dot(v,rd);
    float disc=b*b-dot(v,v)+1.;

    base*=1.-0.47*(1.-smoothstep(0.7,1.65,length(v.xy+0.32*l.xy)))*vis;
    if(disc<=0.||b+sqrt(disc)<0.)return base;
    vec3 n=v-rd*(b+sqrt(disc));
    float fres=0.022+0.978*pow(1.-sat(-dot(n,rd)),5.);
    vec3 r=reflect(rd,n);
    vec3 water=base*(0.68+2.6*pow(sat(dot(-n,l)*0.5+0.5),4.));
    water+=vis*vec3(0.19,0.32,0.09)*exp(-6.*dot(v.xy+0.43*l.xy,v.xy+0.43*l.xy));
    water=mix(water,vec3(0.33,0.47,0.6)*max(0.08,r.z),fres);
    return water+vis*vec3(4.4,4.3,3.8)*pow(sat(dot(r,l)),48.);
}
vec3 study(vec2 uv){
    vec3 rd=normalize(vec3(0,0.94,-1));
    vec3 ro=vec3(1,0,0)*uv.x+cross(rd,vec3(-1,0,0))*uv.y-rd*2.5;
    ro.xy+=vec2(0.00,-0.075);
    mat2 roll=mat2(0.60,-0.80,0.80,0.60);
    ro.xy=roll*ro.xy; rd.xy=roll*rd.xy;
    vec3 l=normalize(vec3(0.23,1.0,0.86));
    float floorT=(-0.25-ro.z)/rd.z;
    vec3 hit=raymarch(ro,rd,(0.225-ro.z)/rd.z,floorT,0.68);
    bool leaf=hit.x<0.;
    vec3 p=ro+rd*(leaf?floorT:hit.x);
    vec3 n=leaf?vec3(0,0,1):calcNormal(p,0.0015);
    if(DEBUG_MODE==2)return n*0.5+0.5;
    float vis=visibility(p+n*0.003,l);
    vec3 c;
    if(leaf){
        c=leafLight(p,rd,l,vis);
        // Keep the path of the moving feet clear.
        c=dew(c,p,rd,l,vis);
    }
    else{
        float s=arcPos(p);
        float f=fract(seam(p)+0.5)-0.5;
        float ao=sat((p.z+0.25)*3.7+0.16);
        float x=length(p.xy)-radius;
        vec2 st=vec2(s,p.z-0.41*x);
        float mottling=fbm(st*39.,3);
        float grit=fbm(st*vec2(42,124),2);
        float rim=1.-sat(-dot(n,rd));
        vec3 pigment=vec3(0.008,0.018,0.024);
        float shine=1.;
        if(hit.y==1.){
            float stripe=f+0.046*mottling;
            float mask=1.-smoothstep(1.96,2.14,abs(s));
            float fleck=1.-smoothstep(0.07,0.17,abs(f+0.17)+abs(p.z-0.106)*4.);
            float band=smoothstep(0.20,0.255,stripe)*(1.-smoothstep(0.36,0.41,stripe));
            pigment=mix(pigment,vec3(1.12,0.24,0.015),max(fleck,band)*mask);
            pigment+=vec3(0.15,0.013,0.003)*smoothstep(2.11,2.29,s);
            pigment*=1.+0.48*mottling+0.22*grit;
            ao*=1.-0.6*mask*smoothstep(0.32,0.49,abs(f));
            vec3 tangent=vec3(p.y,-p.x,0);
            n=normalize(n+0.048*grit*cross(n,tangent)+0.03*mottling*tangent);
        }else if(hit.y==2.){
            pigment=vec3(0.92,0.092,0.008)*(0.5+smoothstep(-0.23,-0.11,p.z));
            float joint=1.-smoothstep(0.004,0.015,abs(p.z+0.173));
            pigment*=1.-0.45*joint;
            shine=0.76;
        }else if(hit.y==3.){
            vec3 h=headFrame(p);
            pigment=vec3(0.24,0.049,0.008)*(0.68+0.32*sin(171.*length(h)));
        }else if(hit.y==5.)pigment=vec3(0.31,0.048,0.007);
        else pigment=vec3(0.001);
        vec3 r=reflect(rd,n);
        vec3 key=vec3(3.1,2.45,1.68);
        c=pigment*(vec3(0.25,0.36,0.48)*ao + vec3(0.34,0.22,0.13)*sat(dot(n,normalize(vec3(-1.,-1.,0.2))))+key*sat(dot(n,l))*vis);
        vec3 sky=normalize(vec3(-0.56,0.33,0.94));
        vec3 edge=normalize(vec3(1.,-0.8,0.42));
        float soft=pow(sat(dot(r,sky)),9.);
        vec3 spec=key*vis*(0.6*pow(sat(dot(l,r)),38.)+2.6*pow(sat(dot(l,r)),190.));
        spec+=vec3(0.28,0.48,0.68)*(soft+1.7*pow(sat(dot(r,sky)),70.));
        spec+=vec3(0.91,0.57,0.19)*pow(sat(dot(edge,r)),24.);
        spec+=vec3(0.31,0.59,0.87)*pow(sat(dot(r,normalize(vec3(-1.,-0.6,0.34)))),34.);
        c+=shine*ao*(spec*(0.56+3.*rim*rim)+vec3(0.048,0.079,0.046)*rim);
    }
    return tonemapAgX(c*exp(-0.39*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    aperture=2.30+0.25*cos(phase);
    radius=2.18/aperture;
    sc=vec2(sin(aperture),cos(aperture));
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(-0.125,-0.375);
        if(i==1)sub=vec2(0.375,-0.125);
        if(i==2)sub=vec2(0.125,0.375);
        if(i==3)sub=vec2(-0.375,0.125);
        vec2 uv=(2.*(fragCoord+sub)-iResolution.xy)/iResolution.y;
        c+=study(uv*1.34)*0.25;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
