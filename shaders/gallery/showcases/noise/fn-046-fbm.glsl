#version 300 es
// float fbm(vec3 p, int octaves, float lacunarity, float persistence) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-046-fbm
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
// Perijove | late afternoon over the South Tropical Zone
// @render time=1.2
#define DEBUG_MODE 0 // 5 cloud height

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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float cycle = 6.283185307;
const float radius = 3.32;
const float circulation = 0.94;
vec2 turn(vec2 v,float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a))*v;
}
vec2 eddy(vec2 p,vec2 c,float scale,float strength) {
    vec2 v=p-c;
    return c+turn(v,strength*exp(-dot(v,v)/(scale*scale)));
}
// Backtrace parcels along opposed jets and around the anticyclone.
vec3 parcels(vec2 q,float age,float seed) {
    float r=length(q);
    float ring=1.-smoothstep(.42,.94,r);
    vec2 v=turn(q,-age*circulation*ring);
    v.x+=age*(1.-ring)*.19*sin(7.*q.y+.5);
    v=eddy(v,vec2(-1.02,.18),.29,3.5);
    v=eddy(v,vec2(-1.53,.35),.21,-3.);
    v=eddy(v,vec2(.86,-.49),.21,3.);
    v=eddy(v,vec2(-.55,-.78),.24,-3.);
    v=eddy(v,vec2(-.19,.86),.17,3.);
    v=eddy(v,vec2(-.26,-.12),.13,2.4);
    v=eddy(v,vec2(.17,-.06),.16,-2.8);
    v=turn(v,4.2*exp(-2.8*dot(v,v)));
    vec3 p=vec3(v,1.27+.32*r+seed);
    float a=fbm(p*2.7,5,2.04,.46);
    float b=fbm(p*4.4+vec3(.9*a,-.5*a,2.),5,2.01,.48);
    p.xy+=.22*vec2(b,a);
    float streak=fbm(p*vec3(5.,19.,6.),4,2.01,.51);
    float tuft=fbm(vec3(turn(q,-age*.52*ring),2.1+seed)*24.+vec3(.5*b,1.3*a,0.),3,2.04,.54);
    return vec3(a+.45*b,b+.64*streak,tuft);
}
vec4 clouds(vec2 p,float t) {
    vec2 q=(p-vec2(.26,-.09))*vec2(.74,1.22);
    vec3 air=vec3(q,1.4+.034*sin(cycle*t));
    q+=.064*vec2(fbm(air*4.,4,2.04,.53),fbm(air*5.7,4,2.02,.5));
    q+=.028*vec2(sin(6.*q.y),sin(4.*q.x));
    float r=length(q);
    // Each window has zero value and slope when its parcel resets.
    float u=fract(t+.5);
    vec2 weights=.5+.5*cos(cycle*vec2(t,u)); // strongest at age zero
    vec3 flow=(parcels(q,t-.5,.63)*weights.y+parcels(q,u-.5,0.)*weights.x)/length(weights);
    float a=flow.x,b=flow.y,f=flow.z;
    // Cloud height and color follow the same deformed streamlines.
    float d=r+.095*a+.038*b+.009*f;
    float eye=1.-smoothstep(.45,.52,d);
    float deflect=.48*exp(-1.38*q.x*q.x)*tanh(q.y*5.)*exp(-1.45*q.y*q.y);
    float y=q.y-deflect+.26*a+.064*b+.013*f;
    float belt=.46+.24*sin(8.*y+.2)+.13*sin(22.*y)+.07*sin(51.*y+2.)+.66*b+.22*f;
    vec3 rust=vec3(.29,.103,.041), blue=vec3(.046,.089,.139);
    vec3 cream=vec3(1.,.86,.68);
    vec3 c=mix(blue,rust,smoothstep(.06,.41,belt+.24*sin(5.*y)));
    c=mix(c,cream,smoothstep(.25,.82,belt));
    float rim=exp(-48.*(d-.605)*(d-.605));
    c=mix(c,cream,rim*clamp(.84+.63*b+.32*f,0.,1.));
    float core=.47+1.15*b+.48*a+.21*f+.16*sin(43.*d+6.*a);
    vec3 storm=mix(vec3(.37,.02,.008),vec3(1.28,.285,.073),smoothstep(.04,.92,core));
    storm=mix(storm,cream,.48*smoothstep(.79,1.23,core));
    c=mix(c,storm,eye);
    float h=mix(.52*belt+.22*rim,.38+.32*core,eye)+.28*f+.09*a;
    // Convective towers break through where the lighter belts converge.
    float lift=smoothstep(.02,.44,b+.55*a+.19*f+.18*rim);
    float plume=smoothstep(-.06,.28,f+.14*a)*lift*(1.-.82*eye);
    h+=.33*plume;
    c=mix(c,vec3(1.29,1.19,1.08),.76*plume);
    return vec4(c*(.91+.31*f+.23*b),h);
}
// Compare cloud heights upstream at two distances for soft self-shadow.
vec3 shade(vec2 uv,float t) {
    vec2 xy=(uv+vec2(.55,1.74))/radius;
    float disc=1.-dot(xy,xy);
    float z=sqrt(max(.00001,disc));
    vec3 n=vec3(xy,z);
    vec2 p=vec2(uv.x,radius*dot(n.yz,vec2(.852,-.524)));
    vec4 deck=clouds(p,t);
    vec3 sun=normalize(vec3(-.94,.23,.63));
    float mu=dot(n,sun);
    vec3 tangent=sun-mu*n;
    vec2 stepSun=vec2(tangent.x,dot(tangent.yz,vec2(.852,-.524)));
    float nearH=clouds(p+.005*stepSun,t).a;
    float farH=clouds(p+.018*stepSun,t).a;
    float shadeFar=smoothstep(.01,.29,farH-deck.a-.52*max(0.,mu));
    float slope=clamp((deck.a-nearH)*1.45,-.36,.36);
    float direct=max(0.,mu+slope*smoothstep(.0,.33,mu))*(1.-.54*shadeFar);
    vec3 col=deck.rgb*(.032+1.46*direct)*mix(vec3(1.,.62,.41),vec3(1.,.98,.97),smoothstep(-.05,.52,mu));
    float haze=exp(-5.*z);
    col=mix(col,vec3(.26,.56,.94)*max(.08,mu+.47),haze);
    col*=smoothstep(-.001,.001,disc);
    col+=vec3(.12,.32,.6)*exp(-115.*abs(disc))*max(.08,mu+.42);
#if DEBUG_MODE == 5
    return vec3(deck.a);
#endif
    return col/(.85+.34*col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=turn(vec2(float(i%2),float(i/2))-.5,.45)*.55;
        vec2 uv=turn((2.*(fragCoord+offset)-iResolution.xy)/iResolution.y,.195);
        col+=.25*shade(uv,fract(iTime/3.));
    }
    fragColor=vec4(linearToSrgb(max(col,vec3(0.)))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
