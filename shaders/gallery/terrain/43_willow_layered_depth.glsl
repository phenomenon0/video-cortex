#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-43-willow-layered-depth
// Study 43: Willow Carr on an Oxbow Bar — Multi-Layer Depth Impostors (Separated Local Depth Slices)
// Hash functions adapted from David Hoskins, Hash without Sine (MIT): https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT): https://github.com/TheRealMJP/BakingLab
// Procedural shader-time analog of layered depth impostors (after Schaufler 1998 & Shade et al. 1998); no baked textures or hardware instancing.
precision highp float;
precision highp int;

// World coordinates in metres; +Y up.
// Uniforms:
//   uResolution : viewport pixels (standalone hero renders when only uResolution is set)
//   uTime       : seconds; seamless 3.0s loop (weeping frond wave, oxbow water ripples, high clouds; hero at t=1.2)
//   uOpen       : >0.5 splits screen left=7-slice layered impostor / right=14-slice reference stack
//   uView       : 0=hero oxbow bar & reflective water, 1=close-up beneath weeping curtain & trunk, 2=reverse oxbow bend
//   uCamMode    : 1=close-up when uView==0
//   uLight      : 0=luminous misty morning golden sun, 1=high daylight, 2=low dawn grazing light
//   uLightMode  : 0=default, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug      : 0=beauty,
//                 1=depth-slice mechanism (front-to-back spectral ramp cyan->lime->gold->magenta per slice; ivory=3D trunks),
//                 2=placement & landform (oxbow bathymetry/point-bar/bank contours, DDA grid, root rings, slice coverage heatmap)
//   uSlide      : lateral camera translation in metres (demonstrates parallax between front/rear slices and 3D trunks)
//   uReference  : !=0 doubles local depth-slice stack (7->14 slices) & uses finer terrain traversal
//   uEye,uTarget: custom world-space camera when length(uEye - uTarget) > 0.001
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode, uReference;
uniform float uSlide;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const vec2 OLD_WILLOW=vec2(-3.9,12.8);
const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 580.0;
const float SLOPE = 2.4;
const float HAZE = 128.0;
const float CELL = 8.0;
const float WATER_Y = 0.0;

const vec3 EYE = vec3(3.95, 1.19, -3.65);
const vec3 LOOK = vec3(1.32, 4.04, 22.0);
const vec3 CLOSE_EYE = vec3(-0.8, 1.80, 4.6);
const vec3 CLOSE_LOOK = vec3(-3.5, 2.75, 12.6);
const vec3 REV_EYE = vec3(11.5, 3.2, 47.0);
const vec3 REV_LOOK = vec3(-2.5, 2.2, 12.0);

const vec3 SUN_HERO = vec3(-0.124, 0.243, 0.97);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return a<b?smoothstep(a,b,x):1.0-smoothstep(b,a,x); }

// David Hoskins, Hash without Sine (MIT)
float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}
vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}
float hash13(vec3 p3) {
  p3 = fract(p3 * 0.1031);
  p3 += dot(p3, p3.zyx + 31.32);
  return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p), f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + 1.0), f.x), f.y);
}
float vnoise3(vec3 p) {
  vec3 i = floor(p), f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n000 = hash13(i);
  float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
  float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
  float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
  float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
  float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
  float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
  float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
  float nx00 = mix(n000, n100, f.x);
  float nx10 = mix(n010, n110, f.x);
  float nx01 = mix(n001, n101, f.x);
  float nx11 = mix(n011, n111, f.x);
  return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

const mat2 ROT2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = ROT2 * p * 2.03 + 17.1;
  s += 0.26 * vnoise(p);
  p = ROT2 * p * 2.05 - 9.4;
  s += 0.14 * vnoise(p);
  p = ROT2 * p * 2.07 + 4.3;
  s += 0.08 * vnoise(p);
  return s;
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fbm(p) - 1.0); }

// Sinuous oxbow channel centerline & width
float oxbowCenterX(float z) {
  return 7.8 + 10.5 * sin(z * 0.032 - 0.55) + 4.2 * sin(z * 0.072 + 1.15);
}
float oxbowHalfWidth(float z) {
  return 8.5 + 2.4 * sin(z * 0.044 + 0.8) + 1.4 * (vnoise(vec2(z * 0.05, 4.2)) - 0.5);
}

// True bed/bar substrate elevation (metres; <0 is submerged oxbow channel bed)
// Builds a wide, gently shelving, irregular silty point-bar bench with protruding sand fingers & low submerged shoal bars
float substrate(vec2 p) {
  float cx = oxbowCenterX(p.y);
  float hw = oxbowHalfWidth(p.y);
  float dx = p.x - cx;
  // Multi-scale organic shoreline scalloping & downstream-angled point-bar sand fingers
  vec2 flowP = vec2(p.x * 0.22 - p.y * 0.09, p.y * 0.13);
  float fingerMacro = fbm(flowP + vec2(4.1, 1.7)) - 0.5;
  float fingerMid = fbm(flowP * 2.4 + vec2(-2.3, 6.8)) - 0.5;
  float bankWarp = 4.4 * fingerMacro + 1.85 * fingerMid;
  float distFromBank = abs(dx) - hw + bankWarp;

  float isPointBar = 1.0 - band(-2.0, 2.0, dx);
  // Gently shelving asymmetric river bed: very shallow shoal apron on point bar side (dx<0), deeper thalweg toward outer bank
  float thalwegShift = (dx - hw * 0.22) / (hw * 1.08);
  float channelDepth = -1.45 * (1.0 - sq(sat(abs(thalwegShift)))) - 0.12;

  // Protruding low sand fingers, braided submerged silt shoals (-0.25m..+0.12m) & shallow embayments along the point bar
  float shoalZone = band(-6.5, 0.8, distFromBank) * (1.0 - band(1.4, 7.2, distFromBank)) * isPointBar;
  float sandFingers = (0.46 * fingerMacro + 0.28 * fingerMid + 0.09 * (fbm(p * 0.85) - 0.5)) * shoalZone;
  // Secondary submerged/barely-emergent longitudinal point-bar sand bar sitting just offshore (-0.12m..+0.08m)
  float offBar = exp(-sq((distFromBank + 2.4 + 1.8 * fingerMacro) * 0.58)) * (0.42 + 0.32 * fingerMid) * isPointBar;

  // Very gentle shelving silty bench rising gradually inland (NO raised asphalt lip)
  float benchSlope = band(-3.6, 5.2, distFromBank) * 0.42
                   + band(3.2, 16.0, distFromBank) * (0.95 + 0.24 * sin(distFromBank * 0.48 + 1.8 * fbm(p * 0.07)))
                   + band(12.0, 48.0, distFromBank) * (1.7 + 2.5 * fbm(p * 0.025 + 2.3));
  // Outer cutbank (right bank) keeps a crisp, natural earthen river bank (unblurred, irregular shoreline notches)
  float cutRise = band(-1.4, 5.5, distFromBank) * 1.65
                + band(4.8, 42.0, distFromBank) * (2.3 + 3.0 * fbm(p * 0.028 + 7.1));

  float landH = mix(cutRise, benchSlope, isPointBar);
  float hummock = 0.18 * fbm(p * 0.28 + 3.1) + 0.06 * ridge2(p * 1.25) + 0.024 * fbm(p * 4.0);
  // Broken sedge tussock micro-mounds scattered only above the wettest silt edge
  float sedgeBump = 0.085 * band(0.54, 0.84, fbm(p * 1.9 + 7.4)) * band(0.08, 0.45, landH) * (1.0 - band(1.1, 2.2, landH));
  // Smooth continuous transition across the waterline (zero hard step)
  float blendW = isPointBar > 0.5 ? band(-4.8, 1.8, distFromBank) : band(-2.2, 1.2, distFromBank);
  float base = mix(channelDepth, landH + hummock + sedgeBump, blendW) + sandFingers + offBar;

  // Soft distant river-valley wooded bluffs on far horizon (broad gentle hills, zero narrow tips)
  float farBluff = band(125.0, 260.0, p.y) + band(68.0, 175.0, abs(dx)) * 0.55;
  if (farBluff > 0.001) {
    float bluffH = 39.0 * sq(fbm(p * 0.0068 + vec2(3.4, 1.2))) + 10.0 * fbm(p * 0.011 + 5.0);
    base += sat(farBluff) * (5.0 + bluffH+6.1*fbm(p*.155)+2.*vnoise(p*.65));
  }
  // Bank slumps and an upstream scour pocket around the exposed bar.
  base+=isPointBar*(.21*exp(-sq((p.y-5.)*.48))-.26*exp(-sq((p.y-9.)*.56)))*band(5.,.7,abs(distFromBank));
  // Riparian scrub on older terraces beyond the open grass shelf
  float thicket=band(19.,36.,distFromBank)*band(.28,.62,fbm(p*.068+13.));
  base+=thicket*(.64+3.7*fbm(p*.32)+.91*vnoise(p*1.6));
  // Water-sorted small gravel lodged in pockets along the wash line.
  if(base>-.045 && base<.34 && abs(p.y)<42.){
    vec2 uv=p*vec2(6.1,7.5);
    vec2 cell=floor(uv);
    vec2 disp=hash22(cell+49.);
    vec2 local=fract(uv)-.5-.31*(disp-.5);
    float mound=sat(1.-dot(local,local)/sq(.115+.215*disp.x));
    float pack=band(.36,.66,vnoise(p*1.8)+.21*(disp.y-.5));
    base+=band(42.,32.,abs(p.y))*band(-.045,.025,base)*band(.34,.16,base)*pack*mound*(.012+.032*disp.y);
  }
  return base;
}

float height(vec2 p) { return max(WATER_Y, substrate(p)); }

// Shared silty sand, pebble & current-ripple substrate used seamlessly above AND below the waterline
vec3 riverSedimentBed(vec2 q, float sub, float fineFade) {
  float f2 = fbm(q * 0.72 - 3.4);
  float fine = fbm(q * 4.4);
  float microGrain = fbm(q * 16.0 + 2.7);
  // Delicate river-current sand ripples angled along channel flow
  float ripple = 0.5 + 0.5 * sin(q.x * 6.8 - q.y * 2.4 + 3.8 * f2);
  vec3 siltyOchre = mix(vec3(0.24, 0.19, 0.12), vec3(0.42, 0.34, 0.21), 0.45 * fine + 0.35 * ripple + 0.20 * microGrain);
  vec3 paleSand = mix(vec3(0.46, 0.38, 0.24), vec3(0.66, 0.56, 0.38), 0.45 * fine + 0.35 * ripple + 0.20 * microGrain);
  // Warm damp sand fingers vs darker organic river silt settled in lower swales
  float sandSpit = band(0.32, 0.72, fbm(q * 0.35 + 1.8) + 0.25 * ripple);
  vec3 bed = mix(siltyOchre, paleSand, sandSpit * band(-0.35, 0.25, sub));
  // Scattered river cobbles & fine shingle pebbles on sand fingers and submerged shoals
  float cobble = band(0.56, 0.80, vnoise(q * 11.5 + 2.1) * vnoise(q * 26.0 - 1.7)) * fineFade;
  float finePeb = band(0.60, 0.84, vnoise(q * 32.0 + 5.1) * vnoise(q * 60.0 - 3.4)) * fineFade;
  vec3 cobbleCol = mix(vec3(0.22, 0.19, 0.14), vec3(0.54, 0.47, 0.36), vnoise(q * 9.5 + 6.4));
  bed = mix(bed, cobbleCol, sat(cobble * 0.62 + finePeb * 0.42));
  // Subtle capillary water-darkening across the damp meniscus (continuous across sub == 0)
  float dampDark = mix(0.66, 1.0, band(-0.04, 0.22, sub));
  float stain=band(.3,.63,vnoise(q*2.7))*(vnoise(q*27.)-.5);
  return bed * dampDark*(1.+.67*stain*fineFade);
}

// Rich oxbow point-bar material: irregular silty sand bench, broken sedge tufts & willow leaf wrack
vec3 terrainMaterial(vec3 p, vec3 N, float footprint, float tauPhase, out float rough, out float wetness) {
  vec2 q = p.xz;
  float sub = substrate(q);
  float f1 = fbm(q * 0.18 + 1.9);
  float f2 = fbm(q * 0.72 - 3.4);
  float fine = fbm(q * 4.2);
  float fineFade = 1.0 - band(0.025, 0.30, footprint);

  // Seamless silty/sandy sediment base matching the submerged shoal bed continuously across sub == 0
  vec3 col = riverSedimentBed(q, sub, fineFade);

  // Broken irregular clumps of wetland sedge, mossy turf & golden river reeds (NEVER a continuous flat carpet)
  vec2 windQ = q;
  float tuftClump = band(0.46, 0.76, fbm(q * 0.58 + 5.1) + 0.25 * (fbm(q * 1.9) - 0.5));
  float blade = fbm(windQ * 15.0 - 1.3) * fineFade;
  vec3 sedge = mix(vec3(0.062, 0.142, 0.040), vec3(0.24, 0.32, 0.085), 0.62 * fbm(windQ * 3.4 + 5.2) + 0.38 * blade);
  vec3 reedGold = vec3(0.44, 0.35, 0.14) * (0.68 + 0.52 * blade);
  vec3 moss = vec3(0.055, 0.132, 0.040) * (0.68 + 0.60 * fine);

  // Broken pioneer sedge tufts creep onto higher sand fingers (sub > 0.05), filling into carr meadow inland (sub > 0.38)
  float brokenTuft = tuftClump * band(0.04, 0.24, sub);
  float fullVeg = band(0.24, 0.65, sub + 0.24 * (f1 - 0.5));
  float vegMask = sat(max(brokenTuft * 0.88, fullVeg));
  col = mix(col, mix(sedge, moss, band(0.44, 0.76, f1) * 0.58), vegMask * 0.90);

  // Broken golden sedge & dried rush clusters along wrack margin
  float reedPatch = band(0.44, 0.72, f2) * band(0.06, 0.36, sub) * (1.0 - band(0.75, 1.65, sub));
  col = mix(col, reedGold, reedPatch * 0.72);

  // Washed-up woody twig litter, dark peat wrack & golden-brown fallen willow leaves along the wet silty bench
  float wrackBand = band(0.015, 0.11, sub) * (1.0 - band(0.18, 0.42, sub));
  float litterN = fbm(q * 2.8 + 9.4);
  float twigs = band(0.62, 0.82, ridge2(q * 7.5 + 2.3) * vnoise(q * 14.0 - 1.8)) * fineFade;
  float leafLitter = band(0.54, 0.78, vnoise(q * 18.0 + 4.2)) * fineFade;
  vec3 twigCol = mix(vec3(0.14, 0.10, 0.068), vec3(0.32, 0.26, 0.19), fine);
  vec3 deadLeaf = vec3(0.36, 0.27, 0.11) * (0.7 + 0.5 * fine);
  col = mix(col, twigCol, wrackBand * (twigs * 0.82 + band(0.55, 0.82, litterN) * 0.35));
  col = mix(col, deadLeaf, wrackBand * leafLitter * 0.48 * band(0.38, 0.72, litterN));

  // Exposed loamy river clay on steeper outer cutbanks (right bank)
  float steepBank = 1.0 - band(0.68, 0.92, N.y);
  col = mix(col, vec3(0.18, 0.135, 0.085) * (0.72 + 0.48 * fine), steepBank * 0.78);

  wetness = 1.0 - band(0.0, 0.24, sub);
  rough = mix(0.86, 0.24, wetness);
  return col;
}

// Luminous misty river-valley morning sky with soft sunlit cumulus (exact 3.0s loop)
vec3 skyColor(vec3 v, vec3 sun, float tauPhase, int lightMode) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = lightMode == 3 ? vec3(0.10, 0.20, 0.40) : vec3(.008,.171,.341);
  vec3 horizon = lightMode == 3 ? vec3(0.95, 0.76, 0.48) : vec3(.864, .782, .586);
  if (lightMode == 2) {
    zenith = vec3(0.09, 0.19, 0.39);
    horizon = vec3(0.92, 0.74, 0.48);
  }
  vec3 c = mix(horizon, zenith, pow(sat(y), .22));
  c += vec3(0.095, 0.094, 0.07) * pow(s, 4.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.09);
  vec2 drift = vec2(0.018 * sin(tauPhase), 0.007 * cos(tauPhase));
  vec2 cq = ROT2 * q * vec2(2.43, 3.36) + vec2(31.0, 12.0) + drift;
  cq+=vec2(.48,.81)*(fbm(cq*.5)-.5);
  float cloud = 0.58 * fbm(cq * 0.70) + 0.28 * fbm(cq * 2.1 + 2.8) + 0.14 * vnoise(cq * 6.5);
  float cLit = 0.58 * fbm((cq + sun.xz * 0.11) * 0.70) + 0.28 * fbm((cq + sun.xz * 0.11) * 2.1 + 2.8);
  float veil = band(0.466, 0.66, cloud) * band(0.02, 0.20, y);
  float lit = sat(0.14 + 3.5 * (cloud - cLit) + 0.17 * s * s);
  vec3 cDark = lightMode == 3 ? vec3(0.56, 0.50, 0.46) : vec3(.18,.221,.302);
  vec3 cLight = lightMode == 3 ? vec3(1.24, 0.96, 0.64) : vec3(1.35,.909,.61);
  c = mix(c, mix(cDark, cLight, lit), veil * 0.43);

  c += vec3(1.12,.664,.263) * pow(s, 28.0) + vec3(6.,4.8,2.9)*band(.99979,.99991,s)+vec3(2.12,.91,.228)*pow(s,210.);
  if (lightMode == 1) {
    float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = vec3(g);
  }
  return c;
}

// --- Deterministic Willow Carr Instance Phenotype ---
struct WillowSpec {
  vec3 root;
  vec3 crownC;
  vec3 crownR;
  float h;
  float trunkR;
  vec2 lean;
  float droop;
  float seed;
  vec3 leafTint;
};

bool getWillow(vec2 id, out WillowSpec sp) {
  vec2 rand = hash22(id + vec2(23.1, 13.7));
  float seed = hash12(id + vec2(51.9, 31.3));
  vec2 root = (id + 0.18 + 0.64 * rand) * CELL;

  // Deterministic hero weeping willows framing the curving oxbow bar & reflective water
  bool isHeroLeft = (abs(id.x + 1.0) < 0.2 && abs(id.y - 1.0) < 0.2);
  bool isHeroMid = (abs(id.x + 0.0) < 0.2 && abs(id.y - 3.0) < 0.2);
  bool isHeroBank = (abs(id.x - 2.0) < 0.2 && abs(id.y - 2.0) < 0.2);
  if (isHeroLeft) {
    root = OLD_WILLOW;
    seed = 0.88;
    rand = vec2(0.36, 0.64);
  } else if (isHeroMid) {
    root = vec2(-2.2, 24.4);
    seed = 0.76;
    rand = vec2(0.65, 0.38);
  } else if (isHeroBank) {
    root = vec2(15.4, 20.0);
    seed = 0.82;
    rand = vec2(0.48, 0.72);
  }

  if (length(root - EYE.xz) < 7.2 || length(root - REV_EYE.xz) < 6.4 || length(root - CLOSE_EYE.xz) < 4.5)
    return false;
  if (root.y < -16.0 || root.y > 144.0 || abs(root.x) > 85.0)
    return false;

  // Root willows strictly on moist/elevated oxbow bar & river banks (never in shallow water or sand fingers)
  if(!isHeroLeft && root.y<19.0 && root.x<5.0 && root.x> -12.0) return false;
  float distBank=abs(root.x-oxbowCenterX(root.y))-oxbowHalfWidth(root.y);
  if(distBank < -5. || distBank>34.)return false;
  float sub = substrate(root);
  if (sub < 0.20 || sub > 4.6) return false;

  float cx = oxbowCenterX(root.y);
  float hw = oxbowHalfWidth(root.y);
  float bankDist = abs(root.x - cx) - hw;
  float carrDensity = fbm(root * 0.045 + vec2(6.1, 2.7));
  float prob = (0.34 + 0.50 * band(0.26, 0.68, carrDensity)) * band(34.0, 2.0, bankDist);
  if (!isHeroLeft && !isHeroMid && !isHeroBank && hash12(id + vec2(79.3, 19.1)) > prob)
    return false;

  float h = isHeroLeft ? 9.5 : (isHeroMid ? 9.2 : (isHeroBank ? 8.5 : (5.0 + 5.8 * pow(seed, 1.1))));
  // Recruitment pulses on sheltered moist banks, shorter regrowth at cut-bank gaps
  float maturity=band(.28,.67,fbm(root*.057+9.2));
  if(!isHeroLeft){
    float cut=band(16.,24.,root.x)*band(19.,32.,root.y)*band(54.,40.,root.y);
    h*=mix(.53,1.05,maturity)*(1.-.48*cut);
    if(root.x>12. && root.y>30. && root.y<55. && root.x>.39*root.y)return false;
    if(root.x>12. && root.y>54.)h*=.56+.65*rand.x;
    if(root.x< -11. && root.y<23.)h*=.42;
    if(root.x>9. && root.y>20. && root.x>.52*root.y) h*=.42+.36*maturity;
    // Flood damage and younger, broad stools along the outer cut.
    float gap=band(12.,17.,root.x)*band(24.,34.,root.y)*band(68.,53.,root.y);
    h*=1.-gap*(.29+.46*rand.y);
    if(root.x<0. && root.y>19. && root.y<34.) h*=.68+.21*rand.y;
    h=max(1.86,h);
  }
  float rx = h * (0.38 + 0.23 * rand.x+.12*(1.-maturity));
  float ry = h * (0.235 + 0.26 * rand.y);
  if(!isHeroLeft)rx*=mix(1.31,.81,band(2.,9.,h))*(.8+.35*rand.y);
  float toWater = (cx > root.x) ? 1.0 : -1.0;
  vec2 lean = vec2(toWater * ((.38 + 1.35 * rand.x)*h/8.), (rand.y - 0.5) * 0.80);
  lean+=vec2((rand.y-.5)*.39*h,(rand.x-.5)*.29*h);
  if (isHeroLeft) lean = vec2(2.25, 0.20);

  sp.root = vec3(root.x, sub, root.y);
  sp.h = h;
  sp.trunkR = (0.16 + 0.17 * seed) * clamp(h / 8.5, 0.68, 1.30);
  sp.lean = lean;
  sp.crownR = vec3(rx, ry, rx * (0.88 + 0.22 * rand.y));
  sp.crownC = sp.root + vec3(lean.x, h * 0.60, lean.y);
  sp.droop = .13 + .81 * seed;
  sp.seed = seed;

  vec3 cChartreuse = vec3(0.33, 0.265, 0.054);
  vec3 cEmerald = vec3(0.085, 0.19, 0.103);
  vec3 cSilver = vec3(0.14, 0.235, 0.144);
  sp.leafTint = mix(mix(cEmerald, cChartreuse, rand.x), cSilver, band(0.48, 0.90, seed) * 0.58);
  return true;
}

// --- Analytical 3D Gnarled Mossy Willow Trunk, Surface Roots & Arching Boughs ---
void intersectLimb3D(vec3 o, vec3 v, vec3 a, vec3 b, float r0, float r1, float seed,
                     inout float tBest, inout vec3 nBest, inout vec3 albBest, inout float aoBest) {
  vec3 axis = b - a;
  float L = length(axis);
  if (L < 0.001) return;
  axis /= L;
  vec3 q = o - a;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float A = dot(dx, dx) - k * k * dy * dy;
  float B = dot(ox, dx) - k * dy * r;
  float C = dot(ox, ox) - r * r;
  float disc = B * B - A * C;
  float t=tBest;
  vec3 radial=axis;
  if(disc>0. && abs(A)>1e-6){
    float sideT=(-B-sqrt(disc))/A;
    float y=oy+dy*sideT;
    if(sideT>.05 && sideT<t && y>=0. && y<=L){
      t=sideT;radial=normalize(ox+dx*t);
    }
  }
  // Close elbows with shared round joints at the actual endpoint radius.
  for(int i=0;i<2;i++){
    vec3 delta=o-(i==0?a:b);
    float m=dot(v,delta),rr=i==0?r0:r1;
    float d=rr*rr-dot(delta-v*m,delta-v*m);
    if(d<=0.)continue;
    float cap=-m-sqrt(d);
    if(cap>.05 && cap<t){t=cap;radial=normalize(delta+v*t);}
  }
  if(t>=tBest)return;
  vec3 barkP=o+v*t;
  vec2 bUV=vec2(barkP.x*11.-barkP.z*7.,barkP.y*2.4);
  bUV.x-=barkP.y*5.3;
  bUV+=vec2(1.45,.61)*vnoise3(barkP*vec3(10.,4.,10.));
  bUV.x+=.75*vnoise(barkP.xy*3.+barkP.z)+.34*vnoise(barkP.zy*8.);
  float furrow = .48*vnoise(bUV*1.75)+.32*vnoise(bUV*4.2)+.20*vnoise3(barkP*vec3(55.,20.,55.));
  float cleft=1.-band(.018,.117,abs(furrow-.37));
  vec3 tang = normalize(cross(axis, radial)+vec3(.00001));
  float df = vnoise(bUV * 2.6 + vec2(0.10, 0.0)) - vnoise(bUV * 2.6 - vec2(0.10, 0.0));
  vec3 nW = normalize(radial + tang * df * 1.5);

  vec3 willowBark = mix(vec3(0.095, 0.078, 0.058), vec3(0.24, 0.21, 0.16), furrow);
  float mossMask = band(.39,.69, fbm(barkP.xy*3.+barkP.z)) * (1.0 - band(.55, 2.5, barkP.y)) * sat(0.45 + 0.55 * nW.y);
  willowBark = mix(willowBark, vec3(.116,.198,.045), mossMask * .98);

  tBest = t;
  nBest = nW;
  albBest = willowBark*(1.13-.52*cleft);
  aoBest = 0.23 + 1.15 * band(.28,.7,furrow);
}

// Curved, locally swollen limbs with overlapping tapered sections.
void bow(vec3 o,vec3 v,vec3 a,vec3 b,float r0,float r1,float seed,
 inout float t,inout vec3 n,inout vec3 alb,inout float ao){
 vec3 dir=normalize(b-a),p=a;
 vec3 bend=normalize(cross(dir,vec3(.63,.23,-.74)))*length(b-a);
 float radius=r0;
 for(int k=1;k<=4;k++){
   float u=float(k)*.25;
   vec3 q=mix(a,b,u)+4.*u*(1.-u)*bend*(.053*sin(seed*31.)+.019*sin(seed*8.+u*6.));
   float rad=mix(r0,r1,u)*(1.+.11*sin(seed*42.+u*9.)*sin(PI*u));
   intersectLimb3D(o,v,p,q,radius,rad,seed,t,n,alb,ao);
   radius=rad;p=q;
 }
}
bool traceWillowTrunk3D(vec3 o, vec3 v, WillowSpec sp, float limit,
                        out float tTrunk, out vec3 nTrunk, out vec3 albTrunk, out float aoTrunk) {
  tTrunk = limit;
  nTrunk = vec3(0.0, 1.0, 0.0);
  albTrunk = vec3(0.14);
  aoTrunk = 1.0;

  vec3 foot = sp.root - vec3(0.0, 0.38, 0.0);
  vec3 collar = sp.root + vec3(sp.lean.x * 0.05, sp.h * 0.09, sp.lean.y * 0.14);
  vec3 midT = sp.root + vec3(sp.lean.x * 0.29, sp.h * 0.21, sp.lean.y * 0.40);
  vec3 fork = sp.root + vec3(sp.lean.x * 0.80, sp.h * 0.365, sp.lean.y * 0.68);
  vec3 crownHub = sp.root + vec3(sp.lean.x * 0.87, sp.h * 0.64, sp.lean.y * 0.92);

  // Organic flared mossy basal root collar gripping the oxbow bank (replaces skinny tripod root fins)
  bow(o, v, foot, collar, sp.trunkR * 2.14, sp.trunkR * 1.24, sp.seed + 2.3, tTrunk, nTrunk, albTrunk, aoTrunk);
  bow(o, v, collar, midT, sp.trunkR * 1.24, sp.trunkR * 0.92, sp.seed, tTrunk, nTrunk, albTrunk, aoTrunk);
  bow(o, v, midT, fork, sp.trunkR * 0.92, sp.trunkR * 0.68, sp.seed + 0.7, tTrunk, nTrunk, albTrunk, aoTrunk);
  bow(o, v, fork, crownHub, sp.trunkR * 0.66, sp.trunkR * 0.06, sp.seed + 1.4, tTrunk, nTrunk, albTrunk, aoTrunk);


  vec3 toBase=sp.root-o;
  bool seeBase=length(toBase-v*dot(toBase,v))<2.35;
  for(int i=0;i<7;i++){
    float f=float(i), a=sp.seed*TAU+f*2.4+0.35;
    vec2 h=hash22(vec2(f,sp.seed)*37.);
    vec3 d=vec3(cos(a),0.,sin(a)), up=vec3(0,1,0);
    vec3 base=i<3?mix(midT,fork,.16+.33*f):mix(fork,crownHub,.21*(f-3.));
    float R=sp.trunkR*(.68-.066*f), L=sp.crownR.x*(.52+.2*h.x);
    vec3 knee=base+d*L*.33+up*sp.h*(.104+.07*h.y);
    vec3 tip=knee+(d+.32*cross(d,up))*L*.42+up*sp.h*(.036+.092*h.x);
    vec3 end=tip+d*L*.28+up*sp.h*(.105*h.y-.034);
    bow(o,v,base,knee,R,R*.68,f,tTrunk,nTrunk,albTrunk,aoTrunk);
    bow(o,v,knee,tip,R*.7,R*.32,f+.81,tTrunk,nTrunk,albTrunk,aoTrunk);
    bow(o,v,tip,end,R*.33,.009,f,tTrunk,nTrunk,albTrunk,aoTrunk);
    bow(o,v,knee,tip+(up*1.1-cross(d,up)*1.12)*sp.h*.072,R*.42,.014,f,tTrunk,nTrunk,albTrunk,aoTrunk);
    if(length(o-sp.root)<30.){
      for(int j=0;j<4;j++){
        vec2 z=hash22(h*71.+float(j)*.183);
        vec3 joint=j<2?mix(knee,tip,.55+.29*z.x):mix(tip,end,.38+.45*z.y);
        vec3 crook=joint+(.37*d+(.8*z.x-.33)*cross(d,up)+(.62*z.y-.15)*up)*sp.h*.14;
        vec3 sprig=crook+(d*.44+up*(.52*z.x-.48))*sp.h*.13;
        bow(o,v,joint,crook,R*(j<2?.27:.14),.015,z.y,tTrunk,nTrunk,albTrunk,aoTrunk);
        intersectLimb3D(o,v,crook,sprig,.016,.002,z.x,tTrunk,nTrunk,albTrunk,aoTrunk);
      }
    }
    if(!seeBase)continue;
    vec3 toe=sp.root+d*(.4+.68*h.y)*min(1.,sp.h*.126);
    toe.y=substrate(toe.xz)+.135*h.x-.084;
    vec3 buried=toe+d*(.32+.4*h.x)+cross(d,up)*.26;
    buried.y=substrate(buried.xz)-.14;
    intersectLimb3D(o,v,mix(sp.root,collar,.39+.38*h.y),toe,R*.55+sp.trunkR*.41,.08,f,tTrunk,nTrunk,albTrunk,aoTrunk);
    intersectLimb3D(o,v,toe,buried,.083,.023,f,tTrunk,nTrunk,albTrunk,aoTrunk);
  }
  return tTrunk < limit;
}

// --- Procedural Weeping Willow Curtain Density & Shading on a Local Depth Slice ---
// Organic billowing multi-lobe dome + domain-warped cascading weeping willow plumes (zero barcode striping)
vec3 cameraOrigin;
void evalWillowSlice(vec3 P, int sliceIdx, int numSlices, WillowSpec sp, vec3 sliceN, vec3 sun, vec3 viewDir,
                     vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                     out float alpha, out vec3 shadedCol, out vec3 debugCol) {
  alpha = 0.0;
  shadedCol = vec3(0.0);
  debugCol = vec3(0.0);

  vec3 rel = P - sp.crownC;
  float dropFrac = sat((sp.crownC.y - P.y) / max(sp.h * 0.50, 1.0));
  // Smooth organic wind wave traveling down cascading willow fronds (exact 3.0s loop)
  vec2 sway = vec2(sin(tauPhase + sp.root.x * 0.15 + P.y * 0.48 + sp.seed * TAU),
                   cos(tauPhase + sp.root.z * 0.17 - P.y * 0.42 + sp.seed * 4.1)) * (0.049 + 0.205 * dropFrac);
  // Constrain motion to the local sheet so its density moves with the shoot.
  sway-=sliceN.xz*dot(sway,sliceN.xz);
  vec3 relW = rel - vec3(sway.x, 0.0, sway.y);
  vec3 q = relW / sp.crownR;

  float rH = length(q.xz);
  float bottomLocalY = (sp.root.y + 0.48 + 0.62 * (1.0 - sp.droop) - sp.crownC.y) / sp.crownR.y;
  if (q.y < bottomLocalY - 0.18 || q.y > 1.05 || rH > 1.12) return;

  // Irregular organic multi-lobe billowing willow crown silhouette (breaks uniform cylinder/dome repetition)
  float az = atan(q.z, q.x+1.e-7);
  float crownLobe = 0.90 + 0.19 * sin(az * 3.0 + sp.seed * 11.0) + 0.10 * cos(az * 5.0 - sp.seed * 17.0);
  vec3 qLobe = vec3(q.x / crownLobe, q.y, q.z / crownLobe);
  float rLobe = length(qLobe.xz);
  float damage=band(.3,.85,vnoise(vec2(q.x*2.35+sp.seed*19.,q.z*2.35)));
  qLobe.y+=.46*damage-.07+.105*q.x*sin(21.*sp.seed);
  float domeEnv = qLobe.y > 0.04
                  ? (1.0 - dot(qLobe, qLobe))
                  : (1.0 - sq(rLobe / (1.02 - 0.09 * sat(-qLobe.y))));
  if (domeEnv < -0.43) return;

  // Hollow vaulted lower interior around the mossy trunk while upper dome drapes organically over the fork
  float cavity = (1.0 - band(0.24, 0.56, rH)) * band(0.08, -0.34, q.y);
  // Naturally staggered cascading curtain hem lengths around crown perimeter
  float hemWave = 0.28 * sin(az * 4.0 + sp.seed * 13.0) + 0.18 * sin(az * 9.0 - sp.seed * 7.0)
                + 0.12 * (vnoise(3.*vec2(cos(az),sin(az))+sp.seed*5.) - 0.5);
  hemWave+=.72*(vnoise(relW.xz*1.4)-.28);
  hemWave+=.94*damage+.44*(1.-sp.droop);
  float hemFade = band(bottomLocalY - 0.04 + hemWave * 0.36, bottomLocalY + 0.14 + hemWave * 0.36, q.y);

  // Domain-warped organic cascading weeping willow plumes (100% world-anchored 3D noise, ZERO periodic stripes)
  vec3 pW = P - vec3(sway.x, 0.0, sway.y);
  vec3 flowWarp = vec3(vnoise3(pW * 0.95 + sp.seed * 11.0) - 0.5,
                       vnoise3(pW * 0.95 + 17.3) - 0.5,
                       vnoise3(pW * 0.95 - 9.1) - 0.5) * 0.52;
  vec3 pFlow = pW + flowWarp;

  float plumeMacro = vnoise3(vec3(pFlow.x * 1.95, pFlow.y * 0.56, pFlow.z * 1.95) + sp.seed * 17.0);
  float plumeMid = vnoise3(vec3(pFlow.x * 4.6, pFlow.y * 1.35, pFlow.z * 4.6) - sp.seed * 9.0 + float(sliceIdx) * 0.45);
  float leafSprig = mix(.5,vnoise3(vec3(pW.x * 15.5, pW.y * 6.8, pW.z * 15.5) + sp.seed * 23.0),
    .37+.63*band(.127,.035,length(P-cameraOrigin)/uResolution.y));
  float leafMicro = mix(.5,vnoise3(vec3(pW.x * 26.0, pW.y * 13.0, pW.z * 26.0) - sp.seed * 13.0),band(.085,.022,length(P-cameraOrigin)/uResolution.y));

  // Crisp noise-broken botanical crown boundary against sky (no foggy airbrushed dome halo)
  float envMask = smoothstep(-0.06, 0.14, domeEnv + (leafSprig - 0.48) * 0.44 + (plumeMid - 0.5) * 0.26)
                * band(1.05, 0.92, q.y) * band(1.12, 0.98, rH);

  // Fuller billowing bough tufts at dome crown, crisp lacy cascading willow tendrils below for sharp slice parallax
  float domeFull = band(-0.14, 0.52, q.y);

  float leafCut = smoothstep(0.36 - 0.12 * domeFull, 0.50 - 0.08 * domeFull, 0.60 * leafSprig + 0.40 * leafMicro);

  // Lateral coordinate on the individual depth plane. Alternating narrow leaf blades.
  float across=dot(relW.xz,vec2(sliceN.z,-sliceN.x));

  float row=across+.26*(vnoise(vec2(across*1.4+sp.seed*18.,P.y*.69))-.5)+.053*sin(P.y*1.67+across*3.+sp.seed*18.)+.019*sin(P.y*4.+across*7.);
  float pix=length(P-cameraOrigin)*1.05/uResolution.y;
  float bladeMask=0.;
  vec2 h=vec2(.5);
  if(pix<.045){
    float line=floor(row/.155);
    for(int b=-1;b<=1;b++){
      vec2 key=vec2(line+float(b),float(sliceIdx)+sp.seed*44.);
      vec2 r=hash22(key);
      float dist=row-(key.x+.14+.72*r.x)*.155-.038*sin(P.y*(1.7+2.*r.x)+r.y*36.);
      float density=12.+14.*r.y;
      dist+=.074*cos(P.y*(.61+r.y)+r.x*28.);
      float node=P.y*density+r.x*19.;
      float gate=band(.12,.49,vnoise(vec2(key.x*.81+key.y,P.y*.58+r.y*9.)));
      float tw=(1.-band(.002-pix,.003+pix,abs(dist)))*min(1.,.0055/pix)*(.28+.72*gate);
      bladeMask=max(bladeMask,tw);
      for(int a=0;a<6;a++){
        float n=floor(node)+float(a);
        vec2 u=hash22(key+vec2(n,3.41*n));
        float dy=(n+.77*u.y-node)/density;
        float side=mod(n,2.)*2.-1.;
        float len=(.058+.097*u.x)*(.76+.42*r.y);
        if(u.y<.081)continue;
        float f=dy/len;
        if(f<0.||f>1.)continue;
        float lateral=side*len*(.09+.52*u.y)*f*(2.15-1.15*f)+.018*sin(PI*f)*(u.x-.5);
        float wid=(.004+.010*u.y)*4.*f*(1.-f)*(.76+.52*f);
        float alphaLeaf=band(.232,.202,abs(row-(key.x+.5)*.155))*band(wid+pix*.78,wid-pix*.78,abs(dist-lateral))*min(1.,wid/pix)*gate;
        h=mix(h,u,band(.0,.6,alphaLeaf)); bladeMask=max(bladeMask,alphaLeaf);
      }
    }
  }
  float resolved=1.-band(.010,.038,pix);
  float spray=band(.28,.63,plumeMacro*.47+plumeMid*.53+.17*domeFull);
  float bundle=band(.24,.65,vnoise(relW.xz*1.46+.24*relW.y+sp.seed));
  float mesh=mix(leafCut*(.68+.26*bundle), sat((.101+.38*band(-.48,.42,q.y)+.18*bundle)*leafCut+bladeMask*1.72),resolved);

  float rawCov=envMask*hemFade*(1.-cavity)*mix(spray,.45+.55*bundle,.36)*mesh;
  leafSprig=mix(leafSprig,h.y,.74*resolved);


  // Consistent optical thickness between 7-slice standard & 14-slice reference stacks
  float sliceScale = 7.0 / float(numSlices);
  alpha = sat(1.0 - pow(max(1.0 - rawCov * 1.18, 1e-4), sliceScale));
  if (alpha < 0.03) return;

  // Crisp bumpy lanceolate leaf-cluster 3D normal on this slice
  vec3 outN = normalize(vec3(qLobe.x, max(qLobe.y, 0.14) * 0.85, qLobe.z) + vec3(0.0, 0.18, 0.0));
  vec3 bump = vec3(leafSprig - 0.5, leafMicro - 0.45, plumeMid - 0.5);
  vec3 leafN = normalize(outN + 1.35 * bump);

  // Richer depth contrast between sunlit outer chartreuse weeping tips & shadowed emerald inner slices
  float sunProj = dot(rel, sun) / max(sp.crownR.x, 0.5);
  float sunTrans = sat(0.077 + 0.923 * band(-0.72, 0.64, sunProj + 0.34 * q.y+.47*(bundle-.5)));
  float outerAO = sat(0.16 + 0.84 * (0.55 * rH + 0.45 * sat(q.y * 0.5 + 0.5)) * (0.52 + 0.48 * plumeMid));

  float wrapDiff = sat((dot(leafN, sun) + 0.28) / 1.28);
  float sss = pow(max(dot(viewDir, sun), 0.0), 3.0) * (0.52 + 0.48 * (1.0 - rH * 0.35));
  vec3 frondAlb = mix(sp.leafTint,vec3(.35,.43,.12),resolved*.42*h.x) * (0.38 + 0.76 * plumeMacro + 0.44 * leafSprig + 0.26 * leafMicro);
  frondAlb = mix(frondAlb * vec3(0.54, 0.76, 0.92), frondAlb * vec3(1.46, 1.32, 0.64), sat(sunTrans * 0.78 + 0.22 * q.y));

  vec3 amb = skyAmb * (0.46 + 0.54 * leafN.y) * outerAO + bounceCol * (0.52 - 0.36 * leafN.y) * 0.85;
  shadedCol = frondAlb * (amb + sunTrans * sunCol * (0.12 + 0.88 * wrapDiff) * outerAO)
            + frondAlb * vec3(1.04, 1.34, 0.66) * sunCol * sss * sunTrans * 0.38;

  shadedCol*=mix(vec3(.56,.67,.76),vec3(1.56,1.49,1.13),sat(.46*bundle+.54*h.x));
  // Spectral front-to-back slice ramp for uDebug == 1 (cyan -> green -> gold -> orange -> magenta)
  float sf = float(sliceIdx) / max(float(numSlices - 1), 1.0);
  vec3 s0 = vec3(0.06, 0.88, 0.98);
  vec3 s1 = vec3(0.22, 0.92, 0.30);
  vec3 s2 = vec3(0.98, 0.82, 0.14);
  vec3 s3 = vec3(0.96, 0.20, 0.62);
  vec3 ramp = sf < 0.333 ? mix(s0, s1, sf * 3.0) : (sf < 0.666 ? mix(s1, s2, (sf - 0.333) * 3.0) : mix(s2, s3, (sf - 0.666) * 3.0));
  float edgeTick = band(0.75, 0.20, rawCov) * 0.32;
  debugCol = mix(ramp * (0.50 + 0.50 * sunTrans), vec3(1.0), edgeTick);
}

// --- Composite One Willow Instance: Intersect 3D Trunk + K Separated Local Depth Slices Sorted Front-to-Back ---
vec3 sedges(vec3 o,vec3 v,float stop,vec3 col,float phase,vec3 sun);
void compositeWillowInstance(vec3 o, vec3 v, WillowSpec sp, float tLimit, int numSlices,
                             vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                             int debugMode, bool fastRefl,
                             inout vec3 accumCol, inout float trans, inout float firstHitT, inout float sliceHitCount) {
  if (trans < 0.025) return;

  float tTrunk = tLimit;
  vec3 nTrunk = vec3(0.0, 1.0, 0.0);
  vec3 albTrunk = vec3(0.14);
  float aoTrunk = 1.0;
  bool hitTrunk = traceWillowTrunk3D(o, v, sp, tLimit, tTrunk, nTrunk, albTrunk, aoTrunk);

  vec3 trunkCol = vec3(0.0);
  if (hitTrunk) {
    vec3 hitP = o + v * tTrunk;
    float ndl = max(dot(nTrunk, sun), 0.0);
    float canopySh=mix(.33,.62,band(.05,.43,(hitP.y-sp.root.y)/sp.h))*(.61+.51*fbm(hitP.xy*1.6+hitP.z));
    vec3 amb = skyAmb * (0.48 + 0.52 * nTrunk.y) * aoTrunk + bounceCol * (0.52 - 0.38 * nTrunk.y) * 0.85;
    trunkCol = (.87+.13*band(-.08,.48,hitP.y-sp.root.y))*albTrunk * (.81+1.08*fbm(hitP.xy*vec2(17.,4.)+hitP.z))* (amb + canopySh * sunCol * (0.14 + 0.86 * ndl));
    float haze = 1.0 - exp(-pow(tTrunk / HAZE,1.64)-.58*band(15.,66.,tTrunk)*exp(-max(hitP.y,0.)*.44));
    vec3 fogC = mix(vec3(.243,.429,.62), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.55);
    if (uLightMode == 1) fogC = vec3(dot(fogC, vec3(0.2126, 0.7152, 0.0722)));
    trunkCol = mix(trunkCol, fogC, haze);
    if(debugMode==0 && !fastRefl && hitP.y<1.72 && tTrunk<46.)trunkCol=sedges(o,v,tTrunk,trunkCol,tauPhase,sun);

    if (debugMode == 1) {
      trunkCol = vec3(0.96, 0.96, 0.94) * (0.42 + 0.58 * ndl) * (0.60 + 0.40 * aoTrunk);
    } else if (debugMode == 2) {
      trunkCol = vec3(0.95, 0.90, 0.82) * (0.45 + 0.55 * ndl);
    }
  }

  vec3 toCam = cameraOrigin - sp.crownC;
  vec3 sliceN = length(toCam.xz) > 0.15 ? normalize(vec3(toCam.x, 0.0, toCam.z)) : normalize(toCam+vec3(0.,0.,.0001));
  float denom = dot(v, sliceN);
  bool trunkDone = false;

  if (abs(denom) > 0.08) {
    for (int k = 0; k < 14; k++) {
      if (k >= numSlices || trans < 0.025) break;
      float frac = (float(k) + 0.5) / float(numSlices);
      float zOff = mix(0.88, -0.88, frac) * sp.crownR.x;
      vec3 planeP = sp.crownC + sliceN * zOff;
      float tSlice = dot(planeP - o, sliceN) / denom;

      // Explicit front-to-back depth interleaving against solid 3D trunk
      if (hitTrunk && !trunkDone && tTrunk < tSlice) {
        accumCol += trans * trunkCol;
        firstHitT = min(firstHitT, tTrunk);
        trans = 0.0;
        trunkDone = true;
        break;
      }

      if (tSlice <= 0.05 || tSlice >= tLimit) continue;

      vec3 hitS = o + v * tSlice;
      float sAlpha;
      vec3 sCol, sDbg;
      evalWillowSlice(hitS, k, numSlices, sp, sliceN, sun, v, sunCol, skyAmb, bounceCol, tauPhase, sAlpha, sCol, sDbg);
      if (sAlpha > 0.02) {
        vec3 useCol = sCol;
        if (debugMode == 0) {
          float haze = 1.0 - exp(-pow(tSlice / HAZE,1.64)-.58*band(15.,66.,tSlice)*exp(-max(hitS.y,0.)*.44));
          vec3 fogC = mix(vec3(.243,.429,.62), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.55);
          if (uLightMode == 1) fogC = vec3(dot(fogC, vec3(0.2126, 0.7152, 0.0722)));
          useCol = mix(sCol, fogC, haze);
        } else if (debugMode == 1) {
          useCol = sDbg;
        } else if (debugMode == 2) {
          float heat = sat((sliceHitCount + 0.5) / max(float(numSlices) * 0.75, 1.0));
          useCol = heat < 0.5 ? mix(vec3(0.14, 0.42, 0.94), vec3(0.96, 0.76, 0.14), heat * 2.0)
                              : mix(vec3(0.96, 0.76, 0.14), vec3(0.92, 0.16, 0.34), (heat - 0.5) * 2.0);
        }
        accumCol += trans * sAlpha * useCol;
        trans *= (1.0 - sAlpha);
        firstHitT = min(firstHitT, tSlice);
        sliceHitCount += (sAlpha > 0.04 ? 1.0 : 0.0);
      }
    }
  }

  if (hitTrunk && !trunkDone && trans > 0.02) {
    accumCol += trans * trunkCol;
    firstHitT = min(firstHitT, tTrunk);
    trans = 0.0;
  }
}

// --- Front-to-Back Sorted Willow Carr Ray Traversal ---
void insertSortedCandidate(vec2 cid, float tNear, inout vec2 ids[5], inout float dists[5], inout int count) {
  for (int i = 0; i < 5; i++) {
    if (i < count && abs(ids[i].x - cid.x) < 0.2 && abs(ids[i].y - cid.y) < 0.2) return;
  }
  if (count < 5) {
    ids[count] = cid;
    dists[count] = tNear;
    count++;
  } else if (tNear < dists[4]) {
    ids[4] = cid;
    dists[4] = tNear;
  } else {
    return;
  }
  for (int i = 4; i > 0; i--) {
    if (i < count && dists[i] < dists[i - 1]) {
      float td = dists[i - 1]; dists[i - 1] = dists[i]; dists[i] = td;
      vec2 ti = ids[i - 1]; ids[i - 1] = ids[i]; ids[i] = ti;
    }
  }
}

void checkWillowCandidate(vec3 o, vec3 v, vec2 cid, float limit, inout vec2 ids[5], inout float dists[5], inout int count) {
  WillowSpec sp;
  if (!getWillow(cid, sp)) return;

  vec2 rel = sp.crownC.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float bR = sp.crownR.x * 1.40 + 1.1;
  vec2 perp = rel - proj * v.xz;
  float ds = bR * bR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  float tStart = max(0.05, proj - halfR);
  float tEnd = min(limit, proj + halfR);
  if (tStart > tEnd || tStart > 160.0) return;

  float y0 = o.y + v.y * tStart;
  float y1 = o.y + v.y * tEnd;
  if (min(y0, y1) > sp.crownC.y + sp.crownR.y * 1.25 || max(y0, y1) < sp.root.y - 0.5) return;

  insertSortedCandidate(cid, tStart, ids, dists, count);
}

void traceWillows(vec3 o, vec3 v, float limit, int numSlices,
                  vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                  int debugMode, bool fastRefl,
                  out vec3 accumCol, out float trans, out float firstHitT, out float sliceHitCount) {
  accumCol = vec3(0.0);
  trans = 1.0;
  firstHitT = limit;
  sliceHitCount = 0.0;

  vec2 ids[5];
  float dists[5];
  int count = 0;
  for (int i = 0; i < 5; i++) { ids[i] = vec2(0.0); dists[i] = 1e9; }

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 nextT = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 deltaT = CELL / abs(dir);

  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      checkWillowCandidate(o, v, id + vec2(float(k), float(j)), limit, ids, dists, count);

  int maxSteps = fastRefl ? 20 : 44;
  for (int stepIdx = 0; stepIdx < 44; stepIdx++) {
    if (stepIdx >= maxSteps) break;
    float entry = min(nextT.x, nextT.y);
    if (entry >= min(limit, 160.0)) break;
    if (count == 5 && entry > dists[4] + 10.0) break;
    if (nextT.x < nextT.y) {
      id.x += sg.x;
      nextT.x += deltaT.x;
      for (int k = -1; k <= 1; k++)
        checkWillowCandidate(o, v, id + vec2(sg.x, float(k)), limit, ids, dists, count);
    } else {
      id.y += sg.y;
      nextT.y += deltaT.y;
      for (int k = -1; k <= 1; k++)
        checkWillowCandidate(o, v, id + vec2(float(k), sg.y), limit, ids, dists, count);
    }
  }

  for (int i = 0; i < 5; i++) {
    if (i >= count || trans < 0.025) break;
    WillowSpec sp;
    if (getWillow(ids[i], sp)) {
      compositeWillowInstance(o, v, sp, limit, numSlices, sun, sunCol, skyAmb, bounceCol, tauPhase,
                              debugMode, fastRefl, accumCol, trans, firstHitT, sliceHitCount);
    }
  }
}

float willowGroundShadow(vec3 p, vec3 sun) {
  vec2 id = floor(p.xz / CELL);
  float sh = 1.0;
  for (int j = -2; j <= 2; j++) {
    for (int k = -2; k <= 2; k++) {
      WillowSpec sp;
      if (!getWillow(id + vec2(float(k), float(j)), sp)) continue;
      sh*=mix(.03,1.,band(.41,2.22,length(p.xz-sp.root.xz)));
      vec3 qO = (p - sp.crownC) / sp.crownR;
      vec3 qV = sun / sp.crownR;
      float qa = dot(qV, qV);
      float qb = dot(qO, qV);
      float qd = qb * qb - qa * (dot(qO, qO) - 1.0);
      if (qd > 0.0 && (-qb + sqrt(qd)) > 0.0) {
        float reach=max(abs(p.x-sp.root.x),abs(p.z-sp.root.z));
        float depthFrac = band(15.85,9.5,reach)*band(0.,.77,sqrt(qd/qa));
        depthFrac*=.81+.19*vnoise((p.xz+sun.xz*(-qb/qa))*.83);
        sh = min(sh, mix(1.0, 0.08, depthFrac * .97));
      }
    }
  }
  return sh;
}

// Stephen Hill ACES fitted curve (MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}


// Flood margin. Traverse rooted strips across the channel.
vec3 sedges(vec3 o, vec3 v, float stop, vec3 col, float phase, vec3 sun){
  vec2 d=v.xz;
  float start=o.z;
  if(abs(d.y)<.01 || o.y+stop*v.y>2.4) return col;
  float nearT=max(.1,stop-8.);
  float layer=floor((start+nearT*d.y)/.17)+.5;
  float tr=1.;
  vec3 acc=vec3(0.);
  for(int i=0;i<52;i++){
    float line=layer+float(i)*sign(d.y);
    float z=(line+.86*(hash12(vec2(line,9.))-.5))*.17;
    float t=(z-start)/d.y;
    if(t>stop||tr<.025)break;
    if(t<.05)continue;
    vec3 p=o+t*v;
    if(p.y>1.9||p.y<.04)continue;
    float x=p.x;
    for(int k=-1;k<=1;k++){
    float id=floor(x/.31+hash12(vec2(line,5.)))+float(k);
    vec2 key=vec2(id,line);
    vec2 rnd=hash22(key);
    float rootX=(id+.5-hash12(vec2(line,5.))+.8*(rnd.x-.5))*.31;
    vec2 root=vec2(rootX,z);

    if(abs(x-rootX)>.36)continue;
    float patchiness=fbm(root*.68);
    if(patchiness+.24*(rnd.x-.5)<.35)continue;
    float y=substrate(root);
    float vigor=band(.35,.62,patchiness+.24*(rnd.x-.5))*band(.025,.18,y)*band(1.55,.5,y);
    float lay=vnoise(root*.94+6.3);
    float H=(.11+.61*rnd.y)*vigor*(.67+.59*lay);
    float tilt=(lay-.5)*.56+.21*(rnd.x-.5);
    float spent=band(.48,.74,vnoise(root*1.7+8.));
    float span=.54+.42*hash12(key+61.);
    float g=(p.y-y)/max(.001,H);
    if(g<-.1||g>1.||H<.036)continue;
    float a=0., hue=0.;
    for(int j=0;j<23;j++){
      vec2 h=hash22(key+vec2(7.83,1.58)*float(j));
      float old=spent*band(.27,.89,h.x);
      float f=g/max(.094,.17+.76*h.y+.07*h.x-old*.22);
      if(f>1.)continue;
      f=max(f,0.);
      float bend=(h.x-.5)*(.125+.13*f+.32*f*f)*span;
      float xx=x-rootX-bend-H*f*tilt-.023*f*sin(h.y*19.+f*4.)
              -f*f*(.039*sin(phase+root.x+.42*root.y)+.074*old);
      xx-=.08*(hash12(key+h)-.5);
      float w=(.002+.006*hash12(h))*(1.-f*f)*(1.+.36*old);
      float px=.56*t/uResolution.y;
      float coverage=band(w+px,w-px,abs(xx))*min(1.,w/px);
      hue=mix(hue,h.x+old,coverage);
      a=max(a,coverage*band(.055,.185,H));
    }
    vec3 blade=mix(vec3(.019,.086,.068),vec3(.46,.49,.116),sat(.03+.31*hue+.25*rnd.y+.27*hash12(key+13.)));
    blade=mix(blade,vec3(.47,.266,.078),spent*.58);
    blade*= (.19+1.91*sat(g))*(.28+.88*vigor)*(.35+.89*rnd.x)*(.59+.62*lay);
    a*=band(44.,31.,t);
    acc+=tr*a*mix(blade,vec3(.54,.52,.47),band(13.,49.,t));
    tr*=1.-a;
    }
  }
  return acc+tr*col;
}

void main() {
  float phase = fract(uTime / 3.0);
  float tauPhase = TAU * phase;

  vec3 eye = EYE, look = LOOK;
  bool useClose = (uView == 1) || (uView == 0 && uCamMode == 1);
  if (useClose) {
    eye = CLOSE_EYE;
    look = CLOSE_LOOK;
  } else if (uView == 2) {
    eye = REV_EYE;
    look = REV_LOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;
  cameraOrigin=eye;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = useClose ? 0.42 : 0.52;
  vec3 v = normalize(fwd + fovScale * (uv.x * right + uv.y * up));
  float pxScale = fovScale / max(uResolution.y, 1.0);

  vec3 sun = normalize(SUN_HERO);
  if (uLight == 1) sun = normalize(vec3(-0.30, 0.88, 0.36));
  if (uLight == 2 || uLightMode == 2) sun = normalize(vec3(-0.92, 0.15, 0.35));
  if (uLightMode == 3) sun = normalize(vec3(0.14, 0.20, 0.97));
  if (uLightMode == 1) sun = normalize(vec3(-0.60, 0.54, 0.59));

  vec3 sunCol = vec3(3.14, 2.12, 1.24);
  vec3 skyAmb = vec3(0.23, 0.395, 0.67);
  vec3 bounceCol = vec3(0.18, 0.175, 0.135);
  if (uLight == 1) {
    sunCol = vec3(1.68, 1.65, 1.56);
    skyAmb = vec3(0.30, 0.43, 0.58);
  }
  if (uLightMode == 2) {
    sunCol = vec3(2.38, 1.54, 0.84);
    skyAmb = vec3(0.24, 0.34, 0.50);
  } else if (uLightMode == 3) {
    sunCol = vec3(2.26, 1.58, 0.88);
    skyAmb = vec3(0.26, 0.36, 0.52);
  } else if (uLightMode == 1) {
    sunCol = vec3(1.56);
    skyAmb = vec3(0.40);
    bounceCol = vec3(0.24);
  }

  bool splitOpen = (uOpen > 0.5 && uDebug == 0);
  int numSlices = (uReference != 0 || (splitOpen && gl_FragCoord.x > uResolution.x * 0.5)) ? 14 : 7;

  // 1. Ray-Terrain & Oxbow Water Intersection
  float t = 0.0, lo = 0.0;
  bool hitTerrain = false;
  bool refMode = (uReference != 0);
  float ceiling = 65.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = refMode ? 480 : 300;
  for (int i = 0; i < 480; i++) {
    if (i >= maxTerrainSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.5 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hitTerrain = true;
      break;
    }
    lo = t;
    float stepMin = (refMode ? 0.5 : 1.0) * max(0.014, t * (i < 140 ? 0.003 : 0.010));
    float stepEst = gap / (0.18 + max(0.0, -v.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(v.xz));
    t += max(stepMin, min(stepEst, FAR * 0.022));
  }
  if (hitTerrain) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + t);
      vec3 p = eye + m * v;
      if (p.y > height(p.xz)) lo = m; else t = m;
    }
  }

  vec3 bgColor = skyColor(v, sun, tauPhase, uLightMode);
  vec3 terrainP = eye + t * v;
  // Beyond the traced floodplain, successive wooded shoulders in extinction.
  if(!hitTerrain && uDebug==0 && v.y<.24){
    for(int i=0;i<2;i++){
      float f=float(i);
      vec2 land=eye.xz+(980.-f*305.)*v.xz;
      float crest=.089-.027*f+.122*fbm(land*.005+f*71.)+.005*vnoise(land*.43);
      float shade=band(crest+.0015,crest-.0015,v.y);
      bgColor=mix(bgColor,vec3(.29,.33,.39)+vec3(.94,.46,.17)*pow(max(dot(v,sun),0.),23.),shade*(.28+.17*f));
    }
  }

  if (hitTerrain) {
    vec2 q = terrainP.xz;
    float sub = substrate(q);
    bool isWater = (sub < 0.005);
    float footprint = max(0.002, t * pxScale);

    if (isWater) {
      vec2 wq1 = q * 2.2 + vec2(0.24 * sin(tauPhase), 0.17 * cos(tauPhase));
      vec2 wq2 = ROT2 * q * 5.0 - vec2(0.18 * cos(tauPhase), 0.23 * sin(tauPhase));
      float rFade = 1.0 - band(0.03, 0.34, footprint);
      float nx = (vnoise(wq1 + vec2(0.12, 0.0)) - vnoise(wq1 - vec2(0.12, 0.0))) * 0.048
               + (vnoise(wq2 + vec2(0.12, 0.0)) - vnoise(wq2 - vec2(0.12, 0.0))) * 0.024 * rFade;
      float nz = (vnoise(wq1 + vec2(0.0, 0.12)) - vnoise(wq1 - vec2(0.0, 0.12))) * 0.048
               + (vnoise(wq2 + vec2(0.0, 0.12)) - vnoise(wq2 - vec2(0.0, 0.12))) * 0.024 * rFade;

      // Wind ripples with integer harmonics for seamless advection.
      float fetch=band(.02,.68,-sub);
      float envelope=.34+.59*vnoise(q*.77);
      vec2 slope=vec2(0);
      for(int j=0;j<5;j++){
        float n=float(j);
        vec2 dir=normalize(vec2(.68*sin(4.34*n+1.),1.));
        float freq=6.7+n*7.4;
        float attenuation=band(3.4,.6,freq*footprint*2./max(.04,-v.y));
        slope+=dir*(.012-.0017*n)*attenuation*cos(dot(q,dir)*freq+tauPhase*(4.+floor(.5+n*1.35))+3.*vnoise(q*.87+n));
      }
      vec3 wN=normalize(vec3(nx*.48,1.,nz*.47)+vec3(slope.x,0,slope.y)*envelope*fetch);

      vec3 reflV = reflect(v, wN);
      reflV.y = max(reflV.y, 0.02);

      vec3 reflSky = skyColor(reflV, sun, tauPhase, uLightMode);
      vec3 rCol; float rT, rHit, rCnt;
      traceWillows(terrainP + vec3(0.0, 0.08, 0.0), reflV, 95.0, 7, sun, sunCol, skyAmb, bounceCol, tauPhase,
                   0, true, rCol, rT, rHit, rCnt);
      vec3 bankImage=mix(vec3(.24,.265,.22),reflSky,band(.025,.095,reflV.y));
      vec3 envCol = rCol + rT * bankImage;
      float smear=band(.045,.245,footprint/max(.02,-v.y));
      envCol=mix(envCol,mix(vec3(.114,.135,.121),bankImage,.54),.41*smear);
      // At shallow angles a cutbank screens the feet of reflected trees.
      float grazing=band(.165,.026,reflV.y);
      envCol=mix(envCol,vec3(.23,.255,.237),grazing*.74);

      // Refracted underwater ray projection to actual submerged silty sand bar & pebble bed
      vec3 refrV = refract(v, wN, 0.75);
      float downRate = max(-refrV.y, 0.20);
      float d0 = max(0.0, -sub);
      vec3 bedP1 = terrainP + refrV * (d0 / downRate);
      float d1 = max(0.0, -substrate(bedP1.xz));
      vec3 bedP = terrainP + refrV * (0.5 * (d0 + d1) / downRate);
      float bedDepth = max(0.0, -substrate(bedP.xz));
      float optLen = bedDepth / downRate;

      // Shade submerged sand fingers, rippled silt shoals & pebbles with exact C0 lighting continuity across sub == 0
      float bFineFade = 1.0 - band(0.025, 0.30, footprint);
      vec3 bedAlb = riverSedimentBed(bedP.xz, -bedDepth, bFineFade);
      float bedSh = willowGroundShadow(vec3(bedP.x, -bedDepth, bedP.z), sun);
      float bedNdl = max(sun.y, 0.0);
      float caust = (0.5 + 0.5 * sin(bedP.x * 7.5 + bedP.z * 5.2 + 2.5 * vnoise(wq1 * 1.4))) * exp(-bedDepth * 2.8) * band(0.01, 0.14, bedDepth) * bedSh;
      vec3 bedLit = bedAlb * (skyAmb + sunCol * (bedNdl + 0.18 * caust) * bedSh);

      // Beer-Lambert wavelength absorption + warm sunlit suspended river sediment in-scattering (zero mirror-black water)
      vec3 waterTrans = exp(-optLen * vec3(1.85, 1.18, 0.92));
      float wSh = willowGroundShadow(terrainP, sun);
      vec3 sedimentScatter = vec3(.009,.049,.064) * (skyAmb * 0.90 + sunCol * 0.56 * wSh);
      vec3 waterBody = bedLit * waterTrans + sedimentScatter * (1.0 - waterTrans);

      // C0 continuous Fresnel meniscus: matches wet-sand glaze right at bedDepth==0, rises cleanly into reflections offshore
      float depthRamp = band(0.0, 0.20, bedDepth);
      float baseFres = 0.052 + 0.89 * pow(1.0 - sat(abs(dot(v, wN))), 4.2);
      float fres = baseFres * mix(0.28, 0.92, depthRamp);
      vec3 sunGlint = sunCol * pow(max(dot(reflV, sun), 0.0), 1560.0) * 0.51 * wSh * depthRamp;
      bgColor = mix(waterBody, envCol, fres) + sunGlint;
    } else {
      float e = max(0.015, footprint * 0.85);
      vec2 dx = vec2(e, 0.0);
      float hx = height(q + dx) - height(q - dx);
      float hz = height(q + dx.yx) - height(q - dx.yx);
      vec3 terrainN = normalize(vec3(-hx, 2.0 * e, -hz));

      float rough, wetness;
      vec3 albedo = terrainMaterial(terrainP, terrainN, footprint, tauPhase, rough, wetness);
      albedo*=mix(1.,.35,band(.34,.58,fbm(q*.68))*band(.025,.18,sub)*band(1.55,.5,sub));

      // Multi-scale river-sand ripple, pebble & sedge-tuft normal detail
      float bFade = 1.0 - band(0.035, 0.34, footprint);
      vec2 bp1 = q * 4.4;
      vec2 bp2 = q * 16.0;
      vec3 bump1 = vec3(fbm(bp1 + vec2(0.12, 0.0)) - fbm(bp1 - vec2(0.12, 0.0)), 0.0,
                        fbm(bp1 + vec2(0.0, 0.12)) - fbm(bp1 - vec2(0.0, 0.12)));
      vec3 bump2 = vec3(vnoise(bp2 + vec2(0.25, 0.0)) - vnoise(bp2 - vec2(0.25, 0.0)), 0.0,
                        vnoise(bp2 + vec2(0.0, 0.25)) - vnoise(bp2 - vec2(0.0, 0.25)));
      terrainN = normalize(terrainN + bFade * (0.24 * bump1 + 0.14 * bump2));

      float vis = 1.0;
      float rT = 0.18;
      for (int i = 0; i < 28; i++) {
        vec3 a = terrainP + sun * rT;
        float g = a.y - height(a.xz);
        vis = min(vis, sat(0.5 + g / (0.04 + rT * 0.065)));
        if (vis < 0.01) break;
        rT += clamp(g * 0.55, rT * 0.15 + 0.09, rT * 0.32 + 0.50);
      }
      vis *= willowGroundShadow(terrainP, sun);

      float ndl = max(dot(terrainN, sun), 0.0);
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(terrainN, halfV), 0.0), mix(18.0, 64.0, wetness)) * (1.0 - rough) * 0.45 * vis;
      vec3 illum = skyAmb * (0.48 + 0.52 * terrainN.y) +
                   bounceCol * (0.52 - 0.48 * terrainN.y) +
                   sunCol * (ndl * vis + spec);
      bgColor = albedo * illum;
      vec2 basal=q-OLD_WILLOW;
      bgColor*=mix(.32,1.,band(.28,1.72,length(basal)));
      // Wet shoreline sky-glaze sheen matched cleanly to shallow-water meniscus Fresnel
      if (wetness > 0.05) {
        vec3 wetEnv = skyColor(reflect(v, terrainN), sun, tauPhase, uLightMode);
        float wFres = 0.072 + 0.88 * pow(1.0 - sat(abs(dot(v, terrainN))), 4.2);
        bgColor = mix(bgColor, wetEnv, wetness * wFres * 0.28);
      }
    }

    // Both branches converge on one lit exposed-silt sample as film thickness
    // goes to zero. The transition follows bed elevation in metres on either
    // side of the moving camera, and retains spatial detail in the sediment.
    float filmWidth = mix(0.08, 0.175, vnoise(q * 0.57));
    float contactWeight = 1.0 - band(0.0, isWater ? filmWidth : filmWidth * 0.64, abs(sub));
    if (contactWeight > 0.0) {
      float eBed = max(0.016, footprint);
      vec2 tap = vec2(eBed, 0.0);
      vec3 siltNormal = normalize(vec3(substrate(q - tap) - substrate(q + tap), 2.0 * eBed,
                                       substrate(q - tap.yx) - substrate(q + tap.yx)));
      float shade = willowGroundShadow(vec3(q.x, sub, q.y), sun);
      float detail = 1.0 - band(0.025, 0.30, footprint);
      vec3 silt = riverSedimentBed(q, sub, detail);
      float mat=band(.26,.67,vnoise(q*1.85))*band(.21,.03,abs(sub))*detail;
      float small=vnoise(q*vec2(21.,32.));
      silt*=1.+mat*(.95*(small-.5)+.6*(vnoise(q*65.)-.5));
      siltNormal=normalize(siltNormal+mat*vec3(small-.5,0.,vnoise(q*33.)-.5)*.62);
      vec3 siltLight = skyAmb * (0.48 + 0.52 * siltNormal.y)
                     + bounceCol * (0.52 - 0.48 * siltNormal.y)
                     + sunCol * max(0.0, dot(siltNormal, sun)) * shade;
      bgColor = mix(bgColor, silt * siltLight, contactWeight);
    }

    // Low moisture layer along the channel.
    float haze = 1.0 - exp(-pow(t / (HAZE * 1.15),1.42));
    float riverMist = (1.0 - exp(-t / 85.0)) * exp(-max(0.0, terrainP.y) * 0.44) * 0.45;
    vec3 fogCol = mix(vec3(.243,.429,.62), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.56);
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    bgColor = mix(bgColor, fogCol, sat(haze + riverMist));

    if (uDebug == 1) {
      float rel = isWater ? 0.16 : (0.22 + 0.18 * sat(sub * 0.4));
      bgColor = isWater ? vec3(0.12, 0.16, 0.22) : vec3(rel, rel * 1.01, rel * 0.98);
    } else if (uDebug == 2) {
      vec3 landC;
      if (isWater) {
        float bath = exp(-abs(fract(-sub * 2.0) - 0.5) * 24.0);
        landC = mix(vec3(0.10, 0.22, 0.48), vec3(0.28, 0.65, 0.88), bath * 0.65 + (1.0 - sat(-sub)));
      } else {
        landC = sub < 0.35 ? vec3(0.24, 0.72, 0.76) : (sub < 1.8 ? vec3(0.76, 0.64, 0.36) : vec3(0.42, 0.56, 0.34));
        float contour = exp(-abs(fract(sub * 1.25) - 0.5) * 28.0);
        landC = mix(landC, vec3(0.96, 0.94, 0.86), contour * 0.45);
      }
      vec2 cellF = abs(fract(q / CELL) - 0.5);
      float gridL = band(0.475, 0.495, max(cellF.x, cellF.y));
      landC = mix(landC, vec3(0.18, 0.90, 0.95), gridL * 0.40);
      vec2 cid = floor(q / CELL);
      WillowSpec spD;
      if (getWillow(cid, spD)) {
        float rd = length(q - spD.root.xz);
        float ring = exp(-abs(rd - 0.65) * 14.0);
        landC = mix(landC, vec3(1.0, 0.88, 0.14), ring * 0.92);
      }
      bgColor = landC;
    }
  } else if (uDebug == 1) {
    bgColor = vec3(0.14, 0.16, 0.20);
  } else if (uDebug == 2) {
    bgColor = vec3(0.18, 0.22, 0.30);
  }

  // 2. Ray-Willow Multi-Layer Depth Impostor Traversal (front-to-back sorted slices + 3D trunks)
  vec3 wAccum;
  float wTrans, wFirstT, wSlices;
  traceWillows(eye, v, hitTerrain ? t : FAR, numSlices, sun, sunCol, skyAmb, bounceCol, tauPhase,
               uDebug, false, wAccum, wTrans, wFirstT, wSlices);


  if(uDebug==0 && hitTerrain && t<46. && wTrans>.001)
    bgColor=sedges(eye,v,t,bgColor,tauPhase,sun);
  vec3 color = wAccum + wTrans * bgColor;

  if (splitOpen && abs(gl_FragCoord.x - uResolution.x * 0.5) < 1.5) {
    color = vec3(1.0, 0.95, 0.85);
  }

  if (uDebug == 0) {
    color = aces(color * 1.06);
  }
  color = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));
  if (uLightMode == 1) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
