#version 300 es
// float hybridTerrainHeight(vec2 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-060-hybridTerrainHeight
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
// Firewater — low sun over a travertine vent
// @render time=0.5
#define DEBUG_MODE 0 // 1 elevation | 2 normals | 5 inundation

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
// Ridged multifractal: inverted |noise| creates sharp crests; each octave is weighted by the previous one, so detail gathers along ridges.
float ridgedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = 1.0 - abs(gradientNoise(p) * 1.4);
        n *= n;
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 2.0, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / max(norm, 1e-8);
}
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}
// Bounded hybrid terrain recipe: broad gradient fBm, warped ridged detail and cellular breakup. This is an artistic composition, not Musgrave's named hybrid-multifractal algorithm. Coordinates are warped before all three fields are sampled; octaves is clamped to [1, FBM_MAX_OCTAVES].
float hybridTerrainHeight(vec2 p, int octaves) {
    int count = clamp(octaves, 1, FBM_MAX_OCTAVES);
    vec2 warp = vec2(fbm(p * 0.35, count), fbm(p * 0.35 + vec2(19.1, -7.3), count));
    vec2 q = p + 0.8 * warp;
    float broad = 0.5 + 0.5 * fbm(q * 0.45, count);
    float ridges = ridgedFbm(q * 1.7, count);
    float cells = 1.0 - clamp(voronoi(q * 2.5, 0.75).x, 0.0, 1.0);
    return clamp(0.45 * broad + 0.45 * ridges + 0.10 * cells, 0.0, 1.0);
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
const int OCTAVES = 5;
const float SURGE = 0.003;
const float STEAM = 1.0;

// Distance through the mineral succession, from blue throat to dry crust.
float field(vec2 p) {
    vec2 q = p + 0.115*vec2(fbm(p*1.4,3),fbm(p*1.4+9.1,3));
    float h = hybridTerrainHeight(q*1.18+3.2,OCTAVES);
    float r = length(q*vec2(0.88,1.14));
    float spill = exp(-5.2*abs(q.y+0.19-0.25*sin(q.x*3.0)));
    float outlet = abs(q.x-0.64+0.16*sin(q.y*6.0)+0.23*q.y);
    spill += 1.5*exp(-4.3*outlet)*smoothstep(0.5,1.2,-q.y);
    return 0.76*(r-0.87) + (h-0.5)*0.94 - 0.31*spill;
}

// Round the risers and flatten the treads. Remaining pools collect on low shelves.
vec2 relief(vec2 p) {
    float h = field(p);
    float u = h*7.5;
    float stepH = floor(u)+smoothstep(0.35,0.91,fract(u));
    float crust = mix(u,stepH,0.73)*0.018;
    float z = min(h,0.0)*0.55 + 0.092*tanh(crust*9.0)
        + (0.011+0.029*smoothstep(0.27,0.84,h))*fbm(p*4.8,4);
    return vec2(z,h);
}

float waves(vec2 p,float t) {
    vec2 wind=vec2(cos(t),sin(t));
    float r=length(p-vec2(-0.21,0.08));
    float cap=fbm(p*vec2(11.0,36.0)+0.42*wind,3);
    float phase=61.0*r-4.0*t+0.85*cap;
    float packet=0.55+0.45*cos(0.5*phase+0.3*sin(t));
    float arc=sin(phase)*packet;
    return 0.00132*cap+0.00182*arc*exp(-2.6*r)*smoothstep(0.0,0.05,r);
}

vec3 photograph(vec2 fragCoord) {
    vec2 uv = (2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t = TAU*fract(iTime/3.0);
    vec3 eye = vec3(0.11,-2.84,1.77);
    vec3 f = normalize(vec3(0,2.84,-1.89));
    vec3 rd = normalize(f*2.54+vec3(uv.x,-f.z*uv.y,f.y*uv.y));
    vec3 sun = normalize(vec3(-0.23,0.92,0.43));
    // Fixed bottom keeps dry rock stationary during a surge.
    const float bottom = -0.009;
    vec2 base = eye.xy + rd.xy*((bottom-eye.z)/rd.z);
    float px = clamp(-eye.z/(rd.z*iResolution.y),0.002,0.018);
    vec2 ray = rd.xy/rd.z;
    // Intersect the height graph from above down to the water plane.
    float lo=0.0, hi=0.15;
    for(int i=1;i<=22;i++){
        float z=0.15*(1.0-float(i)/22.0);
        if(relief(base+ray*z).x>=bottom+z){lo=z;break;}
        hi=z;
    }
    for(int i=0;i<5;i++){
        float z=0.5*(lo+hi);
        if(relief(base+ray*z).x>=bottom+z) lo=z;
        else hi=z;
    }
    vec2 p=base+ray*lo;
    vec2 hit=relief(p);
    float h=hit.y;
    float sea = SURGE*sin(t);
    vec2 surface=base+ray*(sea-bottom);
    vec2 dx=vec2(px*0.66,0.0),dy=dx.yx;
    vec2 slope=vec2(relief(p+dx).x-relief(p-dx).x,relief(p+dy).x-relief(p-dy).x)/(2.0*dx.x);
    float shadow=1.0;
    float reach=0.009;
    for(int i=0;i<10;i++){
        float rise=relief(p+sun.xy*reach).x-max(sea,hit.x);
        shadow=min(shadow,smoothstep(-0.09,0.12,sun.z+(0.002-rise)/reach));
        reach*=1.58;
    }
    float grit=fbm(p*44.0,3);
    float vein=fbm(p*9.3,4);
    float wet=1.0-smoothstep(0.0,0.033,hit.x-sea);
    float age=h+0.11*vein+0.048*grit;
    vec3 mat=mix(vec3(0.94,0.50,0.028),vec3(0.47,0.074,0.009),smoothstep(0.0,0.21,age));
    mat=mix(mat,vec3(0.86,0.79,0.66),smoothstep(0.29,0.405,age));
    mat=mix(mat,vec3(0.037,0.031,0.029),smoothstep(0.44,0.77,age+vein*0.36));
    // Thin interleaved ochre precipitate and white sinter along level rims.
    float band=0.5+0.5*cos(119.0*h+2.4*vein);
    mat*=mix(vec3(1.0),vec3(0.74,0.55,0.35),band*(1.0-smoothstep(0.22,0.59,h)));
    mat*= (1.0+0.48*grit+0.35*vein)*(1.0-0.38*wet);
    vec3 n=normalize(vec3(-slope-(0.06+0.09*wet)*gradientNoiseD(p*51.0).yz,1.0));
    vec3 halfV=normalize(sun-rd);
    float spec=pow(max(dot(n,halfV),0.0),mix(15.0,95.0,wet));
    vec3 key=vec3(3.8,2.55,1.42);
    vec3 sky=vec3(0.135,0.21,0.31);
    vec3 land=mat*sky*(0.4+0.6*n.z)+key*shadow*
        (mat*max(dot(n,sun),0.0)+spec*(0.007+0.67*wet));

    vec2 grad=vec2(waves(surface+dx,t)-waves(surface-dx,t),waves(surface+dy,t)-waves(surface-dy,t))/(2.0*dx.x);
    vec3 wn=normalize(vec3(-grad,1.0));
    float depth=max(0.0,sea-relief(surface-grad*0.07).x);
    vec3 trans=exp(-depth*vec3(83.0,18.0,8.0));
    vec3 water=mix(vec3(0.001,0.012,0.072),vec3(0.72,0.82,0.32)*(0.84+0.28*grit),trans);
    water+=vec3(0.0,0.28,0.28)*exp(-depth*8.0);
    float fres=0.021+0.979*pow(clamp(1.0+dot(rd,wn),0.0,1.0),5.0);
    float glow=pow(max(dot(reflect(rd,wn),sun),0.0),23.0);
    water=water*(0.23+0.77*shadow)*(1.0-fres)+fres*(sky*0.72+key*glow*0.13*shadow);
    water+=key*shadow*pow(max(dot(wn,halfV),0.0),820.0)*2.2;
    float line=sea+waves(p,t)-hit.x;
    float cover=smoothstep(-0.001,0.001,line);
    vec3 color=mix(land,water,cover);
    // Backlit drifting condensate, integrated above the mouth.
    float mist=0.0;
    for(int i=0;i<9;i++){
        float z=0.025+float(i)*0.051;
        vec2 q=base+ray*z;
        vec2 v=q-vec2(1.15,0.21)*z;
        vec2 core=v-vec2(-0.21,0.08);
        float plume=exp(-14.0*dot(core,core))+0.42*exp(-7.5*dot(v-0.27,v-0.27));
        float vapor=fbm(v*vec2(3.1,5.0)+vec2(0.32*cos(t+z*3.0),0.24*sin(t+z*3.0))+z*1.8,4);
        mist+=plume*smoothstep(-0.19,0.53,vapor)*0.079*smoothstep(hit.x,hit.x+0.03,z);
    }
    color=mix(color,vec3(1.6,1.31,0.97),clamp(STEAM*mist,0.0,1.0));
    color=mix(color,vec3(0.72,0.62,0.55),smoothstep(0.95,5.8,base.y)*0.21);
    color*=1.0-min(0.65,0.122*dot(uv,uv));
#if DEBUG_MODE == 1
    color=vec3(0.5+hit.x*2.0);
#elif DEBUG_MODE == 2
    color=n*0.5+0.5;
#elif DEBUG_MODE == 5
    color=vec3(cover);
#else
    color=tonemapAgX(max(color,vec3(0.0))*1.16);
#endif
    return color;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 sum=vec3(0.0);
    for(int i=0;i<4;i++) {
        vec2 tap=vec2(0.375,0.125);
        if(i==1) tap=vec2(-0.125,0.375);
        if(i==2) tap=vec2(-0.375,-0.125);
        if(i==3) tap=vec2(0.125,-0.375);
        sum+=photograph(fragCoord+tap);
    }
    vec3 result=sum*0.25;
#if DEBUG_MODE == 0
    result=linearToSrgb(result);
#endif
    fragColor=vec4(result,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
