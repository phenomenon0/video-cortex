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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-02-polish
// ============================================================================
// 02 polish — abrasive flattening of a height field (ZBrush hPolish / Flatten,
// floor grinding, lapping)
// ============================================================================
// Process. A rigid lap backed by a compliant pad is swept over the stone along
// a fixed plane. Everything above the plane is ground away: the land is the
// plane itself and meets the untouched relief along a true intersection line,
// which the rigid lap rolls over as a small chamfer. The soft pad also reaches
// `knee` below the plane and wears the shoulders of the relief there, flattening
// their slope by up to `shoulder` (strongest at the plane, nothing at the knee),
// so the crease where land meets relief opens up but stays a crease.
//
//          raw peaks (ground away)
//         .' ` .         .`.
//   land ==========._   ===========   <- plane: flat, grit scratches, pinholes
//                    `.  chamfer      <- smooth-min fillet of radius ~chamfer
//                      `-. shoulder   <- slope × (1 − shoulder·ramp) within knee
//                          `-.,/\,.-  <- untouched relief; deeper pits survive
//
// Profile, z = height of the input above the plane (vertical):
//   wear(z) = shoulder · knee/2 · (1 + z/knee)²     −knee < z < 0   (pad ramp)
//           = shoulder · (knee/2 + z)                z >= 0
//   zs = z − wear(z)          (monotone: slope >= 1 − shoulder)
//   h  = plane + smin(zs, 0, chamfer)
//
// By-products on the land: short arc scratches of the current grit (and the
// deepest survivors of the previous, 2.2× coarser one, swept another way),
// fading with the polish stage; closed spherical voids in the material that
// the plane sections open as pinholes, part-filled with grinding slurry. The
// plane may be tilted; call repeatedly (feeding `.h` back as p.y) for multi-pass
// work — each pass sees the previous one's result.
//
// v3 changes (from v2):
//   · The land edge is a true intersection of the relief with the plane, rounded
//     by a smooth-min fillet of size `chamfer`; v2 blended relief and land with a
//     C1 wear ramp, so there was no edge at all and the knee band read as a
//     glowing fringe. `knee`/`shoulder` now flatten the shoulder slope (shoulder
//     in [0, .9]) instead of lowering a band; the land is exactly at the plane
//     (v2: `reach` below it).
//   · Scratches are short arcs (random orbits of loose grit), not ruled lines
//     26 rows long: `grit` = scratch width, new `scratchLength`, `scratchCurve`;
//     depth and density fall with `stage` ((1 − stage)², nearly gone by .8).
//   · Pinholes are frozen spherical voids on a 3D lattice (cell `poreSize`,
//     radius .06–.24 cell, skewed to small); polishPoreSd() gives their exact
//     distance for SDF callers (h is a heightfield approximation).
//   · New result fields `hs` (h without pinholes) and `zs`.
//
// Spec (amounts: 0 switches the feature off; scales: > 0 required)   default   supported
//   normal        abrasion plane normal, y-up frame, any length; n.y >= .2      (0,1,0)
//   offset        plane: dot(p, normalize(normal)) = offset (world)             0
//   knee          soft-pad reach below the land, height units                  .004      0 .. .03
//   chamfer       fillet size of the land edge, height units                   .0012     0 .. .006
//   shoulder      shoulder flattening by the pad at the plane                  .5        0 .. .9
//   grit          scratch width of the current abrasive, world, > 0            .0016     .0005 .. .006
//   stage         0 coarse grind .. 1 mirror polish (1 = no scratches)          .6        0 .. 1
//   scratchAngle  mean sweep direction in the plane, radians                    .4
//   scratchDepth  depth of a fresh coarse scratch, height units                .0003     0 .. .25·grit
//   pores         fraction of void cells that hold a void, 0..1                .12       0 .. .5
//   poreSize      void cell size, world, > 0 when pores > 0                    .025
//   poreFill      fraction of an opened void packed with slurry, 0..1          .4
//   scratchLength arc length scale, world, > 0                                 .06       10·grit ..
//   scratchCurve  arc bend, 0 straight .. 1 (sagitta = .5 length)              .5        0 .. 1
//
// Result
//   h        new height (y), pinholes included (heightfield callers)
//   hs       new height without pinholes (SDF callers: subtract polishPoreSd)
//   land     1 on the ground plane, 0 below the chamfer
//   removed  material removed at this point, height units (>= 0)
//   scratch  scratch groove value 0..1 (already weighted by land and stage)
//   edge     chamfer band 0..1 (peaks on the fillet)
//   pore     pinhole depth below the land, height units (> 0 inside a void)
//   zs       worn height above the plane before the fillet (< 0: relief below the land)
//
// Cost: relief more than `knee` below the plane returns after one dot product.
// On the land: 9 arc tests per scratch generation (while stage < 1), 1 hash for
// the pore. Marching p.y − hs: |grad| <= |grad input| + polishSlope(spec); the
// pinholes are exact through polishPoreSd (max(d, −polishPoreSd(p))).
// ============================================================================

struct PolishSpec {
    vec3  normal;
    float offset;
    float knee;
    float chamfer;
    float shoulder;
    float grit;
    float stage;
    float scratchAngle;
    float scratchDepth;
    float pores;
    float poreSize;
    float poreFill;
    float scratchLength;
    float scratchCurve;
};

PolishSpec polishSpec() {
    PolishSpec s;
    s.normal = vec3(0, 1, 0);
    s.offset = 0.;
    s.knee = .004;
    s.chamfer = .0012;
    s.shoulder = .5;
    s.grit = .0016;
    s.stage = .6;
    s.scratchAngle = .4;
    s.scratchDepth = .0003;
    s.pores = .12;
    s.poreSize = .025;
    s.poreFill = .4;
    s.scratchLength = .06;
    s.scratchCurve = .5;
    return s;
}

struct Polish { float h; float land; float removed; float scratch; float edge; float pore; float hs; float zs; };

float polish_smin(float a, float b, float k) {
    if (k <= 0.) return min(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return min(a, b) - h * h * k * .25;
}

// Pad wear at height z above the plane (see header); 0 below the knee.
float polish_wear(float z, float knee, float shoulder) {
    if (shoulder <= 0.) return 0.;
    if (knee <= 0.) return shoulder * max(z, 0.);
    float t = sat(1. + z / knee);
    return z > 0. ? shoulder * (.5 * knee + z) : shoulder * .5 * knee * t * t;
}

// One generation of arc scratches. Grit grains caught under the orbiting pad
// plough short curved V grooves: one candidate per cell of size L
// (= scratchLength), midpoint in [.1, .9] of the cell, half-length <= L/2,
// sagitta <= .5·curve·L, so the 3×3 cell block holds every groove reaching q.
// Each groove tapers to zero at both ends; the deepest wins. Returns 0..1.
float polish_arcs(vec2 q, float angle, float L, float curve, float w, float dens, float seed) {
    vec2 c = q / L, id = floor(c);
    float best = 0.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 cid = id + vec2(i, j);
        vec3 g = hash32(cid + seed);
        if (g.z >= dens) continue;
        vec3 g2 = hash32(cid + seed + 17.31);
        vec2 m = (cid + .5 + .8 * (g.xy - .5)) * L;                    // groove midpoint
        float a = angle + .6 * (g2.x - .5);
        vec2 t = vec2(cos(a), sin(a)), nrm = vec2(-t.y, t.x);
        float hl = L * (.2 + .3 * g2.y);                                // half length
        vec2 d = q - m;
        float x = dot(d, t);
        if (abs(x) >= hl) continue;
        float k = curve * (2. * g2.z - 1.) * 4. / L;                    // signed curvature, |k·hl²/2| <= .5 curve L
        float across = dot(d, nrm) - .5 * k * x * x;
        float wv = w * (.5 + .5 * fract(g.z * 13.7 + g2.y));
        float u = x / hl;
        float depth = (.25 + .75 * fract(g2.x * 7.3)) * (1. - u * u);   // per-grain depth, tapered ends
        best = max(best, depth * max(1. - abs(across) / wv, 0.));
    }
    return best;
}

// Extra slope the scratches add to the land (for the caller's march bound):
// groove side slope depth/width·(2 for the narrowest grains)·curvature stretch, prev grit included.
float polishSlope(PolishSpec s) {
    if (s.scratchDepth <= 0. || s.stage >= 1.) return 0.;
    float stretch = sqrt(1. + 4. * s.scratchCurve * s.scratchCurve);
    return 2. * s.scratchDepth / max(s.grit, 1e-6) * stretch * (1. - s.stage) + 4. * s.scratchDepth / max(s.scratchLength, 1e-6);
}

// The void (centre, radius) of the lattice cell holding x, radius 0 if none.
// One candidate per cell, radius .06–.24 cell (mostly small), centre in [.3, .7]:
// it never leaves its cell.
vec4 polish_void(vec3 x, PolishSpec s) {
    vec3 c = x / s.poreSize, id = floor(c);
    vec3 g = hash33(id + 41.);
    if (hash13(id + 7.3) >= s.pores) return vec4(0);
    float R = .06 + .18 * g.x * g.x * g.y;
    return vec4((id + .3 + .4 * g) * s.poreSize, R * s.poreSize);
}

// Signed distance to the opened, part-filled pinhole cavities around world point p
// (positive outside). The plane opens a void it cuts; slurry fills it from the
// bottom up to poreFill of the way to the land. Use max(d, -polishPoreSd(p, s)).
float polishPoreSd(vec3 p, PolishSpec s) {
    if (s.pores <= 0. || s.poreFill >= 1. || s.poreSize <= 0.) return 1e3;
    vec4 v = polish_void(p, s);
    if (v.w <= 0.) return 1e3;
    vec3 n = normalize(s.normal);
    float P = (s.offset - n.x * v.x - n.z * v.z) / max(n.y, .2);           // plane height over the void
    if (abs(P - v.y) >= v.w) return 1e3;                                   // the plane misses this void
    float fillY = mix(v.y - v.w, P, s.poreFill);
    return max(length(p - v.xyz) - v.w, fillY - p.y);
}

Polish polish(vec3 p, PolishSpec s) {
    vec3 n = normalize(s.normal);
    float P = (s.offset - n.x * p.x - n.z * p.z) / max(n.y, .2);         // plane height here
    float z = p.y - P;

    Polish r = Polish(p.y, 0., 0., 0., 0., 0., p.y, z);
    if (z <= -max(s.knee, s.chamfer)) return r;                           // pad never reaches: untouched

    r.zs = z - polish_wear(z, s.knee, s.shoulder);
    r.hs = P + polish_smin(r.zs, 0., s.chamfer);
    r.removed = p.y - r.hs;
    // land mask from the geometry: 1 where the fillet has reached the plane
    r.land = s.chamfer > 0. ? smoothstep(-.5 * s.chamfer, .25 * s.chamfer, r.zs) : step(0., r.zs);
    r.edge = s.chamfer > 0. ? sat(1. - abs(r.zs) / s.chamfer) : 0.;
    r.h = r.hs;
    if (r.land <= 0.) return r;

    // in-plane coordinates for the land textures
    vec3 t1 = normalize(vec3(n.y, -n.x, 0.)), t2 = cross(n, t1);
    vec2 q = vec2(dot(p, t1), dot(p, t2));

    float fresh = 1. - s.stage;
    if (fresh > 0. && s.scratchDepth > 0. && s.grit > 0. && s.scratchLength > 0.) {
        float L = s.scratchLength, cur = s.scratchCurve;
        float dens = .15 + .75 * fresh;
        // current grit, plus the deepest survivors of the previous (2.2x coarser) grit
        float now = polish_arcs(q, s.scratchAngle, L, cur, s.grit, dens, 0.);
        float prev = max(polish_arcs(q, s.scratchAngle + 1.1, 1.6 * L, cur, 2.2 * s.grit, .5 * dens, 17.) - .6, 0.) / .4;
        r.scratch = r.land * fresh * fresh * max(now, prev * fresh);
    }
    r.hs -= s.scratchDepth * r.scratch;
    r.h = r.hs;
    if (s.pores > 0. && s.poreFill < 1. && s.poreSize > 0.) {
        vec4 v = polish_void(vec3(p.x, P, p.z), s);
        if (v.w > 0. && abs(P - v.y) < v.w) {
            float rho2 = dot(p.xz - v.xz, p.xz - v.xz);
            float bottom = v.y - sqrt(max(v.w * v.w - rho2, 0.));
            float fillY = mix(v.y - v.w, P, s.poreFill);
            float open = v.w * v.w - (P - v.y) * (P - v.y);
            r.pore = rho2 < open ? r.land * max(P - max(bottom, fillY), 0.) : 0.;
        }
    }
    r.h -= r.pore;
    return r;
}

// Sample slab, with one end left as cast. Units are metres.
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
const vec3 halfSize=vec3(.63,.060,.45);
const float bevel=.008;
float px;
float sq(float x){return x*x;}
float body(vec3 p){return sdBox(p,halfSize-bevel)-bevel;}

// A section through three grades of crushed stone. Intersect the interior
// of each Voronoi cell with an eccentric cut, leaving cement between chips.
vec3 chips(vec3 p,float scale){
    vec3 q=p*scale, id=floor(q), f=q-id;
    float a=5.,b=5.;
    vec3 owner=vec3(0),delta=vec3(0);
    for(int k=-1;k<=1;k++)for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec3 g=vec3(i,j,k);
        vec3 d=g+.12+.76*hash33(id+g)-f;
        float dd=dot(d,d);
        if(dd<a){b=a;a=dd;owner=id+g;delta=d;}
        else b=min(b,dd);
    }
    vec3 seed=hash33(owner+13.51);
    float r=.144+.315*seed.y;
    vec3 d=delta;
    d.xy=rot2(seed.z*TAU)*d.xy;
    d.xz=rot2(seed.x*TAU)*d.xz;
    float cutA=max(abs(d.x+.27*d.y),abs(d.z-.22*d.x)*1.27);
    float cutB=max(abs(.76*d.x+.68*d.z-.19*d.y),abs(d.y+.36*d.x));
    float facet=max(cutA,cutB);
    float margin=min(.5*(b-a)-.045,r-mix(facet,length(d),.13));
    margin=min(margin,.96*r-abs(dot(d,vec3(.51,-.62,-.63))));
    float w=min(.16,.58*px*scale);
    return vec3(smoothstep(-w,w,margin),seed.x,smoothstep(-w,w,-margin-.024));
}
vec3 marble(float id){
    if(id<.17)return vec3(.022,.024,.032);
    if(id<.32)return vec3(.052,.112,.091);
    if(id<.49)return vec3(.39,.113,.074);
    if(id<.57)return vec3(.60,.378,.19);
    if(id<.72)return vec3(.208,.221,.244);
    if(id<.84)return vec3(.67,.47,.365);
    return vec3(.87,.81,.68);
}
vec3 aggregate(vec3 p,float grit,out float stone){
    vec3 x=p+vec3(.104,.028,.345);
    vec3 a=chips(x,10.),b=chips(x.zxy+3.7,25.),c=chips(x.yzx-1.16,61.);
    c.x*=a.z*b.z; b.x*=a.z;
    float cloud=fbm(p*32.);
    float seam=abs(sin(dot(p,vec3(76.,115.,-96.))+11.*cloud+27.*a.y));
    vec3 coarse=marble(a.y)*(.49+.97*cloud+.24*grit);
    coarse=mix(coarse,vec3(.81,.77,.70),.19*fallstep(.02,.24,seam));
    vec3 binder=vec3(.359,.319,.279)*(.78+.42*cloud+.32*grit);
    stone=mix(mix(c.x,1.,b.x),1.,a.x);
    return mix(mix(mix(binder,marble(c.y),c.x),marble(b.y),b.x),coarse,a.x);
}
// Workpiece before the pass. The pad stops short of the back edge.
float raw(vec2 q){
    return .009+.011*(vnoise(q*29.)-.5)+.004*(vnoise(q*83.)-.5)
           +.0014*(vnoise(q*206.)-.5);
}
float pass(vec2 q){
    return smoothstep(-.199,-.124,q.y+.037*sin(5.*q.x)+.012*vnoise(q*14.));
}
float skin(vec2 q){
    float reach=pass(q);
    float h=raw(q);
    // Pad lifts out of the cut along a feathered stopping line.
    float lift=.018*(1.-reach);
    float z=h-lift;
    return lift+polish_smin(z-polish_wear(z,.004,.5),0.,.0012);
}
float panel(vec2 uv,vec2 size,float blur){
    vec2 k=abs(uv)-size;
    return fallstep(-blur,blur,max(k.x,k.y));
}
vec3 sampleSlab(vec2 uv){
    vec3 eye=normalize(vec3(.46,1.32,1.59));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=uCamMode==1?vec3(.04,.06,-.062):vec3(-.034,-.057,0.);
    vec3 ro=target+2.48*eye, rd=normalize(target+right*uv.x+up*uv.y-ro);
    float phase=TAU*fract(uTime/3.);
    float swing=.72*cos(phase+.76);
    vec3 key=normalize(vec3(-.78,.96,-.42));
    if(uLightMode==2)key=normalize(vec3(-1.,.17,.09));
    if(uLightMode==3)key=normalize(vec3(.2,.40,-1.));
    vec3 a=(-halfSize-ro)/rd,b=(halfSize+vec3(0,.018,0)-ro)/rd;
    vec3 lo=min(a,b),hi=max(a,b);
    float t=max(lo.x,max(lo.y,lo.z)),end=min(hi.x,min(hi.y,hi.z));
    vec3 p=ro+t*rd;
    bool hit=false;
    for(int i=0;i<96;i++){
        if(t>end+.0001)break;
        p=ro+t*rd;
        vec3 q=p;
        if(p.y>.045) q.y-=skin(q.xz);
        float h=body(q);
        if(h<0.){
            float back=t-.014;
            for(int k=0;k<8;k++){
                float mid=.5*(back+t);
                vec3 test=ro+mid*rd;
                if(test.y>.045)test.y-=skin(test.xz);
                if(body(test)>0.)back=mid;else t=mid;
            }
            p=ro+t*rd;
        }
        if(h<.000035){hit=true;break;}
        t+=h*.51;
    }
    if(!hit){
        vec2 q=(ro-rd*(ro.y+.06)/rd.y).xz;
        vec2 edge=abs(q)-halfSize.xz;
        float d=length(max(edge,0.))+min(max(edge.x,edge.y),0.);
        float pen=1.;
        for(int i=1;i<=24;i++){
            float y=.0054*float(i);
            vec2 e=abs(q+key.xz*y/key.y)-halfSize.xz;
            pen=min(pen,smoothstep(-.45,.55,max(e.x,e.y)*key.y/y));
        }
        float pool=exp(-.84*dot(q+.34,q+.34));
        float grain=.72+.38*fbm(q*7.)+.15*vnoise(q*380.);
        return vec3(.036,.048,.055)*grain*(.39+pool)*(.46+.54*pen)*(.09+.91*smoothstep(-.003,.066,d));
    }
    vec2 q=p.xz;
    float cut=pass(q);
    vec3 local=p; if(p.y>.045)local.y-=skin(q);
    vec3 residual=max(abs(local)-halfSize+bevel,0.)*sign(local);
    vec3 n=normalize(residual+vec3(0.,1.e-9,0.));
    float top=smoothstep(.0,.98,n.y);
    PolishSpec s=polishSpec();
    s.offset=.06; s.poreSize=.024; s.pores=.37; s.stage=.37;
    Polish finish=polish(vec3(q.x,s.offset+raw(q),q.y),s);
    float polished=top*smoothstep(.79,1.,cut)*finish.land;
    float grit=vnoise(p*497.)-.5;
    float chip;
    vec3 albedo=aggregate(p,grit,chip);
    float pore=polished*sat(finish.pore*1250.)*(1.-chip);
    vec2 e=vec2(.00085,0);
    vec2 slope=vec2(skin(q+e)-skin(q-e),skin(q+e.yx)-skin(q-e.yx))/(2.*e.x);
    vec3 micro=vec3(grit,vnoise(p*360.+4.)-.5,vnoise(p*400.-2.)-.5);
    n=normalize(n-top*vec3(slope.x,0,slope.y)+micro*mix(.29,.012,polished));
    albedo=mix(mix(vec3(.205,.18,.154),albedo,.18+.32*chip),albedo,1.-top*(1.-smoothstep(.60,1.,cut)));
    albedo*=1.+grit*(.28-.16*polished);
    float ao=(1.-.83*pore)*(.54+.46*smoothstep(-.06,.007,p.y));
    float diffuse=max(dot(n,key),0.);
    vec3 light=vec3(.135,.156,.185)+vec3(.82,.749,.65)*diffuse;
    light+=vec3(.09,.092,.09)*max(n.z,0.);
    vec3 r=reflect(rd,n);
    float rough=mix(.36,.062-.036*chip,polished)+.16*finish.scratch;
    // Ray intersection with a moving overhead bank of two strip lights.
    vec2 w=p.xz+r.xz*(.96-p.y)/max(.04,r.y)+vec2(.32,1.09);
    w=rot2(-.41)*w-vec2(swing,.0);
    float cards=panel(w,vec2(.116,.85),rough)+.64*panel(w-vec2(.178,0),vec2(.022,.85),rough);
    float rim=exp(-sq((r.x+.84)/.14))*smoothstep(-.45,.4,r.y);
    float F=.044+.956*pow(1.-sat(dot(-rd,n)),5.);
    vec3 env=vec3(.16,.20,.24)+vec3(.86,.93,1.)*(cards*5.6*smoothstep(.05,.35,r.y)+rim*2.);
    vec3 result=albedo*light+F*env*(.12+.88*polished);
    result+=.21*finish.scratch*polished;
    return result*ao;
}
// ACES fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
void main(){
    px=max(1.79/uResolution.x,1.19/uResolution.y)*(uCamMode==1?.39:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec3 col=.5*(sampleSlab((uv+vec2(.24,.17))*px)+sampleSlab((uv-vec2(.24,.17))*px));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
    fragColor=vec4(pow(clamp(col,0.,1.),vec3(.454545)),1.);
}
