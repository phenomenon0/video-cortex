#version 300 es
// float gain(float x, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-010-gain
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
// Contrast curve on [0,1] that keeps 0, 0.5 and 1 fixed. k > 1 adds contrast, k < 1 flattens.
float gain(float x, float k) {
    float a = 0.5 * pow(2.0 * ((x < 0.5) ? x : 1.0 - x), k);
    return (x < 0.5) ? a : 1.0 - a;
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
// A break in the canopy • gecko macro
// @render time=1.03
const float REFLEX = 2.35; // positive, 1 = sinusoidal response
const float PIGMENT = 2.1;
const int AA = 2;
float bell(float x){return exp(-x*x);}

// Rounded, tightly packed granules. Exponential weights blend across folds.
vec3 granules(vec2 p){
    vec2 g=floor(p);
    vec3 sum=vec3(0.);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 id=g+vec2(i,j);
        vec2 v=id+.16+.68*hash22(id)-p;
        float k=hash12(id+9.);
        float w=exp(-10.*dot(v,v));
        sum+=vec3(w,w*k,w*w);
    }
    return vec3(log(sum.x)/10.,sum.y/sum.x,sum.z/(sum.x*sum.x));
}
float socket(vec2 p){
    return length(p*vec2(.904,1.076))-.722+.026*fbm(p*4.,4)+.022*p.x;
}
float dermis(vec2 p,out vec3 cell){
    float d=socket(p);
    vec2 q=p+0.066*vec2(fbm(p*3.,3),fbm(p*3.+8.,3));
    vec3 scales=granules(q*vec2(11.,16.));
    float a=atan(p.y,p.x+.000001);
    // Circumferential row of narrow shields hugging the eye.
    float rib=cos(82.*a+3.*fbm(p*8.,3)+12.*d);
    float row=bell((d-.073)*18.);
    cell=mix(scales,vec3(-.19+.17*rib,valueNoise(p*24.),.74+.25*rib),row);
    float bump=cell.x*.019+.008*cell.z+.0016*valueNoise(p*94.)+.0009*valueNoise(p*171.);
    return bump+.085*bell((d-.117)*7.)+.012*bell((d-.024)*80.)
        -.014*bell((d-.157)*39.)+.022*fbm(q*5.,3);
}

// Interpolate from a scalloped slit to the outer iris ellipse.
// Invert this material map so fibres travel with the sphincter.
vec3 stroma(vec2 p,float shut,float d,float sun){
    vec2 axes=mix(vec2(.383,.518),vec2(.038,.482),shut);
    axes.x*=1.+shut*(.29*cos(24.*p.y)+.044*sin(49.*p.y));
    vec2 outer=vec2(.82,.7);
    float lo=0.,hi=1.;
    for(int i=0;i<13;i++){
        float f=(lo+hi)*.5;
        if(length(p/mix(axes,outer,f))>1.) lo=f;
        else hi=f;
    }
    float u=hi;
    vec2 dir=p/mix(axes,outer,u);
    dir=mix(dir,p/max(length(p),.0001),.26);
    float fold=fbm(dir*5.+u*2.,4);
    vec2 v=dir+.064*fold+.009*fbm(p*21.,3);
    float fibres=valueNoise(vec3(v*91.,u*6.));
    float lace=valueNoise(vec3(v*28.,u*4.));
    float grains=valueNoise(p*142.);
    float ring=u+.13*fold+.04*lace;
    float cracks=smoothstep(.52,.76,valueNoise(vec3(v*11.,u*4.))+.19*fold);
    float density=.46*lace+.36*fibres+.29*grains+.21*fold-.32*cracks
                  +.17*bell((ring-.16)*17.)-.19*bell((ring-.32)*21.);
    float pigment=gain(clamp(density,0.,1.),PIGMENT);
    vec3 gold=mix(vec3(.048,.012,.004),vec3(1.06,.419,.073),pigment*pigment);
    gold+=vec3(.35,.32,.19)*pigment*bell((ring-.63)*4.);
    gold*=.56+.62*sun-.47*p.y;
    vec2 ellipse=p/axes;
    float margin=(length(ellipse)-1.)*length(ellipse)/max(.0001,length(ellipse/axes));
    float edge=margin+.004*fbm(p*36.,3);
    float pupil=smoothstep(.0,.008,edge);
    float shade=smoothstep(.0,.12,-d)*(.12+.88*smoothstep(.0,.35,-d-.19*p.y));
    return vec3(.001,.0017,.0024)+gold*shade*pupil*(.24+.76*smoothstep(.0,.052,edge));
}
vec3 portrait(vec2 p,float t){
    float sun=.5-.5*cos(t+.48);
    float shut=gain(.5-.5*cos(t),REFLEX);
    vec2 gaze=vec2(.046*sin(t-.7),.017*cos(t));
    float d=socket(p);
    vec3 light=normalize(vec3(-.62,.76,.46));
    float shaft=smoothstep(-.23,.24,.93*sun-.47-.38*p.x+.13*p.y+.35*fbm(p*2.1+sin(t)*.15,3));
    vec3 c;
    if(d>0.){
        vec3 s,tmp;
        float h=dermis(p,s);
        vec2 dh=vec2(dermis(p+vec2(.003,0),tmp),dermis(p+vec2(0,.003),tmp))-h;
        vec3 n=normalize(vec3(-dh/.003+p*vec2(.42,.78),1.));
        float spots=fbm(p*2.7,5)+.53*(s.y-.5)+.08*sin(9.*p.y+4.*p.x);
        vec3 skin=mix(vec3(.006,.044,.041),vec3(.19,.38,.127),gain(clamp(.45+spots,0.,1.),PIGMENT));
        skin=mix(skin,vec3(.76,.42,.093),smoothstep(.35,.58,spots+.21*bell((d-.08)*12.)));
        float ao=(.23+.77*s.z)*smoothstep(-.005,.053,d)*(.99-.44*bell((d-.16)*34.));
        c=skin*(vec3(.12,.21,.29)+vec3(1.55,1.32,.85)*(.21+.94*shaft)*max(.0,dot(n,light)+.1))*ao;
        float spec=max(0.,dot(n,normalize(light+vec3(0,0,1))));
        c+=vec3(.67,.88,1.)*(.051*pow(spec,9.)+.36*pow(spec,63.))*ao*(.37+shaft);
    }else{
        vec2 q=p-gaze;
        c=stroma(q,shut,d,sun)*(.43+.74*shaft);
        vec2 xy=(p-.24*gaze)*vec2(.971,1.1);
        vec3 normal=vec3(xy,sqrt(max(.001,1.-dot(xy,xy))));
        vec3 ray=reflect(vec3(0,0,-1),normal);
        vec2 env=ray.xy+.1*ray.z;
        float sky=smoothstep(.22,.68,env.y+.55*fbm(env*4.,4));
        float leaves=smoothstep(-.19,.13,fbm(env*8.+.064*sin(t),5)+.12);
        float limb=smoothstep(.013,.042,abs(env.x+.27-.6*env.y+.05*fbm(env*6.,3)));
        float glint=length((ray-light)*vec3(1.,1.6,1.));
        float fres=.043+.76*pow(1.-normal.z,3.);
        c+=fres*sky*limb*leaves*(vec3(0.84,1.58,2.36)+vec3(180.,160.,125.)*bell(glint*14.)*(.18+shaft));
        c+=vec3(.16,.23,.28)*bell(glint*3.)*shaft;
        c*=smoothstep(.0,.039,-d);
        // A thin meniscus catches separate fragments of sky.
        float wet=valueNoise(p*33.)*valueNoise(p*11.);
        c+=vec3(.55,.73,.81)*bell((d+.009+.004*wet)*324.)
            *max(.0,dot(normal,-light))*(.07+2.9*wet*wet);
        c+=vec3(.14,.062,.017)*bell((d+.058)*38.)*max(0.,-p.y)*sun;
    }
    return c*exp(-.38*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.);
    for(int j=0;j<AA;j++) for(int i=0;i<AA;i++){
        vec2 px=fragCoord+(vec2(i,j)+.5)/float(AA)-.5;
        vec2 p=(2.*px-iResolution.xy)/iResolution.y;
        p=mat2(.981,.194,-.194,.981)*(p-vec2(-.14,.034));
        col+=tonemapAgX(1.65*portrait(p,6.2831853*fract(iTime/3.)));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
