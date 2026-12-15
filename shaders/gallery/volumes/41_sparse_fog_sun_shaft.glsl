#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-41-sparse-fog-sun-shaft
precision highp float;
precision highp int;

// 41_sparse_fog_sun_shaft.glsl
// Standalone sparse-volume study: a collimated sun shaft crossing two narrow
// domain-warped curling strands of fog separated by a long strictly-empty gap,
// framed by a carved basalt sun-oculus chamber. Includes an analytical optical-depth view.
//
// Standard uniforms:
//   uResolution : viewport dimensions in pixels
//   uTime       : elapsed seconds (seamless 3.0 s loop; hero at t = 1.2)
//   uOpen       : >= 0.5 switches to the analytical optical-depth view
//   uLightMode  : 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
//   uCamMode    : 0 = Hero framing, 1 = ~3.7x Macro on sunlit Strand 1 wisps

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Canonical sparse-volume bounds (2:1:1 aspect, matching 64x32x32 voxel / 16x8x8 brick grid)
const vec3 VOL_MIN = vec3(-2.4, -0.8, -1.2);
const vec3 VOL_MAX = vec3( 2.4,  1.6,  1.2);

// Tight disjoint bounding boxes enclosing Strand 1 and Strand 2 (empty gap in between)
const vec3 B1_MIN = vec3(-2.02, -0.60, -0.56);
const vec3 B1_MAX = vec3(-0.82,  1.45,  0.48);
const vec3 B2_MIN = vec3( 0.82, -0.65, -0.34);
const vec3 B2_MAX = vec3( 2.02,  1.35,  0.70);

// Extinction scale (peak sigma_t in 1/unit)
const float SIGMA_T_MAX = 6.5;

// Collimated sun shaft direction (sample -> sun) and anchor passing through both strands
const vec3 SUN_DIR       = normalize(vec3(-0.96, 0.25, -0.08));
const vec3 SHAFT_ANCHOR  = vec3(-1.42, 0.62, -0.04);
const float SHAFT_RADIUS = 0.52;

// Material IDs for solid stage geometry
const int MAT_FLOOR = 0;
const int MAT_STONE = 1;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins Hash + Jarzynski & Olano pcg3d)
// ----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

vec3 hash33(vec3 p) {
    return vec3(pcg3d(uvec3(ivec3(floor(p)))) >> 8u) * (1.0 / 16777216.0);
}

vec3 quinticFade(vec3 f) {
    return f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
}

float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}

float gradientNoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = quinticFade(f);
    return mix(
        mix(mix(latticeGradDot(i, vec3(0.0, 0.0, 0.0), f), latticeGradDot(i, vec3(1.0, 0.0, 0.0), f), u.x),
            mix(latticeGradDot(i, vec3(0.0, 1.0, 0.0), f), latticeGradDot(i, vec3(1.0, 1.0, 0.0), f), u.x), u.y),
        mix(mix(latticeGradDot(i, vec3(0.0, 0.0, 1.0), f), latticeGradDot(i, vec3(1.0, 0.0, 1.0), f), u.x),
            mix(latticeGradDot(i, vec3(0.0, 1.0, 1.0), f), latticeGradDot(i, vec3(1.0, 1.0, 1.0), f), u.x), u.y),
        u.z
    );
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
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
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(11.3, 23.7);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// Analytical Sparse Fog Density Field (Two Strands + Strictly Empty Gap)
// ----------------------------------------------------------------------------


// The vertical coordinate wraps on a circle so eddies travel up through
// the sampling volume without reversing or crossfading at the loop seam.
float fogDensityCore(vec3 p,float ang,int octaves){
    float side=sign(p.x);
    vec3 q=p-vec3(side*1.42,0.,side*.11+.07);
    float h=p.y+.6;
    float windowY=smoothstep(0.,.43,h)*(1.-smoothstep(1.48,1.95,h));
    float edge=1.-smoothstep(.39,.515,length(q.xz));
    if(windowY*edge<=0.)return 0.;
    float a=(4.2+.43*side)*h-ang+side*1.7;
    vec2 flow=vec2(cos(a),sin(a));
    vec2 axis=.128*flow+vec2(.059*sin(a*2.+p.y),.052*cos(a*2.-p.y));
    vec2 r=q.xz-axis;
    vec3 v=vec3(q.x*3.6+side*8.,flow.x*.89+q.z*1.2,flow.y*.9+q.z*2.9);
    float w=gradientNoise3(v);
    float k=gradientNoise3(v.yzx*1.68+1.65*w);
    r+=vec2(w*.31+k*.12,k*.12-w*.16);
    float radius=length(r);
    float scale=.14+.086*h;
    float env=windowY*edge*(1.-smoothstep(.03,scale*1.55,radius));
    if(env<=.001)return 0.;
    float fold=radius+.065*k+.035*w;
    if(octaves>2){
        vec3 z=v*3.9+vec3(1.6*k,1.3*w,fold*14.);
        fold+=.044*gradientNoise3(z)+.018*gradientNoise3(z.yzx*2.45);
    }
    float veil=1.-smoothstep(.002,.032,abs(fold-scale*.72));
    float tendril=1.-smoothstep(.002,.023,abs(fold-scale*.42+.081*w));
    return SIGMA_T_MAX*env*(.045+1.62*veil+.73*tendril+.18*smoothstep(-.2,.3,w));
}

float fogDensity(vec3 p, float ang) {
    return fogDensityCore(p, ang, 3);
}

float fogDensityShadow(vec3 p, float ang) {
    return fogDensityCore(p, ang, 2);
}

// ----------------------------------------------------------------------------
// Stage Geometry SDF (Basalt Chamber + Stepped Oculus Collar + Receiving Pier)
// ----------------------------------------------------------------------------

float sdCylinderRay(vec3 p, vec3 o, vec3 dir, float r) {
    vec3 d = p - o;
    vec3 perp = d - dir * dot(d, dir);
    return length(perp) - r;
}

vec2 mapStage(vec3 p) {

    float f=p.y+.83;
    float bore=sdCylinderRay(p,SHAFT_ANCHOR,SUN_DIR,SHAFT_RADIUS);
    float wall=max(abs(p.x+2.54)-.06,-bore);
    wall=min(wall,max(abs(bore-.065)-.059,abs(p.x+2.45)-.06)-.008);
    wall=min(wall,max(abs(bore-.178)-.034,abs(p.x+2.47)-.035)-.007);
    float right=2.48-p.x;

    float rear=p.z+2.76;
    float bay=abs(mod(p.x+.73,1.46)-.73);
    float pillar=max(bay-.19,p.z+2.14)-.018;
    float foot=max(max(bay-.29,p.z+2.04),p.y+.56)-.02;
    float stone=min(min(wall,right),min(rear,min(pillar,foot)));
    return f<stone?vec2(f,0.):vec2(stone,1.);
}

vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapStage(p + k.xyy * eps).x +
        k.yyx * mapStage(p + k.yyx * eps).x +
        k.yxy * mapStage(p + k.yxy * eps).x +
        k.xxx * mapStage(p + k.xxx * eps).x
    );
}

vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / mix(rd, mix(vec3(-1e-6),vec3(1e-6),greaterThanEqual(rd,vec3(0))), lessThan(abs(rd), vec3(1e-6)));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tSmall = min(t0, t1);
    vec3 tBig   = max(t0, t1);
    float tNear = max(max(tSmall.x, tSmall.y), tSmall.z);
    float tFar  = min(min(tBig.x, tBig.y), tBig.z);
    return vec2(tNear, tFar);
}

// ----------------------------------------------------------------------------
// Lighting Rig & Sun Shaft Profile
// ----------------------------------------------------------------------------

struct LightRig {
    vec3 keyDir;
    vec3 keyCol;
    vec3 ambCool;
    vec3 ambWarm;
    float shaftActive;
};

LightRig getLightRig(int mode) {
    LightRig L;
    if (mode == 2) {
        L.keyDir = normalize(vec3(-0.46, 0.16, 0.87));
        L.keyCol = vec3(4.0, 2.9, 1.65);
        L.ambCool = vec3(0.07, 0.10, 0.16);
        L.ambWarm = vec3(0.16, 0.11, 0.06);
        L.shaftActive = 0.0;
    } else if (mode == 3) {
        L.keyDir = normalize(vec3(-0.22, 0.28, -0.93));
        L.keyCol = vec3(4.4, 3.4, 2.2);
        L.ambCool = vec3(0.06, 0.09, 0.15);
        L.ambWarm = vec3(0.15, 0.10, 0.07);
        L.shaftActive = 0.0;
    } else if (mode == 1) {
        L.keyDir = SUN_DIR;
        L.keyCol = vec3(3.6);
        L.ambCool = vec3(0.11);
        L.ambWarm = vec3(0.11);
        L.shaftActive = 1.0;
    } else {
        L.keyDir = SUN_DIR;
        L.keyCol = vec3(5.0, 2.8, 1.19);
        L.ambCool = vec3(0.063, 0.124, 0.164);
        L.ambWarm = vec3(0.18, 0.125, 0.07);
        L.shaftActive = 1.0;
    }
    return L;
}

float sunShaftMask(vec3 p, float ang) {
    vec3 d = p - SHAFT_ANCHOR;
    float along = dot(d, -SUN_DIR);

    float r=length(d-SUN_DIR*dot(d,SUN_DIR));
    float penumbra=.012+.012*max(0.,along+1.);
    return 1.-smoothstep(SHAFT_RADIUS-penumbra,SHAFT_RADIUS+penumbra,r);
}

float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}

float calcSolidShadow(vec3 p, vec3 lDir) {
    float res = 1.0;
    float t = 0.03;
    for (int i = 0; i < 30; i++) {
        float h = mapStage(p + lDir * t).x;
        if (h < 0.002) return 0.0;
        res = min(res, 12.0 * h / t);
        t += max(h, 0.025);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

// High-resolution local + upstream cross-strand optical depth along lDir
float marchLightTau(vec3 p, vec3 lDir, float ang) {
    vec2 box = intersectBox(p, lDir, VOL_MIN, VOL_MAX);
    float tEnd = box.y;
    if (tEnd <= 0.0) return 0.0;

    float tau = 0.0;
    float sPrev = 0.0;
    float sDist = 0.036;
    for (int j = 0; j < 6; j++) {
        if (sPrev >= tEnd) break;
        float sNext = min(sDist, tEnd);
        float mid = 0.5 * (sPrev + sNext);
        tau += fogDensityShadow(p + lDir * mid, ang) * (sNext - sPrev);
        sPrev = sNext;
        sDist *= 1.68;
    }

    // Upstream Strand 1 shadow onto Strand 2 or air in the gap
    if (lDir.x < -0.15 && p.x > -0.82) {
        float tx0 = (-0.82 - p.x) / lDir.x;
        float tx1 = (-2.02 - p.x) / lDir.x;
        float lo = max(sPrev, min(tx0, tx1));
        float hi = min(tEnd, max(tx0, tx1));
        if (hi > lo) {
            float ds = (hi - lo) / 6.0;
            for (int k = 0; k < 6; k++) {
                vec3 q = p + lDir * (lo + (float(k) + 0.5) * ds);
                tau += fogDensityShadow(q, ang) * ds;
            }
        }
    }
    return tau;
}

// Upstream volumetric shadow onto solid surfaces (floor / right pier)
float marchSolidVolShadow(vec3 p, vec3 lDir, float ang) {
    vec2 box = intersectBox(p, lDir, VOL_MIN, VOL_MAX);
    float tStart = max(0.0, box.x);
    float tEnd   = box.y;
    if (tStart >= tEnd) return 1.0;

    float ds = (tEnd - tStart) / 64.0;
    float tau = 0.0;
    for (int i = 0; i < 64; i++) {
        vec3 q = p + lDir * (tStart + (float(i) + 0.5) * ds);
        if (abs(q.x) <= 0.82) continue;
        tau += fogDensityShadow(q, ang) * ds;
    }
    return exp(-tau);
}

// ----------------------------------------------------------------------------
// Surface & Background Shading
// ----------------------------------------------------------------------------

vec3 shadeSolid(vec3 p, vec3 n, vec3 rd, int matId, LightRig L, vec3 bgCol, float ang) {

    bool floorHit=matId==0;
    vec2 q=floorHit?p.xz:(abs(n.x)>.5?p.zy:p.xy);
    float bore=sdCylinderRay(p,SHAFT_ANCHOR,SUN_DIR,SHAFT_RADIUS);
    float grain=fbm2(q*7.1)+.34*fbm2(q*51.);
    float pits=noise2(q*143.);
    vec2 grid=q*vec2(.87,1.72);
    grid.x+=floor(grid.y)*.5;
    vec2 seam=abs(fract(grid+.003*grain)-.5);
    float joint=smoothstep(.479,.501,max(seam.x,seam.y)+.022*(pits-.5));
    if(p.x< -2.35 && bore<.23)joint=0.;
    float stone=clamp(1.6*grain-.44+.48*pits,.16,1.65)*(1.-.74*joint);
    float sideAO=smoothstep(.0,.63,2.48-abs(p.x));
    float ao=(.22+.78*smoothstep(-.83,-.38,p.y+float(floorHit)))*(.36+.64*smoothstep(-2.76,-1.65,p.z));
    if(floorHit)ao*=.28+.72*sideAO;
    vec3 col=vec3(.011,.022,.034)*stone*ao*(.75+.25*n.y);
    col*=.37+.63*smoothstep(-2.8,-.3,p.z);
    float mask=mix(.055,sunShaftMask(p,ang),L.shaftActive);
    float diff=max(dot(n,L.keyDir),0.);
    if(mask*diff>.001){
        float tr=marchSolidVolShadow(p,L.keyDir,ang);
        if(L.shaftActive<.5)tr*=calcSolidShadow(p+.009*n,L.keyDir);
        col+=L.keyCol*.195*stone*mask*diff*tr;
    }
    if(p.x< -2.32){
        col+=L.keyCol*stone*(.56*exp(-24.*abs(bore))+.033*exp(-4.*abs(bore)))*(.2+.8*L.shaftActive);
    }

    return col;
}

// ----------------------------------------------------------------------------
// Volumetric Raymarcher (Disjoint Strand Marching + Multi-Sample Shaft Trace)
// ----------------------------------------------------------------------------

void marchStrandBox(vec3 ro, vec3 rd, float tStart, float tEnd, LightRig L, float ang,
                    float phaseWeight, inout vec3 outScatter, inout float outTrans) {
    if (tStart >= tEnd || outTrans < 0.018) return;
    int steps = (uCamMode == 1) ? 208 : 116;
    float ds = (tEnd - tStart) / float(steps);
    float ridgeDelta = (uCamMode == 1) ? 0.028 : 0.050;
    float ridgeGain = (uCamMode == 1) ? 0.22 : 0.16;

    for (int i = 0; i < 208; i++) {
        if (i >= steps || outTrans < 0.018) break;
        float t = tStart + (float(i) + 0.5) * ds;
        vec3 p = ro + rd * t;

        float sigma = fogDensity(p, ang);
        if (sigma <= 0.0005) continue;

        float shaft = mix(1.0, sunShaftMask(p, ang), L.shaftActive);
        float tauL = marchLightTau(p, L.keyDir, ang);
        float T_direct = exp(-tauL * 1.45);
        float T_multi  = 0.22 * exp(-tauL * 0.42);
        float powder   = 1.0 - 0.64 * exp(-sigma * 0.36);

        float dLight = fogDensityShadow(p + L.keyDir * ridgeDelta, ang);
        float ridgeSlope = clamp((sigma - dLight) * ridgeGain + 0.56, 0.30, 1.48);

        float skyFill = 0.36 + 0.64 * clamp((p.y - VOL_MIN.y) / (VOL_MAX.y - VOL_MIN.y), 0.0, 1.0);
        vec3 direct = (L.shaftActive>.5?1.:.48)*L.keyCol * shaft * (T_direct + T_multi) * powder * ridgeSlope * phaseWeight * .81;
        vec3 ambient = L.ambCool * (1.22 * skyFill) + L.ambWarm * 0.18 * (1.0 - skyFill);

        vec3 fogAlbedo = vec3(0.84, 0.86, 0.90);
        vec3 S = fogAlbedo * (direct + ambient);

        float stepT = exp(-sigma * ds);
        outScatter += outTrans * (1.0 - stepT) * S;
        outTrans *= stepT;
    }
}

// 12-substep chord + 16-step upstream Strand-1 density trace for razor-sharp god-ray streaks
vec3 evalShaftAirChord(vec3 ro, vec3 rd, float tMax, LightRig L, float ang, float phaseWeight) {
    if (L.shaftActive < 0.5 || uCamMode == 1) return vec3(0.0);

    vec2 volSpan = intersectBox(ro, rd, vec3(-2.48,-.83,-1.2),vec3(2.48,1.6,1.2));
    float v0 = max(0.0, volSpan.x);
    float v1 = min(volSpan.y, tMax);
    if (v0 >= v1) return vec3(0.0);

    vec3 oc = ro - SHAFT_ANCHOR;
    vec3 ocP = oc - SUN_DIR * dot(oc, SUN_DIR);
    vec3 rdP = rd - SUN_DIR * dot(rd, SUN_DIR);
    float a = dot(rdP, rdP);
    float R = SHAFT_RADIUS * 1.12;
    if (a < 1e-6) return vec3(0.0);

    float b = dot(ocP, rdP);
    float c = dot(ocP, ocP) - R * R;
    float disc = b * b - a * c;
    if (disc <= 0.0) return vec3(0.0);

    float sq = sqrt(disc);
    float t0 = max(v0, (-b - sq) / a);
    float t1 = min(v1, (-b + sq) / a);
    if (t0 >= t1) return vec3(0.0);

    float dsChord = (t1 - t0) / 12.0;
    vec3 accum = vec3(0.0);
    for (int s = 0; s < 12; s++) {
        vec3 pSub = ro + rd * (t0 + (float(s) + 0.5) * dsChord);
        float shaft = sunShaftMask(pSub, ang);
        if (shaft <= 0.01) continue;

        float tauUp = 0.0;
        if (pSub.x > -2.02) {
            float tx0 = (-0.82 - pSub.x) / SUN_DIR.x;
            float tx1 = (-2.02 - pSub.x) / SUN_DIR.x;
            float lo = max(0.0, min(tx0, tx1));
            float hi = max(tx0, tx1);
            if (hi > lo) {
                float ds = (hi - lo) / 16.0;
                for (int k = 0; k < 16; k++) {
                    tauUp += fogDensity(pSub + SUN_DIR * (lo + (float(k) + 0.5) * ds), ang) * ds;
                }
            }
        }
        float rayVis = exp(-tauUp * 1.46) * shaft;
        if(pSub.x>.82) {
            float extent=min(1.2,pSub.x-.82);
            float secondTau=0.;
            for(int j=0;j<9;j++){
                float t=(max(0.,pSub.x-2.02)+extent*(float(j)+.5)/9.)/(-SUN_DIR.x);
                secondTau+=fogDensityShadow(pSub+t*SUN_DIR,ang);
            }
            rayVis*=exp(-secondTau*extent/(-9.*SUN_DIR.x));
        }
        accum += L.keyCol * rayVis * (0.061 * phaseWeight * dsChord);
    }
    return accum;
}

void marchFog(vec3 ro, vec3 rd, float tMax, LightRig L, float ang,
              out vec3 outScatter, out float outTrans) {
    outScatter = vec3(0.0);
    outTrans = 1.0;

    float mu = dot(rd, L.keyDir);
    float phaseFwd  = phaseHG(mu, 0.68);
    float phaseBack = phaseHG(mu, -0.22);
    float phaseWeight = 0.38 + 2.1 * mix(phaseBack, phaseFwd, 0.68);

    vec2 s1 = intersectBox(ro, rd, B1_MIN, B1_MAX);
    vec2 s2 = intersectBox(ro, rd, B2_MIN, B2_MAX);
    float a1 = max(0.0, s1.x), b1 = min(s1.y, tMax);
    float a2 = max(0.0, s2.x), b2 = min(s2.y, tMax);

    if (a1 <= a2) {
        marchStrandBox(ro, rd, a1, b1, L, ang, phaseWeight, outScatter, outTrans);
        marchStrandBox(ro, rd, a2, b2, L, ang, phaseWeight, outScatter, outTrans);
    } else {
        marchStrandBox(ro, rd, a2, b2, L, ang, phaseWeight, outScatter, outTrans);
        marchStrandBox(ro, rd, a1, b1, L, ang, phaseWeight, outScatter, outTrans);
    }

    outScatter += evalShaftAirChord(ro, rd, tMax, L, ang, phaseWeight) * mix(0.35, 1.0, outTrans);
}

// ----------------------------------------------------------------------------
// Analytical Optical-Depth Diagnostic View (uOpen >= 0.5)
// ----------------------------------------------------------------------------

vec3 renderOpticalDepthView(vec3 ro, vec3 rd, float tSolid, float ang) {
    vec2 span = intersectBox(ro, rd, VOL_MIN, VOL_MAX);

    float tau = 0.0;
    float edgeHighlight = 0.0;

    if (span.y > max(0.0, span.x)) {
        vec3 pEnter = ro + rd * max(0.0, span.x);
        vec3 uvw = (pEnter - VOL_MIN) / (VOL_MAX - VOL_MIN);
        vec3 edgeDist = min(uvw, 1.0 - uvw);
        float min2 = min(max(edgeDist.x, edgeDist.y), min(max(edgeDist.y, edgeDist.z), max(edgeDist.x, edgeDist.z)));
        edgeHighlight = (1.0 - smoothstep(0.0, 0.012, min2)) * 0.24;
    }

    vec2 s1 = intersectBox(ro, rd, B1_MIN, B1_MAX);
    float a1 = max(0.0, s1.x), b1 = min(s1.y, tSolid);
    if (a1 < b1) {
        float ds = (b1 - a1) / 64.0;
        for (int i = 0; i < 64; i++) {
            tau += fogDensity(ro + rd * (a1 + (float(i) + 0.5) * ds), ang) * ds;
        }
    }

    vec2 s2 = intersectBox(ro, rd, B2_MIN, B2_MAX);
    float a2 = max(0.0, s2.x), b2 = min(s2.y, tSolid);
    if (a2 < b2) {
        float ds = (b2 - a2) / 64.0;
        for (int i = 0; i < 64; i++) {
            tau += fogDensity(ro + rd * (a2 + (float(i) + 0.5) * ds), ang) * ds;
        }
    }

    float opacity = 1.0 - exp(-tau);
    vec3 c0 = vec3(0.036, 0.048, 0.076);
    vec3 c1 = vec3(0.09, 0.42, 0.58);
    vec3 c2 = vec3(0.88, 0.54, 0.16);
    vec3 c3 = vec3(0.96, 0.94, 0.88);

    vec3 ramp = mix(c0, c1, smoothstep(0.0, 0.28, opacity));
    ramp = mix(ramp, c2, smoothstep(0.28, 0.68, opacity));
    ramp = mix(ramp, c3, smoothstep(0.68, 0.95, opacity));
    ramp += vec3(0.18, 0.26, 0.36) * edgeHighlight * (1.0 - 0.6 * opacity);

    if (uLightMode == 1) {
        float gray = mix(0.055, 0.92, opacity) + edgeHighlight * 0.35;
        return vec3(clamp(gray, 0.04, 0.96));
    }
    return ramp;
}

// ----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz)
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


// Exact slab tests avoid grazing-ray exhaustion along the masonry.
float traceRoom(vec3 ro,vec3 rd){
    float t=14.;
    if(rd.y<0.)t=min(t,(-.83-ro.y)/rd.y);
    if(rd.x>0.)t=min(t,(2.48-ro.x)/rd.x);
    if(rd.z<0.)t=min(t,(-2.76-ro.z)/rd.z);
    for(int i=-1;i<=1;i++){
        vec3 r=ro-vec3(float(i)*1.46,0,0);
        vec2 b=intersectBox(r,rd,vec3(-.208,-1.,-2.76),vec3(.208,10.,-2.122));
        if(b.y>b.x && b.x>0.) t=min(t,b.x);
        b=intersectBox(r,rd,vec3(-.31,-1.,-2.76),vec3(.31,-.54,-2.02));
        if(b.y>b.x && b.x>0.) t=min(t,b.x);
    }
    if(rd.x<0.){
        // Intersection of each finite collar slab with a cylindrical shell.
        vec3 o=ro-SHAFT_ANCHOR;
        vec3 v=rd-SUN_DIR*dot(rd,SUN_DIR);
        o-=SUN_DIR*dot(o,SUN_DIR);
        float A=max(dot(v,v),1e-9), B=dot(v,o), C=dot(o,o);
        for(int j=0;j<3;j++){
            vec4 shell=j==0?vec4(-2.48,-2.6,.52,20.):
                       (j==1?vec4(-2.382,-2.518,.518,.652):vec4(-2.428,-2.512,.657,.739));
            float outer=B*B-A*(C-shell.w*shell.w);
            if(outer<0.)continue;
            float first=max((shell.x-ro.x)/rd.x,(-B-sqrt(outer))/A);
            float last=min((shell.y-ro.x)/rd.x,(-B+sqrt(outer))/A);
            float inner=B*B-A*(C-shell.z*shell.z);
            if(inner>0. && abs(A*first+B)<sqrt(inner))first=(-B+sqrt(inner))/A;
            if(first<=last && first>0.)t=min(t,first);
        }
    }
    if(ro.x+t*rd.x< -2.604)return 14.;
    return t;
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    float phase = fract(uTime / 3.0);
    float ang = TAU * phase;

    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        // ~3.7x macro close-up on Strand 1 sunlit wisps & perforations, cleanly outside VOL_MAX.z = 1.2 and free of oculus glare
        ta = vec3(-1.34, 0.54, -0.02);
        ro = vec3(-1.62, 0.52, 2.04);
        fl = 1.72;
    } else {
        // Hero framing showing stone oculus pier, Strand 1, long empty gap, Strand 2, and receiving pier
        ta = vec3(0.04, 0.36, -0.02);
        ro = vec3(0.10, 0.48, 5.56);
        fl = 1.26;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + fl * ww);

    LightRig L = getLightRig(uLightMode);


    float tSolid=traceRoom(ro,rd);
    bool hit=tSolid<14.;
    int hitMat=rd.y<0. && tSolid==(-.83-ro.y)/rd.y?0:1;

    // 2. Optical-depth diagnostic toggle (uOpen >= 0.5)
    if (uOpen >= 0.5) {
        vec3 odCol = renderOpticalDepthView(ro, rd, tSolid, ang);
        odCol = pow(max(odCol, vec3(0.0)), vec3(1.0 / 2.2));
        if (uLightMode == 1) {
            float g = dot(odCol, vec3(0.2126, 0.7152, 0.0722));
            odCol = vec3(g);
        }
        fragColor = vec4(odCol, 1.0);
        return;
    }

    // 3. Shade solid surface or sky
    vec3 bgCol = L.keyCol*mix(.047,1.15,L.shaftActive);
    vec3 sceneCol = bgCol;
    if (hit) {
        vec3 p = ro + rd * tSolid;
        float eps = (hitMat == MAT_FLOOR) ? 0.0025 : 0.0014;
        vec3 n = hitMat==0?vec3(0,1,0):calcNormal(p, eps);
        sceneCol = shadeSolid(p, n, rd, hitMat, L, bgCol, ang);
        if(hitMat==0){
            vec2 w=p.xz*vec2(3.,19.);
            float slope=.68*(fbm2(w)-.47)+.086*sin(w.y+.51*w.x-ang)+.043*sin(1.74*w.y-w.x-2.*ang);
            vec3 reflectDir=reflect(rd,normalize(vec3(.009*(noise2(w)-.5),1.,.114*slope)));
            vec3 start=p+vec3(0,.002,0); start.x=clamp(start.x,-2.4799,2.4799);
            float t=traceRoom(start,reflectDir);
            vec3 endPt=start+t*reflectDir;
            vec3 reflected=t>=14.?bgCol:shadeSolid(endPt,calcNormal(endPt,.0014),reflectDir,1,L,bgCol,ang);
            vec3 mist; float tr;
            marchFog(start,reflectDir,t,L,ang,mist,tr);
            float fresnel=.021+.979*pow(max(0.,1.+rd.y),5.);
            sceneCol=sceneCol*.28+(mist+tr*reflected)*fresnel*.79;
        }
    }

    // 4. Raymarch sparse volumetric fog strands
    vec3 fogLight;
    float fogTrans;
    marchFog(ro, rd, tSolid, L, ang, fogLight, fogTrans);

    vec3 col = sceneCol * fogTrans + fogLight;
    vec3 toHole=SHAFT_ANCHOR+SUN_DIR*1.1-ro;
    float halo=length(toHole-rd*dot(toHole,rd));
    col+=L.keyCol*.085*exp(-2.6*halo)*L.shaftActive;

    // 5. ACES filmic tonemapping + dark-floor calibration + sRGB gamma
    col = acesToneMap(col * 0.96);
    col = min(col, vec3(0.985));

    float vig = 1.0 - 0.14 * dot(uv, uv);
    col *= clamp(vig, 0.84, 1.0);

    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col = max(col, vec3(0.022));

    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(lum);
    }

    fragColor = vec4(col, 1.0);
}
