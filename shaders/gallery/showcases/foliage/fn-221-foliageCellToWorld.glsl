#version 300 es
// ivec2 foliageCellToWorld(ivec2 texel, ivec2 originCell, ivec2 dim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-221-foliageCellToWorld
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
// Blue hour • dawn dew on an emperor butterfly
// @render time=2.68
#define DEBUG_MODE 0
#define SAMPLES 12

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

// ---- shader-skills library: foliage ----
// Wrap an arbitrary signed world cell index into toroidal texture coordinates [0, dim - 1]. Avoids undefined negative integer modulo in GLSL ES 3.00.
ivec2 foliageToroidalTexel(ivec2 cell, ivec2 dim) {
    ivec2 safeDim = max(dim, ivec2(1));
    ivec2 q = ivec2(floor(vec2(cell) / vec2(safeDim)));
    ivec2 r = cell - q * safeDim;
    if (r.x < 0) r.x += safeDim.x;
    if (r.x >= safeDim.x) r.x -= safeDim.x;
    if (r.y < 0) r.y += safeDim.y;
    if (r.y >= safeDim.y) r.y -= safeDim.y;
    return r;
}
// Map a toroidal texel [0, dim - 1] back to its unique active world cell inside [originCell, originCell + dim - 1].
ivec2 foliageCellToWorld(ivec2 texel, ivec2 originCell, ivec2 dim) {
    return originCell + foliageToroidalTexel(texel - originCell, dim);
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
const float viewScale=19.;
const ivec2 dim=ivec2(112,96);
const vec2 key=vec2(-.6,.8);
float squareB(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec2 turn(vec2 v){return mat2(.85,-.527,.527,.85)*v;}

// Environment reflected in the meniscus. Skylight through leaves.
vec3 canopy(vec3 ray){
    vec2 q=ray.xy;
    float v=valueNoise(q*5.3+ray.z)+.44*valueNoise(q*15.)+.18*valueNoise(q*41.);
    float sky=smoothstep(.54,.76,v+.48*q.y-.16*q.x);
    vec3 l=mix(vec3(.002,.009,.012),vec3(.56,.88,1.3),sky)*smoothstep(-.58,.61,q.y);
    vec3 sun=normalize(vec3(key,.59));
    float d=length(ray-sun);
    return 2.6*l+vec3(1.,.87,.56)*(610.*bell(d*15.)+18.*bell(d*6.)+3.*bell(d*2.7))*smoothstep(.15,.55,v);
}
// Find nearest contact in units of its own footprint.
void dew(inout vec4 hit,vec2 p,vec2 site,float radius){
    vec2 q=(p-site)/radius;
    float d=length(q);
    if(d<hit.z)hit=vec4(q,d,radius);
}
vec3 scales(vec2 x,ivec2 originCell,float t,float px,float pressure){
    vec2 p=turn(x);
    float fold=p.x+.015*p.y*p.y+.19*p.y+3.;
    float ridge=sin(fold*.27)+.35*sin(.62*fold);
    float slope=cos(fold*.27)+.81*cos(.62*fold);
    p+=vec2(.055*p.y+.41*ridge,1.4*sin(.16*p.x)+.006*p.x*p.x);
    p.y*=.835;
    float gust=sin(t+.089*x.x+.067*x.y)*(1.-.72*pressure);
    vec3 light=vec3(.001,.0006,.002);
    ivec2 base=ivec2(floor(p+.5));
    // Visit adjacent storage slots, wrapping the stencil across texture seams.
    // Only the inverse lookup supplies a scale's world address.
    ivec2 centerSlot=foliageToroidalTexel(base,dim);
    for(int j=-1;j<=2;j++)for(int i=-1;i<=1;i++){
        ivec2 texel=(centerSlot+dim+ivec2(i,j))%dim;
        ivec2 id=foliageCellToWorld(texel,originCell,dim);
        vec2 c=vec2(id),r=hash22(c),s=hash22(c+632.);
        c+=vec2(.23*(2.*mod(c.y,2.)-1.),0.)+.31*(r-.5);
        vec2 q=p-c;
        q.y+=.21*(s.y-.5);
        q.x+=(.21*(r.x-.5)+.062*gust)*q.y;
        float u=q.x/(.62+.13*(s.x-.5)-.093*q.y);
        float teeth=cos((10.+floor(5.*s.y))*u+4.*r.y);
        float tip=-1.13+.40*u*u+.074*teeth+.15*(s.x-.5)+.09*gust;
        float d=max(max((abs(u)-1.)*.57,tip-q.y),q.y-.74);
        if(d>.27)continue;
        // Scale pigmentation is fixed at growth, even under flexure.
        vec2 spot=(c-vec2(-9.,3.6))*vec2(.94,1.03);
        float a=length(spot)+.84*(r.x-.5)+.43*sin(.7*c.y);
        float tilt=.38*u+.32*slope+.31*gust+.61*(r.y-.5)+.18*pressure;
        float blaze=bell(2.4*(tilt-.17));
        vec3 pigment=mix(vec3(.024,.008,.125),vec3(.009,.21,.56),smoothstep(-.61,.22,tilt));
        pigment=mix(pigment,vec3(.04,.72,.58),smoothstep(.02,.63,tilt+.18*ridge));
        pigment*=.13+1.26*blaze;
        float ink=0.;
        if(a<10.5 || abs(c.x+.008*c.y*c.y-14.)<1.1 || c.x>22.+2.3*sin(c.y*.29)){
            pigment=vec3(.017,.011,.018)*(.51+.57*blaze);ink=1.;
        }
        if(a<9.45 && a>6.35) pigment=mix(vec3(.44,.054,.002),vec3(1.2,.53,.045),smoothstep(6.4,9.6,a+.75*s.y));
        if((a<5.4&&a>3.95&&spot.y<-.4)|| (c.x>23.&&c.x<26.&&sin(.5*c.y)>.52))
            pigment=vec3(.018,.23,.55)*blaze;
        if(length(spot-vec2(-1.6,1.1))<1.66 || (a>9.1&&a<9.8&&spot.x<-.5&&s.y>.37))
            pigment=vec3(1.,.88,.63);
        float stria=(u*19.+s.y*7.+.25*sin(q.y*4.+r.y*8.));
        float ribs=cos(stria)*exp(-squareB(px*10.));
        float lip=bell((q.y-tip-.054)*18.);
        float sheen=bell(6.*(tilt+.21*q.y+.14*ribs-.26));
        float gloss=mix(.23,.089,ink)*sheen*(.25+.75*s.x);
        vec3 col=pigment*(.51+.76*r.x)*(.83+.53*ribs+.09*teeth)+vec3(.65,.88,1.)*gloss;
        col*=.43+.57*smoothstep(-.04,.4,-d);
        col+=lip*(.04+.35*blaze)*(.1+s.y)*mix(pigment,vec3(.3,.38,.42),.24);
        float edge=1.-smoothstep(-.65*px,.65*px,d);
        light*=.16+.84*smoothstep(-.03,.24,d);
        if(DEBUG_MODE==3)col=vec3(r,0.);
        light=mix(light,col,edge);
    }
    float beam=.18+1.06*bell((x.y-.28*x.x+2.*gust)*.065);
    return light*beam*(.68+.22*ridge-.14*slope);
}
vec3 macroView(vec2 p,ivec2 originCell,float t,float px){
    vec4 h=vec4(0.,0.,100.,1.);
    dew(h,p,vec2(8.,1.),5.45);
    dew(h,p,vec2(15.1,-4.3),1.86);
    dew(h,p,vec2(12.1,-6.3),.73);
    dew(h,p,vec2(17.,-6.9),.37);
    dew(h,p,vec2(2.,6.5),.92);
    dew(h,p,vec2(.3,6.9),.42);
    dew(h,p,vec2(-18.,-7.),1.38);
    dew(h,p,vec2(-19.9,-8.),.43);
    vec2 q=h.xy;
    float d=h.z;
    float z=sqrt(max(0.,1.-d*d));
    vec3 n=normalize(vec3(q,z+.04));
    vec3 view=normalize(vec3(.06*sin(t),.12+.05*cos(t),1.));
    vec3 ray=refract(-view,n,.752);
    vec2 bend=ray.xy*(.45+z)/max(.25,-ray.z);
    vec3 col=scales(p+h.w*bend*step(d,1.),originCell,t,px,1.-smoothstep(.72,1.21,d));
    if(d<1.){
        float f=.021+.979*pow(1.-clamp(dot(n,view),0.,1.),5.);
        float caustic=bell((d-.79)*8.)*bell(length(q+.81*key)*2.6);
        col=col*(.055+.51*z+3.*caustic)+vec3(.75,.47,.17)*caustic;
        col=mix(col,canopy(reflect(-view,n)),f);
        col+=vec3(.13,.23,.28)*bell((d-.98)*77.)*max(0.,dot(q,key));
    }else{
        col*=1.-.92*(1.-smoothstep(.74,1.17,length(q+.34*key)))*(1.-smoothstep(1.21,1.43,d));
        col*=.24+.76*smoothstep(.99,1.09,d);
    }
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec2 camera=vec2(1.42*sin(t),.74*cos(t));
    vec2 p=uv*viewScale+camera;
    float px=2.*viewScale/iResolution.y;
    float blur=.59*px+.36*smoothstep(.48,1.43,abs(uv.y+.23*uv.x));
    vec3 col=vec3(0.);
    for(int i=0;i<SAMPLES;i++){
        float k=float(i);
        vec2 lens=vec2(cos(k*2.4),sin(k*2.4))*sqrt((k+.5)/float(SAMPLES));
        col+=macroView(p+lens*blur,ivec2(floor(camera))-dim/2,t,px);
    }
    col*=3.5*exp(-.36*dot(uv,uv))/float(SAMPLES);
    fragColor=vec4(linearToSrgb(tonemapAgX(col*1.19))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
