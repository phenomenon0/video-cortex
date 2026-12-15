#version 300 es
// float sdEquilateralTriangle(vec2 p, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-107-sdEquilateralTriangle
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
// Equilateral triangle with circumradius-like size r, pointing up.
float sdEquilateralTriangle(vec2 p, float r) {
    const float k = 1.7320508;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) / 2.0;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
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
// Pelagic lantern | triangular diatom in dark-field illumination
// @render time=0.52
const float SIDE_HALF = 0.84;
const float CORNER = 0.118;
const float SWELL = 0.033;
const float EXPOSURE = 1.15;
const int AA = 3;
const float CYCLE = 6.28318530718;
float bell(float x){return exp(-x*x);}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// Suspended pennate shells outside the focal plane.
vec3 pennate(vec2 p,float w,float blur){
    p.y/=w;
    float r=length(p);
    float ribs=0.5+0.5*cos(p.x*69.0);
    float line=bell(p.y/(0.045+blur));
    float edge=bell((r-0.94)/blur);
    return vec3(0.13,0.58,0.62)*(edge+line*bell(r)+bell(r)*0.7+
        ribs*exp(-blur*10.0)*bell((r-0.66)/0.32)*2.5)*0.042/blur;
}
vec3 drift(vec2 p,float scale,float depth){
    vec2 q=p*scale;
    vec2 id=floor(q);
    vec2 seed=hash22(id);
    vec2 v=fract(q)-0.27-0.46*seed;
    float radius=mix(0.044,0.121,seed.x*seed.x)*depth;
    float u=length(v)/radius;
    return mix(vec3(0.09,0.48,0.61),vec3(1.0,0.56,0.12),smoothstep(0.78,0.96,seed.y))*
        (bell(u)+0.55*bell((u-0.82)/0.29))*seed.y*seed.y;
}
vec3 water(vec2 uv,vec2 flow){
    vec2 p=uv+0.055*flow;
    vec3 c=vec3(0.002,0.026,0.048)*exp(fbm(p*1.8,4)*1.3-0.77*p.x+0.45*p.y);
    c+=pennate(turn(-0.91)*(p-vec2(-1.53,0.57))*1.52,0.29,0.17);
    c+=pennate(turn(1.04)*(p-vec2(1.29,0.18))*1.65,0.245,0.105);
    c+=pennate(turn(-0.26)*(p-vec2(0.95,-0.95))*1.21,0.32,0.28);
    c+=drift(p,4.4,1.42)*0.24+drift(uv-0.038*flow,9.5,0.58)*0.48;
    return c;
}

// Coordinates in the sector of the nearest horn.
vec2 sector(vec2 p){
    p.x=abs(p.x);
    if(p.x>1.7320508*p.y)p=mat2(-0.5,0.8660254,-0.8660254,-0.5)*p;
    return p;
}
float shell(vec2 p){
    // Curved flanks, rounded tips and slight variation in silica deposition.
    vec2 q=p*(1.0+SWELL*(0.55-dot(p,p)));
    return sdEquilateralTriangle(q,SIDE_HALF)-CORNER+
        0.0035*(valueNoise(23.0*p)-0.5);
}
vec2 poreSite(vec2 p){
    vec2 size=vec2(1.0,1.73205);
    vec2 a=mod(p+size*0.5,size)-size*0.5;
    vec2 b=mod(p,size)-size*0.5;
    return dot(a,a)<dot(b,b)?a:b;
}
// A second, irregular packing of golden oil droplets in the plastids.
vec3 granules(vec2 p){
    vec2 id=floor(p);
    vec2 at=vec2(0.0);
    float nearest=4.0,seed=0.0;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 cell=id+vec2(i,j);
        vec2 x=cell-p+0.12+0.76*hash22(cell);
        float d=dot(x,x);
        if(d<nearest){nearest=d; at=x; seed=hash12(cell+17.3);}
    }
    float r=sqrt(nearest)/(0.24+0.36*seed);
    float shine=bell(length(at-vec2(0.082,-0.13))/0.085);
    return vec3(1.0,0.32+0.32*seed,0.025)*(bell(r)*1.8+0.8*bell((r-0.92)/0.16))
        +vec3(2.8,2.2,1.15)*shine;
}
vec3 cytoplasm(vec2 p,float t){
    float noise=fbm(p*7.0,4);
    vec2 q=p+0.043*vec2(noise,fbm(p*8.0+13.0,3));
    q+=0.012*sin(11.0*p.yx+vec2(t,-t));
    vec2 s=sector(q);
    float lobe=length((s-vec2(0.0,0.455))*vec2(6.4,3.25));
    float mass=1.0-smoothstep(0.72,1.18,lobe+noise*0.55);
    float r=length(q);
    float core=bell(r/0.165);
    vec3 beads=granules(q*18.0);
    vec3 pigment=vec3(0.73,0.096,0.002)+beads*(0.65+0.65*noise);
    vec3 c=pigment*mass+vec3(0.35,0.078,0.002)*bell(lobe/1.33);
    c+=core*(vec3(0.005,0.15,0.21)+beads.bgr*0.34);
    c+=vec3(0.12,0.52,0.53)*bell((r-0.14)/0.012);
    return c;
}

vec3 sampleCell(vec2 uv,float t,vec3 bg){
    vec2 flow=vec2(cos(t),sin(t));
    vec2 p=uv+vec2(0.14,0.055)+vec2(0.054,0.032)*flow;
    p.y/=0.815+0.028*sin(t);
    p=turn(0.36+0.048*cos(t))*p;
    float d=shell(p);
    // Traveling excitation contour, dark at both ends of its path.
    float phase=fract(t/CYCLE+0.18);
    float wave=bell((d+0.93-1.25*phase)/0.092);
    vec3 scatter=vec3(0.018,0.17,0.22)*bell(d/0.063)*(0.43+wave);
    if(d>0.065)return bg+scatter;
    vec2 s=sector(p);
    vec2 horn=s-vec2(0.0,0.904);
    float hr=length(horn);
    vec2 e=vec2(0.002,0.0);
    vec2 g=vec2(shell(p+e)-shell(p-e),shell(p+e.yx)-shell(p-e.yx));
    g/=max(length(g),0.00001);
    float key=0.5+0.5*dot(g,vec2(-0.8,0.6));
    float side=shell(p+vec2(0.022,0.048));
    vec3 edge=vec3(0.022,0.19,0.21)*(0.32+key+0.28*cos(side*422.0));
    edge+=vec3(0.32,0.88,0.82)*bell(side/0.006);
    bg=mix(bg,edge,smoothstep(-0.004,0.004,-side)*smoothstep(-0.055,-0.005,side));

    // A refracted view through the valve. The pore network gradually
    // contracts around the three terminal processes.
    vec2 grid=turn(0.19)*(p*(1.0+0.23*dot(p,p))+
        0.026*vec2(valueNoise(p*4.0),valueNoise(p*5.0)))*13.6;
    vec2 a=poreSite(grid);
    vec2 seed=hash22(floor((grid-a)*10.0+0.5));
    a+=0.095*(seed-0.5);
    float r=length(a);
    float radius=0.235+0.119*seed.x;
    float field=smoothstep(0.068,0.13,-d)*smoothstep(0.098,0.151,hr);
    float opening=field*(1.0-smoothstep(radius-0.07,radius+0.05,r));
    float collar=field*bell((r-radius)/0.057);
    float flash=0.5+0.5*dot(a/max(0.01,r),vec2(-0.71,0.70));
    vec3 under=cytoplasm(p+vec2(0.006,0.022)+0.019*a*opening,t);
    vec3 silica=vec3(0.17,0.48,0.53);
    vec3 c=under*(0.66+opening*0.68)+silica*(0.032+0.13*valueNoise(p*44.0));
    c*=1.0-0.76*opening;
    c+=silica*collar*(0.09+flash*flash*1.16)*(0.38+seed.y);
    c+=vec3(0.76,0.96,1.0)*collar*pow(flash,17.0)*seed.y*2.6;
    c+=vec3(0.04,0.84,0.92)*wave*(0.13+collar+0.22*opening);
    // Ridged mantle, striae running normal to the growing margin.
    float along=dot(s,vec2(0.5,-0.8660254));
    float teeth=0.5+0.5*cos(287.0*along+valueNoise(s*19.0)*2.5);
    float rough=valueNoise(p*88.0);
    // The finer cribra sit behind each opening, in shadow under the lip.
    float meshRadius=length(poreSite(a*7.0));
    c+=opening*vec3(0.065,0.19,0.17)*bell((meshRadius-0.37)/0.14)*(0.15+flash);
    float glint=bell((r-radius+0.017)/0.032)*pow(flash,12.0);
    c+=field*glint*vec3(1.8,1.45,0.89)*rough*(0.18+key);
    float focus=bell((p.y-0.23+0.28*sin(t))/0.43);
    c+=vec3(2.6,2.3,1.84)*(0.2+focus)*bell((d+0.022)/0.003)*rough;
    float lip=bell((d+0.012)/0.007)+0.42*bell((d+0.036)/0.005)
        +0.8*bell((d+0.081)/0.005);
    c*=1.0-0.8*bell((d+0.051)/0.042);
    c+=silica*(0.26+key+wave)*(lip*(1.7+rough)+
        bell((d+0.058)/0.017)*(0.17+3.1*teeth)*rough);
    c+=vec3(1.7,1.6,1.1)*lip*(pow(key,5.0)+pow(1.0-key,9.0))*rough;
    float phi=atan(horn.y,abs(horn.x)+0.000001);
    vec2 local=horn/max(hr,0.0001);
    float grazing=0.5+0.5*dot(local,vec2(0.6,0.8));
    float spokes=0.5+0.5*cos(phi*14.0);
    c=mix(bg*0.44+vec3(0.002,0.032,0.041),c,smoothstep(0.024,0.072,hr));
    c+=vec3(0.81,0.49,0.16)*bell((hr-0.032)/0.005)*(1.0-grazing);
    c+=vec3(1.8,2.7,2.85)*bell((hr-0.059)/0.004)*grazing;
    c+=vec3(0.6,1.0,0.95)*bell((hr-0.096)/0.006)*pow(spokes,4.0);
    c+=silica*(bell((hr-0.047)/0.006)*(0.42+2.7*grazing)+bell((hr-0.083)/0.014)*spokes*1.3);
    return mix(bg,c,smoothstep(-0.002,0.004,-d))+scatter;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=CYCLE*fract(iTime/3.0);
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=water(uv,vec2(cos(t),sin(t)));
    vec3 col=vec3(0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 off=((vec2(i,j)+0.5)/float(AA)-0.5)*2.0/iResolution.y;
        vec3 c=sampleCell(uv+off,t,bg);
        col+=tonemapAgXPunchy(c*EXPOSURE*exp(-0.23*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
