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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-materials-lib-11-honeycomb
// =============================================================================
// 11 · paperCell — expanded paper honeycomb: glued kraft strips pulled open
// =============================================================================
// Process. Paper honeycomb (packaging cores, display blocks, decorations) is made
// flat: long paper ribbons are stacked on top of each other, each glued to the
// one below along straight glue lines of width g that run across the ribbon,
// at pitch S = 2 g + 2 gf, staggered by S / 2 between alternate interfaces.
// The glued stack (the "log") is knife-cut into slices of height H; pulling a
// slice open perpendicular to the ribbons turns every ribbon into a trapezoid
// wave: the glued flats stay flat (each pair is a DOUBLE wall: two plies and a
// glue film), the free walls between them (single ply, length gf) swing open by
// an angle theta. Paper does not stretch, so the block CONTRACTS along the
// ribbons as it opens (node pitch P = 2 g + 2 gf cos theta) while the stack
// grows (strip amplitude A = gf sin theta). Pulled by its end strips the
// opening is not uniform: a glued-on end board keeps the first strip near its
// flat length, so cells there stay almost-closed slits and the block necks
// where it opens most.
//
//   plan (x along the ribbons, z = stacking / pull direction), one period S:
//
//      strip k+1   ____/‾‾‾‾\____/‾‾‾‾\        ‾‾‾‾ top flat of k+1 (free side)
//                 ‖          ‖                  ____ bottom flat of k+1 glued
//      strip k    ‾‾‾‾\____/‾‾‾‾\____/                to the top flat of k: ‖
//                      cell                     double wall = 2 plies + film
//      |<- g ->|<gf>|                           free wall gf, angle theta,
//      pull: theta = 0 closed stack, 60 deg regular hexagon, 90 deg rectangles
//
// Model. Strip k is a 2D centre curve in (x, z) extruded over y in [0, H]:
// bottom flats centred at x = (j + phi_k) P(k), z = Z(k); top flats at
// x = (j + phi_k + 1/2) P(k + 1), z = Z(k + 1) - t - tg (phi_k = (k mod 2) / 2);
// straight free walls between them; every node bend is a circular arc of radius
// `bend` g (rounded, paper does not crease). Z(m) is the closed-form integral of
// the opening profile prof(m) = 1 - (e0 exp(-m / l) + e1 exp(-(N - m) / l)) / den
// (elastic restraint `ends` decaying over `decay` strips), A(m) = A0 prof(m),
// A0 = gf sin(pull pi / 2); P(m) = 2 g + 2 sqrt(gf^2 - A(m)^2). Interfaces own
// their node positions, so the plies of every glued flat coincide exactly. The
// arc length of a free wall is gf for a uniform pull; with the elastic gradient
// the two interfaces of a strip have different pitch and its free walls are
// strained (worst case 42 % of the nominal run at the hero's corner cells).
// The paper sheet is the centre curve offset by half the thickness t (+ crushed
// fibre "burr" thickening near both knife-cut faces); free walls bow by
// buckle * A sin(pi u) (u along the wall, random sign and slight variation in
// y); the whole block is sheared slightly along the ribbon (wall lean). Plies of
// neighbouring strips are joined by a smooth union of radius `fillet` (t + tg):
// it fills the glue film of the double walls and forms the small glue menisci
// where the plies part at the node ends. The ribbon ends are square knife cuts
// at closed-state arc coordinate s = cutPhase S +- periods S / 2, so the end
// faces show cut cells and half walls; the side faces are whole strips.
//
// Coordinates & units: world units (the hero uses 1 = 10 cm: g = 5.5 mm,
// t = 0.28 mm). x along the ribbons, y up (block between y = 0 and H), z the
// pull direction; the block is centred at x ~ 0 (cut range), z = 0.
//
// Spec (PaperCellSpec)                                       default  supported
//   glue      glued flat length g, world                       .055    > 0
//   freeRatio free wall length / g (1 = regular hexagons)      1.      [.3, 2]
//   thick     paper thickness t, world                         .0028   (0, .2 g]
//   glueFilm  glue film thickness / t                          .3      [0, 1]
//   bend      node bend radius / g                             .14     [0, .45]
//   fillet    glue-fillet smooth-union radius / (t + tg)       1.6     [0, 2]
//   pull      expansion: theta = pull * 90 deg                 .6667   [0, 1]
//   ends      elastic restraint at the z-min / z-max strip     (.5,.5) [0, 1]^2
//   decay     restraint decay length, strips                   4.      [1, 10] (>= 2.5 keeps
//             every free wall leaning forward for periods <= 8 with ends 1)
//   strips    number of strips N                               12.     >= 1
//   periods   block length in periods S (closed state)         7.      > 0
//   cutPhase  knife-cut position of the ribbon ends / S         .25     any
//   height    block height H, world                            .23     > 0
//   cutVar    knife-cut height wander, world                   .0015   [0, .005]
//   burr      crushed-fibre thickening at the cut faces / t    .2      [0, .6]
//   buckle    free-wall bow / local strip amplitude            .1      [0, .3]
//   lean      wall lean (shear along the ribbon), rad          .02     [0, .2]
//   seed      random seed                                      0.
//
// Result (PaperCell): d (distance), h (local cut height), fibre (machine-
// direction streak value 0..1), joint (= glue, draft field), strip (index),
// cell (cell id 0..1, stable per cell from both strips that bound it), row
// (cell row), s (arc coordinate along the strip in the closed state, world:
// the machine direction), v (y / H), glue (1 on double-wall flats, fades over
// the bend), glueLine (1 in the glue film between the plies: visible on the cut
// faces and as the meniscus at the node ends), plies (1 or 2), edge (1 within
// .6 t of a knife cut: top, bottom, ribbon ends), tangent (machine direction,
// horizontal), normal (face normal on the query side), side (+-1), open (local
// sin theta of the strip), sd (signed distance to the bowed centre curve).
//
// Entry points
//   PaperCell paperCell(vec3 p, PaperCellSpec s)
//   PaperCell paperCell(vec3 p, float pitch, float web, float pull[, PaperCellSpec s])
//     draft signature: pitch = regular-hexagon cell pitch along the ribbon (= 3 g),
//     web = paper thickness, pull on the draft scale (1 = regular hexagon,
//     1.5 = rectangular; mapped to pull / 1.5)
//   vec4 paperCellFrame(PaperCellSpec s, out float xc): outer paper faces of the first / last
//     strip (zMin, zMax) and the block half length there (xHalf0, xHalfN); xc block centre x
//   vec3 paperCellTransmit(PaperCell c, vec3 albedoLin, float density): diffuse transmittance
//     of the wall for light from its far side (single ply amber, double ply + glue darker,
//     0 on cut faces); the scene's studyOptics adds sun * T * max(-n.L, 0) * shadow.
//
// Numerical bounds. The field is an exact 2D distance to each strip's sheet
// (segments, arcs, square ends) extruded exactly over [0, H(x,z)]. Only strips
// k - 1 .. k + 1 around the strip coordinate m(z) are evaluated (k = floor m);
// m inverts the monotone Z(m) by safeguarded Newton (5 steps, < 1e-5 strips over
// the whole spec range, checked offline). Farther strips are bounded by the
// exact distance to the sub-boxes z >= Z(m + 1) - marg and z <= Z(m - 1) - t - tg +
// marg of the block box (continuous in m, so no jumps where k changes inside the
// block); marg = t/2 (1 + 2 burr) + fillet/4 < 2 (t + tg) for the clamped ranges,
// so a query point is never inside its own far box. The bow stays inside the
// strip's z band because buckle <= 1/pi. Per strip, only a window of two periods
// around x is evaluated; material beyond the window is bounded by the distance
// to its x range [window edge, ribbon end] (allowing `back`, the largest
// backward lean of a strained free wall). Lipschitz factor (divided out):
// Lf = sqrt(1 + (pi buckle)^2 + (burr / 4)^2 + (97 cutVar)^2) (1 + 2.2 lean)
// = 1.11 for the defaults; recommended STEP_SCALE .9, HIT_EPS <= .00012 and
// NORMAL_EPS ~ t / 9 so that the 4-tap normal stays inside one ply.
// Cost: ~3 x (9 segments + 8 arcs) per evaluation; a bounding-box early-out
// (exact box distance beyond g / 2) makes the far field one sdBox.
//
// Changes from the draft. The draft was a single nearest-hexagon distance on a
// fixed hexagon lattice (thick, equal walls, perfect hexagons whatever `pull`,
// a sine "fibre"), an egg-crate look. Now: the manufacturing model above (strips,
// glue lines, double vs single walls, glue film and fillets, rounded bends,
// inextensible opening from slits to hexagons to rectangles with necking and an
// elastic end gradient, square knife-cut ends, bowed free walls, cut burr,
// lean); `paperCell(p, pitch, web, pull)` keeps its signature and draft result
// fields (d, h, fibre, joint) with the meanings documented above; `web` is now
// the paper thickness. New: PaperCellSpec / paperCellSpec(), the spec overload,
// result fields strip..sd, paperCellFrame, paperCellTransmit.
//
// Known limitations. With the elastic gradient the free walls are strained
// (paper would instead bow the strips out of plane); below decay ~ 2.5 with
// strong ends the corner walls can lean backwards and fold (the field stays
// conservative). The knife-cut top is one surface for all plies (no ply-to-ply
// height steps). Wall bow is a 1D profile per wall, not a real buckling mode;
// no creases, dents or failed glue joints. Fibres are a texture, not geometry.
// The glue fillet is a smooth union, so its size follows the ply separation,
// not the glue amount.
// =============================================================================

struct PaperCellSpec {
    float glue;       // glued flat length g (world)
    float freeRatio;  // free wall length / g
    float thick;      // paper thickness (world)
    float glueFilm;   // glue film thickness / thick
    float bend;       // node bend radius / g
    float fillet;     // glue fillet (smooth-union radius) / (thick + film)
    float pull;       // expansion 0 closed .. 2/3 regular hexagon .. 1 rectangles
    vec2  ends;       // elastic restraint at the z-min / z-max end strip, 0..1
    float decay;      // restraint decay length, strips
    float strips;     // number of strips
    float periods;    // block length along the ribbon, in periods S (closed state)
    float cutPhase;   // knife-cut position of the ribbon ends / S
    float height;     // block height (y, world)
    float cutVar;     // knife-cut height wander amplitude (world)
    float burr;       // cut-face thickening (crushed fibres) / thick
    float buckle;     // free-wall bow / local strip amplitude
    float lean;       // wall lean (shear along the ribbon), radians
    float seed;
};

PaperCellSpec paperCellSpec() {
    return PaperCellSpec(.055, 1., .0028, .3, .14, 1.6,
                         .6667, vec2(.5), 4.,
                         12., 7., .25, .23,
                         .0015, .2, .1, .02, 0.);
}

struct PaperCell {
    float d;          // signed distance (conservative)
    float h;          // local knife-cut top height
    float fibre;      // kraft fibre streak value 0..1 (machine direction = along the strip)
    float joint;      // glued (double-wall) mask, same as glue
    float strip;      // strip index 0..N-1
    float cell;       // cell id 0..1 (hash of row and column)
    float s;          // arc coordinate along the strip, world, measured in the closed (flat) state
    float v;          // height coordinate y / height
    float glue;       // 1 on glued double-wall flats (fades over the bend)
    float glueLine;   // 1 on the glue film between the two plies (top cut / end cut)
    float plies;      // 1 single free wall, 2 double glued wall
    float edge;       // 1 at knife-cut edges (top, bottom, ribbon ends)
    vec3  tangent;    // wall tangent along the strip (machine direction), horizontal
    vec3  normal;     // wall face normal on the side of the query point
    float side;       // +1 query point on the +z side of the strip centre surface, -1 on the -z side
    float open;       // local opening sin(theta) of this strip, 0 closed .. 1 rectangular
    float row;        // cell row (between strip row and row + 1)
    float sd;         // signed distance to the (buckled) strip centre surface, world
};

struct PaperCellLay { float g, gf, t, tg, S, A0, N, e0, e1, lam, den, off, r, sL, sR; };

float paperCellProf(PaperCellLay L, float m) {
    return 1. - (L.e0 * exp(-m / L.lam) + L.e1 * exp(-(L.N - m) / L.lam)) / L.den;
}
float paperCellInt(PaperCellLay L, float m) {
    return m - L.lam * (L.e0 * (1. - exp(-m / L.lam)) + L.e1 * (exp(-(L.N - m) / L.lam) - exp(-L.N / L.lam))) / L.den;
}
// Centre-surface z of the bottom flats of strip m (interface m); continued linearly with the closed
// pitch t + tg outside [0, N] so that Z(m) - Z(m - 1) >= t + tg everywhere.
float paperCellZ(PaperCellLay L, float m) {
    float mc = clamp(m, 0., L.N);
    return m * (L.t + L.tg) + L.A0 * paperCellInt(L, mc) - L.off;
}
// Node pitch along x on interface m (glue nodes between strips m-1 and m).
float paperCellPitch(PaperCellLay L, float m) {
    float a = L.A0 * max(paperCellProf(L, m), 0.);
    return 2. * L.g + 2. * sqrt(max(L.gf * L.gf - a * a, 0.));
}

PaperCellLay paperCellLayout(PaperCellSpec sp) {
    PaperCellLay L;
    L.g = max(sp.glue, 1e-4);
    L.gf = L.g * max(sp.freeRatio, .05);
    L.t = max(sp.thick, 1e-5);
    L.tg = L.t * max(sp.glueFilm, 0.);
    L.S = 2. * L.g + 2. * L.gf;
    L.A0 = L.gf * sin(clamp(sp.pull, 0., 1.) * 1.5707963);
    L.N = max(floor(sp.strips + .5), 1.);
    L.e0 = clamp(sp.ends.x, 0., 1.);
    L.e1 = clamp(sp.ends.y, 0., 1.);
    L.lam = max(sp.decay, 1.);
    L.den = 1. + exp(-L.N / L.lam);
    L.off = 0.;
    L.off = .5 * (paperCellZ(L, L.N) - L.t - L.tg);
    L.r = clamp(sp.bend, 0., .45) * L.g;
    float c = sp.cutPhase * L.S, hl = .5 * max(sp.periods, .25) * L.S;
    L.sL = c - hl;
    L.sR = c + hl;
    return L;
}

struct PaperCellHit { float d; float s; float sd; vec2 tan; };

float paperCellCross(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }

// x of the centre curve of strip k at global arc coordinate s (corner rounding ignored; it only
// moves the curve inward). Pb, Pt: node pitches of the strip's bottom / top interfaces.
float paperCellXofS(PaperCellLay L, float s, float phi, float Pb, float Pt) {
    float sl = s - phi * L.S + .5 * L.g;                   // 0 at the start of a bottom flat
    float j = floor(sl / L.S), u = sl - j * L.S;
    float xb0 = (j + phi) * Pb, xt0 = (j + phi + .5) * Pt, xb1 = (j + 1. + phi) * Pb;
    float a = xb0 - .5 * L.g, b = xb0 + .5 * L.g, c = xt0 - .5 * L.g, d = xt0 + .5 * L.g, e = xb1 - .5 * L.g;
    float g1 = L.g, g2 = L.g + L.gf, g3 = 2. * L.g + L.gf;
    if (u < g1) return a + u;
    if (u < g2) return mix(b, c, (u - g1) / L.gf);
    if (u < g3) return c + (u - g2);
    return mix(d, e, (u - g3) / L.gf);
}

// Distance from q (x,z) to the paper sheet of strip k (min over the pieces in a window of two
// periods around q, bowed free walls, square knife-cut ends); th = local half thickness of the
// paper. Also returns the attributes of the nearest piece.
PaperCellHit paperCellStrip(vec2 q, float y, float k, PaperCellLay L, PaperCellSpec sp, float H, float th) {
    PaperCellHit R;
    R.d = 1e5; R.s = 0.; R.sd = 1.; R.tan = vec2(1, 0);
    float phi = .5 * mod(k, 2.);
    float Pb = paperCellPitch(L, k), Pt = paperCellPitch(L, k + 1.);
    float zB = paperCellZ(L, k), zT = paperCellZ(L, k + 1.) - L.t - L.tg;
    float Ak = max(zT - zB, 0.);
    float hg = .5 * L.g, sOff = phi * L.S;
    // window of two periods around q, clamped so that it always contains the knife-cut ends
    float jA = floor((L.sL - sOff) / L.S + .5), jB = ceil((L.sR - sOff) / L.S - 1.5);
    float j0 = clamp(floor(q.x / Pb - phi), min(jA, jB), max(jA, jB));   // jB < jA: every window holds both ends
    vec2 V[10];
    float Sv[10];
    for (int f = 0; f < 5; f++) {
        float ff = float(f);
        bool bot = (f & 1) == 1;
        float cx = (j0 + phi - .5 + .5 * ff) * (bot ? Pb : Pt);
        float cz = bot ? zB : zT;
        float sc = (j0 - .5 + .5 * ff) * L.S + sOff;
        V[2 * f] = vec2(cx - hg, cz);
        V[2 * f + 1] = vec2(cx + hg, cz);
        Sv[2 * f] = sc - hg;
        Sv[2 * f + 1] = sc + hg;
    }
    V[0].x += hg; Sv[0] += hg;          // window starts / ends mid-flat: no corner there
    V[9].x -= hg; Sv[9] -= hg;
    vec2 D[9];
    float Ln[9], tl[10], rr[10];
    for (int i = 0; i < 9; i++) {
        vec2 e = V[i + 1] - V[i];
        Ln[i] = max(length(e), 1e-7);
        D[i] = e / Ln[i];
    }
    tl[0] = 0.; tl[9] = 0.; rr[0] = 0.; rr[9] = 0.;
    for (int i = 1; i < 9; i += 2) {
        // diagonal i: tan(half turn) = rise / (len + run)
        float th = abs(V[i + 1].y - V[i].y) / max(Ln[i] + (V[i + 1].x - V[i].x), 1e-7);
        float t = min(L.r * th, .45 * min(L.g, Ln[i]));
        float rad = th > 1e-4 ? t / th : 0.;
        tl[i] = t; tl[i + 1] = t; rr[i] = rad; rr[i + 1] = rad;
    }
    float amp = clamp(sp.buckle, 0., .3) * Ak;      // <= Ak / pi: the bowed wall stays inside [zB, zT]
    // segments
    for (int i = 0; i < 9; i++) {
        float mat = (i & 1) == 1 ? (Sv[i + 1] - Sv[i]) / Ln[i] : 1.;   // material length per world length
        vec2 A = V[i] + D[i] * tl[i], B = V[i + 1] - D[i] * tl[i + 1];
        float sa = Sv[i] + tl[i] * mat, sb = Sv[i + 1] - tl[i + 1] * mat;
        if (sb <= L.sL || sa >= L.sR) continue;
        float ds = max(sb - sa, 1e-7);
        float ua = clamp((L.sL - sa) / ds, 0., 1.), ub = clamp((L.sR - sa) / ds, 0., 1.);
        vec2 BA = B - A;
        float hr = dot(q - A, BA) / max(dot(BA, BA), 1e-14);
        float h = clamp(hr, ua, ub);
        vec2 cp = A + BA * h;
        float sd = (paperCellCross(D[i], q - A) >= 0. ? 1. : -1.) * length(q - cp);
        float w = 0.;
        if ((i & 1) == 1 && amp > 0.) {
            float sm = .5 * (sa + sb);
            vec2 rn = hash22(vec2(k * 1.37 + sp.seed, floor(sm * 4. / L.S + .5)));
            float sh = sa + (sb - sa) * h;      // bow fades out toward the knife-cut ends (no step there)
            w = amp * (2. * rn.x - 1.) * sin(3.14159265 * h) * (.75 + .25 * sin(6.2831853 * (y / H * .7 + rn.y)))
              * clamp(min(sh - L.sL, L.sR - sh) / (.3 * L.g), 0., 1.);
        }
        float pd = abs(sd - w) - th;
        // knife-cut end of the ribbon: square, not rounded (the capsule piece intersected with the
        // half-space before the cut plane; exact inside, a lower bound at the outer corners)
        if (ub < .99999) pd = max(pd, (hr - ub) * length(BA));
        if (ua > 1e-5) pd = max(pd, (ua - hr) * length(BA));
        if (pd < R.d) { R.d = pd; R.s = sa + (sb - sa) * h; R.sd = sd - w; R.tan = D[i]; }
    }
    // rounded bends
    for (int i = 1; i < 9; i++) {
        if (rr[i] <= 1e-7 || Sv[i] <= L.sL || Sv[i] >= L.sR) continue;
        vec2 dI = D[i - 1], dO = D[i];
        float turn = paperCellCross(dI, dO) >= 0. ? 1. : -1.;
        vec2 T1 = V[i] - dI * tl[i], T2 = V[i] + dO * tl[i];
        vec2 C = T1 + vec2(-dI.y, dI.x) * turn * rr[i];
        vec2 qa = q - C, a = T1 - C, b = T2 - C;
        if (paperCellCross(a, qa) * turn < 0. || paperCellCross(qa, b) * turn < 0.) continue;
        float lq = length(qa);
        float sd = turn * (rr[i] - lq);
        float pd = abs(sd) - th;
        if (pd < R.d) {
            vec2 ab = b - a;
            float fr = clamp(dot(qa - a, ab) / max(dot(ab, ab), 1e-14), 0., 1.);
            float mI = (i & 1) == 1 ? 1. : (Sv[i] - Sv[i - 1]) / Ln[i - 1];
            float mO = (i & 1) == 1 ? (Sv[i + 1] - Sv[i]) / Ln[i] : 1.;
            R.d = pd; R.sd = sd;
            R.s = mix(Sv[i] - tl[i] * mI, Sv[i] + tl[i] * mO, fr);
            R.tan = normalize(mix(dI, dO, fr));
        }
    }
    // Pieces outside the window lie between its x edge and the knife-cut end of the ribbon and inside
    // the strip's z band; only sides where material continues count. x is monotone along the strip
    // up to `back`: where the two interfaces of a strip have different pitch (elastic gradient) a
    // diagonal far from x = 0 can lean backwards by at most |Pt - Pb| * jm - (Pt / 2 - g).
    // Bounding by the cut-end x too keeps the field nearly continuous where the window moves.
    float jm = max(abs(L.sL), abs(L.sR)) / L.S + 1.;
    float back = max(abs(Pt - Pb) * jm - (.5 * Pt - L.g), 0.);
    float dz = max(max(zB - amp - q.y, q.y - zT - amp), 0.);
    if (Sv[0] > L.sL) {
        float xs = paperCellXofS(L, L.sL, phi, Pb, Pt) - back;
        R.d = min(R.d, length(vec2(max(max(xs - q.x, q.x - V[0].x - back), 0.), dz)) - amp - th);
    }
    if (Sv[9] < L.sR) {
        float xe = paperCellXofS(L, L.sR, phi, Pb, Pt) + back;
        R.d = min(R.d, length(vec2(max(max(V[9].x - back - q.x, q.x - xe), 0.), dz)) - amp - th);
    }
    return R;
}

// Lower bound of |grad| of the field before the final division (see header).
float paperCellLip(PaperCellSpec sp) {
    float b = 3.14159265 * clamp(sp.buckle, 0., .3), c = .25 * clamp(sp.burr, 0., .6);
    float tg = max(sp.cutVar, 0.) * (2. * 2.5 * 1.5 + .1 * 600. * 1.5);
    return sqrt(1. + b * b + c * c + tg * tg) * (1. + 2.2 * clamp(sp.lean, 0., .2));
}

PaperCell paperCell(vec3 p, PaperCellSpec sp) {
    PaperCellLay L = paperCellLayout(sp);
    PaperCell R;
    R.d = 1e5; R.h = sp.height; R.fibre = .5; R.joint = 0.; R.strip = 0.; R.cell = 0.; R.s = 0.; R.v = 0.;
    R.glue = 0.; R.glueLine = 0.; R.plies = 1.; R.edge = 0.; R.tangent = vec3(1, 0, 0); R.normal = vec3(0, 0, 1);
    R.side = 1.; R.open = L.A0 / L.gf; R.row = 0.; R.sd = 0.;
    float H = max(sp.height, 1e-3);
    float lean = clamp(sp.lean, 0., .2), cutVar = max(sp.cutVar, 0.), burr = clamp(sp.burr, 0., .6);
    float kf = clamp(sp.fillet, 0., 2.) * (L.t + L.tg);
    float halfT = .5 * L.t;
    // z reach of a strip's material beyond its centre-curve band [zB, zT] (the bow stays inside it)
    float marg = halfT * (1. + 2. * burr) + .25 * kf + 1e-5;
    float Lf = paperCellLip(sp);
    // Block box in the sheared (lean-free) frame w. x of a material point never exceeds its closed-
    // state s in magnitude (nodes sit at s * P / S with P <= S), so the ribbon ends bound x; the
    // bow, thickness and fillet add wm. In world space the lean adds lean * H / 2 in x.
    float wm = halfT * (1. + 2. * burr) + .25 * kf + clamp(sp.buckle, 0., .3) * L.A0 + 1e-5;
    vec3 wlo = vec3(min(L.sL, -.5 * L.g) - wm, 0., paperCellZ(L, 0.) - marg);
    vec3 whi = vec3(max(L.sR, .5 * L.g) + wm, H + 1.1 * cutVar, paperCellZ(L, L.N) - L.t - L.tg + marg);
    float dB = sdBox(p - .5 * (wlo + whi), .5 * (whi - wlo) + vec3(.5 * lean * H, 0., 0.));
    if (dB > .5 * L.g) { R.d = dB; return R; }
    // wall lean: shear along the ribbon, smooth in z (glued plies share it)
    vec3 w = p;
    w.x -= lean * (2. * vnoise(vec2(p.z * 1.7 + sp.seed, 3.1)) - 1.) * (p.y - .5 * H);
    // strip coordinate m(z): inverse of the monotone Z(m). Outside [Z(0), Z(N)] Z is linear; inside,
    // safeguarded Newton from the linear guess (bracket [0, N]); converges to < 1e-5 strips in 4
    // steps over the whole spec range (checked offline for ends 0..1, decay .25..8, N 1..200).
    float zA = paperCellZ(L, 0.), zN = paperCellZ(L, L.N), m;
    if (w.z <= zA) m = (w.z - zA) / (L.t + L.tg);
    else if (w.z >= zN) m = L.N + (w.z - zN) / (L.t + L.tg);
    else {
        float lo = 0., hi = L.N;
        m = (w.z - zA) / (zN - zA) * L.N;
        for (int i = 0; i < 5; i++) {
            float f = paperCellZ(L, m) - w.z;
            if (f > 0.) hi = m; else lo = m;
            float mn = m - f / (L.t + L.tg + L.A0 * max(paperCellProf(L, m), 0.));
            m = (mn >= lo && mn <= hi) ? mn : .5 * (lo + hi);
        }
    }
    float k = clamp(floor(m), 0., L.N - 1.);
    // knife cut: one top surface for all plies (slow height wander + fine fibrous burr), and the
    // crushed-fibre thickening near both cut faces
    float topB = H + cutVar * (2. * vnoise(w.xz * 2.5 + sp.seed) - 1.)
               + .1 * cutVar * (vnoise(w.xz * 600. + sp.seed) - .5);
    float bt = halfT * (1. + burr * (exp(-max(topB - w.y, 0.) / (2. * L.t)) + exp(-max(w.y, 0.) / (2. * L.t))));
    // 2D section: glued plies and their glue fillets as a smooth union of the strip sheets (the
    // union is taken in the section, then extruded, so equal plies never cancel each other's gradient)
    float dU = 1e5, best = 1e5, kb = k;
    PaperCellHit B;
    B.d = 1e5; B.s = 0.; B.sd = 1.; B.tan = vec2(1, 0);
    for (int i = -1; i <= 1; i++) {
        float kk = k + float(i);
        if (kk < 0. || kk > L.N - 1.) continue;
        PaperCellHit hh = paperCellStrip(w.xz, w.y, kk, L, sp, H, bt);
        float d2 = hh.d;
        dU = kf > 0. ? smin(dU, d2, kf) : min(dU, d2);
        if (d2 < best) { best = d2; B = hh; kb = kk; }
    }
    float bcut = max(w.y - topB, -w.y);
    dU = min(max(dU, bcut), 0.) + length(max(vec2(dU, bcut), 0.));
    // Strips beyond k +- 1 lie inside the block box and, in z, beyond Z(m + 1) or below Z(m - 1)
    // (k = floor(m), so k + 2 >= m + 1 and k - 1 <= m - 1). Bounding them with these continuous
    // limits instead of the integer ones keeps the bound free of jumps where k changes inside the
    // block. Exact distance to the two sub-boxes in the frame w (same units as dU); a sub-box is
    // used only when it holds strips.
    if (k >= 2.) {
        vec3 hi = vec3(whi.xy, clamp(paperCellZ(L, m - 1.) - L.t - L.tg + marg, wlo.z, whi.z));
        dU = min(dU, sdBox(w - .5 * (wlo + hi), .5 * (hi - wlo)));
    }
    if (k <= L.N - 3.) {
        vec3 lo = vec3(wlo.xy, clamp(paperCellZ(L, m + 1.) - marg, wlo.z, whi.z));
        dU = min(dU, sdBox(w - .5 * (lo + whi), .5 * (whi - lo)));
    }
    R.d = dU / Lf;

    // ---- attributes of the nearest strip
    float phi = .5 * mod(kb, 2.);
    float sl = B.s - phi * L.S;                                     // strip-local arc coordinate
    float hg = .5 * L.g, fw = max(L.r * .9, .15 * L.g);
    float dBot = abs(sl - L.S * floor(sl / L.S + .5));              // to the nearest bottom-flat centre
    float dTop = abs(sl - L.S * (floor(sl / L.S) + .5));            // to the nearest top-flat centre
    float gB = (kb > 0. ? 1. : 0.) * fallstep(hg, hg + fw, dBot);
    float gT = (kb < L.N - 1. ? 1. : 0.) * fallstep(hg, hg + fw, dTop);
    R.glue = max(gB, gT);
    R.joint = R.glue;
    R.plies = 1. + R.glue;
    R.side = B.sd >= 0. ? 1. : -1.;
    // glue film: on the glued side of a double wall, between the paper face and the midline
    float onGlueSide = gT * step(0., B.sd) + gB * step(B.sd, 0.);
    float dPaper = abs(B.sd) - bt;
    R.glueLine = onGlueSide * smoothstep(-.2 * L.t, 0., dPaper);
    R.strip = kb;
    R.s = B.s;
    R.h = topB;
    R.v = clamp(w.y / H, 0., 1.);
    R.sd = B.sd;
    R.tangent = vec3(B.tan.x, 0., B.tan.y);
    R.normal = R.side * vec3(-B.tan.y, 0., B.tan.x);
    R.open = (paperCellZ(L, kb + 1.) - paperCellZ(L, kb) - L.t - L.tg) / L.gf;
    float ew = .6 * L.t;
    R.edge = max(max(fallstep(0., ew, topB - w.y), fallstep(0., ew, w.y)),
                 fallstep(0., ew, min(B.s - L.sL, L.sR - B.s)));
    R.row = R.side > 0. ? kb : kb - 1.;
    float sc = R.side > 0. ? L.S * floor(sl / L.S + .5) : L.S * (floor(sl / L.S) + .5);
    R.cell = hash12(vec2(R.row * 1.17 + sp.seed, floor(2. * (sc + phi * L.S) / L.S + .5)));
    R.fibre = .6 * vnoise(vec2(B.s * 30., w.y * 420. + kb * 17.)) + .4 * vnoise(vec2(B.s * 6., w.y * 45. + kb * 3.));
    return R;
}

// Draft entry point. pitch = cell pitch along the ribbon of a regular-hexagon cell (= 3 g),
// web = paper thickness, pull: draft scale (1 = regular hexagon, 1.5 = rectangular).
PaperCell paperCell(vec3 p, float pitch, float web, float pull) {
    PaperCellSpec s = paperCellSpec();
    s.glue = max(pitch, 1e-3) / 3.;
    s.thick = max(web, 1e-5);
    s.pull = clamp(pull / 1.5, 0., 1.);
    return paperCell(p, s);
}
PaperCell paperCell(vec3 p, float pitch, float web, float pull, PaperCellSpec s) {
    s.glue = max(pitch, 1e-3) / 3.;
    s.thick = max(web, 1e-5);
    s.pull = clamp(pull / 1.5, 0., 1.);
    return paperCell(p, s);
}

// z of the outer paper faces of the first / last strip and the half length of the block along x at
// those faces: (zMin, zMax, xHalf0, xHalfN), plus the block centre x in the 5th value via out.
vec4 paperCellFrame(PaperCellSpec sp, out float xc) {
    PaperCellLay L = paperCellLayout(sp);
    xc = .5 * (L.sL + L.sR) * paperCellPitch(L, 0.) / L.S;
    float hl = .5 * (L.sR - L.sL);
    return vec4(paperCellZ(L, 0.) - .5 * L.t, paperCellZ(L, L.N) - L.t - L.tg + .5 * L.t,
                hl * paperCellPitch(L, 0.) / L.S, hl * paperCellPitch(L, L.N) / L.S);
}

// Diffuse transmittance of the wall for light arriving from its far side (linear rgb).
// albedoLin: linear paper albedo; density: optical depth scale of one ply (≈ 1 for 0.2 mm kraft).
vec3 paperCellTransmit(PaperCell c, vec3 albedoLin, float density) {
    float n = c.plies + 1.5 * c.glue;          // glue film absorbs like ~1.5 plies
    vec3 sigma = max(density, 0.) * (.2 + 2.4 * (1. - clamp(albedoLin, 0., 1.)));
    return exp(-sigma * n) * (1. - c.edge);
}


// Workbench host. The uniform-pull specialization folds each repeat to
// a flat and half a span. The same strip layout feeds geometry and optics.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
PaperCellSpec stock;
PaperCellLay lay;
float pitchX,rise,stepZ,halfZ,halfX,px;
vec3 light;
const float H=.214;
const vec2 packPos=vec2(-.752,.261);
vec2 packUV(vec3 p){return rot2(-1.21)*(p.xz-packPos);}
float packD(vec3 p){
    vec2 q=packUV(p);
    float ply=floor((q.y+.061)/.00358824);
    float groove=smoothstep(.28,.5,abs(fract((q.y+.061)/.00358824)-.5));
    float trim=.00058*groove+.0011*hash11(ply+1.);
    return sdBox(vec3(q,p.y-H*.5+trim*.5),vec3(.186-trim,.061,H*.5-trim*.5));
}
// Mirror at the center of a free span. In the reflected half both
// supporting lines meet at the low crease, with a tangent radius there.
vec4 fold(vec2 q,float k,float y){
    float col=floor(q.x/(.5*pitchX)+.5);
    float dir=1.-2.*mod(k+col,2.);
    float x=abs(q.x-col*.5*pitchX);
    float z=(q.y+halfZ-(k+.5)*stepZ)*dir+.5*rise;
    float slope=rise/lay.gf, run=(.5*pitchX-lay.g)/lay.gf;
    float dx=x-.5*lay.g;
    // Both halves of a span use the same bow in world coordinates.
    float span=col+step(0.,q.x-col*.5*pitchX);
    vec2 seed=hash22(vec2(span+7.,k+1.));
    float u=sat(dx/(.5*lay.gf*run));
    float arch=u*u*(3.-2.*u);
    z-=dir*arch*rise*.106*(seed.x-.5+.23*sin(16.*y+seed.y*TAU));
    float d=smax(-z,dx*slope-z*run,lay.r*(1.-run)*2.);
    float glue=fallstep(-.003,.004,dx);
    float film=glue*step(.5,k+.5-.5*dir)*step(k+.5-.5*dir,lay.N-.5);
    float dist=abs(d)-.5*lay.t-film*.5*lay.tg*smoothstep(0.,.001,d);
    float arc=col*.5*lay.S+sign(q.x-col*.5*pitchX)*(x+max(dx,0.)*(1./run-1.));
    float burr=smoothstep(H-.005,H,y);
    dist-=burr*(.00012+.00026*hash12(vec2(floor(arc*880.),k)));
    float trim=.00128*(hash11(k+3.)-.5)+.00037*sin(arc*39.+k);
    return vec4(max(dist,y-H-trim),k,arc,film);
}
vec4 core(vec3 p){
    vec2 q=p.xz;
    q.x-=.0015*sin(q.y*16.+.3)*(p.y/H-.5);
    float k=clamp(floor((q.y+halfZ)/stepZ),0.,lay.N-1.);
    vec4 a=fold(q,k,p.y);
    float z=q.y+halfZ-(k+.5)*stepZ;
    float adj=k+sign(z);
    if(adj>=0. && adj<lay.N){
        vec4 b=fold(q,adj,p.y);
        float d=smin(a.x,b.x,.0021);
        if(b.x<a.x)a=b;
        a.x=d;
    }
    a.x=max(a.x,abs(q.x)-halfX);
    a.x=max(a.x,-p.y);
    return a;
}
float scene(vec3 p){
    float b=sdBox(p-vec3(0,H*.5,0),vec3(halfX+.001,H*.5+.0012,halfZ+.002));
    return min(packD(p),b>.083?b:core(p).x);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00021;
    return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+
                     k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e)+vec3(0,1.e-9,0));
}
float shade(vec3 p,vec3 l){
    float t=.0005,v=1.;
    for(int i=0;i<58;i++){
        vec3 q=p+t*l;
        if(q.y>H+.001)break;
        float d=scene(q);
        v=min(v,6.4*d/t);
        if(v<.015)return 0.;
        t+=.89*d;
    }
    return sat(v);
}
// Narkowicz ACES fitted curve.
vec3 expose(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec3 render(vec2 uv){
    vec3 eye=normalize(vec3(.53,1.43,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=uCamMode==1?vec3(.074,.174,.073):vec3(-.128,.108,.036);
    vec3 p=target+right*uv.x+up*uv.y;
    p+=eye*((H+.0014-p.y)/eye.y);
    bool hit=false;
    for(int i=0;i<116;i++){
        float d=scene(p);
        if(d<.000069){hit=true;break;}
        p-=eye*(.88*d);
        if(p.y<0.)break;
    }
    if(!hit){
        p-=eye*p.y/eye.y;
        vec2 q=p.xz;
        float shadow=shade(p,light);
        float contact=smoothstep(0.,.078,scene(p+vec3(0,.001,0)));
        vec2 g=abs(fract(q*10.+.5)-.5)*.1;
        float grid=fallstep(.0,.0016+px,min(g.x,g.y));
        float cuts=0.;
        for(int j=0;j<9;j++){
            vec2 r=rot2(hash11(float(j)+8.)*PI)*q;
            float h=hash11(13.+float(j));
            float nick=abs(fract(3.*r.y+h)-.5);
            cuts+=fallstep(.0,.004,nick)*smoothstep(.34,.77,vnoise(r*vec2(4.,11.)));
        }
        float wear=.72+.38*vnoise(q*4.)+.15*vnoise(q*210.)+.22*grid+.34*cuts;
        return vec3(.024,.055,.059)*wear*(1.12-.34*sat(length(q+vec2(.48,.28))))*(.22+.78*shadow)*(.47+.53*contact);
    }
    vec3 n=normalAt(p);
    bool pack=packD(p)<.0001;
    vec4 a=core(p);
    vec2 pq=packUV(p);
    vec2 st=pack?vec2(pq.x,p.y):vec2(a.z,p.y);
    st+=vec2(0,pack?8.:a.y);
    float fleck=vnoise(st*380.);
    float grain=vnoise(st*vec2(66,710));
    float fiber=vnoise(rot2(.41)*st*vec2(130,860));
    float pulp=.71+.29*fleck+.21*grain+.24*(fiber-.5)+.17*(vnoise(st*43.)-.5);
    vec3 albedo=vec3(.46,.247,.113)*pulp;
    float top=sat(n.y);
    float layer=abs(fract((pq.y+.061)/.00359)-.5);
    if(pack){
        float face=abs(dot(n.xz,rot2(1.21)*vec2(1,0)));
        vec2 end=vec2(pq.y,p.y);
        float ends=.83+.32*vnoise(end*410.);
        albedo=mix(albedo,vec3(.46,.248,.105)*ends,face);
        albedo*=1.-.66*smoothstep(.17,.5,layer);
    }else{
        float seam=abs(fract((p.z+halfZ)/stepZ+.5)-.5)*stepZ;
        float glueInk=a.w*fallstep(.00021,.00085,seam)*top;
        float fuzz=vnoise(vec2(a.z*740.,p.z*730.));
        albedo*=mix(1.,.52+.74*fuzz,top)*(1.-.79*glueInk);
        albedo*=.87+.23*hash11(a.y+17.);
        float sliver=smoothstep(.74,.94,vnoise(rot2(-.25)*st*vec2(52.,1050.)));
        albedo*=1.-.38*sliver;
    }
    float shadow=shade(p+n*.00037,light);
    float depth=max(0.,H-p.y);
    float outside=pack?1.:max(smoothstep(halfZ-stepZ*1.1,halfZ,abs(p.z)),smoothstep(halfX-.055,halfX,abs(p.x)));
    float sky=mix(exp(-depth*21.),1.,outside);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float t=float(i*i)*.003;
        ao-=.177*(1.-sat(scene(p+n*t)/t));
    }
    float lit=dot(n,light);
    PaperCell c;
    c.glue=pack?1.:a.w;c.plies=1.+c.glue;c.edge=top;
    vec3 trans=paperCellTransmit(c,albedo,.84);
    float back=lit<0. && !pack?shade(p-n*(.0045+.004*c.glue),light):0.;
    vec3 col=albedo*(vec3(.064,.039,.026)+vec3(.39,.43,.49)*sky)*ao;
    col+=albedo*vec3(1.63,1.45,1.26)*max(lit,0.)*shadow;
    col+=trans*max(-lit,0.)*back*vec3(.95,.55,.27);
    return col*(.32+.68*smoothstep(0.,.023,p.y))*(1.+.16*top);
}
void main(){
    stock=paperCellSpec();
    stock.ends=vec2(0);stock.periods=6.;stock.cutPhase=0.;stock.height=H;
    stock.pull=.477-.203*cos(TAU*fract(uTime/3.));
    lay=paperCellLayout(stock);
    pitchX=paperCellPitch(lay,0.);
    rise=lay.A0;stepZ=rise+lay.t+lay.tg;halfZ=.5*lay.N*stepZ;halfX=.5*stock.periods*pitchX;
    light=normalize(vec3(-.69,1.,.19));
    if(uLightMode==2)light=normalize(vec3(-1.,.31,.28));
    if(uLightMode==3)light=normalize(vec3(.22,.57,-1.));
    if(uLightMode==1)light=normalize(vec3(-.35,1.,.34));
    px=max(1.86/uResolution.x,1.36/uResolution.y)*(uCamMode==1?.357:1.);
    vec3 key=light;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(float(i)*PI*.5)*vec2(.125,.375);
        light=normalize(key+vec3(offset.x,0.,offset.y)*.139);
        col+=.25*render((gl_FragCoord.xy+offset-.5*uResolution)*px);
    }
    col=expose(col);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
