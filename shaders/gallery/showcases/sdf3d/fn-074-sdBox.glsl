#version 300 es
// float sdBox(vec3 p, vec3 b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-074-sdBox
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
// Nocturne | eight notes on a pneumatic player piano
// @render time=1.2
#define DEBUG_MODE 0
#define SAMPLES 16

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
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

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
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
const float TRAVEL=.42;
float cycle;
float press(float x){
    float beat=-9.;
    if(x==.5)beat=0.;
    if(x==0.)beat=1.;
    if(x==1.5)beat=2.;
    if(x==2.)beat=3.;
    if(x==4.)beat=4.;
    if(x==3.5)beat=5.;
    if(x==1.)beat=6.;
    if(x==3.)beat=7.;
    if(beat<0.)return 0.;
    float t=8.*fract(cycle-beat*.125);
    return smoothstep(0.,.22,t)*(1.-smoothstep(.96,1.57,t))
           -.028*exp(-12.*abs(t-1.68))*sin(16.*(t-1.57))*smoothstep(1.56,1.61,t)*(1.-smoothstep(2.,2.3,t));
}
vec3 keySpace(vec3 p,float id){
    float a=press(id)*TRAVEL/10.;
    p.yz=mat2(cos(a),-sin(a),sin(a),cos(a))*(p.yz+vec2(0,7))-vec2(0,7);
    p.x-=id;
    return p;
}
float sharpKey(float i){
    float k=mod(i,7.);
    return k==2.||k==6.?0.:1.;
}
vec2 nearer(vec2 h,float d,float m){return d<h.x?vec2(d,m):h;}
vec2 map(vec3 p){
    vec2 h=vec2(p.y+1.58,4);
    h=nearer(h,sdBox(p-vec3(0,2.4,-3.83),vec3(50,1.72,.72))-.07,3.);
    h=nearer(h,sdBox(p-vec3(0,.626,-3.14),vec3(50,.055,.21))-.022,5.);
    h=nearer(h,sdBox(p-vec3(0,.81,-3.04),vec3(50,.044,.06))-.04,6.);
    h=nearer(h,sdBox(p-vec3(0,-1.43,3.4),vec3(50,.65,.28))-.07,3.);
    h=nearer(h,sdBox(p-vec3(0,-.753,3.55),vec3(50,.018,.025))-.02,6.);
    if(p.y-.55>h.x)return h;
    for(int j=-1;j<=1;j++){
        float i=floor(p.x+.5)+float(j);
        vec3 q=keySpace(p,i);
        float left=.294*sharpKey(i-1.),right=.294*sharpKey(i);
        vec3 back=q-vec3(.5*(left-right),-.56,-1.75);
        float d=sdBox(q-vec3(0,-.59,1.76),vec3(.44,.465,1.108))-.025;
        d=min(d,sdBox(back,vec3(.44-.5*(left+right),.435,2.44))-.025);
        h=nearer(h,d,7.);
        float cap=sdBox(q-vec3(0,-.05,1.82),vec3(.456,.024,1.154))-.026;
        cap=min(cap,sdBox(back-vec3(0,.51,0),vec3(.456-.5*(left+right),.024,2.44))-.026);
        h=nearer(h,cap,1.);
        if(right>0.){
            q=keySpace(p,i+.5);
            q.z+=.24*max(0.,q.y);
            q.x*=1.+.16*clamp(q.y,0.,.54);
            h=nearer(h,.82*(sdBox(q-vec3(0,-.26,-1.85),vec3(.197,.742,2.355))-.055),2.);
        }
    }
    return h;
}
float sqrP(float x){return x*x;}
float strip(float x,float w,float blur){return 1.-smoothstep(w,w+blur,abs(x));}
// Radiance of a tall sash window and a warm strip from the room.
vec3 studio(vec3 p,vec3 r,float blur){
    vec2 w=p.xy+r.xy*(p.z+5.)/max(.04,-r.z);
    float glass=strip(w.x-6.,2.3,blur)*strip(w.y-5.,2.6,blur)*step(r.z,0.);
    glass*=1.-.86*strip(w.x-6.,.09,blur);
    glass*=1.-.76*strip(w.y-5.3,.1,blur);
    return vec3(.04,.06,.1)+glass*vec3(5,7,10)
        +vec3(12,7,3)*strip(r.x+.66,.055,.06+blur*.05)*smoothstep(.0,.6,r.y)
        +vec3(1.5,1.2,.9)*smoothstep(.65,1.,r.y);
}
// Gilt intarsia. Opposed leaves grow from alternating nodes along a sine stem.
float inlay(vec2 p){
    float y=p.y-1.31;
    float band=abs(y);
    float f=strip(band-.258,.006,.008)+strip(band-.225,.002,.007);
    float x=mod(p.x+.47,.94)-.47;
    f+=strip(y-.085*sin(6.684*p.x),.004,.009);
    vec2 u=vec2(x,y)*sign(x+.00001);
    vec2 v=vec2(.87*u.x+.49*u.y,-.49*u.x+.87*u.y);
    float leaf=length((v-vec2(.185,.02))*vec2(6.8,25.));
    f+=smoothstep(.16,.43,abs(v.y-.02)*25.)*(1.-smoothstep(.83,1.,leaf));
    f+=strip(length(vec2(x,y))-.057,.006,.009);
    f+=strip(length(vec2(abs(x)-.47,y)),.028,.012);
    return min(1.,f);
}
vec3 shade(vec3 ro,vec3 rd){
    float t=0.;
    vec2 h=vec2(0);
    for(int i=0;i<128;i++){
        h=map(ro+t*rd);
        if(h.x<.00055||t>36.)break;
        t+=h.x;
    }
    if(h.x>.005||t>36.)return vec3(.003);
    vec3 p=ro+rd*t,n=calcNormal(p,.0017);
    if(DEBUG_MODE==2)return n*.5+.5;
    float m=h.y;
    vec3 l=normalize(vec3(1.,.71,-.54));
    float s=softShadow(p+.003*n,l,.008,6.,5.);
    float ao=calcAO(p,n,.5)*calcAO(p,n,.14);
    float sun=.055+.945*strip(p.x-.65*p.z-1.6+.88*p.y,2.12,1.45);
    vec3 base=vec3(.007,.004,.002),spec=vec3(.035);
    float blur=.92;
    if(m==1.||m==7.||m==2.){
        float id=m==2.?floor(p.x)+.5:floor(p.x+.5);
        vec3 q=keySpace(p,id);
        float seed=hash12(vec2(id,5.));
        vec2 u=vec2(q.x+seed*12.,q.z+q.y);
        u.x+=.013*valueNoise(u*3.)+.008*sin(3.*u.y);
        float streak=valueNoise(u*vec2(113,4));
        float stain=valueNoise(u*vec2(5,1.7));
        float pores=valueNoise(u*vec2(183,38));
        float wear=exp(-4.*sqrP(q.x)-1.8*sqrP(q.z-1.86));
        float edge=smoothstep(.39,.48,abs(q.x));
        float age=.48*seed+.22*stain+.16*streak+.22*edge-.24*wear;
        base=mix(vec3(.91,.82,.67),vec3(.63,.376,.14),age);
        // Cap stock seam, amber deposits near edges and wear in the playing zone.
        float seam=strip(q.z-.66,.003,.009);
        base*=vec3(1.,.99,.96)*(.955+.088*pores-.18*seam);
        base*=1.-.24*edge*stain;
        base*=1.-.19*smoothstep(.71,.92,pores)*smoothstep(.52,.8,stain);
        if(m==7.)base*=vec3(.74,.62,.49)*(.76+.34*streak);
        if(m==2.){
            base=vec3(.018,.015,.014)*(.52+.7*streak+.48*stain);
            blur=.52+.43*stain;
        }
        // Fine arcs from wiping across the tops. Key-local, interrupted in worn patches.
        float arc=length(vec2(q.x+seed-.5,q.z+1.9))+.013*stain;
        float line=strip(fract(arc*9.+seed)-.5,.008,.095);
        float scuff=line*smoothstep(.56,.83,valueNoise(u*vec2(8,42)));
        spec*=(.58+.3*streak+.36*wear+.3*pores)*(1.-.62*scuff);
        base+=vec3(.017,.014,.011)*scuff;
        n=normalize(n+vec3(.024*(streak-.5),0.,.008*(pores-.5))*abs(n.y));
    }
    if(m==3.){
        vec2 u=vec2(p.x,p.y+.8*p.z);
        u.y+=.14*valueNoise(u*vec2(.48,2.))+.035*sin(u.x*3.);
        float ring=valueNoise(u*vec2(1.5,46.));
        base=vec3(.118,.024,.008)*(.22+ring*.62+valueNoise(u*vec2(.85,8.)));
        float burl=valueNoise(u*vec2(5,110));
        base*=.62+.42*burl+.44*ring;
        float gold=inlay(p.xy)*step(.99,n.z);
        spec=mix(vec3(.052),vec3(.91,.53,.14)*(.52+.48*burl),gold);
        base=mix(base,vec3(.59,.29,.06),gold);
        blur=.31;
    }
    if(m==5.){
        base=vec3(.58,.009,.026)*(.37+valueNoise(p*105.));
        spec=vec3(.002);
    }
    if(m==6.){
        spec=vec3(.83,.48,.12)*(.53+.42*valueNoise(p.xy*vec2(14,93)));
        base=spec*.24;
        blur=.29;
    }
    vec3 r=reflect(rd,n);
    float fres=pow(clamp(1.+dot(n,rd),0.,1.),5.);
    float visibility=softShadow(p+n*.004,r,.012,3.6,3.1);
    vec3 light=vec3(.147,.206,.34)*(.67+.33*n.y)*ao;
    light+=vec3(4.8,3.15,1.64)*max(0.,dot(n,l))*sun*s;
    // Long cool bounce card above the player, across the curved shoulders.
    float shoulder=exp(-40.*sqrP(r.y-.91));
    float glint=exp(-260.*sqrP(r.z-.41));
    vec3 col=base*light;
    col+=spec*ao*(vec3(.41,.57,.79)*shoulder*(.28+.72*smoothstep(-2.,2.,p.x))
                 +vec3(2.,1.43,.82)*glint);
    col+=base*vec3(.33,.186,.077)*ao*max(n.z,0.);
    if(m==2.)col+=vec3(.014,.009,.006)*ao*abs(n.x)*smoothstep(-.3,.45,p.y);
    col+=mix(spec,vec3(.94),fres)*mix(vec3(.17,.12,.075)*ao,studio(p,r,blur),visibility);
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    cycle=fract(iTime/3.);
    vec3 target=vec3(1,0,.2);
    vec3 ro=vec3(-7.6,6.9,9.4);
    mat3 cam=cameraMatrix(ro,target,-.035);
    vec3 c=vec3(0);
    for(int j=0;j<SAMPLES;j++){
        float a=float(j)*2.39996;
        vec2 disk=vec2(cos(a),sin(a))*sqrt((float(j)+.5)/float(SAMPLES));
        vec2 uv=(2.*(fragCoord+fract(vec2(.754877666,.569840296)*float(j)+.5)-.5)-iResolution.xy)/iResolution.y;
        vec3 dir=cameraRay(cam,uv,4.06);
        vec3 lens=cam*vec3(disk.yx*.084,0.);
        vec3 rd=normalize(dir*length(target-ro)/dot(dir,cam[2])-lens);
        c+=tonemapAgX(shade(ro+lens,rd)*1.26);
    }
    fragColor=vec4(linearToSrgb(c/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
