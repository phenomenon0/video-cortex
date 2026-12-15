#version 300 es
// Ribbed Wreck | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-ribbed-wreck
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
// A broken wooden hull embedded in a sand bank. Orbit the wreck or dive closer with the camera controls.
// @render time=3.2
// @variant DEBUG_MODE=4
#define DEBUG_MODE 0 // 4 primary trace cost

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

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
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

// ---- shader-skills library: water ----
// Beer-Lambert RGB transmittance exp(-extinction*pathLength). Negative extinction/path is clamped to zero. Use the refracted optical path, not vertical water depth. Attenuation alone does not add scattered light.
vec3 beerTransmittance(vec3 extinction, float pathLength) {
    return exp(-max(extinction,vec3(0.0))*max(pathLength,0.0));
}
// Procedural caustic filaments on a receiving surface. Footprint is measured in input pattern units.
float causticLace(vec2 p, float time, float footprint) {
    vec2 q=p+0.22*vec2(sin(1.7*p.y+time),cos(1.3*p.x-0.7*time));
    float f=sin(2.9*q.x+q.y)+0.80*sin(2.6*q.y-1.2*q.x);
    float width=clamp(2.0*footprint,0.015,0.30);
    float line=1.0-smoothstep(0.055,0.055+width,abs(f));
    return mix(line,0.085,smoothstep(0.08,0.32,footprint));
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
const float CAMERA_ARC=0.63;
const float DIVE_DEPTH=0.45;
const float MURK=0.16;

// The bank rises through the floorboards. Keep the high-frequency ripple
// relief in the shading normal so a distant ray can still cross the bank.
float sandHeight(vec2 p){
    float drift=0.135*sin(1.66*p.x-0.77*p.y)+0.079*sin(2.74*p.y+0.9*p.x);
    return -0.36+drift+0.21*smoothstep(1.55,4.7,length(p))+0.036*sin(6.1*p.x+3.1*p.y);
}
vec3 localHull(vec3 p){
    p.xy=rot2(0.23)*p.xy;
    return p;
}
const vec3 foot=vec3(0,-0.4,-0.6), tip=vec3(0.34,1.94,-1.31);
const vec3 port=vec3(-0.96,1.50,-1.29), starboard=vec3(1.12,1.05,-0.89);
float roundedJoin(float a,float b,float r){
    return length(max(vec2(a,b)+r,0.0))+min(max(a,b)+r,0.0)-r;
}
// Storm-torn tube sponges. The signed shell gives the lip a shadowed throat.
float sponge(vec3 a,float height,float width){
    float y=clamp(a.y/height,0.0,1.0);
    a.xz-=y*y*vec2(0.051,-0.026);
    float wall=length(a.xz)-width*(0.81+0.14*cos(y*5.6)+0.23*y);
    return roundedJoin(abs(wall)-0.013,abs(a.y-0.5*height)-0.5*height,0.008);
}
vec2 wreckMap(vec3 p){
    float level=sandHeight(p.xz);
    vec2 bed=vec2((p.y-level)*0.78,0.0);
    // Partially buried reef rubble. Keep each stone inside its own cell.
    if(p.y-level<0.59){
        vec2 grid=rot2(0.41)*p.xz*1.72;
        vec3 h=hash33(vec3(floor(grid),19));
        vec2 delta=fract(grid)-0.5+(h.xy-0.5)*0.28;
        float radius=0.003+0.30*pow(h.z,4.0);
        float stone=length(vec3(delta.x,3.3*(p.y-level)+0.48*radius,delta.y*1.27))-radius;
        if(stone*0.28<bed.x)bed=vec2(stone*0.28,9);
        vec2 peb=grid*4.3;
        h=hash33(vec3(floor(peb),5));
        float shell=length(vec3(fract(peb)-0.5+0.45*(h.xy-0.5),10.0*(p.y-level)))-0.18*pow(h.z,2.7);
        if(shell*0.071<bed.x)bed=vec2(shell*0.071,9);
    }
    // Low ribbon fronds rooted in sheltered pockets of the bank.
    if(p.y-level<0.66 && p.y-level>-0.1){
        vec2 grid=p.xz*1.95;
        vec2 site=floor(grid);
        vec3 seed=hash33(vec3(site,67));
        vec2 c=(site+0.5+(seed.xy-0.5)*0.21)/1.95;
        float dist=length(c*vec2(1.0,0.49));
        if(seed.z+0.42*sin(c.x*4.85+c.y*2.2)>0.78 && dist>1.16 && dist<3.95){
            vec3 blade=p-vec3(c.x,sandHeight(c)-0.08,c.y);
            float h=clamp(blade.y,0.0,0.53);
            blade.z+=h*h*(0.29+0.19*sin(1.47*iTime+2.8*p.x-3.0*p.z+3.2*h));
            float weed=1.0;
            for(int k=0;k<10;k++){
                vec3 sprout=hash33(vec3(site,k));
                float tall=0.095+0.33*sprout.y*seed.z;
                vec2 w=rot2(6.28*sprout.x)*blade.xz;
                w.x-=(0.021+0.32*h+0.022*sin(12.0*h+5.7*sprout.z))*sprout.z;
                float taper=1.0-smoothstep(0.55*tall,tall,h);
                float leaf=length(w*vec2(1.0,0.34))-0.005*taper-0.0017;
                weed=min(weed,max(leaf,abs(blade.y-tall*0.5)-tall*0.5));
            }
            if(weed*0.7<bed.x)bed=vec2(weed*0.7,12);
        }
    }
    // Keep the next step short enough to enter a planted cell.
    if(p.y-level>0.14)bed.x=min(bed.x,max(0.085,0.76*(p.y-level-0.36)));
    vec3 q=localHull(p);
    float bound=sdBox(q-vec3(0,0.5,0),vec3(1.65,1.80,3.1));
    if(bound>0.24)return vec2(min(bound,bed.x),bed.y);

    // Solve the lower ellipse for half-beam, then taper to the stem.
    float u=clamp((0.94-q.y)*0.70,0.0,0.97);
    float beam=(1.0-0.139*q.z*q.z)*sqrt(1.0-u*u);
    float side=abs(q.x)-beam;
    float station=q.z+0.045*sin(3.7*q.z+q.y)*q.y-0.081*q.y*q.z;
    float id=floor(station/0.345+0.5);
    vec2 seed=hash22(vec2(id,sign(q.x)));
    float top=0.30+0.89*seed.x-0.25*step(0.0,q.x)+0.49*smoothstep(1.1,2.35,abs(q.z));
    float dz=station-id*0.345;
    float split=sin(68.0*q.z+seed.y*60.0)*sin(97.0*q.x)+0.24*sin(148.0*q.z);
    float edge=top+dz*2.5*(seed.y-0.5)+(0.009+0.057*seed.y)*split;
    float frame=roundedJoin(abs(side+0.071)-0.078,abs(dz)-0.056-0.023*seed.x,0.015);
    frame=max(frame,max((q.y-edge)*0.33,abs(q.z)-2.48));
    // Sheer rises at the bow. Carve away a different length of each strake.
    float v=q.y-0.065*q.z*q.z;
    float row=floor(v/0.188+0.5);
    float dy=v-0.188*row;
    float course=hash12(vec2(row,sign(q.x)));
    float breach=0.31+0.065*sin(54.0*v)+0.034*sin(105.0*v);
    float cut=min(q.z+0.57+course*1.26,1.35+0.49*course-q.z);
    cut=min(cut,(v-0.09+step(0.0,q.x)*0.188)*0.74);
    float width=side-0.034-0.014*course;
    float plank=roundedJoin(abs(width)-0.047,abs(dy)-0.091,0.012);
    plank=max(plank,max((cut+breach-0.31)*0.49,abs(q.z)-2.59));
    plank=max(plank,v-0.654);
    // Iron straps and headed rivets sit proud of the wooden shell.
    float scale=0.0038*sin(89.0*q.y+sin(q.z*76.0))*cos(47.0*q.z+71.0*q.x);
    float strap=roundedJoin(abs(side-0.094)-0.019+scale,abs(dz)-0.049+scale,0.009);
    strap=max(strap,max(cut+0.029,max(abs(q.z)-2.43,v-0.607)));
    float rivet=length(vec3(side-0.111,dy,dz))-0.029;
    strap=min(strap,max(rivet,max(max(cut,v-0.61),abs(q.z)-2.43)));
    float stem=sdBox(vec3(q.x,q.y-0.42,q.z-2.55-0.118*q.y),vec3(0.098,0.94,0.12))-0.014;
    stem=max(stem,(q.y-1.35-0.36*q.x-0.016*sin(54.0*q.z+24.0*q.x)+0.017*cos(72.0*q.x))*0.62);
    float keel=sdBox(q-vec3(0,-0.385,0),vec3(0.10,0.116,2.58))-0.014;
    float timber=min(min(frame,plank),min(stem,keel));
    float mat=timber==plank?1.0:2.0;
    float mast=sdCapsule(q,foot,tip,0.081);
    float yard=sdCapsule(q,port,starboard,0.046);
    if(timber==stem)mat=7.0;
    float d=0.64*timber;
    float collar=sdBox(vec3(q.x,q.y-1.15,q.z-2.55-0.118*q.y),vec3(0.116,0.071,0.14))-0.012;
    float iron=min(strap,collar);
    if(iron<timber){d=0.62*iron;mat=8.0;}
    // A dislodged board still hangs from the side of the breach.
    vec3 b=q-vec3(1.006,0.026,0.13);
    b.yz=rot2(0.26)*b.yz;
    b.x-=0.021*b.z-0.112*b.z*b.z;
    float loose=sdBox(b,vec3(0.038,0.074,1.25))-0.012;
    loose=max(loose,0.53*(abs(b.z)-1.16+0.058*sin(61.0*b.y)));
    if(loose*0.75<d){d=loose*0.75;mat=11.0;}
    if(min(mast,yard)<d){d=min(mast,yard);mat=mast<yard?3.0:4.0;}
    // Taut stays and a remnant of bunting streamed out by the current.
    float stay=min(sdCapsule(q,tip,port,0.011),sdCapsule(q,tip,starboard,0.011));
    vec3 rope=q;
    float span=clamp((q.z-tip.z)/(2.705-tip.z),0.0,1.0);
    rope.y+=span*(1.0-span)*1.16;
    stay=min(stay,sdCapsule(rope,tip,vec3(0,1.16,2.705),0.012)*0.84);
    if(stay<d){d=stay;mat=5.0;}
    vec3 f=q-tip;
    float s=-f.z;
    f.x-=0.145*f.y;
    float wave=6.3*s-2.35*iTime;
    f.x-=s*(0.09*sin(wave)+0.036*sin(1.83*wave+7.0*f.y));
    f.y+=0.13+0.062*s-0.072*s*cos(wave);
    float silk=max(max(abs(f.x)-0.009,abs(f.y)-0.13+0.072*s),
                   max(-s,s-1.02+0.12*cos(62.0*f.y)+0.041*sin(138.0*f.y)))*0.55;
    if(silk<d){d=silk;mat=6.0;}
    // Fix the colony bases in the strake, independent of the rib warp.
    if(abs(side)<0.56 && q.y<1.31){
        vec3 a=vec3(abs(q.x),q.y,q.z);
        vec3 root=a-vec3(0.485,0.66,2.05);
        float group=sponge(root,0.26,0.042);
        group=min(group,sponge(root-vec3(0.049,-0.074,-0.088),0.20,0.036));
        group=min(group,sponge(root-vec3(0.003,-0.09,0.049),0.17,0.027));
        root=a-vec3(0.77,0.016,1.10);
        group=min(group,sponge(root,0.28,0.052));
        group=min(group,sponge(root-vec3(-0.036,-0.03,0.079),0.19,0.031));
        root=a-vec3(0.57,0.48,-1.94);
        group=min(group,sponge(root,0.38,0.049));
        group=min(group,sponge(root-vec3(0.042,-0.023,0.09),0.24,0.041));
        if(group*0.71<d){d=group*0.71;mat=10.0;}
    }
    return d<bed.x?vec2(d,mat):bed;
}
vec3 normalAt(vec3 p,float e){
    vec2 k=vec2(1,-1)*e;
    vec3 g=k.xyy*wreckMap(p+k.xyy).x+k.yyx*wreckMap(p+k.yyx).x
          +k.yxy*wreckMap(p+k.yxy).x+k.xxx*wreckMap(p+k.xxx).x;
    return g*inversesqrt(max(dot(g,g),1e-20));
}
const vec3 sun=vec3(-0.51,0.83,0.23);
float visibility(vec3 p,vec3 light){
    float t=0.019,vis=1.0;
    for(int i=0;i<52;i++){
        float h=wreckMap(p+light*t).x;
        vis=min(vis,8.0*h/t);
        if(vis<0.01||t>3.9)break;
        t+=max(h,0.012);
    }
    return smoothstep(0.0,1.0,vis);
}
float occlusion(vec3 p,vec3 n){
    float ao=1.0;
    for(int i=1;i<=4;i++){
        float s=0.029*float(i*i);
        ao-=0.32*max(0.0,0.65-wreckMap(p+n*s).x/s);
    }
    return max(0.16,ao);
}
vec2 projectLight(vec3 p){return p.xz-p.y*sun.xz/sun.y;}
float ripples(vec2 p){
    return 22.0*(0.78*p.x+0.42*p.y)+2.6*sin(2.7*p.y-p.x)+1.1*sin(4.4*p.x+p.y);
}
vec3 shade(vec3 p,vec3 rd,float mat,float fp){
    vec3 n=normalAt(p,0.0025);
    float ao=occlusion(p,n);
    float shadow=visibility(p+n*0.008,sun);
    vec3 q=localHull(p);
    vec2 st=vec2(q.z,q.y-0.065*q.z*q.z);
    float patchy=fbmLod(p.xz*3.2+p.y*vec2(1,4),5,4.0*fp);
    float grit=fbmLod((p.xz+p.y*vec2(0.51,1.0))*44.0,3,fp*44.0);
    vec3 base;
    if(mat<0.5){
        float phase=ripples(p.xz)+1.6*patchy;
        float wave=(cos(phase)+0.37*cos(2.0*phase+0.6))*(1.0-smoothstep(0.009,0.047,fp));
        n=normalize(n+vec3(0.82,0,0.44)*(0.19*wave+0.19*grit));
        base=vec3(0.34,0.33,0.27)*(0.79+0.67*patchy+0.68*grit+0.094*sin(phase));
        base*=1.0-0.57*exp(-3.1*max(0.0,abs(q.x)-0.68+0.12*q.z*q.z))*exp(-3.0*max(0.0,abs(q.z)-2.3));
    }else{
        float board=floor(st.y/0.188+0.5);
        if(mat>1.5){st=vec2(q.y,q.z+0.37*q.x);board=floor(q.z/0.345+0.5);}
        if(mat==7.0){st=vec2(q.y,q.x+0.62*(q.z-0.118*q.y));board=1.0;}
        if(mat==3.0)st=vec2(q.y,q.x-0.145*q.y+0.52*(q.z+0.303*q.y));
        if(mat==4.0)st=vec2(q.x,q.y+0.216*q.x);
        if(mat==3.0||mat==4.0)board=0.0;
        if(mat==11.0)st=vec2(q.z,q.y-0.266*q.z);
        float seed=hash12(vec2(board,mat));
        vec2 fiber=vec2(st.x*3.1,st.y*55.0+0.81*patchy+seed*17.0);
        float grain=fbmLod(fiber,4,fp*39.0);
        float split=smoothstep(0.14,0.42,grain);
        base=mix(vec3(0.078,0.027,0.014),vec3(0.67,0.279,0.088),
                 clamp(0.22+0.43*seed+grain+0.49*grit,0.0,1.0))*(1.0-0.8*split);
        float moss=smoothstep(0.18,0.56,0.47*n.y+patchy+0.36*grit);
        base=mix(base,vec3(0.125,0.21,0.046)*(0.91+grit),moss);
        n=normalize(n+vec3(grit,grain,patchy)*0.28);
        // Limestone cups cling to sheltered patches. Shade their rims at
        // the plank scale and fade to an aggregate stain at distance.
        vec2 cell=rot2(0.73)*(st*27.0)+patchy*0.51;
        vec3 shell=hash33(vec3(floor(cell),board));
        vec2 c=fract(cell)-0.5+0.53*(shell.xy-0.5);
        float r=length(c)/(0.52+0.57*shell.z);
        float colony=smoothstep(0.099,0.34,patchy+0.22*shell.z);
        float cup=colony*(1.0-smoothstep(0.17,0.26,r));
        vec3 lime=vec3(0.61,0.48,0.31)*(0.17+smoothstep(0.04,0.105,r));
        base=mix(base, mix(lime,vec3(0.34,0.27,0.16),smoothstep(0.004,0.012,fp)),cup);
        // Oxide deposits wick into the fibers below iron straps.
        if(mat==1.0){
            float z=q.z+0.045*sin(3.7*q.z+q.y)*q.y-0.081*q.y*q.z;
            float bleed=abs(z-0.345*floor(z/0.345+0.5));
            base=mix(base,vec3(0.23,0.061,0.014),0.59*(1.0-smoothstep(0.04,0.084,bleed+0.046*grit)));
        }
        // Tarred lashings around the forestay and the spar crossing.
        if((mat==7.0&&abs(q.y-1.16)<0.071)||(mat==3.0&&abs(q.y-1.13)<0.112)){
            base=vec3(0.24,0.136,0.057)*(0.86+0.46*sin(249.0*q.y+3.0*q.x));
        }
        if(mat==5.0){
            float braid=sin(190.0*q.z+171.0*q.x+44.0*q.y);
            base=vec3(0.18,0.097,0.041)*(0.85+0.23*braid);
            n=normalize(n+0.092*braid*vec3(1,0,1));
        }
        if(mat==6.0)base=vec3(0.73,0.067,0.018)*(0.9+patchy+grit);
        float mineral=fbmLod(14.0*(p.zy+p.x*vec2(0.62,0.84)),4,fp*14.0);
        if(mat==8.0){
            float oxide=smoothstep(-0.36,0.41,mineral+patchy+grit*0.65);
            base=mix(vec3(0.072,0.080,0.071),vec3(0.64,0.166,0.035),oxide)*(0.73+grit);
            n=normalize(n+vec3(mineral,grit,patchy)*0.43);
        }
        if(mat==9.0){
            base=mix(vec3(0.118,0.123,0.096),vec3(0.49,0.40,0.31),smoothstep(-0.38,0.26,grit+patchy));
            n=normalize(n+0.7*vec3(grit,mineral,patchy));
        }
        if(mat==12.0){
            base=mix(vec3(0.026,0.065,0.029),vec3(0.17,0.25,0.055),smoothstep(0.0,0.38,p.y-sandHeight(p.xz)));
        }
        if(mat==10.0){
            base=mix(vec3(0.58,0.074,0.028),vec3(0.93,0.264,0.049),smoothstep(0.1,0.49,p.y+mineral));
            base*=0.86+grit;
        }
        ao*=0.64+0.36*smoothstep(0.0,0.22,p.y-sandHeight(p.xz));
    }
    vec2 l=projectLight(p);
    vec2 lens=2.25*l+0.26*vec2(sin(6.2*l.y-iTime),cos(5.4*l.x+0.8*iTime))+0.58*vec2(sin(l.y*3.6+iTime*0.57),cos(l.x*3.2-iTime*0.61));
    float caustic=causticLace(lens,iTime*0.43,3.0*fp+0.077);
    float focus=0.5+0.5*sin(3.2*l.y+2.6*l.x+2.7*sin(l.x*2.6+iTime*0.4));
    float key=(0.63+0.78*focus+caustic*(0.20+0.89*focus))*shadow;
    float diffuse=max(dot(n,sun),0.0);
    if(mat==6.0)diffuse=1.42;
    if(mat==12.0)diffuse=0.21+0.61*abs(dot(n,sun));
    vec3 fill=vec3(0.102,0.249,0.32)*(0.74+0.44*n.y);
    float sheen=pow(max(0.0,dot(reflect(rd,n),sun)),mat==8.0?42.0:23.0);
    // Broad off-axis dive lamp, limited by distance to the wreck.
    vec3 delta=vec3(3.22,1.94,2.63)-p;
    float lamp=max(0.0,dot(n,normalize(delta)));
    if(lamp>0.0 && length(p)<4.1)lamp*=0.12+0.88*visibility(p+n*0.008,normalize(delta));
    float beam=exp(-0.29*dot(p-vec3(0.76,0.38,0.97),p-vec3(0.76,0.38,0.97)));
    if(mat==0.0||mat==9.0||mat==12.0)beam*=0.39;
    if(mat==8.0){
        float glint=pow(max(0.0,dot(reflect(rd,n),normalize(delta))),17.0);
        base+=vec3(0.31,0.24,0.16)*glint;
    }
    if(mat==6.0)fill+=vec3(1.66,0.38,0.12);

    vec3 torch=vec3(2.35,1.81,1.36)*beam*lamp;
    return ao*(base*(fill+torch)+key*(base*diffuse+0.21*sheen)*vec3(1.17,1.64,1.53));
}
// A distant shoal crosses behind the bow. Intersect a vertical plane
// in world space, so an orbit changes both bearing and apparent size.
float shoal(vec3 ro,vec3 rd,float depth){
    vec2 axis=vec2(0.8,0.6);
    float den=dot(rd.xz,axis);
    if(den>=-0.01)return 0.0;
    float t=(-3.6-dot(ro.xz,axis))/den;
    if(t>depth)return 0.0;
    vec3 p=ro+t*rd;
    vec2 pos=vec2(dot(p.xz,vec2(0.6,-0.8)),p.y);
    float school=0.0;
    for(int i=0;i<19;i++){
        float id=float(i);
        vec3 h=hash33(vec3(id,12,5));
        float x=mod(0.31*iTime+3.9*h.x+8.0,28.0)-14.0;
        float y=1.34+1.39*h.y+0.24*sin(1.4*x)+0.08*cos(id+1.6*iTime);
        vec2 f=(pos-vec2(x,y))/(0.11+0.12*h.z);
        f.y-=0.17*f.x*sin(1.6*iTime+id);
        float body=length(f*vec2(1,2.95-0.67*clamp(f.x,-1.0,1.0)))-0.81;
        float fin=max(abs(f.x+0.24+0.61*f.y)+0.75*f.y-0.40,abs(f.y-0.25)-0.21);
        body=min(body,fin);
        float tail=max(abs(f.y)+0.59*(f.x+0.60),-f.x-1.23+0.34*abs(f.y)+0.14*cos(8.0*iTime+id));
        school=max(school,(1.0-smoothstep(11.0,13.9,abs(x)))*(0.35+0.47*h.z)*(1.0-smoothstep(-0.08,0.12,min(body,tail))));
    }
    return school*exp(-0.39*MURK*t);
}
// Advect suspended grains on depth slices, clipped against the first hit.
float silt(vec3 ro,vec3 rd,float depth){
    float dust=0.0;
    for(int j=1;j<=7;j++){
        float z=float(j)*0.86;
        if(z>depth)break;
        vec3 point=ro+rd*z;
        vec2 st=vec2(dot(point.xz,vec2(0.6,-0.8)),point.y)+float(j)*13.0;
        st+=vec2(-0.049*iTime,0.026*sin(2.9*st.x+iTime*0.68)+0.006*iTime);
        st*=3.1;
        vec3 h=hash33(vec3(floor(st),z));
        float r=length(fract(st)-0.1-0.8*h.xy);
        dust+=smoothstep(0.0,0.16,depth-z)*h.z*h.z*(1.0-smoothstep(0.0,0.007*z+0.011,r))/(1.0+z);
    }
    return dust;
}
vec3 render(vec2 uv,out float work){
    // Offset the default orbit to open up the breach in profile.
    float a=CAMERA_ARC-0.245+0.051*sin(iTime*0.24);
    vec3 ro=vec3(4.98*cos(a),2.03-1.8*DIVE_DEPTH+0.062*sin(0.61*iTime),4.98*sin(a));
    vec3 rd=cameraRay(cameraMatrix(ro,vec3(0,0.48,0.42),-0.043),uv,2.11);
    float glow=exp(-1.59*dot(uv+vec2(0.64,-1.02),uv+vec2(0.64,-1.02)));
    vec3 water=mix(vec3(0.001,0.016,0.026),vec3(0.009,0.135,0.196),smoothstep(-0.32,0.47,rd.y))
              +glow*vec3(0.28,0.69,0.68);
    vec3 col=water;
    float t=0.02;
    for(int i=0;i<158;i++){
        vec3 p=ro+t*rd;
        vec2 h=wreckMap(p);
        work=float(i+1)/158.0;
        if(h.x<0.00045+0.00021*t){
            float fp=2.0*t/(2.11*iResolution.y);
            vec3 lit=shade(p,rd,h.y,fp);
            vec3 trans=beerTransmittance(MURK*vec3(1.96,1.09,0.96),t*(0.59+0.067*t));
            col=lit*trans+water*pow(1.0-trans,vec3(2.4));
            break;
        }
        t+=h.x;
        if(t>19.0)break;
    }
    // Integrate the light shaft pattern along the visible segment.
    float span=min(t,12.0),shaft=0.0;
    for(int j=0;j<12;j++){
        float s=(float(j)+0.5)*span/12.0;
        vec2 r=projectLight(ro+s*rd);
        shaft+=exp(-0.20*s)*causticLace(0.74*r,0.22*iTime,0.11)*span/12.0;
    }
    col+=shaft*vec3(0.029,0.067,0.072)*(0.24+glow);
    // Shift the fine shaft streaks with the camera drift.
    float ray=(uv.x+0.58*uv.y)/(1.63-0.72*uv.y)+1.7*(a-CAMERA_ARC)+0.031*sin(uv.x+iTime*0.48);
    float bars=fbmLod(vec2(ray*6.5,0.22*iTime),5,0.01);
    col+=vec3(0.18,0.48,0.44)*max(0.0,0.29+bars)*glow*smoothstep(2.0,11.0,t);
    col*=1.0-shoal(ro,rd,t);
    col+=vec3(0.36,0.56,0.51)*silt(ro,rd,t);
    return col*(1.14-0.146*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float work;
#if DEBUG_MODE == 4
    render(uv,work);
    vec3 col=tonemapNeutral(vec3(work,work*work,1.0-work));
#else
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(0.46365)*(vec2(i%2,i/2)-0.5);
        col+=0.25*tonemapNeutral(render(uv+offset/iResolution.y,work));
    }
#endif
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
