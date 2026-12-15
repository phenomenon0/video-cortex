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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-17-weldbead
// Fillet weld laid along the seam where two parts meet (arc / MIG process).
//
// Process: the arc melts filler and both parents into a pool that travels
// along the seam. The pool's trailing edge freezes as a curved front, so the
// bead face records a train of overlapping crescent ripples ("stack of dimes")
// whose middle lags behind the toes: the arcs point back along the weld. The
// molten metal wets both parents, so each toe runs out tangentially into the
// plate. Cold metal at the start leaves a taller bulge; the arc stopping
// leaves a shallow dished crater; each restart overlaps the previous crater
// with a tie-in hump. Over-hot toes melt a small groove into the parent
// (undercut), molten droplets land on the plates nearby (spatter), and the
// parent metal shows oxide temper colours by the peak temperature it reached
// (heat-affected zone, HAZ).
//
// Cross-section in (a, b) = distances to the two parent surfaces:
//
//   b |\                    legA along a, legB along b
//     | )  <- face: circular arc through both toes, sagitta = convexity * throat
//  legB  \     (convex > 0, flat 0, dished < 0); ripples ride on the face
//     |___\___________ a
//    ^     ^ toe on part B: smooth-union radius toeRadius wets it into the plate,
//    toe on part A          the undercut groove sits just outside it
//
// Inputs: a, b = SDFs of the two parts (their zero sets must meet only at the
// seam within reach of the legs); t = arc length along the seam, increasing in
// travel direction. The bead is rounded off at s.start and s.end. The section
// is exact for perpendicular parts (tee, corner, lap with a and b orthogonal);
// for other angles (a, b) are oblique coordinates and the field is a bound up
// to 1 / sin(angle).
//
// Spec (world units unless noted; "0 = off": zero switches the feature off;
// "> 0 required": a scale)
//   legA, legB        fillet leg lengths measured along part A and part B, > 0 required
//   convexity         face sagitta as a fraction of the throat: -0.3 dished .. 0.3 crowned
//   toeRadius         smooth-union radius where the face wets into the parent, 0 = sharp toe
//   ripplePitch       mean travel per ripple (0.2 .. 0.45 of the face width), > 0 required
//   rippleRelief      ripple height (1 .. 4 % of the face width), 0 = off
//   rippleShape       crest fullness: 1 = sinusoid .. 3 = broad crowns with narrow valleys (>= 1)
//   rippleLag         how far the ripple middle lags behind the toes (0.3 .. 0.8 face width:
//                     crescents pointing back along the weld), 0 = straight fronts
//   rippleJitter      0..0.3 slow variation of spacing and relief, 0 = off
//   start, end        seam coordinates where the bead begins and stops, end > start required
//   startBulge        extra leg size at a cold start, fraction, 0 = off
//   startLength       decay length of the start bulge (0 also turns it off)
//   craterDepth       depth of the end crater, 0 = off
//   craterLength      length of the crater oval (~ face width); 0 = no crater or pinhole
//   pinholeRadius     shrinkage pinhole in the crater centre, 0 = off
//   restartInterval   seam length per run between tie-ins, 0 = one run
//   restartHump       swell where a run overlaps the previous one, fraction of leg, 0 = off
//   undercutDepth     toe groove melted into the parent, 0 = off
//   undercutWidth     radius of that groove (0 also turns it off)
//   spatterCell       spatter lattice cell on each parent surface, > 0 required
//   spatterChance     droplet probability next to the toe, 0 = off
//   spatterSize       largest droplet radius (< spatterCell / 2), 0 = off
//   spatterReach      e-folding distance of spatter density away from the toe, 0 = off
//   hazWidth          e-folding width of the heat-affected zone from the weld, 0 = haz output 0
//   hazVariation      0..0.5 slow change of that width along the seam, 0 = off
//
// Result
//   d        distance: parts ∪ bead − undercut ∪ spatter
//   bead     1 on weld metal (soft over the wetted toe)
//   ripple   position within the current ripple, 0 .. 1 (0 and 1 = valley)
//   toe      distance from the weld footprint across the parent surface (0 on the bead)
//   haz      peak-temperature proxy 0..1 (1 at the toe), decaying with distance
//            from the weld footprint (rounded around the bead ends)
//   spatter  1 on spatter droplets
//   run      index of the run (restart segment) — per-run tint/slag variation
//
// v3 changes
//   * Face: v2 bent the implicit x + y - 1 by a crown term of u = x / (x + y), an
//     unbounded-gradient warp that made the bead read as a bulbous tube. The
//     face is now an exact circular arc through both toes (sagitta =
//     convexity * throat), so the toes meet the plates at a real contact angle
//     and toeRadius wets them in tangentially.
//   * Ripples: v2 used a sawtooth with a 15 %-of-pitch rising edge (thin
//     wire-like rims), fronts that LED at mid-face, and per-ripple hashes (steps
//     between ripples). Now a smooth periodic profile of a continuous phase
//     (jitter is value noise), crescents lagging at mid-face, relief fading to
//     the toes; the bead field is divided by its slope bound weldBeadSlope().
//     rippleShape now means crest fullness (1 = sinusoid); rippleLag is the lag
//     of the middle behind the toes.
//   * Crater: a cos^2 dish inside the bead instead of a squared paraboloid
//     reaching the bead edge (read as a clipped sphere); the end of the bead is
//     rounded with a longer, lower cap than the start.
//   * HAZ: measured from the rounded weld footprint (v2: max of two toe lines
//     and an along-seam term = a rectangle with mitred corners).
// Supported extremes: as listed above. weldBeadSlope(s) is the gradient bound
// of the ripple / crater relief; the field returned is already divided by it,
// so STEP_SCALE 0.8 is safe. Skip the call when min(a, b) is beyond
// 1.3 max(legA, legB) + spatterSize — then d = min(a, b).
//
// Cost: 2 value noises (ripple jitter, HAZ width), 2 hashes for spatter, one
// sqrt per arc. No loops.

struct WeldBeadSpec {
    float legA, legB, convexity, toeRadius;
    float ripplePitch, rippleRelief, rippleShape, rippleLag, rippleJitter;
    float start, end, startBulge, startLength, craterDepth, craterLength, pinholeRadius;
    float restartInterval, restartHump;
    float undercutDepth, undercutWidth;
    float spatterCell, spatterChance, spatterSize, spatterReach;
    float hazWidth, hazVariation;
};

WeldBeadSpec weldBeadSpec() {
    WeldBeadSpec s;
    s.legA = .08;  s.legB = .08;  s.convexity = .1;  s.toeRadius = .008;
    s.ripplePitch = .021;  s.rippleRelief = .0007;  s.rippleShape = 1.;  s.rippleLag = .04;  s.rippleJitter = .3;
    s.start = -1.;  s.end = 1.;  s.startBulge = .12;  s.startLength = .05;
    s.craterDepth = .006;  s.craterLength = .09;  s.pinholeRadius = .0025;
    s.restartInterval = .45;  s.restartHump = .03;
    s.undercutDepth = .0004;  s.undercutWidth = .003;
    s.spatterCell = .03;  s.spatterChance = .35;  s.spatterSize = .004;  s.spatterReach = .05;
    s.hazWidth = .06;  s.hazVariation = .25;
    return s;
}

struct WeldBead { float d, bead, ripple, toe, haz, spatter, run; };

// Spatter on one parent surface: u = along seam, v = distance from the seam
// across the surface, w = height above it. One droplet per cell at most and
// its centre is kept a radius inside the cell, so the own cell is provably the
// only one that can be within reach.
float weldBead_spatter(float u, float v, float w, float toeV, float seed, WeldBeadSpec s) {
    vec2 cell = floor(vec2(u, v) / s.spatterCell);
    vec3 h = hash32(cell + seed);
    float vc = (cell.y + .5) * s.spatterCell;
    if (vc < toeV || h.z > s.spatterChance * exp(-(vc - toeV) / s.spatterReach)) return 1e3;
    float r = s.spatterSize * (.25 + .75 * h.x * h.x * h.x);               // many fine, few large
    vec2 c = (cell + .5) * s.spatterCell + (h.xy - .5) * (s.spatterCell - 2. * r);
    const float FLAT = .6;                                                 // landed droplets slump a little
    return (length(vec3(u - c.x, v - c.y, w / FLAT + .35 * r)) - r) * FLAT;   // centre sunk: fused, not perched
}

// Ripple profile of phase f (one ripple per unit), 0 in the valley, 1 on the
// crown. Skewed cosine: steeper toward the next ripple (its puddle overlaps
// this one), long gentle back; shape > 1 broadens the crown.
float weldBead_ripple(float f, float shape) {
    const float SKEW = .45;
    float g = fract(f), x = g + SKEW / TAU * sin(TAU * g);
    float c = .5 - .5 * cos(TAU * x);
    return 1. - pow(1. - c, max(shape, 1.));
}

// Gradient bound of the bead relief (ripples + crater), world units / world units.
float weldBeadSlope(WeldBeadSpec s) {
    float P = s.ripplePitch;
    float A = min(s.legA, s.legB);
    // |grad phase| <= (1 + 0.8 J) / P along the seam plus lag * |grad across| / P across the
    // face, with across = 1 - s^2, s = x - y (x, y = a/A, b/B): |grad across| <= 2.83 s / A.
    // The relief carries the toe fade across (2 - across) = 1 - s^4, so the lag term is at
    // most max(s (1 - s^4)) 2.83 / A = 1.52 / A, and the fade itself adds 4 * 1.41 / A.
    float ga = 5.66 / A;
    float gp = (1. + .8 * s.rippleJitter) / P + s.rippleLag * 1.52 / (A * P);
    float prof = PI * (1. + .45) * max(s.rippleShape, 1.) + 1.7 * s.rippleJitter;   // + relief jitter
    float rip = s.rippleRelief * (1. + s.rippleJitter) * (prof * gp + ga);
    float cr = s.craterLength > 0. ? s.craterDepth * 1.6 * length(vec2(2. / s.craterLength, 2.1 / A)) : 0.;
    // Leg changes along the seam move the face: cold-start bulb and tie-in hump.
    float leg = max(s.legA, s.legB);
    float lk = (s.startLength > 0. ? s.startBulge * leg / s.startLength : 0.) + s.restartHump * leg / P;
    return rip + cr + lk;
}

WeldBead weldBead(float a, float b, float t, WeldBeadSpec s) {
    WeldBead r;
    float parts = min(a, b);
    float tl = t - s.start, P = s.ripplePitch;

    // Run structure. A new run starts on top of the previous one's end: the
    // overlap swell rises just before the boundary and decays over ~1.5 ripples
    // after it, so leg size stays continuous.
    float runLen = s.restartInterval > 0. ? s.restartInterval : 1e6;
    r.run = floor(tl / runLen);
    float nb = floor(tl / runLen + .5), tb = tl - nb * runLen;
    float sqTie=max(tb,0.)*max(tb,0.);
    float tie = nb > 0. ? smoothstep(-1.5 * P, 0., tb) * exp(-sqTie / (4. * P * P)) : 0.;

    // Leg size: cold-start bulb, tie-in overlap.
    float bulb = s.startBulge > 0. && s.startLength > 0. ? s.startBulge * exp(-max(tl, 0.) / s.startLength) : 0.;
    float k = 1. + bulb + s.restartHump * tie;
    float A = s.legA * k, B = s.legB * k;

    // Section: circular arc through the toes (0, B) and (A, 0).
    vec2 q = vec2(a, b);
    float c = length(vec2(A, B));
    vec2 nrm = vec2(B, A) / c;                                            // outward chord normal
    float throat = A * B / c;
    float chord = dot(q, nrm) - throat;
    float sag = s.convexity * throat, face = chord;
    if (abs(sag) > 1e-6) {
        float R = (.25 * c * c + sag * sag) / (2. * abs(sag));
        vec2 M = .5 * vec2(A, B);
        if (sag > 0.) face = length(q - (M - nrm * (R - sag))) - R;      // disk containing the corner
        else face = max(chord, R - length(q - (M + nrm * (R + sag))));    // corner triangle minus a disk
    }

    // Position across the face: 0 / 1 at the toes, across = 1 mid-face.
    float x = a / A, y = b / B;
    float u = sat(.5 + .5 * (x - y));
    float across = sat(1. - (x - y) * (x - y));

    // Ripples: continuous phase, middle lagging behind the toes, slow jitter of
    // spacing (phase warp, monotonic for J <= 0.3) and of relief.
    float ts = t - s.start;
    float J = s.rippleJitter;
    float ph = (ts + s.rippleLag * across) / P + J * (vnoise(vec2(ts / (2.5 * P), 4.7)) - .5);
    r.ripple = fract(ph);
    float relief = s.rippleRelief * (1. + J * (2. * vnoise(vec2(ph * .55, 1.3)) - 1.));
    // Relief fades toward the toes and in the start / crater zones.
    float fade = across * (2. - across) * smoothstep(.3 * throat, .6 * throat + 1.5 * P, ts)
               * smoothstep(.6 * s.craterLength, 1.2 * s.craterLength + P, s.end - t);
    float h = relief * fade * weldBead_ripple(ph, s.rippleShape);

    // End crater: cos^2 dish inside the bead footprint, centred just before the stop.
    float tc = s.end - .6 * s.craterLength;
    if (s.craterLength > 0. && s.craterDepth > 0.) {
        float ce = (t - tc) / (.5 * s.craterLength), cv = (u - .5) / .34;
        float cq = sqrt(ce * ce + cv * cv);
        h -= s.craterDepth * (cq < 1. ? .5 + .5 * cos(PI * cq) : 0.);
    }
    float L = weldBeadSlope(s);
    float hmax = s.rippleRelief * (1. + J);
    float bead = max(face - hmax, (face - h) / sqrt(1. + L * L));         // both are lower bounds; max is continuous
    // Shrinkage pinhole: a small spherical pit at the bottom of the crater (exact in (a, b, t)).
    if (s.craterLength > 0. && s.pinholeRadius > 0.) {
        vec2 pq = .5 * vec2(A, B) + nrm * (sag - s.craterDepth);
        bead = max(bead, -(length(vec3(q - pq, t - tc)) - s.pinholeRadius));
    }

    // Ends: the bead is cut by spheres about the root line (exact in (a, b, t)),
    // so it ends as a dome that narrows and drops together, as the pool
    // freezes, instead of a prism end; the cut is softened by a smooth max.
    float Re = 1.25 * max(A, B);
    float cap = length(vec3(q, max(max(s.start + Re - t, t - s.end + Re), 0.))) - Re;
    bead = smax(bead, cap, .3 * throat);
    float rS = Re, rE = Re;                                               // extent of the end domes (undercut taper)

    r.d = s.toeRadius > 0. ? smin(parts, bead, s.toeRadius) : min(parts, bead);
    // Weld metal: the bead outside the parents (soft over the wetted toe) plus a
    // shallow fusion zone melted into them (only visible on a section).
    float kb = max(.5 * s.toeRadius, .0015), pen = .12 * throat;
    r.bead = smoothstep(-.5 * kb, .5 * kb, parts - bead) * smoothstep(-pen - .002, -pen + .002, parts);

    // Undercut: a shallow trough melted into each parent along the wetted toe
    // (the smooth union spreads the toe ~toeRadius / 2 past the leg), modelled
    // as a smooth depression of the field (no rims). Intermittent along the
    // seam, and tapering out before the domed ends. Slope <= 1.4 ud / ur; the
    // uncarved field is also a bound outside the trough, and max() of the two
    // bounds keeps the far field unscaled.
    float inRun = max(s.start - t, t - s.end);                            // > 0 beyond the bead ends
    if (s.undercutDepth > 0. && s.undercutWidth > 0.) {
        float taper = sat(min(t - s.start - rS, s.end - rE - t) / (3. * P));
        float ud = s.undercutDepth * taper * smoothstep(.3, .7, vnoise(vec2(t / (4. * P), 8.1)));
        float ur = s.undercutWidth;
        float toeA = B + .4 * s.toeRadius, toeB = A + .4 * s.toeRadius;
        float xA = (b - toeA) / ur, xB = (a - toeB) / ur;
        float g = exp(-xA * xA) * fallstep(2. * ur, 5. * ur, abs(a)) + exp(-xB * xB) * fallstep(2. * ur, 5. * ur, abs(b));
        r.d = max(r.d, (r.d + ud * g) / (1. + 1.4 * s.undercutDepth / ur));
    }

    // Spatter on both parents.
    r.spatter = 0.;
    if (s.spatterChance > 0. && s.spatterSize > 0. && s.spatterReach > 0. && parts < s.spatterSize && inRun < s.spatterReach) {
        float sp = min(weldBead_spatter(t, b, a, B, 0., s), weldBead_spatter(t, a, b, A, 57.3, s));
        r.d = smin(r.d, sp, .0012);
        r.spatter = fallstep(0., .0012, sp);
    }

    // Heat-affected zone: distance across the parent surface from the weld
    // footprint, rounded around both ends. Its width drifts slowly with travel
    // speed; the part soaks up heat as the weld progresses, so later toes run hotter.
    float across0 = max(max(b - B, a - A), 0.);
    float along0 = max(inRun, 0.);
    r.toe = length(vec2(across0, along0)) * (1. - r.bead);
    r.haz = 0.;
    if (s.hazWidth > 0.) {
        float hw = s.hazWidth * (1. + s.hazVariation * (2. * vnoise(vec2(t / (3. * s.hazWidth), 5.3)) - 1.));
        float soak = mix(.85, 1., sat(tl / max(s.end - s.start, 1e-4)));
        r.haz = exp(-r.toe / hw) * soak;
    }
    return r;
}

// Inspection of an inside corner. x follows travel, y and z measure
// clearances above the bed and in front of the web respectively.
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
WeldBeadSpec spec;

float bell(float x){return exp(-x*x);}
WeldBead joint(vec3 p){
    WeldBeadSpec s=spec;
    float drift=vnoise(vec2(p.x*24.,.6))-.5;
    s.legA+=.004*drift+.0012*(vnoise(vec2(p.x*93.,1.))-.5);
    s.legB-=.002*drift+.002*(vnoise(vec2(p.x*81.,4.))-.5);
    s.rippleLag*=1.+.13*(vnoise(vec2(p.x*11.,2.8))-.5);
    return weldBead(p.y,p.z,p.x,s);
}
float field(vec3 p){return joint(p).d;}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.000095,0.);
    return normalize(vec3(field(p+e.xyy)-field(p-e.xyy),
        field(p+e.yxy)-field(p-e.yxy),field(p+e.yyx)-field(p-e.yyx)));
}
vec3 temper(float h){
    vec3 c=mix(vec3(.53,.61,.68),vec3(.73,.46,.19),smoothstep(.07,.23,h));
    c=mix(c,vec3(.39,.136,.067),smoothstep(.22,.34,h));
    c=mix(c,vec3(.16,.085,.29),smoothstep(.32,.45,h));
    c=mix(c,vec3(.046,.163,.34),smoothstep(.44,.61,h));
    return mix(c,vec3(.17,.20,.22),smoothstep(.6,.89,h));
}
float scratch(vec2 p){
    vec2 q=p*vec2(9.,193.);
    float row=floor(q.y);
    return smoothstep(.78,.98,vnoise(vec2(q.x,row)))*bell((fract(q.y)-.5)*9.);
}
vec3 inspect(vec2 xy){
    float phase=TAU*fract(uTime/3.);
    bool macro=uCamMode==1;
    float scale=macro?.197:.49;
    vec2 uv=rot2(-.10)*(xy-.5*uResolution)*scale/uResolution.y;
    vec3 v=normalize(vec3(macro?-.34:-.59,.63,.78));
    vec3 right=normalize(cross(vec3(0,1,0),v)),up=cross(v,right);
    vec3 o=vec3(macro?.068:0.,.04,.04)+right*uv.x+up*uv.y;
    float plane=max(-o.y/v.y,-o.z/v.z);
    vec3 p=o+v*plane;
    float t=min(.145,max(.006,(.113-max(p.y,p.z))/.6));
    for(int j=0;j<86;j++){
        float d=field(p+v*t);
        if(d<.000003) break;
        t-=d*.73;
    }
    p+=v*t;
    WeldBead w=joint(p);
    vec3 n=normalAt(p);
    float weld=w.bead,metal=max(weld,w.spatter);
    vec2 st=vec2(p.x,p.y-p.z);
    float grain=vnoise(st*1150.);
    float cloud=fbm(st*36.);
    vec2 mill=rot2(.12*smoothstep(.0,.05,st.y))*st;
    float brush=vnoise(mill*vec2(19.,880.))-.5;
    float scuff=scratch(rot2(.31)*st)+scratch(rot2(-.085)*st)+scratch(rot2(-.9)*st);
    float face=max(p.y,p.z);
    float leg=mix(.084,.076,smoothstep(-.06,.06,st.y));
    float border=length(vec2(face,max(abs(p.x)-.193,0.)))-leg;
    float edge=max(0.,border);
    float flow=fbm(vec2(sin(TAU*w.ripple)*1.4+st.x*31.,st.y*37.+cos(TAU*w.ripple)));
    float lines=sin(TAU*6.*w.ripple+2.*flow)*smoothstep(.02,.15,w.ripple)*fallstep(.85,.99,w.ripple);
    lines*=smoothstep(.07,.13,.275-abs(p.x))*fallstep(.053,.082,abs(st.y));
    float heat=exp(-edge/(.044+.014*cloud+.004*sin(13.*p.x)))*(.91+.16*cloud+.055*(grain-.5));
    vec3 plate=mix(temper(heat),vec3(.34,.39,.43),.13);
    float oxide=abs(p.y-p.z)/.081;
    vec3 cap=mix(vec3(.58,.59,.61),vec3(.46,.29,.17),smoothstep(.37,1.,oxide+.29*(cloud-.5)));
    cap=mix(cap,vec3(.16,.135,.155),smoothstep(.77,1.,oxide));
    vec3 tint=mix(plate,cap,metal);
    vec3 jitter=vec3(vnoise(st*233.)-.5,grain-.5,vnoise(st*730.+5.)-.5);
    vec3 ns=normalize(n+vec3(.010*lines+.03*(flow-.5),0,0)*weld+jitter*mix(.044,.018,metal)+vec3(0,1,-1)*brush*.072*(1.-metal));
    vec3 r=reflect(-v,ns);
    // Finite inspection lamp moving along the joint, with a lateral tilt.
    float scan=.29*sin(phase-.61);
    vec3 lamp=vec3(scan,.24+.09*cos(phase),.255-.09*cos(phase));
    if(uLightMode==2)lamp=vec3(.41,.051,.18);
    if(uLightMode==3)lamp=vec3(.39,.31,.026);
    vec3 L=normalize(lamp-p);
    float rough=mix(.26,.075,metal)+.045*(cloud-.5);
    float key=bell((r.x-L.x)/(rough+.19))*bell(dot(r,cross(L,vec3(1,0,0)))/(.046+rough)) * smoothstep(.1,.75,dot(r,L));
    float strip=bell((r.y-.18)/(.04+rough)) *smoothstep(.0,.32,r.z);
    float rim=bell((r.z-.08)/(.021+rough))*smoothstep(.1,.42,r.y);
    float ao=.48+.52*smoothstep(.0,.23,face);
    float groove=bell((border-.006)/.009)*smoothstep(.02,.06,face);
    float pool=bell((p.x-scan)*4.6);
    float f=dot(ns,L);
    vec3 env=vec3(.021,.026,.033)+vec3(.047,.063,.078)*smoothstep(-.1,.8,r.y);
    env+=vec3(1.,.89,.73)*key*3.7+vec3(.75,.87,1.)*strip*1.6+vec3(.95,.72,.52)*rim*1.05;
    float narrow=bell((r.x-.46-.66*p.x+.106*sin(phase))/(.052+rough))*smoothstep(.13,.55,r.z);
    env+=vec3(.64,.81,1.03)*narrow;
    float bed=smoothstep(-.00025,.00025,p.z-p.y);
    float glint=bell((p.x-scan+.49*face-.08)/.145);
    vec3 steel=vec3(.037,.048,.065)+vec3(.175,.213,.25)*bed*(.32+.68*glint)
              +vec3(.17,.16,.15)*glint+vec3(.075,.096,.118)*bell((p.x+.3+face*.35)/.17);
    steel*=mix(.51,1.28,bed);
    steel*=.78+.22*bell((face-.16)/.145);
    float shadow=1.;
    for(int i=1;i<=7;i++){
        float dist=.00095*float(i*i);
        shadow=min(shadow,sat(4.*field(p+n*.00019+L*dist)/dist));
    }
    vec3 c=tint*mix(steel,env,metal);
    c+=tint*(.017+.19*pool)*mix(.5,1.,max(bed,metal))*max(0.,f)*(.16+.84*shadow);
    c*=.42+.58*ao;
    c*=mix(1.,.91+.16*flow+.05*lines,weld);
    c*=mix(ao*(1.-.6*groove),1.,metal);
    c*=1.+(.37*brush+.43*scuff)*(1.-metal)+.18*(grain-.5)+.47*(cloud-.5);
    c*=1.-.4*dot(uv,uv)/(scale*scale);
    // ACES filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    return uLightMode==1?vec3(dot(c,vec3(.2126,.7152,.0722))):c;
}
void main(){
    spec=weldBeadSpec();
    spec.start=-.275;spec.end=.275;
    spec.legA=.076;spec.legB=.084;
    spec.convexity=.19;spec.ripplePitch=.027;
    spec.rippleRelief=.00185;spec.rippleLag=.032;
    spec.restartInterval=.334;spec.spatterChance=.25;
    vec2 d=vec2(.23,-.22);
    fragColor=vec4(.5*(inspect(gl_FragCoord.xy+d)+inspect(gl_FragCoord.xy-d)),1.);
}
