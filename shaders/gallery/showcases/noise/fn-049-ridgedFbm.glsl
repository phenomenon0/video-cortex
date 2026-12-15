#version 300 es
// float ridgedFbm(vec2 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-049-ridgedFbm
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
// Aperture | a slit of daylight crosses a hazel iris
// @render time=1.2
#define DEBUG_MODE 0 // 2 relief normals, 5 fiber field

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
// Ridged multifractal: inverted |noise| creates sharp crests; each octave is weighted by the previous one, so detail gathers along ridges.
float ridgedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = 1.0 - abs(gradientNoise(p) * 1.4);
        n *= n;
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 2.0, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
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
const float MAG = .634;
const float DEPTH = .046;
const float TAU_EYE = 6.283185307;
float bell(float x){return exp(-x*x);}

// Two overlapping charts keep the polar cut out of each visible patch.
float threads(vec2 d,float u,float freq,float bend,int oct){
    float a=atan(d.y,d.x+.000001);
    float x=fract(a/TAU_EYE)*TAU_EYE;
    float w=smoothstep(-.36,.36,d.x);
    float h=0.;
    if(w<1.) h=(1.-w)*ridgedFbm(vec2(x*freq+bend,u),oct);
    if(w>0.) h+=w*ridgedFbm(vec2(a*freq+bend,u),oct);
    return h;
}

// Height, exposed trabeculae, crypt openings, distance to collarette
vec4 tissue(vec2 p,float iris){
    float r=length(p);
    vec2 d=p/max(.00001,r);
    float u=(r-iris)/(1.-iris);
    vec2 q=d*(.62+u*.38);
    float twist=gradientNoise(q*10.)+.32*gradientNoise(q*28.);
    float edge=u-.308-.26*gradientNoise(d*5.)-.129*gradientNoise(q*16.)-.043*twist;
    float web=threads(d,u*3.2+twist*.41,6.4,twist*.62,4);
    float gaps=(1.-smoothstep(.14,.46,web))*(.78*bell(edge*6.)+.58*bell((u-.56)*5.));
    float f=threads(d,u*3.7+web*.4,24.,twist*2.2+web*.68,4);
    float lace=bell(edge*30.)*(.4+.6*web);
    float furrow=bell(4.*sin(37.*u+1.7*twist+2.*gradientNoise(q*5.)))*smoothstep(.53,.84,u);
    float h=.27*web+.18*f+.42*lace-.68*gaps-.075*furrow*smoothstep(.22,.64,web)+.24*bell(edge*9.);
    h+=.23*bell((u-.033)*55.)-.57*bell(u*45.);
    return vec4(h,f,gaps,edge);
}

vec3 reflection(vec2 p,float phase,float light){
    vec3 n=normalize(vec3(p*.66,sqrt(max(.01,1.-.4356*dot(p,p)))));
    vec3 ray=reflect(vec3(0,0,-1),n);
    vec2 s=ray.xy/max(.18,ray.z);
    s=mat2(.946,-.324,.324,.946)*s;
    s-=vec2(-.33+.07*sin(phase),.47);
    // Tall window, dark mullions and out-of-focus upper lashes
    float sky=(1.-smoothstep(.38,.425,abs(s.x)))*(1.-smoothstep(.25,.32,abs(s.y)));
    sky*=.08+.92*smoothstep(.009,.026,abs(s.x-.086));
    sky*=.18+.82*smoothstep(.005,.019,abs(s.y-.148));
    float lashes=1.;
    for(int j=0;j<18;j++){
        float k=float(j), rnd=hash12(vec2(k,5.));
        float y=s.y+.29-.33*rnd;
        float dx=s.x+.56-k*.065+-.44*y+.64*y*y+.047*rnd;
        lashes*=1.-.87*bell(dx/.016)*smoothstep(-.13,.18,y);
    }
    float glint=bell(length((s-vec2(.27,-.154))*vec2(22.,28.)));
    return vec3(.71,.86,1.)*(.0012+.016*bell(length(s)*1.8)+
        sky*lashes*(.094+.16*light*bell((s.x-.28)*4.)+2.8*glint));
}

vec3 macroEye(vec2 uv,float phase){
    float light=.5+.5*cos(phase-2.);
    float iris=.324-.065*cos(phase-2.53);
    vec2 p=uv*MAG+vec2(.195,-.047)+.009*vec2(sin(phase),cos(phase));
    vec2 surface=p;
    p.x*=1.09;
    p.x+=.085*dot(p,p);
    float r=length(p);
    float u=(r-iris)/(1.-iris);
    vec3 c=vec3(.0006,.00045,.0004);
    if(u>-.032){
        vec2 d=p/max(.0001,r);
        vec2 q=d*(.62+u*.38);
        vec4 m=tissue(p,iris);
        vec2 e=vec2(.0024,0.);
        vec2 grad=vec2(tissue(p+e.xy,iris).x-tissue(p-e.xy,iris).x,
                       tissue(p+e.yx,iris).x-tissue(p-e.yx,iris).x);
        vec3 N=normalize(vec3(-DEPTH*grad,2.*e.x));
        vec3 L=normalize(vec3(-.83,.52+.23*sin(phase),.51));
        float shadow=1.;
        for(int j=1;j<=5;j++){
            float t=.003*float(j*j);
            float rise=DEPTH*(tissue(p+t*L.xy,iris).x-m.x);
            shadow=min(shadow,smoothstep(-.48,.42,L.z-rise/t));
        }
        float fleck=gradientNoise(q*32.)+.49*gradientNoise(q*83.);
        float pigment=smoothstep(-.23,.21,m.w+.28*gradientNoise(d*4.)+.19*fleck);
        vec3 fiber=mix(vec3(.48,.149,.024),vec3(.056,.218,.24),pigment);
        fiber=mix(fiber,vec3(.65,.49,.264),.49*smoothstep(.48,.95,m.y+.25*fleck));
        // Fine anterior strands follow the same deforming material coordinates.
        float strand=threads(d,6.*u,53.,2.2*gradientNoise(q*10.)+.48*m.y,3);
        fiber*=.28+.98*m.y*m.y+.27*fleck+.48*strand;
        fiber+=vec3(.26,.22,.155)*smoothstep(.61,.95,strand)*smoothstep(.12,.42,m.x);
        float spot=valueNoise(q*48.+2.6*gradientNoise(q*19.));
        fiber=mix(fiber,vec3(.059,.018,.005),smoothstep(.84,.99,spot)*.92);
        fiber*=1.-.88*smoothstep(.34,.54,fleck)*smoothstep(.11,.32,u);
        float ao=clamp(.56+.78*m.x-.55*m.z,.044,1.);
        float diffuse=max(0.,dot(N,L));
        float fall=bell((p.x*.52+p.y+.12)*1.65);
        vec3 direct=vec3(1.,.84,.62)*(.65+2.25*light)*fall;
        vec3 lit=fiber*(vec3(.12,.19,.25)*ao+direct*(.16*ao+shadow*diffuse)*sqrt(ao));
        lit*=.04+.96*smoothstep(.034,.097,u+.013*fleck+.028*(m.y-.5));
        // Rolled pigmented edge at the aperture.
        lit+=vec3(.085,.034,.012)*bell((u-.022+.009*fleck)*82.)*(.22+m.y)*(.7-.6*d.x);
        lit*=1.-.96*smoothstep(.79,1.09,r+.022*fleck);
        c=mix(c,lit,smoothstep(-.009,.009,u+.009*fleck));
#if DEBUG_MODE == 2
        return N*.5+.5;
#elif DEBUG_MODE == 5
        return vec3(m.y);
#endif
    }
    c+=reflection(surface,phase,light);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 color=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 c=macroEye(uv,TAU_EYE*fract(iTime/3.));
        color+=.25*tonemapAgX(c*1.6);
    }
    fragColor=vec4(linearToSrgb(color),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
