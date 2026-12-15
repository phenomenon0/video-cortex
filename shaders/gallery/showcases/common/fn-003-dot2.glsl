#version 300 es
// float dot2(vec2 v) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-003-dot2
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
// Tokay | a break in the canopy
// @render time=1.2
#define DEBUG_MODE 0
#define AA 4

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
const float OPEN = 0.35;
const float CLOSED = 0.043;
const float LIMBUS = 0.706;
float bell(float x){return exp(-x*x);}


// The orbital rim is compressed under the brow. The same aperture
// clips the cornea and anchors the rolled edge and its shadow.
float orbit(vec2 p){
    return sqrt(dot2(p*vec2(0.965,1.045)))+0.037*p.x*p.y
        +0.061*max(p.y,0.0)*p.y+0.015*fbm(p*4.0,3);
}

// Height, interstitial occlusion and pigmentation. Blend distances
// near three-way junctions to round the corners of each tubercle.
vec3 relief(vec2 p,float r){
    vec2 dir=p/max(length(p),0.001);
    vec2 st=p*vec2(9.0,10.8)+dir*(0.95*exp(-3.8*abs(r-0.73)));
    vec2 uv=st+0.48*vec2(gradientNoise(p*5.0),gradientNoise(p*5.0+47.0));
    uv+=0.048*vec2(gradientNoise(p*28.0),gradientNoise(p*28.0+21.0));
    float weights=0.0, energy=0.0, tint=0.0, radial=0.0;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        vec2 id=floor(uv)+vec2(i,j);
        vec2 q=uv-id-0.5-0.83*(hash22(id)-0.5);
        float d=dot2(q);
        float w=exp(-14.0*d);
        weights+=w;
        energy+=w*w;
        tint+=w*hash12(id+42.0);
        radial+=w*d;
    }
    float id=tint/max(1e-12,weights);
    float a=radial/max(1e-12,weights);
    float pad=smoothstep(0.38,1.0,energy/max(1e-24,weights*weights));
    float h=pad*0.006+(0.014+0.019*id*id)*exp(-4.6*a);
    float rim=bell((r-0.77)/0.069);
    float scallop=gradientNoise(dir*24.0);
    h=mix(h,0.008*scallop+0.003*gradientNoise(dir*53.0),rim);
    h+=0.051*rim+0.012*bell((r-0.721)/0.014)-0.019*bell((r-0.876)/0.032);
    h+=0.0015*gradientNoise(uv*3.2)+0.00092*gradientNoise(p*85.0);
    return vec3(h,mix(pad,0.8+0.35*scallop,rim),mix(0.5,id,pad));
}

vec3 hide(vec2 p,float r,vec3 light,float sun){
    float e=0.003;
    vec2 dx=vec2(e,0),dy=dx.yx;
    vec3 m=relief(p,r);
    vec2 slope=(m.xx-vec2(relief(p+dx,orbit(p+dx)).x,relief(p+dy,orbit(p+dy)).x))/e;
    vec3 n=normalize(vec3(slope+0.63*p,1.0));
    float rim=bell((r-0.758)/0.068);
    float spot=smoothstep(0.13,0.26,fbm(p*3.2,4)+0.24*(m.z-0.5));
    vec3 c=mix(vec3(0.056,0.21,0.23),vec3(0.85,0.13,0.016),spot);
    c=mix(c,vec3(0.40,0.21,0.084),rim);
    c*=0.34+1.05*m.z+0.36*fbm(p*58.0,3);
    float ao=(0.29+0.71*m.y)*(1.0-0.67*bell((r-0.879)/0.049));
    float shade=smoothstep(-0.4,0.55,dot(light.xy,p)+0.27+0.8*(r-0.9));
    float diffuse=max(0.0,dot(n,light)*0.85+0.15);
    float spec=max(dot(n,normalize(light+vec3(0,0,1))),0.0);
    vec3 key=vec3(1.5,1.27,0.92)*(0.54+sun)*shade;
    vec3 fill=vec3(0.09,0.19,0.28)*(0.7-0.5*n.x);
    vec3 result=c*(fill+key*diffuse)+key*(0.14*pow(spec,14.0)+0.64*pow(spec,77.0));
    result+=vec3(0.12,0.26,0.37)*pow(max(0.0,dot(n,normalize(vec3(0.8,-0.3,0.75)))),34.0);
    return result*ao*smoothstep(0.697,0.731,r);
}

// Sky seen through leaves, with a fork cutting across the sun.
vec3 canopy(vec3 v,float t,float sun){
    vec2 s=v.xy+0.012*vec2(sin(t),cos(t));
    float leaves=fbm(s*7.0,5)+0.21*gradientNoise(s*74.0);
    float sky=smoothstep(-0.06,0.12,leaves+0.17);
    float trunk=abs(s.x+0.42*s.y+0.12+0.035*gradientNoise(s*4.0));
    sky*=smoothstep(0.008,0.026,trunk);
    sky*=smoothstep(0.007,0.021,abs(s.x-0.59*s.y+0.67+leaves*0.027));
    float window=smoothstep(0.04,0.55,v.y)*smoothstep(-0.25,0.38,v.z);
    float d=dot2((s-vec2(-0.52,0.53))*vec2(1.0,1.45));
    return window*(vec3(0.25,0.47,0.66)*(0.04+sky*0.54)*(0.44+sun)
        +vec3(1.0,0.93,0.73)*(14.0*exp(-d*550.0)*(0.12+sky)+0.82*exp(-d*68.0))*sun);
}

vec3 shot(vec2 p,float t){
    float sun=0.5-0.5*cos(t);
    float aperture=mix(OPEN,CLOSED,smoothstep(0.12,0.89,0.5-0.5*cos(t-0.45)));
    vec3 light=normalize(vec3(-0.69,0.84,0.46));
    float r=orbit(p);
    if(r>LIMBUS)return hide(p,r,light,sun);
    vec2 u=p/0.776;
    float rr=dot2(u);
    vec2 gaze=vec2(0.073,-0.031)*(smoothstep(-0.35,0.26,sin(t-0.5))-0.5);
    vec2 q=u*(1.0+0.155*rr)-gaze;
    float radius=sqrt(dot2(q));
    vec2 dir=q/max(0.0001,radius);
    float tooth=0.5+0.5*cos(17.6*q.y+0.14*sin(q.y*8.0));
    vec2 slit=q/vec2(aperture+0.064*tooth,0.754);
    float pupil=dot2(slit);
    // First-order distance from the implicit margin in iris coordinates.
    vec2 grad=slit/vec2(aperture+0.064*tooth,0.754);
    float dist=(pupil-1.0)/max(0.001,2.0*length(grad));
    // Fibres stretch from the contracting margin to the limbus.
    float f=clamp(dist/max(0.08,1.0-radius+dist),0.0,1.0);
    vec2 tissue=q+dir*(0.25*(OPEN-aperture)*(1.0-smoothstep(0.0,0.92,radius))*abs(dir.x));
    vec2 warp=vec2(fbm(tissue*7.0,4),fbm(tissue*9.0+17.0,3));
    vec2 strand=dir+warp*0.068+0.035*f*dir.yx;
    float fibers=fbm(strand*44.0,3);
    float band=fbm(strand*8.0+radius*2.0,4);
    float grain=fbm(tissue*42.0,3);
    float lace=abs(gradientNoise(tissue*11.0+warp+dir*4.0));
    float pigment=smoothstep(-0.46,0.53,0.52*fibers+grain*0.53+band+warp.x*0.48);
    vec3 iris=mix(vec3(0.037,0.009,0.003),vec3(1.27,0.67,0.18),pigment*pigment);
    iris*=1.0-0.85*bell(lace*11.0)*smoothstep(-0.23,0.25,warp.y);
    iris*=mix(vec3(1.6,0.83,0.37),vec3(0.75,1.12,1.42),smoothstep(0.1,0.78,f+0.36*warp.x));
    iris+=vec3(0.69,0.36,0.115)*bell((dist-0.031+0.016*grain)*81.0);
    iris*=smoothstep(0.0,0.024,dist+0.008*grain);
    float depth=LIMBUS-r;
    float shadow=smoothstep(0.022,0.21+0.14*u.y,depth+0.021*warp.y);
    vec3 c=iris*(0.13+sun*1.37)*(1.0-0.61*u.y+0.28*u.x)*shadow;
    c+=vec3(0.003,0.005,0.006);
    vec3 n=normalize(vec3(u+0.08*gaze,sqrt(max(0.001,1.0-rr))));
    vec3 ref=reflect(vec3(0,0,-1),n);
    c+=canopy(ref,t,sun)*(0.52+10.0*pow(1.0-n.z,5.0));
    c+=vec3(0.22,0.43,0.5)*bell((depth-0.009)*195.0)*max(0.0,-u.y+0.29*warp.x);
#if DEBUG_MODE == 5
    return vec3(step(pupil,1.0),rr,0);
#endif
    return c*smoothstep(-0.004,0.008,depth);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 color=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 xy=fragCoord+(vec2(i,j)+0.5)/float(AA)-0.5;
        vec2 p=(2.0*xy-iResolution.xy)/iResolution.y;
        p=rot2(-0.24)*(p-vec2(-0.19,0.03))*0.90;
        // Finite aperture over the curved temple. Keep the limbus in focus.
        float blur=0.013*smoothstep(0.79,1.63,length(p));
        float k=float(i*AA+j)+0.5;
        float phi=k*2.4+6.2831853*hash12(floor(fragCoord));
        p+=blur*sqrt(k/float(AA*AA))*vec2(cos(phi),sin(phi));
        vec3 c=shot(p,6.2831853*fract(iTime/3.0));
        color+=tonemapAgX(c*1.42*exp(-0.48*dot2(p)));
    }
    fragColor=vec4(linearToSrgb(color/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
