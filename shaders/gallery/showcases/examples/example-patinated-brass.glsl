#version 300 es
// Patinated Brass | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-patinated-brass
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
// A stamped brass panel. The repeat supplies fine breakup and relief; a separate
// object-local mask allows patina to collect inside engraved paths.
// @render time=1.2
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=5
#define DEBUG_MODE 0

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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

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

// ---- shader-skills library: pattern ----
// Equilateral triangle containing p (unit edge). Each column holds integer lattice ID in xy, barycentric weight in z.
mat3 triangleTileWeights(vec2 p) {
    float row = p.y * (2.0 / sqrt(3.0));
    vec2 lattice = vec2(p.x - 0.5 * row, row);
    vec2 base = floor(lattice);
    vec2 f = fract(lattice);
    vec2 tip = vec2(0.0);
    vec3 weights = vec3(1.0 - f.x - f.y, f.x, f.y);
    if (f.x + f.y > 1.0) {
        tip = vec2(1.0);
        weights = vec3(f.x + f.y - 1.0, 1.0 - f.y, 1.0 - f.x);
    }
    return mat3(vec3(base + tip, weights.x),
                vec3(base + vec2(1.0, 0.0), weights.y),
                vec3(base + vec2(0.0, 1.0), weights.z));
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
const float SHUFFLE = 1.0; // 0 periodic brushing, 1 stochastic triangle blend

// Periodic brushed grain. Integer frequencies make both axes wrap.
float rolledGrain(vec2 uv) {
    vec2 phase = TAU * uv;
    return 0.5 + 0.22 * sin(phase.y + 2.6 * sin(phase.x))
               + 0.18 * sin(3.0 * phase.y + 1.8 * cos(phase.x))
               + 0.10 * cos(phase.x + 5.0 * phase.y);
}

float sheetGrain(vec2 p) {
    mat3 tiles = triangleTileWeights(p);
    float grain = 0.0;
    float total = 0.0;
    for (int i = 0; i < 3; i++) {
        vec3 vertex = tiles[i];
        vec3 seed = hash32(vertex.xy);
        float weight = vertex.z * vertex.z;
        vec2 uv = rot2(TAU * seed.x) * p + seed.yz;
        grain += weight * rolledGrain(uv);
        total += weight;
    }
    return mix(rolledGrain(p), grain / total, SHUFFLE);
}

// Winged solar scarab, chased from one sheet. x = die height, y =
// distance to the nearest cut, z = direction of the finishing tool.
float rounded(float d,float bevel) {
    float u=clamp(d/bevel,0.0,1.0);
    return (sqrt(u*(2.0-u)+0.04)-0.2)*1.22;
}
float oval(vec2 p,vec2 size){
    return (1.0-length(p/size))*min(size.x,size.y);
}
float bar(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0));
}
vec3 die(vec2 p){
    vec2 q=vec2(abs(p.x),p.y);
    float x=q.x,y=q.y;
    float h=0.0,d=1.0,tool=0.0;
    // The stamped double ring and diamond now form a narrow frieze.
    float border=abs(y);
    if(border>0.815){
        vec2 cell=vec2(fract(x*2.55+0.5)-0.5,(border-1.101)*2.55);
        float ring=min(abs(length(cell)-0.33),abs(length(cell)-0.385));
        float diamond=abs(abs(cell.x)+abs(cell.y)-0.42)*0.7071;
        d=min(min(ring,diamond)/2.55,min(abs(border-0.902),abs(border-1.302)));
        float rail=0.032-abs(border-0.864);
        h=0.048*rounded(rail,0.033)-0.012*(1.0-smoothstep(0.0,0.009,d));
        h+=0.017*rounded(0.036-length(cell)*0.392,0.036);
        h+=0.009*rounded(0.009-abs(length(cell)-0.357)*0.392,0.009);
        d=min(d,abs(rail));
    }
    // Bend the sheet coordinates first. This keeps shafts continuous
    // between the coverts and the longer, swept primary feathers.
    float u=(x-0.17)*0.70;
    float crest=0.15+0.24*u+0.345*u*u;
    float drop=crest-y;
    float s=x-0.44*drop+0.13*drop*drop;
    float span=0.67+0.17*u-0.54*u*u;
    float outline=min(min(x-0.155,1.60-x),min(drop,span-drop));
    if(outline>-0.09 && border<0.818){
        float shelf=0.103+0.035*u;
        float row=shelf+0.186-0.038*u;
        float pitch=drop<row?0.102:0.139;
        float col=fract((s+0.018)/pitch)-0.5;
        float shaft=abs(col)*pitch;
        float side=0.5*pitch-shaft;
        float end=span-drop-0.064*col*col*4.0;

        float edge=min(outline,end);
        float seam=abs(drop-shelf);
        if(drop>shelf) seam=min(seam,min(abs(drop-row+0.014*col*col),side));
        float lip=min(edge,seam);
        float rise=0.055+0.029*(1.0-u)+0.016*(1.0-drop);
        rise+=0.025*(1.0-smoothstep(shelf-0.016,shelf,drop));
        float wing=rise*rounded(edge,0.035)-0.034*(1.0-rounded(seam,0.021))*rounded(edge,0.02);
        wing+=0.023*rounded(lip-0.004,0.056);
        if(drop>row) wing-=0.006*(1.0-smoothstep(0.0,0.010,shaft))*rounded(edge,0.03);
        h=max(h,wing);
        d=min(d,max(-edge,abs(lip)));
        tool=drop>shelf?1.99:atan(0.17+0.48*u);
    }
    if(x<0.49 && border<0.818){
        // Split convex wing cases, thorax, head and forelegs.
        vec2 a=q-vec2(0,-0.15);
        float shell=oval(a,vec2(0.284,0.449));
        float split=abs(y-0.004-1.23*x*x);
        float groove=min(split,y<0.01?x:1.0);
        float body=0.228*rounded(shell,0.276)-0.044*(1.0-rounded(groove,0.021));
        body+=0.022*rounded(shell,0.022);
        // Curved chased striae stop short of the edge of each wing case.
        float channels=abs(fract((x+0.38*a.y*a.y+0.009)*18.0)-0.5)/18.0;
        float score=min(channels,abs(shell-0.032));
        body-=0.006*(1.0-smoothstep(0.0,0.009,score))*smoothstep(0.016,0.041,shell)
                    *smoothstep(0.026,0.06,groove)*(1.0-smoothstep(-0.048,0.005,y-1.23*x*x));
        body-=0.009*(1.0-smoothstep(0.0,0.009,abs(split-0.043)));
        float skull=oval(q-vec2(0,0.222),vec2(0.176,0.135));
        float head=0.189*rounded(skull,0.137);
        float arm=min(bar(q,vec2(0.132,0.178),vec2(0.34,0.388)),
                      bar(q,vec2(0.34,0.388),vec2(0.212,0.571)));
        float leg=min(bar(q,vec2(0.143,-0.409),vec2(0.384,-0.581)),
                      bar(q,vec2(0.384,-0.581),vec2(0.294,-0.721)));
        float claw=0.041-min(arm,leg);
        if(body>h) {
            tool=1.57+0.67*y;
            d=y<0.0 && shell>0.028 ? score+0.012 : 1.0;
        }
        h=max(max(h,body),max(head,0.087*rounded(claw,0.043)+0.034*rounded(0.048-min(length(q-vec2(0.384,-0.581)),length(q-vec2(0.34,0.388))),0.048)));
        d=min(d,min(body>0.101?1.0:abs(claw),min(body>head?1.0:abs(skull),max(-shell,min(abs(shell),groove)))));
        float r=length(q-vec2(0,0.588));
        float sun=0.188-r;
        if(r<0.225){
            h=max(h,max(0.123*rounded(sun,0.162)+0.014*rounded(0.009-abs(r-0.146),0.012),0.072*rounded(0.016-abs(r-0.207),0.017)));
            d=min(d,min(abs(sun),abs(r-0.224)));
            tool=atan(y-0.588,x+1e-6)+1.57;
        }
    }
    return vec3(h,d,tool*sign(p.x));
}

// Intersect the actual relief along the view ray. Refine the first
// bracket, retaining the frontmost overhang in oblique views.
vec2 hitPoint(vec2 base,vec2 slope){
    float z=0.266;
    for(int i=0;i<50;i++){
        if(die(base+slope*z).x>=z) break;
        z-=0.0058;
    }
    float dz=0.0058;
    for(int i=0;i<7;i++){
        dz*=0.5;
        if(die(base+slope*(z+dz)).x>=z+dz) z+=dz;
    }
    return base+slope*z;
}
float visibility(vec2 p,float z,vec3 l){
    float vis=1.0,t=0.009;
    for(int i=0;i<22;i++){
        float gap=z+t*l.z-die(p+l.xy*t).x;
        vis=min(vis,smoothstep(-0.19,0.19,(gap+0.002)/t));
        t=t*1.131+0.005;
        if(z+l.z*t>0.265||vis<=0.0) break;
    }
    return vis;
}
float softbox(vec3 r,vec3 center,vec3 axis,float width,float height,float blur){
    vec3 c=normalize(center);
    vec3 t=normalize(cross(c,axis));
    vec2 q=abs(vec2(dot(r,t),dot(r,cross(c,t))));
    vec2 edge=smoothstep(vec2(width,height)-blur,vec2(width,height)+blur,q);
    return (1.0-edge.x)*(1.0-edge.y)*smoothstep(0.15,0.6,dot(r,c));
}

vec3 samplePlate(vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float time=iTime*0.45;
    float px=2.0/iResolution.y;
    float tilt=0.695;
    float roll=-0.142;
    vec2 lens=rot2(roll)*uv*1.061;
    vec2 base=lens*vec2(1.0,1.0/cos(tilt))/(1.0-lens.y*tan(tilt)*0.16);
    // Keep the eye fixed so the narrow scores stay registered as light moves.
    vec2 slope=vec2(0,-tan(tilt))-base*0.16/cos(tilt);
    vec2 p=hitPoint(base,slope);
    vec3 shape=die(p);
    float h=shape.x;
    vec2 e=vec2(px*0.64,0.0);
    vec2 grad=vec2(die(p+e).x-die(p-e).x,die(p+e.yx).x-die(p-e.yx).x)/(2.0*e.x);
    vec3 n=normalize(vec3(-grad,1));
    // A swaying key and an offset cool strip sweep the die in succession.
    float swing=sin(time-0.68);
    float shadowDir=1.85-0.94*swing;
    vec3 key=normalize(vec3(cos(shadowDir),sin(shadowDir),0.64+0.17*cos(time-0.68)));
    float light=visibility(p,h,key);
    // A dark sulfide band precedes the blue-green bloom. Capillary
    // retention in the chased lines seeds irregular runoff below them.
    float grain=sheetGrain(p*4.3);
    float valley=exp(-shape.y*48.0);
    float runoff=exp(-die(p+vec2(0,0.049)).y*30.0);
    float recess=max(valley,1.0-smoothstep(-0.012,0.002,h));
    float cloud=fbm(p*3.67,6);
    float fleck=fbm(p*31.0,4);
    float grit=valueNoise(p*215.0)-0.5;
    float deposit=smoothstep(-0.18,0.42,cloud+0.49*fleck+0.42*(grain-0.5)+0.19*grit);
    float polish=smoothstep(0.0,0.103,h);
    // High spots lose oxide to handling. The burnisher cannot reach
    // the bottom of a narrow incision, even high on the shell.
    float trapped=polish*exp(-shape.y*114.0);
    float damp=0.38*deposit+0.25*recess+0.134*runoff+0.378-0.60*polish+0.44*trapped;
    float patina=smoothstep(0.58,0.84,damp+0.086*grit);
    patina*=mix(0.39,1.0,smoothstep(0.1,0.65,n.z));
    float stain=smoothstep(0.12,0.50,damp);
    // Abrasions follow the die, with circular burnishing on the sun.
    vec2 b=rot2(-shape.z)*p;
    if(length(p-vec2(0,0.588))<0.225) b=vec2(p.x,length(p-vec2(0,0.588)));
    b=mix(p,b,smoothstep(0.0,0.016,h));
    // Faint individual burin tracks run diagonally out from the quill.
    float u=(abs(p.x)-0.17)*0.70;
    float drop=0.15+0.24*u+0.345*u*u-p.y;
    float shaft=abs(fract((abs(p.x)-0.44*drop+0.13*drop*drop+0.018)/0.139)-0.5);
    float barb=smoothstep(0.30,0.34,drop)*smoothstep(0.29,0.36,abs(p.x))
              *smoothstep(0.04,0.074,h)*(1.0-smoothstep(0.003,0.007,px));
    float strokes=barb*sin(345.0*(drop+shaft*0.108));
    float file=valueNoise(b*vec2(9,196))-0.5;
    float cut=valueNoise(b*vec2(23,328))-0.5;
    float scuff=smoothstep(0.75,0.94,valueNoise(rot2(0.23)*b*vec2(5,156)));
    cut+=scuff*(1.0-stain);
    vec2 tooth=rot2(shape.z)*vec2(0.026*grit,0.11*file+0.070*cut+0.028*strokes);
    n=normalize(n+vec3(tooth+vec2(grit,fleck)*(0.03+0.25*patina)+0.021*vec2(cloud,grain-0.5),0));
    vec3 v=normalize(vec3(slope,1));
    vec3 r=reflect(-v,n);
    float rough=0.105+0.27*stain+0.047*grain+0.066*fleck;
    vec3 panel=vec3(-0.29+1.18*swing,0.68,0.88);
    float window=softbox(r,panel,vec3(0.2,1,0),0.145,0.535,rough);
    float strip=softbox(r,vec3(0.87,0.28+0.29*cos(time),0.51),vec3(-0.3,1,0),0.086,0.77,rough);
    float bounce=softbox(r,vec3(0,-0.95,0.45),vec3(1,0,0),0.17,0.68,rough);
    float ndl=max(0.0,dot(key,n))*light;
    vec3 env=vec3(0.03,0.049,0.076)+vec3(0.057*n.z+0.29*ndl)+
        vec3(3.72,3.51,3.37)*window*(0.06+0.94*light)+vec3(1.65,2.38,3.49)*strip+
        vec3(1.25,0.74,0.45)*bounce+vec3(5.8,4.5,2.8)*pow(max(0.0,dot(key,r)),36.0)*light;
    vec3 brass=mix(vec3(0.94,0.505,0.155),vec3(0.045,0.023,0.013),stain);
    brass*=0.85+0.29*grain+0.26*file+0.20*cut+0.28*cloud+0.052*strokes;
    vec3 verdigris=mix(vec3(0.008,0.049,0.041),vec3(0.075,0.37,0.306),
        smoothstep(-0.21,0.56,fleck+0.54*grit+0.42*cloud+0.1*runoff));
    vec3 color=mix(brass*env,verdigris*(0.37+0.66*ndl+0.045*window),patina);
    // A shallow pool of indirect light around the raised work.
    float cavity=0.0;
    for(int k=0;k<6;k++){
        vec2 dir=rot2(float(k)*TAU/6.0)*vec2(0.074,0);
        cavity+=clamp((die(p+dir).x-h)*9.0,0.0,1.0);
    }
    color*=exp(-0.205*cavity)*(1.0-0.42*recess);
    color*=mix(0.72,1.0,smoothstep(0.0,0.08,h));
    color*=1.13/(1.0+0.24*dot(uv,uv));
#if DEBUG_MODE == 2
    return n*0.5+0.5;
#elif DEBUG_MODE == 5
    return vec3(deposit,recess,patina);
#else
    return tonemapAgX(color);
#endif
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec3 col=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))-0.5;
        col+=0.25*samplePlate(fragCoord+0.5*offset);
    }
#if DEBUG_MODE == 0
    col=linearToSrgb(col);
#endif
    fragColor=vec4(col,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
