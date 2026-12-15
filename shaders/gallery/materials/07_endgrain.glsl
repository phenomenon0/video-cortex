#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
// Shared constants, hashes, noise, Voronoi, and signed distance functions.
// Every lib/NN_*.glsl file depends on this one and on nothing else unless it
// says so in its header.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
vec2  hash22(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3  hash32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec3  hash33(vec3 q) { q = fract(q * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yxx) * q.zyx); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; } return s; }
float fbm(vec3 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec3(3.1, 1.7, 5.3); a *= .5; } return s; }

mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Box and capped cylinder formulas by Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
float sdBox(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float sdCylinder(vec3 p, float r, float h) { vec2 d = vec2(length(p.xz) - r, abs(p.y) - h); return min(max(d.x, d.y), 0.) + length(max(d, 0.)); }

// Signed distance to a disc swept along +y with linearly varying radius.
// Minimize distance to the moving center minus its radius over the segment.
float taperedDiscDistance(vec2 p, float span, float startRadius, float endRadius) {
    float rise = endRadius - startRadius;
    if (span <= abs(rise)) {
        return rise > 0. ? length(p - vec2(0., span)) - endRadius : length(p) - startRadius;
    }
    float tangentLength = sqrt((span - rise) * (span + rise));
    float centerY = clamp(p.y + abs(p.x) * rise / tangentLength, 0., span);
    return length(vec2(p.x, p.y - centerY)) - mix(startRadius, endRadius, centerY / span);
}

// 2D Voronoi with exact border distance. Returns (distance to cell border, F1, cell id).
vec3 voronoi2(vec2 x, float jitter) {
    vec2 n = floor(x), f = x - n, mg = vec2(0), mr = vec2(0);
    float md = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0) continue;
        vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        vec2 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec2 c0 = mg + .5 - f;
    for (int j = -2; j <= 2; j++) {
        float dy = max(abs(c0.y + float(j)) - hj, 0.), dy2 = dy * dy;
        if (dy2 >= t2) continue;
        for (int i = -2; i <= 2; i++) {
            if (abs(i) <= 1 && abs(j) <= 1) continue;
            float dx = max(abs(c0.x + float(i)) - hj, 0.);
            if (dx * dx + dy2 >= t2) continue;
            vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
            }
        }
    }
    return vec3(me, rmr, hash12(n + mg));
}

// 3D Voronoi with exact border distance. Returns (distance to cell wall, F1, cell id).
vec3 voronoi3(vec3 x, float jitter) {
    vec3 n = floor(x), f = x - n, mg = vec3(0), mr = vec3(0);
    float md = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec3 g = vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0 && k == 0) continue;
        vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        vec3 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec3 c0 = mg + .5 - f;
    for (int k = -2; k <= 2; k++) {
        float dz = max(abs(c0.z + float(k)) - hj, 0.), dz2 = dz * dz;
        if (dz2 >= t2) continue;
        for (int j = -2; j <= 2; j++) {
            float dy = max(abs(c0.y + float(j)) - hj, 0.), dyz2 = dz2 + dy * dy;
            if (dyz2 >= t2) continue;
            for (int i = -2; i <= 2; i++) {
                if (abs(i) <= 1 && abs(j) <= 1 && abs(k) <= 1) continue;
                float dx = max(abs(c0.x + float(i)) - hj, 0.);
                if (dx * dx + dyz2 >= t2) continue;
                vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
                vec3 dr = r - mr;
                float dr2 = dot(dr, dr);
                if (dr2 > 1e-5) {
                    float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                    if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
                }
            }
        }
    }
    return vec3(me, rmr, hash13(n + mg));
}

// ------------------------------------------------------------------ shaping
float sat(float x) { return clamp(x, 0., 1.); }
float linstep(float a, float b, float x) { return clamp((x - a) / (b - a), 0., 1.); }
float fallstep(float lo, float hi, float x) { return 1. - smoothstep(lo, hi, x); }      // 1 below lo, 0 above hi
float bias(float x, float b) { return x / ((1. / b - 2.) * (1. - x) + 1.); }             // Schlick; b = .5 is identity
float gain(float x, float g) { return x < .5 ? .5 * bias(2. * x, g) : 1. - .5 * bias(2. - 2. * x, g); }

// ------------------------------------------------------------------ noise with analytic gradient
// Quintic value noise. Each sample returns the value followed by its spatial derivatives.
vec3 noisePlaneSample(vec4 corners, vec2 weight, vec2 slope) {
    // Corners run left-to-right in the lower row, then left-to-right in the upper row.
    vec2 rows = mix(corners.xz, corners.yw, weight.x);
    float value = mix(rows.x, rows.y, weight.y);
    vec2 rowDifferences = corners.yw - corners.xz;
    float dx = mix(rowDifferences.x, rowDifferences.y, weight.y) * slope.x;
    return vec3(value, dx, (rows.y - rows.x) * slope.y);
}

vec3 noised(vec2 p) {
    vec2 base = floor(p);
    vec2 t = p - base;
    vec2 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec2 bell = t * (1. - t);
    vec4 samples = vec4(hash12(base), hash12(base + vec2(1, 0)),
                        hash12(base + vec2(0, 1)), hash12(base + vec2(1, 1)));
    return noisePlaneSample(samples, weight, 30. * bell * bell);
}

vec4 noised(vec3 p) {
    vec3 base = floor(p);
    vec3 t = p - base;
    vec3 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec3 bell = t * (1. - t);
    vec3 slope = 30. * bell * bell;
    vec4 bottom = vec4(hash13(base), hash13(base + vec3(1, 0, 0)),
                       hash13(base + vec3(0, 1, 0)), hash13(base + vec3(1, 1, 0)));
    vec4 top = vec4(hash13(base + vec3(0, 0, 1)), hash13(base + vec3(1, 0, 1)),
                    hash13(base + vec3(0, 1, 1)), hash13(base + vec3(1, 1, 1)));
    vec3 lower = noisePlaneSample(bottom, weight.xy, slope.xy);
    vec3 upper = noisePlaneSample(top, weight.xy, slope.xy);
    return vec4(mix(lower, upper, weight.z), (upper.x - lower.x) * slope.z);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-07-endgrain
// =============================================================================
// 07 · woodEndgrain — ring-porous hardwood (oak) as a 3D anatomy volume
// =============================================================================
// Real structure. A stem grows by adding one sheath of wood per year around a pith axis. In a
// ring-porous hardwood (oak, ash, elm) each year starts with EARLYWOOD: 1-3 rows of very large
// vessels (0.2-0.4 mm) formed in spring, in a band whose width barely depends on how fast the
// tree grew; then LATEWOOD: dense fibre tissue with only small vessels, which in oak sit in
// oblique / dendritic radial groups ("flames"), crossed by thin tangential parenchyma lines. The
// last latewood cells are the densest, and the next spring's open pores follow abruptly: the
// ring boundary is sharp on one side and gradual on the other. Good years make wide rings (wider
// latewood), poor years narrow ones; the rings are off-centre (reaction wood), slightly lobed,
// and the pith axis is tilted / bent relative to any sawn face. MEDULLARY RAYS are radial sheets
// of parenchyma: in oak, many tiny uniseriate rays plus broad multiseriate rays (0.2-0.5 mm wide,
// 1-5 cm tall along the grain) that start at some ring and run outward. Vessels are tubes along
// the grain (cut across -> pores, cut lengthwise -> grooves); heartwood vessels are often
// plugged by TYLOSES. Because all of this is a volume, one function must give every face:
//
//   end grain (cut ⊥ axis)         quartersawn (face ∋ radius)      flatsawn (face ⊥ radius)
//   ring arcs; pore rows ●●●       straight ring stripes,           nested arches (cathedrals)
//   at each ring start; rays       open vessel grooves; broad       where the face cuts rings at
//   = light radial lines           rays = large lens "silver        a slant; rays = short dark
//                                  grain" flecks                    lens dashes
//
//   one ring (radial section, pith on the left):
//      ring start                                   ring boundary
//      |  ○ ○ ○  earlywood | transition |  latewood  · ·:· flame  ▓|○ ○ ○ (next year)
//      |   ○ ○ ○  ew(θ)    |    tr      |   ─ ─ parenchyma lines  ▓|
//      density .25 ............ .78 ........................ .98 ▓ -> .25 (abrupt, filtered)
//
// Coordinates and UNITS. Wood coordinates: z = along the stem (grain), the pith axis passes
// through (0,0,0) and leans by axisTilt·z + axisBend·sin(...); world units throughout (defaults
// assume 1 unit = 10 cm, so .03 = 3 mm ring, .0016 = 0.16 mm vessel radius). A caller maps its
// world point into wood coordinates (translate/rotate) and passes the pixel footprint px (world
// units per pixel at p, e.g. distance / (focal · image height)); px drives every filter.
//
// Year boundaries combine a long growth trend with displaced annual radii.
// A 3x3 search in the tilted stem section locates wandering earlywood tubes.
// A spring envelope controls their size and distribution, with partial plugs.
// Latewood uses smaller vessels grouped in oblique flames. Two hierarchies
// of radially extending lenses contribute rays and local ring deflection.
// The inspection host uses its own cut-dependent shading and relief sampling.
//
// API.
//   WoodEndgrainSpec woodEndgrainSpec();                          defaults below
//   Endgrain woodEndgrainVolume(vec3 p, float px, WoodEndgrainSpec s);   full 3D evaluation
//   float    woodEndgrainHeight(vec3 p, float px, WoodEndgrainSpec s);   relief only (no rays)
//   float    woodEndgrainReliefMax(s), woodEndgrainReliefLip(s);         field bounds
//   WoodEndgrainLook woodEndgrainLook(Endgrain e, vec3 nWood);   orientation-aware albedo/rough
//   float    woodEndgrainSheen(Endgrain e, vec3 n, vec3 l, vec3 v);  silver-grain satin lobe
//   Endgrain woodEndgrain(vec2 p, float ringPitch, float seed[, WoodEndgrainSpec s]);  draft call:
//            2D end-grain slice z = 0, px = .0008.
//
// Spec (WoodEndgrainSpec), world units unless stated.                 default    range
//   ringPitch     mean ring width (> 0; clamped to 1e-4)                 .03       [.008, .2]
//   ringVar       ring-width variation (year + climate), unitless         .7        [0, .8]
//   eccentric     off-centre growth, fraction of r                        .10       [0, .4]
//   wobble        ring outline lobing, fraction of r                      .09       [0, .25]
//   ringNoise     small ring wiggle, fraction of a ring                   .12       [0, .5]
//   axisTilt      pith-axis slope per unit z (x, y)                   (.012,-.018)  |.| ≤ .15
//   axisBend      pith-axis lateral bend amplitude (λ ≈ 3 units)           .015      [0, .1]
//   earlyWidth    pore-zone width (absolute, ±40 % along the ring)        .0075     [0, .03]
//   transition    earlywood -> latewood ramp width                        .003      [0, .01]
//   vesselRadius  mean earlywood vessel radius                            .0016     [0, .004]
//   vesselDensity fraction of earlywood lattice sites filled              .92       [0, 1]
//   vesselJitter  position jitter, fraction of a cell                     .5        [0, 1]
//   vesselWander  lateral tube wander amplitude along z                   .0003     [0, .0015]
//   tyloses       fraction of heartwood vessels plugged                   .35       [0, 1]
//   lateVessel    mean latewood vessel radius                             .00045    [0, .001]
//   flameDensity  fraction of latewood sites filled inside flames         .75       [0, 1]
//   flameSpacing  tangential spacing of latewood flames                   .006      [.002, .02]
//   parenchyma    tangential parenchyma line amount                       .35       [0, 1]
//   rays          ray amount (0 = off)                                    1         [0, 1]
//   raySpacing    uniseriate ray tangential spacing                       .0025     [.001, .01]
//   rayWidth      uniseriate ray width (0 = none)                         .00025    [0, .001]
//   rayHeight     uniseriate ray lens cell height along z                 .006      [.001, .03]
//   broadSpacing  broad ray tangential spacing                            .009      [.003, .05]
//   broadWidth    broad ray max width (0 = none)                          .0042     [0, .008]
//   broadHeight   broad ray lens cell height along z                      .08       [.01, .3]
//   rayDeflect    ray push around large vessels, fraction of radius       .8        [0, 1]
//   rayDip        ring dip at broad rays, fraction of a ring              .06       [0, .2]
//   poreDepth     pit depth of the largest vessel (relief)                .0007     [0, .0015]
//   proud         latewood standing proud of earlywood (relief, 4 µm)     .00004    [0, .0005]
//   heartRadius   heartwood/sapwood boundary radius (1e3 = all heart)     1e3       > 0
//   seed          any float                                               0
//
// Result (Endgrain). Draft fields: early (earlywood mask), pore (open pore mask), ray, ring
// (year index), grain (fibre noise). New: phase, density, tone, ringWidth, radius, vessel,
// latePore, tylose, vesselRim, vesselDepth, rayBroad, parenchyma, flame, heart, height, grainDir /
// radialDir / tangentDir (orthonormal growth frame in wood coordinates), color (sRGB suggestion).
//
// ReliefLip is a working estimate for the default parameters. It does
// not bound arbitrary distortion or discontinuous cell choices. The display
// traces the underlying solid first and samples relief only at the surface.
struct WoodEndgrainSpec {
    float ringPitch, ringVar, eccentric, wobble, ringNoise;
    vec2  axisTilt; float axisBend;
    float earlyWidth, transition;
    float vesselRadius, vesselDensity, vesselJitter, vesselWander, tyloses;
    float lateVessel, flameDensity, flameSpacing, parenchyma;
    float rays, raySpacing, rayWidth, rayHeight, broadSpacing, broadWidth, broadHeight, rayDeflect, rayDip;
    float poreDepth, proud, heartRadius, seed;
};

WoodEndgrainSpec woodEndgrainSpec() {
    return WoodEndgrainSpec(
        .03, .7, .10, .09, .12,
        vec2(.012, -.018), .015,
        .0075, .003,
        .0016, .92, .5, .0003, .35,
        .00045, .75, .006, .35,
        1., .0025, .00025, .006, .009, .0042, .08, .8, .06,
        .0007, .00004, 1e3, 0.);
}

// Result. The first five fields are the draft's (same meaning); the rest are new.
struct Endgrain {
    float early;        // earlywood mask 1 (pore zone) .. 0 (latewood)
    float pore;         // open-pore mask (earlywood lumen, latewood lumen x .8), pixel-filtered
    float ray;          // medullary-ray mask (all rays), pixel-filtered
    float ring;         // ring (year) index k, counted from the pith
    float grain;        // fibre streak noise 0..1 (stretched along the grain, faded below the pixel)
    float phase;        // ring phase f in [0,1): 0 = start of the year (pith side), 1 = ring boundary
    float density;      // cell-wall density .25 (earlywood) .. ~.98 (terminal latewood), boundary-filtered
    float tone;         // end-grain tone ramp 0 (earlywood) .. 1 (ring end), boundary/pixel-filtered
    float ringWidth;    // local ring width, world units
    float radius;       // distance to the pith axis, world units
    float vessel;       // earlywood vessel lumen coverage (open + filled)
    float latePore;     // latewood vessel lumen coverage
    float tylose;       // fraction of the vessel coverage that is tylose-filled
    float vesselRim;    // light cell-wall ring around open earlywood vessels
    float vesselDepth;  // depth profile 0 (lumen edge) .. 1 (deepest) of the dominant open vessel
    float rayBroad;     // broad (multiseriate, oak "silver grain") ray mask
    float parenchyma;   // tangential parenchyma lines in the latewood
    float flame;        // latewood flame (vessel group) field 0..1
    float heart;        // 1 heartwood, 0 sapwood
    float height;       // micro-relief of a sawn/planed surface, world units (+ proud, - pit)
    vec3  grainDir;     // fibre / stem axis direction (wood coordinates)
    vec3  radialDir;    // pith -> bark
    vec3  tangentDir;   // along the ring (= normal of the ray sheets)
    vec3  color;        // sRGB albedo suggestion for an end-grain cut (normal-independent)
};

struct WoodEndgrainLook { vec3 albedo; float rough; };

// ---------------------------------------------------------------- helpers
// 1D value noise, quintic fade: (value 0..1, derivative); |derivative| <= 1.875.
vec2 woodEndgrain_n1(float x) {
    float i = floor(x), f = x - i;
    float u = f * f * f * (f * (f * 6. - 15.) + 10.), du = 30. * f * f * (f * (f - 2.) + 1.);
    // values pushed toward 0/1 so neighbouring years differ strongly (some rings half, some double)
    float a = smoothstep(.15, .85, hash11(i)), b = smoothstep(.15, .85, hash11(i + 1.));
    return vec2(a + (b - a) * u, (b - a) * du);
}
// Box-filter coverage of the band |d| < halfw by a pixel of half-width a (exact 1D overlap).
float woodEndgrain_cover(float d, float halfw, float a) {
    a = max(a, 1e-7);
    return clamp((min(d + halfw, a) - max(d - halfw, -a)) / (2. * a), 0., 1.);
}

// One ray population: hierarchical lattices n_m = 8·2^m (odd indices start at r_m·(.7..1.3)),
// lens-shaped sheets stacked along z. Returns the pixel-filtered mask (soft-edged for broad rays).
// dip (broad only) = smooth ring-dip weight 0..1: independent of the pixel and of the lens outline,
// zero at every z-cell wall and at the ray start, window wd = min(2.5·broadWidth, .9·broadSpacing),
// and the search covers ±2 cells (see the bounds note in the header) so it never switches.
float woodEndgrain_rays(float r, float theta, float z, float a, float push, WoodEndgrainSpec s,
                        bool broad, out float dip) {
    dip = 0.;
    float wid0 = broad ? s.broadWidth : s.rayWidth;
    if (wid0 <= 0. || s.rays <= 0.) return 0.;
    float rs = max(broad ? s.broadSpacing : s.raySpacing, 1e-4);
    float H = max(broad ? s.broadHeight : s.rayHeight, 1e-4);
    float pop = broad ? 1. : 0.;
    int span = broad ? 2 : 1;
    float ray = 0.;
    for (int mm = 0; mm < 14; mm++) {
        float m = float(mm);
        float nm = 8. * exp2(m);
        float rm = rs * nm / TAU;
        if (mm > 0 && r < .7 * rm) break;
        float u = theta / TAU * nm, cwr = TAU * r / nm;
        float i0 = floor(u);
        for (int di = -2; di <= 2; di++) {
            if (di < -span || di > span) continue;
            float i = i0 + float(di);
            if (mm > 0 && mod(i, 2.) < .5) continue;
            vec3 h = hash33(vec3(mod(i, nm) + .5, m * 7.3 + 1.1 + 31. * pop, s.seed + 11.7));
            if (broad && h.x < .2) continue;                // irregular broad-ray spacing
            float rstart = mm == 0 ? 0. : rm * (.7 + .6 * h.y);
            float startT = smoothstep(rstart, rstart + (broad ? .08 : .02), r);
            if (startT <= 0.) continue;
            // lens sheets stacked along the grain; the stack phase drifts with r so a ray is also
            // radially interrupted (broad rays only weakly: they cross many rings)
            float zeta = z / H + h.z * 17. + (broad ? .2 * sin(r * 25. + h.y * 30.) : .45 * sin(r * 400. + h.y * 30.));
            float jz = floor(zeta), fz = zeta - jz - .5;
            vec3 h2 = hash33(vec3(mod(i, nm) + .5, jz + .5, m + s.seed * 3.1 + 5.3 + 17. * pop));
            float uc = i + .5 + (h.y - .5) * .3 + (h2.z - .5) * .15;
            // rays are not perfectly radial: a slow tangential wander (a quartersawn face cuts
            // each broad sheet more than once -> separate silver-grain flecks)
            float wan = broad ? .0007 * sin(r * 70. + h.x * 40.) : .00008 * sin(r * 300. + h.x * 40.);
            float dt = (u - uc) * cwr + wan - push;
            if (broad) {
                float zw = .5 - .5 * cos(TAU * (fz + .5));
                float wd = max(min(2.5 * s.broadWidth, .9 * rs), 1e-5);
                dip = max(dip, (1. - smoothstep(0., wd, abs(dt))) * zw * startT * (.5 + .5 * h2.z));
            }
            float hh = broad ? .5 * (.6 + .35 * h2.x) : .5 * (.35 + .6 * h2.x);
            float cz = (h2.y - .5) * (1. - 2. * hh);
            float lz = 1. - (fz - cz) * (fz - cz) / (hh * hh);
            if (lz <= 0.) continue;
            float wid = wid0 * (broad ? .45 + .95 * h2.z * h2.z : .7 + .6 * h2.z) * sqrt(lz) * startT;
            float c = broad ? (1. - smoothstep(.3, 1., abs(dt) / (.5 * wid + a))) * min(1., wid / (2. * a))
                            : woodEndgrain_cover(dt, .5 * wid, a);
            ray = max(ray, c);
        }
    }
    return ray * s.rays;
}
// ---------------------------------------------------------------- core evaluation
// The maximum displacement is .448 pitch at ringVar=.8.
float annualRadius(float i,float seed,float variation){
    if(i==0.)return 0.;
    return i+clamp(variation,0.,.8)*(.82*(hash11(i+seed*13.17)-.5)
          +.3*(woodEndgrain_n1(i*.37+seed).x-.5));
}
float yearSlope(float lo,float hi,float x){
    float u=sat((x-lo)/(hi-lo));
    return 6.*u*(1.-u)/(hi-lo);
}
// full = false: ring coordinate + vessels + relief only (used by the distance field).
Endgrain oakSection(vec3 p, float px, WoodEndgrainSpec s, bool full, out vec2 wall) {
    wall=vec2(0.);
    float pitch = max(s.ringPitch, 1e-4);
    float sd = s.seed;
    float a = max(px, 1e-6) * .7;                       // pixel filter half-width

    // ---- pith axis (tilted + gently bent along the grain) and ring shape
    float z = p.z;
    vec2 ph = vec2(sd * 1.37 + .4, sd * 2.11 + 2.3);
    vec2 axis = s.axisTilt * z + s.axisBend * vec2(sin(z * 2.3 + ph.x), sin(z * 1.7 + ph.y));
    vec2 axisD = s.axisTilt + s.axisBend * vec2(2.3 * cos(z * 2.3 + ph.x), 1.7 * cos(z * 1.7 + ph.y));
    vec2 q = p.xy - axis;
    float r = length(q);
    vec2 dir = r > 1e-7 ? q / r : vec2(1, 0);
    vec3 so = vec3(sd * 3.17, sd * 1.93, sd * 2.71);
    vec3 sp = vec3(dir * 1.6, z * .6) + so;
    float lob = .65 * vnoise(sp) + .35 * vnoise(sp * 2.3 + 7.7) - .5;
    vec2 ed = vec2(cos(sd * 2.4 + 1.), sin(sd * 2.4 + 1.));
    float g = max(1. + s.eccentric * dot(dir, ed) + 2. * s.wobble * lob, .2);
    float theta = atan(dir.y, dir.x);
    // broad rays first: growth rings dip slightly (toward the pith) where they cross a broad ray
    float dipW = 0., rayB = 0.;
    if (s.broadWidth > 0. && s.rays > 0.) rayB = woodEndgrain_rays(r, theta, z, a, 0., s, true, dipW);
    float rEff = r * g + 2. * s.ringNoise * pitch * (vnoise(vec3(q / (pitch * 4.), z * 3.) + so.zxy) - .5)
               + s.rayDip * pitch * dipW;

    // Slow juvenile growth, release, then several lean years.
    float t=max(0.,rEff)/pitch;
    float climate=s.ringVar*(2.7*smoothstep(4.,11.,t)-3.8*smoothstep(12.,22.,t)
                   +3.5*smoothstep(23.,29.,t)-2.2*smoothstep(31.,38.,t));
    t+=climate;
    float k=floor(t);
    if(t<annualRadius(k,sd,s.ringVar)) k-=1.;
    else if(t>=annualRadius(k+1.,sd,s.ringVar))k+=1.;
    float inner=annualRadius(k,sd,s.ringVar);
    float span=annualRadius(k+1.,sd,s.ringVar)-inner;
    float f=(t-inner)/span;
    float W=pitch*span/(g*(1.+s.ringVar*(2.7*yearSlope(4.,11.,t-climate)-3.8*yearSlope(12.,22.,t-climate)
                +3.5*yearSlope(23.,29.,t-climate)-2.2*yearSlope(31.,38.,t-climate))));
    float rho=f*W;
    float rk = max((k + .5) * pitch, .5 * pitch);       // nominal ring radius (cell counts)

    // ---- earlywood (pore zone) width: absolute, varies along the ring and from year to year
    float ewN = vnoise(vec3(q / .02, k * 1.37 + sd));
    float ew = min(s.earlyWidth * (.6 + .8 * ewN), .55 * W);
    float tr = max(s.transition, 1e-5);
    float early = 1. - smoothstep(ew, ew + tr, rho);
    float lateStart = ew + .5 * tr;
    float lpos = clamp((rho - lateStart) / max(W - lateStart, 1e-5), 0., 1.);

    // ---- density ramp with abrupt (filtered) ring boundary
    float dens = mix(.25, .78, 1. - early) + .2 * smoothstep(.55, 1., lpos);
    float db = min(rho, W - rho);
    float bw = max(2. * a, .0004);
    float bmix = 1. - smoothstep(0., bw, db);
    dens = mix(dens, .615, bmix);
    float unres = smoothstep(.25 * W, W, 2. * a);       // rings below the pixel: mean density
    dens = mix(dens, .55, unres);
    float tone = (1. - early) * mix(.3, 1., smoothstep(0., 1., f));
    tone = mix(mix(tone, .5, bmix), .55, unres);

    float heart = 1. - smoothstep(s.heartRadius - .004, s.heartRadius + .004, rEff);

    // A clustered field of longitudinal tubes, independent of angular rows.
    float lum=0.,pit=0.,rim=0.,tyl=0.,vdep=0.;
    float nearM=1e3,nearDr=0.,nearDt=0.,nearRv=0.;
    float rv=s.vesselRadius;
    if(rv>0. && rho<ew+tr+3.*rv){
        float stepV=2.10*rv;
        vec2 site=q/stepV;
        float packet=vnoise(vec3(q*79.,k+sd));
        for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
            vec2 id=floor(site)+vec2(x,y);
            vec3 h=hash32(id+sd);
            vec2 delta=(site-id-.5-(h.xy-.5)*s.vesselJitter)*stepV;
            delta+=s.vesselWander*sin(z*vec2(87.,56.)+h.yz*TAU);
            float dr=dot(delta,dir),dt=dot(delta,vec2(-dir.y,dir.x));
            float rc=rho-dr;
            float spring=fallstep(.35*ew,ew+tr,rc);
            float size=rv*(.56+.65*h.z)*(.32+.68*spring);
            size=min(size,.94*min(rc,W-rc));
            if(size<.00002)continue;
            float alive=smoothstep(-.17,.13,s.vesselDensity*(.37+packet)*spring-hash12(id+12.2));
            float dv=length(vec2(dr*(.8+.39*h.y),dt+dr*(h.x-.5)*.59));
            dv*=.83+.34*vnoise(q*1390.);
            float c=fallstep(size-a,size+a,dv)*alive*min(1.,size/a);
            float fill=smoothstep(-.25,.24,s.tyloses*heart-hash12(id-8.1)+.27*(vnoise(p*293.)-.5));
            float depth=fallstep(.12*size,size,dv);
            if(c>lum){
                lum=c;tyl=fill;vdep=depth;
                wall=-delta/size*c*(1.-.85*fill)*smoothstep(.18,.86,dv/size);
            }
            pit=max(pit,depth*alive*(1.-.82*fill)*min(1.,size/rv));
            rim=max(rim,alive*woodEndgrain_cover(dv-size,.12*size,a));
            if(dv/size<nearM){nearM=dv/size;nearDr=dr;nearDt=dt;nearRv=size;}
        }
    }
    // ---- latewood: small vessels in oblique / dendritic flames
    float flame = 0., llum = 0., lpit = 0.;
    float rl0 = s.lateVessel;
    if (rl0 > 0. && s.flameDensity > 0. && rho > lateStart - 2. * rl0) {
        float nf = max(3., floor(TAU * rk / max(s.flameSpacing, 1e-4)));
        float uf = theta / TAU * nf, cwf = TAU * r / nf;
        float yr = rho - lateStart + .001*(vnoise(q*524.)-.5);
        for (int di = -1; di <= 1; di++) {
            float i = floor(uf) + float(di);
            vec3 h = hash33(vec3(mod(i, nf) + .5, k + 51.3, sd + 7.1));
            float ob = (h.x - .5) * 1.4;
            float hw = max(.5 * (.45 + .5 * h.y) * (1. - .5 * lpos) * step(.18, h.z) * cwf, 1e-6);
            float dc = (uf - (i + .5 + (h.z - .5) * .4)) * cwf - ob * yr
                     + .0007 * sin(yr * 900. + h.y * 20.) * lpos;
            flame = max(flame, 1. - smoothstep(.55 * hw, hw, abs(dc)));
        }
        float lc = 2.7 * rl0;
        float nl = max(3., floor(TAU * rk / lc)), cwl = TAU * r / nl;
        float ul = theta / TAU * nl + 1.25*vnoise(q*570.);
        float jl0 = floor(yr / lc);
        float fl = smoothstep(.2, .7, flame);
        for (int dj = -1; dj <= 1; dj++) {
            float j = jl0 + float(dj);
            if (j < 0.) continue;
            float ur = ul + .5 * mod(j, 2.);
            float i0 = floor(ur);
            for (int di = -1; di <= 1; di++) {
                float i = i0 + float(di);
                vec3 h = hash33(vec3(mod(i, nl) + .5, j * 1.71 + k * .13 + .5, sd + 3.3));
                if (h.y > s.flameDensity) continue;
                float rc = max(lateStart + (j + .5 + (h.x - .5) * .5) * lc, lateStart + rl0);
                float rvl = rl0 * (.6 + .6 * h.z) * mix(1., .55, lpos) * fl;
                rvl *= clamp((W - rc - rvl) / max(rvl, 1e-6), 0., 1.);
                if (rvl <= 0.) continue;
                float dt = (ur - (i + .5 + (h.x - .5) * .5)) * cwl;
                float dv = length(vec2(rho - rc, dt));
                llum = max(llum, clamp((rvl + a - dv) / (2. * a), 0., 1.));
                lpit = max(lpit, (1. - smoothstep(.25 * rvl, rvl, dv)) * rvl / max(rv, rl0));
            }
        }
        float visl = 1. - smoothstep(.6 * rl0, 1.6 * rl0, a);
        llum = mix(.22 * s.flameDensity * fl * (1. - early), llum, visl);
        lpit *= visl;
    }

    // ---- micro relief: latewood stands proud, pores are pits of bounded depth
    float hgt = s.proud * clamp((dens - .25) / .73, 0., 1.) - s.poreDepth * max(pit, .6 * lpit);

    Endgrain e;
    e.early = early; e.ring = k; e.phase = f; e.density = dens; e.ringWidth = W; e.radius = r; e.tone = tone;
    e.vessel = lum; e.latePore = llum; e.tylose = tyl; e.vesselRim = rim; e.vesselDepth = vdep;
    e.pore = max(lum * (1. - .7 * tyl), .8 * llum);
    e.flame = flame; e.heart = heart; e.height = hgt;
    e.ray = 0.; e.rayBroad = rayB; e.parenchyma = 0.; e.grain = .5;
    vec3 L = normalize(vec3(axisD, 1.));
    vec3 R = normalize(vec3(dir, 0.) - L * dot(vec3(dir, 0.), L));
    e.grainDir = L; e.radialDir = R; e.tangentDir = cross(L, R);
    e.color = vec3(.6, .45, .3);
    if (!full) return e;

    // ---- medullary rays: uniseriate population (broad rays were evaluated above), pushed
    // tangentially around the nearest earlywood vessel (rays bend around large pores)
    float ray = rayB;
    if (s.rays > 0.) {
        float push = 0.;
        if (nearRv > 0.) {
            push = sign(nearDt) * s.rayDeflect * nearRv * (1. - smoothstep(.5 * nearRv, 2.2 * nearRv, abs(nearDr)))
                 * (1. - smoothstep(nearRv, 3. * nearRv, abs(nearDt)));
        }
        float dummy;
        ray = max(ray, woodEndgrain_rays(r, theta, z, a, push, s, false, dummy));
        float clear = 1. - max(lum * (1. - tyl), llum);
        ray *= clear; rayB *= clear;
    }

    // ---- tangential parenchyma lines in the latewood (oak: apotracheal bands)
    float par = 0.;
    if (s.parenchyma > 0.) {
        float ps = .0011;
        float y = (rho - lateStart) / ps + .8 * vnoise(vec3(q / .004, k + sd));
        float d = (fract(y) - .5) * ps;
        par = s.parenchyma * woodEndgrain_cover(d, .00008, a) * smoothstep(.0, .15, lpos) * (1. - smoothstep(.85, 1., lpos));
    }

    // ---- fibre streaks (stretched along the grain), faded below the pixel
    float gr = .6 * vnoise(vec3(q / .0012, z / .04) + so) + .4 * vnoise(vec3(q / .0004, z / .012) + so.yzx);
    gr = mix(gr, .5, smoothstep(.0003, .0016, a));

    e.ray = ray; e.rayBroad = rayB; e.parenchyma = par; e.grain = gr;

    // ---- normal-independent colour suggestion (white-oak heartwood, end-grain cut)
    float rt = hash11(k * 1.31 + sd * 7.7);
    vec3 col = mix(vec3(.70, .55, .36), vec3(.55, .40, .24), clamp((dens - .25) / .73, 0., 1.));
    col *= mix(.94 + .1 * rt, 1., bmix) * (.92 + .16 * gr);
    col = mix(col, vec3(.80, .70, .52), .8 * (1. - heart));
    col = mix(col, vec3(.76, .62, .42), .5 * par);
    col = mix(col, vec3(.80, .66, .47), .85 * ray);
    col = mix(col, col * 1.12, .5 * rim);
    col = mix(col, vec3(.12, .08, .05), lum * (1. - tyl));
    col = mix(col, vec3(.55, .43, .28), lum * tyl);
    col = mix(col, vec3(.24, .16, .09), .85 * llum);
    e.color = col;
    return e;
}

Endgrain woodEndgrain_eval(vec3 p,float px,WoodEndgrainSpec s,bool full){
    vec2 wall;
    return oakSection(p,px,s,full,wall);
}
// ---------------------------------------------------------------- public API
// 3D volume. p in wood coordinates (z ~ stem axis, pith axis through the origin at z = 0),
// px = pixel footprint at p in world units (0 = unfiltered).
Endgrain woodEndgrainVolume(vec3 p, float px, WoodEndgrainSpec s) { return woodEndgrain_eval(p, px, s, true); }

// Micro-relief only (ring coordinate + vessels): cheaper, for distance fields.
float woodEndgrainHeight(vec3 p, float px, WoodEndgrainSpec s) { return woodEndgrain_eval(p, px, s, false).height; }
// Bounds of the relief: max |height| and Lipschitz constant of height (world units / world unit).
float woodEndgrainReliefMax(WoodEndgrainSpec s) { return max(s.proud, s.poreDepth) + 1e-5; }
float woodEndgrainReliefLip(WoodEndgrainSpec s) {
    float pits = s.vesselRadius > 0. ? 2.6 * s.poreDepth / s.vesselRadius : 0.;
    float base = pits + 1.5 * s.proud / .0004 + 1.1 * s.proud / max(s.transition, 1e-5);
    // ring dip at broad rays shifts the ring coordinate: |∇(dip·rayDip·pitch)| over the dip
    // window (tangential), the z-cell cosine window, the radial stack drift and the start ramp
    float dip = (s.rays > 0. && s.broadWidth > 0.)
        ? s.rayDip * s.ringPitch * (1.5 / max(min(2.5 * s.broadWidth, .9 * max(s.broadSpacing, 1e-4)), 1e-5)
                                    + PI / max(s.broadHeight, 1e-4) + 15.7 + 18.75)
        : 0.;
    return base * (1. + dip);
}

// Shading: orientation-aware albedo (sRGB) and roughness. n = surface normal in wood coordinates.
WoodEndgrainLook woodEndgrainLook(Endgrain e, vec3 n) {
    float endF = abs(dot(n, e.grainDir));
    float qF = abs(dot(n, e.tangentDir));   // quartersawn: the surface lies in a ray sheet
    float fF = abs(dot(n, e.radialDir));    // flatsawn: the rays are cut across
    vec3 w = pow(vec3(endF, qF, fF), vec3(4.));
    w /= max(w.x + w.y + w.z, 1e-5);
    float e2 = endF * endF;
    float rt = mix(.5,hash11(e.ring * 1.31),e2);
    float dd = clamp((e.density - .25) / .73, 0., 1.);
    // Tone per ring. End grain: light earlywood ramping into darker dense latewood, darkest at the
    // boundary. Side grain: latewood nearly uniform (a gradual ramp reads as fluting there).
    float tone = e.tone;
    vec3 cEnd = mix(vec3(.80, .64, .43), vec3(.62, .45, .27), tone);
    cEnd = mix(cEnd, vec3(.46, .31, .17), .7 * smoothstep(.86, 1., dd));
    vec3 cSide = mix(vec3(.70, .54, .35), vec3(.64, .47, .29), smoothstep(0., .3, dd));
    cSide = mix(cSide, vec3(.52, .36, .21), .55 * smoothstep(.86, 1., dd));
    vec3 col = mix(cSide, cEnd, e2);
    col *= (.95 + .08 * rt) * (.9 + .2 * e.grain);
    col = mix(col, vec3(.80, .70, .52), .8 * (1. - e.heart));
    col = mix(col, vec3(.78, .64, .44), .5 * e.parenchyma);
    col = mix(col, vec3(.74, .60, .41), .3 * e.flame * (1. - e.early) * endF);
    // Rays: pale ribbons on end grain; on quartersawn faces a satin fleck only a little lighter
    // than the wood (its sheen comes from woodEndgrainSheen); dark lens dashes on flatsawn faces.
    vec3 rayCol = w.x * vec3(.88, .76, .57) + w.y * mix(col, vec3(.84, .72, .53), .15) + w.z * vec3(.40, .27, .15);
    col = mix(col, rayCol, .3 * e.ray);
    col = mix(col, rayCol, .55 * e.rayBroad);
    col = mix(col, col * 1.2, .9 * e.vesselRim * endF);
    // Open vessels: dark brown lumen, deepest in the centre (depth shading); on side grain the
    // grooves are seen at a shallower angle and are less dark.
    vec3 lumEnd = mix(vec3(.26, .16, .085), vec3(.085, .05, .028), e.vesselDepth);
    vec3 lumCol = mix(vec3(.32, .22, .13), lumEnd, endF);
    col = mix(col, lumCol, e.vessel * (1. - e.tylose));
    col = mix(col, vec3(.56, .44, .29), e.vessel * e.tylose);
    col = mix(col, mix(vec3(.36, .25, .15), vec3(.20, .13, .07), endF), .85 * e.latePore);
    col *= mix(vec3(1.), vec3(.88, .81, .72), e2);       // end grain reads darker (open cell ends)
    float rough = mix(.42, .62, e2);
    rough -= .1 * e.rayBroad * w.y;                      // silver-grain flecks are satin
    rough = mix(rough, .85, e.vessel * (1. - e.tylose));
    rough = mix(rough, .3, e.vessel * e.tylose);
    return WoodEndgrainLook(col, rough);
}

// Satin sheen of broad-ray flecks on (near-)quartersawn faces. The ray cells run radially, so the
// highlight is an anisotropic Kajiya-Kay lobe around the radial direction: it slides along the
// fleck as the light/view move. Returns a factor for the key-light radiance (includes n·l).
// n, l, v in wood coordinates (unit).
float woodEndgrainSheen(Endgrain e, vec3 n, vec3 l, vec3 v) {
    float qF = abs(dot(n, e.tangentDir));
    vec3 h = l + v;
    float th = dot(e.radialDir, h) / max(length(h), 1e-5);
    float lobe = pow(sqrt(max(1. - th * th, 0.)), 80.);
    return e.rayBroad * qF * qF * lobe * max(dot(n, l), 0.);
}

// Draft-compatible 2D end-grain slice (z = 0) at the given ring pitch; spec overload.
Endgrain woodEndgrain(vec2 p, float ringPitch, float seed, WoodEndgrainSpec s) {
    s.ringPitch = ringPitch; s.seed = seed;
    return woodEndgrainVolume(vec3(p, 0.), .0008, s);
}
Endgrain woodEndgrain(vec2 p, float ringPitch, float seed) { return woodEndgrain(p, ringPitch, seed, woodEndgrainSpec()); }


// Inspection host. Dimensions in decimetres, stem runs along Z.
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode, uCamMode;
uniform float uOpen;
out vec4 fragColor;
const vec3 block=vec3(.249,.177,.100);
const float eased=.004;
float edgeRadius(vec3 p){
    float cut=vnoise(p*vec3(95.,95.,32.));
    float chip=smoothstep(.57,.94,vnoise(p*vec3(234.,234.,79.)));
    return .002+.0033*cut+.0022*chip+.00085*vnoise(p*785.);
}
float blockDist(vec3 p){
    float d=sdBox(p,block-eased)-eased;
    if(abs(d)>.009)return d;
    float b=edgeRadius(p);
    return sdBox(p,block-b)-b;
}
vec3 inspectOak(vec2 uv,float px,float clock){
    vec3 eye=normalize(vec3(.64,-.91,1.36));
    vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
    vec3 origin=eye*1.43;
    eye=normalize(origin-uv.x*right-(uv.y-.027)*up);
    if(uCamMode==1)origin+=vec3(.157,-.124,.079);
    float t=1.04;
    for(int i=0;i<65;i++){
        float d=blockDist(origin-eye*t);
        if(d<.000002||t>1.93)break;
        t+=.78*d;
    }
    vec3 p=origin-eye*t;
    float az=-1.56+1.21*cos(clock);
    float rise=.93+.41*sin(clock);
    if(uLightMode==2)rise=.395;
    if(uLightMode==3)az=1.31+.64*cos(clock);
    vec3 lamp=vec3(.55*cos(az),.55*sin(az),rise*.446);
    if(blockDist(p)>.00001){
        p=origin-eye*((origin.z+block.z)/eye.z);
        vec3 l=normalize(lamp-p);
        float shadow=1.,s=.0003;
        for(int i=0;i<32;i++){
            float d=blockDist(p+l*s);
            shadow=min(shadow,3.1*d/s);
            s+=max(.0001,d);
            if(shadow<.005||s>.85)break;
        }
        float dist=blockDist(p+vec3(0,0,eased));
        float occ=.22+.78*(1.-exp(-max(dist,0.)*28.));
        float textureVal=.77+.34*fbm(p.xy*13.)+.15*vnoise(p.xy*450.);
        return vec3(.064,.069,.076)*textureVal*occ*(.26+.73*l.z*smoothstep(.0,1.,shadow))*
            exp(-2.5*dot(uv,uv));
    }
    float fillet=edgeRadius(p);
    vec3 n=normalize(p-clamp(p,fillet-block,block-fillet));
    vec3 margins=block-abs(p);
    float edge=min(max(margins.x,margins.y),max(margins.z,min(margins.x,margins.y)));
    float wear=fallstep(.001,.009,edge+.003*(vnoise(p*600.)-.5));
    WoodEndgrainSpec spec=woodEndgrainSpec();
    spec.seed=2.71;
    spec.broadSpacing=.009;
    spec.broadWidth=.003;
    spec.broadHeight=.111;
    spec.ringPitch=.01785;
    spec.ringNoise=.395;
    spec.wobble=.068;
    spec.earlyWidth=.0064;
    spec.vesselRadius=.00114;
    spec.tyloses=.53;
    spec.vesselDensity=.95;
    spec.vesselWander=.00043;
    spec.vesselJitter=.94;
    spec.rayDip=.024;
    spec.axisTilt=vec2(.124,.103);
    vec3 w=p+vec3(.309,.162,0.);
    // Growth diverted to either side of a buried disturbance.
    vec2 d=w.xy-vec2(.248,.243)-w.z*spec.axisTilt;
    float bend=exp(-dot(d,d)*165.);
    w.xy+=bend*vec2(.018,.013);
    // Local deflection common to vessels, rays and annual boundaries.
    w.xy+=.005*vec2(fbm(w*vec3(24.,24.,6.)),fbm(w*vec3(29.,29.,8.)+21.))-.0025;
    float footprint=px*mix(1.3,1.,abs(n.z));
    vec2 wall;
    Endgrain e=oakSection(w,footprint,spec,true,wall);
    vec3 L=normalize(lamp-p),H=normalize(L+eye);
    float endCut=abs(dot(n,e.grainDir));
    vec2 q=w.xy-spec.axisTilt*w.z;
    float figure=fbm(vec3(q*37.,w.z*6.));
    float bundle=vnoise(vec3(q*364.,w.z*48.));
    float saw=vnoise(vec2(1250.*(p.y+.29*p.x),13.*p.x));
    float dust=vnoise(p*2300.);
    float torn=vnoise(vec3(q*1430.,w.z*165.));
    float strand=vnoise(vec3(q*753.,w.z*96.));
    float fibreLight=(torn-.5)*.147+(strand-.5)*.085;
    float radialCells=vnoise(vec2(atan(e.radialDir.y,e.radialDir.x)*520.,e.radius*113.));
    float spring=e.early*(.28+.72*bundle);
    vec3 col=mix(vec3(.65,.514,.382),vec3(.49,.367,.269),endCut);
    col*=.98+fibreLight*(1.-.69*endCut)+.29*(figure-.5)+.11*(bundle-.5)+.205*(e.grain-.5)+.11*(dust-.5)
        +.087*endCut*(saw-.5)+.074*(1.-endCut)*(vnoise(vec2(p.z*1120.+p.x*39.,p.y*22.+p.x*18.))-.5)+(.082*spring-.102*e.tone+.074*(hash11(e.ring*3.78)-.5))*(.43+.57*endCut)*(.4+.93*figure)
        +.121*e.flame*(.46+radialCells)-.254*e.latePore+.093*endCut*(radialCells-.5)+.067*e.parenchyma;
    float radial=abs(dot(n,e.tangentDir));
    col*=1.+e.rayBroad*mix(-.16,.135,radial)+(.15*bundle-.056)*e.ray;
    col*=1.-e.vessel*(.136+.128*endCut+(.117+.151*endCut)*e.vesselDepth)*(1.-.79*e.tylose)+.055*e.vesselRim;
    vec3 brush=noised(w*vec3(982.,982.,85.)).yzw*vec3(.066,.066,.023);
    vec3 slope=vec3(wall,0.)+brush+.06*(saw-.5)*endCut*vec3(.29,1.,0.);
    vec3 normal=normalize(n+slope-n*dot(slope,n));
    col*=1.+wear*(.11+.39*(torn-.5));
    // Rounded response to an extended source near the horizon.
    float nl=dot(normal,L);
    float direct=.5*(nl+sqrt(nl*nl+.036));
    float cavity=e.vessel*(1.-e.tylose);
    // Look down the view ray to the local relief depth. A ray that
    // leaves the lumen intercepts its near-surface wall instead.
    if(cavity>.035 && e.height<0.){
        vec3 below=w+eye*(e.height/max(dot(n,eye),.22));
        float floorHeight=woodEndgrainHeight(below,footprint,spec);
        float through=smoothstep(.08,.85,floorHeight/e.height);
        col*=1.+cavity*(.22-.38*through);
    }
    float lightWall=max(0.,dot(wall,L.xy));
    col*=1.-.16*cavity*(1.-direct)+.19*lightWall;
    float silver=dot(e.radialDir,H);
    float fleck=radial*radial*e.rayBroad*exp(-12.*silver*silver);
    col+=vec3(.059,.052,.046)*fleck*(.38+.96*strand);
    float specular=pow(max(0.,dot(normal,H)),28.)*.027*(1.-e.pore);
    float satin=woodEndgrainSheen(e,normal,L,eye);
    float alignment=dot(L,e.grainDir)-dot(eye,e.grainDir);
    float glint=exp(-alignment*alignment*26.)*direct*(1.-endCut);
    specular+=glint*(.006+.059*strand*strand)*(1.-e.pore);
    vec3 light=vec3(.235,.263,.304)+vec3(1.04,1.,.93)*direct+.235*max(0.,dot(normal,normalize(vec3(1.,.62,.85))));
    float bounce=.59+.41*(1.-exp(-26.*max(0.,p.z+block.z)));
    return bounce*(col*col*light+specular+.063*satin);
}
// Narkowicz ACES approximation, see THIRD_PARTY_NOTICES.md.
void main(){
    float px=(uCamMode==1?.234:.672)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    float clock=TAU*fract(uTime/3.);
    vec3 c=.25*(inspectOak(uv+px*vec2(.375,.125),px,clock)+inspectOak(uv-px*vec2(.375,.125),px,clock)
                +inspectOak(uv+px*vec2(-.125,.375),px,clock)+inspectOak(uv-px*vec2(-.125,.375),px,clock));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(max(c,vec3(0)),vec3(1./2.2)),1.);
}
