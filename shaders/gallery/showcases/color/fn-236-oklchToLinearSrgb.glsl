#version 300 es
// vec3 oklchToLinearSrgb(vec3 lch) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-236-oklchToLinearSrgb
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
// After rain — peacock covert in a moving strip of light
// @render time=0.0
#define DEBUG_MODE 0 // 5 coverage | 6 illumination
#define SAMPLES 3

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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
// OkLCh (lightness, chroma, hue in radians) -> linear sRGB. Hue sweeps keep lightness constant. L about 0.4-0.9, C about 0.05-0.2 stays mostly in gamut.
vec3 oklchToLinearSrgb(vec3 lch) {
    return oklabToLinearSrgb(vec3(lch.x, lch.y * cos(lch.z), lch.y * sin(lch.z)));
}

// ---- shader ----
const float CHROMA=.110;
float bell(float x){return exp(-x*x);}
// Suspended lacy barbs behind the eye. Different root, bend and free length.
vec3 fringe(vec2 p,float t,vec3 bg,float px){
    float sg=sign(p.y);
    float y=abs(p.y);
    for(int i=0;i<34;i++){
        vec3 r=hash32(vec2(i,sg*17.));
        float root=-1.99+.031*float(i);
        float u=(p.x-root)/(.84+1.56*r.x);
        if(u<0. || u>1.)continue;
        float h=(.56+.51*r.y+.49*r.x)*u*(2.-u);
        h+=u*u*(.15*sin(u*9.+r.x*4.+sg)+.09*sin(t+3.*u+r.y*4.));
        // Let long free ends turn back into the train.
        float cap=1.16-.50*sg*p.x+.064*sg*p.x*p.x;
        float gap=max(.0,h-cap+.26);
        h-=gap*gap/(gap+.26);
        float d=y-h;
        float w=(.002+.006*r.z)*(1.-u*u);
        float mask=clamp(.5+(w-abs(d))/px,0.,1.)*smoothstep(0.,px*.6,w);
        vec3 pigment=max(vec3(0.),oklchToLinearSrgb(vec3(.57,.095,2.4+t+r.z)));
        float sheen=bell((u-.54-.28*sin(t+r.z*3.))/.13);
        bg=mix(bg,pigment*(.06+.79*sheen)*(.5+.5*r.y),mask);
    }
    return bg;
}
// Flattened spherical caps, with a shadow and a focused strip on the receiving vane.
vec2 dew(vec2 p,vec2 center,float radius,inout vec3 add,inout float transmission){
    vec2 q=(p-center)/radius;
    float d=length(q);
    vec2 key=vec2(-.33,.944);
    float k=dot(q,key);
    float shade=length(q+.44*key);
    transmission*=1.-.86*(1.-smoothstep(.62,1.38,shade));
    add+=vec3(.33,.22,.09)*bell((shade-.77)/.19)*smoothstep(.86,1.41,-k);
    if(d>=1.)return p;
    float z=sqrt(max(.0,1.-d*d));
    vec3 n=vec3(q,z);
    vec3 ray=refract(vec3(0.,0.,-1.),n,.75);
    float fres=.023+.977*pow(1.-z,5.);
    transmission=(1.-fres)*(.56+.6*z+.76*bell((k+.65)/.24));
    add=vec3(.27,.55,.65)*fres*(.35+1.3*max(k,0.));
    add+=vec3(1.,.89,.68)*(7.*bell(length((q-.58*key)*vec2(4.,9.)))+.45*bell(length(q-.58*key)/.32));
    add+=vec3(.45,.84,1.)*.69*bell((d-.82)/.083)*bell((k+.74)/.32);
    return p+radius*(z+.48)*ray.xy/(-ray.z);
}
vec3 grove(vec2 p){
    float m=valueNoise(p*1.8+.3)+.35*valueNoise(p*4.);
    vec3 c=vec3(.002,.008,.011)+vec3(.018,.058,.048)*m*m*bell((p.x+1.)/.86);
    for(int i=0;i<39;i++){
        vec3 h=hash32(vec2(i,27));
        float r=length(p-(h.xy-.5)*vec2(4.,2.5))/(.021+.17*h.z);
        c+=mix(vec3(.012,.047,.055),vec3(.18,.105,.042),hash11(float(i)))*(1.-smoothstep(.74,1.26,r))*(.1+.9*bell((p.y-.66)/.38));
    }
    return c;
}
vec3 plume(vec2 uv,float t,vec3 bg){
    vec2 p=uv-vec2(.29,.002);
    p=mat2(.894427,-.447214,.447214,.894427)*p;
    float x=p.x;
    p.y+=.064*x*x+.027*(1.+.45*x)*sin(t-1.3*x);
    vec3 add=vec3(0.);
    float trans=1.;
    p=dew(p,vec2(.03,-.54),.079,add,trans);
    p=dew(p,vec2(.192,-.545),.031,add,trans);
    p=dew(p,vec2(.265,-.571),.013,add,trans);
    p=dew(p,vec2(-.564,.263),.041,add,trans);
    p=dew(p,vec2(-.654,.239),.016,add,trans);
    x=p.x;
    float y=abs(p.y);
    float side=sign(p.y);
    // Inverse strand coordinates. Barbs climb out of the quill then curl inward.
    float outer=smoothstep(.44,.91,y-.32*x);
    float a=y*(1.+.23*x*x)+.36*(length(vec2(x-.13,.46))-.48)-.20*x+.08*x*x-.114*smoothstep(.0,1.25,x);
    a+=.008*sin(a*22.+x*3.)+.004*sin(a*38.-x*6.+side)+.0015*sin(12.*x+8.*a);
    a+=outer*(.017*sin(13.*a+5.*x+side)+.014*sin(8.*x-5.*a+t));
    a+=.013*smoothstep(.55,1.1,x)*sin(15.*a+7.*x+side+t);
    float f=52.*a;
    float id=floor(f)+side*210.;
    vec3 rnd=hash32(vec2(id,4.));
    float v=fract(f)-.5;
    float r=length(vec2(x*.81,y*(1.-.26*x)))+.028*(rnd.x-.5);
    float end=r-.14*rnd.z-.24*max(0.,-x);
    float taper=1.-smoothstep(.72,.885,end);
    float width=mix(.49,.18+.14*rnd.x,outer)*taper;
    float cover=(1.-smoothstep(width*.72,width+.045,abs(v)))*smoothstep(0.,.12,taper);
    float core=length(vec2((x+.061-.148*bell(y/.074))*.86,y))+.015*(rnd.y-.5);
    float hue=2.65+.37*sin(r*14.);
    hue=mix(hue,1.21,smoothstep(-.69,-.64,-r));
    hue=mix(hue,3.71,smoothstep(-.51,-.46,-r));
    hue=mix(hue,4.73,smoothstep(-.324,-.29,-core));
    // Phase only rotates the polar hue. Hold L and C fixed per pigment.
    float l=.66-.42*smoothstep(-.32,-.28,-core);
    hue+=t+.33*(rnd.y-.5)+.32*p.y+.34*sin(8.*x+3.*p.y);
    vec3 dye=max(vec3(.0),oklchToLinearSrgb(vec3(l,min(CHROMA,l*.165),hue)));
    // Narrow overlapping barbules on either side of a raised ramus
    float flute=x*(62.+32.*rnd.x)-.66*abs(v)+rnd.z+1.3*sin(5.*x+rnd.z*4.);
    float rib=sin(TAU*flute)*smoothstep(260.,550.,iResolution.y);
    float grain=valueNoise(vec2(64.*x,id*7.));
    float roll=p.y+.3*x+.08*sin(x*6.+3.*p.y)-.26*sin(t);
    float tilt=roll+.17*(rnd.x-.5)+.054*(grain-.5);
    float glint=bell((tilt+.14*v-.14)/.094)+.45*bell((tilt+.31)/.062);
    float light=.085+.39*bell(roll/.44)+1.7*glint+.42*bell((r-.58)/.057);
    light*=.42+.68*rnd.y+.45*grain;
    light*=.49+.33*bell(v/.33)+.62*bell((v+.07)/.078)+.21*rib;
    light*=1.-.75*bell((r-.49)/.024);
    vec3 fiber=dye*light+vec3(.88,1.,1.)*.57*glint*bell((v+.13)/.061)*grain;
    if(y-.34*x>.4)bg=mix(bg,fringe(p,t,bg,2.44/iResolution.y),smoothstep(.4,.61,y-.34*x));
    vec3 col=mix(bg*(1.-.89*smoothstep(-.93,-.54,-end)),fiber,cover);
    float shaft=.027*max(0.,-x-.26);
    float q=p.y/max(.001,shaft);
    col*=1.-.82*bell((q+.72)*.82)*smoothstep(.0,.012,shaft);
    vec3 ivory=vec3(.63,.36,.13)*(.08+.48*bell((q-.2)/.58)+.77*bell((q-.45)/.16))*(.68+.49*valueNoise(vec2(q*17.,x*4.)));
    col=mix(col,ivory,(1.-smoothstep(shaft,shaft+.002,y))*smoothstep(0.,.004,shaft));
    if(DEBUG_MODE==5)return vec3(cover);
    if(DEBUG_MODE==6)return vec3(light);
    return col*trans+add;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=grove(p);
    for(int i=0;i<SAMPLES*SAMPLES;i++){
        vec2 uv=p+((vec2(i%SAMPLES,i/SAMPLES)+.5)/float(SAMPLES)-.5)*2./iResolution.y;
        c+=plume(uv*1.22,TAU*fract(iTime/3.),bg);
    }
    c/=float(SAMPLES*SAMPLES);
    c*=max(.18,1.42-.24*dot(p,p));
    fragColor=vec4(linearToSrgb(c/(1.+.68*c)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
