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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-15-fracture
// 15 fracture — Houdini-style Voronoi fracture with real rigid shard motion.
//
// Process. A brittle solid hit at `impact` breaks into Voronoi pieces, small near the
// impact and large far away. The pieces are then thrown outward from `origin` - further
// and with more spin the closer they started to the impact. Fresh fracture faces are
// planar with a slight conchoidal curvature and arc ripples per face, their rims on the
// skin lose small flat flakes, and angular splinters hang in the cracks near the impact.
//
// Two phases, so the caller's base SDF moves with each piece:
//   FractureShard sh = fractureShard(p, s);        // which moved piece is at / nearest to p
//   vec3 q = fractureLocal(p, sh);                 // p in that piece's rest frame
//   Fracture f = fractureCut(base(q), q, sh, s);   // cut the piece out of base, chip and roughen it
//   float d = min(f.d, fractureDebris(p, s).x);    // optional debris
// Better (v3): also give the base in the runner-up piece's frame, which makes the bound to the
// neighbours tight (faster march, correct soft shadows / AO beside cracks):
//   Fracture f = fractureCut(base(q), base(fractureLocalNext(sh)), q, sh, s);
//
// Pieces (rest state). Level 0 is a jittered-grid Voronoi diagram of cell size `size`.
// Level l >= 1 has cell size size * refine^l; a level-l site is ACTIVE when it lies
// within refineRadius * refine^(l-1) of the impact (graded by +-15 % per site). A rest
// point belongs to the finest active site that is nearest at its own level, so an
// active fine cell is a whole convex Voronoi cell and a coarser piece is its own cell
// minus the active finer cells bitten out of it. Every wall is a bisector plane; the
// pieces tile space exactly (gap = 0 closes every crack).
//   cone = 1: the diagram is evaluated on the sphere |x - origin| = coneRadius and
//   extended radially, so every piece is a radial prism through a shell (walls are the
//   bisector planes' traces on that sphere - circles - swept from `origin`,
//   i.e. flat-looking through a thin shell and slightly curved along the crack). cone = 0: plain 3D cells.
//
// Ownership under motion (v3). v2 looked up the rest cell at the world point and then
// undid that cell's motion, so a moved piece was clipped by its own rest walls, could be
// replaced mid-air by a neighbour, and the field jumped across rest walls. v3 asks the
// question the other way round: for the up-to-three pieces per level whose MOVED site is
// nearest to p, p is taken back into each piece's rest frame and measured against that
// piece's complete cell there. The owner is the piece whose moved cell contains p (or is
// nearest); the second-nearest moved cell gives `clear`, a lower bound on the distance to
// every other piece, and fractureCut returns min(own distance, clear). Result: a piece is
// never cut by an invisible boundary, the field is continuous across piece changes, and
// the march cannot step into a neighbour.
//
// Non-penetration.
//   - Relief (conchoidal, rough, chip) only removes material, so at rest neighbours keep
//     at least `gap` clearance everywhere.
//   - cone = 1: the throw is along the piece's own radial axis, which only narrows the
//     angle it subtends from `origin`; pieces separate for any explode >= 0 and any
//     per-piece variation. (Exact for walls that are radial planes; a wall whose bisector
//     plane is nearly tangent to the lookup sphere is a small-circle cone and can close by
//     a fraction of the throw difference.)
//   - cone = 0: tangential neighbours (equal distance from origin) always diverge. Radially
//     stacked neighbours close by up to the difference of their throws, which is
//     explode * (.4 random spread + size / falloff); they stay clear while that is < gap.
//     Beyond it pieces may touch or overlap; the field stays valid (it is a union).
//   - spin: the rotation is about the piece's site and is clamped per piece to
//     (gap / 2 + the opening its own throw creates) / (.7 * piece size), so rotated corners
//     stay inside the piece's clearance. With gap = 0 and explode = 0 nothing can rotate.
//
// Supported extremes (tested, see tests/15_fracture.json):
//   explode   0 .. ~coneRadius/2 with cone = 1; with cone = 0 keep explode <= ~2 * the
//             finest cell size (the piece search is one cell wide around the mean throw)
//   spin      0 .. 1.5 rad requested (clamped as above)
//   gap       0 .. ~size / 4            levels 1 .. 3 (clamped)
//   refine    .2 .. 1 (clamped)         jitter 0 .. 1 (above ~.9 a 27-cell search can miss a wall)
//   conchoidal 0 .. .15                 rough, chip 0 .. ~gap-sized;  debris 0 .. 1
// Marching: the wall distances are exact (planes for cone = 0, circular cones for cone = 1);
// relief adds slope <= 2.5 * conchoidal. STEP_SCALE .7 is safe at the defaults. Closed
// cracks (gap = 0) are crossed with steps of .004 * size, so they cost a few extra steps.
//
// Spec:
//   size, jitter      coarse shard size (world, > 0) and site jitter (0 = cubic grid .. 1)
//   levels, refine    fracture levels 1..3; size ratio per level
//   refineRadius      reach of level 1 around the impact (0 = never refine); level 2 uses refine * that
//   impact, origin    impact point; explosion origin (centre of the solid)
//   cone, coneRadius  > .5: radial prism cells looked up on the sphere of this radius; else plain 3D cells
//   explode           outward travel of a piece at the impact (world, 0 = pieces stay put)
//   falloff           distance from the impact over which travel and spin decay (world, > 0)
//   spin              rotation of a piece at the impact (radians, 0 = off)
//   gap               crack width at rest (world, 0 = closed cracks)
//   conchoidal        curvature + arc ripples of fracture faces, fraction of the piece size (0 = flat planes)
//   rough             fine grain height on fracture faces (world, 0 = off)
//   chip              largest rim flake on the skin (world, 0 = off)
//   debris            splinter density near the impact 0..1 (0 = off);  debrisSize  splinter length (world)
//
// Result (Fracture): d, id (0..1 per piece), wall (distance to the piece's nearest wall,
//   world), impact (distance of the piece's rest site to the impact), interior (1 on fresh
//   fracture / chip faces, 0 on the original skin), level (0..levels-1, as float),
//   own (distance to the owning piece alone), clear (lower bound to every other piece);
//   d = min(own, clear). With the four-argument fractureCut `clear` only knows the other
//   pieces' cells, not the base they are cut from, so in open air beside a cell boundary d is
//   much smaller than the true distance (slow marching, over-dark soft shadows / AO); the
//   five-argument form fixes that for the runner-up. A caller that also knows a lower bound L
//   on the distance to all moved material may march min(own, max(clear, L)).
// fractureDebris returns (distance, id).
//
// v3 changes. FractureShard no longer exposes site0/site1/site2/depth (it carries the
// owner's site, pivot, motion, cell distance and clearance). Levels are a union diagram
// (v2 intersected coarse and fine cells, which produced slivers). `cone` is a switch at .5,
// not a blend. Faces only lose material to relief. Spin is clamped. Rim chips are flat
// chamfer flakes, debris is splinters; both were rounded blobs / cubes in v2.
//
// Cost per point: 1 hash33 per gathered site (27 per level in reach) + up to 3 candidates
// per level * (26 planes + 53 per finer level in reach). Far from the impact that is 54
// hashes + 104 planes; deep inside the refined zone the coarser levels are skipped; the
// transition ring between levels is the expensive part (~160 hashes + ~700 planes).

struct FractureSpec {
    float size, jitter;
    int   levels;
    float refine, refineRadius;
    vec3  impact, origin;
    float cone, coneRadius;
    float explode, falloff, spin;
    float gap, conchoidal, rough, chip;
    float debris, debrisSize;
};

FractureSpec fractureSpec() {
    FractureSpec s;
    s.size = .5; s.jitter = .85; s.levels = 3; s.refine = .45; s.refineRadius = .9;
    s.impact = vec3(0, 0, 1); s.origin = vec3(0);
    s.cone = 1.; s.coneRadius = 1.;
    s.explode = .12; s.falloff = .7; s.spin = .22;
    s.gap = .018; s.conchoidal = .06; s.rough = .004; s.chip = .03;
    s.debris = .6; s.debrisSize = .022;
    return s;
}

struct FractureShard {
    vec3  site, pivot;              // owner's rest site; rotation centre (the site, or its trace on the lookup sphere)
    float id, impact, level, size;  // per piece: id 0..1, site-to-impact distance, fracture level, cell size
    vec3  move;
    mat3  rot;                      // rest -> moved rotation about `pivot`
    float cell;                     // signed distance of the local point to the piece's cell, relief included (< 0 inside)
    float clear;                    // lower bound on the distance from p to every other piece (from their cells alone)
    vec3  next;                     // p in the rest frame of the runner-up piece (the nearest other moved cell)
    float second, third;            // signed distance of p to the runner-up's cell and to the third-nearest cell
};

struct Fracture { float d, id, wall, impact, interior, level, own, clear; };

// Site of a grid cell; h is the cell's random triple (also drives its motion and activity).
vec3 fracture_siteAt(vec3 cell, float size, float jitter, int l, out vec3 h) {
    h = hash33(cell + 17.3 * float(l));
    return (cell + .5 + clamp(jitter, 0., 1.) * (h - .5)) * size;
}

// Lookup space: cone cells live on the reference sphere so walls are radial.
vec3 fracture_lookup(vec3 p, FractureSpec s) {
    if (s.cone <= .5) return p;
    vec3 r = p - s.origin;
    return s.origin + r * (max(s.coneRadius, 1e-4) * inversesqrt(max(dot(r, r), 1e-10)));
}

// Rigid throw of the piece with this pivot; rnd is the piece's random triple.
vec3 fracture_move(vec3 pivot, vec3 rnd, FractureSpec s, out float fall) {
    fall = exp(-distance(pivot, s.impact) / max(s.falloff, 1e-4));
    vec3 dir = pivot - s.origin;
    return dir * (inversesqrt(max(dot(dir, dir), 1e-10)) * max(s.explode, 0.) * fall * (.8 + .4 * rnd.x));
}

mat3 fracture_axisAngle(vec3 a, float t) {
    float c = cos(t), s = sin(t), k = 1. - c;
    return mat3(c + a.x * a.x * k,       a.y * a.x * k + a.z * s, a.z * a.x * k - a.y * s,
                a.x * a.y * k - a.z * s, c + a.y * a.y * k,       a.z * a.y * k + a.x * s,
                a.x * a.z * k + a.y * s, a.y * a.z * k - a.x * s, c + a.z * a.z * k);
}

// Signed distance from the wall between sites a | b, positive on b's side.
// Plain cells: the bisector plane. Cone cells: y is on the lookup sphere (centre o, radius R) and
// the wall is the cone from o through the plane's trace on that sphere (a circle about the axis
// a -> b), so the distance at radius rl is rl * sin(angle to that cone): exact, gradient 1.
float fracture_plane_u(vec3 y, vec3 uy, vec3 a, vec3 b, vec3 o, float invR, float rl, bool cone) {
    vec3 e = b - a;
    e *= inversesqrt(max(dot(e, e), 1e-12));
    if (!cone) return dot(y - .5 * (a + b), e);
    float c0 = clamp(dot(.5 * (a + b) - o, e) * invR, -1., 1.), c1 = clamp(dot(uy, e), -1., 1.);
    return rl * (c1 * sqrt(1. - c0 * c0) - c0 * sqrt(1. - c1 * c1));       // rl * sin(angle0 - angle)
}
float fracture_plane(vec3 y, vec3 a, vec3 b, vec3 o, float R, float rl, bool cone) {
    float invR = 1. / R;
    return fracture_plane_u(y, (y - o) * invR, a, b, o, invR, rl, cone);
}

FractureShard fractureShard(vec3 p, FractureSpec s) {
    bool cone = s.cone > .5;
    float size0 = max(s.size, 1e-4), refine = clamp(s.refine, .2, 1.), R = max(s.coneRadius, 1e-4), invR = 1. / R;
    int levels = clamp(s.levels, 1, 3);
    float invFo = 1. / max(s.falloff, 1e-4);

    // Where the pieces now near p came from: on the sphere for cone cells, else p minus the mean throw.
    vec3 x = fracture_lookup(p, s);
    if (!cone && s.explode > 0.) {
        for (int i = 0; i < 2; i++) {
            vec3 dir = x - s.origin;
            x = p - dir * (inversesqrt(max(dot(dir, dir), 1e-10)) * s.explode * exp(-distance(x, s.impact) * invFo));
        }
    }

    // Gather the 3 candidates per level around x (finest first) without storing all 81 sites in local arrays.
    vec3  bS[9], bH[9], nL[3];
    float sz[3], rad[3], bk[9];
    int   bi[9];
    bool  present[3];
    present[0] = false; present[1] = false; present[2] = false;
    sz[0] = size0; sz[1] = size0; sz[2] = size0;
    rad[0] = 1e9; rad[1] = 1e9; rad[2] = 1e9;
    nL[0] = vec3(0); nL[1] = vec3(0); nL[2] = vec3(0);
    for (int i = 0; i < 9; i++) { bk[i] = 1e9; bi[i] = -1; bS[i] = vec3(0); bH[i] = vec3(0); }
    int lo = 0;
    vec3 rnd; float fall;
    float dxi = distance(x, s.impact);
    float throwX = max(s.explode, 0.) * exp(-dxi * invFo);
    for (int l = levels - 1; l >= 0; l--) {
        float size = size0 * pow(refine, float(l));
        float radius = l == 0 ? 1e9 : max(s.refineRadius, 0.) * pow(refine, float(l - 1));
        sz[l] = size; rad[l] = radius;
        if (l > 0 && dxi > 1.15 * radius + 2. * size) continue;    // no active site can own or bound anything here
        present[l] = true;
        vec3 n = floor(x / size);
        nL[l] = n;
        int m = 0, b = l * 3;
        bool all = true, any = false;
        for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
            vec3 cid = n + vec3(i, j, k);
            vec3 site = fracture_siteAt(cid, size, s.jitter, l, rnd);
            rnd = fract(rnd.zxy * 37.7 + rnd.yzx * 11.3 + .417);                  // decorrelate from the jitter
            vec3 pivot = fracture_lookup(site, s);
            bool act = l == 0 || distance(pivot, s.impact) < radius * (.85 + .3 * rnd.z);
            if (act) {
                any = true;
                // Selection only: the throw with the falloff taken at x (the candidates get their exact motion below).
                vec3 dir = pivot - s.origin;
                vec3 y = fracture_lookup(p - dir * (inversesqrt(max(dot(dir, dir), 1e-10)) * throwX * (.8 + .4 * rnd.x)), s) - site;
                float key = dot(y, y);
                if (key < bk[b + 2]) {
                    if (key < bk[b]) {
                        bk[b + 2] = bk[b + 1]; bi[b + 2] = bi[b + 1]; bS[b + 2] = bS[b + 1]; bH[b + 2] = bH[b + 1];
                        bk[b + 1] = bk[b];     bi[b + 1] = bi[b];     bS[b + 1] = bS[b];     bH[b + 1] = bH[b];
                        bk[b] = key;           bi[b] = m;             bS[b] = site;          bH[b] = rnd;
                    } else if (key < bk[b + 1]) {
                        bk[b + 2] = bk[b + 1]; bi[b + 2] = bi[b + 1]; bS[b + 2] = bS[b + 1]; bH[b + 2] = bH[b + 1];
                        bk[b + 1] = key;       bi[b + 1] = m;         bS[b + 1] = site;      bH[b + 1] = rnd;
                    } else {
                        bk[b + 2] = key;       bi[b + 2] = m;         bS[b + 2] = site;      bH[b + 2] = rnd;
                    }
                }
            } else all = false;
            m++;
        }
        if (!any) present[l] = false;              // nothing refined in reach: the level does not exist here
        if (l > 0 && all) { lo = l; break; }       // wholly refined here: coarser pieces are at least a cell away
    }

    // Measure p against each candidate's complete cell in that candidate's rest frame.
    FractureShard sh;
    sh.cell = 1e9; sh.site = vec3(0); sh.pivot = vec3(0); sh.move = vec3(0); sh.rot = mat3(1.);
    sh.level = 0.; sh.size = size0;
    float second = 1e9, third = 1e9, bite = -1e9;
    vec3 qBest = p;
    sh.next = p;
    int owner = -1;
    for (int l = lo; l < levels; l++) {
        if (!present[l]) continue;
        float size = sz[l];
        vec3 nl = nL[l];
        for (int r = 0; r < 3; r++) {
            int ci = bi[l * 3 + r];
            if (ci < 0) continue;
            vec3 site = bS[l * 3 + r], pivot = fracture_lookup(site, s);
            rnd = bH[l * 3 + r];
            vec3 move = fracture_move(pivot, rnd, s, fall);
            float amax = (.5 * max(s.gap, 0.) + .5 * length(move) * size / max(distance(pivot, s.origin), size)) / (.7 * size);
            mat3 rot = fracture_axisAngle(normalize(fract(rnd.yzx * 5.3 + rnd * 9.1) - .5 + 1e-4), clamp(s.spin * fall * (2. * rnd.y - 1.), -amax, amax));
            vec3 q = pivot + (p - move - pivot) * rot;                     // v * M = transpose(M) * v
            vec3 y = fracture_lookup(q, s), rv = q - s.origin;
            vec3 uy = (y - s.origin) * invR;
            float rl = length(rv);
            float w = -1e9, wb = -1e9;
            if (r > 0) {
                w = fracture_plane_u(y, uy, site, bS[l * 3], s.origin, invR, rl, cone);
                if (r > 1) w = max(w, fracture_plane_u(y, uy, site, bS[l * 3 + 1], s.origin, invR, rl, cone));
                if (w > max(sh.cell, 0.)) {
                    if (w < second) { third = second; second = w; sh.next = q; } else third = min(third, w);
                    continue;
                }
            }
            float cutBound = max(max(sh.cell, 0.), third);
            int m = 0;
            bool pruned = false;
            for (int kk = -1; kk <= 1 && !pruned; kk++) for (int jj = -1; jj <= 1 && !pruned; jj++) for (int ii = -1; ii <= 1; ii++) {
                if (m != ci) {
                    vec3 tmp;
                    vec3 sj = fracture_siteAt(nl + vec3(ii, jj, kk), size, s.jitter, l, tmp);
                    w = max(w, fracture_plane_u(y, uy, site, sj, s.origin, invR, rl, cone));
                    if (w >= cutBound) { pruned = true; break; }
                }
                m++;
            }
            if (pruned) continue;
            // Active finer cells are bitten out of this piece.
            for (int l2 = l + 1; l2 < levels; l2++) {
                if (!present[l2]) continue;
                float sz2 = sz[l2], rad2 = rad[l2];
                vec3 n2 = nL[l2];
                vec3 fSite = vec3(0), fRnd = vec3(0); float fd = 1e9; int fIdx = 0;
                int m2 = 0;
                for (int kk = -1; kk <= 1; kk++) for (int jj = -1; jj <= 1; jj++) for (int ii = -1; ii <= 1; ii++) {
                    vec3 r2;
                    vec3 sj = fracture_siteAt(n2 + vec3(ii, jj, kk), sz2, s.jitter, l2, r2);
                    vec3 e = y - sj; float dd = dot(e, e);
                    if (dd < fd) { fd = dd; fSite = sj; fRnd = r2; fIdx = m2; }
                    m2++;
                }
                fRnd = fract(fRnd.zxy * 37.7 + fRnd.yzx * 11.3 + .417);
                bool fAct = distance(fracture_lookup(fSite, s), s.impact) < rad2 * (.85 + .3 * fRnd.z);
                if (fAct) {                                                // inside a bite: distance out of it
                    float out_ = sz2;
                    int m3 = 0;
                    for (int kk = -1; kk <= 1; kk++) for (int jj = -1; jj <= 1; jj++) for (int ii = -1; ii <= 1; ii++) {
                        if (m3 != fIdx) {
                            vec3 r2;
                            vec3 sj = fracture_siteAt(n2 + vec3(ii, jj, kk), sz2, s.jitter, l2, r2);
                            r2 = fract(r2.zxy * 37.7 + r2.yzx * 11.3 + .417);
                            if (!(distance(fracture_lookup(sj, s), s.impact) < rad2 * (.85 + .3 * r2.z)))
                                out_ = min(out_, -fracture_plane_u(y, uy, fSite, sj, s.origin, invR, rl, cone));
                        }
                        m3++;
                    }
                    wb = max(wb, out_);
                } else {                                                   // beside a bite: distance to it
                    for (int kk = -1; kk <= 1; kk++) for (int jj = -1; jj <= 1; jj++) for (int ii = -1; ii <= 1; ii++) {
                        vec3 r2;
                        vec3 sj = fracture_siteAt(n2 + vec3(ii, jj, kk), sz2, s.jitter, l2, r2);
                        r2 = fract(r2.zxy * 37.7 + r2.yzx * 11.3 + .417);
                        if (distance(fracture_lookup(sj, s), s.impact) < rad2 * (.85 + .3 * r2.z))
                            wb = max(wb, fracture_plane_u(y, uy, fSite, sj, s.origin, invR, rl, cone));
                    }
                }
            }
            float c = max(w, wb);
            if (c < sh.cell) {
                third = second; second = sh.cell; sh.next = qBest;
                sh.cell = c; bite = wb; owner = ci; qBest = q;
                sh.site = site; sh.pivot = pivot; sh.move = move; sh.rot = rot;
                sh.level = float(l); sh.size = size;
            } else if (c < second) { third = second; second = c; sh.next = q; }
            else third = min(third, c);
        }
    }

    // Owner's faces: conchoidal relief per face (a shallow dome about an initiation point with
    // arc ripples). It only removes material, so clearances and the bound to neighbours hold.
    float reliefMax = .7 * clamp(s.conchoidal, 0., .15) * sh.size;
    if (s.conchoidal > 0. && owner >= 0 && abs(sh.cell) < 2. * reliefMax + .5 * s.gap) {   // near its walls only
        int l = int(sh.level);
        vec3 nl = nL[l];
        vec3 q = sh.pivot + (p - sh.move - sh.pivot) * sh.rot;
        vec3 y = fracture_lookup(q, s), rv = q - s.origin;
        vec3 uy = (y - s.origin) * invR;
        float rl = length(rv);
        float w = -1e9, amp = clamp(s.conchoidal, 0., .15) * sh.size, maxAdd = .7 * amp;
        int m = 0;
        for (int kk = -1; kk <= 1; kk++) for (int jj = -1; jj <= 1; jj++) for (int ii = -1; ii <= 1; ii++) {
            if (m != owner) {
                vec3 tmp;
                vec3 sj = fracture_siteAt(nl + vec3(ii, jj, kk), sh.size, s.jitter, l, tmp);
                float pl = fracture_plane_u(y, uy, sh.site, sj, s.origin, invR, rl, cone);
                if (pl + maxAdd > w) {
                    vec3 e = normalize(sj - sh.site);
                    vec3 o = fracture_lookup(.5 * (sj + sh.site), s) + .3 * sh.size * cross(e, vec3(.36, .48, .8));
                    float rho = min(distance(q, o) / sh.size, 1.);
                    w = max(w, pl + amp * (.6 * rho * rho + .05 * rho * (1. - cos(22. * rho))));
                }
            }
            m++;
        }
        sh.cell = max(w, bite);
    }

    sh.id = hash13(sh.site * 31.7 + 7.1 * sh.level);
    sh.impact = distance(sh.pivot, s.impact);
    // Coarser pieces that were skipped are at least a cell away.
    if (lo > 0) { second = min(second, .75 * sz[lo]); third = min(third, .75 * sz[lo]); }
    sh.second = second; sh.third = third;
    sh.clear = max(second, 0.) + max(.5 * s.gap, .004 * size0);
    return sh;
}

// p in the rest frame of its piece: undo the throw, then the spin about the pivot.
vec3 fractureLocal(vec3 p, FractureShard sh) {
    return sh.pivot + (p - sh.move - sh.pivot) * sh.rot;
}

// The runner-up's rest-frame point, for the five-argument fractureCut.
vec3 fractureLocalNext(FractureShard sh) { return sh.next; }

Fracture fractureCut(float dBase, vec3 q, FractureShard sh, FractureSpec s) {
    float wall = -sh.cell;
    float cut = .5 * max(s.gap, 0.) - wall;
    // Grain (0..rough, wavelength ~8x its height) only matters within a few heights of the face.
    if (s.rough > 0.) cut += abs(cut) < 4. * s.rough ? s.rough * vnoise(q / (8. * s.rough) + 9.1) : .5 * s.rough;

    // Rim flakes: a flat 45-degree chamfer between a wall and the skin, present on stretches
    // of the arris only. Depth below the skin is -dBase.
    float chip = -1e3;                                                  // chip = 0: none
    if (s.chip > 0.) {
        // Flake length ~4x its depth: the size field's slope stays below 1, so the field stays marchable.
        // Away from the arris (further than the largest flake, or out in the open) the size is not needed.
        float reach = s.chip - max(wall - .5 * s.gap, 0.) - max(-dBase, 0.);
        float chipSize = reach > -.25 * s.chip && max(dBase, cut) < s.chip
            ? s.chip * smoothstep(.5, .78, vnoise(q * .3 / s.chip + 3.7)) * (.6 + .4 * vnoise(q * .6 / s.chip)) : 0.;
        chip = (reach - s.chip + chipSize) * .7071;
    }

    Fracture f;
    float fresh = max(cut, chip);
    f.own = max(dBase, fresh); f.clear = sh.clear;
    f.d = min(f.own, f.clear);
    f.interior = smoothstep(-.0015, .0015, fresh - dBase);
    f.id = sh.id; f.wall = wall; f.impact = sh.impact; f.level = sh.level;
    return f;
}

// Same cut with a tight bound to the neighbours: dBaseNext = base(fractureLocalNext(sh)) is the
// caller's base in the runner-up's frame, so the runner-up is bounded by its cell AND its base
// (its solid is inside both); only the third-nearest piece is bounded by its cell alone.
Fracture fractureCut(float dBase, float dBaseNext, vec3 q, FractureShard sh, FractureSpec s) {
    Fracture f = fractureCut(dBase, q, sh, s);
    float g = .5 * max(s.gap, 0.);
    f.clear = min(max(sh.second + g, dBaseNext), max(sh.third, 0.) + max(g, .004 * max(s.size, 1e-4)));
    f.d = min(f.own, f.clear);
    return f;
}

// Splinters hanging near the impact, kept within `explode` of the skin sphere
// |p - origin| = coneRadius. Returns (distance, id); debris = 0 returns a far distance so the
// caller's min() ignores it. Each splinter is a thin angular flake (a slab cut by two oblique
// planes) that stays inside its own grid cell, so the field is exact up to the cell border.
vec2 fractureDebris(vec3 p, FractureSpec s) {
    if (s.debris <= 0. || s.debrisSize <= 0.) return vec2(1e3, 0.);
    float cell = s.debrisSize * 6.5, fo = max(s.falloff, 1e-4);
    // Debris exists only within 1.5 * falloff of the impact; outside, skip to that sphere.
    float far = distance(p, s.impact) - 1.5 * fo - cell;
    if (far > cell) return vec2(far, 0.);
    // ... and only in the layer between the skin sphere and `explode` above it.
    float rp = distance(p, s.origin) - s.coneRadius;
    far = max(rp - max(s.explode, 0.), -rp) - 1.3 * s.debrisSize;
    if (far > .25 * cell) return vec2(far, 0.);
    vec3 c = floor(p / cell), f = p / cell - c;
    vec3 h = hash33(c + 71.3);
    // Centre in [.4, .6] of the cell and splinter reach <= 1.25 * debrisSize = .19 cell:
    // every splinter stays inside [.2, .8] of its own cell.
    vec3 centre = (c + .4 + .2 * h) * cell;
    float r = distance(centre, s.origin) - s.coneRadius;
    float dImpact = distance(centre, s.impact);
    float keep = dImpact < 1.5 * fo ? s.debris * exp(-dImpact / (.6 * fo)) : 0.;
    vec3 g = min(f, 1. - f) * cell;
    float border = min(g.x, min(g.y, g.z)) + .2 * cell;         // other cells' splinters lie beyond this
    if (hash13(c + 9.7) > keep || r < 0. || r > max(s.explode, 0.)) return vec2(border, 0.);
    vec3 k = hash33(c + 3.3);
    vec3 a = fracture_axisAngle(normalize(h.yzx - .5 + 1e-4), h.x * 6.) * (p - centre);
    vec3 e = s.debrisSize * (.3 + .7 * k.x) * vec3(1., .3 + .35 * k.y, .07 + .1 * k.z);
    float d = sdBox(a, e);
    d = max(d, dot(a.xy, normalize(vec2(.55 + .3 * k.z, 1.))) - .55 * e.y);      // oblique break across one end
    d = max(d, dot(a.xy, normalize(vec2(-.8, .35 + .5 * k.y))) - .6 * e.x);      // and a point at the other
    return vec2(min(d, border), hash13(c));
}

// Impact study. Plane coordinates transverse to the impulse are invariant
// under each throw. Partition there, then undo motion before cutting the shell.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float sq(float x){return x*x;}
float pulse;
vec3 axis,X,Y;
vec2 warp(vec2 p){
 float r=length(p);
 vec2 d=vec2(vnoise(p*5.),vnoise(p*6.+81.))-.5;
 d+=.29*(vec2(vnoise(p*20.+4.),vnoise(p*22.+15.))-.5);
 d+=.086*(vec2(vnoise(p*79.),vnoise(p*72.+2.))-.5);
 return p+(.037+.056*smoothstep(.04,.44,r))*d;
}
// angle, terminal radius, cross fracture, plate lift
const vec4 rays[11]=vec4[](
 vec4(0.,.60,.24,.022),vec4(.46,.48,.19,.12),
 vec4(1.32,.85,.48,.028),vec4(1.68,.57,.26,.082),
 vec4(2.54,.70,.29,.01),vec4(2.86,.63,.44,.061),
 vec4(3.56,.67,.22,.041),vec4(4.52,.56,.38,.095),
 vec4(4.91,.56,.21,.018),vec4(5.76,.81,.34,.065),vec4(TAU,.60,.24,.043));
float launch(float delay){return smoothstep(delay,delay+.61,pulse);}
struct Cut {float d,edge,lift,rad,chip;};
Cut field(vec3 p){
 vec2 st=vec2(dot(p,X),dot(p,Y));
 float z=dot(p,axis),r=length(st);
 if(z<.0||r>1.02)return Cut(abs(length(p)-.95)-.05,1.,0.,r,0.);
 vec2 w=warp(st);float a=mod(atan(w.y,w.x+1e-9)+.19,TAU);
 int k=0;
 for(int i=1;i<10;i++)if(a>=rays[i].x)k=i;
 vec4 A=rays[k],B=rays[k+1];
 float h=hash11(float(k)+5.31),u=(a-A.x)/(B.x-A.x);
 float R=length(w),l=R*sin(a-A.x),b=R*sin(B.x-a);
 float end=mix(A.y,B.y,u)+(.09*h-.039)*sin(PI*u);
 float mid=A.z+(.4-h)*.19*(u-.5);
 float inner=min(mid-.028,.083+.066*h+.048*(u-.5));
 float f=min(l,b),ring=min(abs(R-inner),abs(R-mid));
 float lift=A.w*launch(.29);
 if(R<mid)lift=(.053+.192*h)*launch(.13);
 // Broken radial slivers cleave off the flanks of the larger sectors.
 if(R<mid && R>=inner && B.x-A.x>.39){
   float cutAngle=.13+.43*h+.19*(R-inner)/(mid-inner);
   float seam=(u-cutAngle)*R*(B.x-A.x);
   f=min(f,abs(seam));
   if(seam<0.)lift=(.248-.138*h)*launch(.08);
 }
 if(R<inner){
   float split=.26+.43*h;
   f=min(f,R*abs(a-mix(A.x,B.x,split)));
   lift=(u<split?.36-.19*h:.066+.11*h)*launch(.0);
   ring=min(ring,abs(R-.054+.021*u));
   if(R<.054-.021*u)lift=.014*launch(0.);
 }
 float edge=min(f,min(ring,end-R));
 if(R>end){lift=0.;edge=min(R-end,min(max(l,R-A.y),max(b,R-B.y)));}
 // Arrest and fork as stored strain dissipates beyond each plate.
 float tail=R-(l<b?A.y:B.y);
 float seed=hash11(73.*(l<b?A.y:B.y));
 float run=.11+.31*seed;
 float width=(.0028+.004*seed)*fallstep(.0,run,tail);
 float branch=min(l,b);
 float fork=(.03+.09*seed);
 if(tail>fork && (l<b)==(seed>.47))branch=min(branch,abs(branch-(.26+.52*h)*(tail-fork)));
 float slit=max(r-.962,max(max(-tail,tail-run),branch-width));
 float crush=fallstep(.03,.32,R);
 float gap=.00084+(.0012+.0034*crush)*pulse;
 float body=length(p-axis*lift);
 float slab=abs(body-.95)-.05;
 float chip=0.;
 if(edge<.05){
   float grit=vnoise(st*115.+18.);
   chip=(.002+.018*smoothstep(.39,.76,vnoise(st*34.))+.006*grit)*(.54+.32*crush);
   gap+=.0019*grit;
   // Cavities scalloped into the sides below the glazed lip.
   float relief=vnoise(vec3(st*68.,body*96.));
   gap+=smoothstep(.0,.016,1.-body)*(.003*relief+.0016*vnoise(vec3(st*183.,body*217.)));
   slab=max(slab,(body-1.+chip+gap-edge)*.67);
 }
 if(R>end)slab=max(slab,min(-slit,.038+body-1.));
 return Cut(max(slab,gap-edge),edge-gap,lift,R,chip);
}
vec3 normalAt(vec3 p){
 vec2 e=vec2(1,-1)*.00026;
 return normalize(e.xyy*field(p+e.xyy).d+e.yyx*field(p+e.yyx).d+e.yxy*field(p+e.yxy).d+e.xxx*field(p+e.xxx).d);
}
// Flakes released in the impact plume. Enclosing spheres diverge
// homothetically from a common point. Clip rays to a chipped triangular prism.
const vec4 flakes[58]=vec4[](
 vec4(-0.025280,-0.075830,0.557541,0.030258),
 vec4(0.407389,0.306671,0.674457,0.026863),
 vec4(0.444902,-0.185954,0.453549,0.038418),
 vec4(0.155954,0.101101,0.649154,0.045840),
 vec4(0.240344,0.097167,0.411688,0.025544),
 vec4(-0.145352,-0.278439,0.574114,0.017794),
 vec4(0.211184,-0.389098,0.607624,0.021504),
 vec4(0.162150,0.037580,0.454126,0.021028),
 vec4(-0.099881,0.282870,0.601363,0.023417),
 vec4(0.225917,-0.099436,0.682995,0.017370),
 vec4(0.349143,0.087457,0.648059,0.021264),
 vec4(-0.019453,0.152888,0.600979,0.017669),
 vec4(0.228106,0.326118,0.600076,0.014388),
 vec4(-0.073589,0.208921,0.711052,0.019339),
 vec4(0.075998,-0.032666,0.717534,0.009998),
 vec4(-0.455565,-0.050733,0.434952,0.009730),
 vec4(0.113796,0.064584,0.528548,0.009804),
 vec4(0.346491,0.145737,0.613086,0.009760),
 vec4(-0.172972,-0.385597,0.683651,0.010354),
 vec4(0.360180,-0.311440,0.427755,0.007279),
 vec4(-0.136810,-0.457647,0.472974,0.009688),
 vec4(-0.046653,-0.492092,0.574693,0.011740),
 vec4(-0.235467,-0.278341,0.693616,0.006366),
 vec4(0.258988,-0.273222,0.478385,0.010035),
 vec4(-0.175870,0.394721,0.584603,0.009600),
 vec4(-0.493655,-0.097626,0.657977,0.007951),
 vec4(-0.147974,-0.208878,0.612737,0.011089),
 vec4(-0.162749,-0.287348,0.526358,0.010556),
 vec4(0.112852,0.155740,0.668799,0.011053),
 vec4(-0.154734,-0.073466,0.532978,0.007194),
 vec4(0.256589,0.029901,0.587831,0.010553),
 vec4(0.268128,-0.264915,0.602271,0.006921),
 vec4(0.349090,0.125557,0.492497,0.010861),
 vec4(0.137227,-0.331115,0.450934,0.011245),
 vec4(-0.189382,0.031001,0.476008,0.009547),
 vec4(0.246112,0.200964,0.670625,0.007538),
 vec4(-0.237420,-0.427514,0.648459,0.006635),
 vec4(-0.467955,-0.042727,0.660078,0.007854),
 vec4(-0.058067,0.404381,0.652223,0.011421),
 vec4(0.239493,-0.144912,0.646309,0.007310),
 vec4(-0.073772,-0.327669,0.684452,0.011146),
 vec4(0.187055,-0.124880,0.709267,0.008322),
 vec4(0.063928,-0.304130,0.604716,0.011584),
 vec4(0.026947,-0.155166,0.460871,0.010279),
 vec4(-0.070201,-0.303123,0.544332,0.007801),
 vec4(0.476494,0.171237,0.680981,0.007116),
 vec4(0.164844,0.115339,0.554664,0.009435),
 vec4(0.343139,-0.064991,0.511332,0.011924),
 vec4(-0.044688,-0.106077,0.669924,0.009873),
 vec4(-0.351492,-0.343545,0.494626,0.010763),
 vec4(0.040729,-0.236140,0.645179,0.006933),
 vec4(-0.114758,-0.282933,0.645565,0.011653),
 vec4(-0.068270,-0.117714,0.434875,0.010466),
 vec4(0.126956,0.057245,0.411966,0.007039),
 vec4(-0.489429,-0.122010,0.698894,0.009364),
 vec4(0.342695,0.032150,0.463950,0.006823),
 vec4(0.276645,-0.119516,0.492456,0.011854),
 vec4(0.251498,0.076172,0.716103,0.009151));
vec3 plume(vec3 ro,vec3 eye,vec3 key,vec3 fire,out float coverage){
 float e=launch(0.);
 coverage=0.;
 vec3 col=vec3(0.);
 float best=5.;
 if(e<.001)return col;
 vec3 origin=ro-axis;
 vec3 across=origin-eye*dot(origin,eye);
 if(length(across)>1.05*e)return col;
 for(int i=0;i<58;i++){
   vec4 fl=flakes[i]*e;
   vec3 o=origin-X*fl.x-Y*fl.y-axis*fl.z;
   float t=dot(o,eye);
   vec3 off=o-eye*t;
   if(dot(off,off)>fl.w*fl.w)continue;
   vec3 seed=hash33(vec3(float(i),71.,11.));
   mat3 m=fracture_axisAngle(normalize(seed-.5),6.*seed.y+e*3.8);
   vec3 v=off*m,d=-eye*m;
   float lo=-fl.w,hi=fl.w;
   vec3 nor=vec3(0,0,1);
   for(int j=0;j<7;j++){
     vec3 w=j==0?vec3(-1,0,0):j==1?vec3(.25,1,0):j==2?vec3(.35,-1,0):j==3?vec3(.045,.08,1):j==4?vec3(0,0,-1):j==5?vec3(1,.47,.7):vec3(-.82,.79,-.4);
     float den=dot(d,w);
     float f=(fl.w*(j==0?.68:j<3?.21:j<5?.119:j==5?.19+.41*seed.z:.38+.41*seed.y)-dot(v,w))/(abs(den)<1e-7?1e-7:den);
     if(den<0.){if(f>lo){lo=f;nor=normalize(w);}}else hi=min(hi,f);
   }
   if(lo>hi||t+lo>best)continue;
   best=t+lo;
   vec3 local=(v+lo*d)/fl.w;
   vec4 grit=noised(local*6.+seed);
   vec3 n=m*normalize(nor+.074*grit.yzw);
   float glaze=step(.8,nor.z);
   col=mix(vec3(.46,.31,.193),vec3(.013,.107,.128),glaze)*(.18+1.15*sat(dot(n,key)))+fire*(.046+.28*sat(dot(-axis,n)));
   col*=.47+.68*grit.x+.49*vnoise(local*20.);
   col+=vec3(.10,.17,.19)*glaze*pow(1.-sat(dot(n,eye)),3.);
   col+=pow(sat(dot(reflect(-eye,n),key)),24.)*.44;
   coverage=1.;
 }
 return col;
}
vec3 shade(vec2 uv){
 float t=TAU*fract(uTime/3.);pulse=.5-.5*cos(t);
 axis=normalize(vec3(.38,.49,.8));X=normalize(cross(vec3(0,1,0),axis));Y=cross(axis,X);
 float az=.064*sin(t)*sq(sin(t));
 vec3 eye=normalize(vec3(sin(az),.255,cos(az)));
 vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
 vec2 xy=uCamMode==1?uv*.86+vec2(.36,.26):uv*2.43;
 vec3 ro=eye*3.+right*xy.x+up*xy.y,rd=-eye;
 vec3 ground=ro+rd*((1.+ro.y)/eye.y);
 vec3 key=normalize(vec3(-.65,.88,.52));
 if(uLightMode==2)key=normalize(vec3(.97,.22,.08));
 if(uLightMode==3)key=normalize(vec3(.45,.58,-.91));
 vec3 fire=vec3(1.,.255,.043)*(uLightMode==1?0.:.25+.75*pulse);
 float mask;
 vec3 dust=plume(ro,eye,key,fire,mask);
 if(mask>.5)return dust;
 float rr=dot(xy,xy),start=3.-sqrt(max(0.,1.37*1.37-rr));
 float stop=3.+sqrt(max(0.,1.-rr));
 float core=.794*.794-rr;
 if(core>0.)stop=3.-sqrt(core);
 vec3 p;Cut c;bool hit=false;
 for(int j=0;j<245;j++){
  if(start>stop+.001||rr>1.25)break;
  p=ro-start*eye;
  float z=dot(p,axis),r=length(p-axis*z);
  float limit=length(p)-1.;
  limit=min(limit,max(r-.95,length(p)-1.-.12*launch(.29)));
  limit=min(limit,max(r-.64,length(p)-1.-.25*launch(.08)));
  limit=min(limit,max(r-.24,length(p)-1.-.36*launch(0.)));
  if(limit>.01){start+=limit*.77;continue;}
  c=field(p);
  if(c.d<.00035){hit=true;break;}
  start+=max(.00013,min(c.d*.55,max(.0026,(abs(c.edge)+.001)*.81)));
 }
 if(!hit){
   if(core>0.){
    vec3 q=ro-stop*eye;
    float f=exp(-5.*sq(distance(normalize(q),axis)));
    float magma=fbm(q*9.+fbm(q*14.));
    return vec3(.017)+fire*(.035+f*(.15+8.*sq(magma)*smoothstep(.18,.69,magma)))*vec3(1.,.34+magma,.6);
   }
   vec2 g=ground.xz;
   float shadow=smoothstep(.65,1.62,length(g+key.xz*.88));
   vec3 floorCol=vec3(.072,.084,.093)*(.60+.53*fbm(g*4.)+.16*vnoise(g*163.))*(.22+.78*shadow);
   float radius=length(g);
   float occlusion=.13+.87*smoothstep(.08,1.36,radius);
   float contact=smoothstep(.045,.37,radius);
   vec3 bounce=vec3(.003,.011,.012)*exp(-3.*radius);
   return (floorCol*occlusion*exp(-.13*radius)+bounce)*(.04+.96*contact)+vec3(.0016,.0021,.003);

 }
 FractureShard sh;sh.pivot=axis;sh.move=axis*c.lift;sh.rot=mat3(1);
 sh.id=0.;sh.impact=c.rad;sh.level=0.;sh.clear=1.;sh.cell=-c.edge;
 vec3 q=fractureLocal(p,sh);
 FractureSpec s=fractureSpec();s.gap=0.;s.rough=0.;s.chip=0.;
 Fracture cut=fractureCut(length(q)-1.,q,sh,s);
 vec3 n=normalAt(p);float edge=max(0.,cut.wall),depth=max(0.,1.-length(q));
 float fresh=smoothstep(.0016,.0039,depth);
 float focus=exp(-5.*sq(c.rad));
 float shadow=1.,ao=1.;
 if(c.rad<1.1&&dot(p,axis)>0.)for(int j=1;j<=9;j++){
  float h=.003*float(j*j);
  shadow*=.74+.26*smoothstep(-.18,.24,field(p+key*h).d/h);
  ao=min(ao,.36+.64*sat(field(p+n*h).d/h*2.));
 }
 // Gravity-drawn mineral glaze, fine crazing and firing pits in shell coordinates.
 float pools=fbm(q*vec3(9.,2.,9.)+fbm(q*4.)*1.8);
 float stain=fbm(q*vec3(24.,5.,24.)+pools*3.);
 float grain=vnoise(q*190.);
 float stress=exp(-22.*edge);
 float pit=smoothstep(.87-.10*stress,.98-.09*stress,grain);
 float sand=vnoise(q*410.);
 float grog=fbm(q*105.+3.*vnoise(q*47.));
 vec3 plane=normalize(q);
 vec3 wt=pow(abs(plane),vec3(6.));wt/=dot(wt,vec3(1));
 vec3 st=q*8.+.13*vec3(vnoise(q*42.),vnoise(q*36.+4.),vnoise(q*31.));
 float craze=dot(wt,vec3(fallstep(.0,.026,voronoi2(st.yz,.98).x),fallstep(.0,.026,voronoi2(st.xz,.98).x),fallstep(.0,.026,voronoi2(st.xy,.98).x)));
 float poolEdge=smoothstep(.49,.64,stain);
 vec3 slope=noised(q*42.).yzw*.006+noised(q*146.).yzw*(.004+pit*.055+craze*.013);
 n=normalize(n+slope*(1.+fresh*17.));
 float light=max(0.,dot(n,key)),fres=pow(1.-sat(dot(n,eye)),4.);
 vec3 refl=reflect(rd,n);
 vec3 color=mix(vec3(.005,.019,.031),vec3(.033,.162,.166),smoothstep(.25,.78,.55*pools+.45*stain));
 color=mix(color,vec3(.073,.245,.21),.22*poolEdge*smoothstep(.27,.65,pools));
 color*=1.-(.19+.28*stress)*craze-.52*pit;
 color=mix(color,vec3(.48,.346,.251)*(.16+.63*grog+.39*grain+.53*sand),fresh);
 float fleck=smoothstep(.822,.967,vnoise(q*105.+62.));
 color=mix(color,vec3(.19,.084,.024),fleck*(.11+.46*stress));
 vec3 ambient=vec3(.19,.26,.39)*(.68+.46*n.y);
 vec3 lit=color*(ambient+light*vec3(1.22,1.19,1.06)*shadow);
 float strip=exp(-sq((refl.y-.65)*10.)-sq((refl.x+.54)*3.5));
 float rim=exp(-sq((refl.x-.45)*6.)-sq((refl.z+.82)*5.));
 float card=fallstep(.083,.135,abs(refl.x+.72))*fallstep(.28,.32,abs(refl.y-.41))*smoothstep(-.1,.25,refl.z);
 lit+=(.054+.55*fres)*(vec3(.73,.88,1.)*(strip*2.1+card*3.4+rim*2.6+.085)+vec3(1.,.86,.64)*pow(sat(dot(key,refl)),32.)*2.)*(1.-fresh*.9)*(.25+.75*shadow);
 float window=fallstep(.024,.065,abs(refl.x+.40))*fallstep(.12,.16,abs(refl.y-.64))*smoothstep(.2,.4,refl.z);
 lit+=vec3(.39,.48,.54)*window*(1.-fresh)*shadow*(1.-pit);
 lit*=ao*(.54+.46*smoothstep(0.,.011,edge))*(.022+.978*smoothstep(-1.,-.73,p.y));
 lit+=fire*(.018+focus)*(.014+6.*depth)*fresh*(.22+grain)*(.12+.88*ao)*(.48+grog);
 lit+=fire*(.006+.11*focus)*exp(-edge*95.);
 return lit*smoothstep(-1.033,-.90,p.y)+.0018;
}
// ACES approximation by Krzysztof Narkowicz.
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 dx=vec2(.375,-.125)/uResolution.y,dy=vec2(-dx.y,dx.x);
 vec3 c=vec3(0);
 for(int i=0;i<4;i++)c+=.25*shade(uv+(i==0?dx:i==1?-dx:i==2?dy:-dy));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 c=pow(clamp(c,0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
