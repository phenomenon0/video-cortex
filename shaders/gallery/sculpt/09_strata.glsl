#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-09-strata
// =============================================================================
// 09 · strata — weathered sedimentary bedding: beds, laminae, cross-sets, joints
// =============================================================================
// Process. Sand settles in beds of uneven thickness, each built from laminae;
// beds laid by migrating dunes carry inclined foresets (cross-bedding) cut off
// flat by the bed above. Burial tilts (dips) and gently folds the stack. On
// exposure each bed weathers by its hardness: well-cemented beds stand out as
// ledges with a rounded top arris and an undercut underside; weak beds retreat
// into smooth concave scours. Vertical joints open into narrow cracks that
// notch the ledges, arrises lose chips, and contacts between hard beds open
// into thin bedding-plane partings.
//
// Section through the weathered face (outward → right, u = 0 is the core):
//
//            u=0     u=P
//   ────╮    │ ╭─────╮       hard bed: slab to u = P, top arris radius `chamfer`,
//       │    │ │     │  ← parting between two hard beds (thin slot, depth `parting`)
//   ────╯    │ ├─────┤
//            │ │      ╲      underside rounded by `undercut`·half-thickness
//            │ ╰─╮   ╱
//            │   ( ╮         soft bed: concave circular scour of depth S, meeting the
//            │   ( ╯         core exactly at the bed edges, so the column is continuous
//            │ ╭─╯
//
// Bedding coordinate z = dot(p, N) + fold(p) (world units); beds are the bands
// between jittered edges of z / thickness, so beds never reorder.
//
// v3 changes. v2 built the solid as one displacement `push` whose value jumped
// between joint blocks (blockVar, spall) and whose noise was re-seeded per bed,
// so the field was discontinuous (lip99 pinned at 2): beds read as separate,
// shifted discs, blocks detached and floated. v3 adds `strataSurface()`, a
// signed distance built from exact 2D pieces in (u, z): per hard bed a rounded
// slab (true distance), per soft bed a circular scour carved from the core, a
// capsule slot per open parting and per joint. Every piece is a continuous
// function of p, so there are no steps anywhere; joints and chips are carved
// only from the part of a ledge outside the core (u > 0), so no block can
// detach. Noise that shapes a bed is evaluated inside that bed's own piece, so
// its per-bed seed never creates a seam. blockVar and spall became smooth
// along-face variations (face retreat, arris chips) instead of per-block steps.
// `strata()` keeps its signature; `push` is now the continuous 1D profile of
// the same model (for materials or displacement use), `ledge` the prominence
// of the current bed. New spec fields `relief` and `undercut`, new result
// fields `z`, `thick`, `index`.
//
// Spec (StrataSpec) — amounts (0 = off). Supported extremes in brackets.
//                                                                     default
//   normal        bedding-plane normal (dip), non-zero                 (.06, 1, .03)
//   thickness     mean bed thickness, world units, > 0                 .14
//   thicknessVar  edge jitter, fraction of a bed             [0, .9]   .6
//   fold          fold amplitude, world units                [0, .2]   .04
//   foldLength    fold wavelength, world units, > 0                    3.5
//   laminae       max laminae per plane bed (min 3)          [3, 20]   9
//   crossBed      fraction of beds that are cross-bedded     [0, 1]    .3
//   crossSets     foresets in a cross-bedded bed, < 1 = none [0, 8]    4
//   crossDip      foreset slope relative to the bed (tan)    [0, 1]    .5
//   hardFrac      fraction of beds that are hard (ledges)    [0, 1]    .4
//   overhang      max ledge prominence / ledge thickness     [0, 1]    .45
//   crumble       face irregularity, fraction of prominence  [0, .6]   .3
//   chamfer       top arris radius, world units             [0, .05]   .012
//   recess        soft-bed scour depth, push units           [0, 1.5]  .55  (≤ .8·half-thickness)
//   fissile       lamina groove depth on soft beds, push u.  [0, .3]   .1   (≤ lamina/4)
//   parting       hard–hard contact parting depth, push u.   [0, 1]    .3
//   partingWidth  parting half-width, world units            [0, .02]  .006
//   jointSpacing  mean spacing of joint planes, world, > 0             .3
//   jointKeep     probability an optional joint plane exists [0, 1]    .35
//   jointedBeds   fraction of hard beds that are jointed     [0, 1]    .8
//   jointWidth    joint crack half-width, world units        [0, .02]  .007
//   jointDepth    crack depth, fraction of the prominence    [0, 1]    .7
//   spall         arris chip amount                          [0, 1]    .35
//   blockVar      slow along-face retreat, fraction of prom. [0, .6]   .3
//   relief        world units per push unit (ledge scale), ≥ 0         .07
//   undercut      underside rounding, fraction of half-thick [0, 1]    .6
//
// Result (Strata)
//   push     continuous outward displacement profile, push units: ≈ ledge on a
//            hard bed's face, −S/relief at a scour's deepest point
//   ledge    prominence of the current bed, push units (0 on soft beds)
//   bed      bed id 0..1;  hard  0..1 hardness (0 or .75..1);  y  bed-local height 0..1
//   lamina   lamina phase 0..1 (inclined inside cross-beds);  cross  1 in cross-bedded beds
//   joint    0..1 joint mask (hard jointed beds);  parting  0..1 bed-contact mask
//   block    block id 0..1 (bed × joint cell, material only);  spalled  0..1 chip mask
//   z        bedding coordinate, world;  thick  this bed's thickness;  index  bed index
//
// strataSurface(p, u, spec, out r) — signed distance of a weathered face whose
// unweathered core is the level set u = 0 (u = signed distance to the core,
// outward positive, |∇u| ≤ 1, world units). Hard beds stand up to
// min(hard·relief, overhang·thickness) proud of the core; soft beds scour
// inward. Only beds i−1, i, i+1 are evaluated; ledges farther away are bounded
// by the distance to the region they can occupy, so the field never
// over-estimates.
// Marching: Lipschitz ≈ (1 + |∇fold|)·(1 + G), G ≈ relief·(6·crumble + 3·blockVar
// + 2·recess) ≲ .3 with the defaults → STEP_SCALE ≈ .7 with an exact u.
// Cost: strata() 1 vnoise (fold) + ≤ 14 hash11; strataSurface() adds per
// window bed ≤ 3 vnoise and the joint search (2 × 8 hash11, once).
// =============================================================================

struct StrataSpec {
    vec3 normal;
    float thickness, thicknessVar, fold, foldLength;
    float laminae, crossBed, crossSets, crossDip;
    float hardFrac, overhang, crumble, chamfer, recess, fissile, parting, partingWidth;
    float jointSpacing, jointKeep, jointedBeds, jointWidth, jointDepth, spall, blockVar;
    float relief, undercut;
};

StrataSpec strataSpec() {
    return StrataSpec(vec3(.06, 1., .03),
                      .14, .6, .04, 3.5,
                      9., .3, 4., .5,
                      .4, .45, .3, .012, .55, .1, .3, .006,
                      .3, .35, .8, .007, .7, .35, .3,
                      .07, .6);
}

struct Strata { float push, ledge, bed, hard, y, lamina, cross, joint, parting, block, spalled, z, thick, index; };

float strata_edge(float i, float jitter) { return i + jitter * (hash11(i * .7071 + 3.3) - .5); }

// Hardness of bed k: 0 (soft) or .75..1 (hard), fixed per bed.
float strata_hardness(float k, float frac) {
    return hash11(k * 2.71 + 9.) < frac ? .75 + .25 * hash11(k * 3.37 + 1.) : 0.;
}

// Soft runs: consecutive soft beds weather as one scour. An edge breaks a run when a
// hard bed touches it, and at least every 6th edge, so any run is found within 5
// steps and every bed of a run reports the same run (no seam between soft beds).
bool strata_break(float e, float frac) {
    return mod(e, 6.) == 0. || strata_hardness(e - 1., frac) > 0. || strata_hardness(e, frac) > 0.;
}
vec2 strata_run(float j, float frac) {
    float a = j, b = j + 1.;
    for (int n = 0; n < 5; n++) { if (strata_break(a, frac)) break; a -= 1.; }
    for (int n = 0; n < 5; n++) { if (strata_break(b, frac)) break; b += 1.; }
    return vec2(a, b);
}

float strata_z(vec3 p, StrataSpec s) {
    vec3 N = normalize(s.normal);
    float fl = max(s.foldLength, 1e-3);
    return dot(p, N) + s.fold * (sin(TAU * dot(p.xz, vec2(.92, .38)) / fl) + .6 * vnoise(p.xz * .8) - .3);
}

// One joint set along coordinate u (in mean spacings). Planes sit at c + ±.45;
// one plane per group of three is always present, the others with probability
// `keep`. Returns (distance to the nearest present plane, index of the nearest
// present plane below u).
vec2 strata_joints(float u, float keep, float seed) {
    float n = floor(u), dist = 8., below = n - 6.;
    for (int k = -5; k <= 2; k++) {
        float c = n + float(k);
        float h = hash11(c * .917 + seed), g = floor(c / 3.);
        bool master = c == g * 3. + floor(hash11(g * 1.31 + seed) * 3.);
        if (!master && fract(h * 13.7) >= keep) continue;
        float pos = c + .9 * (h - .5);
        dist = min(dist, abs(u - pos));
        if (pos <= u) below = max(below, c);
    }
    return vec2(dist, below);
}

Strata strata_impl(vec3 p, StrataSpec s, out float jDistRaw, out bool hasJDist, out vec2 runOut, out float a0Out, out float a1Out, out float scourNOut) {
    jDistRaw = 8.; hasJDist = false;
    runOut = vec2(1e9); a0Out = 0.; a1Out = 0.; scourNOut = 0.;
    Strata r;
    float th = max(s.thickness, 1e-4), jit = clamp(s.thicknessVar, 0., .9);
    float z = strata_z(p, s);
    float t = z / th, i = floor(t), lo = strata_edge(i, jit), hi;
    if (t < lo) { hi = lo; i -= 1.; lo = strata_edge(i, jit); }
    else { hi = strata_edge(i + 1., jit); if (t >= hi) { i += 1.; lo = hi; hi = strata_edge(i + 1., jit); } }
    float thick = (hi - lo) * th, y = (t - lo) / (hi - lo);
    r.z = z; r.thick = thick; r.index = i; r.y = y;
    r.bed = hash11(i * 1.37 + 5.);
    r.hard = strata_hardness(i, s.hardFrac);

    // Laminae: plane beds get uneven laminae from a monotonic warp of the phase;
    // cross beds get a few inclined foresets along a per-bed current direction,
    // truncated by the bed edges.
    float hl = hash11(i * 4.13 + 2.);
    r.cross = hash11(i * 6.07 + 1.) < s.crossBed && s.crossSets >= 1. ? 1. : 0.;
    float nl = r.cross > .5 ? floor(s.crossSets) : floor(mix(3., max(s.laminae, 3.) + .99, hl));
    float phase;
    if (r.cross > .5) {
        float a = TAU * hl, along = dot(p.xz, vec2(cos(a), sin(a)));
        phase = nl * y + s.crossDip * along / thick;
    } else {
        phase = nl * y + .35 * sin(TAU * (.37 * nl * y + hl));
    }
    r.lamina = fract(phase);

    // Contact mask: thin band at every bed edge.
    float pw = max(s.partingWidth, 1e-4);
    r.parting = s.parting > 0. && s.partingWidth > 0. ? fallstep(0., 1.5 * pw, min(y, 1. - y) * thick) : 0.;

    // 1D profile of the same model as strataSurface (face value at this height).
    float P = min(r.hard * s.relief, s.overhang * thick);
    float S = 0., yr = y;                                           // scour of this bed's soft run
    if (r.hard == 0.) {
        vec2 run = strata_run(i, s.hardFrac);
        float a0 = strata_edge(run.x, jit) * th, a1 = strata_edge(run.y, jit) * th;
        yr = (z - a0) / (a1 - a0);
        scourNOut = vnoise(p.xz * 1.7 + run.x * 3.1);
        runOut = run; a0Out = a0; a1Out = a1;
        S = min(s.recess * s.relief * (.6 + .8 * scourNOut) * min(sqrt((a1 - a0) / th), 1.6), .4 * (a1 - a0));
    }
    float rb = clamp(s.undercut, 0., 1.) * .5 * thick, rt = min(s.chamfer, .45 * thick);
    float dz = y * thick, uz = (1. - y) * thick;
    float ret = 0.;                                                 // corner retreat of the rounded slab
    if (dz < rb) ret = rb - sqrt(max(rb * rb - (rb - dz) * (rb - dz), 0.));
    if (uz < rt) ret = max(ret, rt - sqrt(max(rt * rt - (rt - uz) * (rt - uz), 0.)));
    float rel = max(s.relief, 1e-4);
    r.ledge = P / rel;
    r.push = (max(P - ret, 0.) - S * sin(PI * yr)) / rel;

    // Joints: two vertical sets per hard bed, slightly wandering.
    r.joint = 0.; r.block = hash11(i * 5.3); r.spalled = 0.;
    float jointed = r.hard > 0. && hash11(i * 8.3 + 4.) < s.jointedBeds ? 1. : 0.;
    if (jointed > 0. && s.jointWidth > 0.) {
        float js = max(s.jointSpacing, 1e-3)*(.47+3.5*r.thick);
        float wob = .25 * (vnoise(p.xz * 3.) - .5);
        vec2 ju = vec2(dot(p.xz, vec2(.94, .34)), dot(p.xz, vec2(-.4, .92))) / js + wob + vec2(.36,-.57)*i;
        vec2 j1 = strata_joints(ju.x, s.jointKeep, 1.7), j2 = strata_joints(ju.y, s.jointKeep, 52.9);
        jDistRaw = min(j1.x, j2.x);
        hasJDist = true;
        float d = jDistRaw * js;
        r.joint = fallstep(0., 2.5 * s.jointWidth, d);
        r.block = hash13(vec3(j1.y, j2.y, i));
    }
    return r;
}

Strata strata(vec3 p, StrataSpec s) {
    float jd, a0, a1, sn; bool hj; vec2 ro;
    return strata_impl(p, s, jd, hj, ro, a0, a1, sn);
}

// Signed distance of a 2D rounded slab: x ≤ P, |y| ≤ hh; corner radius rt on
// top (y > 0), rb below. Exact; the two halves agree at y = 0.
float strata_slab(vec2 q, float P, float hh, float rt, float rb) {
    float rr = q.y > 0. ? rt : rb;
    vec2 d = vec2(q.x - P + rr, abs(q.y) - hh + rr);
    return length(max(d, 0.)) + min(max(d.x, d.y), 0.) - rr;
}

// Half-infinite strip |x| < w, y > y0 with a round end: exact distance.
float strata_slot(float x, float y, float y0, float w) {
    return y < y0 + w ? length(vec2(x, y - y0 - w)) - w : abs(x) - w;
}

float strataSurface(vec3 p, float u, StrataSpec s, out Strata r) {
    float jDistRaw, a0I, a1I, scourNI; bool hasJDist; vec2 runI;
    r = strata_impl(p, s, jDistRaw, hasJDist, runI, a0I, a1I, scourNI);
    float th = max(s.thickness, 1e-4), jit = clamp(s.thicknessVar, 0., .9), z = r.z, i = r.index;

    // Fissile lamina grooves in soft beds, faded out at the bed edges.
    float core = u;
    if (r.hard < 1. && s.fissile > 0. && s.relief > 0.) {
        float lamT = r.thick / max(r.cross > .5 ? floor(s.crossSets) : max(s.laminae, 3.), 1.);
        float fis = min(s.fissile * s.relief, .25 * lamT) * (1. - r.hard) * sin(PI * r.y);
        float g = .5 + .5 * cos(TAU * r.lamina);
        core = u + fis * g * g;
    }

    // Joint distance (two vertical sets), reused for the current bed, recomputed for adjacent slabs.
    float jd = 8.;
    bool jdReady = false;
    float js = max(s.jointSpacing, 1e-3);
    if (hasJDist) { js *= (.47+3.5*r.thick);
        jd = jDistRaw * js / (1. + 1.6 * js);
        jdReady = true;
    }
    bool canJoint = s.jointWidth > 0. && s.hardFrac > 0.;

    float ledges = 1e3, pMax = 0., chip = 0.;
    float eM1 = strata_edge(i - 1., jit) * th, e0 = strata_edge(i, jit) * th;
    float eP1 = strata_edge(i + 1., jit) * th, eP2 = strata_edge(i + 2., jit) * th;
    float zlo = eM1, zhi = eP2;
    float hM2 = strata_hardness(i - 2., s.hardFrac), hM1 = strata_hardness(i - 1., s.hardFrac);
    float h0 = r.hard, hP1 = strata_hardness(i + 1., s.hardFrac), hP2 = strata_hardness(i + 2., s.hardFrac);
    // The scour arc reaches `ext` past its run into the beds above and below, so the
    // contact under a ledge is already recessed (an undercut roof, no knife-edge rim).
    float ext = .3 * th * clamp(s.undercut, 0., 1.);
    for (int k = -1; k <= 1; k++) {
        float j = i + float(k);
        float z0 = k == -1 ? eM1 : (k == 0 ? e0 : eP1);
        float z1 = k == -1 ? e0  : (k == 0 ? eP1 : eP2);
        float hh = .5 * (z1 - z0), zc = .5 * (z0 + z1);
        float hard = k == -1 ? hM1 : (k == 0 ? h0 : hP1);
        vec2 q = vec2(u, z - zc);

        // Scour: a soft run (consecutive soft beds between two hard ones) weathers as one
        // smooth concave slope: a circular arc through (0, z_lo − ext) and (0, z_hi + ext)
        // of depth S. Each run is carved once: bed i's own run and any other run in the window.
        if (hard == 0. && s.recess > 0. && s.relief > 0.) {
            vec2 run = k == 0 ? runI : strata_run(j, s.hardFrac);
            if (k == 0 || run != runI) {
                float a0 = k == 0 ? a0I : strata_edge(run.x, jit) * th;
                float a1 = k == 0 ? a1I : strata_edge(run.y, jit) * th;
                float rh = .5 * (a1 - a0);
                float sn = k == 0 ? scourNI : vnoise(p.xz * 1.7 + run.x * 3.1);
                float S = max(min(s.recess * s.relief * (.6 + .8 * sn) * min(sqrt(2. * rh / th), 1.6), .8 * rh), 1e-4);
                float rc = rh + ext, rho = (rc * rc + S * S) / (2. * S);
                core = max(core, rho - length(vec2(u - rho + S, z - .5 * (a0 + a1))));
            }
        }

        // Hard bed: rounded slab, face wandering slowly (blockVar) and crumbled (crumble).
        if (hard > 0. && s.relief > 0.) {
            vec2 h2 = p.xz + j * vec2(3.7, 1.3);
            float vary = 1. - s.blockVar * smoothstep(.25, .75, vnoise(h2 * 1.8)) - s.crumble * vnoise(h2 * 6.5 + p.y);
            float P = min(hard * s.relief, s.overhang * 2. * hh) * max(vary, 0.);
            pMax = max(pMax, P);
            // Arris radii: a contact with another hard bed is only a fine bedding line (half the
            // chamfer); over a soft bed the underside is undercut by `undercut`·half-thickness.
            float hb = k == -1 ? hM2 : (k == 0 ? hM1 : h0);
            float ha = k == -1 ? h0  : (k == 0 ? hP1 : hP2);
            float rt = min(s.chamfer * (ha > 0. ? .5 : 1.), .9 * hh);
            float snapped=vnoise(h2*3.);
            float rb = hb > 0. ? min(.5 * s.chamfer, .9 * hh) : min(max(clamp(s.undercut*(.52+.96*snapped), 0., 1.) * hh, rt), .95 * hh);
            float led = strata_slab(q, P, hh, rt, rb);
            // Some hard–hard contacts open into a parting: a thin slot cut into the core.
            if (s.parting > 0. && s.partingWidth > 0. && hb > 0. && hash11(j * 3.91 + 2.2) < .5)
                led = max(led, -strata_slot(z - z0, u, -s.parting * s.relief * min(hard, hb), s.partingWidth));
            // Joint crack: notches the ledge from its face to (1 − jointDepth)·P, never into the core.
            if (canJoint && hash11(j * 8.3 + 4.) < s.jointedBeds) {
                if (!jdReady || k!=0) {
                    js = max(s.jointSpacing,1e-3)*(.47+7.*hh);
                    float wob = .25 * (vnoise(p.xz * 3.) - .5);
                    vec2 ju = vec2(dot(p.xz, vec2(.94, .34)), dot(p.xz, vec2(-.4, .92))) / js + wob + vec2(.36,-.57)*j;
                    jd = min(strata_joints(ju.x, s.jointKeep, 1.7).x, strata_joints(ju.y, s.jointKeep, 52.9).x) * js / (1. + 1.6 * js);
                    jdReady = k==0;
                }
                if (jd < 7.) led = max(led, -strata_slot(jd, u, P * (1. - clamp(s.jointDepth, 0., 1.)), s.jointWidth));
            }
            // Arris chips: noise blobs limited to a tube around the top and bottom arrises.
            if (s.spall > 0.) {
                float rc = (.35 + .5 * s.spall) * min(hh, P + rt);
                float tube = min(length(vec2(u - P, z - z1)), length(vec2(u - P, z - z0))) - rc;
                float needTube = max(.25 * rc - led, k == 0 ? .15 * rc : -1e9);
                if (tube < needTube) {
                    float fq = 4. / max(s.relief, .01);
                    float n = vnoise(p * fq + j * 5.1);
                    float blob = (1. - .45 * s.spall - n) / (2.6 * fq);
                    float c = smax(tube, blob, .3 * rc);
                    led = smax(led, -c, .25 * rc);
                    if (k == 0) chip = sat(-c / max(.3 * rc, 1e-4) + .5);
                }
            }
            ledges = min(ledges, led);
        }
    }
    // Ledges of beds outside the window lie in u < relief, z ∉ [zlo, zhi].
    float pOut = max(s.relief, 0.);
    float outside = length(max(vec2(u - pOut, min(z - zlo, zhi - z)), 0.));
    float k = .12 * min(r.thick, .5 * th);
    float d = ledges < 1e2 ? smin(core, ledges, k) : core;
    r.spalled = chip;
    return min(d, outside);
}

// Badlands • a raking light survey of an isolated erosional remnant
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
StrataSpec beds;
vec3 sun;
float n1(float x){return vnoise(vec2(x,13.27));}
float roughField(vec3 p){
    return .10*(vnoise(p*3.)-.5)+.041*(vnoise(p*8.)-.5)+.013*(vnoise(p*22.)-.5);
}
// Joint-bounded flanks and undercut, with taper from scree at the foot.
float column(vec3 p){
    vec2 v=p.xz+vec2(.091*p.y,.037*sin(p.y*4.));
    v.y*=1.13;
    float d=max(max(abs(v.x+.19*v.y),abs(.86*v.y-.42*v.x)),max(abs(.68*v.x+.68*v.y),abs(.93*v.y+.28*v.x)));
    // Sample fluting along the perimeter to keep the core radially solid.
    vec2 face=.54*v/max(.32,length(v));
    float z=strata_z(p,beds);
    float r=.54-.103*p.y+.25*max(-p.y-.35,0.)+.179*smoothstep(.81,1.045,z);
    r+=.063*sin(p.y*5.+1.2)+.137*(vnoise(face*4.3)-.5);
    // Differential retreat along weaker seams, and vertical runoff channels.
    r+=.067*(n1(z*9.7)-.5)+.023*(n1(z*33.)-.5);
    r-=.079*smoothstep(.45,.91,vnoise(face*8.+p.y*.52));
    r+=.024*(vnoise(vec3(face*9.,z*41.))-.5);
    d=max(d,dot(v,vec2(.87,.56))+.09*sin(4.*p.y)-.03);
    return d-r+1.05*roughField(vec3(face,p.y*.84));
}
float rock(vec3 p){
    float d=column(p);
    float top=strata_z(p,beds)-1.427+.68*roughField(p*1.7);
    if(max(d-.13,top)>.10)return max(d-.13,top);
    Strata r;
    return smax(strataSurface(p,d,beds,r),top,.035);
}
// Saltbush islands settle in pockets outside the mobile scree.
// Branch fans share an embedded root. The soil field supplies local elevation.
float shrub(vec2 p,float elevation){
    vec2 site=p+.15*vec2(vnoise(p*1.37),vnoise(p*1.72+32.));
    vec2 q=rot2(.31)*site/.61;
    vec2 id=floor(q);
    vec3 r=hash32(id+17.);
    vec2 c=(id+.5+.36*(r.xy-.5))*.61;
    vec2 a=rot2(.31)*site-c;
    float pocket=vnoise(c*.87);
    float wet=.58*vnoise(c*1.91)+.55*pocket+.16*r.x;
    float age=smoothstep(.33,.92,.42*pocket+.62*r.z);
    if(wet<.64||length(c)<1.02||r.z<.26)return max(.101,elevation-.2);
    float size=.028+.12*age;
    float d=length(a)-size;
    if(d>.024||elevation>.21)return max(d,elevation-.18);
    vec3 v=vec3(a.x,elevation,a.y)/size;
    float bush=length(v*vec3(3.,1.6,3.))-.65;
    for(int i=0;i<7;i++){
        if(float(i)>2.+age*5.)break;
        float f=float(i);
        vec3 h=hash32(id+f*3.586);
        vec3 axis=vec3(cos(f*(2.4+.42*r.y)+6.*r.x),.29+1.2*h.y+.34*r.y,sin(f*(2.4+.42*r.y)+6.*r.x));
        axis.x+=.34*r.z;axis=normalize(axis)*(.46+.62*h.z);
        float t=clamp(dot(v,axis)/dot(axis,axis),.0,1.);
        bush=min(bush,length(v-t*axis)-.053-(.065+.135*h.x)*t);
    }
    return size*bush+.024*(vnoise(vec3(p*83.,elevation*65.))-.4)+.009*(vnoise(vec3(p*190.,elevation*160.))-.48);
}
float ground(vec3 p,out bool leaf){
    vec2 v=p.xz;
    float base=p.y+1.034-.43*max(0.,1.39-length(v))+.087*smoothstep(.47,.93,vnoise(v*2.7))-.145*(vnoise(v*1.6)-.5)-.042*(vnoise(v*8.)-.5);
    // Angular debris sunk into a continuous fan.
    float outcrop=0.;
    for(int i=0;i<3;i++){
        float w=i==0?.55:i==1?.201:.068;
        vec2 q=rot2(float(i)*.94)*v/w;
        vec2 id=floor(q);
        vec3 h=hash32(id+float(i)*31.);
        vec2 a=fract(q)-.5-.32*(h.xy-.5);
        a=rot2(h.x*6.28)*a;
        float f=max(max(abs(a.x+.36*a.y),abs(a.y-.15*a.x)*(1.+.65*h.y)),abs(a.x-.83*a.y)*.82);
        f+=.034*(h.x-.5);
        outcrop=max(outcrop,w*max(0.,min(.07+.10*h.x+.19*a.x,.24+.083*h.y-f))*smoothstep(.34,.84,h.z)*smoothstep(.19,.69,vnoise(v*2.2)));
    }
    float twig=base>.27?base-.22:shrub(v,base);
    leaf=twig<base-outcrop;
    return min(base-outcrop,twig);
}
float ground(vec3 p){
    bool leaf;return ground(p,leaf);
}
float field(vec3 p){
    float radial=length(p.xz);
    if(radial>1.58 && p.y>-.49)return min(p.y+.63,radial-1.42);
    if(radial>1.58)return min(ground(p),radial-1.42);
    if(p.y>-.39)return min(rock(p),p.y+.39+.04);
    return min(rock(p),ground(p));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1.,-1.);
    float e=uCamMode==1?.00095:.0017;
    vec3 g=vec3(0);
    for(int i=0;i<4;i++){
        vec3 a=i==0?k.xyy:i==1?k.yyx:i==2?k.yxy:k.xxx;
        g+=a*field(p+e*a);
    }
    return normalize(g+vec3(0.,1e-9,0.));
}
float shadow(vec3 p){
    float t=.007,s=1.;
    for(int i=0;i<58;i++){
        // The primary march uses a guard plane at the top of the soil.
        // Only real surfaces can occlude the solar disc.
        vec3 q=p+t*sun;
        float h=length(q.xz)>1.5?length(q.xz)-1.23:rock(q);
        if(q.y<-.39)h=min(h,ground(q));
        else h=min(h,q.y+.63+.32*smoothstep(.8,1.4,length(q.xz)));
        float weight=1.-smoothstep(43.,58.,float(i));
        s=min(s,mix(1.,sat(12.*h/t),weight));
        if(h<.0004||t>3.7||p.y+t*sun.y>1.65)break;
        t+=max(.005,h*.57);
    }
    return smoothstep(.0,1.,s);
}
// A wash cutting between a projecting spur and the main escarpment.
float basin(vec3 p){
    vec2 q=vec2(.96*p.x-.28*p.z,-.28*p.x-.96*p.z);
    float x=q.x,z=q.y;
    float cliff=min(max(x+3.+.25*z,9.-z),max(4.5+.24*(z-14.)-x,14.-z-1.95*sin(x*.92+z*.18)));
    cliff=min(cliff,29.-z+4.*sin(x*.44));
    float top=-1.65+.83*smoothstep(15.,26.,z)+.78*smoothstep(8.,11.,x);
    float gully=abs(x-6.8+.33*(z-13.)+1.4*sin(z*.76));
    cliff=max(cliff,min(1.05-gully,20.-z));
    float joints=vnoise(q*1.31)-.5;
    cliff+=2.3*(vnoise(q*.43)-.5)+.72*joints+.19*(vnoise(p*3.)-.5);
    // Narrow cross fractures cut the shaded side. Wider, oblique clefts
    // separate blocks of the eastern spur and focus erosion below it.
    vec2 jointUV=x<0.?vec2(z+.3*x,x-.55*z)*2.1:vec2(.83*x-.48*z,z+.36*x)*1.23;
    float cut=smoothstep(.53,.91,vnoise(jointUV+vnoise(q*2.)*.28));
    float spur=max(abs(x-9.55+.32*z)*.85+.28*abs(z-17.),abs(z-17.)*.59)-1.17;
    float slot=abs(x-8.4-.22*(z-17.)+.53*sin(z*1.4));
    cliff=max(cliff,min(.43-slot,24.-z));
    cliff+=.39*cut+.19*(vnoise(q*5.2)-.5);
    float h=p.y+.032*x+.24*(vnoise(q*.54)-.5);
    h-=smoothstep(25.,39.,z)*(1.1+2.75*smoothstep(.36,.72,vnoise(q*.128))+.72*vnoise(q*.89));
    top+=.74*smoothstep(6.,9.,x)-.17*cut-.12*vnoise(q*2.5);
    float bed=(.053*n1(h*4.2)+.017*n1(h*13.))*smoothstep(.21,.67,vnoise(q*1.6))+.21*smoothstep(-1.8,-1.4,-h);
    float d=max(cliff+bed,h-top);
    d=min(d,max(spur+.55*cut+bed+.29*vnoise(q*3.)+.12*h+.11*vnoise(p*5.)+.42*smoothstep(.43,.79,vnoise(q*1.1)),h+.36+.49*cut+.11*(x-4.)+.38*vnoise(q*1.45)+.21*vnoise(q*3.8)));
    cliff=min(spur+.25*cut,cliff);
    float fan=p.y+4.8-.58*clamp(3.1-cliff,0.,3.2)-.45*vnoise(q*.57)-.21*vnoise(q*2.9)+.21*cut-.082*vnoise(q*9.);
    return min(d,fan);
}
float clouds(vec2 sky){
    // Wind advects two overlapping cloud banks, each fading at its wrap.
    float phase=fract(uTime/3.);
    float vapor=0.;
    for(int j=0;j<2;j++){
        float u=fract(phase+.5*float(j));
        vec2 q=sky*vec2(3.4,4.8)-vec2(1.04,.19)*u+float(j)*9.23;
        vapor+=(.5-.5*cos(TAU*u))*fbm(q+1.06*fbm(q*.74));
    }
    return vapor;
}
// Project the moving cloud layer along the light vector.
float transmission(vec3 p){
    vec2 uv=p.xz+sun.xz*((10.-p.y)/sun.y);
    return 1.-.46*smoothstep(.42,.67,clouds(vec2(dot(uv,vec2(.96,-.28)),-dot(uv,vec2(.28,.96)))*.10));
}
vec3 landscape(vec3 ro,vec3 rd){
    float y=rd.y;
    vec3 c=mix(vec3(.98,.73,.48),vec3(.034,.138,.235),smoothstep(-.14,.176,y));
    vec2 sky=vec2(dot(rd.xz,vec2(.96,-.28)),1.)/max(.14,y+.32);
    float vapor=clouds(sky);
    c=mix(c,vec3(.88,.77,.65)+.47*(vapor-.5),.84*smoothstep(.47,.67,vapor)*smoothstep(-.12,.14,y));
    if(y>.119)return c;
    float t=12.;
    for(int i=0;i<265;i++){
        vec3 p=ro+rd*t;
        if(p.y>6.||t>62.)break;
        float d=basin(p);
        if(d<.0015*t){
            float e=.00084*t;
            vec2 k=vec2(e,0);
            vec3 n=normalize(vec3(basin(p+k.xyy),basin(p+k.yxy),basin(p+k.yyx))-d+1.e-7);
            // Split weathered, exposed faces along the local grain.
            float wall=1.-smoothstep(.15,.86,n.y);
            vec3 ledge=vec3(p.xz*5.4,p.y*1.22);
            float fracture=vnoise(ledge+.34*vnoise(p*7.));
            float retreat=smoothstep(.39,.84,fracture)*wall;
            vec3 variation=noised(p*4.8).yzw*(.14+.32*retreat)+.18*noised(p*12.).yzw;
            n=normalize(n+variation-n*dot(n,variation));
            float f=fbm(p*7.)+.26*(vnoise(p*18.)-.5)+.09*(n1(p.y*26.)-.5);
            float occ=1.;
            for(int j=1;j<=12;j++){
                float l=.04*float(j*j);
                occ=min(occ,smoothstep(.0,.3,basin(p+n*.04+sun*l)/l));
            }
            vec3 clay=mix(vec3(.38,.11,.055),vec3(.69,.36,.19),sat(n.y));
            clay*=1.-.34*retreat-.15*wall*(1.-smoothstep(.15,.6,f));
            float debris=smoothstep(.44,.78,vnoise(p*3.)+.35*(f-.5));
            clay*=1.+(.31*debris-.23)*sat(n.y);
            vec3 col=clay*(vec3(.27,.31,.45)+vec3(1.35,1.,.72)*sat(dot(n,sun))*occ*transmission(p))*(.54+.92*f);
            return mix(mix(vec3(.285,.331,.416),c,smoothstep(39.,61.,t)),col,exp(-.016*(t-8.))*(1.-smoothstep(43.,61.,t)));
        }
        t+=.29*d;
    }
    return c;
}
vec3 shade(vec3 p,vec3 rd){
    vec3 n=normalAt(p);
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.012*float(i*i);
        ao-=.175*sat(1.-field(p+t*n)/t);
    }
    float vis=shadow(p+n*.006)*transmission(p);
    bool leaf; bool soil=ground(p,leaf)<.0015;
    Strata r=strata(p,beds);
    // Filter the sand at the grazing footprint of the ground plane.
    vec2 sandUV=rot2(.83)*p.xz;
    float grain=soil?vnoise(sandUV*147.):vnoise(p*217.);
    float weather=fbm(p*9.)+.14*(grain-.5);
    float pigment=vnoise(vec3(p.xz*5.,r.z*95.+weather*1.7));
    float stripe=fallstep(.0,.19,abs(r.lamina-.5))*smoothstep(.22,.61,min(weather,pigment));
    vec3 albedo=mix(vec3(.34,.083,.037),vec3(.61,.232,.089),r.bed);
    albedo=mix(albedo,vec3(.69,.449,.253),r.hard*.72);
    albedo*=.61+.55*weather+.26*pigment-.11*stripe-.22*r.joint-.18*r.parting;
    float mineral=fbm(vec3(p.xz*5.,r.z*33.));
    float sand=vnoise(vec3(p.xz*36.,r.z*315.+3.*weather));
    albedo*=.85+.30*sand;
    albedo*=.61+.79*mineral;
    albedo=mix(albedo,vec3(.19,.073,.042),.57*smoothstep(.52,.73,fbm(vec3(p.xz*17.,p.y*3.))+.15*(grain-.5)));
    float cement=smoothstep(.35,.72,pigment)*r.hard;
    albedo*=.91+.18*cement+.125*smoothstep(.44,.81,grain);
    if(soil)albedo=vec3(.44,.205,.103)*(.55+weather)*(.72+.56*vnoise(p*22.));
    if(soil&&leaf)albedo=mix(vec3(.09,.078,.043),vec3(.29,.287,.169),sat(.36+.38*n.y+.57*(grain-.5)));
    if(soil&&leaf)albedo*=1.17+.55*vnoise(p*3.);
    vec3 grit=.16*noised(p*52.).yzw+.108*noised(p*146.).yzw+.056*noised(p*234.).yzw;
    if(soil)grit=.195*noised(vec3(sandUV*48.,3.14)).ywz+ .065*noised(vec3(sandUV*79.,1.71)).ywz;
    vec3 m=normalize(n+grit-n*dot(grit,n));
    float lit=sat(dot(m,sun));
    vec3 amb=mix(vec3(.29,.176,.132),vec3(.245,.35,.54),sat(.56+.5*m.y));
    vec3 col=albedo*(amb*(.055+ao*ao)+vec3(1.55,1.15,.81)*lit*vis);
    return col*(.84+.32*grain);
}
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md
vec3 expose(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    beds=strataSpec();
    beds.thickness=.19;beds.thicknessVar=.82;beds.hardFrac=.46;
    beds.relief=.103;beds.overhang=.87;beds.jointSpacing=.273;
    beds.jointedBeds=.95;beds.crumble=.15;beds.blockVar=.41;beds.spall=.31;beds.undercut=.78;beds.jointWidth=.0026;beds.partingWidth=.0014;beds.fold=.029;
    beds.normal=vec3(.096,1.,-.018);
    // The camera and light stay fixed through the cloud cycle.
    float az=-1.18;
    sun=normalize(vec3(sin(az),.61,cos(az)));
    if(uLightMode==2)sun=normalize(vec3(-1.,.24,.18));
    if(uLightMode==3)sun=normalize(vec3(.5,.68,-1.));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 target=uCamMode==1?vec3(-.04,.02,.48):vec3(.40,.155,0.);
    vec3 eye=normalize(vec3(.29,.115,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 ro=target+eye*5.4;
    vec3 ray=normalize(-eye*5.4+(uv.x*right+uv.y*up)*(uCamMode==1?1.25:3.52));
    float t=2.95,prev=t,closest=1.,nearT=t;
    bool hit=false;
    for(int i=0;i<340;i++){
        vec3 p=ro+ray*t;
        float h=field(p);
        if(h<closest){ closest=h; nearT=t; }
        if(h<(uCamMode==1?.00043:.00062)){
            if(h<0.)for(int b=0;b<5;b++){
                float mid=.5*(prev+t);
                if(field(ro+mid*ray)<0.)t=mid;else prev=mid;
            }
            hit=true;break;
        }
        prev=t;t+=h*.405;
        if(t>9.)break;
    }
    // At a grazing silhouette accept the closest subpixel approach if the
    // march used all of its samples before clearing the foreground.
    if(!hit && t<=9. && closest<.00135){ hit=true;t=nearT; }
    vec3 c=hit?shade(ro+ray*t,ray):landscape(ro,ray);

    c=expose(c*(.85-.26*dot(uv,uv)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
