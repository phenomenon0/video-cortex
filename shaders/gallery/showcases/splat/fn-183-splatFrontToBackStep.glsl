#version 300 es
// void splatFrontToBackStep(inout vec3 accumCol, inout float transmittance, vec3 radiance, float alpha) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-183-splatFrontToBackStep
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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}

// ---- shader-skills library: splat ----
// Evaluate the 2D elliptical Gaussian weight at `pixelOffsetPx = fragPx - centerPx` for `conic` = inv(cov2D). Smoothly tapers to 0 at 3 sigma (Mahalanobis^2 = 9) to avoid hard bounding-ellipse rings.
float splatEval2D(vec2 pixelOffsetPx, vec3 conic) {
    float q = conic.x * pixelOffsetPx.x * pixelOffsetPx.x
            + 2.0 * conic.y * pixelOffsetPx.x * pixelOffsetPx.y
            + conic.z * pixelOffsetPx.y * pixelOffsetPx.y;
    if (q < 0.0 || q >= 9.0) return 0.0;
    return exp(-0.5 * q) * (1.0 - smoothstep(6.25, 9.0, q));
}
// Accumulate one front-to-back alpha-blended splat contribution into radiance and transmittance.
void splatFrontToBackStep(inout vec3 accumCol, inout float transmittance, vec3 radiance, float alpha) {
    float a = clamp(alpha, 0.0, 1.0);
    accumCol += transmittance * a * radiance;
    transmittance *= (1.0 - a);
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
// The last breath | a match in a draught
// @render time=0.65
const float CYCLE = 6.283185307;
const float SOOT = 0.016; // peak opacity per smoke sample
const int SHEETS = 100;   // front to rear
float bell(float x){return exp(-x*x);}
float disc(vec2 p,float r,float blur){
    return 1.-smoothstep(r-blur,r+blur,length(p));
}

// Distant window and votive lights, thrown out of focus.
vec3 room(vec2 p,float t){
    vec3 c=vec3(.0017,.003,.005);
    float wash=bell(length((p-vec2(.96,.77))*vec2(.91,.69)));
    c+=vec3(.013,.052,.079)*wash*(.65+.34*sin(p.x*7.+p.y*1.3)+.3*fbm(p*2.,3));
    for(int i=0;i<22;i++){
        vec3 r=hash32(vec2(float(i),73));
        float side=i<11 ? -1.:1.;
        vec2 q=p-vec2(side*(.8+.98*r.x),-.52+.83*r.y+.34*r.x);
        float rad=.07+.21*r.z;
        vec3 hue=mix(vec3(.06,.17,.22),vec3(.97,.39,.095),step(.44,r.y));
        float flick=.87+.13*cos(t*2.+31.*r.z);
        c+=hue*flick*(.018+.19*pow(r.x,4.))*(disc(q,rad,.034)+.29*bell(length(q)/(.19+rad)));
    }
    return c*(1.-.44*smoothstep(1.,2.1,length(p)));
}

// Use screen-space relief for the bubbles of ash and the checks in the timber.
vec3 relief(float h,float pixel){
    return normalize(vec3(-dFdx(h),-dFdy(h),pixel));
}
vec3 matchstick(vec2 p,float t,float px,vec3 bg){
    vec2 q=mat2(.914,-.406,.406,.914)*p;
    float x=q.x;
    q.y-=.072*bell((x+.32)*3.);
    float y=q.y;
    float grain=fbm(q*vec2(7.,145.),4);
    float scar=fbm(q*vec2(12.,30.),4);
    float coal=smoothstep(-.92,-.73,x+.09*scar+.06*grain);
    float width=.105-.018*coal+.005*grain+.008*coal*scar;
    float sy=y/width;
    float edge=width-abs(y);
    float seam=.34+.035*grain;
    float face=smoothstep(seam-.05,seam+.06,sy);
    float cut=voronoiBorder(q*vec2(4.,23.)+.13*scar,1.).x;
    float crack=1.-smoothstep(.012,.085,cut);
    float woodHeight=.105*(.84-.41*abs(y/.105-.34)-.53*max(y/.105-.34,0.))
                    +.0006*grain+.0016*scar-.002*crack*coal;
    vec3 wn=relief(woodHeight,px);
    float wl=max(dot(wn,normalize(vec3(-.38,.88,.24))),0.);
    vec3 wood=mix(vec3(.52,.255,.091),vec3(.009,.009,.012),coal);
    wood*=max(.08,1.+grain*.95+scar*.4-crack*coal*.83);
    wood*=vec3(.26,.22,.18)+vec3(.67,.86,1.2)*(wl+.3*face);
    wood+=vec3(.036,.057,.08)*coal*wl*wl*(1.-crack)*max(.1,.71+scar+.64*grain);
    wood+=vec3(.085,.011,.001)*bell((x+.24)*5.)*(.8+.4*grain);
    // Slivers of heat still visible between split fibres near the bead.
    float check=bell((x+.32)*9.)*smoothstep(.1,.42,grain+.29*scar);
    wood+=vec3(.94,.073,.005)*check*(.7+.27*cos(t*2.+8.*x));
    wood*=.22+.78*smoothstep(.22,.43,-x+.05*y);
    vec3 c=mix(bg,wood,(1.-smoothstep(-.7*px,.7*px,-edge))*step(x,0.));

    // Pear-shaped bead with a broken silicate crust.
    vec2 b=vec2(x,y);
    float lumps=fbm(12.*b,4);
    float grit=fbm(89.*b,3);
    vec2 shell=vec2((x+.012)/.291,y/(.186+.086*clamp(x,-.3,.3)));
    float radius=length(shell)+.088*lumps+.032*scar+.021*grit;
    float z=sqrt(max(0.,1.-radius*radius));
    vec2 st=b*vec2(10.,14.)+vec2(.37*scar,.48*lumps)+.133*grit+.47*b*sin(20.*y);
    vec3 cell=voronoiBorder(st,1.);
    float minor=voronoiBorder(st*2.6+scar*.28,.98).x;
    float split=min(cell.x+.066*grit,minor*.81+.063+.115*lumps);
    float plate=smoothstep(.018,.13,split);
    float h=.19*z+.008*plate+.011*lumps+.002*grit;
    vec3 n=relief(h,px);
    vec3 key=normalize(vec3(-.14,.88,-.12));
    float light=max(dot(n,key),0.);
    float rim=pow(1.-z,2.);
    float ash=smoothstep(-.26,.45,lumps+.4*grit+.76*x);
    vec3 head=mix(vec3(.014,.012,.011),vec3(.32,.29,.255),ash);
    head*=vec3(.21,.23,.27)+vec3(.74,1.,1.32)*light;
    head*=max(.05,.84+.66*grit)*(.24+.76*plate);
    head+=vec3(.23,.39,.52)*(light*rim+.5*pow(max(dot(n,normalize(key+vec3(0,0,1))),0.),14.));
    float pulse=.5+.27*sin(t)+.23*sin(3.*t+.6);
    float fire=bell((x+.08)*5.)*(.69+.51*pulse+.17*sin(t*2.+19.*x+14.*y));
    float temp=fire*(.41-.69*lumps+.22*grit+.78*bell(max(0.,split)*14.)+.16*(1.-plate));
    head+=vec3(3.7*temp*temp,.34*pow(max(temp,0.),4.),.021*pow(max(temp,0.),6.));
    float aa=px*4.;
    c=mix(c,head,1.-smoothstep(1.-aa,1.+aa,radius));
    float dist=length(b+vec2(.09,0.));
    return c+vec3(1.,.084,.005)*(.078*bell(dist*3.74)+.015*bell(dist*1.72))*(.6+.56*pulse);
}

// Sample a rising folded curtain at fixed camera depths. Only rows within
// three vertical sigmas can contribute. The shear follows the local tangent.
vec3 plume(vec2 p,float t,vec3 bg){
    if(p.y<-.11)return bg;
    float y=max(p.y,0.);
    // Blend two upward-moving fields at zero weight on each reset.
    float phase=t/CYCLE;
    float other=fract(phase+.5);
    float blend=.5+.5*cos(t);
    vec2 flow=p*vec2(3.4,2.6)-vec2(.74,2.6)*phase;
    vec2 flow2=p*vec2(3.4,2.6)-vec2(.74,2.6)*other+5.;
    vec2 warp=vec2(fbm(flow,4),fbm(flow+8.3,4));
    warp=mix(warp,vec2(fbm(flow2,4),fbm(flow2+8.3,4)),blend);
    vec2 fine=mix(vec2(fbm(flow*3.+warp,4),fbm(flow*4.-warp,3)),
                  vec2(fbm(flow2*3.+warp,4),fbm(flow2*4.-warp,3)),blend);
    p+=y*(.123*warp+.036*fine);
    vec3 c=vec3(0);
    float T=1.;
    const float dy=.018;
    for(int j=0;j<SHEETS;j++){
        float z=(float(j)+.5)/float(SHEETS);
        float s=z*6.2831853;
        float seed=.096*sin(s)+.016*sin(3.*s)-.045*cos(2.*s);
        float row=floor(p.y/dy-z+.5);
        for(int i=-3;i<=3;i++){
            float h=(row+float(i)+z)*dy;
            if(h<-.05)continue;
            float a=4.7*h-t;
            float b=7.5*h-2.*t+2.4*s;
            float u=.43+.26*sin(a+.84*cos(s))+.184*sin(s+a)+.083*cos(b);
            float dx=u+h*(1.222*cos(a+.84*cos(s))+.865*cos(s+a)-.6225*sin(b));
            vec2 q=p-vec2(seed+h*u,h);
            q.x-=dx*q.y;
            float w=.009+.012*abs(h);
            float g=splatEval2D(q,vec3(1./(w*w),0.,1./(dy*dy)));
            float density=(.63+.29*cos(3.*s+a)+.08*sin(13.*s))*smoothstep(-.05,.025,h);
            float alpha=SOOT*g*density/(1.+.46*h);
            vec3 light=mix(vec3(.1,.22,.34),vec3(.8,1.45,1.93),z)
                      +vec3(2.6,.34,.024)*bell(6.*h);
            splatFrontToBackStep(c,T,light,alpha);
        }
    }
    return c+T*bg;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=CYCLE*(mod(iTime,3.)/3.);
    vec2 p=uv+vec2(.24,.313);
    vec3 bg=room(uv,t);
    vec3 c=vec3(0);
    float px=2./iResolution.y;
    // Rotated grid subpixel coverage for the hot fissures.
    for(int i=0;i<4;i++){
        vec2 offset=vec2(.125,.375);
        if(i==1||i==3)offset=vec2(-.375,.125);
        if(i>=2)offset=-offset;
        c+=.25*matchstick(p+px*offset,t,px,bg);
    }
    c=plume(p-vec2(-.116,.16),t,c);
    fragColor=vec4(linearToSrgb(tonemapAgX(max(c,vec3(0))))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
