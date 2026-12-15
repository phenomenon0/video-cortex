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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-14-wax
// =============================================================================
// 14 · wax — a burning pillar candle: melt pool, eroded rim, spouts, drips, puddle
// =============================================================================
// Real structure. A pillar candle burns down from the centre: the flame melts a
// pool of clear liquid wax around the wick, the pool sinks as wax is consumed and
// leaves a thin, slightly inward-curled rim wall that stands up unevenly (higher
// where the flame reached it less). Where the rim wall melts through it opens a
// channel (spout) inside a slumped shoulder; liquid wax spills over the outer
// lip and runs down the side.
// Each flow is a sessile bead wetting the candle (contact angle < 90°, a fillet
// at the contact line): thin and fast just below the lip, thickening as it cools
// and slows, freezing into a bulbous terminal bead (teardrop). Later flows from
// the same spout run over the frozen earlier ones and stop at different heights
// (stacked lobes). Flows that reach the base spread on the holder into a flat
// puddle with a rounded, lobate edge; each later flow adds a layer with its own
// front. The wick is a curled, charred cotton braid with a glowing carbon tip.
// Paraffin is a strongly scattering, weakly absorbing solid: thin parts (rim
// wall, drip edges, puddle rim) glow warm when lit from behind or from the flame
// inside the crater; the liquid pool is clear and mirror-glossy.
//
// Section through a spout (spout frame: x outward, y up; R = radius):
//
//          wick  flame                     spout seen from outside (rim wall):
//            )  (                           yRim ─╮                ╭─ rim top (rounded,
//            │ curl                                 ╲__        __╱     curls inward)
//   rim  ╭╮  │        overflow sheet─╮                    ╲    ╱  shoulder: wide Gaussian dip
//   wall ││≈≈│≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈≈╲  ← lowered lip yN < yP  ╰──╯  channel: narrow Gaussian to yN
//        ││  ≈ liquid surface yP (+ meniscus up the wall and the wick)
//        ││  liquid pool     │  │ ║  track: thin bead (cap height h, half-width a)
//        │╰──── bowl floor ──╯  │ ║  axis buried ρ−h below the wall, ρ=(a²+h²)/2h
//        │                      │ ║
//        │      solid wax       │ ●  terminal bead (teardrop, ρE)
//        │                      │ ║  (later passes ride on earlier ones: x += Σh)
//   ═════╧══════════════════════╧═╩════ puddle: Σ lobes, cap profile, fronts
//        y = 0 (candle base = support plane)
//
// Coordinates: candle-local, y up, origin at the centre of the candle base, the
// support plane is y = 0. World units are whatever the caller uses for `radius`
// (R) and `height` (H); most spec lengths are in units of R (scale-free).
//
// Time: `run` ∈ [0, 1] is a burn-time coordinate. run = 0: a new candle (flat top,
// slightly rounded factory edge, fresh straight wick, unlit, no pool, no drips).
// As run grows: the pool forms and widens to the wall (run ≈ .3), sinks by
// burn·R·run, the rim rises above it, spouts open one after another (run ≈ .26 ..
// .78), each spout releases up to `passes` flows that lengthen, freeze and stack,
// flows that reach the base spread into the puddle. Everything is continuous in
// run (no popping), and run = 1 is the documented maximum.
//
// Spec (WaxRunoffSpec) — lengths in R units unless stated. 0 turns a feature off.
//                                                                     default
//   burn        pool level drop at run = 1                 [0, 2]      .9
//   poolDepth   liquid depth over the bowl floor           [0, .4]     .16
//   wall        rim wall thickness                         [.03, .3]   .07
//   wallVar     wall thickness variation (fraction)        [0, .8]     .6
//   rise        rim height above the pool                  [0, .8]     .36
//   riseVar     rim height variation round the rim         [0, 1]      .7
//   curl        inward curl of the rim top (fraction of wall) [0, 1]   .35
//   spouts      number of spouts (≤ 6, fractional = off)   [0, 6]      5
//   passes      flows per spout (≤ 3)                      [0, 3]      3
//   reach       flow length scale (fraction of H)          [0, 1.5]    1
//   width       track half-width                           [0, .15]    .09
//   thick       track cap height                           [0, .1]     .08
//   bead        terminal bead radius                       [0, .2]     .15
//   meander     lateral meander amplitude                  [0, .15]    .05
//   puddle      puddle spread factor                       [0, 2]      1.1
//   puddleThick puddle layer thickness                     [0, .1]     .045
//   wick        wick length above the pool                 [0, .8]     .34
//   wickCurl    wick bend (radians at the tip)             [0, 1.5]    .9
//   flame       flame height (0 = unlit)                   [0, 2]      1.0
//   extinction  translucency extinction per R, rgb         > 0         (5, 9, 18)
//   seed        variation seed                             any         0
// (The hero uses R = .36, H = 1.15: read 1 unit ≈ 10 cm, a 7 cm pillar, 6.5 mm wide
// drips, a 1 mm wick, a 3.6 cm flame.)
//
// Result (WaxRunoff). Draft fields keep their meaning:
//   d        distance to the whole candle (solid wax ∪ liquid ∪ wick), world units
//   drip     drip relief height at p (world units, 0 off the flows)
//   pool     1 on the liquid melt pool
//   age      freshness layer: 0 molten / freshest flow .. 1 original body wax
// Appended:
//   solid, liquid, wickD   component distances (solid includes drips + puddle)
//   rim      1 on the rim wall above the pool;  wick  1 on the wick
//   wickT    0 at the pool surface .. 1 at the wick tip (<0 under the liquid)
//   dripId   spout + .25·pass, −1 off the flows;  dripS arc length from the lip
//   bead     1 on terminal beads;  puddle  1 on the base puddle
//   thick    local thickness hint (world units): wall, bead or layer thickness
//   flow     unit flow tangent (down the track, outward on the puddle)
//
// Helpers
//   waxRunoffSolid(p, R, H, run, s)        conservative distance to solid wax only
//   waxRunoffThickness(p, dir, maxLen, …)  path length inside solid wax along dir
//   waxRunoffTransmit(len, R, s)           rgb transmittance exp(−σ·len)
//   waxRunoffFlameOf(R, H, run, s)         flame frame (base, height, light point)
//   waxRunoffFlameGlow(ro, rd, tMax, f)    emission integral of the flame on a ray
//
// Numerical bounds.
//   * Body: side r − R (exact), top y − yTop(θ) divided by √(1+G²), G the local
//     analytic gradient of the azimuthal harmonics (≤ 2.33·2.7·A/max(r,R/2)) and
//     of the spouts. Spout: y ← y − o·(y − yN)·g(lat) with g a sum of two
//     Gaussians; |∇g| is taken as the max slope (.858/w) spread over a wide
//     envelope, i.e. a neighbourhood bound, not the point value (the point value
//     is 0 at the channel centre and overshot in the zero-width variant).
//     Harmonics use c = p.xz / max(r, R/2): no atan seam, no axis singularity.
//   * Bowl and liquid: cavity smax(r − rpI, yB − y); meniscus slope ≤ .5 ⇒ /1.12.
//   * Flows: chains of exact round cones (iq) whose radius difference is clamped
//     below the segment length; ends are round caps, so there is no jump at a
//     drip end. Each spout is skipped through its bounding box (box distance is a
//     lower bound of every flow inside it) only beyond .4R, so AO samples
//     (≤ .33R) always see exact distances. Union with the body via smin, whose
//     gradient is a convex combination ⇒ Lipschitz ≤ 1.
//   * Puddle: height field Σ T·cap(lobe) (+ faint ripples) over y = 0; divisor
//     √(1+G²) with each lobe's slope (≤ 2T/W) counted within 3W of its edge;
//     intersected with the lobe footprint; above 6T + .3R only y − 6T is used.
//   * Thickness march: 20 steps of the solid field, step max(−d, .03·maxLen),
//     exit found by linear interpolation of the field (no step banding).
//   * Recommended STEP_SCALE .8 (field Lipschitz ≈ 1, lip99 .8 in all variants).
//
// Changes from the draft. Draft: a cylinder with nine constant-width ridges whose
// start was clipped by a smoothstep in t, a flat dented top, no pool, rim, spout,
// wick or flame, `drip` chosen by a per-ridge max (field jump at ridge ends,
// lipMax pinned at 2). Now: eroded, crumbly, inward-leaning rim with irregular
// wall thickness; spouts whose lowered lip lies below the pool level, so the
// liquid continues as an overflow sheet to the lip where the drip head starts
// (no separate tongue/ball); clear liquid pool with meniscus, bowl floor, curled
// charred wick with carbon tip, flame geometry and emission helper, sessile-bead
// flows that taper/thicken into teardrop beads (later passes freeze part-way),
// stacked passes, smooth lobate puddles fed by their drips, translucency
// helpers. API: same `waxRunoff(p, radius, height, run)`; new spec overload, new
// result fields (draft fields kept), helpers listed above. The draft drew its
// own wick in the scene; the wick is now part of the candle (`d` includes it).
//
// Known limitations. Flow paths are polylines (6 track points), so very long
// meanders are smooth only at the scale of the spacing; flows of different
// spouts do not deflect around each other (spouts are spaced so they rarely
// meet). Old flows stay attached to the current lip as the rim sinks (their top
// is re-melted, not left hanging). The flame is a static analytic teardrop (no
// flicker, no soot plume). Translucency is a straight-line thickness estimate,
// not a diffusion solve, so glow is sharper than real multiple scattering.
// The overflow sheet ends with a rounded vertical face a little inside the
// rounded lip, hidden by the drip head at default widths. The rim is smooth
// harmonics + value-noise bites (slumped, mildly crumbly, no broken chips).
// Beyond 3W outside a puddle lobe the puddle
// field is max(y, e), a heuristic bound at stacked edges (no overshoot seen).
// =============================================================================

struct WaxRunoffSpec {
    float burn, poolDepth, wall, wallVar, rise, riseVar, curl;
    float spouts, passes, reach, width, thick, bead, meander;
    float puddle, puddleThick, wick, wickCurl, flame;
    vec3 extinction;
    float seed;
};

WaxRunoffSpec waxRunoffSpec() {
    return WaxRunoffSpec(.9, .16, .07, .6, .36, .7, .35,
                         5., 3., 1., .09, .08, .15, .05,
                         1.1, .045, .34, .9, 1.,
                         vec3(5., 9., 18.), 0.);
}

struct WaxRunoff {
    float d, drip, pool, age;
    float solid, liquid, wickD;
    float rim, wick, wickT, dripId, dripS, bead, puddle, thick;
    vec3 flow;
};

struct WaxRunoffFlame { vec3 base; float height, width, on; vec3 light; };

const float waxRunoffRingSlope = 2.33;      // Σ a_n·n of the harmonics below

float waxRunoffHash(float k, float j, float seed, float salt) {
    return hash12(vec2(k * 17.31 + seed * 7.13 + salt * 3.71 + 1.3, j * 11.17 + salt * 5.93 + 2.7));
}

// Smooth azimuthal profile in [-1, 1]: harmonics 1..5 of c = p.xz / max(r, rmin).
float waxRunoffRing(vec2 c, float seed) {
    float amp[5] = float[5](.35, .25, .2, .12, .08);
    vec2 zn = c;
    float v = 0.;
    for (int n = 0; n < 5; n++) {
        float ph = TAU * hash11(seed + float(n) * 1.37 + .21);
        v += amp[n] * (zn.x * cos(ph) + zn.y * sin(ph));
        zn = vec2(zn.x * c.x - zn.y * c.y, zn.x * c.y + zn.y * c.x);
    }
    return v;
}

// iq's exact round cone (sphere r1 at a, sphere r2 at b). Requires |r1-r2| < |b-a|.
float waxRunoffRoundCone(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3 ba = b - a;
    float l2 = dot(ba, ba), rr = r1 - r2, a2 = l2 - rr * rr;
    if (a2 <= 1e-10) return min(length(p - a) - r1, length(p - b) - r2);
    float il2 = 1. / l2;
    vec3 pa = p - a;
    float y = dot(pa, ba), z = y - l2;
    vec3 xv = pa * l2 - ba * y;
    float x2 = dot(xv, xv), y2 = y * y * l2, z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}

float waxRunoffSegT(vec3 p, vec3 a, vec3 b) {
    vec3 ba = b - a;
    return clamp(dot(p - a, ba) / max(dot(ba, ba), 1e-10), 0., 1.);
}

// ------------------------------------------------------------------ global state (independent of p)
struct WaxRunoffState {
    float R, H, run, g;        // g: pool growth 0..1
    float yP, D, rise, wallW, men, yN, kEdge, kLip;
};

WaxRunoffState waxRunoffStateOf(float R, float H, float run, WaxRunoffSpec s) {
    WaxRunoffState st;
    st.R = R; st.H = H; st.run = max(run, 0.);
    float g = sat(st.run / .3);
    st.g = g * g * (3. - 2. * g);
    st.yP = H - s.burn * R * st.run;
    st.D = s.poolDepth * R * sat(st.run / .2);
    st.rise = min(s.rise * R * sat(st.run / .3), .92 * (H - st.yP));
    st.wallW = s.wall * R;
    st.men = .025 * R * st.g * step(1e-6, st.D);
    st.yN = st.yP - .012 * R * st.g;                 // spout lip lowered just below the pool level: it overflows
    st.kEdge = mix(.04 * R, .55 * st.wallW, st.g);
    st.kLip = max(.5 * st.wallW * st.g, 1e-4);
    return st;
}

float waxRunoffSpoutAngle(int k, float seed) {
    float slot = mod(2. * float(k), 6.) + (k >= 3 ? 1. : 0.);
    return TAU * (slot + .5 + .3 * (waxRunoffHash(float(k), 0., seed, 1.) - .5)) / 6. + seed * 2.39;
}
float waxRunoffSpoutOpen(int k, float seed) { return .26 + .1 * float(k) + .03 * waxRunoffHash(float(k), 0., seed, 2.); }

// Pool (inner wall) radius at the pool level, azimuth from c.
float waxRunoffPoolRadius(vec2 c, WaxRunoffState st, WaxRunoffSpec s) {
    float w = st.wallW * (1. + s.wallVar * (.65 * waxRunoffRing(c, s.seed + 17.)
                                          + .35 * waxRunoffRing(vec2(c.x * c.x - c.y * c.y, 2. * c.x * c.y), s.seed + 19.)));
    return mix(.3 * st.R, st.R - w, st.g);
}

// Rim top height (with spouts) and the magnitude of its horizontal gradient.
vec2 waxRunoffRimTop(vec3 p, WaxRunoffState st, WaxRunoffSpec s) {
    float r = length(p.xz), rm = max(r, .5 * st.R);
    vec2 c = p.xz / rm;
    float A = st.rise * s.riseVar / 1.65;
    vec2 c2 = vec2(c.x * c.x - c.y * c.y, 2. * c.x * c.y);                 // doubled azimuth: scallops
    vec2 c4 = vec2(c2.x * c2.x - c2.y * c2.y, 2. * c2.x * c2.y);           // 4x azimuth: small erosion bites
    float yr = st.yP + st.rise + A * (waxRunoffRing(c, s.seed + 5.) + .45 * waxRunoffRing(c2, s.seed + 9.)
                                      + .2 * waxRunoffRing(c4, s.seed + 13.));
    float gr = A * waxRunoffRingSlope * (1. + .45 * 2. + .2 * 4.) / rm;
    // crumbly erosion: small horizontal value-noise bites in the rim top (0 on a new candle)
    float fz = 9. / st.R, aC = .022 * st.R * st.g;
    yr += aC * 2. * (vnoise(p.xz * fz + 3.7 * s.seed) - .5);
    gr += aC * 3. * fz;
    float y = yr, G = gr;
    float wC = .12 * st.R + .9 * s.width * st.R, wS = 2.2 * wC;
    for (int k = 0; k < 6; k++) {
        if (float(k) >= s.spouts) break;
        float o = smoothstep(0., .06, st.run - waxRunoffSpoutOpen(k, s.seed));
        if (o <= 0.) continue;
        float th = waxRunoffSpoutAngle(k, s.seed);
        vec2 dir = vec2(cos(th), sin(th));
        float x = dot(p.xz, dir), z = dot(p.xz, vec2(-dir.y, dir.x));
        float lat = x > 0. ? abs(z) : r;                                   // continuous at x = 0
        // melted-through channel (narrow Gaussian) inside slumped shoulders (wide Gaussian):
        // y ← y − o·(y − yN)·g, gradient (1 − o·g)·∇y + o·(y − yN)·∇g. |∇g| is bounded over a
        // neighbourhood (max slope .858/w spread with a wide envelope), not just at p: a pure point
        // estimate is 0 at the channel centre and the march overshot into a narrow channel.
        if (lat < 4.5 * wS) {
            float l2 = lat * lat, iwC = 1. / wC, iwS = 1. / wS;
            float e1 = exp(-l2 * (iwC * iwC)), e2 = exp(-l2 * (iwS * iwS));
            float g = .7 * e1 + .3 * e2;
            float gp = .7 * max(2. * lat * (iwC * iwC) * e1, .858 * iwC * sqrt(sqrt(e1)))
                     + .3 * max(2. * lat * (iwS * iwS) * e2, .858 * iwS * sqrt(sqrt(e2)));
            float dy = max(y - st.yN, 0.);
            G = (1. - o * g) * G + o * dy * gp;
            y -= o * dy * g;
        }
    }
    return vec2(y, G);
}

// Bowl cavity (open upwards): negative inside the pool + air column.
float waxRunoffCavity(vec3 p, WaxRunoffState st, WaxRunoffSpec s, out float rp0) {
    float r = length(p.xz);
    vec2 c = p.xz / max(r, .5 * st.R);
    rp0 = waxRunoffPoolRadius(c, st, s);
    float lift = sat((p.y - st.yP) / max(st.rise, .1 * st.R));
    float rpI = rp0 - s.curl * st.wallW * st.g * lift * lift;
    float yB = st.yP - st.D * (.78 + .22 * exp(-r * r / (.16 * st.R * st.R)));
    return smax(r - rpI, (yB - p.y) / 1.02, max(.8 * st.D, 1e-4));
}

float waxRunoffBody(vec3 p, WaxRunoffState st, WaxRunoffSpec s, out float rp0, out float dCav) {
    float r = length(p.xz);
    vec2 top = waxRunoffRimTop(p, st, s);
    float dTop = (p.y - top.x) / sqrt(1. + top.y * top.y);
    // the rim leans in slightly as it slumps (outer face pulled in near its top)
    float lift = sat((p.y - st.yP) / max(st.rise, .1 * st.R));
    float body = smax(r - st.R + .3 * st.wallW * st.g * lift * lift, dTop, st.kEdge);
    body = max(body, -p.y);
    dCav = waxRunoffCavity(p, st, s, rp0);
    return smax(body, -dCav, st.kLip);
}

// ------------------------------------------------------------------ flows
// Bead half-width / cap height along a pass (u = 0 lip .. 1 end).
vec2 waxRunoffAH(float u, float j, WaxRunoffSpec s, float R) {
    float sc = 1. - .18 * j;
    return vec2(s.width * R * sc * (.75 + .45 * u), s.thick * R * sc * (.45 + .7 * u * u));
}
// Round-cone radius and axis depth (below the wetted surface) of a sessile cap.
vec2 waxRunoffCap(vec2 ah) {
    float h = max(ah.y, 1e-5);
    float rho = (ah.x * ah.x + h * h) / (2. * h);
    return vec2(rho, rho - h);
}

struct WaxRunoffPass { float on, yStart, yEnd, excess, tau, rhoE, hE, span; };

WaxRunoffPass waxRunoffPassOf(int k, int j, WaxRunoffState st, WaxRunoffSpec s) {
    WaxRunoffPass q;
    float fk = float(k), fj = float(j);
    q.tau = waxRunoffSpoutOpen(k, s.seed) + .02 + .1 * fj + .03 * waxRunoffHash(fk, fj, s.seed, 3.);
    float gt = sat((st.run - q.tau) / .25);
    float hl = waxRunoffHash(fk, fj, s.seed, 4.);
    // first flows tend to run far (some reach the base); later ones freeze part-way as teardrops
    float lmax = s.reach * st.H * (j == 0 ? mix(.35, 1.5, hl) : (j == 1 ? mix(.2, .95, hl) : mix(.15, .7, hl)));
    float L = lmax * (1. - (1. - gt) * (1. - gt));
    q.yStart = st.H - s.burn * st.R * q.tau - .012 * st.R;
    float yTop = st.yN;
    float bead = s.bead * st.R * (1. - .15 * fj);
    float foot = .7 * bead;
    float y0 = q.yStart - L;
    q.yEnd = max(y0, foot);
    q.excess = max(foot - y0, 0.);
    q.span = max(yTop - q.yEnd, 0.);
    q.on = sat(gt * 6.) * sat(q.span / (.25 * st.R)) * step(fj + .5, s.passes);
    q.on *= step(1e-6, s.width * s.thick);
    // a flow that reached the base spread into the puddle instead of freezing into a big bead
    q.rhoE = min(bead * (1. - .45 * sat(q.excess / (.15 * st.R))), .12 * q.span) * q.on;
    q.hE = .95 * q.rhoE;
    return q;
}

// Cap height of an earlier pass at height y (track profile, bulb near its end).
float waxRunoffPassHeight(float y, float j, WaxRunoffPass q, WaxRunoffSpec s, float R) {
    if (q.on <= 0.) return 0.;
    float yEc = q.yEnd + .9 * q.rhoE;
    if (y < yEc) { float v = (yEc - y) / max(q.rhoE, 1e-5); return q.hE * sqrt(max(1. - v * v, 0.)); }
    float u = sat((q.yStart - y) / max(q.yStart - q.yEnd, 1e-5));
    return q.on * waxRunoffAH(u, j, s, R).y;
}

float waxRunoffMeanderPh(float y, float ph, WaxRunoffState st, WaxRunoffSpec s) {
    float f = 4.2 / st.H;
    float m = sin(y * f + ph) + .5 * sin(y * 2.3 * f + 2. * ph);
    return s.meander * st.R * m * sat((st.yN - y) / (.3 * st.R));
}
float waxRunoffMeander(float y, float k, WaxRunoffState st, WaxRunoffSpec s) {
    return waxRunoffMeanderPh(y, TAU * waxRunoffHash(k, 0., s.seed, 6.), st, s);
}

struct WaxRunoffFlowHit { float d, id, s, bead, h, age; vec3 flow; };

// All flows of all spouts. Spout frame: x outward through the spout, z lateral.
WaxRunoffFlowHit waxRunoffFlows(vec3 p, WaxRunoffState st, WaxRunoffSpec s) {
    WaxRunoffFlowHit o = WaxRunoffFlowHit(1e3, -1., 0., 0., 0., 1., vec3(0, -1, 0));
    if (s.width * s.thick <= 0.) return o;
    float R = st.R;
    for (int k = 0; k < 6; k++) {
        if (float(k) >= s.spouts) break;
        float oo = smoothstep(0., .06, st.run - waxRunoffSpoutOpen(k, s.seed));
        if (oo <= 0.) continue;
        float fk = float(k);
        float th = waxRunoffSpoutAngle(k, s.seed);
        vec2 dir = vec2(cos(th), sin(th)), per = vec2(-dir.y, dir.x);
        vec3 q = vec3(dot(p.xz, dir), p.y, dot(p.xz, per));
        // bounding box of everything this spout can hold
        float zx = 1.6 * s.meander * R + 1.2 * s.width * R + 2.2 * s.bead * R + .05 * R;
        float xo = R + 3. * s.thick * R + 2.2 * s.bead * R + .05 * R;
        vec3 bmin = vec3(R - .62 * R - st.wallW, -.05 * R, -zx), bmax = vec3(xo, st.yN + .4 * R, zx);
        float bd = sdBox(q - .5 * (bmin + bmax), .5 * (bmax - bmin));
        // box bound (lower bound of every flow of this spout); kept loose enough that AO samples
        // (≤ .33R off the surface) see exact distances, otherwise AO darkens in box-shaped strips
        if (bd > .4 * R || bd >= o.d) { o.d = min(o.d, bd); continue; }
        float mPh = TAU * waxRunoffHash(fk, 0., s.seed, 6.);
        // drip head: the liquid sheet (see waxRunoff) leaves the lowered lip here; the flow's first
        // sphere sits in the lip corner with the cap of the track start, so there is no ball on the rim
        vec2 tC = waxRunoffCap(waxRunoffAH(0., 0., s, R) * oo);
        vec3 T1 = vec3(R - .7 * tC.y, st.yN - .7 * tC.y, 0.);
        float rT = tC.x;
        WaxRunoffPass prev0, prev1;
        prev0.on = 0.; prev1.on = 0.;
        for (int j = 0; j < 3; j++) {
            WaxRunoffPass ps = waxRunoffPassOf(k, j, st, s);
            float rhoMax = max(max(rT, ps.rhoE), max(waxRunoffCap(waxRunoffAH(0., float(j), s, R)).x,
                                                     waxRunoffCap(waxRunoffAH(1., float(j), s, R)).x));
            // whole pass skipped when it lies vertically farther than the current minimum (exact bound)
            if (ps.on > 0. && max(ps.yEnd - q.y, q.y - st.yN) - 2. * rhoMax < o.d) {
                float fj = float(j);
                float side = j == 1 ? .5 : (j == 2 ? -.4 : 0.);
                // ride on earlier passes only as far as they lie under this one (cap profile across)
                float w0 = sat(1. - side * side), w1 = sat(1. - (side - .5) * (side - .5));
                float yTop = st.yN, span = ps.span;
                float yEc = ps.yEnd + .9 * ps.rhoE;
                float ageP = sat(1. - (st.run - ps.tau) * 1.6);
                vec3 prevPt = T1; float prevR = rT; float sAcc = 0.;
                for (int i = 0; i <= 5; i++) {
                    vec3 pt; float rr;
                    if (i < 5) {
                        // track points from just below the lip to the neck right above the terminal bead
                        float y = mix(yTop - .1 * span, yEc + 1.6 * ps.rhoE, float(i) / 4.);
                        float u = sat((ps.yStart - y) / max(ps.yStart - ps.yEnd, 1e-5));
                        vec2 ah = waxRunoffAH(u, fj, s, R) * ps.on;
                        vec2 cp = waxRunoffCap(ah);
                        float z = waxRunoffMeanderPh(y, mPh, st, s) + side * ah.x * sat((yTop - y) / (.4 * R));
                        float off = .85 * (w0 * waxRunoffPassHeight(y, 0., prev0, s, R) + w1 * waxRunoffPassHeight(y, 1., prev1, s, R));
                        pt = vec3(sqrt(max(R * R - z * z, 0.)) - cp.y + off, y, z);
                        rr = cp.x;
                    } else {
                        float z = waxRunoffMeanderPh(yEc, mPh, st, s) + side * s.width * R;
                        float off = .85 * (w0 * waxRunoffPassHeight(yEc, 0., prev0, s, R) + w1 * waxRunoffPassHeight(yEc, 1., prev1, s, R));
                        pt = vec3(sqrt(max(R * R - z * z, 0.)) - (ps.rhoE - ps.hE) + off, yEc, z);
                        rr = ps.rhoE;
                    }
                    float segL = length(pt - prevPt);
                    // keep |r1-r2| < length for the exact round cone
                    float r0 = clamp(prevR, rr - .95 * segL, rr + .95 * segL);
                    // cheap lower bound (distance to the segment's box minus its larger radius): skip
                    // round cones that cannot lower the current minimum (exact, only saves work)
                    vec3 bl = max(max(min(prevPt, pt) - q, q - max(prevPt, pt)), 0.);
                    float dd = length(bl) - max(r0, rr) > o.d ? 1e3 : waxRunoffRoundCone(q, prevPt, pt, r0, rr);
                    // attributes switch only on a clear win: coincident pieces (the shared lip sphere at T1,
                    // the first segments of stacked passes) would otherwise flicker per pixel
                    if (dd < o.d - .003 * R) {
                        float tt = waxRunoffSegT(q, prevPt, pt);
                        vec3 tg = (pt - prevPt) / max(segL, 1e-6);
                        o.id = fk + .25 * fj;
                        o.s = sAcc + tt * segL;
                        o.bead = i == 5 ? smoothstep(.2, .8, tt) : 0.;
                        o.h = i == 5 ? ps.hE : mix(prevR, rr, tt) * .5;
                        o.age = ageP;
                        o.flow = normalize(vec3(tg.x * dir.x - tg.z * dir.y, tg.y, tg.x * dir.y + tg.z * dir.x));
                    }
                    o.d = min(o.d, dd);
                    sAcc += segL;
                    prevPt = pt; prevR = rr;
                }
            }
            if (j == 0) prev0 = ps; else if (j == 1) prev1 = ps;
        }
    }
    return o;
}

// ------------------------------------------------------------------ puddle
struct WaxRunoffPuddleHit { float d, h; vec3 flow; float age; };

WaxRunoffPuddleHit waxRunoffPuddle(vec3 p, WaxRunoffState st, WaxRunoffSpec s) {
    WaxRunoffPuddleHit o = WaxRunoffPuddleHit(1e3, 0., vec3(1, 0, 0), 1.);
    float R = st.R, T0 = s.puddleThick * R;
    if (s.puddle * T0 <= 0.) return o;
    float tMax = 6. * T0;
    if (p.y > tMax + .3 * R) { o.d = p.y - tMax; return o; }
    float r = length(p.xz);
    if (r > 3.2 * R) { o.d = max(r - 3.1 * R, p.y - tMax); return o; }
    float Hs = 0., G = 0., eMin = 1e3, ageMin = 1.;
    vec2 fl = vec2(0);
    for (int k = 0; k < 6; k++) {
        if (float(k) >= s.spouts) break;
        if (st.run < waxRunoffSpoutOpen(k, s.seed)) continue;
        float th = waxRunoffSpoutAngle(k, s.seed);
        vec2 dir = vec2(cos(th), sin(th)), per = vec2(-dir.y, dir.x);
        vec2 q = vec2(dot(p.xz, dir), dot(p.xz, per));
        float zb = waxRunoffMeander(0., float(k), st, s);
        for (int j = 0; j < 3; j++) {
            WaxRunoffPass ps = waxRunoffPassOf(k, j, st, s);
            if (ps.on <= 0. || ps.excess <= 0.) continue;
            float fj = float(j);
            float S = .6 * s.puddle * R * sqrt(sat(ps.excess / (.5 * st.H))) * (1. - .22 * fj);
            float h1 = waxRunoffHash(float(k), fj, s.seed, 8.), h2 = waxRunoffHash(float(k), fj, s.seed, 9.);
            // lobe fed by this pass: centred just outside its foot (same lateral offset as the track),
            // one smooth side lobe running along the candle base; broad smin ⇒ rounded, not scalloped
            float side = j == 1 ? .5 : (j == 2 ? -.4 : 0.);
            vec2 c0 = vec2(R + .3 * S, zb + side * s.width * R);
            float sg = h1 < .5 ? -1. : 1.;
            float e = length(q - c0) - .62 * S;
            e = smin(e, length(q - c0 - vec2(-.2 * S, sg * (.45 + .2 * h2) * S)) - .4 * S, .45 * S + 1e-5);
            // later flows add thin overlays (soft fronts), not full terraces
            float T = T0 * (.75 + .25 * sat(S / R)) * (j == 0 ? 1. : .5);
            float W = 3.5 * T;
            float x = sat(-e / W);
            // cap profile (contact angle atan(2T/W) ≈ 30°) plus faint frozen ripples inside the lobe
            float fz = 5. / R;
            Hs += T * (1. - (1. - x) * (1. - x)) + .1 * T * x * (vnoise(q * fz + 7.3 * float(k) + 3.1 * fj) - .5);
            // local slope: the edge ramp (only near this lobe) and the ripple term
            G += (2. * T / W * (1. - x) + .1 * T * x * 1.9 * fz) * sat(1. - e / (3. * W));
            eMin = min(eMin, e);
            if (e < 0.) { ageMin = min(ageMin, sat(1. - (st.run - ps.tau) * 1.6)); fl += (q - c0).x * dir + (q - c0).y * per; }
        }
    }
    if (eMin > 1e2) return o;                                   // no flow has reached the base yet
    o.d = max(max((p.y - Hs) / sqrt(1. + G * G), eMin), -p.y - .2 * R);
    o.h = Hs;
    o.age = ageMin;
    o.flow = dot(fl, fl) > 1e-12 ? normalize(vec3(fl.x, 0., fl.y)) : vec3(p.xz / max(r, 1e-5), 0.).xzy;
    return o;
}

// ------------------------------------------------------------------ wick and flame
struct WaxRunoffWick { vec3 w0, w1, w2, w3; float rw, rb; };

WaxRunoffWick waxRunoffWickOf(WaxRunoffState st, WaxRunoffSpec s) {
    WaxRunoffWick w;
    float R = st.R, Lw = max(s.wick * R, .02 * R);
    float curl = s.wickCurl * smoothstep(0., .2, st.run);
    float ph = TAU * waxRunoffHash(0., 0., s.seed, 11.) + 2.1;
    vec3 d = vec3(cos(ph), 0., sin(ph));
    float a1 = .35 * curl, a2 = 1.1 * curl;
    w.w0 = vec3(0., st.yP - st.D - .15 * R, 0.);
    w.w1 = vec3(0., st.yP + .3 * Lw, 0.);
    w.w2 = w.w1 + .38 * Lw * (sin(a1) * d + vec3(0., cos(a1), 0.));
    w.w3 = w.w2 + .32 * Lw * (sin(a2) * d + vec3(0., cos(a2), 0.));
    w.rw = .028 * R;
    w.rb = w.rw * (1. + .75 * sat(st.run * 5.));
    return w;
}

float waxRunoffWickDist(vec3 p, WaxRunoffWick w, out float wt) {
    float d0 = waxRunoffRoundCone(p, w.w0, w.w1, w.rw, w.rw);
    float d1 = waxRunoffRoundCone(p, w.w1, w.w2, w.rw, w.rw);
    float d2 = waxRunoffRoundCone(p, w.w2, w.w3, w.rw, .9 * w.rw);
    float d3 = length(p - w.w3) - w.rb;
    float l1 = length(w.w2 - w.w1), l2 = length(w.w3 - w.w2), lt = .3 / .38 * l1 + l1 + l2;
    // arc parameter from the pool surface (w1 sits .3·Lw above it)
    float a0 = (waxRunoffSegT(p, w.w0, w.w1) - 1.) * length(w.w1 - w.w0) + .3 / .38 * l1;
    float a1 = .3 / .38 * l1 + waxRunoffSegT(p, w.w1, w.w2) * l1;
    float a2 = .3 / .38 * l1 + l1 + waxRunoffSegT(p, w.w2, w.w3) * l2;
    float d = d0; wt = a0;
    if (d1 < d) { d = d1; wt = a1; }
    if (d2 < d) { d = d2; wt = a2; }
    if (d3 < d) { d = d3; wt = lt; }
    wt /= max(lt, 1e-5);
    return d;
}

WaxRunoffFlame waxRunoffFlameOf(float radius, float height, float run, WaxRunoffSpec s) {
    WaxRunoffState st = waxRunoffStateOf(radius, height, run, s);
    WaxRunoffWick w = waxRunoffWickOf(st, s);
    WaxRunoffFlame f;
    f.on = sat(run * 40.) * step(1e-6, s.flame);
    f.height = s.flame * radius * f.on;
    f.width = .2 * f.height;
    f.base = mix(w.w1, w.w2, .35) - vec3(0., .02 * radius, 0.);
    f.base.xz = mix(f.base.xz, w.w3.xz, .5);
    f.light = f.base + vec3(0., .36 * f.height, 0.);
    return f;
}

// Emission of the flame integrated along ro + rd·t, t ∈ [0, tMax] (linear radiance).
vec3 waxRunoffFlameGlow(vec3 ro, vec3 rd, float tMax, WaxRunoffFlame f) {
    if (f.on <= 0. || f.height <= 0.) return vec3(0);
    float h = f.height;
    vec3 c = f.base + vec3(0., .45 * h, 0.);
    vec3 oc = ro - c;
    float b = dot(oc, rd), tc = clamp(-b, 0., tMax);
    float dc = length(oc + rd * tc);
    vec3 col = vec3(1., .5, .18) * .05 * exp(-dc / (.35 * h)) * sat(tMax / h);     // halo in the air
    float rad = .62 * h, disc = b * b - dot(oc, oc) + rad * rad;
    if (disc <= 0.) return col;
    float t0 = max(-b - sqrt(disc), 0.), t1 = min(-b + sqrt(disc), tMax);
    if (t1 <= t0) return col;
    float dt = (t1 - t0) / 28.;
    for (int i = 0; i < 28; i++) {
        vec3 q = (ro + rd * (t0 + (float(i) + .5) * dt) - f.base) / h;
        float v = q.y;
        if (v < -.1 || v > 1.) continue;
        float prof = .2 * sqrt(sat((v + .1) / 1.1)) * pow(1. - v, .85) + 1e-4;
        float x = length(q.xz) / prof;
        float dens = exp(-x * x * 2.2);
        float hot = smoothstep(.02, .22, v) * fallstep(.55, 1., v);
        vec3 e = mix(vec3(1., .45, .12), vec3(1., .82, .5), hot * exp(-x * x * 1.5));
        e *= mix(.6, 1., smoothstep(.15, .4, v)) * (1. - .55 * exp(-x * x * 6.) * fallstep(.1, .35, v));   // darker core round the wick
        e += vec3(.15, .3, 1.) * .45 * fallstep(.02, .14, v) * smoothstep(.35, 1., x);                    // blue base
        col += e * dens * 200. * dt / h;
    }
    return col;
}

// ------------------------------------------------------------------ public entry points
WaxRunoff waxRunoff(vec3 p, float radius, float height, float run, WaxRunoffSpec s) {
    WaxRunoffState st = waxRunoffStateOf(radius, height, run, s);
    float R = radius;
    WaxRunoff o;
    // far-field early out: everything lies inside r < 3.2R, y < H + wick + .2R
    float rr = length(p.xz);
    float far = max(rr - 3.2 * R, p.y - height - (s.wick + .3) * R);
    if (far > .5 * R) {
        o.d = far; o.solid = far; o.liquid = 1e3; o.wickD = 1e3;
        o.drip = 0.; o.pool = 0.; o.age = 1.; o.rim = 0.; o.wick = 0.; o.wickT = 0.;
        o.dripId = -1.; o.dripS = 0.; o.bead = 0.; o.puddle = 0.; o.thick = R; o.flow = vec3(0, -1, 0);
        return o;
    }
    float rp0, dCav;
    float body = waxRunoffBody(p, st, s, rp0, dCav);
    WaxRunoffFlowHit fh = waxRunoffFlows(p, st, s);
    WaxRunoffPuddleHit ph = waxRunoffPuddle(p, st, s);
    float kf = .8 * s.width * R + 1e-5;                         // wetting fillet of the flows
    float solid = smin(body, fh.d, kf);
    solid = smin(solid, ph.d, .6 * s.puddleThick * R + 1e-5);
    // liquid: cavity below the meniscus surface, pushed slightly into the wall/floor
    float liq = 1e3;
    if (st.D > 1e-5) {
        float yL = st.yP + st.men * exp(-max(rp0 - rr, 0.) / (.05 * R)) + .6 * st.men * exp(-rr / (.06 * R));
        liq = max(dCav - .006 * R, (p.y - yL) / 1.12);
        // overflow sheets: the pool continues through each open spout over the lowered lip
        // (the solid notch floor lies below yL only inside the channel, so only there it shows)
        float wC = .12 * R + .9 * s.width * R;
        for (int k = 0; k < 6; k++) {
            if (float(k) >= s.spouts) break;
            float oo = smoothstep(0., .06, st.run - waxRunoffSpoutOpen(k, s.seed));
            if (oo <= 0.) continue;
            float th = waxRunoffSpoutAngle(k, s.seed);
            vec2 dir = vec2(cos(th), sin(th));
            float x = dot(p.xz, dir), z = dot(p.xz, vec2(-dir.y, dir.x));
            // stops short of the rounded outer corner (which lies below yN) so it never shows beside the drip head
            float sheet = smax(x - R + .4 * st.kEdge, (p.y - yL) / 1.12, .03 * R);
            sheet = max(sheet, max(abs(z) - .5 * wC * oo, max(rp0 - .15 * R - x, st.yN - p.y)));
            liq = min(liq, sheet);
        }
    }
    float wt;
    WaxRunoffWick wk = waxRunoffWickOf(st, s);
    float dw = waxRunoffWickDist(p, wk, wt);
    o.solid = solid; o.liquid = liq; o.wickD = dw;
    o.d = min(solid, min(liq, dw));
    // masks
    float onW = step(dw, min(solid, liq) + 1e-6);
    float onL = (1. - onW) * step(liq, solid);
    float onS = (1. - onW) * (1. - onL);
    float mDrip = onS * smoothstep(-.3 * kf, .3 * kf, body - fh.d) * smoothstep(-.3 * kf, .3 * kf, ph.d - fh.d);
    float mPud = onS * smoothstep(-.3 * kf, .3 * kf, min(body, fh.d) - ph.d);
    o.wick = onW;
    o.wickT = wt;
    o.pool = onL;
    o.drip = mDrip * fh.h;
    o.dripId = mDrip > .5 ? fh.id : -1.;
    o.dripS = fh.s;
    o.bead = mDrip * fh.bead;
    o.puddle = mPud;
    o.rim = onS * (1. - mDrip) * (1. - mPud) * smoothstep(st.yP - .06 * R, st.yP + .02 * R, p.y) * step(.5 * R, rr) * st.g;
    o.age = onL > .5 ? 0. : mix(mix(1., fh.age, mDrip), ph.age, mPud);
    o.thick = mix(mix(mix(R, st.wallW, o.rim), 2. * fh.h, mDrip), max(ph.h, .3 * s.puddleThick * R), mPud);
    o.flow = mPud > .5 ? ph.flow : (mDrip > .5 ? fh.flow : vec3(0, -1, 0));
    return o;
}

WaxRunoff waxRunoff(vec3 p, float radius, float height, float run) {
    return waxRunoff(p, radius, height, run, waxRunoffSpec());
}

// Distance to the solid wax only (body ∪ flows ∪ puddle), for translucency and shadows.
float waxRunoffSolid(vec3 p, float radius, float height, float run, WaxRunoffSpec s) {
    WaxRunoffState st = waxRunoffStateOf(radius, height, run, s);
    float far = max(length(p.xz) - 3.2 * radius, p.y - height - .3 * radius);
    if (far > .5 * radius) return far;
    float rp0, dCav;
    float body = waxRunoffBody(p, st, s, rp0, dCav);
    float d = smin(body, waxRunoffFlows(p, st, s).d, .5 * s.width * radius + 1e-5);
    return smin(d, waxRunoffPuddle(p, st, s).d, .6 * s.puddleThick * radius + 1e-5);
}

// Path length inside the solid wax from p (just inside the surface) along unit dir, capped at maxLen.
float waxRunoffThickness(vec3 p, vec3 dir, float maxLen, float radius, float height, float run, WaxRunoffSpec s) {
    float t = 0., dPrev = -1e-4, tPrev = 0.;
    for (int i = 0; i < 14; i++) {
        float d = waxRunoffSolid(p + dir * t, radius, height, run, s);
        // exit between tPrev (inside) and t (outside): linear interpolation of the field
        if (d > 0.) return min(mix(tPrev, t, -dPrev / max(d - dPrev, 1e-6)), maxLen);
        tPrev = t; dPrev = d;
        t += max(-d, .05 * maxLen);
        if (t >= maxLen) return maxLen;
    }
    return min(t, maxLen);
}

vec3 waxRunoffTransmit(float len, float radius, WaxRunoffSpec s) {
    return exp(-s.extinction * len / max(radius, 1e-6));
}

// Candle at dusk. Scene lengths are normalized by the pillar radius.
uniform vec2 uResolution;
uniform float uTime,uOpen,uLoop;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
// Fixed burn snapshot in radius units. Use the module's braid centreline,
// with a continuous wall displacement for the history of overlapping pours.
const float P=2.04;
const vec2 hub=vec2(-.127,.098);
WaxRunoffWick braid;
WaxRunoffFlame fire;
float phase,wind,power;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float cap(float d,float w){return smoothstep(0.,.66,-d/w)*(1.-.36*sq(sat(1.+d/w)));}
float relief(vec2 q){
    float y=q.y,x=q.x+.011*sin(8.*y)+.006*sin(17.*y+1.);
    float fan=smoothstep(1.3,2.,y);
    float a=.076+.27*fan+.06*bell((y-.16)*7.)+.028*bell((y-.73)*6.);
    float dx=x-.049*sin(y*2.1)-.066*fan;
    float h=.055*cap(abs(dx)-a,a);
    float b=.05+.055*bell((y-.86)*7.)+.073*fan;
    h+=.052*cap(length(vec2(x+.145-.132*fan-.021*sin(6.7*y),min(0.,y-.82)))-b,b);
    float c=.064+.054*bell((y-1.37)*6.)+.114*fan;
    h+=.041*cap(length(vec2(x-.123+.051*fan,min(0.,y-1.36)))-c,c);
    // A later, thinner pour stalls on the shoulder of the older run.
    float w=.04+.135*fan+.031*bell((y-1.11)*11.);
    float lead=length(vec2(x+.01+.057*sin(y*3.3),min(y-1.09,0.)));
    h+=.028*cap(lead-w,w);
    return h;
}
float puddle(vec2 p){
    vec2 u=p-vec2(-.32,1.07);
    float d=smin(length(u*vec2(.77,1.))-.308,length(u+vec2(.35,.11))-.225,.16);
    d=smin(d,length(u-vec2(.305,.091))-.158,.11)+.033*(vnoise(p*9.)-.5);
    return -max(d,0.)+.041*cap(d,.111)+.033*cap(length(u*vec2(.85,1.))-.197+.033*sin(17.*u.x),.104);
}
float basin(vec2 p){
    vec2 u=p-hub;
    return length(u*vec2(.98,1.07))-.735+.086*(vnoise(p*4.)-.5);
}
float wax(vec3 p,out float water){
    float y=p.y,r=length(p.xz);
    vec2 a=p.xz/max(r,.45);
    float x=a.x+.33;
    float l=smoothstep(1.65,2.34,y);
    float wear=vnoise(a*4.8)-.5;
    float outer=1.+.013*sin(4.*a.x+2.*a.y)+.009*(vnoise(p*4.)-.5)
        +l*(.068*wear-.045*a.x+.036*sin(6.*a.y+3.*a.x));
    float track=relief(vec2(x,y))*smoothstep(.26,.68,a.y);
    float side=r-outer-track;
    float bank=.202-.083*a.y+.128*a.x+.119*wear-.225*bell((a.x+.11)/.49)*fallstep(-.6,-.2,a.y)+.019*(vnoise(p.xz*14.)-.5)+.043*(vnoise(p.xz*6.)-.5);
    float spill=bell(x/.26)*smoothstep(.26,.65,a.y);
    float top=P+mix(smax(.072,bank,.091),.028,spill)-.074*spill*spill;
    float edge=basin(p.xz)-.45*max(y-P,0.)-.345*spill;
    float solid=smax(side,(y-top)*.71,.142);
    solid=smax(solid,-edge,.094);
    float men=.012*exp(-max(-edge,0.)*19.)*(1.-spill)+.024*exp(-length(p.xz-hub)*29.);
    water=y-P-men;
    solid=smin(solid,water,.046);
    solid=smax(solid,side,.139);
    water=max(water,edge-.011);
    water=max(water,.62*(side+.062));
    if(y<.3)solid=smin(solid,y-puddle(p.xz),.044);
    solid=smax(solid,-y,.005);
    return solid;
}
float strand(vec3 p,out float t,out float yarn){
    vec3 q=p-vec3(hub.x,0,hub.y);
    float d=waxRunoffWickDist(q,braid,t);
    vec3 a=t<.3?braid.w0:t<.68?braid.w1:braid.w2;
    vec3 b=t<.3?braid.w1:t<.68?braid.w2:braid.w3;
    vec3 v=q-mix(a,b,waxRunoffSegT(q,a,b));
    float phi=atan(v.x,v.z+.000001);
    yarn=.5+.25*cos(3.*phi+49.*t)+.25*cos(4.*phi-44.*t);
    return d+.004*(yarn-.5)+.002*(vnoise(p*178.)-.5);
}
float wick(vec3 p){float t,f;return strand(p,t,f);}
float field(vec3 p){
    float water;
    float body=wax(p,water);
    float bound=length(p-vec3(hub.x,P+.13,hub.y))-.32;
    if(bound>body)return body;
    return min(body,wick(p));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0035;
    return normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)
                    +k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e));
}
// Integrate the hot envelope around the fuel-rich core, including in reflection.
vec3 plume(vec3 ro, vec3 rd, float endT){
    vec3 o=ro-fire.base;
    float t=clamp(-dot(o-vec3(0,.45,0),rd),0.,endT);
    float d=length(o+rd*t-vec3(0,.45,0));
    vec3 c=vec3(1,.43,.10)*.063*exp(-3.42*d);
    if(d>.9)return c;
    float a=max(t-.85,0.),dt=(min(endT,t+.85)-a)/64.;
    for(int i=0;i<64;i++){
        vec3 q=(o+rd*(a+dt*(float(i)+.5)))/fire.height;
        float h=q.y+.065;
        if(h<=0.||h>=1.)continue;
        q.xz+=vec2(fire.base.x-hub.x,fire.base.z-hub.y)*fallstep(.0,.18,h)/fire.height;
        q.x-=wind*h*h+.035*h*sin(phase*4.-6.*h);
        q.z-=.052*h*h*cos(phase*3.-3.*h);
        float radius=.263*sqrt(h)*pow(1.-h,.91);
        float r=length(q.xz)/max(.001,radius);
        float heat=smoothstep(.245,.44,h+.078*r)*fallstep(.77,1.,h);
        float shell=exp(-sq((r-.76)/.215));
        float soot=exp(-1.65*r*r)*smoothstep(.16,.38,h);
        c+=dt*(vec3(.031,.223,1.21)*shell*fallstep(.044,.226,h)*3.9*smoothstep(.001,.046,h)
           +heat*(vec3(14,4.2,.46)*shell+vec3(41,22,4)*soot));
    }
    return c;
}
float dish(vec3 p){
    float r=length(p.xz);
    float u=sat((r-1.49)*2.25);
    float z=p.y-.158*u*u;
    return smax((abs(z+.058)-.058)*.76,r-1.918,.066);
}
vec3 table(vec3 p,vec3 rd,vec3 key){
    float r=length(p.xz);
    vec2 q=rot2(.21)*p.xz;
    float wood=fbm(q*vec2(3.,18.)+4.*vnoise(q*1.28));
    vec3 c=vec3(.09,.044,.024)*(.24+wood)*(.129+power*.97*exp(-.19*sq(length(p.xz-fire.light.xz))));
    c*=.08+.92*smoothstep(1.57,2.28,r);
    if(p.y>-.115){
        vec2 e=vec2(.001,0);
        vec3 n=normalize(vec3(dish(p+e.xyy),dish(p+e.yxy),dish(p+e.yyx))-dish(p));
        n=normalize(n+.045*noised(p*72.).yzw+.027*noised(p*9.).yzw);
        vec3 re=reflect(rd,n);
        c=vec3(.046,.051,.055)*(.43+.45*fbm(p*36.));
        c+=vec3(.23,.26,.31)*pow(sat(dot(re,key)),33.);
        c+=vec3(.159,.079,.032)*power*pow(sat(dot(re,normalize(fire.light-p))),12.);
        float rim=smoothstep(1.54,1.9,r);
        c+=vec3(.021,.012,.006)*rim*power*(.3+.7*sat(n.y))*(.22+.78*fbm(p*26.));
        c+=vec3(.026,.018,.013)*power*sat(dot(n,normalize(fire.light-p)))*smoothstep(1.1,1.84,r);
        c*=smoothstep(.965,1.27,r)*(.2+.8*smoothstep(.8,1.67,length(p.xz+key.xz*.76)));
        c*=.25+.75*smoothstep(.0,.073,-puddle(p.xz));
    }
    return c+.003;
}
vec3 shade(vec3 p,vec3 rd,vec3 key){
    float water,t;
    float solid=wax(p,water);
    float yarn;
    float w=strand(p,t,yarn);
    if(w<solid)return vec3(.054,.042,.029)*(.17+vnoise(p*138.))*sq(yarn)+vec3(1.53,.107,.006)*smoothstep(.75,1.,t)*(.26+vnoise(p*166.));
    vec3 n=normalAt(p);
    vec3 L=fire.light-p;
    float d=length(L);
    vec3 l=L/d;
    float frost=smoothstep(.31,.74,fbm(p*vec3(7.,15.,7.))+.09*(vnoise(p*132.)-.5));
    float rough=fbm(p*27.);
    float pores=smoothstep(.77,.95,vnoise(p*93.));
    vec3 ns=normalize(n+.025*noised(p*121.).yzw+.032*noised(p*18.).yzw);
    vec3 re=reflect(rd,ns);
    float ao=.55+.45*sat(field(p+n*.074)/.062);
    float sh=.55+.45*sat(field(p+n*.016+key*.142)/.102);
    vec3 c=vec3(.93,.847,.7)*(.89+.16*rough+.079*frost-.095*pores)*ao*(vec3(.022,.019,.018)+vec3(.124,.131,.148)*sh*sat(.15+.85*dot(ns,key)));
    c+=vec3(.105,.101,.097)*sh*pow(sat(dot(re,key)),44.);
    float film=smoothstep(1.006,1.052,length(p.xz));
    c+=film*(vec3( .034,.027,.017)*ao*(.29+.71*sat(dot(ns,normalize(vec3(-1,.58,.45)))))+vec3(.18,.157,.138)*pow(sat(dot(re,normalize(vec3(-.74,-.27,.72)))),86.));
    c+=vec3(.143,.118,.091)*pow(sat(dot(re,normalize(vec3(.93,.36,-.44)))),24.);
    // Short-range shadow of the cooled lobes and indirect light from the well.
    c*=.78+.22*sat(field(p+n*.009+key*.052)/.041);
    float depth=0.;
    for(int i=0;i<13;i++){
        float u=(float(i)+.5)/13.;
        float tmp;
        depth+=fallstep(-.075,.075,wax(p+L*u,tmp))*d/13.;
    }
    c+=power*vec3(.95,.437,.144)*exp(-vec3(2.17,3.23,5.01)*depth)*(.42+.58*sat(dot(n,l)))/(.24+d*d);
    c+=power*vec3(.39,.22,.085)*pow(sat(dot(re,l)),64.)/(.16+d*d);
    if(water<.025 && p.y>P-.088){
        vec3 dry=c;
        re=reflect(rd,n);
        float b=dot(p.xz-hub,re.xz);
        float u=clamp(-b/max(.001,dot(re.xz,re.xz)),0.,.7);
        float dw=.1,tip=0.;
        for(int i=-8;i<=8;i++){
            float wt,thread;
            float gap=strand(p+re*max(0.,u+.014*float(i)),wt,thread);
            if(gap<dw){tip=wt;dw=gap;}
        }
        c=vec3(.264,.141,.062)*power/(.42+1.6*d*d);
        c*=.23+.77*smoothstep(.018,.21,length(p.xz-hub));
        c*=.075+.925*smoothstep(-.007,.009,dw);
        float wall=0.;
        for(int i=1;i<=16;i++){
            float tmp;
            vec3 v=p+re*(.084*float(i));
            wall+=fallstep(-.074,.083,wax(v,tmp))*smoothstep(.04,.15,v.y-P);
        }
        c+=vec3(.528,.268,.082)*(1.-exp(-.64*wall))*power;
        c+=plume(p,re,2.)*(.06+.15*smoothstep(-.009,.009,dw));
        c+=vec3(.38,.068,.012)*smoothstep(.72,1.,tip)*fallstep(-.009,.008,dw);
        c=mix(c,dry,max(smoothstep(.0005,.024,water),fallstep(P-.08,P-.018,p.y)));
    }
    return c*(.45+.55*smoothstep(-.01,.154,p.y)+.45*smoothstep(1.01,1.13,length(p.xz))*fallstep(.08,.14,p.y));
}
// Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
vec3 sampleScene(vec2 frag){
    phase=TAU*fract(uTime/3.);
    wind=.235*sin(phase)+.112*sin(3.*phase+.3)+.046*cos(5.*phase);
    power=1.+.13*sin(phase*2.+1.)+.074*sin(5.*phase);
    WaxRunoffSpec spec=waxRunoffSpec();
    spec.wick=.30;spec.wickCurl=1.17;spec.seed=2.;
    braid=waxRunoffWickOf(waxRunoffStateOf(1.,P+.9,1.,spec),spec);
    braid.rw=.020;braid.rb=.027;
    fire=waxRunoffFlameOf(1.,P+.9,1.,spec);
    fire.base+=vec3(hub.x,0,hub.y);
    fire.height=1.01+.082*sin(phase*2.+.3)+.05*cos(phase*5.);
    fire.light=fire.base+vec3(.27*wind,.38*fire.height,.03*cos(phase*3.));
    bool macro=uCamMode==1;
    vec2 uv=(frag-.5*uResolution)/uResolution.y;
    vec3 target=vec3(0,macro?2.49:1.18,0);
    vec3 eye=normalize(macro?vec3(-.12,.573,1.):vec3(-.17,.534,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=target+eye*9.,rd=normalize(-9.*eye+(macro?2.30:4.98)*(uv.x*right+uv.y*cross(eye,right)));
    vec3 key=normalize(uLightMode==2?vec3(1,.12,.15):uLightMode==3?vec3(.3,.65,-1):vec3(-1,.83,.38));
    float floorT=(-.116-ro.y)/rd.y,t=5.4;
    bool hit=false,onWax=false;
    for(int i=0;i<365;i++){
        if(t>=floorT||t>12.)break;
        vec3 q=ro+rd*t;
        float candle=field(q),plate=dish(q);
        float h=min(candle,plate);
        if(h<.00077 || (i>330 && h<.002)){hit=true;onWax=candle<=plate;break;}
        t+=.52*h;
    }
    if(!hit)t=floorT;
    vec3 p=ro+rd*t;
    vec3 col=hit && onWax?shade(p,rd,key):table(p,rd,key);
    col+=plume(ro,rd,t)*(uLightMode==1?.045:1.);
    col*=1.-.51*dot(uv,uv);
    col=max(col,vec3(.003));
    col=col/(1.+col*.16);
    col=clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return pow(col,vec3(.45455));
}
void main(){
    vec2 o=vec2(.24,-.18);
    fragColor=vec4(.5*(sampleScene(gl_FragCoord.xy-o)+sampleScene(gl_FragCoord.xy+o)),1.);
}
