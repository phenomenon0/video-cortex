#version 300 es
// vec3 temporalToneCompress(vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-293-temporalToneCompress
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
// Argus • the train in a draught
// @render time=0.18
#define DEBUG_MODE 0  // 5 rejected history, 6 unfiltered radiance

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

// ---- shader-skills library: temporal ----
// Compress linear HDR color by max channel (Reinhard-style) before neighborhood variance clamping.
vec3 temporalToneCompress(vec3 c) {
    vec3 safe = max(c, vec3(0.0));
    float m = max(safe.r, max(safe.g, safe.b));
    return safe / (1.0 + m);
}
// Exact inverse of temporalToneCompress for clamped HDR colors.
vec3 temporalToneExpand(vec3 c) {
    vec3 safe = max(c, vec3(0.0));
    float m = max(safe.r, max(safe.g, safe.b));
    return safe / max(1.0 - m, 1e-4);
}
// Clamp history color against a 3x3 neighborhood mean and standard deviation (variance clipping).
vec3 temporalClipVariance(vec3 hist, vec3 meanVal, vec3 sigmaVal, float gamma) {
    vec3 lo = meanVal - gamma * max(sigmaVal, vec3(0.0));
    vec3 hi = meanVal + gamma * max(sigmaVal, vec3(0.0));
    return clamp(hist, lo, hi);
}

// ---- shader ----
const float persistence=.39;
const float widthSigma=1.1;
const float sweep=.59;
float bell(float x){return exp(-x*x);}
float edge(float d,float r){return smoothstep(r-.009,r+.009,d);}

// Defocused vanes below the subject, with sun circles in gaps.
vec3 underwing(vec2 p,float a){
    vec2 q=vec2(p.y+.55*p.x,p.x-.55*p.y);
    float v=q.x+.17*q.y*q.y+.05*sin(a+q.y);
    float w=valueNoise(vec2(v*6.,q.y*2.));
    vec3 c=mix(vec3(.003,.009,.012),vec3(.014,.055,.054),w*w);
    c+=vec3(.069,.029,.009)*bell((v-.35)*5.)*(.1+w);
    for(int i=0;i<22;i++){
        vec2 h=hash22(vec2(float(i),8.));
        float r=.025+.092*h.y;
        float d=length(p-(h-.5)*vec2(3.8,2.3)-.046*sin(a+h*9.))/r;
        c+=mix(vec3(.013,.13,.093),vec3(.33,.16,.038),h.x*h.x)
            *(.5+.47*sin(a+h.x*36.))*(1.-smoothstep(.5,1.47,d));
    }
    return c;
}

// Structural colour bands. Their boundaries migrate along each barb.
vec3 pigment(float d,float inner,float shift){
    vec3 blue=mix(vec3(.056,.013,.25),vec3(.002,.21,.66),shift);
    vec3 c=mix(vec3(.001,.002,.011),blue,edge(inner,.255));
    c=mix(c,vec3(.002,.49,.54),edge(d,.30+.034*shift));
    c=mix(c,vec3(.001,.19,.14),edge(d,.396));
    c=mix(c,vec3(.07,.024,.007),edge(d,.425));
    c=mix(c,mix(vec3(.36,.09,.025),vec3(.94,.48,.085),shift),edge(d,.447));
    c=mix(c,vec3(.32,.37,.032),edge(d,.56));
    c=mix(c,vec3(.025,.118,.039),edge(d,.594));
    c=mix(c,vec3(.012,.38,.23),edge(d,.621));
    c=mix(c,mix(vec3(.12,.063,.01),vec3(.004,.151,.119),shift),edge(d,.708));
    return c;
}

vec3 plume(vec2 uv,float a){
    vec2 p=uv-vec2(.27,.065);
    p=vec2(dot(p,vec2(-.41,.912)),dot(p,vec2(.912,.41)));
    p.x+=.027*sin(a+1.8*p.y)+.046*p.y*p.y;
    float x=abs(p.x),y=p.y;
    float n=valueNoise(p*4.5)-.5;
    float wrinkle=valueNoise(p*vec2(10.,6.))-.5;
    float s=sqrt(x*x+.0008);
    float radius=length(vec2(p.x*(1.05+.19*y),.82*y));
    float loose=smoothstep(.586,.98,radius);
    float wind=sin(a-4.*x+2.*y);
    // Inverse growth coordinates, widening the vane towards frayed ends.
    float row=(y-.38*s-.98*x*x+.042*n+.007*wrinkle
        +loose*(.04*wind+.023*sin(6.*x+4.*y)))*47./(1.+.36*x*x);
    float lamp=p.x+.44*y-sweep*sin(a)+.11*sin(6.*y+2.*p.x)+.33*n;
    float focus=1.-.55*loose;
    vec3 c=underwing(uv,a)*(.21+.79*loose);
    float core=length(vec2(p.x,(y+.053)*1.24))+.23*bell(x*13.)*smoothstep(.02,.22,-y);
    for(int j=-1;j<=1;j++){
        float id=floor(row)+float(j);
        vec2 h=hash22(vec2(id,1.));
        float drift=(h.x-.5)*(.29+loose*.89)+(.05+loose*.24)*sin(s*9.+h.y*35.+wind*loose);
        float b=row-id-.5-drift;
        float u=s+.36*x*x+.07*y;
        float tip=.71+.91*h.y+.21*sin(id*.52);
        float endFade=1.-smoothstep(tip-.21,tip,radius);
        float w=(.704-.45*loose)*(.85+.29*h.x)*(.38+.62*endFade);
        float z=b/w;
        // Opposed hooks grow away from the raised spine.
        float longitudinal=u*112.+h.x*35.;
        float hooks=longitudinal-abs(z)*.82+.24*sin(longitudinal*1.1)+.5*wrinkle;
        float tuft=valueNoise(vec2(hooks*.68,id));
        float ridge=cos(6.2831853*hooks);
        float cover=endFade*(1.-smoothstep(.68,1.06,abs(z)+.11*ridge-.22*tuft));
        // Detached barbules catch a soft rim outside the spine.
        float silk=bell((abs(b)-.39)*13.)*loose*endFade*tuft;
        c+=vec3(.065,.105,.071)*silk;
        float d=radius+.053*n+.018*wrinkle+.036*(h.y-.5)+.016*(tuft-.5);
        float tilt=lamp+.35*(h.x-.5)+.27*wrinkle+.13*(tuft-.5);
        float shift=.53+.44*sin(3.2*tilt+5.*d+1.25*h.y);
        vec3 dye=pigment(d,core+.65*(d-radius),shift);
        float body=bell(tilt*2.85);
        float rib=bell(z*4.);
        float occlusion=.34+.66*bell((z+.23)*1.56);
        vec3 lit=dye*(.23+2.55*body)*occlusion*(.47+tuft+.22*ridge)*(.44+h.y);
        lit+=mix(dye,vec3(.99,.78,.39),.18)*rib*(.09+.88*body);
        float sheen=bell((tilt+.36*z)*12.)*(.1+.9*body);
        float flare=bell((tuft-.83)*11.)*bell((ridge-.91)*3.);
        lit+=mix(vec3(.41,.84,1.),vec3(1.,.69,.28),edge(d,.42))
            *sheen*(.22+.78*edge(core,.26))*(.016+.14*rib+8.*flare)*focus;
        c=mix(c*(1.-.42*endFade*bell((z-.8)*2.)),lit,cover);
    }
    // Rachis narrows under the eye. The lower lip shadows the roots.
    float base=smoothstep(.55,2.25,-y);
    float w=.003+.034*base;
    float q=p.x/w;
    float shaft=1.-smoothstep(-.86,-.54,y);
    c*=1.-.81*shaft*bell((q-1.)*.72);
    vec3 horn=mix(vec3(.032,.012,.004),vec3(.51,.27,.078),bell((q+.36)*1.58));
    horn*=.4+.55*valueNoise(vec2(q*10.,y*12.))+.26*sin(4.*y+a);
    horn+=vec3(.97,.86,.52)*bell((q+.32+.15*sin(a))*9.)*(.15+bell((y+1.36)*4.));
    return mix(c,horn,shaft*(1.-smoothstep(.85,1.1,abs(q))));
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.);
    vec3 mean=vec3(0.),sq=mean,now=mean;
    // Rotated four-point pixel footprint inside a wider cross of moment taps.
    for(int i=0;i<8;i++){
        vec2 d=i<4?vec2(.375,.125):vec2(1.,0.);
        if(i%2==1)d=vec2(-d.y,d.x);
        if((i/2)%2==1)d=-d;
        vec3 tap=temporalToneCompress(plume(p+d*2./iResolution.y,t));
        mean+=tap*.125;sq+=tap*tap*.125;
        if(i<4)now+=tap*.25;
    }
    vec3 prev=temporalToneCompress(plume(p,t-.034906585));
    vec3 h=temporalClipVariance(prev,mean,sqrt(max(sq-mean*mean,vec3(0.))),widthSigma);
    vec3 col=temporalToneExpand(mix(now,h,persistence));
#if DEBUG_MODE == 5
    col=abs(prev-h)*5.;
#elif DEBUG_MODE == 6
    col=temporalToneExpand(now);
#endif
    fragColor=vec4(linearToSrgb(tonemapAgXPunchy(col*1.4/(1.+.19*dot(p,p)))),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
