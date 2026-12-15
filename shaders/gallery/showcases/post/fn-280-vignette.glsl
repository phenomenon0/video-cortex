#version 300 es
// float vignette(vec2 uv, float focal) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/post/fn-280-vignette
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

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Last sun • silver tabby
// @render time=0.52
const float exposure = 1.25;
float fade(float a,float b,float x){return 1.0-smoothstep(a,b,x);}

// Trace the muscle strands from a variable pupil ellipse to a circular limbus.
vec3 stroma(vec2 p,float width){
    if(length(p/vec2(width,0.55))<=1.0 || length(p)>=1.0) return vec3(0.0015,0.002,0.002);
    float lo=0.0, hi=1.0;
    for(int j=0;j<10;j++){
        float mid=(lo+hi)*0.5;
        if(length(p/mix(vec2(width,0.55),vec2(1.0),mid))>1.0) lo=mid;
        else hi=mid;
    }
    float t=(hi+lo)*0.5;
    vec2 axis=p/mix(vec2(width,0.55),vec2(1.0),t);
    float w=fbm(p*12.0,4);
    float a=atan(axis.y,axis.x)+0.033*w;
    vec2 u=vec2(cos(a),sin(a));
    float rays=valueNoise(u*44.0+t*3.0);
    float fibers=valueNoise(u*143.0+t*7.0);
    float fold=t+0.09*rays+0.12*w;
    float pits=fbm(p*28.0,4);
    vec3 pigment=mix(vec3(0.49,0.215,0.038),vec3(0.29,0.078,0.012),
        fade(0.17,0.79,fold+0.4*pits));
    pigment*=exp2((rays-0.5)*3.1+(fibers-0.5)*1.65+2.6*pits);
    pigment*=1.0-0.7*exp(-42.0*abs(fold-0.42));
    pigment*=smoothstep(0.0,0.13,t)*fade(0.81,1.01,t+0.08*w);
    float crypt=abs(fold-0.33+0.1*pits);
    pigment*=1.0+1.6*exp(-60.0*crypt);
    pigment+=vec3(0.32,0.115,0.012)*exp(-55.0*abs(t-0.075))*rays;
    pigment*=smoothstep(0.0,0.025,t)*fade(0.94,1.0,t);
    return pigment+vec3(0.0015,0.002,0.002);
}

// Direction and bend belong to the root. Moving the camera cannot shear a hair.
vec3 coat(vec2 p,float edge){
    float tuft=fbm(p*vec2(4.0,8.0),4);
    vec3 dye=vec3(0.046,0.041,0.039);
    float blur=smoothstep(0.22,1.25,edge);
    vec3 pile=0.25*dye;
    for(int k=0;k<7;k++){
        vec2 offset=vec2(12.81,17.32)*float(k);
        vec2 q=p*13.0+offset;
        for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){
            vec2 id=floor(q)+vec2(x,y);
            vec2 h=hash22(id);
            vec2 root=(id+h-offset)/13.0;
            vec2 d=q-id-h;
            vec2 dir=normalize(vec2(0.65+abs(root.x),1.22*root.y-0.34*root.x)+
                0.38*(h-0.5)+0.28*sin(root.yx*7.0));
            float s=dot(d,dir)/(1.18+0.72*h.y);
            float b=abs(dot(d,vec2(-dir.y,dir.x))+0.24*s*s*(h.x-0.35));
            float size=0.05-0.018*s;
            float soft=0.041+0.098*blur;
            float strand=fade(-soft,soft,b-size)*fade(0.55,1.0,abs(s));
            float sheen=0.12+1.8*h.x*h.x+1.45*exp(-28.0*pow(abs(s-h.y+0.35),2.0));
            if(strand>0.0001){
                float stripe=abs(root.y-0.68*root.x+0.085*sin(root.x*6.0));
                float silver=smoothstep(0.08,0.39,stripe)*fade(1.08,1.65,length(root));
                silver=max(silver,0.54*smoothstep(0.0,1.0,sin(7.0*root.x+3.0*root.y)));
                vec3 fiber=mix(dye,vec3(0.85,0.79,0.69),silver);
                pile=mix(pile,fiber*sheen,strand*0.92);
            }
        }
    }

    vec3 key=vec3(2.45,1.27,0.52)*smoothstep(-0.17,1.2,p.y-0.65*p.x);
    return max(0.28,0.82+0.68*tuft)*pile*(key+vec3(0.13,0.20,0.29))*smoothstep(0.045,0.25,edge);
}

// Curved sky reflection broken by overhanging branches.
vec3 glass(vec3 r,float sun){
    vec2 q=r.xy/(1.24+r.z);
    float woods=fbm(q*9.0,6);
    float gap=smoothstep(-0.06,0.03,q.y-0.05+0.18*woods);
    gap*=fade(0.14,0.37,q.y+0.32*woods-0.18*q.x);
    float canopy=fbm(q*45.0,4)+woods*0.85;
    gap*=smoothstep(-0.28,0.07,canopy+0.12-abs(q.x)*0.36);
    // Two soft silhouettes crossing the reflected clearing.
    float branch=q.y-0.19-0.32*q.x-0.19*q.x*q.x+0.012*woods;
    gap*=smoothstep(0.002,0.012,abs(branch));
    gap*=smoothstep(0.0,0.007,abs(branch-0.55*(q.x+0.045))+max(0.0,q.x+0.045));
    vec2 d=q-vec2(-0.235,0.163);
    float rr=dot(d,d);
    vec3 sky=vec3(0.085,0.16,0.26)*(0.12+0.88*gap)*smoothstep(-0.15,0.22,r.y);
    vec3 light=vec3(1.0,0.64,0.29)*(0.004/(rr+0.002)+18.0*fade(0.013,0.024,sqrt(rr)));
    return sky+light*(0.18+gap)*sun;
}

vec3 photograph(vec2 uv,float phase,float focal){
    vec2 p=uv*(1.085+0.13/focal)+vec2(0.07,-0.01);
    p.y-=0.16*p.x;
    float sun=0.7+0.3*cos(phase-0.4);
    float fold=fbm(p*8.0,4);
    float pores=fbm(p*63.0,3);
    float y=p.y+0.092*p.x*p.x+0.035*cos(phase-0.62);
    float edge=sqrt(y*y+0.005)-0.745+(0.385+0.044*y)*p.x*p.x+0.021*fold+0.004*pores;
    vec3 col=vec3(0.0);
    if(edge<0.012){
        vec2 g=p-vec2(0.105*sin(phase),0.036*cos(phase));
        float radius=length(g);
        vec3 n=normalize(vec3(g,sqrt(max(0.04,1.75-dot(g,g)))));
        vec3 view=normalize(vec3(-uv,focal));
        vec3 r=reflect(-view,n);
        col=stroma(g*(0.92+0.08*radius),0.205-0.102*cos(phase-0.96));
        float beam=smoothstep(-0.43,0.62,g.x*0.69-g.y+0.11*fold);
        col*=0.11+sun*beam*(1.72+3.6*exp(-32.0*(radius-0.76)*(radius-0.76)));
        col+=glass(r,sun);
        col*=fade(-0.14-0.26*max(y,0.0),0.01,edge);
        // Wet meniscus follows the lower rim.
        float line=exp(-185.0*abs(edge+0.025+0.009*fold));
        col+=vec3(0.72,0.82,1.0)*line*fade(-0.62,0.0,y)*max(0.0,0.36+pores+fold);
    }
    if(edge>-0.012){
        float lip=edge+0.008*pores;
        float roll=exp(-980.0*(lip-0.042)*(lip-0.042));
        vec3 skin=vec3(0.068,0.039,0.032)*(0.55+0.42*pores+0.25*fold);
        skin+=vec3(0.21,0.23,0.26)*roll*max(0.0,0.29+0.52*pores+0.62*fold)*clamp(0.45-y,0.1,1.0);
        vec3 fur=coat(p,edge);
        vec3 lid=mix(skin,fur,smoothstep(0.042,0.15,lip+0.045*fold));
        col=mix(col,lid,smoothstep(-0.01,0.01,edge));
    }
    return max(col,vec3(0.0));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=6.2831853*mod(iTime,3.0)/3.0;
    // Lens in screen half-heights. Keep positive.
    float focal=1.85-0.75*cos(phase);
    vec3 sum=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 uv=(2.0*(fragCoord+aaOffset(i))-iResolution.xy)/iResolution.y;
        vec3 hdr=photograph(uv,phase,focal)*exposure;
        hdr*=vignette(uv,focal);
        sum+=tonemapAgX(hdr);
    }
    fragColor=vec4(linearToSrgb(sum*0.25)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
