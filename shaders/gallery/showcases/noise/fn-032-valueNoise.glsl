#version 300 es
// float valueNoise(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-032-valueNoise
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
// Last light | rain on a cherry leaf
#define DEBUG_MODE 0 // 5 pigment

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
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
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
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
const float SWAY = 0.042;
const float SCALE = 3.2;
float t, px;
float sqrLeaf(float x){return x*x;}
float spot(vec2 p){return exp(-dot(p,p));}
float mottling(vec2 p){
    vec2 q = rot2(.61)*p*SCALE;
    q += .54*vec2(valueNoise(q*1.6),valueNoise(q*1.8+9.));
    return .56*valueNoise(q)+.26*valueNoise(rot2(.9)*q*2.7)
          +.12*valueNoise(q*7.)+.06*valueNoise(q*19.);
}
vec3 grove(vec2 p){
    vec3 c=vec3(.001,.004,.006)+vec3(.008,.028,.035)*valueNoise(p*2.+5.);
    for(int i=0;i<54;i++){
        vec2 seed=hash22(vec2(i,5));
        vec2 d=p-(seed-.5)*vec2(4.,2.5);
        float r=.035+.29*hash12(vec2(i,1));
        float blur=.16+seed.x*.56;
        c+=mix(vec3(.27,.21,.084),vec3(.02,.095,.12),seed.x)*pow(seed.y,4.)*
           (1.-smoothstep(1.-blur,1.+blur,length(d)/r));
    }
    return c;
}
float mid(float x){return .07*sin(2.1*x)+.025*x*x;}
float widthAt(float x){
    float u=clamp((x+1.42)/2.91,0.,1.);
    return .65*pow(max(0.,4.*u*(1.-u)),.68+.48*u)*(1.27-.69*u);
}
// Midrib and lateral ribs share a curved coordinate, taper toward the margin.
vec4 tissue(vec2 p){
    float y=abs(p.y);
    float w=max(.003,.015-.008*p.x);
    float rib=exp(-sqrLeaf(p.y/w));
    float a=p.x-y*(.67+.22*p.x)-.55*y*y+.105*sign(p.y);
    a+=.072*sin(4.2*a)+.021*sin(10.*a+2.*p.y)+.016*valueNoise(p*13.);
    float s=fract(a*3.05)-.5;
    float d=s/3.05;
    float depth=exp(-1.95*y);
    float vein=exp(-sqrLeaf(d/(.002+.008*depth)))*depth;
    float twig=abs(fract(13.*(y-.52*abs(d)+.023*valueNoise(p*19.)))-.5);
    float branch=exp(-sqrLeaf(twig/.032))*exp(-14.*abs(d))*smoothstep(.01,.1,y);
    float fold=cos(s*6.28318);
    float h=rib*w*.81+(vein*.008+branch*.0016)*smoothstep(.0,.012,y)-.009*fold*depth*smoothstep(.0,.12,y)
            +.004*valueNoise(p*16.)+.0014*valueNoise(p*56.);
    return vec4(h,rib,vein,branch);
}
vec3 lamina(vec2 p){
    vec4 v=tissue(p);
    vec2 e=vec2(.003,0.);
    vec2 slope=(vec2(tissue(p+e).x,tissue(p+e.yx).x)-v.x)/e.x;
    slope.y+=.32*tanh(85.*p.y)-.56*p.y+.23*sin(5.*p.x)+.15*sin(t);
    vec3 n=normalize(vec3(-slope,1.));
    float m=mottling(p);
    vec2 mesh=p*vec2(30.,23.)+vec2(valueNoise(p*16.),valueNoise(p*22.))*.65;
    vec4 cells=voronoi(mesh,.94);
    float net=exp(-13.*(cells.y-cells.x));
    float grain=valueNoise(p*174.);
    float pigment=m+.14*p.x+.26*abs(p.y)+.084*(grain-.5)+.06*(hash12(cells.zw)-.5);
    vec3 c=mix(vec3(.013,.071,.003),vec3(.28,.31,.015),smoothstep(.16,.42,pigment));
    c=mix(c,vec3(.99,.345,.006),smoothstep(.4,.55,pigment));
    c=mix(c,vec3(.51,.018,.002),smoothstep(.54,.77,pigment));
    float rust=valueNoise(p*32.)*.47+.29*valueNoise(p*8.)+.24*grain;
    c*=1.-.94*smoothstep(.69,.82,rust);
    c*=.64+.37*grain+.26*hash12(cells.zw);
    c=mix(c,vec3(1.,.55,.065),clamp(.69*v.y+.51*v.z+.32*v.w+.105*net,0.,1.));
    vec3 light=normalize(vec3(-.48,.74,.32));
    // Wind reveals patches of backlit pigment under a soft moving shadow.
    float gap=valueNoise(rot2(.8)*p*1.85+vec2(.24*sin(t),.17*cos(t))+2.8);
    float sun=.17+2.45*smoothstep(-.45,.52,p.y-.25*p.x+.15*sin(t+p.x))
                       *(.21+.79*smoothstep(.13,.68,gap));
    c*=sun*(.38+1.23*max(0.,dot(n,light)));
    vec3 h=normalize(light+vec3(0,0,1));
    c+=vec3(.63,.8,1.)*.115*pow(max(0.,dot(h,n)),22.)*(.32+grain);
    return c;
}
// Pinned caps with a changing contact angle, shadow and transmitted focus.
void bead(inout vec3 c,vec2 p,vec2 center,float r){
    vec2 q=(p-center)/r;
    if(dot(q,q)>4.)return;
    q.x+=.08*q.y*q.y+.025*sin(4.*q.y+center.x);
    q.y*=1.08+.048*sin(2.*t+center.x*6.);
    float d=length(q);
    float aa=min(.24,px*.4/r);
    vec2 axis=normalize(vec2(-.54+.19*sin(t),.82));
    c*=1.-.83*(1.-smoothstep(.79,1.43,length(q+.46*axis)));
    c*=1.-.67*exp(-sqrLeaf((d-1.)/.09));
    if(d<1.+aa){
        vec3 n=normalize(vec3(q,sqrt(max(.01,1.04-d*d))));
        vec3 ray=reflect(vec3(0,0,-1),n);
        vec3 tr=refract(vec3(0,0,-1),n,.75);
        vec3 glass=lamina(center+r*(q-tr.xy/tr.z*(n.z-.17)));
        float f=.022+.978*pow(1.-n.z,5.);
        float sky=smoothstep(-.1,.28,ray.y+.24*ray.x+.61*valueNoise(ray.xy*6.)-.54);
        vec3 env=mix(vec3(.065,.053,.012),vec3(1.05,1.81,2.32),sky);
        env*=.14+1.25*valueNoise(ray.xy*4.+ray.z*3.);
        // Fragment the reflected skylight with a canopy silhouette.
        vec2 canopy=ray.xy*6./(1.45+ray.z)+.56*axis;
        env+=vec3(3.,4.,5.)*smoothstep(.47,.94,valueNoise(canopy)+.27*valueNoise(canopy*3.))*sky;
        float focus=spot((q+.68*axis)*4.);
        glass*=.31+4.8*focus+.54*smoothstep(.0,.8,-dot(axis,q));
        glass=mix(glass,env,f);
        glass+=vec3(1.,.92,.76)*(18.*spot((q-.53*axis)*19.)+
                 1.1*spot((q-.53*axis)*8.)+.014*sky);
        c=mix(c,glass,1.-smoothstep(1.-aa,1.+aa,d));
    }
}
vec3 photo(vec2 uv,vec3 bg){
    vec2 p=rot2(-.322-SWAY*sin(t))*uv;
    p.y-=mid(p.x)+.037*cos(t+p.x);
    p.y*=1.+.043*sin(t+.9*p.x);
    float w=widthAt(p.x);
    float side=tanh(80.*p.y);
    float k=p.x*16.+side*.35+.75*valueNoise(vec2(p.x*12.,side));
    float tooth=fract(k);
    float edge=abs(p.y)-w+min(.022,w*.22)*min(tooth,3.*(1.-tooth))
              +min(w*.17,.045)*(valueNoise(p*9.)-.5);
    edge=max(edge,max(-1.42-p.x,p.x-1.49));
    float stem=max(abs(p.y+.035*sqrLeaf(min(0.,p.x+1.42)))-.019,p.x+1.31);
    float aa=px*.45;
    if(min(edge,stem)>aa)return bg;
    vec3 c=lamina(p);
    c*=1.-.63*exp(-abs(edge)*99.);
    c+=vec3(1.,.52,.065)*exp(-abs(edge)*270.)*smoothstep(-.1,.2,p.y)*(.32+.98*valueNoise(p*16.));
    bead(c,p,vec2(.37,.206),.174);
    bead(c,p,vec2(-.55,-.25),.092);
    bead(c,p,vec2(.77,.055),.055);
    bead(c,p,vec2(-.35,.4),.049);
    bead(c,p,vec2(.15,.29),.032);
    bead(c,p,vec2(.105,.226),.014);
    bead(c,p,vec2(-.78,-.17),.021);
    bead(c,p,vec2(-.88,.21),.066);
    bead(c,p,vec2(-.99,.23),.014);
    bead(c,p,vec2(.59,-.216),.026);
    vec3 stalk=vec3(.38,.106,.012)*(.22+spot(vec2(0.,(p.y+.035*sqrLeaf(min(0.,p.x+1.42))-.008)*94.)));
    c=mix(stalk,c,1.-smoothstep(-aa,aa,edge));
    return mix(bg,c,1.-smoothstep(-aa,aa,min(edge,stem)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    t=6.2831853*fract(iTime/3.);
    px=2./iResolution.y;
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
#if DEBUG_MODE == 5
    vec2 local=rot2(-.322-SWAY*sin(t))*uv;
    local.y=(local.y-mid(local.x)-.037*cos(t+local.x))*(1.+.043*sin(t+.9*local.x));
    fragColor=vec4(vec3(mottling(local)),1.);
    return;
#endif
    vec3 bg=grove(uv),c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5*px;
        c+=.25*tonemapAgX(photo(uv+offset,bg)*exp(-.41*dot(uv,uv))*1.55);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
