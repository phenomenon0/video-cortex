#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-05-lion-mane
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 05 · lionMane — African lion (Panthera leo) neck & shoulder mane
// =============================================================================
// Anatomical grounding:
//   - Species / region: Adult male African lion (Panthera leo), dorsal neck
//     crest and lateral shoulder collar.
//   - Primary sources:
//     * West & Packer (2002), "Sexual Selection, Temperature, and the Lion's
//       Mane", Science 297(5585):1339-1343.
//       https://doi.org/10.1126/science.1073257
//       (mane length, regional darkness/melanism variation across shoulder and
//       chest vs crown, and open ventilated lock structure).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Kajiya & Kay (1989), SIGGRAPH https://doi.org/10.1145/74333.74361
precision highp int;
uniform int uCamMode;
uniform float uOpen;
// Projected, stratified grooming on a lateral relief of the head and neck.
//
// Supported uniform controls:
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov
//   uLightMode  0=Warm daylight, 1=Neutral comparable, 2=Grazing, 3=Backlight
//   uColorMode  0=Natural tawny-to-dark mane, 1=Neutral grayscale, 2=Lock/Undercoat ID
//   uDensity    [0.35, 2.0] default 1.0 (lock fullness & strand packing)
//   uLength     [0.35, 2.0] default 1.0 (lock length & gravitational drape)
//   uModeParam  [0.0, 1.0]  melanism level (0=golden-chestnut, 1=dark melanistic mane)
//   uSeed       stable disorder seed
//   uDebugMode  0=Beauty, 1=Tangent, 2=Lock ID, 3=layer, length fraction, coverage
//   uBgColor    negative = default habitat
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
    float maxLen;         // outer lock reach (world)
    float gravitySag;     // downward curvature weight
    float lockScale;      // macro lock bundle frequency
    float strandFreq;     // intra-lock fibre frequency
    float density;
    float beta;
    float melanism;
    float seed;
    int   colorMode;
    int   lightMode;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.maxLen     = 0.25 * lenMul;
    s.gravitySag = 0.18 * lenMul;
    s.lockScale  = 4.6;
    s.strandFreq = 42.0 * sqrt(denMul);
    s.density    = denMul;
    s.beta       = 0.19;
    s.melanism   = clamp(uModeParam, 0.0, 1.0);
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
// Original 3D field API retained for callers that sample the standalone study.
// The beauty path below resolves projected hairs instead of marching that volume.
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm3(vec3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(2.3, 4.1, 1.7);
        a *= 0.5;
    }
    return s;
}

// Fast 3D Voronoi for seam-free lock bundles around the neck collar
void voronoiLocks3D(vec3 x, float jitter, out float f1, out float f2, out vec3 cellRnd, out vec3 toCenter) {
    vec3 n = floor(x), f = x - n;
    float d1 = 8.0, d2 = 8.0;
    vec3 bestR = vec3(0.5);
    vec3 bestV = vec3(0.0);
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 r = hash33(n + g);
                vec3 v = g + 0.5 + jitter * (r - 0.5) - f;
                float d = dot(v, v);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    bestR = r;
                    bestV = v;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    f1 = sqrt(d1);
    f2 = sqrt(d2);
    cellRnd = bestR;
    toCenter = bestV;
}

// ------------------------------------------------------------------ anatomical base form
// Asymmetric lion neck/shoulder collar: slightly broader ventrally, arched crest
// dorsally, tilted slightly so root attachment and downward drape read cleanly.
float furBaseSDF(vec3 p, FurSpec s) {
    vec3 q = p - vec3(0.0, 0.08, 0.0);
    // Subtle organic asymmetry so the collar is not a sterile geometric sphere
    q.x += 0.025 * sin(q.y * 2.8 + 0.4);
    q.z += 0.020 * cos(q.x * 2.4 - 0.3);
    // Asymmetric neck-and-shoulder collar arch (narrower at dorsal crown, broader at shoulders)
    vec3 r = vec3(0.32, 0.30, 0.27);
    r.x *= mix(1.16, 0.84, smoothstep(-0.24, 0.26, q.y));
    vec3 qn = q / r;
    float k0 = length(qn);
    float k1 = length(qn / r);
    return k0 * (k0 - 1.0) / max(k1, 1e-4);
}

float furOuterBound(vec3 p, FurSpec s) {
    // Generous envelope accounting for downward gravity drape on lower locks
    float extraDown = smoothstep(0.18, -0.45, p.y) * s.gravitySag * 0.45;
    return furBaseSDF(p, s) - (s.maxLen * 1.12 + extraDown);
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
// Locks radiate out from the dorsal neck crest, part smoothly & asymmetrically
// off-center (no hard seam!), sweep laterally over the shoulders, and hang with gravity.
vec3 furFlowDir(vec3 p, vec3 n, FurSpec s) {
    float partLine = 0.055 + 0.045 * sin(p.y * 3.2 + p.z * 2.1 + s.seed);
    float side = smoothstep(-0.22, 0.22, p.x - partLine) * 2.0 - 1.0;
    float sway = 0.22 * sin(p.y * 3.4 + p.z * 2.6 + s.seed * 1.3);
    vec3 sweep = vec3(side * (0.48 + 0.16 * sway), -0.86, -0.26 + 0.18 * sin(p.x * 3.1));
    vec3 tang = sweep - n * min(dot(sweep, n), 0.12);
    float l = length(tang);
    return l > 1e-4 ? tang / l : vec3(0.0, -1.0, 0.0);
}

// ------------------------------------------------------------------ procedural fur sample
vec4 furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
               out vec3 tangent, out vec3 albedo, out float rough, out int compId) {
    vec3 flow = furFlowDir(p, n, s);
    vec3 sideDir = cross(flow, n);
    float sl = length(sideDir);
    sideDir = sl > 1e-4 ? sideDir / sl : normalize(cross(flow, vec3(1.0, 0.0, 0.0)));

    // Back-trace along curved, gravity-weighted lock trajectory to skin attachment root
    vec3 grav = vec3(0.0, -1.0, 0.0);
    float sag = pow(hNorm, 1.55) * s.gravitySag;
    vec3 pRoot = p - n * (h * 0.92) - flow * (h * 0.58) - grav * (sag * 0.72);

    // Project root strictly onto the 2D collar manifold (unit sphere around collar center)
    // so 3D Voronoi cells never jump radially mid-air (eliminates any floating/detached tips).
    vec3 collarCenter = vec3(0.0, 0.08, 0.0);
    vec3 uRoot = normalize(pRoot - collarCenter);

    // S-wave curl tangent to the unit sphere along the lock length (organic wavy locks)
    vec3 wavePhase = uRoot * 4.2 + vec3(s.seed * 3.1, 1.7, 2.9);
    float curlFreq = 4.2;
    float phA = hNorm * curlFreq + vnoise3(wavePhase) * TAU;
    float phB = hNorm * (curlFreq * 0.82) + vnoise3(wavePhase + 7.3) * TAU;
    vec3 curlTan = (sideDir * sin(phA) + cross(uRoot, sideDir) * cos(phB)) * (0.09 * hNorm * hNorm);
    vec3 uCurled = normalize(uRoot + curlTan);

    // Primary macro locks: seam-free 3D Voronoi evaluated strictly on S^2
    vec3 lockCoord = uCurled * s.lockScale + vec3(s.seed * 1.3, 0.0, s.seed * 0.7);
    float f1, f2;
    vec3 lockRnd, toCenter;
    voronoiLocks3D(lockCoord, 0.88, f1, f2, lockRnd, toCenter);

    // Asymmetric regional lock length (longer on lower shoulders & mane ruff, shorter on crown)
    float regionLen = mix(1.08, 0.72, smoothstep(-0.45, 0.65, uRoot.y));
    float asym = 1.0 + 0.16 * sin(uRoot.x * 3.8 - uRoot.z * 2.6 + s.seed);
    float lockLen = clamp((0.48 + 0.56 * lockRnd.x) * regionLen * asym, 0.28, 1.06);

    float u = clamp(hNorm / max(lockLen, 0.08), 0.0, 1.0);
    // Crisp tapering lock cross-section: open air gaps between locks from u > 0.25
    float lockRad = mix(0.46, 0.04, pow(u, 0.80));
    float ribbonWarp = 1.0 + 0.22 * sin(lockRnd.y * TAU + u * 3.6);
    float lockDist = f1 * ribbonWarp;
    float lockMask = (hNorm < lockLen) ? smoothstep(lockRad + 0.05, lockRad - 0.06, lockDist) : 0.0;

    // Secondary finer stray curved tufts anchored on S^2 for broken, open perimeter
    vec3 subCoord = normalize(uRoot + curlTan * 1.4) * (s.lockScale * 1.75) + vec3(5.3, 2.7, 9.1);
    float sf1, sf2;
    vec3 subRnd, subToC;
    voronoiLocks3D(subCoord, 0.90, sf1, sf2, subRnd, subToC);
    float subLen = clamp((0.52 + 0.52 * subRnd.x) * regionLen, 0.28, 1.04);
    float us = clamp(hNorm / max(subLen, 0.08), 0.0, 1.0);
    float subRad = mix(0.32, 0.03, pow(us, 0.75));
    float subMask = (hNorm < subLen && subRnd.z > 0.40)
                  ? smoothstep(subRad + 0.04, subRad - 0.05, sf1) : 0.0;

    // Crisp intra-lock fibre striations evaluated on S^2 (continuous from root to tip)
    vec3 strandCoord = uCurled * s.strandFreq;
    float str1 = vnoise3(strandCoord);
    float str2 = vnoise3(strandCoord * 2.15 + 11.3);
    float strandTex = mix(str1, str2, 0.45);

    // Fibrous separation inside each lock + frayed wispy tips as u -> 1
    float fibreCarve = smoothstep(0.12 + 0.36 * u, 0.60 + 0.24 * u, strandTex);
    float mainDens = lockMask * mix(0.48, 1.0, fibreCarve) * smoothstep(1.0, 0.80, u);
    float subDens  = subMask  * smoothstep(0.22 + 0.34 * us, 0.70 + 0.20 * us, strandTex) * smoothstep(1.0, 0.78, us);

    // Shorter dense basal collar anchoring roots cleanly to the neck skin
    float underLen = 0.26 + 0.08 * lockRnd.z;
    float underMask = smoothstep(underLen, 0.02, hNorm) * mix(0.68, 1.0, str1);

    float rawDens = max(max(mainDens, subDens * 0.90), underMask * 0.88);
    float density = clamp(rawDens * s.density, 0.0, 1.0);
    density *= smoothstep(1.04, 0.88, hNorm);

    // Curved lock tangent with S-wave derivative
    float dCurlA = cos(phA) * 0.26 * hNorm;
    vec3 activeRnd = (subDens > mainDens) ? subRnd : lockRnd;
    vec3 lockT = normalize(mix(n * 0.75 + flow * 0.65, flow * 0.68 + grav * 0.74, smoothstep(0.0, 0.72, hNorm))
                           + sideDir * dCurlA + (activeRnd - 0.5) * 0.16);
    tangent = lockT;

    bool isUnder = (underMask * 0.85 > max(mainDens, subDens * 0.92));
    compId = isUnder ? 0 : 1;
    float activeU = (subDens > mainDens) ? us : u;

    // Colour & material variation
    if (s.colorMode == 1) {
        float lockTone = mix(0.28, 0.60, activeRnd.y);
        float v = lockTone * mix(0.55, 1.12, activeU) * mix(0.76, 1.18, strandTex);
        albedo = vec3(v);
        rough = s.beta;
    } else if (s.colorMode == 2) {
        albedo = isUnder ? vec3(0.28, 0.34, 0.42)
                         : mix(vec3(0.78, 0.46, 0.16), vec3(0.22, 0.56, 0.74), activeRnd.y);
        rough = 0.24;
    } else {
        // Natural African lion mane (West & Packer 2002):
        // Golden-tawny crown & roots, chestnut mid-locks, dark umber lower shoulder & tips
        float darkZone = smoothstep(0.26, -0.32, pRoot.y) * 0.62
                       + smoothstep(0.18, 0.88, activeU) * 0.36
                       + (activeRnd.z - 0.5) * 0.30;
        darkZone = clamp(darkZone + s.melanism * 0.48, 0.0, 1.0);

        vec3 tawny    = vec3(0.60, 0.38, 0.14);
        vec3 chestnut = vec3(0.24, 0.115, 0.050);
        vec3 umber    = vec3(0.048, 0.032, 0.022);

        vec3 lockCol = mix(tawny, chestnut, smoothstep(0.14, 0.62, darkZone));
        lockCol = mix(lockCol, umber, smoothstep(0.54, 0.96, darkZone));

        // Crisp strand-to-strand luminance contrast
        lockCol *= mix(0.68, 1.24, strandTex);
        // Root cavity depth
        lockCol *= mix(0.50, 1.06, smoothstep(0.0, 0.42, hNorm));
        albedo = lockCol;
        rough = mix(s.beta * 1.15, s.beta * 0.85, activeU);
    }

    return vec4(albedo, density);
}

// ------------------------------------------------------------------ fibre shading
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

    float F = 0.045 + 0.955 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    vec3 sigma = fibrePigment(albedo, rough);
    float ct = sqrt(max(1.0 - (1.0 - cd * cd) / 2.4, 0.22));
    vec3 A1 = exp(-sigma * (0.85 + 0.35 * chalf * chalf) / ct);

    float tilt = 0.042;
    // Coarse lion hair has a warm broad sheen, not a slick mirror highlight
    vec3 R = vec3(F * 0.22 * chalf * gaussLobe(th + 2.0 * tilt, rough * 1.15)) * norm;
    float nTT = exp(-7.5 * chalf * chalf) * 0.45 + pow(shalf, 14.0) * 0.75;
    vec3 TT = (1.0 - F) * (1.0 - F) * A1 * sqrt(A1) * 0.48 * nTT * gaussLobe(th - tilt, 0.7 * rough + 0.05) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * 0.16 * A1 * A1 * (0.4 + 0.6 * chalf) * gaussLobe(th - 3.0 * tilt, 2.0 * rough) * norm;

    float nl = clamp((dot(N, L) + 0.38) / 1.38, 0.0, 1.0);
    vec3 diff = albedo * (0.52 * nl + 0.48 * cI * nl) * 0.92;
    vec3 spec = clamp(R + TRT, 0.0, 1.25) * 0.42;
    vec3 trans = clamp(TT, 0.0, 1.45) * scatter;

    return diff * shadow + spec * shadow + trans;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float S(float a,float b,float x){return smoothstep(0.,1.,(x-a)/(b-a));}
float sq(float a){return a*a;}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y)-.5;
}
float hill(vec2 p,float x,float y,float w,float h){
 vec2 d=(p-vec2(x,y))/vec2(w,h);return exp(-dot(d,d));
}
float ridge(float x){
 return 195.+.00078*sq(x-340.)+36.*S(550.,880.,x)+22.*sin(x*.009);
}
float back(float x){return 492.+.00076*sq(x-1090.)+16.*sin(x*.015);}
float ear(vec2 p){
 vec2 q=p-vec2(352,263);
 q.x+=.25*q.y+.0019*q.y*q.y;
 return (length(q/vec2(117,110))-1.)*112.+3.*sin(q.x*.038+q.y*.02)+.035*q.y;
}
float border(vec2 r){return min(r.x-234.-52.*sin(r.y*.009)-.14*(430.-r.y),817.-r.x+.15*r.y+42.*sin(r.y*.011));}
vec3 habitat(vec2 p){
 if(uBgColor.x>=0.&&(uCamFov>0.||length(uBgColor)>0.))return uBgColor;
 float a=n(p/250.)+.48*n(p/110.)+.14*n(p/45.);
 return mix(vec3(.111,.151,.104),vec3(.89,.846,.71),S(-.45,.57,a+.14-p.y*.00086+.12*n(p/64.)));
}
float px,phase;
vec3 coat(vec2 p,float a,vec3 col){
 vec2 t=vec2(cos(a),sin(a)),b=vec2(-t.y,t.x);
 float h=0.;
 for(int i=-4;i<=4;i++){
 vec2 q=p+float(i)*t*1.35;
 h+=n(q*.74)+.46*n(q*.32);
 }
 return col*(1.+h*.084+.13*n(p*.044));
}
// Foreshortened orbital opening and tear marking at the edge of the crop.
vec3 temple(vec2 p,vec3 c){
 vec2 q=p-vec2(64.,456.);
 float x=q.x,y=q.y+.15*x;
 float tear=abs(x+47.+.47*y+.0016*sq(y));
 float grain=6.*n(p*.28)+12.*n(p*.066);
 float hood=hill(p,53.,414.,96.,18.);
 c*=1.-.58*hood-.38*hill(p,92.,450.,85.,29.);
 c=mix(c,vec3(.917,.79,.607)*(1.+grain*.034),.96*hill(p,69.,494.,63.,25.));
 float line=abs(y-3.*sin(x*.041)+.003*sq(max(0.,x)))+max(-13.,x)*.25+grain;
 c=mix(c,vec3(.11,.073,.05)*(1.+grain*.073),S(42.,22.,line)*S(102.,44.,x)*S(-90.,-38.,x));
 c*=1.-.78*S(21.,5.,tear+grain)*S(-2.,16.,y)*S(137.,37.,y);
 float lid=max(-y-13.+.007*sq(x-4.)+1.8*sin(.083*x),y-18.+.009*sq(x-1.)-2.2*sin(.089*x));
 vec3 skinTone=vec3(.054,.042,.035)+.054*exp(-abs(lid-5.+grain*.32)*.44)*S(-5.,9.,y)+.028*n(p*.4);
 float rad=length(vec2((x+14.)*1.06,y+4.));
 vec3 iris=vec3(.68,.405,.142)*S(36.,27.,rad)*S(12.,14.,rad)*(.14+.56*S(-13.,16.,y)+.18*n(p/2.)+.045*sin(42.*atan(y+4.,x+14.001)+5.*n(p/6.)));
 vec3 globe=vec3(.039,.029,.024)+iris;
 globe+=vec3(.22,.251,.283)*hill(p,56.,447.,21.,5.)+.69*hill(p,43.,448.,3.,1.8)+.31*hill(p,48.,449.,1.,1.);
 return mix(c,mix(skinTone,globe,S(2.,-1.,lid+grain*.22)),S(11.,5.,lid+grain*.6));
}
vec3 skin(vec2 p){
 float y=p.y,x=p.x;
 float e=ear(p);
 float h=y-min(ridge(x),back(x));
 float a=.46+.5*sin(y*.015+x*.006)+.55*n(p/95.);
 float d=border(p)+n(p/43.)*46.;
 float val=.72+.29*hill(p,41.,325.,154.,79.)-.43*hill(p,35.,425.,128.,54.)+.34*hill(p,70.,530.,140.,86.)-.25*hill(p,136.,684.,129.,83.)-.46*hill(p,983.,682.,118.,277.)+.19*hill(p,1140.,618.,106.,160.)+.285*exp(-abs(h)*.022)-.25*hill(p,1108.,837.,127.,159.);
 vec3 c=mix(vec3(.85,.635,.387)*val,vec3(.29,.176,.106)*(.75+.64*n(p/120.)),S(-50.,32.,d));
 c=coat(p,a,c)*(.55+.45*S(-3.,84.,e));
 if(x<185.&&y>296.){
 c=temple(p,c);
 float fold=y-393.+.23*x-6.*sin(x*.034);
 c*=1.-.22*exp(-sq(fold/9.)-sq((x-56.)/82.));
 for(int i=0;i<14;i++){
 vec3 z=hash33(vec3(i,22,79));
 float t=(97.+48.*z.z-x)/(57.+84.*z.y);
 float line=y-393.-25.*z.x+t*(111.*z.y+30.)-t*t*45.;
 c=mix(c,vec3(.96,.826,.621),S(0.,.3,t)*S(1.,.52,t)*S(.54+px,0.,abs(line))*.30/max(.78,px));
 }
 }
 c=mix(habitat(p),c,S(-4.,5.,h+6.*n(p*.24)));
 float r=e+6.*n(p/16.)+4.*n(p/3.);
 vec3 fur=mix(vec3(.082,.056,.043),vec3(.87,.652,.414),S(-26.,-4.,r+max(0.,y-269.)*.43+27.*n(p/49.)+19.*sin(x*.022+y*.012)));
 fur+=vec3(.34,.215,.126)*hill(p,249.,305.,64.,77.);
 fur+=vec3(.118,.082,.067)*hill(p,329.,203.,55.,51.)+.12*hill(p,409.,278.,29.,54.);
 fur*=.64+.58*S(342.,182.,y);
 return mix(c,coat(p,1.45+.007*(x-352.),fur),S(3.,-3.,r)*S(356.,297.,y+34.*n(p/35.)));
}
// Short overlapping hairs along the helix, brow and upper back.
vec3 brush(vec2 p,vec3 c,float id){
 vec2 grid=floor(p/9.);
 for(int j=-4;j<=4;j++)for(int i=-4;i<=4;i++){
 vec2 k=grid+vec2(i,j);
 vec3 z=hash33(vec3(k,id));
 vec2 r=(k+z.xy)*9.;
 float e=ear(r);
 float h=r.y-min(back(r.x),ridge(r.x));
 bool pinna=e<0.&&r.y<342.+34.*n(r/42.);
 if(!pinna&&(h<0.||border(r)>13.||e<10.))continue;
 float a=pinna?-1.44+(r.x-355.)*.011:.36+.58*sin(r.y*.015+r.x*.006);
 if(h<40.&&!pinna)a=-.32;
 a+=.76*(z.z-.5);
 vec2 T=vec2(cos(a),sin(a));
 float t=dot(p-r,T)/(7.+13.*z.y);
 if(t<0.||t>1.)continue;
 float u=dot(p-r,vec2(-T.y,T.x))-t*t*6.*(z.x-.5);
 if(abs(u)>7.)continue;
 float hair=hash13(vec3(k,id));
 float m=abs(u);
 float aa=max(px,.6);
 float alpha=S(7.,2.,abs(u))*S(.0,.16,t)*S(1.,.5,t)*S(.4+aa,0.,m)*.235/max(.86,aa);
 float key=pinna?S(-29.,2.,e)+S(254.,344.,r.y)*.46:.58;
 vec3 tone=mix(vec3(.081,.055,.043),vec3(.905,.702,.452),min(key,1.))*(.52+hair);
 if(!pinna)alpha*=.55*S(36.,66.,length((p-vec2(63,456))*vec2(.78,1.65)));
 c=mix(c,tone,alpha);
 }
 return c;
}
// Resolve each bundle in the tangent frame of a fixed follicle group.
vec3 layer(vec2 p,vec3 c,float stride,float id,FurSpec s){
 vec2 tile=floor(p/stride);
 for(int j=-6;j<=6;j++)for(int i=-6;i<=6;i++){
 vec2 cell=tile+vec2(i,j);
 vec3 z=hash33(vec3(cell,id+s.seed));
 vec2 r=(cell+z.xy)*stride;
 vec2 v=(p-r)/stride;
 if(dot(v,v)>35.8)continue;
 float h=r.y-ridge(r.x);
 float edge=border(r);
 bool crest=id>7.;
 if(crest){if(h>95.||r.x<136.||r.x>785.)continue; edge=44.;}
 if(h<0.||edge< -34.||ear(r)<0.&&r.y<313.)continue;
 vec3 f=hash33(vec3(cell.yx,id+17.+s.seed));
 float crown=S(164.,-8.,h);
 float side=S(484.,152.,r.x);
 float ang=1.23-.62*S(400.,770.,r.x)-1.61*crown+.23*sin(r.y*.011+r.x*.008)+1.12*n(r/99.)+.83*(f.x-.5);
 if(crest)ang=-.62+.75*(f.x-.5)+.005*h+.33*n(r/52.);
 vec2 T=vec2(cos(ang),sin(ang));
 float len=(2.45+1.38*z.z)*mix(.78,1.,S(0.,76.,edge))*mix(.88,1.,crown)*clamp(sqrt(4.*s.maxLen),.59,1.16);
 float t=dot(T,v)/len;
 if(t<0.||t>1.)continue;
 float g=phase-r.x*.004-r.y*.002-1.06*t+.42*f.y;
 float wind=(.043+.194*sin(g)+.083*sin(2.*g-.83)+.039*sin(3.*g+f.x))*t*t;
 float y=dot(v,vec2(-T.y,T.x))-len*(t*t*(.24*T.x+.36*(f.y-.5))-wind+.042*t*sin(t*7.+f.z*6.));
 float w=(.32+.41*f.z)*(.69+.31*t);
 if(abs(y)>w)continue;
 float band=y/w;
 float freq=stride*w*sqrt(s.density)*.59;
 float u=band*freq;
 float tip=0.,fibre=0.;
 float aa=min(2.4,max(.44,px)*.71*sqrt(s.density));
 for(int k=-4;k<=4;k++){
 float lane=floor(u)+float(k);
 vec3 hair=hash33(vec3(lane,cell.x+id*17.,cell.y));
 float dist=u-lane-hair.x-(hair.y-.5)*t*3.7-.35*sin(t*9.+hair.z*6.);
 float ww=(.13+.16*hair.x)*(1.-.54*t);
 float mass=S(aa+ww,0.,abs(dist))*ww/(aa+ww)*1.92*S(1.,.77,t+.32*hair.y);
 tip+=mass;
 fibre+=mass*(.41+1.28*hair.z);
 }
 fibre=(fibre+.09)/(tip+.09);
 tip=min(1.,tip+.09*S(.96,.42,t));
 float alpha=S(1.,.33,abs(band))*S(0.,.23,t)*tip*S(-34.,18.,edge)*.99;
 if(crest)alpha*=S(-2.,14.,ear(p))*S(94.,22.,h)*S(115.,212.,r.x);
 float key=.38+.32*crown+.105*side+.37*n(r/122.)+.14*hill(r,579.,445.,104.,112.)-.2*hill(r,375.,335.,119.,90.)-.33*S(460.,854.,r.y)+.48*(z.z-.5);
 key+=.31*t+.09*f.x-.09*abs(band)-.49*s.melanism;
 vec3 col=mix(vec3(.069,.046,.04),vec3(.639,.433,.256),S(.05,1.,key));
 col+=vec3(.33,.37,.35)*S(.74,1.37,key);
 col*=vec3(1.,1.02,1.065)*fibre*(.72+.28*S(0.,.39,t));
 if(s.lightMode==2)col*=.56+.76*abs(T.x);
 if(s.lightMode==3)col*=.46+.92*crown;
 if(uDebugMode==1)col=vec3(.5+.5*T,.5);
 if(uDebugMode==2||s.colorMode==2)col=f;
 if(uDebugMode==3)col=vec3(id/9.,t,alpha);
 c=mix(c,col,alpha);
 }
 return c;
}
// Isolated, often sun-bleached guard hairs with a delayed tip response.
vec3 guards(vec2 p,vec3 c,float stride,float id,FurSpec s){
 vec2 grid=floor(p/stride);
 for(int j=-8;j<=8;j++)for(int i=-8;i<=8;i++){
 vec2 k=grid+vec2(i,j);
 vec3 z=hash33(vec3(k,id+s.seed));
 vec2 r=(k+z.xy)*stride;
 vec2 d=p-r;
 float h=r.y-ridge(r.x);
 if(h<0.||border(r)<-18.||(ear(r)<6.&&r.y<325.))continue;
 vec3 f=hash33(vec3(k.yx,-id));
 float a=1.24-.58*S(314.,815.,r.x)-1.57*S(172.,-37.,h)+1.06*(z.z-.5)+n(r/92.);
 vec2 T=vec2(cos(a),sin(a));
 float len=stride*(3.4+2.37*f.z)*clamp(sqrt(s.maxLen*4.),.62,1.);
 float t=dot(d,T)/len;
 if(t<=0.||t>=1.)continue;
 float g=phase-r.x*.004-r.y*.002-1.21*t+.45*f.y;
 float perp=dot(d,vec2(-T.y,T.x))-len*t*(t*(.26*T.x+.37*(f.x-.5)-.038-.21*sin(g)-.09*sin(2.*g-.82))+.043*sin(t*6.6+6.*f.y)+.013*sin(t*14.+z.y*5.));
 float alpha=S(0.,.18,t)*S(1.,.65,t)*S(.35+px,0.,abs(perp))*(.133+.109*z.x)/max(.86,px);
 vec3 tone=mix(vec3(.114,.062,.035),vec3(.84,.682,.504),S(.25,.97,f.y+.21*t-.32*S(388.,845.,r.y)));
 c=mix(c,tone,alpha);
 }
 return c;
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
 vec2 p=(ro.xy+rd.xy*ro.z/max(.05,-rd.z));
 vec3 c=skin(p);
 c=brush(p,c,13.);
 for(int k=0;k<7;k++)c=brush(p,c,float(k)+29.);
 float height=p.y-min(back(p.x),ridge(p.x));
 float wrap=S(118.,-12.,min(height,ear(p)));
 if(s.lightMode==3)c*=mix(.62,1.16,wrap);
 if(s.lightMode==2)c*=mix(.75,1.1,S(1040.,240.,p.x));
 c=layer(p,c,19.,8.,s);
 c=layer(p,c,23.,9.,s);
 c=layer(p,c,48.,1.,s);
 c=layer(p,c,42.,2.,s);
 c=layer(p,c,33.,3.,s);
 c=layer(p,c,24.,4.,s);
 c=layer(p,c,37.,5.,s);
 c=layer(p,c,56.,6.,s);
 for(int i=0;i<4;i++) c=guards(p,c,24.+float(i)*3.,float(i)+31.,s);
 return c;
}
void main(){
 FurSpec s=furSpecDefault();
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*vec2(1,-1)/uResolution.y;
 float zoom=uCamMode==1?.4:1.;
 float f=uCamFov>0.?tan(radians(clamp(uCamFov,15.,75.))*.5)/.2773:1.;
 vec3 cam=uCamPos-uCamTarget;
 vec2 center=uCamMode==1?vec2(433,285):vec2(600,450);
 if(length(cam)>.001){
 center+=vec2(260,-260)*uCamTarget.xy+vec2(116,-96)*normalize(cam).xy;
 f*=length(cam)/2.52;
 }
 px=900.*zoom*f/uResolution.y;
 phase=TAU*fract(uTime/3.);
 vec3 c=furRender(vec3(center,900.*zoom*f),vec3(uv,-1.),s);
 if(uDebugMode==0&&uColorMode!=2){
 c+=vec3(.015,.024,.036)*S(.48,.04,c.r);
 c*=vec3(1.03,1.007,.958);
 c=max(c,vec3(.021));
 c=mix(c/(1.+max(c-.84,0.)),pow(acesToneMap(c*c*.78),vec3(.4545)),.31);
 }
 if(s.lightMode==1||s.colorMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
