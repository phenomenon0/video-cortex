#version 300 es
// float sdfConservativeStep(float d, float stepScale, float voxelSize, float hitEps) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-158-sdfConservativeStep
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
// Sporefall • beneath a saffron milk cap
// @render time=1.2
#define DEBUG_MODE 0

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

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Conservative step size for a sampled 3D SDF with voxel spacing voxelSize. Uses stepScale * d outside the narrow band and caps steps near zero to avoid skipping thin walls or grazing silhouettes under trilinear interpolation error.
float sdfConservativeStep(float d, float stepScale, float voxelSize, float hitEps) {
    float s = clamp(stepScale, 0.1, 1.0);
    float ad = max(d, 0.0);
    if (ad <= hitEps) return 0.0;
    float baseStep = ad * s;
    if (voxelSize > 0.0 && ad < 1.5 * voxelSize) {
        float bandStep = min(baseStep, 0.35 * voxelSize);
        return max(bandStep, min(0.15 * voxelSize, max(0.5 * ad, hitEps)));
    }
    return max(baseStep, hitEps);
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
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
const float H=.006;
const float TAU_F=6.2831853;
const float STEP_SCALE=.57;
const float HIT_EPS=.00024;
float phase;
float boxField(vec3 q,vec3 b){
    vec3 d=abs(q)-b;
    return length(max(d,0.))+min(0.,max(d.x,max(d.y,d.z)));
}
// Sample a rounded lamella in its unrolled local frame.
float lamella(vec3 q,vec3 b){
    float rough=boxField(q,b)-.004;
    if(rough>.024) return rough;
    vec3 c=floor(q/H), f=fract(q/H);
    float d=0.;
    for(int i=0;i<8;i++){
        vec3 k=vec3(i&1,(i>>1)&1,i>>2);
        vec3 w=mix(1.-f,f,k);
        d+=w.x*w.y*w.z*boxField((c+k)*H,b);
    }
    return d-.004;
}
vec3 localPoint(vec3 p){
    p.x+=.24*p.y+.17*p.y*p.y;
    p.y-=.14*p.x;
    return p;
}
float joinSoft(float a,float b,float k){
    float m=max(k-abs(a-b),0.);
    return min(a,b)-.25*m*m/k;
}
float rim(float a){
    return 1.+.056*sin(5.*a)+.025*cos(9.*a)+.011*sin(16.*a+2.)+.005*sin(35.*a);
}
float underside(float a,float r){
    float flutter=.038*sin(4.*a+.5)+.023*sin(7.*a)+.009*sin(13.*a)+.004*sin(26.*a);
    return r*(.44-.19*r+flutter*r)+.004*sin(17.*r+4.*a)*r;
}
vec2 map(vec3 p){
    p=localPoint(p);
    float r=length(p.xz);
    float a=atan(p.z,p.x+1.e-7);
    float edge=rim(a);
    float y=p.y-underside(a,r);
    float stem=r-.104-.075*exp(-abs(p.y+.024)*6.)-.017*sin(6.*p.y)
        -.003*sin(13.*a+p.y*4.)-.0014*sin(31.*a+p.y*6.);
    stem=max(stem,p.y-.103);
    float cap=boxField(vec3(r,y-.066,0),vec3(edge-.05,.018,1))-.049;
    float body=joinSoft(cap,stem,.085);
    float gap=edge-r;
    if(gap<-.04 || y>.046 || r<.119) return vec2(body,stem<cap?1.:2.);
    if(y<-.21) return vec2(min(body,-y-.17),1.);
    float u=a*48./TAU_F+.116*sin(r*9.+3.*a)+.048*sin(r*23.-a*8.)+.029*sin(21.*a+13.*r)+.022*sin(37.*a+42.*r);
    float blade=1.;
    for(int j=0;j<2;j++){
        float s=u+float(j)*.5;
        float id=mod(floor(s+.5),48.)+float(j)*48.;
        float v=hash12(vec2(id,1.));
        float root=j==0?.026:.31+.34*v;
        float growth=smoothstep(root-.03,root+.22,r);
        float depth=(.116+.03*v-.048*float(j)+.007*sin(17.*r+id)+.003*sin(45.*r+id))*
                    smoothstep(.014,.27,gap)*growth;
        depth-=.038*(1.-smoothstep(.015,.092,gap)*growth);
        float x=(fract(s+.5)-.5)*r*TAU_F/48.;
        float b=.002+.0016*v+.009*smoothstep(-.08,.02,y);
        float d=lamella(vec3(x,y+depth*.5,r-.53),vec3(b,max(0.,depth*.5),edge-.51));
        blade=min(blade,max(d,.019-gap));
    }
    return vec2(joinSoft(body,blade,.016),blade<body?3.:stem<cap?1.:2.);
}
vec3 woods(vec2 uv){
    uv+=.017*vec2(sin(phase),cos(phase));
    float v=fbm(uv*1.8+5.,5);
    float shaft=exp(-3.4*abs(uv.x+.35*uv.y+1.12));
    vec3 col=mix(vec3(.001,.005,.008),vec3(.036,.12,.092),v*v)*(.18+shaft*2.);
    for(int i=0;i<86;i++){
        vec2 p=hash22(vec2(i,7))*vec2(4,2.4)-vec2(2,1.2);
        float h=hash12(p);
        float d=length(uv-p)/(.045+.16*h);
        float b=(1.-smoothstep(.58,1.29,d))*(.8+.41*d);
        col+=mix(vec3(.07,.23,.21),vec3(.71,.77,.37),shaft)*b*h*h*(.084+shaft*.33);
    }
    return col;
}
vec3 tissue(vec3 p,vec3 n,vec3 rd,float mat){
    vec3 q=localPoint(p);
    float r=length(q.xz), a=atan(q.z,q.x+1.e-7);
    float pores=valueNoise(q*235.);
    float grain=valueNoise(q*91.);
    float marble=fbm(q*12.,4,2.04,.54);
    vec2 fibre=vec2(a*27.+.55*sin(q.y*9.+a*3.)+.35*marble,q.y*7.);
    float silk=.65*fbm(fibre,4)+.35*fbm(fibre*vec2(1.8,3.2)+marble,3);
    float ridge=mat==1.?silk:grain;
    vec3 l=normalize(vec3(-1.,-.26,-.36));
    float wrap=clamp(.36+.65*dot(n,l),0.,1.);
    float ao=clamp(.5*map(p+n*.026).x/.026+.5*map(p+n*.066).x/.066,.025,1.);
    float sh=1., t=.004;
    for(int i=0;i<38;i++){
        float d=map(p+n*.0025+t*l).x;
        sh=min(sh,6.*d/t);
        if(sh<.01 || t>.65)break;
        t+=max(.002,d*.67);
    }
    sh=clamp(sh,0.,1.);
    float open=pow(ao,.78);
    float side=exp(-1.94*(q.x+.85));
    float sky=smoothstep(.45,1.08,r+.12*(marble-.5));
    float wax=clamp(dot(n,vec3(.1,-.98,.05)),0.,1.);
    vec3 tint=mix(vec3(.59,.135,.023),vec3(1.,.57,.23),.62*marble+.33*ridge+.18*wax);
    if(mat==1.) tint=mix(vec3(.36,.137,.064),vec3(1.,.72,.43),smoothstep(.18,.81,silk+.19*(grain-.5)+.21*(marble-.5)));
    if(mat==2.) tint*=vec3(.8,.56,.32)*(.6+smoothstep(.13,.67,marble+.29*(grain-.5)));
    vec3 back=vec3(1.,.245,.022)*(.125+side*1.87)*(.17+sky*2.)*(.13+.87*open);
    vec3 col=tint*(vec3(.072,.09,.125)*open+vec3(3.7,2.,.92)*wrap*sh+
             vec3(.29,.12,.038)*open*max(0.,-n.y));
    col+=back*(.52+marble)*(.54+.46*wax);
    float spec=pow(max(dot(n,normalize(l-rd)),0.),24.);
    col+=sh*spec*vec3(1,.82,.52)*(.16+pores*.38);
    // A soft strip of skylight catches the damp lip.
    float fresnel=pow(1.-clamp(dot(n,-rd),0.,1.),3.);
    col+=vec3(.41,.54,.6)*fresnel*open*(.05+.6*sky)*(.35+pores);
    return col*(.64+.3*pores+.24*grain+.18*ridge);
}

// Pin a bead to the underside just inside the rolled margin.
// Two interfaces of a spherical lens, lit by a simplified canopy.
vec3 dew(vec3 col,vec3 ro,vec3 rd,float hit,float a,float size){
    float r=rim(a)-.052;
    vec3 center=vec3(r*cos(a),underside(a,r)-.62*size,r*sin(a));
    center.y+=.14*center.x;
    center.x-=.24*center.y+.17*center.y*center.y;
    vec3 oc=ro-center;
    float b=dot(oc,rd);
    vec3 rel=(oc-b*rd)/size;
    float h=1.-dot(rel,rel);
    if(h<=0.){
        float nearBead=length(ro+hit*rd-center)/size;
        return col*(1.-.68*(1.-smoothstep(.89,1.58,nearBead)));
    }
    if(-b-size*sqrt(h)>=hit)return col;
    vec3 n=rel-rd*sqrt(h);
    vec3 insideRay=refract(rd,n,.75188);
    vec3 exitNormal=n-2.*insideRay*dot(n,insideRay);
    vec3 through=refract(insideRay,-exitNormal,1.33);
    vec3 refl=reflect(rd,n);
    float fres=.02+.98*pow(1.-sqrt(h),5.);
    float stripes=.5+.5*sin(23.*through.x+13.*through.y+5.*through.z+2.*a);
    vec3 amber=vec3(1.,.4,.09)*(.085+.39*stripes);
    vec3 forest=vec3(.052,.108,.098)*(.36+.55*cos(16.*through.x)*sin(7.*through.y)+.29);
    vec3 lens=mix(forest,amber,smoothstep(.1,.31,through.y));
    lens+=vec3(1,.8,.42)*pow(max(0.,dot(through,normalize(vec3(-.57,.61,-.55)))),28.)*3.;
    vec3 reflection=mix(vec3(.014,.039,.041),vec3(1.2,.55,.21),smoothstep(-.1,.15,refl.y));
    float sun=max(0.,dot(refl,normalize(vec3(-1.,-.26,-.36))));
    reflection+=vec3(1.,.87,.68)*(420.*pow(sun,80.)+13.*pow(sun,7.));
    reflection+=vec3(3,5,7)*smoothstep(.7,.96,refl.x);
    float window=max(0.,dot(refl,normalize(vec3(-.74,.33,.59))));
    reflection+=vec3(94.,113.,117.)*pow(window,44.);
    return mix(lens,reflection,fres);
}
vec3 photograph(vec2 uv){
    float a=.469+.072*cos(phase);
    vec3 rd=vec3(0,sin(a),-cos(a)), up=vec3(0,cos(a),sin(a));
    vec3 ro=vec3(.774*uv.x-.095,.208,0)+up*.774*uv.y-2.*rd;
    float yaw=.066*sin(phase);
    mat2 sweep=mat2(cos(yaw),sin(yaw),-sin(yaw),cos(yaw));
    ro.xz=sweep*ro.xz;
    rd.xz=sweep*rd.xz;
    vec3 col=woods(uv);
    float t=.52;
    for(int i=0;i<235;i++){
        vec3 p=ro+t*rd;
        vec2 h=map(p);
        float ds=sdfConservativeStep(h.x,STEP_SCALE,H,HIT_EPS);
        if(ds==0.){
            vec3 n=calcNormal(p,.003);
            col=tissue(p,n,rd,h.y);
            if(DEBUG_MODE==2) col=.5+.5*n;
            if(DEBUG_MODE==4) col=vec3(float(i)/130.);
            break;
        }
        t+=ds;
        if(t>3.5)break;
    }
    if(DEBUG_MODE==0){
        col=dew(col,ro,rd,t,2.84,.034);
        col=dew(col,ro,rd,t,2.94,.013);
        col=dew(col,ro,rd,t,3.22,.019);
        col=dew(col,ro,rd,t,.45,.026);
        col=dew(col,ro,rd,t,.51,.011);
        // Spores fall from a disk inside the cap. Fade through the
        // release point and below frame before recycling each particle.
        for(int i=0;i<215;i++){
            vec2 h=hash22(vec2(16,i));
            float age=fract(h.y+phase/TAU_F);
            float az=h.x*TAU_F;
            float rad=.28+.58*hash12(vec2(7,i));
            vec3 spore=vec3(cos(az)*rad,0,sin(az)*rad);
            spore.y=underside(az,rad)+.14*spore.x-.146-1.56*age;
            spore.x-=age*(.29+.124*sin(phase+az));
            spore.z+=.092*age*cos(phase+6.*h.y);
            vec3 v=spore-ro;
            float z=dot(rd,v);
            float radius=.0021+.018*pow(abs(z-1.72),2.);
            float d=length(v-z*rd)/radius;
            float alpha=smoothstep(0.,.087,age)*(1.-smoothstep(.86,1.,age));
            alpha*=smoothstep(0.,.016,t-z)*(1.-smoothstep(.18,1.21,d));
            col+=vec3(1,.64,.23)*alpha*(.0025/radius)*(.4+1.4*h.y);
        }
    }
    return tonemapAgX(col*1.48*exp(-.22*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TAU_F*fract(iTime/3.);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(i&1,i>>1)-.5;
        vec2 uv=(2.*fragCoord+offset-iResolution.xy)/iResolution.y;
        c+=.25*photograph(uv);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
