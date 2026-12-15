#version 300 es
// float sdParabolaSegment(vec2 p, float w, float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-119-sdParabolaSegment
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

// ---- shader-skills library: sdf2d ----
// Parabolic arch: the region under y = h (1 - x^2 / w^2) and above y = 0, so half-width w at the base and height h. The closest point on the curve is the largest root of a depressed cubic, solved in closed form.
float sdParabolaSegment(vec2 p, float w, float h) {
    p.x = abs(p.x);
    float k = h / (w * w);   // curve y = h - k x^2
    // d/dx |p - (x, h - k x^2)|^2 = 0  <=>  x^3 + P x + Q = 0
    float P = (1.0 - 2.0 * k * (h - p.y)) / (2.0 * k * k);
    float Q = -p.x / (2.0 * k * k);
    float disc = 0.25 * Q * Q + P * P * P / 27.0;
    float x;
    if (disc >= 0.0) {
        float u = pow(-0.5 * Q + sqrt(disc), 1.0 / 3.0);   // Q <= 0, so no cancellation here
        float v = -P / (3.0 * max(u, 1e-20));
        x = -Q / max(u * u - u * v + v * v, 1e-30);         // = u + v, without cancelling u against v
    } else {
        float m = sqrt(-P / 3.0);
        x = 2.0 * m * cos(acos(clamp(-Q / (2.0 * m * m * m), -1.0, 1.0)) / 3.0);   // largest of three roots
    }
    // Q <= 0 means the squared distance falls from x = 0 up to the root, so clamping the root to the arc is exact
    x = clamp(x, 0.0, w);
    float d = min(length(p - vec2(x, h - k * x * x)), length(p - vec2(min(p.x, w), 0.0)));
    return (p.y > 0.0 && p.y < h - k * p.x * p.x) ? -d : d;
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Pelagia — one stroke in three seconds
// @render time=0.55
const float bellWidth=0.85, contraction=0.079;
const float bellHeight=0.79, lift=0.092;
const float cycle = 6.2831853;
float bellCurve(float x){return exp(-x*x);}
float cover(float d,float aa){return 1.0-smoothstep(-aa,aa,d);}
vec3 sea(vec2 uv,float t){
    vec2 q=uv+vec2(0.03*sin(t),0.02*cos(t));
    float light=exp(-1.3*length(q-vec2(0.6,1.32)));
    float rays=fbm(vec2(7.0*(q.x-0.45*q.y),q.y*0.45),4);
    vec3 c=vec3(0.001,0.006,0.014)+vec3(0.017,0.26,0.43)*light*(0.85+0.45*rays);
    for(int j=0;j<4;j++){
        float k=float(j);
        vec2 v=uv*(4.0+4.0*k)+vec2(sin(t+k),cos(t+k))*0.24;
        vec2 id=floor(v)+31.0*k;
        float r=hash12(id);
        float d=length(fract(v)-0.2-0.6*hash22(id));
        c+=vec3(0.45,0.94,1.0)*pow(r,8.0)*(0.065+k*0.037)*bellCurve(d/(0.085-0.021*k));
    }
    return c;
}
// Pigment islands in surface space. Different diameter and density per cell.
float islands(vec2 p,float scale){
    vec2 g=floor(p);
    float m=0.0;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 o=vec2(i,j);
        float r=hash12(g+o);
        vec2 v=fract(p)-o-0.15-0.7*hash22(g+o);
        m+=smoothstep(0.36,0.88,r)*cover(length(v)-(0.046+0.19*r*r)*scale,0.059);
    }
    return m;
}
vec3 medusa(vec2 p,float t,float aa,vec3 c){
    float w=bellWidth+contraction*cos(t);
    float h=bellHeight-lift*cos(t);
    float tilt=0.165;
    vec3 blue=vec3(0.16,0.73,1.0), gold=vec3(1.0,0.235,0.047);
    float x=p.x/w;
    float rim=sqrt(max(0.0,1.0-x*x));
    float rise=h*rim*rim;
    c+=blue*0.052*bellCurve(length(p-vec2(0.0,0.34))/0.7);
    c+=gold*0.43*bellCurve(length(p*vec2(0.85,1.6)-vec2(0.0,0.43))/0.36);
    // Rear edge seen through the cavity
    float back=p.y-tilt*rim;
    c+=blue*rim*(0.47*bellCurve(back/0.021)+0.18*bellCurve(back/0.09));
    for(int i=0;i<50;i++){
        float k=float(i), seed=hash12(vec2(k,13.0));
        float a=k*2.4;
        float s=-p.y-(tilt-0.038)*sin(a);
        float l=0.53+0.92*seed-0.46*abs(cos(a));
        float f=clamp(s/l,0.0,1.0);
        float u=cos(a)*(bellWidth+contraction*cos(t-3.0*s))*(1.0-0.52*f);
        u+=s*(0.099*sin(7.0*s-t+k)+0.029*sin(15.0*s-2.0*t+a)-0.33*s);
        float d=abs(p.x-u);
        float radius=(0.0013+0.005*seed)*(1.0-f);
        float defocus=aa+0.004*(1.0-sin(a));
        float thread=cover(d-radius,defocus)*min(1.0,radius/defocus);
        c+=mix(blue,gold,seed*seed)*(0.07*bellCurve(d/0.017)*(1.0-f)+1.1*thread)*smoothstep(-0.06,0.0,s)*cover(s-l,aa);
    }
    // Six oral arms, each a central cord and a stack of translucent ruffles
    for(int i=0;i<6;i++){
        float k=float(i);
        float s=0.23-p.y, l=1.15+0.27*sin(k*4.0);
        float f=clamp(s/l,0.0,1.0);
        float u=0.114*(k-2.5)*(0.76+0.45*f)-0.24*s*s+0.081*sin(k+6.0*s-t);
        float r=0.14*sqrt(1.0-f)*(0.82+0.18*sin(12.0*s+k-t));
        float v=p.x-u;
        if(abs(v)<2.1*r && s>0.0 && s<l){
            float fade=smoothstep(0.0,0.16,s)*smoothstep(0.0,0.06,l-s);
            float n=fbm(vec2(v*23.0+13.0*k,s*23.0),3);
            float wave=31.0*s+4.0*sin(6.0*s+k)+k;
            vec3 dye=mix(gold,blue,0.18+0.17*sin(k*1.4));
            c*=1.0-0.51*fade*bellCurve((v-0.33*r)/(r+0.008))*cover(abs(v)-1.55*r,0.5*r+0.00001);
            c=mix(c,dye*0.096,0.7*fade*cover(abs(v)-r*0.56,0.014));
            for(int j=0;j<4;j++){
                float b=float(j);
                float phase=(wave-t)*2.0+1.7*b+1.45*n+v*29.0;
                float fold=sin(phase);
                float edge=v-r*(0.64*cos(wave*0.5+b*1.5 + 0.31*sin(t-5.0*s))+0.27*fold+0.19*n);
                float d=abs(edge)-r*(0.32+0.12*cos(phase));
                float side=bellCurve((d+0.003)/0.006);
                float light=0.55+0.38*cos(phase)+0.26*n;
                vec3 tissue=dye*(0.052+1.48*light*light+0.45*side)+vec3(0.68,0.43,0.34)*side*light;
                c=mix(c,tissue,fade*0.61*cover(d,0.005));
            }
        }
    }
    // Project y = h(1-x^2-z^2) - tilt*z by completing the square.
    // Extend the SDF base to below the cavity to isolate the curved edge, then trim.
    float offset=0.5*tilt/h;
    float crown=h*(1.0+offset*offset);
    float base=h+tilt;
    float extent=crown+base;
    float curve=sdParabolaSegment(p+vec2(0.0,base),w*sqrt(extent/h),extent);
    float ang=acos(clamp(x,-1.0,1.0));
    float skirt=p.y+rim*(tilt+0.022*cos(24.0*ang)+0.008*sin(48.0*ang));
    float d=max(curve,-skirt);
    if(d>0.16) return c;
    float z0=sqrt(max(0.0,(rise-p.y)/h+offset*offset));
    float z=z0-offset;
    float r=length(vec2(x,z));
    float a=r<0.00001 ? 0.0 : atan(z,x);
    vec2 st=vec2(x,z);
    float n=fbm(st*13.0,4);
    float ribs=a*12.0+0.27*sin(8.0*r)+0.32*n;
    float rib=sin(ribs)*r;
    float groove=bellCurve(rib/0.077);
    float fine=bellCurve((abs(rib)-0.065)/0.017);
    float spots=islands(st*15.0+0.39*n,0.93)+0.55*islands(st*32.0+0.42*n,0.82);
    vec3 normal=normalize(vec3(2.0*h*x/w,1.0,2.0*h*z0/w)
        +0.24*sin(2.0*ribs)*vec3(z,0.0,-x)+0.10*n);
    vec3 key=normalize(vec3(-0.46,0.72,0.4));
    float diffuse=max(0.0,dot(normal,key));
    float fres=pow(1.0-clamp(normal.z,0.0,1.0),3.0);
    float spec=pow(max(0.0,dot(normal,normalize(key+vec3(0,0,1)))),78.0);
    float depth=max(0.0,-curve);
    // Inner amber lobes, set back from the transparent outer cap
    float inner=depth-0.112-0.012*n;
    float lobes=0.5+0.5*cos(a*8.0+0.5*n);
    float organ=bellCurve((inner-0.18+0.11*lobes)/0.142)*smoothstep(-0.02,0.06,inner)*smoothstep(0.02,0.22,skirt);
    vec3 tissue=gold*organ*(0.35+1.83*lobes+0.48*n)+gold*0.39*bellCurve(inner/0.016);
    // Diffuse light scattered through the stomach behind the clear skirt.
    vec2 gut=p/vec2(w,h)-vec2(0.0,0.21);
    float core=bellCurve(length(gut*vec2(2.65,5.1)));
    tissue+=gold*core*(0.84+0.6*lobes+0.45*n);
    // Branches diverge from the radial canals as they approach the lip.
    float split=smoothstep(0.4,1.0,r);
    float branches=abs(rib)-0.66*split-0.085*n;
    float capillary=bellCurve(branches/0.023)+0.45*bellCurve((branches+0.36*split)/0.018);
    float cells=fbm(st*54.0,3);
    tissue*=0.88+0.38*cells+0.18*sin(a*72.0+6.0*n);
    vec3 gel=blue*(0.012+0.09*diffuse+0.08*n+0.72*fres+0.33*groove+0.22*fine);
    gel+=blue*(capillary*0.49*split+0.24*cells*cells);
    gel+=vec3(0.62,0.91,1.0)*(spots*(0.36+1.58*diffuse)+spec*1.46);
    gel+=blue*(0.64*bellCurve((curve+0.019)/0.015)+0.48*bellCurve(skirt/0.041));
    float fringe=sin(ang*93.0+3.0*n);
    gel+=vec3(0.8,0.57,0.38)*(1.0+fringe)*bellCurve((skirt-0.016)/0.015);
    c=mix(c,c*vec3(0.6,0.51,0.44)*(1.0-0.64*core)+gel+tissue,cover(d,aa));
    return c+blue*(0.37*bellCurve(d/0.004)+0.09*bellCurve(d/0.045));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=cycle*fract(iTime/3.0);
    float a=0.79+0.035*sin(t);
    vec2 p=mat2(cos(a),sin(a),-sin(a),cos(a))*(uv-vec2(0.36,0.02));
    p.y+=0.06*sin(t);
    vec3 water=sea(uv,t);
    vec3 c=vec3(0.0);
    for(int j=0;j<4;j++){
        vec2 sub=vec2(float(j%2),float(j/2))-0.5;
        c+=0.25*tonemapAgXPunchy(medusa(p+sub/iResolution.y,t,1.15/iResolution.y,water));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
