#version 300 es
// float temporalLuminance(vec3 linearRgb) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-298-temporalLuminance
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
// Pavonine | a breeze in the aviary
// @render time=1.5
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

// ---- shader-skills library: temporal ----
// Rec.709 linear luminance for motion-compensated shimmer and flicker evaluation.
float temporalLuminance(vec3 linearRgb) {
    return dot(linearRgb, vec3(0.2126, 0.7152, 0.0722));
}

// ---- shader ----
const float TAU_F = 6.2831853;
const float RESPONSE = 1.0;
float sqF(float x){return x*x;}
float bellF(float x){return exp(-x*x);}
vec3 garden(vec2 p){
    vec3 col = mix(vec3(.002,.006,.009),vec3(.009,.024,.035),valueNoise(1.85*p+4.0));
    for(int i=0;i<24;i++){
        vec2 id=vec2(i,72);
        vec2 q=p-(hash22(id)-.5)*vec2(4.,2.3);
        float r=length(q)/(.055+.19*hash12(id+63.));
        col+=mix(vec3(.1,.34,.27),vec3(1.,.51,.15),hash12(id+12.))*
             (.005+.075*hash12(id+5.))*(1.-smoothstep(.53,1.34,r)+.8*exp(-r*r*.27));
    }
    return col;
}
// Evaluate a specular lobe in the feather's own coordinates.
float flashF(float angle,float t){
    return bellF((angle-.34*sin(t)-.11*cos(2.*t)) * 9.);
}
vec3 plume(vec2 uv,float t,float px){
    vec3 bg=garden(uv+.018*sin(t));
    float a=1.04+.04*sin(t);
    vec2 p=mat2(cos(a),sin(a),-sin(a),cos(a))*(uv-vec2(.24+.068*sin(t),.038+.042*cos(t)))*.96;
    float y=p.y;
    p.x+=.063*y*y+.018*sin(4.*y-t);
    float x=abs(p.x);
    float side=sign(p.x);
    float wave=.024*sin(6.*y+side+t);
    float w=.87+.18*sin(2.45*y+.66)+wave;
    // Drag increases towards the unsupported ends.
    float loose=smoothstep(.54,1.03,length(vec2(x,y*.79)));
    x+=loose*(.018*sin(y*9.+3.*x+side-2.*t)+.014*sin(13.*x+3.*y+t))*smoothstep(.0,.3,x);
    float root=sqrt(sqF(y+.59)+.025);
    float spread=.5*(y+.59-root);
    float s=(x-.54*spread)/w;
    float tuft=valueNoise(vec2(s*18.+side*20.,y*2.2));
    s+=loose*(tuft-.5)*.017;
    float u=64.*s+.32*sin(25.*s+6.*y)+.12*sin(64.*s-11.*y)+(.32+.27*loose)*(valueNoise(vec2(s*31.,y*4.+side))-.5);
    float id=floor(u);
    vec2 key=vec2(id,side);
    float rand=hash12(key);
    float f=fract(u)-.5;
    float tip=1.18-.39*min(5.,s*s)+.34*rand+.13*sin(id*.8);
    float open=loose*(.59+.74*tuft);
    float width=mix(.558,.06+.18*rand,min(1.,open));
    float aa=px*64./w;
    float focus=smoothstep(.48,1.38,abs(y-.2*x))*.94;
    aa+=focus*.83;
    float cover=1.-smoothstep(width-.48*aa,width+.48*aa,abs(f));
    cover=mix(cover,min(1.,width*2.),smoothstep(.52,1.45,aa));
    cover*=1.-smoothstep(tip-.21,tip,y);
    float grain=valueNoise(vec2(id*8.,y*13.));
    float flake=valueNoise(vec2(id*9.,y*91.));
    float fold=valueNoise(vec2(s*11.+side,y*3.));
    float r=length(vec2(p.x*(1.-.14*y),(y+.032)*.84))+.037*(rand-.5)+.026*(grain-.5)+.014*(flake-.5);
    float heart=length(vec2(p.x,(y-.045+.103*bellF(x*13.))*1.18));
    vec3 ink=vec3(.0007,.001,.007);
    vec3 blue=mix(vec3(.012,.026,.39),vec3(.003,.64,1.14),smoothstep(.23,.37,r));
    vec3 dye=mix(ink,blue,smoothstep(.203,.262,heart+.025*(rand-.5)+.01*grain));
    dye=mix(dye,vec3(.008,.045,.072),smoothstep(.37,.406,r));
    dye=mix(dye,vec3(.91,.42,.11),smoothstep(.398,.438,r));
    dye=mix(dye,vec3(.24,.057,.018),smoothstep(.44,.563,r));
    dye=mix(dye,vec3(.36,.54,.068),smoothstep(.55,.598,r));
    dye=mix(dye,vec3(.022,.36,.19),smoothstep(.588,.67,r));
    dye=mix(dye,vec3(.026,.175,.138),smoothstep(.67,.8,r));
    // Paired rows of tilted barbules, with a central cylindrical ridge.
    float phase=TAU_F*(y*(56.+rand*23.)+rand+abs(f)*.44+grain*.58);
    float detail=(1.-focus)*(1.-smoothstep(.11,.45,aa));
    float rib=bellF((f+.14)*8.);
    float theta=p.x*.94+y*.62+.24*(grain-.5)+.44*(rand-.5)+.58*(fold-.5);
    // Structural colour shifts from green to violet at grazing incidence.
    dye=mix(dye,dye.gbr*vec3(.18,.66,1.4),.48*smoothstep(.26,1.,abs(theta-.34*sin(t))));
    float facet=theta+.115*sin(phase)*detail+.15*(flake-.5);
    vec3 tint=dye*3.4+vec3(.004,.006,.012);
    // Hold material coordinates and tint fixed to isolate specular flicker at 60 Hz.
    vec3 now=tint*flashF(facet,t);
    vec3 prev=tint*flashF(facet,t-TAU_F/180.);
    float delta=abs(temporalLuminance(now)-temporalLuminance(prev));
    float risk=smoothstep(.018,.16,delta)*RESPONSE;
    // A wider normalized lobe integrates unresolved neighboring facets.
    float broad=.5*bellF((theta-.34*sin(t)-.11*cos(2.*t))*4.5);
    vec3 glint=mix(now,tint*broad,max(risk,1.-detail));
    float keyLight=.115+1.04*bellF((theta-.29*sin(t))*2.9)+.48*bellF((p.x+.61+.13*sin(t))*5.);
    vec3 body=dye*keyLight*(.49+.59*grain)*(.57+.83*rand);
    float back=bellF((theta+.77-.18*cos(t))*5.);
    vec3 rim=vec3(1.,.63,.24)*back*(.008+.62*loose);
    body+=glint+rim*(.32+grain)+(.06+back)*rib*sqrt(dye)*detail;
    body*=.71+detail*(.22*cos(phase)+.28*cos(TAU_F*f));
    body*=.57+.9*flake;
    body*=.6+.65*fold;
    vec3 col=mix(bg,body,cover);
    // Tapered rachis and contact occlusion.
    float shaft=.021*max(0.,-y-.29);
    float h=p.x/max(shaft,.001);
    float fibre=valueNoise(vec2(h*11.,y*23.));
    vec3 bone=mix(vec3(.11,.039,.009),vec3(.88,.55,.22),.32+.38*fibre+.25*valueNoise(vec2(y*16.,0.)));
    bone*=.084+.46*bellF((h+.42)*1.6)+1.65*bellF((h+.4+.12*sin(5.*y))*6.)+.3*bellF((h-.85)*9.);
    bone+=vec3(.86,.9,.68)*bellF((h+.68)*21.)*fibre;
    col*=1.-.74*exp(-x*36.)*smoothstep(.0,.014,shaft);
    col=mix(col,bone,(1.-smoothstep(shaft-px,shaft+px,x))*smoothstep(0.,.005,shaft));
    if(DEBUG_MODE==5)return vec3(risk*cover);
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.);
    for(int i=0;i<9;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i%3,i/3)-1.)/3.)-iResolution.xy)/iResolution.y;
        vec3 light=plume(uv,TAU_F*fract(iTime/3.),0.66667/iResolution.y);
        col+=(1./9.)*tonemapAgX(light*1.94/(1.+.37*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
