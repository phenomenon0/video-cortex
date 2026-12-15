#version 300 es
// float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-206-fresnelDielectric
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

// ---- shader-skills library: water ----
// Exact unpolarized dielectric Fresnel for a positive incident cosine and positive refractive indices. Returns 1 for total internal reflection. Caller chooses etaIncident/etaTransmitted for the ray's side.
float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) {
    float ci = clamp(abs(cosIncident),0.0,1.0);
    float ei = max(etaIncident,0.000001), et = max(etaTransmitted,0.000001);
    if (abs(ei-et)<0.0000001) return 0.0;
    float sinT2 = (ei*ei)/(et*et)*max(0.0,1.0-ci*ci);
    if (sinT2>=1.0) return 1.0;
    float ct = sqrt(max(0.0,1.0-sinT2));
    float rs = (ei*ci-et*ct)/max(ei*ci+et*ct,0.000001);
    float rp = (et*ci-ei*ct)/max(et*ci+ei*ct,0.000001);
    return clamp(0.5*(rs*rs+rp*rp),0.0,1.0);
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
// Morpho | First light
// @render time=0.25
const float waterIndex=1.333;
const int samples=32;
float phase;
vec3 sun;
const vec3 amber=vec3(1.,.49,.145);
const vec3 hero=vec3(-.235,0.,.566);
const float radius=.628;

// Distant black-eyed Susan, imaged upside down through the water.
vec3 bloom(vec3 d,vec3 bg){
    if(d.y<.15)return bg;
    vec2 p=d.xz/d.y-vec2(-.04+.075*sin(phase),-.183+.018*cos(phase));
    float stem=abs(p.x+.13*p.y+.14*p.y*p.y);
    if(p.y<0.)bg=mix(bg,vec3(.021,.083,.014),1.-smoothstep(.009,.019,stem));
    p.y*=1.18;
    float r=length(p);
    if(r>.54)return bg;
    float a=atan(p.y,p.x+1e-7);
    for(int i=0;i<2;i++){
        float u=a*2.228169+.5*float(i)+.13*sin(5.*a);
        float h=hash12(vec2(mod(floor(u+.5),14.),float(i)));
        float f=fract(u+.5)-.5;
        float t=r/(.337+.146*h-.046*float(i));
        float w=f*(.87+.24*h);
        float edge=length(vec2((t-.49)*2.,w*2.37))+.04*sin(f*18.);
        float folds=(.61+.23*cos(10.*f+2.*t)+.09*sin(29.*f+h)+.07*cos(f*53.))*(1.-.56*smoothstep(.24,.42,abs(f)));
        vec3 petal=mix(vec3(.45,.051,.001),vec3(5.6,1.67,.015),smoothstep(.18,.9,t))*folds*(.36+.64*float(i));
        bg=mix(bg,petal,1.-smoothstep(.95,1.015,edge));
    }
    // Spiral rows of pollen-bearing florets
    vec2 florets=vec2(13.*a+180.*r,21.*a-150.*r)/6.283185;
    vec2 seed=floor(florets);
    float pollen=1.-smoothstep(.07,.44,length(fract(florets)-.5));
    vec3 disc=vec3(.027,.006,.002)+vec3(2.4,.74,.02)*pollen*(.14+hash12(seed))*smoothstep(.012,.09,r);
    return mix(disc,bg,smoothstep(.096,.104,r+.009*sin(36.*a)));
}
vec3 dawn(vec3 d){
    float l=max(dot(d,sun),0.);
    float v=valueNoise(d*5.+vec3(.12*sin(phase),0.,0.));
    float a=v+.46*valueNoise(13.*d)+.24*valueNoise(32.*d);
    vec3 col=mix(vec3(.001,.009,.013),vec3(.065,.22,.19),v*v);
    col+=vec3(.31,.48,.66)*smoothstep(.93,1.25,a);
    col+=amber*(.08+4.*pow(l,9.))*smoothstep(.8,1.16,a);
    col+=amber*(1.3*pow(l,32.)+38.*pow(l,390.)+3100.*pow(l,4200.));
    return col*mix(.18,1.,smoothstep(-.17,.17,d.z));
}
// Far hedgerow seen beyond the scalloped margin.
vec3 hedge(vec2 p){
    vec3 col=vec3(.002,.012,.016);
    float glow=exp(-2.*length(p-vec2(-1.22,.87)));
    col+=glow*vec3(1.26,.43,.055);
    col*=.43+.64*valueNoise(p*3.+.05*sin(phase))+.26*valueNoise(p*7.);
    col+=vec3(.004,.026,.023)*valueNoise(p*5.);
    for(int i=0;i<38;i++){
        vec2 seed=hash22(vec2(float(i),32.));
        vec2 pos=vec2(4.*seed.x-2.,.15+seed.y);
        float r=.032+.174*hash12(seed*48.);
        float d=length(pos-p)/r;
        vec3 tint=mix(vec3(.05,.19,.22),amber,exp(-abs(pos.x+1.23)*1.8));
        col+=tint*(1.-smoothstep(.86,1.12,d))*(.014+pow(seed.y,4.)*.55)*(.73+.4*d*d);
    }
    return col;
}
// Two adjacent courses overlap. Each scale has a fluted face and toothed lip.
vec3 wing(vec2 p,vec3 view){
    float x=p.x+.47*p.y;
    float y=p.y-.29*p.x+.11*sin(2.3*x)+.13*valueNoise(p*2.);
    vec2 q=vec2(x*12.,y*10.);
    float lane=floor(q.x);
    vec3 col=vec3(0.);
    float hue=sin(y*5.+1.2*x+2.*view.x+0.31*sin(phase))*.5+.5;
    float flash=pow(max(0.,cos(2.4*y+.7*x+view.y*2.+.34*sin(phase))),6.);
    float vein=min(abs(y+.69),min(abs(y-.54),abs(y-.54-max(0.,x-.39)*.56)));
    float band=abs(x-.78+.22*sin(3.*y)+.22*valueNoise(5.*p));
    for(int k=0;k<2;k++){
        float i=lane+1.-float(k);
        float row=q.y+.45*sin(i*1.7)+.2*sin(q.x*1.3);
        vec2 id=vec2(i,floor(row));
        vec2 h=hash22(id);
        vec2 f=vec2(q.x-i,fract(row)-.5);
        f.y+=.08*(h.x-.5)+.09*f.x*(h.y-.5);
        float tip=f.x-.29-.37*h.y+1.31*f.y*f.y+.052*cos(f.y*24.+h.x);
        float edge=max(tip,abs(f.y)-.48);
        float rib=.5+.5*cos(32.*f.y+1.8*h.y);
        float relief=(.35+.65*smoothstep(-.92,-.25,f.x))*(.48+.48*cos(3.2*f.y)+.15*rib);
        vec3 pigment=mix(vec3(.009,.035,.28),vec3(.002,.37,.48),hue);
        pigment=mix(pigment,vec3(.96,.34,.032),1.-smoothstep(.105,.17,band+.1*h.x));
        pigment=mix(vec3(.008,.005,.017),pigment,smoothstep(.018,.086,vein-.026*h.y));
        vec3 face=pigment*(.33+h.x*h.x*1.42)*(.29+1.9*flash)*relief;
        face+=vec3(.27,.6,.86)*(.17+.95*flash)*smoothstep(-.103,0.,tip)*h.y;
        float lip=smoothstep(-.14,0.,tip);
        float blaze=pow(max(0.,cos(f.y*3.+h.x*3.+view.x*3.)),14.);
        face+=amber*(.22*pow(h.x,14.)*rib+1.7*lip*blaze*h.y*h.y);
        face*=.77+.23*cos(f.y*23.+h.x);
        col=mix(col,face,1.-smoothstep(-.04,.018,edge));
    }
    return col;
}
float shade(vec2 p,vec3 c,float r){
    vec2 v=(p-c.xy)/r;
    float contact=length(v)-sqrt(1.-c.z*c.z/(r*r));
    vec3 u=vec3(v,-c.z/r);
    float shadow=length(cross(u,sun));
    // Concentrated light along the downstream edge of the footprint.
    vec2 delta=v+1.09*sun.xy;
    float focus=length(delta*vec2(1.,1.65));
    return (.055+.945*smoothstep(.0,.53,abs(contact)))*(.18+.82*smoothstep(.68,1.34,shadow)+8.6*exp(-12.*focus*focus));
}
const vec3 smallDrop=vec3(.76,-.41,.171);
const vec3 bead=vec3(1.243,-.67,.057);
vec3 ground(vec2 p,vec3 v){
    return wing(p,v)*shade(p,hero,radius)*shade(p,smallDrop,.192)*shade(p,bead,.078);
}
vec3 outside(vec3 o,vec3 d){
    if(d.z<-.001){
        vec2 p=o.xy-o.z*d.xy/d.z;
        float edge=1.23+.13*sin(p.x*4.)+.06*p.x-p.y;
        if(edge>0.){
            // Filter the distant margin in the secondary image.
            float clarity=smoothstep(.0,.32,edge);
            return mix(bloom(d,dawn(d)),ground(p,-d),clarity);
        }
    }
    return bloom(d,dawn(d));
}
bool dew(vec3 o,vec3 ray,vec3 c,float r,out vec3 color){
    vec3 p=o-c;
    float b=dot(p,ray);
    float disc=b*b-dot(p,p)+r*r;
    if(disc<=0.)return false;
    vec3 h=o-ray*(b+sqrt(disc));
    if(h.z<=0.)return false;
    vec3 n=(h-c)/r;
    float F=fresnelDielectric(max(-dot(ray,n),0.),1.,waterIndex);
    color=F*outside(h,reflect(ray,n));
    vec3 t=refract(ray,n,1./waterIndex);
    float weight=1.-F;
    for(int j=0;j<4;j++){
        vec3 hit=h-2.*dot(h-c,t)*t;
        if(hit.z<=0.){
            color+=weight*ground(h.xy-t.xy*h.z/t.z,-t);
            break;
        }
        vec3 m=(hit-c)/r;
        float G=fresnelDielectric(max(dot(m,t),0.),waterIndex,1.);
        if(G<1.)color+=weight*(1.-G)*outside(hit,refract(t,-m,waterIndex));
        weight*=G;
        if(weight<.001)break;
        t=reflect(t,m);
        h=hit;
    }
    return true;
}
vec3 photo(vec2 uv,vec2 lens){
    float c=.242+.025*sin(phase);
    float s=sqrt(1.-c*c);
    float yaw=.098*cos(phase);
    vec3 right=vec3(cos(yaw),sin(yaw),0.);
    vec3 dir=vec3(-s*right.y,s*right.x,-c);
    vec3 up=cross(right,dir);
    vec3 o=right*uv.x+up*(uv.y+.45)+dir*(-.27);
    vec3 ray=normalize(dir+.006*(lens.x*right+lens.y*up));
    vec3 col;
    if(dew(o,ray,hero,radius,col))return col;
    if(dew(o,ray,smallDrop,.192,col))return col;
    if(dew(o,ray,bead,.078,col))return col;
    vec2 p=o.xy-ray.xy*o.z/ray.z;
    if(p.y>1.23+.13*sin(p.x*4.)+.06*p.x)return hedge(uv);
    return ground(p,-ray);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    sun=normalize(vec3(-.68+.12*sin(phase),.78,1.14));
    vec3 col=vec3(0.);
    for(int j=0;j<samples;j++){
        float f=float(j)+.5;
        vec2 lens=sqrt(f/float(samples))*vec2(cos(2.4*f),sin(2.4*f));
        vec2 off=fract(f*vec2(.754877,.56984))-.5;
        vec2 uv=(2.*(fragCoord+off)-iResolution.xy)/iResolution.y;
        col+=tonemapAgX(photo(uv,lens)*1.39/(1.+.21*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col/float(samples))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
