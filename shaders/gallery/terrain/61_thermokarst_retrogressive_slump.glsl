#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-61-thermokarst-retrogressive-slump
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT), https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT), https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Polynomial smooth minimum adapted from Inigo Quilez (MIT), https://iquilezles.org/articles/smin/
// Geomorphological formulation (horseshoe retrogressive thaw slump scarp, Voronoi polygon-aligned
// recessed ice wedges and tabular ground ice, jagged stepped rotational thaw blocks, unblocked
// viscous saturated debris tongue, domain-warped lake sediment plume, and relief-integrated Arctic heath) is original.
precision highp float;
precision highp int;

// Retrogressive thaw slump on an Arctic permafrost lakeshore.
// Features an organic ice-wedge polygon tundra plateau, rugged horseshoe ablation headwall exposing
// polygon-aligned vertical foliated ice wedges & dark-banded ground ice beneath a sagging
// fibrous peat lip, jagged stepped rotational thaw blocks, a glossy saturated debris tongue
// pouring cleanly into the thermokarst lake, and a billowing turbid sediment plume.
// World coordinates in metres; +Y up.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = natural Arctic landscape; > 0.5 = ice-wedge polygon & turbidity contour overlay
uniform int uLightMode;   // 0 = Hero, 1 = Strict Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up on headwall ice wedges & stepped thaw blocks
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (across-lake view back into slump & plume)
uniform int uLight;       // 0 = Default hero sun, 1 = High daylight, 2 = Grazing, 3 = Backlit
uniform int uDebug;       // 0 = Beauty, 1 = Thermal/hydrologic slump zones & ice-wedge exposure, 2 = Normals, bathymetry & representation
uniform float uSlide;     // lateral camera translation in metres
uniform int uReference;   // 0 = Real-time traversal, 1 = Higher precision traversal & micro-detail
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR     = 2400.0;
const float SLOPE   = 3.4;
const float HAZE    = 870.0;
const float WATER_Y = 0.0;

// Slump amphitheater center and outlet direction pointing ENE cleanly into the middle-right lake!
const vec2 SLUMP_C  = vec2(-22.0, 20.0);
const vec2 OUT_DIR  = vec2(0.951057, 0.309017);
const vec2 OUT_PERP = vec2(-0.309017, 0.951057);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R * p * 2.04 + vec2(-11.4, 9.2);
  s += 0.14 * vnoise(p);
  p = R * p * 2.02 + vec2(5.7, 13.6);
  s += 0.08 * vnoise(p);
  return s;
}

float fbm3(vec2 p) {
  float s = 0.58 * vnoise(p);
  p = R * p * 2.05 + vec2(11.3, -4.9);
  s += 0.28 * vnoise(p);
  p = R * p * 2.03 + vec2(-7.2, 8.1);
  s += 0.14 * vnoise(p);
  return s;
}

float ridge(vec2 p) {
  float v = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.004);
}

// Organic domain-warped Voronoi ice-wedge polygon network
// (shared between upland tundra troughs AND exposed headwall ice wedges!)
vec3 icePolygons(vec2 p) {
  vec2 w = vec2(fbm3(p * 0.068 + vec2(3.1, -1.9)), fbm3(p * 0.068 + vec2(-5.4, 7.2))) - 0.5;
  vec2 q = p / 13.5 + 0.34 * w;
  vec2 b = floor(q);
  float d1 = 8.0, d2 = 9.0, idh = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b + vec2(float(i), float(j));
      vec2 h = hash22(g);
      vec2 v = g + 0.12 + 0.76 * h - q;
      float d = dot(v, v);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        idh = h.x;
      } else {
        d2 = min(d2, d);
      }
    }
  }
  return vec3(sqrt(d1), sqrt(d2) - sqrt(d1), idh);
}

// Thermokarst lakeshore signed distance: negative = upland plateau, positive = lake basin
float lakeSignedDist(vec2 p) {
  float shoreX = 16.0 + 16.0 * sin(p.y * 0.0115 - 0.30) + 6.5 * sin(p.y * 0.026 + 0.8);
  float dWest = p.x - shoreX;
  // Curving opposite thermokarst lakeshore ~180-250m across the water
  float farShore = length((p - vec2(108.0, 72.0)) * vec2(0.76, 0.68)) - 134.0
                 - 18.0 * fbm3(p * 0.0075 + vec2(2.3, -4.1));
  return min(dWest, -farShore);
}

// Jagged, irregular detached permafrost turf thaw blocks slumped below the headwall
void addThawBlock(vec2 uv, vec2 c, vec2 halfSz, float yaw, float baseElev, float hTop, float tiltU,
                  inout float blockH, inout float blockTopMask, inout float blockSideMask) {
  vec2 d = uv - c;
  float cs = cos(yaw), sn = sin(yaw);
  vec2 loc = vec2(d.x * cs + d.y * sn, -d.x * sn + d.y * cs);
  if (abs(loc.x) > halfSz.x + 3.2 || abs(loc.y) > halfSz.y + 3.2) return;

  // Heavy irregular organic fracture warp so blocks look like torn tundra chunks, NOT rectangles!
  vec2 warp = vec2(fbm3(uv * 0.32 + c * 0.17), fbm3(uv * 0.32 + c * 0.23 + 11.4)) - 0.5;
  vec2 q = abs(loc + (2.9+1.8*hash12(c))*warp) - halfSz * (0.72 + 0.49 * vnoise(loc * 0.45 + c));
  float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
  if (sd > 2.4) return;

  float decay=band(-19.,6.,uv.x)*.65+.35*hash12(c);
  float body = 1.0 - band(-.42-.7*decay, 1.23+1.34*decay, sd+.36*(fbm3(uv*2.5)-.5)+.62*(fbm3(uv*1.3)-.5));
  float topM = (1.0 - band(-.95,.16,sd)) * band(.18,.52,fbm3(uv*.46+c)+.14*(hTop-2.));
  topM*=1.-band(.57,.97,decay+.46*(fbm3(uv*.86)-.42));
  float sideM = body * (1.0 - topM);
  float hummock = 0.83 * (fbm3(uv * 0.68 + c) - 0.5);
  float tiltedTop = baseElev + hTop*(1.-.25*decay) + tiltU * loc.x + hummock+.18*topM*band(.34,.74,fbm3(uv*3.65));
  float h = mix(baseElev-.35,tiltedTop,body)-body*.36*band(.6,.83,fbm3(uv*1.14));
  if (h > blockH) {
    blockH = h;
    blockTopMask = topM;
    blockSideMask = sideM;
  }
}

struct SlumpSample {
  float h;
  float plateauH;
  float bluffMask;
  float scarMask;      // 1 inside horseshoe slump bowl & open breached chute
  float headwallMask;  // 1 on steep active ablation headwall scarp
  float wallFrac;      // [0, 1] vertical fraction up the headwall
  float peatLipMask;   // ragged overhanging fibrous peat mat lip at top of headwall
  float blockTopMask;  // intact mossy turf riding atop jagged stepped thaw blocks
  float blockSideMask; // torn dark frozen-peat sides of thaw blocks
  float mudTongueMask; // glossy saturated liquefied debris tongue & emergent mudflow shoals
  float subApronMask;  // irregular shallow deposited mud/silt apron extending beneath turbid water
  float stream;
  float mudWrinkle;    // curved downstream-convex mudflow compression wrinkles
  float leveeMask;     // lateral mudflow levees
  float polyEdge;      // ice-wedge polygon trough distance (Voronoi d2 - d1)
  float polyCenter;    // cell interior distance (for tiny low-center thaw puddles)
  vec2  slumpUV;       // local slump coordinates (u = toward lake, v = across)
};

float backland(vec2 p){
 float d=length(p);
 float shoulder=exp(-sq((p.y-149.)/150.)-sq((p.x+326.)/97.));
 float valley=exp(-sq((p.y+68.)/100.));
 return band(105.,340.,d)*(shoulder*21.+(1.-.78*valley)*(50.*fbm4(p*.006)+8.*ridge(p*.018)+4.2*fbm3(p*.053)+1.5*ridge(p*.14)))
     +band(400.,850.,d)*(20.+42.*ridge(p*.004)+16.*fbm4(p*.014));
}
SlumpSample evalTerrainFull(vec2 p) {
  SlumpSample ss;
  vec2 rel = p - SLUMP_C;
  float u = dot(rel, OUT_DIR);   // < 0 back toward horseshoe headwall; > 0 out into lake
  float v = dot(rel, OUT_PERP);  // across amphitheater
  ss.slumpUV = vec2(u, v);

  vec3 poly = icePolygons(p);
  ss.polyEdge = poly.y;
  ss.polyCenter = poly.x;

  // --- Intact Permafrost Polygon Tundra Plateau & Thermokarst Lake Basin ---
  float dLake = lakeSignedDist(p)+12.*(fbm4(p*.038)-.5)+2.*(fbm3(p*.23)-.5);
  // Natural shoreline bluff transition
  float point=exp(-sq((p.y+4.)/17.));
   float cutbank=fbm4(vec2(p.y*.24,p.x*.084));
   float gash=band(.54,.81,cutbank);
   dLake+=2.9*gash+1.05*(fbm3(p*.72)-.5)-point*1.;
   float bluffT=band(-7.,13.+3.*(cutbank-.5),dLake);
  float flatUpland = 1.0 - band(-11.0, -1.0, dLake); // polygons ONLY on flat plateau, NEVER on steep lake bluffs!

  // Subtle organic low-centered polygon relief + mossy tussock micro-undulation
  float polyRim    = 0.10 * exp(-sq((poly.y - 0.16) / 0.12)) * flatUpland;
  float polyTrough = 0.12 * exp(-poly.y * 17.0) * flatUpland;
  float hummock    = 0.32 * (fbm3(p * 0.34) - 0.5) * flatUpland;
  float heath=band(.36,.68,fbm3(p*.18+15.));
   // Keep the rooted heath silhouette stable at subpixel scales.
  float clump=fbm3(p*2.1+4.);
  float mat=band(.38,.79,clump)*heath;
   float knoll=exp(-sq((u+22.)/26.)-sq((v+19.)/19.));
   float plateauUndul = 11.6+6.7*knoll+2.3*fbm4(p*.061) + 4.4 * fbm4(p * 0.011) + 2.72 * fbm3(p * 0.036) + (polyRim - polyTrough) + hummock+.49*mat+.13*heath*(fbm3(p*5.)-.5);

  float lakeBed = -0.35 - 3.2 * band(0.0, 46.0, dLake) + 0.35 * fbm3(p * 0.045);
  // Natural eroded coastal bluff slump rills on the opposite & unaffected shoreline
  float bluffMask = band(-12.0, -3.5, dLake) * (1.0 - band(7.0, 15.0, dLake));
  float bluffRill = (fbm4(p*.65)-.5)*.86*bluffMask + 2.42 * (fbm3(p * 0.18) - 0.5) * bluffMask;
  float bench=band(.28,.47,bluffT)*(1.-band(.61,.78,bluffT));
   float intactH=mix(plateauUndul,lakeBed,bluffT)+bluffRill+bench*(.91-1.2*gash)+bluffMask*(.94*mat+.34*(fbm3(p*2.7)-.5));

  // Distant rolling Arctic tundra foothills on the far horizon (> 280m)

  float farHills = backland(p);
   float plateauH = mix(intactH,16.+farHills,band(110.,165.,length(p)));

   // --- Horseshoe Retrogressive Thaw Slump Geometry (Organic Flared Mouth, Zero Rectangular Canal!) ---
  float ang = atan(v,u+1e-6);
  float wedgeAlcove = .86 * exp(-poly.y * 18.0) * (1.0 - band(16.0, 30.0, u));
  float rBowl = 31.5+7.*exp(-sq((v+11.)/9.))-5.*exp(-sq((v-7.)/6.)) + 5.8 * sin(ang * 3.0 + 0.5) + 9.8 * (fbm4(p * 0.078) - 0.5) + wedgeAlcove;

  float uClamped = min(u, 6.0);
  float dBowl = length(vec2(uClamped, v)) - rBowl;
  // Gently flaring, organically curved outlet chute transitioning smoothly into the lakeshore
  float chuteHalfW = mix(rBowl * 0.90, 25.5, band(8.0, 46.0, u))
                   + 3.6 * sin(u * 0.065 + 0.4) + 3.2 * (fbm3(p * 0.068 + 3.1) - 0.5);
  float dChute = abs(v) - chuteHalfW;
  float dScar=mix(dBowl,smin(dBowl,dChute,6.5),band(2.,12.,u));
  float scarActive = 1.0 - band(64.0, 86.0, u);

  // Steep rugged headwall at back of horseshoe; softer slumped cheek slopes flaring out toward shoreline
  float wallWidth = mix(7.4, 20., band(14.0, 44.0, u));
  float fluteNoise = 3.7*(fbm4(p*.37)-.5)+.93*(fbm3(p*1.42)-.5);
  float headSlopeT = band(-wallWidth, 1.0, dScar + fluteNoise);
  float scarMask = (1.0 - headSlopeT) * scarActive;

  // Slump floor: slopes smoothly from +3.2m beneath headwall down BELOW lake level (-1.6m) into the lake basin,
  // so ONLY the irregular multi-fingered deposited debris apron rises gently through WATER_Y = 0.0!
  float floorBase = mix(3.2,-2.2,band(-26.,57.,u))+.46*fbm3(p*.068);

  // --- Jagged Stepped Rotational Thaw Blocks (terraced below the horseshoe headwall) ---
  float blockH = floorBase - 1.0;
  float bTop = 0.0, bSide = 0.0;
  if (u > -34.0 && u < 20.0 && abs(v) < 33.0) {
    addThawBlock(vec2(u, v), vec2(-22.0, -11.5), vec2(3.4, 5.0),  0.42, floorBase, 3.8, -0.22, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(-23.0,   3.8), vec2(4.8, 7.4), -0.36, floorBase, 4.6, -0.32, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(-17.5,  17.5), vec2(2.5, 6.6), -0.78, floorBase, 2.5, -0.20, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(-11.0, -21.0), vec2(3.1, 4.2),  0.62, floorBase, 3.1, -0.18, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(-15.5,  -6.8), vec2(1.9, 5.2),  0.82, floorBase, 1.4, -0.16, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(-14.0,   9.5), vec2(1.9, 2.0), -0.84, floorBase, 1.5, -0.16, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2( -2.8, -14.2), vec2(2.7, 3.6),  0.44, floorBase, 1.85, -0.14, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2( -1.5,  16.2), vec2(2.8, 3.7), -0.46, floorBase, 1.95, -0.14, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2( -6.1,   5.3), vec2(1.45, 4.3), 0.59, floorBase, 1.30, -0.10, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(  5.2,  -8.2), vec2(2.9, 1.1),  -0.48, floorBase, 1.05, -0.08, blockH, bTop, bSide);
    addThawBlock(vec2(u, v), vec2(  7.2,   8.8), vec2(2.1, 2.7), -0.26, floorBase, 1.10, -0.08, blockH, bTop, bSide);
  }
  float floorWithBlocks = max(floorBase, blockH);

  // --- Saturated Liquefied Debris Tongue & Wildly Irregular Shallow Deposited Apron Beneath Turbid Water ---
  // Heavily warp BOTH longitudinal (u) and lateral (v) apron margins so neither the front nor the north
  // flank ever forms a straight geometric line; extend a broad gentle submerged silt/mud fan beneath the plume!
  vec2 apronWarp = vec2(fbm4(p * 0.056 + vec2(2.1, -3.7)), fbm4(p * 0.056 + vec2(-4.8, 6.2))) - 0.5;
  float vNorm = v / max(mix(17.0, 28.0, band(10.0, 48.0, u)), 1.0);

  // Wildly irregular meandering 2D distance from the slump mouth (u ~ 20, v ~ 0)
  // Both front (+u) and north/south flanks (+/-v) break into organic dendritic mud lobes, shoal bars & coves!
  float uFan = max(0.0, u - 18.0);
  float vFan = v - 0.16 * uFan;
  float angFan = atan(vFan, max(uFan, 1.0));
  float lobeMeander = 0.30 * (fbm4(p * 0.072 + vec2(1.9, -3.4)) - 0.46)
                    + 0.17 * sin(angFan * 4.5 + 2.6 * apronWarp.x + 0.6)
                    + 0.10 * sin(angFan * 9.0 - 2.2 * apronWarp.y);
  // Broad asymmetric fan radius: emergent mud tongue feathers into irregular dendritic shoals at rFan ~ 0.60..0.85,
  // while the shallow submerged deposited apron extends to rFan ~ 1.65 beneath the turbid sediment plume!
  vec2 fanCoord = vec2((uFan + 15.0 * apronWarp.x) / 42.0, (vFan + 16.0 * apronWarp.y) / 28.0);
  float rFan = length(fanCoord) - lobeMeander;

  float vChuteEnv = 1.0 - band(0.76, 1.18, abs(vNorm + 0.25 * apronWarp.y));
  float mudTongueMask = band(-16.0, 4.0, u) * ((u < 20.0) ? vChuteEnv : (1.0 - band(0.38, 1.02, rFan)));
  float subApronMask  = band(10.0, 24.0, u) * (1.0 - band(0.50, 1.68, rFan));

  // Curved downstream-convex viscous mudflow wrinkles, shallow braided distributary channels & low lateral levees

  float axis=v-3.5*sin(.18*u)-.13*u;
   float island=band(-2.,8.,u)*(1.-band(16.,25.,u));
   float channel=axis+7.4*(fbm4(vec2(u*.115,v*.17))-.5);
   float braid=channel+island*(6.+2.1*sin(.32*u));
   float spread=band(12.,42.,u);
   float distributary=v+.19*(u-21.)+1.6*sin(u*.38)+3.*(fbm3(p*.32)-.5);
   float drain=min(abs(channel)*(.28+.43*fbm3(p*.28)),abs(braid)*.89);
   drain=min(drain,abs(distributary)*.83+1.8*(1.-band(17.,23.,u))+.36*band(27.,34.,u));
   drain*=1.-.48*spread;
   float mudWrinkle=fbm4(vec2(u*.12,channel*.64));
  float leveeMask = exp(-sq((abs(vNorm) - 0.84) / 0.12)) * band(2.0, 16.0, u) * (1.0 - band(20.0, 34.0, u));
  // Shallow braided meltwater channels cutting into the irregular mudflat & submerged shoal bars
  float runnel = (1.0 - ridge(vec2(angFan * 5.5 + 2.4 * apronWarp.y, rFan * 3.6)))
               * band(0.22, 0.55, rFan) * (1.0 - band(1.18, 1.60, rFan));

  // Very gentle shallow-gradient 2D depositional apron crossing WATER_Y = 0.0 smoothly across rFan ~ 0.55..0.88:
  float emergentSlope = mix(1.90, -0.14, band(-10.0, 26.0, u)) * (1.0 - band(0.28, 0.72, rFan));
  float gentleApron   = mix(0.31, -2.25, band(0.18, 1.48, rFan));
  float shoalBumps    = 0.36 * (fbm3(p * 0.13 + vec2(3.2, -1.9)) - 0.44) * subApronMask;
  float apronElev     = gentleApron + shoalBumps - 0.38 * runnel;
  float tongueElev    = max(emergentSlope, apronElev)+.38*(fbm4(p*.54)-.5)
                      + 0.28 * leveeMask
                      + 0.14 * (mudWrinkle - 0.5) * max(mudTongueMask, subApronMask * 0.55) * (1.0 - leveeMask);

  float splays=fbm4(vec2(u*.12,channel*.38));
   float gravel=fbm4(p*1.5);
   floorWithBlocks=max(blockH,floorBase+.85*(splays-.45)+.38*(gravel-.5)-.48*exp(-drain*drain));
   float talus=exp(-sq((dScar+8.)/4.8))*(1.-band(3.,32.,u));
   floorWithBlocks+=talus*(0.6+3.6*fbm4(p*.16)+.65*(gravel-.5));
   float scarH = mix(floorWithBlocks, plateauH, headSlopeT);
  float h = mix(plateauH, scarH, scarActive);
  float mudBlend = max(band(0.05, 0.52, mudTongueMask), subApronMask * 0.95);
  float mudDeltaH = max(lakeBed, mix(lakeBed, tongueElev, mudBlend));
  float lakeOutlet = band(14.0, 28.0, u) * max(vChuteEnv * (1.0 - band(0.68, 1.42, rFan)), subApronMask);
  h = mix(h, max(h, mudDeltaH), max(lakeOutlet, mudTongueMask * 0.82));
  h += 0.12 * (mudWrinkle - 0.5) * max(mudTongueMask, subApronMask * 0.5) * (1.0 - bTop);

  // Gentle shallow littoral shelf along lake shorelines (outside the active headwall)
  h -= 0.40 * (h - WATER_Y) * exp(-sq((h - WATER_Y) / 1.20)) * (1.0 - band(-35.0, -5.0, u));

  // Active horseshoe headwall scarp around back & flanks (u < 22) — retained crisp and vertical!
  float hwBand = band(-5.8, -3.0, dScar + fluteNoise) * (1.0 - band(-0.4, 1.5, dScar + fluteNoise)) * (1.0 - band(14.0, 28.0, u));
  float wallFrac = sat((h - floorBase) / max(plateauUndul - floorBase, 2.0));
  float lipSag = 0.08 * (fbm3(vec2(ang * 18.0, 2.7)) - 0.5);
  float peatLipMask = hwBand * band(0.76 + lipSag, 0.90 + lipSag, wallFrac);

  h-=scarMask*band(12.,30.,u)*(.19+.34*fbm4(p*.21));
   // Buried clods released from the left bank and sorted along the toe.
   float bankToe=exp(-sq((dScar+10.)/5.3))*band(-5.,23.,u)*(1.-band(38.,51.,u));
   float piles=band(.38,.67,fbm3(p*.28));
   float clods=band(.52,.84,fbm3(p*1.32));
   h+=bankToe*(.32+1.55*piles+.86*clods);
   h+=scarMask*(.22*(gravel-.5)+.14*(fbm3(p*3.)-.5))*(1.-band(5.,40.,u));
   // Meltwater grade reaches the lake at u=36 m.
   float grade=(36.-u)*.064+.33*(1.-band(-11.,-1.,u));
   float bank=drain+.78*(gravel-.5)+.28*(fbm3(p*3.3)-.5);
   float flow=band(-13.,-4.,u)*(1.-band(51.,56.,u))*(1.-band(.26,.98,bank))*(1.-band(.0,.36,blockH-floorBase));
   float bar=band(12.,24.,u)*(1.-band(29.,42.,u+6.*apronWarp.x));
   h=max(h,grade-.32+.24*splays+.23*(gravel-.55)-.017*drain-1.3*(1.-bar));
   float flood=band(-13.,-4.,u)*(1.-band(50.,59.,u))*(1.-band(.45,3.1+2.*splays,bank));
   h=mix(h,max(h,grade+.039+.044*bank+.36*(gravel-.5)+.21*(splays-.5)),flood);
   h=mix(h,min(h,grade+.24*bank),flow);
   h=mix(h,grade+.006*bank,flow*(1.-band(.2,.48,bank)));
   ss.stream=flow*(1.-band(.24,.50,bank))*band(-.12,.06,h);
   ss.h = h;
  ss.plateauH = plateauH;
  ss.bluffMask = bluffMask * (1.0 - scarMask);
  ss.scarMask = scarMask;
  ss.headwallMask = hwBand;
  ss.wallFrac = wallFrac;
  ss.peatLipMask = peatLipMask;
  ss.blockTopMask = bTop * scarMask*(1.-band(1.6,3.1,talus*2.));
  ss.blockSideMask = bSide * scarMask;
  ss.mudTongueMask = sat(mudTongueMask * (1.0 - bTop * 0.92) * (1.0 - hwBand));
  ss.subApronMask = sat(subApronMask * (1.0 - bTop * 0.92) * (1.0 - hwBand));
  ss.mudWrinkle = mudWrinkle;
  ss.leveeMask = leveeMask;
  return ss;
}

float height(vec2 p) {
   if(length(p)>165.)return 16.+backland(p);
  return evalTerrainFull(p).h;
}

// --- Billowing Suspended Sediment Plume in the Thermokarst Lake ---
// Returns vec2(turbidity concentration [0,1], internal eddy swirl structure [0,1]).
vec2 evalSedimentPlume(vec2 p, float loopAng) {
  vec2 rel = p - SLUMP_C;
  float u = dot(rel, OUT_DIR);
  float v = dot(rel, OUT_PERP);
  if (u < 22.0 || u > 235.0) return vec2(0.0);

  // Alongshore Arctic breeze current curls the plume gently into the open middle-right lake
  float du = max(0.0, u - 44.0);
  float vDrift = v + 0.12 * du - 16.0 * sin(du * 0.030 + 0.45);
  float spreadW = 9.0 + 0.36 * du;

  // Two-stage domain warp with crisp curled Kelvin-Helmholtz-like eddy tendrils & exact 3.0s loop
  vec2 swirl = vec2(.86 * cos(loopAng), 1.02 * sin(loopAng));
  vec2 q = p * 0.044;
  vec2 w1 = vec2(fbm3(q + vec2(3.1, -1.7) + swirl * 0.10),
                 fbm3(q + vec2(-4.6, 5.2) - swirl * 0.10));
  vec2 q2 = q * 2.5 + 2.35 * (w1 - 0.5);
  float filaments = fbm4(q2 + swirl * 0.18);
  float fineEddy  = ridge(q2 * 2.2 - swirl * 0.25);

  float latDist = abs(vDrift + 18.0 * (w1.x - 0.5)) / spreadW;
  float radEnv = band(24.0, 42.0, u) * (1.0 - band(82.0, 185.0, u + 44.0 * (w1.y - 0.5)));
  float latEnv = 1.0 - band(0.22, 1.14, latDist);
  float raw = radEnv * latEnv;


  // Crisp curled turbulent tendrils + dense swirling silt boils enveloping the irregular submerged mud apron
  float core = band(22.,37.,u)*exp(-sq(max(0.0, u - 46.0) / 26.0) - sq((v-4.) / 9.0));
  float billow = band(0.24, 0.62, raw * (0.46 + 1.02 * filaments) + 0.34 * (fineEddy - 0.44) * raw);
  float conc = sat(max(billow, core * (0.76 + 0.24 * filaments)));
  float eddyTex = sat(0.55 * filaments + 0.45 * fineEddy);
  return vec2(conc, eddyTex);
}

// --- Arctic Sky with Low Sun & Layered Sub-Arctic Stratocumulus (Seamless 3.0s Loop) ---
float cloudField(vec2 q){
  return .59*fbm4(q*.7)+.26*fbm3(q*2.45+3.4)+.1*vnoise(q*8.1)+.05*fbm4(q*17.);
}
vec3 skyColor(vec3 v, vec3 sun, float loopAng, bool neutral, float skySunGain) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = neutral ? vec3(0.24) : vec3(0.068, 0.185, 0.42);
  vec3 horizon = neutral ? vec3(0.73) : mix(vec3(1.11, 1.17, 1.22), vec3(0.96, 0.78, 0.56), pow(max(s, 1e-6), 2.3));
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.26));
  if (!neutral) {
    col += vec3(0.46, 0.28, 0.13) * pow(max(s, 1e-6), 5.5) * (1.0 - 0.52 * sat(y)) * skySunGain;
  }

  vec2 drift=vec2(0.);
  vec2 q = v.xz / (y + 0.135) + drift;
  q = R * q * vec2(.53, .73) + vec2(38.0, 11.0);
  float time=loopAng/TAU;
  vec2 advection=vec2(.128,.027);
  vec2 qa=q-time*advection, qb=q-fract(time+.5)*advection;
  float weight=.5-.5*cos(loopAng);
  float cloud=mix(cloudField(qb),cloudField(qa),weight);
  float cLit=mix(cloudField(qb+.13*sun.xz),cloudField(qa+.13*sun.xz),weight);
  float vapor=band(.39,.57,cloud)*band(.0,.105,y);
  float lit = sat(0.34 + 3.85 * (cloud - cLit) + 0.35 * sq(s));
  vec3 cShadow = neutral ? vec3(0.45) : vec3(0.16, 0.23, 0.32);
  vec3 cBright = neutral ? vec3(0.85) : vec3(1.14, 1.00, 0.84);
  col = mix(col, mix(cShadow, cBright, lit), vapor * 0.86);

  if (!neutral) {
    col += vec3(0.42, 0.30, 0.16) * pow(max(s, 1e-6), 28.0) * skySunGain;
    col += vec3(1.30, 1.10, 0.84) * band(0.9994, 0.99995, s) * skySunGain;
  }
  return col;
}

// ACES fitted transform (Stephen Hill / Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Gravity-relative sediment fabric on exposed surfaces.
float fabric(vec3 p,vec3 n){
 vec3 w=n*n;
 return dot(w,vec3(fbm3(p.zy),fbm3(p.xz),fbm3(p.xy)));
}
vec3 sampleScene(vec2 pixel) {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  bool neutral = (uLightMode == 1);
  bool refMode = (uReference != 0);

  // Exact seamless 3.0s loop
  float phase = mod(uTime, 3.0) / 3.0;
  float loopAng = TAU * phase;

  // --- Camera Framing (world metres, +Y up) ---
  vec3 eye, look;
  if (camMode == 1) {
    // Close-up: inside the slump amphitheater mouth looking directly at the rugged horseshoe headwall,
    // exposed foliated ice wedges, drooping peat lip, jagged stepped turf blocks & glossy mudflow
    vec2 eXZ = vec2( -2., 14.);
    vec2 lXZ = vec2(-42.0, 23.0);
    eye  = vec3(eXZ.x, max(height(eXZ) + 7.4, 8.5), eXZ.y);
    look = vec3(lXZ.x, 8.2, lXZ.y);
  } else if (camMode == 2) {
    // Reverse vantage: elevated across-lake viewpoint looking back over the billowing sediment plume,
    // emergent lobate mudflow delta, and horseshoe headwall carved into the tundra plateau
    eye  = vec3(112.0, 32.0, 92.0);
    look = vec3( -8.0,  4.5, 22.0);
  } else {
    // Hero 3/4 lakeshore vantage over mossy polygon tundra rim framing the ENTIRE horseshoe headwall
    // & exposed foliated ice wedges -> jagged stepped thaw blocks -> glossy rounded multi-lobed debris
    // tongue -> swirling ochre/turquoise sediment plume in the dark reflective lake -> Arctic horizon!
    vec2 eXZ = vec2(66., 23.);
    eye  = vec3(eXZ.x, max(height(eXZ) + 18., 24.), eXZ.y);
    look = vec3( -15.,  6., 24.);
  }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * pixel - uResolution) / max(1.0, uResolution.y);
  vec3 rd = normalize(fwd + (camMode==1?.37:.425) * (uv.x * right + uv.y * up));

  // --- Lighting Modes ---
  int effLight = (uLightMode != 0) ? uLightMode : uLight;
  vec3 sun, sunCol, skyAmb, bounceCol;
  if (neutral) {
    sun = normalize(vec3(0.68, 0.44, -0.58));
    sunCol = vec3(1.56);
    skyAmb = vec3(0.32);
    bounceCol = vec3(0.22);
  } else if (effLight == 2) {
    sun = normalize(vec3(0.84, 0.20, -0.50));
    sunCol = vec3(2.42, 1.54, 0.86);
    skyAmb = vec3(0.18, 0.28, 0.48);
    bounceCol = vec3(0.18, 0.16, 0.12);
  } else if (effLight == 3) {
    sun = normalize(vec3(0.26, 0.25, 0.93));
    sunCol = vec3(2.22, 1.66, 1.12);
    skyAmb = vec3(0.19, 0.30, 0.50);
    bounceCol = vec3(0.16, 0.17, 0.15);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.36, 0.82, -0.44));
    sunCol = vec3(1.86, 1.80, 1.70);
    skyAmb = vec3(0.23, 0.34, 0.52);
    bounceCol = vec3(0.18, 0.19, 0.17);
  } else {
    // Hero low Arctic sun shining cleanly into the horseshoe headwall ice wedges & raking across the mudflow
    sun = normalize(vec3(0.69, 0.42, 0.62));
    sunCol = vec3(2.46, 1.96, 1.51);
    skyAmb = vec3(0.38, 0.53, 0.72);
    bounceCol = vec3(0.19, 0.17, 0.13);
  }

  // --- Primary Terrain / Lake Raymarch ---
  float t = 0.0, lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 202.;
  if (eye.y > ceiling) {
    t = (rd.y < 0.0) ? (eye.y - ceiling) / -rd.y : FAR + 1.0;
  }

  int maxSteps = refMode ? 960 : 750;
  float stepMul = refMode ? 0.48 : 0.88;
  for (int i = 0; i < 960; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float surf = max(height(p.xz), WATER_Y);
    float gap = p.y - surf;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt=max(.012,t*(refMode?.0005:.00076));
    float bound = gap / (0.18 + max(0.0, -rd.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(rd.xz));
    if(t>123.)minSt=max(minSt,(t-123.)*.003);
    if(length(p.xz)>166.) minSt=max(minSt, t*.004);
    t += max(minSt, min(bound * stepMul, FAR * 0.014));
  }

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * rd;
      if (pm.y > max(height(pm.xz), WATER_Y)) lo = m;
      else t = m;
    }
  }


  vec3 color = skyColor(rd, sun, loopAng, neutral, neutral ? 0.25 : 1.0);

  if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    SlumpSample ss = evalTerrainFull(q);
    float depth = max(0.0, WATER_Y - ss.h);
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float eps = max(.031,footprint*(refMode?.70:1.12));

    float hx = height(q + vec2(eps, 0.0)) - height(q - vec2(eps, 0.0));
    float hz = height(q + vec2(0.0, eps)) - height(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    float nBroad = fbm4(q * 0.020);
    float nMed   = fbm3(q * 0.11);
    float nFine  = fbm3(q * 0.65);

    // --- 1. Organic Permafrost Polygon Tundra (rich fibrous tussocks, bearberry heath, lichen, peat troughs) ---
    vec3 mossCol  = mix(vec3(0.085, 0.118, 0.042), vec3(0.205, 0.195, 0.062), nMed);
    vec3 heathCol = mix(vec3(0.19, 0.066, 0.030), vec3(0.31, 0.165, 0.068), 0.55 * nMed + 0.45 * nBroad);
    vec3 lichenCol = vec3(0.26, 0.27, 0.20);
    // Gate polygon interior coloration to flat upland so steep slopes never show stretched Voronoi cells!
    float dryPatch = mix(0.65, band(0.035, 0.20, ss.polyEdge), band(0.84, 0.95, N.y));
    vec3 tundraCol = mix(mossCol, heathCol, band(0.30, 0.74, fbm3(q * 0.055 + 2.4)) * dryPatch);
    tundraCol = mix(tundraCol, lichenCol, band(0.54, 0.82, fbm3(q * 0.20 - 4.1)) * dryPatch * 0.40);

    // Rich meter-scale sedge tussock hummocks & directional tundra grass blades
    float tussFade = 1.0 - band(0.025, 0.35, footprint);
    if (tussFade > 0.001) {
      float sedge = fbm3(vec2(q.x * 3.8 + q.y * 1.5, q.y * 1.2));
      float clumps = fbm3(q * 1.65 + vec2(5.2, -3.1));
      tundraCol *= 0.76 + 0.48 * mix(nFine, 0.55 * sedge + 0.45 * clumps, 0.68) * tussFade;
    }

    // Wet dark peat in polygon troughs ONLY on dry flat upland
    float troughWet = (1.-band(75.,170.,length(q)))* (1.0 - band(0.010, 0.080, ss.polyEdge)) * band(0.82, 0.95, N.y)
                    * (1.0 - ss.bluffMask) * band(1.5, 4.5, ss.h);
    tundraCol = mix(tundraCol, vec3(0.050, 0.046, 0.032), troughWet * 0.68);
    // Clean dark submerged lake silt wherever below water level
    tundraCol = mix(vec3(0.070, 0.062, 0.050), tundraCol, band(-0.3, 0.5, ss.h));

    // Stratified Arctic coastal lakeshore bluff: full blend on opposite/north shoreline cliffs, steep-only on foreground rim
    float isFarBluff = band(25.0, 55.0, q.y);
    float slopeGate = mix(1.0 - band(0.56, 0.74, N.y), 1.0 - band(0.78, 0.94, N.y), isFarBluff);
    float cliffSlope = slopeGate * band(0.18, 0.58, ss.bluffMask);
    if (cliffSlope > 0.001) {
      float bluffRills = fbm3(vec2(q.y * 0.28 + q.x * 0.14, p.y * 0.18));
      float bluffStrata = fbm3(vec2(q.y * 0.04, p.y * 0.90));
      vec3 siltFace = mix(vec3(0.135, 0.105, 0.076), vec3(0.27, 0.21, 0.14), 0.55 * bluffRills + 0.45 * bluffStrata);
      siltFace = mix(siltFace, vec3(0.070, 0.050, 0.032), band(9.5, 11.8, p.y) * 0.78);
      siltFace = mix(siltFace, vec3(0.062, 0.056, 0.046), (1.0 - band(0.2, 1.4, p.y)) * 0.78);
      tundraCol = mix(tundraCol, siltFace, cliffSlope);
    }

    // Eroded muddy permafrost cheek-walls flanking the slump outlet (u in [10, 48])
    float cheekWall = band(8.0, 22.0, ss.slumpUV.x) * (1.0 - band(44.0, 56.0, ss.slumpUV.x))
                    * (1.0 - band(0.62, 0.86, N.y)) * (1.0 - ss.headwallMask);
    if (cheekWall > 0.001) {
      float gully = fbm3(vec2(ss.slumpUV.x * 0.45, p.y * 0.35));
      vec3 slumpSilt = mix(vec3(0.075, 0.060, 0.046), vec3(0.18, 0.145, 0.105), gully);
      slumpSilt = mix(slumpSilt, vec3(0.065, 0.045, 0.028), band(8.5, 11.5, p.y) * 0.72);
      tundraCol = mix(tundraCol, slumpSilt, cheekWall * 0.88);
    }

    // --- 2. Horseshoe Headwall: Exposed Polygon-Aligned Foliated Ice Wedges & Dark Tabular Ground Ice ---
    // Section through tilted beds and the melting ice table.
     float fineLimit=1.-band(.036,.17,footprint);
     float grit=fabric(p*vec3(6.,8.,6.),N);
     float flake=fabric(p*vec3(1.8,4.3,1.8)+grit*.64,N);
     float sand=mix(.5,fabric(p*15.,N),fineLimit);
     vec2 bed=vec2(dot(q,vec2(.81,.59)),p.y+.06*q.y+.44*fbm4(q*.28));
     float lamina=fbm4(bed*vec2(.57,3.8));
     float stain=fbm3(vec2(dot(q,vec2(-.41,.91))*1.3,p.y*.27));
     float chips=mix(grit,flake,.41);
     float wedgeHalfW = .013+(.06+.19*band(.32,.68,fbm3(q*.1+15.))) * pow(sat(ss.wallFrac / 0.80), 1.40);
    float iceWedgeMask = ss.headwallMask * (1.0 - band(wedgeHalfW * 0.36, wedgeHalfW, ss.polyEdge+.098*(chips-.5)+.09*(lamina-.5)))
                       * band(0.16, 0.36, ss.wallFrac) * (1.0 - ss.peatLipMask * 0.92);
    float lower=ss.wallFrac+.31*(fbm3(q*.22)-.5)+.26*(lamina-.5)+.17*(chips-.5);
     float tabIceBand=ss.headwallMask*band(.17,.27,lower)*(1.-band(.63,.71,lower))
                     *band(.23,.55,stain+.38*(nMed-.5));
     float angHW = atan(ss.slumpUV.y, ss.slumpUV.x+1e-6);
    float dripNoise = fbm3(vec2(angHW * 36.0, p.y * 0.24));
    float mudDrips = ss.headwallMask * band(0.46, 0.74, dripNoise) * (1.0 - 0.42 * iceWedgeMask);

    // Translucent smoky-glacial cyan-blue & vertically foliated ice wedges against dark frozen permafrost silt
    float iceFol = .17+.63*fbm4(vec2(ss.polyEdge*67.+flake,p.y*.74))+.20*grit;
    vec3 wedgeIceCol = mix(vec3(0.24, 0.46, 0.58), vec3(0.70, 0.84, 0.90), 0.35 + 0.65 * iceFol);
    float tabStrata = fbm3(vec2(angHW * 8.0, p.y * 1.4));
    vec3 tabIceCol = mix(vec3(0.085, 0.120, 0.145), vec3(0.18, 0.24, 0.27), tabStrata);
    vec3 frozenSilt = mix(vec3(0.068, 0.055, 0.044), vec3(0.135, 0.110, 0.084), nMed);
    vec3 peatLipCol = mix(vec3(0.062, 0.040, 0.022), vec3(0.125, 0.076, 0.038), nFine);

    vec3 wallCol = mix(frozenSilt, tabIceCol, tabIceBand * 0.68);
    wallCol = mix(wallCol, wedgeIceCol, iceWedgeMask * 0.78);
    wallCol = mix(wallCol, vec3(0.062, 0.050, 0.038), mudDrips * 0.78);
    wallCol = mix(wallCol, peatLipCol, ss.peatLipMask * 0.94);

    // Crisp icy specular concentrated on clean exposed ice wedges (eliminates flat bright band on dark silt!)
    wallCol=mix(wallCol,vec3(.18,.30,.34)*(.42+lamina),tabIceBand*(1.-iceWedgeMask)*.87);
     wallCol*=clamp(.26+1.04*chips+.28*(lamina-.25),.36,1.6);
     wallCol*=1.-.58*band(.55,.8,stain)*band(.25,.7,ss.wallFrac);
     float exposedIceAmt = sat(max(iceWedgeMask * 0.96, tabIceBand * 0.22) * (1.0 - mudDrips * 0.75) * (1.0 - ss.peatLipMask));

    // --- 3. Glossy Saturated Liquefied Debris Tongue & Submerged Deposited Silt/Mud Apron ---
    vec3 wetMudDark  = vec3(0.058, 0.050, 0.042);
    vec3 wetMudSilt  = vec3(0.185, 0.150, 0.105);
    vec3 subSiltBar  = vec3(0.24, 0.195, 0.132);
    vec3 dryLeveeCol = vec3(0.23, 0.185, 0.132);
    vec3 mudCol = mix(wetMudDark, wetMudSilt, 0.30 + 0.70 * ss.mudWrinkle * (0.48 + 0.52 * nMed));
    // Distal shallow deposited apron grades toward paler washed silt/clay bars blending into the plume!
    float distalT = band(32.0, 74.0, ss.slumpUV.x) * ss.subApronMask;
    mudCol = mix(mudCol, subSiltBar * (0.78 + 0.44 * nMed), distalT * 0.72);
    mudCol = mix(mudCol, dryLeveeCol, ss.leveeMask * 0.62);

    // Capillary shoreline saturation right down to WATER_Y = 0.0
    float wetShoreEdge = 1.0 - band(0.0, 0.72, max(0.0, ss.h));
    float mudWetness = max(
      max(ss.mudTongueMask, ss.subApronMask) * (1.0 - 0.58 * ss.leveeMask) * (0.70 + 0.30 * (1.0 - ss.mudWrinkle)),
      wetShoreEdge * 0.78 * (1.0 - ss.headwallMask)
    );

    // --- 4. Jagged Stepped Rotational Thaw Blocks ---
    vec3 blockTopCol = tundraCol * (0.88 + 0.22 * nFine);
    vec3 blockSideCol = mix(vec3(0.068, 0.048, 0.032), vec3(0.135, 0.092, 0.062), nMed);

    float cover=band(.51,.95,N.y+.39*(nFine-.5))*band(.4,3.,ss.h);
     float colony=band(.36,.7,fbm4(q*.32+vec2(15.,0.))+.27*(chips-.5));
     vec3 soil=vec3(.084,.057,.042)*(.48+lamina);
     tundraCol=mix(soil,mix(tundraCol,vec3(.14,.135,.031),colony),cover);
     tundraCol=mix(tundraCol,vec3(.215,.137,.039)*(.56+chips),colony*band(.26,.7,N.y)*ss.bluffMask);
     tundraCol*=.55+.86*fbm4(q*1.27);
     tundraCol=mix(tundraCol,vec3(.34,.228,.063),cover*band(.52,.75,fbm4(q*.73))*.74);
     mudWetness*=band(.66,.98,N.y)*(1.-ss.blockSideMask);
     float strat=mix(1.,.53+.44*chips+.45*lamina,1.-band(.48,.87,N.y));
     vec3 albedo = tundraCol;
    albedo = mix(albedo, mudCol, sat(ss.scarMask * 0.95 + max(ss.mudTongueMask, ss.subApronMask)));
    albedo = mix(albedo, blockSideCol, ss.blockSideMask * 0.92);
    albedo = mix(albedo, blockTopCol, ss.blockTopMask * 0.95);
    float torn=ss.blockSideMask*(1.-band(.31,.8,N.y));
    float shear=fabric(p*vec3(1.2,3.8,1.2)+.51*nFine,N);
    albedo*=mix(strat,.53+.78*shear+.18*grit,torn);
    albedo=mix(albedo,vec3(.039,.027,.021),torn*band(.51,.71,shear+.4*(grit-.5)));

    albedo = mix(albedo, wallCol, ss.headwallMask);
    // Darken capillary wet strandline seamlessly right up to the waterline
    albedo *= 1.0 - 0.24 * wetShoreEdge * (1.0 - ss.headwallMask) * (1.0 - ss.mudTongueMask * 0.6);

    // Multi-scale micro-normal roughness (crisp mossy tussocks vs smooth glossy ice & wet mud)
    float turf=(1.-band(75.,162.,t))*band(.55,.9,N.y)*max(ss.blockTopMask,(1.-ss.scarMask)*band(2.,6.,p.y));
    // Wind flexes sunlit shoot tips in local patches. Reduce the response
    // as a pixel spans multiple shoots. Root and peat contacts stay fixed.
    float gust=sin(loopAng-dot(q,vec2(.45,.83))+2.*fbm3(q*.18+15.));
    float tips=turf*band(.39,.74,fbm3(q*2.1+4.))*band(.37,.67,fbm3(q*.18+15.));
    float rust=band(.42,.67,fbm4(q*.098)+.22*(grit-.5));
    albedo=mix(albedo, mix(vec3(.109,.124,.034),vec3(.265,.077,.024),rust),turf*.87);
    albedo=mix(albedo,vec3(.48,.36,.15),turf*band(.58,.78,grit+.27*(sand-.5)));
    float granules=.92+0.68*(grit-.5)+.95*(sand-.5)+.42*(flake-.5);
    albedo*=mix(1.,clamp(granules,.32,1.59), (1.-.85*ss.stream)*(1.-band(95.,228.,t)));
    float gritBank=band(.35,.68,fbm3(q*.28))*band(.48,.77,fbm3(q*1.32));
    albedo=mix(albedo,vec3(.051,.039,.026)*(.68+flake),gritBank*ss.scarMask*(1.-ss.headwallMask));
    float wash=ss.mudTongueMask*band(.78,.98,N.y);
    albedo=mix(albedo,vec3(.062,.046,.034)*(.72+ss.mudWrinkle),wash*.61);
    float bScale = 0.21;
    float bFade = 1.0 - band(0.08, 0.76, footprint / bScale);
    if (bFade > 0.001) {
      vec2 bp = q / bScale;
      float bx = fbm3(bp + vec2(0.13, 0.0)) - fbm3(bp - vec2(0.13, 0.0));
      float bz = fbm3(bp + vec2(0.0, 0.13)) - fbm3(bp - vec2(0.0, 0.13));
      float glossSuppress = 1.0 - 0.68 * max(exposedIceAmt, mudWetness);
      float bAmp = 0.68 * glossSuppress * bFade;
      N = normalize(N + vec3(bx * bAmp, 0.0, bz * bAmp));
    }

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.22;
    vec3 sOrig = p + N * 0.07;
    for (int i = 0; i < 48; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.0 * g / reach);
      if (vis < 0.005 || reach > 200.0) break;
      reach += clamp(g * 0.50, 0.10 + 0.045 * reach, 1.2 + 0.18 * reach);
    }
    vis = sat(vis);

    float lightPool=exp(-sq((q.x+44.)/46.)-sq((q.y-9.)/48.));
    float cShad = .52+.49*lightPool+.21*band(.30,.76,fbm3(q*.0118));
    vec3 leafNormal=normalize(N+vec3(.13,0.,.08)*gust);
    float nd = max(mix(dot(N,sun),dot(leafNormal,sun),tips),0.);

    vec3 surfAlb = neutral ? vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))) : albedo;
    vec3 illum = skyAmb * (0.45 + 0.55 * N.y)
               + bounceCol * (0.50 - 0.50 * N.y)
               + sunCol * nd * vis * cShad;
    // Cross-slope horizon occlusion at two radii.
     float cavity=0.;
     if(t<165.&&depth<.1){
       for(int i=0;i<6;i++){
         float a=float(i)*2.4;
         float rad=.39+float(i*i)*.146;
         vec2 d=vec2(cos(a),sin(a))*rad;
         vec3 delta=vec3(d.x,height(q+d)-ss.h,d.y);
         cavity+=max(0.,dot(N,normalize(delta))-.08);
       }
     }
     color = surfAlb * illum*exp(-.27*cavity);

    // Glossy wet reflections & sharp specular on exposed ice wedges and saturated debris tongue!
    vec3 halfV = normalize(sun - rd);
    vec3 reflG = reflect(rd, N);
    float fresG = 0.03 + 0.90 * pow(max(1.0 - sat(dot(-rd, N)), 1e-6), 5.0);

    if (exposedIceAmt > 0.01 && depth <= 0.0) {
      float iceSpec = pow(max(dot(N, halfV), 0.0), 110.0) * vis * nd * cShad * 1.35;
      vec3 iceSkyR = skyColor(reflG, sun, loopAng, neutral, 0.65);
      color = mix(color, iceSkyR * 0.85, fresG * exposedIceAmt * 0.45);
      color += sunCol * iceSpec * exposedIceAmt;
      if (!neutral) {
        color += vec3(0.06, 0.22, 0.34) * iceWedgeMask * (0.35 + 0.65 * vis) * 0.50;
      }
    }

    if (mudWetness > 0.01 && depth <= 0.0) {
      float runShimmer = .84+.16*ss.stream*sin(ss.slumpUV.x*4.-loopAng*2.+nMed);
      float mudSpec = pow(max(dot(N, halfV), 0.0), 34.0) * vis * nd * cShad * 0.18 * runShimmer;
      vec3 mudSkyR = skyColor(reflG, sun, loopAng, neutral, 0.72);
      color = mix(color, mudSkyR * 0.80, min(fresG,.29) * mudWetness * .37);
      color += sunCol * mudSpec * mudWetness;
    }

    float down=ss.slumpUV.x;
     float eddy=fbm3(vec2(down*2.2,ss.slumpUV.y*3.1));
     vec2 uvFlow=vec2(down,ss.slumpUV.y)+.33*vec2(nFine,eddy);
     float fw=.5-.5*cos(loopAng);
     vec2 slide=vec2(3.7,.13);
     float rapid=(mix(fbm3((uvFlow-slide*fract(phase+.5))*vec2(2.1,1.4)),
                      fbm3((uvFlow-slide*phase)*vec2(2.1,1.4)),fw)-.5)*3.8;
     float ripple=sin(down*10.-loopAng*4.+7.*nFine+5.*eddy);
     float glitter=band(.51,.98,.52*rapid+.22*ripple+.6*(eddy-.42));
     vec3 runoff=mix(vec3(.055,.048,.036),vec3(.26,.353,.42),
                   sat(.28+.26*rapid+.076*ripple+.56*(nFine-.5)+.26*vis));
     runoff+=vec3(.44,.46,.47)*glitter*band(.32,.64,grit);
     color=mix(color,runoff,ss.stream*.94);
     // --- 5. Thermokarst Lake Water, Depth-Mixed Submerged Apron Substrate & Swirling Sediment Plume ---
    float plumeAmt = 0.0;
    if (depth > 0.0) {
      vec2 pl = evalSedimentPlume(q, loopAng);
      plumeAmt = pl.x;
      float plSwirl = pl.y;

      float fetch=fbm3(q*.19);
       vec2 wind=vec2(dot(q,vec2(.14,-.99))*1.3,dot(q,vec2(.99,.14))*3.1);
       wind+=vec2(nMed,fetch)*2.+.85*vec2(fbm3(q*.76),fbm3(q*.57));
       float a=fract(phase+.5);
       vec2 current=vec2(.32,6.1);
       float weight=.5-.5*cos(loopAng);
       float slope=(mix(fbm3(wind-a*current),fbm3(wind-phase*current),weight)-.5)
                    *inversesqrt(sq(weight)+sq(1.-weight));
       float crossWave=sin(dot(q,vec2(-1.5,3.1))-loopAng*2.+fetch*8.);
       float ripDamp=band(.0,.13,depth)*(.32+.72*fetch)*(1.-.72*band(.068,.22,footprint))*(1.-band(.21,.54,footprint));
       vec3 wN=normalize(vec3((slope*.65-.032*crossWave)*ripDamp,1.,(slope*.56+.043*crossWave)*ripDamp));
       vec3 refl = reflect(rd, wN);
      vec3 rSky = skyColor(refl, sun, loopAng, neutral, neutral ? 0.25 : 0.92);
      float fres = 0.035 + 0.92 * pow(max(1.0 - sat(dot(-rd, wN)), 1e-6), 5.0);

      // Deep indigo-teal clear thermokarst lake vs crisp swirling ochre-khaki & turquoise-olive silt plume!
      vec3 clearWater  = neutral ? vec3(0.08) : vec3(0.012, 0.063, 0.085);
      vec3 plumeTeal   = neutral ? vec3(0.26) : vec3(0.14, 0.22, 0.185);
      vec3 plumeSilt   = neutral ? vec3(0.46) : vec3(.32,.213,.114);
      vec3 plumeBright = neutral ? vec3(0.62) : vec3(0.43, 0.32, 0.18);
      vec3 plumeCol = mix(plumeTeal, plumeSilt, band(0.10, 0.58, plumeAmt * (0.55 + 0.78 * plSwirl)));
      plumeCol = mix(plumeCol, plumeBright, band(0.42, 0.88, plumeAmt * plSwirl));
      vec3 waterBody = mix(clearWater, plumeCol, band(.0,.75,plumeAmt));

      // Physically continuous Beer-Lambert depth mixing of the actual submerged mud/silt apron substrate
      // with the overlying turbid plume (shallow 0-50 cm water reveals submerged mud bars & silt ripples!)
      float extScale = mix(1.45, 0.62, plumeAmt);
      float trans=exp(-depth/(extScale*.64));
      vec3 waterLit = waterBody * (skyAmb * 0.95 + sunCol * max(sun.y, 0.12) * vis * cShad * 0.78);
      // Submerged substrate retains wet dark-silt detail right below the surface and mixes smoothly by depth
      vec3 subSubstrate = color * mix(0.95, 0.62, band(0.0, 0.85, depth));
      vec3 subCol = mix(waterLit, subSubstrate, trans);

      // Smoothly ramp Fresnel reflection from matching wet-mud sky sheen into open-lake reflection
      float reflWeight = fres * mix(0.42, mix(1.0, 0.92, plumeAmt), band(0.0, 0.55, depth));
      float shore=height(q+refl.xz/max(length(refl.xz),.00001)*17.);
       float horizonAngle=band(-.08,.26,refl.y+.08*(fetch-.5)-.48*sat(shore/17.));
       rSky=mix(vec3(.035,.041,.046),rSky,horizonAngle);
       vec3 waterCol=mix(subCol,rSky*(.78+.22*vis),min(.84,reflWeight*2.45));
      float sunGlint = pow(max(dot(refl, sun), 0.0), 340.0) * vis * cShad * ripDamp * (neutral ? 0.35 : 1.15);
      waterCol += sunCol * sunGlint;
      // Continuous depth feathering from wet submerged mud substrate -> turbid lake surface (zero razor cut!)
      color = mix(subSubstrate, waterCol, band(0.0, 0.105, depth));
    }

    // Optional uOpen subtle polygon-trough & turbidity contour overlay
    float openAmt = band(0.2, 0.6, uOpen);
    if (openAmt > 0.001 && uDebug == 0) {
      float polyLine = (1.0 - band(0.01, 0.07, ss.polyEdge)) * (1.0 - ss.scarMask) * (1.0 - ss.bluffMask) * (depth <= 0.0 ? 1.0 : 0.0);
      float plumeLine = (1.0 - band(0.0, 0.07, abs(fract(plumeAmt * 5.0) - 0.5))) * band(0.08, 0.22, plumeAmt);
      vec3 ov = mix(color, vec3(0.22, 0.88, 0.98), (polyLine * 0.55 + iceWedgeMask * 0.65) * openAmt);
      ov = mix(ov, vec3(0.98, 0.72, 0.18), plumeLine * 0.60 * openAmt);
      color = ov;
    }

    float haze=1.-exp(-t/3950.-max(t-155.,0.)*.00185);
     if(t>175.){
       vec3 hill=mix(vec3(.069,.10,.12),vec3(.24,.19,.11),band(.29,.72,nBroad));
       color=mix(color,hill*(.32+1.12*nd*vis)*(.57+.58*nMed+.4*fbm4(q*.37)),band(175.,265.,t));
     }
    vec3 fogCol = mix(vec3(.36,.49,.63),
                      neutral ? vec3(0.58) : vec3(0.50, 0.59, 0.70), 0.30);
    color = mix(color, fogCol, haze);

    // --- Diagnostic Modes ---
    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * sat(dot(N, sun) * 0.75 + 0.25);
      vec3 dCol = vec3(0.82, 0.52, 0.16);
      float pLine = (1.0 - band(0.015, 0.075, ss.polyEdge)) * (1.0 - ss.bluffMask);
      dCol = mix(dCol, vec3(0.96, 0.98, 1.0), pLine * 0.72);
      if (ss.bluffMask > 0.2) dCol = mix(dCol, vec3(0.56, 0.42, 0.26), ss.bluffMask * 0.8);

      if (ss.scarMask > 0.12 || ss.mudTongueMask > 0.12) {
        float wLine = 1.0 - band(0.0, 0.15, abs(ss.mudWrinkle - 0.5));
        vec3 mudDiag = mix(vec3(0.76, 0.12, 0.44), vec3(0.98, 0.36, 0.62), wLine * 0.55 + ss.leveeMask * 0.45);
        dCol = mix(dCol, mudDiag, sat(ss.scarMask * 0.9 + ss.mudTongueMask));
      }
      if (ss.blockTopMask > 0.15 || ss.blockSideMask > 0.15) {
        vec3 blkDiag = mix(vec3(0.14, 0.58, 0.24), vec3(0.32, 0.94, 0.36), ss.blockTopMask);
        dCol = mix(dCol, blkDiag, sat(ss.blockTopMask + ss.blockSideMask));
      }
      if (ss.headwallMask > 0.08) {
        vec3 hwDiag = mix(vec3(0.32, 0.22, 0.16), vec3(0.10, 0.68, 0.88), tabIceBand);
        hwDiag = mix(hwDiag, vec3(0.32, 0.98, 1.00), iceWedgeMask);
        hwDiag = mix(hwDiag, vec3(0.45, 0.25, 0.10), ss.peatLipMask * 0.85);
        dCol = mix(dCol, hwDiag, ss.headwallMask);
      }
      if (depth > 0.0) {
        vec3 lakeDiag = mix(vec3(0.06, 0.14, 0.38), vec3(0.98, 0.82, 0.20), plumeAmt);
        float pContour = (1.0 - band(0.0, 0.08, abs(fract(plumeAmt * 6.0) - 0.5))) * band(0.08, 0.25, plumeAmt);
        lakeDiag = mix(lakeDiag, vec3(1.0), pContour * 0.45);
        dCol = lakeDiag;
        shade = 0.82;
      }
      color = dCol * shade;
    } else if (uDebug == 2) {
      if (depth > 0.0) {
        float dNorm = sat(depth / 3.2);
        vec3 bath = mix(vec3(0.18, 0.78, 0.84), vec3(0.08, 0.18, 0.56), dNorm);
        float dRing = 1.0 - band(0.0, 0.06, abs(fract(depth * 2.0) - 0.5));
        color = mix(bath, vec3(0.95), dRing * 0.35);
      } else {
        vec3 nCol = N * 0.5 + 0.5;
        float distRing = 1.0 - band(0.0, 0.04, abs(fract(t / 35.0) - 0.5));
        color = mix(nCol, vec3(1.0), distRing * 0.28);
      }
    }
  } else if (uDebug == 1) {
    color = vec3(0.14, 0.18, 0.26);
  } else if (uDebug == 2) {
    color = vec3(0.10, 0.14, 0.20);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  return outCol;
}

void main(){
  vec3 sum=vec3(0.);
  for(int i=0;i<2;i++){
    vec2 offset=(float(i)-.5)*vec2(.5,-.43);
    sum+=sampleScene(gl_FragCoord.xy+offset);
  }
  fragColor=vec4(.5*sum,1.);
}
