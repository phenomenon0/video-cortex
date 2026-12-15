#version 300 es
// float foliagePackVelocity(vec2 vel, float maxSpeed) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-223-foliagePackVelocity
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

// ---- shader-skills library: foliage ----
// Pack 2D velocity in [-maxSpeed, maxSpeed] into a float32-exact integer (0.0 encodes zero velocity). Uses 2x11-bit quantization so cleared vec4(0.0) texels decode directly to (0.0, 0.0).
float foliagePackVelocity(vec2 vel, float maxSpeed) {
    float s = max(maxSpeed, 1e-4);
    vec2 n = clamp(vel / s, -1.0, 1.0) * 0.5 + 0.5;
    ivec2 q = ivec2(clamp(floor(n * 2046.0 + 0.5), 0.0, 2046.0));
    return float((q.x - 1023) * 2048 + (q.y - 1023));
}
// Unpack a 2D velocity encoded by foliagePackVelocity.
vec2 foliageUnpackVelocity(float packed, float maxSpeed) {
    float s = max(maxSpeed, 1e-4);
    float shifted = clamp(floor(packed + 0.5) + 2096127.0, 0.0, 4192254.0);
    float qx = floor(shifted / 2048.0);
    float qy = shifted - qx * 2048.0;
    vec2 n = vec2(qx, qy) / 2046.0;
    return (n * 2.0 - 1.0) * s;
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
// Refuge | juvenile saddleback in a bubble-tip colony
// @render time=1.1
const float speedLimit=1.2;
const float wakeTime=.31;
const float magnification=1.204;
float phase,px;
vec2 fishPos,swim;
float sqr1(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float cover(float d,float a){return 1.-smoothstep(-a,a,d);}
vec2 turn(vec2 p,float a){return mat2(cos(a),-sin(a),sin(a),cos(a))*p;}

// Each filament gets one virtual contact texel at its resting tip.
vec4 touch(vec2 tip){
    vec2 q=(tip-fishPos)/vec2(1.05,.51);
    float w=1.-smoothstep(.76,1.46,length(q));
    return vec4(w*vec2(.09*q.x,-.095),w,foliagePackVelocity(w*swim,speedLimit));
}
// Glancing sun, small surface waves focused on the reef
float sun(vec2 p){
    vec2 uv=p*vec2(2.7,4.3);
    float u=valueNoise(uv+.36*vec2(sin(phase),cos(phase)));
    return .57+.56*u+.8*bell((u-.63)*12.);
}
vec3 colony(vec3 c,vec2 p,float layer,float stepX,float level,float spread,float blur){
    float col=floor(p.x/stepX);
    for(int j=-4;j<=4;j++){
        vec2 id=vec2(col+float(j),layer);
        vec2 h=hash22(id+32.71);
        float f=hash12(id+7.3);
        float r=stepX*(.22+.25*f);
        vec2 tip=vec2((id.x+.15+.7*h.x)*stepX,level+spread*(h.y-.5));
        tip.y+=.055*sin(phase+4.*f)+.39*smoothstep(.68,1.85,abs(tip.x));
        tip.x+=.118*sin(phase+tip.x*2.+h.y);
        vec4 contact=touch(tip);
        vec2 drag=foliageUnpackVelocity(contact.a,speedLimit);
        if(layer>=0.)tip+=contact.xy+wakeTime*drag;
        float y=p.y-tip.y;
        if(y>r+blur)continue;
        float rate=3.1+f*3.5;
        float arg=h.y*7.+phase;
        // Ease the centerline into a vertical tangent under the rounded cap.
        float u=min(0.,y);
        float ease=exp(14.*u);
        float stem=u+(1.-ease)/14.;
        float bend=.12*(sin(rate*stem+arg)-sin(arg))-.22*tip.x*stem;
        float x=p.x-tip.x-bend;
        float root=1.-smoothstep(.18,.93,-y);
        if(layer>=0.)x+=(1.-root)*(contact.x+wakeTime*drag.x);
        float width=r*(.52+.48*bell((y+.015)/(.11+.12*h.x))+.09*sin(y*11.+f));
        vec2 v=vec2(x,max(0.,y))/width;
        float d=(length(v)-1.)*width;
        if(d>blur)continue;
        v/=max(1.,length(v));
        float z=sqrt(max(0.,1.-dot(v,v)));
        float slope=(.12*rate*cos(stem*rate+arg)-.22*tip.x)*(1.-ease);
        float ny=v.y-slope*v.x*smoothstep(.0,.09,-y)+.34*bell((y+.167)*12.);
        float light=clamp(.21-.47*v.x+.77*ny+.24*z,0.,1.);
        float cap=smoothstep(-1.35,.55,y/r);
        vec2 st=vec2(x,y)+h;
        float spots=valueNoise(st*83.);
        float focus=1.-smoothstep(.005,.04,blur);
        float grain=(spots-.5)*focus;
        vec3 pigment=mix(vec3(.015,.14,.109),vec3(.35,.67,.33),smoothstep(-.42,.02,y));
        pigment=mix(pigment,vec3(1.14,.115,.19),cap);
        vec3 tissue=pigment*(.16+light*light*1.46+.14*grain);
        tissue+=mix(vec3(.15,.68,.41),vec3(1.55,.37,.18),cap)*pow(1.-z,2.)*(.19+light);
        tissue+=vec3(.65,.95,.76)*smoothstep(.64,.98,spots)*focus*(.041+.23*cap);
        tissue+=vec3(.7,.91,1.)*bell((v.x+.47+.13*grain)*8.)*(.055+.83*bell((ny-.56)*6.));
        float shade=exp(2.85*min(y,0.))*(.24+.89*h.y)*mix(.8,sun(p),focus);
        shade*=1.-.86*exp(-dot((tip-fishPos-vec2(.21,-.32))/vec2(1.,.5),(tip-fishPos-vec2(.21,-.32))/vec2(1.,.5)));
        float canopy=1.-.57*smoothstep(.01,.35,-y);
        if(layer>=0.)canopy*=1.-.24*contact.z;
        tissue=tissue*shade*canopy+vec3(.001,.008,.008);
        tissue=mix(tissue,pigment*.31*shade+.018,.72*(1.-focus));
        if(layer<0.)tissue=mix(tissue*.38,vec3(.002,.028,.035),.48);
        c=mix(c,tissue,cover(d,blur));
    }
    return c;
}
// Ribbed membranes radiate from the joint and thin at the scalloped margin.
vec3 fan(vec3 c,vec2 p,float size,float angle,float arc,float seed){
    vec2 q=turn(p,angle)/size;
    float a=atan(q.y,q.x+.00001)/arc;
    float rib=cos(32.*a+seed+1.68*sin(4.*a+seed)+1.6*q.x);
    float l=length(q);
    if(l>1.1)return c;
    float edge=1.-.29*a*a-.009*rib+.034*sin(6.*a+seed);
    float d=max(l-edge,(abs(a)-1.21+.59*sqr1(l)-.09*sin(8.*l))*l*arc);
    float u=l/max(.01,edge);
    float ray=.5+.5*rib;
    vec3 m=mix(vec3(1.,.191,.006),vec3(.007,.009,.017),smoothstep(.64,.72,u+.012*ray+.018*sin(a*6.)));
    m+=vec3(.26,.43,.51)*smoothstep(.954,1.,u);
    m*=.44+.29*ray+.36*valueNoise(p*107.);
    m+=vec3(.14,.19,.25)*pow(ray,7.)*min(1.,u)*.39;
    return mix(c,m,cover(d,px/size)*smoothstep(.02,.31,l)*(.79+.2*ray));
}
vec3 fish(vec3 c,vec2 p){
    p=turn(p,-.105+.086*sin(phase+.4));
    p.y-=.051*sin(phase*4.-4.*p.x)*smoothstep(.18,.96,p.x);
    p.x+=.076*sin(phase*4.-3.)*smoothstep(.5,1.,p.x);
    float x=p.x,y=p.y;
    c=fan(c,p-vec2(.53,0.),.47,.035,.57,1.);
    c=fan(c,p-vec2(.054,-.133),.396,-.46,.54,3.);
    c=fan(c,p-vec2(-.36,-.24),.33,-.49,.34,5.);
    // Spiny dorsal, with a notch before the soft rays
    float spine=.5+.5*cos(141.*(x-.46*y)+2.*sin(x*6.));
    float crest=.439-.47*sqr1(x+.13)-.069*bell((x-.11)*15.)+.038*bell((x-.26)*9.);
    crest-=.15*smoothstep(.32,.52,x)+.21*smoothstep(.29,.52,-x)+.007*spine;
    float dd=max(max(x-.48,-x-.49),max(y-crest,.106-y));
    vec3 dorsal=mix(vec3(.025,.015,.012),vec3(.96,.148,.004),smoothstep(.047,.074,crest-y));
    dorsal+=vec3(.26,.46,.51)*bell((crest-y)*89.);
    c=mix(c,dorsal*(.43+.28*spine+.23*valueNoise(p*108.)),cover(dd,px));
    // Cambered body and tapered caudal peduncle
    float anterior=clamp((-x-.248)/.607,0.,1.);
    float w=.364*(1.-.746*smoothstep(-.24,.624,x))*sqrt(max(.0,1.-pow(anterior,1.68)));
    float center=.016-.094*anterior*anterior-.016*smoothstep(.13,.66,x);
    w-=.034*bell((x+.814)*22.);
    w+=.012*bell((x+.846)*97.);
    w=max(0.,w);
    float d=max(abs(y-center)-w,max(x-.718,-x-.855));
    float ny=clamp((y-center)/max(.001,w),-1.,1.);
    float z=sqrt(max(0.,1.-ny*ny))*sqrt(max(.0,1.-anterior*anterior));
    float fleck=valueNoise(p*154.);
    float jitter=.014*(valueNoise(p*43.)-.5)+.009*(fleck-.5);
    float gill=x+.479-.26*y+.89*y*y;
    float stripe=min(abs(gill-.076)-.075,abs(x-.141+.25*y-.73*y*y)-.13+.175*smoothstep(.0,.34,-y));
    stripe+=jitter;
    vec3 dye=mix(vec3(1.57,.244,.004),vec3(.016,.009,.008),smoothstep(-.068,.003,gill+jitter));
    dye=mix(dye,vec3(.66,.91,1.12),smoothstep(-.007,.006,-stripe));
    dye=mix(dye,vec3(.85,.136,.005),smoothstep(.51,.63,x+jitter));
    dye*=.12+.44*z+.87*max(0.,ny);
    dye*=1.-.46*bell((gill+.042)*103.)*smoothstep(.31,.1+ .32,.55-abs(y));
    dye+=vec3(.31,.061,.004)*bell((gill+.062)*109.);
    // Stagger scale courses along the flank and compress them at grazing angles.
    vec2 st=vec2(x-.17*y*y+.015*sin(11.*y),asin(.96*ny)*.31)*vec2(44.,57.);
    st.x+=.5*mod(floor(st.y),2.);
    vec2 tile=fract(st)-.5;
    float glint=hash12(floor(st));
    float ridge=bell((tile.x+.91*tile.y*tile.y+.11*glint-.26)*7.);
    float scales=.78*smoothstep(-.64,-.42,x)*smoothstep(.16,.59,z);
    dye*=.83+.24*fleck+.22*scales*(glint-ridge);
    dye+=vec3(.14,.245,.317)*scales*(.06+.69*ridge*glint)*bell((ny-.56)*4.);
    dye+=vec3(.26,.62,.85)*pow(1.-z,3.)*smoothstep(-.25,.92,ny);
    dye+=vec3(.08,.19,.17)*pow(1.-z,4.)*max(-ny,0.);
    dye*=.64+.72*sun(p+fishPos);
    float mouth=y+.084+.093*(x+.85)-1.96*sqr1(x+.807);
    float lips=1.-smoothstep(-.762,-.725,x);
    dye+=vec3(.45,.18,.04)*bell((mouth+.017)*126.)*lips;
    dye*=1.-.94*cover(abs(mouth)-.0045,px)*lips;
    dye*=1.-.88*bell(length((p-vec2(-.77,-.021))*vec2(125.,185.)));
    vec2 e=(p-vec2(-.641,.046))/.083;
    float l=length(e);
    dye*=1.-.67*bell((l-1.04)*4.);
    dye+=vec3(.69,.36,.07)*bell((l-1.2)*11.)*max(0.,-e.y);
    float caudalBlend=1.-smoothstep(.591,.717,x);
    c=mix(c,dye,cover(d,px)*caudalBlend);
    float iris=atan(e.y,e.x+.00001);
    vec3 eye=vec3(.002,.003,.005)+vec3(1.28,.44,.031)*bell((l-.766)*8.)*(.47-.37*e.y+.11*sin(63.*iris+3.*sin(7.*iris))+.32*fleck);
    eye+=vec3(.19,.36,.49)*bell((l-.84)*9.)*max(0.,e.y);
    eye+=vec3(.083,.16,.21)*bell((e.y-.39+.18*e.x)*4.)*bell(e.x*1.8);
    eye+=vec3(3.,4.,5.)*bell(length(e+vec2(.32,-.41))*11.)+vec3(1.2)*bell(length(e+vec2(.12,-.48))*18.);
    c=mix(c,eye,cover(l-1.,px/.083));
    float tilt=-.20+.27*sin(phase*3.);
    vec2 arm=p-vec2(-.362,-.068);
    c*=1.-.73*bell(length((turn(arm,tilt)-vec2(.205,-.05))/vec2(.198,.13)));
    return fan(c,arm,.379+.043*cos(phase*3.),tilt,.546,2.);
}
vec3 reef(vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    phase=6.2831853*fract(iTime/3.);
    px=1.35/iResolution.y;
    fishPos=vec2(-.09+.245*cos(phase),.056+.132*sin(phase*2.));
    swim=2.094395*vec2(-.245*sin(phase),.264*cos(phase*2.));
    float beam=p.x+.62*p.y+.06*sin(phase);
    vec3 c=vec3(.001,.054,.074)*exp(1.61*p.y-.54*p.x)*(.31+.62*valueNoise(p*2.)+.31*valueNoise(vec2(beam*6.,1.)));
    c=colony(c,p,-2.,.41,.23,1.26,.154);
    c=colony(c,p,-1.,.278,-.12,1.09,.061);
    for(int i=0;i<3;i++){
        vec2 uv=p*(5.+4.*float(i))+.37*vec2(cos(phase),sin(phase))+float(i)*3.;
        vec2 h=hash22(floor(uv));
        c+=vec3(.41,.81,.96)*bell(length(fract(uv)-.17-.66*h)*mix(12.,39.,h.y))*pow(h.x,11.)*.42;
    }
    c=colony(c,p,0.,.218,-.11,.98,.009);
    c=fish(c,(p-fishPos)/magnification);
    c=colony(c,p,1.,.252,-.314,.76,px);
    c=colony(c,p,2.,.42,-.92,.56,.075);
    c*=1.46*exp(-.34*dot(p,p));
    return tonemapAgX(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        c+=.25*reef(fragCoord+offset);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
