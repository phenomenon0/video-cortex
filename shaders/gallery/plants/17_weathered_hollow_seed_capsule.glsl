#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Quadratic smin/smax, tetrahedral SDF normals, and box/capsule primitives adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-17-weathered-hollow-seed-capsule
//
// Weathered Hollow Seed Capsule — Mesh-to-Distance-Field Baking & Thin-Wall Error Study
// =====================================================================================
// Procedural botanical seed capsule with 5-carpel fibrous longitudinal ribs, sun-bleached
// weathered woody husk exterior, papery pale interior cavity with gnarled dry columella,
// delicate scalloped partial septa, nestled mahogany seeds, and a split-shell cutaway
// revealing a tapered wall that intentionally dips below one voxel thickness near the upper
// dehiscent rim.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution      - viewport dimensions in pixels
//   uTime            - elapsed seconds (hero sampled at t = 1.2)
//   uOpen            - 0.0 = natural split-shell cutaway; 1.0 = widened cutaway + slice diagnostic
//   uLightMode       - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode         - 0 = Hero 3/4 framing, 1 = ~2.5x Macro thin-wall & fibrous rim close-up,
//                      2 = Reverse 3/4 back husk & opposite split-lip view,
//                      3 = Oblique grazing close-up along the split capsule lip & cavity
//
// Study-Specific Uniforms (all safely default to 0 / 0.0):
//   uDiagMode        - 0 = PBR Hero; 1 = Sampled 3D voxel-grid SDF reconstruction;
//                      2 = Sign disagreement & missed thin-wall segments overlay;
//                      3 = World-space distance error heatmap & cutaway slice isolines;
//                      4 = Split comparison (left: analytic geometry, right: sampled field)
//   uGridRes         - virtual uniform 3D voxel grid resolution (0 defaults to 64; try 32, 64, 128)
//   uNaiveStep       - 0 = conservative stepping + 5-step bisection; 1 = naive unrefined stepping
//   uSubvoxelOffset  - fractional grid offset in [0, 1)^3 for subvoxel alignment sweeps
//   uCamYaw          - optional azimuth offset in radians (default 0.0) for reverse/orbit inspection

precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform int uDiagMode;
uniform int uGridRes;
uniform int uNaiveStep;
uniform vec3 uSubvoxelOffset;
uniform float uCamYaw;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// Uniform 3D voxel grid world-space bounds for virtual mesh-to-SDF baking
const vec3 GRID_MIN = vec3(-1.35, -0.05, -1.35);
const vec3 GRID_MAX = vec3( 1.35,  2.65,  1.35);
const float GRID_SIZE = 2.70;

// --- Utility & Procedural Noise (Hoskins Hash without Sine) ---

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3D(p);
        p = p * 2.05 + vec3(17.3, 31.1, 11.7);
        a *= 0.5;
    }
    return v;
}

float fbm4(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3D(p);
        p = p * 2.07 + vec3(13.1, 29.7, 19.3);
        a *= 0.5;
    }
    return v;
}

// Quilez quadratic polynomial smooth min / max
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

vec2 rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + vec3(1e-7) * sign(rd + vec3(1e-8)));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tSmall = min(t0, t1);
    vec3 tBig = max(t0, t1);
    float tNear = max(max(tSmall.x, tSmall.y), tSmall.z);
    float tFar = min(min(tBig.x, tBig.y), tBig.z);
    return vec2(tNear, tFar);
}

// --- Capsule Local Frame & Botanical Profile ---

// Natural resting cant on studio bench while keeping woody basal pedicel grounded cleanly
vec3 toCapsuleLocal(vec3 p) {
    vec3 q = p - vec3(0.0, 0.015, 0.0);
    // Gentle 7.5-degree natural organic lean
    q.xy = rot2(0.125) * q.xy;
    q.zy = rot2(-0.05) * q.zy;
    // Slight botanical spine bow along vertical axis
    float h = sat(q.y / 2.25);
    q.x -= 0.052 * sin(h * PI) - 0.022 * h * h;
    q.z -= 0.028 * sin(h * PI * 1.15);
    return q;
}

// Outer urn-ovoid radius profile R(y) + analytical slope dR/dy in one cheap pass
// (eliminates extra finite-difference calls inside 8-corner voxel sampling)
float capsuleProfileRadiusEx(float y, out float dRdy) {
    float t = sat((y-.24)/2.02);
    float u = 1.-t;
    // Cubic growth envelope and an everted rim on the dried valves.
    float r=.14*u*u*u+3.*1.57*t*u*u+3.*.61*t*t*u+.32*t*t*t;
    dRdy=(4.29*u*u-5.76*t*u-.87*t*t)/2.02;
    float v=max(0.,t-.80);
    dRdy+=6.*v/2.02;
    return r+3.*v*v;
}

float capsuleProfileRadius(float y) {
    float unusedSlope;
    return capsuleProfileRadiusEx(y, unusedSlope);
}

// Intentional botanical wall-thickness taper (world units, true unit-gradient thickness):
// Sturdy woody base (~0.118) -> mid-wall (~0.062) -> upper shell (~0.036, solidly >1.7dx at 128^3, <1dx at 64^3)
// -> wafer-thin papery apical rim lip (~0.014, explicitly <1dx even at 128^3)!
float capsuleWallThickness(vec3 q) {
    float h = sat((q.y - 0.34) / 1.88);
    float lowerT = mix(0.118, 0.062, smoothstep(0.0, 0.42, h));
    float midT = mix(lowerT, 0.036, smoothstep(0.38, 0.78, h));
    float upperT = mix(midT, 0.014, smoothstep(0.76, 0.98, h));
    float ang = atan(q.z, q.x+1.e-8);
    float lobe = 0.5 + 0.5 * cos(5.0 * ang + 0.18 * q.y);
    float ribThick = mix(0.90, 1.08, lobe);
    return clamp(upperT * ribThick, 0.013, 0.135);
}

// Smooth outer shell SDF with analytical slope gradient normalization (|grad d| ~ 1.0)
float capsuleOuterSmooth(vec3 q, out float outAng, out float outLobe) {
    float rCyl = length(q.xz);
    float ang = atan(q.z, q.x+1.e-8);
    outAng = ang;

    float t = sat((q.y - 0.24) / 2.02);
    float dRdy;
    float profR = capsuleProfileRadiusEx(q.y, dRdy);

    vec2 dir=q.xz/max(.001,rCyl);
    vec3 grain=vec3(dir*6.,q.y*1.55);
    float irregular=noise3D(grain)-.5;
    float a=ang+.044*q.y+.041*irregular+.032*sin(3.*ang+q.y*2.);
    float lobe=.5+.5*cos(5.*a);
    outLobe=lobe;
    float fold=exp(-lobe*13.);
    float swelling=.10*sin(t*PI)+.065*smoothstep(.6,1.,t);
    float bundle=noise3D(grain*vec3(4.,4.,1.4)+irregular)-.5;
    float relief=swelling*(lobe-.42-.48*fold+.58*irregular+.22*bundle);
    float radial=(rCyl-profR-relief)*inversesqrt(1.+dRdy*dRdy);
    return max(radial,.24-q.y);
}

// Keep a common mid-surface for both faces so the grooves cannot pierce the lip.
float tear(vec3 q,float opened){
    float r=length(q.xz);
    vec2 dir=q.xz/max(r,.001);
    float a=atan(q.z,q.x+1.e-8);
    float h=sat((q.y-.47)/1.76);
    float w=fbm3(vec3(q.y*14.,3.*dot(dir,vec2(-.854,.52)),3.2))-.44;
    float side=dot(dir,vec2(-.854,.52));
    float breadth=.49+.078*sin(5.*h)+.17*h+.09*sin(q.y*5.+side*2.)+.088*w;
    float halfAngle=mix(breadth,1.34,opened);
    float gap=abs(side)*cos(halfAngle)-dot(dir,vec2(.52,.854))*sin(halfAngle);
    float lower=mix(.51,.34,opened)+side*side*.57-q.y+.04*w;
    float opening=smax(gap*r,lower,.108);
    float phase=5.*(a+.092+.026*sin(3.*a+4.2));
    float l=.5+.5*cos(phase);
    float apex=2.15+.085*sin(2.*a+.5)+.067*cos(3.*a)-.43*exp(-l*9.)+.127*(fbm3(vec3(dir*12.,1.7))-.45);
    return max(-opening,(q.y-apex)*.43);
}

// Grounded woody pedicel stem & closely-cupping dried calyx bracts
float capsuleBaseAndCalyxSDF(vec3 q) {
    float stem = sdCapsule(q, vec3(0.0, -0.04, 0.0), vec3(0.0, 0.34, 0.0), 0.11 + 0.058 * smoothstep(0.12, 0.34, q.y));
    float basePad = sdEllipsoid(q-vec3(.01,.008,.005),vec3(.143,.104,.138));
    // Fluted woody stem ribs
    float stemRib = 0.010 * cos(10.0 * atan(q.z, q.x+1.e-8)) * smoothstep(0.02, 0.32, q.y);
    float d = smin(stem - stemRib, basePad, 0.048);

    // 5 weathered woody calyx bracts cupping tightly along the lower capsule curve (tucked, organic, non-spiky)
    float ang = atan(q.z, q.x+1.e-8);
    float rCyl = length(q.xz);
    float sector = mod(ang + PI / 5.0, TAU / 5.0) - PI / 5.0;
    float tS = sat((q.y - 0.22) / 0.29);
    float sepalW = 0.21 * (1.0 - 1.04 * tS * tS);
    float sepalArc = abs(sector) * max(rCyl, 0.12) - sepalW * 0.52;
    // Hug the lower capsule belly closely and curl gently inward at tips instead of poking outward
    float hugR = capsuleProfileRadius(q.y) + 0.006 + 0.016 * sin(tS * PI);
    float sepalThick = mix(0.038, 0.020, tS);
    float dSepal = smax(abs(rCyl - hugR) - sepalThick, smax(sepalArc, max(0.22 - q.y, q.y - 0.60), 0.018), 0.015);
    d = smin(d, dSepal * 0.85, 0.038);
    return d;
}

// Interior botanical structure: gnarled dry central columella, gently waved papery septa, & nestled seeds
float capsuleInteriorSDF(vec3 q, out int interiorId) {
    interiorId = 0;

    // 1. Slender gnarled dry woody columella stalk rising from basal receptacle
    vec3 qc = q;
    qc.x -= 0.028 * sin(q.y * 4.0 + 0.4)+.085*smoothstep(1.15,1.7,q.y)+.008*sin(23.*q.y);
    qc.z -= 0.020 * cos(q.y * 3.3);
    float hCol = sat((q.y - 0.34) / 1.32);
    float rCol = mix(0.084, 0.018, hCol) + 0.006 * cos(5.0 * atan(qc.z, qc.x+1.e-8) + q.y * 2.2);
    float dCol = sdCapsule(qc, vec3(0.0, 0.34, 0.0), vec3(0.0, 1.57, 0.0), rCol);
    // Placental cushion and remnant of the style
    float dNode = sdEllipsoid(qc - vec3(0.0, 0.74, 0.0), vec3(0.095, 0.14, 0.095));
    float dTip = sdEllipsoid(qc - vec3(0.0, 1.575, 0.0), vec3(0.018, 0.029, 0.018));
    dCol = smin(dCol, dNode, 0.048);
    dCol = smin(dCol, dTip, 0.025);

    // 2. Delicate organically waved papery partial septa fused seamlessly into columella
    float dSepta = 1e5;
    for (int i = 0; i < 3; i++) {
        float sa = -2.65 + float(i) * 1.05;
        vec2 sdDir = vec2(cos(sa), sin(sa));
        vec2 sdPerp = vec2(-sdDir.y, sdDir.x);
        float along = dot(q.xz, sdDir);
        float warp = .020*sin(22.*along+q.y*16.)+.032 * sin(along * 5.2 + q.y * 3.0 + float(i) * 1.7);
        float across = abs(dot(q.xz, sdPerp) - warp);
        float hS = sat((q.y - 0.42) / 1.02);
        // Softly scalloped parchment membrane radiating backward toward inner locule wall
        float maxReach = 0.36 * sin(hS * PI) * (1.12 - 0.42 * hS) + 0.055 * sin(q.y * 15.0 + float(i)) + .08*(noise3D(q*16.)-.5);
        // Sturdy representable root tapering gracefully to a thin papery rim (no floating fragments at 64^3)
        float sepThick = mix(0.022, 0.012, sat(along / 0.26));
        float dWing = smax(across - sepThick, smax(-0.02 - along, max(along - maxReach, max(0.44 - q.y, q.y - 1.44)), 0.016), 0.010);
        dSepta = min(dSepta, dWing);
    }
    float dStruct = smin(dCol, dSepta, 0.016);

    // The retained seeds are borne on short funicles coming off the placenta.
    float dSeeds=2.;
    for(int j=0;j<3;j++){
        vec3 center=j==0?vec3(-.103,.72,.18):j==1?vec3(.198,.85,.103):vec3(.093,.616,.234);
        vec3 attach=vec3(.01,center.y+.072,.0);
        vec3 axis=normalize(attach-center);
        vec3 side=normalize(cross(vec3(0,1,0),axis));
        vec3 v=q-center;
        vec3 b=vec3(dot(v,side),dot(v,axis),dot(v,cross(axis,side)));
        float width=1.-.29*clamp(b.y/.14,-1.,1.);
        float d=sdEllipsoid(b,vec3(.10*width,.142,.085*width));
        dSeeds=min(dSeeds,d);
        dStruct=smin(dStruct,sdCapsule(q,attach,center+.11*axis,.021),.015);
    }

    if (dSeeds < dStruct) {
        interiorId = 2; // nestled seed
        return dSeeds;
    }
    interiorId = 1; // columella / septa
    return dStruct;
}

// --- Exact Analytic Procedural Seed Capsule SDF ---
// Ground truth used both for Hero rendering and as the exact field sampled by the 3D voxel grid.
float capsuleAnalyticSDF(vec3 p, float openAmt) {
    vec3 q = toCapsuleLocal(p);

    // Coarse bounding sphere skip for fast empty-space & 8-corner voxel sampling
    float dBound = length(q - vec3(0.0, 1.15, 0.0)) - 1.32;
    if (dBound > 0.22) {
        return dBound;
    }

    float ang, lobe;
    float dOuterSmooth = capsuleOuterSmooth(q, ang, lobe);
    float wallT = capsuleWallThickness(q);
    float dInner=smax(dOuterSmooth+wallT,.415+.26*dot(q.xz,q.xz)-q.y,.067);
    float dShell=smax(dOuterSmooth,-dInner,.005);
    float dSplitShell=smax(dShell,tear(q,openAmt),.003);

    // Grounded woody base & calyx bracts
    float dBase = capsuleBaseAndCalyxSDF(q);
    float dCapsule = smin(dSplitShell, dBase, 0.024);

    // Interior columella, septa & seeds
    int intId;
    float dInterior = capsuleInteriorSDF(q, intId);
    dCapsule = min(dCapsule, dInterior);

    return dCapsule;
}

// --- Virtual 3D Uniform Voxel Grid Sampler (Trilinear Baked Distance Field) ---
float getGridN() {
    return (uGridRes > 0) ? clamp(float(uGridRes), 16.0, 256.0) : 64.0;
}

float capsuleSampledSDF(vec3 p, float openAmt, float gridN, vec3 subOff) {
    float dx = GRID_SIZE / gridN;
    vec3 clampedP = clamp(p, GRID_MIN, GRID_MAX - vec3(dx * 0.001));
    float outsideDist = length(p - clampedP);

    vec3 g = (clampedP - GRID_MIN) / dx - subOff;
    vec3 i0 = floor(g);
    vec3 f = clamp(g - i0, 0.0, 1.0);
    vec3 baseP = GRID_MIN + (i0 + subOff) * dx;

    float d000 = capsuleAnalyticSDF(baseP + vec3(0.0, 0.0, 0.0) * dx, openAmt);
    float d100 = capsuleAnalyticSDF(baseP + vec3(1.0, 0.0, 0.0) * dx, openAmt);
    float d010 = capsuleAnalyticSDF(baseP + vec3(0.0, 1.0, 0.0) * dx, openAmt);
    float d110 = capsuleAnalyticSDF(baseP + vec3(1.0, 1.0, 0.0) * dx, openAmt);
    float d001 = capsuleAnalyticSDF(baseP + vec3(0.0, 0.0, 1.0) * dx, openAmt);
    float d101 = capsuleAnalyticSDF(baseP + vec3(1.0, 0.0, 1.0) * dx, openAmt);
    float d011 = capsuleAnalyticSDF(baseP + vec3(0.0, 1.0, 1.0) * dx, openAmt);
    float d111 = capsuleAnalyticSDF(baseP + vec3(1.0, 1.0, 1.0) * dx, openAmt);

    float dx00 = mix(d000, d100, f.x);
    float dx10 = mix(d010, d110, f.x);
    float dx01 = mix(d001, d101, f.x);
    float dx11 = mix(d011, d111, f.x);

    float dxy0 = mix(dx00, dx10, f.y);
    float dxy1 = mix(dx01, dx11, f.y);

    float dInterp = mix(dxy0, dxy1, f.z);
    return (outsideDist > 0.0) ? (outsideDist + max(dInterp, 0.0)) : dInterp;
}

// --- Raymarching (Analytic & Sampled, Conservative + Bisection vs Naive) ---

struct HitInfo {
    bool hit;
    float t;
    bool isBench;
};

HitInfo marchAnalytic(vec3 ro, vec3 rd, float openAmt) {
    HitInfo res;
    res.hit = false;
    res.t = 25.0;
    res.isBench = false;

    float tBench = (rd.y < -1e-5) ? (-ro.y / rd.y) : 1e5;
    if (tBench < 0.0 || tBench > 24.0) tBench = 1e5;

    vec2 box = rayBox(ro, rd, GRID_MIN, GRID_MAX);
    float tCap = 1e5;
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tEnd = min(box.y, tBench);
        float tPrev = t;
        const float hitEps = 0.0008;
        const float minStep = 0.00035; // < 0.5 * hitEps (prompt.md H.3)

        for (int i = 0; i < 190; i++) {
            vec3 p = ro + rd * t;
            float d = capsuleAnalyticSDF(p, openAmt);
            if (d < hitEps) {
                if (d < 0.0 && i > 0) {
                    float a = tPrev;
                    float b = t;
                    for (int k = 0; k < 5; k++) {
                        float m = 0.5 * (a + b);
                        if (capsuleAnalyticSDF(ro + rd * m, openAmt) < 0.0) b = m;
                        else a = m;
                    }
                    t = 0.5 * (a + b);
                }
                tCap = t;
                break;
            }
            tPrev = t;
            t += max(d * 0.52, minStep);
            if (t > tEnd) break;
        }
    }

    if (tCap < tBench && tCap < 24.0) {
        res.hit = true;
        res.t = tCap;
        res.isBench = false;
    } else if (tBench < 24.0) {
        res.hit = true;
        res.t = tBench;
        res.isBench = true;
    }
    return res;
}

HitInfo marchSampled(vec3 ro, vec3 rd, float openAmt, float gridN, vec3 subOff, bool naive) {
    HitInfo res;
    res.hit = false;
    res.t = 25.0;
    res.isBench = false;

    float tBench = (rd.y < -1e-5) ? (-ro.y / rd.y) : 1e5;
    if (tBench < 0.0 || tBench > 24.0) tBench = 1e5;

    float dx = GRID_SIZE / gridN;
    vec2 box = rayBox(ro, rd, GRID_MIN, GRID_MAX);
    float tCap = 1e5;
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tEnd = min(box.y, tBench);
        float tPrev = t;

        if (naive) {
            // Naive unrefined sphere tracing on sampled grid: raw step with ~1-voxel floor and no refinement/bisection.
            for (int i = 0; i < 64; i++) {
                float d = capsuleSampledSDF(ro + rd * t, openAmt, gridN, subOff);
                if (d < 0.0010) {
                    tCap = t;
                    break;
                }
                t += max(d * 1.15, 0.92 * dx);
                if (t > tEnd) break;
            }
        } else {
            // Conservative stepping + near-zero sub-voxel cap + single grazing local-min bracket + 5-step bisection
            const float hitEps = 0.0009;
            const float minStep = 0.00035; // < 0.5 * hitEps
            float tPrevPrev = t;
            float dPrev = 1e5;
            bool bracketUsed = false;
            for (int i = 0; i < 144; i++) {
                float d = capsuleSampledSDF(ro + rd * t, openAmt, gridN, subOff);
                if (d < hitEps) {
                    if (d < 0.0 && i > 0) {
                        float a = tPrev;
                        float b = t;
                        for (int k = 0; k < 5; k++) {
                            float m = 0.5 * (a + b);
                            if (capsuleSampledSDF(ro + rd * m, openAmt, gridN, subOff) < 0.0) b = m;
                            else a = m;
                        }
                        t = 0.5 * (a + b);
                    }
                    tCap = t;
                    break;
                }
                // Catch grazing-angle zero crossings over thin representable lips (bounded to 1 lean bracket per ray)
                if (!bracketUsed && i > 1 && dPrev < 0.20 * dx && d > dPrev) {
                    bracketUsed = true;
                    float lo = tPrevPrev;
                    float hi = t;
                    float tBest = tPrev;
                    float dBest = dPrev;
                    for (int k = 0; k < 3; k++) {
                        float m1 = lo + (hi - lo) * 0.35;
                        float m2 = lo + (hi - lo) * 0.65;
                        float dm1 = capsuleSampledSDF(ro + rd * m1, openAmt, gridN, subOff);
                        float dm2 = capsuleSampledSDF(ro + rd * m2, openAmt, gridN, subOff);
                        if (dm1 < dBest) { dBest = dm1; tBest = m1; }
                        if (dm2 < dBest) { dBest = dm2; tBest = m2; }
                        if (dm1 < dm2) hi = m2;
                        else lo = m1;
                    }
                    if (dBest < hitEps) {
                        if (dBest < 0.0) {
                            float a = tPrevPrev;
                            float b = tBest;
                            for (int k = 0; k < 5; k++) {
                                float m = 0.5 * (a + b);
                                if (capsuleSampledSDF(ro + rd * m, openAmt, gridN, subOff) < 0.0) b = m;
                                else a = m;
                            }
                            tBest = 0.5 * (a + b);
                        }
                        tCap = tBest;
                        break;
                    }
                }
                tPrevPrev = tPrev;
                tPrev = t;
                dPrev = d;
                float stepLen = d * 0.48;
                if (d < 1.0 * dx) {
                    stepLen = min(stepLen, 0.20 * dx);
                }
                t += max(stepLen, minStep);
                if (t > tEnd) break;
            }
        }
    }

    if (tCap < tBench && tCap < 24.0) {
        res.hit = true;
        res.t = tCap;
        res.isBench = false;
    } else if (tBench < 24.0) {
        res.hit = true;
        res.t = tBench;
        res.isBench = true;
    }
    return res;
}

// --- Unit-Sign Tetrahedral SDF Normals (Quilez / prompt.md H.2) ---

vec3 calcNormalAnalytic(vec3 p, float openAmt) {
    const float e = 0.00075;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * capsuleAnalyticSDF(p + k.xyy * e, openAmt) +
        k.yyx * capsuleAnalyticSDF(p + k.yyx * e, openAmt) +
        k.yxy * capsuleAnalyticSDF(p + k.yxy * e, openAmt) +
        k.xxx * capsuleAnalyticSDF(p + k.xxx * e, openAmt)
    );
}

// Cell-bridging tetrahedral gradient over the trilinear 3D voxel grid (e = 0.45*dx)
// Eliminates harsh C^0 trilinear voxel-face diamond faceting while faithfully reflecting grid resolution
vec3 calcNormalSampled(vec3 p, float openAmt, float gridN, vec3 subOff) {
    float e = max(0.0020, (GRID_SIZE / gridN) * 0.45);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * capsuleSampledSDF(p + k.xyy * e, openAmt, gridN, subOff) +
        k.yyx * capsuleSampledSDF(p + k.yyx * e, openAmt, gridN, subOff) +
        k.yxy * capsuleSampledSDF(p + k.yxy * e, openAmt, gridN, subOff) +
        k.xxx * capsuleSampledSDF(p + k.xxx * e, openAmt, gridN, subOff)
    );
}

// --- Soft Shadows & AO (prompt.md H.4: zero zebra banding) ---

float calcSoftShadow(vec3 ro, vec3 rd, float openAmt, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 40; i++) {
        vec3 p = ro + rd * t;
        float h = capsuleAnalyticSDF(p, openAmt);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.73, 0.012, 0.23);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 N, float openAmt) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.025 + 0.065 * float(i);
        float d = min(p.y + N.y * h, capsuleAnalyticSDF(p + N * h, openAmt));
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 1.85 * occ);
}

// --- Studio Environment & PBR Shading ---

vec3 studioEnv(vec3 rd) {
    return vec3(.031,.045,.042)*(.9+.43*rd.x-1.25*rd.y);
}

float ggxD(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / (PI * denom * denom + 1e-5);
}

float schlickG(float ndv, float ndl, float rough) {
    float k = rough + 1.0;
    k = (k * k) * 0.125;
    float gv = ndv / (ndv * (1.0 - k) + k);
    float gl = ndl / (ndl * (1.0 - k) + k);
    return gv * gl;
}

vec3 evalLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, float f0, float shadow) {
    vec3 H = normalize(L + V);
    float ndl = max(dot(N, L), 0.0);
    float ndv = max(dot(N, V), 0.001);
    float ndh = max(dot(N, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    float D = ggxD(ndh, rough);
    float G = schlickG(ndv, ndl, rough);
    float F = f0 + (1.0 - f0) * pow(max(1.0 - vdh, 0.0), 5.0);

    vec3 spec = vec3(D * G * F / (4.0 * ndv * ndl + 0.001));
    vec3 diff = (1.0 - F) * albedo / PI;
    return (diff + spec) * lightCol * ndl * shadow;
}

// Narkowicz ACES Filmic Tone Mapping Curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Scientific perceptually-ordered error heatmap (indigo -> teal -> emerald -> gold -> scarlet-white)
vec3 errorHeatmap(float t) {
    t = sat(t);
    vec3 c0 = vec3(0.08, 0.11, 0.24);
    vec3 c1 = vec3(0.07, 0.44, 0.58);
    vec3 c2 = vec3(0.24, 0.72, 0.46);
    vec3 c3 = vec3(0.96, 0.78, 0.18);
    vec3 c4 = vec3(0.96, 0.18, 0.16);
    vec3 c5 = vec3(1.00, 0.94, 0.86);

    vec3 col = mix(c0, c1, smoothstep(0.00, 0.22, t));
    col = mix(col, c2, smoothstep(0.22, 0.46, t));
    col = mix(col, c3, smoothstep(0.46, 0.72, t));
    col = mix(col, c4, smoothstep(0.72, 0.92, t));
    col = mix(col, c5, smoothstep(0.92, 1.00, t));
    return col;
}

// --- Material & Botanical Surface Shading ---

vec3 shadeSpecimenPBR(
    vec3 p, vec3 N, vec3 V, bool isBench, float openAmt,
    bool clayOverride, vec3 overrideAlbedo, float gridOverlayAmt, float dx
) {
    vec3 L=normalize(uLightMode==3?vec3(.45,.56,-1.):uLightMode==2?vec3(-1.,.19,.22):vec3(-.71,.94,.61));
    vec3 B=normalize(vec3(.65,.64,-.88));
    float dist=length(p.xz);
    if(isBench && dist>5.)return studioEnv(-V);
    float sh=1.;
    float ao=calcAO(p,N,openAmt);
    if(isBench){
        // Integrate the penumbra of the broad overhead source over the ovoid.
        vec3 axis=normalize(L*vec3(1.,1.4,1.));
        vec3 rel=p-vec3(-.095,1.05,.04);
        float along=max(0.,-dot(rel,axis));
        float clearance=length(rel+axis*along);
        sh=smoothstep(.43,1.01+.245*along,clearance);
        float grit=fbm3(p*48.)+.55*fbm3(p*175.);
        vec3 c=vec3(.081,.084,.070)*(.74+.41*grit)*(.32+.68*sh)*ao;
        c*=1.-.74*exp(-dist*3.8);
        return mix(c,studioEnv(-V),smoothstep(1.,5.,dist));
    }
    sh=calcSoftShadow(p+N*.009,L,openAmt,.016,4.,5.);
    vec3 q=toCapsuleLocal(p);
    float a,l;
    float d=capsuleOuterSmooth(q,a,l);
    int id;
    float inner=capsuleInteriorSDF(q,id);
    float wall=capsuleWallThickness(q);
    vec2 dir=q.xz/max(.001,length(q.xz));
    vec3 grain=vec3(dir*7.,q.y*1.3);
    float weather=fbm4(q*5.7);
    float twist=.034*(noise3D(grain)-.5)+.009*(noise3D(q*16.)-.5);
    vec2 strand=rot2(twist)*dir;
    vec3 g=vec3(strand,q.y);
    float vein=fbm3(g*vec3(36.,36.,3.));
    float hair=noise3D(g*vec3(185.,185.,14.));
    float pulp=fbm3(q*117.);
    // Patchy losses of the outer epidermis expose pale bundles.
    float scab=fbm4(q*10.+2.3*weather)+.19*(pulp-.47);
    float oxidized=smoothstep(.52,.66,scab+.17*(.6-l));
    float freckles=smoothstep(.58,.87,noise3D(q*127.)+.43*(scab-.56));
    float fissure=smoothstep(.69,.83,noise3D(g*vec3(71.,71.,5.)+weather));
    float bleached=smoothstep(.27,.68,.54*weather+.46*vein+.16*l);
    vec3 alb=mix(vec3(.085,.027,.009),vec3(.44,.289,.149),bleached);
    alb=mix(alb,vec3(.091,.032,.011),.63*oxidized);
    alb*=1.-.47*freckles*(.27+oxidized)-.37*fissure;
    float interiorWall=0.;
    float retained=0.;
    // Fine connections between longitudinal bundles, elongated along the carpel.
    vec2 net=vec2(a*15.9154943,q.y*8.)+vec2(.92*weather,1.8*weather+.52*vein);
    vec2 cell=floor(net);
    float f1=9.,f2=9.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 site=cell+vec2(i,j);
        vec2 seed=vec2(mod(site.x,100.),site.y);
        vec2 delta=site+.12+.76*vec2(hash13(vec3(seed,4.)),hash13(vec3(seed,7.)))-net;
        float dst=dot(delta,delta);
        f2=min(f2,max(f1,dst));
        f1=min(f1,dst);
    }
    float lace=(1.-smoothstep(.005,.097,f2-f1))*smoothstep(.31,.63,weather);
    alb*=1.+.34*lace;

    float bundleWeight=1.;
    float rough=.73;
    float trans=0.;
    vec3 T=vec3(-dir.y,0.,dir.x);
    if(inner<.003+gridOverlayAmt*dx){
        alb=vec3(.61,.442,.245)*(.49+fbm3(q*vec3(55.,6.,55.)));
        bundleWeight=.075;
        T*=.06;
        if(id==2){
            alb=mix(vec3(.033,.006,.003),vec3(.166,.052,.022),smoothstep(.25,.65,fbm4(q*18.)));
            rough=.385; retained=1.;
            T*=.22;
        }
    }else if(q.y>.45){
        float cavity=smoothstep(.18,.81,-d/wall);
        interiorWall=cavity;
        float exposed=1.-smoothstep(.001,.014,abs(tear(q,openAmt)));
        bundleWeight=1.-.78*cavity;
        float stain=smoothstep(.47,.70,scab)*(.27+.6*(1.-l));
        alb=mix(alb,vec3(.69,.554,.374)*(.64+.79*weather+.27*lace)*(1.-.71*stain),cavity);
        alb=mix(alb,vec3(.77,.555,.26),exposed*.87);
        trans=exp(-wall*28.)*(.55+.8*vein);
        T*=1.-.82*cavity;
    }
    if(q.y<.47 && inner>.003){bundleWeight*=.28;T*=.18;}
    alb*=max(.2,1.+bundleWeight*(.72*(vein-.45)+.59*(hair-.5))+.78*(pulp-.45));
    if(clayOverride){alb=overrideAlbedo;T*=0.;trans=0.;}
    vec3 n=normalize(N+T*(.54*(hair-.5)+.49*(vein-.44))+vec3(0.,.19*(pulp-.44),0.));
    float rim=calcSoftShadow(p+N*.011,B,openAmt,.022,4.,6.);
    vec3 c=evalLight(n,V,L,vec3(3.55,3.15,2.66),alb,rough,.029,sh);
    c+=evalLight(n,V,B,vec3(2.66,2.03,1.41),alb,rough,.036,rim);
    c+=alb*(vec3(.10,.114,.122)*(.68+.32*n.y)+vec3(.067,.026,.007))*ao*ao;
    c+=alb*vec3(1.,.51,.17)*trans*(.24+.94*sat(-dot(n,B)))*(uLightMode==3?2.8:.85);
    // Broad reflection from the open side of the chamber.
    vec3 fill=normalize(vec3(.44,.48,1.));
    float access=calcSoftShadow(p+N*.008,fill,openAmt,.018,3.,3.);
    c+=evalLight(n,V,fill,vec3(.68,.64,.59),alb,rough,.034,access);
    if(inner<.003+gridOverlayAmt*dx){
        c+=alb*vec3(.22,.171,.135)*(.35+.65*ao);
        vec3 R=reflect(-V,n);
        c+=retained*vec3(.19,.16,.128)*pow(sat(dot(R,normalize(vec3(-.21,.68,1.)))),31.);
    }
    // Light falls off toward the blind side of the chamber.
    float depth=sat(.61-q.z*.62-q.x*.31);
    c*=1.-.49*interiorWall*depth*(1.-smoothstep(1.48,2.23,q.y));
    return c+.003;
}

// --- Oblique Cutaway Diagnostic Slice Plane Evaluator ---
// Tilted ~38 degrees toward the viewer through the thin-wall zone so analytic vs sampled
// zero contours, isoline rings, distance error heatmap, and sign flips read clearly!
bool evalDiagnosticSlice(
    vec3 ro, vec3 rd, float tLimit, float openAmt, float gridN, vec3 subOff,
    int mode, out vec3 sliceCol, out float sliceAlpha
) {
    sliceCol = vec3(0.0);
    sliceAlpha = 0.0;

    // Tilted plane centered directly on the capsule's tilted centerline at mid-upper thin-wall height
    vec3 sliceCenter = vec3(-0.16, 1.44, 0.06);
    vec3 sliceN = normalize(vec3(0.08, 0.76, 0.64));

    float denom = dot(rd, sliceN);
    if (abs(denom) < 1e-4) return false;
    float tS = dot(sliceCenter - ro, sliceN) / denom;
    if (tS <= 0.01 || tS >= tLimit) return false;

    vec3 ps = ro + rd * tS;
    vec3 rel = ps - sliceCenter;
    float rDisc = length(rel);
    float maxR = (mode == 0) ? 0.88 : 0.96;
    if (rDisc > maxR) return false;

    float dA = capsuleAnalyticSDF(ps, openAmt);
    // Clip slice cleanly to a tight scientific halo around the capsule so it never juts into empty space
    if (dA > 0.24) return false;
    float dS = capsuleSampledSDF(ps, openAmt, gridN, subOff);
    float dx = GRID_SIZE / gridN;
    float absErr = abs(dS - dA);
    bool signMismatch = (dA * dS < 0.0);

    // Crisp anti-aliased contours for analytic (dA = 0) and sampled (dS = 0)
    float aa = max(0.0038, 0.0016 * tS);
    float cAnalytic = 1.0 - smoothstep(0.0, aa * 1.55, abs(dA));
    float cSampled = 1.0 - smoothstep(0.0, aa * 1.55, abs(dS));

    // Distance isoline rings spaced at max(dx, 0.045)
    float isoStep = max(dx, 0.045);
    float isoFrac = abs(fract(dS / isoStep + 0.5) - 0.5) * isoStep;
    float isoLine = 1.0 - smoothstep(0.0, aa * 1.2, isoFrac);

    float discMask = (1.0 - smoothstep(maxR - 0.035, maxR, rDisc)) * (1.0 - smoothstep(0.18, 0.24, dA));
    float ringRim = 1.0 - smoothstep(0.0, 0.012, abs(dA - 0.18));

    if (mode == 2) {
        // Sign disagreement slice: dark slate + deep amber/cyan sign flips + white/cyan zero contours
        vec3 base = mix(vec3(0.07, 0.09, 0.12), vec3(0.14, 0.17, 0.22), step(0.0, dA));
        base *= (1.0 - 0.28 * isoLine);
        if (signMismatch) {
            vec3 flipCol = (dA < 0.0) ? vec3(0.95, 0.28, 0.01) : vec3(0.02, 0.58, 0.85);
            base = mix(base, flipCol, 0.94);
        }
        base = mix(base, vec3(0.95, 0.96, 0.98), cAnalytic * 0.92);
        base = mix(base, vec3(0.06, 0.88, 0.88), cSampled * 0.84);
        base += vec3(0.45, 0.50, 0.58) * ringRim * 0.45;
        sliceCol = base;
        sliceAlpha = discMask * (signMismatch ? 0.92 : 0.72);
    } else if (mode == 3) {
        // World-space distance error heatmap normalized by fixed 0.032 world units (so 32->64->128 error drops visibly!)
        float errNorm = absErr / 0.032;
        vec3 hm = errorHeatmap(errNorm);
        hm *= (1.0 - 0.42 * isoLine);
        hm = mix(hm, vec3(1.00, 1.00, 1.00), cAnalytic * 0.94);
        hm = mix(hm, vec3(0.08, 0.92, 0.96), cSampled * 0.84);
        hm += vec3(0.55) * ringRim * 0.45;
        sliceCol = hm;
        sliceAlpha = discMask * 0.82;
    } else {
        // Embedded scientific diagnostic cross-section when uOpen == 1.0 in Hero mode
        float errNorm = absErr / 0.032;
        vec3 base = mix(vec3(0.10, 0.13, 0.18), errorHeatmap(errNorm), 0.72);
        base *= (1.0 - 0.34 * isoLine);
        if (signMismatch) {
            base = mix(base, vec3(0.88, 0.06, 0.14), 0.90);
        }
        base = mix(base, vec3(0.96, 0.95, 0.92), cAnalytic * 0.94);
        base = mix(base, vec3(0.10, 0.88, 0.94), cSampled * 0.84);
        base += vec3(0.72, 0.68, 0.62) * ringRim * 0.42;
        sliceCol = base;
        sliceAlpha = discMask * smoothstep(0.15, 0.85, openAmt) * 0.74;
    }

    return sliceAlpha > 0.001;
}

// --- Main Rendering ---

vec3 inspectAt(vec2 samplePos) {
    vec2 uv = (samplePos - 0.5 * uResolution.xy) / uResolution.y;
    float openAmt = sat(uOpen);
    float gridN = getGridN();
    float dx = GRID_SIZE / gridN;
    vec3 subOff = uSubvoxelOffset;
    bool naiveStep = (uNaiveStep != 0);

    float phase = TAU*fract(uTime/3.);
    float sway = .365*sin(phase-.8*PI);
    vec3 target = vec3(-.10,1.13,0.);
    float camDist=5.45;
    float camElev=2.16+.41*cos(phase-.8*PI);
    float focal=1.98;
    float baseAz=.227+sway;

    if (uCamMode == 1) {
        // ~2.5x Macro framing the weathered fibrous exterior ribs, tapering thin split-shell wall & interior
        target = vec3(-0.26, 1.72, 0.37);
        camDist = 2.15;
        camElev = 1.64;
        focal = 2.15;
        baseAz = 0.18 + sway * 0.40;
    } else if (uCamMode == 2) {
        // Reverse 3/4 view inspecting back weathered husk & opposite split-lip / cavity edge
        target = vec3(-0.04, 1.12, 0.0);
        camDist = 5.45;
        camElev = 1.72;
        focal = 2.08;
        baseAz = 2.48 + sway;
    } else if (uCamMode == 3) {
        // Oblique grazing close-up sighting tangentially along the right split capsule lip & cavity wall
        target = vec3(0.24, 1.48, 0.22);
        camDist = 2.55;
        camElev = 1.78;
        focal = 2.15;
        baseAz = 1.42 + sway * 0.35;
    }
    baseAz += uCamYaw;

    vec3 ro = vec3(
        target.x + sin(baseAz) * camDist,
        camElev,
        target.z + cos(baseAz) * camDist
    );

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    vec3 col = studioEnv(rd);

    if (uDiagMode == 0) {
        // --- MODE 0: Photorealistic Botanical Hero (+ tilted thin-wall slice when uOpen > 0.5) ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        if (hA.hit) {
            vec3 p = ro + rd * hA.t;
            vec3 N = hA.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalAnalytic(p, openAmt);
            col = shadeSpecimenPBR(p, N, -rd, hA.isBench, openAmt, false, vec3(0.5), 0.0, dx);
        }
        if (openAmt > 0.5) {
            vec3 sCol;
            float sAlpha;
            float tLim = hA.hit ? hA.t : 24.0;
            if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 0, sCol, sAlpha)) {
                col = mix(col, sCol, sAlpha);
            }
        }
    } else if (uDiagMode == 1) {
        // --- MODE 1: Sampled Trilinear 3D Voxel-Grid SDF Reconstruction ---
        HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);
        if (hS.hit) {
            vec3 p = ro + rd * hS.t;
            vec3 N = hS.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalSampled(p, openAmt, gridN, subOff);
            col = shadeSpecimenPBR(p, N, -rd, hS.isBench, openAmt, false, vec3(0.5), 0.85, dx);
        }
    } else if (uDiagMode == 2) {
        // --- MODE 2: Sign Disagreement & Missed Thin-Wall Segments Overlay ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);

        bool aCap = hA.hit && !hA.isBench;
        bool sCap = hS.hit && !hS.isBench;

        if (aCap) {
            vec3 pA = ro + rd * hA.t;
            vec3 NA = calcNormalAnalytic(pA, openAmt);

            bool missedWall = (!sCap) || (hS.t - hA.t > max(1.15 * dx, 0.045));
            vec3 pIn = pA - NA * min(0.28 * dx, 0.012);
            float dAIn = capsuleAnalyticSDF(pIn, openAmt);
            float dSIn = capsuleSampledSDF(pIn, openAmt, gridN, subOff);
            bool signFlip = (dAIn * dSIn < 0.0);

            // Darker cool slate clay so saturated crimson & amber error overlays pop after ACES
            vec3 clay = shadeSpecimenPBR(pA, NA, -rd, false, openAmt, true, vec3(0.30, 0.33, 0.38), 0.38, dx);

            if (missedWall) {
                float hatch = 0.5 + 0.5 * sin((gl_FragCoord.x + gl_FragCoord.y) * 0.42);
                vec3 missCol = mix(vec3(0.46, 0.008, 0.025), vec3(0.84, 0.018, 0.048), hatch);
                col = mix(clay * 0.25, missCol, 0.92);
            } else if (signFlip) {
                vec3 flipCol = vec3(0.94, 0.28, 0.01);
                col = mix(clay * 0.32, flipCol, 0.86);
            } else {
                col = clay;
            }
        } else if (sCap) {
            vec3 pS = ro + rd * hS.t;
            vec3 NS = calcNormalSampled(pS, openAmt, gridN, subOff);
            col = shadeSpecimenPBR(pS, NS, -rd, false, openAmt, true, vec3(0.04, 0.58, 0.84), 0.5, dx);
        } else if (hA.hit && hA.isBench) {
            vec3 p = ro + rd * hA.t;
            col = shadeSpecimenPBR(p, vec3(0.0, 1.0, 0.0), -rd, true, openAmt, true, vec3(0.42), 0.0, dx);
        }

        vec3 sCol;
        float sAlpha;
        float tLim = aCap ? hA.t : (hA.hit ? hA.t : 24.0);
        if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 2, sCol, sAlpha)) {
            col = mix(col, sCol, sAlpha);
        }
    } else if (uDiagMode == 3) {
        // --- MODE 3: World-Space Distance Error Heatmap & Slice Isolines ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        if (hA.hit) {
            vec3 p = ro + rd * hA.t;
            if (hA.isBench) {
                col = shadeSpecimenPBR(p, vec3(0.0, 1.0, 0.0), -rd, true, openAmt, true, vec3(0.36), 0.0, dx);
            } else {
                vec3 N = calcNormalAnalytic(p, openAmt);
                float dA = capsuleAnalyticSDF(p, openAmt);
                float dS = capsuleSampledSDF(p, openAmt, gridN, subOff);
                // Fixed world-space normalization (0.032 world units) so 32^3 -> 64^3 -> 128^3 error reduction is true!
                float errNorm = abs(dS - dA) / 0.032;
                vec3 hmCol = errorHeatmap(errNorm);
                float ndl = 0.45 + 0.55 * max(dot(N, normalize(vec3(-0.55, 0.72, 0.55))), 0.0);
                float ao = calcAO(p, N, openAmt);
                col = hmCol * (0.45 + 0.75 * ndl * ao);
                vec3 gCoord = (p - GRID_MIN) / dx - subOff;
                vec3 cellD = abs(fract(gCoord + 0.5) - 0.5);
                float gLine = 1.0 - smoothstep(0.0, 0.06, min(min(cellD.x, cellD.y), cellD.z));
                col = mix(col, vec3(0.06, 0.08, 0.12), gLine * 0.25);
            }
        }
        vec3 sCol;
        float sAlpha;
        float tLim = hA.hit ? hA.t : 24.0;
        if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 3, sCol, sAlpha)) {
            col = mix(col, sCol, sAlpha);
        }
    } else {
        // --- MODE 4: Split-Screen Comparison (Left: Analytic Geometry | Right: Sampled Voxel Field) ---
        float splitX = 0.0;
        if (uv.x < splitX) {
            HitInfo hA = marchAnalytic(ro, rd, openAmt);
            if (hA.hit) {
                vec3 p = ro + rd * hA.t;
                vec3 N = hA.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalAnalytic(p, openAmt);
                col = shadeSpecimenPBR(p, N, -rd, hA.isBench, openAmt, false, vec3(0.5), 0.0, dx);
            }
        } else {
            HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);
            HitInfo hA = marchAnalytic(ro, rd, openAmt);
            if (hS.hit) {
                vec3 p = ro + rd * hS.t;
                vec3 N = hS.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalSampled(p, openAmt, gridN, subOff);
                col = shadeSpecimenPBR(p, N, -rd, hS.isBench, openAmt, false, vec3(0.5), 0.65, dx);
            }
            if (hA.hit && !hA.isBench && (!hS.hit || hS.isBench || (hS.t - hA.t > max(1.15 * dx, 0.045)))) {
                col = mix(col, vec3(0.95, 0.16, 0.34), 0.45);
            }
        }
        float divDist = abs(uv.x - splitX) * uResolution.y;
        float divLine = 1.0 - smoothstep(0.6, 1.8, divDist);
        col = mix(col, vec3(0.92, 0.90, 0.86), divLine * 0.85);
    }

    // Subtle studio vignette
    float vig = 1.0 - 0.13 * dot(uv, uv);
    col *= vig;

    // ACES filmic tone mapping & sRGB gamma encoding
    col = acesToneMap(col * 1.08);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    // Enforce strict pure grayscale (R == G == B) in uLightMode == 1
    if (uLightMode == 1) {
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(luma);
    }

    return col;
}

void main(){
    vec3 result=vec3(0.);
    int count=uDiagMode==0?2:1;
    for(int k=0;k<2;k++){
        if(k>=count)break;
        vec2 offset=count==1?vec2(0.):vec2(.25,.19)*(2.*float(k)-1.);
        result+=inspectAt(gl_FragCoord.xy+offset);
    }
    fragColor=vec4(result/float(count),1.);
}
