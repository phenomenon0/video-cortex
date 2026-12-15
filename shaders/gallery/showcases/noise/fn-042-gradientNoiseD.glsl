#version 300 es
// vec4 gradientNoiseD(vec3 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-042-gradientNoiseD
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
// Sepia • light through the shallows
// @render time=0.18
#define DEBUG_MODE 0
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

// ---- shader ----
const float relief=1.0;
const float exposure=1.18;
float grain(vec2 p){return gradientNoise(vec3(p,3.71));}
float bell(float x){return exp(-x*x);}

// Pigment sacs with variable expansion, a dark core and a pale collar.
vec3 sacs(vec2 p,float expansion){
    vec2 id=floor(p);
    vec3 best=vec3(2.,0.,0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 cell=id+vec2(i,j);
        vec2 h=hash22(cell);
        vec2 v=p-cell-.12-.76*h;
        float d=length(v)/(.56+.48*h.y);
        if(d<best.x)best=vec3(d,h);
    }
    float radius=.09+.32*expansion;
    return vec3(1.-smoothstep(radius-.07,radius+.07,best.x),
                bell((best.x-radius)*9.),best.y);
}

// Displacement is evaluated on a curved chart. Pull back the full XYZ
// gradient to the two surface tangents before adding the orbital folds.
vec3 mantle(vec2 q,float d,vec2 dr,vec4 broad,float t,float light){
    vec3 p=vec3(q,.7*d+.012*sin(t+q.x*3.));
    vec4 m=gradientNoiseD(p*17.);
    vec4 f=gradientNoiseD(p*63.);
    vec4 g=gradientNoiseD(p*156.);
    vec3 G=.36*m.yzw+.16*f.yzw+.085*g.yzw;
    vec2 slope=G.xy+G.z*(.7*dr+vec2(.036*cos(t+q.x*3.),0.));
    float fold=d+.024*m.x;
    float ridge=2.65*bell((d-.026)*27.)-1.65*bell((d-.129)*15.);
    ridge+=.56*sin(48.*fold+1.3)*exp(-max(0.,d)*3.2);
    slope=relief*(slope+.34*broad.yz)+dr*ridge-q*vec2(.48,.66);
    vec3 n=normalize(vec3(-slope,1.));
    if(DEBUG_MODE==2)return n*.5+.5;
    float band=.5+.5*cos(14.*q.x+6.*q.y+4.*broad.x+1.2*m.x);
    float expand=smoothstep(-.55,.47,broad.x+.27*m.x+.24*sin(t-3.*q.x)+.25*band);
    vec3 sac=sacs(q*37.+broad.x*1.8,expand);
    vec3 freckles=sacs(q*81.+m.x,.48);
    vec3 base=mix(vec3(.63,.37,.19),vec3(.18,.041,.019),expand);
    base=mix(base,vec3(.024,.012,.015),.77*sac.x);
    base+=vec3(.32,.12,.024)*sac.y*sac.z;
    base*=1.+.47*f.x+.28*g.x-.48*freckles.x;
    float pearl=smoothstep(.06,.4,m.x+.32*f.x-.31*band+.21*broad.x);
    base=mix(base,vec3(.32,.95,.88),pearl*(.52+.48*freckles.z));
    vec3 L=normalize(vec3(-.61,.86,.33));
    vec3 H=normalize(L+vec3(0,0,1));
    float key=max(0.,.24+.76*dot(n,L));
    float rim=max(0.,dot(n,normalize(vec3(.85,.38,.1))));
    float wet=pow(max(0.,dot(n,H)),64.);
    float ao=.06+.94*smoothstep(-.01,.062,d);
    ao*=1.-.56*bell((fold-.206)*19.);
    vec3 c=base*(vec3(.065,.11,.16)+key*light*vec3(1.,.77,.54));
    c+=vec3(.21,.71,1.21)*rim*(base+.28*rim*rim);
    c+=vec3(.62,.87,1.)*light*(.77*wet+1.8*wet*wet*wet);
    return c*ao;
}

vec3 lens(vec2 q,float d,float t,float light){
    vec2 u=q-vec2(.031*sin(t),.018*cos(t));
    float r=length(u*vec2(1.,1.39));
    u*=.94+.13*r*r;
    float x=u.x/.72;
    float bend=.21*cos(5.72*x)-.065+.075*x*x;
    float wave=grain(u*10.);
    float dilation=.5-.5*sin(t-.53);
    float y=u.y-bend*(.69-.25*dilation);
    float aperture=.052+.082*dilation+.15*x*x;
    float k=length(vec2(x,y/aperture))-.99+.038*wave+.011*grain(u*64.);
    float edge=k*aperture;
    // Fibrous fan anchored along the pupillary margin
    vec2 fan=vec2(u.x/(.65+.55*r),u.y);
    fan.x+=.036*wave+.009*grain(u*33.);
    float fibers=grain(fan*vec2(42.,9.))+.62*grain(fan*vec2(122.,25.));
    float dust=grain(u*124.)+.56*grain(u*237.);
    float curl=grain(u*19.)+.46*grain(u*43.);
    float fleck=smoothstep(.12,.48,curl+.35*fibers+.53*dust);
    vec3 c=mix(vec3(.092,.038,.016),vec3(1.08,.59,.16),
               smoothstep(-.55,.41,fibers+.35*wave+.32*dust));
    c=mix(c,vec3(.55,.77,.55),fleck*.71);
    c*=.71+.21*sin(46.*r+3.*curl+fibers)+.16*wave;
    c*=.24+.76*smoothstep(.003,.06,edge+.019*curl);
    c+=vec3(1.2,.73,.25)*bell((edge-.012-.006*curl)*192.)*(.62+fibers);
    c*=vec3(1.34,1.17,.91)*light*(.24+.76*smoothstep(-.13,.24,-q.y+.24*q.x));
    c=mix(vec3(.0013,.003,.0036),max(c,vec3(0.)),smoothstep(-.002,.002,edge));
    c*=smoothstep(-.01,.16,-d-.07*q.y);

    // Curved cornea reflecting a rippled canopy of light
    vec3 n=normalize(vec3(q*vec2(.97,1.28),sqrt(max(.04,1.-r*r))));
    vec3 R=reflect(vec3(0,0,-1),n);
    vec2 sky=R.xy+vec2(.042*cos(t),.044*sin(t));
    float rip=grain(sky*vec2(6.,19.)+vec2(sin(t),cos(t))*.44);
    rip+=.46*grain(sky*vec2(23.,64.));
    float line=sky.y+.1*sky.x+.14*rip;
    float window=smoothstep(.26,.44,line)*smoothstep(-.1,.29,R.z);
    float glint=bell((sky.x+.42)*3.)*bell((line-.66)*6.);
    glint*=smoothstep(.01,.33,R.z);
    vec3 water=vec3(.17,.54,.73)*(.024+.48*window)*(.74+rip);
    water+=vec3(.68,.92,1.)*glint*(.53+9.*smoothstep(.08,.36,rip));
    c+=water*light*smoothstep(0.,.09,-d);
    c+=vec3(.21,.55,.56)*bell((d+.023)*125.)*max(0.,-q.y+.16*wave);
    return max(c,vec3(0.));
}

vec3 portrait(vec2 p,float t){
    vec2 q=mat2(.984,.178,-.178,.984)*p+vec2(-.18,.01);
    float r=length(q*vec2(1.,1.4));
    vec2 dr=q*vec2(1.,1.96)/max(.001,r);
    vec4 broad=gradientNoiseD(vec3(4.1*q,1.7));
    vec4 crease=gradientNoiseD(vec3(q*28.,3.71));
    float d=r-.935+.07*broad.x+.009*crease.x;
    dr+=.287*broad.yz+.252*crease.yz;
    float light=1.05+.43*sin(t)+.32*cos(4.*q.x-3.*q.y-t+1.7*broad.x);
    light*=.38+.86*bell((q.x-.36*q.y+.28)*1.34);
    vec3 c=vec3(0.);
    if(DEBUG_MODE==2)return d>0.?mantle(q,d,dr,broad,t,light):vec3(.12);
    if(d<.005)c=lens(q,d,t,light);
    if(d>-.005)c=mix(c,mantle(q,d,dr,broad,t,light),smoothstep(-.005,.005,d));
    return c*exp(-.58*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 offset=(vec2(i,j)+.5)/float(AA)-.5;
        vec2 p=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        // Disc of confusion grows along the receding mantle.
        float falloff=length((p-vec2(.18,-.02))*vec2(1.,1.34));
        float blur=0.024*smoothstep(.95,1.89,falloff);
        float idx=float(i*AA+j);
        float theta=2.39996*idx+6.283185*hash12(floor(fragCoord));
        p+=blur*sqrt((idx+.5)/float(AA*AA))*vec2(cos(theta),sin(theta));
        vec3 sampleColor=portrait(p,6.2831853*fract(iTime/3.));
        c+=DEBUG_MODE==2?sampleColor:tonemapAgXPunchy(exposure*sampleColor);
    }
    c/=float(AA*AA);
    fragColor=vec4(DEBUG_MODE==2?c:linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
