#version 300 es
// float sdOctahedron(vec3 p, float s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-090-sdOctahedron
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

// ---- shader-skills library: sdf3d ----
// Regular octahedron with "radius" s (vertex distance from center). Bound version.
float sdOctahedron(vec3 p, float s) {
    p = abs(p);
    return (p.x + p.y + p.z - s) * 0.57735027;
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Stephen Hill's ACES fit (RRT + ODT, sRGB primaries). Contrasty and saturated; blues drift purple when very bright. Darker than AgX at the same exposure: multiply the input by about 1.6 to compensate.
vec3 tonemapACES(vec3 c) {
    c = max(c, 0.0) * mat3(0.59719, 0.35458, 0.04823,
                           0.07600, 0.90834, 0.01566,
                           0.02840, 0.13383, 0.83777);
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    c = c * mat3(1.60475, -0.53108, -0.07367,
                 -0.10208, 1.10813, -0.00605,
                 -0.00327, -0.07276, 1.07602);
    return clamp(c, 0.0, 1.0);
}

// ---- shader ----
// PHANTOM | fluorite between a pair of lapidary jaws
// @render time=1.2
const float reach=.915; // small flats ground at the two contact vertices
const float bevel=.014;
const float ior=1.435;
float phase;
mat3 world;
mat2 twist(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bell(float x){return exp(-x*x);}
float band(float x,float w,float aa){return 1.-smoothstep(w-aa,w+aa,abs(x));}

// Clip against the forward supports only. Keep the actual exit normal,
// including the twelve narrow polished edge facets.
void clipFace(vec3 p,vec3 d,vec3 n,float limit,inout float t,inout vec3 face){
    float v=dot(d,n);
    if(v>.00001){
        float s=(limit-dot(p,n))/v;
        if(s<t){t=s;face=n;}
    }
}
float leave(vec3 p,vec3 d,out vec3 face){
    float t=100.;
    face=vec3(sign(d.x),0,0);
    if(abs(d.x)>.00001)t=(reach-sign(d.x)*p.x)/abs(d.x);
    for(int i=0;i<8;i++){
        vec3 n=2.*vec3(i&1,(i>>1)&1,i>>2)-1.;
        clipFace(p,d,n,1.,t,face);
        if(i<4){
            vec3 e=vec3(n.xy,0);
            clipFace(p,d,e,1.-bevel,t,face);
            clipFace(p,d,e.yzx,1.-bevel,t,face);
            clipFace(p,d,e.zxy,1.-bevel,t,face);
        }
    }
    face=normalize(face);
    return max(0.,t);
}
float stone(vec3 p){
    vec3 q=abs(p);
    vec3 edges=q+q.yzx;
    return max(max(sdOctahedron(p,1.),q.x-reach),
               (max(edges.x,max(edges.y,edges.z))-1.+bevel)*.70710678);
}
// Rounded tapered shanks, two relief cuts and a ribbed grip.
float jaw(vec3 p){
    float x=abs(p.x)-reach;
    float w=.132+.147*x+.025*smoothstep(.29,.43,x);
    float cut=.011*bell((x-.19)/.013)+.005*bell((x-.23)/.009);
    float ribs=.004*smoothstep(.47,.5,x)*(.5+.5*cos(108.*x));
    // A soft crown keeps a long moving reflection on the filed face.
    float crown=.28*p.y*p.y/max(w,.08);
    vec3 b=vec3(-x,abs(p.y)-w+ribs,abs(p.z)-.83*w+crown+.09*ribs)+.034+cut;
    return length(max(b,0.))+min(max(b.x,max(b.y,b.z)),0.)-.034;
}
vec3 normalAt(vec3 p,bool g){
    vec3 h=vec3(.002,0,0);
    if(g)return normalize(vec3(stone(p+h)-stone(p-h),stone(p+h.yxy)-stone(p-h.yxy),stone(p+h.yyx)-stone(p-h.yyx)));
    return normalize(vec3(jaw(p+h)-jaw(p-h),jaw(p+h.yxy)-jaw(p-h.yxy),jaw(p+h.yyx)-jaw(p-h.yyx)));
}
vec3 studio(vec3 d,vec3 p,float blur){
    vec3 r=world*normalize(d+.52*p/max(1.,length(p)));
    r.yz=twist(.045)*r.yz;
    vec3 c=vec3(.018,.03,.05)+vec3(.31,.48,.61)*smoothstep(.08,.9,r.y);
    c+=vec3(4.,5.,6.)*band(r.y-.59+.21*r.x,.135,.052+blur)*smoothstep(-.5,.4,r.z);
    c+=vec3(9.,7.,4.)*band(r.x+.55,.07,.04+blur)*smoothstep(-.15,.6,r.y);
    c+=vec3(.98,.51,.29)*bell((r.y+.7+.16*r.x)/(.145+blur));
    c+=vec3(.13,.55,.78)*smoothstep(.27,.97,-r.z);
    c+=vec3(3.,4.,4.)*bell((r.x-.24)/.104)*smoothstep(.6,.95,-r.z);
    return c;
}
vec3 metal(vec3 p,vec3 d){
    float x=abs(p.x)-reach;
    vec3 n=normalAt(p,false);
    // Wrap file marks around the crown without stretching across a corner.
    vec2 uv=vec2(p.x,.17*atan(p.y,max(.00001,p.z)));
    float scratch=bell((fract(uv.y*18.+.8*p.x+.065*valueNoise(uv*19.))-.5)/.034)
                 *smoothstep(.44,.75,valueNoise(uv*24.));
    vec3 grain=valueNoiseD(uv*vec2(16.,285.));
    float stain=valueNoise(uv*17.)*.6+valueNoise(uv*59.)*.4;
    vec3 m=normalize(n+vec3(.013*grain.y,.043*grain.z,-.022*grain.z));
    vec3 r=reflect(d,m);
    float ao=.21+.79*smoothstep(.0,.31,x+.32*length(p.yz));
    float pits=smoothstep(.62,.91,valueNoise(uv*146.)*.65+.35*stain);
    vec3 brass=mix(vec3(.67,.335,.105),vec3(.20,.112,.055),smoothstep(.48,.94,stain));
    brass*=.69+.58*stain-.67*pits;
    vec3 col=studio(r,p,.043)*brass+vec3(.068,.045,.022)*max(m.y+.35,0.);
    col*=.74+.46*grain.x-.46*scratch;
    col+=scratch*vec3(.14,.093,.049);
    col*=1.-.54*bell((x-.19)/.012);
    float shade=smoothstep(.0,.09,stone(p+.095*vec3(-sign(p.x),.35,.01)));
    return col*ao*(.55+.45*shade)*(1.-.57*smoothstep(.64,1.39,x));
}
// A pair of torn cleavage veils. Sample in object space at the actual
// intersection along each refracted segment.
vec3 veil(vec3 p,vec3 d,float t,vec3 n,float h){
    float v=dot(n,d);
    if(abs(v)<.001)return vec3(0);
    float u=(h-dot(n,p))/v;
    if(u<0.||u>t)return vec3(0);
    vec3 q=p+u*d;
    vec2 a=vec2(q.x-q.y,q.z+.53*q.x);
    vec2 split=twist(h*5.)*a;
    split*=vec2(2.4,8.5);
    float f=fbm(split,5);
    float edge=f-.19+.18*q.x;
    float fracture=smoothstep(.22,.76,valueNoise(split*1.48));
    float flake=valueNoise(a*vec2(62.,183.));
    float torn=smoothstep(-.14,.19,edge)*(.065+1.4*pow(max(0.,flake),5.))+.17*bell(edge/.036)*fracture;
    float z=sdOctahedron(q,.69)+.009*f;
    torn+=(.12+.32*fracture)*bell(z/.007)+.12*bell((z+.034)/.005);
    return vec3(.68,.94,1.)*torn*(.28+2.*v*v);
}
vec3 crystal(vec3 p,vec3 d){
    vec3 n=normalAt(p,true);
    vec2 a=vec2(p.x-p.z,p.y-p.z);
    float etch=fbm(a*13.,4);
    vec2 plane=vec2(p.x*n.x-p.y*n.y,p.z*n.z);
    float frost=smoothstep(.38,.78,etch+.32*valueNoise(plane*96.));
    float steps=bell((fract(plane.y*57.+.19*etch)-.5)/.135);
    float worn=1.-smoothstep(.0,.068,min(abs(p.x),min(abs(p.y),abs(p.z))));
    float scuff=(.055+.25*steps)*frost+.095*worn*valueNoise(a*174.);
    float fres=.034+.966*pow(clamp(1.+dot(n,d),0.,1.),5.);
    vec3 c=studio(reflect(d,n),p,.026)*(fres+.021*etch)+scuff*vec3(.72,.92,1.);
    d=refract(d,n,1./ior);
    vec3 energy=vec3(1.-fres);
    for(int i=0;i<7;i++){
        float t=leave(p,d,n);
        vec3 middle=p+.5*t*d;
        float zone=sdOctahedron(middle,.65);
        vec3 absorb=mix(vec3(2.25,.25,.68),vec3(1.58,1.77,.49),smoothstep(-.1,.08,zone));
        vec3 att=exp(-t*absorb);
        vec3 haze=veil(p,d,t,vec3(1,1,-1)*.57735,.16)+veil(p,d,t,vec3(-1,1,1)*.57735,-.235);
        c+=energy*(sqrt(att)*haze+(1.-att)*vec3(.004,.026,.044));
        energy*=att;
        p+=t*d;
        if(abs(n.x)>.99){c+=energy*vec3(.42,.185,.04);break;}
        vec3 outRay=refract(d,-n,ior);
        if(dot(outRay,outRay)>.1){
            float F=.034+.966*pow(max(0.,1.-dot(outRay,n)),5.);
            c+=energy*(1.-F)*studio(outRay,p,.024);
            energy*=F;
            if(energy.g+energy.b<.085)break;
        }
        d=reflect(d,n);
    }
    return c;
}
vec3 bench(vec2 uv){
    vec2 q=uv+vec2(.04*cos(phase),.025*sin(phase));
    vec3 bg=vec3(.011,.025,.038)+vec3(.075,.142,.18)*bell((q.x+.95+.49*q.y)/.56)*bell((q.y-.45)/.89);
    for(int i=0;i<19;i++){
        vec2 id=vec2(i,36);
        vec2 loc=(hash22(id)-.5)*vec2(4.,2.4);
        float r=.026+.111*hash12(id+3.);
        float s=length(q-loc);
        bg+=vec3(.74,.31,.085)*pow(hash12(id+8.),3.)*(.35*band(s,r,.046)+.14*bell((s-r)/.035));
    }
    return bg*exp(-.42*dot(q,q));
}
vec3 scene(vec2 uv){
    float angle=-.32-.041*cos(phase);
    vec2 q=twist(angle)*uv;
    vec3 ro=vec3(0,0,5.8),rd=normalize(vec3(q*1.11,-5.8));
    mat2 yaw=twist(.275+.108*cos(phase));
    ro.xz=yaw*ro.xz;rd.xz=yaw*rd.xz;
    mat2 roll=twist(.39+.172*sin(phase));
    ro.yz=roll*ro.yz;rd.yz=roll*rd.yz;
    vec3 up=vec3(0,1,0);
    up.yz=roll*up.yz;

    // Undo the object's rotation for the fixed light rig.
    vec3 side=vec3(yaw[0].x,0.,yaw[0].y);
    side.yz=roll*side.yz;
    world=transpose(mat3(side*cos(angle)+up*sin(angle),up*cos(angle)-side*sin(angle),cross(side,up)));
    float t=4.25;
    for(int i=0;i<104;i++){
        vec3 p=ro+t*rd;
        float a=stone(p),b=jaw(p);
        if(min(a,b)<.00008){
            if(a<b)return crystal(p,rd);
            return metal(p,rd);
        }
        t+=min(a,.71*b);
        if(t>7.4)break;
    }
    return bench(uv);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 off=vec2(.125,.375);
        off=twist(float(i)*1.5707963)*off;
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapACES(scene(uv));
    }
    fragColor=vec4(linearToSrgb(c),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
