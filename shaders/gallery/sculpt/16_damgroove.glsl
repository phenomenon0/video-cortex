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

// Leather-hard red earthenware. Orthographic relief study.
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;
const float top=.166;
float radius(vec2 p){
    return length(p)+.009*(vnoise(p*4.)-.5)+.003*(vnoise(p*32.)-.5);
}
DamGroove relief(vec2 p){
    DamGroove g=damSurface(0.);
    DamGrooveSpec s=damGrooveSpec();
    // Slight hand drift on the scribed layout, shared by all tool passes.
    p+=fallstep(.898,.943,length(p))*(.009*(vec2(vnoise(p*7.),vnoise(p*7.+37.))-.5)
       +.0018*(vec2(vnoise(p*43.),vnoise(p*43.+37.))-.5));
    float r=length(p);
    if(r>.816){
        s.width=.021;s.lip=.39;s.wall=.76;s.dips=.14;
        return damGroove(g,damArc(p,vec2(0),.893,-1.12,TAU),s);
    }
    if(r>.418){
        // Reflect a single flank into the nine points, retaining continuous travel.
        float unit=PI/9.;
        float a=mod(atan(p.y,p.x)-.15+unit,2.*unit)-unit;
        vec2 q=r*vec2(cos(a),abs(sin(a)));
        DamStroke k=damSegment(q,vec2(.745,0),.518*vec2(cos(unit),sin(unit)),0.);
        float index=floor((atan(p.y,p.x)-.15+unit)/(2.*unit));
        k.along=mod(index*2.*k.len+sign(a)*k.along,18.*k.len);
        k.len*=18.;
        s.width=.018;s.lip=.41;s.taperIn=.058;s.taperOut=.090;s.seed=8.;
        g=damGroove(g,k,s);
    }
    if(r<.48){
        s=damGrooveSpec();s.width=.024;s.wall=.79;s.lip=.43;s.burr=.94;
        s.tilt=-.31;s.seed=2.;s.dips=.21;s.chatterLen=.004;
        g=damGroove(g,damSpiral(rot2(2.18)*p,vec2(0),.066,.130,2.833),s);
    }
    vec2 d=rot2(.69)*p;
    s=damGrooveSpec();s.width=.021;s.taperIn=.18;s.taperOut=.21;s.lip=.37;
    s.seed=4.;s.wall=.77;s.cusp=.06;
    g=damGroove(g,damSegment(d,vec2(-.791,-.007),vec2(.796,-.007),0.),s);
    s.width=.014;s.taperIn=.108;s.taperOut=.143;s.seed=3.;
    return damGroove(g,damSegment(d,vec2(.452,-.117),vec2(.452,.163),0.),s);
}
float surface(vec2 p){
    float rad=length(p);
    float wheel=vnoise(vec2(rad*94.,vnoise(p*3.)));
    return top+relief(p).h+fallstep(.92,.949,rad)*(
        .009*(vnoise(p*5.)-.5)+.0024*(vnoise(p*32.)-.5)+.0011*(wheel-.5));
}
float body(vec3 p){
    float r=radius(p.xy);
    vec2 d=vec2(r-.956,abs(p.z-top*.5)-top*.5+.044);
    return min(max(d.x,d.y),0.)+length(max(d,0.))-.044;
}
float field(vec3 p){
    if(length(p.xy)>.949)return body(p);
    return p.z-surface(p.xy);
}
float visibility(vec3 p,vec3 L){
    float sh=1.,t=.005;
    for(int i=0;i<20;i++){
        vec3 q=p+L*t;
        if(q.z>top+.023)break;
        float h=field(q);
        sh=min(sh,h/t);
        t=t*1.19+.001;
    }
    return smoothstep(-.19,.24,sh);
}
vec3 shade(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float a=2.71+1.64*sin(phase-3.18);
    float z=.46+.125*sin(phase);
    if(uLightMode==2)z=.205;
    if(uLightMode==3){a=1.57+.48*sin(phase);z=.36;}
    vec3 light=vec3(1.95*cos(a),1.95*sin(a),1.95*z+top);
    vec3 eye=normalize(vec3(0,-.77,1));
    vec2 base=uv/vec2(1.,eye.z);
    vec3 ray=eye/eye.z;
    vec3 p=vec3(base,top*.5)+ray*(top*.5+.024);
    float prev=0.;
    bool hit=false;
    for(int i=0;i<120;i++){
        float h=field(p);
        if(h<.000025){
            if(h<0.){
                float lo=0.,hi=prev;
                for(int j=0;j<7;j++){
                    float mid=.5*(lo+hi);
                    if(field(p+ray*mid)<0.)lo=mid;else hi=mid;
                }
                p+=ray*.5*(lo+hi);
            }
            hit=true;break;
        }
        if(p.z<=0.)break;
        prev=length(p.xy)>.957 ? h*.61 : min(.0036,h*.49);
        p-=ray*prev;
    }
    if(!hit){
        vec2 q=base-ray.xy*top*.5;
        vec3 l=normalize(light-vec3(q,0));
        float t=clamp(-dot(q,l.xy)/dot(l.xy,l.xy),0.,(top-.032)/l.z);
        float shadow=smoothstep(-.02-t*.23,.02+t*.23,length(q+t*l.xy)-.981);
        float contact=smoothstep(.944,1.18,length(q));
        return vec3(.044,.052,.061)*(.44+fbm(q*6.)+.22*vnoise(q*280.))*
            (.3+.7*shadow)*(.32+.68*contact)*exp(-.28*dot(q,q));
    }
    vec3 L=normalize(light-p);
    vec2 e=vec2(uCamMode==1?.00062:.00116,0);
    vec3 N=normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),field(p+e.yyx)-field(p-e.yyx)));
    DamGroove g=relief(p.xy);
    vec3 mat=p*vec3(1.,1.,1.8);
    float fleck=vnoise(mat*241.);
    float m=fbm(mat*9.);
    float pits=smoothstep(.74,.98,fleck);
    float grog=vnoise(mat*109.+3.);
    float inclusions=smoothstep(.79,.98,grog+.12*(fleck-.5));
    float iron=fallstep(.02,.18,grog+.2*(fleck-.5));
    float drag=vnoise(vec2(p.z*358.,p.x*9.+p.y*13.));
    float lathe=(drag-.5)*smoothstep(.951,.992,length(p.xy));
    vec3 fine=noised(mat*133.).yzw*.063+noised(mat*355.).yzw*.058;
    vec3 n=normalize(N+vec3(0,0,.22*lathe)+fine*(1.-.64*g.groove));
    vec3 clay=vec3(.47,.166,.082)*(.55+.84*m+.24*(fleck-.5)-.38*pits+.39*inclusions-.40*iron+.23*lathe);
    float ao=exp(-43.*g.depth);
    float sh=visibility(p+.001*N,L);
    float fall=4.2/dot(light-p,light-p);
    float diffuse=max(0.,dot(n,L));
    float spec=pow(max(0.,dot(n,normalize(L+eye))),mix(21.,56.,g.groove));
    vec3 ambient=vec3(.185,.21,.27)*(.68+.32*n.z)*ao;
    return clay*(1.-.2*g.groove)*(ambient+1.32*fall*sh*diffuse)+vec3(.051+.092*g.groove)*spec*sh*fall;
}
void main(){
    float scale=uCamMode==1?.87:2.36;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*scale/min(uResolution.x,uResolution.y*1.33333);
    if(uCamMode==1)uv+=vec2(.157,-.048);
    vec2 jitter=vec2(.28,.19)*scale/min(uResolution.x,uResolution.y*1.33333);
    vec3 c=.5*(shade(uv-jitter)+shade(uv+jitter));
    // ACES fit by Krzysztof Narkowicz.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
