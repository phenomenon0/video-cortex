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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-20-wrinkle
// 20 wrinkle — compression folds in thin cloth (satin, silk, sheeting).
//
// Process. Cloth resists stretch but not bending, so compression buckles it into
// folds. A fold is a long ridge; neighbouring folds never cross (the sheet would have
// to pass through itself), they run side by side and, where the fold spacing changes,
// two folds merge into one in a Y-junction. Fold height is bounded by fold spacing:
// a sheet lying on a table cannot be steeper than its folds are wide.
//
// Model. All folds are the level sets of ONE smooth phase field psi (crests on
// integer psi, in the no-split case), so they cannot cross:
//   * a uniform family across the compression direction `dir`:  dot(p, dir) / wavelength
//   * each gather point adds a source  Q * angle / TAU  (Q = folds leaving it, an
//     integer, so psi wraps continuously around the point); within `reach` of the
//     point the uniform family fades out, so its folds radiate in every direction;
//   * meander / zigzag are a smooth domain warp with |grad| < 1 (one-to-one), so they
//     bend folds but cannot create loops or new fold ends.
// The coarse spacing is Lambda = 1 / |grad psi|. Inside each coarse cell the profile
// holds one crest (a = 0) or two twin crests at +-a (a = 1/4: evenly spaced, the
// spacing halves). a varies smoothly in space, so a crest splits / merges in a
// Y-junction with no phase jump. Around a gather the twins sit where the fan is tight
// (Lambda < ~.35..1.1 wavelengths, jittered per place): many fine folds near the
// point merge pairwise outward, so the fold count halves. Profile per cell,
// v = |u| (u = phase offset -.5...5):
//
//      p   1 |     __            __              outer side: .5 + .5 cos(pi (v-a)/(.5-a))
//          |    /    \  ____  /    \            inner side: 1 - D (1 - cos(pi (a-v)/a)) / 2
//        0 |___/      \/    \/      \___        D = a^2 / (.5-a)^2: full-depth valley at a = 1/4,
//            -.5     -a  0   a      .5          no valley at a = 0, curvature equal on both sides
//
// p has zero slope on every crest and valley and at the cell edges, so the field is C1
// (C2 at crests) everywhere, whatever a does from one cell to the next. Valleys sit at
// height 0 and crests at A, so the amplitude A may also vary freely:
//   A = ridge * Le * fade(Le) * envelope * strength noise,  Le = Lambda (1 - 2a)
// proportional to the actual fold spacing Le (twins are half as tall as the fold they
// merge into), so the slope is bounded (a height field cannot fold through itself, and
// a fold gets wider rather than steeper); it is zero at a gather point (Lambda ~ r,
// envelope rising from 0) where the cloth is held compact, peaks a little way out and
// decays with `reach`. Where the spacing grows very wide (> 2 wavelengths) the folds
// fade instead of rising into broad lumps.
//
// Topology note. A gather in a uniform field must leave a saddle of psi somewhere
// (Poincare-Hopf), on the side the uniform folds come from: there the spacing is
// unbounded, the folds fade and the area reads as a smooth lens with folds wrapping
// around it. Keep compression 0 near a dominant gather (as the demo does) or keep that
// side out of frame.
//
// v3 changes. v2 built one phase field per family (with floor(log2 r) levels for the
// radiating ones), blended the families' heights and pinched valleys into V creases:
// ridges of different families crossed and doubled ("ghost edges"), levels switched
// into terraces, the gather collapsed into a pit of folded-in ridges. Now one phase
// field, a C1 profile and spacing-proportional amplitude. Field meanings changed:
//   ridge    fold height / actual fold spacing (was ridge half width / wavelength)
//   sharp    valley tightness: 0 sinusoidal, 1 valley twice as curved as the crest
//            (never a zero-radius crease; crests get correspondingly broader)
//   meander  domain-warp wander, wavelengths (was a phase offset)
//   branch   noise-placed twinning (Y-junction pairs) of the parallel family
//   gather   .w is rounded to an integer fold count (needed for a continuous wrap)
//   reach    also the radius over which a gather replaces the uniform family
//   zigzag   short-scale domain-warp wander, wavelengths (was interference buckling
//            between families, which no longer exist separately)
//   crease   shallow puckers across the folds, fraction of the local fold height;
//            smooth troughs, no knife edges (they do not read at the demo's scale)
// Appended: spec `knot` (height of the compact bunch at each gather point, in
// wavelengths); function wrinkleSlope(spec) (bound on |grad h|).
//
// Spec (uv units; supported extremes):
//   dir          compression direction of the parallel family (normalised; zero vector ok)
//   compression  strength of the parallel family (0 = off)                   0..1
//   wavelength   parallel fold spacing (uv, > 0 required)                    .5..2
//   ridge        fold height / fold spacing, 0 = flat                        0...6
//   sharp        valley tightness                                            0..1
//   meander      lateral wander, wavelengths (0 = straight)                  0...4
//   branch       Y-junction twinning of the parallel family (0 = none)       0..1
//   gather[3]    xy = gather point, z = strength (0 = off), w = folds leaving it
//                (rounded; >= 1 when z > 0; below ~8 the pairwise merges sit
//                close to the point and look like hooks)                     8..16
//   reach        decay radius of gather compression (uv, > 0 required)       .5..6
//   zigzag       short-scale wander, wavelengths (0 = off)                   0...1
//                (keep 1.1 meander + 2.3 zigzag < 1: the warp must stay one-to-one)
//   crease       puckers across the folds, fraction of fold height (0 = off) 0...5
//   creaseScale  pucker spacing / wavelength (> 0 required when crease > 0)  .2..2
//   knot         bunch height at a gather point, wavelengths (0 = none)      0...4
//   weave        satin thread relief (a pillow per float), wavelengths (0 = off;
//                adds 4.5 weave * wavelength * threads to the slope bound)  0...002
//   threads      threads per uv (0 = no thread pattern; masks then constant) 50..400
//
// Result:
//   h            height in uv units, >= 0 (valleys on the base plane)
//   grad         d h / d uv of the fold layer (amplitude and split variation ignored)
//   crease       0..1 valley mask: 1 at the bottom of a valley, weighted by the local
//                fold height (a stable function of the geometry: no ids)
//   compression  0..1 local compression (fold envelope)
//   foldDir      unit direction along the folds (perpendicular to grad psi)
//   thread       0..1 satin thread profile; warp 1 where a warp float faces up
//
// Marching: |grad h| <= wrinkleSlope(spec); for a world height h(p.xz * UV) / UV return
// (y - h) / sqrt(1 + slope^2) at STEP_SCALE .8. Demo spec: slope 3.8 (true max ~2).
// Cost: 6 noised (warp), 3 vnoise (envelope, twins, strength), 1 atan + 1 log + 1 exp
// per active gather, crease 2 vnoise. No loops beyond the 3 gather slots.
//
// Fibre revision (lib 00_fibre). Appended function, nothing existing changed:
//   satinFloat(t, repeat, step)   float structure of a satin face for shading (which
//                                 thread faces up, position along its float, across it)
// The satin scene (scenes/20_wrinkle.glsl) lights the face with fibre lobes (STUDY_OPTICS)
// around the warp direction the sheet carries through the wrinkles (the height field's
// own d/dz): narrow R (beta .075, x1.5 for the packed float layer), TRT coloured by the
// dye, a body (multiple-scattering) term, and on flanks facing away from the light the
// light transmitted through the thin shell and the hollow of the fold (TT). Where floats
// resolve (>= ~2-5 px) each float bows, filament bundles lie slightly off axis and the
// interlacing points dimple; where they do not, those tilts widen the lobe instead (beta
// .075 -> .085): the structure is band-limited, never aliased streaks.
// Fibre kinds: 0 very sparse broken filaments lying along the floats (~140 per 10 cm
// square, 12 um), 1 a few filaments escaping the hem bead; both fade out where they are
// under ~.1 px wide, so they only show in close / macro views (by design: filament satin
// hardly sheds). Approximations: analytic lobes, the transmission walk counts sheet layers
// by path length (no scattering inside the hollow). Fallback (FIBRE_PASS 0): identical
// shading, no filaments.

struct WrinkleSpec {
    vec2  dir;
    float compression, wavelength, ridge, sharp, meander, branch;
    vec4  gather[3];
    float reach, zigzag, crease, creaseScale, weave, threads;
    float knot;
    float secondary, swirl;
};

WrinkleSpec wrinkleSpec() {
    WrinkleSpec s;
    s.dir = vec2(1, 0); s.compression = .6; s.wavelength = 1.; s.ridge = .35; s.sharp = .5;
    s.meander = .3; s.branch = .3;
    s.gather[0] = vec4(0); s.gather[1] = vec4(0); s.gather[2] = vec4(0);
    s.reach = 3.; s.zigzag = .05; s.crease = 0.; s.creaseScale = .6; s.weave = 0.; s.threads = 160.;
    s.knot = .2;
    s.secondary = 0.; s.swirl = 0.;
    return s;
}

struct Wrinkle { float h; vec2 grad; float crease, compression; vec2 foldDir; float thread, warp; };

// Cell profile. u = phase offset from the cell centre (-.5...5), a = twin offset 0..1/4.
// Returns (p 0..1, dp/du).
vec2 wrinkle_profile(float u, float a) {
    float v = abs(u), sg = u < 0. ? -1. : 1.;
    if (v >= a) {
        float k = PI / (.5 - a), x = (v - a) * k;
        return vec2(.5 + .5 * cos(x), -.5 * k * sin(x) * sg);
    }
    float D = a * a / ((.5 - a) * (.5 - a)), k = PI / max(a, 1e-6), x = (a - v) * k;
    return vec2(1. - .5 * D * (1. - cos(x)), .5 * D * k * sin(x) * sg);
}

// Bound on |grad h| (uv units). Amplitude = ridge * actual fold spacing (<= 1.45 x with
// the strength noise) and the profile slope is <= pi per actual fold, the sharpening
// multiplies its peak by <= (1 + .3 sharp). The rest covers amplitude and split
// variation: the spacing around a gather grows as TAU r / Q, a mixed field (parallel
// family + gather) has saddles where the spacing changes fast; the knot is a gaussian
// of height `knot`. Measured with tests/20_wrinkle__slope.glsl, true max / bound:
// scene spec 2.0 / 3.8, 3 folds 4.3 / 4.7, + compression .6 4.3 / 5.5, parallel family
// only (branch 1) 1.9 / 3.1, everything high (ridge .6, sharp 1, crease .5, knot .4,
// gather 3, compression .6) 6.8 / 10.5.
float wrinkleSlope(WrinkleSpec s) {
    float qmin = 1e3, gat = 0.;
    for (int k = 0; k < 3; k++) if (s.gather[k].z > 0.) {
        qmin = min(qmin, max(floor(s.gather[k].w + .5), 1.));
        gat = 1.;
    }
    float mixed = s.compression > 0. ? 5.5 * gat : 0.;
    // The secondary buckles sit in the main valleys and the knot where the main folds are
    // flat, so their slopes do not add in full (weights checked with the probe).
    return s.ridge * (1.45 * PI * (1. + .5 * s.sharp) + 2. + 1.45 * TAU / qmin + mixed + 1.5 * s.secondary)
         * (1. + .5 * s.crease) + 1.2 * s.knot + 1.42 * PI * s.weave * s.wavelength * s.threads;
}

Wrinkle wrinkle(vec2 p, WrinkleSpec s) {
    float lambda = s.wavelength;
    vec2 dir = dot(s.dir, s.dir) > 0. ? normalize(s.dir) : vec2(1, 0);

    // ---- meander / zigzag: a smooth domain warp x = p + o(p). With |grad o| < 1 the
    // warp is one-to-one, so it bends folds without creating new fold ends or loops
    // (adding noise to psi instead makes closed rings wherever it beats grad psi).
    float invL = 1. / lambda;
    vec2 ow = vec2(0), jx = vec2(0), jy = vec2(0);
    if (s.meander != 0.) {
        vec2 p1 = p * (.3 * invL);
        vec3 m1 = noised(p1), m1b = noised(p1 + 17.3);
        ow += lambda * s.meander * (2. * vec2(m1.x, m1b.x) - 1.);
        jx += (2. * .3) * s.meander * m1.yz;
        jy += (2. * .3) * s.meander * m1b.yz;
    }
    if (s.zigzag != 0.) {
        vec2 p2 = p * (.6 * invL);
        vec3 m2 = noised(p2 + 5.7), m2b = noised(p2 + 31.1);
        ow += lambda * s.zigzag * (2. * vec2(m2.x, m2b.x) - 1.);
        jx += (2. * .6) * s.zigzag * m2.yz;
        jy += (2. * .6) * s.zigzag * m2b.yz;
    }
    // The warp fades to 0 at each gather point (radius ~1.2 wavelengths) so the gather
    // (and anything a scene pins there) stays exactly at gather.xy.
    float inv144 = 1. / (1.44 * lambda * lambda);
    float wf = 1.; vec2 gwf = vec2(0);
    for (int k = 0; k < 3; k++) {
        vec4 G = s.gather[k];
        if (G.z <= 0.) continue;
        vec2 r = p - G.xy;
        float e = sat(G.z) * exp(-dot(r, r) * inv144);
        wf -= e; gwf += (e * 2. * inv144) * r;
    }
    if (wf < 0.) { wf = 0.; gwf = vec2(0); }
    jx = wf * jx + ow.x * gwf; jy = wf * jy + ow.y * gwf;
    vec2 x = p + wf * ow;

    // ---- one phase field: uniform family + sources. Around a gather point the uniform
    // family fades (weight f, gaussian of radius `reach`) so its folds radiate in every
    // direction; the uniform term is taken about the gather point so the fade stays a
    // bounded, smooth change of psi.
    float on = s.compression > 0. ? 1. : 0.;
    vec2 perp = vec2(dir.y, -dir.x);
    float psi = on * dot(x, dir) * invL;
    float phi = on * dot(x, perp) * invL;               // conjugate: runs along the folds
    vec2 g = (on * invL) * dir;
    float env = s.compression > 0. ? s.compression * (.6 + .8 * vnoise(p * (.11 * invL) + 2.1)) : 0.;
    float invReach = 1. / s.reach, invReach2 = invReach * invReach;
    float inv18 = 1. / (.18 * lambda * lambda), inv12 = 1. / (1.2 * lambda);
    float knot = 0., secW = 0.;
    for (int k = 0; k < 3; k++) {
        vec4 G = s.gather[k];
        if (G.z <= 0.) continue;
        vec2 r = x - G.xy;
        float r2 = max(dot(r, r), 1e-8), rl = sqrt(r2), invRl = 1. / rl;
        float Q = max(floor(G.w + .5), 1.), qTau = Q * (1. / TAU);
        float gz = sat(G.z);
        psi += qTau * atan(r.y, r.x);
        phi += qTau * log(rl);
        g += (qTau / r2) * vec2(-r.y, r.x);
        // swirl: psi += swirl ln(r / (r + wavelength)) turns the folds into spirals that
        // leave the knot tangentially and straighten to radial a wavelength out
        float sw = s.swirl * gz;
        if (sw != 0.) {
            psi += sw * log(rl / (rl + lambda));
            g += (sw * (invRl - 1. / (rl + lambda)) * invRl) * r;
        }
        if (on > 0.) {
            float f = gz * exp(-r2 * invReach2);
            float ux = dot(r, dir) * invL;
            psi -= f * ux;
            phi -= f * dot(r, perp) * invL;
            g -= f * (dir * invL - (2. * ux * invReach2) * r);
        }
        // compression around the point: held compact at the point, peaks, decays with reach
        float rise = smoothstep(0., .8 * lambda, rl);
        env += G.z * rise * exp(-rl * invReach);
        knot += gz * exp(-r2 * inv18);
        if (s.secondary > 0.) secW += gz * exp(-rl * inv12) * smoothstep(.2 * lambda, .7 * lambda, rl);
    }
    g += g.x * jx + g.y * jy;                              // chain rule through the warp
    float gl = length(g);
    float Lam = 1. / max(gl, 1e-4);                        // coarse fold spacing
    env = sat(env);
    // ---- twins: fine folds where the coarse spacing is small: around a gather they
    // merge outward, each pair at its own radius (jit varies slowly, so a Y-junction is
    // long). Noise-placed twins (`branch`) for the parallel family: a patch of twins is
    // a split followed by a merge (an elongated eye), so keep branch low near gathers.
    // (Splitting again where a fan grows wide was tried: merge-then-split within one
    // wavelength of radius makes hooked loops, so wide fans fade out instead.)
    float jit = .5 + vnoise(x * (.3 * invL) + 4.4);
    float near = 1. - smoothstep(.35 * lambda, 1.1 * lambda, Lam * jit);
    float br = (s.branch > 0. && near < 1.) ? s.branch * smoothstep(.45, .75, vnoise(x * (.22 * invL) + 9.1)) : 0.;
    float a = .25 * sat(near + br);
    // ---- profile and amplitude
    float u = fract(psi + .5) - .5;
    vec2 pr = wrinkle_profile(u, a);
    // sharpen: q = p + k p (1 - p)^2, k = 2 sharp: q'(0) = 1 + k (valley curvature x(1 + k),
    // tight but finite), q'(1) = 1 (crest unchanged, still round), monotone, C1
    float kq = 2. * s.sharp, om = 1. - pr.x;
    float q = pr.x + kq * pr.x * om * om;
    float dq = (1. + kq * om * (1. - 3. * pr.x)) * pr.y;
    // Amplitude ~ the actual fold spacing Lam (1 - 2a) (twins are half as tall as the fold
    // they merge into: self-similar folds, bounded slope). It fades where the spacing
    // grows very wide (stagnation zones between families) instead of rising into a
    // broad lump. Fold-to-fold strength varies (noise at about the fold spacing).
    float Le = Lam * (1. - 2. * a);
    float A = s.ridge * Le * fallstep(2. * lambda, 4. * lambda, Le) * env
            * (.55 + .9 * vnoise(x * .5 / lambda + 7.7));

    Wrinkle o;
    o.h = A * q;
    o.grad = A * dq * g;
    // valley mask, weighted by how deep the local folds actually are (0 on a flat sheet)
    o.crease = (1. - smoothstep(0., .35, q)) * sat(A / (.08 * lambda));
    o.compression = env;
    vec2 n = g / max(gl, 1e-6);
    o.foldDir = gl > 1e-6 ? vec2(-n.y, n.x) : vec2(-dir.y, dir.x);

    // ---- bunch at each gather point: a low round knot of gathered cloth
    o.h += s.knot * lambda * knot;

    // ---- secondary buckles: a small fold lying in each main valley near a gather,
    // dying out within ~a wavelength (a C1 bump of half width .2 cell)
    if (s.secondary > 0. && secW > 0.) {
        float v2 = abs(fract(psi) - .5) * 5.;
        if (v2 < 1.) {
            float t2 = 1. - v2 * v2;
            float A2 = s.secondary * .35 * s.ridge * min(Lam, 2. * lambda) * sat(secW)
                     * (.4 + 1.2 * vnoise(x * (.9 * invL) + 2.9));
            o.h += A2 * t2 * t2;
        }
    }

    // ---- puckers across the folds: shallow smooth troughs, sparse, in the fold height
    if (s.crease > 0. && A > 0. && q > 0. && q < 1.) {
        float cs = s.creaseScale * lambda, invCs = 1. / cs;
        float dash = smoothstep(.55, .85, vnoise(p * (.35 * invCs) + 3.1));
        if (dash > 0.) {
            float along = phi * lambda;
            float tr = .5 + .5 * cos(TAU * (along * invCs + .6 * vnoise(p * (.5 * invCs))));
            o.h -= s.crease * A * q * (1. - q) * 2. * tr * tr * dash;
        }
    }

    // ---- satin weave on the cloth's own axes (warp along uv.y): 4/1 satin, step 2.
    // Masks (`warp`, `thread`) switch per thread cell, as weave does; the relief is a
    // pillow per float, zero on every cell edge, so the height stays continuous.
    vec2 tq = p * s.threads;
    vec2 ti = floor(tq), tf = fract(tq);
    o.warp = mod(ti.y - 2. * ti.x, 5.) < .5 ? 0. : 1.;
    float across = o.warp > .5 ? tf.x : tf.y;
    o.thread = sqrt(max(1. - (2. * across - 1.) * (2. * across - 1.), 0.));
    if (s.weave > 0.) o.h += s.weave * lambda * sin(PI * tf.x) * sin(PI * tf.y);
    return o;
}

// Satin float structure for shading (no relief): warp threads one per unit of t.x, weft
// one per unit of t.y; warp i passes under weft j where mod(j - step i, repeat) == 0 and
// floats over the other repeat - 1 wefts (5-end satin: repeat 5, step 2; the interlacing
// points scatter so no twill line forms). Returns
//   x  1 where a warp float faces up, 0 on the weft interlacing point
//   y  position along the float 0..1 (interlacing to interlacing; on the interlacing cell,
//      position across that short weft float)
//   z  across the visible thread -1..1
//   w  thread id 0..1 (per warp, or per weft on an interlacing cell)
// Each warp float bows up a little between its interlacings, so its filaments tilt by
// ~ +-bow along it (scene side: T += n * bow * cos(PI y)).
vec4 satinFloat(vec2 t, float repeat, float step_) {
    vec2 c = floor(t), f = t - c;
    float k = mod(c.y - step_ * c.x, repeat);
    if (k < .5) return vec4(0., f.x, 2. * f.y - 1., hash12(vec2(13.7, c.y)));
    return vec4(1., (k - 1. + f.y) / (repeat - 1.), 2. * f.x - 1., hash12(vec2(c.x, 7.13)));
}


// Gathered duchesse satin. Table is z=0, button centred on the origin.
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float phase;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hem(vec2 p){return p.y+2.97-.315*p.x+.084*sin(2.3*p.x);}
float roll(float d,float w,float skew){
    float a=d/w; return bell(a-skew*(sqrt(a*a+.68)-.8246));
}
float sheet(vec2 p){
    float x=p.x,y=p.y,r=length(p);
    float lift=sin(phase-2.45*r+.6*x)*smoothstep(.36,2.1,r);
    float a=sqrt(x*x+.0025),b=sqrt(y*y+.0025);
    float u=y-.063*sin(3.1*x+.7*y)+.078*sin(1.8*y+x);
    y+=.11*sin(2.4*x+.74*y)*smoothstep(.11,1.,r);
    x+=.09*sin(2.7*y-x)*smoothstep(.15,1.35,r);
    float left=smoothstep(-.04,.31,-x),right=smoothstep(-.04,.28,x);
    float h=left*(
       .63*roll(u-.42*a+.088*a*a,.083+.19*a,.54)
      +.25*roll(y+.55*a+.09*sin(2.8*a),.075+.16*a,-.36)
      +.26*roll(y-1.29*a+.13*a*a,.054+.23*a,-.18)*bell((a-.65)/1.44)
      +.12*roll(y+.2*a,.038+.076*a,.22)*bell(a/.84));
    h+=right*(
       .77*roll(y-.91*x+.124*x*x-.067*sin(3.*x),.072+.24*a,-.51)
      +.48*roll(u+.16*x+.062*x*x,.06+.185*a,-.56)
      +.16*roll(y-.25*x-.05*sin(5.*x),.041+.079*a,.43)*bell(a/1.22));
    h+=smoothstep(0.,.44,-y)*(
       .58*roll(x-.74*b+.115*b*b+.1*sin(2.54*b),.084+.192*b,.43)
      +.235*roll(x+.41*b+.19*sin(1.65*b),.064+.172*b,-.39)
      +.102*roll(x+.04*b,.058+.1*b,.4)*bell(b/1.3));
    h+=smoothstep(0.,.56,y)*.31*roll(x+.23*b-.09*sin(2.*b),.11+.26*b,.42);
    h+=.29*roll(y-1.73-.5*x+.15*x*x,.42,.41)*bell((x-2.4)/1.72);
    h+=.21*roll(y+1.93+.34*x-.04*x*x,.32,-.34)*bell((x+2.1)/1.36);
    h+=.148*roll(y+.44*x-.035*sin(8.*x),.029+.036*a,.36)*bell((x-.46)/.45);
    h+=.135*roll(x-.39*y-.052*sin(6.*y),.032+.071*b,-.48)*bell((y-.56)/.6);
    h+=.124*roll(x+.89*y-.052*sin(5.*y),.028+.083*b,-.28)*bell((y+.53)/.52);
    // Short buckles where extra width is trapped under the bezel.
    h+=.083*roll(y-.092*x-.016*sin(15.*x),.024+.042*a,-.29)*bell((x-.33)/.28);
    h+=.105*roll(y+.91*x+.03*sin(8.*x),.027+.07*a,.39)*bell((x-.29)/.26);
    h+=.089*roll(y-.27*x,.018+.052*a,-.32)*bell((x+.35)/.34);
    h+=.128*roll(x-.34*y+.024*sin(14.*y),.019+.064*b,.46)*bell((y+.36)/.38);
    // Loose return approaching the front edge and a tucked lip above it.
    h+=.311*roll(x+.92*y+.071*y*y+.084*sin(3.4*y),.08+.077*b,-.59)*bell((y+2.23)/1.24);
    h+=.17*roll(y+.38*x+.33*sin(1.1*x),.07+.077*a,-.61)*bell((x-2.7)/1.13);
    h*=1.+.056*sin(5.1*x+1.07*y)*sin(3.55*y+.8*x)+.032*sin(6.6*y+3.8*x);
    float edge=hem(p);
    float raised=(1.-bell(max(r-.154,0.)/.15))*h*(.43+.57*smoothstep(.16,1.94,r));
    float support=smoothstep(.3,1.8,r)*(.07+.143*fallstep(.0,.86,edge));
    float freeHeight=max(0.,raised-.63*support);
    float loft=freeHeight*freeHeight/(.077+freeHeight)*(1.+.106*lift);
    float stitch=bell((edge-.089)/.018);
    float turned=.010*bell((edge-.021)/.021)+.004*fallstep(.072,.102,edge);
    return .019+loft+smoothstep(0.,.021,edge)*max(0.,turned-.0024*stitch*sq(cos(PI*p.x*15.)));
}
float surface(vec2 p){
    float r=length(p);
    if(r<.161)return .029+.079*sqrt(max(0.,1.-sq(r/.161)));
    return hem(p)<0.?0.:sheet(p);
}
float shade(vec3 p,vec3 l){
    float vis=1.;
    for(int i=0;i<18;i++){
        float t=.017*pow(1.305,float(i));
        vec3 q=p+l*t;
        vis=min(vis,smoothstep(-.34,.38,(q.z+.002-surface(q.xy))/t));
    }
    return vis;
}
vec3 silk(vec3 n,vec3 v,vec3 l,vec3 t,vec3 dye){
    vec3 h=normalize(l+v);
    float nl=sat(dot(n,l)),nv=sat(dot(n,v));
    float along=dot(t,h), across=dot(cross(n,t),h);
    float s=.74*exp(-sq(along/.205)-sq(across/.54))
             +.26*exp(-sq(along/.115)-sq(across/.72));
    float b=exp(-sq(along/.36)-sq(across/.62));
    return dye*(.38*nl+.035+.72*b*nl)+
        vec3(1.,.694,.62)*s*(.258+.22*sq(1.-nv))*sqrt(nl)
        +dye*.24*sq(1.-nv);
}
// Distribute extra textile length across the principal fold flanks.
// Evaluated in the undeformed sheet domain, independent of the lift.
vec2 laid(vec2 p){
    float x=p.x,y=p.y,a=sqrt(x*x+.014),b=sqrt(y*y+.014);
    vec2 q=p*(1.+.28/sqrt(1.+6.*dot(p,p)));
    q.y+=.13*tanh((y-.68*a+.105*x*x)/(.145+.25*a));
    q.y+=.104*tanh((y+.22*a+.044*x*x)/(.135+.19*a));
    q.x+=.098*tanh((x+.65*y+.085*y*y)/(.105+.21*b));
    q+=.023*sin(p.yx*3.+p*.84);
    return rot2(.13)*q*vec2(135.,106.);
}
vec3 sampleCloth(vec2 uv,float pixel){
    vec3 v=normalize(vec3(0,-.81,1));
    vec2 a=uv*vec2(1.,1./v.z);
    float z=1.1136;
    for(int j=0;j<59;j++){
        if(z<=surface(a-vec2(0,.81*z)))break;
        z-=.0192;
    }
    float lo=max(z,0.),hi=lo+.0192;
    for(int j=0;j<11;j++){
        float m=.5*(lo+hi);
        if(m>surface(a-vec2(0,.81*m)))hi=m;else lo=m;
    }
    vec3 p=vec3(a-vec2(0,.81*lo),lo);
    // At an open edge a ray may pass below the cloth and hit the table.
    bool floorHit=lo<.001 || (hem(p.xy)<.001 && p.z<sheet(p.xy)-.019);
    if(floorHit)p=vec3(a,0.);
    vec2 e=vec2(.0013,0);
    vec2 g=vec2(surface(p.xy+e.xy)-surface(p.xy-e.xy),surface(p.xy+e.yx)-surface(p.xy-e.yx))/(2.*e.x);
    vec3 n=normalize(vec3(-g,1));

    vec3 lamp=vec3(-4.3,4.1,5.6);
    if(uLightMode==2)lamp=vec3(-6,1,1.25);
    if(uLightMode==3)lamp=vec3(2,6,1.8);
    vec3 l=normalize(lamp-p), fill=normalize(vec3(4.,1.,2.7)-.45*p);
    float sh=floorHit?1.:shade(p,l),r=length(p.xy);
    vec3 c;
    if(floorHit){
        // Intersect each light ray with the curved hem, then test the
        // cloth behind it. Average the extended source across the edge.
        float gap=-hem(a);
        float lit=0.;
        for(int j=-5;j<=5;j++){
            float offset=float(j)*.064;
            vec3 ray=normalize(l+vec3(offset,.27*offset,0.));
            float slope=max(ray.y-.315*ray.x,.12);
            float t=max(0.,gap/slope);
            for(int k=0;k<4;k++)t=max(0.,t-hem(a+ray.xy*t)/slope);
            float vis=1.;
            for(int k=0;k<9;k++){
                float travel=t+.022*float(k*k);
                float dz=travel*ray.z-sheet(a+ray.xy*travel);
                float blur=.018+.23*travel;
                vis=min(vis,smoothstep(-blur,blur,dz));
            }
            lit+=vis;
        }
        sh=lit/11.;
        float grain=vnoise(p.xy*220.)+.45*vnoise(p.xy*39.);
        c=vec3(.068,.053,.046)*(.6+.5*grain)*(.156+.82*sh)*(.25+.75*smoothstep(.0,.14,gap+.48*(sheet(a)-.019)));
    } else if(r<.161){
        if(r>.1595)n=normalize(vec3(p.xy,.021));
        vec3 refl=reflect(-v,n);
        float theta=atan(p.y,p.x+1.e-7);
        float rim=.64*bell((r-.142)/.003)-.35*bell((r-.133)/.002);
        float cut=.5+.5*cos(76.*theta);
        float card=bell((refl.y-.44)/.23)+.64*bell((refl.x+.71)/.19)
                  +1.7*bell(length(refl-l)/.28)+.42*bell((refl.y+.49)/.065);
        float polish=vnoise(p.xy*420.);
        c=vec3(.51,.267,.097)*(.092+card)*(.83+.29*polish+rim)
          *(.52+.48*smoothstep(.151,.157,r)+cut*bell((r-.147)/.006));
        if(r<.132){
            float stone=fbm(35.*p.xy+1.6*vnoise(29.*p.xy));
            c=vec3(.032,.008,.011)*(.49+stone*stone*1.87)
                +vec3(.83,.81,.86)*(.062*card+.36*bell(length(refl-l)/.16)
                +.14*bell((refl.y-.56)/.057)*bell((refl.x+.21)/.43));
            c*=.39+.61*fallstep(.126,.133,r);
        }
    } else {
        vec2 yarn=laid(p.xy);
        vec2 tx=(laid(p.xy+e.xy)-laid(p.xy-e.xy))/(2.*e.x);
        vec2 ty=(laid(p.xy+e.yx)-laid(p.xy-e.yx))/(2.*e.x);
        vec2 dw=vec2(-ty.x,tx.x),df=vec2(ty.y,-tx.y);
        vec3 warp=normalize(vec3(dw,dot(dw,g)));
        vec3 weft=normalize(vec3(df,dot(df,g)));
        vec2 span=pixel*sqrt(tx*tx+sq(1.29/max(.19,1.+.81*g.y))*(ty*ty+.66*g.x*g.x*ty*ty));
        float res=fallstep(.25,.89,max(span.x,span.y));
        yarn+=.051*vec2(vnoise(yarn*vec2(.9,.12)),vnoise(yarn*vec2(.14,.8)));
        vec4 f=satinFloat(yarn,5.,2.);
        // The short exposed pick tapers as the neighboring warp ends cover it.
        vec2 local=2.*fract(yarn)-1.;
        float binding=(1.-f.x)*fallstep(.28,1.13,length(local*vec2(.68,1.14)));
        float endBend=1.-smoothstep(.0,.18,min(f.y,1.-f.y));
        float bow=cos(PI*f.y)*mix(.13,.063,f.x);
        vec3 t=mix(weft,warp,f.x);
        t=normalize(t+n*bow+cross(n,t)*(.034*sin(5.*f.y+TAU*f.w)+.046*f.z));
        float shelter=0.;
        for(int k=0;k<6;k++){
            float angle=TAU*float(k)/6.;
            vec2 dir=vec2(cos(angle),sin(angle));
            float horizon=max((sheet(p.xy+.115*dir)-p.z)/.115,(sheet(p.xy+.43*dir)-p.z)/.43);
            shelter+=sat((horizon-dot(dir,g))*.63*n.z);
        }
        float ao=(.14+.86*smoothstep(.156,.248,r))*exp(-.33*shelter);
        float bath=vnoise(yarn*vec2(.033,.012))-.5;
        vec3 dye=vec3(.246,.018,.039)*(1.+vec3(.072,.098,.134)*bath);
        vec3 key=mix(silk(n,v,l,weft,dye),silk(n,v,l,warp,dye),.80);
        vec3 face=mix(silk(n,v,l,warp,dye),silk(n,v,l,t,dye),f.x+.32*binding);
        key=mix(key,face,res*.63);
        c=(key*sh+silk(n,v,fill,warp,dye)*vec3(.19,.24,.33)+dye*.045)*ao;
        float phaseTwist=TAU*(.33*yarn.y+.87*yarn.x+.31*f.w);
        float strand=cos(phaseTwist)*fallstep(.14,.51,span.x);
        float filaments=vnoise(vec2(3.7*yarn.x+.17*sin(yarn.y*2.),.47*yarn.y))-.5;
        float fibre=vnoise(yarn*vec2(.82,.096))-.5;
        c*=1.+res*(.13*(f.w-.5)+.28*(.33-mix(sq(local.x),sq(local.y),binding))+.23*fibre+.055*strand+.19*filaments*fallstep(.19,.36,span.x)-.068*endBend)
            +(.107*(vnoise(yarn*vec2(.46,.107))-.5)
             +.065*(vnoise(yarn*vec2(.07,.37))-.5))*fallstep(.73,1.9,span.x);
        if(hem(p.xy)<.0014)c=dye*(.095+.104*sh)*(.7+.3*bell((sheet(p.xy)-p.z-.009)/.005));
        float d=hem(p.xy)-.017+.0014*sin(32.*p.x);
        c*=1.-.41*bell((d-.072)/.006);
        c+=vec3(.18,.051,.042)*bell((d-.072)/.004)*smoothstep(.065,.21,min(fract(p.x*15.),1.-fract(p.x*15.)))*sh;
    }
    return c*(.95-.034*length(p.xy));
}
void main(){
    phase=TAU*fract(uTime/3.);
    float pixel=(uCamMode==1?1.066:6.8)/uResolution.x;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixel+(uCamMode==1?vec2(.305,-.162):vec2(.67,-.52));
    vec2 tap=pixel*vec2(.375,.125);
    vec3 c=.25*(sampleCloth(uv+tap,pixel)+sampleCloth(uv-tap,pixel)
               +sampleCloth(uv+vec2(-tap.y,tap.x),pixel)+sampleCloth(uv+vec2(tap.y,-tap.x),pixel));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    // ACES fit by Krzysztof Narkowicz (see THIRD_PARTY_NOTICES.md)
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1);
}
