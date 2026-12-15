#version 300 es
// vec2 domPolarSector(vec2 p, float id, float n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-151-domPolarSector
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
// First light • Papaver
// @render time=1.2
#define AA 3
#define BREEZE 1.0
#define EXPOSURE 1.35

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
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

// ---- shader-skills library: domain ----
// Sector index in [0, n) for domPolar.
float domPolarId(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return 0.0;
    float sector = TAU / n;
    return mod(floor(atan(p.y, p.x) / sector + 0.5), n);
}
// Rotate p into the frame of polar sector id (its center line on +X). domPolarSector(p, domPolarId(p, n), n) equals domPolar(p, n).
vec2 domPolarSector(vec2 p, float id, float n) { return rot2(-id * TAU / n) * p; }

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
float phase;
float gust(float s){return BREEZE*(sin(phase+s)+.24*sin(2.*phase-s));}
float sqrF(float x){return x*x;}
float bellF(float x){return exp(-x*x);}

// Out-of-focus stems and stray glints beyond the plane of focus.
vec3 hedge(vec2 p){
    p+=vec2(.025*gust(.2),.012*gust(2.));
    float a=valueNoise(p*1.8+4.)+.34*valueNoise(p*4.);
    vec3 c=mix(vec3(.001,.004,.006),vec3(.058,.121,.079),a*a*.48);
    for(int i=0;i<14;i++){
        vec2 h=hash22(vec2(float(i),9.));
        float x=p.x+(h.x-.5)*4. + (.5-h.y)*p.y+.07*p.y*p.y+.044*gust(h.x*5.);
        c=mix(c,vec3(.007,.023,.015)*(.4+6.*h.y),.59*bellF(x/(.056+.13*h.x)));
    }
    c+=vec3(.32,.018,.006)*bellF(length((p-vec2(1.52,.35))*vec2(2.,3.6)));
    for(int i=0;i<43;i++){
        vec2 h=hash22(vec2(float(i),17.));
        float radius=.045+.18*hash12(h*24.);
        float d=length(p-(h-.5)*vec2(4.,2.4))/radius;
        c+=vec3(.24,.20,.11)*pow(h.y,4.)*(.63+.18*bellF((d-.84)*6.))*(1.-smoothstep(.54,1.31,d));
    }
    return c*(.37+.68*smoothstep(-.7,1.,p.y-.43*p.x));
}

// A buckled membrane. Long pleats bifurcate into shorter creases at the lip.
float pleat(vec2 st,float seed){
    float x=st.x,y=st.y+seed;
    float w=y+.085*sin(5.*x+seed)+.026*sin(9.*y+x*4.);
    float broad=valueNoise(vec2(w*5.,x*2.));
    float narrow=valueNoise(vec2(17.*w+1.8*broad,x*4.));
    float crimp=valueNoise(vec2(y*43.+1.8*narrow,x*8.));
    return .24*sqrF(x-.21)+.15*st.y*st.y+x*(.24*broad+.067*narrow+.018*crimp);
}
vec3 silk(vec3 under,vec2 q,vec2 sun,float s,float row){
    if(q.x<.012)return under;
    float r=length(q);
    float sway=gust(s);
    float a=atan(q.y,q.x)+.12*r*sway+.047*sin(5.*r+s);
    float v=a+s;
    float rim=1.045-.136*row+.053*cos(s*7.)+.03*sway
        +.041*sin(7.*v)+.018*sin(19.*v+s)+.018*(valueNoise(vec2(76.*v,s))-.5);
    float side=abs(a)-1.36+.39*r+.09*sin(r*9.+s);
    float outer=r-rim;
    // Smooth the corners at the junction of the flank and the distal edge.
    float d=max(outer,side)+.052*sqrF(max(0.,1.-abs(outer-side)/.208));
    if(d>.14)return under;
    if(d>0.){
        if(row>.5)under*=1.-.55*bellF(d/.078);
        return under;
    }
    vec2 st=vec2(r,a);
    float e=.004;
    float z=pleat(st,s);
    vec2 grad=(vec2(pleat(st+vec2(e,0),s),pleat(st+vec2(0,e),s))-z)/e;
    vec2 axis=q/r;
    vec2 crossAxis=vec2(-axis.y,axis.x);
    float grain=valueNoise(vec2(172.*v+2.*sin(8.*v+5.*r),r*21.));
    float strand=valueNoise(vec2(71.*v+4.*z,7.*r));
    grad.y+=.34*(grain-.5);
    grad.x+=.82*bellF(d/.018)*sin(16.*v);
    vec3 n=normalize(vec3(-axis*grad.x-crossAxis*grad.y/r,1.));
    vec3 l=normalize(vec3(sun,.44));
    float key=dot(l,n);
    float trans=.22+.74*smoothstep(.26,1.18,r)+.59*bellF(d/.036);
    float depth=smoothstep(.21,.96,r+.22*(z-.25));
    float shadow=mix(.17+.83*smoothstep(.74,1.085,r),1.,row);
    float fleck=valueNoise(st*vec2(97.,213.)+s);
    float blot=smoothstep(.32,.38,r+.057*strand+.042*sin(7.*v)+.02*grain);
    vec3 dye=mix(vec3(.009,.002,.008),mix(vec3(.4,.001,.009),vec3(1.,.052,.008),depth),blot);
    vec3 c=dye*(.13+1.16*max(key,0.)+trans*vec3(.92,.33,.21))
          *(.29+depth)*(.66+.43*strand+.22*grain+.11*fleck);
    float gloss=pow(max(0.,dot(n,normalize(l+vec3(0,0,1)))),16.);
    c+=vec3(.14,.086,.072)*gloss*(.21+fleck)*(.25+depth);
    c+=vec3(.13,.039,.014)*bellF(d/.005)*(.4+grain);
    // Raking sunlight dies away across the near wall of the cup.
    float back=dot(axis,sun);
    c*=mix(vec3(.46,.24,.29),vec3(1.42,1.24,1.02),smoothstep(-.96,.89,back+.32*(strand-.5)));
    return c*shadow;
}

// Projected bent filaments, paired pollen sacs and grains.
vec3 stamens(vec3 c,vec2 p,float row){
    float count=43.-4.*row;
    float turn=row*1.81;
    vec2 u=rot2(turn)*p;
    // Three ordered candidates keep wide tips continuous across sector edges.
    float center=domPolarId(u,count);
    for(int i=0;i<3;i++){
        float id=mod(center+float(i)-1.,count);
        vec2 h=hash22(vec2(id,row+3.));
        vec2 q=domPolarSector(u,id,count);
        float reach=.345-.057*row+.079*h.x+.008*gust(id);
        float f=clamp((q.x-.077)/(reach-.077),0.,1.);
        q.y-=f*((h.y-.5)*.026+.009*gust(id*.37)+.039*(1.-f)*(h.x-.5));
        vec2 l=domPolarSector(rot2(turn)*vec2(-.8,.6),id,count);
        float width=.004+.003*h.x;
        float dist=length(q-vec2(clamp(q.x,.077,reach),0.));
        c*=1.-.48*bellF(dist/.013);
        float sheen=bellF((q.y-.003*l.y)/.002);
        c=mix(c,vec3(.042,.018,.033)+vec3(.22,.17,.16)*sheen*(.2+f),
              1.-smoothstep(width-.001,width+.001,dist));
        float tilt=1.9*(h.y-.5)+.2*gust(id);
        vec2 tip=rot2(tilt)*(q-vec2(reach,0.));
        l=rot2(tilt)*l;
        vec2 b=tip;
        b.x-=clamp(b.x,-.013,.013);
        float edge=length(b);
        c*=1.-.73*bellF(edge/.021);
        if(edge<.017){
            float pollen=valueNoise(tip*163.+id);
            b.y-=.004*sign(b.y);
            float radius=.009+.003*(pollen-.5);
            if(length(b)<radius){
                vec3 n=vec3(b/radius,sqrt(max(0.,1.-dot(b,b)/(radius*radius))));
                float light=max(0.,dot(n,vec3(l,.65)));
                vec3 pod=vec3(.061,.038,.064)*(.24+light)+.13*pow(max(0.,dot(n,vec3(.6*l,.8))),7.);
                c=mix(pod,vec3(.85,.39,.046)*(.28+light),smoothstep(.49,.85,pollen));
            }
        }
    }
    return c;
}

vec3 capsule(vec3 c,vec2 p){
    float r=length(p);
    vec2 q=domPolarSector(p,domPolarId(p,13.),13.);
    float flute=cos(13.*atan(q.y,max(.00001,q.x)));
    float R=.152+.006*flute;
    c*=1.-.84*bellF(r/.176);
    if(r<R){
        vec3 n=normalize(vec3(p,sqrt(max(0.,R*R-r*r))));
        float light=max(0.,dot(n,vec3(-.72,.49,.51)));
        float skin=valueNoise(p*185.);
        c=vec3(.34,.43,.116)*(.16+light)*(.72+.28*flute)*(.68+.57*skin);
        vec2 top=p-vec2(-.008,.033);
        q=domPolarSector(top,domPolarId(top,13.),13.);
        float d=length(q-vec2(clamp(q.x,0.,.094),0.));
        c*=1.-.86*bellF(d/.024);
        if(d<.014){
            float hairs=valueNoise(top*vec2(286.,316.));
            float ridge=sqrt(max(0.,1.-sqrF(d/.014)));
            float moss=.32+.68*smoothstep(.0,.036,length(top));
            c=vec3(.67,.39,.057)*(.36+.84*hairs)*(.24+ridge)*moss*(.35+light);
        }
    }
    return c;
}

// Spherical caps on the near petal. Sample the underlying membrane
// again through a compressed footprint. Sky reflection grows at grazing angles.
vec3 bead(vec3 c,vec2 p,vec2 site,float size){
    // Invert the angular displacement in silk so the contact patch rides its vein.
    site=rot2(-.12*length(site)*gust(4.))*site;
    vec2 t=(p-site)*vec2(1.,.78)/size;
    float r=length(t);
    if(r>2.4)return c;
    vec2 sun=vec2(-.86,.51);
    float shadow=length(t+.54*sun);
    c*=1.-.74*bellF(shadow*.98);
    c+=vec3(1.,.31,.053)*.53*bellF(length(t+1.12*sun)*3.);
    if(r>=1.)return c;
    vec3 n=vec3(t,sqrt(max(0.,1.-r*r)));
    vec2 turnP=rot2(1.27)*(site+size*t*(.57+.33*r*r));
    vec3 bed=silk(c,domPolarSector(turnP,0.,3.),domPolarSector(rot2(1.27)*sun,0.,3.),4.,1.);
    float F=.021+.979*pow(1.-n.z,5.);
    vec3 sky=mix(vec3(.073,.012,.006),vec3(.87,1.1,1.24),smoothstep(.0,.38,n.y));
    vec3 refracted=bed*(.39+.56*n.z+.96*bellF(length(t+.62*sun)*2.8));
    vec3 wet=mix(refracted,sky,F);
    wet+=vec3(1.,.66,.33)*1.35*bellF(length(t+.72*sun)*5.);
    wet+=vec3(1.,.97,.91)*(8.*bellF(length((t-.57*sun)*vec2(5.,9.)))+.35*bellF(length(t-.48*sun)*3.));
    return wet;
}

vec3 bloom(vec2 uv){
    vec3 c=hedge(uv);
    vec2 p=uv+vec2(.115-.065*gust(0.),.014-.019*gust(1.));
    float stalk=p.x+.55*p.y-.28*p.y*p.y-.034*p.y*gust(0.);
    if(p.y<0.){
        float green=bellF((stalk+.024)/.036);
        vec3 stem=mix(vec3(.009,.024,.007),vec3(.22,.31,.061),green);
        c=mix(c,stem*smoothstep(.34,1.24,-p.y),1.-smoothstep(.023,.097,abs(stalk)));
    }
    p=rot2(.24+.036*gust(.6))*p;
    p.y*=1.42+.032*gust(.8);
    if(length(p)>1.28)return c;
    for(int j=0;j<2;j++){
        float row=float(j);
        float turn=.24+row*1.03;
        vec2 u=rot2(turn)*p;
        for(int k=0;k<3;k++){
            float id=float(k);
            vec2 q=domPolarSector(u,id,3.);
            vec2 l=domPolarSector(rot2(turn)*vec2(-.86,.51),id,3.);
            c=silk(c,q,l,1.+id+3.*row,row);
        }
    }
    c=bead(c,p,vec2(.462,-.474),.057);
    c=bead(c,p,vec2(.566,-.417),.024);
    c=bead(c,p,vec2(.39,-.593),.015);
    c=bead(c,p,vec2(.349,-.604),.009);
    if(length(p)<.65){
        c*=.085+.915*smoothstep(.29,.62,length(p));
        vec2 core=p-vec2(.006*gust(-.8),.063);
        for(int j=0;j<4;j++)c=stamens(c,core,float(j));
        c=capsule(c,core-vec2(0.,.033));
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TAU*fract(iTime/3.);
    vec3 col=vec3(0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        col+=tonemapAgX(bloom(uv)*EXPOSURE);
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
