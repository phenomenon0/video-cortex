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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-14-trimfacet
// 14 · trimFacet — ZBrush Trim Dynamic: flat planar cuts sliced into any SDF
//
// Models a sculptor (or a mason with a bolster, or weather on jointed rock)
// planing a rounded form into facets. Each stroke is a flat plane laid on the
// form and sunk into it; it shaves a cap off, leaving a crisp rim where it meets
// the untouched surface and a crisp ridge where it meets the next stroke. Worked
// over, the form becomes a polyhedron of intersecting planes, the original skin
// surviving only in hollows. Never adds material.
//
//          uncut     cut A      cut B (2-dab stroke)    uncut
//        .-~~~~~-.________/\_____________.______.-~~~~~~~-.
//                 rim    ridge (bevel)   soft crease  rim
//
// The cut solid is an exact intersection of half-spaces:
//     d' = max(d, P_1, ..., P_N),   P_i(p) = dot(p, m_i) - H(m_i) + delta_i,
// so every facet is a true plane, every ridge is the straight intersection of two
// planes, and a later cut removes an earlier cut's lip completely (the max cannot
// leave steps, notches or double ridges). H is the support function of a convex
// stand-in for the base: the convex hull of two ellipsoids (center0/radii0,
// center1/radii1), H(m) = max over both of dot(center, m) + |radii * m|. Each plane
// is laid tangent to the stand-in, then sunk by delta_i = Rg(m_i) (1 - cos alpha_i),
// with Rg = abc / |radii * m|^2 the Gaussian radius of curvature of the active
// ellipsoid in direction m: every cap is then about alpha_i wide in angle. Nothing in
// P depends on the base d, so facets are exactly flat whatever d is. Where the base
// is lower than the stand-in (a waist between two lobes, a hollow) no plane reaches
// it and the original skin survives, meeting the facets in a clean rim.
//
// The cut directions are a global set, independent of p (v2 picked them per point
// from the base normal, which could not guarantee that neighbouring points saw the
// same planes): a Fibonacci sphere of N = 4 pi / (1.3 angle)^2 directions (capped at
// TRIMFACET_MAX_DIRS), randomly rotated by the seed and jittered by <= .15 of their
// spacing; each direction is cut with probability `coverage`, with alpha in
// [.8, 1] x angle. Neighbouring normals are therefore >= .7 x 1.3 = .91 angle apart and
// the caps differ in depth by a bounded ratio, which keeps every facet a fat polygon: on
// a sphere stand-in the facet half-width toward a neighbour is (small-angle estimate)
// (sigma^2 - (alpha_j^2 - alpha_i^2)) / (2 sigma) >= (.83 - .36) / 1.82 = .26 angle (times
// the radius); no sliver facets. Lumps of the base below the stand-in only shrink
// facets into skin (rim), they cannot create cut-to-cut slivers.
// `stretch`: that share of the cuts are 2-dab strokes, two planes whose normals differ
// by 2 x .3 alpha along a random direction (a soft crease across the stroke).
//
//   burr    — v3: the bevel on the ridges. The two highest planes are joined by the
//             polynomial smooth max of width `burr` (rolled ridge, removes material,
//             gradient norm <= 1); the rim against the skin by half that. burr = 0:
//             exact knife ridges. (v2's burr raised a lip beside the ridge, which read
//             as a double ridge.)
//   rasp    — on 60% of the cuts, faint full-width V grooves with per-cut pitch and a
//             slow wobble across the face, faded to 0 at every ridge and rim (so the
//             field stays continuous where the winning cut changes).
//
// Spec (TrimFacetSpec)
//   center0, radii0, center1, radii1  convex stand-in (hull of two ellipsoids, axis
//              ratio <= 1.5 each), units
//   tilt       unused since v3 (cut directions no longer depend on the base normal)
//   angle      largest cut half width, rad of normal turn (cut width ~ radius x angle)
//   coverage   0..1 share of directions that get a cut (the rest keeps the original skin)
//   stretch    0..1 share of cuts that are 2-dab strokes
//   rasp       rasp groove depth (units)     raspPitch   groove spacing (units)
//   burr       ridge bevel width (units), see above
//   seed
//   Zero-safety (0 = feature off): angle, coverage, stretch, tilt, rasp, burr.
//   > 0 required: radii0, radii1 (all components), raspPitch.
//   Supported extremes: angle .2..1.2 (below .2 the direction count is capped at
//   TRIMFACET_MAX_DIRS and caps stop overlapping), coverage 0..1, stretch 0..1,
//   burr <= .1 x angle x radius, rasp <= .2 raspPitch.
// Result (TrimFacet)
//   d       distance          cut     0..1 surface belongs to a cut (vs original)
//   id      0..1 per cut (per dab)
//   crease  distance to the nearest rim or ridge (units, along the surface)
//   depth   how far the surface lies below the original (units)
//   rasp    0..1 rasp groove phase on cut faces (0/1 land, .5 floor)
// Inputs: d, p and n = unit normal of the base at p; since v3 n is only used for the
//   `crease` distance to the rim, so an approximate (e.g. analytic, noise-free) normal
//   is enough.
// Cost: N directions (25 at angle .55) x (1 hash33 + 1 hash13 + support function) per
//   call, no noise.
// Marching: planes are exact distances, the smooth max keeps |grad| <= 1 and d' >= d,
//   so the result is as good a bound as d (+ rasp slope 4 rasp / pitch).
//
// v3 changes: global plane set (exact convex polyhedron, no lips/notches/slivers);
//   `burr` is now the ridge bevel; `tilt` unused; rasp faded at creases; secondary
//   clipped cuts removed (they produced the stepped lips).

struct TrimFacetSpec {
    vec3 center0; vec3 radii0; vec3 center1; vec3 radii1; float tilt;
    float angle; float coverage; float stretch;
    float rasp; float raspPitch; float burr; float seed;
};
TrimFacetSpec trimFacetSpec() {
    return TrimFacetSpec(vec3(0), vec3(1), vec3(0), vec3(1), .1, .5, .9, .3, .0005, .02, .01, 0.);
}

struct TrimFacet { float d; float cut; float id; float crease; float depth; float rasp; };

const int   TRIMFACET_MAX_DIRS = 64;
const float TRIMFACET_SPACING = 1.3;    // direction spacing / angle
const float TRIMFACET_JITTER = .15;     // direction jitter, x spacing
const float TRIMFACET_DAB = .3;         // dab normal offset along the stroke, x alpha
const float TRIMFACET_GOLDEN = 2.39996323;

// Support function of the stand-in (hull of the two ellipsoids) and the Gaussian
// radius of curvature of whichever ellipsoid is active in direction m.
float trimFacet_support_v(vec3 m, TrimFacetSpec s, float vol0, float vol1, out float Rg) {
    vec3 r0m = s.radii0 * m, r1m = s.radii1 * m;
    float e0_2 = dot(r0m, r0m), e1_2 = dot(r1m, r1m);
    float H0 = dot(s.center0, m) + sqrt(e0_2), H1 = dot(s.center1, m) + sqrt(e1_2);
    Rg = H0 >= H1 ? vol0 / e0_2 : vol1 / e1_2;
    return max(H0, H1);
}
float trimFacet_support(vec3 m, TrimFacetSpec s, out float Rg) {
    return trimFacet_support_v(m, s, s.radii0.x * s.radii0.y * s.radii0.z, s.radii1.x * s.radii1.y * s.radii1.z, Rg);
}

// Polynomial smooth max of width k (k = 0: max). Removes material; |grad| <= 1.
float trimFacet_smax(float a, float b, float k) {
    if (k <= 0.) return max(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return max(a, b) + h * h * k * .25;
}

TrimFacet trimFacet(float d, vec3 p, vec3 n, TrimFacetSpec s) {
    TrimFacet r = TrimFacet(d, 0., 0., 1e9, max(0., -d), 0.);
    if (s.angle <= 0. || s.coverage <= 0.) return r;                    // no cuts
    float sigma = TRIMFACET_SPACING * s.angle;
    int N = int(clamp(4. * PI / (sigma * sigma), 2., float(TRIMFACET_MAX_DIRS)));
    float invN = 2. / float(N), invCov = 1. / s.coverage;
    float vol0 = s.radii0.x * s.radii0.y * s.radii0.z, vol1 = s.radii1.x * s.radii1.y * s.radii1.z;
    // Seeded global rotation of the direction set (orthonormal frame from two hashes).
    vec3 ra = normalize(hash33(vec3(s.seed, 1.3, 7.7)) - .5 + vec3(0, 0, 1e-3));
    vec3 rb = normalize(cross(ra, normalize(hash33(vec3(s.seed, 4.1, 2.9)) - .5 + vec3(1e-3, 0, 0))));
    mat3 R = mat3(rb, cross(ra, rb), ra);

    float P1 = -1e9, P2 = -1e9, id1 = 0.;
    vec3 m1 = n, m2 = n;
    vec3 winM = n, winDir = vec3(1, 0, 0), winH = vec3(0);
    float winHz = 0.;
    bool winHasDir = false;
    for (int i = 0; i < TRIMFACET_MAX_DIRS; i++) {
        if (i >= N) break;
        float fi = float(i);
        vec3 h = hash33(vec3(fi, s.seed, 3.3));
        if (h.x >= s.coverage) continue;
        // Fibonacci direction i, jittered in its tangent plane.
        float z = 1. - (fi + .5) * invN, rr = sqrt(max(0., 1. - z * z)), ph = TRIMFACET_GOLDEN * fi;
        vec3 m = R * vec3(rr * cos(ph), rr * sin(ph), z);
        vec3 t1 = normalize(cross(m, abs(m.y) < .9 ? vec3(0, 1, 0) : vec3(1, 0, 0))), t2 = cross(m, t1);
        float ja = TAU * h.y, jr = TRIMFACET_JITTER * sigma * sqrt(h.z);
        m = normalize(m + jr * (cos(ja) * t1 + sin(ja) * t2));
        float alpha = s.angle * (.8 + .2 * h.x * invCov);
        float omca = 1. - cos(alpha);
        float hz = hash13(vec3(fi, s.seed, 7.1));
        bool stroke = fract(hz * 13.7) < s.stretch;
        if (!stroke) {
            float Rg, Hj = trimFacet_support_v(m, s, vol0, vol1, Rg);
            float P = dot(p, m) - Hj + Rg * omca;
            if (P > P1) {
                P2 = P1; m2 = m1; P1 = P; m1 = m;
                id1 = fract(h.y * 7.3); winM = m; winH = h; winHz = hz; winHasDir = false;
            } else if (P > P2) { P2 = P; m2 = m; }
        } else {
            t1 = normalize(cross(m, abs(m.y) < .9 ? vec3(0, 1, 0) : vec3(1, 0, 0))); t2 = cross(m, t1);
            float th = TAU * hz;
            vec3 dir = cos(th) * t1 + sin(th) * t2;
            vec3 stepD = (TRIMFACET_DAB * alpha) * dir;
            for (int j = 0; j < 2; j++) {
                vec3 mj = normalize(j == 0 ? m - stepD : m + stepD);
                float Rg, Hj = trimFacet_support_v(mj, s, vol0, vol1, Rg);
                float P = dot(p, mj) - Hj + Rg * omca;
                if (P > P1) {
                    P2 = P1; m2 = m1; P1 = P; m1 = mj;
                    id1 = fract(h.y * 7.3 + float(j) * .37); winM = m; winDir = dir; winH = h; winHasDir = true;
                } else if (P > P2) { P2 = P; m2 = mj; }
            }
        }
    }
    if (P1 < -1e8) return r;

    // Rasp phase: computed once for the winning facet only.
    float ph1 = 0., gr1 = 0.;
    if (s.rasp > 0. && winH.z < .6) {
        if (!winHasDir) {
            vec3 t1 = normalize(cross(winM, abs(winM.y) < .9 ? vec3(0, 1, 0) : vec3(1, 0, 0))), t2 = cross(winM, t1);
            float th = TAU * winHz;
            winDir = cos(th) * t1 + sin(th) * t2;
        }
        float pitch = s.raspPitch * (.75 + .5 * winH.z);
        ph1 = fract((dot(p, cross(winM, winDir)) + .35 * pitch * sin(TAU * dot(p, winDir) / (9. * pitch))) / pitch + winH.y * 9.);
        gr1 = 1. - abs(2. * ph1 - 1.);
    }

    // Ridge bevel between the two highest cuts, then the rim against the original.
    float cutv = P2 > -1e8 ? trimFacet_smax(P1, P2, s.burr) : P1;
    // Rasp only well inside a facet: faded to 0 at the ridge (P1 = P2) and the rim (P1 = d).
    float inside = min(P1 - P2, P1 - d);
    cutv += gr1 * clamp(inside / 4., 0., s.rasp);
    r.d = trimFacet_smax(d, cutv, .5 * s.burr);
    r.cut = smoothstep(0., max(.25 * s.burr, 1e-4), cutv - d);
    r.id = id1;
    r.rasp = r.cut * ph1;
    // Distance to the rim (cut meets original) and to the ridge (cut meets cut): value
    // difference over the difference of the two gradients.
    float rim = abs(P1 - d) / max(length(m1 - n), 1e-3);
    float ridge = P2 > d ? abs(P1 - P2) / max(length(m1 - m2), 1e-3) : 1e9;   // only where both cut
    r.crease = min(rim, ridge);
    return r;
}

// Inspection host | honed greenstone
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float bed=-.665;
float pixel;
TrimFacetSpec tool;
TrimFacet stone(vec3 p){
    vec3 q=p;
    q.x/=1.66;
    float l=length(q);
    TrimFacet f=trimFacet(l-.86,q,q/max(.00001,l),tool);
    f.d=trimFacet_smax(f.d,bed-p.y,.013);
    return f;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1,-1);
    float a=.0016;
    return normalize(e.xyy*stone(p+a*e.xyy).d+e.yyx*stone(p+a*e.yyx).d+
                     e.yxy*stone(p+a*e.yxy).d+e.xxx*stone(p+a*e.xxx).d);
}
float lightAt(vec3 p,vec3 l){
    float t=.012,v=1.;
    for(int i=0;i<26;i++){
        float d=stone(p+l*t).d;
        v=min(v,3.4*d/t);
        if(v<.001||t>3.)break;
        t+=max(.008,d);
    }
    return smoothstep(0.,1.,v);
}
float sq(float x){return x*x;}
vec3 finishStone(vec3 p,vec3 n,vec3 eye,vec3 l){
    TrimFacet f=stone(p);
    vec3 q=vec3(p.x+.62*p.y-.43*p.z,p.y-.32*p.x,p.z);
    vec3 stoneUV=q*vec3(3.,1.5,2.);
    float drift=fbm(stoneUV*1.4);
    stoneUV.x+=1.33*(drift-.5);
    float cloud=fbm(stoneUV*vec3(2.6,1.,1.));
    float grain=fbm(p*42.);
    vec4 grit=noised(p*167.);
    float cut=smoothstep(.001,.026,f.depth+.039*(grain-.5)+.022*(drift-.5));
    float seam=q.x+.33*(drift-.5)+.115*(cloud-.5)+.021*(grain-.5);
    float vein=abs(seam-.34);
    float white=fallstep(.002,.017,vein)*(.36+.78*grain)
        +.48*fallstep(.0,.005,abs(seam+.53))
        +.38*fallstep(0.,.006,abs(seam-.34+.28*(drift-.38)))
        +.14*fallstep(.0,.009,abs(seam-.29));
    float mixRock=smoothstep(.14,.86,cloud*.65+.23*drift+.12*grain);
    vec3 body=mix(vec3(.014,.027,.03),vec3(.076,.139,.122),mixRock);
    float crystal=smoothstep(.61,.79,grain*.54+grit.x*.46);
    body+=vec3(.044,.051,.046)*crystal*smoothstep(.16,.6,cloud);
    vec3 rind=mix(vec3(.046,.054,.047),vec3(.16,.136,.096),smoothstep(.16,.82,cloud+grain*.38-.19));
    vec3 color=mix(mix(rind,body,cut),vec3(.54,.49,.34),sat(white)*(.5+.5*cut))*(.78+.44*grain+.17*(grit.x-.5));
    float edge=fallstep(.001,.012,f.crease);
    vec3 bump=(.6*grit.yzw+noised(p*56.).yzw)*mix(.19,.024,cut);
    vec3 m=normalize(n+bump-n*dot(bump,n));
    float h=sat(m.y*.5+.5),nl=max(0.,dot(m,l));
    float ao=smoothstep(0.,.54,p.y-bed);
    vec3 diffuse=color*(vec3(.19,.24,.32)*(.25+h)+vec3(1.35,1.22,1.02)*nl+
                 vec3(.23,.15,.094)*(1.-h))*(.28+.72*ao);
    vec3 r=reflect(-eye,m);
    float blur=mix(.62,.21,cut)+.13*(grain-.5);
    vec3 spec=vec3(3.8,3.5,3.)*exp(-sq(length(r-l+.19*p)/blur));
    spec+=vec3(2.1,2.9,3.6)*exp(-sq(length(r-normalize(vec3(.9,.58,-.55))+.18*p)/.37));
    spec+=vec3(.34,.44,.52)*smoothstep(-.22,.45,r.y);
    spec+=vec3(2.5,2.4,2.15)*exp(-sq((r.y+.14*p.y-.78)/.19)-sq((r.x+.2*p.x+.15)/.72))*smoothstep(-.1,.3,r.z);
    float fres=.042+.42*pow(1.-sat(dot(eye,m)),5.);
    return diffuse*(1.+.23*edge)+spec*fres*(.32+.68*cut)*(.4+.6*ao);
}
vec3 render(vec2 uv,vec3 eye,vec3 l){
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 o=eye*4.+uv.x*right+uv.y*up+vec3(0,.04,0);
    if(uCamMode==1)o+=vec3(.26,.08,.42);
    float floorT=(o.y-bed)/eye.y;
    float radical=2.17-dot(o-eye*4.,o-eye*4.);
    float t=4.-sqrt(max(0.,radical)),stop=min(floorT,8.-t);
    if(radical>0.)for(int i=0;i<90;i++){
        if(t>stop)break;
        vec3 p=o-t*eye;
        float d=stone(p).d;
        if(d<.00012)return finishStone(p,normalAt(p),eye,l);
        t+=d*.97;
    }
    vec3 p=o-eye*floorT;
    float d=stone(p).d;
    float shadow=lightAt(p,l);
    float pool=exp(-.13*dot(p.xz+vec2(.95,.1),p.xz+vec2(.95,.1)));
    float dust=.64+.59*fbm(p.xz*3.)+.15*vnoise(p.xz*142.);
    return vec3(.066,.059,.054)*dust*(.24+.76*pool)*(.27+.73*shadow)*(.1+.9*smoothstep(.0,.36,d));
}
// Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
void main(){
    tool=trimFacetSpec();
    tool.center0=vec3(0);tool.center1=-tool.center0;
    tool.radii0=tool.radii1=vec3(.86);
    tool.angle=.45;tool.coverage=.976;tool.burr=.007;tool.rasp=.00009;tool.seed=7.;
    float phase=TAU*(fract(uTime/3.)-.4);
    float a=.26+.51*sin(phase),b=.36+.13*cos(phase);
    vec3 eye=vec3(sin(a)*cos(b),sin(b),cos(a)*cos(b));
    vec3 l=normalize(vec3(-.69,1.,.43));
    if(uLightMode==2)l=normalize(vec3(1.,.2,.2));
    if(uLightMode==3)l=normalize(vec3(-.36,.55,-1.));
    pixel=max(3.42/uResolution.x,2.16/uResolution.y)*(uCamMode==1?.4:1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixel;
    vec2 aa=vec2(.24,-.24)*pixel;
    vec3 c=.5*(render(uv+aa,eye,l)+render(uv-aa,eye,l));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
