#version 300 es
// float quadratureStep(inout float opticalDepth, float sigmaT, float ds) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-256-quadratureStep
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
// Bitter sunrise — blood orange in mineral water
// @render time=0.35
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
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: volume ----
// Accumulate one deterministic quadrature step into opticalDepth and return updated transmittance exp(-opticalDepth).
float quadratureStep(inout float opticalDepth, float sigmaT, float ds) {
    opticalDepth += max(sigmaT, 0.0) * max(ds, 0.0);
    return exp(-opticalDepth);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float pigment = 1.0;
const int samplesZ = 32;

float bell(float x){return exp(-x*x);}

// Distances to two closest vesicles and pigmentation of the first.
vec3 pulp(vec2 p){
    vec2 id=floor(p), f=fract(p);
    float a=9.0,b=9.0,seed=0.0;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=vec2(i,j);
        vec2 v=k+0.1+0.8*hash22(id+k)-f;
        float d=dot(v,v);
        if(d<a){b=a;a=d;seed=hash12(id+k+32.0);}
        else b=min(b,d);
    }
    return vec3(sqrt(a),sqrt(b),seed);
}

float softMin(float x,float y,float k){
    float h=max(k-abs(x-y),0.0);
    return min(x,y)-h*h*0.25/k;
}
mat2 turnC(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// The cut face is an orthographic projection. Its back rim is displaced along x.
float radiusC(vec2 p){
    return length(p)+0.032*(valueNoise(p*3.2)-0.5)+0.009*(valueNoise(p*21.0)-0.5)
                     +0.003*(valueNoise(99.0*p)-0.5);
}
float tissue(vec2 p,out vec4 data,out vec2 axis){
    float r=radiusC(p);
    float a=atan(p.y,p.x+0.000001);
    float u=(a+0.068*sin(3.0*a)+0.043*cos(5.0*a)+0.023*sin(7.0*a))*11.0/6.2831853+5.5;
    float grain=valueNoise(p*115.0);
    u+=0.098*sin(4.0*r+2.0*a)+0.044*(valueNoise(p*10.0)-0.5)+0.01*(grain-0.5);
    float s=fract(u)-0.5;
    float side=(0.5-abs(s))*r*0.571;
    float heart=0.048+0.021*cos(5.0*a)+0.008*sin(9.0*a);
    float stopR=0.881+0.016*sin(6.0*a)+0.017*(valueNoise(p*9.0)-0.5);
    float margin=softMin(side,min(r-heart,stopR-r),0.068);
    float meat=smoothstep(0.002,0.014,margin+0.013*(grain-0.5));
    axis=vec2(cos(a),sin(a));
    // Interleaved bundles lean towards their attachment on the albedo.
    vec2 st=vec2((13.5+2.6*cos(a*3.0))*r+1.2*s*s,s*(0.37+r)*15.0+0.9*sin(5.0*r+a));
    st+=mod(floor(u),11.0)*17.0;
    vec3 cell=pulp(st+0.26*valueNoise(p*18.0)+0.069*valueNoise(p*59.0));
    float edge=cell.y-cell.x;
    float juice=smoothstep(0.0,0.32,edge);
    data=vec4(meat,juice,cell.z,margin);
    return meat*(0.003*juice+0.004*(1.0-smoothstep(0.0,0.9,cell.x))
           +0.008*smoothstep(0.003,0.045,margin))+0.0013*grain+0.003*valueNoise(32.0*p)
           -0.012*smoothstep(0.971,1.0,r);
}

// The moving line of illumination also changes the path through the juice.
float beam(vec2 p,float phase){
    float x=p.x-0.34*p.y+0.50*sin(phase)+0.095*sin(5.0*p.y+phase+3.0*p.x);
    return 0.18+1.9*bell(1.8*x)+0.57*bell(6.0*(x-0.47));
}
vec3 sliceC(vec3 bg,vec2 p,float phase,float tilt,float rot,float pixel,float shadow){
    p=turnC(-rot)*p;
    float dx=0.195*sin(tilt);
    p.x/=cos(tilt);
    dx/=cos(tilt);
    vec2 q=p-vec2(clamp(p.x,min(0.0,dx),max(0.0,dx)),0.0);
    float wall=radiusC(q)-1.0;
    if(wall>pixel*2.0)return bg;
    float r=radiusC(p);
    float g=valueNoise(p*145.0);
    float low=valueNoise(p*11.0);
    vec4 v,tmp;
    vec2 axis,axis2;
    float twist=tilt<0.0 ? 1.84 : 0.0;
    vec2 cut=turnC(twist)*p;
    float h=tissue(cut,v,axis);
    float eps=max(0.0035,pixel*0.65);
    vec2 slope=(vec2(tissue(cut+vec2(eps,0),tmp,axis2),tissue(cut+vec2(0,eps),tmp,axis2))-h)/eps;
    slope=turnC(-twist)*slope;
    axis=turnC(-twist)*axis;
    vec3 n=normalize(vec3(-slope,1.0));
    n.xz=turnC(tilt)*n.xz;
    n.xy=turnC(rot)*n.xy;
    float sun=beam(turnC(rot)*p,phase)*shadow;
    float dye=0.19+1.65*smoothstep(0.23,0.83,valueNoise(cut*3.6+4.0+twist))+0.6*v.z+0.33*low;
    dye*=tilt<0.0 ? 0.84 : 1.0;
    float tau=0.0,T=1.0;
    float angle=0.25*sin(phase);
    float ds=sqrt(1.0+angle*angle)/float(samplesZ);
    for(int i=0;i<samplesZ;i++){
        float z=(float(i)+0.5)/float(samplesZ);
        vec2 sampleXY=p+z*vec2(0.20*angle,0.015*cos(phase));
        float density=valueNoise(vec3(sampleXY*38.0+axis*z*1.5,z*4.0));
        float sigmaT=pigment*dye*(0.28+1.7*density)*mix(0.56,1.18,v.y);
        T=quadratureStep(tau,sigmaT,ds);
    }
    vec3 col=vec3(2.65*T,1.47*pow(T,2.65),0.24*pow(T,3.5))*sun;
    col+=vec3(0.068,0.004,0.002)+vec3(0.35,0.095,0.03)*bell(v.w*39.0);
    float pores=valueNoise(p*86.0);
    float fibre=valueNoise(vec2(r*197.0,12.0*dot(axis,vec2(1.0,2.0))));
    vec3 pith=vec3(1.0,0.65,0.32)*(0.18+0.33*g+0.40*pores+0.34*fibre)*(0.41+sun*0.91);
    pith*=1.0-0.65*smoothstep(0.55,0.8,pores)*smoothstep(0.89,0.94,r);
    vec3 peel=vec3(1.3,0.18,0.009)*(0.4+g)*(0.21+sun*0.48);
    col=mix(mix(pith,peel,smoothstep(0.928,0.962,r+0.017*pores)),col,v.x);
    vec3 key=normalize(vec3(-0.46,0.48,0.91));
    float spec=pow(max(dot(n,key),0.0),38.0);
    col+=vec3(0.85,0.94,1.0)*spec*(0.11+0.71*v.x)*(0.3+low);
    col+=0.35*pow(max(dot(n,normalize(vec3(0.59,0.43,0.55))),0.0),24.0);
    // Unroll the curved flavedo for the oil glands.
    float along=atan(q.y,q.x+0.000001);
    float depth=(p.x-sign(dx)*sqrt(max(0.0,1.0-q.y*q.y)))/dx;
    vec2 skin=vec2(along,0.195*depth);
    vec3 gland=pulp(skin*63.0);
    float pit=bell(gland.x*4.5);
    float gl=valueNoise(skin*134.0);
    float rim=1.0-smoothstep(0.0,0.024,-wall);
    float lift=0.12+1.25*smoothstep(-0.4,0.93,(turnC(rot)*q).y);
    vec3 flank=vec3(0.86,0.092,0.003)*lift*(0.49+gl-0.32*pit)*(1.0-0.68*rim);
    flank+=vec3(1.0,0.49,0.16)*bell(wall*150.0)*(0.4+gl);
    flank+=lift*0.4*bell((gland.x-0.27)*11.0)*gl;
    flank*=0.42+0.58*smoothstep(-0.02,0.42,depth);
    flank+=vec3(0.31,0.19,0.065)*lift*bell((r-1.0)*71.0);
    col=mix(col,flank,smoothstep(0.992,1.006,r));
    col*=sqrt(shadow);
    // CO2 nucleates in patches, with a small shadow underneath each bead.
    vec2 grid=p*32.0;
    vec2 id=floor(grid);
    vec2 seed=hash22(id);
    if(valueNoise(id*0.20)>0.51 && hash12(id+73.0)<0.29){
        vec2 d=fract(grid)-0.3-0.4*seed;
        float size=0.093+0.165*seed.y;
        vec2 uv=turnC(rot)*d/size;
        float br=length(uv);
        float bw=pixel*16.0/size;
        float cover=1.0-smoothstep(0.82-bw,0.98+bw,br);
        col*=1.0-0.51*bell(length(uv-vec2(0.14,-0.27)));
        vec3 bead=col*(1.7-1.62*smoothstep(0.22,0.84,br));
        bead+=vec3(0.72,0.83,0.92)*(0.83*bell((br-0.84)*8.0)+4.5*bell(length(uv-vec2(-0.32,0.46))*4.0));
        col=mix(col,bead,cover);
    }
    if(DEBUG_MODE==5)col=vec3(T*v.x);
    return mix(bg,col,1.0-smoothstep(-pixel,pixel,wall));
}

vec3 bubbles(vec3 c,vec2 p,float t,float scale,float speed,float blur,float pixel){
    p=p*scale+vec2(15.72,4.85);
    p.y-=t*speed;
    vec2 id=floor(p);
    id.y=mod(id.y,speed);
    vec2 h=hash22(id+scale*7.0);
    vec2 q=fract(p)-0.235-h*0.53;
    q.x+=0.06*sin(6.2831853*t+id.y+id.x);
    float rad=0.031+0.113*pow(hash12(id+91.0),2.6);
    float r=length(q)/rad;
    float w=min(0.23/rad-1.0,blur+0.40*pixel*scale/rad);
    float k=smoothstep(0.0,pixel*scale,rad)/(1.0+w*w*3.0);
    if(r<1.0+2.0*w && hash12(id+scale*31.0)<0.49){
        vec2 uv=q/rad;
        float rim=bell((r-0.87)/(0.085+w));
        float shine=bell(length(uv-vec2(-0.36,0.57))/(0.195+w));
        vec3 b=c*(1.13-0.98*smoothstep(0.25,0.83,r));
        b+=vec3(0.75,0.92,1.0)*(rim*(0.22+0.62*abs(uv.y))+4.0*shine+0.7*bell(length(uv-vec2(0.22,-0.68))/(0.21+w)));
        c=mix(c,b,k*(1.0-smoothstep(1.0-w,1.0+w,r)));
    }
    return c;
}
vec3 sceneC(vec2 p,float t,float pixel){
    float phase=6.2831853*t;
    float wave=0.06*sin(phase+2.5*p.x+1.7*p.y);
    float shafts=valueNoise(vec2(3.6*(p.x-0.52*p.y+wave),p.y*0.55));
    vec3 c=vec3(0.014,0.127,0.166)*exp(2.1*p.y)*(0.1+1.48*shafts*shafts);
    c+=vec3(2.25,1.03,0.32)*exp(-2.7*dot(p-vec2(-1.05,1.03),p-vec2(-1.05,1.03)));
    c=bubbles(c,p,t,3.7,9.0,0.46,pixel);
    c=bubbles(c,p,t,12.0,25.0,0.16,pixel);
    if(DEBUG_MODE==5)c=vec3(0.0);
    vec2 front=p-vec2(-0.48,-0.028);
    vec2 back=p-vec2(0.77,0.10);
    float shadow=smoothstep(0.88,1.19,length(front-vec2(0.045,-0.025)));
    c=sliceC(c,back/0.784,phase+0.8,-0.93,-0.43,pixel/0.784,0.14+0.66*shadow);
    c=sliceC(c,front/0.898,phase,0.52,0.38,pixel/0.898,1.0);
    if(DEBUG_MODE==0){
        c=bubbles(c,p,t,8.2,19.0,0.033,pixel);
        c=bubbles(c,p,t,2.65,7.0,0.037,pixel);
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float pixel=2.0/iResolution.y;
    vec2 p=(fragCoord-0.5*iResolution.xy)*pixel;
    float t=mod(iTime,3.0)/3.0;
    vec3 c=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 offset=turnC(1.57079633*float(i))*vec2(0.125,0.375);
        vec3 light=sceneC(p+pixel*offset,t,pixel*0.67);
        if(DEBUG_MODE==5){c+=0.25*light;continue;}
        c+=0.25*tonemapAgXPunchy(light/(1.0+0.12*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
