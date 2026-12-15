#version 300 es
// void shBasisL3(vec3 d, out vec4 b3a, out vec3 b3b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-197-shBasisL3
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
// Train | peacock ocellus in moving window light
// @render time=0.16
#define L3_GAIN 1.0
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

// ---- shader-skills library: transfer ----
// Real orthonormal Spherical Harmonics basis for bands L=0 and L=1 (4 coefficients).
vec4 shBasisL1(vec3 d) {
    return vec4(0.28209479, 0.48860251 * d.y, 0.48860251 * d.z, 0.48860251 * d.x);
}
// Real orthonormal Spherical Harmonics basis through order 2 (L=0..2, 9 coefficients packed as b0, b1, b2).
void shBasisL2(vec3 d, out vec4 b0, out vec4 b1, out float b2) {
    b0 = shBasisL1(d);
    b1 = vec4(
        1.09254843 * d.x * d.y,
        1.09254843 * d.y * d.z,
        0.31539157 * (3.0 * d.z * d.z - 1.0),
        1.09254843 * d.x * d.z
    );
    b2 = 0.54627422 * (d.x * d.x - d.y * d.y);
}
// Real orthonormal Spherical Harmonics band L=3 basis (7 extra coefficients packed as b3a, b3b). Pair with shBasisL2 for full order-3 (16-coefficient) directional transfer.
void shBasisL3(vec3 d, out vec4 b3a, out vec3 b3b) {
    float xx = d.x * d.x, yy = d.y * d.y, zz = d.z * d.z;
    float fz = 5.0 * zz - 1.0;
    b3a = vec4(
        0.59004359 * d.y * (3.0 * xx - yy),
        2.89061144 * d.x * d.y * d.z,
        0.45704580 * d.y * fz,
        0.37317633 * d.z * (5.0 * zz - 3.0)
    );
    b3b = vec3(
        0.45704580 * d.x * fz,
        1.44530572 * d.z * (xx - yy),
        0.59004359 * d.x * (xx - 3.0 * yy)
    );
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
// Project max(0,cos(theta))^3 onto bands 0..3 by zonal convolution.
float vaneLight(vec3 n,vec3 l){
    vec4 a,b,c,d,u,v;
    float e,f;
    vec3 s,t;
    shBasisL2(n,a,b,e);
    shBasisL2(l,c,d,f);
    shBasisL3(n,u,s);
    shBasisL3(l,v,t);
    float high=0.35903916*(dot(u,v)+dot(s,t));
    float low=1.57079633*a.x*c.x+1.25663706*dot(a.yzw,c.yzw)
             +0.78539816*(dot(b,d)+e*f);
    return max(0.0,low+L3_GAIN*high);
}
float ramp(float x,float w){return smoothstep(-w,w,x);}
vec3 garden(vec2 p){
    vec3 c=vec3(.003,.009,.013);
    for(int i=0;i<26;i++){
        vec2 h=hash22(vec2(float(i),33.));
        float r=length(p-(h-.5)*vec2(4.,2.4));
        float size=.07+.34*hash12(h*55.);
        vec3 sun=mix(vec3(.012,.064,.045),vec3(.33,.18,.045),pow(h.x,5.));
        c+=sun*(1.-ramp(r-size,.05+.34*size))*(.15+.52*h.y);
    }
    return c;
}
vec3 plume(vec2 uv,float a,vec3 bg){
    vec2 q=(uv-vec2(.18,-.069))*1.17;
    vec2 p=vec2(dot(q,vec2(.49,-.87172)),dot(q,vec2(.87172,.49)));
    p.x+=.078*p.y*p.y+.012*sin(a+p.y)+.004*sin(2.*a-4.*p.y);
    p.y+=.16*smoothstep(.33,1.08,p.y);
    float x=abs(p.x),y=p.y;
    float side=sign(p.x);
    float cap=smoothstep(-.28,.48,y);
    float span=mix(x,sqrt(x*x+.053)-.23,cap);
    float root=y-.69*span-.33*x*x+.026*sin(5.*y+6.*p.x)+.013*sin(13.*x-2.*y);
    // The loose lower fan separates into locks in the breeze.
    float loose=smoothstep(.52,1.04,length(p));
    root+=loose*(.034*sin(7.*p.x+3.*y+sin(a)*.28)+.009*sin(19.*p.x-5.*y)+.002*cos(35.*p.x+6.*y));
    float index=root*38.+.21*sin(17.*root+2.*x)+.13*sin(9.*root-6.*p.x);
    float id=floor(index);
    vec2 seed=vec2(id,side);
    vec2 rand=mix(hash22(vec2(id,1.)),hash22(seed),smoothstep(.0,.055,x));
    float along=x+.29*x*x+.012*sin(8.*x+id);
    float wave=valueNoise(vec2(id,along*9.));
    float outer=smoothstep(.65,.99,length(p));
    float j=fract(index)-.5+(.2+.22*loose)*(rand.x-.5)+.25*(wave-.5);
    j+=.29*loose*(valueNoise(vec2(id,along*4.))-.5);
    float line=abs(j);
    float barb=1.-smoothstep(.31,.56,line+outer*.27);
    float stem=1.-smoothstep(.025,.145,line);
    // Oblique rows of barbules interlock between adjacent ridges.
    float phase=along*(68.+12.*rand.y)-1.82*line+rand.x+.6*wave;
    float tooth=.5+.5*cos(6.283185*phase);
    float fleck=valueNoise(vec2(phase*.84,id));
    float r=length(vec2(p.x*(1.-.22*y),.9*y))+.033*(rand.x-.5)+.02*(wave-.5);
    float notch=.196*exp(-x*14.)*(1.-smoothstep(-.17,.02,y));
    float pupil=length(vec2(p.x,.81*(y+.067)))+notch+.018*(wave-.5);
    float gap=ramp(pupil-.245,.018);
    float border=ramp(r-.45,.018);
    float brass=ramp(r-.485,.024)*(1.-ramp(r-.622,.049));
    float edge=ramp(r-.787,.033);
    vec3 l=normalize(vec3(1.15*sin(a),.35+.43*cos(a),.77));
    vec3 tangent=normalize(vec3(side,.66+.65*x,.07*sin(7.*y)));
    vec3 crossbar=vec3(-tangent.y*side,abs(tangent.x),0.);
    float tilt=.34*(rand.x-.5)+.45*(wave-.5)+.14*(tooth-.5);
    vec3 n=normalize(vec3(.88*p.x+.23*sin(y*5.),.39*y+.12*sin(8.*p.x),1.)+
                     crossbar*(tilt+.79*j)+tangent*.17);
    float light=vaneLight(n,l);
#if DEBUG_MODE == 6
    return vec3(light);
#elif DEBUG_MODE == 2
    return .5+.5*n;
#endif
    float shift=dot(n,l)-.72;
    vec3 blue=mix(vec3(.003,.034,.62),vec3(.002,.74,.86),ramp(r-.342+.064*shift,.088));
    vec3 pigment=mix(vec3(.0009,.001,.014),blue,gap);
    pigment=mix(pigment,vec3(.011,.19,.105),border);
    pigment=mix(pigment,mix(vec3(.45,.079,.009),vec3(1.1,.52,.065),ramp(r-.535+.12*shift,.08)),brass);
    pigment=mix(pigment,mix(vec3(.007,.35,.14),vec3(.15,.47,.027),ramp(shift,.39)),ramp(r-.63,.036));
    pigment=mix(pigment,mix(vec3(.006,.068,.047),vec3(.35,.157,.031),ramp(rand.y-.49,.41)),edge);
    float glint=pow(max(dot(n,normalize(l+vec3(0,0,1))),0.),52.);
    float grain=(.26+1.21*fleck)*(.38+tooth)*(.41+.8*rand.y);
    vec3 c=pigment*(.055+3.2*light)*grain*(.51+.53*barb);
    c+=glint*grain*(pigment+.009)*2.6;
    c*=1.-.81*stem;
    c+=vec3(.65,.44,.18)*stem*light*(.017+.44*outer);
    float width=1.005+.26*(rand.y-.5)+.115*sin(7.*root);
    float mask=(1.-ramp(x-width,.054))*(1.-ramp(x+.26*max(0.,-y)-1.105,.10))*(1.-ramp(y+.48*x*x-.847-.052*rand.x,.067)*smoothstep(.0,.32,y));
    c=mix(bg,c,mask*max(stem,mix(.52,1.,barb)-outer*.5*(1.-barb)));
    float shaft=max(0.,-.30-y)*.021;
    float t=min(1.,x/max(.001,shaft));
    float cylinder=sqrt(max(0.,1.-t*t));
    float flute=valueNoise(vec2(t*side*13.,y*5.));
    float ridge=pow(max(0.,cylinder),9.);
    vec3 quill=mix(vec3(.084,.031,.009),vec3(.62,.34,.10),cylinder)
               *(.51+.63*flute-.32*ridge)*(.13+max(0.,l.x*t*side+l.z*cylinder));
    quill+=vec3(.6,.51,.34)*pow(max(0.,cylinder*l.z+t*side*l.x),24.)*flute;
    c*=1.-.79*exp(-max(0.,x-shaft)*59.)*smoothstep(.0,.013,shaft);
    return mix(c,quill,(1.-ramp(x-shaft,.003))*smoothstep(0.,.003,shaft));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    vec2 screen=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=garden(screen);
    float blur=smoothstep(.61,1.62,length(screen-vec2(.18,-.04)));
    for(int k=0;k<25;k++){
        vec2 offset=(vec2(k%5,k/5)-2.)/5.;
        offset+=blur*blur*4.6*(hash22(vec2(float(k),17.))-.5);
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        c+=1./25.*tonemapAgX(plume(uv,6.2831853*fract(iTime/3.0),bg)*1.41);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
