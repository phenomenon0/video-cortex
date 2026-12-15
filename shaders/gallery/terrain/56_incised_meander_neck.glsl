#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-56-incised-meander-neck
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum, Voronoi clast cells, and tetrahedral SDF gradient adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Incised bedrock meander neck (Colorado-Plateau gooseneck): signed distance to an explicitly
// winding analytic centerline preserving continuous monotonic flow connectivity around a narrow
// bedrock neck, contrasting sheer 3D-undercut outer cutbank cliffs and basal talus aprons with
// gentle terraced inner slip-off slopes, cobble point-bar scrolls, stratified distant mesas,
// and rooted riparian/rim desert vegetation. World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = normal baseflow; > 0.5 = bankfull snowmelt flood stage
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero overlook, 1 = Close-up on neck & undercut bank
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm(vec2 p) {
  float v = 0.54 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, 9.3);
  v += 0.27 * vnoise(p);
  p = R2 * p * 2.05 + vec2(-8.4, 13.7);
  v += 0.13 * vnoise(p);
  p = R2 * p * 2.02 + vec2(5.2, -11.1);
  v += 0.06 * vnoise(p);
  return v;
}
float fbm3(vec2 p) {
  float v = 0.58 * vnoise(p);
  p = R2 * p * 2.04 + vec2(11.3, 6.7);
  v += 0.28 * vnoise(p);
  p = R2 * p * 2.02 + vec2(-7.1, 12.2);
  v += 0.14 * vnoise(p);
  return v;
}
float ridge(vec2 p) { return 1.0 - abs(2.0 * fbm(p) - 1.0); }
float ridge3(vec2 p) { return 1.0 - abs(2.0 * fbm3(p) - 1.0); }

// Fast Voronoi cobble & flagstone cells (adapted from Inigo Quilez Voronoi edges, MIT)
vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8.0, c = 9.0, k = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      float h = hash(id);
      vec2 v = id + 0.12 + 0.76 * vec2(h, hash(id + 37.0)) - p;
      float d = dot(v, v);
      if (d < a) {
        c = a;
        a = d;
        k = h;
      } else {
        c = min(c, d);
      }
    }
  }
  return vec3(sqrt(a), sqrt(c) - sqrt(a), k);
}

// --- Explicit Analytic Gooseneck Meander Centerline ---
// Flows from upstream (u < 0, -X) into a tight omega-shaped gooseneck loop around (0, 95)
// and exits downstream (u > 0, +X). Minimum neck separation ~49.9 m between u=-2.11 and u=+2.20.
vec2 curvePos(float u) {
  float u2 = u * u;
  float x = 38.0 * u + 148.0 * sin(1.90 * u) * exp(-0.158 * u2);
  float z = 192.0 * exp(-0.36 * u2) - 18.0 + 10.0 * sin(0.45 * u);
  return vec2(x, z);
}

vec2 curveVel(float u) {
  float u2 = u * u;
  float e1 = exp(-0.158 * u2);
  float e2 = exp(-0.36 * u2);
  float dx = 38.0 + 148.0 * e1 * (1.90 * cos(1.90 * u) - 0.316 * u * sin(1.90 * u));
  float dz = 192.0 * (-0.72 * u) * e2 + 4.5 * cos(0.45 * u);
  return vec2(dx, dz);
}

vec2 curveAcc(float u) {
  float u2 = u * u;
  float e1 = exp(-0.158 * u2);
  float e2 = exp(-0.36 * u2);
  float s1 = sin(1.90 * u), c1 = cos(1.90 * u);
  float ddx = 148.0 * e1 * (
      (-3.61 - 0.316 + 0.099856 * u2) * s1 - 1.2008 * u * c1);
  float ddz = 192.0 * (-0.72 + 0.5184 * u2) * e2 - 2.025 * sin(0.45 * u);
  return vec2(ddx, ddz);
}

// Monotonic downstream water surface elevation (m) strictly coupled to curve parameter u.
// Upstream limb at neck (u=-2.11) sits ~4.1 m higher than downstream limb (u=+2.20): true gradient!
float riverGrade(float u) {
  float stageBoost = step(0.5, uOpen) * 2.8;
  return 6.4 - 0.96 * u + stageBoost;
}

const int NC = 23;
const vec3 CNODES[NC] = vec3[NC](
  vec3(-168.64, -27.16, -4.20),
  vec3(-156.58, -26.84, -3.80),
  vec3(-133.39, -25.00, -3.40),
  vec3( -94.34, -20.24, -3.00),
  vec3( -49.25, -10.37, -2.60),
  vec3( -24.25,   7.26, -2.20),
  vec3( -44.02,  34.56, -1.80),
  vec3(-103.50,  70.92, -1.40),
  vec3(-157.58, 111.60, -1.00),
  vec3(-149.84, 147.99, -0.60),
  vec3( -62.15, 170.36, -0.20),
  vec3(   0.00, 174.00,  0.00),
  vec3(  62.15, 172.15,  0.20),
  vec3( 149.84, 153.33,  0.60),
  vec3( 157.58, 120.30,  1.00),
  vec3( 103.50,  82.70,  1.40),
  vec3(  44.02,  49.05,  1.80),
  vec3(  24.25,  23.98,  2.20),
  vec3(  49.25,   8.05,  2.60),
  vec3(  94.34,  -0.72,  3.00),
  vec3( 133.39,  -5.02,  3.40),
  vec3( 156.58,  -7.04,  3.80),
  vec3( 168.64,  -8.17,  4.20)
);

struct MeanderHit {
  float u;        // closest centerline parameter
  float dist;     // unsigned distance to centerline (m)
  float dSigned;  // signed lateral offset: det(T, q - C(u))
  float kap;      // signed curvature kappa(u) (1/m)
  float outer;    // +1 on outer concave cutbank, -1 on inner convex slip-off slope
  float neckProx; // 0..1 proximity to narrow meander neck pinch
};

void refineLimb(vec2 q, float uInit, out float uOut, out float dOut, out float dSig, out float kapOut, out float outerOut) {
  float u = uInit;
  for (int k = 0; k < 3; k++) {
    vec2 cp = curvePos(u);
    vec2 vel = curveVel(u);
    vec2 acc = curveAcc(u);
    vec2 diff = cp - q;
    float f = dot(diff, vel);
    float df = dot(vel, vel) + dot(diff, acc);
    float stepU = clamp(f / max(df, 40.0), -0.21, 0.21);
    u = clamp(u - stepU, -7.5, 7.5);
  }
  vec2 cp = curvePos(u);
  vec2 vel = curveVel(u);
  vec2 acc = curveAcc(u);
  float spd = max(length(vel), 1e-3);
  vec2 T = vel / spd;
  vec2 rel = q - cp;
  dOut = length(rel);
  dSig = T.x * rel.y - T.y * rel.x;
  kapOut = (vel.x * acc.y - vel.y * acc.x) / (spd * spd * spd);
  // Dimensionless turn-rate curvature: C-infinity smooth across entire horseshoe
  float turnRate = (vel.x * acc.y - vel.y * acc.x) / max(spd * spd, 1.0);
  float sideVal = -turnRate * tanh(clamp(dSig * 0.14, -4.0, 4.0));
  outerOut = tanh(clamp(sideVal * 3.2, -4.0, 4.0));
  uOut = u;
}

MeanderHit queryMeander(vec2 q) {
  MeanderHit m;
  // Far-field shortcut ONLY well outside the canyon saturation radius (r > 380 m where canyon wall is already 100% flat plateau!),
  // eliminating any seam across the visible plateau!
  float loopDist = length(q - vec2(0.0, 80.0));
  if (loopDist > 385.0 && abs(q.y + 18.0) > 135.0) {
    float u = clamp(q.x / 38.0, -28.0, 28.0);
    vec2 cp = vec2(38.0 * u, -18.0 + 10.0 * sin(0.45 * u));
    vec2 T = normalize(vec2(38.0, 4.5 * cos(0.45 * u)));
    vec2 rel = q - cp;
    m.u = u;
    m.dist = max(length(rel), 180.0);
    m.dSigned = T.x * rel.y - T.y * rel.x;
    m.kap = 0.0;
    m.outer = 0.0;
    m.neckProx = 0.0;
    return m;
  }

  float bestD2 = 1e12;
  int bestI = 0;
  for (int i = 0; i < NC; i++) {
    vec2 a=CNODES[i].xy;
    vec2 edge=CNODES[min(i+1,NC-1)].xy-a;
    vec2 d=q-a;
    d-=edge*sat(dot(d,edge)/max(dot(edge,edge),.001));
    float d2 = dot(d, d);
    if (d2 < bestD2) {
      bestD2 = d2;
      bestI = i;
    }
  }
  float u1 = mix(CNODES[bestI].z,CNODES[min(bestI+1,NC-1)].z,.5);
  if (bestI == 0 && q.x < -168.0) u1 = clamp(q.x / 38.0, -7.5, -4.0);
  if (bestI >= NC - 2 && q.x > 168.0) u1 = clamp(q.x / 38.0, 4.0, 7.5);
  refineLimb(q, u1, m.u, m.dist, m.dSigned, m.kap, m.outer);

  // Extend the end segments beyond the sampled loop. Blend distances
  // across the convex bar crest but keep the flow coordinate on the river.
  if(abs(q.x)>33. && q.y<86. && q.y>-32.){
    float u,d,s,k,o;
    float x=abs(q.x);
    float seed=abs(m.u)<2.19?max(2.63,x/38.):mix(1.91,1.03,band(36.,170.,x));
    refineLimb(q,sign(q.x)*clamp(seed,.9,7.5),u,d,s,k,o);
    float w=band(33.,48.,x)*(1.-band(60.,86.,q.y)) * band(-32.,-17.,q.y);
    float width=mix(8.,23.,band(26.,56.,min(d,m.dist)));
    float depth=smin(m.dist,d,width*band(.03,.41,abs(m.u-u))+.001);
    // Both branches have the same sign of u on a point bar. Blend
    // stage and bank parameters over the slack shallows at its tip.
    float other=w*(1.-band(-6.,6.,d-m.dist));
    m.u=mix(m.u,u,other);
    m.dSigned=mix(m.dSigned,s,other);
    m.kap=mix(m.kap,k,other);
    m.outer=mix(m.outer,o,other);
    m.dist=mix(m.dist,depth,w);
  }
  // Round the interfluve across opposing limbs in the pinch.
  if(abs(q.x)<13. && abs(q.y-16.)<30.){
    float u,d,s,k,o;
    refineLimb(q,m.u<0.?2.18:-2.12,u,d,s,k,o);
    float weight=(1.-band(8.,13.,abs(q.x)))*(1.-band(19.,30.,abs(q.y-16.)));
    m.dist=mix(m.dist,smin(m.dist,d,7.),weight);
  }
  m.neckProx=1.-band(6.,32.,length(q-vec2(0.,16.)));
  return m;
}

// --- Canyon Bedrock, Basal Talus Aprons & Stratified Escarpment Profile ---
float bedDip(vec2 p) {
  return 0.015 * p.x - 0.010 * p.y + 1.6 * sin(0.010 * p.x + 0.008 * p.y);
}

// Single-limb incised valley cross-section with outer 3D basal undercut & inner terraced slip-off ramp
float limbHeight(vec2 p, float d, float u, float outer, float yEval, bool doUndercut) {
  float wY = 6.4 - .96*u;
  // Organic shoreline micro-bays & gravel toe-shelf indentations so the water margin never looks like a hard CAD cut
  float bankNoise = (fbm3(p * 0.044) - 0.5) * 6.3 + (fbm3(p * 0.17) - 0.5) * 1.9;
  float bar=exp(-sq((p.x-56.)/42.)-sq((p.y-21.)/25.));
  float riverHalfW = 14.7 + 1.65 * sin(u * 2.1) + 0.8 * outer
                 +bar*3.2 -2.6*exp(-sq((p.x+107.)/29.)-sq((p.y-87.)/36.));

  // Beyond the active banks, use continuous regional erosion fields across drainage divides.
  float inside=band(26.,74.,p.y)*(1.-band(128.,170.,p.y))*(1.-band(100.,166.,abs(p.x)));
  float buttress=band(60.,115.,abs(p.x))*(1.-band(22.,71.,abs(p.y-49.)));
  float regional=.96-.83*max(inside,buttress);
  float transition=band(16.,26.,d);
  float saddle=1.-band(8.,29.,length(p-vec2(0.,16.)));
  transition=max(transition,saddle*band(15.,21.,d));
  regional=mix(regional,.91,saddle);
  wY=mix(wY,6.4,transition);
  riverHalfW=mix(riverHalfW,14.,transition);
  float outer01=mix(sat(.5+.5*outer),regional,transition);
  float inner01=1.-outer01;
  float divide=band(17.,28.,d);
  float lateral=abs(p.x)+7.*fbm3(p*.027);
  float wideBench=band(34.,85.,lateral)*(1.-band(96.,172.,lateral));
  inner01=mix(inner01,.18+.56*wideBench,divide*band(0.,25.,p.y)*(1.-band(27.,65.,p.y)));
  outer01=1.-inner01;

  // Genuine 3D basal undercut recess carved into the base of concave outer cutbanks
  // Tapered gently right at the narrowest neck pinch (x~0, z~18) so opposing overhangs stay solid bedrock without punching a tunnel!
  float recess = 0.0;
  if (doUndercut && outer > 0.) {
    float relY = yEval - wY;
    float alcoveBell = exp(-sq((relY - 4.0) / 4.2)) * band(-2.0, 1.0, relY) * (1.0 - band(9.5, 16.0, relY));
    float neckSolidGuard = 1.0 - 0.62 * exp(-dot(p - vec2(0.0, 18.0), p - vec2(0.0, 18.0)) / (28.0 * 28.0));
    recess = (1.-transition)*6.2 * sat(outer) * alcoveBell * neckSolidGuard * (0.78 + 0.22 * vnoise(p * 0.16));
  }

  float dEff = max(0.0, d - riverHalfW + bankNoise * band(5.5, 18.0, d) - recess);

  // Fixed bed follows the regional dip independently of flood stage.
  float dip = bedDip(p);
  float platY = 75. + dip + 14.*(fbm(p*.016)-.5)
   - 39.*(1.-band(-48.,32.,p.y))*(1.-band(30.,157.,abs(p.x)));
  float pocket=band(23.,68.,p.y)*(1.-band(132.,170.,p.y))*(1.-band(85.,155.,abs(p.x)));
  float wallScale = mix(62., 22., outer01);
  wallScale=mix(wallScale,47.+16.*vnoise(p*.021),pocket);
  // Inner convex bend develops a gentle shoaling cobble toe shelf -> low alluvial floodplain bench
  // before rising cleanly onto the terraced bedrock slip-off slope!
  float floodBenchW = inner01 * (14.5+11.*(fbm3(p*.039)-.5)
   +8.*exp(-sq((p.x+103.)/35.)-sq((p.y-107.)/60.))-bar*8.);
  float joint=fbm3(p*.057);
  float retreat=29.*(fbm3(p*.021)-.44)+9.*(joint-.5)+1.2*(vnoise(p*.39)-.5);
  // Tributary coves retreat through the cap, weakening adjacent beds.
  vec2 fault=R2*p+6.*vec2(joint,fbm3(p*.033));
  float drainage=fbm3(fault*vec2(.015,.009)+7.);
  float slot=1.-band(.014,.22,abs(fbm3(fault*vec2(.018,.009))-.48));
  slot*=.28+1.09*band(.32,.67,drainage);
  // Broader amphitheatre on the west and an isolated eastern buttress.
  slot+=.76*exp(-sq((p.x+88.)/39.)-sq((p.y-212.)/46.));
  slot=min(slot,1.18);
  retreat+=outer01*band(8.,33.,dEff)*(14.*slot*slot-1.+8.*(ridge3(fault*.066)-.62));
  float rimWear=band(22.,85.,length(p-vec2(0.,15.)));
  retreat=mix(3.*joint,retreat,rimWear);
  wallScale+=rimWear*outer01*mix(-3.,12.,slot);
  float dBedrock = max(0.0, dEff - floodBenchW * 0.59 - band(2.,21.,dEff)*retreat);
  float wallFrac = 1.0 - exp(-pow(dBedrock / wallScale, mix(1.22, 1.52, outer01)));
  float floodRamp = inner01 * band(0.0, 23.0, dEff) * (1.0 - wallFrac) * 4.0;
  float rawH = (platY - wY) * wallFrac + floodRamp;

  // Pronounced curved cobble/sand point-bar scroll ridges across the inner alluvial floodplain
  float scrollPhase = dEff * 0.46 + 1.5 * fbm3(p * 0.055);
  float scrollBars = inner01 * (1.0 - band(6.0, 44.0, dEff)) * band(0.4, 4.0, dEff) *
                     (0.58 * sin(scrollPhase) + 0.42);
  // Mid-level paleochannel strath terrace preserved on the inner slip-off core
  float strath = inner01 * 7.2 * band(14.0, 24.0, rawH) * (1.0 - band(30.0, 46.0, rawH));
  rawH = rawH - strath * 0.42 + scrollBars * 1.25;

  // Natural cliff-face vertical buttress ribs & fluted talus chutes (irregular warped ridge noise)
  float chuteN = 1.-abs(2.*joint-1.);
  float talusRib = (chuteN - 0.48) * band(3.5, 26.0, dBedrock) * (1.0 - band(54.0, 72.0, rawH));
  // Subtle basal talus scree wedges along outer canyon bends where cliffs shed sandstone blocks
  float talusCone = outer01 * (1.0 - band(2.0, 22.0, dEff)) * band(0.48, 0.84, chuteN) * 3.8 *
                    (1.0 - band(16.0, 28.0, rawH));

  // Asymmetric thalweg bed depth with a gentle shoaling cobble toe shelf on the inner point-bar margin!
  float dShore = d + bankNoise * .82;
  float channelFrac = sat(dShore / (riverHalfW * 1.15));
  float bedDepth = mix(3.8, 1.35, inner01) * pow(max(0.0, 1.0 - sq(channelFrac)), mix(0.85, 1.45, inner01));
  // Partially submerged cobble shoal stones & emergent bank boulders breaking up the shoreline silhouette!
  float shoreZone = band(riverHalfW * 0.55, riverHalfW * 0.92, dShore) * (1.0 - band(riverHalfW * 1.02, riverHalfW * 1.42, dShore));
  float shoalStones = 0.0;
  if (shoreZone > 0.01 ) {
    float deposit=band(.34,.68,fbm3(p*.119));
    vec3 sc=cells(R2*p/1.85);
    float fragment=1.-band(.08,.21+.24*sc.z,sc.x);
    float rubble=1.-band(.17,.39,cells(p/.76).x);
    shoalStones=shoreZone*deposit*(.24*rubble+(.21+.78*sc.z)*fragment);
  }
  float bedH = wY - bedDepth + shoalStones;

  // Resistant horizontal sandstone ledges & terraced scarps keyed to absolute regional stratigraphy
  float baseY = wY + rawH;
  float zStrat = baseY - dip;
  float scarps = 3.0 * band(15.0, 19.5, zStrat)
               + 10.4 * band(29.0, 35.2, zStrat)
               + 2.2 * band(43.0, 45.2, zStrat)
               + 8.8 * band(59.0, 66.2, zStrat);
  float scarpFrac = sat(scarps / 24.4);
  float scarpMix = mix(.43,.62, outer01) * band(2.0, 14.0, dBedrock);
  float steppedY = mix(baseY, wY + (platY - wY) * scarpFrac, scarpMix);
  float ledges=band(5.,19.,dBedrock)*(1.-band(56.,76.,rawH));
  float benches=fbm3(vec2(zStrat*.16,joint*1.3));
  float cliffH=ledges*3.5*(benches-.5)+steppedY+talusRib*2.8+talusCone+shoalStones*.65;
  float fan=band(.33,.7,fbm3(p*.067+7.))*band(0.,2.,dEff)*(1.-band(8.,20.,dEff));
  fan*=.42+1.32*outer01;
  if(fan>.015){
    vec3 block=cells(R2*p*vec2(.49,.61));
    cliffH+=fan*(.08+.87*block.z)*min(band(.01,.22,block.y),1.-band(.14,.29+.19*block.z,block.x));
  }

  // Broad shoaling transition on inner point bar vs crisp cliff foot on sheer outer cutbank
  float wallMix = band(riverHalfW * mix(0.70, 0.86, outer01), riverHalfW * mix(1.30, 1.08, outer01), dShore - recess * 0.72);
  return mix(bedH, cliffH, wallMix);
}

// Broad, connected Colorado-Plateau distant stratified tablelands & stepped mesas (zero spiky conical tips!)
float plateauRelief(vec2 p) {
  float rimDist = length(p - vec2(0.0, 85.0));
  float mField = fbm(p * 0.0029 + vec2(3.7, -1.9));
  float mBroad = fbm(p * 0.0018 - vec2(5.1, 2.4));
  // Broad flat-topped stepped mesa benches connected by wide talus saddles (plateau cap clamped cleanly flat!)
  float bench1 = 34.0 * band(0.38, 0.50, mField) * (0.72 + 0.28 * band(0.32, 0.56, mBroad));
  float bench2 = 42.0 * band(0.44, 0.56, mBroad);
  float talusPed = 10.0 * band(0.28, 0.44, mField) * fbm3(p * 0.009);
  return band(300.0, 460.0, rimDist) * (bench1 + talusPed) + band(500.0, 780.0, rimDist) * bench2;
}

float terrainHeightEx(vec2 p, float yEval, bool doUndercut, out MeanderHit m) {
  m = queryMeander(p);
  float h = limbHeight(p, m.dist, m.u, m.outer, yEval, doUndercut);
  // Smooth C-infinity eroded neck saddle centered on the narrow bedrock pinch (x=0, z=18)
  vec2 dNeck = p - vec2(0.0, 18.0);
  float neckSaddle = exp(-dot(dNeck, dNeck) / (26.0 * 26.0)) * band(14.5, 22.0, m.dist);
  // Leave a narrow continuous sill above the upstream flood surface.
  float crest=p.x+.21*(p.y-18.)+1.8*(fbm3(p*.18)-.5);
  h -= 2.6 * neckSaddle * (0.88 + 0.12 * fbm3(p * 0.06));
  float keel=exp(-sq(crest/6.1)-sq((p.y-17.)/20.));
  h+=keel*(4.5+1.3*ridge3(p*.15))*band(14.,20.,m.dist);

  // Remnant of a resistant cap between converging outer banks
  vec2 v=mat2(.96,.28,-.28,.96)*(p-vec2(-9.,97.));
  float fracture=fbm3(p*.045)*15.+2.*vnoise(p*.31);
  // A joint-bounded eastern spur and a reentrant above the western bar
  float reentrant=exp(-sq((v.x+41.)/15.)-sq((v.y+29.)/24.));
  float inset=1.-length(v/vec2(91.,48.))-.31*reentrant;
  inset=-smin(-inset,length((v-vec2(41.,-12.))/vec2(64.,39.))-.86,.15);
  float core=52.*inset+fracture-10.
    -10.*exp(-sq((v.x+21.+.33*v.y)/8.)-sq((v.y+27.)/21.))
    +5.*(ridge3(v*.059)-.6);
  float column=11.+.64*max(0.,core)+13.*band(3.,11.,core)+18.*band(13.,18.,core)+12.*band(21.,25.,core);
  column=min(column,64.+bedDip(p)+fracture*.32-20.*band(-25.,9.,v.x+3.*fbm(p*.031))-8.*reentrant);
  h=mix(h,-smin(-h,-column,5.),band(-16.,1.,core)*band(18.,40.,m.dist));
  float rimMask = band(12.5, 28.0, m.dist);
  if(m.dist<52. && h>6.){
    float exposure=band(5.,15.,h)*(1.-band(40.,52.,m.dist));
    vec2 panel=R2*p*vec2(.25,.38);
    float split=cells(panel*.67+.28*vec2(vnoise(p*.5),vnoise(p*.43+18.))).y;
    exposure*=band(.39,.66,fbm3(p*.072))*band(10.,23.,h);
    h+=exposure*(.64*(vnoise(panel*2.35)-.5)+.32*(vnoise(p*2.45)-.5)
       -(.24+.56*vnoise(p*.17))*(1.-band(.014,.133,split)));
  }
  float slickrock = 2.4 * (fbm(p * 0.052) - 0.5) + 0.65 * (ridge(p * 0.15) - 0.5)
                  + 0.25 * (fbm3(p * 0.45) - 0.5);
  h += slickrock * rimMask; if(dot(p,p)>42000.)h+=plateauRelief(p);
  // Differential weathering along dipping beds and subvertical joints.
  if(h>8. && h<104.){
    float z=h-bedDip(p);
    float notch=vnoise(vec2(z*.33,fbm3(p*.065)*2.));
    float seam=vnoise(R2*p*.43);
    float depth=band(8.,17.,h)*(1.-band(52.,78.,h));
    h-=depth*(notch*.67+seam*.26+.36*vnoise(p*.88+h*.09));
  }
  return h;
}

float heightOnly(vec2 p) {
  MeanderHit m;
  return terrainHeightEx(p, 50.0, false, m);
}

// 3D Rock SDF (genuine 3D overhanging undercut notches on outer cutbanks; conservative Lipschitz scale)
float mapRock(vec3 p, out MeanderHit m) {
  float h = terrainHeightEx(p.xz, p.y, true, m);
  // Exposed weak partings recede between tougher sandstone beds.
  float delta=p.y-h;
  if(abs(delta)<7. && p.y>5.){
    float z=p.y-bedDip(p.xz);
    vec2 q=R2*p.xz;
    float exposure=band(6.,10.,p.y)*(1.-band(63.,78.,p.y))*band(12.,23.,m.dist)
       * (1.-band(53.,100.,m.dist));
    float fracture=fbm3(q*.18);
    float lens=z+.48*fracture+.11*vnoise(q*1.14);
    float shale=fbm3(vec2(lens*.61,.036*q.y+fracture*.37));
    float flake=vnoise(vec2(lens*2.65,.64*q.x+.29*q.y));
    float split=cells(q*vec2(.29,.21)+.14*fracture+vec2(.017,-.01)*z).y;
    delta+=exposure*(.67+.46*m.neckProx)*((shale-.45)*1.6+.28*(flake-.5)
          +.54*(1.-band(.012,.14,split))*band(.43,.74,fracture)
          +.20*(vnoise(q*1.5+z*.68)-.5));
  }
  // Locally spalled slabs on the interfluve above the ordinary high water line.
  if(m.neckProx>.0 && abs(delta)<3. && p.y>7.){
    vec2 st=R2*p.xz+vec2(.21,-.11)*p.y;
    float bed=p.y-bedDip(p.xz)+.26*fbm3(st*.45);
    float joint=cells(st*vec2(.69,.41)+.14*fbm3(st)).y;
    float parting=vnoise(vec2(bed*1.7,st.x*.23+st.y*.12));
    delta+=m.neckProx*band(7.,10.,p.y)*(.34*(parting-.5)
          +.32*(1.-band(.02,.19,joint))*band(.28,.71,fbm3(st*.53))
          +.11*(vnoise(st*3.+bed)-.5));
  }
  return delta * .31;
}

float mapRockFast(vec3 p) {
  MeanderHit m;
  return mapRock(p, m);
}

// --- Deterministic Rooted Riparian & Rim Desert Vegetation ---
// Multi-lobed porous foliage canopies rooted to exact terrain elevation; varied species, age, silhouette.
struct VegHit {
  float t;
  vec3 N;
  vec3 albedo;
  float species; // 0 = gnarled rim juniper/sage, 1 = riparian willow/tamarisk
  float age;
};

bool traceVegCell(vec3 ro, vec3 rd, vec2 cellId, float cellSz, inout VegHit vh) {
  vec2 rnd = hash2(cellId + vec2(19.3, 7.7));
  float spawnRnd = hash(cellId * 1.37 + 3.1);
  vec2 rootXZ = (cellId + 0.18 + 0.64 * rnd) * cellSz;

  vec2 toCol = rootXZ - ro.xz;
  float proj = dot(toCol, rd.xz) / max(dot(rd.xz, rd.xz), 1e-5);
  if (proj < -4.0 || proj > vh.t + 4.0) return false;
  vec2 perp = toCol - rd.xz * proj;
  if (dot(perp, perp) > 22.0) return false;

  MeanderHit m;
  float ry = terrainHeightEx(rootXZ, 50.0, false, m);
  float wY = 6.4 - .96*m.u;
  float aboveW = ry - wY;

  bool isRiparian = (aboveW > 0.35 && aboveW < 7.2 && m.outer < 0.24 && m.dist > 12.6 && m.dist < 50.0);
  bool isRim = (aboveW > 20.0 && m.dist > 24.0);
  if (!isRiparian && !isRim) return false;

  // Natural patchy clumping along point-bar waterlines and rim pockets
  float patchN = fbm3(rootXZ * 0.042 + vec2(2.1, -3.7));
  float density = isRiparian ? (band(.32,.57,patchN)*band(.27,.56,fbm3(rootXZ*.081))) : (0.42 * band(0.49, 0.73, patchN)*band(.32,.65,fbm3(rootXZ*.018)));
  if (spawnRnd > density) return false;

  float hX = heightOnly(rootXZ + vec2(1.4, 0.0));
  float hZ = heightOnly(rootXZ + vec2(0.0, 1.4));
  float slope2 = sq((hX - ry) / 1.4) + sq((hZ - ry) / 1.4);
  if (slope2 > (isRiparian ? 0.26 : 0.18)) return false;

  float age = hash(cellId + vec2(41.2, 13.8));
  float radH = isRiparian ? mix(.57, 2.58, age*age) : mix(.28, 1.32, age*patchN);
  float radV = isRiparian ? mix(.46, 2.85, age*age) : mix(.24, 1.03, age*age);
  vec3 center = vec3(rootXZ.x, ry + radV * 0.50, rootXZ.y);
  vec3 radii = vec3(radH, radV, radH * (0.80 + 0.40 * hash(cellId + 91.0)));

  float phase = fract(uTime / 3.0);
  float sway = sin(TAU * phase + rootXZ.x * 0.17 + rootXZ.y * 0.13) * 0.075;
  vec2 lean = vec2(sway, sway * 0.45);

  vec3 o = ro - center;
  vec3 d = rd;
  o.xz -= lean * o.y;
  d.xz -= lean * d.y;
  vec3 a = d / radii;
  vec3 b = o / radii;
  float aa = dot(a, a), bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return false;

  float mid = -bb / aa;
  float halfS = sqrt(disc) / aa;
  float tNear = max(0.05, mid - halfS);
  float tFar = min(vh.t, mid + halfS);
  if (tFar <= tNear) return false;

  float stride = max(0.055, (tFar - tNear) / 10.0);
  float at = tNear;
  for (int s = 0; s < 11; s++) {
    if (at >= tFar) break;
    vec3 rad = b + at * a;
    vec3 pos = center+rad*radii;
    float az = atan(rad.z, rad.x);
    float lobe = 0.5 + 0.5 * cos(az * (3.+floor(4.*hash(cellId+63.))) + age * 14.0 + rad.y * 2.5);
    float clump = 0.54 * vnoise(pos.xz * 2.8 + pos.y * 2.1 + age * 17.0)
                + 0.46 * vnoise(pos.xy * 7.2 + pos.z * 5.1);
    float fill = 1.0 - dot(rad, rad) - 0.42 * (1.0 - lobe) * length(rad.xz);
    if (fill > 0.28 + (clump - 0.48) * 1.18) {
      vh.t = at;
      vh.N = normalize(rad / radii + 0.56 * vec3(clump - 0.5, 0.34, vnoise(pos.zy * 5.6) - 0.5));
      vec3 ripYoung = vec3(0.088, 0.195, 0.044);
      vec3 ripOld   = vec3(0.155, 0.188, 0.064);
      vec3 rimSage  = vec3(0.140, 0.170, 0.105);
      vec3 rimJunip = vec3(0.062, 0.102, 0.044);
      vec3 col = isRiparian ? mix(ripYoung, ripOld, age) : mix(rimSage, rimJunip, age);
      float outerLit = .68+.29*sat(length(rad));
      vh.albedo = col * (0.55 + 0.72 * clump) * (0.52 + 0.48 * sat(rad.y + 0.5)) * outerLit;
      vh.species = isRiparian ? 1.0 : 0.0;
      vh.age = age;
      return true;
    }
    at += stride;
  }
  return false;
}

void traceVegetation(vec3 ro, vec3 rd, float maxT, inout VegHit vh) {
  vh.t = maxT;
  vh.species = -1.0;
  float maxRange = min(maxT, 560.0);
  if (maxRange < 2.0) return;
  const float CELL = 5.4;
  vec3 hitP = ro + rd * maxRange;
  vec2 baseCell = floor(hitP.xz / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      traceVegCell(ro, rd, baseCell + vec2(float(i), float(j)), CELL, vh);
    }
  }
  vec3 fgP = ro + rd * min(maxRange * 0.45, 48.0);
  vec2 fgCell = floor(fgP.xz / CELL);
  if (length(fgCell - baseCell) > 1.5) {
    for (int j = -1; j <= 1; j++) {
      for (int i = -1; i <= 1; i++) {
        traceVegCell(ro, rd, fgCell + vec2(float(i), float(j)), CELL, vh);
      }
    }
  }
}

// --- Physically Inspired Colorado-Plateau Sandstone, Stratified Mesas & Point-Bar Material ---
vec3 rockMaterial(vec3 p, vec3 N, MeanderHit m, float footprint) {
  vec2 q = p.xz;
  float dip = bedDip(q);
  float wY = riverGrade(m.u);
  float aboveW = p.y - wY;
  float z = p.y - dip;

  // Multi-layered Wingate / Kayenta / Navajo sandstone stratigraphy (works on BOTH canyon cliffs and distant mesas!)
  float bedWave=fbm(vec2(z*.45,dot(q,vec2(.04,.03))));
  vec3 col=mix(vec3(.246,.115,.083),vec3(.45,.196,.102),band(17.,48.,z));
  col=mix(col,vec3(.51,.316,.187),band(57.,67.,z));
  col*=.76+.48*bedWave;
  // Manganese-iron desert varnish streaks dripping vertically down steep outer cutbanks & mesa scarps
  float steep = 1.0 - band(0.42, 0.82, N.y);
  float streak=fbm(R2*q*.064+z*.017);
  vec2 datum=R2*q;
  float level=z+.48*fbm3(datum*.18)+.11*vnoise(datum*1.14);
  float shale=fbm3(vec2(level*.61,.036*datum.y+fbm3(datum*.18)*.37));
  col*=1.+.98*(shale-.49)*(1.-band(.18,.65,footprint));
  col=mix(col,vec3(.46,.278,.16),.4*band(.55,.73,bedWave));
  vec2 plane=vec2(dot(q,vec2(.85,.53)),z);
  vec2 plane2=vec2(dot(q,vec2(-.53,.85)),z);
  float face=abs(dot(N.xz,vec2(.85,.53)));
  float beds=mix(fbm3(plane*vec2(.24,1.85)),fbm3(plane2*vec2(.24,1.85)),face);
  float branch=fbm3(q*.65+vec2(z*.06,z*.11));
  float fissure=band(.5,.9,fbm3(q*.36));
  float rough=1.-band(.16,.92,footprint);
  col*=1.+steep*rough*(.68*(beds-.5)+.67*(branch-.5)-.31*fissure);
  col*=mix(vec3(.76,.69,.65),vec3(1.19,1.14,1.),fbm(q*.079+z*.023));
  float varnish = steep * band(0.43, 0.73, streak) * band(6.0, 20.0, aboveW);
  col = mix(col, vec3(0.058, 0.044, 0.050), varnish * 0.49);

  // Dark damp alcove patina & iron-oxide seepage inside basal outer undercut overhangs
  float overhang = (1.-band(-.32,.05,N.y));
  float dampAlcove = (1.0 - band(0.0, 9.0, aboveW)) * sat(m.outer + 0.25) * (0.45 + 0.55 * overhang);
  col = mix(col, col * vec3(0.38, 0.34, 0.32), dampAlcove * 0.74);

  // Rich process-driven material contrast:
  // 1) Active deposition on inner floodplain & point-bar scrolls (damp silt, sorted cobbles, lush sedge/willow understory)
  float inner01 = sat(0.5 - 0.5 * m.outer);
  float floodPlain = inner01 * (1.0 - band(2.8, 12.5, aboveW)) * band(0.56, 0.88, N.y);
  float scrollBand = 0.5 + 0.5 * sin(m.dist * 0.46 + 1.5 * fbm3(q * 0.055));
  vec3 barSand   = vec3(0.62, 0.50, 0.35);
  vec3 barCobble = vec3(0.30, 0.24, 0.19);
  vec3 floodSilt = vec3(0.24, 0.22, 0.14); // damp overbank silt & sparse sedge turf on inner floodplain bench!
  vec3 cobbleCol = mix(barCobble, barSand, 0.30 + 0.48 * scrollBand + 0.22 * fbm(q * 0.45));
  float sedgeBand = band(1.4, 5.5, aboveW) * (1.0 - band(6.5, 11.5, aboveW)) * band(0.32, 0.72, fbm(q * 0.12));
  cobbleCol = mix(cobbleCol, mix(floodSilt, vec3(0.14, 0.21, 0.075), 0.55), sedgeBand * 0.78);
  vec3 cl = cells(q / 0.36);
  float clastFade = 1.0 - band(0.04, 0.48, footprint);
  vec3 clTint = mix(vec3(0.58, 0.52, 0.48), vec3(1.28, 1.20, 1.06), cl.z);
  cobbleCol = mix(cobbleCol, cobbleCol * clTint, (1.0 - band(0.12, 0.44, cl.x)) * 0.62 * clastFade);
  col = mix(col, cobbleCol, floodPlain * 0.94);

  // 2) Active erosion on outer cutbank & thinned meander neck fin: raw freshly spalled red-ochre Wingate rock
  float rawErode = sat(m.outer * 0.7 + m.neckProx * 0.85) * steep;
  col = mix(col, col * vec3(1.12, 0.94, 0.86), rawErode * 0.45);

  // 3) Relict weathered upland slickrock & distant stratified Colorado-Plateau mesas (warm red-ochre mesa slopes, not washed-out white!)
  float flatTop = band(0.76, 0.94, N.y) * band(18.0, 32.0, aboveW);
  vec3 slick = mix(vec3(0.42, 0.23, 0.125), vec3(0.62, 0.42, 0.24), fbm(q * 0.095));
  vec3 flag = cells(q / 3.2);
  float crack = 1.0 - band(0.02, 0.14, flag.y);
  slick = mix(slick, vec3(0.20, 0.11, 0.068), crack * 0.48 * (1.0 - band(0.10, 0.85, footprint)));
  float scrubPatch = band(0.50, 0.76, fbm(q * 0.11 + 5.3));
  slick = mix(slick, vec3(0.14, 0.17, 0.085), scrubPatch * 0.48);
  col = mix(col, slick, flatTop * 0.76);
  // Warm iron-oxide strata tint on distant horizon mesas so they read as Colorado-Plateau redrock
  float farMesaSlope = band(270.0, 420.0, length(q - vec2(0.0, 85.0))) * (1.0 - band(0.78, 0.95, N.y));
  col = mix(col, mix(vec3(0.44, 0.21, 0.11), vec3(0.66, 0.43, 0.25), band(0.25, 0.75, bedWave)), farMesaSlope * 0.62);

  // Capillary wet darkened shoreline & damp silt-cobble fringe (irregular organic height, zero hard cutout edge!)
  float fracture=(1.-band(.02,.14,cells(R2*q*vec2(.25,.38)*.67+.28*vec2(vnoise(q*.5),vnoise(q*.43+18.))).y))*band(.39,.66,fbm3(q*.072));
  col*=1.-.22*fracture*band(10.,23.,p.y)*(1.-band(35.,48.,m.dist));
  float wetMargin = 1.0 - band(-0.10, 1.85 + 0.55 * fbm3(q * 0.32), aboveW);
  col *= mix(1.0, 0.44, wetMargin);

  // Fine sandstone cross-bedding grit
  float fine = (fbm3(q * 4.5 + p.y * 2.3) - 0.5) * (1.0 - band(0.04, 0.48, footprint));
  col *= 0.90 + 0.20 * fbm3(q * 0.42) + 0.64 * fine;
  return col;
}

// --- Sky & Desert Atmosphere ---
vec3 sky(vec3 v, vec3 sun, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.052, 0.18, 0.49);
  vec3 horizon = mix(vec3(0.66, 0.74, 0.82), vec3(0.96, 0.77, 0.55), pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.45));
  c += vec3(0.46, 0.28, 0.12) * pow(s, 6.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.65, 1.35) + vec2(18.0, 11.0);
  float drift = phase*.065;
  float cloud = 0.66 * fbm(q * 0.68 + vec2(drift, 0.0)) + 0.24 * fbm(q * 2.4 - vec2(0.0, drift)) + 0.10 * vnoise(q * 8.0);
  float lag=fract(phase+.5)*.065;
  cloud=mix(.66*fbm(q*.68+vec2(lag,0.))+.24*fbm(q*2.4-vec2(0.,lag))+.10*vnoise(q*8.),cloud,.5-.5*cos(TAU*phase));
  float vapor = band(0.46, 0.72, cloud) * band(0.015, 0.18, y);
  vec3 cDark = mix(vec3(0.56, 0.60, 0.68), vec3(0.84, 0.74, 0.66), pow(s, 2.5));
  vec3 cLit = vec3(1.24, 1.12, 0.94);
  c = mix(c, mix(cDark, cLit, band(0.46, 0.70, cloud) * (0.55 + 0.45 * pow(s, 2.0))), vapor * 0.78);
  c += vec3(0.55, 0.38, 0.18) * pow(s, 26.0) + vec3(2.8, 2.2, 1.5) * band(0.9996, 0.99995, s);
  return c;
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

float calcShadow(vec3 p, vec3 sun) {
  float vis = 1.0;
  float t = 0.29;
  for (int i = 0; i < 68; i++) {
    vec3 a = p + sun * t;
    if (a.y > 180.0) break;
    float h = mapRockFast(a);
    vis = min(vis, sat(0.5 + 8.5 * h / max(t, 0.5)));
    if (vis < 0.005) break;
    t += clamp(h * 0.78, 0.44 + t * 0.034, 26.0);
    if (t > 440.0) break;
  }
  return vis;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT)
vec3 calcRockNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapRockFast(p + k.xyy * eps) +
    k.yyx * mapRockFast(p + k.yyx * eps) +
    k.yxy * mapRockFast(p + k.yxy * eps) +
    k.xxx * mapRockFast(p + k.xxx * eps)
  );
}

// Dual-phase seamless 3.0s flow-advected river normal & fine current foam ribbons in curvilinear (s, d) space
void sampleRiverFlow(vec2 q, MeanderHit m, float phase, float footprint, out vec3 wn, out float foam) {
  vec2 T=normalize(curveVel(m.u));
  vec2 B=vec2(-T.y,T.x);
  float flood=step(.5,uOpen);
  float speed=3.9+1.8*flood+1.5*m.outer+1.9*(1.-band(2.,13.,m.dist));
  float a=fract(phase+.5), b=phase;
  float w=.5-.5*cos(TAU*b);
  vec2 pa=q-T*(a-.5)*speed+19.,pb=q-T*(b-.5)*speed;
  float scale=1.-band(.21,1.84,footprint);
  vec2 r=mix(vec2(fbm3(pa*.83),fbm3(pa*1.13+31.)),vec2(fbm3(pb*.83),fbm3(pb*1.13+31.)),w)-.5;
  float eddy=fbm3(q*.095+1.1*r);
  // Short ripples elongated across the streamline with a separate,
  // lower-frequency moving envelope for open reaches.
  float ripple=mix(vnoise(vec2(dot(pa,vec2(.74,.67))*4.7,dot(pa,vec2(-.67,.74))*1.4)),
                   vnoise(vec2(dot(pb,vec2(.74,.67))*4.7,dot(pb,vec2(-.67,.74))*1.4)),w);
  r+=vec2(.67,.42)*(ripple-.5)*(1.-band(.06,.3,footprint));
  float crossFlow=m.dSigned+1.75*eddy+.45*r.x;
  float froth=mix(fbm3(vec2(m.u*38.-a*speed*.31,crossFlow*.85)+37.),
                  fbm3(vec2(m.u*38.-b*speed*.31,crossFlow*.85)),w);
  float rapid=band(.48,.81,eddy+.12*m.outer+.12*flood+.055*band(7.,12.,m.dist));
  vec2 shortWave=mix(vec2(vnoise(pa*3.1),vnoise(pa*4.2)),vec2(vnoise(pb*3.1),vnoise(pb*4.2)),w)-.5;
  r+=shortWave*.32*(1.-band(.07,.26,footprint));
  vec2 tilt=(T*r.x+B*r.y*.57)*(.16+.29*rapid)*(.4+.6*scale);
  wn=normalize(vec3(tilt.x,1.,tilt.y));
  foam=(.43+.57*scale)*(band(.56,.84,froth)*(.044+.57*rapid)+rapid*.33*band(.13,.34,r.x));

}

void main() {
  float phase = fract(uTime / 3.0);

  // Camera contract:
  // Hero: Elevated south-rim overlook framing sandstone rim slabs in foreground corners,
  // BOTH gleaming river limbs pinching the razor-narrow bedrock meander neck, the full asymmetric
  // horseshoe loop (terraced slip-off core & cobble scroll bars vs sheer outer cutbanks), and stratified mesas!
  vec3 EYE     = vec3(-65., 222., -102.);
  vec3 LOOK    = vec3(  4., 23., 83.);
  // Close: Elevated canyon-bench view framing the lowered meander neck saddle, overhanging 3D basal
  // undercut cutbank alcove, flowing river, and terraced inner alluvial floodplain with cobble scrolls & shrubs!
  vec3 CLOSE   = vec3(-59., 48., 42.);
  vec3 CLOOK   = vec3(-4., 14., 21.);
  // Reverse: Far north outer-rim overlook looking back over the horseshoe promontory and narrow neck
  vec3 REVERSE = vec3( 42.0, 142.0, 238.0);
  vec3 RLOOK   = vec3( -4.0,  42.0,  28.0);

  vec3 eye = EYE, look = LOOK;
  bool wantClose = (uView == 1) || (uView == 0 && uCamMode == 1);
  if (wantClose) {
    eye = CLOSE;
    look = CLOOK;
  }
  if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = wantClose ? 0.52 : 0.628;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  // Lighting modes
  vec3 sunHero = normalize(vec3(-0.71, 0.54, -0.22));
  vec3 sun = sunHero;
  vec3 sunCol = vec3(2.30,1.73,1.30);
  vec3 skyAmb = vec3(.206,.306,.495);

  if (uLightMode == 2 || (uLightMode == 0 && uLight == 2)) {
    sun = normalize(vec3(0.88, 0.18, -0.44));
    sunCol = vec3(2.58, 1.54, 0.88);
    skyAmb = vec3(0.20, 0.28, 0.44);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(0.18, 0.25, 0.95));
    sunCol = vec3(2.45, 1.65, 1.02);
    skyAmb = vec3(0.26, 0.36, 0.54);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.26, 0.92, -0.28));
    sunCol = vec3(1.88, 1.78, 1.58);
    skyAmb = vec3(0.28, 0.38, 0.54);
  }

  const float FAR = 1850.0;
  float t = 0.2, tPrev = 0.2;
  bool hit = false;
  bool hitWater = false;
  int maxSteps = uReference ? 640 : 480;
  float stepMul = uReference ? 0.48 : 0.73;

  float ceiling = 190.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  }

  MeanderHit mHit;
  for (int i = 0; i < 640; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 2.0 && rd.y > 0.02) {
      t = FAR + 1.0;
      break;
    }
    float dRock = mapRock(p, mHit);
    float wLevel = riverGrade(mHit.u);
    // Include the full width of inundated bars.
    float dWater = (mHit.dist < 44.0) ? (p.y - wLevel) : 999.0;
    float dScene = min(dRock, dWater/max(.16,-rd.y+.055));
    float hitEps = max(.003,t*(uReference?.0001:.00028));
    if (dScene <= hitEps) {
      hit = true;
      hitWater = (dWater < dRock);
      break;
    }
    tPrev = t;
    float localMul = stepMul+band(120.,310.,float(i))*.65;
    float minStep = .4*hitEps;
    float maxStep = min(18.0, FAR * 0.011);
    t += clamp(dScene * localMul, minStep, maxStep);
  }

  if (hit) {
    float a = tPrev, b = t;
    for (int k = 0; k < 5; k++) {
      float mid = 0.5 * (a + b);
      vec3 pm = eye + mid * rd;
      float dR = mapRock(pm, mHit);
      float dW = (mHit.dist < 44.0) ? (pm.y - riverGrade(mHit.u)) : 999.0;
      if (min(dR, dW) > 0.0) a = mid;
      else b = mid;
    }
    t = b;
    vec3 pf = eye + t * rd;
    float dR = mapRock(pf, mHit);
    float dW = (mHit.dist < 44.0) ? (pf.y - riverGrade(mHit.u)) : 999.0;
    hitWater = (dW <= dR + .001);
  }

  VegHit vh;
  traceVegetation(eye, rd, hit ? t : FAR, vh);
  bool hitVeg = (vh.species >= 0.0 && vh.t < (hit ? t : FAR));

  vec3 color = sky(rd, sun, phase);

  if (hitVeg) {
    vec3 p = eye + vh.t * rd;
    float vis = calcShadow(p + vec3(0.0, 0.55, 0.0), sun);
    float nd = sat(dot(vh.N, sun));
    float backLit = pow(sat(dot(rd, sun)), 3.0) * 0.45 * vis;
    vec3 lit = vh.albedo * (skyAmb * (0.55 + 0.45 * vh.N.y) + sunCol * (nd * vis + backLit));
    float haze=1.-exp(-.00038*vh.t-.0018*max(0.,vh.t-360.));
    color = mix(lit, sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90, haze);

    if (uDebug == 1) {
      color = mix(vec3(0.55, 0.72, 0.22), vec3(0.10, 0.88, 0.52), vh.species) * (0.5 + 0.5 * nd);
    } else if (uDebug == 2) {
      color = vec3(0.18, 0.92, 0.32) * (0.55 + 0.45 * vh.age);
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.001, t / uResolution.y);
    float wLevel = riverGrade(mHit.u);
    float bedH = terrainHeightEx(p.xz, wLevel - 0.5, false, mHit);
    float waterDepth = max(0.0, wLevel - bedH);

    if (hitWater && waterDepth > 0.01) {
      vec3 wn;
      float foam;
      sampleRiverFlow(p.xz, mHit, phase, footprint, wn, foam);
      float vis = calcShadow(p + vec3(0.0, 0.25, 0.0), sun);
      vec3 refl = reflect(rd, normalize(mix(vec3(0,1,0),wn,.42)));
      vec3 reflected = mix(vec3(.28,.32,.37),sky(refl, sun, phase),.62);
      vec3 skyReflection=reflected;

      float rt = 1.2;
      for (int ri = 0; ri < 23; ri++) {
        vec3 rp = p + refl * rt;
        if (rp.y > 145.0) break;
        MeanderHit rm;
        float dr = mapRock(rp, rm);
        if (dr < 0.25) {
          vec3 rn = calcRockNormal(rp, 0.65);
          vec3 rAlb = rockMaterial(rp, rn, rm, footprint * 3.0);
          reflected = mix(vec3(.33,.36,.41),rAlb * (skyAmb * (0.45 + 0.55 * rn.y) + sunCol * max(0.0, dot(rn, sun)) * 0.85),.68);
          reflected=mix(reflected,skyReflection,band(24.,119.,rt));
          break;
        }
        rt += clamp(dr * 1.3, 1.25, 16.0);
        if (rt > 260.0) break;
      }

      float fres = .066+.64*pow(1.-sat(dot(-rd,wn)),4.);
      // Wavelength-dependent Beer-Lambert shallow-water attenuation revealing submerged cobble/sand toe shelf!
      vec3 baseWater = mix(vec3(.032,.089,.079)*(.64+.74*fbm3(p.xz*.065)+.86*wn.x+.61*wn.z), vec3(0.24, 0.145, 0.085), step(0.5, uOpen));
      vec3 bedP = vec3(p.x, bedH, p.z);
      vec3 bedAlb = rockMaterial(bedP, vec3(0.0, 1.0, 0.0), mHit, footprint);
      // Subtle refracted underwater sun caustics on shallow cobbles (< 1.5 m depth)
      float caust = 0.85 + 0.25 * vnoise(p.xz * 2.2 + wn.xz * 4.0) * (1.0 - band(0.3, 1.8, waterDepth));
      vec3 shallowBed = bedAlb * (skyAmb * 0.80 + sunCol * 0.62 * vis * caust);
      vec3 transCol = exp(-waterDepth * mix(vec3(1.45, 0.58, 0.50), vec3(2.4, 2.1, 1.9), step(0.5, uOpen)));
      vec3 deepCol = baseWater * (skyAmb * 1.25 + sunCol * (0.30 + 0.55 * vis));
      vec3 waterBody = shallowBed * transCol + deepCol * (1.0 - transCol);
      float spec=pow(sat(dot(refl,sun)),155.)*vis*.9;
      float glitter=pow(sat(dot(refl,normalize(sun+vec3(0.,.68,0.)))),14.);
      reflected+=vec3(.68,.76,.89)*glitter*band(.02,.17,abs(wn.z)+.55*abs(wn.x));
      // Fresnel fades smoothly to damp rock specular at ultra-shallow zero-depth edge (eliminating hard water cutout!)
      float edgeSoft = band(0.0, 0.35, waterDepth);
      color = mix(waterBody, reflected * (0.68 + 0.32 * vis), fres * (0.35 + 0.65 * edgeSoft)) + sunCol * spec * edgeSoft;
      vec3 foamCol = vec3(0.88, 0.86, 0.80) * (skyAmb * 0.9 + sunCol * (0.35 + 0.65 * vis));
      // Keep foam strictly inside turbulent mid-channel/outer-bend shear (never a bright shoreline outline!)
      color = mix(color, foamCol, sat(foam * 0.31 * band(0.18, 0.75, waterDepth)));
      color = mix(shallowBed, color, band(0.0, 0.18, waterDepth));

      if (uDebug == 1) {
        float sFlow = mHit.u * 4.5 - fract(phase) * 2.0;
        float chevron = band(0.72, 0.92, cos((sFlow - abs(mHit.dSigned) * 0.18) * PI));
        float progress = sat((mHit.u + 3.6) / 7.2);
        vec3 flowCol = mix(vec3(0.05, 0.45, 0.95), vec3(0.05, 0.95, 0.65), progress);
        color = mix(flowCol, vec3(1.0, 0.98, 0.75), chevron * 0.75);
      } else if (uDebug == 2) {
        float cl = 1.0 - band(0.4, 1.8, mHit.dist);
        color = mix(vec3(0.06, 0.32, 0.72) * (0.4 + 0.6 * sat(waterDepth / 3.2)), vec3(1.0, 1.0, 1.0), cl);
      }
    } else {
      float eps = max(.037, footprint*.62);
      vec3 N = calcRockNormal(p, eps);
      vec3 albedo = rockMaterial(p, N, mHit, footprint);

      float fade = 1.0 - band(.08,.64,footprint);
      if (fade > 0.01) {
        vec2 b = p.xz * 0.48 + vec2(p.y * 0.34, 0.0);
        vec3 bump = vec3(vnoise(b + vec2(0.15, 0.0)) - vnoise(b - vec2(0.15, 0.0)),
                         0.0,
                         vnoise(b + vec2(0.0, 0.15)) - vnoise(b - vec2(0.0, 0.15)));
        vec2 wallUV=vec2(dot(p.xz,vec2(.73,.61)),p.y);
        float flute=fbm3(wallUV*vec2(2.7,.87))-.5;
        float grit=fbm3(p.xz*2.2+p.y*1.41)-.5;
        N = normalize(N + fade * (.41*bump+vec3(grit,.58*flute,flute)*.63));
        albedo*=1.+fade*(.49*grit+.29*flute);
      }

      float vis = calcShadow(p + N * .19, sun);
      float nd = max(dot(N, sun), 0.0);
      float gorgeBounce = (1.0 - band(0.0, 52.0, p.y - wLevel)) * (0.35 + 0.65 * (1.0 - abs(N.y)));
      vec3 bounceCol = vec3(0.36, 0.16, 0.072) * gorgeBounce * 0.52;
      float ao = sat(0.45 + 0.55 * N.y) * (1.0 - 0.36 * (1.-band(-.35,.05,N.y)));
      float a1=mapRockFast(p+N*.95);
      float a2=mapRockFast(p+N*4.2);
      float occlusion=.54+.23*sat(a1*3.)+.23*sat(a2*.78);
      vec3 illum = (skyAmb * (.35+.75*ao) + bounceCol + sunCol * nd * vis)*occlusion;
      color = albedo * illum;

      float wet = 1.0 - band(0.0, 1.5, p.y - wLevel);
      vec3 hv = normalize(sun - rd);
      color += sunCol * pow(max(dot(N, hv), 0.0), 48.0) * (.008+.048*wet) * vis;

      if (uDebug == 1) {
        float shade = 0.45 + 0.55 * max(dot(N, sun), 0.0);
        vec3 outerC = vec3(0.95, 0.22, 0.10);
        vec3 innerC = vec3(0.10, 0.72, 0.82);
        vec3 neutC  = vec3(0.42, 0.42, 0.44);
        vec3 mech = mHit.outer > 0.0 ? mix(neutC, outerC, sat(mHit.outer))
                                     : mix(neutC, innerC, sat(-mHit.outer));
        mech = mix(mech, vec3(1.0, 0.84, 0.12), sat(mHit.neckProx * 1.35));
        float isOverhang = (1.-band(-.22,.02,N.y));
        mech = mix(mech, vec3(1.0, 0.15, 0.85), isOverhang);
        color = mech * shade;
      } else if (uDebug == 2) {
        float elevLine = 1.0 - band(0.0, 0.22, abs(fract(p.y / 5.0) - 0.5) * 5.0);
        float distLine = 1.0 - band(0.0, 0.45, abs(fract(mHit.dist / 15.0) - 0.5) * 15.0);
        vec3 normCol = N * 0.5 + 0.5;
        color = mix(normCol * 0.78, vec3(0.05, 0.05, 0.06), elevLine * 0.65);
        color = mix(color, vec3(1.0, 0.88, 0.25), distLine * 0.62);
      }
    }

    if (uDebug == 0) {
      float haze = 1.-exp(-.00038*t-.0018*max(0.,t-360.));
      vec3 fogCol = mix(sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90,
                        vec3(.44,.51,.66), .72);
      color = mix(color, fogCol, haze);
    }
  } else if (uDebug == 2) {
    color = vec3(0.14, 0.16, 0.20);
  }

  if (uDebug == 0) {
    color = aces(color * 1.02);
  }

  if (uLightMode == 1) {
    float lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(lum);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1) {
    outCol = vec3(outCol.r);
  }
  fragColor = vec4(outCol, 1.0);
}
