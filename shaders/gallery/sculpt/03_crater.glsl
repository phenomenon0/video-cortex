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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-03-crater
// =============================================================================
// 03 · crater — impact craters with size-dependent morphology, and a crater field
// =============================================================================
// Process. A hypervelocity impact excavates a transient bowl and throws its
// contents out as an ejecta blanket whose thickness falls off ~ r⁻³, with
// bright rays of finely pulverised rock streaking far beyond. Small craters stay
// simple paraboloid bowls (depth ≈ 0.2 D). Above a transition size gravity wins:
// the walls collapse into slump terraces, the floor goes flat and shallow and
// the rebounding centre freezes into a central peak. The rim is never a circle:
// it is scalloped by wall failures and its crest height wanders. Afterwards
// micrometeorite gardening degrades everything: rims soften, floors infill,
// rays darken ("space weathering"), and later impacts *overwrite* the older
// surface inside their rims.
//
//  complex (R ≫ transition)                     simple (R ≪ transition)
//      rim                          rim               rim         rim
//   ejecta ╭╮ terraces       peak  ╭╮ ejecta       ___╭╮         ╭╮___
//   ‾‾‾‾‾‾‾╯ ╲_                ╱╲     ╰‾‾‾‾‾          ╲       ╱
//              ╲__         __╱  ╲__                    ╲_____╱
//                 ╲_______╱  floor
//
// crater(q, R, age, seed, spec)  — one crater, q = offset from its centre.
//   Profile over x = |q| / R(θ), where R(θ) is the scalloped rim radius:
//   interior  D·mix(x² − 1, flat floor + terraced wall, m) + rimH·x⁴ + peak
//   exterior  rimH·x⁻³ · blanket fade      (continuous with the interior at x = 1)
//   crest     smin(interior, exterior, k(age))  — rounded, more so when old
//   infill    smax(·, −D·(1 − infill·age))      — old floors fill up flat
//   m = morphology blend simple → complex by R / transition.
//   Terraces are slump blocks: each bench tilts back toward the wall it slid
//   from and ends in an arcuate scarp whose position wanders around the rim;
//   bench surfaces carry slump hummocks.
//
// craterStamp(hOld, c) = hOld·(1 − c.cover) + c.h — the overwrite rule: inside
//   its rim a crater replaces the older relief instead of adding to it.
//
// craterField(x, spec) — power-law scatter over octaves of halving cells,
//   largest first. Each crater's relief is split into its depression
//   (min(h, 0): bowl, walls) and its raised part (max(h, 0): rim, blanket).
//   A younger crater overwrites the whole relief of its own octave under its
//   cover, and truncates the raised part (rims, blankets) of every larger, older
//   crater under its cover, so its own rim is continuous and the older rim stops
//   at it; larger depressions are kept as the slope the small crater sits on.
//   An older crater under a younger one's cover is hidden (destroyed).
//
// v3 changes.
//   · Overwrite across octaves (above). v2 only stamped within an octave and
//     added smaller craters on top of the larger relief, so an older large rim
//     ran straight through a younger small crater (conflicting rims).
//   · Crest rounding never drops below .45·rimH (v2: .15·rimH when fresh), and
//     simple-crater depth/R is .36 (v2 .42): no knife-edge "paper" rims; the
//     near rim of a fresh crater no longer grazes the march into a dark outline.
//   · Slump terraces with back-tilted benches, wandering arcuate scarps and
//     hummocky bench surfaces instead of smooth concentric steps.
//   · Ejecta hummocks are isotropic (v2 sampled them in polar coordinates,
//     which drew radial ridges that crossed younger craters); rays are albedo
//     only. High-frequency rim scallop reduced (.4 weight, 5 lobes) to bound
//     the angular slope.
//   · New result field `zone`: lower bound of the horizontal distance to the
//     nearest crater disc r < 1.5·R·(1 + scallop) (walls, rim, cover fade);
//     outside those discs only the gentle blanket slope applies, so a caller can use a
//     two-zone march bound (see 03 scene).
//   Supported extremes: depth [0, .5], complexDepth [0, .4], rim [0, .2],
//   floorFrac [0, .9], peak [0, 1], terraces [0, 5], scallop [0, .15],
//   ejecta [1.2, 3], hummock [0, .6], rays [0, 1], infill [0, 1]; field octaves
//   [0, 6], density [0, 1]. Heightfield slope inside the discs ≤ ≈ 1.2 for simple
//   craters, ≤ ≈ 3 on terrace scarps (worst case), ≤ ≈ .2 outside the discs.
//
// CraterSpec — amounts (0 = off): depth, complexDepth, rim, peak, terraces,
// scallop, hummock, rays, infill. Scales marked > 0 / > 1 are required.
//                                                                    default
//   depth        simple-crater depth / R                              .36
//   complexDepth complex-crater depth / R                             .24
//   transition   radius where morphology turns complex, world, > 0    .5
//   rim          rim height / R                                       .085
//   floorFrac    complex flat-floor radius / R              [0, 1)    .42
//   peak         central peak height / depth                          .5
//   terraces     slump terraces on complex walls, 0 = smooth wall     3
//   scallop      rim-radius irregularity, fraction of R     [0, .15]  .06
//   ejecta       blanket and ray reach, radii, > 1 (≥ 1.5 advised)    2.6
//   hummock      ejecta hummock amplitude / rim height                .3
//   rays         ray contrast 0..1                                    .6
//   infill       floor infill fraction at age 1                       .55
//
// Crater (result; also returned by craterField)
//   h          height, world units if R is world units
//   cover      overwrite weight, 1 inside the rim → 0 at 1.45 radii (v3: v2 faded over
//              .92–1.12, which cut an older bowl at the rim into a cliff; the
//              wider fade is the young blanket filling it)
//   interior   0..1 bowl/floor mask;  rim  0..1 crest mask
//   ejecta     0..1 normalised blanket thickness;  rays  0..1 ray mask
//   fresh      1 − age of the crater that owns this surface (0 = old regolith)
//   zone       distance to the nearest steep disc (≤ 0 inside one), world (v3)
//
// CraterFieldSpec — amounts (0 = off): density (no craters), octaves.
//   cell       largest-octave cell size (world units), > 0            2.4
//   octaves    0..6 octaves of halving cells                          5
//   density    crater probability per cell at the largest octave      .4
//   sfd        cumulative size–frequency slope b, N(>R) ∝ R⁻ᵇ         2.2
//   radius     radius range (min, max) as fraction of the cell, > 0   (.12, .34)
//   crater     CraterSpec for every crater
//
// Cost: crater() = 4 vnoise (rim lobes, scarp shift, peak lumps / slump
// hummocks) + 1 inside the blanket (hummocks) + 2 for young craters (rays);
// nothing beyond the blanket. craterField() = octaves × 9 hash32; only cells
// whose blanket reaches x pay for crater(). 3×3 is sufficient: a centre lies in
// the inner half of its cell, so a cell two away is ≥ 1.25 cells off, and
// radius·ejecta·(1 + scallop) ≤ .34·2.6·1.15 < 1 cell.
// =============================================================================

struct CraterSpec {
    float depth, complexDepth, transition, rim, floorFrac, peak, terraces;
    float scallop, ejecta, hummock, rays, infill;
};

CraterSpec craterSpec() {
    return CraterSpec(.36, .24, .5, .085, .42, .5, 3., .06, 2.6, .3, .6, .55);
}

struct Crater { float h, cover, interior, rim, ejecta, rays, fresh, zone; };

const int CRATER_MAX_OCTAVES = 6;

struct CraterFieldSpec {
    float cell;
    int octaves;
    float density, sfd;
    vec2 radius;
    CraterSpec crater;
};

CraterFieldSpec craterFieldSpec() {
    return CraterFieldSpec(2.4, 5, .4, 2.2, vec2(.12, .34), craterSpec());
}

// Seamless angular noise: value noise sampled on a circle of radius `lobes`
// has about `lobes` features around the crater and no seam at θ = ±π.
float crater_ring(vec2 dir, float lobes, float seed) { return vnoise(dir * lobes + seed * vec2(37.1, 91.7)); }

// Terraced complex wall over w ∈ [0, 1]: n slump blocks. Each block is a bench
// tilted back toward the wall (g dips by ≈ 2.5% of a block) ending in a scarp
// (g' ≤ 2.1); g(0) = 0 and g(1) = 1, so (i + g)/n is continuous. The angular `shift`
// (0..1) makes the scarps wander around the rim (arcuate slump scars); its
// 4w(1 − w) envelope pins floor edge and crest, and its amplitude .2·min(n, 3)
// keeps dt/dw ≥ .2·n > 0. n < 1 means no terraces: the plain wall w.
float crater_wall(float w, float terraces, float shift) {
    float n = floor(terraces);
    if (n < 1.) return w;
    float t = n * w + .2 * min(n, 3.) * shift * 4. * w * (1. - w);
    float i = floor(t), f = t - i, f2 = f * f;
    return (i + f2 + .1 * (f2 - f)) / n;
}

Crater crater(vec2 q, float R, float age, float seed, CraterSpec s) {
    Crater c = Crater(0., 0., 0., 0., 0., 0., 0., 0.);
    float r = length(q), sc = clamp(s.scallop, 0., .5);
    c.zone = r - 1.5 * R * (1. + sc);
    float reach = max(s.ejecta, 1.01);
    if (r > R * reach * (1. + sc)) return c;                    // beyond any influence

    vec2 dir = q / max(r, 1e-6);
    float hi = crater_ring(dir, 5., seed + .37);
    float lo = sc > 0. ? crater_ring(dir, 2.5, seed) : 0.;
    float Rt = R * (1. + sc * (1.6 * lo + .4 * hi - 1.));        // scalloped rim radius
    float x = r / Rt;

    float m = s.transition > 0. ? smoothstep(.7, 1.6, R / s.transition) : 1.;   // simple → complex
    float D = R * mix(s.depth, s.complexDepth, m) * (1. - .35 * age);    // gardening shallows old bowls
    float rimH = R * s.rim * (.75 + .5 * hi) * (1. - .6 * age);

    // Interior, in units of D.
    float simple = x * x - 1.;
    float complx = simple, pk = 0., slump = 0.;
    if (m > 0.) {
        float ff = clamp(s.floorFrac, 0., .95);
        float w = sat((x - ff) / (1. - ff));
        bool onWall = s.terraces >= 1. && w > 0. && w < 1.;
        float wt = onWall ? crater_wall(w, s.terraces, .65 * crater_ring(dir, 7., seed + .71) + .35 * crater_ring(dir, 15., seed + .29)) : w;
        complx = wt * wt - 1.;
        bool needPk = s.peak != 0. && r < R * 1.1;
        if (needPk || onWall) {
            float lump = vnoise(q / R * 5. + seed * 7.);
            if (needPk) pk = s.peak * m * exp(-r * r / (R * R * (.035 + .035 * lump))) * (.5 + lump);
            if (onWall) slump = m * (.08 * (lump - .5) + .03 * (vnoise(q / R * 16. + seed * 3.) - .5)) * 4. * w * (1. - w);
        }
    }
    float x2 = x * x;
    float inside = D * (mix(simple, complx, m) + pk + slump) + rimH * x2 * x2;
    // Exterior: r⁻³ blanket fading to zero at the reach, with isotropic hummocks.
    float fade = sat((reach - x) / (reach - 1.));
    float blanket = fade * fade / (x * x * x + 1e-3);
    float hum = 0.;
    // Faded in smoothly (x from 1, blanket from .02) so the blanket has no crease.
    float hw = s.hummock != 0. ? smoothstep(1., 1.2, x) * smoothstep(.02, .06, blanket) : 0.;
    if (hw > 0.) hum = s.hummock * hw * (vnoise(q / R * 3.5 + seed * 13.) - .5) * (1. - age);
    float outside = rimH * blanket * (1. + hum);

    // Crest and infill blends; a zero blend radius (no rim, fresh floor) is a plain min/max.
    float kc = rimH * mix(.45, 1.5, age);
    // ki stays below the floor depth, so the infill blend never reaches the datum
    // outside (v2: a faint crease at the blanket reach of old craters).
    float ki = min(D * .5 * age, .8 * D * (1. - s.infill * age));
    c.h = kc > 0. ? smin(inside, outside, kc) : min(inside, outside);
    float fill = -D * (1. - s.infill * age);
    c.h = ki > 0. ? smax(c.h, fill, ki) : max(c.h, fill);

    c.cover = fallstep(.9, 1.45, x);
    c.interior = fallstep(.82, .98, x);
    float e = (x - 1.) * 7.;
    c.rim = exp(-e * e);
    c.ejecta = x > 1. ? blanket : 0.;
    // Rays (albedo only): angular streaks thresholded harder with distance so they
    // thin out. Space weathering erases them fast and small craters only get a
    // bright halo (c.fresh), so only young, larger craters pay for the ray noise.
    float young = (1. - age) * (1. - age) * (1. - age) * smoothstep(.2, .7, R / max(s.transition, 1e-3));
    if (s.rays != 0. && x > 1.02 && young > .02) {
        float ray = .65 * crater_ring(dir, 22., seed + .71) + .35 * crater_ring(dir, 55., seed + .13);
        c.rays = s.rays * young * linstep(1.02, 1.4, x) * fade * smoothstep(.45 + .05 * x, .7 + .05 * x, ray);
    }
    c.fresh = (1. - age) * max(c.cover, sat(blanket * 1.5));
    return c;
}

float craterStamp(float hOld, Crater c) { return hOld * (1. - c.cover) + c.h; }

Crater craterField(vec2 x, CraterFieldSpec s) {
    Crater f = Crater(0., 0., 0., 0., 0., 0., 0., 1e3);
    float bowls = 0., raised = 0., size = s.cell;
    float ownerAge = 1.01, ownerCover = 0.;                       // youngest crater covering x so far
    float prob = s.density, probGrowth = exp2(s.sfd - 2.);       // 4× cells per octave already gives b = 2
    float sc = clamp(s.crater.scallop, 0., .5), reach = max(s.crater.ejecta, 1.01) * (1. + sc);

    for (int o = 0; o < CRATER_MAX_OCTAVES; o++) {
        if (o >= s.octaves) break;
        float ob = 0., orr = 0.;                                 // this octave's depressions / raised relief
        vec2 cell = floor(x / size);
        for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
            vec2 g = cell + vec2(i, j);
            vec3 h = hash32(g + float(o) * 57.31);
            if (h.z >= prob) continue;
            float u = h.z / prob;                                // reuse the occupancy draw as a fresh uniform
            vec2 centre = (g + .25 + .5 * h.xy) * size;
            float R = size * mix(s.radius.x, s.radius.y, u * u * u);
            float rr = length(x - centre);
            f.zone = min(f.zone, rr - 1.5 * R * (1. + sc));
            if (rr > R * reach) continue;                        // beyond its reach
            float age = fract(h.x * 7.13 + h.y * 3.71);
            Crater c = crater(x - centre, R, age, h.x + float(o), s.crater);

            // Younger than the current owner → overwrite; older → destroyed under its cover.
            float v = smoothstep(0., .06, ownerAge - age);
            float hide = 1. - ownerCover, cv = c.cover * v;
            float cb = min(c.h, 0.), cr = max(c.h, 0.);
            ob = mix(ob + cb * hide, ob * (1. - c.cover) + cb, v);
            orr = mix(orr + cr * hide, orr * (1. - c.cover) + cr, v);
            raised *= 1. - cv;                                   // older, larger rims stop at this crater
            float wv = mix(hide, 1., v);
            f.interior = mix(f.interior, c.interior, c.cover * wv);
            f.rim = max(f.rim * (1. - cv), c.rim * wv);
            f.ejecta = max(f.ejecta * (1. - cv), c.ejecta * wv);
            f.rays = max(f.rays * (1. - cv), c.rays * wv);
            f.fresh = max(f.fresh * (1. - cv), c.fresh * wv);
            ownerAge = mix(ownerAge, age, cv);
            ownerCover = max(ownerCover, cv);
        }
        bowls += ob; raised += orr;
        // Craters outside the 3×3 block: centre ≥ 1.25 cells away, disc ≤ 1.5·(1 + sc)·radius.y cells.
        f.zone = min(f.zone, (1.25 - 1.5 * (1. + sc) * s.radius.y) * size);
        size *= .5;
        prob = min(prob * probGrowth, 1.);
    }
    f.h = bowls + raised;
    f.cover = ownerCover;
    return f;
}


// Oblique survey of a young complex crater. Distances in primary rim radii.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform float uOpen;
out vec4 fragColor;

float ridge(vec2 p){
    float a=0.,amp=.52;
    for(int i=0;i<5;i++){
        a+=amp*(.4-abs(vnoise(p)*2.-1.));
        p=mat2(1.66,1.32,-1.32,1.66)*p+12.7;
        amp*=.51;
    }
    return a;
}
// Secondary bowls and degraded rims. The entire fade fits inside each cell.
float pits(vec2 p,float size,float density){
    vec2 g=p/size;
    vec3 id=hash32(floor(g)+31.);
    if(id.z>density)return 0.;
    float a=hash12(floor(g)+.71);
    float r=.046+.224*a*a*a;
    vec2 q=fract(g)-.5-(id.xy-.5)*(1.-3.66*r);
    float d=length(q)/r;
    d*=1.+.085*(vnoise(q*14.+id.xy*47.)-.5);
    if(d>1.74)return 0.;
    float old=fract(id.y*13.2);
    vec2 axis=vec2(cos(6.28*id.x),sin(6.28*id.x));
    float wear=smoothstep(-.6,.65,dot(q/r,axis));
    d*=1.+old*.17*wear;
    float lip=.076*(1.-old*.74);
    float h=smin((d*d-1.)*.34+lip,lip*fallstep(1.,1.74,d),.035+.09*old);
    return r*size*(1.-.89*wear*old)*smoothstep(.0,.32,a)*smax(h,-.34+.24*old,.05);
}
float satellite(vec2 p,float R,float age){
    if(dot(p,p)>3.61*R*R)return 0.;
    CraterSpec s=craterSpec();
    s.ejecta=1.74;
    s.rays=0.;
    return crater(p,R,age,age+.41,s).h;
}
// Embedded breccia. Two intersecting sets of joint faces and a tilted cap.
// |q| <= sqrt(2)*R for any contact, inside the reserved 1.45 R margin.
float breccia(vec2 p,float spacing,float load){
    vec2 g=p/spacing;
    vec3 id=hash32(floor(g)+5.72);
    float size=.065+.225*id.x*id.x;
    vec2 q=(fract(g)-.5-(id.yz-.5)*(1.-2.90*size))/size;
    if(dot(q,q)>2.)return 0.;
    q=rot2(6.28*id.z)*q;
    float sides=max(abs(q.x),abs(q.y)*(1.+id.y));
    sides=max(sides,abs(q.x*.76+q.y*.65)*1.18);
    sides=max(sides,abs(.56*q.x-.83*q.y)*1.11);
    float top=.42+.23*q.x-.15*q.y+.19*(vnoise(q*2.+id.xy)-.5);
    return spacing*size*max(0.,smin(top,(1.-sides)*1.15,.19))*load;
}
// Oblique throw, strongest downrange with a weaker counter-fan.
float throwField(vec2 p,vec2 dir,float r){
    float axis=dot(dir,vec2(-.915,-.404));
    float fan=smoothstep(.47,.96,axis)+.57*smoothstep(.73,.995,-axis);
    if(fan<=0. || r<.96)return 0.;
    float strand=.6*vnoise(dir*11.+p*1.8+4.)+.4*vnoise(p*6.+dir*9.);
    float range=fallstep(1.12,1.72+1.6*fan,r);
    return fan*range*smoothstep(.96,1.28,r)*smoothstep(.29,.71,strand);
}
float ground(vec2 p){
    float r=length(p);
    vec2 dir=p/max(.01,r);
    CraterSpec s=craterSpec();
    s.terraces=0.; s.peak=0.; s.rays=0.;s.scallop=.098;s.floorFrac=.34; s.complexDepth=.219;
    vec2 q=p+.029*vec2(fbm(6.*p),fbm(6.*p+21.))-.014;
    Crater c=crater(q,1.,.085,.37,s);
    float h=c.h;
    // Separately faulted scarps and inward-translated foot blocks.
    if(r>.29 && r<1.15){
        float sector=vnoise(p*3.21+14.);
        float collapse=smoothstep(.28,.66,sector);
        float fault=vnoise(p*7.+3.);
        float w=r+.08*(fbm(p*5.)-.5)+.037*(fault-.5);
        float upper=w+.032*(vnoise(p*18.+15.)-.5)+.045*(sector-.48);
        float lower=w+.052*(vnoise(p*16.)-.5)+.09*(fbm(p*3.+19.)-.5);
        float apron=fallstep(.34,.78,lower)*smoothstep(.29,.51,r);
        float stepA=smoothstep(.621,.679,lower)-smoothstep(.48,.79,lower);
        float stepB=smoothstep(.813,.865,upper)-smoothstep(.69,.98,upper);
        h+=fallstep(.94,1.15,r)*(.051*stepA*(1.-collapse)+.055*stepB*(.3+.7*collapse)
           +.029*apron*(.15+sector)+.029*sector*smoothstep(.52,.81,w)*fallstep(.8,1.03,w));
    }
    float outer=smoothstep(.98,1.51,r);
    float wall=smoothstep(.31,.72,r)*fallstep(1.,1.48,r);
    float bed=fbm(p*2.2+17.)-.48;
    h+=outer*(.073*bed+.006*ridge(7.*p));
    if(r<1.5){
        float fractures=ridge(p*14.+dir*2.);
        h+=wall*(.013*fractures+.037*(fbm(7.*p)-.48));
        if(r<.46){
            // Uplifted ridge cut by an oblique fracture and flanked by a lower spur.
            vec2 t=p+.056*(vec2(fbm(p*9.+2.),fbm(p*12.+19.))-.49);
            vec2 b=rot2(.78)*(t+vec2(.036,-.012));
            float u=.156-length(b*vec2(.58,1.02));
            vec2 spur=rot2(-.82)*(t-vec2(.091,.059));
            u=smax(u,.078-length(spur*vec2(.48,.83)),.065);
            u=smax(u,.055-length(t-vec2(-.14,-.082))*.64,.041);
            u-=.018*fallstep(.002,.022,abs(b.x+.47*b.y+.022*vnoise(t*26.)-.054));
            h+=smax(0.,u+.028*ridge(p*13.+8.)+.011*ridge(p*23.),.043)*fallstep(.31,.45,r);
        }
    }
    h+=mix(.0014,.005,max(wall,outer*.55))*(fbm(p*43.)-.48);
    // Remnant highland basin cut off by the continuous ejecta.
    vec2 old=p-vec2(-1.52,.34);
    vec2 young=p-vec2(-1.31,1.13);
    float relic=satellite(old+.054*vec2(bed,fbm(p*5.)-.5),.73,.94);
    float gouge=satellite(p-vec2(-1.1,.96),.308,.71);
    relic=mix(relic,-.031,fallstep(.24,.49,length(p-vec2(-1.1,.96))))+gouge;
    float cover=fallstep(.92,1.52+.32*bed,r);
    h+=relic*(1.-cover);
    h=mix(h,-.05,fallstep(.15,.327,length(young)))+satellite(young,.156,.04);
    h+=satellite(p-vec2(1.63,-1.58),.43,.77);
    float bombardment=smoothstep(.32,.64,fbm(p*1.78+8.));
    h+=smoothstep(.2,.33,length(young))*outer*bombardment*pits(rot2(.45)*p+4.,1.03,.19);
    h+=mix(.04,bombardment,outer)*smoothstep(.14,.27,length(young))*pits(rot2(-.41)*p+3.7,.42,.56);
    h+=smoothstep(.13,.24,length(young))*mix(.018+.22*bombardment,.23+.77*bombardment,outer)*pits(rot2(.91)*p+1.,.132,.48);
    float plume=throwField(p,dir,r);
    h+=.017*plume*(.4+vnoise(p*9.))/max(r*r,1.);
    float spall=fallstep(.16,.36,length(young))*smoothstep(.092,.17,length(young));
    h+=spall*(.006*ridge(young*24.)+.009*(vnoise(young*12.)-.5));
    float rubble=max(spall*.56,max(wall*.82,plume*.62))*smoothstep(.32,.66,vnoise(p*6.+77.));
    h+=breccia(rot2(.29)*p,.067,rubble);
    h+=breccia(rot2(-.72)*p,.032,rubble);
    return h;
}
float fine(vec2 p){
    return ground(p)+.00046*ridge(p*134.)+pits(p+1.71,.062,.21);
}
float shadow(vec2 p,float h,vec3 l){
    float t=.002,sh=1.;
    for(int i=0;i<104;i++){
        float d=h+.00065+t*l.y-ground(p+t*l.xz);
        sh=min(sh,smoothstep(-.031,.031,d/t));
        if(sh<.001 || h+t*l.y>.2 || t>3.)break;
        t+=max(.38*d,.001+.041*t);
    }
    return sh;
}
// Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
vec3 film(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
vec3 inspectAt(vec2 pixel){
    vec2 uv=(pixel-.5*uResolution)/uResolution.x;
    bool macro=uCamMode==1;
    float scale=macro?1.39:3.55;
    float pitch=macro?.86:.77;
    vec3 rd=vec3(0.,-sin(pitch),-cos(pitch));
    vec2 p=vec2(uv.x,-uv.y/sin(pitch))*scale+(macro?vec2(.19,-.087):vec2(-.17,.11));
    vec2 slope=rd.xz/rd.y;
    float y=.26,last=y;
    for(int i=0;i<60;i++){
        float d=y-ground(p+slope*y);
        if(d<.00012)break;
        last=y;y-=d*.31;
    }
    for(int i=0;i<6;i++){
        float z=.5*(last+y);
        if(z>ground(p+slope*z))last=z;else y=z;
    }
    p+=slope*y;
    float e=max(.0008,.55*scale/uResolution.x);
    vec2 ex=vec2(e,0.);
    float a=fine(p+ex),b=fine(p-ex),c=fine(p+ex.yx),d=fine(p-ex.yx);
    vec3 n=normalize(vec3(b-a,2.*e,d-c));
    float phase=TAU*fract(uTime/3.);
    float az=-.16+.91*sin(phase),el=.424-.128*cos(phase);
    if(uLightMode==2)el=.135;
    if(uLightMode==3)az=1.68+.47*sin(phase);
    vec3 l=normalize(vec3(-cos(az),el,-sin(az)));
    float h=ground(p);
    float sh=shadow(p,h,l);
    float ao=0.;
    for(int i=0;i<8;i++){
        vec2 v=rot2(2.4*float(i))*vec2(.009*exp2(float(i)*.77),0.);
        ao+=sat((ground(p+v)-h)/length(v));
    }
    float cavity=exp(-.19*ao-1.6*max(0.,(a+b+c+d)*.25-fine(p))/e);
    float r=length(p);
    vec2 dir=p/max(r,.1);
    vec2 fresh=p-vec2(-1.31,1.13);
    float splash=fallstep(.15,.35,length(fresh))*smoothstep(.065,.155,length(fresh));
    float rays=throwField(p,dir,r)*(.61+1.13*vnoise(dir*27.+p*3.))
        +splash*(.32+.68*vnoise(7.*fresh/max(length(fresh),.08)));
    float rock=smoothstep(.1,.55,length(n.xz));
    float bedNoise=fbm(p*7.+dir*9.);
    float lightness=.52+.5*(fbm(p*4.)-.5)+.38*rays*(.15+1.42*bedNoise)+.10*rock+.13*fallstep(.92,1.42,r);
    lightness*=.83+.32*fbm(p*96.);
    lightness*=1.-.19*fallstep(.32,.62,r)*fallstep(.14,.55,length(n.xz));
    vec3 dust=mix(vec3(.78,.72,.67),vec3(1.,.97,.91),rock)*lightness;
    float nl=max(0.,dot(n,l));
    vec3 color=dust*(vec3(.027,.034,.046)*cavity*(.84+.46*n.y+.21*n.x)+vec3(.69,.68,.66)*sh*nl*(.55+.45*cavity));
    if(uLightMode==1)color=vec3(dot(color,vec3(.21,.72,.07)));
    return film(color);
}
void main(){
    vec2 v=vec2(.23,-.26);
    fragColor=vec4(.5*(inspectAt(gl_FragCoord.xy+v)+inspectAt(gl_FragCoord.xy-v)),1.);
}
