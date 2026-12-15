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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-05-citrus
// =============================================================================
// 05 · citrusCut — the cut face of a citrus fruit: rind, pith, segments, juice sacs
// =============================================================================
// Anatomy (hesperidium, equatorial cut). From the outside in:
//   flavedo   coloured outer rind, ~1-2 mm, full of spherical oil glands; on the peel they show
//             as pores/dimples, in the cut as small translucent oval cavities just under the skin
//   albedo    white spongy pith, 2-10 mm and uneven around the fruit (thicker on grapefruit)
//   segments  (carpels / locules) 8-16 wedges of unequal width; each is its own closed sac: a thin
//             translucent membrane that is pressed against its neighbours (double membrane with a
//             thread of pith between) and against the albedo on its outer (dorsal) wall. Where two
//             walls meet the albedo a small triangle of pith fills the gap between the rounded corners
//   vesicles  juice sacs growing from the DORSAL wall on thin stalks and pointing toward the core,
//             tightly packed, elongated radially, small and many near the dorsal wall, longer and
//             fewer toward the inner edge. The knife cuts every sac at a different height: the cut
//             sacs are glossy, some domed, some sunken, separated by thin wet membrane lines
//   core      central column of pith where the segments' inner edges meet; often slightly open,
//             a star-shaped hollow whose arms run out along the seams
//   seeds     optional, sitting at the inner edge of a segment, cut through as cream ovals
//
// Plan of the cut face (one segment shown, r normalised by the radius):
//
//                 flavedo  ░░░○░░░░░○░░░░░░○░░░    r = Ro(θ) .. rf      ○ oil glands
//                 albedo   ·····▲·········▲····    r = rf .. ra(θ)      ▲ pith triangles
//                             ╱ (∪∪∪∪∪∪∪) ╲          dorsal wall at ra, vesicle stalks
//                 segment    ╱  \|/\|/\|/  ╲        teardrop sacs, narrow end at the wall
//                 walls  →  ║║   V  V  V   ║║  ←     double membrane + thin pith seam
//                            ╲    \ | /    ╱
//                             ╲    \|/    ╱         sacs longer, fewer toward the tip
//                              ╲___(•)___╱          rounded inner edge, seed (optional)
//                                  ✶                core column + star-shaped hollow
//
// Coordinates and units. p is the cut-plane point relative to the fruit axis, world units; radius
// is the mean outer radius (world). Internally everything is normalised by radius, so all
// spec lengths are FRACTIONS OF THE RADIUS and the fruit is scale-invariant. Returned heights (h)
// are world units (normalised height × radius); `seg` is segment-local (u across, v inward).
//
// Model.
//   Outline   Ro(θ) = 1 + lobing·n(u), n smooth value noise of the unit direction u (no atan seam).
//             citrusOutline() is shared with the 3D peel so the cut outline matches the peel.
//   Rind      rf = Ro − flavedo·(.8..1.2),  ra = rf − albedo·(1 ± albedoVar) (noise of u).
//   Segments  N = round(slices) in [3, 24]; widths w_i = 1 + segJitter·(2h−1) normalised to TAU;
//             each wall bends by bend_i·4q(1−q) (q = r), bend_i = wallBend·(2h−1)·(TAU/N)/2.
//             The segment containing p is found by walking the walls in angle relative to wall 0
//             (mod TAU), so the seam at the atan wrap is a geometric wall, not a jump. Distance to
//             a wall = r·sin(Δθ)/sqrt(1+(r·φ')²) (perpendicular distance to the bent wall).
//             Sac SDF (negative inside) = rounded intersection (citrusSmax, radius `corner`) of
//             {seam − d_left, seam − d_right, r − ra, rc − r}. Between neighbours: membrane
//             (−membrane < sd < 0) of each sac + pith seam (sd > 0, 2·seam wide); at the outer
//             corners the rounding leaves a pith triangle; at the inner tip the core.
//   Vesicles  segment frame: y = ra − r (depth from the dorsal wall), x = r·sin(θ − θmid).
//             Sac width W(y) = W0(1 + widen·y/D), sac length Ls(y) = elong·W0(1 + grow·y/D)
//             (D = ra − rc), warped coordinates X = x/W, Y = ∫dy/Ls = D/(elong·W0·grow)·
//             ln(1 + grow·y/D), plus a smooth noise warp. Jittered Voronoi in (X, Y) (exact border
//             distance, 3×3 + 5×5) packs the sacs; inside each cell an uneven capsule (narrow end
//             toward −Y = the stalk at the dorsal wall, round end toward the core), randomly
//             tilted/scaled, intersected with the
//             cell shrunk by vesicleGap: interior distance vi = min(cell, −teardrop)·W, clipped
//             by the membrane: vi = min(vi, −sd − membrane) (sacs never cross their membrane) and
//             by seeds.
//   Relief    h = pith plateau  + membrane ridge + per-segment level/sag (faded to 0 at the sac
//             wall) + per-sac dome (vesicleRelief·(domeBias + dome_i)·smoothstep(0, .4W0, vi)·
//             (.3 + .7·bell), bell a round lens about the sac centre, so faces are smooth domes)
//             − core bowl (round; the star outline of the hollow is in the mask only) − gland
//             cavities + seed. Every term that carries a per-cell or per-segment random amplitude
//             is multiplied by a profile that is exactly 0 where that cell/segment id switches
//             (vi ≤ 0, sd ≥ 0), so h is continuous everywhere. The hollow's star arms have a random
//             length per seam, interpolated across each segment so they agree at the walls.
//   Peel      citrusPeel(): 3D jittered-cell F1 pores (oil glands under the skin) as dimples, plus
//             low orange-peel bumpiness; height in world units.
//
// Spec (CitrusSpec) — lengths are fractions of the radius; amounts 0 = off.   default  range
//   segJitter       variation of segment widths                               .38      [0, .5]
//   wallBend        wall curvature, fraction of a mean segment width          .38      [0, .4]
//   wallWave        organic wander + seam-width variation of the walls        .6       [0, 1]
//   seam            half width of the pith seam between neighbours            .0028    [0, .01]
//   membrane        segment membrane thickness                                .0055    [0, .015]
//   corner          sac corner rounding (pith triangles)                      .07      [0, .15]
//   core            core column radius                                        .075     [0, .2]
//   coreIrreg       irregularity of the core column                           .5       [0, 1]
//   coreOpen        core hollow radius, fraction of core                      .45      [0, .9]
//   flavedo         flavedo thickness                                         .032     [0, .08]
//   albedo          albedo (pith) thickness, mean                             .075     [0, .2]
//   albedoVar       albedo thickness variation around the fruit               .6       [0, .9]
//   glands          oil gland density (probability per slot)                  .85      [0, 1]
//   glandSize       oil gland radius in the cut                               .0085    [0, .015]
//   vesicleSize     sac width at the dorsal wall                              .021     [.008, .06]
//   vesicleElong    sac length / width                                        2.6      [1, 5]
//   vesicleGrow     sac LENGTH growth dorsal wall → core (×(1+grow))          1.6      [0, 3]
//   vesicleWiden    sac WIDTH growth dorsal wall → core (×(1+widen))          .4       [0, 2]
//   vesicleWarp     organic warp of the packing                               .55      [0, 1]
//   vesicleGap      width of the thin membrane line between sacs              .001     [0, .006]
//   domeBias        mean sac dome (−1 all sunken … 1 all proud)               .35      [−1, 1]
//   seeds           probability of a seed per segment                         .25      [0, 1]
//   lobing          outline irregularity                                      .018     [0, .05]
//   vesicleRelief   sac dome height                                           .0018    [0, .004]
//   membraneRelief  raised membrane ridge                                     .0008    [0, .003]
//   pithRelief      pith plateau above the pulp                               .0012    [0, .004]
//   segmentLevel    random level of each segment's pulp                       .0035    [0, .008]
//   sag             pulp sits below the pith by                               .0025    [0, .006]
//   holeDepth       depth of the open core hollow                             .004     [0, .008]
//   glandRelief     depth of the cut gland cavities                           .0012    [0, .003]
//   seedRelief      height of the cut seeds                                   .0025    [0, .005]
//   soft            mask edge softness (anti-aliasing width)                  .0012    [1e-4, .005]
//   poreSpacing     peel pore spacing                                         .021     [.008, .05]
//   poreDepth       peel pore depth                                           .0011    [0, .003]
//   peelBump        large orange-peel undulation of the skin                  .0016    [0, .004]
//
// Result (CitrusCut). Draft fields (same names/meaning):
//   h        relief of the cut face, world units (≈ ±.006·radius with defaults)
//   flesh    1 in segment tissue (sacs + inter-sac lines + membranes)  } mutually
//   pith     1 in white pith (albedo, seams, pith triangles, core)    } exclusive,
//   flavedo  1 in the coloured rind                                    } sum = 1
//   vesicle  0..1 dome profile of the cut sac (0 on its membrane, 1 on its face)
//   sector   0..1 random per segment
// Appended: segment (index 0..N−1), seg (u ∈ [−1,1] across, v ∈ [0,1] dorsal wall → core),
//   segDist (sac SDF, world, < 0 inside), vesId (0..1 per sac), vesMask (inside a cut sac), dome
//   (per-sac −1..1), membrane (segment membrane), sacWall (thin lines between sacs), albedo
//   (= pith, alias), gland (oil gland in the cut), core (core column), hole (open hollow), seed,
//   rind (depth below the peel, world), vesAlong (0 at the sac's stalk end → 1 at its round end),
//   seedCoat (tan seed-coat ring of a cut seed), fiber (0..1 radially streaked sponge texture of
//   the albedo), bleed (0..1 pith within .03 of a segment: pink translucent transition).
//
// Numerical bounds. h is a height field over the cut plane; citrusReliefLip(s) returns a bound L
// of |∇h| (dimensionless): the largest single profile slope (domes 1.5·A/rim, ridges 1.5·A/w,
// with a 1.2-2× allowance where the driving distance is not exact: warp, gland ovals, core
// irregularity) + the per-segment level slope (it overlaps everything). The other terms occupy
// disjoint bands (sac domes end at sd = −membrane where the ridge begins), so they are not summed.
// Use (y − h)/sqrt(1 + L²) for the face. Defaults: L = .83 (domes) + .23 (levels) = 1.06 →
// divide by 1.46; with STEP_SCALE .8 the measured lipMax is ≤ 1 on every suite variant
// (lip99 .8 = the flat ground). citrusReliefMax(s) bounds |h|/radius for conservative early-outs;
// citrusPeelLip(s)/citrusPeelMax(s) do the same for the peel (defaults .47 / .0023).
// Recommended STEP_SCALE .8 (the scene's value; the bounds above are already in the field).
// Epsilons: r < 1e-6 → angle 0 (no atan(0,0)); every divisor is clamped (vesicleSize ≥ 1e-3,
// grow → linear branch below 1e-3, smax k = 0 → max); smoothstep edges never coincide (soft ≥ 1e-4).
// Cost: 2 loops over N (≤ 24 hash11), 1 Voronoi (9 + 25 cells), 6 gland slots, ~8 vnoise.
//
// Changes from the draft. API: citrusCut(p, radius, slices, seed) keeps its signature and draft
// fields (h, flesh, pith, flavedo, vesicle, sector) and now returns the revised default; new
// overload citrusCut(p, radius, slices, seed, CitrusSpec), citrusSpec(), citrusOutline(),
// citrusPeel(), citrusLook() (albedo/roughness/glow from the masks), citrusTranslucency(),
// citrusReliefLip/Max, citrusPeelLip/Max. Behaviour: the draft drew straight equal spokes of
// constant-width cream lines meeting at a point, a swirl value-noise "vesicle" texture (the
// `vesicle` field was that noise; it is now the sac dome profile) and a uniform pith ring; now
// unequal bent segments are closed sacs with membranes, pith seams/triangles, a core column with
// a hollow, packed teardrop juice sacs cut at individual heights, flavedo with oil glands, uneven
// albedo, irregular outline, seeds. `slices` is rounded and clamped to [3, 24] (the draft
// required an integer ≥ 3). The draft's h was |h| ≤ .012·radius of noise; now ≈ ±.006·radius.
//
// Known limitations. Wall distances use r·sin(Δθ) with a first-order bend correction (≤ 3 %
// error); for N = 3 the wedges exceed 180° near the rim and the wall distance saturates at r.
// The Voronoi border distance is exact in the warped (X, Y) space only, so the inter-sac line is
// up to `elong` times wider at the sacs' round ends than at their sides (reads as the juice gap
// at the sac tips). The sacs are a 2D section: there is no 3D sac geometry below the cut and no
// structure inside a sac face (at extreme macro they read as smooth glossy blades). Glands in the
// cut and pores on the peel are independent random sets. Masks are anti-aliased with a fixed
// world width (`soft`), not a pixel footprint: very small vesicleSize aliases at far range.
// =============================================================================

struct CitrusSpec {
    float segJitter, wallBend, wallWave, seam, membrane, corner;
    float core, coreIrreg, coreOpen;
    float flavedo, albedo, albedoVar, glands, glandSize;
    float vesicleSize, vesicleElong, vesicleGrow, vesicleWiden, vesicleWarp, vesicleGap, domeBias;
    float seeds, lobing;
    float vesicleRelief, membraneRelief, pithRelief, segmentLevel, sag, holeDepth, glandRelief, seedRelief;
    float soft, poreSpacing, poreDepth, peelBump;
};

CitrusSpec citrusSpec() {
    CitrusSpec s;
    s.segJitter = .38; s.wallBend = .38; s.wallWave = .6; s.seam = .0028; s.membrane = .0055; s.corner = .07;
    s.core = .075; s.coreIrreg = .5; s.coreOpen = .45;
    s.flavedo = .032; s.albedo = .075; s.albedoVar = .6; s.glands = .85; s.glandSize = .0085;
    s.vesicleSize = .021; s.vesicleElong = 2.6; s.vesicleGrow = 1.6; s.vesicleWiden = .4; s.vesicleWarp = .55;
    s.vesicleGap = .001; s.domeBias = .35;
    s.seeds = .25; s.lobing = .018;
    s.vesicleRelief = .0018; s.membraneRelief = .0008; s.pithRelief = .0012; s.segmentLevel = .0035;
    s.sag = .0025; s.holeDepth = .004; s.glandRelief = .0012; s.seedRelief = .0025;
    s.soft = .0012; s.poreSpacing = .021; s.poreDepth = .0011; s.peelBump = .0016;
    return s;
}

struct CitrusCut {
    float h; float flesh; float pith; float flavedo; float vesicle; float sector;
    float segment; vec2 seg; float segDist; float vesId; float vesMask; float dome;
    float membrane; float sacWall; float albedo; float gland; float core; float hole; float seed; float rind;
    float vesAlong; float seedCoat; float fiber; float bleed;
};

// ------------------------------------------------------------------ helpers
float citrusSmax(float a, float b, float k) {
    if (k <= 0.) return max(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return max(a, b) + h * h * k * .25;
}

// Outer radius / radius along direction d (unit in the cut plane; |d| < 1 allowed so the 3D peel
// can fade the lobing toward the poles without a singularity).
float citrusOutline(vec2 d, float seed, CitrusSpec s) {
    vec2 o = 40. * vec2(hash11(seed * .713 + .11), hash11(seed * 1.37 + .29));
    float n = 2. * (vnoise(d * 1.7 + o) - .5) + .6 * (vnoise(d * 4.3 + o.yx) - .5);
    return 1. + s.lobing * n / 1.3;
}

float citrusSegWidth(int i, float seed, CitrusSpec s) {
    return max(1. + clamp(s.segJitter, 0., .5) * (2. * hash11(seed * 3.731 + float(i) * 1.618 + .3) - 1.), .2);
}
float citrusSegBend(int i, float seed, CitrusSpec s, float n) {
    return clamp(s.wallBend, 0., .4) * (2. * hash11(seed * 5.31 + float(i) * 2.173 + .7) - 1.) * (PI / n);
}
// Organic waviness of wall i: angular offset (≈ wallWave·.008 radius of lateral wander) and the
// local seam-width factor. Evaluated per wall, so both segments sharing a wall agree.
float citrusWallWave(int i, float r, float seed, CitrusSpec s) {
    return s.wallWave * .016 * (vnoise(vec2(r * 7.5, float(i) * 13.7 + seed * 1.9)) - .5) / max(r, .15);
}
float citrusWallSeam(int i, float r, float seed, CitrusSpec s) {
    return s.seam * max(1. + s.wallWave * 1.4 * (vnoise(vec2(r * 11., float(i) * 5.1 + seed * 3.3)) - .5), .2);
}

// Uneven capsule (narrow circle r1 at the origin, wide circle r2 at (0, h)), exact distance.
float citrusTear(vec2 p, float r1, float r2, float h) {
    return taperedDiscDistance(p, h, r1, r2);
}

// Jittered Voronoi, exact border distance. Returns (border distance, feature − x (2), cell hash).
vec4 citrusVoronoi(vec2 x, float jitter) {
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
    return vec4(me, mr, hash12(n + mg));
}

// Bounds of the cut relief (normalised by the radius).
float citrusReliefLip(CitrusSpec s) {
    float m = max(s.membrane, 1e-4), W0 = max(s.vesicleSize, 1e-3);
    // dome = edge fade (slope 1.5/(.4·W0)) × bell (slope ≤ 2.4/W0 incl. the 1/scale of small sacs)
    float lv = s.vesicleRelief * (abs(s.domeBias) + 1.) * (1.5 / .4 + 2.4) / W0 * (1. + .3 * s.vesicleWarp);
    float lm = s.membraneRelief * 1.5 / (.5 * m);
    float lp = s.pithRelief * 1.5 / (1.5 * m);
    float ls = (s.segmentLevel + s.sag) * 1.5 / .04;
    float lh = s.holeDepth * 1.5 / max(.5 * s.core * s.coreOpen + .01, 1e-3) * 1.2;
    float lg = s.glandRelief * 1.5 / max(.8 * .7 * s.glandSize, 1e-3) * 1.2;
    float ld = s.seedRelief * 1.5 / .012;
    return max(max(max(lv, lm), max(lp, lh)), max(lg, ld)) + ls;
}
float citrusReliefMax(CitrusSpec s) {
    return s.pithRelief + s.membraneRelief + s.segmentLevel + s.sag
         + s.vesicleRelief * (abs(s.domeBias) + 1.) + s.holeDepth + s.glandRelief + s.seedRelief;
}

// ------------------------------------------------------------------ the cut face
CitrusCut citrusCut(vec2 p, float radius, float slices, float seed, CitrusSpec s) {
    CitrusCut c;
    float R = max(radius, 1e-6);
    vec2 x = p / R;
    float r = length(x);
    vec2 u = r > 1e-6 ? x / r : vec2(1, 0);
    float th = r > 1e-6 ? atan(x.y, x.x) : 0.;
    vec2 o = 37. * vec2(hash11(seed * .731 + .1), hash11(seed * 1.913 + .2));
    float soft = max(s.soft, 1e-4);

    // --- rind radii (all along the unit direction u: seamless)
    float Ro = citrusOutline(u, seed, s);
    float rf = Ro - s.flavedo * (.8 + .4 * vnoise(u * 3.1 + o));
    float av = 2. * (vnoise(u * 2.2 + o.yx) - .5) + .5 * (vnoise(u * 6.3 + o) - .5);
    float rc = s.core * (1. + s.coreIrreg * .9 * (vnoise(u * 2.2 + o * 1.3) - .5));
    float ra = max(rf - s.albedo * max(1. + s.albedoVar * av, .15), rc + .15);

    // --- segments
    float n = clamp(floor(slices + .5), 3., 24.);
    int N = int(n);
    float rot = TAU * hash11(seed * 3.17 + .5);
    float wsum = 0.;
    for (int i = 0; i < 24; i++) { if (i >= N) break; wsum += citrusSegWidth(i, seed, s); }
    float q = clamp(r, 0., 1.), bp = 4. * q * (1. - q), dbp = r < 1. ? 4. - 8. * q : 0.;
    float b0 = citrusSegBend(0, seed, s, n), o0 = b0 * bp + citrusWallWave(0, r, seed, s);
    float rel = mod(th - rot - o0, TAU);
    float cum = 0., Al = 0., Ar = TAU, bl = b0, br = b0, seg = 0.;
    int il = 0, ir = 0;
    for (int i = 0; i < 24; i++) {
        if (i >= N) break;
        float c1 = cum + citrusSegWidth(i, seed, s);
        int jn = i + 1 < N ? i + 1 : 0;
        float bn = citrusSegBend(jn, seed, s, n);
        float An = i + 1 < N ? TAU * c1 / wsum + bn * bp + citrusWallWave(jn, r, seed, s) - o0 : TAU;
        if (rel < An || i == N - 1) {
            bl = citrusSegBend(i, seed, s, n);
            Al = i == 0 ? 0. : TAU * cum / wsum + bl * bp + citrusWallWave(i, r, seed, s) - o0;
            br = bn; Ar = An; seg = float(i); il = i; ir = jn;
            break;
        }
        cum = c1;
    }
    float halfW = max(.5 * (Ar - Al), 1e-4), mid = .5 * (Ar + Al);
    float dl = r * sin(clamp(rel - Al, 0., 1.5707)) / sqrt(1. + r * r * bl * bl * dbp * dbp);
    float dr = r * sin(clamp(Ar - rel, 0., 1.5707)) / sqrt(1. + r * r * br * br * dbp * dbp);
    float sd = citrusSmax(citrusSmax(citrusWallSeam(il, r, seed, s) - dl, citrusWallSeam(ir, r, seed, s) - dr, s.corner),
                          citrusSmax(r - ra, rc - r, s.corner), s.corner);
    float segH = hash11(seed * 7.73 + seg * 3.31 + .4);
    float D = max(ra - rc, 1e-3);
    float y = max(ra - r, 0.);
    float xt = r * sin(clamp(rel - mid, -1.5707, 1.5707));

    // --- seed (cut through): a teardrop at the inner edge of some segments, point toward the axis
    float seedD = 1e3;
    if (hash11(segH * 91.7 + 2.1) < s.seeds) {
        float rs = ra - D * (.64 + .12 * hash11(segH * 13.1));
        float sb = min(.021, .4 * rs * sin(min(halfW, 1.5)));
        vec2 e = vec2(xt - .25 * sb * (2. * hash11(segH * 5.9) - 1.), r - rs + .028);
        e = rot2(.25 * (hash11(segH * 7.7) - .5)) * e;
        seedD = citrusTear(e, .3 * sb, sb, .05);
        seedD = max(seedD, sd + s.membrane);                       // a seed stays in its sac
    }

    // --- vesicles in the warped segment frame
    // width grows by (1 + widen·v), length by (1 + grow·v): sacs get longer and only a little wider
    // toward the core, so they fan in as long spindles instead of fattening into blocks.
    float W0 = max(s.vesicleSize, 1e-3), el = max(s.vesicleElong, 1.), g = max(s.vesicleGrow, 0.);
    float W = W0 * (1. + max(s.vesicleWiden, 0.) * y / D);
    float Y = g > 1e-3 ? D / (el * W0 * g) * log(1. + g * y / D) : y / (el * W0);
    vec2 P = vec2(xt / W, Y) + segH * vec2(23.1, 41.7);
    P += clamp(s.vesicleWarp, 0., 1.) * .55 * (vec2(vnoise(P * .45), vnoise(P * .45 + 17.3)) - .5);
    vec4 vor = citrusVoronoi(P, .85);
    float hv = vor.w;
    vec2 tq = rot2((hv - .5) * .5) * (-vor.yz);
    float sc = .85 + .3 * fract(hv * 13.1);
    // the capsule is wider than the cell: the Voronoi border shapes the sac (tessellated packing),
    // the capsule only tapers its stalk end toward the dorsal wall
    float tear = citrusTear(tq / sc + vec2(0., .5), .22, .8, .45) * sc;
    float vi = min(vor.x - .5 * s.vesicleGap / W, -tear) * W;
    vi = min(vi, -sd - s.membrane);
    vi = min(vi, seedD - .004);
    // dome: a round bell about the sac's centre (feature point) faded to 0 at its outline, so cut
    // faces read as smooth lenses instead of the roof facets of a pure border-distance profile
    float bell = clamp(1. - dot(tq / sc, tq / sc) / .5, 0., 1.);
    float shape = smoothstep(0., max(.4 * W0, 1e-4), vi) * (.3 + .7 * bell * (2. - bell));
    float dome = 2. * fract(hv * 71.3) - 1.;
    float along = clamp((tq.y / sc + .72) / 1.47, 0., 1.);          // 0 stalk end → 1 round end

    // --- oil glands in the cut flavedo: two staggered rows of slots around the rim
    float gland = 0., hg = 0.;
    if (s.glands > 0. && s.glandSize > 0. && r > rf - .02) {
        float rg0 = max(s.glandSize, 1e-4);
        float ns = max(floor(TAU * (1.-s.flavedo) / (3.2 * rg0)), 3.);
        float t = (Ro - r);
        for (int row = 0; row < 2; row++) {
            float sh = float(row) * .5;
            float sP = (th / TAU + .5) * ns + sh;
            float k0 = floor(sP);
            for (int k = -1; k <= 1; k++) {
                float kk = k0 + float(k), id = mod(kk, ns) + float(row) * 997.;
                float h1 = hash11(id * .917 + seed * 1.3 + .1);
                if (h1 > s.glands) continue;
                float h2 = hash11(id * 1.71 + seed + .3), h3 = hash11(id * 2.37 + seed + .5);
                float rg = rg0 * (.6 + .6 * h3);
                float tc = s.flavedo * (.3 + .35 * h2) + .2 * rg;
                float ds = (sP - (kk + .5 + .5 * (h2 - .5))) * TAU * rf / ns;
                float dg = length(vec2(ds, (t - tc) * 1.25)) - rg;
                dg = max(dg, (rf + .002) - r);                     // glands stay in the flavedo
                gland = max(gland, 1. - smoothstep(-soft, soft, dg));
                hg = min(hg, -s.glandRelief * smoothstep(0., .8 * rg, -dg));
            }
        }
    }

    // --- core hollow: irregular star, one arm of random length along each seam (the arm length is
    //     interpolated across the segment between its two walls, so it is continuous at the walls)
    float aw = clamp(min(rel - Al, Ar - rel) / halfW, 0., 1.);
    float aL = hash11(seed * 4.1 + seg * 1.37 + .9);
    float aR = hash11(seed * 4.1 + mod(seg + 1., n) * 1.37 + .9);
    float arm = .05 + .45 * mix(aL, aR, clamp((rel - Al) / (2. * halfW), 0., 1.));
    float rh = s.core * clamp(s.coreOpen, 0., .9) * (.7 + arm * (1. - smoothstep(0., 1., aw))) * (.75 + .5 * vnoise(u * 5. + o));
    float holeD = r - rh;
    float holeW = .5 * s.core * s.coreOpen + .01;

    // --- masks
    float flav = smoothstep(rf - soft, rf + soft, r);
    float pithM = smoothstep(-soft, soft, sd) * (1. - flav);
    float flesh = (1. - smoothstep(-soft, soft, sd)) * (1. - flav);
    float memb = smoothstep(-soft, soft, sd + s.membrane) * (1. - smoothstep(-soft, soft, sd)) * (1. - flav);
    float inner = (1. - smoothstep(-soft, soft, sd + s.membrane)) * (1. - flav);
    float vm = smoothstep(-soft, soft, vi) * inner;
    float seedM = (1. - smoothstep(-soft, soft, seedD)) * inner;
    float coreM = (1. - smoothstep(rc - soft, rc + soft + .01, r)) * pithM;
    float hole = (1. - smoothstep(-soft, soft, holeD)) * step(0., s.coreOpen - 1e-4) * step(0., s.core - 1e-4);

    // --- relief (normalised)
    float ff = smoothstep(0., .04, -sd);
    float h = s.pithRelief * smoothstep(0., 1.5 * max(s.membrane, 1e-4), sd)
            + s.membraneRelief * (1. - smoothstep(0., .5 * max(s.membrane, 1e-4), abs(sd + .5 * s.membrane)))
            + (s.segmentLevel * (2. * fract(segH * 17.3) - 1.) - s.sag) * ff
            + s.vesicleRelief * (s.domeBias + dome) * shape
            - s.holeDepth * smoothstep(0., holeW, s.core * clamp(s.coreOpen, 0., .9) * .9 - r)   // round bowl; the star is in the mask
            + hg
            + s.seedRelief * smoothstep(0., .012, -seedD);

    c.h = h * R;
    c.flesh = flesh; c.pith = pithM; c.flavedo = flav; c.vesicle = shape; c.sector = segH;
    c.segment = seg; c.seg = vec2((rel - mid) / halfW, clamp(y / D, 0., 1.)); c.segDist = sd * R;
    c.vesId = hv; c.vesMask = vm; c.dome = dome; c.membrane = memb; c.vesAlong = along;
    c.sacWall = inner * (1. - smoothstep(-soft, soft, vi)) * (1. - seedM);
    c.albedo = pithM; c.gland = gland * flav; c.core = coreM; c.hole = hole * (1. - flav); c.seed = seedM;
    c.seedCoat = seedM * smoothstep(-.0045 - soft, -.0045 + soft, seedD);
    c.rind = max(Ro - r, 0.) * R;
    c.fiber = .65 * vnoise(vec3(u * 90., r * 8. + seed)) + .35 * vnoise(x * 240.);
    c.bleed = pithM * (1. - smoothstep(0., .03, sd)) * (1. - flav);
    return c;
}

CitrusCut citrusCut(vec2 p, float radius, float slices, float seed) {
    return citrusCut(p, radius, slices, seed, citrusSpec());
}

// ------------------------------------------------------------------ peel (outer skin)
// q: point relative to the fruit centre, world. Returns (height world ≤ 0 mostly, pore mask, blush 0..1).
vec3 citrusPeel(vec3 q, float radius, float seed, CitrusSpec s) {
    float R = max(radius, 1e-6);
    vec3 x = q / R;
    vec3 P = x / max(s.poreSpacing, 8e-3) + 31. * vec3(hash11(seed + .1), hash11(seed + .2), hash11(seed + .3));
    vec3 n = floor(P), f = P - n, bestG = vec3(0);
    float md = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec3 gc = vec3(i, j, k), r = gc + .5 + .8 * (hash33(n + gc) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; bestG = gc; }
    }
    float F1 = sqrt(md);
    float pr = .26 + .14 * hash13(n + bestG);
    float pore = 1. - smoothstep(0., pr, F1);
    float bump = vnoise(x * 9.) - .5;
    float bulge = 1. - smoothstep(.25, .75, F1);                    // each gland domes the skin a little
    float h = -s.poreDepth * pore * pore + .25 * s.poreDepth * bulge + s.peelBump * bump;
    return vec3(h * R, pore, vnoise(x * 2.3 + seed));
}
float citrusPeelLip(CitrusSpec s) {
    return s.poreDepth * (2. / .26 + .25 * 1.5 / .5) / max(s.poreSpacing, 8e-3) + s.peelBump * 1.9 * 9.;
}
float citrusPeelMax(CitrusSpec s) { return 1.4 * s.poreDepth + .5 * s.peelBump; }

// ------------------------------------------------------------------ shading helpers
struct CitrusLook { vec3 albedo; float rough; vec3 glow; };

// Albedo (sRGB), roughness and translucent glow (linear) of the cut face from its masks.
// pulp: juice colour (sRGB), peel: flavedo colour (sRGB).
CitrusLook citrusLook(CitrusCut c, vec3 pulp, vec3 peel) {
    float v = fract(c.vesId * 7.31), v2 = fract(c.vesId * 3.17);
    vec3 sac = pulp * (.84 + .26 * v) * mix(vec3(1.), vec3(1.07, .88, .9), v2 * v2)          // per-sac ripeness
             * mix(vec3(1.), vec3(1.04, .96, .96), c.sector);
    // translucent juicy body: darker, more saturated rim, lighter glistening centre
    sac = mix(sac * vec3(.7, .52, .56), mix(sac, vec3(1., .8, .74), .1), c.vesicle);
    sac = mix(mix(sac, vec3(.97, .80, .72), .25), sac, smoothstep(0., .4, c.vesAlong)); // paler stalk ends
    vec3 line = pulp * vec3(.55, .36, .38);                            // hair-thin wet lines between sacs
    vec3 memb = mix(pulp, vec3(.97, .86, .78), .42);                   // translucent pale pink-cream
    vec3 pith = vec3(.94, .90, .81) * (.9 + .12 * c.fiber);           // spongy, radially fibrous albedo
    pith = mix(pith, mix(vec3(.95, .84, .76), pulp, .35), .55 * c.bleed); // pink bleed next to the pulp
    vec3 core = vec3(.93, .87, .75) * (.93 + .08 * c.fiber);
    vec3 seedC = mix(vec3(.90, .89, .72), vec3(.78, .64, .44), c.seedCoat);   // cotyledon, tan seed coat
    vec3 col = sac * c.vesMask + line * c.sacWall + memb * c.membrane + seedC * c.seed;
    col += mix(pith, core, c.core) * c.pith;
    col = mix(col, mix(core, pulp, .3) * .74, c.hole * .75);
    vec3 fl = mix(peel, mix(peel, vec3(.96, .85, .55), .45), c.gland);
    col += fl * c.flavedo;
    float rough = mix(.2, .07, c.vesicle) * c.vesMask + .08 * c.sacWall + .28 * c.membrane + .45 * c.seed
                + mix(.75, .5, c.bleed) * c.pith + mix(.42, .2, c.gland) * c.flavedo;
    vec3 pl = pow(pulp, vec3(2.2));
    vec3 glow = pl * pl * (.07 * c.vesMask * (.4 + .6 * c.vesicle) + .04 * c.membrane + .03 * c.sacWall
                           + .025 * c.bleed * c.pith);
    return CitrusLook(col, rough, glow);
}

// Light scattered through the pulp toward the viewer (subsurface look), linear radiance per unit
// sun radiance: wrap-lit transmission tinted by the squared pulp colour, strongest in the sac
// centres (thickest juice under the cut face), bleeding faintly into the pith next to the pulp.
vec3 citrusTranslucency(CitrusCut c, vec3 pulp, float ndl, float shadow) {
    vec3 pl = pow(pulp, vec3(2.2));
    float wrap = clamp((ndl + .5) / 1.5, 0., 1.) * mix(.3, 1., shadow);
    float w = c.vesMask * (.45 + .55 * c.vesicle) + .5 * c.sacWall + .4 * c.membrane
            + .3 * c.bleed * c.pith + .08 * c.pith * (1. - c.core);
    return pl * pl * w * wrap * .5 + pl * .04 * w;
}

// Ruby | cut hemisphere on honed slate. Filmic fit by Krzysztof Narkowicz.
uniform vec2 uResolution;
uniform float uTime, uOpen, uLoop;
uniform int uLightMode, uCamMode;
out vec4 fragColor;
const float variety=5.72;
float px;
vec3 lamp,eye;
float sq(float a){return a*a;}
float flash(vec3 n,vec3 h,float w){
    vec3 d=n-h;
    return exp(-dot(d,d)/(w*w));
}

CitrusCut section(vec2 p,CitrusSpec s){
    // Deflect the cut where tightly packed cells bear against adjoining tissue.
    vec2 d=vec2(fbm(p*10.),fbm(p*11.+21.))-.5;
    vec2 q=p+(.034*d+.0035*(vec2(vnoise(p*93.),vnoise(p*96.+41.))-.5))
           *fallstep(.93,1.,length(p));
    CitrusCut c=citrusCut(q,1.,12.,variety,s);
    c.h+=.0018*vnoise(p*34.)+.00023*vnoise(p*184.)+.005*fbm(p*7.)
         +.0011*c.vesicle+.001*c.seed-.002*c.hole;
    return c;
}
vec3 face(vec2 p,CitrusSpec s){
    CitrusCut c=section(p,s);
    float e=max(.00065,px*.54);
    vec2 grad=vec2(section(p+vec2(e,0.),s).h,section(p+vec2(0.,e),s).h)-c.h;
    vec3 n=normalize(vec3(-grad,e));
    float grain=vnoise(p*225.);
    float body=fbm(p*9.);
    vec3 l=normalize(lamp-vec3(p,0.)),halfV=normalize(l+eye);
    float diff=max(dot(l,n),0.);
    float fall=3.95/(2.25+dot(lamp.xy-p,lamp.xy-p));
    float wet=sat(c.flesh-c.seed-.71*c.membrane);
    float edge=exp(-abs(c.segDist)*55.);
    float id=c.vesId;
    float juice=sat(.19+.27*id+.19*c.vesicle+1.09*(body-.48)+.13*c.sector+.09*c.vesAlong);
    vec3 pulp=mix(vec3(.205,.001,.008),vec3(1.09,.108,.094),juice*juice);
    float scatter=(.14+.27*body)*edge+.13*sq(1.-c.vesAlong);
    pulp=mix(pulp,vec3(.95,.32,.19),scatter);
    pulp+=vec3(.082,.012,.006)*c.sacWall*(.5+c.dome);
    float pores=smoothstep(.63,.93,vnoise(p*143.)+.2*(grain-.5));
    vec3 pith=vec3(.99,.78,.54)*(.48+.53*c.fiber+.32*grain-.27*pores);
    pith=mix(pith,vec3(.91,.35,.18),.47*c.bleed);
    float r=length(p);
    pith*=.35+.65*smoothstep(.021,.086,r+.042*(mix(grain,c.fiber,.48)-.5));
    pith=mix(pith,vec3(.094,.046,.018)*(.14+grain)*(.1+smoothstep(.009,.045,r)),c.hole);
    float split=exp(-abs(r-.036)*63.);
    pith+=vec3(.37,.21,.10)*split*sq(c.fiber)*(.3+grain);
    pith*=1.-.33*split*pores;
    vec3 base=mix(pith,pulp,c.flesh);
    base=mix(base,mix(pulp,pith,.55+.37*grain),c.membrane);
    base=mix(base,mix(vec3(.93,.78,.51),vec3(.54,.29,.105),c.seedCoat)*(.78+.34*grain),c.seed);
    float rimBand=smoothstep(.001,.032,c.rind+.006*(grain-.5));
    vec3 zest=mix(vec3(.91,.217,.012),pith,.59*rimBand);
    base=mix(base,zest*(.84+.37*grain-.37*c.gland),c.flavedo);
    base*=.82+.18*smoothstep(0.,.009,c.rind);
    float trans=(uLightMode==3?1.1:.23);
    vec3 color=base*(.19+fall*(.15+.69*diff))+
        trans*wet*pulp*vec3(1.,.35,.31)*(.5+c.vesicle);
    float shine=1.078*flash(n,halfV,.087)+.078*flash(n,halfV,.25);
    return color+shine*(.018+wet+.29*c.seed)*fall;
}
vec3 photo(vec2 frag){
    vec2 uv=(frag-.5*uResolution)*px;
    uv+=uCamMode==1?vec2(.38,-.21):vec2(0.,-.10);
    vec2 p=vec2(uv.x,uv.y/eye.z);
    CitrusSpec s=citrusSpec();
    s.soft=clamp(px*.58,.00038,.003);
    s.wallBend=.27;s.vesicleSize=.021;s.vesicleElong=2.16;
    s.seam=.0018;s.corner=.054;s.wallWave=.96;s.seedRelief=.0045;
    s.membrane=.004;s.vesicleGrow=1.13;s.domeBias=.48;
    s.vesicleWarp=.9;s.vesicleRelief=.00195;s.coreOpen=.69;
    s.albedo=.086;s.lobing=.024;
    vec3 cut=face(p,s);
    float rim=length(p)-citrusOutline(p/max(.00001,length(p)),variety,s);
    vec3 nearest=vec3(uv.x,uv.y*eye.z,-uv.y*eye.y);
    float R=citrusOutline(nearest.xy,variety,s);
    vec3 hit=nearest+eye*sqrt(max(0.,R*R-dot(uv,uv)));
    for(int i=0;i<3;i++){
        R=citrusOutline(hit.xy,variety,s);
        hit=nearest+eye*sqrt(max(0.,R*R-dot(uv,uv)));
    }
    s.poreDepth=.0021;s.peelBump=.003;s.poreSpacing=.025;
    vec3 peel=citrusPeel(hit,1.,variety,s);
    vec3 n=normalize(hit);
    vec3 g=vec3(dFdx(peel.x),dFdy(peel.x)*eye.z,-dFdy(peel.x)*eye.y)/px;
    n=normalize(n-2.*(g-n*dot(g,n)));
    vec3 l=normalize(lamp-hit);
    float diff=max(dot(n,l),0.);
    float blush=smoothstep(.3,.78,peel.z+.15*vnoise(hit*16.));
    vec3 skin=mix(vec3(.94,.36,.027),vec3(.79,.096,.019),blush);
    skin*= (.88+.18*vnoise(hit*126.)-.49*peel.y)*(.14+.95*diff+.06*n.x);
    vec3 bounce=normalize(vec3(-1.25,-1.,.12));
    skin+=skin*(.045+.85*max(0.,dot(n,bounce)))+.18*flash(n,normalize(bounce+eye),.32);
    skin+=.16*flash(n,normalize(l+eye),.24);
    skin*=(.18+.82*smoothstep(-.88,-.05,hit.z));
    vec2 floorP=p+eye.xy/eye.z;
    vec2 shadowP=floorP+1.04*lamp.xy/max(lamp.z,1.35);
    float grain=fbm(floorP*12.)+.31*vnoise(floorP*249.);
    vec3 ground=vec3(.072,.099,.108)*(.65+.59*grain)*(.62+.32*uv.y);
    ground*= (.11+.89*smoothstep(.68,1.53,length(shadowP)))*smoothstep(-.16,1.23,length(floorP));
    ground*=.6+.4*smoothstep(.95,1.24,length(uv));
    float silhouette=uv.y<0.?min(length(uv)-R,rim):rim;
    float lip=smoothstep(-.004-px,px,rim);
    skin+=vec3(.34,.15,.04)*exp(-abs(hit.z)*56.);
    vec3 col=mix(cut,skin,lip);
    return mix(col,ground,smoothstep(-px,px,silhouette));
}
void main(){
    float a=TAU*fract(uTime/3.);
    eye=normalize(vec3(0.,-.76,1.));
    lamp=vec3(1.54*cos(a),1.45+.43*sin(a),1.76);
    if(uLightMode==2)lamp=vec3(-2.2,1.2*sin(a),.29);
    if(uLightMode==3)lamp=vec3(cos(a),2.6,.53);
    px=(uCamMode==1?.86:2.13)/uResolution.y;
    vec3 x=.5*(photo(gl_FragCoord.xy+vec2(.24,.21))+photo(gl_FragCoord.xy-vec2(.24,.21)));
    x=max(x,vec3(.0015));
    x=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
    x=pow(x,vec3(1./2.2));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(x,1.);
}
