#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-35-marsh-creek-fork
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Quadratic smooth minimum (smin) adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Salt-marsh creek fork tile fixture: bifurcating tidal channel (South outlet -> West & East inlets,
// North mudbank) using exact C2 analytic cross-sections with zero-gradient boundary sockets on [-16, +16]^2 m.
// Breakup noise is windowed strictly inside tile boundaries so adjacent tiles join without step or tangent kink.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uCamMode, uLightMode;
uniform int uView, uLight, uDebug;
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
const float H_BED         = -0.86; // channel thalweg elevation (m)
const float H_BANK        = 0.86;  // salt-marsh plain elevation (m)
const float W_TEST        = 0.18;  // reference test-tide water elevation (m)
const float W_AMP         = 0.42;  // tide swing for uTide in [-1, 1]

const float UNIT = 23.0, FAR = 900.0, SLOPE = 2.8, HAZE = 296.0, WAVE = 0.78, WDEPTH = 0.48;
const vec3 WATERC  = vec3(0.036, 0.088, 0.084);
const vec3 EYE     = vec3(-3.95, 4.65, -13.6);
const vec3 LOOK    = vec3(0.85, 0.42, 0.5);
const vec3 CLOSE   = vec3(-1.3, 1.85, -6.3);
const vec3 CLOOK   = vec3(-3.27, 0.58, -2.0);
const vec3 REVERSE = vec3(15.5, 9.4, 26.5);
const vec3 RLOOK   = vec3(-0.8, 0.4, -7.0);
const vec3 SUN     = vec3(-0.235, 0.29, 0.94);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float band(float a, float b, float x) { return smoothstep(a, b, x); }
float smoother(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}
float smin(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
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

// Unsigned distance to the perimeter of the canonical tile [-TILE_HALF, +TILE_HALF]^2.
// Strictly 0 on all four tile edges so breakupWindow vanishes with C2 smoothness at every boundary.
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

// Exact C2 analytic channel cross-section
float channelProfile(float d) {
  return mix(H_BED, H_BANK, smoother(CH_FLOOR_W, CH_HALF_W, d));
}

float sdSegment(vec2 p, vec2 a, vec2 b) {
  vec2 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return length(pa - ba * h);
}

float sdQuarterArc(vec2 p, vec2 c, float r, float sx) {
  vec2 q = vec2((p.x - c.x) * sx, p.y - c.y);
  if (q.x >= 0.0 && q.y >= 0.0) {
    return abs(length(q) - r);
  }
  vec2 e1 = vec2(r, 0.0);
  vec2 e2 = vec2(0.0, r);
  return min(length(q - e1), length(q - e2));
}

float water(vec2 p) {
  return W_TEST + W_AMP * clamp(uTide, -1.0, 1.0);
}

// Analytic fork distance field:
// Inside [-16, +16]^2: 5 m straight collars at S(0,-16), W(-16,0), E(+16,0) joined by exact R=11 m
// tangent 90-degree circular arcs. Because 5.0 > CH_HALF_W (4.6), every tile edge sees ONLY its own
// straight socket collar, guaranteeing exact h and dh/dn = 0 across all four boundaries.
float forkDist(vec2 p) {
  float winIn = tileInteriorWindow(p);
  vec2 q = p;
  if (winIn > 0.0001) {
    vec2 warp = vec2(fb(p * 0.095 + vec2(3.1, 7.4)) - 0.5,
                     fb(p * 0.095 + vec2(11.7, 2.3)) - 0.5) * 1.9;
    // Differential retreat on the two arms and slumping at the nose
    vec2 lobe=(p-vec2(-3.,-1.))/vec2(4.,3.);
    q += winIn*(warp*1.32+vec2(1.35,.82)*exp(-dot(lobe,lobe))
          +.62*(vec2(fb2(p*.76),fb2(p*.9+7.))-.5));
  }

  float dTile = 1e6;
  if (abs(p.x) < TILE_HALF + 8.0 && abs(p.y) < TILE_HALF + 8.0) {
    float dSouthCollar = sdSegment(q, vec2(0.0, -TILE_HALF), vec2(0.0, -11.0));
    float dWestCollar  = sdSegment(q, vec2(-TILE_HALF, 0.0), vec2(-11.0, 0.0));
    float dEastCollar  = sdSegment(q, vec2(11.0, 0.0), vec2(TILE_HALF, 0.0));
    float dWestArc     = sdQuarterArc(q, vec2(-11.0, -11.0), 11.0,  1.0);
    float dEastArc     = sdQuarterArc(q, vec2( 11.0, -11.0), 11.0, -1.0);
    // Smoothly round ONLY the north bifurcation headland apex (kApex == 0 near south collar z = -11)
    float kApex = 1.55 * winIn * smoother(-7.0, -2.0, q.y);
    float dArcs = (kApex > 0.0001) ? smin(dWestArc, dEastArc, kApex) : min(dWestArc, dEastArc);
    dTile = min(min(dSouthCollar, min(dWestCollar, dEastCollar)), dArcs);
  }

  float d = dTile;
  if (p.y < -TILE_HALF) {
    float sOut = smoother(TILE_HALF, TILE_HALF + 8.0, -p.y);
    float sAxis = (3.4 * sin(0.062 * (p.y + TILE_HALF)) + 1.8 * sin(0.13 * (p.y + TILE_HALF)) +
                   (sOut > 0.0001 ? 1.6 * (fb(p * 0.042) - 0.5) : 0.0)) * sOut;
    d = min(d, abs(p.x - sAxis));
  }
  if (p.x < -TILE_HALF) {
    float wOut = smoother(TILE_HALF, TILE_HALF + 8.0, -p.x);
    float wAxis = (3.8 * sin(0.055 * (p.x + TILE_HALF)) + 2.1 * sin(0.12 * (p.x + TILE_HALF)) +
                   (wOut > 0.0001 ? 1.7 * (fb(p * 0.042 + 5.0) - 0.5) : 0.0)) * wOut;
    d = min(d, abs(p.y - wAxis));
  }
  if (p.x > TILE_HALF) {
    float eOut = smoother(TILE_HALF, TILE_HALF + 8.0, p.x);
    float eAxis = (-3.6 * sin(0.052 * (p.x - TILE_HALF)) + 2.2 * sin(0.11 * (p.x - TILE_HALF)) +
                   (eOut > 0.0001 ? 1.7 * (fb(p * 0.042 + 9.0) - 0.5) : 0.0)) * eOut;
    d = min(d, abs(p.y - eAxis));
  }

  if (p.y > 34.0) {
    float northFar = smoother(34.0, 52.0, p.y);
    float farAxis = 56.0 + 10.5 * sin(0.036 * p.x + 1.1) + 5.0 * sin(0.082 * p.x) +
                    5.5 * (fb(p * 0.030 + 3.0) - 0.5);
    float dFarCreek = abs(p.y - farAxis) * 0.92 + 12.0 * (1.0 - northFar);
    d = min(d, dFarCreek);
    if (p.y > 52.0) {
      float tribX = 14.0 + 7.5 * sin(0.048 * p.y + 0.7) + 4.0 * (fb(p * 0.038 + 11.0) - 0.5);
      float dFarTrib = abs(p.x - tribX) * 1.15 + 14.0 * (1.0 - smoother(52.0, 74.0, p.y));
      d = min(d, dFarTrib);
    }
  }

  // Braided backwater beyond the north edge. A shallow secondary gutter
  // widens where it rejoins the main channel.
  if(p.y>19.){
    float cut=31.+5.8*sin(.147*p.x+2.)+2.35*sin(.258*p.x+3.7)+3.7*(fb(p*.15)-.5);
    float gutter=abs(p.y-cut)*1.45+.25+.91*fb2(p*.23)+max(0.,-4.-p.x)*.16;
    d=min(d,gutter+12.*(1.-smoother(19.,23.,p.y)));
    float creek=25.+9.*sin(.128*p.y+3.)+3.*(fb2(p*.21)-.5);
    d=min(d,abs(p.x-creek)*.87+9.*(1.-smoother(22.,34.,p.y)));
  }
  return d;
}

float height(vec2 p) {
  float d = forkDist(p);
  float base = channelProfile(d);
  float bWin = breakupWindow(p);
  if (bWin <= 0.0001) return base;

  float delta = 0.0;
  // 1) Intertidal bank-collar geomorphology:
  //    - Low intertidal inner-bend point-bar silt bench (strictly below upper grass shoulder)
  //    - Outer-bend eroded micro-terraced slumped mud scarp
  float bankBand = smoother(CH_FLOOR_W + 0.45, CH_HALF_W * 0.68, d) *
                   (1.0 - smoother(CH_HALF_W * 0.88, CH_HALF_W + 1.8, d));
  if (bankBand > 0.0001) {
    float nSlump = fb2(p * 0.44 + vec2(4.2, 1.9));
    float stepPhase = (base + 0.15 * (nSlump - 0.5)) * 10.5;
    float terrace = (sin(stepPhase) - 0.30 * sin(2.0 * stepPhase)) * 0.036;
    float winIn = tileInteriorWindow(p);
    float innerBend = (1.0 - smoother(1.8, 6.8, length(p - vec2(-4.4, -5.0)))) +
                      (1.0 - smoother(1.8, 6.8, length(p - vec2( 4.4, -5.0))));
    float outerScarp = 1.0 - smoother(1.5, 6.5, length(p - vec2(0.0, 1.2)));
    // Point-bar deposition strictly in the low intertidal mud apron (never ridges upper grass bank)
    float lowBench = smoother(CH_FLOOR_W + 0.35, CH_HALF_W * 0.44, d) *
                     (1.0 - smoother(CH_HALF_W * 0.46, CH_HALF_W * 0.72, d));
    float pointBar = (0.18 * innerBend * lowBench - 0.08 * outerScarp * bankBand) * winIn;
    float rills = (ridge2(p * vec2(0.95, 1.45) + vec2(1.5, 3.2)) - 0.54) * 0.085;
    delta += ((nSlump - 0.5) * 0.19 + terrace + rills) * bankBand + pointBar;
  }

  // 2) Subtle upland Spartina tussock hummocks on marsh plain
  float plainMask = smoother(CH_HALF_W * 0.80, CH_HALF_W + 1.5, d);
  if (plainMask > 0.0001) {
    delta += (0.08 * (fb2(p * 0.22) - 0.48) + 0.05 * (fb2(p * 0.88) - 0.5)) * plainMask;
  }

  // 3) Mild bed undulation in deep thalweg (stays strictly below -0.78 m)
  float thalwegSafe = 1.0 - smoother(0.0, CH_FLOOR_W + 0.9, d);
  if (thalwegSafe > 0.0001) {
    delta += (fb2(p * 0.65) - 0.5) * 0.06 * thalwegSafe;
  }

  // Scour notches and broken sod blocks at the high-water lip
  float rim=band(1.62,2.7,d)*(1.-band(3.4,5.1,d));
  float blocks=fb(p*1.68+fb2(p*.48));
  delta+=rim*(.215*(band(.28,.64,blocks)-.48)+.073*(n(p*9.)-.5));
  float platform=band(4.1,5.5,d);
  vec2 pan=(p-vec2(-6.,7.))/vec2(5.6,2.4);
  delta-=platform*.94*(1.-band(.56,1.2,length(pan)+.86*(fb(p*.8)-.5)));
  // A draining pan cuts obliquely through the low lip. Keep the throat below the platform.
  float run=abs(p.x+3.65+.64*p.y+.49*sin(p.y*2.2)+.37*(blocks-.5));
  float throat=(1.-smoother(.18,1.32,run))*band(-1.8,.1,p.y)*(1.-band(6.,8.,p.y));
  float bench=1.-smoother(.48,1.24,length((p-vec2(.25,-1.75))/vec2(2.7,1.48))+.6*(blocks-.5));
  float bar=.27+.21*(blocks-.45)+.042*(n(p*11.)-.5);
  float h=mix(base+delta,bar,bench*band(-.64,.16,base+delta));
  h-=throat*max(0.,h-.015-.11*(blocks-.5));
  return mix(base,h,bWin);
}

// World-space micro-detail helper (continuous across tile boundaries for zero shading seam)
float microMudHeight(vec2 q, float ground, float level) {
  float aboveW = ground - level;
  float mudMask = 1.0 - band(0.42, 0.72, ground);
  float rip = sin(q.x * 5.2 + q.y * 4.4 + 3.2 * fb2(q * 0.65)) * 0.5;
  float runnel = (ridge2(q * vec2(3.6, 3.1) + vec2(4.0, 2.0)) - 0.5) * 0.85;
  float desic = (ridge2(q * 7.8 + vec2(1.3, 6.7)) - 0.62) * band(0.26, 0.56, aboveW) * 0.42;
  return (rip * 0.35 + runnel * 0.65 + desic) * mudMask;
}

vec3 material(vec3 p, vec3 N, float px, out float outWet, out float outWrack) {
  float f = fb(p.xz * 1.9);
  float fFine = fb(p.xz * 7.4 + vec2(3.1, 8.2));
  float wrackNoise = fb(p.xz * 0.14 + vec2(2.0, 5.0));
  float level = water(p.xz);
  float aboveW = p.y - level;

  // Multi-scale Spartina cordgrass & russet Salicornia (glasswort) tussocks
  float tussock = fb(p.xz * 2.6 + vec2(1.7, 4.3));
  float grass = band(0.46, 0.80, p.y + 0.18 * (tussock - 0.5));
  vec3 deepCord = vec3(0.072, 0.122, 0.032);
  vec3 goldCord = vec3(0.39, 0.29, 0.082);
  vec3 cordgrass = mix(deepCord, goldCord, sat(wrackNoise * 0.85 + 0.35 * (tussock - 0.45) + 0.14 * (fFine - 0.5)));
  vec3 glasswort = mix(vec3(0.24, 0.092, 0.044), vec3(0.33, 0.135, 0.058), fFine);
  float glassPatch = band(0.52, 0.78, fb(p.xz * 0.11 + 4.0) + 0.16 * (tussock - 0.5)) * 0.52;
  vec3 sward = mix(cordgrass, glasswort, glassPatch);
  // Subtle pale salt-pan mineral patches inside low hollows
  float saltPan = band(0.66, 0.86, fb(p.xz * 0.35 + vec2(9.0, 2.0))) * (1.0 - band(0.84, 0.96, p.y));
  sward = mix(sward, vec3(0.32, 0.29, 0.21), saltPan * 0.22);

  // Intertidal mud: physical capillary wet-to-dry darkening gradient above waterline
  float capWave = 0.08 * (fb(p.xz * 2.4 + vec2(5.0, 1.0)) - 0.5);
  float capWet = 1.0 - band(0.0, 0.34, aboveW + capWave);
  float dampZone = 1.0 - band(0.14, 0.62, aboveW + capWave * 1.4);
  outWet = sat(capWet * 0.85 + dampZone * 0.25) * (1.0 - grass * 0.92);

  // Rich olive-chocolate wet silt -> warm ochre-umber drying upper mud scarp
  vec3 wetSilt = mix(vec3(0.042, 0.036, 0.026), vec3(0.095, 0.078, 0.052), f * 0.7 + 0.3 * fFine);
  vec3 dryMud  = mix(vec3(0.145, 0.118, 0.082), vec3(0.245, 0.198, 0.132), f * 0.65 + 0.35 * fFine);
  vec3 mud = mix(dryMud, wetSilt, sat(capWet * 0.82 + dampZone * 0.32));
  // Subtle dark algal biofilm tint right near water contact
  float algae = (1.0 - band(-0.04, 0.16, aboveW)) * band(0.35, 0.72, fb(p.xz * 3.2 + vec2(7.0, 3.0)));
  mud = mix(mud, vec3(0.048, 0.068, 0.034), algae * 0.45);

  vec3 baseCol = mix(mud, sward, grass);

  // Natural tidal wrack line (dried bleached Spartina stems & shell debris along shoulder y ~ 0.50..0.68)
  float wrackBand = band(0.42, 0.56, p.y + 0.06 * (f - 0.5)) * (1.0 - band(0.60, 0.74, p.y + 0.06 * (f - 0.5)));
  float wrackClump = band(0.46, 0.76, fb(p.xz * 1.65 + vec2(11.0, 3.0)) + 0.25 * (fFine - 0.5));
  outWrack = wrackBand * wrackClump;
  vec3 wrackCol = mix(vec3(0.28, 0.22, 0.12), vec3(0.44, 0.36, 0.21), fFine);
  return mix(baseCol, wrackCol, outWrack * 0.62);
}

// Crisp multi-scale Spartina tussock & blade micro-contrast (avoids directional smearing up close)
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
  vec3 zenith = (uLight == 1) ? vec3(0.12, 0.30, 0.58) : vec3(.019, .092, .22);
  vec3 warmH  = (uLight == 2) ? vec3(1.14, 0.72, 0.42) : vec3(1.64, 0.92, 0.48);
  vec3 coolH  = (uLight == 1) ? vec3(0.76, 0.84, 0.90) : vec3(0.68, 0.76, 0.82);
  vec3 horizon = mix(coolH, warmH, pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.34));
  c += vec3(0.58, 0.36, 0.16) * pow(s, 6.0) * (1.0 - 0.55 * sat(y));
  float phi=fract(uTime/3.);
  vec2 q = v.xz / (y + 0.085);

  q = R * q * vec2(0.72, 1.40) + vec2(32.0, 9.0);
  vec2 q1=q+vec2(.082,0.)*(phi-.5);
  vec2 q2=q+vec2(.082,0.)*(fract(phi+.5)-.5);
  float cloud = .68*fb(q*.48+vec2(2.8,4.5))+mix(.22*fb(q2*3.1)+.10*n(q2*11.),.22*fb(q1*3.1)+.10*n(q1*11.),.5-.5*cos(6.2831853*phi));
  float vapor = band(0.39, 0.62, cloud) * band(0.002, 0.094, y);
  vec3 cDark = mix(vec3(.108,.155,.224),vec3(.34,.28,.29), pow(s, 2.5));
  vec3 cLit = (uLight == 1) ? vec3(1.22, 1.22, 1.18) : vec3(1.32, 1.10, 0.84);
  c = mix(c, mix(cDark, cLit, (1.-band(.41,.64,cloud))*(.43+.59*s*s)), vapor * 0.66);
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
  else                         c = vec3(0.28, 0.48, 0.24);

  float contour = abs(fract(ground * 4.0 + 0.5) - 0.5);
  c *= 0.88 + 0.12 * smoothstep(0.04, 0.12, contour);

  float pDist = tilePerimeterDist(q);
  float inTile = step(max(abs(q.x), abs(q.y)), TILE_HALF);
  float collarZone = (1.0 - smoothstep(EDGE_BLEND - 0.25, EDGE_BLEND, pDist)) * inTile;
  float hatch = 0.5 + 0.5 * sin((q.x + q.y) * 3.2);
  c = mix(c, vec3(0.85, 0.90, 0.95), collarZone * (0.14 + 0.08 * hatch));

  float rail = 1.0 - smoothstep(0.14, 0.28, pDist);
  c = mix(c, vec3(0.98, 0.98, 0.96), rail);

  float aS = arrowMask(q, vec2(0.0, -TILE_HALF), vec2(0.0, -1.0));
  float aW = arrowMask(q, vec2(-TILE_HALF, 0.0), vec2(1.0, 0.0));
  float aE = arrowMask(q, vec2( TILE_HALF, 0.0), vec2(-1.0, 0.0));
  float mN = 1.0 - smoothstep(0.8, 1.15, length(q - vec2(0.0, TILE_HALF)));
  c = mix(c, vec3(0.15, 0.95, 0.50), aS);
  c = mix(c, vec3(0.15, 0.85, 1.00), max(aW, aE));
  c = mix(c, vec3(0.88, 0.72, 0.42), mN);

  c *= mix(0.68, 1.0, inTile);
  return c;
}

// Blend two moving patches at opposite points on a periodic trajectory.
// Each disappears with zero derivative before its coordinate resets.
float advect(vec2 q,vec2 shift,float time){
  float a=fract(time),b=fract(time+.5);
  float w=.5-.5*cos(6.2831853*a);
  return (mix(fb2(q+shift*(b-.5)+13.),fb2(q+shift*(a-.5)),w)-.5)*inversesqrt(w*w+(1.-w)*(1.-w));
}

// Volumetric samples stay isotropic on steep faces.
float peat(vec3 x){
  vec2 p=x.xy+floor(x.z)*vec2(31.,17.);
  return mix(n(p),n(p+vec2(31.,17.)),band(0.,1.,fract(x.z)));
}
// Intersect world-fixed vertical reed stands from the ground hit towards the eye.
vec3 fringe(vec3 c,vec3 p,vec3 v,float px,vec3 sun){
  mat2 axis=mat2(1.);
  vec2 dir=axis*v.xz, start=axis*p.xz;
  if(px>.075||abs(dir.y)<.10||p.y>1.91)return c;
  float signZ=sign(dir.y);
  float row=floor(start.y*10.*signZ)+1.;
  float time=6.2831853*fract(uTime/3.);
  int layers=(uView==1||uCamMode==1)?100:58;
  for(int i=0;i<100;i++){
    if(i>=layers)break;
    float id=(row-float(i))*signZ;
    float z=id*.10;
    float t=(start.y-z)/dir.y;

    if(p.y-v.y*t>1.94)break;
    float x=start.x-dir.x*t;
    float off=hash(vec2(id,1.));
    float cell=floor(x*6.+off);
    for(int j=-2;j<=2;j++){
      vec2 key=vec2(cell+float(j),id);
      float cx=(key.x+.03+.94*hash(key)-off)/6.;
      float depthZ=z+.117*(hash(key-13.)-.5);
      float reach=(start.y-depthZ)/dir.y;
      if(reach<0.||reach>px*uResolution.y)continue;
      float y=p.y-v.y*reach;
      float d=start.x-dir.x*reach-cx;
      if(abs(d)>.32)continue;
      vec2 q=transpose(axis)*vec2(cx,depthZ);
      float root=height(q);
      if(root<.47||y<root-.025)continue;
      float family=fb2(q*.38+6.);
      float bunch=fb2(q*2.1);
      float bank=1.-band(.64,.88,root);
      float vigour=band(.24,.69,bunch+.15*bank);
      float size=(.15+.17*vigour+.16*family+.14*bank)*band(.47,.64,root)*(.53+.8*hash(key+9.));
      float mat=band(.29,.67,fb(q*.84+7.)+.18*(family-.5));
      float broken=band(.55,.77,fb2(q*1.35+13.)+.25*bank);
      size=(.115+.91*size)*(.93+.32*vigour+.41*mat-.55*broken);
      if(root<.62 && hash(key+31.)<.64)continue;
      if(hash(key-27.)<.44*broken)continue;
      size=min(.84,size)*band(.47,.63,root);
      float h=(y-root+.011)/max(.001,size);
      if(h>1.||h<0.)continue;
      float wind=.034*sin(time-dot(q,vec2(-1.25,-.84))+family*3.)+.007*sin(2.*time+q.x*2.8);
      float lean=-.055-.11*broken+.20*(fb2(q*1.24)-.5);
      float bend=h*(lean+wind*h+.048*(hash(key+37.)-.5));
      vec3 hue=mix(vec3(.105,.136,.033),mix(vec3(.47,.26,.063),vec3(.36,.091,.025),band(.45,.67,fb2(q*.14+19.))),band(.23,.78,family));
      float light=.72+.62*hash(key-7.);
      for(int k=0;k<19;k++){
        float seed=hash(key+float(k)*17.);
        float fan=2.*hash(key+float(k)*7.+2.)-1.;
        bool stem=k==1 && mat>.44 && seed>.62 && broken<.34;
        float b=h/(stem?1.:.40+.39*seed-.16*abs(fan));
        if(stem)fan*=.12;
        float curl=hash(key.yx+float(k)*3.91)-.5;
        float blade=d-(.24+.76*band(.06,.30,size))*(fan*(.043+.042*h+.072*b*b)-bend-.102*h*sin(32.*seed+2.4*h)- .108*curl*b);
        if(b>=1.) continue;
        float w=(.003+.004*seed)*(1.-b*.77)*(.9+.22*sin(13.*curl+6.*b));
        float head=stem?band(.80,.84,b)*(1.-band(.88,1.,b)):0.;
        w+=head*(.003+.004*abs(sin((84.+30.*seed)*b)));
        float aa=max(.001,px-reach/uResolution.y)*(.93+.35*abs(fan)*b+.28*abs(curl));
        float coverage=(1.-band(max(0.,w-aa),w+aa,abs(blade)))*min(1.,w/max(aa,.0001))*(1.-band(.88,1.,b));

        vec3 leaf=mix(hue,vec3(.86,.58,.21),.57*band(.86,.98,seed)*band(.64,.92,b))*(.13+1.06*pow(b,1.55))*(.57+.86*seed)*vec3(1.,.93,.85)*light*(.62+sun.y+.34*sat(dot(sun,v)));
        leaf=mix(leaf,vec3(.52,.31,.114)*light,head*.82);
        leaf*=.71+.29*sat(.5+blade/max(w,.001))+.32*band(.52,.92,b);
        c=mix(c,leaf,coverage*(1.-band(.028,.075,px)));
      }
    }
  }
  return c;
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
  vec3 v = normalize(f + 0.50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(0.32, 0.90, -0.30)
                                   : uLightMode==3 ? vec3(.12,.25,1.) : uLightMode==2 ? vec3(-1.,.1,.4) : uLight == 2 ? vec3(0.84, 0.16, 0.48) : SUN);

  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  float ceiling = 1.6;
  float above = eye.y - ceiling;
  if (above > 0.0)
    t = v.y < -1e-4 ? above / (-v.y) : FAR + 1.0;

  int maxSteps = uReference ? 900 : 420;
  float slopeBound = uReference ? SLOPE * 1.65 : SLOPE;
  for (int i = 0; i < 900; i++) {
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
    float minSt = (uReference ? 0.5 : 1.0) * max(0.022, t * 0.0022);
    float safeSt = gap / (0.16 + max(0.0, -v.y) + slopeBound * length(v.xz));
    t += max(minSt, min(safeSt, FAR * 0.014));
  }

  vec3 sunCol = uLight == 1 ? vec3(1.62, 1.58, 1.48)
                            : uLight == 2 ? vec3(2.55, 1.48, 0.76) : vec3(2.35, 1.62, 0.96);
  vec3 skyAmb = uLight == 1 ? vec3(0.30, 0.38, 0.50) : vec3(0.26, 0.38, 0.57);
  vec3 color = sky(v, sun);
  if(!hit && v.y<0.) color=mix(color,vec3(.51,.59,.64),band(.0,.009,-v.y));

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
    float e = max(0.028, footprint * 0.72);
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
      float wetMask = 0.0, wrackMask = 0.0;
      vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint, wetMask, wrackMask);
      float grain = fb(q / (UNIT * 0.024));
      float bumpScale = UNIT * 0.020;
      vec2 b = q / bumpScale + vec2(p.y / bumpScale * 0.55, 0.0);
      float fade = 1.0 - band(0.10, 0.80, footprint / bumpScale);
      // Continuous world-space micro-bump: grass tussock + fine intertidal mud ripples/runnels
      float me = max(0.035, footprint * 1.1);
      float mx = microMudHeight(q + vec2(me, 0.0), ground, level) - microMudHeight(q - vec2(me, 0.0), ground, level);
      float mz = microMudHeight(q + vec2(0.0, me), ground, level) - microMudHeight(q - vec2(0.0, me), ground, level);
      float microFade = 1.0 - band(0.015, 0.14, footprint);
      vec3 swardBump = vec3(n(b + 0.1) - n(b - 0.1), 0.0, n(b + vec2(0.1, -0.1)) - n(b - vec2(0.1, -0.1)));
      normal = normalize(normal + fade * 0.22 * swardBump + microFade * 0.30 * vec3(-mx, 0.0, -mz));

      albedo *= 0.88 + 0.19 * grain + 0.13 * (n(b * 6.5) - 0.5) * (1.0 - band(0.02, 0.16, footprint / bumpScale));
      albedo *= 1.0 + 0.78 * blades(q, footprint) * band(0.50, 0.80, p.y);
      // Subtle micro-AO inside tussock crevices and bank foot
      float footAO = 0.82 + 0.18 * band(-0.05, 0.38, ground - level);
      albedo *= mix(footAO, 1.0, band(0.55, 0.80, ground));

      float vis = 1.0;
      float reach = 0.22;
      for (int i = 0; i < 48; i++) {
        vec3 a = p + sun * reach;
        if (a.y > ceiling + 0.04) break;
        float g = a.y - height(a.xz);
        vis = min(vis, sat(0.5 + g / (0.055 + reach * 0.055)));
        if (vis < 0.001) break;
        reach += clamp(g * 0.58, reach * 0.10 + 0.07, reach * 0.26 + 0.65);
      }
      float nd = max(dot(normal, sun), 0.0);
      float growth=band(.48,.8,ground);
      float rush=band(.45,.67,fb(q*.14+19.));
      float lawn=fb2(q*.38+6.);
      albedo=mix(albedo,mix(vec3(.072,.123,.027),mix(vec3(.38,.18,.041),vec3(.31,.065,.022),rush),band(.28,.73,lawn))*(.40+.88*fb2(q*3.2)),growth*.78);
      vec3 illum = skyAmb * (0.44 + 0.56 * normal.y) + sunCol * nd * vis;
      color = albedo * illum*(1.-.71*growth*(1.-band(.009,.044,footprint)));

      // Physically grounded glossy wet intertidal mud specular (shadow-aware sky bounce + crisp sun sheen)
      vec3 hv = normalize(sun - v);
      vec3 face=p*vec3(1.,1.25,1.);
      float pocket=peat(face*19.);
      float pits=peat(face*58.);
      float crust=(1.-band(.57,.84,ground))*(1.-band(.009,.04,footprint));
      float seam=1.-band(.015,.087,abs(pocket-.33));
      color*=1.+crust*(1.1*(pits-.5)-.32*seam);
      normal=normalize(normal+crust*.39*vec3(pits-.5,pocket-.5,peat(face*42.+8.)-.5));
      color*=mix(.61+ .78*pocket,1.,band(.49,.82,ground));
      float mudSpec = pow(max(dot(normal, hv), 0.0), mix(36.0, 96.0, wetMask));
      float mudFres = 0.03 + 0.45 * pow(1.0 - sat(dot(-v, normal)), 4.0);
      vec3 mudSkyRefl = sky(reflect(v, normal), sun);
      vec3 wetMudColor = color + sunCol * mudSpec * wetMask * vis * 0.19 +
                         mudSkyRefl * mudFres * wetMask * (0.14 + 0.22 * vis);
      // Backlit golden Spartina grass translucency
      float swardBack = band(0.52, 0.84, ground) * pow(sat(dot(v, sun)), 3.2) * vis;
      wetMudColor += albedo * vec3(1.5, 1.3, 0.5) * swardBack * 0.50;
      // Soft skylight returned by the water, and fragments of shell lodged on rough ledges.
      float pore=peat(face*33.+pocket*.5);
      float fleck=band(.76,.88,pore)*band(.48,.69,pocket)*band(.23,.51,ground);
      float sheen=band(.36,.78,peat(p*6.4+1.))*band(.31,.88,normal.y);
      float film=band(.43,.86,pore+.15*(pits-.5))*(1.-.84*band(.004,.019,footprint))*wetMask;
      wetMudColor+=crust*(vec3(.054,.047,.039)*(.53+.65*pocket)*(.42+.65*normal.y)
          + vec3(.165,.121,.078)*fleck + vec3(.071,.086,.097)*film*(.17+.69*normal.y)*(.46+sheen));
      wetMudColor*=1.-.39*crust*(1.-band(.16,.34,pore));
      color = wetMudColor*(1.-.34*growth*band(.4,.75,fb2(q*4.)));

      if (depth > 0.0) {
        // Multi-scale non-periodic coastal capillary ripples + subtle shoreline meniscus waves
        float phase=6.2831853*fract(uTime/3.);
        // Ebb: phase follows distance upstream. Smooth transition from the side arms.
        float arm=band(-10.,-2.,q.y);
        vec2 flow=normalize(vec2(arm*q.x/(1.+abs(q.x)),1.-.83*arm));
        float cycle=fract(uTime/3.);
        float chop=fb2(q*.67);
        float fetch=band(.08,.7,depth)*(.45+.76*chop);
        float filterW=footprint/max(.09,-v.y);
        vec2 w=R*q;
        vec2 field=w*vec2(1.9,5.6)+vec2(.63,1.32)*fb2(q*1.5);
        float gust=advect(field,vec2(-.62,-7.3),cycle);
        float ebb=advect(q*3.2,flow*(3.1+1.8*fetch),cycle);
        float cap=advect(w*vec2(4.6,11.8),vec2(.85,-12.),cycle);
        vec2 slopes=(.115*flow*ebb+(.14+.105*fetch)*vec2(-.6,.8)*gust*(1.-band(.05,.26,filterW))
           +.132*vec2(.28,.96)*cap*(1.-band(.025,.12,filterW)))*(.55+.61*fetch);
        slopes+=.009*flow*sin(dot(q,flow)*5.8+phase*2.+6.*chop);
        // Short wind waves running across the longer ebb crests.
        vec2 local=vec2(.83*q.x-.55*q.y,.55*q.x+.83*q.y);
        float bend=fb2(q*2.4+ebb*.21);
        float capillary=advect(local*vec2(7.,23.)+bend*1.8,vec2(.7,9.),cycle);
        float shimmer=advect(local*vec2(16.,49.)+bend*2.6,vec2(-1.,13.),cycle);
        slopes*=.7;
        slopes+=(vec2(.48,.88)*.152*capillary*(1.-band(.019,.078,filterW))
             +vec2(-.24,.94)*.084*shimmer*(1.-band(.009,.042,filterW)))
             *(.48+.82*fetch);
        vec3 wn=normalize(vec3(-slopes.x,1.,-slopes.y));
        vec3 refl=reflect(v,wn);
        // Integrate the high-frequency cloud field across a rough reflection cone.
        float skyHeight=max(0.,refl.y);
        float sunward=sat(dot(refl,sun));
        vec3 reflected=mix(vec3(.69,.76,.84),vec3(1.66,.94,.56),pow(sunward,2.4));
        reflected=mix(reflected,vec3(.077,.22,.40),pow(sat(skyHeight),.49));
        reflected+=vec3(.87,.57,.29)*pow(sunward,7.);
        float occ=0.;
        for(int j=1;j<=14;++j){
          float r=.065*float(j)+.026*float(j*j);
          if(level+refl.y*r>1.5)break;
          vec2 sampleQ=q+refl.xz*r;
          float g=height(sampleQ);
          float dh=g+.32*band(.5,.82,g)*(.4+fb2(sampleQ*3.))-level-refl.y*r;
          occ=max(occ,band(-.055-.07*r,.06+.075*r,dh));
        }
        reflected=mix(reflected,vec3(.064,.055,.037)*(.82+chop),occ);
        float fres=.086+.87*pow(1.-sat(dot(-v,wn)),4.);
        vec3 body=mix(vec3(.111,.103,.057),vec3(.017,.055,.064),band(.0,.76,depth));
        body*=.39+.61*vis;
        body=mix(body,wetMudColor,.49*exp(-depth*14.));
        color=mix(body,reflected,fres)+sunCol*pow(sat(dot(refl,sun)),470.)*vis*.74*(1.-occ);
      }

      // A ray clearing the scarp can land many metres beyond the first reeds.
      // Sample the near canopy separately when looking across the bank.
      color=fringe(color,p,v,footprint,sun);
      if((uView==1||uCamMode==1)&&t>10.){
        float rt=min(10.,t-9.8/max(.3,abs(v.z)));
        if(rt>2.)color=fringe(color,eye+v*rt,v,rt/uResolution.y,sun);
      }
      float haze = 1.0 - exp(-t / HAZE);
      vec3 air=mix(vec3(.52,.63,.77),vec3(1.16,.78,.52),pow(sat(dot(v,sun)),3.));
      color=mix(color,air,haze*band(0.,32.,t));
    }
  } else if (uDebug == 1) {
    float gSky = mix(0.72, 0.36, pow(sat(max(v.y, 0.0)), 0.55));
    color = vec3(gSky);
  } else if (uDebug == 2) {
    color = mix(vec3(0.14, 0.18, 0.22), vec3(0.08, 0.11, 0.15), sat(v.y * 2.5));
  }

  // Distant mainland and closer scattered wooded hummocks at the estuary edge
  if(uDebug==0 && v.y>-.16){
    for(int i=0;i<2;i++){
      float radius=i==0?510.:164.;
      vec2 O=eye.xz, D=v.xz;
      float b=dot(O,D);
      float disc=b*b-dot(D,D)*(dot(O,O)-radius*radius);
      if(disc<=0.||length(O)>radius)continue;
      float range=(sqrt(disc)-b)/max(.00001,dot(D,D));
      if(hit&&t<range)continue;
      vec2 a=O+range*D;
      float tree=fb2(a*.27);
      float high=exp(-pow(abs(a.x-87.)*.061,2.));
      float grove=band(.45,.73,fb(a*.022+4.)+.08*(tree-.5)+high*.41);
      float copse=band(.27,.67,fb2(a*.115+9.));
      float crown=fb2(a*1.27+vec2(1.,-.4)*range*v.y*.55);
      tree=.48*tree+.52*fb2(a*.87+vec2(.35,.78)*v.y*range);
      float elevation=i==0?2.+19.*fb(a*.008)+tree*1.6:1.+grove*(1.1+high*2.1+copse*(1.3+1.8*high)+1.1*tree+1.1*crown+high*1.92*band(.35,.69,fb2(a*.33)));
      float border=1.-band(-range/uResolution.y,range/uResolution.y,eye.y+v.y*range-elevation);
      vec3 hazeCol=mix(vec3(.31,.39,.46),vec3(.64,.48,.35),pow(sat(dot(sun,v)),3.));
      float worldY=eye.y+v.y*range;
      float foot=1.-band(.38,2.15,worldY);
      float canopy=peat(vec3(a,worldY)*1.65)*.55+peat(vec3(a,worldY)*.63)*.45;
      float side=band(.18,.98,worldY/max(elevation,.01));
      vec3 shore=i==0?hazeCol*1.43:mix(vec3(.093,.12,.069)*(.09+side*.81+canopy*1.36),hazeCol,.56-.126*high);
      shore=mix(shore,hazeCol*(i==0?1.59:1.07),foot);
      color=mix(color,shore,border);
    }
  }
  if (uDebug == 0)
    color = aces(color * 1.05);
  if(uLightMode==1) color=vec3(dot(color,vec3(.213,.715,.072)));
  fragColor = vec4(pow(max(color, 0.0), vec3(1.0 / 2.2)), 1.0);
}
