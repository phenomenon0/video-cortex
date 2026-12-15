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
//        /\        ___                    /\    /\  /\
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-13-chiseledge
// 13 · chiselEdge — hard-surface spalling of a stone arris, plus face dressing
// Needs: 12_facetnoise.
//
// Models a dressed ashlar block after handling and weather. Stone breaks
// conchoidally: a blow near an arris (the sharp edge between two dressed faces)
// detaches a flake that bites deep into one face and less into the other, its
// scar a few nearly flat facets. Knocks come in clusters (where the block was
// levered, dropped, rubbed) with clean arris between; their sizes are roughly
// log-distributed — a few big shells, many medium chips, runs of fine crumble.
// A corner, struck from three sides, loses one bigger shell. Every scar is planar,
// so the block stays hard-surface however much it is damaged.
//
//   cross-section through the arris            along the arris (face A view)
//        b = 0 (face B)                        ___________________________
//   ─────────────────╮  <- arris (radius)     |  __     .  ,_      ____   |  polygon flake scars,
//   ─────────────┐   │                        | /  \___/ \/  \/\__/    |  |  chamfer chips, crumble,
//   flake scar ──└\  │  <- crumble            |/  big     chips   medium\_|  clean arris in the gaps
//                  \ │
//                   \│  a = 0 (face A)
//
// Layers, coarse to fine (all only remove stone; all scars are planes):
//   flakes  — strike slots every `flakeLen` along the edge; a slot fires with
//             probability flakeCover x a clustering field along the edge, so strikes
//             bunch up with gaps. Depth D = flake * 2^(-3u): log-distributed over 3
//             octaves. The removed piece is a faceted Hertzian cone: the intersection of
//             7 half-spaces tangent to a cone whose axis leans .55-.79 rad from one
//             face (that face takes the long bite, up to ~5 D, the other ~1-2 D) and
//             which runs out ~4-6 D along the edge: a shallow scalloped dish whose
//             outline on each face is an irregular polygonal arc, never a notch.
//             `ripple`: faint conchoidal rings, only on flakes deeper than flake/2 and
//             only ~1% of D in relief — shading, not shape.
//   chips   — a 45-degree chamfer pushed out by 2-octave facetNoise, stretched along
//             the edge: organic polygonal outline, exactly planar.
//   crumble — the same at 4x the crumble depth in size, half coverage, 1 octave.
//   corner  — chiselBox only: one cone scar per corner, struck along the corner's
//             diagonal (a 7-facet shell, depth .6..1.4 corner), while the edge layers
//             retract linearly within 4 corner of the corner so they do not pile into it.
//
// Removals are combined as ONE union, with a planar fin guard: of all removal fields
// (every flake, chip layer and corner shell reaching p) the two outermost c1 >= c2
// give  cut = max(c1, (c1 + c2) / 2 + fin w).  The extra term is a plane wherever c1
// and c2 are planes, so scars stay planar; w = 1 only where the two removals face each
// other (outward normals > ~100 degrees apart, i.e. the stone between them is a wedge
// sharper than ~80 degrees). There it is positive wherever that stone is thinner than
// ~2 fin, so no knife ridge, inverted wedge or sliver thinner than 2 fin survives
// between intersecting cuts (it becomes a narrow planar bevel). Removals on the same
// side (chips nested in crumble, neighbouring flakes) are never affected. With the
// cone scars and the corner zone such wedges do not arise in normal use; the guard
// is a backstop for large or dense settings.
//
// Face dressing (chiselFace): a drafted margin — a smooth band `draft` wide along
// every arris, sunk `recess` below the field with a 45-degree inner step and faint
// batter lines square to the arris — round a tooled field. The field is either
// claw-tooled or point-dressed, optionally cut by bedding seams. Claw tooling is two
// overlapping layers of strokes: each stroke is a cell `stroke` long and .45 stroke
// wide (the chisel's width) on a staggered, per-row-jittered grid, carrying parallel V
// furrows (one per tooth, pitch `pitch`) along its own direction near `angle`, and
// tapering in at its start, out at its end and at its sides. Overlap = the deeper
// furrow wins (max), so later strokes overcut earlier ones and no cell outline shows.
// The tooling fades out over one stroke width toward the drafted margin.
//
// ChiselEdgeSpec (units = scene length)
//   flake       largest flake depth at the arris (0..~.1 x block size)
//   flakeLen    strike slot spacing along the edge (flake depths are capped at flakeLen / 5)
//   flakeCover  0..1 mean share of slots that fire
//   ripple      0..1 conchoidal ring strength on large flake scars
//   chip        medium chip depth      chipSize  medium chip size   chipCover 0..1
//   crumble     fine arris crumble depth; crumble size is 4x this
//   corner      chiselBox only: corner shell depth (scar runs out ~2-8 corner along each arris)
//   seed
//   arris       (v3) radius of the un-chipped arris, chiselBox only (0 = knife sharp)
//   fin         (v3) minimum stone thickness / 2 that may survive between two cuts
//   bed         (v3) chiselBox only: 0..1 depth scale of the spalling on the four bottom
//               (bed) arrises; 1 = like every other arris, 0 = intact. A block set on a
//               bed joint keeps its bottom arrises nearly whole.
// ChiselFaceSpec
//   draft, recess  margin band width and how far it is sunk below the field
//   pitch, tooth   claw tooth spacing and furrow depth
//   stroke         stroke length (strokes are .45 x as wide)
//   angle          dominant stroke direction (rad, face uv)
//   claw           0..1 blend point-dressing -> claw tooling; chiselBox instead makes each
//                  face fully one or the other, claw-tooled with this probability
//   pock           point-chisel pock depth
//   flaw           0..1 probability that a bed carries an open seam; beds 6 strokes apart
//   seed
//   Zero-safety (0 = feature off): flake, flakeCover, ripple, chip, chipCover, crumble,
//   corner, arris, fin, bed, draft, recess, tooth, claw, pock, flaw.
//   > 0 required: flakeLen, chipSize, pitch, stroke.
//   Supported extremes (block half size B): flake <= .15 B, chip <= .08 B, crumble <=
//   .02 B, corner <= .2 B, arris <= .02 B, fin <= .01 B; tooth <= .3 pitch, recess <=
//   .5 draft.
// Result (Chisel)
//   d       distance        chip    0..1 surface is a break, not a dressed face
//   depth   how far the surface lies below the dressed face (= removal depth on a scar)
//   fresh   0..1 per scar: 1 = recent break (pale), 0 = old (weathered)
//   id      0..1 per scar / per stroke
//   tool    0..1 tool-mark phase (claw: across the furrow, .5 = floor; pocks: radius)
//   cavity  0..1 how deep in a furrow / pock / seam (dust collects here)
//   margin  1 on the drafted margin, 0 in the tooled field (continuous across the step)
//   flaw    0..1 inside a bedding seam
// Cost: chiselEdge = 5 slots x (1 hash33 + 1 vnoise) + 7 hash33 per firing slot +
//   facetNoise 2 oct + 1 oct (15 hash13), all skipped beyond the layers' reach.
//   chiselBox evaluates only the 3 edges, 3 faces and 1 corner of the point's octant.
//   chiselFace = 2 x (1 hash32 + 1 hash12) for strokes and/or 2 hash32 (pocks).
// Marching: every plane is divided by its own gradient norm (chips by 1 + k|grad h|,
//   constant per facet, so the chip surface is unchanged); the corner-zone ramp adds
//   <= .5 to every edge-layer gradient and those values are scaled by 1 / 1.5; the fin
//   term averages two such fields (norm <= 1). Tooling: furrow flank slope = 4 tooth /
//   (.9 pitch); use STEP_SCALE <= 1 / sqrt(1 + (4.4 tooth / pitch)^2) (.8 for tooth =
//   .13 pitch).
//
// v3 changes
//   * Flakes are faceted Hertzian cones (shallow scalloped dishes); v2's 2 closers + fan
//     planes cut triangular notches and pyramids.
//   * Removals are fused (see above): the v2 max of independent cuts left fins, knife
//     ridges and inverted wedges where cuts met, worst at corners.
//   * Corners: v2 deepened all three edge layers toward a corner (+ a knock plane), so
//     three spall systems intersected there; now the edge layers retract within
//     4 corner of the corner and a single cone shell removes the corner.
//     `extra` in chiselEdge may now be negative (retract); it must stay linear in p.
//   * chiselBox has a rounded arris (`arris`) where it is not chipped and a `bed` scale
//     for its bottom arrises.
//   * Claw tooling rewritten: two overlapping layers of tapered strokes in bands of
//     varying direction instead of cells filled edge to edge (which tiled as a square
//     stamp); fades at the margin; the margin mask is continuous; batter lines fainter.
//     The tooling field is continuous (v2 had steps).
//   * ChiselEdgeSpec gains `arris`, `fin` and `bed` (appended; defaults .002, .002, 1).

struct ChiselEdgeSpec {
    float flake; float flakeLen; float flakeCover; float ripple;
    float chip; float chipSize; float chipCover;
    float crumble; float corner; float seed;
    float arris; float fin; float bed;
};
ChiselEdgeSpec chiselEdgeSpec() { return ChiselEdgeSpec(.06, .25, .5, .3, .03, .15, .5, .006, .05, 0., .002, .002, 1.); }

struct ChiselFaceSpec {
    float draft; float recess; float pitch; float tooth; float stroke; float angle;
    float claw; float pock; float flaw; float seed;
};
ChiselFaceSpec chiselFaceSpec() { return ChiselFaceSpec(.06, .002, .006, .0009, .06, .7, .8, .002, 0., 0.); }

struct Chisel { float d; float chip; float depth; float fresh; float id; float tool; float cavity; float margin; float flaw; };
struct ChiselFace { float h; float tool; float cavity; float margin; float flaw; float id; };

const float CHISEL_STRETCH = 1.8;      // chips are elongated along the arris
const float CHISEL_BITE_MAX = 6.;      // farthest reach of a flake or corner scar, in its depths
const float CHISEL_CLUSTER = 5.;       // clustering wavelength along the edge, slots
const float CHISEL_FLAW_DEPTH = 4.;    // seam depth in tooth depths
const float CHISEL_FLAW_WIDTH = .4;    // seam half width in tooth pitches
const float CHISEL_BATTER = .5;        // margin batter-line spacing in tooth pitches
const float CHISEL_BATTER_DEPTH = .06; // margin batter-line depth in tooth depths
const float CHISEL_CORNER_ZONE = 4.;   // edge layers retract within this many `corner` of a corner
const float CHISEL_CORNER_RAMP = .5;   // retraction per unit length toward the corner
const int   CHISEL_CONE_PLANES = 7;
const float CHISEL_STROKE_W = .45;     // stroke width / stroke length

// Accumulator of removal fields: the two outermost values, their outward gradients (in
// the caller's frame; only their mutual angle is used) and the owner of the first.
struct ChiselEdge_Cuts { float c1; float c2; vec3 g1; vec3 g2; float id; float fresh; };

void chiselEdge_add(inout ChiselEdge_Cuts k, float v, vec3 g, float id, float fresh) {
    if (v > k.c1) { k.c2 = k.c1; k.g2 = k.g1; k.c1 = v; k.g1 = g; k.id = id; k.fresh = fresh; }
    else if (v > k.c2) { k.c2 = v; k.g2 = g; }
}

// Union of all removals with the planar fin cut (see header). The fin term only acts
// between removals that face each other (outward normals more than ~100 degrees apart:
// the stone between them is a wedge of < 80 degrees, i.e. a fin or knife ridge), so
// nested removals on the same side of an arris (chips inside crumble) never notch it.
// fin = 0: plain union.
float chiselEdge_fuse(ChiselEdge_Cuts k, float fin) {
    if (k.c2 < -1e8 || fin <= 0.) return k.c1;
    float w = smoothstep(.15, .5, -dot(k.g1, k.g2));
    return max(k.c1, .5 * (k.c1 + k.c2) + fin * w);
}

// Hertzian cone scar. A blow drives a cone-shaped crack into the stone; the piece it
// frees is approximated by the intersection of CHISEL_CONE_PLANES half-spaces tangent to
// that cone: plane i leans by beta_i from the cone axis' normal plane toward direction
// theta_i round the axis. x: position in an orthonormal frame with the strike at the
// origin; ax: unit axis pointing out of the stone; t1: unit, normal to ax (the direction
// in which the scar runs out longest, with lean bAlong; across it the lean is bAcross).
// D: depth of the scar below the strike along the axis. Every plane has a unit normal,
// so the min is an exact-or-under-estimating distance.
// Returns (cut, unit normal of the binding plane).
vec4 chiselEdge_cone(vec3 x, vec3 ax, vec3 t1, float D, float bAlong, float bAcross, vec3 seed) {
    vec3 t2 = cross(ax, t1);
    vec4 cut = vec4(1e9, ax);
    for (int i = 0; i < CHISEL_CONE_PLANES; i++) {
        vec3 g = hash33(seed + float(i) * 7.31);
        float th = TAU * (float(i) + .7 * (g.x - .5)) / float(CHISEL_CONE_PLANES);
        float c = cos(th), sn = sin(th);
        float beta = mix(bAlong, bAcross, sn * sn) * (.85 + .3 * g.y);
        vec3 u = cos(beta) * ax + sin(beta) * (c * t1 + sn * t2);
        float P = dot(u, x) + D * (.9 + .2 * g.z);
        if (P < cut.x) cut = vec4(P, u);
    }
    return cut;
}

// Large flakes along the edge: one Hertzian cone scar per firing strike slot.
// x = coordinate along the edge. The scar runs out at most 1.1 D / sin(.85 * .21) = 6.1 D
// along the edge and 1.1 D / sin(.2) = 5.5 D into a face; D <= flakeLen / 5, so a scar
// stays within 1.3 slots of its strike, which sits within .15 slot of its slot centre:
// the five slots round x cover every scar that can reach x.
void chiselEdge_flakes(float a, float b, float x, float extra, float norm, mat3 F, ChiselEdgeSpec s, inout ChiselEdge_Cuts acc) {
    float k0 = floor(x / s.flakeLen);
    for (int j = -2; j <= 2; j++) {
        float k = k0 + float(j);
        vec3 h = hash33(vec3(k, s.seed, 3.7));
        float cluster = smoothstep(.35, .65, vnoise(vec2(k / CHISEL_CLUSTER, s.seed)));
        if (h.x >= s.flakeCover * 2. * cluster) continue;               // strikes bunch, with gaps
        float u = fract(h.x * 17.31);
        float D = min(s.flake * exp2(-3. * u), .2 * s.flakeLen);         // log-distributed depth
        float dx = x - s.flakeLen * (k + .5 + .3 * (h.z - .5));
        // Axis tilted .55-.79 rad from one face's normal: that face takes the long bite.
        float phi = mix(.55, .785, fract(h.y * 2.));
        vec2 ab = h.y < .5 ? vec2(cos(phi), sin(phi)) : vec2(sin(phi), cos(phi));
        vec4 cn = chiselEdge_cone(vec3(a, b, dx), vec3(ab, 0.), vec3(0., 0., 1.), D, .21, .3, vec3(k, s.seed, 9.2));
        float cut = cn.x;
        // Conchoidal rings, large flakes only, ~1% of D: shading, not shape.
        float big = smoothstep(.5, .8, D / s.flake);
        if (big > 0. && s.ripple > 0.) {
            float r = length(vec3(a, b, dx));
            cut += s.ripple * big * .012 * D * sin(TAU * r / (.5 * D) + 6. * h.z) * fallstep(0., 3. * D, r);
        }
        chiselEdge_add(acc, (cut + extra) * norm, F * cn.yzw, h.y, step(.5, fract(h.x * 31.7)));
    }
}

// Planar chips: a 45-degree chamfer pushed out by piecewise-linear noise. Each chip
// plane is divided by its own gradient bound (1 + k |grad h|, constant per facet):
// the zero set — the chip surface — is unchanged and the field stays a distance bound.
// Returns (cut, id).
vec2 chiselEdge_chips(float a, float b, vec3 q, float extra, float depth, float size, float cover, int octaves, float seed) {
    FacetNoiseSpec n = facetNoiseSpec();
    n.scale = 1. / size; n.octaves = octaves; n.gain = .45; n.seed = seed;
    FacetNoise f = facetNoise(q, n);
    float k = depth / cover;
    return vec2(((a + b) * .70710678 + extra + k * (f.h - 1. + cover)) / (1. + k * length(f.grad)), f.id);
}

// All removal layers of one edge, added to the accumulator. norm scales every value
// (pass 1 / (1 + |grad extra|) so a ramped `extra` keeps the field a distance bound);
// F maps the edge frame (a, b, along t) to the accumulator's frame.
void chiselEdge_cuts(float a, float b, vec3 p, vec3 t, float extra, float norm, mat3 F, ChiselEdgeSpec s, inout ChiselEdge_Cuts acc) {
    float reach = max(CHISEL_BITE_MAX * s.flake, 1.5 * max(s.chip, s.crumble)) + 2. * max(extra, 0.);
    if (min(a, b) < -reach) return;                                      // no layer reaches this far from the arris
    float x = dot(p, t);
    vec3 q = p - (1. - 1. / CHISEL_STRETCH) * x * t;                     // chips stretched along the edge
    vec3 gc = F * vec3(.70710678, .70710678, 0.);                        // chamfer normal (chips, crumble)
    // A layer whose depth or coverage is 0 is switched off: skip it rather than build
    // a D/D flake slope, a 1/size noise scale or a depth/cover slope from zero.
    if (s.flake > 0. && s.flakeCover > 0. && s.flakeLen > 0.) chiselEdge_flakes(a, b, x, extra, norm, F, s, acc);
    if (s.chip > 0. && s.chipSize > 0. && s.chipCover > 0.) {
        vec2 ch = chiselEdge_chips(a, b, q, extra, s.chip, s.chipSize, s.chipCover, 2, s.seed);
        chiselEdge_add(acc, ch.x * norm, gc, ch.y, 1.);                  // chips: recent knocks
    }
    if (s.crumble > 0.) {
        vec2 cr = chiselEdge_chips(a, b, q, extra, s.crumble, 4. * s.crumble, .5, 1, s.seed + 7.);
        chiselEdge_add(acc, cr.x * norm, gc, cr.y, 1.);
    }
}

// a, b: distances to the two faces meeting at the edge (perpendicular planes give exact
// planar scars); p: position; t: unit edge direction; extra: spall depth added here
// (> 0 deepens, < 0 retracts; must be piecewise linear in p, e.g. a ramp, to keep
// scars planar).
Chisel chiselEdge(float a, float b, vec3 p, vec3 t, float extra, ChiselEdgeSpec s) {
    Chisel r = Chisel(max(a, b), 0., 0., 0., 0., 0., 0., 0., 0.);
    ChiselEdge_Cuts k = ChiselEdge_Cuts(-1e9, -1e9, vec3(0), vec3(0), 0., 0.);
    chiselEdge_cuts(a, b, p, t, extra, 1., mat3(1), s, k);
    float cut = chiselEdge_fuse(k, s.fin);
    if (cut > r.d) { r.d = cut; r.id = k.id; r.fresh = k.fresh; }
    r.depth = max(0., -max(a, b));
    r.chip = smoothstep(0., max(.5 * s.crumble, 1e-6), r.depth);
    return r;
}

// One layer of claw strokes. Returns (depth, tool phase, id); depth is continuous.
// Rows of strokes are bands across the face: each band has its own stroke length
// (.75..1.25 stroke), stagger and direction (+-.17 rad), each stroke a further +-.06 rad,
// its own start / run-out and depth, and 12% of the strokes were never struck.
vec3 chiselFace_strokes(vec2 uv, float layer, ChiselFaceSpec s) {
    float ang = s.angle + (layer > .5 ? .3 : 0.);                        // the second pass crosses the first
    vec2 w = rot2(-ang) * uv / (s.stroke * vec2(1., CHISEL_STROKE_W)) + layer * vec2(.5, .5);
    float row = floor(w.y);
    vec3 rh = hash32(vec2(row, s.seed + 3. + 11. * layer));
    w.x = w.x / (.75 + .5 * rh.y) + rh.x;                                // band: stroke length and stagger
    vec2 cell = vec2(floor(w.x), row), c = w - cell;                    // c: 0..1 along / across the stroke
    vec3 h = hash32(cell + s.seed + 29. * layer);
    if (h.z < .12) return vec3(0., .5, h.x);                             // a few gaps: not every stroke struck
    float dir = ang + (rh.z - .5) * .35 + (h.x - .5) * .12;              // band + stroke travel direction
    float pitch = s.pitch * (.9 + .2 * rh.z);
    float ph = fract(dot(uv, vec2(-sin(dir), cos(dir))) / pitch + h.y * 7.);
    float groove = max(0., 1. - 4. * abs(ph - .5));                      // V furrow, flat land between
    // Tapered stroke: bites in, runs out at a random point, soft sides.
    float c0 = .2 * fract(h.y * 5.3), c1 = .55 + .45 * fract(h.x * 3.7);
    float env = smoothstep(c0, c0 + .15, c.x) * fallstep(c1 - .3, c1, c.x) * smoothstep(0., .25, c.y) * fallstep(.75, 1., c.y);
    return vec3(s.tooth * (.55 + .45 * h.z) * env * groove, ph, h.x);
}

// Drafted margin, tooled field and seams for one flat face; f.h <= 0 is the cut depth.
// uv: face coordinates, uv.y across the bedding (pass flaw = 0 for faces parallel to
// the beds). rim: distance to the face's boundary along u and along v (>= 0 inside).
ChiselFace chiselFace(vec2 uv, vec2 rim, ChiselFaceSpec s) {
    float r = min(rim.x, rim.y);
    float field = s.recess > 0. ? linstep(s.draft, s.draft + 2. * s.recess, r) : step(s.draft, r);   // 1:2 draft step
    ChiselFace f = ChiselFace(0., 0., 0., 1. - field, 0., 0.);
    // Margin: sunk, smooth, faint batter lines square to the nearest arris.
    f.tool = fract((rim.y < rim.x ? uv.x : uv.y) / (CHISEL_BATTER * s.pitch));
    float batter = max(0., 1. - 4. * abs(f.tool - .5)) * (1. - field);
    if (field <= 0.) {
        f.h = -s.recess - CHISEL_BATTER_DEPTH * s.tooth * batter;
        f.cavity = .3 * batter;
        return f;
    }
    // Tooling fades in over one stroke width inside the margin.
    float fade = smoothstep(s.draft + 2. * s.recess, s.draft + 2. * s.recess + CHISEL_STROKE_W * s.stroke, r);
    float depth = 0.;
    if (s.claw > 0. && fade > 0.) {
        vec3 k0 = chiselFace_strokes(uv, 0., s), k1 = chiselFace_strokes(uv, 1., s);
        vec3 k = k0.x >= k1.x ? k0 : k1;                                 // the deeper furrow wins
        depth = s.claw * fade * k.x; f.tool = k.y; f.id = k.z;
    }
    if (s.claw < 1. && fade > 0.) {
        // Point dressing: two offset lattices of pock cells (so no grid shows); a conical
        // pock in 75% of cells, radius <= .25 cell, centred within .25...75 of the cell,
        // so it stays inside its own cell.
        for (int l = 0; l < 2; l++) {
            vec2 pc = uv / ((.35 - .1 * float(l)) * s.stroke) + float(l) * vec2(.37, .71), pi = floor(pc);
            vec3 ph = hash32(pi + s.seed + 17. + 9. * float(l));
            float pr = length(pc - pi - .25 - .5 * ph.xy) / (.12 + .13 * ph.z);
            float pock = ph.z < .75 ? fade * (1. - s.claw) * s.pock * (.4 + .6 * ph.x) * max(0., 1. - pr) : 0.;
            if (pock > depth) { depth = pock; f.tool = sat(pr); f.id = ph.y; }
        }
    }

    // Bedding seams: a thin open joint along a bed, in long irregular segments.
    float bed = 6. * s.stroke, j = floor(uv.y / bed);
    float jh = hash12(vec2(j, s.seed + 5.));
    float yd = abs(uv.y - bed * (j + .5 + .6 * (fract(jh * 13.) - .5)));
    float wseam = CHISEL_FLAW_WIDTH * s.pitch;
    if (jh < s.flaw && yd < wseam) {
        f.flaw = (1. - yd / wseam) * smoothstep(.5, .62, vnoise(vec2(uv.x / bed * 1.5, j)));
        depth = max(depth, CHISEL_FLAW_DEPTH * s.tooth * f.flaw);
    }
    f.h = -(s.recess + CHISEL_BATTER_DEPTH * s.tooth * batter) * (1. - field) - depth * field;
    f.cavity = depth > 0. ? sat(depth / max(s.tooth, 1e-6)) * field : .3 * batter;
    return f;
}

// One face of chiselBox: claw-tooled or point-dressed, by face.
ChiselFace chiselBox_face(vec2 uv, vec2 rim, float faceId, ChiselFaceSpec fs) {
    fs.claw = step(hash12(vec2(faceId, fs.seed + 31.)), fs.claw);
    fs.seed += faceId * 7.;
    return chiselFace(uv, rim, fs);
}

// Box with all twelve arrises spalled, corners knocked, and all six faces dressed.
Chisel chiselBox(vec3 p, vec3 b, ChiselEdgeSpec e, ChiselFaceSpec fs) {
    vec3 o = step(0., p) * 2. - 1.;                                      // octant: only its 3 edges/faces/1 corner matter
    vec3 q = abs(p) - b;
    float reachF = fs.recess + fs.tooth + fs.pock + CHISEL_FLAW_DEPTH * fs.tooth;
    ChiselFaceSpec flat_ = fs; flat_.flaw = 0.;                          // top/bottom lie on the bed: no seams
    ChiselFace fx = ChiselFace(0., 0., 0., 0., 0., 0.), fy = fx, fz = fx;
    if (q.x > -reachF) fx = chiselBox_face(vec2(p.z * o.x, p.y), vec2(b.z - abs(p.z), b.y - abs(p.y)), 1. + o.x, fs);
    if (q.y > -reachF) fy = chiselBox_face(p.xz, vec2(b.x - abs(p.x), b.z - abs(p.z)), 4. + o.y, flat_);
    if (q.z > -reachF) fz = chiselBox_face(vec2(-p.x * o.z, p.y), vec2(b.x - abs(p.x), b.y - abs(p.y)), 7. + o.z, fs);
    // Dressed block with a rounded arris of radius R.
    float R = clamp(e.arris, 0., .5 * min(b.x, min(b.y, b.z)));
    vec3 qd = q - vec3(fx.h, fy.h, fz.h) + R;
    float dressed = length(max(qd, 0.)) + min(max(qd.x, max(qd.y, qd.z)), 0.) - R;

    // Edge layers retract within CHISEL_CORNER_ZONE * corner of a corner, by
    // CHISEL_CORNER_RAMP per unit length (-q.i is the distance to the corner along the
    // edge parallel to axis i), so the corner itself is left to the one corner shell.
    // The ramp adds <= CHISEL_CORNER_RAMP to every gradient: scale by 1 / (1 + ramp).
    vec3 ramp = -CHISEL_CORNER_RAMP * max(vec3(0), CHISEL_CORNER_ZONE * e.corner + q);
    float norm = 1. / (1. + CHISEL_CORNER_RAMP);
    // Seed each arris from the signs of its two faces only, so it is continuous along its length.
    ChiselEdgeSpec ez = e; ez.seed = e.seed + dot(o.xy, vec2(1.3, 2.9));
    ChiselEdgeSpec ex = e; ex.seed = e.seed + dot(o.yz, vec2(3.7, 5.1)) + 11.;
    float bs = o.y < 0. ? clamp(e.bed, 0., 1.) : 1.;
    ez.flake *= bs; ez.chip *= bs; ez.crumble *= bs;                     // bottom (bed) arrises
    ex.flake *= bs; ex.chip *= bs; ex.crumble *= bs;
    ChiselEdgeSpec ey = e; ey.seed = e.seed + dot(o.zx, vec2(4.3, 1.9)) + 23.;
    // Removal normals are compared in q space (edge frame (a, b, along) -> q axes; the
    // along-edge axis is p's, mirrored into q by the octant sign).
    ChiselEdge_Cuts k = ChiselEdge_Cuts(-1e9, -1e9, vec3(0), vec3(0), 0., 0.);
    chiselEdge_cuts(q.x, q.y, p, vec3(0, 0, 1), ramp.z, norm, mat3(1, 0, 0, 0, 1, 0, 0, 0, o.z), ez, k);
    chiselEdge_cuts(q.y, q.z, p, vec3(1, 0, 0), ramp.x, norm, mat3(0, 1, 0, 0, 0, 1, o.x, 0, 0), ex, k);
    chiselEdge_cuts(q.z, q.x, p, vec3(0, 1, 0), ramp.y, norm, mat3(0, 0, 1, 1, 0, 0, 0, o.y, 0), ey, k);

    // Corner shell: one Hertzian cone scar struck along the corner's diagonal (axis
    // within +-.1 of (1,1,1) before normalising, leans <= .3 x 1.15): every plane normal
    // has all components >= .5 cos(.345) - sin(.345) = .13, so the scar reaches
    // <= 1.1 D / .13 = 8.5 D <= 11.9 corner from the corner in any direction.
    if (e.corner * bs > 0. && min(q.x, min(q.y, q.z)) > -12. * e.corner) {
        vec3 ch = hash33(o + e.seed + 41.);
        vec3 ax = normalize(1. + .2 * (ch - .5));
        vec3 t1 = normalize(cross(ax, vec3(ch.z - .5, 1., ch.y - .5)));
        float D = e.corner * bs * (.6 + .8 * ch.x);
        vec4 cut = chiselEdge_cone(q, ax, t1, D, .3, .3, o + e.seed + 43.);
        chiselEdge_add(k, cut.x, cut.yzw, ch.y, step(.4, ch.z));
    }

    Chisel r = Chisel(dressed, 0., 0., 0., 0., 0., 0., 0., 0.);
    float cut = chiselEdge_fuse(k, e.fin);
    if (cut > r.d) { r.d = cut; r.id = k.id; r.fresh = k.fresh; }
    r.depth = max(0., -dressed);
    r.chip = smoothstep(0., max(.5 * e.crumble, 1e-6), r.depth);
    // Tooling of the face nearest to p.
    ChiselFace f = fz;
    if (q.x > q.y && q.x > q.z) f = fx; else if (q.y > q.z) f = fy;
    r.tool = f.tool; r.cavity = f.cavity * (1. - r.chip); r.margin = f.margin; r.flaw = f.flaw;
    if (r.chip < .5) r.id = f.id;
    return r;
}


// Inspection host | limestone, partly pitched and claw dressed
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const vec3 B=vec3(1.51,.7,.87);
float stone(vec3 p){return facetNoise_octave(p,vec3(0)).v-.5;}
// Oblique blade sweeps. Compare adjacent blows so a deeper pass erases the previous lip.
float claw(vec2 uv){
 vec2 st=rot2(.47)*uv;
 st.x+=.032*vnoise(uv*3.); st.y+=.108*vnoise(uv*2.8);
 vec2 cell=vec2(.099,.153);
 vec2 i=floor(st/cell);
 float depth=0.;
 for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
  vec2 k=i+vec2(x,y);
  vec3 r=hash32(k+12.);
  vec2 q=st-(k+.09+.82*r.xy)*cell;
  q.x+=q.y*(r.z-.5)*.54;
  float w=.041+.026*r.x;
  float edge=w-abs(q.x);
  float a=q.y+.045+.05*r.y-.28*q.x;
  float d=min(.006+.016*r.z-.079*a-.05*abs(q.x),min(.58*a,.43*edge));
  float tooth=abs(fract(q.x/.016+r.z)-.5);
  float taper=smoothstep(.0,.038,a)*fallstep(.073,.17,a)*smoothstep(0.,.025,edge);
  depth=max(depth,min(d+.0021*taper*smoothstep(.27,.82,r.y)*(1.-smoothstep(.04,.37,tooth)),.4*(.125+.062*r.x-a)));
 }
 return depth;
}
float field(vec3 p){
 vec3 q=abs(p)-B;
 float bound=max(q.x,max(q.y,q.z));
 if(bound>.46)return bound-.08;
 float a=stone(p*2.4+2.);
 float b=stone(FACETNOISE_ROT*p*6.1);
 float c=stone(p*15.4+5.);
 float d=stone(FACETNOISE_ROT*p*41.);
 float split=.154*a+.058*b+.019*c+.005*d;
 float shelf=stone(vec3(p.x*2.3,p.y*6.,p.z*2.7)+15.);
 split+=.074*shelf;
 float rough=smoothstep(.06,.81,p.x+.43*a+.39*p.y);
 vec3 f=q;
 f.x+=split;
 if(p.y>0.)f.y+=split*.105+.006*b;
 if(p.z>0.){
  f.z+=mix(.027+.009*b+.004*c,split-.044,rough);
  if(q.z>-.09&&rough<1.){
   float working=claw(p.xy);
   float second=claw(rot2(-.79)*p.xy+3.6);
   float wear=vnoise(p.xy*4.+3.);
   f.z+=(1.-rough)*max(working*(.23+.74*wear),second*(.81-.81*wear))+.0034*d;
  }
 }
 float face=max(f.x,max(f.y,f.z));
 float bevel=max(q.x+q.y,max(q.y+q.z,q.x+q.z))*.707+.115;
 float end=(q.x+q.y+q.z)*.577+.28+.13*sign(p.x)+.055*sign(p.y);
 float edge=max(bevel,end)+split*.54+.014*c+.005*d;
 // Several broad pitching blows. Steep at entry, shallow runout on the upper bed.
 float lip=p.y-B.y, front=p.z-B.z;
 float fracture=.037*b+.017*c+.006*d;
 float ridge=.8*lip+.6*front;
 float broad=min(ridge+.208+.064*p.x,.25+.56*lip+.57*front-.51*abs(p.x+.69+.21*front));
 float oblique=min(.91*lip+.41*front+.138-.061*p.x,.234+ridge-.64*abs(p.x+.28-.28*front));
 edge=max(edge,max(broad,oblique)+fracture);
 if(p.y>.08&&p.z>.21){
  ChiselEdgeSpec e=chiselEdgeSpec();
  e.flake=.195;e.flakeLen=.71;e.flakeCover=1.;e.seed=8.;e.chip=0.;e.crumble=0.;
  edge=max(edge,chiselEdge(q.y-.14,q.z-.14,p,vec3(1,0,0),.234,e).d+.023*c+.008*d);
 }
 edge=max(edge,min( .76*(p.y-B.y)+.65*q.z+.21+.055*p.x,.39-.57*abs(p.x-.59)+.62*(p.y-B.y)+.51*q.z)+split*.54+.018*c+.005*d);
 edge=max(edge,.81*q.x+.58*q.z+.15+.17*p.y+split*.42);
 return mix(max(face,edge),bound-.08,smoothstep(.18,.46,bound));
}
float debris(vec3 p,float s){
 vec2 k=floor(p.xz/s);
 vec3 r=hash32(k+23.);
 vec2 u=(k+.5+.42*(r.xy-.5))*s;
 float dist=max(abs(u.x)-B.x,abs(u.y)-B.z);
 if(dist<.29*s||r.z>.49*exp(-dist*3.))return .45*s;
 vec3 q=vec3(p.x-u.x,p.y+B.y,p.z-u.y);
 q.xz=rot2(17.*r.x)*q.xz;
 float w=s*(.08+.18*r.y);
 return max(max(abs(q.x)-w,abs(q.z)-w*.7),max(q.y+.26*q.x-.44*w,dot(abs(q),vec3(.56,.76,.59))-.72*w));
}
float scene(vec3 p){
 float h=p.y+B.y;
 float m=field(p);
 if(h<.15)m=min(m,max(h-.048,min(debris(p,.32),debris(p,.083))));
 return min(m,h);
}
vec3 normalAt(vec3 p){
 vec2 e=vec2(.0012,-.0012);
 return normalize(e.xyy*scene(p+e.xyy)+e.yyx*scene(p+e.yyx)+e.yxy*scene(p+e.yxy)+e.xxx*scene(p+e.xxx)+vec3(0,1e-10,0));
}
float visibility(vec3 p,vec3 l){
 float t=.006,v=1.;
 for(int i=0;i<70;i++){
  vec3 q=p+t*l;
  float h=q.y+B.y>.074?min(q.y+B.y,field(q)):scene(q);
  v=min(v,9.*h/t);
  if(v<.01||t>4.)break;
  t+=clamp(h*.49,.002,.28);
 }
 return smoothstep(0.,1.,v);
}
// Filmic fit by Krzysztof Narkowicz.
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.4545));}
vec3 inspectStone(vec2 coord){
 float phase=TAU*fract(uTime/3.);
 bool macro=uCamMode==1;
 vec2 uv=(coord-.5*uResolution)/uResolution.y;
 vec3 aim=macro?vec3(-.38,.482,.78):vec3(0,-.08,0);
 vec3 view=normalize(macro?vec3(.27,.53,1):vec3(.50,.54,1));
 vec3 right=normalize(cross(vec3(0,1,0),view));
 vec3 ro=aim+view*(macro?3.:7.9);
 vec3 rd=normalize(-view+(right*uv.x+cross(view,right)*uv.y)*.39);
 float t=macro?1.1:5.6;
 for(int i=0;i<200;i++){
  float h=scene(ro+t*rd);
  if(h<.00034||t>20.)break;
  t+=h*.47;
 }
 vec3 p=ro+t*rd;
 if(max(abs(p.x),abs(p.z))>3.||t>19.)p=ro-rd*((ro.y+B.y)/rd.y);
 bool ground=p.y<-.6995;
 if(ground)p=ro-rd*((ro.y+B.y)/rd.y);
 vec3 n=ground?vec3(0,1,0):normalAt(p);
 vec3 l=normalize(vec3(-1.,.56+.27*sin(phase),.51+.46*cos(phase+2.)));
 if(uLightMode==2)l=normalize(vec3(-1,.17,.22));
 if(uLightMode==3)l=normalize(vec3(.36,.6,-1));
 float sha=visibility(p+.003*n,l);
 float occ=0.,s=.012;
 for(int j=0;j<6;j++){
  occ+=sat(1.-min((s>.2?sdBox(p+s*n,B):field(p+s*n)),p.y+s*n.y+B.y)/s)*.29;
  s*=2.55;
 }
 float ao=exp(-occ*1.14);
 float vein=p.y+.124*p.x-.064*p.z+.086*(fbm(p*2.1)-.5);
 float bed=fbm(vec3(p.x*1.9,vein*26.,p.z*2.5));
 float cloud=fbm(p*4.);
 vec4 grain=noised(p*154.);
 vec4 pore=noised(FACETNOISE_ROT*p*67.);
 float pit=smoothstep(.78,1.,pore.x+.18*(grain.x-.5));
 float fine=vnoise(p*347.);
 vec3 perturb=grain.yzw*.128+transpose(FACETNOISE_ROT)*pore.yzw*(.11+.46*pit)+noised(p*31.).yzw*.075;
 vec3 N=normalize(n+perturb*(ground?.4:1.));
 vec3 base=mix(vec3(.186,.173,.146),vec3(.39,.342,.279),smoothstep(.25,.74,cloud+.52*(bed-.5)));
 base*=.74+.52*bed+.48*(grain.x-.5)+.57*(fine-.5);
 float clay=smoothstep(.52,.72,bed+.16*(fine-.5));
 float mica=smoothstep(.77,.96,grain.x+.3*(fine-.5));
 float iron=smoothstep(.61,.79,fbm(p*vec3(6.,13.,6.))+.22*(grain.x-.5));
 base*=mix(vec3(1),vec3(.76,.62,.49),iron);
 base*=1.-.61*pit-.25*clay+.34*mica;
 float rind=smoothstep(.28,.67,-p.y+.38*(cloud-.5));
 base*=1.-.29*rind;

 if(ground)base=vec3(.063,.071,.079)*(.67+.57*cloud+.26*(fine-.5));
 float dust=ground?exp(-4.*abs(max(abs(p.x)-B.x,abs(p.z)-B.z)))*smoothstep(.31,.74,cloud+.26*(fine-.5)):0.;
 base+=dust*vec3(.088,.073,.054);
 // Cool high window reflecting into the broken end.
 float fall=.16+.84*exp(-.14*dot(p.xz,p.xz));
 vec3 ambient=vec3(.27,.33,.42)*(.54+.46*n.y)+vec3(.084,.063,.047);
 ambient+=vec3(.12,.142,.17)*max(0.,dot(n,normalize(vec3(.95,.36,-.47))));
 vec3 lit=base*(ambient*ao+vec3(1.72,1.56,1.32)*max(dot(l,N),0.)*sha*sqrt(ao))*fall;
 vec3 col=film(lit);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 return col;
}
void main(){
 vec2 d=vec2(.257,-.17);
 fragColor=vec4(.5*(inspectStone(gl_FragCoord.xy-d)+inspectStone(gl_FragCoord.xy+d)),1.);
}
