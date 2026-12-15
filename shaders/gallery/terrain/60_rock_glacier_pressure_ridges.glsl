#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-60-rock-glacier-pressure-ridges
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT), https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT), https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Polynomial smooth minimum adapted from Inigo Quilez (MIT), https://iquilezles.org/articles/smin/
// Geomorphological formulation (curvilinear rock-glacier flow coordinates, parabolic advected
// transverse compression ridges, lobate snout apron, lateral shear levees/furrows, size-sorted
// block field, and analytical convex-polyhedron 3D boulder DDA traversal) is original.
precision highp float;
precision highp int;

// Bare alpine rock glacier tongue descending from an open high-alpine cirque.
// Features a steep freshly-raveled lobate snout, arcuate transverse compression ridges curved to
// viscous creep flow, lateral shear margins, size-sorted angular surface blocks with analytical
// 3D faceted polyhedron boulder ray intersections, and exposed curvilinear flow coordinates (s, n).
// World coordinates in metres; +Y up.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = bare alpine landscape; > 0.5 = subtle flow-coordinate grid overlay
uniform int uLightMode;   // 0 = Hero, 1 = Strict Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up on snout brow, ridges & 3D sorted blocks
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (up-valley down-flow view)
uniform int uLight;       // 0 = Default hero sun, 1 = High daylight, 2 = Grazing, 3 = Backlit
uniform int uDebug;       // 0 = Beauty, 1 = Exposed flow coordinates (s, n) & shear margins, 2 = Block size sorting & 3D proxy hits
uniform float uSlide;     // lateral camera translation in metres
uniform int uReference;   // 0 = Real-time traversal, 1 = Higher precision traversal & wider 3D block field
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 3200.0;
const float SLOPE = 3.1;
const float HAZE  = 5100.0;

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

vec3 hash32(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yxz + 33.33);
  return fract((a.xxy + a.yzz) * a.zyx);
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

vec3 voronoi2(vec2 p) {
  vec2 b = floor(p);
  float d1 = 8.0, d2 = 9.0, idh = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b + vec2(float(i), float(j));
      vec2 h = hash22(g);
      vec2 v = g + 0.12 + 0.76 * h - p;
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

// --- Rock Glacier Curvilinear Flow Coordinate System (s, n, uArc) ---
float rgCenterX(float z) {return 29.*sin(z*.014+.18)-.175*z;}
float rgCenterDX(float z) {return .406*cos(z*.014+.18)-.175;}
struct FlowCoord {
  float s;          // upslope distance from snout toe along centerline (m)
  float sFront;     // upslope distance behind the curved lobate snout planform (m)
  float n;          // signed lateral offset from centerline (m)
  float nNorm;      // normalized lateral coordinate in [-1, 1] inside tongue
  float halfW;      // local half-width of rock glacier tongue (m)
  float uArc;       // parabolic flow-advected longitudinal phase coordinate (m)
  vec2  tang;       // unit upslope centerline tangent (flow is -tang)
  vec2  norm;       // unit lateral normal (+x side)
  float bodyMask;   // [0, 1] inside rock glacier body
  float snoutFace;  // [0, 1] steep freshly raveled lobate snout apron
  float shearMask;  // [0, 1] lateral shear margin / levee zone
  float ridgeWave;  // [-1, 1] transverse compression ridge wave
  float blockDiam;  // local size-sorted surface block diameter (m)
};

FlowCoord evalFlowCoord(vec2 p) {
  float z=p.y;
  float s=z+38.;
  float dx=rgCenterDX(z);
  vec2 tang=normalize(vec2(dx,1)),norm=vec2(tang.y,-tang.x);
  float nDist=(p.x-rgCenterX(z))*tang.y;
  float halfW=59.+10.*sin(s*.024)+18.*band(165.,280.,s);
  float nNorm=nDist/halfW, an=min(1.5,abs(nNorm));
  float broken=fbm3(p*.046)-.5;
  float sFront=s-39.*sq(an)+12.*broken-12.*exp(-sq((nNorm-.36)*3.6));
  float edge=smin(sFront,(1.-an)*halfW+14.*broken,17.);
  // Fan out at the angle of repose and let individual scree chutes
  // overrun the low toe. Keep the shear ridges on the upper surface.
  float debris=fbm3(vec2(nDist*.099,s*.028)+3.);
  edge+= (1.-band(0.,18.,edge))*(8.*(debris-.35)+3.*broken);
  float rootFade=1.-band(235.,340.,s);
  float bodyMask=sat(smin(-smin(-edge,0.,6.)*.039,1.,.23))*rootFade;
  float snoutFace=band(-2.,5.,edge)*(1.-band(17.,28.,edge))*rootFade;
  float shearMask=exp(-sq((an-.67)*12.))*band(20.,47.,sFront)*rootFade;
  float uArc=s-(28.+8.*sin(s*.028))*sq(an)+6.*broken;
  float slip=band(48.,79.,s)*(1.-band(96.,141.,s))*band(-.42,.22,nNorm);
  float thrust=exp(-sq((s-68.)*.033))*band(-.65,.48,nNorm);
  uArc+=5.9*thrust+3.6*broken+slip*8.-3.5*sin(nNorm*5.+s*.028);
  float phase=.327*uArc-.00043*sq(min(300.,max(s,0.)))+1.5*sin(nNorm*3.+s*.05);
  float ridgeWave=(sin(phase)-.24*sin(2.*phase+.4))*band(15.,31.,edge)*rootFade*(1.-.64*slip)
      *(.64+.45*band(.23,.65,fbm3(vec2(s*.052,nDist*.021))))
      *(1.-.68*exp(-sq((s-42.+.48*nDist)*.083))*band(-.55,.04,nNorm));
  float toePile=exp(-sq((edge+1.5)*.19))*band(.29,.67,debris);
  float bDiam=mix(.38+1.4*band(.38,.67,fbm3(p*.071)),1.32+.68*ridgeWave+.36*band(.4,.65,debris),bodyMask)*(1.-.45*snoutFace)+.74*toePile;
  FlowCoord fc;
  fc.s = s;
  fc.sFront = sFront;
  fc.n = nDist;
  fc.nNorm = nNorm;
  fc.halfW = halfW;
  fc.uArc = uArc;
  fc.tang = tang;
  fc.norm = norm;
  fc.bodyMask = bodyMask;
  fc.snoutFace = snoutFace;
  fc.shearMask = shearMask;
  fc.ridgeWave = ridgeWave;
  fc.blockDiam = bDiam;
  return fc;
}

float basin(vec2 q){
  vec2 a=q-vec2(-79.,37.);
  a.x+=.19*a.y+4.*sin(.13*a.y);
  return .41*exp(-sq((a.y+.58*a.x-5.)*.22))*band(-4.,6.,a.x)+length(a*vec2(.094,.034))+.68*(fbm3(q*.063)-.5)+.23*(fbm3(q*.27)-.5);
}
const float lake=8.7;
struct TerrainSample {
  float h;
  float valleyH;
  float tongueH;
  float shearFurrow;
  float snoutChutes;
  float snowMask;
  FlowCoord fc;
};

TerrainSample evalTerrainFull(vec2 p) {
  FlowCoord fc = evalFlowCoord(p);
  float an = abs(fc.nNorm);

  float drift=fbm3(p*.026)-.5;
  float valleyH=.098*p.y+.00019*sq(max(0.,p.y-80.))+13.*fbm4(p*.013);
  float side=p.x+.115*p.y;
  float wall=max(0.,abs(side)-99.+28.*drift);
  float head=max(0.,p.y-191.+.44*p.x);
  float ravine=p.y-118.+.34*p.x+13.*drift;
  vec2 fault=vec2(p.y+.11*p.x+27.*fbm3(p*.008),p.x)*vec2(.011,.006);
  float spurs=abs(2.*fbm4(fault+drift*.17)-1.);
  float crag=band(9.,74.,wall+head);
  valleyH+=wall*(side>0.?.32:.57)+head*.29+crag*(21.*spurs+29.*ridge(p*.009)+6.*ridge(p*.041)-20.);
  valleyH-=crag*exp(-sq(ravine/34.))*min(35.,wall*.27);
  valleyH+=crag*max(0.,52.-length((p-vec2(182.,68.))*vec2(.59,1.)))*.72;
  // Fault-bounded rib cut by oblique couloirs
  vec2 strike=vec2(p.x+.26*p.y,p.y-.26*p.x);
  float bench=band(89.,169.,strike.x+23.*spurs+14.*drift);
  float flute=abs(fbm4(strike*vec2(.009,.037)+.17*spurs)-.46);
  valleyH+=bench*(20.+49.*spurs+29.*flute-36.*exp(-sq((strike.y-45.+9.*drift)/23.)));
  valleyH-=min(17.,wall*.39)*band(0.,80.,p.x);
  valleyH+=max(0.,60.-length((p-vec2(-94.,-60.))*vec2(.85,1.)))*.37;
  valleyH+= (1.3+crag*1.5)*(ridge(p*.16)-.65);
  // Cut into the moraine along the foot of the lobe.
  float outlet=p.y+56.+.35*p.x+4.*sin(.123*p.x)+6.*drift;
  float ditch=exp(-sq(outlet/5.))*band(-30.,17.,p.x);
  valleyH-=1.85*ditch;
  float shearFurrow=exp(-sq((an-.56)*16.))*fc.bodyMask;
  float snoutChutes=fc.snoutFace*fbm3(vec2(fc.n*.27+.6*drift,fc.s*.046));
  float tongueH=fc.bodyMask*(13.+5.*fbm3(p*.026)+3.38*fc.ridgeWave+2.*fc.shearMask-1.6*shearFurrow)-2.17*snoutChutes;
  tongueH+=(.28+.58*fc.bodyMask+.3*fc.snoutFace)*(fbm3(p*.78)-.5)+.39*(ridge(p*1.53)-.71);
  float snowMask=band(.19,.78,-fc.ridgeWave)*band(.514,.686,.58*fbm3(p*.063)+.42*fbm3(p*.024+4.)-.091*fc.ridgeWave+.086*exp(-sq((fc.s-48.)*.072))*band(-.3,.17,fc.nNorm)-.044*fc.nNorm+.107*(fbm3(p*.16)-.5));
  snowMask=max(snowMask,crag*band(.43,.59,fbm4(p*.021)+.003*(valleyH-70.)-.57*spurs));
  TerrainSample ts;
  ts.h = valleyH + tongueH;
  if(abs(p.x+79.)<54. && abs(p.y-37.)<72.){
    float b=basin(p);
    float bank=lake+3.55*(b-.85)+.58*(ridge(p*.84)-.65);
    // Undulating gravel sill, overtopped locally by rubble fans.
    float gravel=fbm3(p*.56)-.5;
    float rim=-smin(-ts.h,-lake-.54-.51*gravel-.74*drift,.87);
    bank+=band(.78,1.27,b)*(.87*gravel+1.3*drift);
    ts.h=mix(smin(bank,rim,.71),ts.h,band(1.06,1.94,b));
  }
  ts.valleyH = valleyH;
  ts.tongueH = tongueH;
  ts.shearFurrow = shearFurrow;
  ts.snoutChutes = snoutChutes;
  ts.snowMask = snowMask;
  ts.fc = fc;
  return ts;
}

float height(vec2 p) {
  return evalTerrainFull(p).h;
}

// --- Deterministic 3D Faceted Angular Rock Boulders (Procedural Instancing Analog) ---
// Bounded 2D grid DDA intersecting exact analytical 12-plane beveled convex rock polyhedra
// deeply embedded in the terrain surface and sized directly by flow-sorted blockDiam.
const float BLK_CELL = 1.54;

struct BlockInfo {
  bool exists;
  vec3 center;
  float groundY;
  float radius;
  float diam;
  float seed;
  vec2 alignDir;
  float lichen;
  float onBody;
};

BlockInfo getBlockInCell(vec2 cid) {
  BlockInfo bi;
  bi.exists = false;
  vec3 h = hash32(cid * 1.19 + vec2(11.7, 37.3));
  vec2 xz = (cid + 0.06 + 0.88 * h.xy) * BLK_CELL;

  if (length(xz - vec2(-130., -71.)) < 6.0) return bi;
  if (length(xz - vec2(-28.0,   -4.0)) < 4.5) return bi;

  TerrainSample ts = evalTerrainFull(xz);
  // Natural boulder-field clustering on foreground moraine; dense megablocks on carapace crests & lateral levees
  float moraineCluster = band(0.36, 0.74, fbm3(xz * 0.048 + vec2(2.3, -4.1)));
  float baseProb = mix(0.48 * moraineCluster*(1.-band(25.,55.,ts.h)), (.34+.66*band(.26,.56,fbm3(xz*.079)+.13*ts.fc.ridgeWave)), ts.fc.bodyMask);
  float prob = baseProb * band(0.34, 0.86, ts.fc.blockDiam) * (1.0 - 0.66 * ts.fc.snoutFace) * (1.0 - 0.84 * ts.snowMask);
  if(abs(xz.x+79.)<34. && abs(xz.y-37.)<49.){
    float b=basin(xz);
    if(ts.h<lake+.07 && b<1.)return bi;
    prob=max(prob,.57*band(.8,1.08,b)*(1.-band(1.08,1.51,b))*moraineCluster);
  }
  if (h.z > prob) return bi;

  bi.exists = true;
  bi.diam = ts.fc.blockDiam * (0.32 + 0.82 * hash12(cid + vec2(53.1, 19.4)));
  bi.radius = clamp(bi.diam * 0.45, 0.16, .98);
  bi.groundY = ts.h;
  // Embed deeply into the talus carapace (only upper angular half protrudes -> zero floating!)
  bi.center = vec3(xz.x, ts.h - bi.radius * 0.079, xz.y);
  bi.seed = h.z * 41.0 + h.x * 17.0;
  float randAng = h.y * TAU;
  vec2 randDir = vec2(cos(randAng), sin(randAng));
  bi.alignDir = normalize(mix(randDir, ts.fc.tang, ts.fc.shearMask * 0.84));
  bi.lichen = sat((0.45 + 0.55 * ts.fc.bodyMask) * (1.0 - ts.fc.snoutFace) * (0.45 + 0.55 * h.x));
  bi.onBody = ts.fc.bodyMask;
  return bi;
}

// Analytical ray vs 12-plane (6-slab) beveled irregular angular gneiss polyhedron (zero cube silhouettes!)
bool intersectRockBlock(vec3 ro, vec3 rd, BlockInfo bi, float tMax,
                        out float hitT, out vec3 hitN) {
  hitT = tMax;
  vec3 oc = ro - bi.center;
  float b = dot(oc, rd);
  float rBound = bi.radius * 2.2;
  float disc = b * b - (dot(oc, oc) - rBound * rBound);
  if (disc < 0.0) return false;
  float sqd = sqrt(disc);
  float tNear = max(0.05, -b - sqd);
  float tFar = min(tMax, -b + sqd);
  if (tNear >= tFar) return false;

  vec2 d0 = bi.alignDir;
  vec2 d1 = vec2(-d0.y, d0.x);
  float tiltX = 0.56 * sin(bi.seed * 1.7);
  float tiltZ = 0.61 * cos(bi.seed * 2.3);

  // 6 slab pairs: 1 flattened top/bottom cleavage + 3 asymmetric fracture walls + 2 upper shoulder bevels
  vec3 axes[6];
  axes[0] = normalize(vec3(tiltX, 1.0, tiltZ));
  axes[1] = normalize(vec3(d0.x, 0.30 * sin(bi.seed * 3.1), d0.y));
  axes[2] = normalize(vec3(d1.x * 0.84 + d0.x * 0.54, 0.32 * cos(bi.seed * 4.3), d1.y * 0.84 + d0.y * 0.54));
  axes[3] = normalize(vec3(d1.x * 0.78 - d0.x * 0.62, -0.30 * sin(bi.seed * 5.7), d1.y * 0.78 - d0.y * 0.62));
  axes[4] = normalize(vec3(d0.x * 0.70 + d1.x * 0.25, 0.66, d0.y * 0.70 + d1.y * 0.25));
  axes[5] = normalize(vec3(-d0.x * 0.32 + d1.x * 0.68, 0.64, -d0.y * 0.32 + d1.y * 0.68));

  float ext[6];
  ext[0] = bi.radius * (0.25 + 0.52 * fract(bi.seed * 0.71)); // flattened platy gneiss slab
  ext[1] = bi.radius * (0.59 + 0.53 * fract(bi.seed * 0.37));
  ext[2] = bi.radius * (0.78 + 0.28 * fract(bi.seed * 0.53));
  ext[3] = bi.radius * (0.74 + 0.30 * fract(bi.seed * 0.89));
  ext[4] = bi.radius * (0.62 + 0.18 * fract(bi.seed * 0.29)); // angled upper shoulder chamfer
  ext[5] = bi.radius * (0.60 + 0.20 * fract(bi.seed * 0.61)); // second cross-shoulder chamfer

  float t0 = tNear, t1 = tFar;
  vec3 bestN = vec3(0.0, 1.0, 0.0);
  bool hitSlab = false;

  for (int i = 0; i < 6; i++) {
    vec3 ax = axes[i];
    float denom = dot(rd, ax);
    float num = dot(oc, ax);
    float e = ext[i];
    if (abs(denom) < 1e-5) {
      if (abs(num) > e) return false;
      continue;
    }
    float invD = 1.0 / denom;
    float ta = (-e - num) * invD;
    float tb = ( e - num) * invD;
    vec3 nNear = -ax;
    if (ta > tb) {
      float tmp = ta; ta = tb; tb = tmp;
      nNear = ax;
    }
    if (ta > t0) {
      t0 = ta;
      bestN = nNear;
      hitSlab = true;
    }
    t1 = min(t1, tb);
    if (t0 >= t1) return false;
  }

  if (!hitSlab || t0 <= 0.05 || t0 >= tMax) return false;
  hitT = t0;
  hitN = bestN;
  return true;
}

bool traceRockBlocks(vec3 ro, vec3 rd, float maxT, int maxCells, float maxDist,
                     out float outT, out vec3 outN, out BlockInfo outBi) {
  outT = min(maxT, maxDist);
  outN = vec3(0.0, 1.0, 0.0);
  outBi.exists = false;
  if (outT <= 0.1) return false;

  vec2 invDir = 1.0 / (abs(rd.xz) + vec2(1e-6));
  vec2 stepDir = vec2(rd.x >= 0.0 ? 1.0 : -1.0, rd.z >= 0.0 ? 1.0 : -1.0);
  vec2 pos = ro.xz / BLK_CELL;
  vec2 cell = floor(pos);
  vec2 tDelta = BLK_CELL * invDir;
  vec2 tSide = vec2(
    (rd.x >= 0.0 ? (cell.x + 1.0 - pos.x) : (pos.x - cell.x)) * BLK_CELL * invDir.x,
    (rd.z >= 0.0 ? (cell.y + 1.0 - pos.y) : (pos.y - cell.y)) * BLK_CELL * invDir.y
  );

  bool hitAny = false;
  float tCell = 0.0;
  vec2 entered=vec2(0);
  for (int i = 0; i < 52; i++) {
    if (i >= maxCells || tCell > outT) break;
    vec3 pApprox = ro + rd * (tCell + 0.5 * BLK_CELL);
    for(int j=0;j<9;++j){
      if(i>0 && j>=3)break;
      vec2 offset=vec2(j%3-1,j/3-1);
      if(i>0)offset=entered+abs(entered.yx)*float(j-1);
      BlockInfo bi=getBlockInCell(cell+offset);
    if (bi.exists && abs(pApprox.y - bi.center.y) < bi.radius * 3.4 + 8.8) {
      float ht; vec3 hn;
      if (intersectRockBlock(ro, rd, bi, outT, ht, hn)) {
        outT = ht;
        outN = hn;
        outBi = bi;
        hitAny = true;
      }
    }
    }
    if (tSide.x < tSide.y) {
      entered=vec2(stepDir.x,0);
      tCell = tSide.x;
      tSide.x += tDelta.x;
      cell.x += stepDir.x;
    } else {
      entered=vec2(0,stepDir.y);
      tCell = tSide.y;
      tSide.y += tDelta.y;
      cell.y += stepDir.y;
    }
  }
  return hitAny;
}

// --- High-Alpine Cobalt Sky & Cirrus/Lenticular Clouds (Seamless 3.0s Loop) ---
vec3 skyColor(vec3 v, vec3 sun, float loopAng, bool neutral, float skySunGain) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = neutral ? vec3(0.22) : vec3(0.048, 0.155, 0.42);
  vec3 horizon = neutral ? vec3(0.74) : mix(vec3(0.58, 0.70, 0.84), vec3(0.96, 0.80, 0.60), pow(max(s, 1e-6), 2.4));
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.45));
  if (!neutral) {
    col += vec3(0.42, 0.27, 0.13) * pow(max(s, 1e-6), 5.5) * (1.0 - 0.55 * sat(y)) * skySunGain;
  }

  vec2 q = v.xz / (y + 0.082);
  q = R * q * vec2(0.58, 1.52) + vec2(21.0, 7.0);
  float a=q.x*.71-loopAng;
  q=vec2(sin(a),cos(a))*1.38+vec2(q.y,-.27*q.y);
  float cloud = 0.64 * fbm4(q * 0.72) + 0.24 * fbm3(q * 2.5 + 3.2) + 0.12 * vnoise(q * 8.4);
  float cLit = 0.64 * fbm4((q + sun.xz * 0.10) * 0.72) + 0.24 * fbm3((q + sun.xz * 0.10) * 2.5 + 3.2);
  float vapor = band(0.49, 0.72, cloud) * band(0.02, 0.17, y);
  float lit = sat(0.52 + 1.9 * (cloud - cLit) + 0.35 * sq(s));
  vec3 cShadow = neutral ? vec3(0.46) : vec3(0.42, 0.52, 0.66);
  vec3 cBright = neutral ? vec3(0.86) : vec3(1.16, 1.05, 0.92);
  col = mix(col, mix(cShadow, cBright, lit), vapor * 0.85);

  if (!neutral) {
    col += vec3(0.38, 0.28, 0.16) * pow(max(s, 1e-6), 28.0) * skySunGain;
    col += vec3(1.30, 1.12, 0.86) * band(0.9994, 0.99995, s) * skySunGain;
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

// Size-sorted angular talus clast mosaic & cleavage normals (Nyquist-faded)
vec4 angularClasts(vec2 q, float diam, float px) {
  float dEff = max(diam, 0.08);
  float fade = 1.0 - band(0.12, 0.82, px / dEff);
  if (fade <= 0.001) return vec4(0.0);
  vec3 v = voronoi2(q / dEff);
  float crevice = 1.0 - band(0.02, 0.17, v.y);
  float facet = (v.z - 0.5) * 1.05 + 0.40 * (vnoise(q / dEff * 3.1) - 0.5);
  // Per-cell faceted tilt direction
  float ang = v.z * TAU;
  vec2 tilt = vec2(cos(ang), sin(ang)) * (1.0 - crevice) * fade;
  return vec4(facet * fade, crevice * fade, tilt.x, tilt.y);
}

// Two overlapping wind fetches. Each wraps only at zero weight.
float sunlight(vec3 p,vec3 sun,float clock){
  vec2 q=(p.xz-sun.xz*p.y/sun.y)*.0105;
  // Periodic translation along wind, warped across the wind by shear.
  q=R*q;
  float a=TAU*(q.x*.68-clock-.107)+1.72*fbm3(vec2(q.y*1.31,1.2));
  vec2 eddy=vec2(cos(a),sin(a));
  float cover=.58*fbm4(eddy*.39+vec2(q.y,.46*q.y)+4.1)
             +.42*fbm3(eddy*.64+vec2(-.8*q.y,1.38*q.y)+8.7);
  return .38+.62*band(.37,.592,cover);
}

vec3 overlayFlow(vec3 color, FlowCoord fc){
    // Optional uOpen subtle flow-coordinate contour overlay
    float openAmt = band(0.2, 0.6, uOpen);
    if (openAmt > 0.001 && uDebug == 0) {
      float arcLine = 1.0 - band(0.0, 0.08, abs(fract(fc.uArc / 16.0) - 0.5));
      float strLine = 1.0 - band(0.0, 0.07, abs(fract(fc.nNorm * 5.0) - 0.5));
      float inTongue = band(0.10, 0.38, fc.bodyMask);
      vec3 ov = mix(color, vec3(0.98, 0.58, 0.14), arcLine * inTongue * 0.62 * openAmt);
      ov = mix(ov, vec3(0.18, 0.85, 0.96), strLine * inTongue * 0.45 * openAmt);
      ov = mix(ov, vec3(0.96, 0.22, 0.62), fc.shearMask * 0.50 * openAmt);
      color = ov;
    }

    return color;
}

vec3 render(vec2 pixel) {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  bool neutral = (uLightMode == 1);
  bool refMode = (uReference != 0);

  // Exact seamless 3.0s loop
  float phase = mod(uTime, 3.0) / 3.0;
  float loopAng = TAU * phase;

  // --- Camera Presets (world metres, +Y up) ---
  vec3 eye, look;
  if (camMode == 1) {
    // Close-up: perched above the left shoulder of the snout brow looking directly across
    // 3D faceted carapace megablocks, lateral shear furrow, first curved compression ridges & snout drop
    vec2 eXZ = vec2(-17., 7.);
    vec2 lXZ = vec2(15., 20.);
    eye  = vec3(eXZ.x, height(eXZ) + 12.5, eXZ.y);
    look = vec3(lXZ.x, height(lXZ) +  1.5, lXZ.y);
  } else if (camMode == 2) {
    // Reverse vantage: high up-valley looking down-flow over the entire curved rock glacier tongue & snout
    vec2 eXZ = vec2(32.0, 195.0);
    vec2 lXZ = vec2(-4.0,  -8.0);
    eye  = vec3(eXZ.x, height(eXZ) + 46.0, eXZ.y);
    look = vec3(lXZ.x, height(lXZ) +  4.0, lXZ.y);
  } else {
    // High oblique view across the toe, with the cirque filling the frame.
    vec2 eXZ = vec2(-130., -71.);
    vec2 lXZ = vec2( 7.,   47.);
    eye  = vec3(eXZ.x, max(height(eXZ) + 109., 121.), eXZ.y);
    look = vec3(lXZ.x, height(lXZ) - 3., lXZ.y);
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
  vec3 rd = normalize(fwd + 0.483 * (uv.x * right + uv.y * up));

  // --- Lighting Modes (sun raking cleanly across the open sunlit alpine valley!) ---
  int effLight = (uLightMode != 0) ? uLightMode : uLight;
  vec3 sun, sunCol, skyAmb, bounceCol;
  if (neutral) {
    sun = normalize(vec3(-0.74, 0.46, -0.49));
    sunCol = vec3(1.58);
    skyAmb = vec3(0.32);
    bounceCol = vec3(0.22);
  } else if (effLight == 2) {
    // Grazing low afternoon alpine sun raking sharply across every compression ridge crest!
    sun = normalize(vec3(0.28, 0.32, -0.94));
    sunCol = vec3(2.48, 1.62, 0.92);
    skyAmb = vec3(0.32, 0.411, 0.56);
    bounceCol = vec3(0.19, 0.17, 0.14);
  } else if (effLight == 3) {
    // Backlit cirque rim light glowing over the distant alpine peaks
    sun = normalize(vec3(-0.18, 0.51, 0.90));
    sunCol = vec3(2.26, 1.72, 1.18);
    skyAmb = vec3(0.31, 0.393, 0.56);
    bounceCol = vec3(0.18, 0.18, 0.17);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(-0.34, 0.85, -0.40));
    sunCol = vec3(1.88, 1.84, 1.76);
    skyAmb = vec3(0.22, 0.34, 0.56);
    bounceCol = vec3(0.19, 0.19, 0.18);
  } else {
    // Hero crisp golden-afternoon alpine light raking sharply across every compression ridge & lobate snout
    sun = normalize(vec3(.82, .52, -.83));
    sunCol = vec3(2.6, 2.26, 1.91);
    skyAmb = vec3(0.319, 0.421, 0.575);
    bounceCol = vec3(0.18, 0.16, 0.14);
  }

  // --- Primary Terrain Raymarch ---
  float t = 0.0, lo = 0.0, approach=FAR;
  bool hit = false;
  int steps = 0;
  float ceiling = 620.0;
  if (eye.y > ceiling) {
    t = (rd.y < 0.0) ? (eye.y - ceiling) / -rd.y : FAR + 1.0;
  }

  int maxSteps = refMode ? 960 : 480;
  float stepMul = refMode ? 0.52 : 0.90;
  for (int i = 0; i < 960; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if(gap<5.) approach=min(approach,lo);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt = max(0.02, t * (refMode ? 0.0012 : 0.0022));
    float bound = gap / (0.18 + max(0.0, -rd.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(rd.xz));
    t += max(minSt, min(bound * stepMul, FAR * 0.014));
  }

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * rd;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
  }

  // --- 3D Faceted Surface Blocks DDA Pass (procedural instancing analog, clamped by terrain hit) ---
  float blkT;
  vec3 blkN;
  BlockInfo blkInfo;
  bool blkHit = false;
  float blkMaxRange = refMode ? 415.0 : 325.0;
  int blkMaxCells = refMode ? 52 : 38;
  if(uDebug!=1 && approach<blkMaxRange){
    float start=max(0.,approach-3.);
    blkHit=traceRockBlocks(eye+rd*start,rd,(hit?t:FAR)-start,blkMaxCells,blkMaxRange-start,blkT,blkN,blkInfo);
    blkT+=start;
  }


  vec3 color = skyColor(rd, sun, loopAng, neutral, neutral ? 0.25 : 1.0);

  if (blkHit) {
    vec3 p = eye + blkT * rd;
    vec2 q = p.xz;
    float footprint = max(0.0005, blkT / max(1.0, uResolution.y));

    vec2 face=vec2(dot(p,vec3(.73,.52,.45)),dot(p,vec3(-.31,.92,-.34)));
    float mica=fbm4((face+.52*p.zy)*vec2(12.,18.)+blkInfo.seed);
    float crack=abs(fbm3(vec2(p.z+.31*p.y,p.x-.53*p.y)*vec2(3.,6.)+blkInfo.seed+.27*mica)-.52);
    float fissile=fbm3(vec2(dot(p,vec3(1.,.27,.5)),p.y-.4*p.x+.26*p.z)*vec2(5.,38.)+mica);
    float joint=abs(fract(dot(p,vec3(.9,3.5,-1.6))+.43*fbm3(face*4.)+blkInfo.seed)-.5);
    float grain = fbm3(p.xz * 2.4 + p.y * 2.1 + blkInfo.seed);
    float vein = 1.0 - abs(2.0 * vnoise(p.xz * 4.8 - p.y * 3.4 + blkInfo.seed) - 1.0);
    // Match rock glacier gneiss carapace & dark alpine moraine palette (zero bright white cubes!)
    vec3 moraineRock = mix(vec3(0.115, 0.125, 0.145), vec3(0.24, 0.24, 0.245), grain);
    vec3 weathRock   = mix(vec3(0.125, 0.110, 0.100), vec3(0.27, 0.20, 0.145), grain);
    vec3 alb = mix(moraineRock, weathRock, sat(blkInfo.onBody * 0.85 + blkInfo.lichen * 0.35));
    float topFace = band(0.32, 0.76, blkN.y);
    vec3 lichenCol = mix(vec3(0.26, 0.22, 0.115), vec3(0.21, 0.23, 0.125), fract(blkInfo.seed * 0.43));
    alb = mix(alb, lichenCol, topFace * blkInfo.lichen * band(0.38, 0.78, grain) * 0.58);
    alb *= (.78+.65*fract(blkInfo.seed*3.8))*(.78+.39*vein);

    alb*=mix(1.,.51+.49*band(.0,.046,crack),1.-band(.016,.086,footprint));
    alb*=mix(1.,.25+.83*mica+.62*fissile+.21*(1.-band(.015,.079,joint)),1.-band(.025,.21,footprint));
    // Strong basal talus-contact ambient occlusion where boulder meets terrain surface
    float baseAO = 0.37 + 0.63 * band(-.03, .52 * blkInfo.radius, p.y-height(q));

    float fFade = 1.0 - band(0.06, 0.44, footprint / 0.18);
    vec3 N = normalize(blkN + fFade * 1.16 * vec3(
      fbm3(p.xz * 6.5 + blkInfo.seed) - 0.5,
      0.0,
      fbm3(p.xz * 6.5 + 7.3 + blkInfo.seed) - 0.5
    ));

    float vis = 1.0;
    float reach = 0.22;
    vec3 sOrig = p + N * 0.06;
    for (int i = 0; i < 40; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.0 * g / reach);
      if (vis < 0.005 || reach > 220.0) break;
      reach += clamp(g * 0.55, 0.12 + 0.05 * reach, 1.6 + 0.20 * reach);
    }
    vis = sat(vis);
    BlockInfo castBlock; float castT; vec3 castN;
    if(length(p-eye)<blkMaxRange && vis>.01 && traceRockBlocks(p+N*.033,sun,4.,6,4.,castT,castN,castBlock))vis*=.16;
    float cShad = sunlight(p,sun,phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 halfV = normalize(sun - rd);
    float spec = pow(max(dot(N, halfV), 0.0), 32.0) * vis * nd * 0.18 * baseAO;

    vec3 surfAlb = neutral ? vec3(dot(alb, vec3(0.2126, 0.7152, 0.0722))) : alb;
    vec3 illum = skyAmb * (0.44 + 0.56 * N.y) * baseAO
               + bounceCol * (0.50 - 0.50 * N.y) * baseAO
               + sunCol * nd * vis * cShad * (0.65 + 0.35 * baseAO);
    color = surfAlb * illum + sunCol * spec * cShad;

    if(uOpen>.2 && uDebug==0) color=overlayFlow(color,evalFlowCoord(q));
    float haze = 1.0 - exp(-blkT / HAZE*(.38+3.66*band(190.,500.,blkT)));
    vec3 fogCol = mix(skyColor(vec3(rd.x, 0.04, rd.z), sun, loopAng, neutral, 0.65),
                      neutral ? vec3(0.58) : vec3(0.50, 0.61, 0.76), 0.28);
    color = mix(color, fogCol, haze);

    if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      float sNorm = sat((blkInfo.diam - 0.2) / 2.2);
      vec3 szCol = mix(vec3(0.95, 0.75, 0.12), vec3(0.98, 0.18, 0.14), sNorm);
      color = mix(szCol, vec3(1.0), 0.24) * shade;
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    TerrainSample ts = evalTerrainFull(q);
    FlowCoord fc = ts.fc;
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float eps = max(0.026, footprint * (refMode ? 0.52 : 0.82));

    float hx = height(q + vec2(eps, 0.0)) - height(q - vec2(eps, 0.0));
    float hz = height(q + vec2(0.0, eps)) - height(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    // Shelter from opposing slopes at clast and ridge scales
    vec2 d=vec2(max(.28,footprint*1.45),0.);
    float pocket=(height(q+d)+height(q-d)+height(q+d.yx)+height(q-d.yx)-4.*p.y)/d.x;
    vec2 e=vec2(3.2,1.6);
    float hollow=(height(q+e)+height(q-e)+height(q+vec2(-e.y,e.x))+height(q+vec2(e.y,-e.x))-4.*p.y)/3.58;
    float shelter=(1.-.61*band(-.19,1.7,pocket))*(1.-.34*band(-.1,1.36,hollow));
    float valleyShade=band(.5,.92,N.y)*(.86+.14*band(.15,.75,fbm3(q*.1)));
    float nBroad = fbm4(q * 0.015);
    float nMed   = fbm3(q * 0.078);

    // --- Distinct Bare High-Alpine Rock Materials ---
    // 1. Cirque Bedrock & Moraine Scree (rich dark charcoal-indigo granodiorite + warm iron-oxide gneiss bands)
    float strata = ridge(vec2(q.x * 0.018 + p.y * 0.014, p.y * 0.036 + 1.5 * nBroad));
    float ironBand = band(0.48, 0.82, fbm3(q * 0.014 + vec2(-3.2, 4.7)));
    vec3 bedrock = mix(vec3(0.058, 0.071, 0.087), vec3(0.24, 0.243, 0.26), 0.35 * nBroad + 0.40 * strata+.25*ridge(vec2(p.y*.164+.053*p.z,p.x*.08+p.z*.062)+nMed*.38));
    bedrock = mix(bedrock, vec3(0.23, 0.165, 0.115), ironBand * 0.44);
    // Warm sunlit ochre-slate outwash cobble streaks on the proglacial valley floor
    float floorZone = 1.0 - band(18.0, 75.0, p.y);
    bedrock = mix(bedrock, vec3(.172,.147,.078), floorZone*band(.44,.62,nBroad+.27*(nMed-.5))*band(.84,.98,N.y));

    // 2. Rock Glacier Weathered Megablock Carapace (warm iron-oxide gneiss + olive-gold alpine lichen patina)
    vec3 caraDark = vec3(0.135, 0.125, 0.12);
    vec3 caraRust = vec3(0.27, 0.203, 0.153);
    vec3 caraLich = vec3(0.215, 0.206, 0.14);
    vec3 carapace = mix(caraDark, caraRust, band(0.24, 0.76, nMed));
    carapace = mix(carapace, caraLich, band(0.40, 0.78, fbm3(q * 0.11 + 4.1)) * band(0.52, 0.92, N.y) * 0.52);
    // Darker shaded fine-gravel crevices in deep compression furrows
    float furrowDark = band(0.,.78,-fc.ridgeWave) * fc.bodyMask;
    carapace *= 1.0 - 0.34 * furrowDark;

    // 3. Lateral Shear Margins (crushed blue-gray aligned granite slabs)
    vec3 shearRock = mix(vec3(0.17, 0.18, 0.205), vec3(0.31, 0.285, 0.25), nMed);
    carapace = mix(carapace, shearRock, fc.shearMask * 0.65);

    // 4. Steep Lobate Snout Apron (distinct freshly raveled cool granite-gray/buff talus, damp toe seepage)
    vec3 snoutFresh = mix(vec3(0.14, 0.136, 0.128), vec3(0.278, 0.25, 0.221), nMed);
    snoutFresh *= 0.78 + 0.30 * (1.0 - ts.snoutChutes);
    float toeDamp = (1.0 - band(0.5, 6.2, fc.sFront)) * fc.snoutFace;
    snoutFresh *= 1.0 - 0.28 * toeDamp;

    vec3 albedo = mix(bedrock, carapace, band(0.01, 0.78, fc.bodyMask + 0.16 * (nMed - 0.5)));
    albedo = mix(albedo, snoutFresh, band(0.05, 0.85, fc.snoutFace) * (0.52 + 0.32 * nMed));

    float runnel=q.y+56.+.35*q.x+4.*sin(.123*q.x)+6.*(fbm3(q*.026)-.5);
    albedo*=1.-.47*band(-30.,17.,q.x)*(1.-band(.8,3.7,abs(runnel)+1.4*(nMed-.5)));
    // Size-sorted multi-scale angular Voronoi clast mosaic & faceted normal tilt!
    vec4 cl1 = angularClasts(q+vec2(.14,-.23)*p.y+.13*fbm3(q*2.), .25, footprint);
    vec4 cl2 = angularClasts(R*q + 5.7, .092, footprint);
    float clStrength = mix(0.33, 1.0, max(fc.bodyMask, fc.snoutFace));
    albedo *= 0.88 + (0.47 * cl1.x + 0.13 * cl2.x) * clStrength;
    albedo *= 1.0 - 0.19 * max(cl1.y, 0.62 * cl2.y) * clStrength * (1.0 - 0.65 * ts.snowMask);

    // Crisp perennial alpine snow patches in deep arcuate furrows & high cirque benches
    vec3 snowCol = vec3(.67,.735,.82);
    float snowFlat = band(.25,.69,ts.snowMask+.49*(fbm3(q*.85)-.5)) * mix(band(0.60, 0.84, N.y), band(0.45, 0.76, N.y), fc.bodyMask);
    albedo = mix(albedo, snowCol, snowFlat);

    // Combine faceted angular clast tilt + fine rock fracture micro-normals (calm on proglacial valley floor)
    float bScale = .105;
    float bFade = 1.0 - band(0.17, 1.14, footprint / bScale);
    vec2 clTilt = (0.83 * cl1.zw + 0.18 * cl2.zw) * (1.0 - snowFlat) * clStrength;
    if (bFade > 0.001) {
      vec2 bp = (R*q+vec2(.36,-.46)*p.y) / bScale;
      float bx = vnoise(bp + vec2(0.14, 0.0)) - vnoise(bp - vec2(0.14, 0.0));
      float bz = vnoise(bp + vec2(0.0, 0.14)) - vnoise(bp - vec2(0.0, 0.14));
      float bAmp = mix(0.67, 0.08, snowFlat) * mix(0.55, 1.0, max(fc.bodyMask, fc.snoutFace)) * bFade;
      N = normalize(N + vec3(bx * bAmp + clTilt.x, 0.0, bz * bAmp + clTilt.y));
    }

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.28;
    vec3 sOrig = p + N * 0.09;
    for (int i = 0; i < 52; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.5 * g / reach);
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.52, 0.14 + 0.045 * reach, 1.8 + 0.20 * reach);
    }
    vis = sat(vis);

    BlockInfo castBlock; float castT; vec3 castN;
    if(length(p-eye)<blkMaxRange && vis>.01 && traceRockBlocks(p+N*.033,sun,4.,6,4.,castT,castN,castBlock))vis*=.16;
    float cShad = sunlight(p,sun,phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 halfV = normalize(sun - rd);
    float specPow = mix(24.0, 48.0, snowFlat);
    float specGain = mix(0.048, 0.137, snowFlat);
    float spec = pow(max(dot(N, halfV), 0.0), specPow) * vis * nd * specGain * cShad;

    vec3 surfAlb = neutral ? vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))) : albedo;
    vec3 illum = skyAmb * (.41 + .48*N.y+.22*valleyShade)
               + bounceCol * (0.50 - 0.50 * N.y)
               + sunCol * nd * vis * cShad;
    color = surfAlb * illum * mix(1.,shelter,(1.-snowFlat*.76)*(.15+.81*fc.bodyMask)) + sunCol * spec;

    color=overlayFlow(color,fc);
    float haze = 1.0 - exp(-t / HAZE*(.38+3.66*band(190.,500.,t)));
    vec3 fogCol = mix(skyColor(vec3(rd.x, 0.04, rd.z), sun, loopAng, neutral, 0.65),
                      neutral ? vec3(0.58) : vec3(0.50, 0.61, 0.76), 0.28);
    color = mix(color, fogCol, haze);

    // --- Diagnostics ---
    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * sat(dot(N, sun) * 0.75 + 0.25);
      float inTongue = band(0.06, 0.30, fc.bodyMask);
      float arcLine = 1.0 - band(0.0, 0.09, abs(fract(fc.uArc / 16.0) - 0.5));
      float strLine = 1.0 - band(0.0, 0.08, abs(fract(fc.nNorm * 4.0) - 0.5));
      float sNorm = sat(fc.s / 230.0);

      vec3 outsideCol = vec3(0.24, 0.27, 0.33);
      vec3 flowBase = mix(vec3(0.92, 0.38, 0.10), vec3(0.14, 0.62, 0.78), sNorm);
      flowBase = mix(flowBase, vec3(0.22, 0.95, 1.00), strLine * 0.62);
      flowBase = mix(flowBase, vec3(1.00, 0.88, 0.25), arcLine * 0.72);
      flowBase = mix(flowBase, vec3(0.96, 0.16, 0.68), fc.shearMask * 0.85);
      flowBase = mix(flowBase, vec3(1.00, 0.94, 0.52), fc.snoutFace * 0.75);

      color = mix(outsideCol, flowBase, inTongue) * shade;
    } else if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      float dNorm = sat((fc.blockDiam - 0.18) / 2.1);
      vec3 szCol = mix(vec3(0.16, 0.46, 0.88), vec3(0.28, 0.78, 0.38), band(0.0, 0.45, dNorm));
      szCol = mix(szCol, vec3(0.94, 0.68, 0.16), band(0.35, 0.78, dNorm));
      szCol = mix(szCol, vec3(0.90, 0.22, 0.14), band(0.68, 1.0, dNorm));
      if (snowFlat > 0.45) szCol = vec3(0.80, 0.90, 0.98);
      float distRing = 1.0 - band(0.0, 0.04, abs(fract(t / 40.0) - 0.5));
      szCol = mix(szCol, vec3(0.96), distRing * 0.28);
      color = szCol * shade;
    }
  } else if (uDebug == 1) {
    color = vec3(0.14, 0.18, 0.26);
  } else if (uDebug == 2) {
    color = vec3(0.10, 0.14, 0.20);
  }

  if(uDebug==0 && rd.y<-.001){
    float waterT=(lake-eye.y)/rd.y;
    if(waterT>0. && waterT<(blkHit?blkT:t)){
      vec3 w=eye+waterT*rd;
      if(basin(w.xz)<1.02){
        float depth=max(0.,lake-height(w.xz));
        // Short wind waves grouped into patches by shoreline shelter
        vec2 fetch=R*w.xz;
        float gust=band(.24,.73,fbm3(fetch*.23+2.));
        float warp=fbm3(fetch*vec2(.83,.29));
        float wave=gust*sin(4.8*fetch.x+loopAng*3.+11.*warp+2.*sin(.73*fetch.y-loopAng));
        vec3 base=mix(vec3(.095,.106,.094),vec3(.018,.052,.063),band(0.,1.45,depth));
        float crossWave=(.85-.65*gust)*sin(6.2*fetch.x-2.6*fetch.y+loopAng*4.+12.*fbm3(fetch*.67));
        vec3 wn=normalize(vec3(.042*crossWave,1.,.052*wave));
        vec3 reflected=reflect(rd,wn);
        float lit=1.,sky=1.;
        for(int k=0;k<25;k++){
          float dist=1.4*exp(.188*float(k));
          vec3 a=w+sun*dist,b=w+reflected*dist;
          lit=min(lit,sat(12.*(a.y-height(a.xz))/dist));
          sky=min(sky,sat(7.*(b.y-height(b.xz))/dist));
        }
        float fr=.064+.014*wave+.018*crossWave+.86*pow(sat(1.+dot(rd,wn)),5.);
        color=mix(base*(.5+lit*.99*sunlight(w,sun,phase)),mix(vec3(.062,.086,.109),vec3(.38,.47,.63),sky),fr)+vec3(.009,.015,.024);
      }
    }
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
  vec3 c=vec3(0);
  for(int i=0;i<2;i++){
    c+=render(gl_FragCoord.xy+vec2(.244,-.202)*(i==0?-1.:1.));
  }
  fragColor=vec4(c*.5,1.);
}
