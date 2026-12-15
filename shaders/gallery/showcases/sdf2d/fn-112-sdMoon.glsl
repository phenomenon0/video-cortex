#version 300 es
// float sdMoon(vec2 p, float d, float ra, float rb) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-112-sdMoon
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
// The last valley | synthetic bracketed eclipse
// @render time=0.96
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

// ---- shader-skills library: sdf2d ----
// Crescent: disk ra at origin minus disk rb at (d, 0).
float sdMoon(vec2 p, float d, float ra, float rb) {
    p.y = abs(p.y);
    float a = (ra * ra - rb * rb + d * d) / (2.0 * d);
    float b = sqrt(max(ra * ra - a * a, 0.0));
    if (d * (p.x * b - p.y * a) > d * d * max(b - p.y, 0.0)) return length(p - vec2(a, b));
    return max(length(p) - ra, -(length(p - vec2(d, 0.0)) - rb));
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
const float R = 0.575;
const float occultor = 0.633;
const float relief = 0.004;
const vec2 bearing = vec2(0.91,-0.41460825);

vec2 across(vec2 v){return vec2(-v.y,v.x);}
vec2 frameOf(vec2 p,vec2 v){return vec2(dot(p,v),dot(p,across(v)));}
float sqrE(float x){return exp(-x*x);}

// Superpose sheets at different depths. Large plumes bend slowly,
// while fine filaments share the direction of their parent sheet.
float streamer(vec2 n,float h,float phase,float seed){
    vec2 k=n+seed;
    float bend=gradientNoise(2.7*k)*0.46+0.035*sin(phase-h*3.0+seed);
    vec2 u=k+across(n)*bend*h/(1.0+h);
    float fan=gradientNoise(u*5.0);
    float jets=gradientNoise(u*16.0+h*0.7);
    float threads=gradientNoise(u*56.0+h)+0.65*gradientNoise(u*139.0+h*1.7);
    return exp(2.3*fan+1.35*jets+0.82*threads);
}

// A family of nested magnetic arches in a local tangent plane.
float arch(vec2 p,vec2 pole,float size,float t){
    vec2 a=frameOf(p,pole);
    vec2 u=vec2(a.y,a.x-R)/size;
    if(dot(u,u)>4.0)return 0.0;
    u.x+=u.y*(0.36+0.06*sin(t));
    u.y*=0.79+0.045*cos(t);
    float turbulenceA=fbm(u*5.0+0.11*vec2(sin(t),cos(t)),4);
    float s=length(u)+0.145*turbulenceA;
    float filament=gradientNoise(vec2(28.0*s,u.x*2.0));
    return (sqrE((s-0.78)*5.0)+0.3*sqrE((s-0.52)*8.0))*exp(1.75*filament+1.35*turbulenceA);
}

// Near-opposition earthshine. Equal-area radial projection compresses
// the basins toward the silhouette. Ejecta fade away from each rim.
float earthshine(vec2 m){
    float z=sqrt(max(0.0,1.0-dot(m,m)));
    vec2 u=m*sqrt(2.0/(1.0+z));
    float rock=fbm(u*6.2,6,2.12,0.69);
    float highland=smoothstep(-0.17,0.02,rock+0.19*gradientNoise(u*2.3)-0.12*u.y);
    float albedo=0.4+0.58*highland+0.33*rock+0.26*fbm(u*57.0,3);
    for(int i=0;i<3;i++){
        vec2 tile=u*(3.7*exp2(float(i)))+7.8*float(i);
        vec2 id=floor(tile);
        vec2 v=fract(tile)-0.31-0.38*hash22(id);
        float radius=0.027+0.119*pow(hash12(id+3.3),3.0);
        float x=length(v)/radius;
        float rays=gradientNoise(v/max(length(v),0.001)*6.0);
        albedo+=smoothstep(0.0,0.3,0.3-length(v))*
          (0.74*sqrE((x-1.0)*4.5)-0.24*sqrE(x)+
           (0.31+0.49*rays)*exp(-0.7*abs(x-1.0)));
    }
    return max(0.1,albedo)*(0.45+0.55*z);
}

vec3 plate(vec2 p,float t,float px){
    vec2 offset=bearing*(0.09+0.073*cos(t))+across(bearing)*0.07*sin(t);
    float d=length(offset);
    vec2 axis=offset/d;
    vec2 q=frameOf(p,axis);
    vec2 m=p-offset;
    vec2 nm=m/max(length(m),1e-6);
    float rb=occultor+relief*(fbm(nm*48.0,4)+0.4*gradientNoise(nm*163.0));
    float limb=length(m)-rb;
    float visible=smoothstep(-px,px,limb);
    float r=length(p);
    float h=max(r-R,0.0);
    vec2 n=p/max(r,1e-6);
    float gap=d+R-occultor;
    // Rotating coordinates places the moving occultor on local +X.
    // Clamp the helper at internal tangency when the crescent is empty.
    float f=sdMoon(q,max(d,rb-R),R,rb);
    // Below internal tangency no photosphere survives the cut.
    float disc=(1.0-smoothstep(-px,px,f))*smoothstep(-px,px,d+R-rb);
#if DEBUG_MODE == 1
    return vec3(disc);
#endif
    float bracket=1.0-0.8*smoothstep(0.0,0.095,gap);
    float plumes=streamer(n,h,t,0.0)+0.58*streamer(n,h,t,13.1);
    float equator=dot(n,normalize(vec2(1.0,0.26)));
    float falloff=exp(-h*(7.4-3.7*equator*equator));
    float k=(0.16+0.18*plumes)*falloff+0.48*exp(-21.0*h);
    vec3 sky=vec3(0.0005,0.001,0.003);
    vec2 starUV=p*8.0;
    vec2 id=floor(starUV);
    vec2 delta=fract(starUV)-0.15-0.7*hash22(id);
    sky+=vec3(0.8,0.9,1.0)*sqrE(length(delta)/max(px*10.0,0.018))*0.34*pow(hash12(id+17.0),14.0);
    vec3 corona=mix(vec3(1.0,0.94,0.92),vec3(0.38,0.62,1.0),smoothstep(0.0,0.31,h))*k;
    float spicules=exp(1.6*gradientNoise(n*100.0)+gradientNoise(n*35.0));
    float fire=arch(p,normalize(vec2(-0.76,0.65)),0.108,t)
              +arch(p,normalize(vec2(-0.88,0.475)),0.041,t+1.3)
              +arch(p,normalize(vec2(0.91,-0.41)),0.055,t+3.0);
    fire+=spicules*(exp(-h*95.0)+2.0*exp(-h*260.0));
    vec3 col=visible*(sky+corona*bracket+vec3(6.1,0.055,0.033)*fire);
    if(limb<px){
        col+=(1.0-visible)*vec3(0.005,0.0065,0.0085)*earthshine(m/occultor)*bracket;
    }
    float mu=sqrt(max(0.0,1.0-r*r/(R*R)));
    float cells=1.0+0.33*fbm(p*116.0,3);
    col+=disc*vec3(18.0,11.0,5.1)*(0.45+mu)*cells;

    // Integrate scattered light over a fixed arc on the solar limb.
    // Soft support across the horns keeps flare continuous at contact.
    float haze=0.0;
    for(int i=0;i<48;i++){
        float angle=(float(i)+0.5)*0.105-2.52;
        vec2 site=-R*(cos(angle)*bearing+sin(angle)*across(bearing));
        float aperture=smoothstep(0.0,0.057,length(site-offset)-occultor);
        vec2 deltaS=p-site;
        float kernel=1.0/(1.0+78.0*dot(deltaS,deltaS));
        haze+=aperture*kernel*kernel;
    }
    float x=max(0.0,f);
    col+=vec3(1.0,0.54,0.22)*haze*(0.19+0.29*exp(-36.0*x));
    vec2 b=p+axis*R;
    float burst=sqrE((gap-0.012)/0.018)*smoothstep(-0.002,0.005,gap);
    float l=length(b);
    float spike=sqrE(b.y/(0.002+0.009*l))*exp(-l*3.5);
    col+=vec3(1.0,0.72,0.42)*burst*(49.0*exp(-l*29.0)+0.75*exp(-l*5.5)+0.86*spike);
    return tonemapAgX(col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=1.0/iResolution.y;
    vec2 p=(2.0*fragCoord-iResolution.xy)*px+vec2(0.14,0.0);
    vec3 c=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(float(i%2),float(i/2))-0.5;
        c+=0.25*plate(p+sub*px,6.2831853*fract(iTime/3.0),px*0.66);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
