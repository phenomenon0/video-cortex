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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-06-thinfilm
// =============================================================================
// 06 · thinfilm — soap films: interference optics, drainage, shared walls
// =============================================================================
// Real structure. A soap bubble is a water sheet 10 nm .. 2 µm thick between
// two surfactant monolayers. Its colour is thin-film interference: light
// reflected at the front face (air→water, no phase change) and at the back face
// (water→air, half-wave phase shift) recombine with an optical path difference
// 2·n·d·cosθt. Thickness therefore IS the colour, and it changes with time and
// place: gravity drains the sheet, so it is thinnest at the top (where it turns
// into a black film of ~10-30 nm with a sharp, ragged edge), thicker toward the
// bottom; the draining liquid swirls (2D incompressible flow along the film)
// so the iso-thickness colour bands are advected into eddies and fine
// horizontal striations; at the Plateau borders (the liquid channels where
// films meet) thin film elements are pulled in and rise as plumes ("marginal
// regeneration"), and the film thickens just before the border. Bubbles that
// touch share a single wall (septum) — a spherical cap whose curvature is the
// pressure difference (Laplace-Young: 1/r_s = 1/r_small - 1/r_big) — and three
// films meet along a border at 120°. On a wet surface a bubble is a hemisphere
// meeting the liquid at 90° with a small meniscus. Optically the film is clear:
// R ≈ 0 .. 16 % at normal incidence, R → 1 at grazing, T = 1 - R; you see
// straight through it (parallel faces, no net refraction).
//
// Model.
//   Optics   soapFilmReflectance: exact two-beam Airy reflectance of a free
//            film (r23 = -r12, so d → 0 gives R → 0 = black film), s and p
//            polarisation averaged, n = ior, cosθt from Snell, evaluated at 16
//            wavelengths 400..700 nm (20 nm bins) and integrated to linear sRGB
//            with a CIE-1931 colour-matching table (Wyman-Sloan-Shirley 2013
//            multi-lobe fit, bin-averaged, XYZ→sRGB(D65), equal-energy white:
//            each RGB column sums to 1, so a flat spectrum R maps to grey R).
//            Every bin's cos δ is replaced by its average over the 20 nm bin
//            (factor sinc(Δδ/2)), so thick films (> ~2 µm) fade to the
//            incoherent white 2r²/(1+r²) instead of aliasing into false colour.
//   Thickness soapFilmThickness: d = nominal · drainage profile P(s) ·
//            striation, swirled, black cap, plumes, border thickening:
//              s      drainage coordinate 0 at the film top .. 1 at its bottom
//              P(s)   = top + (1-top)(1+γ) s^γ  (mean 1 over a sphere, whose
//                     area is uniform in height), mixed with 1 by `drainage`
//              swirl  3 back-advection steps along u = n × ∇ψ (ψ = value noise,
//                     a stream function → divergence-free along the film); the
//                     vertical displacement shifts s, so the bands curl
//              black  s_adv < blackCap → blackNm, edge width blackEdge, plus
//                     a few black spots just below the edge
//              plumes thin fingers (×(1-.65·plumes)) within plumeReach of a
//                     Plateau border, elongated along the film-vertical
//              border ×(1 + borderNm·exp(-bd/borderWidth)) near a junction
//   Geometry Bubble i is (c_i, r_i). Power function σ_i = (|p-c_i|²-r_i²)/(2r_i)
//            (≈ signed distance near the sphere, |∇σ_i| = 1 on it); air has
//            σ = 0. Each point belongs to the cell with the smallest σ: films
//            are the walls between cells (bubble|air = outer film, bubble|bubble
//            = septum). σ_i - σ_j = 0 is a sphere through the two spheres'
//            intersection circle with curvature 1/r_i - 1/r_j, i.e. exactly the
//            Laplace-Young septum, PROVIDED the spheres meet at the Plateau
//            angle (outer normals 60° apart ⇔ |c_i-c_j|² = r_i²+r_j²-r_i r_j,
//            soapFilmPlateauDistance). Then all wall gradients are unit at the
//            junctions and three walls meet at exactly 120° (verified
//            numerically for a 0.62/0.44/0.31 triple cluster: 120.000°). A
//            wet floor (y = floorY) is a mirror plane: bubbles centred on it
//            are hemispheres meeting it at 90°, septa between them are
//            vertical-axis caps.
//
//   Section through a double bubble (r_big left, r_small right) + floor:
//
//           ___________         outer film (bubble|air, sphere i)
//         /            \___
//        /              ╲  \    septum (sphere of the pencil, bulges into
//       |    big   (    ) small)        the BIG bubble, radius r_s)
//        \              ╱__/    Plateau border: concave liquid triangle at the
//   ~~~~~~╲____________/~~~~    120° junction (radius borderRadius); at the
//         meniscus (90°)        floor a meniscus fillet (radius `meniscus`)
//
//   SDF (soapFilmClusterDist). Each cell is max(e_i, s_ij ..., floor) with
//   e_i = |p-c_i|-r_i and s_ij the exact signed distance to the septum sphere
//   (or plane), corners rounded by a quadratic smax of radius borderRadius.
//   Outer envelope O = smin_i e_i (fillet borderRadius) smin floor (fillet
//   `meniscus`). The liquid = O minus the union of cells shrunk by `shell`:
//   a sheet `shell` thick inside every outer film, 2·shell across a septum,
//   concave-triangle Plateau borders and a meniscus where films meet. All
//   pieces are exact or under-estimating distances combined with min/max and
//   quadratic smin/smax (gradient = convex combination), so |∇| ≤ 1: no
//   Lipschitz scaling is needed; STEP_SCALE .8 (harness default) is safe.
//   The sheet thickness is chosen > NORMAL_EPS of the scene so normals from
//   central differences stay inside one side.
//
//   Ray crossings (soapFilmCrossings) are analytic and independent of the
//   SDF's rounding: every root on every sphere and septum is kept if the two
//   cells it separates have the smallest σ there (min-partition test) and it is
//   above the floor. A studyOptics path then walks the sorted crossings,
//   accumulating T·R·L_reflected and multiplying T per crossing.
//
// Coordinates and units. World units are the caller's; the hero scene uses
// 1 unit = 10 cm. Thickness in nm. Gravity is -y. cosines are of the angle in
// air between the ray and the film normal (any orientation).
//
// Spec (SoapFilmSpec)                                       default  range
//   ior          refractive index of the film liquid          1.33  [1, 1.6]
//   drainage     gravity drainage amount, 0 = uniform         1.    [0, 1]
//   topRatio     drained thickness at s=0 / mean (pre-black)  .14   [.02, 1]
//   drainPower   profile exponent γ                           .7    [.2, 3]
//   blackCap     drain-coordinate extent of black film        .085  [0, .7]
//                (scaled by drainage; 0 = none)
//   blackNm      black film thickness, nm                     18.   [0, 60]
//   blackEdge    black boundary half-width (drain coord)      .008  [0, .1]
//   swirl        advection strength (0 = straight bands)      .9    [0, 2]
//   swirlScale   eddies per bubble radius                     2.2   [.3, 8]
//   striation    fine streak modulation, fraction of d        .3    [0, .9]
//   plumes       marginal-regeneration thinning depth         .7    [0, 1]
//   plumeCount   plume fingers per radian of border           9.    [1, 40]
//   plumeReach   plume height, fraction of the bubble radius  .35   [0, 1]
//   borderNm     thickening factor at a Plateau border        1.5   [0, 8]
//   borderWidth  thickening falloff, world units              .02   [0, .2]
//   borderRadius Plateau border radius, world units           .01   [0, .05]
//   shell        half-thickness of the rendered sheet, world  .003  [.0005, .02]
//   meniscus     wetting meniscus radius at the floor, world  .03   [0, .1]
//   floorY       y of the wet support plane                   0.
//   onFloor      1 = clip cells at floorY (hemispheres)       1.    {0, 1}
//   seed         pattern phase (≈ film age / instance)        0.
//
// Result (SoapFilm): d (signed distance; single bubble: sphere, cluster: liquid
// sheet), nm (thickness, nm), normal (outer film: outward; septum: from cell
// `cell` toward `other`), tangent (horizontal film tangent, along the bands),
// flow (down-slope film tangent = drainage direction), drain (0 top .. 1
// bottom), border (0..1 Plateau border/meniscus mask), black (0..1 black film
// mask), plume (0..1 marginal-regeneration mask), cell (bubble index),
// other (neighbour bubble, -1 = air (outer film)).
//
// Numerical bounds. Divisors guarded: radii ≥ 1e-4, k-threshold |k|·r < 1e-3
// switches a septum sphere (radius > 1000 r) to its plane, smooth min/max with
// k = 0 degrade to min/max, smoothstep edges kept apart (≥ 1e-4), reflectance
// cos clamped ≥ 1e-4 so the Airy denominator (1-r²)² > 0. Crossings: at most
// SOAPFILM_HITS (12) kept per ray (6 bubbles produce ≤ 8 on any straight line
// in practice). Caustic: 48 θ samples per meridian with sign-change roots,
// Jacobian by finite differences (h = 1e-3), gain softly clamped at
// SOAPFILM_CAUSTIC_MAX to stand for the finite size of the light.
//
// Changes from the draft. Draft: an ellipsoid (y squashed 7 %) whose nm was a
// height ramp + one noise, and a 3-cosine "spectrum" normalised to its max;
// the scene painted that as albedo + emission and blended a grey "through"
// colour, so bubbles were opaque tinted balls that intersected each other.
// Now: `soapFilm(p, radius, thickness)` keeps its signature (true sphere
// distance, revised thickness model, appended result fields); overload with
// SoapFilmSpec. `soapFilmSpectrum(nm, mu)` keeps its signature and meaning
// (interference colour 0..1 at view cosine mu) but is now the physical
// reflectance divided by twice its incoherent (thick-film) value, so thick
// film = .5 grey, black film = 0. New: soapFilmReflectance (absolute RGB R),
// soapFilmInterface (R and T with the border liquid), soapFilmThickness,
// cluster geometry (soapFilmPlateauDistance/Place/Third, soapFilmClusterDist,
// soapFilmClusterWhich, soapFilmCluster, soapFilmClusterFilm), analytic ray
// crossings (soapFilmCrossings), and the inner-reflection floor caustic
// (soapFilmCaustic / soapFilmClusterCaustic).
//
// Known limitations. Only two-beam interference per film (the R² multiple
// bounces inside the sheet are in the Airy denominator, multiple reflections
// BETWEEN films are not traced). The Plateau border is a mask on the analytic
// crossing (more reflective, less transmissive) plus rounded SDF geometry; its
// refraction is not traced. A septum's drainage coordinate uses the vertical
// extent of the two-ball lens, not of the cap itself. Nested bubbles and
// bubbles not at the Plateau distance are accepted but then walls are not at
// 120°. The caustic models the single inner reflection of each floor-resting
// bubble's own outer film (septa ignored), thickness from the noise-free
// profile; the convex outer reflection's faint halo is not modelled.
// =============================================================================

const int SOAPFILM_MAX = 6;                // max bubbles in a cluster
const int SOAPFILM_HITS = 12;              // crossings kept per ray
const float SOAPFILM_CAUSTIC_MAX = 40.;    // soft clamp of the caustic gain (≈ a 2-3° light source)
const float SOAPFILM_FAR = 1e4;

// Integrals of Wyman, Sloan and Shirley (2013), Eq. 4 / Table 1, over
// 360..410, fourteen 20 nm bands, and 690..830 nm. Apply the linear sRGB
// matrix, then normalize each RGB column so an equal-energy spectrum is white.
const vec3 SOAPFILM_CMF[16] = vec3[16](
    vec3(0.0013403, -0.0018440, 0.0188090),
    vec3(0.0186219, -0.0203736, 0.1554382),
    vec3(0.0357044, -0.0436914, 0.3714706),
    vec3(-0.0002627, -0.0181259, 0.3542494),
    vec3(-0.0464533, 0.0398033, 0.1769298),
    vec3(-0.0982306, 0.1251771, 0.0477178),
    vec3(-0.1364431, 0.2444673, -0.0089749),
    vec3(-0.0835323, 0.2948116, -0.0316863),
    vec3(0.0684274, 0.2485393, -0.0335970),
    vec3(0.2535542, 0.1459655, -0.0258438),
    vec3(0.3743944, 0.0353352, -0.0146618),
    vec3(0.3370869, -0.0221481, -0.0061251),
    vec3(0.1895257, -0.0214771, -0.0022593),
    vec3(0.0682722, -0.0068734, -0.0009272),
    vec3(0.0156683, -0.0002890, -0.0003820),
    vec3(0.0023263, 0.0007232, -0.0001573));

struct SoapFilmSpec {
    float ior, drainage, topRatio, drainPower, blackCap, blackNm, blackEdge;
    float swirl, swirlScale, striation, plumes, plumeCount, plumeReach;
    float borderNm, borderWidth, borderRadius, shell, meniscus, floorY, onFloor, seed;
};

SoapFilmSpec soapFilmSpec() {
    return SoapFilmSpec(1.33, 1., .14, .7, .085, 18., .008,
                        .9, 2.2, .3, .7, 9., .35,
                        1.5, .02, .01, .003, .03, 0., 1., 0.);
}

struct SoapFilm {
    float d;          // signed distance (draft field)
    float nm;         // film thickness, nm (draft field)
    vec3 normal;      // (draft field)
    vec3 tangent;     // horizontal film tangent
    vec3 flow;        // down-slope film tangent (drainage direction)
    float drain;      // 0 top .. 1 bottom
    float border;     // Plateau border / meniscus mask
    float black;      // black film mask
    float plume;      // marginal regeneration mask
    int cell;         // bubble index
    int other;        // neighbour bubble, -1 = air
};

// ------------------------------------------------------------------ helpers
float soapFilmSmin(float a, float b, float k) {
    if (k <= 0.) return min(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return min(a, b) - h * h * k * .25;
}
float soapFilmSmax(float a, float b, float k) { return -soapFilmSmin(-a, -b, k); }
float soapFilmFall(float lo, float hi, float x) { return 1. - smoothstep(lo, max(hi, lo + 1e-4), x); }
float soapFilmSinc(float x) { return abs(x) < 1e-3 ? 1. - x * x / 6. : sin(x) / x; }

// ------------------------------------------------------------------ optics
// Unpolarised thin-film reflectance (linear RGB) of a free film of thickness
// nm and index ior in air, for cosi = cos of the incidence angle in air.
vec3 soapFilmReflectance(float nm, float cosi, float ior) {
    float ci = clamp(abs(cosi), 1e-4, 1.);
    float n = max(ior, 1.);
    float ct = sqrt(max(1. - (1. - ci * ci) / (n * n), 0.));
    float rs = (ci - n * ct) / (ci + n * ct), rp = (n * ci - ct) / (n * ci + ct);
    float s2 = rs * rs, p2 = rp * rp;
    float opd = 4. * PI * n * max(nm, 0.) * ct;           // δ·λ
    vec3 R = vec3(0);
    for (int k = 0; k < 16; k++) {
        float lam = 400. + 20. * float(k);
        float delta = opd / lam;
        float c = cos(delta) * soapFilmSinc(.5 * delta * 20. / lam);
        float Rs = 2. * s2 * (1. - c) / max(1. + s2 * s2 - 2. * s2 * c, 1e-6);
        float Rp = 2. * p2 * (1. - c) / max(1. + p2 * p2 - 2. * p2 * c, 1e-6);
        R += SOAPFILM_CMF[k] * .5 * (Rs + Rp);
    }
    return clamp(R, 0., 1.);
}

// Incoherent (thick-film) reflectance, the d → ∞ limit of the above.
float soapFilmIncoherent(float cosi, float ior) {
    float ci = clamp(abs(cosi), 1e-4, 1.), n = max(ior, 1.);
    float ct = sqrt(max(1. - (1. - ci * ci) / (n * n), 0.));
    float rs = (ci - n * ct) / (ci + n * ct), rp = (n * ci - ct) / (n * ci + ct);
    float s2 = rs * rs, p2 = rp * rp;
    return .5 * (2. * s2 / (1. + s2) + 2. * p2 / (1. + p2));
}

// Draft entry: interference colour 0..1 (R / (2 R_incoherent)): black film 0,
// thick film .5 grey, constructive peaks ≈ 1.
vec3 soapFilmSpectrum(float nm, float mu) {
    float n = 1.33;
    return clamp(soapFilmReflectance(nm, mu, n) / max(2. * soapFilmIncoherent(mu, n), 1e-6), 0., 1.);
}

// Reflectance and transmittance of one film crossing, including the Plateau
// border liquid (a curved water channel: reflects broadly, deflects transmitted
// light out of the line of sight).
void soapFilmInterface(SoapFilm f, float cosi, SoapFilmSpec s, out vec3 R, out vec3 T) {
    R = soapFilmReflectance(f.nm, cosi, s.ior);
    T = 1. - R;
    float b = clamp(f.border, 0., 1.);
    R = mix(R, vec3(.2), .7 * b);
    T = mix(T, vec3(.4), b);
}

// ------------------------------------------------------------------ thickness
float soapFilmProfile(float s, SoapFilmSpec sp) {
    float top = clamp(sp.topRatio, 0., 1.), g = max(sp.drainPower, .05);
    float P = top + (1. - top) * (1. + g) * pow(clamp(s, 0., 1.), g);
    return mix(1., P, clamp(sp.drainage, 0., 1.));
}

// q: film point in bubble-unit coordinates (|q| ≈ 1), nrm: film normal,
// drain: 0 top .. 1 bottom, bd: distance to the nearest junction (world),
// rad: bubble radius (world), thickness: nominal nm, salt: per-film seed.
float soapFilmThickness(vec3 q, vec3 nrm, float drain, float bd, float rad, float thickness,
                        SoapFilmSpec s, float salt, out float black, out float plume) {
    vec3 off = vec3(17.3, 5.1, 11.7) * (salt + s.seed);
    float sc = max(s.swirlScale, .05);
    vec3 w = q * sc + off, w0 = w;
    // back-advection along u = n × ∇ψ (divergence-free along the film)
    for (int k = 0; k < 3; k++) {
        vec4 nd = noised(w * .9);
        vec4 nd2 = noised(w * 2.1 + 3.7);
        vec3 u = cross(nrm, nd.yzw + .45 * nd2.yzw);
        w -= u * s.swirl * .22;
    }
    vec3 disp = w - w0;
    float sAdv = drain - disp.y / (2. * sc) * clamp(s.drainage + .25, 0., 1.);
    float nm = thickness * soapFilmProfile(sAdv, s);
    // fine horizontal striations carried by the same flow
    float st = vnoise(w * vec3(1.6, 6.5, 1.6)) * .65 + vnoise(w * vec3(3.1, 13., 3.1)) * .35;
    nm *= 1. + s.striation * (st - .5) * 1.4;
    // marginal regeneration: thin fingers rising from the borders
    float env = soapFilmFall(0., max(s.plumeReach, 0.) * rad, bd) * step(1e-6, s.plumeReach);
    float pc = max(s.plumeCount, .5);
    float fing = smoothstep(.52, .78, vnoise(vec3(q.x * pc, q.y * pc * .22 - .6 * s.seed, q.z * pc) + off.yzx));
    plume = clamp(s.plumes, 0., 1.) * env * fing;
    nm *= 1. - .65 * plume;
    // thickening into the Plateau border
    nm *= 1. + max(s.borderNm, 0.) * exp(-bd / max(s.borderWidth, 1e-5)) * step(1e-6, s.borderWidth);
    // black film cap with a sharp ragged edge and a few spots below it
    float cap = max(s.blackCap, 0.) * clamp(s.drainage, 0., 1.);
    float e = max(s.blackEdge, 1e-4);
    float spots = smoothstep(.74, .78, vnoise(w0 * 5.3 + 9.1)) * soapFilmFall(cap, cap + .09, sAdv);
    black = step(1e-6, cap) * max(soapFilmFall(cap - e, cap + e, sAdv), spots);
    nm = mix(nm, max(s.blackNm, 0.), black);
    return max(nm, 0.);
}

// Frame + attributes for a film point.
SoapFilm soapFilmMake(float d, vec3 nrm, vec3 q, float drain, float bd, float rad,
                      float thickness, SoapFilmSpec s, float salt, int cell, int other) {
    SoapFilm f;
    f.d = d; f.normal = nrm; f.drain = drain; f.cell = cell; f.other = other;
    vec3 t = cross(vec3(0, 1, 0), nrm);
    float tl = length(t);
    f.tangent = tl > 1e-4 ? t / tl : normalize(cross(vec3(0, 0, 1), nrm));
    f.flow = cross(f.tangent, nrm);                 // = down-slope (−y projected)
    f.border = soapFilmFall(0., s.borderRadius, bd) * step(1e-6, s.borderRadius);
    f.nm = soapFilmThickness(q, nrm, drain, bd, rad, thickness, s, salt, f.black, f.plume);
    return f;
}

// ------------------------------------------------------------------ single bubble (draft API)
SoapFilm soapFilm(vec3 p, float radius, float thickness, SoapFilmSpec s) {
    float r = max(radius, 1e-4);
    float l = length(p);
    vec3 n = l > 1e-6 ? p / l : vec3(0, 1, 0);
    return soapFilmMake(l - r, n, n, .5 - .5 * n.y, SOAPFILM_FAR, r, thickness, s, 0., 0, -1);
}
SoapFilm soapFilm(vec3 p, float radius, float thickness) { return soapFilm(p, radius, thickness, soapFilmSpec()); }

// ------------------------------------------------------------------ cluster geometry
// Centre distance at which two bubbles meet at the Plateau angle.
float soapFilmPlateauDistance(float r1, float r2) { return sqrt(max(r1 * r1 + r2 * r2 - r1 * r2, 0.)); }
// Centre of a bubble of radius r resting on bubble a along direction dir.
vec3 soapFilmPlateauPlace(vec4 a, float r, vec3 dir) { return a.xyz + normalize(dir) * soapFilmPlateauDistance(a.w, r); }
// Centre of a bubble of radius r touching both a and b at the Plateau angle, on
// the side of `hint` (the result lies in the plane through a, b, a + hint).
vec3 soapFilmPlateauThird(vec4 a, vec4 b, float r, vec3 hint) {
    float dab = max(length(b.xyz - a.xyz), 1e-4);
    vec3 e1 = (b.xyz - a.xyz) / dab;
    vec3 e2 = hint - e1 * dot(hint, e1);
    e2 = length(e2) > 1e-6 ? normalize(e2) : normalize(cross(e1, vec3(0, 1, .01)));
    float da = soapFilmPlateauDistance(a.w, r), db = soapFilmPlateauDistance(b.w, r);
    float x = (da * da - db * db + dab * dab) / (2. * dab);
    return a.xyz + e1 * x + e2 * sqrt(max(da * da - x * x, 0.));
}

float soapFilmPower(vec3 p, vec4 b) { vec3 d = p - b.xyz; float r = max(b.w, 1e-4); return (dot(d, d) - r * r) / (2. * r); }
bool soapFilmOverlap(vec4 a, vec4 b) {
    float d = length(a.xyz - b.xyz);
    return d < a.w + b.w && d > abs(a.w - b.w);
}
// σ_i - σ_j = k/2 |p|² - p·m + e
void soapFilmSeptumCoef(vec4 bi, vec4 bj, out float k, out vec3 m, out float e) {
    float ri = max(bi.w, 1e-4), rj = max(bj.w, 1e-4);
    k = 1. / ri - 1. / rj;
    m = bi.xyz / ri - bj.xyz / rj;
    e = (dot(bi.xyz, bi.xyz) - ri * ri) / (2. * ri) - (dot(bj.xyz, bj.xyz) - rj * rj) / (2. * rj);
}
bool soapFilmSeptumIsPlane(float k, vec4 bi, vec4 bj) { return abs(k) * min(bi.w, bj.w) < 1e-3; }
// Exact signed distance to the septum, negative on bubble i's side.
float soapFilmSeptumDist(vec3 p, vec4 bi, vec4 bj) {
    float k, e; vec3 m;
    soapFilmSeptumCoef(bi, bj, k, m, e);
    if (soapFilmSeptumIsPlane(k, bi, bj)) return (e - dot(p, m)) / max(length(m), 1e-6);
    vec3 c = m / k;
    float R = sqrt(max(dot(c, c) - 2. * e / k, 0.));
    return sign(k) * (length(p - c) - R);
}

// Rounded cell of bubble i (negative inside).
float soapFilmCell(vec3 p, int i, vec4 b[SOAPFILM_MAX], int n, SoapFilmSpec s) {
    vec4 bi = b[i];
    float c = length(p - bi.xyz) - bi.w;
    float kb = max(s.borderRadius, 0.);
    for (int j = 0; j < SOAPFILM_MAX; j++) {
        if (j >= n) break;
        if (j == i || !soapFilmOverlap(bi, b[j])) continue;
        c = soapFilmSmax(c, soapFilmSeptumDist(p, bi, b[j]), kb);
    }
    if (s.onFloor > .5) c = soapFilmSmax(c, s.floorY - p.y, kb);
    return c;
}

// Distance to the liquid of the whole cluster: sheets, septa, Plateau borders, meniscus.
float soapFilmClusterDist(vec3 p, vec4 b[SOAPFILM_MAX], int n, SoapFilmSpec s) {
    float kb = max(s.borderRadius, 0.);
    float O = SOAPFILM_FAR, C = SOAPFILM_FAR;
    for (int i = 0; i < SOAPFILM_MAX; i++) {
        if (i >= n) break;
        O = soapFilmSmin(O, length(p - b[i].xyz) - b[i].w, kb);
        C = min(C, soapFilmCell(p, i, b, n, s));
    }
    if (s.onFloor > .5) O = soapFilmSmin(O, p.y - s.floorY, max(s.meniscus, 0.));
    float d = max(O, -(C + max(s.shell, 1e-5)));
    if (s.onFloor > .5) d = max(d, s.floorY - p.y);
    return d;
}

// Which wall a point is on: (cell, other) with other = -1 for air. Picks the
// two smallest of {σ_i} ∪ {0 (air)}.
ivec2 soapFilmClusterWhich(vec3 p, vec4 b[SOAPFILM_MAX], int n) {
    float a1 = 0., a2 = SOAPFILM_FAR;
    int i1 = -1, i2 = -1;
    for (int i = 0; i < SOAPFILM_MAX; i++) {
        if (i >= n) break;
        float v = soapFilmPower(p, b[i]);
        if (v < a1) { a2 = a1; i2 = i1; a1 = v; i1 = i; }
        else if (v < a2) { a2 = v; i2 = i; }
    }
    if (i1 == -1) {               // air is lowest: nearest bubble's outer film
        float best = SOAPFILM_FAR;
        for (int i = 0; i < SOAPFILM_MAX; i++) {
            if (i >= n) break;
            float v = length(p - b[i].xyz) - b[i].w;
            if (v < best) { best = v; i1 = i; }
        }
        return ivec2(max(i1, 0), -1);
    }
    return ivec2(i1, i2);
}

// Film attributes at a point x on wall id = (cell, other).
SoapFilm soapFilmClusterFilm(vec3 x, ivec2 id, vec4 b[SOAPFILM_MAX], int n, float thickness, SoapFilmSpec s) {
    int i = clamp(id.x, 0, SOAPFILM_MAX - 1);
    vec4 bi = b[i];
    float bd = SOAPFILM_FAR;
    if (s.onFloor > .5) bd = max(x.y - s.floorY, 0.);
    float top = bi.y + bi.w, bot = bi.y - bi.w;
    vec3 nrm, q;
    float rad = bi.w, salt = float(i);
    if (id.y < 0) {
        nrm = normalize(x - bi.xyz);
        q = nrm;
        for (int k = 0; k < SOAPFILM_MAX; k++) {
            if (k >= n) break;
            if (k != i && soapFilmOverlap(bi, b[k])) bd = min(bd, abs(length(x - b[k].xyz) - b[k].w));
        }
    } else {
        int j = clamp(id.y, 0, SOAPFILM_MAX - 1);
        vec4 bj = b[j];
        float k, e; vec3 m;
        soapFilmSeptumCoef(bi, bj, k, m, e);
        nrm = normalize(k * x - m + vec3(0, 1e-7, 0));
        vec4 bs = bi.w < bj.w ? bi : bj;
        q = (x - bs.xyz) / bs.w;
        rad = bs.w;
        salt = 7. + float(i + j) + .37 * float(min(i, j));
        top = min(top, bj.y + bj.w); bot = max(bot, bj.y - bj.w);
        bd = min(bd, min(abs(length(x - bi.xyz) - bi.w), abs(length(x - bj.xyz) - bj.w)));
        for (int l = 0; l < SOAPFILM_MAX; l++) {
            if (l >= n) break;
            if (l == i || l == j) continue;
            if (soapFilmOverlap(bi, b[l])) bd = min(bd, abs(soapFilmSeptumDist(x, bi, b[l])));
            if (soapFilmOverlap(bj, b[l])) bd = min(bd, abs(soapFilmSeptumDist(x, bj, b[l])));
        }
    }
    if (s.onFloor > .5) bot = max(bot, s.floorY);
    float drain = clamp((top - x.y) / max(top - bot, 1e-4), 0., 1.);
    return soapFilmMake(0., nrm, q, drain, bd, rad, thickness, s, salt, i, id.y);
}

// Full evaluation at an arbitrary point (distance + nearest wall's attributes).
SoapFilm soapFilmCluster(vec3 p, vec4 b[SOAPFILM_MAX], int n, float thickness, SoapFilmSpec s) {
    SoapFilm f = soapFilmClusterFilm(p, soapFilmClusterWhich(p, b, n), b, n, thickness, s);
    f.d = soapFilmClusterDist(p, b, n, s);
    return f;
}

// ------------------------------------------------------------------ analytic ray crossings
void soapFilmInsert(float t, ivec2 id, inout int cnt, inout float ht[SOAPFILM_HITS], inout ivec2 hid[SOAPFILM_HITS]) {
    if (cnt == SOAPFILM_HITS && t >= ht[SOAPFILM_HITS - 1]) return;
    int k = min(cnt, SOAPFILM_HITS - 1);
    for (int it = 0; it < SOAPFILM_HITS; it++) {         // shift larger entries up
        if (k <= 0 || ht[k - 1] <= t) break;
        ht[k] = ht[k - 1]; hid[k] = hid[k - 1];
        k--;
    }
    ht[k] = t; hid[k] = id;
    cnt = min(cnt + 1, SOAPFILM_HITS);
}

bool soapFilmWallValid(vec3 x, int i, int j, vec4 b[SOAPFILM_MAX], int n, SoapFilmSpec s) {
    if (s.onFloor > .5 && x.y < s.floorY) return false;
    float v = j < 0 ? 0. : soapFilmPower(x, b[i]);
    if (j >= 0 && v > 0.) return false;
    for (int k = 0; k < SOAPFILM_MAX; k++) {
        if (k >= n) break;
        if (k == i || k == j) continue;
        if (soapFilmPower(x, b[k]) < v) return false;
    }
    return true;
}

// Sorted film crossings of the ray ro + t·rd, t in (tmin, tmax). Returns the count.
int soapFilmCrossings(vec3 ro, vec3 rd, float tmin, float tmax, vec4 b[SOAPFILM_MAX], int n, SoapFilmSpec s,
                      out float ht[SOAPFILM_HITS], out ivec2 hid[SOAPFILM_HITS]) {
    int cnt = 0;
    for (int k = 0; k < SOAPFILM_HITS; k++) { ht[k] = SOAPFILM_FAR; hid[k] = ivec2(0, -1); }
    for (int i = 0; i < SOAPFILM_MAX; i++) {
        if (i >= n) break;
        vec3 oc = ro - b[i].xyz;
        float bq = dot(oc, rd), cq = dot(oc, oc) - b[i].w * b[i].w, h = bq * bq - cq;
        if (h < 0.) continue;
        h = sqrt(h);
        for (int r = 0; r < 2; r++) {
            float t = r == 0 ? -bq - h : -bq + h;
            if (t <= tmin || t >= tmax) continue;
            if (soapFilmWallValid(ro + rd * t, i, -1, b, n, s)) soapFilmInsert(t, ivec2(i, -1), cnt, ht, hid);
        }
        for (int j = 0; j < SOAPFILM_MAX; j++) {
            if (j >= n) break;
            if (j <= i || !soapFilmOverlap(b[i], b[j])) continue;
            float k, e; vec3 m;
            soapFilmSeptumCoef(b[i], b[j], k, m, e);
            float t0 = -1., t1 = -1.;
            if (soapFilmSeptumIsPlane(k, b[i], b[j])) {
                float dn = dot(rd, m);
                if (abs(dn) > 1e-7) t0 = (e - dot(ro, m)) / dn;
            } else {
                vec3 c = m / k;
                float R2 = max(dot(c, c) - 2. * e / k, 0.);
                vec3 o2 = ro - c;
                float b2 = dot(o2, rd), h2 = b2 * b2 - (dot(o2, o2) - R2);
                if (h2 >= 0.) { h2 = sqrt(h2); t0 = -b2 - h2; t1 = -b2 + h2; }
            }
            for (int r = 0; r < 2; r++) {
                float t = r == 0 ? t0 : t1;
                if (t <= tmin || t >= tmax) continue;
                if (soapFilmWallValid(ro + rd * t, i, j, b, n, s)) soapFilmInsert(t, ivec2(i, j), cnt, ht, hid);
            }
        }
    }
    return cnt;
}

// ------------------------------------------------------------------ floor caustic
// Light (direction L toward the light, unit irradiance normal to L) that enters
// a floor-resting bubble b, reflects once off the inside of its own film and
// lands on the floor point x (inside the bubble). Returns the added floor
// irradiance (RGB, per unit light irradiance), from the exact meridional ray
// family (parallel rays reflected in a sphere: P = c + r(sinθ u - cosθ L),
// d = cos2θ L - sin2θ u), root-found per pixel, Jacobian-weighted.
vec3 soapFilmLandPoint(vec3 c, float r, vec3 L, vec3 u, float th, float fy, out float ok) {
    vec3 P = c + r * (sin(th) * u - cos(th) * L);
    vec3 d = cos(2. * th) * L - sin(2. * th) * u;
    ok = d.y < -1e-4 ? 1. : 0.;
    return P + d * (fy - P.y) / min(d.y, -1e-4);
}

vec3 soapFilmCaustic(vec3 x, vec3 L, vec4 b, float thickness, SoapFilmSpec s, int self, vec4 bs[SOAPFILM_MAX], int n) {
    vec3 c = b.xyz, dx = x - c;
    float r = max(b.w, 1e-4);
    if (dot(dx, dx) >= r * r) return vec3(0);
    float z = dot(dx, L);
    vec3 tr = dx - L * z;
    float rho = length(tr);
    vec3 u = rho > 1e-6 ? tr / rho : normalize(cross(L, abs(L.y) < .9 ? vec3(0, 1, 0) : vec3(1, 0, 0)));
    vec3 v = cross(L, u);
    vec3 E = vec3(0);
    const int NS = 48;
    float prevG = 0., prevT = 0.;
    for (int k = 0; k <= NS; k++) {
        float th = -1.5607 + 3.1214 * float(k) / float(NS);
        float g = (rho - r * sin(th)) * cos(2. * th) + (z + r * cos(th)) * sin(2. * th);
        if (k > 0 && prevG * g <= 0. && prevG != g) {
            float t0 = prevT + (th - prevT) * prevG / (prevG - g);
            vec3 P = c + r * (sin(t0) * u - cos(t0) * L);
            vec3 Q = c + r * (sin(t0) * u + cos(t0) * L);
            vec3 d = cos(2. * t0) * L - sin(2. * t0) * u;
            bool valid = dot(x - P, d) > 0. && d.y < 0. && P.y > s.floorY && Q.y > s.floorY
                      && soapFilmWallValid(P, self, -1, bs, n, s) && soapFilmWallValid(Q, self, -1, bs, n, s);
            if (valid) {
                float hh = 1e-3, o0, o1, o2;
                vec3 A0 = soapFilmLandPoint(c, r, L, u, t0, s.floorY, o0);
                vec3 A1 = soapFilmLandPoint(c, r, L, u, t0 + hh, s.floorY, o1);
                vec3 u2 = cos(hh) * u + sin(hh) * v;
                vec3 A2 = soapFilmLandPoint(c, r, L, u2, t0, s.floorY, o2);
                float J = abs(cross(A1 - A0, A2 - A0).y) / (hh * hh);
                float src = r * r * abs(sin(t0) * cos(t0));
                float gain = src / max(J, 1e-7) * o0 * o1 * o2;
                gain = gain / (1. + gain / SOAPFILM_CAUSTIC_MAX);
                float ci = abs(cos(t0));
                float ext = max(r + min(r, c.y - s.floorY), 1e-4);
                float drainP = clamp((c.y + r - P.y) / ext, 0., 1.);
                float drainQ = clamp((c.y + r - Q.y) / ext, 0., 1.);
                vec3 Rp = soapFilmReflectance(thickness * soapFilmProfile(drainP, s), ci, s.ior);
                vec3 Rq = soapFilmReflectance(thickness * soapFilmProfile(drainQ, s), ci, s.ior);
                E += gain * Rp * (1. - Rq);
            }
        }
        prevG = g; prevT = th;
    }
    return E;
}

// Caustic from every floor-resting bubble whose cell contains x.
vec3 soapFilmClusterCaustic(vec3 x, vec3 L, vec4 b[SOAPFILM_MAX], int n, float thickness, SoapFilmSpec s) {
    vec3 E = vec3(0);
    if (s.onFloor < .5 || L.y <= 0.) return E;
    for (int i = 0; i < SOAPFILM_MAX; i++) {
        if (i >= n) break;
        if (abs(b[i].y - s.floorY) > .25 * b[i].w) continue;
        vec3 dx = x - b[i].xyz;
        if (dot(dx, dx) >= b[i].w * b[i].w) continue;
        E += soapFilmCaustic(x, L, b[i], thickness, s, i, b, n);
    }
    return E;
}


// Wet slate | three communicating films
// ACES fitted curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform int uCamMode;
uniform int uLightMode;
uniform float uTime;
out vec4 fragColor;
float phase;
float sq(float x){return x*x;}
float boxLight(vec3 d, vec3 axis, vec2 size, float blur){
    axis=normalize(axis);
    vec3 x=normalize(cross(vec3(0,1,0),axis));
    float z=dot(d,axis);
    vec2 uv=vec2(dot(d,x),dot(d,cross(axis,x)))/max(z,.01);
    vec2 offset=abs(uv)-size;
    return smoothstep(0.,.1,z)*(1.-smoothstep(-blur,blur,max(offset.x,offset.y)));
}
vec3 lightField(vec3 d){
    if(uLightMode==2)d.xz=rot2(1.04)*d.xz;
    if(uLightMode==3)d.xz=rot2(2.73)*d.xz;
    vec3 key=vec3(-.76,.89,-.18);
    vec3 l=vec3(.022,.031,.05);
    l+=vec3(2.6,2.45,2.3)*exp(2.6*(dot(normalize(key),d)-1.));
    l+=vec3(.63,.81,1.)*1.5*exp(4.*(dot(normalize(vec3(.95,.36,.25)),d)-1.));
    l+=vec3(14.,13.8,13.)*boxLight(d,key,vec2(.54,.115),.035);
    l+=vec3(4.,5.,6.)*boxLight(d,vec3(.9,.26,-.43),vec2(.075,.61),.023);
    l+=vec3(.88,1.,1.2)*exp(-sq((d.y-.17)/.053))*(.3+.7*abs(d.x));
    // Reflected fill from the wet substrate, strongest at the horizon.
    vec3 fill=vec3(.048,.063,.085)+vec3(.31,.39,.46)*exp(-sq((d.y+.2)/.31));
    fill+=vec3(1.3,1.45,1.5)*exp(-sq((d.y+.49)/.064)-sq((d.x+.12)/.45));
    return mix(fill,l,smoothstep(-.08,.08,d.y));
}
// A differential rotation about the axis of a spherical cap preserves
// surface area. Compose several such flows to curl draining strata.
vec3 roll(vec3 p,vec3 axis,float width,float turn){
    axis=normalize(axis);
    float a=turn*exp((dot(p,axis)-1.)/(width*width));
    return p*cos(a)+cross(axis,p)*sin(a)+axis*dot(p,axis)*(1.-cos(a));
}
vec3 study(vec2 uv){
    vec4 b[SOAPFILM_MAX];
    b[0]=vec4(-.32,0.,-.09,.84);
    b[1]=vec4(soapFilmPlateauPlace(b[0],.55,vec3(1,0,.28)),.55);
    b[2]=vec4(soapFilmPlateauThird(b[0],b[1],.365,vec3(0,0,1)),.365);
    SoapFilmSpec s=soapFilmSpec();
    s.borderRadius=.006;s.borderWidth=.012;s.borderNm=.7;s.blackCap=.045;
    s.swirl=.34;s.striation=.14;
    s.plumeCount=24.;s.plumes=.55;
    float angle=uCamMode==1?.34:.52;
    vec3 rd=vec3(0,-sin(angle),-cos(angle));
    vec2 xy=uCamMode==1?uv*.77+vec2(-.21,.286):uv*1.97+vec2(-.1,.155);
    vec3 ro=vec3(xy.x,xy.y*cos(angle),-xy.y*sin(angle))-rd*3.;
    float ht[SOAPFILM_HITS];ivec2 ids[SOAPFILM_HITS];
    s.onFloor=0.;
    int count=soapFilmCrossings(ro,rd,0.,6.,b,3,s,ht,ids);
    s.onFloor=1.;
    vec3 floorP=ro-rd*(ro.y/rd.y);
    float grain=fbm(floorP.xz*vec2(28.,60.));
    vec3 base=vec3(.008,.014,.021)*(.8+.33*grain)*(.6+1.8*smoothstep(-.8,1.5,xy.y-xy.x*.3));
    float edge=10.;
    for(int i=0;i<3;i++){
        edge=min(edge,length(floorP.xz-b[i].xz)-b[i].w);
        vec2 offset=floorP.xz-b[i].xz;
        offset.x-=.24*b[i].w;
        base*=1.-.42*exp(-dot(offset,offset)/sq(b[i].w));
    }
    base*=1.-.72*exp(-abs(edge)*28.);
    float glint=.25+.75*sq(sin(6.*floorP.x+2.8*floorP.z));
    base+=vec3(.28,.32,.36)*exp(-sq((edge-.006)/.004))*(.26+grain*grain)*glint;
    base+=vec3(.032,.051,.066)*exp(-sq((edge+.01)/.009))*glint;
    vec3 sum=vec3(0),through=vec3(1);
    bool mirrored=false;
    for(int k=0;k<SOAPFILM_HITS;k++){
        if(k>=count)break;
        vec3 p=ro+rd*ht[k],dir=rd;
        if(p.y<0.){
            if(!mirrored){sum+=through*base;through*=.048*exp(-6.*abs(p.y));mirrored=true;}
            p.y=-p.y;dir.y=-dir.y;
        }
        SoapFilm f=soapFilmClusterFilm(p,ids[k],b,3,465.,s);
        if(ids[k].y<0){
            float m=float(ids[k].x);
            float t=phase+2.3*m;
            vec3 q=f.normal;
            q.xz=rot2(.42*m)*q.xz;
            q=roll(q,vec3(.24,.42,1),.166,5.4+1.34*sin(t));
            q=roll(q,vec3(-.54,.35,1),.135,-4.7+1.5*cos(t));
            q=roll(q,vec3(-.13,.28,1),.079,-4.3+.95*sin(t+.4));
            q=roll(q,vec3(-.22,.86,1),.15,4.1+1.25*cos(t-.9));
            q=roll(q,vec3(.56,.83,1),.096,-5.+1.5*sin(t));
            float dr=clamp(1.-q.y,0.,1.);
            float old=soapFilmProfile(f.drain,s);
            float fine=vnoise(q*vec3(5.,96.,5.)+m)+.45*vnoise(q*vec3(12.,165.,12.));
            f.nm*=soapFilmProfile(dr,s)/old*(1.+.107*(fine-.725));
        }
        vec3 R,T;
        soapFilmInterface(f,dot(dir,f.normal),s,R,T);
        vec3 r=reflect(dir,f.normal);
        sum+=through*R*lightField(r);
        through*=T;
    }
    if(!mirrored)sum+=base*through;
    return sum;
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 off=vec2(.23,.26)/uResolution.y;
    vec3 c=.5*(study(uv+off)+study(uv-off));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
