#version 300 es
// vec3 atmosphereDensity(float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/atmosphere/fn-272-atmosphereDensity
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
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: atmosphere ----
// Densities (rayleigh, mie, ozone) at altitude h km above the ground.
vec3 atmosphereDensity(float h) {
    return vec3(exp(-h / 8.0), exp(-h / 1.2), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}
// Extinction per km for the given densities.
vec3 atmosphereExtinction(vec3 density) {
    const vec3 rayleigh = vec3(5.802, 13.558, 33.1) * 1e-3;
    const float mie = (3.996 + 4.40) * 1e-3;
    const vec3 ozone = vec3(0.650, 1.881, 0.085) * 1e-3;
    return rayleigh * density.x + mie * density.y + ozone * density.z;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Upper discharge • orbital telephoto, coordinates in km
// @render time=1.2
const float R = 6360.0;
// Vertical framing, then depth toward the camera of the primary storm.
const float SPAN = 193.0;
const float STORM = 555.0;
float sqrD(float x){return x*x;}
float bell(float x){return exp(-x*x);}
// Midpoint optical depth on both the view path and the path to the sun.
vec3 skyPath(vec2 p, float stopZ, out vec3 T) {
    vec3 sun=normalize(vec3(1.1,-.088,-1.));
    float z=sqrt(max(0.,sqrD(R+100.)-dot(p,p)));
    float ds=(z-stopZ)/48.;
    vec3 L=vec3(0); T=vec3(1);
    for(int i=0;i<48;i++){
        vec3 q=vec3(p,z-(float(i)+.5)*ds);
        float h=length(q)-R;
        vec3 rho=atmosphereDensity(max(h,0.));
        vec3 tau=atmosphereExtinction(rho)*ds;
        float b=dot(q,sun);
        float dl=(sqrt(max(0.,b*b+sqrD(R+100.)-dot(q,q)))-b)/14.;
        vec3 col=vec3(0);
        for(int j=0;j<14;j++){
            float alt=length(q+sun*((float(j)+.5)*dl))-R;
            col+=atmosphereDensity(max(0.,alt));
        }
        float clearance=length(q-sun*min(b,0.))-R;
        vec3 light=exp(-atmosphereExtinction(col)*dl)*smoothstep(-2.,2.,clearance);
        vec3 scatter=vec3(.0058,.01356,.0331)*rho.x+.004*rho.y;
        L+=T*exp(-.5*tau)*scatter*ds*(light*6.+vec3(.008,.018,.05));
        T*=exp(-tau);
    }
    return L;
}
vec3 heavens(vec2 p){
    vec2 id=floor(p/5.);
    vec2 d=fract(p/5.)-.15-.7*hash22(id);
    float s=pow(hash12(id+89.),45.);
    float rad=dot(d,d);
    return vec3(.002,.004,.009)+mix(vec3(.44,.68,1.),vec3(1.,.76,.56),hash12(id))
          *s*(exp(-rad*365.)+.022*exp(-rad*30.));
}
// Rounded convective heads rise through a lower, sheared deck.
float head(vec3 q){
    vec2 x=q.xz;
    float field=fbm(x*.014,3);
    float up=exp(-length((x-vec2(-56.,STORM))/44.));
    float crest=3.0+9.*up+21.*field;
    vec3 a=q*.121;
    float n=valueNoise(a)+.54*valueNoise(a*2.13)+.29*valueNoise(a*4.47)+.16*valueNoise(a*9.2);
    return crest-abs(q.y-6.)*1.12+4.6*(n-1.)-3.;
}
float strike(float a,float t,float width){
    return bell(sin(.5*(a-t))*2./width);
}
vec3 weather(vec2 p,float flash,float echo){
    float g=dot(p,p);
    float z=sqrt(max(0.,sqrD(R+20.)-g));
    float end=sqrt(max(0.,sqrD(R+1.)-g));
    float stepZ=min(1.9,(z-end)/128.);
    // Keep strata registered to the world, including along the tangent.
    z=floor(z/stepZ)*stepZ;
    vec3 sum=vec3(0.);
    float tr=1.;
    for(int i=0;i<128;i++){
        float t=z-(float(i)+.5)*stepZ;
        vec3 q=vec3(p.x,length(vec3(p,t))-R,t);
        float n=head(q);
        if(n<0.)continue;
        float alpha=1.-exp(-smoothstep(0.,2.7,n)*stepZ*.56);
        float shadow=head(q+vec3(1.4,1.3,-.9));
        float sun=exp(-max(0.,shadow)*1.2);
        float occlusion=exp(-.34*n);
        vec3 ambient=vec3(.004,.011,.028)*occlusion+vec3(.055,.11,.165)*sun*occlusion;
        float dist=length(q-vec3(-56.,8.,STORM));
        float farDist=length(q-vec3(93.,7.,732.));
        float fire=flash*exp(-dist*.065)+echo*.65*exp(-farDist*.075);
        vec3 light=vec3(.42,.6,1.)*fire*(8.+19.*occlusion);
        sum+=tr*alpha*(ambient+light);
        tr*=1.-alpha;
        if(tr<.006)break;
    }
    // Gaps in the lower deck expose a network of coastal settlements.
    vec2 land=vec2(p.x,end);
    float coast=fbm(land*.008,6);
    float hubs=fbm(land*.033,5);
    float roads=bell(gradientNoise(land*.16)*14.);
    float pop=exp(-abs(coast)*17.)*smoothstep(.01,.32,hubs)*smoothstep(165.,680.,end);
    float lamps=pop*(.18+.74*roads+1.4*pow(valueNoise(land*.91),6.));
    return sum+tr*(vec3(.002,.006,.013)+vec3(2.,.94,.32)*lamps);
}
// Individually delayed heads, then forked descending tendrils.
vec3 jelly(vec2 p,float a){
    vec3 c=vec3(0);
    for(int i=0;i<14;i++){
        vec2 r=hash22(vec2(i,43));
        float dx=(r.x-.5)*50.;
        float y=p.y-76.+r.y*19.+.38*abs(dx);
        float x=p.x-dx-.13*y*(r.y-.5);
        float age=a-1.82-.013*abs(dx)-.34*r.y;
        float pulse=strike(age,.58,.89)*smoothstep(-.22,.13,age);
        float reach=1.-smoothstep(2.,9.,abs(y)-max(0.,age)*67.);
        float seed=float(i)*9.;
        float wob=fbm(vec2(.19*y,seed),4);
        float offset=x-1.18*wob;
        float tuft=bell(offset/(1.3+.09*max(y,0.)))*bell((y-4.)/9.);
        float hot=bell(offset/.51)*bell(y/6.);
        float threads=0.;
        for(int j=0;j<5;j++){
            float f=float(j)-2.;
            float fork=max(0.,abs(y)-1.-r.y*8.);
            float bent=fbm(vec2(y*.31,seed+f+8.),4);
            float d=offset-fork*(.14*f+.013*dx)-min(1.,fork*.25)*bent*3.;
            threads+=(bell(d/.26)+.12*bell(d/1.1))*bell(y/(9.+21.*hash12(vec2(i,j))));
        }
        vec3 red=vec3(1.,.009,.022);
        vec3 tint=mix(vec3(.24,.12,1.),red,smoothstep(36.,56.,p.y));
        c+=pulse*reach*(red*(.41*tuft+.8*hot+.105*bell(x/7.)*bell(y/13.))
              +tint*threads*.76);
    }
    return c*smoothstep(23.,38.,p.y)*(1.-smoothstep(82.,95.,p.y));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float a=6.2831853*mod(iTime,3.)/3.;
    float flash=.035+strike(a,1.79,.45)+.44*strike(a,2.57,.44);
    float echo=.018+strike(a,4.91,.54);
    vec2 uv=(fragCoord-.5*iResolution.xy)/iResolution.y;
    vec2 p=mat2(.9677,.252,-.252,.9677)*uv*SPAN+vec2(0.,R+9.);
    float h=length(p)-R;
    float z=sqrt(max(0.,sqrD(R+10.)-dot(p,p)));
    float horizon=smoothstep(-3.,13.,h);
    vec3 T;
    vec3 c=skyPath(p,mix(z,-sqrt(max(0.,sqrD(R+100.)-dot(p,p))),horizon),T);
    vec3 back=heavens(p);
    if(h<13.)back=mix(weather(p,flash,echo),back,horizon);
    c+=T*back;
    vec2 loc=vec2(p.x+56.,length(vec3(p,STORM))-R);
    if(abs(loc.x)<72.&&loc.y>20.) c+=jelly(loc,a)*(1.-smoothstep(5.45,6.25,a));
    c+=vec3(.12,.22,.65)*flash*bell(loc.x/39.)*bell((loc.y-10.)/13.);
    c+=vec3(.07,.12,.36)*echo*bell((p.x-93.)/40.)*bell((length(vec3(p,732.))-R-9.)/12.);
    c*=max(.2,1.-.41*dot(uv,uv));
    fragColor=vec4(linearToSrgb(tonemapAgXPunchy(c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
