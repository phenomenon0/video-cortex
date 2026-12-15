#version 300 es
// vec2 domRepeatMirror(vec2 p, vec2 s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-147-domRepeatMirror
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
// Trousseau | hand laid gold and step-cut tourmaline
// @render time=0.35
#define SAMPLES 32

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

// ---- shader-skills library: domain ----
// Mirrored repetition: every other cell is flipped, so shapes touching the cell border join seamlessly.
vec2 domRepeatMirror(vec2 p, vec2 s) {
    vec2 cell = floor(p / s + 0.5);
    vec2 local = p - s * cell;
    return local * (1.0 - 2.0 * mod(cell, 2.0));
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
const float span=1.65;
const float row=1.24;
const float lift=.314;
const float pi=3.14159265;
const vec3 alloy=vec3(1.,.55,.185);
float px;
vec3 V,L;
float edge(float d){return 1.-smoothstep(-px,px,d);}
float sat1(float v){return clamp(v,0.,1.);}
float gaussian(float x){return exp(-x*x);}
vec2 unit2(vec2 a){return a*inversesqrt(max(1.e-10,dot(a,a)));}
vec2 perp2(vec2 a){return vec2(-a.y,a.x);}

// Reflected strips of the studio and a large, cool window.
vec3 room(vec3 R,float blur){
    float band=R.x+.32*R.y;
    float window=smoothstep(.23-blur,.23+blur,R.z)*smoothstep(.29-blur,.29+blur,-band);
    float rim=gaussian((band-.69)/(.048+blur))*sat1(2.*R.z+.6);
    float top=gaussian((R.y-.84)/(.032+blur));
    return vec3(.033,.023,.018)+vec3(.16,.11,.08)*sat1(-R.y)
          +vec3(.85,.94,1.15)*window*(2.9+2.*R.y)
          +vec3(5.,3.7,2.8)*rim+vec3(2.8,3.,3.5)*top;
}
vec3 metal(vec3 n,float seed,float rough){
    vec3 R=reflect(-V,n);
    float k=max(0.,dot(n,L));
    vec3 f=mix(alloy,vec3(1.),pow(1.-sat1(dot(n,V)),5.));
    return f*(room(R,rough)+.24*k+5.*pow(max(dot(R,L),0.),28.))*(.53+.72*seed);
}

// A round bundle wound with a finer, oblique, corrugated strip.
vec3 wire(vec3 bg,float d,float radius,vec2 T,float turns,float seed,float altitude){
    float gap=abs(d)-radius;
    float castGap=abs(d+dot(perp2(T),L.xy)*altitude)-radius;
    bg*= (1.-.72*exp(-max(0.,gap)*111.))*(1.-.78*exp(-max(0.,castGap)*42.));
    if(gap>px)return bg;
    float a=clamp(d/radius,-.995,.995);
    float phase=turns+.42*asin(a);
    float c=cos(2.*pi*phase);
    float s=sin(2.*pi*phase);
    float z=sqrt(1.-a*a);
    vec3 N=vec3(perp2(T)*a,z);
    vec3 across=vec3(perp2(T)*z,-a);
    N=normalize(N+(.38*s-.09*s*c)*(vec3(T,0.)+.58*across)+.16*(seed-.5)*across);
    vec3 gold=metal(N,seed,.145)*(.66+.34*c)*(.45+.55*z);
    return mix(bg,gold,edge(gap));
}
float cut8(vec2 p){
    p=abs(p);
    return max(max(p.x,p.y),.7353*(p.x+p.y));
}
vec2 facet(vec2 p){
    vec2 a=abs(p);
    if(.7353*(a.x+a.y)>max(a.x,a.y))return sign(p)*.707107;
    return a.x>a.y?vec2(sign(p.x),0.):vec2(0.,sign(p.y));
}
vec3 jewel(vec3 bg,vec2 p,float seed,float id){
    vec2 size=vec2(.222,.143);
    vec2 b=p/size;
    float r=cut8(b);
    // Offset each supporting plane in physical units for even rim width.
    vec2 straight=abs(p)-size;
    vec2 diag=vec2(.7353)/size;
    float bevel=(dot(diag,abs(p))-1.)/length(diag);
    float dist=max(bevel,max(straight.x,straight.y));
    vec2 F=sign(p)*(dist==bevel?unit2(diag):
        (straight.x>straight.y?vec2(1,0):vec2(0,1)));
    bg*=1.-.92*exp(-max(0.,cut8((p+.043*L.xy)/size)-1.28)*5.);
    if(r>1.55)return bg;
    // Rolled bezel with darkened solder line and granulated outer edge.
    float a=clamp((dist-.009)/.016,-.99,.99);
    vec3 rim=metal(vec3(a*F,sqrt(1.-a*a)),seed,.09);
    bg=mix(bg,alloy*(.085+.095*seed),edge(dist-.042));
    bg=mix(bg,rim,edge(dist-.026));
    vec2 oct=facet(b);
    vec2 tangent=perp2(oct);
    float len=abs(oct.x*oct.y)>.1?.278:.36;
    float u=dot(b,tangent);
    float stepLen=2.*len/(abs(oct.y)>.95?6.:4.);
    vec2 bead=vec2((fract(u/stepLen)-.5)*stepLen*length(tangent*size),dist-.032);
    float m=length(bead)/.010;
    vec2 beadAxis=unit2(oct/size);
    vec3 nb=vec3(unit2(bead.x*perp2(beadAxis)+bead.y*beadAxis)*min(m,1.),sqrt(max(0.,1.-m*m)));
    bg=mix(bg,metal(nb,seed,.11),edge((m-1.)*.010));
    if(dist>px)return bg;
    // Three crown steps, a broad table, and nested virtual pavilion facets.
    float slope=r<.61?0.:(r<.77?.29:(r<.91?.55:.88));
    vec3 N=normalize(vec3(unit2(facet(b)/size)*slope,1.));
    vec3 R=reflect(-V,N);
    vec3 ray=refract(-V,N,.612);
    vec2 inner=b+ray.xy*vec2(.56,.9);
    vec2 face=facet(inner);
    float depth=cut8(inner);
    float stair=floor(depth*5.);
    float channel=dot(perp2(face),inner);
    float split=step(.0,channel+.16*(fract(depth*5.)-.5));
    vec3 bounce=normalize(vec3(face*(.43+.145*stair)+perp2(face)*(.31*split-.15),1.));
    vec3 path=reflect(ray,bounce);
    float glow=.08+.74*gaussian((path.x+.23)*3.)+2.2*gaussian((path.y-.71)*6.);
    float veil=valueNoise(35.*p+id);
    float flaw=valueNoise(p*vec2(38.,245.)+veil*3.);
    vec3 body=vec3(.004,.41,.285)*glow*(.52+.67*veil)
             *(.46+.54*fract(depth*5.))*(.73+.29*split);
    body+=vec3(.08,.25,.16)*smoothstep(.76,.94,flaw);
    vec3 crystal=body+.067*room(R,.025)+vec3(4.)*pow(max(0.,dot(R,L)),160.);
    crystal*=.36+.64*smoothstep(0.,.055,1.-r);
    return mix(bg,crystal,edge(dist));
}

// Satin-stitch fans in the negative spaces above and below the crossings.
// Each thread follows its own ray from the base to a scalloped edge.
vec3 fan(vec3 bg,vec2 p,float seed){
    if(p.y<.07 || p.y>.458 || abs(p.x)>.36)return bg;
    float angle=atan(p.x,p.y-.064);
    float a=floor(angle*21.+.5)/21.;
    vec2 axis=vec2(sin(a),cos(a));
    float u=dot(p-vec2(0,.064),axis);
    float d=dot(p-vec2(0,.064),perp2(axis));
    float l=.358-.13*abs(a)-.042*(1.-cos(13.*a));
    float mask=max(max(.089-u,u-l),abs(d)-u*.0235);
    float h=d/max(.001,u*.024);
    float sheen=gaussian((dot(axis,L.xy)-.12+1.15*(u-.21)) * 4.);
    float rib=.18+.82*sqrt(max(0.,1.-h*h));
    vec3 thread=mix(vec3(.009,.048,.064),vec3(.028,.32,.325),sheen);
    thread*=rib*(.52+seed)*(.5+.5*smoothstep(.1,.3,u));
    thread*=1.-.68*smoothstep(l-.017,l,u);
    return mix(bg,thread,edge(mask));
}

vec3 embroidery(vec2 p,float time){
    float fold=2.7*p.y+1.85*p.x-time;
    float bend=cos(fold);
    float center=floor(p.x)+.5;
    float lock=1.-smoothstep(.26,.48,abs(p.x-center));
    float roll=.044*sin(fold)+.009*sin(6.*p.x+time);
    p.y+=mix(roll,.044*sin(1.85*center-time)+.009*sin(6.*center+time),lock*(1.-smoothstep(.24,.48,abs(p.y))));
    float nap=valueNoise(p*9.);
    p+=.003*vec2(nap,valueNoise(p*17.));
    float tilt=mix(bend,cos(1.85*center-time),lock*(1.-smoothstep(.19,.28,abs(p.y))));
    V=normalize(vec3(.08+.21*tilt,-.26+.19*tilt,1.));
    L=normalize(vec3(-.64+.18*sin(time),.64+.18*bend,.69+.34*bend));
    float seed=valueNoise(p*211.);
    vec2 loom=p*vec2(136.,164.);
    float weft=sin(2.*pi*loom.y+1.2*sin(pi*loom.x)+1.6*nap);
    float warp=cos(2.*pi*loom.x+sin(pi*loom.y));
    vec3 col=vec3(.005,.026,.045)*(.72+.29*weft+.22*warp+.68*seed)*(.48+nap);
    vec2 q=domRepeatMirror(p,vec2(1.,row));
    float parity=1.-2.*mod(floor(p.y/row+.5),2.);
    float y=q.y*parity;
    vec2 e=vec2(fract(p.x)-.5,y);
    col=fan(col,vec2(p.x-floor(p.x+.5),abs(y)),seed);
    col=jewel(col,e,seed,floor(p.x)*17.);
    float crest=lift*sin(pi*q.x)*parity;
    float grad=lift*pi*cos(pi*p.x)*parity;
    // Alternate over and under at successive crossings. The order
    // changes midway between crossings, where the bundles are disjoint.
    for(int i=0;i<2;i++){
        float side=(i==0?-1.:1.)*sign(cos(pi*p.x));
        float k=side*grad;
        vec2 T=unit2(vec2(1.,k));
        float d=(y-side*crest)*T.x;
        float arc=p.x+.032*sin(2.*pi*p.x)+d*T.y;
        float u=arc*47.+.12*nap;
        float height=.037+(i==1?.062*gaussian(d/.13)*gaussian(crest/.13):0.);
        col=wire(col,d,.034,T,u,seed,height);
        col=wire(col,d-.053,.015,T,-arc*62.,seed,height*.66);
        col=wire(col,d+.053,.015,T,-arc*62.,seed,height*.66);
        // Paired couching stitches, offset from the high point.
        float seam=abs(fract(p.x+.5)-.5)-.275;
        float local=seam+sign(p.x-floor(p.x+.5))*d*T.y;
        float tie=abs(abs(local)-.007)-.0047;
        float crossD=max(tie,abs(d)-.073);
        float a=clamp(d/.074,-.998,.998);
        vec3 N=vec3(perp2(T)*a,sqrt(1.-a*a));
        vec3 thread=vec3(.47,.155,.037)*(.29+seed)*(.38+.72*max(0.,dot(N,L)));
        thread+=alloy*1.6*gaussian((a+.27)*4.);
        col*=1.-.68*exp(-max(0.,crossD)*226.);
        col=mix(col,thread,edge(crossD));
    }
    float hem=abs(y)-.516;
    col=wire(col,hem,.023,vec2(1,0),p.x*44.,seed,.029);
    col=wire(col,hem+.05,.012,vec2(1,0),-p.x*54.,seed,.015);
    float pool=gaussian((p.x-.51+.26*sin(time))*.97);
    return col*(.66+.45*bend)*(.64+.54*nap)*(.34+1.17*pool);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(fragCoord-.5*iResolution.xy)/iResolution.y;
    float t=2.*pi*fract(iTime/3.);
    px=.36*span/iResolution.y;
    vec3 sum=vec3(0.);
    float blur=.65/iResolution.y+.008*pow(abs(uv.y+.16*uv.x)*1.65,2.);
    for(int j=0;j<SAMPLES;j++){
        float a=2.39996*float(j);
        vec2 lens=vec2(cos(a),sin(a))*sqrt((float(j)+.5)/float(SAMPLES));
        vec2 st=uv+blur*lens;
        vec2 p=mat2(.975,-.222,.222,.975)*vec2(st.x,1.16*st.y)*span/(1.-.23*st.y)
              +vec2(.5+.037*cos(t),.027*sin(t));
        vec3 c=embroidery(p,t);
        sum+=tonemapAgXPunchy(c*1.85*(1.-.45*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
