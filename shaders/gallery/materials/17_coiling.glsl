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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-17-coiling
// =============================================================================
// 17 · ropeCoil — a viscous rope laid by liquid rope coiling, stacked and set
// =============================================================================
// Subject. A thick syrup (golden syrup / soft caramel; also valid for honey, silicone sealant, soft-
// serve) falling from a nozzle thins into a thread that buckles at the plate and lays itself down
// as a coil. Here the flow has stopped and the material has set (glassy, translucent amber, glossy):
//   start   the first contact left a flattened blob on the plate; the rope leaves it and, one turn
//           later, climbs over it;
//   stack   ONE continuous rope spirals upward, each turn resting on the turn below (a single-wall
//           stack); the weight above flattens every contact into a patch whose width grows with
//           the load, the section bulges sideways (area is conserved) and the soft paste fuses
//           into a small concave fillet at each contact; the bottom turn has a flat footprint and a
//           meniscus on the plate; the top turn is nearly round;
//   finish  the last part of the top turn lifts off and bends (the heel) into the falling strand
//           on the coil axis (finish 0), or ends in a short drooping, tapering cut tip (finish 1).
//
// Meridional section through the stack (u = radial, outward →; v = up):
//
//        ╭───╮        top turn: patch below only → broad dome (narrow top flat)
//       (     )
//      ╭╯▔▔▔▔▔╰╮  ←── contact patch, half-width c(load); fillet neck (smin, radius ~fillet·gauge)
//     (    ●    )     loaded turn: rounded trapezoid, flats ab (bottom) / at (top), corner radius rr
//      ╰╮▁▁▁▁▁╭╯      the turn above sits at its own radius (stagger / wander): patches overlap
//    ╭──┴─────┴──╮
//   (      ●      )   bottom turn: most load → widest patch, flattest, bulges most
//  ◢▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁◣  plate (y = 0): flat footprint + meniscus (smin with the plane)
//
// Model. Centre line parameter t in turns: t = 0 where the rope leaves the start blob, the blob
// occupies t ∈ [-w, 0] (w = startLength·gauge / (2π·radius)), the resting coil ends at t = T =
// `turns`, the tail (cubic heel + vertical strand, or cut tip) continues from there. Plan angle =
// 2π t (from +x towards +z). Every quantity is a smooth function of t: radius R(t) (lean, alternating
// stagger ∝ patch width, axis wander, wobble, start shift, buckle), gauge g(t) (taper, pulse),
// load W(t) = number of resting turns at and above t at that angle (incl. itself; the lifting end
// fades out over liftLength), patch half-width c(t) = squash·c̄·mix(1, φ(W)/φ(W̄), softness)·g(t),
// φ(W) = 1 − e^(−.35 W), c̄ from `pitch` (uniform-stack patch whose stadium height equals pitch).
// Section at t: bottom flat ab = c(t) (interface below), top flat at = c(t+1) (interface above);
// half-height h from area conservation π g² = area(rounded trapezoid); the narrower flat is kept
// ≥ .45 × the wider and the corner radius ≥ .8 h (free tops stay domes). Heights are stacked
// exactly: ybot(t) = ytop(t − 1) (= Σ 2h of the turns below at that angle), ytop = ybot + 2h,
// plus the lift-off rise near T. So consecutive turns share their contact plane: they touch on a
// flat patch and CANNOT interpenetrate or leave a gap (each section lies inside [ybot, ytop]).
// Distance: in the meridian plane of p, every turn crossing it (t = angle + k, k = 0,1,…, bottom to
// top, heights accumulated on the way — the candidate set is identical on both sides of the atan
// seam, so there is no seam) contributes the exact 2D distance to its section; turns are joined
// with smin (fillet radius growing with the load), the plate meniscus with smin(d, y) restricted to
// d < meniscus; the turn near T is clipped by the end plane and the tail starts there.
//
// Units: world units throughout (radius, gauge, pitch, strandHeight); amounts marked "gauges" are
// multiples of `gauge`; t, turns, liftLength in turns. The plate is the plane y = 0 of p.
//
// API
//   RopeCoil ropeCoil(vec3 p, float radius, float pitch, float gauge [, RopeCoilSpec s]);
//   RopeCoilSpec ropeCoilSpec();                      // defaults below
//   vec3 ropeCoilTransmit(float len, float gauge);    // Beer-Lambert of the set syrup (optics helper)
//   radius  centre-line radius of the coil, world, > 3·gauge (clamped)
//   pitch   mean rise per turn of a uniform stack, world: sets the squash. 2·gauge = round
//           sections (point contacts); clamped to [1.1, 2]·gauge (≈ 45 % flattening at most)
//   gauge   round-equivalent rope radius (sqrt(area/π)), world, > 0
//
// Spec (RopeCoilSpec) — amounts accept exactly 0.                         default   range
//   turns         resting turns T                                         3.13      [.5, 10]
//   squash        fraction of the pitch-implied flattening applied        1         [0, 1]
//   softness      load dependence of the contact width (0 = uniform)      .8        [0, 1]
//   lean          radius change per turn, fraction of radius (− = beehive) −.02     [−.06, .03]
//   stagger       alternating radial offset, fraction of the patch width  .2        [0, .4]
//   wander        slow drift of the coil axis, gauges                     .5        [0, 1]
//   wobble        radius wobble between turns, gauges                     .15       [0, .4]
//   pulse         gauge pulsing (extrusion rate), fraction of gauge       .05       [0, .15]
//   buckle        sideways meander folded into the top turn, gauges       0         [0, 1.2]
//   taper         gauge loss from start to finish, fraction               .08       [0, .4]
//   startLength   length of the start blob, gauges (< 4 → 4)              6         [4, 12]
//   startSpread   extra half-width of the blob, gauges                    1.3       [0, 2.5]
//   startShift    radial offset of the start (+ outward), gauges          .7        [−1, 1]
//   lift          rise of the end above the turn below, gauges            .8        [0, 2]
//   liftLength    part of the top turn that lifts off, turns              .3        [.05, .6]
//   finish        0 = heel + falling strand, 1 = drooping cut tip         0         [0, 1]
//   strandHeight  falling strand length above the heel, world             1.6       [0, 4]
//   strandGauge   strand radius / gauge (thinned by the fall)             .55       [.2, 1]
//   fillet        rope–rope fillet radius, gauges (×.55…1.3 with load)    .22       [0, .6]
//   meniscus      plate meniscus radius, gauges                           .3        [0, .8]
//   seed          phase of wander / wobble / pulse                        0         any
// Support rule: the radial offset between consecutive turns (stagger + wander + wobble + lean)
// should stay below the patch half-width; beyond it the upper turn rests on the lower one's
// shoulder (still no interpenetration; the fillet bridges small mismatches).
//
// Result (RopeCoil) — draft fields first, same meaning:
//   d        signed distance, world (lower bound; see numerics)
//   turn     centre-line parameter t of the nearest piece: [−w, 0] blob, [0, T] coil, T + u tail
//   contact  max(plate, rope): contact mask (draft: plate band)
//   stripe   0..1 flow lines along the rope (7 around the section, slow drift along s)
//   s        arc length from the blob tip, world (approximate: nominal radius)
//   angle    section angle atan(v, u): 0 outward, π/2 up, ±π inward
//   plate    0..1 plate footprint / meniscus mask;  rope 0..1 rope–rope contact (fillet) mask
//   load     W, resting turns carried at this point (0 on the tail)
//   squash   h / g (1 = round)
//   part     0 coil, 1 start blob, 2 tail
//   overlap  diagnostic: depth by which two raw turn sections overlap (0 by construction)
//   T, N     unit tangent (direction of laying) and outward section normal direction
//   uv       (u, v) meridional section coordinates of p, world (tail: (distance to axis, 0))
//
// Numerics. The meridional 2D distance is exact for a surface of revolution; with the centre line
// drifting at radial slope m it over-estimates by ≤ sqrt(1 + m²): m is bounded from the spec and the
// coil distance is scaled by 1/sqrt(1 + m²) (≈ .97 at the defaults). Vertical slopes are bounded by
// design: pitch per circumference ≤ .05, the lift ≤ 2·lift/(liftLength·2πR), the climb over the
// start blob ≤ ~.5 (height rises with a smoothstep over the whole startLength). Per-t parameter
// variation (pulse, load steps over liftLength) adds < 5 %. Measured |∇d| ≤ 1.15 at the hero spec
// and the high variants; recommended STEP_SCALE .8. Far field: a cylinder/height bound returned
// beyond .6·radius and blended into the exact field below it (both are lower bounds, so is the
// blend; no steps in soft-shadow penumbrae); above the stack (yTop + .3·radius) only the tail is
// evaluated, again blended. Loops: ≤ 12 meridian candidates (turns ≤ ~10), the end frame ≤ 12
// section solves, the heel 7 samples + 4 Newton steps on the cubic (the curve is short and
// monotone; Newton steps are clamped by a positive Hessian floor). Divisors are guarded
// (trapezoid degenerate he = 0, k2 = 0; smin k = 0 → min; lf ≥ .05; phiRef > 0).
//
// Changes from the draft. Draft: a uniform tube on a tapered helix whose turns were sunk into each
// other by a global .84 vertical metric, hemispherical caps at both ends, no plate contact; field
// = .69 × closest-point distance. Now: stacking computed from the sections (shared contact planes,
// no overlap, no gap), load-dependent flattening with area conservation, fillet necks, plate
// footprint + meniscus, flattened start blob that the next turn climbs over, lift-off into a heel
// and falling strand (or cut tip), irregularity controls, frame/mask outputs, optics helper. The
// closest-point Newton survives for the heel cubic; the coil itself uses exact meridional sections.
// API: ropeCoil(p, radius, pitch, gauge) unchanged (pitch now = mean rise per turn, the draft's
// .078 with gauge .073 gives a strongly squashed coil), new spec overload; ropeCoilCenter /
// ropeCoilDistance (draft internals, unused elsewhere) are removed.
//
// Known limitations. Contact mechanics are kinematic (patch width from a load law, not solved
// elasticity / viscous flow); the patch is centred on each turn's own axis, so with large radial
// offsets the flats overlap only partly. Sections live in the meridian plane (exact only for slowly
// varying parameters; tilts of the centre line > ~30° are not modelled — hence the separate tail).
// The heel is a cubic to a fixed axis point, not a simulated coiling heel. Arc length s ignores
// radius irregularity. Cost: each evaluation recomputes the end frame (≤ 12 section solves).
// =============================================================================

struct RopeCoilSpec {
    float turns;
    float squash, softness;
    float lean, stagger, wander, wobble, pulse, buckle, taper;
    float startLength, startSpread, startShift;
    float lift, liftLength, finish, strandHeight, strandGauge;
    float fillet, meniscus, seed;
};

RopeCoilSpec ropeCoilSpec() {
    return RopeCoilSpec(3.13,
                        1., .8,
                        -.02, .2, .5, .15, .05, 0., .08,
                        6., 1.3, .7,
                        .8, .3, 0., 1.6, .55,
                        .22, .3, 0.);
}

struct RopeCoil {
    float d, turn, contact, stripe;
    float s, angle, plate, rope, load, squash, part, overlap;
    vec3 T, N;
    vec2 uv;
};

// ------------------------------------------------------------------ internals
struct RopeCoil_Ctx {
    float R, g, T, w, lf, cmr, phiRef, kf, km, lift, lip;
    RopeCoilSpec s;
};

float ropeCoil_smin(float a, float b, float k) {
    if (k <= 1e-6) return min(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return min(a, b) - h * h * k * .25;
}

// Exact 2D distance to an isosceles trapezoid: bottom half-length r1 at y = -he, top half-length r2 at y = +he.
float ropeCoil_trap(vec2 p, float r1, float r2, float he) {
    vec2 k1 = vec2(r2, he), k2 = vec2(r2 - r1, 2. * he);
    p.x = abs(p.x);
    vec2 ca = vec2(p.x - min(p.x, p.y < 0. ? r1 : r2), abs(p.y) - he);
    vec2 cb = p - k1 + k2 * clamp(dot(k1 - p, k2) / max(dot(k2, k2), 1e-12), 0., 1.);
    float sg = (cb.x < 0. && ca.y < 0.) ? -1. : 1.;
    return sg * sqrt(min(dot(ca, ca), dot(cb, cb)));
}

float ropeCoil_phi(float W) { return 1. - exp(-.35 * W); }

// Resting fraction of the rope at t: 1 on the stack, 0 once lifted off (t >= T).
float ropeCoil_rest(float t, RopeCoil_Ctx c) { return 1. - smoothstep(c.T - c.lf, c.T, t); }

// Load W(t): resting turns at and above the point at parameter t (same plan angle), incl. itself.
float ropeCoil_load(float t, RopeCoil_Ctx c) {
    float x = c.T - c.lf - t;
    float n = x >= 0. ? floor(x) + 1. : 0.;
    return n + ropeCoil_rest(t + n, c);
}

// Local gauge (round radius before squashing, = sqrt(area / pi)).
float ropeCoil_gauge(float t, RopeCoil_Ctx c) {
    float tt = clamp(t, 0., c.T);
    return c.g * (1. - c.s.taper * tt / c.T) * (1. + c.s.pulse * sin(TAU * (2.3 * t + .37 * c.s.seed)));
}

// Contact half-width beneath the point at t (interface with the turn below or the plate).
float ropeCoil_patch(float t, RopeCoil_Ctx c) {
    float W = ropeCoil_load(t, c);
    float f = mix(min(W, 1.), ropeCoil_phi(W) / c.phiRef, c.s.softness);
    return min(c.s.squash * c.cmr * f, 1.25) * ropeCoil_gauge(t, c);
}

float ropeCoil_lift(float t, RopeCoil_Ctx c) {
    float q = clamp((t - c.T + c.lf) / c.lf, 0., 1.);
    return c.lift * q * q;
}

// Centre-line radius in plan.
float ropeCoil_radius(float t, float cw, RopeCoil_Ctx c) {
    RopeCoilSpec s = c.s;
    float a = TAU * t;
    vec2 e = vec2(cos(a), sin(a));
    vec2 o = vec2(sin(TAU * .13 * t + 1.3 + s.seed), sin(TAU * .17 * t + 4.1 + 2.3 * s.seed));
    float r = c.R * (1. + s.lean * t)
            + s.stagger * cw * cos(PI * t)
            + s.wander * c.g * dot(o, e)
            + s.wobble * c.g * sin(TAU * .61 * t + 2.2 + 1.7 * s.seed)
            + s.startShift * c.g * (1. - smoothstep(-c.w, .35, t));
    float x = clamp((t - c.T + 1.05) / .75, 0., 1.);                 // buckled top turn
    r += s.buckle * c.g * sin(TAU * 4. * t) * 16. * x * x * (1. - x) * (1. - x);
    return r;
}

// Section of the rope at t: half-height h, core half-height hc, corner radius rr, flats ab (bottom) / at (top).
struct RopeCoil_Sec { float h, hc, rr, ab, at, g; };

RopeCoil_Sec ropeCoil_section(float t, RopeCoil_Ctx c) {
    float g = ropeCoil_gauge(t, c);
    float ab = ropeCoil_patch(t, c), at = ropeCoil_patch(t + 1., c);
    float hc = .5 * abs(ab - at);
    float P = 2. * (ab + at) + 2. * sqrt(4. * hc * hc + (ab - at) * (ab - at));
    float A0 = 2. * hc * (ab + at) - PI * g * g;                    // area balance: pi r^2 + P r + A0 = 0
    float rr = max((-P + sqrt(max(P * P - 4. * PI * A0, 0.))) / (2. * PI), .25 * g);
    float h = rr + hc;
    if (t < 0.) {
        float x = clamp((t + c.w) / c.w, 0., 1.);
        float prof = x * x * (3. - 2. * x);
        float xw = min(x / .4, 1.);
        h *= prof;
        ab = sqrt(xw * (2. - xw)) * (ab + c.s.startSpread * g * (1. - x * x) * (1. - x * x));
        at = min(at + abs(c.s.startShift) * g * (1. - prof), ab);
    } else {
        at = min(at, ab);
    }
    // corner radius >= .8 h, side slope <= 45 deg and the narrower flat >= .45 x the wider one: the free
    // top of a squashed turn stays a broad dome (sessile-drop like) instead of a ridge
    if (ab > at) at = max(at, .45 * ab); else ab = max(ab, .45 * at);
    hc = min(.5 * abs(ab - at), .2 * h);
    if (ab > at) at = max(at, ab - 2. * hc); else ab = max(ab, at - 2. * hc);
    return RopeCoil_Sec(h, hc, h - hc, ab, at, g);
}

RopeCoil_Ctx ropeCoil_ctx(float radius, float pitch, float gauge, RopeCoilSpec s) {
    RopeCoil_Ctx c;
    c.s = s;
    c.g = max(gauge, 1e-4);
    c.R = max(radius, 3. * c.g);
    c.T = max(s.turns, .5);
    c.w = clamp(max(s.startLength, 4.) * c.g / (TAU * c.R), .01, .45);   // >= 4 gauges: climb slope <= ~.5
    c.lf = clamp(s.liftLength, .05, .6);
    float q = clamp(.5 * pitch / c.g, .55, 1.);
    c.cmr = PI * (1. - q * q) / (4. * q);
    c.phiRef = ropeCoil_phi(.5 * (c.T + 1.));
    c.kf = max(s.fillet, 0.) * c.g;
    c.km = max(s.meniscus, 0.) * c.g;
    c.lift = max(s.lift, 0.) * c.g;
    // The meridional section distance over-estimates by ~sqrt(1 + m^2) where the centre line drifts
    // radially at slope m = dR/ds; bound m from the irregularity amplitudes (radius never below ~R/2).
    float m = c.g * (abs(s.buckle) * 4. * TAU + abs(s.wobble) * .61 * TAU + abs(s.wander) * 1.42 * 1.17 * TAU
                     + abs(s.stagger) * 1.25 * PI) / (.5 * TAU * c.R);
    c.lip = inversesqrt(1. + m * m);
    return c;
}

vec3 ropeCoil_bez(vec3 a, vec3 b, vec3 cc, vec3 d, float u) {
    float v = 1. - u;
    return v * v * v * a + 3. * v * v * u * b + 3. * v * u * u * cc + u * u * u * d;
}

// Tiny per-fragment cache for p-invariant coil tail anchor (PE, TE, qE.h, qE.g).
vec4 ropeCoil_cK0 = vec4(-1.), ropeCoil_cK1 = vec4(-1.);
vec3 ropeCoil_cPE, ropeCoil_cTE;
vec2 ropeCoil_cQE; // (qE.h, qE.g)

// ------------------------------------------------------------------ public
RopeCoil ropeCoil(vec3 p, float radius, float pitch, float gauge, RopeCoilSpec s) {
    RopeCoil_Ctx c = ropeCoil_ctx(radius, pitch, gauge, s);
    RopeCoil res;
    res.turn = 0.; res.contact = 0.; res.stripe = .5; res.s = 0.; res.angle = 0.; res.plate = 0.; res.rope = 0.;
    res.load = 0.; res.squash = 1.; res.part = 0.; res.overlap = 0.; res.T = vec3(1, 0, 0); res.N = vec3(0, 1, 0);
    res.uv = vec2(0);

    // stack height bound and coil plan bounds
    float gmax = c.g * (1. + abs(s.pulse));
    float wmax = gmax * (1.6 + max(s.startSpread, 0.));
    float yMax = 2. * gmax * (c.T + 1.) + c.lift;
    float offs = c.R * abs(s.lean) * c.T + (abs(s.stagger) * 1.25 + abs(s.wander) * 1.42 + abs(s.wobble)
               + abs(s.startShift) + abs(s.buckle)) * gmax;
    float rOut = c.R * (1. + max(s.lean, 0.) * c.T) + offs + wmax + c.km;
    float r = length(p.xz);
    float strandTop = yMax + max(s.strandHeight, 0.) * (1. - clamp(s.finish, 0., 1.)) + c.R;
    float outer = max(max(r - rOut, -p.y - c.km), p.y - strandTop - c.g);
    // Far field: the bound alone; near its edge it is blended into the exact field (both are lower
    // bounds, so the blend is one too) to keep soft-shadow penumbrae free of steps.
    if (outer > .6 * c.R) { res.d = outer; return res; }

    // --- end of the resting coil (anchor of the lift-off tail, p-invariant -> cached)
    vec4 ck0 = vec4(radius, pitch, gauge, s.turns + s.taper * 13. + s.pulse * 7. + s.squash * 19. + s.softness * 23.);
    vec4 ck1 = vec4(s.lean + s.stagger * 5. + s.wander * 11. + s.wobble * 17.,
                    s.startLength + s.startSpread * 3. + s.startShift * 7. + s.buckle * 13.,
                    s.lift + s.liftLength * 5., s.seed);
    vec3 PE, TE;
    float qEh, qEg;
    if (ck0 == ropeCoil_cK0 && ck1 == ropeCoil_cK1) {
        PE = ropeCoil_cPE; TE = ropeCoil_cTE; qEh = ropeCoil_cQE.x; qEg = ropeCoil_cQE.y;
    } else {
        float accE = 0.;
        float tE0 = c.T - floor(c.T + c.w);
        for (int j = 0; j < 12; j++) {
            float t = tE0 + float(j);
            if (t > c.T - .5) break;
            RopeCoil_Sec q = ropeCoil_section(t, c);
            accE += 2. * q.h;
        }
        RopeCoil_Sec qE = ropeCoil_section(c.T, c);
        float aE = TAU * c.T, caE = cos(aE), saE = sin(aE);
        float RE = ropeCoil_radius(c.T, ropeCoil_patch(c.T, c), c);
        float RE2 = ropeCoil_radius(c.T - .01, ropeCoil_patch(c.T - .01, c), c);
        float dRE = (RE - RE2) / .01;
        PE = vec3(RE * caE, accE + ropeCoil_lift(c.T, c) + qE.h, RE * saE);
        TE = normalize(vec3(dRE * caE - RE * TAU * saE, 2. * c.lift / c.lf, dRE * saE + RE * TAU * caE));
        qEh = qE.h; qEg = qE.g;
        ropeCoil_cK0 = ck0; ropeCoil_cK1 = ck1;
        ropeCoil_cPE = PE; ropeCoil_cTE = TE; ropeCoil_cQE = vec2(qEh, qEg);
    }

    // --- resting coil: every turn crossing this meridian, bottom to top
    float d = 1e5, best = 1e5, dPrev = 1e5;
    float plate = 0., rope = 0., overlap = 0.;
    float yTop = PE.y + qEh + gmax;                                    // stack top (tail excluded) + slack
    float bv = p.y - yTop;
    if (bv < .3 * c.R) {
        float th = atan(p.z, p.x + 1e-9) / TAU;
        float t0 = th + ceil(-c.w - th);
        float acc = 0.;
        for (int k = 0; k < 12; k++) {
            float t = t0 + float(k);
            if (t > c.T + .5) break;
            float tc = min(t, c.T);
            RopeCoil_Sec q = ropeCoil_section(tc, c);
            float yb = acc + ropeCoil_lift(tc, c);
            float Rc = ropeCoil_radius(tc, q.ab, c);
            vec2 uv = vec2(r - Rc, p.y - yb - q.h);
            float dk = (ropeCoil_trap(uv, q.ab, q.at, q.hc) - q.rr) * c.lip;
            if (t > c.T) dk = max(dk, length(p - PE) - (q.ab + q.rr + q.hc));   // only the end face is real here
            if (t > c.T - .25) dk = max(dk, dot(p - PE, TE));
            acc = yb + 2. * q.h;
            // fillet grows with the load on the interface: lower contacts slump and fuse more
            float W = ropeCoil_load(tc, c);
            float kk = c.kf * (.55 + .15 * min(W, 5.));
            if (k > 0) {
                overlap = max(overlap, min(-dk, -dPrev));
                rope = max(rope, fallstep(0., 1.2 * kk + 1e-5, max(dk, dPrev)));
            }
            d = ropeCoil_smin(d, dk, kk);
            if (dk < best) {
                best = dk;
                res.turn = tc;
                res.angle = atan(uv.y, uv.x);
                res.uv = uv;
                res.load = W;
                res.squash = q.h / max(q.g, 1e-5);
                res.part = t < 0. ? 1. : 0.;
                float a = TAU * tc;
                res.T = normalize(vec3(-sin(a), 0., cos(a)));
                res.N = vec3(cos(a), 0., sin(a));
                res.s = TAU * c.R * (tc + c.w);
                plate = yb < .5 * c.g ? fallstep(0., 1.2 * c.km + 1e-5, max(dk, p.y)) : 0.;
            }
            dPrev = dk;
        }
        if (c.km > 1e-6) d = max(ropeCoil_smin(d, p.y, c.km), d - c.km);
        d = mix(d, bv, smoothstep(.1 * c.R, .3 * c.R, bv));
    } else {
        d = bv;
    }

    // --- lift-off tail: heel (cubic) and falling strand, or a drooping cut tip
    float fin = clamp(s.finish, 0., 1.);
    vec3 P0 = PE, P1 = PE + TE * .55 * c.R;
    vec3 P3a = vec3(0., PE.y + .55 * c.R, 0.);
    vec3 P3b = PE + TE * .6 * c.R - vec3(0., .9 * c.lift + .4 * c.g, 0.);
    vec3 P3 = mix(P3a, P3b, fin);
    vec3 P2 = mix(P3a - vec3(0., .45 * c.R, 0.), P3b + vec3(0., .25 * c.R, 0.) - TE * .15 * c.R, fin);
    float gE = qEg, gS = max(s.strandGauge, .05) * c.g;
    float rEnd = mix(gS, .22 * gE, fin);
    // Exact convex-hull AABB lower bound for the cubic Bezier tail
    vec3 bLo = min(min(P0, P1), min(P2, P3)), bHi = max(max(P0, P1), max(P2, P3));
    vec3 bq = max(max(bLo - p, p - bHi), 0.);
    float bezLB = length(bq) - max(gE, rEnd);
    float dT = 1e5, ub = 1., sT = 0.;
    vec3 Bq = P3, tanT = vec3(0, 1, 0);
    if (bezLB < d + c.kf || bezLB < best) {
        ub = 0.;
        float db = 1e9;
        for (int i = 0; i <= 6; i++) {
            float u = float(i) / 6.;
            vec3 w = ropeCoil_bez(P0, P1, P2, P3, u) - p;
            float e = dot(w, w);
            if (e < db) { db = e; ub = u; }
        }
        for (int i = 0; i < 4; i++) {
            float u = ub, v = 1. - u;
            vec3 B = ropeCoil_bez(P0, P1, P2, P3, u) - p;
            vec3 dB = 3. * (v * v * (P1 - P0) + 2. * v * u * (P2 - P1) + u * u * (P3 - P2));
            vec3 ddB = 6. * (v * (P2 - 2. * P1 + P0) + u * (P3 - 2. * P2 + P1));
            float f1 = dot(B, dB), f2 = dot(dB, dB) + dot(B, ddB);
            ub = clamp(u - f1 / max(f2, .25 * dot(dB, dB) + 1e-9), 0., 1.);
        }
        Bq = ropeCoil_bez(P0, P1, P2, P3, ub);
        float rad = mix(gE, rEnd, fin > .5 ? pow(ub, 1.5) : smoothstep(0., 1., ub));
        dT = length(p - Bq) - rad;
        tanT = normalize(3. * ((1. - ub) * (1. - ub) * (P1 - P0) + 2. * (1. - ub) * ub * (P2 - P1) + ub * ub * (P3 - P2)) + 1e-6);
    }
    float strandL = max(s.strandHeight, 0.) * (1. - fin);
    if (strandL > 1e-4) {
        float hy = clamp(p.y - P3.y, 0., strandL);
        float dS = length(vec2(length(p.xz - P3.xz), p.y - P3.y - hy)) - gS * (1. + .3 * hy / strandL);
        if (dS < dT) { dT = dS; tanT = vec3(0, 1, 0); sT = 1.; }
    }
    // where the tail leaves the coil the two are the same tube: plain min there (a fillet would bulge)
    float dAll = dT < d + c.kf ? ropeCoil_smin(d, dT, c.kf * smoothstep(0., .25, ub)) : d;
    if (dT < best) {
        res.part = 2.;
        res.turn = c.T + ub;
        res.T = tanT;
        vec3 w = p - Bq;
        res.N = normalize(w - tanT * dot(w, tanT) + 1e-7);
        res.angle = atan(w.y, length(w.xz) * sign(dot(w.xz, PE.xz) + 1e-7));
        res.load = 0.;
        res.squash = 1.;
        res.s = TAU * c.R * (c.T + c.w) + ub * length(P3 - P0) * 1.2 + sT * (p.y - P3.y);
        res.uv = vec2(length(w), 0.);
        plate = 0.;
    }
    res.d = mix(dAll, outer, smoothstep(.2 * c.R, .6 * c.R, outer));
    res.plate = plate;
    res.rope = rope;
    res.overlap = max(overlap, 0.);
    res.contact = max(plate, rope);
    res.stripe = .5 + .5 * cos(7. * res.angle + 1.6 * sin(TAU * res.s / (12. * c.g)));
    return res;
}

RopeCoil ropeCoil(vec3 p, float radius, float pitch, float gauge) {
    return ropeCoil(p, radius, pitch, gauge, ropeCoilSpec());
}

// Beer-Lambert transmittance of the set syrup over a path of `len` world units for a rope of round
// radius `gauge` (absorption is specified per gauge so the colour survives rescaling the scene).
vec3 ropeCoilTransmit(float len, float gauge) {
    return exp(-vec3(.2, .8, 4.) * max(len, 0.) / max(gauge, 1e-5));
}


// Continuous pour. The static module above remains available for set coils.
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
const float G=.153;
vec3 L;
float px,clockT,phase;
vec2 head;
float travel(float y){return (y-.6)*(1.+.26*(y-.6));}
vec2 offset(float y){
    float z=max(0.,y-.59);
    float b=1.-exp(-6.8*z*z);
    return head*(1.-b)+vec2(-head.y,head.x)*(1.13*b*(1.-b))+vec2(-.04,.02)*b;
}
float widthAt(float y){
    float m=travel(y)+2.4*clockT;
    return (.109+.044*fallstep(.59,.95,y))*sqrt(1.+.52*max(0.,y-.6))*
           (1.+.026*sin(TAU*3.*m/7.2)+.019*sin(TAU*7.*m/7.2));
}
float bank(vec2 p){
    return 1.15+.024*sin(4.*p.x+2.*p.y)+.008*sin(8.*p.x+4.*p.y)+.027*sin(5.*p.y-1.7*p.x);
}
float field(vec3 p){
    float r=length(p.xz);
    if(r>2.5)return r-1.4;
    float y=p.y;
    // A broad pressure pulse disperses towards the wetted edge.
    float ripple=.006*sin(12.*r-TAU*clockT/1.5-.8*p.x+.65*p.z)
                *smoothstep(.54,.93,r)*fallstep(1.04,1.23,r);
    float base=length(vec2(max(r-bank(p.xz),0.),y+.009))-.093-ripple;
    float dome=(length(vec2(r,y*1.91))-.997)*.523;
    float d=smin(base,dome,.145);
    float a=atan(p.z,p.x+1e-7);
    float age=fract(.5+(phase-a)/TAU)-.5;
    for(int i=0;i<2;i++){
        float t=age+float(i);
        float u=max(t,0.);
        float radius=.425+.236*u+.034*sin(2.*a+.6)+.019*cos(3.*a);
        float h=.59-.179*u-.21*smoothstep(.94,1.52,u);
        float w=.152+.082*u;
        vec2 delta=vec2(r-radius,(y-h)*(1.+.74*u));
        if(t<0.)delta.x=length(p.xz-head);
        float strand=(length(delta)-w)/(1.+.74*u);
        strand+=.55*smoothstep(1.22,1.49,u);
        d=smin(d,strand,.085+.047*u);
    }
    vec2 v=p.xz-offset(y);
    float jet=length(vec2(length(v),min(y-.59,0.)))-widthAt(y);
    return smin(d,jet,.047);
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.0014;
    return normalize(k.xyy*field(p+e*k.xyy)+k.yyx*field(p+e*k.yyx)+
                     k.yxy*field(p+e*k.yxy)+k.xxx*field(p+e*k.xxx)+1e-10);
}
float sq(float a){return a*a;}
float panel(vec3 d,vec3 axis,vec2 size,float blur){
    axis=normalize(axis);
    vec3 x=normalize(cross(axis,vec3(0,1,0)));
    vec2 q=abs(vec2(dot(d,x),dot(d,cross(x,axis))))-size*dot(d,axis);
    return fallstep(-blur,blur,max(q.x,q.y));
}
vec3 room(vec3 p,vec3 d){
    vec3 e=normalize(d+.24*(p-vec3(0,.6,0)));
    vec3 c=mix(vec3(.58,.51,.42),vec3(.042,.052,.07),smoothstep(-.48,.04,d.y));
    c+=vec3(1,.92,.79)*9.*panel(e,L,vec2(.44,.085),.048);
    c+=vec3(.78,.9,1.)*5.*panel(e,vec3(.95,.32,.13),vec2(.087,.68),.034);
    c+=vec3(1,.98,.92)*8.*panel(e,vec3(-.55,.68,.72),vec2(.33,.055),.03);
    c+=vec3(1.,.78,.51)*3.8*panel(e,vec3(.43,.6,-.86),vec2(.075,.61),.032);
    c+=vec3(1.,.85,.62)*2.6*panel(e,vec3(-.84,.18,-.46),vec2(.048,.56),.024);
    c+=vec3(.96,.82,.62)*.8*panel(e,vec3(.47,.09,-.87),vec2(.13,.44),.074);
    return c;
}
float visibility(vec3 p,vec3 d){
    float v=1.,t=.022;
    for(int i=0;i<16;i++){
        float h=field(p+d*t);
        v=min(v,2.8*h/t);
        if(v<.001||t>2.)break;
        t+=max(.017,h*.84);
    }
    return sat(v);
}
vec3 plate(vec3 p,vec3 rd){
    float r=length(p.xz);
    float rim=smoothstep(1.48,1.98,r);
    vec3 n=normalize(vec3(-p.x*.6*rim*(1.-rim),1.,-p.z*.6*rim*(1.-rim)));
    // Project a finite amber shadow and a widening penumbra onto the plate.
    vec2 axis=normalize(L.xz);
    float along=dot(p.xz,axis),side=dot(p.xz,vec2(axis.y,-axis.x));
    float proj=length(L.xz)/L.y;
    float dist=length(vec2(side,along+clamp(-along,0.,proj*.84)));
    float v=smoothstep(.63,1.1+.17*max(0.,-along),dist);
    float edge=r-bank(p.xz)-.03;
    float ao=smoothstep(0.,.29,edge);
    vec3 clay=vec3(.59,.54,.46)*(.98+.04*vnoise(p.xz*55.));
    vec3 lit=clay*(vec3(.14,.17,.21)*(.19+.81*ao)+v*max(dot(n,L),0.));
    float focus=exp(-sq((dist-.77)/.11))*(1.-v);
    lit+=vec3(.34,.11,.008)*focus*(.28+.72*vnoise(p.xz*7.));
    lit+=.023*room(p,reflect(rd,n))*(.1+.9*ao);
    lit+=vec3(.19,.07,.009)*exp(-sq((r-1.28)/.16));
    vec3 table=vec3(.019,.031,.038)*(.76+.54*fbm(p.xz*2.));
    return mix(lit,table,smoothstep(1.94,2.02,r));
}
// A shallow, refracted layer of trapped air.
vec3 air(vec3 p,vec3 ray,float scale,float path){
    vec3 bubble=vec3(0);
    vec3 prev=vec3(-999.);
    for(int i=0;i<8;i++){
    float u=.18+.32*float(i);
    if(u>path*scale+.22)break;
    vec3 q=p*scale+ray*u,cell=floor(q);
    if(cell==prev)continue;
    prev=cell;
    vec3 h=hash33(vec3(cell.x,mod(cell.y,7.2*scale),cell.z)+vec3(17.27,4.51,6.16));
    vec3 delta=fract(q)-.25-.5*h;
    float size=.026+.092*sq(h.y);
    float t=dot(delta,ray);
    vec3 b=(delta-ray*t)/size;
    float z=length(b);
    float coverage=fallstep(.8,1.16,z)*smoothstep(.53,.92,h.z);
    coverage*=smoothstep(.16,.38,u-t)*smoothstep(.04,.26,path*scale-u+t);
    coverage*=exp(-.42*(u-t))*fallstep(1.7,2.26,u-t);
    bubble=max(bubble,vec3(coverage,coverage*exp(-14.*sq(z-.83)),coverage*exp(-12.*dot(b-.49*L,b-.49*L))));
    }
    return bubble;
}
vec3 amber(vec3 p,vec3 rd){

    vec3 n=normalAt(p);
    vec3 refl=reflect(rd,n),ray=refract(rd,n,1./1.48);
    float f=.038+.962*pow(1.-sat(-dot(rd,n)),5.);
    float ao=sat(field(p+n*.085)/.072);
    float vis=visibility(p+n*.008,L);
    float open=sat(field(p+n*.005+refl*.16)/.09);
    open=min(open,smoothstep(-.03,.14,field(p+n*.005+refl*.39)));
    vec3 mirror=room(p,refl)*(.08+.92*open);
    // Follow the interior ray until it reaches the plate or a second surface.
    float path=.003;
    for(int i=0;i<26;i++){
        vec3 q=p+ray*path;
        float h=-field(q);
        if(h<.0003 || q.y<.0001 || path>1.2)break;
        path+=max(.00025,min(.75*h,q.y/max(.01,-ray.y)));
    }
    path=min(path,1.2);
    vec3 q=p+ray*path;
    vec3 exitN=normalAt(q);
    vec3 outRay=1.48*(ray-dot(ray,exitN)*exitN)+exitN*sqrt(max(.0001,1.-2.1904*(1.-sq(dot(ray,exitN)))));
    float pass=smoothstep(.68,.88,dot(ray,exitN))*fallstep(.0003,.009,abs(field(q)));
    vec3 trans=ropeCoilTransmit(path*1.03,G)*exp(-vec3(.46,0.,0.)*path);
    float lens=pow(sat(dot(outRay,L)),8.);
    vec3 source=vec3(.247,.131,.046)+pass*(vec3(.077,.067,.041)+
                vec3(1.,.79,.42)*lens*3.+1.08*room(q,outRay));
    source=mix(vec3(1.04,.73,.44)*(.51+.14*sin(11.*length(q.xz)+.5)+.075*vnoise(18.*q.xz)+.135*q.x),source,smoothstep(.001,.009,q.y));
    float depth=sat(p.y/.91);
    vec3 c=source*trans*(.2+.8*ao)*(.55+.45*depth);
    c+=vec3(.048,.014,.001)*(.24+vis*sat(dot(n,L)))*ao;
    c+=vec3(.08,.031,.001)*pow(sat(dot(rd,L)),2.)*ao*depth;
    vec3 feed=vec3(p.xz-offset(p.y),travel(p.y)+2.4*clockT).xzy;
    float drift=clockT/3.;
    float sink=smoothstep(.24,.56,p.y);
    vec3 flow=vec3(normalize(p.xz+1.e-6)*mix(.255,.433,sink),-.29*sink).xzy;
    vec3 b0=p-flow*(drift-.5),b1=p-flow*(fract(drift+.5)-.5);
    vec3 poolAir=mix(air(b1,ray,10.,path),air(b0,ray,10.,path),.5-.5*cos(TAU*drift));
    vec3 bubble=mix(poolAir+.34*air(b0,ray,19.,path)*sq(sin(PI*drift)),
        1.06*air(feed,ray,7.5,path)+.82*air(feed,ray,15.,path),smoothstep(.702,.8,p.y)*fallstep(.13,.19,length(p.xz-offset(p.y))));
    c=c*(1.-.66*bubble.x)+vec3(1.,.66,.24)*(.36*bubble.y+1.42*bubble.z);
    // A second population near the jet axis. Each marker keeps its
    // flight-time coordinate while the thinning column carries it down.
    if(p.y>.73){
        float m=feed.y/.24;
        vec3 seed=hash33(vec3(mod(floor(m),30.),8.29,11.57));
        float dy=(fract(m)-.3-.4*seed.x)*.24/(1.+.52*(p.y-.6));
        float dx=feed.x-(seed.y-.5)*.121;
        vec2 b=vec2(dx,dy)/(.006+.012*seed.z);
        float z=length(b);
        float mask=fallstep(.79,1.13,z)*smoothstep(.73,.96,p.y);
        c=mix(c,c*.42+vec3(1.,.77,.38)*(.24*exp(-29.*sq(z-.79))+
          1.25*exp(-10.*dot(b-vec2(-.32,.46),b-vec2(-.32,.46)))),mask);
    }
    return mix(c,mirror,f);
}
// ACES approximation by Krzysztof Narkowicz.
vec3 film(vec3 c){return pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));}
vec3 render(vec2 uv){
    float yaw=0., el=.41;
    vec3 eye=vec3(cos(el)*sin(yaw),sin(el),cos(el)*cos(yaw));
    vec3 right=vec3(cos(yaw),0,-sin(yaw));
    vec3 target=uCamMode==1?vec3(0.,.64,.17):vec3(0.,.532,0.);
    vec3 ro=target+eye*5.;
    vec3 rd=normalize(-eye*5.+px*(uv.x*right+uv.y*cross(eye,right)));
    float floorT=-ro.y/min(rd.y,-.001);
    float t=3.43;
    for(int i=0;i<105;i++){
        if(t>=min(floorT,6.7))break;
        vec3 p=ro+rd*t;
        float d=field(p);
        if(d<.00008)return film(amber(p,rd));
        t+=d*.61;
    }
    return film(plate(ro+rd*floorT,rd));
}
void main(){
    clockT=3.*fract(uTime/3.);
    phase=TAU*clockT/1.5+3.43+.19*sin(TAU*clockT/3.);
    head=vec2(cos(phase),sin(phase))*(.425+.034*sin(2.*phase+.6)+.019*cos(3.*phase));
    L=normalize(uLightMode==2?vec3(-1,.22,.08):uLightMode==3?vec3(.1,.48,-1):vec3(-.83,1.,-.71));
    px=(uCamMode==1?1.46:2.69)/max(uResolution.y,1.);
    vec2 q=gl_FragCoord.xy-.5*uResolution;
    vec3 c=.5*(render(q+vec2(.24,.17))+render(q-vec2(.24,.17)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(c,1.);
}
