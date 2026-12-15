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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-07-knurl
// Formed (rolled) knurl on a turned part.
//
// Process: a hardened wheel carrying V-teeth is pressed into a turning blank
// and fed along it. Metal is not cut but displaced: the roots sink below the
// blank diameter, the teeth rise above it, and the band end piles up into a
// slight bulge. Where the wheel was not pressed to full depth the tooth tips
// stay flat (truncated land); the metal that flowed up the flanks rolls over at
// the land edge into a low rim (burr), so the land is very slightly cupped. The
// wheel enters and leaves the band with a shallow taper, so teeth fade out
// into an undercut relief groove; a wheel that loses register on its second
// revolution "double tracks", splitting each tooth with a shallower ghost
// groove. Outside the band the part keeps its turning feed marks.
//
// One groove family, section normal to the grooves (h = 0 is the blank):
//
//          burr rim (on the land only)          pitch
//         _/‾‾‾‾‾‾‾‾\_                     |<---------->|
//        /            \     flank = half tooth angle off vertical
//       /              \         ___
//  ----/----------------\-------/----- blank (h = 0, ~pitch diameter)
//                        \     /
//                         \___/  root radius
//
// Diamond male    = min of two crossing families -> raised truncated pyramids.
// Diamond female  = max of two crossing families -> pockets between ridges.
// Straight/helix  = one family (straight: helix forced to 0).
//
// Coordinates: uv = (circumferential arc length, axial position), in world
// units, so h is a world-unit radial displacement (the tooth geometry is fully
// determined by pitch and tooth angle; there is no separate depth knob). For a
// seamless wrap the circumferential period pitch / cos(helix) must divide the
// circumference: pitch = TAU * R * cos(helix) / N.
//
// Spec ("0 = off": zero switches the feature off; "> 0 required": a scale)
//   kind         KNURL_DIAMOND_MALE | _FEMALE | KNURL_STRAIGHT | KNURL_HELIX
//   pitch        normal distance between grooves of one family, > 0 required
//   helix        groove angle from the axis, rad (0..0.8; 30 deg is standard)
//   toothAngle   included tooth angle, rad (60..100 deg; 90 deg is DIN 82), > 0 required
//   truncation   fraction of full tooth height left unformed as flat land, 0 (sharp) .. 0.6
//   rootRadius   root fillet radius, world units, 0 (sharp V) .. 0.15 pitch
//   burr         rolled rim on the land edge, fraction of tooth height, 0 = off .. 0.1
//   bandStart/End  axial extent of the knurled band (uv.y)
//   runIn        axial length of the depth taper at each band end; 0 = abrupt band (v3: the
//                shortest taper is 0.1 pitch so the field stays continuous; knurlSlope grows)
//   bulge        displaced-metal swell in the taper zone, fraction of height, 0 = off .. 0.3
//   reliefWidth  half-width of the undercut groove centred on each band end, 0 = off
//   reliefDepth  depth of that groove below the blank, 0 = off
//   doubleTrack  depth of the mis-registered second pass, 0 = off .. 1 (full)
//   trackShift   register error of the second pass, fraction of pitch
//   feed         turning feed per revolution on the plain lands, 0 = no turning marks
//   noseRadius   turning tool nose radius (>= feed / 2 for full scallops; 0 = flat)
//   edgeRadius   (v3, appended) rounding of the land edge, world units, 0 = sharp crease .. 0.06 pitch
//   circumference (v3, appended) uv.x period of a closed part (TAU * R), 0 = open; makes
//                the tooth ids wrap so the atan seam does not split a tooth's id
//
// Result
//   h            radial displacement relative to the blank, world units
//   crest, flank, root   tooth zone masks (sum = band; root also covers the relief groove)
//   id           per-tooth hash 0..1 (per groove for single-family kinds)
//   local        tooth-local coordinates, -0.5..0.5 in pitch units of each family
//   band         knurl engagement 0 (plain turned land) .. 1 (full depth)
//
// knurlBound(s) is the max |h|, for `if (d > bound) return d - bound;`.
// knurlSlope(s) is a bound on |grad h| (uv units), for `(d - h) / sqrt(1 + L * L)`.
// knurlTurning() is the feed-scallop helper also used for faces and lands.
//
// v3 changes
//   * The burr was a Gaussian bump centred on the land edge: half of it sat on
//     the flank and drew a second ridge parallel to the land outline (the
//     "inset facet" / double-edged pyramids). It is now a rim on the land side
//     only, decaying inward over a fifth of the land, and the flank meets the
//     land through a C1 round of `edgeRadius` (new, appended field), so each
//     tooth is a clean truncated pyramid with one crisp, slightly rolled edge.
//   * Turning-mark chatter varied per revolution as a step at each cusp (a
//     field discontinuity); it now varies continuously along the axis.
//   * Relief groove walls keep the floor's slope 2 depth / width; that slope
//     enters knurlSlope() (v2 scene used 1.8, the green ring in its check).
//   * knurlSlope() added; knurlBound() also covers the relief floor and burr.
//   * circumference (appended) wraps the tooth ids on a closed part.
//   * runIn = 0 no longer makes a height step at the band ends (a field
//     discontinuity, lipMax 2.0): the shortest taper is 0.1 pitch. That steep
//     taper raises knurlSlope() to ~3, so it costs march speed.
//   * Defaults: truncation .16 (was .22), burr .04, bulge .12, runIn .1,
//     relief groove .035 x .014 (wall slope .8).
// Supported extremes: as listed above. Slope bound L = knurlSlope(s) (about
// 1.4 at 90 deg teeth with the default taper); use STEP_SCALE <= 0.9 / sqrt(1 + L * L)
// on the raw `d - h`, or divide by sqrt(1 + L * L) and use STEP_SCALE 0.9.
//
// Cost: 2 profile evaluations (4 with double tracking), 2 hashes for the
// turning chatter, 1 hash for the tooth id. No noise.

const int KNURL_DIAMOND_MALE = 0;
const int KNURL_DIAMOND_FEMALE = 1;
const int KNURL_STRAIGHT = 2;
const int KNURL_HELIX = 3;

struct KnurlSpec {
    int   kind;
    float pitch, helix, toothAngle, truncation, rootRadius, burr;
    float bandStart, bandEnd, runIn, bulge, reliefWidth, reliefDepth;
    float doubleTrack, trackShift;
    float feed, noseRadius;
    float edgeRadius, circumference;
};

KnurlSpec knurlSpec() {
    KnurlSpec s;
    s.kind = KNURL_DIAMOND_MALE;
    s.pitch = .08;          s.helix = radians(30.);  s.toothAngle = radians(90.);
    s.truncation = .16;     s.rootRadius = .006;     s.burr = .04;
    s.bandStart = 0.;       s.bandEnd = 1.;          s.runIn = .1;
    s.bulge = .12;          s.reliefWidth = .035;    s.reliefDepth = .014;
    s.doubleTrack = 0.;     s.trackShift = .3;
    s.feed = .006;          s.noseRadius = .02;
    s.edgeRadius = .0025;   s.circumference = 0.;
    return s;
}

struct Knurl { float h, crest, flank, root, id; vec2 local; float band; };

// Feed scallops of a turning tool: 0 at the bottom of the nose-radius arc,
// rising to the cusp f^2 / 8r. The depth of cut chatters slowly along the axis
// (continuous, so the cusps between passes stay continuous).
float knurlTurning(float axial, float feed, float noseRadius) {
    if (feed <= 0.) return 0.;
    float k = axial / feed, x = (fract(k) - .5) * feed;
    float c = floor(k * .37), j = mix(hash11(c), hash11(c + 1.), smoothstep(0., 1., fract(k * .37)));
    // max(): a nose narrower than half the feed leaves flat-topped cusps, not NaN.
    return (noseRadius - sqrt(max(noseRadius * noseRadius - x * x, 0.))) * (.75 + .5 * j);
}

// Tooth geometry shared by both families, hoisted out of the per-family work.
struct KnurlTooth { float sinA, cosA, cotA, rho, top, land, apex, rim, rimW, er; };

KnurlTooth knurl_tooth(KnurlSpec s) {
    KnurlTooth t;
    float a = .5 * s.toothAngle;
    t.sinA = sin(a); t.cosA = cos(a); t.cotA = t.cosA / max(t.sinA, 1e-4);
    t.rho  = min(s.rootRadius, .2 * s.pitch);
    t.apex = .5 * s.pitch * t.cotA - t.rho * (1. / t.sinA - 1.);   // sharp-tip height above root bottom
    t.top  = t.apex * (1. - s.truncation);                           // land height above root bottom
    t.land = (t.top + t.rho * (1. / t.sinA - 1.)) / max(t.cotA, 1e-4);   // g where the flank reaches the land
    float lh = .5 * s.pitch - t.land;                                // land half-width
    t.rim  = s.burr * t.apex * sat(lh / (.15 * s.pitch));            // rim height (shrinks with a vanishing land)
    t.rimW = max(.35 * lh, 1e-5);                                    // rim decay into the land
    t.er   = s.edgeRadius;
    return t;
}

// Height above the root bottom at distance g (0 .. pitch/2) from the root
// centre: circular root fillet tangent to straight flanks (C1 at g = rho cos a),
// then the land (with its rim) joined to the flank by a C1 round.
float knurl_profile(float g, KnurlTooth t) {
    float gt = t.rho * t.cosA;
    float flank = g > gt ? g * t.cotA - t.rho * (1. / t.sinA - 1.) : t.rho - sqrt(max(t.rho * t.rho - g * g, 0.));
    float e = max(g - t.land, 0.) / t.rimW;
    float land = t.top + t.rim * exp(-e * e);                        // rim fades ~2 rimW inside the edge
    // Polynomial smin; the blend width is the edge radius measured on the slope.
    float k = t.er * 2.;
    return k > 0. ? smin(flank, land, k) : min(flank, land);
}

// One groove family at family coordinate w (crest at integer w), with the
// ghost groove of a second, mis-registered pass.
float knurl_family(float w, KnurlSpec s, KnurlTooth t) {
    float g = (.5 - abs(fract(w + .5) - .5)) * s.pitch;
    float h = knurl_profile(g, t);
    if (s.doubleTrack > 0.) {
        float h2 = knurl_profile((.5 - abs(fract(w + .5 + s.trackShift) - .5)) * s.pitch, t);
        h = min(h, t.top - s.doubleTrack * (t.top - h2));
    }
    return h;
}

float knurlBound(KnurlSpec s) {
    KnurlTooth t = knurl_tooth(s);
    float blank = .5 * t.top;
    float turn = s.feed > 0. && s.noseRadius > 0. ? 1.25 * min(s.noseRadius, .125 * s.feed * s.feed / s.noseRadius) : 0.;
    return max(t.top * (1. + s.bulge) + t.rim - blank, blank + s.reliefDepth) + turn;
}

// Bound on |grad h| in uv units: the flank (cot of the half angle) plus the
// band taper (relative height and bulge over runIn), the rim, and the relief wall.
float knurlSlope(KnurlSpec s) {
    KnurlTooth t = knurl_tooth(s);
    float taper = 1.5 / max(s.runIn, .1 * s.pitch) * (.5 * t.top + s.bulge * t.top * PI);
    float rimS = t.rim * .86 / t.rimW;
    float wall = s.reliefWidth > 0. ? 2. * s.reliefDepth / s.reliefWidth : 0.;
    return max(max(t.cotA, rimS), wall) + taper;
}

Knurl knurl(vec2 uv, KnurlSpec s) {
    KnurlTooth t = knurl_tooth(s);
    // Formed knurl conserves volume: the blank sits about half way up the tooth.
    float blank = .5 * t.top;

    Knurl r;
    float runIn = max(s.runIn, .1 * s.pitch);                             // abrupt band = steepest taper, never a step
    r.band = smoothstep(s.bandStart, s.bandStart + runIn, uv.y) * fallstep(s.bandEnd - runIn, s.bandEnd, uv.y);

    float beta = s.kind == KNURL_STRAIGHT ? 0. : s.helix;
    vec2 nA = vec2(cos(beta), -sin(beta)) / s.pitch, nB = vec2(nA.x, -nA.y);
    vec2 w = vec2(dot(uv, nA), dot(uv, nB));

    float hA = knurl_family(w.x, s, t), hT = hA, gov = w.x;
    if (s.kind == KNURL_DIAMOND_MALE || s.kind == KNURL_DIAMOND_FEMALE) {
        float hB = knurl_family(w.y, s, t);
        bool male = s.kind == KNURL_DIAMOND_MALE;
        bool pickB = male ? hB < hA : hB > hA;
        hT = pickB ? hB : hA;
        gov = pickB ? w.y : w.x;
        // Male teeth are centred on integer lattice points, female pockets between them.
        vec2 c = male ? floor(w + .5) : floor(w) + .5;
        r.local = w - c;
        // Ids repeat around a closed part: one turn shifts c by (N, N).
        if (s.circumference > 0.) {
            float N = max(floor(s.circumference * cos(beta) / s.pitch + .5), 1.);
            c = vec2(mod(c.x + c.y, 2. * N), c.x - c.y);
        }
        r.id = hash12(c);
    } else {
        float c = floor(w.x + .5);
        r.local = vec2(w.x - c, dot(uv, vec2(sin(beta), cos(beta))) / s.pitch);
        if (s.circumference > 0.) c = mod(c, max(floor(s.circumference * cos(beta) / s.pitch + .5), 1.));
        r.id = hash11(c * 1.618 + 3.1);
    }

    // Zones of the governing family, from the distance to its root centre.
    float g = (.5 - abs(fract(gov + .5) - .5)) * s.pitch;
    float zoneW = max(.04 * s.pitch, t.er);                          // antialias width of zone edges
    float crest = smoothstep(t.land - zoneW, t.land + .5 * zoneW, g);
    float root  = fallstep(.5 * t.rho * t.cosA, t.rho * t.cosA + zoneW, g);

    float rel = hT - blank;
    r.h = rel * r.band
        + s.bulge * t.top * sin(PI * r.band)                       // displaced metal piles up in the taper
        + (1. - r.band) * knurlTurning(uv.y, s.feed, s.noseRadius);

    // Undercut relief groove on each band end: parabolic floor continued by
    // straight walls of the same slope (C1, bounded slope), so it cuts teeth
    // and bulge alike without a height step.
    float relief = 0.;
    if (s.reliefWidth > 0. && s.reliefDepth > 0.) {
        float e = min(abs(uv.y - s.bandStart), abs(uv.y - s.bandEnd)) / s.reliefWidth;
        relief = sat(1. - e * e);
        r.h = min(r.h, s.reliefDepth * (e < 1. ? e * e - 1. : 2. * (e - 1.)));
    }

    r.crest = crest * r.band;
    r.root  = max(root * r.band, smoothstep(0., .3, relief));
    r.flank = max(r.band - r.crest - root * r.band, 0.) * (1. - r.root);
    return r;
}

// Inspection host | turned stainless collar, stationary on a graphite surface
// Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime, uOpen, uLoop;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
KnurlSpec spec;
float pixel;
const float H=.735;
float sq(float v){return v*v;}
vec2 wrapUV(vec3 p){return vec2(atan(p.x,p.z+1e-8),p.y);}
float body(vec3 p){
    float r=length(p.xz), y=abs(p.y);
    float cap=y-H;
    float d=max(cap,r-1.029);
    if(d>.055)return d;
    float outer=r-1.;
    if(y<.59 && r>.9) outer-=knurl(wrapUV(p),spec).h;
    float side=smax(outer,(r-1.+cap+.057)*.707107,.009);
    side=smax(side,cap,.009);
    // Through bore and spotface, with separate chamfers at both mouths.
    float bore=smax(.412-r,(.412-r+p.y-.647+.026)*.707107,.005);
    float recess=smin(.566-r,p.y-.647,.009);
    recess=smax(recess,min((.566-r+cap+.021)*.707107,p.y-.68),.005);
    return max(side,max(bore,recess));
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(max(.00068,.57*pixel),0);
    return normalize(vec3(body(p+e.xyy)-body(p-e.xyy),body(p+e.yxy)-body(p-e.yxy),body(p+e.yyx)-body(p-e.yyx)));
}
float lobe(vec3 r,vec3 axis,float width,float height){
    vec3 a=normalize(axis), b=normalize(cross(a,vec3(0,1,0)));
    return exp(-sq(dot(b,r)/width)-sq(dot(cross(b,a),r)/height))*smoothstep(.02,.65,dot(r,a));
}
vec3 room(vec3 r,vec3 p,float blur){
    vec3 q=normalize(r+.33*p);
    float k=uLightMode==2?1.3:uLightMode==3?2.78:0.;
    q.xz=rot2(k)*q.xz;
    vec3 c=mix(vec3(.026,.031,.04),vec3(.15,.19,.24),smoothstep(-.4,.85,q.y));
    c+=vec3(2.65,2.43,2.06)*lobe(q,vec3(-1,.64,.32),.39+blur,.76);
    c+=vec3(1.1,1.52,2.)*lobe(q,vec3(.91,.29,-.55),.14+blur,.85);
    c+=vec3(.55,.69,.9)*lobe(q,vec3(.54,-.23,1),.1+blur,.66);
    c+=vec3(1.9,2.1,2.4)*lobe(q,vec3(-.31,.54,-1),.8,.16+blur);
    c+=vec3(.71,.57,.4)*lobe(q,vec3(-1,-.45,-.4),.5,.24);
    return c;
}
vec3 metal(vec3 p,vec3 eye){
    float r=length(p.xz);
    vec3 radial=vec3(p.x,0,p.z)/r, tangent=vec3(-radial.z,0,radial.x);
    vec3 n=normalAt(p);
    vec2 uv=wrapUV(p);
    Knurl tooth=knurl(uv,spec);
    float band=r>.9?tooth.band:0.;
    float face=smoothstep(.83,.99,abs(n.y))*(1.-band);
    float cut=mix(p.y,r,face);
    float grain=vnoise(p*318.)-.5;
    float tool=.65*(vnoise(vec2(cut*137.,.5))-.5)+.35*(vnoise(vec2(cut*345.,p.x*3.))-.5);
    float feed=sin(TAU*cut/.006)*fallstep(.001,.003,pixel/mix(1.,max(.1,eye.y),face));
    // Burnishing follows the active die edge, with short, broken striations.
    vec2 w=tooth.local;
    if(abs(w.y)>abs(w.x))w=w.yx;
    vec2 track=w*vec2(37.,4.)+tooth.id*69.;
    float roll=.65*vnoise(track)+.35*vnoise(track*1.86)-.5;
    float polish=smoothstep(.58,.89,vnoise(p*22.)+.23*grain)*band;
    float stain=vnoise(p*12.)-.5;
    vec3 slope=mix(vec3(0,1,0),radial,face)*(.125*tool+.029*feed);
    slope=mix(slope,tangent*(.078*roll+.035*(tooth.id-.5)),band);
    vec3 ns=normalize(n+slope+.022*grain*vec3(1,-1,.3));
    vec3 refl=reflect(-eye,ns);
    float rough=.05+.052*stain+.018*grain+.045*band-.025*polish;
    vec3 env=room(refl,p,rough);
    // The adjacent flanks occlude large portions of the reflected hemisphere.
    float visible=1.;
    for(int i=1;i<=5;i++){
        float t=.006*float(i*i);
        visible=min(visible,smoothstep(-.12,.19,body(p+.001*n+t*refl)/t));
    }
    float inside=1.-smoothstep(.56,.59,r);
    float occlusion=1.-.53*tooth.root*step(.9,r)-.27*band*(1.-tooth.crest);
    occlusion*=1.-.43*band*fallstep(-.018,.015,tooth.h);
    occlusion*=mix(1.,.18+.62*exp(4.*(p.y-H)),inside);
    float az=uLightMode==2?1.3:uLightMode==3?2.78:0.;
    vec3 lamp=vec3(-1,.98,.5);
    lamp.xz=rot2(-az)*lamp.xz;
    vec3 halfV=normalize(eye+normalize(lamp-.28*p));
    vec3 halfB=normalize(eye+normalize(vec3(.85,.72,-1.)-.22*p));
    float sheen=exp(-sq(dot(tangent,halfV)/.125)-sq(dot(radial,halfV)/.82));
    float blue=exp(-sq(dot(tangent,halfB)/.107)-sq(dot(radial,halfB)/.65));
    env=mix(env,.28*env+vec3(1.75,1.55,1.33)*sheen+vec3(.7,.93,1.21)*blue,face);
    float variation=mix(.48*tool+.085*feed,.33*roll+.24*(tooth.id-.5)+.14*polish,band)+.15*grain+.21*stain;
    vec3 steel=mix(vec3(.57,.605,.64),vec3(.94),pow(sat(1.-dot(ns,eye)),5.));
    vec3 light=env*(.16+.84*visible)+.036+.07*sat(dot(n,normalize(lamp)));
    return steel*light*occlusion*(1.+variation+.48*tooth.crest*band);
}
vec3 samplePart(vec2 xy,vec3 eye,vec3 right){
    vec3 target=uCamMode==1?vec3(.18,.26,.91):vec3(0);
    vec3 ro=target+right*xy.x+cross(eye,right)*xy.y+eye*4.;
    vec3 rd=-eye;
    float floorT=(ro.y+H)/eye.y;
    float b=dot(ro.xz,rd.xz),a=dot(rd.xz,rd.xz);
    float disc=b*b-a*(dot(ro.xz,ro.xz)-sq(1.03));
    float t=max((ro.y-H)/eye.y,(-b-sqrt(max(0.,disc)))/a);
    float stop=min(floorT,(-b+sqrt(max(0.,disc)))/a);
    for(int i=0;i<155;i++){
        if(t>stop || disc<0.)break;
        vec3 p=ro+t*rd;
        float d=body(p);
        if(d<.000075)return metal(p,eye);
        t+=d*(abs(p.y)<.59 && length(p.xz)>.9?.51:.89);
    }
    vec2 f=(ro+rd*floorT).xz;
    float radius=length(f);
    float az=uLightMode==2?1.3:uLightMode==3?2.78:0.;
    vec2 q=rot2(az)*f;
    float along=clamp(dot(q,vec2(.8,-.4)),0.,1.5);
    float shadow=smoothstep(.91-.22*along,1.06+.24*along,length(q-vec2(1,-.5)*along));
    float contact=smoothstep(.91,1.56,radius);
    float textureLevel=.83+.19*vnoise(f*6.)+.18*vnoise(f*110.);
    return vec3(.037,.045,.061)*textureLevel*(.15+.85*contact)*(.29+.71*shadow)*(.45+.85*exp(-.17*dot(q+1.,q+1.)));
}
void main(){
    spec=knurlSpec();
    spec.circumference=TAU;
    spec.pitch=TAU*cos(spec.helix)/44.;
    spec.bandStart=-.532; spec.bandEnd=.532;
    spec.runIn=.084; spec.reliefDepth=.022; spec.reliefWidth=.038;
    spec.truncation=.206; spec.edgeRadius=.004; spec.rootRadius=.009;
    float phase=TAU*fract(uTime/3.);
    float yaw=.208*sin(phase), elev=.296-.083*cos(phase);
    vec3 eye=vec3(sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev));
    vec3 right=vec3(cos(yaw),0,-sin(yaw));
    pixel=max(2.43/uResolution.x,2.47/uResolution.y)*(uCamMode==1?.39:1.);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(.463648)*(vec2(i%2,i/2)-.5)*.55;
        c+=samplePart((gl_FragCoord.xy-.5*uResolution+offset)*pixel,eye,right)*.25;
    }
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
