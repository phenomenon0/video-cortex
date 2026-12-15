#version 300 es
// vec3 domFold(vec3 p, vec3 n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-152-domFold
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
const float TAU = 6.28318530717959;
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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

// ---- shader-skills library: domain ----
// Fold space across the plane through the origin with unit normal n. Points behind the plane are reflected.
vec3 domFold(vec3 p, vec3 n) { return p - 2.0 * min(dot(p, n), 0.0) * n; }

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
// Canopy window
// @render time=0.56
const float roll=.135;
const float framing=1.16;
float aa,phase;
float lift(bool fore){
    return fore?.41-.345*cos(phase)+.045*sin(phase*2.):.36-.29*cos(phase-.21);
}
float ink(float d){return 1.-smoothstep(-aa,aa,d);}
float sqrF(float x){return x*x;}
float lineD(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
// Wing coordinate chart. The two roots share a thoracic hinge.
float outline(float t,bool fore){
    float f=fore?1.24+.33*smoothstep(.13,.56,t)-1.39*smoothstep(.575,1.04,t):
                 .755+.255*sin(3.5*t)-.26*smoothstep(.69,1.,t);
    vec2 cap=max(vec2(0),1.-vec2(t,1.-t)*vec2(5.,4.));
    return f*sqrt(max(0.,1.-dot(cap,cap)));
}
vec3 wing(vec2 p,vec3 base,bool fore,float tilt,float side){
    vec2 u=(p-vec2(.022,fore?.094:.074))/vec2(cos(tilt),1.);
    float a=atan(u.y,max(.00001,u.x));
    float r=length(u);
    float t=fore?(a+.49)/1.53:(a+1.56)/1.91;
    if(t<=0.||t>=1.||u.x<=0.)return base;
    float cell=t*(fore?11.:10.)+.24*sin(r*4.+a)+.23*sin(t*9.)+.13*sin(17.*t);
    float w=fract(cell)-.5;
    float arc=cos(TAU*w);
    vec2 uv=u*vec2(side,1);
    float grain=valueNoise(uv*54.);
    float mottle=valueNoise(uv*12.);
    float f=outline(t,fore)+(fore?.009:.018)*arc+.013*(grain-.5);
    float d=f-r;
    if(d<-.015)return base;
    float k=hash11(floor(cell)+float(fore)*20.);
    float vein=(.5-abs(w))*r*.16;
    // Discocellular cross-vein and secondary branches
    float hub=length((rot2(fore?-.28:.68)*u-vec2(.34,0.))*vec2(1.,3.))-.31;
    vein=mix(.05,vein,smoothstep(-.02,.01,hub));
    vein=min(vein,abs(hub)*.42);
    float ridge=exp(-vein*110.);
    float scales=valueNoise(vec2(r*206.,a*155.+.85*sin(r*120.)));
    float dust=valueNoise(uv*245.);
    float fiber=valueNoise(vec2(r*15.,a*134.));
    float offset=tilt+side*.19-.31+.19*sin(4.*a+r*3.)+.068*sin(TAU*w)+.14*(mottle-.5);
    float flash=exp(-sqrF(offset/.33));
    vec3 blue=mix(vec3(.009,.015,.069),vec3(.013,.102,.65),exp(-sqrF(offset/.62)));
    blue=mix(blue,vec3(.003,.48,1.48),flash);
    blue+=vec3(.08,.38,.2)*flash*flash*smoothstep(.32,.85,fiber);
    vec3 dark=vec3(.009,.005,.006)+vec3(.020,.011,.008)*mottle;
    float edge=.145+.036*arc+.042*sin(15.*t)+.13*smoothstep(.4,.65,t)+.12*smoothstep(.69,.85,t);
    if(!fore)edge=.118+.033*arc+.019*sin(22.*t);
    float boundary=d-edge+.081*(fiber-.5)+.07*(grain-.5)+.07*(scales-.5);
    vec3 c=mix(dark,blue,smoothstep(-.048,.084,boundary)*smoothstep(.04,.42,r));
    float spot=length(vec2((d-edge*.57)*24.,w*3.7));
    float pearl=length(vec2((d-.036)*64.,w*6.));
    float activeMark=smoothstep(.10,.22,t)*(1.-smoothstep(.67,.79,t));
    if(fore){
        c=mix(c,vec3(1.1,.84,.53),activeMark* smoothstep(.18,.46,t)*smoothstep(.02,.12,d)*ink((spot-.71-k*.41+.33*grain)*.029));
    }else{
        float eye=length(vec2((d-.119)*17.,w*2.7));
        c=mix(c,vec3(.73,.144,.009),activeMark*ink((eye-.91+.24*grain)*.05));
        c=mix(c,dark,ink((eye-.54)*.05)*activeMark);
        c+=vec3(.02,.32,.71)*activeMark*ink((eye-.28)*.05);
    }
    c+=vec3(.88,.69,.45)*activeMark*ink((pearl-.49-.37*k)*.016);
    c*=1.-.89*ridge;
    c+=vec3(.044,.051,.064)*ridge*(.5+w);
    c+=vec3(.38,.23,.12)*smoothstep(.0,.012,.014-d)*fiber;
    c*=.19+.56*scales+.36*dust+.39*fiber;
    c*=.79+.28*smoothstep(-.65,.62,a)+.11*sin(41.*a+6.*r);
    // Penumbra below the overlapping forewing
    if(!fore){
        vec2 b=(p-vec2(.036,.073))/vec2(cos(lift(true)),1.);
        float edgeD=length(b)-outline((atan(b.y,max(b.x,.0001))+.49)/1.53,true);
        c*=.34+.66*smoothstep(-.02,.084,edgeD);
    }
    c*=.45+.55*smoothstep(.04,.36,r);
    return mix(base,c,ink(-d+.005*(dust-.5)));
}
float bellF(float x){return exp(-x*x);}
vec3 thorax(vec2 q,vec3 c,float side){
    float y=q.y;
    float x=q.x;
    float hair=valueNoise(vec2(x*310.+sin(y*50.),y*64.));
    float grit=valueNoise(q*241.);
    float seg=fract((y+.52)*17.-x*x*48.);
    float rad=.052*sqrt(max(0.,1.-sqrF((y+.255)/.335)))*(.92+.075*sin(seg*3.14));
    vec3 shell=vec3(.014,.011,.008)+vec3(.046,.077,.112)*bellF((x*side+.022)/.019);
    shell*=.42+.61*sin(seg*3.14);
    shell+=vec3(.24,.14,.064)*bellF((seg-.88)/.07)*grit;
    if(y<0.&&y>-.59)c=mix(c,shell,ink(x-rad));
    float hood=length(vec2(x,(y-.071)*.54));
    vec3 fur=mix(vec3(.012,.009,.008),vec3(.055,.136,.186),hair);
    fur*=.4+1.5*hair*grit+bellF((side*x+.045)/.016);
    fur+=vec3(.32,.19,.077)*hair*hair*smoothstep(.056,.089,hood);
    c=mix(c,fur,ink(hood-.084-.022*(hair-.5)));
    c=mix(c,vec3(.037,.023,.012)*(.45+grit),ink(length(q-vec2(0,.241))-.065));
    vec2 eye=(q-vec2(.048,.255))*vec2(1.25,1.);
    vec3 lens=vec3(.008,.005,.004)+vec3(.1,.072,.045)*grit*smoothstep(.016,.036,length(eye));
    lens+=vec3(.35,.48,.55)*bellF(length(eye-vec2(-side*.014,.019))/.012);
    lens+=vec3(1.4)*bellF(length(eye-vec2(-side*.016,.022))/.005);
    return mix(c,lens,ink(length(eye)-.037));
}
vec3 insect(vec2 p,vec3 c){
    vec3 axis=vec3(cos(roll),-sin(roll),0.);
    float side=sign(dot(p,axis.xy));
    // Reflect in screen space, then align the positive half with the wing chart.
    vec2 q=rot2(roll)*domFold(vec3(p,0.),axis).xy;
    float tilt=lift(true);
    float lag=lift(false);
    vec2 s=q-vec2(.041,.255);
    float y=clamp(s.y,0.,.54);
    float stem=length(s-vec2(y*(.21+y*(.61+.056*sin(phase-.8+side))),y));
    c=mix(c,vec3(.012,.008,.006),ink(stem-.004-.009*bellF((y-.524)/.031)));
    for(int j=0;j<3;j++){
        float h=float(j);
        vec2 knee=vec2(.12+.035*h,.284-.23*h);
        vec2 toe=vec2(.192+.065*h,.388-.41*h);
        float leg=min(lineD(q,vec2(.03,.13-.052*h),knee),lineD(q,knee,toe));
        float foot=lineD(q,toe,toe+vec2(.023,.017-.021*h));
        leg=min(leg,foot+.002);
        c*=1.-.66*bellF(leg/.018);
        c=mix(c,vec3(.012,.01,.007)+.04*bellF(leg/.003),ink(leg-.007));
    }
    c=wing(q,c,false,lag,side);
    c=wing(q,c,true,tilt,side);
    c*=1.-.79*bellF(q.x/.108)*bellF(q.y/.38);
    return thorax(q,c,side);
}
float shadowF(vec2 p,bool fore){
    float tilt=lift(fore);
    p-=vec2(.05,-.06);
    float s=sign(p.x);
    float x=max(0.,(abs(p.x)-.022)/(cos(tilt)+s*.42*sin(tilt)));
    vec2 u=vec2(x,p.y+x*.36*sin(tilt)-(fore?.094:.074));
    float a=atan(u.y,x+.0001);
    float t=fore?(a+.49)/1.53:(a+1.56)/1.91;
    float blur=.075+.21*x*sin(tilt);
    return 1.-smoothstep(-blur,blur,length(u)-outline(t,fore));
}
vec3 forest(vec2 p){
    vec3 c=mix(vec3(.003,.014,.014),vec3(.074,.18,.09),valueNoise(p*2.)*valueNoise(p*4.));
    for(int i=0;i<24;i++){
        vec3 a=hash32(vec2(i,3));
        float r=.055+.16*a.z;
        c+=vec3(.65,.72,.29)*(.035+.24*a.z*a.z)*(.18+.82*valueNoise(a.xy*31.))*smoothstep(-.074,.059,r-length(p-(a.xy-.5)*vec2(4.4,2.6)));
    }
    return c;
}
vec3 leaf(vec2 p){
    vec2 u=rot2(-.52)*p;
    float rib=u.y+.073*sin(2.*u.x)+.09;
    float mask=1.-smoothstep(.78,.86,abs(rib)+u.x*u.x*.08);
    float x=u.x-.87*abs(rib)+.16*rib*rib+.09*sin(u.x*3.);
    float vein=abs(fract(3.5*x)-.5);
    float grain=valueNoise(u*112.);
    float blot=valueNoise(u*7.)+.32*valueNoise(u*26.);
    vec3 leafC=mix(vec3(.006,.032,.014),vec3(.063,.171,.032),blot*.81);
    leafC*=.71+.26*grain+.58*bellF(vein/.036)+.15*bellF(vein/.15);
    leafC*=1.-.48*bellF((rib+.034)/.026);
    leafC+=vec3(.16,.21,.049)*bellF((rib-.008)/.018);
    leafC+=vec3(.035,.039,.012)*bellF((rib+.017)/.006);
    float strand=abs(fract(16.*rib+1.5*sin(x*8.)+.42*valueNoise(u*18.))-.5);
    leafC*=.92+.14*bellF(strand/.079);
    leafC*=.5+1.35*smoothstep(.16,.87,valueNoise(p*2.1));
    float shade=max(shadowF(rot2(roll)*p,true),shadowF(rot2(roll)*p,false));
    leafC*=mix(vec3(1),vec3(.105,.18,.26),shade);
    leafC*=1.-.74*bellF(length(p*vec2(6.,2.1)));
    // Spherical caps, warm transmitted focus opposite the sky reflection.
    const vec3 dew[13]=vec3[13](
        vec3(-1.52,.25,.095),vec3(1.49,-.005,.071),
        vec3(-1.68,.22,.046),vec3(-1.79,.30,.036),
        vec3(-1.71,.35,.013),vec3(-1.64,.45,.022),
        vec3(-1.32,.33,.031),vec3(-1.42,.40,.012),
        vec3(-1.82,.08,.024),vec3(1.37,.08,.039),
        vec3(1.53,-.108,.017),vec3(1.19,.19,.036),
        vec3(1.62,-.042,.012));
    for(int i=0;i<13;i++){
        vec2 center=dew[i].xy;
        float radius=dew[i].z;
        vec2 z=(u-center)/radius;
        float rr=length(z);
        if(rr>2.2)continue;
        float pen=1.6*aa/radius;
        leafC*=1.-.78*bellF(length(z-vec2(.08,-.43))/.97);
        vec3 n=vec3(z,sqrt(max(.0,1.-dot(z,z))));
        vec3 drop=leafC*(.44+.67*n.z)+vec3(.031,.066,.056)*pow(1.-n.z,2.);
        drop+=vec3(.92,1.09,.31)*bellF(length(z-vec2(.09,-.62))/.34);
        drop+=vec3(.18,.27,.3)*bellF((n.y-.53)/.28)*(.3+.7*n.z);
        drop+=vec3(4.,4.,3.)*bellF(length(z-vec2(-.18,.56))/(.125+.24*pen));
        drop+=vec3(.8,.94,.86)*bellF(length(z-vec2(.09,.64))/.068);
        leafC=mix(leafC,drop*(1.-.83*shade),1.-smoothstep(1.-pen,1.+pen,rr));
    }
    return mix(forest(p),leafC,mask);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TAU*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    aa=1.45/iResolution.y;
    vec2 p=uv*framing+vec2(0,.055);
    vec3 bg=leaf(p);
    vec3 c=vec3(0);
    // Rotated grid covers narrow veins and hairs without temporal jitter.
    for(int i=0;i<4;i++){
        vec2 jitter=rot2(float(i)*1.57079633)*vec2(.375,.125);
        c+=.25*insect(p+jitter*(2.*framing/iResolution.y),bg);
    }
    fragColor=vec4(linearToSrgb(tonemapAgX(c*1.56*exp(-.24*dot(uv,uv))))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
