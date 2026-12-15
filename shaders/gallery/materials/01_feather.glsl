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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-01-feather
// =============================================================================
// 01 · featherVane — pennaceous contour feather: rachis + calamus, two asymmetric
//      vanes of individual barbs zipped by barbules, splits, downy base
// =============================================================================
// Structure. A feather is a tapering shaft (rachis) whose bare, round, hollow
// base is the calamus (quill). From both sides of the rachis leave hundreds of
// barbs (rami), each a stiff ridge running outward at an angle to the rachis
// and curving toward the tip; that angle is wide near the base and narrows
// toward the tip, and it is smaller on the narrow leading vane than on the
// broad trailing vane (aerodynamic asymmetry). Each barb carries two rows of
// barbules: distal barbules (on the tip-ward side) hook over the proximal
// barbules of the next barb, so the barbs are zipped into a coherent sheet with
// a fine herringbone lattice between the rami. When the zipping fails the vane
// splits exactly between two barbs: a wedge gap that starts partway out and
// widens to the margin, the barbs on both sides pushed apart and bunched. Near
// the base the barbs are plumulaceous: barbules do not interlock and the barbs
// float free as curly down. The margin is the fringe of barb tips.
//
// Plan (lib frame, y up = dorsal, z root -> tip, units = world; the hero scene
// reads 1 unit = 25 mm, a 5 cm jay-like covert):
//
//          leading vane (narrow, barbs ~26-38 deg)     trailing vane (broad, ~48-70 deg)
//   z=+hl       \\\\\\|//////////
//    ^            \\\\\|/////////    <- barb k: z = z0 + g(a, z),  g = a cot(theta(z)) + curve a^2
//    |             \\\\|////  ///    <- split: wedge between barbs k|k+1, opens from a0 to the margin
//    |              \\\|/////////
//   z=-hl            ~~|~~~~~~       <- downy base (unzipped, wandering barbs)
//                      |             <- calamus, round hollow quill, to z = -hl(1 + calamus)
//                 a = |x'|, x' = distance to the bowed rachis centreline xc(z)
//
// Section across the vane (one barb spacing S, y up):
//
//        barb n            barb n+1
//         _/^\_    distal  _/^\_       ridge b(f) = (1 - (f/barbWidth)^2)^2, height barbHeight
//   -----/     \__/\/\/\__/     \----  dorsal: distal barbules on top (herringbone relief)
//   -----\     /--\/\/\--\     /----  sheet half-thickness `sheet` (barbules), < 0 when unzipped
//         \_ _/   proximal \_ _/       ventral ridge depth = ventralRatio * barbHeight
//
// Section of the rachis: rounded box (half width rachisWidth, half height
// rachisHeight at the vane base, tapering to ~12 % at the tip), vane mid-plane
// 0.2 h above its centre (the rachis stands proud dorsally and much more
// ventrally), ventral groove of depth ~0.4 * groove * w. On the calamus the
// section blends to a circle of radius 1.15 rachisWidth, hollow (inner radius
// .62) over its basal 60 %, open at the end (inferior umbilicus).
//
// Barb phase. phi = z0 / pitch with the barb origin z0 = z - g(a, z) (world);
// barb k is the band |phi - k| < .5. Because g(0, z) = 0 on both sides, phi is
// continuous across the rachis without blending even though the two vanes have
// different angle schedules. Splits warp phi into psi (the barb coordinate
// actually used): inside the gap psi = phi_j (a valley), outside the barbs are
// displaced by +-G/2 decaying as (1 - x)^2 over `bunch` barbs, so psi is
// continuous everywhere and the barb ids never jump inside material: a barb's
// id switches only in its valley, where every height term is periodic in psi.
// Splits are placed deterministically (3 on the trailing vane, 2 on the leading
// vane, positions jittered by `seed`), never by per-cell random gates.
//
// Spec (FeatherVaneSpec) — world units unless stated. Supported range [..].
//                                                                     default
//   bow            lateral bow of the rachis, 1/world      [0, .4]    .14
//   arch           longitudinal arch of the shaft, world   [0, .06]   .02
//   camber         cross droop of the vanes, 1/world       [0, .8]    .28
//   leadSide       x' sign of the narrow leading vane      -1 | +1    -1
//   leadWidth      leading / trailing vane width           [0, 1]     .45
//   trailAngle     barb angle to rachis, deg (base, tip)   [5, 89]    (70, 48)
//   leadAngle      same on the leading vane                [5, 89]    (38, 26)
//   barbCurve      forward curl of the barbs, 1/world      [0, 3]     .6
//   barbWidth      ramus half-width / barb spacing         [.05, .49] .2
//   barbHeight     dorsal ramus ridge height               [0, .004]  .0014
//   ventralRatio   ventral ridge depth / barbHeight        [0, 2]     1.4
//   sheet          zipped barbule sheet half-thickness     [0, .002]  .0006 (clamped >= 1e-4)
//   barbule        barbule relief amount                   [0, 2]     1   (relief = .018 pitch)
//   barbuleSpacing barbule pitch along the barb / pitch    [.02, .5]  .22
//   barbuleAngle   distal, proximal barbule angle, deg     [10, 85]   (35, 55)
//   serration      barb-tip fringe: per-barb length drift  [0, 1]    .45
//                  (1.6 S, +3 S downy) and tip taper length (.3 + 2.7 serration) S
//   rachisWidth    rachis half width at the vane base      [.001, .015] .0055
//   rachisHeight   rachis half height at the vane base     [.001, .015] .009
//   groove         ventral rachis groove                   [0, 1]     .5
//   calamus        calamus length / span.y                 [0, .5]    .2
//   down           unzipped (plumulaceous) base amount     [0, 1]     .9
//   downLength     downy fraction of the vane length       [0, .5]    .2
//   splitStart     split start / local vane width          [0, .95]   .35
//   splitWidth     gap at the margin in barbs (split = 1)  [0, 4]     3.2
//   bunch          barbs displaced beside a split          [.5, 8]    3.5
//   seed           split placement                          any       0
//   footprint      world size of one pixel at p (0 = off)  >= 0       0
//                  barb ridges fade to 35 % below ~8 px per barb (satin), barbule
//                  relief fades out below ~3 px per barbule (the scene passes it)
// Draft arguments: span = (half width of the trailing vane, half length of the
// vane), pitch = barb spacing along the rachis (> 0, clamped 1e-4), split in
// [0, 1] scales every gap (0 = intact vane, exactly).
//
// Result (FeatherVane). Draft fields, same meaning: d (signed distance),
// rachis (mask), phase (barb coordinate psi, integer = barb centre), fibre
// (|distance to the barb centre| in barb units, 0..0.5), edge (0..1 toward the
// margin). Added: barbId (integer, +5000 on the leading vane), barbU (signed
// -.5...5 across the barb, > 0 distal), barbS (0..1 along the barb to the
// margin), across (a), along (0..1 calamus end -> tip), origin (z0), tangent
// (barb or rachis direction, lib frame), barbuleD / barbuleP (distal / proximal
// barbule directions), vane, split (bunching zone 0..1), gap, calamus,
// side (+1 trailing, -1 leading), dorsal (1 above the mid-surface), zip
// (1 zipped, 0 downy), ridge (ramus profile 0..1), valley (barbule zone 0..1),
// barbuleTex (visible barbule lattice 0..1 on the hit face), lod / barbuleLod
// (1 resolved, 0 sub-pixel), tip (0 inside .. 1 at the free barb tip).
// featherVaneSheen(f, n, L, V) -> (barb lobe, barbule lobe): Kajiya-Kay fibre
// highlights along the barb tangent (exp 90) and the visible barbule set
// (exp 24, distal dorsally, proximal ventrally), times n.L, lib frame; the
// lobes widen (90 -> 48, 24 -> 8) as lod / barbuleLod fall (satin sheen).
//
// Numerical bounds. Every piece is a continuous function of p: rachis = exact
// rounded-box section distance / 1.06 (bow handled by the cos of the centreline
// slope; arch slope <= 2 arch / hl, taper slope < .01). Vane = max of
//   slab   (|y - m| - u) / sqrt(1 + (|grad m| + |grad u|)^2), |grad u| bounded by
//          H max(1, ventralRatio) (1.54 / barbWidth) |grad psi| + barbule slope,
//          |grad psi| <= |grad phi| (1 + G/bunch) + G_a/2 (+ down wander),
//   margin (a - W(z0) + ragged) / (1 + |W'| |grad z0| + 1.65 kRag |grad psi|), ragged =
//          per-barb length drift kRag vnoise(1.1 psi) (continuous; ~1 cycle per barb);
//          the tips themselves are drawn by the slab: over tipLen the ramus height
//          and the barbule sheet taper (sheet -> negative), so tips are free points;
//          the taper slope is added to the slab bound,
//   gaps   (G/2 - |phi - phi_j|) / |grad phi| - 2e-4, / (1 + G_a / (2 |grad phi|)),
//   domain barb origin z0 in [-hl, hl], / |grad z0|.
// The bounds are evaluated locally (they vary smoothly). The two vanes use
// different widths and angle schedules; inside the band a < 0.8 rachis half
// width both blend to their mean so every side-dependent term agrees at the
// centreline, and the rachis is never thinner than the vane (1.15 x its half
// thickness), so the steep blend is always inside the rachis. The 2e-4 gap clearance
// and the 2e-3 margin clearance keep the field from closing onto zero-width
// slivers (a gap of width 0, a vane of width 0 beyond the tip). A box around
// everything the feather can occupy returns its own distance beyond 0.15 (a
// lower bound; the margin keeps soft shadows from seeing the box).
// Measured |grad map| <= 1.15 in every suite variant -> STEP_SCALE .8 (the
// draft needed .44 and 1400 steps); hero NORMAL_EPS .0004 (ridge ~ .002 wide).
// MAX_STEPS 900 in the scene is reached only by rays skimming the ground plane
// at the horizon (stepsMean ~ .02 at the hero view).
//
// Changes from the draft. API: featherVane(p, span, pitch, split) keeps its
// signature and result fields; new FeatherVaneSpec + featherVaneSpec() +
// 5-argument overload, featherVaneSheen(). Behaviour: the vane is no longer a
// grooved slab with a cos() thickness and per-barb hash notches; it is built
// from individual barbs on a curved, angle-varying phase with a valley sheet of
// barbules, an asymmetric outline traced by barb origins, a serrated fringe,
// wedge splits between named barbs with bunching, a downy base, and a tapered
// square rachis with ventral groove and hollow calamus. The draft's field jumped
// where floor(phase) changed the gap gate and at the slot edges (lipMax 2,
// grazing overshoot); here floor() only names barbs (ids for colour) and
// phase-locks the split lines, while every height term is periodic in psi.
//
// Second pass (coordinator review): footprint LOD for barbule relief and ridge
// contrast + widening sheen lobes (the hero read as twill); per-barb tip length
// and tapered free tips instead of a regular sawtooth notch; caller colour now
// pigment bars on the leading web only.
//
// Known limitations (implicit field). Barbs are a height field over one cambered
// mid-surface: no barb crosses over another, free downy barbs wander only gently,
// and the barbs beside a split lift by 2.5e-3 at most (no curling). Barbules are
// relief on the valley sheet, not individual hooked fibres; below ~3 px they must
// be faded by the caller (the scene does it from the pixel footprint). Vane width
// uses one profile shape for both vanes; no afterfeather (hyporachis) is built.
// Colour patterns (bars, structural blue) belong to the caller.
//
// Third pass: fibres (reference-led revision; technique reference Yuri Artiukh,
// "Cocoon", codevember 2026 day 20 and day 12 "Feather" - original code).
// The field above is now also the support of an optional curve pass, and its
// phase model is inverted so that every barb exists as an explicit curve:
//   featherBarb / featherBarbAt (k, side, a)  point, tangent, normal, distal
//       direction, local barb spacing, zip, split shift / bunching / gap side,
//       ragged length and tip length of barb k (integer psi of featherVane) at
//       across-distance a. z0 = z - g(a, z) is linear in z for fixed a (closed
//       form, featherVane_z); psi(phi) (split warp + downy wander) is monotonic
//       and is inverted with damped Newton steps on its exact slope. Checked by
//       tests/01_feather__inverse.glsl over 467k samples of the hero specimen
//       (splits .88, splitVary 1): |featherVane(p).phase - k| <= 2e-5 barb.
//   featherBarbLength  per-barb ragged length (fixed point of a = W(z0) - ragged).
//   featherVaneMid     forward mid-surface height under any lib point (barbules
//       are laid onto the support with it).
//   featherBarbule     one barbule leaving a barb at the distal / proximal angle:
//       zipped ones span ~ the barb spacing and their last quarter bends toward
//       the barb axis (hooklets); free ones (margin tips, split edges) open,
//       lengthen a little and curl off the sheet; plumulaceous ones are long and
//       wavy.
//   featherRachis      rachis + calamus alone (cheap occluder for fibre shadows).
// Spec additions (defaults keep the field bit-identical): support (1: a
// constant thin sheet with no barbule relief, margin at each barb's own length plus a
// slow wave, rachis tapering into the last barbs), inset (support margin
// trimmed inside the barb tips), supportStart (first barb origin of the support,
// which then widens from the rachis over 12 % of the vane), gapInset (open splits
// widened per side in proportion to their opening), splitVary (each split its own
// width and opening profile). Result addition: thick (slab thickness).
// The scene (scenes/01_feather.glsl) draws, in the hero: 290k barbule slots (those
// past their barb's end or under the intact sheet on the hidden side are culled;
// distal rows dorsal, proximal rows ventral, 6 segments), 512 barb
// ribbons (two per barb: dorsal and ventral ramus edge, 40 segments), ~700 margin
// pennula; the downy base is the same barbs unzipped with sparse plumulaceous
// barbules. Approximations: light is analytic (fibreLobes R / TT / TRT with
// keratin settings, tilt 0, a structural-blue back-scatter term on the outer-web
// rami only, a dense-sheet transmittance for light through the support, and
// fibreDiffuse for multiple scattering) instead of the reference's learned
// radiance transfer; fibre-fibre shadowing is only the four-slab opacity map
// plus a side-of-sheet test and a shaft/pin shadow march; barbules do not
// physically interlock (hooklets are drawn, not simulated); per-barb variation
// (spacing, angle, curvature, clumping, tone) is a displacement of the exact
// strands that the support does not follow (it is flat, so nothing tells).
// Fallback: without the curve pass the scene renders exactly the field above
// (FIBRE_PASS 0 is pixel-identical to the previous revision).
// =============================================================================

struct FeatherVaneSpec {
    float bow, arch, camber;
    float leadSide, leadWidth;
    vec2  trailAngle, leadAngle;
    float barbCurve, barbWidth, barbHeight, ventralRatio, sheet;
    float barbule, barbuleSpacing;
    vec2  barbuleAngle;
    float serration;
    float rachisWidth, rachisHeight, groove, calamus;
    float down, downLength;
    float splitStart, splitWidth, bunch, seed;
    float footprint;
    float support, inset, supportStart;             // support mode for the curve pass (defaults 0 = off)
    float gapInset;                                 // widens open splits by this much per side (world)
    float splitVary;                                // 0 identical wedge shapes .. 1 each split its own width / profile
};

FeatherVaneSpec featherVaneSpec() {
    return FeatherVaneSpec(.14, .02, .28,
                           -1., .45,
                           vec2(70., 48.), vec2(38., 26.),
                           .6, .2, .0014, 1.4, .0006,
                           1., .22,
                           vec2(35., 55.),
                           .45,
                           .0055, .009, .5, .2,
                           .9, .2,
                           .35, 3.2, 3.5, 0.,
                           0.,
                           0., 0., 0.,
                           0., 0.);
}

struct FeatherVane {
    float d, rachis, phase, fibre, edge;            // draft fields
    float barbId, barbU, barbS, across, along, origin;
    vec3  tangent, barbuleD, barbuleP;
    float vane, split, gap, calamus, side, dorsal, zip, ridge, valley, barbuleTex;
    float lod, barbuleLod, tip;
    float thick;                                    // slab thickness uTop + uBot at p (world), vane only
};

// Vane outline over the barb-origin coordinate t (0 vane base .. 1 tip): (width 0..1, d width / dt).
vec2 featherVane_outline(float t) {
    if (t <= 0. || t >= 1.) return vec2(0.);
    float r = min(t / .1, 1.), rr = 1. - (1. - r) * (1. - r), drr = t < .1 ? 2. * (1. - r) / .1 : 0.;
    float q = max((t - .58) / .42, 0.), qq = 1. - q * q, dqq = -2. * q / .42;
    return vec2(rr * qq, drr * qq + rr * dqq);
}

// ---------------------------------------------------------------- shared model pieces
// Everything below is used both by the implicit field featherVane() and by the explicit strand
// functions (featherBarb, featherVaneMid), so the curve pass and the raymarched support agree.

// Rachis + calamus section distance in the bowed shaft frame (xp = signed distance to the
// centreline, py, pz lib y / z, yR arch height). Outputs the rachis half width wR (vane part),
// the section centre height yc and the calamus mask.
float featherVane_rachis(float xp, float py, float pz, float yR, float hl, FeatherVaneSpec s, out float wR, out float yc, out float cal) {
    float zV = -hl, zB = -hl * (1. + max(s.calamus, 0.)), vlen = hl - zV;
    float tz = clamp((pz - zV) / vlen, 0., 1.);
    cal = fallstep(zV - .04 * hl, zV + .02 * hl, pz);
    wR = s.rachisWidth * mix(1., .12, tz);
    float hR = s.rachisHeight * mix(1., .14, tz);
    // the rachis is never thinner than the vane it carries (it hides the vane's centreline seam)
    float hMin = 1.15 * (max(s.sheet, 1e-4) + max(s.barbHeight, 0.) * max(1., s.ventralRatio));
    hR = max(hR, hMin); wR = max(wR, .5 * hMin);
    float rc = 1.15 * s.rachisWidth;
    float w = mix(wR, rc, cal), h = mix(hR, rc, cal), rr = mix(.45 * min(wR, hR), rc, cal);
    if (s.support > .5) {                       // support mode: the shaft tapers into the last barbs
        float tt = clamp((hl - pz) / (.07 * hl), 0., 1.), sc = mix(.25, 1., tt * (2. - tt));
        w *= sc; h *= sc; rr *= sc;
    }
    yc = yR - .2 * h * (1. - cal);
    vec2 v = vec2(xp, py - yc);
    vec2 qb = abs(v) - vec2(w, h) + rr;
    float dR = length(max(qb, 0.)) + min(max(qb.x, qb.y), 0.) - rr;
    float gr = s.groove * .5 * w * (1. - cal);
    if (gr > 1e-5) dR = max(dR, gr - length(v - vec2(0., -h - .25 * gr)));
    float zHollow = zB + .6 * (zV - zB);
    dR = max(dR, -max(length(v) - .62 * rc, pz - zHollow));
    return max(dR, max(pz - hl, zB - pz)) / 1.06;
}

// Rachis + calamus alone (lib frame): a cheap occluder for fibre shadows.
float featherRachis(vec3 p, vec2 span, FeatherVaneSpec s) {
    float hl = max(span.y, 1e-3);
    float xc = s.bow * (p.z * p.z - .5 * hl * hl), xcd = 2. * s.bow * p.z;
    float zn = clamp(p.z / hl, -1., 1.);
    float wR, yc, cal;
    return featherVane_rachis((p.x - xc) * inversesqrt(1. + xcd * xcd), p.y, p.z, s.arch * (1. - zn * zn), hl, s, wR, yc, cal);
}

// Zipped fraction at barb origin t0 (0 vane base .. 1 tip): 1 pennaceous .. 1 - down at the base.
float featherVane_zip(float t0, FeatherVaneSpec s) {
    float dlen = max(s.downLength, 1e-3);
    return 1. - clamp(s.down, 0., 1.) * fallstep(.3 * dlen, dlen, t0);
}

// Split warp phi -> psi at across-distance a. psi: warped barb coordinate; dpsi: the field's
// slope bound; slope: exact d psi / d phi (0 inside a gap); gExtra: |d psi / d a| bound; gapD:
// distance to the wedge (> 0 inside, needs gp = |grad phi|); split: bunching 0..1; gapNear: 1 on
// the barbs bordering an open gap, 0 a barb and a half away; gapSide: +1 gap on the distal side.
struct FeatherSplit { float psi, dpsi, slope, gExtra, gapD, split, gapNear, gapSide; };
FeatherSplit featherVane_splitEx(float phi, float a, float gp, bool trail, float sideW, float hl, float pitch, float split, FeatherVaneSpec s, bool needGap) {
    float zV = -hl, vlen = 2. * hl;
    FeatherSplit w;
    w.psi = phi; w.dpsi = 1.; w.slope = 1.; w.gExtra = 0.; w.gapD = -1e3; w.split = 0.; w.gapNear = 0.; w.gapSide = 0.;
    if (a < 1e-6 || (!needGap && (split <= 0. || s.splitWidth <= 0.))) return w;
    float R = max(s.bunch, .5);
    float vy = clamp(s.splitVary, 0., 1.);
    float gmaxHi = split * max(s.splitWidth, 0.) * (1. + .35 * vy);
    float farPhi = .5 * gmaxHi + max(R, 1.5);
    int j0 = trail ? 0 : 3, j1 = trail ? 3 : 5;
    for (int j = 0; j < 5; j++) {
        if (j < j0 || j >= j1) continue;
        float fj = float(j);
        float hj = hash11(s.seed * 13.17 + fj * 7.31 + 1.7);
        float tj = trail ? .30 + .2 * fj + .08 * (hj - .5) : .40 + .28 * (fj - 3.) + .08 * (hj - .5);
        float phj = floor((zV + tj * vlen) / pitch) + .5;
        float dl = phi - phj, ad = abs(dl);
        if (!needGap && ad >= farPhi) continue;
        float Wj = sideW * featherVane_outline(tj).x;
        float a0 = clamp(s.splitStart, 0., .95) * (.75 + .5 * hash11(hj * 91.7)) * Wj;
        if (!needGap && a <= a0) continue;
        float gmax = split * max(s.splitWidth, 0.) * (.45 + .55 * hash11(hj * 37.3 + 1.));
        float dv = vy * (hash11(hj * 53.1 + 2.) - .25);   // profile 1.05 .. 2.05
        float ex = 1.3 + dv;
        gmax *= 1. + vy * (hash11(hj * 71.9 + 3.) - .5) * .7;
        float span0 = max(Wj - a0, 1e-4);
        float xr = clamp((a - a0) / span0, 0., 1.);
        float G = xr > 0. ? gmax * pow(xr, ex) : 0.;
        if (ad <= .5 * G) {
            w.psi -= dl; w.dpsi = 0.; w.slope -= 1.;
            w.split = max(w.split, min(G, 1.));
        } else {
            float x = min((ad - .5 * G) / R, 1.);
            w.psi -= sign(dl) * .5 * G * (1. - x) * (1. - x);
            w.dpsi = max(w.dpsi, 1. + G * (1. - x) / R);
            w.slope += G * (1. - x) / R;
            w.split = max(w.split, min(G, 1.) * (1. - x));
        }
        float near = smoothstep(.02, .3, G) * (1. - clamp((ad - .5 * G) / 1.5, 0., 1.));
        if (near > w.gapNear) { w.gapNear = near; w.gapSide = dl < 0. ? 1. : -1.; }
        if (needGap) {
            float Ga = (xr > 0. && xr < 1.) ? (G * ex / xr) / span0 : 0.;
            w.gExtra += .5 * Ga;
            float gw = max(s.gapInset, 0.) * clamp(G / 1.5, 0., 1.);
            w.gapD = max(w.gapD, ((.5 * G - ad) / gp - .0002 + gw) / (1. + .5 * Ga / gp + max(s.gapInset, 0.) * Ga / 1.5));
        }
    }
    return w;
}
FeatherSplit featherVane_split(float phi, float a, float gp, bool trail, float sideW, float hl, float pitch, float split, FeatherVaneSpec s) {
    return featherVane_splitEx(phi, a, gp, trail, sideW, hl, pitch, split, s, true);
}

FeatherVane featherVane(vec3 p, vec2 span, float pitch, float split, FeatherVaneSpec s) {
    FeatherVane o;
    float hw = max(span.x, 1e-3), hl = max(span.y, 1e-3);
    pitch = max(pitch, 1e-4);
    split = clamp(split, 0., 1.);
    float zV = -hl, zB = -hl * (1. + max(s.calamus, 0.)), vlen = hl - zV;

    // ---- shaft frame: lateral bow xc(z), longitudinal arch yR(z)
    float xc = s.bow * (p.z * p.z - .5 * hl * hl), xcd = 2. * s.bow * p.z;
    float cosb = inversesqrt(1. + xcd * xcd);
    float xp = (p.x - xc) * cosb, a = abs(xp), sx = xp >= 0. ? 1. : -1.;
    float zn = clamp(p.z / hl, -1., 1.);
    float yR = s.arch * (1. - zn * zn), yRd = abs(p.z) < hl ? -2. * s.arch * zn / hl : 0.;

    // ---- conservative far-field bound (box around everything the feather can occupy)
    float yLo = -s.camber * hw * hw - .02 - 2. * s.rachisWidth, yHi = max(s.arch, 0.) + .02;
    vec3 bc = vec3(xp, p.y - .5 * (yLo + yHi), p.z - .5 * (hl + .9 * hw + zB));
    vec3 bh = vec3(hw * 1.05 + .02, .5 * (yHi - yLo), .5 * (hl + .9 * hw - zB) + .02);
    float dBox = sdBox(bc, bh) * cosb;
    o.tangent = vec3(0, 0, 1); o.barbuleD = o.tangent; o.barbuleP = o.tangent;
    o.rachis = 0.; o.phase = 0.; o.fibre = .5; o.edge = 0.; o.barbId = 0.; o.barbU = 0.; o.barbS = 0.;
    o.across = a; o.along = 0.; o.origin = 0.; o.vane = 0.; o.split = 0.; o.gap = 0.; o.calamus = 0.;
    o.side = 0.; o.dorsal = 1.; o.zip = 1.; o.ridge = 0.; o.valley = 0.; o.barbuleTex = 0.; o.lod = 1.; o.barbuleLod = 1.; o.tip = 0.; o.thick = 0.;
    if (dBox > .15) { o.d = dBox; return o; }

    // ---- rachis + calamus: rounded-box section, square near the base, round on the calamus,
    // ventral groove, hollow open base.
    float tz = clamp((p.z - zV) / vlen, 0., 1.);
    float wR, yc, cal;
    float dR = featherVane_rachis(xp, p.y, p.z, yR, hl, s, wR, yc, cal);

    // ---- barb phase: a barb leaving the rachis at z0 runs along z = z0 + g(a, z),
    // g = a cot(theta) + curve a^2; theta (barb angle to the rachis) falls from base to tip.
    bool trail = xp * s.leadSide < 0.;
    // Both vanes' angle schedules; within the band a < wBand (inside the rachis) they blend to
    // their mean so that every side-dependent term agrees at a = 0 (no jump at the centreline).
    vec2 angT = clamp(s.trailAngle, 5., 89.), angL = clamp(s.leadAngle, 5., 89.);
    vec2 cotT = 1. / tan(radians(angT)), cotL = 1. / tan(radians(angL));
    vec2 cotS = trail ? cotT : cotL;
    float wBand = max(.8 * wR, 1e-4), kb = smoothstep(0., wBand, a);
    vec2 cotE = mix(.5 * (cotT + cotL), cotS, kb);
    float cot0 = cotE.x, cot1 = cotE.y;
    float ct = mix(cot0, cot1, tz), dct = (p.z > zV && p.z < hl) ? (cot1 - cot0) / vlen : 0.;
    float curve = max(s.barbCurve, 0.);
    float g = a * ct + curve * a * a, gz = a * dct;
    float ga = ct + 2. * curve * a + 1.5 * (1. - kb) * .5 * max(abs(cotT.x - cotL.x), abs(cotT.y - cotL.y));
    float z0 = p.z - g;
    float phi = z0 / pitch;
    float gp = sqrt(ga * ga + (1. - gz) * (1. - gz)) / pitch;           // |grad phi|, 1/world
    float sideW = hw * (trail ? 1. : clamp(s.leadWidth, 0., 1.));
    float t0 = (z0 - zV) / vlen;
    vec2 ol = featherVane_outline(t0);
    float W = sideW * ol.x, dW = sideW * ol.y / vlen;                   // world, d W / d z0
    // The two vanes have different widths; within the band a < wBand (inside the rachis, which
    // hides the steep blend) the width blends to the mean of both sides so e agrees at a = 0.
    float otherW = hw * (trail ? clamp(s.leadWidth, 0., 1.) : 1.) * ol.x;
    W = mix(.5 * (W + otherW), W, kb);
    dW = mix(max(abs(dW), hw * ol.y / vlen), abs(dW), kb);              // side-independent at a = 0

    // ---- splits: a wedge gap opens on a barb boundary phj, starts at a0 and widens to the
    // margin; barbs on both sides are pushed away from it and bunch over `bunch` barbs.
    FeatherSplit sw = featherVane_split(phi, a, gp, trail, sideW, hl, pitch, split, s);
    float psi = sw.psi, dpsi = sw.dpsi, gExtra = sw.gExtra, gapD = sw.gapD, splitM = sw.split;
    float R = max(s.bunch, .5);
    // plumulaceous base: unzipped barbs wander sideways (curly down), continuous in phi and a
    float zip = featherVane_zip(t0, s);
    float wander = .3 * (1. - zip);
    psi += wander * sin(a * 55. + 1.7 * phi);
    dpsi *= 1. + 1.7 * wander;
    gExtra += wander * 55.;
    float gpsi = gp * max(dpsi, 1.) + gExtra;                             // bound on |grad psi|
    float S = 1. / max(gp, 1e-3);                                          // unwarped barb spacing, world

    float id = floor(psi + .5), f = psi - id, f1 = psi - floor(psi);
    float wb = clamp(s.barbWidth, .05, .49);
    float xb = f / wb, b = xb * xb < 1. ? (1. - xb * xb) * (1. - xb * xb) : 0.;
    float bSlope = 1.54 / wb;
    float bs = a / max(W, 1e-4);
    // ---- scale awareness: footprint = world size of one pixel at p (0 = off). Barb ridges keep
    // only a satin relief below ~8 px per barb; barbule relief fades out below ~3 px per barbule.
    float bsp = max(s.barbuleSpacing, .02) * pitch;
    float fp = max(s.footprint, 0.);
    float lodB = fp > 0. ? smoothstep(2.5, 8., S / fp) : 1.;
    float lodBb = fp > 0. ? smoothstep(2., 4., bsp / fp) : 1.;
    // ---- barb tips: every barb has its own length (noise at ~1 cycle per barb, continuous in psi);
    // over the last tipLen the ramus thins to nothing and the barbules let go, so the margin is a
    // fringe of free, pointed tips. Downy barbs get longer, wispier tips.
    float serr = clamp(s.serration, 0., 1.);
    float kRag = serr * (1.6 + 3. * (1. - zip)) * S;
    float ragged = kb * kRag * vnoise(vec2(psi * 1.1, trail ? 3.7 : 11.3));
    float tipLen = (.3 + 2.7 * serr + 4. * serr * (1. - zip)) * S;
    float tp = smoothstep(0., tipLen, W - ragged - a);                    // 0 at the tip, 1 inside
    float tipT = mix(1., .45, smoothstep(.55, 1., bs)) * tp * mix(.35, 1., lodB);
    float H = max(s.barbHeight, 0.) * tipT, vr = max(s.ventralRatio, 0.);

    // ---- barbules: distal barbules of barb n and proximal barbules of barb n+1 cross the
    // valley at different angles (hatched lattice); distal on top (dorsal), proximal below.
    float valley = smoothstep(.85 * wb, 1.25 * wb + .05, abs(f));
    float cad = 1. / tan(radians(clamp(s.barbuleAngle.x, 10., 85.)));
    float cap = 1. / tan(radians(clamp(s.barbuleAngle.y, 10., 85.)));
    float la = sqrt(1. + ga * ga), l = a * la;
    float hd = (l - f1 * S * cad) / bsp, hp = (l - (1. - f1) * S * cap) / bsp + .5;
    float rd_ = .5 - .5 * cos(TAU * hd), rp_ = .5 - .5 * cos(TAU * hp);
    float A = clamp(s.barbule, 0., 2.) * .018 * pitch * zip * tipT * lodBb;
    // distal barbules fill the valley from barb n, proximal ones from barb n+1; they overlap mid-valley
    // where the distal set lies on top (dorsal) and the proximal set below (ventral): a herringbone.
    float wD = fallstep(.4, .8, f1), wP = smoothstep(.2, .6, f1);
    float tTop = wD * rd_ + (1. - wD) * wP * rp_, tBot = wP * rp_ + (1. - wP) * wD * rd_;
    float mTop = A * valley * tTop, mBot = A * valley * tBot;
    float mSlope = A * PI * (la + 2. * curve * a + max(cad, cap) * 1.2) / bsp;

    // ---- vane slab around the cambered mid-surface m
    // barbs freed by a split lift and curl slightly away from the sheet
    float m = yR - s.camber * a * a + .0025 * splitM + .006 * (1. - zip) * smoothstep(0., .03, a) * sin(a * 38. + 2.3 * phi);
    float sy = p.y - m;
    float H0 = max(s.barbHeight, 0.);
    // support mode (curve pass): a constant sheet, so the support stays connected to its trimmed
    // margin and fibres drawn over it carry the barbule and tip structure instead
    float sheetH = s.support > .5 ? max(s.sheet, 1e-4) : mix(-.85 * H0, max(s.sheet, 1e-4), zip * tp);
    float uTop = sheetH + H * b + mTop, uBot = sheetH + H * vr * b + mBot;
    float mg = sqrt(yRd * yRd + 4. * s.camber * s.camber * a * a) + .0025 * (gpsi / R + 30.) + .006 * (1. - zip) * (38. + 33. + 2.3 * gpsi);
    // taper slope: d(H, sheet)/da over tipLen (x 1.5 smoothstep), d tp through ragged ~ 1.65 kRag gpsi
    float tSlope = 1.5 * (H0 * (1. + vr) + .85 * H0 + max(s.sheet, 1e-4)) / max(tipLen, 1e-4) * (1. + 1.65 * kRag * gpsi + abs(dW) * la);
    float ug = H0 * max(1., vr) * bSlope * gpsi + mSlope + tSlope * fallstep(0., 1.5 * tipLen, W - ragged - a);
    float dSlab = max(sy - uTop, -sy - uBot) / sqrt(1. + (mg + ug) * (mg + ug));

    // ---- margin: outline bound just beyond the tapered tips (the taper above draws the tips)
    // (support mode: from supportStart the support widens from the rachis over 12 % of the vane
    // length instead of starting square)
    float zS = zV + clamp(s.supportStart, 0., .9) * vlen;                    // first barb origin of the vane
    float gz0 = sqrt(ga * ga + (1. - gz) * (1. - gz));                        // |grad z0|
    float sOn = s.support > .5 ? 1. : 0., sRamp = .12 * vlen;
    float sGrow = smoothstep(zS, zS + sRamp, z0);
    // support mode: the margin follows each barb's own ragged length (so the support ends under
    // every barb at a different point, never along a ruler line) plus a slow wave, inset by s.inset
    float sWave = sOn * kb * .012 * vnoise(vec2(psi * .23, trail ? 5.1 : 9.7));
    float e = a - W + ragged + sWave + .002 + max(s.inset, 0.) + sOn * W * (1. - sGrow);
    float Le = 1. + abs(dW) * gz0 * (1. + sOn) + 1.65 * kRag * gpsi + sOn * W * 1.5 / sRamp * gz0 + sOn * .012 * .23 * 1.65 * gpsi;
    float dDom = max(zS - z0, z0 - hl) / gz0;                                  // barb origins on the vane
    float dVane = max(max(max(dSlab, e / Le), gapD), dDom);

    o.d = min(dR, dVane);
    o.rachis = 1. - smoothstep(-.0002, .0002, dR - dVane);
    o.calamus = cal * o.rachis;
    o.phase = psi;
    o.fibre = abs(f);
    o.edge = smoothstep(.4, .97, bs);
    o.barbId = id + (trail ? 0. : 5000.);
    o.barbU = f;
    o.barbS = clamp(bs, 0., 1.);
    o.across = a;
    o.along = clamp((p.z - zB) / (hl - zB), 0., 1.);
    o.origin = z0;
    o.vane = 1. - o.rachis;
    o.split = splitM;
    o.gap = smoothstep(-.002, 0., gapD);
    o.side = trail ? 1. : -1.;
    o.dorsal = step(0., p.y - mix(m, yc, o.rachis));
    o.zip = zip;
    o.ridge = b;
    o.valley = valley;
    o.lod = lodB; o.barbuleLod = lodBb; o.tip = 1. - tp; o.thick = uTop + uBot;
    o.barbuleTex = valley * (o.dorsal > .5 ? tTop : tBot);
    float dzda = ga / max(1. - gz, .05);
    vec3 T = normalize(vec3(sx + xcd * dzda, -2. * s.camber * a + yRd * dzda, dzda));
    vec3 Pd = vec3(-T.z, 0., T.x) * (T.x >= 0. ? 1. : -1.);
    Pd /= max(length(Pd), 1e-4);
    float aD = radians(s.barbuleAngle.x), aP = radians(s.barbuleAngle.y);
    o.barbuleD = normalize(cos(aD) * T + sin(aD) * Pd);
    o.barbuleP = normalize(cos(aP) * T - sin(aP) * Pd);
    o.tangent = o.rachis > .5 ? normalize(vec3(xcd, yRd, 1.)) : T;
    return o;
}

FeatherVane featherVane(vec3 p, vec2 span, float pitch, float split) {
    return featherVane(p, span, pitch, split, featherVaneSpec());
}

// Fibre sheen (Kajiya-Kay) for a hit on the feather, in the lib frame (n, L, V unit vectors).
// x: barb (ramus) lobe along f.tangent, narrow; y: barbule lobe along the barbules on the visible
// face (distal on the dorsal side, proximal on the ventral side), broad. Both include n.L.
vec2 featherVaneSheen(FeatherVane f, vec3 n, vec3 L, vec3 V) {
    vec3 H = normalize(L + V);
    float ndl = max(dot(n, L), 0.);
    vec3 T = f.tangent - n * dot(f.tangent, n);
    T /= max(length(T), 1e-4);
    vec3 B = f.dorsal > .5 ? f.barbuleD : f.barbuleP;
    B = B - n * dot(B, n);
    B /= max(length(B), 1e-4);
    float th = dot(T, H), tb = dot(B, H);
    // below the barb / barbule resolution the lobes widen into a soft satin sheen
    float barb = pow(sqrt(max(1. - th * th, 0.)), mix(48., 90., f.lod));
    float bbl = pow(sqrt(max(1. - tb * tb, 0.)), mix(8., 24., f.barbuleLod));
    return vec2(barb, bbl) * ndl;
}

// =============================================================================
// Explicit strands (the curve pass): the inverse of the phase model above
// =============================================================================
// Barb k is the curve psi = k of featherVane() on one side (side +1 trailing, -1 leading), taken
// at across-distance a (the shaft-frame |x'| featherVane uses). For fixed a the barb origin
// z0 = z - g(a, z) is linear in z (g = a cot(theta(z)) + curve a^2, cot linear in z), so z follows
// from z0 = phi pitch in closed form; the split warp + downy wander psi(phi) is monotonic in phi
// and is inverted with damped Newton steps on its exact slope (FeatherSplit.slope). Within the
// band a < .8 rachis half width (inside the shaft) featherVane blends both vanes' angle schedules;
// the strands ignore the blend (that part of a barb is hidden in the rachis).

// cot of the barb angle at the vane base / tip for one side
vec2 featherVane_cots(bool trail, FeatherVaneSpec s) {
    return 1. / tan(radians(clamp(trail ? s.trailAngle : s.leadAngle, 5., 89.)));
}

// z on the barb with origin z0 at across-distance a (closed form of z - g(a, z) = z0)
float featherVane_z(float z0, float a, vec2 c, float hl, float curve) {
    float zV = -hl, vlen = 2. * hl, dc = (c.y - c.x) / vlen, base = z0 + curve * a * a;
    float z = (base + a * (c.x - dc * zV)) / max(1. - a * dc, 1e-3);
    if (z < zV) z = base + a * c.x;
    else if (z > hl) z = base + a * c.y;
    return z;
}

// psi of featherVane at unwarped phase phi and across-distance a (side given), with the warp
// record, the zipped fraction and the exact slope d psi / d phi.
float featherVane_psi(float phi, float a, bool trail, vec2 span, float pitch, float split, FeatherVaneSpec s,
                      out FeatherSplit w, out float zip, out float slope) {
    float hw = max(span.x, 1e-3), hl = max(span.y, 1e-3);
    float sideW = hw * (trail ? 1. : clamp(s.leadWidth, 0., 1.));
    w = featherVane_splitEx(phi, a, 1., trail, sideW, hl, pitch, split, s, false);
    zip = featherVane_zip((phi * pitch + hl) / (2. * hl), s);
    float wander = .3 * (1. - zip);
    if (wander > 0.) {
        float ang = a * 55. + 1.7 * phi;
        slope = w.slope + wander * 1.7 * cos(ang);
        return w.psi + wander * sin(ang);
    }
    slope = w.slope;
    return w.psi;
}

// unwarped phase phi of barb k at across-distance a, from the guess phi
float featherVane_invert(float k, float a, bool trail, float phi, int iters, vec2 span, float pitch, float split, FeatherVaneSpec s) {
    for (int i = 0; i < 8; i++) {
        if (i >= iters) break;
        FeatherSplit w; float zip, sl;
        float r = featherVane_psi(phi, a, trail, span, pitch, split, s, w, zip, sl) - k;
        if (abs(r) < 1e-6) break;
        phi -= clamp(r / max(sl, .25), -1.5, 1.5);
    }
    return phi;
}

// mid-surface height of the vane (the m of featherVane) at a point on barb phase phi
float featherVane_m(float a, float z, float phi, float splitM, float zip, float hl, FeatherVaneSpec s) {
    float zn = clamp(z / hl, -1., 1.);
    return s.arch * (1. - zn * zn) - s.camber * a * a + .0025 * splitM
         + .006 * (1. - zip) * smoothstep(0., .03, a) * sin(a * 38. + 2.3 * phi);
}

// lib-frame point at across-distance a, phase phi, shaft side sx (with precomputed cots)
vec3 featherVane_atC(float a, float phi, float sx, vec2 c, float splitM, float zip, float hl, float pitch, FeatherVaneSpec s) {
    float z = featherVane_z(phi * pitch, a, c, hl, max(s.barbCurve, 0.));
    float xcd = 2. * s.bow * z;
    float x = s.bow * (z * z - .5 * hl * hl) + sx * a * sqrt(1. + xcd * xcd);
    return vec3(x, featherVane_m(a, z, phi, splitM, zip, hl, s), z);
}
vec3 featherVane_at(float a, float phi, float sx, bool trail, float splitM, float zip, float hl, float pitch, FeatherVaneSpec s) {
    return featherVane_atC(a, phi, sx, featherVane_cots(trail, s), splitM, zip, hl, pitch, s);
}
// Forward evaluation: the vane mid-surface height m under the lib point q (its x, z), exactly as
// featherVane computes it (used to lay barbules onto the support).
float featherVaneMid(vec3 q, vec2 span, float pitch, float split, FeatherVaneSpec s) {
    float hw = max(span.x, 1e-3), hl = max(span.y, 1e-3), zV = -hl, vlen = 2. * hl;
    pitch = max(pitch, 1e-4);
    float xc = s.bow * (q.z * q.z - .5 * hl * hl), xcd = 2. * s.bow * q.z;
    float xp = (q.x - xc) * inversesqrt(1. + xcd * xcd), a = abs(xp);
    bool trail = xp * s.leadSide < 0.;
    float tz = clamp((q.z - zV) / vlen, 0., 1.);
    float wR = max(s.rachisWidth * mix(1., .12, tz), .575 * (max(s.sheet, 1e-4) + max(s.barbHeight, 0.) * max(1., s.ventralRatio)));
    vec2 cotT = featherVane_cots(true, s), cotL = featherVane_cots(false, s);
    float kb = smoothstep(0., max(.8 * wR, 1e-4), a);
    vec2 cotE = mix(.5 * (cotT + cotL), trail ? cotT : cotL, kb);
    float phi = (q.z - a * mix(cotE.x, cotE.y, tz) - max(s.barbCurve, 0.) * a * a) / pitch;
    FeatherSplit w = featherVane_splitEx(phi, a, 1., trail, hw * (trail ? 1. : clamp(s.leadWidth, 0., 1.)), hl, pitch, clamp(split, 0., 1.), s, false);
    return featherVane_m(a, q.z, phi, w.split, featherVane_zip((phi * pitch - zV) / vlen, s), hl, s);
}

// Per-barb ragged length: the across-distance where barb k reaches the margin W(z0) - ragged
// (fixed point; the tip taper of featherVane ends there) and its free tip length tipLen.
float featherBarbLength(float k, float side, vec2 span, float pitch, float split, FeatherVaneSpec s, out float tipLen) {
    float hw = max(span.x, 1e-3), hl = max(span.y, 1e-3), zV = -hl, vlen = 2. * hl;
    pitch = max(pitch, 1e-4); split = clamp(split, 0., 1.);
    bool trail = side > 0.;
    float sideW = hw * (trail ? 1. : clamp(s.leadWidth, 0., 1.));
    float serr = clamp(s.serration, 0., 1.), curve = max(s.barbCurve, 0.);
    vec2 c = featherVane_cots(trail, s);
    float aa = sideW * featherVane_outline((k * pitch - zV) / vlen).x, phi = k;
    tipLen = 0.;
    if (aa <= 0.) return 0.;
    float ragN = serr > 0. ? vnoise(vec2(k * 1.1, trail ? 3.7 : 11.3)) : 0.;
    for (int i = 0; i < 3; i++) {
        float a1 = max(aa, 1e-4);
        phi = featherVane_invert(k, a1, trail, phi, 4, span, pitch, split, s);
        float z0 = phi * pitch, t0 = (z0 - zV) / vlen;
        float z = featherVane_z(z0, a1, c, hl, curve);
        float tz = clamp((z - zV) / vlen, 0., 1.);
        float ga = mix(c.x, c.y, tz) + 2. * curve * a1, gz = (z > zV && z < hl) ? a1 * (c.y - c.x) / vlen : 0.;
        float S = 1. / max(sqrt(ga * ga + (1. - gz) * (1. - gz)) / pitch, 1e-3);
        float zip = featherVane_zip(t0, s);
        float ragged = serr * (1.6 + 3. * (1. - zip)) * S * ragN;
        tipLen = (.3 + 2.7 * serr + 4. * serr * (1. - zip)) * S;
        float aaNext = sideW * featherVane_outline(t0).x - ragged;
        if (abs(aaNext - aa) < 1e-6) { aa = aaNext; break; }
        aa = aaNext;
    }
    return max(aa, 0.);
}

struct FeatherBarb {
    vec3  p;         // lib-frame point on the barb centreline, on the vane mid-surface
    vec3  t;         // unit tangent, outward along the barb (d/da)
    vec3  n;         // unit normal of the mid-surface (dorsal side)
    vec3  pd;        // unit in-plane direction toward the distal (tip-ward, k + 1) neighbour
    float a;         // across-distance
    float phi;       // unwarped phase (the inverse solution); origin z0 = phi pitch
    float t0;        // barb origin along the vane 0..1
    float spacing;   // local spacing to the neighbour barbs, world (split bunching included)
    float zip;       // 1 zipped .. 0 downy
    float shift;     // split displacement psi - phi of the warp, barbs
    float split;     // bunching next to a split 0..1
    float gapNear;   // 1 on a barb bordering an open split, gapSide +1 when the gap is distal
    float gapSide;
    float len;       // across-distance of the barb's ragged margin end (featherBarbLength)
    float tipLen;    // length of its free tapered tip
    float residual;  // |psi(p) - k| left by the inversion (barbs)
};

// Barb k on side (+1 trailing / -1 leading) at across-distance a, given its featherBarbLength
// (len, tipLen) so that callers evaluating many points of one barb solve the length once.
FeatherBarb featherBarbAt(float k, float side, float a, float len, float tipLen, vec2 span, float pitch, float split, FeatherVaneSpec s) {
    FeatherBarb b;
    float hl = max(span.y, 1e-3), zV = -hl, vlen = 2. * hl;
    pitch = max(pitch, 1e-4); split = clamp(split, 0., 1.);
    bool trail = side > 0.;
    float sx = (trail ? -1. : 1.) * (s.leadSide >= 0. ? 1. : -1.);
    vec2 c = featherVane_cots(trail, s);
    b.len = len; b.tipLen = tipLen;
    a = max(a, 1e-4);
    float phi = k;
    FeatherSplit w; float zip = 1., sl = 1., psi = k;
    for (int i = 0; i < 8; i++) {
        psi = featherVane_psi(phi, a, trail, span, pitch, split, s, w, zip, sl);
        float r = psi - k;
        if (abs(r) < 1e-6) break;
        phi -= clamp(r / max(sl, .25), -1.5, 1.5);
        if (i == 7) psi = featherVane_psi(phi, a, trail, span, pitch, split, s, w, zip, sl);
    }
    b.residual = abs(psi - k);
    b.p = featherVane_atC(a, phi, sx, c, w.split, zip, hl, pitch, s);
    float h = 1.5e-3;
    float phi2 = phi;
    FeatherSplit w2; float zip2 = 1., sl2 = 1.;
    for (int i = 0; i < 3; i++) {
        float r = featherVane_psi(phi2, a + h, trail, span, pitch, split, s, w2, zip2, sl2) - k;
        if (abs(r) < 1e-6) break;
        phi2 -= clamp(r / max(sl2, .25), -1.5, 1.5);
        if (i == 2) featherVane_psi(phi2, a + h, trail, span, pitch, split, s, w2, zip2, sl2);
    }
    b.t = normalize(featherVane_atC(a + h, phi2, sx, c, w2.split, zip2, hl, pitch, s) - b.p);
    float z = b.p.z, zn = clamp(z / hl, -1., 1.);
    float yRd = abs(z) < hl ? -2. * s.arch * zn / hl : 0., xcd = 2. * s.bow * z;
    vec3 n = normalize(vec3(2. * s.camber * a * sx, 1., -(yRd + 2. * s.camber * a * sx * xcd)));
    b.n = normalize(n - b.t * dot(n, b.t));
    b.pd = normalize(cross(b.n, b.t));
    if (dot(b.pd, vec3(-b.t.z, 0., b.t.x) * (b.t.x >= 0. ? 1. : -1.)) < 0.) b.pd = -b.pd;
    float tz = clamp((z - zV) / vlen, 0., 1.), curve = max(s.barbCurve, 0.);
    float ga = mix(c.x, c.y, tz) + 2. * curve * a, gz = (z > zV && z < hl) ? a * (c.y - c.x) / vlen : 0.;
    float gp = sqrt(ga * ga + (1. - gz) * (1. - gz)) / pitch;
    b.a = a; b.phi = phi; b.t0 = (phi * pitch - zV) / vlen;
    b.spacing = min(1. / max(gp * max(sl, .05), 1e-3), 1.6 * pitch);
    b.zip = zip; b.shift = w.psi - phi; b.split = w.split; b.gapNear = w.gapNear; b.gapSide = w.gapSide;
    return b;
}

FeatherBarb featherBarb(float k, float side, float a, vec2 span, float pitch, float split, FeatherVaneSpec s) {
    float tipLen, len = featherBarbLength(k, side, span, pitch, split, s, tipLen);
    return featherBarbAt(k, side, a, len, tipLen, span, pitch, split, s);
}

// One barbule leaving barb b (featherBarb) at u in [0, 1] along it. distal = 1: the tip-ward
// row (spec barbuleAngle.x, dorsal), 0: the proximal row (barbuleAngle.y, ventral). zipB: 1 hooked
// to the neighbour (it crosses ~ the barb spacing, its last quarter bends toward the barb direction
// as the hooklets do), 0 free (longer, opened, curled away from the sheet); plum: 1 plumulaceous
// (long, thin, wavy down barbules). seed in [0, 1]^3 per barbule. Returns the point in the local
// tangent plane of the barb (lib frame) and, in `lift`, the free curl along b.n (world); tangent
// is the unit direction d/du including the curl.
vec3 featherBarbule(FeatherBarb b, float distal, float u, float zipB, float plum, vec3 seed, FeatherVaneSpec s,
                    out float lift, out vec3 tangent) {
    float ang = radians(clamp(distal > .5 ? s.barbuleAngle.x : s.barbuleAngle.y, 10., 85.));
    float side = distal > .5 ? 1. : -1.;
    float reach = (distal > .5 ? 1.05 : .9) * (.85 + .3 * seed.x);
    float L = reach * b.spacing / sin(ang);
    float free_ = 1. - zipB;
    L *= 1. + free_ * (.15 + .35 * seed.y) + plum * (.05 + .35 * seed.z);
    // every barbule its own angle (a regular lattice beats into moire below the pixel)
    ang += radians(8.) * (seed.y - .5) + free_ * radians(18.) * (seed.z - .3) + plum * radians(20.) * (seed.x - .5);
    // direction turns along the barbule: hooklets bend toward the barb axis (zipped), free ones
    // wander (curl) and down barbules wave; integrated with the midpoint rule
    float c0 = free_ * (seed.y - .5) * 2.4, lk = free_ * (.35 + .5 * seed.z);
    vec3 q = vec3(0.);
    tangent = b.t;
    const int N = 6;
    for (int i = 0; i <= N; i++) {
        float v = i < N ? (float(i) + .5) / float(N) * u : u;
        float th = ang - zipB * smoothstep(.62, 1., v) * radians(45.) + c0 * v + plum * .45 * sin(v * 3.5 + seed.x * 6.28);
        vec3 d = cos(th) * b.t + side * sin(th) * b.pd;
        if (i < N) q += d * (L * u / float(N));
        else tangent = normalize(d + b.n * (2. * lk * u + plum * .3 * cos(u * 3. + seed.y * 6.28)));
    }
    lift = L * (lk * u * u + plum * .1 * sin(u * 3. + seed.y * 6.28));
    return b.p + q;
}


 // Jay covert • orthographic specimen on cotton paper
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const vec2 spanJ=vec2(.40,1.);
const float stepJ=.009;
float px;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float edgeJ(float d,float w){return 1.-smoothstep(-w,w,d);}
float xcJ(float z,FeatherVaneSpec s){return s.bow*(z*z-.5);}
float extentJ(float x,float z,FeatherVaneSpec s){
 float a=abs(x-xcJ(z,s))*inversesqrt(1.+sq(2.*s.bow*z));
 bool tr=x>xcJ(z,s);
 vec2 cotV=featherVane_cots(tr,s);
 float root=z-a*mix(cotV.x,cotV.y,sat(.5+.5*z))-s.barbCurve*a*a;
 float t=.5+.5*root;
 return max(a-spanJ.x*(tr?1.:s.leadWidth)*featherVane_outline(t).x*smoothstep(.018,.16,t),z-1.+a*a*1.55);
}
vec3 specimen(vec2 p, vec3 L,FeatherVaneSpec s){
 float x=p.x,z=p.y;
 float dx=(x-xcJ(z,s))*inversesqrt(1.+sq(2.*s.bow*z)),a=abs(dx);
 float h=.00943-.008*sat((z+1.)*.5)+s.arch*max(0.,1.-z*z);
 float paper=.39+.16*fbm(p*5.)+.09*(vnoise(p*335.)-.5)+.055*(hash12(floor(gl_FragCoord.xy))-.5)
           +.05*(vnoise(rot2(.42)*p*vec2(720.,95.))-.5);
 vec3 bg=vec3(1.,.91,.77)*paper*(.92-.18*dot(p,p)+.08*dot(p,L.xz));
 vec2 castDir=L.xz/max(.44,L.y);
 float elev=max(.004,h-s.camber*a*a);
 vec2 q=p+castDir*elev;
 // Inverse projection from the receiver to the bowed sheet
 for(int it=0;it<4;it++){
  float crossX=clamp(q.x-xcJ(q.y,s),-.40,.40);
  float source=.00943-.008*sat((q.y+1.)*.5)+s.arch*max(0.,1.-q.y*q.y)-s.camber*crossX*crossX;
  elev=mix(elev,max(.004,source),.62);
  q=p+castDir*elev;
 }
 float sd=extentJ(q.x,q.y,s);
 float sh=edgeJ(sd,.008+.61*elev)*smoothstep(-1.,-.7,q.y)*edgeJ(q.y-1.,.015);
 bg*=1.-.65*sh-.19*edgeJ(extentJ(x,z,s),.045)*smoothstep(-1.,-.6,z)*edgeJ(z-1.,.04);
 bg*=1.-.52*edgeJ(abs(q.x-xcJ(q.y,s))-.009,.006+.25*h)*smoothstep(-1.25,-1.23,q.y)*edgeJ(q.y-1.,.01);
 // Loose plumulaceous filaments, evaluated from individual attachment points
 if(z<-.05&&z> -1.14&&a<.49){
  float sum=0.,light=0.;
  for(int i=0;i<154;i++){
   vec3 r=hash32(vec2(float(i),sign(dx)+3.));
   float t=(float(i)+r.x)/154.;
   float len=(.06+.36*sqrt(t))*(.48+.52*r.z)*(dx<0.?.78:1.);
   if(a>len)continue;
   float u=a/len;
   float y=-1.+.31*t+a*(.12+.8*r.y+(dx<0.?.44:0.))+a*a*(1.5*r.x-.5)+u*(.012*sin(12.*u+17.*r.z)+.027*sin(5.*u+23.*r.x));
   float d=abs(z-y);
   float w=.0011*(1.-u*u);
   float amt=fibreCoverage(d/px,w/px)+.12*bell(d/.007)*(1.-u);
   sum+=amt; light+=amt*(.05+.4*r.y*r.y);
  }
  bg=mix(bg,vec3(.97,.93,.9)*light/max(sum,.0001),1.-exp(-1.35*sum));
 }
 if(a<.46&&z> -1.01&&z<1.08){
  float y=s.arch*max(0.,1.-z*z)-s.camber*a*a;
  FeatherVane f=featherVane(vec3(x,y+.0004,z),spanJ,stepJ,.96,s);
  float t=.5+.5*f.origin;
  float k=f.phase;
  // Slightly displaced bundles, separated toward the free ends.
  float sweep=smoothstep(0.,.25,a);
  k+=sweep*(.66*fibreWave(k*.078,18.)+.18*fibreWave(k*.27,5.)+.16*sin(22.*a+k*.48));
  float id=floor(k+.5);
  float rv=hash12(vec2(id,sign(dx)));
  float local=vnoise(vec2(k*.21,a*13.));
  float feathering=abs(fract(k+.5)-.5);
  float endN=fibreWave(k*.115,sign(dx)+47.);
  float rim=extentJ(x,z,s)+.019*(local-.5)+.011*endN+.020*(rv-.53)+.035*feathering*feathering;
  float gap=f.gap*smoothstep(.005,.16,f.split);
  float rip=smoothstep(.73,.98,abs(fibreWave(k*.24,17.)))*smoothstep(-.076,-.01,rim);
  rim+=rip*.031;
  float freeTip=smoothstep(-.06,.008,rim);
  // Unhooked pennula curve out of plane at the edge.
  float curl=freeTip*(.25*sin(86.*a+id*3.)+.49*endN);
  float thin=abs(fract(k+curl+.5)-.5);
  rim+=freeTip*(thin-.22)*.025;
  float mask=edgeJ(rim,px)*smoothstep(.012,.136,t)*(1.-gap);
  float fl=fallstep(.28,.85,px/(stepJ*max(.3,abs(f.tangent.x))));
  float line=cos(TAU*(k+.17*local+.07*sin(44.*a+k*.43)));
  float ridge=.5+.5*line;
  // Paired pennula in adjacent valleys, relative to the local ramus
  float ram=k-id;
  float barbule=a*sqrt(1.+sq(f.tangent.z/max(.3,abs(f.tangent.x))))/.00235;
  float comb=barbule*(.95+.10*rv)-abs(ram)*(ram>0.?3.6:2.2)+rv*3.+.27*fibreWave(53.*a,id*1.5)+curl;
  float hooks=.5+.5*cos(TAU*comb);
  float hatch=mix(vnoise(vec2(k*5.,a*304.)),hooks,.65*fallstep(.0008,.0019,px));
  float strands=smoothstep(.055,.32,mix(abs(ram),thin,freeTip));
  mask*=1.-strands*smoothstep(-.03,.004,rim)*(.41+.57*hatch);
  float grain=vnoise(vec2(k*2.,a*122.));
  vec3 N=normalize(vec3(2.*s.camber*dx+.19*(local-.5)+.09*endN,1.,2.*s.arch*z+.13*(rv-.5)+.20*f.split+.22*ram));
  vec2 sheen=featherVaneSheen(f,N,L,vec3(0,1,0));
  float diffuse=.33+.85*max(0.,dot(N,L));
  float growth=z+.38*a+.58*a*a;
  float bar=growth*6.55+.19*sin(9.*growth)+.09*sin(18.*growth+4.*a)+.075*local+.083*(rv-.5)+.047*(hatch-.5);
  float band=fract(bar);
  float blue=smoothstep(.20,.39,band)*fallstep(.73,.92,band)*smoothstep(.11,.26,t)*fallstep(.86,1.,z);
  vec3 c=mix(vec3(.014,.012,.016),vec3(.055,.045,.042),.42+.28*local+.11*cos(6.28*bar));
  if(dx<0.){
   vec3 azure=mix(vec3(.006,.029,.14),vec3(.23,.51,.78),smoothstep(.36,.79,band));
   c=mix(vec3(.006,.009,.019),azure*(.52+.62*max(0.,dot(L,N))),blue);
  }
  c=mix(vec3(.13,.111,.093),c,smoothstep(.08,.24,t));
  float soft=bell((z-.95*L.x-.55*L.z)/.45);
  c=c*diffuse+vec3(.79,.9,1.)*(.057*sheen.x+.025*sheen.y)*(.57+.8*soft);
  c+=vec3(.033,.039,.055)*soft*(.32+.65*local)*max(.08,L.y);
  c*=1.+strands*(.51*hatch-.32)+.11*line*fl+.19*endN;
  float silk=bell((ram+.11+.06*endN)/.12);
  c+=vec3(.056,.063,.073)*silk*(.18+sheen.x)*(.16+grain)*fl;
  c+=vec3(.12,.119,.107)*smoothstep(-.025,.006,rim)*(.22+.75*rv);
  c*=.67+.32*local+.28*rv+fl*(.21*(ridge-.5)+.28*(grain-.5));
  c*=1.-.55*exp(-a*91.);
  if(uLightMode==3)c+=vec3(.135,.091,.055)*(.24+f.edge+(dx<0.?blue:0.))*(.5+.53*hatch);
  bg=mix(bg,c,mask);
 }
 // Keratin section
 float r=mix(.00943,.0082,smoothstep(-1.04,-.98,z))*(1.-.88*sat(.5+.5*z));
 float b=dx/r;
 float shine=bell((b-.47*L.x)/.22);
 vec3 ker=mix(vec3(.64,.49,.29),vec3(.037,.024,.019),smoothstep(-1.16,-.87,z));
 ker=ker*(.34+.55*sqrt(max(0.,1.-b*b))+.23*b*L.x)+.13*shine*max(.08,L.y);
 ker*=.47+.53*smoothstep(-1.24,-1.224,z);
 ker+=vec3(.13,.096,.065)*bell((z+1.235)/.0024);
 bg=mix(bg,ker,edgeJ(a-r,px*.69)*edgeJ(max(-1.24-z,z-1.),px));
 // Glass-headed dress pin, tapered nickel shaft
 vec2 pin=p-vec2(.681,-.618);
 pin=rot2(-.088)*pin;
 vec2 d=rot2(-.088)*castDir;
 float rr=.008*sat((1.04-pin.y)/.205);
 float ht=mix(.043,0.,sat(pin.y/1.04));
 vec2 ps=pin+ht*d;
 bg*=1.-.54*edgeJ(abs(ps.x)-rr,.003+ht*.34)*step(0.,ps.y)*edgeJ(ps.y-1.04,.006);
 bg*=1.-.61*edgeJ(length(pin+.043*d)-.043,.018);
 float u=pin.x/max(.0001,rr);
 float blur=min(1.,px/max(rr,.0001));
 vec3 nickel=vec3(.017,.019,.028)+vec3(.94,.98,1.)*((1.42-1.11*blur)*bell((u-.28*L.x)/(.19+.19*blur))+.29*bell((u+.72)/.16));
 bg=mix(bg,nickel,fibreCoverage(pin.x/px,2.*rr/px)*step(0.,pin.y)*edgeJ(pin.y-1.04,px));
 float radius=length(pin)/.043;
 vec3 n=vec3(pin.x/.043,sqrt(max(0.,1.-radius*radius)),pin.y/.043);
 vec3 l=vec3(rot2(-.088)*L.xz,L.y).xzy;
 vec3 bead=vec3(.54,.009,.005)*(.14+max(0.,dot(n,l))+.27*pow(sat(radius),5.));
 bead+=vec3(.19,.042,.021)*bell((n.y-.28)/.14)+vec3(.24,.065,.03)*bell((dot(n,l)+.48)/.16);
 bead+=vec3(2.)*pow(sat(dot(n,normalize(l+vec3(0,1,0)))),120.);
 return mix(bg,bead,edgeJ(length(pin)-.043,px));
}
void main(){
 FeatherVaneSpec s=featherVaneSpec();
 s.leadWidth=.66;s.bow=.123;s.arch=.105;s.camber=.208;s.splitVary=1.;s.rachisWidth=.0082;
 s.calamus=.24;s.seed=7.2;s.splitWidth=3.7;s.splitStart=.29-.21*sat(uOpen);
 s.leadAngle=vec2(47.,33.);s.trailAngle=vec2(66.,47.);s.barbCurve=.48;
 float phase=TAU*fract(uTime/3.);
 vec3 L=normalize(vec3(.92*cos(phase),.84,-.51+.93*sin(phase)));
 if(uLightMode==2)L=normalize(vec3(1.,.23,.41*sin(phase)));
 if(uLightMode==3)L=normalize(vec3(.61*cos(phase),.25,-1.));
 bool macro=uCamMode==1;
 px=(macro?.92:2.68)/min(uResolution.x,uResolution.y*1.33333);
 s.footprint=px;
 vec3 c=vec3(0.);
 for(int j=0;j<4;j++){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution+rot2(float(j)*PI*.5)*vec2(.375,.125))*px;
 vec2 p=vec2(dot(uv,vec2(.665,.74685)),dot(uv,vec2(.74685,-.665)))+(macro?vec2(-.12,.23):vec2(.115,-.097));
 c+=.25*specimen(p,L,s);
 }
 // ACES fit by Krzysztof Narkowicz
 c=max(c,vec3(.001));
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
