#version 300 es
// vec2 nullOrbitRate(vec2 state) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/relativity/fn-168-nullOrbitRate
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
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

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

// ---- shader-skills library: relativity ----
// Derivative of (u, du/dphi), where u = Schwarzschild radius / ray radius. phi is the orbital angle in radians.
vec2 nullOrbitRate(vec2 state) {
    return vec2(state.y, 1.5 * state.x * state.x - state.x);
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
// Afterlight • resolved stellar eclipse
const float OBSERVER = 15.0;
const float SCALE = 10.6; // half height of image plane in Schwarzschild radii
const float RADIUS = .155; // sine of angular radius on source sky

// Angle from local inward radial direction to asymptotic source (minus pi).
float deflect(float b){
    float u=1.0/OBSERVER;
    vec2 s=vec2(u,sqrt(max(0.0,1.0/(b*b)-u*u*(1.0-u))));
    const float h=.12;
    for(int i=0;i<108;i++){
        vec2 a=nullOrbitRate(s);
        vec2 k=nullOrbitRate(s+.5*h*a);
        vec2 l=nullOrbitRate(s+.5*h*k);
        vec2 z=s+h*(a+2.0*(k+l)+nullOrbitRate(s+h*l))/6.0;
        if(z.x<=0.0) return h*(float(i)+s.x/(s.x-z.x))-3.14159265;
        if(z.x>=1.0) break;
        s=z;
    }
    return 20.0;
}

// Background stars and the absorbing spine of a molecular cloud
vec3 cloud(vec3 ray,float b){
    // Stereographic chart keeps point sources round before deflection.
    vec2 p=mat2(.86,.51,-.51,.86)*ray.xy*2.0/max(.25,1.0+ray.z);
    float w=fbm(p*3.1+3.7,5);
    float lane=p.y-.27+.18*w;
    float dust=fbm(p*9.0+w*.46,7,2.13,.62);
    float veil=exp(-6.0*abs(lane))*exp(3.1*dust+1.8*w);
    vec3 nebula=vec3(.002,.006,.014)+vec3(.016,.055,.081)*veil;
    nebula*=.052+.948*smoothstep(.0,.17,abs(lane+.063+dust*.07));
    for(int i=0;i<3;i++){
        vec2 x=p*(36.0+float(i)*67.0);
        vec3 id=hash32(floor(x));
        float d=dot2(fract(x)-.18-.64*id.xy);
        float power=pow(id.z,14.0);
        nebula+=mix(vec3(.38,.66,1),vec3(1,.69,.36),id.y)
           *power*(.46+veil)*(.82*exp(-d*260.0)+.035*exp(-d*32.0));
    }
    // A handful of brighter blue-white giants with a scattering halo
    vec2 grid=p*14.0;
    vec3 seed=hash32(floor(grid));
    float dist=dot2(fract(grid)-.21-.58*seed.xy);
    nebula+=vec3(.65,.85,1)*pow(seed.z,9.0)
        *(9.0*exp(-3200.0*dist)+.32*exp(-283.0*dist)+.04*exp(-36.0*dist));
    return mix(vec3(.008,.015,.024),nebula,smoothstep(2.61,3.38,b)*smoothstep(-.73,-.35,ray.z));
}

// Projected nested magnetic arches in the local tangent frame of the limb
float eruption(vec2 q,vec2 pole,float size,float t){
    vec2 p=vec2(dot(q,vec2(pole.y,-pole.x)),dot(q,pole)-1.0)/size;
    p.x+=.37*p.y;
    p.y*=.81+.12*sin(t);
    float r=length(p);
    float f=fbm(p*4.0+.14*vec2(sin(t),cos(t)),4);
    float shell=r+.14*f;
    float stria=fbm(vec2(shell*21.0,p.x*2.0+sin(t)),4);
    return smoothstep(-.14,.06,p.y)*exp(-10.0*abs(shell-.78))*exp(3.1*stria);
}

vec3 furnace(vec2 q,float t,vec3 sky){
    float r=length(q);
    vec2 axis=q/max(r,.0001);
    float h=r-1.0;
    vec2 spin=vec2(cos(t),sin(t));
    float field=fbm(axis*6.0+.22*spin,5);
    float jets=fbm(axis*41.0+field*1.7-axis*h*4.0+.15*spin,4);
    float mist=exp(-abs(h)*6.3+field*2.65+jets*.72);
    float loop=eruption(q,vec2(-.6,.8),.39,t)+eruption(q,vec2(.8,-.6),.24,t+3.0);
    vec3 corona=vec3(1,.104,.009)*(.21*mist+3.4*loop+.55*exp(-47.0*abs(h)+jets*3.2));
    float mu=sqrt(max(0.0,1.0-r*r));
    vec3 n=vec3(q,mu);
    vec2 warp=vec2(fbm(n*4.0,4,2.0,.52),fbm(n*4.0+7.0,4,2.0,.52));
    vec2 x=q+.112*warp+.014*spin;
    float flux=fbm(x*5.0,4);
    float cells=fbm(x*16.0+flux*.55,3,2.05,.56);
    float light=(.14+1.05*mu)*exp(1.72*flux+1.39*cells);
    float spot=length(x-vec2(.37,.14))+.046*cells;
    light*=.035+.965*smoothstep(.067,.166,spot);
    vec3 surface=vec3(1,.135,.008)*light+vec3(.63,.39,.106)*light*light;
    return mix(surface,sky,smoothstep(-.008,.008,h))+corona;
}

vec3 eclipse(vec2 p,float t){
    float b=length(p)/sqrt(1.0-1.0/OBSERVER+dot(p,p)/(OBSERVER*OBSERVER));
    if(b<2.59) return vec3(0);
    float a=deflect(b);
    if(a>15.0) return vec3(0);
    vec3 ray=vec3(-normalize(p)*sin(a),cos(a));
    vec3 center=normalize(vec3(.218+.029*cos(t),.086+.065*sin(t),1));
    vec3 right=normalize(vec3(1,0,-center.x/center.z));
    vec2 q=vec2(dot(ray,right),dot(ray,cross(center,right)))/RADIUS;
    vec3 sky=cloud(ray,b);
    if(dot(ray,center)<.85) return sky;
    return mix(sky,furnace(q,t,sky),smoothstep(.85,.93,dot(ray,center))*smoothstep(2.61,2.69,b));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        vec2 uv=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 light=eclipse((uv+vec2(.19,.098))*SCALE,6.2831853*fract(iTime/3.0));
        col+=.25*tonemapAgX(light*1.5/(1.0+.27*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
