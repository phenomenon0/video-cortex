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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-09-frost
// =============================================================================
// 09 · frost — stellar dendrite snow crystal: hub, ridged arms, 60° branches
// =============================================================================
// Real structure. A stellar dendrite is ONE thin hexagonal ice crystal. It nucleates as a tiny
// hexagonal plate (the hub, often with concentric growth rings and six radial ribs); the six
// corners then outgrow the faces and become the primary arms. Each arm sprouts side branches
// that grow along the other a-axes, i.e. at exactly 60° to the arm (so every side branch is
// parallel to the neighbouring arm), and long side branches sprout tertiaries at 60° again.
// Branch length follows the growth history: the oldest branches near the hub are starved by
// their neighbours (competition), the youngest near the tip are short; the longest sit about
// mid-arm (or nearer the tip for fern-like crystals). Because all six arms see the same air,
// they are nearly identical; real crystals differ by a few percent. Growth fronts are faceted:
// every tip is a hexagon corner (120° included angle, faces at ±60° to the growth axis). The
// plate is thin (≈1 % of the diameter), thickest along the branch centre-lines (ridges) and
// thinning to the faceted edges; the crystal is clear ice that shows what lies behind it,
// glints where a facet mirrors the light, and turns white where rime or frost roughen it.
//
// Plan of one sector (arm k along +u; the model is evaluated in the half-wedge 0..30°):
//
//                 bisector 30°   /
//          tertiaries   \ \ \  /  ← nothing crosses the bisector (secondary length ≤ t − 2.4w)
//         0° and 120°  \_\_\_\/
//   hub ─┬────────────────────────────────◇  primary arm: tapered strip, 120° faceted tip
//  (hex) │   t0    t1    t2 ...  t(N−1)       secondaries: roots on the arm axis at t_j, 60°
//
// Section across a branch (plan → height):      ridge (crest = branch axis)
//                                                  /\          roof slope `ridgeSlope`
//            bevel `bevelSlope` from `edgeHeight` /  \  up to the plate height `plateHeight`
//                                             ___/    \___     at the facet edge
// Height H(x) = min(edgeHeight + bevelSlope·e, max over pieces(plateHeight + ridgeSlope·min(e_i, cap_i)))
// where e = distance to the outer edge (union), e_i = interior distance of piece i (convex polygon:
// exact, so the roofs are planar facets: two side faces + two tip faces per branch, a hip roof).
// cap_i = the piece's root half-width → a full ridge on every branch, but the hub plate is
// capped low (`hubPlate`) so its six ribs (the primary roofs running into the centre) and its
// concentric rims (`rims` hexagonal crests) stand out. Each arm ends in a small sectored hexagonal
// plate (`tipPlate`) crossed by the arm rib. Finally H ← min(H, H·(1 − thinning·min(r, 1))): the
// young outer growth is thinner than the hub. H is continuous everywhere: no steps.
//
// Coordinates and units. frostDendrite(p, radius, ...) takes p = plan position (world, the
// crystal's own frame) and returns WORLD units for d, edge, height. Internally x = p / radius
// (normalised: arm tip ≈ 1); every spec length is a FRACTION OF radius. Arm 0 lies along +x,
// arms every 60° counter-clockwise; heights are above the crystal's flat base (y = 0).
//
// Seam safety. The nearest arm k comes from atan, the side s from the sign of the in-sector
// angle. A point evaluates exactly three "half-arms": its own (k, s), the other half of its arm
// (k, −s) and the facing half of the neighbour (k+s, −s), plus the hub and the two arm cores.
// Every branch piece is clipped to its own half-wedge (y ≥ 0 and before the bisector), so each
// half-arm's pieces lie inside a known wedge and are ≥ r·sin(angle to that wedge) away. The nine
// half-arms not evaluated are ≥ r/2 away, so d = min(..., r/2): at every switch line (arm axis,
// bisector) the half-arm that drops out is exactly r/2 away → the field is continuous across all
// seams, including `asymmetry` > 0 (arms and sides then really differ). Within a half-arm all
// secondaries are parallel lines, so the branch cell is c = (u − v/tan60 − branchStart)/dt; the
// four cells floor(c)−1..floor(c)+2 are evaluated and the rest are bounded by their distance in c:
// B = (min(c−fl+2, fl+3−c) − ext)·dt/1.1547 with ext = the largest c-extent of a branch with its
// tertiaries (≤ 1.27 by construction, so B ≥ .63·dt). Roofs get the matching floor
// plateHeight − ridgeSlope·B, so H is continuous across cell switches too.
// Connectivity: every secondary root sits on the arm axis, every tertiary root on its secondary's
// axis, pieces are convex and are only clipped by half-planes that contain their root, and the
// lengths are limited so nothing reaches a bisector → no detached crystals (diag view proves it).
//
// Spec (FrostDendriteSpec). Lengths are fractions of radius.               default  range
//   armWidth       primary half-width at the hub                           .060   [.015, .08]
//   taper          tip / root width ratio for every branch (pointed blades) .32   [.1, 1]
//   branchCount    secondaries per side of an arm (integer)               6.     [0, 8]
//   branchStart    position of the first secondary root along the arm     .27    [.1, .5]
//   branchEnd      position of the last secondary root                    .86    [.5, .95]
//   branchWidth    secondary half-width (≤ .38·dt enforced)               .045   [.006, .06]
//   branchReach    longest secondary length                               .30    [0, .45]
//   envelope       0 longest mid-arm, 1 lengths grow toward the tip        .25    [0, 1]
//   competition    suppression of the near-hub secondaries                 .70    [0, 1]
//   tertiary       tertiary length amount (0 = none)                       .90    [0, 1]
//   tertiaryWidth  tertiary half-width (≤ .2·dt enforced)                  .020   [.003, .025]
//   variation      per-branch length/position variation, SAME in all arms  .35    [0, 1]
//   asymmetry      arm-to-arm and side-to-side deviation (0 = exact D6)   .06    [0, 1]
//   hubRadius      hub hexagon circumradius (corners on the arm axes)       .24    [0, .35]
//   hubPlate       hub plate roof cap (thin plate between ribs)            .010   [0, .05]
//   rims           concentric hexagonal growth rims on the hub (integer)  2.     [0, 4]
//   rimHeight      rim crest height above the hub plate                    .0050  [0, .01]
//   edgeHeight     thickness at the very edge                              .0008  [0, .01]
//   plateHeight    thickness where the roof facets start                   .0040  [≥ edgeHeight, .02]
//   ridgeSlope     roof facet slope (rise / run; .2 ≈ 11°)                 .20    [0, .8]
//   bevelSlope     edge bevel slope, should exceed ridgeSlope              .70    [ridgeSlope, 1.5]
//                  bevel band width = (plateHeight − edgeHeight)/(bevelSlope − ridgeSlope) = .0064
//   tipPlate       circumradius of the sectored hexagonal plate ending each arm (0 = point)
//                                                                          .085   [0, .2]
//   thinning       height falls by this fraction from the centre to r = radius .45 [0, 1]
//   seed           pattern seed (same for all six arms)                    0.
// Real dendrites are only ≈1 % of their diameter thick: with the defaults the arm crest is
// .004 + .2·.06 = .016·radius at the hub (0.8 % of the diameter), thinning to ≈.009 at the tips.
//   branches (argument) growth amount 0..1 scaling every secondary; 0 = hub + primary arms only.
//
// Result (FrostDendrite). Draft fields first (same meaning), then the additions.
//   d        signed plan distance to the crystal outline, world (negative inside)
//   axis     0..1 primary-arm mask (1 where the primary arm dominates)
//   value    radial coordinate |p|/radius
//   height   top-surface height above the base, world (valid where d ≤ 0)
//   edge     distance to the outer edge, world (= −d, positive inside)
//   arm      coordinate along the nearest primary arm, 0 hub .. ≈1 tip (normalised)
//   order    0 hub, 1 primary, 2 secondary, 3 tertiary (dominant roof piece)
//   ridge    0..1 crest mask (branch centre-lines, hub rims)
//   facet    0..1 sloped-facet mask (0 on the flat hub plate and on the bevel)
//   facetId  0 flat plate, 1 side face, 2 tip face, 3 edge bevel
//   bevel    0..1 edge-bevel mask
//   tangent  world-plan unit growth direction of the dominant branch (radial on the hub)
//   armId    0..5;  branchId  secondary index along the arm (−1 for hub / primary)
//   lip      Lipschitz bound of height (= max(ridgeSlope, bevelSlope) + thinning·hMax)
//
// Entry points
//   FrostDendrite frostDendrite(vec2 p, float radius, float branches)                 draft call, defaults
//   FrostDendrite frostDendrite(vec2 p, float radius, float branches, FrostDendriteSpec s)
//   float frostDendriteSolid(vec3 p, float radius, float branches, FrostDendriteSpec s, out FrostDendrite r)
//        conservative 3D distance of the crystal lying on y = 0 (flat base, roofed top).
//   float frostDendriteRime(vec2 p, float radius, FrostDendrite r, float amount)       rime coverage 0..1
//   float frostDendriteFresnel(float cosi, float eta)                                 exact dielectric
//   vec4  frostDendriteThrough(vec3 rd, vec3 n, float thickness, float ior)          view ray through the plate
//
// Numerical bounds. Plan pieces are max-of-half-plane convex polygons: exact inside, under-
// estimating outside (1-Lipschitz). Before thinning, height is Lipschitz max(ridgeSlope,
// bevelSlope) (min/max of such functions, floors included); the thinning factor g adds
// H·|grad g| ≤ thinning·hMax (hMax = plateHeight + ridgeSlope·max(armWidth, .05) + rimHeight bounds
// every positive H; negative H is left untouched). The solid uses (y − H)/sqrt(1 + lip²).
// Recommended STEP_SCALE .8. Far field (r > extent + .1) returns r − extent (conservative).
// Cost: hub + 2 arm cores + ≤ 3 half-arms × ≤ 4 secondaries × (1 + ≤ 6 tertiaries) bar pieces;
// half-arms and tertiary groups are skipped exactly when their bounding region is farther than
// the current distance, so typically ~10–20 bars per call.
//
// Changes from the draft. The draft folded the plane with floor(angle) (nearest-sector, no
// neighbour evaluation), drew uniform rectangular capsule bars with round ends and identical
// side branches, a "Y" twig per branch, a star-shaped hub, and returned only a plan distance
// that the scene extruded into a constant slab with vertical walls. Now: seam-safe half-arm
// evaluation, 60° secondaries with a growth envelope / competition / per-branch variation
// identical in all arms plus `asymmetry`, 60° tertiaries on both sides of long secondaries,
// pointed blades tapering to 120° faceted tips, sectored-plate arm tips, a hexagonal hub with rims
// and ribs, and a continuous ridged-roof height with bevelled edges that thins toward the tips.
// frostDendrite(p, radius, branches) keeps its signature and fields (d, axis,
// value); `branches` still scales side-branch growth with the trunks kept at 0.
//
// Known limitations. One crystal plane only (no capped columns, no 3D dendrites); the base is
// flat (real crystals carry ridges on both faces); branch collisions are prevented by length
// limits rather than simulated; the outline under-estimates distance at convex corners (slower
// marching near tips, never overshoot); rime is a shading mask, not geometry.
// =============================================================================

const float FROST_DENDRITE_S60 = .8660254;
const float FROST_DENDRITE_IT60 = .5773503;    // 1 / tan 60°
const float FROST_DENDRITE_CK = 1.1547005;     // |grad (u − v/tan60)|

struct FrostDendriteSpec {
    float armWidth, taper;
    float branchCount, branchStart, branchEnd, branchWidth, branchReach, envelope, competition;
    float tertiary, tertiaryWidth, variation, asymmetry;
    float hubRadius, hubPlate, rims, rimHeight;
    float edgeHeight, plateHeight, ridgeSlope, bevelSlope;
    float tipPlate, thinning;
    float seed;
};

FrostDendriteSpec frostDendriteSpec() {
    return FrostDendriteSpec(.060, .32,
                             6., .27, .86, .045, .30, .25, .70,
                             .90, .020, .35, .06,
                             .24, .010, 2., .0050,
                             .0008, .0040, .20, .70,
                             .085, .45,
                             0.);
}

struct FrostDendrite {
    float d; float axis; float value;
    float height, edge, arm, order, ridge, facet, facetId, bevel;
    vec2 tangent;
    float armId, branchId, lip;
};

// Draft helper, kept for existing callers: tapered capsule distance.
float frostSegment(vec2 q, vec2 a, vec2 b, float rootWidth, float tipWidth) {
    vec2 ab = b - a;
    float t = sat(dot(q - a, ab) / dot(ab, ab));
    return length(q - a - ab * t) - mix(rootWidth, tipWidth, t);
}

// Running state of one evaluation: union distance, dominant roof and its piece data.
struct FrostDendriteAcc {
    float d, roof, order, crest, id, cap, e, kind, prim;
    vec2 dir;
};

float frostDendrite_hash(float a, float b) { return hash12(vec2(a * 1.618 + 7.1, b * 3.31 + 1.3)); }

// Exact hexagon (inradius ri, corners on the x axis).
float frostDendrite_hex(vec2 p, float ri) {
    const vec3 k = vec3(-.8660254, .5, .5773503);
    p = abs(p);
    p -= 2. * min(dot(k.xy, p), 0.) * k.xy;
    p -= vec2(clamp(p.x, -k.z * ri, k.z * ri), ri);
    return length(p) * sign(p.y);
}

// Tapered bar from a along dir (unit), length len, half-widths w0 → w1, ended by a hexagon-corner
// tip (faces at ±60° to the axis, 120° included) and cut flat at the root.
// Returns (distance bound, active face: 0 side 1 tip 2 root, |v| = offset from the axis).
vec3 frostDendrite_bar(vec2 q, vec2 a, vec2 dir, float len, float w0, float w1) {
    vec2 r = q - a;
    float u = dot(r, dir), v = abs(dir.x * r.y - dir.y * r.x);
    float k = (w0 - w1) / max(len, 1e-4);
    float side = (v - w0 + k * u) / sqrt(1. + k * k);
    float tip = FROST_DENDRITE_S60 * (u - len) + .5 * v;
    float root = -u;
    float kind = side >= max(tip, root) ? 0. : (tip >= root ? 1. : 2.);
    return vec3(max(side, max(tip, root)), kind, v);
}

void frostDendrite_put(inout FrostDendriteAcc A, vec3 b, float cap, float order, vec2 wdir, float id, FrostDendriteSpec s) {
    A.d = min(A.d, b.x);
    float e = -b.x;
    float roof = s.plateHeight + s.ridgeSlope * min(e, cap);
    if (roof > A.roof) { A.roof = roof; A.order = order; A.dir = wdir; A.crest = b.z; A.id = id; A.cap = cap; A.e = e; A.kind = b.y; }
}

// Region / cell bound: nothing unevaluated is closer than `bnd`.
void frostDendrite_bound(inout FrostDendriteAcc A, float bnd, FrostDendriteSpec s) {
    A.d = min(A.d, bnd);
    A.roof = max(A.roof, s.plateHeight - s.ridgeSlope * bnd);
}

// Primary arm core (symmetric about its axis). q in the arm frame.
void frostDendrite_core(inout FrostDendriteAcc A, vec2 q, float armId, float ang, FrostDendriteSpec s) {
    float alen = 1. - .1 * sat(s.asymmetry) * frostDendrite_hash(armId, 9. + s.seed);
    vec2 wdir = vec2(cos(ang), sin(ang));
    // the core starts one half-width behind the centre so the six ribs meet in a peak, not a pit
    vec3 b = frostDendrite_bar(vec2(q.x, abs(q.y)), vec2(-s.armWidth, 0.), vec2(1, 0), alen + s.armWidth, s.armWidth, s.armWidth * s.taper);
    A.prim = min(A.prim, b.x);
    frostDendrite_put(A, b, s.armWidth, 1., wdir, -1., s);
    // sectored-plate tip: a small hexagon whose outer corner is the arm tip; low roof, the arm
    // crest runs through it as its rib (tipPlate = 0 leaves a plain faceted point)
    if (s.tipPlate > 0.) {
        float tr = min(s.tipPlate, .2);
        float dt = frostDendrite_hex(q - vec2(alen - tr, 0.), tr * FROST_DENDRITE_S60);
        frostDendrite_put(A, vec3(dt, 0., 1.), .25 * tr, 1., wdir, -1., s);
    }
}

// The microscope specimen uses a separate growth history. Library calls
// retain the default profile unless the host explicitly selects it.
bool fernSpecimen=false;
// One half-arm: the side branches of arm `armId` on side `side`, q folded so that half has q.y ≥ 0.
// rd = distance from the point to this half-arm's wedge (0 for the point's own half).
void frostDendrite_half(inout FrostDendriteAcc A, vec2 q, float armId, float side, float ang, float rd,
                        float branches, FrostDendriteSpec s) {
    float N = clamp(floor(s.branchCount + .5), 0., 8.);
    float grow = sat(branches);
    if (N < .5 || grow <= 0. || s.branchReach <= 0.) return;
    float span = max(s.branchEnd - s.branchStart, 1e-3);
    float dt = span / max(N - 1., 1.);
    float var = sat(s.variation), asy = sat(s.asymmetry);
    float jit = .25 * var, ajit = .2 * asy;                         // position jitter, fraction of dt (peak-to-peak)
    float bw = min(s.branchWidth, .38 * dt), tw = min(s.tertiaryWidth, .2 * dt);
    float ext = .5 * (jit + ajit) + .48 + FROST_DENDRITE_CK * max(bw, tw) / dt;
    float c = (q.x - FROST_DENDRITE_IT60 * q.y - s.branchStart) / dt;
    float fl = floor(c);
    frostDendrite_bound(A, max(rd, (min(c - fl + 2., fl + 3. - c) - ext) * dt / FROST_DENDRITE_CK), s);

    mat2 toW = mat2(cos(ang), sin(ang), -sin(ang), cos(ang));
    const vec2 bis = vec2(-.5, .8660254);
    const vec2 dS = vec2(.5, .8660254), dO = vec2(1., 0.), dI = vec2(-.5, .8660254);
    float clip = max(-q.y, dot(q, bis));
    vec2 wS = toW * vec2(dS.x, side * dS.y), wO = toW * dO, wI = toW * vec2(dI.x, side * dI.y);
    float sideId = armId * 2. + (side > 0. ? 1. : 0.);
    for (int m = -1; m <= 2; m++) {
        float j = fl + float(m);
        if (j < 0. || j > N - 1.) continue;
        float h1 = frostDendrite_hash(j, 1. + s.seed), h2 = frostDendrite_hash(j, 2. + s.seed);
        float ha = frostDendrite_hash(j + 13. * sideId, 3. + s.seed), hb = frostDendrite_hash(j + 13. * sideId, 4. + s.seed);
        float t = s.branchStart + (j + jit * (h1 - .5) + ajit * (ha - .5)) * dt;
        float sp = N > 1.5 ? j / (N - 1.) : .5;
        float envMid = sin(PI * clamp(.12 + .8 * sp, 0., 1.));
        float envTip = .35 + .65 * sp;
        float env = mix(envMid, envTip, sat(s.envelope)) * (1. - .35 * smoothstep(.8, 1., sp));
        env *= mix(1., smoothstep(-.1, .5, sp), sat(s.competition));
        float len = s.branchReach * grow * env * (1. + var * (h2 - .5)) * (1. + .6 * asy * (hb - .5));
        len = min(len, max(t - 2.4 * bw, 0.));                      // never reaches the bisector
        if (len < 1e-3) continue;
        float w0 = bw * clamp(len / .1, .45, 1.), w1 = w0 * s.taper;
        vec2 a = vec2(t, 0.);
        vec3 b = frostDendrite_bar(q, a, dS, len, w0, w1);
        b.x = max(b.x, clip);
        frostDendrite_put(A, b, w0, 2., wS, j, s);

        // tertiaries on both faces of a long secondary: 0° (outer, toward the tip) and 120° (inner)
        if (s.tertiary <= 0. || len < .06) continue;
        float reachT = .48 * dt;
        // Compute the actual nearest parallel neighbour, including growth jitter.
        // Reserve half the spacing less the projected half-width and a clear gap.
        if(fernSpecimen){
            float spacing=dt;
            for(int z=-1;z<=1;z+=2){
                float other=j+float(z);
                if(other<0. || other>=N)continue;
                float sharedShift=jit*(frostDendrite_hash(other,1.+s.seed)-.5);
                float localShift=ajit*(frostDendrite_hash(other+13.*sideId,3.+s.seed)-.5);
                spacing=min(spacing,abs(t-(s.branchStart+(other+sharedShift+localShift)*dt)));
            }
            reachT=min(reachT,.5*spacing-1.155*tw-.004);
        }
        vec2 r = q - a;
        float bd = length(r - dS * clamp(dot(r, dS), 0., len)) - (reachT + tw + w0);
        if (bd >= A.d) continue;                                    // exact skip: nothing here is closer
        for (int n = 0; n < 6; n++) {
            if(!fernSpecimen && n>=3)break;
            float s2 = len * (.3 + .22 * float(n));
            if(fernSpecimen){
                // Deposition pulses separated along the axis, suppressed near a crowded root.
                s2=.064+float(n)*.063+.021*(frostDendrite_hash(j*9.+float(n),s.seed)-.5);
            }
            if (s2 > len - .035) break;
            vec2 ra = a + dS * s2;
            float wAt = mix(w0, w1, s2 / len);
            float hT = frostDendrite_hash(j * 7. + float(n), 5. + s.seed);
            float hA = frostDendrite_hash(j * 7. + float(n) + 31. * sideId, 6. + s.seed);
            float tl = s.tertiary * min(reachT, .7 * (len - s2) + .015) * (1. + var * (hT - .5)) * (1. + .5 * asy * (hA - .5));
            if(fernSpecimen){
                tl=reachT*s.tertiary*(.58+.42*hT)*(.85+.15*hA)*smoothstep(.024,.095,len-s2);
            }
            float lo = min(tl, reachT);
            if (lo > wAt + .004) {
                float ww = tw * clamp(lo / (fernSpecimen ? .04 : .05), .5, 1.);
                vec3 bt = frostDendrite_bar(q, ra, dO, lo, ww, ww * s.taper);
                bt.x = max(bt.x, clip);
                frostDendrite_put(A, bt, ww, 3., wO, j, s);
            }
            float li = min((fernSpecimen ? .79+.21*hA : .85) * tl, .5 * (t - s2) - 1.5 * tw);       // 120° ones never reach the bisector
            if (li > wAt + .004) {
                float ww = tw * clamp(li / (fernSpecimen ? .04 : .05), .5, 1.);
                vec3 bt = frostDendrite_bar(q, ra, dI, li, ww, ww * s.taper);
                bt.x = max(bt.x, clip);
                frostDendrite_put(A, bt, ww, 3., wI, j, s);
            }
        }
    }
}

FrostDendrite frostDendrite(vec2 p, float radius, float branches, FrostDendriteSpec s) {
    float R = max(radius, 1e-4);
    vec2 x = p / R;
    float r = length(x);
    float thin = sat(s.thinning);
    float hMax = s.plateHeight + s.ridgeSlope * max(s.armWidth, .05) + s.rimHeight;   // ≥ any positive H
    float lip = max(s.ridgeSlope, s.bevelSlope) + thin * hMax;      // + |H·grad g| of the radial thinning
    FrostDendrite o;
    o.value = r; o.lip = lip;
    float extent = max(1.02, s.branchEnd + .3 * (s.branchEnd - s.branchStart) + 1.6 * s.branchReach + .06);
    if (r > extent + .1) {                                          // conservative far field
        float d = r - extent;
        o.d = d * R; o.edge = -o.d; o.axis = 0.;
        o.height = (s.edgeHeight - s.bevelSlope * d) * R;
        o.arm = 0.; o.order = 0.; o.ridge = 0.; o.facet = 0.; o.facetId = 3.; o.bevel = 1.;
        o.tangent = r > 0. ? x / r : vec2(1, 0); o.armId = 0.; o.branchId = -1.;
        return o;
    }
    float ang = r > 0. ? atan(x.y, x.x) : 0.;
    float kf = floor(ang / (PI / 3.) + .5);
    float phi = ang - kf * (PI / 3.);
    float side = phi >= 0. ? 1. : -1.;
    float k = mod(kf + 6., 6.), kn = mod(kf + side + 6., 6.);
    float angK = kf * (PI / 3.), angN = (kf + side) * (PI / 3.);
    vec2 qa = rot2(-angK) * x, qn = rot2(-angN) * x;

    FrostDendriteAcc A = FrostDendriteAcc(1e5, -1e5, 0., 1., -1., 0., 0., 0., 1e5, vec2(1, 0));
    // hub: hexagonal plate, low roof, concentric rims
    float hubIn = s.hubRadius * FROST_DENDRITE_S60;
    float dh = frostDendrite_hex(x, hubIn);
    frostDendrite_put(A, vec3(dh, 0., 1.), s.hubPlate, 0., r > 1e-6 ? x / r : vec2(1, 0), -1., s);
    float nR = clamp(floor(s.rims + .5), 0., 4.);
    for (int i = 1; i <= 4; i++) {
        if (float(i) > nR) break;
        float dr = abs(frostDendrite_hex(x, hubIn * float(i) / (nR + 1.)));
        float rim = min(s.plateHeight + s.ridgeSlope * s.hubPlate + s.rimHeight - s.ridgeSlope * dr,
                        s.plateHeight + s.ridgeSlope * max(-dh, 0.));
        if (rim > A.roof) { A.roof = rim; A.order = 0.; A.crest = dr; A.cap = .03; A.e = 0.; A.kind = 0.; A.id = -1.; }
    }
    // primary cores of the own and the neighbouring arm
    frostDendrite_core(A, qa, k, angK, s);
    frostDendrite_core(A, qn, kn, angN, s);
    // three half-arms; the rest are ≥ r/2 away
    frostDendrite_half(A, vec2(qa.x, side * qa.y), k, side, angK, 0., branches, s);
    float rdO = r * sin(abs(phi)), rdN = r * sin(PI / 6. - abs(phi));
    if (rdO < A.d) frostDendrite_half(A, vec2(qa.x, -side * qa.y), k, -side, angK, rdO, branches, s);
    if (rdN < A.d) frostDendrite_half(A, vec2(qn.x, -side * qn.y), kn, -side, angN, rdN, branches, s);
    frostDendrite_bound(A, .5 * r, s);

    float e = -A.d;
    float hb = s.edgeHeight + s.bevelSlope * e;
    float H = min(hb, A.roof);
    // radial thinning: the oldest (hub) parts are thickest, tips 1 − thinning as thick;
    // applied to the positive part only so the bound stays lip + thinning·hMax
    H = min(H, H * (1. - thin * min(r, 1.)));
    o.d = A.d * R;
    o.edge = e * R;
    o.height = H * R;
    o.axis = 1. - smoothstep(.016, .044, A.prim - A.d);
    o.arm = max(qa.x, 0.);
    o.order = A.order;
    // bevel = where the bevel term limits H, restricted to its geometric band next to the edge
    // (a flat plate with bevelSlope ≤ ridgeSlope has no band, only its outline)
    float band = min(.02, max(s.plateHeight - s.edgeHeight, 0.) / max(s.bevelSlope - s.ridgeSlope, .05)) + .002;
    o.bevel = smoothstep(-.0008, .0008, A.roof - hb) * fallstep(band, 1.5 * band, e);
    o.facet = (1. - o.bevel) * smoothstep(0., .003, A.cap - A.e);
    o.facetId = o.bevel > .5 ? 3. : (A.cap - A.e <= 0. ? 0. : (A.kind > .5 ? 2. : 1.));
    o.ridge = (1. - o.bevel) * fallstep(.06, .18, A.crest / max(A.cap, 1e-4));    // crest line, ~1/8 of the half-width
    o.tangent = A.dir;
    o.armId = k;
    o.branchId = A.order >= 2. ? A.id : -1.;
    return o;
}

FrostDendrite frostDendrite(vec2 p, float radius, float branches) {
    return frostDendrite(p, radius, branches, frostDendriteSpec());
}

// Conservative 3D distance: crystal with a flat base on y = 0 and the roofed top y = height.
float frostDendriteSolid(vec3 p, float radius, float branches, FrostDendriteSpec s, out FrostDendrite r) {
    r = frostDendrite(p.xz, radius, branches, s);
    return max(max(r.d, -p.y), (p.y - r.height) / sqrt(1. + r.lip * r.lip));
}

// Rime: frozen cloud droplets collect on the exposed growth fronts (tips, outer edges) first.
// Returns a stable 0..1 coverage (droplet spots) for shading; amount 0 → 0.
float frostDendriteRime(vec2 p, float radius, FrostDendrite r, float amount) {
    if (amount <= 0.) return 0.;
    vec2 x = p / max(radius, 1e-4);
    float exposed = fallstep(0., .02, r.edge / max(radius, 1e-4)) * .6 + .4 * smoothstep(.3, 1., r.value);
    float n = vnoise(x * 190.) * .65 + .35 * vnoise(x * 61. + 4.);
    float spots = smoothstep(.74 - .3 * sat(amount), .86 - .2 * sat(amount), n);
    return sat(spots * (.3 + .7 * exposed) * min(1., 2.5 * amount) + .15 * amount * exposed);
}

// Exact unpolarised dielectric Fresnel reflectance; eta = n_transmitted / n_incident.
float frostDendriteFresnel(float cosi, float eta) {
    float c = clamp(cosi, 0., 1.);
    float g2 = eta * eta - 1. + c * c;
    if (g2 <= 0.) return 1.;
    float g = sqrt(g2);
    float a = (g - c) / max(g + c, 1e-5);
    float b = (c * (g + c) - 1.) / (c * (g - c) + 1.);
    return sat(.5 * a * a * (1. + b * b));
}

// View ray through the plate: refract into the top facet (normal n), cross `thickness` (world)
// to the flat base, refract out downward. Returns (exit direction, path length in ice); if the
// base totally reflects, the ray goes back up and leaves through the top: w < 0 flags that.
vec4 frostDendriteThrough(vec3 rd, vec3 n, float thickness, float ior) {
    float eta = max(ior, 1.0001);
    vec3 t1 = refract(rd, n, 1. / eta);
    if (dot(t1, t1) < 1e-6) return vec4(reflect(rd, n), 0.);
    float path = max(thickness, 0.) / max(-t1.y, .25);
    vec3 t2 = refract(t1, vec3(0, 1, 0), eta);
    if (dot(t2, t2) < 1e-6) {
        vec3 up = reflect(t1, vec3(0, 1, 0));
        vec3 t3 = refract(up, -n, eta);
        if (dot(t3, t3) < 1e-6) t3 = reflect(up, -n);
        return vec4(normalize(t3), -2. * path - 1e-5);
    }
    return vec4(normalize(t2), path);
}

// Dark-field microscopy. Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
vec3 film(vec3 x){
    return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));
}
float bell(vec2 v,float k){return exp(-dot(v,v)*k);}
// Small condensate lenses. Keep each rim inside its own jittered cell.
float beads(vec2 p,vec2 L,float blur){
    vec2 id=floor(p);
    vec3 rnd=hash32(id);
    vec2 v=p-id-.5-(rnd.xy-.5)*.49;
    float rad=.028+.18*rnd.z*rnd.z;
    float d=length(v);
    float ring=exp(-abs(d-.82*rad)/blur);
    float lens=bell(v+.42*L*rad,1./(.09*rad*rad+blur*blur));
    return (.34*ring+lens)*smoothstep(.23,.95,rnd.z)*fallstep(.213,.252,d);
}
// Broad trough between the thickened perimeter and spine of each growing face.
float relief(FrostDendrite r){
    float channel=exp(-abs(r.edge-.009)*280.);
    return r.height-.00056*channel*(1.-.70*r.ridge);
}
float samplePlate(vec2 p,FrostDendriteSpec s){
    return relief(frostDendrite(rot2(-.112)*p,1.,1.,s));
}
void main(){
    fernSpecimen=true;
    float phase=TAU*fract(uTime/3.)+1.2;
    vec2 L=vec2(cos(phase),sin(phase));
    float px=max(2.73/uResolution.x,2.13/uResolution.y);
    if(uCamMode==1)px*=.387;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.30,.093);
    FrostDendriteSpec s=frostDendriteSpec();
    s.armWidth=.044;s.branchCount=5.;s.branchStart=.237;s.branchEnd=.818;
    s.branchWidth=.023;s.branchReach=.407;s.tertiaryWidth=.012;
    s.competition=.25;s.asymmetry=.29;s.variation=.55;s.seed=4.;
    s.tipPlate=.046;s.hubRadius=.201;s.rims=2.;s.rimHeight=.0048;s.taper=.39;s.tertiary=1.;s.plateHeight=.0026;
    FrostDendrite r=frostDendrite(rot2(-.112)*p,1.,1.,s);
    float f=fbm(3.*p+4.);
    vec3 blue=vec3(.24,.62,1.);
    vec3 bg=vec3(.007,.015,.033)+blue*(.012+.108*bell(p-vec2(-.87,.65),1.55))*(.4+f);
    bg*=1.-.44*smoothstep(.55,1.8,length(p));
    float dew=beads(rot2(.73)*p*27.,L,.042)+.36*beads(p*71.,L,.086);
    bg+=vec3(.45,.78,1.)*dew*(.03+.55*smoothstep(.41,.75,fbm(5.*p)))*smoothstep(.04,.35,r.d);
    float h=r.height;

    vec3 col=bg*(1.-.25*exp(-max(r.d,0.)*79.));
    if(r.d<px){
        vec2 stepX=vec2(px*.68+.0006,0.);
        vec2 slope=vec2(samplePlate(p-stepX,s)-samplePlate(p+stepX,s),
                        samplePlate(p-stepX.yx,s)-samplePlate(p+stepX.yx,s))/(2.*stepX.x);
        float rim=frostDendriteRime(p,1.,r,.68);
        slope+=.016*noised(rot2(.6)*p*77.).yz+.10*rim*noised(rot2(.3)*p*221.).yz;
        vec3 n=normalize(vec3(slope.x,1.,slope.y));
        vec4 ray=frostDendriteThrough(vec3(0,-1,0),n,h,1.31);
        float fr=frostDendriteFresnel(n.y,1.31);
        vec2 refl=2.*n.y*n.xz;
        // A finite field stop makes the illumination vary across large facets.
        vec2 field=refl+.28*p;
        float key=bell(field-L*(uLightMode==2?.91:.49),13.);
        float fill=bell(field+.58*L,8.);
        float edge=exp(-max(0.,r.edge)*330.);
        vec3 ice=bg+vec3(.44,.76,1.)*(.006+.06*rim+.018*r.ridge+.16*edge);
        ice+=fr*(vec3(1.,.94,.8)*94.*key+blue*30.*fill);
        ice+=vec3(.56,.88,1.)*(uLightMode==3?2.2:1.)*(.22*smoothstep(.080,.25,length(ray.xz))+.08*bell(ray.xz+.083*L,410.));
        float lip=exp(-abs(r.edge-.004)/(.00065+px*.44));
        ice+=vec3(.7,.94,1.)*lip*(.3+.55*rim);
        float spine=pow(r.ridge,3.)*smoothstep(.003,.008,r.edge);
        ice+=vec3(.63,.85,1.)*spine*(.11+.43*rim);
        // Rough deposits break up the strip reflection into small glints.
        ice+=vec3(1.,.96,.87)*bell(field-.65*L,64.)*rim*2.6;
        col=mix(col,ice,fallstep(-.65*px,.65*px,r.d));
    }
    col=film(col);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
