#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-10-porcupine-quills-fur
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 10 · porcupineQuillsFur — North American porcupine (Erethizon dorsatum)
//      rump / dorsal defence zone: hollow barbed quills emerging through soft
//      woolly underfur and long yellow-tipped guard hairs
// =============================================================================
// Anatomical grounding:
//   - Species / region: North American porcupine (Erethizon dorsatum), dorsal
//     rump / lower-back rosette zone where defensive quills are densest and
//     longest, anchored beneath a bed of dark underfur and long guard hairs.
//   - Primary sources:
//     * Woods (1973), "Erethizon dorsatum", Mammalian Species 29:1-6
//       https://doi.org/10.2307/3504036
//       (~30,000 modified hollow hairs / quills, 25-75 mm long on rump, 1-2 mm
//       diameter, fusiform white shaft with dark aposematic tip, emerging
//       through dark woolly underfur and longer yellow-tipped guard hairs).
//     * Cho et al. (2012), "Microstructured barbs on the North American
//       porcupine quill enable easy tissue penetration and difficult removal",
//       PNAS 109(52):21289-21294 https://doi.org/10.1073/pnas.1216441109
//       (micro-barbed dark distal tip over smooth hollow keratin shaft tapering
//       into a narrow follicular root socket).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Hart (1996), "Sphere Tracing: A Geometric Method for the Antialiased
//       Ray Tracing of Implicit Surfaces", Visual Computer
//
// Artistic approximations (flagged explicitly):
//   - Body form is an idealized curved dorsal rump dome rather than a full
//     porcupine mesh.
//   - Quill count and shaft diameter are scaled for clear individual silhouette
//     and root-anchoring readability at hero and close-up framing while
//     preserving the anatomical fusiform taper, aposematic white-to-black tip
//     banding, and three-component separation (quills, underfur, guard hairs).
//
// Analytic ray projection of bowed fibres in follicle groups.
// ACES fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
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
//   uResolution (vec2)  viewport px
//   uCamPos, uCamTarget (vec3), uCamFov (float, deg)
//   uLightMode (int)    0=Hero studio, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode (int)    0=Natural coat+quills, 1=Neutral grayscale, 2=Quill/Fur component ID
//   uDensity (float)    [0.35, 2.0] default 1.0 (quill & fur density)
//   uLength (float)     [0.35, 2.0] default 1.0 (quill & fur length)
//   uModeParam (float)  [0.0, 1.0]  0=relaxed swept quills, 1=erect defensive quills (default 0.35)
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
    float furHeight;      // soft underfur + guard-hair bed thickness
    float quillLength;    // maximum quill shaft length
    float quillFreq;      // 3D lattice frequency for quill roots
    float quillRadius;    // mid-shaft quill radius
    float quillErect;     // 0=swept back, 1=bristling erect
    float density;        // density multiplier
    float lengthMul;      // length multiplier
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    // Default semi-erect (0.46) when uModeParam == 0 so quills & fur both read clearly,
    // while allowing full sweep from relaxed (0.01) to bristling erect (1.0).
    float erect = (uModeParam > 0.001) ? clamp(uModeParam, 0.0, 1.0) : 0.46;
    s.furHeight   = 0.135 * mix(0.60, 1.45, clamp((lenMul - 0.35) / 1.65, 0.0, 1.0));
    s.quillLength = 0.245 * lenMul;
    s.quillFreq   = 7.2 * pow(denMul, 0.34);
    s.quillRadius = 0.0054 * mix(1.10, 0.86, clamp((denMul - 0.35) / 1.65, 0.0, 1.0));
    s.quillErect  = erect;
    s.density     = denMul;
    s.lengthMul   = lenMul;
    s.seed        = uSeed;
    s.colorMode   = uColorMode;
    s.lightMode   = uLightMode;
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
        f.z
    );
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

// ------------------------------------------------------------------ anatomical base form
// Curved North American porcupine dorsal rump dome (wider caudally, arched spine).
float furBaseSDF(vec3 p, FurSpec s) {
    vec3 q = p - vec3(0.0, -0.04, 0.0);
    // Curved dorsal rump dome (wider caudally, arched spine)
    vec3 r = vec3(0.72, 0.50, 0.56);
    vec3 qn = q / r;
    float k0 = length(qn);
    float k1 = length(qn / r);
    float dEll = k0 * (k0 - 1.0) / max(k1, 1e-4);
    float spine = 0.014 * exp(-q.z * q.z * 5.0) * smoothstep(-0.25, 0.35, q.y);
    return dEll - spine;
}

float furOuterBound(vec3 p, FurSpec s) {
    return furBaseSDF(p, s) - max(s.quillLength * 1.08, s.furHeight * 1.15);
}

vec3 baseNormal(vec3 p, FurSpec s) {
    vec2 e = vec2(2.0e-3, -2.0e-3);
    return normalize(
        e.xyy * furBaseSDF(p + e.xyy, s) +
        e.yyx * furBaseSDF(p + e.yyx, s) +
        e.yxy * furBaseSDF(p + e.yxy, s) +
        e.xxx * furBaseSDF(p + e.xxx, s)
    );
}

// ------------------------------------------------------------------ regional flow field
// Quills & dorsal fur sweep caudally (-X toward the tail/rump) and slightly downward
// off the spine midline, creating a classic protective rosette fan when viewed from
// side and rear profiles.
vec3 furFlowDir(vec3 p, vec3 n, FurSpec s) {
    // Caudal sweep toward -X, fanning smoothly laterally away from dorsal midline (z = 0)
    vec3 desired = normalize(vec3(-0.86, -0.32, 0.48 * clamp(p.z / 0.45, -1.0, 1.0)));
    vec3 t = desired - n * dot(desired, n);
    float tl = length(t);
    if (tl < 1e-3) t = normalize(cross(n, vec3(0.0, 0.0, 1.0)));
    else t /= tl;
    return t;
}

// ------------------------------------------------------------------ Component 2: Soft Underfur + Guard Hairs
// Seamless 3D tri-axis / tangent-plane strand noise so the fur bed has zero seams.
void nearestStrand3D(vec3 p, float jitter, out float dist, out vec3 rndOut) {
    vec3 i = floor(p), f = p - i;
    float md = 8.0;
    vec3 bestR = vec3(0.5);
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 r = hash33(i + g);
                vec3 d = g + 0.5 + jitter * (r - 0.5) - f;
                float l2 = dot(d, d);
                if (l2 < md) {
                    md = l2;
                    bestR = r;
                }
            }
        }
    }
    dist = sqrt(md);
    rndOut = bestR;
}

vec4 furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
               out vec3 tangent, out vec3 albedo, out float rough, out int compId) {
    vec3 flow = furFlowDir(p, n, s);
    vec3 side = normalize(cross(n, flow));

    // Back-trace curved hair trajectory to exact skin root
    float backSweep = h * 1.38 * (0.38 + 0.62 * hNorm * hNorm);
    vec3 pRoot = p - flow * backSweep;
    float dRoot = furBaseSDF(pRoot, s);
    pRoot -= n * dRoot;

    // Organic shaggy tuft clumping + subtle wool crimp wave
    float clump = fbm3(pRoot * 7.2 + vec3(s.seed, 1.9, 3.4));
    vec3 clumpShift = side * ((clump - 0.5) * 0.042 * hNorm) + flow * ((clump - 0.5) * 0.018 * hNorm);
    float wavePh = hNorm * 5.0 + clump * TAU;
    vec3 pQuery = pRoot + clumpShift + side * (0.008 * sin(wavePh) * hNorm);

    // Layer A: Dense fine dark woolly underfur (lower 65% of furHeight)
    float uFreq = 70.0 * sqrt(s.density);
    float dUnder; vec3 rUnder;
    nearestStrand3D(pQuery * uFreq + vec3(s.seed * 2.3), 0.85, dUnder, rUnder);
    float uLen = (0.44 + 0.30 * rUnder.x) * (0.84 + 0.30 * clump);
    float uRad = mix(0.54, 0.14, clamp(hNorm / max(uLen, 0.06), 0.0, 1.0));
    float occUnder = (hNorm < uLen) ? (1.-smoothstep(uRad-0.12,uRad+0.16,dUnder)) : 0.0;
    // Thin basal skin-packing layer only right at skin so strands remain crisp
    float basePack = (1.-smoothstep(0.02,0.22,hNorm)) * 0.78;
    float densUnder = clamp(max(occUnder * 0.92, basePack), 0.0, 1.0);

    // Layer B: Long slender coarse guard hairs projecting through underfur (2 interleaved scales)
    float gFreq1 = 50.0 * sqrt(s.density);
    float dG1; vec3 rG1;
    nearestStrand3D(pQuery * gFreq1 + vec3(11.3, 5.7, s.seed * 4.1), 0.88, dG1, rG1);
    float gFreq2 = 78.0 * sqrt(s.density);
    float dG2; vec3 rG2;
    nearestStrand3D(pQuery * gFreq2 + vec3(23.1, s.seed * 3.7, 9.4), 0.86, dG2, rG2);

    float tuftEnv = 0.74 + 0.34 * clump;
    float gLen1 = clamp((0.68 + 0.38 * rG1.x) * tuftEnv, 0.38, 1.05);
    float gLen2 = clamp((0.58 + 0.36 * rG2.x) * tuftEnv, 0.34, 1.00);
    float gRad1 = mix(0.44, 0.05, pow(clamp(hNorm / max(gLen1, 0.06), 0.0, 1.0), 1.15));
    float gRad2 = mix(0.40, 0.05, pow(clamp(hNorm / max(gLen2, 0.06), 0.0, 1.0), 1.15));
    float occG1 = (hNorm < gLen1 && rG1.z > 0.14) ? (1.-smoothstep(gRad1-0.10,gRad1+0.13,dG1)) : 0.0;
    float occG2 = (hNorm < gLen2 && rG2.z > 0.22) ? (1.-smoothstep(gRad2-0.10,gRad2+0.13,dG2)) : 0.0;
    float occGuard = max(occG1, occG2 * 0.90);
    vec3 rGuard = (occG1 >= occG2) ? rG1 : rG2;
    float gLen = (occG1 >= occG2) ? gLen1 : gLen2;

    bool isGuard = (occGuard > densUnder * 0.65) && (hNorm > 0.18);
    float density = clamp(max(densUnder * 0.90, occGuard), 0.0, 1.0);
    density *= (1.-smoothstep(0.82,1.03,hNorm)) * clamp(s.density, 0.35, 2.0);

    // Fibre tangent
    vec3 jitter = ((isGuard ? rGuard : rUnder) - 0.5);
    float lift = isGuard ? mix(0.68, 0.24, hNorm) : mix(0.84, 0.42, hNorm);
    tangent = normalize(flow + n * lift + side * (jitter.y * 0.30 + 0.12 * cos(wavePh)));

    if (s.colorMode == 1) {
        // Neutral comparable grayscale
        float v = isGuard ? mix(0.32, 0.56, smoothstep(0.50, 0.95, hNorm / max(gLen, 0.1))) : mix(0.22, 0.34, hNorm);
        albedo = vec3(v);
        rough = isGuard ? 0.18 : 0.38;
        compId = isGuard ? 2 : 1;
    } else if (s.colorMode == 2) {
        // Explicit Quill/Fur component ID diagnostic
        albedo = isGuard ? vec3(0.86, 0.56, 0.18) : vec3(0.16, 0.52, 0.68);
        rough = 0.30;
        compId = isGuard ? 2 : 1;
    } else {
        // Natural Erethizon dorsatum pelage: deep charcoal-brown woolly underfur +
        // dark guard hairs tipped with characteristic pale straw-yellow/ivory bands
        vec3 underCol  = mix(vec3(0.038, 0.030, 0.024), vec3(0.088, 0.072, 0.056), rUnder.y) * mix(0.60, 1.0, hNorm);
        vec3 guardBase = mix(vec3(0.048, 0.038, 0.030), vec3(0.105, 0.084, 0.062), rGuard.y);
        vec3 guardTip  = mix(vec3(0.56, 0.50, 0.30), vec3(0.78, 0.70, 0.44), rGuard.z);
        float tipBand  = smoothstep(0.56, 0.86, hNorm / max(gLen, 0.1));
        vec3 guardCol  = mix(guardBase, guardTip, tipBand);

        albedo = isGuard ? guardCol : underCol;
        rough  = isGuard ? 0.18 : 0.40;
        compId = isGuard ? 2 : 1;
    }

    return vec4(albedo, density);
}

// ------------------------------------------------------------------ Fibre shading (Marschner/Chiang)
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

    float F = 0.046 + 0.954 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    vec3 sigma = fibrePigment(albedo, rough);
    float ct = sqrt(max(1.0 - (1.0 - cd * cd) / 2.4, 0.22));
    vec3 A1 = exp(-sigma * (0.85 + 0.35 * chalf * chalf) / ct);

    float tilt = 0.04;
    vec3 R = vec3(F * 0.20 * chalf * gaussLobe(th + 2.0 * tilt, rough)) * norm;
    float nTT = exp(-7.5 * chalf * chalf) * 0.45 + pow(shalf, 14.0) * 0.65;
    vec3 TT = (1.0 - F) * (1.0 - F) * A1 * sqrt(A1) * 0.35 * nTT * gaussLobe(th - tilt, 0.65 * rough + 0.05) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * 0.12 * A1 * A1 * (0.4 + 0.6 * chalf) * gaussLobe(th - 3.0 * tilt, 2.0 * rough) * norm;

    float nl = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    vec3 diff = albedo * (0.58 * nl + 0.42 * cI * nl) * 0.88;
    vec3 spec = clamp(R + TRT, 0.0, 1.2) * (compId == 2 ? 0.42 : 0.22);
    vec3 trans = clamp(TT, 0.0, 1.0) * scatter * 0.55;
    return diff * shadow + spec * shadow + trans;
}

// ------------------------------------------------------------------ lighting rigs
void getLights(int mode, out vec3 L1, out vec3 C1, out vec3 L2, out vec3 C2, out vec3 amb) {
    if (mode == 1) {
        L1 = normalize(vec3(0.58, 0.72, 0.62));
        C1 = vec3(1.55);
        L2 = normalize(vec3(-0.70, 0.35, -0.45));
        C2 = vec3(0.55);
        amb = vec3(0.22);
    } else if (mode == 2) {
        L1 = normalize(vec3(0.92, 0.18, -0.32));
        C1 = vec3(2.10, 2.02, 1.90);
        L2 = normalize(vec3(-0.65, 0.45, 0.55));
        C2 = vec3(0.22, 0.24, 0.28);
        amb = vec3(0.10);
    } else if (mode == 3) {
        L1 = normalize(vec3(-0.22, 0.48, -0.88));
        C1 = vec3(2.35, 2.25, 2.10);
        L2 = normalize(vec3(0.55, 0.35, 0.75));
        C2 = vec3(0.32, 0.34, 0.38);
        amb = vec3(0.11);
    } else {
        L1 = normalize(vec3(0.62, 0.74, 0.58));
        C1 = vec3(1.68, 1.60, 1.48);
        L2 = normalize(vec3(-0.72, 0.38, -0.58));
        C2 = vec3(0.58, 0.64, 0.74);
        amb = vec3(0.20, 0.21, 0.23);
    }
}

float cone;
vec3 anchor(float j,int count){
    float x=2.*(j+.5)/float(count)-1.;
    float r=sqrt(max(0.,1.-x*x)),phi=j*2.39996323;
    return vec3(x,r*cos(phi),r*sin(phi));
}
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec3 woods(vec3 d){
    if(uBgColor.x>=0.) return uBgColor;
    vec3 p=d*4.+vec3(14.,4.,8.);
    float f=fbm3(p*vec3(2.,.7,1.));
    return mix(vec3(.011,.025,.032),vec3(.19,.23,.16),smoothstep(.27,.84,f+.21*d.y));
}
struct Layer {float t; vec4 c;};
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
    vec3 key,kc,fill,fc,amb;
    getLights(s.lightMode,key,kc,fill,fc,amb);
    vec3 col=woods(rd);
    if(s.lightMode==0){
        key=normalize(vec3(.48,.85,.58));
        kc=vec3(1.92,1.62,1.24);
        fill=normalize(vec3(-.65,.52,-.75));
        fc=vec3(.67,.82,1.08);
        amb=vec3(.18,.20,.24);
    }
    vec3 radii=vec3(.72,.50,.56), center=vec3(0,-.04,0);
    vec3 O=(ro-center)/radii,D=rd/radii;
    float b=dot(O,D),a=dot(D,D),det=b*b-a*(dot(O,O)-1.);
    float stop=100.;
    if(det>0. && b<0.){
        stop=(-b-sqrt(det))/a;
        vec3 p=ro+stop*rd, n=normalize((p-center)/radii/radii);
        vec3 T,alb; float rough;int id;
        vec4 wool=furSample(p,n,.04,.32,s,T,alb,rough,id);
        col=alb*(.09+.24*max(dot(n,key),0.))*(.65+.35*wool.w);
        if(uDebugMode==1)col=.5+.5*T;
        if(uDebugMode==2 || s.colorMode==2)col=vec3(.16,.52,.68);
    }
    Layer front=Layer(stop,vec4(col,1.)), mid=front,rear=front;
    float phase=TAU*fract(uTime/3.);
    int count=int(940.*s.density);
    float checks=0.;
    vec4 tail=vec4(0);float trans=1.;
    // Equal-area spherical spiral mapped onto the dorsal ellipsoid.
    for(int i=0;i<1880;i++){
        if(i>=count)break;
        float j=float(i);
        vec3 unit=anchor(j,count);
        vec3 patchP=center+radii*unit;
        vec3 w=patchP-ro;
        float z=dot(w,rd);
        vec3 lateral=w-rd*z;
        if(dot(lateral,lateral)>sq(.40*s.lengthMul+.09) || z>stop+.4*s.lengthMul+.09)continue;
        vec3 rnd=hash33(vec3(j,13.7,s.seed));
        vec3 n=normalize(unit/radii);
        vec3 flow=furFlowDir(patchP,n,s),side=cross(n,flow);
        float rise=.5-.5*cos(phase+.94*patchP.x+.33*patchP.z);
        float lift=sat(s.quillErect+.35*(rise-.5)*2.);
        float region=.75+.25*smoothstep(-.25,.28,patchP.y);
        float ang=.28+.99*lift+.21*(rnd.x-.5);
        vec3 axis=n*sin(ang)+flow*cos(ang);
        float len=s.quillLength*region*(.76+.45*rnd.y);
        vec3 v=axis*len;
        vec3 dv=v-dot(v,rd)*rd;
        float u=sat(-dot(dv,lateral)/max(dot(dv,dv),1e-8));
        vec3 delta=lateral+u*dv;
        if(dot(delta,delta)>sq(.12/sqrt(s.density)+.33*s.lengthMul))continue;
        checks++;
        for(int k=0;k<29;k++){
            bool q=k==0, guard=k>0 && k<12;
            if(q && patchP.y<-.24)continue;
            vec3 h=hash33(vec3(j,float(k)+5.1,s.seed+9.));
            vec3 g=hash33(vec3(j+7.,float(k)+.72,s.seed));
            vec3 offset=(flow*(h.x-.5)+side*(h.y-.5))*(q?.041:.084)/sqrt(s.density);
            vec3 foot=normalize(unit+offset/radii);
            vec3 root=center+radii*foot;
            vec3 N=normalize(foot/radii);
            vec3 F=furFlowDir(root,N,s),B=cross(N,F);
            float theta=q?ang:(guard?.32+.36*lift:.36)+.46*(g.x-.5)+.25*(rnd.z-.5);
            float L=q?len:s.lengthMul*(guard?.17+.19*h.z:.065+.11*h.z);
            vec3 T=normalize(N*sin(theta)+F*cos(theta)+B*((g.y-.5)*(q?.17:.52)+.19*(rnd.z-.5)));
            vec3 bend=(N*cos(theta)-F*sin(theta))*(q?.034:.105)+B*(g.z-.5)*(q?.05:.19);
            vec3 start=root-.006*N-ro;
            vec3 dir=L*T;
            vec3 line=dir-dot(dir,rd)*rd;
            float t=sat(-dot(start,line)/max(dot(line,line),1e-9));
            vec3 X=start+t*dir;
            vec3 gap=X-rd*dot(X,rd);
            if(dot(gap,gap)>sq(.014+L*length(bend)))continue;
            // Near end-on, seed the solve from the closer half of the bow.
            if(dot(line,line)<.24*L*L){
                vec3 halfA=.5*dir+bend*L,halfB=dir-halfA;
                halfA-=rd*dot(rd,halfA); halfB-=rd*dot(rd,halfB);
                float ta=sat(-dot(start,halfA)/max(dot(halfA,halfA),1.e-9));
                float tb=sat(-dot(start+halfA,halfB)/max(dot(halfB,halfB),1.e-9));
                vec3 base=start-rd*dot(rd,start);
                t=length(base+ta*halfA)<length(base+halfA+tb*halfB)?.5*ta:.5+.5*tb;
            }
            for(int m=0;m<3;m++){
                X=start+L*t*(T+4.*(1.-t)*bend);
                line=L*(T+4.*(1.-2.*t)*bend);
                line-=rd*dot(rd,line);
                t=sat(t-dot(X,line)/max(dot(line,line),1e-9));
            }
            X=start+L*t*(T+4.*(1.-t)*bend);
            float depth=dot(X,rd);
            if(depth<=0. || depth>stop || (depth>rear.t && trans<.002))continue;
            gap=X-rd*depth;
            float radius=q?s.quillRadius*(.73+.46*h.z)*(.43+.57*smoothstep(0.,.29,t))*(1.-pow(t,4.)):
                (guard?.00075:.00122)*(.77+.45*g.y)*(1.-t*t*t);
            float focus=abs(depth-2.15);
            float px=max(.0001,cone*depth)+.0021*smoothstep(.09,.86,focus);
            float dist=length(gap);
            float alpha=sat(.5+(radius-dist)/px)-sat(.5+(-radius-dist)/px);
            if(alpha<=0.)continue;
            T=normalize(T+4.*(1.-2.*t)*bend);
            vec3 across=normalize(cross(T,rd)+vec3(1.e-7));
            float edge=clamp(-dot(across,gap)/max(radius,px*.5),-.999,.999);
            vec3 normal=across*edge+cross(T,across)*sqrt(1.-edge*edge);
            float height=max(0.,dot(N,X+ro-root));
            float occl=.075+.925*smoothstep(.0,.172*s.lengthMul,height);
            occl*=.64+.36*smoothstep(.14,.89,t);
            float sun=smoothstep(-.36,.63,dot(N,key));
            float rim=smoothstep(-.3,.55,dot(N,fill));
            vec3 c;
            if(q){
                float band=smoothstep(.67+.12*g.z,.74+.12*g.z,t);
                vec3 pigment=mix(mix(vec3(.49,.39,.23),vec3(.85,.8,.68),h.y),vec3(.026,.013,.009),band);
                float gloss=pow(max(0.,dot(normal,normalize(key-rd))),36.);
                c=pigment*(amb*.61+sun*kc*(.063+.84*max(0.,dot(normal,key)))+rim*fc*max(0.,dot(normal,fill)));
                c*=.96+.04*sin(edge*13.+t*3.+h.z*14.);
                c+=kc*sun*gloss*.36+fc*rim*.19*pow(max(0.,dot(normal,normalize(fill-rd))),24.);
            }else{
                vec3 pigment=mix(vec3(.021,.011,.008),vec3(.103,.063,.031),g.z);
                if(guard) pigment=mix(pigment,vec3(.68,.48,.22),smoothstep(.53,.93,t)*h.y*h.y);
                c=pigment*(amb+kc*sun*(.23+.52*max(0.,dot(normal,key)))+fc*rim*.69);
                c+=.052*pow(max(0.,dot(normal,normalize(key-rd))),8.)*sun*kc;
                c+=.046*exp(-sq(dot(T,normalize(key-rd))/.24))*sun*kc;
            }
            c*=occl;
            if(s.colorMode==2 || uDebugMode==2)c=q?vec3(.95,.9,.55):guard?vec3(.86,.56,.18):vec3(.16,.52,.68);
            if(uDebugMode==1)c=.5+.5*(q?normal:T);
            Layer hit=Layer(depth,vec4(c,alpha));
            Layer back=hit; if(depth<rear.t)back=rear;
            if(back.t<stop){
                float weight=back.c.a/(.02+sq(back.t-front.t));
                tail+=vec4(back.c.rgb,1.)*weight;
                trans*=1.-back.c.a;
            }
            if(depth<front.t){rear=mid;mid=front;front=hit;}
            else if(depth<mid.t){rear=mid;mid=hit;}
            else if(depth<rear.t)rear=hit;
        }
    }
    // Soft key visibility at the nearest fibre. Test the same curved quills
    // as the camera pass, with a penumbra widening away from the receiver.
    if(front.t<stop && uDebugMode==0 && s.colorMode!=2){
        vec3 receiver=ro+rd*front.t;
        float shade=1.;
        for(int i=0;i<1880;i++){
            if(i>=count)break;
            float j=float(i);
            vec3 unit=anchor(j,count);
            vec3 patchP=center+radii*unit;
            vec3 w=patchP-receiver;
            if(patchP.y<-.24 || dot(w,w)>sq(.48*s.lengthMul+.05))continue;
            vec3 rnd=hash33(vec3(j,13.7,s.seed));
            vec3 n=normalize(unit/radii);
            vec3 flow=furFlowDir(patchP,n,s),side=cross(n,flow);
            vec3 h=hash33(vec3(j,5.1,s.seed+9.)),g=hash33(vec3(j+7.,.72,s.seed));
            vec3 foot=normalize(unit+(flow*(h.x-.5)+side*(h.y-.5))*.041/sqrt(s.density)/radii);
            vec3 N=normalize(foot/radii);
            vec3 F=furFlowDir(center+radii*foot,N,s),B=cross(N,F);
            float lift=sat(s.quillErect-.35*cos(phase+.94*patchP.x+.33*patchP.z));
            float theta=.28+.99*lift+.21*(rnd.x-.5);
            float L=s.quillLength*(.75+.25*smoothstep(-.25,.28,patchP.y))*(.76+.45*rnd.y);
            vec3 T=normalize(N*sin(theta)+F*cos(theta)+B*((g.y-.5)*.17+.19*(rnd.z-.5)));
            vec3 bend=(N*cos(theta)-F*sin(theta))*.034+B*(g.z-.5)*.05;
            vec3 start=center+radii*foot-.006*N-receiver;
            vec3 line=T-dot(T,key)*key;
            float t=sat(-dot(start,line)/max(L*dot(line,line),1e-8));
            vec3 X=start+L*t*(T+4.*(1.-t)*bend);
            float z=dot(X,key);
            if(z<.008)continue;
            float d=length(X-key*z);
            float radius=s.quillRadius*(.73+.46*h.z)*(.43+.57*smoothstep(0.,.29,t))*(1.-pow(t,4.));
            float blur=.002+.17*z;
            shade*=1.-.8*smoothstep(.008,.022,z)*sat(radius/blur)*(1.-smoothstep(radius-blur,radius+blur,d));
        }
        front.c.rgb*=.48+.52*shade;
    }
    col=mix(col,tail.rgb/max(tail.w,.0001),1.-trans);
    col=mix(col,rear.c.rgb,rear.c.a);
    col=mix(col,mid.c.rgb,mid.c.a);
    col=mix(col,front.c.rgb,front.c.a);
    if(uDebugMode==3)return vec3(checks/160.,front.c.a,.25);
    return col;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,uResolution.y);
    bool custom=length(uCamPos)>.0001;
    vec3 eye=custom?uCamPos:vec3(.32,.49,2.56);
    vec3 target=uCamTarget+(custom?vec3(0):uCamMode==1?vec3(-.14,.405,.35):vec3(-.075,.235,0));
    vec3 f=normalize(target-eye);
    vec3 right=normalize(cross(f,abs(f.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    float span=2.*tan(radians(uCamFov>1.?uCamFov:uCamMode==1?10.:25.)*.5);
    cone=span/max(1.,uResolution.y);
    vec3 ray=normalize(f+span*(right*uv.x+cross(right,f)*uv.y));
    vec3 c=furRender(eye,ray,furSpecDefault());
    if(uDebugMode==0){
        c=max(c,vec3(.002));
        c=pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    }
    if(uLightMode==1 || uColorMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
