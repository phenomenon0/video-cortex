#version 300 es
// vec2 uintToUnit(uvec2 h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-017-uintToUnit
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Last rain | an autumn leaf in the canopy
// @render time=0.65
const int samples=32;
const float wind = 0.055;
const uint seed = 17u;
float bell(float x){ return exp(-x*x); }
vec2 pairAt(vec2 id,uint stream){
    uvec2 h=pcg3d(uvec3(uvec2(ivec2(id)),seed+stream)).xy;
    return uintToUnit(h);
}
// Distance difference between the two closest growing cells
float wall(vec2 p){
    vec2 ds=vec2(20.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=floor(p)+vec2(i,j);
        vec2 r=k+.09+.82*pairAt(k,3u)-p;
        float d=dot(r,r);
        ds=vec2(min(ds.x,d),min(ds.y,max(ds.x,d)));
    }
    return sqrt(ds.y)-sqrt(ds.x);
}
// Rounded vascular bundles. One side catches the sky, the other occludes the blade.
vec3 tissue(vec2 p){
    float f=fbm(p*3.4,6);
    float y=p.y+.235-.06*p.x*p.x+.013*sin(5.*p.x);
    float x=p.x-.82*abs(y)-.28*y*y+.04*f+.13*sign(y)+.09*sin(p.x*2.);
    float branch=(fract(x*1.64+.5)-.5)/2.36;
    vec2 q=vec2(x,y)+.026*vec2(f,fbm(p*8.,3));
    float lace=wall(q*vec2(9.,13.));
    float pores=wall(p*72.);
    float u=y/(.038-.009*p.x);
    float v=branch/(.014-.008*smoothstep(.0,1.2,abs(y)));
    float grain=valueNoise(vec2(p.x*24.,y*222.));
    float pigment=smoothstep(-.29,.47,f*.68+.29*p.x+.22*sin(p.x*3.+p.y*2.)+.09*pores);
    vec3 c=mix(vec3(.11,.003,.012),vec3(1.24,.145,.008),pigment);
    c=mix(c,vec3(1.6,.61,.045),smoothstep(.38,.86,f+.43*p.x));
    c*=.49+.55*valueNoise(p*124.)+.37*pores;
    c*=1.-.62*bell((v-.99)/.96);
    c+=vec3(.68,.24,.032)*smoothstep(.42,1.3,abs(u))*(.44*bell(lace/.076)+.11*bell(lace/.27));
    c=mix(c,vec3(.92,.31,.054)*(.43+.7*bell((v+.52)/.51)),.86*bell(v));
    c*=1.-.76*bell((u+1.25)/1.05);
    c=mix(c,vec3(1.,.39,.073)*(.28+.73*bell((u-.58)/.64))*(.55+.72*grain),1.-smoothstep(.67,1.24,abs(u)));
    c+=vec3(.43,.39,.28)*bell((u-.61)/.15)*grain;
    return c;
}
// xy in contact radii, z radius
vec3 beads(vec2 p,float scale,uint stream){
    vec2 k=floor(p*scale);
    vec2 s=pairAt(k,stream);
    float radius=(.023+.176*pow(pairAt(k,stream+1u).x,3.))/scale;
    // Reserve the complete shadow footprint, even at a cell boundary.
    float pad=max(.105,2.15*radius*scale);
    vec2 v=p-(k+mix(vec2(pad),vec2(1.-pad),s))/scale;
    return vec3(v/radius,radius);
}
// Accumulate all projected shadows independently of visibility.
void wet(inout vec3 c, inout vec3 visible,vec3 bead,vec2 sun){
    vec2 a=bead.xy;
    float size=smoothstep(.03,.3,bead.z);
    a.y*=1.+.095*size;
    a.x+=size*(.068*a.y*a.y+.035*sin(4.*a.y));
    float r=length(a);
    if(r>2.)return;
    float along=dot(sun,a);
    float side=dot(vec2(-sun.y,sun.x),a);
    float shade=length(vec2((along+.48)*.84,side));
    c*=1.-.79*(1.-smoothstep(.64,1.24,shade));
    c*=1.-.57*bell((r-1.)/.096);
    c*=1.+2.2*bell((shade-.68)/.089)*bell((along+1.27)/.32);
    if(r<1.)visible=vec3(a,bead.z);
}
vec3 rain(vec2 p,vec2 sun,inout vec3 c){
    vec3 b=vec3(0.);
    vec2 mainCenter=vec2(-.24,.17);
    wet(c,b,vec3((p-mainCenter)/.304,.304),sun);
    for(int i=0;i<2;i++){
        vec3 a=beads(p,i==0?1.58:5.1,11u+uint(i)*2u);
        vec2 center=p-a.xy*a.z;
        if(length(center-mainCenter)<.344+a.z)continue;
        if(i==1){
            vec3 parent=beads(center,1.58,11u);
            if(length(parent.xy)*parent.z<parent.z+a.z+.012)continue;
        }
        wet(c,b,a,sun);
    }
    return b;
}
// A bright opening framed by branches in the reflected hemisphere.
vec3 canopy(vec3 R,float t){
    vec2 q=1.45*R.xy/max(.48,1.+R.z)+vec2(.13*sin(t),.08*cos(t));
    float woods=fbm(q*4.,6);
    float gap=smoothstep(-.06,.06,.50-length((q-vec2(-.32,.57))*vec2(.76,1.18))+.81*woods);
    float twig=abs(q.y+.52*q.x-.39+.035*sin(q.x*9.)+.024*woods);
    gap*=smoothstep(.012,.032,twig);
    vec3 sky=mix(vec3(.015,.038,.042),vec3(3.7,7.3,10.9),gap);
    sky+=vec3(.15,.28,.48)*smoothstep(-.3,.44,R.y);
    sky+=vec3(1.,.63,.31)*smoothstep(.67,.95,-R.y);
    return sky;
}
vec3 scene(vec2 uv,float t,float footprint){
    vec2 p=mat2(.908,-.42,.42,.908)*uv;
    p.y+=wind*sin(t+.85*p.x)+.021*cos(2.*t+p.x);
    vec2 sun=normalize(vec2(-.61+.22*sin(t),.79));
    vec3 c=tissue(p);
    vec3 d=rain(p,sun,c);
    vec2 a=d.xy;
    float r=length(a);
    float along=dot(sun,a);
    float crossSun=dot(vec2(-sun.y,sun.x),a);
    // Water to air index ratio inverted for the incoming camera ray.
    if(d.z>0.){
        float z=sqrt(1.-r*r);
        vec3 n=normalize(vec3(a+z*z*vec2(.085*sin(t-.45),.056*cos(t)),z));
        vec3 R=reflect(vec3(0,0,-1),n);
        vec3 L=normalize(vec3(sun,.38+.18*sin(t)));
        vec3 ray=refract(vec3(0,0,-1),n, .7502);
        vec2 hit=p+d.z*.91*z*ray.xy/max(.1,-ray.z);
        c=tissue(hit)*(.19+.86*smoothstep(.01,.68,z))*(1.-.56*along);
        // Concentrate transmitted light on the tissue opposite the sun.
        float focus=length(vec2(along+.17,crossSun*.83));
        float arc=bell((focus-.64)/.058)*smoothstep(.01,.73,-along);
        c+=vec3(1.,.47,.09)*((arc*1.9+.73*bell((focus-.56)/.19)*smoothstep(.18,.7,-along))*(.14+1.8*c.r)*bell((crossSun-.12)/.59));
        float fresnel=.023+.977*pow(max(0.,1.-n.z),5.);
        vec3 sky=canopy(R,t);
        // Spread subpixel glints over the projected aperture.
        float spread=clamp(.50*footprint/d.z,0.,.86);
        sky=mix(sky,vec3(.38,.63,.87)*smoothstep(.05,.85,R.y),spread);
        float sunDist=length(R-L);
        sky+=vec3(1.,.89,.69)*((.9526*bell(sunDist/(.063+spread))/(.00397+spread*(.126+spread))+8.*bell(sunDist/.23))*(1.-spread));
        c*=.42+.58*smoothstep(.04,.45,z);
        c=mix(c,sky,fresnel);
        c+=vec3(.17,.25,.32)*bell((r-.86)/.046)*smoothstep(.31,.87,along)*valueNoise(15.*R);
        c+=(1.-spread)*vec3(.82,.93,1.)*bell((r-.954)/.016)*smoothstep(.37,.96,along);
    }
    float beam=.29+1.25*bell((p.x-.31*p.y+.25+.36*sin(t))/.94);
    return c*beam*exp(-.37*dot(uv,uv))+vec3(.001,.004,.008);
}
// Tilted focal plane through the main lens, fixed aperture pattern.

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float blur=.011*smoothstep(.30,1.22,abs(uv.y-.31*uv.x-.12));
    for(int i=0;i<samples;i++){
        float angle=2.399963*float(i);
        vec2 disk=vec2(cos(angle),sin(angle))*sqrt((float(i)+.5)/float(samples));
        vec2 q=uv+(1.22/iResolution.y+blur)*disk;
        sum+=tonemapACES(scene(q,6.2831853*fract(iTime/3.),blur+1./iResolution.y));
    }
    fragColor=vec4(linearToSrgb(sum/float(samples))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
