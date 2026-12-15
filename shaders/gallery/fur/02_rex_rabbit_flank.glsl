#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-02-rex-rabbit-flank
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode;

// =============================================================================
// 02 · rexRabbitFlank — Rex rabbit (Oryctolagus cuniculus) velvet-plush flank
// =============================================================================
// Anatomical grounding:
//   - Species / region: Domestic Rex rabbit (Oryctolagus cuniculus, Castor Rex),
//     mid-flank / haunch.
//   - Primary sources:
//     * Diribarne et al. (2011), "A Deletion in Exon 9 of the LIPH Gene Is
//       Responsible for the Rex Hair Coat Phenotype in Rabbits", PLoS ONE
//       https://doi.org/10.1371/journal.pone.0019281
//       (LIPH mutation shortens guard hairs to match underfur length ~13-16 mm).
//     * Diribarne et al. (2012), "LIPH Expression in Skin and Hair Follicles of
//       Normal Coat and Rex Rabbits", PLoS ONE
//       https://doi.org/10.1371/journal.pone.0030073
//       (upright follicle implantation angle ~78-88 deg, dense fine fibres,
//       uniform plush pile height).
//   - Rendering references:
//     * Kajiya & Kay (1989), SIGGRAPH https://doi.org/10.1145/74333.74361
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//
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
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov
//   uLightMode (0=Hero, 1=Neutral, 2=Grazing, 3=Backlight)
//   uColorMode (0=Castor Rex agouti, 1=Neutral grayscale, 2=Uniform velvet test)
//   uDensity [0.35, 2.0], uLength [0.35, 2.0], uModeParam [0, 1] (pile break),
//   uSeed, uDebugMode (0=Beauty, 1=Tangent, 2=Tuft ID, 3=Steps), uBgColor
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

const float PI = 3.14159265359;

struct FurSpec {
    float furHeight;
    float pileBreak;
    float density;
    float beta;
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.furHeight  = 0.072 * lenMul;     // thicker upright plush pile than zebra
    s.pileBreak  = 0.35 + 0.55 * clamp(uModeParam, 0.0, 1.0);
    s.density    = denMul;
    s.beta       = 0.34;               // soft, broad powdery velvet roughness
    s.seed       = uSeed;
    s.colorMode  = uColorMode;
    s.lightMode  = uLightMode;
    return s;
}

// ------------------------------------------------------------------ 3D hashing & Voronoi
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
        mix(mix(hash13(i), hash13(i + vec3(1,0,0)), f.x),
            mix(hash13(i + vec3(0,1,0)), hash13(i + vec3(1,1,0)), f.x), f.y),
        mix(mix(hash13(i + vec3(0,0,1)), hash13(i + vec3(1,0,1)), f.x),
            mix(hash13(i + vec3(0,1,1)), hash13(i + vec3(1,1,1)), f.x), f.y),
        f.z);
}

// Curved lumbar region, muscular thigh and the softer abdominal fold.
float blend(float a,float b,float k){
 float f=max(k-abs(a-b),0.);
 return min(a,b)-f*f*.25/k;
}
float egg(vec3 p,vec3 r){
 vec3 q=p/r;
 float d=length(q);
 return (d-1.)*d/max(.001,length(q/r));
}
float furBaseSDF(vec3 p,FurSpec s){
 float rump=egg(p-vec3(-.31,.03,0),vec3(.72,.62,.625));
 float body=egg(p-vec3(.72,-.045,0),vec3(1.15,.575,.565));
 vec3 q=p-vec3(-.275,-.111,0);
 q.x+=.39*q.y;
 float thigh=egg(q,vec3(.49,.498,.705));
 return blend(blend(rump,body,.19),thigh,.105);
}
float furOuterBound(vec3 p, FurSpec s) {
    return furBaseSDF(p, s) - s.furHeight * 1.10;
}

vec3 baseNormal(vec3 p, FurSpec s) {
    vec2 e = vec2(1.5e-3, -1.5e-3);
    return normalize(
        e.xyy * furBaseSDF(p + e.xyy, s) +
        e.yyx * furBaseSDF(p + e.yyx, s) +
        e.yxy * furBaseSDF(p + e.yxy, s) +
        e.xxx * furBaseSDF(p + e.xxx, s)
    );
}


vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
 vec3 drift=vec3(-.155,-.11-.08*sin(5.*p.x+3.*p.y),0);
 return normalize(n+drift-n*dot(n,drift));
}
// Resolve a field of follicle bundles on the curved skin, with a slow
// change of lay across the fold and finer, locally correlated bends.
vec4 furSample(vec3 p,vec3 n,float h,float hNorm,FurSpec s,
 out vec3 tangent,out vec3 albedo,out float rough,out int compId){
 vec3 root=p-h*furFlowDir(p,n,s);
 vec3 r=root+s.seed;
 vec3 bend=vec3(vnoise3(r*10.),vnoise3(r*12.+17.),vnoise3(r*11.+32.))-.5;
 bend-=n*dot(bend,n);
 bend*=.26+s.pileBreak*.31;
 vec3 q=root-h*bend;
 float lock=vnoise3(q*74.);
 q+=(lock-.5)*vec3(.002,.001,-.002)*hNorm;
 float clump=vnoise3(q*49.);
 float part=vnoise3(q*23.+clump*.45);
 tangent=normalize(furFlowDir(p,n,s)+bend);
 float f=1430.*sqrt(s.density);
 float tip=vnoise3(q*f);
 float pigment=vnoise3(q*f+41.);
 float grain=vnoise3(q*324.);
 float guard=smoothstep(.68,.97,tip);
 float height=.921+.079*(tip-.5)+.068*(grain-.5)+s.pileBreak*.25*(part-.5)+.044*guard;
 height=min(height,1.067);
 float density=(.14+1.6*smoothstep(.43,.82,pigment)+1.35*guard)*(1.-smoothstep(height-.028,height+.012,hNorm));
 float ticking=smoothstep(.47,.78,tip+.19*(grain-.5));
 float saddle=smoothstep(-.15,.59,root.y+.11*(part-.5));
 float bib=1.-smoothstep(-.42,-.23,root.y+.09*(part-.5)+.035*(grain-.5)+.055*sin(root.x*6.));
 vec3 copper=mix(vec3(.4,.197,.096),vec3(.07,.032,.022),saddle);
 vec3 end=mix(copper,vec3(.028,.012,.009),ticking*.64);
 vec3 hair=mix(vec3(.055,.053,.065),vec3(.39,.182,.078),smoothstep(.3,.65,hNorm));
 hair=mix(hair,end,smoothstep(.68,.87,hNorm));
 hair=mix(hair,vec3(.65,.383,.198),guard*.079*smoothstep(.83,1.02,hNorm));
 albedo=mix(hair,vec3(.73,.58,.4),bib)*(.46+grain*.86+.24*clump);
 if(s.colorMode==1)albedo=vec3(.18+.36*grain);
 if(s.colorMode==2)albedo=vec3(.42,.38,.35);
 rough=s.beta;
 compId=part<.39?1:0;
 return vec4(albedo,density*s.density);
}
vec3 furShadeFibre(vec3 T,vec3 N,vec3 L,vec3 V,vec3 albedo,
 float rough,float shadow,float scatter,int compId){
 float nl=dot(N,L),tl=dot(T,L),tv=dot(T,V);
 float side=sqrt(max(.0,1.-tl*tl));
 float a=(tl+tv)/rough;
 float lobe=exp(-.58*a*a)*side;
 float wrap=max(0.,.17+.56*nl+.27*tl);
 float through=max(0.,-dot(L,V));
 return shadow*(albedo*wrap*(.5+.65*side)+
    (.154+albedo*.37)*lobe+albedo*scatter*through*through*.47);
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
 vec3 bg=uBgColor.x>=0.?uBgColor:mix(vec3(.013,.019,.028),vec3(.023,.035,.044),smoothstep(-.42,.38,rd.y));
 float t=0.;
 for(int i=0;i<64;i++){
  float d=furOuterBound(ro+rd*t,s);
  if(d<.0004)break;
  t+=.66*d;
  if(t>6.+length(ro))return bg;
 }
 float phase=2.*PI*fract(uTime/3.);
 float angle=1.46*sin(phase-.32);
 vec3 L=normalize(vec3(sin(angle),.88+.27*cos(phase),cos(angle)-.42));
 if(s.lightMode==1)L=normalize(vec3(.6,.8,.63));
 if(s.lightMode==2)L=normalize(vec3(.92,.28,-.21));
 if(s.lightMode==3)L=normalize(vec3(-.37,.43,-.88));
 vec3 K=normalize(vec3(-.36,.58,-.82));
 vec3 acc=vec3(0.);
 float trans=1.;
 for(int i=0;i<240;i++){
  vec3 p=ro+t*rd;
  float d=furBaseSDF(p,s);
  float h=d/s.furHeight;
  if(h<=0.){acc+=trans*vec3(.012,.009,.008);trans=0.;break;}
  if(t>length(ro)+2.3)break;
  if(h>1.09){t+=max(.0007,(d-1.085*s.furHeight)*.65);continue;}
  vec3 n=baseNormal(p,s),T,A;
  float rough;int id;
  vec4 m=furSample(p,n,d,h,s,T,A,rough,id);
  float dt=s.furHeight*(.006+.034*max(0.,.92-h));
  float alpha=1.-exp(-m.a*dt*28./s.furHeight);
  if(alpha>.0001){
   float depth=max(0.,.937-h)*s.density;
   vec2 nl=vec2(dot(n,L),dot(n,K));
   vec2 sh=smoothstep(vec2(-.25),vec2(.31),nl)*exp(-3.9*depth/max(vec2(.26),nl+.26));
   vec3 lit=furShadeFibre(T,n,L,-rd,A,rough,sh.x,h,id)*vec3(1.98,1.82,1.71)
    +furShadeFibre(T,n,K,-rd,A,rough,sh.y,h,id)*vec3(1.58,1.66,1.82)
    +A*vec3(.188,.21,.27)*(.9+.42*n.y)*exp(-depth*2.);
   if(uDebugMode==1)lit=T*.5+.5;
   if(uDebugMode==2)lit=id==1?vec3(.18,.32,.65):vec3(.75,.52,.32);
   if(uDebugMode==3)lit=vec3(float(i)/240.,h,.25);
   acc+=trans*alpha*lit;
   trans*=1.-alpha;
   if(trans<.015){trans=0.;break;}
  }
  t+=dt;
 }
 return acc+trans*bg;
}
vec3 acesToneMap(vec3 x) {
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    vec3 ro = (length(uCamPos) > 1e-4) ? uCamPos : vec3(-1.04,.51,1.81);
    vec3 ta=uCamTarget;
    if(length(uCamPos)<.0001 && length(ta)<.0001)ta=vec3(.063,.293,.36);
    float fov = (uCamFov > 1.0) ? uCamFov : (uCamMode==1?11.:29.);

    if(uCamMode==1 && length(uCamPos)<.0001)ta+=vec3(-.18,.202,0.);
    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, abs(cw.y)>.9999?vec3(0.,0.,1.):vec3(0.,1.,0.)));
    vec3 cv = cross(cu, cw);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(cu * uv.x + cv * uv.y + cw * fl);

    FurSpec s = furSpecDefault();
    vec3 col = furRender(ro, rd, s);
    if (uDebugMode == 0) {
        if(uLightMode==1||uColorMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
        col = acesToneMap(max(col, vec3(0.0)));
        col = pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2));
    }
    fragColor = vec4(col, 1.0);
}
