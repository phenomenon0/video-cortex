#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-41-juniper-octahedral-views
// Study 41: Junipers on a Limestone Shelf — Procedural Directional Octahedral Impostor Synthesis
// Hash functions adapted from David Hoskins, Hash without Sine (MIT): https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT): https://github.com/TheRealMJP/BakingLab
// Hemi-octahedral unit-vector encoding adapted from Cigolle et al. (2014), JCGT: https://jcgt.org/published/0003/02/01/
// Voronoi distance formulation adapted from Inigo Quilez, Voronoi Edges (MIT): https://iquilezles.org/articles/voronoilines/
// Procedural shader-time analog of hemi-octahedral impostors (after Ryan Brucks, 2018); no baked atlas textures or hardware instancing.
precision highp float;
precision highp int;

// World coordinates in metres; +Y up.
// Uniforms:
//   uResolution : viewport pixels (standalone hero renders when only uResolution is set)
//   uTime       : seconds; seamless 3.0s periodic wind/cloud loop (hero at t=1.2)
//   uOpen       : >0.5 splits screen left=octahedral impostor / right=volumetric reference
//   uView       : 0=hero shelf escarpment, 1=close-up gnarled juniper & karst rock, 2=reverse shelf view
//   uCamMode    : 1=close-up when uView==0
//   uLight      : 0=warm late-afternoon golden sun, 1=high daylight, 2=low grazing sun
//   uLightMode  : 0=default, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug      : 0=beauty,
//                 1=octahedral mechanism (barycentric RGB weights + cell tint + parallax rim; ivory=volumetric ref),
//                 2=placement & landform (karst shelf/cliff/canyon strata, DDA grid, root rings, volumetric-vs-octahedral LOD)
//   uSlide      : lateral camera translation in metres
//   uReference  : !=0 forces full volumetric reference trees & finer terrain traversal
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
const float FAR = 720.0;
const float SLOPE = 2.8;
const float HAZE = 263.0;
const float CELL = 7.6;
const float REF_DIST = 18.5;
const int OCT_GRID = 10; // 10x10 hemi-octahedral directional view lattice

const vec3 EYE = vec3(1.7, 1.72, 4.8);
const vec3 LOOK = vec3(10.25, 2.48, 16.2);
const vec3 CLOSE_EYE = vec3(3.6, 1.28, 10.3);
const vec3 CLOSE_LOOK = vec3(7.35, 2.15, 16.2);
const vec3 REV_EYE = vec3(4.2, 3.6, 54.0);
const vec3 REV_LOOK = vec3(-3.2, 1.6, 10.5);

const vec3 SUN_HERO = vec3(-0.88, 0.36, 0.38);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return a<b?smoothstep(a,b,x):1.-smoothstep(b,a,x); }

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

// Compact 3x3 Voronoi edge distance for angular fractured karst limestone slab joints (after Inigo Quilez)
vec2 voronoiSlab(vec2 x) {
  vec2 n = floor(x), f = x - n;
  vec2 mr = vec2(0.0);
  float md = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash22(n + g);
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) {
        md = d;
        mr = r;
      }
    }
  }
  float edge = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash22(n + g);
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-4) {
        edge = min(edge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  return vec2(edge, sqrt(md));
}

float terraceStep(float h, float stepH, float sharpness) {
  float k = h / stepH;
  float f = floor(k);
  float r = k - f;
  float s = smoothstep(0.5 - sharpness, 0.5 + sharpness, r);
  return (f + s) * stepH;
}

float shelfLipX(float z) {
  return 9.8 + 8.4 * sin(z * 0.036 - 0.55) + 4.2 * sin(z * 0.082 + 1.2) + 3.0 * (vnoise(vec2(z * 0.045, 2.3)) - 0.5);
}

// World terrain elevation (metres): fractured stepped karst shelf, terraced canyon cliff, eroded distant mesas
float height(vec2 p) {
  float lip = shelfLipX(p.y);
  float edgeDist = p.x - lip;

  float rawShelf = 3.2 + 0.075 * max(0.0, -edgeDist) + 0.034 * clamp(p.y, -15.0, 125.0)
                   + 2.5 * fbm(p * 0.024 + vec2(3.1, 1.4)) + 0.90 * ridge2(p * 0.068 + 2.1);
  float bedded = mix(rawShelf, terraceStep(rawShelf, 1.35, 0.22), 0.70);

  // Fractured karst pavement ledges & weathered stony micro-relief
  float benchMask = 1.0 - band(-1.5, 4.5, edgeDist);
  vec2 warpP = p * 0.34 + 0.90 * vec2(fbm(p * 0.21 + 1.3), fbm(p * 0.21 - 4.7));
  vec2 slab = voronoiSlab(warpP);
  float karstExpose = band(0.26, 0.72, fbm(p * 0.09 + 6.1));
  float crack = (1.0 - band(0.0, 0.116, slab.x)) * benchMask * karstExpose;
  float slabTilt = (slab.y - 0.36) * 0.16 * benchMask * karstExpose;
  // Tactile rocky karst pitting & weathered scree cobbles
  float rocky = 0.24 * fbm(p * 0.45) + 0.11 * ridge2(p * 1.25) + 0.035 * ridge2(p * 3.8);
  float rubble=0.;
  if(edgeDist<5.){
    float channel=fbm(p*vec2(.42,.92)+5.);
    float pockets=band(.355,.635,channel+.14*(vnoise(p*2.2)-.5))*(1.-.5*karstExpose);
    vec2 stones=voronoiSlab(ROT2*p*vec2(2.8,3.3)+warpP*.54+.44*vec2(vnoise(p*1.6),vnoise(p*1.4+4.)));
    rubble=pockets*((.046+.165*vnoise(p*3.7))*band(.01,.14,stones.x)*max(.0,1.-stones.y*1.35)
       +.019*band(.52,.83,vnoise(p*13.)));
  }
  float shelfH = bedded + rocky*.68 + slabTilt*1.6 - 0.225 * crack+rubble;

  // Stepped limestone canyon escarpment drop-off (+x)
  float drop = band(-1.2, 17.5, edgeDist);
  float cliffStrata = mix(drop, terraceStep(drop * 7.0, 1.0, 0.19) / 7.0, 0.72);
  float canyonFloor = -16.0 + 3.4 * fbm(p * 0.030 + 8.2) + 2.4 * ridge2(p * 0.068);
  float h = mix(shelfH, canyonFloor, sat(cliffStrata));

  // Distant monumental stratified limestone mesas carved by vertical erosion gullies & talus aprons
  if(edgeDist>32. || p.y>110.){
    float spur=fbm(p*vec2(.012,.025)+6.3);
    float recess=fbm(p*.084);
    float d=max(edgeDist-122.,p.y-210.)+85.*(spur-.5)+12.*(recess-.5);
    float ribs=ridge2(p*vec2(.21,.27));
    d+=2.1*(ribs-.5)+4.5*(ridge2(p*.079)-.5);
    float promontory=1.-band(6.,28.,abs(p.y-81.+6.*(spur-.5)));
    float breach=1.-band(1.,32.,abs(p.y-128.));
    d+=promontory*21.-breach*26.;
    float joint=p.y+4.2*fbm(p*.17);
    float cleft=1.-band(.8,7.,abs(joint-83.));
    float bay=1.-band(2.,12.,abs(joint-66.));
    d-=12.*cleft+9.*bay;
    float block=fbm(p*vec2(.23,.14)+1.2);
    d+=5.6*(block-.5);
    float cap=.30*band(-25.,9.,d)+.23*band(-12.,-7.,d)+.12*band(-3.,-.6,d)
        +.25*band(1.4,7.5,d)+.1*band(12.,14.,d);
    float fault=fbm(p*.013+19.);
    float back=band(155.,340.,length(p));
    h+=band(-65.,15.,d)*(13.+8.*fault)+cap*(4.+23.*fault+4.*recess+1.4*ribs+promontory*13.-breach*12.-8.*bay-6.*cleft+7.*(block-.5))
      +back*(8.+54.*fbm(p*.009+7.));
  }
  return h;
}

// Crisp sun-baked karst limestone, fractured clints, stony terra rossa scree & dry garrigue scrub
vec3 terrainMaterial(vec3 p, vec3 N, float footprint, out float rough) {
  vec2 q = p.xz;
  float f1 = fbm(q * 0.16 + 2.3);
  float f2 = fbm(q * 0.88 - 4.1);
  float grain = fbm(q * 4.2 + vec2(p.y * 1.3, -p.y * 0.9));
  float fineFade = 1.0 - band(0.03, 0.30, footprint);
  float microGrit = fbm(q * 15.0 + 3.7);
  float microPit = ridge2(q * 9.5 - 2.1);

  float strata = sin(p.y * 3.8 + 2.4 * f1 + 0.8 * f2) * 0.5 + 0.5;
  float strataFine = fbm(vec2(q.x * 0.14 + q.y * 0.12, p.y * 4.8));

  // Warm sun-bleached ivory/buff sedimentary limestone with weathered cool-gray karst patina
  vec3 limeIvory = vec3(0.80, 0.74, 0.61);
  vec3 limeOchre = vec3(0.62, 0.50, 0.35);
  vec3 limePatina = vec3(0.45, 0.43, 0.40);
  vec3 lime = mix(limeOchre, limeIvory, strata);
  lime = mix(lime, limePatina, band(0.44, 0.80, strataFine) * 0.50);
  lime *= 0.80 + 0.32 * grain + 0.58 * (microGrit - 0.5) * fineFade;

  // Eroded vertical cliff streaks & horizontal sedimentary bedding overhangs
  float steep = 1.0 - band(0.54, 0.90, N.y);
  float bedSeam = exp(-abs(fract(p.y / 1.35 + 0.10 * f1) - 0.5) * 22.0) * steep;
  float verticalWash = band(0.38, 0.78, fbm(vec2(q.x * 0.18 + q.y * 0.22, p.y * 0.045))) * steep;
  lime = mix(lime, vec3(0.34, 0.29, 0.24), verticalWash * 0.44);
  lime *= 1.0 - 0.48 * bedSeam;

  // Angular Voronoi karst clint slabs with crisp weathered bevel highlight & dark soil fissures
  float flatMask = band(0.72, 0.94, N.y);
  vec2 warpQ = q * 0.34 + 0.90 * vec2(fbm(q * 0.21 + 1.3), fbm(q * 0.21 - 4.7));
  vec2 slab = voronoiSlab(warpQ);
  float karstExpose = band(0.26, 0.72, fbm(q * 0.09 + 6.1));
  float jointSoil = (1.0 - band(0.01, 0.095, slab.x)) * flatMask * karstExpose;
  float slabRim = band(0.06, 0.14, slab.x) * (1.0 - band(0.14, 0.26, slab.x)) * flatMask * karstExpose;
  lime = mix(lime, limeIvory * 1.08, slabRim * 0.35);

  // Stony terra rossa calcareous soil & crisp fractured gravel scree (multi-scale grit, zero blotches!)
  float soilMask = band(0.36, 0.72, f1 + 0.24 * (f2 - 0.5) + 0.28 * (1.0 - karstExpose)) * flatMask;
  vec3 terraRossa = mix(vec3(0.17, 0.08, 0.038), vec3(0.39, 0.22, 0.11), 0.55 * grain + 0.45 * microGrit);
  // Crisp small angular limestone gravel & grit shards embedded in soil
  float gravel = band(0.62, 0.84, microPit * microGrit) * fineFade;
  float finePebble = band(0.66, 0.86, vnoise(q * 19.0 + 3.1) * vnoise(q * 37.0 - 5.4)) * fineFade;
  terraRossa = mix(terraRossa, limeIvory * 0.84, sat(gravel * 0.42 + finePebble * 0.60));

  // Crisp dry Mediterranean bunchgrass, wild thyme & silver-sage garrigue micro-tufts
  float scrubPatch = band(0.48, 0.74, fbm(q * 0.48 - vec2(5.2, 2.7))) * soilMask;
  float tuftMicro = band(0.42, 0.78, fbm(q * 5.8 + 1.9));
  vec3 dryGrass = mix(vec3(0.36, 0.30, 0.13), vec3(0.16, 0.22, 0.10), microGrit);
  vec3 sageBrush = vec3(0.22, 0.28, 0.19) * (0.72 + 0.48 * microGrit);
  vec3 scrubCol = mix(dryGrass, sageBrush, band(0.42, 0.74, fbm(q * 1.6 + 8.0)));

  // Crusty golden-ochre & pale sage rock lichen on exposed clint slabs
  float lichen = band(0.68, 0.88, fbm(q * 1.6 + 12.1)) * flatMask * (1.0 - soilMask);
  lime = mix(lime, vec3(0.58, 0.54, 0.31), lichen * 0.40);

  vec3 col = mix(lime, terraRossa, sat(soilMask * 0.96 + jointSoil * 0.86));
  col = mix(col, scrubCol, scrubPatch * (0.45 + 0.55 * tuftMicro) * 0.82);
  col *= 1.0 - 0.68 * (1.0 - band(0.0, 0.075, slab.x)) * flatMask * karstExpose;

  rough = mix(0.78, 0.95, sat(soilMask + scrubPatch));
  return col;
}

// Mediterranean high-plateau sky with wispy sunlit cirrus (exact 3.0s loop)
vec3 skyColor(vec3 v, vec3 sun, float tauPhase, int lightMode) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = lightMode == 3 ? vec3(0.07, 0.16, 0.38) : vec3(.026,.115,.235);
  vec3 horizon = lightMode == 3 ? vec3(0.94, 0.68, 0.40) : vec3(.89,.86,.81);
  if (lightMode == 2) {
    zenith = vec3(0.06, 0.15, 0.38);
    horizon = vec3(0.90, 0.68, 0.44);
  }
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.185));
  c += vec3(0.78, 0.46, 0.18) * pow(s, 5.2) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.085);
  float age=fract(tauPhase/TAU);
  vec2 transport=vec2(.162,.055);
  vec2 drift=-age*transport;
  vec2 cq = ROT2 * q * vec2(.87, 1.39) + vec2(14.0, 6.0) + drift;
  float cloud = 0.56 * fbm(cq * 0.68) + 0.30 * fbm(cq * 2.1 + 3.7) + 0.14 * vnoise(cq * 6.5);
  float cLit = 0.56 * fbm((cq + sun.xz * 0.10) * 0.68) + 0.30 * fbm((cq + sun.xz * 0.10) * 2.1 + 3.7);
  vec2 next=cq+transport;
  float successor=.56*fbm(next*.68)+.30*fbm(next*2.1+3.7)+.14*vnoise(next*6.5);
  cloud=mix(cloud,successor,band(0.,1.,age));
  cLit=mix(cLit,.56*fbm((next+sun.xz*.1)*.68)+.30*fbm((next+sun.xz*.1)*2.1+3.7),band(0.,1.,age));
  float veil = band(0.55, 0.738, cloud+.17*(fbm((cq-drift)*9.)-.5)) * band(0.02, 0.22, y);
  float lit = sat(0.52 + 1.65 * (cloud - cLit) + 0.35 * s * s);
  vec3 cDark = lightMode == 3 ? vec3(0.58, 0.46, 0.42) : vec3(0.45, 0.53, 0.67);
  vec3 cLight = lightMode == 3 ? vec3(1.24, 0.90, 0.56) : vec3(1.18, 1.10, 0.96);
  c = mix(c, mix(cDark, cLight, lit), veil * 0.89);

  c += vec3(0.46, 0.29, 0.13) * pow(s, 28.0) + vec3(1.85, 1.45, 0.98) * band(0.99945, 0.99992, s);
  if (lightMode == 1) {
    float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = vec3(g);
  }
  return c;
}

// --- Hemi-Octahedral Mapping (Cigolle et al. 2014, JCGT) ---
vec2 hemiOctEncode(vec3 d) {
  d.y = max(d.y, 0.0);
  vec3 p = d / (abs(d.x) + abs(d.y) + abs(d.z) + 1e-6);
  return vec2(p.x + p.z, p.x - p.z) * 0.5 + 0.5;
}
vec3 hemiOctDecode(vec2 u) {
  vec2 e = u * 2.0 - 1.0;
  vec2 xz = vec2(e.x + e.y, e.x - e.y) * 0.5;
  float y = max(0.0, 1.0 - abs(xz.x) - abs(xz.y));
  return normalize(vec3(xz.x, y, xz.y));
}

// --- Shared Deterministic Juniper Phenotype ---
struct JuniperSpec {
  vec3 root;
  vec3 center;
  float h;
  float crownR;
  float yaw;
  vec2 lean;
  float age;
  float seed;
  vec3 leafTint;
};

bool getJuniper(vec2 id, out JuniperSpec sp) {
  vec2 rand = hash22(id + vec2(17.3, 9.1));
  float seed = hash12(id + vec2(41.7, 23.5));
  vec2 root = (id + 0.17 + 0.66 * rand) * CELL;

  bool isHeroLeft = (abs(id.x + 1.0) < 0.2 && abs(id.y - 1.0) < 0.2);
  bool isHeroRight = (abs(id.x - 1.0) < 0.2 && abs(id.y - 2.0) < 0.2);
  if (isHeroLeft) {
    root = vec2(-6.0, 11.4);
    seed = 0.89;
    rand = vec2(0.32, 0.71);
  } else if (isHeroRight) {
    root = vec2(8.1, 16.2);
    seed = 0.74;
    rand = vec2(0.68, 0.435);
  }

  if (length(root - EYE.xz) < 6.8 || length(root - REV_EYE.xz) < 6.5 || length(root - CLOSE_EYE.xz) < 4.5)
    return false;

  float edge = root.x - shelfLipX(root.y);
  if (edge > 0.2) return false;
  if (root.y < -18.0 || root.y > 152.0 || root.x < -78.0) return false;

  float grove = fbm(root * 0.040 + vec2(4.2, 1.9));
  float prob = (0.065 + 0.72 * band(0.405, 0.65, grove)) * (1.0-band(-2.5,0.6,edge));
  if (!isHeroLeft && !isHeroRight && hash12(id + vec2(83.1, 14.9)) > prob)
    return false;

  // A bare strip beneath the mature tree where soil thins at the lip.
  if(!isHeroRight && !isHeroLeft && root.y>16. && root.y<36. && root.x>8. && root.x<15.5)return false;
  float baseY = height(root);
  float age = isHeroLeft ? 0.94 : (isHeroRight ? 0.82 : sat(seed * 1.15 - 0.08));
  float h = isHeroLeft ? 5.9 : (isHeroRight ? 6.2 : (1.35 + 4.8 * sq(seed)*(.55+.45*(1.-band(-10.,-1.,edge)))));
  float crownR = h * (0.42 + 0.33 * rand.x + .11*(1.-age));

  sp.root = vec3(root.x, baseY, root.y);
  sp.h = h;
  sp.crownR = crownR;
  sp.center = sp.root + vec3(0.0, h * 0.56, 0.0);
  sp.yaw = rand.y * TAU;
  sp.lean = vec2((0.13 + 0.64 * age)*(isHeroRight?1.:.27+.66*rand.x), (rand.x - 0.5) * 0.30);
  sp.age = age;
  sp.seed = seed;

  vec3 cSage = vec3(0.11, 0.18, 0.11);
  vec3 cOlive = vec3(0.088, 0.145, 0.062);
  vec3 cGlauc = vec3(0.092, 0.17, 0.15);
  sp.leafTint = mix(mix(cOlive, cSage, rand.x), cGlauc, band(0.52, 0.92, seed) * 0.54);
  return true;
}

vec3 toLocal(vec3 p, JuniperSpec sp) {
  vec3 d = p - sp.center;
  float c = cos(sp.yaw), s = sin(sp.yaw);
  return vec3(c * d.x + s * d.z, d.y, -s * d.x + c * d.z);
}
vec3 dirToLocal(vec3 v, JuniperSpec sp) {
  float c = cos(sp.yaw), s = sin(sp.yaw);
  return vec3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}
vec3 dirToWorld(vec3 v, JuniperSpec sp) {
  float c = cos(sp.yaw), s = sin(sp.yaw);
  return vec3(c * v.x - s * v.z, v.y, s * v.x + c * v.z);
}

// 11 ragged wind-sculpted juniper bough-spray clusters (shared identically by volumetric reference & octahedral synthesis)
void juniperPad(int idx, JuniperSpec sp, float tauPhase, out vec3 padPos, out vec3 padRad) {
  int parent=idx%11;
  float fi = float(parent);
  float u = (fi + 0.25) / 11.0;
  float ang = fi * 2.39996 + sp.seed * TAU;
  float sway = (0.067*sin(tauPhase-sp.root.x*.39+sp.root.z*.18+fi*.12)+.024*sin(2.*tauPhase+ang));
  float swayZ = 0.035 * cos(tauPhase + sp.root.x * 0.13 - sp.root.z * 0.17 + fi * 0.95);
  float h1 = hash12(vec2(sp.seed * 37.0, fi + 1.0));
  float h2 = hash12(vec2(fi + 4.0, sp.seed * 29.0));
  float h3 = hash12(vec2(sp.seed * 19.0, fi + 7.0));
  float radial = sp.crownR * (0.65 - 0.39 * u) * (0.68 + 0.46 * h1);
  float py = mix(-0.34+.21*sp.age, 0.45, u) * sp.h + (h2 - 0.5) * 0.13 * sp.h;
  vec2 leanOff = sp.lean * (py + sp.h * 0.56) * 0.69;
  padPos = vec3(cos(ang) * radial + leanOff.x + sway * (0.45 + u),
                py,
                sin(ang) * radial + leanOff.y + swayZ * (0.45 + u));
  // Irregular wind-sheared tufted bough sprays (smaller, more asymmetric, never smooth pillows)
  float rw = sp.crownR * (0.38 - 0.08 * u) * (0.63 + 0.61 * h2);
  float damage=band(.49,.87,sp.age)*band(.31,.92,cos(ang+sp.seed*7.));
  rw*=1.075-.29*damage;
  float rh = rw * (.22+.13*h3 + .51*(1.0 - sp.age));
  padRad = vec3(rw, rh, rw * (0.76 + 0.38 * h3));
  if(idx>=11){
    vec2 fork=hash22(vec2(float(idx),sp.seed*112.));
    float az=ang+mix(-1.55,1.55,fork.x)+(idx>21?2.5:0.);
    padPos+=rw*vec3(.73*cos(az),.46*(fork.y-.33),.71*sin(az));
    padRad*=vec3(.38+.35*fork.y,.5+fork.x*.46,.56);
  }
}

// Gnarled twisted woody skeleton: 2 gripping surface roots + crooked trunk + 4 structural boughs + silver jin deadwood
void juniperLimbSeg(int idx, JuniperSpec sp, out vec3 a, out vec3 b, out float r0, out float r1, out bool isJin) {
  float baseLocalY = -sp.h * 0.56;
  vec3 foot = vec3(0.0, baseLocalY - 0.25, 0.0);
  vec3 collar = vec3(sp.lean.x * sp.h * 0.05, baseLocalY + 0.28, sp.lean.y * sp.h * 0.05);
  vec3 knee = vec3(sp.lean.x * sp.h * (.13+.15*cos(sp.seed*23.)) + sin(sp.seed * 12.0) * .048*sp.h, -sp.h * 0.22, sp.lean.y * sp.h * 0.18);
  vec3 fork = vec3(sp.lean.x * sp.h * 0.49, sp.h * 0.12, sp.lean.y * sp.h * 0.40);
  vec3 top = vec3(sp.lean.x * sp.h * 0.58, sp.h * 0.34, sp.lean.y * sp.h * 0.54);
  float tr = (0.084 + 0.17 * sp.age) * (sp.h / 4.6);
  isJin = false;
  // Two intergrown, spiralling live veins share the root collar.
  if(idx>=43&&idx<65){
    vec3 rad;
    juniperPad((idx-43)%11,sp,TAU*fract(uTime/3.),a,rad);
    juniperPad(idx-32,sp,TAU*fract(uTime/3.),b,rad);
    r0=tr*.082;r1=tr*.012;return;
  }
  if((idx>=30&&idx<43) || idx==0 || idx==1 || idx==2){
    int k=idx<3?idx:idx-27;
    int part=k%8;
    float signV=k<8?1.:-1.;
    for(int end=0;end<2;end++){
      float t=float(part+end)/8.;
      vec3 center=t<.375?mix(foot,knee,t/.375):
        (t<.75?mix(knee,fork,(t-.375)/.375):mix(fork,top,(t-.75)/.25));
      float turn=sp.seed*17.+t*(4.+sp.age*3.);
      float r=tr*(1.15-.99*t);
      center+=r*vec3(cos(turn),0.,sin(turn))*(.51*signV+.42*sin(9.*t+sp.seed*15.));
      if(end==0){a=center;r0=r*(k<8?.95:.74);}
      else{b=center;r1=r*(k<8?.95:.74);}
    }
    vec3 axis=normalize(b-a);
    a-=axis*r0*.26;b+=axis*r1*.26;
    return;
  }
  if(idx>=8){
    int seg=idx>=65?idx-65:idx-8;
    int j=seg/2;
    vec3 tip,rad;
    juniperPad(j,sp,TAU*fract(uTime/3.),tip,rad);
    float w=clamp((tip.y/sp.h+.135)*2.0,0.,.99);
    vec3 stem=w<.65?mix(knee,fork,w/.65):mix(fork,top,(w-.65)/.35);
    vec3 elbow=mix(stem,tip,.55)+vec3(.24,-.21,.26)*sin(4.1*float(j)+sp.seed);
    vec3 origin=seg%2==0?stem:elbow;
    vec3 end=seg%2==0?elbow:tip;
    vec3 crook=mix(origin,end,.48)+length(end-origin)*.098*vec3(sin(8.*float(seg)+sp.seed),cos(2.5*float(seg)),sin(float(seg)*5.));
    a=idx>=65?crook:origin;b=idx>=65?end:crook;
    float r=tr*(seg%2==0?.315:.16)*(1.-.58*w);
    float thin=seg%2==0?.52:.16;
    r0=r*(idx>=65?.73:1.);
    r1=r*(idx>=65?thin:.74);
    return;
  }
  if (idx == 0) {
    a = foot; b = knee; r0 = tr * 1.55; r1 = tr * 0.90;
  } else if (idx == 1) {
    a = knee; b = fork; r0 = tr * 0.90; r1 = tr * 0.54;
  } else if (idx == 2) {
    a = fork; b = top; r0 = tr * 0.52; r1 = tr * 0.18;
  } else if (idx == 3) {
    // Crooked two-part gnarled structural limb curving organically into lower foliage clusters (never a stiff stick!)
    float ang = sp.seed * TAU + 0.55;
    a = knee;
    b = knee + vec3(cos(ang) * sp.crownR * 0.34, sp.h * 0.14, sin(ang) * sp.crownR * 0.34);
    r0 = tr * 0.37; r1 = tr * 0.032; isJin = sp.age>.55;
  } else if (idx == 4) {
    float ang = sp.seed * TAU + 2.75;
    a = mix(knee, fork, 0.58);
    b = a + vec3(cos(ang) * sp.crownR * 0.38, sp.h * 0.12, sin(ang) * sp.crownR * 0.38);
    r0 = tr * 0.30; r1 = tr * 0.025;
  } else if (idx == 5) {
    // Exposed gnarled surface root buttress gripping the limestone shelf!
    float ang = sp.seed * TAU + 1.4;
    a = collar;
    b = vec3(cos(ang) * tr * 3.8, baseLocalY - 0.37, sin(ang) * tr * 3.8);
    r0 = tr * 0.72; r1 = tr * 0.26;
  } else if (idx == 6) {
    float ang = sp.seed * TAU + 3.9;
    a = collar;
    b = vec3(cos(ang) * tr * 3.4, baseLocalY - 0.37, sin(ang) * tr * 3.4);
    r0 = tr * 0.64; r1 = tr * 0.22;
  } else {
    // Silver bleached deadwood "jin" snag limb tucked naturally into upper crown
    float ang = sp.seed * TAU + 4.45;
    a = mix(knee, fork, 0.76);
    b = a + vec3(cos(ang) * sp.crownR * 0.42, sp.h * 0.18, sin(ang) * sp.crownR * 0.42);
    r0 = tr * 0.22; r1 = tr * 0.04;
    isJin = true;
  }
}

// Shared botanical juniper scale-needle tuft density field (ragged airy conifer sprays, never smooth cushions!)
float evalJuniperSprayField(vec3 p3, vec3 rEll, int padIdx, JuniperSpec sp, out float c1, out float c2, out float c3) {
  float az = atan(rEll.z, rEll.x);
  // Multi-lobed botanical spray fingers radiating from bough center
  float lobes = 0.5 + 0.5 * cos(az * 6.0 + sp.seed * 19.0 + float(padIdx) * 2.3 + rEll.y * 2.8)
              + 0.35 * sin(az * 11.0 - float(padIdx) * 3.1 + rEll.y * 4.2);
  // Domain-warp slightly so clusters feel organic and wind-combed
  vec3 wp = p3 + vec3(0.073 * sin(p3.y * 5.0 + sp.seed * 11.0), 0.0, 0.065 * cos(p3.x * 4.5));
  c1 = vnoise3(wp * 3.8 + sp.seed * 17.0);
  c2 = vnoise3(wp * 10.4 - sp.seed * 9.0);
  c3 = vnoise3(p3 * vec3(56.,24.,56.) + sp.seed * 23.0);
  float r2 = dot(rEll, rEll);
  // Carve real sky-peeking needle notches and ragged scale-needle tufts!
  return 0.90 - r2 - 0.42 * (1.0 - sat(lobes * 0.85))
         + (c1 - 0.48) * 1.18 + (c2 - 0.50) * 0.82 + (c3 - 0.50) * 0.53;
}

// --- Procedural Single Octahedral View Synthesizer ---
struct TreeHit {
  bool hit;
  float t;
  vec3 norm;
  vec3 albedo;
  float ao;
  int matId;
  bool isRef;
  vec3 octWeights;
  vec2 octCell;
  float parallax;
};

// Continuous fluted bole. Distances are measured in horizontal sections.
vec3 bole(vec3 p,JuniperSpec sp){
 float h=sp.h;
 float y=p.y/h+.56;
 vec2 knee=vec2(sp.lean.x*(.13+.15*cos(sp.seed*23.))+sin(sp.seed*12.)*.048,sp.lean.y*.18);
 vec2 fork=sp.lean*vec2(.49,.40);
 vec2 top=sp.lean*vec2(.58,.54);
 float a=y-.34,b=y-.68;
 vec2 first=knee/.34,second=(fork-knee)/.34;
 vec2 center=first*y+(second-first)*(.5*(a+sqrt(a*a+.003)))+((top-fork)/.22-second)*(.5*(b+sqrt(b*b+.001)));
 float tr=(.084+.17*sp.age)*h/4.6;
 float radius=tr*(1.08-1.02*y+.62*exp(-max(y,0.)*17.));
 float twist=sp.seed*17.+y*8.+.46*sin(y*16.);
 vec2 q=p.xz-center*h-radius*.39*vec2(sin(y*12.),cos(y*14.));
 float angle=atan(q.y,q.x+.00001)-twist;
 float flute=.16*sin(3.*angle)+.084*sin(5.*angle+2.*y)+.05*sin(9.*angle-y*6.);
 float d=length(q)-radius*(1.+flute+.044*sin(angle*17.+y*15.)+.024*sin(angle*23.-y*24.));
 return vec3(max(d,max(-p.y-.56*h-.32,p.y-.35*h)),angle,y);
}
void trunkRay(vec3 o,vec3 v,JuniperSpec sp,inout TreeHit hit){
 float t=max(.05,-dot(o,v)-sp.h*.85);
 for(int j=0;j<82;j++){
  if(t>=hit.t||t>-dot(o,v)+sp.h*.86)return;
  vec3 p=o+t*v;
  vec3 f=bole(p,sp);
  if(f.x<.0018){
   vec2 e=vec2(.003,0.);
   vec3 n=normalize(vec3(bole(p+e.xyy,sp).x,bole(p+e.yxy,sp).x,bole(p+e.yyx,sp).x)-f.x);
   float a=f.y+.18*sin(13.*f.z+sp.seed);
   vec3 grain=vec3(cos(a),sin(a),p.y*.39)*10.;
   grain.xy+=.65*vnoise3(grain);
   float g=.45*vnoise3(grain)+.3*vnoise3(grain*3.8)+.14*vnoise3(grain*10.)+.11*vnoise3(p*31.);
   g+=.12*(vnoise3(p*vec3(18.,5.,18.))-.5);
   float split=band(.52,.68,g);
   hit.t=t;hit.hit=true;hit.matId=1;hit.isRef=true;
   hit.norm=dirToWorld(normalize(n+cross(n,vec3(0,1,0))*(g-.5)*1.65),sp);
   hit.albedo=mix(vec3(.108,.048,.024),vec3(.49,.35,.234),band(.25,.59,g));
   hit.albedo=mix(hit.albedo,vec3(.43,.38,.31)*(.56+g),band(.28,.62,sin(a*3.+.9)+.52*split));
   float peel=vnoise3(grain*vec3(5.,5.,1.5));
   hit.albedo*=(.62+.65*peel)*(.45+.55*band(.21,.52,g));
   hit.ao=(.54+.43*g)*(.45+.55*band(0.,.115,f.z));return;
  }
  t+=f.x*.46;
 }
}
struct OctSample {
  float alpha;
  float depth;
  vec3 nLocal;
  vec3 albedo;
  float ao;
  int matId;
};

OctSample evalOctahedralView(vec2 st, vec3 T, vec3 B, vec3 V, JuniperSpec sp, float tauPhase, float pxFootprint) {
  OctSample res;
  res.alpha = 0.0;
  res.depth = -1e5;
  res.nLocal = V;
  res.albedo = vec3(0.0);
  res.ao = 1.0;
  res.matId = 2;

  float aa = max(0.025, pxFootprint * 1.05);

  // 1. Project gnarled trunk, surface root flares, limbs & silver deadwood jin onto capture plane (T, B)
  // Orthographic trunk depth in the same directional frame as the sprays.
  TreeHit solid;
  solid.hit=false;
  solid.t=sp.h*3.;
  float front=sp.h*1.45;
  trunkRay(T*st.x+B*st.y+V*front,-V,sp,solid);
  if(solid.hit){
    res.alpha=1.;
    res.depth=front-solid.t;
    res.nLocal=dirToLocal(solid.norm,sp);
    res.albedo=solid.albedo;
    res.ao=solid.ao;
    res.matId=1;
  }
  int limbCount = 87;
  for (int i = 3; i < 87; i++) {
    if(i>=30&&i<43)continue;
    if (i >= limbCount) break;
    vec3 a3, b3;
    float r0, r1;
    bool isJin;
    juniperLimbSeg(i, sp, a3, b3, r0, r1, isJin);

    vec2 a2 = vec2(dot(a3, T), dot(a3, B));
    vec2 b2 = vec2(dot(b3, T), dot(b3, B));
    vec2 ab = b2 - a2;
    float ab2 = max(dot(ab, ab), 1e-5);
    float u = sat(dot(st - a2, ab) / ab2);
    vec2 closest = a2 + ab * u;
    vec2 diff = st - closest;
    float r = mix(r0, r1, u);
    float twist = 0.054 * r * sin(u * 13.0 + sp.seed * 20.0 + float(i) * 3.1);
    float d2 = length(diff) - (r + twist);
    float cov = 1.-smoothstep(-aa * 0.65, aa * 0.65, d2);
    if (cov > 0.02) {
      float zCenter = mix(dot(a3, V), dot(b3, V), u);
      float radialFrac = sat(length(diff) / max(r, 0.01));
      float zCap = r * sqrt(max(0.0, 1.0 - radialFrac * radialFrac));
      float zHit = zCenter + zCap;
      if (zHit > res.depth) {
        vec2 perp = length(diff) > 1e-4 ? diff / length(diff) : vec2(1.0, 0.0);
        vec3 nCyl = normalize(T * (perp.x * radialFrac) + B * (perp.y * radialFrac) + V * sqrt(max(0.04, 1.0 - radialFrac * radialFrac)));
        float shred = 0.6 * vnoise(vec2(u * 18.0 + sp.seed * 7.0, radialFrac * 6.0)) + 0.4 * vnoise(vec2(u * 38.0, radialFrac * 14.0));
        vec3 barkC = mix(vec3(.093,.047,.025),vec3(.37,.28,.19),shred);
        vec3 jinC = vec3(0.62, 0.58, 0.51) * (0.80 + 0.28 * shred);
        res.alpha = max(res.alpha, cov);
        res.depth = zHit;
        res.nLocal = nCyl;
        res.albedo = isJin ? jinC : barkC;
        res.ao = mix(0.42, 0.90, u * 0.5 + 0.5);
        res.matId = 1;
      }
    }
  }

  // 2. Project 11 ragged juniper scale-needle spray clusters onto capture plane (T, B)
  for (int i = 0; i < 33; i++) {
    vec3 pPos, pRad;
    juniperPad(i, sp, tauPhase, pPos, pRad);
    vec2 c2 = vec2(dot(pPos, T), dot(pPos, B));
    float extT = length(pRad * T);
    float extB = length(pRad * B);
    float extV = length(pRad * V);
    vec2 rel = (st - c2) / max(vec2(extT, extB), vec2(0.06));
    float r2 = dot(rel, rel);
    if (r2 > 1.75) continue;

    float zSphere = sqrt(max(0.0, 1.0 - min(r2, 0.999)));
    // Evaluate front and mid interior chord points so octahedral view synthesis matches 3D volumetric chord peak!
    vec3 p3Front = pPos + T * (st.x - c2.x) + B * (st.y - c2.y) + V * (0.48 * zSphere * extV);
    vec3 p3Mid   = pPos + T * (st.x - c2.x) + B * (st.y - c2.y) - V * (0.10 * zSphere * extV);
    float c1, c2n, c3, m1, m2n, m3;
    float dFront = evalJuniperSprayField(p3Front-pPos, (p3Front - pPos) / pRad, i, sp, c1, c2n, c3);
    float dMid   = evalJuniperSprayField(p3Mid-pPos,   (p3Mid   - pPos) / pRad, i, sp, m1, m2n, m3);
    bool useFront = (dFront >= dMid);
    float dens = useFront ? dFront : dMid;
    vec3 p3Approx = useFront ? p3Front : p3Mid;
    if (!useFront) { c1 = m1; c2n = m2n; c3 = m3; }
    float invExt = 1.0 / max(min(extT, extB), 0.14);
    float edgeW = max(0.055, aa * 1.3 * invExt);
    float cov = smoothstep(0.19 - edgeW, 0.19 + edgeW, dens);
    if (cov > 0.02) {
      float zHit = dot(pPos, V) + (zSphere * 0.84 + 0.36 * (c1 - 0.40) + 0.20 * (c2n - 0.5)) * extV;
      if (zHit > res.depth || res.alpha < 0.35) {
        vec3 gN = normalize(T * (rel.x / max(extT, 0.1)) + B * (rel.y / max(extB, 0.1)) + V * (zSphere / max(extV, 0.1)));
        vec3 bump = vec3(c2n - 0.5, c3 - 0.42, vnoise3((p3Approx-pPos) * 11.5 + 13.7) - 0.5);
        vec3 nF = normalize(gN + 1.55 * bump);
        float topFrac = sat(pPos.y / max(sp.h * 0.5, 0.5) * 0.5 + 0.5);
        float outerFrac = sat(0.30 + 0.70 * zSphere);
        vec3 padCol = sp.leafTint * (0.42 + 0.78 * c1 + 0.38 * c2n + 0.24 * c3);
        padCol = mix(padCol * vec3(0.70, 0.84, 0.96), padCol * vec3(1.38, 1.26, 0.80), sat(nF.y * 0.55 + 0.42) * (0.35 + 0.65 * topFrac));

        res.alpha = max(res.alpha, cov);
        res.depth = zHit;
        res.nLocal = nF;
        res.albedo = padCol;
        res.ao = sat(0.20 + 0.80 * (0.55 * outerFrac + 0.45 * topFrac) * (0.55 + 0.45 * c1));
        res.matId = 2;
      }
    }
  }
  return res;
}

// --- Ray vs Hemi-Octahedral Impostor with Parallax-Aware Proxy Depth ---
void intersectJuniperOctahedral(vec3 o, vec3 v, JuniperSpec sp, float tauPhase, float pxScale, inout TreeHit best) {
  vec3 oL = toLocal(o, sp);
  vec3 vL = dirToLocal(v, sp);

  float bR = max(sp.crownR * 1.65, sp.h * 0.74);
  float b = dot(oL, vL);
  float c = dot(oL, oL) - bR * bR;
  float disc = b * b - c;
  if (disc <= 0.0) return;
  float sDisc = sqrt(disc);
  float tNear = max(0.05, -b - sDisc);
  if (tNear >= best.t) return;

  // Per-instance camera view direction in tree-local space
  vec3 viewLocal = normalize(oL);
  vec2 octUV = hemiOctEncode(viewLocal);
  float gMax = float(OCT_GRID - 1);
  vec2 g = clamp(octUV * gMax, vec2(0.0), vec2(gMax - 1e-4));
  vec2 i0 = floor(g);
  vec2 f = g - i0;

  vec2 c0, c1, c2;
  vec3 w;
  if (f.x + f.y <= 1.0) {
    c0 = i0;
    c1 = i0 + vec2(1.0, 0.0);
    c2 = i0 + vec2(0.0, 1.0);
    w = vec3(1.0 - f.x - f.y, f.x, f.y);
  } else {
    c0 = i0 + vec2(1.0, 1.0);
    c1 = i0 + vec2(0.0, 1.0);
    c2 = i0 + vec2(1.0, 0.0);
    w = vec3(f.x + f.y - 1.0, 1.0 - f.x, 1.0 - f.y);
  }

  float pxFoot = max(0.012, tNear * pxScale);
  // Store per-vertex octahedral view results so we can apply depth-consistent view weighting!
  float vAlpha[3];
  float vHitT[3];
  vec3 vNorm[3];
  vec3 vAlb[3];
  float vAO[3];
  float vMat[3];
  float vPar[3];
  float tMinHit = 1e9;

  for (int k = 0; k < 3; k++) {
    vAlpha[k] = 0.0;
    vHitT[k] = 1e9;
    vNorm[k] = vec3(0.0, 1.0, 0.0);
    vAlb[k] = vec3(0.0);
    vAO[k] = 1.0;
    vMat[k] = 2.0;
    vPar[k] = 0.0;

    float wk = (k == 0) ? w.x : (k == 1 ? w.y : w.z);
    if (wk < 0.01) continue;
    vec2 ck = (k == 0) ? c0 : (k == 1 ? c1 : c2);
    vec3 Vk = hemiOctDecode(ck / gMax);
    vec3 upRef = abs(Vk.y) > 0.96 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 Tk = normalize(cross(upRef, Vk));
    vec3 Bk = cross(Vk, Tk);

    float denom = dot(vL, Vk);
    if (denom > -0.14) denom = -0.14;
    float tPlane = -dot(oL, Vk) / denom;
    vec3 hitP = oL + tPlane * vL;
    vec2 st0 = vec2(dot(hitP, Tk), dot(hitP, Bk));

    // Pass 1: Initial octahedral directional view synthesis
    OctSample s0 = evalOctahedralView(st0, Tk, Bk, Vk, sp, tauPhase, pxFoot);
    float zEst = s0.alpha > 0.05 ? clamp(s0.depth, -bR * 0.72, bR * 0.72) : 0.0;

    // Pass 2: Parallax-aware proxy depth reprojection along actual camera ray
    float dtPar = zEst / denom;
    vec3 hitP1 = hitP + dtPar * vL;
    vec2 st1 = vec2(dot(hitP1, Tk), dot(hitP1, Bk));
    float shiftMag = length(st1 - st0);
    OctSample s1 = evalOctahedralView(st1, Tk, Bk, Vk, sp, tauPhase, pxFoot);

    OctSample sUse = s0;
    if (s1.alpha >= s0.alpha * 0.55) sUse = s1;
    float zFinal = clamp(sUse.depth, -bR * 0.75, bR * 0.75);
    float tHitK = tPlane + zFinal / denom;

    if (sUse.alpha > 0.02 && tHitK > 0.05) {
      vAlpha[k] = wk * sUse.alpha;
      vHitT[k] = tHitK;
      vNorm[k] = sUse.nLocal;
      vAlb[k] = sUse.albedo;
      vAO[k] = sUse.ao;
      vMat[k] = float(sUse.matId);
      vPar[k] = shiftMag;
      tMinHit = min(tMinHit, tHitK);
    }
  }

  // View-weighted reproducible octahedral depth blending: suppress rear-layer mush when views disagree in depth!
  float alphaSum = 0.0;
  float wSum = 0.0;
  float tAccum = 0.0;
  vec3 nAccum = vec3(0.0);
  vec3 colAccum = vec3(0.0);
  float aoAccum = 0.0;
  float barkWeight = 0.0;
  float parAccum = 0.0;

  for (int k = 0; k < 3; k++) {
    if (vAlpha[k] <= 0.0) continue;
    alphaSum += vAlpha[k];
    float depthCoh = exp(-max(0.0, vHitT[k] - tMinHit) * 2.2);
    float contrib = vAlpha[k] * (0.12 + 0.88 * depthCoh);
    wSum += contrib;
    tAccum += contrib * vHitT[k];
    nAccum += contrib * vNorm[k];
    colAccum += contrib * vAlb[k];
    aoAccum += contrib * vAO[k];
    if (vMat[k] < 1.5) barkWeight += contrib;
    parAccum += contrib * vPar[k];
  }

  if (alphaSum > 0.42 && wSum > 1e-4) {
    float invW = 1.0 / wSum;
    float tFinal = tAccum * invW;
    if (tFinal < best.t && tFinal > 0.05) {
      best.hit = true;
      best.t = tFinal;
      best.norm = normalize(dirToWorld(nAccum * invW, sp));
      best.albedo = colAccum * invW;
      best.ao = aoAccum * invW;
      best.matId = barkWeight > wSum * 0.5 ? 1 : 2;
      best.isRef = false;
      best.octWeights = w;
      best.octCell = i0 / gMax;
      best.parallax = parAccum * invW;
    }
  }
}

// --- Near Volumetric Reference Tracer (true 3D limbs + fine multi-octave volumetric juniper sprays) ---
void intersectLimb3D(vec3 oL, vec3 vL, vec3 a, vec3 b, float r0, float r1, bool isJin, JuniperSpec sp, inout TreeHit best) {
  vec3 axis = b - a;
  float L = length(axis);
  if (L < 0.001) return;
  axis /= L;
  vec3 q = oL - a;
  float oy = dot(q, axis), dy = dot(vL, axis);
  vec3 ox = q - oy * axis, dx = vL - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float A = dot(dx, dx) - k * k * dy * dy;
  float B = dot(ox, dx) - k * dy * r;
  float C = dot(ox, ox) - r * r;
  float disc = B * B - A * C;
  if (disc <= 0.0 || abs(A) < 1e-6) return;
  float t = (-B - sqrt(disc)) / A;
  float y = oy + dy * t;
  if (t <= 0.05 || t >= best.t || y < -0.05 || y > L + 0.05) return;

  vec3 radial = normalize(ox + dx * t);
  vec3 core=oL+t*vL;
  float ang=atan(radial.z,radial.x+.0001)+.16*sin(core.y*8.);
  float weather=vnoise3(core*12.+sp.seed);
  ang+=.27*weather+.11*vnoise3(core*26.);
  float level=core.y;
  vec2 barkUV=vec2(ang*3.2+level*1.8+sin(level*3.)*.36,level*2.4);
  barkUV.x+=.31*vnoise(barkUV);
  float furrow = 0.52 * vnoise(barkUV * 2.8) + 0.30 * vnoise(barkUV * 8.2) + 0.18 * vnoise(barkUV * 19.0);
  vec3 tang = normalize(cross(axis, radial));
  float df = vnoise(barkUV * 2.8 + vec2(0.09, 0.0)) - vnoise(barkUV * 2.8 - vec2(0.09, 0.0));
  vec3 nL = normalize(radial - k * axis + tang * df * 2.8);

  vec3 barkC = mix(vec3(0.104, 0.056, 0.029), vec3(0.36, 0.27, 0.18), smoothstep(.2,.76,furrow));
  vec3 jinC = vec3(0.64, 0.60, 0.52) * (0.76 + 0.32 * furrow);

  best.hit = true;
  best.t = t;
  best.norm = normalize(dirToWorld(nL, sp));
  best.albedo = (isJin ? jinC : barkC)*(.54+.66*weather+.24*vnoise3(core*67.));
  best.ao = 0.38 + 0.62 * furrow;
  best.matId = 1;
  best.isRef = true;
  best.octWeights = vec3(1.0);
  best.octCell = vec2(0.0);
  best.parallax = 0.0;
}

void intersectJuniperVolumetric(vec3 o, vec3 v, JuniperSpec sp, float tauPhase, bool shadowOnly, inout TreeHit best) {
  vec3 oL = toLocal(o, sp);
  vec3 vL = dirToLocal(v, sp);

  float bR = max(sp.crownR * 1.65, sp.h * 0.76);
  float b = dot(oL, vL);
  float c = dot(oL, oL) - bR * bR;
  float disc = b * b - c;
  if (disc <= 0.0) return;
  float sDisc = sqrt(disc);
  if (max(0.05, -b - sDisc) >= best.t) return;

  trunkRay(oL,vL,sp,best);
  for (int i = 3; i < 87; i++) {
    if(i>=30&&i<43)continue;
    vec3 a, bP;
    float r0, r1;
    bool isJin;
    juniperLimbSeg(i, sp, a, bP, r0, r1, isJin);
    intersectLimb3D(oL, vL, a, bP, r0, r1, isJin, sp, best);
  }

  for (int i = 0; i < 33; i++) {
    vec3 pPos, pRad;
    juniperPad(i, sp, tauPhase, pPos, pRad);
    vec3 qO = (oL - pPos) / pRad;
    vec3 qV = vL / pRad;
    float qa = dot(qV, qV);
    float qb = dot(qO, qV);
    float qd = qb * qb - qa * (dot(qO, qO) - 1.12);
    if (qd <= 0.0) continue;
    float mid = -qb / qa;
    float hs = sqrt(qd) / qa;
    float t0 = max(0.05, mid - hs);
    float t1 = min(best.t, mid + hs);
    if (t1 <= t0) continue;

    int steps = shadowOnly ? 7 : 24;
    float dt = (mid + hs - t0) / float(steps);
    float at = t0 + 0.35 * dt;
    for (int j = 0; j < 24; j++) {
      if (j >= steps || at >= t1) break;
      vec3 rEll = qO + at * qV;
      vec3 p3 = oL + at * vL - pPos;
      float c1, c2, c3;
      float density = evalJuniperSprayField(p3, rEll, i, sp, c1, c2, c3);
      if (density > 0.46) {
        if (!shadowOnly) {
          // Finite-difference needle-spray normal for crisp sunlit botanical facets!
          float eps = .023;
          float d1, d2, d3;
          float gx = evalJuniperSprayField(p3 + vec3(eps, 0.0, 0.0), (p3 + vec3(eps, 0.0, 0.0)) / pRad, i, sp, d1, d2, d3) - density;
          float gy = evalJuniperSprayField(p3 + vec3(0.0, eps, 0.0), (p3 + vec3(0.0, eps, 0.0)) / pRad, i, sp, d1, d2, d3) - density;
          float gz = evalJuniperSprayField(p3 + vec3(0.0, 0.0, eps), (p3 + vec3(0.0, 0.0, eps)) / pRad, i, sp, d1, d2, d3) - density;
          vec3 gN = normalize(rEll / pRad);
          vec3 gradN = normalize(-vec3(gx, gy, gz) + 1e-4 * gN);
          vec3 nL = normalize(mix(gN, gradN, 0.46));

          float topFrac = sat(pPos.y / max(sp.h * 0.5, 0.5) * 0.5 + 0.5);
          float outer = sat(0.28 + 0.72 * sqrt(min(dot(rEll, rEll), 1.0)));
          vec3 col = sp.leafTint * (0.40 + 0.80 * c1 + 0.40 * c2 + 0.26 * c3);
          col = mix(col * vec3(0.68, 0.82, 0.96), col * vec3(1.40, 1.26, 0.78), sat(nL.y * 0.55 + 0.42) * (0.35 + 0.65 * topFrac));

          best.hit = true;
          best.t = at;
          best.norm = normalize(dirToWorld(nL, sp));
          best.albedo = col;
          best.ao = sat(0.18 + 0.82 * (0.55 * outer + 0.45 * topFrac) * (0.52 + 0.48 * c1));
          best.matId = 2;
          best.isRef = true;
          best.octWeights = vec3(1.0);
          best.octCell = vec2(0.0);
          best.parallax = 0.0;
        } else {
          best.hit = true;
          best.t = at;
        }
        break;
      }
      at += dt;
    }
  }
}

void visitCell(vec3 o, vec3 v, vec2 id, float tauPhase, float pxScale, bool forceRef, bool forceOct, bool shadowOnly, inout TreeHit best) {
  JuniperSpec sp;
  if (!getJuniper(id, sp)) return;

  vec2 rel = sp.root.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float bR = max(sp.crownR * 1.65, sp.h * 0.78);
  vec2 perp = rel - proj * v.xz;
  float ds = bR * bR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  float tStart = max(0.05, proj - halfR);
  float tEnd = min(best.t, proj + halfR);
  if (tStart > tEnd || tStart > 165.0) return;

  float y0 = o.y + v.y * tStart;
  float y1 = o.y + v.y * tEnd;
  if (min(y0, y1) > sp.root.y + sp.h * 1.20 || max(y0, y1) < sp.root.y - 0.5) return;

  float camDist = length(sp.center - o);
  bool useVol = forceRef || (!forceOct && camDist < REF_DIST);
  if (shadowOnly) {
    intersectJuniperVolumetric(o, v, sp, tauPhase, true, best);
  } else if (useVol) {
    intersectJuniperVolumetric(o, v, sp, tauPhase, false, best);
  } else {
    intersectJuniperOctahedral(o, v, sp, tauPhase, pxScale, best);
  }
}

TreeHit traceJunipers(vec3 o, vec3 v, float limit, float tauPhase, float pxScale, bool forceRef, bool forceOct, bool shadowOnly) {
  TreeHit best;
  best.hit = false;
  best.t = limit;
  best.norm = vec3(0.0, 1.0, 0.0);
  best.albedo = vec3(0.0);
  best.ao = 1.0;
  best.matId = 2;
  best.isRef = false;
  best.octWeights = vec3(0.0);
  best.octCell = vec2(0.0);
  best.parallax = 0.0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 nextT = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 deltaT = CELL / abs(dir);

  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitCell(o, v, id + vec2(float(k), float(j)), tauPhase, pxScale, forceRef, forceOct, shadowOnly, best);

  int maxSteps = shadowOnly ? 14 : 46;
  for (int stepIdx = 0; stepIdx < 46; stepIdx++) {
    if (stepIdx >= maxSteps) break;
    float entry = min(nextT.x, nextT.y);
    if (entry >= min(best.t, 165.0)) break;
    if (nextT.x < nextT.y) {
      id.x += sg.x;
      nextT.x += deltaT.x;
      for (int k = -1; k <= 1; k++)
        visitCell(o, v, id + vec2(sg.x, float(k)), tauPhase, pxScale, forceRef, forceOct, shadowOnly, best);
    } else {
      id.y += sg.y;
      nextT.y += deltaT.y;
      for (int k = -1; k <= 1; k++)
        visitCell(o, v, id + vec2(float(k), sg.y), tauPhase, pxScale, forceRef, forceOct, shadowOnly, best);
    }
  }
  return best;
}

float juniperGroundAO(vec2 q) {
  vec2 id = floor(q / CELL);
  float ao = 1.0;
  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      JuniperSpec sp;
      if (!getJuniper(id + vec2(float(k), float(j)), sp)) continue;
      float d = length(q - sp.root.xz);
      float rad = sp.crownR * 1.08;
      // Tight dark root-collar crevice + broader canopy ground shade
      ao = min(ao, mix(0.28, 1.0, band(0.10 * rad, rad, d)));
    }
  }
  return ao;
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

vec3 sampleScene(vec2 pixel) {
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

  vec2 uv = (2.0 * pixel - uResolution) / uResolution.y;
  float fovScale = useClose ? 0.49 : 0.55;
  vec3 v = normalize(fwd + fovScale * (uv.x * right + uv.y * up));
  float pxScale = fovScale / max(uResolution.y, 1.0);

  vec3 sun = normalize(SUN_HERO);
  if (uLight == 1) sun = normalize(vec3(-0.32, 0.88, 0.35));
  if (uLight == 2 || uLightMode == 2) sun = normalize(vec3(-0.92, 0.14, 0.36));
  if (uLightMode == 3) sun = normalize(vec3(0.24, 0.19, 0.95));
  if (uLightMode == 1) sun = normalize(vec3(-0.62, 0.52, 0.58));

  vec3 sunCol = vec3(2.33, 1.69, 1.04);
  vec3 skyAmb = vec3(0.21, 0.31, 0.48);
  vec3 bounceCol = vec3(0.36, 0.27, 0.18);
  if (uLight == 1) {
    sunCol = vec3(1.68, 1.64, 1.56);
    skyAmb = vec3(0.28, 0.42, 0.58);
  }
  if (uLightMode == 2) {
    sunCol = vec3(2.45, 1.50, 0.78);
    skyAmb = vec3(0.22, 0.32, 0.52);
  } else if (uLightMode == 3) {
    sunCol = vec3(2.30, 1.52, 0.86);
    skyAmb = vec3(0.24, 0.34, 0.50);
  } else if (uLightMode == 1) {
    sunCol = vec3(1.58);
    skyAmb = vec3(0.38);
    bounceCol = vec3(0.24);
  }

  bool splitOpen = (uOpen > 0.5 && uDebug == 0);
  bool forceRef = (uReference != 0) || (splitOpen && gl_FragCoord.x > uResolution.x * 0.5);
  bool forceOct = (splitOpen && gl_FragCoord.x <= uResolution.x * 0.5);

  // 1. Ray-Terrain Intersection
  float t = 0.0, lo = 0.0;
  bool hitTerrain = false;
  bool refMode = (uReference != 0);
  float ceiling = 130.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = refMode ? 520 : 340;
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
    float stepMin = (refMode ? 0.5 : 1.0) * max(0.006, t * (i < 160 ? 0.0028 : 0.0095));
    float stepEst = gap / (0.18 + max(0.0, -v.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(v.xz));
    t += max(stepMin, min(stepEst, FAR * 0.020));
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
    float e = max(0.004, footprint * .85)+band(55.,145.,t)*.34;
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    terrainN = normalize(vec3(-hx, 2.0 * e, -hz));

    float rough;
    vec3 albedo = terrainMaterial(terrainP, terrainN, footprint, rough);
    float gAO = juniperGroundAO(q);
    if(t<50.){
      float hollow=(height(q+dx*7.)+height(q-dx*7.)+height(q+dx.yx*7.)+height(q-dx.yx*7.))*.25-terrainP.y;
      gAO*=1.-.61*band(-.004,.046,hollow);
      albedo*=mix(.65,1.06,band(.05,.85,terrainN.y))*(.57+.79*fbm(terrainP.xz*44.+terrainP.y*21.));
    }

    // Crisp multi-scale rocky karst & gravel micro-bump (no smooth plastic look)
    float bFade = 1.0 - band(0.04, 0.34, footprint);
    vec2 bp1 = q * 3.8;
    vec2 bp2 = q * 16.0;
    vec3 bump1 = vec3(fbm(bp1 + vec2(0.12, 0.0)) - fbm(bp1 - vec2(0.12, 0.0)), 0.0,
                      fbm(bp1 + vec2(0.0, 0.12)) - fbm(bp1 - vec2(0.0, 0.12)));
    vec3 bump2 = vec3(vnoise(bp2 + vec2(0.25, 0.0)) - vnoise(bp2 - vec2(0.25, 0.0)), 0.0,
                      vnoise(bp2 + vec2(0.0, 0.25)) - vnoise(bp2 - vec2(0.0, 0.25)));
    terrainN = normalize(terrainN + bFade * (0.21 * bump1 + 0.16 * bump2));

    // Terrain self-shadow
    float vis = 1.0;
    float rT = 0.16;
    for (int i = 0; i < 36; i++) {
      vec3 a = terrainP + sun * rT + terrainN * (.004+band(50.,115.,t)*.61);
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.04 + rT * 0.062 + .8*band(50.,115.,t))));
      if (vis < 0.01) break;
      rT += clamp(g * 0.54, rT * 0.14 + 0.08, rT * 0.30 + 0.45);
    }
    if (vis > 0.02 && t < 160.0) {
      TreeHit sh = traceJunipers(terrainP + terrainN * 0.09, sun, 34.0, tauPhase, pxScale, false, false, true);
      if (sh.hit) vis *= 0.37;
    }

    float ndl = max(dot(terrainN, sun), 0.0);
    vec3 halfV = normalize(sun - v);
    float spec = pow(max(dot(terrainN, halfV), 0.0), 22.0) * (1.0 - rough) * 0.28 * vis;
    vec3 illum = skyAmb * (0.45 + 0.55 * terrainN.y) * gAO +
                 bounceCol * (0.52 - 0.48 * terrainN.y) +
                 sunCol * (ndl * vis + spec);
    if(t<23.){
      float grit=vnoise3(terrainP*79.);
      float crust=band(.46,.68,fbm(q*5.+terrainP.y*3.)+.25*(grit-.5));
      albedo*=mix(vec3(1.),(.78+.45*grit)*mix(vec3(.87,.79,.68),vec3(1.14,1.12,1.04),crust),1.-band(8.,23.,t));
    }
    float rootContact=1.-band(.31,.83,length(q-vec2(8.1,16.2)));
    color = albedo * illum*(1.-.59*rootContact);
    if(t>55.){
      float wash=fbm(q*.29+terrainP.y*vec2(.18,-.13));
      float ledge=fbm(vec2(dot(q,vec2(.012,.018)),terrainP.y*.43));
      float trace=dot(q,vec2(-.32,.95));
      float plane=terrainP.y+.055*trace+.38*fbm(q*.25);
      float lens=fbm(vec2(trace*.074,plane*1.52));
      float scar=fbm(vec2(trace*.71,plane*.36));
      float fracture=.52*vnoise3(terrainP*.83)+.48*vnoise3(terrainP*2.1);
      float ledgeCut=fbm(vec2(trace*.36,plane*1.6)+.45*fracture);
      float shadowBed=band(.5,.68,ledgeCut)*band(.3,.54,scar);
      float bed=fbm(vec2(trace*.24,plane*.77)+fracture*.28);
      float lith=(.44+.68*lens+.53*scar)*(.39+1.11*fracture);
      lith*=(.65+.61*band(.26,.62,bed))*(1.-.54*shadowBed);
      lith*=1.-.42*band(.52,.76,scar)*band(.35,.51,ledge);
      lith*=1.-.34*band(.58,.79,lens)*band(.28,.63,wash);
      color=mix(color,lith*mix(illum,vec3(.62,.52,.46),.48)*mix(vec3(.14,.10,.07),vec3(.76,.55,.37),band(.28,.76,wash*.66+ledge*.34)),band(55.,105.,t));
    }

    // Crisp Mediterranean warm-to-azure canyon aerial perspective
    float haze = 1.0 - exp(-t / HAZE - .33*band(80.,260.,t));
    float canyonMist = (1.0 - exp(-t / 195.0)) * (1.-band(-14.,3.,terrainP.y)) * 0.40;
    vec3 fogCol = mix(vec3(0.225, 0.395, 0.62), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.23);
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(color, fogCol, sat(haze + canyonMist));

    if (uDebug == 1) {
      float relLit = 0.20 + 0.22 * max(dot(terrainN, normalize(vec3(-0.5, 0.7, 0.5))), 0.0);
      color = vec3(relLit * 0.95, relLit * 0.96, relLit);
    } else if (uDebug == 2) {
      float edgeD = q.x - shelfLipX(q.y);
      vec3 landC = edgeD < -1.0 ? vec3(0.55, 0.58, 0.44) : (edgeD < 18.0 ? vec3(0.24, 0.36, 0.56) : vec3(0.46, 0.36, 0.28));
      float contour = exp(-abs(fract(terrainP.y * 0.5) - 0.5) * 28.0);
      landC = mix(landC, vec3(0.95, 0.93, 0.85), contour * 0.45);
      vec2 cellF = abs(fract(q / CELL) - 0.5);
      float gridL = band(0.475, 0.495, max(cellF.x, cellF.y));
      landC = mix(landC, vec3(0.15, 0.85, 0.90), gridL * 0.45 * (1.0 - band(0.0, 6.0, edgeD)));
      float camD = length(terrainP - eye);
      float lodRing = exp(-abs(camD - REF_DIST) * 2.2);
      landC = mix(landC, vec3(1.0, 0.18, 0.78), lodRing * 0.88);
      vec2 cid = floor(q / CELL);
      JuniperSpec spD;
      if (getJuniper(cid, spD)) {
        float rd = length(q - spD.root.xz);
        float ring = exp(-abs(rd - 0.55) * 14.0);
        landC = mix(landC, vec3(1.0, 0.88, 0.15), ring * 0.9);
      }
      color = landC * (0.55 + 0.45 * sat(terrainN.y));
    }
  } else if (uDebug == 1) {
    color = vec3(0.14, 0.16, 0.20);
  } else if (uDebug == 2) {
    color = vec3(0.18, 0.22, 0.30);
  }

  // Perennial grass fans rooted in pockets of the shelf.
  if(hitTerrain && t<32. && uDebug==0){
    vec2 side=normalize(vec2(v.z,-v.x)+vec2(.00001));
    vec2 id=floor(terrainP.xz/.48);
    float closest=t;
    vec3 under=color;
    float cover=0.;
    float grassLight=.64+.46*band(.12,.46,dot(under,vec3(.8,1.8,.6)));
    for(int j=-2;j<=2;j++)for(int i=-2;i<=2;i++){
      vec2 cell=id+vec2(i,j);
      vec2 rnd=hash22(cell+43.);
      vec2 root=(cell+.12+.76*rnd)*.48;
      float moisture=.64*fbm(root*vec2(.42,.92)+5.)+.36*fbm(root*1.35);
      float habit=hash12(cell-312.);
      if(moisture<.405+.18*habit || root.x>shelfLipX(root.y)-.25)continue;
      float along=dot(root-eye.xz,v.xz)/max(.00001,dot(v.xz,v.xz));
      float x=dot(eye.xz-root,side);
      float size=(.14+.44*sq(rnd.x))*band(.33,.59,moisture);
      if(abs(x)>size || along<0. || along>t+.22)continue;
      float y=eye.y+along*v.y-height(root)+.025;
      if(y<0. || y>size*1.04) continue;
      float gust=sin(tauPhase-root.x*.4+root.y*.14);
      for(int n=0;n<36;n++){
        vec2 blade=hash22(cell+float(n)*vec2(1.21,3.27));
        float spread=(blade.x*2.-1.)*(.37+.82*habit);
        float h=y/(size*(.29+.71*blade.y)*(1.-.44*abs(spread)));
        if(h>1.)continue;
        float offset=size*(spread*(.05+.19*h+.51*h*h)+(.68*rnd.y-.21+.20*gust)*h*h);
        float dist=abs(x-offset);
        float aa=max(.0008,along*pxScale*1.42);
        float mask=(1.-smoothstep(.006*(1.-h*.87)-aa,.006*(1.-h*.87)+aa,dist))*(1.-h*h*.6);
        if(mask<=0.)continue;
        float z=along+size*(blade.y-.5)*.035;
        if(z>=t || mask<cover)continue;
        closest=z;
        cover=mask*(1.-band(18.,32.,t));
        color=mix(under,mix(vec3(.078,.056,.022),mix(vec3(.31,.46,.17),vec3(.95,.63,.24),habit),h*(.46+.54*blade.y))*(.47+.84*rnd.y)*grassLight,cover);
      }
    }
    if(cover>.5)t=closest;
  }
  // 2. Ray-Juniper Intersection
  TreeHit th = traceJunipers(eye, v, hitTerrain ? t : FAR, tauPhase, pxScale, forceRef, forceOct, false);
  if (th.hit) {
    vec3 hitPos = eye + v * th.t;
    float ndl = max(dot(th.norm, sun), 0.0);
    float wrapDiff = sat((dot(th.norm, sun) + 0.26) / 1.26);
    float backScatter = pow(max(dot(v, sun), 0.0), 3.0) * (th.matId == 2 ? 0.62 : 0.08);
    vec3 halfV = normalize(sun - v);
    float sheen = pow(max(dot(th.norm, halfV), 0.0), 16.0) * (th.matId == 2 ? 0.075 : 0.047);

    float shadow = 1.0;
    for (int j = 1; j <= 5; j++) {
      float sr = float(j * j) * 1.1;
      vec3 spP = hitPos + sun * sr;
      if (spP.y < height(spP.xz)) {
        shadow = 0.20;
        break;
      }
    }
    if (shadow > 0.25 && th.t < 110.0) {
      TreeHit selfSh = traceJunipers(hitPos + th.norm * 0.18 + sun * 0.25, sun, 22.0, tauPhase, pxScale, false, false, true);
      if (selfSh.hit) shadow *= 0.34;
    }

    vec3 amb = skyAmb * (0.48 + 0.52 * th.norm.y) * th.ao + bounceCol * (0.48 - 0.34 * th.norm.y) * 0.80;
    float dTerm = (th.matId == 2) ? wrapDiff : ndl;
    vec3 treeCol = th.albedo * (amb + shadow * sunCol * (0.09 + 0.91 * dTerm + backScatter) * (0.40 + 0.60 * th.ao))
                   + shadow * sunCol * sheen * th.ao;

    float haze = 1.0 - exp(-th.t / HAZE);
    vec3 fogCol = mix(vec3(0.225, 0.395, 0.62), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.23);
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(treeCol, fogCol, haze);

    if (uDebug == 1) {
      if (th.isRef) {
        float lit = 0.35 + 0.65 * max(dot(th.norm, sun), 0.0);
        color = vec3(0.95, 0.88, 0.64) * lit * (0.55 + 0.45 * th.ao);
      } else {
        vec3 baryCol = th.octWeights * vec3(1.0, 0.92, 0.98) + 0.14 * vec3(th.octCell.x, th.octCell.y, 1.0 - th.octCell.x);
        float parGlow = sat(th.parallax * 1.9);
        float lit = 0.42 + 0.58 * max(dot(th.norm, sun), 0.0);
        color = mix(baryCol * lit, vec3(1.0), parGlow * 0.45);
      }
    } else if (uDebug == 2) {
      float lit = 0.40 + 0.60 * max(dot(th.norm, sun), 0.0);
      color = (th.isRef ? vec3(0.18, 0.88, 0.85) : vec3(0.96, 0.52, 0.16)) * lit;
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
  vec3 result=vec3(0.);
  for(int i=0;i<2;i++){
    vec2 offset=(float(i)-.5)*vec2(.53,.41);
    result+=sampleScene(gl_FragCoord.xy+offset);
  }
  fragColor=vec4(result*.5,1.);
}
