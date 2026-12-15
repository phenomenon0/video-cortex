#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-07-wild-boar-shoulder
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 07 · wildBoarShoulder — Eurasian wild boar (Sus scrofa) shoulder bristles
// =============================================================================
// Anatomical grounding:
//   - Species / region: Eurasian wild boar (Sus scrofa), upper shoulder /
//     dorsal-lateral shield ("armour") region.
//   - Primary sources:
//     * Meyer, W. & Görgen, S. (1986) / Meyer et al., comparative integument
//       studies of Sus scrofa (thick, rigid guard bristles 180-350 um diameter,
//       40-90 mm on shoulder crest, implanted in irregular follicular triads
//       of 2-3 hairs separated by wide, visibly exposed leathery skin).
//     * Mowafy & Cassens (1975), "Microscopic structure of pig skin", J. Anim.
//       Sci. (follicular group triad architecture, deep oblique dermal rooting,
//       coarse epidermis with crease/pore micro-relief).
//   - Rendering references:
//     * Hart (1996), Sphere Tracing (conservative step clamping for thin SDFs).
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//       (glossy stiff-keratin R lobe + dark eumelanin absorption).
//
// Local shoulder study. Analytic projection of tapered parabolic guard hairs.
// Light travels around a fixed patch to reveal cuticle and hide response.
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
//   uResolution (vec2), uTime (float)
//   uCamPos, uCamTarget (vec3), uCamFov (float, deg)
//   uLightMode (int)    0=Hero studio, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode (int)    0=Natural charcoal-grizzled boar, 1=Neutral grayscale, 2=Skin/Bristle ID
//   uDensity (float)    [0.35, 2.0] default 1.0 (triad & bristle density)
//   uLength (float)     [0.35, 2.0] default 1.0 (bristle length multiplier)
//   uModeParam (float)  [0.0, 1.0]  0=bare summer shoulder shield, 1=slight winter fuzz
//   uSeed (float)       stable disorder seed
//   uDebugMode (int)    0=Beauty, 1=Normal/Tangent, 2=Component ID, 3=Step budget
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
    float bristleLen;     // max bristle length (world)
    float bristleRad;     // basal bristle radius (world)
    float triadFreq;      // follicular triad grid frequency
    float density;        // density multiplier
    float beta;           // longitudinal roughness (stiff coarse keratin)
    float seed;
    int   colorMode;
    int   lightMode;
    float modeParam;      // winter under-fuzz amount
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.bristleLen = 0.20 * lenMul;
    s.bristleRad = 0.00108;
    s.triadFreq  = 68.0 * sqrt(denMul);
    s.density    = denMul;
    s.beta       = 0.16;
    s.seed       = uSeed;
    s.colorMode  = uColorMode;
    s.lightMode  = uLightMode;
    s.modeParam  = clamp(uModeParam, 0.0, 1.0);
    return s;
}

// ------------------------------------------------------------------ hashing & noise
float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec2 hash22(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}
vec3 hash32(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yzz) * q.zyx);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash12(i.xy + i.z * 17.3), hash12(i.xy + vec2(1, 0) + i.z * 17.3), f.x),
                   mix(hash12(i.xy + vec2(0, 1) + i.z * 17.3), hash12(i.xy + vec2(1, 1) + i.z * 17.3), f.x), f.y),
               mix(mix(hash12(i.xy + (i.z + 1.0) * 17.3), hash12(i.xy + vec2(1, 0) + (i.z + 1.0) * 17.3), f.x),
                   mix(hash12(i.xy + vec2(0, 1) + (i.z + 1.0) * 17.3), hash12(i.xy + vec2(1, 1) + (i.z + 1.0) * 17.3), f.x), f.y), f.z);
}
float fbm3(vec3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(4.1, 2.7, 6.3);
        a *= 0.5;
    }
    return s;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float sq(float a){return a*a;}
float relief(vec2 p){
    float a=p.x+.34*p.y+.07*sin(6.*p.y+1.);
    return .39+.135*exp(-sq(a*3.4)-sq((p.y-.08)*2.3))
        -.046*exp(-sq((a-.38)*14.))-.14*p.y*p.y+.024*sin(p.x*7.+p.y*4.);
}
float furBaseSDF(vec3 p,FurSpec s){return p.z-relief(p.xy);}
float furOuterBound(vec3 p,FurSpec s){return furBaseSDF(p,s)-s.bristleLen;}
vec3 normalAt(vec2 p){
    vec2 e=vec2(.001,0);
    return normalize(vec3(relief(p-e)-relief(p+e),relief(p-e.yx)-relief(p+e.yx),.002));
}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    float angle=-.50+.49*sin(4.3*p.x+1.6*p.y+.4)+.36*p.y+.68*(vnoise2(p.xy*10.+s.seed)-.5)+.32*(vnoise2(p.xy*26.+3.)-.5);
    vec2 d=vec2(cos(angle),sin(angle));
    return normalize(vec3(d,-dot(d,n.xy)/n.z));
}
vec4 furSample(vec3 p,vec3 n,float h,float hNorm,FurSpec s,
               out vec3 tangent,out vec3 albedo,out float rough,out int compId){
    tangent=furFlowDir(p,n,s);
    compId=h>0.?1:0;
    rough=h>0.?s.beta:.61;
    float grain=.45*vnoise2(p.xy*86.+s.seed)+.35*vnoise2(p.xy*330.)+.2*vnoise2(p.xy*733.);
    albedo=mix(vec3(.067,.041,.031),vec3(.172,.121,.088),grain);
    if(h>0.) albedo=mix(vec3(.028,.017,.012),vec3(.41,.28,.14),smoothstep(.55,.87,hNorm));
    return vec4(albedo,1.);
}
vec3 furShadeFibre(vec3 T,vec3 N,vec3 L,vec3 V,vec3 albedo,
                   float rough,float shadow,float scatter,int compId){
    vec3 H=normalize(L+V);
    float r=dot(H,T);
    float sheen=exp(-.5*sq((r+.04)/rough));
    float nl=max(0.,dot(N,L));
    vec3 ref=vec3(.87,.92,1.)*(.062*sheen+.069*exp(-sq((r+.04)/.053)));
    return shadow*((albedo+ref)*(.22+.98*nl)+albedo*scatter);
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    vec3 bg=uBgColor.x<0.?vec3(.075,.083,.09):uBgColor;
    if(rd.z>-.08)return bg;
    float lo=0.,hi=max(0.,(ro.z+.6)/-rd.z);
    for(int i=0;i<17;i++){
        float m=(lo+hi)*.5;
        if(furBaseSDF(ro+rd*m,s)>0.)lo=m;else hi=m;
    }
    vec3 p=ro+rd*hi;
    if(length(p.xy)>1.45)return bg;
    float phase=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(-.18+.84*cos(phase),.55+.48*sin(phase),.65+.29*sin(phase)));
    if(s.lightMode==2)L=normalize(vec3(.96,.39,.08));
    if(s.lightMode==3)L=normalize(vec3(-.76,.66,-.39));
    vec3 N=normalAt(p.xy),V=-rd;
    float px=hi*2.*tan(radians(uCamFov>1.?uCamFov:26.)*.5)/uResolution.y*(uCamMode==1?.4:1.);
    vec2 slope=rd.xy/rd.z;
    float freq=s.triadFreq;
    vec2 cell=floor(p.xy*freq);
    float rootShadow=0.,occ=0.,pores=0.,weight=0.,coverage=0.;
    vec3 sum=vec3(0),front=vec3(0);float depth=-1.,opacity=0.;
    int tests=0;
    int reach=int(ceil(s.bristleLen*freq*1.26))+1;
    for(int y=-reach;y<=reach;y++){
      for(int x=-reach;x<=4;x++){
        vec2 id=cell+vec2(x,y);
        vec3 rnd=hash32(id+s.seed*17.3);
        vec2 root=(id+.08+.84*rnd.xy)/freq;
        vec2 q=p.xy-root;
        if(dot(q,q)>sq(s.bristleLen*1.26+.005))continue;
        float tuft=vnoise2(root*8.+s.seed);
        if(rnd.z>.43+.62*tuft+.21*s.modeParam)continue;
        vec3 R=vec3(root,relief(root));
        vec3 n=normalAt(root);
        vec3 T=furFlowDir(R,n,s),B=cross(n,T);
        float crest=smoothstep(-.27,.41,root.y);
        float len=s.bristleLen*(.58+.32*crest+.23*rnd.x);
        float rise=.24+.24*crest+.19*rnd.y;
        vec3 guide=normalize(T+n*rise)*len;
        vec2 axis=guide.xy-guide.z*slope;
        vec2 diff=q+(R.z-p.z)*slope;
        float u=clamp(dot(diff,axis)/max(dot(axis,axis),1.e-8),0.,1.);
        // Shadow the exposed leather with the proximal shaft of each group.
        float nl=dot(N,L);
        vec3 foot=guide-L*dot(N,guide)/max(.28,nl);
        float along=clamp(dot(q,foot.xy)/max(1.e-8,dot(foot.xy,foot.xy)),0.,.47);
        float pen=.0028+along*.024;
        rootShadow+=exp(-sq(length(q-foot.xy*along)/pen))*(1.-smoothstep(.25,.47,along))*.003/pen;
        if(length(diff-axis*u)>.009+.51*len*u)continue;
        for(int k=0;k<3;k++){
            if(k==2 && rnd.y<.31)break;
            tests++;
            float side=k==0?0.:(k==1?-1.:1.);
            vec3 h=hash32(id*2.15+float(k)*37.27+s.seed);
            vec3 A=R+B*side*.0027;
            A.z=relief(A.xy)-.0012;
            vec3 D=normalize(T+n*(rise+.2*(h.y-.5))+B*(.28*(h.x-.5)+.07*side))*len*(k==0?1.:.57+.34*h.z);
            vec3 C=len*(B*(h.z-.5)*.31-n*.115);
            // Project along the ray onto the local xy plane and refine the
            // closest parameter on the projected quadratic twice.
            vec2 a=p.xy-A.xy+(A.z-p.z)*slope;
            vec2 b=D.xy-D.z*slope,c=C.xy-C.z*slope;
            float t=clamp(dot(a,b)/max(dot(b,b),1.e-9),0.,1.);
            for(int j=0;j<2;j++){
                vec2 v=b+2.*t*c;
                t=clamp(t+dot(a-t*(b+t*c),v)/max(dot(v,v),1.e-9),0.,1.);
            }
            float d=length(a-t*(b+t*c));
            float height=A.z-p.z+t*(D.z+t*C.z);
            float rad=s.bristleRad*(k==0?1.:.73)*(.80+.38*h.y)*(1.-.89*smoothstep(.28,1.06,t));
            pores=max(pores,1.-smoothstep(.0006,.0028,length(a)));
            occ+=max(0.,1.-d/(.003+.011*t))*(1.-t);
            float blur=px*1.16;
            float alpha=(smoothstep(-blur,blur,rad-d)-smoothstep(-blur,blur,-rad-d))*smoothstep(-.001,.001,height);
            if(alpha<.001)continue;
            vec3 tangent=normalize(D+2.*t*C);
            vec3 across=normalize(cross(tangent,V));
            float w=clamp(dot(vec3(a-t*(b+t*c),0),across)/max(rad,px),-.99,.99);
            vec3 norm=normalize(across*w+cross(across,tangent)*sqrt(1.-w*w));
            float salt=hash12(id+float(k)*4.17+31.);
            float band=smoothstep(.41+.29*h.z,.78+.19*h.z,t);
            vec3 pigment=mix(vec3(.009,.007,.007),vec3(.083,.048,.029),sq(salt));
            pigment=mix(pigment,vec3(.56,.418,.279),band*(.043+.94*sq(salt))*(1.-.84*smoothstep(.77,.98,t)*smoothstep(.3,.8,h.y)));
            float sky=.19+.65*max(n.y,0.);
            float visibility=(.23+.86*smoothstep(.0,.058,height))*(.51+.68*tuft);
            // Desaturated reflection follows cuticle curvature, pigment stays in the shaft.
            vec3 hair=(furShadeFibre(tangent,norm,L,V,pigment,s.beta,.21+1.83*max(dot(n,L),0.)+(s.lightMode==2?.58:0.),s.lightMode==3?4.:.07,1)
               +vec3(.68,.84,1.1)*sky*(pigment+.021))*visibility;
            if(uDebugMode==1)hair=.5+.5*tangent;
            if(uDebugMode==2||s.colorMode==2)hair=k==0?vec3(.87,.32,.09):vec3(.95,.61,.12);
            // Composite the first surface separately from the unresolved lower coat.
            if(height>depth){
                depth=height;
                vec3 old=front;front=hair;hair=old;
                float tmp=opacity;opacity=alpha;alpha=tmp;
            }
            float wt=alpha;
            sum+=hair*wt;weight+=wt;
            coverage+=alpha*(1.-coverage);
        }
      }
    }
    vec3 alb,flow;float rough;int component;
    furSample(p,N,0.,0.,s,flow,alb,rough,component);
    vec2 g=p.xy*370.;
    vec2 slopeSkin=vec2(vnoise2(g+.5)-vnoise2(g-.5),vnoise2(g+7.)-vnoise2(g+6.));
    N=normalize(N+.24*vec3(slopeSkin,0));
    vec3 skin=alb*(vec3(.16,.18,.22)+1.14*max(0.,dot(N,L))*exp(-1.38*rootShadow))*exp(-.48*occ)*(1.-.76*pores);
    if(uDebugMode==1)skin=.5+.5*N;
    if(uDebugMode==2||s.colorMode==2)skin=vec3(.12,.43,.65);
    if(uDebugMode==3)return vec3(float(tests)/250.,max(opacity,coverage),.14);
    return mix(mix(skin,sum/max(weight,.00001),coverage),front,opacity);
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ro=length(uCamPos)>.0001?uCamPos:vec3(0.,0.,2.24);
    vec3 f=normalize(uCamTarget-ro),r=normalize(cross(f,vec3(0,1,0)));
    float scale=2.*tan(radians(uCamFov>1.?uCamFov:26.)*.5)*(uCamMode==1?.4:1.);
    vec3 rd=normalize(f+scale*(r*uv.x+cross(r,f)*uv.y));
    vec3 col=furRender(ro,rd,furSpecDefault());
    if(uDebugMode==0)col=pow(acesToneMap(max(col,.002)),vec3(1./2.2));
    if(uLightMode==1||uColorMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
