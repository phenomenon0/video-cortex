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

// Gilders' leaf | studio inspection. Narkowicz ACES fit (THIRD_PARTY_NOTICES.md).
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const vec2 sizeLeaf=vec2(1.38,1.01);
float px;
float sq(float x){return x*x;}
float grain(vec2 p){return vnoise(p)-.5;}
vec2 warp(vec2 p){return vec2(grain(p),grain(p+19.7));}
float edge(vec2 p){
    vec2 d=sizeLeaf-abs(p+.065*warp(p*2.)+.024*warp(p*8.)+.009*warp(p*36.));
    return smin(d.x,d.y,.087)+.005*grain(139.*p)+.003*grain(334.*p)-.028*smoothstep(.27,.5,grain(21.*p)+.38*grain(64.*p));
}
// A buckle dies away at the two strain nodes. Width contracts with height.
float tent(vec2 p,vec2 a,vec2 b,float width){
    vec2 v=b-a;
    float t=sat(dot(p-a,v)/dot(v,v));
    float w=4.*t*(1.-t);
    float y=dot(p-a,normalize(vec2(v.y,-v.x)));
    return w*exp(-sqrt(y*y+.000023)/(width*(.21+.79*w)));
}
float shape(vec2 p){
    vec2 q=p+.139*warp(p*2.3)+.029*warp(p*7.8);
    float h=.001+.091*grain(rot2(.71)*q*2.7)+.048*grain(q*5.1);
    h+=.098*tent(q,vec2(-1.57,-.88),vec2(.27,.19),.138)
      +.068*tent(q,vec2(.19,.15),vec2(1.6,-.74),.12)
      +.073*tent(q,vec2(-.37,1.24),vec2(.28,.11),.103)
      +.078*tent(q,vec2(-.34,-.22),vec2(.62,-1.28),.09)
      +.081*tent(q,vec2(-1.61,.23),vec2(-.46,.71),.18)
      +.089*tent(q,vec2(.49,-.26),vec2(1.58,1.23),.14);
    h+=.059*sq(smoothstep(.68,1.05,-q.y))*smoothstep(.45,1.28,q.x);
    float bend=facetNoise_octave(vec3(rot2(.37)*q*3.24,1.36),vec3(0,0,1)).v-.48;
    h+=.054*sqrt(bend*bend+.001)-.009;
    float pleat=facetNoise_octave(vec3(rot2(-.64)*q*vec2(3.,6.),2.73),vec3(0,0,1)).v-.47;
    h+=.042*sqrt(pleat*pleat+.0006);
    return smax(0.,h,.026);
}
float crease(float x){return sqrt(x*x+.00023);}
// Normal-only relief in local coordinates sheared by the main folds.
float crinkle(vec2 p,float strain){
    vec2 q=rot2(-.57)*p+.031*warp(5.*p)+.008*warp(18.*p);
    float h=shape(p);
    q.y+=.42*h;
    FacetNoise f=facetNoise(vec3(q*vec2(.69,1.15),.28),FacetNoiseSpec(6.7,4,2.15,.226,.06,vec3(0,0,1),1.74));
    float ridges=.039*crease(f.h-.49)+.009*(f.h-.5);
    ridges+=.004*crease(grain(q*vec2(10.,27.))+.38*grain(rot2(.63)*q*31.));
    ridges-=.0019*crease(grain(rot2(1.15)*q*46.)+.34*grain(q*93.));
    ridges+=.00063*grain(q*vec2(37.,121.));
    vec2 u=rot2(-1.31)*q;
    float wrinkle=grain(u*vec2(14.,5.))+.34*grain(23.*u)+.13*grain(q*43.);
    ridges+=.009*crease(wrinkle)+.004*crease(grain(q*vec2(43.,11.))+.43*grain(71.*q));
    ridges+=.00046*grain(q*vec2(213.,93.));
    return h+strain*ridges;
}
float panel(vec3 r,vec3 axis,vec2 size,float blur){
    vec3 w=normalize(axis),u=normalize(cross(w,vec3(0,0,1)));
    vec2 a=abs(vec2(dot(u,r),dot(cross(u,w),r)))-size*dot(w,r);
    return fallstep(-blur,blur,max(a.x,a.y))*smoothstep(.05,.35,dot(w,r));
}
vec3 film(vec3 x){
    x=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    return pow(clamp(x,0.,1.),vec3(.45455));
}
vec3 gold(vec2 p,float h,vec3 eye,vec3 light){
    float strain=.13+.62*smoothstep(-.21,.26,grain(3.5*p)+.6*grain(p*8.)+h-.06);
    vec2 e=vec2(max(.00105,px*.72),0);
    vec2 g=vec2(crinkle(p+e,strain)-crinkle(p-e,strain),crinkle(p+e.yx,strain)-crinkle(p-e.yx,strain))/(2.*e.x);
    g+=(.038+.05*strain)*warp(290.*p);
    vec3 n=normalize(vec3(-g,1)),r=reflect(-eye,n);
    vec3 w=normalize(r+.33*vec3(p,h));
    float b=.168+.096*strain+.07*grain(50.*p);
    float key=panel(w,light,vec2(.38,.39),b)*(.80+.49*w.x-.26*w.y);
    float rim=panel(w,vec3(.94,.26,.55),vec2(.14,1.12),b);
    float strip=panel(w,vec3(-1.,-.21,.49),vec2(.69,.095),b);
    float sky=.038+.39*smoothstep(.03,1.,w.z)*(.96+.68*w.x);
    sky*=1.-.91*panel(w,vec3(.32,1.,.72),vec2(.24,.93),.19);
    vec3 env=vec3(sky)+vec3(3.8,3.88,4.12)*key+vec3(.85,1.,1.31)*(rim*2.4+strip*1.7);
    float block=-1.; vec2 hit=p;
    for(int i=1;i<=5;i++){
        float t=.015*float(i*i);
        vec2 q=p+t*r.xy;
        float gap=(shape(q)-h)/t-r.z;
        if(gap>block && edge(q)>0.){block=gap;hit=q;}
    }
    vec3 F=mix(vec3(1.,.49,.119),vec3(1),pow(1.-sat(dot(n,eye)),5.));
    if(block>-.16){
        vec2 a=vec2(.014,0);
        vec2 slope=vec2(shape(hit+a)-shape(hit-a),shape(hit+a.yx)-shape(hit-a.yx))/.028;
        vec3 rr=reflect(r,normalize(vec3(-slope,1.)));
        float fill=.08+.41*smoothstep(-.4,.95,rr.z)+1.7*panel(rr,light,vec2(.6),.36);
        env=mix(env,vec3(1.,.69,.31)*fill,smoothstep(-.16,.21,block));
    }
    return film(F*env*(.94+.16*grain(p*327.))+.012*F);
}
vec3 studio(vec2 xy){
    vec3 eye=normalize(vec3(.32,-1.,1.12));
    vec3 right=normalize(cross(vec3(0,0,1),eye));
    vec3 foot=xy.x*right+xy.y*cross(eye,right)+vec3(0,0,.055);
    vec2 slope=eye.xy/eye.z,base=foot.xy-foot.z*slope;
    float phase=TAU*fract(uTime/3.);
    vec3 light=vec3(rot2(.93*sin(phase))*vec2(-.24,1.),.92+.29*cos(phase));
    if(uLightMode==2)light=vec3(-1.,.18,.18);
    if(uLightMode==3)light=vec3(.21,1.,.24);
    if(all(lessThan(abs(base),sizeLeaf+.38))){
        float z=.36,prev=z;
        for(int i=0;i<46;i++){
            vec2 p=base+slope*z;
            float d=z-shape(p);
            // Refine overshoots and bracket near-tangent rays on exhaustion.
            if(d<.00003 || i==45){
                if(d<0. || d>=.00003){
                    float lo=d<0.?z:0.,hi=d<0.?prev:z;
                    for(int k=0;k<12;k++){
                        float m=.5*(lo+hi);
                        if(m>shape(base+slope*m))hi=m;else lo=m;
                    }
                    z=.5*(lo+hi);p=base+slope*z;
                }
                if(edge(p)>0.)return gold(p,z,eye,light);
                break;
            }
            prev=z;z-=min(z,.53*d);
        }
    }
    vec2 q=clamp(base,-sizeLeaf,sizeLeaf);
    float h=shape(q),d=-edge(base);
    float ao=smoothstep(-.009-h*.48,.025+1.57*h,d);
    float shadow=smoothstep(-.008-h*.39,.008+h*.39,-edge(base+h*light.xy/max(.64,light.z)));
    float fiber=.88+.32*grain(299.*base)+.41*(fbm(7.*base)-.42)+.12*grain(base*63.);
    float pool=exp(-.27*dot(base+vec2(1.,-.3),base+vec2(1.,-.3)));
    return film(vec3(.052,.061,.063)*fiber*(.29+.92*pool)*(.19+.81*ao)*(.33+.67*shadow)
          +vec3(.022,.012,.003)*exp(-abs(d)/(.018+h))*smoothstep(0.,.09,h));
}
void main(){
    px=max(3.58/uResolution.x,2.69/uResolution.y)*(uCamMode==1?.38:1.);
    vec2 p=gl_FragCoord.xy-.5*uResolution;
    vec3 col=vec3(0);
    vec2 off=vec2(.375,.125);
    for(int i=0;i<4;i++){
        col+=.25*studio((p+off)*px);
        off=vec2(-off.y,off.x);
    }
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
