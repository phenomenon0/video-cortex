#version 300 es
// vec3 linearSrgbToOklab(vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-233-linearSrgbToOklab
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

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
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
// Argus — a breeze across a train feather
// @render time=0.35
const float HUE_SWING = .54; // radians
const float EXPOSURE = 1.65;
const float TAU_F = 6.283185307;
vec3 dye(vec3 rgb){return linearSrgbToOklab(srgbToLinear(rgb));}
vec3 plumage(float d,float shift){
    vec3 lab=dye(vec3(.046,.036,.134));
    lab=mix(lab,dye(vec3(.03,.24,.84)),smoothstep(.30,.34,d));
    lab=mix(lab,dye(vec3(.01,.86,.88)),smoothstep(.34,.50,d));
    lab=mix(lab,dye(vec3(.035,.29,.18)),smoothstep(.49,.54,d));
    lab=mix(lab,dye(vec3(.95,.57,.19)),smoothstep(.53,.61,d));
    lab=mix(lab,dye(vec3(.39,.14,.056)),smoothstep(.61,.72,d));
    lab=mix(lab,dye(vec3(.18,.64,.31)),smoothstep(.72,.80,d));
    lab=mix(lab,dye(vec3(.048,.26,.19)),smoothstep(.82,1.2,d));
    float c=cos(shift),s=sin(shift);
    lab.yz=mat2(c,s,-s,c)*lab.yz;
    return max(vec3(0),oklabToLinearSrgb(lab));
}
// Defocused highlights through leaves
vec3 garden(vec2 p,float t){
    vec3 sun=vec3(1.,.65,.21);
    float light=exp(-1.25*dot(p+vec2(1.2,-.86),p+vec2(1.2,-.86)));
    vec3 c=mix(vec3(.002,.011,.016),vec3(.032,.107,.069),valueNoise(p*2.1));
    c+=light*sun*.14;
    for(int i=0;i<48;i++){
        vec2 id=vec2(i,14);
        vec2 a=hash22(id)*vec2(4.,2.6)-vec2(2.,1.3);
        vec2 r=hash22(id+25.);
        a.x+=.032*sin(t+r.x*6.);
        float d=length(p-a)/(.037+.21*r.x);
        c+=(1.-smoothstep(.76,1.16,d))*(.74+.3*smoothstep(.64,.95,d))*r.y*r.y*(light*sun*.64+vec3(.014,.07,.066));
    }
    return c*.32;
}
vec3 vane(vec2 p,float t,vec3 bg){
    float x=abs(p.x);
    float y=p.y;
    float roll=sin(t-.93*y+.58*p.x);
    float open=smoothstep(.60,1.25,length(p*vec2(1.32,1.)));
    float u=sqrt(p.x*p.x+.015);
    float flow=y-.55*u-.86*x*x+.014*sin(11.*y+4.*p.x)+.042*sin(y*6.+p.x*3.);
    flow+=open*(.042*sin(8.*flow+.35+2.*p.x)+.014*sin(14.*p.x+flow*4.+.7));
    // Strands arch more languidly as they leave the dense eye.
    float root=flow+.288*(length(vec2(flow+.96,.18))-flow-.96);
    root+=open*.008*sin(46.*root+5.*p.x+.41*sin(15.*p.x));
    float v=(root+.052*sin(root*3.8)+.007*sin(root*24.+p.x*3.))/.022;
    float row=floor(v);
    vec2 id=vec2(row,12.);
    vec2 r=hash22(id);
    float f=fract(v);
    float dist=length(vec2(p.x*(1.20-.13*y),y-.06));
    float loose=1.-smoothstep(-1.29,-.61,flow);
    dist=mix(dist,x*1.05+.16*y,loose);
    float reach=.89+.205*r.x+.28*pow(r.y,5.);
    reach-=.105*smoothstep(.26,.81,flow);
    reach-=loose*.16*(1.-r.y);
    float ends=1.-smoothstep(reach-.24,reach,dist);
    float width=mix(.99,.22+.49*r.x,open)*sqrt(ends);
    width*=mix(1.,.33+.49*r.y,loose);
    float k=clamp((f-.5)/max(.01,width),-.5,.5);
    // Integrate narrow barb coverage across the pixel footprint.
    float footprint=(1.+1.45*x)*2./(iResolution.y*.022);
    float span=max(.14*width,.36*footprint);
    float mask=smoothstep(-span,span,f-.5+.5*width)-smoothstep(-span,span,f-.5-.5*width);
    float spine=exp(-68.*(k+.12)*(k+.12));
    float back=exp(-36.*(k-.06)*(k-.06));
    // Oblique interlocking barbules and small local changes in tilt.
    float s=(p.x+.48*p.x*x)*172.+row*.72+abs(k)*1.5;
    float teeth=valueNoise(vec2(s,row));
    float patchiness=valueNoise(vec2(p.x*17.,row));
    float d=length(vec2(p.x*(1.23-.23*y),y+.185*exp(-67.*x*x)*smoothstep(.01,.27,-y)));
    d+=.048*(patchiness-.5)+.026*(r.x-.5)+.007*k;
    float angle=HUE_SWING*roll+.39*sin(4.*p.x+2.*y)+.43*(patchiness-.5)+.14*k;
    vec3 pigment=plumage(d,angle);
    pigment=mix(pigment,vec3(.06,.125,.039),loose*.63);
    float flash=exp(-7.*angle*angle);
    float lit=(.44+2.23*flash)*(.55+.8*r.y)*(.35+teeth*1.18);
    vec3 c=pigment*(.61+.53*sin(f*3.14159)-.58*back)*lit;
    c+=spine*(.2+flash)*(.16+teeth)*mix(vec3(.032,.05,.1),vec3(.48,.54,.26),smoothstep(.27,.72,d));
    c*=.38+.62*smoothstep(.0,.21,min(f,1.-f));
    c+=loose*vec3(.23,.115,.03)*r.x*r.x*exp(-33.*(k+.32)*(k+.32));
    c=mix(bg,c,mask*ends);
    // Tapered rachis, longitudinal fibres and cast shadow.
    float radius=.024*max(0.,-.24-y);
    float q=p.x/max(radius,.00001);
    float taper=smoothstep(.0,.003,radius);
    c*=1.-.8*exp(-.8*abs(q-1.))*taper*mask;
    float grain=valueNoise(vec2(q*10.,y*14.));
    vec3 shaft=vec3(.62,.35,.115)*(.08+.76*exp(-2.8*(q+.54)*(q+.54)))*(.6+.65*grain);
    shaft+=vec3(.74,.65,.43)*exp(-66.*(q+.65)*(q+.65))*grain;
    return mix(c,shaft,(1.-smoothstep(radius-.001,radius+.001,x))*taper);
}
vec3 scene(vec2 uv,float time){
    vec3 bg=garden(uv,time);
    vec2 p=uv-vec2(.17,-.045);
    p=mat2(.565,.825,-.825,.565)*p*1.12;
    p.x+=.052*sin(time-p.y*1.3)+.065*p.y*p.y;
    p.x+=.021*smoothstep(.5,1.35,length(p))*sin(2.*time-4.*p.y+2.*p.x);
    p.y+=.026*cos(time-.8*p.x);
    vec3 c=vane(p,time,bg);
    for(int i=0;i<4;i++){
        vec3 drop=vec3(-.39,-.30,.12);
        if(i==1)drop=vec3(-.35,-.48,.035);
        if(i==2)drop=vec3(.26,.51,.052);
        if(i==3)drop=vec3(-.57,-.33,.018);
        vec2 q=(p-drop.xy)/drop.z;
        float d=length(q);
        vec2 l=normalize(vec2(-1.,-.17)+vec2(.14*sin(time),0));
        c*=1.-.76*(1.-smoothstep(.49,1.39,length(q+.45*l)));
        c+=vec3(.55,.29,.075)*exp(-38.*dot(q+1.06*l,q+1.06*l));
        if(d<1.04){
            float z=sqrt(max(0.,1.-d*d));
            vec3 n=normalize(vec3(q,z));
            vec3 b=vane(drop.xy+q*drop.z*(1.02+.80*z),time,bg);
            vec3 env=vec3(.48,.72,.85)*smoothstep(.15,.9,dot(q,l)*2.*z);
            b=b*(.06+.76*z*z)+env*(.33+.65*pow(1.-z,3.));
            b+=vec3(1.,.84,.55)*7.*pow(max(0.,dot(n,normalize(vec3(l,.95)))),185.);
            b+=vec3(.64,.95,1.)*pow(max(0.,-dot(q,l)),5.)*exp(-190.*(d-.76)*(d-.76))*3.3;
            c=mix(c,b,1.-smoothstep(.96,1.035,d));
        }
    }
    return c*exp(-.21*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<8;i++){
        vec2 offset=(vec2(i,(3*i)%8)+.5)/4.-1.;
        vec2 uv=(2.*fragCoord+offset-iResolution.xy)/iResolution.y;
        col+=.125*tonemapAgX(EXPOSURE*scene(uv,TAU_F*fract(iTime/3.)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
