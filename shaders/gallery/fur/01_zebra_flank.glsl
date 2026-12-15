#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-01-zebra-flank
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 01 · zebraFlank — Plains zebra (Equus quagga) mid-flank coat
// =============================================================================
// Anatomical grounding:
//   - Species / region: Plains zebra (Equus quagga), mid-flank over barrel/ribs.
//   - Primary sources:
//     * Cobb & Cobb (2019), "Do zebra stripes influence thermoregulation?",
//       J. Nat. Hist. https://doi.org/10.1080/00222933.2019.1607600
//       (short ~5-10 mm flat-lying flank pelage; differential black/white hair
//       micro-elevation & cuticle luster).
//     * Caro (2016), "Zebra Stripes", Univ. Chicago Press
//       https://doi.org/10.7208/chicago/9780226411156.001.0001
//       (vertical-to-oblique flank stripe tapering and follicle-level pigment).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Kajiya & Kay (1989), SIGGRAPH https://doi.org/10.1145/74333.74361
//
// Approximation: cropped barrel. Resolved shafts stand for small bundles.
// A moving area key inspects the stationary coat once every three seconds.
precision highp int;
uniform int uCamMode;
uniform float uOpen;
// Explicit entry points:
//   FurSpec furSpecDefault()
//   float   furBaseSDF(vec3 p, FurSpec s)
//   float   furOuterBound(vec3 p, FurSpec s)
//   vec3    furFlowDir(vec3 p, vec3 n, FurSpec s)
//   vec4    furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
//                     out vec3 tangent, out vec3 albedo, out float rough, out int compId)
//   vec3    furShadeFibre(vec3 T, vec3 N, vec3 L, vec3 V, vec3 albedo,
//                         float rough, float shadow, float scatter, int compId)
//   vec3    furRender(vec3 ro, vec3 rd, FurSpec s)
//
// Supported uniform controls:
//   uResolution (vec2), uCamPos/uCamTarget (vec3), uCamFov (float, deg)
//   uLightMode (int)    0=Hero studio, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode (int)    0=Natural stripes, 1=Neutral grayscale, 2=Uniform coat test
//   uDensity (float)    [0.35, 2.0] default 1.0
//   uLength (float)     [0.35, 2.0] default 1.0
//   uModeParam (float)  [0.0, 1.0]  0=crisp stripes, 1=adds subtle shadow stripes
//   uSeed (float)       stable disorder seed
//   uDebugMode (int)    0=Beauty, 1=Tangent/Normal, 2=Stripe Root ID, 3=Steps
//   uBgColor (vec3)     negative = default studio backdrop
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightMode;
uniform int   uColorMode;
uniform float uDensity;
uniform float uLength;
uniform float uModeParam;
uniform float uSeed;
uniform int   uDebugMode;
uniform vec3  uBgColor;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

struct FurSpec {
    float furHeight;
    float layRatio;
    float strandFreq;
    float density;
    float beta;
    float cuticleTilt;
    float seed;
    int   colorMode;
    int   lightMode;
    float modeParam;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.furHeight   = 0.0026 * lenMul;
    s.layRatio    = 2.85;
    s.strandFreq  = 3200.0 * pow(denMul, 0.35);
    s.density     = denMul;
    s.beta        = 0.115;
    s.cuticleTilt = 0.052;
    s.seed        = uSeed;
    s.colorMode   = uColorMode;
    s.lightMode   = uLightMode;
    s.modeParam   = clamp(uModeParam, 0.0, 1.0);
    return s;
}

// ------------------------------------------------------------------ hashing & noise
float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float hash13(vec3 q) {
    q = fract(q * 0.1031);
    q += dot(q, q.zyx + 31.32);
    return fract((q.x + q.y) * q.z);
}
vec3 hash33(vec3 q) {
    q = fract(q * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
            mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
        mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
            mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y),
        f.z);
}
float fbm3(vec3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(3.1, 1.7, 5.3);
        a *= 0.5;
    }
    return s;
}

float sq(float x){return x*x;}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y)-.5;
}
float furBaseSDF(vec3 p,FurSpec s){
    vec3 q=p;
    q.y-=.025+.14*p.x*p.x;
    vec3 r=vec3(.94,.39,.355);
    float barrel=(length(q/r)-1.)*.35;
    float flank=.024*exp(-sq((p.x-.194-.36*p.y)/.092)-sq((p.y-.068)/.165));
    float x=p.x-.29*p.y+.45*p.y*p.y;
    float ribs=.0032*exp(-sq((x+.034)/.042))+.005*exp(-sq((x+.138)/.055));
    return barrel+flank-ribs*exp(-sq(p.y/.19));
}
float furOuterBound(vec3 p,FurSpec s){return furBaseSDF(p,s)-s.furHeight*1.12;}
vec3 baseNormal(vec3 p,FurSpec s){
    vec2 e=vec2(1,-1);
    return normalize(e.xyy*furBaseSDF(p+.0003*e.xyy,s)+e.yyx*furBaseSDF(p+.0003*e.yyx,s)
                   +e.yxy*furBaseSDF(p+.0003*e.yxy,s)+e.xxx*furBaseSDF(p+.0003*e.xxx,s));
}
// Signed pigment boundary in millimetres. Individual bands split below
// the spine and sweep caudally over the back of the rib cage.
float edge(vec2 p,FurSpec s){
    float y=p.y;
    float x=p.x+9.*noise2(p*.018+s.seed)+3.*noise2(p*.046)+1.2*noise2(p*.14);
    x+=.00125*y*y+.09*y-.34*y*smoothstep(5.,212.,x);
    float d=abs(x+204.+.23*y)-20.;
    d=min(d,abs(x+124.+.13*y+7.*sin(y*.017))-21.+.04*y);
    d=min(d,abs(x+40.-.06*y+6.*sin(.025*y))-(24.+.06*y));
    d=max(d,min(13.,.19*(y+6.))-abs(x+40.+.015*y+3.*sin(y*.05)));
    d=min(d,abs(x-41.+.06*y-6.*sin(y*.026))-(17.-.04*y));
    d=min(d,abs(x-119.-.17*y)-22.+.025*y);
    d=min(d,abs(x-186.-.32*y)-15.);
    d=min(d,abs(x-247.-.46*y)-16.);
    return d;
}
float maskAt(float d,FurSpec s){
    return 1.-smoothstep(-.75,.75,d)+.33*s.modeParam*exp(-sq((d-14.)/4.));
}
float zebraStripeAtRoot(vec3 p,FurSpec s){return maskAt(edge(p.xy*1000.,s),s);}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    vec3 t=vec3(1.,-.46+.3*sin(11.*p.x+5.*p.y),0.);
    return normalize(t-n*dot(n,t)+.00001*cross(n,vec3(0,1,0)));
}
vec3 pigment(float stripe,FurSpec s){
    if(s.colorMode==1)return vec3(.4);
    if(s.colorMode==2)return vec3(.36,.29,.205);
    return mix(vec3(.85,.765,.628),vec3(.021,.016,.014),stripe);
}
vec4 furSample(vec3 p,vec3 n,float h,float hNorm,FurSpec s,
               out vec3 tangent,out vec3 albedo,out float rough,out int compId){
    vec3 f=furFlowDir(p,n,s);
    float st=zebraStripeAtRoot(p-n*h-h*s.layRatio*f,s);
    tangent=normalize(f+n*(.44-.28*hNorm));
    albedo=pigment(st,s);
    rough=s.beta;
    compId=st>.5?1:0;
    return vec4(albedo,s.density*(1.-smoothstep(.45,1.,hNorm)));
}
vec3 furShadeFibre(vec3 T,vec3 N,vec3 L,vec3 V,vec3 albedo,
                   float rough,float shadow,float scatter,int compId){
    float nl=dot(N,L);
    float side=sqrt(max(0.,1.-sq(dot(T,L))));
    float spec=exp(-.5*sq((dot(T,normalize(L+V))+.035)/rough));
    vec3 sky=vec3(.095,.136,.205)*(.96+.87*N.y);
    vec3 key=vec3(1.19,1.074,.924)*max(.0,nl+.06)*shadow;
    if(uLightMode==3){
        key*=3.4;
        key+=vec3(1.,.74,.43)*.46*smoothstep(-.26,.19,nl)*scatter;
    }
    if(uLightMode==2)key*=1.76;
    return albedo*(sky+key*(.32+.68*side)+scatter*.078*max(0.,-nl))
        +key*spec*.093+vec3(.042,.055,.075)*exp(-sq((dot(T,normalize(V+vec3(.21,.95,.15))))/.23))*max(.0,N.y+.21);
}
float combY(vec2 m,FurSpec s){
    return m.y+.46*m.x+27.27*cos(.011*m.x+.005*m.y)
         +4.9*noise2(m*.028+s.seed)+.81*noise2(m*.127)
         +9.*exp(-sq((m.x-60.)/49.)-sq((m.y-24.)/32.));
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    float t=0.; int steps=0;
    for(int k=0;k<90;k++){
        steps=k; float d=furBaseSDF(ro+t*rd,s); if(t>9.)break;
        if(d<.000002)break;
        t+=.68*d;
    }
    vec3 p=ro+rd*t;
    if(t>9.||furBaseSDF(p,s)>.0001)return uBgColor.x>=0.?uBgColor:vec3(.22);
    vec3 n=baseNormal(p,s),V=-rd;
    vec2 m=p.xy*1000.;
    float phase=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(.89*cos(phase),.85+.22*sin(phase),.48+.37*sin(phase))-p*1.65+vec3(0,0,.59));
    if(s.lightMode==2)L=normalize(vec3(.95,.32,.18+.09*sin(phase)));
    if(s.lightMode==3)L=normalize(vec3(-.45+.26*cos(phase),.95,-.19));
    float d=edge(m,s);


    float len=s.furHeight*s.layRatio*1000.;
    float freq=s.strandFreq*.001;

    float slope;
    vec2 comb=vec2(m.x,0.);
    comb.y=combY(m,s);
    slope=-(combY(m+vec2(.25,0),s)-comb.y)/max(.09,combY(m+vec2(0,.25),s)-comb.y);
    float tuft=noise2(comb*vec2(.105,.41)+s.seed);
    float lift=noise2(comb*vec2(.049,.11));
    float aa=clamp(length(vec2(dFdx(comb.y),dFdy(comb.y)))*freq*.61,.09,3.);
    float st=maskAt(edge(m-.52*len*vec2(1,slope),s),s);
    float tone=.6,glint=.0,depth=0.;
    // Staggered courses. Examine adjacent lanes to carry bent tips over
    // their cell boundaries. The tip layers cover and shade the underfur.
    for(int k=0;k<7;k++){
        float layer=float(k)/7.;
        float u=comb.x/len+layer;
        float v=comb.y*freq+float(k)*39.719;
        for(int j=-1;j<=1;j++){
            float lane=floor(v)+float(j);
            float offset=hash12(vec2(lane,float(k)+s.seed));
            vec3 rnd=hash33(vec3(lane,floor(u+offset),float(k)+s.seed));
            float h=fract(u+offset);
            float across=v-lane-.5-(rnd.x-.5)*.94-(rnd.y-.5)*h*1.5+sin(h*PI)*(rnd.z-.5)*.55;
            float w=(.48-.29*h*h)*(.72+.42*rnd.z);
            float a=(1.-smoothstep(w-aa,w+aa,abs(across)))*min(1.,w/aa)*smoothstep(0.,.2,h)*(1.-smoothstep(.72+.19*rnd.y,1.,h));
            if(a<.001)continue;
            float rx=m.x-h*len;
            float ry=m.y-h*len*slope;
            float rootLane=(lane+.5+(rnd.x-.5)*.94-float(k)*39.719)/freq;
            if(abs(d)<len*2.5+3.){
                for(int z=0;z<3;z++){
                    ry+=rootLane-combY(vec2(rx,ry),s);
                }
            }
            float black=maskAt(edge(vec2(rx,ry),s)+(rnd.z-.5)*3.4,s);
            st=mix(st,black,a);
            tone=mix(tone,(.45+.89*rnd.x)*(.74+.51*h),a);
            glint=mix(glint,(rnd.y-.5)*.42,a);
            depth=mix(depth,h,a);
        }
    }
    // A sparse outer course cuts across the grain. Each shaft follows
    // its own shallow arc and casts a short offset shadow on the nap.
    float guard=0.;
    vec2 q=vec2(m.x,m.y+.28*m.x+9.*sin(.024*m.x+.012*m.y));
    float gv=q.y*freq*.39;
    float blur=clamp(fwidth(gv)*.48,.04,.7);
    for(int j=-1;j<=1;j++){
        float row=floor(gv)+float(j);
        float gu=q.x/(1.3*len)+hash12(vec2(row,s.seed));
        vec3 rnd=hash33(vec3(row,floor(gu),s.seed+85.));
        float h=fract(gu);
        float crossHair=gv-row-.5-(rnd.x-.5)*.84-(rnd.z-.5)*h*h;
        float fade=smoothstep(.04,.29,h)*(1.-smoothstep(.61,.98,h));
        float w=.117-.054*h;
        float a=(1.-smoothstep(w-blur,w+blur,abs(crossHair)))*min(1.,w/blur)*fade;
        float shade=exp(-sq((crossHair+.25*h)/(.18+blur)));
        tone*=1.-.29*shade*fade;
        float x=m.x-h*len*1.3;
        float y=m.y+.28*(m.x-x);
        for(int k=0;k<3;k++)y=(row+.5+(rnd.x-.5)*.84)/(.39*freq)-.28*x-9.*sin(.024*x+.012*y);
        st=mix(st,maskAt(edge(vec2(x,y),s),s),a);
        tone=mix(tone,.64+.87*rnd.y,a);
        guard+=a;
        slope=mix(slope,(-.28-.216*cos(.024*m.x+.012*m.y))/(1.+.108*cos(.024*m.x+.012*m.y)),a);
    }
    vec3 f=normalize(vec3(1,slope,0));
    vec3 T=normalize(f-n*dot(f,n)+n*(.33-.28*depth+glint+.24*tuft+.17*lift));
    vec3 col=furShadeFibre(T,n,L,V,pigment(st,s),s.beta,.62+.48*depth,depth+.54+guard,st>.5?1:0)*tone*(.92+.35*tuft+.21*lift);
    col+=guard*.043*max(.0,dot(n,L));
    if(uDebugMode==1)return T*.5+.5;
    if(uDebugMode==2)return mix(vec3(.2,.65,.85),vec3(.85,.25,.15),st);
    if(uDebugMode==3)return vec3(float(steps)/90.,depth,.2);
    return col;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,uResolution.y);
    vec3 ro=dot(uCamPos,uCamPos)>.0001?uCamPos:vec3(.18,.09,1.07);
    vec3 fw=normalize(uCamTarget-ro);
    vec3 rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    float fov=uCamFov>1.?uCamFov:(uCamMode==1?10.:25.);
    vec3 rd=normalize(fw+2.*tan(radians(.5*fov))*(rt*uv.x+cross(rt,fw)*uv.y));
    vec3 c=furRender(ro,rd,furSpecDefault());
    if(uDebugMode==0)c=pow(acesToneMap(max(c,vec3(0))),vec3(1./2.2));
    if(uLightMode==1||uColorMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
