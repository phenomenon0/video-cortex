#version 300 es
// Noise Terrain Map | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-noise-terrain-map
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
// Melt season • a top-down relief map. Warped broad hills, ridged mountains
// and cellular breakup feed a separate contour network. Artistic hydrology.
// @render time=2.0
#define DEBUG_MODE 0 // 0 shaded biome map | 1 height | 2 normals | 5 river mask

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
// Screen-filtered 2D fBm with the same spectrum as fbm(p, octaves). Pass the pixel width in input lattice cells. Each octave fades between 4 and 2 pixels per cell. Unresolved bands contribute their mean (zero).
float fbmLod(vec2 p, int octaves, float footprint) {
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    const mat2 rotation = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.01 * (rotation * p) + vec2(17.13, -3.71);
        amplitude *= 0.5;
        width *= 2.01;
    }
    // Normalize by the requested spectrum so removing detail never boosts the remaining bands.
    return 1.4 * sum / (2.0 * (1.0 - exp2(-float(count))));
}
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
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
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
const int OCTAVES = 5;
const float WORLD_SCALE = 5.0;
const float RIVER_WIDTH = 0.10;
const float CURRENT = 0.32;

// z is signed depth, xy are transverse and upstream coordinates, w is
// the tributary weight. Both the water and relief use this catchment.
struct Basin {
    vec4 stream;
    float height;
    float gravel;
};

Basin basin(vec2 p) {
    float y = p.y + 0.11*sin(p.x*1.3)+0.18*sin(p.x*0.43);
    float bedrock = hybridTerrainHeight(p*0.32+vec2(2.3,-1.2), OCTAVES);
    float folds = fbm(p*0.57,4);
    float talus = fbm(p*5.2,3);
    float massif = fbm(p*0.21+vec2(2.7,4.9),4);
    float spine = 1.94*sin(y*0.78)+0.42*sin(y*1.39+0.2);
    float tangent = 1.51*cos(y*0.78)+0.58*cos(y*1.39+0.2);
    float x = (p.x-spine-0.65*folds)*inversesqrt(1.0+0.34*tangent*tangent);
    float bend = 1.18*sin(y*0.78)+0.81*sin(y*1.39+0.2);
    // Point bars grow on the inside of bends. On exposed outside banks
    // the bedrock runs directly to the water and confines the channel.
    float inner = smoothstep(-0.52,0.47,-bend*x);
    float rock = bedrock-0.60;
    float bench = abs(x)-0.73*inner+1.65*massif+0.45*folds+0.57*rock;
    float width = RIVER_WIDTH*(4.6+2.1*inner-1.8*massif+1.25*folds);
    float uvBar = x+0.11*sin(2.4*y)+0.24*folds;
    float bar = fbm(vec2(uvBar*4.5,y*0.89),4);
    float depth = width-abs(x)+0.17*talus+0.23*bar
                - inner*max(0.0,bar+0.21)*0.88-0.13*rock;
    // Tributary thalwegs are minima of the same warped cross-section
    // that builds the spurs. Resistance diverts each creek around rock.
    float r = abs(p.x);
    float divide = 0.55*folds+0.27*rock+0.073*talus;
    float west = y-0.29*r-0.36*sin(1.69*r)+divide;
    float east = y-2.91-0.43*(r-1.08)+divide-0.26*sin(2.3*r);
    float w = length(vec2(west,max(0.0,p.x)));
    float a = length(vec2(east,max(0.0,1.01-p.x)));
    float side = min(w,a);
    float crossValley = w<a ? west : east;
    float reach = 1.0-smoothstep(3.5,6.9,r);
    float creek = RIVER_WIDTH*reach*(0.88-0.082*r)-side-0.07*(1.0-reach);
    float tributary = smoothstep(-0.04,0.08,creek-depth);
    depth = max(depth,creek);
    vec2 st = mix(vec2(x,y),vec2(crossValley,r),step(0.5,tributary));

    float spur = smoothstep(0.08,1.62,side+0.17*folds);
    float highland = smoothstep(0.13,5.3,abs(p.x)+massif*2.7+folds+0.14*y);
    float bluff = smoothstep(0.0,1.56,bench);
    float relief = clamp(0.60+1.49*rock+0.16*folds,0.07,0.96);
    float wall = (0.14*bluff+0.67*highland)*relief;

    float valley = mix(0.004*r*r,wall,spur);
    float bank = max(0.0,-depth);
    // The main channel has a continuous falling surface. Blend the
    // tributary floors down to this datum as they enter the floodplain.
    float h = 0.12+0.0028*y + min(wall,valley)
              * smoothstep(0.0,2.41,max(0.0,abs(x)-0.33+0.44*folds))
              * smoothstep(0.0,0.36,max(0.0,abs(x)-width-0.17*talus-0.23*bar+0.13*rock))
              + 0.009*smoothstep(0.0,0.23,bank);
    float gravel = inner*0.28+0.23*bar+0.18*talus+0.062*(1.0-spur)-0.23*highland;
    return Basin(vec4(st,depth,tributary),h,gravel);
}

vec2 terrainMapFields(Basin b,float e) {
    return vec2(b.height,smoothstep(-0.75*e,0.75*e,b.stream.z));
}

float sunlight(vec2 p,float h,vec2 sun) {
    float horizon = 0.0;
    float t = 0.037;
    for(int i=0;i<22;i++) {
        horizon = max(horizon,(basin(p+sun*t).height-h)/t);
        t *= 1.247;
    }
    return 1.0-smoothstep(0.092,0.198,horizon);
}

// Jittered crown footprint, lit cone and tapered projected shadow.
// Components are coverage, sun-facing needles and ground occlusion.
vec3 trees(vec2 p,vec2 sun,float density,float e) {
    vec2 q = p*14.5;
    vec3 result = vec3(0.0);
    float aa = min(0.48,7.25*e);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
        vec2 id = floor(q)+vec2(i,j);
        vec2 rnd = hash22(id);
        vec2 d = q-id-0.5-(rnd-0.5)*0.88;
        float size = hash12(id+5.8);
        float presence = smoothstep(size-0.13,size+0.13,density);
        float radius = 0.16+0.30*hash12(id-12.2);
        float crown = (1.0-smoothstep(radius-aa,radius+aa,length(d)))*presence;
        float lit = clamp(0.43+0.81*dot(d,sun)/radius,0.0,1.0);
        float t = clamp(-dot(d,sun),0.0,1.15*radius+0.35);
        float shadow = presence*(1.0-smoothstep(-aa,aa,length(d+sun*t)-radius+0.29*t));
        result.z = max(result.z,shadow);
        if(crown>result.x) result.xy = vec2(crown,lit*(0.71+0.54*rnd.y));
    }
    return result;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = (2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec2 p = mat2(0.91,0.415,-0.415,0.91)*uv*WORLD_SCALE*0.91+vec2(-0.12,0.41);
    float e = 1.82*WORLD_SCALE/iResolution.y;
    Basin b = basin(p);
    vec2 field = terrainMapFields(b,e);
    float h = field.x;
    vec2 dx = vec2(e,0.0), dy = dx.yx;
    vec2 east = vec2(basin(p+dx).height,basin(p-dx).height);
    vec2 north = vec2(basin(p+dy).height,basin(p-dy).height);
    vec2 slope = vec2(east.x-east.y,north.x-north.y)/(2.0*e);
    vec3 n = normalize(vec3(-slope.x,0.48,-slope.y));
    vec3 col;
#if DEBUG_MODE == 1
    col = vec3(h);
#elif DEBUG_MODE == 2
    col = n*0.5+0.5;
#elif DEBUG_MODE == 5
    col = vec3(field.y);
#else
    vec2 sun = normalize(vec2(-0.99,0.14));
    float shadow = sunlight(p,h,sun);
    float sky = fbm(p*0.34+vec2(3.5-iTime*0.093,0.05*iTime),5);
    float beam = shadow*(1.0-0.77*smoothstep(0.06,0.42,sky));
    float cavity = (east.x+east.y+north.x+north.y-4.0*h)/e;
    float ao = 1.0-0.36*smoothstep(0.0,0.6,cavity);
    float sunlit = max(dot(n,normalize(vec3(sun.x,0.31,sun.y))),0.0);
    vec3 direct = vec3(4.2,2.81,1.65)*beam;
    vec3 ambient = vec3(0.154,0.237,0.354)*(0.51+0.49*n.y);
    float grain = fbm(p*19.0,3);
    float clump = fbm(p*1.71,5);
    float d = b.stream.z;
    float gravel = (1.0-smoothstep(0.01,0.13,-d-b.gravel+0.34*clump+0.10*grain))
                 *smoothstep(0.72,0.98,n.y);
    float wet = 1.0-smoothstep(0.01,0.13,-d+0.085*grain);
    float crag = smoothstep(0.23,0.39,h+0.14*clump+0.23*(1.0-n.y));
    float snow = smoothstep(0.455,0.545,h+0.19*clump+0.047*grain
                           -0.043*sunlit+0.013*cavity);
    vec3 rock = srgbToLinear(vec3(0.39,0.37,0.34))*(1.0+0.42*grain);
    vec3 grass = srgbToLinear(vec3(0.63,0.41,0.17))*(1.0+0.61*clump+0.35*grain);
    vec3 soil = mix(grass,rock,crag);
    soil = mix(soil,srgbToLinear(vec3(0.86,0.93,1.0)),snow);
    vec3 shingle = srgbToLinear(vec3(0.74,0.69,0.61))*(1.0+0.61*grain-0.6*wet);
    soil = mix(soil,shingle,gravel);
    // Powder fills small crevices and returns diffuse skylight.
    ambient = mix(ambient,vec3(0.19,0.29,0.44),0.34*snow);
    ao = mix(ao,1.0,0.34*snow);
    float forest = smoothstep(0.04,0.41,-d-0.41*b.gravel+0.19*grain)
                 * (1.0-smoothstep(0.17,0.29,h+0.23*clump))*(1.0-gravel);
    vec3 pine = trees(p,sun,forest,e)*smoothstep(0.0,0.05,forest);
    float autumn = smoothstep(0.16,0.45,fbm(p*1.86+9.2,4)+0.47*grain);
    vec3 needles = mix(srgbToLinear(vec3(0.145,0.235,0.193)),
                       srgbToLinear(vec3(0.96,0.52,0.08)),autumn);
    soil = mix(soil,needles*0.53,forest);
    col = soil*(ambient+direct*sunlit*(1.0-0.86*pine.z))*ao;
    col = mix(col,needles*(ambient+direct*pine.y),pine.x);
    vec2 flow = b.stream.xy*vec2(9.0,3.1);
    flow.y += iTime*CURRENT*3.1;
    float streak = fbmLod(flow+0.63*gradientNoise(p*3.0),4,e*8.0);
    float ripple = fbmLod(flow*2.1+vec2(4.5,iTime*CURRENT),3,e*16.0);
    // At a confluence, attenuate both sets of moving streaks in the
    // mixing zone rather than sweeping the texture through the land.
    float mixing = 4.0*b.stream.w*(1.0-b.stream.w);
    streak *= 1.0-mixing;
    ripple *= 1.0-mixing;
    float deep = max(0.0,d*(1.0+1.6*b.stream.w)+0.11*streak);
    vec3 transmittance = exp(-vec3(13.0,5.5,4.7)*deep);
    vec3 water = mix(vec3(0.002,0.053,0.074),vec3(0.25,0.61,0.45),transmittance);
    water *= (0.25+0.83*beam)*(1.0+0.32*streak);
    float foam = smoothstep(0.18,0.47,streak+0.68*ripple+0.16*grain);
    water += (0.26+beam)*foam*(1.0-smoothstep(0.02,0.22,d));
    water += beam*smoothstep(0.33,0.62,ripple+0.22*grain)*vec3(0.32,0.41,0.46);
    water += vec3(0.021,0.041,0.067)*(0.63+0.44*ripple);
    col = mix(col,water,field.y);
    // A thin layer of blue air remains deepest over the valley floor.
    col += vec3(0.003,0.006,0.012)*exp(-4.0*max(0.0,h-0.12));
    col *= 1.0-0.32*smoothstep(0.25,4.5,dot(uv,uv));
    col = linearToSrgb(tonemapAgX(col*1.26));
#endif
    fragColor = vec4(col+ditherTPDF(fragCoord,iFrame),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
