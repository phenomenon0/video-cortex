#version 300 es
// float fbm(vec2 p, int octaves, float lacunarity, float persistence) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-043-fbm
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
// Rip line | basalt skerries, last light
// @render time=0.7
#define DEBUG_MODE 0 // 2 normals | 5 foam | 6 sunlight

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
const float TAU_RIP=6.283185307;
const float CHOP=0.57;
const vec3 SUN_RIP=vec3(-0.97,0.24,0.53);

float spur(vec2 p,vec2 c,vec2 size,float lean){
    p-=c;
    p.x+=lean*p.y;
    vec2 a=abs(p/size);
    return (1.0-max(max(a.x,a.y),0.73*(a.x+a.y)))*size.x;
}
// Jointed bedrock. Broad planes fracture into smaller plates.
float ridge(vec2 p){
    float d=spur(p,vec2(0.21,0.17),vec2(.216,.39),-.24);
    d=max(d,spur(p,vec2(-.14,-.36),vec2(.133,.185),-.43));
    d=max(d,spur(p,vec2(-.37,-.55),vec2(.063,.093),.21));
    d=max(d,spur(p,vec2(.5,.54),vec2(.088,.21),.48));
    d=max(d,spur(p,vec2(.53,-.16),vec2(.071,.104),-.24));
    d=max(d,spur(p,vec2(-.18,.31),vec2(.054,.088),-.3));
    return d;
}
float stone(vec2 p){
    float d=ridge(p);
    if(d<-.19)return d;
    float chip=fbm(p*8.2,5,2.05,.54);
    vec2 q=vec2(p.x-.37*p.y,p.y+.24*p.x);
    vec4 v=voronoi(q*vec2(9.,5.)+chip*.36,0.94);
    float joint=v.y-v.x;
    float base=d+.103*fbm(q*4.2,4,2.1,.53)+.042*chip;
    return min(base*1.47,.077+.38*base)-.045*v.x
           -.025*exp(-joint*14.)+.012*min(joint,.4);
}
float sunlight(vec2 p,float h){
    float shade=1.;
    float s=.009;
    for(int i=0;i<26;i++){
        vec2 at=p+SUN_RIP.xy*s;
        if(ridge(at)>-.15){
            float clearance=h+s*SUN_RIP.z-stone(at);
            shade=min(shade,smoothstep(-.004-.125*s,.004+.125*s,clearance));
        }
        s=s*1.082+.005;
    }
    return shade;
}
vec3 coast(vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec2 p=mat2(.91,.415,-.415,.91)*uv;
    float t=TAU_RIP*fract(iTime/3.);
    float px=2./iResolution.y;
    float h=stone(p);
    float grit=fbm(p*72.,3,1.95,.59);
    float bed=fbm(p*2.5,6,2.04,.49);
    float ripple=fbm(vec2(p.x*34.,p.y*4.)+bed,3,2.1,.5);
    float sandX=p.x-.71-.19*bed-.063*sin(3.*p.y);
    float surge=.156*sin(t+.65*p.y-.3*bed);
    vec2 q=p-vec2(surge,.031*cos(t+p.y));
    float bend=fbm(q*3.7,5,2.01,.51);
    vec2 drift=vec2(cos(t),sin(t));
    // Split the backwash around the two principal obstacles.
    vec2 eddy=p-vec2(.21,.17);
    vec2 side=p-vec2(-.14,-.36);
    vec2 flow=eddy*exp(-7.*dot(eddy,eddy))+side*exp(-16.*dot(side,side));
    vec2 r=q+vec2(.057*bend,.067*fbm(4.*q+8.,4,2.06,.53))+.026*drift
           +.52*cos(t-.6)*vec2(-flow.y,flow.x);
    float swirl=fbm(r*8.,5,2.01,CHOP);
    float bubbles=fbm((r+vec2(.012,-.018)*swirl)*32.,3,2.13,.62);
    float wash=surge-sandX+.066*swirl+.018*bubbles;
    float wet=smoothstep(-.01,.004,wash);
    float depth=max(0.,-sandX+.11*bed+.07*swirl);
    // A new crest travels shoreward each period, curling over the shoals.
    float phase=TAU_RIP*(p.x+.55-.18*bed-.12*bend)/1.34-t;
    float crest=sin(phase);
    float breaker=smoothstep(.12,.56,depth)*(1.-smoothstep(1.08,1.96,depth+.46*bed));
    float lip=exp(-(8.+3.*crest)*(1.-cos(phase)))*breaker;
    float wake=exp(-2.3*(1.-cos(phase+.72)))*breaker;
    float shoal=exp(-10.*max(0.,-h));
    float level=.018*wet*(.53+.6*lip+.21*swirl+.22*sin(t-1.));
    float sun=sunlight(p,max(h,level));
    vec3 sand=vec3(.85,.52,.264)*(.85+.19*bed+.22*grit+.036*ripple);
    float damp=1.-smoothstep(.15,.26,sandX+.024*ripple);
    // Fine dark mineral bands left by previous high-water lines.
    float tide=sandX+.024*ripple+.014*grit+.052*bed;
    float deposit=exp(-44.*abs(tide-.236))+.45*exp(-58.*abs(tide-.32));
    sand*= (1.-.54*damp)*(1.-deposit*(.19+.16*bed));
    float fleck=smoothstep(.44,.68,grit+.14*bed+.18*deposit);
    sand*=1.-.76*fleck;
    vec3 sea=mix(vec3(.009,.325,.292),vec3(.001,.016,.041),smoothstep(.41,2.26,depth+.4*bed+.13*crest));
    vec3 transmit=exp(-vec3(6.,3.,3.8)*max(0.,wash));
    vec3 col=mix(sea,sand,transmit);
    col*=1.+.37*swirl+.10*bubbles+.24*crest;
    // Submerged ledges follow the same joint direction as the exposed slabs.
    float reef=fbm(vec2(p.x-.37*p.y,p.y)*vec2(6.,3.)+.038*swirl,5,2.09,.62);
    col*=1.-.67*smoothstep(.09,.48,reef-.17*bed)*smoothstep(.2,.7,depth)*(1.-smoothstep(1.25,2.1,depth));
    col*=1.-.72*shoal*wet;
    col+=vec3(.006,.11,.082)*wake;
    col*=1.-.32*exp(-24.*abs(wash+.015));
    col+=vec3(.09,.11,.135)*damp*(1.-wet)*(.6+.32*ripple);
    // Wind facets and sky reflection.
    float wind=fbm(p*vec2(24.,10.)+drift*.58+swirl*.23,4,2.02,.55);
    float slope=wind+.32*bubbles+.16*crest;
    float gleam=exp(-2.3*pow(abs(uv.y-.34*uv.x-.35),2.));
    col+=vec3(.017,.039,.067)*(damp*.37+wet*(.52+.72*wind));
    col+=vec3(1.,.77,.49)*gleam*wet*(.14*smoothstep(.3,.68,slope)+3.2*smoothstep(.515,.86,slope));
    float lace=abs(swirl+.5*bubbles);
    float line=exp(-24.*abs(wash-.019));
    float rush=exp(-5.5*max(wash,0.));
    float foam=.72*line+.33*rush+.69*lip+.19*wake+.65*shoal+.44*swirl+.33*bubbles;
    foam+=.11*wind+.13*bend;
    foam+=.33*(1.-smoothstep(.022,.172,lace))*(rush+lip+shoal+.57*wake);
    float mask=smoothstep(.29,.62,foam)*clamp(rush*3.+lip+1.5*wake+3.*shoal,0.,1.)*wet;
    col*=1.-.31*mask*(1.-mask)*3.;
    col=mix(col,vec3(.89,.97,1.)*(1.02+.39*bubbles+.33*swirl+.13*wind),mask);
    col*=1.-.49*exp(-68.*abs(h-level));
    col*=mix(vec3(.19,.28,.42),vec3(1.12,1.03,.92),sun);
    vec3 n=vec3(0.,0.,1.);
    if(h>level-.004){
        vec2 e=vec2(px*.76,0.);
        n=normalize(vec3(stone(p-e)-stone(p+e),stone(p-e.yx)-stone(p+e.yx),2.*e.x));
        float key=max(0.,dot(n,normalize(SUN_RIP)));
        vec3 albedo=mix(vec3(.051,.045,.045),vec3(.36,.224,.127),smoothstep(.01,.14,h+.048*grit+.06*bed));
        float vein=fbm(vec2(p.x-.37*p.y,p.y)*vec2(37.,9.)+bed,3,2.21,.51);
        albedo*=.91+.56*grit+.57*vein;
        albedo+=vec3(.13,.116,.086)*smoothstep(.29,.53,vein+.18*grit);
        vec3 rock=albedo*(vec3(.18,.235,.31)*(.55+.45*n.z)+vec3(2.,1.53,1.04)*key*sun);
        rock+=vec3(.36,.29,.2)*sun*pow(max(0.,dot(n,normalize(normalize(SUN_RIP)+vec3(0.,0.,1.)))),22.)*exp(-21.*h);
        col=mix(col,rock,smoothstep(-.003,.003,h-level));
    }
    col*=1.-.084*dot(uv,uv);
    col=col/(.89+.34*col);
#if DEBUG_MODE == 2
    col=n*.5+.5;
#elif DEBUG_MODE == 5
    col=vec3(mask);
#elif DEBUG_MODE == 6
    col=vec3(sun);
#endif
    return max(col,vec3(0.));
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    // Rotated four-point pixel footprint for spray and wet mineral edges.
    vec2 d=vec2(.375,.125);
    vec2 b=vec2(-d.y,d.x);
    vec3 c=coast(fragCoord+d)+coast(fragCoord-d)
          +coast(fragCoord+b)+coast(fragCoord-b);
    fragColor=vec4(linearToSrgb(c*.25),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
