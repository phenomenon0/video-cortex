#version 300 es
// Study 31: Tidal Breach Cutaway & Sluice Weir
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-31-tidal-breach-cutaway
// Hash and noise helpers: integer bit-mix hash (inletHash) and David Hoskins Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Tetrahedral SDF normals after Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
//
// 3D geological and hydraulic cutaway specimen (X in [-24, 24], Z in [0, 16], cut face at Z = 0)
// sliced longitudinally through a sinuous tidal salt-marsh inlet and ashlar masonry sluice weir.
// Exposes four subsurface strata (basal marine clay, permeable fluvial sand/gravel, tidal silt/peat,
// and Spartina root-mat marsh turf), ashlar stone weir & cutoff wall, and steel sluice gate with
// guides and twin rising screw stems.
//
// Standard uniforms (renders a balanced hero frame when only uResolution is supplied):
//   uResolution : framebuffer dimensions in pixels
//   uTime       : elapsed seconds (3.0 s seamless loop; hero sampled at t = 1.2)
//   uOpen       : 0.0 = active tidal breach cutaway (open sluice, rushing bore wave, meniscus
//                       waterline, continuous phreatic saturation curve, scoured plunge pool,
//                       turbid suspended-sediment plume, and prograding foreset sandbar lobe)
//                 1.0 = closed-gate zero-state fixture (unmodified canonical inletBed(p), closed
//                       steel gate seated on sill, static upstream headwater, dry downstream channel)
//   uLightMode  : 0 = Hero coastal estuary sun, 1 = Neutral Grayscale (strict R == G == B),
//                 2 = Low-angle Grazing, 3 = Backlit
//   uCamMode    : 0 = Hero 3/4 cutaway framing, 1 = Macro close-up on sluice sill, meniscus
//                 waterline, saturation line, and sediment front
//   uTide       : optional tidal stage offset in [-1, 1] (default 0.0)
//   uDebug      : 0 = final shaded image, 1 = surface normals, 2 = water/saturation/sediment mask

precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform float uTide;
uniform int uDebug;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 140.0;

const vec3 BLOCK_MIN = vec3(-24.0, -5.20, 0.0);
const vec3 BLOCK_MAX = vec3( 24.0,  6.1, 16.0);

// Defined for both rising and falling intervals.
float ramp(float a,float b,float x){
    float f=clamp((x-a)/(b-a),0.,1.);
    return f*f*(3.-2.*f);
}
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

// ---------------------------------------------------------------------------
// Canonical inlet terrain bed function over X in [-24, 24], Z in [-16, 16]
// ---------------------------------------------------------------------------
float inletHash(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)) + 4096) * uvec2(1597334677u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334677u;
    n ^= n >> 16u;
    return float(n) * (1.0 / 4294967295.0);
}

float inletNoise(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(inletHash(i), inletHash(i + vec2(1.0, 0.0)), f.x),
               mix(inletHash(i + vec2(0.0, 1.0)), inletHash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float inletFbm(vec2 p) {
    const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
    return 0.54 * inletNoise(p) + 0.27 * inletNoise(R * p * 2.03 + 17.0)
         + 0.13 * inletNoise(p * 4.19 - 8.0) + 0.06 * inletNoise(R * p * 8.37);
}

float inletCenterZ(float x) {
    float s = ramp(2.0, 10.0, abs(x));
    return s * (2.6 * sin(0.14 * x) + 1.15 * sin(0.27 * x + 0.7));
}

float inletBed(vec2 p) {
    float zc = inletCenterZ(p.x);
    float distC = abs(p.y - zc);
    float halfW = mix(3.2, 4.1 + 0.65 * sin(0.12 * p.x), ramp(1.8, 7.0, abs(p.x)));
    float bank = ramp(halfW * 0.55, halfW * 1.45, distC);
    float levee = ramp(8.2, 13.8, abs(p.y));
    float slope = mix(-0.68, 0.18, clamp((p.x + 24.0) / 48.0, 0.0, 1.0));
    float channelFloor = slope - 0.34 * (1.0 - bank);
    float marshFlat = 0.24 + 0.42 * bank + 0.78 * levee;
    float micro = (inletFbm(p * 0.22) - 0.5) * 0.18 * (0.35 + 0.65 * bank);
    float bed = mix(channelFloor, marshFlat, bank) + micro;
    float weirX = 1.0 - ramp(1.2, 2.3, abs(p.x));
    float opening = 1.0 - ramp(2.6, 3.5, abs(p.y));
    float sill = -0.36;
    float abutment = 1.65;
    float structure = mix(abutment, sill, opening);
    return mix(bed, structure, weirX);
}

// ---------------------------------------------------------------------------
// Additional procedural helpers (David Hoskins hash + Quilez SDF primitives)
// ---------------------------------------------------------------------------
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

float roundSpeck(vec2 p, float density, float rad) {
    vec2 ip = floor(p);
    vec2 fp = p - ip;
    float h = hash12(ip);
    vec2 ctr = 0.24 + 0.52 * hash22(ip + vec2(17.3, 9.1));
    float d = length(fp - ctr);
    return ramp(rad, rad * 0.25, d) * ramp(1.0 - density, 1.0 - density + 0.08, h);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

vec2 rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + sign(rd + 1e-12) * 1e-8);
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tMin = min(t0, t1);
    vec3 tMax = max(t0, t1);
    float tEnter = max(max(tMin.x, tMin.y), tMin.z);
    float tExit  = min(min(tMax.x, tMax.y), tMax.z);
    return vec2(tEnter, tExit);
}

float loopPhase() {
    return fract(max(uTime, 0.0) / 3.0);
}

float breachActive() {
    return 1.0 - sat(uOpen);
}

// ---------------------------------------------------------------------------
// Sediment front morphology: scour pool + foreset sandbar lobe (uOpen = 0)
// Returns vec2(deltaBedY, barThickness)
// ---------------------------------------------------------------------------
vec2 sedimentDelta(vec2 p) {
    float isOpen = breachActive();
    if (isOpen < 0.001) return vec2(0.0);

    float zc = inletCenterZ(p.x);
    float distC = abs(p.y - zc);
    float chanMask = 1.0 - ramp(1.9, 4.1, distC);
    float morphScale = ramp(0.08, 0.90, isOpen);
    float barFrontX = mix(-5.5, -11.4, morphScale);

    // Scoured plunge pool immediately downstream of masonry apron (X in [-1.9, -6.9])
    float scourX = ramp(-1.75, -2.55, p.x) * (1.0 - ramp(-5.4, -7.2, p.x));
    float scourShape = exp(-sq((p.x + 3.85) / 1.85));
    float scour = -0.68 * (0.45 + 0.55 * scourShape) * scourX * chanMask;
    scour *= 0.86 + 0.14 * inletFbm(p * 0.65 + vec2(3.1, 1.7));

    // Prograding foreset sandbar lobe downstream of scour (advances with uOpen -> 0)
    float barMask = 1.0 - ramp(2.4, 5.2, abs(p.y - max(zc, -1.5)));
    float barUp = ramp(-5.8, -8.2, p.x);
    float barFront = 1.0 - ramp(barFrontX, barFrontX - 1.4, p.x);
    float barRidge = 0.80 + 0.20 * sin((p.x + 0.25 * (p.y - zc)) * 3.8);
    // Sediment settles in the channel, tapering before the peat face.
    float bar = 0.34 * barUp * barFront * barMask * barRidge * (1.-ramp(1.08,2.45,p.y));
    bar *= 0.85 + 0.25 * inletFbm(p * 0.85 + vec2(11.0, 4.2));

    return vec2((scour + bar) * morphScale, bar * morphScale);
}

float evalBed(vec2 p) {
    float base=inletBed(p);
    // Opening extends into the parallel-sided retaining wall.
    if(abs(p.x)<3.7 && p.y>2.6)
        base=mix(base,.49+.63*ramp(4.,10.,p.y)+.16*(inletFbm(p)-.5),breachActive()*ramp(2.6,2.97,p.y));
    float x=p.x,z=p.y;
    float region=breachActive()*ramp(1.85,3.7,abs(x));
    if(region<.001)return base+sedimentDelta(p).x;
    float r=inletFbm(p*.36), k=inletFbm(p*1.8);
    float edge=2.6+1.4*sin(x*.47)+1.3*sin(x*.19+1.)+1.85*(r-.5)+.56*(k-.5);
    float limb=abs(x+7.6+2.3*sin(z*.54)+.6*sin(z*1.53)+1.2*(r-.5));
    float fork=abs(x+4.7+z*.7+sin(z*1.24)+r);
    float creek=min(limb-.85+.056*z,fork-.61+.048*z);
    float bank=ramp(-.65,.53,min(z-edge,creek));
    // Levee ridges enclose a drowned backswamp on the flood side.
    float pan=length(vec2((x-7.4)*.17,(z-9.1)*.34))+.46*(r-.5)+.21*(k-.5);
    float high=ramp(6.,15.,z);
    float marshY=.76+.41*high+.54*(r-.5)+.17*(k-.5);
    marshY-=.84*(1.-ramp(.68,1.12,pan));
    marshY-=.41*exp(-sq((x-10.-1.3*sin(z*.82)-r)/.94))*ramp(9.,6.,z);
    marshY+=.31*exp(-sq((x+5.3)/2.))*ramp(4.,10.,z);
    float floorY=mix(-.86,-.26,ramp(-17.,5.,x))+.12*k+.32*ramp(2.,8.,z);
    float bed=mix(floorY,marshY,bank);
    // Low rubble bench below the return wall.
    float shelf=1.-ramp(1.65,2.71+.46*(k-.5),abs(x));
    bed=mix(bed,.39+.62*ramp(4.,10.,z)+.18*(k-.5),shelf*ramp(2.6,3.,z));
    return mix(base,bed,region)+sedimentDelta(p).x;
}

// ---------------------------------------------------------------------------
// Water surface height & meniscus profile
// Returns -99.0 where channel is dry (e.g. downstream when uOpen == 1.0)
// ---------------------------------------------------------------------------
float waterHeightRaw(vec2 p, float phase) {
    float isOpen = breachActive();
    float tideBias = 0.16 * clamp(uTide, -1.0, 1.0);
    float headY = 0.62 + tideBias;

    // Closed-gate fixture (uOpen = 1.0): static headwater behind gate, dry downstream
    if (isOpen < 0.001) {
        if (p.x > 0.11) {
            return headY;
        }
        return -99.0;
    }

    // Active breach (uOpen = 0.0): drawdown over sill -> supercritical jet -> bore roller
    float headPulse = 0.025 * sin(TAU * phase);
    float upY = headY + headPulse;

    // Smooth drawdown from X = +4.8 down to supercritical throat at X = -1.6
    float drawT = ramp(4.8, -1.7, p.x);
    float throatY = 0.06 + 0.5 * tideBias + 0.02 * sin(TAU * phase - 1.2);
    float preJumpY = mix(upY, throatY, pow(drawT, 1.35));

    // Supercritical plunge into hydraulic jump / tidal bore roller around X in [-4.8, -9.8]
    float jumpRise = ramp(-3.8, -6.6, p.x);
    float boreCrest = 0.36 + 0.45 * tideBias
                    + 0.115 * sin(TAU * phase + p.x * 0.78)
                    + 0.075 * cos(2.0 * TAU * phase + p.x * 1.45);
    // Downstream tail tapers along channel slope, remaining inside incised banks
    float tailSlope = mix(0.28, -0.46, ramp(-7.5, -24.0, p.x)) + 0.35 * tideBias;
    float boreWave = 0.052 * sin(TAU * phase + p.x * 1.35 + 0.45 * p.y)
                   * ramp(-24.0, -5.0, p.x);
    float downY = mix(preJumpY, mix(boreCrest, tailSlope, ramp(-6.8, -13.5, p.x)) + boreWave, jumpRise);

    // Capillary & turbulent wavelets in active breach flow
    float ripple = 0.023 * isOpen * sin(p.x * 4.4 + TAU * phase * 2.0 + 1.8 * inletNoise(p * 0.55))
                 * ramp(10.0, -2.0, p.x);
    float roller=exp(-sq((p.x+5.1+.65*p.y)/2.05))*(1.-ramp(1.5,3.,p.y));
    float curl=inletNoise(p*1.65);
    downY+=ripple+roller*(.066*sin(5.*p.x+2.6*p.y+3.*TAU*phase+curl*3.)+.035*cos(8.3*p.x+4.*TAU*phase+curl*5.));

    // Blend cleanly with closed-gate state when 0 < uOpen < 1 (advancing bore tongue)
    if (isOpen < 0.999) {
        if (p.x > 0.11) {
            return mix(headY, downY, isOpen);
        }
        float boreFrontX = mix(-1.8, -26.5, ramp(0.05, 0.92, isOpen));
        if (p.x < boreFrontX - 1.5) return -99.0;
        float frontDrop = ramp(boreFrontX - 1.2, boreFrontX + 2.4, p.x);
        float tongueY = mix(evalBed(p) - 0.18, downY, frontDrop);
        return mix(-99.0, tongueY, ramp(0.03, 0.14, isOpen));
    }
    return downY;
}

float evalWater(vec2 p) {
    float phase = loopPhase();
    float w = waterHeightRaw(p, phase);
    if (w < -50.0) return w;
    // Crisp capillary meniscus hugging the front cut glass face (Z = 0)
    float meniscus = 0.052 * exp(-max(p.y, 0.0) / 0.095);
    // Meniscus hugging the closed gate face (X = 0.11)
    float gateMen = (1.0 - breachActive()) * 0.042 * exp(-max(p.x - 0.11, 0.0) / 0.08);
    return w + meniscus + gateMen;
}

// ---------------------------------------------------------------------------
// Phreatic / capillary saturation surface satY(vec2 p)
// Continuous across the cutaway from headwater under weir cutoff into downstream
// ---------------------------------------------------------------------------
float evalSaturation(vec2 p) {
    float isOpen = breachActive();
    float tideBias = 0.14 * clamp(uTide, -1.0, 1.0);
    float headSat = 0.66 + tideBias;

    // Steady seepage curve under closed gate (uOpen = 1.0): drops steeply around cutoff wall
    float closedDrop = ramp(2.0, -2.4, p.x);
    float closedDown = mix(-1.68, -2.65, ramp(-2.4, -18.0, p.x)) + 0.22 * tideBias;
    float closedSat = mix(headSat, closedDown, closedDrop);

    // Active breach delayed phreatic curve (uOpen = 0.0):
    // Drops through the masonry cutoff wall, rises slightly under the scoured plunge pool,
    // and lags ~0.6-1.0 m BELOW the prograding foreset sandbar & bore, leaving a crisp
    // unsaturated golden-buff vadose sand/silt lens between surface water and capillary fringe.
    float cutoffDrop = ramp(2.2, -1.6, p.x);
    float poolHump = 0.28 * exp(-sq((p.x + 3.8) / 2.1));
    float downPhreatic = mix(-1.05, -2.15, ramp(-4.5, -24.0, p.x)) + poolHump + 0.24 * tideBias;
    float activeSat = mix(headSat, downPhreatic, cutoffDrop);

    // Subtle infiltration advance with gate opening progression
    float frontReach = mix(-2.2, -25.0, ramp(0.08, 0.95, isOpen));
    float infilAdvance = ramp(frontReach - 2.0, frontReach + 4.0, p.x);
    float s = mix(closedSat, mix(closedSat, activeSat, infilAdvance), isOpen);

    // Slight natural lateral rise toward saturated marsh peat banks
    float zc = inletCenterZ(p.x);
    float bankDist = abs(p.y - zc);
    s += 0.14 * ramp(2.6, 9.0, bankDist) * (0.35 + 0.65 * isOpen);
    return s;
}

// ---------------------------------------------------------------------------
// Steel sluice gate, guide frames, bridge beam & twin rising screw stems SDF
// Returns vec2(dist, matId) where matId: 10 = steel gate/frame, 11 = stainless stem/wheel
// ---------------------------------------------------------------------------
vec2 sluiceGateSDF(vec3 p) {
    // Bounding fast-reject outside weir headworks region
    if (abs(p.x) > 1.8 || p.z > 4.2 || p.y < -0.5) {
        return vec2(max(max(abs(p.x) - 1.2, p.z - 3.6), -0.5 - p.y) + 0.2, 10.0);
    }

    float isOpen = breachActive();
    float gateBottom = mix(-0.36, 1.08, isOpen); // seated on -0.36 sill when uOpen=1.0; open at +1.08 when uOpen=0.0
    float gateHeight = 1.92;
    float gateCenterY = gateBottom + 0.5 * gateHeight;

    // Steel sluice leaf spanning Z in [.04, 2.60] between the guide webs
    vec3 pg = p - vec3(0.0, gateCenterY, 1.32);
    float dLeaf = sdBox(pg, vec3(0.11, 0.5 * gateHeight, 1.28));

    // Horizontal steel stiffener ribs on downstream face (X = -0.14)
    float ribY = mod(p.y - gateBottom, 0.48) - 0.24;
    float dRibs = sdBox(vec3(p.x + 0.16, ribY, p.z - 1.32), vec3(0.07, 0.036, 1.27));
    dRibs = max(dRibs, abs(p.y - gateCenterY) - (0.5 * gateHeight - 0.08));
    float dGate = min(dLeaf, dRibs);

    // Deep cheek channel with 30 mm lateral running clearance
    vec3 a=p-vec3(0.,1.64,2.9);
    float dGuide=max(sdBox(a,vec3(.35,2.05,.34)),-sdBox(a+vec3(.06,0,.33),vec3(.20,2.1,.20)));
    vec3 b=p-vec3(0,3.48,1.59);
    float beam=min(sdBox(b,vec3(.145,.19,1.64)),sdBox(vec3(b.x,abs(b.y)-.173,b.z),vec3(.39,.045,1.64)));
    // Section passes through the near guide. Flanges retain the sliding leaf.
    vec3 rail=p-vec3(0.,1.64,0.);
    float nearGuide=sdBox(vec3(rail.x+.06,rail.y,rail.z),vec3(.318,2.05,.155));
    nearGuide=max(nearGuide,-sdBox(rail+vec3(.06,0.,.0),vec3(.20,2.2,.25)));
    float shoe=sdBox(vec3(abs(p.x+.06)-.304,p.y+.29,p.z),vec3(.10,.081,.205));
    dGuide=min(dGuide,min(min(nearGuide,shoe),sdBox(rail+vec3(.06,0.,0.),vec3(.31,2.05,.029))));
    float footBolt=sdCylinderY(vec3(p.x+.36,p.y+.164,p.z-.105),.044,.072);
    dGuide=min(dGuide,footBolt);
    float dSteel=min(min(dGate,dGuide),beam);
    float endRib=sdBox(vec3(p.x+.165,p.y-gateCenterY,abs(p.z-1.28)-1.),vec3(.065,.945,.056));
    dSteel=min(dSteel,endRib);

    vec3 shaft=vec3(p.x,p.y-3.96,abs(p.z-1.35)-.87);
    float dStem=sdCylinderY(shaft+vec3(0.,3.96-gateBottom-3.22,0.),.068,1.33);
    float hub=sdCylinderY(shaft+vec3(0,.24,0),.185,.119);
    float rim=sdTorusY(shaft,vec2(.405,.049));
    float spokes=sdBox(vec3(max(abs(shaft.x),abs(shaft.z)),shaft.y,min(abs(shaft.x),abs(shaft.z))),vec3(.40,.037,.036));
    float boss=sdCylinderY(shaft,.12,.149);
    float nut=sdCylinderY(shaft-vec3(0,.14,0),.092,.047);
    float clampBolt=sdCylinderY(vec3(abs(shaft.x)-.265,shaft.y+.175,abs(shaft.z)-.155),.045,.049);
    // Hub mounting plate, retained bearings and rod-end seat on the leaf.
    float plate=sdBox(shaft+vec3(.0,.226,0.),vec3(.351,.038,.241));
    vec3 seat=shaft+vec3(0.,3.96-gateBottom-1.905,0.);
    float clevis=min(sdBox(seat,vec3(.162,.051,.156)),sdCylinderY(seat,.113,.096));
    dSteel=min(dSteel,min(plate,clevis));
    float crownNut=sdCylinderY(shaft-vec3(0.,.167,0.),.081,.032);
    float dStemAll=min(min(dStem,hub),min(boss,min(nut,clampBolt)));
    vec3 riv=vec3(p.x+.23,mod(p.y-gateBottom,.48)-.24,abs(p.z-1.28)-1.);
    float bolt=max(length(riv)-.048,abs(p.y-gateCenterY)-.86);
    dStemAll=min(dStemAll,min(crownNut,bolt));
    float collar=sdCylinderY(shaft+vec3(0.,.128,0.),.145,.055);
    if(collar<min(dStemAll,dSteel))return vec2(collar,13.);
    if(min(rim,spokes)<min(dSteel,dStemAll))return vec2(min(rim,spokes),12.);
    if (dStemAll < dSteel) return vec2(dStemAll, 11.0);
    return vec2(dSteel, 10.0);
}

// ---------------------------------------------------------------------------
// Combined solid SDF inside cutaway block
// ---------------------------------------------------------------------------
// Shared placement for the solid riprap and its diffuse contact shadow.
vec3 toeStone(float station,int i,out vec2 r){
    float row=float(i/3);
    float id=floor(station/.75)+float(i%3)-1.;
    r=hash22(vec2(id,41.+row));
    float z=.75*(id+.1+.79*r.x);
    float toe=ramp(6.1,4.3,z);
    float pocket=exp(-sq((z-6.8)/.68));
    float radius=(.16+.30*r.y)*(.02+1.18*toe+.73*pocket)*mix(1.,.69,row);
    if(radius<.072 || z<2.97 || z>8.2)return vec3(0.);
    float x=-1.43-.39*r.x-(.24+.48*toe)*row+.13*sin(4.1*z);
    return vec3(x,z,radius);
}

vec2 mapSolid(vec3 p) {
    float bedH = evalBed(p.xz);
    float groundID=1.;
    float dBed = (p.y - bedH) * 0.59;
    if(abs(p.x)>2.28 && bedH>.61 && dBed<.39){
        float colony=inletFbm(.54*p.xz);
        float wet=ramp(.61,.91,bedH);
        float rise=max(0.,p.y-bedH);
        float exposure=inletNoise(p.xz*.26+3.);
        float pocket=ramp(.20,.55,colony+.28*(exposure-.5));
        float suit=wet*ramp(2.28,2.89,abs(p.x))*(.16+.84*pocket);
        float wind=breachActive()*.044*sin(TAU*loopPhase()+.9*p.x+.6*p.z);
        vec2 root=p.xz+vec2(.21+wind+.69*(colony-.5),.55*(exposure-.5))*rise;
        float tufts=inletNoise(root*vec2(3.8,3.1)+colony);
        vec2 reed=root*vec2(21.,14.)+vec2(.73,.48)*inletNoise(root*4.);
        float spire=ramp(.36,.82,inletNoise(reed));
        float edgeWet=exp(-sq((bedH-.82)/.17));
        float crown=suit*(.063+.354*tufts)*(.43+.76*exposure)*(1.-.31*edgeWet);
        crown*=1.-.34*ramp(.54,.76,inletNoise(root*.92+7.));
        float tips=crown*(.29+.71*spire);
        float blades=(p.y-bedH-tips)*mix(.59,.31,ramp(0.,.065,crown));
        if(tips>.012 && blades<dBed)return vec2(blades,6.);
        dBed=min(dBed,blades);
    }

    // Apron cut flush with sill
    if (abs(p.x) < 2.8 && abs(p.z) < 3.6) {
        float dApron = sdBox(p - vec3(-1.35, -0.55, 0.0), vec3(0.92, 0.19, 2.90));
        dBed = min(dBed, dApron);
    }
    // Angular pitched stone along the eroding downstream return
    if(p.x< -1.08 && p.x> -3.25 && p.z<10. && p.z>1.91){
        float bankDist=20.;
        for(int i=0;i<6;i++){
            vec2 r;
            vec3 rock=toeStone(p.z,i,r);
            float x=rock.x,z=rock.y,radius=rock.z;
            if(radius<=0.)continue;
            vec3 v=p-vec3(x,.45+.63*ramp(4.,10.,z)+.073*radius,z);
            v.x+=v.z*(r.y-.4);
            v.y+=(.62*r.x-.28)*v.x+.35*(r.y-.5)*v.z;
            float stone=max(length(v*vec3(.92,1.,1.13))-.98*radius,max(abs(v.y)-.69*radius,abs(v.x+.41*v.z)-radius*.86));
            stone=max(stone,.74*v.z-.55*v.x+.37*v.y-radius*.66);
            bankDist=min(bankDist,max(stone,2.65-p.z));
        }
        if(bankDist<dBed){ dBed=bankDist; groundID=7.; }
    }

    if(abs(p.x)<3. && p.z>1.8){
        float wall=sdBox(p-vec3(0,.39,9.51),vec3(1.18,1.17,6.51))-.045;
        vec3 c=vec3(abs(p.x)-.65,p.y-1.696,mod(p.z-.0,1.)-.5);
        float cope=max(sdBox(c,vec3(.62,.108,.465))-.026,2.91-p.z);
        float pier=sdBox(p-vec3(0.,.78,3.62),vec3(1.36,1.42,.66))-.045;
        float cap=sdBox(p-vec3(0.,2.28,3.62),vec3(1.46,.11,.757))-.03;
        float d=min(min(wall,cope),min(pier,cap));
        if(d<dBed && d<sluiceGateSDF(p).x)return vec2(d,4.);
    }
    vec2 g = sluiceGateSDF(p);
    if (g.x < dBed) return g;
    return vec2(dBed, groundID);
}

float mapSolidDist(vec3 p) {
    return mapSolid(p).x;
}

vec3 calcSolidNormal(vec3 p, float t) {
    float eps = max(0.0025, 0.00045 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapSolidDist(p + k.xyy * eps) +
        k.yyx * mapSolidDist(p + k.yyx * eps) +
        k.yxy * mapSolidDist(p + k.yxy * eps) +
        k.xxx * mapSolidDist(p + k.xxx * eps)
    );
}

// ---------------------------------------------------------------------------
// Lighting, Sky, & ACES Filmic Transform (Stephen Hill fit)
// ---------------------------------------------------------------------------
vec3 aces(vec3 x) {
    const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
    const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
    vec3 v = m1 * x;
    vec3 a = v * (v + 0.0245786) - 0.000090537;
    vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
    return clamp(m2 * (a / b), 0.0, 1.0);
}

vec3 sunDirection() {
    if (uLightMode == 1) return normalize(vec3(0.45, 0.72, -0.52));
    if (uLightMode == 2) return normalize(vec3(-0.95, 0.12, -0.28));
    if (uLightMode == 3) return normalize(vec3(-0.32, 0.28, 0.90));
    return normalize(vec3(-.79,.51,-.48));
}

vec3 skyEnv(vec3 rd, vec3 sun) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float y = clamp(rd.y, -0.2, 1.0);
    float s = max(dot(rd, sun), 0.0);

    vec3 zenith  = mix(vec3(0.11, 0.24, 0.42), vec3(0.24), neutral);
    vec3 horiz   = mix(mix(vec3(0.60, 0.68, 0.75), vec3(0.95, 0.76, 0.56), pow(s, 2.2)),
                       vec3(0.48), neutral);
    if (uLightMode == 2) {
        zenith = vec3(0.09, 0.16, 0.30);
        horiz  = mix(vec3(0.48, 0.52, 0.58), vec3(1.05, 0.68, 0.36), pow(s, 1.8));
    } else if (uLightMode == 3) {
        zenith = vec3(0.08, 0.15, 0.28);
        horiz  = mix(vec3(0.42, 0.50, 0.60), vec3(1.12, 0.86, 0.58), pow(s, 2.0));
    }

    vec3 c = mix(horiz, zenith, pow(sat(y), 0.52));
    // Soft coastal cloud wisps above horizon
    if (y > 0.01) {
        vec2 q = rd.xz / (y + 0.12);
        float cl = inletFbm(q * 0.42 + vec2(4.0, 9.0));
        float vapor = ramp(0.48, 0.74, cl) * ramp(0.01, 0.18, y);
        vec3 clCol = mix(vec3(0.76, 0.79, 0.82), vec3(0.60), neutral)
                   + mix(vec3(0.32, 0.22, 0.12), vec3(0.16), neutral) * pow(s, 3.0);
        c = mix(c, clCol, vapor * 0.55);
    }
    // Lower studio gradient below horizon
    c = mix(mix(vec3(0.09, 0.11, 0.13), vec3(0.12), neutral), c, ramp(-0.18, 0.02, rd.y));
    c += mix(vec3(0.55, 0.38, 0.18), vec3(0.28), neutral) * pow(s, 12.0);
    return c;
}

float softShadow(vec3 p, vec3 l) {
    float res = 1.0;
    float t = 0.08;
    for (int i = 0; i < 32; i++) {
        vec3 q = p + l * t;
        if (q.x < -24.2 || q.x > 24.2 || q.z < -0.2 || q.z > 16.2 || q.y > 5.95) break;
        float h = mapSolidDist(q);
        res = min(res, clamp(8.0 * h / max(t, 1e-4), 0.05, 1.0));
        if (res < 0.055) break;
        t += clamp(h * 0.75, 0.04, 0.48);
    }
    return res;
}

// ---------------------------------------------------------------------------
// Material shading for cutaway cross-section walls, terrain surface, and gate
// ---------------------------------------------------------------------------
float masonryJoint(vec3 p) {
    // Ashlar stone courses around weir (|X| < 2.25)
    float courseH = 0.38;
    float row = floor(p.y / courseH);
    float fy = abs(fract(p.y / courseH) - 0.5);
    float along = (abs(p.z) < 0.08) ? p.x : (p.x + p.z);
    float blockW = 0.78;
    float fx = abs(fract((along + 0.5 * mod(row, 2.0) * blockW) / blockW) - 0.5);
    float jY = 1.0 - ramp(0.43, 0.49, fy);
    float jX = 1.0 - ramp(0.45, 0.495, fx);
    return 1.0 - jY * jX;
}

// Returns vec4(albedo.rgb, roughness) and outputs tweaked normal + saturation factor
vec4 shadeCutawayFace(vec3 p, inout vec3 N, out float satFactor, out float isMasonry) {
    float bedH = evalBed(p.xz);
    float preBed = inletBed(p.xz);
    float barThick = sedimentDelta(p.xz).y;
    float satH = evalSaturation(p.xz);
    float wH = evalWater(p.xz);

    // Delayed subsurface phreatic saturation + thin surface infiltration skin beneath active water
    float deepSat = ramp(satH + 0.16, satH - 0.06, p.y);
    float surfWet = (wH > bedH - 0.02) ? ramp(bedH - 0.10, bedH - 0.01, p.y) : 0.0;
    satFactor = max(deepSat, surfWet * 0.85);
    float capillaryBand = exp(-sq((p.y - satH) / 0.068));

    // Check if inside ashlar masonry weir & deep cutoff key-wall (crisp block-aligned edges)
    float courseH = 0.38;
    float rowIdx = floor(p.y / courseH);
    float rowStagger = 0.22 * (mod(rowIdx, 2.0) - 0.5);
    float inWeirBody = (1.0 - ramp(1.52, 1.58, abs(p.x - rowStagger * 0.35)))
                     * ramp(-2.32, -2.26, p.y);
    float inCutoff   = (1.0 - ramp(0.74, 0.80, abs(p.x)))
                     * ramp(-3.06, -3.00, p.y);
    float inApron    = ramp(-2.30, -2.24, p.x) * (1.0 - ramp(-0.45, -0.39, p.x))
                     * ramp(-0.76, -0.70, p.y) * (1.0 - ramp(2.85, 2.95, abs(p.z)));
    isMasonry = max(max(inWeirBody, inCutoff), inApron);

    vec2 q=p.xy;
    float fine=inletNoise(q*22.);
    float grit=inletFbm(q*5.5);
    float lens=inletFbm(q*vec2(.44,1.35));
    float warp=.29*sin(p.x*.48)+.68*(lens-.5)+.18*(grit-.5);
    float channelFill=exp(-sq((p.x+7.2)/3.))*exp(-sq((p.y+1.55)/1.2));
    float paleo=exp(-sq((p.x+8.2)/2.6))+.8*exp(-sq((p.x-5.1)/3.1));
    float h=p.y-warp+.36*channelFill+.44*paleo;
    float beddingDip=h+.06*grit+.12*inletNoise(q*vec2(1.3,4.));
    float lamina=inletFbm(vec2(q.x*1.51,beddingDip*14.));
    float bedding=inletFbm(vec2(.94*p.x,h*4.2));
    float cut=ramp(-2.52,-2.41,h+.25*bedding-.48*exp(-sq((q.x+5.)/2.)));
    float seams=ramp(.59,.77,bedding)*ramp(.36,.61,lens);
    vec3 clay=mix(vec3(.112,.139,.144),vec3(.37,.34,.264),seams+.21*grit);
    vec3 sand=mix(vec3(.27,.145,.068),vec3(.76,.55,.304),bedding);
    // Sorted gravel lenses, with irregularly rotated and flattened clasts
    float gravel=0.;
    vec2 g=q*vec2(4.3,5.2)+vec2(.6*lens+grit*.35,warp*1.2);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(g)+vec2(i,j);
        vec2 d=g-id-.08-.84*hash22(id+42.);
        vec2 r=hash22(id-13.);
        d.y=(d.y+d.x*(r.y-.5))*(1.1+r.x);
        float size=(.13+.42*r.x)*ramp(.30,.61,lens*.62+bedding*.38+.11*paleo);
        gravel=max(gravel,(1.-ramp(size*.5,size+.09,length(d)))*(.36+.64*r.y));
    }
    sand=mix(sand,vec3(.069,.062,.053),min(1.,1.62*gravel)*(1.-ramp(-2.21,-1.42,h)));
    vec3 peat=mix(vec3(.102,.05,.022),vec3(.268,.159,.08),bedding);
    clay*=.53+.86*lamina;
    sand*=.62+.84*lamina;
    peat+=vec3(.14,.081,.032)*ramp(.48,.74,lamina)*paleo;
    vec3 earth=mix(mix(clay,sand,cut),peat,ramp(-1.34,-1.21,h+.26*lens));
    float pinch=inletFbm(vec2(q.x*.41,h*2.65-.18*p.x));
    float drift=ramp(.54,.7,pinch+.08*grit)*ramp(-3.74,-2.12,h)*(1.-ramp(-1.97,-1.22,h));
    earth=mix(earth,vec3(.58,.373,.161)*(.55+.72*grit),drift*.81);
    float foreset=inletNoise(vec2(p.x*1.6,(p.y-.31*p.x+.06*grit)*11.));
    earth=mix(earth,vec3(.82,.57,.29)*(.62+.49*foreset),ramp(.0,.06,min(barThick,p.y-bedH+barThick)));
    float seam=ramp(.55,.76,lamina)*ramp(.49,.61,lens)*ramp(-4.7,-2.76,h);
    earth=mix(earth,vec3(.71,.481,.213),.45*seam);
    earth*=mix(vec3(1.),vec3(.51,.61,.67),satFactor)+.21*capillaryBand;
    float joint=masonryJoint(p);
    vec3 rock=mix(vec3(.25,.22,.18),vec3(.53,.49,.4),hash12(floor(vec2(p.x/.78+.5*mod(rowIdx,2.),rowIdx))));
    rock*=1.-.67*joint;
    rock*=vec3(1.13,1.04,.94)*(.63+.69*inletNoise(q*15.));
    rock*=1.-.19*ramp(.5,.74,lens);
    earth*=1.16-.26*exp(-abs(abs(p.x)-1.53)*6.)*ramp(-2.85,-2.25,p.y);
    vec3 col=mix(earth,rock,isMasonry)*(.34+.68*grit+.58*fine);
    return vec4(col*(1.07+.22*ramp(-5.,-1.,p.y)),.82);
}

vec4 shadeTerrainTop(vec3 p, float matId, inout vec3 N, out float satFactor) {
    if(abs(matId-7.)<.1){
        satFactor=1.-ramp(.23,.56,p.y);
        float pit=inletFbm((p.xy+p.z*.7)*8.);
        pit*=.39+.61*ramp(.44,.84,p.y);
        pit+=.14*inletNoise((p.xz+p.y)*31.);
        return vec4(mix(vec3(.044,.052,.041),vec3(.205,.181,.142),pit)*(1.-.6*satFactor),.79);
    }
    if(abs(matId-6.)<.1){
        float h=max(0.,p.y-evalBed(p.xz));
        float dry=inletFbm(p.xz*.63)+.16*(ramp(.4,1.55,p.y)-.6);
        vec3 c=mix(vec3(.037,.079,.032),vec3(.303,.197,.063),ramp(.29,.72,dry));
        satFactor=0.;
        N=normalize(vec3(.15,1.,.06)+N*.77);
        return vec4(c*(.33+2.58*h)*(.63+.77*inletNoise(p.xz*11.)),.88);
    }
    if(abs(matId-4.)<.1){
        vec2 uv=abs(N.y)>.68?p.xz:vec2(abs(N.x)>.6?p.z:p.x,p.y);
        uv+=.013*(inletNoise(uv*12.)-.5);
        float row=floor(uv.y/.40);
        vec2 cell=vec2(uv.x/(.79+.23*hash12(vec2(row,7.)))+mod(row,2.)*.5,uv.y/.4);
        float joint=abs(N.y)>.68?0.:ramp(.446,.499,max(abs(fract(cell.x)-.5),abs(fract(cell.y)-.5)));
        float stain=inletFbm(uv*vec2(3.,.94));
        float damp=ramp(1.57,.48,p.y+stain*.41);
        vec3 col=mix(vec3(.086,.071,.052),vec3(.38,.337,.269),.56*hash12(floor(cell))+.44*stain);
        float runoff=inletFbm(uv*vec2(6.,.64));
        col*=.58+.69*inletNoise(uv*15.);
        col*=1.-.55*ramp(.47,.76,runoff)*ramp(2.,1.,p.y);
        col=mix(col,vec3(.069,.087,.041),ramp(.57,.75,stain+.19*damp)*.65);
        float capJoint=abs(fract(p.z)-.5);
        if(N.y>.68 && p.y<2.) col*=1.-.53*ramp(.456,.497,capJoint);
        col*=1.-.43*exp(-sq((p.y-.57-.65*ramp(4.,10.,p.z))/.27));
        float overhang=exp(-abs(p.y-(p.z<4.31?2.14:1.55))*12.);
        col*=1.-.38*overhang;
        col*=1.-.39*exp(-abs(p.x)*1.8)*exp(-abs(p.z-3.)*2.);
        satFactor=damp;
        return vec4(mix(col,vec3(.05,.068,.034),damp*.83)*(1.-.52*joint),.75);
    }
    if (matId > 9.5) {
        // Steel sluice gate / gantry (10) or stainless screw stem / handwheel (11)
        satFactor = 0.0;
        if(matId>12.5)return vec4(.34,.17,.033,.21);
        if(matId>11.5)return vec4(.57,.079,.012,.31);
        if (matId > 10.5) {
            float thread = 0.5 + 0.5 * sin(p.y * 108.0-atan(abs(p.z-1.35)-.87,p.x+.00001));
            N = normalize(N + vec3(0.0, 0.32 * cos(p.y * 108.0-atan(abs(p.z-1.35)-.87,p.x+.00001)), 0.0) * ramp(2.6, 2.8, p.y));
            return vec4(mix(vec3(.045,.051,.057), vec3(.32,.35,.37), thread*.68+.12), 0.18);
        }
        vec2 metalUV=vec2(p.z+.75*p.x,p.y-.41*p.x);
        float rust = ramp(.52,.80,inletFbm(metalUV*vec2(6.,3.)+.36*inletNoise(metalUV*18.)));
        float waterlineRust = ramp(0.65, -0.35, p.y) * 0.45;
        float rivet = roundSpeck(vec2(p.z * 7.5, p.y * 7.5), 0.35, 0.28);
        vec3 steel = mix(vec3(.024,.059,.077), vec3(0.36, 0.18, 0.10), sat(rust * .19 + waterlineRust));
        steel = mix(steel, vec3(0.42, 0.46, 0.50), rivet * 0.015);
        float scale=inletFbm(vec2(p.z+p.x,p.y)*vec2(32.,16.));
        float edge=abs(fract((p.y-mix(-.36,1.08,breachActive()))/.48)-.5);
        float salt=exp(-sq((p.y-.31)/.19));
        steel=mix(steel,vec3(.217,.086,.027),ramp(.732,.90,scale+.09*rust+.15*salt)*(.18+.60*salt+.52*exp(-edge*9.)));
        float along=abs(p.x+.11);
        float lipShade=exp(-edge*9.)*exp(-along*29.);
        steel*=.72+.53*scale-.47*lipShade;
        // Worn polish on the working edges, silt at the foot.
        steel+=vec3(.11,.13,.13)*ramp(.71,.89,scale)*ramp(.12,.21,-p.x);
        steel*=1.-.34*exp(-sq((p.y-.09)/.22));
        return vec4(steel, .24+.16*scale);
    }

    float bedH = evalBed(p.xz);
    float preBed = inletBed(p.xz);
    float barThick = sedimentDelta(p.xz).y;
    float satH = evalSaturation(p.xz);
    float wH = evalWater(p.xz);
    float surfWet = (wH > bedH - 0.02) ? 1.0 : 0.0;
    satFactor = max(ramp(satH + 0.20, satH - 0.06, p.y), surfWet * 0.90);

    // Ashlar weir sill, coping stones & moss-weathered mortar joints
    float weirX = (1.0 - ramp(1.2, 2.3, abs(p.x)))*(1.-ramp(2.6,3.,p.z));
    float joint = masonryJoint(p);
    float stoneVar = hash12(floor(vec2((p.x + p.z) / 0.78, p.y / 0.38)));
    vec3 stone = mix(vec3(0.44, 0.42, 0.39), vec3(0.56, 0.53, 0.47), stoneVar);
    // Coping bevel contrast along top of abutment walls
    float coping = ramp(1.42, 1.62, p.y);
    stone = mix(stone, vec3(0.58, 0.56, 0.52), coping * 0.45);
    float mortarMoss = joint * ramp(0.35, 0.75, inletFbm(p.xz * 2.5));
    stone = mix(stone, vec3(0.16, 0.16, 0.14), joint * 0.78);
    stone = mix(stone, vec3(0.14, 0.22, 0.08), mortarMoss * 0.55);
    // Green tidal algae film near sill waterline & riprap boulders
    float algae = ramp(0.25, -0.55, p.y) * ramp(0.42, 0.74, inletFbm(p.xz * 2.2));
    stone = mix(stone, vec3(0.13, 0.20, 0.09), algae * 0.58 * satFactor);
    stone *= mix(1.0, 0.54, satFactor * 0.75);

    // Marsh vegetation: Spartina tussock clumps, glasswort & tidal wrack line
    float f = inletFbm(p.xz * 1.6);
    float tussock = inletFbm(p.xz * 5.5);
    float grass = ramp(.39,.80,bedH+.21*(f-.5))*(1.-weirX)*ramp(.44,.91,N.y);
    float wrack = inletFbm(p.xz * 0.26);
    vec3 cordgrass = mix(vec3(0.038, 0.085, 0.028), vec3(0.265, 0.20, 0.057), ramp(.29,.77,wrack*.63+f*.37));
    vec3 glasswort = vec3(0.30, 0.12, 0.055);
    vec3 sward = mix(cordgrass, glasswort, ramp(0.56, 0.80, inletFbm(p.xz * 0.12 + 4.0)) * 0.48);
    // Tidal wrack / dried reed line along high-water bank shoulder
    float wrackLine = exp(-sq((preBed - 0.46) / 0.075)) * ramp(0.35, 0.72, inletFbm(p.xz * 2.8));
    sward = mix(sward, vec3(0.24, 0.18, 0.11), wrackLine * 0.52);
    float blades = (inletNoise(vec2(p.x + 0.4 * p.z, p.z) * vec2(32.0, 8.5)) - 0.5) * 0.12;
    sward *= 1.0 + blades * grass;

    // Channel mud, drainage rills, basal gravel lag & rippled foreset sandbar
    float rills = sin((p.z - inletCenterZ(p.x)) * 4.5 + 3.0 * inletFbm(p.xz * 0.8));
    float cobble = roundSpeck(p.xz * 4.5, 0.45, 0.38) * ramp(-0.88, -1.38, bedH);
    vec3 mudDry = mix(vec3(0.125, 0.087, 0.064), vec3(0.235, 0.18, 0.12), f + 0.12 * rills);
    if (barThick > 0.01) {
        float rip = 0.5 + 0.5 * sin(p.x * 5.2 + 1.8 * inletNoise(p.xz * 1.4));
        vec3 barSand = mix(vec3(0.54, 0.44, 0.27), vec3(0.70, 0.58, 0.36), rip * 0.65 + 0.2);
        mudDry = mix(mudDry, barSand, ramp(0.01, 0.08, barThick));
    }
    mudDry = mix(mudDry, vec3(0.25, 0.23, 0.20), cobble * 0.78);
    vec3 mud = mix(mudDry, mudDry * vec3(0.38, 0.35, 0.31), satFactor);

    // Eroded peat scarps retain a wet toe below a fibrous dry cap.
    vec2 scarp=vec2(p.x+p.z*.62,p.y+.041*inletNoise(p.xz*17.));
    float rootlet=inletFbm(scarp*vec2(24.,5.4)+inletNoise(9.*p.xz));
    float roots=ramp(.49,.79,rootlet)*ramp(.21,.71,p.y);
    vec3 cutBank=mix(vec3(.061,.037,.019),vec3(.278,.167,.066),roots);
    cutBank*=.42+1.12*inletNoise(scarp*26.);
    float steep=(1.-ramp(.46,.86,N.y))*ramp(.02,.38,p.y);
    mud=mix(mud,cutBank,steep);
    vec3 natCol = mix(mud, sward*(.48+.57*tussock), grass);
    natCol*=1.-.31*exp(-sq((p.y-wH)/.131));
    if(p.x< -1.09 && p.x> -3.2 && p.z>2.6 && p.z<8.3){
        // Contact under stones embedded in the toe bench.
        float shade=0.;
        for(int i=0;i<6;i++){
            vec2 r;
            vec3 rock=toeStone(p.z,i,r);
            float x=rock.x,z=rock.y,radius=rock.z;
            if(radius<=0.)continue;
            shade=max(shade,exp(-sq(length(p.xz-vec2(x,z))/(1.23*radius))));
        }
        natCol*=1.-.78*shade;
    }
    natCol*=1.-.37*exp(-sq((abs(p.x)-1.28)/.51))*ramp(2.5,3.2,p.z);
    float riprapZone = (breachActive() > 0.05 && p.x < -1.85 && p.x > -2.65 && abs(p.z) < 2.6) ? 1.0 : 0.0;
    vec3 albedo = mix(natCol, stone, max(weirX, riprapZone * 0.85));

    // Tussock/rill/masonry micro-bump
    float bump = (inletNoise(p.xz * 5.5) * 0.8 + tussock * 0.35 * grass) * (1.0 - weirX) - joint * 0.52 * weirX;
    float bumpX = (inletNoise((p.xz + vec2(0.04, 0.0)) * 5.5) * 0.8) * (1.0 - weirX);
    float bumpZ = (inletNoise((p.xz + vec2(0.0, 0.04)) * 5.5) * 0.8) * (1.0 - weirX);
    N = normalize(N + vec3(bump - bumpX, 0.0, bump - bumpZ) * 0.52);

    float rough = mix(mix(0.84, 0.18, satFactor), 0.78, grass);
    rough=mix(rough,.68,steep);
    rough = mix(rough, 0.70, weirX);
    return vec4(albedo, rough);
}

vec3 lightSolid(vec3 p, vec3 N, vec3 V, vec4 mat, float satFactor, float shadow) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    vec3 sun = sunDirection();
    vec3 sunCol = mix(vec3(2.46, 2.03, 1.57), vec3(1.90), neutral);
    if (uLightMode == 2) sunCol = mix(vec3(2.55, 1.62, 0.86), vec3(1.95), neutral);
    if (uLightMode == 3) sunCol = mix(vec3(2.20, 1.75, 1.25), vec3(1.85), neutral);

    vec3 skyAmb = mix(vec3(0.395, 0.502, 0.64), vec3(0.36), neutral);
    vec3 groundBounce = mix(vec3(0.11, 0.10, 0.08), vec3(0.11), neutral);

    float ndl = max(dot(N, sun), 0.0);
    float skyFill = 0.52 + 0.48 * N.y;
    vec3 illum = skyAmb * skyFill + groundBounce * (0.5 - 0.5 * N.y) + sunCol * ndl * shadow;

    // Specular sheen (wet mud, cut damp strata, steel gate)
    vec3 H = normalize(sun + V);
    float rough = clamp(mat.a, 0.12, 0.95);
    float shin = mix(64.0, 8.0, rough);
    float fres = 0.04 + 0.90 * pow(1.0 - sat(dot(N, V)), 5.0);
    float spec = pow(max(dot(N, H), 0.0), shin) * (0.15 + 0.85 * (1.0 - rough));
    vec3 envRefl = skyEnv(reflect(-V, N), sun) * fres * (1.0 - rough) * 0.55;

    float occlude=exp(-sq((abs(p.x)-1.28)/.38))*ramp(2.8,3.2,p.z)*(1.-ramp(.34,1.41,p.y));
    float steel=1.-ramp(.28,.45,mat.a);
    vec3 env=reflect(-V,N);
    float broad=exp(-sq((env.y-.42)/.25))+.31*exp(-sq((env.y+.38)/.069));
    vec3 gleam=vec3(.072,.119,.153)*steel*broad*ramp(1.,1.4,p.y);
    return mat.rgb * illum*(1.-.38*occlude)+gleam + sunCol * spec * fres * shadow * 0.55 + envRefl;
}

// ---------------------------------------------------------------------------
// Suspended-sediment plume density inside the active breach water column
// Returns vec2(turbidity, foamMask)
// ---------------------------------------------------------------------------
vec2 sedimentPlume(vec3 p, float phase) {
    float isOpen = breachActive();
    if (isOpen < 0.001) return vec2(0.0);

    float zc = inletCenterZ(p.x);
    float distC = abs(p.z - zc); // lateral channel confinement in Z
    float chanMask = 1.0 - ramp(1.8, 4.3, distC);

    // Seamless 2-phase domain-warped swirling eddies flowing downstream (-X)
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = .5-.5*cos(TAU*p0);
    float w1 = 1.0 - w0;

    float swirl = 1.2 * (inletFbm(vec2(p.x * 0.45, p.y * 0.9)) - 0.5);
    vec3 q0 = vec3(p.x * 0.82 + p0 * 7.5, p.y * 2.1 - p0 * 1.8 + swirl, p.z * 0.78);
    vec3 q1 = vec3(p.x * 0.82 + p1 * 7.5, p.y * 2.1 - p1 * 1.8 + swirl, p.z * 0.78);
    float n0 = inletFbm(q0.xy + vec2(0.0, q0.z * 1.4));
    float n1 = inletFbm(q1.xy + vec2(0.0, q1.z * 1.4));
    float eddyCurl = ramp(0.36, 0.76, n0 * w0 + n1 * w1);

    // Concentrated downstream of sill (X in [-1.5, -18.5]), leaving translucent windows to scour bed
    float boreReach = mix(-2.0, -21.0, ramp(0.05, 0.92, isOpen));
    float plumeZone = ramp(-0.8, -2.5, p.x) * (1.0 - ramp(boreReach + 4.0, boreReach, p.x));
    float boreBoost = 1.0 + 1.25 * exp(-sq((p.x + 6.5) / 2.6));
    float bedH = evalBed(p.xz);
    float heightFade = exp(-max(p.y - bedH, 0.0) * 0.65);
    float plume = plumeZone * boreBoost * chanMask * (0.047 + 1.31 * eddyCurl) * heightFade * isOpen;

    // Bore crest & downstream wake whitewater foam streaks advecting seamlessly
    float foamStreak = inletFbm(vec2(p.x * 1.15 + p0 * 6.8, p.z * 2.5)) * w0
                     + inletFbm(vec2(p.x * 1.15 + p1 * 6.8, p.z * 2.5)) * w1;
    float boreFoam = (exp(-sq((p.x + 6.0 + 0.95 * sin(TAU * phase)) / 2.3)) * 0.95
                   +  ramp(-1.8, -4.5, p.x) * (1.0 - ramp(-14.0, -22.0, p.x)) * 0.62)
                   * chanMask * isOpen * ramp(0.38, 0.70, foamStreak);
    return vec2(sat(plume), sat(boreFoam));
}

// ---------------------------------------------------------------------------
// Underwater volume + refracted bed trace (from entry point pIn along refracted ray rdW)
// ---------------------------------------------------------------------------
vec3 traceUnderwater(vec3 pIn, vec3 rdW, vec3 sun, float phase, bool fromCutFace) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float isOpen = breachActive();

    // March inside Z >= 0, X in [-24, 24] until hitting bed/gate or exiting block
    float t = 0.015;
    float tPrev = 0.0;
    float hitT = -1.0;
    float hitMat = 1.0;
    vec3 hitP = pIn;

    vec3 accumLight = vec3(0.0);
    float transmittance = 1.0;
    float maxDist = 14.0;

    // Base clear estuarine water vs turbid ochre sediment plume
    vec3 clearAbsorb = mix(vec3(1.44, 0.42, 0.38), vec3(0.32), neutral);
    vec3 sedScatCol  = mix(vec3(0.52, 0.273, 0.093), vec3(0.42), neutral);
    vec3 clearScat   = mix(vec3(0.025, 0.25, 0.26), vec3(0.18), neutral);

    for (int i = 0; i < 42; i++) {
        vec3 q = pIn + rdW * t;
        if (q.z < -0.02 || q.z > 16.0 || abs(q.x) > 24.0 || q.y < BLOCK_MIN.y) {
            break;
        }
        vec2 s = mapSolid(q);
        if (s.x < 0.008) {
            // 4-step bisection for crisp submerged bed / sill / gate intersection
            float lo = tPrev, hi = t;
            for (int b = 0; b < 4; b++) {
                float mid = 0.5 * (lo + hi);
                if (mapSolidDist(pIn + rdW * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            hitT = hi;
            hitP = pIn + rdW * hitT;
            hitMat = mapSolid(hitP).y;
            break;
        }
        float stepL = clamp(s.x * 0.55, 0.035, 0.28);
        vec2 plume = sedimentPlume(q, phase);
        float bedCloud=inletNoise(vec2(q.x*2.8+phase*12.,q.y*6.+q.z*2.))*(.5-.5*cos(TAU*phase))
                     +inletNoise(vec2(q.x*2.8+fract(phase+.5)*12.,q.y*6.+q.z*2.))*(.5+.5*cos(TAU*phase));
        float sedDens = plume.x*(.15+.86*ramp(.25,.75,bedCloud));
        float gas=plume.y*exp(-max(.0,waterHeightRaw(q.xz,phase)-q.y)*5.)*ramp(.29,.67,bedCloud);

        vec3 sigmaT = 2.9*gas+clearAbsorb + sedDens * vec3(0.55, 0.72, 1.05);
        vec3 stepAtten = exp(-sigmaT * stepL);
        float phaseHG = 0.65 + 0.55 * pow(max(dot(rdW, sun), 0.0), 2.0);
        vec3 inScatter = mix(clearScat, sedScatCol, sat(sedDens * 1.35))
                       * (0.45 + 0.80 * phaseHG) * (0.37 + .79 * sedDens);
        inScatter+=gas*vec3(1.33,1.47,1.44);
        accumLight += transmittance * (1.0 - stepAtten) * inScatter / max(sigmaT, vec3(0.05));
        transmittance *= dot(stepAtten, vec3(0.3333));
        if (transmittance < 0.02) break;

        tPrev = t;
        t += stepL;
        if (t > maxDist) break;
    }

    vec3 bgCol = clearScat * 0.55;
    if (hitT > 0.0) {
        vec3 N = calcSolidNormal(hitP, hitT + 4.0);
        float satF = 1.0;
        vec4 mat = shadeTerrainTop(hitP, hitMat, N, satF);
        float sh = softShadow(hitP + N * 0.03, sun);
        bgCol = lightSolid(hitP, N, -rdW, mat, satF, sh);
        // Animated submerged caustic shimmer across clear headwater & shallow bore margins
        float caust = pow(0.5 + 0.5 * sin(hitP.x * 3.1 + hitP.z * 2.7 - TAU * phase), 4.0)
                    * pow(0.5 + 0.5 * cos(hitP.x * 2.3 - hitP.z * 3.4 + TAU * phase), 3.0);
        float caustMask = isOpen*(1.0 - 0.75 * sedimentPlume(hitP, phase).x);
        bgCol += mix(vec3(0.14, 0.22, 0.18), vec3(0.16), neutral) * caust * sh * caustMask;
    }

    // Add gentle turquoise tint when looking straight into the cut water glass wall
    vec3 res = accumLight + transmittance * bgCol;
    if (fromCutFace) {
        res = mix(res, mix(vec3(0.11, 0.25, 0.24), vec3(0.20), neutral), 0.12);
    }
    return res;
}

// ---------------------------------------------------------------------------
// Water surface normal (ripples + bore crest slope)
// ---------------------------------------------------------------------------
vec3 waterSurfaceNormal(vec2 xz, float phase) {
    float e = 0.04;
    float hC = waterHeightRaw(xz, phase);
    float hX = waterHeightRaw(xz + vec2(e, 0.0), phase);
    float hZ = waterHeightRaw(xz + vec2(0.0, e), phase);

    // High-frequency seamless dual-phase capillary ripples
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = .5-.5*cos(TAU*p0);
    float w1 = 1.0 - w0;
    float isOpen = breachActive();
    vec2 flow = vec2(p0 * 7.5 * isOpen, 0.0);
    vec2 flow1 = vec2(p1 * 7.5 * isOpen, 0.0);
    float slow=ramp(1.,7.,xz.y);
    flow*=1.-.82*slow;
    flow1*=1.-.82*slow;
    vec2 swell=xz*vec2(4.3,2.65)+1.24*inletNoise(xz*1.32);
    float rC = inletNoise(swell + flow) * w0 + inletNoise(swell + flow1) * w1;
    float rX = inletNoise((swell + vec2(4.3*e, 0.0)) + flow) * w0 + inletNoise((swell + vec2(4.3*e, 0.0)) + flow1) * w1;
    float rZ = inletNoise((swell + vec2(0.0, 2.65*e)) + flow) * w0 + inletNoise((swell + vec2(0.0, 2.65*e)) + flow1) * w1;

    float ripAmp = mix(.003,(.033+.017*ramp(-.6,4.,xz.x))*(1.-.61*slow),isOpen);
    float dx = (hX - hC) / e + ripAmp * (rX - rC) / e;
    float dz = (hZ - hC) / e + ripAmp * (rZ - rC) / e;
    return normalize(vec3(-dx, 1.0, -dz));
}

// ---------------------------------------------------------------------------
// Ground studio plinth (Y = -5.22) so specimen is cleanly grounded
// ---------------------------------------------------------------------------
vec3 shadePlinth(vec3 p, vec3 rd, vec3 sun) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    // Soft shadow footprint of the 48x16 cutaway block onto Y = -5.22
    vec2 dBox = abs(p.xz - vec2(0.0, 8.0)) - vec2(24.0, 8.0);
    float distToBlock = length(max(dBox, 0.0));
    float contactAO = ramp(-0.2, 3.2, distToBlock);

    vec2 shift = -sun.xz / max(sun.y, 0.18) * 1.8;
    vec2 dSh = abs((p.xz - shift) - vec2(0.0, 8.0)) - vec2(24.0, 8.0);
    float castSh = ramp(-0.4, 2.8, length(max(dSh, 0.0)));

    float tex = inletFbm(p.xz * 0.45);
    vec3 baseCol = mix(vec3(0.035, 0.072, 0.085), vec3(0.085), neutral) * (0.88 + 0.24 * tex);
    vec3 lit = baseCol * (0.35 + 0.65 * (0.28 + 0.72 * contactAO) * (0.38 + 0.62 * castSh));
    float fres = 0.03 + 0.22 * pow(1.0 - max(-rd.y, 0.0), 4.0);
    lit = mix(lit, skyEnv(reflect(rd, vec3(0.0, 1.0, 0.0)), sun) * 0.42, fres);
    float distFade = exp(-max(length(p.xz) - 28.0, 0.0) * 0.035);
    return mix(mix(vec3(.019,.029,.046),vec3(.24,.307,.326),ramp(-.69,.22,rd.y-.19*rd.x)),lit,distFade*ramp(.06,.18,-rd.y));
}

// ---------------------------------------------------------------------------
// Main entry point
// ---------------------------------------------------------------------------
vec3 sampleScene(vec2 pixel) {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (2.0 * pixel - res) / res.y;

    // Camera framing: 0 = Hero 3/4 cutaway, 1 = Macro close-up
    vec3 ro = vec3(-13.8, 11.95, -14.7);
    vec3 ta = vec3(-2.62, .06, 3.04);
    float fl = 2.43;
    if (uCamMode == 1) {
        ro = vec3(-9.4, 5.68, -8.65);
        ta = vec3(-1.9, 1.21, 1.5);
        fl = 2.31;
    }

    vec3 fwd = normalize(ta - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    vec3 rd = normalize(fwd * fl + uv.x * right + uv.y * up);

    vec3 sun = sunDirection();
    float phase = loopPhase();
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;

    vec3 color = mix(vec3(.019,.029,.046),vec3(.24,.307,.326),ramp(-.69,.22,rd.y-.19*rd.x));
    float hitDist = FAR;

    // Analytical studio plinth intersection at Y = -5.22
    if (rd.y < -0.001) {
        float tPlinth = (-5.22 - ro.y) / rd.y;
        if (tPlinth > 0.0 && tPlinth < FAR) {
            vec3 pPlinth = ro + tPlinth * rd;
            color = shadePlinth(pPlinth, rd, sun);
            hitDist = tPlinth;
        }
    }

    // Ray-box intersection with the cutaway specimen [BLOCK_MIN, BLOCK_MAX]
    vec2 boxT = rayBox(ro, rd, BLOCK_MIN, BLOCK_MAX);
    float tStart = max(0.0, boxT.x);
    float tEnd   = min(boxT.y, hitDist);

    if (tStart < tEnd) {
        vec3 pEnter = ro + tStart * rd;

        // Determine outer cut-face normal at box entry
        vec3 boxN = vec3(0.0, 0.0, -1.0);
        if (abs(pEnter.z - BLOCK_MIN.z) < 0.005) boxN = vec3(0.0, 0.0, -1.0);
        else if (abs(pEnter.z - BLOCK_MAX.z) < 0.005) boxN = vec3(0.0, 0.0, 1.0);
        else if (abs(pEnter.x - BLOCK_MIN.x) < 0.005) boxN = vec3(-1.0, 0.0, 0.0);
        else if (abs(pEnter.x - BLOCK_MAX.x) < 0.005) boxN = vec3(1.0, 0.0, 0.0);
        else if (abs(pEnter.y - BLOCK_MIN.y) < 0.005) boxN = vec3(0.0, -1.0, 0.0);
        else boxN = vec3(0.0, 1.0, 0.0);

        vec2 sEnter = mapSolid(pEnter);
        float wEnter = evalWater(pEnter.xz);

        if (sEnter.x <= 0.002) {
            // Direct hit on solid cutaway wall (strata, masonry cutoff, or sliced steel gate)
            if (sEnter.y > 9.5) {
                float satF = 0.0;
                vec4 mat = shadeTerrainTop(pEnter, sEnter.y, boxN, satF);
                float sh = softShadow(pEnter + boxN * 0.03, sun);
                color = lightSolid(pEnter, boxN, -rd, mat, satF, sh);
                if(uDebug==1)color=.5+.5*boxN;
                if(uDebug==2)color=vec3(0.);
            } else {
                float satF = 0.0, isMas = 0.0;
                vec3 N = boxN;
                vec4 mat = shadeCutawayFace(pEnter, N, satF, isMas);
                float sh = softShadow(pEnter + boxN * 0.03, sun);
                color = lightSolid(pEnter, N, -rd, mat, satF, sh);
                if (uDebug == 1) color = N * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(sedimentDelta(pEnter.xz).y * 2.5, satF, 0.0);
            }
        } else if (pEnter.y <= wEnter && pEnter.y > evalBed(pEnter.xz)) {
            // Direct hit on the cut-face water column (translucent glass section at Z = 0 or X = +-24)
            vec3 rdW = refract(rd, boxN, 1.0 / 1.333);
            if (length(rdW) < 0.01) rdW = rd;
            vec3 waterCol = traceUnderwater(pEnter, normalize(rdW), sun, phase, true);

            // Crisp capillary meniscus rim along the top of the cut-face water column
            float menDist = abs(wEnter - pEnter.y);
            float menRim = exp(-sq(menDist / 0.032));
            float fres = 0.05 + 0.85 * pow(1.0 - sat(dot(-rd, boxN)), 5.0);
            vec3 refl = skyEnv(reflect(rd, boxN), sun);
            color = mix(waterCol*vec3(.73,.96,1.), refl, fres * 0.35);
            vec3 menCol = mix(vec3(0.68, 0.88, 0.86), vec3(0.80), neutral);
            color = mix(color, menCol, menRim * 0.58);
            if (uDebug == 1) color = boxN * 0.5 + 0.5;
            if (uDebug == 2) color = vec3(sedimentPlume(pEnter, phase).x, 0.0, 1.0);
        } else {
            // Ray enters air inside block bounds: march to solid terrain/gate or top water surface
            float t = tStart + 0.005;
            float tPrev = tStart;
            int hitType = 0; // 1 = solid, 2 = water surface
            float hitMat = 1.0;
            vec3 hitP = pEnter;

            for (int i = 0; i < 240; i++) {
                vec3 p = ro + t * rd;
                vec2 s = mapSolid(p);
                float wY = evalWater(p.xz);
                float dWat = p.y - wY;
                float dMin = min(s.x, dWat);
                float hitEps = max(0.0035, 0.00012 * t);

                if (dMin < hitEps) {
                    // 5-step binary bisection between tPrev and t
                    float lo = tPrev, hi = t;
                    for (int b = 0; b < 5; b++) {
                        float mid = 0.5 * (lo + hi);
                        vec3 pm = ro + mid * rd;
                        float dm = min(mapSolidDist(pm), pm.y - evalWater(pm.xz));
                        if (dm < 0.0) hi = mid;
                        else lo = mid;
                    }
                    hitP = ro + hi * rd;
                    vec2 sHit = mapSolid(hitP);
                    float wHit = evalWater(hitP.xz);
                    if (sHit.x <= (hitP.y - wHit) + 0.004) {
                        hitType = 1;
                        hitMat = sHit.y;
                    } else {
                        hitType = 2;
                    }
                    break;
                }

                tPrev = t;
                float stepGain = (abs(p.x) > 2.0 && p.y > wY + 0.08) ? 0.72 : 0.48;
                t += clamp(dMin * stepGain, 0.001, 0.85);
                if (t > tEnd) break;
            }

            if (hitType == 1) {
                vec3 N = calcSolidNormal(hitP, t);
                float satF = 0.0;
                vec4 mat = shadeTerrainTop(hitP, hitMat, N, satF);
                float sh = softShadow(hitP + N * 0.03, sun);
                color = mix(lightSolid(hitP,N,-rd,mat,satF,sh),vec3(.21,.287,.357),.22*ramp(6.,19.,hitP.z));
                if (uDebug == 1) color = N * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(sedimentDelta(hitP.xz).y * 2.5, satF, 0.0);
            } else if (hitType == 2) {
                vec3 Nw = waterSurfaceNormal(hitP.xz, phase);
                vec3 rdW = refract(rd, Nw, 1.0 / 1.333);
                if (length(rdW) < 0.01) rdW = rd;
                vec3 underCol = traceUnderwater(hitP, normalize(rdW), sun, phase, false);
                vec3 refl = skyEnv(reflect(rd, Nw), sun);
                float fres = 0.132 + 0.84 * pow(1.0 - sat(dot(-rd, Nw)), 5.0);
                float shW = softShadow(hitP + vec3(0.0, 0.05, 0.0), sun);
                // Mirror the headworks and low bank in ripple slopes.
                vec3 R=reflect(rd,Nw);
                if(R.y>.013){
                    float tG=-hitP.x/(abs(R.x)<.001?.001:R.x);
                    vec3 gate=hitP+tG*R;
                    float bottom=mix(-.36,1.08,breachActive());
                    float metal=min(min(gate.z,3.19-gate.z),min(3.72-gate.y,gate.y-bottom));
                    float rail=min(.23-min(abs(gate.z),abs(gate.z-2.9)),min(gate.y+.36,3.67-gate.y));
                    float shape=ramp(-.095,.095,max(metal,rail))*ramp(.0,.2,tG);
                    vec2 bank=hitP.xz+R.xz*clamp((1.13-hitP.y)/R.y,0.,9.);
                    float cover=ramp(.33,1.06,evalBed(bank));
                    refl=mix(refl,vec3(.081,.091,.049),cover*.83);
                    refl=mix(refl,vec3(.018,.031,.042),shape*.96);
                }
                vec3 waterCol = mix(underCol, refl * (.82 + .18 * shW), fres);

                // Sun specular sparkle + hydraulic-jump bore foam
                vec3 H = normalize(sun - rd);
                float spec = pow(max(dot(Nw, H), 0.0), 420.0) * shW;
                vec3 sunSpec = mix(vec3(2.2, 1.8, 1.25), vec3(1.8), neutral);
                waterCol += sunSpec * spec * 1.1;

                vec2 plume = sedimentPlume(hitP, phase);
                vec3 foamCol = mix(vec3(0.74, 0.76, 0.74), vec3(0.75), neutral);
                vec2 stream=hitP.xz;
                float jump=exp(-sq((stream.x+5.4+.48*sin(TAU*phase)+.73*stream.y)/2.7));
                float eddy=inletFbm(stream*1.4);
                vec2 st=stream*vec2(2.2,5.2)+vec2(eddy,eddy*2.);
                float froth=mix(inletFbm(st+vec2(phase*11.,0)),inletFbm(st+vec2(fract(phase+.5)*11.,0)),.5+.5*cos(TAU*phase));
                float heads=ramp(.43,.66,froth+.125*plume.y)*jump*(1.-ramp(1.4,3.25,stream.y));
                float lip=.24*exp(-sq((hitP.x+2.25+.12*eddy)/.22))*froth;
                float churn=inletNoise(st*2.5+vec2(phase*16.,0.))*(.5-.5*cos(TAU*phase))
                    +inletNoise(st*2.5+vec2(fract(phase+.5)*16.,0.))*(.5+.5*cos(TAU*phase));
                vec2 jet=stream*vec2(5.4,12.1)+vec2(4.*eddy,2.4*churn);
                float w=.5-.5*cos(TAU*phase);
                float fleck=w*inletNoise(jet+vec2(phase*25.,0.))+(1.-w)*inletNoise(jet+vec2(fract(phase+.5)*25.,0.));
                float turbulence=exp(-sq((stream.x+3.3)/2.3))*(1.-ramp(1.7,3.,stream.y));
                float tongue=ramp(.56,.78,froth+.22*(fleck-.5))*turbulence;
                float film=breachActive()*sat(heads*(.33+.52*churn+.6*fleck)+lip+.24*plume.y+.59*tongue);
                film=sat(film*(.47+1.06*ramp(.24,.72,fleck)));
                float depth=max(0.,hitP.y-evalBed(stream));
                float shade=1.-.65*exp(-depth*5.);
                waterCol=mix(waterCol*vec3(.71,.85,.83),vec3(.026,.103,.104),.38*shade);
                float capillary=pow(sat(dot(Nw,normalize(vec3(.18,1.,.09)))),88.);
                waterCol+=vec3(.028,.042,.051)*capillary*shW*ramp(.12,.7,depth);
                float shadePier=exp(-sq((stream.x+.42)/.66))*ramp(.5,3.,stream.y);
                waterCol*=shade*(.51+.49*shW)*(1.-.58*shadePier);
                float glint=ramp(.37,.78,1.-sat(dot(-rd,Nw)));
                waterCol+=vec3(.062,.103,.129)*glint*(.33+.67*shW);
                waterCol=mix(waterCol,foamCol*(.64+.91*shW),film*ramp(.0,.19,depth));

                color = waterCol;
                if (uDebug == 1) color = Nw * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(plume.x, 0.0, 1.0);
            }
        }
    }

    if (uDebug == 0) {

        color = aces(color * 1.16);
    }
    color = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));

    // Strict R == G == B guarantee in uLightMode == 1 (Neutral Grayscale)
    if (uLightMode == 1) {
        float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
        color = vec3(luma);
    }

    return sat(color);
}
void main(){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 d=vec2(.125,.375);
        if(i%2==1)d=vec2(d.y,-d.x);
        c+=sampleScene(gl_FragCoord.xy+(i<2?d:-d));
    }
    fragColor=vec4(.25*c,1.);
}
