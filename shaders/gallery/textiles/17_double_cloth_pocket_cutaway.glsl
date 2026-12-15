#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-17-double-cloth-pocket-cutaway
// Double-cloth pocket cutaway — two simultaneously woven 3D plain-weave cloth
// layers (Prussian indigo/cream and inverted madder-burgundy/ochre) that
// physically interchange faces along an L-shaped stitched seam wall, enclosing
// a hollow pocket opened by a lifting diagonal cutaway flap and interior tie threads.
// uOpen (0..1): curls the cutaway upper cloth flap higher to expose the pocket cavity.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const float PITCH = 0.052;
const float YARN_R = 0.016;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.57) * p * 2.03 + vec2(9.7, -11.3);
        a *= 0.48;
    }
    return s;
}

float loopPhase() { return fract(uTime / 3.0); }

// Smooth pocket interior mask: 0 in the L-shaped border (x < -0.42 or z < -0.42),
// 1 inside the hollow pocket (x > -0.42 && z > -0.42).
// Across the seam transition (0 -> 1), the two cloth systems physically interchange!
float pocketMask(vec2 xz) {
    vec2 m=smoothstep(vec2(-.458),vec2(-.400),xz);
    return m.x*m.y;
}

// Compressed lower bed, then an eased arch pulled up at the sheared edge.
void clothHeights(vec2 xz,float ph,float openAmt,out float yA,out float yB){
    float m=pocketMask(xz);
    vec2 d=xz+vec2(.395);
    vec2 ramp=smoothstep(vec2(0.),vec2(.96,1.08),d);
    float arch=ramp.x*ramp.y;
    float bias=xz.x-xz.y;
    float lift=(.37+.105*openAmt+.03*sin(6.*bias+.8)+.014*sin(10.*bias))*arch;
    float curl=smoothstep(.48,1.14,xz.x+xz.y);
    float foot=.026+.001*sin(xz.x*6.)*cos(xz.y*7.);
    foot+=.009*smoothstep(.83,1.05,abs(xz.x))*sq(sin(xz.y*5.+xz.x));
    yA=foot+m*(.056+lift*(.81+.26*curl));
    yB=foot+(1.-m)*.056;
}

float clothACutMask(vec2 xz) {
    float diagCut = 0.74 - (xz.x * 0.70 + xz.y * 0.74);
    float boxCut  = min(1.06 - abs(xz.x), 0.98 - abs(xz.y));
    return min(diagCut, boxCut);
}

float clothBBounds(vec2 xz) {
    return min(1.06 - abs(xz.x), 0.98 - abs(xz.y));
}

struct ClothHit {
    float d;
    int matId;     // 1=A warp (indigo), 2=A weft (cream), 3=B warp (burgundy), 4=B weft (ochre), 5=tie thread
    float arc;
    float angle;
    vec3 tangent;
    float idSeed;
    vec2 crossUV;  // local normalized cross-section coords for realistic sheared 3-ply yarn tips
};

// Evaluate one 3D plain-woven cloth layer (System A if isA=true, System B if isA=false)
ClothHit evalClothLayer(vec3 p, float layerY, float boundDist, bool isA, float slopeX, float slopeZ) {
    ClothHit best;
    best.d = 1e5;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;
    best.crossUV = vec2(0.0);

    // Slope-corrected normal distance so steeply curved pocket walls keep round yarns!
    float invSlope = inversesqrt(1.0 + min(.75,slopeX * slopeX + slopeZ * slopeZ));
    float seam=pocketMask(p.xz);
    float packing=4.*seam*(1.-seam);
    float dy = (p.y - layerY) * invSlope*(1.+.52*packing);
    // Fast conservative bounding slab around this cloth sheet
    float cutPad = max(-boundDist - 0.096, 0.0);
    float slabLB = length(vec2(max(abs(dy) - 0.055, 0.0), cutPad));
    if (slabLB > 0.03) {
        best.d = slabLB + 0.014;
        return best;
    }

    // Offset weave phase between System A and System B so threads nest cleanly at the seam interchange
    vec2 shift = isA ? vec2(0.0, 0.0) : vec2(0.5 * PITCH, 0.5 * PITCH);
    // Approximate excess arc on the lifting panel. Project offsets toward
    // the mid-surface normal before indexing either family of threads.
    vec2 q=p.xz+shift;
    if(isA){
        vec2 r=smoothstep(vec2(-.36),vec2(.58),p.xz);
        q+=r.x*r.y*(.040+.024*sat(uOpen));
        q+=clamp(vec2(slopeX,slopeZ),-.75,.75)*clamp(dy,-.035,.035)*invSlope;
    }
    q+=.0032*sin(q.yx*13.+sin(q*8.))+.0016*sin(q*31.+q.yx*6.);
    p.xz=q-shift;

    // 1. Warp yarns running along Z (spaced along X)
    float fx = q.x / PITCH;
    float baseIx = floor(fx + 0.5);
    float xStep = (fx >= baseIx) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float ix = baseIx + float(k) * xStep;
        float xCenter = ix * PITCH - shift.x;
        if (abs(xCenter) > 1.05) continue;
        float lx = p.x - xCenter;
        if (abs(lx) > PITCH * 0.72) continue;

        float seed = hash12(vec2(ix, isA ? 11.3 : 53.7));
        // Clean perpendicular sheared yarn end at the diagonal cutaway (or outer swatch edge)
        float zMax = .971+seed*.015;
        if (isA) {
            float zDiag = (0.74 - 0.70 * xCenter) / 0.74 - .006 + 0.045 * seed;
            zMax = min(zMax, zDiag);
        }
        float zMin = -.97-seed*.016;
        float dCap = max(p.z - zMax, zMin - p.z);
        if (dCap > 0.045) {
            best.d = min(best.d, dCap);
            continue;
        }

        float parity = (mod(abs(ix), 2.0) < 0.5) ? 1.0 : -1.0;
        float zClamped = clamp(p.z, zMin, zMax);
        float crimpPhase = PI * ((zClamped + shift.y) / PITCH);
        float crimpY = 0.013 * parity * cos(crimpPhase);
        float dCrimpDz = -0.013 * parity * (PI / PITCH) * sin(crimpPhase);

        float ly = dy - crimpY;
        float rad = length(vec2(lx*.87, ly*1.22));
        float phi = atan(ly, lx+1.e-8);
        float arcLen = zClamped + seed * 3.7;
        float plyLobe = abs(sin(0.5 * (arcLen * 108.0 + 3.0 * phi)));
        float tipTaper = 1.+(.13+.6*seed)*smoothstep(-.018,.0,dCap);
        float rEff = YARN_R * (.937+.095*seed+.038*sin(arcLen*85.)) * (1.0 + 0.26 * tipTaper * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));

        // Rounded solid yarn cap (bevel r = 0.003)
        float dCyl = rad - (rEff - 0.003);
        float loose=smoothstep(-.018,.002,dCap)*smoothstep(.003,.014,rad);
        float dEnd=dCap+.003+loose*(seed-.5)*.008*cos(phi+seed*12.)-loose*(.0026*sin(3.*phi+seed*22.)+.0016*cos(7.*phi+seed*19.));
        float dYarn = length(max(vec2(dCyl, dEnd), 0.0)) + min(max(dCyl, dEnd), 0.0) - 0.003;

        if (dYarn < best.d) {
            best.d = dYarn;
            best.matId = isA ? 1 : 3;
            best.arc = arcLen;
            best.angle = phi;
            best.tangent = safeNorm(vec3(0.0, slopeZ + dCrimpDz, 1.0));
            best.idSeed = seed;
            best.crossUV = vec2(lx, ly) / YARN_R;
        }
    }

    // 2. Weft yarns running along X (spaced along Z)
    float fz = q.y / PITCH;
    float baseIz = floor(fz + 0.5);
    float zStep = (fz >= baseIz) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float iz = baseIz + float(k) * zStep;
        float zCenter = iz * PITCH - shift.y;
        if (abs(zCenter) > 0.964) continue;
        float lz = p.z - zCenter;
        if (abs(lz) > PITCH * 0.72) continue;

        float seed = hash12(vec2(iz, isA ? 29.1 : 71.9));
        float xMax = 1.035+.016*seed;
        if (isA) {
            float xDiag = (0.74 - 0.74 * zCenter) / 0.70 - .006 + 0.045 * seed;
            xMax = min(xMax, xDiag);
        }
        float xMin = -1.037-.016*seed;
        float dCap = max(p.x - xMax, xMin - p.x);
        if (dCap > 0.045) {
            best.d = min(best.d, dCap);
            continue;
        }

        float parity = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        float xClamped = clamp(p.x, xMin, xMax);
        float crimpPhase = PI * ((xClamped + shift.x) / PITCH);
        float crimpY = 0.013 * parity * cos(crimpPhase);
        float dCrimpDx = -0.013 * parity * (PI / PITCH) * sin(crimpPhase);

        float ly = dy - crimpY;
        float rad = length(vec2(lz*.87, ly*1.22));
        float phi = atan(ly, lz+1.e-8);
        float arcLen = xClamped + seed * 4.3;
        float plyLobe = abs(sin(0.5 * (arcLen * 108.0 - 3.0 * phi)));
        float tipTaper = 1.+(.13+.6*seed)*smoothstep(-.018,.0,dCap);
        float rEff = YARN_R * (.937+.095*seed+.038*sin(arcLen*85.)) * (1.0 + 0.26 * tipTaper * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));

        float dCyl = rad - (rEff - 0.003);
        float loose=smoothstep(-.018,.002,dCap)*smoothstep(.003,.014,rad);
        float dEnd=dCap+.003+loose*(seed-.5)*.008*cos(phi+seed*12.)-loose*(.0026*sin(3.*phi+seed*22.)+.0016*cos(7.*phi+seed*19.));
        float dYarn = length(max(vec2(dCyl, dEnd), 0.0)) + min(max(dCyl, dEnd), 0.0) - 0.003;

        if (dYarn < best.d) {
            best.d = dYarn;
            best.matId = isA ? 2 : 4;
            best.arc = arcLen;
            best.angle = phi;
            best.tangent = safeNorm(vec3(1.0, slopeX + dCrimpDx, 0.0));
            best.idSeed = seed;
            best.crossUV = vec2(lz, ly) / YARN_R;
        }
    }

    // In an empty peripheral cell the next yarn can lie across a cell
    // boundary. Limit the stride until the ray has cleared the slab.
    best.d=min(best.d,max(.019,slabLB));
    return best;
}

// Structural binding-tie ("stitcher") yarns bridging the hollow pocket cavity
// between the lifted upper indigo cloth and the lower burgundy cloth
ClothHit evalTieThread(vec3 p, vec2 anchorXZ, float ph, float openAmt, float seed) {
    ClothHit h;
    h.d = 1e5;
    h.matId = 5;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 1.0, 0.0);
    h.idSeed = seed;
    h.crossUV = vec2(0.0);

    vec2 dXZ = p.xz - anchorXZ;
    if (dot(dXZ, dXZ) > 0.06) {
        h.d = length(dXZ) - 0.14;
        return h;
    }

    float yTop, yBot;
    clothHeights(anchorXZ, ph, openAmt, yTop, yBot);
    // Two legs of a V-loop stitcher yarn emerging from upper cloth, hooking lower weft, rising back up
    vec3 pBot = vec3(anchorXZ.x, yBot + 0.015, anchorXZ.y);
    vec3 pTop1 = vec3(anchorXZ.x - 0.071, yTop, anchorXZ.y + 0.048);
    vec3 pTop2 = vec3(anchorXZ.x + 0.071, yTop, anchorXZ.y - 0.048);

    float dummy;
    clothHeights(pTop1.xz,ph,openAmt,pTop1.y,dummy);
    clothHeights(pTop2.xz,ph,openAmt,pTop2.y,dummy);
    pTop1.y+=.008; pTop2.y+=.008;
    for (int leg = 0; leg < 2; leg++) {
        vec3 a = pBot;
        vec3 b = (leg == 0) ? pTop1 : pTop2;
        vec3 ba = b - a;
        float len = max(length(ba), 1e-5);
        float t = sat(dot(p - a, ba) / dot(ba, ba));
        // Slight inward tension bow
        vec3 bow = vec3(0.0, 0.0, (leg == 0 ? 1.0 : -1.0) * 0.004 * sin(PI * t));
        vec3 cp = a + ba * t + bow;
        vec3 rel = p - cp;
        float dist = length(rel);
        vec3 T = ba / len;
        vec3 side = safeNorm(cross(vec3(1.0, 0.0, 0.0), T));
        vec3 up = cross(T, side);
        float phi = atan(dot(rel, up), dot(rel, side));
        float arcLen = t * len + seed * 2.0;
        float r = 0.0052;
        float plyLobe = abs(sin(0.5 * (arcLen * 210.0 + 3.0 * phi)));
        float d = dist - r * (1.0 + 0.16 * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));
        if (d < h.d) {
            h.d = d;
            h.arc = arcLen;
            h.angle = phi;
            h.tangent = T;
        }
    }
    return h;
}

ClothHit mapHero(vec3 p) {
    ClothHit best;
    best.d = FAR;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;
    best.crossUV = vec2(0.0);

    // Conservative AABB bound around entire double-cloth swatch
    vec3 bMin = vec3(-1.18, 0.00, -1.10);
    vec3 bMax = vec3( 1.18, 0.72,  1.10);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.08) {
        best.d = boxLB + 0.01;
        return best;
    }

    float ph = loopPhase();
    float openAmt = sat(uOpen);

    float yA, yB;
    clothHeights(p.xz, ph, openAmt, yA, yB);

    // Finite-difference local sheet slopes for accurate yarn tangents
    float yAx, yBx, yAz, yBz;
    clothHeights(p.xz + vec2(0.01, 0.0), ph, openAmt, yAx, yBx);
    clothHeights(p.xz + vec2(0.0, 0.01), ph, openAmt, yAz, yBz);
    float sAx = (yAx - yA) * 100.0, sAz = (yAz - yA) * 100.0;
    float sBx = (yBx - yB) * 100.0, sBz = (yBz - yB) * 100.0;

    // Cloth System A (indigo warp / cream weft) — has diagonal cutaway exposing pocket interior
    float cutA = clothACutMask(p.xz);
    ClothHit hA = evalClothLayer(p, yA, cutA, true, sAx, sAz);
    if (hA.d < best.d) best = hA;

    // Cloth System B (burgundy warp / ochre weft) — complete lower pocket floor & top border
    float bB = clothBBounds(p.xz);
    ClothHit hB = evalClothLayer(p, yB, bB, false, sBx, sBz);
    if (hB.d < best.d) best = hB;

    // Three interior binding-tie ("stitcher") warp loops visibly bridging the open pocket chamber
    ClothHit t1 = evalTieThread(p, vec2(.13,.494), ph, openAmt, 0.31);
    if (t1.d < best.d) best = t1;

    ClothHit t2 = evalTieThread(p, vec2(.546,.078), ph, openAmt, 0.77);
    if (t2.d < best.d) best = t2;

    ClothHit t3 = evalTieThread(p, vec2(.078,.078), ph, openAmt, 0.53);
    if (t3.d < best.d) best = t3;

    best.d *= 0.61;
    return best;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.00063;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float tPrev = t;
    const float hitEps = 0.00036;
    for (int i = 0; i < 180; i++) {
        if (t > tMax) break;
        vec3 p = ro + rd * t;
        float d = mapDist(p);
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                return 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        t += max(d * 0.76, 0.00014);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.009;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.95 || t > 3.0) break;
        float h = mapDist(p);
        if (h < 0.0005) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.005, 0.12);
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.006 + 0.012 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.21 - 11.0 * occ);
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(-0.48, 0.78, 0.56));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.48, -0.35));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.20, 0.38, -0.90));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(1.95, 1.64, 1.24);
        fillDir = safeNorm(vec3(-0.62, 0.52, 0.45));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(-0.30, 0.30, -0.88));
        rimCol  = vec3(0.36, 0.42, 0.50);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(-0.22, 0.42, -0.88));
        keyCol  = vec3(1.88, 1.58, 1.22);
        fillDir = safeNorm(vec3(0.58, 0.60, 0.55));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(0.35, 0.24, -0.90));
        rimCol  = vec3(0.82, 0.64, 0.44);
    } else {
        keyDir  = safeNorm(vec3(-.97,.73,.23));
        keyCol  = vec3(1.45,1.36,1.22);
        fillDir = safeNorm(vec3(0.76, 0.46, 0.28));
        fillCol = vec3(0.21,0.27,0.37);
        rimDir  = safeNorm(vec3(0.18, 0.36, -0.91));
        rimCol  = vec3(0.46, 0.40, 0.34);
    }
}

// Honed architectural warm slate-stone tailor's cutting bench
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float stone=fbm2(p.xz*3.);
    float grain=vnoise(p.xz*180.);
    vec3 base=vec3(.045,.059,.069)*(.65+.55*stone+.18*grain);
    vec2 outside=max(abs(p.xz)-vec2(1.055,.974),0.);
    float contact=1.-.67*exp(-length(outside)*23.);
    // Broad emitter projected past the two-layer border and the raised edge.
    vec2 dir=keyDir.xz/keyDir.y*.62;
    vec2 pen=abs(p.xz+.066*dir)-vec2(1.052,.974);
    float sh=smoothstep(-.049,.059,max(pen.x,pen.y));
    float nearEdge=length(outside);
    if(nearEdge<.065){
        float occlusion=mapDist(p+vec3(0.,.006,0.));
        contact=mix(.23+.77*smoothstep(-.001,.012,occlusion),contact,smoothstep(.0,.032,nearEdge));
    }
    vec2 spot=p.xz+.27*dir-.26;
    sh*=.54+.46*smoothstep(.35,.75,length(spot));
    vec3 lit=base*(.49+sh*.51)*contact;
    lit*=.65+.65*exp(-.68*dot(p.xz+.7,p.xz+.7));
    return mix(lit,vec3(.018,.021,.026),smoothstep(2.,7.,length(p.xz)))+.003;
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, ClothHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.005, keyDir, 7.0);
    float ao = calcAO(p, n);

    float plyFreq = (hit.matId == 5) ? 210.0 : 108.0;
    float twistSign = (hit.matId == 2 || hit.matId == 4) ? -1.0 : 1.0;
    float plyLobe = abs(sin(0.5 * (hit.arc * plyFreq * twistSign + 3.0 * hit.angle)));
    float plyCleft = smoothstep(0.03, 0.55, plyLobe);

    // Multi-frequency spun wool/linen micro-fibrils
    float fibWarp = 1.6 * vnoise(vec2(hit.arc * 24.0, hit.angle * 5.0));
    float fib1 = 0.5 + 0.5 * cos(hit.arc * 282.0 * twistSign + hit.angle * 17.0 + fibWarp);
    float fib2 = 0.5 + 0.5 * cos(hit.arc * 526.0 * twistSign + hit.angle * 33.0 - fibWarp * 1.3);
    float staple = 0.62 * fib1 + 0.38 * fib2;
    float spin=hit.angle+twistSign*hit.arc*17.;
    vec2 thread=vec2(hit.arc*116.+hit.idSeed*17.,sin(spin)*24.);
    float grain=vnoise(thread+vec2(0.,.6*fibWarp));
    float lint=vnoise(vec2(thread.x*.37,cos(spin)*38.+fibWarp));
    staple=mix(staple, .5*grain+.5*lint,.39);
    // Fine staple bundles follow the ply with short breaks along the axis.
    vec2 fibreUV=vec2(hit.arc*285.,sin(spin+.7)*65.+fibWarp);
    float fleck=vnoise(fibreUV)*.6+.4*vnoise(vec2(hit.arc*480.,cos(spin+.7)*91.));
    float dyeVar = (.74 + .42 * hit.idSeed)*(.82+.36*vnoise(vec2(hit.arc*12.,hit.idSeed*54.)));

    // Distinct four-yarn double-cloth palette:
    // System A: Prussian indigo warp (1) + warm unbleached cream weft (2)
    // System B: Madder burgundy-terracotta warp (3) + golden weld-ochre weft (4)
    // Tie stitcher (5): warm spun ivory-gold binding thread
    vec3 albedo, sssTint;
    float sheenAmt = .29;
    if (hit.matId == 1) {
        albedo  = vec3(.017,.066,.146) * dyeVar;
        sssTint = vec3(0.18, 0.34, 0.58);
    } else if (hit.matId == 2) {
        albedo  = vec3(.615,.525,.38) * dyeVar;
        sssTint = vec3(0.92, 0.80, 0.58);
    } else if (hit.matId == 3) {
        albedo  = vec3(0.265, 0.031, 0.033) * dyeVar;
        sssTint = vec3(0.84, 0.26, 0.18);
    } else if (hit.matId == 4) {
        albedo  = vec3(0.49, 0.226, 0.070) * dyeVar;
        sssTint = vec3(0.95, 0.68, 0.26);
    } else {
        albedo  = vec3(0.84, 0.74, 0.48) * dyeVar;
        sssTint = vec3(0.96, 0.84, 0.52);
        sheenAmt = 0.48;
    }

    float grooveAO = mix(0.46, 1.07, plyCleft);
    float fibMod = 0.76 + 0.42 * staple + 0.36 * (grain - 0.5);

    // Authentic 3-ply bundled yarn cross-section on sheared cutaway ends!
    vec3 tDir = safeNorm(hit.tangent);
    float endFace = smoothstep(.56,.91,abs(dot(n,tDir)));
    vec2 cu = rot2(hit.idSeed * TAU) * hit.crossUV;
    // Distance to 3 tightly packed sub-ply circles inside the sheared yarn bundle
    float dP0 = length(cu - vec2( 0.0,    0.42));
    float dP1 = length(cu - vec2(-0.37, -0.22));
    float dP2 = length(cu - vec2( 0.37, -0.22));
    float minPly = min(dP0, min(dP1, dP2));
    float plyBundle = 1.0 - smoothstep(0.32, 0.54, minPly);
    // Stippled microscopic cut wool fibre dots inside each of the 3 bundled plies
    float cutDots = vnoise(cu * 18.0 + hit.idSeed * 19.0) * 0.6 + vnoise(cu * 36.0 - hit.idSeed * 11.0) * 0.4;
    float endMod = mix(.54,1.32,plyBundle)*(.41+1.14*cutDots);

    // Crisp mechanical crease shading along the L-shaped layer-interchange seam wall
    float pm = pocketMask(p.xz);
    float seamCrease = 4.0 * pm * (1.0 - pm);
    float seamAO = 1.0 - 0.22 * seamCrease * (1.0 - sat(n.y));

    float totalMod = mix(.56+.88*fleck,.7+.6*cutDots,endFace)* mix(grooveAO * fibMod, endMod, endFace) * seamAO;
    albedo *= totalMod;

    if (mode == 1) {
        float lv = (hit.matId == 1) ? 0.16 : ((hit.matId == 2) ? 0.68 : ((hit.matId == 3) ? 0.28 : ((hit.matId == 4) ? 0.50 : 0.76)));
        albedo = vec3(lv * dyeVar * totalMod);
        sssTint = vec3(0.55);
    }

    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = 1.45*(fleck-.5)+.63*sin(hit.arc * 282.0 * twistSign + hit.angle * 17.0 + fibWarp);
    vec3 sidePerturb = bDir * (fibSlope * 0.22 + (grain - 0.5) * 0.12);
    vec3 endPerturb  = vec3((cutDots - 0.5) * 0.28, (plyBundle - 0.5) * 0.22, (cutDots - 0.5) * 0.28);
    vec3 nMicro = safeNorm(n + mix(sidePerturb, endPerturb, endFace));

    float wrapDiff = sat((dot(nMicro, keyDir) + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    vec3 hKey = safeNorm(keyDir + v);
    vec3 localFibre=safeNorm(tDir-.28*twistSign*bDir+.08*fibSlope*bDir);
    float th = dot(localFibre, hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 18.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup = 0.72 + 0.50 * vnoise(vec2(hit.arc * 130.0, hit.angle * 18.0));

    // Deepen interior pocket cavity ambient slightly so the hollow chamber reads dramatically
    float ph = loopPhase();
    float openAmt = sat(uOpen);
    float yA, yB;
    clothHeights(p.xz, ph, openAmt, yA, yB);
    float inPocketShadow = smoothstep(.032,.15,yA-p.y)*smoothstep(-.07,.29,clothACutMask(p.xz))*pocketMask(p.xz);
    float cavityAO = mix(1.0, 0.30, inPocketShadow);

    vec3 amb = (mode == 1)
        ? vec3(0.12 + 0.07 * n.y)
        : mix(vec3(0.055, 0.048, 0.045), vec3(0.13, 0.138, 0.152), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.08 + 0.92 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.38;

    vec3 col = albedo * (amb * cavityAO + direct) * ao*ao;
    col+=.11*sqrt(albedo)*smoothstep(.52,.87,lint)*ao*(.4+.6*sh);
    col+=albedo*vec3(.19,.082,.049)*sat(-n.y)*ao;
    // Cool strip grazing the transverse fibres, attenuated inside the pocket.
    vec3 window=safeNorm(vec3(.28,.44,-.85));
    float transverse=dot(localFibre,safeNorm(window+v));
    float silk=exp(-12.*transverse*transverse)*sat(dot(window,nMicro)+.18);
    col+=mix(albedo,vec3(.64,.78,1.),.33)*silk*(.10+.16*lint)*ao*ao*cavityAO;
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.38) * keyCol * kkSpec * sheenAmt * ao;

    float fuzzStrength = (mode == 3) ? 0.92 : 0.52;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.4, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.25 + 0.75 * sh) * fuzzStrength * keyCol * 0.50;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * .30 * (.37+.63*ao);
    }

    float facing=sat(dot(n,normalize(vec3(.62,.46,.85))));
    float mouth=smoothstep(.05,.92,p.x+p.z);
    col+=albedo*vec3(.35,.32,.31)*facing*ao*(.18+.82*mouth);
    if(hit.matId==5){
        float buried=min(yA-p.y,p.y-yB);
        col=(col+albedo*(.046+.115*facing)*mouth)*mix(.36,1.,smoothstep(.015,.072,buried));
    }
    return col*(.46+.54*cavityAO)+.003;
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 subOff) {
    // Closed three-second inspection path. The textile remains in its material frame.
    float ph = loopPhase();
    float az=.63+.23*sin(TAU*ph);
    float elev=.565+.11*cos(TAU*ph);
    vec3 at=vec3(.20*sin(az),.065,.20*cos(az));
    float radius=4.85, focal=4.12;
    if(uCamMode==1){
        at=vec3(.29,.28,.33);
        radius=1.60;
        elev=.32+.09*cos(TAU*ph);
        focal=4.65;
    }
    vec3 eye=at+radius*vec3(sin(az)*cos(elev),sin(elev),cos(az)*cos(elev));
    vec3 fwd   = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up    = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + subOff) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    float t = traceHero(eye, rd, groundT);

    if (t < 0.0) {
        if (groundT < FAR) {
            return shadeBench(eye + rd * groundT, rd, uLightMode);
        }
        vec3 bg = (uLightMode == 1) ? vec3(0.075) : vec3(.021,.024,.029);
        return bg;
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    ClothHit hit = mapHero(p);
    return shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    vec3 lin=vec3(0.);
    vec2 delta=vec2(.125,.375);
    for(int i=0;i<4;i++){
        lin+=.25*renderSample(delta);
        delta=vec2(-delta.y,delta.x);
    }
    vec3 mapped = acesToneMap(lin * .92);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
