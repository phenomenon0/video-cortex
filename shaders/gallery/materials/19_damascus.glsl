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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-19-damascus
// =============================================================================
// 19 · damascusEtch — pattern-welded steel as a 3D layer volume, etched
// =============================================================================
// Process. Pattern-welded ("Damascus") steel starts as a stack of alternating
// sheets of a high-carbon steel (1095: etches dark) and a nickel-bearing steel
// (15N20: ~2 % Ni, stays bright), forge-welded and drawn out into a bar. The
// bar is then deformed: twisted about its long axis, several twisted bars are
// welded side by side (alternating twist direction gives the "Turkish" /
// chevron look), the result is forged flat, sometimes grooved (ladder) or
// dimpled (raindrop) and forged flat again, and drawn out. The smith then
// grinds the shape (flats, bevels, chamfers, holes) *through* that deformed
// volume and etches it (ferric chloride): the carbon layers dissolve a few
// tens of µm deeper and take a dark oxide, the nickel layers stay proud; a
// light buff re-brightens the ridges. Every ground face is a slice through
// the SAME volume, so bands run continuously from face to bevel to chamfer.
//
// Model. The pattern is a scalar layer coordinate L(p) (in layer PAIRS) of
// the billet point p, built by applying the deformation history as inverse
// coordinate maps, last forging step first:
//
//   p (billet) ──ladder/raindrop──▶ y·(1−g(x,z))            grooves forged flat:
//              ──bar k of N──────▶ z − z_k                   layers under a groove rise
//              ──un-flatten──────▶ (y/f, (z−z_k)·f)          toward the surface
//              ──un-twist────────▶ rot(−θ),  θ = ±2π·twist·(x + φ_k)
//              ──stack───────────▶ L = (s + weld waviness)/layer + jitter(L)
//
//   end face of a 3-bar billet (x = const), alternate = 1:
//   ┌──────────┬──────────┬──────────┐ ▲ y
//   │ ╲╲╲╲╲╲╲╲ │ ╱╱╱╱╱╱╱╱ │ ╲╲╲╲╲╲╲╲ │ │   each bar: parallel layers rotated by
//   │ ╲╲╲╲╲╲╲╲ │ ╱╱╱╱╱╱╱╱ │ ╲╲╲╲╲╲╲╲ │ │   ±θ(x), squashed by `flatten`;
//   └──────────┴──────────┴──────────┘ └─▶ z   │ = forge-weld seams (`weld`)
//
// A flat ground parallel to x/z at depth y cuts each bar where the layers turn
// through the face: near θ ≈ 0 (layers parallel to the face) broad "stars",
// near θ ≈ ±90° tight lines, so a twisted bar shows the star / S-curve train
// whose shape changes with grinding depth; the same volume shows oblique
// lines on the sides and rotated parallel lines on the end face.
//
// Coordinates and units. p is in the BILLET frame: x = long (drawing / twist)
// axis, y = thickness, y = 0 the billet centre plane (twist axis, and the
// symmetry plane of ladder / raindrop forging), z = width, bars centred on
// z = 0. Lengths are world units; the hero scene uses 1 unit = 100 mm.
// `layer` is the thickness of one 1095 + 15N20 pair in the original
// (un-flattened) bar. Layer values are in pairs: L = 1 is one pair.
//
// Spec (DamascusEtchSpec)                                       default  range
//   layer       pair thickness in the original bar, world, > 0     .012   [.002, .1]
//   nickel      15N20 fraction of a pair                           .45    [.05, .95]
//   jitter      pair-thickness variation: pair = (1 ± jitter)      .22    [0, .8]
//   wave        forge-weld waviness amplitude, pairs               1.6    [0, 4]
//   waveScale   waviness wavelength, world, > 0                    .035   [.01, 1]
//   twist       turns per world unit along x (0 = straight)        0      [0, 40]
//   twistVar    tight / slack zones of the hand twist, radians     1.1    [0, 1.3]
//               (two octaves, ~1.2 and ~.5 twist pitches; fades in up to twist 1;
//               |dθ/dx| within 2π·twist·(1 ± .75·twistVar): monotone below 1.34)
//   bars        twisted bars welded side by side (rounded)         1      [1, 8]
//   barWidth    final width of one bar, world, > 0                 1.     [.02, 10]
//   flatten     final thickness / original bar side                1      [.25, 1]
//   alternate   1: neighbouring bars twist opposite (chevron)      1      {0, 1}
//   stretch     extra drawing-out of the stack features along x    1.5    [1, 8]
//   drawVar     uneven drawing: x' = x + drawVar·Ls·noise(x/Ls)     .15    [0, .3]
//               (|∂x'/∂x − 1| ≤ 3·drawVar: monotone below .33)
//   flattenVar  uneven flattening: y' = y·(1 ± flattenVar)         .15    [0, .3]
//   seamVar     wandering weld seams / uneven bar widths:          .12    [0, .25]
//               z' = z + seamVar·barWidth·noise (|∂z'/∂z − 1| ≤ 3.3·seamVar)
//   forgeScale  wavelength Ls of the forging irregularity, world   .15    [.03, 1]
//   ladder      ladder groove push: fraction of y removed under    0      [0, .8]
//               a groove (y → y·(1 − ladder·g))
//   ladderPeriod  groove pitch along x, world, > 0                 .08    [.02, 1]
//   raindrop    dimple push, same convention as ladder             0      [0, .8]
//   dropSpacing   dimple pitch (hex lattice), world, > 0           .1     [.03, 1]
//   etch        etch depth of the carbon layers, world             .00018 [0, .0008]
//               (18 µm at 1 unit = 100 mm; full oxide colour from 15 µm)
//   contrast    oxide darkness of the etched layers                .85    [0, 1]
//   polish      buffing of the proud nickel ridges                 .6     [0, 1]
//   diffuse     carbon-diffusion softness of a boundary, pairs     .05    [.005, .3]
//   soften      extra rounding of the relief edges, pairs          .12    [0, .5]
//   decarb      strength of decarb / weld lines beside boundaries  .35    [0, 1]
//   seamWidth   width of a bar-to-bar forge-weld seam, world       .0012  [0, .01]
//   seed        variation seed                                     0      any
// Every amount accepts exactly 0. With twist = 0, bars = 1 the volume is a
// straight (wavy) laminate: parallel lines on the side, contour / woodgrain
// on a face cut at a shallow angle to the layers. Ladder / raindrop push is
// proportional to |y|: it shows on faces ground away from the centre plane.
//
// Plausible twist rates. A bar of side S survives twisting while the shear at
// its corner, γ = 2π·turns·(S/√2), stays below ~4-5: pitch (1/twist) ≳ S.
// Smiths use pitch ≈ 1-4 bar sides. The hero uses 2.5 turns / 100 mm over
// 10.6 mm bars (pitch 40 mm after the final draw, γ ≈ 1.1); the `high_twist`
// test uses 8 turns / 100 mm (pitch 12.5 mm ≈ 1.2 S, γ ≈ 3.6, the practical
// limit). Twisting thins the layers seen on a cut by up to 1/(1 + γ); below
// the pixel footprint they fade to their mean (see AA).
//
// Anti-aliasing. damascusEtchVolume takes the pixel footprint (world units).
// The tangential gradient of L on the surface (plus the foreshortening along
// the view direction) converts it into a width w in pairs; the nickel
// indicator, the decarb lines and the relief are box-filtered analytically
// over [L − W/2, L + W/2], W = sqrt(w² + diffuse²), via the closed-form
// integral of a periodic pulse train. Fine or grazing layers fade to the
// mean grey instead of moiré. The gradient is a forward difference with step
// .2·layer·flatten (well above float noise of L ≲ 100 pairs) evaluated with
// the bar index held fixed, so seams do not produce spurious gradients.
// A caller that maps world points into the billet frame non-rigidly (e.g. a
// forged taper) passes footprint·J and divides by 1 + J·slope, where
// J ≥ |∂p_billet/∂p_world| (the hero knife does this, J ≤ 1.7).
//
// Relief. h ∈ [0, etch] is the height above the etched floor (nickel ridges
// at h = etch = the polished surface). A caller displaces the surface INWARD
// by `recess` = etch − h (so the field only grows: a far-field early-out that
// returns the plain distance is conservative) and divides by (1 + slope);
// `slope` ≥ |∇recess| is returned (etch·|∇L|/Wr from the box filter,
// Wr = sqrt(W² + soften²), plus etch·.75/seamWidth within two seam widths of
// a bar seam). The divisor is 1 + slope, not sqrt(1 + slope²): ∇recess is not
// tangential (L varies along the surface normal too, fastest where the layers
// lie parallel to the face), so |∇(d + recess)| can reach 1 + slope. The
// relief is filtered with Wr ≥ W, so the normal never aliases; with the
// defaults the ridge flanks slope ≲ .15.
//
// Result (DamascusEtch). Draft fields first (same meaning):
//   h          relief height above the etched floor, [0, etch], high on 15N20
//   alloy      filtered 15N20 fraction (1 = bright nickel layer)
//   seam       filtered coverage of the weld / decarb lines at layer boundaries
//   orientation twist angle θ at p, radians
// Appended:
//   layer      signed distance to the nearest layer boundary, pairs (+ in 15N20)
//   id         layer index (even = 15N20, odd = 1095), unfiltered
//   steel      unfiltered 15N20 mask (0/1)
//   L          continuous layer coordinate, pairs
//   recess     etch − h, world (inward displacement)
//   slope      bound on |∇recess|
//   weld       filtered bar-to-bar forge-weld seam mask
//   bar        bar index 0..N−1
//   normal     layer normal (unit ∇L), world
//   grad       |∇L|, pairs per world unit
//   width      filter width W used, pairs (AA diagnostic)
//   decarb     decarb-line coverage scaled by spec.decarb
//
// Entry points.
//   DamascusEtch damascusEtch(vec3 p, float spacing, float twist[, spec])
//       draft call: spacing = pair thickness, twist = radians per unit, a
//       single bar, no footprint (diffuse softness only). It is the same 3D
//       function, so on a top face it is a 2D slice of the volume.
//   DamascusEtch damascusEtchVolume(vec3 p, vec3 n, vec3 v, float footprint, spec)
//       full model; n = surface normal (vec3(0): isotropic 3D gradient),
//       v = unit direction towards the viewer (foreshortening), footprint =
//       pixel size at p in world units (0 = no AA).
//   DamascusEtchFinish damascusEtchFinish(DamascusEtch e, spec)
//       etched-and-buffed shading: satin 15N20 ridges (rough ≈ .26-.36), dark
//       matte oxide in the 1095 valleys, pale decarb lines, dark weld seams.
//
// Marching. A scene uses d' = (d + recess)/(1 + slope) only within a few
// etch depths of the surface; recommended STEP_SCALE .8 (the relief is
// microns). Cost: 4 layer-chain evaluations (value + 3 differences), each
// 3 vnoise; no loops.
//
// Changes from the draft. The draft was a 2D cosine stripe of a rotated y
// coordinate (`cos(TAU·y/spacing)` with a sine warp): unrelated stripes on
// every face, equal black/white duty, no relief, no anti-aliasing. Now: a 3D
// layer volume with a deformation history (stack + waviness + uneven layers,
// N twisted bars with alternating direction, per-bar phase and tight / slack
// twist zones, wandering weld seams and uneven bar widths, flattening and
// drawing out with smooth irregularity, ladder / raindrop forging), analytic
// box-filtered layers, a differential-etch relief with a Lipschitz bound,
// and an etch-and-buff finish helper. The draft call keeps its signature and
// fields; `h` is now
// the true etch relief (≤ etch, a few µm in world units) instead of
// spacing·.049·alloy, `seam` the boundary weld-line coverage instead of a
// smoothstep band, `orientation` the twist angle (unchanged meaning).
//
// Known limitations. Inverse maps are kinematic, not a forging simulation:
// flattening is an affine squash per bar (real bars bulge and the outer
// layers wrap round the corners) modulated by a smooth y-scale, the forging
// irregularity is a smooth separable warp (x by x, z by x and z), the
// ladder / raindrop push is a separable scale of y. Each bar's layers extend
// beyond its original square section (the caller keeps cuts within
// |y| ≲ barWidth·flatten²/2). Pair thickness varies from pair to pair, not
// along a pair, and the 15N20 fraction is the same in every pair (the box
// filter needs a periodic duty). Corner details where the twisted bars'
// corners meet a seam (often a cold-shut line in real billets) are not
// modelled. Box filtering is isotropic along L (the foreshortening is folded
// into one width).
// =============================================================================

struct DamascusEtchSpec {
    float layer, nickel, jitter, wave, waveScale;
    float twist, twistVar, bars, barWidth, flatten, alternate, stretch;
    float drawVar, flattenVar, seamVar, forgeScale;
    float ladder, ladderPeriod, raindrop, dropSpacing;
    float etch, contrast, polish, diffuse, soften, decarb, seamWidth, seed;
};

DamascusEtchSpec damascusEtchSpec() {
    return DamascusEtchSpec(.012, .45, .22, 1.6, .035,
                            0., 1.1, 1., 1., 1., 1., 1.5,
                            .15, .15, .12, .15,
                            0., .08, 0., .1,
                            .00018, .85, .6, .05, .12, .35, .0012, 0.);
}

struct DamascusEtch {
    float h; float alloy; float seam; float orientation;
    float layer; float id; float steel; float L; float recess; float slope;
    float weld; float bar; vec3 normal; float grad; float width; float decarb;
};

struct DamascusEtchFinish { vec3 albedo; float metal; float rough; };

// Fraction of [x − W/2, x + W/2] whose fract() lies in [a, b] (0 ≤ a ≤ b ≤ 1):
// closed-form integral of a periodic pulse train, divided by W.
float damascusEtch_prim(float x, float a, float b) { return floor(x) * (b - a) + clamp(fract(x) - a, 0., b - a); }
float damascusEtch_box(float x, float a, float b, float W) {
    return (damascusEtch_prim(x + .5 * W, a, b) - damascusEtch_prim(x - .5 * W, a, b)) / W;
}

// Ladder / raindrop push g(x, z) in [0, 1): the fraction by which layers were
// raised toward the surface where a groove / dimple was cut and forged flat.
float damascusEtch_push(vec3 p, DamascusEtchSpec s) {
    float g = 0.;
    if (s.ladder > 0.) {
        float c = .5 + .5 * cos(TAU * p.x / max(s.ladderPeriod, 1e-4));
        g += s.ladder * c * c * c;
    }
    if (s.raindrop > 0.) {
        float S = max(s.dropSpacing, 1e-4);
        vec2 cell = vec2(S, S * 1.7320508);
        vec2 a = mod(p.xz, cell) - .5 * cell;
        vec2 b = mod(p.xz + .5 * cell, cell) - .5 * cell;
        float d = min(length(a), length(b));
        float r = fallstep(0., .42 * S, d);
        g += s.raindrop * r * r;
    }
    return min(g, .9);
}

// Uneven pair thickness: pair boundaries moved to i + j·(hash(i) − .5) and L remapped piecewise
// linearly so the pairs keep integer indices. Monotone and continuous for j < 1; a pair is
// (1 ± j) of the mean. `slope` = dL'/dL of the current pair (≤ 1/(1 − j)), applied analytically to
// the gradient so a finite difference never straddles a kink.
float damascusEtch_edge(float i, float j, float seed) { return i + j * (hash11(i * .6180339 + seed * 1.37 + .17) - .5); }
float damascusEtch_jitter(float L, float j, float seed, out float slope) {
    slope = 1.;
    if (j <= 0.) return L;
    float i = floor(L);
    if (L < damascusEtch_edge(i, j, seed)) i -= 1.;
    else if (L >= damascusEtch_edge(i + 1., j, seed)) i += 1.;
    float a = damascusEtch_edge(i, j, seed), b = damascusEtch_edge(i + 1., j, seed);
    slope = 1. / max(b - a, 1e-4);
    return i + (L - a) * slope;
}

// Forging irregularity as one smooth inverse warp of billet space, applied before everything
// else (it is the last thing the hammer did): uneven drawing along x, uneven flattening (a
// y-scale that wanders along the bar) and wandering weld seams / uneven bar widths (a z-warp).
// Each term is monotone in its own axis for the documented ranges: |∂x'/∂x − 1| ≤ 3·drawVar,
// |∂z'/∂z − 1| ≤ 3.3·seamVar, y-scale in 1 ± flattenVar.
vec3 damascusEtch_forge(vec3 p, DamascusEtchSpec s) {
    float Ld = max(s.forgeScale, 1e-3), bw = max(s.barWidth, 1e-4);
    float x = p.x + s.drawVar * Ld * (2. * vnoise(vec2(p.x / Ld + s.seed * 1.7, 2.3)) - 1.);
    float y = p.y * (1. + s.flattenVar * (2. * vnoise(vec2(p.x / Ld * .8 + 3.1, p.z / Ld * .5 + s.seed)) - 1.));
    float z = p.z + s.seamVar * bw * (2. * vnoise(vec2(p.x / Ld * .7 + 7.7, p.z / bw * 1.1 + s.seed)) - 1.);
    return vec3(x, y, z);
}

// Smooth (pre-jitter) layer coordinate (pairs) of billet point p inside bar k; theta = twist angle.
float damascusEtch_stack(vec3 p0, float k, float nb, DamascusEtchSpec s, out float theta) {
    vec3 p = damascusEtch_forge(p0, s);
    float lay = max(s.layer, 1e-5), f = clamp(s.flatten, .2, 1.);
    float zc = (k - .5 * (nb - 1.)) * s.barWidth;
    float y = p.y * (1. - damascusEtch_push(p, s));
    vec2 c = vec2(y / f, (p.z - zc) * f);
    float sg = (s.alternate > .5 && mod(k, 2.) > .5) ? -1. : 1.;
    // per-bar phase of the twist train and tight / slack zones of the hand twist (two octaves,
    // |dθ/dx| stays within 2π·twist·(1 ± .75·twistVar), monotone for twistVar < 1.34); both fade in
    // with the twist so twist → 0 is a straight laminate
    float tw = sat(s.twist);
    float phase = TAU * hash11(k * 3.7 + s.seed * 1.3 + .4) * tw;
    float u = p.x * s.twist;
    float uneven = s.twistVar * tw * ((2. * vnoise(vec2(u * .8 + k * 5.3, 3.3 + s.seed)) - 1.)
                                     + .4 * (2. * vnoise(vec2(u * 1.9 + k * 2.9, 8.1 + s.seed)) - 1.));
    theta = sg * (TAU * u + phase + uneven);
    vec2 r = rot2(-theta) * c;                    // original bar cross-section: r.x = stack axis
    vec2 pl = vec2(p.x / max(s.stretch, 1.), r.y) / max(s.waveScale, 1e-4) + s.seed * 7.31 + k * 11.3;
    float wv = (2. * vnoise(pl) - 1.) + .45 * (2. * vnoise(pl * 2.3 + 5.1) - 1.);
    float L = (r.x + s.wave * lay * wv / 1.45) / lay + floor(hash11(k * 1.91 + s.seed + .7) * 9.) + .5 * s.nickel;
    return L;
}

DamascusEtch damascusEtchVolume(vec3 p, vec3 n, vec3 v, float footprint, DamascusEtchSpec s) {
    float nb = max(floor(s.bars + .5), 1.), bw = max(s.barWidth, 1e-4);
    // bar index from a meandering forge-weld seam
    float zs = damascusEtch_forge(p, s).z;
    float b = zs / bw + .5 * nb;
    float k = clamp(floor(b), 0., nb - 1.);
    float j = floor(b + .5);
    float ds = (j >= 1. && j <= nb - 1.) ? abs(b - j) * bw : 1e3;   // distance to the nearest internal seam

    float theta, tq, js;
    float L0 = damascusEtch_stack(p, k, nb, s, theta);
    float L = damascusEtch_jitter(L0, clamp(s.jitter, 0., .8), s.seed + k * 2.71, js);
    float e = max(.2 * max(s.layer, 1e-5) * clamp(s.flatten, .2, 1.), 1e-5);
    vec3 g = vec3(damascusEtch_stack(p + vec3(e, 0, 0), k, nb, s, tq),
                  damascusEtch_stack(p + vec3(0, e, 0), k, nb, s, tq),
                  damascusEtch_stack(p + vec3(0, 0, e), k, nb, s, tq)) - L0;
    g *= js / e;
    float gl = length(g);

    // tangential gradient on the surface + foreshortening along the view
    float w2 = dot(g, g);
    if (dot(n, n) > .25) {
        vec3 nn = normalize(n);
        vec3 gt = g - nn * dot(g, nn);
        w2 = dot(gt, gt);
        vec3 vp = v - nn * dot(v, nn);
        float lv = length(vp);
        if (lv > 1e-4) {
            float ndv = clamp(dot(nn, v), .12, 1.);
            float a = dot(gt, vp / lv);
            w2 += a * a * (1. / (ndv * ndv) - 1.);
        }
    }
    float w = max(footprint, 0.) * sqrt(w2);
    float dif = max(s.diffuse, .005);
    float W = sqrt(w * w + dif * dif);

    float nk = clamp(s.nickel, .05, .95);
    float alloy = damascusEtch_box(L, 0., nk, W);
    float lw = min(.07, .5 * (1. - nk));                     // decarb line width in the 1095, pairs
    float line = damascusEtch_box(L, nk, nk + lw, W) + damascusEtch_box(L, 1. - lw, 1., W);
    line = clamp(line, 0., 1.);

    float ph = fract(L);
    float steel = ph < nk ? 1. : 0.;
    float sd = ph < nk ? min(ph, nk - ph) : -min(ph - nk, 1. - ph);

    // bar-to-bar weld seam: thin line, coverage-weighted below one pixel
    float sw = max(s.seamWidth, 0.);
    float fp = max(footprint, 1e-6);
    float weld = sw > 0. ? fallstep(.5 * sw - .5 * fp, .5 * sw + .5 * fp + 1e-6, ds) * min(1., sw / fp) : 0.;
    float blend = sw > 0. ? smoothstep(0., 2. * sw, ds) : 1.;   // relief meets the seam continuously

    // relief: the etch rounds the ridge edges over `soften` pairs (on top of the footprint)
    float sf = max(s.soften, 0.);
    float Wr = sqrt(W * W + sf * sf);
    float alloyR = damascusEtch_box(L, 0., nk, Wr);
    float lineR = clamp(damascusEtch_box(L, nk, nk + lw, Wr) + damascusEtch_box(L, 1. - lw, 1., Wr), 0., 1.);
    float dec = s.decarb * line;
    float hRel = max(alloyR, .6 * s.decarb * lineR);
    hRel = mix(.5, hRel, blend);                              // seam: a faint slag line, mid-deep
    float et = max(s.etch, 0.);
    float h = et * hRel;

    DamascusEtch r;
    r.h = h; r.alloy = alloy; r.seam = line; r.orientation = theta;
    r.layer = sd; r.id = floor(L) * 2. + (1. - steel); r.steel = steel; r.L = L;
    r.recess = et - h;
    r.slope = et * (gl / Wr + (ds < 2. * sw ? .75 / max(sw, 1e-6) : 0.));
    r.weld = weld; r.bar = k;
    r.normal = gl > 1e-6 ? g / gl : vec3(0, 1, 0);
    r.grad = gl; r.width = W; r.decarb = dec;
    return r;
}

DamascusEtch damascusEtch(vec3 p, float spacing, float twist, DamascusEtchSpec s) {
    s.layer = max(spacing, 1e-5);
    s.twist = abs(twist) / TAU;
    s.bars = 1.;
    s.flatten = 1.;
    s.alternate = 0.;
    s.seamVar = 0.;                                  // one bar: no weld seams to wander
    DamascusEtch r = damascusEtchVolume(p * vec3(1, 1, sign(twist) < 0. ? -1. : 1.), vec3(0), vec3(0), 0., s);
    return r;
}
DamascusEtch damascusEtch(vec3 p, float spacing, float twist) {
    return damascusEtch(p, spacing, twist, damascusEtchSpec());
}

// Etched, lightly buffed finish. Proud 15N20 ridges: bright satin silver
// (albedo .76, rough .34 → .24 with polish); etched 1095 valleys: dark grey,
// slightly warm matte oxide (albedo ≈ .14/.12/.10, metal .15, rough .7) — a
// tonal range dark grey to bright silver, never pure black / white; decarb
// lines pale; weld seams a little darker. Colour contrast develops with etch
// depth (full at 15 µm = .00015 world).
DamascusEtchFinish damascusEtchFinish(DamascusEtch e, DamascusEtchSpec s) {
    float c = sat(s.contrast) * sat(s.etch / .00015);
    vec3 bright = vec3(.76, .765, .75);
    vec3 oxide = vec3(.145, .125, .1);
    vec3 dark = mix(bright * vec3(1.015, 1., .985), oxide, c);   // unetched: a faint ghost only
    dark = mix(dark, vec3(.45, .44, .42), sat(e.decarb) * c);
    float a = e.alloy;
    DamascusEtchFinish f;
    f.albedo = mix(dark, bright, a);
    f.albedo = mix(f.albedo, vec3(.1, .09, .08), .4 * e.weld * c);
    f.metal = mix(mix(1., .15, c), 1., a);
    f.rough = mix(mix(.32, .7, c), mix(.34, .24, sat(s.polish)), a);
    return f;
}

// Inspection host. Both specimens rest on the same slate bed.
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float bell(float x){return exp(-x*x);}
vec3 localPoint(vec3 p,bool rear){
    p.xz=rot2(rear?.024:.105)*(p.xz-(rear?vec2(.074,-.321):vec2(.045,.299)));
    p.y-=.049;
    return p;
}
float blank(vec3 p,bool rear){
    vec2 b=rear?vec2(.51,.214):vec2(.698,.223);
    float cr=rear?.036:.083;
    vec2 q=abs(p.xz)-b+cr;
    float side=length(max(q,0.))+min(max(q.x,q.y),0.)-cr;
    float bore=(rear?.046:.053)-length(p.xz-vec2(rear?.365:-.548,0));
    float h=abs(p.y)-.049;
    float bevel=rear?.018:.026;
    float d=max(side,bore);
    d=max(d,.70710678*max(side+h+bevel,bore+h+.012));
    return smax(d,h,.005);
}
float sceneD(vec3 p){return min(blank(localPoint(p,false),false),blank(localPoint(p,true),true));}
vec3 normalBlank(vec3 p,bool rear){
    vec2 e=vec2(.00045,0);
    return normalize(vec3(blank(p+e.xyy,rear)-blank(p-e.xyy,rear),
                          blank(p+e.yxy,rear)-blank(p-e.yxy,rear),
                          blank(p+e.yyx,rear)-blank(p-e.yyx,rear)));
}
float visibility(vec3 p,vec3 l){
    float t=.001,k=1.;
    for(int i=0;i<30;i++){
        float d=sceneD(p+l*t);
        k=min(k,2.7*d/t);
        if(k<.001||t*l.y>.1)break;
        t+=max(d,.001);
    }
    return smoothstep(0.,1.,k);
}
vec3 sampleScene(vec2 uv,float pixel,float phase){
    bool macro=uCamMode==1;
    vec3 v=normalize(vec3(.15,.84,.57));
    vec3 right=normalize(cross(vec3(0,1,0),v));
    vec3 p=(macro?vec3(-.384,.07,.365):vec3(.037,.05,-.005))+right*uv.x+cross(v,right)*uv.y;
    p+=v*((.098-p.y)/v.y);
    vec3 l=normalize(vec3(-.66+.44*sin(phase),uLightMode==2?.24:.9,uLightMode==3?-1.4:-.53));
    for(int i=0;i<80;i++){
        float d=sceneD(p);
        if(d<.000015||p.y<0.)break;
        p-=v*d*.96;
    }
    if(p.y<0.||sceneD(p)>.00002){
        p-=v*p.y/v.y;
        float dist=max(sceneD(p+vec3(0,.048,0)),0.);
        float grain=fbm(rot2(.69)*p.xz*vec2(13,18))+.28*vnoise(p.xz*431.);
        float pool=bell(length((p.xz+vec2(.46,.36))*vec2(.93,1.2)));
        return vec3(.028,.031,.035)*(.42+.94*grain)*(.48+pool)*(.21+.79*visibility(p,l))*(.34+.66*smoothstep(0.,.085,dist));
    }
    bool rear=blank(localPoint(p,true),true)<.000025;
    vec3 q=localPoint(p,rear);
    vec3 n=normalBlank(q,rear);
    vec3 view=v;
    view.xz=rot2(rear?.024:.105)*v.xz;
    DamascusEtchSpec s=damascusEtchSpec();
    s.bars=rear?1.:3.;
    s.barWidth=rear?.49:.155;
    s.flatten=rear?.59:.89;
    s.twist=rear?0.:2.15;
    s.seed=rear?3.1:1.3;
    s.wave=rear?1.48:.84;
    s.layer=rear?.0085:.0093;
    s.raindrop=rear?.55:0.;
    s.dropSpacing=.17;
    s.contrast=.99;
    s.jitter=.36;
    s.nickel=.36;
    s.etch=.00026;
    s.soften=.092;
    s.diffuse=.031;
    s.polish=.91;
    DamascusEtch e=damascusEtchVolume(q,n,view,pixel,s);
    DamascusEtchFinish f=damascusEtchFinish(e,s);
    // Derivative of rounded, filtered ridge height in the surface tangent plane.
    float w=length(vec2(e.width,s.soften));
    float slope=(damascusEtch_box(e.L+.024,0.,s.nickel,w)-damascusEtch_box(e.L-.024,0.,s.nickel,w))*s.etch*e.grad/.048;
    vec3 N=normalize(n-slope*(e.normal-n*dot(e.normal,n)));
    N.xz=rot2(rear?-.024:-.105)*N.xz;
    vec3 r=reflect(-v,N);
    vec2 st=vec2(q.x+.02*q.z,q.z+.7*q.y);
    float brush=vnoise(st*vec2(12,1120))-.5;
    float fleck=vnoise(q*694.)-.5;
    float rough=f.rough+.09*brush+.055*fleck;
    float a=.69*sin(phase)+.24*cos(phase);
    vec3 ray=p+r*.69;
    float u=ray.x+.38*ray.z-a+.024*brush;
    float spec=bell(u/(.082+.34*rough))+.28*bell((u+.24)/(.047+.24*rough));
    float edge=bell((r.y-.04)/.19)+.52*bell((r.x+.76)/.13);
    float warm=bell((ray.x-.36*ray.z-.7+.21*cos(phase))/.27);
    vec3 env=vec3(.084,.108,.138)+vec3(.87,.94,1.)*(spec*1.65+edge)+vec3(1.,.81,.59)*warm*.85;
    float strip=ray.x-.26*ray.z+.55+.18*cos(phase)+.03*brush;
    env+=vec3(.59,.76,.98)*(.69*bell(strip/.175)+.7*bell((strip-.103)/.038));
    env*=.76+.24*smoothstep(-.44,.24,r.y);
    if(uLightMode==2)env=env*.42+vec3(1.5,1.1,.72)*edge;
    if(uLightMode==3)env=env*.28+vec3(.79,.88,1.)*bell((ray.z+.63)/.26)*2.;
    float ao=.26+.74*smoothstep(.0,.093,p.y);
    float lit=visibility(p+N*.0004,l)*sat(dot(N,l));
    float reveal=smoothstep(.72,.99,abs(n.y));
    float rim=(1.-reveal)*smoothstep(.12,.65,abs(n.y));
    env+=rim*(.44+.36*cos(phase+4.*q.x));
    vec3 c=f.albedo*mix(vec3(.068+.164*lit),env,f.metal);
    return (c+vec3(.024,.03,.04)*rim)*ao*(1.+.32*brush+.31*fleck);
}
void main(){
    float pixel=(uCamMode==1?.48:1.28)/uResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(.464)*(vec2(i%2,i/2)-.5)*.45;
        c+=.25*sampleScene((gl_FragCoord.xy+offset-.5*uResolution)*pixel,pixel*.64,TAU*fract(uTime/3.));
    }
    c=pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
