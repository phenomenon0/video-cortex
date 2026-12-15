#version 300 es
// Volumetric Clouds | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-volumetric-clouds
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
// Cumulus at golden hour. Trace a finite slab with footprint-filtered density,
// a short march toward the sun and Beer-Powder lighting above layered ridges.
// @render time=4.0
// @variant QUALITY=1
// @variant QUALITY=3
// @variant DEBUG_MODE=4
// @variant DEBUG_MODE=5
// @variant DEBUG_MODE=6
#define QUALITY 2      // 1 interactive | 2 balanced | 3 still
#define DEBUG_MODE 0   // 0 final | 4 march cost | 5 opacity / density | 6 direct / ambient

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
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
// Filtered 3D fBm matching fbm(p, octaves, 2.02, 0.5) at full detail. Supply the larger of the pixel footprint and the step length in lattice cells. Bands fade out at two samples per cell.
float fbmVolumeLod(vec3 p, int octaves, float footprint) {
    const mat3 rotation = mat3(0.00, 0.80, 0.60,
                               -0.80, 0.36, -0.48,
                               -0.60, -0.48, 0.64);
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.02 * (rotation * p) + vec3(17.13, -3.71, 5.29);
        amplitude *= 0.5;
        width *= 2.02;
    }
    // Keep the original normalization even when only the first band is resolved.
    return sum / (2.0 * (1.0 - exp2(-float(count))));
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

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Relative luminance of linear Rec.709 / sRGB color.
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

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

// ---- shader-skills library: volume ----
// Henyey-Greenstein phase function. g in (-1, 1): > 0 forward (silver linings), < 0 backward.
float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}
// Two-lobe Henyey-Greenstein: a forward lobe gF and a backward lobe gB, mixed by w (weight of the forward lobe). Keeps the silver lining while clouds lit from behind the camera still show detail.
float phaseDualHG(float mu, float gF, float gB, float w) {
    return mix(phaseHG(mu, gB), phaseHG(mu, gF), w);
}
// Beer-Powder lighting term for clouds: 2 e^-d (1 - e^-2d), where d is optical depth toward the sun. Darkens cloud edges that face the light like powdered sugar. Not energy-conserving; use it on the direct term only.
float beerPowder(float d) { return 2.0 * exp(-d) * (1.0 - exp(-2.0 * d)); }
// One energy-conserving step of volume integration. sigmaT is extinction per unit length (RGB for tinted media), inScatter is in-scattered radiance at this point (including sigmaS, phase and light), ds is step length. Accumulates into radiance and transmittance. At zero extinction the source contributes inScatter * ds.
void volumeStep(inout vec3 radiance, inout vec3 transmittance, vec3 sigmaT, vec3 inScatter, float ds) {
    vec3 tau = sigmaT * ds;
    vec3 stepT = exp(-tau);
    // (1 - exp(-x)) / x loses precision near zero. Use its Taylor limit per channel.
    vec3 x = min(tau, vec3(0.05));
    vec3 thin = 1.0 + x * (x * (1.0 / 6.0 - x / 24.0) - 0.5);
    vec3 weight = mix(thin, (1.0 - stepT) / max(tau, vec3(0.05)), step(vec3(0.05), tau));
    radiance += transmittance * inScatter * (ds * weight);
    transmittance *= stepT;
}

// ---- shader-skills library: atmosphere ----
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Heat ramp for a value in [0,1]: black, blue, magenta, orange, yellow, white.
vec3 debugHeat(float t) {
    t = clamp(t, 0.0, 1.0);
    return clamp(vec3(1.5 * t, 1.6 * t * t * t - 0.1, 0.9 * sin(PI * t) + 0.2 * t * t), 0.0, 1.0);
}

// ---- shader ----
// ---- art controls ----
const vec3  SUN_DIR = normalize(vec3(0.305, 0.102, -1.0));
const vec3  SUN_COLOR = vec3(1.7, 0.49, 0.11);
const float CLOUD_BOTTOM = 1.09;
const float CLOUD_TOP = 4.4;
const float COVERAGE = 0.48;       // 0 = clear, 1 = overcast
const float DENSITY = 22.0;
const float WIND = 0.044;
const float EXPOSURE = 1.0;

#if QUALITY == 1
const int STEPS = 72;
const int LIGHT_STEPS = 3;
const int OCTAVES = 4;
#elif QUALITY == 3
const int STEPS = 320;
const int LIGHT_STEPS = 8;
const int OCTAVES = 6;
#else
const int STEPS = 208;
const int LIGHT_STEPS = 5;
const int OCTAVES = 5;
#endif

// A convergence line feeds a deep cell in the west and shallow scud to the east.
float cloudDensity(vec3 p, int octaves, float footprint) {
    float h = (p.y - CLOUD_BOTTOM) / (CLOUD_TOP - CLOUD_BOTTOM);
    if (h <= 0.0 || h >= 1.0) return 0.0;
    float wind = iTime * WIND;
    vec3 q = p + vec3(wind + 0.46*h, -0.32*wind, 0.13*wind);
    float x = q.x + 1.8;
    float tower = exp(-0.34*x*x - 0.32*(p.z+8.0)*(p.z+8.0));
    float cap = 0.19 + 0.61*tower + 0.08*smoothstep(2.6,4.6,q.x);
    float field = min((h-0.052)*2.5, cap-h);
    field -= 0.14*abs(p.z+8.5) + 0.51*exp(-2.9*(q.x-3.06)*(q.x-3.06));
    field += (COVERAGE-0.48)*2.2;
    float n = fbmVolumeLod(q*0.91, octaves, footprint*0.91);
    field += 0.94*n;
    if(field < -0.24) return 0.0;
    // Fold the fine spectrum to leave rounded lobes between turbulent seams.
    vec3 r = q*2.6 + vec3(n, 0.6*n-0.7*wind, -n);
    // Fade unresolved folds toward their mean, including on long light steps.
    float band = footprint*2.6;
    float erosion = mix(abs(gradientNoise(r)),0.19,smoothstep(0.24,0.54,band));
    erosion += 0.51*mix(abs(gradientNoise(2.13*r+4.8)),0.19,smoothstep(0.24,0.54,band*2.13));
    erosion += 0.30*mix(abs(gradientNoise(4.31*r-1.7)),0.19,smoothstep(0.24,0.54,band*4.31));
    erosion += 0.16*mix(abs(gradientNoise(8.76*r+8.9)),0.19,smoothstep(0.24,0.54,band*8.76));
    field += (min(erosion,1.12)-0.41)*0.23;
    return DENSITY*smoothstep(-0.062,0.13,field)*smoothstep(0.0,0.05,h)*(1.0-smoothstep(0.88,1.0,h));
}

// Alpine ridges. The valley opens toward the setting sun.
float mountain(vec2 p) {
    float west = abs(p.x+0.21*p.y);
    return -3.42 - 2.7*smoothstep(-16.0,-8.0,p.y) + 0.052*(-p.y) + 1.25*smoothstep(0.0,8.0,west)
         + 3.4*(ridgedFbm(p*0.15+2.1,7)-0.42) + 3.3*fbmLod(p*0.09,5,0.002);
}

vec3 horizon(vec3 rd, float pixelAngle) {
    float mu = max(dot(rd,SUN_DIR),0.0);
    float y = max(rd.y,0.0);
    vec3 sky = mix(vec3(0.012,0.064,0.157),vec3(1.12,0.29,0.084),exp(-10.0*y));
    sky += SUN_COLOR*(0.12*pow(mu,14.0)+1.8*pow(mu,172.0)+5.0*pow(mu,1700.0));
    // Wind-stretched ice filaments on a distant, optically thin sheet.
    if (y>0.1 && DENSITY>0.0 && COVERAGE>0.0) {
        vec2 ice = rd.xz/y + vec2(iTime*WIND*0.24,0.0);
        ice.y += 0.32*fbmLod(ice*2.1,5,2.1*pixelAngle/y/y);
        ice.y += 0.09*fbmLod(ice*8.0,4,8.0*pixelAngle/y/y);
        float veil = fbmLod(ice*vec2(2.4,8.1),6,8.1*pixelAngle/y/y);
        sky += vec3(0.12,0.069,0.047)*smoothstep(0.1,0.36,y)*smoothstep(0.04,0.45,veil)*COVERAGE;
    }
    sky += SUN_COLOR*55.0*sunDisk(rd,SUN_DIR,0.013,pixelAngle);
    if(rd.y < 0.15) {
        float t = 7.0;
        for(int i=0; i<340; i++) {
            vec3 p = rd*t;
            float gap = p.y-mountain(p.xz);
            if(gap < 0.0) {
                float lo=t-0.16, hi=t;
                for(int k=0;k<6;k++) {
                    float m=0.5*(lo+hi);
                    if(m*rd.y>mountain(rd.xz*m)) lo=m;
                    else hi=m;
                }
                p=rd*hi;
                vec2 e=vec2(pixelAngle*t,0.0);
                vec3 normal=normalize(vec3(mountain(p.xz-e)-mountain(p.xz+e),
                    2.0*e.x,mountain(p.xz-e.yx)-mountain(p.xz+e.yx)));
                float shade=1.0;
                for(int j=1;j<=18;j++) {
                    float d=0.031*float(j*j);
                    vec3 v=p+SUN_DIR*d;
                    shade=min(shade,smoothstep(-0.07,0.09,(v.y-mountain(v.xz)+0.015)/d));
                }
                float snow=smoothstep(-0.3,0.6,p.y+normal.y-0.5);
                vec3 rock = vec3(0.006,0.012,0.025)*(0.65+normal.y)*(1.0+3.0*snow);
                rock += SUN_COLOR*shade*max(dot(normal,SUN_DIR),0.0)*(0.18+0.7*snow);
                float mist = 0.54+0.85*exp(-abs(p.y+1.8));
                float fog=1.0-exp(-0.0011*mist*(t-10.0)*(t-10.0));
                sky = mix(rock,vec3(0.23,0.114,0.105)+SUN_COLOR*pow(mu,23.0)*0.68,fog);
                break;
            }
            t+=0.16;
            if(t>58.0) break;
        }
    }
    return sky;
}

vec3 render(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(0.0,0.3,0.0);
    mat3 cam = cameraMatrix(ro,ro+vec3(0.0,0.188,-1.0),0.0);
    vec3 rd = cameraRay(cam,uv,3.25);
    float pixelAngle = 2.0/(iResolution.y*3.25);
    vec3 sky = vec3(0.0);
#if DEBUG_MODE == 0
    // Subpixel terrain samples soften narrow skylines without doubling the volume march.
    sky = horizon(rd,pixelAngle);
#if QUALITY > 1
    if(rd.y < 0.14) {
        vec3 delta = (cam[0]*0.38+cam[1]*0.26)*pixelAngle;
        sky = (sky+horizon(normalize(rd+delta),pixelAngle)+horizon(normalize(rd-delta),pixelAngle))/3.0;
    }
#endif
#endif
    if(rd.y<=0.0 || COVERAGE<=0.0 || DENSITY<=0.0) return sky;
    float t0 = max((CLOUD_BOTTOM-ro.y)/rd.y,3.0/-rd.z);
    float t1 = min((CLOUD_TOP-ro.y)/rd.y,14.0/-rd.z);
    if(t1<=t0) return sky;
    float dt = (t1-t0)/float(STEPS);
    // Fixed screen-space jitter avoids temporal crawling in this single pass.
    float t = t0 + dt*(0.23+0.54*hash12(floor(fragCoord)));
    float mu = dot(rd,SUN_DIR);
    float viewWidth = dt*0.25;
    float phase = 4.0*PI*phaseDualHG(mu,0.72,-0.25,0.65);
    vec3 radiance=vec3(0.0), transmittance=vec3(1.0);
    float lightAcc=0.0,ambientAcc=0.0;
    int steps=0;
    for(int i=0;i<STEPS;i++) {
        vec3 p = ro + rd*t;
        float h = (p.y-CLOUD_BOTTOM)/(CLOUD_TOP-CLOUD_BOTTOM);
        float sigma = cloudDensity(p,OCTAVES,max(viewWidth,t*pixelAngle));
        if(sigma>0.001) {
            // Short segments next to the sample resolve the bright cloud rim.
            float depth=0.0, start=0.0;
            for(int j=0;j<LIGHT_STEPS;j++) {
                float u = float(j+1)/float(LIGHT_STEPS);
                float end = 2.7*u*u;
                float ds = end-start;
                depth += cloudDensity(p+SUN_DIR*(start+0.5*ds),4,ds*0.22)*ds;
                start=end;
            }
            float single = mix(exp(-depth),beerPowder(depth),0.32-0.21*mu);
            vec3 sunlight = SUN_COLOR*(0.48*phase*single+0.88*exp(-depth*0.155));
            vec3 ambient = vec3(0.036,0.052,0.105)*((0.42+2.85*h)*(0.65+0.7*exp(-sigma*0.11)));
            float before=transmittance.x;
            volumeStep(radiance,transmittance,vec3(sigma),sigma*(sunlight+ambient),dt);
            lightAcc += luminance(sunlight)*(before-transmittance.x);
            ambientAcc += luminance(ambient)*(before-transmittance.x);
        }
        steps++;
        if(transmittance.x<0.003) break;
        t+=dt;
    }
#if DEBUG_MODE == 4
    return debugHeat(float(steps) / float(STEPS));
#elif DEBUG_MODE == 5
    float middle = cloudDensity(ro + rd * (t0 + 0.5 * (t1 - t0)), OCTAVES, max(viewWidth, 0.5 * (t0 + t1) * pixelAngle));
    return vec3(1.0 - transmittance.x, middle / max(DENSITY, 1e-4), 0.0);
#elif DEBUG_MODE == 6
    return vec3(lightAcc, 4.0 * ambientAcc, 0.0);
#else
    return sky * transmittance + radiance;
#endif
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 col = render(fragCoord);
#if DEBUG_MODE == 0
    col = linearToSrgb(tonemapAgX(col * EXPOSURE)) + ditherTPDF(fragCoord, iFrame);
#endif
    fragColor = vec4(col, 1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
