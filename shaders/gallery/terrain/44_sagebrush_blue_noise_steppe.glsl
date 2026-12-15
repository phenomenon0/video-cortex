#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-44-sagebrush-blue-noise-steppe
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum and cellular Voronoi distance adapted from Inigo Quilez (MIT).
// World-space neighborhood priority rejection (stateless blue-noise Poisson-disk analog),
// basin-and-bluff geomorphology, 3D porous Artemisia foliage, and steppe bunchgrass tufts
// are original derivations.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Rain-shadow sagebrush steppe: broad alkali-silted alluvial basin flanked by stratified
// eroding badland bluffs and distant rain-shadow peaks. Big sagebrush (Artemisia tridentata)
// and wash-margin rabbitbrush are placed by deterministic world-space neighborhood priority
// rejection (stateless procedural analog of Poisson-disk blue-noise instancing), preventing
// the tight clumping produced by unrejected seeded cell jitter.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the hero frame):
//   uView      : 0 = hero overlook, 1 = close-up on gnarled sagebrush & spacing halo,
//                2 = reverse view from bluff talus apron back across basin
//   uCamMode   : 1 = close-up framing (aliases uView == 1 when uView == 0)
//   uLightMode : 0 = hero golden afternoon sun, 1 = strict neutral grayscale (R==G==B),
//                2 = low grazing raking light, 3 = low warm backlit sun
//   uLight     : 0 = default hero sun, 1 = high midday sun, 2 = alternate low side sun
//   uOpen      : > 0.5 splits the landscape along x = 0: left = raw seeded jitter (clumped),
//                right = neighborhood priority-rejected blue noise (genuinely spaced)
//   uDebug     : 0 = beauty,
//                1 = blue-noise rejection diagnostic (cyan exclusion disks + emerald accepted
//                    centers vs amber-red rejected jitter candidates & conflict halos),
//                2 = landform & representation tiers (basin playa, alluvial bench, bluff scarp,
//                    near woody/foliar shrub vs mid ellipsoid crown vs distant terrain tone)
//   uSlide     : lateral camera translation in metres
//   uReference : finer terrain march, tighter bisection, and extended near woody-stem detail
//   uTime      : elapsed seconds (seamless 3.0s wind & cloud-advection loop; hero at t = 1.2)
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

// Isotropic 3D value noise for streak-free volumetric foliage breakup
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

// Compact 2D Voronoi returning (F1 cell dist, edge dist) for mud cracks & desert gravel clasts (Quilez, MIT)
vec2 voronoi2(vec2 x) {
  vec2 n = floor(x), f = x - n;
  vec2 mg = vec2(0.0), mr = vec2(0.0);
  float md = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash2(n + g);
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; mg = g; }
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
  return vec2(sqrt(md), me);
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
// Steppe basin & eroding badland bluff geomorphology (metres, +Y up)
// ---------------------------------------------------------------------------
const float FAR   = 960.0;
const float SLOPE = 2.85;
const float HAZE  = 365.0;

const vec3 EYE     = vec3(4.62, 1.31, -18.2);
const vec3 LOOK    = vec3(-5.1, -.35, 38.0);
const vec3 CLOSE   = vec3(5.94, .88, -16.57);
const vec3 CLOOK   = vec3(5.02, .48, -13.8);
const vec3 REVERSE = vec3(-14.5, 5.8, 54.0);
const vec3 RLOOK   = vec3(2.2, 1.3, -16.0);
const vec3 SUN_DEF = vec3(-0.94, 0.42, 0.21);

float basinAxisX(float z) {
  return -3.2 + 8.0 * sin(z * 0.034 + 0.45) + 3.0 * sin(z * 0.082 - 1.1);
}

float basinDist(vec2 p) {
  float cx = basinAxisX(p.y);
  float wMod = 1.0 + 0.28 * sin(p.y * 0.048 + 1.2);
  float bank=fbm3(p*vec2(.22,.14))-.5;
  return abs(p.x - cx + 2.1*bank) / (wMod*(.64+.61*vnoise(p*.093)));
}

float bluffProfile(vec2 p) {
  float d = basinDist(p);
  float warp = 7.5 * (fbm4(p * 0.028 + vec2(3.1, -2.4)) - 0.5) +
               2.4 * (fbm3(p * 0.095 - vec2(1.7, 4.2)) - 0.5);
  float relX = p.x - basinAxisX(p.y);

  float westEdge = -relX + warp;
  float westMask = band(19.0, 44.0, westEdge) * band(-6.0, 32.0, p.y);
  float eastEdge = relX - warp * 0.85;
  float eastMask = band(23.0, 52.0, eastEdge) * band(12.0, 48.0, p.y) * (1.0 - 0.28 * band(68.0, 120.0, p.y));
  vec2 butteC = vec2(32.0, 76.0);
  float butte = 1.0 - band(11.0, 29.0, length((p - butteC) * vec2(0.80, 1.15)) + warp * 0.9);

  float spur=length((p-vec2(24.,62.))*vec2(.76,1.17));
  float notch=length((p-vec2(26.,55.))*vec2(1.55,.78));
  float joint=fbm3(p*vec2(.74,.51));
  float rim=spur+warp*1.02+2.48*joint+4.6*(1.-band(1.,5.,notch));
  float prow=(1.-band(4.4,20.,rim))*(.67+.33*band(18.,26.,p.x));
  // Joint-controlled retreat isolates narrow caprock remnants.
  float split=abs(p.x-23.+.31*(p.y-61.)+joint*.98);
  prow*=1.-.29*(1.-band(.24,1.54,split))*band(48.,58.,p.y);
  float fin=max(abs(p.x-21.+.24*(p.y-57.))*.87,abs(p.y-57.)*.55);
  prow=max(prow,.94*(1.-band(.91,5.1,fin+joint*.91)));
  float spur2=length((p-vec2(16.,53.))*vec2(1.09,.84));
  prow=max(prow,.63*(1.-band(1.3,9.6,spur2+warp*.58+joint*1.71)));
  float mask=max(prow,max(westMask*(.29+.38*band(45.,130.,p.y)),max(eastMask*.68,butte*.74)));

  float talus = 3.2 * pow(sat(band(12.0, 30.0, d + warp * 0.45)), 1.4) * (1.0 - 0.55 * mask);
  float rawH = 14.1 * pow(mask, 1.45) + 3.6 * band(0.55, 0.88, mask);
  float stepBench = rawH*.79 + 1.1*band(4.,5.2,rawH)+2.3*band(11.,12.7,rawH)
          +.87*band(7.2,8.1,rawH)+1.02*joint*mask;
  // Carved vertical badland rills & amphitheater flutes down eroding scarp faces
  float rill1 = ridge(vec2(p.x * 0.22 + 0.55 * sin(p.y * 0.09), p.y * 0.20));
  float rill2 = ridge(vec2(p.x * 0.48 - 0.35 * cos(p.y * 0.14), p.y * 0.44 + 3.2));
  float scarpBand = band(0.08, 0.38, mask) * (1.0 - band(0.76, 0.96, mask));
  float rills = -1.85 * scarpBand * (0.68 * (1.0 - rill1) + 0.32 * (1.0 - rill2));
  float crestBreak = 4.35 * band(0.65, 0.95, mask) * (fbm3(p * 0.055 + vec2(6.2, -3.1)) - 0.35);

  return max(0.0, stepBench + rills + talus + crestBreak);
}

float height(vec2 p) {
  float d = basinDist(p);
  float bluff = p.y< -6. && d<8.?0.:bluffProfile(p);

  float playaFlat = 0.19 * fbm3(p * vec2(.54,.23));
  float benchRise = 1.85 * band(4.4, 15.5, d) + 1.45 * fbm4(p * 0.030 + vec2(4.2, 1.7));
  float baseFloor = mix(playaFlat, benchRise, band(2.8, 7.6, d));

  float fgTerrace = 1.75 * (1.0 - band(-28.0, 5.0, p.y)) * band(2.6, 11.5, d);
  float arroyo = -.22*(1.-band(.12,1.6,d+1.3*fbm3(p*.54)))+.31*band(.8,3.6,d)*fbm3(p*.75);

  float distMask = band(155.0, 360.0, length(p - vec2(0.0, 50.0))) * band(70.,210.,abs(p.y));
  float rainShadowPeaks = distMask * (67.0 * sq(fbm4(p * 0.0050 + vec2(1.4, -0.8))) +
                                      22.0 * ridge(p * 0.0085 + vec2(-2.1, 3.7)));

  rainShadowPeaks+=distMask*(16.*ridge(p*.019)+7.*ridge(p*.047))*(1.-band(495.,850.,length(p)));
  float micro = (.32 * fbm3(p * .52)+.063*fbm3(p*3.8)) * band(2.5,8.,d)*(1.-band(20.,83.,length(p)));
  return baseFloor + fgTerrace + arroyo + bluff + rainShadowPeaks + micro;
}

vec3 terrainNormal(vec2 q, float eps) {
  vec2 dx = vec2(eps, 0.0);
  float hx = height(q + dx) - height(q - dx);
  float hz = height(q + dx.yx) - height(q - dx.yx);
  return normalize(vec3(-hx, 2.0 * eps, -hz));
}

// ---------------------------------------------------------------------------
// World-Space Neighborhood Priority Rejection (Blue-Noise Sagebrush Placement)
// ---------------------------------------------------------------------------
const float SHRUB_CELL = 2.25;

float shrubSuitability(vec2 p) {
  float d = basinDist(p);
  float benchMask = band(3.3, 6.8, d);
  if(benchMask<.31||length(p-vec2(0.,25.))>215.)return 0.;
  float h0 = height(p);
  float sx = height(p + vec2(0.85, 0.0)) - h0;
  float sz = height(p + vec2(0.0, 0.85)) - h0;
  float slopeMag = length(vec2(sx, sz)) / 0.85;
  float slopeOK = 1.0 - band(0.30, 0.54, slopeMag);
  float elevOK = 1.0 - band(12.5, 19.5, h0);
  float distOK = 1.0 - band(148.0, 215.0, length(p - vec2(0.0, 25.0)));
  float soilPatch = band(0.31, 0.57, fbm3(p * 0.095 + vec2(9.2, -3.5)));
  return benchMask * slopeOK * elevOK * distOK * (.43+.57*soilPatch)*(.92+.08*band(-.14,.28,sx));
}

float candidatePriority(vec2 id){
  uvec2 ij=uvec2(ivec2(id)+ivec2(65536));
  uint h=ij.x*747796405u+ij.y*2891336453u;
  h=(h^(h>>16))*2246822519u;
  return float(h^(h>>13))*(1./4294967296.);
}

vec2 candidatePos(vec2 id) {
  vec2 j = 0.08 + 0.84 * vec2(candidatePriority(id+vec2(1597.,-73.)),candidatePriority(id+vec2(-12.,1597.)));
  return (id + j) * SHRUB_CELL;
}

float minSpacingAt(vec2 p) {
  float d = basinDist(p);
  float moisture = 1.0 - band(4.0, 14.0, d);
  return mix(2.08, 1.72, moisture);
}

bool rawCandidateValid(vec2 id, out vec2 pos, out float suit) {
  pos = candidatePos(id);
  if (length(pos - vec2(5.45, -17.3)) < 2.25) { suit = 0.0; return false; }
  suit = shrubSuitability(pos);
  if (suit < 0.31) return false;
  float occ = hash(id + vec2(5.1, 71.4));
  return occ < mix(0.62, 0.94, suit);
}

// Returns: 0 = empty/unsuitable, 1 = rejected by higher-priority neighbor < R_min, 2 = accepted blue-noise
int evalCellStatus(vec2 id, out vec2 pos, out float rMin, out float suit) {
  if (!rawCandidateValid(id, pos, suit)) {
    rMin = 1.9;
    return 0;
  }
  rMin = minSpacingAt(pos);
  float myPrio = candidatePriority(id+vec2(1597.,0.));
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      if (dx == 0 && dy == 0) continue;
      vec2 nid = id + vec2(float(dx), float(dy));
      vec2 npos; float nsuit;
      npos=candidatePos(nid); if(distance(pos,npos)>2.08)continue;
      float nPrio = candidatePriority(nid+vec2(1597.,0.));
      bool neighborHigher = (nPrio > myPrio) ||
                            (nPrio == myPrio && (nid.x > id.x || (nid.x == id.x && nid.y > id.y)));
      if (!neighborHigher) continue;
      float pairR = 0.5 * (rMin + minSpacingAt(npos));
      vec2 delta = pos - npos;
      if(dot(delta,delta)<pairR*pairR && rawCandidateValid(nid,npos,nsuit))return 1;
    }
  }
  return 2;
}

bool isShrubAccepted(vec2 id, out vec2 pos, out float rMin, out float suit) {
  int st = evalCellStatus(id, pos, rMin, suit);
  if (st == 0) return false;
  if (uOpen > 0.5 && pos.x < 0.0) return true;
  return st == 2;
}

// ---------------------------------------------------------------------------
// Atmospheric sky (high-desert rain-shadow afternoon)
// ---------------------------------------------------------------------------
vec3 sky(vec3 v, vec3 sun, float loopRad) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(.036,.21,.52);
  vec3 horizon = vec3(1.53, 1.28, .89);
  vec3 col = mix(horizon, zenith, 1.-exp(-8.9*y));
  col += vec3(0.58, 0.34, 0.14) * pow(s, 5.0) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.068);
  q=q*vec2(1.48,2.57)+vec2(12.,-3.);
  // Shear and dry slots break the lower cloud deck into disconnected banks.
  q+=.62*vec2(fbm3(q*.72),fbm3(q*.66+5.6));
  // Two staggered advection intervals. Each reset occurs at zero weight.
  float phase=loopRad/TAU;
  vec2 a=q-vec2(.052,.011)*(phase-.5);
  vec2 b=q-vec2(.052,.011)*(fract(phase+.5)-.5);
  float blend=.5-.5*cos(loopRad);
  float cl=mix(fbm4(b)+.21*fbm3(b*5.2)+.074*fbm3(b*17.),
               fbm4(a)+.21*fbm3(a*5.2)+.074*fbm3(a*17.),blend);
  float clSun=mix(fbm4(b+sun.xz*.17),fbm4(a+sun.xz*.17),blend)+.139;
  float vapor=band(.56,.79,cl)*band(.022,.19,y)*band(.31,.65,fbm3(q*.34+17.));
  float lit=sat(.54+2.4*(cl-clSun)-.44*band(.71,.93,cl));
  vec3 shade=vec3(.22,.29,.44);
  col=mix(col,mix(shade,vec3(2.14,1.84,1.51),lit),vapor*.70);
  col += vec3(0.52, 0.34, 0.16) * pow(s, 22.0) + vec3(1.65, 1.32, 0.92) * band(0.9992, 0.99992, s);
  return col;
}

// ---------------------------------------------------------------------------
// Steppe terrain materials (desiccated playa polygons, crisp caliche gravel, weathered bluffs)
// ---------------------------------------------------------------------------
vec3 steppeMaterial(vec3 p, vec3 N, float px, out int landType) {
  vec2 q = p.xz;
  float d = basinDist(q);
  float fine = fbm4(q * 1.35);
  float detailFade = 1.0 - band(0.018, 0.14, px);

  // 1. Pale alkali-silted playa crust: crisp mud-crack polygons in low silt pans, feathering to wind-rippled silt
  vec3 alkaliLight = vec3(0.55, 0.50, 0.41);
  vec3 alkaliCrack = vec3(0.30, 0.25, 0.185);
  float panMask = (1.0 - band(1.2, 4.6, d)) * band(0.28, 0.68, fbm3(q * 0.14 + vec2(3.2, -4.1)));
  float mudEdge = (detailFade > 0.02 && panMask > 0.02) ? voronoi2(q * 2.8 + 0.22 * fbm3(q * 1.9)).y : 0.35;
  float crackLine = (1.0 - band(0.018, 0.075, mudEdge)) * detailFade * panMask;
  float sandRipple = 0.5 + 0.5 * sin(q.x * 3.8 + q.y * 1.6 + 2.5 * fbm3(q * 0.42));
  vec3 playa = mix(alkaliLight * (0.90 + 0.14 * fine + 0.06 * sandRipple), alkaliCrack, crackLine * 0.52);

  // 2. Alluvial sandy loam with crisp cellular desert gravel clasts (zero blurry leopard spots!)
  vec3 sandyLoam = mix(vec3(0.29, 0.22, 0.142), vec3(0.42, 0.34, 0.225), fine);
  vec3 darkCrust = vec3(0.155, 0.132, 0.095);
  float crustMask = band(0.48, 0.78, fbm4(q * 0.55 + vec2(3.7, -6.1))) * band(0.78, 0.96, N.y);
  vec3 bench = mix(sandyLoam*vec3(.85,.74,.69),darkCrust*.53,crustMask*.81);
  bench*=.49+.83*fbm3(q*5.)+.22*fine;

  if (detailFade > 0.02) {
    vec2 gv1 = voronoi2(q * 11.5);
    vec2 gv2 = voronoi2(R2 * q * 24.0 + vec2(3.1, -5.2));
    float clast1 = (1.0 - band(0.24, 0.40, gv1.x)) * band(0.32, 0.78, hash(floor(q * 11.5) + 4.1));
    float clast2 = (1.0 - band(0.26, 0.42, gv2.x));
    vec3 calicheCol = mix(vec3(0.46, 0.41, 0.33), vec3(0.56, 0.50, 0.41), hash(floor(q * 11.5)));
    vec3 darkPebble = vec3(0.18, 0.15, 0.12);
    bench = mix(bench, calicheCol, clast1 * 0.23 * detailFade);
    bench = mix(bench, darkPebble, clast2 * 0.18 * detailFade);
    // Subtle wind-scoured sand streaks across alluvial floor
    float windStreak = vnoise(vec2(q.x * 1.4, q.y * 5.2 + 0.8 * fbm3(q * 0.7)));
    bench *= 0.94 + 0.12 * windStreak * detailFade;
  }

  // Fine detritus between the larger angular clasts.
  bench*=1.+detailFade*(.67*(vnoise(q*93.)-.5)+.44*(vnoise(R2*q*164.)-.5));
  float dryGrass = band(0.38, 0.72, fbm3(q * 0.18 + vec2(-5.2, 8.1))) * band(4.2, 10.0, d) * band(0.75, 0.95, N.y);
  vec3 grassTint = mix(vec3(0.26, 0.21, 0.10), vec3(0.36, 0.29, 0.135), fine);
  bench = mix(bench, grassTint, dryGrass * 0.46);

  // 3. Weathered badland sedimentary strata (non-periodic bentonite, sandstone & ironstone)
  float joint=fbm3(vec2(p.x+p.z*.56,p.y*.48)*1.6);
  float yS = .12*joint+p.y * 0.55 + 0.65 * fbm3(q * 0.075 + vec2(2.1, -3.4));
  float stratN1 = vnoise(vec2(yS * 1.45, 1.3));
  float stratN2 = vnoise(vec2(yS * 3.85 + 7.2, 4.9));
  float caprock = band(10.5, 14.2, p.y);
  vec3 buffSand  = vec3(0.45, 0.35, 0.235);
  vec3 paleAsh   = vec3(0.51, 0.46, 0.38);
  vec3 ironClay  = vec3(0.33, 0.175, 0.112);
  vec3 darkRim   = vec3(0.24, 0.175, 0.125);
  vec3 bluffCol = mix(buffSand, paleAsh, band(0.38, 0.76, stratN1) * 0.82);
  bluffCol = mix(bluffCol, ironClay, band(0.58, 0.84, stratN2) * 0.43);
  bluffCol = mix(bluffCol, darkRim, caprock * 0.55);
  float washDust = band(0.68, 0.92, N.y) * (1.0 - caprock * 0.7);
  bluffCol = mix(bluffCol, vec3(0.42, 0.35, 0.25), washDust * 0.58);
  bluffCol *= (.59+.63*joint)*vec3(1.08,.81,.72);
  bluffCol *= 0.80 + 0.34 * ridge(q * 0.48 + vec2(0.0, p.y * 0.32));

  float bars = fbm4(q*vec2(1.8,.42)+fine*.6);
  playa *= .52+.67*bars+.22*panMask;
  // Shallow distributary streaks follow the wash instead of crossing both banks.
  float splay=fbm3(vec2((q.x-basinAxisX(q.y))*2.32,q.y*.37)+bars*.98);
  playa*=.69+.54*splay+.16*band(.32,.67,bars);
  float isPlaya = 1.0 - band(1.3, 5.2, d+3.7*(bars-.5));
  float isBluff = sat((1.0 - band(0.56, 0.86, N.y)) + band(6.2, 11.8, p.y) * (1.0 - band(0.84, 0.96, N.y)));
  vec3 col = mix(bench, playa, isPlaya);
  col = mix(col, bluffCol, isBluff);

  float farMtn = band(140.0, 270.0, length(q - vec2(0.0, 45.0)));
  vec3 mtnCol = mix(vec3(0.16, 0.18, 0.19), vec3(0.30, 0.27, 0.24), band(0.45, 0.85, N.y));
  col = mix(col, mtnCol, farMtn * 0.86);

  if (isBluff > 0.45) landType = 2;
  else if (isPlaya > 0.5) landType = 0;
  else landType = 1;
  return col;
}

// ---------------------------------------------------------------------------
// Sagebrush geometry: gnarled shreddy stems + true 3D isotropic leafy foliage
// ---------------------------------------------------------------------------
bool hitWoodSegment(vec3 o, vec3 v, vec3 a, vec3 b, float r0, float r1,
                    inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId, inout float occl) {
  vec3 axis = b - a;
  float L = length(axis);
  if (L < 0.001) return false;
  axis /= L;
  vec3 q = o - a;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float A = dot(dx, dx) - k * k * dy * dy;
  float B = dot(ox, dx) - k * dy * r;
  float C = dot(ox, ox) - r * r;
  float disc = B * B - A * C;
  if (disc <= 0.0 || abs(A) < 1e-6) return false;
  float at = (-B - sqrt(disc)) / A;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= tBest || y < -.42*r0 || y > L+.48*r1) return false;
  vec3 rad = normalize(ox + dx * at + vec3(1e-5));
  float shred = vnoise(vec2(atan(rad.z, rad.x) * 3.3+1.1*sin(y*18.), y * 12.0));
  tBest = at;
  nBest = normalize(rad - axis * k + 0.33 * (shred - 0.5) * cross(axis, rad));
  cBest = mix(vec3(0.095, 0.082, 0.068), vec3(0.34, 0.29, 0.245), band(.29,.71,shred));
  matId = 1;
  occl = sat(0.36 + 0.60 * (y / L));
  return true;
}

// Streak-free 3D isotropic Artemisia foliage cluster (crisp leaf-tuft micro-porosity & interior twigs)
bool hitFoliageLobe(vec3 o, vec3 v, vec3 center, vec3 radii, vec3 baseCol, float seed, bool fineMode,
                    inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId, inout float occl) {
  vec3 q = (o - center) / radii;
  vec3 d = v / radii;
  float A = dot(d, d);
  float B = dot(q, d);
  float disc = B * B - A * (dot(q, q) - 1.0);
  if (disc <= 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, (-B - sqD) / A);
  float t1 = (-B + sqD) / A;
  if (t1 <= t0 || t0>=tBest) return false;

  int steps = fineMode ? 15 : 8;
  float dt = max(0.005, (t1 - t0) / float(steps));
  float at = t0 + 0.18 * dt;
  bool found = false;
  vec3 rad = vec3(0.0), pos = vec3(0.0);
  float leafVal = 0.0;

  for (int i = 0; i < 15; i++) {
    if (i >= steps || at >= min(tBest,t1)) break;
    rad = q + d * at;
    pos = rad*radii;
    float r2 = dot(rad, rad);
    float az = atan(rad.z, rad.x+1.e-7);
    // Ragged multi-harmonic Artemisia shrub silhouette (breaks rounded cloud-ball outline!)
    float scallop = 0.5 + 0.5 * cos(az * 5.0 + seed * 9.3 + 2.4 * rad.y) *
                    (0.70 + 0.30 * sin(az * 9.0 - seed * 5.1));
    // True 3D isotropic multi-octave leaf-cluster noise (eliminates diagonal planar streaking!)
    vec3 p3 = pos * vec3(65.,38.,65.) + vec3(seed * 17.3, seed * 11.7, -seed * 13.1);
    float clump = 0.48 * vnoise3(p3) + 0.34 * vnoise3(p3 * 2.45 + vec3(4.1, -7.2, 3.3)) +
                  (fineMode ? 0.18 * vnoise3(p3 * 5.6 + vec3(-3.7, 5.1, -6.2)) : 0.09);
    float fill = 1.0 - r2 - 0.40 * (1.0 - scallop) * length(rad.xz);
    if (fill > 0.72 + (clump - 0.47) * 2.29) {
      found = true;
      leafVal = clump;
      break;
    }
    at += dt;
  }
  if (!found) return false;

  vec3 g = normalize(rad / radii);
  // Crisp 3D finite-difference rosette/twig micro-normal (completely isotropic!)
  vec3 np = pos * vec3(157.,92.,157.) + vec3(seed * 9.1, -seed * 6.3, seed * 13.7);
  float n0 = vnoise3(np);
  vec3 leafN = vec3(vnoise3(np + vec3(0.32, 0.0, 0.0)) - n0,
                    vnoise3(np + vec3(0.0, 0.32, 0.0)) - n0,
                    vnoise3(np + vec3(0.0, 0.0, 0.32)) - n0);
  nBest = normalize(g + vec3(0.0, 0.24, 0.0) + 3.52 * leafN);
  float outer = sat(0.40 * length(rad) + 0.60 * (rad.y * 0.5 + 0.5));
  float microLeaf = vnoise3(pos * 89.0 + vec3(seed * 5.0));
  // Dark shadowed woody-twig cavity flecks inside foliage gaps
  float woodyFleck = band(0.70, 0.90, 1.0 - outer) * band(0.55, 0.80, microLeaf);
  vec3 leafTone = mix(baseCol * 0.34, baseCol * vec3(1.24, 1.22, 1.15), outer) *
                  (0.39 + 0.65 * sat(leafVal) + 0.54 * microLeaf);
  cBest = mix(leafTone, vec3(0.11, 0.095, 0.080), woodyFleck * 0.55);
  occl = sat(0.10 + 0.85 * outer);
  matId = 2;
  tBest = at;
  return true;
}

bool intersectShrub(vec3 o, vec3 v, vec2 id, vec2 posXZ, float suit, float loopRad, bool shadowOnly,
                    inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId,
                    inout float occl, inout int tierOut) {
  float groundY = height(posXZ);
  float s1 = hash(id + vec2(2.3, 9.7));
  float s2 = hash(id + vec2(31.1, 4.9));
  float s3 = hash(id + vec2(19.4, 53.2));

  float vigor = mix(0.62, 1.24, s1) * mix(0.75, 1.12, suit);
  float H = (0.58 + 0.52 * s2) * vigor;
  float R = (0.50 + 0.44 * s3) * vigor;

  float windPhase = loopRad - 0.65 * posXZ.x - 0.23 * posXZ.y;
  vec2 sway = vec2(0.039, 0.014) * H * (sin(windPhase) + 0.35 * sin(2.0 * windPhase + s1 * TAU));

  R=min(R*1.19,1.02); H*=.87;
  vec3 bCenter = vec3(posXZ.x + sway.x * 0.5, groundY + H * 0.52, posXZ.y + sway.y * 0.5);
  float bRad = length(vec2(R*1.35,H*1.08))+.13;
  vec3 oc = o - bCenter;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - bRad * bRad);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  float tNear = -proj - sqD;
  if (tNear > tBest || (-proj + sqD) < 0.015) return false;

  float dWash = basinDist(posXZ);
  bool isRabbitbrush = (dWash < 9.5 && s3 > 0.80);
  vec3 sageCol = mix(vec3(0.124, 0.157, 0.102), vec3(0.30, 0.393, 0.344), s2);
  vec3 rabbitCol = mix(vec3(0.32, 0.30, 0.092), vec3(0.46, 0.37, 0.088), s1);
  vec3 leafCol = isRabbitbrush ? rabbitCol : sageCol;

  float distFromCam=length(o-vec3(posXZ.x,groundY,posXZ.y));
  bool nearWood = (!shadowOnly || distFromCam<5.) && (distFromCam < (uReference ? 44.0 : 30.0));
  bool fineLobe = !shadowOnly && (distFromCam < (uReference ? 54.0 : 36.0));
  bool hitAny = false;

  vec3 root=vec3(posXZ.x,groundY-.086,posXZ.y);
  int nLobes=distFromCam<19.?16:(distFromCam<49.?9:4);
  for(int k=0;k<16;k++){
    if(k>=nLobes)break;
    float j=float(k);
    vec2 h=hash2(id+j*17.1);
    float a=s1*TAU+j*2.4+h.y*.83;
    vec2 twist=hash2(id-j*9.4)-.5;
    vec2 dir=vec2(cos(a),sin(a));
    float damage=band(.43,.81,fbm3(posXZ*.48+dir*.44+7.));
    float reach=.05+.71*sqrt(h.x);
    vec2 offset=(dir*reach+vec2(.115,.03)*h.y)*R;
    float lift=H*(.74-.48*reach+.25*h.y)*(1.-.41*damage);
    vec3 knee=root+vec3(offset.x*(.26+.42*h.y)+.061*H,lift*(.23+.37*h.x),offset.y*.48);
    vec3 fork=mix(root,knee,.47)+vec3(.033*H+.18*R*twist.x,.066*H,-.022*R+.16*R*twist.y);
    vec2 bend=sway*lift/H;
    vec3 end=root+vec3(offset.x+bend.x,lift,offset.y+bend.y);
    float r0=(.008+.011*h.y)*vigor;
    if(nearWood){
      if(hitWoodSegment(o,v,root,fork,r0,r0*.78,tBest,nBest,cBest,matId,occl))hitAny=true;
      if(hitWoodSegment(o,v,fork,knee,r0*.81,r0*.60,tBest,nBest,cBest,matId,occl))hitAny=true;
      vec3 elbow=mix(knee,end,.49)+vec3(.163*R*twist.y,.066*H*twist.x,.135*R*twist.x);
      if(hitWoodSegment(o,v,knee,elbow,r0*.62,r0*.38,tBest,nBest,cBest,matId,occl))hitAny=true;
      if(hitWoodSegment(o,v,elbow,end,r0*.4,.003,tBest,nBest,cBest,matId,occl))hitAny=true;
    }
    float size=(1.-.47*damage)*(.116+.146*h.y)*(distFromCam<14.?1.:1.56);
    vec3 radius=vec3(R*size,min(H*(.092+.097*h.x),R*size*1.09),R*size);
    if(distFromCam<14.){
      for(int twig=0;twig<6;twig++){
        vec2 bud=hash2(id+j*5.29+float(twig)*3.9);
        vec3 elbow=mix(knee,end,.49)+vec3(.163*R*twist.y,.066*H*twist.x,.135*R*twist.x);
        vec3 base=bud.x<.5?mix(knee,elbow,.23+1.54*bud.x):mix(elbow,end,1.86*(bud.x-.5));
        float yaw=a+2.39*float(twig)+.72*bud.y;
        vec3 tip=base+vec3(cos(yaw)*R*(.071+.19*bud.x),H*(.07+.21*bud.y),sin(yaw)*R*(.071+.19*bud.x));
        tip.xz+=bend*(.45+.27*bud.x)+vec2(.009,.004)*sin(2.*windPhase+bud.x*6.);
        if(nearWood && hitWoodSegment(o,v,base,tip,.0055*vigor,.0011,tBest,nBest,cBest,matId,occl))hitAny=true;
        if(bud.x<.1+.42*damage)continue;
        // Flowering shoots extend above the new growth, with short alternate panicle branches.
        if(bud.y>.69 && bud.x>.37 && distFromCam<9. && !shadowOnly){
          vec3 apex=tip+vec3(.29*twist.x*R,(.082+.14*bud.x)*H+.051*R,.22*twist.y*R);
          apex.xz+=.46*bend+vec2(.017,.004)*sin(windPhase+.5+bud.x);
          if(hitWoodSegment(o,v,tip,apex,.00165,.00061,tBest,nBest,cBest,matId,occl)){
            hitAny=true;cBest=vec3(.36,.246,.09);occl=.83;
          }
          for(int fl=0;fl<17;fl++){
            vec2 seedPair=hash2(vec2(float(fl)+j,bud.x*17.));
            float f=(float(fl)+.9*seedPair.x)/17.;
            if(seedPair.y<.19)continue;
            float yaw2=f*47.+a+seedPair.y;
            vec3 ear=mix(tip,apex,.41+.59*f);
            vec3 outgrowth=ear+vec3(cos(yaw2)*.014,.022,sin(yaw2)*.014)*(1.1-.71*f)*(.43+seedPair.y)*vigor;
            if(hitWoodSegment(o,v,ear,outgrowth,.00145,.0018*seedPair.x+.00053,tBest,nBest,cBest,matId,occl)){
              hitAny=true;cBest=mix(vec3(.29,.23,.103),vec3(.66,.51,.19),fract(f*5.3+bud.y));occl=.91;
            }
          }
        }
        if(bud.y>.58 && nearWood){
          for(int leaf=0;leaf<4;leaf++){
            vec2 shoot=hash2(bud*27.+float(leaf));
            vec3 sprig=tip+vec3((shoot.x-.5)*.21*R,(.038+.118*shoot.y)*H,(fract(8.*shoot.y)-.5)*.16*R);
            if(hitWoodSegment(o,v,tip,sprig,.0025,.00072,tBest,nBest,cBest,matId,occl))hitAny=true;
            if(hitFoliageLobe(o,v,sprig,vec3(.026,.051,.026)*vigor,leafCol*(1.+.45*shoot.y),j+shoot.x,fineLobe,tBest,nBest,cBest,matId,occl))hitAny=true;
          }
        }
        vec3 spray=vec3(.082*R,.089*H,.082*R)*(.81+.62*bud.y);
        if(hitFoliageLobe(o,v,tip,spray,leafCol*(.61+.74*bud.y),j+bud.x,fineLobe,tBest,nBest,cBest,matId,occl))hitAny=true;
      }
    }
    if(hitFoliageLobe(o,v,end,radius,leafCol*(.7+.55*h.y),s1+j*.37,fineLobe,tBest,nBest,cBest,matId,occl))hitAny=true;
  }
  if(hitAny)tierOut=nearWood?2:(nLobes>4?1:0);
  return hitAny;
}

vec2 selectedCell;
bool traceShrubs(vec3 o, vec3 v, float tMax, float loopRad, bool shadowOnly,
                 out float tBest, out vec3 nBest, out vec3 cBest, out int matId,
                 out float occl, out int tierOut) {
  tBest = min(tMax, shadowOnly ? 26.0 : 148.0);
  nBest = vec3(0.0, 1.0, 0.0);
  cBest = vec3(0.2);
  matId = 0;
  occl = 1.0;
  tierOut = 0;
  bool hit = false;

  // Traverse strips perpendicular to the dominant ray axis. The strip
  // midpoint and the two adjacent lanes cover the full lateral footprint.
  bool flip=abs(v.z)>abs(v.x);
  vec2 org=(flip?o.zx:o.xz)/SHRUB_CELL;
  vec2 dir=flip?v.zx:v.xz;
  float signX=dir.x<0.?-1.:1.;
  float dx=signX*max(abs(dir.x),.00001);

  float start=floor(org.x)-signX;
  for(int i=0;i<72;i++){
    float ix=start+signX*float(i);
    float mid=(ix+.5-org.x)/dx;
    if(mid*SHRUB_CELL>tBest+3.)break;
    if(v.y>0. && o.y+mid*SHRUB_CELL*v.y>25.)break;
    float iz=floor(org.y+mid*dir.y);
    for(int j=-1;j<=1;j++){
      vec2 cell=vec2(ix,iz+float(j));
      if(flip)cell=cell.yx;
      vec2 c=candidatePos(cell);
      vec2 delta=c-o.xz;
      if(abs(dot(delta,vec2(-v.z,v.x)))>1.63*length(v.xz))continue;
      vec2 posXZ; float rMin,suit;
      if(isShrubAccepted(cell,posXZ,rMin,suit)){
        if(intersectShrub(o,v,cell,posXZ,suit,loopRad,shadowOnly,
                          tBest,nBest,cBest,matId,occl,tierOut)){hit=true; selectedCell=cell;}
      }
    }
  }
  return hit;
}

// Arching fountain tussocks of dry steppe bluebunch wheatgrass (Pseudoroegneria spicata)
void traceBunchgrass(vec3 o, vec3 v, vec3 sun, vec3 sunCol, vec3 skyAmb,
                     float tTerrain, float opaqueDepth, float loopRad, inout vec3 color) {
  if(tTerrain>34.)return;
  vec3 ground=o+tTerrain*v;
  const float pitch=.247;
  vec2 fwd=normalize(v.xz+vec2(1.e-7));
  vec2 side=vec2(fwd.y,-fwd.x);
  vec3 axis=vec3(side.x,0.,side.y);
  vec3 up=cross(v,axis);

  float shade=1.;
  vec4 coat=vec4(0.);
  for(int m=-5;m<=1;m++){
    vec2 line=floor(ground.xz/pitch)+round(fwd*float(m)/max(abs(fwd.x),abs(fwd.y)));
    for(int n=-1;n<=1;n++){
      vec2 id=line+(abs(fwd.y)>abs(fwd.x)?vec2(n,0):vec2(0,n));
      vec2 h=hash2(id+12.57);
      vec2 c=(id+.024+.952*hash2(id-42.1))*pitch;
      float mat=fbm3(c*vec2(.82,1.66)-4.);
      vec2 drift=hash2(id+77.)-.5;
      float shelter=fbm3(c*1.32+3.1);
      float moisture=fbm3(c*.63+5.8)*.62+.38*shelter;
      float browse=band(.32,.74,fbm3(c*.89-28.));
      if(h.x>band(.265,.58,.52*moisture+.48*mat)||basinDist(c)<3.8)continue;
      float H=(.077+.41*h.y*h.y)*(.45+.84*moisture+.73*mat)*(1.-.39*browse);
      vec2 off=ground.xz-c;
      if(abs(dot(side,off))>H*1.1+.06)continue;
      vec3 root=vec3(c.x,height(c)-.007,c.y);
      vec3 rel=root-o;
      float t=dot(rel,v);
      vec2 p=vec2(dot(axis,rel),dot(up,rel));
      if(t<.1||t>tTerrain+.3||p.y>H*.52||p.y< -H*1.58)continue;
      float occ=length(off+sun.xz*clamp(-dot(off,sun.xz),0.,H*.92));
      if(opaqueDepth>=tTerrain && abs(root.y-ground.y)<.17)shade=min(shade,mix(.39+.61*band(.02,.045+H*.39,occ),1.,band(18.,33.,t)));
      float wind=loopRad-.79*c.x-.33*c.y;
      float sway=.16+.46*drift.x+.22*sin(wind)+.069*sin(wind*2.+h.x);
      float aa=max(.0006,t*.56/uResolution.y);
      for(int j=0;j<43;j++){
        if(float(j)>12.+24.*h.y-9.*browse+9.*mat)break;
        vec2 b=hash2(id+float(j)*7.23);
        float a=b.x*TAU;
        vec2 lean=vec2(cos(a),sin(a))*(1.-.72*b.y)*(.56+.52*h.x);
        float rise=H*(.23+.95*b.y)*(1.-.62*browse*step(.46,fract(b.x*11.)));
        float broken=step(.72,fract(13.*b.y)+.46*browse-.22*mat);
        rise*=1.-.65*broken;
        vec2 d=H*(lean+vec2(sway,.06)*(.4+.6*b.y)+drift*.39+broken*lean*.43);
        vec2 tip=vec2(dot(d,side),rise*up.y+dot(d,up.xz));
        vec2 start=p+vec2(dot(lean,side)*.031,0.);
        vec2 control=vec2(tip.x*(.08+.65*fract(7.*b.x)),tip.y*(1.16-.61*b.y)+H*.24*broken);
        vec2 from=start;
        for(int k=0;k<4;k++){
          float f=.25*float(k+1);
          vec2 to=start+2.*f*(1.-f)*control+f*f*tip;
          vec2 edge=to-from;
          float u=sat(-dot(from,edge)/max(.0000001,dot(edge,edge)));
          vec2 residual=from+u*edge;
          from=to;
          float y=.25*(u+float(k));
          if(t+y*dot(v,vec3(d.x,rise,d.y))>=opaqueDepth)continue;
          float w=(.0015+.0014*fract(17.*b.x))*(1.-.93*y)
             +.0027*band(.71,.84,y)*(1.-band(.91,1.,y))*step(.88,b.y)*(.82+.18*sin(y*141.));
          float alpha=(1.-band(max(0.,w-aa),w+aa,length(residual)))*min(1.,w/aa);
          vec3 straw=mix(vec3(.088,.046,.023),vec3(.84,.57,.23),sqrt(y)*(.43+.65*b.x)*(.82+.48*h.x));
          vec3 lit=straw*(skyAmb*.61+sunCol*(.073+.42*b.y+.25*y)*(.62+.61*fract(b.x*23.))*mix(.28,1.,band(.04,.56,moisture)));
          coat+=vec4(lit,1.)*(1.-coat.a)*alpha*(1.-band(17.,34.,t));
        }
      }
    }
  }
  color=color*shade*(1.-coat.a)+coat.rgb;
}

// Root contact AO + ecological water-competition gravel halo / nabkha mound tint under spaced sagebrush
vec2 shrubGroundEcology(vec2 q) {
  vec2 baseCell = floor(q / SHRUB_CELL);
  float ao = 1.0;
  float halo = 0.0;
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      vec2 cid = baseCell + vec2(float(dx), float(dy));
      vec2 posXZ; float rMin, suit;
      if (!isShrubAccepted(cid, posXZ, rMin, suit)) continue;
      float rad = 0.92 * mix(0.65, 1.15, hash(cid + vec2(2.3, 9.7)));
      float d = length(q - posXZ);
      ao = min(ao, band(0.10, rad, d));
      // Subtle bare wind-scoured / water-competition pale soil collar ringing each spaced shrub
      float ring = band(rad * 0.65, rad * 1.05, d) * (1.0 - band(rad * 1.15, rMin * 0.86, d));
      halo = max(halo, ring);
    }
  }
  return vec2(mix(0.18, 1.0, ao), halo);
}

vec3 debugRejectionOverlay(vec2 q, vec3 N, vec3 sun) {
  float shade = 0.32 + 0.68 * sat(dot(N, sun));
  float suitHere = shrubSuitability(q);
  vec3 base = mix(vec3(0.14, 0.16, 0.19), vec3(0.27, 0.26, 0.23), band(0.28, 0.45, suitHere)) * shade;

  vec2 c0 = floor(q / SHRUB_CELL);
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      vec2 cid = c0 + vec2(float(dx), float(dy));
      vec2 posXZ; float rMin, suit;
      int st = evalCellStatus(cid, posXZ, rMin, suit);
      if (st == 0) continue;
      float dist = length(q - posXZ);
      if (st == 2) {
        float halfR = 0.5 * rMin;
        float ring = 1.0 - band(0.04, 0.11, abs(dist - halfR));
        float fill = (1.0 - band(0.0, halfR, dist)) * 0.24;
        float dotC = 1.0 - band(0.16, 0.26, dist);
        base = mix(base, vec3(0.08, 0.72, 0.85), fill + ring * 0.85);
        base = mix(base, vec3(0.12, 0.96, 0.45), dotC);
      } else if (st == 1) {
        float dotR = 1.0 - band(0.14, 0.24, dist);
        float ringR = (1.0 - band(0.03, 0.08, abs(dist - 0.5 * rMin))) * 0.48;
        base = mix(base, vec3(0.95, 0.26, 0.14), ringR);
        base = mix(base, vec3(1.0, 0.52, 0.10), dotR);
      }
    }
  }
  if (uOpen > 0.5) {
    float line = 1.0 - band(0.06, 0.16, abs(q.x));
    base = mix(base, vec3(1.0, 0.95, 0.35), line * 0.85);
  }
  return base;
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

// Ray intersection with buried fragments bounded by pairs of fracture planes.
void apron(vec3 p,vec3 v,vec3 sun,float dist,inout vec3 N,inout vec3 albedo,inout float vis){
  if(dist>16.)return;
  float best=0.,shade=1.;
  for(int layer=0;layer<2;layer++){
    float stepSize=layer==0?.31:.097;
    vec2 cell=floor(p.xz/stepSize);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
      vec2 id=cell+vec2(i,j);
      vec2 h=hash2(id+5.2);
      vec2 c=(id+.11+.78*hash2(id-6.8))*stepSize;
      float lag=fbm3(c*1.75+5.1);
      if(h.x>lag+(layer==0?-.19:.17))continue;
      float R=stepSize*(.052+.315*h.y*h.y)*(.54+.95*lag);
      vec2 delta=p.xz-c;
      if(dot(delta,delta)>R*R*7.)continue;
      vec3 q=vec3(delta.x,p.y-height(c)+.153*R,delta.y)/R;
      float a=hash(id-1.5)*TAU;
      vec3 U=vec3(cos(a),0,sin(a)),W=vec3(-U.z,0,U.x);
      float enter=-5.,leave=0.;
      vec3 norm=vec3(0,1,0);
      for(int k=0;k<6;k++){
        vec3 n=k==0?U:k==1?W:k==2?vec3(.18-h.x*.45,1.,.24*h.y):k==3?.83*U+.73*W+vec3(0,.63,0):k==4?W-.74*U-vec3(0,.72,0):vec3(0,1,0)+.56*U-.41*W;
        float b=k==0?1.:k==1?.48+.35*h.x:k==2?.3+.32*h.y:k==5?.62:.94;
        float dv=dot(n,v);
        float mid=-dot(q,n)/(abs(dv)<1.e-6?1.e-6:dv);
        float halfT=b/max(1.e-6,abs(dv));
        if(mid-halfT>enter){enter=mid-halfT;norm=-sign(dv)*normalize(n);}
        leave=min(leave,mid+halfT);
      }
      shade=min(shade,.38+.62*band(.48,1.54,length(q.xz+sun.xz*.57)));
      if(enter>=leave||enter*R>=best)continue;
      best=enter*R;
      N=normalize(norm+.54*normalize(q+v*enter+vec3(.0001)));
      albedo=mix(vec3(.166,.126,.092),vec3(.41,.32,.24),hash(id-72.))*(.75+.5*vnoise3((q+v*enter)*5.));
    }
  }
  if(best==0.){vis*=shade;albedo*=.45+.55*shade;}
}
vec3 render(vec2 samplePos) {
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
  if (!customCam) eye.y = max(eye.y, height(eye.xz) + 0.65);

  vec2 uv = (2.0 * samplePos - uResolution) / uResolution.y;
  float fovScale = (viewMode == 1) ? 0.435 : 0.56;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_DEF);
  vec3 sunCol = vec3(2.68, 2.07, 1.48);
  vec3 skyAmb = vec3(0.245, 0.338, 0.49);
  vec3 bounceCol = vec3(0.24, 0.18, 0.11);

  if (uLightMode == 2) {
    sun = normalize(vec3(0.92, 0.16, -0.36));
    sunCol = vec3(2.55, 1.60, 0.88);
    skyAmb = vec3(0.24, 0.32, 0.44);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(-0.24, 0.18, 0.95));
    sunCol = vec3(2.65, 1.56, 0.82);
    skyAmb = vec3(0.26, 0.34, 0.48);
  } else if (uLight == 1) {
    sun = normalize(vec3(0.28, 0.90, -0.33));
    sunCol = vec3(1.65, 1.60, 1.48);
  } else if (uLight == 2) {
    sun = normalize(vec3(0.82, 0.22, 0.52));
    sunCol = vec3(2.40, 1.64, 0.96);
  }


  // Conservative terrain raymarch (eliminates steep-bluff overshoot slivers!)
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 175.0;
  if (eye.y > ceiling) t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  int maxSteps = uReference ? 820 : 500;
  float slopeBound = uReference ? SLOPE * 1.40 : SLOPE;
  for (int i = 0; i < 820; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float minS = (uReference ? 0.010 : 0.020) + t * (uReference ? 0.0021 : 0.0028);
    float safeS = gap / (0.18 + max(0.0, -v.y) + slopeBound * length(v.xz));
    if(p.z>41. && p.z<82. && p.x>6. && p.x<43. && p.y<24.){
      safeS*=.26;minS*=.34;
    }
    t += max(minS, min(safeS, FAR * 0.014));
  }

  vec3 color = sky(v, sun, loopRad);

  float tTerrain = hit ? t : FAR;

  if (hit) {
    int refineSteps = uReference ? 8 : 6;
    for (int i = 0; i < 8; i++) {
      if (i >= refineSteps) break;
      float m = 0.5 * (t + lo);
      if ((eye + m * v).y > height((eye + m * v).xz)) lo = m;
      else t = m;
    }
    tTerrain = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / uResolution.y);
    float eps=max(.012,footprint*.66)+band(95.,245.,t)*.92;
    vec3 N = terrainNormal(q, eps);

    int landType = 1;
    vec3 albedo = steppeMaterial(p, N, footprint, landType);

    float bumpFade = 1.0 - band(0.012, 0.10, footprint);
    vec2 bq = q * 29.4 + vec2(p.y * 1.4, 0.0);
    N = normalize(N + bumpFade * .51 * vec3(vnoise(bq + vec2(0.12, 0.0)) - vnoise(bq - vec2(0.12, 0.0)),
                                             0.0,
                                             vnoise(bq + vec2(0.0, 0.12)) - vnoise(bq - vec2(0.0, 0.12))));

    // Broken rock surfaces sampled in three dimensions on steep strata.
    if(landType==2 && t<160.){
      vec3 face=p*vec3(2.1,3.44,2.1);
      float cleft=vnoise3(face);
      vec3 gradient=vec3(vnoise3(face+vec3(.29,0,0)),
                         vnoise3(face+vec3(0,.29,0)),
                         vnoise3(face+vec3(0,0,.29)))-cleft;
      float exposed=(1.-band(.57,.93,N.y))*(1.-band(.11,.25,footprint));
      N=normalize(N+1.75*exposed*(gradient-N*dot(gradient,N)));
      albedo*=1.+exposed*(.58*(cleft-.48)+.41*(vnoise3(face*2.75)-.5));
    }
    float vis = 1.0;
    float reach = 0.065;
    for (int i = 0; i < 44; i++) {
      vec3 sp = p + sun * reach + N*.026;
      float g = sp.y - height(sp.xz);
      vis = min(vis, sat(0.5 + (g+.017) / (0.08 + reach * 0.092)));
      if(t>145. && i>10)break;
      if (vis < 0.005 || reach > 180.0) break;
      reach += clamp(g * 0.58, reach * 0.11 + 0.05, reach * 0.26 + 1.8);
    }

    if (vis > 0.02 && t < 115.0) {
      float sT, sOcc; vec3 sN, sC; int sMat, sTier;
      if (traceShrubs(p + N * 0.05, sun, 18.0, loopRad, true, sT, sN, sC, sMat, sOcc, sTier))
        vis *= 0.24;
    }

    if(landType==1)apron(p,v,sun,t,N,albedo,vis);
    float cloudShade = 0.51 + 0.62 * band(.27,.63,fbm3(q*.033+8.));
    float nd = max(dot(N, sun), 0.0);
    vec2 eco = shrubGroundEcology(q);
    // Subtle pale bare-earth competition halo around each spaced shrub reinforces blue-noise spacing on the land
    if (landType == 1) {
      albedo = mix(albedo, vec3(0.41, 0.34, 0.24), eco.y * 0.24);
    }
    vec3 illum = skyAmb * (0.48 + 0.52 * N.y) * eco.x +
                 bounceCol * (0.50 - 0.50 * N.y) +
                 sunCol * nd * vis * cloudShade;
    color = albedo * illum;



    if (uOpen > 0.5 && uDebug == 0) {
      float seam = 1.0 - band(0.05, 0.16, abs(q.x));
      color = mix(color, vec3(0.95, 0.85, 0.38) * 1.1, seam * 0.55);
    }

    float haze = 1.0 - exp(-t / HAZE*(.76+.49*band(125.,330.,t)));
    vec3 fogCol = mix(vec3(0.115, 0.258, 0.54), sky(vec3(v.x, 0.045, v.z), sun, 0.) * 0.76, 0.28);
    color = mix(color, fogCol, haze);

    if (uDebug == 1) {
      color = debugRejectionOverlay(q, N, sun);
    } else if (uDebug == 2) {
      vec3 landCol = (landType == 0) ? vec3(0.84, 0.72, 0.34) :
                     (landType == 2) ? vec3(0.76, 0.28, 0.18) : vec3(0.32, 0.42, 0.28);
      float contour = 1.0 - band(0.03, 0.10, abs(fract(p.y * 0.5) - 0.5));
      color = mix(landCol * (0.42 + 0.58 * sat(dot(N, sun))), vec3(0.95), contour * 0.28);
    }
  } else if (uDebug != 0) {
    color = vec3(0.10, 0.12, 0.16);
  }

  float shrubT, shrubOcc; vec3 shrubN, shrubC; int shrubMat, shrubTier;
  if (traceShrubs(eye, v, tTerrain, loopRad, false, shrubT, shrubN, shrubC, shrubMat, shrubOcc, shrubTier)) {
    vec3 sp = eye + v * shrubT;
    vec2 trunk=candidatePos(selectedCell);
    float relHeight=(sp.y-height(trunk));
    float shVis=.28+.72*band(.05,.76,relHeight+.47*dot(sp.xz-trunk,sun.xz));
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 1.1;
      if ((sp + sun * r).y < height((sp + sun * r).xz)) { shVis = 0.22; break; }
    }
    float diff = max(0.0, dot(shrubN, sun));
    float wrap = sat((dot(shrubN, sun) + 0.42) / 1.42);
    float dTerm = (shrubMat == 2) ? wrap : diff;
    float rim = pow(sat(1.0 - abs(dot(shrubN, -v))), 2.5) * (shrubMat == 2 ? 0.13 : 0.0);
    float back = pow(sat(dot(v, sun)), 3.0) * (shrubMat == 2 ? 0.58 : 0.0);
    vec3 amb = skyAmb * (0.68 + 0.32 * shrubN.y) * shrubOcc + bounceCol * (0.5 - 0.5 * shrubN.y) * 0.85;
    vec3 sCol = shrubC * (amb + sunCol * shVis * (0.12 + 0.88 * dTerm) * shrubOcc) +
                shrubC * vec3(1.25, 1.22, 1.08) * (back * (0.35 + 0.65 * shVis) + rim * 0.45);

    float haze = 1.0 - exp(-shrubT / HAZE*.76);
    vec3 fogCol = mix(vec3(0.115, 0.258, 0.54), sky(vec3(v.x, 0.045, v.z), sun, 0.) * 0.76, 0.28);
    color = mix(sCol, fogCol, haze);

    if (uDebug == 1) {
      vec2 cid = selectedCell;
      vec2 ptmp; float rtmp, stmp;
      int st = evalCellStatus(cid, ptmp, rtmp, stmp);
      vec3 tag = (st == 2) ? vec3(0.14, 0.88, 0.52) : vec3(0.98, 0.42, 0.14);
      color = tag * (0.45 + 0.55 * wrap);
    } else if (uDebug == 2) {
      vec3 tierCol = (shrubTier == 2) ? vec3(0.15, 0.86, 0.92) :
                     (shrubTier == 1) ? vec3(0.45, 0.90, 0.25) : vec3(0.95, 0.78, 0.22);
      color = tierCol * (0.42 + 0.58 * wrap);
    }
  }

  if (uDebug == 0)traceBunchgrass(eye,v,sun,sunCol,skyAmb,tTerrain,min(shrubT,tTerrain),loopRad,color);
  if (uDebug == 0) color = aces(color * 1.12);
  vec3 outCol = pow(clamp(color, 0.0, 1.0), vec3(1.0 / 2.2));
  if (uLightMode == 1) {
    float g = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(g);
  }
  return outCol;
}
void main(){
  vec2 jitter=vec2(.24,-.27);
  vec3 c=vec3(0.);
  if(uResolution.y<400.){fragColor=vec4(render(gl_FragCoord.xy),1.);return;}
  for(int sampleIndex=0;sampleIndex<2;sampleIndex++){
    c+=render(gl_FragCoord.xy+(sampleIndex==0?jitter:-jitter));
  }
  fragColor=vec4(.5*c,1.);
}
