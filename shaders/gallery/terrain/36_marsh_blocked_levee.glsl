#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-36-marsh-blocked-levee
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Salt-marsh blocked levee tile fixture: continuous raised dry earthen levee (West <-> East)
// blocking cross-channel drainage between South outlet and North inlet dead-end basins.
// Uses the shared C2 analytic cross-section contract on [-16, +16]^2 m; levee crest (+1.48 m)
// stays strictly dry above both test tide (+0.18 m) and spring high tide (+0.60 m).
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform int uCamMode, uLightMode;
uniform float uTide, uTime;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

// ---- Shared analytic salt-marsh tile contract (31, 32, 33) ----
const float TILE_HALF     = 16.0;  // canonical tile domain [-16, +16]^2 m
const float EDGE_BLEND    = 4.5;   // C2 interior breakup fade margin (m)
const float CH_FLOOR_W    = 0.70;  // channel flat thalweg half-width (m)
const float CH_HALF_W     = 4.60;  // channel bank crest half-width (m)
const float LV_CROWN_W    = 0.90;  // dry levee flat crest half-width (m)
const float LV_HALF_W     = 4.40;  // levee embankment toe half-width (m)
const float H_BED         = -0.86; // channel thalweg elevation (m)
const float H_BANK        = 0.86;  // salt-marsh plain elevation (m)
const float H_LEVEE_CREST = 1.48;  // raised dry earthen levee crest elevation (m)
const float W_TEST        = 0.18;  // reference test-tide water elevation (m)
const float W_AMP         = 0.42;  // tide swing for uTide in [-1, 1]

const float UNIT = 23.0, FAR = 900.0, SLOPE = 3.0, HAZE = 142.0, WAVE = 0.76, WDEPTH = 0.48;
const vec3 WATERC  = vec3(0.036, 0.088, 0.084);
const vec3 EYE     = vec3(-10.8, 6.7, -13.2);
const vec3 LOOK    = vec3(-.62, .61, .24);
const vec3 CLOSE   = vec3(-6.7, 2.62, -9.7);
const vec3 CLOOK   = vec3(-1.1, 0.49, -5.4);
const vec3 REVERSE = vec3(18.0, 9.0, 25.0);
const vec3 RLOOK   = vec3(-1.0, 0.65, -7.5);
const vec3 SUN     = vec3(0.54, 0.39, 0.93);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float band(float a, float b, float x) { return smoothstep(a, b, x); }
float smoother(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// David Hoskins, Hash without Sine (MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
float fb(vec2 p) {
  return 0.54 * n(p) + 0.27 * n(R * p * 2.03 + 17.0) + 0.13 * n(p * 4.19 - 8.0) +
         0.06 * n(R * p * 8.37);
}
float fb2(vec2 p) {
  return 0.67 * n(p) + 0.33 * n(R * p * 2.07 + 13.0);
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

float tilePerimeterDist(vec2 p) {
  vec2 d = abs(p) - vec2(TILE_HALF);
  float outD = length(max(d, 0.0));
  float inD  = min(max(d.x, d.y), 0.0);
  return abs(outD + inD);
}
float breakupWindow(vec2 p) {
  return smoother(0.0, EDGE_BLEND, tilePerimeterDist(p));
}
float tileInteriorWindow(vec2 p) {
  vec2 d = max(vec2(TILE_HALF) - abs(p), 0.0);
  return smoother(0.0, EDGE_BLEND, d.x) * smoother(0.0, EDGE_BLEND, d.y);
}

// Exact C2 analytic cross-sections
float channelProfile(float d) {
  return mix(H_BED, H_BANK, smoother(CH_FLOOR_W, CH_HALF_W, d));
}
float leveeWeightAt(float d) {
  return 1.0 - smoother(LV_CROWN_W, LV_HALF_W, d);
}

float sdSegment(vec2 p, vec2 a, vec2 b) {
  vec2 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return length(pa - ba * h);
}

float water(vec2 p) {
  return W_TEST + W_AMP * clamp(uTide, -1.0, 1.0);
}

// Distance to the levee centerline (runs W <-> E along z = 0, exact perpendicular at x = +/-16)
float leveeDist(vec2 p) {
  float winIn = tileInteriorWindow(p);
  float driftIn = 0.55 * sin(p.x * 0.24) * winIn;
  float farX = smoother(TILE_HALF, TILE_HALF + 10.0, abs(p.x));
  float driftOut = 2.6 * sin(0.046 * (p.x - sign(p.x) * TILE_HALF)) * farX;
  return abs(p.y - driftIn - driftOut);
}

// Distance to the two blocked dead-end channels approaching from S(0,-16) and N(0,+16)
float blockedChannelsDist(vec2 p) {
  float winIn = tileInteriorWindow(p);
  vec2 q = p;
  if (winIn > 0.0001) {
    vec2 warp = vec2(fb(p * 0.095 + vec2(5.1, 1.7)) - 0.5,
                     fb(p * 0.095 + vec2(9.2, 6.4)) - 0.5) * 1.45;
    q += winIn * (warp*1.65+vec2(.38*sin(.73*p.y),0.));
  }

  float d = 1e6;
  if (abs(p.x) < CH_HALF_W + 4.0 && abs(p.y) < TILE_HALF + 6.0) {
    float dS = sdSegment(q, vec2(0.0, -TILE_HALF), vec2(0.0, -7.6));
    float dN = sdSegment(q, vec2(0.0,  7.6), vec2(0.0,  TILE_HALF));
    dS=min(dS,sdSegment(q,vec2(0.,-9.),vec2(-3.75,-8.75))+1.88);
    dN=min(dN,sdSegment(q,vec2(0.,9.),vec2(3.8,7.3))+1.28);
    // Relict runnels across the inside bend, dying out before the toe.
    dS=min(dS,sdSegment(q,vec2(.65,-7.2),vec2(3.24,-5.8))+1.34+.58*band(1.,3.,q.x));
    dS=min(dS,sdSegment(q,vec2(-1.,-7.4),vec2(-2.57,-5.2))+1.97);
    dN=min(dN,sdSegment(q,vec2(-1.,10.),vec2(-4.7,10.8))+1.83);
    d = min(dS, dN) + winIn*(fb2(p*1.32)-.5)*.64;
  }

  if (p.y < -TILE_HALF) {
    float sOut = smoother(TILE_HALF, TILE_HALF + 8.0, -p.y);
    float sAxis = (3.4 * sin(0.062 * (p.y + TILE_HALF)) +
                   (sOut > 0.0001 ? 1.4 * (fb(p * 0.042) - 0.5) : 0.0)) * sOut;
    d = min(d, abs(p.x - sAxis));
  }
  if (p.y > TILE_HALF) {
    float nOut = smoother(TILE_HALF, TILE_HALF + 8.0, p.y);
    float nAxis = (-3.2 * sin(0.058 * (p.y - TILE_HALF)) +
                   (nOut > 0.0001 ? 1.4 * (fb(p * 0.042 + 7.0) - 0.5) : 0.0)) * nOut;
    d = min(d, abs(p.x - nAxis - nOut*(9.*sin(.115*(p.y-24.))+5.*sin(.213*p.y))) - nOut*1.6);
  }

  return d;
}

float burrows(vec2 p){
  vec2 uv=R*p*5.4;
  vec2 cell=floor(uv);
  vec2 center=.25+.5*vec2(hash(cell),hash(cell+52.));
  float radius=.048+.092*hash(cell+3.);
  float hole=length((fract(uv)-center)*vec2(.91,1.2))/radius;
  float density=band(.48,.72,fb(p*1.9)+.36*(hash(cell+18.)-.5));
  return density*(.003*band(.63,1.,hole)*(1.-band(1.,1.42,hole))-.012*(1.-band(.12,.94,hole)));
}

float height(vec2 p) {
  float dCh = blockedChannelsDist(p);
  float dLv = leveeDist(p);
  float hCh = channelProfile(dCh);
  float lw  = leveeWeightAt(dLv);
  // A low depositional bench on the west bank.
  float bench=tileInteriorWindow(p)*band(.1,2.9,-p.x)*band(3.7,7.,-p.y)
             * (1.-band(3.5,5.6,dCh))*band(1.1,2.5,dCh);
  hCh=mix(hCh,.358+.1*(dCh-2.8)+.125*(fb2(p*1.25)-.5),bench*.96);
  float base = mix(hCh, H_LEVEE_CREST, lw);

  float bWin = breakupWindow(p);
  if (bWin <= 0.0001) return base;

  float delta = 0.0;
  float bankBand = smoother(CH_FLOOR_W + 0.45, CH_HALF_W * 0.68, dCh) *
                   (1.0 - smoother(CH_HALF_W * 0.88, CH_HALF_W + 1.8, dCh)) * (1.0 - lw);
  if (bankBand > 0.0001) {
    float nSlump = fb2(p * 0.45 + vec2(2.8, 8.1));
    float fissure=ridge2(p*5.8+2.*n(p*2.));
    // Bedding in sheltered silt, broken by shallow scour and burrows.
    if(bench>.0001){
      vec2 flow=R*p*vec2(.95,1.91);
      float pool=band(.42,.78,fb2(flow+.47*fb2(p*1.81)));
      delta+=bench*bankBand*(burrows(p)-.063*pool);
    }
    float terrace=(fb2(p*9.)-.5)*.052-.029*band(.76,.99,fissure)+.086*(n(p*2.4)-.5);
    delta += ((nSlump - 0.5) * 0.10 + terrace*(1.-.81*bench)) * bankBand;
  }

  float plainMask = smoother(CH_HALF_W * 0.80, CH_HALF_W + 1.5, dCh) * (1.0 - smoother(0.05, 0.45, lw));
  if (plainMask > 0.0001) {
    delta += (0.08 * (fb2(p * 0.22) - 0.48) + 0.05 * (fb2(p * 0.86) - 0.5)) * plainMask;
  }

  if (lw > 0.0001) {
    float crownMask = smoother(0.75, 1.0, lw);
    float slopeMask = lw * (1.0 - crownMask);
    if (crownMask > 0.0001) {
      // Compacted dual wheel-track depression + aggregate camber (bounded >= -0.034 m -> crest >= +1.446 m)
      float dr = (dLv - 0.46+.065*(fb(p*1.9)-.5)) / 0.17;
      float rut = -0.024 * exp(-(dr * dr));
      float crownMicro = clamp((fb2(p * 1.65) - 0.46) * 0.045, -0.010, 0.040);
      delta += (rut + crownMicro) * crownMask;
    }
    if (slopeMask > 0.0001) {
      // Fast 2-octave rain-wash rills + weathered riprap toe cobbles
      float rillW = (ridge2(vec2(p.x * 1.85, p.y * 0.45)) - 0.56) * 0.065;
      float toeBand = (1.0 - smoother(0.18, 0.62, lw));
      float riprap = (ridge2(p * 2.25 + vec2(3.0, 1.0)) - 0.48) * 0.085 * (0.45 + 0.55 * toeBand);
      delta += (rillW * (1.0 - 0.5 * toeBand) + riprap) * slopeMask;
    }
  }

  float bedSafe = (1.0 - smoother(0.0, CH_FLOOR_W + 0.8, dCh)) * (1.0 - lw);
  if (bedSafe > 0.0001) {
    delta += (fb2(p * 0.65) - 0.5) * 0.055 * bedSafe;
  }

  // Shallow panne network outside the connector collar.
  float apron=smoother(16.,23.,max(abs(p.x),abs(p.y)))*(1.-lw);
  float slough=fb(p*vec2(.032,.089)+fb2(p*.18)*.49);
  delta+=apron*(.29*(fb2(p*.38)-.48)-1.08*band(.565,.74,slough));
  return base + bWin * delta;
}

// World-space micro-detail height for crisp close-up normals (seamless across tile boundaries)
float microSurfaceHeight(vec2 q, float ground, float level, float dLv, float lw) {
  float crownM = smoother(0.68, 0.96, lw);
  float slopeM = lw * (1.0 - crownM);
  float mudM = (1.0 - band(0.42, 0.72, ground)) * (1.0 - lw);
  float gravel = (n(q * 18.0) * 0.55 + n(R * q * 34.0 + 4.0) * 0.45 - 0.5) * 0.65;
  float rills = (ridge2(vec2(q.x * 3.8 + 0.4 * fb2(q * 1.4), q.y * 0.85)) - 0.5) * 0.90;
  float cobbles = (ridge2(q * 4.8 + vec2(2.0, 5.0)) - 0.5) * 0.78 * (1.0 - smoother(0.2, 0.7, lw));
  float mudRip = (sin(q.x * 5.0 + q.y * 4.2 + 3.0 * fb2(q * 0.65)) * 0.35 +
                  (ridge2(q * vec2(3.6, 3.1) + vec2(4.0, 2.0)) - 0.5) * 0.65);
  return crownM * gravel + slopeM * (rills * 0.58 + cobbles * 0.68) + mudM * mudRip;
}

vec3 material(vec3 p, vec3 N, float px, out float outWet, out float outSeep) {
  float f = fb(p.xz * 1.9);
  float fFine = fb(p.xz * 8.2 + vec2(4.1, 2.7));
  float wrack = fb(p.xz * 0.14 + vec2(1.0, 4.0));
  float dLv = leveeDist(p.xz);
  float lw  = leveeWeightAt(dLv);
  float dCh = blockedChannelsDist(p.xz);
  float level = water(p.xz);
  float aboveW = p.y - level;

  // Marsh sward & capillary-wet intertidal mud
  float tussock = fb(p.xz * 2.5 + vec2(1.2, 5.1));
  float grass = band(0.61, 0.87, p.y + 0.18 * (tussock - 0.5));
  vec3 cordgrass = mix(vec3(0.072, 0.122, 0.032), vec3(0.38, 0.285, 0.080), sat(wrack * 0.85 + 0.34 * (tussock - 0.45)));
  vec3 glasswort = mix(vec3(0.24, 0.092, 0.044), vec3(0.32, 0.132, 0.056), fFine);
  vec3 sward = mix(cordgrass, glasswort, band(0.52, 0.78, fb(p.xz * 0.11 + 4.0)) * 0.48);

  float capWave = 0.08 * (fb(p.xz * 2.4 + vec2(5.0, 1.0)) - 0.5);
  float capWet = 1.0 - band(0.0, 0.34, aboveW + capWave);
  float dampZone = 1.0 - band(0.14, 0.62, aboveW + capWave * 1.4);
  vec3 wetSilt = mix(vec3(0.042, 0.036, 0.026), vec3(0.138, 0.108, 0.078), f * 0.7 + 0.3 * fFine);
  vec3 dryMud  = mix(vec3(0.145, 0.118, 0.082), vec3(0.240, 0.194, 0.130), f * 0.65 + 0.35 * fFine);
  vec3 mud = mix(dryMud, wetSilt, sat(capWet * 0.82 + dampZone * 0.32));
  float flake=ridge2(p.xz*19.+p.y*7.);
  vec2 gritUV=vec2(p.x+.37*p.z,p.z-.37*p.x+p.y*.65);
  float grit=n(gritUV*86.)-.5;
  float pore=band(.61,.89,n(R*gritUV*42.+flake));
  mud*=.62+.66*flake+(.74*grit-.49*pore)*(1.-band(.005,.023,px));
  // Burrow mouths and upcast lips in cohesive intertidal silt.
  if(aboveW>0. && p.y<.72 && px<.027){
    float relief=burrows(p.xz);
    float occ=band(.02,.16,aboveW)*(1.-band(.49,.72,p.y))*(1.-band(.009,.027,px));
    mud*=1.+occ*relief*62.;
  }
  vec3 marshCol = mix(mud, sward, grass);

  // Subtle wrack line at creek shoulders
  float wrackBand = band(0.44, 0.58, p.y) * (1.0 - band(0.62, 0.75, p.y)) * (1.0 - lw);
  marshCol = mix(marshCol, vec3(0.36, 0.29, 0.17), wrackBand * band(0.48, 0.76, fb(p.xz * 1.7)) * 0.52);

  // Raised dry earthen levee:
  // 1) Compacted warm ochre-earth crown with pale oyster-shell-hash grit clustered along verges & wheel-tracks
  float shellFleck = band(0.70, 0.90, n(p.xz * 24.0) * 0.6 + n(R * p.xz * 42.0 + 3.0) * 0.4);
  float dr = (dLv - 0.46+.065*(f-.5)) / (0.16+.16*fFine);
  float trackWear = exp(-(dr * dr));
  vec3 clayBase = mix(vec3(0.30, 0.23, 0.140), vec3(0.45, 0.365, 0.235), f * 0.6 + 0.4 * fFine);
  float shellBand = 0.35 + 0.65 * (1.0 - trackWear * 0.65);
  vec3 crownDirt = mix(clayBase, vec3(0.62, 0.56, 0.44), shellFleck * shellBand * 0.52);
  crownDirt = mix(crownDirt, vec3(0.15, 0.119, 0.079), trackWear * 0.78);
  // Distinct tufted dry fescue / marram grass median & crown-verge cushions
  float tu = dLv / 0.32;
  float centerTuft = exp(-(tu * tu)) * band(0.28, 0.68, fb(p.xz * 1.65));
  float dv = (dLv - 0.96) / 0.28;
  float vergeTuft = exp(-(dv * dv)) * band(0.26, 0.66, fb(p.xz * 2.1 + 5.0));
  vec3 dryTurf = mix(vec3(0.15, 0.19, 0.062), vec3(0.37, 0.30, 0.105), tussock);
  crownDirt = mix(crownDirt, dryTurf, sat(centerTuft * 1.32 + vergeTuft * 0.72));

  // 2) Embankment slope: tufted marsh grass encroaching up lower shoulder, rain-rilled clay, riprap toe
  float rillDark = band(0.44, 0.78, ridge2(vec2(p.x * 2.1 + 0.35 * fb2(p.xz * 0.8), p.z * 0.45)));
  vec3 claySlope = mix(vec3(0.26, 0.20, 0.128), vec3(0.15, 0.115, 0.072), rillDark * 0.58);
  float stoneTex = ridge2(p.xz * 2.7 + vec2(7.0, 2.0));
  vec3 riprapCol = mix(vec3(0.14, 0.135, 0.12), vec3(0.33, 0.30, 0.24), stoneTex * 0.7 + 0.3 * fFine);
  float lowerGrass = (1.0 - band(0.22, 0.64, lw)) * band(0.25, 0.70, fb(p.xz * 1.85 + vec2(3.0, 8.0)));
  float upperGrass = band(0.38, 0.76, fb(p.xz * 2.2 + vec2(6.0, 1.0))) * band(0.50, 0.84, lw);
  float toeRock = band(0.08, 0.42, lw) * (1.0 - band(0.46, 0.78, lw)) * (0.35 + 0.65 * (1.0 - N.y) * 2.8);
  vec3 leveeSlope = mix(claySlope, dryTurf, sat(lowerGrass * 0.85 + upperGrass * 0.62));
  leveeSlope = mix(leveeSlope, riprapCol, sat(toeRock * (1.0 - lowerGrass * 0.5)));

  float crownMix = band(0.70, 0.95, lw) * band(1.20, 1.38, p.y);
  vec3 leveeCol = mix(leveeSlope, crownDirt, crownMix);

  // 3) Capillary wet seepage & dark mineral/algal stain band where dead-end creeks lap the levee toe
  float nearHeadwall = 1.0 - smoother(4.0, 8.6, dCh);
  float seepHeight = 1.0 - band(0.05, 0.80, aboveW + 0.14 * (f - 0.5));
  outSeep = nearHeadwall * seepHeight * band(0.02, 0.46, lw) * (1.0 - band(0.55, 0.82, lw));
  leveeCol = mix(leveeCol, vec3(0.065, 0.058, 0.042), outSeep * 0.74);

  outWet = sat((capWet * 0.85 + dampZone * 0.25) * (1.0 - grass * 0.92) * (1.0 - lw) + outSeep * 0.88);
  return mix(marshCol, leveeCol, band(0.06, 0.38, lw));
}

float blades(vec2 q, float px) {
  float clump = fb(q * 2.4);
  float fineFade = 1.0 - band(0.006, 0.085, px);
  vec2 b1 = vec2(q.x + 0.38 * q.y, q.y - 0.18 * q.x) * vec2(34.0, 12.0);
  vec2 b2 = (R * q) * vec2(22.0, 28.0);
  float tuft = (n(b1 + 2.4 * clump) - 0.5) * 0.55 + (n(b2 + 1.8 * clump) - 0.5) * 0.45;
  return tuft * (0.45 + 0.9 * clump) * fineFade;
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = (uLight == 1) ? vec3(0.12, 0.30, 0.58) : vec3(0.038, 0.185, 0.39);
  vec3 warmH  = (uLight == 2) ? vec3(1.14, 0.72, 0.42) : vec3(1.04, 0.82, 0.56);
  vec3 coolH  = (uLight == 1) ? vec3(0.76, 0.84, 0.90) : vec3(0.68, 0.76, 0.82);
  vec3 horizon = mix(coolH, warmH, pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.28));
  c += vec3(0.58, 0.36, 0.16) * pow(s, 6.0) * (1.0 - 0.55 * sat(y));
  vec2 q = v.xz / (y + 0.055);
  q=R*q*vec2(.76,1.33)+vec2(21.,8.);
  q+=.31*fb2(q*1.6);
  float wind=fract(uTime/3.);
  vec2 drift=vec2(.24,.056);
  vec2 qa=q-wind*drift, qb=qa+drift;
  float cloud=mix(.71*fb(qa*.74)+.22*fb(qa*3.1)+.07*n(qa*11.),
                  .71*fb(qb*.74)+.22*fb(qb*3.1)+.07*n(qb*11.),band(0.,1.,wind));
  float vapor = band(0.48, 0.64, cloud) * band(0.005, 0.095, y);
  vec3 cDark = mix(vec3(0.42, 0.48, 0.58), vec3(0.74, 0.64, 0.56), pow(s, 2.5));
  vec3 cLit = (uLight == 1) ? vec3(1.22, 1.22, 1.18) : vec3(1.32, 1.10, 0.84);
  c = mix(c, mix(cDark, cLit, band(0.42, 0.64, cloud) * (.98 + 0.02 * (s * s))), vapor * 0.90);
  c += vec3(0.70, 0.48, 0.22) * pow(s, 24.0) + vec3(3.2, 2.5, 1.7) * band(0.99965, 0.99995, s);
  return c;
}

// Stephen Hill, ACES fitted transform (Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

float arrowMask(vec2 p, vec2 center, vec2 dir) {
  vec2 perp = vec2(-dir.y, dir.x);
  vec2 rel = p - center;
  float along = dot(rel, dir);
  float across = abs(dot(rel, perp));
  float shaft = step(-1.8, along) * step(along, 0.4) * step(across, 0.35);
  float head  = step(0.2, along) * step(along, 2.0) * step(across, (2.0 - along) * 0.72);
  return max(shaft, head);
}

vec3 debugTopology(vec2 q, float ground, float level) {
  float clearance = ground - level;
  vec3 c;
  if (clearance < -0.35)       c = vec3(0.05, 0.20, 0.46);
  else if (clearance < 0.0)    c = vec3(0.08, 0.56, 0.66);
  else if (clearance < 0.45)   c = vec3(0.68, 0.52, 0.28);
  else if (ground < 1.10)      c = vec3(0.28, 0.48, 0.24);
  else                         c = vec3(0.95, 0.66, 0.16);

  float contour = abs(fract(ground * 4.0 + 0.5) - 0.5);
  c *= 0.88 + 0.12 * smoothstep(0.04, 0.12, contour);
  if (ground > 1.35) {
    float bar = smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(q.x * 2.5));
    c = mix(c, vec3(1.0, 0.88, 0.40), 0.25 * bar);
  }

  float pDist = tilePerimeterDist(q);
  float inTile = step(max(abs(q.x), abs(q.y)), TILE_HALF);
  float collarZone = (1.0 - smoothstep(EDGE_BLEND - 0.25, EDGE_BLEND, pDist)) * inTile;
  float hatch = 0.5 + 0.5 * sin((q.x + q.y) * 3.2);
  c = mix(c, vec3(0.85, 0.90, 0.95), collarZone * (0.14 + 0.08 * hatch));

  float rail = 1.0 - smoothstep(0.14, 0.28, pDist);
  c = mix(c, vec3(0.98, 0.98, 0.96), rail);

  float aS = arrowMask(q, vec2(0.0, -TILE_HALF), vec2(0.0, -1.0));
  float aN = arrowMask(q, vec2(0.0,  TILE_HALF), vec2(0.0, -1.0));
  float bW = step(abs(q.x + TILE_HALF), 1.0) * step(abs(q.y), 1.6);
  float bE = step(abs(q.x - TILE_HALF), 1.0) * step(abs(q.y), 1.6);
  vec2 cr = abs(q);
  float xBar = step(max(cr.x, cr.y), 1.7) * step(abs(cr.x - cr.y), 0.34);

  c = mix(c, vec3(0.15, 0.95, 0.50), aS);
  c = mix(c, vec3(0.15, 0.85, 1.00), aN);
  c = mix(c, vec3(1.00, 0.78, 0.20), max(bW, bE));
  c = mix(c, vec3(0.95, 0.20, 0.18), xBar);

  c *= mix(0.68, 1.0, inTile);
  return c;
}

// Intersect successive vertical sections of the stand from ground toward camera.
// Each transverse root carries a fan of independently curved tapering leaves.
vec3 stand(vec3 base,vec3 p,vec3 v,float t,vec3 sun,float px){
  if(t>66. || v.y>-.006)return base;
  bool swapAxis=abs(v.x)>abs(v.z);
  vec2 d=swapAxis?v.zx:v.xz, x=swapAxis?p.zx:p.xz;
  float pitch=.075;
  float sy=sign(d.y);
  float row=floor(x.y/pitch)+(.5-.5*sy);
  float phase=6.2831853*fract(uTime/3.);
  float fade=(1.-band(29.,66.,t))*band(.006,.049,-v.y);
  for(int i=0;i<52;i++,row-=sy){
    float z=pitch*(row+.98*hash(vec2(row,2.)));
    float back=(x.y-z)/d.y;
    float y=p.y-v.y*back;
    if(back>t || y>2.14)break;
    if(back<0. || y<.45)continue;
    float at=x.x-back*d.x;
    float shift=hash(vec2(row,61.));
    float spacing=.077+.037*hash(vec2(row,94.));
    float cell=floor(at/spacing+shift);
    vec2 root=vec2(at,z);
    vec2 q=swapAxis?root.yx:root;
    if(y>1.62 && leveeDist(q)>4.4)continue;
    float h=height(q);
    float dy=y-h;
    if(h<.46 || dy<0. || dy>.73)continue;
    float patchiness=fb2(R*q*1.17);
    float colony=fb2(q*vec2(.48,.89)+7.4);
    float shelter=band(.19,.69,colony);
    float edge=leveeDist(q);
    float verge=band(.81,1.64,edge+.68*(patchiness-.5)+.29*(colony-.5));
    float median=(1.-band(.02,.41,edge))*.26*band(.35,.68,patchiness);
    float growth=band(.48,.85,h)*(verge+median);
    float stalk=min(.56,(.1+.46*patchiness)*growth*(.66+.61*shelter));
    if(dy>1.71*stalk)continue;
    float season=fb2(q*.187+3.8);
    vec3 grass=mix(vec3(.042,.108,.079),vec3(.433,.301,.137),band(.22,.81,.72*season+.38*colony));
    grass=mix(grass,vec3(.335,.071,.024),band(.62,.84,fb2(q*.42+41.))*(1.-band(.9,1.27,h)));
    float light=band(-.18,.27,dy-.24*fb2((q+sun.xz*.35)*1.17));
    grass*=vec3(.62,.71,.84)+vec3(.85,.65,.36)*light;
    float gust=.49*sin(phase-dot(q,vec2(1.6,.72)))+.18*sin(2.*phase-q.y*2.5);
    for(int j=-1;j<=1;j++){
      vec2 id=vec2(cell+float(j),row);
      float a=hash(id);
      float center=spacing*(id.x+.08+.84*a-shift);
      float lodged=band(.45,.73,n(q*2.2+R*q*.45))*(1.-shelter*.7);
      float vigor=hash(id+7.);
      float u=dy/max(.001,stalk*(.49+.74*vigor)*(1.-.48*lodged));
      // Sparse flowering culms extend above the folded leaves.
      float flower=band(.34,.61,colony+.26*(patchiness-.5))*(1.-lodged);
      if(vigor>.90-.36*flower && u<1.38 && season>.39){
        float stem=at-center-(.046*gust+.061*a-.015)*u*u;
        float tip=u*(.99+.23*hash(id+41.));
        float bloom=band(.97,1.21,tip)*(1.-band(1.21,1.35,tip));
        float radius=.0017+.0065*bloom;
        float opacity=sat(.5+(radius-abs(stem))/(1.76*px))*min(1.,radius/px)
                     *fade*(.24+.76*flower)*(1.-band(1.28,1.36,tip))*band(.0,.16,dy)*band(.39,.58,season);
        base=mix(base,mix(grass*.73,vec3(.76,.48,.24)*(.6+.7*a),bloom),opacity);
      }
      if(u>1.)continue;
      for(int k=0;k<5;k++){
        float b=hash(id+float(k)*13.+21.);
        float bend=(b-.5)*.126+(gust+.28)*.068+lodged*.073-.046*season;
        float s=at-center-bend*u*u-(b-.5)*.053*u;
        float w=(.003+.006*hash(id+b))*(1.-.87*u);
        float aa=1.03*px;
        float cover=sat(.5+(w-abs(s))/(2.*aa))*min(1.,w/aa+.09)*band(0.,.056,dy);
        vec3 col=grass*(.29+u*.92)*(.55+.8*a)*(.66+.67*b);
        base=mix(base,col,fade*cover*(1.-band(.88,1.,u)));
      }
    }
  }
  return base;
}

void main() {
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode == 1) {
    eye = CLOSE;
    look = CLOOK;
  }
  if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    float floorY = max(height(eye.xz), water(eye.xz));
    eye.y = max(eye.y, floorY + 0.75);
  }
  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + 0.56 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLightMode==2 ? vec3(-.9,.15,-.22) :
                          uLightMode==3 ? vec3(.44,.31,.9) : uLight == 1 ? vec3(0.32, 0.90, -0.30)
                                   : uLight == 2 ? vec3(0.84, 0.16, 0.48) : SUN);

  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  float ceiling = 1.74;
  float above = eye.y - ceiling;
  if (above > 0.0)
    t = v.y < -1e-4 ? above / (-v.y) : FAR + 1.0;

  int maxSteps = uReference ? 1400 : 800;
  float slopeBound = uReference ? SLOPE * 1.65 : SLOPE;
  for (int i = 0; i < 1400; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.02 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    gap = p.y - max(height(p.xz), water(p.xz));
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt = (uReference ? 0.5 : 1.0) * max(0.003, t * 0.00085);
    float safeSt = gap / (0.16 + max(0.0, -v.y) + slopeBound * length(v.xz));
    // Empty-air bound outside the raised fill. The apron tops out below 1.12 m.
    float outside=max(abs(p.z)-7.1,0.);
    if(p.y>1.12) safeSt=max(safeSt,min(outside,(p.y-1.12)/max(.001,-v.y)));
    minSt=max(minSt,band(22.,90.,t)*t*(uReference?.0016:.0036));
    t += max(minSt, min(safeSt, FAR * 0.014));
  }

  vec3 sunCol = uLight == 1 ? vec3(1.62, 1.58, 1.48)
                            : uLight == 2 ? vec3(2.55, 1.48, 0.76) : vec3(2.35, 1.62, 0.96);
  vec3 skyAmb = uLight == 1 ? vec3(0.30, 0.38, 0.50) : vec3(0.34, 0.45, 0.61);
  vec3 color = sky(v, sun);
  // Across the estuary, receding wooded headlands
  if(uDebug==0){
    float a=v.x-.32*v.z+.31;
    for(int k=0;k<3;k++){
      float j=float(k);
      // Low coastal saddle, an isolated wooded bluff, then open estuary.
      float headland=band(-.46,.38,v.z);
      float hill=(a-.91)/.31;
      float spur=(a-.624)/.103;
      float peak=.004+.015*fb2(vec2(a*4.4,21.+j*15.))-.011*j;
      if(k==0)peak+=headland*(.041*exp(-hill*hill)+.018*exp(-spur*spur));
      if(k==1)peak+=headland*(.034*band(.51,.71,a)*(1.-band(.73,.88,a))+.018*band(.99,1.26,a));
      if(k==2)peak+=headland*(.025*band(.44,.61,a)*(1.-band(.63,.76,a)));
      float copse=fb2(vec2(a*38.,j*33.));
      peak+=(.002+.012*copse)*fb2(vec2(a*135.,j))+.002*n(vec2(a*404.,j));
      vec3 woods=mix(vec3(.385,.49,.6),vec3(.094,.168,.181),j*.41);
      woods*=.88+.23*fb2(vec2(a*65.,v.y*121.)+j);
      woods=mix(vec3(.534,.547,.54),woods,band(-.006,.025,v.y));
      color=mix(color,woods,1.-band(peak-.0018,peak+.0018,v.y));
    }
  }

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * 0.5;
      vec3 p = eye + m * v;
      if (p.y > max(height(p.xz), water(p.xz))) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q), level = water(q), depth = max(0.0, level - ground);
    float footprint = max(0.0001, t / uResolution.y);
    float e = max(0.014, footprint * 0.72);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    if (uDebug == 1) {
      float ndg = max(dot(normal, sun), 0.0);
      float hemi = 0.25 + 0.75 * normal.y;
      float slopeInk = 1.0 - 0.38 * (1.0 - normal.y);
      float contour = 1.0 - 0.18 * (1.0 - smoothstep(0.03, 0.09, abs(fract(ground * 3.0 + 0.5) - 0.5)));
      float gVal = (0.14 * hemi + 0.72 * ndg) * slopeInk * contour;
      if (depth > 0.0) {
        float wShade = mix(0.24, 0.09, 1.0 - exp(-depth / 0.55));
        float rim = 1.0 - smoothstep(0.0, 0.09, depth);
        gVal = mix(wShade, gVal, rim * 0.65) + 0.09 * rim;
      }
      float haze = 1.0 - exp(-t / (HAZE * 0.85));
      gVal = mix(gVal, 0.66, haze * 0.55);
      color = vec3(clamp(gVal, 0.04, 0.94));
    } else if (uDebug == 2) {
      vec3 dCol = debugTopology(q, ground, level);
      float nd = 0.55 + 0.45 * max(dot(normal, sun), 0.0);
      float haze = 1.0 - exp(-t / (HAZE * 1.2));
      color = mix(dCol * nd, vec3(0.14, 0.18, 0.22), haze * 0.45);
    } else {
      float wetMask = 0.0, seepMask = 0.0;
      float dLv = leveeDist(q);
      float lw  = leveeWeightAt(dLv);
      vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint, wetMask, seepMask);
      float grain = fb(q / (UNIT * 0.024));
      float bumpScale = UNIT * 0.020;
      vec2 b = q / bumpScale + vec2(p.y / bumpScale * 0.55, 0.0);
      float fade = 1.0 - band(0.10, 0.80, footprint / bumpScale);

      float me = max(0.019, footprint * 1.1);
      float mx = microSurfaceHeight(q + vec2(me, 0.0), ground, level, dLv, lw) -
                 microSurfaceHeight(q - vec2(me, 0.0), ground, level, dLv, lw);
      float mz = microSurfaceHeight(q + vec2(0.0, me), ground, level, dLv, lw) -
                 microSurfaceHeight(q - vec2(0.0, me), ground, level, dLv, lw);
      float microFade = 1.0 - band(0.015, 0.14, footprint);
      vec3 swardBump = vec3(n(b + 0.1) - n(b - 0.1), 0.0, n(b + vec2(0.1, -0.1)) - n(b - vec2(0.1, -0.1)));
      normal = normalize(normal + fade * 0.22 * swardBump + microFade * 0.32 * vec3(-mx, 0.0, -mz));

      albedo *= 0.88 + 0.19 * grain + 0.14 * (n(b * 7.0) - 0.5) * (1.0 - band(0.02, 0.16, footprint / bumpScale));
      albedo *= 1.0 + 0.78 * blades(q, footprint) * band(0.50, 0.80, p.y) * (1.0 - band(0.55, 0.90, lw));

      float vis = 1.0;
      float reach = 0.083;
      for (int i = 0; i < 48; i++) {
        vec3 a = p + sun * reach;
        if (a.y > ceiling + 0.04) break;
        float g = a.y - height(a.xz);
        vis = min(vis, sat(0.5 + g / (0.055 + reach * 0.055)));
        if (vis < 0.001) break;
        reach += clamp(g * 0.58, reach * 0.10 + 0.07, reach * 0.26 + 0.65);
      }
      float nd = max(dot(normal, sun), 0.0);
      vec3 illum = skyAmb * (0.62 + 0.38 * normal.y) + sunCol * nd * vis;
      color = albedo * illum;

      // Glossy wet mud & levee-toe seepage specular + subtle dry shell-gravel sparkle on crown
      vec3 hv = normalize(sun - v);
      float mudSpec = pow(max(dot(normal, hv), 0.0), mix(36.0, 96.0, wetMask));
      float mudFres = 0.03 + 0.45 * pow(1.0 - sat(dot(-v, normal)), 4.0);
      vec3 mudSkyRefl = sky(reflect(v, normal), sun);
      vec3 wetMudColor = color + sunCol * mudSpec * wetMask * vis * 0.095 +
                         mudSkyRefl * mudFres * wetMask * ((0.19 + 0.38 * vis)*band(.0,.07,ground-level));
      // Subtle sun glint off compacted gravel/shell-hash grains on dry levee crown
      float crownMask = band(0.72, 0.95, lw);
      float shellGlint = pow(max(dot(normal, hv), 0.0), 28.0) * crownMask * vis * 0.14;
      wetMudColor += sunCol * shellGlint;
      float swardBack = band(0.52, 0.84, ground) * (1.0 - band(0.50, 0.85, lw)) * pow(sat(dot(v, sun)), 3.2) * vis;
      wetMudColor += albedo * vec3(1.5, 1.3, 0.5) * swardBack * 0.48;
      color = wetMudColor;

      if (depth > 0.0) {
        float phase=6.2831853*fract(uTime/3.);
        vec2 slope=vec2(0.);
        float envelope=fb2(q*.95);
        for(int i=0;i<10;i++){
          float j=float(i);
          float ang=.49+1.21*sin(j*3.78);
          vec2 dir=vec2(cos(ang),sin(ang));
          float k=9.5+j*j*.86;
          float crest=k*dot(q,dir)+6.8*fb2(q*(.64+.34*j)+j)-phase*(4.+floor(j*.72));
          slope+=dir*cos(crest)*(.021-.0007*j)*(.32+1.21*n(q*.63+j))*(1.-band(.62,2.8,footprint*k/max(.16,-v.y)));
        }
        slope*= (1.-.74*band(29.,62.,t))*(.51+envelope)*band(.0,.31,depth);
        vec3 wn=normalize(vec3(slope.x,1.,slope.y));
        vec3 refl=reflect(v,wn);
        // Capillary waves blur reflected cloud structure.
        vec3 reflected=mix(sky(normalize(mix(reflect(v,vec3(0.,1.,0.)),refl,.24)),sun),
                           vec3(.46,.56,.64),.23);
        float clearSky=1.;
        float r=.23;
        for(int i=0;i<14;i++){
          vec2 bank=q+r*refl.xz;
          float bh=height(bank);
          clearSky=min(clearSky,band(-.16,.25,level+refl.y*r-bh-.21*band(.5,.8,bh)));
          if(clearSky<.01 || level+refl.y*r>2.)break;
          r*=1.39;
        }
        reflected=mix(vec3(.075,.084,.046),reflected,clearSky);
        float fres=.074+.88*pow(1.-sat(dot(-v,wn)),4.);
        vec3 body=mix(vec3(.083,.115,.077),vec3(.018,.059,.059),band(.02,.92,depth));
        color=mix(color,mix(body*(.51+.49*vis),reflected,fres)+sunCol*pow(sat(dot(refl,sun)),230.)*vis*(1.-.6*band(31.,67.,t)),band(0.,.052,depth));
      }

      color*=1.-.62*band(.57,.83,p.y)*band(.77,1.28,dLv)*(1.-band(22.,53.,t));
      color=stand(color,p,v,t,sun,footprint);
      // Cloud shadow over the far salt flats.
      float shade=band(.34,.67,fb2(q*.043+vec2(.3,2.)));
      color*=mix(vec3(1.),vec3(.45,.58,.76),shade*band(12.,37.,t));
      float haze = 1.0 - exp(-t*t / (HAZE*(76.+.32*t)));
      color = mix(color, vec3(.534,.547,.54), haze);
    }
  } else if (uDebug == 1) {
    float gSky = mix(0.72, 0.36, pow(sat(max(v.y, 0.0)), 0.55));
    color = vec3(gSky);
  } else if (uDebug == 2) {
    color = mix(vec3(0.14, 0.18, 0.22), vec3(0.08, 0.11, 0.15), sat(v.y * 2.5));
  }

  if (uDebug == 0)
    color = aces(color * 1.05);
  if(uLightMode==1) color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  fragColor = vec4(pow(max(color, 0.0), vec3(1.0 / 2.2)), 1.0);
}
