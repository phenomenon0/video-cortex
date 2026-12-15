#version 300 es
// float sdUnevenCapsule(vec2 p, float r1, float r2, float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-105-sdUnevenCapsule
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
// ---- shader-skills library: common ----
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}

// ---- shader-skills library: sdf2d ----
// Tapered capsule: circle r1 at origin hulled with circle r2 at (0, h).
float sdUnevenCapsule(vec2 p, float r1, float r2, float h) {
    p.x = abs(p.x);
    float b = (r1 - r2) / h;
    float a = sqrt(1.0 - b * b);
    float k = dot(p, vec2(-b, a));
    if (k < 0.0) return length(p) - r1;
    if (k > a * h) return length(p - vec2(0.0, h)) - r2;
    return dot(p, vec2(a, b)) - r1;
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// FIRST LIGHT / Drosera — single pass, no textures
// @render time=1.2
const float breeze=.114;
const float exposure=1.03;
float phase,px;
float maskD(float d,float w){return 1.-smoothstep(-w,w,d);}
float sq(float x){return x*x;}
float bell(vec2 v){return exp(-dot(v,v));}

// Distant pools of light seen through reeds
vec3 wetland(vec2 p){
    float f=valueNoise(p*1.43+2.)+.38*valueNoise(p*3.6);
    float sun=bell((p-vec2(-1.12,.92))*vec2(.78,.93));
    vec3 c=mix(vec3(.002,.005,.009),vec3(.028,.126,.106),f*f);
    c+=sun*vec3(.46,.26,.064)*(.08+f)*f;
    for(int i=0;i<65;i++){
        vec2 s=hash22(vec2(i,8));
        vec2 q=p-(s-.5)*vec2(4.2,2.7);
        float r=.025+.205*hash11(float(i));
        float d=length(q)-r;
        float b=.015+.32*r;
        c+=mix(vec3(.055,.17,.18),vec3(1.5,.85,.34),sun)*sq(s.y+.14)*(.04+.68*hash11(float(i+80)))*(maskD(d,b)+.17*exp(-sq(d/b)));
    }
    for(int j=0;j<22;j++){
        vec2 pos=hash22(vec2(j,72));
        float rad=.02+.082*pos.y;
        float d=length(p-vec2(-1.8,-.8)-pos*vec2(2.48,1.9))-rad;
        c+=vec3(.81,.55,.16)*maskD(d,.016+.34*rad)*sq(pos.y)*sq(hash11(float(j+11)));
    }
    return c*(.18+.94*sun+.27*f);
}
// Blurred second plane of tentacles
void haze(inout vec3 c,vec2 p,float j){
    vec2 s=hash22(vec2(j,43));
    float w=.045+.125*s.x;
    vec2 q=p-vec2(.34*j+.16*s.x,1.64*s.y-.85);
    q.x-=.11*j*q.y+.08*sin(phase-.7*j+q.y);
    float r=.05+.11*s.y;
    float d=sdUnevenCapsule(q+vec2(0,2),.056,.012,2.);
    c=mix(c,vec3(.24,.032,.012),.033/w*maskD(d,w));
    float l=length(q);
    c=mix(c,vec3(.36,.035,.01),maskD(l-r*.6,w)*.69);
    c+=vec3(1.2,.67,.32)*bell((q+vec2(.45,-.56)*r)/w)*.066/w;
    c+=vec3(.23,.34,.3)*exp(-sq((l-r)/w))*.044/w;
}

// Transmission through the curved air/mucilage interfaces
vec3 bead(vec2 v,vec2 center,vec2 axis,float seed,float aa){
    float z=sqrt(max(.0001,1.-dot(v,v)));
    vec3 n=normalize(vec3(v,z));
    vec3 ray=refract(vec3(0,0,-1),n,1./1.34);
    vec3 exitP=n-2.*dot(n,ray)*ray;
    vec3 transmitted=refract(ray,-exitP,1.34);
    vec3 reflected=reflect(vec3(0,0,-1),n);
    vec2 view=transmitted.xy+.14*center;
    // Dark reed silhouettes seen through the far surface.
    float sky=smoothstep(-.13,.13,view.y+.09+.09*sin(17.*view.x+seed));
    vec3 c=mix(vec3(.002,.011,.012),vec3(.28,.55,.56),sky);
    c*=.12+valueNoise(8.*view+center)+.42*valueNoise(view*21.);
    c+=vec3(4.,2.1,.7)*bell((view-vec2(-.48,.48)) * vec2(3.,4.));
    float reed=view.x+.32*view.y+.047*sin(view.y*9.+seed);
    c*=.37+.63*smoothstep(.016,.14,abs(reed-.57*cos(seed)));
    c+=vec3(5.,3.,1.)*bell((view-vec2(-.53,.49))*18.);
    c*=.27+.73*smoothstep(-.98,-.44,transmitted.z);

    // Gland at the central plane. The stalk continues inside the lens.
    vec2 u=v-ray.xy*z/ray.z;
    vec2 g=vec2(dot(u,vec2(axis.y,-axis.x)),dot(u,axis));
    g.y+=.43+.042*cos(seed);
    g.x*=1.+.22*sin(seed*2.4);
    g.x+=.052*sin(seed*3.)*g.y;
    float cells=valueNoise(g*19.+seed);
    float gland=sdUnevenCapsule(g,.134,.267,.47)+.037*(cells-.5);
    float neck=sdUnevenCapsule(g+vec2(0,.58),.068,.083,.61);
    float d=min(neck,gland);
    float edge=exp(10.*min(0.,d));
    float scatter=.15+.85*smoothstep(-.25,.24,-g.x+.22*g.y);
    vec3 red=mix(vec3(.012,.0003,.002),vec3(1.96,.066,.004),edge*scatter);
    if(d<aa){
        // Domed secretory cells on the pigmented head
        vec3 papilla=voronoiBorder((g+.012*valueNoise(g*18.))*vec2(27.,23.)+seed,.89);
        float wall=smoothstep(.01,.16,papilla.x);
        float light=bell((papilla.yz-vec2(.16,-.22))*5.5);
        red*=.28+.68*(.48+.52*wall)*(.12+cells+.63*valueNoise(g*46.));
        red+=vec3(.35,.087,.035)*light*wall*(.21+scatter);
        red+=vec3(.187,.005,.001)*bell((g-vec2(-.09,.45))*5.)*wall;
    }
    red+=vec3(.58,.105,.015)*exp(-sq((d+.025)/.019))*scatter;
    c=mix(c,red,maskD(d,aa));
    float fres=.021+.979*pow(max(0.,1.-z),5.);
    vec3 env=vec3(.025,.076,.09)+vec3(.7,.99,1.1)*smoothstep(-.1,.5,reflected.y);
    env*=.13+valueNoise(reflected.xy*7.+center);
    vec2 a=reflected.xy-vec2(-.63,.58)+.076*center;
    a.y+=.066*sin(seed)*a.x;
    float front=smoothstep(-.2,.1,reflected.z);
    env+=vec3(280.,210.,133.)*front*(11.*bell(a/.053)+.58*bell(a/vec2(.13,.061))+.071*bell(a/.33));
    env+=vec3(31.,48.,57.)*bell((reflected.xy-vec2(.55,.47))*vec2(26,5))*front;
    env+=vec3(83.,88.,88.)*bell((a-vec2(.16,-.06))/.029)*front;
    env+=vec3(14.,23.,28.)*bell((a+vec2(-.28,-.17))*vec2(8.,42.))*front;
    env+=vec3(3.,3.4,3.7)*smoothstep(.7,.87,n.y)*exp(-sq((z-.21)/.085));
    c=mix(c,env,fres);
    c+=vec3(2.,1.2,.43)*exp(-sq((length(v)-.936)/.042))*bell((v-vec2(.62,-.71))*3.);
    return c;
}

void tentacle(inout vec3 c,vec2 p,vec2 tip,float r,float slope,float curve,float seed){
    float wave=phase-1.21*tip.x-.51*tip.y+.16*cos(seed);
    float sway=breeze*sin(wave);
    vec2 center=tip+vec2(sway,-slope*sway+.016*sin(2.*wave));
    float h=center.y+1.42;
    vec2 q=p-vec2(tip.x,-1.42);
    float t=clamp(q.y/h,0.,1.);
    // Use rest length for the root so it cannot slide as the tip rises.
    float dy=(t-1.)*(tip.y+1.42);
    q.x-=slope*dy+curve*sq(dy)+sway*t*t;
    float tilt=(slope+2.*curve*dy)*(tip.y+1.42)/h+2.*sway*t/h;
    q.x/=sqrt(1.+tilt*tilt);
    float a=.29*r,b=.078*r;
    float d=sdUnevenCapsule(q,a,b,h);
    if(d<px*2.){
        float u=clamp(q.x/mix(a,b,t),-1.,1.);
        float z=sqrt(max(.0,1.-u*u));
        vec2 st=vec2(asin(u)*3.,t*(tip.y+1.42)*25.)+seed;
        float cell=valueNoise(st*vec2(3.,1.6));
        vec3 tissue=voronoiBorder(st*vec2(2.1,.64),.95);
        float membrane=exp(-sq(tissue.x/.09));
        float fibre=valueNoise(st*vec2(6.,.24));
        float glint=exp(-sq((u+.55+.14*(cell-.5))/.135));
        vec3 base=mix(vec3(.31,.104,.008),vec3(.45,.004,.011),smoothstep(.0,.73,t));
        vec3 stem=base*(.12+.54*z+.84*max(0.,-u))*(.22+.87*cell+.6*fibre);
        stem*=.42+.81*sq(u)+.41*membrane;
        stem+=vec3(.52,.12,.03)*exp(-sq((u-.85)/.07))*(cell+.28);
        stem+=vec3(1.3,.56,.18)*(glint*(.24+.51*membrane)+pow(abs(u),5.)*.35);
        float separation=length(p-center)/r;
        stem*=.13+.87*smoothstep(.98,1.34,separation);
        stem+=vec3(1.7,.26,.025)*exp(-sq((separation-1.29)/.085))*sq(z);
        c=mix(c,stem,maskD(d,px*1.2));
    }
    vec2 axis=normalize(vec2((slope*(tip.y+1.42)+2.*sway)/h,1));
    vec2 v=(p-center)/r;
    v.x*=1.+.057*sin(seed)*v.y*clamp(1.-abs(v.y)*.5,0.,1.);
    v.y*=1.+.039*sin(2.*wave+seed)+.07*v.y*clamp(1.-abs(v.y)*.5,0.,1.);
    // A meniscus pulled down the stalk by adhesion
    float wet=bell(vec2(dot(v,vec2(axis.y,-axis.x))/.21,(dot(v,axis)+1.)/.34));
    v+=axis*(.114*wet);
    float l=length(v);
    if(l<1.+px/r)c=mix(c,bead(v,center,axis,seed,px/r),maskD((l-1.)*r,px));
}
vec3 photograph(vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    px=1.2/iResolution.y;
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=wetland(p);
    for(int i=-6;i<=6;i++) haze(c,p,float(i));
    tentacle(c,p,vec2(-1.39,-.23),.125,-.56,-.13,4.);
    tentacle(c,p,vec2(-.86,.43),.203,-.27,-.11,1.);
    tentacle(c,p,vec2(-.324,-.14),.147,-.14,.06,3.);
    tentacle(c,p,vec2(.327,.315),.392,.38,.125,2.);
    tentacle(c,p,vec2(1.196,-.137),.183,.6,.145,8.);
    // Off-axis sun scattered in the lens
    c+=vec3(.084,.035,.009)*bell((p-vec2(-1.56,1.12))*1.32);
    c*=exposure*(1.-.55*smoothstep(.55,2.2,length(p)));
    return tonemapAgXPunchy(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        sum+=photograph(fragCoord+offset);
    }
    fragColor=vec4(linearToSrgb(sum*.25)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
