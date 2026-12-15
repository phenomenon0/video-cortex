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

#define CLAY_STRIPS_LENGTH_FIELD stripLength
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-11-claystrips
// ============================================================================
// 11 claystrips — clay laid on in strips (a modeller building a form with a
// serrated loop tool and thumbs; ZBrush Clay Buildup)
// ============================================================================
// Process. Each stroke smears a thin ribbon of clay over the form. The tool
// touches down feathered (thin and narrow), runs at full width, and lifts off
// with a small pile of surplus clay at the end. The loop presses the strip's
// borders down into a soft rolled bead and a shallow step; its teeth rake fine
// grooves down the length that fade out toward the borders. A strip is a thin
// deposit: its underside follows whatever is already there, so it drapes over
// earlier strips instead of standing on them.
//
//   plan view (flow ->)                       section across (v)
//      .-------------------------._         bead   fine rake    bead
//    <~~  = = = = = = = = = = = = = )      _.-~^~--~-~-~-~-~--~^~-._
//      `-------------------------'      __/                         \__
//   feathered start         small pile    soft step (radius ~ edge band)
//
// Composition (v3). For the strips D_i >= 0 touching p (thickness profiles),
//   h = cap * (1 - prod(1 - D_i / cap))       saturating, order-free build-up:
//                                            a single strip adds D, overlaps add
//                                            less and the total never exceeds cap
//     + sum vis_i * detail_i                 bead + rake of each strip, pressed flat
//                                            where later strips cover it
// with vis_i = prod_{j laid after i} (1 - cover_j) (deposition order = per-strip
// random key). The edge band of a strip widens from `edge` to a broad ramp as it
// gets covered, so buried borders telegraph only as soft swells and the visible
// seams are the top strips' shallow pressed steps. Every term is a continuous
// function of p (all profiles reach 0 at the strip's footprint border, anchors
// fade in with distance to the surface), so the field has no jumps.
//
// Domain. p in cell units (one strip anchor per unit cell per perCell, jittered),
// with the caller's flow tangent and surface normal at p. A strip is a ribbon in
// the tangent plane at p, so strips bend with the flow. Anchors more than `reach`
// off the surface are ignored (with a fade). Neighbourhood: 27 cells; the spec is
// clamped so that every strip lies within 1 cell of its anchor.
//
// v3 changes. v2 stacked thick slabs with near-vertical walls (the visibility
// product cut covered strips but kept their full height, sum of heights unbounded),
// hard half-capsule ends, identical coarse rake. v3: thin deposits composed by the
// saturating sum above (new `cap`), soft pressed edge with a rolled bead (`bead`
// now sits inside the edge band), feathered start (`taper`), small end pile
// (`pile`), rake with per-strip tooth count, wobble and depth that fades at the
// borders, edge band width `edge` (new). `smudge` widens the edge band and
// flattens bead and rake. `crumbs` places low, rounded pellets along the borders.
//
// Spec (supported extremes; amounts accept exactly 0 = off)
//   width      strip width, cells, > 0                              .2 .. .6
//   length     strip length, cells (clamped to the bound), > 0      .5 .. 1.7
//   thickness  deposit thickness, height units (0 = no clay)        0 .. 1
//   sizeVar    variation of width, length, thickness                0 .. .5
//   angleVar   scatter of the stroke direction about the flow, rad  0 .. .6
//   taper      share of the length spent feathering in              0 .. .7
//   pile       end pile height, x thickness                         0 .. .8
//   bead       rolled border bead, x thickness                      0 .. .5
//   teeth      rake grooves across the strip (0 = smooth loop)      0 .. 16
//   rake       rake depth, x thickness                              0 .. .25
//   smear      probability that one border is dragged out wide      0 .. 1
//   smudge     thumb smoothing: wider edges, flatter bead and rake  0 .. 1
//   crumbs     probability of a pellet per border slot              0 .. .6
//   reach      max anchor distance off the surface, cells, > 0      .2 .. .45
//   perCell    strip anchors per cell (coverage and cost)           0 .. 8
//   seed       pattern seed
//   cap        build-up limit, x thickness (>= 1)                   1 .. 4
//   edge       pressed edge band, share of the half width, > 0      .15 .. .6
//
// Result
//   h       clay height, height units, 0 .. cap * thickness (+ bead)
//   id      0..1 random value of the topmost visible strip, 0 if bare
//   along   -1 (start) .. 1 (end) on that strip;  across -1 .. 1
//   order   deposition order 0..1 of that strip (later = higher)
//   edge    0..1 band at the visible strips' borders (pressed seam)
//   cover   0..1 total clay coverage (1 - prod(1 - cover_i))
//
// Bound. |grad h| <= clayStripsLip(spec) per cell (with thickness 1 = 1 height
// unit). For relief A * h on a base distance d at cell frequency F, return
// (d - A h) / sqrt(1 + (A F lip)^2) and STEP_SCALE ~.9.
//
// Cost: 27 cell-slab tests, then perCell anchor tests (1 hash33, 1 dot) in the cells that
// can reach the tangent plane (9..25 of 27, ~15 typical); survivors of the reach test
// add 1 hash33 and two dots; strips that touch p (typically 3-6) add the profile,
// rake and an O(m^2) visibility product.

// glslang 16.6.0 treats .length as the array method even on structs.
// Hosts using that compiler can define CLAY_STRIPS_LENGTH_FIELD as stripLength
// before this module. Existing WebGL callers keep the default field spelling.
#ifndef CLAY_STRIPS_LENGTH_FIELD
#define CLAY_STRIPS_LENGTH_FIELD length
#endif

struct ClayStripsSpec {
    float width;
    float CLAY_STRIPS_LENGTH_FIELD;
    float thickness;
    float sizeVar;
    float angleVar;
    float taper;
    float pile;
    float bead;
    float teeth;
    float rake;
    float smear;
    float smudge;
    float crumbs;
    float reach;
    int   perCell;
    float seed;
    float cap;
    float edge;
};

ClayStripsSpec clayStripsSpec() {
    ClayStripsSpec s;
    s.width = .42;
    s.CLAY_STRIPS_LENGTH_FIELD = 1.3;
    s.thickness = 1.;
    s.sizeVar = .3;
    s.angleVar = .35;
    s.taper = .4;
    s.pile = .15;
    s.bead = .18;
    s.teeth = 14.;
    s.rake = .09;
    s.smear = .25;
    s.smudge = .15;
    s.crumbs = .15;
    s.reach = .35;
    s.perCell = 6;
    s.seed = 0.;
    s.cap = 2.4;
    s.edge = .38;
    return s;
}

struct ClayStrips { float h; float id; float along; float across; float order; float edge; float cover; };

const float CLAY_PELLET_SLOTS = 6.;         // pellet slots per strip border
const float CLAY_PELLET_R = .035;           // pellet radius scale (strip units: x1.9 along, x3 across)
const float CLAY_REACH_V = 1.1;             // farthest anything of a strip reaches, in half-widths
const int   CLAY_MAX_PER_CELL = 8;          // perCell is clamped to this
const int   CLAY_MAX_COVER = 16;            // strips composited at one point

// Slope bound of h per cell for thickness 1 (see Bound).
float clayStripsLip(ClayStripsSpec s) {
    if (s.perCell <= 0 || s.thickness <= 0.) return 0.;
    float wMin = max(.5 * s.width * (1. - s.sizeVar) * .55, 1e-3);   // narrowest (touch-down) half width
    float ew = max(s.edge, .05) * (1. + s.smudge);
    float T = 1. + s.sizeVar;
    float edge = 1.6 * T / (ew * wMin * 2.);
    float bead = 2. * s.bead * T / (.35 * ew * wMin * 2.);
    float teeth = s.teeth * (1.25 + .1);
    float rake = s.rake * T * PI * teeth / (2. * wMin / .55);
    float ends = 1.6 * T * (1. + s.pile) / (.14 * max(.5 * s.CLAY_STRIPS_LENGTH_FIELD * (1. - s.sizeVar), .1));
    return max(edge + bead + rake, ends);   // sum of the peaks; measured max ~.85 of this (tests/11_claystrips__flat)
}

// Clay pellet torn off at the border: rounded ellipse stretched along the border, dc in radii.
float clay_pellet(vec2 dc, float phase) {
    float r2 = dot(dc, dc);
    if (r2 > 1.7) return 0.;
    float b = max(1. - r2 * (1. + .25 * sin(3. * atan(dc.y, dc.x) + phase)), 0.);
    return b * b;
}

ClayStrips clayStrips(vec3 p, vec3 flow, vec3 nrm, ClayStripsSpec s) {
    vec3 n = floor(p), f = fract(p);
    vec3 side = cross(nrm, flow);
    float ew0 = clamp(s.edge, .05, 1.) * (1. + s.smudge);           // pressed edge band, share of half width
    float wMax = .5 * s.width * (1. + s.sizeVar) * CLAY_REACH_V;
    float halfL = min(.5 * s.CLAY_STRIPS_LENGTH_FIELD, sqrt(max(1. - wMax * wMax - s.reach * s.reach, 0.)) / (1. + s.sizeVar));
    float soft = 1. - s.smudge;
    float cap = max(s.cap, 1.);
    ClayStrips r = ClayStrips(0., 0., 0., 0., 0., 0., 0.);
    if (halfL <= 0. || s.thickness <= 0. || s.perCell <= 0) return r;

    // strips touching p: A = (u, v, half width scale, order), B = (thickness x fade, grow,
    // feather side, id), C = (end cap x start cap, rake phase wobble, teeth, cover)
    vec4 A[CLAY_MAX_COVER]; vec4 B[CLAY_MAX_COVER]; vec4 C[CLAY_MAX_COVER];
    int m = 0;

    float slab = .5 * dot(abs(nrm), vec3(1)) + s.reach;              // cell box half extent along nrm + reach
    float halfLMax = halfL * (1. + s.sizeVar);
    float rPlane2 = halfLMax * halfLMax + wMax * wMax;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
    vec3 g = vec3(i, j, k);
    if (abs(dot(g + .5 - f, nrm)) > slab) continue;                    // no anchor of this cell is near the plane
    for (int e = 0; e < CLAY_MAX_PER_CELL; e++) {
        if (e >= s.perCell) break;
        vec3 cell = n + g + s.seed + 37.1 * float(e), a = hash33(cell);
        vec3 q = f - g - a;
        float dn = abs(dot(q, nrm));
        if (dn > s.reach) continue;
        float qf = dot(q, flow), qs = dot(q, side);
        if (qf * qf + qs * qs >= rPlane2) continue;
        vec3 b = hash33(cell + 19.7);
        float phi = s.angleVar * (2. * b.x - 1.);
        float cp = cos(phi), sp = sin(phi);
        float L = halfL * (1. + s.sizeVar * (2. * b.y - 1.));
        float u = (qf * cp + qs * sp) / L;
        if (abs(u) >= 1.) continue;
        float W = .5 * s.width * (1. + s.sizeVar * (2. * fract(b.y * 7.31) - 1.));
        float v = (qs * cp - qf * sp) / W;
        if (abs(v) >= CLAY_REACH_V || m >= CLAY_MAX_COVER) continue;
        // touch-down: thin and narrow, feathering in over `taper` of the length
        float grow = s.taper > 0. ? smoothstep(-1., -1. + 2. * s.taper, u) : 1.;
        float wv = mix(.55, 1., grow);                             // width grows with the touch-down
        float x = abs(v) / (wv * CLAY_REACH_V);
        // ends follow the round loop: the lift-off end is a crescent (u + .18 x^2 reaches 1
        // first on the centre line), the start is rounded even without taper
        float startCap = smoothstep(-1., -.84, u - .12 * x * x);
        float endCap = fallstep(.82, 1., u + .18 * x * x);
        float feather = fract(b.z * 13.7) < s.smear ? sign(fract(b.z * 29.3) - .5) : 0.;
        float T = s.thickness * (1. + s.sizeVar * (2. * fract(b.x * 5.13) - 1.));
        float fade = fallstep(.6 * s.reach, s.reach, dn);
        float cover = fallstep(.85, 1., x) * startCap * endCap * fade;
        A[m] = vec4(u, v, wv, fract(dot(b, vec3(53.1, 11.7, 3.3))));
        B[m] = vec4(T * fade, grow, feather, fract(b.x * 17.3 + b.z));
        C[m] = vec4(startCap * endCap, b.y * 20. + b.z * 7., s.teeth * (.75 + .5 * fract(b.z * 3.7)), cover);
        m++;
    }
    }
    float keep = 1.;                                                // prod(1 - D / cap)
    float uncovered = 1.;
    float best = 0.;
    for (int i = 0; i < CLAY_MAX_COVER; i++) {
        if (i >= m) break;
        float vis = 1.;
        for (int j = 0; j < CLAY_MAX_COVER; j++) {
            if (j >= m) break;
            if (A[j].w > A[i].w) vis *= 1. - C[j].w;
        }
        float u = A[i].x, v = A[i].y, wv = A[i].z;
        float T = B[i].x, grow = B[i].y;
        bool feathered = B[i].z * v > 0.;
        // edge band: pressed step when on top, broad soft swell once buried
        float ew = feathered ? .75 : mix(.75, ew0, vis);
        float wob = feathered ? 1. - .1 * (.5 + .5 * sin(u * 9. + C[i].y)) * (.6 + .4 * sin(u * 3.7)) : 1.;   // <= 1: stays inside the footprint
        float xv = abs(v) / (wv * wob);
        float body = fallstep(1. - ew, 1., xv / CLAY_REACH_V);
        float xc = min(xv / CLAY_REACH_V, 1.);
        float pu = (u + .18 * xc * xc - .72) / .12;               // pile ahead of the crescent end
        float endPile = s.pile * exp(-pu * pu) * fallstep(.4, .9, xv);
        float D = T * C[i].x * (mix(.35, 1., grow) * body + endPile);
        D = min(D, .999 * cap);
        keep *= 1. - D / cap;

        uncovered *= 1. - C[i].w;
        if (vis <= 0.) continue;
        // detail: bead rolled inside the edge band, fine rake fading at the borders
        float bx = (xv / CLAY_REACH_V - (1. - .62 * ew)) / (.3 * ew);
        float b1 = max(1. - bx * bx, 0.);
        float bead = feathered ? 0. : s.bead * soft * b1 * b1;
        float rk = 0.;
        if (s.teeth > 0. && s.rake > 0. && body > 0. && C[i].x > 0.) {
            float rkf = fallstep(.45, .8, xv / CLAY_REACH_V) * grow;
            if (rkf > 0.) {
                float ph = C[i].z * .5 * (v / wv + 1.) + .1 * sin(u * 4.3 + C[i].y) + .04 * sin(u * 13. + 2. * C[i].y);
                // depth wanders along the stroke; about a quarter of the strips were thumbed smooth
                float depth = s.rake * soft * (.65 + .35 * sin(u * 2.3 + C[i].y)) * mix(.15, 1., smoothstep(.15, .35, fract(B[i].w * 7.3)));
                rk = depth * (.5 - .5 * cos(TAU * ph)) * rkf;
            }
        }
        // pellets torn off along the borders: narrower than half a slot, centred in it
        float pel = 0.;
        if (s.crumbs > 0. && abs(abs(v) - wv * .88) < .22) {
            float slot = floor((u + 1.) * .5 * CLAY_PELLET_SLOTS);
            vec3 c = hash33(vec3(slot, B[i].w * 91., A[i].w * 57.));
            if (c.x < s.crumbs) {
                float sv = c.z < .5 ? -1. : 1.;
                // centre on the bead line; radii keep the pellet inside its slot and the footprint
                vec2 cc = vec2((slot + .35 + .3 * c.y) * 2. / CLAY_PELLET_SLOTS - 1., sv * wv * (.86 + .04 * c.y));
                vec2 dc = (vec2(u, v) - cc) / (CLAY_PELLET_R * (.7 + .6 * c.y) * vec2(1.9, 3.));
                pel = .3 * clay_pellet(dc, TAU * c.z);
            }
        }
        float detail = (bead - rk) * T * C[i].x * body + pel * T;
        r.h += vis * detail;

        float de = (xv / CLAY_REACH_V - (1. - .5 * ew)) / (.35 * ew);
        r.edge = max(r.edge, vis * C[i].w * exp(-de * de) * (feathered ? .3 : 1.));
        float w = vis * C[i].w;
        if (w > best) { best = w; r.id = B[i].w; r.order = A[i].w; r.along = u; r.across = v / wv; }
    }
    r.h += cap * (1. - keep);
    r.cover = 1. - uncovered;
    return r;
}

// At the modelling stand | inspection of a clay portrait
uniform vec2 uResolution;
uniform float uTime, uOpen, uLoop;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
float oval(vec3 p,vec3 r){
    vec3 q=p/r;
    return (length(q)-1.)*max(length(q),.001)/max(length(q/r),.001);
}
float mass(vec3 p,vec3 c,vec3 r){return oval(p-c,r);}
float bust(vec3 p){
    float base=-1.30-p.y;
    // Small hand-planed deviations, anchored to the model.
    p+=.0048*sin(p.yzx*13.+p.zxy*7.)*sin(p.xyz*18.+p.yzx*5.);
    vec3 q=p;
    q.x=sqrt(q.x*q.x+.004);
    float d=mass(p,vec3(0,-1.11,-.03),vec3(.97,.754,.50));
    vec3 a=q-vec3(.64,-.708,-.05);
    a.xy=rot2(.30)*a.xy;
    d=smin(d,oval(a,vec3(.54,.32,.38)),.21);
    a=q-vec3(.33,-.435,-.14);
    a.xy=rot2(.66)*a.xy;
    d=smin(d,oval(a,vec3(.60,.20,.28)),.17);
    a=p-vec3(0,-.135,-.09);
    a.yz=rot2(.18)*a.yz;
    d=smin(d,oval(a,vec3(.311,.70,.32)),.19);
    a=q-vec3(.17,-.20,.112);
    a.xy=rot2(.26)*a.xy;
    a.yz=rot2(.48)*a.yz;
    d=smin(d,oval(a,vec3(.065,.53,.077)),.095);
    a=q-vec3(.445,-.657,.268);
    a.xy=rot2(-.144)*a.xy;
    a.xz=rot2(.28)*a.xz;
    d=smin(d,oval(a,vec3(.46,.061,.064)),.115);
    d=smax(d,base,.035);
    if(p.y<-.16)return d;
    p.y-=.76;
    p.xz=rot2(.16)*p.xz;
    p.yz=rot2(.085)*p.yz;
    q=p;q.x=abs(p.x);
    float h=mass(p,vec3(0,.145,-.065),vec3(.468,.561,.535));
    h=smin(h,mass(p,vec3(0,-.13,.127),vec3(.403,.47,.359)),.105);
    a=q-vec3(.179,-.369,.128);
    a.xz=rot2(-.46)*a.xz;
    a.yz=rot2(.54)*a.yz;
    h=smin(h,oval(a,vec3(.149,.15,.314)),.132);
    h=smin(h,mass(p,vec3(0,-.535,.33),vec3(.173,.115,.147)),.094);
    h=smin(h,mass(p,vec3(0,-.339,.385),vec3(.222,.145,.122)),.062);
    a=q-vec3(.246,-.123,.307);
    a.xz=rot2(.61)*a.xz;
    h=smin(h,oval(a,vec3(.205,.142,.112)),.065);
    a=q-vec3(.192,.079,.399);
    a.xz=rot2(.42)*a.xz;
    a.xy=rot2(.14)*a.xy;
    h=smin(h,oval(a,vec3(.211,.065,.075)),.077);
    a=q-vec3(.185,-.008,.452);
    a.xz=rot2(.35)*a.xz;
    h=smax(h,-oval(a,vec3(.153,.086,.093)),.036);
    a=q-vec3(.183,-.029,.348);
    a.xz=rot2(.29)*a.xz;
    h=smin(h,oval(a,vec3(.133,.085,.096)),.041);
    a.y+=.008-.020*pow(min(abs(a.x)*8.,1.),2.);
    h=smax(h,-oval(a-vec3(0,0,.095),vec3(.123,.006,.014)),.006);
    a=p-vec3(0,-.075,.487);
    a.yz=rot2(.395)*a.yz;
    h=smin(h,oval(a,vec3(.061,.205,.068)),.042);
    h=smin(h,mass(p,vec3(0,-.193,.559),vec3(.08,.068,.085)),.034);
    h=smin(h,mass(q,vec3(.076,-.219,.501),vec3(.060,.045,.062)),.02);
    h=smax(h,-mass(q,vec3(.066,-.249,.549),vec3(.032,.023,.038)),.009);
    a=q-vec3(0,-.36,.48);
    a.z+=1.55*a.x*a.x;
    a.y+=.011*exp(-900.*a.x*a.x)+.015*smoothstep(.07,.17,a.x);
    h=smin(h,oval(a-vec3(.042,.016,.012),vec3(.122,.032,.043)),.016);
    h=smin(h,oval(a-vec3(0,-.035,.009),vec3(.141,.036,.046)),.019);
    h=smax(h,-oval(a-vec3(0,-.006,.043),vec3(.166,.006,.035)),.006);
    a=q-vec3(.445,-.104,-.048);
    a.xy=rot2(-.19)*a.xy;
    a.xz=rot2(-.48)*a.xz;
    h=smin(h,oval(a,vec3(.076,.164,.10)),.035);
    h=smax(h,-oval(a-vec3(.069,.016,0),vec3(.056,.117,.063)),.015);
    h=smin(h,oval(a-vec3(.027,-.006,.025),vec3(.031,.078,.025)),.011);
    h=smin(h,oval(a-vec3(.048,-.031,-.05),vec3(.027,.04,.026)),.009);
    return smin(d,h,.056);
}
float block(vec3 p){return sdBox(p-vec3(0,-1.62,0),vec3(1.015,.32,.573));}
float scene(vec3 p){return min(bust(p),block(p));}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.0012,0);
    return normalize(vec3(scene(p+e.xyy)-scene(p-e.xyy),scene(p+e.yxy)-scene(p-e.yxy),scene(p+e.yyx)-scene(p-e.yyx)));
}
float shadow(vec3 p, vec3 l){
    float t=.012,s=1.;
    for(int i=0;i<25;i++){
        float h=scene(p+l*t);
        s=min(s,4.*h/t);
        if(h<.0004||t>1.6)break;
        t+=clamp(h*.85,.007,.20);
    }
    return smoothstep(-.05,1.,s);
}
ClayStrips stroke(vec3 p,vec3 n,vec3 flow, ClayStripsSpec s){
    return clayStrips(p*3.45+vec3(1.2,3.,.35),flow,n,s);
}
vec3 shade(vec3 p,vec3 eye){
    vec3 n=normalAt(p),m=n;
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.014*float(i*i);
        ao-=.167*sat(1.-scene(p+t*n)/t);
    }
    vec3 l=normalize(vec3(.82,.98,.62));
    if(uLightMode==2)l=normalize(vec3(-1.,.25,.12));
    if(uLightMode==3)l=normalize(vec3(.68,.62,-.86));
    float vis=shadow(p+n*.004,l);
    vec3 pigment=vec3(.397,.188,.115);
    float gloss=.065;
    if(block(p)<.0006){
        pigment=vec3(.065,.043,.032)*(.65+.36*vnoise(p*vec3(67,4,67))+.29*vnoise(p*vec3(271,14,284)));
        ao*=.43+.57*smoothstep(0.,.085,bust(p));
    }else{
        // A broad support surface keeps the rake from curling around every local crease.
        vec3 support=normalize(vec3(p.x*1.24,(p.y-.81)*.66,p.z+.04));
        vec3 axis=normalize(mix(n,support,.88*smoothstep(.07,.42,p.y)));
        vec3 dir=vec3(1.,.31*sin(p.y*4.+p.x*2.),.16);
        vec3 sweep=vec3(axis.z,.24*sin(4.*p.y+2.*p.x),-axis.x);
        dir=mix(dir,sweep,smoothstep(.11,.45,p.y)*fallstep(1.12,1.48,p.y));
        vec3 side=normalize(cross(axis,dir)+vec3(0,.0001,0));
        vec3 flow=cross(side,axis);
        ClayStripsSpec s=clayStripsSpec();
        s.teeth=8.;s.angleVar=.52;s.rake=.12;s.edge=.28;s.crumbs=.36;
        float e=max(.0012,(uCamMode==1?1.28:3.21)/uResolution.y*.67);
        ClayStrips c=stroke(p,axis,flow,s);
        float x=stroke(p+flow*e,axis,flow,s).h-stroke(p-flow*e,axis,flow,s).h;
        float y=stroke(p+side*e,axis,flow,s).h-stroke(p-side*e,axis,flow,s).h;
        float face=smoothstep(.24,.45,p.z)*smoothstep(.08,.33,p.y)*fallstep(.84,1.07,p.y);
        vec3 grit=noised(p*176.).yzw;
        vec3 slope=(flow*x+side*y)*mix(.012,.0028,face)/(2.*e)+.074*grit;
        m=normalize(n-slope+n*dot(n,slope));
        ao*=.76+.24*smoothstep(0.,1.6,c.h);
        pigment*=.89+.19*fbm(p*7.)+.082*c.cover;
        gloss+=.05*c.edge;
    }
    if(block(p)<.0006)return pigment*(.48+sat(dot(m,l))*vis+.35*m.y)*ao;
    vec3 rim=normalize(vec3(-.82,.47,-.65));
    float nl=sat(dot(m,l)*.9+.1);
    vec3 c=pigment*(vec3(.186,.196,.22)*(.73+.35*m.y)+vec3(1.15,1.02,.86)*nl*vis);
    c+=gloss*pow(sat(dot(normalize(l+eye),m)),26.)*vis;
    c+=(pigment*.48+vec3(.12,.17,.21))*pow(sat(dot(m,rim)),2.);
    c+=vec3(.033,.045,.052)*pow(1.-sat(dot(n,eye)),3.)*sat(m.y+.6);
    return c*ao*ao;
}
void main(){
    float phase=TAU*fract(uTime/3.);
    float angle=.255-.52*cos(phase);
    vec3 eye=normalize(vec3(sin(angle),.095+.072*sin(phase),cos(angle)));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    bool closeup=uCamMode==1;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ro=(closeup?vec3(-.04,.72,.18):vec3(0,.015,0))+eye*3.2+(uv.x*right+uv.y*up)*(closeup?1.28:3.21);
    // Clip the portrait march against the exact pedestal entry plane.
    vec3 span=vec3(1.015,.32,.573);
    vec3 offset=ro+vec3(0,1.62,0);
    vec3 inv=1./vec3(abs(eye.x)<1e-7?1e-7:eye.x,eye.yz);
    vec3 nearT=offset*inv-span*abs(inv),farT=offset*inv+span*abs(inv);
    float start=max(nearT.x,max(nearT.y,nearT.z));
    float stop=min(farT.x,min(farT.y,farT.z));
    float endpoint=start<stop?start:4.85;
    float t=1.65;
    vec3 c=vec3(.012,.018,.023)+vec3(.046,.068,.08)*exp(-3.8*dot(uv+.23,uv+.23));
    for(int i=0;i<192;i++){
        vec3 p=ro-eye*t;
        float d=bust(p);
        if(d<.00025)break;
        t+=d*.59;
        if(t>=endpoint)break;
    }
    if(t<endpoint && bust(ro-eye*t)<.0003)c=shade(ro-eye*t,eye);
    else if(start<stop)c=shade(ro-eye*start,eye);
    // ACES filmic approximation by Krzysztof Narkowicz.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
