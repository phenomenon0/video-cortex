#version 300 es
// float heightFog(vec3 ro, vec3 rd, float t, float a, float b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-253-heightFog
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

// ---- shader-skills library: volume ----
// Analytic height fog for density a * exp(-b * y) along the ray segment [0, t]. Thick near the ground, thin above. Returns the fog amount in [0,1].
float heightFog(vec3 ro, vec3 rd, float t, float a, float b) {
    if (a <= 0.0 || t <= 0.0) return 0.0;
    // Integrate from the denser end so the exponential in the ratio never grows.
    float rise = t * rd.y * b;
    float x = abs(rise);
    float mean = x < 0.01 ? 1.0 - x * (0.5 - x / 6.0) : (1.0 - exp(-x)) / x;
    float peak = a * exp(-ro.y * b - min(rise, 0.0));
    return 1.0 - exp(-peak * t * mean);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Cold hollow | first burner of the morning
// @render time=0.35
const float extinction=.143;
const float falloff=2.45;
const vec2 solar=vec2(-.72,.399);
const vec3 lightDir=vec3(-.888,.29,.357);
float phase;

float crags(vec2 p){
    vec2 v=p*vec2(1.28,.59);
    float h=valueNoise(v)*.80+.31*valueNoise(2.32*v+17.);
    v.x+=.13*valueNoise(v*4.);
    h+=.13*valueNoise(v*6.)+.064*valueNoise(v*13.);
    return h;
}
// A deeply cut central drainage winding between the shoulders.
float terrain(vec2 p){
    float bank=smoothstep(.16,1.94,abs(p.x+.32*sin(p.y*1.4))-.112*p.y);
    float h=crags(p);
    return -1.51+bank*(.74+.13*sin(p.y))+1.43*h+.022*p.y-.55*smoothstep(.2,1.7,p.x)*exp(-.08*p.y);
}
vec3 rock(vec3 p,float t){
    float e=.00065*t;
    vec2 d=vec2(e,0);
    float h=terrain(p.xz);
    vec3 n=normalize(vec3(h-terrain(p.xz+d),e,h-terrain(p.xz+d.yx)));
    vec2 tex=vec2(p.x+.46*p.z,p.y+.11*p.z);
    float chips=fbm(tex*vec2(38.,17.),4);
    // Fine gullies follow gravity. Bedding breaks up the cross slope.
    vec2 wall=vec2(p.x+.7*p.z+.032*chips,p.y);
    vec3 flutes=valueNoiseD(wall*vec2(54.,9.));
    vec3 fractures=valueNoiseD(tex*vec2(27.,68.));
    vec3 bump=vec3(flutes.y,.54*fractures.z,.6*flutes.y+.36*fractures.y);
    n=normalize(n+.36*(bump-n*dot(n,bump))/(1.+.06*t));
    float bed=p.y*41.+1.8*sin(p.x*3.+p.z)+2.5*chips;
    float strata=.56+.21*sin(bed)+.09*sin(3.7*bed)+.14*flutes.x;
    float shadow=1.;
    float s=.026;
    for(int j=0;j<13;j++){
        vec3 q=p+lightDir*s;
        shadow=min(shadow,clamp(12.*(q.y-terrain(q.xz)+.003)/s,0.,1.));
        s*=1.54;
    }
    vec3 albedo=mix(vec3(.082,.059,.054),vec3(.32,.206,.147),strata)*(.73+.68*chips+.29*fractures.x);
    float ao=.38+.62*smoothstep(-.45,.48,h-.5*(terrain(p.xz+.22)+terrain(p.xz-.22)));
    vec3 bounce=vec3(.047,.109,.22)*(.4+max(n.y,0.))*ao;
    return albedo*(bounce+vec3(3.5,1.63,.48)*shadow*max(0.,dot(n,lightDir)+.22*chips));
}
float valley(vec3 ro,vec3 rd,float end){
    if(rd.y>.061)return end;
    float t=1.0,prev=t;
    for(int i=0;i<420;i++){
        vec3 p=ro+t*rd;
        float h=p.y-terrain(p.xz);
        if(h<0.){
            for(int j=0;j<8;j++){
                float mid=.5*(prev+t);
                vec3 q=ro+rd*mid;
                if(q.y>terrain(q.xz))prev=mid;else t=mid;
            }
            return t;
        }
        prev=t;
        t+=max(.0025*t,min(.14,h*.142));
        if(t>=end)break;
    }
    return end;
}
vec3 morning(vec2 u){
    float r=length(u-solar);
    vec2 p=u*vec2(2.,9.);
    p.y+=.62*fbm(p*.57,4);
    float cloud=smoothstep(-.31,.37,fbm(p,7));
    vec3 sky=mix(vec3(2.6,.99,.31),vec3(.074,.21,.41),smoothstep(.23,.97,u.y+.14*cloud));
    sky*=.68+.55*cloud;
    return sky+vec3(1.,.54,.15)*(.082/(.006+r*r)+15.*(1.-smoothstep(.064,.069,r)));
}
// Surface of revolution with tangent conical skirt. Coordinates in envelope radii.
vec3 flight(vec2 q,inout float z){
    float y=q.y;
    float radius=y<-.55?1.197+.659*y:sqrt(max(0.,1.-y*y));
    float burn=smoothstep(-.35,.88,cos(phase-.82))*(.91+.09*sin(phase*11.));
    if(y< -1.61){
        float x=abs(q.x);
        float w=.097+.072*(y+1.8);
        if(x<w && y< -1.795 && y> -1.91){
            z=6.38;
            float weave=.73+.19*sin(352.*y)+.08*cos(212.*q.x);
            if(y> -1.816 || x>.082)weave=.22;
            return vec3(.31,.117,.03)*weave*(.28+smoothstep(.04,.09,-q.x));
        }
        if(y< -1.795 || x>.17)return vec3(0);
        // Pilot behind the rim and a shaded burner manifold.
        if(length(q-vec2(-.027,-1.75))<.018 ||
           length((q-vec2(-.028,-1.798))*vec2(1.,.67))<.031 ||
           (abs(y+1.696)<.018 && x<.041)){
            z=6.39;
            return vec3(.022,.013,.011)+burn*vec3(.28,.084,.01)*smoothstep(-1.76,-1.715,y);
        }
        float wire=abs(x-.083-.27*(y+1.79));
        if(wire<.006 || abs(x-.043-.46*(y+1.79))<.004 || (abs(y+1.703)<.011 && x<.11)){
            z=6.4;
            return vec3(.012,.008,.006);
        }
        float plume=(y+1.69)*11.;
        float core=abs(q.x+.006*sin(phase*17.+plume*4.));
        if(core<(.013+.034*plume)*burn && y> -1.698){
            z=6.4;
            return mix(vec3(.32,.59,1.8),vec3(14,4,.36),smoothstep(.12,.58,plume))*burn;
        }
        return vec3(0);
    }
    if(abs(q.x)>=radius)return vec3(0);
    float theta=asin(clamp(q.x/radius,-1.,1.));
    float panel=theta*4.456+.32+.055*sin(phase);
    float f=fract(panel)-.5;
    float id=floor(panel);
    float row=asin(clamp(max(y,-.55),-.99,1.))+1.197*min(y+.55,0.);
    float cut=row*6.2+.18*f*f+.012*sin(17.*f);
    float edge=abs(f);
    float seam=smoothstep(.437,.5,edge);
    float stitch=smoothstep(.452,.50,abs(fract(cut)-.5));
    float wrinkle=fbm(vec2(f*7.+id*31.,row*36.),3);
    float a=theta+.49*f+.76*f*f*f+.12*wrinkle;
    vec3 n=normalize(vec3(sin(a),max(-.659,y/max(radius,.01)),-cos(a)));
    z=6.4-.73*radius*cos(theta);
    float sun=dot(n,lightDir);
    float panelTint=hash12(vec2(id,floor(cut)));
    vec3 dye=vec3(.68,.027,.006);
    if(mod(id,7.)<2.)dye=vec3(.94,.57,.24);
    if(mod(id,7.)>5.5 || abs(mod(id,7.)-2.)<.1)dye=vec3(.93,.127,.008);
    if(cut< -6.)dye*=.31;
    if(y< -1.40 || y>.984)dye=vec3(.025,.021,.032);
    if(abs(y+1.395)<.008 || abs(y-.975)<.006)dye=vec3(.67,.24,.037);
    float thread=(1.-.65*seam)*(1.-.42*stitch)*(.83+.26*panelTint+.32*wrinkle);
    float trans=exp(-2.9*length(q-vec2(-.67,.29)));
    vec3 m=dye*(vec3(.079,.088,.164)+vec3(1.,.61,.32)*(5.*max(0.,sun)+3.4*trans));
    m+=vec3(.65,.27,.083)*pow(max(0.,sun),5.);
    m+=vec3(1.,.24,.014)*burn*exp(-3.4*length((q+vec2(.0,1.38))*vec2(1.7,1.)))*3.6*(y< -1.40?.095:1.);
    return thread*m;
}
vec3 capture(vec2 u){
    vec3 ro=vec3(0,1.4,0),rd=normalize(vec3(u.x,u.y-.18,4));
    float z=32.;
    vec2 q=(u-vec2(.55+.032*cos(phase),.271+.049*sin(phase-.94)))/.47;
    vec3 c=flight(q,z);
    float t=valley(ro,rd,z/rd.z);
    vec3 p=ro+rd*t;
    if(t<z/rd.z)c=rock(p,t);
    else if(z==32.)c=morning(u);
    float r=length(u-solar);
    vec2 cell=p.xz*(.72/(1.+.046*t))+vec2(.28*cos(phase),.14*sin(phase));
    float layer=fbm(cell,5);
    float a=extinction*exp(1.65*layer+.48*sin(phase+.8*cell.x+.21*cell.y));
    float fog=heightFog(ro,rd,t,a,falloff);
    vec3 air=vec3(.174,.274,.409)+vec3(1.,.46,.12)*(.39/(.11+r*r));
    if(t<32./rd.z)c=mix(c,air,smoothstep(11.,30.,t));
    c=mix(c,air,fog);
    c+=vec3(1.,.48,.17)*(.018/(r*r+.028));
    return c*1.27/(1.+.17*dot(u,u));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec2 u=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(i%2,i/2)-.5;
        c+=.25*tonemapAgX(capture(u+offset/iResolution.y));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
