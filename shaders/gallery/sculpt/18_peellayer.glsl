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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-12-facetnoise
// 12 · facetNoise — piecewise-linear ("low-poly") noise with exact facets
//
// Models: crumpled sheet material (foil, paper, sheet metal) and every other
// surface made of flat planes meeting at sharp creases. A crumpled sheet cannot
// stretch, so it buckles into flat facets joined by straight folds; the folds
// come at every size, the small ones nested inside the big ones.
//
// The idea: random values sit on lattice vertices and are interpolated
// *linearly* over the tetrahedra of that lattice. Inside one tetrahedron the
// field is an exact affine function, so `d - k * h` (or `p.y - k * h`) has truly
// planar faces, and the field is continuous, so faces meet at crisp creases.
// Every addition below (octaves, folding) is closed under "continuous and
// piecewise linear": sums, constant scaling and |x| of PL fields are PL.
//
// Lattice: the cubic lattice skewed by F3 = 1/3 (as in simplex noise) is the
// body-centred-cubic Delaunay tessellation. Its six tetrahedra per cell are
// congruent and nearly regular (edges sqrt(3)/2 and 1, ratio 1.15), which
// removes the long sliver triangles of the unskewed Kuhn split (edge ratio
// 1.73). Each octave is rotated by a further irrational rotation, so the overlay
// of octaves has creases in many directions and no visible grid.
//
//   one octave, cross-section:        folded octave (fold = 1):
//        /\        ___                    /\    /\  /\ .
//   ____/  \__/\__/   \___             __/  \/\/  \/  \___
//   flat facets, creases at tet faces  extra sharp ridge/valley on each v = .5 plane
//
// Exact by-products (free, they fall out of the barycentrics):
//   * gradient — sum of per-tet constant gradients: the facet normal of
//     y = k h(x, z) is normalize(vec3(-k grad.x, 1, -k grad.z)).
//   * crease distance — inside a tetrahedron the distance to face i is
//     lambda_i / |grad lambda_i|, and on the BCC lattice |grad lambda_i| = sqrt(2)
//     for all four faces. A facet of the summed field is the intersection of the
//     octave tets (a convex polytope), so the min over octaves is exact.
//   * crease sharpness — a lattice plane is a crease everywhere, but its kink
//     varies from strong to nil; drawing every lattice plane as a crease would
//     paint the lattice. One extra hash (the far corner of the tet beyond the
//     nearest face) gives the true slope change there, so wear follows real folds.
//
// No bevel knob: rounding a crease needs the neighbouring facet's plane and
// would bend the facets near it. `fold` is the planarity-safe sharpness control:
// it adds V-shaped ridges/valleys along each octave's mid iso-plane. `crease`/`sharp`
// are for subtle wear (roughness), not for drawing lines: a painted line along every
// crease reads as a wire-frame outline, not as a fold.
//
// Spec (FacetNoiseSpec)
//   scale      octave-0 lattice frequency, cells / unit (0.3..30). Facets ~0.6/scale wide.
//   octaves    1..4. Each octave nests smaller facets inside the larger ones.
//   lacunarity frequency ratio per octave (1.7..3); irrational-ish values avoid alignment.
//   gain       amplitude ratio per octave (0.2..0.7). Low gain = big clean planes with
//              faint crinkle, high gain = uniform rubble.
//   fold       0..1 blend toward |2v - 1| folding per octave (see above).
//   slice      unit normal of the surface the field is evaluated on (the sampling plane
//              for heightfields, the base normal for displacements) or vec3(0) for 3D.
//              Crease distances are then measured inside that plane, so crease lines
//              have constant width on the surface regardless of how tets cut it.
//   seed       any float; shifts the lattice.
//   Zero-safety: gain = 0, fold = 0 are safe (single octave / no folds).
//   > 0 required: scale, lacunarity; octaves >= 1.
// Result (FacetNoise)
//   h       0..1 height, normalised by the octave amplitude sum.
//   grad    exact gradient dh/dp (piecewise constant; units 1/length).
//   id      0..1 id of the facet of the *summed* field (changes across every crease).
//   crease  distance (p units) to the nearest crease of any octave, in the slice plane.
//   sharp   slope change of h across that nearest crease (1/length): 0 = invisible
//           lattice plane, large = hard fold. Multiply by the caller's height scale.
// Cost: 5 hash13 per octave — the four tet corners (nothing hashed twice) plus the
// far corner behind the nearest face for `sharp`. No noise calls.
// Marching: |grad h| <= facetNoiseLip(spec) = 2 (1 + fold) sum(a_k f_k) / sum(a_k),
//   f_k the octave frequencies, a_k the amplitudes (exact per-octave maximum on the BCC
//   tets: |sum_{k in S} grad lambda_k| <= 2 lattice units; (1 + fold) bounds the fold slope).
//   A heightfield p.y - k h with base distance d: return (d - k h) / sqrt(1 + (k L)^2).
//
// v3 changes: API and output unchanged (append-only: facetNoiseLip). The bound above is now
//   provided as a function and verified numerically, with the exact-gradient claim, by
//   tests/12_facetnoise__gradcheck.glsl (analytic grad vs central FD, 0 failures off creases).
//   Supported extremes: scale 0.3..30, octaves 1..4, lacunarity 1.7..3, gain 0..0.7,
//   fold 0..1 (0 = off, exact). Recommended STEP_SCALE: 1 with the bound above (.9 margin).

struct FacetNoiseSpec {
    float scale;
    int   octaves;
    float lacunarity;
    float gain;
    float fold;
    vec3  slice;
    float seed;
};

FacetNoiseSpec facetNoiseSpec() { return FacetNoiseSpec(1., 3, 2.31, .45, 0., vec3(0), 0.); }

struct FacetNoise { float h; vec3 grad; float id; float crease; float sharp; };

const int   FACETNOISE_MAX_OCTAVES = 4;

// Global Lipschitz constant of h(p) for the spec (exact upper bound, see "Marching").
float facetNoiseLip(FacetNoiseSpec s) {
    float f = s.scale, a = 1., num = 0., den = 0.;
    for (int k = 0; k < FACETNOISE_MAX_OCTAVES; k++) {
        if (k >= s.octaves) break;
        num += a * f; den += a; f *= s.lacunarity; a *= s.gain;
    }
    return 2. * (1. + clamp(s.fold, 0., 1.)) * num / max(den, 1e-6);
}

const float FACETNOISE_SKEW = 1. / 3.;                                   // F3: cubic -> BCC tetrahedra
const float FACETNOISE_SQRT2 = 1.41421356;
const mat3  FACETNOISE_ROT = mat3(.36, .48, -.8, -.8, .6, 0., .48, .64, .6);   // orthonormal, no rational axis
const vec3  FACETNOISE_SEED = vec3(17.13, 31.71, 5.37);
const vec3  FACETNOISE_OCTAVE_SHIFT = vec3(3.71, 9.13, 6.29);           // decorrelates octave origins

struct FacetNoise_Octave { float v; vec3 grad; float id; float edge; float kink; };

// One octave in its own lattice space x. n = slice normal in x space.
// edge = distance to the nearest tet face, measured in the slice plane, x units;
// kink = slope change of v across that face, 1/x units.
FacetNoise_Octave facetNoise_octave(vec3 x, vec3 n) {
    vec3 s = x + dot(x, vec3(FACETNOISE_SKEW));                          // skewed space: tets are Kuhn tets
    vec3 i = floor(s), f = s - i;
    // Cyclic rank with ONE strict comparison (z > x; the others >=). With three non-strict
    // tests an exact tie f.x == f.y == f.z gives g = (1,1,1), i1 = 0, i2 = 1 and barycentric
    // weights outside [0,1]; the strict test resolves every tie as x >= y >= z.
    vec3 g = vec3(step(f.yz, f.xy), 1. - step(f.z, f.x)), l = 1. - g;
    vec3 i1 = min(g, l.zxy), i2 = max(g, l.zxy);                         // largest axis, two largest axes
    float fa = dot(f, i1), fb = dot(f, i2 - i1), fc = dot(f, 1. - i2);   // f sorted: fa >= fb >= fc
    vec4 lam = vec4(1. - fa, fa - fb, fb - fc, fc);                      // barycentrics
    vec4 hv = vec4(hash13(i), hash13(i + i1), hash13(i + i2), hash13(i + 1.));

    FacetNoise_Octave o;
    o.v = dot(lam, hv);
    vec3 gs = (hv.y - hv.x) * i1 + (hv.z - hv.y) * (i2 - i1) + (hv.w - hv.z) * (1. - i2);
    o.grad = gs + FACETNOISE_SKEW * (gs.x + gs.y + gs.z);               // chain rule through the (symmetric) skew
    o.id = fract(dot(hv, vec4(.7548, .5698, .3141, .8619)) * 13.7);

    // grad(lambda_k) in skew space: -i1, 2i1-i2, 2i2-i1-1, 1-i2 (component sums -1, 0, 0, 1);
    // its x-space length is sqrt(2) for all k, minus whatever points along n.
    vec4 gn = vec4(-dot(i1, n), dot(2. * i1 - i2, n), dot(2. * i2 - i1 - 1., n), dot(1. - i2, n))
            + FACETNOISE_SKEW * (n.x + n.y + n.z) * vec4(-1, 0, 0, 1);
    vec4 e = lam * inversesqrt(max(2. - gn * gn, 1e-4));
    o.edge = min(min(e.x, e.y), min(e.z, e.w));

    // The tet across the nearest face shares three corners; its fourth corner `far`
    // (barycentrics w in this tet) differs from this plane's extrapolation by a value
    // step, and the slope change across the face is that step times |grad lambda| = sqrt(2).
    vec3 far; vec4 w;
    if      (o.edge == e.x) { far = i + 1. + i1;      w = vec4(-1, 1, 0, 1); }
    else if (o.edge == e.y) { far = i + i2 - i1;      w = vec4(1, -1, 1, 0); }
    else if (o.edge == e.z) { far = i + 1. + i1 - i2; w = vec4(0, 1, -1, 1); }
    else                    { far = i + i2 - 1.;      w = vec4(1, 0, 1, -1); }
    o.kink = FACETNOISE_SQRT2 * abs(hash13(far) - dot(w, hv));
    return o;
}

FacetNoise facetNoise(vec3 p, FacetNoiseSpec s) {
    FacetNoise r = FacetNoise(0., vec3(0), 0., 1e9, 0.);
    mat3 B = mat3(1);                                                    // accumulated octave rotation
    float freq = s.scale, amp = 1., norm = 0.;
    for (int k = 0; k < FACETNOISE_MAX_OCTAVES; k++) {
        if (k >= s.octaves) break;
        vec3 n = B * s.slice;
        FacetNoise_Octave o = facetNoise_octave(freq * (B * p) + s.seed * FACETNOISE_SEED + float(k) * FACETNOISE_OCTAVE_SHIFT, n);
        float side = o.v < .5 ? -1. : 1.;
        float v = mix(o.v, 1. - abs(2. * o.v - 1.), s.fold);
        float dvdo = mix(1., -2. * side, s.fold);                        // d(folded)/d(raw)
        float kink = o.kink * abs(dvdo);
        if (s.fold > 0.) {                                               // the fold plane is a crease too
            vec3 gt = o.grad - dot(o.grad, n) * n;
            float gl = sqrt(max(dot(gt, gt), 1e-8)), ef = abs(o.v - .5) / gl;
            if (ef < o.edge) { o.edge = ef; kink = 4. * s.fold * gl; }   // dv'/dv jumps by 4 fold
            o.id = fract(o.id + .5 * max(side, 0.));
        }
        float edge = o.edge / freq;
        r.h += amp * v;
        r.grad += amp * dvdo * freq * (transpose(B) * o.grad);
        r.id = fract(r.id + o.id);
        if (edge < r.crease) { r.crease = edge; r.sharp = kink * amp * freq; }
        norm += amp;
        freq *= s.lacunarity; amp *= s.gain; B = FACETNOISE_ROT * B;
    }
    r.h /= norm; r.grad /= norm; r.sharp /= norm;
    return r;
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-18-peellayer
// 18 · peelLayer — a two-coat paint system failing over corroding steel
// Needs: 12_facetnoise (craquelure cells).
//
// Models paint on steel left outdoors. Water gets under the film at damage and
// at edges; rust creeps under the paint from there. Rust occupies more volume
// than the steel it eats, so it pushes the film up from beneath: near a failed
// edge the paint rides up on a wedge of underfilm rust, rising smoothly from the
// hinge line to the broken edge. The film then lets go in flakes. Each coat fails
// at its own front, so a band of primer (varying in width, sometimes none) shows
// between topcoat and bare metal. Ahead of the front the topcoat crazes into a
// fine polygonal crack network that cuts through to the primer; elsewhere moisture
// under the film raises low blisters, some of which have burst, showing rust.
//
//   section through a failure front (lift exaggerated):
//          topcoat ______________           blister            burst blister
//   _______________|  primer ____\ curl       __                 _    _
//   ______primer___|_________|____\         _/  \_            __/ \__/ \__
//   ////// steel //////////// rust  \_  bare rust: pits, scale ///  rust mound ///
//                                wedge
// Failure field F = 4 octaves of smooth value noise (rotated octaves: irregular,
// rounded, ragged-at-small-scale outlines; no straight facet edges) + exposure.
// Topcoat fails where F > tT, primer where F > tT + band. Signed front distances
// e = (t - F) / |grad F| (first-order exact at the front; |grad F| floored so e
// stays a bound away from it).
//
// Geometry (all heights over the caller's base distance d; one solid, no gaps):
//   rust       bare metal: crusty scale and pits, the pits deeper away from the front,
//              a slight bloom at the front.
//   coats      primer solid up to L + primer, topcoat up to L + primer + topcoat, each
//              cut off by a vertical wall at its own front (two visible steps).
//   curl       L: lift of the film within curlWidth of the primer front, 0 with zero
//              slope at the hinge, rising quadratically to `curl` at the broken edge.
//              The space under the lifted film is filled by the rust wedge (a true
//              undercut would leave flakes smaller than curlWidth floating and could
//              not be bounded); the wedge shows as rust at the base of the edge wall.
//   craquelure through the topcoat in a zone `crack` wide ahead of the topcoat front:
//              slots along the .5 iso-surface of a 1-octave facetNoise (closed polygonal
//              cells), width growing toward the front, vertical walls (exact distance).
//   blisters   smooth low domes of film (zero slope at the rim); `burst` of them lost
//              their cap: a ragged hole through both coats over a rust mound.
//   creep      rust staining under the film near fronts and blisters (material only).
//   stains     peelLayerStain(): run-off below bare areas (material only).
//
// v3 changes
//   * failure field: smooth 3-octave value noise (v2: facetNoise = shard-like polygon
//     flakes); band width varies along the front (v2: constant-width orange outline).
//   * curl: the lifted film sits on a solid rust wedge (v2: shell with a gap under it,
//     abrupt wedge, floating small flakes); lift has zero slope at the hinge.
//   * coats are two separate solids with vertical walls (two steps at the broken edge).
//   * craquelure: CSG slots with vertical walls through the topcoat, width tapering with
//     the zone (v2: constant-width grooves cut by height = scratched look); crazing grows
//     in with amount (none at amount 0).
//   * blisters: smooth domes (v2: paraboloid with a kink = button); burst ones are ragged
//     holes over a rust mound (v2: round hole).
//   * rust: scale crust + pits + bloom (v2: pits only); amount maps 0 = intact everywhere
//     .. 1 = fully stripped everywhere.
//   * Result appends `rust` (0..1, bare or underfilm rust at the surface) and `pit`
//     (0..1 pit depth, for darkening).
//
// Spec (PeelLayerSpec), units = scene length
//   primer, topcoat  coat thicknesses (0..~.01 at scene scale 1)
//   scale       failure field frequency (flakes ~ .5/scale wide)
//   amount      0 intact .. 1 fully stripped (monotonic, not an area fraction)
//   band        mean primer band width in F units (0..1); varies 0..2x along fronts
//   exposure    weight of the caller's exposure mask on F (0 = ignore it; 0..1). Pass the
//               mask's gradient to the 5-argument peelLayer() when it is steeper than ~scale.
//   curl        lift of the film at the broken edge (0..2 x (primer+topcoat))
//   curlWidth   width of the lifting rim (> 0; keep curl/curlWidth <= .3)
//   crack       width of the crazed zone ahead of the topcoat front (0 = none)
//   crackScale  craquelure cell size (> 0)
//   blister     0..1 blister density      blisterSize  blister radius (> 0; also sets pit size)
//   burst       0..1 share of burst blisters
//   pit         rust relief depth on bare metal (0 = smooth rust)
//   creep       rust creep reach under the film (material only)
//   seed
//   Zero-safety (0 = feature off): primer, topcoat (both 0 = no film), amount, band,
//   exposure, curl, crack, blister, burst, pit, creep.
//   > 0 required: scale, curlWidth, crackScale, blisterSize; peelLayerStain's len.
// Result (PeelLayer)
//   d        distance (a bound: |grad| <= 1 with the internal slope scaling; STEP_SCALE <= .9)
//   coat     0 bare / rust, 1 primer, 2 topcoat (float; a geometric choice: which solid
//            is nearest, so it switches only at real edges)
//   edge     distance to the nearest coat front      crack   0..1 in a craquelure slot
//   blister  0..1 on a blister dome                   creep   0..1 rust creep under film
//   lift     film lift (curl + dome)                  rust    0..1 bare/underfilm rust
//   pit      0..1 pit depth on bare rust
// Inputs: d (base SDF of the bare object), p, exposure 0..1 (where failure starts:
//   edges, seams, where water sits; 0 if unused).
// Cost: 4 noised + 6 vnoise + 1 hash33; +facetNoise 1 octave (5 hash13) in the crazed zone.
//   Stain helper: 3 more field evaluations (material only).
// Far from the surface callers may return d - (primer + topcoat + curl + .15 blisterSize + pit).

struct PeelLayerSpec {
    float primer; float topcoat;
    float scale; float amount; float band; float exposure;
    float curl; float curlWidth;
    float crack; float crackScale;
    float blister; float blisterSize; float burst;
    float pit; float creep; float seed;
};
PeelLayerSpec peelLayerSpec() {
    return PeelLayerSpec(.004, .003, 2., .4, .08, .4, .006, .05, .04, .02, .3, .03, .4, .003, .06, 0.);
}

struct PeelLayer { float d; float coat; float edge; float crack; float blister; float creep; float lift;
                   float rust; float pit; };

const float PEEL_BLISTER_CELL = 3.;     // blister cell = 3 radii; with +-.15 cell jitter a blister stays in its cell
const float PEEL_BLISTER_RISE = .14;    // dome height / radius
const float PEEL_CRACK_WIDTH = .05;     // crack half width at the front / crack cell
// Front distances e = (t - F)/|grad F| have |grad e| = 1 at the front but more where |grad F|
// itself changes fast (a steep exposure mask); every use of e is scaled by this factor.
const float PEEL_E_SAFE = .5;
const mat3  PEEL_ROT = mat3(.36, .48, -.8, -.8, .6, 0., .48, .64, .6);

// Failure field: returns (F, |grad F| floored). gradE = the caller's exposure gradient
// (vec3(0) when unknown: then the mask must vary slowly against the noise, ~ scale).
vec2 peelLayer_fieldG(vec3 p, float exposure, vec3 gradE, PeelLayerSpec s) {
    vec3 x = p * s.scale + s.seed * vec3(1.7, 9.2, 3.1);
    mat3 M = mat3(s.scale);
    float v = 0., a = 1., norm = 0.;
    vec3 g = vec3(0);
    for (int k = 0; k < 4; k++) {
        vec4 n = noised(x);
        v += a * n.x; g += a * (transpose(M) * n.yzw); norm += a;
        x = PEEL_ROT * x * 2.13 + 5.3; M = PEEL_ROT * M * 2.13; a *= .5;
    }
    // + slope of the varying primer band (15.6 band scale bounds it), so both fronts' e stay bounds
    float gl = length(g / norm + s.exposure * gradE) + 15.6 * s.band * s.scale;
    return vec2(v / norm + s.exposure * exposure, max(gl, .35 * s.scale));
}
vec2 peelLayer_field(vec3 p, float exposure, PeelLayerSpec s) { return peelLayer_fieldG(p, exposure, vec3(0), s); }
float peelLayer_tT(PeelLayerSpec s) { return mix(1.02 + s.exposure, -.02 - s.band * 1.75, sat(s.amount)); }

// exposureGrad: gradient of the exposure mask (world^-1); the 4-argument form assumes 0.
float skinHeight, surfaceID;
PeelLayer peelLayer(float d, vec3 p, float exposure, vec3 exposureGrad, PeelLayerSpec s) {
    PeelLayer r = PeelLayer(d, 0., 0., 0., 0., 0., 0., 0., 0.);
    vec2 F = peelLayer_fieldG(p, exposure, exposureGrad, s);
    float tT = peelLayer_tT(s);
    // primer band varies along the front, from none (both coats lost together) to 2x
    float band = 2. * s.band * smoothstep(.35, .85, vnoise(p * s.scale * 1.3 + 7.));
    float eT = (tT - F.x) / F.y, eP = (tT + band - F.x) / F.y;           // signed distances to the fronts (+ = coated)
    if (s.primer <= 0.) eP = eT;                                         // no primer: no primer band either
    r.edge = min(abs(eT), abs(eP));

    // Bare metal: rust crust and pits (deeper away from the front), a bloom at the front.
    float age = sat(-eP / s.curlWidth);
    float fP = 1. / s.blisterSize;
    float pits = smoothstep(.45, .95, vnoise(p * fP + 3.1));
    float crust = vnoise(p * fP * .55 + 11.);
    float grain = vnoise(p * fP * 2.7 + 5.);                             // crumbly scale texture
    float R = s.pit * ((.3 + .45 * crust + .5 * grain) * (1. - .4 * age) - 1.1 * pits * age);
    // slope bound: crust .45 * 2 * .55 fP, grain .5 * 2 * 2.7 fP, pits 1.1 * 3 * 2 fP, age 1.6 / (curlWidth E)
    float LR = s.pit * (9.8 * fP + 1.6 / (s.curlWidth * PEEL_E_SAFE));
    r.pit = pits * age;

    // Blisters: one per cell at most, radius <= 1/3 cell, centre jittered +-.15 cell.
    float dome = 0., cutB = -1e9, mound = 0.;
    if (s.blister > 0.) {
        float cs = PEEL_BLISTER_CELL * s.blisterSize;
        vec3 cell = floor(p / cs), h = hash33(cell + s.seed + 2.);
        if (h.x < s.blister) {
            float rb = s.blisterSize * (.5 + .5 * h.y);
            vec3 c = cs * (cell + .5 + .3 * (h - .5));
            float db = length(p - c);
            float u = sat(1. - db * db / (rb * rb));
            float sound = sat(eT / s.curlWidth);                               // blisters only in sound film
            dome = PEEL_BLISTER_RISE * rb * u * u * sound;
            r.blister = u * sound;
            if (h.z < s.burst) {                                             // burst: ragged hole, rust mound
                float rc = .55 * rb * sound * (1. + .2 * (vnoise(p * 3. / rb) - .5));
                cutB = (rc - db) / 2.3;                                      // |grad| <= 1 + .66 rag + .57 sound
                mound = .6 * dome;
            }
        }
    }
    R += mound;
    LR += .6 * 1.54 * PEEL_BLISTER_RISE;
    float metal = (d - R) / sqrt(1. + LR * LR);

    // No film at all (both coats 0 would leave a zero-thickness sheet).
    if (s.primer + s.topcoat <= 0.) { r.d = metal; r.rust = 1.; r.creep = 1.; return r; }

    // Curl: lift rising from the hinge (eP = curlWidth) to the broken edge, solid underneath.
    float k = sat(1. - eP / s.curlWidth);
    float vary = smoothstep(.25, .75, vnoise(p * s.scale * 1.7 + 4.));
    float lift = s.curl * vary * k * k;
    r.lift = lift + dome;
    float Hp = lift + s.primer + dome, Ht = Hp + s.topcoat;
    float LF = s.curl * (2. / (s.curlWidth * PEEL_E_SAFE) + 10.2 * s.scale) + 1.54 * PEEL_BLISTER_RISE;
    float kF = sqrt(1. + LF * LF);
    float primerL = max(max((d - Hp) / kF, -eP * PEEL_E_SAFE), cutB);
    float topL = s.topcoat > 0. ? max(max((d - Ht) / kF, -eT * PEEL_E_SAFE), cutB) : 1e9;

    // Craquelure ahead of the topcoat front: slots through the topcoat, closed polygonal cells.
    float zone = s.crack > 0. && s.topcoat > 0. ? sat(1. - eT / s.crack) * sat(8. * s.amount) : 0.;
    if (zone > 0.) {
        FacetNoiseSpec c = facetNoiseSpec();
        c.scale = 1. / s.crackScale; c.octaves = 1; c.seed = s.seed + 9.;
        FacetNoise cf = facetNoise(p, c);
        float dist = abs(cf.h - .5) / max(length(cf.grad), 1e-3);
        float hw = PEEL_CRACK_WIDTH * s.crackScale * zone * zone;
        topL = max(topL, hw - dist);
        r.crack = zone * sat(1. - dist / (hw + .3 * PEEL_CRACK_WIDTH * s.crackScale)) * step(0., eT);
    }

    float film = min(primerL, topL);
    surfaceID = topL <= 0. ? 2. : primerL <= 0. ? 1. : 0.;
    skinHeight = surfaceID > 1.5 ? Ht : surfaceID > .5 ? Hp : R;
    r.d = min(metal, film);
    r.coat = topL <= min(primerL, metal) ? 2. : (primerL <= metal ? 1. : 0.);
    // the face of the wall below the lifted film is the rust wedge
    if (r.coat == 1. && d < .85 * lift) r.coat = 0.;
    r.rust = r.coat < .5 ? 1. : 0.;
    r.creep = r.coat < .5 ? 1. : max(s.creep > 0. ? sat(1. - eP / s.creep) : 0., cutB > -1e8 ? r.blister : 0.);
    return r;
}
PeelLayer peelLayer(float d, vec3 p, float exposure, PeelLayerSpec s) { return peelLayer(d, p, exposure, vec3(0), s); }

// Rust run-off streaks below failures: 0..1, fading over `len` below the bare edge.
// Samples the primer front at 1/3, 2/3 and all of `len` above p (ex = the caller's
// exposure at those points): sample height + signed front distance there estimates
// how far above p the bare metal starts; continuous, so streak heads and tails are soft.
float peelLayerStain(vec3 p, vec3 up, float len, vec3 ex, PeelLayerSpec s) {
    float tP = peelLayer_tT(s) + s.band, rise = 1e9;
    for (int i = 1; i <= 3; i++) {
        float y = len * float(i) / 3.;
        vec2 F = peelLayer_field(p + up * y, ex[i - 1], s);
        rise = min(rise, y + max((tP - F.x) / F.y, -.5 * y));
    }
    float st = sat(1. - rise / len);
    return st * st;
}


// Weathered closed-head drum, in half metres. Film sampled on the shell.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float sqr(float a){return a*a;}
float bung(vec3 p,float size){
    p/=size;
    float r=length(p.xz);
    float socket=length(vec2(r-.075,p.y-.005))-.012;
    float cap=sdCylinder(p-vec3(0,.011,0),.058,.009)-.003;
    vec2 q=abs(p.xz);
    float hex=max(q.x,dot(q,vec2(.5,.8660254)));
    cap=max(cap,min(.013-p.y,.036-hex));
    return min(socket,cap)*size;
}
vec2 drum(vec3 p){
    float r=length(p.xz),y=abs(p.y);
    float d=sdCylinder(p,.561,.835)-.009;
    float rib=length(vec2(r-.559,abs(y-.292)))-.032;
    d=smin(d,rib,.025);
    float ring=length(vec2(r-.568,y-.854))-.019;
    d=min(d,min(ring,length(vec2(max(abs(r-.559)-.003,0.),max(abs(y-.84)-.012,0.)))-.009));
    float plug=min(bung(p-vec3(-.325,.844,.19),1.),bung(p-vec3(.362,.844,-.201),.62));
    return plug<d?vec2(plug,1.):vec2(d,0.);
}
vec3 drumN(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.0004;
    return normalize(k.xyy*drum(p+k.xyy*e).x+k.yyx*drum(p+k.yyx*e).x+
      k.yxy*drum(p+k.yxy*e).x+k.xxx*drum(p+k.xxx*e).x);
}
float shadow(vec3 p,vec3 l){
    float t=.003,s=1.;
    for(int i=0;i<46;i++){
        float d=drum(p+t*l).x;
        s=min(s,5.*d/t);
        if(d<.00012||t>3.)break;
        t+=max(d*.9,.001);
    }
    return smoothstep(0.,1.,s);
}
float damage(vec3 p){
    float y=abs(p.y);
    return sat(.12+.49*exp(-sqr((y-.292)/.038))+.53*smoothstep(.755,.869,y)
        +.24*smoothstep(.55,.87,-p.y)+.26*smoothstep(.82,.85,p.y)*smoothstep(.25,.56,length(p.xz))
        +.23*vnoise(p*vec3(19,3,19))+.115*(vnoise(p*79.)-.5)+.07*(vnoise(p*234.)-.5));
}
PeelLayer enamel(vec3 p){
    PeelLayerSpec s=peelLayerSpec();
    s.scale=3.2;s.seed=2.7;s.amount=.419;s.band=.039;
    s.primer=.0017;s.topcoat=.0019;s.curl=.007;s.curlWidth=.029;
    s.blisterSize=.016;s.crack=.028;s.crackScale=.032;s.pit=.0012;
    vec3 q=p+.0017*(vec3(vnoise(p*98.),vnoise(p*112.+4.),vnoise(p*123.+6.))-.5);
    PeelLayer a=peelLayer(0.,q,damage(q),s);
    skinHeight*=smoothstep(-.873,-.863,p.y);
    a.coat=surfaceID;
    return a;
}
// Test the film in a narrow interval around the steel. Stop on vertical chip walls too.
float filmGap(vec3 p){
    vec2 shell=drum(p);
    if(shell.y>.5 || shell.x>.014)return shell.x;
    enamel(p);
    return shell.x-skinHeight;
}
float chipShadow(vec3 p,vec3 L){
    float v=1.;
    for(int i=1;i<=8;i++){
        float u=float(i),d=.001*u+.00039*u*u;
        float gap=filmGap(p+L*d);
        v=min(v,sat(4.*gap/d));
        if(v<=0.)break;
    }
    return v;
}
vec3 sampleDrum(vec2 pos){
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.036,.314,.56):vec3(0,-.012,0);
    vec3 view=normalize(macro?vec3(.32,.18,1):vec3(.22,.365,1));
    vec3 right=normalize(cross(vec3(0,1,0),view)),up=cross(view,right);
    vec2 uv=(pos-.5*uResolution)/uResolution.y;
    vec3 ro=target+view*(macro?1.55:4.6);
    vec3 rd=normalize(-view+(right*uv.x+up*uv.y)*(macro?.29:.51));
    float phase=TAU*fract(uTime/3.);
    float ang=1.27*cos(phase);
    vec3 L=normalize(vec3(sin(ang),.84+.33*sin(phase),cos(ang)));
    if(uLightMode==2)L=normalize(vec3(-1,.29,.12));
    if(uLightMode==3)L=normalize(vec3(.6,1,-.87));
    float t=macro?.65:3.45;
    vec2 hit;
    float previous=t;
    for(int i=0;i<180;i++){
        vec3 b=ro+rd*t;
        hit=drum(b);
        if(t>6.)break;
        if(hit.x<.015){
            float gap=filmGap(b);
            if(gap<.00008){
                for(int j=0;j<5;j++){
                    float m=.5*(previous+t);
                    if(filmGap(ro+rd*m)<.00008)t=m;else previous=m;
                }
                hit=vec2(0.,drum(ro+rd*t).y);
                break;
            }
            previous=t;
            t+=clamp(.52*gap,.00038,.0016);
        }else{
            previous=t;
            t+=max((hit.x-.014)*.95,.001);
        }
    }
    float floorT=(-.873-ro.y)/min(-.001,rd.y);
    bool ground=t>=floorT||hit.x>.00015;
    vec3 p=ro+rd*(ground?floorT:t);
    vec3 N=ground?vec3(0,1,0):drumN(p),n=N;
    float localShadow=1.,ao=1.,shine=.04,gloss=45.;
    vec3 base;
    if(ground){
        float r=max(length(p.xz)-.57,0.);
        ao=(.15+.85*(1.-exp(-6.*r)))*(.18+.82*exp(-.24*r));
        float grit=.45*vnoise(p.xz*3.)+.27*vnoise(p.xz*23.)+.28*vnoise(p.xz*210.);
        base=vec3(.082,.088,.094)*(.48+grit+.13*(vnoise(p.xz*426.)-.5));
    }else{
        PeelLayer a=enamel(p);
        float h=skinHeight;
        float wall=smoothstep(.00025,.0014,h-drum(p).x);
        localShadow=.09+.91*chipShadow(p+.00042*N,L);
        vec3 X=normalize(cross(N,abs(N.y)>.9?vec3(0,0,1):vec3(0,1,0))),Y=cross(N,X);
        float e=macro?.00065:.00155;
        enamel(p+e*X);float dx=skinHeight;
        enamel(p-e*X);dx-=skinHeight;
        enamel(p+e*Y);float dy=skinHeight;
        enamel(p-e*Y);dy-=skinHeight;
        float scale=vnoise(p*55.)*.42+.33*vnoise(p*143.)+.25*vnoise(p*398.);
        float grit=vnoise(p*490.);
        vec3 bump=vec3(grit-.5,vnoise(p*386.+9.)-.5,vnoise(p*466.+3.)-.5);
        n=normalize(N-(X*dx+Y*dy)/(.0004+2.*e)+bump*(a.coat<.5?.85:.12));
        float fade=vnoise(p*6.+11.);
        vec3 rust=mix(vec3(.031,.009,.006),vec3(.32,.075,.018),smoothstep(.31,.85,scale+.34*fade-.18*a.pit-.18*smoothstep(.002,.04,a.edge)));
        base=mix(vec3(.009,.119,.118),vec3(.041,.32,.317),fade*.63+scale*.37);
        float runoff=0.;
        PeelLayerSpec loss=peelLayerSpec();
        loss.scale=3.2;loss.seed=2.7;loss.amount=.419;loss.band=.039;
        for(int i=1;i<=5;i++){
            vec3 above=p+vec3(0,.039*float(i),0);
            above.y=min(above.y,.853);
            above.xz=normalize(above.xz+vec2(.000001))*.575;
            float front=peelLayer_field(above,damage(above),loss).x-peelLayer_tT(loss);
            runoff+=smoothstep(.04,.105,front)*(.47-.072*float(i));
        }
        runoff*=1.-smoothstep(.807,.85,p.y);
        float rivulet=.63*vnoise(p*vec3(48,3,48)+.18*vnoise(p*14.))+.37*vnoise(p*vec3(164,6,164)+.31*vnoise(p*21.));
        base=mix(base,rust,sat(.37*a.creep+runoff*smoothstep(.54,.87,rivulet)*.55));
        if(a.coat<1.5){
            float flakes=vnoise(p*923.)-.5;
            rust*=.74+.56*grit+.58*flakes;
            rust=mix(rust,vec3(.08,.061,.048),.68*smoothstep(.42,.73,vnoise(p*22.))*(1.-a.pit));
            base=a.coat<.5?rust:vec3(.57,.394,.201)*(.58+scale);
            ao*=.42+.58*smoothstep(0.,.006,a.edge);
            shine=.009;
        }
        base*=1.-.65*a.crack;
        base=mix(base,vec3(.26,.15,.077),wall);
        if(hit.y>.5){base=mix(vec3(.178,.173,.145),rust,.4);shine=.22;n=normalize(N+.17*bump);}
        ao*=.52+.48*smoothstep(-.873,-.696,p.y);
        for(int i=1;i<=3;i++){
            float dist=.012*float(i*i);
            ao*=.63+.37*sat(drum(p+N*dist).x/dist);
        }
    }
    float vis=shadow(p+.0007*N,L);
    vis*=localShadow;
    float key=max(0.,dot(L,n))*vis;
    vec3 R=reflect(rd,n);
    float strip=exp(-sqr((R.x+.86)/.16)-sqr((R.z+.18)/.47));
    float spec=pow(max(dot(normalize(L-rd),n),0.),gloss)*shine*5.;
    vec3 color=base*(vec3(.29,.365,.46)*(.87+.36*n.y)+vec3(1.28,1.13,.96)*key)
        +vec3(.75,.9,1.)*strip*shine*3.+spec*key;
    color*=ao*(1.-.42*dot(uv,uv));
    // ACES approximation by Krzysztof Narkowicz
    color=pow(clamp(color*(2.51*color+.03)/(color*(2.43*color+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    return color;
}
void main(){fragColor=vec4((sampleDrum(gl_FragCoord.xy+vec2(.22,.28))+sampleDrum(gl_FragCoord.xy-vec2(.22,.28)))*.5,1);}
