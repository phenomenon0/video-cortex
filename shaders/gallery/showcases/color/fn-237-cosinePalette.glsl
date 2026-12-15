#version 300 es
// vec3 cosinePalette(float t, vec3 a, vec3 b, vec3 c, vec3 d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-237-cosinePalette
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
// Contrast curve on [0,1] that keeps 0, 0.5 and 1 fixed. k > 1 adds contrast, k < 1 flattens.
float gain(float x, float k) {
    float a = 0.5 * pow(2.0 * ((x < 0.5) ? x : 1.0 - x), k);
    return (x < 0.5) ? a : 1.0 - a;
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
// Cosine palette a + b * cos(2 pi (c t + d)). Output is display-like (sRGB-ish), so decode it for albedo. Integer c values loop seamlessly over t in [0,1].
vec3 cosinePalette(float t, vec3 a, vec3 b, vec3 c, vec3 d) {
    return a + b * cos(TAU * (c * t + d));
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
// Pavonine — the eye of a train feather, caught in a draught
// @render time=0.25
const float TILT = .53;
const float FLEX = .038;
const int SAMPLES = 32;
float bell(float x){return exp(-x*x);}

// Defocused train behind the focal plane
vec3 canopy(vec2 p){
    float b=valueNoise(p*1.85);
    vec3 light=vec3(.004,.014,.016)*(.2+2.*b*b);
    for(int i=0;i<24;i++){
        vec2 h=hash22(vec2(i,13));
        float d=length(p-(h-.5)*vec2(4.,2.5));
        float r=.035+.15*hash12(vec2(i,71));
        light+=vec3(.12,.092,.031)*h.y*h.y*(1.-smoothstep(.64,1.22,d/r));
    }
    float arc=length((p+vec2(.72,.85))*vec2(.55,1.));
    light+=vec3(.016,.055,.042)*bell((arc-.66)*4.)*(1.+.13*cos(arc*74.));
    return light;
}

vec3 plumage(vec2 uv,float time,vec3 bg){
    vec2 v=uv-vec2(.25,.015);
    float a=TILT+.022*sin(time);
    vec2 axis=vec2(cos(a),sin(a));
    vec2 p=vec2(dot(v,axis),dot(v,vec2(-axis.y,axis.x)));
    p.y-=FLEX*sin(time-1.6*p.x)+.073*p.x*p.x;
    float s=p.y<0.?-1.:1., y=abs(p.y);
    float wind=sin(time-1.6*p.x+.8*y);
    float r=length(p*vec2(.81,1.03-.19*p.x));
    float loose=smoothstep(.57,.98,r);
    float u=.78*p.x+.74*y;
    // Iso-lines of a softened parabolic fan, increasingly free towards the edges.
    float lateral=sqrt(y*y+.00065*bell(p.x*5.));
    float row=(length(vec2(p.x,lateral+.09))-1.01*p.x+.63*lateral)*28.;
    row+=smoothstep(0.,.19,y)*(.59*valueNoise(p*3.2)+loose*(1.24*valueNoise(p*3.3)+.7*wind*y));
    row+=.52*valueNoise(vec2(row*.23,s*8.));
    float eye=length(vec2((p.x-.015)*.78+.085*bell(y*11.),p.y*1.04));
    float shaft=max(.0001,-p.x*.019-.0045);
    // The dense vane shades the lower feather. Gaps in the pupil stay dark.
    vec3 col=bg*mix(.016,1.,smoothstep(.38,.99,r));
    for(int j=-1;j<=1;j++){
        float id=floor(row)+float(j);
        vec2 key=vec2(id,s*9.);
        vec2 h=hash22(key);
        float flex=sin(u*(4.+4.*h.x)+id+time);
        float twist=valueNoise(vec2(id+s*94.,u*7.));
        float f=row-id-.5+(.29+loose*.68)*(h.x-.5)
              +(.12+.32*loose)*(twist-.5)+loose*.27*flex;
        float end=.73+.48*h.y+.13*twist;
        float width=mix(.585,.125+.139*h.x,smoothstep(end-.23,end,r));
        float fade=1.-smoothstep(1.27,2.16,r+.35*h.y);
        if(abs(f)>width || width<.001)continue;
        float z=f/width;
        // Paired ranks of barbules meet a rounded central spine.
        float k=u*(71.+31.*h.x)+h.y*21.+.56*abs(z)+1.06*twist;
        float ribs=.5+.5*cos(TAU*k);
        float edge=.031*(h.x-.5)+.026*(twist-.5)+.006*z;
        float angle=wind*.033+.034*(h.y-.5)+.014*z;
        float t=.65-.155*smoothstep(.215,.425,eye+edge)
          -.406*smoothstep(.417,.468,r+edge)+.355*smoothstep(.592,.731,r+edge)
          -.114*loose+.036*bell((r+edge-.575)*56.)+angle;
        vec3 dye=cosinePalette(t,vec3(.47,.49,.51),vec3(.44,.45,.46),vec3(1.),vec3(0.,.67,.34));
        vec3 albedo=srgbToLinear(dye);
        float core=smoothstep(.197,.232,eye+edge);
        albedo*=.024+.976*core;
        float tilt=p.x+.51*p.y+.11+.32*wind+.32*(h.y-.5)+.13*(twist-.5);
        float keyLight=bell(tilt*3.1);
        float rim=bell((tilt-.79)*6.);
        float facets=valueNoise(vec2(id*7.+s,u*52.));
        float gain=(.26+.97*h.y)*(.38+.91*twist)*(.41+.64*ribs)*(.48+1.03*facets);
        float occlusion=.4+.6*smoothstep(0.,.38,1.-abs(z));
        vec3 vane=albedo*gain*(.122+3.75*keyLight+1.53*rim)*occlusion;
        float flash=bell((tilt+.075*z+.21*(facets-.5))*16.)*ribs*ribs;
        flash*=.16+3.*facets*facets;
        vane+=mix(vec3(.32,.52,.89),dye,core)*flash*(.03+.57*core);
        vane*=1.-.51*loose;
        float spine=bell((z+.08)*5.);
        vec3 silk=mix(vec3(.004,.008,.038),vec3(.67,.49,.17),core);
        vane=mix(vane,silk*(.028+.8*bell((tilt+.16*z)*6.)+.29*rim),spine);
        col=mix(col,vane,fade*smoothstep(.0,.15,1.-abs(z)));
    }
    // Tapered rachis with a narrow longitudinal reflection and a contact shadow.
    float cover=1.-smoothstep(-.44,-.24,p.x);
    col*=1.-cover*.8*bell((p.y+.98*shaft)/(1.5*shaft));
    float q=p.y/shaft;
    if(abs(q)<1.){
        float n=sqrt(max(0.,1.-q*q));
        float fibre=valueNoise(vec2(p.x*9.,q*12.));
        vec3 bone=vec3(.54,.31,.092)*(.12+.42*n+.36*q)*(.6+.6*fibre);
        bone+=vec3(.95,.79,.52)*bell((q-.46)*8.)*(.25+.54*fibre);
        col=mix(col,max(bone,vec3(.005)),cover);
    }
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float time=TAU*(mod(iTime,3.)/3.);
    vec3 bg=canopy(uv+.012*vec2(sin(time),cos(time)));
    float blur=smoothstep(.52,1.72,length(uv-vec2(.22,.0)));
    vec3 sum=vec3(0.);
    for(int i=0;i<SAMPLES;i++){
        float theta=float(i)*2.399963;
        vec2 off=.57*sqrt((float(i)+.5)/float(SAMPLES))*vec2(cos(theta),sin(theta));
        vec2 p=uv+off*(2./iResolution.y+.010*blur);
        sum+=tonemapAgX(plumage(p,time,bg)*1.46);
    }
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
