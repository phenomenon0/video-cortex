#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-46-alpine-cushion-exposure
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum and cellular Voronoi distance adapted from Inigo Quilez (MIT).
// Alpine fellfield periglacial geomorphology, topographic + boulder-lee wind shelter,
// snow-persistence niche filter, crevice cushion placement, clonal flowering rings,
// and windward dieback scour are original derivations.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// High-alpine fellfield (~3000 m): frost-shattered granite/gneiss blockfields (felsenmeer),
// cellular scree gravel pavement, persistent lee-hollow snowbanks, moraine ridges, and distant
// glaciated horn peaks. Local slope, topographic + boulder-lee wind shelter, and snow persistence
// govern deterministic world-space placement of ellipsoid cushion plants (Silene acaulis /
// Saxifraga) inside boulder crevices, complete with clonal flowering rings and windward scour.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the hero frame):
//   uView      : 0 = hero fellfield overlook across blockfield, snowbank & alpine peaks,
//                1 = close-up on boulder-crevice cushion hummocks, clonal flowering rings & scour,
//                2 = reverse view from snowbank rim looking back up the rocky fellfield shoulder
//   uCamMode   : 1 = close-up framing (aliases uView == 1 when uView == 0)
//   uLightMode : 0 = crisp high-alpine morning sun, 1 = strict neutral grayscale (R==G==B),
//                2 = low grazing raking light across boulders & cushions, 3 = backlit alpine glow
//   uLight     : 0 = default sun, 1 = high midday alpine sun, 2 = alternate warm low side sun
//   uOpen      : > 0.5 recedes persistent snowbanks (late-summer melt) to expose snowbed limits
//   uDebug     : 0 = beauty,
//                1 = microclimate niche diagnostic (R = wind scour exposure, B = snow persistence,
//                    G/gold = combined slope/lee/snow cushion habitat suitability),
//                2 = landform & cushion structure diagnostic (blockfield boulders, scree pavement,
//                    snowbanks, cushion vegetative dome / clonal flower ring / wind-scour scar)
//   uSlide     : lateral camera translation in metres
//   uReference : finer terrain/boulder/cushion traversal and micro-rosette detail
//   uTime      : elapsed seconds (seamless 3.0s spindrift & cloud-veil loop; hero at t = 1.2)
//   uEye, uTarget : custom world-space camera when length(uEye - uTarget) > 0.001
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform int uView;
uniform int uLight;
uniform int uDebug;
uniform float uSlide;
uniform bool uReference;
uniform vec3 uEye;
uniform vec3 uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float hash3(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.zyx + 31.32);
  return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float vnoise3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n00 = mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x);
  float n10 = mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x);
  float n01 = mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x);
  float n11 = mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x);
  return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}

// Compact 2D Voronoi returning (F1 cell dist, edge dist, cell hash) for scree clasts & map lichen (Quilez, MIT)
vec3 voronoi2(vec2 x) {
  vec2 n = floor(x), f = x - n;
  vec2 mg = vec2(0.0), mr = vec2(0.0);
  float md = 8.0, cid = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash2(n + g);
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; mg = g; cid = hash(n + g + vec2(7.3, 19.1)); }
    }
  }
  float me = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = mg + vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash2(n + g);
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        me = min(me, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  return vec3(sqrt(md), me, cid);
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm4(vec2 p) {
  return 0.52 * vnoise(p) +
         0.26 * vnoise(R2 * p * 2.03 + vec2(17.1, -8.3)) +
         0.14 * vnoise(p * 4.19 + vec2(-8.3, 12.7)) +
         0.08 * vnoise(R2 * p * 8.37 + vec2(3.1, -5.4));
}
float fbm3(vec2 p) {
  return 0.58 * vnoise(p) +
         0.28 * vnoise(R2 * p * 2.05 + vec2(11.2, -4.7)) +
         0.14 * vnoise(p * 4.13 + vec2(-4.7, 9.1));
}
float ridge(vec2 p) {
  float s = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.0025);
}

// ---------------------------------------------------------------------------
// Alpine Fellfield Geomorphology, Snow Persistence & Wind Direction (metres)
// ---------------------------------------------------------------------------
const float FAR   = 1120.0;
const float SLOPE = 3.25;
const float HAZE  = 1350.0;

// Prevailing alpine wind blowing from west-northwest toward east-southeast
const vec2 WIND_DIR = vec2(0.89443, -0.44721);

const vec3 EYE     = vec3(.92, .67, -6.49);
const vec3 LOOK    = vec3(-1.85, .67, 1.0);
// Intimate macro close-up on hero gneiss boulders, lee crevice, clonal rings, wind scour & scree clasts
const vec3 CLOSE   = vec3(.72, .68, -5.45);
const vec3 CLOOK   = vec3(0.39, 0.185, -4.91);
const vec3 REVERSE = vec3(8.5, 3.6, 26.5);
const vec3 RLOOK   = vec3(-1.2, 1.3, -6.0);
const vec3 SUN_DEF = vec3(0.78, 0.40, 0.23);

// Frost-shattered fellfield ridge + lee glacial hollow + single unified alpine cirque massif
// (connected by broad shoulders, descending lateral spurs, and a wide central glacial saddle).
float rockHeight(vec2 p) {
  if(p.y<48.) {
    vec2 a=(p-vec2(6.5,20.5))/vec2(14.5,11.5);
    vec2 b=(p-vec2(-8.5,26.5))/vec2(11.5,8.8);
    return 2.1*(1.-band(-14.,14.,p.y))-.055*clamp(p.y,-20.,30.)+
        2.9*(1.-band(-20.,-2.,p.x))*(1.-band(18.,56.,p.y))
        -2.35*exp(-dot(a,a)*.85)-1.45*exp(-dot(b,b)*.88)
        +1.60*fbm4(p*.042+vec2(2.3,-4.1))+.36*ridge(p*.14+vec2(-1.8,3.2))+.08*fbm3(p*.56);
  }
  float fgShoulder = 2.1 * (1.0 - band(-14.0, 14.0, p.y)) - 0.055 * clamp(p.y, -20.0, 30.0);
  float westCrest = 2.9 * (1.-band(-20.,-2.,p.x)) * (1.0 - band(18.0, 56.0, p.y));
  // One unified sweeping concave lee snow-hollow curving diagonally across midground (no isolated round puddles)
  vec2 hRel = (p - vec2(6.5, 20.5)) / vec2(14.5, 11.5);
  float leeHollow = -2.35 * exp(-dot(hRel, hRel) * 0.85);
  // Connected lee trough tail extending uphill-left along the lee of westCrest
  vec2 hTail = (p - vec2(-8.5, 26.5)) / vec2(11.5, 8.8);
  float leeHollow2 = -1.45 * exp(-dot(hTail, hTail) * 0.88);

  // Mid-far periglacial moraine spurs & glacial valley rim (z in 52..170 m)
  float moraineBand = band(48.0, 95.0, p.y) * (1.0 - band(148.0, 215.0, p.y));
  float moraineSpurs = moraineBand * (12.8 * ridge(p * 0.022 + vec2(2.1, -3.4)) -
                                      9.5 * exp(-sq((p.x - 8.0) / 58.0)));
  // Glacial cirque basin floor cradled in front of the curved headwall
  float cirqueBasin = -8.5 * band(100.0, 175.0, p.y) * (1.0 - band(225.0, 305.0, p.y));

  float undul = 1.60 * fbm4(p * 0.042 + vec2(2.3, -4.1)) + 0.36 * ridge(p * 0.14 + vec2(-1.8, 3.2));
  float gravel = 0.08 * fbm3(p * 0.56);

  // Single unified alpine cirque amphitheater: curved horseshoe headwall connected by broad shoulders,
  // wide central glacial saddle, and descending lateral arête spurs sitting cleanly under alpine sky.
  float arcZ = 355.0 - 0.0016 * clamp(p.x * p.x, 0.0, 52000.0);
  float headwallRise = band(arcZ - 155.0, arcZ + 25.0, p.y);
  // Broad crest profile: wide central saddle (~31 m) rising smoothly to broad left (~52 m) & right (~58 m) shoulders
  float horn=max(0.,68.-abs(p.x-101.)*.79);
  float flank=max(0.,47.-abs(p.x+192.)*.95);
  float knife=max(0.,44.-abs(p.x-42.)*.68);
  vec2 g=vec2(p.x-.28*p.y,p.y)*vec2(.039,.016);
  float ribs=ridge(g+fbm3(p*.024)*.47);
  float fineCrag=.6*ribs+.4*ridge(g*2.4);
  float headwallH=9.+max(horn,max(flank,knife))+21.*fineCrag+4.*ridge(p*.13);
  float crestRoll = 1.0 - 0.35 * band(arcZ + 55.0, arcZ + 220.0, p.y);

  // Descending lateral cirque spurs projecting forward from the left and right shoulders into the basin
  float spurL1 = exp(-sq((p.x + 118.0 + 0.36 * (p.y - 245.0)) / 38.0)) *
                 band(165.0, 275.0, p.y) * (1.0 - band(315.0, 390.0, p.y));
  float spurR1 = exp(-sq((p.x - 125.0 - 0.40 * (p.y - 250.0)) / 42.0)) *
                 band(170.0, 280.0, p.y) * (1.0 - band(320.0, 395.0, p.y));
  float spurMid = exp(-sq((p.x + 28.0 + 0.24 * (p.y - 270.0)) / 34.0)) *
                  band(205.0, 300.0, p.y) * (1.0 - band(335.0, 405.0, p.y));
  float lateralSpurs = (18.0 * spurL1 + 20.0 * spurR1 + 12.0 * spurMid) * (0.72 + 0.42 * fineCrag);

  // Tapered moraine crest on the eastern flank of the trough.
  moraineSpurs+=moraineBand*(19.*band(-25.,98.,p.x+.39*(p.y-90.))+3.*ridge(p*.11)+1.9*ridge(p*.26));
  float cirqueMassif = headwallRise * crestRoll * headwallH + lateralSpurs;

  return fgShoulder + westCrest + leeHollow + leeHollow2 + moraineSpurs + cirqueBasin +
         undul + gravel + cirqueMassif;
}

float snowPersistIndex(vec2 p) {
  if(p.y<0.)return 0.;
  // Single wind-sculpted topographic lee snowdrift ribbon tucked into the concave lee hollow
  // (connected lee drift + irregular wind-blown tongues; zero floating isolated ridge blobs!).
  vec2 wUV = vec2(dot(p, WIND_DIR), dot(p, vec2(-WIND_DIR.y, WIND_DIR.x)));
  float windWarp = 3.8 * (fbm3(wUV * vec2(0.065, 0.14) + vec2(2.3, -1.7)) - 0.5);
  vec2 qDrift = p + WIND_DIR * windWarp + vec2(-WIND_DIR.y, WIND_DIR.x) * (2.2 * (fbm3(p * 0.09) - 0.5));

  // Primary lee drift ribbon following the curved hollow from (-9, 27) across (6, 20) to (18, 12)
  vec2 hRel = (qDrift - vec2(6.5, 20.5)) / vec2(14.5, 10.5);
  float h1 = exp(-dot(hRel, hRel) * 0.85);
  vec2 h2 = (qDrift - vec2(-8.2, 26.2)) / vec2(11.5, 8.2);
  float h2v = 0.92 * exp(-dot(h2, h2) * 0.90);
  // Subtle connecting wind-tail bridge between the two hollows so snow reads as one lee snowbank system
  vec2 hBridge = (qDrift - vec2(-1.5, 23.2)) / vec2(8.5, 6.2);
  float hB = 0.78 * exp(-dot(hBridge, hBridge) * 0.95);
  // Lee drift tucked tightly along the far-right slope margin (outside reverse foreground center)
  vec2 h3 = (qDrift - vec2(17.5, 11.5)) / vec2(8.2, 10.0);
  float h3v = 0.82 * exp(-dot(h3, h3) * 0.92);

  float hHere = rockHeight(p);
  float hUp = rockHeight(p - WIND_DIR * 9.0);
  float topoLee = band(0.1, 2.8, hUp - hHere);

  // Multi-scale feathery drift breakup along snow margins
  float driftNoise = 0.62 * fbm3(wUV * vec2(0.075, 0.16) + vec2(5.1, -2.9)) +
                     0.38 * fbm3(p * 0.28 + vec2(-3.4, 6.1));
  float raw = max(max(h1, h2v), max(hB, h3v)) * (0.70 + 0.48 * driftNoise) +
              0.24 * topoLee * driftNoise;
  float windScour = (1.-band(-14.,-3.5,p.x)) * (1.0 - band(16.0, 38.0, p.y));
  // Keep distant ridge beyond z = 40..165 and exposed far-west flank clean of floating snow slivers
  float midClean = (1.0 - band(38.0, 56.0, p.y) * (1.0 - band(165.0, 210.0, p.y))) *
                   band(-22.0, -11.0, p.x);
  float alpineSnow = band(175.0, 265.0, p.y) * band(10.0, 52.0, hHere) * (0.48 + 0.52 * driftNoise);
  float meltShift = (uOpen > 0.5) ? 0.17 : 0.0;
  return sat(max((raw - windScour * 0.68) * midClean, alpineSnow * 0.66) - meltShift);
}

float snowDepth(vec2 p) {
  if (p.y > 56.0 || p.y<0. || abs(p.x)>42.) return 0.0;
  float sp = snowPersistIndex(p);
  float mask = band(0.50, 0.88, sp);
  if (mask <= 0.001) return 0.0;
  vec2 wUV = vec2(dot(p, WIND_DIR), dot(p, vec2(-WIND_DIR.y, WIND_DIR.x)));
  float sastrugi = 0.065 * (fbm3(wUV * vec2(0.32, 1.15)) - 0.5);
  return max(0.0, mask * (0.62 + 0.48 * sp) + sastrugi * mask);
}

// Interlocking talus. Each size class has its own cleavage and burial depth.
float chip(vec2 p){
 vec2 id=floor(p); vec2 h=hash2(id);
 vec2 q=fract(p)-.5-.27*(h-.5);
 float a=h.x*6.28;
 q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
 float edge=max(abs(q.x),max(abs(q.y)*(1.12+h.y),abs(q.x*.63-q.y)));
 return clamp((.36-edge)*3.,0.,.29+.38*h.x+q.x*.43);
}
float rubble(vec2 p){
 vec2 q=p+.045*vec2(vnoise(p*2.),vnoise(p*2.+9.));
 float deposit=band(.24,.69,fbm3(p*1.15));
 return max(chip(q*2.65)*.194*deposit,max(.068*chip(R2*p*6.1),.032*chip(p*15.7)))+.009*vnoise(p*45.);
}
float moraine(vec2 p){
 return band(-3.,9.,p.y)*(1.-band(56.,120.,p.y))*
   (.68*ridge(p*.27)+.29*ridge(p*.74)+.14*ridge(p*1.75)
    +1.36*band(23.,55.,p.y)*ridge(p*vec2(.23,.086)))
    *band(.18,.65,fbm3(p*.053+3.));
}
float height(vec2 p) {
  float snow=snowDepth(p);
  float debris=p.y<29.?rubble(p)*.51*(1.-band(1.,29.,p.y)):0.;
  if(p.y> -3.&&p.y<120.)debris+=moraine(p);
  return rockHeight(p)+max(snow,debris);
}

vec3 terrainNormal(vec2 q, float eps) {
  vec2 dx = vec2(eps, 0.0);
  float hx = height(q + dx) - height(q - dx);
  float hz = height(q + dx.yx) - height(q - dx.yx);
  return normalize(vec3(-hx, 2.0 * eps, -hz));
}

// ---------------------------------------------------------------------------
// Explicit Hero Foreground Blockfield Cluster (Zero Grid-Edge Clipping!)
// ---------------------------------------------------------------------------
const int NUM_HERO_BLOCKS = 7;
void getHeroBoulder(int i, out vec2 posXZ, out vec3 rad, out float yaw, out float seed) {
  if (i == 0) { posXZ = vec2(-0.55, -4.45); rad = vec3(0.90, 0.60, 0.57); yaw = 0.45; seed = 0.37; return; }
  if (i == 1) { posXZ = vec2(-2.35, -6.75); rad = vec3(0.76, 0.46, 0.62); yaw = 1.25; seed = 0.71; return; }
  if (i == 2) { posXZ = vec2( 1.85, -3.55); rad = vec3(0.95, 0.29, 0.51); yaw = 2.20; seed = 0.53; return; }
  if (i == 3) { posXZ = vec2(-3.65, -1.15); rad = vec3(0.68, 0.61, 0.35); yaw = 0.88; seed = 0.84; return; }
  if (i == 4) { posXZ = vec2( 1.35, 0.35); rad = vec3(0.81, 0.32, 0.46); yaw = 1.72; seed = 0.24; return; }
  if (i == 5) { posXZ = vec2( 3.65, -5.85); rad = vec3(0.72, 0.44, 0.58); yaw = 2.80; seed = 0.62; return; }
  posXZ = vec2(-0.15, -7.85); rad = vec3(0.64, 0.38, 0.52); yaw = 0.22; seed = 0.91;
}

// ---------------------------------------------------------------------------
// Procedural Blockfield Grid (Strictly Inset Inside 3.4m Cells -> Zero Slicing!)
// ---------------------------------------------------------------------------
const float BLOCK_CELL = 3.40;

bool gridBoulderInCell(vec2 id, out vec2 posXZ, out vec3 rad, out float yaw, out float seed) {
  seed = hash(id + vec2(17.3, -29.1));
  posXZ = (id + 0.30 + 0.40 * hash2(id + vec2(-11.4, 23.8))) * BLOCK_CELL;
  if (length(posXZ - vec2(0.0, -4.6)) < 5.0) return false;
  if (length(posXZ - vec2(-2.4, -12.4)) < 2.6) return false;
  if (length(posXZ - vec2(1.52, -7.25)) < 1.8) return false;
  if (posXZ.y < -15.0 || posXZ.y > 56.0 || abs(posXZ.x) > 38.0) return false;
  // Snow buries the base. A cheap hollow test rejects the deepest drifts.
  vec2 lee=(posXZ-vec2(6.5,20.5))/vec2(11.,7.);
  if(dot(lee,lee)<.78 && uOpen<=.5)return false;

  vec2 runout=vec2(posXZ.x-.47*posXZ.y,posXZ.y);
  float fieldDens = fbm3(runout * vec2(.142,.049) + vec2(3.7, -6.2));
  fieldDens-=.17*band(14.,34.,posXZ.y);
  if (seed > band(.36,.65,fieldDens)) return false;

  float s2 = hash(id + vec2(41.2, 7.9));
  float s3 = hash(id + vec2(9.8, 63.4));
  float sc = mix(.115,.84,s2*s2)*(.57+.56*fieldDens);
  rad = vec3(sc * (0.90 + 0.18 * s3), sc * (0.32 + 0.54 * seed), sc * (0.46 + 0.49 * (1.0 - s3)));
  yaw = s3 * 2.7 + 4.*fieldDens;
  return true;
}

// ---------------------------------------------------------------------------
// Three Ecological Niche Drivers: Slope, Lee Shelter, Snow Persistence
// ---------------------------------------------------------------------------
float slopeFactor(vec2 p) {
  float h0 = rockHeight(p);
  float sx = rockHeight(p + vec2(0.7, 0.0)) - h0;
  float sz = rockHeight(p + vec2(0.0, 0.7)) - h0;
  float g = length(vec2(sx, sz)) / 0.7;
  return 1.0 - band(0.32, 0.58, g);
}

float evalBoulderWake(vec2 p, vec2 bp, vec3 br) {
  vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);
  vec2 rel = p - bp;
  float along = dot(rel, WIND_DIR);
  float across = abs(dot(rel, windSide));
  float rHoriz = max(br.x, br.z);
  if (along > -0.25 * rHoriz && along < 2.6 * rHoriz && across < 1.35 * rHoriz) {
    return (1.0 - band(0.35 * rHoriz, 2.5 * rHoriz, max(0.0, along))) *
           (1.0 - band(0.55 * rHoriz, 1.35 * rHoriz, across)) *
           band(0.24, 0.58, br.y + 0.16);
  }
  return 0.0;
}

float leeShelter(vec2 p) {
  if(p.y>75.)return 0.;
  float h0 = rockHeight(p);
  float hUp1 = rockHeight(p - WIND_DIR * 5.0);
  float hUp2 = rockHeight(p - WIND_DIR * 14.0);
  float topoShel = sat(0.36 + 0.28 * (hUp1 - h0) + 0.12 * (hUp2 - h0));
  float crestPenalty = (1.-band(-13.5,-3.,p.x)) * (1.0 - band(14.0, 34.0, p.y));
  topoShel = sat(topoShel - 0.44 * crestPenalty);

  float boulderShel = 0.0;
  if (length(p - vec2(0.0, -4.6)) < 8.0) {
    for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
      vec2 bp; vec3 br; float by, bs;
      getHeroBoulder(i, bp, br, by, bs);
      boulderShel = max(boulderShel, evalBoulderWake(p, bp, br));
    }
  }
  vec2 c0 = floor(p / BLOCK_CELL);
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      vec2 bp; vec3 br; float by, bs;
      if (gridBoulderInCell(c0 + vec2(float(dx), float(dy)), bp, br, by, bs)) {
        boulderShel = max(boulderShel, evalBoulderWake(p, bp, br));
      }
    }
  }
  return sat(max(topoShel * 0.58, 0.32 * topoShel + 0.80 * boulderShel));
}

float cushionNiche(vec2 p) {
  float sl = slopeFactor(p);
  float sh = leeShelter(p);
  float sp = snowPersistIndex(p);
  float snowWin = band(0.06, 0.22, sp) * (1.0 - band(0.46, 0.62, sp));
  float shelterDrive = band(0.24, 0.76, sh);
  return sat(sl * shelterDrive * mix(snowWin, 1.0 - band(0.48, 0.62, sp), 0.48 * sh));
}

// Ground-contact ambient occlusion anchoring hero blockfields & crevice cushions into scree
float fellfieldContactAO(vec2 q) {
  float ao = 1.0;
  if (length(q - vec2(0.0, -4.6)) < 10.0) {
    vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);
    for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
      vec2 bp; vec3 br; float by, bs;
      getHeroBoulder(i, bp, br, by, bs);
      float rH = max(br.x, br.z);
      ao = min(ao, band(rH * 0.75, rH * 1.45, length(q - bp)));
      vec2 cPos = bp + WIND_DIR * (rH * 0.92 + 0.16) + windSide * (0.22 * rH);
      ao = min(ao, band(0.28, 0.88, length(q - cPos)));
    }
  }
  return mix(0.42, 1.0, ao);
}

// ---------------------------------------------------------------------------
// Angular Frost-Shattered Granite/Gneiss Boulder SDF + Cellular Map Lichen
// ---------------------------------------------------------------------------
float sdAngularBoulder(vec3 p, vec3 rad, float seed) {
  vec3 q = p / rad;
  q.y+=q.x*(seed-.47)*.83+q.z*.26;
  vec3 a=abs(q);
  float k=max(max(a.x*.96,a.y),max(a.z, dot(a,vec3(.56,.32,.59))));
  k=max(k,abs(q.x*.48-q.y*.63+q.z*.35));
  float d=(k-.91)*min(rad.x,min(rad.y,rad.z))*.77;
  vec3 n1 = normalize(vec3(0.68, 0.64, 0.35 * sin(seed * 9.0)));
  vec3 n2 = normalize(vec3(-0.58, 0.68, -0.44 * cos(seed * 7.0)));
  vec3 n3 = normalize(vec3(0.22 * cos(seed * 13.0), 0.82, -0.52));
  float p1 = dot(q, n1) - (0.82 + 0.10 * sin(seed * 11.0));
  float p2 = dot(q, n2) - (0.84 + 0.10 * cos(seed * 5.0));
  float p3 = dot(q, n3) - (0.80 + 0.10 * sin(seed * 17.0));
  float planeCut = max(p1, max(p2, p3)) * min(rad.x, min(rad.y, rad.z)) * 0.72;
  d = max(d, planeCut);
  // Crisp gneiss cleavage ridges & crystalline frost pitting
  float joint=abs(q.x+.43*q.z-(seed-.16)*q.y-.29+.054*vnoise3(p*12.));
  float fracture=(1.-band(.004,.049,joint))*.029*(1.-band(.4,.53,seed));
  float rough=fracture+.032*(vnoise3(p*5.+seed)-.5)+.014*(vnoise3(p*16.)-.5)+.01*(vnoise3(p*43.)-.5);
  return d + rough;
}

bool intersectBoulder(vec3 o, vec3 v, vec2 posXZ, vec3 rad, float yaw, float seed, bool shadowOnly,
                      inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int objType) {


  float baseY = rockHeight(posXZ)+moraine(posXZ) + rad.y * 0.36;
  vec3 center = vec3(posXZ.x, baseY, posXZ.y);
  float boundR = length(rad) * 1.08;
  vec3 oc = o - center;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - boundR * boundR);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, -proj - sqD);
  float t1 = min(tBest, -proj + sqD);
  if (t1 <= t0) return false;

  float cs = cos(yaw), sn = sin(yaw);
  mat2 rot = mat2(cs, -sn, sn, cs);
  float t = t0;
  int steps = shadowOnly ? 22 : (uReference ? 58 : 42);
  for (int i = 0; i < 64; i++) {
    if (i >= steps || t > t1) break;
    vec3 lp = (o + v * t) - center;
    lp.xz = rot * lp.xz;
    float d = sdAngularBoulder(lp, rad, seed);
    if (d < 0.004) {
      tBest = t;
      if (!shadowOnly) {
        const vec2 k = vec2(1.0, -1.0);
        const float e = 0.006;
        vec3 nLoc = normalize(k.xyy * sdAngularBoulder(lp + k.xyy * e, rad, seed) +
                              k.yyx * sdAngularBoulder(lp + k.yyx * e, rad, seed) +
                              k.yxy * sdAngularBoulder(lp + k.yxy * e, rad, seed) +
                              k.xxx * sdAngularBoulder(lp + k.xxx * e, rad, seed));
        mat2 invRot = mat2(cs, sn, -sn, cs);
        vec3 baseN = normalize(vec3((invRot * nLoc.xz).x, nLoc.y, (invRot * nLoc.xz).y));

        vec3 wp = o + v * t;
        // High-frequency crystalline granite micro-normal
        vec3 gn = vec3(vnoise3(wp * 22.0 + vec3(0.2, 0, 0)) - vnoise3(wp * 22.0 - vec3(0.2, 0, 0)),
                       vnoise3(wp * 22.0 + vec3(0, 0.2, 0)) - vnoise3(wp * 22.0 - vec3(0, 0.2, 0)),
                       vnoise3(wp * 22.0 + vec3(0, 0, 0.2)) - vnoise3(wp * 22.0 - vec3(0, 0, 0.2)));
        nBest = normalize(baseN + 0.63 * gn);

        float grain = 0.58 * vnoise3(wp * 4.8 + vec3(seed * 7.0)) + 0.42 * vnoise3(wp * 13.5);
        float feldspar = vnoise3(wp * 34.0);
        // Crystalline gneiss/granite with dark biotite bands & warm rust weathering
        vec3 bed=wp*vec3(6.,29.,8.);
        bed.y+=wp.x*9.+grain*3.;
        float mica=vnoise3(bed)+.38*(vnoise3(bed*3.)-.5);
        float crystal=mix(.59*vnoise3(wp*259.)+.41*vnoise3(wp*508.),.5,band(1.3,5.,t));
        float fissure=abs(lp.x/rad.x+.43*lp.z/rad.z-(seed-.16)*lp.y/rad.y-.29+.054*vnoise3(lp*12.));
        float seam=abs(vnoise3(bed*.61+mica*.31+crystal*.08)-.46);
        vec3 granite=mix(vec3(.083,.089,.10),vec3(.205,.182,.156),band(.21,.81,mica));
        granite=mix(granite,vec3(.44,.41,.37),band(.74,.85,mica)*feldspar);
        granite*=mix(.54,1.,band(.01,.065,seam));
        granite*= (.14+1.72*crystal)*(.86+.28*grain)*(.83+.34*feldspar)*mix(.14,1.,max(band(.4,.53,seed),band(.006,.044,fissure)))*(.52+.48*band(-.3,.3,lp.y));
        // Fine crusty Rhizocarpon geographicum alpine map lichen mosaic (domain-warped, zero oval dots!)
        vec3 lv=vec3(vnoise3(wp*94.),vnoise3(wp*137.),vnoise3(wp*71.));
        float colony = band(0.04, 0.55, baseN.y) *
                       band(0.52, 0.65, vnoise3(wp * 3.4 + vec3(seed * 11.0)) + 0.22 * (vnoise3(wp * 8.5) - 0.5));
        float areole = (1.0 - band(0.39, 0.56, lv.x)) * step(0.24, lv.z);
        float prothallus = (1.0 - band(0.24, 0.51, lv.y));
        vec3 mapLichen = mix(vec3(0.144, 0.156, 0.045), vec3(0.31, 0.232, 0.052), feldspar);
        mapLichen = mix(mapLichen, vec3(0.045, 0.045, 0.042), prothallus * 0.78);

        float dLich = band(0.60, 0.78, vnoise3(wp * 5.8 - vec3(seed * 5.0))) * band(0.2, 0.65, baseN.y);
        cBest = mix(granite, vec3(0.068, 0.062, 0.055), dLich * 0.52);
        cBest = mix(cBest, mapLichen, (1.-band(6.,18.,t))*colony * (0.12 + 0.88 * areole) * 0.82);
      }
      objType = 1;
      return true;
    }
    t += max(0.001, d * 0.71);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Ellipsoid Alpine Cushion Hummocks (Clonal Flowering Rings + Bare Wind Scour)
// ---------------------------------------------------------------------------
bool intersectCushion(vec3 o, vec3 v, vec2 posXZ, vec3 rad, float seed, float exposure,
                      bool shadowOnly, inout float tBest, inout vec3 nBest, inout vec3 cBest,
                      inout int objType, inout int cushZone) {


  float gY = rockHeight(posXZ)+moraine(posXZ);
  if(snowDepth(posXZ)>.055)return false;
  vec2 ex=vec2(.24,0.);
  vec3 gN=normalize(vec3(rockHeight(posXZ-ex)-rockHeight(posXZ+ex),.48,rockHeight(posXZ-ex.yx)-rockHeight(posXZ+ex.yx)));
  vec3 center = vec3(posXZ.x, gY - rad.y * 0.025, posXZ.y);
  float boundR = max(rad.x, max(rad.y, rad.z)) * 1.32;
  vec3 oc = o - center;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - boundR * boundR);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, -proj - sqD);
  float t1 = min(tBest, -proj + sqD);
  if (t1 <= t0) return false;

  vec3 cUp = normalize(mix(vec3(0.0, 1.0, 0.0), gN, 0.86));
  vec3 cRight = normalize(cross(vec3(0.0, 0.0, 1.0), cUp));
  vec3 cFwd = cross(cUp, cRight);

  float t = t0;
  int steps = shadowOnly ? 38 : (uReference ? 64 : 60);
  for (int i = 0; i < 64; i++) {
    if (i >= steps || t > t1) break;
    vec3 wp = o + v * t;
    vec3 rel = wp - center;
    vec3 lp = vec3(dot(rel, cRight), dot(rel, cUp), dot(rel, cFwd));
    vec3 q = lp / rad;
    float rNorm=length(q.xz);
    float lobe=.386*(vnoise3(lp*7.+seed*17.)-.5)+.135*(vnoise3(lp*17.)-.5);
    float ros=.010*(vnoise3(wp*49.)-.5)+.006*(vnoise3(wp*130.)-.5);
    float intoWind=dot(normalize(rel.xz+vec2(.00001)),-WIND_DIR);
    float scourMask=band(.69-.41*exposure,.89-.41*exposure,intoWind+.98*(vnoise3(wp*12.)-.5))*band(.35,.83,rNorm);
    // Flower heads deflect with the gust above the compact mat.
    float phase=TAU*fract(uTime/3.);
    vec2 surface=rel.xz*(.94+.17*rNorm-.31*(q.y-.77));
    vec2 fUV=R2*surface*(21.+5.*seed)+seed*11.;
    fUV+=.54*vec2(vnoise(surface*7.),vnoise(surface*8.+11.));
    // Test the four neighboring shoots so a moving tip may cross its cell edge.
    float gust=sin(phase-5.*dot(wp.xz,WIND_DIR))+.31*sin(phase*3.+wp.z*14.);
    vec2 fCell=vec2(0.),local=vec2(4.);
    float rr=9.;
    vec2 wind=R2*WIND_DIR;
    vec2 sampleUV=fUV-wind*.072*gust;
    for(int k=0;k<4;k++){
      vec2 id=floor(sampleUV)+vec2(k&1,k>>1);
      vec2 d=sampleUV-id-.65*(hash2(id)-.5);
      float radius=length(d)*mix(.85,1.27,hash(id+4.));
      if(radius<rr){rr=radius;local=d;fCell=id;}
    }
    float angle=atan(local.y,local.x+.00001)+hash(fCell+23.)*6.283;
    float petal=.5+.5*cos(5.*angle+.21*sin(angle*3.));
    float ring=band(.11,.31,rNorm)*(1.-band(.68,.92,rNorm))*band(.43,.63,q.y)*(1.-scourMask);
    float colonyAge=vnoise(fCell*.32+seed);
    float filterWidth=clamp(13.*t/uResolution.y,.009,.11);
    float budBase=(1.-band(5.,20.,t))*ring*(1.-band(.126-filterWidth,.17+filterWidth,rr-.103*petal))*band(.303,.414,hash(fCell-13.)*.31+colonyAge*.69);
    float dEll=(length(q)-1.-lobe)*rad.y*.8+ros-.0016*budBase;
    float d = max(dEll, -(lp.y + rad.y * 0.44));
    if (d < 0.0017) {
      tBest = t;
      if (!shadowOnly) {
        vec3 nLoc = normalize(q / rad);
        vec3 nWorld = normalize(cRight * nLoc.x + cUp * nLoc.y + cFwd * nLoc.z);
        // True 3D packed micro-rosette bump normal (zero vertical stretching!)
        vec3 r3 = wp * 38.0 + vec3(seed * 19.0);
        float r0 = vnoise3(r3);
        vec3 rBump = vec3(vnoise3(r3 + vec3(0.32, 0.0, 0.0)) - r0,
                          vnoise3(r3 + vec3(0.0, 0.32, 0.0)) - r0,
                          vnoise3(r3 + vec3(0.0, 0.0, 0.32)) - r0);
        nBest = normalize(nWorld + 1.48 * rBump);

        // Short pointed leaves gathered about the nearest shoot on the 3D mat.
        vec3 shoot=wp*104.+.27*rBump;
        vec3 off=vec3(2.);
        for(int j=0;j<8;j++){
          vec3 id=floor(shoot)+vec3(j&1,(j>>1)&1,j>>2);
          vec3 delta=shoot-id-.58*(vec3(hash3(id),hash3(id+3.),hash3(id-6.))-.5);
          if(dot(delta,delta)<dot(off,off))off=delta;
        }
        vec3 tangent=normalize(cross(nWorld,vec3(.31,.08,1.)));
        vec2 leaf=vec2(dot(tangent,off),dot(cross(nWorld,tangent),off));
        float theta=atan(leaf.y,leaf.x+.00001)+9.*r0;
        float blade=.5+.5*cos(7.*theta);
        float tip=band(.03,.24,length(leaf))*(1.-band(.21,.58,length(leaf)+.24*blade));
        float leafLight=.25+.68*tip+.25*tip*sin(theta*7.)+.11*blade;
        float dLeaf=mix(vnoise3(wp*199.),.5,band(3.,14.,t));
        float tuft=vnoise3(wp*89.+dLeaf*.31);
        nBest=normalize(nBest+.92*(vec3(dLeaf,vnoise3(wp*173.+17.),vnoise3(wp*173.-3.))-.5));
        // Natural botanical alpine moss-campion olive-emerald foliage (not neon green!)
        bool isSilene = seed < 0.74;
        float fineRos = vnoise3(wp * 123.0 + vec3(seed * 9.0));
        // Subtle aged olive-bronze senescence in the very center of older clonal cushions
        float oldCore = (1.0 - band(0.0, 0.34, rNorm)) * band(0.45, 0.85, seed);
        vec3 mossDark  = vec3(0.017, 0.035, 0.007);
        vec3 mossFresh = isSilene ? vec3(0.086, 0.123, 0.037) : vec3(0.095, 0.155, 0.042);
        vec3 coreBronze = vec3(0.095, 0.095, 0.038);
        vec3 vegCol = mix(mossDark, mossFresh, 0.32 + 0.68 * fineRos) * (0.76 + 0.36 * sat(nWorld.y));
        vegCol = mix(vegCol, coreBronze, oldCore * 0.52);

        vec3 silenePink = mix(vec3(.51, .018, .119), vec3(0.89, 0.228, 0.38), hash(fCell + 5.7));
        vec3 saxIvory   = mix(vec3(0.76, 0.74, 0.56), vec3(0.95, 0.91, 0.74), hash(fCell + 5.7));
        vec3 bloomCol = isSilene ? silenePink : saxIvory;

        vec3 deadScour = mix(vec3(.045,.028,.012), vec3(.36,.245,.126), sat(dLeaf*tuft*1.7));

        vegCol*=(.26+1.24*dLeaf)*(.36+1.09*band(.25,.76,tuft))*leafLight*1.64*(.68+.58*vnoise3(wp*13.));
        vegCol*=mix(.61,1.,band(.0,.62,q.y));
        vegCol*=1.-.5*ring*(1.-band(.17,.33,rr));
        float vein=.89+.11*sin(angle*25.+rr*19.);
        bloomCol*=vein*(.52+.73*petal)*(.42+.83*band(.045,.185,rr));
        bloomCol=mix(bloomCol,vec3(.94,.61,.16),1.-band(.018,.048,rr+.01*cos(angle*8.)));
        bloomCol+=vec3(.21,.13,.12)*band(.17,.235,rr);
        vegCol*=1.-.52*ring*(1.-band(.12,.35,length(local+vec2(.08,.06))))*band(.35,.58,colonyAge);
        cBest = mix(vegCol, bloomCol, band(.09,.68,budBase));
        cBest = mix(cBest, deadScour, scourMask * 0.94);

        if (scourMask > 0.45) cushZone = 3;
        else if (budBase > 0.26) cushZone = 2;
        else cushZone = 1;
      }
      objType = 2;
      return true;
    }
    t += max(0.0006, d * 0.57);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Trace Hero Foreground Blockfield + Coupled Procedural DDA Blockfield & Cushions
// ---------------------------------------------------------------------------
bool traceFellfieldObjects(vec3 o, vec3 v, float tMax, bool shadowOnly,
                           out float tBest, out vec3 nBest, out vec3 cBest,
                           out int objType, out int cushZone) {
  tBest = min(tMax, shadowOnly ? 18.0 : 66.0);
  nBest = vec3(0.0, 1.0, 0.0);
  cBest = vec3(0.2);
  objType = 0;
  cushZone = 0;
  bool hit = false;
  vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);

  // 1. Explicit Hero Foreground Blockfield Boulders & Distinct Crevice Cushions (Zero Grid Clipping!)
  for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
    vec2 bp; vec3 br; float by, bs;
    getHeroBoulder(i, bp, br, by, bs);
    if (intersectBoulder(o, v, bp, br, by, bs, shadowOnly, tBest, nBest, cBest, objType))
      hit = true;

    float rH = max(br.x, br.z);
    // Vary cushion count (1 or 2) and species/size asymmetry per boulder to avoid spatial repetition
    int nCush = (i == 1 || i == 4) ? 1 : 2;
    for (int k = 0; k < 2; k++) {
      if (k >= nCush) break;
      float kf = float(k);
      float cSeed = fract(bs * 1.91 + kf * 0.47 + float(i) * 0.13);
      float leeOff  = rH * (k == 0 ? (0.88 + 0.10 * bs) : (0.68 + 0.12 * cSeed)) + 0.15;
      float sideOff = (k == 0 ? (0.16 + 0.24 * (bs - 0.5)) : (-0.42 - 0.16 * bs)) * rH;
      vec2 cPos = bp + WIND_DIR * leeOff + windSide * sideOff;
      float vigor = (k == 0 ? (0.98 + 0.28 * bs) : (0.62 + 0.26 * cSeed));
      vec3 cRad = vec3(0.51, 0.212, 0.41) * vigor * vec3(0.90 + 0.24 * cSeed, 0.88 + 0.26 * bs, 0.88 + 0.24 * (1.0 - cSeed));
      float expHere = (k == 1 || i == 1 || i == 3) ? 0.70 : 0.38;
      if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, shadowOnly,
                           tBest, nBest, cBest, objType, cushZone))
        hit = true;
    }
  }

  // 2. Procedural Blockfield & Crevice Cushion DDA Grid (strictly inset inside 3.4m cells)
  vec2 dir = v.xz;
  if (length(dir) < 1e-4) return hit;
  vec2 cell = floor(o.xz / BLOCK_CELL);
  vec2 stepDir = sign(dir);
  vec2 tDelta = BLOCK_CELL / max(abs(dir), vec2(1e-5));
  vec2 tNext = ((cell + max(stepDir, vec2(0.0))) * BLOCK_CELL - o.xz) / (dir + vec2(1e-7));

  int maxSteps = shadowOnly ? 10 : (uReference ? 28 : 22);
  for (int i = 0; i < 28; i++) {
    if (i >= maxSteps) break;
    float tCell = min(tNext.x, tNext.y);

    vec2 bp; vec3 br; float byaw, bseed;
    if (gridBoulderInCell(cell, bp, br, byaw, bseed)) {
      if (intersectBoulder(o, v, bp, br, byaw, bseed, shadowOnly, tBest, nBest, cBest, objType))
        hit = true;

      if(bseed<.32 && br.x>.24){
        vec2 offset=normalize(vec2(.43+byaw*.085,-1.))*(br.x+.17);
        vec2 pad=vec2(.86*br.x+.06);
        offset=clamp(bp+offset,cell*BLOCK_CELL+pad,(cell+1.)*BLOCK_CELL-pad)-bp;
        if(intersectBoulder(o,v,bp+offset,br*vec3(.62,.37,.72),byaw+.41,1.-bseed,shadowOnly,tBest,nBest,cBest,objType))hit=true;
      }
      float rHoriz = max(br.x, br.z);
      for (int k = 0; k < 2; k++) {
        float kf = float(k);
        float cSeed = hash(cell + vec2(27.3 + kf * 11.7, -9.4 + kf * 19.1));
        float sideOff = (k == 0 ? .12+.52*cSeed : -.21-.61*bseed) * rHoriz;
        float leeOff  = rHoriz * (k == 0 ? 0.90 : 0.72) + 0.14;
        vec2 cPos = bp + WIND_DIR * leeOff + windSide * sideOff;
        vec2 cellMin = (cell + vec2(0.14)) * BLOCK_CELL;
        vec2 cellMax = (cell + vec2(0.86)) * BLOCK_CELL;
        cPos = clamp(cPos, cellMin, cellMax);

        float nearT=clamp(dot(cPos-o.xz,v.xz)/max(.00001,dot(v.xz,v.xz)),0.,tBest);
        float niche=0.;
        if(length(o.xz+nearT*v.xz-cPos)<.48)niche=cushionNiche(cPos);
        if (niche > 0.29 && cSeed < mix(0.14, 0.74, niche)*band(.21,.68,fbm3(cPos*.13))) {
          float vigor = mix(.42, .96, niche * 0.65 + 0.35 * cSeed);
          vec3 cRad = vec3(0.37, 0.15, 0.33) * vigor;
          float expHere = sat((1.0 - leeShelter(cPos)) * 1.25 + (k == 1 ? 0.22 : 0.10));
          if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, shadowOnly,
                               tBest, nBest, cBest, objType, cushZone))
            hit = true;
        }
      }
    } else if (!shadowOnly) {
      vec2 cPos = (cell + 0.28 + 0.44 * hash2(cell + vec2(43.1, 12.9))) * BLOCK_CELL;
      if (cPos.y > -12.0 && cPos.y < 44.0 && abs(cPos.x) < 28.0 && length(cPos - vec2(0.0, -4.6)) > 5.0) {

        float nearT=clamp(dot(cPos-o.xz,v.xz)/max(.00001,dot(v.xz,v.xz)),0.,tBest);
        float niche=0.;
        if(length(o.xz+nearT*v.xz-cPos)<.48)niche=cushionNiche(cPos);
        float cSeed = hash(cell + vec2(61.2, -3.7));
        if (niche > 0.42 && cSeed < (niche - 0.30) * 1.15) {
          vec3 cRad = vec3(0.32, 0.14, 0.28) * mix(0.65, 1.05, cSeed);
          float expHere = sat(1.0 - leeShelter(cPos) + 0.24);
          if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, false,
                               tBest, nBest, cBest, objType, cushZone))
            hit = true;
        }
      }
    }

    if (tCell > tBest + 0.9) break;
    if (tNext.x < tNext.y) { cell.x += stepDir.x; tNext.x += tDelta.x; }
    else { cell.y += stepDir.y; tNext.y += tDelta.y; }
  }
  return hit;
}

// ---------------------------------------------------------------------------
// High-Alpine Thin Cobalt Sky & Wind-Sheared Mountain Banner Clouds
// ---------------------------------------------------------------------------
vec3 sky(vec3 v, vec3 sun, float loopRad) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = vec3(0.014, 0.109, 0.325);
  vec3 horizon = vec3(0.65, 0.83, 1.13);
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.19));
  col += vec3(0.50, 0.36, 0.18) * pow(s, 5.5) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.075);
  // Advect and dissolve overlapping scraps of banner cloud.
  q=q*vec2(1.19,1.45)+vec2(32.,-12.);
  float u=fract(loopRad/TAU);
  vec2 a=q-vec2(.35,.0)*u;
  vec2 b=a+vec2(.35,0.);
  float blend=band(.0,1.,u);
  float cl=mix(fbm4(a),fbm4(b),blend);
  cl=.67*cl+.23*mix(fbm4(a*3.6),fbm4(b*3.6),blend)
    +.10*mix(fbm3(a*12.5),fbm3(b*12.5),blend);
  float clSun=mix(fbm4(a+sun.xz*.19),fbm4(b+sun.xz*.19),blend);
  float vapor=band(.51,.665,cl)*band(.02,.20,y);
  float lit = sat(0.48 + 1.9 * (cl - clSun) + 0.36 * sq(s));
  vec3 cShadow = vec3(0.42, 0.50, 0.64);
  vec3 cSun    = vec3(1.26, 1.18, 1.06);
  col = mix(col, mix(cShadow, cSun, lit), vapor * 0.80);
  col += vec3(0.46, 0.34, 0.18) * pow(s, 22.0) + vec3(1.50, 1.32, 1.05) * band(0.9992, 0.99992, s);
  return col;
}

// ---------------------------------------------------------------------------
// Alpine Fellfield Surface Materials (Cellular Frost-Shattered Scree & Snow)
// ---------------------------------------------------------------------------
vec3 fellfieldMaterial(vec3 p, vec3 N, float px, out int surfClass, out float clastBump) {
  vec2 q = p.xz;
  float sd = snowDepth(q);
  float sp = snowPersistIndex(q);
  float fine = fbm4(q * 1.55);
  float detailFade = 1.0 - band(0.016, 0.13, px);
  clastBump = 0.0;

  // 1. Frost-shattered gneiss gravel pavement with sharp cellular stone clasts (zero blurry dots!)
  vec3 dryScree = mix(vec3(0.09, 0.088, 0.089), vec3(0.265, 0.241, 0.215), fine);
  vec3 rustGneiss = vec3(0.28, 0.21, 0.155);
  vec3 gravel = mix(dryScree, rustGneiss, band(0.44, 0.78, fbm3(q * 0.24 + vec2(-2.3, 5.1))) * 0.42);

  if (detailFade > 0.02 && sd < 0.06) {
    // Domain-warped loose frost-shattered scree gravel & irregular stone chips (zero tiled cobblestone seams!)
    vec2 wq = q + 0.14 * vec2(fbm3(q * 2.8) - 0.5, fbm3(q * 2.8 + vec2(5.2, -3.7)) - 0.5);
    vec3 vc1 = voronoi2(wq * 11.5);
    vec3 vc2 = voronoi2(R2 * wq * 27.0 + vec2(4.3, -7.1));
    float stone1 = (1.0 - band(0.14, 0.34, vc1.x)) * step(0.42, vc1.z);
    float stone2 = (1.0 - band(0.16, 0.36, vc2.x)) * step(0.32, vc2.z);
    float fineGrit = vnoise(q * 48.0);
    vec3 chipCol1 = mix(vec3(0.13, 0.135, 0.145), vec3(0.45, 0.44, 0.42), hash(floor(wq * 11.5) + 9.1));
    vec3 chipCol2 = mix(vec3(0.16, 0.155, 0.150), vec3(0.42, 0.38, 0.33), vc2.z);
    gravel = mix(gravel, chipCol1, stone1 * 0.52 * detailFade);
    gravel = mix(gravel, chipCol2, stone2 * 0.40 * detailFade);
    gravel *= 0.88 + 0.24 * fineGrit * detailFade;
    clastBump = (stone1 * 0.65 + stone2 * 0.45 + (fineGrit - 0.5) * 0.35) * detailFade;

    // Subtle wind-scour sand-grit streaks aligned with WIND_DIR
    vec2 wUV = vec2(dot(q, WIND_DIR), dot(q, vec2(-WIND_DIR.y, WIND_DIR.x)));
    float scourLine = vnoise(vec2(wUV.x * 1.2, wUV.y * 5.8 + 0.6 * fbm3(q * 0.6)));
    gravel *= 0.93 + 0.14 * scourLine * detailFade;
  }

  // Sheltered boulder-crevice humus & alpine moss trap (visually anchors cushions in wind-sheltered pockets!)
  float sh = leeShelter(q);
  float creviceSoil = band(0.56, 0.86, sh) * (1.0 - band(0.44, 0.60, sp));
  float turfMask = creviceSoil * band(0.32, 0.68, fbm3(q * 0.52));
  vec3 dampCrevice = vec3(0.085, 0.080, 0.068);
  vec3 alpineTurf = mix(vec3(0.082, 0.115, 0.042), vec3(0.165, 0.165, 0.068), fine);
  gravel = mix(gravel, dampCrevice, creviceSoil * 0.36);
  gravel = mix(gravel, alpineTurf, turfMask * 0.54);
  float sortedFines=band(9.,26.,p.z)*(1.-band(48.,100.,p.z))*band(.66,.92,N.y);
  gravel=mix(gravel,vec3(.147,.122,.101)*(.73+.47*fbm3(q*.61)),.73*sortedFines);

  // 2. Dark damp snowbed meltwater gravel rim feathering softly around wind-drifted snowbanks
  float edgeFeather = 0.16 * (fbm3(q * 0.65) - 0.5) + 0.08 * (fine - 0.5);
  float meltRim = band(0.34, 0.54, sp + edgeFeather) * (1.0 - band(0.54, 0.72, sp + edgeFeather)) *
                  (1.0 - band(100.0, 180.0, q.y));
  gravel *= mix(1.0, 0.54, meltRim);

  // 3. Distant unified alpine cirque massif: fractured dark metamorphic granite headwall & spurs
  float mtnMask = band(155.0, 240.0, q.y);
  float rockRib = ridge(q * 0.024 + vec2(0.0, p.y * 0.022));
  vec3 cliffRock = mix(vec3(0.068, 0.088, 0.132), vec3(0.22, 0.24, 0.285), rockRib);
  cliffRock*=.54+.84*vnoise3(p*.45)+.26*vnoise3(p*1.15);
  gravel = mix(gravel, cliffRock, mtnMask * 0.94);

  // 4. Feathered wind-drifted snowbanks (lacy rock-and-snow melt edges, zero hard floating puddles!)
  // Thin snow feathers break organically over angular scree clasts at the margin
  float lacyBreak = 0.12 * (fbm3(q * 0.72) - 0.5) + 0.06 * clastBump;
  float snowMask = band(0.008, 0.16, sd + lacyBreak-moraine(q)) * band(0.46, 0.66, sp + edgeFeather);
  // Subtle dirty/wind-dusted firn rim where snow meets wet gravel so transition is completely natural
  float rimDust = band(0.02, 0.35, snowMask) * (1.0 - band(0.45, 0.88, snowMask));
  float macroSnowN = fbm3(q * 0.014 + vec2(1.4, -2.1));
  // Cirque headwall & spurs: steep cliff ribs shed snow, broad saddle/couloirs/cirque floor hold glacier snow
  float warpedElev = p.y + 34.0 * (macroSnowN - 0.5) - 18.0 * rockRib;
  float slopeSnow = band(0.83, 0.98, N.y + 0.16 * (macroSnowN - 0.45));
  float couloirSnow = (1.0 - band(0.32, 0.68, rockRib)) * band(0.54, 0.80, N.y);
  float valleyGlacier = band(162.0, 230.0, q.y) * (1.0 - band(10.0, 48.0, warpedElev)) * band(0.64, 0.86, N.y);
  float accumulation=band(.49,.68,macroSnowN+.21*N.x+.24*(1.-rockRib));
  float peakSnow=mtnMask*max(max(slopeSnow,couloirSnow*.92)*(.24+.76*accumulation),valleyGlacier);
  // Wind strips the exposed rock ribs. Snow persists in their lee and in
  // the valley floor, so the saddle and its supporting spurs read at distance.
  float crossSlope = dot(N.xz, normalize(vec2(-0.86, 0.52)));
  float ribField = fbm3(vec2(q.x * 0.026 + q.y * 0.009, q.y * 0.011))
                 + 0.26 * rockRib + 0.30 * crossSlope;
  float stripped = band(0.56, 0.81, ribField) * band(18.0, 61.0, p.y);
  snowMask = sat(mix(snowMask, max(peakSnow, snowMask) * (1.0 - 0.91 * stripped), mtnMask));

  vec3 snowCol = mix(vec3(0.56, 0.67, 0.81), vec3(0.85, 0.87, 0.90), 0.55 + 0.45 * fine);
  // Subtle mineral dust/grit patina right on the thinning snowbank fringe
  snowCol = mix(snowCol, vec3(0.42, 0.44, 0.47), rimDust * 0.42);
  if(q.y<29.)gravel*=mix(vec3(1.),vec3(.94,.92,.92)*(.39+.58*band(.002,.035,rubble(q)))*mix(.48+vnoise(q*113.),.98,band(.002,.009,px)),1.-band(1.,29.,q.y));
  if(px<.012){
    float grit=vnoise3(p*313.);
    float plate=vnoise3(p*vec3(43.,84.,43.));
    gravel*=mix(1.,(.55+.87*grit)*(.62+.76*plate),1.-band(.003,.012,px));
  }
  vec3 col = mix(gravel, snowCol, snowMask);

  if (snowMask > 0.5) surfClass = 2;
  else if (meltRim > 0.45) surfClass = 1;
  else surfClass = 0;
  return col;
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float loopPhase = fract(uTime / 3.0);
  float loopRad = TAU * loopPhase;

  int viewMode = (uView == 0 && uCamMode == 1) ? 1 : uView;
  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) { eye = CLOSE; look = CLOOK; }
  else if (viewMode == 2) { eye = REVERSE; look = RLOOK; }

  bool customCam = length(uEye - uTarget) > 0.001;
  if (customCam) { eye = uEye; look = uTarget; }
  else { eye.y += height(eye.xz); look.y += height(look.xz); }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) eye.y = max(eye.y, height(eye.xz) + 0.55);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = (viewMode == 1) ? 0.44 : 0.50;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_DEF);
  vec3 sunCol = vec3(2.36, 2.04, 1.65);
  vec3 skyAmb = vec3(0.31, 0.41, 0.60);
  vec3 bounceCol = vec3(0.20, 0.21, 0.23);

  if (uLightMode == 2) {
    sun = normalize(vec3(0.92, 0.16, -0.36));
    sunCol = vec3(2.45, 1.68, 1.06);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(-0.22, 0.20, 0.95));
    sunCol = vec3(2.50, 1.66, 1.02);
    skyAmb = vec3(0.24, 0.36, 0.56);
  } else if (uLight == 1) {
    sun = normalize(vec3(0.24, 0.92, -0.31));
    sunCol = vec3(1.65, 1.62, 1.56);
  } else if (uLight == 2) {
    sun = normalize(vec3(0.78, 0.24, 0.58));
    sunCol = vec3(2.30, 1.68, 1.10);
  }


  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 148.0;
  if (eye.y > ceiling) t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  int maxSteps = uReference ? 740 : 540;
  float slopeBound = uReference ? SLOPE * 1.45 : SLOPE;
  for (int i = 0; i < 880; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float minS = (uReference ? 0.002 : 0.004) + t * (uReference ? 0.0012 : 0.0022);
    float safeS = gap / (0.18 + max(0.0, -v.y) + (p.z<135.?1.61:slopeBound)*length(v.xz));
    t += max(minS, min(safeS, FAR * 0.015));
  }

  vec3 color = sky(v, sun, loopRad);
  float tTerrain = hit ? t : FAR;

  if (hit) {
    int refSteps = uReference ? 8 : 6;
    for (int i = 0; i < 8; i++) {
      if (i >= refSteps) break;
      float m = 0.5 * (t + lo);
      if ((eye + m * v).y > height((eye + m * v).xz)) lo = m;
      else t = m;
    }
    tTerrain = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / uResolution.y);
    vec3 N = terrainNormal(q, max(0.003, footprint * (.72+1.55*band(4.,17.,t)*(1.-band(48.,95.,t)))));

    int surfClass = 0;
    float clastBump = 0.0;
    vec3 albedo = fellfieldMaterial(p, N, footprint, surfClass, clastBump);

    float bumpFade = 1.0 - band(0.05, 0.42, footprint);
    vec2 bq = (surfClass == 2) ? (q * vec2(1.4, 3.2)) : (q * 11.5);
    float bAmp = (surfClass == 2) ? 0.09 : 0.28;
    N = normalize(N + bumpFade * bAmp * vec3(vnoise(bq + vec2(0.12, 0.0)) - vnoise(bq - vec2(0.12, 0.0)),
                                             0.0,
                                             vnoise(bq + vec2(0.0, 0.12)) - vnoise(bq - vec2(0.0, 0.12))));

    float vis = 1.0;
    float reach = t<10.?.018:.14;
    for (int i = 0; i < 42; i++) {
      vec3 sp = p + sun * reach;
      float g = sp.y - height(sp.xz);
      vis = min(vis, sat(0.5 + g / (0.04 + reach * 0.055)));
      if (vis < 0.005 || reach > 200.0) break;
      reach += clamp(g * 0.58, reach * 0.11 + 0.05, reach * 0.26 + 2.0);
    }

    if (vis > 0.02 && t < 55.0) {
      float sT; vec3 sN, sC; int sType, sZone;
      if (traceFellfieldObjects(p + N * 0.005, sun, 12.0, true, sT, sN, sC, sType, sZone)) {
        vis *= 0.10;
      }
    }

    float nd = max(dot(N, sun), 0.0);
    float ao = fellfieldContactAO(q);
    vis*=mix(1.,mix(.27,1.,band(.43,.86,ao)),1.-band(2.,5.,t));
    vec3 ambScale = (surfClass == 2) ? vec3(0.84, 1.04, 1.30) : vec3(1.0);
    float diffGain = (surfClass == 2) ? 0.72 : 1.0;
    vec3 illum = skyAmb * ambScale * (0.46 + 0.54 * N.y) * ao +
                 bounceCol * (0.50 - 0.50 * N.y) +
                 sunCol * nd * vis * diffGain * (0.94 + 0.16 * clastBump);
    float cloudShade=band(.37,.64,fbm3(q*.032+7.))*band(6.,40.,t)*(1.-band(130.,220.,t));
    color = albedo * illum * mix(vec3(1.),vec3(.48,.57,.72),cloudShade);

    if (uDebug == 0 && t < 85.0) {
      vec2 wUV = vec2(dot(q, WIND_DIR), dot(q, vec2(-WIND_DIR.y, WIND_DIR.x)));
      vec2 air=wUV*vec2(.42,2.1)-vec2(2.*loopPhase,0.);
      float spin=band(.44,.75,mix(fbm3(air),fbm3(air+vec2(2.,0.)),band(0.,1.,loopPhase)));
      float spinZone = band(0.42, 0.74, snowPersistIndex(q)) * (1.0 - band(32.0, 75.0, t));
      color = mix(color, vec3(0.88, 0.92, 0.98) * (0.55 + 0.45 * vis), spin * spinZone * 0.41);
    }

    float haze = 1.0-exp(-t/860.-.64*band(35.,220.,t)*exp(-max(0.,p.y)*.026));
    vec3 fogCol = mix(vec3(.24,.33,.45),vec3(.64,.57,.48),pow(sat(dot(v,sun)),4.));
    color = mix(color, fogCol, haze);

    if (uDebug == 1) {
      float sh = leeShelter(q);
      float sp = snowPersistIndex(q);
      float niche = cushionNiche(q);
      float expWind = 1.0 - sh;
      vec3 diag = vec3(0.88 * expWind * (1.0 - 0.6 * sp), 0.14 + 0.84 * niche, 0.92 * sp);
      diag = mix(diag, vec3(0.98, 0.86, 0.18), band(0.52, 0.85, niche) * 0.68);
      float contour = 1.0 - band(0.03, 0.09, abs(fract(sp * 4.0) - 0.5));
      color = mix(diag * (0.46 + 0.54 * sat(dot(N, sun))), vec3(0.96), contour * 0.25);
    } else if (uDebug == 2) {
      vec3 clsCol = (surfClass == 2) ? vec3(0.58, 0.88, 0.98) :
                    (surfClass == 1) ? vec3(0.28, 0.38, 0.56) : vec3(0.52, 0.46, 0.38);
      float contour = 1.0 - band(0.03, 0.10, abs(fract(p.y * 0.5) - 0.5));
      color = mix(clsCol * (0.44 + 0.56 * sat(dot(N, sun))), vec3(0.96), contour * 0.30);
    }
  } else if (uDebug != 0) {
    color = vec3(0.10, 0.13, 0.18);
  }

  float objT; vec3 objN, objC; int objType = 0, cushZone = 0;
  if (traceFellfieldObjects(eye, v, tTerrain, false, objT, objN, objC, objType, cushZone)) {
    vec3 op = eye + v * objT;
    float shVis = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 0.9;
      if ((op + sun * r).y < height((op + sun * r).xz)) { shVis = 0.22; break; }
    }
    if (objType == 2 && shVis > 0.05) {
      float sT; vec3 sN, sC; int sType, sZone;
      if (traceFellfieldObjects(op + objN * 0.03, sun, 6.0, true, sT, sN, sC, sType, sZone)) {
        if (sType == 1) shVis *= 0.28;
      }
    }

    float diff = max(0.0, dot(objN, sun));
    float wrap = sat((dot(objN, sun) + 0.32) / 1.32);
    float dTerm = (objType == 2) ? wrap : diff;
    float groundAO=mix(.44,1.,band(.0,.105,op.y-height(op.xz)));
    float rim = pow(sat(1.0 - abs(dot(objN, -v))), 2.6) * (objType == 2 ? 0.26 : 0.06);
    float back = pow(sat(dot(v, sun)), 3.0) * (objType == 2 ? 0.45 : 0.0);
    vec3 amb = skyAmb * (0.48 + 0.52 * objN.y) + bounceCol * (0.50 - 0.50 * objN.y) * 0.85;
    vec3 oCol = (.72+.28*groundAO)*objC * (amb*groundAO + sunCol * shVis * (0.10 + 0.90 * dTerm)) +
                objC * vec3(1.22, 1.18, 1.10) * (rim + back * (0.35 + 0.65 * shVis));

    float haze = 1.0-exp(-objT/HAZE-.16*band(7.,66.,objT));
    vec3 fogCol = mix(vec3(.24,.33,.45),vec3(.64,.57,.48),pow(sat(dot(v,sun)),4.));
    color = mix(oCol, fogCol, haze);

    if (uDebug == 1) {
      if (objType == 1) {
        color = vec3(0.32, 0.34, 0.42) * (0.42 + 0.58 * diff);
      } else {
        vec3 cTag = (cushZone == 3) ? vec3(0.98, 0.32, 0.14) :
                    (cushZone == 2) ? vec3(0.98, 0.82, 0.22) : vec3(0.14, 0.90, 0.44);
        color = cTag * (0.46 + 0.54 * wrap);
      }
    } else if (uDebug == 2) {
      if (objType == 1) {
        color = vec3(0.46, 0.40, 0.56) * (0.42 + 0.58 * diff);
      } else {
        vec3 zCol = (cushZone == 3) ? vec3(0.96, 0.84, 0.22) :
                    (cushZone == 2) ? vec3(0.96, 0.18, 0.58) : vec3(0.14, 0.86, 0.38);
        color = zCol * (0.46 + 0.54 * wrap);
      }
    }
  }

  if (uDebug == 0) color = aces(color * 1.04);
  vec3 outCol = pow(clamp(color, 0.0, 1.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(g);
  }
  fragColor = vec4(outCol, 1.0);
}
