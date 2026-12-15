#version 300 es
// float sdHeart(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-113-sdHeart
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

// ---- shader-skills library: sdf2d ----
// Heart with its bottom tip at the origin, about 1 unit tall.
float sdHeart(vec2 p) {
    p.x = abs(p.x);
    if (p.y + p.x > 1.0) return sqrt(dot2(p - vec2(0.25, 0.75))) - 0.35355339;
    return sqrt(min(dot2(p - vec2(0.0, 1.0)), dot2(p - 0.5 * max(p.x + p.y, 0.0)))) * sign(p.x - p.y);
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
// Rain break | Oxalis, at the forest edge
// @render time=1.2
const float WIND=.082;
const float EXPOSURE=1.25;
mat2 turn(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float bell(float x){return exp(-x*x);}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}

// Two out-of-focus planes, punctuated by sun through gaps in the canopy.
vec3 grove(vec2 p,float t){
    vec2 q=p+.025*vec2(sin(t),cos(t));
    float f=fbm(q*1.38,3);
    float sun=bell(length((q-vec2(-1.38,.99))*vec2(.85,1.1)));
    vec3 c=mix(vec3(.002,.009,.013),vec3(.019,.094,.079),smoothstep(-.42,.46,f+.12*q.y));
    c+=vec3(.69,.52,.12)*sun*(.69+f);
    for(int i=0;i<64;i++){
        float j=float(i);
        vec2 h=hash22(vec2(j,7));
        vec2 z=q-(h-.5)*vec2(4.,2.6)-.016*sin(t+h*7.);
        float r=length(z)/(.018+.16*hash12(vec2(j,34)));
        c+=mix(vec3(.19,.45,.38),vec3(1.,.79,.35),sun+.18)*
            (.026+2.9*sun*sun+.064*h.y)*hash12(vec2(j,27))*
            (1.-smoothstep(.71,1.29,r)+.12*bell((r-.9)*9.));
    }
    for(int i=0;i<8;i++){
        float j=float(i);
        vec2 v=turn(j*2.4)*(q-vec2(1.31,-.97)+.045*sin(t+j));
        float d=sdHeart(v*vec2(1.25,1.04));
        c=mix(c,vec3(.005,.034,.027)*(.6+.4*sin(j)+.25*tanh(v.x*8.)),cover(d,.16)*.8);
    }
    return c;
}

// Growth coordinates. Secondary veins radiate from the midrib and curl into the margin.
float branch(vec2 p){
    float x=abs(p.x);
    return .19*sin(18.*p.y-9.*x)+8.5*((p.y-.29*x)/(1.+.75*x)-.22*x*x)+.135*gradientNoise(p*12.);
}
float heightAt(vec2 p,float fold,float v){
    float x=sqrt(p.x*p.x+.00016);
    return fold*x-.47*x*x+.15*p.y*p.y-.17*p.y+.094*p.x*p.y
        +.012*sin(13.*p.y+4.*p.x)*x+.0028*cos(6.283*v)*smoothstep(0.,.16,x)
        +.012*bell(p.x/.014);
}
vec3 tissue(vec2 p,float seed){
    float x=abs(p.x), v=branch(p);
    float w=fract(v+.5)-.5;
    float u=fract(27.*x+2.*w+.27*gradientNoise(p*31.)+.5)-.5;
    vec4 cells=voronoi(vec2(x*28.+.64*v,v*3.53)+.4*gradientNoise(p*31.),.89);
    float small=bell((cells.y-cells.x)*8.)+.45*bell(u*11.)*bell(w*2.7);
    float stain=hash12(cells.zw+seed)-.5;
    float f=fbm(p*9.+seed,4);
    float fleck=gradientNoise(p*105.);
    float stripe=bell((p.y-.61+.51*x-.064*f)*12.);
    vec3 pigment=mix(vec3(.034,.155,.035),vec3(.29,.47,.041),
        clamp(.21+.61*p.y+.58*f+.23*fleck+.4*stripe+.14*stain,0.,1.));
    pigment*=1.-.39*bell((p.y-.52+.51*x-.047*f)*18.);
    float vein=bell(w*(15.+20.*x))*(1.-smoothstep(.22,.62,x));
    return pigment*(1.+.47*vein+.235*small+.11*f)+vec3(.26,.25,.041)*
        (bell(p.x/(.004+.007*(1.-p.y)))+.31*vein);
}
void bead(inout vec3 nearest,vec2 q,vec2 center,float r){
    vec2 s=(q-center)/r;
    s*=1.+.059*gradientNoise(s*1.6+center*42.);
    if(dot(s,s)<dot(nearest.xy,nearest.xy))nearest=vec3(s,r);
}
vec3 blade(vec2 p,float d,float a,float k,float t,float aa){
    float fold=.59+.125*sin(t+.8*k)+.07*cos(2.*t+3.*k);
    vec2 e=vec2(.003,0.);
    float v=branch(p);
    float z=heightAt(p,fold,v);
    vec2 dx=p+e,dy=p+e.yx;
    vec2 slope=(vec2(heightAt(dx,fold,branch(dx)),heightAt(dy,fold,branch(dy)))-z)/e.x;
    vec2 support=turn(a)*vec2(fold*sign(p.x)-.94*p.x+.094*p.y,.30*p.y-.17+.094*p.x);
    slope+=.034*valueNoiseD(p*68.).yz+.022*valueNoiseD(p*144.).yz;
    vec3 n=normalize(vec3(-turn(a)*slope,1.));
    vec3 L=normalize(vec3(-.86,.65,.26));
    float lambert=dot(n,L);
    float sky=pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),19.);
    float margin=bell(d/.0065);
    float sun=smoothstep(-.62,.34,-(turn(a)*p).x+.24*sin(t+.8)+.26*gradientNoise(p*4.)+.06+.39*(turn(a)*p).y);
    float trans=.07+sun*(.68+.89*abs(lambert));
    vec3 irradiance=vec3(.11,.24,.31)*(.85+.5*n.y)+vec3(1.29,1.,.42)*trans;
    vec3 albedo=tissue(p,k);
    vec3 color=albedo*irradiance;
    color+=vec3(.75,.89,.86)*sky*(.037+.26*sun);
    color+=vec3(1.,.84,.18)*margin*(.065+.69*sun)*(1.+.62*gradientNoise(p*79.));
    color*=.15+.85*smoothstep(.015,.37,p.y);
    color*=.64+.36*smoothstep(.0,.19,abs(p.x)+.032*p.y);
    color+=vec3(.21,.085,.012)*bell((d+.006)/.007)*(.52+gradientNoise(p*39.));
    // Condensation lenses in material space, pinned to the blade.
    vec3 b=vec3(20.,20.,.01);
    if(k<.5){
        bead(b,p,vec2(.224,.746),.097);
        bead(b,p,vec2(.377,.669),.032);
        bead(b,p,vec2(-.328,.828),.044);
        bead(b,p,vec2(.163,.559),.019);
    }else if(k<1.5){
        bead(b,p,vec2(.19,.62),.062);
        bead(b,p,vec2(-.31,.79),.027);
    }else{
        bead(b,p,vec2(-.22,.73),.083);
        bead(b,p,vec2(-.32,.856),.025);
        bead(b,p,vec2(.16,.51),.037);
    }
    vec2 s=turn(a)*b.xy;
    float r=length(s);
    if(r<2.6){
        vec2 l=normalize(L.xy);
        color*=1.-.8*cover(length(s+.51*l)-1.04,.38);
        color+=albedo*1.35*bell(length(s+1.13*l)*5.);
        vec3 m=normalize(vec3(s,sqrt(max(.001,1.-r*r)))-.29*vec3(support,0.));
        vec3 refl=reflect(vec3(0.,0.,-1.),m);
        float fres=.025+.74*pow(1.-max(m.z,0.),4.);
        vec3 water=tissue(p-.58*b.xy*b.z,k)*irradiance*(.18+.71*smoothstep(-.3,.98,-dot(l,s)));
        water+=vec3(1.56,1.62,.47)*bell((r-.73)*9.)*bell(length(s+.63*l)*2.7);
        float canopy=smoothstep(-.31,.23,fbm(refl.xy*2.6+refl.z,2)+.22*refl.y);
        water+=fres*(.37+2.15*canopy)*mix(vec3(.032,.057,.012),vec3(1.1,1.6,1.7),smoothstep(-.06,.29,refl.y));
        water+=vec3(16.,12.,8.)*bell(length(refl-L)*7.)+vec3(.66,.67,.61)*canopy*bell(length(refl-L)*2.6);
        water*=.46+.54*cover(r-.88,.11);
        color=mix(color,water,cover(r-1.,aa/b.z));
    }
    return color;
}
vec3 scene(vec2 uv,float t){
    vec3 c=grove(uv,t);
    vec2 p=(uv-vec2(-.055+WIND*sin(t),-.061+.024*cos(t)))*vec2(.995,1.32);
    float aa=1.55/iResolution.y;
    float x=p.x+.09*p.y-.14*p.y*p.y+.065*p.y*sin(t);
    if(p.y<0.){
        float blur=.004+.024*p.y*p.y;
        vec3 petiole=vec3(.15,.18,.031)*(.39+bell((x+.016)/(.008+blur)))*(.25+.75*smoothstep(.0,.4,-p.y));
        c=mix(c,petiole,cover(abs(x)-.022,blur));
    }
    for(int i=0;i<3;i++){
        float k=float(i),a=.22+2.094395*k+.076*sin(t+.39*k);
        vec2 q=turn(-a)*p;
        q.x/=.96+.08*cos(t+k);
        q.y/=1.-.039*k;
        if(q.y<-.02||abs(q.x)>.72)continue;
        q.x+=.045*q.y*q.y*sin(4.*q.y+k+t)+.028*q.y*sin(8.*q.y+k);
        q.y+=q.x*(.12*sin(5.*q.x+k+.33*sin(t))+.043*sin(11.*q.y+k));
        float d=sdHeart(q)+smoothstep(.0,.18,q.y)*(.013*fbm(q*12.+k,3)+.003*gradientNoise(q*90.));
        if(d>aa)continue;
        c=mix(c,blade(q,d,a,k,t,aa),cover(d,aa));
    }
    // Swollen joint where the three midribs meet.
    vec2 joint=p*vec2(1.,.86);
    float radius=length(joint);
    c=mix(c,vec3(.23,.16,.016)*(.18+bell(length(joint-vec2(-.009,.009))/.012)),cover(radius-.019,aa));
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapAgXPunchy(scene(uv,6.2831853*fract(iTime/3.))*EXPOSURE);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
