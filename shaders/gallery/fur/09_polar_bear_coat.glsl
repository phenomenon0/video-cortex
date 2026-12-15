#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-09-polar-bear-coat
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode;
uniform float uOpen;

// =============================================================================
// 09 · polarBearCoat — Polar bear (Ursus maritimus) dorsal shoulder coat
// =============================================================================
// Anatomical & optical grounding:
//   - Species / region: Polar bear (Ursus maritimus), dorsal shoulder / hump.
//   - Primary sources:
//     * Koon (1998), "Is polar bear hair fiber optic?", Applied Optics 37(15):
//       3198-3200, https://doi.org/10.1364/AO.37.003198
//       (Refutes UV fiber-optic waveguiding; measures 2-8 dB/mm visible
//       attenuation. Establishes that the white/ivory appearance comes from
//       unpigmented keratin + strong internal scattering at the porous hollow
//       medulla, over black skin.)
//     * Cui et al. (2018), "A Thermally Insulating Textile Inspired by Polar
//       Bear Hair", Adv. Mater. 30(14):1706807,
//       https://doi.org/10.1002/adma.201706807
//       (Documents the porous air-filled hollow medulla inside coarse guard
//       hairs over dense insulating underfur.)
//   - Rendering references:
//     * Yan et al. (2015), "Physically-Accurate Fur Reflectance", ACM TOG
//       https://doi.org/10.1145/2816795.2818080 (double-cylinder medulla
//       scattering lobe: isotropic medullary scattering + outer cuticle R).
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
//   uLightMode (int)    0=Hero studio, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode (int)    0=Natural ivory-white, 1=Neutral grayscale, 2=Layer ID (underfur/guard)
//   uDensity (float)    [0.35, 2.0] default 1.0
//   uLength (float)     [0.35, 2.0] default 1.0
//   uModeParam (float)  [0.0, 1.0]  0=clean Arctic ivory, 1=warmer weathered/sebum-tinted coat
//   uSeed (float)       stable disorder seed
//   uDebugMode (int)    0=Beauty, 1=Tangent, 2=Component ID, 3=Step budget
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

struct FurSpec {
    float furHeight;      // max guard-hair coat thickness
    float underFrac;      // underfur height fraction
    float layRatio;       // directional sweep/droop
    float guardFreq;      // coarse guard-hair tuft frequency
    float underFreq;      // dense fine underfur frequency
    float density;
    float betaGuard;
    float betaUnder;
    float weather;        // 0=clean ivory .. 1=warmer weathered yellow-ivory
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.furHeight = 0.135 * lenMul;
    s.underFrac = 0.48;
    s.layRatio  = 1.25;
    s.guardFreq = 26.0 * sqrt(denMul);
    s.underFreq = 58.0 * sqrt(denMul);
    s.density   = denMul;
    s.betaGuard = 0.22;
    s.betaUnder = 0.36;
    s.weather   = clamp(uModeParam, 0.0, 1.0);
    s.seed      = uSeed;
    s.colorMode = uColorMode;
    s.lightMode = uLightMode;
    return s;
}

// ------------------------------------------------------------------ hashing & 3D noise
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
// Section through the neck, scapular bulge and barrel of the rib cage.
float crest(float x){
    return .147*exp(-11.*(x+.18)*(x+.18))+.036*sin(x*3.-.7);
}
float furBaseSDF(vec3 p,FurSpec s){
    p.y-=crest(p.x);
    return length(vec2(p.y,p.z*1.04))-.56;
}
float furOuterBound(vec3 p,FurSpec s){return furBaseSDF(p,s)-s.furHeight*1.22;}
vec3 baseNormal(vec3 p,FurSpec s){
    vec2 e=vec2(.001,0);
    return normalize(vec3(furBaseSDF(p+e.xyy,s)-furBaseSDF(p-e.xyy,s),
    furBaseSDF(p+e.yxy,s)-furBaseSDF(p-e.yxy,s),
    furBaseSDF(p+e.yyx,s)-furBaseSDF(p-e.yyx,s))+vec3(0,1e-8,0));
}
float pulse(vec3 p){
    float a=2.*PI*fract(uTime/3.)-4.*p.x-2.6*p.z;
    return sin(a)+.32*sin(2.*a+4.*p.y);
}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    vec3 v=vec3(1.,-1.35,.03);
    return normalize(v-n*dot(v,n)+.04*n);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y);
}
// A cross-section through successive levels of the fleece. Trace the
// transverse coordinate back through the comb field before resolving fibres.
vec4 furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
               out vec3 tangent, out vec3 albedo, out float rough, out int compId) {
    float f=hNorm;
    float breeze=pulse(p)*(.9+.17*sin(10.*p.x+8.*p.y));
    float z=abs(p.z);
    float arch=crest(p.x);
    float row=floor(p.z/.0035);
    vec3 rnd=hash33(vec3(row,s.seed,13.));
    float slope=(1.40*z+.09)*s.layRatio/1.25;
    float q=p.y-arch+slope*p.x;
    float wind=min(f*f,1.21)*breeze;
    q-=s.furHeight*wind*.15;
    float region=noise2(vec2(p.x*5.,q*3.5)+s.seed+vec2(z*3.,1.2));
    q+=.059*(region-.5);
    float lock=noise2(vec2(p.x*17.+z*15.,q*19.+z*9.)+s.seed);
    float tuft=noise2(vec2(p.x*36.+z*28.,q*64.+z*24.)+1.25);
    q+=.009*(lock-.5)+.0022*(tuft-.5);
    float pitch=.004*26./s.guardFreq;
    float t=p.x/(s.furHeight*(.56+.60*rnd.z))+rnd.y+.28*noise2(vec2(q*10.,row));
    q+=.009*sin(t*3.2+rnd.x*6.)+.0018*sin(6.3*t+rnd.z*23.);
    float r=q/pitch+rnd.x;
    vec3 id=hash33(vec3(floor(r),row,floor(t)+s.seed));
    float u=clamp((fract(t)-.16*id.z)/(.68+.16*id.y),0.,1.);
    float height=.27+.38*lock+.29*tuft+.21*(id.x-.5)+.052*wind+.16*region+.095*smoothstep(.90,1.,id.x);
    // Compress stray crown fibres into the supporting layer near the dorsal part.
    float crown=1.-smoothstep(.08,.38,z);
    height=mix(min(height,1.185),.76+.10*(region-.5)+.06*wind+.18*(height-.75),crown);
    float tip=1.-smoothstep(height-mix(.125,.07,crown),height,f);
    float width=mix(.30,.063,smoothstep(.34,1.,u));
    // Approximate the pixel footprint across the comb, conserving mean coverage.
    float aa=min(.37,(uCamMode==1?.28:.72)/(max(1.,uResolution.y)*pitch));
    float w=min(.485,width+aa*.73);
    float shaft=(1.-smoothstep(.0,w,abs(fract(r)-.5-(.97-2.*w)*(id.y-.5))))*width/w;
    float occ=shaft*tip*smoothstep(0.,.24,u)*(1.-smoothstep(.60+.20*id.z,1.,u));
    float fleece=noise2(vec2(p.x*39.+z*47.,q*s.underFreq*2.));
    float wool=1.-smoothstep(.24,s.underFrac+.055*tuft+.07*(fleece-.5),f);
    compId=occ>wool?1:0;
    rough=compId==1?s.betaGuard:s.betaUnder;
    tangent=normalize(furFlowDir(p,n,s)+n*(.42-.29*f)+vec3(0,.23*(id.y-.5)+.18*breeze*f,0));
    albedo=mix(vec3(1.,.90,.73),vec3(.94,.71,.43),s.weather);
    albedo*=mix(.61+.32*fleece,mix(.56,1.28,id.z),smoothstep(.01,.22,occ))*(.29+.83*lock+.51*tuft);
    if(s.colorMode==2)albedo=compId==1?vec3(.86,.66,.32):vec3(.3,.44,.62);
    return vec4(albedo,max(wool,occ)*s.density);
}
// ------------------------------------------------------------------ Hollow-medulla fibre shading
// Combines outer keratin cuticle Fresnel R with Yan (2015) isotropic medullary
// scattering and depth-controlled TT forward transmission (no emissive white glow).
float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 furShadeFibre(vec3 T, vec3 N, vec3 L, vec3 V, vec3 albedo,
                   float rough, float shadow, float scatter, int compId) {
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float tI = asin(sI), tR = asin(sR);
    float th = 0.5 * (tI + tR), td = 0.5 * (tI - tR);

    vec3 Lp = L - T * sI, Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(0.5 + 0.5 * cphi);
    float shalf = sqrt(0.5 - 0.5 * cphi);
    float cd = max(cos(td), 0.28);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float F = 0.046 + 0.954 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    float tilt = 0.045;

    // 1. Crisp outer keratin cuticle reflection (R) - stronger on coarse guard hairs
    float rScale = (compId == 1) ? 0.26 : 0.14;
    vec3 R = vec3(F * rScale * chalf * gaussLobe(th + 2.0 * tilt, rough)) * norm;

    // 2. Hollow porous medulla internal scattering (Yan 2015 double-cylinder):
    //    Strong broad diffuse-like multiple scattering inside the hollow core
    //    gives polar bear fur its dense, chalky-silky opaque body without glowing.
    float nlWrap = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    float medPhase = 0.45 + 0.55 * cI;
    vec3 medullaDiff = albedo * nlWrap * medPhase * 0.72;

    // 3. Controlled forward transmission (TT) through unpigmented hollow guard tips:
    //    Bounded strictly by `scatter` (which decays with optical depth & black skin)
    //    so backlit edges show warm translucent depth without a white halo.
    float nTT = exp(-5.5 * chalf * chalf) * 0.40 + pow(shalf, 10.0) * 0.55;
    vec3 warmTint = albedo * vec3(1.02, 0.98, 0.90);
    vec3 TT = (1.0 - F) * warmTint * 0.28 * nTT * gaussLobe(th - tilt, rough * 0.85 + 0.08) * norm;

    vec3 spec = clamp(R, 0.0, 1.1) * 0.48;
    vec3 trans = clamp(TT, 0.0, 0.65) * scatter;

    return medullaDiff * shadow + spec * shadow + trans;
}

// ------------------------------------------------------------------ lighting rigs
void getLights(int mode, out vec3 L1, out vec3 C1, out vec3 L2, out vec3 C2, out vec3 amb) {
    if (mode == 1) {
        L1 = normalize(vec3(0.58, 0.72, 0.62));
        C1 = vec3(1.45);
        L2 = normalize(vec3(-0.70, 0.35, -0.45));
        C2 = vec3(0.52);
        amb = vec3(0.22);
    } else if (mode == 2) {
        L1 = normalize(vec3(0.92, 0.18, -0.32));
        C1 = vec3(1.85, 1.78, 1.68);
        L2 = normalize(vec3(-0.65, 0.45, 0.55));
        C2 = vec3(0.24, 0.27, 0.32);
        amb = vec3(0.11, 0.12, 0.14);
    } else if (mode == 3) {
        // Backlight: controlled rim illumination (cool Arctic sky fill + crisp rear sun)
        L1 = normalize(vec3(-0.22, 0.45, -0.88));
        C1 = vec3(1.95, 1.88, 1.76);
        L2 = normalize(vec3(0.55, 0.38, 0.74));
        C2 = vec3(0.32, 0.36, 0.42);
        amb = vec3(0.12, 0.14, 0.17);
    } else {
        // Hero studio lighting: crisp slightly warm key + cool Arctic sky fill
        L1 = normalize(vec3(0.60, 0.76, 0.56));
        C1 = vec3(1.42, 1.38, 1.32);
        L2 = normalize(vec3(-0.74, 0.40, -0.54));
        C2 = vec3(0.48, 0.56, 0.68);
        amb = vec3(0.19, 0.21, 0.24);
    }
}

vec3 studioBackdrop(vec3 ro,vec3 rd,FurSpec s){
    if(uBgColor.x>=0.)return uBgColor;
    return mix(vec3(.035,.084,.13),vec3(.26,.39,.46),smoothstep(-.4,.4,rd.x+.14*rd.y));
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    vec3 bg=studioBackdrop(ro,rd,s);
    vec3 L,C,L2,C2,A;
    getLights(s.lightMode,L,C,L2,C2,A);
    if(s.lightMode==0){
       L=normalize(vec3(-.79,.72,-.23)); C=vec3(2.6,2.17,1.69);
       A=vec3(.19,.23,.29);C2=vec3(.25,.35,.48); L2=normalize(vec3(.7,.1,.8));
    }
    float t=0.;
    for(int i=0;i<52;i++){
        float d=furOuterBound(ro+t*rd,s);
        if(d<.0005)break;
        t+=d*.72;
        if(t>10.)return bg;
    }
    float dt=.0035/max(.48,abs(rd.z));
    if(abs(rd.z)>.48){
        float level=(ro.z+t*rd.z)/.0035;
        t+=fract(-sign(rd.z)*(level-.5))*dt;
    }
    vec3 col=vec3(0);
    float tr=1.;
    for(int i=0;i<260;i++,t+=dt){
        vec3 p=ro+rd*t;
        float h=furBaseSDF(p,s);
        if(h<=0.){col+=tr*vec3(.019,.017,.016);tr=0.;break;}
        float f=h/s.furHeight;
        if(f>1.25||tr<.012)break;
        vec3 n=baseNormal(p,s),T,alb;
        float rough;int id;
        float rho=furSample(p,n,h,f,s,T,alb,rough,id).a;
        if(rho<.001)continue;
        float depth=max(.0,.91-f);
        float key=exp(-5.2*depth)*smoothstep(-.35,.43,dot(n,L));
        float rim=smoothstep(.48,1.05,f);
        vec3 lit=furShadeFibre(T,n,L,-rd,alb,rough,key,rim,id)*C
                +furShadeFibre(T,n,L2,-rd,alb,rough,exp(-2.*depth),.2*rim,id)*C2
                +alb*A*(.10+.89*f);
        if(uDebugMode==1)lit=T*.5+.5;
        if(uDebugMode==2)lit=id==1?vec3(.88,.7,.3):vec3(.28,.46,.68);
        if(uDebugMode==3)lit=vec3(float(i)/260.,f,.25);
        float alpha=1.-exp(-rho*3.12*dt/.0035);
        col+=tr*lit*alpha;tr*=1.-alpha;
    }
    return col+tr*bg;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    vec3 ro = (length(uCamPos) > 1e-4) ? uCamPos : vec3(.06,.52,2.22);
    vec3 ta = uCamTarget;
    if(length(ta)==0. && length(uCamPos)==0.) ta = vec3(0.,.381,0.);
    float fov = (uCamFov > 1.0) ? uCamFov : 26.;
    if(uCamMode==1) fov*=.4;

    vec3 fw=distance(ta,ro)<1e-5?vec3(0,0,-1):normalize(ta-ro);
    vec3 rt = normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    vec3 up = cross(rt, fw);
    float fl = 0.5 / tan(radians(fov) * 0.5);


    FurSpec s = furSpecDefault();
    // Stratify across the prevailing diagonal lay to filter subpixel tips.
    vec3 axis=(rt*.265+up*.285)/res.y;
    vec3 central=rt*uv.x+up*uv.y+fw*fl;
    vec3 col = .5*(furRender(ro,normalize(central-axis),s)
                   +furRender(ro,normalize(central+axis),s));
    if(uLightMode==1||uColorMode==1) col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    col = acesToneMap(col);
    col = pow(col, vec3(1.0 / 2.2));
    fragColor = vec4(col, 1.0);
}
