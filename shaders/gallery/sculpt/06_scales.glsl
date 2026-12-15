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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-06-scales
// 06 scales — imbricated (roof-tile) reptile / fish scales.
//
// Process. Each scale is a keratin plate rooted in the skin at its anchor and
// growing toward the tail. The row in front (toward the head) lies on top: its
// free rear edge covers the roots of the row behind. Each plate is tilted a
// little, so its free edge stands proud of the plate below by about one plate
// thickness; the edge is rounded and casts a shallow shaded slot. Growth rings
// run parallel to the free edge, faint striae fan out from the growth focus
// near the root, and keeled species carry a central ridge.
//
//   side view along the body (head ->, tail <-):
//
//        free edge         free edge         free edge
//     ____---~~~\     ____---~~~\     ____---~~~\                 each plate rises
//  ---  covered   \---  covered   \---  covered   \---            ~1 thickness per row
//                  ^ slot (shallow groove at the foot of the rounded edge)
//
// Model (v3). One continuous height field: h = max over nearby scales of
//   f_i = tilt * (rowY_i - Y)              plate: 0 at the root row line, rising toward the tip
//       + dome + keel + detail             shape, faded out over the covered root third
//       - drop * k(e_i)                    rounded free edge: k = (1 - e/bevel)^2 inside the
//                                          outline's edge band, continued linearly outside
// with e_i the signed outline distance (lattice units, + inside), tilt = rise / P,
// P the row pitch and drop = rise + dome + keel + margin. Because every row's plate is
// exactly `rise` higher than the row behind at the same point, the front row always
// wins inside its outline and the max switches only on the rounded edge walls: the
// field is continuous, there are no voids and no plate can poke through the one in
// front. A shallow slot (undercut x gap) is carved into the lower plate at the foot
// of each exposed edge. Bare skin (h = 0, the root line level) shows only where the
// outlines do not cover the plane.
//
// Lattice. uv.x runs around / across the rows (1 unit = column pitch), uv.y along the
// body toward the head; tips point to -y. Rows are spaced P = L * (1 - overlap) and
// alternate a half-column offset. Scale length L = aspect * width.
// Closed tubes: set `columns` to the integer number of columns around the tube and
// feed uv.x = columns * angle / TAU (any branch cut): the per-scale jitter is hashed
// modulo `columns`, so the lattice closes exactly with whole scales across the seam.
//
// Size gradient. scales(uv, s): scales stay one per cell while the cell grows as
// size(y) = exp(taper * y); the row coordinate is Y = (1 - e^{-taper y}) / taper. This
// is exactly conformal on a tube of radius rho0 * exp(taper * y) (y in column pitches
// at rho0) with a fixed column count, so the taper never cuts a scale. For any other
// radius profile rho(s) along arclength s use scalesLattice(vec2(uv.x, Y), size, s)
// with size = rho(s) / rho0 and Y(s) = integral ds / (TAU * rho(s) / columns): the
// lattice is then conformal on that tube (example: the logistic tail in
// scenes/06_scales.glsl has a closed-form Y). `.h` and `.edge` are multiplied by size.
//
// v3 changes. v2 took a per-cell max of plates that rose from the skin, so their
// walls were vertical cliffs and free edges overhung slots of bare skin; the field
// jumped at every free edge (lip99 2.0, overshoot and holes on a quarter of the image).
// v3 is the continuous imbricated field above. Height fields are now absolute, in
// column pitches (lattice units), multiplied by the local size:
//   rise   = step of the free edge over the plate behind (plate thickness + clearance)
//   dome, keel, ringDepth, striaDepth, undercut = heights in column pitches
//   bevel  = width of the rounded edge band, lattice units (floored at .02 internally,
//            so 0 means "sharpest supported edge", never a discontinuity)
//   gap    = width of the slot at the foot of the edge (0 = no slot)
// New: `columns` (closed-tube wrap), scalesLattice() (caller-mapped lattice),
// scalesBound() (height bound and slope bound), Scales.anchor (winning scale's root
// centre in lattice coords, for pigment patterns).
//
// Spec (supported extremes; amount fields accept exactly 0 = off)
//   shape       0 rounded cycloid, 1 pointed lanceolate, 2 hexagonal; fractions blend   0 .. 2
//   aspect      scale length / width, > 0                                               .7 .. 2
//   width       scale width / column pitch, > 0 (>= ~1.1 leaves almost no bare skin)    .9 .. 1.5
//   overlap     share of a scale's length under the row in front (clamped to .8)       .2 .. .6
//   rise        free-edge step, column pitches (0 = flat mosaic, no imbrication)        0 .. .12
//   dome        cross curvature, column pitches                                         0 .. .06
//   keel        central keel height, column pitches                                     0 .. .05
//   keelWidth   keel half width, share of the scale half width (0 = no keel)            0 .. .4
//   bevel       rounded edge band, lattice units (0 = sharpest: .02)                    0 .. .25
//   undercut    slot depth, column pitches                                              0 .. .03
//   gap         slot width, lattice units                                               0 .. .15
//   rings       growth rings focus -> edge                                              0 .. 10
//   ringDepth   ring ridge height, column pitches                                       0 .. .006
//   striae      radial striae over the half circle                                      0 .. 40
//   striaDepth  striae depth, column pitches                                            0 .. .003
//   jitterSize  per-scale size variation, +- share                                      0 .. .1
//   jitterAngle per-scale rotation about the root, +- radians                           0 .. .12
//   raised      extra tip lift of the rare lifted scales, x rise                        0 .. 1
//   taper       d ln(size) / d uv.y for scales()                                        -.05 .. .05
//   columns     integer columns around a closed tube (0 = open sheet)
//
// Result
//   h        height, column pitches x size, 0 = bare skin at the root line
//   id       per-scale random 0..1 (seam-safe with `columns`); cell = (column, row)
//   local    (across -1..1, root 0 -> tip 1) of the visible scale
//   edge     distance inside the outline to its edge, lattice units x size
//   ring     growth-ring phase (integer steps = rings, 0 at focus)
//   overlap  0..1 slot mask: 1 at the foot of an overlying free edge (shadow, dirt)
//   keel     keel mask 0..1;   size = local size factor
//   anchor   lattice (X, Y) of the visible scale's root centre
//
// Bound. scalesBound(s) = (hmax, lip): h <= hmax * size and |grad h| <= lip in lattice
// units (column pitch = 1). For relief A * h (A = physical column pitch at size 1) on a
// base distance d, return (d - A * h) / sqrt(1 + (lip * m)^2) with m >= 1 the local
// lattice stretch (curvature) and STEP_SCALE <= .9. Defaults: hmax ~ .17, lip ~ 2.9.
//
// Cost: ~3 rows x 2 columns candidates; per candidate 1 hash32, 1 sin/cos pair,
// 2 lengths; rings/striae (1 atan, 2 cos) only inside an outline. No noise.

struct ScalesSpec {
    float shape, aspect, width, overlap;
    float rise, dome, keel, keelWidth;
    float bevel, undercut, gap;
    float rings, ringDepth, striae, striaDepth;
    float jitterSize, jitterAngle, raised;
    float taper;
    float columns;
};

ScalesSpec scalesSpec() {
    ScalesSpec s;
    s.shape = .75; s.aspect = 1.5; s.width = 1.24; s.overlap = .45;
    s.rise = .05; s.dome = .022; s.keel = .03; s.keelWidth = .13;
    s.bevel = .11; s.undercut = .012; s.gap = .07;
    s.rings = 5.; s.ringDepth = .003; s.striae = 24.; s.striaDepth = .0015;
    s.jitterSize = .05; s.jitterAngle = .05; s.raised = .3;
    s.taper = 0.;
    s.columns = 0.;
    return s;
}

struct Scales {
    float h, id;
    vec2  cell, local;
    float edge, ring, overlap, keel, size;
    vec2  anchor;
};

// Outline in the normalised scale frame (x across -1..1, y root -1 .. tip +1),
// signed distance in normalised units, + inside. All three are proper SDFs of
// unit extent, so blending them keeps the free edge well defined.
float scales_outline(vec2 n, float shape) {
    vec2 a = abs(n);
    float cycloid = 1. - length(n);
    float lanceolate = 1.0417 - length(vec2(a.x + .2917, n.y));   // vesica: tips at y=+-1, half width .75
    float hexagon = .866 - max(a.x, .5 * a.x + .866 * a.y);       // pointy-top, circumradius 1
    return mix(mix(cycloid, lanceolate, sat(shape)), hexagon, sat(shape - 1.));
}

// Shared derived quantities: x = L, y = P, z = bevel width, w = drop.
vec4 scales_dims(ScalesSpec s) {
    float L = max(s.aspect * s.width, 1e-3);
    float P = max(L * (1. - clamp(s.overlap, 0., .8)), 1e-3);
    float bw = max(s.bevel, .02);
    float drop = s.rise * (1.25 + s.raised) + s.dome + s.keel + s.ringDepth + .004;
    return vec4(L, P, bw, drop);
}

vec2 scalesBound(ScalesSpec s) {
    vec4 dm = scales_dims(s);
    float L = dm.x, P = dm.y, bw = dm.z, drop = dm.w;
    float hx = max(.5 * s.width * (1. - s.jitterSize), 1e-3);
    float tilt = s.rise / P;
    float hmax = tilt * L * (1. + s.jitterSize) + s.rise * s.raised + s.dome + s.keel + s.ringDepth + .001;
    float kw = max(s.keelWidth, .02);
    float plate = tilt * (1. + 2. * s.raised) + 2. * s.dome / hx + (s.keelWidth > 0. ? 1.6 * s.keel / (kw * hx) : 0.)
                + 3. * PI * s.ringDepth * s.rings / L + 2. * s.striaDepth * s.striae / hx;
    float diff = s.rise * (1. + s.raised) + s.dome + s.keel + s.ringDepth;
    float edge = 2. * sqrt(diff * drop) / bw;
    float groove = s.gap > 0. ? 4. * s.undercut / s.gap : 0.;
    // the steepest plate slopes and the steepest edge walls are not at the same place: the
    // plain sum over-estimates ~2x (measured on tests/06_scales close views); keep a margin
    return vec2(hmax, max(plate, edge) + .3 * min(plate, edge) + .5 * groove);
}

const int SCALES_MAX_CAND = 18;                  // 6 rows x 3 columns: every candidate the loops can visit

Scales scalesLattice(vec2 X, float size, ScalesSpec s) {
    vec4 dm = scales_dims(s);
    float L = dm.x, P = dm.y, bw = dm.z, drop = dm.w;
    vec2 half_ = .5 * vec2(s.width, L);
    float metric = min(half_.x, half_.y);
    float tilt = s.rise / P;
    float szMax = 1. + s.jitterSize;
    float margin = max(.06, s.gap) + .01;                          // falloff below skin beyond this
    // Rows whose outline (+ margin) can reach Y: root row line in [Y - m, Y + L szMax + m].
    float rLo = floor((X.y - margin - .1) / P) + 1.;
    float rHi = floor((X.y + L * szMax + margin + .1) / P);
    // Columns: centre within R of x (half width, rotation sweep of the tip, margin).
    float R = half_.x * szMax + L * szMax * abs(sin(s.jitterAngle)) + margin;
    vec2 focus = vec2(0., -.7);                                    // growth centre, near the root

    Scales o;
    o.h = 0.; o.id = 0.; o.cell = vec2(0); o.local = vec2(0); o.edge = 0.; o.ring = 0.;
    o.overlap = 0.; o.keel = 0.; o.size = size; o.anchor = vec2(0);
    vec3 cand[SCALES_MAX_CAND];                                    // (e, own plate top, unused)
    int m = 0;
    for (int j = 0; j < 6; j++) {
        float row = rLo + float(j);
        if (row > rHi) break;
        float xo = .5 * mod(row, 2.);
        float cLo = ceil(X.x - xo - R), cHi = floor(X.x - xo + R);
        for (int i = 0; i < 3; i++) {
            float col = cLo + float(i);
            if (col > cHi) break;
            vec2 cell = vec2(col, row);
            vec2 hc = vec2(s.columns > 0. ? mod(col, s.columns) : col, row);
            vec3 rnd = hash32(hc + 17.31);
            float sz = 1. + s.jitterSize * (2. * rnd.x - 1.);
            vec2 anchor = vec2(col + xo, row * P);
            vec2 q = rot2(s.jitterAngle * (2. * rnd.y - 1.)) * (X - anchor) / sz;
            vec2 n = vec2(q.x / half_.x, -q.y / half_.y - 1.);
            float on = scales_outline(n, s.shape);
            float e = on * metric * sz;
            float along = .5 + .5 * n.y;
            float nx = clamp(n.x, -1., 1.);

            // plate: exactly `rise` per row, so the row in front always lies higher
            float pl = tilt * (row * P - X.y);
            float lift = s.raised * pow(rnd.z, 6.) * s.rise * sat(along) * sat(along);
            float aw = smoothstep(.1, .6, along);                  // shape fades over the covered root
            float dome = s.dome * (1. - nx * nx) * aw;
            float keel = 0.;
            if (s.keel > 0. && s.keelWidth > 0.) {
                float kx = sat(abs(nx) / s.keelWidth);
                keel = (1. - kx * kx) * (1. - kx * kx) * smoothstep(.15, .75, along);
            }
            float top = pl + lift + dome + s.keel * keel;
            float detail = 0., ringPh = 0.;
            if (e > 0.) {
                // Growth rings: scaled copies of the outline about the focus (outline ~ SDF,
                // so |n-f| / (|n-f| + outline) is the scale factor that puts n on the edge).
                vec2 nf = n - focus;
                float lam = length(nf) / (length(nf) + on);
                ringPh = lam * s.rings;
                float ridge = s.rings > 0. ? .5 + .5 * cos(TAU * ringPh) : 0.;
                float stria = s.striae > 0. ? (.5 + .5 * cos(atan(nf.x, nf.y + 1e-7) * s.striae)   /* atan(0,0) guard at the focus */) * sat(2. * lam) : 0.;
                detail = (s.ringDepth * ridge * ridge * ridge - s.striaDepth * stria) * smoothstep(0., bw, e) * aw;
            }
            // rounded free edge: convex parabola over the band, linear beyond the outline
            float ke = 1. - e / bw;
            float k = e >= bw ? 0. : (e >= 0. ? ke * ke : 1. - 2. * e / bw);
            float f = top + detail - drop * k;
            if (m < SCALES_MAX_CAND) { cand[m] = vec3(e, top, 0.); m++; }
            if (f > o.h) {
                o.h = f; o.id = hash12(hc + 3.7); o.cell = cell; o.local = vec2(n.x, sat(along));
                o.edge = max(e, 0.) * size; o.ring = ringPh; o.keel = keel; o.anchor = anchor;
            }
        }
    }
    // Slot at the foot of every exposed free edge: carved into whatever lies below that
    // edge, weighted by how far the surface sits under the edge's own plate (0 on the
    // plate itself and next to same-row neighbours, 1 on the row behind).
    if (s.undercut > 0. && s.gap > 0.) {
        float g = 0.;
        for (int i = 0; i < SCALES_MAX_CAND; i++) {
            if (i >= m) break;
            float x = -cand[i].x / s.gap;
            if (x <= 0. || x >= 1.) continue;
            float below = sat((cand[i].y - o.h) / max(.6 * s.rise, 1e-3));
            g = max(g, 4. * x * (1. - x) * below);
        }
        o.h -= s.undercut * g;
        o.overlap = g;
    }
    o.h *= size;
    return o;
}

Scales scales(vec2 uv, ScalesSpec s) {
    float k = s.taper;
    float Y = abs(k) < 1e-5 ? uv.y : (1. - exp(-k * uv.y)) / k;
    return scalesLattice(vec2(uv.x, Y), exp(k * uv.y), s);
}


// Host | A banded serpent on iron-rich shale
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float endT=12.18;
float sq(float x){return x*x;}
float coil(float t){
 float d=t+.61;
 t-=d*exp(-sq(d/.18));
 return 1.72-.355*exp(-sq((t+.64)/.67))+.337*t+.14*sin(2.*t+.3)+.085*sin(3.*t);}
float girth(float t){
 float jaw=.413+.114*smoothstep(.16,.72,t);
 return mix(jaw,.94+.045*sin(1.5*t),smoothstep(.57,1.42,t))
 *(1.-.968*sat((t-10.72)/(endT-10.72)));
}
float thickness(float t,float b){
 return mix(.308+.064*smoothstep(.17,.67,t),.87*b,smoothstep(.38,1.28,t));
}
// The neck flows into a wider skull, tapering to a rounded rostral plate.
float midline(float x){return -.539-.49*x+.186*x*x;}
vec3 skullSpace(vec3 p){
 float x=p.x+1.52;
 return vec3(x,abs(p.y-midline(x)),p.z);
}
float lipZ(float x){return .285+.051*smoothstep(.17,1.53,x)+.024*exp(-sq((x-.08)/.39));}
float widthAt(float x){
 return .527+.176*smoothstep(-.37,.11,x)-.382*smoothstep(.08,1.44,x);
}
vec3 orbitCenter(){return vec3(.803,.399,.593);}
vec3 nostrilCenter(){return vec3(1.351,.225,.539);}
float skull(vec3 q){
 float x=q.x, z=q.z;
 float w=widthAt(x);
 float b=.427+.051*smoothstep(-.33,.29,x)-.110*smoothstep(.33,1.47,x);
 float h=.358+.058*smoothstep(-.33,.18,x)-.145*smoothstep(.18,1.48,x);
 float apex=max(x-1.331,0.)/.325+min(x+.196,0.)/.435;
 float vertical=(z-b)/h;
 float chin=smoothstep(.03,.39,b-z);
 float y=q.y/(w*(1.-.106*chin));
 float d=(pow(pow(y,2.35)+pow(abs(vertical),2.5)+sq(apex),.42)-1.)*min(w,h);
 vec3 orbital=q-orbitCenter();
 float ring=length(orbital);
 d=smax(d,.132-ring,.027);
 vec3 brow=(q-vec3(.728,.333,.677))*vec3(.56,1.,1.52);
 d=smin(d,(length(brow)-.079)*.76,.052);
 d=smax(d,.043-length((q-nostrilCenter())*vec3(.81,1.,1.24)),.014);
 float seam=abs(z-lipZ(x));
 d+=.011*exp(-sq(seam/.014))*smoothstep(-.19,.12,x);
 return min(d,ring-.116);
}

// Two windings. Resolve a point against the local tangent plane and rounded ends.
vec4 body(vec3 p){
 float a=mod(3.48-atan(p.y,p.x+1.e-7),TAU);
 float r=length(p.xy);
 vec4 best=vec4(10.);
 for(int i=-1;i<=2;i++){
   float t=a+float(i)*TAU;
   if(t< -1.4||t>endT+.7)continue;
   float u=clamp(t,.147,endT);
   float R=coil(u), b=girth(u);
   float dx=r*cos(t-u)-R, dy=r*sin(t-u);
   float height=thickness(u,b);
   float z=(p.z-height)*b/height;
   float d=length(vec3(dx,dy,z))-b;
   d*=height/b;
   if(d<best.x)best=vec4(d,t,dx,z);
 }
 if(p.x<.75&&p.x> -2.6&&p.y<.64&&p.y> -2.03&&p.z<1.52){
    vec3 q=skullSpace(p);
    float head=skull(q);
    if(head<best.x+.204){
      best.x=smin(best.x,head,.204);
      if(best.y>2.0)best.y=-1.;
    }
 }
 return best;
}
float occlusion(vec3 p,vec3 l){
 float sh=1.;
 for(int i=0;i<22;i++){
  float t=.04+.036*float(i)+.009*sq(float(i));
  sh=min(sh,sat(.5+2.6*body(p+l*t).x/t));
 }
 return sh;
}
vec3 render(vec2 screen){
 float phase=TAU*fract(uTime/3.);
 vec3 L=normalize(vec3(-.79+.94*sin(phase+1.),.45+.5*cos(phase+1.),1.04));
 if(uLightMode==2)L=normalize(vec3(-1.,.2,.24));
 if(uLightMode==3)L=normalize(vec3(.25,1.,.45));
 vec3 V=normalize(vec3(0.,-.86,1.));
 vec3 p=(uCamMode==1?vec3(-1.104,-.606,.55):vec3(0.,-.46,.8))
 +vec3(screen.x,screen.y*V.z,-screen.y*V.y)*(uCamMode==1?3.52:13.32);
 p+=V*((2.12-p.z)/V.z);
 vec4 h;
 for(int i=0;i<64;i++){
   h=body(p);
   if(h.x<.0006||p.z<=0.)break;
   p-=V*max(.0004,.62*h.x);
 }
 vec3 albedo,N;
 float catchlight=0.;float lipShadow=1.;float eye=0.;float ao=1.,gloss=.0,shine=.0;
 if(p.z<=0.||h.x>.001){
   p-=V*(p.z/V.z);
   vec2 q=rot2(.35)*p.xy*vec2(1.,2.);
   float m=fbm(q*3.3+fbm(q*1.4)),grain=vnoise(q*51.);
   vec3 grit=voronoi2(q*8.+m*1.1,.97);
   float flake=smoothstep(.83,.99,grit.z)*smoothstep(.01,.11,grit.x);
   float bed=fbm(q*vec2(1.2,2.3));
   float crack=fallstep(.003,.023,abs(bed-.44));
   albedo=mix(vec3(.033,.029,.027),vec3(.162,.132,.096),.24*m+.36*m*m)*(grain*.48+.76);
   albedo*= (.66+.57*bed+.46*flake-.34*crack);
   N=normalize(vec3(.18*noised(q*27.).yz+.14*noised(q*8.).yz,1.));
   ao=smoothstep(-.025,.24,body(p).x);
 }else{
   float t=h.y;
   vec2 e=vec2(.001,0.);
   N=normalize(vec3(body(p+e.xyy).x-body(p-e.xyy).x,body(p+e.yxy).x-body(p-e.yxy).x,body(p+e.yyx).x-body(p-e.yyx).x));
   vec3 T=normalize(cross(N,vec3(p.y,-p.x,0.)));
   vec3 B=cross(N,T);
   float angle=atan(h.z,h.w+.00001);
   float arc=1.72*t+.1685*t*t;
   ScalesSpec s=scalesSpec();
   s.columns=38.;s.shape=.72;s.width=1.35;s.aspect=1.18;s.overlap=.55;
   s.jitterAngle=.081;s.jitterSize=.074;s.keel=.026;s.keelWidth=.24;s.dome=.033;s.rise=.067;s.bevel=.106;
   float dt=clamp(t-10.72,0.,1.46);
   float k=.968/1.46;
   float stretch=5.33*(-log(1.-k*dt)/k-dt);
   vec2 uv=vec2(angle*s.columns/TAU,-(arc+stretch)*6.43);
   Scales a=scales(uv,s);
   float eps=.024;
   vec2 slope=vec2(scales(uv+vec2(eps,0),s).h-scales(uv-vec2(eps,0),s).h,
                   scales(uv+vec2(0,eps),s).h-scales(uv-vec2(0,eps),s).h)/(.02+2.*eps);
   float fade=smoothstep(.078,.43,t)*(1.-smoothstep(11.45,12.11,t));
   vec2 local=a.local;
   float grain=vnoise(uv*12.);
   vec2 fibres=vec2(local.x/(.42+local.y),local.y);
   vec3 grainN=noised(fibres*vec2(26.,7.)+a.id*11.);
   slope+=.075*grainN.yz;
   // Compare the next lip with the light ray in the plate tangent frame.
   vec2 ray=vec2(dot(L,T),dot(L,B));
   float nl=dot(N,L);
   for(int j=1;j<=3;j++){
     float run=.066*float(j);
     float room=a.h+run*max(.0,nl)-scales(uv+run*ray,s).h;
     lipShadow=min(lipShadow,1.-.66*fade*fallstep(-.047,.008,room));
   }
   N=normalize(N+fade*(-T*slope.x-B*slope.y));
   float x=abs(sin(PI*a.anchor.x/s.columns))*2.;
   float y=-a.anchor.y/6.43;
   float f=abs(fract(y/3.35+.084*sin(y*.94)+.04*sin(y*1.7))-.5)*2.+.76*x;
   f+=.26*(a.id-.5)+.18*(fbm(uv*.45)-.5)+.08*local.x;
   float fleck=fbm(uv*3.2+local*1.8);
   albedo=mix(vec3(.185,.074,.028),vec3(.025,.012,.009),smoothstep(.35,.71,f+.2*fleck));
   albedo=mix(albedo,vec3(.58,.403,.215),smoothstep(.80,1.,f));
   albedo=mix(albedo,vec3(.093,.042,.019),smoothstep(1.09,1.38,f));
   albedo=mix(albedo,vec3(.028,.014,.009),.86*smoothstep(.575,.76,fleck));
   float bands=sin(arc*4.6+.62*sin(arc*2.)+.21*sin(angle*2.)+.18*(grain-.5));
   albedo=mix(albedo,mix(vec3(.012,.009,.008),vec3(.65,.52,.34),smoothstep(-.2,.18,bands)),smoothstep(10.48,10.95,t));
   albedo*=.44+.52*a.id+.21*grain+.45*grainN.x;
   albedo+=vec3(.075,.044,.018)*smoothstep(.72,.96,local.y);
   ao=mix(1.,(.24+.76*smoothstep(.0,.131,a.h))*(1.-.56*a.overlap),fade);
   ao=mix(ao,.75,smoothstep(11.45,12.17,t));
   gloss=34.+39.*a.id;shine=.13+.21*grainN.x;
   vec3 q=skullSpace(p);
   if(q.x>-.97 && t<.68 && p.y<.54){
     float wd=widthAt(q.x),z=q.z,xx=q.x;
     float l=z-lipZ(xx);
     float mask=smoothstep(-.94,-.39,xx)*fallstep(.102,.461,t);
     float marbling=fbm(q*14.)-.5;
     float freckle=vnoise(q*91.);
     vec3 orb=q-orbitCenter();
     float orbit=length(orb);
     float nostril=length((q-nostrilCenter())*vec3(.81,1.,1.24));
     float side=q.y/wd;
     float stripe=z-(.53+.061*smoothstep(.08,.8,xx)+.012*sin(7.*xx));
     float path=abs(stripe)-.073+.044*smoothstep(.61,1.32,xx)+.024*marbling;
     float flank=smoothstep(.49,.89,side);
     float band=fallstep(-.009,.012,path)*flank*smoothstep(-.446,-.075,xx);
     float edgeLine=fallstep(-.013,.003,abs(path-.027)-.019)*flank;
     vec3 chestnut=mix(vec3(.076,.031,.012),vec3(.282,.118,.038),sat(.43+.76*marbling+.28*xx));
     vec3 ink=vec3(.024,.011,.008);
     vec3 cream=vec3(.66,.45,.229);
     vec3 face=chestnut;
     // Paired flame marks follow the parietal shields.
     float taper=fallstep(.44,1.10,xx)*smoothstep(-.55,.01,xx);
     float trail=abs(side-(.27+.29*smoothstep(-.31,.85,xx))+.102*marbling);
     face=mix(face,ink,.65*taper*fallstep(.062,.092,trail)*smoothstep(.56,.72,z));
     face=mix(face,cream,.27*taper*fallstep(.014,.039,abs(trail-.109))*smoothstep(.58,.73,z));
     face=mix(face,cream,.74*edgeLine);
     face=mix(face,ink,band);
     float lipMask=fallstep(.086,.133,l+.023*marbling-.026*taper)*smoothstep(-.39,.025,xx);
     face=mix(face,mix(cream*.62,cream,smoothstep(-.14,.06,l)),lipMask);
     vec2 uvH=vec2(xx+.13*q.y,q.y+.29*(.62-z));
     uvH.y+=smoothstep(.1,.83,xx)*.037*sin(19.*xx)*q.y;
     uvH.x+=.10*min(0.,xx)+.008*marbling;
     vec3 plate=voronoi2(uvH*vec2(6.3,7.2)+.026*marbling,.67);
     float cut=plate.x;
     vec2 zeta=uvH*vec2(6.3,7.2)+.026*marbling;
     vec2 de=vec2(.052,0.);
     vec2 roll=vec2(voronoi2(zeta+de,.67).x-voronoi2(zeta-de,.67).x,
                     voronoi2(zeta+de.yx,.67).x-voronoi2(zeta-de.yx,.67).x);
     vec3 scuteSlope=vec3(roll.x,sign(p.y-midline(xx))*roll.y,-.29*roll.y);
     scuteSlope-=N*dot(N,scuteSlope);
     N=normalize(N-mask*1.12*scuteSlope*fallstep(.005,.138,cut)*(1.-lipMask));
     float lab=xx*6.4+1.6*l+1.36*max(xx-1.25,0.)-.54*q.y;
     float suture=abs(fract(lab+.48)-.5);
     cut=mix(cut,suture,lipMask);
     float rim=fallstep(.0,.048,cut);
     float freckling=smoothstep(.53,.77,fbm(q*41.)+.19*(freckle-.5));
     face*=.67+.32*plate.z+.22*freckle+.38*marbling-.32*freckling;
     face+=vec3(.074,.047,.016)*smoothstep(.06,.18,cut)*vnoise(q*31.);
     face*=1.-.54*rim;
     face=mix(face,ink,.89*fallstep(.003,.016,abs(l))*smoothstep(-.16,.14,xx));
     face*=1.-.94*fallstep(.035,.052,nostril);
     face=mix(face,ink,.96*fallstep(.129,.155,orbit));
     vec3 g=noised(p*94.).yzw;
     N=normalize(N+mask*(.052*g+.045*grainN.y*T+.05*grainN.z*B));
     shine=mix(shine,(.12+.22*plate.z)*(1.-.68*rim),mask); gloss=mix(gloss,49.+32.*plate.z,mask);
     if(orbit<.119){
       // Cornea over a honey-coloured iris and vertical pupil.
       vec3 outward=normalize(vec3(.24,.82,.54));
       vec3 horizontal=normalize(cross(outward,vec3(0.,0.,1.)));
       vec3 vertical=cross(horizontal,outward);
       vec2 iris=vec2(dot(orb,horizontal),dot(orb,vertical));
       float r=length(iris)/.116;
       float phi=atan(iris.y,iris.x+.00001);
       float rays=vnoise(vec2(phi*29.,r*3.))+.43*vnoise(vec2(phi*61.,r*7.));
       float pupil=length(iris*vec2(33.,11.2));
       vec3 amber=mix(vec3(.13,.041,.007),vec3(.76,.39,.072),sat(.66*rays+.17-.53*r));
       face=mix(amber,vec3(.011,.005,.002),smoothstep(.66,.89,r));
       face=mix(vec3(.001,.002,.003),face,smoothstep(.89,1.07,pupil));
       vec3 en=normalize(orb);en.y*=sign(p.y-midline(xx));
       N=en;shine=.42;gloss=211.;eye=1.;
       catchlight=pow(sat(dot(en,normalize(vec3(-.094,-.645,.78)))),310.);
     }
     albedo=mix(albedo,face,mask);ao=mix(ao,.99,mask);
   }
 }
 float sh=lipShadow*occlusion(p+N*.014,L);
 vec3 H=normalize(L+V);
 vec3 c=albedo*(vec3(.19,.22,.28)*(.67+.33*N.z)+vec3(1.22,1.07,.89)*max(dot(N,L),0.)*sh);
 c+=shine*pow(max(.0001,dot(N,H)),gloss)*sh;
 c+=shine*vec3(.45,.61,.84)*pow(max(.0001,dot(N,normalize(V+vec3(.85,.45,.26)))),29.);
 c=c*ao+.002+vec3(.84,1.,1.26)*catchlight;
 // ACES approximation by Krzysztof Narkowicz
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 return pow(c,vec3(.4545));
}
void main(){
 vec2 q=(gl_FragCoord.xy-.5*uResolution)/uResolution.x;

 vec2 r=vec2(.125,.375)/uResolution.x;
 vec3 c=.25*(render(q+r)+render(q-r)+render(q+vec2(r.y,-r.x))+render(q+vec2(-r.y,r.x)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
