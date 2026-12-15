#version 300 es
// vec3 valueNoiseD(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-031-valueNoiseD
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
// Black strand
// @render time=1.2
#define DEBUG_MODE 0 // 2 water normals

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

// ---- shader ----
const float PERIOD=3.;
const float RIPPLE_HEIGHT=.016;
const float EXPOSURE=1.55;
const mat2 R=mat2(.8,.6,-.6,.8);
float lace(vec2 p){
    float v=0., a=.5;
    for(int i=0;i<6;i++){
        v+=a*(valueNoiseD(p).x-.5);
        p=R*p*2.08+3.5;
        a*=.57;
    }
    return v;
}
vec3 sea(vec2 p,float t){
    mat2 m=mat2(5.,0.,0.,12.);
    vec3 h=vec3(0);
    float a=RIPPLE_HEIGHT;
    for(int i=0;i<6;i++){
        float b=t+float(i)*2.;
        vec3 z=valueNoiseD(m*p+.65*vec2(cos(b),sin(b)));
        // Chain rule for q = m*p + drift, with the gradient written as a row.
        h+=a*vec3(z.x-.5,z.yz*m);
        m=R*m*2.03;
        a*=.46;
    }
    return h;
}
// Basalt outcrops, in local island coordinates
float tor(vec2 p,vec2 center,vec2 size,float angle){
    p-=center;
    vec2 u=vec2(cos(angle),sin(angle));
    p=abs(vec2(dot(p,u),dot(p,vec2(-u.y,u.x)))/size);
    return (1.-pow(dot(p*p,p*p),.25))*size.y;
}
float reef(vec2 p){
    float r=tor(p,vec2(-.61,.12),vec2(.305,.205),.74);
    r=max(r,tor(p,vec2(-.39,.34),vec2(.21,.105),.41));
    r=max(r,tor(p,vec2(-.9,-.025),vec2(.145,.096),.34));
    r=max(r,tor(p,vec2(-.55,-.073),vec2(.115,.066),.93));
    r=max(r,tor(p,vec2(-.05,.54),vec2(.11,.077),.65));
    r=max(r,tor(p,vec2(.13,.62),vec2(.047,.041),.95));
    r=max(r,tor(p,vec2(.86,-.56),vec2(.158,.115),-.18));
    r=max(r,tor(p,vec2(1.11,-.42),vec2(.082,.051),.24));
    r=max(r,tor(p,vec2(.68,-.69),vec2(.073,.056),.7));
    return r;
}
float basalt(vec2 p){
    float r=reef(p);
    if(r<-.18)return r;
    vec2 q=R*p;
    float a=lace(q*vec2(10,8));
    float b=lace(q*vec2(35,20));
    float ledge=r+.101*a+.037*b;
    float fault=abs(fract(q.x*9.+.2*lace(p*9.))-.5);
    return 1.18*ledge-.026*exp(-fault*15.)-.015*abs(lace(p*26.));
}
// Distance to bubble wall
float silk(vec2 p){
    vec2 d=vec2(5.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(p)+vec2(i,j);
        vec2 r=id+.1+.8*hash22(id)-p;
        float f=dot(r,r);
        d=vec2(min(d.x,f),min(d.y,max(d.x,f)));
    }
    return sqrt(d.y)-sqrt(d.x);
}
// Shelves trap dark mineral grains behind the last high water line.
float sq(float a){return a*a;}
vec3 coast(vec2 p,float t){
    vec3 h=sea(p,t);
    float r=reef(p), rock=basalt(p);
    float shelter=exp(-max(0.,-r)*8.);
    float y=p.y+.36*p.x+.27*lace(p*1.42)+.06*sin(4.*p.x);
    float surge=t+1.3*p.x+.35*sin(2.*p.x);
    float run=.124*sin(surge)+.023*sin(2.*surge);
    vec2 q=p-vec2(.034*cos(t),run);
    float edge=y+.32+run+.09*lace(q*6.)+.07*shelter;
    float phase=5.6*(y+.16*lace(p*3.)+.17*shelter)+t-3.;
    float crest=pow(.5+.5*cos(phase),13.)*smoothstep(-.21,.25,y);
    float swash=exp(-max(edge,0.)*5.);
    // Orbital displacement in open water gives way to shoreward run-up.
    float swell=5.6*(p.y+.36*p.x)+t-3.;
    vec2 orbital=p+vec2(.015,.062)*sin(swell);
    vec2 flow=mix(q,orbital,smoothstep(-.28,.48,p.y+.36*p.x))+.006*h.yz;
    float f=lace(flow*7.);
    float b=lace(flow*31.);
    vec2 drift=flow+vec2(.06*f,.04*b);
    float wall=silk(drift*vec2(14.,23.)+f*1.2);
    float web=silk(drift*vec2(33.,46.));
    float surf=.43*crest+.40*swash+.39*shelter+.39*f+.19*b+.07*exp(-web*8.);
    float foam=smoothstep(.135,.33,surf-.31*wall);
    float spume=smoothstep(.32,.53,surf+.26*b);
    vec3 n=normalize(vec3(-h.yz+vec2(.36,1.)*.23*sin(phase),1.));
    vec3 l=normalize(vec3(-.84,.36,.36));
    vec3 sun=vec3(1.,.62,.31);
    vec3 halfV=normalize(l+vec3(0,0,1));
    float spec=max(0.,dot(n,halfV));
    float flash=exp(-sq((p.x+.88+.39*p.y)*1.35));
    float depth=smoothstep(-.27,1.1,y+f*.3-.48*shelter+.15*lace(p*3.));
    vec3 water=mix(vec3(.018,.23,.19),vec3(.001,.026,.054),depth);
    water*=.68+.66*dot(n,l)+h.x*15.;
    water+=vec3(.03,.06,.105)*(.5+n.y);
    water+=sun*(.14+flash*3.)*(5.*pow(spec,66.)+.38*pow(spec,13.));
    vec3 white=mix(vec3(.09,.22,.31),vec3(1.38,1.18,.92),clamp(.48+.48*dot(n,l)+b+.37*sin(phase)+.11*exp(-web*5.),0.,1.));
    water=mix(water*(1.-.45*smoothstep(.15,.32,surf)),white,foam*.85+.15*spume);
    water+=sun*spume*(.28+.44*b);
    float grain=hash12(floor(p*265.));
    float wet=smoothstep(-.78,-.44,y+.045*lace(p*9.));
    vec3 sand=vec3(.039,.032,.032)*(.84+.47*grain+.38*lace(p*14.)+.48*lace(vec2(p.x*4.,y*25.)))*(1.-wet*.64);
    sand+=wet*(vec3(.047,.068,.091)+sun*(.04+.8*flash)*(.73+.44*lace(vec2(p.x*6.,y*79.))+grain*.14));
    float line=y+.047*lace(p*11.)+.017*lace(p*53.);
    sand*=1.-.32*exp(-abs(line+.61)*72.)-.19*exp(-abs(line+.65)*86.);
    sand+=vec3(.058,.042,.028)*smoothstep(.88,.99,grain)*exp(-abs(line+.62)*16.);
    sand*=1.-.65*exp(-abs(edge+.008)*87.);
    vec3 col=mix(sand,water,smoothstep(-.005,.005,edge));
    if(r>-.55){
        float sh=1.;
        for(int i=1;i<=12;i++){
            float s=.005*float(i*i);
            sh=min(sh,smoothstep(-.34,.26,(max(rock,0.)+s*l.z-basalt(p+l.xy*s))/s));
        }
        vec2 e=vec2(.004,0);
        vec3 nr=normalize(vec3(basalt(p-e)-basalt(p+e),basalt(p-e.yx)-basalt(p+e.yx),.008));
        float glint=max(0.,dot(nr,halfV));
        float damp=1.-smoothstep(.0,.065,rock+.013*sin(phase)*smoothstep(-.05,.06,edge));
        vec3 stone=vec3(.055,.045,.041)*(.78+lace(p*33.)+.32*grain)*(1.-.63*damp);
        stone*=vec3(.32,.48,.68)+sun*max(0.,dot(nr,l))*sh*3.1;
        stone+=sh*sun*(.12+.74*damp)*pow(glint,22.)+vec3(.014,.026,.039)*damp*nr.z;
        col*=mix(vec3(.29,.47,.59),vec3(1),sh);
        col*=1.-.64*exp(-abs(rock)*62.);
        col=mix(col,stone,smoothstep(-.004,.005,rock-smoothstep(-.04,.07,edge)*(.009*sin(phase)+.006*foam)));
    }
#if DEBUG_MODE == 2
    return .5+.5*n;
#endif
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 o=vec2(i%2,i/2)*.5-.25;
        vec2 p=(2.*(fragCoord+o)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapAgX(max(vec3(0),coast(p,6.2831853*fract(iTime/PERIOD)))*EXPOSURE);
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
