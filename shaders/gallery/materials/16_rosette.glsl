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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-16-rosette
// =============================================================================
// 16 · succulentRosette — Echeveria-type rosette of fleshy spoon leaves on a crown
// =============================================================================
// Real structure. An Echeveria is a very short stem (the crown) whose apex keeps
// producing leaves one after another, each turned by the golden angle (137.5°)
// from the previous one. A leaf's index is therefore its age: the youngest are
// small, upright and tightly cupped around the apex; older leaves are longer,
// more reclined and pushed outward, and the oldest lie on the soil, sometimes
// shrivelled and dry. Each leaf is a fleshy water-storing spoon (obovate-
// spatulate): a narrow, thick, almost terete base inserted in the stem, a blade
// widest at about two thirds of its length, then an abrupt taper to a small
// point (mucro / apiculus). The section is plano-convex: an almost flat or
// slightly hollowed upper face with a shallow channel over the midrib, a
// convex, keeled underside, thinning to a rounded (not knife) margin. Leaves
// are covered by epicuticular wax (farina), a pale powdery matte bloom that
// rubs off where touched; stress pigment (anthocyanin) reddens thin tissue at
// margins and tips, mostly on old, sun-exposed leaves.
//
// Plan (top view, rosette units)              Leaf, local frame (u along, v across)
//
//        k=1  ╲   │   ╱ k=4                   v ▲       R (widest, u = Lc)
//              ╲  │  ╱                          │    ╭───────╮
//      k=6 ──── (stem) ──── k=3                 │ ╭──╯        ╲__ mucro (apiculus)
//              ╱  │  ╲   θ_k = θ0 − k·137.5°    ●─┤rb           ──▸ u = L
//        k=9  ╱   │   ╲ k=0 youngest = centre   │ ╰──╮        ╱
//                                               │    ╰───────╯   two exact 2D uneven
//  Section through one leaf (v across):         │                capsules + mucro capsule
//          upper (adaxial), channel
//      ╭─────────╮╭─────────╮  ← cup: mid-surface rises c·v² toward the edges
//     ( ‿‿‿‿‿‿‿‿‿‿‿‿‿‿‿‿‿‿‿ )  ← rounded margin radius rm (not a knife edge)
//      ╰─────╮      ╭──────╯
//             ╰─VV─╯   ← lower (abaxial) convex keeled face, thicker (TL > TU)
//
// Model. Leaf k (k = 0 youngest .. N−1 oldest, age a = k/(N−1)) is placed in a
// frame: insertion point on the crown (radius r_i(a), height h_i(a)), azimuth
// θ_k = θ0 − k·divergence, elevation φ(a) above horizontal, roll (twist). In
// that frame (u along, v across, w = upper-face normal) the leaf is:
//   outline   d2(u,v): union of two exact 2D uneven capsules (petiole rb at u=0 →
//             blade R at u=Lc → tip) plus a short mucro capsule (smooth union);
//   mid-surface  m(u,v) = ½κ·u² + c·v² (lengthwise upward curl κ, crosswise cup c,
//             evaluated on u,v clamped to the leaf extent);
//   body      core = inset outline (e = d2 + rm ≤ 0) × slab [m − hL, m + hU] whose
//             half-thicknesses grow from 0 at the inset margin with the inset depth
//             q = −e/σ (upper: 1−(1−q)³ flat top minus a midrib channel; lower:
//             q(2−q) mixed with a linear keel); the core is offset by rm → a
//             rounded margin and a blunt tip whose thickness shrinks with the width.
// The rosette is min() over leaves (leaves never blend), smooth-unioned only
// with the crown (a short tapered stem with a domed apex into which every leaf
// base is inserted). Leaves never intersect by construction of the stacking:
// a younger leaf is inserted higher and further in, at a steeper elevation and
// at least as strong a curl, so its mid-line lies above every older mid-line at
// the same radius (d(Δy)/dr = tan α_young − tan α_old ≥ 0), and the insertion
// step / elevation step per leaf are sized from the leaf thickness and cup rise
// (`clearance` is the reserved gap). Leaves that would sink below the bearing
// plane `ground` are lifted to rest on it (closed-form contact elevation, see
// succulentRosette_contactPhi) — the outer leaves bear on the soil.
//
// Units / coordinates. p in world units; rosette units = world / spread. Origin
// on the stem axis at the bearing plane (ground = 0: the plane the outermost
// leaves rest on, i.e. the top of the soil/gravel). +y up. With spread = 1 the
// default rosette is ≈ 1.6 across: read 1 unit = 10 cm (16 cm Echeveria, 5 cm
// outer leaves, 4–6 mm thick).
//
// Public API
//   SucculentRosetteSpec succulentRosetteSpec();                      defaults
//   Rosette succulentRosette(vec3 p, float spread, float curl, int leaves);        draft call
//   Rosette succulentRosette(vec3 p, float spread, float curl, int leaves, SucculentRosetteSpec s);
//   float   succulentRosetteDist(vec3 p, float spread, float curl, int leaves, SucculentRosetteSpec s);
//   SucculentRosetteLook succulentRosetteLook(Rosette r, vec3 p, SucculentRosetteSpec s);
//   vec3    succulentRosetteTransmit(Rosette r, vec3 n, vec3 L, vec3 V, SucculentRosetteSpec s);
//   float   succulentRosetteLeafDist(vec3 p, int k, float spread, float curl, int leaves,
//                                    SucculentRosetteSpec s);   one leaf, no culling (diagnostics)
//
// Draft parameters: spread  world units per rosette unit, > 0 (draft 1.08)
//                   curl    lengthwise up-curl and cupping amount [0, 1]; 0 = flat along
//                   leaves  leaf count, clamped to [1, 40] (draft scene: 19)
//
// Spec (SucculentRosetteSpec)                                         default  range
//   divergence  azimuth step between successive leaves, degrees        137.508  [90, 180]
//   rotation    azimuth of the youngest leaf, degrees                  0        any
//   leafLength  length of the longest leaf, rosette units              .56      [.2, .8]
//   youngLength length of the youngest leaf / leafLength               .26      [.1, 1]
//   width       blade half-width R / leaf length                       .23      [.12, .32]
//   widest      position of the widest point / length                  .66      [.45, .8]
//   petiole     base half-width / leaf length                          .06      [.04, .12]
//   mucro       apiculus length / leaf length                          .05      [0, .15]
//   thickness   blade thickness / leaf length (young +35 %)            .095     [.03, .14]
//   margin      rounded-margin radius / blade thickness                .22      [.12, .45]
//   keel        underside keel: 0 round convex, 1 V-keel               .45      [0, 1]
//   channel     upper-face midrib channel depth / upper thickness      .35      [0, .8]
//   cup         crosswise cupping (edge rise ≈ cup·(.25..7)·R)         .75      [0, 1.5]
//   elevYoung   elevation of the youngest leaf, degrees                74       [30, 88]
//   elevOld     design elevation of the oldest leaf, degrees           -25      [-40, 40]
//   elevCurve   exponent of the age → elevation curve                  .6       [.3, 2]
//   stemRadius  crown radius at the leaf insertions                    .12      [.03, .2]
//   stemHeight  crown apex height above the bearing plane              .22      [.04, .5]
//   stemLow     insertion height of the oldest leaf                    .03      [0, stemHeight]
//   ground      bearing plane height (outer leaves rest on it)         0        any
//   bear        1 = lift leaves that would sink to rest on `ground`    1        {0, 1}
//   clearance   reserved gap between stacked leaves, rosette units     .006     [0, .02]
//   vary        per-leaf variation of size / elevation / twist         .5       [0, 1]
//   twist       max roll of a leaf about its axis, degrees (× vary)    9        [0, 25]
//   dried       number of oldest leaves shrivelled (fractional ok)     1.3      [0, 3]
//   fillet      smooth-union radius leaf ↔ crown, rosette units        .02      [0, .05]
//   seed        variation seed                                         3        any
//   bloom       wax (farina) amount                                    1        [0, 1]
//   rub         rubbed-off bloom (fingerprints, high points)           .6       [0, 1]
//   pigment     red stress pigment at thin margins / tips              .8       [0, 1]
//   sun         sun stress: pigment and bloom loss on old leaves       .6       [0, 1]
//   translucency backlit margin transmission                           .8       [0, 1]
//   support     2 = baked solve when the spec matches the bake (default spec, curl .69, N 34/19),
//               otherwise the per-fragment solve; 1 = always solve (expensive: ≈ 34 × 7 × 14 surface
//               probes per fragment); 0 = design elevations (leaves may intersect)   2   {0, 1, 2}
//   apex        blunt apex end radius / R (mucro projects from it)     .34      [.05, .7]
//   trackGap    1 = also return `gap` (distance to the 2nd nearest leaf; slower, culling
//               uses the 2nd-best bound) — for materials/diagnostics    0        {0, 1}
//
// Result (Rosette)  — draft fields first, same meaning
//   d       signed distance, world units
//   along   0 at the leaf base .. 1 at the tip (u/L)           leaf  index k (0 = youngest)
//   rim     |v| / R, 0 on the midrib .. ≥1 at the margin
//   age     0 youngest .. 1 oldest                             uv    (u, v) / L
//   thick   local leaf thickness, world units                  margin distance to the outline
//                                                                     inside the leaf, world
//   tip     0..1 mask around the apex                          side  +1 upper face .. −1 lower
//   tAlong, tAcross, tNormal  world frame of the leaf mid-surface at the point (normal = upper)
//   part    0 leaf, 1 crown (stem)                             dried 0..1 shrivel amount
//   gap     distance to the nearest *other* leaf, world (only with trackGap = 1, else 1e3)
//   thickRel local thickness / nominal blade thickness of the longest leaf (thickness·leafLength):
//            an absolute thinness measure (≈1 mid-blade of an outer leaf, ≈.2 at a margin)
//   height  height of the point above the bearing plane, world
//
// Numerical bounds. d2 is an exact 2D distance (smooth union with the mucro is a
// lower bound). The leaf field F(e, zz) with zz = max(z − hU, −z − hL),
// z = w − m(u,v) has |∇| ≤ (G + sqrt(G² + 4))/2 where G = |∇m| + |∇h| (the e and
// zz gradients can align); G is evaluated locally (curl/cup slope at the clamped
// u,v, thickness slope from 3·hU/σ, 2·hL/σ, the σ(u) and T(u) ramps, channel and
// dried-wrinkle terms) and the leaf distance is divided by it. Curvature is
// modelled as a parabola, so there is no bend-centre singularity or atan seam.
// Candidate leaves are culled with an exact bounding sphere (centre on the
// leaf's mid-point, radius covering length, half-width, curl/cup rise and
// thickness): a leaf is evaluated only if |p − C| − Rb < current best, so the
// culling never clips (no per-leaf bound is clipped, no domain folding). Far
// from the plant a capsule/cylinder bound returns early (d − bound only when
// d > 2·bound margin). Recommended STEP_SCALE .8 (lip99 ≈ .75 measured).
// Cost: N leaves × (≈ 6 trig + sphere test) + ≈ 3–5 full leaf evaluations.
//
// Changes from the draft. The draft built each "leaf" as a thin height-field
// sheet abs(y − y(t)) − thickness over a petal outline, cut by an end plane
// and smax-ed with a width that tended to .025 at the tip; the up-curl t²·.52
// made the sheet steeper than the ×.25 step factor covered and the end plane
// cut the curled tip obliquely, giving the jagged red "saw-tooth" tips
// (lipMax pinned at 2.0, 2602 px > 1) and leaves crossing near the centre; all
// leaves hovered at fixed heights above the pot with no stem. Now: same entry
// point and draft fields (d, along, leaf, rim), new spec overload, a crown,
// age-ordered phyllotaxis with derived stacking, fleshy plano-convex spoon
// leaves, ground bearing, and material/translucency helpers. `leaves` now
// accepts up to 40 (was 19); `curl` now drives up-curl and cupping of a leaf
// instead of lifting a sheet.
//
// Known limitations. Clearance comes from a sampled support solve (10 underside
// samples per leaf against every older leaf within its angular reach), verified
// numerically on 32 axial sections (tests/16_rosette__sections.glsl): ≤ 10 px of
// residual overlap, all ≤ 1 px thick, at the apex where the youngest leaves are
// pressed together. The solve depends only on the spec: for the default spec (N 34 hero,
// N 19 draft call, curl .69) it is baked into constant tables (support = 2, default) and map()
// reads constants only; any other spec falls back to the per-fragment solve (≈ 2× the frame
// cost). Culling bounds sit outside the Lipschitz-divided leaf field, so where a bound toggles
// the field steps (still a lower bound of the true distance, never an overshoot); it shows as
// lipMax 2.0 / a faint crease only when leaves are very sparse (8 leaves: crown top). Leaves rest on a plane, not on individual
// pebbles. The parabolic curl foreshortens strongly curled tips (length is
// measured along the chord). Translucency is a thickness-weighted wrap term,
// not a volumetric scatter.
// =============================================================================

struct SucculentRosetteSpec {
    float divergence, rotation;
    float leafLength, youngLength, width, widest, petiole, mucro, thickness, margin, keel, channel, cup;
    float elevYoung, elevOld, elevCurve;
    float stemRadius, stemHeight, stemLow, ground, bear, clearance;
    float vary, twist, dried, fillet, seed;
    float bloom, rub, pigment, sun, translucency, trackGap, support, apex;
};

SucculentRosetteSpec succulentRosetteSpec() {
    return SucculentRosetteSpec(137.508, 0.,
                                .56, .26, .23, .66, .06, .05, .095, .22, .45, .35, .75,
                                74., -25., .6,
                                .12, .22, .03, 0., 1., .006,
                                .5, 9., 1.3, .02, 3.,
                                1., .6, .8, .6, .8, 0., 2., .34);
}

struct Rosette {
    float d; float along; float leaf; float rim;                 // draft fields
    float age; vec2 uv; float thick; float margin; float tip; float side;
    vec3 tAlong; vec3 tAcross; vec3 tNormal;
    float part; float dried; float gap; float height; float thickRel;
};

// One leaf's placement and dimensions (rosette units).
struct SucculentRosetteLeaf {
    vec3 P;            // insertion point
    vec2 dir;          // horizontal unit direction (cos θ, sin θ)
    float phi, cphi, sphi;  // elevation
    float croll, sroll;
    float L, R, rb, Lc, Lt, rt, mu;
    float TU, TL, rm, kappa, cup, sig;
    float age, dried, k;
    vec3 C; float Rb;  // bounding sphere
};

// Swept disc along +y, with radius r1 at y = 0 and r2 at y = h.
float succulentRosette_ucap(vec2 p, float r1, float r2, float h) {
    return taperedDiscDistance(p, h, r1, r2);
}

// Elevation at which a leaf inserted h' above its contact level just touches the plane
// (mid-line y(u) = h' + u sinφ + ½κu² cosφ). Interior minimum (u* = −tanφ/κ ≤ L):
// s² = (−A² + sqrt(A⁴ + 4A²))/2, A = 2κh'. Tip-limited (h' ≥ ½κL²): one Newton step on
// h' + L s + ½κL² sqrt(1−s²) = 0 from the small-angle guess.
float succulentRosette_contactPhi(float hp, float kappa, float L) {
    hp = max(hp, 0.);
    float s;
    if (hp < .5 * kappa * L * L) {
        float A = 2. * kappa * hp, A2 = A * A;
        s = -sqrt(max(.5 * (-A2 + sqrt(A2 * A2 + 4. * A2)), 0.));
    } else {
        s = clamp(-(hp + .5 * kappa * L * L) / max(L, 1e-4), -.99, .99);
        float c = sqrt(1. - s * s);
        float f = hp + L * s + .5 * kappa * L * L * c;
        float df = L - .5 * kappa * L * L * s / max(c, 1e-3);
        s = clamp(s - f / df, -.99, .99);
    }
    return asin(clamp(s, -.99, .99));
}

// Cheap per-leaf data shared by the sector test and the full placement:
// (length L, age a, dried amount, azimuth θ in radians).
vec4 succulentRosette_dims(int k, int N, SucculentRosetteSpec s) {
    float fk = float(k), a = N > 1 ? fk / float(N - 1) : 1.;
    float vr = sat(s.vary);
    float h1 = hash11(fk * 1.731 + s.seed * 7.13), h2 = hash11(fk * 2.917 + s.seed * 3.71 + 11.);
    float dried = sat(s.dried - float(N - 1 - k));
    float th = radians(s.rotation - fk * s.divergence + vr * 4. * (h1 - .5));
    // length: grows with age, the very oldest slightly smaller (grew when the plant was young)
    float L = s.leafLength * mix(s.youngLength, 1., pow(a, .8)) * (1. - .1 * smoothstep(.85, 1., a));
    L *= (1. + .12 * vr * (h2 - .5)) * (1. - .12 * dried);
    return vec4(max(L, 1e-3), a, dried, th);
}

// Leaf dimensions from length L, age a and shrivel amount (arithmetic only; shared by the placement
// and by the cached per-sample reconstruction).
void succulentRosette_shape(inout SucculentRosetteLeaf f, float curl, SucculentRosetteSpec s) {
    float a = f.age;
    f.R = max(s.width * f.L, 1e-3);
    f.rb = clamp(s.petiole, .02, .9 * s.width) * f.L;
    f.Lc = clamp(s.widest, .3, .9) * f.L;
    float T = s.thickness * f.L * (1. + .35 * (1. - a)) * (1. - .55 * f.dried);
    f.rm = max(clamp(s.margin, .05, .5) * T, 1e-4);
    f.TU = .42 * T; f.TL = .58 * T;
    f.mu = sat(s.mucro) * f.L;
    // blunt rounded apex (end circle radius rt, centre Lt) from which the mucro projects
    f.rt = max(clamp(s.apex, .05, .7) * f.R, 1.6 * f.rm);
    f.Lt = max(f.L - f.mu - f.rt, f.Lc + (f.R - f.rt) * 1.08 + 1e-4);
    // σ: inset depth at which the section reaches full thickness (blade); petiole uses rb
    f.sig = .75 * f.R;
    // lengthwise curl (tip lift = lift·L) and crosswise cup (edge rise = rise·R)
    float lift = sat(curl) * (.2 + .32 * (1. - a)) * (1. - .7 * f.dried);
    f.kappa = 2. * lift / f.L;
    f.cup = max(s.cup, 0.) * (.25 + .45 * (1. - a)) * (1. - 1.3 * f.dried);   // m = cup·v²/R
}

// Placement of leaf k before support: dimensions, insertion, design elevation (+ variation) and
// bearing on the ground plane. No bounding sphere.
SucculentRosetteLeaf succulentRosette_place(int k, int N, float curl, SucculentRosetteSpec s) {
    SucculentRosetteLeaf f;
    vec4 dm = succulentRosette_dims(k, N, s);
    float fk = float(k), a = dm.y;
    float h3 = hash11(fk * .613 + s.seed * 5.37 + 23.), h4 = hash11(fk * 4.21 + s.seed * 1.93 + 37.);
    float vr = sat(s.vary);
    f.k = fk; f.age = a;
    f.dried = dm.z;
    f.dir = vec2(cos(dm.w), sin(dm.w));
    f.L = dm.x;
    succulentRosette_shape(f, curl, s);
    // insertion on the crown: young near the apex centre, older on the flank, lower
    float ins = sqrt(sat(a / .3));
    float rs = max(s.stemRadius, .01);
    f.P = vec3(rs * (.2 + .55 * ins) * f.dir.x,
               mix(s.stemHeight, min(s.stemLow, s.stemHeight), pow(a, .9)) - .25 * rs * (1. - ins),
               rs * (.2 + .55 * ins) * f.dir.y);
    // elevation from age (+ variation), then bearing on the ground plane
    float phi = radians(mix(s.elevYoung, s.elevOld, pow(a, max(s.elevCurve, .1))) + vr * 3. * (h3 - .5));
    phi -= .25 * f.dried;
    if (s.bear > .5) {
        float hp = f.P.y - s.ground - (1.25 * f.TL + f.rm) - s.clearance;
        phi = max(phi, succulentRosette_contactPhi(hp, f.kappa, f.L));
    }
    f.phi = clamp(phi, -1.2, 1.5);
    f.cphi = cos(f.phi); f.sphi = sin(f.phi);
    float roll = radians(s.twist) * vr * (h4 - .5) * 2.;
    f.croll = cos(roll); f.sroll = sin(roll);
    return f;
}

// Approximate outline half-width at u (petiole cone → blade circle → tip), used by the support solve.
float succulentRosette_halfW(float u, SucculentRosetteLeaf f) {
    if (u < f.Lc) return mix(f.rb, f.R, sat(u / f.Lc));
    float t = sat((u - f.Lc) / max(f.L - f.Lc, 1e-4));
    return max(f.R * sqrt(max(1. - t * t, 0.)), mix(f.R, f.rt, sat((u - f.Lc) / max(f.Lt - f.Lc, 1e-4))) * step(u, f.Lt + f.rt));
}

// Conservative face offsets (upper, lower) from the mid-surface at u for an inset depth `inset`
// ≥ −d2 (distance inside the outline): same σ(u), rm(u), T(u) as succulentRosette_body, with the
// thickest shapes (no channel, round underside, wrinkle amplitude), so a support never under-reaches.
vec2 succulentRosette_faces(SucculentRosetteLeaf f, float u, float inset) {
    float ramp = smoothstep(0., f.Lc, u);
    float rm = mix(max(f.rm, min(.45 * (f.TU + f.TL) * 1.25, .85 * f.rb)), f.rm, ramp);
    float sig = max(mix(f.rb * 1.05, f.sig, ramp), 2. * rm);
    float q = sat((inset - rm) / sig);
    float tn = sat(u / f.L), Tf = mix(1.25, .7, tn * tn * (3. - 2. * tn));
    float wr = 1. + .45 * f.dried;
    return vec2(max(f.TU * Tf - rm, 0.) * (1. - (1. - q) * (1. - q) * (1. - q)) * wr + rm,
                max(f.TL * Tf - rm, 0.) * q * (2. - q) * wr + rm);
}

// Upper-surface height (rosette y) of leaf j above the horizontal position xz, or -1e3 if xz is not
// over the leaf. A top point (u, v, w) sits at horizontal x = u cosφ − w sinφ and lateral
// z = cos(roll) v + sin(roll) w_l, so (u, v) are found by two fixed-point steps that include the
// surface offset w (curl, cup, upper thickness, roll).
float succulentRosette_topAt(vec2 xz, SucculentRosetteLeaf j) {
    vec2 d = xz - j.P.xz;
    float x = dot(d, j.dir), z = -d.x * j.dir.y + d.y * j.dir.x;
    float c = max(j.cphi, .2);
    float u = x / c, v = z / j.croll, w = 0., W = 0.;
    for (int i = 0; i < 2; i++) {
        W = succulentRosette_halfW(clamp(u, 0., j.L), j);
        float uc = clamp(u, 0., j.L), vc = clamp(v, -W, W);
        float tl = .5 * j.kappa * uc * uc + j.cup * vc * vc / j.R + succulentRosette_faces(j, uc, W - abs(vc)).x;
        w = -j.sroll * vc + j.croll * tl;                   // pre-roll normal offset of the top point
        u = (x + w * j.sphi) / c;
        v = (z - j.sroll * tl) / j.croll;
    }
    W = succulentRosette_halfW(clamp(u, 0., j.L), j);
    if (u < 0. || u > j.L || abs(v) > W) return -1e3;
    return j.P.y + u * j.sphi + w * j.cphi;
}

// Underside of leaf f at local sample (u, v): pre-roll (lateral z, normal w).
vec2 succulentRosette_under(SucculentRosetteLeaf f, float u, float v) {
    float W = succulentRosette_halfW(u, f);
    float wl = .5 * f.kappa * u * u + f.cup * v * v / f.R - succulentRosette_faces(f, u, W - abs(v)).y;
    return vec2(f.croll * v + f.sroll * wl, -f.sroll * v + f.croll * wl);
}

// Minimal elevation so that a point at (u, w) of the leaf frame (w pre-roll) is at height ≥ Y0.
float succulentRosette_needPhi(SucculentRosetteLeaf f, float u, float B, float Y0) {
    float D = Y0 - f.P.y, M = sqrt(u * u + B * B);
    return asin(clamp(D / max(M, 1e-5), -1., 1.)) - atan(B, u);
}

// Support solve, once per fragment (cached in globals; the leaf placements do not depend on p).
// Leaves are processed from the oldest to the youngest, so every support j > k of leaf k already
// carries its final placement: the whole chain rests, not just one level. Candidate supports are
// the older leaves (k+1 .. k+30) whose azimuth is within 1.15·(half-angle_k + half-angle_j) + 4°
// (half-angle = plan width / radius at the widest point or at the petiole): any divergence works.
// Per iteration (≤ 3 fixed-point iterations: sample positions move as the leaf rises):
//  - blade samples (mid-line u = .3, .55, .8·L; ±.6 half-width at .55L; edges ±.97 at .4, .7L): the
//    design elevation is raised until the underside clears the upper surface of the supports by
//    `clearance`;
//  - base samples (u = .05, .1, .14, .2·L, mid-line to ±.92 half-width): rotation cannot clear a
//    base, so the insertion slides up the crown by the remaining deficit (capped at the apex), as a
//    young leaf is pushed up by the older ones.
// Also cached per leaf: azimuth direction, length and plan half-angle (sector test) and the bounding
// sphere, so a map() call reads them instead of recomputing the placement of every leaf.
float succulentRosette_cachePhi[40];
float succulentRosette_cacheDy[40];
vec4 succulentRosette_cacheDir[40];      // (dir.x, dir.y, L, plan half-angle)
vec4 succulentRosette_cacheSph[40];      // bounding sphere (centre, radius)
vec3 succulentRosette_cacheP[40];        // final insertion point
vec4 succulentRosette_cacheBox[40];      // leaf-frame bounding box (uMin, uMax, vMax) + highest rosette y
vec2 succulentRosette_cacheBoxW[40];     // (wMin, wMax)
vec4 succulentRosette_cacheRot[40];      // (cos φ, sin φ, cos roll, sin roll), final
vec4 succulentRosette_cacheKey = vec4(-1.);

// Bounding sphere of a placed leaf (local centre on the mid-point, rotated to rosette space).
vec4 succulentRosette_sphere(SucculentRosetteLeaf f) {
    float T = f.TU + f.TL;
    float mr = .5 * f.kappa * f.L * f.L + abs(f.cup) * f.R;
    vec3 cl = vec3(.5 * f.L, 0., .5 * mr);
    float rad = length(vec3(.5 * f.L + f.rb, f.R, .5 * mr)) + 1.6 * T + f.rm + .002;
    vec2 vw = vec2(f.croll * cl.y + f.sroll * cl.z, -f.sroll * cl.y + f.croll * cl.z);
    float xr = cl.x * f.cphi - vw.y * f.sphi, yr = cl.x * f.sphi + vw.y * f.cphi;
    return vec4(f.P + vec3(xr * f.dir.x - vw.x * f.dir.y, yr, xr * f.dir.y + vw.x * f.dir.x), rad);
}

float succulentRosette_halfAngle(SucculentRosetteLeaf f, float phi) {
    float ri = max(length(f.P.xz), 1e-3), c = cos(clamp(phi + .35, -1.4, 1.4));
    return max(atan(f.R, ri + .8 * f.Lc * c), atan(f.rb + f.rm, ri));
}

void succulentRosette_prepare(int N, float curl, SucculentRosetteSpec s);
// Runs the full support solve for a dynamic spec into the per-fragment cache (expensive, see `support`);
// later calls with the same spec and support = 1 reuse it within the fragment.
void succulentRosetteSolve(int leaves, float curl, SucculentRosetteSpec s) {
    s.support = 1.;
    succulentRosette_prepare(clamp(leaves, 1, 40), curl, s);
}

// Final placement of leaf k (call succulentRosette_prepare first): cached supported elevation,
// insertion height and bounding sphere.
SucculentRosetteLeaf succulentRosette_leaf(int k, int N, float curl, SucculentRosetteSpec s) {
    SucculentRosetteLeaf f;
    vec4 cd = succulentRosette_cacheDir[k], rot = succulentRosette_cacheRot[k], sph = succulentRosette_cacheSph[k];
    f.k = float(k); f.age = N > 1 ? float(k) / float(N - 1) : 1.;
    f.dried = sat(s.dried - float(N - 1 - k));
    f.dir = cd.xy; f.L = cd.z;
    succulentRosette_shape(f, curl, s);
    f.P = succulentRosette_cacheP[k];
    f.cphi = rot.x; f.sphi = rot.y; f.croll = rot.z; f.sroll = rot.w;
    f.phi = succulentRosette_cachePhi[k];
    f.C = sph.xyz; f.Rb = sph.w;
    return f;
}

// Cache / bake key of a placement-relevant spec (weighted sum; collisions are implausible).
vec2 succulentRosette_specKey(SucculentRosetteSpec s) {
    return vec2(s.divergence + s.rotation * 1.7 + s.leafLength * 31. + s.youngLength * 7. + s.width * 13. + s.widest * 5.
                + s.petiole * 11. + s.mucro * 3. + s.thickness * 41. + s.margin * 9. + s.cup * 17. + s.apex * 2.3,
                s.elevYoung * 1.3 + s.elevOld * 2.9 + s.elevCurve * 19. + s.stemRadius * 23. + s.stemHeight * 29.
                + s.stemLow * 37. + s.ground * 43. + s.bear * 3.1 + s.clearance * 97. + s.vary * 5.3 + s.twist * .7
                + s.dried * 6.1 + s.seed * 8.3);
}

// Baked support solve for the default spec (succulentRosetteSpec()) at curl .69: N = 34 (hero) and
// N = 19 (draft call). Produced by tests/16_rosette__bake.glsl (full solve, values written as base-7
// digits, decoded by work/16/bake.py; resolution 1.8e-4 rad / 2.4e-5 units), and the bounding spheres
// (centre ±1.2e-4, radius +.001 slack). With a matching spec the map() path reads these constants and
// skips the per-fragment solve and caches entirely.
const float succulentRosette_bakePhi34[34] = float[34](1.28669, 1.07571, 0.96879, 0.88953, 0.80760, 0.72425, 0.66909, 0.62036, 0.55628, 0.51969, 0.45418, 0.40010, 0.35119, 0.31245, 0.26354, 0.20928, 0.16466, 0.12914, 0.09701, 0.04721, 0.01133, -0.03151, -0.07613, -0.09077, -0.13504, -0.16574, -0.13843, -0.11362, -0.03722, 0.00008, 0.00008, 0.00008, 0.00008, -0.04740);
const float succulentRosette_bakeDy34[34] = float[34](0.00001, 0.00001, 0.00001, 0.02940, 0.03938, 0.03557, 0.04761, 0.05180, 0.05611, 0.06042, 0.05982, 0.05801, 0.07646, 0.03964, 0.08326, 0.05218, 0.06127, 0.06432, 0.06215, 0.05892, 0.07750, 0.02462, 0.08229, 0.04702, 0.05313, 0.05111, 0.05237, 0.04254, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001);
const float succulentRosette_bakePhi19[19] = float[19](1.28669, 0.98271, 0.82795, 0.70979, 0.59394, 0.47988, 0.39670, 0.32138, 0.23249, 0.16037, 0.08380, 0.00812, -0.06186, -0.12076, -0.14914, -0.08310, 0.00008, 0.00008, -0.04882);
const float succulentRosette_bakeDy19[19] = float[19](0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00796, 0.01829, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001, 0.00001);
const vec4 succulentRosette_bakeSph34[34] = vec4[34](vec4(0.0112, 0.2681, 0.0020, 0.1293), vec4(-0.0357, 0.2830, -0.0351, 0.1492), vec4(0.0048, 0.2921, 0.0714, 0.1711), vec4(0.0526, 0.3262, -0.0729, 0.1880), vec4(-0.1058, 0.3375, 0.0243, 0.2021), vec4(0.1052, 0.3296, 0.0690, 0.2093), vec4(-0.0375, 0.3402, -0.1359, 0.2209), vec4(-0.0694, 0.3396, 0.1374, 0.2270), vec4(0.1599, 0.3385, -0.0559, 0.2358), vec4(-0.1735, 0.3439, -0.0662, 0.2546), vec4(0.0864, 0.3376, 0.1841, 0.2678), vec4(0.0683, 0.3240, -0.2009, 0.2707), vec4(-0.1960, 0.3330, 0.1052, 0.2788), vec4(0.2254, 0.2871, 0.0521, 0.2860), vec4(-0.1414, 0.3239, -0.2032, 0.3055), vec4(-0.0312, 0.2782, 0.2538, 0.3082), vec4(0.2012, 0.2757, -0.1743, 0.3179), vec4(-0.2749, 0.2676, -0.0117, 0.3262), vec4(0.1994, 0.2537, 0.1980, 0.3302), vec4(-0.0198, 0.2357, -0.2904, 0.3393), vec4(-0.1954, 0.2430, 0.2330, 0.3555), vec4(0.2994, 0.1724, -0.0466, 0.3482), vec4(-0.2537, 0.2149, -0.1837, 0.3601), vec4(0.0702, 0.1714, 0.3187, 0.3788), vec4(0.1684, 0.1604, -0.2900, 0.3898), vec4(-0.3196, 0.1434, 0.1096, 0.3918), vec4(0.3101, 0.1447, 0.1486, 0.4012), vec4(-0.1338, 0.1333, -0.3111, 0.3932), vec4(-0.1160, 0.1052, 0.3319, 0.4172), vec4(0.3029, 0.1051, -0.1540, 0.4003), vec4(-0.3400, 0.1002, -0.0925, 0.4188), vec4(0.1930, 0.0920, 0.2914, 0.4131), vec4(0.0501, 0.0694, -0.3270, 0.3669), vec4(-0.2447, 0.0315, 0.1949, 0.3073));
const vec4 succulentRosette_bakeSph19[19] = vec4[19](vec4(0.0112, 0.2681, 0.0020, 0.1293), vec4(-0.0486, 0.2875, -0.0472, 0.1622), vec4(0.0075, 0.2958, 0.1021, 0.1942), vec4(0.0789, 0.2968, -0.1075, 0.2199), vec4(-0.1602, 0.2919, 0.0352, 0.2418), vec4(0.1606, 0.2789, 0.1041, 0.2550), vec4(-0.0570, 0.2667, -0.2057, 0.2729), vec4(-0.1041, 0.2489, 0.2041, 0.2839), vec4(0.2334, 0.2285, -0.0825, 0.2978), vec4(-0.2525, 0.2121, -0.0977, 0.3242), vec4(0.1228, 0.1978, 0.2630, 0.3436), vec4(0.0954, 0.1806, -0.2852, 0.3493), vec4(-0.2756, 0.1360, 0.1496, 0.3617), vec4(0.3158, 0.1105, 0.0727, 0.3727), vec4(-0.1960, 0.0922, -0.2815, 0.3999), vec4(-0.0421, 0.0957, 0.3428, 0.4049), vec4(0.2629, 0.1042, -0.2272, 0.4120), vec4(-0.3328, 0.0753, -0.0170, 0.3713), vec4(0.2199, 0.0312, 0.2178, 0.3027));

bool succulentRosette_isBaked(int N, float curl, SucculentRosetteSpec s) {
    return s.support > 1.5 && (N == 34 || N == 19) && abs(curl - .69) < 1e-4
        && all(lessThan(abs(succulentRosette_specKey(s) - succulentRosette_specKey(succulentRosetteSpec())), vec2(1e-4)));
}

// Leaf k from the baked tables (no caches): placement + baked elevation and crown lift.
SucculentRosetteLeaf succulentRosette_leafBaked(int k, int N, float curl, SucculentRosetteSpec s) {
    SucculentRosetteLeaf f = succulentRosette_place(k, N, curl, s);
    f.phi = N == 34 ? succulentRosette_bakePhi34[k] : succulentRosette_bakePhi19[k];
    f.cphi = cos(f.phi); f.sphi = sin(f.phi);
    f.P.y += N == 34 ? succulentRosette_bakeDy34[k] : succulentRosette_bakeDy19[k];
    vec4 sph = N == 34 ? succulentRosette_bakeSph34[k] : succulentRosette_bakeSph19[k];
    f.C = sph.xyz; f.Rb = sph.w;
    return f;
}

void succulentRosette_prepare(int N, float curl, SucculentRosetteSpec s) {
    vec2 sk = succulentRosette_specKey(s);
    vec4 key = vec4(float(N) + 64. * s.support, curl, sk);
    if (key == succulentRosette_cacheKey) return;
    succulentRosette_cacheKey = key;
    // support = 2: use the baked tables when (N, curl, spec) match the bake, else solve
    bool baked = s.support > 1.5 && (N == 34 || N == 19) && abs(curl - .69) < 1e-4
                 && all(lessThan(abs(sk - succulentRosette_specKey(succulentRosetteSpec())), vec2(1e-4)));
    for (int k = 40 - 1; k >= 0; k--) {
        if (k >= N) continue;
        SucculentRosetteLeaf f = succulentRosette_place(k, N, curl, s);
        float phi = f.phi, y0 = f.P.y;
        float ha = succulentRosette_halfAngle(f, phi);
        if (baked) {
            phi = N == 34 ? succulentRosette_bakePhi34[k] : succulentRosette_bakePhi19[k];
            f.P.y += N == 34 ? succulentRosette_bakeDy34[k] : succulentRosette_bakeDy19[k];
        } else if (s.support > .5) {
            for (int it = 0; it < 2; it++) {
                float need = -2., raise = 0.;
                float cp = cos(phi), sp = sin(phi);
                // underside samples (u/L, v/half-width): 0-3 blade (mid-line .35/.7, edges ±.97 at .55),
                // 4-13 base (mid-line .06/.2, ±.6 at .1, edges ±.97 at .1/.16/.24); positions for this φ
                vec4 smp[14];
                for (int m = 0; m < 14; m++) {
                    vec2 sm = m < 2 ? vec2(.35 + .35 * float(m), 0.)
                            : m < 4 ? vec2(.55, m == 2 ? .97 : -.97)
                            : m < 6 ? vec2(m == 4 ? .06 : .2, 0.)
                            : m < 8 ? vec2(.1, m == 6 ? .6 : -.6)
                            : vec2(.1 + .07 * float((m - 8) / 2), m % 2 == 0 ? .97 : -.97);
                    float u = f.L * sm.x, v = sm.y * succulentRosette_halfW(u, f);
                    vec2 zw = succulentRosette_under(f, u, v);
                    smp[m] = vec4(f.P.xz + f.dir * (u * cp - zw.y * sp) + vec2(-f.dir.y, f.dir.x) * zw.x, u, zw.y);
                }
                for (int jj = 1; jj <= 30; jj++) {
                    int kj = k + jj;
                    if (kj >= N) break;
                    vec4 cd = succulentRosette_cacheDir[kj];
                    if (dot(f.dir, cd.xy) < cos(min(ha + cd.w + .04, 3.14))) continue;
                    float yTop = succulentRosette_cacheBox[kj].w;
                    SucculentRosetteLeaf j = succulentRosette_leaf(kj, N, curl, s);
                    for (int m = 0; m < 14; m++) {
                        vec4 sm = smp[m];
                        float ys = f.P.y + sm.z * sp + sm.w * cp, mg = m < 4 ? s.clearance : s.clearance + 1.5 * f.rm;
                        if (ys - mg >= yTop) continue;                              // above anything of leaf j
                        vec2 dd = sm.xy - j.P.xz;                                   // cheap plan reject
                        float xj = dot(dd, j.dir), zj = -dd.x * j.dir.y + dd.y * j.dir.x;
                        if (abs(zj) > 1.1 * j.R + .3 * abs(j.sroll) * j.L || xj < -j.rb - .05 || xj > j.L + .05) continue;
                        float Y = succulentRosette_topAt(sm.xy, j);
                        if (Y + mg <= ys) continue;                                 // clear (or not over j)
                        if (m < 4) need = max(need, succulentRosette_needPhi(f, sm.z, sm.w, Y + mg));
                        else raise = max(raise, Y + mg - ys);
                    }
                }
                f.P.y = min(f.P.y + max(raise, 0.), max(s.stemHeight, y0));
                if (need <= phi + 1e-4 && raise <= 1e-5) break;
                phi = clamp(max(phi, need), -1.2, 1.5);
            }
        }
        succulentRosette_cachePhi[k] = phi;
        succulentRosette_cacheDy[k] = f.P.y - y0;
        f.phi = phi; f.cphi = cos(phi); f.sphi = sin(phi);
        succulentRosette_cacheDir[k] = vec4(f.dir, f.L, succulentRosette_halfAngle(f, phi));
        succulentRosette_cacheSph[k] = succulentRosette_sphere(f);
        {   // leaf-frame box: u ∈ [−rb, L], |v| ≤ R, w ∈ mid-surface range ± thickest faces (+2 mm slack)
            float wr = 1. + .45 * f.dried, rmB = max(f.rm, min(.45 * (f.TU + f.TL) * 1.25, .85 * f.rb));
            float mHi = .5 * f.kappa * f.L * f.L + max(f.cup, 0.) * f.R, mLo = min(f.cup, 0.) * f.R;
            vec4 bx = vec4(-f.rb - .002, f.L + .002, f.R + .002, 0.);
            vec2 bw = vec2(mLo - 1.25 * f.TL * wr - rmB - .002, mHi + 1.25 * f.TU * wr + rmB + .002);
            // highest point of the box in rosette space (cos φ > 0 on the clamped range)
            bx.w = f.P.y + max(bx.x * f.sphi, bx.y * f.sphi) + f.cphi * (abs(f.sroll) * bx.z + f.croll * bw.y);
            succulentRosette_cacheBox[k] = bx;
            succulentRosette_cacheBoxW[k] = bw;
        }
        succulentRosette_cacheP[k] = f.P;
        succulentRosette_cacheRot[k] = vec4(f.cphi, f.sphi, f.croll, f.sroll);
    }
}


// Leaf-local coordinates (u, v, w) of a rosette-space point.
vec3 succulentRosette_local(vec3 q, SucculentRosetteLeaf f) {
    q -= f.P;
    float x = q.x * f.dir.x + q.z * f.dir.y, z = -q.x * f.dir.y + q.z * f.dir.x;
    float u = x * f.cphi + q.y * f.sphi, w = -x * f.sphi + q.y * f.cphi;
    return vec3(u, f.croll * z - f.sroll * w, f.sroll * z + f.croll * w);
}

// Leaf body. Returns the distance (rosette units) and, through out params, the section data.
float succulentRosette_body(vec3 l, SucculentRosetteLeaf f, SucculentRosetteSpec s,
                            out float d2o, out float zo, out float hU, out float hL, out float rmo) {
    float u = l.x, v = l.y;
    // outline: petiole → blade capsule, blade → tip capsule, mucro capsule
    float dA = succulentRosette_ucap(vec2(v, u), f.rb, f.R, f.Lc);
    float dB = succulentRosette_ucap(vec2(v, u - f.Lc), f.R, f.rt, f.Lt - f.Lc);
    float d2 = min(dA, dB);
    if (f.mu > 1e-4) {                                       // mucro: short tapering point
        float u0 = f.Lt + .4 * f.rt, r0 = min(.6 * f.rt, 2.4 * f.rm), r1 = 1.15 * f.rm;
        float hm = max(f.L - r1 - u0, (r0 - r1) * 1.05 + 1e-4);
        float dM = succulentRosette_ucap(vec2(v, u - u0), r0, r1, hm);
        d2 = smin(d2, dM, .3 * f.mu + 1e-4);
    }
    d2o = d2;
    // margin radius rm(u): blade rm, growing toward the petiole so the base section is a thick
    // rounded (near-terete) stalk built by the offset rather than by a steep core
    float ramp = smoothstep(0., f.Lc, u);
    float rmB = max(f.rm, min(.45 * (f.TU + f.TL) * 1.25, .85 * f.rb));
    float rm = mix(rmB, f.rm, ramp);
    float e = d2 + rm;
    // inset scale σ(u): petiole → blade
    float sig = max(mix(f.rb * 1.05, f.sig, ramp), 2. * rm);
    float q = sat(-e / sig);
    // thickness along the leaf: thick base, thinner toward the tip
    float tn = sat(u / f.L);
    float Tf = mix(1.25, .7, tn * tn * (3. - 2. * tn));
    float shU = 1. - (1. - q) * (1. - q) * (1. - q);
    float shL = mix(q * (2. - q), q, sat(s.keel));
    float wr = 0.;
    if (f.dried > 0.) wr = .45 * f.dried * sin(u * 6.2832 * 9. / f.L + 1.7 * sin(v * 9. / f.R));
    float cU = max(f.TU * Tf - rm, 0.), cL = max(f.TL * Tf - rm, 0.);
    hU = cU * shU * (1. + wr);
    hL = cL * shL * (1. - .6 * wr);
    float ch = sat(s.channel) * f.TU * Tf * exp(-(v * v) / (.03 * f.R * f.R + 1e-8)) * (1. - .6 * tn);
    hU = max(hU - ch * q, 0.);
    // mid-surface (curl + cup) on the clamped extent
    float uc = clamp(u, 0., f.L), vc = clamp(v, -f.R, f.R);
    float m = .5 * f.kappa * uc * uc + f.cup * vc * vc / f.R;
    float z = l.z - m;
    zo = z;
    float zz = max(z - hU, -z - hL);
    float dC = length(max(vec2(e, zz), 0.)) + min(max(e, zz), 0.) - rm;
    rmo = rm;
    // local Lipschitz bound
    float gm = length(vec2(f.kappa * uc, 2. * f.cup * vc / f.R));
    float tmax = max(f.TU, f.TL) * 1.25;
    float gh = 1.35 * (3. * cU + 2. * cL) / sig
             + 1.5 * tmax / f.L + 1.5 * (rmB - f.rm) / max(f.Lc, 1e-3)
             + sat(s.channel) * f.TU * 2.4 / max(.17 * f.R, 1e-4)
             + f.dried * .45 * tmax * (6.2832 * 9. / f.L + 15. / f.R);
    float G = gm + gh;
    return dC * 2. / (G + sqrt(G * G + 4.));
}

// The crown: a short tapered stem with a domed apex, leaf scars as shallow rings.
float succulentRosette_stem(vec3 q, SucculentRosetteSpec s) {
    float rs = max(s.stemRadius, .01);
    float top = s.stemHeight, bot = s.ground - .12;
    float r = rs * (1.05 - .2 * sat((q.y - bot) / max(top - bot, 1e-3)));   // slight taper, |dr/dy| small
    float rr = .45 * r;                                                      // domed apex radius
    vec2 w = vec2(length(q.xz) - (r - rr), q.y - (top - rr));
    float d = length(max(w, 0.)) + min(max(w.x, w.y), 0.) - rr;
    return max(d, bot - q.y);
}

float succulentRosette_leafD(vec3 q, SucculentRosetteLeaf f, SucculentRosetteSpec s) {
    float a, b, c, e, g;
    return succulentRosette_body(succulentRosette_local(q, f), f, s, a, b, c, e, g);
}

float succulentRosette_extent(SucculentRosetteSpec s) {
    return s.leafLength * 1.15 + s.stemRadius + .05;
}

// Core loop: returns min distance (rosette units), best leaf index, crown distance, 2nd-best.
float succulentRosette_scan(vec3 q, float curl, int N, SucculentRosetteSpec s, bool baked,
                            out int bestK, out float dStem, out float second) {
    dStem = succulentRosette_stem(q, s);
    float best = 1e3;
    second = 1e3;
    bestK = -1;
    bool track = s.trackGap > .5;
    // Each leaf is bounded by its box in the leaf frame (an isometry of rosette space, so the box
    // distance is an exact lower bound); a leaf whose bound ≥ the running best cannot change min()
    // and is skipped — nothing is clipped. Cached frames make this ≈ 30 flops per leaf.
    for (int k = 40 - 1; k >= 0; k--) {
        if (k >= N) continue;
        float thr = track ? second : min(best, dStem + s.fillet);
        if (baked) {     // constant tables: sphere bound, then the leaf (placement only for survivors)
            vec4 sb = N == 34 ? succulentRosette_bakeSph34[k] : succulentRosette_bakeSph19[k];
            if (length(q - sb.xyz) - sb.w >= thr) continue;
            SucculentRosetteLeaf fb = succulentRosette_leafBaked(k, N, curl, s);
            float e1, e2, e3, e4, e5;
            float db = succulentRosette_body(succulentRosette_local(q, fb), fb, s, e1, e2, e3, e4, e5);
            if (db < best) { second = best; best = db; bestK = k; }
            else if (db < second) second = db;
            continue;
        }
        vec4 cd = succulentRosette_cacheDir[k], rot = succulentRosette_cacheRot[k], bx = succulentRosette_cacheBox[k];
        vec2 bw = succulentRosette_cacheBoxW[k];
        vec3 r = q - succulentRosette_cacheP[k];
        float x = r.x * cd.x + r.z * cd.y, z = -r.x * cd.y + r.z * cd.x;
        float u = x * rot.x + r.y * rot.y, w0 = -x * rot.y + r.y * rot.x;
        vec3 l = vec3(u, rot.z * z - rot.w * w0, rot.w * z + rot.z * w0);
        vec3 bq = abs(l - vec3(.5 * (bx.x + bx.y), 0., .5 * (bw.x + bw.y))) - vec3(.5 * (bx.y - bx.x), bx.z, .5 * (bw.y - bw.x));
        float lb = length(max(bq, 0.)) + min(max(bq.x, max(bq.y, bq.z)), 0.);
        if (lb >= thr) continue;
        float d1, d2, d3, d4, d5;
        float d = succulentRosette_body(l, succulentRosette_leaf(k, N, curl, s), s, d1, d2, d3, d4, d5);
        if (d < best) { second = best; best = d; bestK = k; }
        else if (d < second) second = d;
    }
    return best;
}

float succulentRosetteDist(vec3 p, float spread, float curl, int leaves, SucculentRosetteSpec s) {
    float sp = max(spread, 1e-3);
    vec3 q = p / sp;
    int N = clamp(leaves, 1, 40);
    // conservative far-field bound: cylinder around the rosette
    float ext = succulentRosette_extent(s);
    float top = s.stemHeight + s.leafLength * 1.1;
    float bnd = max(length(q.xz) - ext, max(s.ground - .15 - q.y, q.y - top));
    if (bnd > .1) return bnd * sp;
    bool baked = succulentRosette_isBaked(N, curl, s);
    if (!baked) succulentRosette_prepare(N, curl, s);
    int bk; float ds, sec;
    float dl = succulentRosette_scan(q, curl, N, s, baked, bk, ds, sec);
    return smin(dl, ds, max(s.fillet, 1e-4)) * sp;
}

float succulentRosetteLeafDist(vec3 p, int k, float spread, float curl, int leaves, SucculentRosetteSpec s) {
    float sp = max(spread, 1e-3);
    int N = clamp(leaves, 1, 40);
    bool baked = succulentRosette_isBaked(N, curl, s);
    if (!baked) succulentRosette_prepare(N, curl, s);
    SucculentRosetteLeaf f;
    if (baked) f = succulentRosette_leafBaked(clamp(k, 0, N - 1), N, curl, s);
    else f = succulentRosette_leaf(clamp(k, 0, N - 1), N, curl, s);
    return succulentRosette_leafD(p / sp, f, s) * sp;
}

Rosette succulentRosette(vec3 p, float spread, float curl, int leaves, SucculentRosetteSpec s) {
    float sp = max(spread, 1e-3);
    vec3 q = p / sp;
    int N = clamp(leaves, 1, 40);
    Rosette r;
    r.along = 0.; r.leaf = 0.; r.rim = 0.; r.age = 0.; r.uv = vec2(0); r.thick = 0.; r.margin = 0.;
    r.tip = 0.; r.side = 0.; r.tAlong = vec3(0, 1, 0); r.tAcross = vec3(1, 0, 0); r.tNormal = vec3(0, 0, 1);
    r.part = 1.; r.dried = 0.; r.gap = 1e3; r.height = (q.y - s.ground) * sp; r.thickRel = 0.;
    float ext = succulentRosette_extent(s);
    float top = s.stemHeight + s.leafLength * 1.1;
    float bnd = max(length(q.xz) - ext, max(s.ground - .15 - q.y, q.y - top));
    if (bnd > .1) { r.d = bnd * sp; return r; }
    bool baked = succulentRosette_isBaked(N, curl, s);
    if (!baked) succulentRosette_prepare(N, curl, s);
    int bk; float ds, sec;
    float dl = succulentRosette_scan(q, curl, N, s, baked, bk, ds, sec);
    r.d = smin(dl, ds, max(s.fillet, 1e-4)) * sp;
    if (s.trackGap > .5) r.gap = sec * sp;
    if (bk < 0 || ds < dl - .25 * s.fillet) return r;         // crown
    SucculentRosetteLeaf f;
    if (baked) f = succulentRosette_leafBaked(bk, N, curl, s);
    else f = succulentRosette_leaf(bk, N, curl, s);
    vec3 l = succulentRosette_local(q, f);
    float d2, z, hU, hL, rmL;
    succulentRosette_body(l, f, s, d2, z, hU, hL, rmL);
    r.part = 0.;
    r.leaf = f.k; r.age = f.age; r.dried = f.dried;
    r.along = sat(l.x / f.L);
    r.rim = abs(l.y) / f.R;
    r.uv = l.xy / f.L;
    r.thick = (hU + hL + 2. * rmL) * sp;
    r.thickRel = (hU + hL + 2. * rmL) / max(s.thickness * s.leafLength, 1e-5);
    r.margin = max(-d2, 0.) * sp;
    r.tip = exp(-length(vec2(l.x - f.L, l.y)) / (.18 * f.L));
    r.side = clamp(z / max(.5 * (hU + hL) + f.rm, 1e-4), -1., 1.);
    // frame: mid-surface tangents in local (u, v, w), rotated back
    float uc = clamp(l.x, 0., f.L), vc = clamp(l.y, -f.R, f.R);
    vec3 tu = normalize(vec3(1., 0., f.kappa * uc)), tv = normalize(vec3(0., 1., 2. * f.cup * vc / f.R));
    vec3 tn = normalize(cross(tu, tv));
    // local → rosette rotation
    vec3 X = vec3(f.dir.x * f.cphi, f.sphi, f.dir.y * f.cphi);     // u axis
    vec3 W0 = vec3(-f.dir.x * f.sphi, f.cphi, -f.dir.y * f.sphi);  // w axis before roll
    vec3 V0 = vec3(-f.dir.y, 0., f.dir.x);                          // v axis before roll
    vec3 Vr = f.croll * V0 + f.sroll * W0, Wr = -f.sroll * V0 + f.croll * W0;
    r.tAlong = normalize(tu.x * X + tu.y * Vr + tu.z * Wr);
    r.tAcross = normalize(tv.x * X + tv.y * Vr + tv.z * Wr);
    r.tNormal = normalize(tn.x * X + tn.y * Vr + tn.z * Wr);
    return r;
}

Rosette succulentRosette(vec3 p, float spread, float curl, int leaves) {
    return succulentRosette(p, spread, curl, leaves, succulentRosetteSpec());
}

// ----------------------------------------------------------------- appearance
struct SucculentRosetteLook {
    vec3 albedo;   // sRGB
    float rough;
    float bloom;   // remaining wax bloom 0..1
    float pigment; // red stress pigment 0..1
    float rubbed;  // rubbed-off bloom 0..1
    vec3 transTint;// linear transmission tint per unit backlight (thickness-weighted)
};

// Fingerprint: elliptical whorl of ridges at a per-leaf spot in leaf uv.
float succulentRosette_print(vec2 uv, float k, float seed) {
    vec2 c = vec2(.55 + .2 * hash11(k * 3.1 + seed), (hash11(k * 5.3 + seed + 2.) - .5) * .25);
    vec2 d = (uv - c) * vec2(1., 1.35);
    d = rot2(hash11(k + seed * 1.3) * 3.) * d;
    float r = length(d);
    float spot = fallstep(.06, .12, r) * (.75 + .25 * vnoise(d * 40.));
    // ridge period ≈ .5 mm on a 5 cm leaf; faded by the screen-space phase rate so it cannot
    // alias into contour rings at hero distance (a glossy smudge there, ridges in close-ups)
    float ph = r * 700. + 3. * d.x;
    float ridges = .5 + .5 * sin(ph) * sat(1.2 - .6 * fwidth(ph));
    return spot * mix(.6, 1., ridges);
}

SucculentRosetteLook succulentRosetteLook(Rosette r, vec3 p, SucculentRosetteSpec s) {
    SucculentRosetteLook o;
    float a = r.age;
    if (r.part > .5) {                                      // crown: corky old stem, leaf-scar rings
        float ring = .5 + .5 * sin(r.height * 260.);
        o.albedo = mix(vec3(.40, .35, .26), vec3(.52, .47, .36), ring) * (.85 + .3 * vnoise(p * 90.));
        o.rough = .85; o.bloom = 0.; o.pigment = 0.; o.rubbed = 0.; o.transTint = vec3(0);
        return o;
    }
    float thickN = r.thickRel;                               // local thickness / nominal blade thickness
    // tissue: glaucous blue-green, paler/yellower toward the base and in young leaves
    float y = 1. - a;
    vec3 tissue = mix(vec3(.30, .46, .44), vec3(.50, .64, .60), y * y);
    tissue = mix(tissue, vec3(.50, .44, .52), .3 * sat(s.sun) * a * a * step(0., r.side));   // sun-stressed lavender cast
    tissue = mix(tissue, vec3(.66, .74, .66), fallstep(.0, .35, r.along) * .5);              // pale shaded base
    // stress pigment where thin (margins, tip), stronger on old sun-exposed leaves
    float thin = fallstep(.28, .75, thickN);
    float edge = max(smoothstep(.72, 1., r.rim), sat(r.tip * 1.3));
    float pig = sat(s.pigment) * sat(thin * (.55 + .45 * edge) * (.35 + .65 * sat(r.tip * 1.4)) * (.45 + .55 * mix(a, 1., sat(s.sun) * a)) * 1.6);
    pig = max(pig, sat(s.pigment) * sat(s.sun) * a * a * .35 * smoothstep(.4, 1., r.along));
    vec3 red = mix(vec3(.80, .36, .40), vec3(.62, .17, .22), sat(r.tip * 1.5));
    tissue = mix(tissue, red, pig);
    // wax bloom: young/centre leaves most; rubbed on old leaves at high points + fingerprints
    float bl = sat(s.bloom) * (.66 + .34 * y) * (1. - .3 * sat(s.sun) * a);
    float high = smoothstep(.75, 1.05, r.rim) * .5 + smoothstep(.75, 1., r.along) * .3;
    float prints = 0.;
    if (a > .55 && hash11(r.leaf * 7.7 + s.seed) > .45 && r.side > 0.) prints = succulentRosette_print(r.uv, r.leaf, s.seed);
    float rub = sat(s.rub) * sat(a * 1.3 - .25) * sat(high * .8 + prints + .35 * smoothstep(.6, .8, vnoise(p * 30.)) * a);
    bl *= 1. - .85 * rub;
    bl *= mix(.85, 1., step(0., r.side));                   // underside: slightly less bloom
    vec3 farina = vec3(.78, .85, .88);
    vec3 col = mix(tissue * (1. - .12 * rub), farina, (.58 + .17 * y) * bl * (1. - .45 * pig));
    col *= .93 + .1 * vnoise(p * 140.);
    // dried basal leaf: papery tan, darker in wrinkle hollows
    col = mix(col, vec3(.55, .44, .31) * (.8 + .25 * vnoise(p * 70.)), r.dried);
    o.albedo = col;
    o.rough = mix(mix(.42, .88, bl), .8, r.dried);
    o.bloom = bl; o.pigment = pig; o.rubbed = rub;
    // backlit transmission: thin tissue passes light, red where pigmented
    float tr = sat(s.translucency) * exp(-4. * thickN) * (1. - r.dried);
    o.transTint = tr * mix(vec3(.50, .72, .38), vec3(.95, .32, .30), pig);
    return o;
}

// Transmitted light weight for a sun from L seen from V at a leaf point with normal n:
// light enters the far face (n·L < 0) and exits toward the viewer, thickness-attenuated.
vec3 succulentRosetteTransmit(Rosette r, vec3 n, vec3 L, vec3 V, SucculentRosetteSpec s) {
    if (r.part > .5) return vec3(0);
    SucculentRosetteLook lk = succulentRosetteLook(r, vec3(0), s);
    float back = max(-dot(n, L), 0.);
    float fwd = pow(max(dot(-V, L), 0.), 2.);
    return lk.transTint * (.35 * back + .65 * back * fwd + .15 * fwd);
}

// Botanical portrait. Coordinates are normalized by individual blade length.
uniform float uTime;
uniform vec2 uResolution;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
struct Blade{vec3 base; mat3 frame; float len, lift, cup, width, roll;};
// 35 golden-angle insertions, youngest first. Tables store insertion radius,
// height, elevation, length / curl, cup, half-width, roll / horizontal and elevation axes.
const vec4 placement[35]=vec4[35](
vec4(0.0090000,0.4020000,1.3450000,0.0860000),
vec4(0.0090000,0.3930000,1.4480881,0.1203163),
vec4(0.0163152,0.3613116,1.3347111,0.1685785),
vec4(0.0204787,0.3400035,1.2906654,0.2066569),
vec4(0.0239401,0.3246843,1.2093312,0.2263859),
vec4(0.0270121,0.3128205,1.1857398,0.2698276),
vec4(0.0298236,0.3029502,1.0864604,0.2875556),
vec4(0.0324435,0.2942301,1.0823730,0.2945688),
vec4(0.0349142,0.2861736,0.9924760,0.3151791),
vec4(0.0372639,0.2785000,0.9318842,0.3459870),
vec4(0.0395128,0.2710472,0.9073905,0.3459021),
vec4(0.0416757,0.2637219,0.8722306,0.3726985),
vec4(0.0437640,0.2564701,0.8219324,0.3745288),
vec4(0.0457868,0.2492607,0.7881358,0.3939545),
vec4(0.0477514,0.2420758,0.7296154,0.3855398),
vec4(0.0496638,0.2349051,0.6946969,0.4102101),
vec4(0.0515288,0.2277424,0.5858807,0.4347318),
vec4(0.0533509,0.2205845,0.5903203,0.4284455),
vec4(0.0551335,0.2134293,0.5373132,0.4451821),
vec4(0.0568797,0.2062756,0.4863535,0.4862487),
vec4(0.0585923,0.1991229,0.4148198,0.4539052),
vec4(0.0602736,0.1919707,0.3866725,0.4673929),
vec4(0.0619257,0.1848187,0.3048219,0.4778175),
vec4(0.0635505,0.1776670,0.2700053,0.5170490),
vec4(0.0651497,0.1705153,0.2518765,0.4969973),
vec4(0.0667247,0.1633637,0.1740967,0.5487719),
vec4(0.0682769,0.1562122,0.1589601,0.5339764),
vec4(0.0698075,0.1490606,0.1120740,0.5513756),
vec4(0.0713176,0.1419091,0.0718799,0.5555882),
vec4(0.0728083,0.1487576,0.0355040,0.5809297),
vec4(0.0742804,0.1276061,-0.0116128,0.6052701),
vec4(0.0757349,0.1204545,-0.0884914,0.5951007),
vec4(0.0771725,0.1133030,-0.0940227,0.6266897),
vec4(0.0785940,0.1061515,-0.1558138,0.5964552),
vec4(0.0800000,0.1234389,-0.2257746,0.6090896));
const vec4 sectionData[35]=vec4[35](
vec4(0.0080000,0.3100000,0.2130000,-0.0420000),
vec4(0.0662235,0.4431646,0.2857429,0.0248092),
vec4(0.0496265,0.3298840,0.2857900,-0.0769044),
vec4(0.1085017,0.3266676,0.2513370,0.0830883),
vec4(0.0701266,0.3254501,0.2901016,0.0538968),
vec4(0.0740470,0.3292462,0.2498937,-0.0132262),
vec4(0.0733907,0.3269533,0.2755006,0.0759566),
vec4(0.0795915,0.3263321,0.2982700,0.0152746),
vec4(0.1057881,0.4407316,0.2780811,0.0096543),
vec4(0.0834081,0.4445582,0.2850156,0.0690389),
vec4(0.0804886,0.3816397,0.2792706,0.0176057),
vec4(0.1213421,0.3660866,0.2900419,0.0553273),
vec4(0.0714677,0.3570884,0.2936298,0.0337611),
vec4(0.0641716,0.4004230,0.2850863,0.0584452),
vec4(0.1204951,0.3479887,0.2615491,0.0525071),
vec4(0.1439835,0.4016598,0.2901394,0.0656844),
vec4(0.1182108,0.4004475,0.2672295,0.0939495),
vec4(0.0807596,0.3305021,0.2963384,-0.0955581),
vec4(0.1502707,0.4218040,0.2818036,0.0396234),
vec4(0.1025053,0.3884247,0.2746945,-0.0960862),
vec4(0.1249971,0.4061533,0.2690880,-0.0380878),
vec4(0.1431385,0.3474737,0.2672990,0.0974424),
vec4(0.1400520,0.3671037,0.2727207,-0.0342726),
vec4(0.1296050,0.3578055,0.2806658,0.0280644),
vec4(0.0904001,0.3350020,0.2767168,-0.0187900),
vec4(0.1348029,0.4242036,0.2827466,-0.0549110),
vec4(0.1427490,0.3812299,0.2879948,-0.0714422),
vec4(0.1018369,0.3395498,0.2895627,-0.0116206),
vec4(0.1007280,0.3155258,0.2924495,0.0167591),
vec4(0.1301012,0.4028347,0.2814612,0.0103780),
vec4(0.1781931,0.4284535,0.2661537,0.0093335),
vec4(0.1102250,0.3188145,0.2867144,0.0661752),
vec4(0.1217261,0.3435607,0.2801929,-0.0438879),
vec4(0.1874555,0.3481287,0.2825588,0.0444774),
vec4(0.1924855,0.3743111,0.2728997,0.0001850));
const vec4 axes[35]=vec4[35](
vec4(-0.9974400,0.0715000,0.2238825,0.9746161),
vec4(0.8009379,0.5987475,0.1224006,0.9924808),
vec4(-0.1311012,-0.9913690,0.2338982,0.9722611),
vec4(-0.5276003,0.8494928,0.2764814,0.9610193),
vec4(0.9733728,-0.2292277,0.3536451,0.9353797),
vec4(-0.8701445,-0.4927967,0.3756116,0.9267772),
vec4(0.3087412,0.9511461,0.4656208,0.8849843),
vec4(0.4027591,-0.9153060,0.4692342,0.8830738),
vec4(-0.9022110,0.4312949,0.5466182,0.8373820),
vec4(0.9450789,0.3268421,0.5963225,0.8027450),
vec4(-0.5080632,-0.8613198,0.6158039,0.7878995),
vec4(-0.2440749,0.9697564,0.6431200,0.7657654),
vec4(0.8110166,-0.5850231,0.6808071,0.7324628),
vec4(-0.9891671,-0.1467936,0.7051683,0.7090399),
vec4(0.6258809,0.7799186,0.7454308,0.6665830),
vec4(0.0779705,-0.9969557,0.7682478,0.6401526),
vec4(-0.7319309,0.6813789,0.8332254,0.5529334),
vec4(0.9987438,-0.0501079,0.8307625,0.5566271),
vec4(-0.7664750,-0.6422741,0.8590870,0.5118297),
vec4(0.0957157,0.9954087,0.8840431,0.4674053),
vec4(0.5968450,-0.8023566,0.9151890,0.4030250),
vec4(-0.9838925,0.1787614,0.9261690,0.3771087),
vec4(0.8430875,0.5377764,0.9539004,0.3001233),
vec4(-0.2612522,-0.9652706,0.9637695,0.2667366),
vec4(-0.4099744,0.9120970,0.9684465,0.2492217),
vec4(0.9294691,-0.3689000,0.9848834,0.1732185),
vec4(-0.9243417,-0.3815656,0.9873924,0.1582915),
vec4(0.4268588,0.9043183,0.9937263,0.1118395),
vec4(0.2752757,-0.9613653,0.9974178,0.0718180),
vec4(-0.8614951,0.5077660,0.9993698,0.0354965),
vec4(0.9837035,0.1797981,0.9999326,-0.0116126),
vec4(-0.6065747,-0.7950265,0.9960872,-0.0883760),
vec4(-0.1028819,0.9946936,0.9955831,-0.0938843),
vec4(0.7559480,-0.6546316,0.9878856,-0.1551841),
vec4(-0.9994085,-0.0343887,0.9746210,-0.2238614));
Blade blade(int i){
    vec4 a=axes[i],h=placement[i],s=sectionData[i];
    vec3 x=vec3(a.x*a.z,a.w,a.y*a.z), y=vec3(-a.y,0,a.x);
    vec3 z=cross(y,x);
    return Blade(vec3(h.x*a.x,h.y,h.x*a.y),mat3(x,y*cos(s.w)-z*sin(s.w),z*cos(s.w)+y*sin(s.w)),h.w,s.x,s.y,s.z,s.w);
}
float skin(vec3 q,Blade b,out float border){
    float u=sat(q.x), t=1.-u;
    float v=q.y-b.roll*u*(u-.43);
    float f=(.28+2.35*u-1.36*u*u)*(pow(max(.00001,1.-u*u*u*u),.72)*(1.-.54*smoothstep(.85,1.,u)));
    float taper=.73+.27*smoothstep(.28,.84,u);
    float w=max(.0005,b.width*taper*f*(1.+b.roll*v));
    border=w-abs(v);
    float fold=min(abs(v),.44);
    float z=q.z-b.lift*u*u-b.cup*fold*fold/b.width-b.roll*v*(u-.5);
    z-=(.025+.26*b.lift)*pow(u,15.)-.024*exp(-v*v/.006)*f;
    float h=max(.0002,(.108-.02*u+ .13*b.roll)*f*taper);
    float d=length(vec2(v*h/w,z*.99+.19*h))-h;
    return max(max(q.x-1.,-q.x),max(d*.81,-border*.42));
}
float sd(vec3 q,Blade b){float border;return skin(q,b,border);}
float trace(vec3 o,vec3 ray,int skip,inout int id,out float ao){
    float limit=ray.y<0.?-o.y/ray.y:3., vis=1.;
    ao=1.;
    // Compact crown, tapering to the growing point at the youngest insertion.
    float tStem=max(0.,(.419-o.y)/min(-.001,ray.y));
    if(ray.y<0.)for(int k=0;k<55;k++){
        vec3 x=o+tStem*ray;
        float h=max(x.y-.406,length(x.xz)-.014-.30*clamp(.39-x.y,0.,.267));
        if(h<.0002){if(tStem<limit){limit=tStem;id=-3;}break;}
        tStem+=h*.76;
        if(tStem>limit)break;
    }
    for(int i=0;i<35;i++){
        if(i==skip)continue;
        Blade b=blade(i);
        vec3 q=(o-b.base)*b.frame/b.len,r=ray*b.frame;
        if(skip!=-2){
            float gap=sd(q,b)*b.len;
            ao*=1.-.56*exp(-max(0.,gap)*31.);
        }
        if(skip!=-2 && vis<.01)continue;
        vec3 inv=sign(r)/max(abs(r),vec3(.000001));
        vec3 lo=(vec3(-.03,-.5,-.22)-q)*inv;
        vec3 hi=(vec3(1.02,.5,b.lift+.5*b.cup+.19)-q)*inv;
        if(skip!=-2){
            vec3 pad=.25*abs(inv);
            lo-=sign(hi-lo)*pad;
            hi+=sign(hi-lo)*pad;
        }
        vec3 e=min(lo,hi),h=max(lo,hi);
        float t=max(max(e.x,e.y),max(e.z,.0001)),end=min(min(h.x,h.y),min(h.z,limit/b.len));
        for(int j=0;j<300;j++){
            if(t>end+.0001)break;
            float d=sd(q+r*t,b);
            if(skip!=-2){
                vis=min(vis,4.6*d/t);
                if(vis<.01)break;
                t+=max(.29*d,.005);
            }else{
                if(d<.00018){id=i;limit=t*b.len;break;}
                t+=.49*d;
            }
        }
    }
    return skip==-2?limit:smoothstep(0.,1.,vis);
}
// A buried angular grain has a sloped crown and a broken fracture plane.
vec2 scree(vec2 x){
    vec2 cell=floor(x), f=fract(x),best=vec2(-1.);
    for(int i=0;i<9;i++){
        vec2 d=vec2(i%3,i/3)-1.,g=cell+d;
        vec2 key=hash22(g+39.);
        vec2 p=rot2(key.x*TAU)*(f-d-.18-.64*hash22(g));
        p.y*=1.+.83*key.y;
        float r=.095+.35*hash12(g+16.);
        float h=min((r-max(.89*length(p),max(abs(p.x),abs(p.y))))*1.36,r*.54+dot(p,key-.42));
        if(h>best.x)best=vec2(h,hash12(g-12.));
    }
    return best;
}
vec2 bed(vec2 p){
    vec2 a=scree(p*8.8),b=scree(rot2(.57)*p*23.);
    a.x=a.x/8.8-.005;
    b.x=b.x/23.;
    vec2 m=a.x>b.x?a:b;
    if(m.x<0.)m=vec2(0.,.04);
    m.x+=.013*(vnoise(p*21.)-.5)+.005*(vnoise(p*94.)-.5)+.002*vnoise(p*211.);
    return m;
}
vec3 earth(vec3 p,vec3 eye,vec3 L,float shade){
    p+=.05*eye/eye.y;
    vec2 m;
    for(int i=0;i<38;i++){
        m=bed(p.xz);
        float gap=p.y-m.x;
        if(gap<.0002)break;
        p-=eye*gap*.49;
    }
    vec2 e=vec2(.0015,0.);
    vec3 n=normalize(vec3(bed(p.xz-e).x-bed(p.xz+e).x,.003,bed(p.xz-e.yx).x-bed(p.xz+e.yx).x));
    float occ=1.,sun=1.;
    for(int i=1;i<=8;i++){
        float t=.002*float(i*i);
        float h=bed(p.xz+t*L.xz).x-p.y;
        sun=min(sun,smoothstep(-.22,.35,L.y-h/t));
        occ-=.096*sat((bed(p.xz+t*vec2(cos(2.4*float(i)),sin(2.4*float(i)))).x-p.y)/t);
    }
    vec3 rock=mix(vec3(.061,.038,.026),vec3(.278,.21,.163),pow(m.y,4.));
    rock*=.38+1.14*fbm(p.xz*132.);
    return rock*occ*occ*(.21+.82*shade*sun*sat(dot(L,n)))*(.8-.44*smoothstep(.46,1.18,length(p.xz)));
}
vec3 garden(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float az=2.355, tilt=.46;
    vec3 eye=vec3(sin(az)*sin(tilt),cos(tilt),cos(az)*sin(tilt));
    vec3 right=vec3(cos(az),0,-sin(az)),up=cross(eye,right);
    vec3 o=eye*2.+right*uv.x+up*uv.y+vec3(0,uCamMode==1?.492:.125,0);
    vec3 L=normalize(vec3(-.89,1.13+.37*cos(phase),-.65+.53*sin(phase)));
    if(uLightMode==2)L=normalize(vec3(1,.26,.1));
    if(uLightMode==3)L=normalize(vec3(.25,.34,-1));
    int id=-1,unused=-1;
    float ao;
    vec3 p=o-eye*trace(o,-eye,-2,id,ao);
    float sh=trace(p,L,id,unused,ao);
    ao=.093+.907*pow(ao,.68);
    if(id==-3){
        // Old insertion cushions below the growing apex.
        float cushion=0.;
        for(int i=0;i<35;i++){
            vec4 h=placement[i];
            vec3 d=p-vec3(h.x*axes[i].x,h.y,h.x*axes[i].y);
            cushion=max(cushion,exp(-dot(d,d)*1150.));
        }
        float cortex=fbm(vec2(p.y*93.,atan(p.z,p.x+.00001)*4.));
        vec3 stem=mix(vec3(.071,.085,.025),vec3(.229,.34,.084),smoothstep(.12,.31,p.y));
        return vec3(.035,.049,.011)*smoothstep(.27,.414,p.y)+stem*(.24+.65*cushion+.34*cortex)*(.4+.6*sh)*(.18+.82*ao);
    }
    if(id<0){
        vec3 sum=vec3(0);
        for(int j=0;j<9;j++){
            float a=2.4*float(j)+hash12(gl_FragCoord.xy)*TAU;
            vec2 lens=vec2(cos(a),sin(a))*.0023*sqrt(float(j));
            sum+=earth(p+vec3(lens.x,0.,lens.y),eye,L,sh);
        }
        return sum*(ao/9.);
    }
    Blade b=blade(id);
    vec3 q=(p-b.base)*b.frame/b.len;
    vec2 k=vec2(1,-1);
    float e=.0013;
    vec3 n=b.frame*normalize(k.xyy*sd(q+k.xyy*e,b)+k.yyx*sd(q+k.yyx*e,b)+k.yxy*sd(q+k.yxy*e,b)+k.xxx*sd(q+k.xxx*e,b));
    float border;skin(q,b,border);
    float age=float(id)/34.;
    vec2 uvL=vec2(q.x,q.y+.57*q.z)+float(id);
    float powder=fbm(uvL*6.);
    float drift=fbm(uvL*vec2(9.,28.));
    float dust=vnoise(uvL*158.);
    float wear=fbm(uvL*vec2(21.,54.));
    float patina=fbm(uvL*49.);
    // Sun stress at the mucro, fading down the two shoulders at unequal rates.
    float kLeaf=float(id);
    float exposure=hash11(kLeaf*8.16+3.);
    float u=q.x+.035*(wear-.5)+.05*(drift-.5);
    float rim=exp(-max(border,0.)/(.004+.017*patina*exposure));
    float blush=smoothstep(.788,.994,u)*(.23+.62*exposure)*(.28+.62*age);
    blush+=smoothstep(.914,.996,u)*.443+rim*(.06+.32*exposure)*smoothstep(.38,.94,u);
    float rub=smoothstep(.57,.735,.52*powder+.48*drift)*smoothstep(.16,.64,age);
    float wax=sat(.23+powder*.65+.2*patina-.39*rub)*smoothstep(.01,.55,age+.14*exposure);
    vec3 c=mix(vec3(.426,.586,.232),vec3(.087,.254,.143),smoothstep(.02,.47,age));
    c=mix(c,vec3(.147,.112,.098),age*age*.83);
    c=mix(c,vec3(.353,.486,.512),.495*wax);
    c=mix(c,vec3(.345,.109,.091),sat(blush));
    c*=.81+.15*patina+.144*dust+.10*wear;
    vec2 st=q.xy-vec2(.6+.22*exposure,.23*(hash11(kLeaf+5.)-.5));
    float scratch=length(vec2(st.x,2.9*(st.y+exposure*st.x-st.x*st.x)))+.059*(wear-.5);
    if(hash11(kLeaf+33.)>.887&&age>.37){
        c=mix(c,vec3(.109,.052,.023),fallstep(.014,.034,scratch));
        c=mix(c,vec3(.434,.273,.119)*patina,fallstep(.008,.017,scratch));
    }
    float freckle=smoothstep(.75,.94,vnoise(uvL*69.))*smoothstep(.60,.76,patina)*age;
    c=mix(c,vec3(.176,.052,.019),freckle);
    n=normalize(n+.031*(dust-.5)*b.frame[1]+.093*(drift-.5)*b.frame[0]);
    float nl=dot(n,L);
    vec3 sky=normalize(vec3(1.,.77,.14));
    float unusedAO;
    float opening=trace(p,sky,id,unused,unusedAO);
    float fill=ao*(.36+.33*n.y+.71*opening*sat(dot(sky,n)+.13));
    vec3 diffuse=c*(vec3(.272,.323,.369)*fill+vec3(1,.91,.77)*sh*max(0.,nl+.06)*(.36+.64*ao));
    vec3 trans=mix(vec3(.59,.652,.212),vec3(1.,.24,.08),sat(blush))*sh*max(0.,-nl)*(.062+.106*exp(-max(0.,border)*22.));
    float spec=.077*pow(sat(dot(n,normalize(eye+L))),12.)*sh+.042*pow(1.-sat(dot(n,eye)),3.)*ao;
    float core=exp(-age*9.);
    vec3 bounce=vec3(.224,.29,.064)*core*(.27+.73*sat(n.y))* (.41+.59*ao);
    return diffuse+trans+spec+bounce;
}
// Narkowicz ACES approximation (see THIRD_PARTY_NOTICES.md).
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    float scale=uCamMode==1?.61:1.462;
    vec2 offset=vec2(.22,-.27)/uResolution.y;
    vec3 c=.5*(garden((uv-offset)*scale)+garden((uv+offset)*scale))+vec3(.0014);
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
