#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-17-oolitic-limestone-grain-coats
// Study 17: Oolitic Limestone Grain Coats
// 3D museum hand specimen of grain-supported oolitic limestone (ooid grainstone)
// combining rough fractured "fish-roe" faces (where the fracture detours around
// intact protruding 3D spherical ooids while ooids centered on the detached rock
// half leave clean concave hemispherical sockets) and a beveled, polished
// petrographic cutaway slicing directly through the same 3D close-packed ooid
// lattice. The cut face exposes concentric radial-fibrous and dark micritic
// carbonate coats accreted around varied nuclei (angular quartz silt, dark
// micrite peloids, curved shell bioclasts), fringed by bright isopachous rim
// cement and locked in crystalline blocky sparry calcite cement.
// uOpen (0..1) acid-etches tactile micro-relief across the concentric coats and advances the cut.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

float phase() { return 2.09439510239*uTime - 2.51327412; }

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(13.7, 5.9, 17.3);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ----------------------------------------------------------------------
// Coherent 3D Close-Packed BCC Ooid Lattice (grain-supported carbonate shoal)
// Two sublattices per unit cell give dense, natural grain-supported packing!
// ----------------------------------------------------------------------
const float OOID_SCALE = 6.15;

struct OoidInfo {
    float sd1;      // signed distance to nearest ooid sphere (world units, <0 inside ooid)
    float sd2;      // signed distance to second-nearest ooid sphere (compaction contact seam)
    float rNorm;    // normalized radius from ooid center [0..1 inside ooid, >1 in sparite cement]
    vec3  siteW;    // 3D world-space center of winning ooid sphere
    vec3  rel;      // local vector from ooid center (normalized by radius)
    vec3  h3;       // deterministic per-ooid hash (x=tint/size, y=nucleus size, z=nucleus type)
};

void testOoidSite(vec3 pScaled, vec3 cellId, vec3 baseOff, float subSeed,
                  inout float bestSD, inout float secSD, inout vec3 bestSiteS,
                  inout vec3 bestRel, inout vec3 bestH3) {
    vec3 rnd = hash33(cellId + vec3(17.3 + subSeed * 31.0, 41.9, 29.1 + subSeed * 19.0));
    vec3 siteS = cellId + baseOff + (rnd - 0.5) * 0.235;
    vec3 dVec = pScaled - siteS;
    vec3 stretch = vec3(
        0.9 + 0.18 * rnd.x,
        0.93 + 0.2 * rnd.y,
        0.9 + 0.18 * rnd.z
    );
    float dist = length(dVec * stretch);
    // Dense BCC close-packing radius without deep neighbor-sphere sign-flip overlap
    float rad = mix(.305,.462,sqrt(rnd.z));
    float sd = dist - rad;

    if (sd < bestSD) {
        secSD = bestSD;
        bestSD = sd;
        bestSiteS = siteS;
        bestRel = (dVec * stretch) / max(rad, 1e-4);
        bestH3 = hash33(cellId+vec3(73.,subSeed*33.,-28.));
    } else if (sd < secSD) {
        secSD = sd;
    }
}

OoidInfo evalOoidLattice(vec3 pWorld) {
    // Tilt relative to bedding and bend the packed domains across the specimen.
    vec3 q=pWorld;
    q.xz=rot2(.64)*q.xz;
    q.xy=rot2(-.41)*q.xy;
    q+=.034*sin(5.*q.yzx+2.*q.zxy);
    vec3 pScaled=q*OOID_SCALE;
    vec3 baseCell = floor(pScaled);

    float bestSD = 10.0;
    float secSD  = 10.0;
    vec3  bestSiteS = baseCell;
    vec3  bestRel = vec3(0.0);
    vec3  bestH3  = vec3(0.5);

    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 cell = baseCell + vec3(float(x), float(y), float(z));
                // BCC Sublattice A (cell corner) & Sublattice B (cell body center)
                testOoidSite(pScaled, cell, vec3(0.25, 0.25, 0.25), 0.0, bestSD, secSD, bestSiteS, bestRel, bestH3);
                testOoidSite(pScaled, cell, vec3(0.75, 0.75, 0.75), 1.0, bestSD, secSD, bestSiteS, bestRel, bestH3);
            }
        }
    }

    OoidInfo oi;
    oi.sd1   = bestSD / OOID_SCALE;
    oi.sd2   = secSD  / OOID_SCALE;
    oi.rNorm = length(bestRel);
    // Invert the domain bend once per winning site, independent of hit position.
    vec3 site=bestSiteS/OOID_SCALE;
    vec3 center=site;
    for(int j=0;j<5;j++) center=site-.034*sin(5.*center.yzx+2.*center.zxy);
    center.xy=rot2(.41)*center.xy;
    center.xz=rot2(-.64)*center.xz;
    oi.siteW=center;
    oi.rel   = bestRel;
    oi.h3    = bestH3;
    return oi;
}

// Fast 3D Voronoi blocky mosaic sparry calcite cement cells
// Returns vec3(crystalEdgeDist, crystalHashA, crystalHashB) for per-crystal cleavage orientation!
vec3 spariteCrystal(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    float d1 = 8.0, d2 = 8.0;
    vec2 cid = vec2(0.0);
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 rnd = hash33(i + g + vec3(63.1, 19.7, 82.4));
                vec3 r = g + 0.14 + 0.72 * rnd - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    cid = rnd.xy;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    return vec3(sqrt(d2) - sqrt(d1), cid.x, cid.y);
}

// Angled polished petrographic saw-cut face slicing across the front-right of the limestone block
vec3 getCutNormal() {
    return normalize(vec3(0.32, 0.44, 0.84));
}

float cutawayPlane(vec3 p) {
    float off = mix(0.47, 0.36, sat(uOpen));
    return dot(p, getCutNormal()) - off;
}

// Coarse outer hand-specimen limestone block shape (irregular tabular geological slab)
float mapBlockCoarse(vec3 p) {
    vec3 q = p - vec3(-0.02, 0.38, -0.02);
    float dBox = -10.0;
    dBox = max(dBox, dot(q, normalize(vec3( 0.94, 0.14,  0.31))) - 0.86);
    dBox = max(dBox, dot(q, normalize(vec3(-0.95, 0.16,  0.26))) - 0.88);
    dBox = max(dBox, dot(q, normalize(vec3( 0.08, 0.18,  0.98))) - 0.74);
    dBox = max(dBox, dot(q, normalize(vec3(-0.14, 0.16, -0.97))) - 0.72);
    dBox = max(dBox, dot(q, normalize(vec3( 0.56, 0.22, -0.80))) - 0.82);
    dBox = max(dBox, dot(q, normalize(vec3(-0.60, 0.20, -0.77))) - 0.82);
    dBox=max(dBox,dot(q,normalize(vec3(-.71,.55,.36)))-.69);
    dBox=max(dBox,dot(q,normalize(vec3(.83,.50,-.15)))-.79);
    dBox=max(dBox,dot(q,normalize(vec3(.75,-.31,.51)))-.76);
    dBox=max(dBox,dot(q,normalize(vec3(-.86,-.42,.14)))-.84);
    float stepBed=.077*smoothstep(-.04,.015,q.x+.34*q.z+.11*sin(q.z*8.));
    dBox=max(dBox,q.y-.398+stepBed-.075*q.z+.086*q.x);
    float wave=fbm3(p*vec3(3.4,5.,3.4)+vec3(2.7,6.4,1.8))-.47;
    return dBox+wave*.213+.013*(vnoise3(p*45.)-.5);
}

float coreScale(vec3 h) {return h.x>.81 ? .57+.13*h.y : .19+.28*h.y;}
float growth(OoidInfo oi,float grain) {
    float warp=fbm3(oi.rel*3.3+oi.h3*19.)-.48;
    float u=oi.rNorm+warp*.126*(1.-smoothstep(.57,1.,oi.rNorm))+.024*(grain-.48)-coreScale(oi.h3);
    return u*(23.+18.*oi.h3.y)+1.07*sin(10.*u+oi.h3.x*6.28)+oi.h3.z*6.;
}

// A continuous fracture wraps around embedded grains or pulls them out.
// The flat base is trimmed after fracture so it meets the bench exactly.
vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(-0.02, 0.38, -0.02)) - 1.50;
    if (bound > 0.95) return vec2(bound, 1.0);

    float dRoughBase = mapBlockCoarse(p);
    float dCut = cutawayPlane(p);

    float dRough = dRoughBase;
    if (abs(dRoughBase) < 0.16 && dCut < 0.12) {
        OoidInfo oi = evalOoidLattice(p);
        float depth=mapBlockCoarse(oi.siteW);
        // Through-fracture near the equator. Never average a sphere
        // with its inverse, which can cancel the distance throughout a grain.
        float retention=smoothstep(.003,.017,abs(depth));
        float intact=smin(dRoughBase,oi.sd1,.006);
        float mold=smax(dRoughBase,-oi.sd1,.005);
        float influence=smoothstep(.0,.016,oi.sd2-oi.sd1);
        dRough=mix(dRoughBase,depth<0.?intact:mold,retention*influence*smoothstep(.0,.054,p.y));
    }
    dRough=smax(dRough,-p.y,.009);

    // Polished petrographic cutaway face with subtle recessed intergranular pores & uOpen acid-etch relief
    float dCutMod = dCut;
    if (abs(dCut) < 0.030 && dRoughBase < 0.15) {
        OoidInfo oi = evalOoidLattice(p);
        float poreZone = smoothstep(0.005, 0.021, oi.sd1) * smoothstep(0.005, 0.021, oi.sd2);
        float poreMask = poreZone * smoothstep(0.548, 0.75, vnoise3(p * 24.0 + vec3(5.2, 1.9, 8.7)));
        dCutMod += poreMask * 0.0065;

        float open = sat(uOpen);
        if (open > 0.01 && oi.rNorm < 1.0) {
            float core=coreScale(oi.h3);
            float coatWave=cos(growth(oi,fbm3(p*154.)));
            float etch=(.5+.5*coatWave)*smoothstep(core,core+.08,oi.rNorm)
                       *(1.-smoothstep(.92,1.,oi.rNorm))*.0016*open;
            dCutMod += etch;
        }
    }

    // Crisp beveled intersection between rough fish-roe exterior and polished petrographic section
    float dFinal = smax(dRough, dCutMod, 0.0085);
    float matId = (dCutMod > dRough - 0.0042) ? 2.0 : 1.0;
    return vec2(dFinal, matId);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

float mapDistCoarse(vec3 p) {
    float bound = length(p - vec3(-0.02, 0.38, -0.02)) - 1.50;
    if (bound > 0.95) return bound;
    return smax(max(-p.y,mapBlockCoarse(p)), cutawayPlane(p), 0.0085);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.0005, 0.00028 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarching with 5-step binary bisection on sign crossing
vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 256; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00038, 0.00022 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.48, 0.00016, 0.20);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDistCoarse(p + l * t);
        if (h < 0.001) return 0.04;
        res = min(res, clamp(8.0 * h / t, 0.04, 1.0));
        t += clamp(h * 0.65, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.008 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.41 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}

float inspectSweep() {
    return sin(phase()+.4);
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = inspectSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.1 + 1.0 * sw, 3.2, 2.2) - p * 0.12);
        keyCol  = vec3(1.28);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.30);
        rimDir  = normalize(vec3(-0.5, 2.2, -3.0));
        rimCol  = vec3(0.45);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.7, 0.82, 1.10 + 0.7 * sw));
        keyCol  = vec3(1.75, 1.60, 1.38);
        fillDir = normalize(vec3(2.6, 1.2, 1.3));
        fillCol = vec3(0.16, 0.19, 0.24);
        rimDir  = normalize(vec3(1.2, 1.0, -2.9));
        rimCol  = vec3(0.38, 0.44, 0.50);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.8 + 0.6 * sw, 1.50, -3.5));
        keyCol  = vec3(1.92, 1.76, 1.50);
        fillDir = normalize(vec3(-1.3, 1.8, 2.6));
        fillCol = vec3(0.24, 0.26, 0.30);
        rimDir  = normalize(vec3(2.2, 1.4, -2.3));
        rimCol  = vec3(1.16, 1.20, 1.26);
    } else {
        keyDir  = normalize(vec3(-1.9 + 1.30 * sw, 3.05, 2.35 - 0.52 * sw) - p * 0.12);
        keyCol  = vec3(1.36, 1.28, 1.15);
        fillDir = normalize(vec3(2.9, 1.7, 0.9));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = normalize(vec3(-0.7, 2.1, -3.0));
        rimCol  = vec3(0.56, 0.60, 0.65);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = inspectSweep();

    vec3 lowCol  = mix(vec3(0.020, 0.022, 0.025), vec3(0.028), neutral);
    vec3 highCol = mix(vec3(0.15, 0.165, 0.18), vec3(0.18), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.05 * p.x, 0.02 * p.y, 0.05 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.035 + rough * 0.85;
    float above = smoothstep(0.02, 0.20, a.y);

    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.45 - 0.38 * sw) - 0.44, abs(uv.y + 0.24) - 0.58));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.15) - 0.16, abs(uv.y - 0.18) - 1.30));
    float negFlag  = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.24) - 0.22, abs(uv.y + 0.10) - 1.10));

    vec3 keyCol = mix(vec3(2.15, 2.05, 1.88), vec3(1.90), neutral);
    vec3 rimCol = mix(vec3(1.26, 1.40, 1.58), vec3(1.42), neutral);

    if (uLightMode == 2) keyPanel *= 0.28;
    else if (uLightMode == 3) { keyPanel *= 0.18; rimStrip *= 2.2; c *= 0.48; }

    float flagAtten = 1.0 - 0.78 * negFlag * above;
    return c * flagAtten + above * (keyCol * keyPanel + rimCol * rimStrip);
}

float orenNayar(vec3 n, vec3 v, vec3 l, float rough) {
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.001);
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));
    vec3 vp = normalize(v - n * ndv + vec3(1e-5));
    vec3 lp = normalize(l - n * ndl + vec3(1e-5));
    float cosPhi = max(0.0, dot(vp, lp));
    float sinA = sqrt(max(0.0, 1.0 - ndl * ndl));
    float sinB = sqrt(max(0.0, 1.0 - ndv * ndv));
    float alpha = max(sinA, sinB);
    float tanBeta = min(sinA / max(ndl, 0.05), sinB / max(ndv, 0.05));
    return ndl * (A + B * cosPhi * alpha * tanBeta);
}

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.036);
    float r2 = r * r;
    float a2 = max(0.0018, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(7.5, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// Shade the oolitic limestone specimen (polished petrographic cutaway + rough fish-roe fracture!)
vec3 shadeOolite(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.015, keyDir, 3.2);
    float ao = calcAO(p, n);
    OoidInfo oi = evalOoidLattice(p);

    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(n, rimDir), 0.0);
    float macroBed = fbm3(p * vec3(2.8, 9.0, 2.8) + vec3(1.5, 3.2, 4.1));

    // Rich, warm Bath / Cotswold oolitic limestone palette (linear RGB, balanced contrast!)
    vec3 colIvoryOoid   = vec3(0.56, 0.47, 0.34);   // warm honey-ivory radial calcite cortex
    vec3 colWarmOchre   = vec3(.32,.151,.052); // warm iron-tinted ooid coat
    vec3 colDarkMicrite = vec3(.068,.032,.014);// crisp dark micrite concentric ring & peloid
    vec3 colSparite     = vec3(0.215, 0.205, 0.195);// translucent cooler grey-taupe blocky sparite
    vec3 colRimCement   = vec3(0.62, 0.56, 0.46);   // crisp thin isopachous dogtooth rim fringe
    vec3 colQuartzNuc   = vec3(0.38, 0.40, 0.41);   // glassy translucent detrital quartz silt nucleus

    // ------------------------------------------------------------------
    // Material 2.0: Polished Petrographic Cutaway Section
    // ------------------------------------------------------------------
    if (abs(matId - 2.0) < 0.5) {
        float contactMid = 0.5 * (oi.sd2 - oi.sd1);
        float insideOoid = (1.-smoothstep(-.0016,.0018,oi.sd1)) * smoothstep(-0.001, 0.0025, contactMid);

        // Local radial tangent on cut plane for radial-fibrous calcite optical sheen
        vec3 radDir = oi.rel / max(oi.rNorm, 1e-4);
        radDir.xy=rot2(.41)*radDir.xy;
        radDir.xz=rot2(-.64)*radDir.xz;
        vec3 tanRaw = radDir - n * dot(radDir, n);
        float tanLen = length(tanRaw);
        vec3 radT = (tanLen > 1e-3) ? (tanRaw / tanLen) : normalize(cross(n, vec3(0.0, 1.0, 0.02)));
        vec3 radB = cross(n, radT);

        // Organic radial warp on concentric cortical layers
        float grain=fbm3(p*154.);
        float dust=mix(.5,vnoise3(p*446.),smoothstep(200.,1380.,uResolution.y*(uCamMode==1?3.:1.)));
        float cloud=fbm3(p*21.+oi.h3*5.);
        float alteration=smoothstep(.39,.71,cloud+.26*(oi.h3.z-.5));
        float nucRad=coreScale(oi.h3);
        float nucType=oi.h3.z;
        float nucDist;
        vec3 nucCol;
        float nucGloss = 0.12;
        if (nucType < 0.40) {
            // Dark rounded micrite peloid nucleus with micro-speckle
            nucDist = oi.rNorm + (vnoise3(oi.rel * 6.0 + oi.h3 * 11.0) - 0.5) * 0.075 - nucRad;
            nucCol = mix(colDarkMicrite * 0.58, colDarkMicrite * 1.12, vnoise3(p * 78.0));
            nucGloss = 0.28;
        } else if (nucType < 0.74) {
            // Angular detrital quartz silt nucleus
            vec3 qr = oi.rel;
            qr.xz = rot2(oi.h3.x * 6.28) * qr.xz;
            qr.xy = rot2(oi.h3.y * 6.28) * qr.xy;
            float qPoly = max(max(abs(qr.x) * 1.15, abs(qr.y) * 0.95), abs(qr.z) * 1.10);
            qPoly = max(qPoly, (abs(qr.x) + abs(qr.y) + abs(qr.z)) * 0.66);
            nucDist = qPoly - nucRad * 0.88;
            nucCol = mix(colQuartzNuc * 0.74, vec3(0.52, 0.54, 0.53), vnoise3(p * 88.0));
            nucGloss = 0.055;
        } else {
            // Tiny curved shell/bioclast fragment nucleus (classic skeletal-core ooid!)
            vec3 sr = oi.rel;
            sr.xy=rot2(oi.h3.y*6.28)*sr.xy;
            sr.xz = rot2(oi.h3.x * 6.28) * sr.xz;
            float arcR = abs(length(sr.xz - vec2(0.18, 0.0)) - 0.34);
            float arcSpan = max(sr.x - 0.08, abs(sr.y) - 0.22);
            nucDist = max(arcR - 0.068, arcSpan);
            nucCol = mix(vec3(0.68, 0.63, 0.52), vec3(0.42, 0.36, 0.28), vnoise3(p * 82.0));
            nucGloss = 0.095;
        }
        float rimDust=grain+.42*(dust-.5);
        nucDist+=(rimDust-.48)*.06;
        if(nucType<.40) nucCol=mix(vec3(.033,.018,.01),vec3(.34,.212,.099),smoothstep(.26,.8,rimDust)*(.28+.45*cloud));
        else if(nucType<.74) nucCol=mix(vec3(.06,.054,.045),vec3(.48,.46,.391),sat(.6*rimDust+.55*cloud+1.25*nucDist));
        else nucCol*=.38+rimDust;
        nucCol*=1.-.52*exp(-sq((nucDist+.02)/.039));
        float inNucleus = (1.-smoothstep(-.024,.024,nucDist));

        // Non-uniform episodic concentric cortical carbonate coats (thick radial-calcite layers
        // separated by razor-thin dark micrite growth-pause rings — never uniform bullseyes!)
        float coatPhase=growth(oi,grain);
        float rings=.5+.5*cos(coatPhase);
        float darkLam=smoothstep(.58,.99,rings)*(.44+.55*vnoise3(p*43.));
        float thinPause=smoothstep(.86,.995,cos(coatPhase*2.43+sin(coatPhase*.63)));
        float brightLam=1.-rings;
        float spokeRes=smoothstep(270.,820.,uResolution.y*(uCamMode==1?2.5:1.));
        float radialSpokes=mix(.5,vnoise3(radDir*35.+oi.h3*25.),spokeRes);
        vec3 ooidTone = mix(colIvoryOoid, colWarmOchre, 0.24 + 0.56 * oi.h3.x + 0.20 * macroBed);
        vec3 cortexCol = mix(ooidTone, colIvoryOoid * 1.10, 0.31 * brightLam);
        cortexCol = mix(cortexCol, colDarkMicrite, (.61 * darkLam + .29 * thinPause)*(1.-.72*alteration));
        cortexCol *= (0.74 + 0.52 * radialSpokes) * (0.63 + 0.77 * grain);

        // Crisp dark micritized outer envelope on every ooid perimeter
        float outerEnv = exp(-sq((oi.rNorm - 0.966) / 0.028));
        cortexCol = mix(cortexCol, colDarkMicrite * 0.74, (.33+.47*cloud) * outerEnv);

        cortexCol*=mix(vec3(.57,.39,.25),vec3(1.26,1.25,1.18),sat(oi.h3.x*.63+cloud*.62));
        cortexCol=mix(cortexCol,vec3(.235,.13,.058)*(.33+1.38*rimDust),alteration*.66);
        cortexCol*=.81+.39*dust;
        vec3 ooidCol = mix(cortexCol, nucCol, inNucleus);

        // Intergranular two-stage translucent crystalline sparry calcite cement (sparite):
        float inPlaneVis = (1.-smoothstep(.52,.86,abs(dot(radDir,n))));
        float rimFringe = exp(-sq((oi.sd1 - .0024) / 0.0021)) * smoothstep(-0.001, 0.0015, oi.sd1) * inPlaneVis;

        vec3 spar = spariteCrystal(p * 51.0);
        // Very delicate crystal-boundary hairline (crystalline mosaic, never thick cartoon Voronoi outlines!)
        float sparSeam = 1.0 - smoothstep(0.006, 0.042, spar.x);
        // Per-crystal rhombohedral calcite cleavage-twinning striae!
        float clevAng = spar.y * 3.14159 + spar.z * 2.0;
        vec3 cutU = normalize(cross(n, vec3(0.0, 1.0, 0.02)));
        vec3 cutV = cross(n, cutU);
        vec2 cUV = vec2(dot(p, cutU), dot(p, cutV));
        float twinCoord = cUV.x * cos(clevAng) + cUV.y * sin(clevAng);
        float twinLines = mix(0.5, 0.5 + 0.5 * sin(twinCoord * 240.0 + spar.y * 12.0), spokeRes);
        float twinSharp = smoothstep(0.82, 0.98, twinLines);

        // Translucent smoky-honey to clear-pearl calcite crystal tone variation
        vec3 sparClear = vec3(.23,.19,.137);
        vec3 sparDeep  = vec3(.045,.034,.022);
        vec3 sparCol = mix(sparDeep, sparClear, (.32+.46*spar.y)*grain*1.4);
        sparCol = mix(sparCol, vec3(0.36, 0.35, 0.33), 0.06 * twinSharp);
        sparCol = mix(sparCol, vec3(0.095, 0.090, 0.085), 0.34 * sparSeam);
        sparCol = mix(sparCol, colRimCement, 0.39 * rimFringe*(.25+grain));

        // Residual unfilled intergranular vuggy pores
        float poreZone = smoothstep(0.005, 0.021, oi.sd1) * smoothstep(0.005, 0.021, oi.sd2);
        float poreMask = poreZone * smoothstep(0.548, 0.75, vnoise3(p * 24.0 + vec3(5.2, 1.9, 8.7)));
        sparCol = mix(sparCol, vec3(.009,.006,.004), .97 * poreMask);

        sparCol*=.46+rimDust*.67+cloud*.42;
        vec3 albedo = mix(sparCol, ooidCol, insideOoid);

        // Micro-normal: rhombohedral calcite cleavage facet tilt per sparite crystal + concentric etch bevel
        vec3 sparN = normalize(n + (hash33(vec3(spar.yz,2.)*13.) - 0.5) * 0.16
                                 + (cutU * cos(clevAng) + cutV * sin(clevAng)) * (twinLines - 0.5) * 0.04);
        float ringSlope = cos(coatPhase) * (0.016 + 0.048 * sat(uOpen)) * (1.0 - inNucleus);
        vec3 ooidN = normalize(n + radT * ringSlope);
        vec3 nPol = normalize(mix(sparN, ooidN, insideOoid));

        // Subtle silky radial-calcite sheen in ooid cortices
        vec3 hKey = normalize(keyDir + v);
        float th = dot(radT, hKey);
        float sinTH = sqrt(max(0.0, 1.0 - th * th));
        float radialSheen = pow(max(sinTH, 1e-4), 14.0) * insideOoid * (1.0 - inNucleus) * ndl * sh;

        // Crisp crystalline calcite cleavage flash in blocky sparite cement
        float sparGlint = ggxSpec(sparN, v, keyDir, 0.065) * (1.0 - insideOoid) * (1.0 - poreMask) * sh;

        if (uLightMode == 1) {
            float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(sat(0.018 + l * 1.08));
        }

        vec3 hemi = (uLightMode == 1)
            ? mix(vec3(0.045), vec3(0.15), 0.5 + 0.5 * n.y)
            : mix(vec3(0.055, 0.048, 0.042), vec3(0.13, 0.135, 0.145), 0.5 + 0.5 * n.y);
        if (uLightMode == 3) hemi *= 0.48;

        vec3 diff = albedo * (keyCol * ndl * sh * 1.02 + fillCol * ndf * 0.48 + rimCol * ndr * 0.32 + hemi);

        // Polished calcite dielectric Fresnel clearcoat (n ≈ 1.58 -> F0 ≈ 0.051)
        float cosI = sat(dot(nPol, v));
        float F = 0.051 + 0.949 * pow(max(1.0 - cosI, 1e-5), 5.0);
        float roughCoat = mix(0.058, mix(0.095, nucGloss, inNucleus), insideOoid) + 0.35 * poreMask + 0.07 * sat(uOpen);
        vec3 env = studioSky(reflect(rd, nPol), p, roughCoat) * (0.48 + 0.52 * sh) * (1.0 - 0.75 * poreMask);

        float specKey  = ggxSpec(nPol, v, keyDir, roughCoat) * sh;
        float specFill = ggxSpec(nPol, v, fillDir, 0.16);
        float specRim  = ggxSpec(nPol, v, rimDir, 0.09);
        vec3 specDirect = keyCol * (specKey * 0.85 + sparGlint * 0.72) + fillCol * specFill * 0.28 + rimCol * specRim * (uLightMode == 3 ? 1.48 : 0.46);

        vec3 sheenCol = (uLightMode == 1) ? vec3(0.45) : vec3(0.86, 0.76, 0.58);
        vec3 col = ao * (diff + sheenCol * keyCol * radialSheen * 0.065) * (1.0 - 0.35 * F)
                 + F * (env * 0.95 + specDirect);
        // A tall softbox runs across the lapped face during inspection.
        vec3 bounce=reflect(rd,nPol);
        float panel=exp(-sq((bounce.x-.38+.29*inspectSweep()+.31*p.x+.14*p.y)/.167)
                        -sq((bounce.y-.57+.32*p.y)/.57));
        col+=F*vec3(1.56,1.64,1.79)*panel*(1.-poreMask)*(.61+.6*grain)*(1.-.63*sat(uOpen));
        return max(col,vec3(0.));
    }

    // ------------------------------------------------------------------
    // Material 1.0: Rough Fractured "Fish-Roe" Oolitic Limestone Exterior
    // Fine gritty carbonate micro-grain + intact smooth satin ooid pearls & sockets!
    // ------------------------------------------------------------------
    float centerDepth=mapBlockCoarse(oi.siteW);
    bool isSocket = (centerDepth >= 0.002);
    float onOoid = 1.-smoothstep(-.004,.009,oi.sd1);
    float fineGrain = vnoise3(p * 86.0);
    float microPit=mix(.5,vnoise3(p*396.),smoothstep(180.,1170.,uResolution.y*(uCamMode==1?3.:1.)));

    vec3 nRough = normalize(n + vec3(
        vnoise3(p * 272.0 + vec3(2.1, 0.0, 0.0)) - 0.5,
        vnoise3(p * 272.0 + vec3(0.0, 2.1, 0.0)) - 0.5,
        vnoise3(p * 272.0 + vec3(0.0, 0.0, 2.1)) - 0.5
    ) * mix(0.79, 0.37, onOoid));

    vec3 domeCol = mix(colIvoryOoid * 0.96, colWarmOchre * 1.15, 0.35 * oi.h3.x + 0.45 * macroBed);
    vec3 cementCol = mix(vec3(0.22, 0.185, 0.145), vec3(0.36, 0.31, 0.24), fineGrain);
    vec3 roughAlbedo = mix(cementCol, domeCol, onOoid * (isSocket ? 0.32 : 0.96));

    if (isSocket && oi.sd1 < 0.012) {
        roughAlbedo = mix(roughAlbedo, colDarkMicrite * 1.12, 0.56 * onOoid);
    }
    roughAlbedo *= (0.66 + 0.58 * fineGrain) * (0.51 + 0.94 * microPit);

    if (uLightMode == 1) {
        float l = dot(roughAlbedo, vec3(0.2126, 0.7152, 0.0722));
        roughAlbedo = vec3(sat(0.018 + l * 1.08));
    }

    float fineSh=1.;
    for(int i=1;i<=5;i++){
        float t=.006*float(i*i);
        fineSh=min(fineSh,sat(5.*mapDist(p+n*.003+keyDir*t)/t));
    }
    sh=.18+.82*fineSh;
    float diffRough = orenNayar(nRough, v, keyDir, 0.82) * sh;
    vec3 hemiR = (uLightMode == 1)
        ? mix(vec3(0.045), vec3(0.15), 0.5 + 0.5 * n.y)
        : mix(vec3(0.06, 0.05, 0.042), vec3(0.135, 0.135, 0.130), 0.5 + 0.5 * n.y);
    if (uLightMode == 3) hemiR *= 0.48;

    float domeSpec = ggxSpec(nRough, v, keyDir, mix(0.55, 0.30, onOoid)) * sh * 0.038;
    vec3 colR = ao * roughAlbedo * (keyCol * diffRough * 1.14 + fillCol * ndf * 0.50 + rimCol * ndr * 0.36 + hemiR)
              + keyCol * domeSpec;
    return max(colR, vec3(0.0));
}

// Studio bench surface (y = 0)
vec3 shadeBench(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float footprint=max(mapBlockCoarse(p),cutawayPlane(p));
    float contact=1.-exp(-max(footprint,0.)*11.);
    float shade=softShadow(p+vec3(0,.003,0),keyDir,3.2);
    float pool=.27+.84*exp(-.54*dot(p.xz,p.xz));
    float slate=fbm3(vec3(p.xz*9.,3.))+.3*vnoise3(p*185.);
    return vec3(.037,.049,.057)*pool*(.79+.36*slate)*(.04+.96*contact)*(.38+.62*shade)+.0016;
}

// Krzysztof Narkowicz ACES filmic curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}

vec3 render(vec2 offset) {
    vec3 eye, at;
    float focal;
    float camSway = .26*sin(phase()+.62);
    if (uCamMode == 1) {
        // ~2.5x petrographic macro straddling the beveled rim: intact protruding fish-roe ooid domes
        // & plucked sockets above, dense sliced concentric coated ooids, nuclei & sparite below!
        eye   = vec3(0.46 + 0.07 * camSway, 1.16, 1.24);
        at    = vec3(0.04, 0.514, 0.26);
        focal = 3.50;
    } else {
        // Hero 3/4 view showing rough fractured fish-roe limestone flanks & polished ooid section
        eye   = vec3(1.28,1.78+.19*cos(phase()),2.38);
        at    = vec3(0.00, 0.36, 0.02);
        focal = 2.97;
    }

    eye.xz=at.xz+rot2(-camSway)*(eye.xz-at.xz);
    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return (uLightMode == 1) ? vec3(0.10) : vec3(0.066, 0.072, 0.080);
        }
        return shadeBench(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeOolite(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.66 : ((uLightMode == 2 || uLightMode == 3) ? 0.91 : 0.72);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
