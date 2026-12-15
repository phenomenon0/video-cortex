#version 300 es
// float projectedErrorPx(float worldError, float depth, float focal, float imageHeight) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/camera/fn-175-projectedErrorPx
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
// Rain court | Indian peafowl train, a side light through leaves
// @render time=1.35
#define DEBUG_MODE 0 // 5 barbule resolution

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

// ---- shader-skills library: camera ----
// Project a world-space transverse error into pixels at positive camera-space depth, with vertical FOV focal length.
float projectedErrorPx(float worldError, float depth, float focal, float imageHeight) {
    return max(worldError, 0.0) * max(focal, 0.0) * max(imageHeight, 0.0) / (2.0 * max(depth, 1e-5));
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
const float lens=2.4;
const float pitch=0.016;
float bell(float x){return exp(-x*x);}
vec3 garden(vec2 p,float t){
    vec2 q=p+vec2(0.038*cos(t),0.015*sin(t));
    float v=fbm(q*1.54,3);
    vec3 c=mix(vec3(0.002,0.005,0.009),vec3(.074,.145,.106),v*v);
    for(int i=0;i<63;i++){
        vec2 h=hash22(vec2(i,74));
        float d=length(q-h*vec2(4,2.6)+vec2(2,1.3));
        float radius=.04+.14*hash12(h*99.);
        float glint=bell((h.x-.87)*6.)+.23*bell((h.y-.97)*10.);
        c+=vec3(1.0,.74,.38)*glint*h.y*h.y*.28*(1.0-smoothstep(radius*.6,radius*1.34,d))*.64;
    }
    // Broad out-of-focus vanes behind the specimen
    for(int j=0;j<3;j++){
        float s=float(j);
        float y=q.y+.34*s-.24*q.x+.34*q.x*q.x-.18;
        float b=.5+.5*cos(42.*y+2.*sin(8.*y+s));
        c=mix(c,vec3(.007,.016,.014)+vec3(.034,.063,.026)*b,.41*bell(3.*y));
    }
    return c;
}
vec3 eyespot(vec2 p,float hue,float speck){
    float notch=bell(p.x*11.)*(1.-smoothstep(-.28,-.08,p.y));
    float iris=length(vec2(p.x*(1.0-.35*p.y),p.y+.073))+.14*notch;
    float r=length(vec2(p.x*(1.0-.27*p.y),p.y*.891));
    vec3 black=vec3(.0016,.001,.009)+vec3(.006,.004,.065)*smoothstep(.11,.268,iris);
    vec3 blue=mix(vec3(.008,.037,.42),vec3(.001,.4,.64),smoothstep(.225,.36,iris+.04*hue));
    vec3 col=mix(black,blue,smoothstep(.228,.246,iris));
    col=mix(col,vec3(.008,.49,.29),smoothstep(.345,.413,iris+.04*hue));
    col*=1.-.86*bell((r-.438)*58.);
    col=mix(col,vec3(.38,.105,.021),smoothstep(.431,.455,r));
    col=mix(col,vec3(.89,.51,.094),smoothstep(.45,.541,r+.025*hue));
    col=mix(col,vec3(.095,.033,.009),smoothstep(.535,.553,r));
    col=mix(col,mix(vec3(.28,.37,.025),vec3(.016,.25,.105),hue),smoothstep(.556,.585,r));
    col=mix(col,mix(vec3(.18,.095,.018),vec3(.012,.211,.105),speck),smoothstep(.625,.82,r));
    return col;
}
vec3 plume(vec2 p,float z,float t,vec3 bg){
    float px=1.0/projectedErrorPx(1.0,z,lens,iResolution.y);
    p.x+=.075*p.y*p.y+.028*sin(p.y*3.+t);
    float x=abs(p.x), side=sign(p.x);
    float join=smoothstep(.0,.12,x);
    float r=length(p*vec2(1.,.89));
    float freeEdge=smoothstep(.565,.96,r);
    float bend=.32*x+.58*x*x;
    float root=p.y-bend;
    // The rachis disappears inside the pennaceous vane
    root+=.27*x*smoothstep(-.46,.21,p.y);
    root+=.022*sin(root*10.+x*3.+side)*x+.036*freeEdge*sin(root*7.+side+sin(t+4.*x))*x;
    root+=.009*(valueNoise(p*8.)-.5);
    float row=root/pitch;
    float grad=length(vec2(1.,.32+1.16*x));
    float footprint=px*grad/pitch;
    float detail=smoothstep(.78,1.45,projectedErrorPx(.0055,z,lens,iResolution.y));
    float outer=smoothstep(.52,.79,r);
    vec3 col=bg;
    for(int i=-1;i<=1;i++){
        float id=floor(row)+float(i);
        vec2 seed=vec2(id,side*41.);
        vec2 rnd=hash22(seed);
        float phase=rnd.y*24.;
        rnd=mix(hash22(vec2(id,0.)),rnd,join);
        float u=row-id-.5+(rnd.x-.5)*(.24+.97*outer);
        u+=outer*.29*sin(10.*x+phase+.55*sin(t+4.*x));
        float dist=abs(u);
        if(dist>1.52)continue;
        float len=.89-.19*id*pitch+.18*sin(id*.17+side)+.33*(rnd.y-.55);
        len*=sqrt(max(0.,1.-smoothstep(-.02,.99,id*pitch)));
        float fade=1.-smoothstep(len-.14,len,x);
        float flank=mix(.57,.102+.075*rnd.y,outer)*fade;
        // An out-of-focus filament retains its integrated width.
        float blur=smoothstep(.73,1.74,r);
        float aa=.54*footprint+blur*.48;
        float cover=clamp((flank+aa-dist)/(2.*aa),0.,1.)-clamp((-flank+aa-dist)/(2.*aa),0.,1.);
        cover*=1.-smoothstep(1.0,1.5,abs(row-id-.5));
        if(cover<=0.)continue;
        // Alternating hooks meet the next barb. Filter the corrugation
        // according to the transverse error of replacing it with a sheet.
        float along=x+.16*x*x;
        float grain=valueNoise(vec2(along*27.,id*5.));
        float shaft=valueNoise(vec2(along*6.,id*2.));
        float hook=6.2831853*(x/.012-.76*dist+.4*grain+rnd.x);
        float tooth=cos(hook)*detail;
        float wave=sin(6.*p.x-3.*p.y+1.07*sin(t)+.53*sin(7.*p.y+side*join));
        float normal=wave+.68*(shaft-.5)+.45*(rnd.y-.5)+.22*(grain-.5);
        float tint=clamp(.53+.42*normal+.32*(rnd.x-.5),0.,1.);
        vec2 sampleP=vec2(p.x,p.y-u*pitch*.58)+(.011*rnd+.009*grain-.010);
        vec3 pigment=eyespot(sampleP,tint,shaft);
        float key=bell(1.85*(normal-.27));
        float sparkle=bell(5.3*(normal+.32+.11*tooth));
        float relief=.32+.68*smoothstep(.0,.23,dist)+.58*bell((u-.055)*14.);
        relief=mix(relief,.92,outer*.84);
        float intensity=(.19+key*1.82+sparkle*.84)*(.45+1.1*grain)*(.54+.81*rnd.y);
        vec3 light=pigment*intensity*relief*(1.+.39*tooth);
        light+=vec3(.87,.88,.6)*(.018+.19*outer)*bell((u-.03)*13.)*key;
        light+=vec3(.74,.52,.26)*outer*pow(max(0.,-normal*.74),4.)*.21;
        // The raised rib occludes a narrow strip of the barb underneath.
        float shadow=bell((u-.20)*3.3)*outer*fade/(1.+4.*aa);
        col=mix(col*(1.-.63*shadow),light,cover);
    }
    float rad=.007+.015*smoothstep(.36,1.9,-p.y);
    float shaftMask=1.-smoothstep(-.68,-.37,p.y);
    float h=p.x/rad;
    col*=1.-.86*shaftMask*bell((h-.69)*.65);
    vec3 stem=mix(vec3(.086,.037,.012),vec3(.91,.59,.21),bell(1.54*(h+.38)));
    stem+=vec3(.94,.74,.36)*bell((h+.45)*7.);
    stem*=.78+.22*valueNoise(vec2(h*8.,p.y*22.));
    col=mix(col,stem,shaftMask*(1.-smoothstep(rad-px,rad+px,x)));
#if DEBUG_MODE == 5
    col=mix(vec3(.03,.09,.38),vec3(1.,.27,.035),detail)*(.2+col);
#endif
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    float z=3.1+.39*cos(t);
    float a=1.015+.042*sin(t);
    vec3 sum=vec3(0);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=garden(uv,t);
    for(int k=0;k<9;k++){
        vec2 jitter=vec2(mod(float(k),3.),floor(float(k)/3.))-1.;
        vec2 p=(uv+.67*jitter/iResolution.y-vec2(.31,.061))*z/lens;
        p=mat2(cos(a),sin(a),-sin(a),cos(a))*p;
        float defocus=smoothstep(.74,1.83,length(p));
        p+=jitter*defocus*.007;
        vec3 c=plume(p,z,t,bg);
        sum+=tonemapAgX(c*1.17*(max(.25,1.-.15*dot(uv,uv))));
    }
    fragColor=vec4(linearToSrgb(sum/9.)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
