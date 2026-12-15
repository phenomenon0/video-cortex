#version 300 es
// vec2 splatEigenvalues2D(vec3 cov2D) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-178-splatEigenvalues2D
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

// ---- shader-skills library: splat ----
// Eigenvalues (lambdaMax, lambdaMin) of a symmetric 2x2 covariance stored as vec3(xx, xy, yy). Uses the sum-of-squares discriminant to avoid catastrophic cancellation when eigenvalues are close.
vec2 splatEigenvalues2D(vec3 cov2D) {
    float mid = 0.5 * (cov2D.x + cov2D.z);
    float halfDiff = 0.5 * (cov2D.x - cov2D.z);
    float rad = sqrt(max(halfDiff * halfDiff + cov2D.y * cov2D.y, 0.0));
    return vec2(mid + rad, mid - rad);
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
// Canopy reflex — Tokay gecko
// @render time=0.9
const float TAU_EYE=6.283185307;
const float DEFOCUS=0.024;
const float REACTION=0.58;
float sqE(float x){return x*x;}
float bell(float x){return exp(-x*x);}

// Project two aperture generators through a slightly oblique cornea.
vec2 aperture(vec2 p,float light){
    float width=mix(.43,.084,light);
    vec2 u=vec2(width,.09*width),v=vec2(-.087,.54-.044*light);
    vec3 C=u.xxy*u.xyy+v.xxy*v.xyy;
    vec2 axes=sqrt(splatEigenvalues2D(C));
    float a=.5*atan(2.*C.y,C.x-C.z);
    return (mat2(cos(a),-sin(a),sin(a),cos(a))*p)/axes;
}

// Scale dome with a lowered seam where two growth centers compete.
vec3 scales(vec2 x){
    vec2 id=floor(x);
    float d=8.,e=8.,pigment=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=id+vec2(i,j);
        vec2 r=k+.12+.76*hash22(k)-x;
        float f=dot(r,r);
        if(f<d){e=d;d=f;pigment=hash12(k);}
        else e=min(e,f);
    }
    float gap=e-d;
    float cap=exp(-2.55*d);
    return vec3(cap*(.52+.48*smoothstep(.0,.26,gap)),gap,pigment);
}
float socket(vec2 p){
    return length(p*vec2(.944,1.09))+.018*fbm(p*4.,3)+.046*p.x*p.y;
}
vec3 hide(vec2 p){
    float r=socket(p);
    vec2 u=p/max(.01,length(p));
    vec2 x=p*vec2(9.,12.)+.63*vec2(fbm(p*2.,3),fbm(p*2.+5.,3));
    x+=u*(2.4*smoothstep(.75,1.19,r)-2.);
    vec3 s=scales(x);
    float ridge=bell((r-.793)/.081);
    float lip=bell((r-.716)/.019);
    float fold=bell((r-.915-.018*fbm(p*6.,3))/.023);
    float flutes=valueNoise(u*48.);
    float pores=fbm(p*69.,3);
    float height=.029*s.x*(1.-.72*ridge)+.107*ridge+.025*lip-.016*fold
        +.011*flutes*ridge+.003*pores+.06*fbm(p*1.6,3);
    return vec3(height,s.y,s.z);
}
vec3 skin(vec2 p,float r,vec3 L,float day){
    vec3 s=hide(p);
    vec2 h=vec2(.003,0.);
    vec2 g=vec2(hide(p+h).x-hide(p-h).x,hide(p+h.yx).x-hide(p-h.yx).x);
    vec3 n=normalize(vec3(-g/.006+.64*p,1.));
    float cloud=fbm(p*2.5,5)+.28*s.z;
    vec3 base=mix(vec3(.006,.015,.023),vec3(.106,.281,.245),smoothstep(-.24,.52,cloud));
    base=mix(base,vec3(.8,.274,.065),smoothstep(.412,.59,cloud+.13*fbm(p*19.,3)));
    float ridge=bell((r-.774)/.095);
    float lip=bell((r-.716)/.019);
    base=mix(base,vec3(.23,.118,.052)*(1.+fbm(p*32.,4)),ridge);
    float ao=mix(.47+.53*smoothstep(.0,.25,s.y),.85,ridge)*(.48+.52*smoothstep(-.01,.047,s.x));
    float spec=pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),42.);
    float rim=pow(max(0.,dot(n,normalize(vec3(.83,.35,.57)))),18.);
    vec3 fill=vec3(.135,.23,.32)*(.6+.36*n.y);
    vec3 key=vec3(1.6,1.24,.84)*day;
    return (base*(fill+key*max(0.,.16+.84*dot(n,L)))+key*(.21+lip)*spec+vec3(.1,.18,.21)*rim)*ao;
}
vec3 globe(vec2 p,float r,float light,vec3 L,float day){
    vec2 q=aperture(p,light);
    float m=length(q);
    vec2 u=p/max(.0001,length(p));
    float warp=fbm(p*11.,4);
    // Stretch the stroma radially, preserving its azimuth during constriction.
    float edge=max(.08,length(p)/max(m,.0001));
    float f=(length(p)-edge)/max(.08,.72-edge);
    vec2 st=u*(19.+warp*1.2)+u.yx*vec2(-1,1)*(.9*warp)+u*4.*f;
    float strands=fbm(st,4);
    float fibers=valueNoise(st*2.4);
    float lace=fbm(p*14.+2.*u*strands,4);
    float border=length(p)-edge+.005*warp;
    vec3 iris=mix(vec3(.23,.045,.008),vec3(1.05,.54,.10),smoothstep(.0,.4,f+.22*lace));
    iris=mix(iris,vec3(.25,.36,.24),smoothstep(.49,.96,f+.24*warp));
    iris*=.12+1.7*smoothstep(-.41,.49,strands+.28*fibers+lace*.38);
    iris*=1.-.87*bell((f-.42-.22*valueNoise(st*.38)-.08*lace)/.046);
    iris+=vec3(.94,.55,.18)*max(0.,lace+.3*strands)*1.4;
    iris+=vec3(.77,.44,.095)*bell((border-.017)/.008);
    iris*=smoothstep(.0,.12,.693-r+.019*warp);
    iris=mix(vec3(.0007,.001,.0015),iris,smoothstep(.0,.009,border));
    vec3 N=normalize(vec3(p,sqrt(max(.01,.69-r*r))));
    vec3 R=reflect(vec3(0,0,-1),N);
    vec2 skyUV=R.xy+.1*L.xy;
    float sky=smoothstep(.09,.36,R.y+.66*fbm(skyUV*4.,5));
    float leaves=fbm(skyUV*6.,5)+.23*fbm(skyUV*28.,3);
    sky*=smoothstep(-.23,.03,leaves);
    float sun=pow(max(0.,dot(R,L)),850.)*18.+.57*pow(max(0.,dot(R,L)),48.);
    vec3 reflection=vec3(.38,.69,1.)*sky*.19+vec3(1.,.85,.58)*sun*day;
    reflection+=vec3(.2,.38,.48)*bell((R.y+.84+.13*leaves)/.044)*.078;
    float shadow=smoothstep(.015,.26,.7-r-.11*dot(u,L.xy));
    vec3 transmission=vec3(.092,.137,.175)+vec3(1.13,.89,.65)*day*shadow*(.6-.4*dot(N,L));
    // Thin liquid meniscus catches the opposite side of the overhead light.
    float glint=bell((r-.689)/.0045)*pow(max(0.,dot(u,normalize(-L.xy))),9.);
    reflection+=vec3(.71,.85,1.)*glint*(.5+valueNoise(u*35.))*5.;
    return iris*transmission+reflection*smoothstep(.0,.09,.709-r);
}
vec3 frameEye(vec2 uv,float t){
    float light=.5+.5*sin(t-REACTION);
    vec2 p=uv+vec2(.176,.014)-.012*vec2(sin(t),cos(t));
    float r=socket(p);
    vec3 L=normalize(vec3(-.82+.09*sin(t),.73,.48));
    float day=.17+1.28*smoothstep(-.9,.52,sin(t)+.39*p.x+.26*p.y+.63*fbm(p*1.5,3));
    vec3 col=vec3(0);
    if(r>.694)col=skin(p,r,L,day);
    if(r<.71)col=mix(globe(p,r,light,L,day),col,smoothstep(.695,.708,r));
    return col*exp(-.34*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    float t=TAU_EYE*fract(iTime/3.);
    // Fixed aperture samples. Focus on iris and inner ring of scales.
    float blur=DEFOCUS*smoothstep(.82,1.86,length(uv+vec2(.176,.014)));
    int count=blur>0.0001?24:6;
    for(int i=0;i<24;i++){
        if(i>=count)break;
        float a=float(i)*2.39996323;
        vec2 disk=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/float(count));
        vec2 offset=disk*sqrt(sqE(blur)+sqE(1.17/iResolution.y));
        c+=tonemapAgXPunchy(frameEye(uv+offset,t)*1.65);
    }
    c/=float(count);
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
