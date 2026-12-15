#version 300 es
// float sdEllipse(vec2 p, vec2 r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-115-sdEllipse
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
// Argus | A train feather turning in a draught
// @render time=0.35
#define AA 4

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

// ---- shader-skills library: sdf2d ----
// Ellipse with semi-axes r. A fast approximation: exact zero set, a bound outside up to about 2:1 aspect, gradient above 1 inside and for flatter ellipses. Fine for fills and strokes; avoid for exact offsets.
float sdEllipse(vec2 p, vec2 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, r.y);
    return k0 * (k0 - 1.0) / k1;
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
const float SWAY = 0.075;
float veil(float d,float w){return 1.0-smoothstep(-w,w,d);}
float bell(float d){return exp(-d*d);}

// Out-of-focus canopy and a second plane of distant filaments.
vec3 canopy(vec2 p){
    float n=fbm(p*2.2,4);
    vec3 c=mix(vec3(.001,.003,.006),vec3(.044,.114,.082),smoothstep(-.4,.65,n-.27*p.y-.08*p.x));
    for(int i=0;i<32;i++){
        vec3 h=hash32(vec2(float(i),32.0));
        vec2 q=p-(h.xy-.5)*vec2(4.0,2.4);
        c+=mix(vec3(.05,.18,.14),vec3(.46,.30,.095),h.z)*h.z*h.z*veil(length(q)-.06-.13*h.z,.045+.06*h.x);
    }
    return c*.31;
}

// Pigment boundaries in growth coordinates. The notch opens toward the quill.
vec3 pigment(vec2 p,float tilt,float drift){
    p.x*=1.0+.22*p.y;
    p.y+=drift;
    float a=sdEllipse(p-vec2(0,.018),vec2(.61,.78));
    float b=sdEllipse(p,vec2(.54,.68));
    float c=sdEllipse(p+vec2(0,.066),vec2(.418,.464));
    float d=sdEllipse(p+vec2(0,.078),vec2(.333,.341));
    p.y-=.155*bell((p.x+.01)*12.0)*veil(p.y+.076,.12);
    float e=sdEllipse(p+vec2(0,.065),vec2(.263,.237));
    vec3 green=mix(vec3(.016,.235,.123),vec3(.29,.31,.048),tilt);
    vec3 col=green*(.42+.58*bell(a*4.0));
    col=mix(col,mix(vec3(.009,.49,.39),vec3(.29,.59,.087),tilt),veil(a,.047));
    col*=1.0-.79*bell((b-.022)*51.0);
    col=mix(col,mix(vec3(.32,.082,.027),vec3(.96,.58,.135),tilt),veil(b,.022));
    col*=1.0-.85*bell((c-.019)*42.0);
    col=mix(col,mix(vec3(.005,.205,.38),vec3(.013,.89,.74),tilt),veil(c,.028));
    col=mix(col,mix(vec3(.029,.018,.27),vec3(.006,.21,.74),tilt),veil(d,.046));
    return mix(col,vec3(.001,.001,.006)+vec3(.005,.002,.021)*tilt,veil(e,.022));
}

vec3 train(vec2 uv,float t,vec3 bg){
    float angle=.94+SWAY*sin(t);
    float co=cos(angle),si=sin(angle);
    vec2 p=mat2(co,si,-si,co)*(uv-vec2(.055+.057*sin(t),.035+.054*cos(t)));
    p.x+=.063*p.y*p.y+.023*sin(4.0*p.y-t)*smoothstep(-.8,.97,p.y);
    float x=abs(p.x), y=p.y;
    float side=sign(p.x);
    float fringe=smoothstep(.54,1.08,length(p*vec2(1.23,1.0)));
    float wind=sin(t-3.1*y-1.3*x+side);
    // Level curves peel away from the rachis and curl up around the ocellus.
    x+=fringe*.019*wind;
    float u=x+.69*y;
    float root=.65*x+.66*length(vec2(x,y+.19))-.674*y+.084*x*x;
    root+=.011*sin(6.0*u+3.0*root)+fringe*.069*fbm(vec2(u*1.95,root*3.6),3);
    float row=root*49.0;
    row+=.68*valueNoise(vec2(row*.23,u*4.0))+.23*valueNoise(vec2(row*.76,u*13.0));
    float id=floor(row);
    vec3 rnd=hash32(vec2(id,side+5.0));
    float f=fract(row)-.5;
    // Neighboring loose barbs separate and gather along their length.
    f+=fringe*.23*sin(5.0*u+6.28*rnd.y+wind*.42);
    float s=u*109.0+id*3.4;
    float twist=valueNoise(vec2(id,s*.042));
    float barbule=valueNoise(vec2(id,s-abs(f)*1.81));
    float taper=veil(y-1.055+.12*x+.46*(rnd.z-.5)+1.07*max(0.0,root-.91),.11);
    float width=mix(.505,.026+.133*rnd.x*rnd.x,fringe)*taper;
    // Integrate narrow fringe edges over the subpixel footprint.
    float footprint=clamp(114.0/(float(AA)*iResolution.y),.028,.29);
    float ribbon=(veil(f-width,footprint)-veil(f+width,footprint))*smoothstep(.0,.12,taper);
    float ridge=bell((f+.034)*10.0);
    float glint=bell((f-.09+.12*twist)*23.0);
    float lens=.49+.29*cos(5.0*p.x+2.1*y+1.6*cos(t))+.19*sin(6.2*y-2.6*p.x+sin(t));
    float tilt=clamp(lens+.45*(rnd.x-.5)+.46*(twist-.5),0.0,1.0);
    float drift=.048*(rnd.y-.5)+.032*(twist-.5)+.018*(barbule-.5);
    vec3 color=pigment(p,tilt,drift);
    float flash=bell((tilt-.81)*5.0);
    color*=(.28+1.48*flash+.35*tilt)*(.43+.84*rnd.z)*(.33+1.20*barbule);
    color*=.35+.65*veil(abs(f)-.38,.135);
    color=mix(color,color*.28+vec3(.013,.009,.004),ridge);
    float velvet=smoothstep(.16,.36,length(p+vec2(0,.063)));
    color+=vec3(1,.9,.65)*glint*(.011+1.72*flash*rnd.y*rnd.y)*(.058+.942*velvet);
    color+=vec3(.41,.51,.33)*fringe*ridge*(.09+.64*twist)*(.22+flash);
    color*=1.0+veil(abs(f)-.43,.04)*.27*cos(4.3*s-abs(f)*9.0)*velvet;
    vec3 under=mix(color*.15,bg,fringe);
    vec3 result=mix(under,color,ribbon);
    float radius=max(.0001,-.026*(y+.21));
    float q=p.x/radius;
    float cover=veil(y+.32,.118);
    result*=1.0-.76*cover*bell((q-.94)*.86);
    vec3 quill=mix(vec3(.036,.013,.005),vec3(.77,.49,.21),bell((q+.27)*1.31));
    quill+=vec3(.64,.56,.34)*bell((q+.36)*6.0);
    quill*=.54+.52*valueNoise(vec2(q*8.0,y*11.0))+.12*valueNoise(vec2(q*12.0,y*89.0));
    return mix(result,quill,cover*veil(x-radius,.0016));
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.0);
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=canopy(uv);
    vec3 sum=vec3(0);
    for(int i=0;i<AA;i++) for(int j=0;j<AA;j++){
        vec2 offset=(2.0*(vec2(i,j)+.5)/float(AA)-1.0)/iResolution.y;
        vec3 lit=train(uv+offset,t,bg);
        sum+=lit/(1.0+.46*lit);
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA)*exp(-.23*dot(uv,uv))),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
