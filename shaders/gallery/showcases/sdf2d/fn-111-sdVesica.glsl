#version 300 es
// float sdVesica(vec2 p, float r, float d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-111-sdVesica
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
// Under the mangroves | light passing through windblown branches
// @render time=1.5
#define DEBUG_MODE 0 // 1 pupil, 2 skin normals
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

// ---- shader-skills library: sdf2d ----
// Vesica (lens): intersection of two circles of radius r whose centers sit at (+-d, 0). Points along Y. Needs d < r.
float sdVesica(vec2 p, float r, float d) {
    p = abs(p);
    float b = sqrt(r * r - d * d);
    return ((p.y - b) * d > p.x * b) ? length(p - vec2(0.0, b))
                                     : length(p - vec2(-d, 0.0)) - r;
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
const float TIP=0.545;
const float OPEN=0.302;
const float CLOSED=0.085;
const float PERIOD=3.0;
const float TURN=6.283185307;
float bell(float x){return exp(-x*x);}
float sat1(float x){return clamp(x,0.0,1.0);}

// Log-polar growth around the spectacle. A soft minimum rounds the
// scales. Local site offsets give each plate an asymmetric keel.
float plates(vec2 p,float dist,out float pigment){
    float a=atan(p.y,abs(p.x)+abs(p.y)<0.000001 ? 0.000001 : p.x);
    float v=log(max(0.7,dist)/0.78);
    vec2 uv=vec2(a*40.0/TURN+v*0.8, v*5.6+0.34*smoothstep(0.0,0.22,v));
    uv+=vec2(0.16,0.24)*fbm(6.0*p,3);
    vec2 f=fract(uv), g=floor(uv);
    float sum=0.0, squared=0.0, height=0.0;
    pigment=0.0;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 o=vec2(i,j), id=g+o;
        id.x=mod(id.x,40.0);
        vec2 seed=hash22(id);
        vec2 q=f-o-0.5-0.57*(seed-0.5);
        float h=dot(q,q);
        float k=exp(-13.0*h);
        sum+=k;
        squared+=k*k;
        float crest=bell((q.x+0.15*q.y)*6.0)*bell(q.y*2.2);
        height+=k*(0.74-0.63*h+0.18*q.y+0.12*crest);
        pigment+=k*hash12(id+14.0);
    }
    pigment/=sum;
    float seam=1.0-smoothstep(0.46,0.93,squared/(sum*sum));
    return height/sum-0.21*seam;
}
float skinHeight(vec2 p,out float dye,out float gap,out float ridge){
    float dist=length(p);
    float rim=dist-0.765+0.023*fbm(p*5.0,3);
    float h=plates(p,dist,dye);
    gap=smoothstep(0.32,0.61,h);
    ridge=bell((rim-0.031)*35.0);
    float grain=fbm(39.0*p,3);
    vec2 keratin=vec2(0.91*p.x+0.41*p.y,0.91*p.y-0.41*p.x);
    float lines=valueNoise(keratin*vec2(36.0,165.0)+grain);
    float relief=0.106*h+0.0026*grain+0.00085*lines;
    return mix(0.077+0.038*ridge+0.0012*grain,relief,smoothstep(0.015,0.068,rim))
        +0.046*bell((rim-0.13)*7.0)+0.016*fbm(p*3.0,3);
}
vec3 skin(vec2 p,float rim,vec3 L,float sun){
    float id,gap,ridge,x,y,z;
    float h=skinHeight(p,id,gap,ridge);
    const float e=0.003;
    vec3 n=normalize(vec3(h-skinHeight(p+vec2(e,0),x,y,z),
                          h-skinHeight(p+vec2(0,e),x,y,z),e));
#if DEBUG_MODE == 2
    return n*0.5+0.5;
#endif
    float pat=fbm(p*3.6,4)+0.28*sin(9.0*p.y+3.0*p.x)+0.66*(id-0.5);
    float stain=fbm(p*24.0,4);
    vec3 dye=mix(vec3(0.007,0.027,0.023),vec3(0.072,0.235,0.164),smoothstep(-0.33,0.33,pat+0.3*stain));
    dye=mix(dye,vec3(0.48,0.31,0.095),smoothstep(0.42,0.81,pat+0.32*stain));
    float fleck=fbm(p*87.0,3);
    dye*=max(0.12,1.0+0.73*stain+0.3*fleck);
    dye+=vec3(0.32,0.207,0.052)*smoothstep(0.48,0.71,fleck+0.41*stain+0.13*pat);
    dye=mix(vec3(0.058,0.031,0.014)*(1.0+0.6*stain),dye,smoothstep(0.026,0.087,rim));
    float ao=mix(0.16+0.84*gap,1.0,ridge)*smoothstep(-0.02,0.026,rim);
    float diffuse=max(dot(n,L),0.0);
    float spec=max(dot(n,normalize(L+vec3(0,0,1))),0.0);
    // Sample along the key direction for short plate-to-plate shadows.
    float shadow=smoothstep(-0.02,0.14,rim+0.19*dot(p,L.xy));
    for(int i=1;i<=3;i++){
        float d=0.023*float(i*i);
        float blocker=skinHeight(p+L.xy*d,x,y,z)-h-d*L.z;
        shadow*=1.0-0.68*smoothstep(-0.21*d,0.21*d,blocker);
    }
    vec3 key=vec3(1.0,0.84,0.59)*sun*(0.34+0.66*shadow);
    vec3 fill=vec3(0.22,0.38,0.52)*(0.25+0.75*max(n.y,0.0));
    return ao*(dye*(fill+diffuse*key)+key*(0.057*pow(spec,15.0)+(0.19+ridge)*pow(spec,86.0))
        +vec3(0.065,0.102,0.12)*gap*pow(max(dot(n,normalize(vec3(0.6,0.45,0.4))),0.0),12.0));
}

// Anchor tissue to both the moving sphincter and the outer limbus.
vec3 stroma(vec2 q,float slit,float rim,float sun){
    float radial=length(q);
    vec2 dir=q/max(0.002,radial);
    float u=max(slit,0.0)/max(0.015,max(slit,0.0)+max(-rim,0.0));
    vec2 tissue=dir*(mix(0.38+0.56*u,0.22+radial,0.61));
    float fold=fbm(tissue*8.0,4);
    float lace=fbm(tissue*28.0,4);
    float twist=0.078*fold+0.015*lace+0.04*sin(6.0*u);
    vec2 strand=dir+vec2(-dir.y,dir.x)*twist;
    float coarse=valueNoise(vec3(strand*23.0,u*6.0));
    float fiber=valueNoise(vec3(strand*84.0,u*11.0));
    float hair=valueNoise(vec3(strand*166.0,u*16.0));
    float band=u+0.15*fold+0.047*lace;
    float web=0.40*coarse+0.32*fiber+0.22*hair+0.32*lace+0.22*fold;
    web+=0.2*bell((band-0.36)*21.0)-0.26*bell((band-0.46)*14.0);
    vec3 c=mix(vec3(0.042,0.007,0.002),vec3(1.0,0.34,0.025),smoothstep(0.17,0.64,web));
    c=mix(c,vec3(2.1,1.47,0.49),smoothstep(0.56,0.89,web));
    c*=mix(vec3(1),vec3(0.23,0.6,0.58),smoothstep(0.52,0.94,band));
    c*=0.25+0.75*smoothstep(0.0,0.1,slit);
    c+=vec3(0.41,0.23,0.06)*bell((slit-0.024-0.009*lace)*95.0);
    c*=smoothstep(0.002,0.012,slit)*smoothstep(0.02,0.135,-rim+0.031*lace);
    float shade=smoothstep(0.0,0.47,-rim-0.21*q.y+0.09*q.x);
    return c*(0.148+sun*shade*(0.41-0.45*q.y+0.19*q.x));
}

// The reflected grove is sampled in direction space on the convex cap.
vec3 canopy(vec2 p,float t,float sun){
    vec3 n=vec3(p,sqrt(max(0.0,1.0-dot(p,p))));
    vec3 R=reflect(vec3(0,0,-1),n);
    vec2 uv=R.xy/(1.2+R.z);
    uv.x+=0.039*sin(t+2.7*uv.y);
    float foliage=fbm(uv*8.0,5)+0.34*fbm(uv*27.0,3);
    float gap=smoothstep(-0.11,0.12,foliage+0.62*uv.y-0.26);
    float branch=uv.x+0.38*uv.y+0.022*fbm(uv*14.0,4);
    gap*=smoothstep(0.009,0.025,abs(branch-0.085));
    gap*=smoothstep(0.005,0.019,abs(branch+0.43*uv.y-0.22));
    float fresnel=0.018+0.982*pow(max(0.0,1.0-n.z),5.0);
    vec3 sky=vec3(0.42,0.75,1.0)*smoothstep(-0.18,0.3,R.y)*(0.52+4.4*gap);
    vec2 light=uv-vec2(-0.26,0.36);
    float d=length(light);
    sky+=vec3(1.0,0.91,0.69)*sun*(330.0*bell(d*34.0)+21.0*bell(d*9.0))*(0.16+gap);
    return sky*fresnel;
}
vec3 scene(vec2 p,float t){
    p+=vec2(0.19,0.015);
    p=mat2(0.98,0.199,-0.199,0.98)*p;
    p.x*=0.89;
    float rim=length(p)-0.765+0.023*fbm(p*5.0,3);
    vec2 q=p-vec2(0.044*sin(t),0.018*cos(t));
    float w=mix(CLOSED,OPEN,0.5+0.5*cos(t-0.48));
    // r-d = w and r^2-d^2 = TIP^2
    float r=0.5*(TIP*TIP/w+w);
    float slit=sdVesica(q,r,r-w);
#if DEBUG_MODE == 1
    return vec3(smoothstep(-0.003,0.003,slit));
#endif
    vec3 L=normalize(vec3(-0.66,0.78,0.52));
    float sun=1.45-0.78*cos(t);
    float leaf=smoothstep(-0.22,0.14,0.3+p.x*0.37+p.y*0.19+0.21*fbm(2.0*p+sin(t)*0.15,3)-0.22*cos(t));
    vec3 c=vec3(0);
    if(rim<0.006){
        c=vec3(0.001,0.002,0.003)+stroma(q,slit,rim,sun);
        c+=canopy(p-0.3*(p-q),t,sun)*smoothstep(0.0,0.072,-rim);
        c+=vec3(0.35,0.62,0.75)*bell((rim+0.014)*156.0)*max(0.0,-p.y+0.15)*valueNoise(p*29.0);
    }
    if(rim> -0.006){
        vec3 surface=skin(p,rim,L,sun*(0.21+0.79*leaf));
        c=mix(c,surface,smoothstep(-0.005,0.005,rim));
    }
    return c*exp(-0.38*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 offset=(vec2(i,j)+0.5)/float(AA)-0.5;
        vec2 p=(2.0*fragCoord-iResolution.xy)/iResolution.y;
        float blur=smoothstep(0.88,1.84,length(p+vec2(0.19,0.015)));
        p+=2.0*offset*(1.0+2.8*blur)/iResolution.y;
        col+=tonemapAgXPunchy(scene(p,TURN*fract(iTime/PERIOD)));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
