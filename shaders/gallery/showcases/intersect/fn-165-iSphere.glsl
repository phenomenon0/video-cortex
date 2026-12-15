#version 300 es
// vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/intersect/fn-165-iSphere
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
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: intersect ----
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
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
// REDD / the hour before hatching
// @render time=0.45
const float cycle=6.283185307;
const float radius=.895;
const float eta=.955; // water / effective chorion index
const float exposure=1.18;
float wave,beat;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// Out of focus bed of eggs and suspended silt
vec3 roe(vec2 p,float r,float blur){
    float d=length(p);
    float hot=bell((d-r*.86)/blur);
    float mask=1.-smoothstep(r-blur,r+blur,d);
    return mask*(vec3(.62,.098,.009)*(.22+hot+.65*max(p.y/r,0.))
         +vec3(.52,.81,1.)*bell(length(p-vec2(-.43,.67)*r)/blur));
}
vec3 stream(vec2 p){
    p+=.024*vec2(sin(wave),cos(wave));
    vec3 col=vec3(.001,.019,.029)*exp(.92*p.y+.98*fbm(p*2.,4));
    col+=roe(p-vec2(-1.63,-.53),.83,.16)*.48;
    col+=roe(p-vec2(1.35,-.88),.79,.125)*.57;
    col+=roe(p-vec2(1.98,.56),.67,.23)*.32;
    col+=roe(p-vec2(-.32,-1.54),.73,.09);
    for(int i=0;i<48;i++){
        vec2 id=vec2(i,31);
        vec2 q=p-(hash22(id)-.5)*vec2(4,2.6);
        float z=hash12(id+4.);
        q+=vec2(.064*sin(wave+z*8.),.055*cos(wave+z*5.));
        float r=length(q)/(.004+.071*z*z);
        col+=vec3(.37,.75,.86)*(.3+.35*z)*(1.-smoothstep(.4,1.4,r))*(.28+.18*bell((r-.78)*5.));
    }
    return col;
}
vec3 glints(vec3 n){
    vec3 d=reflect(vec3(0,0,-1),n);
    vec2 q=spin(-.32)*(d.xy-vec2(-.38,.832));
    float slit=bell(q.x*5.5)*bell(q.y*44.);
    return vec3(.64,.89,1.)*(6.*slit*smoothstep(.06,.4,d.z)
        +1.1*bell((d.y-.93)*53.)*smoothstep(-.25,.36,d.x)
        +.065*max(d.y,0.))+vec3(1.,.44,.12)*bell((d.x-.94)*47.)*bell((d.y+.22)*5.);
}
// Fine round inclusions, with bright lower meniscus and dark upper lip
vec3 oil(vec2 p,vec3 base,float strength){
    vec2 id=floor(p);
    vec2 q=fract(p)-.5-.47*(hash22(id)-.5);
    float r=.04+.215*sq(hash12(id+3.));
    float d=length(q)/r;
    float lip=bell((d-.84)*4.);
    return base*(1.-strength*(.52*lip+.22*bell(d)))+
        strength*(vec3(1.,.59,.19)*lip*max(0.,-q.y/r)+vec3(2.,2.,1.4)*bell(length(q/r-vec2(-.36,.42))*4.));
}
// Blood distributes from a common sinus into successively thinner forks.
float vessel(vec2 p){
    float x=p.x;
    float dist=10.;
    for(int i=-2;i<=2;i++){
        float k=float(i);
        float y=p.y-.39*k*x-.085*sin(x*5.+k)*x;
        float h=max(0.,x-.27-.09*sin(k*7.));
        float j=max(0.,h-.21-.06*cos(k*5.));
        for(int s=-1;s<=1;s+=2){
            float branch=y-float(s)*h*.177;
            float v=abs(abs(branch)-j*.094);
            dist=min(dist,min(abs(branch),v*1.65)+.011*h);
        }
    }
    return bell(dist/(.009+.003*beat))*smoothstep(-.03,.055,x)*(1.-smoothstep(.48,1.19,x));
}
vec3 sac(vec3 n,float thick,vec2 p){
    float g=fbm(n.xy*5.,5);
    vec2 v=p+vec2(.447,-.084);
    v+=.038*vec2(fbm(v*9.,4),fbm(v*9.+12.,4))+.006*gradientNoise(v*64.);
    float blood=vessel(v);
    float shadow=bell((length(p)-.564)/.102)*smoothstep(-.22,.34,p.y-.45*p.x);
    vec3 col=vec3(3.3,.98,.113)*exp(-vec3(1.7,4.3,6.)*thick);
    col*=exp(.67*n.x-.57*n.y+.66*g-2.68*shadow);
    col+=vec3(.125,.007,.001);
    col=oil(n.xy*9.,col,.39*smoothstep(-.28,.32,g));
    col=oil(n.xy*32.,col,.11);
    col*=1.-blood*vec3(.69,.95,.91);
    return col+glints(n)*.054;
}
vec3 fry(vec2 p,vec3 col){
    float a=2.74-atan(p.y,p.x+1e-7);
    if(a>5.55)a-=cycle;
    float end=5.02+.095*sin(wave);
    float u=clamp(a,0.,end);
    float kick=sin(wave-2.*u+.52*sin(wave))*smoothstep(2.55,5.,u);
    float mid=.55+.123*smoothstep(0.,2.,u)+.060*kick;
    float w=.221-.103*smoothstep(.05,1.,u)-.099*smoothstep(1.2,5.25,u);
    vec2 q=vec2(length(p)-mid,(a-u)*mid);
    float r=length(q)/w;
    float b=fbm(p*24.,3);
    float phase=24.*u+q.y*30.+abs(q.x+.005)*21.+.34*b;
    // Fin fold bridges the segmented trunk and yolk.
    float fin=length(q)-w-(.048+.014*sin(4.*u)+.006*b)*(1.-.66*smoothstep(4.56,5.12,u));
    float veil=smoothstep(.08,.7,u)*(1.-smoothstep(-.004,.004,fin));
    col=mix(col,vec3(.57,.315,.116),veil*(.17+.21*sq(sin(2.*phase))+.48*bell(fin/.006)));
    if(r<1.){
        float z=sqrt(1.-r*r);
        vec3 n=vec3(spin(2.74-u)*vec2(q.x,-q.y)/w,z);
        float stripes=bell(5.*sin(phase));
        float m=valueNoise(p*112.);
        float spine=bell((q.x+.011)/.012);
        float trunk=smoothstep(.3,.85,u);
        vec3 meat=mix(vec3(.22,.052,.009),vec3(1.1,.65,.29),m*.41+.18+.35*b);
        meat*=1.-trunk*(.42*stripes+.58*spine);
        meat+=vec3(.78,.54,.19)*trunk*(bell(q.x/.005)+.32*bell(6.*sin(phase+.42)));
        float light=dot(n,normalize(vec3(.62,.8,-.37)));
        meat*=.24+1.2*max(0.,light)+.94*pow(1.-z,2.);
        // Pigment concentrated along the dorsal ridge and cranium.
        vec4 cell=voronoi(p*45.+b*.6,.97);
        float pigment=bell(cell.x/(.065+.21*hash12(cell.zw)));
        meat*=1.-.93*pigment*smoothstep(-.45,.45,q.x/w+b*2.);
        float arch=length((p-vec2(-.54,.17))*vec2(1.,.82));
        meat*=1.-.49*bell(4.*sin(arch*78.))*bell((arch-.225)/.049)*smoothstep(.08,.39,a);
        col=mix(col,meat,.36+.64*z)+glints(n)*.084;
        col+=vec3(1.,.72,.32)*bell(z/.26)*.32;
        col*=.54+.46*smoothstep(-.3,.7,n.y+n.x*.56);
    }
    vec2 h=spin(.64)*(p-vec2(-.406,.088));
    float hr=length(h/vec2(.051,.076))/(.88+.16*beat);
    col=mix(col,vec3(.45,.006,.001)*(1.+beat)+vec3(.93,.22,.05)*bell((hr-.79)*9.),.86*(1.-smoothstep(.78,1.07,hr)));
    return col;
}
vec3 eye(vec3 n){
    float r=length(n.xy);
    vec2 dir=n.xy/max(.001,r);
    float fleck=fbm(n.xy*14.,3);
    float fibers=valueNoise(49.*dir+r*4.)+.35*valueNoise(94.*dir);
    float pupil=length(n.xy-vec2(-.068,-.039))+.036*fleck;
    vec3 col=vec3(.001,.002,.003)+vec3(.009,.034,.046)*max(n.y,0.);
    vec3 iris=mix(vec3(.27,.104,.025),vec3(1.75,1.32,.52),fibers*.84);
    iris*=.14+.88*max(dot(dir,vec2(.64,-.72)),0.);
    iris*=exp(1.48*fleck-.62*bell((r-.816)/.038));
    col+=iris*smoothstep(.594,.648,pupil)*(1.-smoothstep(.84,.965,r));
    col+=vec3(.56,.32,.12)*bell((pupil-.627)*49.)*fibers;
    col+=vec3(.024,.079,.12)*bell((n.y-.34+.45*n.x*n.x)*8.)*bell(n.x*1.6);
    col+=vec3(.56,.84,1.)*bell((r-.91)*69.)*.23;
    col+=vec3(.68,.87,1.0)*2.3*bell(length(n.xy-vec2(-.34,.26))/.083);
    return col+glints(n)*.65;
}
vec3 photo(vec2 uv){
    vec3 ro=vec3(uv,3.), rd=vec3(0,0,-1), c=vec3(.105,.012,0);
    vec2 t=iSphere(ro,rd,c,radius);
    if(t.x<0.)return stream(uv);
    vec3 pos=ro+t.x*rd, n=(pos-c)/radius;
    vec3 ray=refract(rd,n,eta);
    float chord=iSphere(pos,ray,c,radius).y;
    vec3 back=pos+chord*ray;
    vec3 exitRay=refract(ray,normalize(c-back),1./eta);
    vec3 col=stream(back.xy+exitRay.xy*1.5)*exp(-vec3(.34,.67,1.)*chord);
    col+=vec3(.034,.009,.001)*chord;
    mat2 rot=spin(.14+.048*sin(wave));
    pos-=c;
    pos.xy=rot*pos.xy;
    ray.xy=rot*ray.xy;
    vec3 yolk=vec3(.01,-.047,-.168);
    vec2 y=iSphere(pos,ray,yolk,.582);
    if(y.x>0.){
        vec3 yp=pos+y.x*ray;
        col=sac(normalize(yp-yolk),y.y-y.x,yp.xy);
    }
    vec2 p=(pos+ray*((.275-pos.z)/ray.z)).xy;
    col=fry(p,col);
    vec3 retina=vec3(-.507,.229,.372);
    vec2 e=iSphere(pos,ray,retina,.143);
    // Occlusion under the protruding eye.
    col*=1.-.75*bell((length(p-retina.xy)-.128)/.043);
    if(e.x>0.)col=eye(normalize(pos+ray*e.x-retina));
    // Grazing reflections and light concentrated by the far wall.
    float g=fbm(n.xy*45.,4);
    float rim=n.z+.022*g;
    col*=1.-.72*bell((rim-.228)/.092);
    col+=vec3(1.,.43,.098)*bell((rim-.32)/.046)*(.23+max(-n.y,0.));
    vec3 micro=normalize(n+.009*gradientNoiseD(n.xy*77.).yzx);
    // Light trapped at the shell edge, with a cool overhead strip.
    col+=vec3(.09,.29,.43)*bell((rim-.51)*16.)*sq(max(n.y,0.));
    col+=glints(micro)*.39+vec3(.29,.66,.84)*(max(.15,1.+.68*n.y+g))*(.22*bell(rim/.41)+1.8*bell((rim-.126)/.046));
    col=oil(n.xy*28.,col,.035+.15*bell(rim/.45));
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    wave=cycle*fract(iTime/3.);
    beat=pow(.5+.5*sin(4.*wave),4.);
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 off=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        col+=.25*tonemapAgX(photo(uv)*exposure*exp(-.26*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
