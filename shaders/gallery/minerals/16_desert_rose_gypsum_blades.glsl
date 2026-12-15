#version 300 es
// Study 16: Desert Rose Gypsum Blades
// 3D evaporite rosette of interpenetrating lenticular monoclinic gypsum
// (CaSO4·2H2O) blades densely encrusted with fine windblown desert quartz sand.
// Interlocking parent and daughter rosettes, in relief sand.
// Original study and helper credits: credit.md#shader-minerals-lib-16-desert-rose-gypsum-blades
// Cellular grains after Worley. Unit tetrahedron gradient after Inigo Quilez.
// uOpen (0..1) fans the rosette petals slightly outward to expose deeper twin junctions.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

float phase(){return 6.28318530718 * fract(uTime/3.0)-2.51327412;}
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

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
        p = p * 2.03 + vec3(11.3, 7.1, 17.9);
        a *= 0.5;
    }
    return s;
}

// Fast 3D embedded quartz sand-grain cellular heightfield (3x3x3 lattice search, register-only)
// Returns vec3(grainDomeHeight, grainCellHash, interGrainSeam)
vec3 sandGrainField(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    float d1 = 4.0;
    float d2 = 4.0;
    float bestH = 0.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 rnd = hash33(i + g);
                vec3 r = g + 0.14 + 0.72 * rnd - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    bestH = rnd.x;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    // Varied grain radius per quartz bead so sand looks naturally sorted, never uniform polka-dots!
    float radVar = mix(0.32, 0.56, bestH);
    float dome = sat(1.0 - sqrt(d1) / radVar);
    float seam = smoothstep(0.02, 0.16, sqrt(d2) - sqrt(d1));
    return vec3(dome * dome, bestH, seam);
}

// Single beveled lenticular monoclinic gypsum blade SDF in local blade coordinates:
//   q.x = outward radial length axis (0 at root, len at outer tip)
//   q.y = blade width axis (-halfW .. +halfW)
//   q.z = blade thickness normal
// Returns vec2(dist, edgeProximity 0..1 where 1 = razor-thin outer beveled rim)
vec2 sdGypsumBlade(vec3 q, float len, float halfW, float maxThick, float notchAmt, float bendAmt) {
    // Gentle monoclinic twin-curve along blade length (real desert rose blades stay crisp & nearly flat)
    float uRel = sat(q.x / max(len, 1e-4));
    q.z -= bendAmt * uRel * uRel * len;

    // Slight swallowtail twin crease along center line on select blades
    float twinV = notchAmt * smoothstep(0.58, 1.05, uRel) * exp(-sq(q.y / (halfW * 0.32)));

    // Normalized lenticular-monoclinic 2D blade outline (obovate diamond-almond shape)
    float cx = (q.x - 0.44 * len) / (0.56 * len);
    // Wider toward upper middle like a natural tabular gypsum petal
    float taperW = halfW * (0.72 + 0.36 * smoothstep(-0.7, 0.35, cx) - 0.14 * max(cx, 0.0));
    float cy = q.y / max(taperW, 1e-4);

    // Blend smooth lenticular arc with monoclinic beveled facet flats
    float rRound = length(vec2(cx, cy));
    float rFacet = max(abs(cx) * 0.84 + abs(cy) * 0.64, max(abs(cy) * 0.96, abs(cx) * 0.98));
    float r2D = mix(rRound, rFacet, 0.61) + twinV * 0.24;

    // Subtle organic evaporite rim serration
    float rimJag = (vnoise3(q * 34.0 + vec3(len * 7.0, halfW * 13.0, 2.1)) - 0.5) * 0.045 + (vnoise3(q*89.)-.5)*.023;
    float dRim = (r2D + rimJag - 1.0) * min(0.56 * len, halfW);

    // Biconvex lenticular thickness profile: thicker at core, tapering sharply to beveled crystal edge
    float rClamp = sat(r2D);
    float halfT = mix(maxThick, 0.004, pow(max(rClamp, 1e-4), 2.02));
    // Crisp monoclinic bevel slope along perimeter
    float dThick = abs(q.z) - halfT;
    float dBevel = (abs(q.z) * 0.94 + max(dRim + 0.055, 0.0) * 0.26) - (maxThick + 0.009);

    vec2 d2 = vec2(max(dRim, 0.0), max(dThick, 0.0));
    float dBox = length(d2) + min(max(dRim, dThick), 0.0);
    float d = max(dBox, dBevel);

    // Edge factor: 1.0 right along thin outer translucent gypsum margin
    float edgeFac = smoothstep(.5,1.,r2D+.65*rimJag);
    return vec2(d, edgeFac);
}

// Evaluate a single oriented blade with conservative bounding-sphere early reject
void evalBlade(
    vec3 p, vec3 root, float azim, float elev, float roll,
    float len, float halfW, float maxThick, float notchAmt, float bendAmt,
    inout float bestD, inout float bestEdge, inout float bestId, float idVal
) {
    // Blade geometric center for tight bounding sphere culling
    float ca = cos(azim), sa = sin(azim);
    float ce = cos(elev), se = sin(elev);
    vec3 dirOut = vec3(ca * ce, se, sa * ce);
    vec3 center = root + dirOut * (0.44 * len);
    float boundR = max(0.60 * len, halfW) + maxThick + 0.04;

    vec3 diff = p - center;
    float cullR = boundR + max(bestD, 0.0);
    if (dot(diff, diff) > cullR * cullR) return;

    // Build orthonormal crystal blade basis:
    // U = outward radial length axis, V = blade width tangent, W = blade face normal
    vec3 side0 = normalize(vec3(-sa, 0.0, ca));
    vec3 up0   = cross(side0, dirOut);
    float cr = cos(roll), sr = sin(roll);
    vec3 V = side0 * cr + up0 * sr;
    vec3 W = -side0 * sr + up0 * cr;

    vec3 rel = p - root;
    vec3 q = vec3(dot(rel, dirOut), dot(rel, V), dot(rel, W));

    vec2 res = sdGypsumBlade(q, len, halfW, maxThick, notchAmt, bendAmt);
    // Crisp crystal interpenetration (very tiny root-only contact, sharp dihedral seams!)
    if (res.x < bestD) {
        bestD = res.x;
        bestEdge = res.y;
        bestId = idVal;
    }
}

// Full Desert Rose specimen SDF:
// Returns vec4(dist, matId, bladeEdgeFactor, bladeId)
// matId: 1.0 = sand-encrusted gypsum blades, basal plates replace the former spherical core
vec4 mapSpecimenFull(vec3 p, bool withFineSand) {
    float open = sat(uOpen);
    float bestD=10., bestEdge=0., bestId=0., matId=1.;
    // Both fans have buried, down-growing basal plates. Every blade contains
    // its own nucleation point, even at full spread.
    for(int i=0;i<61;i++){
        bool basal=i>=41;
        bool bud=basal?(i>=50 && i<55):i>=26;
        float id=float(i)+1.;
        vec3 h=hash33(vec3(id,42.,3.));
        vec3 r=hash33(vec3(19.,id,7.));
        float j=bud?id-27.:id-1.;
        float a=j*2.39996+.52*(h.x-.5);
        float e=1.32-1.92*j/(bud?14.:25.)+.37*(h.y-.5)-open*.19;
        float roll=(r.x-.5)*1.48;
        float len=(.61+.33*h.z-.19*max(e,0.))*(bud?.56:1.);
        if(basal){
            e=-.67-.43*r.z;
            a=(id-42.)*2.39;
            len=(.63+.18*h.z)*(bud?.61:1.);
            roll*=1.6;
        }
        if(i>=55){
            a=.68+.265*float(i-55);
            e=-.235-.19*h.y;
            len=.62+.19*r.z;
            roll=(h.z-.5)*1.78;
        }
        vec3 hub=bud?vec3(.485,.167,.27):vec3(-.174,.243,-.05);
        vec3 d=p-hub;
        if(length(d)>len*1.16+max(bestD,0.)) continue;
        d.zy=rot2(basal?0.:(bud?.62:.27))*d.zy;
        d.xy=rot2(basal?0.:(bud?.43:-.22))*d.xy;
        evalBlade(d,vec3(0),a,e,roll,len,len*(.315+.215*r.y),
            len*(.073+.048*r.z),h.y*h.y*.72,(r.x-.5)*.065,
            bestD,bestEdge,bestId,id);
    }
    // Multi-scale sintered quartz sand grain crust + crisp monoclinic gypsum terrace steps near edges!
    if (bestD < 0.06) {
        float coarseSand = (vnoise3(p * 34.0 + vec3(2.4, 8.1, 5.7)) - 0.5) * 0.0058;
        // Subtle monoclinic gypsum cleavage terrace steps along cleaner outer bevel margins
        float stepBand = sin(bestEdge * 27.0 + bestId * 2.7 + vnoise3(p * 18.0) * 2.4);
        float clevStep = smoothstep(0.65, 0.95, stepBand) * smoothstep(0.45, 0.92, bestEdge) * 0.0013;
        float crust = coarseSand - clevStep;
        if (withFineSand && bestD < 0.025) {
            // Mix two grain scales (varied-size desert quartz grains, zero polka-dot uniformity!)
            vec3 sg1 = sandGrainField(p * 88.0);
            vec3 sg2 = sandGrainField(p * 118.0 + vec3(7.3, 2.9, 5.1));
            float sandWeight = mix(1.0, 0.44, bestEdge);
            float beads = sg1.x * 0.62 + sg2.x * 0.38;
            crust -= (beads - 0.24) * 0.0024 * sandWeight;
        }
        bestD += crust;
    }

    // The irregular sand intersection limits the visible part of each blade.
    float dClip = bestD;
    return vec4(dClip, matId, bestEdge, bestId);
}

float mapDist(vec3 p) {
    return mapSpecimenFull(p, true).x;
}

float mapDistCoarse(vec3 p) {
    return mapSpecimenFull(p, false).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00055, 0.00032 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarching with 5-step binary bisection on sign crossing
vec4 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec4 h = mapSpecimenFull(p, true);
        float hitEps = max(0.00042, 0.00024 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapSpecimenFull(ro + rd * t, true);
            }
            return vec4(t, h.y, h.z, h.w);
        }
        tPrev = t;
        t += clamp(h.x * 0.68, 0.00018, 0.22);
        if (t > maxT) break;
    }
    return vec4(maxT, -1.0, 0.0, 0.0);
}

// Clean soft shadow over coarse specimen geometry (smooth penumbra, no contour rings)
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
        float h = 0.016 * float(i * i);
        float d = mapDistCoarse(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.28 / float(i));
    }
    return clamp(ao, 0.12, 1.0);
}

// Smooth Saharan sun/inspection sweep so shadows rake across blades & quartz grains glint
float sunSweep() {
    return 0.38 * sin(phase());
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = sunSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.4 + 1.0 * sw, 2.8, 2.1) - p * 0.12);
        keyCol  = vec3(1.36);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.32);
        rimDir  = normalize(vec3(0.6, 2.1, -3.1));
        rimCol  = vec3(0.46);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.8, 0.72, 1.05 + 0.8 * sw));
        keyCol  = vec3(1.88, 1.62, 1.28);
        fillDir = normalize(vec3(2.6, 1.2, 1.2));
        fillCol = vec3(0.18, 0.21, 0.26);
        rimDir  = normalize(vec3(1.3, 1.0, -2.8));
        rimCol  = vec3(0.42, 0.46, 0.52);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.7 + 0.7 * sw, 1.25, -3.6));
        keyCol  = vec3(2.10, 1.72, 1.26);
        fillDir = normalize(vec3(-1.2, 1.9, 2.8));
        fillCol = vec3(0.24, 0.26, 0.30);
        rimDir  = normalize(vec3(2.4, 1.3, -2.2));
        rimCol  = vec3(1.22, 1.08, 0.92);
    } else {
        keyDir  = normalize(vec3(-3.3 + sw, 2.2, -.67 - sw) - p * 0.12);
        keyCol  = vec3(1.48, 1.35, 1.15);
        fillDir = normalize(vec3(2.9, 1.8, 0.8));
        fillCol = vec3(0.37, 0.46, 0.61);
        rimDir  = normalize(vec3(0.9, 2.0, -3.1));
        rimCol  = vec3(0.56, 0.53, 0.48);
    }
}

// Oren-Nayar rough diffuse reflectance (essential for dry matte sand-encrusted mineral!)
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

// GGX microfacet specular
float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.04);
    float r2 = r * r;
    float a2 = max(0.002, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(6.5, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// Shade sand-encrusted monoclinic gypsum blades
vec3 shadeDesertRose(vec3 p, vec3 n, vec3 rd, float matId, float edgeFac, float bladeId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.015, keyDir, 3.0);
    float ao = calcAO(p, n);

    // Multi-scale sintered quartz sand grain micro-detail (varied-size natural desert sand!)
    vec3 grainMed  = sandGrainField(p * 88.0);
    vec3 grainFine = sandGrainField(p * 138.0 + vec3(4.3, 9.1, 2.7));
    float macroVar = fbm3(p * 5.2 + vec3(bladeId * 0.7, 1.2, 3.4));
    float growthBand = 0.5 + 0.5 * sin(edgeFac * 22.0 + macroVar * 3.2 + bladeId * 2.7);
    float clevLine   = smoothstep(0.76, 0.96, 1.0 - growthBand) * smoothstep(0.42, 0.94, edgeFac);

    // Perturb shading normal with crisp multi-scale granular sand + crystalline gypsum rim striae
    vec3 grainPert = vec3(
        vnoise3(p * 125.0 + vec3(1.7, 0.0, 0.0)) - 0.5,
        vnoise3(p * 125.0 + vec3(0.0, 1.7, 0.0)) - 0.5,
        vnoise3(p * 125.0 + vec3(0.0, 0.0, 1.7)) - 0.5
    ) + 0.45 * vec3(
        vnoise3(p * 255.0 + vec3(5.2, 0.0, 0.0)) - 0.5,
        vnoise3(p * 255.0 + vec3(0.0, 5.2, 0.0)) - 0.5,
        vnoise3(p * 255.0 + vec3(0.0, 0.0, 5.2)) - 0.5
    );
    vec3 nSand = normalize(n + grainPert * mix(0.36, 0.17, edgeFac));

    // Authentic Saharan / Chihuahuan desert rose palette (linear RGB):
    // Deep iron-oxide stained rose-terracotta crevices -> warm sand-ochre blades -> pale gypsum crystal bevels!
    vec3 colIronClay   = vec3(0.24, 0.102, 0.056);  // richer iron-oxide terracotta in core & grain pits
    vec3 colSandBuff   = vec3(0.455, 0.264, 0.147);  // warm Saharan desert rose sand-ochre
    vec3 colRoseGold   = vec3(0.55, 0.318, 0.197);  // subtle rose-terracotta blade tone
    vec3 colGypsumEdge = vec3(0.69, 0.575, 0.445);  // pale evaporite monoclinic gypsum margin

    float bladeTint = hash11(bladeId * 13.7 + 2.3);
    vec3 baseCol = mix(colSandBuff, colRoseGold, 0.45 * bladeTint + 0.55 * macroVar);
    float rootDark = 1.-smoothstep(.14,.62,length(p-vec3(-.174,.243,-.05)));
    baseCol = mix(baseCol, colIronClay, 0.48 * rootDark + 0.28 * (1.0 - ao));

    // Evaporite crystal zoning + sharp monoclinic terrace cleavage lines along outer beveled rims
    baseCol = mix(baseCol, colGypsumEdge, (.53+.43*macroVar)*smoothstep(.68,1.04,edgeFac+.28*(macroVar-.5)+.07*(grainMed.y-.5)));
    baseCol *= (0.49 + .66*macroVar + 0.15 * growthBand) * (1.0 - 0.09 * clevLine);

    // Individual protruding sand grain tonal contrast + iron-oxide rim dust tucked in inter-grain seams!
    float grainTone = mix(0.57, 1.50, grainMed.y * .32 + grainFine.y * .68);
    float interGrainDust = (1.0 - grainMed.z) * mix(0.85, 0.25, edgeFac);
    // Sand inclusions interrupt successive pale overgrowths.
    float silt=vnoise3(p*207.);
    float pocket=fbm3(p*19.+bladeId);
    float zone=edgeFac+.074*(pocket-.5)+.035*(silt-.5);
    float lamina=smoothstep(.8,.98,sin(zone*39.+bladeId+macroVar*4.))*smoothstep(.35,.72,zone);
    baseCol *= mix(1.,grainTone,.4)+.39*(silt-.5)+.48*(pocket-.5)
             +.38*grainFine.x-.14*lamina;
    baseCol=mix(baseCol,vec3(.81,.694,.531),.56*smoothstep(.91,1.01,zone));
    baseCol = mix(baseCol, colIronClay * 0.95, 0.12 * interGrainDust);

    if (uLightMode == 1) {
        float l = dot(baseCol, vec3(0.2126, 0.7152, 0.0722));
        baseCol = vec3(sat(0.09 + l * 1.18));
    }

    // Dry matte Oren-Nayar sandstone diffuse + warm inter-petal desert bounce light
    float diffKey  = orenNayar(nSand, v, keyDir, 0.88) * sh;
    float diffFill = max(dot(nSand, fillDir) * 0.5 + 0.5, 0.0);
    float diffRim  = max(dot(nSand, rimDir), 0.0);

    vec3 bounceCol = (uLightMode == 1)
        ? mix(vec3(0.055), vec3(0.16), 0.5 + 0.5 * n.y)
        : mix(vec3(0.19, 0.104, 0.055), vec3(0.21, 0.181, 0.16), 0.5 + 0.5 * n.y);
    if (uLightMode == 3) bounceCol *= 0.50;

    // Translucent evaporite gypsum rim transmission glow
    float thinBlade = pow(max(sat(edgeFac), 1e-4), 1.65);
    float backDot = pow(max(sat(dot(v, -keyDir + n * 0.42)), 1e-4), 2.2);
    float rimWrap = pow(max(sat(dot(v, -rimDir + n * 0.32)), 1e-4), 2.2);
    float sssGain = (uLightMode == 3) ? 1.15 : ((uLightMode == 2) ? 0.48 : 0.26);
    vec3 sssTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.92, 0.54, 0.24);
    vec3 sssGlow = sssTint * (0.04 + 0.96 * thinBlade) * (keyCol * backDot * sssGain + rimCol * rimWrap * 0.28);

    // Subtle dry-crystal sheen + fwidth-filtered quartz sand micro-facet sparkle + silky gypsum rim glint!
    float pFW = min(length(fwidth(p)), 0.05);
    float sparkFade = 1.0 - smoothstep(0.004, 0.016, pFW);
    vec3 hKey = normalize(v + keyDir);
    vec3 cellId = floor(p * 125.0);
    vec3 microN = normalize(n + (hash33(cellId) - 0.5) * 1.25);
    float quartzSpark = pow(max(dot(microN, hKey), 0.0), 38.0) * smoothstep(0.46, 0.88, grainFine.y) * sh * sparkFade;
    float drySpec = ggxSpec(nSand, v, keyDir, 0.62) * sh * 0.11;
    float edgeSpec = ggxSpec(nSand, v, keyDir, 0.30) * sh * thinBlade * 0.18;

    vec3 specCol = (uLightMode == 1) ? vec3(0.75) : vec3(1.0, 0.94, 0.84);

    vec3 col = ao * ao * baseCol * (
        keyCol * diffKey * 1.15 +
        fillCol * diffFill * 0.50 +
        rimCol * diffRim * 0.36 +
        bounceCol
    ) + sssGlow * (ao*ao*(.12+.88*sh))
      + specCol * keyCol * (drySpec + edgeSpec + quartzSpark * .32 * (.17+grainFine.x));

    return max(col, vec3(0.0));
}

// Shallow accumulation in the lee of the intergrowth
float bed(vec2 x){
    vec3 q=vec3(x,1.3);
    float m=vnoise3(q*2.7);
    float ripple=sin(dot(x,vec2(8.,13.))+4.*m);
    return .135*exp(-1.6*dot(x,x))+.018*(m-.5)+.009*ripple+
           .007*(vnoise3(q*10.)-.5)+.002*(vnoise3(q*35.)-.5);
}
vec3 shadeSandBed(vec3 p, vec3 rd){
    vec3 l,k,f,fc,r,rc;
    getLightRig(p,l,k,f,fc,r,rc);
    vec2 x=p.xz, e=vec2(.004,0);
    vec3 n=normalize(vec3(bed(x-e)-bed(x+e),.008,bed(x-e.yx)-bed(x+e.yx)));
    float m=fbm3(p*3.);
    float focus=1.-smoothstep(.75,2.,length(x));
    vec3 g=sandGrainField(p*117.);
    vec3 grit=sandGrainField(p*58.+3.);
    float clump=smoothstep(.36,.71,vnoise3(p*7.));
    float grains=(g.y-.5)*.64+g.x*1.19+.22*(g.z-.7)+clump*(grit.x*.98+.47*(grit.y-.5));
    vec3 albedo=mix(vec3(.114,.093,.075),vec3(.39,.249,.139),m*m);
    float sh=softShadow(p+.006*n,l,2.8);
    float ao=calcAO(p,vec3(0,1,0));
    vec3 light=vec3(.155,.18,.24)+k*sh*max(.0,dot(n,l))*.54;
    return albedo*light*ao*ao*(.29+.71*focus)*(1.+focus*grains);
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
    float a=.03+.27*sin(phase());
    float b=.56+.095*cos(phase());
    at = uCamMode==1 ? vec3(-.15,.43,.13) : vec3(-.012,.298,.018);
    eye=at+3.12*vec3(sin(a)*cos(b),sin(b),cos(a)*cos(b));
    focal=uCamMode==1?8.1:3.12;
    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    for(int i=0;i<5;i++)groundT=(bed(eye.xz+rd.xz*groundT)-eye.y)/rd.y;
    vec4 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return (uLightMode == 1) ? vec3(0.11) : vec3(0.085, 0.078, 0.072);
        }
        return shadeSandBed(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeDesertRose(p, n, rd, hit.y, hit.z, hit.w);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.90 : ((uLightMode == 2 || uLightMode == 3) ? 1.02 : 0.95);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
