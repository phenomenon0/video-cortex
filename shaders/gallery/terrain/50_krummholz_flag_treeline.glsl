#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-50-krummholz-flag-treeline
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Topographic wind-exposure treeline krummholz, flag-crown procedural proxy instancing,
// and spindrift atmospheric scattering derived originally for this study.
precision highp float;
precision highp int;

// Wind-pruned krummholz along a high alpine mountain saddle.
// Exposure-aligned flag crowns, stripped silvered windward snags, and prostrate layering mats
// transition continuously with elevation, convexity, and leeward aspect into tall sheltered spruce.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = crisp afternoon alpine breeze; > 0.5 = gale gust & denser spindrift
uniform int uView;        // 0 = hero saddle view, 1 = close flag-tree & prostrate mat, 2 = reverse from spruce basin
uniform int uCamMode;     // 0 = hero framing, 1 = macro close-up (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = hero cross-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default sun, 1 = high alpine midday, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = wind-exposure & phenotype map, 2 = DDA placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary terrain traversal & higher proxy LOD
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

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
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
float fb3(vec2 p) {
  return 0.56 * n(p) + 0.29 * n(R * p * 2.04 + vec2(13.7, -5.2)) +
         0.15 * n(p * 4.17 - vec2(7.1, 11.3));
}
float fb(vec2 p) {
  return 0.52 * n(p) + 0.26 * n(R * p * 2.03 + vec2(17.1, -8.3)) +
         0.14 * n(p * 4.19 - vec2(8.3, 4.1)) + 0.08 * n(R * p * 8.37 + vec2(3.1, 9.7));
}
float ridge(vec2 p) {
  float v = 2.0 * fb(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.0025);
}
// Broad-crested C2 alpine massif multifractal (geologically plausible ridges, never skinny sawtooth tips)
float alpineMassif(vec2 p) {
  float acc = 0.0;
  float amp = 0.56;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    // Softened C2 ridge crest avoids artificial pinched knife-spikes while preserving real cirque walls
    float v = 1.0 - sqrt(s * s + 0.032);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(11.3, -7.7);
    amp *= 0.46;
  }
  return acc;
}

// Prevailing west-southwest gale sweeping across the saddle from left to right.
const vec2 WIND_DIR  = vec2(0.9798, 0.2);
const vec2 WIND_PERP = vec2(-0.2, 0.9798);

const float UNIT = 5.0;
const float FAR = 920.0;
const float SLOPE = 4.2;
const float HAZE = 485.0;
const float CELL = 5.8;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
// Hero frames the full wind-exposure treeline gradient: foreground lichen-crusted granite &
// prostrate krummholz mats -> iconic wind-pruned flag trees with tattered downwind banners on the
// saddle lip -> continuous descent into taller upright sheltered Engelmann spruce on the right flank ->
// crisp high-contrast glaciated alpine peaks behind.
const vec3 EYE     = vec3(-2.45, 2.18, -4.05);
const vec3 LOOK    = vec3(0.27, 2.80, 9.0);
const vec3 CLOSE   = vec3(-1.3, 2.15, -0.36);
const vec3 CLOOK   = vec3(-1.75, 3.15, 9.0);
const vec3 REVERSE = vec3(46.0, 16.5, 58.0);
const vec3 RLOOK   = vec3(-12.0, 5.2, 4.0);
// Crisp late-afternoon alpine cross-light raking from front-right across the granite & flag crowns
const vec3 SUN_DEF = vec3(0.91, 0.44, -0.18);

// Domain-warped fractured alpine granite ledges, tabular exfoliation slabs & bedded bedrock ribs
float graniteLedges(vec2 p) {
  vec2 w = vec2(fb3(p * 0.14 + vec2(3.1, -1.7)), fb3(p * 0.14 + vec2(-5.4, 2.9))) - 0.5;
  vec2 q = p + 2.6 * w;
  float joint1 = ridge(q * vec2(0.14, 0.26) + vec2(1.7, 4.2));
  float joint2 = ridge(R * q * vec2(0.30, 0.18) - vec2(2.3, 0.9));
  // Terraced tabular granite slabs (flat upper faces, crisp frost-split edges, never cones!)
  float rawBench = fb3(q * vec2(0.22, 0.34) + vec2(5.1, -2.3));
  float tabular = band(0.46, 0.62, rawBench) * (0.65 + 0.35 * ridge(q * 0.72 + vec2(1.4, 3.1)));
  return 0.38 * joint1 + 0.24 * joint2 + 0.38 * tabular;
}

// Clustered low tabular granite outcrop mask (natural flat-topped alpine bedrock benches)
float graniteOutcropMask(vec2 p) {
  vec2 w = vec2(fb3(p * 0.15 + vec2(1.2, -3.4)), fb3(p * 0.15 + vec2(-2.8, 2.1))) - 0.5;
  vec2 q = p + 2.2 * w;
  float cluster = band(0.44, 0.72, fb3(q * 0.085 + vec2(4.1, -1.7)));
  float slab = band(0.48, 0.66, fb3(q * vec2(0.28, 0.42) + vec2(2.3, 6.1)));
  return cluster * slab;
}

// Alpine mountain saddle (col) with windward rocky crest on left, curved col across center,
// sheltered leeward basin dropping steadily to the right, and a broad connected glaciated massif behind
// with subordinate buttress spurs, intervening cirque drainages, and sweeping saddles (zero narrow spikes!).
// Joint sets transect a sloping bench. Eroded edges collect drift.
float slab(vec2 p){
 vec2 q=R*p+.13*(fb3(p*3.6)-.5);
 vec2 f=q*vec2(.42,.79);
 float a=n(f+1.7);
 float b=n(R*f*vec2(1.7,1.1)-.64);
 float block=min(abs(a-.44),abs(b-.54));
 float cracks=min(block,.53*abs(n(p*1.48)-.49)+.15*n(p*.88));
 float shelf=.22+.37*n(q*.96)+.08*ridge(q*3.);
 float fill=.08+.26*fb3(p*vec2(.47,.99));
 return max(fill,min(shelf,cracks*4.6+.012))+.065*ridge(q*5.2);
}
float height(vec2 p) {
  float crestZ = 10.0 + 11.0 * sin(p.x * 0.024) - 0.10 * p.x;
  float dz = p.y - crestZ;

  float colArch = 20.5 * exp(-sq(dz / 58.0));
  float leftCrag = 32.0 * (1.-band(-72.,-14.,p.x)) * (0.58 + 0.42 * exp(-sq((dz - 8.0) / 76.0)));
  float leeBasin = -18.0 * band(3.0, 48.0, p.x) * (1.0 - 0.62 * band(85.0, 175.0, p.y));
  float farRightFlank = 22.0 * band(95.0, 215.0, p.x) * band(15.0, 120.0, p.y);

  // Broad intervening glacial trough valley separating our foreground saddle from the distant massif
  float trough = -13.0 * exp(-sq((p.y - 122.0) / 56.0)) * band(-90.0, 60.0, p.x);

  float massif=0.;
  if(p.y>100.){
  // Broad connected distant alpine granite massif (z > 165m):
  // Continuous undulating divide ridge with broad shoulders, wide high col (x ~ -15..+35),
  // subordinate descending buttress ridges, and carved U-shaped cirque drainages — realistic ~30-40 deg flanks!
  vec2 mp = p + 28.0 * (vec2(fb3(p * 0.0045 + vec2(1.9, -2.4)),
                             fb3(p * 0.0045 + vec2(-3.1, 1.7))) - 0.5);
  float divideZ = 355.0 + 48.0 * sin(mp.x * 0.0085 + 0.6) - 0.14 * mp.x;
  float distDivide = (mp.y - divideZ) / 145.0;
  float rangeEnvelope = band(155.0, 320.0, mp.y) * exp(-0.42 * sq(max(0.0, distDivide - 0.35)));
  // Connected summit shoulders along the main divide (wide horizontal scale ~180-240m, never narrow cones!)
  float westShoulder = 42.0 * exp(-sq((mp.x + 110.0) / 175.0) - sq((mp.y - 340.0) / 145.0));
  float eastShoulder = 46.0 * exp(-sq((mp.x - 115.0) / 195.0) - sq((mp.y - 395.0) / 155.0));
  float farRange     = 34.0 * band(340.0, 560.0, mp.y) * (0.55 + 0.45 * fb3(mp * 0.0038 + vec2(4.1, 1.3)));
  // Subordinate buttress spurs descending obliquely into the valley trough with intervening cirque drainages
  float spurs = rangeEnvelope * (
      18.0 * sin(mp.x * 0.022 + mp.y * 0.008) * exp(-sq((mp.y - 265.0) / 110.0)) +
      44.0 * alpineMassif(mp * vec2(0.0036, 0.0042) + vec2(2.1, -0.8)) +
      20.0 * ridge(mp * vec2(0.0095, 0.0085) + vec2(-1.4, 3.2)));
  // Gentle U-shaped glacial cirque bowl carved into the central massif saddle
  float cirqueDrain = -16.0 * exp(-sq((mp.x - 12.0) / 72.0) - sq((mp.y - 285.0) / 78.0));
  float spur=mp.x-.27*(mp.y-330.);
  float ribs=alpineMassif(vec2(spur*.026,mp.y*.009)+1.7);
  float horn=47.*exp(-abs(spur-158.)/56.-abs(mp.y-340.)/78.);
  massif=band(100.,172.,p.y)*(.48*westShoulder + .57*eastShoulder + farRange + .68*spurs + cirqueDrain +
     rangeEnvelope*(32.+(ribs-.48)*49.+10.*ridge(mp*.064)+2.65*ridge(mp*.151))+horn)*(1.-.44*exp(-sq((mp.x-13.)/108.)));

  }
  float macroRelief = 4.6 * fb(p * 0.019 + vec2(3.1, -1.7)) +
                      1.8 * alpineMassif(p * vec2(0.030, 0.024) + vec2(1.2, 2.7));
  float rockZone = band(15.0, 27.0, 7.5 + colArch + leftCrag + leeBasin) * (1.0 - band(105.0, 155.0, p.y));
  float ledges = rockZone * (.82*fb3(p*.32)+.13*ridge(p*.74)+.74*slab(p)+.034*n(p*5.7)+.018*n(R*p*12.));

  return 7.5 + colArch + leftCrag + leeBasin + farRightFlank + trough + massif + macroRelief + ledges;
}

// Physical topographic wind-exposure field in [0, 1]:
// Integrates treeline elevation, ridge convexity (TPI), and windward-vs-leeward slope aspect.
float windExposure(vec2 q, out float hOut, out vec2 gradOut) {
  float h0 = height(q);
  hOut = h0;
  float d = 4.0;
  float hxP = height(q + vec2(d, 0.0));
  float hxM = height(q - vec2(d, 0.0));
  float hzP = height(q + vec2(0.0, d));
  float hzM = height(q - vec2(0.0, d));
  gradOut = vec2(hxP - hxM, hzP - hzM) / (2.0 * d);

  float r = 14.0;
  float hAvg = 0.25 * (height(q + vec2(r, 0.0)) + height(q - vec2(r, 0.0)) +
                       height(q + vec2(0.0, r)) + height(q - vec2(0.0, r)));
  float tpi = h0 - hAvg;

  float elevTerm   = band(11.5, 30.5, h0);
  // Slopes rising downwind face into the wind (windward = high exposure; leeward drop = low exposure)
  float aspectWind = dot(gradOut, WIND_DIR);
  float aspectTerm = band(-0.32, 0.22, aspectWind);
  float convexTerm = band(-2.2, 2.2, tpi);
  float microGust  = (fb3(q * 0.042 + vec2(4.1, 1.9)) - 0.5) * 0.12;

  return sat(0.45 * elevTerm + 0.35 * aspectTerm + 0.22 * convexTerm + microGust);
}

struct TreeSpec {
  vec2 root;
  float baseH;
  float expVal;
  float height;
  float width;
  float flagFactor;
  float prostrate;
  float lean;
  float seed;
  vec2 slopeGrad;
  bool valid;
};

TreeSpec evalTreeCell(vec2 id) {
  TreeSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(17.3, 41.9));
  float seed = hash(id + vec2(73.1, 19.7));
  vec2 root = (id + 0.16 + 0.68 * rnd) * CELL;

  // Keep camera lanes cleanly open (hero, close, reverse) and avoid cropping a tree right next to EYE
  float camClear = band(3.5, 6.5, length(root - EYE.xz)) *
                   band(2.5, 4.5, length(root - CLOSE.xz)) *
                   band(7.5, 13.0, length(root - REVERSE.xz));
  if (camClear < 0.15 || (root.y>11.7 && root.y<28. && root.x<4. && root.x>-9.)) return s;

  // Deterministic museum hero placements on the foreground/saddle lip:
  // (-2,-2) & (-2,-1): foreground prostrate krummholz layering mats hugging the wind-scoured granite lip
  // (-1, 1), (0, 2), (1, 1): sculptural wind-pruned flag trees in clean profile along the col
  bool isHeroMat  = (id == vec2(-2.0, -2.0) || id == vec2(-2.0, -1.0));
  bool isHeroFlag = (id == vec2(-1.0, 1.0)  || id == vec2(0.0, 2.0) || id == vec2(1.0, 1.0));
  // Open wind-scoured granite sightline across center-right foreground so the sheltered tall spruce
  // forest down on the right leeward flank reads clearly in continuous transition behind the flag trees!
  if (id == vec2(-1.0, -2.0) || id == vec2(0.0, -2.0) || id == vec2(0.0, -1.0) ||
      id == vec2(1.0, -1.0)  || id == vec2(1.0, -2.0) || id == vec2(2.0, -1.0) ||
      id == vec2(-3.0, -3.0) || id == vec2(-3.0, -2.0)) {
    return s;
  }

  if (id == vec2(-2.0, -2.0)) { root = (id + vec2(0.45, 0.58)) * CELL; seed = 0.80; }
  if (id == vec2(-2.0, -1.0)) { root = (id + vec2(0.16, 0.48)) * CELL; seed = 0.66; }
  if (id == vec2(-1.0,  1.0)) { root = (id + vec2(0.42, 0.55)) * CELL; seed = 0.84; }
  if (id == vec2( 0.0,  2.0)) { root = (id + vec2(0.69, 0.82)) * CELL; seed = 0.16; }
  if (id == vec2( 1.0,  1.0)) { root = (id + vec2(0.84, 0.87)) * CELL; seed = 0.29; }

  float h0;
  vec2 grad;
  float ex = windExposure(root, h0, grad);
  float slopeSteep = length(grad);
  if (!isHeroMat && !isHeroFlag && (h0 > 37.5 || slopeSteep > 0.76)) return s;

  // Dense sheltered spruce stand in low-exposure lee basin; sparser sculptural flags & mats on col
  float prob = mix(0.86, 0.36, band(0.32, 0.84, ex)) *
               (1.0 - band(31.5, 37.5, h0)) *
               (1.0 - band(0.50, 0.74, slopeSteep)) * camClear;
  if (!isHeroMat && !isHeroFlag && hash(id + vec2(91.7, 53.3)) >= prob) return s;

  float flagF = band(0.24, 0.66, ex);
  float prost = band(0.64, 0.84, ex);
  if (isHeroMat) {
    ex = max(ex, 0.82);
    flagF = 0.94;
    prost = 0.90;
  } else if (isHeroFlag) {
    ex = mix(0.50, 0.64, seed);
    flagF = mix(0.76, 0.92, seed);
    prost = 0.08;
  }

  // Continuous morphology spectrum:
  // 11..18.5m tall upright sheltered spruce -> 3.8..7.2m gnarled flag tree -> 0.85..1.8m prostrate mat
  float hSpruce = 11.0 + 7.5 * sq(seed);
  float hFlag   = 3.8 + 3.4 * seed;
  float hMat    = 0.85 + 0.90 * seed;
  float pocket=fb3(root*vec2(.065,.14)+3.8);
  float damage=band(.33,.66,pocket+.25*(seed-.5))*flagF;
  float treeH = mix(mix(hSpruce,hFlag,flagF),hMat,prost);
  if(id!=vec2(-1,1)) treeH*=mix(.69,1.09,hash(id+23.45))*(1.-damage*.34);
  float treeW   = mix(mix(2.2 + 1.1 * seed, 1.68 + .74 * seed, flagF), 2.4 + 1.25 * seed, prost);

  s.root = root;
  s.baseH = h0;
  s.expVal = ex;
  s.height = treeH;
  s.width = treeW;
  s.flagFactor = flagF;
  s.prostrate = prost;
  s.lean = mix(0.03, 0.12+.20*damage+.095*seed, flagF) + 0.28 * prost;
  s.seed = seed;
  s.slopeGrad = grad;
  s.valid = true;
  return s;
}

// Ground terrain materials: fractured alpine granite with Rhizocarpon map lichen,
// tawny sedge & russet heather fellfield, dark mossy spruce duff, and couloir snowfields.
vec3 terrainMaterial(vec3 p, vec3 N, float px, float ex, out float snowAmt) {
  vec2 q = p.xz;
  float y = p.y;
  float macro = fb(q * 0.055 + vec2(1.4, -2.2));
  float fine  = fb(q * 0.42 + vec2(-3.1, 4.7));
  float scree = fb3(q * 1.45 + vec2(6.3, -2.1));
  float crk   = ridge(q * 0.24 + vec2(2.0, 1.1));
  float ledge = graniteLedges(q);

  // Fractured alpine granite: pale quartz-grey faces, dark joint crevices, warm iron weathering
  vec3 granLight = vec3(0.42, 0.40, 0.37);
  vec3 granDark  = vec3(0.075, 0.082, 0.098);
  float outcrop  = graniteOutcropMask(q);
  vec3 granite   = mix(granDark, granLight, 0.18 + 0.50 * fine + 0.24 * scree + 0.24 * outcrop);
  granite = mix(granite, vec3(0.28, 0.22, 0.15), band(0.48, 0.80, crk) * 0.50);
  // Crisp dark fracture crevices between rock ribs
  granite *= mix(1.0, 0.52, band(0.68, 0.90, ridge(q * 0.55 + vec2(1.3, 3.7))) * (1.0 - outcrop * 0.5));
  // Steep upper cirque cliff faces vs slope-dependent talus/scree aprons fanning at angle of repose (26-38 deg)
  float highCliff = band(42.0, 82.0, y) * (1.0 - band(0.56, 0.80, N.y));
  vec3 darkSlate = mix(vec3(0.055, 0.068, 0.092), vec3(0.19, 0.205, 0.23), fine);
  granite = mix(granite, darkSlate, highCliff * 0.90);
  // Slope-dependent talus/scree apron carpeting moderate lower massif flanks (N.y in [0.72, 0.90], y in [34, 85])
  float screeApron = band(32.0, 56.0, y) * (1.0 - band(74.0, 102.0, y)) *
                     band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 screeCol = mix(vec3(0.20, 0.20, 0.19), vec3(0.35, 0.34, 0.31), 0.35 + 0.65 * scree);
  granite = mix(granite, screeCol, screeApron * 0.72);

  // Crustose yellow-green Rhizocarpon map lichen colonizing wind-scoured foreground granite slabs
  float lichen = band(0.48, 0.72, fb3(q * 0.72 + vec2(8.1, -3.4)) + 0.18 * outcrop) *
                 band(0.42, 0.84, N.y) * band(0.36, 0.86, ex) * (1.0 - band(38.0, 54.0, y));
  granite = mix(granite, vec3(0.30, 0.34, 0.10), lichen * 0.68);

  // Alpine fellfield sedge / golden-russet crowberry & dark heather cushions across the col
  float tuft = fb3(q * 3.8 + vec2(-2.1, 5.4));
  vec3 sedge   = mix(vec3(0.13, 0.125, 0.052), vec3(0.26, 0.19, 0.075), fine);
  vec3 heather = mix(vec3(0.11, 0.062, 0.038), vec3(0.22, 0.105, 0.052), macro);
  vec3 turf    = mix(sedge, heather, band(0.30, 0.70, macro)) * (0.72 + 0.48 * tuft);

  // Sheltered subalpine forest floor: mossy needle duff & dark bilberry under tall spruce
  vec3 duff = mix(vec3(0.040, 0.072, 0.034), vec3(0.100, 0.128, 0.048), fine);

  float soilMask    = band(0.56, 0.86, N.y) * (1.0 - band(32.0, 44.0, y)) * (1.0 - outcrop * 0.90);
  float forestFloor = (1.0 - band(0.18, 0.48, ex)) * soilMask;
  float tundraFloor = band(0.16, 0.56, ex) * (1.0 - band(0.68, 0.90, ex)) * soilMask *
                      (1.0 - 0.62 * band(0.46, 0.78, ledge));

  vec3 col = mix(granite, turf, tundraFloor * 0.88);
  col = mix(col, duff, forestFloor * 0.92);

  // Selective snowdrifts: sheltered leeward snowbanks & high alpine couloirs/benches,
  // leaving steep dark slate-granite crags crisply contrasted against sunlit white snow!
  float leeHollow = (1.0 - band(0.25, 0.68, ex)) * band(0.68, 0.90, N.y);
  float localPatch = band(0.64, 0.84, fb(q * vec2(0.05, 0.08) + vec2(3.3, 1.2)) + 0.18 * leeHollow) *
                     band(22.0, 35.0, y) * band(0.62, 0.86, N.y);
  float apron=fb3(vec2(q.x-.33*q.y,q.y)*vec2(.122,.041));
  float alpineSnow=band(45.,86.,y+24.*(apron-.5))*band(.54,.82,N.y+.26*(macro-.5)-.19*N.x+.29*(apron-.5));
  snowAmt = sat(max(localPatch * 0.82, alpineSnow));

  if(px<.10){
    vec2 face=q+p.y*vec2(.43,-.82);
    vec3 wt=pow(abs(N),vec3(3.));
    wt/=dot(wt,vec3(1.));
    float feldspar=dot(wt,vec3(fb3(p.yz*26.),fb3(q*26.),fb3(p.xy*26.)));
    float plates=dot(wt,vec3(fb3(p.yz*6.),fb3(q*6.),fb3(p.xy*6.)));
    float crystals=feldspar;
    float weather=.32*fb3(face*4.4+crystals*.75)+.68*plates;
    float oxide=band(.42,.55,weather+.06*lichen);
    float joint=slab(q);
    vec3 stone=mix(vec3(.108,.101,.094),vec3(.28,.26,.24),oxide)*(.55+crystals);
    stone=mix(stone,vec3(.36,.39,.084),lichen*band(.53,.61,weather)*.78);
    col=mix(col,stone,band(-.12,.3,joint)*.94);
    float drift=.61-joint+.41*fb3(q*vec2(.56,1.23))+.19*N.x+.14*(weather-.5);
    snowAmt=max(snowAmt,band(.48,.56,drift)*band(.53,.85,N.y)*band(23.,29.,y));
    float seam=abs(fb3(face*vec2(1.8,4.5))-.44);
    col=mix(col,stone*(.86+.45*weather),1.-band(.44,.87,N.y));
    col*=(.47+.81*weather+.92*(crystals-.38))*(.63+.37*band(.004,.045,seam));
    snowAmt*=band(.42,.82,N.y);
  }
  float sastrugi = n(vec2(dot(q, WIND_DIR) * 0.35, dot(q, WIND_PERP) * 1.15));
  vec3 snowCol = mix(vec3(0.74, 0.81, 0.90), vec3(0.95, 0.97, 1.0), 0.35 + 0.65 * sastrugi);
  col = mix(col, snowCol, snowAmt);
  return col;
}

// High alpine sky with thin wind-sculpted lenticular / cirrus mountain-wave clouds.
float cloudDeck(vec2 q){
  q+=vec2(.42,.27)*(fb(q*2.1)-.5);
  return .55*fb(q)+.26*fb(q*3.2+8.)+.13*fb3(q*10.)+.06*fb3(q*24.);
}
vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.012, 0.108, 0.246);
  vec3 horizon = vec3(1.45, 1.68, 1.79);
  vec3 sunGlow = vec3(0.68, 0.42, 0.20);

  if (lightMode == 1) {
    zenith  = vec3(0.14);
    horizon = vec3(0.74);
    sunGlow = vec3(0.30);
  } else if (lightMode == 2) {
    zenith  = vec3(0.042, 0.12, 0.30);
    horizon = vec3(0.76, 0.64, 0.54);
    sunGlow = vec3(0.88, 0.45, 0.18);
  } else if (lightMode == 3) {
    zenith  = vec3(0.055, 0.135, 0.33);
    horizon = vec3(0.84, 0.69, 0.52);
    sunGlow = vec3(1.05, 0.54, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y), 0.16));
  c += sunGlow * pow(s, 5.0) * (1.0 - 0.52 * sat(y));

  if(y<.041)return c;
  float wAng = TAU * phase;
  vec2 q=v.xz/(y+.16);
  vec2 uv=vec2(dot(q,WIND_DIR)*1.64,dot(q,WIND_PERP)*2.26)+vec2(7.,3.);
  vec2 a=uv-vec2(.117*phase,0.);
  vec2 b=uv-vec2(.117*fract(phase+.5),0.);
  float w=.5+.5*cos(wAng);
  float cloud=mix(cloudDeck(a),cloudDeck(b),w);
  vec2 offset=vec2(.082,-.045);
  float veil=mix(cloudDeck(a+offset),cloudDeck(b+offset),w);
  float vapor=band(.45,.65,cloud)*band(.03,.22,y);
  float lit=sat(.68+2.5*(cloud-veil)-1.84*(cloud-.49)+.48*s*s);
  vec3 cShadow = lightMode == 1 ? vec3(0.42) : vec3(0.23, 0.32, 0.46);
  vec3 cSun    = lightMode == 1 ? vec3(0.95) : (lightMode == 3 ? vec3(1.36, 1.02, 0.72) : vec3(1.72, 1.53, 1.32));
  c = mix(c, mix(cShadow, cSun, lit), vapor * 0.94);

  vec3 discCol = lightMode == 1 ? vec3(1.6) : vec3(2.4, 1.9, 1.35);
  c += sunGlow * 0.72 * pow(s, 28.0) + discCol * band(0.9994, 0.99992, s);
  return c;
}

// Feathery conifer needle-spray volumetric proxy (ray-stepped inside sheared ellipsoid bound).
void boughSpray(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 leanXZ, vec3 needleBase,
                float seed, float frostAmt, int phenoCode,
                inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                inout float occl, inout int hitPheno) {
  vec3 p = o - center;
  vec3 dir = v;
  p.xz -= leanXZ * p.y;
  dir.xz -= leanXZ * dir.y;

  vec3 invR = 1.0 / max(radii, vec3(0.05));
  vec3 a = dir * invR;
  vec3 b = p * invR;
  float aa = dot(a, a);
  float bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return;

  float halfSpan = sqrt(disc) / aa;
  float mid = -bb / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT  = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = p + at * dir;
  float foliage = 0.0;
  bool found = false;
  float stride = max(0.011, (mid + halfSpan - nearT) / 11.0);

  for (int j = 0; j < 12; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = p + dir * at;
    vec2 fCoord = pos.xz * 1.65 + pos.y * vec2(1.48, -1.72);
    float clump = 0.56 * n(fCoord * 5.3 + seed * 11.7) +
                  0.44 * n((pos.xy + pos.z * 0.45) * 14.8 + seed * 3.1);
    float micro = (1.0 - band(35.0, 105.0, at)) * (n(fCoord * 25.5) - 0.5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * 7.0 + seed * 6.28 + 1.8 * radial.y);
    float droop = radial.y + 0.12 * rH * rH - 0.05;
    float fill = 1.0 - rH * rH - 1.65 * droop * droop - 0.68 * (1.0 - fan) * rH;
    if (fill > 0.30 + (clump - 0.44) * 1.48 + micro * 0.85) {
      found = true;
      foliage = clump + 0.50 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 g = radial * invR;
  g.y -= dot(leanXZ, g.xz);
  vec3 gN = normalize(g + vec3(1e-6));
  vec2 nf = pos.xz + pos.y * vec2(0.47, -0.71);
  norm = normalize(gN + 2.0 * vec3(n(nf * 5.6 + 7.0) - 0.5,
                                   n(pos.xy * 5.7 + 2.0) - 0.45,
                                   n(nf * 5.1 + 17.0) - 0.5));
  float outer = sat(0.56 * length(radial) + 0.44 * (radial.y * 0.5 + 0.5));
  vec3 col = needleBase * (0.48 + 0.98 * sat(foliage) + 0.36 * n(pos.xy * 11.5 + pos.z * 2.3));

  float rime = frostAmt * band(0.32, 0.78, 0.72 * gN.y + 0.28 * norm.y + 0.22 * (foliage - 0.48)) *
               band(0.38, 0.85, outer);
  col = mix(col, vec3(0.84, 0.89, 0.94), rime * 0.72);

  pigment = col;
  occl = sat(0.28 + 0.72 * outer);
  matId = (rime > 0.48) ? 3 : 2;
  hitPheno = phenoCode;
  t = at;
}

// Tapered woody trunk / gnarled branch / wind-abraded silvered deadwood snag cylinder intersection.
void woodSegment(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol,
                 float stripBark, int phenoCode,
                 inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                 inout float occl, inout int hitPheno) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;

  vec3 q = o - foot;
  float oy = dot(q, axis);
  float dy = dot(v, axis);
  vec3 ox = q - oy * axis;
  vec3 dx = v - dy * axis;
  float k = (r1 - r0) / L;
  float r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  // Shift the ray origin close to the axis before solving for millimetre shoots.
  float offset=-dot(ox,dx)/max(dot(dx,dx),1.e-7);
  ox+=offset*dx; oy+=offset*dy; r=r0+k*oy;
  b=dot(ox,dx)-k*dy*r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0.0 || abs(a) < 1e-6) return;

  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at; at+=offset;
  if (at <= 0.015 || at >= t || y < 0.0 || y > L) return;

  vec3 az = normalize(ox + dx * (at-offset) + vec3(1e-6));
  vec3 pos = o + at * v;
  float ang = atan(az.z, az.x+1e-7);
  vec2 rings = vec2(ang*5. + 2.6*fb3(pos.xy*3.+pos.z)+pos.y*1.8, pos.y*5.);
  rings+=.77*fb3(rings*.94)+.45*n(pos.xy*24.+pos.z*7.);
  float furrow = band(0.34, 0.68, 0.62 * n(rings) + 0.38 * n(rings * 2.7));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * 3.4);

  // Windward ice-abraded pale silver-grey strip-bark deadwood on the -WIND_DIR side
  float windwardFace = band(-0.15, 0.65, -dot(az.xz, WIND_DIR));
  float bleached = sat(stripBark * (0.18 + 0.71 * windwardFace + .28*fb3(pos.xy*3.)));
  vec3 silverDeadwood = vec3(0.46, 0.44, 0.40) * (0.48 + 0.68 * furrow +.27*fb3(pos.xy*16.+pos.z));
  vec3 darkBark = barkCol * (0.38 + 0.78 * furrow + 0.18 * n(pos.xy * 4.2 + pos.z));

  pigment = mix(darkBark, silverDeadwood, bleached);
  float scale=fb3(vec2(ang*17.+4.*n(rings),pos.y*24.+pos.x*7.));
  pigment*=.58+.83*scale;
  occl = 0.61 + 0.39 * furrow;
  matId = (bleached > 0.55) ? 4 : 1;
  if(stripBark==0. && barkCol.g>barkCol.r){matId=2; pigment=barkCol*(.7+.6*furrow);}
  hitPheno = (bleached > 0.62) ? 4 : phenoCode;
  t = at;
}

float contactShadow(vec2 q) {
  vec2 id = floor(q / CELL);
  TreeSpec s = evalTreeCell(id);
  if (!s.valid) return 0.0;
  vec2 canopyCenter = s.root + WIND_DIR * (s.width * (0.28 * s.flagFactor + 0.55 * s.prostrate));
  float reach = s.width * (0.78 + 0.32 * s.prostrate);
  float d = length(q - canopyCenter);
  return (1.0 - band(0.15 * reach, reach, d)) * (0.76 + 0.24 * n(q * 1.4));
}

vec3 bole(vec3 a,vec3 b,vec3 c,vec3 d,float f,float stress){
 vec3 p=f<.21?mix(a,b,f/.21):f<.52?mix(b,c,(f-.21)/.31):mix(c,d,(f-.52)/.48);
 p.xz+=stress*sin(PI*f)*vec2(.17*sin(f*14.+3.*(stress-.89))+.066*sin(f*32.+a.z*.7),.15*sin(f*19.+.4));
 return p;
}

void visitTreeCell(vec3 o, vec3 v, vec2 id, float windWave, float galeBoost, float maxDist,
                   inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                   inout float occl, inout int hitPheno) {
  vec2 cellCenter = (id + 0.5) * CELL;
  vec2 relC = cellCenter - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.46;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || startT > maxDist) return;

  TreeSpec s = evalTreeCell(id);
  if (!s.valid) return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.18 + 0.9 || max(lowY, highY) < s.baseH - 1.4) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  float gustPhase = windWave - dot(s.root, WIND_DIR) * 0.13 + s.seed * TAU;
  float gust = .47+.37*sin(gustPhase)+.16*sin(2.*gustPhase-.72);
  float swayAmt = (0.05 + 0.12 * s.flagFactor + 0.06 * galeBoost) * gust;

  int phenoCode = s.prostrate > 0.45 ? 3 : (s.flagFactor > 0.36 ? 2 : 1);

  vec3 barkCol = mix(vec3(0.11, 0.078, 0.058), vec3(0.18, 0.145, 0.115), s.flagFactor);
  // Deep cool spruce-emerald in sheltered basin; warmer hardy olive-pine on windswept saddle
  vec3 needleCol = mix(vec3(0.022, 0.074, 0.059), vec3(0.086, 0.148, 0.064),
                       0.55 * s.flagFactor + 0.45 * s.seed);
  float frostAmt = band(0.45, 0.86, s.expVal) * (0.055 + 0.24 * galeBoost);

  if (s.prostrate > 0.55) {
    // --- PROSTRATE KRUMMHOLZ LAYERING MAT ---
    // Deeply rooted twisted windward root-buttress + varied low bent deadwood + dense slope-hugging cushions!
    float slopeAlongWind = clamp(dot(s.slopeGrad, WIND_DIR), -0.45, 0.45);
    vec3 creepDir = normalize(vec3(WIND_DIR.x, slopeAlongWind + 0.04, WIND_DIR.y));
    // Varied twisted windward deadwood root/elbow (breaks any visual repetition between neighboring mats)
    float twistYaw = (s.seed - 0.5) * 0.85;
    vec2 snagDir = normalize(-WIND_DIR * cos(twistYaw) + WIND_PERP * sin(twistYaw));
    vec3 snagMid = origin + vec3(snagDir.x * 0.35, 0.20 + 0.12 * s.seed, snagDir.y * 0.35);
    vec3 snagTip = snagMid + vec3(WIND_DIR.x * 0.25 + snagDir.x * 0.28, 0.26 + 0.22 * hash(id + 4.1),
                                  WIND_DIR.y * 0.25 + snagDir.y * 0.28);
    woodSegment(o, v, origin - vec3(0.0, 0.32, 0.0), snagMid, 0.13, 0.075,
                barkCol, 0.90, phenoCode, t, norm, pigment, matId, occl, hitPheno);
    woodSegment(o, v, snagMid, snagTip, 0.075, 0.022,
                barkCol, 0.96, phenoCode, t, norm, pigment, matId, occl, hitPheno);

    for (int r = 0; r < 2; r++) {
      float side = (r == 0) ? -1.0 : 1.0;
      vec2 lat = WIND_PERP * side * (0.42 + 0.38 * hash(id + float(r) * 6.3));
      vec3 midP = origin + creepDir * (s.width * 0.54) + vec3(lat.x, 0.10, lat.y);
      vec3 tipP = origin + creepDir * (s.width * 1.18) + vec3(lat.x * 1.35, 0.20 + swayAmt * 0.35, lat.y * 1.35);
      // Sample actual ground elevation at mid/tip so prostrate runners genuinely hug uneven terrain!
      midP.y = height(midP.xz) + 0.16;
      tipP.y = height(tipP.xz) + 0.26 + swayAmt * 0.30;
      // Re-root each length of layered wood in the local snow or mineral surface.
      int pads = (startT < 68.0 || uReference) ? 7 : 4;
      vec3 anchor=origin;
      for (int k = 0; k < 7; k++) {
        if (k >= pads) break;
        float fu=(float(k)+.73+.25*hash(id+side*8.+float(k)))/float(pads);
        vec3 point=fu<.5?mix(origin,midP,fu*2.):mix(midP,tipP,fu*2.-1.);
        point.xz+=WIND_PERP*.16*sin(fu*14.+side);
        point.y=height(point.xz)-.024;
        woodSegment(o,v,anchor,point,.055,.033,barkCol,.56,phenoCode,t,norm,pigment,matId,occl,hitPheno);
        anchor=point;
        float shelter=band(.23,.69,n(s.root+fu*3.2*WIND_DIR+side)+.18*slopeAlongWind);
        vec3 padPos=anchor;
        // Grounded laterals from a fixed runner. Only their distal ends flex.
        vec2 reach= WIND_DIR*(.17+.45*fu+.26*shelter)+WIND_PERP*(sin(float(k)*2.7+s.seed*6.)*.5);
        vec3 padEnd=padPos+vec3(reach.x,.14,reach.y);
        padEnd.y=height(padEnd.xz)+.08+.14*fu+swayAmt*.12;
        woodSegment(o,v,padPos,padEnd,.038,.012,barkCol,.42,phenoCode,t,norm,pigment,matId,occl,hitPheno);
        vec3 delta=padEnd-o;
        if(length(delta-v*dot(delta,v))>1.4)continue;
        for(int b=0;b<10;b++){
          float age=hash(id+float(b)+fu*17.+side);
          float bud=(float(b)+age)*.1;
          vec3 stem=mix(padPos,padEnd,bud);
          vec2 dir=WIND_DIR*(.055+.26*age+swayAmt*.24)+WIND_PERP*(.46*sin(bud*24.+side+fu*7.));
          vec3 shoot=vec3(dir.x,.055+.21*age+.31*shelter*sin(PI*bud),dir.y)*(.64+.54*shelter);
          if(age<.27*(1.-shelter))continue;
          woodSegment(o,v,stem,stem+shoot,.017,.004,barkCol,.24,phenoCode,t,norm,pigment,matId,occl,hitPheno);
          for(int l=1;l<=3;l++){
            float d=float(l)*.31;
            float size=(.076+.055*age+.038*shelter)*(1.35-.82*d);
            boughSpray(o,v,stem+shoot*d,vec3(1.,1.14,.86)*size,dir*(1.24+age),needleCol*mix(vec3(1.48,1.18,.84),vec3(.72,.92,.98),shelter)*(.51+.79*d),age+d,frostAmt,phenoCode,t,norm,pigment,matId,occl,hitPheno);
          }
        }
      }
    }
    return;
  }

  // --- UPRIGHT SHELTERED SPRUCE TO WIND-PRUNED FLAG TREE CONTINUUM ---
  vec2 leanVec = WIND_DIR * (s.lean + swayAmt * 0.235) + WIND_PERP * ((s.seed - 0.5) * 0.08);
  vec3 midTrunk = origin + vec3(leanVec.x * s.height * 0.35, s.height * 0.52, leanVec.y * s.height * 0.35);
  vec3 tipTrunk = origin + vec3(leanVec.x * s.height * (0.92 + 0.22 * s.flagFactor),
                                s.height * (1.0 - 0.08 * s.flagFactor),
                                leanVec.y * s.height * (0.92 + 0.22 * s.flagFactor));

  vec3 knee=origin+vec3(-.215*sin(10.*s.seed),.21*s.height,.12)*s.flagFactor;
  knee.y=origin.y+.21*s.height;
  midTrunk.x-=(.19+.19*sin(s.seed*17.))*s.flagFactor;
  float rBase = mix(0.16 + 0.14 * s.seed, 0.13 + 0.09 * s.seed, s.flagFactor);
  float rMid  = rBase * 0.56;
  float rTip  = 0.022;
  float stripBark = band(0.30, 0.74, s.expVal);

  int pieces=startT<40.?18:5;
  vec3 prev=origin-vec3(0,.24,0);
  float radius=rBase*1.77;
  for(int l=1;l<=18;l++){
    if(l>pieces)break;
    float f=float(l)/float(pieces);
    vec3 nextP=bole(origin,knee,midTrunk,tipTrunk,f,s.flagFactor);
    float rr=mix(rBase,rTip,f)*(1.+.092*sin(f*32.+1.));
    vec3 overlap=normalize(nextP-prev)*min(rr*.56,.087);
    woodSegment(o,v,prev-overlap,nextP+overlap,radius,rr,barkCol,stripBark*(.63+.37*f),phenoCode,t,norm,pigment,matId,occl,hitPheno);
    prev=nextP; radius=rr;
  }

  if (s.flagFactor > 0.38 && (startT < 95.0 || uReference)) {
    for (int st = 0; st < 9; st++) {
      float su = 0.15 + 0.097 * float(st)+0.058*hash(id+float(st)*3.15);
    vec3 jt=bole(origin,knee,midTrunk,tipTrunk,su,s.flagFactor);
      vec2 stubDir = normalize(-WIND_DIR + WIND_PERP * (1.85*sin(float(st)*2.39+s.seed)));
      float stubLen = (0.15 + .94 * hash(id + float(st) * 7.1)) * s.flagFactor;
      vec3 stubEnd = jt + vec3(stubDir.x * stubLen, stubLen*(0.24+0.46*sin(su*21.0)), stubDir.y * stubLen);
      vec3 elbow=mix(jt,stubEnd,.57)+vec3(.04,.09*sin(su*41.),-.04);
      woodSegment(o,v,jt,elbow,.064,.033,barkCol,1.,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      woodSegment(o,v,elbow,stubEnd,.034,.009,barkCol,1.,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      if(stubLen>.44)woodSegment(o,v,elbow,elbow+(stubEnd-elbow)*.56+vec3(.015,.19,.14),.024,.004,barkCol,1.,phenoCode,t,norm,pigment,matId,occl,hitPheno);
    }
  }

  // Tiered boughs: full conical sheltered spruce spire -> ragged tattered leeward flag banners + basal cushion skirt
  int boughCount = (startT < 68.0) ? 18 : (startT < 135.0 ? 13 : 9);
  float windAng = atan(WIND_DIR.y, WIND_DIR.x);
  float farBoost = 1.0 + 0.36 * band(65.0, 145.0, startT) * (1.0 - s.flagFactor * 0.45);

  // Cohesive conical spire crown apex for upright sheltered spruces (eliminates thin bare tips!)
  if (s.flagFactor < 0.55) {
    float spireMix = 1.0 - band(0.18, 0.55, s.flagFactor);
    vec3 apexPos = tipTrunk - vec3(0.0, 0.45 + 0.35 * s.seed, 0.0);
    vec3 apexRad = vec3(.30+.13*s.seed,.125*s.height,.31+.13*s.seed)*spireMix;
    for(int tier=1;tier<=4;tier++){
      float d=float(tier)*.187;
      vec3 core=d<.48?mix(tipTrunk,midTrunk,d/.48):mix(midTrunk,knee,(d-.48)/.31);
      float rad=s.width*(.15+d*.54);
      boughSpray(o,v,core,vec3(rad,.195*s.height,rad),leanVec,needleCol*.76,s.seed+d,frostAmt,phenoCode,t,norm,pigment,matId,occl,hitPheno);
    }
    boughSpray(o, v, apexPos, apexRad, leanVec * 0.25, needleCol * 1.08,
               s.seed + 0.91, frostAmt * 0.7, phenoCode, t, norm, pigment, matId, occl, hitPheno);
  }

  for (int j = 0; j < 18; j++) {
    if (j >= boughCount) break;
    float u = (float(j) + 0.30) / float(boughCount);
    // Low snowpack-protected basal cushion skirt stays fuller around base (u < 0.24)
    float basalShelter = 1.0 - band(0.0, 0.046, u);
    float localFlag = s.flagFactor * (1.0 - 0.76 * basalShelter);

    // On strong flag trees, prune selective mid-upper wind-abraded gaps so banners read as ragged plumes, not domes!
    float gapHash = hash(id + vec2(float(j) * 3.7, 11.3));
    if (localFlag > 0.58 && u > 0.26 && u < 0.86 && gapHash < .29+.15*sin(10.*u+s.seed*12.)) continue;

    float rawAng = float(j) * 2.39996 + s.seed * TAU+.23*(gapHash-.5);
    float relAng = mod(rawAng - windAng + PI, TAU) - PI;
    // Compress azimuths tightly downwind (+WIND_DIR) on exposed flag trees
    float compAng = windAng + relAng * mix(1.0, 0.26, localFlag);
    vec2 dirXZ = vec2(cos(compAng), sin(compAng));
    vec2 perpXZ = vec2(-dirXZ.y, dirXZ.x);

    // Full conical spire on sheltered spruce vs asymmetric elongated ragged banner streamers on flag trees
    float spireTaper = 1.0 - 0.74 * u;
    float bannerPlume = (0.34 + 0.66 * sin(u * PI * 0.88 + 0.28)) * (0.58 + 0.72 * gapHash);
    float bLen = s.width * mix(spireTaper, bannerPlume, localFlag * 0.92) * (0.82 + 0.30 * hash(id + vec2(float(j), 9.1)));
    bLen *= mix(1.08, 1.48, localFlag);

    float by = 0.135 + 0.798 * u + .047*(gapHash-.5);
    vec3 joint=bole(origin,knee,midTrunk,tipTrunk,by,s.flagFactor);
    float tipGust = swayAmt * (0.25 + .62 * u) * (1.0 + 0.6 * sin(windWave * 2.0 + float(j)));
    float droopY = mix(-bLen * (0.24 + 0.14 * s.seed), -bLen * 0.12 + 0.24 * localFlag, localFlag);
    vec3 endP = joint + vec3(dirXZ.x * bLen + WIND_DIR.x * tipGust,
                             droopY + (.31+ .55*sin(rawAng*1.4) + .22*cos(17.*u))*localFlag + tipGust*.74,
                             dirXZ.y * bLen + WIND_DIR.y * tipGust);

    // Deflect about the branch joint, preserving the unloaded chord.
    vec3 unloaded=endP-joint-tipGust*vec3(WIND_DIR.x,.74,WIND_DIR.y);
    endP=joint+normalize(endP-joint)*length(unloaded);
    vec3 bend=mix(joint,endP,.38);
    bend.y-=(.16+.092*sin(rawAng*3.))*localFlag;
    vec3 collar=mix(joint,bend,.46);
    collar.y+=localFlag*(.057+.081*sin(rawAng+u*7.));
    collar.xz+=perpXZ*.094*localFlag;
    if(startT<58.){
      woodSegment(o,v,joint,mix(joint,collar,1.05),.075*(1.-.4*u),.043,barkCol,stripBark*.58,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      woodSegment(o,v,collar,bend,.045,.032,barkCol,stripBark*.6,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      woodSegment(o,v,bend,endP,.034,.009,barkCol,stripBark*.5,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      if(localFlag>.61 && bLen>1.45){
        vec3 relic=collar+vec3(dirXZ.x*.19,.21*sin(rawAng*7.),dirXZ.y*.22);
        woodSegment(o,v,collar,relic,.029,.009,barkCol,.81,phenoCode,t,norm,pigment,matId,occl,hitPheno);
      }
    }

    if(startT<32. && maxDist>50. && s.flagFactor>.45){
      for(int h=0;h<12;h++){
        float a=float(h);
        float r=hash(id+a*2.323+rawAng);
        float f1=.17+.80*(a+.85*r)/12.;
        vec3 base=f1<.38?(f1<.1748?mix(joint,collar,f1/.1748):mix(collar,bend,(f1-.1748)/.2052)):mix(bend,endP,(f1-.38)/.62);
        float span=(.27+.49*r)*(.56+.44*sin(f1*PI))*min(bLen,1.6);
        vec2 side=normalize(dirXZ+perpXZ*(sin(a*2.5+rawAng)*1.95));
        vec3 twig=vec3(side.x,.12+.66*cos(a*1.45+rawAng)+.16*tipGust,side.y)*span;
        vec3 c=base+twig*.67;
        vec3 rel=c-o;
        if(length(rel-dot(rel,v)*v)>span*.91+.35)continue;
        woodSegment(o,v,base,base+twig,.023,.005,barkCol,.25,phenoCode,t,norm,pigment,matId,occl,hitPheno);
        for(int m=0;m<11;m++){
          float bud=float(m);
          float along=.17+.073*bud;
          float theta=2.4*bud+rawAng+a;
          vec3 socket=base+twig*along;
          vec2 across=side*.52+vec2(side.y,-side.x)*sin(theta);
          vec3 axis=vec3(across.x,.45+.63*cos(theta),across.y);
          vec3 leader=socket+axis*(.062+.152*span)*(1.28-.63*along);
          woodSegment(o,v,socket,leader,.016+.008*r,.004,needleCol*(1.+.45*sin(theta)),0.,phenoCode,t,norm,pigment,matId,occl,hitPheno);
        }
        for(int z=0;z<3;z++){
          float f2=.17+.365*float(z);
          vec3 center=base+twig*f2;
          vec3 radius=vec3(1.35,.76+.26*r,.84)*(.079+.145*span)*(1.24-.65*f2);
          boughSpray(o,v,center,radius,side*(.46+.63*r),needleCol*(.85+.54*f2),r+f2+u,frostAmt,phenoCode,t,norm,pigment,matId,occl,hitPheno);
        }
      }
      continue;
    }
    int sprays = (startT < 76.0) ? 3 : 2;
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float fk = 0.37 + 0.29 * float(k);
      vec3 spPos = mix(joint, endP, fk);
      spPos.xz += perpXZ * (0.05 * bLen * sin(float(k) * 3.9 + rawAng));
      vec3 spRad = vec3(0.23 * bLen + 0.12, 0.095 * bLen + 0.10, 0.19 * bLen + 0.12) * farBoost;
      spRad*=mix(1.54,1.,localFlag); spRad.y *= .66+.72*hash(id+rawAng+fk); spRad.y *= mix(1.0, 0.66, localFlag);
      boughSpray(o, v, spPos, spRad, dirXZ * (0.20 + 0.22 * localFlag), needleCol,
                 s.seed + u + float(k) * 0.29, frostAmt * (0.35 + 0.65 * u), phenoCode,
                 t, norm, pigment, matId, occl, hitPheno);
    }
  }
}

bool traceTrees(vec3 o, vec3 v, float limit, float windWave, float galeBoost, float maxDist,
                out float t, out vec3 norm, out vec3 pigment, out int matId,
                out float occl, out int hitPheno) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitPheno = 0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitTreeCell(o, v, id + vec2(float(k), float(j)), windWave, galeBoost, maxDist,
                    t, norm, pigment, matId, occl, hitPheno);
    }
  }

  int maxSteps = uReference ? 68 : 48;
  for (int j = 0; j < 68; j++) {
    if (j >= maxSteps) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxDist)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitTreeCell(o, v, id + vec2(sg.x, float(k)), windWave, galeBoost, maxDist,
                      t, norm, pigment, matId, occl, hitPheno);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitTreeCell(o, v, id + vec2(float(k), sg.y), windWave, galeBoost, maxDist,
                      t, norm, pigment, matId, occl, hitPheno);
      }
    }
  }
  return t < limit;
}

// Windborne spindrift snow wisps streaming off the exposed saddle crest (seamless 3.0s loop).
vec2 evalSpindrift(vec3 eye, vec3 v, float tMax, float windWave, float galeBoost) {
  float tStart = 8.0;
  float tEnd = min(tMax, 145.0);
  if (tEnd <= tStart) return vec2(0.0);

  float acc = 0.0;
  float litAcc = 0.0;
  const int N = 16;
  float dt = (tEnd - tStart) / float(N);
  float s1 = sin(windWave), c1 = cos(windWave);

  for (int i = 0; i < N; i++) {
    float tm = tStart + (float(i) + 0.5) * dt;
    vec3 p = eye + v * tm;
    float h = height(p.xz);
    float agl = p.y - h;
    if (agl < -0.5 || agl > 9.0) continue;

    float saddleBand = band(19.5, 27.0, h) * (1.0 - band(12.0, 36.0, p.x)) * band(-16.0, 8.0, p.z);
    if (saddleBand < 0.01) continue;

    float heightFade = band(0.0, 0.7, agl) * exp(-agl * 0.44);
    vec2 uw = vec2(dot(p.xz, WIND_DIR), dot(p.xz, WIND_PERP));
    float ph=windWave/TAU;
    vec2 stream=vec2(uw.x*.116,uw.y*.46+agl*.7);
    float w=mix(fb3(stream-vec2(1.94*ph,0.)),fb3(stream-vec2(1.94*fract(ph+.5),0.)),.5+.5*c1);
    float wisp=band(.46,.78,w);
    float dens = saddleBand * heightFade * wisp * (0.015 + 0.044 * galeBoost);
    acc += dens * dt;
    litAcc += dens * dt * (0.55 + 0.45 * sat(agl * 0.28));
  }
  float alpha = 1.0 - exp(-acc);
  return vec2(alpha, acc > 1e-5 ? litAcc / acc : 0.6);
}

// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840,
                       0.35458, 0.90834, 0.13383,
                       0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327,
                      -0.53108,  1.10813, -0.07276,
                      -0.07367, -0.00605,  1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

vec3 exposureRamp(float e) {
  vec3 c0 = vec3(0.08, 0.22, 0.60);
  vec3 c1 = vec3(0.10, 0.64, 0.58);
  vec3 c2 = vec3(0.92, 0.68, 0.14);
  vec3 c3 = vec3(0.86, 0.18, 0.24);
  if (e < 0.33) return mix(c0, c1, e / 0.33);
  if (e < 0.67) return mix(c1, c2, (e - 0.33) / 0.34);
  return mix(c2, c3, (e - 0.67) / 0.33);
}

vec3 sampleScene(vec2 pixel) {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float galeBoost = sat(uOpen);

  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;

  vec3 eye = EYE;
  vec3 look = LOOK;
  if (effView == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (effView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }

  bool customCam = length(uEye - uTarget) > 0.001;
  if (customCam) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 f = normalize(look - eye);
  vec3 worldUp = abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
  vec3 right = normalize(cross(worldUp, f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) {
    eye.y = max(eye.y, height(eye.xz) + 1.5);
  }

  vec2 uv = (2.0 * pixel - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(f + ((effView==1 && !customCam)?.321:.465) * (uv.x * right + uv.y * up));

  int effLightMode = uLightMode;
  vec3 sun = SUN_DEF;
  if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sun = vec3(0.88, 0.15, -0.45);
  } else if (effLightMode == 3) {
    sun = vec3(0.28, 0.20, 0.94);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(0.32, 0.84, -0.43);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.42, 1.87, 1.31);
  vec3 skyAmb    = vec3(0.325, 0.46, 0.67);
  vec3 bounceCol = vec3(0.22, 0.20, 0.16);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.48, 1.48, 0.86);
    skyAmb = vec3(0.20, 0.30, 0.50);
    bounceCol = vec3(0.24, 0.18, 0.14);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.55, 1.62, 0.92);
    skyAmb = vec3(0.26, 0.36, 0.54);
    bounceCol = vec3(0.26, 0.21, 0.16);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

  // Primary terrain raymarch with adaptive slope-lipschitz stepping and ceiling early-exit
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 240.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = uReference ? 640 : 400;
  float slopeK = uReference ? SLOPE * 1.45 : SLOPE;
  for (int i = 0; i < 640; i++) {
    if (i >= maxTerrainSteps) break;
    steps = i;
    if (t > FAR) break;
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
    float minS = (uReference ? 0.55 : 1.0) * max(0.009, t * (i < 170 ? 0.0020 : 0.0055));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  float terrainExp = 0.0;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
    solidT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    p.y = ground;
    terrainP = p;

    float footprint = max(0.0002, t / max(uResolution.y, 1.0));
    float e = max(0.007, footprint * 0.96);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    float hDum;
    vec2 gradDum;
    float ex = windExposure(q, hDum, gradDum);
    terrainExp = ex;

    float snowAmt = 0.0;
    vec3 albedo = terrainMaterial(p, normal, footprint, ex, snowAmt);

    float well = (t < 185.0) ? contactShadow(q) : 0.0;
    albedo = mix(albedo, vec3(0.035, 0.042, 0.030), band(0.35, 0.92, well) * 0.62 * (1.0 - snowAmt));

    // Distant subalpine forest cover beyond DDA proxy cutoff (> 190m)
    float distCanopy = band(165.0, 235.0, t) * (1.0 - band(0.32, 0.62, ex)) *
                       (1.0 - band(32.0, 40.0, ground)) * band(0.56, 0.85, normal.y);
    float distMottling = fb3(q * 0.22);
    albedo = mix(albedo, mix(vec3(0.022, 0.062, 0.044), vec3(0.048, 0.088, 0.052), distMottling),
                 distCanopy * 0.85);

    // Crisp multi-scale granite fracture, scree pebbles & fellfield tuft micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.28);
    float fade2 = 1.0 - band(0.04, 0.34, footprint / 0.08);
    vec2 b1 = q * 3.6;
    vec2 b2 = R * (q+p.y*vec2(-.58,.91)) * 18.5;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)),
                        0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)),
                        0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.32 * microN1 + fade2 * (.96-.7*snowAmt) * microN2);
    float pebble = fb3(q * 2.4) * 0.55 + n(q * 11.5) * 0.45;
    albedo *= 0.76 + 0.36 * mix(0.5, pebble, fade1) + 0.16 * (n(b2 * 1.82) - 0.5) * fade2;

    // Terrain self-shadowing (tighter near-surface stepping eliminates grazing shadow stair-stepping)
    float vis = 1.0;
    float reach = 0.09;
    for (int i = 0; i < 56; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.025 + reach * 0.048)));
      if (vis < 0.005 || reach > 320.0) break;
      reach += clamp(g * 0.48, reach * 0.065 + 0.035, reach * 0.22 + 0.42);
    }

    if (vis > 0.04 && t < 180.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, spheno;
      if (traceTrees(p + normal * max(0.08, e * 0.7), sun, 42.0, windWave, galeBoost, 44.0,
                     st, sn, sc, smat, socc, spheno)) {
        vis *= 0.20;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.55 * well) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 sunCol * nd * vis;
    color = albedo * illum;

    if (snowAmt > 0.05) {
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(normal, halfV), 0.0), 38.0) * vis * snowAmt * 0.35;
      color += sunCol * spec;
    }

    // Elevation-attenuated atmospheric depth: cool alpine aerial blue fills the valley trough
    // without washing out high distant granite-and-snow peak silhouettes!
    float altAtten = exp(-max(0.0, ground - 26.0) * 0.0085);
    float haze = (1.0 - exp(-t / (HAZE * .92))) * (0.61 + 0.39 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.33, 0.51, 0.74),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.24);
    color = mix(color, fogCol, haze);
  }

  // Trace deterministic DDA krummholz & sheltered spruce instances in front of terrain hit
  float treeMaxDist = uReference ? 195.0 : 155.0;
  float treeT, treeOccl = 1.0;
  vec3 treeN, treeC;
  int treeMat = 1, treePheno = 0;
  bool treeHit = traceTrees(eye, v, solidT, windWave, galeBoost, treeMaxDist,
                            treeT, treeN, treeC, treeMat, treeOccl, treePheno);

  if (treeHit) {
    solidT = treeT;
    vec3 pos = eye + v * treeT;
    float nd = dot(treeN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.32) / 1.32);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.15;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if (shadow > 0.25 && treeT < 145.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, spheno;
      if (traceTrees(pos + treeN * 0.07 + sun * 0.12, sun, 24.0, windWave, galeBoost, 26.0,
                     st, sn, sc, smat, socc, spheno)) {
        shadow *= 0.38;
      }
    }

    float backScatter = pow(max(dot(v, sun), 0.0), 4.0) * (treeMat == 2 ? 0.55 : 0.08);
    vec3 amb = skyAmb * (0.55 + 0.45 * treeN.y) * treeOccl +
               bounceCol * (0.50 - 0.50 * treeN.y) * 0.72;
    float dTerm = (treeMat == 2) ? wrapDiff : diff;
    color = treeC * (amb + shadow * sunCol * (0.10 + 0.90 * dTerm + backScatter) * treeOccl);

    float altAtten = exp(-max(0.0, pos.y - 26.0) * 0.0085);
    float haze = (1.0 - exp(-treeT / (HAZE * .92))) * (0.61 + 0.39 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.33, 0.51, 0.74),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.24);
    color = mix(color, fogCol, haze);
  }

  if (uDebug == 0) {
    vec2 spin = evalSpindrift(eye, v, solidT, windWave, galeBoost);
    vec3 spinCol = mix(skyAmb * 1.35, sunCol * 0.85, spin.y) * (effLightMode == 1 ? 0.82 : 1.0);
    color = mix(color, spinCol, spin.x * 0.70);
  }

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: continuous topographic wind-exposure field + elevation contours
    // + wind-aligned flow streamlines + distinct phenotype colors on trees/krummholz.
    if (treeHit) {
      vec3 pCol = vec3(0.14, 0.78, 0.84); // 1 = upright sheltered spruce (cyan)
      if (treePheno == 2) pCol = vec3(0.96, 0.66, 0.12); // 2 = wind-pruned flag tree (amber)
      if (treePheno == 3) pCol = vec3(0.92, 0.22, 0.68); // 3 = prostrate layering mat (magenta)
      if (treePheno == 4) pCol = vec3(0.94, 0.95, 0.97); // 4 = wind-stripped silver deadwood snag (white)
      float shade = 0.42 + 0.58 * sat(dot(treeN, sun) * 0.6 + 0.5);
      color = pCol * shade;
    } else if (hit) {
      vec3 ramp = exposureRamp(terrainExp);
      float elevLine = 1.0 - band(0.06, 0.14, abs(fract(terrainP.y * 0.25) - 0.5));
      vec2 uw = vec2(dot(terrainP.xz, WIND_DIR) - (1./.14) * phase, dot(terrainP.xz, WIND_PERP));
      float lane = 1.0 - band(0.05, 0.12, abs(fract(uw.y * 0.18) - 0.5));
      float dash = band(.0,.55,sin(uw.x*.14*TAU));
      float shade = 0.50 + 0.50 * sat(terrainN.y * 0.7 + 0.3);
      color = ramp * shade;
      color = mix(color, vec3(0.06, 0.07, 0.09), elevLine * 0.55);
      color = mix(color, vec3(0.98, 0.98, 0.90), lane * dash * band(0.25, 0.65, terrainExp) * 0.65);
    } else {
      color = vec3(0.10, 0.13, 0.18);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    // DDA cell boundaries, root anchors, terrain traversal step load, and proxy part IDs.
    if (treeHit) {
      vec3 idCol = vec3(0.55, 0.34, 0.18);
      if (treeMat == 2) idCol = vec3(0.18, 0.80, 0.34);
      if (treeMat == 3) idCol = vec3(0.68, 0.88, 0.98);
      if (treeMat == 4) idCol = vec3(0.95, 0.86, 0.32);
      color = idCol * (0.45 + 0.55 * sat(treeN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      TreeSpec cs = evalTreeCell(cid);
      float rootRing = 0.0;
      if (cs.valid) {
        float rd = length(terrainP.xz - cs.root);
        rootRing = 1.0 - band(0.22, 0.42, abs(rd - 0.65));
      }
      float stepLoad = float(steps) / float(maxTerrainSteps);
      vec3 baseN = (terrainN * 0.5 + 0.5) * 0.68 + vec3(stepLoad * 0.55, 0.0, 0.12);
      color = mix(baseN, vec3(0.95, 0.95, 0.95), gridEdge * 0.45 * (1.0 - band(90.0, 210.0, solidT)));
      color = mix(color, vec3(1.0, 0.25, 0.12), rootRing * 0.90);
    } else {
      color = vec3(0.08, 0.10, 0.14);
    }
  }

  if (uDebug == 0) {
    color = aces(color * 1.10);
  }
  color = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (effLightMode == 1 && uDebug == 0) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  return color;
}

// Fixed subpixel samples integrate twigs against sky without temporal jitter.
void main(){
  vec3 total=vec3(0.);
  int count=(uDebug!=0 || uCamMode==1 || uView==1)?1:2;
  for(int i=0;i<2;i++){
    if(i>=count)break;
    vec2 offset=i==0?vec2(-.235,-.255):vec2(.235,.255);
    total+=sampleScene(gl_FragCoord.xy+(count==1?vec2(0.):offset));
  }
  fragColor=vec4(total/float(count),1.);

}
