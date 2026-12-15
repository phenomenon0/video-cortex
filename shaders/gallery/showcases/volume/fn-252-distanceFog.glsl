#version 300 es
// float distanceFog(float t, float density) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-252-distanceFog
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

// ---- shader-skills library: volume ----
// Distance fog amount (0 = clear, 1 = fully fogged) for distance t.
float distanceFog(float t, float density) { return 1.0 - exp(-t * density); }

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Last lift
// @render time=1.2
const float haze = 0.34; // inverse distance, zero clears the valley
const float swing = .036; // radians
const float period = 3.0;
float aa;
float cover(float d){return 1.0-smoothstep(-aa,aa,d);}
float panel(vec2 q, vec2 b,float r){
    vec2 v=abs(q)-b+r;
    return length(max(v,0.0))+min(max(v.x,v.y),0.0)-r;
}
float lineD(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0));
}
void paint(inout vec3 c,float d,vec3 ink){c=mix(c,ink,cover(d));}
float ridge(float x,float k){
    return -.59+.111*k+.13*sin(3.3*x+2.5*k)+.24*fbm(vec2(x*2.4,8.6*k),7);
}
// The same branch tier droops further toward its tip.
float fir(vec2 p,float h,float k){
    float span=h*.113;
    float id=floor(p.x/span);
    float canopy=0.0;
    for(int j=-1;j<=1;j++){
        float m=id+float(j);
        vec2 seed=hash22(vec2(m,k));
        float x=(m+.15+.7*seed.x)*span;
        float a=(ridge(x,k)-p.y)/h+.38+.62*seed.y;
        float dx=(p.x-x)/h-.035*(seed.x-.5)*a;
        float u=abs(dx);
        float spray=valueNoise(vec2(dx*96.0+m,a*106.0));
        float row=a*(13.0+seed.x*8.0)-u*(3.5+seed.y*4.)+step(dx,0.0)*.37+.45*spray;
        float branch=hash12(vec2(m,floor(row)));
        float w=min(.149,.215*max(a,0.0))*(.64+.36*branch);

        float b=abs(fract(row)-.5);
        float d=max(u-w*(.62+spray*.73),.052*(b-.58+.31*u/max(w,.001)-.35*(spray-.5)));
        d=min(d,u-(.019+.044*spray)*a);
        canopy=max(canopy,cover(h*max(d,-a)));
    }
    return canopy;
}
vec3 landscape(vec2 p,vec2 wind){
    vec2 s=p-vec2(-.43,.291);
    float r=length(s);
    vec3 glow=vec3(1.,.42,.105);
    vec3 air=vec3(.22,.35,.49)+glow*3.3*exp(-4.1*r);
    float clouds=fbm(p*vec2(3,17)+.05*wind,7);
    vec3 c=air*(1.42+.9*clouds-1.6*p.y)+glow*(9.0*exp(-16.0*r)+24.0*cover(r-.041));
    for(int i=6;i>=0;i--){
        float k=float(i);
        float y=p.y-ridge(p.x,k);
        float h=.33*pow(.51,k);
        float tree=0.0;
        if(k<5. && y<h*1.3 && y>-.05)tree=fir(p,h,k);
        float fog=fbm(p*vec2(3,14)+k*5.1+wind*.11,6);
        float t=.021*pow(2.56,k);
        float bank=smoothstep(.015,.25,-y+.115*fog+.03*wind.y);
        vec3 forest=vec3(.004,.012,.015)*(.63+.59*fbm(p*vec2(45,17),4));
        forest+=vec3(.01,.014,.017)*smoothstep(.005,.15,-y)*(1.+fog);
        float rho=haze*max(.12,.57+.168*wind.y+fog*.48+bank*1.24);
        // Forward scattering on the sunward shoulder of each bank
        vec3 mist=air+glow*exp(-6.*r)*(.53+.7*bank);
        vec3 layer=mix(forest,mist,distanceFog(t,rho));
        c=mix(c,layer,max(tree,cover(y)));
    }
    return c+glow*.45*exp(-24.*abs(r-.041)-7.*r);
}
const vec3 steel=vec3(.009,.014,.019);
void rod(inout vec3 c,vec2 p,vec2 a,vec2 b,float w){
    float d=lineD(p,a,b);
    paint(c,d-w,steel);
    paint(c,lineD(p+vec2(.62,-.58)*w,a,b)-.14*w,vec3(.4,.24,.12));
}
void hub(inout vec3 c,vec2 p,float r){
    paint(c,length(p)-r,steel);
    paint(c,length(p)-r*.67,vec3(.09,.105,.11));
    paint(c,length(p)-r*.48,steel);
    paint(c,length(p+vec2(.001,-.001))-r*.19,vec3(.8,.57,.29));
}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float shell(vec3 p){
    vec3 b=abs(p)-vec3(.143,.126,.089)+.023;
    b.xz+=.15*sqrt(p.y*p.y+.0016);
    return length(max(b,0.0))+min(max(b.x,max(b.y,b.z)),0.0)-.023;
}
vec3 cabin(vec2 q,float yaw,vec3 bg){
    if(abs(q.x)>.194||abs(q.y)>.16)return bg;
    vec3 ro=vec3(q,.31),rd=vec3(0,0,-1);
    ro.yz=turn(-.13)*ro.yz;
    rd.yz=turn(-.13)*rd.yz;
    ro.xz=turn(yaw)*ro.xz;
    rd.xz=turn(yaw)*rd.xz;
    float t=.12;
    for(int i=0;i<54;i++){
        float d=shell(ro+t*rd);
        if(d<.00008)break;
        t+=d*.94;
        if(t>.5)return bg;
    }
    vec3 p=ro+t*rd;
    if(shell(p)>.00015)return bg;
    vec2 e=vec2(.0003,0);
    vec3 n=normalize(vec3(shell(p+e.xyy)-shell(p-e.xyy),shell(p+e.yxy)-shell(p-e.yxy),shell(p+e.yyx)-shell(p-e.yyx)));
    vec3 v=reflect(rd,n);
    vec3 sun=normalize(vec3(-1,.45,-.22));
    sun.xz=turn(yaw)*sun.xz;
    float key=max(dot(n,sun),0.0);
    float sky=smoothstep(-.2,.65,v.y);
    float x=p.x,y=p.y;
    bool side=abs(n.x)>.71;
    float u=side?p.z:x;
    float pane=side?panel(vec2(u,y-.023),vec2(.059,.064),.013):
        panel(vec2(abs(x)-.059,y-.023),vec2(.052,.065),.009);
    float seam=side?1.:panel(vec2(x,y+.002),vec2(.115,.11),.009);
    float wear=fbm(vec2(u*150.,y*32.),4);
    vec3 enamel=vec3(.45,.017,.006)*(.8+.27*wear);
    float trim=abs(y+.067)-.003;
    enamel=mix(enamel,vec3(.86,.68,.39),cover(trim));
    float base=abs(y+.108)-.006;
    if(y>.097||base<.0||y<-.116)enamel=steel;
    // Satin kick plate and lower louvers
    if(side && abs(u)<.031 && abs(y+.083)<.009)
        enamel*=.28+.72*smoothstep(.1,.8,fract((u+.031)*165.));
    float seamD=min(abs(seam),side?1.:max(abs(x),abs(y)-.11));
    enamel=mix(enamel,steel,cover(seamD-.0014));
    float edge=min(abs(y-.098),abs(base));
    float fres=pow(1.-clamp(dot(n,-rd),0.,1.),4.);
    vec3 light=vec3(.18,.27,.37)*(.6+.42*n.y)+vec3(1.85,.87,.33)*key;
    vec3 c=enamel*light;
    vec3 gold=vec3(1.,.53,.18);
    c+=(.029+.53*fres)*(vec3(.28,.42,.61)*sky+gold*(12.*pow(max(0.,dot(v,sun)),20.)));
    c+=gold*(.45+key)*cover(edge-.0007);
    c*=1.-.65*exp(-abs(y-.097)*95.);
    paint(c,pane-.005,steel);
    // A dark interior behind cold reflected ridgelines
    vec3 glass=vec3(.014,.024,.029)+.24*bg;
    // Far window frame, seat back and a rider facing the light
    float parallax=.095*(yaw+.56);
    vec2 rider=p.xy-vec2(-.061+parallax,.014);
    float coat=panel(rider+vec2(.004,.052),vec2(.031,.038),.021);
    float head=length((rider-vec2(.0,.002))*vec2(1.,.85))-.016;
    float profile=lineD(rider,vec2(-.012,.003),vec2(-.017,-.002))-.002;
    float interior=min(min(coat,min(head,profile)),min(y+.025,abs(x+.024-parallax)-.003));
    if(!side)glass=mix(glass,vec3(.005,.009,.013),cover(interior));
    float horizon=.038*fbm(vec2(u*13.,3.),5)+.23*u+.031+.074*v.y;
    float reflection=smoothstep(horizon-.002,horizon+.002,y);
    glass+=mix(vec3(.006,.014,.023),vec3(.094,.165,.23),reflection)*(.8+v.y);
    glass+=gold*key*key*(.045+.59*reflection);
    glass*=.44+.56*smoothstep(-.039,.071,y);
    glass+=vec3(.089,.103,.117)*exp(-abs(u+.37*y+.031)*159.);
    glass*=1.-.65*exp(-abs(pane)*220.);
    glass*=.95+.06*wear;
    paint(c,pane,glass);
    paint(c,abs(pane+.001)-.00055,vec3(.14,.135,.11));
    if(!side){
        for(int i=-1;i<=1;i+=2){
            vec2 z=vec2(x-float(i)*.012,y+.055);
            paint(c,panel(z,vec2(.007,.003),.002),steel);
            paint(c,panel(z-vec2(0,.001),vec2(.005,.0006),.0005),vec3(.66,.5,.3));
        }
    }
    // Riveted lower sill and white route marking
    if(!side && abs(x)<.103 && abs(y+.095)<.004){
        float pin=length(vec2(mod(x+.01,.02)-.01,y+.095));
        paint(c,pin-.0014,vec3(.31,.17,.08));
    }
    if(!side){
        vec2 z=vec2(x+.075,y+.081);
        float badge=min(lineD(z,vec2(-.011,.006),vec2(-.005,.006)),lineD(z,vec2(-.005,.006),vec2(-.011,-.006)));
        badge=min(badge,abs(panel(z-vec2(.003,0),vec2(.0037,.006),.003))-.0002);
        paint(c,badge-.001,vec3(.83,.62,.33));
    }
    // Skylight interrupted by the carrier and its two feet
    float roof=smoothstep(.114,.124,p.y);
    float shade=exp(-max(0.,abs(q.x-.012)-.056)*58.-abs(q.y-.125)*130.);
    c*=1.-roof*.79*shade;
    c+=roof*gold*.27*exp(-abs(x+.112)*118.);
    return mix(c,vec3(.32,.39,.46),distanceFog(.028,haze*.62));
}
vec3 lift(vec3 c,vec2 p,vec2 wind){
    float cable=.28+.19*p.x+.04*p.x*p.x;
    paint(c,abs(p.y-cable)-.004,steel);
    paint(c,abs(p.y-cable-.003)-.00078,vec3(.68,.38,.18));
    vec2 q=p-vec2(.278,.335912);
    vec2 u=turn(-.242)*q;
    rod(c,u,vec2(-.073,-.016),vec2(.073,-.016),.006);
    for(int i=-1;i<=1;i+=2){
        float x=float(i);
        rod(c,u,vec2(.032*x,-.021),vec2(.06*x,.013),.005);
        hub(c,u-vec2(.06*x,.013),.012);
        hub(c,u-vec2(.035*x,.013),.011);
        hub(c,u-vec2(.053*x,-.014),.009);
    }
    q.y+=.017;
    q=turn(swing*wind.x)*q;
    rod(c,q,vec2(0),vec2(-.036,-.077),.009);
    rod(c,q,vec2(-.036,-.077),vec2(.005,-.159),.009);
    rod(c,q,vec2(.01,-.005),vec2(.014,-.161),.0045);
    rod(c,q,vec2(-.061,-.145),vec2(.061,-.145),.009);
    rod(c,q,vec2(-.046,-.144),vec2(-.046,-.17),.007);
    rod(c,q,vec2(.046,-.144),vec2(.046,-.17),.007);
    hub(c,q+vec2(.0,.143),.011);
    hub(c,q,.014);
    hub(c,q+vec2(.036,.077),.009);
    q.y+=.285;
    return cabin(q,-.56+.042*wind.y,c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    aa=.47/iResolution.y;
    float phase=6.2831853*fract(iTime/period);
    vec2 wind=vec2(cos(phase),sin(phase));
    vec3 color=vec3(0);
    for(int j=0;j<4;j++){
        vec2 p=(fragCoord+aaOffset(j)-.5*iResolution.xy)/iResolution.y;
        vec3 c=lift(landscape(p,wind),p,wind);
        color+=.25*tonemapAgXPunchy(c*(1.-.38*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(color)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
