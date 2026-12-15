#version 300 es
// float currentBend(float heightFraction, float amplitude, float phase) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-208-currentBend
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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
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

// ---- shader-skills library: water ----
// Displace a rooted blade along the horizontal current, with zero offset and slope at its base. heightFraction is zero at the root and one at the tip. Amplitude uses world units; phase uses radians.
float currentBend(float heightFraction, float amplitude, float phase) {
    float h = clamp(heightFraction, 0.0, 1.0);
    return amplitude * h * h * (0.72 * sin(phase - 2.4*h) + 0.28 * sin(1.7*phase + 3.1*h));
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Dewfall | a wild barley spike at first light
// @render time=0.35
const float WIND=.135;
const float H=1.36;
float px,T;
float bell(float x){return exp(-x*x);}
float cover(float d,float aa){return 1.-smoothstep(-aa,aa,d);}
vec2 up(float a){return vec2(sin(a),cos(a));}
vec2 rightOf(vec2 v){return vec2(v.y,-v.x);}
float axis(float h){
    float phase=2.18+1.24*sin(T)+.27*sin(2.*T+.75);
    return .105*h*h+currentBend(h,WIND,phase);
}
vec3 field(vec2 p){
    vec2 sun=vec2(.49,.81);
    float r=length(p-sun);
    float cloud=valueNoise(3.*p)+.36*valueNoise(7.*p);
    vec3 c=vec3(.003,.011,.018)+vec3(.012,.08,.104)*cloud*cloud*(.22+p.y);
    c+=vec3(1.,.44,.105)*(1.9*bell(r*3.8)+12.*bell(r*14.)+.16*bell(r*1.6));
    for(int i=0;i<34;i++){
        float id=float(i);
        vec3 a=hash32(vec2(id,57.));
        float h=.16+1.16*a.y;
        float t=clamp(p.y/h,0.,1.);
        float x=p.x-2.4*a.x+1.35-(.7*a.z-.18)*t-currentBend(t,.077,2.+sin(T+id));
        float d=length(vec2(x,max(0.,abs(p.y-h+.18)-.18)));
        float blur=.038+.095*a.z;
        float m=cover(min(d-.029,length(vec2(x,max(0.,p.y-h)))-.005),blur);
        c=mix(c,vec3(.004,.021,.028)+.07*c,.73*m);
    }
    for(int i=0;i<120;i++){
        float id=float(i);
        vec3 a=hash32(vec2(id,37.));
        vec2 v=p-vec2(2.*a.x-1.+.021*sin(T+id),a.y+.007*cos(T+id));
        float b=.008+.064*a.z*a.z;
        float d=length(v)/b;
        c+=mix(vec3(.17,.53,.73),vec3(1.,.59,.19),bell(1.65*r))*
            cover(d-1.,.17+.46*a.y)*(.5+.32*d*d)*(.008+2.1*bell(2.9*r))*a.z;
    }
    return c;
}
// Thin lens approximation. The bright horizon is inverted in each drop.
void dew(inout vec3 c,vec2 q,float radius,float power){
    vec2 n=q/radius;
    float r=length(n);
    if(r>1.+px/radius)return;
    float z=sqrt(max(0.,1.-r*r));
    float l=dot(n,vec2(-.70,.714));
    vec3 glass=.105*c+vec3(.008,.024,.025);
    glass+=vec3(1.,.57,.17)*power*(2.7*bell((l+.54)*4.6)*z+.48*bell((r-.89)*10.));
    float horizon=l+.43-.35*r*r+.08*n.x;
    glass*=1.-.74*bell(horizon*9.);
    glass*=1.-.63*bell((n.x+.62*n.y+.15-.46*r*r)*12.);
    glass+=vec3(6.,4.5,2.8)*power*bell(length(n-vec2(-.42,.54))*5.);
    glass+=vec3(.65,.89,1.)*.54*bell(length(n-vec2(.76,.19))*10.);
    glass+=vec3(.54,.79,.88)*bell((r-.98)*18.);
    c=mix(c,glass,cover((r-1.)*radius,px));
}
void spike(inout vec3 c,vec2 p){
    float h=clamp(p.y/H,0.,1.);
    float x=p.x-axis(h);
    float w=.017-.009*h;
    float rib=x/w;
    vec3 stalk=mix(vec3(.094,.098,.024),vec3(.018,.023,.007),smoothstep(-.9,.75,rib));
    stalk*=.9+.1*sin(22.*rib+2.*sin(4.*h));
    stalk+=vec3(1.8,1.,.23)*bell((rib+.84)*7.);
    c=mix(c,stalk,cover(max(abs(x)-w,p.y-H),px));
    // Spiral phyllotaxis, drawn in depth bands. Each glume and awn shares a socket.
    if(p.y<.39||abs(x)>.45)return;
    for(int layer=0;layer<3;layer++)
    for(int i=0;i<112;i++){
        float j=float(i);
        vec3 a=hash32(vec2(j,13.));
        vec3 b=hash32(vec2(j,59.));
        float az=j*2.39996+.64*a.y;
        float depth=cos(az);
        if(int(clamp(floor(1.5+1.49*depth),0.,2.))!=layer)continue;
        float f=(j+a.x)/112.;
        float y=.50+(H-.50)*f;
        if(abs(p.y-y)>.45)continue;
        float k=y/H;
        vec2 v=p-vec2(axis(k),y);
        float tilt=atan((axis(k+.002)-axis(k-.002))/(.004*H));
        float spread=(.53+.55*b.x)*sqrt(1.-.84*f);
        float ang=tilt+sin(az)*spread+.09*(b.z-.5)+.03*sin(2.*T-5.*f+a.x);
        vec2 dir=up(ang);
        float s=dot(v,dir),r=dot(v,rightOf(dir));
        float L=(.097+.095*a.z)*(1.-.26*f*f);
        float u=clamp(s/L,0.,1.);
        float rad=(.017+.012*b.y)*(1.-.3*f*f);
        float curve=(a.y-.5)*.49;
        float off=r-curve*s*s;
        float width=rad*pow(max(.0,4.*u*(1.-u)),.68)*(1.48-.88*u);
        float d=max(abs(off)-width,abs(s-.5*L)-.5*L);
        float light=.24+.76*smoothstep(-.1,1.,-sin(az));
        float aa=px*(1.03+.54*(1.-depth));
        // Contact shade cast onto the bract below.
        c*=1.-.59*cover(d-.003,.008)*(1.-u*u);
        if(d<aa){
            float z=off/max(width,.0001);
            float seam=z+.19+.13*sin(5.*u+a.x);
            float vein=z*12.+1.8*u+2.*a.z;
            float flutes=.13*sin(vein)+.065*sin(2.3*vein)*smoothstep(4.*px,11.*px,width)+.075*sin(30.*z+3.*u)*smoothstep(5.*px,13.*px,width);
            float occ=.08+.92*smoothstep(.12,.92,u);
            vec3 pig=mix(vec3(.11,.014,.007),vec3(.95,.427,.052),a.x);
            vec3 shell=pig*occ*(.41+.39*depth+.3*light)*max(.1,.79-.44*z+flutes);
            shell*=1.-.63*bell(seam*6.);
            shell+=vec3(.98,.57,.143)*light*occ*(.61*bell((seam+.16)*9.)+1.94*bell((z+.86)*8.)+.44*bell((z-.92)*13.));
            shell+=vec3(.54,.78,.86)*(.042+.12*b.x)*bell((z-.49+.13*sin(6.*u))*5.)*occ;
            c=mix(c,shell,cover(d,aa));
        }
        if(s<.035||s>.43||abs(off)>.31)continue;
        for(int m=-2;m<=2;m++){
            float n=float(m);
            vec3 rand=hash32(vec2(j,110.+n));
            float len=(L*(1.25+.81*rand.x)+.03)*(.59+.41*smoothstep(0.,.31,f));
            float bend=.63*n+.45*(rand.z-.5)+.12*sin(T+f*7.);
            float strand=off-bend*s*(s-.061)-.004*n;
            float thick=(.00068+.0012*rand.y)*(1.-smoothstep(.07,len,s));
            float glint=bell((s-.12-.14*rand.z+.025*sin(T))*27.);
            vec3 fiber=vec3(1.,.56,.159)*(.045+light*(.82+4.2*glint)*(.45+rand.z));
            float opacity=clamp(thick/aa,0.,1.)*cover(abs(strand)-max(thick,aa*.66),aa);
            c=mix(c,fiber,opacity*smoothstep(.035,.095,s));
            if(i==58 && m==2){
                // A heavier bead hangs beneath a long bristle in the focal plane.
                float anchor=.63*len;
                float along=bend*anchor*(anchor-.061)+.004*n+curve*anchor*anchor;
                vec2 drop=v-dir*anchor-rightOf(dir)*along;
                vec2 gravity=normalize(vec2(.758+.085*sin(T-.7),-.652));
                float support=cover(abs(strand)-.0018,px)*smoothstep(.06,.11,s)*(1.-smoothstep(anchor,anchor+.019,s));
                c=mix(c,vec3(.78,.39,.09),support);
                drop-=.013*gravity;
                drop+=gravity*.004*bell(length(drop+.013*gravity)*94.);
                dew(c,drop,.019,.89);
            }
            if(rand.y>.93&&depth>.1&&f>.13){
                float at=L*(.92+.32*rand.x);
                float size=.004+.014*rand.z*rand.z;
                float side=bend*at*(at-.061)+.004*n+curve*at*at;
                dew(c,v-dir*at-rightOf(dir)*(side+.55*size),size,light);
            }
        }
    }
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    px=1./iResolution.y;
    T=6.2831853*fract(iTime/3.);
    vec2 p=(fragCoord-vec2(.5*iResolution.x,0.))*px;
    vec3 c=field(p);
    vec2 v=p+vec2(.87,.18);
    vec2 dir=up(.86);
    spike(c,vec2(dot(v,rightOf(dir)),dot(v,dir)));
    c*=1.28-.87*dot(p-vec2(0.,.5),p-vec2(0.,.5));
    fragColor=vec4(linearToSrgb(c/(.66+c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
