#version 300 es
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-electronics-lib-01-rgb-oled-pentile-subpixel-matrix
// Tetrahedral normal: Inigo Quilez. Filmic fit: Krzysztof Narkowicz.
// Hash based on David Hoskins. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Module Dimensions (Landscape Flagship OLED Display Module)
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float MODULE_YAW = -0.32;

// Chassis: 2.08 x 0.108 x 1.04 resting on y = 0.0
const vec2 CHASSIS_HALF = vec2(1.04, 0.52);
const float CHASSIS_H = 0.108;
const float CHASSIS_R = 0.145;

// 2.5D Cover Glass sitting proud on top of chassis
const vec2 GLASS_HALF = vec2(1.012, 0.492);
const float GLASS_TOP_Y = 0.132;
const float GLASS_R = 0.125;

// Active OLED Display area recessed optically under cover glass
const vec2 DISP_HALF = vec2(0.955, 0.440);
const float DISP_R = 0.085;
const float GLASS_THICK = 0.022;

// -----------------------------------------------------------------------------
// Math & SDF Primitives
// -----------------------------------------------------------------------------
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(-MODULE_YAW) * q.xz;
    return q;
}

vec3 vecToLocal(vec3 v) {
    vec3 q = v;
    q.xz = rot2(-MODULE_YAW) * q.xz;
    return q;
}

float sdRoundBox2D(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float sdRoundedPlate(vec3 p, vec2 b, float halfH, float rCorner, float rBevel) {
    float d2 = sdRoundBox2D(p.xz, b - rBevel, max(rCorner - rBevel, 0.001));
    vec2 w = vec2(d2, abs(p.y) - (halfH - rBevel));
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - rBevel;
}

float sdCapsule2D(vec2 p, vec2 a, vec2 b, float r) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// -----------------------------------------------------------------------------
// Scene SDFs (Hero Only & Combined)
// -----------------------------------------------------------------------------
float mapHeroDetail(vec3 p, out int matId) {
    vec3 q = toLocal(p);

    // 1. Dark anodized titanium/aluminum lower gasket foot (y: 0.0 -> 0.010)
    float dFoot = sdRoundedPlate(
        q - vec3(0.0, 0.005, 0.0),
        CHASSIS_HALF - vec2(0.018),
        0.005,
        CHASSIS_R - 0.015,
        0.003
    );

    // 2. Main precision-machined chamfered aluminum mid-frame (y: 0.010 -> 0.108)
    float dChassis = sdRoundedPlate(
        q - vec3(0.0, 0.059, 0.0),
        CHASSIS_HALF,
        0.049,
        CHASSIS_R,
        0.012
    );

    // Subtle side hardware buttons (power & volume rocker on +Z edge)
    vec3 qb1 = q - vec3(0.28, 0.058, CHASSIS_HALF.y + 0.008);
    float dBtn1 = sdRoundedPlate(qb1.xzy, vec2(0.085, 0.016), 0.008, 0.006, 0.004);
    vec3 qb2 = q - vec3(-0.08, 0.058, CHASSIS_HALF.y + 0.008);
    float dBtn2 = sdRoundedPlate(qb2.xzy, vec2(0.145, 0.016), 0.008, 0.006, 0.004);
    float dButtons = min(dBtn1, dBtn2);

    // 3. Glossy 2.5D curved-edge cover glass (y: 0.108 -> 0.132)
    float dGlass = sdRoundedPlate(
        q - vec3(0.0, 0.120, 0.0),
        GLASS_HALF,
        0.012,
        GLASS_R,
        0.010
    );

    // Subtle earpiece speaker micro-slit carved along left-center bezel edge
    float dSlit = sdRoundedPlate(
        q - vec3(-0.986, GLASS_TOP_Y + 0.002, 0.0),
        vec2(0.006, 0.085),
        0.005,
        0.004,
        0.002
    );
    dGlass = max(dGlass, -dSlit);

    float dMetal = min(dChassis, dButtons);

    // Material IDs: 1 = chassis metal, 2 = foot gasket, 3 = cover glass
    float d = dMetal;
    matId = 1;
    if (dFoot < d) {
        d = dFoot;
        matId = 2;
    }
    if (dGlass < d) {
        d = dGlass;
        matId = 3;
    }
    return d;
}

float mapHero(vec3 p) {
    int dummy;
    return mapHeroDetail(p, dummy);
}

float map(vec3 p) {
    return min(mapHero(p), p.y);
}

// Rule (1): Unit-weight tetrahedral normals
vec3 calcNormal(vec3 p) {
    const float e = 0.00018;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * map(p + k.xyy * e) +
        k.yyx * map(p + k.yyx * e) +
        k.yxy * map(p + k.yxy * e) +
        k.xxx * map(p + k.xxx * e)
    );
}

// Rule (3): Clean hero-only soft shadow (no ph!)
float softShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.005 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i) * float(i) * 0.45 + 0.012;
        float d = map(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.4 * occ, 0.12, 1.0);
}

// -----------------------------------------------------------------------------
// Studio Environment (Softboxes + Negative-Fill Flags)
// -----------------------------------------------------------------------------
float rectSoftbox(vec3 d, vec3 center, vec3 uAxis, vec3 vAxis, vec2 halfSize, float softness) {
    float denom = dot(d, center);
    if (denom <= 0.05) return 0.0;
    vec3 proj = d / denom - center;
    vec2 uv = vec2(dot(proj, uAxis), dot(proj, vAxis));
    vec2 q = abs(uv) - halfSize;
    float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    return 1.0 - smoothstep(-softness, softness, dist);
}

vec3 evalStudioEnv(vec3 dir, int lightMode) {
    vec3 d = normalize(dir);
    float y = clamp(d.y, -1.0, 1.0);

    // Base studio cyclorama gradient (rich charcoal-slate, never pure black)
    vec3 env = mix(vec3(0.028, 0.031, 0.038), vec3(0.068, 0.074, 0.088), smoothstep(-0.15, 0.65, y));

    // Overhead main key softbox (angled to glide across the cover glass bevel & screen)
    vec3 keyDir = normalize(vec3(-0.35, 0.86, 0.36));
    vec3 keyU = normalize(cross(vec3(0.0, 0.0, 1.0), keyDir));
    vec3 keyV = cross(keyDir, keyU);
    float sbKey = rectSoftbox(d, keyDir, keyU, keyV, vec2(0.58, 0.24), 0.065);

    // Cool studio strip softbox on the right-back (crisp glass bevel & frame edge highlight)
    vec3 stripDir = normalize(vec3(0.76, 0.48, -0.44));
    vec3 stripU = normalize(cross(vec3(0.0, 1.0, 0.0), stripDir));
    vec3 stripV = cross(stripDir, stripU);
    float sbStrip = rectSoftbox(d, stripDir, stripU, stripV, vec2(0.68, 0.11), 0.045);

    // Low warm-neutral front fill card
    vec3 fillDir = normalize(vec3(-0.68, 0.34, 0.65));
    vec3 fillU = normalize(cross(vec3(0.0, 1.0, 0.0), fillDir));
    vec3 fillV = cross(fillDir, fillU);
    float sbFill = rectSoftbox(d, fillDir, fillU, fillV, vec2(0.45, 0.22), 0.12);

    // Grazing side raking softbox
    vec3 grazeDir = normalize(vec3(0.94, 0.18, 0.28));
    vec3 grazeU = normalize(cross(vec3(0.0, 1.0, 0.0), grazeDir));
    vec3 grazeV = cross(grazeDir, grazeU);
    float sbGraze = rectSoftbox(d, grazeDir, grazeU, grazeV, vec2(0.55, 0.09), 0.035);

    // Backlit rim softbox
    vec3 backDir = normalize(vec3(-0.18, 0.32, -0.93));
    vec3 backU = normalize(cross(vec3(0.0, 1.0, 0.0), backDir));
    vec3 backV = cross(backDir, backU);
    float sbBack = rectSoftbox(d, backDir, backU, backV, vec2(0.92, 0.26), 0.06);

    // Negative-fill flags (matte black studio absorbers for crisp specular contrast)
    vec3 flag1Dir = normalize(vec3(0.32, 0.68, 0.66));
    vec3 f1U = normalize(cross(vec3(0.0, 1.0, 0.0), flag1Dir));
    vec3 f1V = cross(flag1Dir, f1U);
    float negFlag1 = rectSoftbox(d, flag1Dir, f1U, f1V, vec2(0.38, 0.34), 0.04);

    vec3 flag2Dir = normalize(vec3(-0.85, 0.42, -0.30));
    vec3 f2U = normalize(cross(vec3(0.0, 1.0, 0.0), flag2Dir));
    vec3 f2V = cross(flag2Dir, f2U);
    float negFlag2 = rectSoftbox(d, flag2Dir, f2U, f2V, vec2(0.34, 0.42), 0.04);

    if (lightMode == 0) {
        // Hero studio lighting
        env += vec3(1.55, 1.52, 1.48) * sbKey;
        env += vec3(1.25, 1.38, 1.58) * sbStrip;
        env += vec3(0.42, 0.40, 0.38) * sbFill;
        env += vec3(0.48, 0.52, 0.60) * sbBack;
    } else if (lightMode == 1) {
        // Pure neutral grayscale studio lighting
        float baseG = dot(env, vec3(0.2126, 0.7152, 0.0722));
        env = vec3(baseG * 1.15);
        env += vec3(1.65) * sbKey;
        env += vec3(1.35) * sbStrip;
        env += vec3(0.55) * sbFill;
        env += vec3(0.45) * sbBack;
    } else if (lightMode == 2) {
        // Grazing raking light
        env *= 0.62;
        env += vec3(0.32, 0.34, 0.38) * sbKey;
        env += vec3(2.35, 2.22, 2.02) * sbGraze;
        env += vec3(0.85, 0.95, 1.15) * sbStrip;
        env += vec3(0.24, 0.26, 0.30) * sbFill;
    } else {
        // Backlit rim drama
        env *= 0.55;
        env += vec3(0.26, 0.28, 0.34) * sbKey;
        env += vec3(2.55, 2.68, 2.95) * sbBack;
        env += vec3(1.15, 1.28, 1.48) * sbStrip;
        env += vec3(0.28, 0.27, 0.26) * sbFill;
    }

    // Apply negative-fill flags
    float negMask = clamp(max(negFlag1, negFlag2), 0.0, 1.0);
    env = mix(env, vec3(0.016, 0.017, 0.020), negMask * 0.85);

    if (lightMode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

// -----------------------------------------------------------------------------
// OLED Calibration Test Pattern (uOpen: 0 = Color-Bar/Gradient, 1 = White/Cyan)
// -----------------------------------------------------------------------------
vec3 hsv2rgb(vec3 c) {
    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

vec3 sampleColorGradientPattern(vec2 uv) {
    // uv in [0, 1] x [0, 1] across active display (x = left..right, y = top..bottom)
    vec3 col = vec3(0.0);

    float drift = .4-fract(uTime/3.);
    if (uv.y < 0.42) {
        // Top band: Silky smooth full-spectrum HSV color gradient with gentle luminance curve
        float hue = fract(uv.x * 0.94 + 0.01 + drift);
        float sat = mix(0.76, 0.97, smoothstep(0.0, 0.38, uv.y));
        float val = mix(0.96, 0.62, smoothstep(0.32, 0.47, uv.y));
        col = hsv2rgb(vec3(hue, sat, val));
    } else if (uv.y < 0.44) {
        // Crisp dark calibration divider with subtle tick marks
        float tick = step(0.92, fract(uv.x * 16.0));
        col = vec3(0.04 + 0.35 * tick);
    } else if (uv.y < 0.84) {
        // Middle band: 7 crisp calibration color bars (White, Yellow, Cyan, Green, Magenta, Red, Blue)
        float idx = floor(uv.x * 7.0);
        if (idx < 0.5)      col = vec3(0.94, 0.95, 0.96); // Reference White
        else if (idx < 1.5) col = vec3(0.96, 0.84, 0.04); // Yellow (R+G)
        else if (idx < 2.5) col = vec3(0.02, 0.88, 0.96); // Cyan (G+B)
        else if (idx < 3.5) col = vec3(0.06, 0.92, 0.14); // Pure Green
        else if (idx < 4.5) col = vec3(0.94, 0.08, 0.88); // Magenta (R+B)
        else if (idx < 5.5) col = vec3(0.96, 0.06, 0.05); // Pure Red
        else                col = vec3(0.06, 0.22, 0.98); // Pure Blue

        // Subtle vertical luminance gradient inside each bar for depth
        float barV = (uv.y - 0.44) / 0.40;
        col *= mix(1.0, 0.72, barV * barV);
    } else if (uv.y < 0.86) {
        // Dark separator
        col = vec3(0.025);
    } else {
        // Bottom band: 10-step neutral grayscale + black-level calibration pluge ramp
        float stepVal = floor(uv.x * 10.0) / 9.0;
        col = vec3(mix(0.02, 0.94, pow(stepVal, 1.35)));
    }

    // Subtle crisp border frame hair-line inside active display
    vec2 edgeD = min(uv, 1.0 - uv);
    float frameLine = 1.0 - smoothstep(0.004, 0.008, min(edgeD.x * 2.0, edgeD.y));
    col = mix(col, vec3(0.28, 0.30, 0.34), frameLine * 0.45);

    return col;
}

vec3 sampleWhiteCyanPattern(vec2 uv) {
    // High-contrast white / electric cyan subpixel diagnostic test pattern
    vec3 pureWhite = vec3(0.98, 0.99, 1.00);
    vec3 pureCyan  = vec3(0.00, 0.94, 1.00);
    vec3 jetBlack  = vec3(0.015, 0.02, 0.025);

    vec3 col = jetBlack;

    if (uv.y < 0.50) {
        // Upper half: alternating high-contrast White / Cyan / Black precision bars
        float stripe = floor(uv.x * 12.0);
        float m = mod(stripe, 3.0);
        if (m < 0.5)      col = pureWhite;
        else if (m < 1.5) col = pureCyan;
        else              col = jetBlack;

        // Crisp horizontal diagnostic hairline across upper bars
        float hLine = 1.0 - smoothstep(0.004, 0.010, abs(uv.y - 0.25));
        col = mix(col, pureWhite, hLine);
    } else if (uv.y < 0.53) {
        // High-contrast cyan divider bar
        col = pureCyan;
    } else {
        // Lower half: crisp macro subpixel checkerboard (White vs Cyan vs Deep Black)
        vec2 grid = floor(uv * vec2(18.0, 8.0));
        float chk = mod(grid.x + grid.y, 2.0);
        float sub = mod(grid.x, 3.0);
        if (chk > 0.5) {
            col = (sub < 1.5) ? pureWhite : pureCyan;
        } else {
            col = (sub < 0.5) ? jetBlack : pureCyan * 0.22;
        }
    }

    // Precision circular reticle in center-right (great for macro focus check)
    vec2 pRet = (uv - vec2(0.66, 0.58)) * vec2(2.15, 1.0);
    float r = length(pRet);
    float ring = 1.0 - smoothstep(0.008, 0.015, abs(r - 0.14));
    float crossH = (1.0 - smoothstep(0.005, 0.010, abs(pRet.y))) * step(abs(pRet.x), 0.19);
    float crossV = (1.0 - smoothstep(0.005, 0.010, abs(pRet.x))) * step(abs(pRet.y), 0.19);
    float reticle = clamp(max(ring, max(crossH, crossV)), 0.0, 1.0);
    col = mix(col, pureWhite, reticle * 0.92);

    return col;
}

// -----------------------------------------------------------------------------
// Reference field drive. All three channels rise together under the
// moving white calibration window. The bar references stay fixed in hue.
vec3 signalAt(vec2 uv){
    uv=clamp(uv,0.,1.);
    vec3 c=mix(sampleColorGradientPattern(uv),sampleWhiteCyanPattern(uv),smoothstep(0.,1.,uOpen));
    float phase=fract(uTime/3.);
    float dx=abs(fract(uv.x-phase+.50)-.5);
    float white=1.-smoothstep(.018,.10,dx);
    return mix(c,vec3(1.),white*.98*(1.-smoothstep(.40,.42,uv.y)));
}
float diamond(vec2 p,float h){
    vec2 d=abs(vec2(p.x+p.y,p.x-p.y)*.70710678)-h+.062;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-.062;
}
vec3 display(vec2 p){
    vec2 uv=p/(2.*DISP_HALF)+.5;
    if(uCamMode==0){
        if(uLightMode==1)return vec3(.049);
        vec3 c=signalAt(uv);
        return c*c*vec3(.90,1.,1.08);
    }
    // One R, one B and two green sites per pair of logical pixels.
    float pitch=.88/448.;
    vec2 q=p/pitch;
    vec2 a=floor(q+.5),b=floor(q)+.5;
    float blue=mod(a.x+a.y,2.);
    vec2 g=q-b;
    float dir=2.*mod(b.x+b.y,2.)-1.;
    vec2 axis=vec2(g.x+dir*g.y,g.y-dir*g.x)*.70710678;
    float dg=length(vec2(max(abs(axis.x)-.068,0.),axis.y))-.145;
    float dr=diamond(q-a,mix(.236,.276,blue));
    vec3 rb=signalAt(a*pitch/(2.*DISP_HALF)+.5);
    vec3 green=signalAt(b*pitch/(2.*DISP_HALF)+.5);
    vec3 drive=vec3(rb.r*(1.-blue),green.g,rb.b*blue);
    vec3 dist=vec3(dr,dg,dr);
    float aa=clamp(8./uResolution.y,.006,.09);
    vec3 aperture=1.-smoothstep(vec3(-aa),vec3(aa),dist);
    vec3 lit=drive*drive;
    vec3 halo=exp(-max(dist,0.)*22.);
    float d=min(dg,dr);
    float bank=exp(-abs(d-.032)*105.);
    float well=1.-smoothstep(-aa,aa,d);
    float grain=hash21(a)*.05+.975;
    // Light catches opposite shoulders of the patterned bank.
    vec2 normal=normalize((dg<dr ? g : q-a)+vec2(.000001));
    float shoulder=clamp(dot(normal,vec2(.55,-.82)),0.,1.);
    float lip=exp(-abs(d-.016)*115.);
    float gloss=pow(shoulder,5.);
    float textureGain=.94+.12*valueNoise(q*46.);
    vec3 base=vec3(.014,.019,.028)*(bank*(.32+2.8*gloss)+well*.77+lip*.55)*textureGain;
    base+=vec3(.026,.022,.019)*lip*gloss;
    if(uLightMode==1)return vec3(.01+.095*bank+.06*well);
    vec3 flux=lit*(aperture*(1.08+.92*smoothstep(0.,.09,-dist))*grain+.24*halo);
    return base+flux+vec3(.028,.031,.036)*dot(flux,vec3(1.));
}

float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float k = (rough + 1.0);
    k = (k * k) / 8.0;
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 shadeDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 baseCol, float metallic, float rough, vec3 F0) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float HoV = max(dot(H, V), 0.0);

    float D = D_GGX(NoH, rough);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3 F = F_Schlick(HoV, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    vec3 diff = kD * baseCol / PI;

    return (diff + spec) * lightCol * NoL;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tone Mapping
// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Main Render
// -----------------------------------------------------------------------------
vec3 render(vec2 fc) {
    vec2 uv=(fc-.5*uResolution)/uResolution.y;
    vec3 ro=vec3(1.10,2.45,2.48);
    vec3 ta=vec3(.055,.055,.117);
    float fl=1.84*min(1.,.75*uResolution.x/uResolution.y);
    if(uCamMode==1){
        ta=vec3(-.090,.110,-.18);
        ta.xz=rot2(MODULE_YAW)*ta.xz;
        ro=ta+vec3(-.074,.25,.161);
        fl=18.;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + fl * ww);

    // Raymarch scene
    float t = (ro.y-GLASS_TOP_Y)/(-rd.y);
    const float tMax = 18.0;
    bool hit = false;
    for (int i = 0; i < 128; i++) {
        vec3 p = ro + rd * t;
        float d = map(p);
        if (d < 0.00006) {
            hit = true;
            break;
        }
        t += d * 0.92;
        if (t > tMax) break;
    }

    vec3 col = evalStudioEnv(rd, uLightMode);

    if (hit) {
        vec3 p = ro + rd * t;
        int matId = 0;
        float dHero = mapHeroDetail(p, matId);
        // Rule (2): Exact bench vs hero classification
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p);
        vec3 V = -rd;
        float ao = calcAO(p, N);

        // Primary key & rim directional lights aligned with studio softboxes
        vec3 keyL, keyCol, rimL, rimCol;
        if (uLightMode == 0) {
            keyL   = normalize(vec3(-0.35, 0.86, 0.36));
            keyCol = vec3(1.50, 1.48, 1.44);
            rimL   = normalize(vec3(0.76, 0.48, -0.44));
            rimCol = vec3(0.85, 0.94, 1.10);
        } else if (uLightMode == 1) {
            keyL   = normalize(vec3(-0.35, 0.86, 0.36));
            keyCol = vec3(1.55);
            rimL   = normalize(vec3(0.76, 0.48, -0.44));
            rimCol = vec3(0.95);
        } else if (uLightMode == 2) {
            keyL   = normalize(vec3(0.94, 0.22, 0.28));
            keyCol = vec3(2.25, 2.12, 1.95);
            rimL   = normalize(vec3(-0.65, 0.32, -0.68));
            rimCol = vec3(0.55, 0.62, 0.74);
        } else {
            keyL   = normalize(vec3(-0.18, 0.38, -0.91));
            keyCol = vec3(2.40, 2.52, 2.75);
            rimL   = normalize(vec3(0.78, 0.45, -0.42));
            rimCol = vec3(0.95, 1.05, 1.25);
        }

        // Rule (3): Hero-only soft shadow with bias p + N * 0.014
        float shKey = softShadow(p + N * 0.014, keyL, 6.0, 12.0);
        float shRim = softShadow(p + N * 0.014, rimL, 6.0, 10.0);

        if (isBench) {
            // Dark anodized matte slate studio bench with subtle micro-grain
            float g1 = valueNoise(p.xz * 26.0);
            float g2 = valueNoise(p.xz * 110.0);
            float grain = g1 * 0.65 + g2 * 0.35;

            vec2 pos=toLocal(p).xz;
            float gap=max(0.,sdRoundBox2D(pos,CHASSIS_HALF,CHASSIS_R));
            float contact=1.-.84*exp(-gap*19.);
            float pool=exp(-dot(p.xz+vec2(.85,.48),p.xz+vec2(.85,.48))*.65);
            float finish=.81+.28*grain+.19*(hash21(floor(p.xz*800.))-.5);
            col=vec3(.053,.067,.086)*finish*(.28+pool*1.28)
                *(.13+.75*shKey+.12*shRim)*contact;
        } else {
            vec3 q = toLocal(p);
            vec3 rdLocal = vecToLocal(rd);

            if (matId == 1) {
                // Precision-machined bead-blasted titanium / anodized dark aluminum frame
                float micro = valueNoise(q.xz * 180.0 + q.y * 220.0);
                vec3 baseCol = vec3(0.145, 0.152, 0.168) * (0.93 + 0.14 * micro);
                float metallic = 0.88;
                float rough = 0.24 + 0.05 * micro;

                // Subtle dark polymer antenna break bands along the perimeter rails
                float antBand = (1.-smoothstep(0.008, 0.012, abs(abs(q.x) - 0.78))) * step(0.46, abs(q.z));
                if (antBand > 0.5) {
                    baseCol = vec3(0.055, 0.058, 0.064);
                    metallic = 0.10;
                    rough = 0.36;
                }

                if (uLightMode == 1) {
                    baseCol = vec3(dot(baseCol, vec3(0.2126, 0.7152, 0.0722)) * 1.15);
                }

                vec3 F0 = mix(vec3(0.04), baseCol, metallic);
                vec3 direct = shadeDirectLight(N, V, keyL, keyCol, baseCol, metallic, rough, F0) * shKey;
                direct += shadeDirectLight(N, V, rimL, rimCol, baseCol, metallic, rough, F0) * shRim;

                vec3 R = reflect(-V, N);
                vec3 envSpec = evalStudioEnv(R, uLightMode);
                vec3 envDiff = evalStudioEnv(N, uLightMode);
                vec3 F = F_Schlick(max(dot(N, V), 0.0), F0);

                float strip=exp(-pow(abs(q.x+.32)/.45,2.))+.72*exp(-pow(abs(q.x-.86)/.22,2.));
                float polish=smoothstep(.044,.048,abs(q.y-.059));
                float brush=valueNoise(vec2(q.x*18.+q.z*30.,q.y*420.));
                col=baseCol*(.08+strip*.61+polish*.74)*(.79+.29*brush)
                     +direct + baseCol * (1.0 - metallic) * envDiff * 0.45 * ao
                             + envSpec * F * mix(0.85, 0.45, rough) * ao;
            } else if (matId == 2) {
                // Dark rubberized contact gasket under chassis
                vec3 baseCol = vec3(0.032, 0.034, 0.038);
                if (uLightMode == 1) baseCol = vec3(0.045);
                vec3 direct = shadeDirectLight(N, V, keyL, keyCol, baseCol, 0.0, 0.65, vec3(0.03)) * shKey;
                col = direct + baseCol * evalStudioEnv(N, uLightMode) * 0.45 * ao;
            } else {
                // Glossy 2.5D Beveled Cover Glass over Emissive PenTile OLED Matrix
                float NoV = max(dot(N, V), 0.001);
                vec3 F0_glass = vec3(0.043); // Aluminosilicate glass IOR ~1.52
                vec3 F_glass = F_Schlick(NoV, F0_glass);

                // Compute refracted ray inside cover glass for optical parallax
                vec3 Nlocal = vecToLocal(N);
                vec3 rdInLocal = refract(rdLocal, Nlocal, 1.0 / 1.52);

                // Check if on top flat face vs 2.5D curved perimeter bevel
                float topFaceMask = smoothstep(0.86, 0.985, Nlocal.y);

                vec2 sub=q.xz+rdInLocal.xz*(GLASS_THICK/max(-rdInLocal.y,.28));
                float edge=sdRoundBox2D(sub,DISP_HALF,DISP_R);
                float activeArea=1.-smoothstep(-.001,.001,edge);
                vec2 lens=sub-vec2(-.885,0.);
                float r=length(lens);
                float camera=1.-smoothstep(.023,.025,r);
                vec3 underLit=vec3(.002,.003,.005);
                underLit+=camera*(vec3(.025,.05,.106)*exp(-abs(r-.013)*540.)
                       +vec3(.2,.38,.86)*exp(-length(lens+vec2(.004,.006))*450.));
                if(abs(q.x+.986)<.006 && abs(q.z)<.085)
                    underLit+=vec3(.028)*smoothstep(.2,.75,fract(q.z*190.));
                // Subtle glass edge internal light-piping along the 2.5D curved bevel
                float bevelMask = 1.0 - topFaceMask;
                vec3 bevelTint = (uLightMode == 1) ? vec3(0.18) : vec3(0.09, 0.14, 0.15);
                underLit += bevelTint * bevelMask * (0.25 + 0.55 * pow(1.0 - NoV, 2.5));

                // Emissive PenTile subpixel light transmitted out through cover glass
                vec3 emission = display(sub)*activeArea*(1.-camera) * topFaceMask * (1.0 - F_glass);
                if (uLightMode == 1) {
                    // Mute emission in grayscale structural inspection mode
                    emission *= .78;
                } else if (uLightMode == 2 || uLightMode == 3) {
                    // Slightly temper emission in grazing/backlit so studio rim & bevel stay dramatic
                    emission *= 0.85;
                }

                // Crisp studio softbox reflection on glossy oleophobic cover glass
                vec3 R = reflect(-V, N);
                vec3 envSharp = evalStudioEnv(R, uLightMode);
                vec3 envBroad = evalStudioEnv(normalize(mix(R, N, 0.18)), uLightMode);
                vec3 glassSpec = mix(envSharp, envBroad, 0.14) * F_glass;

                // Direct specular highlight from key & rim softboxes
                vec3 directSpec = shadeDirectLight(N, V, keyL, keyCol, vec3(0.0), 0.0, 0.045, F0_glass) * shKey;
                directSpec += shadeDirectLight(N, V, rimL, rimCol, vec3(0.0), 0.0, 0.055, F0_glass) * shRim;

                float card=smoothstep(-.88,-.84,-q.x+.46*q.z)*smoothstep(.05,1.,q.x-.46*q.z);
                col=underLit*(1.-F_glass)+emission+glassSpec*.61+directSpec*.25
                    +vec3(.041,.053,.068)*card + vec3(.13,.15,.18)*exp(-abs(q.z+.23*q.x+.535)*27.)*topFaceMask;
            }
        }
    }

    // Subtle photographic vignette (gentle, keeps corners well above black)
    float vig = 1.0 - 0.16 * dot(uv, uv);
    col *= clamp(vig, 0.78, 1.0);

    // Pure neutral grayscale enforcement for uLightMode == 1
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    // ACES Filmic Tone Mapping + sRGB gamma (calibrated for hero lum 10..246, 0% black/clipped)
    col = acesToneMap(col * 0.96);
    col = clamp(col, vec3(0.00048), vec3(0.945));
    col = pow(col, vec3(1.0 / 2.2));

    return col;
}
void main(){
    vec2 px=gl_FragCoord.xy;
    vec2 offset=vec2(.23,-.21);
    fragColor=vec4(.5*(render(px-offset)+render(px+offset)),1.);
}
