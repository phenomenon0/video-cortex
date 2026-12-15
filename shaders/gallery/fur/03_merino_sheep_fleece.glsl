#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-03-merino-sheep-fleece
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode;

// =============================================================================
// 03 · merinoSheepFleece — Merino sheep (Ovis aries) mid-side wool fleece
// =============================================================================
// Anatomical grounding:
//   - Species / region: Merino sheep (Ovis aries), mid-side / flank fleece.
//   - Primary sources:
//     * Goldsworthy & Lang (1954), "49—The Relationship of Fibre Form and
//       Staple Crimp in Merino Wool", J. Textile Inst. Trans.
//       https://doi.org/10.1080/19447027.1954.10807279
//       (fine ~17-21 um crimped wool fibres bundled into coherent polygonal
//       staples with synchronized sinusoidal/helical crimp waves).
//     * Chapman & Jackson (1972), "Response to selection in Australian Merino
//       sheep. V. Inheritance of abnormal staple crimp", Aust. J. Agric. Res.
//       https://doi.org/10.1071/ar9720363
//       (irregular staple boundaries, blocky tip structure, fleece compression).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Yan et al. (2015), ACM TOG https://doi.org/10.1145/2816795.2818080
//
// Artistic approximations (flagged explicitly):
//   - Base body is an idealized curved mid-side barrel swatch in a studio.
//   - Individual ~19 um wool fibres are represented as a multi-scale crimped
//     procedural field inside irregular polygonal Voronoi staple volumes, plus
//     a fine crimped flyaway halo at staple tips; exact micron-scale threads
//     are filtered into macro staple crimp bands and micro-fibre relief.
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
//   uResolution (vec2), uTime (float), uCamPos/uCamTarget (vec3), uCamFov (float)
//   uLightMode (int)    0=Hero studio, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode (int)    0=Natural lanolin-cream wool, 1=Neutral grayscale, 2=Staple ID
//   uDensity (float)    [0.35, 2.0] default 1.0 (staple & fibre packing density)
//   uLength (float)     [0.35, 2.0] default 1.0 (staple length / fleece loft)
//   uModeParam (float)  [0.0, 1.0]  0=compressed dense fleece, 1=parted open staples
//   uSeed (float)       stable disorder seed
//   uDebugMode (int)    0=Beauty, 1=Tangent, 2=Staple/Fissure ID, 3=Step budget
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

const float PI = 3.14159265359;

struct FurSpec {
    float furHeight;      // thick wool staple loft
    float stapleFreq;     // irregular wool staples per world unit
    float crimpFreq;      // crimp cycles along staple height
    float density;        // optical density multiplier
    float beta;           // broad matte-wool roughness
    float partAmount;     // staple parting / compression release
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.furHeight  = 0.145 * lenMul;
    s.stapleFreq = 5.4 * mix(0.85, 1.15, clamp((denMul - 0.35) / 1.65, 0.0, 1.0));
    s.crimpFreq  = 42.0 * lenMul;
    s.density    = denMul;
    s.beta       = 0.36;
    s.partAmount = clamp(uModeParam, 0.0, 1.0);
    s.seed       = uSeed;
    s.colorMode  = uColorMode;
    s.lightMode  = uLightMode;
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
// Four lattice corners per lane group
vec4 bits4(uvec4 x){
    x ^= x>>16u; x*=0x7feb352du; x^=x>>15u; x*=0x846ca68bu; x^=x>>16u;
    return vec4(x)*(1./4294967296.);
}
float vnoise3(vec3 p){
    uvec3 q=uvec3(ivec3(floor(p)));
    uint a=q.x+q.y*179u+q.z*32633u;
    uvec4 b=a+uvec4(0,1,179,180);
    vec3 f=fract(p); f=f*f*(3.-2.*f);
    vec4 v=mix(bits4(b),bits4(b+32633u),f.z);
    vec2 w=mix(v.xy,v.zw,f.y);
    return mix(w.x,w.y,f.x);
}
const vec3 scale=vec3(.67,.47,.48);
float furBaseSDF(vec3 p,FurSpec s){return .52*(length(p/scale)-1.);}
float furOuterBound(vec3 p,FurSpec s){return furBaseSDF(p,s)-1.58*s.furHeight;}
vec3 baseNormal(vec3 p,FurSpec s){return normalize(p/(scale*scale)+1e-9);}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    vec3 g=vec3(.27,-.9,.08);
    return g-n*dot(g,n);
}
vec3 voronoiStaple(vec3 x,float jitter,out vec3 rnd,out vec3 toC){
    vec3 q=floor(x), f=x-q;
    float a=9.,b=9.;rnd=vec3(0);toC=vec3(0);
    for(int i=-1;i<=1;i++)
    for(int j=-1;j<=1;j++)
    for(int k=-1;k<=1;k++){
        vec3 d=vec3(i,j,k);
        vec3 r=hash33(q+d);
        vec3 v=d+.5+jitter*(r-.5)-f;
        float t=dot(v,v);
        b=min(b,max(a,t));
        if(t<a){a=t;rnd=r;toC=v;}
    }
    return vec3(sqrt(b)-sqrt(a),sqrt(a),rnd.x);
}
// Inverse growth map. All scales share one drooping, corkscrewing follicle path.
float lock(vec3 p, FurSpec s, bool fine,out vec3 T,out vec3 dye,out int id){
    vec3 n=baseNormal(p,s);
    float h=furBaseSDF(p,s), z=h/s.furHeight;
    vec3 flow=furFlowDir(p,n,s);
    vec3 root=normalize(p/scale)*scale-h*(.31+.22*z)*flow;
    vec3 q=root+mod(s.seed,173.)*.49;
    float phase=z*s.crimpFreq+5.*vnoise3(q*11.)+1.15*vnoise3(q*37.);
    vec3 side=cross(flow,n);
    vec3 path=q+.00315*(flow*sin(phase)+side*.62*cos(phase));
    vec3 bend=sin(q.yzx*17.+sin(q.zxy*24.))*.019+sin(path.zxy*82.)*.004;
    vec3 rnd,v;
    vec3 cell=voronoiStaple((path+bend)*s.stapleFreq*1.62,.87,rnd,v);
    float broad=vnoise3(q*6.);
    float cluster=vnoise3(path*39.+bend*12.);
    float tuft=vnoise3(path*105.+sin(path.yzx*74.));
    float gap=(.05+.17*rnd.y+.24*s.partAmount)*(.65+.7*broad);
    float edge=smoothstep(0.,gap,cell.x+.06*(tuft-.5));
    float top=.91+.24*(rnd.z-.5)+.43*(broad-.5)+.28*(cluster-.5)+.14*(tuft-.5)
        -.16*cell.y-(1.-edge)*(.23+.15*s.partAmount);
    T=normalize(n+flow*(.56-.94*cos(phase))+side*.6*sin(phase));
    id=int(255.*rnd.x);
    dye=mix(vec3(.94,.85,.69),vec3(.55,.41,.28),smoothstep(.67,1.1,z)*(.48+.42*rnd.x));
    if(s.colorMode==2||uDebugMode==2)dye=.1+.85*rnd;
    if(!fine)return top-z;
    // Narrow bundles transported in root space, curl loosens towards the tips.
    vec3 strand=path+.0011*sin(phase*1.44+q.zxy*153.+sin(q*81.));
    float fibre=vnoise3(strand*436.);
    float lint=vnoise3(strand*1570.);
    float thread=smoothstep(.54,.78,lint+.21*(fibre-.5));
    float relief=.12*(fibre-.5)+.04*(lint-.5);
    float d=min(1.21,top+relief)-z;
    float loose=smoothstep(-.19,.03,d)*thread;
    dye*=.69+.69*thread+.29*fibre;
    return max(1.-smoothstep(.08,.32,z),smoothstep(-.033,.04,d)*(.18+.65*fibre)+.47*loose);
}
vec4 furSample(vec3 p,vec3 n,float h,float hNorm,FurSpec s,out vec3 tangent,out vec3 albedo,out float rough,out int compId){
    rough=s.beta;
    float d=lock(p,s,true,tangent,albedo,compId);
    return vec4(albedo,d*s.density);
}
vec3 furShadeFibre(vec3 T,vec3 N,vec3 L,vec3 V,vec3 albedo,float rough,float shadow,float scatter,int compId){
    float side=sqrt(max(0.,1.-dot(L,T)*dot(L,T)));
    float lobe=dot(T,L+V)/rough;
    return shadow*(albedo*(.4+.6*side)+.19*exp(-lobe*lobe)) + scatter*albedo;
}
float field(vec3 p,FurSpec s){
    vec3 t,c;int id;
    return lock(p,s,false,t,c,id)*s.furHeight;
}
vec3 studioBackdrop(vec3 ro,vec3 rd,FurSpec s){
    if(uBgColor.x>=0.&&length(uBgColor)>0.)return uBgColor;
    return vec3(.013,.022,.031)*(1.+.68*sin(5.*rd.y-2.*rd.x+1.4));
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    vec3 bg=studioBackdrop(ro,rd,s);
    vec3 o=ro/scale,d=rd/scale;
    float R=1.+1.58*s.furHeight/.52;
    float a=dot(d,d),b=dot(o,d),det=b*b-a*(dot(o,o)-R*R);
    if(det<=0.)return bg;
    float t=max(0.,(-b-sqrt(det))/a),end=(-b+sqrt(det))/a;
    float tr=1.,depth=0.;vec3 dye=vec3(0),T=dye;
    int count=0;
    for(int i=0;i<820;i++){
        if(t>end||tr<.015)break;
        vec3 p=ro+rd*t;
        float h=furBaseSDF(p,s);
        if(h>1.41*s.furHeight){t+=max(.002,(h-1.34*s.furHeight)*.72);continue;}
        vec3 tangent,col;float rough;int id;
        float den=furSample(p,baseNormal(p,s),h,h/s.furHeight,s,tangent,col,rough,id).a;
        float dt=(uCamMode==1?.00034:.00082)*max(1.,s.furHeight/.145);
        float w=tr*(1.-exp(-den*dt*650.));
        dye+=col*w;T+=tangent*w;depth+=t*w;tr-=w;
        t+=dt;count++;
    }
    if(tr>.9999)return bg;
    float alpha=1.-tr;
    vec3 p=ro+rd*(depth/alpha),n=baseNormal(p,s);
    T=normalize(T+1e-9);dye/=alpha;
    if(uDebugMode==1)return .5+.5*T;
    if(uDebugMode==2)return dye;
    if(uDebugMode==3)return vec3(float(count)/820.);
    float phi=2.*PI*fract(uTime/3.);
    vec3 L=normalize(vec3(1.24*cos(phi),.86+.12*sin(phi),.23+.49*sin(phi)));
    if(s.lightMode==2)L=normalize(vec3(-1,.17,.02));
    if(s.lightMode==3)L=normalize(vec3(.35,.57,-1.));
    float oc=0.;
    for(int i=1;i<=12;i++){
        float r=.002*float(i*i);
        oc+=smoothstep(-.008-r*.22,.007+r*.22,field(p+r*L,s))*(i<3?.57:.83);
    }
    float h=furBaseSDF(p,s)/s.furHeight;
    float air=smoothstep(.57,1.17,h);
    vec2 e=vec2(.006,-.006);
    vec3 grad=e.xxx*field(p+e.xxx,s)+e.xyy*field(p+e.xyy,s)
             +e.yyx*field(p+e.yyx,s)+e.yxy*field(p+e.yxy,s);
    vec3 N=normalize(n*.45-normalize(grad+1.e-9));
    float vis=exp(-.75*oc)*smoothstep(-.44,.77,dot(n,L))*(.44+.56*max(dot(N,L),0.));
    vec3 c=furShadeFibre(T,N,L,-rd,dye,s.beta,vis*.85,0.,0);
    float fill=smoothstep(-.55,.84,dot(N,normalize(vec3(.55,.69,.37))));
    c+=dye*(.018+.09*air*fill);
    c+=dye*(.015+.081*air)*mix(vec3(.55,.47,.45),vec3(.82,.93,1.12),.5+.5*n.y);
    float rim=pow(max(0.,1.+dot(rd,n)),4.)*air;
    c+=vec3(1.,.76,.45)*rim*(.08+.63*max(0.,dot(n,normalize(vec3(.7,.62,-.5)))));
    return mix(bg,c,alpha);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    vec3 ro = (length(uCamPos) > 1e-4) ? uCamPos : vec3(0.40, 0.34, 2.32);
    vec3 ta = uCamTarget;
    if(uCamMode==1 && length(ta)==0.)ta=vec3(.09,-.12,0.);
    if(uLength>1. && length(uCamPos)<1.e-4)ro*=1.+.27*(min(2.,uLength)-1.);
    float fov = (uCamFov > 1.0) ? uCamFov : (uCamMode==1?13.:36.);

    vec3 ww = length(ta-ro)>1e-6?normalize(ta - ro):vec3(0,0,-1);
    vec3 uu = normalize(cross(ww, abs(ww.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);


    FurSpec spec = furSpecDefault();
    vec3 col=vec3(0.);
    int samples=(uCamMode==1||uDebugMode!=0)?1:3;
    for(int j=0;j<3;j++){
        if(j>=samples)break;
        vec2 off=samples==1?vec2(0.):(j==0?vec2(-.31,-.23):j==1?vec2(.33,-.12):vec2(-.02,.35));
        vec2 q=uv+off/res.y;
        col+=furRender(ro,normalize(uu*q.x+vv*q.y+ww*fl),spec);
    }
    col/=float(samples);
    if (uDebugMode == 0) {
        col = acesToneMap(col);
        col = pow(max(col, 0.0), vec3(1.0 / 2.2));
    }
    if(uLightMode==1||uColorMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor = vec4(col, 1.0);
}
