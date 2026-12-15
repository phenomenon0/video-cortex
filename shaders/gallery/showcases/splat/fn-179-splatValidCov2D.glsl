#version 300 es
// bool splatValidCov2D(vec3 cov2D, float maxVarPx) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-179-splatValidCov2D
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
// Foxfire | low angle, beneath the lamellae
// @render time=1.2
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

// ---- shader-skills library: splat ----
// Eigenvalues (lambdaMax, lambdaMin) of a symmetric 2x2 covariance stored as vec3(xx, xy, yy). Uses the sum-of-squares discriminant to avoid catastrophic cancellation when eigenvalues are close.
vec2 splatEigenvalues2D(vec3 cov2D) {
    float mid = 0.5 * (cov2D.x + cov2D.z);
    float halfDiff = 0.5 * (cov2D.x - cov2D.z);
    float rad = sqrt(max(halfDiff * halfDiff + cov2D.y * cov2D.y, 0.0));
    return vec2(mid + rad, mid - rad);
}
// Validate that a projected 2x2 covariance has finite entries, strictly positive eigenvalues, and major variance at most `maxVarPx` (guarding against near-plane giant-quad blowups).
bool splatValidCov2D(vec3 cov2D, float maxVarPx) {
    if (isnan(cov2D.x) || isnan(cov2D.y) || isnan(cov2D.z) ||
        isinf(cov2D.x) || isinf(cov2D.y) || isinf(cov2D.z)) {
        return false;
    }
    vec2 lam = splatEigenvalues2D(cov2D);
    return lam.x > 0.0 && lam.y > 0.0 && lam.x <= maxVarPx;
}
// Evaluate the 2D elliptical Gaussian weight at `pixelOffsetPx = fragPx - centerPx` for `conic` = inv(cov2D). Smoothly tapers to 0 at 3 sigma (Mahalanobis^2 = 9) to avoid hard bounding-ellipse rings.
float splatEval2D(vec2 pixelOffsetPx, vec3 conic) {
    float q = conic.x * pixelOffsetPx.x * pixelOffsetPx.x
            + 2.0 * conic.y * pixelOffsetPx.x * pixelOffsetPx.y
            + conic.z * pixelOffsetPx.y * pixelOffsetPx.y;
    if (q < 0.0 || q >= 9.0) return 0.0;
    return exp(-0.5 * q) * (1.0 - smoothstep(6.25, 9.0, q));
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
const float TAU_L=6.283185307;
const float MAX_SIGMA=8.0; // standard deviation at 540p
float px, phase;
float bell(float x){return exp(-x*x);}
float edge(float d){return 1.0-smoothstep(-px,px,d);}
float sq(float x){return x*x;}
vec3 woodland(vec2 p){
    float m=fbm(p*3.6,4);
    float shafts=valueNoise(vec2(11.0*p.x-3.0*p.y+m,1.0+p.y));
    float key=bell(length((p-vec2(-.64,.46))*vec2(1.8,1.6)));
    vec3 c=vec3(.011,.062,.081)*(.18+shafts*1.4)*(.7+.6*p.y+m)*(.45+key*3.0);
    for(int i=0;i<58;i++){
        vec3 r=hash33(vec3(float(i),22,4));
        vec2 center=(r.xy-.5)*vec2(2,1.3)+.003*sin(phase+r.xy*5.0);
        float d=length(p-center);
        float radius=.013+.102*sq(r.z);
        float blur=.008+.018*r.y;
        c+=mix(vec3(.22,.46,.43),vec3(.47,.51,.24),r.x)*r.z*r.z*
           (.026+key*.49)*smoothstep(-.42,.42,p.y)*(1.0-smoothstep(radius-blur,radius+blur,d));
    }
    return max(c,vec3(.0005));
}
float ground(float x){
    return -.325-.068*x+.105*fbm(vec2(x*4.8,17),5);
}
// The local cap cross section is sampled at the same x on both skins.
// At the silhouette their heights meet. Thin ribs terminate at the rolled lip.
void fruit(inout vec3 c,vec2 p,vec2 base,float w,float tilt,float h,float id){
    vec2 q=(p-base)/w;
    q.y-=tilt*q.x;
    float X=q.x;
    float s=-q.y/h;
    float pulse=.94+.105*sin(phase+id);
    vec3 light=vec3(1,.225,.033)*pulse;
    float halo=bell(length(q*vec2(1.28,2.8)));
    c+=light*.28*halo;
    if(abs(X)>1.11 || q.y>.73 || s>1.28)return;
    float n=fbm(q*6.0+id,4);
    float grit=fbm(q*53.0,3);
    float side=1.0;
    float chord=sqrt(max(.0,side*side-X*X));
    float fold=.017*sin(9.0*X+id)+.012*sin(18.0*X+2.1)+.005*sin(43.0*X);
    float apex=.49*chord*(1.0+.17*chord-.16*X)+.018*n+.005*grit;
    float back=chord*(.30+fold+.024*n);
    float front=-chord*(.31+.029*sin(8.0*X)+.017*n+.004*grit);
    float lip=.009+.014*chord;
    float u=acos(clamp(X,-1.0,1.0));
    float pleat=sin(103.0*u+1.6*n);
    float topDist=(apex-q.y)*max(.22,chord);
    float band=(q.y-back)/max(.001,apex-back);
    float ridges=pleat*.45+grit+.3*sin(179.0*u+2.0*n);
    float lobe=bell((X+.55+.09*band)*3.3);
    vec3 skin=mix(vec3(.17,.012,.002),vec3(.77,.082,.008),clamp(.58-.52*X+n+.24*grit,0.0,1.0));
    skin*=.63+.26*band+.18*ridges;
    skin+=light*(.1+.6*bell((band-.02)*5.0))*(1.0+.34*ridges);
    skin+=vec3(.65,.85,1)*lobe*(.21+1.4*bell((band-.75+n*.17+grit*.18)*9.0))*
        max(0.0,.42+grit*1.7+pleat*.21);
    skin+=vec3(1.6,.92,.36)*bell(topDist*105.0)*(.65-.4*X);
    // Light raised scales on the cuticle, with a shaded lower edge.
    vec2 cell=vec2(22.0*X,29.0*(q.y-.35*apex))+n;
    vec3 speck=hash33(vec3(floor(cell),id));
    vec2 spot=fract(cell)-.5-.61*(speck.xy-.5);
    float rad=.015+.14*sq(speck.z);
    skin*=1.0-.48*edge((length(spot+vec2(.0,.09))-rad)*w/36.0);
    skin+=vec3(1.1,.54,.19)*speck.z*edge((length(spot)-rad)*w/36.0);
    float outside=abs(X)-side;
    c=mix(c,max(skin,vec3(0)),edge(w*max(outside,max(-topDist,front-q.y))));
    float Y=q.y/max(.15,q.y>0.0 ? back/max(chord,.01) : -front/max(chord,.01));
    float r=length(vec2(X,Y));
    float ang=atan(Y,X+.000001);
    float curve=ang*9.0+(.43*n+.39*sin(ang*7.0))*(1.0-r)+.055*sin(ang*17.0);
    float rib=curve*6.0/TAU_L;
    float idx=mod(floor(rib),54.0);
    float rnd=hash12(vec2(idx,id));
    float blade=abs(fract(rib)-.5);

    float splitter=smoothstep(.42+.31*rnd,.55+.31*rnd,r);
    float ribWidth=min(.255,.074+px*5.0/(w*max(r,.14)));
    float fins=bell(blade/ribWidth)+splitter*.83*bell((.5-blade)/ribWidth);
    float depth=.125+1.18*smoothstep(.09,.94,r);
    vec3 gills=(vec3(.155,.017,.002)+light*(.24+fins*2.3+.41*rnd+.4*grit))*depth;
    gills+=vec3(1,.67,.25)*fins*sq(r)*1.2;
    gills*=1.0-.52*bell((r-.94)*33.0);
    gills*=.78+.20*sin(ang*3.0+r*4.0)+.08*sin(ang*17.0+3.0*n)+.15*n;
    gills+=vec3(.46,.077,.006)*bell((X+.6)*4.0);
    float hem=min(back-q.y,q.y-front)*max(.15,chord);
    gills=mix(gills,vec3(2.5,1.16,.32)*(.91+.24*ridges),edge(w*(hem-lip)));
    c=mix(c,gills,edge(w*max(outside,-hem)));
    // Fluted stipe. The root flares into the substrate, the collar into the cap.
    float bend=(id<1.0 ? .16 : -.21);
    float x=X-bend*s*s+.079*sin(4.3*s)+.012*n;
    float a=.073+.048*s*s+.103*exp(-max(s,0.0)*13.0)+.036*smoothstep(.72,1.03,s);
    float t=clamp(x/a,-1.0,1.0);
    float v=asin(t)+.085*n+.022*grit;
    float strands=fbm(vec2(v*19.0,s*7.0),4);
    float grain=sin(57.0*v+3.0*strands);
    float filament=.81+.66*strands+.18*grain+.26*grit;
    float rim=pow(abs(t),5.0);
    vec3 stem=vec3(.56,.21,.061)*(.58-.4*t+rim)*filament;
    stem+=vec3(.9,.66,.32)*bell((t+.5+.24*n)*3.0)*filament;
    stem+=light*(rim+.5)*exp(-6.0*max(s,0.0));
    stem*=pulse*exp(-2.65*max(s,0.0))*(.14+.86*smoothstep(-.05,.17,s));
    stem+=vec3(.13,.23,.21)*rim*(.5-.5*t)*filament;
    stem*=smoothstep(-.045,.14,p.y-ground(p.x));
    float collar=-s-.031+.036*t*t+.012*strands;
    c=mix(c,max(stem,vec3(0)),edge(w*max(abs(x)-a,collar)));
}
// A bead reflects the broad sky above and focuses warm light in its foot.
void dew(inout vec3 c,vec2 p,vec2 center,float radius){
    vec2 q=(p-center)/radius;
    float d=length(q);
    if(d>1.5)return;
    float nz=sqrt(max(0.0,1.0-d*d));
    vec3 bead=c*(.19+.21*nz)+vec3(.024,.052,.063);
    bead+=vec3(.43,.64,.59)*pow(1.0-nz,2.0);
    bead+=vec3(2.9,1.32,.23)*bell((q.y+.61+.46*q.x*q.x)*5.0)*bell((q.x-.15)*1.9);
    bead+=vec3(7.0,8.0,7.0)*bell(length((q-vec2(-.36,.52))*vec2(4.1,6.4)));
    bead+=vec3(2.8,1.7,.51)*bell(length(q-vec2(.63,.34))*9.0);
    c=mix(c,bead,edge((d-1.0)*radius));
}
void moss(inout vec3 c,vec2 p){
    if(p.y>-.105)return;
    float y=p.y-ground(p.x);
    float contact=bell((p.x+.095)*13.0)+bell((p.x-.358)*19.0);
    float spill=(.94+.105*sin(phase))*bell((p.x+.2)*4.5)
                   +1.4*(.94+.105*sin(phase+2.0))*bell((p.x-.39)*5.0);
    vec3 rock=vec3(.029,.035,.016)*(.65+fbm(p*76.0,4))*exp(min(0.0,y*12.0));
    c=mix(c,rock,edge(y));
    // Staggered tufts with tapered lanceolate leaves.
    for(int j=0;j<7;j++){
        float row=float(j);
        float pitch=.016+.001*row;
        float bin=floor(p.x/pitch);
        for(int k=-1;k<=1;k++){
            float key=bin+float(k);
            vec3 seed=hash33(vec3(key,row,4));
            float x0=(key+.21+.58*seed.x)*pitch;
            float root=ground(x0)-.019*row-.014*seed.z;
            float tall=.024+.074*sq(seed.y);
            float z=(p.y-root)/tall;
            if(seed.x>.86 && row<3.0 && seed.y>.38){
                vec2 tip=vec2(x0+.047*(seed.z-.5)+.004*sin(4.0+seed.x*6.0),root+tall);
                dew(c,p,tip,.002+.004*seed.y);
            }
            if(z<0.0 || z>1.0)continue;
            float dx=p.x-x0-.047*(seed.z-.5)*z*z-.004*sin(z*4.0+seed.x*6.0);
            float side=sign(dx);
            float nodes=3.0+floor(4.0*seed.z);
            float node=z*nodes-abs(dx)*83.0+.21*side;
            float blade=fract(node);
            float span=(.001+.012*sqrt(1.0-z))*(.64+.36*seed.x);
            float u=abs(dx)/span;
            float dist=max((abs(blade-.5)-.33*sqrt(max(0.0,1.0-u*u)))*tall/nodes,abs(dx)-span);
            dist=min(dist,abs(dx)-.0012*(1.0-z));
            vec3 shade=mix(vec3(.039,.096,.014),vec3(.27,.31,.036),seed.x);
            shade*=.38+.67*spill;
            shade+=vec3(.44,.52,.18)*bell((blade-.74)*6.0)*(.55-.45*side);
            shade*=pow(z,1.35)*(.86+.42*side)*exp(-row*.36)*(1.0-.8*contact);
            c=mix(c,shade,edge(dist));
        }
    }
}
// Perspective and shutter stretch expressed in pixels. Fade into the
// rejection boundary so no surviving kernel pops as it approaches the eye.
vec3 spores(vec2 p){
    vec3 lum=vec3(0);
    float scale=iResolution.y/540.0;
    for(int i=0;i<180;i++){
        vec3 seed=hash33(vec3(float(i),1,12));
        float age=fract(phase/TAU_L+seed.y);
        float z=1.0-age*.995;
        bool small=i%4==0;
        float x=seed.x*2.0-1.0;
        vec2 start=small ? vec2(.39+.212*x,-.075-.04*x) : vec2(-.19+.35*x,.11+.05*x);
        float a=age*8.0+seed.z*TAU_L;
        vec2 drift=vec2(.23*seed.z,-.355+.215*seed.x);
        vec2 pos=start+age*drift+.031*vec2(sin(a)-sin(seed.z*TAU_L),cos(a)-cos(seed.z*TAU_L));
        vec2 center=pos/z;
        float sigma=(.43+.52*seed.z)*scale/z;
        vec2 v=(drift+.248*vec2(cos(a),-sin(a))+.995*center)*1.37*scale/z;
        vec3 C=sigma*sigma*vec3(1,0,1)+vec3(v.x*v.x,v.x*v.y,v.y*v.y);
        float limit=MAX_SIGMA*scale;
        if(!splatValidCov2D(C,limit*limit)) continue;
        vec2 d=(p-center)*iResolution.y;
        if(dot(d,d)>81.0*limit*limit)continue;
        vec3 K=C.zyx*vec3(1,-1,1)/(C.x*C.z-C.y*C.y);
        float f=smoothstep(.0,.17,age)*(1.0-smoothstep(.47,1.0,(sigma*sigma+dot(v,v))/sq(limit)));
        lum+=vec3(4.1,2.2,.56)*f*(.15+seed.z)*pow(z,1.35)*(splatEval2D(d,K)+.028*splatEval2D(.34*d,K));
    }
    return lum;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(fragCoord-.5*iResolution.xy)/iResolution.y;
    px=1.0/iResolution.y;
    phase=TAU_L*fract(iTime/3.0);
    vec3 c=woodland(p);
    vec3 sum=vec3(0);
    for(int j=0;j<4;j++){
        vec2 uv=p+(vec2(float(j%2),float(j/2))-.5)*px*.5;
        vec3 layer=c;
        fruit(layer,uv,vec2(.39,-.03),.245,-.19,1.46,2.0);
        fruit(layer,uv,vec2(-.19,.19),.402,.145,1.42,0.0);
        sum+=layer*.25;
    }
    c=sum;
    dew(c,p,vec2(-.431,.046),.014);
    dew(c,p,vec2(-.407,.049),.005);
    dew(c,p,vec2(.514,-.116),.008);
    moss(c,p);
    vec3 dust=spores(p);
    c+=dust;
    c*=1.25*exp(-.93*dot(p,p));
    if(DEBUG_MODE==5)c=dust;
    fragColor=vec4(linearToSrgb(tonemapAgX(max(vec3(0),c)))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
