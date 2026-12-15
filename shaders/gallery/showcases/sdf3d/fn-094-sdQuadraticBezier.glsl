#version 300 es
// float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-094-sdQuadraticBezier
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
// Dicentra | last light
// @render time=0.65
#define DEBUG_MODE 0
#define AA 2

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Unsigned distance to a 3D quadratic Bezier curve A-B-C; subtract a radius for a tube. Solves the closest-point cubic analytically. Falls back to a segment when the curve is straight.
float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) {
    vec3 a = B - A;
    vec3 b = A - 2.0 * B + C;
    vec3 c = a * 2.0;
    vec3 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) {
        vec3 pa = pos - A, ca = C - A;
        return length(pa - ca * clamp(dot(pa, ca) / dot(ca, ca), 0.0, 1.0));
    }
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: sdf2d ----
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}
// Unsigned distance to a quadratic Bezier curve A-B-C. Solves the closest-point cubic analytically. Falls back to a segment when the curve degenerates to a line. Float error in the cubic solve is about 1e-4.
float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) return sdSegment(pos, A, C);
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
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
const float WIND=.084;
float phase, seed, opening, bud;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float unite(float a,float b,float k){
    float h=max(0.,k-abs(a-b));
    return min(a,b)-.25*h*h/k;
}
vec3 branch(float x){
    return vec3(x,-.73+.133*(x-.42)*(x-.42)+.021*sin(phase)*(x+2.),.054*x);
}
float wood(vec3 p){
    vec3 a=branch(-2.1), c=branch(1.49);
    vec3 b=2.*branch(-.305)-.5*(a+c);
    return sdQuadraticBezier(p,a,b,c)-(.024-.009*p.x);
}
// Petals are paired tapered sweeps. Compress the free lip into a ribbon.
vec2 flower(vec3 p){
    float stalk=sdQuadraticBezier(p,vec3(0,-.242,0),vec3(-.075,-.12,.025),vec3(.0,.107,0));
    float d=stalk-.013-.023*smoothstep(-.095,.014,p.y)-.009*(1.-smoothstep(-.24,-.19,p.y));
    vec2 h=vec2(d,1);
    // Sheltering bract at each node.
    vec3 blade=p-vec3(-.009,-.227,0.);
    blade.xy=turn(.52+.31*sin(seed))*blade.xy;
    blade.y+=.024*sin(blade.x*16.);
    float scale=clamp(blade.x/.173,0.,1.);
    float leaf=length(vec3(blade.x-.173*scale,blade.y,blade.z*1.6))-.026*sin(scale*3.14159)-.001-.008*(1.-scale);
    if(leaf<h.x)h=vec2(leaf,1);
    p.y+=p.x*.034*cos(seed);
    p.x=abs(p.x);
    if(bud>.5){
        float fold=sdQuadraticBezier(p,vec3(.077,.193,0),vec3(.138,.355,0),vec3(.02,.592,0));
        fold-=.187-.154*smoothstep(.22,.659,p.y);
        if(fold<h.x)h=vec2(fold,2);
        return h;
    }
    float v=smoothstep(.135,.65,p.y);
    float r=.214-.148*v+.014*sin(seed)*v;
    vec3 q=p;
    q.z*=1.08;
    q.x+=.014*sin(9.*p.y+seed)*v;
    float seam=.009*exp(-p.x*49.);
    d=sdQuadraticBezier(q,vec3(.143,.218,0),vec3(.142,.389,.015),vec3(.078,.59,0))-r+seam;
    float lip=sdQuadraticBezier(p*vec3(1,1,.56),vec3(.083,.544,0),
         vec3(.189,.758,.005),vec3(.233+.092*opening,.511+.104*(1.-opening),.037));
    lip-=.005+.036*(1.-smoothstep(.081,.317,p.x));
    d=unite(d,lip,.053);
    if(d<h.x)h=vec2(d,2);
    float tip=smoothstep(.62,.92,p.y);
    float lower=sdQuadraticBezier(p,vec3(.019,.328,0),vec3(.031,.73,.028),vec3(.016,.831,0));
    lower-=.048+.027*tip+.016*(1.-smoothstep(.48,.66,p.y));
    if(lower<h.x)h=vec2(lower,3);
    return h;
}
vec2 field(vec3 p,bool stem){
    if(stem)return vec2(wood(p),1);
    return flower(p);
}
vec3 garden(vec2 uv){
    vec2 u=uv+.017*vec2(sin(phase),cos(phase));
    float light=exp(-1.95*dot(u+vec2(1.,1.),u+vec2(1.,1.)));
    float f=fbm(u*1.07+4.,3);
    float sky=smoothstep(-.42,.53,f-.24*u.y);
    vec3 col=mix(vec3(.0015,.005,.009),vec3(.033,.135,.112),sky*sky);
    col+=vec3(.65,.46,.17)*light*(.065+sky*.55);
    for(int i=0;i<76;i++){
        vec2 a=hash22(vec2(float(i),42));
        vec2 c=(a-.5)*vec2(4.1,2.5);
        float l=length(u-c);
        float r=.023+.16*hash12(a*23.);
        float blur=.011+.072*hash12(a*98.);
        float disk=1.-smoothstep(r-blur,r+blur,l);
        float exposure=pow(hash12(a*33.),5.)*(.09+1.7*light+.13*sky);
        col+=mix(vec3(.48,.86,.67),vec3(1.5,.95,.4),smoothstep(.0,.45,light))*disk*exposure;
    }
    return col;
}
// Intersect the viewing ray with a spherical water cap on the petal.
// Find its contact in flower space so the glint can move independently.
vec3 dew(vec3 color,vec3 p,vec3 eye,vec3 sun,vec2 xy,float radius){
    if(distance(p.xy,xy)>radius*2.5)return color;
    vec3 center=vec3(xy,.235);
    for(int k=0;k<6;k++)center.z-=flower(center).x;
    center.z-=.19*radius;
    vec3 delta=(p-center)/radius;
    float z=dot(delta,eye);
    vec3 plane=delta-eye*z;
    float r2=dot(plane,plane);
    float disc=sqrt(max(0.,1.-r2));
    if(z>disc||r2>1.)return color*(1.-.31*exp(-1.6*r2));
    vec3 n=plane+eye*disc;
    vec3 refl=reflect(-eye,n);
    float fres=.021+.979*pow(1.-disc,5.);
    vec3 env=mix(vec3(.03,.09,.06),vec3(2.,2.35,2.8),smoothstep(-.23,.86,-refl.y+.18*refl.x));
    float focus=pow(max(0.,dot(n,normalize(eye-.74*sun))),17.);
    vec3 through=color*(.26+2.8*focus)+vec3(.54,.096,.064)*focus;
    float glint=pow(max(0.,dot(refl,sun)),39.);
    glint+=.49*pow(max(0.,dot(refl,normalize(sun+eye))),68.);
    return mix(through,env,fres)+vec3(9.,7.,4.)*glint;
}
vec3 shade(vec3 p,vec3 n,float id,vec3 eye,vec3 sun,bool stem){
    // Parametrise creases in the moving flower's local frame.
    float side=sign(p.x);
    float arc=atan(max(.001,p.z),abs(p.x)-.158+.164*p.y);
    vec2 st=vec2(arc*5.+seed,p.y*3.);
    if(id>2.5)st.x=12.*p.x;
    if(id<1.5)st=stem?vec2((p.y-branch(p.x).y)*115.,p.x*4.):vec2(168.*p.x,p.y*8.);
    float warp=gradientNoise(st*vec2(.74,1.9));
    float vein=st.x+.84*warp+.25*sin(st.y*3.+seed);
    float rib=sin(6.28318*vein);
    float fibers=gradientNoise(vec2(vein*3.4,st.y*2.5));
    float cells=gradientNoise(p*128.+seed);
    vec3 tangent=stem?vec3(0,1,0):vec3(side,0,0);
    n=normalize(n+tangent*(.049*rib+.115*fibers)+.064*gradientNoise(p*85.)*vec3(.3,1,.6));
    float nv=max(0.,dot(n,eye));
    float nl=dot(n,sun);
    float edge=pow(max(0.,1.-nv),2.);
    float occ=1.;
    float shadow=1.;
    for(int j=1;j<=5;j++){
        float t=.011*float(j*j);
        occ-=.13*clamp(1.-field(p+n*t,stem).x/t,0.,1.);
        shadow=min(shadow,clamp(3.5*field(p+sun*t+n*.004,stem).x/t,0.,1.));
    }
    vec3 albedo=vec3(.18,.32,.037);
    if(id>1.5){
        float fade=smoothstep(.295,.638,p.y+.017*rib);
        albedo=mix(vec3(.87,.005,.067),vec3(1.,.185,.28),fade);
        albedo=mix(albedo,vec3(1.,.48,.53),smoothstep(.6,.676,p.y)*smoothstep(.09,.18,abs(p.x)));
        albedo*=1.-.56*exp(-38.*abs(p.x));
        albedo*=mix(vec3(.63,.22,.28),vec3(1.),smoothstep(.008,.057,abs(p.x)));
        albedo+=vec3(.075,.037,.025)*(.8+fibers)*pow(.5+.5*cos(6.28318*vein),8.);
    }
    if(id>2.5){
        albedo=mix(vec3(.45,.033,.119),vec3(.97,.86,.68),smoothstep(.59,.75,p.y+.028*rib));
        occ*=.36+.64*smoothstep(.59,.79,p.y);
        albedo*=1.-.43*exp(-74.*abs(p.x));
    }
    albedo*=1.+.066*rib+.32*fibers+.23*cells;
    vec3 fill=vec3(.23,.34,.53)*(.53-.35*n.y)+vec3(.08,.055,.024);
    vec3 key=vec3(3.9,2.75,1.62)*shadow*max(nl,0.);
    vec3 col=albedo*(fill+key)*occ*occ;
    float trans=pow(clamp(.54+.46*nl,0.,1.),2.)*(.35+1.9*edge);
    col+=albedo*vec3(2.6,1.37,.98)*trans*occ;
    vec3 halfDir=normalize(sun+eye);
    float nh=max(0.,dot(n,halfDir));
    col+=vec3(1.,.86,.62)*shadow*(.44*pow(nh,22.)+1.36*pow(nh,92.));
    col+=vec3(.17,.25,.32)*occ*(.08+edge)*smoothstep(.1,.95,-reflect(-eye,n).y);
    if(id==2. && seed>2. && seed<3.){
        col=dew(col,p,eye,sun,vec2(.189,.294),.042);
        col=dew(col,p,eye,sun,vec2(.238,.226),.014);
        col=dew(col,p,eye,sun,vec2(.126,.324),.009);
        col=dew(col,p,eye,sun,vec2(-.218,.148),.022);
    }
    if(id==2. && seed<1.)col=dew(col,p,eye,sun,vec2(-.128,.32),.026);
    if(DEBUG_MODE==2)return n*.5+.5;
    if(DEBUG_MODE==3)return vec3(id==1.?1.:0.,id==2.?1.:0.,id==3.?1.:0.);
    return col;
}
void trace(inout vec3 col,vec3 p,bool stem,float angle,float yaw){
    vec3 eye=vec3(-sin(yaw),0,cos(yaw));
    vec3 sun=normalize(vec3(-.77,-.81,-.43));
    sun.xy=turn(angle)*sun.xy;
    sun.xz=turn(yaw)*sun.xz;
    for(int i=0;i<105;i++){
        vec2 h=field(p,stem);
        if(h.x<.00042){
            vec2 e=vec2(.0012,0);
            vec3 n=normalize(vec3(field(p+e.xyy,stem).x-field(p-e.xyy,stem).x,
                     field(p+e.yxy,stem).x-field(p-e.yxy,stem).x,
                     field(p+e.yyx,stem).x-field(p-e.yyx,stem).x));
            col=shade(p,n,h.y,eye,sun,stem);
            return;
        }
        p-=eye*h.x*(stem?.94:.59);
        if(dot(p,eye)<-.43)return;
    }
}
vec3 scene(vec2 uv,vec3 col){
    seed=0.;
    opening=1.;
    bud=0.;
    if(abs(uv.y-branch(uv.x).y)<.075)trace(col,vec3(uv,.28),true,0.,0.);
    for(int i=0;i<4;i++){
        float x=i==0?-1.081:i==1?-.044:i==2?.865:1.49;
        float size=i==0?1.069:i==1?1.293:i==2?.957:.675;
        seed=float(i)*2.39;
        bud=step(2.5,float(i));
        opening=.79+.16*cos(seed)+.045*sin(phase*2.+seed);
        vec2 q=(uv-branch(x).xy)/size;
        float a=.068*sin(seed*2.)+WIND*sin(phase-.34*seed)+.038+.017*cos(seed);
        float y=.81*sin(seed+.48)+.075*cos(phase-.46*seed);
        q=turn(a)*q;
        q.y-=.242;
        if(abs(q.x)>.435||q.y<-.49||q.y>.97)continue;
        vec3 p=vec3(q,.41);
        p.xz=turn(y)*p.xz;
        trace(col,p,false,a,y);
    }
    return col;
}
void mainImage(out vec4 color,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    uv.y=-uv.y;
    vec3 bg=garden(uv),col=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 off=((vec2(i,j)+.5)/float(AA)-.5)*2./iResolution.y;
        col+=tonemapAgX(1.32*scene(uv+off,bg));
    }
    color=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
