#version 300 es
// float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-161-softShadow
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
// The last room | raking lamplight across a book of guests
// @render time=0.12
#define DEBUG_MODE 0
#define AA 3

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;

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

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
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

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
// Microfacet specular for one light: pi * D * V * F * NoL (artist units). roughness is perceptual, in [0,1].
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    vec3 h = normalize(v + l);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = clamp(dot(n, h), 0.0, 1.0);
    float VoH = clamp(dot(v, h), 0.0, 1.0);
    float alpha = max(roughness, 0.045);
    alpha *= alpha;
    return PI * distributionGGX(NoH, alpha) * visibilitySmithGGX(NoV, NoL, alpha) * fresnelSchlick(VoH, f0) * NoL;
}
// Complete metallic-roughness shading for one light (diffuse + specular, NoL included, artist units). Multiply by light color and shadow. Keep albedo around 0.05-0.7 (linear); brighten lights, not albedo.
vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) {
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    vec3 F = fresnelSchlick(max(dot(n, v), 0.0), f0);
    vec3 diffuse = albedo * (1.0 - metallic) * (1.0 - F) * NoL;
    return diffuse + specularGGX(n, v, l, roughness, f0);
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
const float K=10.5;
const float turn=6.283185307;
const vec3 hub=vec3(-1.46,.18,0);

vec2 foldArc(vec2 p,float count){
    float a=(floor(atan(p.y,p.x+1e-8)*count/turn+.5))*turn/count;
    return mat2(cos(a),-sin(a),sin(a),cos(a))*p;
}
float wire(vec2 q,float r,float y,float w){
    return length(q-vec2(r,y))-w;
}
// Rounded margins on the outside and inside of each pierced petal.
float relief(float d,float y,float depth,float bevel){
    vec2 q=vec2(d,abs(y)-depth)+bevel;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-bevel;
}
float rose(vec3 q){
    vec2 p=foldArc(q.xz,6.);
    vec2 h=vec2(length(q.xz),q.y);
    float leaf=max(length(p-vec2(.365,.099))-.251,length(p-vec2(.365,-.099))-.251);
    float d=relief(max(h.x-.677,-leaf),q.y,.06,.021);
    d=min(d,wire(h,.65,0.,.057));
    d=min(d,wire(h,.585,.055,.016));
    d=min(d,wire(h,.661,.055,.021));
    vec2 beads=foldArc(q.xz,60.);
    d=min(d,length(vec3(beads-vec2(.619,0.),q.y-.061))-.023);
    // Six domed studs in the spandrels
    vec2 gap=vec2(.8660254*p.x+.5*abs(p.y),.8660254*abs(p.y)-.5*p.x);
    d=min(d,length(vec3(gap-vec2(.504,0),q.y-.055))-.049);
    d=min(d,wire(h,.151,.07,.029));
    d=min(d,wire(h,.177,.055,.015));
    // Back of the setting rests on the cover at the same height as the stops.
    d=min(d,wire(h,.137,-.138,.042));
    return min(d,sdCylinder(q+vec3(0,.037,0),.107,.129)-.01);
}
float barrel(vec3 p){
    float r=length(p.yz);
    float d=relief(r-.095,p.x-.675,1.525,.015);
    float a=atan(p.z,p.y+1e-8);
    // Twisted fluting between turned stops
    float flute=.009*cos(10.*a+16.*p.x);
    d=min(d,.73*relief(r-.105-flute,p.x-.485,1.058,.023));
    for(int i=0;i<2;i++){
        float x=p.x-(-.694+float(i)*2.37);
        vec2 h=vec2(r,x);
        d=min(d,wire(h,.13,0.,.05));
        d=min(d,wire(vec2(r,abs(x)),.119,.076,.024));
        d=min(d,wire(vec2(r,abs(x)),.104,.114,.012));
        d=min(d,relief(r-.135,x,.068,.013));
    }
    d=min(d,wire(vec2(r,p.x),.095,2.145,.019));
    vec3 q=p-vec3(1.921,0,.315);
    float bit=sdBox(q.xz,vec2(.24,.276));
    bit=max(bit,-sdBox(vec2(abs(q.x)-.104,q.z-.245),vec2(.041,.11)));
    bit=max(bit,-sdBox(q.xz-vec2(.24,.024),vec2(.175,.04)));
    bit=max(bit,-sdBox(q.xz-vec2(-.21,-.052),vec2(.121,.038)));
    bit=max(bit,.041-length(q.xz-vec2(-.026,.034)));
    float blade=relief(bit,q.y,.068,.011);
    // Hairline border cut with a round graver.
    blade=max(blade,.0055-length(vec2(bit+.027,q.y-.069)));
    return min(d,blade);
}
vec2 map(vec3 p){
    vec3 q=p-hub;
    float d=barrel(p-vec3(0.,.18,0));
    if(q.x-.714<d) d=min(d,rose(q));
    vec2 hit=vec2(d,1.);
    float stone=length(q-vec3(0,.05,0))-.136;
    if(stone<d)hit=vec2(stone,2.);
    return p.y<hit.x?vec2(p.y,0):hit;
}

// Leather pores and broken double gilt fillet
vec2 binding(vec2 p){
    vec2 u=mat2(.988,-.154,.154,.988)*p;
    float d=min(1.42+u.y,1.73-u.y);
    float border=min(abs(d),abs(d-.064)-.006);
    float stamp=abs(abs(mod(u.x,.155)-.0775)+abs(d+.094)-.039);
    float line=min(border,stamp+.002);
    float pore=valueNoise(89.*p+3.*valueNoise(12.*p));
    float fold=valueNoise(p*vec2(19.,45.)+valueNoise(9.*p)*3.);
    vec2 cells=voronoi(p*vec2(29.,44.)+.62*fold,1.).xy;
    float grain=.36*pore+.22*fold+.22*valueNoise(181.*p)+.28*smoothstep(.0,.28,cells.y-cells.x);
    float foil=1.-smoothstep(.003,.012,line+.006*(grain-.5));
    return vec2(.0032*grain-.004*exp(-2600.*line*line),foil);
}
vec3 cover(vec3 p,vec3 ray,vec3 light,vec3 lamp, float ao){
    vec2 u=p.xz;
    vec2 b=binding(u);
    vec2 slope=(b.x-vec2(binding(u+vec2(.004,0)).x,binding(u+vec2(0,.004)).x))/.004;
    vec3 n=normalize(vec3(slope.x,1,slope.y));
    float dye=.44+.55*valueNoise(2.7*u)+.25*valueNoise(8.*u)+.22*valueNoise(46.*u);
    vec3 skin=vec3(.009,.031,.035)*dye;
    float leaf=b.y*smoothstep(.09,.4,valueNoise(u*115.));
    vec3 diffuse=mix(skin,vec3(.43,.217,.045),leaf);
    float lobe=pow(max(dot(reflect(ray,n),light),0.),9.);
    return (diffuse*(vec3(.32,.44,.57)*ao+lamp*max(dot(n,light),0.))+
           lamp*lobe*(.019+.24*leaf))*ao;
}
vec3 studio(vec3 r,vec3 p,float rough){
    vec3 dir=normalize(r+.19*p);
    float soft=.025+.5*rough;
    float strip=1.-smoothstep(.13,.13+soft,abs(dir.z+.47+.62*dir.x));
    float edge=1.-smoothstep(.055,.055+soft,abs(dir.x+.8));
    return vec3(.018,.023,.026)+vec3(.085,.145,.19)*max(0.,r.y)
        +vec3(2.9,3.3,3.85)*strip*smoothstep(.15,.48,dir.y)
        +vec3(3.,1.9,.86)*edge*smoothstep(-.18,.08,dir.y)
        +vec3(.115,.17,.19)*max(-r.y,0.);
}
vec3 metal(vec3 p,vec3 n,vec3 ray,vec3 light,vec3 lamp,float ao,float id){
    vec3 q=p-hub;
    float radial=length(q.xz);
    vec2 lathe=q.x<.72?vec2(radial,atan(q.z,q.x+1e-8)):vec2(p.x,atan(p.z,q.y+1e-8));
    float rings=valueNoise(lathe*vec2(215.,4.));
    if(p.x>1.78 && p.z>.11) {
        // File marks run across the teeth.
        rings=valueNoise(p.xz*vec2(28.,172.));
    }
    float fleck=valueNoise(p*133.);
    float tarnish=valueNoise(12.*p)+.52*valueNoise(46.*p)+.36*fleck;
    float patina=smoothstep(.94,1.66,tarnish+.56*(1.-ao));
    // Follow the bevel with a chased line, blackened in the recess.
    vec2 petal=foldArc(q.xz,6.);
    float outline=length(vec2(petal.x-.365,abs(petal.y)+.099))-.251;
    float cut=abs(outline-.04);
    float arc=abs(length(vec2(.8660254*petal.x+.5*abs(petal.y)-.504,
                           .8660254*abs(petal.y)-.5*petal.x))-.063);
    float chase=1.-smoothstep(.002,.008,min(cut,arc));
    chase*=step(radial,.567)*step(.2,radial)*step(.054,q.y)*step(q.y,.062);
    patina=mix(patina,1.,chase);
    vec3 grain=vec3(fleck,valueNoise(137.*p+21.),valueNoise(95.*p))-.5;
    vec3 tangent=q.x<.72?vec3(q.x,0,q.z):vec3(1,0,0);
    n=normalize(n+grain*(.062+.14*patina)+tangent*(rings-.5)*.082);
    vec3 r=reflect(ray,n);
    float rough=.22+.27*patina+.09*fleck;
    vec3 brass=mix(vec3(.87,.485,.153),vec3(.109,.066,.031),patina);
    vec3 color=brass*(.68+.42*rings+.13*fleck);
    float nl=max(dot(n,light),0.);
    vec3 indirect=studio(r,p,rough)*mix(.2,1.,smoothstep(.02,.15,p.y));
    vec3 glint=shadePBR(n,-ray,light,color,rough,1.);
    vec3 c=color*(indirect*ao+.105*nl*lamp)+glint*lamp;
    c*=1.-.78*chase;
    if(id>1.5){
        n=normalize(q-vec3(0,.05,0));
        indirect=studio(reflect(ray,n),p,.035);
        nl=max(dot(n,light),0.);
        float rim=pow(1.-clamp(dot(-ray,n),0.,1.),3.);
        float caustic=pow(max(0.,dot(n,normalize(vec3(-light.x,.52,-light.z)))),6.);
        c=vec3(.24,.004,.005)*(.09+.095*nl*lamp.r+caustic*5.4)+indirect*(.054+rim)
            +shadePBR(n,-ray,light,vec3(.045),.18,1.)*lamp;
    }
    return c*sqrt(ao);
}
vec3 scene(vec2 uv){
    float phase=turn*fract(iTime/3.);
    vec3 target=vec3(-.11,0,.21);
    vec3 eye=normalize(vec3(-.48,1.04,1))*7.1+target;
    vec3 ray=cameraRay(cameraMatrix(eye,target,0.0),uv,4.76);
    vec3 hit=raymarch(eye,ray,3.,18.,.86);
    vec3 p=eye+hit.x*ray;
    // Converge close-up highlights and keep the cover texture world-locked.
    if(hit.y<.5) p=eye-ray*(eye.y/ray.y);
    else for(int i=0;i<4;i++) p+=ray*map(p).x;
    vec3 n=hit.y<.5?vec3(0,1,0):calcNormal(p,.0018);
    vec3 light=normalize(vec3(-.14+.84*sin(phase),.74+.18*cos(phase+.42),-1.));
    // One visibility term for both direct diffuse and the lamp reflection.
    float s=softShadow(p+.004*n,light,.015,6.,K);
    float ao=calcAO(p,n,.32);
    // A broad lamp swings across the binding. Its pool lags the angle.
    float beam=dot(p.xz,vec2(.47,-.78))+.28*sin(phase-.6);
    vec3 lamp=vec3(4.8,3.61,2.27)*s*(.16+.84*exp(-1.23*beam*beam));
    vec3 c;
    if(hit.y<.5)c=cover(p,ray,light,lamp,ao);
    else c=metal(p,n,ray,light,lamp,ao,hit.y);
#if DEBUG_MODE == 2
    return .5+.5*n;
#elif DEBUG_MODE == 5
    return vec3(s);
#endif
    return tonemapAgX(c*1.34*exp(-.21*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        c+=scene(uv);
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
