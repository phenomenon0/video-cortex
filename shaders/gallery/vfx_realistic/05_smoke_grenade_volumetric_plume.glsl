#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-05-smoke-grenade-volumetric-plume
// Hoskins hash, Quilez SDFs, Jimenez IGN, Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 05_smoke_grenade_volumetric_plume.glsl
// Photorealistic study: olive-drab segmented military grenade canister resting
// on dark rocky gravel, venting a dense sculptural billowing silver-grey
// volumetric smoke plume backlit by warm golden-cream sunlit Mie scattering.
//
// uLightMode:
//   0 = Hero photoreal (warm backlit rim, dark gravel, cool ambient fill)
//   1 = Pure neutral grayscale study (R == G == B)
//   2 = Grazing raking key light
//   3 = Strong backlit Mie-scattering rim light
//
// uCamMode:
//   0 = Hero framing
//   1 = ~2.5x macro close-up on plume origin, painted prop & smoke
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const vec3 GREN_POS = vec3(0.42, -0.023, 0.0);
const vec3 VENT_POS = vec3(0.287, 0.882, 0.019);

// Material IDs
const int MAT_GROUND   = 0;
const int MAT_OLIVE    = 1;
const int MAT_GUNMETAL = 2;
const int MAT_RING     = 3;

// ----------------------------------------------------------------------------
// Math & Hashing Utilities
// ----------------------------------------------------------------------------

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

// Interleaved Gradient Noise for clean blue-noise-like raymarch jitter
float ign(vec2 fragCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(fragCoord, magic.xy)));
}

// Smooth 2D value noise
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Fast 3D value noise
float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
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


// SDF Primitives
// ----------------------------------------------------------------------------

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

// ----------------------------------------------------------------------------
// Rocky Gravel Terrain SDF (Voronoi angular stones + fine grit)
// ----------------------------------------------------------------------------

vec2 voronoiPebbles(vec2 p) {
    vec2 n = floor(p);
    vec2 f = fract(p);

    float md = 8.0;
    float md2 = 8.0;
    vec2 mr = vec2(0.0);
    float cid = 0.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + (0.15 + 0.70 * o) - f;
            float d = mix(length(r), max(abs(r.x), abs(r.y)) * 1.12, 0.34);
            if (d < md) {
                md2 = md;
                md = d;
                mr = r;
                cid = hash12(n + g + 19.3);
            } else if (d < md2) {
                md2 = d;
            }
        }
    }

    float edge = clamp(md2 - md, 0.0, 1.0);
    float tilt = dot(mr, normalize(vec2(cid - 0.5, fract(cid * 17.3) - 0.5))) * 0.28;
    float rockMask = smoothstep(0.02, 0.22, edge);
    float h = rockMask * (0.35 + 0.65 * fract(cid * 7.13)) * clamp(1.0 - md * 1.15 + tilt, 0.0, 1.0);
    return vec2(h, cid);
}

float groundHeight(vec2 xz, out float rockId) {
    float distCam = length(xz - vec2(0.0, 0.3));
    float dofSoft = (1.0-smoothstep(1.4, 3.8, distCam)); // soften far rocks for out-of-focus falloff

    float base = (fbm2(xz * 0.65 + vec2(3.1, 1.7)) - 0.5) * 0.042;
    base += clamp(-xz.y * 0.028, -0.04, 0.09);

    float dGren = length(xz - GREN_POS.xz);
    float clearFoot = smoothstep(0.18, 0.40, dGren);

    xz+=.043*vec2(noise2(xz*7.),noise2(xz*7.+28.));
    vec2 bigPeb = voronoiPebbles(xz * 3.25 + vec2(4.2, -1.9));
    float bigMask = step(0.67, bigPeb.y) * clearFoot;
    float hBig = bigPeb.x * 0.092 * bigMask * (0.35 + 0.65 * dofSoft);

    vec2 medPeb = voronoiPebbles(xz * 10.4 + vec2(-2.7, 5.3));
    float hMed = medPeb.x * 0.034 * (0.35 + 0.65 * clearFoot) * (0.30 + 0.70 * dofSoft);

    float hFine = (noise2(xz * 26.0) - 0.5) * 0.016 * dofSoft;

    rockId = (hBig > hMed * 0.9) ? bigPeb.y : medPeb.y;
    float bed = base + max(hBig, hMed) + hFine;
    return mix(-.005,bed,smoothstep(.135,.21,dGren));
}

float sdGround(vec3 p, out float rockId) {
    float h = groundHeight(p.xz, rockId);
    return (p.y - h) * 0.65;
}

// ----------------------------------------------------------------------------
// Olive-Drab Ribbed Pineapple Grenade SDF
// ----------------------------------------------------------------------------

float sdSpoon(vec3 q) {
    float d = 1e5;
    vec3 p1 = q - vec3(0.035, 1.002, 0.0);
    d = min(d, sdRoundBox(p1, vec3(0.115, 0.011, 0.048), 0.006));

    vec3 a = vec3(0.135, 0.996, 0.0);
    vec3 b = vec3(0.245, 0.855, 0.0);
    vec3 c = vec3(0.325, 0.560, 0.0);
    vec3 e = vec3(0.352, 0.220, 0.0);
    vec3 f = vec3(0.340, 0.135, 0.0);

    vec3 qs = q;
    qs.z = max(abs(q.z) - 0.036, 0.0);
    float dArm = sdCapsule(qs, a, b, 0.014);
    dArm = smin(dArm, sdCapsule(qs, b, c, 0.013), 0.025);
    dArm = smin(dArm, sdCapsule(qs, c, e, 0.012), 0.035);
    dArm = smin(dArm, sdCapsule(qs, e, f, 0.011), 0.018);

    float widthTap = mix(0.042, 0.026, clamp((0.95 - q.y) / 0.82, 0.0, 1.0));
    float dZClip = abs(q.z) - widthTap;
    dArm = smax(dArm, dZClip, 0.006);

    return smin(d, dArm, 0.014);
}

float sdGrenade(vec3 p, out int matId, out float grooveMask) {
    vec3 q = p - GREN_POS;
    q.xz = rot2(-0.14) * q.xz;

    matId = MAT_OLIVE;
    grooveMask = 1.0;

    // 1. Main Pineapple Segmented Body
    float cy = 0.405;
    float hy = 0.385;
    float yn = clamp((q.y - cy) / hy, -1.0, 1.0);
    float rProfile = 0.278 * sqrt(max(1.0 - yn * yn * 0.92, 0.02));
    rProfile *= mix(0.86, 1.0, smoothstep(-1.0, -0.25, yn));
    rProfile *= mix(1.0, 0.74, smoothstep(0.55, 1.0, yn));

    float rXZ = length(q.xz);
    float dBody = rXZ - rProfile;
    dBody = smax(dBody, q.y - 0.765, 0.055);
    dBody = smax(dBody, 0.022 - q.y, 0.032);

    float segBand = smoothstep(0.08, 0.16, q.y) * (1.0-smoothstep(0.65, 0.74, q.y));
    if (segBand > 0.001) {
        float ang = atan(q.z, q.x);
        float nVert = 10.0;
        float uAng = abs(fract(ang * nVert / TAU + 0.5) - 0.5) * 2.0;
        float uRow = abs(fract((q.y - 0.13) * 6.55) - 0.5) * 2.0;

        float gV = smoothstep(0.03, 0.26, uAng);
        float gH = smoothstep(0.04, 0.28, uRow);
        float ribBlock = gV * gH;

        float pillow = 0.008 * sin(uAng * PI * 0.5) * sin(uRow * PI * 0.5);
        float grooveDepth = (1.0 - ribBlock) * 0.024 - pillow;
        dBody += grooveDepth * segBand;
        grooveMask = mix(1.0, ribBlock, segBand);
    }

    float dBasePlug = sdCylinder(q - vec3(0.0, 0.035, 0.0), 0.135, 0.018);
    dBody = smin(dBody, dBasePlug, 0.012);
    float dMin = dBody;

    // 2. Metallic Neck / Collar
    float dNeck = sdCylinder(q - vec3(0.0, 0.805, 0.0), 0.108, 0.068);
    float dFlange = sdCylinder(q - vec3(0.0, 0.772, 0.0), 0.128, 0.016);
    dNeck = smin(dNeck, dFlange, 0.008);
    if (dNeck < dMin) {
        dMin = dNeck;
        matId = MAT_GUNMETAL;
        grooveMask = 1.0;
    }

    // 3. Fuse Head / Striker Housing
    vec3 qFuse = q - vec3(0.015, 0.922, 0.0);
    float dFuse = sdRoundBox(qFuse, vec3(0.112, 0.064, 0.062), 0.016);
    vec3 qVent = q - vec3(-0.105, 0.905, 0.0);
    float dVentBoss = sdCylinder(qVent.yxz, 0.044, 0.032);
    float dVentHole = sdCylinder(qVent.yxz - vec3(0.0, 0.025, 0.0), 0.026, 0.035);
    dFuse = smin(dFuse, dVentBoss, 0.012);
    dFuse = smax(dFuse, -dVentHole, 0.006);
    if (dFuse < dMin) {
        dMin = dFuse;
        matId = MAT_GUNMETAL;
        grooveMask = 1.0;
    }

    // 4. Olive-Drab Safety Lever (Spoon)
    float dSp = sdSpoon(q);
    if (dSp < dMin) {
        dMin = dSp;
        matId = MAT_OLIVE;
        grooveMask = 1.0;
    }


    return dMin;
}

// ----------------------------------------------------------------------------
// Complete Scene SDF
// ----------------------------------------------------------------------------

struct HitInfo {
    float d;
    int matId;
    float aux;
};

HitInfo mapScene(vec3 p) {
    float rockId;
    float dG = sdGround(p, rockId);

    HitInfo res;
    res.d = min(dG, length(p-(GREN_POS+vec3(.05,.52,.02)))-.90);
    res.matId = MAT_GROUND;
    res.aux = rockId;

    if (length(p - (GREN_POS + vec3(0.05, 0.52, 0.02))) < 0.92) {
        int gMat;
        float gMask;
        float dGren = sdGrenade(p, gMat, gMask);
        res.d=dG; if (dGren < res.d) {
            res.d = dGren;
            res.matId = gMat;
            res.aux = gMask;
        }
    }
    return res;
}

float mapDist(vec3 p){
    int material;
    float aux;
    float distanceToProp=sdGrenade(p,material,aux);
    if(p.y>.31)return min(distanceToProp,p.y-.14);
    return min(distanceToProp,sdGround(p,aux));
}

// Unit-sign tetrahedral normal
vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * eps) +
        k.yyx * mapDist(p + k.yyx * eps) +
        k.yxy * mapDist(p + k.yxy * eps) +
        k.xxx * mapDist(p + k.xxx * eps)
    );
}

float calcSolidShadow(vec3 ro, vec3 rd, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 36; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h, 0.008, 0.13);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.055 * float(i);
        float d = mapDist(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Volumetric Smoke Plume Field (Continuous Nozzle Jet -> Sculptural Billows)
// ----------------------------------------------------------------------------

// Periodic streamwise coordinates. Adjacent lattice slabs share their end values.
vec4 packHash(uvec4 a){
    a=(a^(a>>16u))*2246822519u;
    a=(a^(a>>13u))*3266489917u;
    return vec4(a^(a>>16u))*(1./4294967296.);
}
float air(vec3 q,float period){
    vec3 i=floor(q), f=q-i;
    f=f*f*(3.-2.*f);
    uvec4 yz=uvec4(int(i.y))*1597334677u+uvec4(int(i.z))*3812015801u+
       uvec4(0u,1597334677u,3812015801u,1114383182u);
    vec4 a=mix(packHash(yz+uint(mod(i.x,period))*747796405u),
               packHash(yz+uint(mod(i.x+1.,period))*747796405u),f.x);
    vec2 b=mix(a.xz,a.yw,f.y);
    return mix(b.x,b.y,f.z)-.5;
}

float field(vec3 p,float t,bool coarse){
    vec3 d=p-VENT_POS;
    float s=dot(d.xy,vec2(-.8,.6));
    float h=dot(d.xy,vec2(.6,.8));
    if(s<-.025)return 0.;
    float r=.031+.295*s+.055*smoothstep(.24,.91,s);
    vec2 yz=vec2(h-.205*s*(s-1.72),d.z+.035*sin(4.*s))/r;
    if(dot(yz,yz)>5.)return 0.;
    float travel=(s*.27+.59*log(1.+6.*max(s,0.)))-t;
    float roll=.34*s+.12*sin(6.2831853*travel+1.1*s);
    vec3 q=vec3(6.*travel,rot2(roll)*yz*1.66+vec2(.31,-.38)*s);
    float gain=smoothstep(.0,.34,s);
    q.x+=.09*dot(yz,yz);
    vec3 w=vec3(air(q+7.1,6.),air(q+15.8,6.),air(q+29.3,6.));
    q+=w*1.25;
    vec2 v=yz+w.yz*(.34+gain*1.03);
    float a=air(q*2.,12.);
    q+=.42*vec3(a,w.x,a);
    float b=air(q*4.+4.5,24.);
    v+=.32*vec2(a,b);
    float f=.94-length(v)+(.68+.86*gain)*(w.x+.78*a+.47*b);
    if(!coarse){
        f+=.29*air(q*8.+7.8,48.)+.165*air(q*16.,96.)+.082*air(q*32.,192.);
    }
    float density=smoothstep(-.19,.48,f);
    return density*(.88+.12*clamp(uOpen,0.,1.))*smoothstep(-.025,.0,s)
        * (1.-smoothstep(1.83,3.04,s))* (1.-smoothstep(1.65,2.22,length(yz)))
        * (1.-smoothstep(1.16,1.49,abs(d.z)))* (8.+2.4/r);
}
float sampleSmokeShadow(vec3 p,float t){return .32*field(p,t,true);}

float hgPhase(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 0.001);
    return (1.0 - g2) / (4.0 * PI * pow(denom, 1.5));
}

vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invR = 1.0 / rd;
    vec3 t0s = (bMin - ro) * invR;
    vec3 t1s = (bMax - ro) * invR;
    vec3 tSmaller = min(t0s, t1s);
    vec3 tBigger  = max(t0s, t1s);
    float tNear = max(max(tSmaller.x, tSmaller.y), tSmaller.z);
    float tFar  = min(min(tBigger.x, tBigger.y), tBigger.z);
    return vec2(max(tNear, 0.0), tFar);
}

// ----------------------------------------------------------------------------
// Lighting Configuration
// ----------------------------------------------------------------------------

struct LightRig {
    vec3 keyDir;
    vec3 keyCol;
    vec3 ambCool;
    vec3 ambWarm;
    vec3 rimDir;
    vec3 rimCol;
    float mieBoost;
    float bgWarm;
};

LightRig getLightRig(int mode) {
    LightRig L;
    if (mode == 1) {
        // Pure neutral grayscale study
        L.keyDir   = normalize(vec3(-0.78, 0.46, -0.34));
        L.keyCol   = vec3(2.85);
        L.ambCool  = vec3(0.22);
        L.ambWarm  = vec3(0.24);
        L.rimDir   = normalize(vec3(-0.72, 0.36, -0.58));
        L.rimCol   = vec3(1.55);
        L.mieBoost = 1.05;
        L.bgWarm   = 0.70;
    } else if (mode == 2) {
        // Grazing raking key light
        L.keyDir   = normalize(vec3(-0.94, 0.17, 0.29));
        L.keyCol   = vec3(1.00, 0.90, 0.74) * 3.15;
        L.ambCool  = vec3(0.14, 0.19, 0.27);
        L.ambWarm  = vec3(0.38, 0.28, 0.16);
        L.rimDir   = normalize(vec3(-0.80, 0.25, -0.54));
        L.rimCol   = vec3(1.00, 0.82, 0.52) * 1.35;
        L.mieBoost = 0.90;
        L.bgWarm   = 0.60;
    } else if (mode == 3) {
        // Strong backlit Mie-scattering rim light
        L.keyDir   = normalize(vec3(-0.56, 0.34, -0.75));
        L.keyCol   = vec3(1.00, 0.78, 0.44) * 3.90;
        L.ambCool  = vec3(0.12, 0.17, 0.26);
        L.ambWarm  = vec3(0.42, 0.28, 0.14);
        L.rimDir   = normalize(vec3(-0.48, 0.30, -0.82));
        L.rimCol   = vec3(1.00, 0.74, 0.36) * 2.55;
        L.mieBoost = 1.85;
        L.bgWarm   = 1.18;
    } else {
        // Mode 0: Hero photoreal matching reference 05.png
        L.keyDir   = normalize(vec3(-0.82, 0.42, -0.39));
        L.keyCol   = vec3(1.00, 0.80, 0.48) * 3.15;
        L.ambCool  = vec3(0.15, 0.20, 0.29);
        L.ambWarm  = vec3(0.44, 0.30, 0.14);
        L.rimDir   = normalize(vec3(-0.74, 0.35, -0.57));
        L.rimCol   = vec3(1.00, 0.78, 0.42) * 2.10;
        L.mieBoost = 1.38;
        L.bgWarm   = 0.95;
    }
    return L;
}

// ----------------------------------------------------------------------------
// Background & Atmospheric Sunlit Haze (smooth out-of-focus falloff)
// ----------------------------------------------------------------------------

vec3 evalBackground(vec3 rd, vec2 uv, LightRig L) {
    // Deep moody dark charcoal-slate backdrop on the right (lumMin >= 2, no harsh horizon)
    vec3 darkSlate = vec3(0.014, 0.017, 0.023);
    vec3 midSlate  = vec3(0.022, 0.026, 0.034);
    vec3 bg = mix(darkSlate, midSlate, smoothstep(-0.25, 0.45, rd.y));
    float distant=fbm2(rd.xy*vec2(10.,4.)+12.);
    bg*=.6+1.1*distant;
    bg+=vec3(.035,.04,.046)*exp(-78.*(rd.y+.12)*(rd.y+.12))*(.3+distant);

    // Warm sunlit upper-left backlight haze entering behind the smoke plume
    float sunAlign = max(dot(rd, L.keyDir), 0.0);
    float upperLeftGlow = (1.0-smoothstep(-0.58, 0.12, uv.x)) * smoothstep(-0.14, 0.48, uv.y);
    vec3 warmHaze = mix(vec3(0.38, 0.27, 0.14), vec3(0.88, 0.76, 0.56), pow(upperLeftGlow, 1.4));
    bg += warmHaze * (pow(upperLeftGlow, 2.0) * 0.23 + pow(sunAlign, 5.5) * 0.38) * L.bgWarm;

    // Soft smoky mid-left ambient haze
    float lowLeftMist = (1.0-smoothstep(-0.52, 0.18, uv.x)) * smoothstep(-0.36, 0.06, uv.y) * (1.0-smoothstep(-0.05, 0.35, uv.y));
    bg += vec3(0.085, 0.075, 0.062) * lowLeftMist * L.bgWarm * 0.55;

    return bg;
}

// ----------------------------------------------------------------------------
// PBR Shading for Grenade & Rocky Gravel
// ----------------------------------------------------------------------------

float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 0.0001);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 shadeSolid(vec3 p, vec3 n, vec3 rd, HitInfo hit, LightRig L, vec3 bgCol, float t) {
    vec3 v = -rd;

    if (hit.matId == MAT_GROUND) {
        float distCam = length(p.xz - vec2(0.0, 0.3));
        float dofSoft = (1.0-smoothstep(1.3, 3.8, distCam));
        float e = 0.006;
        float b0 = fbm2(p.xz * 24.0) * 0.65 + noise2(p.xz * 72.0) * 0.35;
        float bx = fbm2((p.xz + vec2(e, 0.0)) * 24.0) * 0.65 + noise2((p.xz + vec2(e, 0.0)) * 72.0) * 0.35;
        float bz = fbm2((p.xz + vec2(0.0, e)) * 24.0) * 0.65 + noise2((p.xz + vec2(0.0, e)) * 72.0) * 0.35;
        vec3 bump = vec3((b0 - bx) / e, 0.0, (b0 - bz) / e) * 0.009 * dofSoft;
        n = normalize(n + bump);
    } else if (hit.matId == MAT_OLIVE) {
        float e = 0.004;
        float b0 = noise3(p * 68.0) * 0.6 + noise3(p * 150.0) * 0.4;
        float bx = noise3((p + vec3(e, 0.0, 0.0)) * 68.0) * 0.6 + noise3((p + vec3(e, 0.0, 0.0)) * 150.0) * 0.4;
        float by = noise3((p + vec3(0.0, e, 0.0)) * 68.0) * 0.6 + noise3((p + vec3(0.0, e, 0.0)) * 150.0) * 0.4;
        float bz = noise3((p + vec3(0.0, 0.0, e)) * 68.0) * 0.6 + noise3((p + vec3(0.0, 0.0, e)) * 150.0) * 0.4;
        n = normalize(n + vec3(b0 - bx, b0 - by, b0 - bz) * 0.25);
    } else {
        float b0 = noise3(p * 95.0);
        float bx = noise3((p + vec3(0.003, 0.0, 0.0)) * 95.0);
        float by = noise3((p + vec3(0.0, 0.003, 0.0)) * 95.0);
        n = normalize(n + vec3(b0 - bx, b0 - by, 0.0) * 0.16);
    }

    vec3 albedo = vec3(0.10);
    float rough = 0.65;
    float metal = 0.0;
    float cavity = 1.0;

    if (hit.matId == MAT_GROUND) {
        float rId = hit.aux;
        float grit = fbm2(p.xz * 18.0);
        vec3 rockDark  = vec3(0.048, 0.052, 0.058);
        vec3 rockLight = vec3(0.138, 0.135, 0.130);
        vec3 rockWarm  = vec3(0.120, 0.104, 0.086);
        albedo = mix(rockDark, rockLight, smoothstep(0.25, 0.85, rId) * 0.72 + grit * 0.28);
        albedo = mix(albedo, rockWarm, smoothstep(0.65, 0.95, fract(rId * 13.7)) * 0.35);
        rough = mix(0.58, 0.86, grit);
        metal = 0.02;
    } else if (hit.matId == MAT_OLIVE) {
        float grime = fbm2(p.xy * 12.0 + p.z * 8.0);
        vec3 oliveBase = vec3(0.175, 0.205, 0.088);
        vec3 oliveDark = vec3(0.080, 0.096, 0.044);
        vec3 edgeMetal = vec3(0.36, 0.30, 0.21);
        cavity = mix(0.32, 1.0, hit.aux);
        float chips=noise3(p*154.)*.34+grime*.66;
        float edgeWear=smoothstep(.60,.76,chips+.13*(1.-abs(hit.aux-.76)*3.));
        cavity*=.72+.5*grime;
        albedo = mix(oliveDark, oliveBase, cavity * (0.78 + 0.22 * grime));
        albedo = mix(albedo, edgeMetal, edgeWear);
        rough = mix(0.34, 0.56, 1.0 - edgeWear * 1.4) + (1.0 - cavity) * 0.22;
        metal = mix(0.18, 0.52, edgeWear);
    } else if (hit.matId == MAT_GUNMETAL) {
        float wear = fbm2(p.xy * 22.0 + p.z * 14.0);
        albedo = mix(vec3(0.082, 0.088, 0.096), vec3(0.18, 0.19, 0.20), wear * 0.55);
        rough = mix(0.30, 0.48, wear);
        metal = 0.76;
    } else {
        albedo = vec3(0.58, 0.60, 0.62);
        rough = 0.24;
        metal = 0.92;
    }

    float shSolid = calcSolidShadow(p + n * 0.009, L.keyDir, 0.024, 3.2, 14.0);
    float ao = calcAO(p, n) * cavity;

    // Volumetric smoke shadow projected onto ground & grenade
    float smokeTau = 0.0;
    for (int i = 0; i < 3; i++) {
        float sd = 0.35 + 0.55 * float(i);
        smokeTau += sampleSmokeShadow(p + L.keyDir * sd, t) * 0.20;
    }
    float shSmoke = exp(-smokeTau * 0.65);

    // Dramatic warm golden sunlit streak cutting diagonally across gravel beneath plume (matching 05.png)
    float shaft = 1.0;
    vec3 shaftTint = vec3(1.0);
    if (hit.matId == MAT_GROUND && uLightMode != 2) {
        vec2 gRel = p.xz - vec2(0.06, 0.24);
        vec2 beamDir = normalize(vec2(0.82, 0.57));
        float across = abs(dot(gRel, vec2(-beamDir.y, beamDir.x)));
        float along  = dot(gRel, beamDir);
        float corridor = (1.0-smoothstep(0.14, 0.72, across)) * smoothstep(-1.45, -0.25, along) * (1.0-smoothstep(0.35, 1.85, along));
        shaft = mix(0.07, 0.67, corridor);
        shaftTint = mix(vec3(0.85, 0.90, 1.0), vec3(1.12, 0.96, 0.72), corridor);
    }

    float sh = shSolid * shSmoke * shaft;

    vec3 h = normalize(L.keyDir + v);
    float NoL = max(dot(n, L.keyDir), 0.0);
    float NoV = max(dot(n, v), 0.001);
    float NoH = max(dot(n, h), 0.0);
    float VoH = max(dot(v, h), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metal);
    float D = D_GGX(NoH, rough);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3  F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metal);
    vec3 direct = (kD * albedo / PI + spec) * (L.keyCol * shaftTint) * NoL * sh;

    // Crisp backlit warm rim light along left grenade ribs & gravel edges
    vec3 hr = normalize(L.rimDir + v);
    float fresnel = pow(max(0.,1.0 - NoV), 3.8);
    float rimFacing = smoothstep(-0.25, 0.85, dot(n, L.rimDir));
    float rimSpec = D_GGX(max(dot(n, hr), 0.0), max(rough * 0.85, 0.16)) * 0.25;
    vec3 rimLight = L.rimCol * (fresnel * 0.48 + rimSpec * (0.25 + 0.75 * metal)) * rimFacing * shSolid * (0.30 + 0.70 * min(shaft, 1.2));

    // Subtle cool front-right fill so painted ribs read crisply
    vec3 fillDir = normalize(vec3(0.55, 0.42, 0.72));
    float fillNoL = max(dot(n, fillDir), 0.0);
    vec3 fillH = normalize(fillDir + v);
    float fillSpec = D_GGX(max(dot(n, fillH), 0.0), max(rough, 0.25)) * 0.14;
    vec3 fillLight = (kD * albedo / PI * 0.55 + F0 * fillSpec) * L.ambCool * 1.45 * fillNoL * ao;

    // Warm bounce from sunlit gravel onto lower grenade ribs
    float upMask = clamp(0.5 - 0.5 * n.y, 0.0, 1.0);
    float nearGround = exp(-max(p.y, 0.0) * 1.8);
    vec3 bounce = albedo * (1.0 - metal * 0.5) * L.ambWarm * upMask * nearGround * 0.60 * ao;

    // Hemispheric ambient
    vec3 hemi = mix(L.ambCool * 0.35, L.ambCool * 0.95, 0.5 + 0.5 * n.y) * albedo * (1.0 - metal * 0.65) * ao;

    vec3 col = direct + rimLight*.45 + fillLight + bounce + hemi;
    if(hit.matId!=MAT_GROUND){
        vec3 r=reflect(rd,n);
        float sky=smoothstep(-.32,.55,r.y);
        float glint=exp(-14.*abs(r.x-.86))*smoothstep(-.4,.2,r.y);
        col+=ao*F0*vec3(.68,.81,1.)*(.025+.23*sky+.72*glint);
        col*=.85+.32*noise3(p*110.);
    }else col*=mix(.32,1.,smoothstep(.14,.46,length(p.xz-GREN_POS.xz)));

    // Soft out-of-focus background falloff on distant gravel — completely eliminates harsh horizon line!
    if (hit.matId == MAT_GROUND) {
        float dist = length(p.xz - vec2(0.0, 0.25));
        float farFade = smoothstep(1.45, 4.10, dist);
        // Also gently soften anything far behind the grenade (negative z)
        float backFade = (1.0-smoothstep(-2.25, -0.35, p.z));
        float blendBg = clamp(max(farFade, backFade * 0.92), 0.0, 1.0);
        col = mix(col, bgCol, blendBg);
    }

    return col;
}

// ----------------------------------------------------------------------------
// Volumetric Smoke Raymarcher (Deep Sculptural Self-Shadow + Golden Mie Rim)
// ----------------------------------------------------------------------------

void marchSmokePlume(
    vec3 ro, vec3 rd, float tMax, float jitter, LightRig L, float t,
    out vec3 outScatter, out float outTrans
) {
    outScatter = vec3(0.0);
    outTrans = 1.0;

    vec2 bounds=intersectBox(ro,rd,vec3(-3.8,.23,-1.55),vec3(1.6,4.,1.55));
    float end=min(tMax,bounds.y);
    float start=bounds.x;
    for(int i=0;i<290;i++){
        if(start>=end||outTrans<.02)break;
        vec3 p=ro+rd*start;
        float s=max(0.,dot(p.xy-VENT_POS.xy,vec2(-.8,.6)));
        float dt=min(end-start,clamp(.0023+.009*s+.11*max(abs(p.z)-s*.73-.09,0.),.005,.05));
        p+=rd*dt*(.5+.09*(jitter-.5));
        start+=dt;
        float rho=field(p,t,false);
        if(rho<.0005)continue;
        float tau=0.,stepL=.019+.021*min(s,1.);
        float path=.0;
        for(int j=0;j<7;j++){
            tau+=field(p+L.keyDir*(path+.5*stepL),t,true)*stepL;
            path+=stepL;stepL*=1.58;
        }
        float sun=exp(-tau*.94)+.31*exp(-tau*.23);
        float sky=field(p+vec3(.03,.152,.07),t,true);
        vec3 scatter=L.ambCool*(.18+.56*exp(-.161*sky))+
            L.keyCol*(.32+.65*hgPhase(dot(rd,L.keyDir),.56)*L.mieBoost)*sun;
        float tr=exp(-rho*dt);
        outScatter+=outTrans*(1.-tr)*scatter;
        outTrans*=tr;
    }
}


// ACES Filmic Tonemapping
// ----------------------------------------------------------------------------

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Main
// ----------------------------------------------------------------------------

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;
    float t = fract(uTime / 3.0);

    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        // ~2.5x macro close-up on plume origin, painted prop & dense swirling smoke folds
        ta = GREN_POS + vec3(-0.25, 0.91, 0.02);
        ro = ta + vec3(-0.52, 0.22, 1.38);
        fl = 1.46;
    } else {
        // Hero photoreal framing matching reference 05.png
        ta = vec3(-0.17, 0.975, 0.0);
        ro = vec3(-0.48, 1.31, 3.52);
        fl = 1.34;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + fl * ww);

    LightRig L = getLightRig(uLightMode);

    // 1. Raymarch solid scene
    float tHit = 12.0;
    bool hitSolid = false;
    HitInfo hit;
    hit.d = 1e5;
    hit.matId = MAT_GROUND;
    hit.aux = 0.0;

    float rayT = 0.05;
    for (int i = 0; i < 220; i++) {
        vec3 p = ro + rd * rayT;
        HitInfo h = mapScene(p);
        if (h.d < 0.00009 * max(1.0, rayT * 0.5)) {
            tHit = rayT;
            hit = h;
            hitSolid = true;
            break;
        }
        rayT += h.d * .48;
        if (rayT > 12.0) break;
    }

    // 2. Shade solid surface or moody backlit background
    vec3 bgCol = evalBackground(rd, uv, L);
    vec3 sceneCol = bgCol;

    if (hitSolid) {
        vec3 p = ro + rd * tHit;
        float eps = (hit.matId == MAT_GROUND) ? 0.0025 : 0.0015;
        vec3 n = calcNormal(p, eps);
        sceneCol = shadeSolid(p, n, rd, hit, L, bgCol, t);
    }

    // 3. Raymarch volumetric smoke plume
    float jitter = ign(gl_FragCoord.xy);
    vec3 smokeLight;
    float smokeTrans;
    marchSmokePlume(ro, rd, tHit, jitter, L, t, smokeLight, smokeTrans);

    vec3 col = sceneCol * smokeTrans + smokeLight;


    // 5. Photographic exposure & ACES filmic tonemapping
    col *= 0.94;
    col = acesToneMap(col);
    col = min(col, vec3(0.985));

    // Gentle edge vignette
    float vig = 1.0 - 0.16 * dot(uv, uv);
    col *= clamp(vig, 0.82, 1.0);

    // Linear -> sRGB with clean dark floor (lumMin >= 2, %black < 2%)
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col = max(col, vec3(0.016));

    // Mode 1: pure neutral grayscale study (R == G == B)
    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(lum);
    }

    fragColor = vec4(col, 1.0);
}
