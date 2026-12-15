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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-05-hammered
// ============================================================================
// 05 hammered — individual hammer strikes on sheet metal (raising, planishing)
// ============================================================================
// Process. A smith raises a vessel over a stake, course after course, each
// blow overlapping the last. A blow is a rigid tool face pressed into the
// sheet: inside the contact patch the metal takes the face's shape. Where
// two blows overlap the deeper face wins, so neighbouring facets meet along
// the line where their two surfaces cross: a clean ridge, never a disc edge
// lying on top of another dent. The little metal a blow displaces collects
// on those ridges (and on the rim of the struck zone), where later blows
// leave it standing as a faint crest.
//
//     f_i = -depth_i * max(0, 1 + tilt_i x - shape(r))      facet of blow i, r in contact radii
//     m1, m2 = lowest and second-lowest of {0 (sheet), f_i}  (order statistics: continuous)
//     h = smin(m1, m2, ridge) + pile * ridgeBump(m2 - m1)
//
//   section through three blows:
//                 ridge (smin + pile)   ridge
//   ----.__      _.^._            _.^._      __.---- unstruck sheet (h = 0)
//          `----'     `----------'     `----'
//        ball peen: shallow bowl   planishing (face=1): flat facet
//
// Each facet goes to exactly 0 at its own contact edge and is 0 beyond it, so
// a blow that is not in the evaluated neighbourhood contributes exactly the
// sheet value: the field has no cell seams.
//
// Strikes live on the unit sphere of directions around the vessel's centre
// (caller passes the normalised direction), laid in latitude courses: course j
// holds N_j = round(2pi cos(lat_j) / spacing) blows, alternate courses offset
// by half a blow like brickwork. `course` = 0 jitters positions by a full
// pitch (random blows); 1 keeps the smith's regular courses. A few sites get
// a second, lighter blow a little off the first (`restrike`). Within `fade`
// radians of latMin/latMax the blows get shallower and sparser, so the
// hammered zone runs out into the unstruck sheet instead of stopping on a
// scalloped line.
//
// Neighbourhood: own course and the two adjacent ones, three sites each (9,
// up to 18 blows with restrikes). A blow lies within J/2 + RESTRIKE pitch of
// its site, so a blow two sites away is at least 1.5 - J/2 - RESTRIKE pitch
// from any point of the own cell. The contact radius is clamped (aMax) so that
// the farthest reach of a facet stays inside that, with a 15% allowance for
// the lon pitch shrinking toward the poles: keep |latMin|, |latMax| below
// ~1.3 rad (vessels close at the top anyway).
//
// v3 changes. The height no longer depends on strike order (v2 applied
// `smin(h, face) + rim` blow by blow: every later blow's pile-up ring was laid
// across the floors of earlier dents, which rendered as concentric arcs and as
// raised lips crossing each other). Facets now combine by min (smoothed between
// the two lowest only), the pile-up sits on the ridges, the planishing face is
// a crowned flat face instead of a flat disc with a steep wall, and `fade`
// (appended) tapers the band edges. `course` now only shapes placement and the
// `order` output. Appended result fields: `edge`, `struck`. Appended function:
// `hammeredSlope(s)`.
//
// Spec (amounts: 0 switches the feature off; scales: > 0 required)
//   spacing     blow pitch on the direction sphere, radians, > 0 required  (.02..0.3)
//   radius      contact radius / pitch before clamping, > 0 required      (.3..1.)
//   radiusVar   per-blow radius variation, fraction                       (0..0.5)
//   depth       facet depth, height units (0 = smooth sheet)              (0..1)
//   depthVar    per-blow depth variation, fraction                        (0..0.8)
//   face        0 ball peen (spherical bowl) .. 1 planishing (crowned flat facet)
//   ellipse     max elongation of the patch from a tilted blow (0 = round) (0..0.4)
//   tilt        floor slope of the most elongated blow along its long axis (0..0.5)
//   pile        crest height on ridges, fraction of depth                 (0..0.1)
//   ridge       rounding of ridges where facets meet, fraction of depth (0 = crisp) (0..0.4)
//   course      0 random blows .. 1 strict courses
//   density     probability that a blow lands at a site                   (0..1)
//   latMin/Max  latitude band the courses cover, radians
//   restrike    probability that a site is struck twice                   (0..0.5)
//   faceMarks   amplitude of hammer-face polish scuffs, fraction of depth  (0..0.01)
//   seed        variation
//   fade        width of the depth taper inside latMin/latMax, radians (0 = abrupt)
//
// Result
//   h       surface offset along the normal: 0 unstruck, < 0 in facets, > 0 on crests
//   id      0..1 random value of the visible (deepest) blow, 0 if none
//   order   blow order of that blow (course index + fraction along the course)
//   rim     0..1, crest standing above the unstruck sheet
//   rho     radial coordinate inside the visible facet: 0 centre .. 1 contact edge,
//           2 where unstruck
//   edge    0..1, 1 on a ridge between two facets (or facet and sheet), 0 a
//           facet-depth/2 below it; stable across blows (depends on m2 - m1 only)
//   struck  0..1 local blow strength (1 inside the band, 0 outside the fade)
//
// Supported extremes: as listed per field; with face 1 and tilt .5 the facet
// slope reaches ~4.6 depth/radius. hammeredSlope(s) returns a bound on |grad h|
// per unit of direction space; for a displacement of amplitude A on a body at
// distance R from the centre use  (d - A h) / sqrt(1 + (A * slope / R)^2)
// and STEP_SCALE .8.
//
// Cost: 9 sites x (2 hash33 + 4 sin/cos) plus one hash33 per restrike, no
// sorting, 1 vnoise for the face scuffs.

struct HammeredSpec {
    float spacing;
    float radius;
    float radiusVar;
    float depth;
    float depthVar;
    float face;
    float ellipse;
    float tilt;
    float pile;
    float ridge;
    float course;
    float density;
    float latMin;
    float latMax;
    float restrike;
    float faceMarks;
    float seed;
    float fade;
};

HammeredSpec hammeredSpec() {
    HammeredSpec s;
    s.spacing = .09;
    s.radius = .9;
    s.radiusVar = .25;
    s.depth = 1.;
    s.depthVar = .4;
    s.face = .5;
    s.ellipse = .15;
    s.tilt = .25;
    s.pile = .04;
    s.ridge = .15;
    s.course = .8;
    s.density = .97;
    s.latMin = -1.2;
    s.latMax = 1.2;
    s.restrike = .2;
    s.faceMarks = .002;
    s.seed = 0.;
    s.fade = .2;
    return s;
}

struct Hammered { float h; float id; float order; float rim; float rho; float edge; float struck; };

const float HAMMERED_RESTRIKE = .15;                              // max restrike offset from its site, pitches
const float HAMMERED_PILE_W = .3;                                 // crest half-width, in (m2 - m1) / depth

// Tool face in contact-radius units: 1 - shape(r) is the indentation. Ball
// peen is a paraboloid (spherical bowl); planishing a crowned face, flat in
// the middle and rolling off toward the edge of contact.
float hammered_shape(float r2, float face) {
    return mix(r2, r2 * (.5 + .5 * r2), face);
}

// Farthest contact radius of a facet: 1 + tilt x - shape(r) = 0 along the tilt
// axis; shape >= r^2 for r >= 1, so the paraboloid root bounds both faces.
float hammered_reach(float tilt) {
    return .5 * (tilt + sqrt(tilt * tilt + 4.));
}

// |d shape / dr| + tilt at the reach: the facet slope per contact radius.
float hammered_faceSlope(HammeredSpec s) {
    float rc = hammered_reach(s.tilt);
    return mix(2. * rc, rc + 2. * rc * rc * rc, sat(s.face)) + s.tilt;
}

// Contact radius clamp (in pitches) that keeps every facet inside the 3x3 neighbourhood.
float hammered_aMax(HammeredSpec s) {
    float jit = mix(1., .3, sat(s.course));
    return .85 * (1.5 - .5 * jit - HAMMERED_RESTRIKE) / (hammered_reach(s.tilt) * (1. + s.ellipse));
}

// Bound on |grad h| per unit of direction space (h in height units).
float hammeredSlope(HammeredSpec s) {
    float aMin = s.spacing * min(s.radius * (1. - s.radiusVar) * .8, hammered_aMax(s));
    float S = hammered_faceSlope(s) / max(aMin, 1e-6);
    // ridge smin keeps the slope of its inputs; the crest bump adds pile * 1.5 / W of 2 S
    return s.depth * S * (1. + 3. * s.pile / HAMMERED_PILE_W) + s.faceMarks * s.depth * 60. / max(aMin, 1e-6);
}

Hammered hammered(vec3 dir, HammeredSpec s) {
    Hammered r = Hammered(0., 0., 0., 0., 2., 0., 0.);
    float lat = asin(clamp(dir.y, -1., 1.)), lon = atan(dir.z, dir.x);
    float sp = max(s.spacing, 1e-4);
    float jit = mix(1., .3, sat(s.course));                                    // position jitter, pitches
    float aMax = hammered_aMax(s);
    float fadeW = max(s.fade, 1e-5);
    r.struck = s.depth > 0. ? linstep(s.latMin, s.latMin + fadeW, lat) * fallstep(s.latMax - fadeW, s.latMax, lat) : 0.;
    if (s.depth <= 0.) return r;

    // two lowest candidates; the sheet (0) is always one of them
    float m1 = 0., m2 = 0.;
    float id1 = 0., ord1 = 0., rho1 = 2.;
    vec2 loc1 = vec2(0);
    float j0 = floor(lat / sp);
    float kr = s.ridge;
    for (int dj = -1; dj <= 1; dj++) {
        float j = j0 + float(dj), latRow = (j + .5) * sp;
        if (latRow < s.latMin - .5 * sp || latRow > s.latMax + .5 * sp) continue;
        float N = max(round(TAU * cos(latRow) / sp), 3.);
        float phase = .5 * mod(j, 2.);                                         // brickwork stagger
        float k0 = floor(lon * N / TAU - phase);
        for (int dk = -1; dk <= 1; dk++) {
            float k = k0 + float(dk), kk = mod(k, N);
            vec3 h1 = hash33(vec3(j, kk, s.seed));
            vec3 h2 = hash33(vec3(kk, j, s.seed + 19.));
            // a site takes one blow, sometimes a second one struck slightly off it
            for (int e = 0; e < 2; e++) {
                vec3 h3 = e == 0 ? vec3(.5) : hash33(h2 * 57.3 + h1);
                if (e == 1 && fract(h3.z * 7.7) >= s.restrike) break;
                float off = HAMMERED_RESTRIKE * float(e);
                float th = (k + .5 + phase + jit * (h1.x - .5) + 2. * off * (h3.x - .5)) * TAU / N;
                float la = (j + .5 + jit * (h1.y - .5) + 2. * off * (h3.y - .5)) * sp;
                // taper toward the band edges: shallower and sparser blows
                float taper = linstep(s.latMin, s.latMin + fadeW, la) * fallstep(s.latMax - fadeW, s.latMax, la);
                if (h1.z >= s.density * mix(.45, 1., taper) || taper <= 0.) break;
                float cl = cos(la), sl = sin(la), ct = cos(th), st = sin(th);
                vec3 d = dir - vec3(cl * ct, sl, cl * st);
                float psi = TAU * fract(h2.z + h3.z);
                vec2 l = rot2(psi) * vec2(dot(d, vec3(-st, 0, ct)), dot(d, vec3(-sl * ct, cl, -sl * st)));
                float tf = fract(h2.x * 13.7 + h3.y);                          // tilt and elongation share one cause
                float a = sp * min(s.radius * (1. + s.radiusVar * (2. * fract(h2.x + h3.x) - 1.)) * (1. - .2 * float(e)), aMax);
                vec2 loc = vec2(l.x / (1. + s.ellipse * tf), l.y) / a;
                float r2 = dot(loc, loc);
                float D = s.depth * (1. - s.depthVar * fract(h2.y + h3.z)) * (1. - .25 * float(e)) * taper;
                float q = max(0., 1. + s.tilt * tf * loc.x - hammered_shape(r2, s.face));
                // contact edge rolled over `ridge` (C1 Huber ramp): the sheet bends into the dent
                float f = -D * (q < kr ? q * q / (2. * kr) : q - .5 * kr);
                if (f >= m2) continue;
                if (f < m1) {
                    m2 = m1; m1 = f;
                    id1 = fract(h2.y * 31.1 + h1.x + h3.y);
                    ord1 = mix(fract(h1.z * 17.3) * 3., j + (k + 1.5 * fract(h1.z * 17.3)) / N, s.course) + .4 * float(e) / N;
                    rho1 = sqrt(r2); loc1 = loc;
                } else m2 = f;
            }
        }
    }

    // Ridge between two facets: smin of the two lowest plus the crest. Both fade
    // out as the second facet reaches the sheet (m2 -> 0), so the sheet itself
    // (m1 = m2 = 0) stays at exactly 0 and nothing switches when a facet's
    // support ends.
    float g = (m2 - m1) / s.depth;                                             // ridge distance, depth units
    float w2 = sat(-m2 / (.25 * s.depth));
    float round_ = kr > 0. ? .25 * kr * pow(max(1. - g / kr, 0.), 2.) : 0.;
    float crest = fallstep(0., HAMMERED_PILE_W, g);
    r.h = m1 + s.depth * w2 * (s.pile * crest - round_);
    r.edge = w2 * fallstep(0., .5, g);
    if (m1 < 0.) { r.id = id1; r.order = ord1; r.rho = rho1; }
    r.rim = s.pile > 0. ? sat(r.h / (s.pile * s.depth)) : 0.;
    // polish scuffs from the hammer face: faint parallel streaks in the
    // visible blow's frame, faded to nothing at its ridges so blows meet cleanly
    if (s.faceMarks > 0. && m1 < 0.)
        r.h += s.faceMarks * s.depth * (vnoise(vec2(1.5, 40.) * loc1 + 40. * id1) - .5) * sat(g / .3);
    return r;
}

// Inspection host | raised sheet, rolled mouth and soldered foot
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;

float vessel(vec3 p){
    vec2 q=vec2(length(p.xz),p.y-.90);
    // Tangent circles share the normal (.6,.8) at the shoulder.
    float d=q.y*.6<q.x*.8 ? length(q)-1. : .60-length(q-vec2(.96,1.28));
    float wall=max(abs(d)-.010,p.y-2.54);
    wall=max(wall,.045-p.y);
    float base=max(q.x-.558,abs(p.y-.06)-.015);
    float foot=length(vec2(q.x-.495,p.y-.032))-.032;
    float lip=length(vec2(q.x-.48,p.y-2.54))-.027;
    return min(smin(wall,lip,.009),smin(base,foot,.007));
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00045,0.);
    return normalize(vec3(vessel(p+e.xyy)-vessel(p-e.xyy),vessel(p+e.yxy)-vessel(p-e.yxy),vessel(p+e.yyx)-vessel(p-e.yyx)));
}
float bell(float x){return exp(-x*x);}
vec3 studio(vec3 r, float b,float phase){
    float a=1.08*sin(phase)+.46;
    if(uLightMode==2)a+=.99;
    if(uLightMode==3)a+=1.98;
    vec3 s=r;
    s.xz=rot2(-a)*s.xz;
    float y=s.y-.42-.26*cos(phase);
    float key=fallstep(.24-b,.24+b,abs(s.x))*fallstep(.62-b,.62+b,abs(y))*smoothstep(0.,.35,s.z);
    vec3 c=vec3(.036,.040,.048)+vec3(.19,.23,.31)*bell((r.y-.57)/.42);
    c+=vec3(3.,2.72,2.49)*key*(.36+.64*bell(s.x/.22));
    c+=vec3(.91,1.21,1.65)*bell((r.x-.79)/(.065+b))*bell((r.y-.29)/.85)*fallstep(-.32,.24,r.z);
    c+=vec3(1.82,1.57,1.4)*bell((r.x+.55)/(.033+b))*fallstep(-.54,-.11,r.z);
    c+=vec3(.29,.27,.26)*bell((r.y+.25+.24*r.x)/.24)*smoothstep(-.5,.86,r.x);
    c+=vec3(.145,.155,.175)*bell((r.y+.71)/.34);
    return c;
}
vec3 metal(vec3 p, vec3 eye,float phase){
    vec3 n=normalAt(p);
    vec3 radial=normalize(vec3(p.x,0.,p.z));
    vec3 t=vec3(-radial.z,0.,radial.x),v=cross(t,n);
    float interior=step(1.85,p.y)*fallstep(-.86,-.36,dot(n,radial))*fallstep(2.51,2.54,p.y);
    vec3 dir=normalize(p-vec3(0,.90,0));
    float stain=fbm(p*6.);
    float grain=vnoise((p+.43*p.zxy)*373.)-.5;
    float brush=vnoise(vec3(p.x*6.,p.y*420.+.52*sin(p.x*18.+p.z*9.),p.z*6.))-.5;
    float worked=0.,ridge=0.;
    if(p.y<2. && p.y>.07){
        HammeredSpec h=hammeredSpec();
        h.spacing=.091; h.ellipse=.065; h.tilt=.13; h.radiusVar=.28; h.radius=.78;
        h.course=.46; h.ridge=.33; h.pile=.012; h.face=.48; h.depthVar=.31;
        h.latMin=-1.04; h.latMax=1.16; h.fade=.24; h.density=1.;
        float e=uCamMode==1?.0011:.002;
        vec3 b=cross(t,dir);
        Hammered m=hammered(dir,h);
        vec2 slope=vec2(hammered(normalize(dir+t*e),h).h-hammered(normalize(dir-t*e),h).h,
                        hammered(normalize(dir+b*e),h).h-hammered(normalize(dir-b*e),h).h);
        worked=-m.h;ridge=m.edge;
        n=normalize(n-(slope.x*t+slope.y*v)*(.0078/(2.*e)));
    }
    vec3 wav=noised(p*13.).yzw*.012+noised(p*51.).yzw*.006;
    n=normalize(n+wav+.029*grain*t+.019*brush*v);
    float oxide=smoothstep(.44,.875,stain+.082*grain+.084*worked-.07*ridge);
    vec3 copper=mix(vec3(.95,.368,.177),vec3(.31,.082,.034),oxide);
    vec3 r=reflect(-eye,n);
    vec3 light=studio(r,.092+.16*oxide+.046*worked,phase);
    float f=pow(1.-sat(dot(n,eye)),5.);
    vec3 color=mix(copper,vec3(.94),f)*light;
    color*=.97+.22*grain+.102*brush+.09*ridge;
    color*=mix(1.,.08+.30*smoothstep(2.35,2.54,p.y),interior);
    return color*(.18+.82*smoothstep(0.,.46,p.y));
}
vec3 sampleScene(vec2 coord){
    float phase=TAU*fract(uTime/3.);
    bool macro=uCamMode==1;
    vec2 uv=(coord-.5*uResolution)*max(3.09/uResolution.y,3.68/uResolution.x)*(macro?.40:1.);
    vec3 eye=normalize(vec3(0,.265,1.));
    vec3 ro=vec3(macro?-.21:0.,macro?1.27:1.24,macro?.83:0.)+eye*5.+vec3(uv.x,uv.y*eye.z,-uv.y*eye.y);
    float end=ro.y/eye.y;
    float t=max(0.,(ro.z-1.015)/eye.z);
    for(int i=0;i<130;i++){
        vec3 p=ro-eye*t;
        if(p.z< -1.015 || t>end)break;
        float d=vessel(p);
        if(d<.00016)return metal(p,eye,phase);
        t+=d*.92;
    }
    vec2 x=(ro-eye*end).xz;
    float radius=length(x);
    float pool=exp(-.15*dot(x+vec2(1.,.8),x+vec2(1.,.8)));
    float shade=smoothstep(.46,1.32,radius)*(.35+.65*smoothstep(.55,1.53,length((x-vec2(.51,-.46))*vec2(.91,1.))));
    float stone=.69+.39*fbm(x*3.)+.21*vnoise(x*154.);
    return vec3(.055,.069,.083)*(.37+.84*pool)*stone*(.044+.956*shade);
}
void main(){
    vec3 c=.5*(sampleScene(gl_FragCoord.xy+vec2(.24,.21))+sampleScene(gl_FragCoord.xy-vec2(.24,.21)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    // Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}
