#version 300 es
// float shEvalL3(vec3 d, vec4 c0, vec4 c1, float c2, vec4 c3a, vec3 c3b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-200-shEvalL3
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
// Argus | rachis along +x, transverse coordinate y
// @render time=1.65
#define AA 4
#define CUBIC 1.0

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
// Evaluate a scalar order-3 real Spherical Harmonics signal (16 coefficients) at unit direction d.
float shEvalL3(vec3 d, vec4 c0, vec4 c1, float c2, vec4 c3a, vec3 c3b) {
    vec4 b0, b1, b3a;
    float b2;
    vec3 b3b;
    shBasisL2(d, b0, b1, b2);
    shBasisL3(d, b3a, b3b);
    return dot(c0, b0) + dot(c1, b1) + c2 * b2 + dot(c3a, b3a) + dot(c3b, b3b);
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
// Reflection in an orthonormal barb frame. Set CUBIC to 0.0 for L2.
float lightField(vec3 d){
    return max(0.,shEvalL3(d,vec4(1.1,.11,.15,.28),vec4(.12,-.19,.15,.32),.13,
             CUBIC*vec4(.27,.13,-.13,.29),CUBIC*vec3(.24,.14,.27)));
}
// Defocused lower train, grouped into ribbons at varying depths.
vec3 train(vec2 p,float phase){
    vec3 c=vec3(.002,.005,.008);
    for(int k=0;k<3;k++){
        float j=float(k);
        float y=p.y+.31*sin(2.2*p.x+j*2.7)+.022*sin(phase+j);
        float u=(y+.15*p.x*(j-1.))* (4.+2.*j)+j*14.;
        float a=hash12(vec2(floor(u),j));
        float stripe=exp(-10.*(fract(u)-.5)*(fract(u)-.5));
        float glint=pow(.5+.5*cos(3.*p.x+4.*a+j+sin(phase)),5.);
        c+=mix(vec3(.006,.055,.047),vec3(.19,.108,.027),pow(a,5.))
            *(.06+.32*stripe)*(.17+glint)*(.23+.75*a);
    }
    return c;
}
vec3 plumage(vec2 p,float phase,vec3 bg){
    float x=p.x+.20;
    float side=p.y<0.?-1.:1.;
    float y=abs(p.y);
    // Confocal parabolas start on the shaft, wrapping the eyespot.
    float radius=length(vec2(x,y));
    float a=sqrt(max(0.,.5*(radius+x)));
    float q=sqrt(max(0.,.5*(radius-x)));
    vec2 t=normalize(vec2(a+.037,side*q));
    float free=smoothstep(.69,1.04,length(p*vec2(.87,1.)));
    float wind=sin(phase-3.*a+5.*q);
    float u=q*81.+.36*sin(q*54.+side+3.*a)+.14*sin(22.*a+57.*q)
            +free*(.75*sin(q*29.+a*6.+side)+.83*wind);
    float id=floor(u);
    vec2 h=hash22(vec2(id+1.,side));
    float f=fract(u)-.5+.13*(h.x-.5)*sin(3.14159265*fract(u));
    float e=length(vec2((p.x-.02)*.88,y*(1.-.16*p.x)))+.036*(h.x-.5)
          +.014*sin(18.*a+q*5.)+.022*sin(11.*q+side);
    float core=length(vec2(p.x-.157*exp(-y*y*74.)+.064,y*1.22))+.033*(h.y-.5);
    float fringe=smoothstep(.73,.94,e+.16*(h.x-.5));
    float width=mix(.48,.092+.12*h.y,fringe);
    float b=f/width;
    // Paired ranks of tilted barbules extending from the ramus.
    float s=a*sqrt(radius)+q*q*log((a+sqrt(radius)+.001)/(q+.001));
    float teeth=s*83.-abs(f)*2.3+h.x*4.+.13*sin(68.*a+id);
    float scales=.5+mix(.41,.16,fringe)*cos(6.2831853*teeth);
    float tilt=valueNoise(vec2(id,42.*a));
    float sheen=valueNoise(vec2(id+3.,113.*a-abs(f)));
    vec3 n=normalize(vec3(-.46*p.x,.86*p.y+.18*sin(phase-a*2.),1.)
        +vec3(-t.y,t.x,0.)*(.50*(h.y-.5)+.56*(tilt-.5)+.23*b+.18*(scales-.5)));
    vec3 l=normalize(vec3(.74*sin(phase)-.23,.48*cos(phase)+.34,1.));
    vec3 d=reflect(-l,n);
    float sh=lightField(vec3(dot(d.xy,t),dot(d.xy,vec2(-t.y,t.x)),d.z));
    float ir=clamp(.5+.6*d.y+.5*(h.y-.5),0.,1.);
    vec3 c=mix(vec3(.004,.002,.017),mix(vec3(.014,.043,.40),vec3(.005,.41,.61),ir),smoothstep(.245,.28,core));
    c=mix(c,vec3(.006,.36,.30),smoothstep(.38,.45,e));
    c=mix(c,vec3(.014,.028,.026),smoothstep(.445,.47,e));
    c=mix(c,mix(vec3(.35,.093,.022),vec3(.75,.48,.16),ir),smoothstep(.458,.49,e));
    c=mix(c,vec3(.13,.093,.018),smoothstep(.57,.61,e));
    c=mix(c,mix(vec3(.11,.24,.027),vec3(.012,.32,.16),ir),smoothstep(.60,.65,e));
    c=mix(c,vec3(.006,.075,.072),smoothstep(.74,.83,e));
    c=mix(c,mix(vec3(.021,.22,.15),vec3(.38,.22,.039),pow(h.x,4.)),fringe);
    float groove=exp(-120.*f*f);
    vec3 col=c*(.095+2.7*sh*sh)*(.48+.88*h.x)*(.34+.8*scales)*(.49+sheen);
    col+=vec3(.58,.89,.98)*pow(sh,5.)*groove*(.03+.62*sheen)*(.15+.85*smoothstep(.23,.38,core));
    col*=1.-.56*smoothstep(.45,1.,abs(b));
    float w= .13+ .22*fringe+.06/max(.3,radius);
    float mask=1.-smoothstep(width-w*.5,width+w*.5,abs(f));
    mask*=1.-smoothstep(1.22,1.25,a-.32*h.y+.22*q);
    mask*=1.-smoothstep(1.23,1.33,q+.13*h.x);
    bg=mix(bg,vec3(.002,.009,.012),.94*(1.-smoothstep(.7,.98,e)));
    col=mix(vec3(.002,.003,.012),col,.09+.91*smoothstep(.016,.116,radius));
    bg=mix(bg,col,mask);
    float stem=.023*max(.0,-x+.07);
    float z=p.y/max(.001,stem);
    float fade=smoothstep(-.04,.18,-x);
    bg*=1.-.82*fade*exp(-.55*(z+1.)*(z+1.));
    vec3 shaft=mix(vec3(.13,.056,.017),vec3(.82,.59,.26),smoothstep(-.94,.42,z));
    shaft*=.51+.47*valueNoise(vec2(7.*p.x,z*6.))+.48*exp(-48.*(z-.51)*(z-.51));
    return mix(bg,shaft,fade*(1.-smoothstep(stem,stem+.003,y)));
}
// Sessile droplets. A spherical segment magnifies the underlying vane.
// Coordinates normalized to footprint radius, with +y facing the key.
vec3 dew(vec3 base,vec2 p,vec2 center,float size,float phase,vec3 bg){
    vec2 z=(p-center)/size;
    float r=length(z);
    if(r>1.95) return base;
    vec2 lightXY=vec2(.74*sin(phase)-.23,.48*cos(phase)+.34);
    vec2 key=normalize(lightXY);
    vec2 k=vec2(dot(z,vec2(key.y,-key.x)),dot(z,key));
    float shadow=length((k+vec2(0.,.35))*vec2(1.,.87));
    base*=.25+.75*smoothstep(.89,1.31,shadow);
    float edge=.003/size;
    if(r>1.+edge) return base;
    float nz=sqrt(max(0.,1.-r*r));
    vec3 lens=plumage(center+z*size*(.62-.30*nz),phase,bg);
    float caustic=exp(-8.*k.x*k.x-52.*(k.y+.63)*(k.y+.63));
    lens=lens*(.38+4.*caustic)+vec3(.035,.124,.142)*caustic;
    lens+=vec3(.36,.62,.76)*pow(1.-nz,3.)*(.55+.44*k.y);
    vec2 h=(k-vec2(-.04,.52*length(lightXY)))*vec2(5.,9.);
    lens+=vec3(4.,3.8,3.4)*exp(-dot(h,h));
    lens+=vec3(.55,.74,.8)*exp(-200.*pow(abs(length(k)-.84),2.))*smoothstep(.3,.91,-k.y);
    return mix(lens,base,smoothstep(1.-edge,1.+edge,r));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=6.2831853*fract(iTime/3.);
    vec3 col=vec3(0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=train(uv,phase);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 v=uv+2.*((vec2(i,j)+.5)/float(AA)-.5)/iResolution.y;
        vec2 p=mat2(.89,-.456,.456,.89)*(v-vec2(.26,.08))*1.04;
        p.y+=.063*sin(phase-p.x)+.075*p.x*p.x+.018*sin(6.*p.x+3.*p.y);
        p.x+=.035*sin(phase+.7)*p.y;
        vec3 c=plumage(p,phase,bg);
        c=dew(c,p,vec2(-.405,.26),.078,phase,bg);
        c=dew(c,p,vec2(-.52,.285),.024,phase,bg);
        c=dew(c,p,vec2(-.45,.37),.014,phase,bg);
        c=dew(c,p,vec2(.315,-.29),.036,phase,bg);
        c=mix(c,vec3(dot(c,vec3(.23,.69,.08))),.061);
        col+=tonemapAgXPunchy(c*2.15/(1.+.36*dot(v,v)));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
