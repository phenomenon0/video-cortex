#version 300 es
// float sdPie(vec2 p, vec2 sc, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-117-sdPie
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

// ---- shader-skills library: sdf2d ----
// Pie slice (circular sector) of radius r, symmetric about +Y. sc = vec2(sin, cos) of the half-aperture, which may go up to pi (a full disk); past pi/2 the slice is concave.
float sdPie(vec2 p, vec2 sc, float r) {
    p.x = abs(p.x);
    float toArc = length(p) - r;
    float toEdge = length(p - sc * clamp(dot(p, sc), 0.0, r));   // straight edge from the center along sc
    float side = sign(sc.y * p.x - sc.x * p.y);                  // +1 beyond the aperture, -1 within it
    return max(toArc, toEdge * side);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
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
// Stillwater | a ginkgo in the first rain
// @render time=0.52
const float radius=1.24;
const float spread=1.235;
const vec2 impact=vec2(1.19,.34);
float bell(float x){return exp(-x*x);}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec2 localLeaf(vec2 uv,float t){
    vec2 p=spin(.31+.042*sin(t-.85))*(uv-vec2(-.19+.026*cos(t),-.325+.018*sin(t)));
    p.y/=.855+.012*sin(t-.9);
    p.y+=.037*p.x*sin(4.*p.x+t)+.046*sin(6.*p.x)*p.y;
    p.x+=.07*p.y*p.y;
    return p;
}
float blade(vec2 p){
    float a=atan(p.x,p.y+1e-7);
    float r=length(p);
    // Irregular lobes, splits and small bites at the margin.
    float rim=radius+.068*sin(6.*a)+.04*sin(14.*a)+.036*(valueNoise(vec2(43.*a,3.))-.5)
              +.014*valueNoise(vec2(138.*a,6.));
    rim-=.415*exp(-18.*abs(a-.025+.07*(r-1.)))+.143*exp(-40.*abs(a+.61))
        +.092*exp(-55.*abs(a-.79))+.054*exp(-72.*abs(a+.91));
    float h=spread-.3*(1.-r)+.042*sin(7.*r)+.019*sin(12.*r+2.*a);
    return sdPie(p,vec2(sin(h),cos(h)),rim);
}
float stalk(vec2 p){
    float u=clamp(-p.y,0.,.535);
    return length(vec2(p.x-.74*u*u,p.y+u))-.012-.017*bell(u/.12)-.007*bell((u-.53)/.025);
}
// A packet of capillary waves and a slower crossing swell distort the sky.
vec3 pool(vec2 uv,float t,float d,float shadow){
    vec2 v=(uv-impact)*vec2(1.,1.23);
    float r=length(v);
    float travel=.39*t;
    float wave=sin(63.*r-20.*t)*bell((r-travel)/.206)*smoothstep(0.,.19,t)
               *(1.-smoothstep(4.6,6.28,t))/(1.+2.*r);
    vec2 drift=vec2(cos(t),sin(t));
    vec2 slope=.048*valueNoiseD(spin(.73)*(uv*vec2(2.,5.))+.24*drift).yz
              +.017*valueNoiseD(spin(-.66)*(uv*vec2(6.,14.))-.24*drift).yz
              +.15*wave*v/max(.01,r);
    vec2 sky=uv+3.4*slope;
    float trees=fbm(spin(.72)*sky*vec2(2.5,1.6)+12.,4);
    float strip=sky.y+.33*sky.x+.52*(trees-.5);
    vec3 water=mix(vec3(.019,.037,.043),vec3(.11,.24,.29),smoothstep(-.1,1.08,strip));
    water+=vec3(.06,.11,.12)*bell((strip+.88)*5.)*trees;
    water+=vec3(1.,.68,.31)*bell(length(sky-vec2(-1.42,.58))*1.8)*smoothstep(.22,.72,trees);
    water+=vec3(3.,2.,.9)*bell(length(sky-vec2(-1.42,.58))*4.)*smoothstep(.42,.66,trees);
    water*=.22+.78*smoothstep(-.035,.108,shadow);
    water*=.56+.44*smoothstep(.0,.033,d);
    water+=vec3(.49,.72,.8)*bell((d-.009)*157.)*(.01+.69*smoothstep(.46,.79,trees));
    return water;
}
float pleat(float a,float r){
    return 16.*a+1.34*sin(5.*a+r)+.66*sin(9.*a-2.*r)+1.2*r;
}
vec3 tissue(vec2 p,float d,float t){
    float r=length(p),a=atan(p.x,p.y+1e-7);
    float f=pleat(a,r);
    float fluting=.52*sin(f)+.29*sin(2.32*f+.8*r)+.23*sin(39.*a-4.*r);
    vec2 across=vec2(cos(a),-sin(a));
    vec2 st=vec2(a*32.+.72*sin(7.*a+r)+.34*sin(15.*a-2.*r)+.21*r,r);
    float fib=valueNoise(st*vec2(4.8,10.));
    float spots=fbm(p*11.,4);
    float grit=valueNoise(p*186.);
    float aging=.48*spots+.23*fib+.29*valueNoise(p*57.);
    float edge=-d+.028*(aging-.5);
    float lesions=smoothstep(.78,.93,valueNoise(p*45.)+.16*(grit-.5))*smoothstep(.45,.69,spots);
    float dry=smoothstep(.64,.79,aging+.245*exp(-18.*max(0.,edge)));
    float gold=smoothstep(-.1,1.1,r*.91+.47*spots+.16*sin(4.*a)-.18);
    vec3 pigment=mix(vec3(.32,.28,.016),vec3(1.12,.54,.012),gold);
    pigment=mix(pigment,vec3(.72,.135,.006),smoothstep(.44,.89,spots+.22*gold+.21*exp(-8.*abs(d))));
    pigment=mix(pigment,vec3(.105,.023,.006),max(dry,lesions));
    // Successive ranks of veins grow visible as the fan expands.
    float veins=0.,ridge=0.;
    for(int i=0;i<3;i++){
        float k=exp2(float(i));
        float u=fract(st.x*k+.035*sin(st.y*8.+a*19.))-.5;
        float vis=smoothstep(.055*k,.24*k,r+.065*sin(11.*a));
        veins+=vis*bell(u/.115);
        ridge+=vis*bell((u-.12)/.14);
    }
    vec3 n=normalize(vec3(across*(fluting+.105*(ridge-veins)+.125*(fib-.5))+.12*p,1.));
    vec3 key=normalize(vec3(-.8,.65,.44+.09*sin(t)));
    float sun=.49+.51*smoothstep(-.66,.14,-p.x+.38*p.y+.32*(spots-.5)+.055*sin(t));
    float scatter=.36+.36*(1.-sin(f))*.5+.28*max(0.,dot(n,key));
    vec3 col=pigment*sun*scatter*(.59+.61*aging+.21*grit)*(.95+.41*veins-.23*ridge);
    col+=vec3(.75,.84,.97)*.22*pow(max(0.,dot(n,normalize(key+vec3(0,0,1)))),24.)*(.3+grit)*sun;
    col*=.54+.46*smoothstep(.001,.012,edge);
    col+=vec3(1.,.57,.09)*.66*bell(d*290.)*sun;
    return col;
}
// Spherical cap in leaf coordinates. Dark contact, focused light opposite key.
vec3 bead(vec3 c,vec2 p,vec2 center,float size,float t){
    vec2 q=(p-center)/size;
    q.y*=.93;
    float l=length(q);
    if(l>1.85)return c;
    vec2 light=vec2(-.85,.53);
    c*=1.-.68*bell(length(q+.46*light)*1.27);
    float z=sqrt(max(0.,1.-l*l));
    vec2 focus=center+size*q*(.58+.37*z);
    vec3 transmitted=tissue(focus,blade(focus),t);
    vec3 drop=transmitted*(.09+.72*z*z)+vec3(.024,.045,.058)*(1.-z);
    drop*=.48+.52*smoothstep(.01,.48,z);
    drop+=vec3(1.,.65,.11)*2.8*bell((l-.71)*6.)*smoothstep(.22,.73,-dot(q,light));
    drop+=vec3(.16,.24,.35)*smoothstep(.31,.59,dot(q,light))*z;
    drop+=vec3(8.,7.,5.)*bell(length(q-light*(.54+.045*sin(t)))*10.);
    float branch=q.y+.44*q.x-.26+.035*sin(16.*q.x);
    drop*=1.-.64*bell(branch*13.)*smoothstep(.18,.64,l);
    drop+=vec3(.96,.99,1.)*bell(length(q-vec2(-.02,.69))*12.);
    float w=1.0/(iResolution.y*size);
    return mix(c,drop,1.-smoothstep(1.-w,1.+w,l));
}
vec3 scene(vec2 uv,float t){
    vec2 p=localLeaf(uv,t);
    float d=blade(p),s=stalk(p);
    vec2 q=localLeaf(uv+vec2(-.031,.046),t);
    vec3 c=pool(uv,t,min(s,d),min(blade(q),stalk(q)));
    float w=1.12/iResolution.y;
    float u=clamp(-p.y,0.,.535);
    vec3 stem=mix(vec3(.77,.47,.055),vec3(.25,.066,.01),smoothstep(.05,.56,u));
    stem*=.29+1.15*bell((p.x-.74*u*u+.005)*96.)+.23*valueNoise(p*270.);
    c=mix(c,stem,1.-smoothstep(-w,w,s));
    if(d<w){
        vec3 leaf=tissue(p,d,t);
        leaf=bead(leaf,p,vec2(-.47,.72),.079,t);
        leaf=bead(leaf,p,vec2(-.595,.77),.025,t);
        leaf=bead(leaf,p,vec2(-.58,.64),.014,t);
        leaf=bead(leaf,p,vec2(.56,.61),.043,t);
        leaf=bead(leaf,p,vec2(.21,.93),.022,t);
        leaf=bead(leaf,p,vec2(.66,.49),.016,t);
        float joint=smoothstep(.0,.11,p.y);
        leaf=mix(stem,leaf,max(joint,smoothstep(-.012,.0,s)));
        c=mix(c,leaf,1.-smoothstep(-w,w,d));
    }
    return c*(1.-.15*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapAgXPunchy(scene(uv,6.2831853*fract(iTime/3.))*1.55);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
