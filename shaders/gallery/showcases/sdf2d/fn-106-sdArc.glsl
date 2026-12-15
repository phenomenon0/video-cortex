#version 300 es
// float sdArc(vec2 p, vec2 sc, float ra, float rb) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-106-sdArc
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
// Circular arc symmetric about +Y. sc = vec2(sin, cos) of the half-aperture, ra = radius, rb = stroke half-width.
float sdArc(vec2 p, vec2 sc, float ra, float rb) {
    p.x = abs(p.x);
    return ((sc.y * p.x > sc.x * p.y) ? length(p - sc * ra) : abs(length(p) - ra)) - rb;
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
// Pavo • a breeze through the train
// @render time=1.2
const float BEND = .055;
const float DENSITY = 109.;
const int AA = 4;
float bell(float x){return exp(-x*x);}
float ribbon(vec2 p,float a,float r,float w,float blur){
    float d=sdArc(p,vec2(sin(a),cos(a)),r,w);
    return 1.-smoothstep(-blur,blur,d);
}
// Soft, occluded train behind the focal plane
vec3 train(vec2 p,float t){
    vec3 c=vec3(.002,.005,.008);
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 q=p+vec2(1.83-k*1.95,1.09*cos(4.*k))+.04*sin(t+2.*k);
        q=mat2(.8,.6,-.6,.8)*q;
        float f=length(q*vec2(.9,.69));
        float v=sqrt(.5*(length(q)+.001-q.y));
        float l=.31+.52*valueNoise(vec2(13.*v,k))+.18*valueNoise(vec2(38.*v,k));
        vec3 hue=mix(vec3(.14,.074,.012),vec3(.006,.116,.089),smoothstep(.45,.68,f));
        hue=mix(vec3(.003,.035,.073),hue,smoothstep(.18,.43,f));
        c=mix(c,hue*l*l,1.-smoothstep(.7,1.22,f+.18*l));
    }
    return c*(.17+.34*bell(p.y-.3))*(1.-.8*bell(length(p)*1.24));
}
vec3 plume(vec2 pos,float t,float px,vec3 bg){
    vec2 p=mat2(.56,.8285,-.8285,.56)*(pos-vec2(.197,-.041))*1.09;
    // Travelling flex. The rachis and the vane share a rest frame.
    p.x-=BEND*(1.+.55*p.y)*sin(t-1.3*p.y);
    p.y*=1.+.055*sin(t-.8);
    // Pinned drops in material coordinates. A spherical cap focuses the vane
    // under its apex, with a displaced shadow and two reflected sky cards.
    vec2 drop=(p-vec2(-.475,-.246))/.098;
    float size=.098;
    for(int n=0;n<5;n++){
        vec3 bead=vec3(-.336,-.312,.032);
        if(n==1) bead=vec3(-.381,-.357,.015);
        if(n==2) bead=vec3(.424,.253,.044);
        if(n==3) bead=vec3(.402,.327,.012);
        if(n==4) bead=vec3(.16,-.557,.023);
        vec2 b=(p-bead.xy)/bead.z;
        if(dot(b,b)<dot(drop,drop)) {drop=b;size=bead.z;}
    }
    float radius=length(drop);
    float z=sqrt(max(0.,1.-radius*radius));
    vec2 sun=vec2(-.978,-.208);
    float occlusion=bell(1.45*length(drop+.56*sun));
    float contact=bell((radius-.98)*8.);

    p-=size*drop*(.51*z);
    float x=abs(p.x), y=p.y+.48;
    float rr=length(p*vec2(1.,.88));
    float loose=smoothstep(.6,.96,rr);
    p.x+=smoothstep(.06,.47,x)*loose*(.034*sin(2.*t-5.*p.y+3.*p.x)+.035*(valueNoise(p*7.)-.5));
    x=abs(p.x);
    float rho=sqrt(x*x+y*y+.00006);
    float v=sqrt(.5*(rho-y));
    float u=sqrt(.5*(rho+y));
    // Parabolic coordinates follow the fan from the shaft toward the tip.
    float lane=DENSITY*v;
    float s=sign(p.x);
    lane+=(.32+1.8*loose)*(valueNoise(vec2(lane*.099,u*4.+s*19.))-.5);
    lane+=.18*valueNoise(vec2(lane*.38,u*15.));
    vec2 key=vec2(floor(lane),s);
    vec2 rng=hash22(key);
    float h=fract(lane)-.5;
    float footprint=.5*px*DENSITY/sqrt(rho);
    float resolve=1.-smoothstep(.38,1.05,footprint);
    float broken=valueNoise(vec2(11.*v,14.*s));
    float tip=.8+.22*broken+.53*smoothstep(.21,.97,-p.y)+.40*pow(rng.x,5.);
    // Vane narrows toward the crown. The basal fringe continues off frame.
    float top=.56*p.y-.8285*p.x;
    tip*=1.-.27*smoothstep(.52,1.12,top);
    float end=rr/tip;
    float spread=mix(.51,.046,smoothstep(.75,1.04,end));
    float fade=max(.013,footprint*.8/float(AA));
    float cover=(1.-smoothstep(spread-fade,spread+fade,abs(h)))*(1.-smoothstep(.94,1.,end));
    // Barbules on each side of a darker cylindrical rib
    float dist=u*195.+rng.y*5.-abs(h)*1.18;
    float hooks=cos(6.2831853*dist)*exp(-2.*px*px*195.*195./rho);
    float fleck=valueNoise(vec2(u*103.,key.x+s*117.));
    float tilt=.48*sin(t-1.6*p.y)+.09*sin(2.*t+3.*p.x);
    float cant=.95*p.x+.5*p.y+tilt+.124*s*smoothstep(.0,.27,x)+.18*(broken-.5)+.21*(rng.y-.5)+.11*(fleck-.5);
    float flash=bell(2.35*cant);
    float shift=smoothstep(.02,.83,abs(cant));
    vec2 q=p*vec2(1.-.21*p.y,.915);
    q.y+=.038-.066*bell(q.x*9.)*smoothstep(.04,.39,-q.y);
    q+=.023*(rng.x-.5)+.012*(fleck-.5)+.027*(valueNoise(q*8.)-.5);
    float r=length(q);
    vec3 jade=mix(vec3(.076,.21,.017),vec3(.003,.122,.093),shift);
    vec3 gold=mix(vec3(.55,.22,.033),vec3(.22,.042,.008),shift);
    vec3 c=mix(jade, gold,.36*loose);
    c=mix(c,vec3(.013,.028,.012),ribbon(q,2.49,.661,.081,.044));
    c=mix(c,mix(vec3(.002,.41,.23),vec3(.004,.133,.17),shift),ribbon(q,2.46,.669,.048,.027));
    c=mix(c,gold,ribbon(q,2.8,.512,.106,.048));
    c=mix(c,vec3(.15,.039,.009),ribbon(q,2.83,.435,.028,.02));
    c=mix(c,mix(vec3(.005,.39,.51),vec3(.002,.074,.35),shift),1.-smoothstep(.382,.432,r));
    c=mix(c,vec3(.006,.023,.27),1.-smoothstep(.232,.353,r));
    float pupil=ribbon((q-vec2(0,.057))*vec2(.88,1.),2.04,.105,.13,.019);
    c=mix(c,vec3(.0011,.0014,.009),pupil);
    float shine=bell(12.*(cant+.12*sign(h)));
    float light=(.43+.42*bell((cant+1.)*4.)+1.54*flash+.65*bell((cant-.88)*5.))*(.49+1.02*fleck)*(.52+.9*rng.y);
    light*=.68+.49*bell((p.y-.35)*1.7);
    float rib=bell(h*8.);
    float structure=.93+resolve*(.44*hooks+.24*sign(h)-.62*rib-.44*bell((abs(h)-.46)*15.));
    c*=light*max(.055,structure);
    c+=vec3(.34,.51,.55)*(.05+.95*(1.-pupil))*(.22*shine*fleck+.75*bell((h+.06)*27.)*bell(cant*6.)*resolve);
    c+=vec3(.45,.22,.052)*loose*bell((p.y-.45)*2.)*(.18+1.7*rng.y)*bell((h+.05)*13.);
    float width=.001+.027*max(0.,-y);
    float a=p.x/width;
    c*=1.-.84*bell((a-1.)*.65)*smoothstep(.0,.2,-y);
    c=mix(bg,c,cover);
    vec3 bone=vec3(.57,.31,.094)*(.08+.5*bell((a+.33)*1.6)+1.2*bell((a+.45)*6.)+.07*sin(a*19.));
    c=mix(c,bone,(1.-smoothstep(.88,1.08,abs(a)))*smoothstep(.0,.11,-y));
    c*=1.-.87*occlusion;
    c*=1.-.66*contact;
    if(radius<1.){
        vec2 g=drop-.03*vec2(sin(t),cos(t));
        vec2 window=mat2(.85,.527,-.527,.85)*(g-.56*sun);
        float sky=.85*(1.-smoothstep(.066,.159,max(abs(window.x),abs(window.y)*.49)+.51*dot(window,window)))
                  +.045*bell(3.6*length(g-.66*sun))
                  +1.7*bell(18.*length(g-vec2(-.32,-.4)));
        float rim=pow(1.-z,3.);
        float pool=bell((radius-.76)*8.)*smoothstep(.15,.76,-dot(drop,sun));
        c=c*(.51+.41*z+2.9*pool)+vec3(.68,.89,1.)*(6.*sky+.34*rim+.10*pool);
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.), px=2./iResolution.y;
    vec3 bg=train(p,t);
    vec3 c=vec3(0.);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 offset=(vec2(i,j)+.5)/float(AA)-.5;
        c+=plume(p+offset*px,t,px,bg);
    }
    // Integrate tiny glints as linear radiance before the display curve.
    c=tonemapAgXPunchy(c*1.33/float(AA*AA)*exp(-.24*dot(p,p)));
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
