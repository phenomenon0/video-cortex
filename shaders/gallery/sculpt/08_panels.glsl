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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-08-panels
// Hard-surface hull plating: recursive panel breakup with real seams,
// per-panel construction types and fastener rows.
//
// Process: a skin is laid out as a grid of frames, each frame subdivided into
// plates by k-d cuts snapped to a construction grid (so seams line up across
// neighbours like real stringer/frame spacing). Plates are sheet metal of one
// thickness standing on the substructure; between two plates is a sealed gap
// of constant width whose floor (the sealant) lies gapDepth below the skin.
// Every plate edge gets the same small edge break (rounded or chamfered).
// Each plate is one of six constructions and is fastened along its border by
// rivets or countersunk screws at a constant distance from its edge; the pitch
// is adapted per side so every row ends on a corner fastener.
//
//          gap   edge break   fastener (inset from plate edge)
//          |<->|<>|             _
//   _______     __.------------(_)------------.__ RAISED doubler (+raiseHeight)
//          \___/
//   sealant at -gapDepth                          ...
//
// Types: FLUSH  plain plate (large ones get a shallow secondary inset step)
//        RAISED doubler plate standing proud by raiseHeight (also stepped when large)
//        TRAY   recessed floor inside a border, 45-degree walls
//        HATCH  access door: groove of seam width at the border inset, pull recess
//        VENT   louvred grille: a framed opening with angled slats; whole slats
//               only, centred, with `ventClear` of clearance to the end walls
//        RIBBED stiffener plate: pressed beads with rounded ends along the long axis
// All interior features stay inside the border band, which is at least the
// fastener inset plus two head radii wide, so fasteners never touch a feature
// and never come near a seam.
//
// Distance: panelsDist() is a true 3D distance bound of the plating solid. Each
// plate is an extruded rounded rectangle with its edge break as an exact 2D
// profile; recesses, grooves, louvre openings and screw recesses are subtracted
// as solids, rivet domes and slats are added as solids, so steep and vertical
// walls cost nothing. Only the gentle interior heights (tray / inset floors,
// stiffener beads) are a height term, divided by its slope bound. Plates of
// other cells are bounded by the distance to the own cell's walls; near a wall
// the plate across it is evaluated too (no overestimate at seams, T and X
// junctions).
//
// v3 changes. v2 was a height field: every plate edge was a soft ramp of
// edgeWidth (8 mm) blended toward the gap floor, fasteners were 13 mm heads
// placed on that slope, louvres were a sawtooth height that ran into the frame,
// ribs ended in triangular notches. v3: edgeWidth is now the edge-break radius
// (fillet 1) / chamfer width (fillet 0) of a plate with real vertical edges;
// fasteners sit at a constant edge distance clamped to >= edge break + 2 head
// radii (`fastenerInset`), never in a seam; the feature border is clamped to
// clear the fastener row; louvres are solid slats in a grille window of at
// most ventMax (`ventClear`, `ventAngle`, `ventMax` appended); beads have
// stadium ends; the hatch groove is a real slot. New: panelsDist() (use it
// for marching; `h` stays a height for masks), panelsMaxHeight(), result
// fields `edge`, `gap`, `border`, `hatchBand`. Defaults are at a real
// fabricated-hull scale (1 unit = 1 m): 3 mm seams, 4 mm deep, 1.2 mm edge
// break, 6.4 mm fastener heads at 35 mm pitch, 12 mm edge distance.
//
// Spec (lengths are world units, uv in world units)
//   ("0 = off": zero switches the feature off; "> 0 required": a scale)
//   cellSize       root frame size; seams always follow the frame grid, > 0 required
//   maxDepth       k-d recursion levels, 0..8
//   minSize        no plate gets narrower than this, > 0 required
//   maxAspect      plates longer than this ratio are always cut across, > 1
//   stopChance     chance per level (after the first) a plate stops splitting, 0..1
//   splitJitter    cut position spread around the middle, 0..0.4
//   snap           construction grid for cuts, 0 = free
//   seed           layout seed
//   gapWidth       seam gap width, 0 = butt joint (also drops the hatch door groove)   (0..0.02)
//   gapDepth       seam floor below the skin (plate thickness + sealant set-back), 0 = off (0..0.02)
//   edgeWidth      edge break of every plate edge: radius (fillet 1) or chamfer (fillet 0), 0 = sharp
//                  (0..min(gapDepth, 0.01))
//   fillet         0 = chamfered break, 1 = rounded break
//   cornerRadius   plate corner radius, 0 = square (clamped to the fastener inset)
//   typeWeight[6]  relative frequency of FLUSH, RAISED, TRAY, HATCH, VENT, RIBBED
//                  (>= 0, not all 0; 0 removes that type)
//   raiseHeight    RAISED plate height, 0 = off                         (0..0.01)
//   recessBorder   border inset of tray/hatch/vent/rib features (clamped >= fastener row + 2 radii)
//   trayDepth      TRAY floor depth (and hatch pull-recess depth), 0 = off (0..0.02)
//   hatchRadius    HATCH door corner radius, 0 = square
//   ventPitch      louvre slat pitch, > 0 required                      (0.008..0.05)
//   ventDepth      louvre opening depth, 0 = off                        (0..0.03)
//   ribPitch       stiffener bead pitch, > 0 required
//   ribHeight      stiffener bead height, 0 = off                       (0..0.4 ribPitch)
//   fastenerPitch  target fastener spacing (actual spacing divides the side), > 0 required
//   fastenerInset  fastener centre distance from the plate edge (clamped >= edgeWidth + 2 radius)
//   fastenerRadius head radius, 0 = no fasteners                        (0..0.008)
//   rivetChance    chance a plate uses domed rivets instead of countersunk screws, 0..1
//   insetMinSize, insetWidth   secondary step on large FLUSH/RAISED plates
//   insetDepth     depth of that step, 0 = off                          (0..0.005)
//   ventClear      clearance between the end slats and the opening's end walls (appended)
//   ventAngle      louvre slat angle from the skin, radians (appended; .2..1.2)
//   ventMax        largest grille window (each side), centred on the plate; > 0 required (appended)
//
// Result
//   h         surface height (world units; 0 = skin, -gapDepth = seam floor);
//             slats are omitted (h is the opening floor there)
//   seam      distance from the plate edge, world units (> 0 on the plate, < 0 in the gap)
//   id        per-plate hash 0..1
//   type      PANEL_* constant
//   local     plate uv 0..1
//   size      plate size (world units)
//   fastener  1 on fastener heads
//   rivet     1 if this plate is fastened with domed rivets, 0 for countersunk screws
//   cavity    1 deep inside the plate's recessed feature (vent opening, tray floor, hatch groove, pull)
//   wear      convex edge mask 0..1 (plate edges, feature lips, rivet crowns)
//   edge      0..1 across the plate's edge break (1 on the rounded lip)          (appended)
//   gap       1 on the seam floor (no plate above)                              (appended)
//   border    distance from the plate edge to where interior features start  (appended)
//   hatchBand 0..1 band of a HATCH plate between the edge break and the door groove (appended)
//
// Supported extremes: as listed per field; gapDepth >= edgeWidth keeps the
// break above the sealant. Marching: panelsDist is a bound with |grad| <= 1
// except the interior height term (divided by its slope); STEP_SCALE .9.
// Cost: 1 hash per split level per evaluated plate (1 or 2 plates), no noise.

const int PANEL_FLUSH = 0;
const int PANEL_RAISED = 1;
const int PANEL_TRAY = 2;
const int PANEL_HATCH = 3;
const int PANEL_VENT = 4;
const int PANEL_RIBBED = 5;

struct PanelsSpec {
    float cellSize; int maxDepth; float minSize, maxAspect, stopChance, splitJitter, snap, seed;
    float gapWidth, gapDepth, edgeWidth, fillet, cornerRadius;
    float typeWeight[6];
    float raiseHeight, recessBorder, trayDepth, hatchRadius, ventPitch, ventDepth, ribPitch, ribHeight;
    float fastenerPitch, fastenerInset, fastenerRadius, rivetChance;
    float insetMinSize, insetWidth, insetDepth;
    float ventClear, ventAngle, ventMax;
};

PanelsSpec panelsSpec() {
    PanelsSpec s;
    s.cellSize = 1.6;  s.maxDepth = 5;  s.minSize = .16;  s.maxAspect = 3.;
    s.stopChance = .25;  s.splitJitter = .25;  s.snap = .05;  s.seed = 0.;
    s.gapWidth = .003;  s.gapDepth = .004;  s.edgeWidth = .0012;  s.fillet = 1.;  s.cornerRadius = .008;
    s.typeWeight = float[6](3., 2., 1., 1., 1., 1.);
    s.raiseHeight = .0025;  s.recessBorder = .04;  s.trayDepth = .006;  s.hatchRadius = .02;
    s.ventPitch = .016;  s.ventDepth = .014;  s.ribPitch = .045;  s.ribHeight = .0035;
    s.fastenerPitch = .035;  s.fastenerInset = .012;  s.fastenerRadius = .0032;  s.rivetChance = .5;
    s.insetMinSize = .45;  s.insetWidth = .05;  s.insetDepth = .0012;
    s.ventClear = .006;  s.ventAngle = .7;  s.ventMax = .3;
    return s;
}

struct Panels {
    float h, seam, id; int type; vec2 local, size; float fastener, rivet, cavity, wear;
    float edge, gap, border, hatchBand;
};

// Signed distance to a rounded rectangle centred at the origin (negative inside).
float panels_rrect(vec2 c, vec2 halfSize, float r) {
    r = min(r, min(halfSize.x, halfSize.y));
    vec2 q = abs(c) - halfSize + r;
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
}

// k-d breakup of one frame: returns the plate rectangle [lo, hi] in frame
// units and the plate id. Cuts never leave a side below minSize, and a plate
// past maxAspect is always cut across its long side before it may stop.
float panels_split(vec2 f, float frameId, PanelsSpec s, out vec2 lo, out vec2 hi) {
    float minF = s.minSize / s.cellSize, snapF = s.snap / s.cellSize, id = frameId;
    lo = vec2(0); hi = vec2(1);
    for (int i = 0; i < 8; i++) {
        if (i >= s.maxDepth) break;
        vec2 sz = hi - lo;
        if (max(sz.x, sz.y) < 2. * minF) break;
        vec3 rnd = hash32(vec2(id * 263.17 + s.seed, float(i)));
        float aspect = max(sz.x, sz.y) / min(sz.x, sz.y);
        if (i > 0 && rnd.x < s.stopChance && aspect <= s.maxAspect) break;
        // Elongated plates are cut across; otherwise the longer side is likelier to be cut.
        bool cutX = aspect > s.maxAspect ? sz.x > sz.y : rnd.y * (sz.x + sz.y) < sz.x;
        if ((cutX ? sz.x : sz.y) < 2. * minF) cutX = !cutX;
        vec2 m = cutX ? vec2(1, 0) : vec2(0, 1);
        float a = dot(lo, m), len = dot(sz, m);
        float sp = len * (.5 + s.splitJitter * (2. * rnd.z - 1.));
        if (snapF > 0.) sp = floor(sp / snapF + .5) * snapF;
        sp = a + clamp(sp, minF, len - minF);
        bool first = dot(f, m) < sp;
        if (first) hi = mix(hi, vec2(sp), m); else lo = mix(lo, vec2(sp), m);
        id = hash12(vec2(id * 97.13, first ? 1.7 : 4.3));
    }
    return id;
}

int panels_type(float r, PanelsSpec s) {
    float total = 0.;
    for (int i = 0; i < 6; i++) total += s.typeWeight[i];
    r *= total;
    for (int i = 0; i < 5; i++) { r -= s.typeWeight[i]; if (r < 0.) return i; }
    return 5;
}

// Cell (plate + half the gap around it) containing uv: world-space rectangle and id.
void panels_cell(vec2 uv, PanelsSpec s, out vec2 lo, out vec2 hi, out float id) {
    vec2 x = uv / s.cellSize, cell = floor(x), flo, fhi;
    id = panels_split(x - cell, hash12(cell + s.seed * 7.31), s, flo, fhi);
    lo = (cell + flo) * s.cellSize;
    hi = (cell + fhi) * s.cellSize;
}

// Effective layout lengths shared by geometry and masks.
float panels_inset(PanelsSpec s) { return max(s.fastenerInset, s.edgeWidth + 2. * s.fastenerRadius); }
float panels_border(PanelsSpec s) {
    return s.fastenerRadius > 0. ? max(s.recessBorder, panels_inset(s) + 2. * s.fastenerRadius) : s.recessBorder;
}

// Nearest fastener on the ring inset from the plate edge. Each side is
// divided into whole intervals close to fastenerPitch, so corners always hold
// a fastener and rows end symmetrically; the nearest one lies on the nearest
// horizontal or vertical side row, so two snapped candidates are enough.
// Returns offset to the fastener centre.
vec2 panels_fastener(vec2 c, vec2 hs, PanelsSpec s) {
    vec2 L = max(hs - panels_inset(s), vec2(1e-5));
    vec2 stp = 2. * L / max(vec2(1), floor(2. * L / max(s.fastenerPitch, 1e-4) + .5));
    vec2 a = vec2(clamp(-L.x + stp.x * floor((c.x + L.x) / stp.x + .5), -L.x, L.x), c.y < 0. ? -L.y : L.y);
    vec2 b = vec2(c.x < 0. ? -L.x : L.x, clamp(-L.y + stp.y * floor((c.y + L.y) / stp.y + .5), -L.y, L.y));
    vec2 da = c - a, db = c - b;
    return dot(da, da) < dot(db, db) ? da : db;
}

// Plate edge cross-section: w.x = outward distance from the plate outline,
// w.y = height above the plate top; break `r`, blend chamfer -> round.
float panels_edge2(vec2 w, float r, float fillet) {
    float round_ = length(max(w + r, 0.)) + min(max(w.x, w.y) + r, 0.) - r;
    float chamf = max(max(w.x, w.y), (w.x + w.y + r) * .70710678);
    return mix(chamf, round_, sat(fillet));
}

// Max height of anything on the skin (for far-field bounds).
float panelsMaxHeight(PanelsSpec s) {
    float rivet = s.fastenerRadius > 0. ? .45 * s.fastenerRadius : 0.;
    // RAISED plates carry rivets; beads are only pressed into plates at skin level
    return max(max(s.raiseHeight, 0.) + rivet, max(s.ribHeight, 0.)) + 1e-4;
}

// One plate: distance bound at (uv, y) and, when `masks`, the result fields.
// lo/hi: the plate's cell in world units.
float panels_plate(vec2 uv, float y, vec2 lo, vec2 hi, float pid, PanelsSpec s, bool masks, inout Panels r) {
    vec3 rnd = hash32(vec2(pid * 517.3, s.seed));
    int type = panels_type(rnd.x, s);
    vec2 hsCell = .5 * (hi - lo), c = uv - .5 * (lo + hi);
    vec2 hs = max(hsCell - .5 * s.gapWidth, vec2(1e-4));
    bool alongX = hs.x > hs.y;
    float along = alongX ? c.x : c.y, across = alongX ? c.y : c.x;
    float hsAlong = max(hs.x, hs.y), hsAcross = min(hs.x, hs.y);
    float inset = panels_inset(s), border = panels_border(s);
    float rc = min(s.cornerRadius, inset);
    float e = -panels_rrect(c, hs, rc);                                       // > 0 on the plate
    float rb = max(s.edgeWidth, 0.);
    float top = type == PANEL_RAISED ? max(s.raiseHeight, 0.) : 0.;

    // interior height term (gentle slopes only): tray floor, inset step, beads
    float hf = 0., hfSlope = 0., cavity = 0., wear = 0.;
    float ei = -panels_rrect(c, hs - border, type == PANEL_HATCH ? s.hatchRadius : 2. * rc);
    bool roomy = hsAcross > border + .01;                                     // room for an interior feature
    if (type == PANEL_TRAY && s.trayDepth > 0. && roomy) {
        hf = -clamp(ei, 0., s.trayDepth);                                     // 45-degree walls
        hfSlope = 1.;
        cavity = linstep(0., s.trayDepth, ei);
        wear = fallstep(0., .0025, abs(ei));
    } else if (type == PANEL_RIBBED && s.ribHeight > 0. && roomy) {
        // pressed beads: n whole beads centred across the plate, stadium ends
        float span = 2. * (hsAcross - border);
        float n = max(floor(span / max(s.ribPitch, 1e-4)), 1.);
        float k = clamp(floor(across / s.ribPitch + .5 * n), 0., n - 1.);     // nearest bead index
        float w = .3 * s.ribPitch;                                            // bead half-width
        float ax = across - (k - .5 * (n - 1.)) * s.ribPitch;
        float len = max(hsAlong - border - w, 0.);
        float dc = length(vec2(max(abs(along) - len, 0.), ax)) / w;           // capsule distance, bead widths
        float b = sat(1. - dc * dc);
        hf = s.ribHeight * b * b;
        hfSlope = 1.6 * s.ribHeight / w;                                      // max |d/dx h (1 - x^2)^2| = 1.54 h / w
        wear = .45 * b * b * b * b;                                            // bead crest
    } else if (type <= PANEL_RAISED && s.insetDepth > 0. && 2. * hsAcross > s.insetMinSize) {
        float es = -panels_rrect(c, hs - max(s.insetWidth, border), 2. * rc);
        hf = -clamp(es, 0., s.insetDepth);
        hfSlope = 1.;
        wear = .5 * fallstep(0., .002, abs(es));
    }
    float kHF = sqrt(1. + hfSlope * hfSlope);

    // plate solid: extruded rounded outline, edge break, interior heights
    float d = panels_edge2(vec2(-e, y - top - hf), rb, s.fillet) / kHF;

    float hSurf = top + hf;                                                    // for the mask height
    float hatchBand = 0.;
    // subtracted solids
    if (type == PANEL_HATCH) {
        if (s.gapWidth > 0. && s.gapDepth > 0.) {
            float g = abs(ei) - .5 * s.gapWidth;                              // door groove: a seam in miniature
            float slot = max(g, top - s.gapDepth - y);
            d = max(d, -slot);
            if (g < 0.) { hSurf = top - s.gapDepth; cavity = 1.; }
            wear = max(wear, .6 * fallstep(0., .0015, abs(g)));
        }
        hatchBand = sat(e / .0006 - rb / .0006) * sat((-ei - .5 * s.gapWidth - .002) / .0006);
        // Pull recess: a stadium (half-length 14 mm, radius 9 mm) a little in from one end of the door,
        // only on doors big enough to hold it.
        if (hsAcross > border + .032 && hsAlong > border + .08 && s.trayDepth > 0.) {
            float pd = length(vec2(max(abs(across) - .014, 0.), along - (hsAlong - border - .04))) - .009;
            float dp = .75 * s.trayDepth;
            d = max(d, -max(pd, top - dp - y));
            if (pd < 0.) { hSurf = top - dp; cavity = max(cavity, .7); }
            wear = max(wear, .6 * fallstep(0., .0015, abs(pd)));
        }
    } else if (type == PANEL_VENT && s.ventDepth > 0. && roomy) {
        // grille window: inside the border, at most ventMax across, centred on the plate
        float hA = min(hsAlong - border, .5 * s.ventMax), hC = min(hsAcross - border, .5 * s.ventMax);
        float eiV = -panels_rrect(c, alongX ? vec2(hA, hC) : vec2(hC, hA), min(2. * rc,s.ventClear));
        float floorY = top - s.ventDepth;
        float open_ = max(-eiV, floorY - y);                                   // opening solid (removed)
        d = max(d, -open_);
        // slats: whole slats only, centred along the opening with clearance to the end walls
        float lenA = 2. * hA - 2. * max(s.ventClear, 0.);
        float pitch = max(s.ventPitch, 1e-4);
        float n = floor(lenA / pitch);
        float ang = clamp(s.ventAngle, .1, 1.4), ca = cos(ang), sa = sin(ang);
        float hw = min(.55 * pitch, .42 * s.ventDepth / sa);                   // slat half-width
        float th = min(.0006, .2 * hw);                                        // slat half-thickness
        hw = min(hw, (.5*pitch - th*sa)/ca);
        float yMid = top - .5 * s.ventDepth;
        if (n >= 1.) {
            float k0 = floor(along / pitch + .5 * n);
            float acrossLim = hC;                                              // slats span to the side walls
            for (int i = -1; i <= 1; i++) {
                float k = clamp(k0 + float(i), 0., n - 1.);
                vec2 q = vec2(along - (k + .5 - .5 * n) * pitch, y - yMid);
                q = mat2(ca, -sa, sa, ca) * q;                                 // into the slat frame
                vec2 bq = abs(q) - vec2(hw, th);
                float slat2 = length(max(bq, 0.)) + min(max(bq.x, bq.y), 0.);
                float slat = max(slat2, abs(across) - acrossLim);
                d = min(d, slat);
            }
        }
        if (eiV > 0.) { hSurf = floorY; cavity = sat(eiV / .002); }
        wear = max(wear, fallstep(0., .002, abs(eiV)));
    }

    // fasteners in the border band
    float fast = 0.;
    float rivet = step(rnd.y, s.rivetChance);
    float rf = s.fastenerRadius;
    if (rf > 0. && hsAcross > inset + 2. * rf) {
        vec2 o = panels_fastener(c, hs, s);
        float dist = length(o);
        if (rivet > 0.) {
            // universal (domed) head: spherical cap, height .45 rf
            float hd = .45 * rf, Rs = (rf * rf + hd * hd) / (2. * hd);
            float dome = max(length(vec3(o, y - (top + hd - Rs))) - Rs, top - .0004 - y);
            d = min(d, dome);
            if (dist < rf) hSurf = top + sqrt(max(Rs * Rs - dist * dist, 0.)) - (Rs - hd);
            wear = max(wear, sat(1. - 2.5 * dist * dist / (rf * rf)));
        } else {
            // countersunk screw: flush head, hairline countersink ring, cross recess
            float ring = max(abs(dist - rf) - .00025, top - .0004 - y);
            float ang = TAU * hash12(floor((c - o) * 100. + .5) + pid * 13.17);   // per screw, from its centre
            vec2 u = abs(rot2(ang) * o);
            vec2 b1 = u - vec2(.5 * rf, .1 * rf), b2 = u - vec2(.1 * rf, .5 * rf);
            float cr = min(length(max(b1, 0.)) + min(max(b1.x, b1.y), 0.), length(max(b2, 0.)) + min(max(b2.x, b2.y), 0.));
            float recess = max(cr, top - .0009 - y);
            d = max(d, -min(ring, recess));
            if (cr < 0.) hSurf = top - .0009; else if (abs(dist - rf) < .00025) hSurf = top - .0004;
            wear = max(wear, .6 * fallstep(0., .0008, abs(dist - rf)));
        }
        fast = fallstep(.9 * rf, rf, dist);
    }

    // seam floor (sealant)
    // Restrict bedding to the joint. A global plane would fill the vent.
    float joint = panels_rrect(c, hsCell, 0.);
    d = min(d, max(max(joint - .0002, e - .001), y + s.gapDepth));

    if (masks) {
        r.id = pid; r.type = type;
        r.size = 2. * hs;
        r.local = (c + hs) / (2. * hs);
        r.seam = e;
        r.fastener = fast;
        r.rivet = rivet;
        r.cavity = cavity;
        r.border = border;
        r.hatchBand = hatchBand;
        r.gap = fallstep(-.0002, .0002, e);
        // edge break: 0 inside, 1 on the break; the rounded lip is the convex edge that chips
        r.edge = e < 0. ? 0. : fallstep(0., rb + .0006, e);
        r.wear = max(wear, r.edge * (1. - r.gap));
        // height of the surface for masks (edge break profile, then features)
        float he = rb > 0. ? (e < rb ? top - rb + sqrt(max(rb * rb - (rb - e) * (rb - e), 0.)) : hSurf) : hSurf;
        r.h = e < 0. ? -s.gapDepth : he;
    }
    return d;
}

// Height field + masks at uv (no march use: see panelsDist).
Panels panels(vec2 uv, PanelsSpec s) {
    Panels r = Panels(0., 0., 0., 0, vec2(0), vec2(0), 0., 0., 0., 0., 0., 0., 0., 0.);
    vec2 lo, hi; float id;
    panels_cell(uv, s, lo, hi, id);
    panels_plate(uv, 1., lo, hi, id, s, true, r);
    return r;
}

// Distance bound to the plating solid; uv on the skin, y = height above the skin.
float panelsDist(vec2 uv, float y, PanelsSpec s) {
    float hTop = panelsMaxHeight(s);
    if (y > hTop + .02) return y - hTop;
    Panels dummy;
    vec2 lo, hi; float id;
    panels_cell(uv, s, lo, hi, id);
    float d = panels_plate(uv, y, lo, hi, id, s, false, dummy);
    // walls of the own cell: everything not in this cell is at least that far
    vec2 dl = uv - lo, dh = hi - uv;
    float ex = min(dl.x, dh.x), ez = min(dl.y, dh.y);
    bool wx = ex < ez;                                                        // nearest wall is an x wall
    float e1 = min(ex, ez), wA = wx ? hi.x - lo.x : hi.y - lo.y;
    float e2 = min(max(ex, ez), wA - e1);                                     // the other three walls
    float other = max(e1 + .5 * s.gapWidth, y - hTop);
    if (other >= d) return d;
    // the plate across the nearest wall
    vec2 n = wx ? vec2(dl.x < dh.x ? -1. : 1., 0.) : vec2(0., dl.y < dh.y ? -1. : 1.);
    vec2 blo, bhi; float bid;
    panels_cell(uv + n * (e1 + 2e-4 * s.cellSize), s, blo, bhi, bid);
    d = min(d, panels_plate(uv, y, blo, bhi, bid, s, false, dummy));
    // anything else: beyond A's other walls, past the ends of the shared wall, or beyond B
    vec2 t = wx ? vec2(0, 1) : vec2(1, 0);
    float a0 = max(dot(lo, t), dot(blo, t)), a1 = min(dot(hi, t), dot(bhi, t)), ut = dot(uv, t);
    float ends2 = min(length(vec2(e1, ut - a0)), length(vec2(e1, ut - a1)));
    float wB = abs(dot(bhi - blo, n));
    float rest = min(min(e2, ends2), e1 + wB);
    return min(d, max(rest + .5 * s.gapWidth, y - hTop));
}

// Inspection host. Skin coordinates are arc length and axial distance, in metres.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
const float R=.84;
PanelsSpec S;
vec2 origin;
vec2 loCell, hiCell;
float plateId;
vec3 unwrap(vec3 p){
    return vec3(origin+vec2(R*atan(p.x,p.y),p.z),length(p.xy)-R);
}
float field(vec3 p){
    vec3 q=unwrap(p);
    vec2 wall=min(q.xy-loCell,hiCell-q.xy);
    if(min(wall.x,wall.y)<0.){
        panels_cell(q.xy,S,loCell,hiCell,plateId);
        wall=min(q.xy-loCell,hiCell-q.xy);
    }
    Panels dummy;
    float d=panels_plate(q.xy,q.z,loCell,hiCell,plateId,S,false,dummy);
    return min(d,max(q.z-panelsMaxHeight(S),min(wall.x,wall.y)+.5*S.gapWidth));
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec3 shade(vec3 p,vec3 rd,float phase){
    vec3 q=unwrap(p);
    Panels a=panels(q.xy,S);
    vec2 k=vec2(1,-1);
    float eps=.000095;
    vec3 n=normalize(k.xyy*field(p+k.xyy*eps)+k.yyx*field(p+k.yyx*eps)
                    +k.yxy*field(p+k.yxy*eps)+k.xxx*field(p+k.xxx*eps));
    vec3 up=normalize(vec3(p.xy,0));
    vec2 c=(a.local-.5)*a.size;
    vec2 uv=q.xy;
    float dirt=fbm(uv*24.);
    float grain=vnoise(uv*vec2(1800,640));
    float fleck=vnoise(uv*1350.);
    vec2 brush=rot2(.24+.36*a.id)*c;
    float scuff=smoothstep(.79,.94,vnoise(brush*vec2(44.,1690.)));
    scuff+=smoothstep(.82,.95,vnoise((rot2(-.41-.47*a.id)*c)*vec2(53.,2050.)));
    float patina=vnoise(uv*130.);
    float edge=exp(-max(0.,a.seam)*100.);
    float wear=smoothstep(.37,.68,dirt+.24*grain)*a.wear;
    vec3 paint=mix(vec3(.21,.29,.34),vec3(.52,.57,.58),a.id);
    if(a.type==PANEL_RAISED)paint=vec3(.055,.104,.144);
    if(a.type==PANEL_HATCH)paint=mix(vec3(.78,.165,.028),paint,step(0.,panels_rrect(c,.5*a.size-a.border,S.hatchRadius)));
    if(a.type==PANEL_VENT)paint=vec3(.115,.166,.195);
    // Access marking on removable covers, referenced to the pull slot.
    if(a.type==PANEL_HATCH){
        vec2 h=a.size*.5;
        vec2 m=h.x>h.y?c:c.yx;
        m.x-=max(h.x,h.y)-a.border-.04;
        if(min(h.x,h.y)>a.border+.032 && max(h.x,h.y)>a.border+.08){
            float rim=length(vec2(max(abs(m.y)-.014,0.),m.x));
            float ink=fallstep(.001,.0015,abs(rim-.014));
            float bar=abs(m.x+.027+.63*abs(m.y));
            ink=max(ink,fallstep(.0016,.0022,bar)*fallstep(.012,.013,abs(m.y)));
            paint=mix(paint,vec3(.98,.87,.63),ink);
        }
    }
    float top=a.type==PANEL_RAISED?S.raiseHeight:0.;
    float hole=step(q.z,top-.00022)*a.fastener;
    float vent=float(a.type==PANEL_VENT)*a.cavity;
    float seal=a.gap*fallstep(-.0039,-.0036,q.z);
    float ao=(1.-.29*edge)*(1.-.64*seal)*(1.-.73*hole);
    ao*=1.-.78*smoothstep(.0002,.004,top-q.z)*max(a.gap,a.cavity);
    ao*=1.-.7*smoothstep(.009,.014,-q.z)*vent;
    float metal=max(max(a.fastener,wear),vent);
    vec3 base=mix(paint,vec3(.49,.53,.56),metal);
    base=mix(base,vec3(.025,.028,.032),seal);
    vec2 offset=panels_fastener(c,.5*a.size,S);
    float r=length(offset);
    float stain=bell((r-.0034)/.0018);
    float trail=bell(offset.x/.0025)*bell((offset.y-.007)/.009);
    float grime=sat((.39*stain+.24*trail+.78*edge)*(.26+patina)*(.7+dirt));
    base*=.92+.27*(grain-.5)+.44*(dirt-.45)+.17*(fleck-.5);
    base*=1.-grime*vec3(.7,.81,.88);
    base=mix(base,vec3(.52,.54,.55),sat(scuff*(.072+.21*edge))*smoothstep(.0003,.003,a.seam)*(1.-a.fastener)*(1.-a.cavity));
    if(a.type==PANEL_VENT && q.z<-.0129)base*=.075;
    vec2 slope=(noised(uv*19.).yz*.009+noised(uv*225.).yz*.012+noised(uv*880.).yz*.021);
    n=normalize(n+vec3(up.y,-up.x,0)*slope.x+vec3(0,0,slope.y));
    vec3 lamp=vec3(.88*cos(phase),1.6+.22*sin(phase),.48+.4*sin(phase));
    if(uLightMode==2)lamp=vec3(-1.5,1.03,.25);
    if(uLightMode==3)lamp=vec3(.2,1.12,1.7);
    vec3 L=normalize(lamp-p);
    float shadow=1.;
    if(dot(n,L)>0. && dot(up,L)>.02){
        float t=.00032;
        for(int i=0;i<16;i++){
            vec3 b=p+n*.00015+L*t;
            if(length(b.xy)>R+.0045)break;
            float d=field(b);
            shadow=min(shadow,10.*d/t);
            if(shadow<.01)break;
            t+=max(.00016,.9*d);
        }
    }else shadow=0.;
    float key=sat(dot(n,L))*sat(shadow);
    vec3 ref=reflect(rd,n);
    float fres=pow(1.-sat(dot(n,-rd)),5.);
    float rough=.105-.068*metal+.12*dirt+.11*grime+.075*scuff;
    vec3 delta=ref-L;
    float strip=bell(delta.x/(rough+.085))*bell(delta.z/.68)*bell(delta.y/.48);
    vec3 env=vec3(.12,.19,.28)*(.3+.7*sat(ref.y));
    env+=vec3(.7,.83,1.)*bell((ref.x+.78)/(.09+rough))*smoothstep(-.4,.5,ref.y);
    env+=vec3(1.,.89,.72)*strip*key*7.;
    vec3 color=base*(vec3(.075,.103,.14)+vec3(.68,.60,.51)*key)*(1.-.76*metal);
    color+=env*mix(mix(vec3(.055),base,metal),vec3(.95),fres);
    return color*ao+vec3(.003,.004,.006);
}
vec3 sampleHull(vec2 xy,float phase){
    vec3 ro=vec3(.175,R+.38,-.48);
    float lens=1.05;
    if(uCamMode==1){ro=vec3(.085,R+.175,-.19);lens=1.4;}
    vec3 f=normalize(vec3(0,R,0)-ro),right=normalize(cross(vec3(0,1,0),f));
    vec3 rd=normalize(f*lens+right*xy.x+cross(f,right)*xy.y);
    float aa=dot(rd.xy,rd.xy),b=dot(ro.xy,rd.xy);
    float disc=b*b-aa*(dot(ro.xy,ro.xy)-sq(R+panelsMaxHeight(S)));
    vec3 back=vec3(.012,.021,.033)*(.95+.55*xy.y);
    if(disc<=0.)return back;
    float t=(-b-sqrt(disc))/aa;
    loCell=vec2(2);hiCell=vec2(-2);
    for(int i=0;i<210;i++){
        vec3 p=ro+t*rd;
        float d=field(p);
        if(d<.00004)return mix(shade(p,rd,phase),back,smoothstep(1.12,2.7,t));
        t+=.92*d;
        if(t>2.7)break;
    }
    return back;
}
void main(){
    S=panelsSpec();
    S.cellSize=1.;S.stopChance=.09;S.minSize=.15;
    S.typeWeight=float[6](2.,1.,1.,2.,2.,2.);
    origin=vec2(.21,.465);
    float phase=TAU*fract(uTime/3.);
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 shift=rot2(.463648)*(vec2(i%2,i/2)-.5)*.56;
        vec2 xy=(gl_FragCoord.xy+shift-.5*uResolution)/uResolution.y;
        col+=sampleHull(xy,phase)*.25;
    }
    // ACES fit, Krzysztof Narkowicz
    col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(col,vec3(1./2.2)),1);
}
