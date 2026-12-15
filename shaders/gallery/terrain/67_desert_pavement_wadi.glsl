#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-67-desert-pavement-wadi
// Voronoi exact border distance & polynomial smooth min/max adapted from Inigo Quilez (MIT).
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Original Voronoi and smooth min/max credit: Inigo Quilez (MIT). This version uses clipped clast height envelopes.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Desert pavement (reg / gibber plain) cut by an incised episodic wadi:
// interlocked glossy manganese-iron varnished angular clast armor over pale vesicular silt,
// steep stratified alluvial cutbanks, stepped inset banks with sparse rooted wash scrub,
// and bright unvarnished rounded fluvial fresh bar gravels inside the ephemeral channel.
// Implements an explicit dual-tier multi-scale clast representation:
//   - Near tier (t < R_near): deterministic 3D individual clasts (procedural analog of
//     spatial instancing) — interlocking angular polyhedra on the varnished pavement and
//     overlapping rounded cobbles on the wadi gravel bars — with real ray intersection,
//     individual facet normals and micro-shadows.
//   - Far tier (t > R_near): area-matched statistical aggregate relief & effective BRDF proxy
//     preventing far-field aliasing while matching mean elevation, coverage and specular envelope.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = default; > 0.5 = near/far tier boundary & incised cutbank overlay
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up on varnished clast armor & cutbank rim
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default sun, 1 = High daylight, 2 = Low grazing sun
uniform int uDebug;       // 0 = Beauty, 1 = Varnish vs fresh gravel & channel zones, 2 = Near-clast vs far-aggregate tiers
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // extends near individual-clast range & tightens raymarch traversal
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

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

float hash3(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

float vnoise3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  vec3 u = f * f * (3.0 - 2.0 * f);
  float n000 = hash3(i + vec3(0, 0, 0));
  float n100 = hash3(i + vec3(1, 0, 0));
  float n010 = hash3(i + vec3(0, 1, 0));
  float n110 = hash3(i + vec3(1, 1, 0));
  float n001 = hash3(i + vec3(0, 0, 1));
  float n101 = hash3(i + vec3(1, 0, 1));
  float n011 = hash3(i + vec3(0, 1, 1));
  float n111 = hash3(i + vec3(1, 1, 1));
  float nx00 = mix(n000, n100, u.x);
  float nx10 = mix(n010, n110, u.x);
  float nx01 = mix(n001, n101, u.x);
  float nx11 = mix(n011, n111, u.x);
  return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(ROT * p * 2.04 + vec2(11.4, -5.2));
  float v2 = vnoise(p * 4.11 - vec2(6.3, 9.7));
  return 0.56 * v0 + 0.29 * v1 + 0.15 * v2;
}

float ridge2(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

// World scale constants
const float FAR   = 2200.0;
const float SLOPE = 2.2;
const float HAZE  = 1070.0;

// Sinuous episodic wadi centerline x(z) winding from foreground into the distant alluvial bajada
float wadiCenterX(float z) {
  float shift=band(24.,64.,z);
  float reach=z+shift*(13.*vnoise(vec2(z*.024,9.1))-.26*z);
  return 6.+(6.5+shift*4.)*sin(reach*.078+.68)+3.*sin(.14*reach-1.)+.041*z
          +shift*(18.*fbm3(vec2(.012*z,1.2))-14.);
}

float wadiHalfWidth(float z) {
  return 7.1 + 1.9*sin(.145*z+1.2)+band(28.,67.,z)*(8.*fbm3(vec2(z*.039,19.))-3.)+1.8*vnoise(vec2(z*.09,5.3));
}

// Geomorphic landform classification at world XZ
struct WadiZones {
  float signedOff;
  float normDist;
  float pavementMask; // 1 on upper interlocked varnished desert pavement terrace
  float cutbankMask;  // 1 on steep incised stratified alluvial cutbank walls
  float insetMask;    // 1 on stepped inset flood bench inside the wadi
  float barMask;      // 1 on longitudinal unvarnished fresh gravel bars
  float thalwegMask;  // 1 in the lowest active braided sandy thalweg threads
  float fanMount;     // 0..1 transition into far alluvial bajada & desert mountain range
};

// Organic sinuous mountain-front Z coordinate (eliminates any straight horizontal bajada shadow bar!)
float mountainFrontZ(vec2 p) {
  return 320.0 + 75.0 * sin(p.x * 0.0075 + 0.5) + 58.0 * (fbm3(p * 0.0038 + vec2(2.1, -1.4)) - 0.5);
}

WadiZones queryWadiZones(vec2 p) {
  WadiZones z;
  float cx = wadiCenterX(p.y);
  float hw = wadiHalfWidth(p.y);
  // Natural scalloped bank irregularity & episodic slump embayments along the incised cutbank
  float bankJitter = 4.5 * (fbm3(p * 0.064 + vec2(2.3, -4.1)) - 0.5)
                   + 1.15 * (vnoise(p * 0.42 + vec2(-1.4, 3.2)) - 0.5);
  z.signedOff = p.x - cx + bankJitter + .15*(fbm3(p*1.65)-.5)+.041*(vnoise(p*6.)-.5);
  // Old bank failures retreat inland, with a much gentler rubble apron beneath.
  float embayment=exp(-sq((p.y-18.6+.58*p.x)/3.4))*band(7.,15.,p.x);
  z.signedOff-=embayment*(2.3+1.3*fbm3(p*.72));
  float dAbs = abs(z.signedOff);
  z.normDist = dAbs / hw;

  // Fade incised wadi cleanly into broad alluvial bajada fan along the sinuous mountain front
  float frontZ = mountainFrontZ(p);
  float wadiFade = band(-155.,-95.,p.y)*(1.0-smoothstep(frontZ-140.,frontZ-20.,p.y));
  z.fanMount = max(1.-band(-375.,-170.,p.y),smoothstep(frontZ-55.,frontZ+185.,p.y));

  // Upper varnished desert pavement terrace terminates cleanly RIGHT AT THE SHARP INCISED RIM (normDist >= 1.00)
  // — zero dark pavement clasts draping down the bright stratified alluvial cutbank wall!
  z.pavementMask = mix(1.0, smoothstep(0.995, 1.045, z.normDist), wadiFade) * (1.0 - z.fanMount);

  // Crisp steep incised stratified alluvial cutbank wall strictly below the sharp pavement rim
  z.cutbankMask = smoothstep(0.82, 0.90, z.normDist) * (1.0 - smoothstep(0.995, 1.045, z.normDist)) * wadiFade;

  // Asymmetric stepped inset flood bench (wider on inner point-bar sides of meanders)
  float meanderBias = -sin(p.y*.078+.68);
  float insetSide = smoothstep(-0.35, 0.65, sign(z.signedOff) * meanderBias);
  float insetInner = mix(.78,.64,insetSide)+.31*(fbm3(p*.26)-.5)-.29*band(.37,.71,fbm3(p*.106+vec2(8.,4.)));
  z.insetMask = smoothstep(insetInner - 0.08, insetInner + 0.08, z.normDist)
              * (1.0 - smoothstep(0.82, 0.90, z.normDist)) * wadiFade;

  // Active braided channel floor: longitudinal mid-channel fresh gravel bars + braided sandy thalweg
  float inFloor = (1.0 - smoothstep(insetInner - 0.08, insetInner + 0.06, z.normDist)) * wadiFade;
  float barWave = sin((z.signedOff / hw) * 4.4 + 1.9 * sin(p.y * 0.052 + 0.6)
                      + 1.6 * fbm3(vec2(z.signedOff * 0.16, p.y * 0.032)));
  float barLong = 0.5 + 0.5 * barWave;
  float braid2 = 0.5 + 0.5 * sin((z.signedOff / hw) * 9.0 - p.y * 0.11 + 2.2 * vnoise(vec2(z.signedOff * 0.24, p.y * 0.055)));
  float barField = 0.68 * barLong + 0.32 * braid2;

  // Narrow flood threads around raised lenses of coarse bed load.
  vec2 flow=vec2(z.signedOff*.81,p.y*.193);
  float lenses=fbm3(flow+.63*fbm3(flow*.62));
  barField+=.45*(lenses-.5)+.10*(fbm3(flow*3.1)-.5);
  z.barMask = inFloor * smoothstep(.32,.66,barField);
  z.thalwegMask = inFloor * (1.0 - smoothstep(.32,.66, barField));
  return z;
}

// Macro terrain elevation (metres, +Y up): gently sloping alluvial terrace + incised wadi + far desert mountains
float landHeight(vec2 p,WadiZones z) {
  if(p.y < -155.){
    float d=-p.y-155.;
    vec2 t=ROT*p*.004+18.;
    float rise=band(0.,480.,d);
    float crest=97.*ridge2(t)+22.*ridge2(t*4.)+8.*ridge2(t*12.);
    return 2.+rise*crest;
  }
  float frontZ = mountainFrontZ(p);
  float wadiFade = band(-155.,-95.,p.y)*(1.0-smoothstep(frontZ-140.,frontZ-20.,p.y));

  // Bounded gentle alluvial fan slope (stays strictly below ceiling even at FAR = 2200 m!)
  float fanSlope = 0.011 * min(max(p.y, -80.0), 420.0);
  float terraceUndul = 1.3 * fbm3(p * 0.015 + vec2(3.2, -1.8)) + 0.15 * fbm3(p * 0.052);
  float baseTerrace = 2.6 + fanSlope + terraceUndul;

  // Incised wadi cross-section: crisp cutbank drop -> inset flood terrace -> active braided channel
  float meanderBias = -sin(p.y*.078+.68);
  float insetSide = smoothstep(-0.35, 0.65, sign(z.signedOff) * meanderBias);
  float insetInner = mix(.78,.64,insetSide)+.31*(fbm3(p*.26)-.5)-.29*band(.37,.71,fbm3(p*.106+vec2(8.,4.)));

  // Sharp incised arroyo cutbank drop (normDist 0.89..1.005) separating flat armored pavement from inset wadi!
  float slump=band(.32,.68,fbm3(p*.19+4.1));
  float breached=band(.42,.72,fbm3(p*.14-7.6));
  float fall=band(.36,.76,fbm3(p*.31+1.3)+.18*slump);
  float upperDrop = (1.34+.45*breached)*(1.-band(.89-.31*fall,1.024,z.normDist));
  float debris=band(.41,.77,z.normDist)*(1.-band(.81,1.,z.normDist))*fall;

  float innerDrop = (1.-.45*breached)*(1.-band(insetInner-.07-.17*slump,insetInner+.067,z.normDist));
  // Stratified alluvial cutbank ledges & slumped gravel talus cones at bank toe
  float bankRough = debris*(.29+.41*(fbm3(p*1.81)-.5)) + (0.73 * (fbm3(vec2(p.y * 0.18, z.signedOff * 0.42)) - 0.5)
                   + .37*(fbm3(p*2.7)-.5)) * z.cutbankMask;

  // Inclined silty beds weather in steps along a broken gravel cap.
  float lens=fbm3(p*.54+10.);
  float ledge=upperDrop+.092*(vnoise(p*2.1)-.5);
  float toe=band(.34,.62,ledge)-band(.69,.96,ledge);
  bankRough+=z.cutbankMask*(.17*(lens-.2)*toe-.085*band(.78,1.03,ledge));
  float barLift = (.025+.245*fbm3(p*vec2(.42,.18))) * z.barMask + 0.054 * sin(p.y * 0.20 + z.signedOff * 0.45) * z.barMask;
  float thalwegScour = -(.047+.105*fbm3(vec2(z.signedOff*2.2,p.y*.4))) * z.thalwegMask;

  float wadiH = baseTerrace+(1.-band(45.,160.,length(p)))*(.16*(fbm3(p*1.5)-.5)+.52*(fbm3(p*.36)-.5)) - (upperDrop + innerDrop) * wadiFade + bankRough + barLift + thalwegScour;

  // Distant Mojave / Death Valley fault-block desert mountain range with organic sinuous bajada fans
  if(p.y<frontZ-110.) return mix(wadiH,2.,1.-band(-155.,-95.,p.y));
  vec2 q=ROT*p*.003;
  q+=.14*vec2(fbm3(q*3.),fbm3(q*3.+14.));

  float spine=exp(-sq((p.x-.24*p.y-135.)/213.));
  float fold=abs(2.*vnoise(q*2.2)-1.);
  float ribs=.5-abs(vnoise(q*vec2(11.,4.))-.5);
  float relief=63.+64.*spine+50.*vnoise(q*1.35)-52.*fold+38.*ribs;
  relief+=11.*(ridge2(q*11.)-.65)+3.8*(ridge2(q*31.)-.65)+.82*(ridge2(q*77.)-.65);
  // Low pass between tilted blocks, second range behind it.
  float saddle=exp(-sq((p.x-.41*p.y-55.)/159.));
  relief*=.81-.55*saddle+.26*band(780.,1320.,p.y);
  relief+=band(830.,1260.,p.y)*(78.+55.*ridge2(q*1.7));
  float ramp=band(frontZ-100.,frontZ+160.,p.y);
  float front=band(frontZ+10.,frontZ+365.,p.y);
  float spur=abs(p.y-493.+.42*p.x+26.*(fbm3(p*.021)-.5));
  float rib=band(.24,.84,fbm3(q*vec2(11.,3.)));
  float shoulder=(1.-band(43.,230.,p.x+42.*(fbm3(p*.035)-.5)))*(1.-band(0.,125.,spur));
  front*=1.-.48*shoulder;
  return mix(wadiH,4.+shoulder*(33.+16.*rib+8.*ridge2(q*19.)+4.*ridge2(p*.16))+ramp*(10.+10.*fbm3(q*3.))+front*relief,ramp);
}

// =========================================================================================
// TIER 1: NEAR INDIVIDUAL 3D CLASTS (Procedural analog of spatial rock instancing)
// Two geologically distinct clast morphologies:
//   1) evalPavementClasts: angular clasts with clipped, tilted faces
//      over pale vesicular Av silt mortar (desert pavement / reg armor).
//   2) evalBarCobbles: multi-scale overlapping sub-rounded river-tumbled cobbles & pebbles
//      embedded in coarse bright sand (fresh unvarnished wadi gravel bars).
// =========================================================================================
float heightMacro(vec2 p){return landHeight(p,queryWadiZones(p));}
struct ClastSample {
  float height;      // vertical height above local bed (m)
  float coverage;    // 0 in silt/sand matrix, 1 on solid rock clast
  float edgeDist;    // distance to clast boundary
  float seed;        // deterministic per-clast ID (0..1)
  vec2 facetTilt;    // individual clast facet normal tilt
};

ClastSample evalPavementClasts(vec2 p, float cellSize, float maxH) {
  float lag=band(.25,.76,vnoise(p*1.14+vec2(2.4,1.)));
  vec2 q=ROT*(p+.079*vec2(vnoise(p*3.),vnoise(p*2.9+11.)))/cellSize;
  q+=.13*vec2(vnoise(q*3.7),vnoise(q*3.2+18.));
  vec2 n=floor(q), f=q-n;
  ClastSample cs=ClastSample(0.,0.,0.,.5,vec2(0.));
  for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
    vec2 g=vec2(i,j), id=n+g;
    vec2 d=f-g-hash2(id+4.5);
    if(dot(d,d)>.91) continue;
    vec2 a=hash2(id-12.9);
    float seed=hash(id+34.);
    vec2 axis=normalize(a-.5+vec2(.0001,0.));
    vec2 r=vec2(dot(d,axis),dot(d,vec2(-axis.y,axis.x)));
    r/=vec2(.21+.48*a.x,.15+.35*a.y)*mix(.68,1.21,lag);
    float side=max(max(abs(r.x),abs(r.y)),max(abs(.84*r.x+.59*r.y),abs(.54*r.x-.89*r.y)));
    side=max(side,dot(r,vec2(.89-seed,.93))+.32*a.x);
    side=mix(side,length(r),.37*a.y);
    float roof=min(.87+dot(r,a-.5)*.43,1.03-.29*side+dot(r,hash2(id+77.)-.5)*.62);
    roof-=.26*max(0.,r.x-r.y-.36);
    roof=min(roof,1.11-.56*abs(r.y+seed*.48)+.28*r.x);
    float rindLoss=band(.47,.81,vnoise(p*5.7+23.));
    roof=min(roof,1.46-rindLoss*.65+dot(r,vec2(.37,-.31)));
    float joint=r.x+(.53-a.x)*r.y+seed-.84;
    roof-=(.024+.17*rindLoss)*(1.-band(.008,.075,abs(joint)))*band(.48,.96,a.y)*band(-.38,.34,r.y);
    float h=maxH*(.62+.57*lag)*(.21+.57*seed+.51*a.x)*min(roof,(1.-side)*(1.57+1.58*seed));
    if(h>cs.height)cs=ClastSample(h,band(0.,.08,h/maxH),1.-side,seed,vec2(0.));
  }
  return cs;
}

// Sub-rounded fluvial cobble layer for fresh unvarnished wadi gravel bars (NOT flat polygonal pavement tiles!)
ClastSample evalBarCobbles(vec2 p, float cellSize, float maxH) {
  vec2 q = ROT*(p+.064*vec2(vnoise(p*3.8),vnoise(p*4.2+44.)))/cellSize;
  float load=band(.23,.75,fbm3(p*vec2(1.57,.84)));
  vec2 n = floor(q);
  vec2 f = q - n;

  float bestH = 0.0;
  float bestCov = 0.0;
  float bestEdge = 0.5;
  float bestSeed = 0.5;
  vec2 bestTilt = vec2(0.0);

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      float s0 = hash(cid + vec2(7.1, -3.9));
      if (s0 < .49-.48*load) continue; // loose fluvial scatter with sandy pockets
      vec2 o = 0.03 + 0.94 * hash2(cid + vec2(12.4, 8.3));
      vec2 d = (f - (g + o));
      // Elliptical stream-imbricated rounded river cobble footprint
      float ang = hash(cid + vec2(-5.2, 14.1)) * TAU;
      float ca = cos(ang), sa = sin(ang);
      vec2 dl = mat2(ca, -sa, sa, ca) * d;
      float rx = (.66+.56*load)*(.144 + .405 * hash(cid + vec2(2.1, 19.3)));
      float ry = rx * (0.62 + 0.34 * hash(cid + vec2(-9.3, 4.7)));
      vec2 dn = dl / vec2(rx, ry);
      float r2 = dot(dn, dn);
      if (r2 < 1.0) {
        float dome=min(.69+.28*s0+.23*dn.x,sqrt(max(0.,1.-r2)));
        dome=min(dome,(1.-abs(dot(dn,vec2(.65,.7))))*2.6);
        dome*=.59+.68*load;
        float h = maxH * (.13 + .87 * s0) * dome*(.48+.98*vnoise(cid*cellSize*1.26));
        if (h > bestH) {
          bestH = h;
          bestCov = 1.-smoothstep(.76,1.,r2);
          bestEdge = 1.0 - sqrt(r2);
          bestSeed = s0;
          // Outward curved cobble surface slope
          vec2 gradL = dn / max(dome * vec2(rx, ry), vec2(0.25));
          bestTilt = clamp(mat2(ca, sa, -sa, ca) * gradL * 0.28, vec2(-0.6), vec2(0.6));
        }
      }
    }
  }

  ClastSample cs;
  cs.height = bestH;
  cs.coverage = bestCov;
  cs.edgeDist = bestEdge;
  cs.seed = bestSeed;
  cs.facetTilt = bestTilt;
  return cs;
}

// =========================================================================================
// DUAL-TIER DISPLACEMENT: seamless handoff from Near Individual 3D Clasts -> Far Aggregate
// Blend individual heights toward the aggregate mean from 37% of range to the far boundary.
// =========================================================================================
float nearClastRange() {
  return uReference ? 35.0 : 26.5;
}

float heightCombined(vec2 p, float dist, float rNear) {
  WadiZones z = queryWadiZones(p);
  float hMacro=landHeight(p,z);

  // Estimated clast height blended by both near discrete clasts and far aggregate relief
  float pavMeanH = 0.009;
  float barMeanH = 0.0052;
  float aggOffset = pavMeanH * z.pavementMask + barMeanH * z.barMask + 0.0045 * z.insetMask;

  if (dist >= rNear) {
    return hMacro + aggOffset;
  }

  float nearW = 1.0 - smoothstep(rNear * 0.37, rNear, dist);
  float clastH = aggOffset;

  if (z.pavementMask > 0.02 || z.barMask > 0.02 || z.insetMask > 0.02) {
    float hPav = 0.0;
    if (z.pavementMask > 0.02) {
      // Tightly embedded, flush-seated desert pavement clasts (nominal relief = 0.054 m scale before local thickness variation)
      ClastSample c1 = evalPavementClasts(p, 0.217, 0.054);
      float fineH = 0.0;
      if (dist < rNear * 0.58) {
        ClastSample c2 = evalPavementClasts(p + vec2(3.1, -1.7), 0.061, 0.014);
        fineH = c2.height*(1.-band(.42,.58,dist/rNear));
      }
      hPav = max(c1.height, fineH);
      if(dist<5.){
        float fracture=abs(2.*fbm3(ROT*p*53.)-1.);
        float spall=band(.48,.85,vnoise(p*22.));
        vec2 gravel=ROT*p*141.+1.4*vec2(vnoise(p*71.),vnoise(p*52.+18.));
        float grain=.58*vnoise(gravel)+.42*vnoise(ROT*gravel*1.68);
        float crust=band(.29,.73,fbm3(p*8.7));
        float exposed=band(.002,.014,hPav);
        float broken=(fracture-.22)*(.0007+.0031*spall)+.00059*(grain-.5);
        hPav+=(1.-band(2.,5.,dist))*mix(.0016*crust*band(.28,.84,grain),broken,exposed);
      }
    }
    float hBar = 0.0;
    if (z.barMask > 0.02 || z.insetMask > 0.02) {
      ClastSample b1 = evalBarCobbles(p + vec2(-5.4, 2.9), 0.195, 0.047);
      float fineB = 0.0;
      if (dist < rNear * 0.62) {
        ClastSample b2 = evalBarCobbles(p + vec2(7.3, -4.2), 0.086, 0.02);
        fineB = b2.height*(1.-band(.46,.62,dist/rNear));
      }
      hBar = max(b1.height, fineB);
    }
    float discH = hPav * z.pavementMask + hBar * (z.barMask + 0.86 * z.insetMask);
    clastH = mix(aggOffset, discH, nearW);
  }
  // Small inclusions in exposed banks break out of the silt face.
  if(z.cutbankMask>.01 && dist<19.){
    float pocket=band(.36,.72,fbm3(p*3.6));
    clastH+=z.cutbankMask*pocket*(1.-band(9.,19.,dist))*.038*band(.33,.85,fbm3(p*24.));
  }
  return hMacro + clastH;
}

// Sparse xerophytic desert wash scrub rooted strictly on wadi INSET BANKS & BAR MARGINS
struct WashScrubHit {
  bool hit;
  float t;
  vec3 pos;
  vec3 normal;
  vec3 albedo;
  float species;
  float opacity;
};

WashScrubHit traceWashScrub(vec3 ro, vec3 rd, float tMax, float animAngle) {
  WashScrubHit best;
  best.hit = false;
  best.t = min(tMax, 120.0);
  best.species = 0.0; best.opacity=0.;

  if (ro.y > 28.0 && rd.y > -0.05) return best;

  const float CELL = 2.56;
  vec2 p0 = ro.xz;
  vec2 d2 = rd.xz;
  if (length(d2) < 1e-4) return best;
  vec2 invD = 1.0 / max(abs(d2), vec2(1e-5));
  vec2 stepSign = sign(d2);
  vec2 cell = floor(p0 / CELL);
  vec2 nextB = ((cell + max(stepSign, 0.0)) * CELL - p0) / (d2 + vec2(1e-7) * (1.0 - abs(stepSign)));
  vec2 tDelta = CELL * invD;

  float tCurr = 0.0;
  for (int iter = 0; iter < 30; iter++) {
    if (tCurr > best.t) break;

    float h0 = hash(cell + vec2(3.1, -7.4));
    if (h0 > 0.17) {
      vec2 jitter = 0.354 + 0.292 * hash2(cell + vec2(4.3, 11.2));
      vec2 rootXZ = (cell + jitter) * CELL;
      WadiZones z = queryWadiZones(rootXZ);
      // Strictly root on inset flood banks & sheltered gravel-bar edges; NEVER on varnished pavement or scoured thalweg!
      float suit = max(z.insetMask * 1.0, z.barMask * smoothstep(0.29, 0.5, z.normDist) * 0.47)
                 * (1.0 - z.pavementMask) * (1.0 - z.thalwegMask) * (1.0 - z.fanMount);
      if (suit > 0.32 && hash(cell + vec2(21.7, 3.3)) < suit * (.37+1.16*fbm3(rootXZ*.19))) {
        float rootY = heightMacro(rootXZ);
        float edgeSlope=max(abs(heightMacro(rootXZ+vec2(.36,.14))-rootY),abs(heightMacro(rootXZ-vec2(.36,.14))-rootY));
        float ageSeed = hash(cell + vec2(37.4, -14.1));
        float species = step(0.42, hash(cell + vec2(-12.3, 19.8)));

        float radXZ = mix(0.18 + 0.29 * ageSeed, 0.31 + 0.58 * ageSeed, species);
        float radY  = mix(0.105 + 0.18 * ageSeed, 0.22 + 0.47 * ageSeed, species);
        vec3 ctr=vec3(rootXZ.x,rootY+radY*.72,rootXZ.y);
        vec3 invR = 1.0 / vec3(radXZ, radY*(.65+.37*h0), radXZ*(.56+.44*h0));
        ctr.y=rootY+.71/invR.y;

        vec3 oc = (ro - ctr) * invR;
        vec3 rds = rd * invR;
        float a = dot(rds, rds);
        float b = dot(oc, rds);
        float c = dot(oc, oc) - 1.0;
        float disc = b * b - a * c;
        if (disc > 0.0 && edgeSlope<.23) {
          float sqd = sqrt(disc);
          float t0 = max(0.05, (-b - sqd) / a);
          float t1 = min(best.t, (-b + sqd) / a);
          if (t0 < t1) {
            float dt=(t1-t0)/44.;
            float tr=1.;
            vec3 norm=vec3(0.),alb=vec3(0.);
            float centerT=0.;
            for(int k=0;k<44;k++){
              float ts=t0+(float(k)+.5)*dt;
              vec3 ps=ro+rd*ts, loc=(ps-ctr)*invR;
              float h=loc.y+.79;
              if(h<0.)continue;
              float wind=sin(animAngle+rootXZ.y*.71-rootXZ.x*.57)+.35*sin(2.*animAngle+rootXZ.x+.7*h);
              float bend=max(0.,h-.17);
              loc.x-=(.064*wind+.095*(ageSeed-.3))*bend*bend;
              loc.z+=.04*wind*bend;
              vec2 ray=loc.xz/(.22+h);
              float stem=vnoise(ray*8.+ageSeed*31.);
              float shoot=vnoise(ray*14.+ageSeed*74.);
              stem=mix(stem,shoot,.25);
              float leaf=.62*vnoise3(loc*24.+ageSeed*21.)+.38*vnoise3(loc*48.-17.);
              float crown=vnoise3(loc*3.8+ageSeed*37.);
              float shape=length(loc*vec3(1.12,1.27,1.12));
              float edge=.019+.51*crown+.88*(leaf-.5)+1.43*(stem-.5)+.27*(shoot-.5);
              float wood=(1.-band(.06,.16+.45*h,length(loc.xz)))*band(.42,.72,stem)*(1.-band(.4,.95,h));
              float spine=1.-band(.02,.052,length(loc.xz-vec2(.062,-.044)*h));
              wood=max(wood,spine*(1.-band(.18,.63,h)));
              float density=max(wood,band(-.069,.053,edge-shape)*band(.19,.61,h)*(1.-band(.81,1.,length((ps-ctr)*invR))));
              float w=tr*(1.-exp(-density*dt*41./radY));
              tr-=w;
              vec3 base=mix(vec3(.21,.128,.038),vec3(.163,.151,.066),species);
              alb+=w*mix(vec3(.069,.037,.019),base* (.14+leaf*1.46+crown*.43),band(.18,.92,h));
              norm+=w*(loc+2.4*vec3(leaf-.5,crown-.37,shoot-.5));
              centerT+=w*ts;
            }
            if(tr<.99999){
              best.opacity=1.-tr;
              best.t=centerT/best.opacity;
              best.pos=ro+best.t*rd;
              best.normal=normalize(norm+vec3(0.,.001,0.));
              best.hit=true; best.albedo=alb/best.opacity;best.species=species;
              break;
            }
          }
        }
      }
    }

    if (nextB.x < nextB.y) {
      tCurr = nextB.x;
      nextB.x += tDelta.x;
      cell.x += stepSign.x;
    } else {
      tCurr = nextB.y;
      nextB.y += tDelta.y;
      cell.y += stepSign.y;
    }
  }
  return best;
}

// Mojave / Atacama crisp cobalt arid sky with warm dust horizon & drifting cirrus (3.0s seamless loop)
vec3 skyColor(vec3 v, vec3 sun, float animAngle, bool neutral, float sunDiskScale) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith = vec3(0.050, 0.175, 0.46);
  vec3 midSky = vec3(.037,.257,.56);
  vec3 horizon = mix(vec3(0.85, 0.74, 0.58), vec3(0.98, 0.76, 0.48), pow(s, 3.0));
  vec3 c = mix(horizon, midSky, pow(sat(y), .273));
  c = mix(c, zenith, pow(sat(y), 0.90));

  c += vec3(0.52, 0.32, 0.13) * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.072);
  q = q * vec2(2.1, 3.5) + vec2(18.0, -9.0);
  float t=animAngle/TAU;
  q+=.44*vec2(fbm3(q*1.44),fbm3(q*.92+8.));
  vec2 travel=vec2(.19,-.04);
  float a=fbm3(q*.78-travel*t)+.26*fbm3(q*3.6-travel*t*4.615);
  float b=fbm3(q*.78-travel*(t-1.))+.26*fbm3(q*3.6-travel*(t-1.)*4.615);
  float cloud=mix(band(.69,.98,a),band(.69,.98,b),band(0.,1.,t))*band(.028,.15,y);
  vec3 cCol = mix(vec3(0.84, 0.80, 0.75), vec3(1.18, 1.00, 0.80), 0.45 + 0.55 * pow(s, 2.0));
  c = mix(c, cCol, cloud * (neutral ? 0.22 : 0.66));

  float aureole = pow(s, 28.0) * 0.38 * sunDiskScale;
  float disc = band(0.9995, 0.99993, s) * 1.35 * sunDiskScale;
  c += vec3(0.95, 0.68, 0.38) * aureole + vec3(1.80, 1.42, 1.00) * disc;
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

vec3 sampleScene(vec2 pixel) {
  float phase = fract(uTime / 3.0);
  float animAngle = TAU * phase;

  int camMode = (uView != 0) ? uView : ((uCamMode == 1) ? 1 : 0);
  int lightMode = (uLightMode != 0) ? uLightMode : ((uLight == 2) ? 2 : (uLight == 1 ? 4 : 0));
  bool neutral = (lightMode == 1);

  float rNear = nearClastRange();

  // World-space camera presets (metres, +Y up):
  // Hero on the left pavement, looking obliquely across the rim,
  // showing a rich foreground expanse of dark glossy interlocked varnished clasts (Tier 1 individual 3D clasts!)
  // dropping sharply over the stratified cutbank into bright unvarnished rounded bar gravels,
  // stepped inset wash scrub, opposite dark pavement terrace, and craggy distant Mojave mountains!
  vec2 heroPos = vec2(-6.35, -9.8);
  vec3 eye = vec3(heroPos.x, heightMacro(heroPos) + 2.24, heroPos.y);
  vec3 look = eye+vec3(.638,-.212,1.);

  if (camMode == 1) {
    // Close/Macro: low oblique close-up squarely on the dark interlocked varnished clast armor rim,
    // looking across individual glossy dark clasts & vesicular silt mortar right over the cutbank edge into bright wadi gravels!
    vec2 cp = vec2(-7.3, -8.5);
    eye = vec3(cp.x, heightMacro(cp) + .76, cp.y);
    look = eye+vec3(.42,-.63,1.);
  } else if (camMode == 2) {
    // Reverse: elevated right-bank vista looking back downstream along the incised wadi meanders & dark varnished plain
    vec2 rp = vec2(27.0, 58.0);
    eye = vec3(rp.x, heightMacro(rp) + 5.6, rp.y);
    look = vec3(6.5, heightMacro(vec2(6.5, 4.0)) + 0.6, 4.0);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y = max(eye.y, heightMacro(eye.xz) + 0.75);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * pixel - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(fwd + (camMode==1?.414:.53) * (uv.x * right + uv.y * up));

  vec3 sun;
  if (lightMode == 1) {
    sun = normalize(vec3(-0.82, 0.36, 0.44));
  } else if (lightMode == 2) {
    // Ultra-low grazing golden sun raking right across varnished clast facets & incised cutbanks
    sun = normalize(vec3(-0.94, 0.16, 0.30));
  } else if (lightMode == 3) {
    // Backlit rim sun over the distant desert range making glossy varnished pavement clasts glint!
    sun = normalize(vec3(0.24, 0.22, 0.94));
  } else if (lightMode == 4) {
    // uLight == 1 alternate high desert sun
    sun = normalize(vec3(0.34, 0.89, -0.30));
  } else {
    // Hero late-afternoon cross-back raking light carving cutbank shadows & glossy clast varnish speculars!
    sun = normalize(vec3(-0.76, 0.49, 0.47));
  }

  // Primary ray and interval refinement
  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 350.;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 2200 : 1250;
  float stepMul = uReference ? 0.67 : 0.86;
  for (int i = 0; i < 2200; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.5 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    // The entire basin floor ahead of the range is below 12 m.
    if(p.y>12. && v.y>=0. && p.z<140. && p.z> -148.){
      lo=t;
      t+=min(54.,min(145.-p.z,p.z+152.));
      continue;
    }
    float h = heightCombined(p.xz, t, rNear);
    gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    // Tight stepping in Tier 1 (t < rNear) for crisp 3D individual clasts; progressive far step so FAR is always reached cleanly!
    float minS = (t < rNear) ? max(0.0006, t * (uReference ? 0.00044 : 0.00065))
                             : max(0.025, t * (uReference ? 0.0022 : 0.0045));
    float slopeBound = (t < rNear) ? (SLOPE * 1.45) : (t > 240.0 ? 1.45 : SLOPE);
    float bound = gap / (0.18 + max(0.0, -v.y) + (uReference ? slopeBound * 1.09 : slopeBound) * length(v.xz));
    t += max(minS, min(bound * stepMul, FAR * 0.025));
  }

  float terrainT = FAR;
  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > heightCombined(pm.xz, m, rNear)) lo = m;
      else t = m;
    }
    terrainT = t;
  }

  WashScrubHit scrub = traceWashScrub(eye, v, terrainT, animAngle);

  vec3 sunCol = neutral        ? vec3(1.62)
              : lightMode == 2 ? vec3(2.65, 1.48, 0.74)
              : lightMode == 3 ? vec3(2.40, 1.62, 0.92)
              : lightMode == 4 ? vec3(1.74, 1.64, 1.46)
                               : vec3(2.47, 1.75, 1.079);
  vec3 skyAmb = neutral        ? vec3(0.32)
              : lightMode == 2 ? vec3(0.18, 0.28, 0.48)
              : lightMode == 3 ? vec3(0.22, 0.34, 0.56)
                               : vec3(.198,.307,.52);
  vec3 bounceCol = neutral ? vec3(0.22) : vec3(0.52, 0.36, 0.21);

  float sunDiskScale = neutral ? 0.15 : (lightMode == 3 ? 0.52 : 0.85);
  vec3 color = skyColor(v, sun, animAngle, neutral, sunDiskScale);

  vec3 plant=color;
  if (scrub.hit) {
    vec3 p = scrub.pos;
    float vis = 1.0;
    float reach = 0.22;
    vec3 shOrig = p + vec3(0.0, 0.10, 0.0);
    for (int i = 0; i < 40; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - heightMacro(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 10.0 * g / reach);
      if (vis < 0.005 || reach > 120.0) break;
      reach += clamp(g * 0.58, 0.14 + 0.025 * reach, 1.8 + 0.16 * reach);
    }
    vis = sat(vis);
    float nd = max(dot(scrub.normal, sun), 0.0);
    float wrap = sat((dot(scrub.normal, sun) + 0.35) / 1.35);
    float backSSS = pow(max(dot(v, sun), 0.0), 3.0) * (0.28 + 0.35 * float(lightMode == 3)) * vis;
    vec3 illum = skyAmb * (0.45 + 0.55 * scrub.normal.y) + bounceCol * 0.35
               + sunCol * (0.70 * nd + 0.30 * wrap) * vis;
    color = scrub.albedo * illum + scrub.albedo * sunCol * backSSS * 0.55;

    float haze = 1.0 - exp(-scrub.t / HAZE);
    vec3 dustCol = mix(vec3(.28,.452,.74), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.94, 0.32);
    color = mix(color, dustCol, haze);

    if (uDebug == 1) color = vec3(0.28, 0.82, 0.44) * (0.55 + 0.45 * nd);
    if (uDebug == 2) color = mix(vec3(0.68, 0.95, 0.22), vec3(0.18, 0.88, 0.34), scrub.species) * (0.55 + 0.45 * nd);
    plant=color;
  }
  if (hit) {
    vec3 p = eye + terrainT * v;
    vec2 q = p.xz;
    float footprint = max(0.0002, terrainT / max(1.0, uResolution.y));

    WadiZones z = queryWadiZones(q);

    float nearW = 1.0 - smoothstep(rNear * 0.37, rNear, terrainT);
    float transBand = smoothstep(rNear * 0.46, rNear * 0.72, terrainT) * (1.0 - smoothstep(rNear * 0.78, rNear * 1.04, terrainT));

    float e = (nearW > 0.01) ? max(0.00089, footprint * (uReference ? 0.45 : 0.70))
                             : max(0.025, footprint * (uReference ? .85 : 1.31));
    vec2 dx = vec2(e, 0.0);
    float hx = heightCombined(q + dx, terrainT, rNear) - heightCombined(q - dx, terrainT, rNear);
    float hz = heightCombined(q + dx.yx, terrainT, rNear) - heightCombined(q - dx.yx, terrainT, rNear);
    vec3 geomN = normalize(vec3(-hx, 2.0 * e, -hz));

    float mx = heightMacro(q + vec2(0.18, 0.0)) - heightMacro(q - vec2(0.18, 0.0));
    float mz = heightMacro(q + vec2(0.0, 0.18)) - heightMacro(q - vec2(0.0, 0.18));
    vec3 macroN = normalize(vec3(-mx, 0.36, -mz));

    float cosInc = max(0.16, abs(dot(v, macroN)));
    float groundPx = footprint / cosInc;
    float fNearMicro = 1.0 - band(0.010, 0.09, groundPx);
    float fMid = 1.0 - band(0.05, 0.45, groundPx);

    ClastSample pavC;
    pavC.height = 0.044; pavC.coverage = 0.86; pavC.edgeDist = 0.25; pavC.seed = 0.5; pavC.facetTilt = vec2(0.0);
    ClastSample barC = pavC;
    barC.coverage = 0.62;

    if (nearW > 0.005) {
      if (z.pavementMask > 0.01) {
        // Multi-scale flush-seated interlocked desert pavement clasts (0.192 m primary + 0.080 m interstitial)
        ClastSample p1 = evalPavementClasts(q, 0.217, 0.054);
        ClastSample p2 = evalPavementClasts(q + vec2(3.1, -1.7), 0.061, 0.014);
        if(p2.height*(1.-band(.42,.58,terrainT/rNear))>p1.height) {
          pavC = p2;

        } else {
          pavC = p1;
        }
      }
      if (z.barMask > 0.01 || z.insetMask > 0.01) {
        ClastSample b1 = evalBarCobbles(q + vec2(-5.4, 2.9), 0.195, 0.047);
        ClastSample b2 = evalBarCobbles(q + vec2(7.3, -4.2), 0.086, 0.02);
        if (b2.height*(1.-band(.46,.62,terrainT/rNear)) > b1.height) barC = b2;
        else barC = b1;
      }
    }

    // 1. INTERLOCKED VARNISHED DESERT PAVEMENT ARMOR (calibrated seamlessly between Tier 1 & Tier 2!):
    vec3 clastDark   = vec3(.049,.033,.027); // deep manganese-iron desert varnish
    vec3 clastBronze = vec3(.18,.084,.045); // iron-oxide mahogany-bronze patina
    vec3 clastChar   = vec3(.054,.053,.063); // burnished gunmetal basaltic clast
    vec3 vesSilt     = vec3(0.42,  0.34,  0.24);  // authentic warm dusty-khaki vesicular Av silt mortar

    float pavVar = fbm3(q * 0.075 + vec2(3.1, -2.4));
    vec3 nearPavRock = mix(mix(clastDark, clastBronze, pavC.seed), clastChar, smoothstep(0.55, 0.92, fract(pavC.seed * 7.3)));
    float flake=(vnoise3(p*227.)-.5)*(1.-band(.001,.008,groundPx));
    float chip=vnoise3(p*85.)-.5+.53*flake;
    float dust=fbm3(q*37.)-.5;
    float rind=band(.45,.8,fbm3(q*14.)+.38*chip+.32*dust);
    nearPavRock=mix(nearPavRock,vec3(.33,.193,.093),rind*.46*fNearMicro);
    nearPavRock*=1.+(.33*chip+.47*dust)*fNearMicro;
    vesSilt*=.78+.48*dust+.34*chip+.41*flake;
    nearPavRock*=1.+.33*flake;
    vec3 nearPavCol = mix(vesSilt * (0.86 + 0.20 * vnoise(q * 14.0)), nearPavRock, pavC.coverage);
    nearPavCol *= (0.58 + 0.42 * smoothstep(0.025, 0.11, pavC.edgeDist));

    // Area-matched Tier 2 aggregate pavement color + high-frequency Nyquist-filtered clast-grain variance (silky handoff!)
    float aggClastTex = 0.55 * fbm3(q * 5.2) + 0.45 * vnoise(q * 12.5);
    vec3 aggPavRock = mix(clastDark, clastBronze, 0.40 + 0.26 * pavVar);
    vec3 aggPavCol = mix(vesSilt * 0.82, aggPavRock, 0.89) * 0.88;
    aggPavCol *= (1.0 + 0.39 * (aggClastTex-.5) * fMid + 0.36 * (pavVar - 0.5));
    vec3 pavAlbedo = mix(aggPavCol, nearPavCol, nearW);

    // 2. INCISED STRATIFIED ALLUVIAL CUTBANK WALLS:
    float fines=vnoise3(p*16.)-.5;
    float bedding=p.y-.012*q.y+.11*fbm3(q*1.6)+.052*fines;
    float strata=2.*vnoise(vec2(.33*q.x+.14*q.y,5.6*bedding))-1.;
    float lensEdge=vnoise3(vec3(q*3.,bedding*13.));
    float wallGrain=(vnoise3(p*31.)-.5)*(1.-band(.017,.048,footprint));
    float pebLens=band(.51,.79,lensEdge+.15*strata);
    float cobbleLens = smoothstep(0.45, 0.82, vnoise(vec2(q.y * 1.8, p.y * 6.5)));
    vec3 cutSilt = mix(vec3(.21,.102,.06),vec3(.57,.391,.257), 0.5 + 0.5 * strata);
    vec3 cutCobble = mix(vec3(0.36, 0.29, 0.23), vec3(0.58, 0.48, 0.38), vnoise(q * 6.5 + p.y * 4.0));
    vec3 cutAlbedo = mix(cutSilt, cutCobble, cobbleLens * 0.55)*(.81+.35*fbm3(q*2.)+.4*fines-.38*pebLens+.52*wallGrain*fMid);

    // 3. FRESH UNVARNISHED WADI BAR GRAVELS (rounded multi-toned fluvial cobbles in bright coarse sand):
    vec3 barLight  = vec3(0.74, 0.67, 0.56);
    vec3 barWarm   = vec3(.45,.28,.15);
    vec3 barGrey   = vec3(.154,.133,.113);
    vec3 barSand   = vec3(0.68, 0.57, 0.42);

    vec3 nearBarRock = mix(mix(barGrey, barWarm, barC.seed), barLight, smoothstep(0.50, 0.86, fract(barC.seed * 5.7)));
    vec3 nearBarCol = mix(barSand * (0.90 + 0.16 * vnoise(q * 14.0) * fNearMicro), nearBarRock*(.93+.53*fines+.48*wallGrain), barC.coverage);
    nearBarCol *= (0.84 + 0.16 * smoothstep(0.04, 0.22, barC.edgeDist));

    vec3 aggBarCol = mix(barSand, mix(barGrey, barLight, 0.55 + 0.25 * fbm3(q * 0.30)), 0.62);
    aggBarCol *= (0.90 + 0.16 * fbm3(q * 0.90) * fMid);
    float scatter=band(.22,.74,fbm3(q*vec2(1.4,.58)));
    float lagStones=vnoise3(p*9.)-.5;
    aggBarCol*=.83+.34*(scatter-.5)+scatter*lagStones*fMid;
    vec3 barAlbedo = mix(aggBarCol, nearBarCol, nearW);

    // 4. ACTIVE BRAIDED SANDY THALWEG (sorted braid streaks and fine grit)
    float braidStreak = fbm3(vec2(z.signedOff * 0.95, q.y * 0.095) + vec2(1.7, -3.2));
    float sort=fbm3(vec2(z.signedOff*3.5,q.y*.7)+2.*braidStreak);
    float grit=vnoise(q*41.);
    vec3 thalwegAlb=mix(vec3(.147,.078,.038),vec3(.61,.455,.304),sat(.8*braidStreak+.77*sort-.21));
    thalwegAlb*=1.+(.46*(grit-.5)+.32*fines)*fNearMicro;
    barAlbedo*=.45+.51*sort+.44*fines*fNearMicro;

    // 5. STEPPED INSET FLOOD BENCH
    vec3 insetAlb = mix(vec3(.36,.24,.15), barAlbedo, 0.59)*(.92+.24*fines*fMid+.14*sort);

    // 6. DISTANT ALLUVIAL BAJADA & CRAGGY STRATIFIED DESERT MOUNTAINS (smooth organic transition, ZERO dark bar!)
    float mStrata = 0.5 + 0.5 * (2.*fbm3(vec2(p.y*.068+.009*p.x,p.z*.005)) - 1.);
    float mGully = ridge2(q * 0.022 + vec2(1.1, -3.4));
    vec3 bajadaAlb = mix(vec3(0.28, 0.21, 0.15), vec3(0.42, 0.32, 0.22), fbm3(q * 0.012));
    vec3 mtnAlb = mix(vec3(.125,.084,.087), vec3(.37,.205,.125), mStrata)
                * (0.82 + 0.30 * mGully);
    float mtnBlend = smoothstep(10.0,32.0,abs(p.y)) * z.fanMount;

    float wSum = z.pavementMask + z.cutbankMask + z.insetMask + z.barMask + z.thalwegMask + 1e-4;
    vec3 wadiLocalAlb = (pavAlbedo  * z.pavementMask
                       + cutAlbedo  * z.cutbankMask
                       + insetAlb   * z.insetMask
                       + barAlbedo  * z.barMask
                       + thalwegAlb * z.thalwegMask) / wSum;
    wadiLocalAlb=mix(wadiLocalAlb,cutAlbedo,.8*(1.-band(.45,.86,macroN.y))*z.insetMask);
    // Abraded bank faces expose the matrix through their gravel skin.
    float bare=(1.-band(.61,.94,macroN.y))*sat(z.barMask+z.insetMask+z.pavementMask);
    wadiLocalAlb=mix(wadiLocalAlb,cutAlbedo,bare);
    vec3 albedo = mix(wadiLocalAlb, bajadaAlb, z.fanMount * 0.72);
    albedo = mix(albedo, mtnAlb, mtnBlend);

    // Micro-normal enrichment:
    vec2 nearTilt = pavC.facetTilt * z.pavementMask + barC.facetTilt * (z.barMask + 0.86 * z.insetMask);
    vec2 aggBump = vec2(
      fbm3(q * 5.2 + vec2(0.08, 0.0)) - fbm3(q * 5.2 - vec2(0.08, 0.0)),
      fbm3(q * 5.2 + vec2(0.0, 0.08)) - fbm3(q * 5.2 - vec2(0.0, 0.08))
    );
    // Subtle stratified gravel-lens relief on incised cutbanks and sorted pebble relief in thalweg
    float cutBump=(.31*strata+.62*fines+.37*(pebLens-.35))*z.cutbankMask*fMid;
    float ripG=(.24*(sort-.5)+.11*fines)*z.thalwegMask*fMid;
    vec3 normal = normalize(geomN
      + vec3(fines,wallGrain,pebLens-.5)*(.54*fMid*sat(bare+z.cutbankMask))
      + vec3(nearTilt.x, 0.0, nearTilt.y) * (0.24 * nearW)+vec3(chip,0.,dust+.62*flake)*(.29*nearW*fNearMicro)
      + vec3(aggBump.x, cutBump, aggBump.y) * (0.31 * fMid * (1.0 - 0.68 * nearW))
      + vec3(0.0, 0.0, ripG));

    // Soft terrain, cutbank & near-clast micro-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = (nearW > 0.1) ? .0037 : .24;
    vec3 shOrig = p + macroN * ((nearW > 0.1) ? .0015 : .07);
    float shK = (lightMode == 2) ? 14.0 : 10.5;
    for (int i = 0; i < 64; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - ((reach < 3.5 && nearW > 0.1) ? heightCombined(a.xz, terrainT, rNear) : heightMacro(a.xz));
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, shK * g / reach);
      if (vis < 0.004 || reach > 260.0) break;
      reach += clamp(g * 0.55, (reach < 2.5 && nearW > 0.1) ? mix(.0025,.009,band(.04,.24,reach)) : (0.16 + 0.025 * reach), 1.8 + 0.16 * reach);
    }
    vis = sat(vis);

    float cloudShade=.82+.18*band(.31,.68,fbm3(q*.005+vec2(4.1,-2.8)));
    float nd = max(dot(normal, sun), 0.0);
    float directGate = band(0.0, 0.08, max(dot(macroN, sun), 0.0));
    float shadowTerm = vis * directGate;

    // Cutbank-toe broad contact AO grounding the steep incised walls into the inset flood bench + clast seam AO
    float cutToe = exp(-sq((z.normDist - 0.86) / 0.08)) * (1.0 - z.fanMount);
    float ao = 1.0 - 0.22 * z.cutbankMask - 0.20 * cutToe
             - 0.18 * nearW * (1.0 - smoothstep(0.04, 0.14, pavC.edgeDist)) * z.pavementMask;
    // Warm reflected sunlight bouncing off the sunlit eastern cutbank into the shaded sandy wadi floor
    float pebble=(1.-bare)*nearW*max(z.insetMask,z.barMask);
    ao*=1.-pebble*(.28*(1.-band(.05,.58,barC.edgeDist))+.19*(1.-geomN.y));
    if(terrainT<5. && z.pavementMask>.01){
      float shade=0.;
      for(int k=0;k<6;k++){
        float a=float(k)*2.4;
        float span=.012+float(k)*.007;
        float rise=heightCombined(q+span*vec2(cos(a),sin(a)),terrainT,rNear)-p.y;
        shade+=sat(rise/span);
      }
      ao*=1.-.127*shade*z.pavementMask*(1.-band(3.,5.,terrainT));
    }
    float wadiBounce = 0.22 * (z.thalwegMask + z.barMask + z.insetMask) * (1.0 - vis);
    vec3 illum = skyAmb * (0.38 + 0.62 * normal.y) * ao
               + bounceCol * ((0.62 - 0.38 * normal.y) * (0.48 + 0.52 * vis) + wadiBounce) * ao
               + sunCol * nd * vis * cloudShade;
    if(terrainT<95. && z.pavementMask<.95){
      WashScrubHit sh=traceWashScrub(p+vec3(0.,.012,0.),sun,8.,animAngle);
      if(sh.hit) illum*=1.-.74*sh.opacity;
    }
    color = albedo * illum*(1.+.23*pebble*dot(normal,vec3(.81,0.,-.54)));
    color*=1.-.13*pebble*band(.58,.86,fbm3(q*18.));

    // SEPARATE MATERIAL SPECULAR RESPONSES:
    // Glossy manganese-iron DESERT VARNISH on interlocked pavement clasts vs matte dusty FRESH WADI GRAVELS!
    vec3 hv = normalize(sun - v);
    float nh = max(dot(normal, hv), 0.0);
    float nv = max(dot(normal, -v), 0.0);
    float fres = 0.04 + 0.54 * pow(1.0 - nv, 4.0);

    float varnishCov = (1.-bare)*z.pavementMask * mix(0.86, pavC.coverage, nearW) * (1.0 - z.fanMount);
    // Broaden the reflected lobe as stones fall below the resolution limit.
    float varnishExp = mix(22.0, 56.0, nearW);
    float varnishGain = mix(0.086, 0.175, nearW);
    float varnishSpec = pow(nh, varnishExp) * varnishGain * varnishCov * shadowTerm;
    vec3 varnishSkyRefl = skyColor(reflect(v, normal), sun, animAngle, neutral, 0.2) * fres * varnishCov * .31;

    float freshSpec = pow(nh, 16.0) * 0.055 * (1.0 - varnishCov) * shadowTerm;
    color += sunCol * (varnishSpec + freshSpec) + varnishSkyRefl;

    if (uOpen > 0.5 && uDebug == 0) {
      vec3 ov = mix(vec3(0.98, 0.72, 0.12), vec3(0.18, 0.92, 0.88), z.cutbankMask);
      float maskOv = max(transBand * 0.75, z.cutbankMask * 0.45);
      color = mix(color, ov * (0.60 + 0.40 * nd), maskOv);
    }

    float haze = 1.0 - exp(-terrainT / HAZE);
    vec3 dustCol = mix(vec3(.28,.452,.74), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.94, 0.32);
    color = mix(color, dustCol, haze);

    // Diagnostic Mode 1 (Mechanism-specific: Varnished Clast Armor vs Fresh Bar Gravels & Wadi Incision):
    if (uDebug == 1) {
      vec3 pavD = mix(vec3(0.95, 0.88, 0.30), vec3(0.26, 0.14, 0.68), mix(0.86, pavC.coverage, nearW));
      vec3 cutD = vec3(0.94, 0.26, 0.14);
      vec3 insD = vec3(0.16, 0.76, 0.54);
      vec3 barD = mix(vec3(0.94, 0.72, 0.16), vec3(1.00, 0.86, 0.36), mix(0.62, barC.coverage, nearW));
      vec3 thaD = vec3(0.14, 0.74, 0.94);
      vec3 mtnD = vec3(0.46, 0.38, 0.44);
      vec3 localD = (pavD * z.pavementMask + cutD * z.cutbankMask + insD * z.insetMask
                   + barD * z.barMask + thaD * z.thalwegMask) / wSum;
      vec3 diag = mix(localD, mtnD, z.fanMount);
      color = diag * (0.48 + 0.52 * sat(dot(geomN, normalize(vec3(-0.65, 0.68, 0.35)))));
    }

    // Diagnostic Mode 2 (Representation / Proxy Tier & Placement Diagnostic):
    // Tier 1 Individual Near 3D Clasts = vivid cyan-teal with per-clast ID & boundaries;
    // Transition Band = bright amber-gold (shifts outward in uReference mode!);
    // Tier 2 Aggregate Far Relief Proxy = slate-violet (pavement) / warm tan (wadi) + 2 m contours!
    if (uDebug == 2) {
      float cSeed = mix(barC.seed, pavC.seed, z.pavementMask);
      float cEdge = mix(barC.edgeDist, pavC.edgeDist, z.pavementMask);
      vec3 tier1Col = mix(vec3(0.06, 0.35, 0.42), vec3(0.12, 0.86, 0.94), 0.35 + 0.65 * cSeed)
                    * smoothstep(0.03, 0.10, cEdge);
      vec3 tier2Col = mix(vec3(0.36, 0.34, 0.56), vec3(0.62, 0.46, 0.34), z.barMask + z.thalwegMask + z.insetMask);
      tier2Col = mix(tier2Col, vec3(0.48, 0.42, 0.52), z.fanMount);

      vec3 repCol = mix(tier2Col, tier1Col, nearW);
      repCol = mix(repCol, vec3(1.0, 0.72, 0.10), transBand * 0.92);

      float cont = 1.0 - smoothstep(0.0, max(0.04, groundPx * 1.1), abs(fract(p.y * 0.5) - 0.5) * 2.0);
      repCol = mix(repCol, vec3(0.98), cont * 0.55 * (1.0 - 0.5 * nearW));
      color = repCol * (0.50 + 0.50 * sat(dot(geomN, normalize(vec3(-0.65, 0.68, 0.35)))));
    }
  } else if (uDebug == 1) {
    color = vec3(0.10, 0.12, 0.16);
  } else if (uDebug == 2) {
    color = vec3(float(steps) / float(maxSteps), 0.12, 0.22);
  }

  if(scrub.hit) color=mix(color,plant,scrub.opacity);
  if (uDebug == 0) {
    // Wind strips fines off exposed sheets of channel sediment.
    // Integrate in world metres up to opaque ground, fading through scrub.
    float endT=min(terrainT,42.);
    float tau=0.;
    for(int i=0;i<36;i++){
      float d=endT*(float(i)+.5)/36.;
      vec3 a=eye+d*v;
      if(a.y>3.2||a.y<.2)continue;
      float off=a.x-wadiCenterX(a.z);
      float fetch=1.-band(.37,.89,abs(off)/wadiHalfWidth(a.z));
      if(fetch<=0.)continue;
      float alt=a.y-heightMacro(a.xz);
      if(alt<0.||alt>1.96)continue;
      vec3 m=vec3(a.x*.46,alt*3.,a.z*1.24);
      float plume=0.;
      for(int k=0;k<2;k++){
        float age=phase-float(k);
        vec3 b=m-vec3(3.65,.24,-1.3)*age;
        float n=.68*vnoise3(b)+.32*vnoise3(2.44*b);
        plume+=band(.48,.765,n)*exp(-sq((alt-.13-.54*n)/.48))*
           (k==0?1.-band(0.,1.,phase):band(0.,1.,phase));
      }
      float clear=scrub.hit ? 1.-scrub.opacity*band(scrub.t-.35,scrub.t+.35,d) : 1.;
      tau+=fetch*plume*clear*endT*.0086;
    }
    color=mix(color,vec3(1.14,.695,.351),1.-exp(-tau));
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
  vec2 d=vec2(.24,.22);
  fragColor=vec4(.5*(sampleScene(gl_FragCoord.xy-d)+sampleScene(gl_FragCoord.xy+d)),1.);

}
