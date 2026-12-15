#version 300 es
// vec4 hash44(vec4 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-025-hash44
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
// Tidal lace | sea nettle in a shaft of light
// @render time=1.2
#define PALE 0
#define AA 2
#define THREADS 88
#define FOLDS 6

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 4D integer hash, four decorrelated outputs (0 BigCrush failures in the JCGT study).
uvec4 pcg4d(uvec4 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    v ^= v >> 16u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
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
// Random vec4 in [0,1)^4 for an integer-valued 4D input.
vec4 hash44(vec4 p) { return uintToUnit(pcg4d(uvec4(ivec4(floor(p))))); }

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

// ---- shader ----
const float turnJ=6.283185307;
float px;
float sqJ(float x){return x*x;}
float G(float x){return exp(-x*x);}
float maskJ(float d,float w){return 1.-smoothstep(-w,w,d);}
float tissue(vec2 q){return valueNoise(q)*.55+valueNoise(q*2.17)*.3+valueNoise(q*4.23)*.15;}
vec3 sea(vec2 p,float t){
    vec2 s=vec2((p.x-.72)/(2.2-p.y),.044*cos(t));
    float light=.25+.53*valueNoise(s*vec2(5,1))+.063*tissue(s*vec2(23,1));
    light*=.48+.67*G((s.x+.52)*1.92);
    light+=.09*tissue(p*2.+.12*sin(t));
    vec3 c=vec3(.003,.048,.084)*exp(1.04*p.y+.06*p.x)*(.04+light*light);
    for(int j=0;j<7;j++){
        float k=float(j);
        vec2 q=p*(2.1+2.7*k)+.29*vec2(cos(t+k),sin(t+k));
        vec4 r=hash44(vec4(floor(q),k,42));
        float l=length(fract(q)-.17-.66*r.xy);
        float w=.012+.072*pow(r.z,3.);
        c+=vec3(.33,.8,1.)*G(l/w)*(.011+.42*pow(r.w,7.))*.015/w*(1.-smoothstep(.12,.17,l));
    }
    return c;
}
float radiusJ(float t){return .558+.051*cos(t)-.014*cos(2.*t);}
float wake(float h,float t){
    return -.34*h*h/(.7+h)+.052*h*sin(3.8*h-t);
}
// Strands follow the earlier bell displacement farther downstream.
vec3 fringe(vec3 c,vec2 p,float t,float side){
    for(int i=0;i<THREADS/2;i++){
        float j=float(i);
        vec4 r=hash44(vec4(j,side,3,9));
        float a=3.141593*((j+.87*r.x)*2./float(THREADS));
        float root=(.573-.079*cos(t))*.181*side*sin(a);
        float h=max(0.,-p.y-root);
        float L=.62+1.43*r.y;
        if(h>L||p.y>.16)continue;
        float u=h/L;
        float f=t-4.6*h;
        float X=cos(a)*radiusJ(f)*(.991-.59*u)
              +wake(h,t)+.076*h*sin(f+6.*r.z)+.019*h*sin(14.*h-t+a*5.);
        float slope=cos(a)*((.2346*sin(f)-.1288*sin(2.*f))*(.991-.59*u)-.59*radiusJ(f)/L)-.34*h*(1.4+h)/sqJ(.7+h)
          +.052*(sin(3.8*h-t)+3.8*h*cos(3.8*h-t))
          +.076*(sin(f+6.*r.z)-4.6*h*cos(f+6.*r.z))
          +.019*(sin(14.*h-t+a*5.)+14.*h*cos(14.*h-t+a*5.));
        float gap=abs(p.x-X)*inversesqrt(1.+slope*slope);
        float w=(.0011+.003*r.w)*(1.-.72*u*u);
        float blur=px*.57+(side<0.?.0028:.00035)*sin(a);
        float m=maskJ(gap-w,blur)*min(1.,w/blur)*(1.-smoothstep(.8,1.,u))
            *smoothstep(-.034,.0,-p.y-root);
        float beads=.65+.35*sin(h*(126.+61.*r.z)+a);
        vec3 strand=mix(vec3(.23,.64,.89),vec3(1.,.49,.16),r.x*r.x);
        c=mix(c,strand*(.17+.76*r.w)*beads,m*(.62+.2*side));
    }
    return c;
}
// A stack of fluted semi-transparent skirts around each feeding arm.
vec3 arms(vec3 c,vec2 p,float t){
    float h=max(0.,-p.y);
    for(int j=0;j<6;j++){
        float k=float(j);
        vec4 seed=hash44(vec4(k,1,3,9));
        float u=h/(.78+.94*seed.x);
        if(u>=1.)continue;
        float a=h*(6.+2.*seed.z)-t+4.*k;
        float X=wake(h,t)+(.335*cos(k*2.4)+.085*sin(a))*(1.-.33*u)+.023*sin(2.7*h*6.-t+k);
        float width=(.084+.041*seed.y)*(1.-u*u)*(.85+.15*cos(2.*a));
        if(abs(p.x-X)>width*1.85+px)continue;
        float occlusion=(.18+.82*smoothstep(.05,.42,h))*(.21+.156*k);
        float across=(p.x-X)/max(width,.0001);
        // The thicker midrib absorbs transmitted light. Upper folds catch the key.
        occlusion*=.54+.72*G((across+.72)*1.45)+.14*sin(2.*a);
        c*=1.-.48*G((across-.45)*1.36)*maskJ(p.y,.085)*(1.-smoothstep(.72,1.,u));
        for(int i=0;i<FOLDS;i++){
            vec4 r=hash44(vec4(k,i,4,1));
            float phase=6.28*r.x;
            float wave=(23.+17.*r.y)*h+phase-t+.95*sin(13.*h-t+k);
            float edge=sin(wave)+.29*sin(wave*3.+phase)+.11*sin(wave*5.+phase);
            float offset=.55*cos(phase+a)+.19*edge;
            float l=across-offset;
            float rough=tissue(vec2(l*3.+phase,h*38.+k));
            float b=.42+.19*cos(wave)+.18*(rough-.5);
            float d=(abs(l)-b)*width;
            float blur=.002+.006*sqJ(1.-.2*k);
            float m=maskJ(d,px+blur)*(1.-smoothstep(.84,1.,u));
            float glint=G(d/(px+blur))*.004/(.002+blur);
            float pleat=.5+.5*sin(2.*wave+5.*l+rough*4.);
            vec3 base=mix(vec3(.12,.015,.019),vec3(1.36,.38,.14),rough);
            vec3 col=base*(.27+.81*pleat*pleat)+vec3(1.96,1.41,.94)*glint*(.22+rough);
            c=mix(c,col*occlusion,.72*m*maskJ(p.y-.043,.081));
        }
    }
    return c;
}
// Projected hemispherical shell. Far rim is visible through the near one.
vec3 hood(vec3 c,vec2 p,float t,float side){
    vec2 q=p/vec2(radiusJ(t),.573-.079*cos(t));
    float y=q.y;
    float z=sqrt(max(0.,1.-q.x*q.x));
    float l=length(vec2(q.x,max(y,0.)));
    if(l>1.04)return c;
    float n=sqrt(max(.0,1.-l*l));
    float a=atan(q.x,n+.0001)+.045*sin(t);
    float ang=a*16.+.37*sin(5.*a+2.*y)+.35*y;
    float fold=cos(ang*2.)*smoothstep(.0,.23,z);
    float rim=-side*.181*z+.024*fold+.006*sin(5.*ang)*z;
    float dy=y-rim;
    float field=l-1.-.009*fold*(1.-smoothstep(.0,.6,y));
    float aa=px*1.66;
    float hit=maskJ(field,aa)*maskJ(-dy,aa*1.5);
    float grain=tissue(q*43.);
    float cells=tissue(vec2(a*18.,y*8.));
    float A=ang+.41*(grain-.5)+.19*sin(17.*y+a*4.);
    float band=.5+.5*cos(A);
    float veins=(G(sin(A)*7.)+.42*G(sin(A*2.)*8.))*smoothstep(.05,.37,n);
    float ribs=smoothstep(.62,.91,band+.52*(cells-.54)-.29*y)*smoothstep(.0,.2,n);
    float lip=G((dy-.045)*19.);
    float edge=G(field*34.);
    float caustic=G((field+.076+.019*cells)*57.);
    vec3 ice=vec3(.36,.92,1.16);
    vec3 amber=vec3(1.69,.34,.059);
#if PALE
    amber=vec3(.41,1.08,1.4);
#endif
    vec3 nor=normalize(vec3(q.x+.045*sin(2.*ang)*n,max(0.,y),n+.001));
    float sun=max(0.,dot(nor,normalize(vec3(-.87,.41,.23))));
    float fres=pow(1.-n,2.);
    float shine=G((dot(nor,normalize(vec3(-.59,.72,.36)))-1.)*44.);
    vec3 shell=ice*(.022+.16*fres+.25*sun*sun)+amber*(.024+.34*ribs+.53*veins)*(.28+.86*cells);
    shell+=ice*(edge*1.27+caustic*.29+shine*.54);
    shell+=amber*(lip*(.64+.63*fold)+G(dy*98.)+G((dy-.13)*70.)*.4);
    shell+=ice*(.35*G((dy-.082)*68.)+1.04*G(dy*112.));
    shell*=.61+grain*.78;
    // Tiny pigmented nodules, carried by the expanding surface.
    vec2 uv=q*40.;
    vec4 spot=hash44(vec4(floor(uv),7,3));
    float node=length(fract(uv)-.26-.48*spot.xy);
    shell+=vec3(1.8,1.22,.69)*G(node/(.07+.13*spot.z))*smoothstep(.56,.94,spot.w)*(.26+band);
    return mix(c,c*vec3(.72,.78,.83)*(1.-.52*ribs-.33*lip)+shell*(side>0.?1.:.38),hit);
}
vec3 exposeJ(vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    px=2./(float(AA)*iResolution.y);
    float t=turnJ*mod(iTime,3.)/3.;
    vec3 c=sea(p,t);
    float angle=.45+.035*cos(t);
    vec2 v=vec2(sin(angle),cos(angle));
    vec2 q=mat2(v,vec2(-v.y,v.x))*(p-vec2(.69,.135));
    // Forward impulse during contraction, relative to the tracking camera.
    q.y+=.058*cos(t-.28);
    c=hood(c,q,t,-1.);
    c=fringe(c,q,t,-1.);
    if(q.y<.17)c=arms(c,q,t);
    // Diffuse tissue connects the arms behind the transparent hood.
    vec2 b=q/vec2(radiusJ(t),.573-.079*cos(t));
    float sac=length(vec2(b.x*1.18,(b.y-.04)*1.86));
    float fleck=tissue(b*13.);
    float rim=sac+.26*(fleck-.5);
    vec3 innards=vec3(1.1,.22,.038)*(.16+fleck*fleck+.44*G((rim-.81)*16.));
    c=mix(c,innards,.81*maskJ(rim-.89,.14)*smoothstep(-.21,.17,b.y));
    c=fringe(c,q,t,1.);
    c=hood(c,q,t,1.);
    return tonemapACES(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 delta=(vec2(i,j)+.5)/float(AA)-.5;
        sum+=exposeJ(fragCoord+delta);
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
