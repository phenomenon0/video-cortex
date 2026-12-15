#version 300 es
// vec4 shBasisL1(vec3 d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-195-shBasisL1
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
// Strandline — Pecten, last wash
// @render time=0.12
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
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

// ---- shader-skills library: transfer ----
// Real orthonormal Spherical Harmonics basis for bands L=0 and L=1 (4 coefficients).
vec4 shBasisL1(vec3 d) {
    return vec4(0.28209479, 0.48860251 * d.y, 0.48860251 * d.z, 0.48860251 * d.x);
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
const float tilt=.76;
const mat2 localFrame=mat2(.8,-.6,.6,.8);
float t,px;
vec3 lamp,eye;
float squareS(float a){return a*a;}
float gaussS(float a){return exp(-a*a);}
float softPos(float x){return .5*(x+sqrt(x*x+.004));}
float cosineTransfer(vec3 n,vec3 l){
    vec4 w=shBasisL1(n)*vec4(3.14159265,vec3(2.0943951));
    return dot(w,shBasisL1(l));
}
vec3 lighting(vec3 n,float vis){
    float sun=softPos(cosineTransfer(n,lamp));
    float sky=softPos(cosineTransfer(n,normalize(vec3(-.2,.25,1.))));
    return vec3(3.2,2.22,1.44)*sun*vis+vec3(.30,.47,.69)*sky+.047;
}
vec2 shellSpace(vec2 p){return localFrame*p+vec2(1.08,.0);}
float az(vec2 q){return atan(q.y,max(.0001,q.x+.055));}
// Height, signed clearance inside outline, fractional age, primary rib.
vec4 shell(vec2 p){
    vec2 q=shellSpace(p);
    float a=az(q), r=length(q+vec2(.055,0));
    float b=abs(a);
    float span=2.12*cos(.966*a)+.029*sin(5.*a);
    float u=r/span;
    float phi=49.*a+.86*sin(6.*a)+.24*sin(17.*a)+.88*u*sin(4.*a)+.27*sin(3.*u+19.*a);
    float rib=.5+.5*cos(phi);
    float flute=rib*(.75+.25*rib);
    float tip=span-r+.047*(flute-.47)+.006*sin(163.*a);
    float side=(1.12+.048*sin(5.*r)+.026*sin(3.*a)-b)*r;
    float fan=min(min(tip,side),q.x+.01);
    // Unequal auricles, eroded notches and a rounded beak
    float v=abs(q.y), reach=.53+.064*tanh(11.*q.y);
    float back=q.x+.027-.22*v*v+.015*cos(13.*q.y);
    float ear=min(back,.337-q.x-.21*v+.043*sin(11.*q.y));
    ear=min(ear,reach-v-.61*abs(q.x-.11));
    float margin=max(max(fan,ear),.114-length(q-vec2(.037,.0)));
    float crown=.413*pow(max(0.,1.-squareS(min(1.,u))),.83)
              *smoothstep(-.33,.72,r)*smoothstep(-.06,.58,side);
    float ribs=(.072+.015*sin(27.*a))*flute*smoothstep(.08,1.04,r)*smoothstep(-.01,.21,side);
    float wing=(.052+.005*sin(78.*q.x+4.*sin(4.*q.y)))*smoothstep(-.02,.075,ear);
    float hump=.123*exp(-14.*q.x*q.x-58.*q.y*q.y);
    float h=max(hump+wing,crown+ribs);
    h=.024+.014*cos(q.y*7.+q.x*5.)+h*smoothstep(-.028,.068,margin);
    return vec4(h,margin,u,rib);
}
// Intersect an orthographic ray with relief and the thin outer wall.
vec2 rayXY(vec2 base,float z){return base+vec2(0,tilt*z);}
float castShell(vec2 base){
    if(abs(base.x)>1.36||base.y>1.21||base.y< -1.81)return 0.;
    float high=.55;
    for(int i=1;i<=48;i++){
        float low=.55*(1.-float(i)/48.);
        vec4 s=shell(rayXY(base,low));
        if(min(s.x-low,s.y)>=0.){
            for(int j=0;j<8;j++){
                float z=.5*(low+high);
                vec4 m=shell(rayXY(base,z));
                if(min(m.x-z,m.y)>0.)low=z;else high=z;
            }
            return low;
        }
        high=low;
    }
    return 0.;
}
float visibility(vec2 p,float z){
    float occ=0.;
    for(int i=1;i<=24;i++){
        float d=.009*float(i)+.0021*float(i*i);
        vec4 h=shell(p+d*lamp.xy);
        float w=.002+d*.115;
        occ=max(occ,smoothstep(-w,w,min(h.y,h.x-z-d*lamp.z-.006)));
    }
    return 1.-occ;
}
float age(vec2 q,vec4 s){
    float a=az(q);
    float band=s.z-.017*s.w*smoothstep(.13,.92,s.z)+.004*sin(27.*a+9.*s.z);
    return mix(.5*length(q),band,smoothstep(.02,.21,q.x-.42*abs(q.y)));
}
float surface(vec2 p){
    vec4 s=shell(p);
    vec2 q=shellSpace(p);
    float u=age(q,s),a=az(q);
    float fine=smoothstep(30.*px,104.*px,length(q))*smoothstep(.1,.39,q.x);
    float ring=296.*u+2.*sin(42.*u)+.43*sin(31.*a)+1.2*valueNoise(31.*p);
    return s.x+min(s.y,0.)*3.+.00145*sin(ring)+.00135*valueNoise(126.*p)+.0018*valueNoise(vec2(91.*u,1.))
        +fine*(.0017*sin(209.*a+sin(43.*a)+4.*u)+.0009*sin(353.*a+10.*u));
}
vec3 calcium(vec2 p,float z,vec4 s,float vis){
    vec2 e=vec2(max(.0017,.47*px),0);
    vec3 n=normalize(vec3(surface(p-e)-surface(p+e),surface(p-e.yx)-surface(p+e.yx),2.*e.x));
    vec2 q=shellSpace(p);
    float a=az(q),u=age(q,s);
    float patina=fbm(p*19.,3);
    float g=u+.009*patina;
    float fleck=valueNoise(vec2(37.*a,48.*g));
    float stain=.29*sin(23.*g+.7*sin(8.*a))+.2*sin(48.*g)+.58*valueNoise(vec2(7.*a,13.*g))+.26*fleck;
    float pigment=smoothstep(.26,.64,stain+.24*patina-.41*smoothstep(.83,.99,u));
    vec3 base=mix(vec3(.82,.53,.31),vec3(.36,.047,.012),pigment);
    base=mix(vec3(.34,.133,.065),base,smoothstep(.01,.31,q.x-.35*abs(q.y)));
    base*=.55+.34*valueNoise(vec2(g*119.,.7))+.28*patina+.18*fleck+.095*sin(292.*u+sin(57.*u)+valueNoise(p*43.))+.081*sin(226.*a+4.*u)*smoothstep(.4,1.,q.x);
    base*=.83+.27*valueNoise(127.*p)+.10*valueNoise(60.*p);
    float nh=max(0.,dot(n,normalize(lamp+eye)));
    vec3 c=base*lighting(n,vis);
    c+=vis*vec3(1.,.87,.75)*(.19*pow(nh,22.)+.84*pow(nh,89.));
    c+=vec3(.05,.1,.15)*pow(1.-clamp(dot(n,eye),0.,1.),3.);
    if(DEBUG_MODE==2)return .5+.5*n;
    if(DEBUG_MODE==6)return vec3(softPos(cosineTransfer(n,lamp)));
    return c;
}
vec3 beach(vec2 p,float vis,float margin,float wet){
    float g=fbm(5.*p,4);
    float grit=valueNoise(99.*p);
    vec3 n=normalize(vec3(.27*valueNoiseD(66.*p).yz,1.));
    vec3 base=mix(vec3(.016,.023,.033),vec3(.159,.124,.084),clamp(.39+g*.45+.43*(grit-.5),0.,1.));
    vec3 c=base*lighting(n,vis)*(1.-.45*wet);
    c+=wet*vec3(.06,.103,.15)*(.44+.33*g);
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 q=p*(10.+k*k*12.)+17.*k;
        vec2 id=floor(q);
        vec2 r=hash22(id);
        vec2 l=fract(q)-.5+.4*(r-.5);
        l.y*=1.45;
        float d=length(l);
        float rad=.068+.202*hash12(id+4.);
        if(r.y<.1+.24*k){
            vec3 sn=normalize(vec3(l/rad,sqrt(max(.001,1.-squareS(d/rad)))));
            c*=.66+.34*smoothstep(.66,1.55,length(l+.36*rad*lamp.xy)/rad);
            vec3 pebble=mix(vec3(.032,.029,.025),vec3(.27,.205,.154),r.x*r.x);
            c=mix(c,pebble*lighting(sn,vis),1.-smoothstep(.61,1.16,d/rad));
        }
    }
    return c*(.64+.36*smoothstep(0.,.034,-margin));
}
float tide(vec2 p){
    return p.x+.52*p.y-.99+.55*cos(t)+.135*fbm(p*3.+.32*sin(t),3);
}
vec3 scene(vec2 uv){
    vec2 base=uv*vec2(.92,1.34)+vec2(.116,-.08);
    float z=castShell(base);
    vec2 p=rayXY(base,z);
    vec4 s=shell(p);
    float vis=visibility(p,z);
    float front=tide(p);
    float wet=smoothstep(-.47,.1,front+.64*(1.-cos(t))+.15*sin(t));
    vec3 c;
    if(z>0.)c=calcium(p,z,s,vis);
    else c=beach(p,vis,s.y,wet);
    // The wave covers the low rim first. Surface ripples travel with the swash.
    if(DEBUG_MODE!=0)return z>0.?c:vec3(.035);
    vec2 waterXY=rayXY(base,.104*smoothstep(-.03,.59,tide(base)));
    vec2 drift=waterXY+vec2(.47*cos(t),.19*cos(t)+.09*sin(t));
    vec3 chop=simplexNoiseD(2.47*drift+vec2(.21*sin(t),.21*cos(t)));
    chop.yz*=.38;
    vec3 ripple=simplexNoiseD(7.4*drift+.24*chop.x);
    ripple.yz*=.38;
    float depth=(.104+.029*chop.x+.008*ripple.x)*smoothstep(-.03,.59,front)-z;
    float edge=min(front,depth*4.);
    float film=smoothstep(-.009,.017,edge);
    vec2 slope=.144*chop.yz+.065*ripple.yz+.028*gradientNoiseD(43.*drift).yz;
    slope+=.21*gaussS(edge/.042)*vec2(1.,.52);
    vec3 wn=normalize(vec3(-slope,1.));
    float glint=pow(max(0.,dot(wn,normalize(lamp+eye))),163.);
    float bounce=smoothstep(.31,.92,reflect(-eye,wn).z);
    vec3 water=c*vec3(.46,.71,.75)+mix(vec3(.24,.42,.49),vec3(.008,.068,.08),bounce)+vis*glint*2.3;
    float glaze=wet*(1.-film)*smoothstep(-.14,.08,front+.18*(1.-cos(t))-z*3.);
    c+=glaze*(vec3(.022,.052,.075)*(1.-bounce)+.46*glint*vis);
    c=mix(c,water,film);
    c+=vec3(.34,.46,.52)*gaussS(edge/.01)*smoothstep(-.009,.04,front);
    if(edge>-.024&&edge<.25){
        for(int j=0;j<2;j++){
            vec2 cell=drift*(18.+float(j)*17.);
            vec2 id=floor(cell),h=hash22(id);
            vec2 q=fract(cell)-.5+.48*(h-.5);
            float rad=.057+.18*hash12(id+7.);
            float mask=film*(1.-smoothstep(.025,.24,edge))*smoothstep(.07,.44,chop.x+.25*h.x+.06);
            c+=mask*(vec3(.48,.63,.72)*gaussS((length(q)-rad)/.063)+vec3(1.4)*gaussS(length(q-lamp.xy*rad*.73)/.082));
        }
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    t=6.2831853*fract(iTime/3.);
    lamp=normalize(vec3(-1.14*cos(t),.72+.21*sin(t),.74+.31*sin(t)));
    eye=normalize(vec3(0,-tilt,1));
    px=1.84/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 sampleColor=scene(uv);
        c+=.25*(DEBUG_MODE==0?tonemapAgX(1.13*sampleColor*exp(-.22*dot(uv,uv))):sampleColor);
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
