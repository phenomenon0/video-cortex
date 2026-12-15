#version 300 es
// vec2 shorelineWaveMask(float shoreDist, float waterDepth, float time, float wavelength, float footprint) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-211-shorelineWaveMask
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

// ---- shader-skills library: water ----
// Angular frequency sqrt(g*k*tanh(k*depth)) for finite-depth gravity waves. Nonpositive inputs are clamped.
float waterDispersion(float k, float depth, float gravity) {
    k = max(k,0.0);
    float e = exp(-2.0*k*max(depth,0.0));
    return sqrt(max(gravity,0.0)*k*(1.0-e)/(1.0+e));
}
// Shoreline-hugging wave ripples and foam mask from top-down shore distance (>= 0 in water) and water depth. Returns vec2(rippleOffset, foamMask). Vanishes on dry land (waterDepth <= 0) and attenuates subpixel bands.
vec2 shorelineWaveMask(float shoreDist, float waterDepth, float time, float wavelength, float footprint) {
    if (waterDepth <= 0.0) return vec2(0.0);
    float wl = max(wavelength, 0.05);
    float dist = max(shoreDist, 0.0);
    float keep = smoothstep(2.0, 6.0, wl / max(footprint, 1e-5));
    float shoreBand = exp(-dist / (2.5 * wl)) * smoothstep(0.0, 0.06, waterDepth);
    float phase = TAU * dist / wl + time * waterDispersion(TAU / wl, max(waterDepth, 0.05), 9.81);
    float ripple = 0.018 * shoreBand * keep * sin(phase);
    float crest = smoothstep(0.25, 0.92, 0.5 + 0.5 * sin(phase));
    float shallow = 1.0 - smoothstep(0.02, 0.34, waterDepth);
    float foam = clamp(shoreBand * (0.45 * shallow + 0.55 * crest * keep * exp(-dist / (1.4 * wl))), 0.0, 1.0);
    return vec2(ripple, foam);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// Ochre tide • a sea star in the last light
// @render time=0.85
const float spacing = 0.82;
const vec2 center = vec2(-0.42,-0.105);
const vec3 sun = vec3(-0.72,0.48,0.50);

float fall(float a,float b,float x){return 1.0-smoothstep(a,b,x);}
float joinSoft(float a,float b,float k){
    float h=max(k-abs(a-b),0.0);
    return min(a,b)-h*h*0.25/k;
}
// Bent tapering rays. Keep local coordinates on the nearest ray for ossicle growth.
float star(vec2 p,out vec2 uv){
    float d=2.0, best=2.0;
    for(int i=0;i<5;i++){
        float j=float(i);
        float a=0.08+j*TAU/5.0+0.08*sin(j*17.0);
        vec2 q=mat2(cos(a),-sin(a),sin(a),cos(a))*p;
        float len=0.63+0.072*sin(4.0*j+1.0);
        float u=clamp(q.x/len,0.0,1.0);
        q.y+=u*u*(0.085*sin(4.0*u+j*3.0)+0.049*cos(j));
        float width=mix(0.168,0.032,u);
        float dist=length(vec2(q.x-len*u,q.y))-width;
        if(dist<best){best=dist;uv=vec2(u,q.y/width);}
        d=joinSoft(d,dist,0.116);
    }
    return d;
}
// Cell-local displacement and stable variation for sand fragments and bubbles.
vec3 grain(vec2 p){
    vec3 cell=vec3(2.0);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(p)+vec2(i,j);
        vec3 h=hash32(id);
        vec2 v=p-id-0.5-0.72*(h.xy-0.5);
        if(dot(v,v)<dot(cell.xy,cell.xy))cell=vec3(v,h.z);
    }
    return cell;
}
vec3 animal(vec2 p,out vec3 dye){
    vec2 uv;
    float d=star(p,uv);
    float mottling=fbm(13.0*p,4);
    d+=0.009*fbm(p*58.0,3);
    vec3 g=grain(62.0*p+0.26*mottling);
    float r=length(g.xy);
    float plate=fall(0.04,0.47,r);
    float ridge=fall(0.0,0.54,abs(uv.y));
    float spine=length(vec2(fract(uv.x*8.1+2.7*uv.x*uv.x+0.16*mottling)-0.5,uv.y*1.56));
    float knob=fall(0.01,0.43,spine)*smoothstep(0.17,0.34,uv.x);
    float bulge=sqrt(max(0.0,-d));
    float h=0.235*bulge+0.021*knob+0.004*plate+0.013*mottling;
    float pigment=clamp(0.42+0.83*mottling+0.43*ridge+0.36*(g.z-0.5),0.0,1.0);
    dye=mix(vec3(0.28,0.012,0.007),vec3(1.0,0.217,0.017),pigment);
    float pearl=plate*smoothstep(0.58,0.91,g.z+0.22*abs(uv.y));
    dye=mix(dye,vec3(1.0,0.69,0.35),max(pearl,knob));
    dye*=0.73+0.46*plate;
    return vec3(d,h,bulge);
}
vec3 beach(vec2 q,float dry,float px,out float relief){
    float bed=fbm(q*3.5,6);
    float grainy=valueNoise(q*258.0);
    float drift=fbm(vec2(12.0,3.0)*q+bed,4);
    vec3 sand=mix(vec3(0.29,0.132,0.052),vec3(0.86,0.60,0.34),dry);
    sand*=0.9+bed*0.52+drift*0.4+0.45*(grainy-0.5);
    // Broken shell grit collects in the darker troughs.
    for(int i=0;i<2;i++){
        float scale=i==0?21.0:77.0;
        vec3 g=grain(q*scale);
        float rad=(i==0?0.235:0.29)*smoothstep(i==0?0.92:0.68,1.02,g.z-0.25*drift);
        float edge=px*scale*0.54;
        float size=length(g.xy*vec2(1.0,1.36));
        float visible=smoothstep(0.01,0.105,rad);
        sand*=1.0-0.72*visible*fall(rad-edge,rad+edge+0.08,length(g.xy+sun.xy*rad*0.69));
        vec3 grit=mix(vec3(0.096,0.046,0.02),vec3(1.0,0.83,0.58),fract(g.z*37.0));
        sand=mix(sand,grit*(0.68+2.6*dot(g.xy,sun.xy)),visible*fall(rad-edge,rad+edge,size));
    }
    relief=0.0;
    vec2 v=q-center;
    if(length(v)>1.0)return sand;
    vec2 dummy;
    float sh=star(v+sun.xy*0.064,dummy);
    sh=joinSoft(sh,star(v+sun.xy*0.128,dummy)+0.045,0.028);
    vec3 dye,aux;
    vec3 shell=animal(v,dye);
    float d=shell.x;
    sand*=mix(vec3(0.13,0.19,0.28),vec3(1.0),smoothstep(-0.025,0.034,sh));
    sand*=0.31+0.69*smoothstep(0.0,0.037,d);
    if(d>px)return sand;
    vec2 e=vec2(max(0.002,px*0.54),0);
    vec3 n=normalize(vec3(animal(v-e.xy,aux).y-animal(v+e.xy,aux).y,
                          animal(v-e.yx,aux).y-animal(v+e.yx,aux).y,2.0*e.x));
    vec3 lit=dye*(vec3(0.22,0.29,0.42)+vec3(1.54,1.23,0.87)*max(0.0,dot(n,sun)));
    float spec=max(0.0,dot(n,normalize(sun+vec3(0,0,1))));
    lit+=vec3(1,0.83,0.59)*(0.31*pow(spec,53.0)+0.085*pow(spec,9.0));
    relief=max(0.0,shell.y)*fall(-px,px,d);
    return mix(sand,lit,fall(-px,px,d));
}
float chop(vec2 p,vec2 flow){
    return 0.009*fbm(p*vec2(4,8)+flow*0.42,3)+0.0014*fbm(p*vec2(19,36)-flow*0.54,3);
}
vec3 exposeBeach(vec2 fragCoord){
    float px=2.0/iResolution.y;
    vec2 p=(fragCoord-0.5*iResolution.xy)*px;
    float a=TAU*fract(iTime/3.0);
    vec2 flow=vec2(cos(a),sin(a));
    vec2 across=vec2(0.81,0.586);
    float coast=dot(p,across)-0.092+0.078*sin(4.1*p.y)+0.14*fbm(3.3*p,6);
    float d=coast+0.233*sin(a-0.64)+0.032*fbm(p*12.0+flow,4);
    float depth=max(0.0,d*0.51);
    float t=a/waterDispersion(TAU/spacing,max(depth,0.05),9.81);
    vec2 w=shorelineWaveMask(max(0.0,d),depth,t,spacing,fwidth(d));
    vec2 e=vec2(max(px,0.004),0);
    vec2 slope=vec2(chop(p+e.xy,flow)-chop(p-e.xy,flow),chop(p+e.yx,flow)-chop(p-e.yx,flow))/(2.0*e.x);
    slope+=across*(w.x*5.0+0.04*sin(d*18.0+2.0*a));
    float dry=fall(-0.53,-0.24,coast+0.075*fbm(6.0*p,4));
    float relief;
    vec3 col=beach(p-clamp(slope,vec2(-0.16),vec2(0.16))*min(depth,0.23)*0.145,dry,px,relief);
    depth=max(0.0,depth-relief);
    vec3 tr=exp(-depth*vec3(8.9,3.65,3.25));
    vec3 sea=mix(vec3(0.001,0.091,0.114),col,tr);
    sea*=0.94+11.0*w.x+0.78*slope.y;
    float sky=smoothstep(-0.08,0.12,slope.y-slope.x);
    sea+=vec3(0.042,0.112,0.153)*sky;
    vec2 glint=slope-vec2(0.09,-0.109)-vec2(0.023,-0.035)*(p.x-0.7*p.y);
    sea+=vec3(1.0,0.86,0.64)*1.71*exp(-390.0*dot(glint,glint));
    vec2 adv=p+across*0.195*sin(a-0.64)+0.025*flow;
    adv+=0.048*fbm(adv*6.0+flow*0.2,4);
    float lace=fbm(adv*11.0,5);
    vec3 bubble=grain(adv*32.0);
    float radius=length(bubble.xy);
    float foam=w.y+0.52*lace;
    float film=smoothstep(0.215,0.43,foam);
    // Drainage leaves thin translucent patches with bright capillary rims.
    float hole=radius-0.43*smoothstep(0.16,0.98,bubble.z-0.35*lace);
    float rim=fall(0.0,0.084,abs(hole))*smoothstep(0.24,0.62,bubble.z);
    float holes=fall(-0.09,0.051,hole)*smoothstep(0.23,0.53,bubble.z);
    float pore=length(grain(adv*83.0).xy);
    float bubbles=0.67+0.23*valueNoise(adv*161.0)+0.22*smoothstep(0.08,0.38,pore);
    vec3 cream=mix(vec3(0.32,0.51,0.59),vec3(1.29,1.16,0.94),
                   smoothstep(0.24,0.68,foam+lace*0.43));
    cream*=bubbles*(1.0+0.38*dot(bubble.xy,sun.xy))+0.44*rim;
    sea*=1.0-0.42*smoothstep(0.16,0.31,foam);
    sea=mix(sea,cream,film*(1.0-holes*0.78));
    col=mix(col,sea,smoothstep(0.0,0.011,depth));
    // Soft shade at the frame edges and a shoulder for reflected sunlight.
    float shade=smoothstep(-0.98,0.04,p.x*0.49+p.y*0.76+0.19*fbm(p*2.5,3));
    col*=mix(vec3(0.32,0.43,0.61),vec3(1.19,1.12,1.08),shade);
    col*=1.08-0.096*dot(p,p);
    col=max(col,vec3(0));
    vec3 over=max(col-0.58,vec3(0));
    return min(col,vec3(0.58))+0.42*(1.0-exp(-over/0.42));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<2;i++)for(int j=0;j<2;j++)
        col+=0.25*exposeBeach(fragCoord+0.5*vec2(i,j)-0.25);
    fragColor=vec4(linearToSrgb(col),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
