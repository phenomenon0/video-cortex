#version 300 es
// float sdRoundedBox(vec2 p, vec2 b, vec4 r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-103-sdRoundedBox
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

// ---- shader-skills library: sdf2d ----
// Rectangle with half-extents b and per-corner radii r = (top-right, bottom-right, top-left, bottom-left).
float sdRoundedBox(vec2 p, vec2 b, vec4 r) {
    r.xy = (p.x > 0.0) ? r.xy : r.zw;
    r.x = (p.y > 0.0) ? r.x : r.y;
    vec2 q = abs(p) - b + r.x;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r.x;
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
// Pelagic | Survey vessel, lower observation deck
// @render time=1.2
const vec4 corners=vec4(.49,.14,.19,.46); // TR BR TL BL
const vec2 sizePort=vec2(1.23,.63);
const float stroke=.115;
const float tauPort=6.283185307;
float port(vec2 p){return sdRoundedBox(p,sizePort,corners);}
float gauss(float x){return exp(-x*x);}
float veil(float x,float w){return 1.-smoothstep(-w,w,x);}
float sqrPort(float x){return x*x;}

// Local y is aligned to the animal's swimming direction.
// The contraction travels from the mantle to the distal filaments.
vec3 medusa(vec2 p,float t,float aa){
    float beat=sin(t);
    float w=.394*(1.+stroke*beat);
    float height=.285*(1.-.142*beat);
    float h=max(0.,-p.y);
    vec3 amber=vec3(1.,.245,.049), ivory=vec3(1.,.62,.39);
    vec3 c=vec3(0.);
    float drift=.073*(sin(8.*h-t)+sin(t)*exp(-9.*h));
    float skirt=1.-.38*sin(4.3*h);
    float swell=.394*(1.+stroke*sin(t-5.*h));
    for(int i=0;i<31;i++){
        float k=float(i);
        vec2 r=hash22(vec2(k,12.));
        float root=(k+r.x)/15.6-1.;
        float x=root*swell*.88*skirt+drift+.05*sin(h*(8.+r.y*5.)-t+k)*smoothstep(0.,.18,h);
        float a=veil(h-.32-.345*r.x,.058)*smoothstep(-.07,.023,-p.y);
        float width=mix(.0009,.003,r.y)*(1.-h);
        float dx=p.x-x;
        c+=mix(amber,ivory,r.y*.43)*a*(width/(width+aa)*gauss(dx/(width+aa))+.055*gauss(dx/.012));
    }
    // Folded oral arms, each ribbon has two bright edges and a thin membrane.
    for(int i=0;i<5;i++){
        float k=float(i);
        float f=9.*h-t+k*2.4;
        float len=.31+.28*hash12(vec2(k,3.));
        float taper=veil(h-len,.055)*smoothstep(-.13,.02,-p.y);
        float x=p.x-(k-2.)*.043*skirt-drift-.037*sin(f);
        float fold=sin(74.*h+2.*sin(f*3.)+k*3.-t);
        float dx=abs(x+.009*fold)-(.02+.009*cos(f*2.)+.006*fold)*taper;
        c+=taper*(amber*(.21+.15*fold)*veil(dx,.005+aa)+ivory*.34*gauss(dx/(.0025+aa)));
    }
    vec2 q=p/vec2(w,height);
    float rim=sqrt(max(0.,1.-q.x*q.x));
    float phi=asin(clamp(q.x,-1.,1.));
    float ruffle=.036*cos(28.*phi+.7*sin(t))+.014*sin(53.*phi);
    float back=q.y-.19*rim-ruffle;
    float edge=q.y+.22*rim-ruffle;
    float mask=veil(abs(q.x)-1.,aa/w);
    c+=mask*(.6*ivory*gauss(back/.041)+amber*.3*gauss(q.y/.24));
    // Foreshortened radial canals and grain embedded in the dome
    float d=length(q)-1.;
    float inside=veil(d,aa*3.8)*smoothstep(-.026,.026,edge);
    float u=asin(clamp(q.x/sqrt(max(.0001,1.-sqrPort(max(0.,q.y)))),-1.,1.));
    float ribs=cos(28.*u+1.4*q.y+.55*sin(u*9.+t));
    float tissue=valueNoise(q*30.)+.4*valueNoise(q*83.);
    float vein=gauss((1.-ribs)/.14)*(1.-smoothstep(.7,1.,q.y));
    vec3 dome=amber*(.17+.4*tissue+.34*vein+1.3*gauss(d/.16)+1.5*gauss(edge/.11));
    dome+=ivory*(.67*gauss((d+.058)/.023)+.69*gauss((edge-.05)/.022)+.18*gauss((d+.29)/.036));
    dome+=vec3(1.2,.34,.23)*gauss((length(q*vec2(1.3,1.65)-vec2(0.,.2))-.54)/.14)*(.65+.35*sin(16.*q.x));
    c=c*(1.-.52*inside)+inside*dome;
    c+=ivory*(1.6*gauss(d/.026)*smoothstep(0.,.06,edge)+mask*1.3*gauss(edge/.029));
    return c+vec3(.31,.046,.009)*exp(-dot(p,p)*7.);
}
vec3 sea(vec2 p,float t,float aa){
    float v=p.x-.62*p.y+.024*sin(t+p.y*2.);
    v+=.023*valueNoise(p*3.+vec2(.13*cos(t),.12*sin(t)));
    float ray=.67*valueNoise(vec2(6.*v,2.))+.23*valueNoise(vec2(22.*v,3.))+.10*valueNoise(vec2(63.*v,1.));
    vec3 c=vec3(.006,.27,.39)*exp(2.8*p.y-.9)*(.31+ray*ray*1.6)*exp(-sqrPort(p.x-.49)*.85);
    c+=vec3(.001,.015,.031);
    c+=.12*medusa((p-vec2(-.91,-.145-.021*sin(t+3.32)))*3.,t+3.,aa*3.+.016);
    c+=.31*medusa(mat2(.96,.28,-.28,.96)*(p-vec2(.77,.08-.034*sin(t+2.32)))*2.,t+2.,aa*2.+.007);
    vec2 animal=p-vec2(-.24+.029*sin(t+.32),.17-.043*sin(t+.32));
    c+=medusa(mat2(.91,-.415,.415,.91)*animal,t,aa);
    for(int i=0;i<4;i++){
        float k=float(i);
        vec2 v2=p*(5.+k*5.3)+vec2(.19*sin(t+k+p.y),.24*cos(t+p.x+k));
        vec2 id=floor(v2)+k*13.;
        vec2 r=hash22(id);
        vec2 a=fract(v2)-.2-.6*hash22(id+36.);
        float rad=.014+.043*r.y;
        c+=vec3(.26,.59,.65)*gauss(length(a)/rad)*pow(r.x,5.);
    }
    return c;
}

// Stations on the straight runs and one at each 45 degree corner.
vec2 stud(vec2 p){
    vec2 q=abs(p);
    float r=p.x>0.?(p.y>0.?corners.x:corners.y):(p.y>0.?corners.z:corners.w);
    vec2 a=q-(sizePort-r+(r+.119)*.70710678);
    vec2 b=p-vec2(clamp(floor((p.x+.12*sign(p.y))/.43+.5),-2.,2.)*.43-.12*sign(p.y),sign(p.y)*.749);
    vec2 e=p-vec2(sign(p.x)*1.349,clamp(floor((p.y+.132*sign(p.x))/.36+.5),-1.,1.)*.36-.132*sign(p.x));
    if(dot(a,a)<dot(b,b))b=a*sign(p);
    return dot(e,e)<dot(b,b)?e:b;
}
vec3 metal(vec2 p,vec3 n,float rough){
    vec3 R=reflect(normalize(vec3(.25,-.12,-1.)),n);
    vec2 a=R.xy+p*vec2(.65,.45);
    float key=gauss((a.x+.39+.35*a.y)/(.112+rough));
    float strip=gauss((a.x-.17+.35*a.y)/(.035+rough));
    float glint=gauss((a.y-.69)/(.052+rough));
    vec3 light=vec3(.065)+vec3(1.,.78,.53)*(.32+.30*sin(a.x*7.+a.y*2.5));
    light+=vec3(.68,.87,1.)*(3.3*key+1.6*strip+4.*glint);
    light+=vec3(1.,.55,.21)*3.1*gauss((a.x-1.04)/.21);
    return light*(.51+.49*n.z+.33*n.y);
}
vec3 imagePort(vec2 p,float t,float aa){
    float d=port(p);
    vec2 n=normalize(vec2(port(p+vec2(.001,0))-port(p-vec2(.001,0)),port(p+vec2(0,.001))-port(p-vec2(0,.001)))+vec2(1e-7));
    float v=dot(n,vec2(-.55,.83));
    float stain=.49*valueNoise(p*9.)+.29*valueNoise(p*41.)+.22*valueNoise(p*152.);
    vec3 grain=valueNoiseD(p*221.);
    vec3 c=vec3(.032,.074,.082)*(.54+.74*stain+.12*grain.y)*exp(.83*p.y);
    // Raised seam and compressed rubber packing at the edges of the hull plate.
    float seam=abs(p.x+.04)-1.615;
    c*=1.-.88*gauss(seam/.012)+.55*gauss((seam-.016)/.005);
    c*=.5+1.05*gauss((p.x+.58*p.y+1.03)/.53)+.5*gauss((p.x+.58*p.y-1.36)/.34);
    float shadow=port(p+vec2(-.056,.082));
    c*=.13+.87*smoothstep(.133,.34,shadow);
    c*=.22+.78*smoothstep(.207,.266,d);
    float wall=port(p+vec2(-.029,.022));
    vec3 gold=vec3(.74,.341,.088);
    c=mix(c,gold*(.08+.12*v+.035*grain.x),veil(wall-.209,aa));
    if(d<.215){
        float lathe=valueNoise(vec2(d*355.,dot(p,vec2(5.,7.))));
        float bevel=clamp((d-.185)/.025,0.,.99)-clamp((.055-d)/.02,0.,.99);
        float line=gauss((d-.175)/.005);
        bevel+=line*(.175-d)*150.;
        vec3 N=normalize(vec3(n*bevel,sqrt(max(.01,1.-bevel*bevel)))+vec3(grain.yz*.039+n*(lathe-.5)*.21,0.));
        float rust=smoothstep(.665,.855,stain+.103*grain.x+.12*line+.062*gauss((d-.049)/.033));
        vec3 alloy=mix(gold,vec3(.026,.135,.103),rust);
        vec3 b=alloy*metal(p,N,.038+.16*stain)*(.64+.55*lathe+.19*grain.x);
        b*=1.-.85*line;
        b*=.48+.52*smoothstep(.032,.081,d);
        vec2 a=stud(p);
        float l=length(a);
        b*=.18+.82*smoothstep(.044,.072,length(a+vec2(-.009,.014)));
        vec2 dir=a/max(l,.0001);
        float z=clamp((l-.045)*165.,0.,1.);
        vec3 washer=metal(p,normalize(vec3(dir*z,1.-.87*z)),.09)*gold*.61;
        b=mix(b,washer,veil(l-.051,aa));
        vec2 id=floor((p-a)*32.);
        float angle=hash12(id)*6.;
        vec2 f=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*a;
        float slot=sdRoundedBox(f,vec2(.032,.005),vec4(.003));
        vec3 head=metal(p,normalize(vec3(a*18.+grain.yz*.025,1.-l*17.)),.08)*vec3(.58,.46,.32);
        head*=.08+.92*smoothstep(-.003,.002,slot);
        b=mix(b,head,veil(l-.039,aa));
        c=mix(c,b,veil(d-.21,aa));
        vec3 gasket=vec3(.013,.021,.022)*(.56+grain.x+1.5*gauss((d-.023)/.004)*(1.-v));
        c=mix(c,gasket,veil(d-.035,aa));
    }
    if(d<aa){
        float deep=port(p-vec2(.043,-.029));
        vec3 lining=gold*(.09-.072*v+.027*grain.x)*(.35+.65*gauss((d+.01)/.015));
        vec2 glass=p+n*.016*exp(19.*d);
        vec3 water=sea(glass,t,aa);
        water*=.32+.68*smoothstep(0.,.122,-deep);
        // A dim cabin strip in the thick pane, with a weaker second interface.
        float ghost=glass.x+.44*glass.y+.98;
        water+=vec3(.012,.019,.028)*(gauss(ghost/.031)+.37*gauss((ghost+.053)/.019));
        float reflection=gauss((glass.x+.44*glass.y+.86)/.19);
        water+=vec3(.045,.063,.078)*reflection*(.7+.6*p.y);
        c=mix(c,mix(lining,water,veil(deep,aa)),veil(d,aa));
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 p=uv+(vec2(i%2,i/2)-.5)/iResolution.y;
        p=mat2(.999,.045,-.045,.999)*p*1.038;
        p=(p-vec2(.103,-.039))/(1.-.065*p.x);
        vec3 c=imagePort(p,tauPort*mod(iTime,3.)/3.,.72/iResolution.y);
        col+=tonemapAgXPunchy(c*1.24*exp(-.19*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col*.25)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
