#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-05-glass-fibre-bundle
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

precision highp int;
// 48 bent borosilicate guides. Snyder & Love (1983), Hecht (2017),
// Marschner et al. (2003). Analytic R/TT and curvature leakage,
// driven by a scanning launch spot. No internal bounce tracing.
uniform int uCamMode;
uniform int uLightMode;
uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
const int   NUM_FIBRES = 48;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    int preset=uLightMode==2?2:uLightMode==3?3:uLightPreset;
    float mKey  = ((uLightMask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((uLightMask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((uLightMask & 4) != 0) ? 1.0 : 0.0;

    if(length(uCamPos)==0. && uLightMask==0)mKey=mFill=mRim=1.;
    if (preset == 1) {
        // Front / Key (external light only when uInternalLight == 0)
        rig.keyDir  = normalize(vec3(0.35, 0.58, 0.73));
        rig.keyCol  = vec3(0.98, 0.99, 1.00) * 3.4 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.25, 0.65));
        rig.fillCol = vec3(0.50, 0.64, 0.85) * 0.55 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking (sweeps razor-sharp cylindrical glints along bend)
        rig.keyDir  = normalize(vec3(0.92, 0.28, 0.26));
        rig.keyCol  = vec3(1.00, 0.94, 0.86) * 4.0 * mKey;
        rig.fillDir = normalize(vec3(-0.60, 0.35, 0.55));
        rig.fillCol = vec3(0.38, 0.52, 0.78) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(-0.85, 0.20, -0.45));
        rig.rimCol  = vec3(0.80, 0.92, 1.00) * 0.55 * mRim;
    } else if (preset == 3) {
        // Backlit / End-Lit mode (subdued cool back-rim so TIR end-glow dominates clearly)
        rig.keyDir  = normalize(vec3(-0.25, 0.45, -0.86));
        rig.keyCol  = vec3(0.78, 0.90, 1.00) * 1.9 * mKey;
        rig.fillDir = normalize(vec3(0.40, 0.25, 0.85));
        rig.fillCol = vec3(0.35, 0.48, 0.70) * 0.18 * mFill;
        rig.rimDir  = normalize(vec3(0.45, 0.55, -0.70));
        rig.rimCol  = vec3(0.85, 0.95, 1.00) * 1.4 * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.4, 0.55, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(0.98, 0.99, 1.00) * 3.5 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.30, 0.55));
        rig.fillCol = vec3(0.45, 0.60, 0.82) * 0.40 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.35, -0.85));
        rig.rimCol  = vec3(0.85, 0.94, 1.00) * 0.90 * mRim;
    } else {
        // Hero: crisp overhead-side key + cool rim + active end-lit TIR glow
        rig.keyDir  = normalize(vec3(0.42, 0.68, 0.60));
        rig.keyCol  = vec3(0.96, 0.98, 1.00) * 3.0 * mKey;
        rig.fillDir = normalize(vec3(-0.75, 0.25, 0.58));
        rig.fillCol = vec3(0.42, 0.58, 0.82) * 0.42 * mFill;
        rig.rimDir  = normalize(vec3(-0.32, 0.42, -0.85));
        rig.rimCol  = vec3(0.84, 0.94, 1.00) * 1.8 * mRim;
    }
    return rig;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}


float sq(float a){return a*a;}
float spot(float x){return exp(-x*x);}
const vec3 axis=vec3(.971338,.237703,0), lift=vec3(-.237703,.971338,0);
const vec3 socket=vec3(-.555,-.31,0);
vec3 local(vec3 p){
    p-=socket;
    return vec3(dot(p,axis),dot(p,lift),p.z);
}
float barrel(vec2 q,float a,float b,float r,float e){
    vec2 v=vec2(abs(q.x-.5*(a+b))-.5*(b-a),q.y-r)+e;
    return length(max(v,0.))+min(max(v.x,v.y),0.)-e;
}
float ferruleSDF(vec3 p){
    vec3 l=local(p);
    vec2 q=vec2(l.x,length(l.yz));
    float d=barrel(q,-.82,0.,.142,.008);
    d=min(d,barrel(q,-.8,-.11,.176,.009));
    d=min(d,barrel(q,-.09,-.067,.151,.003));
    d=min(d,barrel(q,-.031,-.009,.148,.003));
    float cut=length(vec2(mod(q.x+.021,.042)-.021,q.y-.177))-.006;
    d=max(d,-max(cut,q.x+.15));
    return max(d,min(.116-q.y,-.033-q.x));
}
vec3 ferruleNormal(vec3 p){
    vec2 k=vec2(1,-1);
    return normalize(k.xyy*ferruleSDF(p+k.xyy*.00035)+k.yyx*ferruleSDF(p+k.yyx*.00035)
        +k.yxy*ferruleSDF(p+k.yxy*.00035)+k.xxx*ferruleSDF(p+k.xxx*.00035));
}
vec3 shadeFerrule(vec3 p,vec3 n,vec3 V,LightRig rig){
    vec3 q=local(p);
    float r=length(q.yz),grain=hash11(floor(q.x*510.))-.5;
    float bevel=smoothstep(.08,.85,abs(dot(n,axis)));
    vec3 R=reflect(-V,n);
    float occlusion=.3+.7*smoothstep(-.11,-.07,q.x);
    if(q.x<-.11)occlusion=1.;
    if(r<.115)occlusion=.12;
    vec3 c=vec3(.004,.006,.009);
    for(int i=0;i<3;i++){
        vec3 L=i==0?rig.keyDir:i==1?rig.fillDir:rig.rimDir;
        vec3 power=i==0?rig.keyCol:i==1?rig.fillCol:rig.rimCol;
        vec3 b=normalize(cross(axis,L)+1e-6);
        float strip=spot(dot(R,b)*3.)*smoothstep(-.15,.58,dot(R,L));
        c+=power*(vec3(.012,.016,.023)*max(dot(n,L),0.)+vec3(.68,.79,.94)*strip*(.063+.105*bevel));
    }
    return c*occlusion*(1.+.24*grain+.1*(hash11(floor(p.y*642.)+floor(p.x*681.)*101.)-.5));
}
struct Curve{vec3 a,b,c,d;float endS;vec2 root;};
Curve guide(int id,float seed){
    float i=float(id),k=floor(sqrt(i/3.));
    float a=TAU*(i-3.*k*k)/(3.+6.*k)+k*1.48+.24+seed*.38;
    vec2 o=(.016+.027*k)*vec2(cos(a),sin(a));
    float y=o.x,z=o.y;
    vec3 p=socket+lift*y+vec3(0,0,z);
    vec3 q=p+vec3(.53,.1297,0);
    vec3 r=vec3(.38-1.13*y-.64*z,.53+1.85*y,.04+2.12*z);
    vec2 drift=(hash31(i*3.71+11.7).xy-.5)*.038;
    y+=drift.x*.33;z+=drift.y*.33;
    vec3 t=vec3(.522-.34*y-2.66*z,.134+2.7*y,.51+1.49*y+1.35*z);
    return Curve(t-p+3.*(q-r),3.*(p-2.*q+r),3.*(q-p),p,1.-.091*hash11(i*2.13+29.875+seed),o);
}
vec3 atS(Curve g,float s){return ((g.a*s+g.b)*s+g.c)*s+g.d;}
vec3 tangent(Curve g,float s){return (3.*g.a*s+2.*g.b)*s+g.c;}
const float rad=.0124;
vec3 evalGlassFibre(int id,float s,float seed,out vec3 T,out vec3 B,out float k,out float radius){
    Curve g=guide(id,seed);
    s=mix(-.022,g.endS,s);
    vec3 v=tangent(g,s),a=6.*g.a*s+2.*g.b;
    T=normalize(v);a-=T*dot(a,T);B=-normalize(a+1e-8);k=length(a)/dot(v,v);radius=rad;
    return atS(g,s);
}
bool intersectDisc(vec3 ro,vec3 rd,vec3 c,vec3 n,float r,out float t,out float rho){
    float d=dot(rd,n);rho=2.;t=1e5;
    if(abs(d)<1.e-5)return false;
    t=dot(c-ro,n)/d;rho=length(ro+t*rd-c)/r;
    return t>0.&&rho<=1.;
}
vec3 shadeGlassSide(vec3 p,vec3 N,vec3 T,vec3 B,float k,float s,vec3 V,LightRig rig,float h,float energy){
    float nv=clamp(dot(N,V),0.,1.);
    float F=.04+.68*pow(1.-nv,5.);
    float crossView=dot(N,normalize(cross(V,T)+1.e-8));
    float side=abs(crossView);
    vec3 R=reflect(-V,N);
    vec3 internal=refract(-V,N,1./1.5);
    vec3 W=normalize(internal-T*dot(internal,T));
    vec3 exitN=N-2.*W*dot(N,W);
    vec3 TT=refract(internal,-exitN,1.5);
    vec3 c=vec3(.003,.007,.014)*(.3+.7*nv);
    float depth=smoothstep(-.035,.06,s);
    for(int j=0;j<3;j++){
        vec3 L=j==0?rig.keyDir:j==1?rig.fillDir:rig.rimDir;
        vec3 power=j==0?rig.keyCol:j==1?rig.fillCol:rig.rimCol;
        L=normalize(L-.56*p);
        float along=dot(L-R,T);
        float x=length(cross(R,L));
        float soft=spot(along*3.)*smoothstep(.35,.95,dot(R,L));
        float sharp=spot(x*6.)*max(0.,dot(R,L));
        float through=spot(length(TT-L)*4.);
        c+=power*(F*(.013+.48*soft+3.*sharp)+vec3(.38,.84,.92)*.18*through*(1.-F));
    }
    // Long strip cards seen in the curved cladding and through the far wall.
    float slope=dot(T,vec3(.42,-.85,.24));
    float axisLight=.17+.83*spot((slope-.12)*3.);
    float band=spot((crossView-.61-.14*R.x)*11.)+.32*spot((crossView+.78-.08*R.y)*17.);
    float caustic=spot((crossView+.38-.2*TT.y)*14.);
    float rim=spot((side-.904)*15.);
    c+=rig.keyCol*vec3(.84,.93,1.)*band*(.048+.31*axisLight)
       +rig.rimCol*vec3(.38,.82,1.)*(caustic*(.05+.28*spot(slope*4.))+.13*rim);
    // Reflected slit across the bend. The near flank shields the deeper rows.
    float slit=spot((dot(T,vec3(-.53,.79,.32))-.13)*19.);
    c+=rig.keyCol*vec3(1.,.86,.73)*slit*(.044+.56*band);
    c*=(.62+.38*smoothstep(.05,.5,s))*(.67+.33*smoothstep(-.04,.15,p.z));
    float outer=smoothstep(-.6,.9,dot(B,N));
    vec3 glow=mix(vec3(.022,.49,1.),vec3(.04,1.,.88),h);
    return c*(.26+.74*depth)+glow*energy*(.026+.143*outer*smoothstep(.4,2.6,k))*(.15+.85*nv)*(.45+spot(crossView*3.));
}
vec3 shadeCleavedEnd(vec3 N,vec3 V,float rho,LightRig rig,float h,float energy){
    float cone=max(0.,dot(N,V));
    float core=1.-smoothstep(.68,.82,rho);
    vec3 tint=mix(vec3(.075,.63,1.),vec3(.17,1.,.93),h);
    return vec3(.004,.009,.013)+rig.keyCol*.092*spot((rho-.91)*17.)
        +tint*energy*(.4+2.4*cone*cone)*(.016+core*(1.12-.49*rho*rho)+.13*spot((rho-.83)*25.));
}
vec3 sampleBundle(vec2 coord){
    vec2 uv=(coord-.5*uResolution)/uResolution.y;
    bool fallback=length(uCamPos)<.001;
    vec3 ro=fallback?vec3(.2,.22,2.45):uCamPos;
    vec3 target=fallback?vec3(.05,0,0):uCamTarget;
    float lens=.5/tan(radians(uCamFov>1.?uCamFov:35.)*.5);
    if(uCamMode==1){target=vec3(.48,.17,.42);lens*=1.72;}
    vec3 fw=normalize(target-ro),rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0))),up=cross(rt,fw);
    vec3 rd=normalize(fw*lens+rt*uv.x+up*uv.y),V=-rd;
    float pixel=1./(lens*uResolution.y);
    float a=TAU*fract(uTime/3.);
    vec2 launch=.078*vec2(cos(a),sin(a));
    float light=fallback&&uLightMask==0?1.15:((uLightMask&4)!=0?clamp(uInternalLight,0.,2.):0.);
    if(uLightMode==1)light=0.;
    LightRig rig=getLightRig();
    vec3 bg=vec3(.003,.005,.011)+vec3(.009,.021,.035)*exp(-3.2*dot(uv-vec2(.24,.23),uv-vec2(.24,.23)));
    vec3 normal=vec3(0);float id=0.,tir=0.;
    float tf=100.;
    vec3 oc=ro-socket+.38*axis;
    float b=dot(oc,rd),det=b*b-dot(oc,oc)+.25;
    if(det>0.){
        float t=max(.001,-b-sqrt(det));
        for(int j=0;j<88;j++){
            vec3 p=ro+t*rd;float d=ferruleSDF(p);
            if(d<.00014){
                normal=ferruleNormal(p);tf=t;id=.12;
                bg=shadeFerrule(p,normal,V,rig);break;
            }
            t+=d*.89;if(t>-b+sqrt(det))break;
        }
    }
    float best=tf,alpha=0.,weight=0.,coverage=0.;
    vec3 front=vec3(0),layers=vec3(0),halo=vec3(0);
    for(int i=0;i<NUM_FIBRES;i++){
        Curve g=guide(i,uSeed);
        float h=hash11(float(i)*4.13+uSeed*7.7+1.);
        vec2 delta=g.root-launch;
        float energy=light*(.024+2.5*exp(-dot(delta,delta)*355.))*(.65+.55*h);
        vec3 tip=atS(g,g.endS),tn=normalize(tangent(g,g.endS));
        vec3 v=tip-ro;
        float dist=length(v-rd*dot(rd,v))/rad;
        halo+=vec3(.012,.54,1.)*energy*(.095*spot(dist*.52)+.009*spot(dist*.14));
        float td,rho;
        bool face=intersectDisc(ro,rd,tip,tn,rad,td,rho)&&dot(tn,V)>0.;
        float s=0.,minD=10.;
        vec3 prev=atS(g,-.022)-ro;prev-=rd*dot(prev,rd);
        for(int j=1;j<=8;j++){
            float u=float(j)*.13-.022;
            vec3 w=atS(g,u)-ro;w-=rd*dot(rd,w);
            vec3 e=w-prev;
            float f=clamp(-dot(prev,e)/max(1.e-9,dot(e,e)),0.,1.);
            vec3 r=prev+e*f;
            if(dot(r,r)<minD){minD=dot(r,r);s=u+.13*(f-1.);}
            prev=w;
        }
        if(minD>.0016&&!face)continue;
        for(int j=0;j<3;j++){
            vec3 w=atS(g,s)-ro;w-=rd*dot(w,rd);
            vec3 e=tangent(g,s);e-=rd*dot(e,rd);
            s=clamp(s-dot(w,e)/max(.00001,dot(e,e)),-.022,1.05);
        }
        vec3 p=atS(g,s),T=normalize(tangent(g,s));
        float t=dot(p-ro,rd),aa=pixel*t;
        if(t<=0.)continue;
        vec3 offset=ro+t*rd-p;
        float d=length(offset);
        if(d>rad+aa&&!face)continue;
        vec3 U=V-T*dot(T,V);
        float dz=sqrt(max(0.,rad*rad-d*d));
        vec3 N=normalize(offset+normalize(U+1e-8)*dz+1e-9);
        t-=dz/max(length(U),.001);
        float edge=1.-smoothstep(rad-.62*aa,rad+.62*aa,d);
        if(face){t=td;N=tn;edge=1.;}
        else if(dot(ro+rd*t-tip,tn)>0.)continue;
        if(t>tf||edge<.001)continue;
        vec3 acc=6.*g.a*s+2.*g.b;
        acc-=T*dot(T,acc);
        float k=length(acc)/dot(tangent(g,s),tangent(g,s));
        vec3 c=face?shadeCleavedEnd(N,V,rho,rig,h,energy):
            shadeGlassSide(p,N,T,-normalize(acc+1e-9),k,s,V,rig,h,energy);
        float opacity=edge*(face?1.:.68+.29*sq(1.-max(0.,dot(N,V))));
        if(t<best){
            best=t;id=.25+.72*h;tir=energy;normal=N;
            layers+=front*alpha;weight+=alpha;front=c;alpha=opacity;
        }else{layers+=c*opacity;weight+=opacity;}
        coverage+=edge*(1.-coverage);
    }
    vec3 col=mix(mix(bg,layers/max(.001,weight),1.-exp(-weight)),front,alpha)+halo;
    col=pow(acesToneMap(max(col*(uExposure>.05?uExposure:1.),0.)),vec3(1./2.2));
    if(uDebugMode==1)col=id>0.?normal*.5+.5:vec3(.05);
    if(uDebugMode==2)col=id>0.?.5+.45*cos(TAU*(id+vec3(0,.33,.67))):vec3(.04);
    if(uDebugMode==3)col=vec3(min(tir,1.),coverage,tf<100.?.4:0.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec2 p=gl_FragCoord.xy;
    vec3 sum=vec3(0.);
    for(int j=0;j<3;j++){
        vec2 delta=j==0?vec2(-.31,-.17):j==1?vec2(.27,-.25):vec2(.04,.42);
        sum+=sampleBundle(p+delta);
    }
    fragColor=vec4(sum/3.,1.);
}
