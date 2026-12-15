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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-00-fibre
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-fibre
// =============================================================================
// 00 · fibre layer — curves, ribbon coverage and an analytic strand light model
// =============================================================================
// Shared by the strand-driven studies (01 feather, 02 brocade; sculpt
// 10 weave, 20 wrinkle). Technique reference: Yuri Artiukh, "Cocoon"
// (codevember 2026, day 20): a supporting surface carries many independent
// curves of several kinds; each is drawn as a ribbon turned to the eye that is
// never thinner than a pixel (a thinner fibre is drawn a pixel wide and that
// much fainter), and light is worked out where the fibre lives (at its control
// points), not per pixel. Everything here is original code for these studies.
//
// What differs from the reference, on purpose:
//   - The reference lights its silk with small networks trained on path-traced
//     views of one asset (neural precomputed radiance transfer). These studies
//     are procedural, so the light model below is analytic: three single-fibre
//     lobes (R, TT, TRT, after Marschner et al. 2003 with the pigment mapping of
//     Chiang et al. 2016), a local multiple-scattering term, and a two-speed
//     shadow (direct light dies quickly inside a fibre mass, forward-scattered
//     light is only tinted by it). It is an approximation, not a simulation.
//   - Fibre curves are functions of (kind, id, s): nothing is baked or
//     downloaded. The same functions serve the ribbon vertex stage of the
//     optional curve pass (harness/fibrepass.js) and any fragment-stage caller.
//
// Curve pass contract (scene side, see harness/render.glsl):
//   Fibre fibreAt(int kind, int id, float s)    s in [0, 1] along the fibre
//   vec3  fibreShade(int kind, int id, float s, Fibre f, vec3 V)
// A scene without the pass (FIBRE_PASS 0) still renders: its supporting SDF and
// tangent-space highlights are the documented fallback.
// =============================================================================

struct Fibre {
    vec3 p;        // world position of the centre line
    vec3 t;        // unit tangent, root -> tip
    float r;       // radius, world (0 = not there: the ribbon fades out)
    vec3 n;        // direction away from the mass it belongs to (for wrap lighting; may be 0)
    float depth;   // 0 on the outside of its mass .. 1 buried (local optical depth, scene defined)
    vec3 tint;     // per-fibre linear colour or pigment multiplier, scene defined
};

// ------------------------------------------------------------------ ids
float fibreRand(int id, float salt) { return hash12(vec2(float(id) * .7548777 + salt, float(id) * .5698403 + salt * 1.618)); }
vec3  fibreRand3(int id, float salt) { return hash32(vec2(float(id) * .7548777 + salt * 3.7, float(id) * .5698403 + salt)); }

// Catmull-Rom through four points (uniform), position and derivative.
vec3 fibreSpline(vec3 a, vec3 b, vec3 c, vec3 d, float t, out vec3 dt) {
    vec3 k1 = .5 * (c - a), k2 = a - 2.5 * b + 2. * c - .5 * d, k3 = .5 * (d - a) + 1.5 * (b - c);
    dt = k1 + t * (2. * k2 + t * 3. * k3);
    return b + t * (k1 + t * (k2 + t * k3));
}

// Smooth 1D value noise in [-1, 1] with derivative-free cost; `seed` separates fibres.
float fibreWave(float x, float seed) {
    float i = floor(x), f = x - i; f = f * f * (3. - 2. * f);
    return mix(hash11(i * 1.31 + seed), hash11((i + 1.) * 1.31 + seed), f) * 2. - 1.;
}
vec3 fibreWave3(float x, float seed) { return vec3(fibreWave(x, seed), fibreWave(x, seed + 17.3), fibreWave(x, seed + 41.9)); }

// Ribbon coverage for a fibre `wide` pixels across at signed pixel distance `across` from its
// centre line: full inside, one pixel of ramp at the edge, and a fibre under a pixel wide keeps a
// pixel of footprint at proportionally less opacity (energy-preserving sub-pixel coverage).
float fibreCoverage(float across, float wide) {
    return clamp(max(wide, 1.) * .5 + .5 - abs(across), 0., 1.) * min(wide, 1.);
}

// ------------------------------------------------------------------ pigment
// Absorption coefficient (per fibre diameter) that gives a fibre mass the multiple-scattered
// linear colour `c` at longitudinal roughness `beta` (Chiang, Bitterli, Tappan, Burley 2016, eq. 9).
vec3 fibrePigment(vec3 c, float beta) {
    float b2 = beta * beta;
    float k = 5.969 - .215 * beta + 2.532 * b2 - 10.73 * b2 * beta + 5.574 * b2 * b2 + .245 * b2 * b2 * beta;
    vec3 l = log(clamp(c, 1e-4, .999)) / k;
    return l * l;
}

// ------------------------------------------------------------------ single-fibre lobes
struct FibreLobes {
    vec3 R;     // surface reflection: uncoloured, shifted toward the root by the cuticle tilt
    vec3 TT;    // transmission through the fibre: forward, tinted by one pass through the pigment
    vec3 TRT;   // internal reflection: coloured by two passes, shifted toward the tip, broader
};
float fibre_gauss(float x, float b) { return exp(-.5 * x * x / (b * b)) / (b * 2.5066283); }

// T root -> tip, L to the light, V to the eye (unit). sigma: absorption per diameter
// (fibrePigment). beta: longitudinal roughness (rad, ~.08 glossy hair .. .4 matt fuzz).
// tilt: cuticle scale angle (rad, hair ~.05, feather keratin and silk ~0). Lobes already hold the
// 1/cos^2 and cos(theta_i) factors: multiply by light radiance.
FibreLobes fibreLobes(vec3 T, vec3 L, vec3 V, vec3 sigma, float beta, float tilt) {
    float sI = clamp(dot(L, T), -1., 1.), sR = clamp(dot(V, T), -1., 1.);
    float tI = asin(sI), tR = asin(sR), th = .5 * (tI + tR), td = .5 * (tI - tR);
    vec3 Lp = L - T * sI, Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-9)), -1., 1.);
    float chalf = sqrt(.5 + .5 * cphi), shalf = sqrt(.5 - .5 * cphi);     // cos, sin of phi / 2
    float cd = max(cos(td), .25), cI = sqrt(max(1. - sI * sI, 0.));
    float norm = cI / (cd * cd);
    // Fresnel at the cuticle (eta 1.55): the incidence angle on the cylinder is acos(cd * chalf)
    float F = .0465 + .9535 * pow(1. - cd * chalf, 5.);
    // pigment path: a chord across the core is ~ (1.2 + .8 cos phi) diameters / cos(theta_t)
    float ct = sqrt(max(1. - (1. - cd * cd) / 2.4, .2));                  // cos of the refracted elevation
    vec3 A1 = exp(-sigma * (.85 + .35 * chalf * chalf) / ct);
    FibreLobes o;
    o.R = vec3(F * .25 * chalf * fibre_gauss(th + 2. * tilt, beta)) * norm;
    // TT: a narrow azimuthal lobe opposite the light (phi = pi), half the longitudinal width
    float nTT = exp(-9. * chalf * chalf) * .5 + pow(shalf, 24.) * 1.2;
    o.TT = (1. - F) * (1. - F) * A1 * sqrt(A1) * .6 * nTT * fibre_gauss(th - tilt, .5 * beta + .03) * norm;
    // TRT: broad around phi = 0 with a pair of caustic glints, two pigment passes, twice as wide
    float g = acos(cphi);
    float nTRT = .32 * (.35 + .65 * chalf) + .22 * exp(-(g - .62) * (g - .62) / .03);
    o.TRT = (1. - F) * (1. - F) * .09 * A1 * A1 * nTRT * fibre_gauss(th - 3. * tilt, 2. * beta) * norm * 4.;
    return o;
}

// ------------------------------------------------------------------ multiple scattering
// Light that has bounced between fibres loses direction but keeps the fibre axis: brightest
// across the fibre, wrapped round the mass (n points out of it), tinted by the mass colour.
// albedo: multiple-scattered colour of the mass (the colour fibrePigment was built from).
vec3 fibreDiffuse(vec3 T, vec3 n, vec3 L, vec3 albedo, float wrap) {
    float sI = dot(L, T), cI = sqrt(max(1. - sI * sI, 0.));
    float nl = dot(n, n) > 1e-6 ? clamp((dot(normalize(n), L) + wrap) / (1. + wrap), 0., 1.) : 1.;
    return albedo * cI * nl * .31831;
}

// Two-speed shadow through a fibre mass. `opacity` is accumulated ribbon coverage toward the
// light (harness fibreOpacity) plus any scene-supplied local depth. x: direct light (dies
// quickly), yzw: forward-scattered light, which each fibre it passes only tints by `through`
// (the colour one fibre transmits, e.g. exp(-sigma)) and spreads.
vec4 fibreVeil(float opacity, vec3 through, float k) {
    return vec4(exp(-k * opacity), pow(clamp(through, 1e-3, 1.), vec3(.8 * k * opacity)) * exp(-.12 * k * opacity));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-10-weave
// 10 weave — interlaced warp and weft: plain, twill, satin, basket from one rule.
//
// Process. Warp threads run along +y (one per unit of uv.x), weft threads along +x
// (one per unit of uv.y). At every crossing one of the two lies on top. Real
// looms decide that with a lifting plan; every common structure is the same plan
//
//     warp over  <=>  mod(I + step * J, repeat) < up,   (I, J) = floor((i, j) / group)
//
//   plain   repeat 2, up 1, step 1, group 1      twill n/m  repeat n+m, up n, step +-1
//   satin   repeat 5, up 1 (or 4), step 2        basket 2x2 repeat 2, up 1, step 1, group 2
//
// Geometry. Every thread is one continuous tube. Its centre line has a level at each
// crossing (+ over, - under) and eases between neighbouring crossings with a cubic
// smoothstep, so the over/under transition is spread across the whole gap between
// crossings. At a crossing the two centre lines are exactly one separation apart:
// half thickness + half thickness + `clearance` (times `crimp`), so the under thread
// never pokes through the over thread. Inside a float the pair sinks towards the
// midplane together (`floatSag`), keeping the separation. The section is an ellipse
// (half width w, half thickness t), flattened where threads press together (`press`).
// A height field cannot show the undercut half of a tube, so the ellipse continues
// below its tangent point as a straight flank of slope `flank` (C1). The surface is
// the max over the 3 nearest warps and 3 nearest wefts (and the layer below), each a
// continuous function of uv: wherever two threads meet the result is a valley,
// never a step, and neighbouring cells agree on their shared boundary for every plan.
//
//   warp cut across, weft along:      ___           ___
//                                  __/ o \__ weft __/ o \__
//                         ________/  warp   \______/       \___   <- crimp
//
// Yarn detail (ply grooves, fibres, cane grain) is added to each tube before the max,
// so it never creates a step where the visible thread changes.
//
// v3 changes. v2 drew each thread only inside its own cell, with vertical sides
// (round section cut off at its equator), took the top one per pixel and added detail
// to the winner: the field had cliffs at every thread edge and at every warp/weft
// hand-over (march overshoot, holes, "beads"), and with crimp < 1 the crossing threads
// interpenetrated. Now: continuous tubes with C1 flanks, max over neighbours, crossing
// separation enforced. `crimp` now means: centre-line offset at a crossing in units of
// (half thickness + clearance/2), so 1 = threads just touch (default; physically
// consistent), < 1 the threads are drawn merged. `floatSag` shifts the crossing pair
// as a whole (half of v2's displacement). `warp` and `gap` are now soft masks (they
// blend over a small height difference, so colours do not alias at thread meetings).
// Appended: spec `clearance`, `flank`, `balance`; result `index` (integer column / row
// of the visible thread); function `weaveSlope(spec)` (bound on |grad h|).
//
// Spec (supported extremes):
//   repeat, up, step, group   lifting plan, see above (whole numbers as floats);
//                             repeat, group > 0 required; up = 0 (all weft up) and step = 0 (ribs) are fine
//   width     strand half-width*2 / pitch, > 0 required                      .4..1.1
//   thick     strand thickness / width, > 0 required (yarn ~.6, cane ~.2)    .15..1
//   crimp     crossing offset, 1 = touching (0 = flat, threads merge)        0..1.5
//   floatSag  level kept inside a long float, 1 = no sag                     .4..1
//   press     flattening where threads cross (0 = off)                       0..1
//   kind      0 plied yarn, 1 split-cane strip; blends                       0..1
//   plies     plies per yarn, > 0 required (use plyDepth 0 for no grooves)   1..5
//   twist     helix turns per pitch; sign = twist direction (+Z, -S; 0 = straight)  -3..3
//   plyDepth  depth of the grooves between plies, in half thicknesses (0 = off)  0..1
//   fuzz      fibre / grain relief, in half thicknesses (0 = off)            0...3
//   slub      along-thread thickness swelling (0 = off)                      0..1
//   jitter    per-thread width variation, +- fraction (0 = off)              0...5
//   floor_    height of the layer seen through the gaps, in half thicknesses -3..-.5
//   clearance gap between crossing threads, pitch units (>= 0)               0..1
//   flank     steepest slope of a thread side (> 0 required)                 .8..3
//   balance   crimp interchange: share of the crossing offset taken by the warp
//             (0 = equal; 1 = straight weft, all crimp in the warp: warp-faced denim;
//             -1 = straight warp)                                            -1..1
//
// Result:
//   h      height in pitch units (yarn tops ~ crimp*(t + clearance/2)*(1+|balance|) + t .. floor_*t)
//   id     per-thread random 0..1      warp  1 warp, 0 weft, 0 in a gap (soft over ~.3 t
//                                      of height difference, so colours do not alias)
//   along  coordinate along the thread (pitch units)   across  -1..1 over the width
//   twist  ply phase (integer = ply boundary)          occ  0..1 crossing shadow
//   gap    1 where the layer below shows (soft)        index  thread column / row
//
// Marching: |grad h| <= weaveSlope(spec) (pitch units); for a world height
// AMP * h(p.xz / PITCH) return (y - AMP*h) / sqrt(1 + (AMP/PITCH * slope)^2)
// at STEP_SCALE ~.8. Defaults give slope ~1.9.
// Cost: 12 crossing evaluations (5 lifting rules each, mod only), 6 tubes (1 hash,
// 1 vnoise each) and yarn detail (1 asin, 1 vnoise) only for tubes that can be on top.
//
// Fibre revision (curve pass, lib 00_fibre). Appended functions, nothing existing changed:
//   weaveHelix(w, spec)            surface fibre direction of the visible yarn (twist helix,
//                                  thread frame) for directional sheen and fibre roots
//   weaveThread(uv, index, isWarp, spec)   height of ONE given thread's surface (also where
//                                  it is hidden), so fibres laid on a yarn dive with it
// The denim scene (scenes/10_weave.glsl) uses them for
//   * a cotton fibre sheen on the support: fibreLobes around the helix tangent of the
//     visible yarn system (warp / weft), broad (beta ~.34), R uncoloured, TRT through the
//     dye, modulated by the streak value of the fibres it lies on; added to the harness
//     Lambert term, which stands for the multiple-scattered part (STUDY_OPTICS);
//   * fibre kinds 0 body fuzz (roots on the yarn surface, more on the weft), 1 hem fuzz
//     (rolled edge, denser, longer), 2 loops (both ends in the yarn), 3 long curly strays,
//     4 surface fibres lying on the yarn along the helix (near / macro views only: they
//     exist where a yarn spans > ~60 px, in a window round the camera target, keyed by
//     absolute cell). Lengths are Pareto distributed (most a fraction of the yarn
//     diameter). Every loose fibre is kept above the displaced cloth and the table by
//     re-evaluating weave() at each vertex (its buried root excepted).
// Approximations: the helix uses the unpressed half width / thickness (press, slub and
// crimp slope are ignored for the direction; the scene projects it onto the shading
// normal); fibres are lit analytically (fibreLobes + fibreDiffuse, softShadow,
// fibreOpacity), not path traced. Fallback (FIBRE_PASS 0): the same support, relief
// (`fuzz`) and sheen, no loose or surface fibres.

struct WeaveSpec {
    float repeat, up, step, group;
    float width, thick, crimp, floatSag, press;
    float kind, plies, twist, plyDepth, fuzz, slub, jitter;
    float floor_;
    float clearance, flank, balance;
};

WeaveSpec weaveSpec() {                                   // 2/2 twill in 2-ply yarn
    WeaveSpec s;
    s.repeat = 4.; s.up = 2.; s.step = 1.; s.group = 1.;
    s.width = .86; s.thick = .55; s.crimp = 1.; s.floatSag = .8; s.press = .2;
    s.kind = 0.; s.plies = 2.; s.twist = 1.4; s.plyDepth = .2; s.fuzz = .05; s.slub = .15; s.jitter = .06;
    s.floor_ = -1.5;
    s.clearance = .02; s.flank = 1.6; s.balance = 0.;
    return s;
}

struct Weave { float h, id, warp, along, across, twist, occ, gap, index; };

// +1 where the warp of column i lies over the weft of row j, -1 under.
float weave_lift(float i, float j, WeaveSpec s) {
    vec2 g = floor(vec2(i, j) / s.group);
    return mod(g.x + s.step * g.y, s.repeat) < s.up ? 1. : -1.;
}

// Centre-line levels (warp, weft) at crossing (i, j) in units of the half separation.
// Over minus under is always exactly 2; a thread floating past the crossing sags,
// which moves the whole pair towards (over float) or away from (under float) the back.
vec2 weave_levels(float i, float j, WeaveSpec s) {
    float L = weave_lift(i, j, s);
    float sw = weave_lift(i, j - 1., s) == L && weave_lift(i, j + 1., s) == L ? s.floatSag : 1.;
    float sf = weave_lift(i - 1., j, s) == L && weave_lift(i + 1., j, s) == L ? s.floatSag : 1.;
    float mid = .5 * L * (sw - sf);
    return vec2(mid + L * (1. + s.balance), mid - L * (1. - s.balance));
}

// Static shape of one thread at this point: x = across offset from its axis, along =
// coordinate along it, f = fraction between crossings z0 and z1 (levels, units of hs).
// Returns (base height, across u = x / w, centre level in units of hs, half thickness).
vec4 weave_tube(float x, float along, float f, float z0, float z1, float rnd, float hs, WeaveSpec s) {
    float e = f * f * (3. - 2. * f);
    float c = .5 + .5 * cos(TAU * f);                      // 1 on a crossing, 0 half way
    float swell = max(1. + s.slub * (2. * vnoise(vec2(along * .45, rnd * 91.)) - 1.), .2);
    // Half width capped so a thread never reaches past its neighbour's axis: only the
    // 3 nearest threads of each family are evaluated, so a wider one would be clipped.
    float w0 = min(.5 * s.width * (1. + s.jitter * (2. * rnd - 1.)) * swell, .56);
    float w = min(w0 * (1. + s.press * c), .62), t = s.thick * w0 / (1. + s.press * c);
    float z = mix(z0, z1, e);
    float u = x / w, au = abs(u);
    // ellipse cap, then its tangent line of slope `flank` (k in units of t per unit u)
    float k = s.flank * w / t, u0 = k * inversesqrt(1. + k * k);
    float round_ = au < u0 ? sqrt(1. - au * au) : sqrt(1. - u0 * u0) - k * (au - u0);
    float strip = min(1. - pow(min(au, 1.), 8.), k * (1. - au));
    return vec4(z * hs + t * mix(round_, strip, s.kind), u, z, t);
}

// Yarn surface relief on a tube, in units of its half thickness (<= fuzz, >= -plyDepth).
// Multiplied by (1 - u^2) so it fades out (with finite slope) towards the flanks.
// Returns (relief, ply phase).
vec2 weave_detail(float u, float along, float id, WeaveSpec s) {
    float theta = asin(clamp(u, -1., 1.));                 // angle around the yarn axis
    float tw = s.plies * (theta / PI + along * s.twist);
    float g = abs(sin(PI * tw));
    float ply = 1. - (1. - g) * (1. - g);                  // rounded plies, V grooves between
    float fibre = vnoise(vec2(tw * 5. + id * 40., along * 1.5));
    float grain = vnoise(vec2(u * 9. + id * 40., along * .7));
    float r = mix(s.plyDepth * (ply - 1.) + s.fuzz * fibre, s.fuzz * grain, s.kind);
    return vec2(r * max(1. - u * u, 0.), tw);
}

// Bound on |grad h| (pitch units) for this spec: flank slope across, crimp path,
// press / slub width changes and yarn detail along. Measured with
// tests/10_weave__slope.glsl (true max / bound, scene denim spec): defaults 2.2 / 3.1,
// press 1 3.4 / 5.8, plyDepth 1 + twist 3 5.7 / 9.1, crimp 1.5 + sag .4 + balance 1
// 3.1 / 4.3, everything high 6.7 / 15.2.
float weaveSlope(WeaveSpec s) {
    float w0 = min(.5 * s.width * (1. + s.jitter) * (1. + s.slub), .56);
    float T0 = s.thick * w0;
    float hs = s.crimp * (.5 * s.thick * s.width + .5 * s.clearance);
    float along = 1.5 * hs * (3. - s.floatSag + 2. * abs(s.balance))
                + (T0 + s.flank * w0) * (PI * s.press + 1.8 * s.slub)
                + T0 * (2. * PI * s.plies * abs(s.twist) * s.plyDepth + s.fuzz * (8. * s.plies * abs(s.twist) + 3.));
    float across = s.flank + s.thick * (2. * s.plies * s.plyDepth + 3. * s.fuzz * (1. + s.plies) + 2. * s.plyDepth);
    return sqrt(across * across + along * along);
}

Weave weave(vec2 uv, WeaveSpec s) {
    float T0 = .5 * s.thick * s.width;
    float hs = s.crimp * (T0 + .5 * s.clearance);          // centre-line offset at a crossing
    vec2 cell = floor(uv);
    vec2 kc = floor(uv - .5), fc = uv - .5 - kc;           // crossings sit at cell centres
    float floorH = s.floor_ * T0;

    // ---- base tubes: 3 warps (columns cell.x-1..+1), 3 wefts (rows cell.y-1..+1)
    // hMax = the height the highest tube keeps whatever its relief (relief >= -lo*t)
    float lo = mix(s.plyDepth, 0., s.kind), hi = s.fuzz;
    vec4 tb[6]; float rn[6];
    float hMax = floorH;
    for (int n = 0; n < 3; n++) {
        float i = cell.x + float(n - 1), j = cell.y + float(n - 1);
        float ra = hash12(vec2(i, 7.13)), rb = hash12(vec2(13.7, j));
        vec2 a0 = weave_levels(i, kc.y, s), a1 = weave_levels(i, kc.y + 1., s);
        vec2 b0 = weave_levels(kc.x, j, s), b1 = weave_levels(kc.x + 1., j, s);
        tb[n] = weave_tube(uv.x - i - .5, uv.y, fc.y, a0.x, a1.x, ra, hs, s);
        tb[n + 3] = weave_tube(uv.y - j - .5, uv.x, fc.x, b0.y, b1.y, rb, hs, s);
        rn[n] = ra; rn[n + 3] = rb;
        hMax = max(hMax, max(tb[n].x - lo * tb[n].w, tb[n + 3].x - lo * tb[n + 3].w));
    }

    // ---- yarn detail on every tube that can still win (exact: a skipped tube is below
    // hMax even with its highest relief), then the max. Masks use the base heights of
    // all tubes (order statistics of continuous functions: continuous).
    float h1 = floorH, h2 = floorH, hb = floorH, hWarp = floorH - 1., hWeft = floorH - 1.;
    int top = -1; float twTop = 0.;
    for (int n = 0; n < 6; n++) {
        vec4 t = tb[n];
        if (n < 3) hWarp = max(hWarp, t.x); else hWeft = max(hWeft, t.x);
        if (t.x > hb) { h2 = hb; hb = t.x; } else h2 = max(h2, t.x);
        if (t.x + hi * t.w < hMax) continue;
        float along = n < 3 ? uv.y : uv.x;
        vec2 d = weave_detail(t.y, along, rn[n], s);
        float hh = t.x + t.w * d.x;
        if (hh > h1) { h1 = hh; top = n; twTop = d.y; }
    }

    Weave o;
    o.h = h1;
    o.gap = top < 0 ? 1. : 1. - sat((h1 - floorH) / (.3 * T0));
    o.warp = (1. - o.gap) * sat(.5 + (hWarp - hWeft) / (.6 * T0));
    if (top < 0) {
        o.id = 0.; o.along = 0.; o.across = 0.; o.twist = 0.; o.occ = 1.; o.index = 0.;
        return o;
    }
    vec4 t = tb[0]; float idx = cell.x - 1.;
    for (int n = 1; n < 6; n++) if (n == top) { t = tb[n]; idx = n < 3 ? cell.x + float(n - 1) : cell.y + float(n - 4); }
    bool isWarp = top < 3;
    o.id = rn[top];
    o.index = idx;
    o.along = isWarp ? uv.y : uv.x;
    o.across = clamp(t.y, -1., 1.);
    o.twist = twTop;
    // Crossing shadow: the thread dives under its neighbours, and the valley where
    // another thread meets it (continuous: 1 on the valley line from both sides).
    float dive = sat(.5 - .5 * t.z);
    float tuck = 1. - sat((hb - h2) / (.6 * T0));
    o.occ = max(dive * dive, tuck);
    return o;
}

// Surface fibre direction of the visible yarn at this point, in the thread's own frame
// (x along the thread, y across it in the direction `across` grows, z up out of the
// cloth), pitch units, not normalised. Fibres of a spun yarn lie on the twist helix:
// on a line of constant ply phase (weave_detail: tw = plies (asin(u) / PI + along twist))
// the angle round the yarn changes by -PI twist per pitch along it, so the surface point
// moves across by w cos(theta) and down by t sin(theta) times that. w and t are the
// unpressed half width / half thickness of the spec (press and slub ignored). A straight
// yarn (twist 0) gives (1, 0, 0). Crimp and relief are not included: project the result
// onto the shading normal's tangent plane in world space.
vec3 weaveHelix(Weave w, WeaveSpec s) {
    float hw = .5 * s.width, ht = s.thick * hw;
    float u = clamp(w.across, -.999, .999), c = sqrt(1. - u * u);
    float k = -PI * s.twist;
    return vec3(1., hw * c * k, -ht * u * k);
}

// Surface of ONE given thread at uv, whether or not it is the visible one: column `index`
// of the warp (isWarp 1) or row `index` of the weft (isWarp 0). Same tube and yarn detail as
// weave() uses for it. Returns (height in pitch units, across u = offset / half width:
// |u| <= 1 on the yarn, beyond it the C1 flank). A thread that dives under a crossing one
// is simply lower there than weave().h, so something laid on this surface (fibres of the
// curve pass) is hidden by the crossing thread where the yarn really is hidden.
vec2 weaveThread(vec2 uv, float index, float isWarp, WeaveSpec s) {
    float T0 = .5 * s.thick * s.width;
    float hs = s.crimp * (T0 + .5 * s.clearance);
    vec2 kc = floor(uv - .5), fc = uv - .5 - kc;
    vec4 t; float rn, along;
    if (isWarp > .5) {
        rn = hash12(vec2(index, 7.13));
        vec2 a0 = weave_levels(index, kc.y, s), a1 = weave_levels(index, kc.y + 1., s);
        t = weave_tube(uv.x - index - .5, uv.y, fc.y, a0.x, a1.x, rn, hs, s);
        along = uv.y;
    } else {
        rn = hash12(vec2(13.7, index));
        vec2 b0 = weave_levels(kc.x, index, s), b1 = weave_levels(kc.x + 1., index, s);
        t = weave_tube(uv.y - index - .5, uv.x, fc.x, b0.y, b1.y, rn, hs, s);
        along = uv.x;
    }
    vec2 d = weave_detail(t.y, along, rn, s);
    return vec2(t.x + t.w * d.x, t.y);
}


// Denim inspection host. Distances in warp pitches.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
// Narkowicz ACES approximation.
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));}
// Tapered cotton ends. Each arc fits inside its cell even at maximum curl.
float lint(vec2 uv, float px){
    vec2 id=floor(uv);
    vec3 r=hash32(id+37.);
    vec2 q=rot2(r.x*TAU)*(fract(uv)-.5);
    float t=q.x/(.16+.26*r.y);
    float delta=q.y-(r.z-.5)*.42*(1.-t*t)-.033*sin(5.*t+r.y*6.);
    float width=.006+.009*r.x;
    return fibreCoverage(delta/px,width/px)*fallstep(.53,1.,abs(t))*r.y;
}
float selvedge(float y){
    return 15.+.14*sin(.4*y)+.22*sin(.21*y+1.)+.072*(vnoise(vec2(y*.9,3.))-.5);
}
float puncture(float k){
    return selvedge((k-.1)*8.3)-5.15+.18*fibreWave(k,4.);
}
vec3 inspectCloth(vec2 pixel){
    float a=TAU*fract(uTime/3.);
    vec2 screen=(pixel-.5*uResolution)/uResolution.y;
    vec2 p=rot2(-.205)*(screen*vec2(1.,1.32)/(1.-.48*screen.y));
    p=uCamMode==1?p*14.+vec2(9.,0.):p*41.;
    float edge=selvedge(p.y)-p.x;
    float row=p.y/8.3+.1;
    float seam=mix(puncture(floor(row)),puncture(floor(row)+1.),fract(row))-p.x;
    float endDist=8.3*abs(fract(row+.5)-.5);
    float needle=length(vec2(seam,endDist));
    float arch=smoothstep(.02,.73,endDist);
    float sx=seam+.035*sin(row*PI)*arch;
    float d=length(vec2(sx,.85*max(.54-endDist,0.)));
    float stitch=fallstep(.36,.44,d);
    float ridge=bell((edge-2.15)/2.15);
    float roll=1.35*sqrt(max(0.,1.-sq(max(0.,1.-edge/1.55))));
    float fold=.62*sin(.36*p.x+.17*p.y+.75*sin(.29*p.y))+.38*cos(.17*p.x-.26*p.y);
    float base=roll+.48*ridge+smoothstep(4.,9.,edge)*fold-.39*bell(seam/.85)-.38*bell(needle/.55);
    vec2 uv=vec2(15.-edge+.85*exp(-max(edge,0.)*3.),p.y*.77);
    uv.x+=.18*(vnoise(p*vec2(.7,.24))-.5)+.16*sin(p.y*.29+p.x*.34);
    uv.y+=.22*(vnoise(p*vec2(.18,.72)+8.)-.5)+.09*sin(p.x*.54);
    WeaveSpec s=weaveSpec();
    s.up=3.; s.step=-1.; s.balance=.83; s.thick=.47; s.width=.975;
    s.press=.065;s.slub=.105;s.twist=-.21;s.plies=3.;s.plyDepth=.031;s.fuzz=.04;
    Weave w=weave(uv,s);
    float hel=w.twist+3.*w.id+.12*fibreWave(w.along*2.,w.id*90.);
    float strand=vnoise(vec2(hel*8.,w.along*2.));
    float hair=vnoise(vec2(hel*17.,w.along*4.));
    float cotton=(strand-.5)*.86+(hair-.5)*.74;
    float thread=asin(clamp(sx/.385,-1.,1.))/PI+p.y*.42+.024*fibreWave(p.y*1.4,7.);
    float floss=.02*sin(3.*TAU*thread)+.013*vnoise(vec2(thread*40.,p.y*3.));
    float height=base+mix(.83*w.h+.01*cotton,.48+.33*sqrt(max(0.,1.-sq(d/.4)))-.205*(1.-arch)+floss,stitch);
    vec3 pos=vec3(p,height);
    vec3 N=normalize(cross(dFdx(pos),dFdy(pos)));
    vec3 L=vec3(.94*cos(a),.84*sin(a)+.28,.81+.21*sin(a));
    if(uLightMode==2)L=vec3(-1.,.25,.23);
    if(uLightMode==3)L=vec3(.35,1.,.15);
    L=normalize(L);
    vec3 V=normalize(vec3(-.2,-.58,1.));
    float spot=bell((p.x-14.*cos(a)+.36*p.y)/17.);
    float wear=fbm(p*.16+7.)+.59*ridge+.1*fold;
    float fade=sat(.4*wear+.33*w.id+.27*strand+.13*hair-.37);
    vec3 denim=mix(vec3(.007,.022,.052),vec3(.135,.273,.384),fade*fade);
    vec3 yarn=mix(vec3(.35,.34,.3)*(.5+.46*strand)*(.35+.65*bell(w.across*1.85)),denim,w.warp);
    yarn*=max(.15,1.+1.18*cotton);
    yarn=mix(yarn,vec3(.56,.213,.039)*(.85+11.*floss+.45*(vnoise(vec2(thread*25.,p.y*4.))-.5)),stitch);
    float occl=mix((1.-.72*w.occ)*smoothstep(-.32,.51,w.h)*.87+.13,1.,stitch);
    occl*=1.-.86*bell(needle/.57);
    occl*=1.-.58*bell(d/.64)*(1.-stitch);
    float stitchShadow=bell((sx-.43*L.x)/.54)*arch*(1.-stitch);
    occl*=1.-.67*stitchShadow;
    vec3 T=weaveHelix(w,s);
    T=normalize(mix(T,T.yxz,w.warp));
    T=normalize(mix(T,vec3(.48,1.,0.),stitch));
    vec3 H=normalize(V+L);
    float gloss=bell(dot(H,T)/.33)*sat(dot(N,H));
    float nl=sat((dot(N,L)+.14)/1.14);
    vec3 col=yarn*(vec3(.18,.22,.29)+vec3(1.,.927,.81)*nl*(.49+1.12*spot));
    col+=vec3(.044,.052,.062)*gloss*nl*(.42+spot);
    col*=occl;
    vec2 wood=rot2(.42)*p;
    float cut=wood.y+.72*fbm(wood*.16)+.41*sin(.21*wood.x);
    float grain=.6*fbm(vec2(.23*wood.x,cut*1.6))+.27*vnoise(vec2(wood.x,cut*13.))+.13*vnoise(wood*13.);
    grain-=.18*bell((fract(cut*1.7)-.5)*6.);
    float dist=max(-edge,0.);
    float shadow=smoothstep(.0,1.,dist/(.8+4.*max(-L.x,0.)));
    vec3 desk=vec3(.21,.131,.081)*(.39+grain)*(.17+(.32+.48*spot)*shadow)*(.34+.66*smoothstep(0.,.75,dist));
    col=mix(desk,col,smoothstep(-.045,.045,edge+.038*(hair-.5)));
    float px=max(.001,length(dFdx(p)));
    float fly=lint(p*.78,px*.78)+lint(p*.54+5.,px*.54)+lint(p*1.36+8.,px*1.36);
    col+=fly*vec3(.093,.116,.146)*smoothstep(-.22,.25,edge)*(.48+spot)*(1.-.8*stitch);
    return film(col*(1.-.45*dot(screen,screen))+.0015);
}
void main(){
    vec3 c=.5*(inspectCloth(gl_FragCoord.xy+vec2(.25,.18))+inspectCloth(gl_FragCoord.xy-vec2(.25,.18)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
