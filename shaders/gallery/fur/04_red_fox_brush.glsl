#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-04-red-fox-brush
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 04 · redFoxBrush — Red fox (Vulpes vulpes) tail brush
// =============================================================================
// Anatomical grounding:
//   - Species / region: Red fox (Vulpes vulpes), tail ("brush"), full profile
//     from proximal root through lush midlength to tapered white distal tag.
//   - Primary sources:
//     * Lariviere & Pasitschniak-Arts (1996), "Vulpes vulpes", Mammalian Species
//       No. 537, https://doi.org/10.2307/3504236
//       (cylindrical-fusiform bushy tail ~35-40% of total length; dense fine
//       underfur overlaid by long tapered guard hairs; supracaudal dark patch
//       on upper proximal third; characteristic white distal tag).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Yan et al. (2015), ACM TOG https://doi.org/10.1145/2816795.2818080
//       (dual-layer underfur + tapered guard-hair scattering separation).
//
// Artistic approximations (flagged explicitly):
//   - Isolated gracefully S-curved tail brush floating in studio lighting rather
//     than attached to a full quadruped pelvis.
//   - Guard-hair fibre diameter is scaled up ~3x relative to real ~60-90 um
//     canid guard hairs so individual tapered outer strands read cleanly at
//     hero and close-up framing without sub-pixel shimmer.
//
// View-aligned deep sections through the moving brush. The coat is
// reconstructed from overlapping locks in each section.
precision highp int;
uniform int uCamMode;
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
//   uColorMode (0=Natural fox brush, 1=Neutral grayscale, 2=Component ID: underfur vs guard)
//   uDensity [0.35, 2.0], uLength [0.35, 2.0], uModeParam [0=red phase, 1=cross/silver phase]
//   uSeed, uDebugMode (0=Beauty, 1=Tangent, 2=Layer ID, 3=Step budget), uBgColor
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
    float maxCoatHeight;  // max perpendicular fur thickness at lush midlength
    float density;
    float lengthMul;
    float guardBeta;      // glossy guard hair longitudinal roughness
    float underBeta;      // matte underfur roughness
    float seed;
    int   colorMode;
    int   lightMode;
    float modeParam;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.maxCoatHeight = 0.255 * lenMul;
    s.density       = denMul;
    s.lengthMul     = lenMul;
    s.guardBeta     = 0.17;
    s.underBeta     = 0.38;
    s.seed          = uSeed;
    s.colorMode     = uColorMode;
    s.lightMode     = uLightMode;
    s.modeParam     = clamp(uModeParam, 0.0, 1.0);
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
vec3 hash33(vec3 q) {
    q = fract(q * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}
float hash13(vec3 q) {
    q = fract(q * 0.1031);
    q += dot(q, q.zyx + 31.32);
    return fract((q.x + q.y) * q.z);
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
        p = p * 2.03 + vec3(2.7, 1.9, 4.1);
        a *= 0.5;
    }
    return s;
}

float sq(float x){return x*x;}
float phase(){return TAU*fract(uTime/3.);}
// Two harmonics fit to a constant arc length of 1.98 over 72 poses.
float runLength(){
    float t=phase();
    return 1.90941-.02269*cos(t)-.014955*sin(t)+.00250*cos(2.*t)-.00330*sin(2.*t);
}
float swing(){return -.26+.145*sin(phase()+.25);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
const vec3 anchor=vec3(-.96,.22,0.);
vec3 localSpine(float u){
    float lag=phase()-2.5*u;
    return vec3(runLength()*u,.133*sin(5.3*u)+.156*u*u*sin(lag),.11*u*sin(lag+1.3));
}
vec3 tailSpine(float u){
    vec3 p=localSpine(u);
    p.xy=rot(swing())*p.xy;
    return p+anchor;
}
vec3 tailSpineTan(float u){return normalize(tailSpine(u+.001)-tailSpine(u-.001));}
float closestSpineU(vec3 p){return clamp((rot(-swing())*(p-anchor).xy).x/runLength(),0.,1.);}
float tailCoreRadius(float u){return .069-.056*u;}
float regionalCoatHeight(float u,FurSpec s){
    return s.maxCoatHeight*(.30+.61*smoothstep(-.05,.4,u))*(1.-.74*smoothstep(.56,1.21,u));
}
float furBaseSDF(vec3 p,FurSpec s){
    float u=closestSpineU(p);
    return length(p-tailSpine(u))-tailCoreRadius(u);
}
float furOuterBound(vec3 p,FurSpec s){
    return furBaseSDF(p,s)-regionalCoatHeight(closestSpineU(p),s)*1.6;
}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    return normalize(tailSpineTan(closestSpineU(p))+.28*n-vec3(0,.09,0));
}
float noise1(float x,float k){
    float i=floor(x);
    return mix(hash12(vec2(i,k)),hash12(vec2(i+1.,k)),smoothstep(0.,1.,fract(x)));
}
// v is signed distance from the section's axis. Each lock fans toward
// the outside of the brush and falls back under its own weight.
vec4 lockSample(float u,float v,float z,float r,float key,float pixel,FurSpec s,
                out float slope,out int compId){
    float span=.101+.116*hash12(vec2(key,21.));
    float age=fract(u/span+hash12(vec2(key,43.)));
    float root=u-age*span;
    float side=v/max(r,.12);
    float bend=.045*sin(phase()-3.*u+1.1);
    float y=v-((.20-.38*smoothstep(.7,1.,u))*side-.078+bend)*span*runLength()*(age-.5)
            +.037*sq(age-.35)+.008*sin(7.*age+key)+.014*(noise1(v*20.,key-2.)-.5)*sin(age*5.);
    float lock=noise1(y*34.,key);
    float wisp=noise1(y*93.,key+18.);
    float f=(y+.011*(lock-.5)+.004*(wisp-.5)+.002*sin(14.*age+key+28.*y))*393.;
    float cell=floor(f);
    vec3 rnd=hash33(vec3(cell,key,13.));
    float shift=.6*(rnd.z-.5);
    float d=fract(f)-.5-shift;
    vec3 adj=hash33(vec3(cell+sign(d),key,13.));
    float d2=fract(f)-.5-sign(d)-.6*(adj.z-.5);
    float aa=clamp(pixel*258.,.19,1.8);
    float width=.40-.29*age;
    float hair=exp(-sq(d/(width+aa*.55)));
    float other=exp(-sq(d2/(width+aa*.55)));
    rnd=mix(rnd,adj,other/max(hair+other,.0001));
    hair=min(1.,hair+other);
    rnd=mix(rnd,vec3(.5),smoothstep(.48,1.65,aa)*.32);
    float t=age+.32*(.5-lock)+.15*(.5-rnd.x);
    float radial=length(vec2(v,z))/r;
    float reach=.58+.35*lock+.23*wisp+.27*rnd.z;
    reach*=1.-.29*smoothstep(.83,1.08,u)*(1.-wisp);
    float cover=smoothstep(.0,.18,age)*(1.-smoothstep(.69,1.,age));
    float end=1.021+.08*(lock-.5)+.053*(rnd.x-.5)+.054*(wisp-.5);
    cover*=1.-smoothstep(end-.058,end+.023,u);
    float alpha=cover*(1.-smoothstep(reach-.18,reach+.06,radial))*(.025+.78*hair);
    compId=radial>.82?1:0;
    slope=(.20-.38*smoothstep(.7,1.,u))*side-.078+bend-.19*(age-.35)-.14*cos(7.*age+key);
    float dorsal=smoothstep(.05,.8,side);
    float gland=exp(-sq((root-.14)/.088))*dorsal;
    float tag=smoothstep(.675,.755,root+.083*(lock-.5)+.057*(rnd.z-.5));
    float dark=smoothstep(.54,.91,rnd.y+.15*dorsal+.74*gland+.21*(lock-.5)+.15*smoothstep(.43,.68,root));
    vec3 red=mix(vec3(.43,.055,.009),vec3(.72,.26,.072),wisp*.55+.42*(1.-smoothstep(-.9,.2,side)));
    red=mix(red,vec3(.23,.19,.16),s.modeParam);
    vec3 pigment=mix(red,vec3(.012,.007,.006),dark*smoothstep(.30,.56,t));
    pigment=mix(pigment,vec3(.92,.84,.71),tag);
    pigment*= (.24+.88*lock)*(.47+.74*rnd.x+.23*hair);
    if(s.colorMode==2 || uDebugMode==2)pigment=compId==1?vec3(.98,.4,.08):vec3(.07,.34,.83);
    return vec4(pigment,alpha);
}
vec4 furSample(vec3 p,vec3 n,float h,float hNorm,FurSpec s,
               out vec3 tangent,out vec3 albedo,out float rough,out int compId){
    float u=closestSpineU(p),r=regionalCoatHeight(u,s)+tailCoreRadius(u);
    vec3 q=p-tailSpine(u);
    float slope;
    vec4 layer=lockSample(u,q.y,q.z,r,floor(q.z*100.)+s.seed,.001,s,slope,compId);
    tangent=furFlowDir(p,n,s);
    albedo=layer.rgb;
    rough=compId==1?s.guardBeta:s.underBeta;
    return layer;
}
vec3 furShadeFibre(vec3 T,vec3 N,vec3 L,vec3 V,vec3 albedo,
                   float rough,float shadow,float scatter,int compId){
    float incidence=max(0.,.18+.82*dot(N,L));
    float gloss=exp(-sq((dot(T,L+V)+.11)/(rough*1.67)));
    return shadow*incidence*(albedo+vec3(.022*gloss))+
           scatter*sqrt(albedo)*max(0.,-dot(L,V));
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    vec2 uv=gl_FragCoord.xy/uResolution-.5;
    vec3 bg=uBgColor.x>=0.?uBgColor:vec3(.018,.032,.044)*(.42+1.38*exp(-5.*dot(uv,uv))+.41*uv.y);
    mat2 turn=rot(-swing());
    ro-=anchor;
    ro.xy=turn*ro.xy;
    rd.xy=turn*rd.xy;
    vec3 front=length(ro.yz)<.0001?vec3(0,0,1):normalize(vec3(0.,ro.yz));
    bool axial=length(ro.yz)<abs(ro.x-1.)*.72;
    vec3 up=vec3(0.,front.z,-front.y);
    vec3 light=normalize(vec3(-.36,.86,.54));
    if(s.lightMode==2)light=normalize(vec3(.92,.29,.09));
    if(s.lightMode==3)light=normalize(vec3(.12,.52,-.94));
    light.xy=turn*light.xy;
    float extent=.08+.39*s.lengthMul;
    float pixel=length(ro-vec3(1,0,0))*(uCamMode==1?.24:.6)/max(uResolution.y,1.);
    vec3 sum=vec3(0);
    float trans=1.;
    float den=min(-.00001,dot(rd,front));
    for(int i=0;i<88;i++){
        float z=(1.-(float(i)+.5)/44.)*extent;
        float dist=(z-dot(ro,front))/den;
        vec3 p=ro+dist*rd;
        float u=p.x/runLength();
        if(axial){
            u=ro.x>1.?1.13-1.20*float(i)/87.:1.20*float(i)/87.-.07;
            dist=(runLength()*u-ro.x)/(abs(rd.x)<.0001?.0001:rd.x);
            p=ro+dist*rd;
        }
        if(u<-.32||u>1.37||dist<0.)continue;
        // Correct depth so a bending spine carries all the locks with it.
        if(!axial)for(int j=0;j<2;j++){
            p=ro+rd*(dist+dot(localSpine(u),front)/den);
            u=p.x/runLength();
        }
        if(u<-.06||u>1.14)continue;
        vec3 axis=localSpine(u);
        float v=dot(p-axis,up),depth=dot(p-axis,front);
        float r=tailCoreRadius(u)+regionalCoatHeight(u,s);
        r*=sqrt(max(.00001,smoothstep(-.054,.024,u)*(1.-smoothstep( .964,1.136,u))));
        r*=1.+.22*(hash12(vec2(float(i),3.))-.5)*smoothstep(.79,1.,u);
        float radial=length(vec2(v,depth))/r;
        if(radial>1.49)continue;
        float slope;
        int id;
        vec4 layer=lockSample(u,v,depth,r,float(i)+s.seed,pixel,s,slope,id);
        if(layer.a<.001)continue;
        vec3 T=normalize(localSpine(u+.002)-localSpine(u-.002)+.00764*slope*up);
        vec3 N=normalize(v*up+depth*front+vec3(.00001,0,0));
        N=normalize(N-T*dot(T,N)*.72);
        float shadow=exp(-3.7*max(0.,1.-radial));
        float edge=smoothstep(.77,1.23,radial);
        vec3 lit=furShadeFibre(T,N,light,-rd,layer.rgb,id==1?s.guardBeta:s.underBeta,shadow,.65*edge,id)
                +layer.rgb*(vec3(.066,.086,.13)*(.44+.55*shadow))
                +sqrt(layer.rgb)*vec3(.52,.32,.16)*edge*max(0.,N.y-.66*N.z);
        if(uDebugMode==1)lit=T*.5+.5;
        if(uDebugMode==3)lit=vec3(float(i)/88.,radial,.2);
        float a=1.-exp(-layer.a*1.06*s.density);
        sum+=trans*a*lit;
        trans*=1.-a;
        if(trans<.016)break;
    }
    return sum+trans*bg;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    vec3 ro = length(uCamPos) > 1e-4 ? uCamPos : vec3(0.16, 0.18, 3.04);
    vec3 ta = uCamTarget;
    float fov = uCamFov > 1.0 ? uCamFov : uCamMode==1 ? 13.5 : 34.0;

    if(uCamMode==1) ta+=vec3(.32,-.03,0.);
    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);

    FurSpec s = furSpecDefault();
    vec3 offset=(uu*.17+vv*.26)/res.y;
    vec3 col=.5*(furRender(ro,normalize(rd*fl+offset),s)+furRender(ro,normalize(rd*fl-offset),s));
    col = acesToneMap(col);
    col = pow(col, vec3(1.0 / 2.2));
    if(uLightMode==1 || uColorMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor = vec4(col, 1.0);
}
