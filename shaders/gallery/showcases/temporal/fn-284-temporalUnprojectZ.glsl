#version 300 es
// vec3 temporalUnprojectZ(vec2 texUv, float forwardDepth, vec3 ro, mat3 cam, float focal, float aspect) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-284-temporalUnprojectZ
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
// Monsoon | macro study of a peacock train
// @render time=1.2
#define AA 3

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
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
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

// ---- shader-skills library: temporal ----
// Reconstruct a world-space point from normalized texture UV [0,1]^2 and positive forward depth z. Exact inverse of temporalProjectUV for points with forwardDepth > 0.
vec3 temporalUnprojectZ(vec2 texUv, float forwardDepth, vec3 ro, mat3 cam, float focal, float aspect) {
    vec2 screenUv = (texUv * 2.0 - 1.0) * vec2(aspect, 1.0);
    return ro + (forwardDepth / max(focal, 1e-5)) * (cam * vec3(screenUv, focal));
}

// ---- shader ----
const float lens=4.4;
float phase;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bell(float x){return exp(-x*x);}
vec3 garden(vec3 d){
    vec2 q=d.xy-vec2(0.,.38)+vec2(.018*sin(phase),0.);
    float haze=valueNoise(q*4.)+.3*valueNoise(q*12.);
    vec3 col=mix(vec3(.002,.009,.017),vec3(.012,.029,.038),haze*haze);
    for(int i=0;i<26;i++){
        vec2 v=hash22(vec2(float(i),5.));
        float r=.012+.045*v.y;
        float dist=length(q-(v-.5)*vec2(1.,.63));
        col+=vec3(.23,.19,.09)*pow(v.x,2.)*(1.-smoothstep(.5*r,1.35*r,dist));
    }
    return col;
}
vec3 plumage(vec2 p,vec3 view,float shade){
    // Distance contours around a moving focus bend each barb around the eye.
    vec2 q=turn(-.39)*p;
    float x=q.x,y=q.y-.073*x*x-.019*sin(5.*x);
    float side=smoothstep(-.14,.14,y)*2.-1., s=sqrt(y*y+.002);
    float sweep=.029*sin(phase+x*3.)*smoothstep(.32,.9,s);
    vec2 e=vec2(x-.11,y+sweep);
    float rho=length(e*vec2(.85,1.));
    float w=fbm(q*5.,4);
    float R=rho+.019*w+.025*y+.02*sin(x*7.)*s;
    float flow=length(vec2((x+.46)*.69,sqrt(s*s+.002)+.038+sweep*side))-.36*x;
    flow+=.006*w+.019*sin(6.*x+side)*s+.009*sin(10.*s);
    float b=flow*77.+.06*side;
    float id=floor(b), f=fract(b)-.5;
    vec2 h=hash22(vec2(id,step(0.,y)*(1.-step(-.45,x))));
    float outer=smoothstep(.57,.91,R);
    float margin=.84-.17*min(x,0.)+.19*(h.x-.5)+.068*sin(id*1.79);
    float edge=length(vec2(max(0.,x-.05)*.76,y+sweep));
    float coverage=1.-smoothstep(margin-.026,margin,edge);
    float lod=smoothstep(.28,1.05,148./iResolution.y);
    float gap=smoothstep(.28,.5,abs(f))*(.36+.62*outer);
    coverage*=1.-mix(gap,.11+.15*outer,lod)*smoothstep(.12,.43,R);
    float a=dot(view,vec3(.9,.32,.0))+.09*sin(flow*29.)+.07*h.x;
    float ir=.5+.5*sin(11.*a+3.*x+2.*w);
    float r=R+.017*(h.y-.5);
    vec3 dye=mix(vec3(.083,.16,.012),vec3(.007,.24,.135),ir);
    dye=mix(dye,mix(vec3(.36,.096,.018),vec3(.64,.36,.048),ir),1.-smoothstep(.64,.72,r));
    dye=mix(dye,vec3(.024,.038,.016),1.-smoothstep(.595,.628,r));
    dye=mix(dye,mix(vec3(.004,.29,.12),vec3(.006,.51,.56),ir),1.-smoothstep(.55,.59,r));
    dye=mix(dye,mix(vec3(.013,.029,.33),vec3(.003,.18,.56),ir),1.-smoothstep(.37,.44,r));
    float heart=length(e-vec2(.063,0.))+.16*bell(y*13.)*smoothstep(.0,.23,-e.x)+.012*w;
    dye=mix(dye,vec3(.0008,.001,.009),1.-smoothstep(.252,.285,heart));
    // Oblique rows of barbules, each picking up a different strip of skylight.
    float glint=valueNoise(vec2(id*8.,x*69.+y*51.*side+f*1.6));
    float split=smoothstep(-.48,.28,x);
    float ribs=cos(18.85*f+1.1*glint);
    float filament=.32+.14*cos(6.28*f)+.43*h.y+.56*glint
                  +.16*ribs*split*(1.-lod);
    filament*=.66+.54*valueNoise(vec2(id*2.+f*3.,x*7.+side*y*11.));
    float shine=bell((a+.14*f+.21*sin(4.*x+3.*y)-.13)*7.);
    float key=.13+1.36*bell((x*.57+y+.15*sin(phase)-.03)*2.5);
    vec3 col=dye*filament*(.22+1.75*shine+.28*h.x)*key;
    col+=vec3(.18,.34,.32)*pow(glint,6.)*shine*key*.38*smoothstep(.18,.36,R);
    float shaft=1.-smoothstep(-.82,-.32,x);
    float v=y/(.008+.025*shaft);
    col=mix(col,vec3(.38,.18,.052)*(.15+bell((v-.25)*2.7)+.24*w+.13*valueNoise(vec2(x*12.,v*8.))),shaft*(1.-smoothstep(.78,1.,abs(v))));
    coverage=max(coverage,shaft*(1.-smoothstep(.78,1.,abs(v))));
    return mix(garden(-view)*.5,col*shade,coverage);
}
vec3 shot(vec2 uv,float aspect){
    vec3 ro=vec3(.65*sin(phase),-1.7+.18*cos(phase),4.22);
    mat3 cam=cameraMatrix(ro,vec3(0.),.035*sin(phase+.7));
    vec3 ray=cam*vec3((2.*uv-1.)*vec2(aspect,1.),lens);
    vec3 rd=normalize(ray);
    float depth=-ro.z*lens/ray.z;
    vec3 base=temporalUnprojectZ(uv,depth,ro,cam,lens,aspect);
    // Intersect spherical caps relative to the reconstructed substrate.
    float shade=1., planeDepth=depth;
    vec4 hit=vec4(0.);
    vec3 light=normalize(vec3(-.6,.85,1.));
    for(int i=0;i<18;i++){
        vec2 h=hash22(vec2(float(i),12.));
        vec2 xy=(h-.5)*vec2(2.2,1.25);
        float rad=.012+.042*h.x*h.x;
        if(i==0){xy=vec2(-.32,-.22);rad=.227;}
        if(i==1){xy=vec2(.53,.39);rad=.093;}
        if(i==2){xy=vec2(-.83,.13);rad=.067;}
        if(i>2 && (length(xy-vec2(-.32,-.22))<.30 || length(xy-vec2(.53,.39))<.17 ||
            length(xy-vec2(-.83,.13))<.15 || abs((turn(-.39)*xy).y)>.61 || xy.x>.72))continue;
        vec3 c=vec3(xy,.19*rad);
        vec3 delta=base-c;
        float a=dot(delta,rd);
        float disc=rad*rad-dot(delta,delta)+a*a;
        float dz=(a+sqrt(max(0.,disc)))*dot(rd,cam[2]);
        if(disc>0. && dz>0. && planeDepth-dz<depth){
            depth=planeDepth-dz; hit=vec4(c,rad);
        }
        vec2 u=delta.xy/rad;
        shade*=1.-.92*bell(length(u+light.xy*.63)*.92);
        shade*=1.-.83*bell((length(u)-1.)*7.);
        shade+=1.85*bell(length(u+light.xy*.86)*3.);
    }
    if(hit.w==0.)return plumage(base.xy,-rd,shade);
    // Resolve the nearest depth before evaluating the water normal.
    vec3 p=temporalUnprojectZ(uv,depth,ro,cam,lens,aspect);
    vec3 n=normalize(p-hit.xyz);
    vec3 t=refract(rd,n,.751);
    vec3 ref=reflect(rd,n);
    vec3 through=plumage(p.xy-t.xy*p.z/t.z,-t,.83);
    float fres=.021+.979*pow(clamp(1.+dot(rd,n),0.,1.),5.);
    float rim=length(p.xy-hit.xy)/hit.w;
    through*=.19+1.29*(1.-smoothstep(.43,1.,rim));
    through+=vec3(.32,.73,.49)*bell((length((p.xy-hit.xy)/hit.w+light.xy*.65)-.19)*11.)*smoothstep(.38,.78,rim);
    vec3 sky=vec3(.34,.55,.74)*smoothstep(.0,.18,ref.y+.36)*1.7*smoothstep(-.3,.5,ref.z)
       +vec3(4.,6.,7.)*bell((ref.y-.62+.18*ref.x)*11.)*smoothstep(-.25,.25,ref.z)
       +garden(ref)*2.+vec3(420.,378.,305.)*bell(length(ref-light)*10.);
    return mix(through,sky,fres)+vec3(.52,.9,1.)*bell((rim-.97)*42.)*.018+vec3(1.,.9,.7)*bell(length(ref-light)*36.)*5.;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*mod(iTime,3.)/3.;
    vec3 sum=vec3(0.);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv=(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)/iResolution.xy;
        sum+=tonemapAgX(shot(uv,iResolution.x/iResolution.y)*1.13);
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
