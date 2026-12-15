#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-52-avalanche-chute-succession
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Avalanche chute geomorphology, depositional runout lobe, disturbance-age ecological succession
// (pioneer shrubs, young saplings, J-curved bent survivors, old-growth trim-line firs), and
// chronosequence diagnostics derived originally for this study.
precision highp float;
precision highp int;

// Subalpine avalanche chute slicing through old-growth mountain fir forest.
// Corridor age since disturbance drives continuous ecological succession from active scour &
// hummocky boulder/log depositional lobe through flexible pioneer slide-alder shrubs, young
// conifer saplings, and J-curved pistol-butt bent survivors to towering bordering old-growth firs.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = mid-succession corridor; > 0.5 = fresher post-avalanche disturbance (-14 yr)
uniform int uView;        // 0 = hero lobe-to-chute view, 1 = close bent survivor & pioneer shrubs, 2 = reverse downhill
uniform int uCamMode;     // 0 = hero framing, 1 = close trim-line macro (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = crisp afternoon side-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default side-sun, 1 = high alpine midday, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = corridor age & succession guild map, 2 = placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & extended proxy LOD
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
// Broad-crested C2 alpine granite massif multifractal (smooths out sawtooth skyline spikes)
float alpineCrag(vec2 p) {
  float acc = 0.0;
  float amp = 0.56;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    float v = 1.0 - sqrt(s * s + 0.030);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(11.3, -7.7);
    amp *= 0.46;
  }
  return acc;
}

const float FAR = 1020.0;
const float SLOPE = 4.5;
const float HAZE = 705.0;
const float CELL = 5.2;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
const vec3 EYE     = vec3(-15.0, 9.0, -34.0);
const vec3 LOOK    = vec3(3.5, 29.0, 92.0);
const vec3 CLOSE   = vec3(-12.8, 2.8, -13.4);
const vec3 CLOOK   = vec3(-2.0, 4.1, -3.7);
const vec3 REVERSE = vec3(19.0, 12.5, 118.0);
const vec3 RLOOK   = vec3(-4.0, 2.0, -28.0);
// Crisp late-afternoon alpine side-light raking from left-west across the chute & trim-line
const vec3 SUN_DEF = vec3(-0.94, 0.49, -0.39);

// Sinuous avalanche chute centerline x(z) and tangent
float chuteCenterX(float z) {
  return 11.5 * sin(z * 0.019) + 0.055 * z - 2.0;
}
float chuteSlopeX(float z) {
  return 11.5 * 0.019 * cos(z * 0.019) + 0.055;
}
// Downslope flow direction in XZ (from upper starting zone +Z down onto depositional lobe -Z)
vec2 downslopeDir(vec2 q) {
  return normalize(vec2(-chuteSlopeX(q.y), -1.0));
}

// Half-width of the active avalanche corridor along Z:
// Broad starting funnel high up (>150m), pinched track mid-slope (17..22m), splayed runout lobe (<25m).
float chuteHalfWidth(float z) {
  float lobeSplay = 12.5 * exp(-sq((z + 10.0) / 28.0));
  float startFunnel = 26.0 * band(140.0, 225.0, z);
  return 22.5 + lobeSplay + startFunnel + 2.2 * sin(z * 0.053);
}

// Depositional runout lobe footprint mask in [0, 1] centered around z in [-38, +32]
float lobeMask(vec2 p) {
  float cx = chuteCenterX(p.y);
  float dx = p.x - cx;
  float hw = chuteHalfWidth(p.y) * (0.94 + 0.16 * (n(p * 0.06) - 0.5));
  float lateral = 1.0 - band(0.45, 1.12, abs(dx) / max(hw, 1.0));
  // Rounded lobate toe edge with fingered debris tongues around z ~ -34..-24
  float toeZ = -34.0 + 0.020 * dx * dx + 6.5 * (n(p * 0.075 + vec2(2.1, -1.3)) - 0.5);
  float along = band(toeZ, toeZ + 14.0, p.y) * (1.0 - band(18.0, 44.0, p.y));
  return sat(lateral * along);
}

// Track scour mask along the steep mountain wall (z in [12, 235])
float trackMask(vec2 p) {
  float cx = chuteCenterX(p.y);
  float dx = abs(p.x - cx);
  float hw = chuteHalfWidth(p.y);
  float lat = 1.0 - band(0.55, 1.18, dx / max(hw, 1.0));
  return sat(lat * band(-12.0, 22.0, p.y) * (1.0 - band(215.0, 255.0, p.y)));
}

// Subalpine mountain wall + incised sinuous avalanche track + convex hummocky depositional lobe
// + dramatic craggy alpine starting couloirs & across-valley mountain range for reverse horizon.
// Fracture faces in a sheared alluvial matrix. Two size fractions.
float rubble(vec2 q){
  vec2 p=vec2(q.x+q.y*.14,q.y*.96);
  vec2 id=floor(p), f=fract(p);
  float top=0.;
  for(int k=0;k<4;k++){
    vec2 i=vec2(k%2,k/2);
    vec2 h=hash2(id+i+4.7), a=f-i-.55*(h-.5);
    float angle=6.28*h.x+1.4*h.y;
    a=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*a;
    a.y*=1.+.73*h.x;
    float d=max(max(abs(a.x+a.y*.28),abs(a.y-.18*a.x)),dot(a,vec2(.72,.87)));
    top=max(top,min(.055+.17*h.x+a.x*(h.y-.44)-a.y*.19,.18+.36*h.y-d));
  }
  return top;
}
float height(vec2 p) {
  // Valley floor trough around z in [-95, +5] with gentle drainage grade
  float valleyFloor = 6.5 + 0.045 * clamp(p.y + 45.0, -45.0, 65.0) + 3.2 * fb(p * 0.022 + vec2(1.4, -2.1));
  float wallRamp = band(-4.0, 235.0, p.y);
  float mountainWall = (128.0 + 24.0 * fb(p * 0.011 + vec2(3.2, 1.1))) * pow(wallRamp, 1.38);

  float cx = chuteCenterX(p.y);
  float sideDist = abs(p.x - cx);
  float shoulders = 32.0 * band(26.0, 92.0, sideDist) * band(-10.0, 125.0, p.y) *
                    (0.65 + 0.45 * ridge(p * 0.018 + vec2(-1.7, 2.8)));

  // Broad connected alpine headwall massif, subordinate buttress ribs & U-shaped glacial starting cirque (z > 135m)
  // (broad summit shoulders & realistic cirque cliffs; zero narrow pinched tips or sawtooth teeth!)
  vec2 mp = p + 22.0 * (vec2(fb3(p * 0.005 + vec2(1.8, -2.3)),
                             fb3(p * 0.005 + vec2(-2.7, 1.9))) - 0.5);
  float highMask = band(135.0, 315.0, mp.y);
  float leftShoulder  = 58.0 * exp(-sq((mp.x + 125.0) / 145.0)) * band(165.0, 355.0, mp.y);
  float rightShoulder = 64.0 * exp(-sq((mp.x - 108.0) / 155.0)) * band(170.0, 370.0, mp.y);
  float colConnect    = 36.0 * band(180.0, 345.0, mp.y);
  // U-shaped glacial starting-zone cirque & subordinate rock-rib couloirs funneling into the avalanche chute
  float headCouloirs = -20.0 * band(132.0, 245.0, p.y) *
                       exp(-sq((p.x - cx - 8.0 * sin(p.y * 0.03)) / 36.0)) *
                       (0.58 + 0.42 * ridge(p * vec2(0.028, 0.013) + vec2(1.2, -0.7)));
  float highPeaks = highMask * (
      64.0 * alpineCrag(mp * vec2(0.0042, 0.0048) + vec2(2.4, -1.1)) +
      28.0 * ridge(mp * vec2(0.011, 0.010) - vec2(1.8, 3.4))) +
      colConnect + (leftShoulder + rightShoulder) * (0.62 + 0.38 * alpineCrag(mp * vec2(0.0075, 0.0070) + vec2(3.3, 1.2))) +
      headCouloirs;

  // Across-valley broad forested mountain ridge & distant alpine massif behind camera (z < -105m)
  float acrossMask = band(95.0, 300.0, -mp.y);
  float acrossWall = acrossMask * (
      84.0 * band(105.0, 350.0, -mp.y) +
      48.0 * alpineCrag(mp * vec2(0.0038, 0.0044) + vec2(-3.1, 2.4)) +
      22.0 * ridge(mp * vec2(0.010, 0.0085) + vec2(2.7, -1.5)) +
      42.0 * exp(-sq((mp.x + 120.0) / 175.0)) * band(185.0, 440.0, -mp.y) +
      46.0 * exp(-sq((mp.x - 125.0) / 185.0)) * band(195.0, 460.0, -mp.y));

  float tm = trackMask(p);
  float scourDepth = -8.6 * tm * band(18.0, 95.0, p.y) * (1.0 - 0.25 * band(165.0, 225.0, p.y));

  // Convex hummocky depositional debris lobe piling up where the track hits the valley floor
  float lm = lobeMask(p);
  float lobeMound = 0.0;
  if (lm > 0.001) {
    vec2 flowQ = vec2(p.x - cx, p.y);
    float hummock = fb(flowQ * vec2(0.11, 0.065) + vec2(4.2, -1.8));
    float levees  = band(0.55, 0.92, abs(flowQ.x) / max(chuteHalfWidth(p.y), 1.0)) * 2.5;
    // Rougher churned cobble/talus relief across the depositional fan
    float clastBump = 0.33 * sq(ridge(p * 0.28 + vec2(1.3, 2.7))) + 0.28 * fb3(p * 0.72);
    lobeMound = lm * (2.4 + 4.8 * sq(hummock) + levees + clastBump);
  }

  float ribs = 1.1 * ridge(p * vec2(0.038, 0.030) + vec2(0.9, -2.4)) + 1.2 * fb3(p * 0.14);

  // Oblique rock fin above the western lip and broken ribs flanking the chute.
  vec2 joint = vec2(mp.x + .32*mp.y,mp.y);
  float crest = max(0., 94.-.85*abs(joint.x-22.)-1.04*abs(joint.y-296.));
  float ribsHigh = band(55.,182.,p.y)*(1.-band(320.,470.,p.y));
  // Counter-dipping spur cut by a narrow subsidiary gully on the east flank.
  float flank=mp.x-.38*(mp.y-180.);
  float east=band(12.,77.,mp.x)*band(62.,160.,mp.y)*(1.-band(225.,325.,mp.y));
  float spur=east*(max(-7.,32.-abs(flank-58.)*.73-.30*abs(mp.y-201.))
     -11.*exp(-sq((flank-102.)/12.))+9.*(ridge(vec2(flank*.061,mp.y*.017))-.59));
  float apron=band(84.,157.,p.y)*(1.-band(219.,270.,p.y))*exp(-sq((p.x-cx)/17.));
  float crags = spur+(1.-.81*apron)*(1.6*band(17.,85.,p.y)*(ridge(p*.37)-.5)+ribsHigh*(crest+19.*(ridge(joint*vec2(.038,.013))-.6)
      +6.*(ridge(mp*.118)-.6)+2.4*(ridge(joint*.328)-.5)));
  float gravel=0.;
  if(p.y<68. && sideDist<42.){
    float pockets=band(.37,.61,fb3(p*.36));
    p+=.129*vec2(n(p*1.33),n(p*.97+3.));
    gravel=(.08+.92*pockets)*(.51*rubble(p*1.62)+.25*rubble(R*p*4.1)+.82*rubble(R*p*.72)*band(.36,.7,n(p*.51)))
        *(1.-band(15.,42.,sideDist))*(1.-band(27.,68.,p.y));
  }
  return gravel + crags + valleyFloor + mountainWall + shoulders + highPeaks + acrossWall + scourDepth + lobeMound + ribs;
}

// Ecological chronosequence: Corridor Age Since Last Stand-Replacing Avalanche (in years, [0..120]).
float corridorAge(vec2 q, float openShift) {
  float cx = chuteCenterX(q.y);
  float hw = chuteHalfWidth(q.y);
  float curveBias = 2.6 * sin(q.y * 0.019 + 0.7);
  float dx = abs(q.x - cx - curveBias);
  float normDist = dx / max(hw, 1.0);

  float toeReturn = 1.0 - band(-44.0, -24.0, q.y);
  float uEff = max(normDist, toeReturn * 1.45);

  float patchN = (fb3(q * vec2(0.068, 0.045) + vec2(3.7, -2.2)) - 0.5) * 0.71;
  float u = max(0.0, uEff + patchN);

  // Tighter active scree core (u < 0.22), lush wide pioneer shrub corridor (u = 0.22..0.74),
  // distinct young sapling belt (u = 0.74..1.05), towering old-growth trim-line (u > 1.05)
  float age = 2.0 + 18.0 * band(0.14, 0.54, u) +
              36.0 * band(0.56, 0.98, u) +
              64.0 * band(0.94, 1.32, u);

  float lm = lobeMask(q);
  float lobeCore = lm * (1.0 - band(0.24, 0.76, normDist));
  age = mix(age, min(age, 2.2 + 4.8 * fb3(q * 0.14)), lobeCore * 0.86);

  age -= 14.0 * openShift * (1.0 - band(0.95, 1.32, normDist));
  return clamp(age, 0.0, 120.0);
}

// Ground materials: variegated dark-grey gneiss talus & earthy cobbles on depositional lobe,
// localized dirty compacted firn pockets, vivid pioneer slide-alder understory, dark mossy duff,
// and steep dark fractured alpine granite crags contrasting against snow couloirs!
vec3 terrainMaterial(vec3 p, vec3 N, float px, float age, out float snowAmt) {
  vec2 q = p.xz;
  float y = p.y;
  float lm = lobeMask(q);
  float macro = fb(q * 0.055 + vec2(1.9, -2.4));
  float fine  = fb(q * 0.44 + vec2(-3.2, 4.1));
  float scree = fb3(q * 1.65 + vec2(5.4, -1.7));
  float rck   = ridge(q * 0.22 + vec2(2.1, 0.8));

  // Fractured dark alpine slate-granite headwall crags with vertical couloir fracture streaks & bedding
  vec3 rockDark  = vec3(0.052, 0.058, 0.072);
  vec3 rockLight = vec3(0.22, 0.22, 0.215);
  vec2 face=vec2(q.x+.43*q.y,y+.27*q.x-.18*q.y);
  vec2 fractured=face+2.2*vec2(fb3(q*.22),fb3(face*.2));
  float strata=fb3(fractured*vec2(.17,.48)+.53*fb3(face*.11));
  fine=mix(fine,fb3(face*.52),band(55.,90.,y));
  float vCrack   = band(0.54, 0.84, ridge(vec2(q.x * 0.16 + 0.04 * q.y, y * 0.035) + vec2(3.1, -1.2)));
  vec3 rock = mix(rockDark, rockLight, sat(-.42 + .77*fine+.31*rck+.81*strata));
  rock *= (.68+.66*fb3(fractured*1.18))*mix(1.0, 0.46, vCrack * band(70.0, 115.0, y));

  // Variegated dark-grey & earthy-ochre churned avalanche scree & angular cobbles on depositional lobe
  float cobble = fb3(q * 2.8 + vec2(-1.4, 3.7));
  vec3 rawScree = mix(vec3(0.095, 0.088, 0.078), vec3(0.28, 0.245, 0.195), 0.22 + 0.48 * scree + 0.30 * cobble);
  rawScree = mix(rawScree, vec3(0.18, 0.135, 0.085), band(0.40, 0.74, macro) * 0.52);
  // Dark mineral scree crevices between hummocks
  rawScree *= mix(1.0, 0.62, band(0.62, 0.88, ridge(q * 0.48 + vec2(2.3, -1.7))));

  // Pioneer herbaceous & slide-alder understory turf: vivid warm chartreuse-olive & russet-ochre
  vec3 pioneerHerb = mix(vec3(0.115, 0.138, 0.039), vec3(0.26, 0.171, 0.047), macro);
  pioneerHerb = mix(pioneerHerb, vec3(0.24, 0.12, 0.048), band(0.52, 0.80, fine) * 0.48);

  vec3 youngFloor = mix(vec3(0.072, 0.130, 0.046), vec3(0.142, 0.178, 0.060), fine);
  vec3 oldDuff    = mix(vec3(0.026, 0.034, 0.022), vec3(0.098, 0.088, 0.041), band(.25,.76,fb3(q*.6)));

  if(y<80.){
    float fines=rubble(R*q*15.+fb3(q*6.)*1.7);
    float pebble=rubble((q+.129*vec2(n(q*1.33),n(q*.97+3.)))*1.62);
    rawScree*=.28+1.55*fines+.61*pebble+.55*n(q*28.)+.49*fb3(q*8.);
    rawScree=mix(rawScree,vec3(.135,.139,.16)*(.52+fines+pebble),band(.14,.33,pebble));
    pioneerHerb*=.64+1.22*fines;
  }
  vec3 groundCol = mix(rawScree, pioneerHerb, band(3.0, 9.5, age));
  groundCol = mix(groundCol, youngFloor, band(18.0, 36.0, age));
  groundCol = mix(groundCol, oldDuff, band(46.0, 68.0, age));

  // Steep headwall rock cliffs vs slope-dependent talus/scree aprons fanning at angle of repose (26-38 deg)
  float screeApron = band(72.0, 96.0, y) * (1.0 - band(118.0, 142.0, y)) *
                     band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 talusCol = mix(vec3(0.16, 0.155, 0.148), vec3(0.30, 0.285, 0.265), 0.35 + 0.65 * scree);
  rock = mix(rock, talusCol, screeApron * 0.78);

  float screePatch=band(.42,.68,fb3(face*.135));
  groundCol*=mix(1.,.61+ .65*screePatch+.17*n(face*1.5),band(22.,60.,y));
  float rockExpose = sat((1.0 - band(0.52, 0.84, N.y)) + band(72.0, 111.0, y+18.*(screePatch-.5)));
  vec3 col = mix(groundCol, rock, rockExpose * 0.94);
  if(y<58. && age<22.){
    vec2 plane=vec2(q.x+.29*q.y, y+.27*q.y-.22*q.x);
    float seam=abs(fb3(plane*vec2(4.1,11.6))-.46);
    float vein=(1.-band(.009,.048,seam))*band(.41,.65,macro)*(1.-band(.025,.085,px));
    col*=1.+.29*vein;
  }

  // Localized dirty compacted avalanche snow/firn patches in shaded lobe pockets,
  // PLUS crisp high-contrast alpine snowfields & starting couloirs cleanly above the dark rocky chute throat
  // (avoids milky snow-blur smudge where the track enters the starting zone!).
  float lobeSnow = lm * band(0.70, 0.87, fb(q * 0.13 + vec2(2.4, -3.1))) *
                   (1.0 - band(3.5, 9.0, age)) * band(0.72, 0.90, N.y);
  float throatClear = 1.0 - 0.49 * trackMask(q) * (1.0 - band(118.0, 142.0, y));
  float couloirSnow = 0.205 * exp(-sq((q.x - chuteCenterX(q.y)+18.*(macro-.5)) / 12.0)) * band(92.0, 141.0, y);
  // Snow persistence follows slope averaged across a drift, not individual talus faces.
  float support=N.y;
  if(y>92.){
    vec2 d=vec2(2.7,0.);
    vec2 fall=vec2(height(q+d)-height(q-d),height(q+d.yx)-height(q-d.yx));
    support=mix(N.y,5.4/sqrt(29.16+dot(fall,fall)),.78);
  }
  float upperSnow = band(92.0, 142.0, y) * band(0.645, 0.775, support + 0.17 * (macro - 0.48) + couloirSnow-.093*N.x-.048+.18*(strata-.5)) * throatClear;
  snowAmt = sat(max(lobeSnow * 0.85, upperSnow));

  vec3 dirtyFirn  = mix(vec3(0.46, 0.47, 0.49), vec3(0.74, 0.76, 0.80), fine);
  vec3 alpineSnow = mix(vec3(0.78, 0.85, 0.94), vec3(0.97, 0.99, 1.0), fine);
  vec3 snowCol = mix(dirtyFirn, alpineSnow, band(64.0, 108.0, y));

  col = mix(col, snowCol, snowAmt);
  return col;
}

vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.055, 0.165, 0.42);
  vec3 horizon = vec3(0.70, 0.79, 0.86);
  vec3 sunGlow = vec3(0.64, 0.42, 0.20);

  if (lightMode == 1) {
    zenith = vec3(0.14);
    horizon = vec3(0.74);
    sunGlow = vec3(0.28);
  } else if (lightMode == 2) {
    zenith = vec3(0.045, 0.125, 0.32);
    horizon = vec3(0.78, 0.64, 0.52);
    sunGlow = vec3(0.90, 0.46, 0.18);
  } else if (lightMode == 3) {
    zenith = vec3(0.055, 0.135, 0.34);
    horizon = vec3(0.84, 0.68, 0.52);
    sunGlow = vec3(1.05, 0.54, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y), 0.48));
  c += sunGlow * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  // Two advected parcels with complementary lifetimes and equal wind speed.
  vec2 qp=v.xz/(y+.11)*vec2(2.1,4.1)+vec2(12.1,7.);
  float deck=fb3(qp*.59+3.);
  qp+=vec2(.36,-.19)*fb(qp*1.8);
  float density=0.,edge=0.;
  for(int i=0;i<2;i++){
    float life=fract(phase+.5*float(i));
    vec2 a=qp-vec2(.38,-.04)*life;
    a+=.54*fb3(a*.8);
    float w=sq(sin(PI*life));
    density+=w*(fb(a)*.69+.21*fb(a*4.7)+.1*fb(a*14.));
    edge+=w*fb(a+vec2(-.17,.04));
  }
  float vapor=band(.472,.661,density+.32*(deck-.47))*band(.04,.3,y);
  vec3 milk=mix(vec3(.33,.43,.56),vec3(1.68,1.48,1.21),sat(.55+3.1*(density-edge)-.53*(deck-.42)));
  c=mix(c*vec3(.72,.94,.99),milk,vapor);
  vec3 discCol = (lightMode == 1) ? vec3(1.6) : vec3(2.4, 1.9, 1.35);
  c += sunGlow * 0.72 * pow(s, 26.0) + discCol * band(0.9994, 0.99992, s);
  return c;
}

// Foliage cluster proxy supporting both conifer needle boughs (guild 3,4,5) and
// broadleaf subalpine slide-alder / willow shrub canopies (guild 2).
void foliageProxy(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 leanXZ, vec3 leafBase,
                  float seed, bool isBroadleaf, int guildCode,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout int hitGuild) {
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
  vec3 pos = o + at * v;
  float leaves = 0.0;
  bool found = false;
  float stride = max(0.009, (mid + halfSpan - nearT) / 10.0);

  for (int j = 0; j < 11; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec3 local = radial*radii;
    vec2 fCoord = local.xz * (isBroadleaf ? 1.85 : 1.50) + local.y * vec2(0.45, -0.68);
    float clump = 0.56 * n(fCoord * 2.2 + seed * 12.3) +
                  0.44 * n((local.xy + local.z * 0.45) * 5.6 + seed * 3.1);
    float micro = (1.0 - band(35.0, 105.0, at)) * (n(fCoord * 12.8) - 0.5);
    if(at<57.) {
      vec2 leaf=vec2(local.x+.34*local.z,local.y-.4*local.z);
      clump=mix(clump,n(leaf*15.+seed*27.),.44);
      micro+=.72*(n(leaf*39.)-.5);
    }
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * (isBroadleaf ? 5.0 : 7.0) + seed * 6.28 + 1.6 * radial.y);
    float droop = isBroadleaf ? (radial.y - 0.08) : (radial.y + 0.28 * rH * rH - 0.06);
    float fill = 1.0 - rH * rH - (isBroadleaf ? 1.25 : 1.65) * droop * droop - 0.38 * (1.0 - fan) * rH;
    if(isBroadleaf){
      vec2 blade=vec2(local.x+.71*local.z,local.y-.23*local.x);
      fill+=.89*(n(blade*11.+seed)-.59)-.34*abs(radial.x+radial.y);
    }else{
      // Needle sprays break into hanging secondaries along the branch axis.
      vec2 along=normalize(leanXZ+vec2(.0001));
      vec2 branch=vec2(dot(radial.xz,along),dot(radial.xz,vec2(-along.y,along.x)));
      vec2 spray=vec2(branch.x-.58*abs(branch.y)+radial.y*.25,branch.y+.22*radial.y);
      float gap=n(spray*vec2(7.5,2.4)+seed*17.);
      float droopLine=radial.y+.38*branch.x+.44*abs(branch.y)-.20;
      fill-=.72*abs(droopLine)+1.45*(gap-.5)+.42*abs(branch.y);
      fill+=.17-.37*band(.35,1.,rH);
    }
    if (fill > (isBroadleaf ? 0.27 : 0.14) + (clump - 0.44) * 1.40 + micro * 1.25) {
      found = true;
      leaves = clump + 0.48 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 g = radial * invR;
  g.y -= dot(leanXZ, g.xz);
  vec3 gN = normalize(g + vec3(1e-6));
  vec3 rest = radial*radii;
  vec2 nf = rest.xz + rest.y * vec2(0.47, -0.71);
  norm = normalize(gN + 1.9 * vec3(n(nf * 5.4 + 7.0) - 0.5,
                                   n(rest.xy * 5.5 + 2.0) - 0.45,
                                   n(nf * 4.9 + 17.0) - 0.5));
  float outer = sat(0.55 * length(radial) + 0.45 * (radial.y * 0.5 + 0.5));
  vec3 col = leafBase * (0.48 + 0.90 * sat(leaves) + 0.22 * n(rest.xy * 11.2 + rest.z * 2.2));
  // Subtle sunlit russet/amber autumn-alpine leaf tips on pioneer alder shrubs
  if (isBroadleaf) {
    float tipWarm = band(0.52, 0.92, outer) * band(0.44, 0.78, leaves);
    col = mix(col, vec3(0.32, 0.24, 0.06), tipWarm * 0.34);
  }
  pigment = col;
  occl = sat(0.28 + 0.72 * outer);
  matId = isBroadleaf ? 3 : 2;
  hitGuild = guildCode;
  t = at;
}

// Tapered trunk / curved J-stem / shattered pale avalanche log cylinder intersection.
void woodCyl(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol,
             float scarAmt, vec2 scarDir, int guildCode, int customMat,
             inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
             inout float occl, inout int hitGuild) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;

  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0.0 || abs(a) < 1e-6) return;

  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= t) return;
  if(y<0.||y>L){
    if(abs(dy)<1e-6)return;
    float endY=dy>0.?0.:L;
    float cap=(endY-oy)/dy;
    float radius=dy>0.?r0:r1;
    float radial=length(ox+dx*cap)/radius;
    if(cap<.015 || cap>=t || radial>1.)return;
    t=cap; norm=-sign(dy)*axis; occl=.86; matId=customMat; hitGuild=guildCode;
    pigment=mix(vec3(.33,.21,.112)*(.9+.1*cos(42.*radial)),barkCol,band(.82,.96,radial));
    return;
  }

  vec3 az = normalize(ox + dx * at + vec3(1e-6));
  vec3 pos = o + v * at;
  vec3 tangent=normalize(cross(axis,abs(axis.y)>.88?vec3(1,0,0):vec3(0,1,0)));
  float ang=atan(dot(az,tangent),dot(az,cross(axis,tangent)));
  vec2 rings=vec2(ang*5.,y*2.2);
  if(customMat==5)rings+=vec2(1.7,1.)*fb3(vec2(ang*6.,y*6.));
  rings.x+=2.7*fb3(rings*vec2(.47,1.13));
  float furrow = band(0.35, 0.67, 0.62 * n(rings) + 0.38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * (customMat==5?.81:1.72));

  // Upslope avalanche impact bark stripping (exposes pale splintered sapwood)
  float upslopeHit = band(-0.1, 0.65, -dot(az.xz, scarDir));
  float stripped = sat(scarAmt * (0.14 + 0.74 * upslopeHit))*band(.24,.61,fb3(rings*vec2(.18,1.7)));
  vec3 sapwood = vec3(0.39, 0.31, 0.224) * (0.74 + 0.38 * furrow);
  vec3 darkBark = barkCol * (0.38 + 0.78 * furrow + 0.18 * n(pos.xy * 4.2 + pos.z));

  if(customMat==5){
    float peel=fb3(vec2(ang*3.5,y*5.3)+vec2(y,3.42));
    stripped*=band(.43,.65,peel);
    sapwood*=.42+1.08*peel;
  }
  pigment = mix(darkBark, sapwood, stripped);
  occl = 0.54 + 0.46 * furrow;
  matId = customMat;
  hitGuild = guildCode;
  t = at;
}

// Angular fractured gneiss boulder proxy: plane-cut polyhedron SDF marched inside bounding ellipsoid
void boulderProxy(vec3 o, vec3 v, vec3 center, vec3 radii, float seed,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout int hitGuild) {
  vec3 invR = 1.0 / max(radii, vec3(0.08));
  vec3 a = v * invR;
  vec3 b = (o - center) * invR;
  float aa = dot(a, a), bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return;

  float halfSpan = sqrt(disc) / aa;
  float mid = -bb / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT  = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  // Rotated cleavage planes create sharp fractured alpine gneiss block facets (never oval eggs!)
  float ang = seed * TAU;
  float ca = cos(ang), sa = sin(ang);
  mat2 rot = mat2(ca, -sa, sa, ca);

  float at = nearT;
  float stride = max(0.020, (mid + halfSpan - nearT) / 11.0);
  bool found = false;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  vec3 fNorm = vec3(0.0, 1.0, 0.0);

  for (int j = 0; j < 12; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec3 q = radial;
    q.xz = rot * q.xz;
    // 6-plane faceted angular block intersection + sharp fracture chip displacement
    float p1 = abs(q.x) * 1.18 + 0.28 * q.y - 0.72;
    float p2 = abs(q.z) * 1.15 - 0.24 * q.y - 0.70;
    float dip=.82*(fract(seed*13.71)-.5);
    float pitch=.68*(fract(seed*9.7)-.5);
    float p3=abs(q.y)*1.15+dip*q.x+pitch*q.z-.70;
    float p4 = (q.x * 0.72 + q.y * 0.68 + q.z * 0.55) - 0.68;
    float p5 = (-q.x * 0.65 + q.y * 0.72 - q.z * 0.58) - 0.66;
    float chip = (fb3(pos.xz * 2.4 + pos.y * 1.6 + seed * 7.0) - 0.5) * 0.24;
    float dBlock = max(max(max(p1, p2), max(p3, p4)), p5) + chip;
    if (dBlock <= 0.0) {
      found = true;
      // Pick dominant cleavage plane normal for crisp rock facets
      vec3 locN = vec3(0.0, 1.0, 0.0);
      if (p1 >= p2 && p1 >= p3 && p1 >= p4 && p1 >= p5) locN = vec3(sign(q.x) * 1.18, 0.28, 0.0);
      else if (p2 >= p3 && p2 >= p4 && p2 >= p5)        locN = vec3(0.0, -0.24, sign(q.z) * 1.15);
      else if (p3 >= p4 && p3 >= p5)                    locN = vec3(dip,sign(q.y)*1.15,pitch);
      else if (p4 >= p5)                                locN = vec3(0.72, 0.68, 0.55);
      else                                              locN = vec3(-0.65, 0.72, -0.58);
      locN.xz = mat2(ca, sa, -sa, ca) * locN.xz;
      fNorm = normalize(locN * invR + vec3(1e-6));
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec2 nf = pos.xz * 3.8 + pos.y * 2.1;
  norm = normalize(fNorm + 0.45 * vec3(n(nf + vec2(0.15, 0.0)) - n(nf - vec2(0.15, 0.0)),
                                       n(pos.xy * 4.2) - 0.5,
                                       n(nf + vec2(0.0, 0.15)) - n(nf - vec2(0.0, 0.15))));
  float grain = fb3(pos.xz * 2.4 + pos.y * 1.4);
  vec3 col = mix(vec3(0.11, 0.115, 0.125), vec3(0.36, 0.345, 0.315), grain);
  col = mix(col, vec3(.32,.295,.26),band(.50,.88,norm.y)*.16);
  pigment = mix(vec3(.79,.85,.94),vec3(1.,.90,.77),fract(seed*5.32))*col*(.33+.45*n(pos.xy*31.+pos.z*12.)+.32*ridge(nf*3.));
  occl = sat(0.48 + 0.52 * (radial.y * 0.5 + 0.5));
  matId = 5;
  hitGuild = 1;
  t = at;
}

// Ecological Guilds determined deterministically from corridorAge(root):
//   1 = Active debris (angular boulders & downslope-aligned shattered logs in depositional lobe, age < 7 yr)
//   2 = Pioneer subalpine shrubs (downslope-swept multi-stemmed slide alder & willow, age 4..24 yr)
//   3 = Young conifer saplings (bright warm-emerald pole-stage spruce/pine regeneration, age 20..52 yr)
//   4 = Bent survivors (J-curved pistol-butt conifers bent downslope along chute margins & lobe islands)
//   5 = Old-growth bordering firs (towering dark cathedral trim-line conifers, age > 50 yr)
struct PatchSpec {
  vec2 root;
  float baseH;
  float age;
  int guild;
  float height;
  float width;
  float seed;
  vec2 flowDir;
  bool valid;
};

PatchSpec evalPatchCell(vec2 id, float openShift) {
  PatchSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(31.7, 17.9));
  float seed = hash(id + vec2(67.3, 41.1));
  vec2 root = (id + 0.09 + 0.82 * rnd) * CELL;
  float stand=fb3(root*.041+vec2(7.,-11.));
  float exposure=band(.44,.74,stand+.17*band(47.,94.,root.y));

  // Keep camera overlooks unobstructed
  float camClear = band(8.5, 14.5, length(root - EYE.xz)) *
                   band(4.8, 8.5, length(root - CLOSE.xz)) *
                   band(7.5, 13.0, length(root - REVERSE.xz));
  if (camClear < 0.15) return s;

  // Deterministic hero ecological showcase placements in foreground/lower-midground:
  // (-1,-1) & (2, 1): dramatic J-curved pistol-butt BENT SURVIVORS standing at the lobe/chute margin!
  // (-2,-3) & (0,-3): foreground depositional boulders & shattered downslope avalanche logs!
  // (0, 0), (-1, 2): lush flexible pioneer slide-alder shrub clusters!
  bool isHeroSurvivor = (id == vec2(-1.0, -1.0) || id == vec2(2.0, 1.0) || id == vec2(-2.0, 3.0));
  bool isHeroDebris   = (id == vec2(-2.0, -3.0) || id == vec2(0.0, -3.0) || id == vec2(-1.0, -4.0));
  bool isHeroShrub    = (id == vec2(0.0, 0.0)   || id == vec2(-1.0, 1.0));

  if (id == vec2(-1.0, -1.0)) { root = (id + vec2(0.45, 0.52)) * CELL; seed = 0.76; }
  if (id == vec2( 2.0,  1.0)) { root = (id + vec2(0.40, 0.48)) * CELL; seed = 0.64; }
  if (id == vec2(-2.0,  3.0)) { root = (id + vec2(0.58, 0.45)) * CELL; seed = 0.82; }
  if (id == vec2(-2.0, -3.0)) { root = (id + vec2(0.52, 0.55)) * CELL; seed = 0.72; }
  if (id == vec2( 0.0, -3.0)) { root = (id + vec2(0.44, 0.46)) * CELL; seed = 0.62; }
  if (id == vec2(-1.0, -4.0)) { root = (id + vec2(0.48, 0.54)) * CELL; seed = 0.85; }
  if (id == vec2( 0.0,  0.0)) { root = (id + vec2(0.50, 0.48)) * CELL; seed = 0.68; }
  if (id == vec2(-1.0,  1.0)) { root = (id + vec2(0.46, 0.56)) * CELL; seed = 0.58; }

  if(root.y>244.)return s;
  float h0 = height(root);
  // Alpine treeline ceiling around y ~ 94m (above this: bare rock & snow starting couloirs)
  if (!isHeroSurvivor && !isHeroDebris && !isHeroShrub && h0 > 112.0) return s;

  float age = corridorAge(root, openShift);
  float lm  = lobeMask(root);
  float rPick = hash(id + vec2(89.3, 27.1));

  int guild = 0;
  float h = 1.0, w = 1.0;

  if (isHeroSurvivor) {
    guild = 4;
    h = 7.2 + 3.2 * seed;
    w = 2.0 + 0.8 * seed;
  } else if (isHeroDebris) {
    guild = 1;
    h = 1.4 + 0.9 * seed;
    w = 1.8 + 1.2 * seed;
  } else if (isHeroShrub) {
    guild = 2;
    h = 1.9 + 1.1 * seed;
    w = 2.3 + 0.9 * seed;
  } else if (age < 5.5) {
    // Active scour core & fresh depositional lobe: dense angular gneiss blocks & shattered downslope logs
    float debProb = (lm > 0.20 ? 0.78 : 0.30) * camClear * (1.0 - band(75.0, 95.0, h0));
    if (rPick >= debProb) return s;
    guild = 1;
    h = 1.3 + 1.1 * seed;
    w = 1.6 + 1.4 * seed;
  } else if (age < 24.0) {
    // Lush pioneer subalpine shrub belt (flexible slide alder & willow) + rare bent survivor
    float seep=fb3(root*vec2(.115,.056)+vec2(32.,27.));
    float prob = (.19+.81*band(.31,.55,seep+.11*lm))*camClear*(1.-band(75.,97.,h0));
    if (rPick >= prob) return s;
    if (age > 15.0 && hash(id + vec2(11.4, 71.2)) > 0.86) {
      guild = 4;
      h = 6.2 + 3.8 * seed;
      w = 2.0 + 0.9 * seed;
    } else {
      guild = 2;
      h = (.66+2.14*seed+.75*lm)*mix(.53,1.17,seep)*(.71+.29*band(5.,17.,age));
      w = 1.47+1.93*seep;
    }
  } else if (age < 52.0) {
    // Young sapling / pole conifer regeneration belt + margin bent survivors
    float prob = 0.82 * camClear * (1.0 - band(82.0, 96.0, h0));
    if (rPick >= prob) return s;
    if (age < 34.0 && hash(id + vec2(11.4, 71.2)) > 0.76) {
      guild = 4; // J-curved margin bent survivor
      h = 6.8 + 4.2 * seed;
      w = 2.0 + 0.9 * seed;
    } else {
      guild = 3; // young regenerating spruce/lodgepole pole tree
      float ageF = band(20.0, 52.0, age);
      h = mix(4.2, 10.8, ageF) * (0.76 + 0.42 * seed);
      w = mix(1.3, 2.35, ageF) * (0.78 + 0.36 * seed);
    }
  } else {
    // Old-growth bordering mountain fir forest (towering cathedral trim-line walls!)
    float shelter=band(.24,.61,fb3(root*.029-8.)+.14*n(root*.126));
    float prob = mix(.98,.28,exposure)*(.31+.69*shelter)*camClear*(1.-band(78.,109.,h0+28.*(stand-.5)));
    if (rPick >= prob) return s;
    guild = 5;
    h = (9.5+14.*seed)*mix(1.06,.59,exposure)*(.73+.35*shelter)*(1.-.27*band(52.,92.,h0));
    w = (1.79+1.9*hash(id-13.)) * (1.-.29*exposure)*(.76+.28*shelter);
  }

  s.root = root;
  s.baseH = h0;
  s.age = age;
  s.guild = guild;
  s.height = h;
  s.width = w;
  s.seed = seed;
  s.flowDir = downslopeDir(root);
  s.valid = true;
  return s;
}

void visitPatchCell(vec3 o, vec3 v, vec2 id, float windWave, float openShift, float maxDist,
                    inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                    inout float occl, inout int hitGuild) {
  vec2 cellC = (id + 0.5) * CELL;
  vec2 relC = cellC - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.37;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || startT > maxDist) return;

  // No eligible roots above 112 m, plus tallest possible leader and crown.
  if(min(o.y+v.y*startT,o.y+v.y*endT)>143.)return;
  PatchSpec s = evalPatchCell(id, openShift);
  if (!s.valid) return;
  if(startT>185. && startT>maxDist-63.*fb3(s.root*.045))return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.15 + 1.0 || max(lowY, highY) < s.baseH - 1.2) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  vec2 fd = s.flowDir;
  vec2 fp = vec2(-fd.y, fd.x);
  float wave=windWave - s.root.x*.42 + s.root.y*.15 + s.seed*.84;
  float sway = .8*sin(wave)+.20*sin(wave*2.+s.seed*3.);

  if (s.guild == 1) {
    // --- DEPOSITIONAL LOBE DEBRIS: Embedded angular gneiss block + downslope-aligned shattered pale log ---
    vec3 bRad = vec3(0.38 + 1.32 * s.seed, 0.34 + .93 * hash(id-2.8), 0.42 + 1.15 * hash(id + 3.1));
    boulderProxy(o, v, origin + vec3(0.0, bRad.y * (.16+.23*hash(id+22.)), 0.0), bRad, s.seed,
                 t, norm, pigment, matId, occl, hitGuild);

    // Downslope-aligned splintered avalanche log lying across the debris mound
    if(startT<64.){
      int fragments=1+int(5.*hash(id-12.));
      for(int k=0;k<5;k++){
        if(k>=fragments)break;
        vec2 h=hash2(id+float(k)*2.71-4.6);
        float size=.13+.39*h.x*h.x;
        vec2 at=s.root+fp*(h.y-.5)*2.84+fd*(.75+float(k)*.38);
        vec2 diff=at-o.xz;
        if(abs(diff.x*v.z-diff.y*v.x)>size*1.4)continue;
        vec3 anchor=vec3(at.x,height(at)+.114*size,at.y);
        boulderProxy(o,v,anchor,vec3(1.21,.47+.84*h.y,.85)*size,h.y,t,norm,pigment,matId,occl,hitGuild);
      }
    }
    if ((hash(id+9.7)>.62||id==vec2(-2,-3)) && startT < 110.0) {
      float yaw = (hash(id + 7.7) - 0.5) * 1.29;
      vec2 logDir = normalize(fd * cos(yaw) + fp * sin(yaw));
      float logLen = 1.48 + 3.25 * s.seed;
      vec2 across=vec2(-logDir.y,logDir.x);
      float offset=(s.seed>.70?-1.:1.)*(max(bRad.x,bRad.z)+.32);
      vec2 pA = s.root - logDir * (logLen * 0.45) + across * offset;
      vec2 pB = s.root + logDir * (logLen * 0.55) + across * offset;
      vec3 logA = vec3(pA.x, height(pA) + 0.026, pA.y);
      vec3 logB = vec3(pB.x, height(pB) + 0.012, pB.y);
      for(int j=0;j<3;j++){
        float off=.13+.25*float(j)+.14*hash(id+float(j));
        vec3 knot=mix(logA,logB,off);
        vec3 stub=knot+vec3(across.x,.54,across.y)*(.19+.49*hash(id+off))*((j==1)?-1.:1.);
        woodCyl(o,v,knot,stub,.063,.023,vec3(.13,.082,.05),.48,-fd,1,5,t,norm,pigment,matId,occl,hitGuild);
      }
      woodCyl(o, v, logA, logB, 0.14 + 0.08 * s.seed, 0.086, vec3(0.18, 0.14, 0.10),
              0.88, -fd, 1, 5, t, norm, pigment, matId, occl, hitGuild);
    }
    return;
  }

  if (s.guild == 2) {
    // --- PIONEER SUBALPINE SHRUBS (Slide-alder / willow thickets, age 5..24 yr) ---
    vec3 alderBark = vec3(0.16, 0.13, 0.11);
    vec3 alderLeaf = mix(vec3(.092,.135,.031), vec3(.32,.121,.029), band(.36,.72,fb3(s.root*.074)+.29*(s.seed-.5)-.13*band(12.,23.,s.age)));
    // Short basal regrowth in damp ground under the alder skirt.
    if(startT<49.){
      for(int j=0;j<18;j++){
        float k=float(j);
        vec2 r=hash2(id+vec2(k,2.37));
        vec2 root=s.root+fp*(r.x-.5)*3.9+fd*(r.y*1.67-.32);
        vec2 offset=root-o.xz;
        if(abs(offset.x*v.z-offset.y*v.x)>.62)continue;
        float wet=band(.24,.71,n(root*1.3));
        float h=.12+.4*wet;
        vec3 center=vec3(root.x,height(root)+.12*h,root.y);
        vec3 tint=mix(vec3(.124,.066,.018),vec3(.144,.164,.043),wet);
        foliageProxy(o,v,center,vec3(.86,1.15,.94)*h,fd*.43+vec2(.11*sway,0.),tint,r.x,true,2,t,norm,pigment,matId,occl,hitGuild);
      }
    }
    float gust = 0.123 * sway;

    for (int st = 0; st < 4; st++) {
      float lat = (float(st) - 1.5)*1.12 + 2.1*(s.seed-.5)+1.2*(hash(id+float(st))-.5);
      vec2 sDir = normalize(fd * 0.85 + fp * (lat * 0.65));
      float reach = s.width * (0.34 + 0.54 * hash(id + float(st) * 4.1));
      float sH = s.height * (0.49 + 0.60 * hash(id + float(st) * 9.3));
      vec3 elbow = origin + vec3(sDir.x * reach * 0.55, sH * 0.36, sDir.y * reach * 0.55);
      vec3 crownP = origin + vec3(sDir.x * reach + fd.x * gust, sH + 0.06 * sway, sDir.y * reach + fd.y * gust);

      if (startT < 172.0) {
        woodCyl(o, v, origin - vec3(0.0, 0.15, 0.0), elbow, 0.055, 0.036, alderBark,
                0.22, -fd, 2, 1, t, norm, pigment, matId, occl, hitGuild);
        woodCyl(o, v, elbow, crownP, 0.036, 0.016, alderBark,
                0.15, -fd, 2, 1, t, norm, pigment, matId, occl, hitGuild);
      }

      int sprays=startT<44.?9:4;
      for(int k=0;k<9;k++){
        if(k>=sprays)break;
        float bud=hash(id+float(k)*.712+float(st)*7.);
        float a=2.4*float(k)+float(st)+s.seed+bud;
        float f=(float(k)+.7)/float(sprays);
        vec3 fork=mix(elbow,crownP,.13+.84*f);
        vec3 shoot=fork+vec3(cos(a)*.78,.21+.54*bud,sin(a)*.78)*(.66+.32*bud);
        shoot.x+=.065*sin(wave*3.+a)*f;
        if(startT<60.) woodCyl(o,v,fork,shoot,.024,.006,alderBark,.0,-fd,2,1,t,norm,pigment,matId,occl,hitGuild);
        vec3 radius=vec3(.36,.26,.38)*(.46+.94*bud)*(.69+.15*s.height)*(sprays==4?1.46:1.);
        foliageProxy(o,v,shoot,radius,sDir*.21,alderLeaf*(.48+.58*f+.31*bud),bud,
          true,2,t,norm,pigment,matId,occl,hitGuild);
      }
    }
    return;
  }

  if (s.guild == 4) {
    // --- BENT SURVIVOR CONIFER: Curved pistol-butt stem and upright leader ---
    // Slight lateral component makes the J-bend read unmistakably in profile from both hero and macro!
    vec3 barkCol = vec3(0.13, 0.092, 0.066);
    vec3 leafCol = mix(vec3(0.047, 0.081, 0.045), vec3(0.084, 0.142, 0.057), s.seed);
    float gust = 0.114 * sway;
    vec2 bendDir = normalize(fd * 0.82 + fp * (s.seed > 0.7 ? 0.57 : -0.57));

    vec3 p1 = origin + vec3(bendDir.x * s.height * 0.20, s.height * 0.12, bendDir.y * s.height * 0.20);
    vec3 p2 = p1 + vec3(bendDir.x * s.height * 0.085, s.height * 0.27, bendDir.y * s.height * 0.085);
    vec3 p3 = p2 + vec3(bendDir.x * (s.height * 0.018 + gust), s.height * 0.61, bendDir.y * (s.height * 0.018 + gust));

    float r0 = 0.13 + 0.065 * s.seed;
    // Snow loading bends the juvenile stem. Later growth recovers vertically.
    vec3 foot=origin-vec3(0.,.32,0.);
    vec3 prev=foot;
    for(int k=1;k<=8;k++){
      float f=float(k)/8.;
      vec3 next=mix(mix(foot,p1,f),mix(p1,p2,f),f);
      vec3 axis=normalize(next-prev);
      woodCyl(o,v,prev-axis*.039,next+axis*.041,r0*(1.07-.63*(f-.125)),r0*(1.07-.63*f),
        barkCol,.74,bendDir,4,4,t,norm,pigment,matId,occl,hitGuild);
      prev=next;
    }
    woodCyl(o, v, p2, p3, r0 * 0.44, 0.022, barkCol,
            0.55, bendDir, 4, 4, t, norm, pigment, matId, occl, hitGuild);

    if (startT < 85.0 || uReference) {
      for (int k = 0; k < 2; k++) {
        float sc=.58+.26*float(k);
        vec3 stFoot=mix(mix(foot,p1,sc),mix(p1,p2,sc),sc);
        vec2 stDir = normalize(-bendDir + fp * (float(k) * 0.7 - 0.35));
        vec3 stTip = stFoot + vec3(stDir.x * 0.78, 0.24, stDir.y * 0.78);
        woodCyl(o, v, stFoot, stTip, 0.048, 0.012, barkCol, 1.0, bendDir, 4, 4,
                t, norm, pigment, matId, occl, hitGuild);
      }
    }

    int boughs = 39;
    float fdAng = atan(bendDir.y, bendDir.x);
    for (int j = 0; j < 39; j++) {
      float u = (float(j) + .84*hash(id+float(j))) / float(boughs);
      float rawAng = float(j) * 2.39996 + s.seed * TAU;
      float relAng = mod(rawAng - fdAng + PI, TAU) - PI;
      float compAng = fdAng + relAng * 0.96;
      vec2 side = vec2(cos(compAng), sin(compAng));
      float vigor=hash(id+float(j)*3.1);
      float bLen=s.width*(1.-.92*u)*(.48+.79*vigor);
      if(u<.211||(u<.22&&dot(side,bendDir)>.1))continue;
      float broken=band(.32,.81,dot(side,-bendDir))*(1.-band(.17,.61,u));
      bLen*=1.-.73*broken;
      vec3 jt = (u < 0.21) ? mix(p1, p2, u / 0.21) : mix(p2, p3, (u - 0.21) / 0.79);
      vec3 ep = jt + vec3(side.x * bLen, bLen * mix(-.52+.32*hash(id+float(j)*.75),.49,u*u), side.y * bLen);

      if (startT < 130.0) {
        woodCyl(o, v, jt, ep, 0.045, 0.014, barkCol, 0.35, bendDir, 4, 4,
                t, norm, pigment, matId, occl, hitGuild);
      }
      if(broken>.68)continue;
      int count=startT<45.?7:3;
      vec2 perp=vec2(-side.y,side.x);
      for(int k=0;k<7;k++){
        if(k>=count)break;
        float r=hash(id+vec2(float(k),float(j)*.73));
        float f=(float(k)+.66)/float(count);
        vec3 fork=mix(jt,ep,f);
        float spread=(k%2==0?1.:-1.)*(1.-f)*bLen*(.17+.22*r);
        vec2 off=perp*spread+.09*side;
        vec3 spray=fork+vec3(off.x,(.046+.16*r-.52*abs(spread))+.025*sin(wave*2.+u*3.+r),off.y);
        if(count==7)woodCyl(o,v,fork,spray,.017,.006,barkCol,.15,bendDir,4,4,t,norm,pigment,matId,occl,hitGuild);
        vec3 radius=vec3(.14*bLen+.07,.075*bLen+.074,.14*bLen+.07)*(.63+.64*r)*(count==3?1.43:1.);
        foliageProxy(o,v,spray,radius,side*.41,leafCol*(.71+.45*f+.24*r),s.seed+u+r,false,4,t,norm,pigment,matId,occl,hitGuild);
      }
    }
    return;
  }

  // --- CONIFER STANDS: Guild 3 (Young sapling/pole regeneration) & Guild 5 (Old-growth bordering fir) ---
  bool isOld = (s.guild == 5);
  float gust = (isOld ? 0.036 : 0.078) * sway;
  vec3 tip = origin + vec3((s.seed - 0.5) * 0.32 + fd.x * (isOld ? 0.15 : 0.35) + gust,
                           s.height,
                           (hash(id + 5.1) - 0.5) * 0.32 + fd.y * (isOld ? 0.15 : 0.35) + gust * 0.5);

  vec3 barkCol = isOld ? vec3(0.095, 0.068, 0.050) : vec3(0.14, 0.105, 0.072);
  // Crisp ecological palette contrast: bright warm-emerald young saplings vs deep dark blue-green old-growth firs!
  vec3 needleCol = isOld
      ? mix(vec3(0.026, 0.046, 0.031), vec3(0.066, 0.096, 0.042), s.seed)
      : mix(vec3(0.042, 0.115, 0.042), vec3(0.085, 0.155, 0.050), s.seed);

  woodCyl(o, v, origin - vec3(0.0, 0.55, 0.0), tip, isOld ? (0.14 + 0.15 * s.seed) : (0.07 + 0.06 * s.seed),
          0.018, barkCol, 0.0, fd, s.guild, 1, t, norm, pigment, matId, occl, hitGuild);

  // Cohesive conical spire crown apex tuft so foreground & bordering firs read lush, never spindly!
  float farScale = 1.0 + 0.63 * band(65.0, 190.0, startT);
  float breakage=band(.47,.71,fb3(s.root*.044)+.19*(s.seed-.5));
  bool snapped = isOld && hash(id+17.)<.26*breakage;
  vec3 apexPos = tip - vec3(0.0, isOld ? (0.65 + 0.35 * s.seed) : (0.35 + 0.20 * s.seed), 0.0);
  vec3 apexRad = vec3(isOld ? 0.28 : 0.18, isOld ? 1.03 : 0.67, isOld ? 0.28 : 0.18) * (0.82 + 0.36 * s.seed) * farScale;
  if(!snapped) foliageProxy(o, v, apexPos, apexRad, vec2(0.0), needleCol * 1.12, s.seed + 0.91,
               false, s.guild, t, norm, pigment, matId, occl, hitGuild);

  // Keep bough/spray LOD closely aligned between normal and uReference so referenceDelta stays tight
  int boughs = (startT < 88.0) ? (isOld ? 46 : 34) : (startT < 165.0 ? 27 : 20);

  for (int j = 0; j < 46; j++) {
    if (j >= boughs) break;
    float u = (float(j) + 0.25) / float(boughs);
    float ang = float(j)*2.39996+s.seed*TAU+.58*hash(id+u*43.);
    if(snapped&&u>.83)continue;
    if(cos(ang)>.14&&hash(id+u*57.)<.55*breakage)continue;
    vec2 side = vec2(cos(ang), sin(ang));
    vec2 perp = vec2(-side.y, side.x);
    float bLen = s.width * (1.0 - 0.90 * u) * (0.63 + 0.59 * hash(id + vec2(float(j), 2.7)));
    float skirt=isOld?.046+.23*hash(id+77.):.04;
    float by=mix(skirt,.986,u)+.043*(hash(id-u*23.)-.5);
    float windward=dot(side,normalize(vec2(-1.,.31)+.48*(hash2(id)-.5)));
    bLen*=1.-.55*breakage*max(windward,0.);
    if(hash(id+u*129.)<.23*breakage&&u<.69)continue;
    vec3 joint = mix(origin, tip, by);
    vec3 endP = joint + vec3(side.x * bLen, -bLen * (isOld ? 0.09+.46*s.seed+.26*(hash(id+u*71.)-.5) : 0.14), side.y * bLen);

    if (startT < 54.0) {
      woodCyl(o, v, joint, endP, 0.036 * (1.0 - 0.55 * u), 0.010, barkCol,
              0.0, fd, s.guild, 1, t, norm, pigment, matId, occl, hitGuild);
    }

    int sprays = (startT < 88.0) ? 3 : 2;
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float fk = 0.26 + 0.35 * float(k);
      vec3 spPos = mix(joint, endP, fk);
      spPos.xz += perp * 0.15 * bLen * sin(float(k) * 4.1 + ang);
      vec3 spRad = vec3(0.36 * bLen + 0.12, 0.17 * bLen + 0.10, 0.34 * bLen + 0.11) * farScale;
      foliageProxy(o, v, spPos, spRad, side * 0.20, needleCol, s.seed + u + float(k) * 0.31,
                   false, s.guild, t, norm, pigment, matId, occl, hitGuild);
    }
  }
}

bool traceVegetation(vec3 o, vec3 v, float limit, float windWave, float openShift, float maxDist,
                     out float t, out vec3 norm, out vec3 pigment, out int matId,
                     out float occl, out int hitGuild) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitGuild = 0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitPatchCell(o, v, id + vec2(float(k), float(j)), windWave, openShift, maxDist,
                     t, norm, pigment, matId, occl, hitGuild);
    }
  }

  int maxSteps = uReference ? 92 : 80;
  for (int j = 0; j < 92; j++) {
    if (j >= maxSteps) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxDist)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitPatchCell(o, v, id + vec2(sg.x, float(k)), windWave, openShift, maxDist,
                       t, norm, pigment, matId, occl, hitGuild);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitPatchCell(o, v, id + vec2(float(k), sg.y), windWave, openShift, maxDist,
                       t, norm, pigment, matId, occl, hitGuild);
      }
    }
  }
  return t < limit;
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

// Chronosequence age ramp for uDebug == 1 (0yr coral -> 12yr yellow-lime -> 35yr teal -> 80+yr indigo)
vec3 ageRamp(float age) {
  vec3 c0 = vec3(0.95, 0.34, 0.26); // 0..5 yr fresh scour & depositional lobe
  vec3 c1 = vec3(0.86, 0.90, 0.16); // 5..20 yr pioneer subalpine shrubs
  vec3 c2 = vec3(0.14, 0.78, 0.62); // 20..52 yr young sapling regeneration
  vec3 c3 = vec3(0.14, 0.22, 0.62); // 52..120 yr old-growth bordering forest
  if (age < 12.0) return mix(c0, c1, sat((age - 2.0) / 10.0));
  if (age < 38.0) return mix(c1, c2, sat((age - 12.0) / 26.0));
  return mix(c2, c3, sat((age - 38.0) / 36.0));
}

vec3 landscape(vec2 samplePosition) {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float openShift = sat(uOpen);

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

  vec2 uv = (2.0 * samplePosition - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(f + (effView==1?.51:.735) * (uv.x * right + uv.y * up));

  int effLightMode = uLightMode;
  vec3 sun = SUN_DEF;
  if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sun = vec3(-0.90, 0.16, -0.40);
  } else if (effLightMode == 3) {
    sun = vec3(0.24, 0.24, 0.94);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(-0.30, 0.85, -0.43);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.53, 1.96, 1.46);
  vec3 skyAmb    = vec3(0.34, 0.46, 0.638);
  vec3 bounceCol = vec3(0.22, 0.20, 0.15);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.50, 1.48, 0.84);
    skyAmb = vec3(0.20, 0.30, 0.50);
    bounceCol = vec3(0.24, 0.18, 0.13);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.58, 1.64, 0.92);
    skyAmb = vec3(0.26, 0.36, 0.54);
    bounceCol = vec3(0.26, 0.21, 0.16);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

  // Primary terrain raymarch with adaptive slope-lipschitz stepping
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 490.0;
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
    float minS = (uReference ? 0.55 : 1.0) * max(0.020, t * (i < 170 ? 0.0020 : 0.0056));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);
  float terrainAge = 100.0;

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
    float e = max(0.007, footprint * mix(.72,1.48,band(89.,255.,t)));
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    float age = corridorAge(q, openShift);
    terrainAge = age;
    float snowAmt = 0.0;
    vec3 albedo = terrainMaterial(p, normal, footprint, age, snowAmt);

    // Distant subalpine forest cover beyond DDA cutoff (> 200m): preserves sharp chute trim-line up-mountain!
    float farForest = band(150.0, 242.0, t) * (1.0 - band(84.0, 98.0, ground)) * band(0.52, 0.82, normal.y);
    vec3 farOldCol = mix(vec3(0.009, 0.021, 0.017), vec3(0.045, 0.071, 0.032), fb3(q * 0.20));
    vec3 farShrubCol = mix(vec3(0.11, 0.175, 0.044), vec3(0.18, 0.21, 0.056), fb3(q * 0.24));
    vec3 farCanopyCol = mix(farShrubCol, farOldCol, band(22.0, 54.0, age));
    albedo = mix(albedo, farCanopyCol, farForest * band(6.0, 16.0, age) * 0.88);

    // Crisp multi-scale cobble/scree/moss micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.28);
    float fade2 = 1.0 - band(0.03, 0.28, footprint / 0.08);
    vec2 b1 = q * 3.6;
    vec2 b2 = R * q * 13.5;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)), 0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)), 0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.50 * microN1 + fade2 * 0.36 * microN2);
    albedo *= 0.82 + 0.30 * mix(0.5, fb3(q * 2.5), fade1) + 0.14 * (n(q * 20.0) - 0.5) * fade2;

    // Tighter near-surface terrain shadow raymarch eliminates chunky grazing shadows on foreground lobe
    float vis = 1.0;
    float reach = 0.09;
    for (int i = 0; i < 56; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.025 + reach * 0.048)));
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.48, reach * 0.065 + 0.035, reach * 0.22 + 0.44);
    }

    if (vis > 0.04 && t < 185.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, sguild;
      if (traceVegetation(p + normal * max(0.08, e * 0.7), sun, 44.0, windWave, openShift, 46.0,
                          st, sn, sc, smat, socc, sguild)) {
        vis *= 0.20;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    // Short-range sky occlusion around stones and lee hollows.
    float basin=0.;
    if(t<145.){
      for(int i=0;i<6;i++){
        float angle=float(i)*2.4,reach=.14+.14*float(i*i);
        basin+=sat((height(q+reach*vec2(cos(angle),sin(angle)))-ground)/reach);
      }
    }
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 sunCol * nd * vis;
    color = albedo * illum * exp(-.27*basin);

    if (snowAmt > 0.05) {
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(normal, halfV), 0.0), 34.0) * vis * snowAmt * 0.30;
      color += sunCol * spec;
    }

    // Elevation-attenuated atmospheric depth: keeps bordering dark fir walls & upper alpine granite crags crisp!
    float altAtten = exp(-max(0.0, ground - 28.0) * 0.0085);
    float haze = (1.0 - exp(-t / (HAZE * 1.15))) * (0.65 + 0.20 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.29, 0.465, 0.71),
                      vec3(.54,.69,.91), 0.48);
    color = mix(color, fogCol, haze*(.67+.33*band(50.,180.,solidT)));
  }

  // Trace deterministic DDA ecological succession guilds & depositional debris in front of terrain hit
  float vegMaxDist = (uReference ? 325.0 : 278.0);
  float vegT, vegOccl = 1.0;
  vec3 vegN, vegC;
  int vegMat = 1, vegGuild = 0;
  bool vegHit = traceVegetation(eye, v, solidT, windWave, openShift, vegMaxDist,
                                vegT, vegN, vegC, vegMat, vegOccl, vegGuild);

  if (vegHit) {
    solidT = vegT;
    vec3 pos = eye + v * vegT;
    float nd = dot(vegN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.34) / 1.34);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.15;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if(vegMat==5)vegOccl*=.46+.54*band(.0,.34,pos.y-height(pos.xz));
    if (shadow > 0.25 && vegT < 145.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, sguild;
      if (traceVegetation(pos + vegN * 0.07 + sun * 0.12, sun, 24.0, windWave, openShift, 26.0,
                          st, sn, sc, smat, socc, sguild)) {
        shadow *= 0.19;
      }
    }

    float backScatter = pow(max(dot(v, sun), 0.0), 4.0) * ((vegMat == 2 || vegMat == 3) ? 0.58 : 0.06);
    vec3 amb = skyAmb * (0.55 + 0.45 * vegN.y) * vegOccl +
               bounceCol * (0.50 - 0.50 * vegN.y) * 0.72;
    // Sky visibility falls inside the crown and beneath the oldest skirts.
    if(vegMat==2)amb*=.78+.29*vegOccl;
    float dTerm = (vegMat == 2 || vegMat == 3) ? wrapDiff : diff;
    color = vegC * (amb + shadow * sunCol * (0.045 + 0.955 * dTerm + backScatter) * vegOccl);

    float altAtten = exp(-max(0.0, pos.y - 28.0) * 0.0085);
    float haze = (1.0 - exp(-vegT / (HAZE * 1.15))) * (0.65 + 0.20 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.29, 0.465, 0.71),
                      vec3(.54,.69,.91), 0.48);
    color = mix(color, fogCol, haze*(.67+.33*band(50.,180.,solidT)));
  }

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: Corridor Age Chronosequence & Ecological Succession Guild Map.
    if (vegHit) {
      // 1=debris (white-orange), 2=pioneer shrub (yellow-lime), 3=young sapling (cyan-green),
      // 4=bent J-curved survivor (luminous magenta), 5=old-growth bordering fir (royal blue-indigo)
      vec3 gCol = vec3(0.96, 0.64, 0.32);
      if (vegGuild == 2) gCol = vec3(0.84, 0.94, 0.18);
      if (vegGuild == 3) gCol = vec3(0.16, 0.84, 0.68);
      if (vegGuild == 4) gCol = vec3(0.96, 0.16, 0.74);
      if (vegGuild == 5) gCol = vec3(0.24, 0.40, 0.92);
      float shade = 0.42 + 0.58 * sat(dot(vegN, sun) * 0.6 + 0.5);
      color = gCol * shade;
    } else if (hit) {
      vec3 ramp = ageRamp(terrainAge);
      // Animated downslope avalanche flow chevrons along corridor center
      float cx = chuteCenterX(terrainP.z);
      float dx = abs(terrainP.x - cx);
      float inChute = 1.0 - band(0.75, 1.08, dx / max(chuteHalfWidth(terrainP.z), 1.0));
      inChute*=band(-40.,-28.,terrainP.z)*(1.-band(204.,258.,terrainP.z));
      float chev = 1.0 - band(0.08, 0.18, abs(fract((terrainP.z + dx * 0.45) * 0.08 + phase) - 0.5));
      // Depositional lobe outline contour
      float lm = lobeMask(terrainP.xz);
      float lobeEdge = band(0.22, 0.36, lm) * (1.0 - band(0.36, 0.54, lm));
      float shade = 0.50 + 0.50 * sat(terrainN.y * 0.7 + 0.3);
      color = ramp * shade;
      color = mix(color, vec3(0.98, 0.98, 0.96), chev * inChute * 0.58);
      color = mix(color, vec3(1.0, 0.92, 0.18), lobeEdge * 0.92);
    } else {
      color = vec3(0.09, 0.12, 0.17);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    // DDA cell boundaries, root anchor rings, landform units (lobe/track/wall), and proxy part IDs.
    if (vegHit) {
      // 1=bark, 2=conifer needle proxy, 3=broadleaf shrub proxy, 4=J-curved survivor wood, 5=boulder/log debris
      vec3 idCol = vec3(0.58, 0.36, 0.18);
      if (vegMat == 2) idCol = vec3(0.16, 0.76, 0.34);
      if (vegMat == 3) idCol = vec3(0.72, 0.92, 0.20);
      if (vegMat == 4) idCol = vec3(0.96, 0.24, 0.72);
      if (vegMat == 5) idCol = vec3(0.95, 0.58, 0.14);
      color = idCol * (0.45 + 0.55 * sat(vegN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      PatchSpec ps = evalPatchCell(cid, openShift);
      float rootRing = 0.0;
      if (ps.valid) {
        float rd = length(terrainP.xz - ps.root);
        rootRing = 1.0 - band(0.22, 0.42, abs(rd - 0.65));
      }
      float lm = lobeMask(terrainP.xz);
      float tm = trackMask(terrainP.xz);
      vec3 landCol = vec3(0.36, 0.44, 0.54); // undisturbed mountain wall
      landCol = mix(landCol, vec3(0.24, 0.64, 0.58), tm * 0.85); // scoured avalanche track
      landCol = mix(landCol, vec3(0.86, 0.48, 0.20), lm * 0.90); // depositional runout lobe
      float stepLoad = float(steps) / float(maxTerrainSteps);
      color = landCol * (0.50 + 0.50 * sat(terrainN.y)) + vec3(stepLoad * 0.38, 0.0, 0.0);
      color = mix(color, vec3(0.95), gridEdge * 0.42 * (1.0 - band(95.0, 215.0, solidT)));
      color = mix(color, vec3(1.0, 0.22, 0.12), rootRing * 0.90);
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

void main(){
  vec2 pixel=gl_FragCoord.xy;
  vec2 tap=vec2(.24,.17);
  vec3 col=vec3(0.);
  // Use the central ray for compact inspection thumbnails.
  int samples=(uResolution.y<390.&&!uReference)?1:2;
  if(samples==1)tap=vec2(0.);
  for(int i=0;i<2;i++){
    if(i==samples)break;
    col+=landscape(pixel+tap)/float(samples);
    tap=-tap;
  }
  fragColor=vec4(col,1.);
}
