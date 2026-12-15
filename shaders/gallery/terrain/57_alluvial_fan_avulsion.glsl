#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-57-alluvial-fan-avulsion
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Voronoi clast cells adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Arid piedmont alluvial fan with apex-fed distributary hierarchy, multi-generation avulsion lobes,
// eroded scalloped inset terrace risers, downstream boulder-to-cobble-to-silt grain-size sorting,
// dark manganese desert pavement mosaic on ancient abandoned terraces vs fresh unvarnished braided
// gravel wash, and moisture-clumped rooted arid scrub. World coordinates in metres; +Y up.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = arid baseflow trickle; > 0.5 = desert monsoon flash-flood surge
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero up-fan vista, 1 = Close-up on avulsion node & inset terrace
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
// Smooth-crested geological ridging (avoids sharp pinched abs() mountain spikes!)
float ridge(vec2 p) {
  float x = 2.0 * fbm(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.09);
}
float ridge3(vec2 p) {
  float x = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.07);
}

// Voronoi clast cells for boulder/cobble/pebble downstream sorting (adapted from Inigo Quilez, MIT)
// Integer mixing keeps fine gravel from quantising at large metre offsets.
float grainKey(vec2 cell){
  uvec2 k=uvec2(ivec2(cell));
  uint n=(k.x*1597334677u)^(k.y*3812015801u);
  n=(n^(n>>16))*2246822519u;
  n=(n^(n>>13))*3266489917u;
  return float(n^(n>>16))/4294967296.;
}
vec2 pavement(vec2 q){
  return R2*q/.159+1.47*vec2(vnoise(q*1.52),vnoise(q*1.33+35.));
}
vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8.0, c = 9.0, k = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      float h = grainKey(id);
      vec2 v = id + 0.14 + 0.72 * vec2(h, grainKey(id + 37.0)) - p;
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

// Rotated fracture faces and truncated tops. Offset, strike and size are independent.
vec3 fragments(vec2 p) {
  vec2 base=floor(p);
  vec3 result=vec3(0.);
  for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
    vec2 id=base+vec2(i,j);
    vec2 d=p-id-.5-.94*(hash2(id+98.2)-.5);
    vec2 h=hash2(id+22.71);
    float size=.11+.41*h.x;
    if(dot(d,d)>size*size*1.55)continue;
    vec2 axis=normalize(hash2(id-37.)-vec2(.50001,.49991));
    vec2 a=vec2(dot(d,axis),dot(d,vec2(axis.y,-axis.x)));
    float edge=max(max(abs(a.x),abs(a.y)*(1.+h.y)),abs(a.x*.69+a.y*.84));
    edge=mix(edge,length(a*vec2(1.,1.+h.y)),.23+.4*h.x);
    float z=min(1.38*(size-edge),size*(.43+.36*h.y)+(.25-.47*h.x)*a.x-.17*a.y-.24*edge);
    if(z>result.x)result=vec3(z,hash(id+56.),h.y);
  }
  return result;
}
// --- Fan Polar Coordinates & C1-Continuous Apex-Fed Avulsion Hierarchy ---
const vec2 APEX = vec2(0.0, 235.0);

struct FanInfo {
  float r;          // radial distance down-fan from canyon apex (m)
  float theta;      // fan azimuth in radians (0 = due south, + = east/right, - = west/left)
  float stage; float activeD;    // distance to nearest active Gen-0 distributary channel (m)
  float recentD;    // distance to nearest recently abandoned Gen-1 paleochannel (m)
  float oldD;       // distance to nearest ancient Gen-2 relict rill (m)
  float age;        // 0.0 = active fresh lobe, 0.5 = intermediate Gen-1 terrace, 1.0 = ancient Q2 varnished terrace
  float riserMask;  // 0..1 eroded inset terrace riser scarp mask
  float avulNode;   // 0..1 proximity to major avulsion bifurcation nodes
  float grainSize;  // 1.0 = coarse proximal boulders -> 0.0 = fine distal sand/silt
  float flowMask;   // 0..1 active wet thalweg / sheetwash channel floor
  float mtnMask;    // 0..1 mountain front bedrock behind fault line
};

// Every distributary branch bifurcates smoothly (C1-continuous) from its parent stem.
FanInfo queryFan(vec2 q) {
  FanInfo f;
  vec2 rel = q - APEX;
  float down=-rel.y;
  f.r=length(vec2(rel.x,max(0.,down)));
  f.theta=atan(rel.x,max(1.,down));
  float x=rel.x;
  float r=f.r;
  float bend=10.*sin(min(0.,down)*.039);
  float w=14.*(fbm3(q*.034)-.5)+5.*(fbm3(q*.19)-.5)+1.3*(fbm3(q*.51)-.5);
  float stem=-.135*r+7.*sin(r*.052)+bend;
  float mainD=x-stem+w;
  float east=mainD+band(79.,132.,r)*(.65*stem-.32*max(0.,r-94.)+7.*sin(r*.082));
  float west=mainD+band(130.,175.,r)*(stem+.14*r+.49*max(0.,r-153.)-4.*sin(.071*r));
  f.activeD=min(abs(mainD),min(abs(east)+max(0.,79.-r),abs(west)+max(0.,130.-r)));
  // Split around long gravel islands and reunite in the next pool.
  float loopA=mainD-12.*band(100.,131.,r)*(1.-band(134.,158.,r));
  float loopB=east+10.*band(146.,180.,r)*(1.-band(183.,214.,r));
  float loopC=mainD+16.*band(166.,197.,r)*(1.-band(204.,246.,r));
  float thread=min(abs(loopA)+1.4,min(abs(loopB)+1.72+max(0.,145.-r),abs(loopC)+1.18));

  f.activeD=min(f.activeD,thread);
  float lost=x+.40*r+11.*sin(.046*r+1.)+w;
  float rec=x-.54*max(0.,r-55.)+w+6.*sin(r*.066);
  f.recentD=min(abs(rec),abs(rec-.21*max(r-142.,0.)+w));
  f.oldD=min(abs(x+.68*r+w),abs(x-.71*r+w));
  f.oldD=min(f.oldD,min(abs(lost),abs(lost+.29*max(r-135.,0.)+7.*sin(r*.065)))+max(0.,71.-r));

  // Eroded, naturally scalloped inset terrace boundaries with multi-scale lateral rill nicks (no smooth painted ribbons!)
  float scallop1 = 34.5 * (fbm(q * 0.022) - 0.5) + 11.4 * (fbm3(q * 0.058) - 0.5) + 2.2 * (ridge3(q * 0.115) - 0.5);
  float scallop2 = 28.0 * (fbm(q * 0.020 + 9.1) - 0.5) + 4.2 * (fbm3(q * 0.054 - 4.3) - 0.5) + 2.0 * (ridge3(q * 0.108 + 2.7) - 0.5);

  float activeCorridorW = mix(12., 29., band(36.0, 275.0, f.r)) + scallop1 * band(22.0, 68.0, f.r);
  activeCorridorW=max(activeCorridorW,7.);
  float inActive = 1.0 - band(activeCorridorW * 0.65, activeCorridorW * 1.13, f.activeD);

  float recentCorridorW = mix(10., 29., band(64.0, 275.0, f.r)) + scallop2 * band(55.0, 95.0, f.r);
  recentCorridorW=max(recentCorridorW,5.);
  float inRecent = (1.0 - band(recentCorridorW * 0.78, recentCorridorW * 1.05, f.recentD)) *
                   band(58.0, 82.0, f.r);

  float baseAge = 1.0;
  baseAge = mix(baseAge, 0.5, inRecent);
  baseAge = mix(baseAge, 0.0, inActive);
  float fanDomain = 1.0 - band(320.0, 405.0, f.r);
  f.age = mix(0.22, baseAge, fanDomain);

  // Crisp eroded erosional terrace risers along lobe contacts
  float rAct = band(activeCorridorW * 0.76, activeCorridorW * 0.92, f.activeD) *
               (1.0 - band(activeCorridorW * 0.92, activeCorridorW * 1.09, f.activeD));
  float rRec = band(recentCorridorW * 0.75, recentCorridorW * 0.92, f.recentD) *
               (1.0 - band(recentCorridorW * 0.92, recentCorridorW * 1.09, f.recentD)) *
               band(62.0, 82.0, f.r) * (1.0 - inActive);
  f.riserMask = sat((rAct * 4.2 + rRec * 3.6) * fanDomain);

  // Highlight the abandoned junction and both active splits along the stem.
  f.avulNode=1.-band(4.,13.,length(vec2(mainD,min(abs(r-50.),min(abs(r-101.),abs(r-158.))))));
  // Downstream grain-size sorting index: 1.0 = proximal boulders -> 0.0 = distal fine sand/silt
  f.grainSize = 1.0 - band(20.0, 315.0, f.r);

  float width=(4.26+step(.5,uOpen)*3.)*(.28+fbm3(q*.072)*1.34);
  width*=mix(1.,mix(.51,.76,step(.5,uOpen)),band(125.,183.,r)*band(.1,2.,abs(mainD)-f.activeD));
  width+=2.1*(fbm3(q*.68)-.5);
  width=max(1.62,width);
  f.flowMask=(1.-band(width-.47,width+.31,f.activeD))*(1.-band(295.,360.,r));

  f.mtnMask=band(235.,290.,q.y);
  return f;
}

// --- Piedmont Alluvial Fan & Fault-Faceted Arid Mountain Heightfield ---
float fanHeightEx(vec2 q, out FanInfo f) {
  f = queryFan(q);

  // 1) Concave-upward radial alluvial fan cone sloping from apex (y~38m) down to playa (y~0m)
  float cone=38.*exp(-length(vec2(q.x*band(0.,36.,235.-q.y),max(235.-q.y,0.)))/196.)+.065*max(q.y-235.,0.);

  float terraceLift=(1.65*band(.02,.54,f.age)+2.5*band(.48,1.,f.age))*(1.-band(210.,390.,f.r));
  vec2 radial=vec2(q.x*145./(125.+f.r),f.r*.24);
  float scour=fbm(radial*.44+2.2*fbm3(q*.046));
  float riserFlute=(scour-.56)*(.58+f.age*.99)*band(15.,80.,f.r)+f.riserMask*(fbm3(q*.44)-.65)*1.05;
  float activeCut=-1.05*exp(-sq(f.activeD/8.));
  float braidBars=1.05*band(2.,9.,f.activeD)*(fbm3(vec2(f.r*.063,radial.x*.31+1.4*fbm3(q*.054)))-.42)*band(15.,100.,f.r);
  float levee=.73*scour*exp(-sq((f.activeD-8.)/3.));

  // Clearly carved, perched, dry-silted abandoned paleochannels on Gen-1 lobe & beheaded relict rills on Gen-2 terraces!
  float recCut = -1.75 * exp(-sq(f.recentD / 6.4)) * band(60.0, 92.0, f.r) * (1.0 - band(265.0, 355.0, f.r))
                 + 0.45 * exp(-sq((f.recentD - 8.2) / 3.8)) * band(65.0, 105.0, f.r) * (1.0 - band(245.0, 330.0, f.r));
  float oldCut = -1.75 * exp(-sq(f.oldD / 7.8)) * band(42.0, 115.0, f.r) * (1.0 - band(270.0, 360.0, f.r));

  // 4) Downstream clast-size physical relief: angular boulders near apex & levees -> medial cobble bars
  float clastRelief = 0.0;
  if (f.r < 282.0 && f.mtnMask < 0.85) {
    float cluster = band(0.36, 0.74, fbm3(q * 0.052 + vec2(2.3, -1.9)));
    float prox = 1.0 - band(40.0, 285.0, f.r);
    vec3 bc=fragments(R2*q/2.51);
    float focus=.32+.68*exp(-sq((f.activeD-9.)/14.));
    float armor=band(.24,.66,fbm3(q*.22+4.));
    vec3 cc=fragments(q/.69);
    clastRelief=prox*focus*cluster*bc.x*2.18
       +cc.x*armor*(.29+.34*prox+.16*f.riserMask);
    clastRelief+=.012*(.21+.66*armor)*band(.045,.49,cells(pavement(q)).y)*(1.-band(.01,.07,clastRelief));
    clastRelief*=1.-band(218.,282.,f.r);
  }

  float fanTex = 1.22 * (fbm(q * 0.068) - 0.5) * (1.0 - band(280.0, 395.0, f.r))
               + 0.35 * (fbm3(q * 0.25) - 0.5);

  float stage=cone-.96+step(.5,uOpen)*.72;
  f.stage=stage;
  float dry=cone+terraceLift+riserFlute+activeCut+braidBars+levee+recCut+oldCut+clastRelief+fanTex;
  float rim=band(2.,10.,f.activeD);
  float gravel=max(stage+.045,dry)+clastRelief*.45;
  float hFan=mix(mix(stage+.08+.28*fbm3(q*.72)+clastRelief,gravel,rim),stage,f.flowMask);
  hFan+=max(0.,clastRelief-.24)*f.flowMask;

  // 5) Connected, broad-shouldered fault-block desert mountain massif & rocky feeder canyon throat (z > 215 m)
  //    Broad continuous massif spine + smooth-crested spurs (zero isolated pinched spike peaks!)
  float mtnH = 0.0;
  if(q.y>115.){
    float z=q.y-235.;
    vec2 b=q+16.*(vec2(fbm3(q*.019),fbm3(q*.017+7.))-.5);
    float wall=fbm3(vec2(q.y*.061,q.x*.024)+3.3);
    float d=abs(q.x+10.*sin(z*.039))+band(9.,35.,abs(q.x))*(wall-.5)*21.;
    float front=z+min(86.,abs(q.x)*.45)+71.*(fbm3(b*.013)-.48);
    float spur=fbm(vec2(b.x*.042+b.y*.018,b.y*.012));
    float throat=(d-10.)*(q.x>0.?.89:1.16);
    throat+=band(0.,10.,throat)*(4.*(wall-.5)+6.*(fbm3(q*.16)-.5));
    float slope=min((front+61.*(spur-.5))*.68,throat);
    float foot=min((front+33.)*.33,(d-8.)*.48);
    slope=max(slope,foot+band(11.,37.,d)*(spur-.54)*18.);
    slope+=band(3.,24.,slope)*9.*(fbm3(q*.087)-.55);
    float cuts=abs(fbm(b*vec2(.038,.014))-.48);
    float block=43.+91.*(fbm(b*.008)-.38)+34.*(fbm(b*.036)-.5);
    float bench=band(35.,79.,q.x)*(1.-band(133.,206.,q.x))*band(-35.,52.,z)*(1.-band(89.,182.,z));
    block=mix(block,69.+7.*fbm(b*.029)-.13*q.x,bench);
    slope+=bench*31.*band(8.,26.,slope);
    cuts*=1.-.89*bench;
    float hills=min(slope,block)+band(0.,35.,slope)*(35.*cuts+5.*(fbm3(q*.19)-.5));
    mtnH=max(0.,hills+band(2.,25.,slope)*1.85*(fbm3(q*.59)-.5))+band(130.,430.,z)*(20.+82.*fbm(b*.005));
    mtnH*=band(115.,151.,q.y);
    f.mtnMask=band(0.,6.,mtnH);
  }else f.mtnMask=0.;

  float southMassif = 0.5 + 0.5 * fbm(q * 0.0025 + vec2(5.2, -3.1));
  float southRange=band(295.,680.,-q.y+93.*(fbm(q*.006)-.5))*
    (47.*southMassif+82.*ridge(q*.004+5.)+36.*fbm(q*.021)+76.*exp(-sq((q.x+197.)/146.)));
  southRange+=band(670.,1050.,-q.y)*(72.+97.*fbm(q*.006));

  f.mtnMask=max(f.mtnMask,band(0.,9.,southRange));return mix(hFan,0.,band(315.,440.,f.r))+mtnH+southRange;
}

float heightOnly(vec2 q) {
  FanInfo f;
  return fanHeightEx(q, f);
}

// --- Deterministic Rooted Arid Scrub Vegetation (Creosote Bush & Desert Wash Rabbitbrush) ---
// Returns nearest shrub root proximity (exact density parity with traceVegCell for ground-contact AO!)
float shrubGroundContactAO(vec2 q, FanInfo f) {
  const float CELL = 3.15;
  vec2 cid = floor(q / CELL);
  vec2 rnd = hash2(cid + vec2(31.7, 14.3));
  vec2 rootXZ = (cid + 0.09 + 0.82 * rnd) * CELL;
  float d = length(q - rootXZ);
  if (d > 1.75) return 1.0;
  float spawnRnd = hash(cid * 1.43 + 5.7);
  float patchiness = (.71*fbm3(rootXZ * 0.048 + vec2(4.1, -2.7))+.29*fbm3(rootXZ*.17));
  bool isWashBank = (f.activeD > 5.4+step(.5,uOpen)*4. && f.activeD < 16.5 && f.age < 0.25);
  // Real-world avulsion ecological signature: shrubs colonize directly inside dry abandoned Gen-1 paleochannels,
  // whereas active hydraulic scour keeps the active Gen-0 thalweg bare!
  bool isAbandChan = (f.recentD < 7.2 && f.age >= 0.25 && f.age < 0.72 && f.r > 72.0);
  bool isMidTerrace = (f.age >= 0.25 && f.age < 0.72);
  float density = isWashBank ? (0.96 * band(0.43, 0.63, patchiness))
                             : (isAbandChan ? (0.94 * band(0.38, 0.61, patchiness))
                             : (isMidTerrace ? (0.24 * band(0.44, 0.67, patchiness)) : 0.038*band(.44,.67,patchiness)));
  if (spawnRnd > density || f.activeD < 4.85+step(.5,uOpen)*4. || f.flowMask > 0.01 || f.riserMask > 0.40) return 1.0;
  return 0.32 + 0.68 * band(0.21, 1.16, d);
}

struct VegHit {
  float t;
  vec3 N;
  vec3 albedo;
  float species; // 0 = dry olive-bronze creosote on Q1/margins, 1 = desert sage/rabbitbrush along active wash banks
  float age;
};

bool traceVegCell(vec3 ro, vec3 rd, vec2 cellId, float cellSz, inout VegHit vh) {
  vec2 rnd = hash2(cellId + vec2(31.7, 14.3));
  float spawnRnd = hash(cellId * 1.43 + 5.7);
  vec2 rootXZ = (cellId + 0.09 + 0.82 * rnd) * cellSz;

  vec2 toCol = rootXZ - ro.xz;
  float proj = dot(toCol, rd.xz) / max(dot(rd.xz, rd.xz), 1e-5);
  if (proj < -3.0 || proj > vh.t + 3.0) return false;
  vec2 perp = toCol - rd.xz * proj;
  if (dot(perp, perp) > 10.0) return false;

  FanInfo f;
  float ry = fanHeightEx(rootXZ, f);
  if (f.mtnMask > 0.22 || f.r < 36.0 || f.r > 320.0 || f.activeD < 4.85+step(.5,uOpen)*4. || f.flowMask > 0.01 || f.riserMask > 0.40) return false;

  float patchiness = (.71*fbm3(rootXZ * 0.048 + vec2(4.1, -2.7))+.29*fbm3(rootXZ*.17));
  bool isWashBank = (f.activeD > 5.4+step(.5,uOpen)*4. && f.activeD < 16.5 && f.age < 0.25);
  bool isAbandChan = (f.recentD < 7.2 && f.age >= 0.25 && f.age < 0.72 && f.r > 72.0);
  bool isMidTerrace = (f.age >= 0.25 && f.age < 0.72);
  float density = isWashBank ? (0.96 * band(0.43, 0.63, patchiness))
                             : (isAbandChan ? (0.94 * band(0.38, 0.61, patchiness))
                             : (isMidTerrace ? (0.24 * band(0.44, 0.67, patchiness)) : 0.038*band(.44,.67,patchiness)));
  if (spawnRnd > density) return false;

  float hX = heightOnly(rootXZ + vec2(1.0, 0.0));
  float hZ = heightOnly(rootXZ + vec2(0.0, 1.0));
  float slope2 = sq(hX - ry) + sq(hZ - ry);
  if (slope2 > 0.14) return false;

  float age = hash(cellId + vec2(53.1, 19.4));
  float vigor=band(.39,.7,patchiness);
  float radH = (.22+.98*age)*(.68+.66*vigor);
  float radV=radH*(.44+.37*hash(cellId+2.4));
  vec3 center = vec3(rootXZ.x, ry + radV * 0.32, rootXZ.y);
  vec3 radii = vec3(radH, radV, radH * (0.76 + 0.46 * hash(cellId + 77.0)));

  float phase = fract(uTime / 3.0);
  float sway = sin(TAU * phase + rootXZ.x * 0.21 + rootXZ.y * 0.17) * 0.083;
  vec2 lean = vec2(sway, sway * 0.35);

  vec3 o = ro - center;
  vec3 d = rd;
  o.xz -= lean * (o.y+.32*radV);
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

  float stride = max(0.018, (tFar - tNear) / 15.0);
  float at = tNear;
  for (int s = 0; s < 16; s++) {
    if (at >= tFar) break;
    vec3 rad = b + at * a;
    vec3 pos = center+rad*radii;
    float az = atan(rad.z, rad.x);
    float sprigs = 0.5 + 0.5 * cos(az * floor(4.+age*6.) + age * 15.0 + rad.y * 3.5);
    float clump = 0.52 * vnoise(pos.xz * 4.4 + pos.y * 3.6 + age * 11.0)
                + 0.48 * vnoise(pos.xy * 10.0 + pos.z * 7.6);
    float fill = 1.0 - dot(rad, rad) - 0.52 * (1.0 - sprigs) * length(rad.xz);
    if (fill > 0.41 + (clump - 0.48) * 1.72) {
      vh.t = at;
      vh.N = normalize(rad / radii + 0.60 * vec3(clump - 0.5, 0.32, vnoise(pos.zy * 6.5) - 0.5));
      vec3 washSage  = vec3(0.125, 0.18, 0.094);
      vec3 washDry   = vec3(0.184, 0.202, 0.092);
      vec3 creoDark  = vec3(0.078, 0.086, 0.045);
      vec3 creoBronz = vec3(0.145, 0.120, 0.064);
      vec3 col = isWashBank ? mix(washSage, washDry, age) : mix(creoDark, creoBronz, age);
      vh.albedo = col * (0.54 + 1.04 * clump) * (0.55 + 0.45 * sat(rad.y + 0.5));
      vh.species = isWashBank ? 1.0 : 0.0;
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
  float maxRange = min(maxT, 312.0);
  if (maxRange < 2.0) return;
  const float CELL = 3.15;
  vec3 hitP = ro + rd * maxRange;
  vec2 baseCell = floor(hitP.xz / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      traceVegCell(ro, rd, baseCell + vec2(float(i), float(j)), CELL, vh);
    }
  }
  vec3 midP = ro + rd * min(maxRange * 0.52, 62.0);
  vec2 midCell = floor(midP.xz / CELL);
  if (length(midCell - baseCell) > 1.5) {
    for (int j = -1; j <= 1; j++) {
      for (int i = -1; i <= 1; i++) {
        traceVegCell(ro, rd, midCell + vec2(float(i), float(j)), CELL, vh);
      }
    }
  }
}

// --- Material Response: Age-Graded Varnish Mosaic, Downstream Clast Sorting, Conglomerate Risers & Range ---
vec3 fanMaterial(vec3 p, vec3 N, FanInfo f, float footprint) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.046);
  float med   = fbm3(q * 0.24);
  float fine  = fbm3(q * 0.85);

  // 1) Age-graded alluvial fan chronosequence:
  //    Gen-0 (active fresh wash): warm buff/cream granitic-dolomite gravel bars & darker braided scour threads
  vec3 freshSand   = vec3(0.57, 0.49, 0.38);
  vec3 freshGravel = vec3(0.36, 0.30, 0.235);
  vec3 freshCol = mix(freshGravel, freshSand, 0.30 + 0.45 * macro + 0.25 * fine);

  //    Gen-1 (recently abandoned intermediate lobe): ochre-sienna oxidized cobble alluvium
  vec3 recentLobe = mix(vec3(0.32, 0.215, 0.140), vec3(0.54, 0.38, 0.24), macro * 0.55 + med * 0.45);

  //    Gen-2 (ancient abandoned Q2 terrace): dark manganese-iron varnished desert pavement stone mosaic!
  vec3 ancientPave = mix(vec3(0.105, 0.075, 0.058), vec3(0.225, 0.158, 0.112), macro * 0.52 + med * 0.48);

  vec3 fanCol = mix(freshCol, recentLobe, band(0.14, 0.50, f.age));
  fanCol = mix(fanCol, ancientPave, band(0.58, 0.90, f.age));

  // Clear process-driven channel differentiation:
  // - Abandoned Gen-1 paleochannels: oxidized rust-silt infill & stranded warm-tan gravel bars (dry, perched, colonized by scrub)
  float recChanMask = (1.0 - band(2.0, 8.2, f.recentD)) * band(62.0, 88.0, f.r) *
                      band(0.20, 0.45, f.age) * (1.0 - band(0.62, 0.85, f.age));
  vec3 abandSilt = mix(vec3(0.29, 0.175, 0.105), vec3(0.46, 0.30, 0.18), med);
  fanCol = mix(fanCol, abandSilt, recChanMask * 0.82);

  // - Beheaded ancient Gen-2 relict rills: pale windblown aeolian silt trapped in dark varnished stone troughs
  float oldChanMask = (1.0 - band(.95, 5.6, f.oldD)) * band(45.0, 110.0, f.r) * band(0.62, 0.88, f.age);
  vec3 aeolianSilt = vec3(0.32, 0.245, 0.185);
  fanCol = mix(fanCol, aeolianSilt, oldChanMask * 0.46);

  // Rich radial braided gravel-bar streaks & relict rill veins across ALL lobes (stronger on Gen-0/1, subtle ghosts on Q2!)
  float braidTex=fbm3(vec2(f.r*.083,q.x*86./(f.r+92.)+fbm3(q*.065)*3.));
  float fineRill = fbm3(vec2(f.r * 0.28, q.x*201./(f.r+89.)));
  float braidStrength = mix(0.95, 0.32, band(0.52, 0.92, f.age));
  fanCol *= mix(1.0, 0.72 + 0.46 * braidTex + 0.16 * (fineRill - 0.5), braidStrength);

  // 2) Crisp multi-scale downstream grain-size sorting (proximal boulders -> medial sorted cobbles -> desert pavement mosaic -> distal silt!)
  float clastFade = 1.0 - band(0.03, 0.72, footprint);
  if (clastFade > 0.01 && f.mtnMask < 0.72) {
    float prox = band(0.48, 0.96, f.grainSize);
    float medG = band(0.14, 0.70, f.grainSize) * (1.0 - prox * 0.48);
    vec3 cB=fragments(R2*q/2.51);
    vec3 cC=fragments(q/.69);
    vec3 cP = cells(pavement(q));
    float grit=band(.15,.4,cP.y)*band(.31,.65,fbm3(q*.22+4.));
    fanCol*=1.+grit*(cP.z-.6)*.98*(1.-band(.045,.15,footprint));
    float boulderMask=band(0.,.046,cB.x)*band(.36,.7,fbm3(q*.052+vec2(2.3,-1.9)));
    float cobbleMask=band(0.,.05,cC.x)*band(.24,.66,fbm3(q*.22+4.));
    float mosaicMask  = (1.0 - band(0.06, 0.24, cP.y));
    float pebbleGrain = (vnoise(q * 6.0) - 0.5);

    // Mixed desert lithology: dark basaltic clasts + warm granite + pale dolomite cobbles!
    vec3 clastTint = mix(vec3(0.52, 0.47, 0.43), vec3(1.32, 1.24, 1.12), cC.z);

    float varnishDark = mix(1.0, 0.65, band(0.55, 0.90, f.age));
    float exposure=sat((prox+.25)*boulderMask*1.52*clastFade);
    fanCol=mix(fanCol,mix(vec3(.065,.058,.055),vec3(.52,.39,.27),cB.y)*varnishDark,exposure);
    fanCol = mix(fanCol, fanCol * clastTint * varnishDark, sat((medG+.7*prox) * cobbleMask * 1.2 * clastFade));
    // Interlocking pebble desert-pavement mosaic texture on ancient Q2 terraces!
    fanCol *= 1.0 - band(0.58, 0.90, f.age) * mosaicMask * 0.22 * clastFade;
    fanCol *= 1.0 + (1.0 - f.grainSize) * pebbleGrain * 0.18 * clastFade;
  }

  // 3) Rugged conglomerate inset terrace riser cliffs: irregular cross-bedded pebbly strata + dark slumped cobble scree (no uniform stripes!)
  float steep = 1.0 - band(0.52, 0.88, N.y);
  float congNoise = fbm3(vec2(q.x * 0.65 + q.y * 0.45, p.y * 1.15+2.7*med));
  float cobbleWall = 1.0 - band(0.14, 0.46, cells(vec2(q.x + q.y, p.y * 2.4) * 1.6).x);
  vec3 congDark = vec3(0.28, 0.20, 0.135);
  vec3 congBuff = vec3(0.62, 0.49, 0.36);
  vec3 conglomCol = mix(congDark, congBuff, band(0.25, 0.78, congNoise)) * (0.79 + 0.47 * cobbleWall * clastFade);
  fanCol = mix(fanCol, conglomCol, sat(steep * (0.48 + 0.52 * f.riserMask)) * (1.0 - f.mtnMask));

  // 4) Distal bright evaporitic alkali playa flats (r > 320 m, strictly outside mountain ranges)
  float playaMask = band(310.0, 390.0, f.r) * (1.0 - band(0.08, 0.35, f.mtnMask));
  vec3 playaCol = mix(vec3(0.66, 0.61, 0.52), vec3(0.83, 0.79, 0.71), fbm(q * 0.032));
  float poly = 1.0 - band(0.02, 0.12, cells(q / 2.4).y);
  playaCol = mix(playaCol, vec3(0.52, 0.46, 0.37), poly * 0.22 * clastFade);
  fanCol = mix(fanCol, playaCol, playaMask);

  // 5) Eroded arid fault-block mountain range (oxidized granite, dark metamorphic buttresses, fractured talus chutes)
  if (f.mtnMask > 0.02) {
    float lith = fbm(q * 0.015 + vec2(p.y * 0.009, -p.y * 0.005));
    float fracture = ridge3(q * 0.042 + vec2(p.y * 0.024, 0.0));
    vec3 darkSlate   = vec3(0.155, 0.122, 0.106);
    vec3 burntOchre  = vec3(0.45, 0.285, 0.180);
    vec3 warmGranite = vec3(0.57, 0.445, 0.335);
    vec3 mtnCol = mix(darkSlate, burntOchre, band(0.24, 0.68, lith));
    mtnCol*=1.-.55*band(35.,89.,q.x)*band(68.,78.,p.y+q.x*.085+3.*lith);
    mtnCol = mix(mtnCol, warmGranite, band(0.48, 0.84, fracture) * 0.56);
    mtnCol = mix(mtnCol, vec3(0.095, 0.075, 0.070), steep * band(0.38, 0.74, fbm(q * 0.068)) * 0.58);
    vec3 scree = vec3(0.42, 0.32, 0.23);
    mtnCol = mix(mtnCol, scree, band(0.62, 0.88, N.y) * 0.52);
    fanCol = mix(fanCol, mtnCol, band(0.08, 0.50, f.mtnMask));
  }

  // 6) Broad capillary damp gravel halo around the active wash + submerged dark cobbles (soft organic transition!)
  float dampHalo = (1.0 - band(1.5, 9.5 + 3.0 * fbm3(q * 0.18), f.activeD)) *
                   band(6.0, 26.0, f.r) * (1.0 - band(295.0, 365.0, f.r)) * (1.0 - f.mtnMask);
  float damp = max(f.flowMask, dampHalo * 0.55);
  fanCol*=1.-damp*(.48+.13*step(.5,uOpen));
  // Root-shadow contact AO under desert scrub so shrubs sit naturally in the gravel
  if (f.mtnMask < 0.2 && f.r > 34.0 && f.r < 322.0) {
    fanCol *= shrubGroundContactAO(q, f);
  }

  fanCol*=mix(1.,mix(.72,1.23,band(.22,.77,fbm3(q*.9+p.y*.42))),1.-band(.13,.52,footprint));
  float microG = (.57*vnoise(R2*q * 8.2+p.y*3.)+.43*vnoise(q*16.5+p.y*8.) - 0.5) * (1.0 - band(0.03, 0.48, footprint));
  return fanCol * (0.97 + 0.94 * microG);
}

// --- Sky & Warm Desert Atmosphere ---
vec3 sky(vec3 v, vec3 sun, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.052, 0.18, 0.49);
  vec3 horizon = mix(vec3(0.70, 0.74, 0.80), vec3(0.98, 0.79, 0.56), pow(s, 2.3));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.45));
  c += vec3(0.48, 0.30, 0.13) * pow(s, 6.0) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.68, 1.38) + vec2(22.0, 7.0);
  float drift = 0.009 * sin(TAU * phase);
  float cloud = 0.65 * fbm(q * 0.66 + vec2(drift, 0.0)) + 0.25 * fbm(q * 2.3 - vec2(0.0, drift)) + 0.10 * vnoise(q * 8.5);
  float vapor = band(0.46, 0.74, cloud) * band(0.015, 0.18, y);
  vec3 cDark = mix(vec3(0.58, 0.62, 0.68), vec3(0.84, 0.75, 0.66), pow(s, 2.4));
  vec3 cLit = vec3(1.24, 1.13, 0.96);
  c = mix(c, mix(cDark, cLit, band(0.46, 0.72, cloud) * (0.55 + 0.45 * pow(s, 2.0))), vapor * 0.75);
  c += vec3(0.56, 0.38, 0.18) * pow(s, 26.0) + vec3(2.8, 2.2, 1.5) * band(0.9996, 0.99995, s);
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
  float t = .21;
  for (int i = 0; i < 52; i++) {
    vec3 a = p + sun * t;
    if (a.y > 250.0) break;
    float g = a.y - heightOnly(a.xz);
    vis = min(vis, sat(0.5 + 8.0 * g / max(t, 0.6)));
    if (vis < 0.004) break;
    t += clamp(g * 0.62, .18 + t * .085, 28.0);
    if (t > 650.0) break;
  }
  return vis;
}

// Overlap two downstream advections. Zero value and slope at both wrap points.
float froth(vec2 uv,float t){
  float k=fract(t);
  vec2 b=uv-vec2(0.,6.4*k);
  return fbm3(b+1.35*vec2(vnoise(b*.67),vnoise(b*.73+41.)));
}
void main() {
  float phase = fract(uTime / 3.0);

  vec3 EYE     = vec3(-99.,  165., -42.);
  vec3 LOOK    = vec3(9.,  21., 104.);
  vec3 CLOSE   = vec3( -45.,  40.,  75.);
  vec3 CLOOK   = vec3(-12.,  19., 123.);
  vec3 REVERSE = vec3(-16.0,  94.0, 224.0);
  vec3 RLOOK   = vec3( 10.0,  30.0, -35.0);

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
  float fovScale = wantClose ? 0.43 : 0.53;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  vec3 sunHero = normalize(vec3(0.84, 0.51, 0.24));
  vec3 sun = sunHero;
  vec3 sunCol = vec3(2.19, 1.67, 1.23);
  vec3 skyAmb = vec3(0.19, 0.26, 0.415);

  if (uLightMode == 2 || (uLightMode == 0 && uLight == 2)) {
    sun = normalize(vec3(0.88, 0.16, -0.44));
    sunCol = vec3(2.60, 1.50, 0.86);
    skyAmb = vec3(0.20, 0.28, 0.44);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(-0.22, 0.26, 0.94));
    sunCol = vec3(2.45, 1.66, 1.02);
    skyAmb = vec3(0.25, 0.35, 0.52);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.25, 0.92, -0.30));
    sunCol = vec3(1.88, 1.78, 1.56);
    skyAmb = vec3(0.28, 0.38, 0.54);
  }

  const float FAR = 1850.0;
  float t = 0.2, lo = 0.2;
  bool hit = false;
  int maxSteps = uReference ? 630 : 448;
  float slopeBound = uReference ? 6. : 4.;

  float ceiling = 260.0;
  if (eye.y > ceiling && rd.y >= 0.0) t = FAR + 1.0;

  FanInfo fHit;
  for (int i = 0; i < 630; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 4.0 && rd.y > 0.02) {
      t = FAR + 1.0;
      break;
    }
    float h = fanHeightEx(p.xz, fHit);
    float gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minStep = max(0.017, t * (uReference ? 0.00042 : 0.00088));
    float safeStep = gap / (0.20 + max(0.0, -rd.y) + slopeBound * length(rd.xz));
    t += max(minStep, min(safeStep, 20.0));
  }

  if (hit) {
    for (int k = 0; k < 7; k++) {
      float mid = 0.5 * (lo + t);
      vec3 pm = eye + mid * rd;
      if (pm.y > heightOnly(pm.xz)) lo = mid;
      else t = mid;
    }
  }

  VegHit vh;
  traceVegetation(eye, rd, hit ? t : FAR, vh);
  bool hitVeg = (vh.species >= 0.0 && vh.t < (hit ? t : FAR));

  vec3 color = sky(rd, sun, phase);

  if (hitVeg) {
    vec3 p = eye + vh.t * rd;
    float vis = calcShadow(p + vec3(0.0, 0.25, 0.0), sun);
    float nd = sat(dot(vh.N, sun));
    float backLit = pow(sat(dot(rd, sun)), 3.0) * 0.42 * vis;
    vec3 lit = vh.albedo * (skyAmb * (0.55 + 0.45 * vh.N.y) + sunCol * (nd * vis + backLit));
    float haze=1.-exp(-vh.t*.00046);
    color = mix(lit, sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90, haze);

    if (uDebug == 1) {
      color = mix(vec3(0.65, 0.78, 0.18), vec3(0.10, 0.92, 0.45), vh.species) * (0.5 + 0.5 * nd);
    } else if (uDebug == 2) {
      color = vec3(0.15, 0.96, 0.32) * (0.55 + 0.45 * vh.age);
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float ground = fanHeightEx(q, fHit);
    float footprint = max(0.001, t / uResolution.y);
    float e = max(0.023, footprint * 0.85);
    float hx = heightOnly(q + vec2(e, 0.0)) - heightOnly(q - vec2(e, 0.0));
    float hz = heightOnly(q + vec2(0.0, e)) - heightOnly(q - vec2(0.0, e));
    vec3 N = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 albedo = fanMaterial(vec3(q.x, ground, q.y), N, fHit, footprint);

    // Rich cobble/gravel micro-normal perturbation scaling with downstream grain size!
    float fade = 1.0 - band(0.04, 0.62, footprint);
    if (fade > 0.01) {
      float gFreq = mix(3.4, 1.05, fHit.grainSize);
      vec2 b = q * gFreq;
      vec3 bump = vec3(fbm3(b + vec2(0.18, 0.0)) - fbm3(b - vec2(0.18, 0.0)),
                       0.0,
                       fbm3(b + vec2(0.0, 0.18)) - fbm3(b - vec2(0.0, 0.18)));
      N = normalize(N + fade * mix(0.24, 0.52, fHit.grainSize) * bump);
    }

    float vis = calcShadow(p + N * 0.085, sun);
    if(fHit.mtnMask<.1&&fHit.r<312.&&fHit.flowMask<.02&&t<312.){
      VegHit shade;
      traceVegetation(p+.04*N,sun,3.8,shade);
      if(shade.species>=0.)vis*=mix(.1,.52,shade.age);
    }
    float nd = max(dot(N, sun), 0.0);
    vec3 bounce = vec3(0.26, 0.18, 0.11) * (0.35 + 0.65 * (1.0 - N.y)) * 0.35;
    float concavity=(heightOnly(q+vec2(.36,0))+heightOnly(q-vec2(.36,0))+heightOnly(q+vec2(0,.36))+heightOnly(q-vec2(0,.36)))*.25-ground;
    albedo*=1.-.39*band(.012,.17,concavity);
    vec3 illum = skyAmb * (0.45 + 0.55 * N.y) + bounce + sunCol * nd * vis;
    color = albedo * illum;

    // Subtle specular sheen on dark manganese-varnished desert pavement pebbles
    float varnishGloss = band(0.60, 0.90, fHit.age) * (1.0 - fHit.mtnMask) * 0.20;
    vec3 hv = normalize(sun - rd);
    color += sunCol * pow(max(dot(N, hv), 0.0), 38.0) * varnishGloss * vis;

    // Seamless 3.0s animated glistening shallow braided water-thread over submerged gravel/cobbles
    // Uses smooth depth-weighted Fresnel & substrate visibility so there is ZERO cutout edge!
    float wet=(1.-band(.01,.105,ground-fHit.stage))*fHit.flowMask*(1.-fHit.mtnMask);
    if(wet>.005){
      float a=TAU*phase;
      float run=mix(235.-q.y,fHit.r,band(0.,45.,235.-q.y));
      float side=mix(q.x,fHit.theta*max(58.,run),band(26.,77.,run));
      float turb=fbm3(q*.67);
      float resolved=1.-band(.09,.39,footprint);
      vec2 uvw=vec2(side*1.48,run*.81)+.68*turb;
      float adv=mix(froth(uvw+13.,phase+.5),froth(uvw,phase),.5-.5*cos(a));
      vec2 fineUV=uvw*1.93+3.2*turb;
      adv+=.46*resolved*(mix(froth(fineUV+27.,phase*2.+.5),froth(fineUV,phase*2.),.5-.5*cos(2.*a))-.5);
      float shoal=band(.41,.79,fbm3(q*.31)+.035*fHit.activeD);
      float wave=sin(4.26*run+14.*turb+3.*adv-3.*a);
      float lace=fbm3(uvw*vec2(2.8,4.3)+2.*adv+vec2(0.,sin(a)));
      float riffle=band(.31,.7,fbm3(q*.087+7.));
      float breaker=adv+.21*shoal-.13+.145*riffle+.13*resolved*(lace-.5)+.039*wave;
      float cap=band(.63-.07*(1.-resolved),.85+.11*(1.-resolved),breaker);
      float ripple=sin(6.*run+3.*lace+5.*adv-4.*a);
      float glint=band(.63,.98,.62*ripple+.44*wave);
      float fres=pow(sat(1.+rd.y+.24*(adv-.5)+.061*wave),4.);
      vec3 deep=mix(vec3(.051,.104,.088),vec3(.24,.102,.039),step(.5,uOpen));
      vec3 water=mix(deep,vec3(.25,.18,.088),.58*band(1.,4.6,fHit.activeD)*(1.-step(.5,uOpen)));
      water*=.52+.76*turb+.105*wave+.11*ripple*resolved;
      water=mix(water,vec3(.52,.72,.91),.045+.53*fres);
      water+=glint*resolved*resolved*vec3(.12,.15,.19);
      water=mix(water,vec3(.93,1.,1.06),cap*(.27+.64*lace));
      color=mix(color,water*(.51+.64*vis),wet);
    }

    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * max(dot(N, sun), 0.0);
      vec3 cAct = vec3(0.06, 0.86, 0.92);
      vec3 cRec = vec3(0.96, 0.64, 0.12);
      vec3 cOld = vec3(0.58, 0.16, 0.68);
      vec3 mech = mix(cAct, cRec, band(0.15, 0.52, fHit.age));
      mech = mix(mech, cOld, band(0.56, 0.90, fHit.age));
      mech = mix(mech, vec3(0.45, 0.42, 0.40), band(0.15, 0.55, fHit.mtnMask));
      float flowPulse = 0.55 + 0.45 * cos(fHit.r * 0.45 - TAU * phase * 2.0);
      mech = mix(mech, vec3(0.95, 1.0, 1.0) * (0.7 + 0.3 * flowPulse), fHit.flowMask * 0.85);
      mech = mix(mech, vec3(1.0, 0.96, 0.82), sat(fHit.riserMask * 0.88 + fHit.avulNode * 0.85));
      float grainBand = 1.0 - band(0.0, 1.2, abs(fract(fHit.r / 60.0) - 0.5) * 60.0);
      mech = mix(mech, vec3(0.08, 0.08, 0.10), grainBand * 0.55 * (1.0 - fHit.mtnMask));
      color = mech * shade;
    } else if (uDebug == 2) {
      float elevLine = 1.0 - band(0.0, 0.18, abs(fract(ground / 5.0) - 0.5) * 5.0);
      float radArc   = 1.0 - band(0.0, 0.65, abs(fract(fHit.r / 40.0) - 0.5) * 40.0);
      float skelAct  = 1.0 - band(0.8, 2.6, fHit.activeD);
      float skelRec  = (1.0 - band(0.8, 2.6, fHit.recentD)) * band(62.0, 76.0, fHit.r);
      vec3 normCol = N * 0.5 + 0.5;
      color = mix(normCol * 0.78, vec3(0.05, 0.05, 0.06), elevLine * 0.62);
      color = mix(color, vec3(1.0, 0.88, 0.20), radArc * 0.58 * (1.0 - fHit.mtnMask));
      color = mix(color, vec3(0.08, 0.95, 1.0), skelAct * 0.90);
      color = mix(color, vec3(1.0, 0.52, 0.10), skelRec * 0.82);
    }

    if (uDebug == 0) {
      float haze=1.-exp(-.00019*t-.0016*max(t-280.,0.));
      vec3 fogCol = mix(sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90,
                        vec3(.37,.51,.72), .68);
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
