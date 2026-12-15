#version 300 es
// vec4 splatClampFootprint(vec3 cov2D, float minVarPx, float maxVarPx, out float opacityScale) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-180-splatClampFootprint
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

// ---- shader-skills library: splat ----
// Eigenvalues (lambdaMax, lambdaMin) of a symmetric 2x2 covariance stored as vec3(xx, xy, yy). Uses the sum-of-squares discriminant to avoid catastrophic cancellation when eigenvalues are close.
vec2 splatEigenvalues2D(vec3 cov2D) {
    float mid = 0.5 * (cov2D.x + cov2D.z);
    float halfDiff = 0.5 * (cov2D.x - cov2D.z);
    float rad = sqrt(max(halfDiff * halfDiff + cov2D.y * cov2D.y, 0.0));
    return vec2(mid + rad, mid - rad);
}
// Validate that a projected 2x2 covariance has finite entries, strictly positive eigenvalues, and major variance at most `maxVarPx` (guarding against near-plane giant-quad blowups).
bool splatValidCov2D(vec3 cov2D, float maxVarPx) {
    if (isnan(cov2D.x) || isnan(cov2D.y) || isnan(cov2D.z) ||
        isinf(cov2D.x) || isinf(cov2D.y) || isinf(cov2D.z)) {
        return false;
    }
    vec2 lam = splatEigenvalues2D(cov2D);
    return lam.x > 0.0 && lam.y > 0.0 && lam.x <= maxVarPx;
}
// Clamp a projected 2D covariance (in px^2) with an isotropic low-pass variance `minVarPx`, returning vec4(invCovXX, invCovXY, invCovYY, radius3SigmaPx) and the energy-preserving `opacityScale` = sqrt(det(raw) / det(clamped)). Returns vec4(0) and opacityScale = 0 on invalid input.
vec4 splatClampFootprint(vec3 cov2D, float minVarPx, float maxVarPx, out float opacityScale) {
    opacityScale = 0.0;
    if (!splatValidCov2D(cov2D, maxVarPx)) return vec4(0.0);
    vec2 lamRaw = splatEigenvalues2D(cov2D);
    float vMin = max(minVarPx, 1e-6);
    vec3 covF = cov2D + vec3(vMin, 0.0, vMin);
    vec2 lamF = splatEigenvalues2D(covF);
    if (lamF.x > maxVarPx || lamF.y <= 0.0) return vec4(0.0);
    float detRaw = max(lamRaw.x * lamRaw.y, 0.0);
    float detF = max(lamF.x * lamF.y, 1e-12);
    opacityScale = clamp(sqrt(detRaw / detF), 0.0, 1.0);
    vec3 conic = vec3(covF.z, -covF.y, covF.x) / detF;
    if (isnan(conic.x) || isnan(conic.y) || isnan(conic.z) ||
        isinf(conic.x) || isinf(conic.y) || isinf(conic.z)) {
        opacityScale = 0.0;
        return vec4(0.0);
    }
    return vec4(conic, 3.0 * sqrt(max(lamF.x, 0.0)));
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
// Matins • suspended dew. Coordinates in pixels at 540p.
const float FILTER_VAR=.27;
float tau,scalePx;
float grain(vec2 d,vec2 axis,float along,float across){
    vec3 cov=vec3(1,0,1)*across*across+axis.xxy*axis.xyy*(along*along-across*across);
    float energy;
    vec4 f=splatClampFootprint(cov*scalePx*scalePx,FILTER_VAR,1.e6,energy);
    d*=scalePx;
    if(dot(d,d)>f.w*f.w)return 0.;
    return energy*exp(-.5*dot(f.xyz,d.xxy*d.xyy*vec3(1,2,1)));
}
float sq(float x){return x*x;}
vec3 sunTint=vec3(1.,.47,.118);
vec3 garden(vec2 p){
    vec2 s=p-vec2(-.56,.39);
    float v=fbm(p*2.5,4);
    vec3 col=vec3(.003,.022,.028)*exp(3.6*v+1.6*p.y);
    col+=sunTint*.37*exp(-6.*dot(s,s)+v*3.);
    for(int i=0;i<90;i++){
        vec3 h=hash32(vec2(i,111));
        vec2 pos=(h.xy-.5)*vec2(2.12,1.33);
        vec2 q=p-pos;
        float r=.018+.1*h.z;
        float d=length(q)/r;
        float hot=exp(-4.*sq(length(pos-vec2(-.53,.38))));
        vec3 light=mix(vec3(.012,.12,.15),sunTint*1.45,hot);
        col+=light*pow(hash12(vec2(i,8)),3.)*(1.-smoothstep(.86,1.1,d))*(.52+.37*d*d);
    }
    return col;
}
// Distant landscape seen through two water interfaces
vec3 valley(vec2 p,float aa){
    vec2 s=p-vec2(-.245,.185);
    float haze=exp(-9.*abs(p.y-.12));
    vec3 c=mix(vec3(.018,.091,.17),vec3(2.8,.84,.105),haze);
    c+=sunTint*(1.7*exp(-16.*dot(s,s))+32.*(1.-smoothstep(.036,.036+aa,length(s))));
    c*=1.+.45*fbm(p*vec2(4,23),4);
    for(int i=0;i<3;i++){
        float k=float(i);
        float x=p.x+17.*k;
        float ridge=.063-.177*k+.22*fbm(vec2(x*3.,7.),6);
        // Pine crowns with irregular tiers on the nearer slopes.
        float density=56.-20.*k;
        float z=x*density;
        vec2 h=hash22(vec2(floor(z),33));
        float treeH=(.6+2.6*h.x)/density;
        float base=.055-.177*k+.22*fbm(vec2((floor(z)+.5)*3./density,7.),4);
        float v=(p.y-base)/treeH;
        float crown=abs(fract(z)-.5);
        float tier=fract(v*7.+h.y);
        float width=.49*(1.-v)*(.63+.37*tier);
        float leaf=(crown-width)/density;
        float sdf=min(p.y-ridge,max(leaf,p.y-base-treeH));
        float fog=exp(-6.*abs(s.x)-3.*abs(p.y-.06));
        float facets=fbm(vec2(x*31.+p.y*9.,p.y*12.),4);
        vec3 rock=vec3(.052,.105,.165)*exp(-1.66*k+1.55*facets);
        rock+=sunTint*(.67+.38*facets)*fog*exp(-1.73*k);
        c=mix(c,rock,1.-smoothstep(-aa,aa,sdf));
    }
    return c;
}
float swing;
float wire(float x){return .21*x+.00076*x*x+swing+.022*x*sin(tau);}
float tilt(float x){return .21+.00152*x+.022*sin(tau);}
void sampleWater(inout vec3 col,vec2 p,float x,float r){
    float m=tilt(x);
    vec2 axis=normalize(vec2(1,m));
    vec2 q=p-vec2(x,wire(x));
    float aa=.44/scalePx;
    vec2 a=q/r;
    a+=vec2(.026*sin(tau-.7),.58);
    a.y*=.935;
    a.x*=1.+.076*a.y;
    float line=(p.y-wire(p.x))*normalize(vec2(1,tilt(p.x))).x/r;
    float l=length(a);
    float neck=exp(-abs(line)*12.);
    float edge=l-1.-.22*neck;
    if(edge*r>aa+2.)return;
    vec2 normal=a+vec2(-axis.y,axis.x)*clamp(line*65.,-1.,1.)*neck*.65*smoothstep(.67,1.,l);
    vec3 n=normalize(vec3(normal,sqrt(max(.0001,1.-sq(1.+edge)))));
    vec3 b=refract(vec3(0,0,-1),n,.75019);
    vec3 exitN=n-2.*dot(b,n)*b;
    vec3 ray=refract(b,-exitN,1.333);
    vec3 R=reflect(vec3(0,0,-1),n);
    float F=.021+.979*pow(max(0.,1.-n.z),5.);
    vec2 parallax=vec2(x*.00056+.017*sin(tau),.018*cos(tau));
    vec3 water=valley(ray.xy+parallax,min(.15,aa/r/max(.19,n.z)));
    vec3 reflected=valley(R.xy,.03)*(.16+.84*smoothstep(-.2,.7,R.z));
    water=mix(water,reflected,F);
    water*=.16+.84*smoothstep(.08,.39,n.z);
    water+=vec3(.32,.71,1)*.24*exp(-sq((edge+.035)*64.));
    water+=sunTint*1.4*exp(-sq((edge+.065)*37.)-sq((a.x-.47)*4.))*max(0.,-a.y);
    water*=1.-.68*exp(-sq(line*r/1.3));
    col=mix(col,water,1.-smoothstep(-aa,aa,edge*r));
}
// Integrate the curved silhouettes and miniaturized tree line separately
// from the EWA highlights so that they do not get filtered twice.
void bead(inout vec3 col,vec2 p,float x,float r){
    vec2 q=p-vec2(x,wire(x));
    if(abs(q.x)>1.6*r+5.||abs(q.y)>2.*r+5.)return;
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(i%2,i/2)-.5;
        vec3 pixel=col;
        sampleWater(pixel,p+.5*offset/scalePx,x,r);
        sum+=pixel;
    }
    col=.25*sum;
    vec2 glint=q-r*vec2(-.47+.018*sin(tau),.07);
    col+=vec3(16,13,8)*grain(glint,normalize(vec2(1,.63)),.032*r+.23,.01*r+.11);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    scalePx=iResolution.y/540.;
    tau=6.2831853*fract(iTime/3.);
    swing=10.*sin(tau)+1.6*sin(2.*tau);
    vec2 p=(fragCoord-.5*iResolution.xy)/scalePx;
    vec3 c=garden(p/540.+.006*vec2(sin(tau),cos(tau)));
    // Out-of-focus threads of the same web.
    for(int i=0;i<3;i++){
        float j=float(i);
        vec2 dir=normalize(vec2(1.,-.54+j*.32));
        vec2 b=vec2(dot(p,dir),dot(p,vec2(-dir.y,dir.x)));
        b.y-=.00054*b.x*b.x-288.+j*183.+6.*sin(tau+.52*j);
        float cell=floor(b.x/47.+.5);
        vec3 h=hash32(vec2(cell,76.+j));
        b.x-=47.*(cell+.45*(h.x-.5));
        float blur=4.+j*3.;
        c+=vec3(.62,.89,1.)*.095/blur*exp(-sq(b.y/blur));
        float rr=length(b)/blur;
        c+=mix(sunTint,vec3(.44,.75,1),smoothstep(-400.,90.,p.x))*
           (.28+.24*rr)*h.z*h.z*(1.-smoothstep(.76,1.2,rr));
    }
    vec2 u=normalize(vec2(1,tilt(p.x)));
    float y=(p.y-wire(p.x))*u.x;
    c+=vec3(.83,1.,.96)*grain(vec2(-u.y,u.x)*y,u,5.,.31);
    // Tiny condensate between the larger beads, bound to the moving silk.
    for(int neighbor=-1;neighbor<=1;neighbor++){
        float index=floor(p.x/6.+.5)+float(neighbor);
        vec2 rnd=hash22(vec2(index,29));
        float at=6.*(index+.41*(rnd.x-.5));
        c+=vec3(3,2.4,1.6)*rnd.y*grain(p-vec2(at,wire(at)),u,.66,.21);
    }
    for(int neighbor=-1;neighbor<=1;neighbor++){
        float id=floor(p.x/18.+.5)+float(neighbor);
        vec3 h=hash32(vec2(id,39));
        float x=18.*(id+.4*(h.x-.5));
        if(abs(x-95.)>133.&&abs(x+228.)>58.&&abs(x-325.)>31.)
            bead(c,p,x,.7+5.6*pow(h.y,3.));
    }
    bead(c,p,-228.,44.);
    bead(c,p,95.,106.);
    bead(c,p,325.,21.);
    fragColor=vec4(linearToSrgb(tonemapAgX(c*1.36))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
