#version 300 es
// mat3 splatCov3D(mat3 basis, vec3 sigma) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-177-splatCov3D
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

// ---- shader-skills library: splat ----
// Build a symmetric 3D covariance matrix aligned to `axis` with longitudinal std-dev `sigmaAlong` and transverse std-dev `sigmaAcross` (both in world units).
mat3 splatCov3D(vec3 axis, float sigmaAlong, float sigmaAcross) {
    float len2 = dot(axis, axis);
    vec3 u = (len2 > 1e-12) ? axis * inversesqrt(len2) : vec3(0.0, 1.0, 0.0);
    float s1 = max(sigmaAlong, 1e-6);
    float s2 = max(sigmaAcross, 1e-6);
    float v1 = s1 * s1;
    float v2 = s2 * s2;
    return v2 * mat3(1.0) + (v1 - v2) * outerProduct(u, u);
}
// Build a symmetric 3D covariance matrix from an orthonormal frame `basis` and per-axis std-devs `sigma`.
mat3 splatCov3D(mat3 basis, vec3 sigma) {
    vec3 s = max(sigma, vec3(1e-6));
    mat3 m = mat3(basis[0] * s.x, basis[1] * s.y, basis[2] * s.z);
    return m * transpose(m);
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
// Reed hunter | @render time=0.04
const float wingLift=.125;
const float featherAngle=.27;
const float tau=6.2831853;
mat3 frame(vec2 axis,float tilt){
    vec3 u=vec3(normalize(axis),0);
    vec3 v=vec3(-u.y,u.x,0)*cos(tilt)+vec3(0,0,sin(tilt));
    return mat3(u,v,cross(u,v));
}
// Solve the unit Mahalanobis surface along +Z. Return local coordinates and world normal.
bool shell(vec2 p,mat3 B,vec3 s,out vec3 q,out vec3 n){
    mat3 Q=inverse(splatCov3D(B,s));
    vec3 o=vec3(p,0);
    float b=dot(Q[2],o), h=b*b-Q[2].z*(dot(o,Q*o)-1.0);
    if(h<=0.0)return false;
    o.z=(sqrt(h)-b)/Q[2].z;
    n=normalize(Q*o);
    q=(o*B)/s;
    return true;
}
float lineD(vec2 p,vec2 a,vec2 b){
    vec2 e=b-a;
    return length(p-a-e*clamp(dot(p-a,e)/dot(e,e),0.0,1.0));
}
const vec3 ink=vec3(.004,.009,.012);
const vec3 cyan=vec3(.006,.285,.42);
const vec3 sun=vec3(1,.79,.49);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec3 garden(vec2 p){
    float a=valueNoise(p*2.4)+.46*valueNoise(p*5.2);
    vec3 c=mix(vec3(.002,.009,.014),vec3(.013,.086,.088),smoothstep(.39,1.34,a));
    c+=vec3(.14,.092,.033)*bell(length(p-vec2(-1.28,.8))*.94);
    for(int j=0;j<42;j++){
        vec3 h=hash32(vec2(j,27));
        float d=length(p-(h.xy-.5)*vec2(4.1,2.45))-(.04+.14*h.z);
        c+=(.003+.043*pow(h.z,6.0))*mix(vec3(.34,.63,.49),sun,h.x)
          *(1.0-smoothstep(-.052,.043,d)+.19*bell(d/.021));
    }
    // Reflected highlights across a distant strip of pond.
    for(int i=0;i<53;i++){
        vec3 h=hash32(vec2(i,134));
        vec2 off=p-vec2(h.x*4.-2.,h.y*.75+.29-h.x*.57);
        float d=length(off)-.009-.064*h.z;
        c+=sun*(.024+.64*pow(h.y,7.))*(1.-smoothstep(-.027,.035,d)+.25*bell(d/.013));
    }
    return c*(1.-.55*smoothstep(1.,2.,length(p)));
}
float stalk(float x){return .259-.68*x-.096*x*x;}
vec3 perch(vec3 c,vec2 p){
    float x=p.x,y=p.y-stalk(x);
    float w=.094+.011*x+.002*valueNoise(p*58.);
    float f=y/w;
    if(abs(f)<1.0){
        float z=sqrt(1.0-f*f);
        vec2 st=vec2(x,atan(f,z)+.023*valueNoise(p*44.));
        float fibers=valueNoise(st*vec2(7,21))+.45*valueNoise(st*vec2(41,48));
        float pits=valueNoise(st*vec2(90,26));
        float l=max(.0,.88*f+.48*z+.22*(fibers-.68));
        c=mix(vec3(.064,.042,.008),vec3(.39,.47,.068),fibers*.74)
          *(.076+1.4*l)*(.55+.7*pits);
        c+=sun*(.22*bell((f-.66)*5.)*fibers+1.8*bell((f-.96)*28.));
        c*=1.0-.91*bell((x-.045)/.191);
        c*=1.0-.41*bell((y+.022)/.043)*bell((abs(x)-.29)/.15);
        c*=1.0-.59*smoothstep(.33,.91,abs(x));
    }
    // Condensation gathers on the upper lip. Compressed inverted stalk inside each drop.
    for(int i=0;i<7;i++){
        float x0=-.85;
        if(i==1)x0=-.98;
        if(i==2)x0=-.58;
        if(i==3)x0=.82;
        if(i==4)x0=.91;
        if(i==5)x0=.967;
        if(i==6)x0=1.36;
        float rad=(i==3||i==0)?.044:.009+.014*hash11(float(i));
        vec2 center=vec2(x0,stalk(x0)+.088+.011*x0);
        vec2 b=(p-center)/rad;
        float rr=dot(b,b);
        if(abs(f)<1.)c*=1.-.7*bell(length(b-vec2(.29,-.62)));
        if(rr<1.){
            float z=sqrt(1.-rr);
            float g=b.y+.53*b.x;
            c=mix(vec3(.007,.024,.016),vec3(.25,.37,.073),smoothstep(-.05,.44,g));
            c+=sun*(.84*bell((g+.6)*6.)+4.*bell(length(b-vec2(-.36,.57))*6.));
            c+=vec3(.42,.65,.69)*pow(1.-z,2.);
        }
    }
    return c;
}
// Distance between nearest two jittered cell sites approximates a vein edge.
float cells(vec2 p){
    vec2 d=vec2(9);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 r=g+.23+.54*hash22(floor(p)+g)-fract(p);
        float f=dot(r,r);
        d=vec2(min(f,d.x),min(d.y,max(f,d.x)));
    }
    return sqrt(d.y)-sqrt(d.x);
}
vec3 wing(vec3 c,vec2 p,float k,float side,float t){
    float beat=sin(t-.58*k+.12*side);
    float a=.187-.485*k+.029*beat;
    vec3 u=normalize(vec3(1,a,.16+wingLift*beat));
    vec3 v=normalize(vec3(-a,1,0));
    float pitch=.27+featherAngle*sin(t+.65-.63*k+.09*side);
    v=v*cos(pitch)+cross(u,v)*sin(pitch);
    mat3 B=mat3(u,v,cross(u,v));
    vec2 d=p-vec2(.061,.344-.096*k);
    float x=dot(d,u.xy)/dot(u.xy,u.xy)/1.53;
    float bow=x*(1.-x)*(.15-.32*k);
    d.y-=bow;
    d.y-=a*d.x;
    d.y/=(.51+.64*smoothstep(.0,.47,x)+k*.43*bell((x-.25)*6.));
    d.y+=a*d.x;
    vec3 q,n;
    if(shell(d-u.xy*.765,B,vec3(.765,.129+.025*k,.009),q,n)){
        float y=q.y;
        float edge=q.z*q.z;
        float s=y/sqrt(max(.006,1.0-q.x*q.x));
        vec2 uv=vec2(x,y);
        float ripple=valueNoise(uv*vec2(19.,4.)+side*3.);
        float rib=s+.23*sin(4.*x+.6*s)+.033*ripple;
        float vein=cells(vec2(39.*x+.9*y,5.3*rib)+vec2(k,side)*15.);
        float resolve=smoothstep(.03,.24,x)*smoothstep(230.,490.,iResolution.y);
        float fine=mix(.18,1.-smoothstep(.014,.17,vein),.58+.42*resolve);
        float spar=abs(sin(13.*rib+.75*sin(x*8.+rib*4.)));
        float thick=mix(.17,1.-smoothstep(.05,.34,spar),.38+.62*resolve);
        float rim=1.-smoothstep(.0,.092,edge);
        float stigma=smoothstep(.62,.72,s)*smoothstep(.77,.79,x)*(1.-smoothstep(.872,.89,x));
        float rods=max(max(thick,rim),stigma);
        float flash=bell((pitch-.29+.15*y+.09*sin(6.*x)+.055*ripple)*7.);
        vec3 spectrum=.55+.45*cos(9.*x+2.*rib+7.*pitch+1.33*ripple+vec3(0,2,4));
        vec3 film=(.021+.22*flash)*(.19+.65*spectrum)*(.37+.63*ripple);
        film+=sun*.27*pow(1.-abs(n.z),2.);
        float gleam=bell((pitch-.38+.19*y+.13*sin(x*6.)+.031*ripple)*18.);
        film+=sun*gleam*(.15+.53*ripple);
        c=c*vec3(.87,.77,.64)+film;
        c=mix(c,vec3(.023,.012,.006)+sun*.029*flash,max(rods,.77*fine));
        c+=sun*(.8*bell((edge-.04)*52.)+.23*bell((spar-.29)*9.))*(.24+flash+2.9*gleam)*ripple;
        c+=sun*bell((edge-.022)*53.)*smoothstep(.1,.85,y)*(.25+1.8*flash);
        c+=vec3(.41,.114,.005)*bell(x*5.)*(1.-rods);
    }
    return c;
}
vec3 enamel(vec3 base,vec3 n,vec2 p){
    vec3 m=normalize(n+(.047*hash32(p*314.)-.0235));
    float light=max(0.,dot(m,normalize(vec3(-.63,.79,.43))));
    float sheen=max(0.,dot(m,normalize(vec3(-.42,.34,1))));
    float rim=pow(1.-clamp(n.z,0.,1.),3.);
    return base*(.18+1.87*light)*(.68+.56*valueNoise(177.*p))+
           sun*(2.6*pow(sheen,112.)+.15*pow(sheen,13.))+
           rim*(sun*light*1.75+vec3(.05,.14,.23))+
           vec3(.041,.129,.21)*bell((m.x-.77)*9.);
}
vec3 insect(vec3 c,vec2 p,float t){
    float side=p.x<0.?-1.:1.;
    vec2 r=p;
    p.x=abs(p.x);
    vec3 q,n;
    for(int j=0;j<3;j++){
        float k=float(j);
        vec2 a=vec2(.056,.353-.088*k);
        vec2 b=vec2(.204+.056*k,.45-.183*k-.098*side);
        float foot=.138+.042*k;
        vec2 e=vec2(foot,stalk(foot*side)+.06-.055*k);
        float d=min(lineD(p,a,b)-.012,lineD(p,b,e)-.007);
        d=min(d,lineD(p,e,e+vec2(-.029,-.013))-.005);
        c*=1.-.69*bell(length(p-e)/.021);
        if(d<0.)c=ink+.14*sun*bell((d+.004)*490.);
    }
    c=wing(c,p,1.,side,t);
    c=wing(c,p,0.,side,t);
    for(int j=0;j<2;j++){
        float dx=(float(j)-.5)*.031;
        float x=.041*sq(.992/.92)*sin(t-1.35*.992);
        if(shell(r-vec2(x+dx,-.887),frame(vec2(1.,-dx*10.),0.),vec3(.009,.036,.006),q,n))
            c=enamel(ink,n,r);
    }
    for(int i=0;i<9;i++){
        float k=float(i), y=.105-k*.115;
        float w=.036+.023*bell(k*.53)+.009*bell(k-7.)-.006*bell(k-8.);
        vec2 off=vec2(r.x,r.y-y);
        off.x-=.041*sq((.105-r.y)/.92)*sin(t-1.35*(.105-r.y));
        if((abs(off.y)<.059 || (i==8 && off.y<0.)) && shell(off,mat3(1),vec3(w,i==8?.095:.129,.029),q,n)){
            float f=off.y/.059;
            float band=smoothstep(-.69,-.58,f+.31*abs(q.x))*(1.-smoothstep(.71,.81,f));
            band*=smoothstep(.07,.15,abs(q.x)+.085-.16*f);
            if(i==5||i==6||i==8)band*=.09;
            c=enamel(mix(ink,cyan,band),n,r)*(.27+.73*bell(.82*f));
            c+=.085*sun*bell((f-.79)*14.);
        }
    }
    if(shell(r-vec2(0,.294),mat3(1),vec3(.134,.188,.111),q,n)){
        float f=abs(q.x)-.19*q.y+.042*valueNoise(r*80.);
        float stripe=smoothstep(.22,.27,f)*(1.-smoothstep(.54,.6,f))+smoothstep(.76,.8,f);
        c=enamel(mix(ink,cyan,stripe),n,r)*(.31+.69*smoothstep(.11,.23,length(r-vec2(0,.516))));
    }
    // Paired wing sockets and the small central head plates.
    for(int i=0;i<2;i++){
        if(shell(p-vec2(.116,.245+float(i)*.092),frame(vec2(1.,.32),.23),vec3(.027,.018,.012),q,n)){
            n.x*=side;
            c=enamel(mix(ink,vec3(.28,.115,.01),smoothstep(.4,.85,q.x)),n,r);
        }
    }
    if(shell(p-vec2(0,.502),mat3(1),vec3(.148,.118,.085),q,n))c=enamel(ink,n,r);
    if(shell(r-vec2(0,.534),mat3(1),vec3(.039,.044,.025),q,n))c=enamel(cyan,n,r);
    if(shell(p-vec2(.093,.516),frame(vec2(1,-.32),.18),vec3(.091,.112,.081),q,n)){
        n.x*=side;
        vec2 tile=q.xy*8.;
        tile.x+=.5*mod(floor(tile.y),2.);
        float facet=1.-length(fract(tile)-.5)*1.74;
        vec3 base=mix(vec3(.011,.063,.076),vec3(.064,.46,.29),smoothstep(-.63,.82,q.y));
        base*=.39+.61*smoothstep(.02,.28,facet);
        base*=1.-.86*bell(length(n.xy-vec2(.11,-.14))*3.2);
        c=enamel(base,n,r);
        c+=sun*(1.6*bell(length(n.xy-vec2(-.26,.46))*19.)+.4*bell((n.y-.59)*17.)*bell((n.x+.43)*3.));
    }
    return c;
}
vec3 scene(vec2 p,float t){
    vec3 c=garden(p);
    p.y+=.012;
    p=mat2(.993,-.118,.118,.993)*p;
    return insect(perch(c,p),p,t);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 shift=fract(vec2(.25,.5)*float(i)+vec2(.125,.375-.25*floor(float(i)/2.)))-.5;
        vec2 p=(2.*(fragCoord+shift)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgXPunchy(scene(p,tau*mod(iTime,3.)/3.)*1.26);
    }
    fragColor=vec4(linearToSrgb(.25*sum)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
