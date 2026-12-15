#version 300 es
// mat3 splatCov3D(vec3 axis, float sigmaAlong, float sigmaAcross) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-176-splatCov3D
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
// Last drink before the sun — orthographic macro
// @render time=1.5
#define DEBUG_MODE 0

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

// ---- shader-skills library: splat ----
// Build a symmetric 3D covariance matrix aligned to `axis` with longitudinal std-dev `sigmaAlong` and transverse std-dev `sigmaAcross` (both in world units).
mat3 splatCov3D(vec3 axis, float sigmaAlong, float sigmaAcross) {
    float len2 = dot(axis, axis);
    vec3 u = (len2 > 1e-12) ? axis * inversesqrt(len2) : vec3(0.0, 1.0, 0.0);
    float s1 = max(sigmaAlong, 1e-6);
    float s2 = max(sigmaAcross, 1e-6);
    float v1 = s1 * s1;
    float v2 = s2 * s2;
    return v2 * mat3(1.0) + (v1 - v2) * outerProduct(u, u);
}
// Build a symmetric 3D covariance matrix from an orthonormal frame `basis` and per-axis std-devs `sigma`.
mat3 splatCov3D(mat3 basis, vec3 sigma) {
    vec3 s = max(sigma, vec3(1e-6));
    mat3 m = mat3(basis[0] * s.x, basis[1] * s.y, basis[2] * s.z);
    return m * transpose(m);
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
const int BRISTLES = 1460; // per segment
const float WIDTH = .00111; // world standard deviation
const float REACH = .095;
const vec3 SUN = vec3(1.,.55,.19);
float bell(float x){return exp(-x*x);}
float sq2(vec2 v){return dot(v,v);}
float phase,px,drink;
vec3 grove(vec2 p){
    vec2 uv=p+vec2(.02*sin(phase),.01*cos(phase));
    float f=valueNoise(uv*1.45+7.)+.4*valueNoise(uv*3.3);
    vec3 c=mix(vec3(.001,.004,.007),vec3(.023,.105,.094),smoothstep(.25,1.13,f));
    float sun=exp(-1.45*sq2(p-vec2(-.88,1.08)));
    c+=sun*vec3(.39,.219,.04)*f*f;
    for(int i=0;i<73;i++){
        vec3 h=hash33(vec3(i,21,6));
        vec2 d=uv-(h.xy-.5)*vec2(4,2.5)+.014*vec2(sin(phase+h.z*6.),0.);
        float r=.036+.21*h.z;
        float b=length(d)/r;
        float disk=1.-smoothstep(.74-.42*h.z,1.18+.45*h.z,b);
        c+=mix(vec3(.08,.23,.18),SUN,sqrt(sun))*disk*(.026+sun*1.36)*(.14+h.x);
    }
    return c*(.74+.27*p.y);
}
float blade(float x){return -.42+.145*x-.066*x*x;}
float wave(float i){return sin(phase+.55*i);}
vec2 joint(float i){
    float neck=smoothstep(7.,11.,i);
    float x=-1.19+.188*i+.032*wave(i)+neck*REACH*drink;
    float lift=.112*pow(.5+.5*wave(i-2.),3.)*(1.-neck);
    return vec2(x,blade(x)+.298+lift+neck*(.103-.17*drink));
}
// Rounded projected joints, including the hooked ends of the prolegs.
vec3 link(vec3 c,vec2 p,vec2 a,vec2 b,float r,float s,vec3 base){
    vec2 v=b-a;
    float u=clamp(dot(p-a,v)/max(sq2(v),1e-7),0.,1.);
    vec2 d=p-a-u*v;
    float w=mix(r,s,u);
    float x=dot(d,vec2(-v.y,v.x))/(w*max(length(v),.0001));
    vec3 light=base*(.17+.84*bell((x+.51)*2.))+.104*SUN*bell((x+.65)*7.);
    return mix(c,light,1.-smoothstep(w-px,w+px,length(d)));
}
vec3 legs(vec3 c,vec2 p){
    for(int i=0;i<11;i++){
        if(i==1||i==6||i==7)continue;
        float id=float(i);
        vec2 hip=joint(id)-vec2(0.,.12);
        float x=-1.19+.188*id+(i>7?.082:-.04);
        vec2 toe=vec2(x,blade(x)+.009);
        vec2 knee=mix(hip,toe,.53)+vec2(i>7?-.049:.032,.0);
        float w=i>7?.034:.052;
        c*=1.-.87*exp(-sq2((p-toe)*vec2(13.,70.)));
        c=link(c,p,hip,knee,w*1.2,w,vec3(.12,.039,.009));
        c=link(c,p,knee,toe,w,.018,vec3(.071,.026,.01));
        c=link(c,p,toe,toe+vec2(.031,-.005),.021,.005,vec3(.031,.014,.01));
    }
    return c;
}
vec3 leaf(vec2 p,vec3 c){
    float y=p.y-blade(p.x);
    float edge=.116+.017*sin(5.*p.x)+.007*valueNoise(p*64.);
    if(y>edge+.022)return c;
    float focus=smoothstep(.015,.30,abs(y));
    float u=p.x+.14*sin(6.*y)+.046*valueNoise(p*4.);
    float v=y+.021*sin(3.*u)+.004*valueNoise(p*19.);
    vec2 st=vec2(u-.82*v,v);
    float cell=valueNoise(st*vec2(107.,193.));
    float vein=abs(fract(4.9*(u-.69*v+.23*valueNoise(st*3.)))-.5);
    float fiber=valueNoise(st*vec2(13.,168.));
    float grain=mix(.46*cell+.54*fiber,.5,focus);
    float ribs=(bell(vein*19.)+.34*bell(vein*6.))*(1.-.76*focus);
    vec3 base=mix(vec3(.008,.036,.008),vec3(.22,.38,.041),.34*grain+.52*valueNoise(st*6.)+.14*ribs);
    base*=.43+grain*grain*1.28+.23*ribs;
    base+=vec3(.19,.25,.055)*bell((v+.11)*53.);
    base+=vec3(.13,.21,.23)*bell((v+.15)*25.)*grain*grain;
    base+=SUN*(.25+grain)*bell((y-edge)*145.);
    base*=.13+.96*smoothstep(-.42,.08,y);
    float shade=0.;
    for(int i=0;i<11;i++){
        vec2 j=joint(float(i));
        shade+=exp(-sq2(vec2((p.x-j.x-.087)*4.9,(y+.024)*9.)))*bell((j.y-blade(j.x)-.26)*6.);
    }
    base*=exp(-1.53*shade);
    return mix(c,base,1.-smoothstep(edge-.006,edge+.006,y));
}
// Backlit meniscus with an inverted strip of foliage and focused sunlight.
vec3 dew(vec3 c,vec2 p,float x,float r){
    vec2 d=(p-vec2(x,blade(x)))/r;
    d.y-=(.145-.132*x)*d.x;
    if(dot(d,d)>10.)return c;
    c*=1.-.88*exp(-sq2((d-vec2(.39,0))*vec2(.81,3.7)));
    c+=SUN*.92*exp(-sq2((d-vec2(.81,-.09))*vec2(2.7,9.)));
    vec2 q=(d-vec2(0.,.64))*vec2(1.,1.17);
    float a=length(q);
    float z=sqrt(max(0.,1.-a*a));
    float horizon=q.y+.22*q.x-.55*q.x*q.x+.14;
    vec3 b=mix(vec3(.003,.021,.021),vec3(.133,.255,.014),smoothstep(-.082,.078,horizon));
    b+=vec3(.24,.35,.058)*bell(horizon*26.);
    b+=vec3(.17,.29,.33)*bell((a-.89)*18.)*smoothstep(.15,.65,q.y);
    b+=SUN*.42*bell((horizon-.23)*42.)*z;
    b+=vec3(.41,.6,.77)*bell((d.y-.035)*29.)*z;
    b+=SUN*2.4*exp(-sq2((q-vec2(.33,-.46))*vec2(3.8,6.)));
    b*=.12+.88*z;
    b+=vec3(.32,.53,.62)*bell((a-.94)*17.)*max(0.,-q.x);
    b+=vec3(7.,5.,2.)*exp(-sq2((q-vec2(-.43,.58))*vec2(8.,15.)));
    b+=vec3(.55,.91,1.)*bell((a-.83)*24.)*max(q.x,0.);
    b+=vec3(2.)*bell(length(q-vec2(-.23,.62))*24.);
    return mix(c,b,smoothstep(-.1,.04,d.y)*(1.-smoothstep(1.-px/r,1.+px/r,a)));
}
vec3 face(vec3 c,vec2 p){
    vec2 h=joint(10.)+vec2(.158,-.062);
    vec2 d=p-h;
    if(length(d)>.35)return c;
    vec2 chin=h+vec2(.091,-.084);
    vec2 jaw=chin+vec2(.067,-.05+.016*sin(phase*2.));
    c=link(c,p,chin,jaw,.048,.023,vec3(.23,.052,.006));
    c=link(c,p,jaw,jaw+vec2(.031,-.003),.021,.004,vec3(.064,.015,.007));
    vec2 q=d/vec2(.169,.166);
    q.x+=.13*q.y*q.y;
    float a=length(q);
    float pit=valueNoise(q*26.);
    vec3 b=vec3(.062,.018,.006)*(.15+.56*max(0.,q.y)+.29*pit);
    float ridge=q.y+.19*q.x-.14*q.x*q.x+.025*pit;
    b*=1.-.72*bell((ridge+.35)*36.);
    b+=SUN*.76*bell((a-.96)*17.)*max(q.y,0.);
    b+=vec3(.25,.35,.42)*bell((ridge-.54)*8.)*bell((q.x-.13)*1.8)*(.26+.89*pit);
    b+=vec3(.41,.56,.69)*bell((a-.87)*20.)*max(0.,q.x)*(.28+pit);
    b+=SUN*1.1*exp(-sq2((q-vec2(-.26,.71))*vec2(6.,13.)));
    c=mix(c,b,1.-smoothstep(.98,1.02,a));
    for(int i=0;i<5;i++){
        float t=float(i)*.76;
        vec2 e=q-vec2(.29+.31*cos(t),-.24+.32*sin(t));
        float r=.063+.036*sin(t);
        c=mix(c,vec3(.003)+vec3(1.2,1.3,1.4)*bell(length(e/r-vec2(-.29,.42))*3.),1.-smoothstep(r-.018,r+.018,length(e)));
    }
    vec2 feel=h+vec2(.142,-.034);
    return link(c,p,feel,feel+vec2(.089,.033+.034*cos(phase*2.)),.013,.005,vec3(.3,.089,.016));
}
float girth(float i){return .223-.069*pow(abs(i-5.)/5.,3.);}
vec3 pigment(float i){return i>1.5&&i<8.5?vec3(.53,.079,.006):vec3(.009,.006,.005);}
void coat(inout vec3 col,vec2 p,float id,int layer){
    float size=girth(id);
    vec2 q=p-joint(id);
    if(abs(q.x)>.64||abs(q.y)>.69)return;
    if(layer<0){
        vec2 xy=q/vec2(.158,size);
        float z=sqrt(max(0.,1.-sq2(xy)));
        vec3 body=pigment(id)*(.014+.16*max(0.,xy.y+.25))*(.24+.76*z);
        col=mix(col,body,1.-smoothstep(.91,1.,length(xy)));
        return;
    }
    for(int j=0;j<BRISTLES/2;j++){
        vec3 h=hash33(vec3(id,j,layer));
        vec3 k=hash33(vec3(id,j,layer+5));
        float a=mix(-.26,1.16,h.x)+float(layer)*1.28;
        if(j%2==0)a=3.141593-a;
        float side=cos(a);
        vec3 n=vec3(1.42*(h.y-.5),side,sin(a));
        vec3 root=n*vec3(.163,size*.87,.18);
        float len=(.081+.174*h.z+.123*pow(k.x,9.))*(.8+.2*side);
        len*=.96+.078*sin(id*4.+a*4.);
        float sweep=-.29+.11*sin(id*5.+a*7.)+.089*sin(phase+id*.51+a)+.49*smoothstep(8.,11.,id);
        vec3 axis=normalize(n+vec3(sweep+.68*(k.x-.5),.77*(k.y-.5),.16));
        vec2 d=q-root.xy-.48*len*axis.xy;
        if(abs(d.x)>.29||abs(d.y)>.29)continue;
        // Bend across the projected tangent. Keep the root fixed as the tip flexes.
        float bend=clamp(dot(d,axis.xy)/(len*sq2(axis.xy)+.004),-.7,.7);
        d.x-=len*(bend*bend-.23)*(.26*(k.z-.5)+.082*cos(phase+id*.57+a));
        mat3 cov=splatCov3D(axis,len*.225,WIDTH*(.48+.82*k.z));
        mat2 C=mat2(cov);
        mat2 F=C+mat2(.18*px*px);
        float m=dot(d,inverse(F)*d);
        if(m>10.)continue;
        float w=exp(-.5*m)*sqrt(max(0.,determinant(C)/determinant(F)));
        float u=dot(d,axis.xy)/(len*sq2(axis.xy)+.0001);
        float key=clamp(.43+.66*side-.32*n.x,0.,1.);
        float rim=bell((a-.15)*2.53);
        float glint=bell((dot(axis,vec3(-.45,.73,.52))-.19)*5.);
        vec3 color=pigment(id)*(.018+1.93*key*key)+SUN*rim*(.68+2.1*h.y)+vec3(.22,.32,.44)*(.066+glint)*(.18+key)*(.36+.5*h.z);
        color*=(.09+2.57*k.y*k.y)*(.16+smoothstep(-.35,.29,u));
        color+=SUN*rim*.64*bell((u-.32)*6.);
        color*=.86+.21*cos(a*14.+id*3.);
#if DEBUG_MODE == 5
        color=vec3(w);
#endif
        col=mix(col,color,w*.974);
    }
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    px=2./iResolution.y;
    phase=6.283185307*fract(iTime/3.);
    drink=.5-.5*cos(phase);
    vec3 c=leaf(p,grove(p));
    c=legs(c,p);
    c=dew(c,p,1.245,.128);
    c=dew(c,p,1.49,.042);
    c=face(c,p);
    for(int layer=-1;layer<=1;layer++)
        for(int i=0;i<11;i++)coat(c,p,float(i),layer);
    c*=1.22*exp(-.19*dot(p,p));
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
