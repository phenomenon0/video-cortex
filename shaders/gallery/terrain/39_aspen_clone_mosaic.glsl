#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-39-aspen-clone-mosaic
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT):
//   https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT):
//   https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Parent-centered clonal recruitment model, domain-warped Voronoi clonal territory solver,
// chalk-barked aspen fork geometry, and glacial moraine topography are original derivations.
precision highp float;
precision highp int;

// Autumn quaking aspen (Populus tremuloides) clonal mosaic on a hummocky glacial moraine:
// parent-centered clustered ramet recruitment, distinct genetic autumn color phenotypes by clone,
// age-by-radius domed stands, grassy understory gaps, and per-stem micro-variation.
// World coordinates in metres; +Y up.
//
// Uniforms (uResolution alone renders the hero frame):
//   uView      : 0=hero moraine amphitheater vista, 1=close-up inside pale-barked clone edge,
//                2=reverse look down moraine slope
//   uCamMode   : 1=macro close-up (aliases uView==1 when uView==0 and no custom uEye/uTarget)
//   uEye,uTarget: custom world camera in metres when distinct
//   uSlide     : lateral camera offset in metres
//   uLight     : 0=crisp October afternoon sun, 1=high midday, 2=low grazing side light
//   uLightMode : 0=hero, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug     : 0=beauty, 1=clonal patches, parent centers & understory gaps,
//                2=per-stem unique instance IDs, age cohort & moraine contours
//   uTime      : elapsed seconds (3.0 s seamless quaking-leaf & breeze loop)
//   uReference : finer terrain traversal & extended multi-fork branch detail
uniform vec2 uResolution;
uniform float uTime, uSlide, uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode;
uniform bool uReference;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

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
vec3 hash32(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yxz + 33.33);
  return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Interpolate between decorrelated slices in local branch coordinates.
float foliageField(vec3 p) {
  vec2 offset=vec2(37.,71.)*floor(p.z);
  return mix(vnoise(p.xy+offset),vnoise(p.xy+offset+vec2(37.,71.)),smoothstep(0.,1.,fract(p.z)));
}
const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);
float fbm4(vec2 p) {
  return 0.52 * vnoise(p) + 0.26 * vnoise(ROT * p * 2.03 + 17.1) +
         0.14 * vnoise(p * 4.19 - 8.3) + 0.08 * vnoise(ROT * p * 8.37 + 3.1);
}
float fbm3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(ROT * p * 2.05 + 11.7) +
         0.15 * vnoise(p * 4.13 - 5.2);
}
float ridgeFbm(vec2 p) {
  float a = 1.0 - abs(2.0 * vnoise(p) - 1.0);
  float b = 1.0 - abs(2.0 * vnoise(ROT * p * 2.07 + 7.4) - 1.0);
  float c = 1.0 - abs(2.0 * vnoise(p * 4.21 - 13.1) - 1.0);
  return 0.56 * a * a + 0.30 * b * b + 0.14 * c * c;
}

// Scene scale & camera presets (metres, +Y up)
const float UNIT = 6.0;
const float FAR = 980.0;
const float SLOPE = 2.6;
const float HAZE = 720.0;
const float CLONE_CELL = 29.0;
const float TREE_CELL = 3.25;

const vec3 EYE_HERO = vec3(-55.0, 23.0, -33.0);
const vec3 LOOK_HERO = vec3(32.0, 1.0, 38.0);
const vec3 EYE_CLOSE = vec3(-2.5, 1.58, -25.0);
const vec3 LOOK_CLOSE = vec3(17.4, 5.35, 6.0);
const vec3 EYE_REV = vec3(18.0, 14.5, 76.0);
const vec3 LOOK_REV = vec3(-12.0, 5.5, -26.0);
const vec3 SUN_HERO = vec3(-0.27, 0.34, 0.92);

// Winding grassy meadow swale / wind-scoured understory corridor through the moraine
float mergeHollow(float a,float b){
  float overlap=max(.0,.64-abs(a-b));
  return min(a,b)-overlap*overlap/2.56;
}
float meadowSwale(vec2 p) {
  float axis = -8.0 + 16.0 * sin(p.y * 0.024 + 0.55) + 6.5 * sin(p.y * 0.058 - 1.1) +
               4.2 * (fbm3(p * 0.03) - 0.5);
  float d = abs(p.x - axis);
  float w = 6.2 + 2.5 * sin(p.y * 0.042 + 1.4) + 2.5 * band(15.0, -45.0, p.y);
  // Secondary small grassy glade on right midground flank
  float glade2 = length((p - vec2(26.0, 18.0)) * vec2(0.85, 1.15)) / 10.5;
  float clearing=length((p-vec2(14.,13.))*vec2(.070,.145));
  return mergeHollow(d/max(w,2.5),mergeHollow(glade2,clearing));
}

// True 3D heightfield glacial erratic boulders protruding from moraine till & meadow swales
float moraineErratics(vec2 p) {
  vec2 cell = floor(p / 6.2);
  float h = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = cell + vec2(float(i), float(j));
      vec3 rnd = hash32(id + vec2(43.7, 91.3));
      if (rnd.z < .58) continue;
      vec2 ctr = (id + 0.20 + 0.60 * rnd.xy) * 6.2;
      vec2 d = p - ctr;
      if(dot(d,d)>3.56 || rnd.z < .58+.36*vnoise(id*.47)) continue;
      float r = 0.26 + 1.21 * sq(fract(rnd.z * 6.7));
      float ang = rnd.x * TAU;
      vec2 dr = mat2(cos(ang), -sin(ang), sin(ang), cos(ang)) * d;
      float dist2 = dot(dr / vec2(r * 1.28, r * 0.84), dr / vec2(r * 1.28, r * 0.84));
      if (dist2 < 1.0) {
        vec2 z=dr/r;
        float slab=min(.74+.21*z.x-.24*z.y, min(1.6-1.47*abs(z.y+.39*z.x),1.9-1.46*abs(z.x-.25*z.y)));
        h=max(h,r*max(0.,min(slab,2.4*(1.-dist2)))*(.72+.38*fbm3(p*4.1)));
      }
    }
  }
  return h;
}

// Hummocky knob-and-kettle glacial moraine amphitheater rising toward distant foothills & alpine peaks
float height(vec2 p) {
  // Primary sweeping lateral moraine ridge climbing diagonally into the middle distance (+Z)
  float moraineRidge = 22.0 * band(-48.0, 135.0, p.y + 0.22 * p.x) +
                       14.0 * sin(p.x * 0.021 - 0.45) * band(-35.0, 95.0, p.y);
  // Amphitheater rim curvature framing left and right flanks
  float bowl = 0.00072 * min(32000.,sq(p.x - 4.0)) * band(-25.0, 120.0, p.y);

  // Characteristic glacial till knob-and-kettle hummocks (multi-scale swells + depressions)
  float hummocks = 6.8 * fbm4(p * 0.019 + vec2(3.2, -1.7)) +
                   2.6 * fbm3(p * 0.052 - vec2(1.4, 4.8)) +
                   0.48 * fbm3(p * 0.16);
  // Gentle kettle depression along the winding meadow swale
  float sw = meadowSwale(p);
  float swaleDip = (1.0 - band(0.08, 1.47, sw)) * 1.64;

  // Exposed gravelly till boulder mounds (local dry understory gaps)
  float knob = band(0.68, 0.90, fbm3(p * 0.048 + 9.2)) * 2.2;

  // Rolling distant forested foothills & hazy alpine mountain range (+Z hero & -Z reverse horizon!)
  float foothills = p.y<=120.?0.:band(120.0, 320.0, p.y) * (58.0 * sq(fbm3(p * 0.0068 + 1.8)) + 24.0 * fbm3(p * 0.015));
  float farRange = p.y<=270.?0.:band(270.0, 580.0, p.y) * (112.0 * ridgeFbm(p * vec2(0.0042, 0.0048) + 4.3) + 34.0 * fbm3(p * 0.008));
  float southHorizon = p.y>=-130.?0.:band(-130.0, -480.0, p.y) * (72.0 * ridgeFbm(p * 0.0045 + vec2(6.4, 1.9)) +
                                                    28.0 * fbm3(p * 0.010));

  // Fault-bounded headwall beyond the moraine, snow retained on benches.
  if(p.y>215.) {
    vec2 d = p-vec2(302.,472.);
    float apron=max(0.,1.-length(d*vec2(.0031,.005)));
    float rib=abs(fbm4(p*vec2(.039,.012)+.003*p.y)-.49);
    farRange=farRange*.63 + apron*(67.+31.*rib)
      +band(215.,370.,p.y)*(9.*fbm4(p*.053)+2.*fbm3(p*.18));
  }
  float erratics = abs(p.y) < 160.0 ? moraineErratics(p) * band(160.0, 95.0, abs(p.y)) : 0.0;

  // Rooted bunchgrass relief, stunted under timber and absent on exposed stone.
  float turf=0.;
  if(abs(p.y)<165. && erratics<.04){
    float tuft = vnoise(p*4.7)+.42*vnoise(ROT*p*14.);
    turf=(.012+.036*(1.-band(.6,1.8,sw)))*band(.46,1.29,tuft)*band(0.,.03,.04-erratics);
  }
  return 3.0 + turf + moraineRidge + bowl + hummocks + knob + erratics - swaleDip + foothills + farRange + southHorizon;
}

// ============================================================================
// LEVEL 1: CLONAL GENET SOLVER (Parent Centers, Organic Territory & Genetic Phenotype)
// ============================================================================
struct CloneInfo {
  vec2 cellId;         // discrete clone lattice ID
  float cloneHash;     // [0, 1) unique hash per genetic clone
  vec2 parentPos;      // world XZ of clonal parent (ortet) center
  float distParent;    // distance from query point to owning clone parent (m)
  float maxRadius;     // organic clonal expansion radius (m)
  float seamDist;      // d2 - d1 distance to nearest competing clone boundary (m)
  vec3 autumnCol;      // shared genetic autumn foliage color
  vec3 barkTint;       // subtle genetic chalk-white vs pale-greenish ivory bark
  float cloneVigor;    // genetic height/stature multiplier
  float senescence;    // genetic fall-turn phase (0=late chartreuse, 1=fiery crimson)
  float cloneAspect;   // genetic crown habit (0.72 narrow columnar .. 1.30 broad spreading)
  float cloneCrownBase;// genetic lower self-pruning height fraction (0.28 .. 0.48)
};

// Natural autumn quaking-aspen genetic color phenotypes (distinct across neighboring clones!)
vec3 cloneGeneticPalette(float h) {
  int k = int(floor(h * 7.0));
  if (k == 0) return vec3(0.92, 0.54, 0.024); // radiant canary-gold
  if (k == 1) return vec3(0.74, 0.24, 0.025); // fiery tangerine-orange
  if (k == 2) return vec3(0.68, 0.48, 0.035); // luminous butter-yellow
  if (k == 3) return vec3(0.43, 0.096, 0.019); // deep autumn scarlet-crimson
  if (k == 4) return vec3(0.166, 0.193, 0.061); // late-turning chartreuse-olive
  if (k == 5) return vec3(0.72, 0.38, 0.028); // warm saffron-amber
  return vec3(0.48, 0.117, 0.034);             // burnt vermilion-red
}

// High-contrast categorical diagnostic palette (for both clone IDs and stem instance IDs)
vec3 categoricalHue(float h) {
  float a = h * TAU;
  vec3 c = 0.52 + 0.44 * cos(a + vec3(0.0, 2.094, 4.189));
  return sat(c.x) * vec3(1.0, 0.0, 0.0) + sat(c.y) * vec3(0.0, 1.0, 0.0) + sat(c.z) * vec3(0.0, 0.0, 1.0);
}

CloneInfo queryClone(vec2 worldXZ) {
  // Organic domain warp so clonal root-sucker colonies interlock naturally rather than straight Voronoi lines
  vec2 warp = vec2(fbm3(worldXZ * 0.024 + vec2(4.1, 1.7)) - 0.5,
                   fbm3(worldXZ * 0.024 + vec2(11.3, 8.9)) - 0.5) * 9.5;
  vec2 wp = worldXZ + warp;
  vec2 baseCell = floor(wp / CLONE_CELL);

  float d1 = 1e6;
  float d2 = 1e6;
  vec2 bestId = baseCell;
  vec2 bestParent = worldXZ;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 cid = baseCell + vec2(float(i), float(j));
      vec2 rnd = hash22(cid + vec2(37.2, 71.9));
      vec2 parentW = (cid + 0.18 + 0.64 * rnd) * CLONE_CELL;
      float d = length(wp - parentW);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        bestId = cid;
        bestParent = parentW;
      } else if (d < d2) {
        d2 = d;
      }
    }
  }

  CloneInfo ci;
  ci.cellId = bestId;
  ci.cloneHash = hash12(bestId + vec2(13.7, 59.3));
  // Unwarp parent slightly so parentPos represents an actual world point inside the clone
  vec2 pWarp = vec2(fbm3(bestParent * 0.024 + vec2(4.1, 1.7)) - 0.5,
                    fbm3(bestParent * 0.024 + vec2(11.3, 8.9)) - 0.5) * 9.5;
  ci.parentPos = bestParent - pWarp;
  ci.distParent = d1;
  ci.seamDist = d2 - d1;
  ci.maxRadius = 17.5 + 10.5 * hash12(bestId + vec2(83.1, 19.4));
  ci.senescence = hash12(bestId + vec2(41.9, 107.2));
  ci.autumnCol = cloneGeneticPalette(ci.cloneHash);
  ci.barkTint = mix(vec3(0.68, 0.68, 0.64), vec3(0.58, 0.64, 0.56), hash12(bestId + 211.0));
  ci.cloneVigor = 0.80 + 0.42 * hash12(bestId + 151.0);
  ci.cloneAspect = 0.72 + 0.58 * hash12(bestId + 263.0);
  ci.cloneCrownBase = 0.28 + 0.20 * hash12(bestId + 311.0);
  return ci;
}

// Understory gap suitability: returns 0 inside open meadows/boulder knobs/seams, 1 inside grove habitat
float recruitmentHabitat(vec2 p, CloneInfo ci, out float gapReason) {
  float sw = meadowSwale(p);
  float meadowClear = band(0.76, 1.24, sw);

  // Dry rocky moraine boulder knobs suppress aspen root suckering
  float boulderKnob = 1.0 - band(0.70, 0.85, fbm3(p * 0.048 + 9.2));

  // Organic parent-centered radial recruitment envelope (strongest near parent core, tapering at clone edge)
  float radial = 1.0 - band(ci.maxRadius * 0.60, ci.maxRadius * 1.02, ci.distParent);

  // Clearer inter-clonal phenological seam separates neighboring clonal groups organically
  float seamGap = band(0.75, 3.3, ci.seamDist);

  // Local small understory clearing pockets inside mature stands
  float pocket = band(0.24, 0.52, fbm3(p * 0.068 + 14.3));

  gapReason = 1.0 - sat(meadowClear * boulderKnob * radial * (0.35 + 0.65 * seamGap));
  return meadowClear * boulderKnob * radial * (0.22 + 0.78 * seamGap) * (0.50 + 0.50 * pocket);
}

// ============================================================================
// LEVEL 2: PARENT-CENTERED CLUSTERED RAMET INSTANCES (Individual Aspen Stems)
// ============================================================================
struct AspenInst {
  bool valid;
  vec2 cellId;
  float instHash;
  vec2 root;
  float base;
  float h;
  float crownR;
  float ageRank;    // 1.0 near clone parent core (tall mature), 0.25 at advancing sucker rim
  float archType;   // per-stem silhouette archetype (0=slender spire, 0.5=broad umbrella, 1=bifurcated twin-dome)
  float crownBase;  // per-stem lower crown start fraction
  vec2 lean;
  vec3 leafCol;
  vec3 barkCol;
  float cloneHash;
  vec2 cloneCellId;
  float distToParent;
  float seamDist;
};

AspenInst getAspen(vec2 id) {
  AspenInst tr;
  tr.valid = false;
  vec3 rnd = hash32(id + vec2(29.1, 53.7));
  vec2 root = (id + 0.08 + 0.84 * rnd.xy) * TREE_CELL;

  // Keep camera lenses unobstructed while keeping close trunks nicely framed nearby
  float camClear = band(6.5, 13.5, length(root - EYE_HERO.xz)) *
                   band(4.2, 8.5, length(root - EYE_CLOSE.xz)) *
                   band(5.5, 11.0, length(root - EYE_REV.xz));
  if (camClear <= 0.02) return tr;

  CloneInfo ci = queryClone(root);
  float gapReason;
  float hab = recruitmentHabitat(root, ci, gapReason);
  if (hab <= 0.04) return tr;

  float coreBoost = 0.52 + 0.48 * (1.0 - band(0.0, ci.maxRadius * 0.85, ci.distParent));
  // Open scars on convex till shoulders interrupt the expanding parent patches.
  float scarField=fbm3(root*vec2(.055,.025)+vec2(19.,7.));
  float damage=band(.54,.78,scarField)*band(.78,1.75,meadowSwale(root));
  // Windthrow follows an exposed diagonal shoulder. Suckers recover in
  // groups, with the highest mortality on the flank facing the wind.
  float shoulder=band(.31,.83,fbm3(root*vec2(.033,.068)+5.2));
  float windward=0.;
  if(shoulder>.12){
    float slope=(height(root+vec2(1.3,0.))-height(root-vec2(1.3,0.)))/2.6;
    windward=band(.02,.45,slope);
  }
  float opening=shoulder*(.32+.68*windward)*band(.12,.67,shoulder);
  damage=max(damage,opening);
  float chance=hab*camClear*(.88+.74*coreBoost)*(1.-.89*damage);
  if(rnd.z>=chance)return tr;
  if(abs(root.y)<160. && moraineErratics(root)>.03)return tr;
  float base = height(root);
  // Aspen belt climbs the moraine slopes but stops below rocky alpine treeline
  float altOk = 1.0 - band(54.0, 82.0, base + 8.0 * (fbm3(root * 0.02) - 0.5));
  if (altOk <= 0.02) return tr;

  if(rnd.z>=chance*altOk)return tr;
  tr.valid = true;
  tr.cellId = id;
  tr.instHash = hash12(id * 1.37 + vec2(173.1, 97.4));
  tr.root = root;
  tr.base = base;
  tr.cloneHash = ci.cloneHash;
  tr.cloneCellId = ci.cellId;
  tr.distToParent = ci.distParent;
  tr.seamDist = ci.seamDist;

  // Age-by-radius dome gradient: oldest tallest trees near clone parent, younger suckers at perimeter
  float coreNorm = 1.0 - sat(ci.distParent / max(ci.maxRadius, 1.0));
  tr.ageRank = sat(0.24 + 0.62 * pow(coreNorm, 0.75) + 0.32 * (tr.instHash - 0.35));

  tr.h = (1.-.56*damage)*(3.4 + 13.2 * tr.ageRank) * ci.cloneVigor * (0.82 + 0.36 * hash12(id + 88.3));
  tr.crownR = (1.-.42*damage)*(1.08 + 1.84 * tr.ageRank) * ci.cloneAspect * (0.76 + 0.48 * hash12(id + 141.7));
  tr.archType = mix(hash12(id + 701.0),.94,damage);
  tr.crownBase = clamp(ci.cloneCrownBase + (hash12(id + 743.0) - 0.5) * 0.27 - .12*damage, 0.20, 0.62);
  // Subtle phototropic lean slightly outward from dense clonal core + random micro-tilt
  vec2 outDir = ci.distParent > 0.5 ? normalize(root - ci.parentPos) : vec2(0.0);
  tr.lean = outDir * (0.061 * (1.0 - coreNorm)) + (hash22(id + 223.0) - 0.5) * 0.108+vec2(-.062,.024)*damage;

  // Shared genetic clone color + subtle local per-stem micro-variation (+/-12%)
  float microVar = hash12(id + 317.0) - 0.5;
  vec3 warmShift = vec3(1.0 + 0.16 * microVar, 1.0 - 0.12 * microVar, 1.0 - 0.18 * microVar);
  tr.leafCol = clamp(ci.autumnCol * warmShift * (0.86 + 0.28 * hash12(id + 409.0)), vec3(0.02), vec3(0.95));
  tr.barkCol = ci.barkTint * (0.90 + 0.18 * rnd.x);
  return tr;
}

// ============================================================================
// CHALK-WHITE ASPEN TRUNK & FORK INTERSECTION + TREMBLING LEAF CLUSTERS
// ============================================================================
void intersectAspenLimb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkBase,
                        float seed, bool isMainTrunk,
                        inout float t, inout vec3 norm, inout vec3 albedo, inout int matId, inout float occl) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L;
  float r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0.0 || abs(a) < 1e-6) return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= t || y < 0.0 || y > L) return;

  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  float angle = atan(az.z, az.x);
  float u = sat(y / L);

  // Characteristic aspen chalk-white smooth bark with dark horizontal lenticel scars & basal fissure
  float lenticel = band(0.61, 0.82, vnoise(vec2(angle * 1.6 + seed * 9.0, pos.y * 22.8 + seed * 13.0))) *
                   band(0.38, 0.70, vnoise(vec2(angle * 0.9, y * 1.4 + seed * 5.0)));
  float eyeKnot = band(0.75, 0.90, vnoise(vec2(angle * 1.3 + 2.1, pos.y * 5.1 + seed * 17.0)));
  float aboveSoil=pos.y-(foot.y+(L<1.55?.45:-.24));
  float basalDark = isMainTrunk ? (1.0 - band(.32, 1.74, aboveSoil+.38*vnoise(az.xz*4.))) * band(0.25, 0.63, vnoise(vec2(angle * 6.0, pos.y * 2.5))) : 0.0;
  float scar = sat(lenticel * 0.75 + eyeKnot * 0.85 + basalDark * 0.85);

  vec3 tang = normalize(cross(axis, az));
  float bump = (vnoise(vec2(angle * 10.0, y * 5.5)) - 0.5) * 0.65;
  norm = normalize(az - k * axis + tang * bump * (0.4 + 1.2 * scar));
  vec3 darkBark = vec3(0.055, 0.052, 0.048);
  albedo = mix(barkBase * (0.88 + 0.16 * vnoise(vec2(angle * 3.0, y * 1.8))), darkBark, scar * 0.86);
  if(isMainTrunk){
    float flake=foliageField(pos*vec3(16.,6.,16.));
    albedo*=.76+.44*flake;
    albedo*=.46+.54*band(.02,.58,aboveSoil+.14*flake);
  }
  occl = 0.62 + 0.38 * (1.0 - scar * 0.55);
  matId = 1; // aspen chalk bark
  t = at;
}

// Explicit close-range fluttering quaking-aspen leaf blades & terminal twigs for crisp foreground & macro views
bool intersectAspenLamina(vec3 o, vec3 v, vec3 c, vec3 r, vec3 leafBase, float seed, float nearT, float farT,
                          float quake, inout float t, inout vec3 norm, inout vec3 albedo, inout float shimmer) {
  bool hit = false;
  // 26 dainty, true-scale fluttering diamond/coin quaking-aspen leaves distributed around the twiglet
  for (int j = 0; j < 26; j++) {
    float fj = float(j);
    float a = fj * 2.39996 + seed * 13.0;
    float elev = 0.82 * (hash12(vec2(fj, seed * 7.1)) - 0.5);
    vec3 dir = normalize(vec3(cos(a), elev, sin(a)));
    // Petiole flutter tilts each individual coin leaf smoothly in the 3-second loop
    float fl = sin(3.0 * (quake + fj * 0.73)) * 0.54;
    vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), dir + vec3(0.01, 0.0, 0.01)));
    vec3 up = normalize(cross(side, dir) + side * fl);
    side=normalize(cross(dir,up));
    vec3 lc = c + dir * (0.18 + 0.76 * hash12(vec2(seed * 11.0, fj))) * r;
    float denom = dot(v, up);
    if (abs(denom) < 0.04) continue;
    float at = dot(lc - o, up) / denom;
    if (at < nearT || at >= min(farT, t)) continue;
    vec3 rel = o + v * at - lc;
    float sz = 0.021 + 0.020 * hash12(vec2(fj + 3.0, seed * 5.0));
    float lx = dot(rel, dir) / (sz * 1.18);
    float ly = dot(rel, side) / sz;
    if (abs(lx)<1. && lx * lx + ly * ly*(1.+.57*lx) < 1.0) {
      t = at;
      norm = denom < 0.0 ? up : -up;
      float vVar = 0.72 + 0.54 * hash12(vec2(fj * 2.1, seed * 17.0));
      albedo = leafBase * vVar;
      shimmer = 0.5 + 0.5 * sin(3.0 * (quake + fj * 0.73));
      hit = true;
    }
  }
  return hit;
}

void intersectAspenCluster(vec3 o, vec3 v, vec3 center, vec3 radii, vec3 leafBase, float seed,
                           float crownU, float tauP, bool shadowPass, bool refDetail,
                           inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                           inout float occl, inout float shimmer) {
  vec3 p = o - center;
  vec3 a = v / radii;
  vec3 b = p / radii;
  float aa = dot(a, a);
  float bb = dot(a, b);
  float d = bb * bb - aa * (dot(b, b) - 1.0);
  if (d <= 0.0) return;
  float mid = -bb / aa;
  float halfSpan = sqrt(d) / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  // Fast petiole flutter phase (integer harmonic 3*tauP for signature quaking-aspen shimmer!)
  float quake = sin(3.0 * tauP + seed * TAU + center.x * 0.4 + center.z * 0.3);

  // Explicit individual leaf-blade & twiglet lamina pass for close foreground & macro inspection!
  float lamRange = refDetail ? 34.0 : 19.0;
  if (!shadowPass && nearT < lamRange) {
    float lt = t;
    vec3 ln, la;
    float lsh;
    if (intersectAspenLamina(o, v, center, radii, leafBase, seed, nearT, farT, tauP + seed * TAU,
                             lt, ln, la, lsh)) {
      t = lt;
      norm = ln;
      albedo = la;
      occl = sat(0.68 + 0.30 * crownU);
      shimmer = lsh;
      matId = 2;
      return;
    }


  }

  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  float leaves = 0.0;
  float coin = 0.0;
  bool found = false;
  int steps = shadowPass ? 6 : (refDetail ? 15 : 11);
  float stride = max(0.020, (mid + halfSpan - nearT) / float(steps));

  for (int j = 0; j < 15; j++) {
    if (j >= steps || at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    pos -= center;
    vec2 field = pos.xz * 2.0 + pos.y * vec2(0.66, -0.78);
    float clump = 0.50 * vnoise(field * 3.9 + seed * 13.0) +
                  0.32 * vnoise((pos.xy + pos.z * 0.48) * 6.2 + seed * 7.0) +
                  0.18 * vnoise((pos.zy - pos.x * 0.42) * 12.8 + seed * 3.0);
    // Airy coin-like quaking aspen leaf texture with crisp sky gaps between twigs
    float leafCoin = foliageField(pos*vec3(25.,30.,26.)+seed*5.);
    float micro = (1.0 - band(28.0, 125.0, at)) * (leafCoin - 0.5);
    float r2 = dot(radial, radial);
    // Feathery multi-lobed branchlet silhouette breaks up spherical puffball contours!
    float ang = atan(radial.z, radial.x);
    float lobe = 0.22 * sin(ang * 5.0 + seed * 17.0 + radial.y * 2.8) +
                 0.14 * cos(ang * 3.0 - seed * 9.0) +
                 0.10 * sin(ang * 7.0 + seed * 23.0);
    float tuft = foliageField(pos*4.9+seed*4.);
    float fill = .845 - r2 + .69*lobe * length(radial) + .83*(tuft-.5);
    if (fill > 0.47 + (clump - 0.44) * 1.30 + micro * .91) {
      found = true;
      leaves = clump + 0.48 * micro;
      coin = leafCoin;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 gN = normalize(radial / radii);

  // Quaking leaf normal perturbation makes sunlit leaves flutter & glint in the 3-second loop
  vec3 leafPerturb = vec3(foliageField(pos*21.+seed+quake*.10) - 0.5,
                          foliageField(pos.yzx*23.+seed*6.-quake*.08) - 0.42,
                          foliageField(pos.zxy*19.+19.+quake*.1) - 0.5);
  norm = normalize(gN + mix(2.61,.68,band(.035,.15,at/uResolution.y)) * leafPerturb);
  float outer = sat(0.48 * length(radial) + 0.52 * (radial.y * 0.5 + 0.5));
  // Rich sunlit leaf-coin value variation (bright luminous gold tips, darker shadowed inner twigs)
  vec3 tint = mix(leafBase * 0.41, leafBase * vec3(1.30, 1.24, 0.88), sat(leaves * 0.65 + outer * 0.52));
  albedo = tint * (0.44 + 0.67 * sat(leaves) + 0.56 * coin);
  occl = sat(0.24 + 0.76 * outer) * (0.58 + 0.42 * crownU);
  shimmer = band(0.52, 0.88, coin) * (0.5 + 0.5 * quake);
  matId = 2; // trembling aspen foliage
  t = at;
}

void visitAspenCell(vec3 o, vec3 v, vec2 id, float maxRange, float tauP, bool shadowPass, bool refDetail,
                    inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                    inout float occl, inout float shimmer, inout vec3 diag1, inout vec3 diag2) {
  vec2 cp=(id+.5)*TREE_CELL-o.xz;
  float lambda=clamp(dot(cp,v.xz)/max(dot(v.xz,v.xz),1e-6),0.,min(t,maxRange));
  if(length(cp-lambda*v.xz)>8.5 || o.y+lambda*v.y>105.)return;
  AspenInst tr = getAspen(id);
  if (!tr.valid) return;

  // Conservative bounding cylinder
  vec2 rel = tr.root - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float boundR = tr.crownR * 1.78 + 0.6;
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float reach = sqrt(ds / max(vv, 1e-6));
  float startT = max(0.0, proj - reach);
  float endT = min(t, proj + reach);
  if (startT > endT || startT > maxRange) return;

  float y0 = o.y + v.y * startT;
  float y1 = o.y + v.y * endT;
  if (min(y0, y1) > tr.base + tr.h * 1.22 || max(y0, y1) < tr.base - 0.5) return;

  vec3 origin = vec3(tr.root.x, tr.base, tr.root.y);
  // Seamless 3-second wind sway (integer harmonics of tauP)
  float wPhase = tauP - dot(tr.root, vec2(0.26, 0.094)) + tr.instHash * .74;
  vec2 sway = vec2(sin(wPhase) + 0.30 * sin(2.0 * wPhase + 0.8),
                   0.55 * cos(wPhase + 0.5)) * ((0.012+.006*tr.instHash) * tr.h);
  // Organic trunk crook in lower half so trunks look wild rather than rigid poles
  vec2 crook = (hash22(id + 511.0) - 0.5) * 0.85;
  vec3 midTrunk = origin + vec3(tr.lean.x * tr.h * 0.45 + crook.x, tr.h * 0.48, tr.lean.y * tr.h * 0.45 + crook.y);
  vec3 crownTop = origin + vec3(tr.lean.x * tr.h + sway.x, tr.h, tr.lean.y * tr.h + sway.y);

  float prevT = t;
  float rTrunk = (0.044 + 0.105 * tr.ageRank)*mix(.85,1.19,hash12(id+49.82));
  // Dark fissured root-collar flare anchoring chalk-white trunk firmly into moraine leaf litter
  intersectAspenLimb(o, v, origin - vec3(0.0, 0.45, 0.0), origin + vec3(crook.x * 0.12, 0.38 + .48*tr.instHash, crook.y * 0.12),
                     rTrunk * 1.48, rTrunk * 1.06, tr.barkCol, tr.instHash, true,
                     t, norm, albedo, matId, occl);
  // Two-segment gently curved chalk-white trunk
  intersectAspenLimb(o, v, origin + vec3(crook.x * 0.08, 0.24, crook.y * 0.08), midTrunk,
                     rTrunk * 1.08, rTrunk * 0.68, tr.barkCol, tr.instHash, true,
                     t, norm, albedo, matId, occl);
  intersectAspenLimb(o, v, midTrunk - vec3(0.0, 0.08, 0.0), mix(midTrunk, crownTop, 0.92),
                     rTrunk * 0.68, rTrunk * 0.18, tr.barkCol, tr.instHash + 0.5, false,
                     t, norm, albedo, matId, occl);

  // Clonal twin sucker stem sprouting from the same rootstock (~9% of stems — authentic aspen habit!)
  if (!shadowPass && startT < 75.0 && tr.instHash > 0.91) {
    float twAng = tr.instHash * 27.3;
    vec2 twDir = vec2(cos(twAng), sin(twAng));
    vec3 twBase = origin + vec3(twDir.x * 0.24, -0.35, twDir.y * 0.24);
    vec3 twTop = origin + vec3(twDir.x * (0.55 + 0.34 * tr.ageRank) + sway.x * 0.7,
                               tr.h * (0.64 + 0.16 * hash12(id + 77.0)),
                               twDir.y * (0.55 + 0.34 * tr.ageRank) + sway.y * 0.7);
    intersectAspenLimb(o, v, twBase, twTop, rTrunk * 0.54, rTrunk * 0.08, tr.barkCol*.73,
                       tr.instHash + 0.83, true, t, norm, albedo, matId, occl);
  }

  // Individualized lacy aspen crown architecture: distinct archetype + off-center sunlight bias per stem
  // with an inherited clear-bole height and individual lean.
  vec2 crownBias = (hash22(id + 613.0) - 0.5) * tr.crownR * 0.48;
  float bifAng = tr.instHash * TAU;
  vec2 bifAxis = vec2(cos(bifAng), sin(bifAng));
  int baseCount = 9 + int(floor(hash12(id + 811.0) * 7.0)); // 9..15 sprays per stem
  int nClusters = shadowPass ? 7 : (startT < (refDetail ? 135.0 : 80.0) ? baseCount : min(baseCount, 7));
  for (int k = 0; k < 15; k++) {
    if (k >= nClusters) break;
    float u = (float(k) + 0.13+.61*hash12(id+float(k)*.93)) / float(nClusters);
    u=mix(u,u*u*(3.-2.*u),.52*tr.archType);
    float ang = float(k) * (2.09+.72*tr.archType) + tr.instHash * TAU + 1.47*(hash12(id+float(k)*8.8)-.5);
    float rk = hash12(id + float(k) * 5.7);

    // Three distinct silhouette envelopes driven by per-stem archType:
    //   < 0.32 : slender spire / pyramidal young crown
    //   0.32..0.66 : broad, high-shouldered irregular umbrella dome
    //   > 0.66 : bifurcated twin-lobe wind-sculpted crown with open central cleft
    float envProfile;
    vec2 lobeShift = vec2(0.0);
    if (tr.archType < 0.32) {
      envProfile = (1.0 - 0.72 * u) * (0.45 + 0.65 * sin(sat(u * 0.95 + 0.08) * PI));
    } else if (tr.archType < 0.66) {
      envProfile = (0.35 + 0.88 * pow(sat(u), 0.55) * (1.0 - 0.42 * u * u));
    } else {
      envProfile = 0.36 + 0.72 * sin(sat(u * 0.88 + 0.14) * PI);
      float sideSign = mod(float(k), 2.0) < 0.5 ? 1.0 : -1.0;
      lobeShift = bifAxis * (sideSign * tr.crownR * 0.32 * band(0.25, 0.85, u));
    }

    float spread = tr.crownR * envProfile * (0.30 + 0.68 * rk)*(1.-.80*band(.76,1.,u));
    float cy = tr.crownBase + (0.94 - tr.crownBase) * u;
    vec3 spine = cy < 0.48 ? mix(origin, midTrunk, cy / 0.48) : mix(midTrunk, crownTop, (cy - 0.48) / 0.52);
    vec3 cPos = spine + vec3(cos(ang) * spread + (crownBias.x * u + lobeShift.x)*(1.-band(.8,1.,u)),
                             (hash12(id + float(k) * 11.1) - 0.42) * 0.82,
                             sin(ang) * spread + (crownBias.y * u + lobeShift.y)*(1.-band(.8,1.,u)));
    if (!shadowPass && startT < (refDetail ? 165. : 115.) && length(perp)<tr.crownR*1.2+1.) {
      float h0 = max(.19,cy-.081-.097*rk);
      vec3 fork = h0<.48 ? mix(origin,midTrunk,h0/.48) : mix(midTrunk,crownTop,(h0-.48)/.52);
      vec3 crossShoot=vec3(-sin(ang),.3,cos(ang));
      vec3 elbow=mix(fork,cPos,.37+.28*rk)+crossShoot*(rk-.5)*.42-vec3(0,.32*rk,0);
      vec3 spur=mix(elbow,cPos,.68)+crossShoot*(.21+.22*rk);
      spur.y+=.18;
      intersectAspenLimb(o,v,elbow,spur,rTrunk*.102,.005,tr.barkCol*.22,rk,false,t,norm,albedo,matId,occl);
      vec3 wood=tr.barkCol*mix(.10,.39,rk);
      intersectAspenLimb(o,v,fork,elbow,rTrunk*.23,rTrunk*.12,wood,rk,false,t,norm,albedo,matId,occl);
      intersectAspenLimb(o,v,elbow,cPos,rTrunk*.13,.007,wood*.6,rk,false,t,norm,albedo,matId,occl);
    }
    float rScale = (0.44 + 0.44 * (1.0 - 0.42 * u)) * (0.70 + 0.44 * hash12(id + float(k) * 19.3));
    float ellip = 0.72 + 0.54 * hash12(id + float(k) * 29.1);
    float vFlat = mix(.076,.144,hash12(id+float(k)*.83))*(1.13-.28*tr.archType);
    vec3 rad = vec3(tr.crownR * 0.48 * ellip, tr.h * vFlat, tr.crownR * 0.48 / ellip) * rScale;
    // Subtle sunlit top-crown warmth shift while strictly preserving the clone's genetic color family
    vec3 sprayCol = mix(tr.leafCol * vec3(0.92, 0.98, 0.95), tr.leafCol * vec3(1.10, 1.04, 0.92), u);
    // Split the larger masses into diverging sun shoots and shaded laterals.
    if(!shadowPass && startT < (refDetail?70.:45.)){
      float side = (rk>.5?1.:-1.);
      vec3 lateral=vec3(-sin(ang)*side,.24+rk,cos(ang)*side);
      vec3 tip=cPos+rad*lateral*(.38+.52*rk);
      vec3 inner=mix(spine,cPos,.61)-vec3(0,.29*rad.y,0);
      intersectAspenLimb(o,v,cPos,tip,.019,.005,tr.barkCol*.24,rk,false,t,norm,albedo,matId,occl);
      intersectAspenCluster(o,v,tip,rad*vec3(.62,.63,.56),sprayCol*1.09,tr.instHash+float(k)*.33+.5,u,tauP,false,refDetail,t,norm,albedo,matId,occl,shimmer);
      intersectAspenCluster(o,v,inner,rad*vec3(.78,.71,.75),sprayCol*.78,tr.instHash+float(k)*.42+.12,u,tauP,false,refDetail,t,norm,albedo,matId,occl,shimmer);
      rad*=vec3(.82,.62+.36*rk,.80);
    }
    intersectAspenCluster(o, v, cPos, rad, sprayCol, tr.instHash + float(k) * 0.27, u, tauP, shadowPass, refDetail,
                          t, norm, albedo, matId, occl, shimmer);
  }

  if (t < prevT) {
    // Diagnostic 1: Shared genetic clonal patch color (every tree in the same clone matches!)
    vec3 cPatch = categoricalHue(tr.cloneHash);
    // Subtle white ring accent if this stem is right near the clone's parent center
    float nearParent = 1.0 - band(1.8, 4.8, tr.distToParent);
    diag1 = mix(cPatch * (matId == 1 ? 0.65 : 1.0), vec3(1.0, 0.98, 0.85), nearParent * 0.55);

    // Diagnostic 2: Unique per-stem instance ID color (completely independent of clone!)
    float idHue = fract(hash12(tr.cellId * 1.73 + vec2(43.1, 19.7)));
    vec3 instCol = categoricalHue(idHue);
    // Modulate brightness slightly by age cohort (tall core stems brighter than young edge suckers)
    diag2 = instCol * (0.58 + 0.42 * tr.ageRank) * (matId == 1 ? 0.72 : 1.0);
  }
}

bool traceAspenForest(vec3 o, vec3 v, float limit, float maxRange, float tauP, bool shadowPass, bool refDetail,
                      out float t, out vec3 norm, out vec3 albedo, out int matId,
                      out float occl, out float shimmer, out vec3 diag1, out vec3 diag2) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  albedo = vec3(0.0);
  matId = 2;
  occl = 1.0;
  shimmer = 0.0;
  diag1 = vec3(0.0);
  diag2 = vec3(0.0);

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / TREE_CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * TREE_CELL - o.xz) / dir;
  vec2 delta = TREE_CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitAspenCell(o, v, id + vec2(float(k), float(j)), maxRange, tauP, shadowPass, refDetail,
                     t, norm, albedo, matId, occl, shimmer, diag1, diag2);
    }
  }

  int maxCells = shadowPass ? 16 : 66;
  for (int stepIdx = 0; stepIdx < 66; stepIdx++) {
    if (stepIdx >= maxCells) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxRange)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitAspenCell(o, v, id + vec2(sg.x, float(k)), maxRange, tauP, shadowPass, refDetail,
                       t, norm, albedo, matId, occl, shimmer, diag1, diag2);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitAspenCell(o, v, id + vec2(float(k), sg.y), maxRange, tauP, shadowPass, refDetail,
                       t, norm, albedo, matId, occl, shimmer, diag1, diag2);
      }
    }
  }
  return t < limit;
}

// Crisp autumn Rocky-Mountain sky
vec3 skyColor(vec3 v, vec3 sun, float tauP) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.043, 0.16, 0.34);
  vec3 horizon = mix(vec3(0.66, 0.74, 0.82), vec3(0.98, 0.78, 0.54), pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.48));
  c += vec3(0.56, 0.34, 0.14) * pow(s, 5.2) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.07);
  q = ROT * q * vec2(0.65, 1.38) + vec2(41.0, 9.0);
  vec2 drift = vec2(0.011 * sin(tauP), 0.003 * cos(tauP));
  q+=drift;
  q+=.19*vec2(fbm4(q*2.3),fbm3(q*2.9+7.));
  float cl = 0.55 * fbm4(q * 0.72) + 0.27 * fbm3(q * 2.4 + 3.2) + 0.18 * fbm4(q * 8.0);
  float clLit = 0.62 * fbm4((q + sun.xz * 0.10) * 0.72) + 0.26 * fbm3((q + sun.xz * 0.10) * 2.4 + 3.2);
  float vapor = band(0.526, 0.63, cl + .10*(fbm4(q*13.)-.5)) * band(0.015, 0.18, y);
  float lit = sat(0.34 + 2.65 * (cl - clLit) + 0.42 * pow(s, 2.0));
  vec3 cShadow = vec3(0.375, 0.429, 0.54);
  vec3 cLit = vec3(1.45, 1.19, .94);
  c = mix(c, mix(cShadow, cLit, lit), vapor * 0.82);
  c += vec3(0.58, 0.36, 0.15) * pow(s, 28.0) + vec3(2.0, 1.6, 1.05) * band(0.9995, 0.99992, s);
  return c;
}

// Root-collar contact AO under nearby aspen trunks so stems anchor naturally into leaf litter
float aspenGroundAO(vec2 q) {
  vec2 cid = floor(q / TREE_CELL);
  float ao = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      AspenInst tr = getAspen(cid + vec2(float(i), float(j)));
      if (!tr.valid) continue;
      float d = length(q - tr.root);
      ao = max(ao, (1.0 - band(0.12, 1.35, d)) * 0.94);
    }
  }
  return ao;
}

// Moraine terrain material: golden sedge meadow, clone-tinted fallen aspen leaves, granite till boulders, distant clonal tapestry
vec3 moraineMaterial(vec3 p, vec3 N, float px, CloneInfo ci, float hab) {
  vec2 q = p.xz;
  float f = fbm4(q * 0.12);
  float detailFade = 1.0 - band(0.03, 0.24, px);

  // Cured golden-ochre mountain meadow grass, russet bracken, & sagebrush in understory gaps
  vec3 grassGreen = vec3(0.082, 0.122, 0.038);
  vec3 grassGold = vec3(0.245, 0.162, 0.062);
  vec3 bracken = vec3(0.24, 0.095, 0.035);
  vec3 sage = vec3(0.145, 0.168, 0.118);
  vec3 meadow = mix(grassGreen, grassGold, band(0.26, 0.76, fbm3(q * 0.24)));
  meadow = mix(meadow, bracken, band(0.62, 0.86, fbm3(q * 0.18 - 3.4)) * 0.48);
  meadow = mix(meadow, sage, band(0.60, 0.86, fbm3(q * 0.11 + 5.7)) * 0.42);
  // Crisp grass tussocks & wind-combed meadow micro-texture
  float tussock = vnoise(q * vec2(12.5, 6.2)) * 0.6 + vnoise(q * 2.8) * 0.4;
  meadow *= 0.72 + (0.56*tussock+.28*vnoise(q*4.7)) * detailFade;

  // Clone-matched fallen aspen leaf litter concentrated underneath clonal canopies!
  vec3 humus = vec3(0.068, 0.048, 0.028);
  float leafFlakes = band(0.30, 0.72, vnoise(ROT * q * vec2(8.5, 12.2))) * detailFade;
  vec3 litter = mix(humus, ci.autumnCol * 0.42, 0.22 + 0.61 * leafFlakes);
  vec3 groundCol = mix(meadow, litter, band(0.18, 0.78, hab) * (0.55 + 0.40 * f));

  // Windrows of senescent leaves accumulate in pockets on the lee side.
  if(px<.03 && N.y>.64){
    float bed=band(.25,.8,fbm3(q*1.12+.24))*(.33+.67*hab);
    for(int j=0;j<3;j++){
      vec2 cellQ=ROT*q*7.2+float(j)*27.13;
      vec2 index=floor(cellQ);
      vec3 fleck=hash32(index+2.36);
      if(fleck.z>bed)continue;
      vec2 offset=fract(cellQ)-(.27+.46*fleck.xy);
      float phi=TAU*hash12(index+8.);
      vec2 uv=mat2(cos(phi),sin(phi),-sin(phi),cos(phi))*offset/(.128+.11*fleck.y);
      float r=length(uv*vec2(.76,1.+.21*uv.x));
      float coverage=1.-band(.74,1.12,r);
      vec3 fallen=mix(vec3(.19,.064,.015),vec3(.71,.39,.044),fleck.x);
      fallen*=.68+.45*band(-.1,.09,uv.y);
      groundCol=mix(groundCol,fallen,coverage*(1.-band(.009,.028,px)));
    }
  }

  // True 3D displaced weathered granite moraine erratic boulders (matches height()!) + dry till scree
  float knobRock = band(0.68, 0.86, fbm3(q * 0.048 + 9.2));
  vec3 till = mix(vec3(0.20, 0.19, 0.17), vec3(0.36, 0.34, 0.31), vnoise(q * 4.4));
  groundCol = mix(groundCol, till, knobRock * 0.42);
  float bH = abs(q.y) < 160.0 ? moraineErratics(q) : 0.0;
  if (bH > 0.03) {
    float lichen = band(0.54, 0.82, vnoise(q * 3.6 + 5.1)) * band(0.45, 0.88, N.y);
    vec3 boulderCol = mix(vec3(0.18, 0.185, 0.195), vec3(0.38, 0.36, 0.33), fbm3(q * 2.8));
    boulderCol = mix(boulderCol, vec3(0.24, 0.26, 0.11), lichen * 0.62);
    vec3 face=p*vec3(1.03,1.14,.97);
    float rind=(.62*foliageField(face*8.2+2.)+.38*foliageField(face.yzx*27.));
    float fissure=1.-band(.014,.064,abs(foliageField(face*3.8)-.42));
    boulderCol*=(.49+1.24*rind)*(1.-.44*fissure)*(.49+.51*band(.02,.34,bH));
    boulderCol+=vec3(.12,.097,.048)*band(.54,.74,rind);
    groundCol = mix(groundCol, boulderCol, band(0.03, 0.16, bH));
  }

  // Beyond explicit DDA forest range (~220 m), blend continuous clonal mosaic tapestry onto distant foothills
  float distTapestry = band(148.0, 213.0, length(q - EYE_HERO.xz)) * (1.0 - band(54.0, 82.0, p.y));
  vec3 canopyPatch = mix(vec3(0.045, 0.078, 0.042), ci.autumnCol * 0.34, sat(hab * .75));
  groundCol=mix(groundCol,canopyPatch*(.54+.62*f),distTapestry);

  // High rocky alpine ridges & thin early-October snow dusting on far horizon peaks
  float highRock = band(52.0, 88.0, p.y + 10.0 * (f - 0.5));
  float cliff = 1.0 - band(0.55, 0.84, N.y);
  vec3 granite = mix(vec3(0.060, 0.078, 0.115), vec3(0.205, 0.198, 0.20), fbm3(q * 0.08));
  groundCol = mix(groundCol, granite, sat(max(highRock * 0.86, cliff * band(28.0, 62.0, p.y))));

  float snow = band(135., 195., p.y + 43. * (f - 0.4)-18.*N.x) * band(0.68, 0.93, N.y);
  groundCol = mix(groundCol, vec3(0.84, 0.88, 0.93), snow * 0.85);
  float subalpine=band(152.,236.,length(q-EYE_HERO.xz))*(1.-band(60.,100.,p.y));
  return mix(groundCol, mix(vec3(.036,.054,.044),vec3(.098,.097,.062),f),subalpine*.78);
}

// Stephen Hill ACES fitted transform (MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

vec3 sampleGrove(vec2 coord) {
  float phase = fract(uTime / 3.0);
  float tauP = TAU * phase;

  vec3 eye = EYE_HERO;
  vec3 look = LOOK_HERO;
  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;
  if (effView == 1) {
    eye = EYE_CLOSE;
    look = LOOK_CLOSE;
  } else if (effView == 2) {
    eye = EYE_REV;
    look = LOOK_REV;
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
  eye.y = max(eye.y, height(eye.xz) + 1.2);

  vec2 uv = (2.0 * coord - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(fwd + (effView==1?.43:.44) * (uv.x * right + uv.y * up));

  // Lighting modes
  vec3 sunDir = SUN_HERO;
  vec3 sunCol = vec3(2.25, 1.78, 1.22);
  vec3 skyAmb = vec3(0.19, 0.271, 0.42);
  vec3 bounceCol = vec3(0.146, 0.115, 0.082);
  if (uLight == 1) {
    sunDir = vec3(0.26, 0.90, 0.35);
    sunCol = vec3(1.78, 1.74, 1.66);
  } else if (uLight == 2 || uLightMode == 2) {
    sunDir = vec3(0.88, 0.17, 0.44);
    sunCol = vec3(2.45, 1.52, 0.85);
    skyAmb = vec3(0.20, 0.29, 0.46);
  }
  if (uLightMode == 3) {
    sunDir = vec3(0.14, 0.22, 0.96);
    sunCol = vec3(2.55, 1.66, 0.92);
    skyAmb = vec3(0.22, 0.32, 0.48);
  }
  vec3 sun = normalize(sunDir);

  // Primary terrain raymarch
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 310.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxSteps = uReference ? 1300 : 760;
  for (int i = 0; i < 1300; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float stepScale = uReference ? 0.48 : 1.0;
    float minS = stepScale * max(UNIT * 0.0018, t * (i < (uReference ? 520 : 280) ? 0.0018 : 0.0055));
    float safeS = min(gap / (0.14 + max(0.0, -v.y) + (uReference ? SLOPE * 1.6 : (abs(p.z)<140.?1.65:SLOPE)) * length(v.xz)), FAR * 0.015);
    t += max(minS, safeS);
  }

  vec3 color = skyColor(v, sun, tauP);
  float maxForestRange = uReference ? 265.0 : 229.0;

  // Primary aspen forest intersection
  float fT, fOccl, fShim;
  vec3 fNorm, fAlb, fDiag1, fDiag2;
  int fMat;
  bool treeHit=traceAspenForest(eye, v, hit ? t : FAR, maxForestRange, tauP, false, uReference,
                       fT, fNorm, fAlb, fMat, fOccl, fShim, fDiag1, fDiag2);
  if (hit && !treeHit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float groundY = height(q);
    float footprint = max(0.0001, t / max(uResolution.y, 1.0));
    float e = max(t<35. && moraineErratics(q)>.03?.018:.062, footprint * 1.27);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    CloneInfo ci = queryClone(q);
    float gapReason;
    float hab = recruitmentHabitat(q, ci, gapReason);
    vec3 albedo = moraineMaterial(vec3(q.x, groundY, q.y), normal, footprint, ci, hab);
    float rootAO = t < 95.0 ? aspenGroundAO(q) : 0.0;

    // Subtle turf & boulder micro-bump
    float bumpScale = UNIT * 0.028;
    vec2 bq = q / bumpScale;
    float fade = 1.0 - band(0.10, 0.78, footprint / bumpScale);
    normal = normalize(normal + fade * 0.30 * vec3(vnoise(bq + 0.12) - vnoise(bq - 0.12), 0.0,
                                                   vnoise(bq + vec2(0.12, -0.12)) - vnoise(bq - vec2(0.12, -0.12))));

    // Terrain self-shadowing
    float vis = 1.0;
    float reach = UNIT * 0.025;
    for (int i = 0; i < 40; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz) + .035;
      vis = min(vis, sat(0.5 + g / (UNIT * 0.005 + reach * 0.06)));
      if (vis < 0.01) break;
      reach += clamp(g * 0.58, reach * 0.11 + UNIT * 0.008, reach * 0.28 + UNIT * 0.05);
    }

    // Dappled golden canopy shadows onto the moraine floor
    if (vis > 0.05 && t < 165.0) {
      float st, socc, ssh;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceAspenForest(p + normal * max(0.08, e * 0.7), sun, 38.0, 38.0, tauP, true, false,
                           st, sn, sa, sm, socc, ssh, sd1, sd2)) {
        float penumbra = band(2.0, 24.0, st);
        vis *= sat(0.08 + 0.16 * penumbra + 0.10 * vnoise(q * 1.8 + st * 0.15));
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    // Warm golden ambient bounce under autumn canopies + trunk-base contact darkening
    vec3 localBounce = mix(bounceCol, ci.autumnCol * 0.24, band(0.25, 0.85, hab) * 0.55);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.30 * hab) * (1.0 - 0.83 * rootAO) +
                 localBounce * (0.6 - 0.4 * normal.y) + sunCol * nd * vis * (1.0 - 0.81 * rootAO);
    if(t<230.) illum*=.58+.42*band(.29,.69,fbm3((q-p.y*sun.xz/sun.y)*.018+13.));
    color = albedo * illum;
    // Short bunchgrass and dry seed stems rooted on the local tangent plane.
    // Trace successively higher sections of stems between the eye and the soil.
    if (t<46. && normal.y>.62 && moraineErratics(q)<.035 && uDebug==0) {
      float pitch=max(.17,-v.y*.92-.20*dot(v,normal));
      float dry=band(.45,1.8,meadowSwale(q));
      float reachGrass=min(1.55,.36*normal.y/pitch);
      vec2 along=normalize(v.xz+vec2(.00001));
      vec2 across=vec2(-along.y,along.x);
      // Intersect leaning blades on vertical planes through individual tuft roots.
      for(int k=0;k<22;k++){
        float stepD=(float(k)+.5)*reachGrass/22.;
        vec2 foot=q-v.xz*stepD;
        vec2 lattice=ROT*foot*16.;
        vec2 id=floor(lattice);
        vec2 root=(id+.06+.88*hash22(id))*ROT/16.;
        float seed=hash12(id+13.);
        float clump=band(.27,.75,fbm3(root*1.33+1.3));
        float tuftNoise=vnoise(root*5.5+13.);
        clump*=.32+.88*band(.19,.73,tuftNoise);
        float H=(.016+.29*clump)*(.43+.73*seed)*(1.-.46*hab);
        float dh=dot(q-root,along)*pitch/max(.1,length(v.xz)*normal.y);
        float h=dh/H;
        if(h<=0.||h>=1.) continue;
        float sway=.09*sin(tauP-dot(root,vec2(.26,.094)));
        vec3 straw=mix(vec3(.047,.068,.016),vec3(.48,.28,.085),.04+.32*dry+.35*seed+.28*clump);
        float x=dot(q-root,across)-dh*h*(sway+.98*(seed-.44)+.50*(tuftNoise-.38));
        float w=.003*(1.-h*h)+.001;
        float d=min(abs(x),min(abs(x+.16*dh+.004),abs(x-.23*dh-.006)));
        float blade=1.-band(.0,w+.52*footprint,d);
        if(seed>.82 && h>.68){
          float awn=1.-band(.0,.009+.52*footprint,abs(x)+.0015*sin(h*90.+seed));
          blade=max(blade,awn*band(.68,.8,h));
          straw=mix(straw,vec3(.63,.41,.16),.60);
        }
        color=mix(color,straw*(illum+vec3(.24,.16,.07)*h)*(.28+.72*h+.29*seed),blade*.79*(1.-band(7.,21.,t)));
      }
    }

    float haze = 1.0 - exp(-t / HAZE*(1.+.59*band(175.,550.,t)));
    vec3 fogCol = mix(vec3(.354,.46,.61), skyColor(vec3(v.x, 0.045, v.z), sun, tauP) * 0.86, 0.26);
    color = mix(color, fogCol, haze);

    // Terrain diagnostic views
    if (uDebug == 1) {
      // Clonal territories below treeline + bright parent-center bullseyes + dark inter-clonal seams + blue-slate understory gaps
      float belowTreeline = 1.0 - band(54.0, 76.0, groundY);
      vec3 patchCol = categoricalHue(ci.cloneHash) * 0.42;
      float seamLine = 1.0 - band(0.35, 1.45, ci.seamDist);
      float parentRing = (1.0 - band(0.4, 1.3, abs(ci.distParent - 2.6))) + (1.0 - band(0.6, 1.5, ci.distParent));
      vec3 gapCol = vec3(0.16, 0.22, 0.30);
      vec3 diagGround = mix(patchCol, gapCol, band(0.35, 0.78, gapReason));
      diagGround = mix(vec3(0.20, 0.22, 0.26), diagGround, belowTreeline);
      diagGround *= 0.62 + 0.38 * normal.y;
      diagGround = mix(diagGround, vec3(0.06, 0.07, 0.09), seamLine * 0.88 * belowTreeline);
      diagGround = mix(diagGround, vec3(1.0, 0.96, 0.62), sat(parentRing) * (1.0 - band(0.6, 0.9, gapReason)) * belowTreeline);
      color = diagGround;
    } else if (uDebug == 2) {
      // Clean muted moraine elevation contours + clonal border ticks so individual stem instance IDs pop
      float contour = 1.0 - band(0.04, 0.12, abs(fract(groundY * 0.25) - 0.5));
      float seamTick = (1.0 - band(0.25, 0.85, ci.seamDist)) * band(0.2, 0.7, sin(q.x * 1.2 + q.y * 1.2));
      vec3 bg = vec3(0.18, 0.19, 0.21) * (0.58 + 0.42 * normal.y);
      bg = mix(bg, vec3(0.42, 0.44, 0.48), contour * 0.50);
      bg = mix(bg, vec3(0.85, 0.85, 0.85), seamTick * 0.45);
      color = bg;
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.12, 0.14, 0.18);
  }

  if(treeHit) {
    vec3 pos = eye + v * fT;
    float diffuse = max(0.0, dot(fNorm, sun));
    float wrapDiff = sat((dot(fNorm, sun) + 0.38) / 1.38);
    // Radiant golden subsurface leaf translucency (signature backlit autumn aspen glow!)
    float backTrans = fMat == 2 ? (0.09 + 0.91 * pow(sat(dot(v, sun)), 2.6)) * (0.35 + 0.65 * fOccl) : 0.0;

    float shadow = 1.0;
    for (int j = 1; j <= 5; j++) {
      float rch = float(j * j) * 1.5;
      vec3 a = pos + sun * rch;
      if (a.y < height(a.xz)) {
        shadow = 0.22;
        break;
      }
    }
    if (shadow > 0.25 && fT < 135.0) {
      float st, socc, ssh;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceAspenForest(pos + fNorm * 0.10 + sun * 0.14, sun, 24.0, 24.0, tauP, true, false,
                           st, sn, sa, sm, socc, ssh, sd1, sd2)) {
        shadow *= 0.12;
      }
    }

    vec3 amb = skyAmb * (0.60 + 0.40 * fNorm.y) * fOccl + bounceCol * (0.65 - 0.35 * fNorm.y);
    float dTerm = fMat == 2 ? wrapDiff : diffuse;
    if(fMat==2){
      // Subpixel shoots receive a mixture of beam and skylight.
      float footprint=band(.035,.17,fT/uResolution.y);
      shadow=mix(shadow,.43+.22*fOccl,footprint*.43);
      dTerm=mix(dTerm,.53,footprint*.26);
    }
    // Trembling leaf specular glint
    vec3 hv = normalize(sun - v);
    float leafSpec = fMat == 2 ? pow(max(dot(fNorm, hv), 0.0), 22.0) * fShim * shadow * 0.42 : 0.0;
    // Broken cloud shadow crosses the near shoulder.
    float skyWindow=band(.29,.69,fbm3((pos.xz-pos.y*sun.xz/sun.y)*.018+13.));
    shadow*=.24+.76*skyWindow;
    vec3 treeCol = fAlb * (amb + shadow * sunCol * (0.14 + 0.86 * dTerm) * fOccl) +
                   fAlb * sunCol * vec3(1.45, 1.15, 0.45) * backTrans * shadow * 0.68 +
                   sunCol * leafSpec;

    float haze = 1.0 - exp(-fT / HAZE);
    vec3 fogCol = mix(vec3(.354,.46,.61), skyColor(vec3(v.x, 0.045, v.z), sun, tauP) * 0.86, 0.26);
    color = mix(treeCol, fogCol, haze);

    if (uDebug == 1) {
      float shade = 0.56 + 0.44 * sat(dot(fNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = fDiag1 * shade;
    } else if (uDebug == 2) {
      float shade = 0.58 + 0.42 * sat(dot(fNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = fDiag2 * shade;
    }
  }

  // Tone mapping & strict neutral grayscale contract
  if (uDebug == 0) {
    color = aces(color * 1.08);
    color = mix(vec3(0.008), color, 0.992);
  }
  vec3 srgb = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
    srgb = vec3(g);
  }
  return clamp(srgb,0.,1.);
}
void main(){
  vec3 sum=vec3(0.);
  for(int i=0;i<3;i++){
    vec2 tap=i==0?vec2(-.31,-.20):i==1?vec2(.32,-.16):vec2(-.01,.36);
    sum+=sampleGrove(gl_FragCoord.xy+tap);
  }
  fragColor=vec4(sum/3.,1.);
}
