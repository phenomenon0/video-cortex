#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-53-basalt-column-amphitheater
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Exact Voronoi border distance, polynomial smin, and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Columnar basalt amphitheater SDF, exact neighbor-prism Voronoi extruder, coherent cross-joint cleavage planes,
// angular talus scree aprons, and diagnostics are original derivations.
precision highp float;
precision highp int;

// Bare columnar basalt amphitheater with irregular polygonal cooling-joint prisms,
// coherent broken cross-joint faces, angular talus aprons, and rugged stepped volcanic mesas.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry volcanic basalt; > 0.5 = post-rain wet basalt sheen
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up of fractured prism heads & talus
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse amphitheater view
uniform int uLight;       // 0 = Default sun, 1 = High clear sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Cell IDs + joint network + fracture relief, 2 = Landform/representation map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field fracture precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 540.0;
const float HAZE = 360.0;

// Curated survey cameras (world metres, +Y up)
const vec3 EYE=vec3(-5.95,6.68,-15.4);
const vec3 LOOK=vec3(3.,9.25,22.);
const vec3 CLOSE=vec3(-10.6,6.64,-14.95);
const vec3 CLOOK=vec3(-6.,3.58,-6.);
const vec3 REVERSE=vec3(14.,17.,15.);
const vec3 RLOOK=vec3(-14.,6.,1.);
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
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float s = 0.56 * vnoise(p);
  p = R2 * p * 2.04 + vec2(13.7, -9.2);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.07 + vec2(-5.3, 11.4);
  s += 0.16 * vnoise(p);
  return s;
}

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.4, 14.9);
  s += 0.14 * vnoise(p);
  p = R2 * p * 2.04 + vec2(9.2, -12.7);
  s += 0.08 * vnoise(p);
  return s;
}

float ridge(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

// ============================================================================
// Macro Volcanic Amphitheater Geometry (metres)
// ============================================================================
const vec2 AMP_CENTER = vec2(2.0, 3.0);
const float COL_PITCH = 1.08;

float amphRimRadius(vec2 xz,float a){
 return 26.+3.2*sin(a*4.+.6)+6.*exp(-sq((a+.24)/.38))+5.*(vnoise(.12*xz)-.5);
}
float amphitheaterMacro(vec2 p){
 vec2 d=p-AMP_CENTER;
 float a=atan(d.x,d.y+.00001),r=length(d);
 if(r>62.){
   // Breached, superposed distant flows with a lower paleovalley to the left.
   float drainage=exp(-sq((p.x+.095*p.y+8.*sin(p.y*.044))/34.));
   float flow=5.+20.*fbm4(p*.013)+6.*ridge(p*.052)+1.3*ridge(p*.25);
   flow*=1.-.76*drainage;
   float shelf=floor(flow/4.8)+band(.28,.71,fract(flow/4.8));
   return band(68.,122.,r)*(mix(flow,shelf*4.8,.57)+band(162.,248.,r)*(12.+13.*ridge(p*.026)));
 }
 float s=r-amphRimRadius(p,a);
 float gap=band(.12,.45,abs(a+.24));
 float arc=(1.-band(1.08,1.84,abs(a)))*(.13+.87*gap);
 float collapse=exp(-sq((a-.82)/.135));
 float crest=10.+11.*band(-.08,.38,a)*(1.-band(.56,.77,a))+4.*band(.95,1.12,a)+7.*(fbm3(p*.068)-.5)-4.1*collapse;
 // Weak zone cuts obliquely across the cooling front.
 float scar=exp(-sq((a-.505+.0019*(r-28.))/.071));
 crest-=scar*(5.9+4.1*vnoise(.5*p));
 s-=4.2*collapse+scar*3.2;
 float h=arc*((2.1+1.74*band(.2,.78,vnoise(p*.32)))*band(-8.,-3.,s)+crest*band(-1.,2.2,s)+1.2*band(5.,13.,s));
 vec2 f=(p-vec2(-11.,-9.))*vec2(.82,1.);
 return h+4.85*(1.-band(3.,11.,length(f)))+6.*(1.-band(3.,12.,length(p-vec2(13.,-5.))))+.45*vnoise(.35*p);
}

// Faceted angular basalt talus blocks (flat-topped shattered prism slabs)
float angularTalusBlocks(vec2 xz) {
  vec2 q = R2*xz*1.52+1.2*vec2(vnoise(xz*.27),vnoise(xz*.32+4.));
  vec2 b = floor(q);
  float md = 8.0;
  vec2 mr = vec2(0.0);
  vec2 bestId = b;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      vec2 jit = hash22(id + vec2(19.3, -7.1));
      vec2 r = id + 0.14 + 0.72 * jit - q;
      float d2 = dot(r, r);
      if (d2 < md) {
        md = d2;
        mr = r;
        bestId = id;
      }
    }
  }
  float dEdge = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      if (abs(id.x - bestId.x) < 0.5 && abs(id.y - bestId.y) < 0.5) continue;
      vec2 jit = hash22(id + vec2(19.3, -7.1));
      vec2 r = id + 0.14 + 0.72 * jit - q;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-6) {
        dEdge = min(dEdge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  vec2 seed = hash22(bestId + vec2(43.7, 11.2));
  float slabMask = band(0.02, 0.14, dEdge);
  float tilt = dot(mr, (seed - 0.5) * 0.69);
  float slabH = (0.018 + (0.19+.6*band(.42,.76,fbm3(.46*xz))) * seed.x*seed.x + .54*tilt) * slabMask;
  float gravel = 0.11 * ridge(xz * 1.9 + vec2(4.1, -2.8)) + 0.06 * (fbm3(xz * 4.5) - 0.5);
  return slabH + gravel;
}

float talusHeight(vec2 xz, out float talusWeight) {
  vec2 d = xz - AMP_CENTER;
  float r = length(d);
  float ang = atan(d.x, d.y+.00001);
  float rimR = amphRimRadius(xz, ang);
  float amphMask = 1.-band(1.25,2.05,abs(ang));
  float s=r-rimR;
  float linearSlope=sat((s+11.)/12.);
  float runout=exp(-sq((ang-.94)/.24))+.39*exp(-sq((ang-.16)/.18))+.58*exp(-sq((ang-.54+.009*(r-20.))/.18));
  float chuteCones=.065+.29*fbm3(vec2(ang*6.,r*.08))+.46*runout;
  linearSlope=sat(linearSlope+.17*runout);
  float chuteRibs=.29*ridge(vec2(ang*14.,r*.08));
  float baseFloor=.52*fbm3(xz*.12);

  float fanMask = band(-17.5, -10.5, s) * (1.0 - band(2.0, 10.5, s));
  float apronH = baseFloor + amphMask * (pow(max(linearSlope, 1e-6), 1.15) * 6.1 * chuteCones + fanMask * chuteRibs);

  float basinFloorMask = 1.0 - band(14.0, 22.0, r);
  float fgScree = (1.0 - band(5.0, 15.0, length((xz - vec2(-4.5, -4.0)) * vec2(0.85, 1.1))))
                * band(0.32, 0.74, fbm3(xz * 0.16 + 4.1)) * 1.15;

  talusWeight = sat(amphMask * fanMask * 1.30 + fgScree * 0.65 + basinFloorMask * 0.55);
  float blocks = (talusWeight > 0.04) ? angularTalusBlocks(xz) : 0.0;
  float outwash=band(14.,42.,r)*(1.-amphMask)*(2.3+5.*fbm3(xz*.089));
  return apronH + fgScree + talusWeight * blocks+outwash;
}

vec4 columnSpec(vec2 cellId, vec2 cellWorldXZ) {
  float macroH = amphitheaterMacro(cellWorldXZ);
  vec2 rnd = hash22(cellId + vec2(7.13, 29.41));
  float rnd3 = hash12(cellId * 1.37 + vec2(53.2, -11.8));

  float slumpZone = fbm3(cellWorldXZ * 0.062 + vec2(4.2, -3.1));
  float tierStep = 1.19;
  float quantized = floor((macroH + (rnd.x - 0.5) * 2.8 + (slumpZone - 0.5) * 2.4) / tierStep) * tierStep;

  float colExposure = band(1.0, 7.0, macroH);
  float h=mix(macroH,quantized+(rnd.y-.35)*1.65,.72*colExposure);
  h-=band(.46,.75,slumpZone)*rnd3*rnd3*min(4.6,.64*h);

  vec2 inward = normalize(AMP_CENTER - cellWorldXZ + vec2(0.001));
  vec2 randTilt = (hash22(cellId + 91.7) - 0.5) * 0.28;
  vec2 tilt = inward * (0.11 + 0.11 * slumpZone) + randTilt;

  float bowl = (rnd3 - 0.48) * 0.14;
  return vec4(h, tilt.x, tilt.y, bowl);
}

vec2 jointWarp(vec2 p){
  // Changes of cooling rate across lobes broaden and compress joint fans.
  return vec2(.85*band(9.,16.,p.x)*band(12.,23.,p.y)+.83*sin(.29*p.x+.09*p.y)+.59*cos(.22*p.y),
              .61*cos(.36*p.y-.13*p.x)+.37*sin(.33*p.x));
}
vec2 toColLattice(vec2 xz){
  return (xz+jointWarp(xz))/COL_PITCH;
}
vec2 fromColLatticeApprox(vec2 lp,vec2 refXZ){
  vec2 p=lp*COL_PITCH;
  return p-jointWarp(p-jointWarp(refXZ));
}

vec2 cellSite(vec2 cellId) {
  vec2 j = hash22(cellId);
  float hexRow = mod(cellId.y, 2.0) * 0.46 - 0.23;
  return cellId + vec2(hexRow, 0.0) + 0.23 + 0.54 * j;
}

// Coherent broken cross-joint top cleavage plane for any cell
float columnTopPlane(vec2 pXZ, vec2 centerXZ, vec2 cellId, vec4 spec) {
  vec2 loc = pXZ - centerXZ;
  float r2 = dot(loc, loc);
  float stepDir = dot(loc, normalize(spec.yz + vec2(0.01)));
  float stepLedge = 0.024 * band(-0.18, 0.18, stepDir - 0.10 * (hash12(cellId + 19.0) - 0.5));
  return spec.x + dot(loc, spec.yz) + spec.w * r2 + stepLedge;
}

// ============================================================================
// Local 3D Extruded Polygonal Basalt Prism + Angular Talus SDF
// Nearest-site extrusion with a 3x3 neighbor bound and limited step length.
// ============================================================================
struct HitInfo {
  vec2 cellId;
  float edgeDist;
  float colTopH;
  float fractureVal;
  float isTalus;
  float isFar;
};

bool localRay=false;
float mapScene(vec3 p, bool needMeta, out HitInfo info) {
  info.cellId = vec2(0.0);
  info.edgeDist = 1.0;
  info.colTopH = 0.0;
  info.fractureVal = 0.0;
  info.isTalus = 0.0;
  info.isFar = 0.0;

  float distOrigin = length(p.xz - AMP_CENTER);
  float talusW = 0.0;
  float dTalus = (p.y - talusHeight(p.xz, talusW)) * 0.78;

  // Far rugged stepped volcanic plateau ridges (> 78m)
  if (distOrigin > 78.0) {
    float farH = amphitheaterMacro(p.xz) + 1.65 * ridge(p.xz * 0.062);
    float dFar = (p.y - farH) * 0.62;
    if (dTalus < dFar) {
      info.isTalus = 1.0;
      return dTalus;
    }
    info.isFar = 1.0;
    return dFar;
  }

  // Columns lean as a group normal to the local cooling front.
  float bend=max(0.,p.y-2.);
  vec2 foot=p.xz+bend*vec2(.112*sin(.147*p.x+.061*p.z),.086*cos(.161*p.z-.056*p.x));
  vec2 lp = toColLattice(foot);
  vec2 baseCell = floor(lp);

  // Pass 1: nearest Voronoi cooling-column center
  float md = 1e9;
  vec2 mr = vec2(0.0);
  vec2 bestId = baseCell;
  vec2 bestSite = baseCell;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = baseCell + vec2(float(i), float(j));
      vec2 s = cellSite(id);
      vec2 r = s - lp;
      float d2 = dot(r, r);
      if (d2 < md) {
        md = d2;
        mr = r;
        bestId = id;
        bestSite = s;
      }
    }
  }

  vec2 centerXZ = fromColLatticeApprox(bestSite, bestSite * COL_PITCH);
  vec4 spec0 = columnSpec(bestId, centerXZ);
  float topPlane = columnTopPlane(foot, centerXZ, bestId, spec0);

  // Successive transverse breaks have independent slope, penetration and spacing.
  vec2 seed=hash22(bestId+4.9);
  float fault=exp(-sq((centerXZ.x-.54*centerXZ.y)/3.7))*band(8.,19.,centerXZ.y);
  float span=(1.23+2.63*seed.x)*(1.-.36*fault);
  float track=p.y/span+seed.y+dot(mr,seed-.5)*.48;
  float slab=floor(track);
  vec2 scar=hash22(bestId+slab*vec2(4.,23.));
  float damage=.62*fbm3(p.xz*1.74+vec2(.91,-1.42)*p.y)+.38*vnoise(p.xy*3.2-p.z*1.8);
  float crack=abs(fract(track)-(.27+.46*scar.y)) *span;
  float crossGroove=(.005+.085*scar.x*scar.x)*band(.08,.49,scar.y+.2*damage)*(1.-band(.0,.13,crack+.07*(damage-.5)));
  float striae=.022*(damage-.5)+crossGroove+.053*band(.51,.77,damage);
  // Pass 2: exact Voronoi polygonal border distance (Quilez) + conservative neighbor prism distance
  float dBorder = 1e9;
  float dNeighborMin = 1e9;
  // Smooth distance-stable cooling-joint gap (crisp near, never sub-pixel sliver-aliasing in midground!)
  float jointHalfW = 0.032 + 0.008 * band(-1.0, 0.15, p.y - spec0.x);


  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = baseCell + vec2(float(i), float(j));
      if (abs(id.x - bestId.x) < 0.5 && abs(id.y - bestId.y) < 0.5) continue;
      vec2 s = cellSite(id);
      vec2 r = s - lp;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-6) {
        float dPlane = 0.5 * (dot(r, r) - md) * inversesqrt(dr2) * COL_PITCH;
        dBorder = min(dBorder, dPlane);

        if(!localRay && dPlane<dNeighborMin){
          vec2 nXZ=fromColLatticeApprox(s,s*COL_PITCH);
          vec4 nSpec=columnSpec(id,nXZ);
          float nTop=columnTopPlane(foot,nXZ,id,nSpec);
          dNeighborMin=min(dNeighborMin,max(dPlane+.043,p.y-nTop));
        }
      }
    }
  }

  float depth=topPlane-p.y;
  float loss=band(.43,.72,damage)*(.096+.125*seed.x);
  float chip=(1.+.46*fault)*loss*(1.-band(.0,.33,abs(depth)));
  // Freeze-thaw spalls follow a short subsidiary plane at the exposed end.
  vec2 axis=normalize(hash22(bestId+41.17)-.5+vec2(.001));
  float cut=dot(mr,axis)+.057*(damage-.5);
  float seam=cut+.28*(seed.x-.5)+.038*sin(7.*dot(mr,axis.yx))+.045*(damage-.5)
             +.031*(vnoise(foot*12.)-.5);
  float split=abs(seam);
  float dPrism2D=jointHalfW+striae-dBorder+chip;
  float dTop=-depth+.092*(damage-.5)+.65*max(.0,.17-dBorder)*loss*6.;
  float opening=band(.56,.89,seed.y+.25*fault)*band(-.42,.18,dot(mr,vec2(axis.y,-axis.x))+.28*seed.x);
  dTop+=opening*((.024+.044*seed.x)*band(-.016,.0,seam)+(.029+.046*damage)*(1.-band(.001,.016,split)));
  dTop+=max(0.,cut-.24)*(.24+seed.x);
  dTop+=.044*(vnoise(7.4*foot+bestId)-.5);
  float dThisCol=max(max(dTop,dPrism2D),.7071*(dTop+dPrism2D+.024+loss*.64));
  float dCols = min(dThisCol, dNeighborMin);

  if (distOrigin > 64.0) {
    float farH = amphitheaterMacro(p.xz) + 1.65 * ridge(p.xz * 0.062);
    float dFar = (p.y - farH) * 0.62;
    float blend = band(64.0, 78.0, distOrigin);
    dCols = mix(dCols, dFar, blend);
    info.isFar = blend;
  }

  float dFinal = min(dCols, dTalus);

  if (needMeta) {
    info.cellId = bestId;
    info.edgeDist = dBorder;
    info.colTopH = topPlane;
    info.fractureVal = sat(crossGroove*11.);
    info.isTalus = (dTalus < dCols + 0.02) ? 1.0 : 0.0;
  }
  return dFinal;
}

float mapDist(vec3 p) {
  HitInfo dummy;
  return mapScene(p, false, dummy);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT; prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapDist(p + k.xyy * eps) +
    k.yyx * mapDist(p + k.yyx * eps) +
    k.yxy * mapDist(p + k.yxy * eps) +
    k.xxx * mapDist(p + k.xxx * eps)
  );
}

// ============================================================================
// Seamless 3.0s Periodic Atmospheric Sky & Highland Clouds
// ============================================================================
vec3 skyColor(vec3 v, vec3 sun, float phase, bool neutral) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(.036,.102,.154);
  vec3 horizon = mix(vec3(1.2,1.04,.81), vec3(0.92, 0.74, 0.54), pow(max(s, 1e-6), 2.8));
  vec3 col = mix(horizon, zenith, pow(max(sat(y), 1e-6), 0.48));
  col += vec3(0.40, 0.25, 0.12) * pow(max(s, 1e-6), 6.0) * (1.0 - 0.55 * sat(y));

  float ang = TAU * phase;
  float advection=fract(phase+.5)-.5;
  vec2 drift=vec2(-.21,.033)*advection;
  vec2 q = v.xz / (y + 0.068);
  q = R2 * q * vec2(.78,.69) + vec2(14.0, -6.0) + drift;
  vec2 wrap=vec2(-.21,.033)*(advection-sign(advection));
  float blend=.5*band(.09,.5,abs(advection));
  float c0=mix(fbm4(q*.93),fbm4((q-drift+wrap)*.93),blend);
  float c1=mix(fbm4(q*3.8),fbm4((q-drift+wrap)*3.8),blend);
  float detail=mix(fbm3(q*13.),fbm3((q-drift+wrap)*13.),blend);
  float cloud=.69*c0+.235*c1+.075*detail+.183*band(.11,.43,y);
  float vapor=band(.38,.59,cloud)*band(.04,.22,y);
  vec3 overcast=mix(vec3(1.45,1.24,.98),vec3(.066,.115,.16),band(.36,.958,cloud+.12*(detail-.5)));
  col=mix(col,overcast,vapor);
  float sunGain = neutral ? 0.18 : 1.0;
  col += sunGain * (vec3(0.44, 0.30, 0.14) * pow(max(s, 1e-6), 24.0)
                  + vec3(1.25, 1.06, 0.78) * band(0.9993, 0.99992, s));
  return col;
}

vec3 cellPalette(vec2 id) {
  float h = hash12(id + vec2(3.7, 11.3));
  float h2 = hash12(id * 1.9 + vec2(-8.1, 4.9));
  vec3 a = vec3(0.52, 0.50, 0.52);
  vec3 b = vec3(0.40, 0.38, 0.36);
  vec3 c = vec3(1.0, 1.0, 1.0);
  vec3 d = vec3(0.05, 0.33, 0.67);
  return (a + b * cos(TAU * (c * h + d))) * (0.76 + 0.36 * h2);
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(
    0.59719, 0.07600, 0.02840,
    0.35458, 0.90834, 0.13383,
    0.04823, 0.01566, 0.83777
  );
  const mat3 m2 = mat3(
     1.60475, -0.10208, -0.00327,
    -0.53108,  1.10813, -0.07276,
    -0.07367, -0.00605,  1.07602
  );
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float phase = fract(uTime / 3.0);
  float ang = TAU * phase;

  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    eye = CLOSE;
    look = CLOOK;
  } else if (uView == 2) {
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

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.45 : 0.51;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.92, 0.19, -0.34));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.24, 0.28, 0.93));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.72, 0.48, -0.50));
  } else {
    if (uLight == 1)      sun = normalize(vec3(-0.32, 0.82, -0.48));
    else if (uLight == 2) sun = normalize(vec3(0.90, 0.21, -0.38));
    else                  sun = normalize(vec3(-.94,.43,-.23));
  }

  // Trace the reflected shore with the same visibility path as the dry rock.
  float tw=rd.y<-.0001 ? (2.25-eye.y)/rd.y : FAR+1.;
  bool pool=false;
  vec3 incident=rd;
  vec2 lake=(eye+rd*tw).xz;
  float wave=0.;
  vec2 tilt=vec2(0.);
  if(tw>0. && tw<90. && uDebug==0){
    vec2 dir=normalize(vec2(.42,1.));
    float freq=2.35;
    float fetch=fbm3(lake*.32);
    for(int j=0;j<10;j++){
      float fj=float(j);
      float k=dot(lake,dir)*freq+ang*floor(1.4+sqrt(freq)*.65)+5.*fetch+fj*.67*fbm3(lake*.64+fj);
      float a=(1.-band(.9,3.5,freq*tw/(uResolution.y*max(.14,-rd.y))))/(1.+fj*.18);
      tilt+=a*dir*cos(k);
      wave+=a*sin(k)/freq;
      dir=mat2(.42,.9075,-.9075,.42)*dir;
      freq*=1.39;
    }
    // First-order vertical displacement at the plane intercept.
    tw+=.013*wave/rd.y;
    if(tw<=0.) {
      tw=FAR+1.;
    }
  }
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 84.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 720 : 610;
  float stepMul = uReference ? 0.41 : 0.48;

  for (int i = 0; i < 720; i++) {
    if(!pool && tw>0. && tw<90. && t>=tw && uDebug==0){
      t=tw;
      lo=t;
      vec3 n=normalize(vec3(-.013*tilt.x,1.,-.013*tilt.y));
      rd=reflect(rd,n);
      eye+=tw*(incident-rd);
      pool=true;
    }
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.2 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.00065, t * (uReference ? 0.00012 : 0.00021));
    hitEps+=band(67.,91.,length(p.xz-AMP_CENTER))*min(.14,t*.00073);
    if (d <= hitEps || (i == maxSteps - 1 && d < 0.22)) {
      if (d < 0.0) {
        float a = lo, b = t;
        for (int k = 0; k < 5; k++) {
          float m = 0.5 * (a + b);
          if (mapDist(eye + m * rd) > 0.0) a = m;
          else b = m;
        }
        t = b;
      }
      hit = true;
      break;
    }
    lo = t;
    float minStep = 0.35 * hitEps;
    t += max(minStep, min(d * stepMul, (length(p.xz-AMP_CENTER)<65.?.42:min(3.5,t*.035))));
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    HitInfo info;
    mapScene(p, true, info);

    float normEps = clamp(footprint * (uReference ? 0.36 : 0.53),.004,info.isFar>.5?.28:.011);
    vec3 N = calcNormal(p, normEps);

    vec3 geoN=N;
    float isTopFace = band(0.56, 0.86, N.y) * (1.0 - info.isTalus) * (1.0 - info.isFar);

    // Nyquist-filtered basalt cleavage & crystalline volcanic micro-grain normal perturbation
    float fade1 = 1.0 - band(0.05, 0.42, footprint);
    float fade2 = 1.0 - band(0.015, 0.14, footprint);
    vec2 gPos = p.xz * 3.1 + vec2(p.y * 1.65, -p.y * 1.15);
    float g0 = fbm3(gPos);
    float gx = fbm3(gPos + vec2(0.06, 0.0)) - g0;
    float gz = fbm3(gPos + vec2(0.0, 0.06)) - g0;
    // Fine basaltic cleavage facets + hackle micro-texture on broken tops & vertical prism walls
    float grainScale = mix(0.24, 0.38, info.isTalus) * fade1;
    N = normalize(N + vec3(gx, 0.0, gz) * grainScale);

    // Crossed projections break up hackle marks on steep faces.
    vec2 a=p.xz+vec2(.61,-.87)*p.y;
    vec2 b=p.xy+vec2(-.75,.58)*p.z;
    float chips=fbm4(a*5.6)+fbm3(b*10.2)-1.;
    float pores=(vnoise(R2*a*49.)+vnoise(b*72.)-1.)*(1.-band(.005,.025,footprint));
    float pits=vnoise(a*176.)+vnoise(b*139.)-1.;
    pores+=.76*pits*(1.-band(.002,.009,footprint));
    float rind=.45*fbm3(.84*a)+.55*fbm3(p.xz*1.4+p.y*.14)+.45*chips+.23*pores;
    // Porous chilled selvage and mineral bloom on drainage tracks.
    vec2 wall=vec2(p.x*.71+p.z*.83,p.y);
    float seep=fbm4(wall*vec2(3.2,.34)+.08*chips);
    float runoff=band(.53,.73,seep+.08*chips)*(1.-isTopFace);
    float scale=1.-band(.002,.019,footprint);
    float flecks=vnoise(b*118.)+vnoise(a*85.)-1.;
    float vesicles=band(.4,.66,flecks-.11*chips)*scale;
    vec3 grain=vec3(vnoise(23.*a),vnoise(31.*b),vnoise(28.*(a+b)))-.5;
    N=normalize(N+grain*((.25-.21*band(.006,.049,footprint))*(1.-info.isFar))+.13*vec3(chips,pores,-chips)*(1.-info.isFar));
    float cellTone = hash12(info.cellId + vec2(17.4, 5.2));
    float cellWarm = hash12(info.cellId + vec2(-23.1, 41.8));
    float fineGrain = fbm3(p.xz * 7.2 + vec2(p.y * 3.6, 0.0));

    // Fresh fractured dark obsidian-charcoal basalt with rich warm iron-oxide weathering along cooling seams
    vec3 freshBasalt = mix(vec3(0.044, 0.050, 0.062), vec3(0.092,0.105,0.125), cellTone * 0.65 + fineGrain * 0.35);
    vec3 warmOxide   = vec3(0.24, 0.132, 0.064);
    vec3 seamPatina  = vec3(0.20, 0.155, 0.105);
    vec3 topDust     = mix(vec3(0.105, 0.124, 0.137), vec3(0.245, 0.22, 0.175), fbm3(p.xz * 0.52));

    // Crisp vertical fracture darkening at cooling joints + subtle horizontal cross-joint seam line!
    float crossSeam=info.fractureVal*(1.-isTopFace);
    float jointMask = 1.0 - band(0.02, 0.16, info.edgeDist + footprint * 0.5);
    float oxidePatch = band(0.36, 0.74, fbm3(vec2(p.x * 0.18 + p.z * 0.14, p.y * 0.12)))
                     * (0.35 + 0.65 * cellWarm);
    vec3 prismCol = freshBasalt;
    prismCol = mix(prismCol, warmOxide, oxidePatch * 0.29);
    prismCol = mix(prismCol, seamPatina, jointMask * 0.14);
    prismCol *= 0.82 + 0.18 * band(0.01, 0.09, info.edgeDist + footprint * 0.35);
    prismCol *= 1.0 - 0.56 * crossSeam;
    prismCol = mix(prismCol, topDust, isTopFace * 0.28);

    // Subtle olive-ochre volcanic crust lichen on high weathered flat prism crowns
    float crust = band(0.56, 0.82, fbm3(p.xz * 0.72 + 7.2)) * isTopFace * band(3.5, 22.0, p.y);
    prismCol = mix(prismCol, vec3(0.24, 0.22, 0.11), crust * 0.36);

    // Angular dark volcanic talus apron (contrasting dark fractured chunks + warm volcanic ash silt)
    float clastVar = fbm3(p.xz * 1.45 - vec2(3.1, 6.4));
    vec3 talusCol = mix(vec3(0.062, 0.066, 0.074), vec3(0.185, 0.160, 0.130), clastVar);
    float fineSilt = band(0.55, 0.86, N.y) * band(0.32, 0.72, fbm3(p.xz * 0.42));
    talusCol = mix(talusCol, vec3(0.195, 0.165, 0.132), fineSilt * 0.42);

    // Rugged stepped distant volcanic trap-basalt horizon ridges (layered dark lava flows + cold scree)
    float farTrap=fbm3(p.xz*.092+vec2(.13,-.1)*p.y);
    float farCrag = ridge(p.xz * 0.065);
    vec3 farCol = mix(vec3(0.055, 0.062, 0.075), vec3(0.145, 0.140, 0.132), farTrap * 0.65 + farCrag * 0.35);

    vec3 albedo = mix(prismCol, talusCol, info.isTalus);
    albedo = mix(albedo, farCol, info.isFar);
    albedo *= 0.88 + 0.22 * (fineGrain - 0.5) * fade2;

    float stain=band(.59,.89,rind)*band(2.6,4.,p.y)*(1.-info.isFar);
    float lichen=stain*band(.34,.85,geoN.y)*band(.3,.68,fbm3(p.xz*1.9));
    albedo=mix(albedo,vec3(.21,.117,.039),.29*stain);
    float colony=band(.57,.68,fbm4(p.xz*1.16)+.16*chips+.12*pores+.13*flecks*scale);
    colony*=band(.4,.82,geoN.y)*band(2.61,3.54,p.y)*(1.-info.isFar);
    albedo=mix(albedo,vec3(.189,.195,.081),max(lichen,colony*.55));
    albedo*=1.-.32*runoff*(1.-info.isFar)*(1.-band(.026,.075,footprint))-.39*vesicles;
    albedo+=.033*scale*band(.24,.63,-flecks);
    albedo*=1.-.23*band(.0,.5,info.isTalus);
    albedo*=mix(clamp(.94+.31*chips+.25*pores,.46,1.48),1.,info.isFar);
    float wet=max(sat(uOpen)*.85,1.-band(2.27,2.79+.31*fineGrain,p.y));
    albedo *= mix(1.0, 0.58, wet * (0.55 + 0.45 * band(0.3, 0.85, N.y)));

    // Consistent soft raymarched shadows (prompt.md H.4)
    localRay=true;
    float vis = 1.0;
    float shT = 0.08;
    vec3 shOrigin = p + geoN * 0.055;
    float shK=8.;
    for (int i = 0; i < 62; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 75.0) break;
      shT += clamp(h * 0.62, 0.019 + 0.002 * shT, .125+.012*shT);
    }
    localRay=false;
    for(int j=0;j<12;j++){
      float travel=6.+float(j)*2.65;
      vec3 b=p+sun*travel;
      float cover=amphitheaterMacro(b.xz);
      vis=min(vis,band(-2.,1.,b.y-cover));
    }
    vis=sat(vis);

    // 3-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 3; i++) {
      float distA = 0.18 * float(i) * float(i);
      float da = mapDist(p + N * distA);
      ao += (distA - da) * aoScale;
      aoScale *= 0.52;
    }
    ao = sat(1.0 - ao * 0.72);
    ao *= 0.72 + 0.28 * band(0.0, 0.09, info.edgeDist);

    float dapple=.66+.34*band(4.,15.,p.y+2.*fbm3(p.xz*.13));
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.75)
                : (lightMode == 2) ? vec3(2.85, 1.72, 0.95)
                : (lightMode == 3) ? vec3(2.45, 1.62, 0.98)
                : (uLight == 1)    ? vec3(1.95, 1.88, 1.76)
                                   : vec3(4.03,3.17,2.32);
    vec3 skyAmb = neutral ? vec3(0.36) : vec3(.36,.53,.74);
    vec3 bounceCol = neutral ? vec3(0.18) : vec3(.24,.247,.275);

    vec3 illum = skyAmb * (0.42 + 0.58 * N.y) * ao
               + bounceCol * (0.55 - 0.45 * N.y) * (0.55 + 0.45 * ao)
               + sunCol * nd * vis * dapple;

    vec3 H = normalize(sun - rd);
    float rough = mix(mix(0.64, 0.82, info.isTalus), 0.20, wet);
    float specPow = mix(56.0, 12.0, rough);
    float fres = 0.04 + 0.96 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 5.0);
    float spec = (1.-.82*info.isFar)*pow(max(dot(N, H), 0.0), specPow) * vis * nd * dapple * mix(.051,.145,wet)*(1.-.7*band(.018,.05,footprint));
    vec3 envSpec = skyColor(reflect(rd, N), sun, phase, neutral) * fres * ao * mix(.039, .29, wet)*(1.-.85*band(.018,.045,footprint));

    color = albedo * illum + sunCol * spec + envSpec;

    float haze = 1.0 - exp(-t*t / (76.*HAZE));
    float valleyMist = exp(-max(p.y - 1.5, 0.0) * 0.068) * (1.0 - exp(-t / 105.0)) * 0.175;
    vec3 fogCol = mix(vec3(.18,.30,.42), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.71, 0.29);
    color = mix(color, fogCol, sat(haze + valleyMist));

    // Diagnostics
    if (uDebug == 1) {
      vec3 idCol = cellPalette(info.cellId);
      float jointLine = 1.0 - band(0.015, 0.065, info.edgeDist);
      float reliefShade = 0.48 + 0.52 * sat(0.35 + 0.65 * dot(N, sun));
      float fracContour = 1.0 - band(0.0, 0.14, abs(fract(p.y * 1.4) - 0.5));
      vec3 colVis = mix(idCol * (0.68 + 0.42 * info.fractureVal), vec3(0.04, 0.05, 0.07), jointLine * 0.85);
      colVis = mix(colVis, vec3(1.0, 0.95, 0.72), fracContour * 0.22 * (1.0 - isTopFace));
      colVis *= (1.0 + 0.20 * isTopFace);
      vec3 talusVis = vec3(0.42, 0.36, 0.32) * (0.65 + 0.35 * fbm3(p.xz * 2.5));
      color = mix(colVis, talusVis, info.isTalus) * reliefShade;
    } else if (uDebug == 2) {
      vec3 shaftC = vec3(0.18, 0.50, 0.86);
      vec3 topC   = vec3(0.95, 0.68, 0.22);
      vec3 talusC = vec3(0.84, 0.30, 0.44);
      vec3 farC   = vec3(0.22, 0.66, 0.56);
      vec3 zone = mix(shaftC, topC, isTopFace);
      zone = mix(zone, talusC, info.isTalus);
      zone = mix(zone, farC, info.isFar);
      float contour = 1.0 - band(0.0, 0.08, abs(fract(p.y * 0.5) - 0.5));
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, -0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.96, 0.98, 1.0), contour * 0.35);
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.08, 0.10, 0.13);
  }

  if(pool){
    float shore=hit ? band(0.,2.,t-tw) : 1.;
    float fr=.063+.77*pow(sat(1.+incident.y-.013*dot(incident.xz,tilt)),5.);
    float shallows=band(.47,3.45,min(2.6,amphitheaterMacro(lake))+.87*(fbm3(lake*1.2)-.36));
    vec3 deep=mix(vec3(.012,.055,.073),vec3(.031,.093,.102),shallows)*(.48+.52*shore+.085*wave);
    // Limit isolated reflected solar glints below the wave footprint.
    vec3 reflected=color/(1.+color*1.73);
    // At grazing angles the reflected footprint spans many joint widths.
    reflected=mix(reflected,vec3(.115,.151,.17),.74*band(23.,54.,tw));
    color=deep*(1.-fr)+reflected*fr;
  }
  if (uDebug == 0) {
    color = aces(color * 1.14);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
