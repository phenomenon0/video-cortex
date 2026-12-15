#version 300 es
// vec4 voronoi(vec2 p, float jitter) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-057-voronoi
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
// Sunbreak | a tree viper under moving leaves
// @render time=1.2
#define DEBUG_MODE 0 // 2 skin normals | 3 scale IDs | 5 contact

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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
const float JITTER=.69;
const float DENSITY=5.15;
float bell(float x){return exp(-x*x);}
float lightPatch(vec2 p,float t){
    vec2 q=p+vec2(.36*cos(t),.18*sin(t));
    return smoothstep(-.21,.32,.29-.66*abs(q.x+.54*q.y)+.5*fbm(q*1.65+3.,4));
}
// The folded orbit and the head have different growth rates.
float orbit(vec2 p){
    return length(vec2(.88*p.x,p.y-.105*p.x+.19*p.x*p.x))+.014*fbm(p*6.,3);
}
float sculpt(vec2 p,out vec4 v,out float r){
    r=orbit(p);
    vec2 q=p*vec2(.91,1.06);
    q.y+=.14*p.x+.075*sin(3.*p.x+p.y);
    q*=DENSITY*(1.-.125*smoothstep(.77,1.8,r));
    q+=.30*vec2(fbm(p*3.,4),fbm(p*3.+13.,4));
    // Small elongated circumocular plates. Radial stretch follows the socket.
    if(r<.802) q=normalize(p+vec2(.00001,0))*(4.8+12.*(r-.65))+.12*fbm(p*12.,3);
    v=voronoi(q,JITTER);
    float e=v.y-v.x;
    float cap=(1.-.91*v.x*v.x)*(.56+.44*smoothstep(.0,.36,e));
    float lid=smoothstep(.61,.655,r)*smoothstep(.0,.052,abs(r-.802));
    float fold=.092*bell((r-.708)/.089)+.135*bell((r-.94)/.19);
    return fold+.017*bell((r-.622)/.014)+lid*cap*(r<.802?.026:.057)
        -.18*p.y*p.y-.065*p.x*p.x+.047*fbm(p*2.,3)
        +.0019*fbm(p*52.,3)+.0011*fbm(p*147.,2);
}
vec3 scales(vec2 p,float sun,out float r){
    vec4 v,tmp;
    float b;
    float h=sculpt(p,v,r);
    vec2 dx=vec2(.0026,0);
    vec2 g=vec2(sculpt(p+dx,tmp,b)-sculpt(p-dx,tmp,b),
                sculpt(p+dx.yx,tmp,b)-sculpt(p-dx.yx,tmp,b));
    vec3 n=normalize(vec3(-g,.0052));
    vec3 l=normalize(vec3(-.54,.76,.49));
    float oc=1.;
    for(int i=1;i<=6;i++){
        float s=.009*float(i*i);
        float dh=sculpt(p+l.xy*s,tmp,b)-h;
        oc=min(oc,smoothstep(-.36,.35,l.z-dh/s+.004/s));
    }
    float id=hash12(v.zw);
    float pore=fbm(p*112.,3);
    float fleck=fbm(p*23.+7.,4)+.44*pore;
    float pat=fbm(p*1.76,4)+.37*id+.18*fleck;
    vec3 pigment=mix(vec3(.005,.032,.043),vec3(.029,.33,.252),smoothstep(-.23,.35,pat));
    pigment=mix(pigment,vec3(.68,.68,.16),smoothstep(.39,.77,pat));
    pigment*=.68+.42*fleck+.22*id;
    float edge=smoothstep(.0,.18,v.y-v.x)*smoothstep(.0,.036,abs(r-.802));
    float wet=bell((r-.622)/.019);
    pigment=mix(vec3(.034,.052,.026),pigment,smoothstep(.0,.026,abs(r-.802)));
    pigment*=1.-.52*bell((r-.802)/.017);
    float ao=(.18+.82*edge)*(.24+.76*smoothstep(.614,.69,r));
    vec3 key=vec3(1.,.84,.55)*sun*oc;
    vec3 sky=vec3(.265,.47,.61)*(.65+.45*n.y);
    float shine=max(0.,dot(n,normalize(l+vec3(0,0,1))));
    vec3 c=pigment*ao*(sky+2.6*key*max(.0,dot(n,l)));
    c+=(.045*sky*pow(max(0.,n.y),4.)+key*(.19+.8*wet)*pow(shine,34.))*(ao+wet);
#if DEBUG_MODE == 2
    c=n*.5+.5;
#elif DEBUG_MODE == 3
    c=vec3(id);
#elif DEBUG_MODE == 5
    c=vec3(oc*ao);
#endif
    return c;
}
vec3 eye(vec2 p,float t,float sun,float r){
    vec2 q=p-.042*vec2(sin(t-.6),.43*cos(t));
    q.x+=.09*q.y;
    float rad=length(q);
    float width=.144+.067*cos(t-.64);
    float opening=width*(1.-pow(abs(q.y)*1.94,2.));
    float d=abs(q.x)-opening;
    float grit=fbm(q*112.,3);
    float curl=fbm(q*9.,4);
    vec2 u=normalize(vec2(q.x-sign(q.x)*max(opening-.09,0.),q.y*.77)+vec2(.0001));
    vec2 f=u*(1.+.053*curl)+vec2(.034,.026)*curl;
    float threads=fbm(f*31.+d*2.,4)+.45*fbm(f*78.,2);
    float ring=d+.037*curl+.023*threads;
    float iris=.62*fbm(q*12.,4)+.84*threads+.21*grit;
    vec3 c=mix(vec3(.094,.026,.009),vec3(1.,.53,.10),smoothstep(-.38,.45,iris));
    c+=vec3(.73,.52,.16)*bell((ring-.072)/.027);
    c*=1.-.48*bell((ring-.134)/.02);
    c+=vec3(.36,.19,.052)*bell((rad-.46+.036*curl)/.018);
    c*=.48+.58*smoothstep(.01,.05,ring)+.35*threads;
    c*=1.-.86*smoothstep(.4,.59,rad+.035*curl);
    c*=vec3(1.,.79,.51)*(.26+1.6*sun)*(.85-.68*p.y);
    c=mix(vec3(.0008,.0011,.0014),c,smoothstep(-.003,.005,d+.004*grit));
    // Convex cornea reflects a break between branches.
    vec2 a=p*1.37;
    vec3 nv=normalize(vec3(a,sqrt(max(.02,1.-dot(a,a)))));
    vec3 refl=reflect(vec3(0,0,-1),nv);
    vec2 s=refl.xy+.05*vec2(cos(t),sin(t));
    float leaves=fbm(6.*s,5)+.12*fbm(43.*s,3);
    float sky=smoothstep(.26,.67,s.y+.29*leaves-.15*s.x);
    float branch=smoothstep(.025,.062,abs(s.x+.54*s.y+.12+.09*leaves));
    float gap=smoothstep(-.06,.14,leaves+.12)*branch;
    float glint=2.*bell(length(s-vec2(-.48,.56))*49.)+bell(length((s-vec2(-.56,.54))*vec2(6.,11.)));
    c+=vec3(.59,.81,1.)*(.008+sky*(.021+.129*gap)+glint*(1.2+6.*gap)*sun)
        *smoothstep(-.47,.13,refl.z);
    c+=vec3(.58,.78,.84)*bell((r-.601)/.004)*(.4-.54*p.y)*(.58+.54*curl);
    return c*(.1+.9*smoothstep(.0,.073+.093*p.y,.614-r));
}
vec3 study(vec2 p,float t){
    float sun=.062+1.08*lightPatch(p,t);
    float r;
    vec3 c=scales(p,sun,r);
    if(r<.617)c=mix(eye(p,t,sun,r),c,smoothstep(.606,.616,r));
    return c*(1.38*exp(-.48*dot(p,p)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y+vec2(.24,.015);
    float t=6.2831853*fract(iTime/3.);
    float blur=smoothstep(.81,1.95,length(p*vec2(1.,1.24)));
    vec3 col=vec3(0.);
    for(int i=0;i<8;i++){
        float a=float(i)*2.39996;
        vec2 off=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/8.);
        col+=study(p+off*(1.18/iResolution.y+.011*blur),t)/8.;
    }
    fragColor=vec4(linearToSrgb(col/(1.+.55*col)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
