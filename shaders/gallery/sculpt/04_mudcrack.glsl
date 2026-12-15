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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-04-mudcrack
// =============================================================================
// 04 · mudCrack — desiccation cracks in a drying mud layer, curled edges, peeling skin
// =============================================================================
// Process. A mud layer of fixed thickness dries on a firm substrate. Shrinkage
// tension is relieved first by a coarse polygonal network of primary cracks that
// run through the whole layer down to the substrate. Each plate keeps drying and
// splits again; every later crack runs until it meets an earlier one, so
// generation 2 terminates on generation 1 (T-junctions) and generation 3 on both,
// each narrower and shallower. All plates keep their top on the same datum (the
// old water-laid surface): plates are never stacked. The top dries faster than
// the base, so each plate dishes slightly, its edges lifting a few mm. The fine
// clay skin on top peels near crack edges into thin curled flakes that stay
// attached on their inner side and lift clear of the plate toward the crack.
// Crack mouths crumble into a small bevel; floors keep a little debris.
//
// Section across one crack (e = distance to the crack centreline):
//
//     curl ↗           flake (thin sheet, attached at e = flakeReach)
//    ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾╭──────╮___
//    plate top (datum 0)‾‾‾‾‾‾╲  ╲  ← bevel (shoulder), slope .35·wallSlope
//                              │     ← steep wall, slope wallSlope
//                              ╰___  ← floor at −D (gen 1: substrate, −thickness)
//
// Geometry is an intersection of half-space-like terms, each a 1-Lipschitz
// signed distance bound (normalised by its own slope): the plate top, and one
// "cut" per generation = union(floor, intersection(steep wall, bevel)). Smooth
// max rounds shoulders (crumble), smooth min rounds floors (floorV); both keep
// the bound. The flake sheet is unioned on. So mudCrackDist() needs no small
// STEP_SCALE: it is a conservative distance (STEP_SCALE .9).
//
// Termination: generation n+1 is a Voronoi pattern re-seeded per generation-n
// cell, so it jumps across a generation-n border; there the older cut is at its
// floor −D_n < −D_{n+1}, so the jump is hidden in the surface, and the field
// term of the younger cut is clamped by the distance to that border (a bound
// that stays valid on both sides).
//
// v3 changes (from v2):
//   · All lengths and heights are in gen-1 cell units (a primary plate is ~1
//     across); h is no longer "height units with D1 = 1". Scale uniformly:
//     world = S · cells. New fields `thickness` (layer = gen-1 crack depth) and
//     `wallSlope` fix the crack proportions instead of the caller's height scale.
//   · Plates no longer stack: v2 added a per-plate dish of up to .8·D1 and depth
//     max'ed shoulder drops, so plates sat in tiers. Now every plate top is the
//     datum + a small edge curl (`curl`, cells).
//   · Crack section = flat/rounded floor + steep wall + small bevel, width and
//     depth by generation (v2: quartic wall, shoulder drop up to 20% of D).
//   · `flake` is now the skin thickness; `flakeCover` the fraction of crack edges
//     whose skin stays down; new `flakeLift`, `flakeReach` shape the curled
//     sheets. Flakes are true overhangs: only mudCrackDist() renders them;
//     mudCrack().h reports the top of the sheet.
//   · `shoulder` = bevel width as a fraction of the mouth half-width; `crumble`
//     = shoulder rounding radius in W; `chip` varies the bevel along the crack.
//   · `pits` are spherical dents (raindrop / gas pits), `pitDepth` their depth.
//   · New entry point mudCrackDist(vec3 p, spec): 3D bound, p.y = height (cells).
//   · New result fields: base (plate-body height, no flake), lift, floor.
//
// Spec (MudCrackSpec) — cells unless noted.                default  supported
//   warp        crack wander, domain warp                  .2       0 .. .3
//   width       gen-1 crack half-width at the mouth         .022     >0 .. .06
//   genScale    cell-size ratio between generations, > 0    2.4      1.8 .. 4
//   falloff     (width, depth) ratio per generation         (.55,.55) 0 (=gen 1 only) .. .8
//   widthVar    along-crack width variation                 .35      0 .. .8
//   floorV      floor-corner rounding, fraction of D        .5       0 .. 1
//   crumble     shoulder rounding radius, in W              .5       0 .. 1.5
//   shoulder    bevel width, fraction of W                  .3       0 .. 1
//   chip        bevel variation along the crack             .5       0 .. 1
//   curl        plate edge lift                             .012     0 .. .03
//   curlVar     curl amplitude variation                    .6       0 .. 1
//   flake       skin (flake) thickness                      .004     0 .. .01
//   flakeCover  fraction of crack edges with skin down      .7       0 .. 1 (1 = no flakes)
//   pits        pit probability per pit cell                .05      0 .. .3
//   pitDepth    pit depth                                   .004     0 .. .012
//   ripple      ripple-mark amplitude                       .0004    0 .. .0015
//   thickness   layer thickness = gen-1 crack depth         .07      0 .. .15
//   wallSlope   steep-wall slope (rise / run), > 0          5        1 .. 8
//   flakeLift   rise of a flake's free end                  .028     0 .. .05
//   flakeReach  flake length from the crack centreline      .09      >0 .. .2
// Every amount accepts 0 (off). thickness 0 leaves a flat (curled) plain.
//
// Result (MudCrack)
//   h      top surface height (cells): plate tops ≈ 0 (+ curl), gen-1 floor −thickness
//   plate  plate id 0..1 (finest plate, bounded by gen 1–2 cracks)
//   gen    generation of the dominant crack here, 1..3
//   edge   distance to the nearest crack centreline (cells)
//   crack  0..1 depth below the datum / thickness
//   lip    0..1 crumbled bevel
//   curl   0..1 plate curl lift;  flake  0..1 peeled skin (sheet lifted / scar)
//   pit    0..1 pit mask;  base  plate-body height (below a flake: the scar)
//   lift   gap between the plate body and the flake sheet bottom
//   floor  0..1 on a crack floor
//
// Cost: 3 voronoi2 + 8 vnoise per call, +1 hash32 for pits. A view of the scene
// at 2400×1800 draws in ~1.1 s (v2 3.3 s).
// Marching: mudCrackDist() is a conservative bound, STEP_SCALE .9. The heightfield
// h has wall slope `wallSlope`·(1 + 3.2·warp); a caller using p.y − h needs to
// divide by sqrt(1 + L²) with that L (mudCrackSlope()).
// =============================================================================

struct MudCrackSpec {
    float warp, width, genScale;
    vec2 falloff;
    float widthVar, floorV, crumble, shoulder, chip;
    float curl, curlVar, flake, flakeCover, pits, pitDepth, ripple;
    float thickness, wallSlope, flakeLift, flakeReach, grain;
};

MudCrackSpec mudCrackSpec() {
    return MudCrackSpec(.2, .022, 2.4, vec2(.55, .55), .35, .5, .35, .18, .5,
                        .012, .6, .004, .7, .05, .004, .0004,
                        .07, 5., .028, .09, .0007);
}

struct MudCrack { float h, plate, gen, edge, crack, lip, curl, flake, pit, base, lift, floor; };

// Bound on |grad e| for the warped Voronoi edge distances (cells per cell).
float mudCrack_Le(MudCrackSpec s) { return 1. + 3.2 * s.warp; }
// Steepest slope of the heightfield h (for callers marching p.y - h).
float mudCrackSlope(MudCrackSpec s) { return s.wallSlope * mudCrack_Le(s); }

float mudCrack_smin(float a, float b, float k) {
    if (k <= 0.) return min(a, b);
    float h = max(k - abs(a - b), 0.) / k;
    return min(a, b) - h * h * k * .25;
}
float mudCrack_smax(float a, float b, float k) { return -mudCrack_smin(-a, -b, k); }

const float MUDCRACK_BEVEL = .35;           // bevel slope / wall slope
const float MUDCRACK_CLIP = .55;            // flake sheets reach to this fraction of W from a crack centreline
const float MUDCRACK_GAP = .0035;           // skin crack between flake chips, cells
const float MUDCRACK_GN = 9.6;              // |grad| bound of the flake-patch noise vnoise(4.5 uv): 1.5 · 4.5 · sqrt 2
const float MUDCRACK_CHIPCURL = .3;         // chip edge-curl reach, fraction of the chip size
const float MUDCRACK_SCAR = .01;            // scar ramp width, cells

// Everything both entry points share.
struct MudCrackCore {
    vec3 e, W, D, k, sh;   // edge distance, mouth half-width, depth, crumble radius, bevel per generation
    vec3 gW, gB;           // gradient bounds of W and of W + sh
    vec3 lim;              // distance bound to the border where each generation's pattern is re-seeded
    float plate, top, curl, fe, w, tk, lift, fclip, nb, kf, debris;
};

MudCrackCore mudCrack_core(vec2 uv, MudCrackSpec s) {
    MudCrackCore c;
    float Le = mudCrack_Le(s);
    // Two warp octaves: the low one bends whole cracks, the faint high one keeps them from looking ruled.
    vec2 w = uv + s.warp * (vec2(vnoise(uv * 1.3), vnoise(uv * 1.3 + 17.)) - .5) * 2.;
    w += .1 * s.warp * (vec2(vnoise(uv * 5.1 + 3.), vnoise(uv * 5.1 + 9.)) - .5);

    vec3 v1 = voronoi2(w, .85), pl = v1;
    c.e = vec3(v1.x, 8., 8.);
    c.lim = vec3(1e3, v1.x / Le, v1.x / Le);
    bool gens = s.falloff.x > 0. && s.falloff.y > 0.;
    if (gens) {
        float g = max(s.genScale, 1e-3);
        vec2 w2 = w * g + v1.z * 31.7;
        pl = voronoi2(w2, .9);
        vec3 v3 = voronoi2(w2 * g + pl.z * 17.3, .9);
        c.e.yz = vec2(pl.x / g, v3.x / (g * g));
        c.lim.z = min(v1.x, c.e.y) / Le;
    }
    c.plate = pl.z;

    float pulse = 1. + s.widthVar * (2. * vnoise(uv * 3.7 + 5.) - 1.);
    vec2 f = s.falloff;
    vec3 fw = vec3(1., f.x, f.x * f.x);
    c.W = s.width * pulse * fw;
    c.D = s.thickness * vec3(1., f.y, f.y * f.y);
    float chunk = vnoise(mat2(31., 22., -22., 31.) * uv * .25);
    c.sh = c.W * s.shoulder * (1. + s.chip * (2. * chunk - 1.));
    // Gen-3 cracks are young and incomplete: where the skin still holds, the mouth
    // closes to a negative width, i.e. the cut stays below the plate top and the
    // crack ends (on an older crack, or in nothing).
    float young = smoothstep(.25, .65, vnoise(uv * 3.1 + 11.));
    float shut = (s.curl + abs(s.ripple)) / (MUDCRACK_BEVEL * max(s.wallSlope, 1e-3)) + .002;
    float w3 = c.W.z, sh3 = c.sh.z;
    c.W.z = mix(-shut, w3, young);
    c.sh.z *= young;
    // Gradient bounds of W and W + sh (the cut terms are normalised with them): pulse noise
    // 1.5·3.7·sqrt2·2 = 15.7, chunk noise 1.5·9.5·sqrt2 = 20, young 1.5/.4·1.5·3.1·sqrt2 = 24.7.
    c.gW = s.width * s.widthVar * 15.7 * fw;
    c.gW.z += (w3 + shut) * 24.7;
    c.gB = c.gW * (1. + s.shoulder * (1. + s.chip)) + max(c.W, 0.) * s.shoulder * s.chip * 40.;
    c.gB.z += sh3 * 24.7;
    c.k = s.crumble * max(c.W, 0.);
    c.kf = s.floorV;
    c.debris = .02 * s.thickness * (vnoise(uv * 30.) - .5);

    // Plate top: datum 0 + dish (edges lift toward the bounding gen-1/2 cracks) + ripple marks.
    c.fe = gens ? min(c.e.x, c.e.y) : c.e.x;
    float amp = 1. - s.curlVar * vnoise(uv * 1.7 + 23.);
    c.curl = amp * exp(-c.fe / .08);
    c.top = s.curl * c.curl;
    if (s.ripple != 0.) c.top += s.ripple * sin(dot(uv, vec2(22., 13.)) + 3. * vnoise(uv * 2.3));

    // Peeling skin. In patches along crack edges (noise n > thr, set by flakeCover; within
    // flakeReach of a gen-1/2 crack) the clay skin (thickness `flake`) has come loose and broken
    // into small polygonal chips (Voronoi of ~1.1·flakeReach, re-seeded per plate) separated by
    // MUDCRACK_GAP. Each chip is a sheet over a scar of depth tk = flake; most curl up, their
    // bottom lifted by `lift`, rising toward the crack (q²) from flakeReach, where they are flush
    // with the intact skin. fclip (<= 0 inside) clips the sheets laterally: patch edge, reach,
    // chip gap, short of each crack's centreline. The scar ramps in over MUDCRACK_SCAR inside
    // the patch edge and the reach (|grad tk| <= flake / MUDCRACK_SCAR), where the sheet covers it.
    c.w = 0.; c.tk = 0.; c.lift = 0.; c.fclip = 1e3; c.nb = 1e3;
    if (s.flake > 0. && s.flakeCover < 1. && s.flakeReach > 0.) {
        float thr = 1. - .85 * (1. - s.flakeCover);
        float n = vnoise(uv * 4.5 + 7.);
        c.fclip = max((thr - n) / MUDCRACK_GN, (c.fe - s.flakeReach) / Le);
        if (c.fclip < .02) {
            // Inside this band the sheet's shape (lift) is extended continuously past the patch edge
            // and the reach, so the clipped sheet term has no false zero set at the clip boundary;
            // the clip terms are capped at .02 so fclip is continuous where the band starts.
            // Lift is continuous across chips (it depends on the chip-border distance e4, which is
            // continuous): each chip dishes up at its own edges, more toward the crack.
            float CS = 1.1 * s.flakeReach, e4 = voronoi2(w / CS + c.plate * 13.1, .9).x * CS;
            float o = (MUDCRACK_GAP - e4) / Le;
            for (int i = 0; i < 3; i++) if (c.e[i] < 7.) {
                float cw = i < 2 ? max(MUDCRACK_CLIP * c.W[i], MUDCRACK_GAP) : MUDCRACK_CLIP * c.W[i];
                o = max(o, min((cw - c.e[i]) / (Le + MUDCRACK_CLIP * c.gW[i]), c.lim[i]));
            }
            c.fclip = max(c.fclip, min(o, .02));
            // The other plate's sheets (re-seeded chips, other lift) lie across a crack.
            c.nb = (c.fe + max(MUDCRACK_CLIP * (c.e.y < 7. ? c.W.y : c.W.x), MUDCRACK_GAP)) / (Le + MUDCRACK_CLIP * c.gW.x);
            float q = sat(1. - c.fe / s.flakeReach);
            float amp = .35 + .65 * vnoise(uv * 9. + 3.);
            c.lift = s.flakeLift * amp * q * q * (.3 + .7 * exp(-e4 / (MUDCRACK_CHIPCURL * CS)));
            if (n > thr && c.fe < s.flakeReach) {
                c.w = 1.;
                c.tk = s.flake * sat(min((n - thr) / MUDCRACK_GN, (s.flakeReach - c.fe) / Le) / MUDCRACK_SCAR);
            }
        }
    }
    return c;
}

// Height-space profile of one generation's cut: floor, steep wall, bevel.
float mudCrack_profile(float e, float W, float D, float sh, float S, float kf) {
    float wall = min(S * (e - W), MUDCRACK_BEVEL * S * (e - W - sh));
    return mudCrack_smax(-D, wall, kf * D);
}

// Distance-bound version: union(floor, wall ∩ bevel), each term normalised by its slope
// (wall slope · (|grad e| + |grad W|)).
float mudCrack_cut(float y, float e, float W, float D, float sh, float S, float Le, float gW, float gB, float kf, float lim) {
    float sb = MUDCRACK_BEVEL * S;
    float steep = (y - S * (e - W)) / sqrt(1. + S * S * (Le + gW) * (Le + gW));
    float bev = (y - sb * (e - W - sh)) / sqrt(1. + sb * sb * (Le + gB) * (Le + gB));
    float d = mudCrack_smin((y + D) / 1.005, max(steep, bev), kf * D);   // 1.005: floor debris slope <= .09
    return min(d, lim);
}

MudCrack mudCrack(vec2 uv, MudCrackSpec s) {
    MudCrackCore c = mudCrack_core(uv, s);
    MudCrack r;
    float S = max(s.wallSlope, 1e-3);
    float base = c.top - c.tk;
    vec3 cp = vec3(8.);
    for (int i = 0; i < 3; i++) {
        if (c.e[i] > 7.) continue;
        cp[i] = mudCrack_profile(c.e[i], c.W[i], c.D[i], c.sh[i], S, c.kf) + (i == 0 ? c.debris : 0.);
        base = mudCrack_smin(base, cp[i], c.k[i]);
    }
    r.base = base;
    r.plate = c.plate;
    r.edge = min(c.e.x, min(c.e.y, c.e.z));
    r.gen = cp.x <= min(cp.y, cp.z) ? 1. : (cp.y <= cp.z ? 2. : 3.);
    r.crack = s.thickness > 0. ? sat(-base / s.thickness) : 0.;
    r.lip = 0.;
    r.floor = 0.;
    for (int i = 0; i < 3; i++) {
        if (c.e[i] > 7. || c.sh[i] <= 0.) continue;
        float dj = .54 * S * c.sh[i];                       // bevel depth (bevel/wall junction)
        float b = sat(1. - abs(-cp[i] - .5 * dj) / (.5 * dj));
        r.lip = max(r.lip, b * fallstep(0., .004, cp[i] - base));
        if (c.D[i] > 0.) r.floor = max(r.floor, smoothstep(.8, .97, -cp[i] / c.D[i]) * fallstep(0., .004, cp[i] - base));
    }
    r.curl = c.curl;
    r.flake = c.w;
    r.lift = c.lift;
    r.h = base;
    if (c.fclip <= 0.) r.h = max(base, c.top + c.lift);                     // top of the flake sheet

    // Pits: one candidate per cell, radius ≤ .3 cell, centre jitter ±.15: the own cell suffices.
    r.pit = 0.;
    if (s.pits > 0. && s.pitDepth > 0.) {
        const float PC = .11;
        vec2 pc = uv / PC, pi = floor(pc);
        vec3 ph = hash32(pi + 3.7);
        if (ph.z < s.pits) {
            float R = PC * (.14 + .14 * hash12(pi + 9.1));
            float dep = min(s.pitDepth, .9 * R) * sat((c.fe - max(s.flakeReach, .05)) / .05);
            float rho = length(pc - pi - .5 - .3 * (ph.xy - .5)) * PC;
            float cap = sqrt(max(R * R - rho * rho, 0.)) - (R - dep);
            r.pit = dep > 0. ? sat(cap / dep) : 0.;
            r.h -= max(cap, 0.);
            r.base -= max(cap, 0.);
        }
    }
    return r;
}

// Conservative signed distance (cells) to the mud for a point p (p.xz = uv, p.y = height).
float mudCrackDist(vec3 p, MudCrackSpec s) {
    float hiTop = s.curl + abs(s.ripple) + s.flakeLift + s.flake + .01;
    if (p.y > hiTop + .1) return p.y - hiTop;
    MudCrackCore c = mudCrack_core(p.xz, s);
    float Le = mudCrack_Le(s), S = max(s.wallSlope, 1e-3);
    // Slope bounds. Top: curl dish (edge distance over .08), its amplitude noise, ripple (|k| = 25.6),
    // scar ramp flake / MUDCRACK_SCAR. Sheet: + lift = flakeLift·amp·q²·chip (see below).
    float Lq = s.flakeReach > 0. ? Le / s.flakeReach : 0.;
    float Ltop = s.curl * (Le / .08 + 3.6 * s.curlVar) + abs(s.ripple) * 30.;
    float Nt = sqrt(1. + Ltop * Ltop);
    float Lb = Ltop + (s.flakeCover < 1. ? s.flake / MUDCRACK_SCAR : 0.);
    float d = (p.y - c.top + c.tk) / sqrt(1. + Lb * Lb);
    for (int i = 0; i < 3; i++) {
        if (c.e[i] > 7.) continue;
        float y = p.y - (i == 0 ? c.debris : 0.);
        d = mudCrack_smax(d, mudCrack_cut(y, c.e[i], c.W[i], c.D[i], c.sh[i], S, Le, c.gW[i], c.gB[i], c.kf, c.lim[i]), c.k[i]);
    }
    // Pits: spheres subtracted from the plate body.
    if (s.pits > 0. && s.pitDepth > 0.) {
        const float PC = .11;
        vec2 pc = p.xz / PC, pi = floor(pc);
        vec3 ph = hash32(pi + 3.7);
        if (ph.z < s.pits) {
            float R = PC * (.14 + .14 * hash12(pi + 9.1));
            float dep = min(s.pitDepth, .9 * R) * sat((c.fe - max(s.flakeReach, .05)) / .05);
            if (dep > 0.) {
                vec2 ctr = (pi + .5 + .3 * (ph.xy - .5)) * PC;
                // centre follows the local top, which is nearly flat away from cracks
                d = max(d, (R - length(vec3(p.x - ctr.x, p.y - c.top - R + dep, p.z - ctr.y))) / Nt);
            }
        }
    }
    // Flake sheet: slab [B, B + flake] above the scar, clipped laterally by fclip. The lateral
    // bounds (fclip, nb) alone would vanish in the air above every clip line and chip gap, so
    // they are combined with the height above the highest any sheet can reach (top + flakeLift;
    // neighbouring tops differ by <= Ltop · lateral distance, hence the normalisation).
    if (c.fclip < 1e2) {
        float V = (p.y - c.top - s.flakeLift - .001) / Nt;
        if (c.fclip >= .02) d = min(d, max(c.fclip, V));
        else {
            float B = c.top - s.flake + c.lift;
            // lift = flakeLift · amp · q² · chip: amp noise |grad| <= 12.4, q² <= 2 Lq, chip edge term .7 Le / (.3 CS)
            float Ls = Ltop + s.flakeLift * (2. * Lq + 12.4 + .7 * Le / (MUDCRACK_CHIPCURL * 1.1 * s.flakeReach));
            float slab = max(B - p.y, p.y - B - s.flake) / sqrt(1. + Ls * Ls);
            d = min(d, min(max(slab, c.fclip), max(c.nb, V)));
        }
    }
    // Crumb relief: a 3D noise on every surface (walls too), ~1/60 cell; |grad| <= grain · 60 · 2.6.
    if (s.grain > 0.) d = (d - s.grain * (vnoise(p * 60.) - .5)) / (1. + s.grain * 156.);
    return d;
}

// Dry wash | inspection under a rotating raking light
// ACES approximation by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
MudCrackSpec clay;
// A continuous skin separates only at the lip. The peel starts with
// zero slope and closes at both lateral ends of a patch.
vec3 sediment(vec3 p){
    vec2 u=p.xz;
    vec2 a=mat2(6.,4.,-4.,6.)*u;
    vec2 w=vec2(fbm(a),fbm(a+71.))-.48;
    p.xz+=.059*w+.002*(vec2(vnoise(p*108.),vnoise(p*98.+5.))-.5);
    p.y-=.015*(fbm(u*5.)-.48)+.0025*(fbm(u*57.)-.48);
    return p;
}
float field(vec3 world){
    vec3 p=sediment(world);
    MudCrackCore c=mudCrack_core(p.xz,clay);
    float width=c.W.x;
    float dry=smoothstep(.2,.82,vnoise(p.xz*1.6+18.));
    c.W.y*=.22+.85*dry;
    c.W.z-=.006*(1.-dry);
    float e=c.e.x-width;
    float peel=smoothstep(.48,.82,vnoise(p.xz*5.+2.)+.22*(vnoise(p.xz*26.)-.5));
    // Fade to intact material well before reaching a later fracture.
    peel*=smoothstep(.031,.057,c.e.y-c.W.y)*smoothstep(.015,.027,c.e.z-c.W.z)
         *(1.-smoothstep(.065,.085,e));
    float bend=peel*pow(sat((.085-e)/.098),2.);
    float lift=clay.flakeLift*bend;
    float top=c.top;
    float body=(p.y-top+clay.flake*peel)*.77;
    for(int i=0;i<3;i++){
        float y=p.y-(i==0?c.debris:0.);
        float cut=mudCrack_cut(y,c.e[i],c.W[i],c.D[i],c.sh[i],clay.wallSlope,
            mudCrack_Le(clay),c.gW[i],c.gB[i],clay.floorV,10.);
        body=mudCrack_smax(body,cut,c.k[i]);
    }
    float skin=max((abs(p.y-top-lift+.5*clay.flake*peel)-.5*clay.flake*peel)*.68,
                   (-e-.25*width*peel+.015*(1.-peel))*.52);
    if(peel>.0)body=min(body,skin);
    // Small collapsed bubbles in the undisturbed layer.
    vec2 cell=floor(p.xz/.071);
    vec3 seed=hash32(cell+17.);
    if(seed.z<clay.pits){
        vec2 off=p.xz-.071*(cell+.5+.48*(seed.xy-.5));
        float radius=.003+.012*hash12(cell+31.);
        float dep=min(.53*radius,clay.pitDepth)*smoothstep(.09,.15,e);
        float bowl=radius-length(vec3(off,p.y-top-radius+dep));
        body=max(body,.67*bowl);
    }
    return body;
}
vec3 normalAt(vec3 p,float h){
    vec2 k=vec2(1,-1);
    vec3 g=vec3(0);
    for(int i=0;i<4;i++){
        vec3 d=i==0?k.xyy:i==1?k.yyx:i==2?k.yxy:k.xxx;
        g+=d*field(p+d*h);
    }
    return g*inversesqrt(max(1.e-18,dot(g,g)));
}
float shade(vec3 p,vec3 l,float eps){
    float t=.002, vis=1.;
    for(int i=0;i<58;i++){
        float d=field(p+l*t);
        vis=min(vis,9.*d/t);
        if(d<.00005||p.y+l.y*t>.061)break;
        t+=max(.0004,d);
    }
    return smoothstep(.03,.98,vis);
}
vec3 film(vec3 x){
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
vec3 sampleClay(vec2 coord){
    clay=mudCrackSpec();
    clay.warp=.133; clay.genScale=2.15; clay.width=.020;
    clay.falloff=vec2(.36,.46); clay.wallSlope=6.6;
    clay.curl=.016; clay.flakeCover=1.; clay.flake=.005; clay.flakeLift=.027; clay.widthVar=.54; clay.crumble=.22;
    clay.pits=.095; clay.pitDepth=.006;
    bool closeUp=uCamMode==1;
    vec2 uv=(coord-.5*uResolution)/uResolution.y;
    vec3 aim=vec3(.48,0,.44);
    vec3 eye=aim+normalize(vec3(.22,closeUp?.59:.86,1))*(closeUp?1.4:3.95);
    vec3 fw=normalize(aim-eye),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 ray=normalize(fw*2.15+uv.x*rt+uv.y*cross(rt,fw));
    float t=(.056-eye.y)/ray.y;
    float px=t/(2.15*uResolution.y);
    float eps=min(.00016,.125*px);
    vec3 p;
    for(int i=0;i<140;i++){
        p=eye+t*ray;
        float d=field(p);
        if(d<eps)break;
        t+=.81*d;
    }
    vec3 n=normalAt(p,min(.00056,.38*px));
    vec3 q=sediment(p);
    MudCrack m=mudCrack(q.xz,clay);
    vec3 soil=p*vec3(1.,2.7,1.);
    float grit=fbm(soil*110.);
    float silt=fbm(soil*23.);
    float pores=smoothstep(.58,.8,grit);
    vec3 slope=vec3(vnoise(soil*180.),vnoise(soil*180.+9.),vnoise(soil*180.+14.))-.5;
    n=normalize(n+.32*slope+.23*(vec3(fbm(soil*62.),fbm(soil*62.+39.),fbm(soil*62.-28.))-.48));
    float a=TAU*fract(uTime/3.);
    float el=.36+.092*sin(a+.2);
    if(uLightMode==2)el=.13;
    if(uLightMode==3)a=4.45+.32*sin(a);
    vec3 sun=normalize(vec3(cos(a),el,sin(a)));
    float shadow=shade(p+n*(eps*3.+.00067),sun,eps);
    float depth=sat((.004-q.y)/.031);
    float ao=(1.-.78*depth)*(.53+.47*sat(n.y));
    float stain=fbm(p.xz*1.35+4.);
    float salt=smoothstep(.41,.75,.64*stain+.36*silt+.12*m.curl);
    vec3 albedo=mix(vec3(.24,.158,.104),vec3(.48,.37,.265),salt);
    albedo*=.93+.14*m.plate;
    albedo*=(.63+.74*grit)*(1.-.45*pores);
    albedo*=1.-.45*depth;
    vec3 c=albedo*(vec3(.15,.18,.217)*ao+vec3(1.53,1.32,1.13)*shadow*max(dot(n,sun),0.));
    c=film(c+.0018);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}
void main(){
    vec3 sum=vec3(0.);
    for(int i=0;i<2;i++)sum+=sampleClay(gl_FragCoord.xy+vec2(.24,-.19)*(i==0?1.:-1.));
    fragColor=vec4(.5*sum,1.);
}
