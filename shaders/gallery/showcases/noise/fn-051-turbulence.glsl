#version 300 es
// float turbulence(vec3 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-051-turbulence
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
// Perlin's turbulence: fBm of |noise|. The absolute value folds every zero crossing into a sharp crease, at every scale.
float turbulence(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * abs(gradientNoise(p));
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);   // |2D gradient noise| <= sqrt(2)/2
}
float turbulence(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * min(abs(gradientNoise(p)), 1.0);
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader ----
// Coronal rain | narrowband study of an active region
// @render time=1.2
const float R = 4.25;
const float EXPOSURE = 1.0;
float gaussian(float x) { return exp(-x*x); }

// A fan of magnetic arches. x is arc length on the limb, y is altitude.
// Convert to flux coordinates, so the fine folds follow each strand.
float arcade(vec2 xy, float center, float span, float lift, float seed, float a) {
    vec2 q=vec2((xy.x-center-.17*xy.y)/span,xy.y/lift);
    float u=atan(max(.00001,q.y),q.x);
    float s=sin(u);
    float d=length(q)-1.;
    float window=1.-smoothstep(.51,.84,abs(d));
    if(window==0.) return 0.;
    float w=seed+3.*u-a;
    vec3 phase=vec3(cos(w),sin(w),seed);
    float bend=gradientNoise(vec3(3.*u,d*2.,seed)+.25*phase);
    d+=s*(.125*sin(2.*u+seed)+.045*sin(4.*u-a+seed)+.145*bend);
    d+=.015*gradientNoise(vec3(11.*u,6.*d,seed)+.45*phase);
    // Higher arcs splay apart near the apex.
    d/=.62+.58*s;
    float packet=2.*u-a+seed;
    float knots=turbulence(vec3(cos(packet),sin(packet),d*6.+seed)*1.65,5);
    float fold=turbulence(vec3(u*3.,d*11.,seed)+.35*phase,5);
    float fiber=turbulence(vec3(u*5.,d*51.,seed)+.24*phase,3);
    float core=gaussian((d+.24*(fold-.18))/.166);
    // Packets travel from the right foot to the left in one cycle.
    float rain=turbulence(vec3(cos(packet),sin(packet),seed+d*3.)*4.5,4);
    float emission=(.042+13.*knots*knots)*(.10+12.*fold*fold)*(.31+3.65*rain);
    return window*(core*emission*(.17+19.*fiber*fiber)+.12*gaussian(d/.34)*fold);
}
vec3 sun(vec2 p, float a) {
    vec2 pos=p+vec2(1.59,4.21);
    float h=length(pos)-R;
    float x=R*(atan(pos.x,pos.y)-.374);
    vec3 pulse=vec3(cos(a),sin(a),0.);
    vec2 q=vec2(x,h);
    float roots=gaussian((abs(x)-.79)/.21);
    float halo=exp(-3.8*abs(h));
    float light=.025*halo;
    float hot=0.;
    if(h>-.1){
        float rope=arcade(q,.0,.79,.85,1.4,a);
        rope+=.56*arcade(q,-.085,.68,.66,4.2,a);
        rope+=.28*arcade(q,-.46,.38,.43,6.3,a);
        rope+=.24*arcade(q,.97,.28,.32,3.4,a);
        float haze=turbulence(vec3(q*vec2(5.,3.),4.)+.22*pulse,6);
        light+=smoothstep(-.1,.02,h)*rope*1.7+smoothstep(-.1,.0,h)*halo*(.25+roots)*haze*haze*4.;
        hot+=smoothstep(-.1,.02,h)*rope*rope*.19;
        // Diffuse scattering around the two concentrated ribbons.
        light+=smoothstep(-.1,.0,h)*roots*.47*exp(-abs(h)*6.);
    }
    // Forest of short jets and bright flare ribbons at the footpoints.
    float jets=turbulence(vec3(107.*x+(sin(9.*x)*42.+27.*sin(x*22.+.3*sin(a)))*h,13.*h,7.)+.17*pulse,4);
    float rim=smoothstep(-.088,.0,h)*exp(-abs(h)*28./(.51+2.*jets+roots));
    light+=rim*(.13+13.*jets*jets)*(1.+3.*roots);
    hot+=rim*roots*1.4;
    if(h<0.){
        float z=sqrt(max(0.,-h*(2.*R+h)));
        vec3 surface=vec3(pos,z);
        float cells=turbulence(surface*3.+.11*pulse,5);
        float veins=turbulence(surface*14.+1.9*cells+.12*pulse,5);
        float grain=turbulence(surface*51.+.06*pulse,3);
        float disk=(.15+2.8*cells*cells)*(.28+11.*veins*veins)*(.6+2.7*grain);
        // Twisted fibrils around the two active regions on the near hemisphere.
        vec2 f=vec2(abs(x)-.79,z-.87);
        float radius=length(f);
        float swirl=2.8*exp(-2.5*radius);
        vec2 m=mat2(cos(swirl),sin(swirl),-sin(swirl),cos(swirl))*f;
        float fibrils=turbulence(vec3(38.*m.x,7.*m.y,8.)+.09*pulse,4);
        float activity=gaussian(radius/.65);
        float umbra=gaussian((radius+.09*(cells-.2))/.105);
        disk*=1.+activity*(5.*fibrils-.65);
        disk*=1.-.97*umbra;
        light+=smoothstep(0.,.017,-h)*disk*2.25;
        hot+=activity*gaussian((radius-.36)/.15)*veins*veins*4.;
    }
    vec3 energy=light*vec3(1.95,.28,.021)+hot*vec3(.55,.64,.41);
    return 1.-exp(-energy*EXPOSURE);
}
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    float a=6.2831853*fract(iTime/3.);
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 shift=vec2(float(i%2),float(i/2))*.5-.25;
        sum+=sun(1.08*(2.*(fragCoord+shift)-iResolution.xy)/iResolution.y,a);
    }
    fragColor=vec4(pow(max(sum*.25,vec3(0.)),vec3(.62)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
