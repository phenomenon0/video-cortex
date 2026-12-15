#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-42-snag-cross-card-burn
// Study 42: Post-Fire Snag Woodland on Ash Terraces — World-Anchored Crossed Alpha-Tested Silhouette Planes
// Hash functions adapted from David Hoskins, Hash without Sine (MIT): https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT): https://github.com/TheRealMJP/BakingLab
// Procedural shader-time analog of alpha-tested cross-card foliage/snag proxies; no baked textures or hardware instancing.
precision highp float;
precision highp int;

// World coordinates in metres; +Y up.
// Uniforms:
//   uResolution : viewport pixels (standalone hero renders when only uResolution is set)
//   uTime       : seconds; seamless 3.0s loop (twig tremor, drifting ash wisps, veil clouds; hero at t=1.2)
//   uOpen       : >0.5 splits screen left=world-anchored cross-cards / right=3D charred stem reference
//   uView       : 0=hero ash terrace draw, 1=close-up charred stem/roots & cross-card detail, 2=reverse look-back
//   uCamMode    : 1=close-up when uView==0
//   uLight      : 0=low amber late-day mountain sun, 1=high daylight, 2=low grazing side light
//   uLightMode  : 0=default, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug      : 0=beauty,
//                 1=cross-card mechanism (Plane 0=red, Plane 1=green, Plane 2=blue, 3D near stem/logs=gold, card bounds & grazing fade),
//                 2=placement & landform (ash/riser/char strata contours, DDA grid, root markers, 3D-vs-crosscard LOD ring)
//   uSlide      : lateral camera translation in metres
//   uReference  : !=0 upgrades mid-field snags to 3D analytical stems & finer terrain traversal
//   uEye,uTarget: custom world-space camera when length(uEye - uTarget) > 0.001
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode, uReference;
uniform float uSlide;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 660.0;
const float SLOPE = 2.6;
const float HAZE = 320.0;
const float CELL = 5.6;
const float STEM_REF_DIST = 20.5;

const vec3 EYE = vec3(.46, 2.06, -5.7);
const vec3 LOOK = vec3(-.36, 5.22, 28.0);
const vec3 CLOSE_EYE = vec3(-2.95, 1.64, 6.22);
const vec3 CLOSE_LOOK = vec3(-3.96, .45, 9.6);
const vec3 REV_EYE = vec3(6.2, 4.2, 49.0);
const vec3 REV_LOOK = vec3(-1.5, 2.6, 10.0);

const vec3 SUN_HERO = vec3(0.008, 0.306, 0.95);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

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

float terraceStep(float h, float stepH, float sharpness) {
  float k = h / stepH;
  float f = floor(k);
  float r = k - f;
  float s = smoothstep(0.5 - sharpness, 0.5 + sharpness, r);
  return (f + s) * stepH;
}

float gullyCenterX(float z) {
  return 2.5 + 7.2 * sin(z * 0.038 + 0.3) + 3.2 * sin(z * 0.085 - 1.0);
}

// Eroded clasts in a shear along the drainage, compact support within a cell
float clast(vec2 q){
  vec2 id=floor(q);
  vec2 r=hash22(id+3.7);
  vec2 d=fract(q)-.5-.32*(r-.5);
  d.y+=d.x*(r.x-.5)*.55;
  float edge=max(abs(d.x),max(abs(d.y)*1.18,abs(d.y*.83+d.x*.74)));
  return max(0.,min(.35-edge,.125+dot(d,r-.45)*.33))*(.3+r.y);
}
float rubble(vec2 q){
  float m=band(.37,.71,fbm(q*.72+12.));
  vec2 p=ROT2*q;
  return m*(clast(p*1.05)*1.13+clast(q*2.5)*.55+clast(p*5.)*.18);
}
float height(vec2 p) {
  float gx = p.x - gullyCenterX(p.y);
  float draw = 2.4 * (1.0 - exp(-sq(gx) * 0.0085));
  float hillSlope = 0.068 * clamp(p.y, -20.0, 115.0) + 0.032 * abs(gx)
                    + 3.2 * fbm(p * 0.024 + vec2(2.1, 5.4));
  float rawH = draw + hillSlope;
  float benchStrength = 0.62 * band(2.5, 16.0, abs(gx)) + 0.28;
  float tiered = mix(rawH, terraceStep(rawH, 1.45, 0.24), benchStrength);

  // Post-fire stormwater erosion rills cutting down across ash terraces
  float rillField = ridge2(vec2(gx * 0.24 + 0.8 * fbm(p * 0.09), p.y * 0.055));
  float rills = -0.36 * sq(sat(rillField - 0.50) / 0.50) * band(0.0, 18.0, abs(gx) + 6.0);

  // Dry crusty ash micro-relief, pumice rubble & charred root mounds around foreground snags
  float hummock = 0.24 * fbm(p * 0.30) + 0.046 * ridge2(p * 1.35) + 0.012 * ridge2(p * 4.2);
  vec2 dL = p - vec2(-4.4, 9.6), dR = p - vec2(5.4, 13.8);
  float rootMound = 0.28 * exp(-dot(dL, dL) * 0.65) + 0.22 * exp(-dot(dR, dR) * 0.72);

  // Sweeping distant burned volcanic Cascade ridges on horizon
  float farZone = band(105.0, 245.0, p.y) + band(65.0, 175.0, abs(gx)) * 0.65;
  float mountains = 0.0;
  if (farZone > 0.001) {
    float ridgeH = 22.*exp(-sq((p.y-148.)/22.)-sq((p.x-68.)/58.))*(.46+.62*ridge2(p*.038))+ 58.0 * sq(fbm(p * 0.0058 + vec2(4.1, 1.8)))
                 + 24.0 * ridge2(p * vec2(0.011, 0.0082) + 2.5);
    float shoulder=exp(-sq((p.x+151.)/65.)-sq((p.y-216.)/51.));
    mountains = sat(farZone) * (12.0 + ridgeH+shoulder*(26.+20.*ridge2(p*.021)+9.*ridge2(p*.072)));
  }
  float bed=exp(-sq((gx+.65*fbm(p*.65))*1.21));
  float scatter=0.;
  if(dot(p,p)<1225.)scatter=rubble(p)*(1.-band(18.,35.,length(p)));
  if(dot(p,p)<330.){
    float mantle=band(.35,.64,fbm(p*1.4+3.3))*(1.-band(11.,18.,length(p)));
    scatter+=mantle*(clast(p*9.1)*.173+clast(ROT2*p*16.)*.084);
  }
  return scatter-.29*bed + tiered + rills + hummock + rootMound + mountains;
}

// Dry volcanic wood-ash crust, charred duff cinder, scorched mineral risers & crisp rill pioneer shoots
vec3 terrainMaterial(vec3 p, vec3 N, float footprint, float tauPhase, out float rough, out float ashMaskOut) {
  vec2 q = p.xz;
  float fMacro = fbm(q * 0.14 + 3.7);
  float fMid = fbm(q * 0.68 - 2.1);
  float fFine = fbm(q * 4.2 + vec2(p.y * 0.8, 0.0));
  float fineFade = 1.0 - band(0.025, 0.28, footprint);
  float cinderGrit = fbm(q * 16.0 - 1.9);
  float crackLine = ridge2(q * 3.8 + 0.45 * fbm(q * 1.4));
  float gx = q.x - gullyCenterX(q.y);

  // Deep matte soot-charcoal & burned volcanic pumice duff
  vec3 charcoal = mix(vec3(0.048, 0.045, 0.043), vec3(0.115, 0.102, 0.092), 0.55 * fFine + 0.45 * cinderGrit);

  // Dry powdery warm-gray mineral wood-ash crust (distinctly dry/dusty, never glossy clay/snow!)
  float flatMask = band(0.75, 0.96, N.y);
  float treadPos = fract(p.y / 1.45);
  float hollowPool = band(0.42, 0.76, fMacro + 0.24 * (1.0 - band(0.0, 14.0, abs(gx))));
  float ashPool = sat((hollowPool * 0.85 + (1.0 - band(0.15, 0.55, abs(treadPos - 0.5))) * 0.32) * flatMask);
  ashPool *= band(0.32, 0.72, fMid + 0.30 * ashPool);

  vec3 paleAsh = mix(vec3(.21,.182,.15),vec3(.47,.412,.33),.5*fFine+.5*cinderGrit);
  // Subtle dry mud-ash desiccation micro-cracks & fine charcoal flake litter
  float desiccation = band(0.84, 0.96, crackLine) * fineFade;
  float charFlake = band(0.62, 0.84, vnoise(q * 24.0 + 1.4) * vnoise(q * 54.0 - 3.7)) * fineFade;
  paleAsh = mix(paleAsh, vec3(0.09, 0.082, 0.075), sat(desiccation * 0.48 + charFlake * 0.72));

  // Scorched oxidized terracotta-ochre volcanic mineral soil exposed along eroded terrace risers
  float steepRiser = 1.0 - band(0.58, 0.88, N.y);
  vec3 scorchOchre = mix(vec3(0.25, 0.135, 0.075), vec3(0.44, 0.25, 0.13), 0.60 * fFine + 0.40 * cinderGrit);

  vec3 col = mix(charcoal, paleAsh, ashPool * 0.86);
  col = mix(col, scorchOchre, steepRiser * (0.68 + 0.32 * fMid));

  float stone=band(.012,.07,rubble(q))*(1.-band(18.,35.,length(q)));
  col=mix(col,vec3(.126,.109,.10)*(.5+fFine),stone);
  col*=.61+.65*cinderGrit;
  ashMaskOut = ashPool;
  rough = mix(0.88, 0.98, ashPool);
  return col;
}

// Hazy post-fire montane sky with golden sunlit veil clouds (exact 3.0s loop)
vec3 skyColor(vec3 v, vec3 sun, float tauPhase, int lightMode) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = lightMode == 3 ? vec3(0.09, 0.14, 0.26) : vec3(0.029, 0.095, 0.19);
  vec3 horizon = lightMode == 3 ? vec3(0.92, 0.62, 0.36) : vec3(.89,.74,.59);
  if (lightMode == 2) {
    zenith = vec3(0.08, 0.13, 0.26);
    horizon = vec3(0.88, 0.60, 0.38);
  }
  vec3 c = mix(horizon, zenith, band(0.095,.52,y));
  c += vec3(1.57, .63, .22) * pow(s, 17.) * (1.0 - 0.50 * sat(y));

  vec2 q = v.xz / (y + 0.08);
  vec2 drift = vec2(0.009 * sin(tauPhase), 0.006 * cos(tauPhase));
  vec2 cq = ROT2 * q * vec2(1.6, 3.8) + vec2(22.0, 9.0) + drift;
  cq+=.47*(fbm(cq*1.28+3.)-.5);
  float cloud = 0.58 * fbm(cq * 0.65) + 0.24 * fbm(cq * 2.0 + 4.1);
  for(int i=0;i<2;i++){
    float age=fract(tauPhase/TAU+float(i)*.5);
    vec2 cloudUV=cq-vec2(.069,.017)*age;
    cloud+=sq(sin(PI*age))*(.13*fbm(cloudUV*6.2)+.05*fbm(cloudUV*16.));
  }
  float cLit = 0.58 * fbm((cq + sun.xz * 0.11) * 0.65) + 0.28 * fbm((cq + sun.xz * 0.11) * 2.0 + 4.1);
  float veil = band(0.46, 0.74, cloud) * band(0.015, 0.19, y);
  float lit = sat(0.48 + 1.7 * (cloud - cLit) + 0.38 * s * s);
  vec3 cDark = lightMode == 3 ? vec3(0.52, 0.40, 0.36) : vec3(0.16, 0.18, 0.24);
  vec3 cLight = lightMode == 3 ? vec3(1.22, 0.84, 0.48) : vec3(1.16, 0.98, 0.78);
  c = mix(c, mix(cDark, cLight, lit), veil * 0.94);

  // Ragged base of an elevated smoke bank lit through a saddle.
  vec2 bank=v.xz/(y+.045)*vec2(2.7,5.4);
  float bankD=0.;
  for(int j=0;j<2;j++){
    float age=fract(tauPhase/TAU+float(j)*.5);
    vec2 field=bank-vec2(.169,.019)*age;
    field+=1.45*fbm(field*.52);
    bankD+=sq(sin(PI*age))*(.68*fbm(field)+.32*fbm(field*3.8));
  }
  float thickness=band(.29,.62,y+.48*(bankD-.48)-.1*v.x);
  vec3 base=mix(vec3(.088,.142,.206),vec3(.49,.46,.43),band(.24,.79,bankD));
  base+=vec3(.75,.38,.15)*pow(s,16.)*(1.-thickness);
  c=mix(c,base,.93*thickness);
  c += vec3(0.48, 0.28, 0.12) * pow(s, 26.0) + vec3(1.85, 1.40, 0.90) * band(0.99992, 0.99997, s);
  if (lightMode == 1) {
    float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = vec3(g);
  }
  return c;
}

// --- Deterministic Post-Fire Snag Phenotype (4 distinct wildfire archetypes!) ---
struct SnagSpec {
  vec3 root;
  float h;         // standing height (m)
  float width;     // max skeletal branch half-width (m)
  float trunkR;    // basal stem radius (m)
  float yaw;       // world azimuth of Plane 0
  vec2 lean;       // world-space top lean offset (m)
  float severity;  // 0=total char skeleton, 0.5=silver-checked snag, 0.9+=rare fringe scorched wisps
  int kind;        // 0=tall spire, 1=forked double-leader, 2=snapped mid-torso, 3=low jagged stump
  float seed;
};

bool getSnag(vec2 id, out SnagSpec sp) {
  vec2 rand = hash22(id + vec2(11.7, 29.3));
  float seed = hash12(id + vec2(63.1, 19.7));
  float kindR = hash12(id + vec2(37.4, 83.9));
  vec2 root = (id + 0.09 + 0.82 * rand) * CELL;

  // Deterministic foreground hero snags framing the ash draw with diverse silhouettes
  bool isHeroLeft = (abs(id.x + 1.0) < 0.2 && abs(id.y - 1.0) < 0.2);
  bool isHeroRight = (abs(id.x - 1.0) < 0.2 && abs(id.y - 2.0) < 0.2);
  bool isHeroStump = (abs(id.x - 0.0) < 0.2 && abs(id.y - 2.0) < 0.2);
  bool isHeroMid = (abs(id.x - 0.0) < 0.2 && abs(id.y - 4.0) < 0.2);
  if (isHeroLeft) {
    root = vec2(-4.4, 9.6);
    seed = 0.86;
    rand = vec2(0.72, 0.75);
    kindR = 0.52; // Forked double-leader hero snag!
  } else if (isHeroRight) {
    root = vec2(5.4, 13.8);
    seed = 0.71;
    rand = vec2(0.73, 0.28);
    kindR = 0.15; // Tall leaning conifer spire
  } else if (isHeroStump) {
    root = vec2(2.0, 9.2);
    seed = 0.64;
    rand = vec2(0.22, 0.85);
    kindR = 0.92; // Dramatic low broken charred stump in right foreground!
  } else if (isHeroMid) {
    root = vec2(-1.4, 22.8);
    seed = 0.92;
    rand = vec2(0.26, 0.81);
    kindR = 0.48; // Forked mid-field cross-card snag!
  }

  if(root.y<10.&&root.x < -6.&&root.y>0.)return false;
  if (!isHeroLeft && !isHeroStump && !isHeroRight && root.y<36. && root.y>0. &&
      abs((root.x-EYE.x)/(root.y-EYE.z)+.22)<.34) return false;
  if (length(root - EYE.xz) < 5.6 || length(root - REV_EYE.xz) < 5.6 || length(root - CLOSE_EYE.xz) < 1.6)
    return false;
  if (root.y < -18.0 || root.y > 152.0 || abs(root.x) > 88.0)
    return false;

  float standN = fbm(root * 0.048 + vec2(3.1, 7.2));
  float gx = abs(root.x - gullyCenterX(root.y));
  float corridor = 0.36 + 0.64 * band(1.8, 10.5, gx);
  float prob = (0.34 + 0.50 * band(0.24, 0.70, standN)) * corridor;
  if (!isHeroLeft && !isHeroRight && !isHeroStump && !isHeroMid && hash12(id + vec2(91.3, 47.1)) > prob)
    return false;

  int kind = kindR < 0.38 ? 0 : (kindR < 0.62 ? 1 : (kindR < 0.82 ? 2 : 3));
  float damage=band(.31,.72,fbm(root*.083-3.8));
  if(!isHeroLeft&&!isHeroRight&&!isHeroStump&&damage>.61&&kindR<.33)kind=2;
  float baseY = height(root);
  float h;
  if (kind == 0) h = 8.2 + 7.4 * seed;
  else if (kind == 1) h = 7.4 + 6.2 * seed;
  else if (kind == 2) h = 3.8 + 3.4 * seed;
  else h = 1.4 + 1.8 * seed;
  h*=.86+.27*rand.x-.19*damage;
  if (isHeroLeft) h = 8.6;
  if (isHeroRight) h = 4.35;
  // Windfall patch on the exposed right spur.
  float scorch=band(3.,13.,root.x)*band(.28,.68,fbm(root*.056+38.));
  if(!isHeroLeft&&!isHeroRight&&!isHeroStump){
    h*=1.08-.53*scorch+.22*(standN-.5);
    if(root.x>4. && root.x<10. && root.y<34.)h*=.55+.31*rand.y;
    if(scorch>.62&&rand.y<.45)kind=2;
    if(scorch>.52&&rand.x<.22)return false;
  }
  if (isHeroStump) h = 2.15;

  float trunkR = (0.12 + 0.18 * seed) * clamp(h / 9.2, 0.62, 1.32);
  if (kind == 3) trunkR = 0.22 + 0.12 * seed; // Wide gnarled broken stump
  float width = kind == 3 ? (trunkR * 2.8) : clamp(h * (0.22 + 0.15 * rand.x), 1.0, 3.4);

  sp.root = vec3(root.x, baseY, root.y);
  sp.h = h;
  sp.width = width;
  sp.trunkR = trunkR;
  sp.yaw = rand.y * PI;
  // Pronounced natural fire-undermined lean (breaks vertical telephone-pole uniformity!)
  float leanMag = kind == 3 ? 0.22 : (0.24 + 1.38 * sq(hash12(id + vec2(5.3, 41.2))));
  float leanAng = hash12(id + vec2(19.7, 7.1)) * TAU;
  sp.lean = vec2(cos(leanAng), sin(leanAng)) * leanMag+vec2(scorch*.88,-.24*scorch);
  if (isHeroLeft) sp.lean = vec2(-1.32, 0.22);
  if (isHeroRight) sp.lean = vec2(1.63, -0.39);

  float fringe = band(14.0, 34.0, gx) * hash12(id + vec2(14.2, 77.5));
  sp.severity = sat(0.17 + 0.54 * rand.x-.21*damage-.24*scorch + 0.42 * fringe);
  sp.kind = kind;
  sp.seed = seed;
  return true;
}

// Organic curved trunk bend at normalized height v in [0, 1]
float trunkCrook(float v, float seed, float planeBias) {
  return 0.043 * sin(v * 4.4 + seed * TAU + planeBias) * v + 0.019 * sin(v * 9.8 + seed * 17.0) * v;
}

struct SnagHit {
  bool hit;
  float t;
  vec3 norm;
  vec3 albedo;
  float ao;
  int matId;
  bool is3D;
  int planeIdx;
  float grazing;
  float cardEdge;
};

// --- Procedural World-Anchored Alpha-Tested Silhouette Plane Evaluator ---
// `forkProj` is the consistent 3D fork direction projected onto this plane's horizontal tangent so all 3 planes agree in 3D!
void evalSnagCard(float u, float v, int pIdx, float forkProj, SnagSpec sp, float tauPhase, float pxFoot,
                  out float alpha, out vec3 albedo, out float ao, out int matId, out float cylU, out float barkCrack) {
  alpha = 0.0;
  albedo = vec3(0.06);
  ao = 1.0;
  matId = 1;
  cylU = 0.0;
  barkCrack = 0.0;

  if (v < -0.02 || v > 1.02 || abs(u) > sp.width) return;

  float pSeed = sp.seed + float(pIdx) * 0.371;
  float h = sp.h;
  float aa = max(0.012, pxFoot * 1.05);

  // 1. Crooked tapered charred stem with flared root collar & jagged diagonal break cap
  float cx = trunkCrook(v, sp.seed, float(pIdx) * 1.1);
  float rootFlare = 1.0 + 0.78 * exp(-v * 10.5);
  float breakH = (sp.kind == 2 || sp.kind == 3) ? (0.78 + 0.16 * hash12(vec2(sp.seed * 19.0, 3.7)))
                                                : (0.86 + 0.12 * hash12(vec2(sp.seed * 19.0, 3.7)));
  float topTaper = 1.0 - (sp.kind == 3 ? 0.28 : 0.76) * pow(sat(v / breakH), 0.85);
  float rStem = sp.trunkR * rootFlare * topTaper * (0.88 + 0.22 * vnoise(vec2(v * 13.0, pSeed * 9.0)));
  // Diagonal jagged lightning/wind splinter break at top
  float diagTilt = (hash12(vec2(pSeed * 11.0, 5.2)) - 0.5) * 0.9;
  float capCut = (v - breakH) * h + u * diagTilt - 0.47 * (vnoise(vec2(u * 14.0, pSeed * 13.0)) - 0.35);
  float dStem = max(abs(u - cx) - rStem, capCut);

  // 3D-consistent forked double-leader secondary crown stem (sp.kind == 1): projected cleanly onto each plane!
  if (sp.kind == 1 && abs(forkProj) > 0.82) {
    float forkV = 0.44 + 0.14 * sp.seed;
    if (v > forkV - 0.03) {
      float fv = sat((v - forkV) / max(0.90 - forkV, 0.2));
      float fx = trunkCrook(forkV, sp.seed, float(pIdx) * 1.1) + forkProj * sp.width * 0.44 * pow(fv, 0.82);
      float rFork = sp.trunkR * 0.46 * (1.0 - 0.80 * fv);
      float forkCut = (v - (breakH - 0.07)) * h - 0.20 * (vnoise(vec2(u * 12.0, pSeed * 7.0)) - 0.35);
      dStem = min(dStem, max(abs(u - fx) - rFork, forkCut));
    }
  }

  float dBest = dStem;
  float uLocal = (u - cx) / max(rStem, 0.015);
  bool hitNeedle = false;
  float branchHeightV = v;

  // 2. Curved swept-down fire-hardened skeletal limbs (omitted on low burned stumps!)
  float sway = 0.001 * sin(tauPhase + sp.root.x * 0.23 + sp.root.z * 0.19 + float(pIdx) * 1.7);
  int numLimbs = sp.kind == 3 ? 2 : (sp.kind == 2 ? 5 : 10);
  for (int i = 0; i < 10; i++) {
    if (i >= numLimbs) break;
    float fi = float(i);
    float bV = 0.18 + 0.74 * (fi + 0.97 * hash12(vec2(pSeed * 23.0, fi))) / float(numLimbs);
    if (bV > breakH - 0.04) continue;
    float side = (hash12(vec2(fi+1.3,pSeed*42.)) < 0.5) ? 1.0 : -1.0;
    float bHash = hash12(vec2(fi * 3.7 + pSeed * 41.0, sp.seed * 17.0));
    if (bHash < .56-.38*sp.severity+.16*(1.-bV)) continue;

    // Wildly varied broken branch lengths (stubs vs sweeping boughs)
    float broken = mix(.15,.99,hash12(vec2(fi+22.,sp.seed*13.)))*(.76+.38*sp.severity);
    float bLen = sp.width * (0.98 - 0.58 * bV) * broken;
    // Conifer boughs sweep down then curl slightly up at dead snapped tips!
    float sweepDown = -bLen * (0.42 - 0.76 * hash12(vec2(fi+2.,pSeed*64.))) - 0.14 * bLen * (bHash - 0.5);
    float tipCurl = bLen * (-.41 + .97*hash12(vec2(fi,pSeed+7.)));
    vec2 p0 = vec2(trunkCrook(bV, sp.seed, float(pIdx) * 1.1), bV * h);
    vec2 pMid = p0 + vec2(side * bLen * 0.56, sweepDown);
    vec2 p1 = pMid + vec2(side * bLen * 0.44 + sway * bV, tipCurl + 0.04 * sway * side);

    vec2 pt = vec2(u, v * h);
    float yMin = min(p0.y, min(pMid.y, p1.y)) - 0.35;
    float yMax = max(p0.y, max(pMid.y, p1.y)) + 0.35;
    if (pt.y < yMin || pt.y > yMax) continue;

    vec2 e0 = pMid - p0;
    float t0 = sat(dot(pt - p0, e0) / max(dot(e0, e0), 1e-4));
    float rB0 = sp.trunkR * mix(0.30, 0.12, t0) * (1.0 - 0.42 * bV);
    float d0 = length(pt - (p0 + e0 * t0)) - rB0;

    vec2 e1 = p1 - pMid;
    float t1 = sat(dot(pt - pMid, e1) / max(dot(e1, e1), 1e-4));
    float rB1 = sp.trunkR * mix(0.12, 0.032, t1) * (1.0 - 0.42 * bV);
    float d1 = length(pt - (pMid + e1 * t1)) - rB1;

    vec2 twigEnd = pMid + vec2(side * bLen * 0.30, -bLen * 0.18 * (bHash > 0.5 ? 1.0 : -0.8));
    vec2 e2 = twigEnd - pMid;
    float t2 = sat(dot(pt - pMid, e2) / max(dot(e2, e2), 1e-4));
    float d2 = length(pt - (pMid + e2 * t2)) - sp.trunkR * mix(0.08, 0.024, t2);

    float dLimb = min(d0, min(d1, d2));
    if (dLimb < dBest) {
      dBest = dLimb;
      uLocal = clamp((pt.y - p0.y) / max(rB0 * 2.5, 0.04), -1.0, 1.0);
      branchHeightV = bV;
      hitNeedle = false;
    }

    // Rare dark burnt-umber dead conifer needle wisps only on outer-ridge lower-severity survivors
    if (sp.severity > 0.89 && bV > 0.48 && bHash > 0.64) {
      vec2 tuftC = mix(pMid, p1, 0.45);
      vec2 dt = pt - tuftC;
      float sprayR = 0.14 + 0.14 * bHash;
      float tn1 = vnoise(pt * 12.0 + pSeed * 21.0);
      float tn2 = vnoise(pt * 32.0 - pSeed * 13.0);
      float dTuft = length(vec2(dt.x * 0.55, (dt.y + 0.09 * abs(dt.x)) * 1.9)) - sprayR * (0.36 + 0.58 * tn1 + 0.36 * tn2);
      if (dTuft < dBest) {
        dBest = dTuft;
        hitNeedle = true;
        branchHeightV = bV;
      }
    }
  }

  alpha = 1.0-smoothstep(-aa,aa,dBest);
  if (alpha < 0.02) return;

  cylU = clamp(uLocal, -1.0, 1.0);
  if (hitNeedle) {
    float nDetail = 0.55 * vnoise(vec2(u * 18.0, v * h * 18.0) + pSeed * 11.0) + 0.45 * vnoise(vec2(u * 40.0, v * h * 40.0));
    albedo = mix(vec3(0.09, 0.048, 0.028), vec3(0.22, 0.115, 0.055), nDetail);
    ao = 0.40 + 0.60 * nDetail;
    matId = 2;
    barkCrack = nDetail;
  } else {
    vec2 barkUV = vec2(u * 8.5 + pSeed * 7.0, v * h * 2.5);
    float checks = 0.55 * vnoise(barkUV * 2.8) + 0.45 * vnoise(barkUV * 8.0);
    float split = band(0.56, 0.78, vnoise(vec2(u * 14.0 + pSeed * 3.0, v * h * 0.75)));
    float charMask = sat(1.18 - v * 0.74 + (0.5 - sp.severity) * 0.52);
    vec3 charBlack = mix(vec3(0.028, 0.026, 0.026), vec3(0.082, 0.074, 0.068), checks);
    vec3 silverWood = mix(vec3(0.26, 0.25, 0.23), vec3(0.49, 0.47, 0.43), checks);
    vec3 scorchBrown = vec3(0.16, 0.10, 0.068) * (0.7 + 0.5 * checks);
    albedo = mix(silverWood, charBlack, sat(charMask - split * 0.44));
    albedo = mix(albedo, scorchBrown, band(0.45, 0.85, sp.severity) * 0.25 * (1.0 - charMask));
    ao = mix(0.44, 0.96, sat(0.25 + 0.75 * branchHeightV)) * (0.62 + 0.38 * checks);
    matId = 1;
    barkCrack = checks;
  }
}

// --- Ray vs 3 World-Anchored Crossed Silhouette Planes (front-to-back sorted, grazing-stable) ---
void intersectSnagCrossCards(vec3 o, vec3 v, SnagSpec sp, float tauPhase, float pxScale, bool shadowOnly, inout SnagHit best) {
  vec3 topW = sp.root + vec3(sp.lean.x, sp.h, sp.lean.y);
  vec3 midW = 0.5 * (sp.root + topW);
  float boundR = sp.width + 0.70 + 0.55 * length(sp.lean);
  vec2 rel = midW.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  float tMinCyl = max(0.05, proj - halfR);
  float tMaxCyl = min(best.t, proj + halfR);
  if (tMinCyl > tMaxCyl) return;

  vec3 axis = normalize(topW - sp.root);
  float axisLen = length(topW - sp.root);

  float tP[3];
  float facP[3];
  vec3 nP[3];
  vec3 tangP[3];
  int ord[3];

  for (int i = 0; i < 3; i++) {
    float ang = sp.yaw + float(i) * (PI / 3.0);
    vec3 refT = vec3(cos(ang), 0.0, sin(ang));
    vec3 pN = normalize(cross(axis, refT));
    vec3 pT = normalize(cross(pN, axis));
    float denom = dot(v, pN);
    float fac = abs(denom);
    float ti = 1e9;
    if (fac > 0.04) {
      float cand = dot(sp.root - o, pN) / denom;
      if (cand > 0.05 && cand < best.t) ti = cand;
    }
    tP[i] = ti;
    facP[i] = fac;
    nP[i] = pN;
    tangP[i] = pT;
    ord[i] = i;
  }

  // Sort the 3 world-anchored plane hits front-to-back
  if (tP[ord[0]] > tP[ord[1]]) { int tmp = ord[0]; ord[0] = ord[1]; ord[1] = tmp; }
  if (tP[ord[1]] > tP[ord[2]]) { int tmp = ord[1]; ord[1] = ord[2]; ord[2] = tmp; }
  if (tP[ord[0]] > tP[ord[1]]) { int tmp = ord[0]; ord[0] = ord[1]; ord[1] = tmp; }

  // Consistent 3D fork direction shared across all 3 crossed planes (prevents contradicting ghost double-poles!)
  float fAng3D = sp.yaw + 1.05 + PI;
  vec3 forkDir3D = vec3(cos(fAng3D), 0.0, sin(fAng3D));

  for (int s = 0; s < 3; s++) {
    int idx = ord[s];
    float ti = tP[idx];
    if (ti >= best.t || ti > 1e8) break;

    vec3 hitP = o + ti * v;
    vec3 dHit = hitP - sp.root;
    float vCoord = dot(dHit, axis) / axisLen;
    float uCoord = dot(dHit, tangP[idx]);
    if (vCoord < -0.02 || vCoord > 1.02 || abs(uCoord) > sp.width) continue;

    // Crisp edge-on card suppression so grazing planes against the sky never flash as vertical slivers
    float grazingFade = shadowOnly ? smoothstep(0.06, 0.22, facP[idx]) : smoothstep(0.14, 0.34, facP[idx]);
    if (grazingFade < 0.02) continue;
    float pxFoot = max(0.011, ti * pxScale);

    float alpha, ao, cylU, barkCrack;
    vec3 alb;
    int matId;
    float forkProj = dot(forkDir3D, tangP[idx]);
    evalSnagCard(uCoord, vCoord, idx, forkProj, sp, tauPhase, pxFoot, alpha, alb, ao, matId, cylU, barkCrack);
    float cov = alpha * grazingFade;

    // Clean, restrained card-frame outline only on nearer trees in uDebug == 1
    float borderU = band(sp.width - 0.04, sp.width - 0.008, abs(uCoord));
    float borderV = band(0.986, 0.997, abs(vCoord - 0.5) * 2.0);
    float cardBorder = max(borderU, borderV) * grazingFade * (1.0 - band(28.0, 58.0, ti));

    if (cov > 0.42 || (!shadowOnly && uDebug == 1 && cardBorder > 0.45 && best.t > ti)) {
      if (shadowOnly) {
        best.hit = true;
        best.t = ti;
        return;
      }
      vec3 fN = dot(nP[idx], v) < 0.0 ? nP[idx] : -nP[idx];
      float cylZ = sqrt(max(0.08, 1.0 - 0.72 * cylU * cylU));
      vec3 surfN = normalize(fN * cylZ + tangP[idx] * (cylU * 0.85) + axis * ((barkCrack - 0.5) * 0.35));

      best.hit = true;
      best.t = ti;
      best.norm = surfN;
      best.albedo = alb;
      best.ao = ao;
      best.matId = matId;
      best.is3D = false;
      best.planeIdx = idx;
      best.grazing = grazingFade;
      best.cardEdge = cov > 0.42 ? cardBorder * 0.35 : 0.75;
      if (cov > 0.42) return;
    }
  }
}

// --- Near Analytical 3D Charred Stem, Flared Roots, Skeletal Limbs & Fallen Logs ---
void intersectCharredLimb3D(vec3 o, vec3 v, vec3 a, vec3 b, float r0, float r1, float vBase, float vTop, float seed, float severity, inout SnagHit best) {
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
  // Recenter at closest approach before discriminant evaluation on thin twigs.
  float shift=-dot(ox,dx)/max(1.e-7,dot(dx,dx));
  vec3 off=ox+shift*dx;
  float rr=r+shift*k*dy;
  B=dot(off,dx)-k*dy*rr;
  C=dot(off,off)-rr*rr;
  float disc = B * B - A * C;
  if (disc <= 0.0 || abs(A) < 1e-6) return;
  float t = shift+(-B - sqrt(disc)) / A;
  if(r0>.12&&t>.05&&t<best.t){
    vec3 rel=ox+dx*t;
    float bark=fbm((o+t*v).xz*23.+(o.y+t*v.y)*vec2(.56,1.32));
    t+=clamp((bark-.51)*r0*.128/max(.34,-dot(rel,dx)/r0),-.038,.038);
  }
  float y = oy + dy * t;
  if (t <= 0.05 || t >= best.t || y < -min(.04,r0*.62) || y > L + min(.04,r1*.5)) return;

  vec3 radial = normalize(ox + dx * t);
  // Longitudinal alligator-checked charred wood grain (avoids periodic circumferential zebra rings on logs!)
  vec3 basisU = normalize(cross(abs(axis.y) > 0.92 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0), axis));
  vec3 basisV = cross(axis, basisU);
  float ang = atan(dot(radial, basisV), dot(radial, basisU));
  float uFrac = sat(y / L);
  float vH = mix(vBase, vTop, uFrac);

  vec2 bUV = vec2(ang * clamp(r0*14.,.53,5.2) + seed * 11.0 + .68*fbm(vec2(ang*5.,y*1.6)), y * 2.26);
  float furrowLong = 0.55 * vnoise(vec2(bUV.x * 3.4, bUV.y * 1.2)) + 0.45 * vnoise(vec2(bUV.x * 8.2, bUV.y * 3.0));
  float crossCheck = 0.60 * vnoise(vec2(bUV.x * 2.2, bUV.y * 6.5)) + 0.40 * vnoise(vec2(bUV.x * 5.0, bUV.y * 14.0));
  float alligator = sat(min(furrowLong * 1.25, 0.35 + 0.95 * crossCheck));
  float split = band(0.58, 0.80, vnoise(vec2(ang * 2.8 + seed * 7.0, y * 0.45)));

  vec3 tang = normalize(cross(axis, radial));
  float dAng = vnoise(vec2(bUV.x * 3.8 + 0.11, bUV.y * 1.5)) - vnoise(vec2(bUV.x * 3.8 - 0.11, bUV.y * 1.5));
  float dY = vnoise(vec2(bUV.x * 3.8, bUV.y * 4.2 + 0.12)) - vnoise(vec2(bUV.x * 3.8, bUV.y * 4.2 - 0.12));
  vec3 surfN = normalize(radial - k * axis + tang * dAng * 1.3 + axis * dY * .58);

  float charMask = sat(1.16 - vH * 0.72 + (0.5 - severity) * 0.50);
  vec3 charCol = mix(vec3(0.022, 0.021, 0.021), vec3(0.092, 0.084, 0.076), alligator);
  vec3 silverCol = mix(vec3(0.28, 0.27, 0.25), vec3(0.54, 0.51, 0.46), alligator);
  vec3 col = mix(silverCol, charCol, sat(charMask - split * 0.48));

  best.hit = true;
  best.t = t;
  best.norm = surfN;
  vec2 plates=bUV*vec2(1.55,4.);
  vec3 hp=o+v*t;
  float scaleChar=fbm(hp.xz*21.+hp.y*vec2(5.,-7.));
  plates+=vec2(.62,.94)*(scaleChar-.5);
  plates.x+=.32*vnoise(plates*2.1);
  plates.y+=.4*vnoise(plates*.43)+.6*floor(plates.x);
  vec2 seam=abs(fract(plates)-.5);
  float checks=band(.35,.498,max(seam.x,seam.y))*band(.24,.63,vnoise(plates*.85));
  float fissure=band(.38,.49,alligator)*(1.-checks*.79);
  surfN=normalize(surfN+tang*.26*checks);
  best.norm=surfN;
  float grain=vnoise(bUV*vec2(15.,7.));
  col*=.48+.76*grain+.39*scaleChar;
  float peel=band(.63,.72,scaleChar+.18*split);
  col=mix(col,vec3(.23,.107,.056)*(.47+grain),peel*.52);
  float scab=band(.52,.72,vnoise(bUV*vec2(.7,2.3)));
  best.albedo = mix(col,vec3(.19,.104,.059),scab*split)*(.24+.76*fissure);
  if(vTop<=.081){
    float burn=band(.18,.57,scaleChar);
    best.albedo=mix(vec3(.019,.016,.014),best.albedo,.23+.53*burn);
    best.albedo*=.73+.5*vnoise(hp.xz*67.+hp.y*24.);
  }
  // Thermal checking follows the grain, with secondary transverse fractures.
  if(r0>.036 && t<23.){
    vec2 st=vec2(ang*r0*21.,y*6.5);
    st+=vec2(.5,.83)*(fbm(st*.77)-.5);
    vec2 D=vec2(8.);vec2 axisChip=vec2(0.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
      vec2 id=floor(st)+vec2(i,j);
      vec2 off=st-id-.5-.87*(hash22(id+seed)-.5);
      float dd=dot(off,off);
      if(dd<D.x){D.y=D.x;D.x=dd;axisChip=off;}
      else D.y=min(D.y,dd);
    }
    float edge=sqrt(D.y)-sqrt(D.x);
    float soot=band(.32,.54,scaleChar+.14*alligator);
    float joint=1.-band(.013,.104,edge);
    float fleck=fbm(st*vec2(4.7,8.));
    vec3 coal=mix(vec3(.022,.023,.026),vec3(.145,.134,.126),band(.21,.81,fleck));
    float close=1.-band(4.,20.,t);
    float scar=band(.56,.73,fbm(vec2(ang*3.2+seed,y*.74))+.11*split);
    float fibres=vnoise(vec2(ang*r0*153.+scaleChar*2.,y*8.));
    best.albedo=mix(best.albedo,coal,.18+.43*soot)*(.98-.71*joint*close);
    best.albedo=mix(best.albedo,vec3(.28,.149,.072)*(.4+.88*fibres)*(.55+.5*alligator),scar*.47);
    best.albedo*=.7+.44*furrowLong+.36*fibres;
    best.norm=normalize(surfN+(axisChip.x*tang+axisChip.y*axis*.56)*(.24+1.28*joint*close)+axis*(fleck-.5)*.52);
  }
  best.ao = (0.42 + 0.58 * alligator) * mix(0.50, 0.96, vH);
  best.matId = 1;
  best.is3D = true;
  best.planeIdx = -1;
  best.grazing = 1.0;
  best.cardEdge = 0.0;
}

void intersectSnag3D(vec3 o, vec3 v, SnagSpec sp, float tauPhase, inout SnagHit best) {
  vec3 topW = sp.root + vec3(sp.lean.x, sp.h, sp.lean.y);
  vec3 midW = 0.5 * (sp.root + topW);
  float boundR = sp.width + 0.80 + 0.55 * length(sp.lean);
  vec2 rel = midW.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  if (max(0.05, proj - halfR) >= best.t) return;

  float breakH = (sp.kind == 2 || sp.kind == 3) ? 0.88 : (0.86 + 0.12 * hash12(vec2(sp.seed * 19.0, 3.7)));
  vec3 p0 = sp.root - vec3(0.0, 0.35, 0.0);
  vec3 p1 = mix(sp.root, topW, 0.32) + vec3(sin(sp.seed * 12.0) * 0.18, 0.0, cos(sp.seed * 15.0) * 0.16);
  vec3 p2 = mix(sp.root, topW, 0.66) + vec3(-sin(sp.seed * 9.0) * 0.22, 0.0, sin(sp.seed * 19.0) * 0.15);
  vec3 p3 = mix(sp.root, topW, breakH);

  // Flared root buttresses gripping the ash terrace for solid terrain contact
  for(int r=0;r<7;r++){
    float j=float(r),k=hash12(vec2(j,sp.seed*29.));
    float a=sp.yaw+j*.898+.55*k;
    vec2 d=vec2(cos(a),sin(a)),side=vec2(-d.y,d.x);
    float R=sp.trunkR;
    vec3 start=mix(p0,p1,min(.9,(.46+R*(.84+1.9*k))/length(p1-p0)));
    start.xz-=d*R*.35;
    vec2 q=sp.root.xz+d*R*(1.34+k);
    vec3 ankle=vec3(q.x,height(q)+R*.015,q.y);
    q+=R*(d*(1.2+2.5*k)+side*(k-.48)*2.);
    vec3 toe=vec3(q.x,height(q)-R*.47,q.y);
    // Root flare curves outward near grade. Smaller lateral spurs dive
    // under the crust at independently sampled heights.
    vec3 heel=mix(start,ankle,.58)-vec3(d.x,.23,d.y)*R*.39;
    vec3 elbow=mix(ankle,toe,.25);
    elbow.y=min(height(elbow.xz)-.02,mix(ankle.y,toe.y,.11));
    intersectCharredLimb3D(o,v,start,heel,R*(.26+.32*k),R*.46,0.,.025,sp.seed+j,.1,best);
    intersectCharredLimb3D(o,v,heel,elbow,R*.46,R*.31,.025,.065,sp.seed+j,.1,best);
    intersectCharredLimb3D(o,v,elbow,toe,R*.32,R*.075,.065,.08,sp.seed+j,.1,best);
    vec2 sideXZ=elbow.xz+R*(side*1.6+d);
    vec3 spur=vec3(sideXZ.x,height(sideXZ)-.07,sideXZ.y);
    intersectCharredLimb3D(o,v,mix(heel,elbow,.76),spur,R*.23,R*.06,.025,.07,k,.15,best);
  }

  // 3-segment crooked charred stem
  float topR = sp.trunkR*(sp.kind==3?.59:(sp.kind==2?.4:.125));
  for(int j=0;j<9;j++){
    float a=float(j)*2.4;
    float u=hash12(vec2(a,sp.seed*85.));
    vec3 d=vec3(cos(a),0.,sin(a))*topR;
    vec3 splinter=p3+d*.68+vec3(0.,topR*(.15+2.24*u),0.);
    intersectCharredLimb3D(o,v,p3+d*.58-vec3(0.,topR*.85,0.),splinter,topR*.36,.004,.75,.88,u,.93,best);
  }
  intersectCharredLimb3D(o, v, p0, p1, sp.trunkR * 1.61, sp.trunkR * 0.88, 0.0, 0.32, sp.seed, sp.severity, best);
  intersectCharredLimb3D(o, v, p1, p2, sp.trunkR * 0.88, mix(sp.trunkR * 0.56, topR, 0.35), 0.32, 0.66, sp.seed, sp.severity, best);
  intersectCharredLimb3D(o, v, p2, p3, mix(sp.trunkR * 0.56, topR, 0.35), topR, 0.66, breakH, sp.seed, sp.severity, best);

  // Forked double-leader crown stem (sp.kind == 1)
  if (sp.kind == 1) {
    float fAng = sp.yaw + 1.05 + PI;
    vec3 fBase = mix(p1, p2, 0.38);
    vec3 outDir=vec3(cos(fAng),0.,sin(fAng));
    vec3 knee=fBase+outDir*sp.width*.32+vec3(0.,sp.h*.151,0.);
    vec3 fTop=knee+outDir*sp.width*.38+vec3(.15,sp.h*.121,-.48);
    vec3 split=mix(knee,fTop,.53)+vec3(-.24,.17,.15);
    vec3 crotch=mix(fBase,knee,.48)-outDir*.095;
    intersectCharredLimb3D(o,v,fBase,crotch,sp.trunkR*.67,sp.trunkR*.49,.45,.52,sp.seed,sp.severity,best);
    intersectCharredLimb3D(o,v,crotch,knee,sp.trunkR*.49,sp.trunkR*.4,.52,.58,sp.seed,sp.severity,best);
    intersectCharredLimb3D(o,v,knee,split,sp.trunkR*.41,sp.trunkR*.31,.58,.7,sp.seed,sp.severity,best);
    intersectCharredLimb3D(o,v,split,fTop,sp.trunkR*.31,sp.trunkR*.16,.7,.79,sp.seed,sp.severity,best);
    for(int j=0;j<5;j++){
      float a=float(j),h=hash12(vec2(a,sp.seed*45.));
      vec3 b=a<3.?mix(knee,split,.15+a*.37):mix(split,fTop,.26+(a-3.)*.46);
      vec3 d=vec3(cos(a*2.+.44),h-.46,sin(a*2.))*sp.width*(.12+.48*h);
      if(h>.19){
        vec3 hook=b+d+vec3(.22+.46*h,.63*h,-.24);
        intersectCharredLimb3D(o,v,b+d,hook,.017,.004,.76,.81,h,.4,best);
        intersectCharredLimb3D(o,v,mix(b,b+d,.75),hook-vec3(.12,.34,.21),.012,.003,.76,.8,h,.4,best);
      }
      intersectCharredLimb3D(o,v,b,b+d,.044,.011,.63,.78,h,.4,best);
    }
  }

  // Swept-down curved skeletal 3D primary limbs
  float sway = 0.001 * sin(tauPhase + sp.root.x * 0.23 + sp.root.z * 0.19);
  int numLimbs = sp.kind == 3 ? 1 : (sp.kind == 2 ? 6 : 15);
  for (int i = 0; i < 15; i++) {
    if (i >= numLimbs) break;
    float fi = float(i);
    float bV = 0.20 + 0.68 * (fi + hash12(vec2(fi,sp.seed))) / float(numLimbs);
    if (bV > breakH - 0.04) continue;
    float bHash = hash12(vec2(fi * 4.3 + sp.seed * 31.0, sp.seed * 13.0));
    if (bHash < 0.20 || (sp.seed==.86 && bV>.4 && bV<.55)) continue;
    float ang = sp.yaw + fi * 2.38 + 1.36*bHash + sp.seed * TAU;
    float broken = bHash > 0.65 ? 1.0 : (0.38 + 0.62 * bHash);
    float bLen = sp.width * (0.98 - 0.56 * bV) * broken;
    if(sp.root.x>4.)bLen*=.33+.84*hash12(vec2(fi,sp.seed*3.));
    if(sp.kind==3)continue;
    vec3 horiz = vec3(cos(ang), 0.0, sin(ang));
    vec3 baseP = bV < 0.32 ? mix(p0, p1, bV / 0.32) : (bV < 0.66 ? mix(p1, p2, (bV - 0.32) / 0.34) : mix(p2, p3, (bV - 0.66) / max(breakH - 0.66, 0.1)));
    vec3 midP = baseP + horiz * (bLen * 0.56) + vec3(0.0, -bLen * (0.49 - 0.82 * hash12(vec2(bHash,fi))), 0.0);
    vec3 tipP = midP + horiz * (bLen * 0.44) + vec3(sway * bV, bLen * (-0.16 + 0.57 * bHash), sway * 0.6 * bV);
    for(int j=0;j<4;j++){
      float h=hash12(vec2(float(j)+fi*8.,sp.seed*32.));
      if(h<.36)continue;
      vec3 node=mix(midP,tipP,.24*float(j));
      vec3 d=(horiz*.235+vec3(-horiz.z,.87,horiz.x)*(h-.61)*1.13)*bLen;
      vec3 joint=node+.49*d+vec3(horiz.z,.06,-horiz.x)*(.62-h)*bLen*.29;
      intersectCharredLimb3D(o,v,node,joint,.021,.013,bV,bV+.035,h,.3,best);
      intersectCharredLimb3D(o,v,joint,node+d,.013,.005,bV+.035,bV+.06,h,.3,best);
    }
    float rBase = sp.trunkR * 0.30 * (1.0 - 0.42 * bV);
    vec3 knuckle=mix(baseP,midP,.49)+bLen*vec3(horiz.z*.045,(bHash-.63)*.21,-horiz.x*.045);
    intersectCharredLimb3D(o,v,baseP,knuckle,rBase*1.08,rBase*.72,bV,bV+.023,sp.seed+fi,sp.severity,best);
    intersectCharredLimb3D(o, v, knuckle, midP, rBase*.72, rBase * 0.50, bV+.023, bV + 0.05, sp.seed + fi, sp.severity, best);
    intersectCharredLimb3D(o, v, midP, tipP, rBase * 0.50, max(0.008, rBase * 0.15), bV + 0.05, bV + 0.10, sp.seed + fi, sp.severity, best);
  }
}

// Foreground fallen charred nurse logs partially embedded in the ash terrace (two curved segments)
void intersectFallenLogs(vec3 o, vec3 v, inout SnagHit best) {
  vec2 a1 = vec2(-2.9, 5.1), m1 = vec2(-0.7, 6.6), b1 = vec2(1.4, 7.6);
  vec3 pA1 = vec3(a1.x, height(a1) + 0.07, a1.y);
  vec3 pM1 = vec3(m1.x, height(m1) + 0.08, m1.y);
  vec3 pB1 = vec3(b1.x, height(b1) + 0.05, b1.y);
  intersectCharredLimb3D(o, v, pA1, pM1, 0.21, 0.17, 0.04, 0.10, 7.3, 0.18, best);
  intersectCharredLimb3D(o, v, pM1, pB1, 0.17, 0.11, 0.10, 0.16, 7.9, 0.20, best);

  // Fractured butt and two sheared branch sockets on the fallen bole.
  if(length(cross(pA1-o,v))<1.){
    vec3 axial=normalize(pM1-pA1);
    vec3 lateral=normalize(cross(axial,vec3(0.,1.,0.)));
    for(int j=0;j<11;j++){
      float f=float(j),r=hash12(vec2(f,89.));
      vec3 a=pA1+.15*(lateral*cos(f*2.4)+vec3(0.,sin(f*2.4),0.));
      intersectCharredLimb3D(o,v,a+axial*.19,a-axial*(.05+.34*r),.067,.008,.03,.09,f,.31,best);
    }
  }
  vec3 stub=mix(pA1,pM1,.45);
  intersectCharredLimb3D(o,v,stub,stub+vec3(-.24,.38,.04),.093,.042,.06,.17,6.3,.27,best);
  stub=mix(pM1,pB1,.29);
  intersectCharredLimb3D(o,v,stub,stub+vec3(.19,.25,-.17),.067,.027,.13,.21,3.5,.19,best);
  vec2 a2 = vec2(-6.8, 12.6), b2 = vec2(-2.4, 15.2);
  vec3 pA2 = vec3(a2.x, height(a2) + 0.08, a2.y);
  vec3 pB2 = vec3(b2.x, height(b2) + 0.06, b2.y);
  intersectCharredLimb3D(o, v, pA2, pB2, 0.23, 0.14, 0.04, 0.14, 14.1, 0.24, best);
}

void visitCell(vec3 o, vec3 v, vec2 id, float tauPhase, float pxScale, bool force3D, bool forceCards, bool shadowOnly, inout SnagHit best) {
  SnagSpec sp;
  if (!getSnag(id, sp)) return;

  vec2 rel = sp.root.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float bR = sp.width + 0.95 + 0.6 * length(sp.lean);
  vec2 perp = rel - proj * v.xz;
  float ds = bR * bR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  float tStart = max(0.05, proj - halfR);
  float tEnd = min(best.t, proj + halfR);
  if (tStart > tEnd || tStart > 165.0) return;

  float y0 = o.y + v.y * tStart;
  float y1 = o.y + v.y * tEnd;
  if (min(y0, y1) > sp.root.y + sp.h + 0.5 || max(y0, y1) < sp.root.y - 2.1) return;

  float camDist = length(sp.root - o);
  bool use3D = (!shadowOnly||camDist<10.) && !forceCards && (camDist < STEM_REF_DIST || (force3D && camDist < 72.0));
  if (use3D) {
    intersectSnag3D(o, v, sp, tauPhase, best);
  } else {
    intersectSnagCrossCards(o, v, sp, tauPhase, pxScale, shadowOnly, best);
  }
}

SnagHit traceSnags(vec3 o, vec3 v, float limit, float tauPhase, float pxScale, bool force3D, bool forceCards, bool shadowOnly) {
  SnagHit best;
  best.hit = false;
  best.t = limit;
  best.norm = vec3(0.0, 1.0, 0.0);
  best.albedo = vec3(0.06);
  best.ao = 1.0;
  best.matId = 1;
  best.is3D = false;
  best.planeIdx = -1;
  best.grazing = 1.0;
  best.cardEdge = 0.0;

  {
    intersectFallenLogs(o, v, best);
  }

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 nextT = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 deltaT = CELL / abs(dir);

  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitCell(o, v, id + vec2(float(k), float(j)), tauPhase, pxScale, force3D, forceCards, shadowOnly, best);

  int maxSteps = shadowOnly ? 16 : 56;
  for (int stepIdx = 0; stepIdx < 56; stepIdx++) {
    if (stepIdx >= maxSteps) break;
    float entry = min(nextT.x, nextT.y);
    if (entry >= min(best.t, 165.0)) break;
    if (nextT.x < nextT.y) {
      id.x += sg.x;
      nextT.x += deltaT.x;
      for (int k = -1; k <= 1; k++)
        visitCell(o, v, id + vec2(sg.x, float(k)), tauPhase, pxScale, force3D, forceCards, shadowOnly, best);
    } else {
      id.y += sg.y;
      nextT.y += deltaT.y;
      for (int k = -1; k <= 1; k++)
        visitCell(o, v, id + vec2(float(k), sg.y), tauPhase, pxScale, force3D, forceCards, shadowOnly, best);
    }
  }
  return best;
}

float snagRootBurnRing(vec2 q) {
  vec2 id = floor(q / CELL);
  float ring = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      SnagSpec sp;
      if (!getSnag(id + vec2(float(k), float(j)), sp)) continue;
      float d = length(q - sp.root.xz);
      ring = max(ring, 1.0 - band(sp.trunkR * 1.1, sp.trunkR * 5.8, d));
    }
  }
  // Ground contact charcoal trough under foreground fallen nurse log
  vec2 logA = vec2(-2.9, 5.1), logB = vec2(1.4, 7.6);
  vec2 le = logB - logA;
  float lt = sat(dot(q - logA, le) / max(dot(le, le), 1e-4));
  float logD = length(q - (logA + le * lt));
  ring = max(ring, (1.0 - band(0.18, 0.72, logD)) * 0.85);
  return ring;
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

// Surviving rhizomes on the cooler margins of the wash
void sedges(vec3 o,vec3 v,vec2 q,float phase,inout SnagHit hit){
  vec2 cell=floor(q*2.87);
  for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
    vec2 id=cell+vec2(i,j);
    vec2 r=hash22(id+29.);
    vec2 xz=(id+r)/2.87;
    float g=abs(xz.x-gullyCenterX(xz.y));
    float wet=band(.49,.667,fbm(xz*vec2(1.6,.76)+7.3)+.18*(1.-band(.62,2.8,g))-.067*band(4.,9.,g));
    wet*=1.-band(.035,.105,rubble(xz));
    if(wet<.19||g<.43||r.x<.12)continue;
    float patchAge=fbm(xz*1.13+2.);
    float size=(.10+.25*sq(r.y)+.143*patchAge)*wet;
    float t=dot(xz-o.xz,v.xz)/max(.001,dot(v.xz,v.xz));
    if(t<0.||t>hit.t+size||length(o.xz+t*v.xz-xz)>size)continue;
    vec3 a=vec3(xz.x,height(xz)-.044,xz.y);
    float gust=sin(phase-1.62*xz.x+.7*xz.y)+.26*sin(2.*phase-2.*xz.x);
    for(int k=0;k<21;k++){
      if(float(k)>5.+16.*r.x)break;
      float f=float(k);
      vec2 z=hash22(id+f*13.);
      float ang=z.x*TAU;
      vec3 d=vec3(cos(ang),0.,sin(ang));
      float h=size*(.53+.61*hash12(z*58.));
      vec3 base=a+d*size*.09;
      base.y-=size*.056;
      float fan=.09+.74*sq(r.x)+.23*(1.-wet);
      vec3 b=base+d*h*fan+vec3(.067*gust,.66+.22*r.y,0.)*h;
      vec3 c=b+h*(d*(.12+.49*z.x)+vec3(.13+.14*gust,.85*z.y-.38-.36*fan,.05));
      float old=hit.t;
      vec3 bend=mix(b,(base+c)*.5,.38);
      vec3 lower=mix(base,bend,.55)-d*h*.042;
      vec3 upper=mix(bend,c,.31)+vec3(0.,h*.052,0.)-d*h*.023;
      vec3 mid=mix(bend,c,.64)+vec3(0.,h*.046,0.);
      intersectCharredLimb3D(o,v,base,lower,.006,.005,.0,.3,z.x,.5,hit);
      intersectCharredLimb3D(o,v,lower,bend,.005,.004,.3,.6,z.x,.5,hit);
      intersectCharredLimb3D(o,v,bend,upper,.004,.0035,.6,.7,z.x,.5,hit);
      intersectCharredLimb3D(o,v,upper,mid,.0035,.0025,.7,.85,z.x,.5,hit);
      intersectCharredLimb3D(o,v,mid,c,.0025,.0008,.6,1.,z.x,.5,hit);
      if(hit.t<old){
        hit.albedo=mix(vec3(.083,.164,.037),vec3(.31,.173,.058),sat(.35*z.y+.79*patchAge-.39*wet));
        hit.matId=3;
        hit.ao=.21+.88*sat((o.y+v.y*hit.t-a.y)/size);
      }
    }
  }
}
vec3 shade(vec2 offset) {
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

  vec2 uv = (2.0 * (gl_FragCoord.xy+offset) - uResolution) / uResolution.y;
  float fovScale = useClose ? 0.405 : 0.49;
  vec3 v = normalize(fwd + fovScale * (uv.x * right + uv.y * up));
  float pxScale = fovScale / max(uResolution.y, 1.0);

  vec3 sun = normalize(SUN_HERO);
  if (uLight == 1) sun = normalize(vec3(-0.30, 0.88, 0.36));
  if (uLight == 2 || uLightMode == 2) sun = normalize(vec3(-0.94, 0.14, 0.30));
  if (uLightMode == 3) sun = normalize(vec3(0.18, 0.18, 0.96));
  if (uLightMode == 1) sun = normalize(vec3(-0.62, 0.52, 0.58));

  vec3 sunCol = vec3(3.15, 1.82, .89);
  vec3 skyAmb = vec3(0.29, 0.40, 0.57);
  vec3 bounceCol = vec3(0.24, 0.20, 0.17);
  if (uLight == 1) {
    sunCol = vec3(1.68, 1.62, 1.54);
    skyAmb = vec3(0.30, 0.40, 0.54);
  }
  if (uLightMode == 2) {
    sunCol = vec3(2.50, 1.42, 0.72);
    skyAmb = vec3(0.24, 0.32, 0.48);
  } else if (uLightMode == 3) {
    sunCol = vec3(2.35, 1.44, 0.76);
    skyAmb = vec3(0.26, 0.34, 0.48);
  } else if (uLightMode == 1) {
    sunCol = vec3(1.58);
    skyAmb = vec3(0.40);
    bounceCol = vec3(0.24);
  }

  bool splitOpen = (uOpen > 0.5 && uDebug == 0);
  bool force3D = (uReference != 0) || (splitOpen && gl_FragCoord.x > uResolution.x * 0.5);
  bool forceCards = (splitOpen && gl_FragCoord.x <= uResolution.x * 0.5);

  // 1. Ray-Terrain Heightfield Intersection
  float t = 0.0, lo = 0.0;
  bool hitTerrain = false;
  bool refMode = (uReference != 0);
  float ceiling = 122.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = refMode ? 520 : 320;
  for (int i = 0; i < 520; i++) {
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
    float stepMin = (refMode ? 0.5 : 1.0) * max(0.015, t * (i < 150 ? 0.003 : 0.010));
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

  vec3 color = skyColor(v, sun, tauPhase, uLightMode);
  vec3 terrainP = eye + t * v;
  vec3 terrainN = vec3(0.0, 1.0, 0.0);

  if (hitTerrain) {
    vec2 q = terrainP.xz;
    float footprint = max(0.002, t * pxScale);
    float e = max(0.005, footprint * 0.85);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    terrainN = normalize(vec3(-hx, 2.0 * e, -hz));

    float rough, ashMask;
    vec3 albedo = terrainMaterial(terrainP, terrainN, footprint, tauPhase, rough, ashMask);
    float rootChar = snagRootBurnRing(q)*(.68+.38*fbm(q*4.));
    if(t<17.){
      vec2 id=floor(q*2.87);
      vec2 r=hash22(id+29.);
      vec2 xz=(id+r)/2.87;
      float g=abs(xz.x-gullyCenterX(xz.y));
      float wet=band(.49,.667,fbm(xz*vec2(1.6,.76)+7.3)+.18*(1.-band(.62,2.8,g))-.067*band(4.,9.,g))*(1.-band(.035,.105,rubble(xz)));
      if(wet>.19&&g>.43&&r.x>.12){
        vec2 d=q-xz;
        albedo*=1.-.75*wet*exp(-104.*dot(d,d));
      }
    }
    albedo = mix(albedo, vec3(0.048, 0.041, 0.038), rootChar * 0.68);
    if(t<13.){
      float chip=clast(q*9.1)+clast(ROT2*q*16.);
      float crumb=band(.042,.16,chip)*band(.31,.58,fbm(q*1.4+3.3));
      albedo=mix(albedo,vec3(.19,.157,.123)*(.34+fbm(q*32.)),crumb);
      albedo*=.68+.74*vnoise(q*115.);
    }
    albedo*=1.+.76*(vnoise(q*68.)-.5)*(1.-band(.002,.009,footprint));

    // Crisp dry granular volcanic cinder & ash-crust micro-bump (zero glossy clay look!)
    float bFade = 1.0 - band(0.014, 0.08, footprint);
    vec2 bp1 = q * 4.5;
    vec2 bp2 = q * 18.0;
    vec3 bump1 = vec3(fbm(bp1 + vec2(0.12, 0.0)) - fbm(bp1 - vec2(0.12, 0.0)), 0.0,
                      fbm(bp1 + vec2(0.0, 0.12)) - fbm(bp1 - vec2(0.0, 0.12)));
    vec3 bump2 = vec3(vnoise(bp2 + vec2(0.25, 0.0)) - vnoise(bp2 - vec2(0.25, 0.0)), 0.0,
                      vnoise(bp2 + vec2(0.0, 0.25)) - vnoise(bp2 - vec2(0.0, 0.25)));
    terrainN = normalize(terrainN + bFade * (0.22 * bump1 + 0.23 * bump2));

    // Terrain self-shadow
    float vis = 1.0;
    float rT = 0.046;
    for (int i = 0; i < 36; i++) {
      vec3 a = terrainP + sun * rT;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.04 + rT * 0.065)));
      if (vis < 0.01) break;
      rT += clamp(g * 0.55, rT * 0.14 + 0.08, rT * 0.30 + 0.45);
    }
    if (vis > 0.02 && t < 150.0) {
      SnagHit sh = traceSnags(terrainP + terrainN * 0.032, sun, 44.0, tauPhase, pxScale, false, false, true);
      if (sh.hit) vis *= 0.22;
    }

    float ndl = max(dot(terrainN, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * terrainN.y) * (1.0 - 0.50 * rootChar) +
                 bounceCol * (0.52 - 0.48 * terrainN.y) +
                 sunCol * ndl * vis;
    color = albedo * illum;

    float haze = 1.0 - exp(-sq(t / 272.0)-t*.00145);
    float drawMist = (1.0 - exp(-t / 135.0)) * exp(-max(0.0, terrainP.y - 2.0) * 0.16) * 0.24;
    vec3 fogCol = mix(vec3(.195,.29,.411),vec3(1.05,.55,.27),pow(max(dot(v,sun),0.),19.));
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(color, fogCol, sat(haze + drawMist));

    if (uDebug == 1) {
      float relLit = 0.20 + 0.20 * max(dot(terrainN, normalize(vec3(-0.5, 0.7, 0.5))), 0.0);
      color = vec3(relLit * 0.96, relLit * 0.96, relLit);
    } else if (uDebug == 2) {
      float steep = 1.0 - band(0.58, 0.88, terrainN.y);
      vec3 landC = mix(vec3(0.24, 0.24, 0.26), vec3(0.76, 0.75, 0.72), ashMask);
      landC = mix(landC, vec3(0.72, 0.36, 0.18), steep * 0.85);
      float contour = exp(-abs(fract(terrainP.y * 0.68) - 0.5) * 28.0);
      landC = mix(landC, vec3(0.98, 0.95, 0.86), contour * 0.42);
      vec2 cellF = abs(fract(q / CELL) - 0.5);
      float gridL = band(0.475, 0.495, max(cellF.x, cellF.y));
      landC = mix(landC, vec3(0.18, 0.84, 0.92), gridL * 0.42);
      float camD = length(terrainP - eye);
      float lodRing = exp(-abs(camD - STEM_REF_DIST) * 2.2);
      landC = mix(landC, vec3(1.0, 0.22, 0.76), lodRing * 0.88);
      vec2 cid = floor(q / CELL);
      SnagSpec spD;
      if (getSnag(cid, spD)) {
        float rd = length(q - spD.root.xz);
        float ring = exp(-abs(rd - 0.48) * 14.0);
        landC = mix(landC, vec3(1.0, 0.86, 0.14), ring * 0.9);
      }
      color = landC * (0.55 + 0.45 * sat(terrainN.y));
    }
  } else if (uDebug == 1) {
    color = vec3(0.14, 0.15, 0.18);
  } else if (uDebug == 2) {
    color = vec3(0.18, 0.20, 0.26);
  }

  // 2. Ray-Snag Intersection (Near 3D Charred Stems/Logs + Mid/Far World-Anchored Cross-Cards)
  SnagHit sh = traceSnags(eye, v, hitTerrain ? t : FAR, tauPhase, pxScale, force3D, forceCards, false);
  if(hitTerrain&&t<17.&&uDebug==0)sedges(eye,v,terrainP.xz,tauPhase,sh);
  if (sh.hit) {
    vec3 hitPos = eye + v * sh.t;
    float ndl = max(dot(sh.norm, sun), 0.0);
    float rim = pow(sat(1.0 - abs(dot(sh.norm, v))), 2.8) * (0.45 + 0.55 * max(dot(v, sun), 0.0));
    float charSpec = (sh.is3D?.31:.025)*pow(max(dot(sh.norm, normalize(sun - v)), 0.0), 16.0) * (sh.matId == 1 ? 0.14 : 0.04);

    float shadow = 1.0;
    for (int j = 1; j <= 5; j++) {
      float sr = float(j * j) * 1.1;
      vec3 spP = hitPos + sun * sr;
      if (spP.y < height(spP.xz)) {
        shadow = 0.20;
        break;
      }
    }
    if (shadow > 0.25 && sh.t < 105.0) {
      SnagHit selfSh = traceSnags(hitPos + sh.norm * 0.14 + sun * 0.22, sun, 24.0, tauPhase, pxScale, false, false, true);
      if (selfSh.hit) shadow *= 0.42;
    }

    vec3 amb = skyAmb * (0.52 + 0.48 * sh.norm.y) * sh.ao + bounceCol * (0.50 - 0.36 * sh.norm.y) * 0.85;
    vec3 snagCol = sh.albedo * (amb + shadow * sunCol * (0.14 + 0.86 * ndl))
                   + shadow * sunCol * (charSpec + rim * .035) * sh.ao;

    if(sh.matId==3)snagCol=sh.albedo*sh.ao*(skyAmb+sunCol*(.06+.39*shadow)*(.45+.55*abs(dot(sh.norm,sun))));
    float haze = 1.0 - exp(-sq(sh.t / 251.0)-sh.t*.00072);
    vec3 fogCol = mix(vec3(.195,.29,.411),vec3(1.05,.55,.27),pow(max(dot(v,sun),0.),19.));
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    if(!sh.is3D)snagCol=mix(snagCol,vec3(.042,.039,.037),band(24.,96.,sh.t)*.87);
    color = mix(snagCol, fogCol, haze);

    if (uDebug == 1) {
      float lit = 0.42 + 0.58 * max(dot(sh.norm, sun), 0.0);
      if (sh.is3D) {
        color = vec3(0.98, 0.82, 0.30) * lit;
      } else {
        vec3 pCol = sh.planeIdx == 0 ? vec3(0.96, 0.28, 0.24) :
                   (sh.planeIdx == 1 ? vec3(0.22, 0.86, 0.42) : vec3(0.24, 0.56, 0.98));
        vec3 outC = mix(pCol * lit, vec3(1.0, 0.96, 0.88), (1.0 - sh.grazing) * 0.45);
        outC = mix(outC, vec3(0.96, 0.96, 0.98), sh.cardEdge * 0.55);
        color = outC;
      }
    } else if (uDebug == 2) {
      float lit = 0.42 + 0.58 * max(dot(sh.norm, sun), 0.0);
      color = (sh.is3D ? vec3(0.18, 0.88, 0.86) : vec3(0.95, 0.48, 0.18)) * lit;
    }
  }

  // Ash sheets advected downwind. Two overlapping lifetimes per layer
  // let each parcel expire below visibility before its position resets.
  if(uDebug==0){
    float endD=sh.hit?sh.t:(hitTerrain?t:90.);
    for(int k=0;k<8;k++){
      float idx=float(k);
      float dist=5.+idx*2.8+.29*idx*idx;
      if(dist>endD) break;
      vec3 p=eye+v*dist;
      float y=p.y-height(p.xz);
      if(y<0.||y>6.)continue;
      float rho=0.;
      for(int j=0;j<2;j++){
        float age=fract(phase+.5*float(j)+idx*.213);
        vec2 q=vec2(p.x*.51+p.z*.14-2.35*age,p.y*1.35+p.z*.17-age*.29);
        float dust=fbm(q+idx*3.72+fbm(q*1.6)*.69);
        rho+=sq(sin(PI*age))*band(.41,.79,dust);
      }
      rho*=band(0.,.38,y)*exp(-y*.76)*band(0.,1.,endD-dist);
      vec3 light=mix(vec3(.18,.22,.30),vec3(1.42,.76,.32),pow(max(0.,dot(sun,v)),6.));
      color=mix(color,light,rho*.189);
    }
  }

  if (splitOpen && abs(gl_FragCoord.x - uResolution.x * 0.5) < 1.5) {
    color = vec3(1.0, 0.95, 0.85);
  }

  if (uDebug == 0) {
    color = aces(color * 1.06);
  }
  color = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  return clamp(color,0.,1.);
}

void main(){
  vec3 c=vec3(0.);
  for(int n=0;n<3;n++){
    vec2 off=n==0?vec2(-.32,-.24):(n==1?vec2(.34,-.11):vec2(-.02,.35));
    c+=shade(off);
  }
  fragColor=vec4(c/3.,1.);
}
