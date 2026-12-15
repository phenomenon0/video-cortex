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

#define TOOL_STUDY 23
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-16-damgroove
// ============================================================================
// 16 damgroove — incised strokes (ZBrush Dam Standard, a stylus or loop tool
// drawn through leather-hard clay)
// ============================================================================
// Process. A pointed tool is dragged along a path. Hand pressure varies: it
// builds as the tool bites in, sags now and then, and eases off at lift, so
// width AND depth run to zero at both ends (a pointed, tapered tip, not a
// blunt step). Width and depth follow the pressure together (constant wall
// angle). Clay is not removed but shoved aside: it rolls up as a lip along
// both edges, bigger on the side the tool leans away from, with a crumbly
// burr on its crest. The tool's edge leaves fine drag marks running along
// the stroke on the walls and floor, and drags the nearby surface slightly
// toward the cut (pinch).
//
//   section (tool tilted to the right):     lip  burr
//                    .-.                   .-~-.
//   ________________/   \.                /     \_______  pinch: surface
//                        \  V (0) .. U (1)/                sags toward cut
//                         `-.________.-'   rounded bottom, drag marks along
//
// Strokes. Stroke helpers return the distance to the path, the arc-length
// coordinate along it, which side of it the point is on, and the arc length
// at the stroke's end: segments, arcs and Archimedean spirals; damJoin
// chains pieces into one continuous path (pass each piece the arc length
// where it starts). Several strokes are applied in drawing order by folding
// damGroove over a DamGroove that starts from damSurface(d). Each stroke:
//   h = min(h_before, tool) (+) lip - sag
// The tool is a solid (its walls continue above the surface at the rim
// slope), so inside a later stroke's channel every earlier lip and burr is
// sheared away; the later lip is then laid on whatever is there: it slumps
// into earlier grooves (added) and merges with earlier lips it runs onto
// ((+): cubic norm, ~max, so crossing lips do not stack into horns).
//
// v3 changes
//  * Distance field: d is now a bound by itself, (d_base - h) / sqrt(1 + L^2),
//    L = max over strokes so far of the cut slope + max of the lip slope, each
//    computed from the spec (taper and dips included). L is the same at every
//    point (a bound that switched on near a stroke made the field jump), so
//    callers should blend back to d_base outside the incised area (see scene).
//    Recommended STEP_SCALE .95.
//  * `chatter` / `chatterLen` are now drag marks: band-limited striations
//    running ALONG the stroke (spacing chatterLen across it, ~8x longer along
//    it). v2's sine ripple across the floor was a periodic comb of notches.
//  * Section: rounded bottom (V with a rounded tip at cusp 0 .. flat U at 1),
//    profile exponent 1..3 (v2 1..4); the walls continue above the surface
//    as the solid tool, only inside the stroke's reach.
//  * Pressure: width ∝ pressure (v2 width ∝ sqrt(pressure) with a 1/4-power
//    lift: a blunt square end); ends taper linearly to a point.
//  * damJoin: exact polyline distance min(a, b) (v2 smin raised a blob and a
//    crease at every vertex); `fillet` is now only the width of the band over
//    which arc length and side are handed over (no seam at the bisector).
//  * side is +1 LEFT of travel for every helper (v2 arcs/spirals: +1 outside)
//    and is a smooth function beyond the ends of every helper.
//  * damSpiral: perpendicular distance (radial x cos of the pitch angle) and
//    the nearest of three arm candidates (v2 could jump near the centre).
//  * Lip: rolls over the rim from .85 half-widths, steep inner face, crest at
//    .7 lipWidth; burr lumps ~.4 groove widths. Lips of crossing strokes merge.
//  * Result appends base, slope, lipSlope (bookkeeping for the bound).
//  Supported extremes (tested): wall 0..1.5, width x1.5, lip 0..0.6, burr 0..1,
//  chatter 0..0.15, cusp 0..1, tilt -1..1, tapers/dips/pinch 0. Slope L ~3..9.
//
// Spec (amounts: 0 switches the feature off; scales: > 0 required)
//   width      half-width of the cut at full pressure, world units, > 0 required
//   wall       wall slope: depth = wall * half-width (1 = 45 deg; 0 = no cut) (0..1.5)
//   cusp       floor shape: 0 V with a rounded tip .. 1 flat U with steep walls (0..1)
//   tilt       tool lean: shifts lip volume to one side (+ = right of travel) (-1..1)
//   lip        lip height, fraction of local depth (0 = no lips)    (0..0.6)
//   lipWidth   lip width, in half-widths, > 0 required when lip > 0  (.3..1.5)
//   burr       tearing of the lip crest 0..1 (lumps ~.4 groove widths, +-30% height)
//   chatter    drag-mark amplitude, fraction of depth (0 = none)     (0..0.15)
//   chatterLen drag-mark spacing across the stroke, world units, > 0 when chatter > 0
//              (keep >= width / 12; drag-mark slope ~ 3 chatter wall width / chatterLen)
//   pinch      0..1 narrows the floor and sags the surface toward the cut
//   taperIn    arc length over which pressure builds, world units (0 = full at once)
//   taperOut   arc length over which pressure releases, world units (0 = abrupt lift)
//              (keep tapers >= 2 widths)
//   dips       depth of random pressure sags 0..1 (0 = steady hand)
//   dipLen     typical length of a pressure sag, world units, > 0 required when dips > 0
//   seed       variation
// Stroke helpers: segment a != b, arc r > 0 and span > 0, spiral pitch > 0 required
// (and pitch > 2 * reach * width so neighbouring arms' profiles never meet, reach ~2.5);
// damJoin fillet 0 = hard hand-over.
//
// Result (accumulated over the fold)
//   d       distance after cutting: a conservative bound (use with STEP_SCALE <= 1)
//   h       surface offset from the original: < 0 in cuts, > 0 on lips (world)
//   groove  0..1 smooth: how deep below the original surface (1 at >= .6 of the
//           local cut depth); continuous, safe as a material mask
//   lip     0..1 smooth: height of surviving raised clay relative to its stroke's lip
//   along   arc length (world) on the stroke that dominates the point
//   depth   depth of the surface below the original, world units (>= 0)
//   base, slope, lipSlope: bound bookkeeping (base distance, max cut slope, max
//           lip slope of the strokes folded so far)
//
// Cost: stroke helpers are a few ALU ops (spiral one atan + 3 sincos);
// damGroove exits after one compare beyond the reach (~2.4 half-widths),
// otherwise 2 hash11 (pressure), 1 vnoise (drag marks) and, inside the lip
// band only, 1 vnoise for the burr.

// side: +1 left of travel, -1 right; beyond an end it is the sine of the
// angle between the end tangent and the offset, so it turns smoothly through 0.
struct DamStroke { float dist; float along; float side; float len; };

float damGroove_side(vec2 t, vec2 off, float dist) { return (t.x * off.y - t.y * off.x) / max(dist, 1e-6); }

// Straight stroke a -> b whose arc length starts at `along0`.
DamStroke damSegment(vec2 x, vec2 a, vec2 b, float along0) {
    vec2 pa = x - a, ba = b - a;
    float l = length(ba), h = clamp(dot(pa, ba) / (l * l), 0., 1.);
    vec2 off = pa - ba * h;
    float dist = length(off);
    return DamStroke(dist, along0 + h * l, damGroove_side(ba / l, off, dist), along0 + l);
}

// Arc of radius r around c, counter-clockwise from angle a0 through `span`
// radians (TAU: full circle, start and end meeting). Left of travel = inside.
DamStroke damArc(vec2 x, vec2 c, float r, float a0, float span) {
    vec2 q = x - c;
    float t = mod(atan(q.y, q.x) - a0, TAU);
    if (t > span) t = t - span < TAU - t ? span : 0.;               // beyond an end: nearer end point
    float a = a0 + t;
    vec2 e = c + r * vec2(cos(a), sin(a)), off = x - e;
    float dist = length(off);
    return DamStroke(dist, r * t, damGroove_side(vec2(-sin(a), cos(a)), off, dist), r * span);
}

// Archimedean spiral r = r0 + pitch * theta / TAU around c for `turns` turns,
// travelled outward counter-clockwise (left of travel = inward).
DamStroke damSpiral(vec2 x, vec2 c, float r0, float pitch, float turns) {
    vec2 q = x - c;
    float rq = length(q), f = mod(atan(q.y, q.x), TAU) / TAU, k = pitch / TAU;
    float n0 = round((rq - r0) / pitch - f);
    DamStroke best = DamStroke(1e9, 0., 0., r0 * TAU * turns + pitch * TAU * turns * turns / 2.);
    for (int j = -1; j <= 1; j++) {
        float u = n0 + float(j) + f, uc = clamp(u, 0., turns), th = TAU * uc;
        float rs = r0 + k * th;
        vec2 dir = vec2(cos(th), sin(th)), e = c + rs * dir, off = x - e;
        float dist = length(off);
        // on the arm x lies radially from e: the normal distance is that times cos(pitch angle)
        if (u == uc) dist *= rs / sqrt(rs * rs + k * k);
        if (dist < best.dist) {
            vec2 tng = normalize(k * dir + rs * vec2(-dir.y, dir.x));
            best.dist = dist;
            best.along = r0 * th + k * th * th * .5;
            best.side = damGroove_side(tng, off, length(off));
        }
    }
    return best;
}

// Path chaining: exact distance to the union; arc length and side are handed
// over across a band `fillet` wide around the line where both are equally
// near (on the inside of a corner the two disagree on arc length by ~2 dist
// cot(angle/2); beyond their ends on side), so nothing that depends on them
// seams along the bisector. Where a closed path meets its own start the arc
// lengths differ by ~len: there the nearer piece keeps its own (tapered ends).
DamStroke damJoin(DamStroke a, DamStroke b, float fillet) {
    DamStroke r = b;
    if (a.dist < b.dist) r = a;
    float t = fillet > 0. ? smoothstep(-1., 1., (b.dist - a.dist) / fillet) : step(a.dist, b.dist);   // 1: a, 0: b
    if (abs(a.along - b.along) < .5 * max(a.len, b.len)) r.along = mix(b.along, a.along, t);
    r.side = mix(b.side, a.side, t);
    r.dist = min(a.dist, b.dist);
    r.len = max(a.len, b.len);
    return r;
}

struct DamGrooveSpec {
    float width;
    float wall;
    float cusp;
    float tilt;
    float lip;
    float lipWidth;
    float burr;
    float chatter;
    float chatterLen;
    float pinch;
    float taperIn;
    float taperOut;
    float dips;
    float dipLen;
    float seed;
};

DamGrooveSpec damGrooveSpec() {
    DamGrooveSpec s;
    s.width = .03;
    s.wall = .8;
    s.cusp = .3;
    s.tilt = .25;
    s.lip = .18;
    s.lipWidth = .5;
    s.burr = .5;
    s.chatter = .06;
    s.chatterLen = .003;
    s.pinch = .25;
    s.taperIn = .1;
    s.taperOut = .22;
    s.dips = .3;
    s.dipLen = .25;
    s.seed = 0.;
    return s;
}

struct DamGroove { float d; float h; float groove; float lip; float along; float depth;
                   float base; float slope; float lipSlope; };

DamGroove damSurface(float d) { return DamGroove(d, 0., 0., 0., 0., 0., d, 0., 0.); }

const float DAM_SAG_R = 2.4;                    // pinch sag radius, half-widths
const float DAM_LEAN = .35;                     // wall-width change per unit tilt
const float DAM_LIP0 = .85;                     // lip starts rolling over the rim here (half-widths)
const float DAM_BURR_FREQ = 1.2;                // burr lumps per half-width: band limit
const float DAM_LIP_PEAK = .35;                 // crest position in the lip band (0..1): steep inner face
const float DAM_BURR_AMP = .6;                  // crest height swing at burr = 1 (x tear in +-.5)
const float DAM_DRAG_STRETCH = 8.;              // drag marks: length / spacing

// Hand pressure 0..1 at arc length s: bite in, sags, release; linear at the tips.
float damGroove_pressure(float s, float len, DamGrooveSpec g) {
    float tin = g.taperIn > 0. ? sat(s / g.taperIn) : 1.;
    float tout = g.taperOut > 0. ? sat((len - s) / g.taperOut) : 1.;
    float p = tin * (2. - tin) * tout * (2. - tout);
    if (g.dips <= 0.) return p;
    float u = s / g.dipLen + g.seed * 7.3, i = floor(u), f = fract(u);
    float sag = mix(hash11(i), hash11(i + 1.), f * f * (3. - 2. * f));
    return p * max(1. - g.dips * sag * sag, 0.);
}

// Compact quartic bump on [0, 2], peak 1 at 1, zero slope at both ends.
float damGroove_bump(float u) {
    float b = max(u * (2. - u), 0.);
    return b * b;
}

// Farthest reach of lip, sag or rising tool wall, in half-widths at full pressure.
float damGroove_reach(DamGrooveSpec s) {
    return (1. + DAM_LEAN * abs(s.tilt)) * max(s.lip > 0. ? DAM_LIP0 + 2. * s.lipWidth : 1.4, s.pinch > 0. ? DAM_SAG_R : 1.4);
}

DamGroove damGroove(DamGroove g, DamStroke k, DamGrooveSpec s) {
    // Slope bound, from the spec alone so it is the same everywhere (a bound that
    // switched on near a stroke would make the field jump at the switch):
    // L = steepest cut of any stroke + steepest lip of any stroke laid over it.
    float lean0 = 1. - DAM_LEAN * abs(s.tilt);
    float n = mix(1., 3., s.cusp), bR = mix(.35, .08, s.cusp);
    float rim = 1. / (sqrt(1. + bR * bR) * (sqrt(1. + bR * bR) - bR));          // d(rounded x)/dx at the rim
    float dwds = 2. / max(min(s.taperIn > 0. ? s.taperIn : 1e9, s.taperOut > 0. ? s.taperOut : 1e9), 1e-6);
    if (s.dips > 0.) dwds = max(dwds, 3. * s.dips / s.dipLen);
    dwds *= s.width;
    float lipMax = s.lip * s.wall * s.width * (1. + abs(s.tilt)) * (1. + .5 * DAM_BURR_AMP * s.burr);
    float Ltool = n * rim * s.wall * (1. + .2 * s.pinch) / lean0 * sqrt(1. + dwds * dwds);
    float Ldrag = s.chatter > 0. ? 3. * s.chatter * s.wall * s.width / s.chatterLen : 0.;
    float Lsag = .25 * s.pinch * s.wall * 1.54 / (DAM_SAG_R * lean0);
    float Llip = s.lip > 0. ? 1.54 * lipMax / (2. * DAM_LIP_PEAK * s.lipWidth * s.width * lean0) * (1. + dwds) : 0.;
    DamGroove r = g;
    r.slope = max(g.slope, Ltool + Ldrag + Lsag);
    r.lipSlope = max(g.lipSlope, Llip);
    float L = r.slope + r.lipSlope;
    r.d = (g.base - g.h) / sqrt(1. + L * L);

    float reach = damGroove_reach(s) * s.width;
    if (k.dist > reach || s.wall <= 0.) return r;                 // beyond every profile: seamless exit
    float w = s.width * damGroove_pressure(k.along, k.len, s);
    float depth = s.wall * w;
    if (depth <= 0.) return r;                                    // tip of the stroke: nothing cut here

    // tool: the leaning side cuts a wider, shallower wall; pinch narrows the floor
    float lean = 1. - DAM_LEAN * s.tilt * k.side;
    float x = k.dist / (w * lean);
    float xe = x * (1. + s.pinch * exp(-x * x));
    float xr = (sqrt(xe * xe + bR * bR) - bR) / (sqrt(1. + bR * bR) - bR); // rounded bottom, 1 at the rim
    float prof = xr < 1. ? pow(xr, n) - 1. : n * (xr - 1.);           // walls go on up as the solid tool
    if (s.chatter > 0.) {
        // drag marks: striations along the stroke, strongest on the floor and lower walls
        vec2 dm = vec2(k.dist * k.side / s.chatterLen, k.along / (DAM_DRAG_STRETCH * s.chatterLen) + s.seed * 5.1);
        prof -= 2. * s.chatter * (1. - .6 * xr * xr) * sat(1.4 - xr) * (vnoise(dm) - .5);
    }
    float tool = depth * prof;
    // the tool shears through whatever is there, earlier lips included; toward the reach
    // its body is lifted clear of everything (so the cut ends inside the reach)
    float q = smoothstep(.5, 1., k.dist / reach);
    tool += q * max(g.h - tool, 0.);
    float h = min(g.h, tool);
    float cut = sat((g.h - tool) / max(.3 * depth, 1e-6));

    // displaced clay rolled over the rim; its crest torn into lumps no smaller
    // than about one groove width (band-limited for the marcher and the normal)
    float lipH = 0.;
    if (s.lip > 0.) {
        float v = (x - DAM_LIP0) / (2. * s.lipWidth);                 // 0..1 across the lip band
        float crest = damGroove_bump(v < DAM_LIP_PEAK ? v / DAM_LIP_PEAK : 1. + (v - DAM_LIP_PEAK) / (1. - DAM_LIP_PEAK));
        lipH = s.lip * depth * (1. + s.tilt * k.side) * crest;
        if (lipH > 0. && s.burr > 0.) {
            float tear = vnoise(vec2(k.along, k.dist * k.side) * DAM_BURR_FREQ / s.width + s.seed * 13.) - .5;
            lipH *= 1. + DAM_BURR_AMP * s.burr * tear * crest;
        }
    }
    float sag = s.pinch * .25 * depth * damGroove_bump(1. + x / DAM_SAG_R);
    // the new lip rides on the cut surface: it slumps into earlier grooves (adds), and
    // where it runs onto an earlier lip the two ridges merge (cubic norm: ~max, not a
    // stacked horn); |grad| stays <= sum of the two slopes
    float up = max(h, 0.);
    lipH = max(lipH, 0.);
    float merged = up > 0. ? pow(up * up * up + lipH * lipH * lipH, 1. / 3.) : lipH;
    h = min(h, 0.) + merged - sag;

    r.h = h;
    r.d = (g.base - h) / sqrt(1. + L * L);
    r.depth = max(-h, 0.);
    float own = sat(-tool / max(.6 * depth, 1e-6));                 // this cut's floor/walls
    r.groove = max(g.groove * (1. - cut), cut * own);
    r.lip = max(g.lip * (1. - cut), s.lip > 0. ? sat(lipH / (s.lip * depth)) : 0.);
    r.along = cut > .5 ? k.along : g.along;
    return r;
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-21-edge-finish
// 21 · Selected edge finish — a machined chamfer or a tangent-radius fillet.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// Input a,b: signed distances to outward supporting planes (negative in stock).
// cosAngle is the dot product of the unit outward normals. The intersection is
// max(a,b). width is a setback measured ALONG each face for a chamfer, or the
// tool radius for a fillet. roundness=0/1 gives the two exact profiles.
// Parallel or opposed planes do not define an edge. Leave them sharp.
// To apply only to a selected pair, intersect the returned field with the
// remaining stock constraints. Supply locally valid face planes, not a pair
// of unsigned distances to features. Constant-radius straight edges only.
float edgeFinishPair(float a, float b, float cosAngle, float width, float roundness) {
    float sharp = max(a, b);
    if (width <= 0. || abs(cosAngle) >= .9999) return sharp;
    float gram = 1. - cosAngle * cosAngle;
    float chamfer = max(sharp, (a + b + width * sqrt(gram)) / sqrt(2. + 2. * cosAngle));

    // The circle centre lies one radius inside each plane. Only the circular
    // arc between the two plane normals belongs to the machined surface.
    vec2 v = vec2(a, b) + width;
    vec2 weights = (v - cosAngle * v.yx) / gram;
    float fillet = sharp;
    if (min(weights.x, weights.y) > 0.) fillet = sqrt(max(dot(v, weights), 0.)) - width;
    return mix(chamfer, fillet, clamp(roundness, 0., 1.));
}

// Inside corner of a union (sharp field min(a,b)); the fillet adds stock.
float edgeFinishInside(float a, float b, float cosAngle, float width, float roundness) {
    return -edgeFinishPair(-a, -b, cosAngle, width, roundness);
}

// Three mutually perpendicular outward planes meeting at one corner. A round
// corner is an octant tangent to three cylindrical edges. A chamfer is the
// intersection of three equal-setback bevel planes (a pointed, mitred join).
float edgeFinishCorner(vec3 face, float width, float roundness) {
    float sharp = max(face.x, max(face.y, face.z));
    if (width <= 0.) return sharp;
    vec3 q = face + width;
    float fillet = length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - width;
    float pairs = max(face.x + face.y, max(face.y + face.z, face.z + face.x));
    float chamfer = max(sharp, (pairs + width) * .7071067812);
    return mix(chamfer, fillet, clamp(roundness, 0., 1.));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-22-local-scrape
// 22 · Local planar scrape — a finite flat-ended tool with a rounded rim.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// toolPoint is in an orthonormal tool frame. XY lies in the finished plane;
// +Z points out of the stock. radius is the outer footprint; the exactly
// planar land extends to radius - shoulder. reach limits the tool on +Z:
// an overhanging wall beyond reach survives. Place the plane at the desired
// depth. Pass the previous stock field to compose another stroke.
// Returns intersection(stock, complement(tool)), a 1-Lipschitz field when
// stock is 1-Lipschitz. A positive shoulder rounds both ends of the tool.
float localScrape(float stock, vec3 toolPoint, float radius, float reach, float shoulder) {
    if (radius <= 0. || reach <= 0.) return stock;
    float r = clamp(shoulder, 0., min(radius, .5 * reach));
    vec2 q = vec2(length(toolPoint.xy) - radius, abs(toolPoint.z - .5 * reach) - .5 * reach) + r;
    float tool = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
    return max(stock, -tool);
}

// Translate the same cutter along its local X axis. halfTravel measures the
// distance from the stroke centre to each cap centre. Its swept planar land
// has straight sides, two round ends, and the same bounded axial reach.
float localScrapeStroke(float stock, vec3 toolPoint, float halfTravel, float radius, float reach,
                        float shoulder) {
    float travel = max(halfTravel, 0.);
    toolPoint.x -= clamp(toolPoint.x, -travel, travel);
    return localScrape(stock, toolPoint, radius, reach, shoulder);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-23-profile-engrave
// 23 · Profiled engraving — cutter sweep along an explicit centreline.
// radial is the nonnegative closest distance in the surface chart, including
// round end caps. damSegment, damArc and damJoin (study 16) supply it as
// DamStroke.dist. At crossings, take the closest path for one setting or
// apply successive cuts for independent settings. z is signed height from
// the original face (+out). depth sets the floor below that face.
// V: halfAngle in radians from cutter axis. Half-width = depth*tan(angle).
// Ball: radius is the nose radius, with a cylindrical shank above the nose.
// Flat: radius is the bit radius. Constant settings in a Euclidean chart
// give conservative distance fields. For curved charts bound their stretch.
const int ENGRAVE_V = 0, ENGRAVE_BALL = 1, ENGRAVE_FLAT = 2;
float profileEngrave(float stock, float radial, float z, float depth, int profile, float radius,
                     float halfAngle) {
    if (depth <= 0.) return stock;
    float r = max(radial, 0.);
    float h = z + depth;
    float cutter;
    if (profile == ENGRAVE_V) {
        if (halfAngle <= 0. || halfAngle >= 1.5707963) return stock;
        cutter = r * cos(halfAngle) - h * sin(halfAngle);
    } else {
        if (radius <= 0.) return stock;
        if (profile == ENGRAVE_BALL)
            cutter = length(vec2(r, min(h - radius, 0.))) - radius;
        else
            cutter = max(r - radius, -h);
    }
    return max(stock, -cutter);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-24-outline-stamp
// 24 · Emboss / deboss a closed signed outline on a selected face.
// outline < 0 inside ink. Positive islands within ink stay open (counters).
// face is normal height from the support surface. Supply an oriented chart
// covering the chosen face only. amount is signed: raised > 0, pressed < 0.
// draft is inward run per unit rise. shoulder blends cap into wall; it is
// limited by feature height. backing is available thickness before the back
// face, less any required residual wall. It limits a deboss, and also limits
// overlap of raised work with the base. All lengths are in model units.
// On curved faces the chart must remain one-to-one throughout the relief.
float outlineStamp(float stock, float outline, float face, float amount, float draft, float shoulder,
                   float backing) {
    if (amount == 0. || backing <= 0.) return stock;
    float height = amount > 0. ? amount : min(-amount, backing);
    float axial = amount > 0. ? face : -face;
    float taper = max(draft, 0.);
    float wall = (outline + taper * max(axial, 0.)) / sqrt(1. + taper * taper);
    float cap = axial - height;
    float r = clamp(shoulder, 0., height);
    float body = max(wall, cap);
    if (r > 0.) {
        float t = max(1. - abs(wall - cap) / r, 0.);
        body += .25 * r * t * t;
    }
    // For an emboss, root the die below the support. For a deboss the tool
    // opens through the front surface, so no cap there can leave a membrane.
    if (amount > 0.) return min(stock, max(body, -axial - min(backing, height)));
    return max(stock, -body);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-25-stepped-pocket
// 25 · Pocket and rebate — two nesting cutter footprints on one face.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// Rounded-rectangle outline for a pocket machined with a round end mill.
// b gives OUTER half-sizes. Radius 0 yields a square design corner.
float pocketRectangle(vec2 p, vec2 b, float radius) {
    float r = clamp(radius, 0., max(min(b.x, b.y), 0.));
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
}
// outline < 0 in the outer pocket. z = 0 on the uncut face, +out.
// firstDepth controls the ledge, floorDepth the final floor (total depth).
// ledge is the inward offset to the deep pocket. Narrow regions of the
// outline naturally lose the deep tier. Pass a depth <= stock thickness
// minus the desired back wall for a blind cut. Constant offsets/levels
// preserve a conservative step bound in an orthonormal surface chart.
float steppedPocket(float stock, float outline, float z, float firstDepth, float floorDepth,
                    float ledge) {
    float cutter = 1e20;
    if (firstDepth > 0.) cutter = max(outline, -z - firstDepth);
    if (floorDepth > 0.) cutter = min(cutter, max(outline + max(ledge, 0.), -z - floorDepth));
    if (max(firstDepth, floorDepth) <= 0.) return stock;
    return max(stock, -cutter);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-26-fitted-inlay
// 26 · Inlay — two independently queryable solids from one closed outline.
// z is signed distance above a selected face, outline < 0 in the design.
// bedDepth locates the seat; top is the insert height relative to the
// uncut face (negative/recessed, zero/flush, positive/proud). clearance
// is the PER-SIDE fit allowance. Positive islands in the design are holes.
// For an assembly use d and material (0 host, 1 insert). For an exploded
// view or separate fabrication evaluate host and insert independently.
// Seat strictly within the stock and restrict the chart to the working face.
struct FittedInlay {
    float d;
    float host;
    float insert;
    int material;
};
FittedInlay fittedInlay(float stock, float outline, float z, float bedDepth, float top,
                        float clearance) {
    if (bedDepth <= 0.) return FittedInlay(stock, stock, 1e20, 0);
    float cavity = max(outline, -z - bedDepth);
    float host = max(stock, -cavity);
    if (top <= -bedDepth) return FittedInlay(host, host, 1e20, 0);
    float side = outline + max(clearance, 0.);
    float insert = max(side, max(z - top, -z - bedDepth));
    // The shared bottom (and zero-clearance side) is an internal interface.
    // Construct the exterior by trimming stock only in the actual void,
    // then union the protruding portion. min(host,insert) alone leaves a
    // spurious zero sheet where both solids meet.
    float voidField = max(cavity, min(top - z, -side));
    if (clearance <= 0.) voidField = max(cavity, top - z);
    float exterior = min(max(stock, -voidField), insert);
    int material = (side <= 0. && z >= -bedDepth && z <= max(0., top) + 1e-5) ? 1 : 0;
    if (insert < host) material = 1;
    return FittedInlay(exterior, host, insert, material);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-27-pinch-crease
// 27 · Pinch / crease — inverse surface warp plus a signed relief profile.
// x is signed transverse distance to a stroke. width is the HALF footprint.
// draw pulls existing surface detail towards the centre, in world units;
// ridge is crest height (negative for a crease). envelope [0,1] tapers
// the stroke along its length. sharpness blends a smooth and a pointed peak.
// Sample the ORIGINAL surface at x + sourceShift, then add height. Apply the
// same shift to grain/paint for visible compression. The warp is monotone
// for the clamped draw range. Both relief profiles integrate to zero across
// the strip so material raised at the centre has matching displaced shoulders.
// h(x) defines a height field, not a distance; bound slopes before marching.
struct PinchCrease {
    float sourceShift;
    float height;
};
PinchCrease pinchCrease(float x, float width, float draw, float ridge, float envelope, float sharpness) {
    if (width <= 0. || abs(x) >= width) return PinchCrease(0., 0.);
    float u = x / width, v = abs(u);
    float e = clamp(envelope, 0., 1.);
    float a = 1. - u * u, b = 1. - v;
    float shift = clamp(draw, 0., width) * e * u * a * a * a;
    float broad = a * a * (1. - 7. * u * u);
    float pointed = b * b * (1. - 4. * v);
    return PinchCrease(shift, ridge * e * mix(broad, pointed, clamp(sharpness, 0., 1.)));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-28-scallop-gouge
// 28 · Directional spoon gouge — a round nose enters stock, bites, then lifts.
// a,b are the ends of one straight stroke in a tangent-plane chart. Separate
// entry and exit lengths place the deepest part forward or aft. depth is
// limited to one nose radius (a shallow U cut, no undercut). The two ramps
// share the length proportionally if their nominal lengths overlap.
// Return a conservative cut field for constant chart scale 1. A C2 ramp has
// peak slope 1.875; dividing by 1 + max depth slope bounds the varying tool
// field. Combine passes with max(stock,-cutter), so overlapping cuts remove
// stock once. Rounded end caps are used when either ramp length is zero.
float scallopGouge(float stock, vec2 uv, float z, vec2 a, vec2 b, float radius, float depth, float entry,
                   float exitRun) {
    vec2 delta = b - a;
    float span = length(delta);
    if (span <= 1e-7 || radius <= 0. || depth <= 0.) return stock;
    vec2 ramps = max(vec2(entry, exitRun), 0.);
    ramps *= min(1., span / max(ramps.x + ramps.y, 1e-8));
    float t = clamp(dot(uv - a, delta / span), 0., span);
    float phase = 1.;
    if (ramps.x > 0.) phase = min(phase, t / ramps.x);
    if (ramps.y > 0.) phase = min(phase, (span - t) / ramps.y);
    float relief = min(depth, radius);
    float bite = relief * phase * phase * phase * (10. + phase * (-15. + 6. * phase));
    vec2 across = uv - (a + delta * (t / span));
    float cut = length(vec3(across, min(z - radius + bite, 0.))) - radius;
    float slope = 0.;
    if (ramps.x > 0.) slope = 1.875 * relief / ramps.x;
    if (ramps.y > 0.) slope = max(slope, 1.875 * relief / ramps.y);
    return max(stock, -cut / (1. + slope));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-examples-tool-studies
// Assembly and render controls are in sculpt/TOOLS.md.
// This fragment-stage example uses the common library's noise for finishes.
uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
out vec4 fragColor;
float toolStroke(vec2 p, vec2 a, vec2 b) {
    return damSegment(p, a, b, 0.).dist;
}
float letterPath(vec2 uv) {
    float d = toolStroke(uv, vec2(-.26, -.5), vec2(-.26, .49));
    d = min(d, toolStroke(uv, vec2(-.26, .49), vec2(.005, .49)));
    d = min(d, damArc(uv, vec2(.005, .265), .225, -.5 * PI, PI).dist);
    d = min(d, toolStroke(uv, vec2(-.26, .04), vec2(.005, .04)));
    return min(d, toolStroke(uv, vec2(-.16, .04), vec2(.29, -.5)));
}
uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;
float phase;
float perimeter(vec2 uv){
    vec2 q=abs(uv-vec2(0,.08))-vec2(1.385,.745);
    return length(max(q,0.))+min(0.,max(q.x,q.y))-.115;
}
float plate(vec3 p){
    float side=perimeter(p.xz), z=p.y-.22;
    float d=smax(side,abs(p.y)-.22,.009);
    d=smax(d,(side+abs(p.y)-.172)*.707107,.012);
    if(uView==2)d=max(d,-.265-p.z);
    if(z<-.115 || d>.12)return d;
    // One pitch per cutter. The gap between lanes exceeds both cutter radii.
    float lane=clamp(floor(p.x/.94+.5),-1.,1.);
    vec2 q=vec2(p.x-.94*lane,-p.z);
    float path=min(letterPath(q),length(vec2(q.x,max(q.y+.78,0.))));
    float cut=profileEngrave(-1.,path,z,.10,int(lane+1.),lane==0.?.079:.063,.61);
    vec2 b=abs(p.xz)-vec2(1.302,.548);
    float rule=abs(length(max(b,0.))+min(0.,max(b.x,b.y))-.099);
    cut=profileEngrave(cut,rule,z,.010,ENGRAVE_V,.01,.76);
    return smax(d,cut,.005);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.000035;
    return normalize(k.xyy*plate(p+k.xyy*e)+k.yyx*plate(p+k.yyx*e)
        +k.yxy*plate(p+k.yxy*e)+k.xxx*plate(p+k.xxx*e));
}
float visibility(vec3 p,vec3 l){
    float t=.004, v=1.;
    for(int i=0;i<38;i++){
        if(p.y+t*l.y>.65)break;
        float h=plate(p+t*l);
        v=min(v,5.*h/t);
        if(v<.01)break;
        t+=max(.003,h*.88);
    }
    return sat(v);
}
float gauss(float x){return exp(-x*x);}
vec3 booth(vec3 r,float grain){
    float a=gauss((r.x+.53)/(.31+grain))*gauss((r.z+.37)/.85);
    float b=gauss((r.x-.69)/(.14+grain))*gauss((r.z+.23)/.75);
    float c=gauss((r.z-.51)/(.095+grain));
    float horizon=smoothstep(-.38,.32,r.y);
    return vec3(.055,.044,.034)+vec3(.14,.17,.21)*horizon+
      (vec3(1.5,1.43,1.29)*a+vec3(.88,1.06,1.3)*b+vec3(.8,.71,.5)*c)*(.35+.65*horizon)
      +vec3(.5,.63,.86)*gauss((r.x-.22)/.35)*gauss((r.y+.6)/.12);
}
// Narkowicz filmic fit, see THIRD_PARTY_NOTICES.md.
vec3 film(vec3 c){
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(clamp(c,0.,1.),vec3(1./2.2));
}
vec3 samplePlate(vec2 uv){
    bool close=uCamMode==1||uView==3;
    float angle=.24+.245*sin(phase-1.8);
    float elev=.81+.15*cos(phase-2.4);
    if(uView==1)elev=.24+.07*cos(phase);
    if(uView==2){angle=3.14+.21*sin(phase);elev=.49;}
    vec3 eye=vec3(sin(angle)*cos(elev),sin(elev),cos(angle)*cos(elev));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 center=vec3(0,.015,.08);
    if(uView==2)center.z=.32;
    if(close)center=vec3(0,.20,.11);
    float span=(close?.66:1.49)*max(1.,1.3333*uResolution.y/uResolution.x);
    vec3 ro=center+span*(right*uv.x+up*uv.y)+eye*5.;
    float t=(ro.y-.22)/eye.y, floorT=(ro.y+.22)/eye.y;
    bool hit=false;
    for(int i=0;i<180;i++){
        if(t>=floorT)break;
        float h=plate(ro-eye*t);
        if(h<.000085){hit=true;break;}
        t+=h*.91;
    }
    vec3 p=ro-eye*(hit?t:floorT);
    vec3 n=hit?normalAt(p):vec3(0,1,0);
    float az=uLightAzimuth+.52*sin(phase+.4);
    vec3 key=normalize(vec3(-.85,1.,-.55));
    if(uLightMode==2)key=normalize(vec3(-1,.21,.13));
    if(uLightMode==3)key=normalize(vec3(.2,.48,-1));
    key.xz=rot2(az)*key.xz;
    float vis=visibility(p+n*.001,key);
    if(!hit){
        float gap=max(0.,perimeter(p.xz));
        if(uView==2)gap=max(gap,-p.z-.265);
        float pool=gauss(length(p.xz+vec2(1,.6))*.38);
        float grain=.64+.43*fbm(p.xz*9.)+.26*vnoise(p.xz*195.);
        return film(vec3(.041,.061,.077)*grain*(.39+.76*pool)*(.24+.76*vis)*(.34+.66*smoothstep(0.,.34,gap)));
    }
    float side=perimeter(p.xz);
    float inner=smoothstep(.048,.058,-side)*smoothstep(.0001,.004,.22-p.y);
    if(uView==2 && p.z<-.264)inner=0.;
    float edge=4.*abs(n.y)*(1.-abs(n.y));
    vec2 st=vec2(p.x+.27*p.z,p.z+1.23*p.y);
    float stain=fbm(st*5.);
    float pit=vnoise(st*225.)-.5;
    float brush=vnoise(vec2(p.x*12.,st.y*224.))-.5;
    float fine=vnoise(vec2(p.x*24.,st.y*382.))-.5;
    vec3 slope=vec3(pit*.021,.012*fine,.077*brush+.038*fine)*(1.-inner);
    vec3 ns=normalize(n+slope-n*dot(n,slope));
    vec3 r=reflect(-eye,ns);
    float openSky=1.;
    if(inner>.0){
        for(int j=1;j<=4;j++){
            float s=.015*float(j*j);
            openSky=min(openSky,sat(plate(p+n*.003+r*s)/(.24*s)));
        }
    }
    r=normalize(r+.43*p);
    r.xz=rot2(-az)*r.xz;
    vec3 env=booth(r,.105*(1.-max(inner,edge)));
    float ao=1.;
    for(int j=1;j<=4;j++){
        float s=.012*float(j*j);
        ao-=.17*sat(1.-plate(p+n*s)/s);
    }
    float light=max(dot(key,ns),0.)*vis;
    vec3 brass=mix(vec3(.64,.352,.149),vec3(.92,.59,.268),inner);
    float patina=smoothstep(.48,.78,stain+.085*pit);
    brass*=1.-.26*patina*(1.-inner);
    vec3 spec=mix(brass,vec3(1),pow(1.-sat(dot(ns,eye)),5.));
    vec3 col=spec*env*(.23+.77*openSky)*(.64+.36*vis)*ao*ao+
        brass*(.025+.102*light)*ao;
    col*=1.+(.32*brush+.1*fine+.09*pit)*(1.-.7*inner)+.34*edge;
    // Intermittent handling marks across the brushed face.
    vec2 uvA=rot2(.37)*st,uvB=rot2(-.84)*st;
    float scuff=smoothstep(.79,.97,vnoise(uvA*vec2(3.,310.)))
               +smoothstep(.82,.95,vnoise(uvB*vec2(6.,235.)));
    col*=1.+.128*scuff*(1.-inner);
    col*=1.-.36*(1.-abs(n.y))*(1.-inner);
    return film(col*.72);
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 d=vec2(.51,-.38)/uResolution.y;
    fragColor=vec4(.5*(samplePlate(uv+d)+samplePlate(uv-d)),1);
}
