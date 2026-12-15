#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-08-sea-otter-coat
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode;

// =============================================================================
// 08 · seaOtterCoat — Sea otter (Enhydra lutris) ultra-dense pelage (dry & wet)
// =============================================================================
// Anatomical grounding:
//   - Species / region: Sea otter (Enhydra lutris), dorsal-lateral torso pelage.
//   - Primary sources:
//     * Williams, T. D., Allen, D. D., Groff, J. M., & Glass, R. L. (1992),
//       "An analysis of California sea otter (Enhydra lutris) pelage and
//       integument", Marine Mammal Science
//       https://doi.org/10.1111/j.1748-7692.1992.tb00120.x
//       (densest mammalian fur: ~100,000-160,000 hairs/cm^2; compound bundles
//       of 1 guard hair + 30-70 ultra-fine wavy underhairs 8-12 um wide,
//       underfur ~15-20 mm, guard hairs ~22-30 mm).
//     * Kenyon, K. W. (1969), "The sea otter in the Eastern Pacific Ocean",
//       North American Fauna https://doi.org/10.3996/nafa.68.0001
//       (interlocking underfur traps insulating air; wetted outer fibres
//       cohere by surface tension into parted, dark, sleek tufts over the
//       drier insulating underlayer).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Yan et al. (2015), ACM TOG https://doi.org/10.1145/2816795.2818080
//
// The flank is a nested ellipsoidal shell model. Resolved shafts represent
// groups of fibres at the optical surface. Underfur below is homogenized.
// uCamMode 1 inspects the nap at higher magnification.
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
//   uColorMode (int)    0=Natural sea otter, 1=Neutral grayscale, 2=Clump/Sheen diagnostic
//   uDensity (float)    [0.35, 2.0] default 1.0 (pelage density)
//   uLength (float)     [0.35, 2.0] default 1.0 (coat height)
//   uModeParam (float)  [0.0, 1.0]  0.0=Dry lofted pelage, 1.0=Wetted & parted pelage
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
    float furHeight;      // max coat height (underfur + guard tips)
    float underRatio;     // fraction of height occupied by dense underfur
    float strandFreq;     // fine pelage fibre frequency
    float clumpFreq;      // capillary wet-clump frequency
    float clumpAmt;       // independent surface clumping & parting [0, 1]
    float sheenAmt;       // independent water-film wet sheen & darkening [0, 1]
    float density;        // optical density multiplier
    float betaDry;        // dry fine-fibre roughness (soft plush sheen)
    float betaWet;        // wet-film clearcoat roughness (sleek specular)
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    float wet = clamp(uModeParam, 0.0, 1.0);
    // Wetted pelage compresses slightly in loft (~18%) as outer tips cohere
    s.furHeight  = 0.082 * lenMul * mix(1.0, 0.84, wet);
    s.underRatio = 0.74;
    s.strandFreq = 135.0 * sqrt(denMul);
    s.clumpFreq  = 9.5;
    // Independent physical levers: clumping ramps slightly ahead of full water film,
    // and can be decoupled in diagnostic mode (uColorMode == 2)
    s.clumpAmt   = smoothstep(0.0, 0.90, wet);
    s.sheenAmt   = smoothstep(0.10, 1.0, wet);
    s.density    = denMul;
    s.betaDry    = 0.28;
    s.betaWet    = 0.095;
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
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float fbm2(vec2 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = mat2(1.6, 1.2, -1.2, 1.6) * p;
        a *= 0.5;
    }
    return s;
}

const vec3 R=vec3(1.14,.54,.53);
float furBaseSDF(vec3 p,FurSpec s){return (length(p/R)-1.)*R.z;}
float furOuterBound(vec3 p,FurSpec s){return furBaseSDF(p,s)-s.furHeight;}
vec3 furFlowDir(vec3 p,vec3 n,FurSpec s){
    vec3 a=normalize(vec3(1,0,0)-n*n.x+vec3(0,0,.00001));
    return .8*a-.6*cross(n,a);
}
vec4 furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
               out vec3 tangent, out vec3 albedo, out float rough, out int compId) {
    vec3 q=normalize(p/R);
    vec2 st=vec2(asin(clamp(q.x,-1.,1.))*R.x,atan(q.y,q.z+.000001)*R.y);
    vec2 uv=mat2(.8,.6,-.6,.8)*st+vec2(s.seed*.17,.23);
    float wet=s.clumpAmt;
    float m=vnoise2(uv*vec2(6.,9.));
    uv.y+=.051*(m-.5)+.006*(vnoise2(uv*vec2(21.,33.))-.5);
    float tuft=fbm2(uv*vec2(16.,52.));
    float part=vnoise2(uv*vec2(24.,82.)*(s.clumpFreq/9.5)+tuft*.48);
    // A gradient in the meniscus field contracts upper fibres into wet locks.
    float gradient=vnoise2(uv*vec2(24.,82.)*(s.clumpFreq/9.5)+tuft*.48+vec2(0,.14))-part;
    uv.y-=wet*hNorm*.018*gradient;
    float rise=hNorm-.38*(tuft-.47)+wet*.50*(.66-part);
    float layerAngle=(hash12(vec2(hNorm,11.))-.5)*(.49-.41*wet);
    uv.y+=uv.x*layerAngle;
    float layer=floor(hNorm*42.+.1);
    vec2 pitch=vec2(.033,.0036)*vec2(s.furHeight/.082,135./s.strandFreq);
    vec2 xy=uv/pitch+layer*vec2(4.357,19.31);
    float cover=0.,tone=.35,tilt=0.,tip=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(xy)+vec2(i,j);
        vec3 a=hash33(vec3(id,layer));
        vec2 d=xy-id-a.xy;
        float t=d.x/(.5+.49*a.z)+.5;
        if(t<=0.||t>=1.)continue;
        vec3 b=hash33(vec3(id.yx,layer+71.));
        float bend=(b.x-.5)*1.35;
        float slope=(b.y-.5)*1.45;
        float y=d.y-(slope+bend*(t-.5))*(t-.5);
        float w=.078*(1.-smoothstep(.55,1.,t))*(.6+.7*a.y);
        float aa=clamp(.37/max(uResolution.y,1.)/pitch.y*(uCamMode==1?.4:1.),.035,.31);
        float c=smoothstep(-aa,aa,y+w)-smoothstep(-aa,aa,y-w);
        c*=smoothstep(.0,.19,t)*(1.-smoothstep(.60+.36*a.x,.72+.36*a.x,rise));
        if(c>cover){cover=c;tone=b.z;tilt=slope+2.*bend*(t-.5);tip=t;}
    }
    float plush=1.-smoothstep(s.underRatio-.27,s.underRatio-.01,rise+wet*(.56-part)*.55);
    float guard=smoothstep(.52,.78,hNorm);
    guard*=smoothstep(.0,.22,cover);
    compId=guard>.15?1:0;
    vec3 flow=furFlowDir(p,n,s);
    tangent=normalize(flow+n*(.42-.28*tip)*(1.-.6*wet)+cross(n,flow)*(-.9*layerAngle+.16*tilt+.95*(tuft-.5)));
    float film=s.sheenAmt*smoothstep(.32,.7,hNorm)*(.44+.56*smoothstep(.08,.52,cover));
    rough=mix(s.betaDry,s.betaWet,film);
    vec3 base=mix(vec3(.028,.014,.008),vec3(.13,.072,.042),m);
    albedo=base*(.13+tuft*1.6)*(.22+tone*1.36);
    albedo+=vec3(.37,.35,.32)*smoothstep(.85,1.,tone)*smoothstep(.12,.88,tip)*guard;
    albedo*=1.-.63*film;
    if(s.colorMode==2)albedo=mix(mix(vec3(.04,.09,.22),vec3(.84,.5,.16),tuft),vec3(.11,.77,.81),guard);
    return vec4(albedo,min(1.,(plush*.38+cover)*s.density));
}
// ------------------------------------------------------------------ Marschner + independent wet-film clearcoat
float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 fibrePigment(vec3 c, float beta) {
    float b2 = beta * beta;
    float k = 5.969 - 0.215 * beta + 2.532 * b2 - 10.73 * b2 * beta + 5.574 * b2 * b2;
    vec3 l = log(clamp(c, 1e-4, 0.999)) / k;
    return l * l;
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

    // Derive independent wet-film weight from roughness transition (rough -> betaWet)
    float wetFilm = clamp((0.28 - rough) / 0.185, 0.0, 1.0);

    float F = 0.045 + 0.955 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    vec3 sigma = fibrePigment(albedo, max(rough, 0.14));
    float ct = sqrt(max(1.0 - (1.0 - cd * cd) / 2.4, 0.22));
    vec3 A1 = exp(-sigma * (0.85 + 0.35 * chalf * chalf) / ct);

    float tilt = 0.040;
    // Dry plush cuticle reflection (broad, velvety)
    vec3 R_dry = vec3(F * 0.22 * chalf * gaussLobe(th + 2.0 * tilt, max(rough, 0.20))) * norm;
    // Independent water-film clearcoat reflection (tight, sleek, high grazing Fresnel)
    float Fw = 0.035 + 0.965 * pow(clamp(1.0 - max(dot(N, V), 0.0), 0.0, 1.0), 3.6);
    vec3 R_wet = vec3((0.40 * F + 0.60 * Fw) * 0.31 * chalf * gaussLobe(th + tilt, 0.078)) * norm;
    vec3 R = mix(R_dry, R_wet, wetFilm);

    float nTT = exp(-8.0 * chalf * chalf) * 0.45 + pow(shalf, 16.0) * 0.65;
    vec3 TT = (1.0 - F) * (1.0 - F) * A1 * sqrt(A1) * 0.32 * nTT * gaussLobe(th - tilt, 0.65 * rough + 0.05) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * 0.12 * A1 * A1 * (0.4 + 0.6 * chalf) * gaussLobe(th - 3.0 * tilt, 2.0 * max(rough, 0.16)) * norm;

    // Velvety dry multiple scattering vs suppressed wet diffuse
    float nl = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    float velvetRim = pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 2.4) * (1.0 - wetFilm) * 0.32;
    vec3 diff = albedo * ((0.52 * nl + 0.48 * cI * nl) * 0.92 + velvetRim * nl);

    vec3 spec = clamp(R + TRT, 0.0, 2.25) * mix(0.42, 1.25, wetFilm);
    vec3 trans = clamp(TT, 0.0, 1.1) * scatter;

    return (diff + spec) * shadow + trans;
}

vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    float a=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(-.36+1.14*cos(a),.66,.52+.49*sin(a)));
    if(s.lightMode==2)L=normalize(vec3(.91,.51,-.12));
    if(s.lightMode==3)L=normalize(vec3(-.32,.68,-.75));
    vec3 bg=uBgColor.x>=0.?uBgColor:mix(vec3(.013,.034,.048),vec3(.16,.22,.23),smoothstep(-.42,.42,rd.y-.19*rd.x));
    vec3 acc=vec3(0);
    float tr=1.;
    vec3 o=ro/R,v=rd/R;
    float A=dot(v,v),B=dot(o,v),C=dot(o,o);
    for(int i=0;i<43;i++){
        float H=1.-float(i)/42.;
        float radius=1.+s.furHeight*H/R.z;
        float D=B*B-A*(C-radius*radius);
        if(D<=0.||tr<.015)break;
        float t=(-B-sqrt(D))/A;
        if(t<0.)continue;
        vec3 p=ro+t*rd,n=normalize(p/(R*R));
        vec3 T,alb;
        int kind;
        float rough;
        float opacity=furSample(p,n,H*s.furHeight,H,s,T,alb,rough,kind).a;
        if(i==42)opacity=1.;
        if(opacity<.0001)continue;
        float nl=dot(n,L);
        float sh=exp(-3.75*(1.-H)/max(.32,nl+.35))*smoothstep(-.22,.34,nl);
        float rim=pow(1.-clamp(dot(n,-rd),0.,1.),3.);
        vec3 lit=furShadeFibre(T,n,L,-rd,alb,rough,sh,H*.28,kind)*vec3(2.35,2.28,2.13);
        // The sky strip reflects from shallow, exposed sections of shaft.
        vec3 sky=normalize(vec3(-.48,.74,-.46));
        float glint=dot(T,normalize(sky-rd));
        float side=dot(T,normalize(L-rd));
        float gloss=exp(-72.*glint*glint)*max(0.,dot(n,sky)+.41);
        float key=exp(-58.*side*side)*sh;
        if(s.lightMode>=2)lit+=alb*H*.26+gloss*vec3(.11,.15,.2);
        lit+=H*H*(gloss*vec3(.17,.22,.29)+key*vec3(.102,.096,.089));
        lit+=vec3(.0015)+alb*(.16+.16*H)*vec3(.8,.95,1.15)+rim*vec3(.19,.28,.36)*H*H;
        if(uDebugMode==1)lit=.5+.5*T;
        if(uDebugMode==2)lit=kind==1?vec3(.25,.82,.86):vec3(.84,.55,.22);
        if(uDebugMode==3)lit=vec3(1.-H,H,.2);
        acc+=tr*opacity*lit;
        tr*=1.-opacity;
    }
    return acc+tr*bg;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main() {
    FurSpec s = furSpecDefault();
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    vec3 ro = (length(uCamPos) > 1e-4) ? uCamPos : vec3(-0.28, 0.35, 1.85);
    vec3 ta = uCamTarget;
    if(length(uCamPos)+length(ta)<.0001) ta=vec3(.04,uCamMode==1?.24:.145,.42);
    float fov = (uCamFov > 1.0) ? uCamFov : (uCamMode==1?10.:25.);

    vec3 ww = length(ta-ro)>.00001?normalize(ta-ro):vec3(0,0,-1);
    vec3 uu = normalize(cross(ww, abs(ww.y)>.999?vec3(1,0,0):vec3(0,1,0)));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);


    // Rotated subpixel samples integrate foreshortened strands at the shoulder.
    vec3 col=vec3(0.);
    vec2 offset=vec2(.375,.125);
    for(int k=0;k<4;k++){
        vec2 xy=uv+offset/res.y;
        col+=.25*furRender(ro,normalize(xy.x*uu+xy.y*vv+fl*ww),s);
        offset=vec2(-offset.y,offset.x);
    }
    if (uDebugMode == 0) {
        col = acesToneMap(col);
        col = pow(col, vec3(1.0 / 2.2));
    }
    if(uLightMode==1 || uColorMode==1) col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor = vec4(col, 1.0);
}
