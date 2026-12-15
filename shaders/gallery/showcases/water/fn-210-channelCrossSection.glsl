#version 300 es
// vec2 channelCrossSection(float dist, float floorWidth, float halfWidth, float bedDepth, float bankHeight) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-210-channelCrossSection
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

// ---- shader-skills library: water ----
// Analytic C2-smooth tidal channel cross-section: returns vec2(elevation, dh/ddist) for unsigned distance dist from the channel centerline. Flat at bedDepth inside floorWidth and bankHeight beyond halfWidth, with zero first and second derivatives at both endpoints for seam-free tile joins.
vec2 channelCrossSection(float dist, float floorWidth, float halfWidth, float bedDepth, float bankHeight) {
    float fw = max(floorWidth, 0.0);
    float span = max(halfWidth - fw, 1e-4);
    float d = abs(dist);
    if (d <= fw) return vec2(bedDepth, 0.0);
    if (d >= fw + span) return vec2(bankHeight, 0.0);
    float t = (d - fw) / span;
    float s = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    float ds = 30.0 * t * t * (t - 1.0) * (t - 1.0);
    return vec2(mix(bedDepth, bankHeight, s), (bankHeight - bedDepth) * ds / span);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Silks of the flats | overhead, 1 scene unit = 1 metre
// @render time=0.35
const float PERIOD=3.0;
const float TA=6.283185307;
const float TIDE=0.038;
const int AA=2;
float phase;
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float squareF(float x){return x*x;}
float soft(float d,float w){return 1.0-smoothstep(-w,w,d);}
vec2 survey(vec2 p){
    float axis=p.y-0.38*p.x-0.49*sin(1.24*p.x+0.3)-0.31*fbm(p,5);
    vec2 profile=channelCrossSection(abs(axis),0.17,2.38,-1.64,0.12);
    return vec2(profile.x,sign(axis)*profile.y);
}
// Small, overlapping lenses focus the same moving light on hide and sand.
float focusLight(vec2 p,vec2 drift){
    vec2 v=p*4.7;
    vec2 z=v+0.54*vec2(gradientNoise(v+drift),gradientNoise(v+4.2-drift.yx));
    float a=gradientNoise(z+0.36*drift);
    float b=gradientNoise(spin(0.83)*z-0.49*drift+10.3);
    return exp(-34.0*abs(a)) + exp(-36.0*abs(b)) + 2.0*exp(-28.0*(abs(a)+abs(b)));
}
float oval(vec2 p,vec2 radii){return (length(p/radii)-1.0)*min(radii.x,radii.y);}
float weld(float a,float b,float r){
    float x=max(r-abs(a-b),0.0);
    return min(a,b)-0.25*x*x/r;
}
// Local coordinates point along the swimming direction. Invert projected
// span compression before looking up pigmentation and the scalloped edge.
vec3 skate(vec3 col,vec2 p,float beat,float size,float pen,float immersion,float caustic){
    float x=p.x;
    float v=abs(p.y);
    float motion=beat+2.1*x-2.7*v;
    float u=v*(1.0+v*(0.132+0.132*sin(motion)));
    float edge=0.419-0.817*u+0.042*sin(u*5.7);
    float trail=-0.366+0.166*sin(u*3.18)-0.064*u;
    float wing=-weld(-max(x-edge,trail-x),1.0-u,0.016);
    float d=weld(wing,oval(vec2(x-0.39,u),vec2(0.167,0.133)),0.052);
    d=weld(d,oval(vec2(x-0.539,u),vec2(0.070,0.095)),0.017);
    d=weld(d,oval(vec2(x+0.33,u-0.061),vec2(0.11,0.052)),0.022);
    float t=max(-x-0.28,0.0);
    float tail=abs(p.y-0.10*t*sin(beat-t*2.5))-0.015+0.005*t;
    d=weld(d,max(max(tail,t-1.56),x+0.24),0.024);
    if(pen>0.0)return col*(1.0-0.79*soft(d,pen));
    float aa=2.1/(size*iResolution.y);
    if(d>aa)return col;
    vec2 st=vec2(x,u);
    float spine=exp(-squareF(u*7.2)-squareF((x-0.075)*2.2));
    float ridge=exp(-squareF((u-0.066)*39.0)-squareF((x-0.10)*3.7));
    float rim=exp(-squareF((x-edge+0.026)*22.0))*smoothstep(0.14,0.3,u);
    float flex=0.5+0.5*cos(motion+0.87*smoothstep(-0.14,0.14,p.y)*2.0-0.87);
    float light=0.19+1.06*flex+0.83*spine+0.37*ridge+0.6*rim;
    // Spots follow the leading edge in oblique rows
    vec2 cells=vec2(x+0.5*u,p.y<0.0?-u:u)*vec2(12.8,15.5);
    cells.x+=0.49*floor(cells.y);
    vec2 rnd=hash22(floor(cells)+floor(10.0*size));
    float dotD=length(fract(cells)-0.5-0.47*(rnd-0.5));
    float pigment=soft(dotD-0.105-0.118*rnd.y,aa*11.0)*smoothstep(0.012,0.057,-d)*(1.0-smoothstep(0.30,0.46,x));
    vec3 skin=mix(vec3(0.012,0.027,0.042),vec3(0.49,0.62,0.56),pigment);
    skin*=light*(0.90+0.23*valueNoise(st*127.0));
    skin+=vec3(0.037,0.073,0.088)*(ridge+rim+0.6*spine+0.73*squareF(flex)*smoothstep(0.0,0.12,-d));
    skin+=vec3(0.17,0.17,0.125)*exp(-squareF(d*95.0))*smoothstep(-0.39,-0.24,x);
    // Fine radial supports run out to the thin trailing membrane.
    float strut=cos(118.0*u/(1.15-x)+2.0*sin(u*18.0));
    skin*=1.0+0.115*strut*smoothstep(0.11,0.3,u)*exp(-squareF(9.0*(x-trail)));
    skin*=1.0-0.53*smoothstep(0.3,0.62,-x);
    vec2 eye=st-vec2(0.426,0.11);
    skin=mix(skin,vec3(0.003,0.008,0.011),soft(length(eye)-0.024,aa));
    skin+=0.66*exp(-squareF(length(eye+0.009)*122.0));
    skin*=1.0-0.94*soft(oval(st-vec2(0.35,0.092),vec2(0.04,0.014)),aa);
    skin*=0.90+0.58*caustic;
    skin=mix(skin,vec3(0.0,0.20,0.23),immersion);
    return mix(col,skin,soft(d,aa));
}
vec3 passRay(vec3 c,vec2 p,vec2 pos,float size,float a,float b,float depth,vec2 drift){
    vec2 q=spin(-a)*(p-pos);
    float gap=max(0.0,depth-0.19+0.05*sin(b));
    c=skate(c,(q-spin(-a)*vec2(0.22,-0.33)*gap)/size,b,size,0.012+0.041*gap,0.0,0.0);
    return skate(c,q/size,b,size,0.0,0.043-0.018*sin(b),focusLight(p,drift));
}
vec3 lagoon(vec2 p){
    vec2 wind=vec2(cos(phase),sin(phase));
    vec2 r=spin(0.42)*p*vec2(6.0,11.0);
    vec2 w=valueNoiseD(r+0.42*wind).yz+0.39*valueNoiseD(spin(0.81)*r*2.43+0.6*wind.yx).yz;
    vec2 s=survey(p);
    float depth=max(0.0,TIDE*sin(phase)-s.x);
    vec2 q=p+0.009*w*depth;
    float stain=fbm(q*2.3,6);
    float ripple=42.0*q.x-13.0*q.y+12.0*stain+6.0*sin(2.3*q.y);
    float relief=cos(ripple)+0.44*cos(2.0*ripple+0.74);
    float grit=valueNoise(q*112.0);
    float shoal=smoothstep(-0.16,0.27,fbm(q*1.4+4.0,4));
    vec3 sand=vec3(1.46,1.04,0.59)*(0.83+0.22*relief*shoal+0.33*stain+0.19*grit+0.22*s.y);
    sand*=1.0-0.76*smoothstep(0.11,0.44,stain+0.22*fbm(q*24.0,3)+0.09*grit);
    sand*=1.0+0.81*focusLight(q,wind)*smoothstep(0.01,0.55,depth);
    // Alternating saturated and dry layers follow the high-water contour.
    float wrack=s.x+0.042*stain+0.009*(grit-0.5);
    sand*=0.71+0.29*smoothstep(0.031,0.105,wrack);
    sand*=1.0-0.29*exp(-squareF(110.0*(wrack-0.064)));
    sand*=1.0+0.41*smoothstep(0.11,0.63,depth);
    vec3 c=mix(vec3(0.001,0.026,0.052),sand,exp(-depth*vec3(4.5,1.84,1.42)));
    c=passRay(c,p+w*0.004,vec2(-0.53,-0.28)+vec2(0.103,0.060)*wind,1.13,0.54,phase,depth,wind);
    c=passRay(c,p+w*0.005,vec2(1.54,0.79)+vec2(0.115,0.047)*wind.yx,0.73,0.12,phase+1.8,depth,wind);
    float lip=s.x-TIDE*sin(phase)+0.005*w.x;
    c+=vec3(0.58,0.61,0.48)*exp(-squareF(lip*136.0))*(0.15+grit);
    float sun=exp(-6.0*dot(w-vec2(0.91,1.01),w-vec2(0.91,1.01)));
    c+=smoothstep(0.0,0.07,depth)*(vec3(0.003,0.009,0.016)*(1.0+w.y*0.45)+0.53*sun*(0.07+1.6*smoothstep(-0.9,2.8,p.x+p.y)));
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TA*fract(iTime/PERIOD);
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 total=vec3(0.0);
    float framing=2.0*max(1.0,1.777778*iResolution.y/iResolution.x);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 offset=(vec2(i,j)+0.5)/float(AA)-0.5;
        vec3 c=lagoon((uv+2.0*offset/iResolution.y)*framing);
        c=max(c,vec3(0.0))*max(0.32,1.0-0.121*dot(uv,uv));
        total+=c/(1.0+0.46*c);
    }
    fragColor=vec4(linearToSrgb(total/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
