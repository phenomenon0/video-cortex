#version 300 es
// Hash adapted from David Hoskins. ACES fit by Krzysztof Narkowicz.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-16-cat-eye-bead-retroreflector
// Cat eye bead retroreflector: hexagonal array of high-index (n ~ 1.93) glass
// microspheres partially embedded in a silvered mirror-binder plaque on a
// tilted optical goniometer, analytically double-refracted and back-reflected.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 18.0;

// Tilted goniometer plaque geometry
const vec3 PLAQUE_CENTER = vec3(0.0, 0.815, 0.0);
const vec2 SWATCH_HALF = vec2(0.88, 0.56);
const float BEAD_PITCH = 0.094;       // Hex lattice pitch in local plaque units (~16 beads across)
const float BEAD_R = 0.0445;          // Microsphere radius (~94% packing factor)
const float BEAD_CENTER_H = 0.008;    // Bead center slightly proud of silver mirror binder plane (y=0)
const float MIRROR_STRIP_X = -0.58;   // Left x < -0.58 is a plain flat aluminum mirror control strip!

// -----------------------------------------------------------------------------
// Math & SDF Utilities
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdCylinderX(vec3 p, float r, float halfLen, float bev) {
    vec2 d = vec2(length(p.yz) - r + bev, abs(p.x) - halfLen + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Transform world point/vector into tilted plaque local coordinates:
//   local.x = horizontal across plaque
//   local.y = outward normal from plaque face (0 = binder surface, + = proud glass domes)
//   local.z = down-slope along plaque
const float PL_ANG = 0.72; // ~41 deg elevation of plaque normal -> angled cleanly toward camera!
const float C_PL = 0.7518057; // cos(0.72)
const float S_PL = 0.6593847; // sin(0.72)

vec3 worldToPlaque(vec3 p) {
    vec3 q = p - PLAQUE_CENTER;
    // Rotate in YZ so world (0, S_PL, C_PL) maps to local +Y
    return vec3(q.x, q.y * S_PL + q.z * C_PL, -q.y * C_PL + q.z * S_PL);
}

vec3 dirWorldToPlaque(vec3 d) {
    return vec3(d.x, d.y * S_PL + d.z * C_PL, -d.y * C_PL + d.z * S_PL);
}

vec3 dirPlaqueToWorld(vec3 d) {
    return vec3(d.x, d.y * S_PL - d.z * C_PL, d.y * C_PL + d.z * S_PL);
}

// Seamless 3.0s scanning coaxial probe spotlight center in local plaque (x, z)
vec2 getBeamSpotLocal() {
    float phase = fract(uTime / 3.0);
    float bx = -.045 + .685*sin(TAU*phase+.20);
    float bz = .155*cos(TAU*phase+.20);
    return vec2(bx, bz);
}

// -----------------------------------------------------------------------------
// Goniometer Fixture & Plaque Bounding SDF
// -----------------------------------------------------------------------------
// Material IDs:
// 0 = Matte slate optical bench
// 1 = Retroreflective bead-array optical swatch face (exact analytical ray-sphere tracer!)
// 2 = Black-anodized machined aluminum goniometer base, yoke, and plaque frame
// 3 = Brushed precision brass (goniometer micrometer knob, degree ring, fasteners)
// 4 = Brushed stainless steel (pivot axle, support pins)
vec2 mapHero(vec3 p) {
    vec2 res = vec2(FAR, -1.0);
    vec3 lp = worldToPlaque(p);

    // Actual bed surface. Glass is intersected analytically before the hardware.
    res=opU(res,vec2(sdBox(lp+vec3(0,.022,0),vec3(SWATCH_HALF.x,.022,SWATCH_HALF.y),.002),1.));
    // 2. Machined anodized aluminum test plaque frame holding the retroreflector swatch
    {
        float dFrame = sdBox(lp - vec3(0.0, -0.024, 0.0), vec3(SWATCH_HALF.x + 0.095, 0.056, SWATCH_HALF.y + 0.095), 0.014);
        // Cut clean recessed window for the active swatch
        float dCut = sdBox(lp - vec3(0.0, 0.010, 0.0), vec3(SWATCH_HALF.x + 0.002, 0.054, SWATCH_HALF.y + 0.002), 0.004);
        dFrame = max(dFrame, -dCut);
        res = opU(res, vec2(dFrame, 2.0));

        // Four brushed brass corner clamping screws on plaque bezel
        vec3 fp = vec3(abs(lp.x) - (SWATCH_HALF.x + 0.050), lp.y - 0.034, abs(lp.z) - (SWATCH_HALF.y + 0.050));
        float dFast = sdCylinderY(fp, 0.028, 0.010, 0.003);
        vec2 hex=abs(fp.xz);
        float socket=max(hex.x,dot(hex,vec2(.5,.8660254)))-.011;
        dFast=max(dFast,-max(socket,.002-fp.y));
        res = opU(res, vec2(dFast, 3.0));
    }

    // 3. Precision Optical Goniometer Rotary Base & Twin Tilt Yoke Arms
    {
        // Circular anodized rotary stage base on bench (y in [0, 0.10])
        float dBase = sdCylinderY(p - vec3(0.0, 0.048, -0.10), 0.72, 0.048, 0.011);
        float dBaseStep = sdCylinderY(p - vec3(0.0, 0.104, -0.10), 0.52, 0.018, 0.005);
        res = opU(res, vec2(min(dBase, dBaseStep), 2.0));

        // Brushed brass graduated rotary vernier ring around goniometer base
        float dGradRing = sdCylinderY(p - vec3(0.0, 0.088, -0.10), 0.67, 0.014, 0.004);
        dGradRing = max(dGradRing, -(length(p.xz - vec2(0.0, -0.10)) - 0.525));
        res = opU(res, vec2(dGradRing, 3.0));

        // Bearing centre is .160 behind the face, parallel to its horizontal axis.
        vec3 a=p-(PLAQUE_CENTER-.160*vec3(0,S_PL,C_PL));
        vec3 arm=vec3(abs(a.x)-.55,a.y,a.z);
        float cradle=min(sdCylinderX(arm,.097,.061,.01),
                         sdBox(arm+vec3(0,.277,0),vec3(.061,.277,.092),.012));
        vec3 lug=vec3(abs(lp.x)-.414,lp.y+.134,lp.z);
        float cheek=sdBox(lug,vec3(.066,.067,.078),.012);
        float bridge=sdBox(p-vec3(0,.161,-.12),vec3(.638,.039,.115),.012);
        float bore=length(a.yz)-.041;
        res=opU(res,vec2(min(bridge,max(min(cradle,cheek),-bore)),2.));
        res=opU(res,vec2(sdCylinderX(a-vec3(.165,0,0),.041,.819,.003),4.));
        res=opU(res,vec2(sdCylinderX(a-vec3(.990,0,0),.072,.032,.005),4.));
        vec3 kp=a-vec3(1.105,0,0);
        float knob=sdCylinderX(kp,.119,.083,.010);
        float endCap=sdCylinderX(kp-vec3(.084,0,0),.078,.008,.004);
        res=opU(res,vec2(knob,3.));
        res=opU(res,vec2(endCap,2.));
    }

    return res;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    if (p.y < hero.x) return vec2(p.y, 0.0);
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        keyDir = normalize(vec3(-0.82, 0.30, 0.48));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(0.75, 0.38, -0.54));
        rimCol = vec3(0.75, 0.96, 1.25);
        envGain = 0.64;
    } else if (mode == 3) {
        keyDir = normalize(vec3(0.12, 0.48, -0.87));
        keyCol = vec3(3.1, 3.0, 2.88);
        rimDir = normalize(vec3(-0.55, 0.45, 0.70));
        rimCol = vec3(0.55, 0.72, 0.90);
        envGain = 0.88;
    } else if (mode == 1) {
        keyDir = normalize(vec3(-0.42, 0.76, 0.49));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(0.68, 0.46, -0.56));
        rimCol = vec3(1.1);
        envGain = 0.92;
    } else {
        keyDir = normalize(vec3(-0.42, 0.78, 0.46));
        keyCol = vec3(2.30, 2.25, 2.18);
        rimDir = normalize(vec3(0.70, 0.44, -0.56));
        rimCol = vec3(0.95, 1.15, 1.40);
        envGain = 0.86;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    float w=.035+rough*.55;
    vec3 c=mix(vec3(.008,.014,.027),vec3(.105,.156,.215),smoothstep(-.2,.95,d.y));
    c*=.36+.64*smoothstep(-.4,.55,d.z);
    vec3 a=normalize(vec3(-.99,.64,.56));
    if(mode==2)a=normalize(vec3(-.97,.25,.11));
    if(mode==3)a=normalize(vec3(.16,.56,-.95));
    vec3 b=normalize(vec3(.94,.36,-.3));
    vec3 t=normalize(cross(a,vec3(0,1,0)));
    vec2 k=abs(vec2(dot(d,t),dot(d,cross(a,t))));
    c+=vec3(5.4,5.0,4.65)*smoothstep(.3,.6,dot(a,d))*(1.-smoothstep(-w,w,max(k.x-.42,k.y-.13)));
    c+=vec3(2.4,3.5,5.2)*exp(-sq(dot(d,normalize(vec3(.3,0,.94)))/(.072+w)))*smoothstep(.68,.96,dot(d,b));
    c+=vec3(.14,.24,.35)*exp(-sq((d.y-.04)/(.045+w)));
    c+=vec3(1.5,1.2,.81)*exp(-sq((d.x+.78)/(.035+w)))*smoothstep(.2,.5,d.z);
    return c;
}

// -----------------------------------------------------------------------------
// Exact Analytical High-Index (n ~ 1.93) Cat's-Eye Glass Microsphere Raytracer!
// -----------------------------------------------------------------------------
// Traces a ray entering a single high-index glass sphere of radius r centered at c:
//   1. Refract into sphere (1 / ior)
//   2. Intersect rear hemisphere -> reflect off vapor-deposited aluminum mirror cap
//   3. Refract back out into air (ior) -> return exit ray direction & mirror hit mask
vec4 traceSingleBeadChannel(vec3 pHit, vec3 nFront, vec3 dIn, vec3 c, float r, float ior) {
    vec3 v1 = refract(dIn, nFront, 1.0 / ior);
    vec3 rel1 = pHit - c;
    // Exact chord distance inside sphere: t = -2 * dot(rel1, v1)
    float t1 = max(-2.0 * dot(rel1, v1), 0.0);
    vec3 pBack = pHit + v1 * t1;
    vec3 nBackOut = normalize(pBack - c);

    // Vapor-deposited aluminum mirror socket coats the embedded rear hemisphere (local y < 0.22*r)
    float hitMirrorCap = 1.-smoothstep(-.001,.001,pBack.y);

    // Reflect off rear concave mirror surface (inward normal is -nBackOut)
    vec3 v2 = reflect(v1, -nBackOut);
    vec3 rel2 = pBack - c;
    float t2 = max(-2.0 * dot(rel2, v2), 0.0);
    vec3 pExit = pBack + v2 * t2;
    vec3 nExitOut = normalize(pExit - c);

    // Refract back out into air
    hitMirrorCap*=smoothstep(0.,.0015,pExit.y);
    vec3 vOut = refract(v2, -nExitOut, ior);
    if (dot(vOut, vOut) < 0.05) {
        // Total internal reflection on exit -> grazing rim trap
        return vec4(reflect(v2, -nExitOut), 0.15 * hitMirrorCap);
    }
    return vec4(normalize(vOut), hitMirrorCap);
}

// Exact ray-sphere entry intersection (returns t >= 0 or -1.0 if miss)
float intersectSphereEntry(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    float h = b * b - (dot(oc, oc) - r * r);
    if (h < 0.0) return -1.0;
    float s = sqrt(h);
    float t = -b - s;
    if (t > 0.0) return t;
    return -1.0;
}

// Shades the tilted optical swatch face:
//   - Left control strip (x < MIRROR_STRIP_X): plain flat specular aluminum mirror (reflects beam AWAY!)
//   - Main array (x >= MIRROR_STRIP_X): 3D hex-packed high-index n=1.93 glass microspheres in concave silver cups!
vec3 shadeBeadSwatch(vec3 pWorld, vec3 rdWorld, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);

    vec3 roL = worldToPlaque(pWorld) - dirWorldToPlaque(rdWorld) * 0.16;
    vec3 rdL = normalize(dirWorldToPlaque(rdWorld));

    // Intersect binder plane y = 0 in plaque local space
    float tBinder = (0.0 - roL.y) / min(rdL.y, -1e-4);
    vec3 pBinder = roL + rdL * tBinder;

    // Scanning coaxial probe spotlight (nearly aligned with camera view direction, ~1.5 deg offset!)
    vec2 beamSpot = getBeamSpotLocal();
    vec3 coaxDirW = normalize(-rdWorld + vec3(0.015, 0.018, 0.0));
    vec3 coaxDirL = normalize(dirWorldToPlaque(coaxDirW));

    // --- Region B: Exact 3x3 Hexagonal Neighborhood 3D Glass Microsphere Raytracing! ---
    const float SQRT3_2 = 0.8660254;
    float tMid = (BEAD_CENTER_H - roL.y) / min(rdL.y, -1e-4);
    vec2 pMid = (roL + rdL * tMid).xz;
    float j0 = floor(pMid.y / (BEAD_PITCH * SQRT3_2) + 0.5);
    float i0 = floor((pMid.x - 0.5 * BEAD_PITCH * j0) / BEAD_PITCH + 0.5);

    float bestT = tBinder;
    bool hitBead = false;
    vec3 bestCenter = vec3(0.0);
    float bestR = BEAD_R;
    float bestHash = 0.0;
    float minSocketDist = 10.0;

    for (int dj = -1; dj <= 1; dj++) {
        for (int di = -1; di <= 1; di++) {
            float jj = j0 + float(dj);
            float ii = i0 + float(di);
            vec2 cXZ = vec2(ii * BEAD_PITCH + 0.5 * jj * BEAD_PITCH, jj * BEAD_PITCH * SQRT3_2);

            // Keep beads strictly inside the bead-bed aperture (right of mirror divider & inside bevel)
            if (cXZ.x < MIRROR_STRIP_X + BEAD_R * 1.18 || cXZ.x > SWATCH_HALF.x - BEAD_R * 1.07) continue;
            if (abs(cXZ.y) > SWATCH_HALF.y - BEAD_R * 1.07) continue;

            minSocketDist = min(minSocketDist, length(pBinder.xz - cXZ));

            // Realistic micro-manufacturing variation in bead diameter (+/- 4%) and seating height
            float h = hash21(vec2(ii, jj));
            float rBead = BEAD_R * (0.95 + 0.08 * h);
            float yBead = BEAD_CENTER_H + (h - 0.5) * 0.005;
            vec3 c = vec3(cXZ.x, yBead, cXZ.y);

            float tHit = intersectSphereEntry(roL, rdL, c, rBead);
            if (tHit > 0.0 && tHit < bestT) {
                vec3 pH = roL + rdL * tHit;
                if (pH.y >= 0.0) {
                    bestT = tHit;
                    hitBead = true;
                    bestCenter = c;
                    bestR = rBead;
                    bestHash = h;
                }
            }
        }
    }

    // Diagonal amber-gold safety-tinted retroreflective clearcoat band across the right portion
    vec2 bandCoord = hitBead ? bestCenter.xz : pBinder.xz;
    float diag = bandCoord.x * 0.86 + bandCoord.y * 0.51;
    float amberBand = smoothstep(0.20, 0.24, diag) * smoothstep(0.76, 0.72, diag);
    vec3 coatTint = (mode == 1) ? vec3(0.88) : mix(vec3(1.0), vec3(1.00,.325,.024), amberBand);

    // Clearcoat protective acrylic overlay slides away across the bead bed with uOpen!
    float filmEdge = mix(0.95, -0.58, clamp(uOpen, 0.0, 1.0));
    float hasTopFilm = step(pBinder.x-.057*rdL.x/rdL.y, filmEdge) * amberBand;

    // --- Shade Bead vs Concave Silvered Mirror Binder Floor ---
    if (!hitBead && pBinder.x<MIRROR_STRIP_X) {
        vec3 ref=reflect(rdWorld,dirPlaqueToWorld(vec3(0,1,0)));
        float brush=hash21(floor(pBinder.xz*vec2(690.,7.)));
        vec3 mirror=studioEnv(normalize(ref+.27*pWorld),.075,mode)*.35;
        mirror+=vec3(.12,.18,.27)*exp(-sq((ref.z+.24)/.095));
        mirror+=.045*exp(-dot(pBinder.xz-beamSpot,pBinder.xz-beamSpot)/.07);
        return mirror*(.94+.12*brush)*(.11+.89*smoothstep(.003,.008,abs(pBinder.x-MIRROR_STRIP_X)));
    }
    if (!hitBead) {
        // Gleaming vapor-deposited metallic aluminum mirror binder with bright concave socket rims!
        float socketAO = smoothstep(BEAD_R * 0.85, BEAD_R * 1.45, minSocketDist);
        float rimCatch = exp(-sq((minSocketDist - BEAD_R * 1.04) / (BEAD_R * 0.16)));
        float spotMask = exp(-dot(pBinder.xz - beamSpot, pBinder.xz - beamSpot) / 0.085);

        vec3 nB = dirPlaqueToWorld(vec3(0.0, 1.0, 0.0));
        vec3 R = reflect(rdWorld, nB);
        vec3 envR = studioEnv(R, 0.24, mode) * envGain;
        float diff = max(dot(nB, keyDir), 0.0);
        vec3 silverBase = (mode == 1) ? vec3(0.18) : mix(vec3(0.16, 0.19, 0.23), vec3(0.26, 0.15, 0.04), amberBand * 0.75);
        vec3 rimMetal = (mode == 1) ? vec3(0.22) : mix(vec3(0.28, 0.32, 0.38), vec3(0.42, 0.26, 0.08), amberBand * 0.75);
        vec3 col = (silverBase * (0.24 + 0.55 * diff) + min(envR,vec3(.28)) * 0.22) * (0.035 + 0.28 * socketAO) + rimMetal * rimCatch * .24;
        col *= .9+.2*hash21(floor(pBinder.xz*950.));
        col += silverBase * spotMask * ((mode == 1) ? 0.04 : 0.10);
        if (mode == 1) col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
        return col;
    }

    // === EXACT HIGH-INDEX GLASS MICROSPHERE SHADING (SUSPENDED CAT'S-EYE PUPIL + CHROMATIC RING!) ===
    vec3 pHitL = roL + rdL * bestT;
    vec3 nFrontL = normalize(pHitL - bestCenter);
    vec3 nFrontW = normalize(dirPlaqueToWorld(nFrontL));

    float cosI = clamp(dot(-rdL, nFrontL), 0.001, 1.0);
    // Impact parameter rho in [0, 1]: 0 = sphere optical center, 1 = grazing crystal glass rim!
    float impact = sqrt(max(1.0 - cosI * cosI, 0.0));

    // High-index n=1.93 barium-titanate glass Fresnel (F0 ~ 0.101 -> crisp diamond-like front dome glint!)
    float f0 = sq((1.93 - 1.0) / (1.93 + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // TIGHT scanning coaxial probe spotlight -> dramatic glowing cat's-eye pupils vs dark crystal unlit beads!
    vec2 probe=bestCenter.xz-(pHitL-bestCenter).xz-beamSpot;
    float dSpot2 = dot(probe,probe);
    float spotIntensity = exp(-dSpot2/.056);
    float coaxPower=(mode==1?.55:3.5)*spotIntensity;
    // Finite source acceptance, evaluated on each emergent direction.
    vec4 chR=traceSingleBeadChannel(pHitL,nFrontL,rdL,bestCenter,bestR,1.918);
    vec4 chG=traceSingleBeadChannel(pHitL,nFrontL,rdL,bestCenter,bestR,1.930);
    vec4 chB=traceSingleBeadChannel(pHitL,nFrontL,rdL,bestCenter,bestR,1.948);
    vec3 align=vec3(dot(chR.xyz,coaxDirL),dot(chG.xyz,coaxDirL),dot(chB.xyz,coaxDirL));
    vec3 retroLobe=exp(2200.*min(align-1.,vec3(0)))*vec3(chR.w,chG.w,chB.w);
    // Warm-white xenon coaxial illuminator * subtle bead-to-bead crystal sparkle variation
    float beadSparkle = 0.84 + 0.32 * fract(bestHash * 29.7);
    vec3 lampCol = (mode == 1) ? vec3(0.85) : vec3(1.06, 0.99, 0.88);
    vec3 retroCol = retroLobe * lampCol * coaxPower * beadSparkle;

    // Deep crystal refracted interior (unlit beads & outer rims read as lustrous high-index glass marbles!)
    vec3 exitW = normalize(dirPlaqueToWorld(chG.xyz));
    vec3 envThru = studioEnv(exitW, 0.12, mode) * envGain * (0.22 + 0.52 * chG.w);
    // Subtle dark sapphire-crown total-internal-reflection rim depth around outer 30% of each sphere
    float crystalRim = 0.24 + 0.76 * (1.-smoothstep(.60,.98,impact));
    vec3 internalCol = ((envThru * crystalRim*.49 + retroCol)*(1.-fresnel)+vec3(.008,.016,.027)) * coatTint;

    // Exterior front dome specular reflection & razor-crisp offset studio pinpoint highlight on each sphere!
    vec3 Rfront = reflect(rdWorld, nFrontW);
    vec3 envFront = studioEnv(Rfront, 0.025, mode) * envGain;
    vec3 H1 = normalize(-rdWorld + keyDir);
    vec3 H2 = normalize(-rdWorld + rimDir);
    float sp1 = pow(max(dot(nFrontW, H1), 0.0), 280.0) * 2.15;
    float sp2 = pow(max(dot(nFrontW, H2), 0.0), 150.0) * 0.85;
    // Adjacent glass interrupts the low-angle reflection of the softboxes.
    vec3 bounce=reflect(rdL,nFrontL);
    vec3 reflFront = envFront + keyCol * sp1 + rimCol * sp2;
    if(bounce.y<.64){
        float nearest=1.;
        vec3 other=bestCenter;
        for(int i=0;i<6;i++){
            float a=float(i)*TAU/6.;
            vec2 xz=bestCenter.xz+BEAD_PITCH*vec2(cos(a),sin(a));
            if(xz.x<MIRROR_STRIP_X+BEAD_R*1.18 || xz.x>SWATCH_HALF.x-BEAD_R*1.07 || abs(xz.y)>SWATCH_HALF.y-BEAD_R*1.07)continue;
            float row=round(xz.y/(BEAD_PITCH*SQRT3_2));
            float h=hash21(vec2(round(xz.x/BEAD_PITCH-.5*row),row));
            vec3 c=vec3(xz.x,BEAD_CENTER_H+(h-.5)*.005,xz.y);
            float t=intersectSphereEntry(pHitL,bounce,c,BEAD_R*(.95+.08*h));
            if(t>0. && t<nearest && pHitL.y+t*bounce.y>0.){nearest=t;other=c;}
        }
        if(nearest<1.){
            vec3 secondary=reflect(bounce,normalize(pHitL+nearest*bounce-other));
            reflFront=vec3(.015,.025,.04)+.31*studioEnv(dirPlaqueToWorld(secondary),.065,mode);
        }else if(bounce.y<0.)reflFront=vec3(.028,.038,.052);
    }

    // Combine suspended internal cat's-eye focal pupil with exterior high-index glass dome glint
    vec3 col = mix(internalCol, reflFront, clamp(fresnel * 0.86 + 0.04, 0.05, 0.78));

    // Crisp acrylic clearcoat reflection over the amber stripe (retracted cleanly when uOpen == 1)
    if (hasTopFilm > 0.5) {
        vec3 nFilmW = dirPlaqueToWorld(vec3(0.0, 1.0, 0.0));
        vec3 filmRefl = studioEnv(reflect(rdWorld, nFilmW), 0.03, mode) * envGain * 0.094;
        float filmEdgeLine = 1.0 - smoothstep(0.004, 0.012, abs(pBinder.x-.057*rdL.x/rdL.y - filmEdge));
        col = mix(col, filmRefl, 0.065) + vec3(0.19) * filmEdgeLine;
    }

    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Raymarching, Shadows, AO & PBR for Goniometer Hardware
// -----------------------------------------------------------------------------
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 140; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00055) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m).x < 0.0) b = m; else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.78, 0.00022, 0.30);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 34; i++) {
        vec2 h = mapHero(p + ldir * t);
        res = min(res, clamp(5.5 * h.x / t, 0.0, 1.0));
        if (res < 0.02) break;
        t += max(h.x * 0.85, 0.015);
        if (t > 3.5) break;
    }
    return clamp(res, 0.05, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.024 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.24, 1.0);
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

vec3 F_Schlick(float cosT, vec3 F0) {
    float x = clamp(1.0 - cosT, 0.0, 1.0);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 shadePBR(vec3 p, vec3 n, vec3 v, vec3 baseCol, float metal, float rough, float ao, vec3 keyDir, vec3 keyCol, vec3 rimDir, vec3 rimCol, float envGain, int mode) {
    float a = max(rough * rough, 0.02);
    vec3 F0 = mix(vec3(0.04), baseCol, metal);
    float NoV = max(dot(n, v), 0.001);
    float sh = calcShadow(p + n * 0.014, keyDir);

    vec3 H1 = normalize(v + keyDir);
    float NoL1 = max(dot(n, keyDir), 0.0);
    float NoH1 = max(dot(n, H1), 0.0);
    float VoH1 = max(dot(v, H1), 0.0);
    vec3 F1 = F_Schlick(VoH1, F0);
    float spec1 = D_GGX(NoH1, a) / (4.0 * (NoL1 + 0.14) * (NoV + 0.14));
    vec3 diff1 = (1.0 - F1) * (1.0 - metal) * baseCol / PI;
    vec3 direct = (diff1 + F1 * min(spec1, 4.0)) * keyCol * NoL1 * sh;

    vec3 H2 = normalize(v + rimDir);
    float NoL2 = max(dot(n, rimDir), 0.0);
    float NoH2 = max(dot(n, H2), 0.0);
    float VoH2 = max(dot(v, H2), 0.0);
    vec3 F2 = F_Schlick(VoH2, F0);
    float spec2 = D_GGX(NoH2, a) / (4.0 * (NoL2 + 0.14) * (NoV + 0.14));
    vec3 diff2 = (1.0 - F2) * (1.0 - metal) * baseCol / PI;
    direct += (diff2 + F2 * min(spec2, 4.0)) * rimCol * NoL2;

    vec3 R = reflect(-v, n);
    vec3 envS = studioEnv(normalize(R+.29*p), rough, mode);
    vec3 envD = studioEnv(n, 0.85, mode);
    vec3 Fv = F_Schlick(NoV, F0);
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.50 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    return max(vec3(.003), (direct + ibl)*ao);
}

vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, float matId, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;
    float ao = calcAO(p, n);
    vec3 lp=worldToPlaque(p);
    float grit=hash21(floor((p.xy+p.z*vec2(.53,.8))*490.))-.5;
    vec2 rot=p.xz+vec2(0,.10);
    float r=length(rot);
    if(matId==3. && p.x>1.03 && p.x<1.178){
        vec2 k=p.yz-vec2(.815-.16*S_PL,-.16*C_PL);
        float angle=atan(k.y,k.x+1e-7);
        n=normalize(n+vec3(0,-sin(angle),cos(angle))*.48*sin(40.*angle));
    }
    if(p.y<.125 && matId>1.){
        n=normalize(n+vec3(rot.x,0,rot.y)*(.14*(hash21(vec2(floor(r*480.),1))-.5)));
    }

    vec3 baseCol = vec3(0.12);
    float metal = 0.0;
    float rough = 0.45;

    if (matId < 0.5) {
        // Matte dark anodized optical breadboard
        vec2 gp = p.xz;
        vec2 cell = fract(gp / 0.38 + 0.5) - 0.5;
        float rHole = length(cell) * 0.38;
        float holeMask = 1.0 - smoothstep(.015,.020,rHole);
        float lip=exp(-sq((rHole-.021)/.003));
        float rad = exp(-0.15 * dot(gp, gp));
        baseCol = vec3(.016,.022,.031) * ((.55+.65*rad)*(1.+.18*grit)*(.35+.65*smoothstep(.71,.94,r)));
        baseCol = mix(baseCol, vec3(0.014, 0.018, 0.023), holeMask * 0.85);
        baseCol+=.029*lip*smoothstep(-.04,.04,cell.y-cell.x);
        metal = 0.06;
        rough = 0.72;
    } else if (matId < 2.5) {
        // Black-anodized machined aluminum goniometer & sample plaque frame
        float brushed = 1.+.17*grit+.09*(hash21(vec2(floor(lp.z*440.),3))-.5);
        baseCol = vec3(.043,.059,.081) * brushed;
        metal = 0.76;
        rough = 0.27;
        // Engraved fine calibration markings on lower plaque bezel
        vec3 lp = worldToPlaque(p);
        if (lp.y > 0.028 && lp.z > SWATCH_HALF.y + 0.02 && lp.z < SWATCH_HALF.y + 0.075 && abs(lp.x) < 0.80) {
            float u=lp.x*40.;
            float tick=(1.-smoothstep(.035,.095,abs(fract(u+.5)-.5)))*step(lp.z,.598+.026*step(.5,cos(round(u)*PI*.5)));
            baseCol = mix(baseCol, vec3(0.72, 0.75, 0.78), tick * 0.80);
            metal = mix(metal, 0.15, tick);
        }
    } else if (matId < 3.5) {
        // Brushed precision brass (rotary vernier scale ring, micrometer lock knob, screws)
        baseCol = vec3(.84,.43,.125);
        metal = 0.91;
        rough = 0.21;
        // Engraved dark degree ticks on the brass rotary base ring
        if (p.y > .099 && p.y < .104) {
            float a=atan(rot.y,rot.x+1e-7)*180./TAU;
            float tick=(1.-smoothstep(.05,.14,abs(fract(a+.5)-.5)))*step(.631-.044*step(.9,cos(round(a)*TAU/5.)),r);
            baseCol = mix(baseCol, vec3(0.12, 0.10, 0.08), tick * 0.75);
        }
    } else {
        // Brushed stainless steel goniometer pivot axle
        baseCol = vec3(0.66, 0.69, 0.73);
        metal = 0.92;
        rough = 0.19;
    }

    if (mode == 1) {
        baseCol = vec3(dot(baseCol, vec3(0.2126, 0.7152, 0.0722)));
    }

    if(matId==3. && p.y>.15 && p.x<1.){
        vec2 fp=abs(lp.xz)-vec2(.93,.61);
        if(length(fp)<.014 && lp.y<.043)return vec3(.006,.008,.012);
    }
    if(matId==3. && p.y<.11){
        float fan=exp(-sq((rot.x+.23)/.15))+.55*exp(-sq((rot.x-.49)/.08));
        return baseCol*(.108+.59*fan)*(.92+.18*hash21(vec2(floor(r*440.),2.)))*ao;
    }
    if(matId==2. && lp.y>.031 && abs(lp.x)<.96 && abs(lp.z)<.64){
        float inset=min(.955-abs(lp.x),.635-abs(lp.z));
        baseCol*=1.-.74*exp(-sq((inset-.002)/.002));
    }
    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode);
    if(matId==2. && lp.y>.030 && abs(lp.x)<.976 && abs(lp.z)<.656) {
        float edge=min(.975-abs(lp.x),.655-abs(lp.z));

        float lip=exp(-sq((max(abs(lp.x)-.884,abs(lp.z)-.564)-.005)/.002));
        col*=mix(.32,1.,smoothstep(.3,.65,baseCol.r))*(1.+.18*grit);
        col+=vec3(.18,.245,.32)*(lip+.6*exp(-sq((edge-.015)/.002)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz 2015)
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Camera & Main
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: tight oblique view across glowing cat's-eye glass microspheres,
        // amber clearcoat boundary, and unlit crystal beads in concave silvered mirror cups!
        ro = vec3(.67,1.02,.65);
        ta = vec3(.205,.815,.0);
        focal = 2.65;
    } else {
        // Hero 3/4 view: tilted optical goniometer fixture clearly showing oblique tilt, twin yoke,
        // brass micrometer knob, dark plain-mirror strip (left), and blazing cat's-eye bead array!
        ro = vec3(1.31,1.76,3.0);
        ta = vec3(.10,.695,.0);
        focal = 3.04;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec3 origin=worldToPlaque(ro), ray=dirWorldToPlaque(rd);
    float bed=-origin.y/min(-.0001,ray.y);
    vec2 q=(origin+bed*ray).xz;
    if(bed>0. && all(lessThan(abs(q),SWATCH_HALF-.003)) &&
       all(lessThan(abs(q-.033*ray.xz/ray.y),SWATCH_HALF))) {
        return shadeBeadSwatch(ro+rd*bed,rd,uLightMode);
    }
    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(.009,.014,.023), vec3(.036,.047,.074), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        if (hit.y == 1.0) {
            col = shadeBeadSwatch(p, rd, uLightMode);
        } else {
            vec3 n = calcNormal(p);
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.095 * sq(max(hit.x - 3.1,0.)));
            col = mix(col, bg, clamp(fog, 0.0, 1.));
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    linear=max(linear,vec3(.003));
    vec3 mapped = acesFilm(linear * 1.12);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
