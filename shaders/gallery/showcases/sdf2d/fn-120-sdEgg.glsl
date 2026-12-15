#version 300 es
// float sdEgg(vec2 p, float ra, float rb) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-120-sdEgg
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

// ---- shader-skills library: sdf2d ----
// Egg built from four tangent arcs (Moss-style): a bottom half-disk of radius ra centered at the origin, a top cap of radius rb, and two side arcs of radius 2 ra joining them. rb = ra is a disk; smaller rb makes a pointier egg. Spans y from -ra to sqrt((2 ra - rb)^2 - ra^2) + rb. Needs 0 < rb <= ra.
float sdEgg(vec2 p, float ra, float rb) {
    p.x = abs(p.x);
    float c = sqrt((2.0 * ra - rb) * (2.0 * ra - rb) - ra * ra);   // height of the cap center
    if (p.y < 0.0) return length(p) - ra;
    // past the line from the right arc's center (-ra, 0) through the cap center, the cap is nearest
    if (ra * p.y > c * (p.x + ra)) return length(p - vec2(0.0, c)) - rb;
    return length(p + vec2(ra, 0.0)) - 2.0 * ra;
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
// Lapis | peacock train in a cross breeze
// @render time=0.25
const float TILT=1.13;
const float PITCH=84.;
const float SWAY=.062;
float veil(float d,float w){return 1.-smoothstep(-w,w,d);}
float bell(float x){return exp(-x*x);}
float sqr(float x){return x*x;}

// Out of focus neighboring vanes. Wider defocus extinguishes the fine shafts.
vec3 train(vec2 p,float t){
    vec3 c=vec3(.002,.006,.007);
    for(int i=0;i<4;i++){
        float k=float(i);
        vec2 q=p+vec2(-1.4+.87*k,.08*sin(t+k));
        float h=q.x+.44*q.y+.23*q.y*q.y+.24*sin(k*3.8+q.y*2.);
        float v=valueNoise(vec2(13.*h+80.*k,q.y*1.5));
        vec3 tint=mix(vec3(.004,.095,.086),vec3(.34,.19,.027),smoothstep(.3,.95,valueNoise(vec2(h*3.+k,q.y))));
        c+=tint*bell(h*2.9)*(.03+.49*v*v)*(.3+.7*bell((q.y-.6*sin(k*8.))*2.));
    }
    return c;
}

// One coordinate follows the barb, the other counts barbs from the rachis.
vec3 plume(vec2 p,float t,float px,vec3 back){
    float y=p.y;
    float side=sign(p.x);
    float x=abs(p.x);
    float drift=sin(t-2.4*y);
    float flex=.24*drift+.07*sin(2.*t+y*4.);
    float s=1.+.29*cos(3.3*y+.24)+.04*sin(7.*y+side);
    float root=.188*log(1.+exp(-6.1*(y+.50)))-.102*y;
    float u=x/s+root;
    float loose=smoothstep(.34,.90,u);
    u+=.012*sin(6.*y+side*2.+u*8.)+.006*sin(12.*y-u*10.);
    u+=loose*(.046*sin(5.*y+5.*u+side+flex)+.019*sin(4.*y+18.*u+side+drift*.3));
    float lane=u*PITCH;
    float seed=step(0.,p.x)*293.;
    float eye=sdEgg(p,.56,.22);
    float pool=sdEgg(p+vec2(.005,.046),.372,.215);
    float heart=sdEgg(p+vec2(.008,-.008-.131*bell(12.*(p.x+.012))),.246,.185);
    float vane=veil(eye-.027,.058);
    vec3 col=back*(1.-.88*veil(eye-.06,.14));
    float glancing=smoothstep(0.,.11,x)*side*(.55*y+.25*sin(4.*y)+.34*x)+flex-.11;
    float beam=bell(3.6*(p.x+.39*y-.8*flex));
    float shaft=veil(y+.49,.095);
    for(int j=-3;j<=3;j++){
        float ix=floor(lane)+float(j);
        float id=ix+seed;
        float a=hash11(id), b=hash11(id+153.), c=hash11(id+430.);
        float f=lane-ix-.5+.34*(a-.5)+(.14+1.84*loose)*sin(y*(6.+b*5.)+c*6.+flex);
        if(abs(f)>1.45) continue;
        float tip=1.19-.26*x+.29*(a-.5)-.64*smoothstep(.38,1.25,u);
        float lengthMask=veil(y-tip,.034)*veil(u-1.58-.48*b,.08);
        float taper=smoothstep(0.,.22,tip-y);
        float w=mix(.115+.23*c,.57,vane)*(.26+.74*taper);
        // Lens softens the receding, unzipped outer vane.
        float af=px*PITCH*.39+.22*smoothstep(.12,.57,eye);
        float density=mix(1.,.12+.88*smoothstep(.16,.59,b),loose);
        lengthMask*=density;
        // The angled rows of barbules skip, break and catch the strip light.
        float z=y*(203.+45.*c)-abs(f)*1.85+7.*x;
        float node=mix(valueNoise(vec2(id,z)),.5,smoothstep(.63,2.5,px*228.));
        float twig=.5+.5*cos(z*6.28318)*veil(px*218.-.46,.35);
        float fill=veil(abs(f)-w*(.68+.51*node+.15*twig),af)*lengthMask;
        float rib=veil(abs(f)-.092*taper,af)*lengthMask;
        float shift=.033*(a-.5)+.004*sin(z*.28)+.008*(node-.5);
        float hue=.5+.5*sin(glancing*5.+a+1.4*y);
        vec3 green=mix(vec3(.04,.103,.009),vec3(.002,.155,.094),hue);
        vec3 gold=mix(vec3(.32,.066,.012),vec3(.77,.45,.065),hue);
        vec3 teal=mix(vec3(.001,.17,.42),vec3(.005,.59,.39),hue);
        vec3 indigo=mix(vec3(.014,.004,.126),vec3(.001,.132,.66),hue);
        vec3 ink=vec3(.001,.0015,.012);
        vec3 pigment=mix(green,gold,veil(eye+shift,.033));
        pigment=mix(pigment,vec3(.095,.025,.007),veil(eye+.089+shift,.018));
        pigment=mix(pigment,teal,veil(eye+.121+shift,.014));
        pigment=mix(pigment,indigo,veil(pool+shift*.66,.026));
        float dark=veil(heart+shift*.48,.014);
        pigment=mix(pigment,ink,dark);
        float flash=bell(5.5*(glancing+.66*(c-.5)+.17*(node-.5)));
        float diffuse=(.12+.73*beam+1.64*flash)*(.36+1.2*b)*(.17+1.42*node+.17*twig);
        vec3 bar=pigment*diffuse;
        bar+=vec3(.48,.66,.48)*(.015+.72*flash)*rib*(1.-.974*dark)*(.15+node);
        bar+=gold*8.*bell(13.*(glancing+.43*(a-.5)))*sqr(node)*rib*(1.-vane);
        col*=1.-.54*lengthMask*veil(abs(f-.19)-w,af+.16);
        col=mix(col,bar,max(fill,rib));
    }
    float width=.003+.022*max(0.,-y-.35);
    float q=p.x/width;
    col*=1.-shaft*.72*bell((q-.88)*.58);
    vec3 quill=vec3(.34,.18,.048)*(.12+.85*bell((q+.35)*1.6)+.92*bell((q+.52)*9.));
    quill*=.71+.46*valueNoise(vec2(q*7.,y*17.));
    return mix(col,quill,shaft*veil(x-width,px));
}
vec3 exposure(vec2 uv,float t,float px){
    float r=TILT+SWAY*sin(t);
    vec2 p=mat2(cos(r),-sin(r),sin(r),cos(r))*uv;
    p.y+=.11;
    p.x-=.043*sin(t-2.*p.y)+.023*cos(5.*p.y);
    vec3 col=plume(p,t,px,train(uv,t));
    return tonemapAgX(col*1.32/(1.+.28*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.);
    float px=2./iResolution.y;
    for(int i=0;i<9;i++){
        vec2 off=(vec2(i%3,i/3)-1.)/3.;
        col+=exposure((2.*(fragCoord+off)-iResolution.xy)/iResolution.y,6.2831853*mod(iTime,3.)/3.,px)/9.;
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
