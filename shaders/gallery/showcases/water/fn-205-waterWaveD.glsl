#version 300 es
// vec4 waterWaveD(vec2 xz, float time, vec2 direction, float wavelength, float amplitude, float depth, float footprint) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-205-waterWaveD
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
// Momiji | last light on a forest pool
// @render time=1.2
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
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

// ---- shader-skills library: water ----
// Angular frequency sqrt(g*k*tanh(k*depth)) for finite-depth gravity waves. Nonpositive inputs are clamped.
float waterDispersion(float k, float depth, float gravity) {
    k = max(k,0.0);
    float e = exp(-2.0*k*max(depth,0.0));
    return sqrt(max(gravity,0.0)*k*(1.0-e)/(1.0+e));
}
// One sinusoidal wave: vec4(height, dh/dx, dh/dz, Laplacian). Direction is normalized internally; zero uses +X. wavelength > 0, amplitude in meters. footprint filters waves below 2-6 pixels; derivatives hold it constant.
vec4 waterWaveD(vec2 xz, float time, vec2 direction, float wavelength, float amplitude, float depth, float footprint) {
    float dl = length(direction);
    vec2 dir = dl>0.000001 ? direction/dl : vec2(1.0,0.0);
    float lengthM = max(wavelength,0.0001);
    float k = TAU/lengthM;
    float keep = smoothstep(2.0,6.0,lengthM/max(footprint,0.000001));
    float phase = k*dot(dir,xz)-waterDispersion(k,depth,9.81)*time;
    float h = amplitude*keep*sin(phase);
    return vec4(h, amplitude*keep*k*cos(phase)*dir, -k*k*h);
}
// Exact unpolarized dielectric Fresnel for a positive incident cosine and positive refractive indices. Returns 1 for total internal reflection. Caller chooses etaIncident/etaTransmitted for the ray's side.
float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) {
    float ci = clamp(abs(cosIncident),0.0,1.0);
    float ei = max(etaIncident,0.000001), et = max(etaTransmitted,0.000001);
    if (abs(ei-et)<0.0000001) return 0.0;
    float sinT2 = (ei*ei)/(et*et)*max(0.0,1.0-ci*ci);
    if (sinT2>=1.0) return 1.0;
    float ct = sqrt(max(0.0,1.0-sinT2));
    float rs = (ei*ci-et*ct)/max(ei*ci+et*ct,0.000001);
    float rp = (et*ci-ei*ct)/max(et*ci+ei*ct,0.000001);
    return clamp(0.5*(rs*rs+rp*rp),0.0,1.0);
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
const float span=0.143;
const float tilt=0.72;
const float sizeM=0.079;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec4 pool(vec2 p,float t,float px){
    vec4 w=vec4(0.);
    for(int i=0;i<14;i++){
        float f=float(i), l=.34*pow(.756,f), a=1.13+1.51*sin(f*4.22);
        float omega=waterDispersion(TAU/l,.12,9.81);
        float cycles=max(1.,floor(.5+omega*.064));
        w+=waterWaveD(p+vec2(.032,.107)*f,t*cycles*TAU/omega,vec2(cos(a),sin(a)),l,.0037*pow(.653,f),.12,px);
    }
    return w;
}
// Each lobe owns a curved midrib. Secondary ribs terminate at teeth.
vec4 blade(vec2 p,float detail){
    vec4 best=vec4(-5.);
    for(int i=-3;i<=3;i++){
        float j=float(i), b=abs(j);
        vec2 q=turn(.732*j+.065*sin(3.7*j))*p;
        float l=1.-.062*b*b+.067*sin(4.*j);
        float u=clamp(q.y/l,0.,1.);
        float x=q.x+.047*sin(u*4.)*sin(2.7*j+1.)+.009*sin(11.*u+j)*u;
        float width=.208*(1.-.112*b)*pow(max(.00001,sin(PI*pow(u,.695))),1.36);
        float cell=(q.y-.84*abs(x)+.009*sin(q.y*28.+j))*12.8+sign(x)*.23;
        float tooth=fract(cell);
        width*=.90+.065*sin(23.*u+j)+detail*.125*(tooth-smoothstep(.69,1.,tooth));
        float d=min(min(q.y+.024,l-q.y),width-abs(x));
        if(d>best.x)best=vec4(d,u,x,cell);
    }
    return best;
}
float stalk(vec2 q){
    float x=q.x-.15*q.y*q.y;
    return .011-.006*q.y-length(vec2(x,q.y-clamp(q.y,-.66,.035)));
}
float margin(vec2 q){return max(stalk(q),blade(q,0.).x);}
float fold(vec4 b){
    return abs(b.z)*(.32+.27*sin(b.y*7.))+.022*sin(13.*b.y+4.*b.z)
           +.00135*cos(TAU*(b.w+.19))+.029*smoothstep(.72,1.,b.y);
}
vec3 autumn(vec2 p,vec4 b,vec2 slope){
    float m=fbm(p*6.,5), fine=fbm(p*65.,3);
    float x=abs(b.z);
    float vein=abs(fract(b.w-.31+.12*fine)-.5);
    float gold=smoothstep(-.25,.55,-.015-.69*b.y+.78*m+.13*fine+.7*x);
    vec3 c=mix(vec3(.51,.006,.001),vec3(1.4,.44,.015),gold);
    float lattice=abs(fract(77.*x-.62*vein+.44*fine)-.5);
    float fibers=exp(-194.*x)+.48*exp(-19.*vein)+.13*exp(-12.*lattice);
    // Pigment loss at the margin and small colonies of leaf spot.
    vec2 site=p*27.;
    vec2 seed=hash22(floor(site));
    float lesion=length(fract(site)-.25-.5*seed)+.084*fine+.08*seed.x;
    float age=smoothstep(.86,.993,hash12(floor(site)+17.));
    c+=vec3(.36,.085,.005)*age*(1.-smoothstep(.13,.22,lesion));
    c*=1.-.91*age*(1.-smoothstep(.065,.14,lesion));
    c*=1.-.66*smoothstep(.02,.32,m+.34*fine)*exp(-53.*b.x);
    c*=.87+.49*m+.46*fine-.35*smoothstep(.32,.54,fine);
    c+=vec3(.74,.24,.023)*fibers;
    c+=vec3(.22,.066,.004)*exp(-175.*b.x);
    vec3 n=normalize(vec3(-slope+fine*.19,1.));
    float sun=max(0.,dot(n,normalize(vec3(-.85,.43,.46))));
    c*=.24+1.68*sun;
    c+=vec3(.28,.32,.35)*pow(max(dot(n,normalize(vec3(-.42,.03,1.))),0.),24.)*(.16+fine*.21);
    return c;
}
// Spherical cap optics, dark rim, transmitted focus and a reflected window.
vec3 bead(vec3 c,vec2 v,float rad){
    vec2 q=(turn(.71)*v)*vec2(1.,.81)/rad;
    float d=length(q);
    c*=1.-.62*exp(-2.*dot(q+vec2(-.42,.36),q+vec2(-.42,.36)));
    if(d<1.){
        float z=sqrt(max(0.,1.-d*d));
        float shine=length(q-vec2(-.42,.42));
        c*=.065+.52*z+2.65*exp(-9.*dot(q+vec2(-.33,.47),q+vec2(-.33,.47)));
        c+=vec3(.6,.78,.99)*(.34*smoothstep(.34,.81,q.y)+.25*pow(d,8.));
        c+=vec3(12.,10.,8.)*exp(-70.*shine*shine);
    }
    return c;
}
vec3 photograph(vec2 uv,float t){
    float proj=sqrt(1.-tilt*tilt)/tilt;
    float px=span/iResolution.y/tilt;
    vec2 screen=uv*span*.5/vec2(1.,tilt);
    vec2 p=screen;
    vec4 w;
    for(int j=0;j<3;j++){
        w=pool(p,t,px);
        p.y=screen.y-proj*w.x;
    }
    vec2 center=vec2(.026,-.019)+.003*vec2(sin(TAU*t),cos(TAU*t));
    vec4 ride=pool(center,t,px);
    mat2 rot=turn(-.71+.52*ride.y);
    // A compliant sheet follows the long waves while bridging short ripples.
    float plane=ride.x+dot(ride.yz,p-center);
    vec2 q=rot*(mix(p,screen-vec2(0.,proj*plane),.58)-center)/sizeM;
    vec2 dx=rot[0]*.005, dy=rot[1]*.005;
    vec4 b=blade(q,1.);
    float stem=stalk(q), d=max(stem,b.x);
    vec4 bx=blade(q+dx,1.),by=blade(q+dy,1.);
    float coast=margin(q);
    vec2 grad=vec2(margin(q+3.*dx)-margin(q-3.*dx),margin(q+3.*dy)-margin(q-3.*dy))/.03;
    grad/=max(1.,length(grad));
    // Contact slope decays over capillary length.
    vec2 slope=w.yz+.19*grad*exp(52.*min(coast,0.));
    vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
    vec3 eye=vec3(0.,tilt,-sqrt(1.-tilt*tilt));
    vec3 r=reflect(-eye,n);
    vec2 env=r.xy+p*2.78;
    float light=fbm(env*4.+.25,5);
    float glint=length(env-vec2(-.19,.82));
    float gap=smoothstep(-.09,.28,light);
    vec3 sky=mix(vec3(.018,.069,.09),vec3(.36,1.36,2.13),gap);
    sky+=vec3(17.,6.4,1.2)*exp(-23.*glint*glint)*gap*gap;
    sky+=vec3(220.,135.,47.)*exp(-720.*glint*glint)/(1.+abs(w.w)*px);
    // Distant pinholes in the canopy reflected in the finite wave footprint.
    float blur=.013+min(.019,abs(w.w)*px*.72)+.018*smoothstep(.035,.119,abs(p.y));
    for(int j=0;j<9;j++){
        vec2 delta=env-vec2(-.24,.79)-vec2(.43,.25)*(hash22(vec2(j,23))-.5);
        sky+=vec3(28.,15.,4.)*.00029/(blur*blur)*(1.-smoothstep(.3*blur,1.4*blur,length(delta)));
    }
    float shadow=smoothstep(-.085,.04,margin(q+rot*vec2(-.043,.05)));
    vec3 c=vec3(.002,.018,.019)*(.84+4.*w.x+.7*fbm(p*17.,3))*(1.-.87*shadow)
      +sky*fresnelDielectric(dot(n,eye),1.,1.333);
    c*=1.-.8*exp(72.*min(d,0.));
    if(d>-.006){
        vec2 relief=(vec2(fold(bx),fold(by))-fold(b))/.005;
        vec3 leaf=autumn(q,b,relief+w.yz);
        if(stem>b.x){
            float h=(q.x-.15*q.y*q.y)/(.011-.006*q.y);
            leaf=vec3(.46,.087,.009)*(.19+1.6*exp(-4.*(h+.52)*(h+.52)));
        }
        leaf=bead(leaf,q-vec2(-.068,.392),.056);
        leaf=bead(leaf,q-vec2(-.031,.481),.018);
        leaf=bead(leaf,q-vec2(.284,.255),.031);
        leaf=bead(leaf,q-vec2(-.428,.040),.024);
        leaf=bead(leaf,q-vec2(-.471,.055),.012);
        c=mix(c,leaf,smoothstep(-.003,.003,d));
    }
    c*=max(.18,1.28-.22*dot(uv,uv));
    if(DEBUG_MODE==2)c=n*.5+.5;
    return c/(.78+c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=turn(.46)*(vec2(i%2,i/2)-.5)*.55;
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        c+=photograph(uv,fract(iTime/3.))*.25;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
