#version 300 es
// vec2 iEllipsoid(vec3 ro, vec3 rd, vec3 radii) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/intersect/fn-167-iEllipsoid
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
// After the shower — focus on the virtual image in a bead of dew
// @render time=0.35
#define AA 2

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
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
}
// Ray interval for an axis-aligned ellipsoid at the origin with positive radii. Returns (-1,-1) on a miss.
vec2 iEllipsoid(vec3 ro, vec3 rd, vec3 radii) {
    vec3 v = rd / radii;
    float speed = length(v);
    vec2 t = iSphere(ro / radii, v / speed, vec3(0.0), 1.0);
    if (t.x == -1.0 && t.y == -1.0) return vec2(-1.0);
    return t / speed;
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
const float cycle=6.283185307;
const float leafY=-.49;
const float eta=.75019;
const vec3 eye=vec3(0,.28,.96);
const vec3 up=vec3(0,.96,-.28);
float phase;
vec2 film(vec3 p){return vec2(p.x,dot(p,up));}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}

// Defocused reed beds, two depths of sunlit glints
vec3 meadow(vec2 p){
    vec2 v=p+vec2(1.25,-.75);
    float sun=exp(-1.8*dot(v,v));
    float m=fbm(p*vec2(1.7,.95)+vec2(.3*p.y,3),4);
    vec3 c=mix(vec3(.002,.008,.017),vec3(.025,.24,.26),smoothstep(-.6,.74,m+.39*p.y));
    c+=vec3(2.2,1.04,.24)*sun*(.25+.75*abs(m));
    for(int i=0;i<58;i++){
        vec3 h=hash33(vec3(i,12,3));
        vec2 center=(h.xy-.5)*vec2(4.2,2.65);
        center.x+=.021*sin(phase+h.z*5.);
        float r=length(p-center)/(.025+.205*h.z*h.z);
        float f=.08+.45*fract(h.z*3.);
        float a=1.-smoothstep(1.-f,1.+f,r);
        c+=mix(vec3(.023,.26,.32),vec3(3.,1.7,.46),smoothstep(-.7,1.5,-center.x+center.y))
            *a*(.065+.54*hash11(float(i)))*(1.+.34*bell((r-.88)*11.));
    }
    return c;
}

// Overlapping ray florets. Veins follow the lateral curl of each petal.
vec3 daisy(vec2 p, vec3 c){
    p.y*=1.12;
    float r=length(p), a=atan(p.y,p.x+1e-6);
    if(r>1.28)return c;
    for(int layer=0;layer<2;layer++){
        float l=float(layer), count=16.-3.*l;
        float id=floor((a+.18*l)*count/cycle+.5);
        for(int j=-1;j<=1;j++){
            float k=id+float(j);
            vec3 h=hash33(vec3(mod(k,count),layer,87));
            float b=a-k*cycle/count+.18*l+.11*(h.x-.5)+.13*(h.y-.5)*r*r;
            float u=(r*cos(b)-.07)/(.84+.29*h.y-.14*l);
            if(u<=0.||u>=1.)continue;
            float w=(.12+.067*h.z)*sqrt(max(0.,4.*u*(1.-u)))*(.57+.89*u);
            float v=r*sin(b)/w;
            float edge=abs(v)+.023*sin(26.*u+h.y*14.)+.12*bell(v*6.)*smoothstep(.9,1.,u);
            float vein=cos(29.*v+2.*sin(6.*u+h.z)+h.x*15.);
            float light=(.55+.76*h.z)*(.36+.64*smoothstep(.12,.65,u))*(1.+.36*v+.049*vein+.15*cos(v*7.));
            vec3 petal=mix(vec3(.59,.033,.012),vec3(3.9,2.8,1.68),smoothstep(.04,.89,u+.13*v+.05*vein));
            petal*=light*(.58+.48*l);
            petal+=vec3(1.1,.7,.33)*bell((v+.9)*10.);
            c=mix(c,petal,1.-smoothstep(.92,1.02,edge));
        }
    }
    if(r<.34){
        float z=33.*r;
        vec2 grid=vec2(z,0.);
        grid.y=a*max(6.,floor(cycle*floor(z+.5)))/cycle+floor(z+.5)*.38;
        vec2 q=fract(grid+.5)-.5;
        float pip=length(q);
        float seed=hash12(floor(grid+.5));
        vec3 pollen=mix(vec3(.085,.018,.004),vec3(2.6,.93,.025),smoothstep(.08,.26,r+.055*seed));
        pollen*=.38+1.1*bell((pip-.28)*6.)*(.45+seed);
        c=mix(c,pollen,1.-smoothstep(.264,.31,r+.025*seed));
    }
    return c;
}
vec3 garden(vec2 p){
    vec2 q=p-vec2(-.23+.24*sin(phase-.45),.13+.12*cos(phase));
    vec3 c=meadow(.68*p);
    c=mix(c,vec3(.024,.084,.021)*(.7+.4*cos(46.*(q.x+.23*q.y))),smoothstep(.1,.4,-q.y)*(1.-smoothstep(.024,.045,abs(q.x+.23*q.y))));
    return daisy(q*1.85,c);
}

// In blade coordinates, the water is clipped at the cuticle.
void bead(int i,out vec3 center,out vec3 R){
    float f=float(i);
    float x=i==0?-.31:(i==1?.83:(i==2?-1.31:1.24));
    float radius=i==0?.633:(i==1?.255:(i==2?.114:.069));
    float z=i==0?0.:(i==1?.079:-.093);
    if(i>=4){
        vec3 h=hash33(vec3(i,57,12));
        // Staggered contact sites clear of the four larger footprints.
        const vec2 sites[9]=vec2[9](
            vec2(-1.59,.17),vec2(-1.14,.21),vec2(-1.073,.14),
            vec2(-.986,-.28),vec2(.394,.29),vec2(.55,-.22),
            vec2(1.12,.25),vec2(1.41,-.17),vec2(1.52,.09));
        x=sites[i-4].x;
        z=sites[i-4].y+.10*sin(1.6*x)-.055*x;
        radius=.013+.027*h.y;
    }
    float s=1.+(.023*sin(phase+f)+.007*sin(phase*2.+f))*(i==0?1.:.42);
    R=radius*vec3(s,.94/(s*s),s);
    center=vec3(x,leafY+.872*R.y,z);
}
float border(vec3 p){
    float mid=.10*sin(1.6*p.x)-.055*p.x;
    return abs(p.z-mid)-.508+.052*p.x+.008*valueNoise(vec2(p.x*80.,4.));
}
vec3 blade(vec3 p){
    float t=p.z-.10*sin(1.6*p.x)+.055*p.x;
    float mid=bell(t*20.);
    float v=t*24.+.045*valueNoise(vec2(p.x*4.,t*31.));
    float rib=bell(6.*(fract(v)-.5));
    float cell=valueNoise(vec2(p.x*29.,t*175.));
    float fiber=valueNoise(vec2(p.x*3.,t*187.));
    float shade=.38+.41*fiber+.29*cell+.36*rib+.68*mid;
    shade*=.64+.47*smoothstep(-.47,.5,-t)+.105*cos(v*.9);
    vec3 c=mix(vec3(.011,.126,.093),vec3(.264,.54,.034),clamp(shade-.27,0.,1.))*shade;
    float margin=abs(border(p));
    c+=vec3(.071,.126,.115)*bell((t-.29+.018*fiber)*15.)*(.35+fiber);
    c+=vec3(1.3,1.2,.14)*exp(-margin*81.);
    c*=.59+.41*smoothstep(.003,.05,margin);
    for(int i=0;i<13;i++){
        vec3 center,R;
        bead(i,center,R);
        vec2 q=(p.xz-center.xz)/R.x;
        float contact=length(q);
        if(contact>2.2)continue;
        float shadeCast=length((q-vec2(.46,.37)*R.y/R.x)*vec2(.79,.93));
        c*=1.-.78*(1.-smoothstep(.56,1.17,shadeCast));
        c*=.29+.71*smoothstep(.41,.68,contact);
        c+=vec3(1.15,1.11,.27)*bell((shadeCast-.75)*9.)*smoothstep(.1,1.3,q.x+q.y)*shade;
    }
    return c;
}
vec3 traceOutside(vec3 p,vec3 d){
    if(d.y<-.0001){
        vec3 b=p+d*((leafY-p.y)/d.y);
        if(p.y>leafY&&border(b)<0.)return blade(b);
    }
    float dz=dot(eye,d);
    if(dz<-.05){
        vec3 distant=garden(film(p-d*((3.+dot(p,eye))/dz))*.53);
        return mix(vec3(.002,.009,.012),distant,smoothstep(.05,.38,-dz));
    }
    vec3 c=mix(vec3(.002,.009,.012),vec3(.54,.89,1.3),smoothstep(.05,.93,d.y));
    float spec=length(d-normalize(vec3(-1.44,1.,.2)));
    c+=vec3(1.,.81,.47)*(1800.*bell(spec*33.)+110.*bell(spec*13.)+17.*bell(spec*5.));
    c+=vec3(9.,13.,18.)*bell((d.y-.54)*12.)*smoothstep(.12,.6,d.x);
    return c;
}
vec3 scene(vec2 uv){
    vec3 ro=vec3(uv.x,0,0)+uv.y*up+3.*eye,rd=-eye;
    vec3 b=ro+rd*((leafY-ro.y)/rd.y);
    bool onLeaf=border(b)<0.;
    float nearest=onLeaf?dot(b-ro,rd):8.;
    vec3 col=onLeaf?blade(b):meadow(uv);
    for(int i=0;i<13;i++){
        vec3 center,R;
        bead(i,center,R);
        vec3 o=ro-center;
        vec2 hit=iEllipsoid(o,rd,R);
        if(hit.y<=0.||hit.x>=nearest)continue;
        vec3 p=o+rd*hit.x;
        if(p.y+center.y<leafY)continue;
        vec3 n=normalize(p/(R*R));
        vec3 w=refract(rd,n,eta);
        vec2 chord=iEllipsoid(p,w,R);
        // The second root measures travel from the entry point in water.
        float path=chord.y;
        vec3 exitPt=p+w*path;
        vec3 tr;
        if(exitPt.y+center.y<leafY){
            path=(leafY-center.y-p.y)/w.y;
            tr=blade(center+p+w*path)*.51;
        }else{
            vec3 m=-normalize(exitPt/(R*R));
            vec3 d=refract(w,m,1./eta);
            tr=dot(d,d)<.01?vec3(.009,.028,.026):traceOutside(center+exitPt,d);
        }
        float F=.0204+.9796*pow(clamp(1.+dot(rd,n),0.,1.),5.);
        vec3 sky=traceOutside(center+p,reflect(rd,n));
        col=mix(tr*exp(-path*vec3(.105,.052,.028)),sky,F);
        nearest=hit.x;
    }
    return col*exp(-.23*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=cycle*fract(iTime/3.);
    vec3 c=vec3(0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        uv=rot2(.165+.011*sin(phase))*uv;
        uv.y+=.024*cos(phase);
        c+=tonemapAgXPunchy(scene(uv));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
