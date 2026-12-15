#version 300 es
// vec2 triangleWave(vec2 x) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-064-triangleWave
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

// ---- shader-skills library: pattern ----
// Triangle wave, the integral of a square wave. Building block for box-filtered patterns.
vec2 triangleWave(vec2 x) { return 1.0 - 2.0 * abs(fract(x * 0.5) - 0.5); }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Stephen Hill's ACES fit (RRT + ODT, sRGB primaries). Contrasty and saturated; blues drift purple when very bright. Darker than AgX at the same exposure: multiply the input by about 1.6 to compensate.
vec3 tonemapACES(vec3 c) {
    c = max(c, 0.0) * mat3(0.59719, 0.35458, 0.04823,
                           0.07600, 0.90834, 0.01566,
                           0.02840, 0.13383, 0.83777);
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    c = c * mat3(1.60475, -0.53108, -0.07367,
                 -0.10208, 1.10813, -0.00605,
                 -0.00327, -0.07276, 1.07602);
    return clamp(c, 0.0, 1.0);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// First light | train feather, after rain
// @render time=0.35
const float tilt=1.12;
const float density=77.;
float bell(float x){return exp(-x*x);}
vec3 garden(vec2 p,float t){
    vec2 q=p+vec2(.035*sin(t),0.);
    float sun=bell(length((q-vec2(1.42,.91))*vec2(.82,.85)));
    float leaf=valueNoise(q*vec2(3.,1.))+ .4*valueNoise(q*vec2(8.,3.));
    vec3 c=vec3(.002,.009,.014)+vec3(.013,.068,.067)*leaf*leaf
           +sun*vec3(.39,.23,.105)*leaf;
    for(int i=0;i<68;i++){
        vec2 id=vec2(i,29);
        vec2 v=q-(hash22(id)-.5)*vec2(4.,2.5);
        v+=.018*sin(t+id);
        float r=.026+.17*hash12(id+4.);
        float d=length(v)/r;
        float iris=(1.-smoothstep(.65,1.29,d))*(.65+.4*bell((d-.84)/.2));
        c+=(vec3(.08,.17,.135)+vec3(1.7,.91,.34)*sun)*iris*pow(hash12(id+7.),4.);
    }
    return c;
}
// Invert a family of fanning rays. Parameter b is the distance
// below the crown at which a barb leaves the shaft.
vec3 plume(vec2 p,float t,vec3 bg,float px){
    float y=p.y;
    float x=abs(p.x);
    float s=sign(p.x);
    float z=y+.64-.87*x*x;
    // Loose ends deflect farther than the interlocked vane.
    float freeEnd=smoothstep(.52,1.2,length(p));
    x*=1.+freeEnd*(.051*sin(8.*y+t+s)+.029*sin(17.*y+2.*t));
    float disc=sqrt(z*z+3.1*x+.0001);
    float b=.5*(disc-z);
    float phase=b*density+.43*valueNoise(p*5.)+.17*sin(37.*b+s*2.+y*5.);
    float id=floor(phase);
    vec2 seed=hash22(vec2(id,s));
    float a=fract(phase)-.5;
    float w=clamp(px*density*length(vec2((.775+1.28*x*b),b))/disc,.001,2.);
    float R=length(vec2(x/.76,(y-.07)/.83));
    float edge=R+.08*valueNoise(p*6.)+.24*smoothstep(.78,.99,x+.4*abs(y));
    float end=1.02+.205*seed.x+.061*sin(id*.55);
    float lace=smoothstep(.72,1.12,edge);
    float fade=1.-smoothstep(end-.15,end,edge);
    float width=(.5-.37*lace)*fade;
    float cover=clamp((width-abs(a))/w+.5,0.,1.)*min(1.,2.*width/w);
    // Filter the spine and the oblique rows of hooked barbules independently.
    float along=(y+.65+x*.45)*206.+seed.x*5.+2.5*valueNoise(vec2(id,y*8.));
    vec2 uv=vec2(a*2.+.5,along-abs(a)*1.52);
    vec2 fw=vec2(w*2.,px*226.+w*1.75);
    vec2 coat=.5+.5*(triangleWave(uv+.5*fw)-triangleWave(uv-.5*fw))/fw;
    float fleck=valueNoise(vec2(id*9.+s,along*.33));
    float ripple=valueNoise(vec2(phase*.23,y*8.));
    float lean=sin(t+.8*y);
    float radius=length(vec2(p.x*1.14,y-.10))+.037*(seed.y-.5)+.045*(ripple-.5)+.014*(fleck-.5);
    float pupil=length(vec2(p.x*1.05,y-.065-.13*bell(x/.078)))+.03*(seed.x-.5);
    float glint=p.x+.28*y+.11*(ripple-.5)-.245*lean;
    float shine=bell(glint/.24);
    vec3 c=mix(vec3(.005,.004,.023),vec3(.017,.058,.32),smoothstep(.173,.204,pupil));
    c=mix(c,vec3(.008,.47,.69),smoothstep(.275,.335,radius));
    c=mix(c,vec3(.012,.18,.125),smoothstep(.385,.424,radius));
    c=mix(c,vec3(.58,.242,.048),smoothstep(.421,.45,radius));
    c=mix(c,vec3(.18,.045,.011),smoothstep(.49,.57,radius));
    c=mix(c,vec3(.105,.34,.052),smoothstep(.54,.602,radius));
    c=mix(c,vec3(.008,.14,.086),smoothstep(.6,.75,radius));
    c=mix(c,vec3(.31,.22,.042),smoothstep(.86,1.19,radius));
    c=mix(c,c.gbr, .14*(1.-shine)*smoothstep(.25,.38,radius));
    float light=.26+1.65*shine+.53*bell((glint+.64)/.19);
    c*=light*(.42+.89*seed.y+.5*fleck)*(.46+.4*coat.y+.56*coat.x);
    float ridge=bell((a+.08)/(.076+w*.34))*.076/(.076+w*.34);
    c*=.39+.61*bell(a/.36);
    c+=vec3(.95,.82,.51)*ridge*(.009+.26*shine*seed.y+.68*lace)*(.12+.88*smoothstep(.17,.31,pupil))*(.28+fleck);
    c=mix(vec3(.002,.005,.008),c,cover);
    c=mix(c,bg,lace*(1.-cover));
    float shaft=.023*(1.-smoothstep(-1.5,-.38,y));
    c*=1.-.69*bell((p.x-.009)/(.009+shaft))*smoothstep(.0,.008,shaft);
    return mix(c,vec3(.64,.32,.086)*(.19+bell((p.x+.003)/.006)),(1.-smoothstep(shaft-px,shaft+px,x))*(1.-smoothstep(-.72,-.44,y)));
}
// Stray barbs fan from the basal quill. Solve y=root+k*x+c*x*x
// in a sheared coordinate frame and apply a lag to the tips.
vec3 fringe(vec3 bg,vec2 p,float t,float px){
    float x=abs(p.x);
    float side=sign(p.x);
    float u=p.y-.52*x-1.43*x*x;
    u+=x*(.08*sin(t+side+4.*p.y)+.026*cos(10.*p.y+side+t));
    float k=23.*u+.54*valueNoise(vec2(12.*u,3.*x+side))
            +.34*sin(24.*u+side+5.*x)+.13*sin(12.*x+side+t);
    float index=floor(k);
    vec2 h=hash22(vec2(index,side+12.));
    float stop=.67+.31*h.x+.11*sin(2.*index);
    float taper=1.-smoothstep(stop-.36,stop,x);
    float gap=abs(fract(k)-.5);
    float w=23.*px*length(vec2(1.,.52+2.86*x));
    float r=(.025+.12*h.y)*taper;
    r*=1.-smoothstep(.79,.94,x+.45*abs(p.y));
    float cover=clamp((r-gap)/w+.5,0.,1.)*min(1.,2.*r/w);
    float spark=bell((p.y+.26*sin(t+side)+.48)/.35);
    vec3 c=mix(vec3(.017,.085,.061),vec3(.49,.34,.075),spark*h.y*h.y);
    c*=.43+valueNoise(vec2(index,x*50.))+.52*bell(gap/.036);
    return mix(bg,c,cover*smoothstep(.74,.93,-u)*(1.-smoothstep(1.46,1.7,-u)));
}
// Spherical water cap. Refract the local vane, reflect a broad
// skylight and a small sun, attenuate the footprint and focus a crescent.
vec3 dew(vec3 base,vec3 bg,vec2 p,vec2 center,float r,float t,float px){
    vec2 q=(p-center)/r;
    float d=length(q);
    float aa=px/r;
    if(d>1.85)return base;
    vec2 key=normalize(vec2(-.23+.08*sin(t),.92));
    base*=1.-.83*bell(length(q+.31*key)/.88);
    base+=vec3(1.,.75,.31)*bell((length(q+.29*key)-.87)/.092)*smoothstep(.45,1.,-dot(q,key));
    if(d>1.+aa)return base;
    float z=sqrt(max(.0,1.-dot(q,q)));
    vec3 n=vec3(q,z);
    vec3 light=normalize(vec3(key, .46));
    vec3 ref=reflect(vec3(0.,0.,-1.),n);
    vec3 ray=refract(vec3(0.,0.,-1.),n,.7519);
    vec2 hit=q+ray.xy*(.53+z)/max(.01,-ray.z);
    vec3 under=plume(center+hit*r,t,bg,px);
    float fres=.021+.979*pow(1.-z,5.);
    vec3 sky=mix(vec3(.014,.04,.054),vec3(.94,1.3,1.5),smoothstep(.12,.54,dot(ref.xy,key)));
    vec3 cap=under*(.17+.54*z)+vec3(.19,.51,.42)*bell(length(q+.59*key)/.32);
    cap=mix(cap,sky,fres)+vec3(.95,.91,.82)*(.25*bell(length(ref-light)/.46)+6.*bell(length(ref-light)/.17));
    return mix(base,cap,1.-smoothstep(1.-aa,1.+aa,d));
}
vec3 scene(vec2 uv,float t,float px){
    float angle=tilt+.042*sin(t);
    vec2 p=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*(uv-vec2(.03+.05*sin(t),-.018));
    p.x+=.055*p.y*p.y+.018*sin(t+3.*p.y);
    vec3 bg=fringe(garden(uv,t),p,t,px);
    vec3 c=plume(p,t,bg,px);
    c=dew(c,bg,p,vec2(.293,-.197),.096,t,px);
    c=dew(c,bg,p,vec2(.406,-.121),.025,t,px);
    c=dew(c,bg,p,vec2(-.411,.266),.042,t,px);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2./iResolution.y;
    float t=6.2831853*fract(iTime/3.);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(i%2,i/2)*.5-.25;
        vec2 uv=(2.*(fragCoord+jitter)-iResolution.xy)/iResolution.y;
        col+=tonemapACES(1.32*scene(uv,t,px*.5))*.25;
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
