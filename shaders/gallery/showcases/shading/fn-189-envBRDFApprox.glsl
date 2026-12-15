#version 300 es
// vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-189-envBRDFApprox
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
// Understory | jewel beetle sensing a clearing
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

// ---- shader-skills library: shading ----
// Split-sum environment specular without a lookup texture (Karis 2014, after Lazarov). Multiply by the sky or environment color in the reflection direction.
vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) {
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    return f0 * ab.x + ab.y;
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
const float coat=.152;
float phase;
vec3 canopy(vec3 r,float rough){
    float w=.005+rough*rough*.51;
    vec3 key=normalize(vec3(-.31+.61*sin(phase),.68+.21*cos(phase),.84));
    vec3 rim=normalize(vec3(.35,-.9,.23));
    vec3 c=mix(vec3(.12,.18,.028),vec3(.27,.39,.52),smoothstep(-.6,.8,r.z));
    // The canopy splits the sky into long, softly filtered apertures.
    float wind=r.x+.11*sin(phase)+.15*r.y;
    float gap=.58+.36*cos(13.*wind+3.*r.z)+.19*sin(32.*wind+4.*r.y);
    c*=.52+.54*gap;
    c+=vec3(.86,1.,1.17)*exp((dot(r,key)-1.)/w)*.26/w*(.25+.92*gap);
    c+=vec3(2.,1.25,.48)*exp((dot(r,rim)-1.)/(w+.022))*.19/(w+.022);
    c+=vec3(.56,.78,1.)*exp((dot(r,vec3(-.932,-.15,.326))-1.)/(w+.051))*2.;
    c+=vec3(2.6,3.,3.1)*exp(-abs(r.y-.82+.07*sin(phase))*21.)*smoothstep(-.32,.12,r.z);
    vec3 glint=normalize(vec3(-.65+.11*sin(phase),.61,.47));
    c+=vec3(6.,5.8,5.2)*exp((min(dot(r,glint),1.)-1.)/(.002+.1*rough*rough))
       *(.031/(rough*rough+.003));
    return c;
}
vec3 shine(vec3 n,vec3 f0,float rough){
    vec3 r=reflect(vec3(0,0,-1),n);
    return canopy(r,rough)*envBRDFApprox(f0,max(n.z,0.),rough);
}
float shadow;
float flank;
float top;
vec3 normal;
float kind;
float band;
void limb(vec2 p, vec3 a,vec3 b,float ra,float rb,float id){
    vec2 v=b.xy-a.xy;
    float t=clamp(dot(p-a.xy,v)/dot(v,v),0.,1.);
    vec3 c=mix(a,b,t);
    vec2 d=p-c.xy;
    float rad=mix(ra,rb,t);
    vec2 offset=p-a.xy+a.z*vec2(-.23,.44*flank);
    vec2 sv=v+(b.z-a.z)*vec2(-.23,.44*flank);
    float u=clamp(dot(offset,sv)/dot(sv,sv),0.,1.);
    float away=length(offset-sv*u);
    float height=mix(a.z,b.z,u);
    float blur=mix(ra,rb,u)+height*.91+.014;
    float depth=.82*mix(ra,rb,u)/(.54*blur+.009);
    shadow=min(shadow,1.-min(.83,depth)*(1.-smoothstep(0.,blur,away)));
    float h=rad*rad-dot(d,d);
    if(h<=0.)return;
    float z=sqrt(h);
    if(c.z+z>top){
        top=c.z+z;
        normal=normalize(vec3(d,z));
        kind=id;
        band=t;
    }
}
void anatomy(vec2 p){
    float side=sign(p.y);
    p.y=abs(p.y);
    for(int i=0;i<3;i++){
        float s=float(i)-1.;
        vec3 a=vec3(.19+s*.32,.21,.14);
        vec3 b=vec3(a.x+.21*s-.052,.572-.094*abs(s)+.038*side,.152);
        vec3 c=vec3(b.x+.225*s-.086,.703-.128*abs(s),.028);
        vec3 mid=mix(a,b,.66);
        limb(p,a,mid,.032,.057,1.);
        limb(p,mid,b,.057,.031,1.);
        limb(p,b,c,.016,.028,1.);
        for(int j=1;j<5;j++){
            vec3 k=mix(b,c,float(j)*.19);
            limb(p,k,k+vec3(.046*s-.018,.043,0),.011,.001,2.);
        }
        for(int j=0;j<5;j++){
            float u=float(j)*.25;
            vec3 e=c+vec3(.042*s-.016+.022*u,.032-.018*abs(s),-.003);
            limb(p,c,e,.012-.005*u,.018-.008*u,2.);
            c=e;
        }
        for(int j=-1;j<=1;j+=2)
            limb(p,c,c+vec3(.036*s+.02*float(j),.026-.02*float(j)*s,-.009),.008,.001,1.);
    }
    limb(p,vec3(.843,.089,.14),vec3(.958,.075,.116),.047,.031,1.);
    limb(p,vec3(.958,.075,.116),vec3(1.005,.015,.124),.031,.004,1.);
    vec3 a=vec3(.77,.12,.17);
    float bend=.15*sin(phase+side);
    for(int i=0;i<10;i++){
        float t=float(i)*.1;
        float angle=.94-t*1.15+bend+.08*sin(phase-3.*t);
        vec3 b=a+vec3(.063*cos(angle),.063*sin(angle),.014);
        limb(p,a,b,.009+.005*t,.015+.008*t,2.);
        a=b;
    }
}
void plate(vec2 p,vec2 ctr,vec2 size,float base,float height,float id){
    vec2 q=(p-ctr)/size;
    float h=1.-dot(q,q);
    if(h<=0.)return;
    float z=sqrt(h);
    if(id==4. && p.x<.174-.39*p.y*p.y)return;
    if(base+height*z>top){
        normal=normalize(vec3(q*height/size,z));
        top=base+height*z;
        kind=id;
        band=z;
    }
}
// A shallow-focus patch of forest beyond the leaf edge.
vec3 grove(vec2 p){
    vec3 c=vec3(.015,.041,.039)+vec3(.07,.135,.12)*valueNoise(3.*p);
    for(int i=0;i<41;i++){
        vec2 h=hash22(vec2(i,23));
        vec2 d=p-(h-.5)*vec2(4.,2.6);
        float r=.05+.22*hash12(vec2(i,12));
        c+=mix(vec3(.025,.092,.07),vec3(.27,.26,.11),h.x*h.x)*
            (1.-smoothstep(r-.092,r+.064,length(d)))*(.08+.58*h.y);
    }
    return c;
}
float rib(vec2 p){
    return p.y+.038-.17*p.x+.032*p.x*p.x;
}
float venation(vec2 p){
    float y=rib(p);
    vec2 q=vec2(p.x-abs(y)*(.71+.46*abs(y)),y);
    q.x+=.044*valueNoise(6.*p);
    float secondary=abs(fract(q.x*2.13+.5)-.5);
    float tertiary=abs(fract(10.*q.y-2.9*q.x+.44*valueNoise(p*17.))-.5);
    return .9*exp(-y*y*670.)+.39*exp(-secondary*29.)+.113*exp(-tertiary*18.);
}
vec3 leaf(vec2 p,float occ){
    float y=rib(p);
    float edge=abs(y)-1.073+.076*p.x*p.x+.027*valueNoise(p*12.);
    if(edge>.021)return grove(p);
    float vein=venation(p);
    vec2 grad=vec2(venation(p+vec2(.003,0)),venation(p+vec2(0,.003)))-vein;
    vec3 cell=valueNoiseD(p*114.);
    vec3 n=normalize(vec3(-2.1*grad+.044*cell.yz,1.));
    float m=.49*valueNoise(p*4.)+.28*valueNoise(p*13.)+.13*valueNoise(p*37.)+.1*cell.x;
    float sun=.36+.84*smoothstep(.26,.75,valueNoise(2.65*p+.09*vec2(sin(phase),cos(phase))));
    vec3 dye=mix(vec3(.012,.052,.036),vec3(.166,.275,.064),m*m+vein*.43);
    vec3 c=dye*sun*(.94+.7*n.y+.38*vein+.25*(cell.x-.5))+shine(n,vec3(.024),.46)*.45;
    c*=shadow*mix(.045,1.,occ);
    return mix(c,grove(p),smoothstep(-.016,.021,edge));
}
// Spherical cap with a compressed inverted view of the leaf, rim and caustic.
vec3 dew(vec3 c,vec2 p,vec2 center,float radius){
    vec2 q=(p-center)/radius;
    float d=length(q);
    if(d>2.)return c;
    float shadowDistance=length(q-vec2(.21,-.32));
    c*=.48+.52*smoothstep(.64,1.52,shadowDistance);
    c+=vec3(.26,.33,.077)*exp(-16.*pow(length(q-vec2(.17,-.81)),2.));
    if(d>=1.)return c;
    vec3 n=vec3(.98*q,sqrt(1.-.9604*d*d));
    vec3 inner=leaf(center-.55*radius*q,1.)*(.63-.44*q.y);
    inner+=vec3(.32,.52,.1)*exp(-9.*pow(length(q-vec2(.26,-.58)),2.));
    return inner*(1.-.82*d*d*d)+shine(n,vec3(.021),.075);
}
vec3 scene(vec2 uv){
    vec2 p=mat2(.969,-.247,.247,.969)*uv*1.114+vec2(.071,0.);
    top=0.;shadow=1.;kind=0.;band=0.;normal=vec3(0,0,1);
    flank=sign(p.y);
    anatomy(p);
    normal.y*=sign(p.y);
    plate(p,vec2(-.29,0),vec2(.74,.424),.145,.345,3.);
    plate(p,vec2(.423,0),vec2(.34,.37),.15,.31,4.);
    plate(p,vec2(.733,0),vec2(.201,.235),.141,.205,5.);
    plate(p,vec2(.766,.19*sign(p.y)),vec2(.094,.071),.208,.106,6.);
    float occ=smoothstep(.68,1.23,length((p+vec2(.03,.103))/vec2(1.,.48)));
    vec3 col=vec3(0.);
    if(kind==0.){
        col=leaf(p,occ);
        col=dew(col,p,vec2(-1.24,.352),.115);
        col=dew(col,p,vec2(-1.38,.191),.044);
        col=dew(col,p,vec2(-1.14,.54),.031);
        col=dew(col,p,vec2(1.19,-.523),.078);
        col=dew(col,p,vec2(1.32,-.574),.025);
        col=dew(col,p,vec2(-.36,.658),.049);
        col=dew(col,p,vec2(-.449,.702),.017);
    }
    vec3 n=normal;
    if(kind>0.){
        vec3 f=vec3(.036,.045,.05);
        float r=.26;
        if(kind==3. || kind==4. || kind==5.){
            float y=abs(p.y);
            float edge=band;
            // Raised lip around the collar and a recessed triangular scutellum.
            float collar=length((p-vec2(.423,0))/vec2(.34,.37));
            float joint=p.x-.174+.39*y*y;
            float shield=max(length(vec2(p.y,.015))*1.12-(p.x-.083),joint);
            float lip=kind==4.?min(joint,(1.-collar)*.34):0.;
            float seam=1.;
            float ridge=0.;
            float pit=0.;
            float gold=0.;
            float v=0.;
            if(kind==3.){
                float u=(p.x+.29)/.74;
                float width=sqrt(max(.08,1.-u*u*.91));
                v=y/width;
                float lane=v*20.;
                float fLane=fract(lane+.5)-.5;
                vec2 pore=vec2(fLane,(fract(p.x*36.+.42*floor(lane+.5))-.5)*.6);
                pit=exp(-dot(pore,pore)*74.)*smoothstep(.014,.05,v);
                ridge=.054*sin(6.2831853*lane)+pit*1.2*fLane;
                gold=.83*smoothstep(.262,.375,v)+.32*exp(-abs(v-.026)*148.);
                seam=smoothstep(.002,.014,y);
                ridge-=.41*(1.-seam);
                ridge+=.16*exp(-abs(y-.016)*186.);
            }
            vec3 pores=valueNoiseD(p*165.);
            vec3 grain=valueNoiseD(p*vec2(46,310));
            n=normalize(n+vec3(.033*pores.yz+.019*grain.yz+vec2(0,sign(p.y)*ridge),0));
            float hue=clamp(.11+gold+.68*(1.-n.z)+.22*valueNoise(p*11.),0.,1.);
            f=mix(vec3(.018,.267,.281),vec3(.12,.42,.061),smoothstep(.2,.57,hue));
            f=mix(f,vec3(.78,.27,.029),smoothstep(.56,.93,hue));
            if(kind==4.)f=mix(vec3(.016,.19,.138),vec3(.69,.29,.04),smoothstep(.61,.89,abs(p.y)/.37));
            if(kind==5.)f*=.27;
            r=coat+.062*pores.x+.12*pit;
            f*=seam*smoothstep(.02,.29,edge)*(.63+.53*pores.x)*(1.-.76*pit);
            if(kind==3.){
                f*=.18+.82*smoothstep(.0,.072,-joint);
                if(shield<.006){
                    f=mix(vec3(.065,.215,.153)*(.58+.84*pores.x),vec3(.007),smoothstep(-.017,.003,shield));
                    n=normalize(vec3(3.*(p.x-.164),6.2*p.y,.94)+.064*pores);
                }
            }
            if(kind==4.){
                float trim=exp(-abs(lip-.016)*165.);
                n=normalize(n+vec3(-.26*trim,sign(p.y)*.12*trim,0));
                f=mix(f,vec3(.41,.21,.054),trim*.72)*(.09+.91*smoothstep(.0,.017,lip));
            }
            if(kind==5.)f*=.22+.78*smoothstep(.96,1.1,collar);
        }
        if(kind<3.){
            f=vec3(.101,.096,.064)*(.51+.62*valueNoise(p*202.));
            if(kind==2.)f*=.78+.21*cos(6.28*band);
        }
        if(kind==6.){
            r=.135;
            n=normalize(n+vec3(.046*valueNoiseD(p*204.).yz,0));
        }
        col=shine(n,f,r)+.014*f;
        if(kind<3.)col*=mix(.33,1.,occ);
    }
#if DEBUG_MODE == 2
    return n*.5+.5;
#endif
    return col*1.75*exp(-.38*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(float(i%2),float(i/2))*.5-.25;
        vec2 uv=(2.*(fragCoord+jitter)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgXPunchy(scene(uv));
    }
    fragColor=vec4(linearToSrgb(.25*sum)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
