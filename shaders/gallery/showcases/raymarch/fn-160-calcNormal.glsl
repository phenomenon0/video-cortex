#version 300 es
// vec3 calcNormal(vec3 p, float eps) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-160-calcNormal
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
// Field lines / pulsed ferrofluid
// @render time=0.55
#define DEBUG_MODE 0 // 2 = raw tetrahedral normals
#define SAMPLES 8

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

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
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
const float DRIVE = .20; // peak height modulation
const float FILTER = .0005; // normal radius per unit of optical path
float phase;
float joinField(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
// Evaluate the three vertices of the enclosing equilateral triangle.
float thorn(vec2 ij,vec3 p){
    vec2 center=.49*vec2(ij.x+.5*ij.y,.8660254*ij.y);
    float d=length(center);
    center+=.023*sin(ij.yx*4.+ij*9.);
    center+=.018*sin(phase-3.*d)*center;
    float pulse=.84+DRIVE*sin(phase-2.6*d+center.x);
    float h=1.27*pulse*exp(-.87*d*d)+.046-.15*d;
    vec2 q=p.xz-center-.063*p.y*center;
    float y=clamp(p.y,0.,1.4);
    float radius=.212*(h-p.y)+.094*y*(y-h);
    return (length(vec3(q,.024))-radius)*.92;
}
vec2 map(vec3 p){
    float r=length(p.xz);
    float pool=p.y-.0028*sin(17.*r-2.*phase+.65*p.x)*smoothstep(.4,1.2,r)
                   -.038*exp(23.*min(0.,r-1.95));
    float fluid=pool;
    if(r<2.0 && p.y<1.55){
        vec2 g=p.xz/.49;
        g.y/=.8660254;
        g.x-=.5*g.y;
        vec2 i=floor(g);
        vec2 f=fract(g);
        float a=thorn(i+vec2(1,0),p);
        float b=thorn(i+vec2(0,1),p);
        float c=thorn(i+step(1.,f.x+f.y),p);
        fluid=joinField(pool,joinField(joinField(a,b,.06),c,.06),.142);
        fluid=min(fluid,.096+.18*max(p.y,0.));
    }else fluid=min(pool,max(r-1.72,p.y-1.31)*.8);
    fluid=max(max(fluid,r-2.),-p.y-.14);
    // Rolled copper edge, turned groove, recessed foot and wire bead.
    vec2 wall=abs(vec2(r-2.04,p.y+.062))-vec2(.076,.097);
    float rim=length(max(wall,0.))+min(max(wall.x,wall.y),0.)-.022;
    rim=max(rim,.009-length(vec2(r-2.137,p.y+.056)));
    vec2 foot=vec2(r-2.065,abs(p.y+.148)-.021);
    rim=min(rim,length(max(foot,0.))+min(max(foot.x,foot.y),0.)-.016);
    rim=min(rim,length(vec2(r-2.132,p.y+.116))-.013);
    return rim<fluid?vec2(rim,2.):vec2(fluid,1.);
}
float strip(float x,float width,float blur){
    return 1.-smoothstep(width,width+blur,abs(x));
}
vec3 studio(vec3 w){
    vec3 c=vec3(.032,.054,.079)+vec3(.22,.37,.54)*max(w.y,0.);
    c+=vec3(2.3,4.6,6.5)*smoothstep(.56,1.,dot(w,normalize(vec3(-.9,.7,-.3))));
    c+=vec3(15.,18.,21.)*strip(w.z+.36,.105,.06)*smoothstep(.1,.46,-w.x)*smoothstep(-.24,.05,w.y);
    c+=vec3(18.,5.,1.2)*smoothstep(.76,.99,dot(w,normalize(vec3(.9,.28,-.6))));
    c+=vec3(22.,14.,7.)*strip(w.y-.46,.034,.04)*smoothstep(.46,.72,w.x);
    c+=vec3(4.,5.,6.)*strip(w.x+.34,.085,.04)*smoothstep(.2,.6,w.z);
    c+=vec3(6.,7.,8.)*strip(w.z+.15,.08,.1)*smoothstep(.72,.95,w.y);
    return c;
}
vec3 bench(vec3 ro,vec3 rd,vec2 uv){
    vec2 x=(ro-rd*(ro.y+.185)/rd.y).xz;
    float grain=valueNoise(x*3.)+.45*valueNoise(x*24.)+.22*valueNoise(x*138.);
    float r=length(x);
    float shade=smoothstep(2.,2.24,r)*(.3+.7*smoothstep(1.9,2.9,r));
    float shadowRadius=length(x-vec2(.27,.14));
    shade*=.39+.61*smoothstep(2.05,2.55,shadowRadius);
    // Fine directional abrasion on the bench falls away beyond focus.
    vec2 st=mat2(.8,.6,-.6,.8)*x;
    float score=smoothstep(.81,.98,valueNoise(st*vec2(2.,94.)));
    score+=smoothstep(.81,.98,valueNoise(x*vec2(105.,1.7)));
    grain+=.9*score*(1.-smoothstep(-.65,.13,uv.y));
    vec3 slate=vec3(.019,.034,.049)*(.56+.48*grain)*shade*(1.1-.48*uv.x);
    vec3 back=vec3(.018,.046,.073)*exp(-2.*length(uv+vec2(.95,-.42)));
    for(int j=0;j<17;j++){
        vec2 h=hash22(vec2(j,6));
        float dist=length(uv-vec2(4.*h.x-2.,.32+.86*h.y));
        back+=mix(vec3(.13,.34,.48),vec3(1.,.34,.07),smoothstep(.45,.76,h.x))
            *(.007+.12*h.y)*strip(dist,.025+.104*h.y,.088);
    }
    return mix(slate,back,smoothstep(.16,.51,uv.y));
}
// Angular clearance for the extended emitters
float visibility(vec3 p,vec3 v){
    float d=.012,clearance=1.;
    for(int j=0;j<42;j++){
        float h=map(p+d*v).x;
        clearance=min(clearance,9.*h/d);
        if(h<.0004 || d>2.7 || p.y+d*v.y>1.45)break;
        d+=max(.004,h);
    }
    return smoothstep(.0,1.,clearance);
}
vec3 picture(vec2 xy){
    vec2 uv=(2.*xy-iResolution.xy)/iResolution.y;
    vec3 ro=vec3(1.05,1.78,6.3);
    vec3 rd=cameraRay(cameraMatrix(ro,vec3(0,.255,0),0.),uv,4.52);
    vec3 hit=raymarch(ro,rd,3.8,9.,.94);
    if(hit.x<0.)return bench(ro,rd,uv);
    vec3 p=ro+hit.x*rd;
    vec3 n=calcNormal(p,FILTER*hit.x);
#if DEBUG_MODE == 2
    return .5+.5*n;
#endif
    vec3 w=reflect(rd,n);
    float f=pow(1.-clamp(dot(n,-rd),0.,1.),5.);
    float ao=calcAO(p,n,.22);
    float vis=visibility(p+.005*n,w);
    if(hit.y>1.5){
        float r=length(p.xz);
        // Brushing follows the lathe path across the rolled lip.
        float line=valueNoise(vec2(285.*(r+p.y),.4));
        float patina=smoothstep(.56,.86,valueNoise(p*4.)+.24*valueNoise(p*44.));
        float brush=valueNoise(vec2(r+p.y,p.x+.2*p.z)*vec2(175.,4.));
        w=normalize(w+.081*(brush-.5)*vec3(p.x,1.,p.z));
        float tarnish=valueNoise(p*7.)+.34*valueNoise(p*50.);
        vec3 cu=mix(vec3(.24,.058,.014),vec3(.94,.43,.142),line*.48+tarnish*.35);
        cu=mix(cu,vec3(.13,.056,.021),patina*.54);
        vec3 light=studio(w)+.24*studio(normalize(w+.17*n))+.11*studio(normalize(w-.16*n))+.1;
        light*=.66+.46*brush;
        light+=vec3(.08,.072,.058)*smoothstep(-.12,-.04,p.y);
        return ao*cu*light*(.052+.41*vis)*(.55+.45*smoothstep(-.19,-.106,p.y));
    }
    vec3 light=studio(w)*vis;
    // One extra specular hit for the inverted peaks in the pool.
    if(vis<.99){
        vec3 bounce=raymarch(p+.006*n,w,.012,1.8,.93);
        if(bounce.x>0.){
            vec3 q=p+.006*n+w*bounce.x;
            vec3 m=calcNormal(q,FILTER*(hit.x+bounce.x));
            vec3 v=reflect(w,m);
            light+=(1.-vis)*studio(v)*visibility(q+.006*m,v)
                *(bounce.y>1.5?vec3(.65,.25,.09):vec3(.14)+.5*pow(max(0.,1.-abs(dot(m,w))),5.));
        }
    }
    return (.4+.6*ao)*(vec3(.001,.002,.003)+mix(vec3(.054,.069,.084),vec3(.74),f)*(light+.025*studio(w)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 c=vec3(0);
    for(int i=0;i<SAMPLES;i++){
        vec3 sampleColor=picture(fragCoord+aaOffset(i));
#if DEBUG_MODE == 0
        sampleColor=tonemapAgX(1.65*sampleColor);
#endif
        c+=sampleColor;
    }
#if DEBUG_MODE == 2
    fragColor=vec4(c/float(SAMPLES),1.);
    return;
#endif
    fragColor=vec4(linearToSrgb(c/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
