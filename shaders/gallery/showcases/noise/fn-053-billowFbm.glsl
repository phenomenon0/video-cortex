#version 300 es
// float billowFbm(vec3 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-053-billowFbm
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
// Billowy multifractal: |noise| per octave makes puffy rounded lobes split by sharp creases (the inverse of ridgedFbm). Each octave is weighted by the previous one, so detail gathers on the lobes while the creases stay clean.
float billowFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = abs(gradientNoise(p) * 1.4);
        n = n * (2.0 - n);   // round the lobe tops, keep the creases sharp
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / max(norm, 1e-8);
}
float billowFbm(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = min(abs(gradientNoise(p)) * 1.4, 1.0);
        n = n * (2.0 - n);
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader ----
// CORONAL RAIN / false-colour solar limb study
// @render time=1.2
const float HEIGHT = 0.94;
const float FLOW = 4.3; // angular compression, higher = slower travel
const float RADIUS = 4.8;
const int SHEETS = 10;

float bell(float x) { return exp(-x*x); }

// Projected magnetic sheets. Tilt and fan-out vary with depth.
// Advect a periodic density along each strand while the field stays anchored.
float curtain(vec2 xy, float t, float k) {
    float seed=8.17*k+2.45;
    vec2 id=hash22(vec2(k,9.0));
    float y=xy.y;
    float x=xy.x - y*(0.29+0.48*(id.x-0.5)) + 0.065*sin(5.1*y+seed)*y;
    vec2 p=vec2(x/(0.81+0.11*(id.y-0.5)),y/(HEIGHT*(1.0-0.52*k/float(SHEETS))));
    float a=atan(max(0.0,p.y),p.x+0.00001);
    float d=length(p)-1.0;
    if(abs(d)>0.55) return 0.0;
    // Writhe at the apex, twist narrow bundles about each other.
    d+=0.066*sin(4.0*a+seed+0.34*sin(t))*y;
    d+=0.038*gradientNoise(vec3(xy*5.0,seed+0.14*cos(t)));
    d+=0.013*gradientNoise(vec3(xy*15.0,seed));
    float width=0.093+0.046*y;
    float phi=FLOW*a+t+seed+0.7*sin(d*16.0+seed);
    vec2 orbit=vec2(cos(phi),sin(phi));
    float knots=billowFbm(vec3(orbit*0.86,d*11.0+seed),5);
    float silk=billowFbm(vec3(a*1.7,d*43.0+seed,seed),3);
    float core=bell(d/width);
    float fall=bell((d-0.037*sin(a*6.0+seed))/0.012);
    return (0.08+knots*knots*5.0)*(core*(0.06+silk*silk*3.8)+0.57*fall);
}

vec3 observe(vec2 uv,float t) {
    vec2 q=mat2(0.96377,0.26673,-0.26673,0.96377)*uv;
    vec2 s=q+vec2(0.0,RADIUS+0.32);
    float h=length(s)-RADIUS;
    float u=RADIUS*atan(s.x,s.y);
    vec2 wind=vec2(cos(t),sin(t));
    float feet=abs(u+0.16)-0.82;
    float activity=bell(feet/0.23);
    float halo=bell(feet/0.47);
    // Spicule fans grow in clusters. Divergence changes along the limb.
    float tuft=billowFbm(vec3(u*5.1,h*3.0,0.72)+0.12*wind.xxy,4);
    float lean=0.6*gradientNoise(vec2(4.0*u,0.23))+0.13*sin(14.0*u+t);
    float jets=billowFbm(vec3((u+h*lean)*67.0,h*13.0,3.1)+0.18*wind.yxy,3);
    jets*=0.34+tuft;
    float edge=h-0.032*jets;
    float mask=1.0-smoothstep(-0.005,0.005,edge);
    float e=0.0;
    if(mask>0.0){
        float z=sqrt(max(0.0,-h*(2.0*RADIUS+h)+0.025));
        vec3 p=vec3(s,z);
        vec3 w=p+0.05*vec3(gradientNoise(p*6.0),gradientNoise(p*4.0+12.0),gradientNoise(p*5.0));
        float cloud=billowFbm(w*3.2+0.09*wind.xyx,5);
        float cells=billowFbm(w*28.0+0.12*wind.yxy,3);
        float fibrils=billowFbm(vec3(u*48.0+cloud*2.3,z*5.0,h*4.0),4);
        float plage=activity*bell(z/0.94)*(0.5+cloud);
        // Cool magnetic pore and radially combed penumbra on the near face.
        vec2 spot=vec2(u+0.38,(z-1.53)*0.83);
        float r=length(spot)+0.021*cloud;
        vec2 radial=spot/max(0.012,length(spot));
        float spokes=billowFbm(vec3(radial*10.0,r*6.0+cloud*0.33),3);
        float shade=0.73*bell(r/0.083)+(0.18+0.51*spokes)*bell(r/0.18);
        e=clamp(1.0-shade,0.08,1.0)*mask*(0.17+0.62*cloud+0.81*cells+0.35*fibrils+plage*(0.92+3.0*fibrils));
    }
    float plasma=0.0;
    if(h> -0.14){
        vec2 xy=vec2(u+0.16,h+0.045);
        for(int i=0;i<SHEETS;i++) {
            float depth=curtain(xy,t,float(i));
            plasma=plasma*exp(-0.085*depth)+depth;
        }
    }
    float fog=billowFbm(vec3(u*3.0,h*2.0,4.4)+0.12*wind.xyy,4);
    float veil=exp(-3.9*abs(h))*(0.13+fog*0.34+halo*0.45);
    float fringe=exp(-abs(edge)*(66.0-43.0*tuft))*(0.32+jets*2.5)*(0.5+activity);
    float flare=bell(feet/0.14)*bell(h/0.115)*(0.85+fog*2.6);
    e+=veil+fringe+flare+plasma*smoothstep(-0.10,0.09,h)*1.27;
    // A cooler ribbon seen against the bright core absorbs line emission.
    vec2 rope=vec2((u+0.16-h*0.38)*1.23,(h+0.04)*1.31);
    float lane=length(rope)-1.0+0.044*sin(u*9.0+t)*h;
    float strand=billowFbm(vec3(u*3.0,lane*39.0,2.2)+0.21*wind.xyy,3);
    e*=exp(-1.94*strand*bell(lane/0.083)*smoothstep(-0.02,0.3,h));
    // Compressed narrowband exposure, with yellow-white hot cores.
    vec3 c=1.0-exp(-vec3(1.34*e,0.38*e*sqrt(e),0.043*e*e));
    return c+vec3(0.014,0.007,0.023);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.0);
    vec3 col=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))-0.5;
        col+=0.25*observe(uv+offset/iResolution.y,t);
    }
    fragColor=vec4(col,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
