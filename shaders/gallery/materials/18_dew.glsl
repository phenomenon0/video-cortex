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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-18-dew
// =============================================================================
// 18 · dew — sessile water drops on a leaf: contact angle, gravity, lens optics
// =============================================================================
// Real structure. A dew drop resting on a leaf is a sessile drop: a body of
// water bounded by a liquid–air interface that meets the solid along a closed
// contact line at the contact angle θ (Young: set by the leaf's surface
// chemistry and micro-roughness — ≈ 60–80° on a wettable leaf, ≈ 90–110° on an
// ordinary waxy cuticle, ≈ 150–165° on a superhydrophobic lotus-like leaf).
// Below the capillary length ℓc = √(γ/ρg) ≈ 2.7 mm surface tension wins and the
// interface is a spherical cap; above it gravity flattens the drop into a
// puddle whose height saturates at h∞ = 2·ℓc·sin(θ/2) while the edge keeps θ.
// The contact line is pinned by chemical/topographic defects (veins, wax
// crystals), so it is slightly irregular, and on an inclined leaf the drop sags:
// the downhill (advancing) angle grows and the uphill (receding) one shrinks.
// Optically each drop is a plano-convex lens resting on the leaf: looking in you
// see the leaf under it magnified and displaced (veins bent/compressed toward
// the rim), a Fresnel reflection of the sky/softbox on top, a dark band at the
// rim where refracted rays strike the contact corner (and, for beads, total
// internal reflection at the lower wall), and on the leaf the drop casts a
// shadow that contains a bright focused caustic.
//
// Section through one drop in its attachment frame (z along the leaf normal n):
//
//                 ← c →                       c   flat-top half width (puddle, 0 = cap)
//              .-''''''-.        ── z = h      ρ   radius of the edge/cap circle
//           .'     ·      '.                   h   height = ρ(1 − cos θ) (Bond-limited)
//          /    centre line \    ── z = zc     zc  = −ρ cos θ (centre height; < 0 for θ < 90°)
//   ──────'·──────────────────'──── z = 0      a   contact radius = c + ρ sin θ
//         θ ↑ contact line          z = −sink  water filling grooves under the base
//
// The body is a disc of radius c swept by a sphere of radius ρ (exact SDF of a
// revolved segment), clipped by the attachment plane: c = 0 gives the exact
// spherical cap of the zero-gravity drop, c > 0 a Bond-flattened puddle whose
// rim still meets the plane at exactly θ.
//
// Coordinates & units. World units (the hero scene uses 1 unit = 40 mm). The
// attachment frame is caller supplied: origin o (a point of the leaf's local
// tangent plane, normally the leaf surface under the drop centre), normal n,
// tangent t (sag direction, normally downhill). Cap-local coordinates
// local = (u along t, v along b = n × t, z along n).
//
// Gravity. capLength = ℓc in world units (water 2.7 mm = .068 at 40 mm/unit).
// The contact radius a is kept (pinned line, which is what the scatter places);
// the height becomes h = h0 / (1 + (h0/h∞)^4)^(1/4) (smooth min of the zero-g
// height h0 and the Bond plateau h∞), ρ = h / (1 − cos θ), c = a − ρ sin θ.
//
// Spec (DewSpec)                                               default  range
//   origin      attachment point (on the leaf), world            (0,0,0)
//   normal      attachment plane normal (normalised, 0 → +y)      (0,1,0)
//   tangent     sag / downhill direction (projected into plane)  (1,0,0)
//   capLength   capillary length ℓc, world units; 0 = no gravity  .068    [0, ∞)
//   hysteresis  contact-line pinning wobble, fraction of radius   .04     [0, .3]
//   sag         advancing/receding shear of the cap along t per   0       [0, 1]
//               unit height (≈ tan of the angle shift at the rims)
//   sink        base extension below the plane, world (fills      0       [0, .01]
//               impressed veins under the drop)
//   seed        drop id; also seeds the contact-line wobble       0
//
// Result. `dewCap(p, radius, angle)` keeps the draft signature and returns the
// draft struct DewCap {d, rim, height} unchanged (draft scenes compile
// verbatim). The spec overload returns DewDrop:
//   d        signed distance (Lipschitz-normalised, see below)
//   rim      draft meaning: 1 at the base, 0 above 40 % of the height
//   height   local z / h, 0..1
//   id       spec.seed
//   local    cap-local coordinates (u, v, z), world units
//   contact  contact-line mask: 1 on the contact line, 0 at > .12·a from it
//   n, t, b  attachment frame
//   theta    contact angle used (clamped to [.05, π − .05])
//   contactR a;  rho ρ;  capH h;  flatness c / a (0 = spherical cap, → 1 puddle)
//
// Scatter (dewScatter*). Drops are placed on a staggered grid (rows shifted by
// a per-row hash, so no columns line up) in the caller's 2D surface
// parameterisation (the scene uses world xz of a height-field leaf). Each cell
// holds at most one drop whose world footprint (radius rh incl. bulge, wobble,
// sag and tilt) lies entirely inside the cell with a gap, so drops of one layer
// can never overlap and a map() only evaluates the drop of the cell containing
// p plus a wall bound for all others. Layers of different cell size give the
// size distribution (few large, many small); a smaller-layer drop is rejected
// deterministically when it clashes with an accepted larger-layer drop
// (dewScatterClash). Sizes inside a layer are drawn as the volume-equivalent sphere radius
// r = mix(rMin, rMax, ξ^skew) (dew condenses volume), converted to the contact radius
// a = dewContactRadius(4/3·π·r³, θ): a lotus bead (θ 150°) of the same water has half the
// contact radius of a waxy-leaf lens cap (θ 110°).
// The caller evaluates its own fields at the candidate and passes them in:
//   downhill (−∇height)  → `roll` moves the drop downhill inside its cell slack
//                          (lotus beads gather in valleys);
//   boundary SDF         → drop kept only if boundary < −(rh + margin), i.e.
//                          the whole footprint plus margin is on the leaf;
//   attract 0..1         → existence probability density·mix(1, attract, veinBias)
//                          (veins / depressions / rim attract water).
// DewScatterSpec                                               default  range
//   cell        cell size, world                                  .2      > 0
//   rMin, rMax  volume-equivalent radius range, world             .02,.07 (footprint shrunk to fit cell)
//   sizeSkew    exponent on ξ (higher → more small drops)         2.5     [.2, 6]
//   density     existence probability                             .6      [0, 1]
//   veinBias    weight of `attract` on existence                  .6      [0, 1]
//   theta       mean contact angle, radians                       1.833   (105°)
//   thetaVar    ± contact angle spread, radians                   .15     [0, .5]
//   roll        fraction of the slack moved downhill              0       [0, 1]
//   capLength   ℓc (for the footprint)                            .068
//   hysteresis  (for the footprint)                               .04
//   sag         (for the footprint)                               0
//   gap         clearance between footprint and cell wall          .004    ≥ 0
//   margin      extra clearance to the boundary beyond rh          .01     ≥ 0
//   seed        layer seed                                        0
// A footprint that does not fit the cell is shrunk (a scaled) to fit.
// Scatter calls, in order: dewScatterCell(x) / dewScatterCellId(id) → DewCell
// {id, centre, wall}; dewScatterSeed(cell) → DewSeed {c, jit, a, theta, rh, rnd,
// id, keep, h, foot0} (hash only; a = 0 when rnd ≥ density); dewScatterMaybe
// (cheap existence pre-test); dewScatterPlace(seed, cell, downhill, tiltSin);
// dewScatterAccept(seed, boundary, attract); dewScatterClash(a, b, gap).
// Bounds for marching (hash only, no caller fields): dewScatterTop(spec, tilt)
// (layer max height), dewScatterSeedTop(seed, ...) and dewScatterSeedBox(seed,
// cell, tilt) (world box containing the footprint for any downhill/tilt).
//
// Optics. dewTrace() refracts the view ray into the drop (n = 1.333, exact
// unpolarised Fresnel), then sphere-traces the interior of the same SDF to the
// first event: the attachment plane (→ foot point on the leaf, which the caller
// refines onto its real surface and shades there), or the wall (→ refraction
// out, or total internal reflection and a second/third leg). It returns the
// foot, the leg direction, the transmitted throughput, bounces and the path
// length. dewCaustic() is the analytic irradiance factor of the sun through
// one drop on the attachment plane: the silhouette shadow (union of the cap's
// cross-sections at 4 heights projected along L); inside it, beyond the contact
// disc .1 (light redirected), under the drop the unfocused transmitted share
// .45·T·Rmax²/a² of the flux, plus a Gaussian focused spot on the line through
// the cap centre parallel to L, radius from the paraxial focal length
// f = nρ/(n − 1) ≈ 4ρ (rs = A·|1 − D/f| + c + .08ρ, A = .85·Rmax, D = path from
// the entry point to the plane), peak .55·T·Rmax²/rs² capped at 12. Beads
// (θ > 90°, zc > 0) put the spot on the far side, in their own shadow.
//
// Numerical bounds. The wobble scales the in-plane radius by 1/(1 + w(φ)),
// |w| ≤ hyst, |w'| ≤ 3.8·hyst; sag shears by ≤ sag per unit height. The
// returned distance is divided by lip = (1 + sag)·√((1/(1−hy))² +
// (3.8·hy/(1−hy)²)²) (1.19 at the default .04), so it never over-estimates.
// Clipping by the plane is a max() of two bounds (exact outside the rim
// corner). The wobble uses sin(3φ), sin(5φ) built from (x, y)/r by Chebyshev
// recursion (no atan, no wrap seam; only for r > 1e-7, where it is continuous
// as r·w → 0). θ is clamped to [.05, π − .05] so
// 1 − cos θ ≥ 1.2e-3 and sin θ ≥ .05; all radii are floored at 1e-5.
// Recommended STEP_SCALE .9 (lip99 .90 in the hero; the scene's leaf relief
// sets its own bound).
// dewTrace: entry re-projected with 10 sphere-trace steps along the view ray;
// 3 legs × 20 interior steps (start .01ρ inside, step floor 2e-3·ρ, wall at
// |d| < 2e-4·ρ); dewShapeNormal uses a tetrahedral difference with eps = 1e-3·ρ.
//
// Public signatures:
//   DewCap  dewCap(vec3 p, float radius, float angle)                 (draft)
//   DewDrop dewCap(vec3 p, float radius, float angle, DewSpec s)
//   DewSpec dewSpec();  DewShape dewShape(radius, angle, s);
//   float   dewShapeDist(DewShape, p[, out q, out r]);  vec3 dewShapeNormal(DewShape, p)
//   float   dewSphereRadius(contactR, angle);  float dewContactRadius(volume, angle)
//   vec4    dewProfile(a, angle, capLength) → (ρ, c, h, zc);  float dewFootprint(...)
//   float   dewFresnel(cosi, eta);  DewOptics dewTrace(DewShape, p, n, rd)
//           (foot, exitPos, dir, throughput, onLeaf, bounces, path, entryF)
//   float   dewCaustic(DewShape, x, L);  dewScatter* (above)
//
// Changes from the draft. The draft was a sphere clipped at y = 0 in world
// space, one global angle, no frame, no gravity, `rim` a height ramp, optics in
// the scene as a fake angular "caustic" pattern on a flat colour. Now: an
// arbitrary attachment frame (drops sit on a curved leaf following its normal),
// Bond-number flattening to puddles with the contact angle preserved,
// contact-line pinning wobble, advancing/receding sag, groove-filling base;
// DewDrop result with frame, cap-local coords, contact-line mask and the shape
// parameters; a scatter with layered size distribution, deterministic
// non-overlap and caller-supplied boundary exclusion/attraction/rolling; a
// physical lens trace and an analytic shadow+caustic. `dewCap(p, radius, angle)`
// keeps its signature and struct; `radius` is still the zero-gravity sphere
// radius (contact radius = radius·sin θ) and the default spec applies gravity
// (ℓc = .068) and a .04 pinning wobble.
//
// Known limitations. The puddle profile is a swept circle, not the exact
// Young–Laplace profile (heights and the edge angle are right, the transition
// is approximate). The wobble rescales the whole cross-section, not only the
// contact line. dewCaustic ignores wobble/sag, uses a 4-disc silhouette and a
// Gaussian spot (no caustic ring/cusp structure, no dispersion). dewTrace
// follows only the dominant leg at a partially reflecting wall (transmission)
// and stops after 3 legs. Drops are confined to their cell, so two drops of
// one layer never merge into one large puddle and rolling is limited to the
// cell slack. The leaf beneath is approximated by its tangent plane for the
// trace; the caller refines the foot onto its real surface. Gravity flattens
// along the attachment normal, not true vertical (on a tilted leaf the sag
// shear stands in for the downhill bulge), and flattening keeps the contact
// radius (pinned line) rather than the volume. The scatter's sizes are
// volume-equivalent only before Bond flattening and shrink-to-fit.
// =============================================================================

const float DEW_N_WATER = 1.333;

struct DewSpec {
    vec3 origin, normal, tangent;
    float capLength, hysteresis, sag, sink, seed;
};
DewSpec dewSpec() { return DewSpec(vec3(0), vec3(0, 1, 0), vec3(1, 0, 0), .068, .04, 0., 0., 0.); }

// Draft result, unchanged.
struct DewCap { float d; float rim; float height; };

struct DewDrop {
    float d, rim, height;
    float id;
    vec3 local;
    float contact;
    vec3 n, t, b;
    float theta, contactR, rho, capH, flatness;
};

// Resolved geometry of one drop.
struct DewShape {
    vec3 o, n, t, b;
    float theta, a, rho, c, h, zc, hyst, sag, sink, lip;
    vec4 ph;   // wobble phases (cos a3, sin a3, cos a5, sin a5) from the seed
};

float dewClampTheta(float angle) { return clamp(angle, .05, PI - .05); }

// Zero-gravity sphere radius of a cap with contact radius a and contact angle θ.
float dewSphereRadius(float contactR, float angle) { return max(contactR, 0.) / sin(dewClampTheta(angle)); }

// Contact radius of a zero-gravity cap of volume V: V = πR³(2 − 3cosθ + cos³θ)/3.
float dewContactRadius(float volume, float angle) {
    float th = dewClampTheta(angle), c = cos(th);
    float f = (2. - 3. * c + c * c * c) / 3.;
    return pow(max(volume, 0.) / (PI * f), 1. / 3.) * sin(th);
}

// Bond-limited profile for contact radius a: (rho, c, h, zc).
vec4 dewProfile(float a, float angle, float capLength) {
    float th = dewClampTheta(angle), ct = cos(th), st = sin(th);
    a = max(a, 1e-5);
    float rho0 = a / st;
    float h0 = rho0 * (1. - ct), h = h0;
    if (capLength > 0.) {
        float q = h0 / (2. * capLength * sin(.5 * th));
        h = h0 / sqrt(sqrt(1. + q * q * q * q));
    }
    float rho = max(h / (1. - ct), 1e-5);
    return vec4(rho, max(a - rho * st, 0.), h, -rho * ct);
}

// Horizontal footprint radius (contact disc or bead bulge, + wobble, sag, tilt lean).
float dewFootprint(float a, float angle, float capLength, float hyst, float sag, float tiltSin) {
    vec4 pr = dewProfile(a, angle, capLength);
    float r = dewClampTheta(angle) > .5 * PI ? pr.y + pr.x : max(a, 1e-5);
    float hy = clamp(hyst, 0., .3);
    return r * (1. + hy) + pr.z * (clamp(sag, 0., 1.) + clamp(tiltSin, 0., 1.));
}

DewShape dewShape(float radius, float angle, DewSpec s) {
    float th = dewClampTheta(angle);
    vec4 pr = dewProfile(max(radius, 1e-5) * sin(th), th, s.capLength);
    vec3 n = dot(s.normal, s.normal) > 1e-12 ? normalize(s.normal) : vec3(0, 1, 0);
    vec3 t = s.tangent - n * dot(s.tangent, n);
    if (dot(t, t) < 1e-10) t = abs(n.y) < .9 ? cross(n, vec3(0, 1, 0)) : cross(n, vec3(1, 0, 0));
    t = normalize(t);
    vec3 b = cross(n, t);
    float hy = clamp(s.hysteresis, 0., .3), sg = clamp(s.sag, 0., 1.);
    float im = 1. / (1. - hy);
    float lip = (1. + sg) * sqrt(im * im + pow(3.8 * hy * im * im, 2.));
    float a3 = TAU * hash11(s.seed * 1.37 + .11), a5 = TAU * hash11(s.seed * 2.71 + .53);
    return DewShape(s.origin, n, t, b, th, max(radius, 1e-5) * sin(th), pr.x, pr.y, pr.z, pr.w,
                    hy, sg, clamp(s.sink, 0., .05), lip, vec4(cos(a3), sin(a3), cos(a5), sin(a5)));
}

// Signed distance of the drop body; q = cap-local coords, r = wobble-scaled radius.
float dewShapeDist(DewShape s, vec3 p, out vec3 q, out float r) {
    vec3 d = p - s.o;
    q = vec3(dot(d, s.t), dot(d, s.b), dot(d, s.n));
    vec2 xy = q.xy - vec2(s.sag * max(q.z, 0.), 0.);
    r = length(xy);
    if (s.hyst > 0. && r > 1e-7) {
        // w = .6 sin(3φ + a3) + .4 sin(5φ + a5) via Chebyshev multiples of (cos φ, sin φ): no atan.
        vec2 e1 = xy / r;
        vec2 e2 = vec2(e1.x * e1.x - e1.y * e1.y, 2. * e1.x * e1.y);
        vec2 e3 = vec2(e2.x * e1.x - e2.y * e1.y, e2.y * e1.x + e2.x * e1.y);
        vec2 e5 = vec2(e3.x * e2.x - e3.y * e2.y, e3.y * e2.x + e3.x * e2.y);
        float w = .6 * (e3.y * s.ph.x + e3.x * s.ph.y) + .4 * (e5.y * s.ph.z + e5.x * s.ph.w);
        r /= 1. + s.hyst * w;
    }
    float e = length(vec2(max(r - s.c, 0.), q.z - s.zc)) - s.rho;
    return max(e, -q.z - s.sink) / s.lip;
}
float dewShapeDist(DewShape s, vec3 p) { vec3 q; float r; return dewShapeDist(s, p, q, r); }

vec3 dewShapeNormal(DewShape s, vec3 p) {
    vec2 e = vec2(1, -1) * max(1e-3 * s.rho, 1e-6);
    vec3 g = e.xyy * dewShapeDist(s, p + e.xyy) + e.yyx * dewShapeDist(s, p + e.yyx)
           + e.yxy * dewShapeDist(s, p + e.yxy) + e.xxx * dewShapeDist(s, p + e.xxx);
    return dot(g, g) > 1e-30 ? normalize(g) : s.n;
}

DewDrop dewCap(vec3 p, float radius, float angle, DewSpec s) {
    DewShape sh = dewShape(radius, angle, s);
    vec3 q; float r;
    float d = dewShapeDist(sh, p, q, r);
    float hh = max(sh.h, 1e-6);
    float contact = fallstep(0., max(.12 * sh.a, 1e-6), length(vec2(r - sh.a, q.z)));
    return DewDrop(d, fallstep(0., .4 * hh, q.z), sat(q.z / hh), s.seed, q, contact,
                   sh.n, sh.t, sh.b, sh.theta, sh.a, sh.rho, sh.h, sh.c / max(sh.a, 1e-5));
}

// Draft entry point: sphere radius `radius`, contact angle `angle`, plane y = 0.
DewCap dewCap(vec3 p, float radius, float angle) {
    DewDrop r = dewCap(p, radius, angle, dewSpec());
    return DewCap(r.d, r.rim, r.height);
}

// ------------------------------------------------------------------ optics
// Exact unpolarised Fresnel reflectance; eta = n_transmitted / n_incident.
float dewFresnel(float cosi, float eta) {
    float c = clamp(cosi, 0., 1.);
    float s2 = (1. - c * c) / (eta * eta);
    if (s2 >= 1.) return 1.;
    float ct = sqrt(1. - s2);
    float rs = (c - eta * ct) / (c + eta * ct);
    float rp = (eta * c - ct) / (eta * c + ct);
    return .5 * (rs * rs + rp * rp);
}

struct DewOptics {
    vec3 foot;        // end of the last leg: on the attachment plane when onLeaf > 0
    vec3 exitPos;     // where the last leg leaves the water (onLeaf != 1), else = foot
    vec3 dir;         // direction of the last leg (refracted out of the drop when onLeaf != 1)
    float throughput; // product of Fresnel transmissions / internal reflections
    float onLeaf;     // 1 foot under the drop, 2 leaf plane reached through the wall, 0 environment
    float bounces;    // internal reflections taken
    float path;       // path length inside the water
    float entryF;     // Fresnel reflectance at the entry point
};

// p, n: hit point and outward normal on the drop; rd: view ray. The entry point is first
// re-projected onto the drop along rd (a march hit is only accurate to HIT_EPS·t, which is a
// sizeable fraction of a .2 mm drop) and the normal is re-taken from the drop alone (the scene
// normal near the contact line mixes in the leaf).
DewOptics dewTrace(DewShape s, vec3 p, vec3 n, vec3 rd) {
    vec3 e = p - rd * (.05 * s.rho + 4e-4);
    for (int i = 0; i < 10; i++) e += rd * dewShapeDist(s, e);
    vec3 ne = dewShapeNormal(s, e);
    if (dot(ne, rd) < 0. && abs(dewShapeDist(s, e)) < 1e-3 * s.rho + 1e-5) { p = e; n = ne; }
    float F = dewFresnel(dot(n, -rd), DEW_N_WATER);
    vec3 dir = refract(rd, n, 1. / DEW_N_WATER);
    if (dot(dir, dir) < .5) dir = rd;
    DewOptics o = DewOptics(p, p, dir, 1. - F, 0., 0., 0., F);
    vec3 pos = p - n * (.01 * s.rho);
    float eps = 2e-4 * s.rho + 1e-7;
    for (int k = 0; k < 3; k++) {
        float dz = dot(dir, s.n), zl = dot(pos - s.o, s.n);
        float tPlane = dz < -1e-5 ? max(zl, 0.) / -dz : 1e9;
        float tt = 0.;
        bool wall = false;
        for (int i = 0; i < 20; i++) {
            if (tt >= tPlane) break;
            float d = dewShapeDist(s, pos + dir * tt);
            if (d > -eps) { wall = true; break; }
            tt += max(-d, 2e-3 * s.rho);
        }
        if (!wall || tt >= tPlane) {
            o.foot = pos + dir * tPlane; o.exitPos = o.foot; o.path += tPlane; o.onLeaf = 1.; o.dir = dir;
            return o;
        }
        pos += dir * tt; o.path += tt;
        vec3 wn = dewShapeNormal(s, pos);
        float ci = max(dot(dir, wn), 0.);
        float Fi = dewFresnel(ci, 1. / DEW_N_WATER);
        vec3 out_ = refract(dir, -wn, DEW_N_WATER);
        if (dot(out_, out_) > .5 && (Fi < .5 || k == 2)) {
            o.throughput *= 1. - Fi; o.dir = out_; o.foot = pos; o.exitPos = pos;
            float oz = dot(out_, s.n), pz = dot(pos - s.o, s.n);
            if (oz < -1e-3) { o.foot = pos + out_ * (max(pz, 0.) / -oz); o.onLeaf = 2.; }
            return o;
        }
        o.throughput *= Fi; o.bounces += 1.;
        dir = reflect(dir, wn);
        pos -= wn * eps * 4.;
    }
    o.dir = dir; o.foot = pos; o.exitPos = pos;
    return o;
}

// Sun irradiance factor at world point x (on the leaf near the attachment plane) caused by
// this drop: 1 outside its shadow; in the shadow beyond the contact line .3 (water transmits most
// light; the redirected share leaves the core grey, not black); under the drop the transmitted
// flux not focused into the spot spread over the contact disc (.45·T·Rmax²/a²); the focused
// caustic spot (peak ≤ 12); and the rim caustic crescent: rays entering the far flank are bent
// steeply down and pile up just outside the contact line on the side away from the light
// (width .18a, peak 2.2·T, ∝ cos² of the angle to the shadow axis).
float dewCaustic(DewShape s, vec3 x, vec3 L) {
    vec3 d = x - s.o;
    vec2 X = vec2(dot(d, s.t), dot(d, s.b));
    vec3 Ll = vec3(dot(L, s.t), dot(L, s.b), dot(L, s.n));
    if (Ll.z <= .02) return 1.;
    vec2 k = Ll.xy / Ll.z;
    float zb = clamp(s.zc, 0., s.h);
    float soft = .06 * s.a + 1e-5;
    float mask = 0.;
    for (int i = 0; i < 4; i++) {
        float z = i == 0 ? 0. : (i == 1 ? zb : mix(zb, s.h, i == 2 ? .5 : .85));
        float dz = z - s.zc;
        float R = s.c + sqrt(max(s.rho * s.rho - dz * dz, 0.));
        mask = max(mask, fallstep(-soft, soft, length(X + k * z) - R));
    }
    float Rm = s.theta > .5 * PI ? s.c + s.rho : s.a;
    float A = .85 * Rm;
    float D = clamp(s.zc + s.rho * Ll.z, 0., s.h) / Ll.z;
    float f = DEW_N_WATER / (DEW_N_WATER - 1.) * s.rho;
    float rs = A * abs(1. - D / f) + s.c + .05 * s.rho + 1e-5;
    vec2 S = -k * s.zc;
    float conc = min(.55 * .85 * Rm * Rm / (rs * rs), 12.);
    float spot = conc * exp(-dot(X - S, X - S) / (rs * rs));
    float inFoot = fallstep(-soft, soft, length(X) - s.a);
    float baseIn = min(.45 * .85 * Rm * Rm / max(s.a * s.a, 1e-10), 2.);
    float rX = length(X);
    vec2 kh = length(k) > 1e-4 ? -k / length(k) : vec2(0);
    float side = rX > 1e-6 ? max(dot(X / rX, kh), 0.) : 0.;
    float w = (rX - 1.08 * s.a) / (.18 * s.a + 1e-6);
    float crescent = 2.2 * .85 * side * side * exp(-w * w) * min(length(k) * 2., 1.);
    return mix(1., mix(.3, baseIn, inFoot) + spot + crescent, mask);
}

// ------------------------------------------------------------------ scatter
struct DewScatterSpec {
    float cell, rMin, rMax, sizeSkew, density, veinBias, theta, thetaVar, roll;
    float capLength, hysteresis, sag, gap, margin, seed;
};
DewScatterSpec dewScatterSpec() {
    return DewScatterSpec(.2, .02, .07, 2.5, .6, .6, 1.833, .15, 0., .068, .04, 0., .004, .01, 0.);
}

struct DewCell { vec2 id; vec2 centre; float wall; };

// Staggered grid: rows of height `cell`, each row shifted by a hashed fraction of a cell.
DewCell dewScatterCellId(vec2 id, DewScatterSpec s) {
    float g = max(s.cell, 1e-4);
    float off = hash11(id.y * 7.13 + s.seed * 31.7 + .5) * g;
    return DewCell(id, vec2((id.x + .5) * g + off, (id.y + .5) * g), 0.);
}
DewCell dewScatterCell(vec2 x, DewScatterSpec s) {
    float g = max(s.cell, 1e-4);
    float row = floor(x.y / g);
    float off = hash11(row * 7.13 + s.seed * 31.7 + .5) * g;
    float col = floor((x.x - off) / g);
    vec2 f = x - vec2(col * g + off, row * g);
    float wall = min(min(f.x, g - f.x), min(f.y, g - f.y));
    return DewCell(vec2(col, row), vec2((col + .5) * g + off, (row + .5) * g), wall);
}

// h = Bond-limited height and foot0 = untilted footprint radius of the drawn size (cached so the
// per-step bounds below cost no transcendentals).
struct DewSeed { vec2 c; vec2 jit; float a, theta, rh, rnd, id, keep, h, foot0; };

// Candidate of one cell: size, angle, jitter, existence draw (keep = 0 until accepted). A cell
// that cannot hold a drop (rnd >= density) returns a = 0 without evaluating its size.
DewSeed dewScatterSeed(DewCell cell, DewScatterSpec s) {
    vec2 k = cell.id + s.seed * vec2(17.13, 5.71);
    vec3 h = hash32(k + 11.3);
    vec2 j = hash22(k * 1.7 + 3.1) * 2. - 1.;
    if (h.z >= clamp(s.density, 0., 1.)) return DewSeed(cell.centre, j, 0., s.theta, 0., h.z, 0., 0., 0., 0.);
    float th = dewClampTheta(s.theta + s.thetaVar * (2. * h.y - 1.));
    float r = max(mix(s.rMin, s.rMax, pow(h.x, max(s.sizeSkew, .05))), 0.);
    float a = max(dewContactRadius(4.18879 * r * r * r, th), 0.);
    vec4 pr = dewProfile(a, th, s.capLength);
    float foot0 = (th > .5 * PI ? pr.y + pr.x : max(a, 1e-5)) * (1. + clamp(s.hysteresis, 0., .3))
                + pr.z * clamp(s.sag, 0., 1.);
    return DewSeed(cell.centre, j, a, th, 0., h.z, hash12(k + 41.9), 0., pr.z, foot0);
}

// Footprint, fit into the cell, position (jitter + downhill roll inside the slack).
void dewScatterPlace(inout DewSeed k, DewCell cell, vec2 downhill, float tiltSin, DewScatterSpec s) {
    float maxR = max(.5 * s.cell - s.gap, 0.);
    k.rh = k.foot0 + k.h * clamp(tiltSin, 0., 1.);
    if (k.rh > maxR) {
        float f = maxR / max(k.rh, 1e-6);
        k.a *= f;
        k.rh = min(dewFootprint(k.a, k.theta, s.capLength, s.hysteresis, s.sag, tiltSin), maxR);
    }
    float slack = max(maxR - k.rh, 0.);
    float gl = length(downhill);
    vec2 rollDir = gl > 1e-6 ? downhill / gl * smoothstep(0., .05, gl) : vec2(0);
    vec2 j = clamp(mix(k.jit, rollDir, clamp(s.roll, 0., 1.)), -1., 1.);
    k.c = cell.centre + slack * j;
}

// World box (lo.xy, hi.xy) containing a candidate's footprint for any tilt <= tiltSin and any
// downhill direction, from the hashes alone (lets a caller skip a cell before evaluating its fields).
vec4 dewScatterSeedBox(DewSeed k, DewCell cell, float tiltSin, DewScatterSpec s) {
    float maxR = max(.5 * s.cell - s.gap, 0.);
    float rhi = min(k.foot0 + k.h * clamp(tiltSin, 0., 1.), maxR);
    float ro = clamp(s.roll, 0., 1.);
    vec2 jlo = clamp(k.jit * (1. - ro) - ro, -1., 1.), jhi = clamp(k.jit * (1. - ro) + ro, -1., 1.);
    return vec4(cell.centre + maxR * jlo - rhi * (1. + jlo), cell.centre + maxR * jhi + rhi * (1. - jhi));
}

// boundary: caller's SDF at k.c (negative inside); attract 0..1 at k.c.
void dewScatterAccept(inout DewSeed k, float boundary, float attract, DewScatterSpec s) {
    float p = clamp(s.density, 0., 1.) * mix(1., sat(attract), clamp(s.veinBias, 0., 1.));
    k.keep = (k.rnd < p && k.a > 1e-5 && boundary < -(k.rh + max(s.margin, 0.))) ? 1. : 0.;
}

// Cheap pre-test before the caller evaluates its fields: false = the cell is certainly empty
// (acceptance probability is at most `density`).
bool dewScatterMaybe(DewSeed k, DewScatterSpec s) { return k.rnd < clamp(s.density, 0., 1.) && k.a > 1e-5; }

// True when both drops exist and their footprints (plus gap) overlap.
bool dewScatterClash(DewSeed a, DewSeed b, float gap) {
    return a.keep > 0. && b.keep > 0. && length(a.c - b.c) < a.rh + b.rh + gap;
}

// Upper bound of a layer's drop top above the attachment height (for far-field bounds).
float dewScatterTop(DewScatterSpec s, float tiltSin) {
    float thMax = dewClampTheta(s.theta + abs(s.thetaVar));
    float r = max(max(s.rMin, s.rMax), 1e-5);
    float a = dewContactRadius(4.18879 * r * r * r, thMax);
    vec4 pr = dewProfile(a, thMax, s.capLength);
    return pr.z + .5 * s.cell * clamp(tiltSin, 0., 1.);
}
// Same bound for one candidate (before placement / acceptance): its own height + the tilt lean.
float dewScatterSeedTop(DewSeed k, DewScatterSpec s, float tiltSin) {
    return k.h + .5 * s.cell * clamp(tiltSin, 0., 1.);
}

// Lotus | local tangent patch, millimetres. Sub-capillary spherical limit.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
const vec3 sites[32]=vec3[](
 vec3(.39,.20,1.03),vec3(-1.89,-1.13,.535),vec3(2.74,-2.12,.355),
 vec3(-2.44,1.56,.43),vec3(-1.59,1.87,.19),vec3(2.69,1.39,.32),
 vec3(-.98,-2.54,.12),vec3(-3.28,-.37,.077),vec3(1.69,-1.84,.14),
 vec3(-1.11,.49,.13),vec3(-1.34,.34,.065),vec3(-2.91,-1.72,.105),
 vec3(-2.63,-1.8,.048),vec3(2.09,.32,.175),vec3(2.54,.18,.07),
 vec3(2.92,2.12,.082),vec3(3.47,-.82,.084),vec3(.18,2.52,.18),
 vec3(.56,2.63,.085),vec3(-.61,2.27,.063),vec3(-1.62,2.59,.147),
 vec3(3.12,2.35,.102),vec3(-3.19,-2.29,.115),vec3(-3.11,1.27,.06),
 vec3(.47,-2.4,.099),vec3(1.14,-2.53,.21),vec3(-2.05,-2.57,.136),
 vec3(-2.32,-2.51,.062),vec3(3.42,-2.34,.081),vec3(1.87,1.29,.061),
 vec3(-2.82,.16,.093),vec3(-.94,1.31,.044));
vec3 sun;
float px;
float sqD(float a){return a*a;}
float beadLevel(int i){return .895+.045*sin(float(i)*13.73);}
vec3 sky(vec3 d){
 float trees=fbm(d*4.+4.);
 float gap=smoothstep(.39,.59,trees+.37*d.y-.265);
 vec3 c=mix(vec3(.015,.038,.019),vec3(.85,1.3,1.73),gap);
 float s=length(d-sun);
 c+=vec3(1.,.87,.62)*(235.*exp(-550.*s*s)+22.*exp(-56.*s*s)+7.*exp(-9.*s*s));
 return mix(vec3(.007,.039,.018),c,smoothstep(-.065,.15,d.y));
}
vec3 veins(vec2 p){
 vec2 q=p+vec2(6.6,.67);
 q+=.145*(vec2(fbm(p*1.4),fbm(p*1.6+7.))-.5);
 float r=length(q);
 float a=atan(q.y,q.x+1.e-7)*(18./TAU);
 float d=(fract(a+.5)-.5)*r/3.;
 float fade=1.-smoothstep(.28,.5,abs(fract(a+.5)-.5));
 float branch=r-abs(d)*(.73+.22*sin(3.3*r))+.18*sin(r*2.+floor(a+.5))+.13*d;
 float b=(fract(branch*.76)-.5)/.76;
 float w=.056+.087*exp(-.13*r);
 return vec3(exp(-sqD(d/w)),fade*exp(-sqD(b/(.017+.018*exp(-abs(d))))),d/w);
}
vec3 leaf(vec2 p,float blur){
 vec3 v=veins(p);
 vec3 cell=voronoi2(p*5.6+.52*vec2(vnoise(p*6.),vnoise(p*5.+13.)),.94);
 float fine=exp(-sqD(cell.x/.051));
 float pigment=fbm(p*1.23+7.);
 // Scattering from rounded wax-coated papillae, filtered with distance.
 vec3 wax=voronoi2(p*57.,.96);
 float grain=mix(.5,exp(-4.1*wax.y*wax.y)*(.66+.68*wax.z),fallstep(.004,.019,px+blur*.43));
 float tissue=.65*cell.z+.35*grain;
 float vein=max(v.x,.55*v.y);
 float focus=1.-smoothstep(.002,.055,blur);
 float light=.15+1.1*smoothstep(.27,.69,fbm(.51*p+1.2)+.11*sin(p.y*1.7+.37*p.x));
 light*=.4+.6*exp(-dot(p,p)*.094);
 vec3 body=mix(vec3(.004,.047,.039),vec3(.061,.202,.036),smoothstep(.26,.83,pigment));
 body=mix(body,vec3(.194,.355,.065),.57*vein+.071*fine*focus);
 body*=1.+focus*(.31*(tissue-.5)+.46*(grain-.5))+.95*v.z*v.x;
 float shadow=1., glow=0.,ao=1., sub=0.;
 for(int i=0;i<32;i++){
    vec3 b=sites[i];
    vec2 x=(p-b.xy)/b.z;
    if(dot(x,x)>49.)continue;
    float z=beadLevel(i);
    vec2 k=x+sun.xz*z/sun.y;
    float t=max(0.,dot(k,k)-sqD(dot(k,sun.xz)));
    float soft=.24+min(.6,blur/b.z);
    shadow*=.19+.81*smoothstep(1.-soft,1.+soft,t);
    glow+=12.2*exp(-t*21.)+1.28*exp(-t*3.);
    ao*=1.-.91*exp(-1.25*dot(x,x));
    float foot=sqrt(1.-z*z);
    sub+=fallstep(foot-.075,foot+.035,length(x))*( .43+.41*dot(x,sun.xz));
 }
 vec3 fill=vec3(.34,.64,.94)*.28;
 vec3 direct=vec3(1.29,1.1,.71)*(shadow+glow)*light;
 return body*sub+(body*(direct+fill)+vec3(.003,.009,.014)*(.4+grain*focus*(.54+light)))*ao;
}
vec3 paint(vec2 uv){
 float t=TAU*fract(uTime/3.);
 float a=.155*sin(t),e=.93+.138*cos(t);
 vec3 view=vec3(sin(a)*cos(e),sin(e),cos(a)*cos(e));
 vec3 side=vec3(cos(a),0.,-sin(a));
 vec3 target=uCamMode==1?vec3(.39,.84,.20):vec3(.06,.66,.0);
 vec3 o=target+uv.x*side+uv.y*cross(view,side);
 vec3 floorP=o-view*o.y/view.y;
 float nearT=-o.y/view.y;
 int id=-1;
 for(int i=0;i<32;i++){
    vec3 b=sites[i];
    vec3 m=vec3(b.x,b.z*beadLevel(i),b.y)-o;
    float s=dot(m,view);
    vec3 diff=m-s*view;
    float h=b.z*b.z-dot(diff,diff);
    if(h<0.) continue;
    float hit=s+sqrt(h);
    if(hit>nearT){nearT=hit;id=i;}
 }
 if(id<0)return leaf(floorP.xz,.009*abs(nearT));
 vec3 b=sites[id];
 DewSpec ds=dewSpec();
 ds.origin=vec3(b.x,0.,b.y); ds.capLength=0.;ds.hysteresis=0.;
 DewShape cap=dewShape(b.z,acos(-beadLevel(id)),ds);
 vec3 center=ds.origin+vec3(0,cap.zc,0);
 vec3 P=o+nearT*view;
 vec3 N=normalize(P-center);
 vec3 D=refract(-view,N,1./DEW_N_WATER);
 vec3 Q=P-2.*dot(P-center,D)*D;
 vec3 W=normalize(Q-center);
 vec3 R=refract(D,-W,DEW_N_WATER);
 bool base=Q.y<=0.;
 if(base){Q=P-D*P.y/min(D.y,-.00001);Q.y=0.;R=D;}
 float F=dewFresnel(dot(view,N),DEW_N_WATER);
 vec3 trans=.62*sky(R);
 if(R.y<0.){
    float path=-Q.y/min(-.001,R.y);
    vec3 sampleLeaf=leaf(Q.xz+path*R.xz,.005+.021*path);
    trans=mix(trans,sampleLeaf*1.76, smoothstep(0.,.28,-R.y));
 }
 vec3 ref=sky(reflect(-view,N));
 // Single internal sky return, strongest through the far shoulder.
 vec3 back=reflect(D,W);
 vec3 farN=normalize(W-2.*dot(W,back)*back);
 vec3 bounce=refract(back,-farN,DEW_N_WATER);
 if(!base)trans=mix(trans,sky(bounce)*.72,F);
 return mix(trans,ref,F);
}
// Filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
void main(){
 sun=normalize(uLightMode==2?vec3(-1.,.29,.1):uLightMode==3?vec3(.19,.55,-1.):vec3(-.79,1.21,-.49));
 px=(uCamMode==1?2.69:6.)/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 vec3 x=.5*(paint(uv+px*vec2(.23,.19))+paint(uv-px*vec2(.23,.19)));
 x=pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.4545));
 if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
 fragColor=vec4(x,1.);
}
