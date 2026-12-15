#version 300 es
// vec3 voronoiBorder(vec2 p, float jitter) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-058-voronoiBorder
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
// Last light | Physalis alkekengi
// @render time=0.25
// @variant DEBUG_MODE=5
#define DEBUG_MODE 0 // 5 front veins, ribs, surviving membrane

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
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
// 2D simplex noise with analytic gradient. Returns vec3(value, d/dx, d/dy). Sums three radial kernels (0.5 - r^2)^4 on a triangular lattice instead of blending four square-cell corners, so it has fewer axis-aligned artifacts than gradientNoise. rotation (radians) spins every lattice gradient: animating it gives flow noise that churns in place instead of sliding (Perlin and Neyret 2001). Scaled so |value| <= 1 exactly.
vec3 simplexNoiseD(vec2 p, float rotation) {
    const float SKEW = 0.36602540378;     // (sqrt(3) - 1) / 2: square lattice -> triangle lattice
    const float UNSKEW = 0.21132486541;   // (3 - sqrt(3)) / 6
    vec2 cell = floor(p + (p.x + p.y) * SKEW);
    vec2 d0 = p - cell + (cell.x + cell.y) * UNSKEW;
    vec2 o = (d0.x > d0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);   // which of the cell's two triangles holds p
    vec2 corners[3] = vec2[3](cell, cell + o, cell + 1.0);
    vec2 offsets[3] = vec2[3](d0, d0 - o + UNSKEW, d0 - 1.0 + 2.0 * UNSKEW);
    mat2 spin = rot2(rotation);
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 d = offsets[k];
        float t = max(0.5 - dot(d, d), 0.0);
        vec2 g = spin * latticeGradient(corners[k]);
        float gd = dot(g, d);
        float t3 = t * t * t;
        // value t^4 (g.d); gradient t^4 g - 8 t^3 (g.d) d
        sum += vec3(t3 * t * gd, t3 * t * g - 8.0 * t3 * gd * d);
    }
    return 99.2 * sum;   // 1 / max over the simplex of sum t^4 |d|
}
vec3 simplexNoiseD(vec2 p) { return simplexNoiseD(p, 0.0); }
// 2D simplex noise.
float simplexNoise(vec2 p) { return simplexNoiseD(p, 0.0).x; }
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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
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
const float VEIN = .041;       // half width, in cell units
const float SWAY = .071;
const float TWIST = .132;
const float KEY = 1.05;

float bell(float x){return exp(-x*x);}
vec3 hedge(vec2 uv,float t){
    vec2 q=uv+.023*vec2(sin(t),cos(t));
    vec2 sun=vec2(-1.16,.83);
    float n=fbm(rot2(.6)*q*vec2(1.3,2.8),3);
    vec3 c=vec3(.004,.019,.022)*exp(2.75*n);
    c+=vec3(.63,.31,.085)*exp(-2.68*length(q-sun)+1.4*n);
    for(int i=0;i<84;i++){
        float k=float(i);
        vec2 p=(hash22(vec2(i,47))-.5)*vec2(4.1,2.4);
        vec2 v=hash22(vec2(i,28));
        float r=.019+.19*v.x*v.x;
        float b=length(q-p+.021*sin(k+t))/r;
        float bokeh=(1.-smoothstep(.8,1.18,b))*(.69+.42*bell((b-.87)*7.));
        vec3 hue=mix(vec3(.28,.64,.65),vec3(1.,.7,.3),smoothstep(.1,1.,-p.x));
        c+=hue*bokeh*v.y*v.y*(.09+1.68*exp(-2.6*length(p-sun)));
    }
    // Out-of-focus crossing stems and leaves
    float stem=q.x+1.01-.53*q.y+.11*q.y*q.y;
    float shade=.81*bell(stem/.14)+.68*bell((stem-.59*q.y+.23)/.08);
    vec2 leaf=rot2(-.7)*(q-vec2(1.35,-.36));
    shade+=.95*bell(length(leaf*vec2(1.3,3.9)));
    c*=1.-min(.95,shade);
    return c+vec3(1.,.52,.21)*.18*bell(length(q-sun)*2.1);
}

float shell(float h){
    return .925*sqrt(max(0.,sin(3.14159265*h)*h))*(1.+.024*sin(13.*h));
}
float heightAt(float y){return clamp((y+.962)/1.73,0.,1.);}
float axisAt(float h){return .052*sin(5.8*h)*(1.-h)+.03*bell(h*8.);}
float twistAt(float h,float t){return .27*h+.09*sin(5.*h)+TWIST*sin(t-.7)*(1.-.5*h);}

// Chart fixed to the drying wall. Use distance across a vein for
// cylindrical highlights, and the site for local patches of papery skin.
vec4 tissue(float a,float h,float side,float aa,out vec3 masks){
    vec2 chart=vec2(a*(6.9+2.8*sin(h*3.14)),h*21.+side*43.);
    vec2 q=chart+.43*vec2(simplexNoise(.32*chart),simplexNoise(.34*chart+71.));
    q+=.09*vec2(simplexNoise(chart*1.38),simplexNoise(chart*1.45+7.));
    vec3 v=voronoiBorder(q,.86);
    float id=hash12(floor(q+v.yz));
    float age=fbm(chart*.24,4);
    float grain=valueNoise(chart*8.);
    float width=VEIN*(.68+.58*grain+.49*age);
    float d=v.x/max(.014,width);
    float strand=1.-smoothstep(width-aa,width+aa,v.x);
    float meridian=a*1.59155+.11+.046*sin(12.*h+2.*a)+.005*simplexNoise(chart);
    float u=fract(meridian)-.5;
    float w=(.016+.019*step(.5,fract(meridian*.5))+.041*pow(h,7.))*(.9+.2*grain);
    float rib=1.-smoothstep(w-.18*aa,w+.18*aa,abs(u));
    float decay=smoothstep(.18,.55,length(vec2(a*.62,(h-.69)*1.7)));
    float paper=decay*smoothstep(.21,.55,age+.16*id+.13*grain+.15*h-.12);
    float mesh=voronoiBorder(q*2.9,.82).x;
    float silk=(.05+.95*decay)*(1.-smoothstep(.01,.055+aa*2.,mesh))*smoothstep(-.19,.32,age+.21*h);
    float high=bell((u/w+.42)*3.);
    float edge=mix(.24+.82*bell((d-.45)*2.1),.21+.75*high+.26*bell(u/w*1.3),rib);
    float cover=max(rib,strand);
    float opacity=mix(.63*paper+.29*silk,1.,cover);
    masks=vec3(strand,rib,paper);
    vec3 pigment=mix(vec3(.66,.235,.043),vec3(1.,.77,.39),.54+.31*age+.21*grain);
    vec3 fiber=pigment*mix(.49+.54*silk,edge,cover)*(.56+.78*grain);
    return vec4(fiber,opacity);
}

// Find the exit point of a ray from the wax skin toward the sun.
float shadeAt(vec3 point,vec3 light,float t){
    float lo=0.,hi=1.38;
    for(int j=0;j<11;j++){
        float mid=.5*(lo+hi);
        vec3 s=point+mid*light;
        float h=heightAt(s.y);
        if(length(s.xz-vec2(axisAt(h),0.))<shell(h)) lo=mid;
        else hi=mid;
    }
    vec3 s=point+lo*light;
    float h=heightAt(s.y);
    float a=atan(s.x-axisAt(h),max(.0001,s.z))+twistAt(h,t);
    vec3 masks;
    float occ=tissue(a,h,1.,.063+lo*.21,masks).a;
    return 1.-.89*occ;
}

vec3 cherry(vec2 p,vec3 light,float t,vec3 bg,float px){
    vec2 b=(p-vec2(.003,.245))/vec2(.344,.359);
    b.x*=1.+.045*b.y+.01*sin(7.*b.y);
    float d=length(b);
    if(d>1.+px*4.)return bg;
    vec3 n=vec3(b,sqrt(max(0.,1.-d*d)));
    vec2 f=b*36.+n.z*5.;
    vec3 skin=valueNoiseD(f*1.95);
    float speck=smoothstep(.76,.97,skin.x);
    float blush=fbm(f*.18,4);
    vec3 point=vec3(p,n.z*.344);
    float vis=shadeAt(point,light,t);
    n=normalize(n+vec3(.014*skin.yz+.025*blush,0.));
    float cosine=dot(n,light);
    float sun=max(0.,cosine)*vis;
    float wrap=pow(max(0.,.5+.5*cosine),3.);
    float ao=1.-.87*smoothstep(.76,1.,b.y);
    vec3 flesh=mix(vec3(.62,.007,.0004),vec3(.91,.124,.003),clamp(.52+.6*blush+.28*b.y,0.,1.));
    flesh*=.94+.1*skin.x+.25*speck;
    vec3 c=flesh*(vec3(.058,.04,.04)+KEY*(1.72*sun+vec3(.64,.18,.014)*wrap));
    c+=vec3(.133,.012,.0006)*bell((b.y+.56)*2.9)*(.75+.2*blush);
    vec3 refl=reflect(vec3(0.,0.,-1.),n);
    float fres=pow(1.-clamp(n.z,0.,1.),4.);
    c+=vec3(.056,.119,.134)*fres*(.4+.6*n.x);
    c+=vec3(.036,.064,.081)*smoothstep(.23,.75,refl.y)*(.34+.65*vis);
    c+=vec3(1.,.85,.55)*vis*(.22*bell(length(refl-light)*3.)+10.*bell(length(refl-light)*10.));
    return mix(bg,c*ao,1.-smoothstep(1.-px*3.,1.+px*3.,d));
}

vec3 lantern(vec2 uv,float t,vec3 c,float px){
    float angle=-.60+SWAY*sin(t);
    vec2 p=rot2(angle)*(uv-vec2(-.18,.69))+vec2(0.,.768);
    vec3 light=normalize(vec3(rot2(angle)*vec2(-.84,.53),.41));
    float h=heightAt(p.y);
    float r=shell(h);
    float x=(p.x-axisAt(h))/max(r,.001);
    float stemX=p.x-.52*(p.y-.768)*(p.y-.768)-.002*simplexNoise(p*37.);
    float stemR=.026+.052*bell((p.y-.752)*20.)+.012*bell((p.y-.639)*40.);
    if(abs(stemX)<stemR+px && p.y>.48){
        float u=stemX/stemR;
        float grain=fbm(vec2(u*6.,p.y*21.),4);
        vec3 bark=vec3(.36,.153,.033)*(.36+.64*bell((u+.47)*2.8)+2.2*bell((u+.86)*9.))*exp(grain*1.5);
        c=mix(c,bark*(.23+.77*smoothstep(.57,.76,p.y)),1.-smoothstep(stemR-px,stemR+px,abs(stemX)));
    }
    if(abs(x)>=1. || r<.001)return c;
    float z=sqrt(max(0.,1.-x*x));
    float slope=(shell(h+.001)-shell(h-.001))/.00346;
    float twist=twistAt(h,t);
    for(int i=0;i<2;i++){
        float side=float(i);
        float a=asin(x)+mix(-twist,twist,side);
        vec3 masks;
        float aa=min(.24,px*(12.+5./max(.13,z)));
        vec4 wall=tissue(a,h,side,aa+.034*(1.-side),masks);
        vec3 n=normalize(vec3(x,-slope,z*(2.*side-1.)));
        vec3 pos=vec3(p,z*r*(2.*side-1.));
        vec3 delta=vec3(.003,.245,0.)-pos;
        float shadow=smoothstep(.29,.42,length(delta-light*max(0.,dot(delta,light))));
        float lit=max(0.,dot(n,light));
        float rim=pow(1.-abs(n.z),3.);
        float power=.077+.095*side+.73*rim+KEY*shadow*(3.15*lit*lit+.51*rim+.24*lit);
        vec3 fiber=wall.rgb*power*mix(.39,1.,side);
        fiber+=vec3(.13,.017,.002)*bell(length(delta)*2.);
        // Tangential view through the bundled fibers around the silhouette
        float rimAlpha=.72*bell(z*6.)+.52*bell(r*18.);
        c=mix(c,fiber,max(wall.a,min(1.,rimAlpha)));
        if(i==0)c=cherry(p,light,t,c,px);
#if DEBUG_MODE == 5
        if(i==1)c=masks;
#endif
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 garden=hedge(uv,t);
    vec3 c=vec3(0.);
    for(int i=0;i<9;i++){
        vec2 offset=vec2(i%3,i/3)-1.;
        vec2 q=uv+offset*(.666667/iResolution.y);
        vec3 sampleColor=lantern(q,t,garden,.53/iResolution.y);
        c+=tonemapAgX(sampleColor*(1.23-.15*dot(q,q)));
    }
    fragColor=vec4(linearToSrgb(c/9.)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
