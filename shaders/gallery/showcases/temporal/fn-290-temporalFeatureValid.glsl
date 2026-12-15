#version 300 es
// bool temporalFeatureValid(float curId, float prevId) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-290-temporalFeatureValid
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
// Courtship | Indian peafowl
// @render time=0.25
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

// ---- shader-skills library: temporal ----
// Feature/material ID match test with tolerance for floating-point render-target storage.
bool temporalFeatureValid(float curId, float prevId) {
    return abs(curId - prevId) < 0.25;
}

// ---- shader ----
// 4 bypasses the ID gate, 5 shows rejected samples in white.
const float lag=.16;
float bell(float x){return exp(-x*x);}
// Defocused fan behind the focal plume.
vec3 grove(vec2 p){
    vec3 c=vec3(.002,.005,.006);
    for(int i=0;i<3;i++){
        float j=float(i)-1.;
        vec2 q=p-vec2(j*1.67-.51,j*.25+.49);
        q.y+=.5*q.x;
        float d=length(q*vec2(1.48,1.));
        float strands=.3+.7*valueNoise(vec2(11.*(q.y-q.x*q.x),q.x*2.));
        c+=strands*(vec3(.004,.084,.061)*bell(d-1.)+
            vec3(.29,.112,.016)*bell((d-.64)*6.)+vec3(.0,.143,.27)*bell((d-.41)*7.));
    }
    for(int i=0;i<37;i++){
        vec2 k=hash22(vec2(float(i),13.));
        float d=length(p-(k-.5)*vec2(4.,2.4));
        float r=.026+.118*hash12(k*112.);
        c+=vec3(.6,.39,.14)*(1.-smoothstep(.65*r,1.55*r,d))*k.y*k.y*k.y;
    }
    return c*(.05+.44*valueNoise(2.*p));
}
vec2 localUV(vec2 p,float t){
    float a=.99+.048*sin(t);
    vec2 u=mat2(cos(a),sin(a),-sin(a),cos(a))*(p-vec2(.21+.056*sin(t),.045-.07*sin(t)));
    u.x-=.073*u.y*u.y+.021*sin(3.*u.y-t);
    return u*.93;
}
vec4 plume(vec2 u,float t,vec3 bg){
    float x=abs(u.x),y=u.y;
    float s=sign(u.x);
    float freeEnd=smoothstep(.55,1.,length(u));
    float bow=sqrt(x*x+.009)-.095;
    float wave=sin(7.*u.x-4.*y-t);
    float root=y-bow*(.84-.37*y)-.77*x*x;
    root+=.024*wave*x+.018*sin(10.*root+4.*x)*x;
    float wind=sin(t+.7);
    float tilt=u.x+.29*y+.17*wind+.038*wave;
    // Rachis, polished crown, darker longitudinal flutes
    float width=.026*clamp((-y-.19)*1.11,0.,1.6);
    if(x<width){
        float z=u.x/width;
        float grain=valueNoise(vec2(z*14.,y*12.));
        vec3 bone=mix(vec3(.054,.02,.006),vec3(.77,.49,.19),smoothstep(.28,1.18,-y));
        return vec4(bone*(.08+.66*bell((z+.33)*1.8)+.22*grain)+vec3(.49,.42,.28)*bell((z+.43+.08*wind)*9.)*grain,1.);
    }
    // Displace the family of curves together. Individual vanes then lift away.
    float track=root*33.+s*.26;
    track+=(.39+1.12*freeEnd)*valueNoise(vec2(track*.16,3.*x));
    track+=.16*sin(17.*x+.32*track)+.52*freeEnd*sin(4.*x+.42*track+t);
    float n=floor(track);
    vec2 key=vec2(n,s);
    vec2 h=hash22(key);
    float f=fract(track)-.5;
    float finish=.79+.34*h.x-.014*max(n,0.)+.088*sin(n*.4);
    finish*=1.-smoothstep(21.,34.+s,n);
    float tip=smoothstep(finish-.22,finish,x);
    float w=mix(.498,.14+.24*h.y,freeEnd)*(1.-tip);
    if(abs(f)>=w||finish<=0.)return vec4(bg,0.);
    float z=f/w;
    // Paired rows of angled, hooked barbules with independent glints
    float along=x+.48*x*x+.16*x*x*x;
    float phase=along*(49.+14.*h.y)+.21*valueNoise(vec2(12.*along,n))-abs(f)*1.3+h.y;
    float cell=valueNoise(vec2(phase,n*9.));
    float row=.5+.5*cos(6.2831853*phase);
    float rib=bell((z+.09)*5.);
    float shine=valueNoise(vec2(21.*along,n*3.));
    float lift=.19*(h.y-.5)+.18*(shine-.5)+.09*(cell-.5);
    float view=tilt+lift+.064*z;
    float band=bell(view*4.)+.56*bell((view-.57)*7.);
    float ring=length(vec2(x*1.19*(1.+.34*y),y+.018))+.041*(h.x-.5)+.023*(cell-.5)+.008*sin(8.*u.x+4.*y);
    float heart=length(vec2((u.x-.023)*1.14,y-.041))+.19*bell(11.*x)*smoothstep(.01,.21,-y)+.027*lift;
    float zone=step(.307,heart)+step(.502,ring)+step(.659,ring);
    vec3 c=mix(vec3(.002,.002,.014),vec3(.008,.016,.091),smoothstep(.14,.32,heart));
    c=mix(c,mix(vec3(.009,.056,.49),vec3(.004,.52,.75),smoothstep(.26,.52,ring+.22*view)),smoothstep(.298,.318,heart));
    c=mix(c,vec3(.017,.52,.32),smoothstep(.442,.487,ring));
    c=mix(c,vec3(.26,.062,.012),smoothstep(.496,.511,ring));
    c=mix(c,vec3(.94,.47,.086),smoothstep(.521,.622,ring-.05*view));
    c=mix(c,vec3(.097,.14,.012),smoothstep(.637,.668,ring));
    c=mix(c,vec3(.018,.32,.155),smoothstep(.68,.745,ring));
    c=mix(c,mix(vec3(.16,.071,.013),vec3(.009,.213,.136),h.x),smoothstep(.79,.87,ring));
    float shadow=.29+.71*smoothstep(width,width+.046,x+.044*smoothstep(-.53,-.19,y));
    float light=(.085+2.9*band+.24*bell((view+.56)*6.))*(.39+h.y);
    float relief=(.32+.68*sqrt(max(0.,1.-z*z)))*(.33+.66*row+.53*cell);
    c*=light*shadow*relief;
    float enamel=smoothstep(.26,.46,heart);
    c=mix(c,vec3(.13,.069,.018)*light,.41*rib*enamel);
    c*=.62+.38*enamel;
    c+=mix(vec3(.013,.028,.088),vec3(.94,.84,.49),enamel)*bell((view-.088)*16.)*(.36*rib+.65*pow(row*cell,4.));
    c+=vec3(.39,.63,.7)*bell((z+.47)*6.)*(.024+.12*band)*shine*(.14+.86*enamel);
    return vec4(c,8.*(n+200.+step(0.,u.x)*500.)+zone);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    vec3 col=vec3(0.);
    vec3 bg=grove((2.*fragCoord-iResolution.xy)/iResolution.y);
    for(int i=0;i<4;i++)for(int j=0;j<4;j++){
        // A fixed stratified aperture keeps the eye in focus as the far vanes fall away.
        vec2 lens=(vec2(i,j)-1.5+.45*(hash22(vec2(i,j)+4.)-.5))/4.;
        vec2 center=(2.*fragCoord-iResolution.xy)/iResolution.y;
        float blur=1.+4.*smoothstep(.72,1.86,length(center-vec2(.19,.05)));
        vec2 p=center+2.*lens*blur/iResolution.y;
        vec4 a=plume(localUV(p,t),t,bg);
        vec4 b=plume(localUV(p,t-lag),t-lag,bg);
        bool ok=temporalFeatureValid(a.a,b.a);
        vec3 c=mix(a.rgb,b.rgb,ok?.24:0.);
#if DEBUG_MODE == 4
        c=mix(a.rgb,b.rgb,.24); // intentionally unguarded history
#elif DEBUG_MODE == 5
        c=vec3(ok?0.:1.);
#endif
        col+=tonemapAgXPunchy(c*1.13*(1.-.18*length(p)));
    }
    fragColor=vec4(linearToSrgb(col/16.)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
