#version 300 es
// vec3 temporalToneExpand(vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-294-temporalToneExpand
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: temporal ----
// Compress linear HDR color by max channel (Reinhard-style) before neighborhood variance clamping.
vec3 temporalToneCompress(vec3 c) {
    vec3 safe = max(c, vec3(0.0));
    float m = max(safe.r, max(safe.g, safe.b));
    return safe / (1.0 + m);
}
// Exact inverse of temporalToneCompress for clamped HDR colors.
vec3 temporalToneExpand(vec3 c) {
    vec3 safe = max(c, vec3(0.0));
    float m = max(safe.r, max(safe.g, safe.b));
    return safe / max(1.0 - m, 1e-4);
}

// ---- shader ----
// Last light | a safety match in a cross-draught
// @render time=0.35
const float HEAT = 1.0;
const float HISTORY = 0.45;
const float PERIOD = 6.28318530718;
float bell(float x){return exp(-x*x);}
float sq(float x){return x*x;}
float grain(vec2 p){return fbm(p,4);}

// Optical path through a hollow, tapered reaction sheet.
vec3 fire(vec2 p,float t){
    float h=(p.y+.14)/(1.405+.112*sin(2.*t)+.043*sin(5.*t));
    vec2 flow=vec2(p.x*3.,h*3.)+vec2(cos(t),sin(t));
    float eddy=grain(flow);
    float x=p.x-h*h*(.36+.31*sin(t-4.*h)+.09*cos(3.*t-7.*h));
    x+=.11*h*eddy;
    float r=.414*sqrt(max(.0,1.-sq(max(.0,1.-h*3.6))))*pow(max(.0,1.-h),.85);
    r*=1.+.10*eddy;
    float d=abs(x)-r;
    float wall=.009+.086*smoothstep(.27,.68,h+.19*eddy);
    float outer=max(0.,r*r-x*x);
    float inner=max(0.,sq(max(0.,r-wall))-x*x);
    float path=sqrt(outer+.00025)-sqrt(inner+.00025);
    float fuel=smoothstep(.23,.64,h+.115*eddy+.36*abs(x));
    float tip=1.-smoothstep(.82,1.,h);
    vec3 hot=mix(vec3(4.,.36,.016),vec3(23.,8.,1.04),fuel);
    vec3 base=vec3(.04,.46,3.8)*bell((h-.17)*6.5);
    vec3 edge=vec3(1.74,.29,.014)*bell(d*46.)*fuel;
    return HEAT*tip*(edge+path*7.*(hot*fuel+base))*smoothstep(.0,.15,h);
}

// Crack separation and individual islands of carbonized binder.
vec3 crust(vec2 q){
    vec2 p=q*17.+vec2(1.4*grain(q*10.),grain(q*14.+8.));
    vec2 cell=floor(p);
    float a=8.,b=8.,id=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=cell+vec2(i,j);
        vec2 delta=k+.09+.82*hash22(k)-p;
        float s=dot(delta,delta);
        if(s<a){b=a;a=s;id=hash12(k+76.);}
        else b=min(b,s);
    }
    float gap=sqrt(b)-sqrt(a);
    float grit=grain(q*65.);
    float z=.014*smoothstep(.0,.29,gap)+.009*id+.014*grit+.018*grain(q*18.);
    return vec3(z,gap,id);
}
vec3 timber(vec2 q,vec3 bg,float t,float px){
    float streak=grain(q*vec2(7.,112.));
    float fibre=valueNoise(q*vec2(18.,370.));
    float y=q.y+.009*streak;
    float sd=max(q.x,abs(y)-.112);
    if(sd>px)return bg;
    float face=smoothstep(.030,.041,y);
    float rim=bell((y-.034)*170.)+bell((y+.106)*165.);
    float charred=q.x+.21*streak+.034*fibre;
    float flameLight=1.+.16*cos(t*3.+.7);
    vec3 c=vec3(.52,.204,.051)*(.59+.95*streak+.29*fibre);
    c*=.26+face*.95+rim*.44;
    c=mix(c,vec3(.021,.012,.009)*(.73+.52*streak+face+rim),smoothstep(-.87,-.49,charred));
    c*=.09+.91*smoothstep(.325,.56,-q.x+.02*streak);
    c*=.78+.28*bell((y-.029)*23.)+.13*grain(q*vec2(22.,65.));
    c+=vec3(.036,.065,.103)*bell((y+.109)*250.)*(.64+.52*fibre);
    c+=vec3(.51,.08,.004)*bell((charred+.51)*21.)*(.2+face)*flameLight;
    c+=vec3(.16,.066,.014)*face*bell((q.x+.52)*5.)*flameLight;
    return mix(bg,c,1.-smoothstep(-px,px,sd));
}
vec3 sulphur(vec2 q,vec3 bg,float t,float px){
    vec2 e=q/vec2(.392,.278);
    e.y*=1.-.17*e.x;
    float dist=(length(e)-1.)*.28+.036*grain(q*14.)+.012*grain(q*51.);
    if(dist>px)return bg;
    vec3 relief=crust(q);
    float eps=.0028;
    vec2 slope=(vec2(crust(q+vec2(eps,0.)).x,crust(q+vec2(0.,eps)).x)-relief.x)/eps;
    vec3 N=normalize(vec3(e.x*.76,e.y,sqrt(max(.012,1.-dot(e,e)))));
    vec3 n=normalize(N+vec3(-.42*slope,.0));
    vec3 L=normalize(vec3(.5+.22*sin(t),.88,.26));
    float key=max(.0,dot(n,L))*smoothstep(-.34,.47,dot(N,L));
    float ash=grain(q*7.)+.41*relief.z+.22*grain(q*90.);
    float occlusion=.22+.78*smoothstep(.0,.18,relief.y);
    vec3 c=mix(vec3(.025,.016,.012),vec3(.46,.31,.2),smoothstep(.09,.61,ash));
    c*=occlusion*(.16+2.35*key);
    c+=vec3(.046,.077,.109)*max(.0,dot(n,vec3(-.86,-.46,.18)))*occlusion;
    float fireline=grain(q*5.+17.)+.33*e.y+.11*e.x+.10*sin(3.*t+6.*q.x)+.13*grain(q*47.);
    float glow=smoothstep(-.23,.38,fireline);
    float fissure=exp(-relief.y*13.);
    c+=vec3(1.7,.076,.001)*glow*(.12+.64*glow);
    c+=vec3(10.,1.18,.018)*fissure*glow*glow;
    return mix(bg,c,1.-smoothstep(-px,px,dist));
}
vec3 studio(vec2 p){
    vec3 c=vec3(.008,.036,.061)*(.76+.49*grain(p*1.45))*bell(p.x+1.);
    for(int i=0;i<17;i++){
        vec2 k=hash22(vec2(i,23));
        vec2 a=(k-.5)*vec2(4.5,1.85)+vec2(.0,.59);
        float r=.035+.183*hash12(vec2(i,47));
        float d=length(p-a)-r;
        c+=mix(vec3(.024,.076,.11),vec3(.17,.059,.014),step(.56,k.x))*
           (.14+bell(d*32.)*.058)*(1.-smoothstep(-.093,.093,d));
    }
    return c;
}
vec3 shot(vec2 p,float t,float px){
    vec3 bg=studio(p);
    // Stationary camera. Re-evaluate a sample 1/60 second back,
    // bound it by the current horizontal footprint, then decode once.
    vec3 a=temporalToneCompress(fire(p,t));
    vec3 l=temporalToneCompress(fire(p-vec2(px,0.),t));
    vec3 r=temporalToneCompress(fire(p+vec2(px,0.),t));
    vec3 prev=clamp(temporalToneCompress(fire(p,t-PERIOD/180.)),min(a,min(l,r)),max(a,max(l,r)));
    vec3 flame=temporalToneExpand(mix(a,prev,HISTORY));
    vec2 q=mat2(.935,-.355,.355,.935)*p;
    vec3 c=timber(q,bg+flame,t,px);
    c=sulphur(q,c,t,px);
    vec2 v=p-vec2(.11+.095*sin(t-2.),.658+.068*sin(2.*t));
    c+=HEAT*vec3(.171,.039,.005)*bell(length(v*vec2(1.94,2.6)))*(1.+.17*sin(3.*t));
    c+=HEAT*vec3(.025,.008,.002)*bell(length(v)*1.11);
    // Local scatter from the incandescent rim.
    c+=HEAT*vec3(.088,.016,.001)*bell(length((p-vec2(.08,.20))*vec2(3.4,6.)));
    return tonemapAgXPunchy(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2./iResolution.y;
    vec2 p=(fragCoord-.5*iResolution.xy)*px+vec2(.16,.526);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        col+=.25*shot(p+offset*px,PERIOD*fract(iTime/3.),px);
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
