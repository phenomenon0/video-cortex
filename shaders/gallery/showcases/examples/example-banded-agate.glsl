#version 300 es
// Banded Agate | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-banded-agate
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
// Backlit agate cross-section: iron-oxide rind, chalcedony growth bands and a faceted quartz pocket.
// @render time=2.5
// @variant DEBUG_MODE=3
#define DEBUG_MODE 0   // 0 final | 3 quartz, chalcedony and rind masks

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }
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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}

// ---- shader-skills library: pattern ----
// Box-filtered stripes along x with period 1 and duty cycle 0.5. Returns 0..1.
float filteredStripes(float x, float w) {
    w = max(w, 1e-4);
    float a = x + 0.5 * w, b = x - 0.5 * w;
    float ia = floor(a) * 0.5 + max(fract(a) - 0.5, 0.0);
    float ib = floor(b) * 0.5 + max(fract(b) - 0.5, 0.0);
    return (ia - ib) / w;
}

// ---- shader-skills library: shading ----
// Rim light from the viewing angle: strongest at silhouettes.
float rimLight(vec3 n, vec3 v, float power) {
    return pow(clamp(1.0 - dot(n, v), 0.0, 1.0), power);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Khronos PBR Neutral: leaves [0, ~0.76] almost untouched and compresses only highlights, preserving hue.
vec3 tonemapNeutral(vec3 c) {
    const float startCompression = 0.76;
    const float desaturation = 0.15;
    c = max(c, 0.0);
    float x = min(c.r, min(c.g, c.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression) return c;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float BAND_COUNT = 27.0;
const float BACKLIGHT = 1.25;
const float DRIFT = 0.035;

// Long axis lies across the cut. Height units are in half the short diameter.
const float TILT = 0.742;
const float THICK = 0.315;
const float ANGLE = -0.31;
const float SCALE = 1.145;

float host(vec2 p) {
    vec2 a = p;
    a.y += 0.095*sin(p.x*2.9+0.7)-0.045*p.x;
    a.x *= 0.647+0.051*p.y;
    float d = length(a)+0.035*sin(3.7*p.x+1.5*p.y);
    return d + 0.084*gradientNoise(1.66*p+vec2(3.2,0.8))
             + 0.038*abs(gradientNoise(3.2*p+1.7));
}

// A second set of fronts grows off local protrusions. As they overtake
// the wall bands they meet in sharp cusps. A level deposit fills one end.
float zone(vec2 p, float wall, float cloud) {
    vec2 q = p+0.035*vec2(cloud,gradientNoise(4.0*p));
    float f = 0.82*wall+0.18*length((q+vec2(0.18,0.03))*vec2(0.75,1.0));
    float bud = max(1.08-length(q-vec2(0.96,0.63)),
                    1.16-length(q-vec2(1.29,0.09)));
    bud = max(bud,1.26-length(q-vec2(-0.96,-0.86)));
    bud = max(bud,1.06-length(q-vec2(-0.78,0.78)));
    bud = max(bud,1.19-length(q-vec2(0.55,-0.95)));
    f = max(f,bud);
    float pool = -1.21*p.y+0.045+0.056*p.x;
    return mix(max(f,pool),wall,smoothstep(0.61,1.01,wall));
}

// Laminae share one coordinate. Count controls fine periodic structure,
// while the large changes of mineral content have independent boundaries.
vec3 chalcedony(float f, float fw, float cloud, float silk, float ox, float lamp) {
    float phase = BAND_COUNT*(f+0.026*sin(21.0*f)+0.0058*sin(63.0*f+0.4));
    float width = fw*BAND_COUNT*max(0.15,1.0+0.546*cos(21.0*f)+0.3654*cos(63.0*f+0.4));
    float stripes = filteredStripes(phase, width+0.16);
    float sub = filteredStripes(phase*3.8,width*3.8+0.06);
    float lace = filteredStripes(phase+0.095,width+0.035)-filteredStripes(phase,width+0.035);
    float u = f+cloud*0.016;
    float rust = smoothstep(0.685,0.719,u)-smoothstep(0.757,0.769,u)
               + smoothstep(0.85,0.945,u);
    float milk = smoothstep(0.398,0.449,u)-smoothstep(0.46,0.499,u)
               + smoothstep(0.622,0.631,u)-smoothstep(0.635,0.66,u)
               + smoothstep(0.778,0.828,u)-smoothstep(0.834,0.846,u);
    float density = 0.53+0.21*sin(phase*1.28+0.6)+0.12*sin(phase*3.23)
                  + 0.17*stripes+0.08*sub+0.18*cloud+0.082*silk;
    vec3 clear = mix(vec3(0.012,0.044,0.061),vec3(0.023,0.202,0.222),
                     smoothstep(0.45,0.55,u)-smoothstep(0.553,0.69,u));
    clear = mix(clear,vec3(0.36,0.206,0.102),smoothstep(0.765,0.782,u));
    vec3 body = mix(clear,vec3(0.29,0.051,0.012),rust);
    // Absorption grows with the optical path. Scattering in white
    // chalcedony obscures the light and picks up a warm reflected key.
    float path = clamp(1.53-density+0.32*ox,0.35,1.9);
    vec3 transmission = pow(body,vec3(path));
    float scatter = clamp(milk*0.68 + 0.49*max(lace,0.0)
                  + 0.18*smoothstep(0.67,0.93,density)+0.085*sub,0.0,1.0);
    vec3 silica = mix(vec3(0.51,0.71,0.74),vec3(0.97,0.81,0.58),smoothstep(0.56,0.76,u));
    vec3 color = transmission*(0.29+BACKLIGHT*lamp)*(1.0+0.42*min(lace,0.0));
    color = mix(color,silica*(0.44+0.36*lamp),scatter*scatter);
    return mix(color,vec3(0.084,0.023,0.005),ox);
}

// Shoot a vertical ray through the union of tilted hexagonal points.
// Six cap planes and six steeper prism planes bound each tip. Keeping
// the two closest planes gives a narrow polished bevel at their meeting.
vec3 quartz(vec2 q, float px, vec3 L, float depth, float lamp) {
    vec2 grid = floor(q);
    float top = -8.0, lower = -9.0, seed = 0.0, seam = 0.0;
    vec3 N = vec3(0,0,1);
    vec2 local = vec2(0.0);
    float size = 0.0;
    for(int j=-1;j<=1;j++)
    for(int i=-1;i<=1;i++) {
        vec2 id = grid+vec2(float(i),float(j));
        vec2 jitter = hash22(id);
        float h = hash12(id);
        vec2 r = q-id-0.12-0.76*jitter;
        float radius = 0.31+0.32*hash12(id+17.0);
        float apex = 0.5*h+radius*0.93;
        vec2 tilt = (hash22(id+9.0)-0.5)*0.93+vec2(0.0,0.22);
        vec2 axis = rot2(6.283*h)[0];
        float roof = 10.0, second = 11.0;
        vec3 norm = vec3(0,0,1);
        for(int k=0;k<6;k++) {
            float m = dot(r,axis);
            float grade = 0.72+0.37*float(k%2)+0.46*jitter.x;
            float cap = apex-grade*m;
            float side = apex-radius*grade-5.0*(m-radius);
            float z = min(cap,side)-dot(tilt,r);
            if(z<roof) {
                second = roof;
                roof = z;
                norm = vec3(axis*(side<cap ? 5.0 : grade)+tilt,1.0);
            } else second = min(second,z);
            axis = mat2(0.5,0.8660254,-0.8660254,0.5)*axis;
        }
        if(roof>top) {
            lower = top;
            top = roof;
            N = normalize(norm);
            local = r;
            seed = h;
            seam = second-roof;
            size = radius;
        } else lower = max(lower,roof);
    }
    float ambient = 0.18+0.82*smoothstep(-0.35,0.53,top);
    float contact = 0.42+0.58*smoothstep(0.0,0.27,top-lower);
    float edge = 1.0-smoothstep(0.0,px+0.018,seam);
    vec3 ray = refract(vec3(0,0,-1),N,0.65);
    vec2 inside = (local+ray.xy*(top+0.42))/size;
    float veil = fbmLod(inside*2.5+seed*73.0,4,px*2.5/size);
    float split = abs(dot(inside,vec2(0.6,0.8))+0.34-0.7*seed+veil*0.22);
    float inclusion = (1.0-smoothstep(0.0,0.015+px/size,split))*smoothstep(0.32,0.77,seed);
    float facing = max(0.0,dot(N,L));
    float flash = max(0.0,dot(N,normalize(L+vec3(0.34,-0.12,0.77))));
    float bounce = max(0.0,dot(N,normalize(vec3(0.78,-0.42,0.68))));
    float basin = exp(-8.0*depth);
    vec3 body = mix(vec3(0.017,0.034,0.049),vec3(0.42,0.63,0.67),
                    clamp(seed*0.48+veil*0.55+inclusion*0.56+0.1,0.0,1.0));
    body *= (0.28+0.92*facing+0.72*bounce*bounce+0.41*edge);
    body *= (0.45+basin*1.35)*(0.44+lamp*0.55)*ambient*contact;
    vec3 spec = vec3(1.0,0.92,0.81)*(pow(flash,22.0)*0.63+pow(flash,128.0)*6.0)
              + vec3(0.42,0.73,0.91)*pow(bounce,41.0);
    return body+ambient*contact*(spec+vec3(0.17,0.21,0.25)*edge*facing);
}

// Follow the exposed side down to the table. The rough boundary recedes
// at the bottom. A short bisection resolves the first visible chip.
float crust(vec2 p, float z) {
    vec3 q = vec3(p,z);
    return host(p)+0.049*gradientNoise(6.0*q)+0.018*gradientNoise(22.0*q)
         + 0.006*gradientNoise(59.0*q)+0.079*smoothstep(0.48,1.0,z/THICK)-0.021*smoothstep(0.0,0.033,z)-1.075;
}

vec3 study(vec2 uv, float pixel, float t) {
    mat2 spin = rot2(ANGLE);
    vec2 p = spin*((uv-vec2(0.0,0.101))*SCALE*vec2(1.0,1.0/cos(TILT)));
    vec2 down = spin*vec2(0.0,tan(TILT));
    float px = pixel*SCALE;
    float wall = host(p);
    float cloud = fbmLod(6.5*p+0.71,6,6.5*px);
    float grit = fbmLod(37.0*p,4,37.0*px);
    float fine = gradientNoise(p*133.0);
    float d = crust(p,0.0);
    float w = max(0.51*fwidth(d),0.53*px);
    float outline = 1.0-smoothstep(-w,w,d);
    float dc = wall+0.046*cloud+0.023*grit-0.997;
    float rind = smoothstep(-w,w,dc);
    float f = zone(p,wall,cloud)+0.018*cloud+0.003*grit;
    float fw = max(0.74*fwidth(f),px*0.36);
    float pocket = f+0.034*cloud+0.025*grit+0.013*fine-0.432;
    float cw = max(px,0.56*fwidth(pocket));
    float core = 1.0-smoothstep(-cw,cw,pocket);
    vec2 radial = p/max(length(p),0.15);
    float silk = gradientNoise(136.0*radial+6.0*p+cloud);
    float ox = smoothstep(0.18,0.47,cloud+0.49*grit+0.19*fine)
             * smoothstep(0.55,0.96,f);
    vec2 source = vec2(-0.68+1.04*sin(t),0.51*cos(1.37*t));
    vec3 L = normalize(vec3(-1.15+1.58*sin(t),0.72+0.23*cos(1.37*t),0.23));
    float lamp = 0.072+2.96*exp(-1.33*length((p-source)*vec2(1.08,1.56)));
    vec3 stone = chalcedony(f,fw,cloud,silk,ox,lamp);
    // Narrow band of sugary quartz at the transition to free growth.
    float frost = exp(-24.0*abs(pocket));
    stone = mix(stone,vec3(0.59,0.73,0.76)*(0.46+0.49*lamp),frost*(0.89+0.11*fine));
    float strip = p.x+0.39*p.y+1.02-1.08*sin(t)+0.012*cloud+0.002*grit;
    float card = smoothstep(-0.024,0.022,strip)*exp(-5.7*abs(strip))
               + 0.34*exp(-67.0*abs(strip+0.038));
    stone += vec3(0.17,0.21,0.23)*card*(0.78+0.16*grit);
    if(core>0.0) {
        float depth = max(-pocket,0.0);
        vec2 q = p*9.8;
        vec3 cell = voronoiBorder(q*2.37,0.95);
        vec3 crystal = quartz(q,px*9.8,L,depth,lamp);
        float small = smoothstep(-0.118,-0.04,pocket+0.114*cloud+0.065*grit);
        if(small>0.0)
            crystal = mix(crystal,quartz(q*2.37,px*23.23,L,depth,lamp),small);
        crystal += frost*(0.08+cell.x)*vec3(0.9,0.95,1.0);
        // The near lip occludes the lower crystals.
        float lip = smoothstep(-0.06,0.24,-p.y-0.18*p.x);
        crystal *= 1.0-0.75*lip*exp(-10.0*depth);
        stone = mix(stone,crystal,core);
    }

    vec2 base = p+THICK*down;
    float foot = host(base)-0.99;
    float shadowDist = host(base+vec2(-0.32,0.32))-1.048;
    vec2 grain = rot2(0.64)*base;
    float bed = fbmLod(grain*vec2(4.0,12.0),5,px*10.0);
    float pores = fbmLod(grain*vec2(37.0,78.0),3,px*63.0);
    float sheen = exp(-0.68*length(base-vec2(-1.3,0.65)));
    vec3 table = mix(vec3(0.025,0.029,0.032),vec3(0.121,0.144,0.156),sheen);
    table *= (0.87+0.32*bed+0.16*pores)*(0.19+0.81*smoothstep(-0.26,0.28,shadowDist));
    table *= 0.16+0.84*smoothstep(-0.04,0.135,foot);
    // Warm bounce under the lit edge of the slice.
    table += vec3(0.028,0.012,0.004)*lamp*exp(-8.0*abs(foot-0.08))
           * smoothstep(0.0,0.11,foot)*(0.78+0.24*bed);

    vec2 slope = vec2(dFdx(d),dFdy(d))/px;
    if(rind>0.0 || outline<1.0) {
        float z = 0.0;
        if(d>0.0 && wall<1.25+THICK*tan(TILT)) {
            float stepZ = THICK/36.0;
            z = THICK+stepZ;
            for(int i=1;i<=36;i++) {
                float h = float(i)*stepZ;
                if(crust(p+down*h,h)<0.0) {
                    z = h;
                    for(int j=0;j<4;j++) {
                        stepZ *= 0.5;
                        if(crust(p+down*(z-stepZ),z-stepZ)<0.0) z -= stepZ;
                    }
                    break;
                }
            }
        } else if(d>0.0) z = THICK*2.0;
        if(z<=THICK) {
            vec2 r = p+down*z;
            vec2 e = vec2(max(px,0.003),0.0);
            float c = crust(r,z);
            vec3 normal = normalize(vec3(crust(r+e,z)-c,crust(r+e.yx,z)-c,
                                         c-crust(r,z+e.x))+vec3(0,0,0.000001));
            vec3 g = vec3(r,z);
            float vein = fbmVolumeLod(g*16.0,5,px*16.0);
            float pits = fbmVolumeLod(g*82.0,3,82.0*px);
            float mineral = smoothstep(-0.41,0.54,vein+0.48*pits+0.21*cloud);
            vec3 rock = mix(vec3(0.028,0.013,0.008),vec3(0.39,0.21,0.118),mineral*mineral);
            vec3 key = normalize(vec3(-0.75,0.59,0.76));
            float sideLight = max(0.0,dot(normal,key));
            float fill = max(0.0,dot(normal,vec3(0.82,-0.54,0.12)));
            vec3 flank = rock*(0.18+3.0*sideLight+0.53*fill)*(1.0-0.55*z/THICK);
            float bevel = smoothstep(-0.028,0.0,d);
            vec3 N = normalize(vec3(slope*(0.16+bevel),1.0-0.78*bevel));
            vec3 cut = rock*(0.92+1.25*max(dot(N,key),0.0));
            cut += vec3(1.0,0.83,0.58)*pow(max(0.0,dot(N,normalize(key+vec3(0,0,1)))),26.0)*bevel;
            // Grazing reflection on the rolled edge of the lap.
            vec3 rimLight = normalize(vec3(-0.32,-0.71,0.64));
            cut += vec3(1.19,1.07,0.92)*pow(max(dot(N,rimLight),0.0),14.0)*bevel;
            cut += vec3(0.106,0.127,0.139)*(1.0-bevel)*(card+0.21);
            stone = mix(stone,cut,rind);
            table = flank;
        }
    }
    vec3 color = mix(table,stone,outline);
#if DEBUG_MODE == 3
    color = outline*vec3(core,(1.0-core)*(1.0-rind),rind);
#endif
    return tonemapNeutral(color);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    float px = 2.0/iResolution.y*max(1.0,1.75*iResolution.y/iResolution.x);
    vec2 uv = (fragCoord-0.5*iResolution.xy)*px;
    vec3 color = vec3(0.0);
    for(int i=0;i<4;i++) {
        vec2 jitter = vec2(float(i%2),float(i/2))*0.5-0.25;
        color += 0.25*study(uv+jitter*px,px*0.67,iTime*DRIFT*6.0);
    }
    fragColor = vec4(linearToSrgb(color)+ditherTPDF(fragCoord,iFrame),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
