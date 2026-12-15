#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-58-waterfall-plunge-amphitheater
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum, Voronoi basalt column cells, and tetrahedral SDF gradient adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Hanging-valley waterfall plunge amphitheater: true 3D overhanging SDF contrasting a notched
// resistant polygonal columnar basalt caprock lip over a deeply undercut fractured-shale retreat
// face, scoured impact plunge pool with mossy fallen collapse boulders, asymmetrically braided
// ballistic waterfall curtain, terrain-bounded Beer-Lambert recirculating spray vortex, and
// rooted boreal alpine conifers. World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = normal alpine cascade; > 0.5 = high spring-melt discharge
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero gorge view, 1 = Close-up on caprock lip & undercut amphitheater
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & volumetric spray sampling
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return a<b?smoothstep(a,b,x):1.-smoothstep(b,a,x); }

// Polynomial smooth minimum & maximum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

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
  p = fract(p * vec3(0.1031, 0.1030, 0.0973));
  p += dot(p, p.yxz + 33.33);
  return fract((p.x + p.y) * p.z);
}
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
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
float fbmVol(vec3 p) {
  float v = 0.52 * vnoise3(p);
  p = p * 2.05 + vec3(11.3, 7.1, -5.4);
  v += 0.30 * vnoise3(p);
  p = p * 2.07 + vec3(-6.2, 13.7, 9.1);
  v += 0.18 * vnoise3(p);
  return v;
}
// Smooth-crested glaciated mountain ridging (connected rock massifs, zero narrow pinched spikes!)
float ridge(vec2 p) {
  float x = 2.0 * fbm(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.12);
}
float ridge3(vec2 p) {
  float x = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.08);
}

// Fast 2D Voronoi polygonal basalt column cells (adapted from Inigo Quilez Voronoi edges, MIT)
// Returns (distToCenter, distToBorder, cellIdHash)
vec3 basaltColumns(vec2 p) {
  vec2 b = floor(p);
  float d1 = 8.0, d2 = 9.0, idH = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 cid = b + vec2(float(i), float(j));
      float h = hash(cid);
      vec2 v = cid + 0.18 + 0.64 * vec2(h, hash(cid + 41.0)) - p;
      float d = dot(v, v);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        idH = h;
      } else {
        d2 = min(d2, d);
      }
    }
  }
  return vec3(sqrt(d1), sqrt(d2) - sqrt(d1), idH);
}

// --- Amphitheater, Hanging Valley & Caprock Geometry Constants (metres) ---
const vec2 POOL_CTR = vec2(0.0, 26.0);
const float LIP_Y   = 22.4;   // Elevation of resistant caprock lip notch
const float CAP_BOT = 17.4;   // Underside of resistant polygonal basalt caprock slab
const float CAP_TOP = 24.6;   // Upper caprock bench elevation

// The upstream surface terminates at the leading edge of the hydraulic sill.
float lipZ(float x){return 44.5+.18*sin(x*1.44);}
vec2 cooling(vec3 p){
  float fault=band(-6.,10.,p.x);
  vec2 q=p.xz+vec2(.17,-.09)*(p.y-22.)*(1.-1.43*fault);
  q+=vec2(1.28,-.66)*fbm3(p.xz*.24)+vec2(2.,1.)*sin(q.y*.21+q.x*.17);
  // Fan joints away from the remnant buttress.
  q+=vec2(.19,.11)*(p.y-20.)*sin(.31*p.x+.19*p.z);
  q.x+=1.64*sin(.42*q.x-.14*q.y);
  return q/1.55;
}
// True 3D horizontal retreat distance (m) of the soft underlying shale beneath the overhanging caprock
float undercutProfile(vec3 p) {
  vec2 rel = p.xz - POOL_CTR;
  float arcMask = band(-6.0, 14.0, rel.y) * (1.0 - band(18.0, 32.0, abs(rel.x)));
  float yBell = band(-1.5, 4.0, p.y) * (1.0 - band(13.2, CAP_BOT + 0.4, p.y));
  float centerFocus = 0.68 + 0.32 * exp(-sq(p.x / 15.0));
  return 6.2 * arcMask * yBell * centerFocus;
}

// Organic angular fallen caprock collapse boulders resting solidly around the pool threshold & banks
float sdFallenBoulders(vec3 p) {
  if (p.y > 6.5 || p.y < -7.2 || abs(p.x) > 26.0 || p.z < -20.0 || p.z > 30.0) return 99.0;
  float d = 99.0;
  const int NB=27;
  const vec4 BLKS[NB]=vec4[NB](
   vec4(-10.,.94,20.,4.54),vec4(-7.7,.21,17.,2.19),vec4(-5.35,-.12,17.25,1.21),
   vec4(-10.,.45,26.,2.5),vec4(-6.9,.0,22.,1.6),vec4(-3.6,-.27,15.1,.89),
   vec4(12.1,.4,10.,3.1),vec4(9.4,.25,10.,1.79),vec4(8.1,.02,8.9,1.18),
   vec4(7.,-.22,9.4,.83),vec4(10.,.18,15.,1.5),vec4(11.4,.3,17.,2.3),
   vec4(.5,-.18,7.7,1.27),vec4(1.5,-.2,7.,.72),vec4(1.34,-.22,8.6,.61),
   vec4(7.77,.0,7.83,.78),vec4(7.12,.06,7.25,.46),vec4(7.13,-.07,8.02,.32),vec4(6.45,-.05,8.74,.41),
   vec4(-5.9,.28,20.,2.3),vec4(-4.2,.14,19.,1.42),
   vec4(-2.87,-.12,19.5,.84),vec4(-2.27,-.17,18.65,.42),
   vec4(-6.9,.0,14.75,1.07),vec4(-7.6,.1,14.1,.59),
   vec4(5.69,.09,8.1,.7),vec4(5.35,-.04,8.34,.39));
  for (int i = 0; i < NB; i++) {
    vec4 b = BLKS[i];
    // Buried apron of collapsed basalt continues to the scoured floor.
    vec3 q = p - b.xyz;
    if(p.y<.1) d=min(d,max(p.y+.115,length(q.xz)-.42*b.w+.35*p.y));
    float ang = float(i) * 1.15;
    if(i==0)q.xy=mat2(.866,.5,-.5,.866)*q.xy;
    float ca = cos(ang), sa = sin(ang);
    q.xz = mat2(ca, -sa, sa, ca) * q.xz;
    if(length(q)>b.w*1.52+max(d,0.))continue;
    q.xy=mat2(cos(.4*sa),sin(.4*sa),-sin(.4*sa),cos(.4*sa))*q.xy;
    q.y+=.23*sa*q.z+.08*q.x;
    vec3 u=abs(q);
    float ell=max(max(u.x-.91*b.w,u.z-.62*b.w),u.y-b.w*(.46+.15*ca));
    ell=max(ell,(u.x+u.z)*.707-.87*b.w);
    ell=max(ell,(u.y+abs(.6*q.x+.8*q.z))*.707-.69*b.w);
    ell=max(ell,dot(q,vec3(-.52,.77,-.37))-.595*b.w);
    // Offset spalls along oblique fracture planes. Small clasts have thinner rinds.
    vec3 joint=q+vec3(float(i)*1.79);
    float fiss=abs(dot(joint,normalize(vec3(.74,.28,-.48))) - floor(dot(joint,normalize(vec3(.74,.28,-.48)))+.5)+.14*(fbmVol(p*3.)-.5));
    float scar=1.-band(.0,.082,fiss);
    ell+=scar*min(.083,.08*b.w)*band(.23,.66,vnoise3(p*1.8));
    float facet=(fbmVol(p*1.64)-.5)*min(.43,b.w*.27)
             +.095*(vnoise3(p*6.4)-.5)+.022*(vnoise3(p*19.)-.5);
    d=min(d,ell+facet+.04*(vnoise3(p*9.)-.5));
  }
  return d;
}

// Base gorge + hanging-valley + overhanging amphitheater 3D rock SDF
float mapTerrainEx(vec3 p, out float outUndercut, out float outIsCaprock, out float outIsBoulder) {
  vec2 q = p.xz;
  vec2 rel = q - POOL_CTR;
  float rPool = length(rel);

  float streamAxis = 1.8 * sin(q.y * 0.055) - 0.8 * sin(q.y * 0.11);
  float dStream = abs(q.x - streamAxis);

  float side=band(5.,14.,abs(q.x));
  float amphRadius=19.6+side*(6.7*(fbm3(q*.092)-.5)-4.3*exp(-sq((q.y-30.)/6.))*band(-2.,12.,q.x));
  float cavityAmp = rPool - amphRadius;
  float gorgeHalfW = 15.8 + 3.4 * band(12.0, -24.0, q.y) + 1.6 * (fbm3(q * 0.065) - 0.5);
  float cavityGorge = (q.y < POOL_CTR.y)
                    ? (dStream - gorgeHalfW)
                    : length(vec2(max(0.0, dStream - gorgeHalfW), q.y - POOL_CTR.y));
  float dWall2D = smin(cavityAmp, cavityGorge, 6.5);

  // Genuine 3D horizontal retreat inside the undercut shale zone beneath the caprock
  float recess = undercutProfile(p);
  outUndercut = sat(recess / 9.8);
  float dWall3D = dWall2D - recess;

  // 1) World-space 100% Lipschitz-continuous polygonal columnar basalt caprock!
  //    Uses ONLY continuous Voronoi border distance bc.y (zero discontinuous bc.z cell jumps in the SDF!),
  //    eliminating every jagged raymarch sliver while carving crisp vertical hexagonal basalt prisms & crevices.
  float seam=CAP_BOT+4.3*(fbm3(q*.123)-.5)+.084*q.x;
  float loss=band(.42,.68,fbm3(q*.18+7.))*side;
  float slide=exp(-sq((q.x-9.6)/2.5)-sq((q.y-43.)/4.7));
  float spur=exp(-sq((q.x+10.8)/3.9)-sq((q.y-41.)/5.7));
  loss=max(loss,slide);
  seam+=loss*3.2-2.4*spur;
  dWall3D+=spur*1.58-1.86*slide*band(14.,21.,p.y);
  float isCap=band(seam-.69,seam+.71,p.y)*(1.-band(25.,29.,p.y));
  outIsCaprock = isCap;
  float capDisp = 0.0;
  if (isCap > 0.01 && abs(dWall3D) < 8.0) {
    vec3 bc = basaltColumns(cooling(p));
    // Smooth polygonal column face bulge peaking inside each prism & dropping cleanly into deep V-joints at bc.y -> 0
    float prismFace = .48 * min(1.,bc.y*1.95);
    float colCrack = (1.0 - band(0.01, 0.085, bc.y)) * 0.14;
    // Gentle continuous horizontal fracture ledges warped by smooth fbm (no discontinuous bc.z jumps!)
    float crossJoint = (1.0 - band(0.02, 0.10, abs(fract(p.y * 0.22 + fbm3(q * 0.12) * 1.4) - 0.5))) * 0.10;
    capDisp=(prismFace-colCrack-crossJoint)*isCap*(1.-.56*loss)
           -loss*band(14.,22.,p.y)*.72;
  }

  // 2) Irregular fractured sedimentary shale ledges & wave-scoured basal waterline notch strictly below CAP_BOT
  float belowCap = band(0.2, 2.2, p.y) * (1.0 - band(CAP_BOT - 1.2, CAP_BOT + 0.3, p.y));
  float shaleLedge = 0.0;
  if (belowCap > 0.01 && abs(dWall3D) < 10.0) {
    float irrBed = fbm3(vec2(q.x * 0.08 + q.y * 0.07, p.y * 0.55)) - 0.5;
    float rockBlock = ridge3(vec2(q.x * 0.15 - q.y * 0.12, p.y * 0.28)) - 0.45;
    // Credible wave-scoured basal notch at the plunge-pool waterline (y ~ 0..1.8 m)
    float waveNotch = -0.75 * exp(-sq((p.y - 0.55) / 0.85)) * (1.0 - band(16.0, 28.0, rPool));
    shaleLedge = (irrBed * .78 + rockBlock * 1.32 + waveNotch) * belowCap;
  }
  float wallNoise=side*4.7*(fbm3(q*.114+p.y*vec2(.013,-.009))-.5);
  if(abs(dWall3D)<9.){
    vec3 b=p*vec3(.52,.85,.52);
    b.y+=.07*q.x+.11*q.y;
    float fault=vnoise3(floor(b)+smoothstep(vec3(.27),vec3(.73),fract(b)));
    wallNoise+=(.67+.33*(1.-isCap))*(fault-.5)+.29*(vnoise3(b*3.4)-.5)+.074*(vnoise3(b*8.7)-.5);
  }

  // 3) Hanging-valley upper river channel & alpine valley behind the caprock lip
  float upperAxis = 2.6 * sin(max(0.0, q.y - 44.0) * 0.045);
  float dUpperChan = abs(q.x - upperAxis);
  float hangWall = band(7.2, 42.0, dUpperChan) * (10.0 + 18.0 * fbm(q * 0.028));
  float upperSlope = max(0.0, q.y - 44.0) * 0.042;
  float notchCut = -2.45 * (1.0 - band(4.0, 7.6, dUpperChan));
  float upperFloor = CAP_TOP + notchCut + upperSlope + hangWall;

  // Broad connected glaciated alpine massifs framing the hanging valley (zero narrow pinched peaks!)
  float sideHigh = band(18.0, 66.0, abs(q.x)) * (14.0 + 24.0 * fbm(q * 0.022));
  float farBroad = 0.48 + 0.52 * fbm(q * 0.0040 + vec2(1.7, -2.3));
  float farMtn = band(95.0, 290.0, q.y) * (32.0 * farBroad + 46.0 * ridge(q * 0.0052 + vec2(1.7, -2.3)));
  float southMtn = band(-55.0, -260.0, q.y) * (22.0 + 38.0 * ridge(q * 0.0072));
  float topSurface = side*(10.*(fbm(q*.082)-.5)+3.1*(ridge3(q*.28)-.5))-2.8*side + upperFloor + sideHigh * band(18.0, 58.0, q.y + 38.0) + farMtn + southMtn
                   + 1.6 * (fbm(q * 0.062) - 0.5) + 0.45 * (ridge3(q * 0.14) - 0.5);

  // 4) Scoured impact plunge-pool basin with shoaling cobble toe shelves & partially submerged bank stones!
  float boilDist = length(q - vec2(0.0, 35.8));
  float poolScour = -4.8 * exp(-sq(boilDist / 13.5)) - 1.45 * (1.0 - band(7.0, 18.5, rPool));
  // Gentle rocky toe shelf sloping smoothly under the water around the pool & outlet banks
  float sill = 0.27 * exp(-sq((q.y - 7.5) / 5.2)) * band(2.8, 8.5, abs(q.x - streamAxis)) * (1.0 - band(10.5, 16.5, abs(q.x)));
  float downSlope = min(0.0, q.y - 6.0) * 0.045;
  float bankRise = 1.53 * band(4.6, 13.8, dStream + (fbm3(q * 0.18) - 0.5) * 2.4) * band(16.0, -4.0, q.y);
  // Partially submerged emergent cobbles & flat stepping stones breaking up the foreground water-to-bank edge!
  float bankCobbles = 0.0;
  if (q.y < 24.0 && abs(q.x) < 20.0 && p.y < 3.5 && p.y > -2.5) {
    vec3 rc = basaltColumns(q / .69);
    float dome = sqrt(max(0.,.18-rc.x*rc.x));
    float edgeBand = band(2.2, 7.5, dStream) * (1.0 - band(10.5, 16.0, dStream));
    bankCobbles = edgeBand * 0.44 * dome * band(0.30, 0.78, rc.z);
  }
  float lowerFloor = -.36+poolScour + sill + downSlope + bankRise + bankCobbles + 0.46 * (fbm3(q * 0.24) - 0.5);

  // Compose true 3D overhanging rock solid + fallen boulders
  float riverX=(q.x-upperAxis)/(1.+.31*step(.5,uOpen));
  float divide=exp(-sq((riverX-1.64)/.67)-sq((q.y-45.)/2.5));
  float channel=(1.-band(3.95,5.33,abs(riverX+.39)))*band(40.,44.,q.y);
  topSurface=mix(topSurface,21.6+1.66*divide+1.88*band(3.53,4.32,riverX)*exp(-sq((q.y-45.)/2.35))+upperSlope+.37*(fbm3(q)-.5),channel);
  topSurface+=spur*1.4-slide*2.35+side*1.65*(fbm3(q*.7)-.48);
  float dTop = p.y - topSurface;
  float dWall = -(dWall3D + capDisp + shaleLedge + wallNoise);
  dWall=mix(dWall,44.85+.27*sin(q.x*1.44)-q.y,band(19.,21.4,p.y)*channel);
  float dCliff = smax(dTop, dWall, .32);
  float dFloor = p.y - lowerFloor;
  float dRock = smin(dCliff, dFloor, 2.2);

  float dBoulders = sdFallenBoulders(p);
  outIsBoulder = (dBoulders < dRock) ? 1.0 : 0.0;
  dRock = smin(dRock, dBoulders, 0.054);

  return dRock * 0.44;
}

float mapTerrainFast(vec3 p) {
  float a, b, c;
  return mapTerrainEx(p, a, b, c);
}

// Intersect a family of ballistic sheets. Launch-time coordinate is in seconds.
float torrent(vec3 ro,vec3 rd,float endT,float ph,inout vec3 col){
 if(abs(rd.z)<.001)return endT;
 float flood=step(.5,uOpen), front=endT;
 for(int i=0;i<7;i++){
   float k=float(i)/6.;
   if(rd.z<0.)k=1.-k;
   float v=2.79+1.94*k+.90*flood;
   float lip=lipZ(ro.x+rd.x*(44.8-ro.z)/rd.z)+.49-.35*k;
   float b=-rd.y*v/rd.z, c=ro.y+rd.y*(lip-ro.z)/rd.z-22.75;
   float disc=b*b-19.62*c;
   if(disc<0.)continue;
   float age=(sqrt(disc)-b)/9.81;
   float early=(-sqrt(disc)-b)/9.81;
   if(rd.z<0.&&early>0.)age=early;
   float t=(lip-age*v-ro.z)/rd.z;
   // Refine the launch point on the curved sill at the intersected world x.
   for(int iter=0;iter<3;iter++){
     lip=lipZ(ro.x+t*rd.x)+.49-.35*k;
     c=ro.y+rd.y*(lip-ro.z)/rd.z-22.75;
     disc=b*b-19.62*c;
     if(disc<0.)break;
     early=(-sqrt(disc)-b)/9.81;
     age=(rd.z<0.&&early>0.)?early:(sqrt(disc)-b)/9.81;
     t=(lip-age*v-ro.z)/rd.z;
   }
   if(disc<0.||t<0.||t>endT||age<0.||age>2.16)continue;
   vec3 p=ro+t*rd;
   float h=age*.46;
   float x=(p.x-h*(1.07*band(.45,3.6,p.x)-.46)-1.27*h*h*(k-.25))/(1.+.31*flood+.04*h);
   if(abs(x)>7.)continue;
   vec2 uv=vec2(x*1.7+k*4.,age*7.);
   float a=fract(ph+.36*k),d=fract(a+.5), w=sq(sin(PI*a));
   vec2 j=uv-vec2(0,a*21.),l=uv-vec2(0,d*21.)+43.;
   float swell=mix(fbm3(l),fbm3(j),w);
   vec2 shear=vec2(swell-.5,0.)*(.28+1.38*h);
   j+=shear;l+=shear;
   float billow=mix(fbm3(l*vec2(2.3,1.8)),fbm3(j*vec2(2.3,1.8)),w);
   x+=(.28+2.35*h*h)*(swell-.5)+.25*h*(k-.5);
   float discharge= max(1.-abs(x+1.34)/2.62,max(.65-abs(x-3.12)/1.31,.74-abs(x+4.31)/1.26));
   discharge+=.59*(vnoise(vec2(x*2.,3.))-.46)+.25*(vnoise(vec2(x*7.,1.))-.5);
   discharge=max(discharge,.29-abs(x-1.92)/.49);
   float threads=mix(vnoise(l*vec2(5.,1.8)),vnoise(j*vec2(5.,1.8)),w);
   float lace=mix(fbm3(l*vec2(4.,1.36)+swell*4.),fbm3(j*vec2(4.,1.36)+swell*4.),w);
   float fill=discharge-.26+.7*(lace-.5)+.8*(swell-.5)+.32*(threads-.5)-.54*abs(k-.45);
   float opacity=band(-.24,.54,fill+.43*(billow-.5)+.48*(threads-.5))*.76;
   float spray=mix(vnoise(l*vec2(10.,4.)),vnoise(j*vec2(10.,4.)),w);
   opacity*=mix(1.,band(.18,.68,spray+.32*fill),band(.17,.88,h));
   float light=.082+1.86*band(.31,.72,swell*.25+threads*.11+.19*lace+.11*discharge+.32*billow+.1*spray);
   light*=.52+.13*band(.22,.76,h)+.12*band(-2.,4.,x);
   vec3 water=mix(vec3(.18,.42,.47),vec3(.90,.97,1.),band(.11,.65,h+fill*.18));
   vec3 sc=water*light*(.39+.8*k);
   if(rd.z<0.)sc=mix(vec3(.15,.34,.38)*(.72+.88*billow),sc,band(.0,.26,h));
   opacity*=band(-.13,1.52,p.y+.72*billow);
   if(uLightMode==3)sc*=vec3(1.18,.96,.76);
   if(uLightMode==2)sc*=vec3(.91,.79,.72)*(.9+.18*band(-3.,3.,p.x));
   if(uDebug!=0)sc=vec3(.1,.8,1.)*(.55+swell*.5);
   col=mix(col,sc,opacity);
   front=mix(front,t,opacity);
 }
 return front;
}

// Lower plunge pool, churning frothy impact boil mound & downstream outlet river surface
float headwater(vec3 p,vec3 rd){
  // From the undercut it is the falling sheet and sill that are visible.
  if(rd.y>=.0)return 999.;
  float axis=2.6*sin(max(0.,p.z-44.)*.045);
  float level=LIP_Y+.35+max(0.,p.z-44.5)*.042;
  float bank=abs(p.x-axis)-7.4;
  return max(max(bank,lipZ(p.x)+.25-p.z),abs(p.y-level+.08)-.08);
}
float lowerWaterY(vec2 q, float phase) {
  float downSlope = min(0.0, q.y - 6.0) * 0.045;
  float boilD = length(q - vec2(0.0, 36.2));
  float p0 = fract(phase);
  float p1 = fract(phase + 0.5);
  float wb = sq(sin(PI*p0));
  float bN = mix(vnoise(q * 1.63 + vec2(0.0, p1 * 3.0)), vnoise(q * 1.63 + vec2(0.0, p0 * 3.0)), wb);
  float boilWave = 0.52 * exp(-sq(boilD / 5.3)) *
                   (0.72 + 0.22 * sin(boilD * 2.4 - TAU * phase * 2.0) + 1.12 * (bN - 0.5));
  return .065*(bN-.48)+downSlope+boilWave;
}

// --- Deterministic Rooted Boreal Conifers & Mossy Gorge Shrubs ---
struct VegHit {
  float t;
  vec3 N;
  vec3 albedo;
  float species; // 0 = mossy cliff/bank shrub, 1 = boreal alpine spruce
  float age;
};

float approxGroundY(vec2 q) {
  float y = (q.y > 38.0 || abs(q.x) > 19.0) ? 31.0 : 4.2;
  for (int k = 0; k < 6; k++) {
    float d = mapTerrainFast(vec3(q.x, y, q.y));
    y -= d * 1.25;
  }
  return y;
}

bool traceTreeCell(vec3 ro, vec3 rd, vec2 cellId, float cellSz, inout VegHit vh) {
  vec2 rnd = hash2(cellId + vec2(27.1, 11.9));
  float spawnRnd = hash(cellId * 1.31 + 4.3);
  vec2 rootXZ = (cellId + 0.18 + 0.64 * rnd) * cellSz;

  float rPool = length(rootXZ - POOL_CTR);
  if (rPool < 21.8 && rootXZ.y > 8.0) return false;
  if (rootXZ.y < 14.0 && abs(rootXZ.x) < 13.5) return false;
  if (rootXZ.y > 38.0 && abs(rootXZ.x) < 7.6) return false;
  if (length(rootXZ - ro.xz) < 7.0) return false;

  vec2 toCol = rootXZ - ro.xz;
  float proj = dot(toCol, rd.xz) / max(dot(rd.xz, rd.xz), 1e-5);
  if (proj < -4.0 || proj > vh.t + 4.0) return false;
  vec2 perp = toCol - rd.xz * proj;
  if (dot(perp, perp) > 18.0) return false;

  float stand=fbm3(rootXZ*.061+3.);
  if (spawnRnd > .24+.74*stand || (rootXZ.y>46. && abs(rootXZ.x)<10.)) return false;

  float ry = approxGroundY(rootXZ)-.58;
  if(mapTerrainFast(vec3(rootXZ.x,ry,rootXZ.y))>-.025)return false;
  if (ry < 1.2 || (ry > 7.5 && ry < 22.8)) return false;
  float hX = approxGroundY(rootXZ + vec2(1.2, 0.0));
  float hZ = approxGroundY(rootXZ + vec2(0.0, 1.2));
  if (sq((hX - ry) / 1.2) + sq((hZ - ry) / 1.2) > 1.28) return false;

  float age = hash(cellId + vec2(61.4, 23.7));
  bool isSpruce = (ry > 21.0) || (hash(cellId + 89.2) > 0.30);
  float treeH = isSpruce ? mix(2.6, 10.45, age)*(.61+.74*stand) : mix(1.5, 2.9, age);
  float baseR = isSpruce ? mix(.63,2.13,age)*(.74+.43*rnd.y) : mix(1.3, 2.3, age);

  vec3 center = vec3(rootXZ.x, ry + treeH * 0.52, rootXZ.y);
  vec3 radii = vec3(baseR, treeH * 0.54, baseR);

  float phase = fract(uTime / 3.0);
  float sway = sin(TAU * phase + rootXZ.x * 0.23 + rootXZ.y * 0.19) * 0.005;
  vec2 lean = vec2(sway, -sway * 0.5)+.139*(rnd-.5);

  vec3 o = ro - center;
  vec3 d = rd;
  o.xz -= lean * (o.y + treeH * 0.5);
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

  float stride = max(0.034, (tFar - tNear) / 19.0);
  float at = tNear;
  for (int s = 0; s < 20; s++) {
    if (at >= tFar) break;
    vec3 rad = b + at * a;
    vec3 pos = ro + at * rd;
    float hNorm = sat((rad.y + 1.0) * 0.5);
    float coneR = isSpruce ? (1.0 - 0.99 * hNorm) * (.84+.21*sin(hNorm*(43.+rnd.x*55.)+age*9.+6.*length(rad.xz)+3.*vnoise3(pos*.9)))
                           : sqrt(max(0.0, 1.0 - sq(rad.y)));
    float az = atan(rad.z, rad.x);
    float boughs = 0.5 + 0.5 * cos(az * 6.0 + hNorm * 10.0 + age * 12.0);
    float needles = 0.56 * vnoise(pos.xz * 2.8 + pos.y * 2.2 + age * 13.0)
                  + 0.44 * vnoise(pos.xy * 7.5 + pos.z * 5.2);
    float rH = length(rad.xz);
    float damage=band(.6,.85,vnoise3(pos*vec3(.9,1.75,.9)+age*15.));
    float fill = coneR*(1.-.43*damage) - rH - .42 * (1.0 - boughs) * rH;
    float twig=(needles-.46)*.66*(1.-.83*hNorm*hNorm)+.007;
    if (rH<.021+.028*(1.-hNorm) || fill>twig) {
      vh.t = at;
      vh.N = normalize(vec3(rad.x, 0.35 + 0.45 * rad.y, rad.z) +
                       0.48 * vec3(needles - 0.5, 0.25, vnoise(pos.zy * 5.8) - 0.5));
      vec3 spDark = vec3(.018,.043,.029);
      vec3 spLit  = vec3(.066,.088,.033);
      vec3 shMoss = vec3(0.095, 0.185, 0.052);
      vec3 col = isSpruce ? mix(spDark, spLit, age * 0.6 + hNorm * 0.4) : shMoss;
      vh.albedo = col * (.46 + 1.18 * needles)*(.71+.52*boughs) * (0.52 + 0.48 * hNorm);
      vh.species = isSpruce ? 1.0 : 0.0;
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
  float maxRange = min(maxT, 180.0);
  if (maxRange < 2.0) return;
  if(max(ro.y,ro.y+rd.y*maxRange)<21.||abs(rd.z)<.1)return;
  const float CELL=3.65;
  for(int j=10;j<24;j++){
    float at=((float(j)+.5)*CELL-ro.z)/rd.z;
    if(at< -5.||at>maxRange+6.)continue;
    float cx=floor((ro.x+at*rd.x)/CELL);
    for(int i=-1;i<=1;i++)
      traceTreeCell(ro,rd,vec2(cx+float(i),float(j)),CELL,vh);
  }
}

// --- Material Response: Polygonal Basalt Columns, Fractured Wet Shale, Alpine Highlands & Mossy Boulders ---
vec3 rockMaterial(vec3 p, vec3 N, float undercut, float isCap, float isBoulder, float footprint) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.12);
  float fine = fbm3(q * 0.85 + p.y * 0.45);
  float aboveCap = band(CAP_TOP - 0.4, CAP_TOP + 2.4, p.y);

  // 1) Resistant polygonal columnar basalt caprock: tall dark volcanic basalt prisms with subtle rust-iron & lichen patina
  vec3 bc = basaltColumns(cooling(p));
  float colCrack = 1.0 - band(0.015, 0.13, bc.y);
  float crossCrack = 1.0 - band(0.02, 0.09, abs(fract(p.y * 0.22 + fbm3(q * 0.12) * 1.4) - 0.5));
  // Soften per-column color tint toward dark mortar near Voronoi border so color transitions never alias
  float colTint = mix(0.35, bc.z, band(0.02, 0.12, bc.y));
  vec3 basDark = vec3(0.072, 0.078, 0.090);
  vec3 basMid  = vec3(0.165, 0.162, 0.156);
  vec3 basRust = vec3(0.275, 0.195, 0.138);
  vec3 capCol = mix(basDark, basMid, 0.25 + 0.65 * colTint);
  capCol = mix(capCol, basRust, band(0.45, 0.82, macro + 0.22 * colTint) * 0.50);
  // Subtle dry pale-olive highland lichen patches on outer caprock columns away from heavy mist
  float dryZone = band(14.0, 30.0, length(q - vec2(0.0, 36.0)));
  float lichen = dryZone * band(0.56, 0.80, fbm3(q * 0.55 + p.y * 0.35));
  capCol = mix(capCol, vec3(0.24, 0.26, 0.19), lichen * 0.34);
  capCol *= 1.0 - sat(colCrack * 0.38 + crossCrack * 0.20);

  // 2) Soft fractured wet laminated shale retreat face STRICTLY below CAP_BOT (irregular rock beds, zero sine corduroy!)
  float irrBed = fbm3(vec2(q.x * 0.08 + q.y * 0.07, p.y * 0.58));
  float rockFissure = ridge3(vec2(q.x * 0.22, p.y * 0.32));
  vec3 shaleDark = vec3(0.072, 0.078, 0.086);
  vec3 shaleBand = vec3(0.195, 0.168, 0.142);
  vec3 shaleCol = mix(shaleDark, shaleBand, band(0.28, 0.76, irrBed) * 0.72 + 0.28 * fine);
  shaleCol *= 0.82 + 0.28 * rockFissure;
  // Dark vertical seepage drips running down the wet shale walls below the caprock
  float drip = band(0.48, 0.78, fbm3(vec2(q.x * 0.55 + q.y * 0.45, p.y * 0.06)));
  shaleCol = mix(shaleCol, vec3(0.045, 0.050, 0.056), drip * 0.42);

  // 3) Upper hanging-valley alpine bedrock & heather slopes above CAP_TOP (clean natural alpine rock, ZERO shale stripes!)
  vec3 alpDark = vec3(0.14, 0.145, 0.15);
  vec3 alpGran = vec3(0.34, 0.32, 0.28);
  vec3 alpRock = mix(alpDark, alpGran, band(0.25, 0.78, fbm(q * 0.055 + p.y * 0.015)) * 0.75 + 0.25 * fine);

  // Fallen angular collapse boulders (weathered basalt blocks)
  vec3 bouldCol = mix(basDark * 1.1, basMid * 1.05, fine * 0.65 + macro * 0.35);

  vec3 col = mix(shaleCol, alpRock, aboveCap);
  col = mix(col, capCol, isCap);
  col = mix(col, bouldCol, isBoulder);

  // 4) Lush spray-fed emerald moss cushions & mottled alpine meadow heather on upward-facing surfaces
  float sprayZone = 1.0 - band(16.0, 50.0, length(q - POOL_CTR));
  float mossNoise = fbm(q * 0.18 + vec2(3.1, -1.7));
  float upMask = band(0.42, 0.82, N.y);
  float notSubmerged = band(0.22, 1.30, p.y);
  float mossMask = upMask * notSubmerged * band(0.24, 0.66, mossNoise + 0.24 * sprayZone) *
                   (1.0 - 0.88 * undercut);
  vec3 lushMoss    = mix(vec3(0.048, 0.135, 0.028), vec3(0.150, 0.255, 0.050), fbm3(q * 0.75));
  vec3 alpineHeath = mix(vec3(0.082, 0.142, 0.050), vec3(0.205, 0.195, 0.088), fbm(q * 0.075));
  vec3 greenCol = mix(alpineHeath, lushMoss, sat(sprayZone + isBoulder));
  col = mix(col, greenCol, sat(mossMask * 0.17));

  // 5) Credible water-contact & spray-zone wetness: smooth capillary dark wet splash collar (0..1.4 m above water)
  //    and submerged river-cobble bed texture below waterline!
  float wetSpray = sat(undercut * 1.18 + (1.0 - band(10.0, 26.0, length(q - vec2(0.0, 36.0)))) * (1.0 - band(19.0, 24.5, p.y)));
  float waterLineY = min(0.0, q.y - 6.0) * 0.045;
  float hAboveWater = p.y - waterLineY;
  float wetCollar = 1.0 - band(-0.10, 1.45 + 0.45 * fbm3(q * 0.65), hAboveWater);
  float wetUpper = (1.0 - band(4.2, 8.2, abs(q.x))) * band(34.0, 48.0, q.y) * (1.0 - band(22.0, 24.4, p.y));
  float wet = sat(max(wetSpray * 0.85, max(wetCollar, wetUpper)));
  // Submerged & splash-scoured cobble riverbed / bare wet rock near waterline (no moss underwater!)
  float scourBare = 1.0 - band(0.18, 0.78, hAboveWater);
  vec3 bedCob = basaltColumns(q / 0.55);
  vec3 riverCobble = mix(vec3(0.095, 0.100, 0.105), vec3(0.24, 0.21, 0.175), bedCob.z) * (0.78 + 0.28 * band(0.02, 0.22, bedCob.y));
  col = mix(col, mix(riverCobble, basDark, isBoulder * 0.65), scourBare * 0.82 * (1.0 - aboveCap));
  col *= mix(1.0, 0.50, wet);

  float grit = (vnoise(q * 5.2 + p.y * 3.4) - 0.5) * (1.0 - band(0.03, 0.35, footprint));
  // Rind loss and seepage along the fractured face
  vec3 b=p*vec3(1.4,2.2,1.4);
  float flake=fbmVol(b)+.35*(vnoise3(p*10.)-.5);
  float rust=band(.46,.77,flake+.34*(macro-.5));
  float runoff=fbm3(q*.83+vec2(.018,.03)*p.y);
  float mat=band(.59,.78,mossNoise+.29*sprayZone+.39*(flake-.55)+.39*(runoff-.5)+.38*(N.y-.55))*notSubmerged;
  mat*=band(.08,.62,N.y)*(1.-.8*undercut);
  float cushions=fbmVol(p*4.8)+.37*(vnoise3(p*22.)-.5);
  mat*=band(.32,.58,cushions+.38*(runoff-.49)+.23*(N.y-.8));
  col*=mix(vec3(.77,.77,.79),vec3(1.31,1.06,.87),rust);
  // Cleavage rind on exposed facets
  vec3 cleave=p*vec3(3.,5.,3.);
  cleave.y+=.53*p.x-.28*p.z;
  float patina=fbmVol(cleave)+.31*(vnoise3(p*23.)-.5);
  col*=1.+(.38+.33*isCap)*(patina-.5)*(1.-band(.03,.11,footprint));
  col*=1.-.5*band(.48,.72,runoff)*sprayZone;
  col=mix(col,mix(vec3(.048,.066,.018),vec3(.178,.187,.055),band(.42,.84,cushions)),mat);
  float wash=band(41.,45.,p.z)*band(19.,21.,p.y)*band(24.6,22.5,p.y-.36*flake)
    *band(8.,4.6,abs(p.x-2.6*sin((p.z-44.)*.045)));
  col=mix(col,mix(vec3(.053,.049,.048),vec3(.18,.16,.13),flake),wash);
  float sand=vnoise3(p*27.)-.5;
  if(footprint<.031){
    vec3 grain=p*vec3(46.,62.,41.);
    float tuft=vnoise3(grain)+.42*(vnoise3(grain*1.83)-.5);
    float chips=band(.42,.61,tuft+flake*.29-.16);
    col*=1.+(chips-.5)*(.45+.32*mat)*(1.-band(.009,.031,footprint));
  }
  return col * (.69+.58*flake+.26*grit+.48*sand*(1.-band(.011,.055,footprint)));
}

// --- Terrain-Bounded Recirculating Spray & Mist Plume (Beer-Lambert + Henyey-Greenstein) ---
float sampleSprayDensity(vec3 p, float phase, out float vortexUp) {
  vortexUp = 0.0;
  vec3 rel = p - vec3(0.0, 0.8, 36.2);
  float rHoriz = length(rel.xz*vec2(.82,1.));
  if (rHoriz > 23.0 || p.y < -0.2 || p.y > 21.0) return 0.0;

  // Strictly bounded by terrain SDF: fades to zero smoothly right against amphitheater walls & floor!
  float dTerr = mapTerrainFast(p);
  float wallBound = band(0.0, 2.2, dTerr);
  if (wallBound <= 0.001) return 0.0;

  // Toroidal recirculation vortex: billowing turbulent spray clouds erupting from impact boil and curling upward
  float ringR = 6.2;
  float dTor = length(vec2(rHoriz - ringR, (p.y - 4.6) * 0.82));
  float boilCore = exp(-sq(rHoriz / 6.6)) * exp(-sq(max(0.0, p.y - 1.0) / (2.95+.86*sin(rel.x*.63))));
  float plumeShell = exp(-sq(dTor / 7.2)) * band(-0.2, 1.8, p.y) * (1.0 - band(11.5, 18.8, p.y));
  float grottoMist = band(36.0, 44.0, p.z) * (1.0 - band(49.0, 56.0, p.z)) *
                     exp(-sq(p.x / 11.5)) * band(0.0, 3.0, p.y) * (1.0 - band(13.0, 18.0, p.y));

  float splash=exp(-sq((rHoriz-3.4)/2.7)-sq((p.y-1.5)/1.83));
  float envelope = sat(splash*.86+boilCore * 1.38 + plumeShell * 0.039 + grottoMist * 0.085);
  envelope*=band(.003,.036,envelope);

  // Seamless 3.0s toroidal recirculation streamlines (outward at base, upward along walls, curling back inward)
  vec2 radDir = (rHoriz > 0.05) ? (rel.xz / rHoriz) : vec2(0.0, -1.0);
  float vRadial=mix(1.,-.65,band(3.,8.,p.y));
  float vVert=mix(-.85,.95,band(2.,6.,rHoriz));
  vortexUp = sat(0.5 + 0.5 * vVert);
  vec3 flowVec = vec3(radDir.x * vRadial, vVert, radDir.y * vRadial);

  float p0 = fract(phase);
  float p1 = fract(phase + 0.5);
  float wb = sq(sin(PI*p0));
  // Higher-detail curled mist wisps (sharper cloud-like billow contrast instead of uniform soft haze!)
  vec3 q0 = p * 0.34 - (flowVec+vec3(.63,.37,0.)) * p0 * 1.44;
  vec3 q1 = p * 0.34 - (flowVec+vec3(.63,.37,0.)) * p1 * 1.44 + vec3(4.7, 2.3, -3.1);
  float turb = mix(fbmVol(q1), fbmVol(q0), wb);

  float floodBoost = mix(1.0, 1.38, step(0.5, uOpen));
  return envelope * band(.39,.68,turb+.21*(vnoise3(q0*2.9)-.5)*wb+.21*(vnoise3(q1*2.9)-.5)*(1.-wb)) * wallBound * .235 * floodBoost;
}

// --- Sky & Alpine Valley Atmosphere ---
vec3 sky(vec3 v, vec3 sun, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(.094,.23,.38);
  vec3 horizon = mix(vec3(0.66, 0.78, 0.88), vec3(0.98, 0.85, 0.68), pow(s, 2.5));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.46));
  c += vec3(0.44, 0.31, 0.16) * pow(s, 6.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.70, 1.32) + vec2(31.0, 14.0);
  float drift=.023*fract(phase);
  float cloud = 0.66 * fbm(q * 1.76 + vec2(drift, 0.0)) + 0.24 * fbm(q * 2.5 - vec2(0.0, drift)) + 0.10 * vnoise(q * 8.5);
  vec2 wind=q+vec2(.023/1.76,0.);
  float nextCloud=.66*fbm(wind*1.76+vec2(drift-.046,0.))+.24*fbm(q*2.5-vec2(0.,drift-.023))+.1*vnoise(q*8.5);
  cloud=mix(cloud,nextCloud,band(.12,.95,phase));
  float vapor = band(0.36, 0.62, cloud) * band(0.015, 0.18, y);
  vec3 cDark = mix(vec3(.35,.43,.52), vec3(0.80, 0.76, 0.72), pow(s, 2.5));
  vec3 cLit = vec3(1.25, 1.17, 1.03);
  c = mix(c, mix(cDark, cLit, band(0.44, 0.70, cloud) * (0.55 + 0.45 * pow(s, 2.0))), vapor * .66);
  c += vec3(0.52, 0.38, 0.20) * pow(s, 26.0) + vec3(2.8, 2.3, 1.7) * band(0.9996, 0.99995, s);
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

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT)
vec3 calcTerrainNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapTerrainFast(p + k.xyy * eps) +
    k.yyx * mapTerrainFast(p + k.yyx * eps) +
    k.yxy * mapTerrainFast(p + k.yxy * eps) +
    k.xxx * mapTerrainFast(p + k.xxx * eps)
  );
}

float calcShadow(vec3 p, vec3 sun) {
  float vis = 1.0;
  float t = 0.35;
  for (int i = 0; i < 44; i++) {
    vec3 a = p + sun * t;
    if (a.y > 140.0) break;
    float h = mapTerrainFast(a);
    vis = min(vis, sat(0.5 + 7.5 * h / max(t, 0.35)));
    if (vis < 0.006) break;
    t += clamp(h * 0.82, 0.28 + t * 0.06, 16.0);
    if (t > 240.0) break;
  }
  return vis;
}

vec2 raySphere(vec3 ro, vec3 rd, vec3 ctr, float rad) {
  vec3 oc = ro - ctr;
  float b = dot(oc, rd);
  float c = dot(oc, oc) - rad * rad;
  float d = b * b - c;
  if (d < 0.0) return vec2(1e9, -1e9);
  float s = sqrt(d);
  return vec2(-b - s, -b + s);
}

vec3 renderScene(vec2 samplePoint) {
  float phase = fract(uTime / 3.0);

  vec3 EYE     = vec3(10.2,  3.5, -3.4);
  vec3 LOOK    = vec3( -5.7, 10.2,  40.0);
  vec3 CLOSE   = vec3(13.2, 13.5,  21.5);
  vec3 CLOOK   = vec3(1.4, 16.6,  43.0);
  vec3 REVERSE = vec3( 5.8, 36.2,  59.5);
  vec3 RLOOK   = vec3(-1.0,  7.5,  14.0);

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

  vec2 uv = (2.0 * samplePoint - uResolution) / uResolution.y;
  float fovScale = wantClose ? 0.40 : 0.454;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  vec3 sunHero = normalize(vec3(-0.64, 0.72, -0.46));
  vec3 sun = sunHero;
  vec3 sunCol = vec3(2.16, 1.84, 1.42);
  vec3 skyAmb = vec3(.46,.605,.79);

  if (uLightMode == 2 || (uLightMode == 0 && uLight == 2)) {
    sun = normalize(vec3(0.88, 0.22, -0.42));
    sunCol = vec3(2.50, 1.58, 0.94);
    skyAmb = vec3(0.28, 0.38, 0.54);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(0.16, 0.32, 0.93));
    sunCol = vec3(2.50, 1.80, 1.16);
    skyAmb = vec3(0.30, 0.42, 0.58);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.25, 0.94, 0.22));
    sunCol = vec3(1.90, 1.85, 1.68);
    skyAmb = vec3(0.34, 0.46, 0.62);
  }

  const float FAR = 950.0;
  float t = 0.15, tPrev = 0.15;
  bool hit = false;
  int hitType = 0; // 0 = sky, 1 = rock/terrain, 3 = lower pool/stream, 4 = upper hanging channel
  int maxSteps = uReference ? 470 : 394;
  float stepMul = uReference ? 0.48 : 0.72;

  float hitUndercut = 0.0, hitCap = 0.0, hitBoulder = 0.0;
  for (int i = 0; i < 470; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > 190.0 && rd.y > 0.02) {
      t = FAR + 1.0;
      break;
    }

    float dRock = mapTerrainEx(p, hitUndercut, hitCap, hitBoulder);


    float dPool = 999.0;
    if (p.z < 47.0 && abs(p.x) < 22.0) {
      dPool = p.y - lowerWaterY(p.xz, phase);
    }
    // Upper hanging-valley river extends smoothly under its rocky banks (abs < 7.2) so terrain intersection defines the exact natural bank!
    float dUpperW=headwater(p,rd);
    float dScene = min(dRock, min(dPool, dUpperW));
    float hitEps = max(0.004, t * (uReference ? 0.00022 : 0.00045));
    if (dScene <= hitEps) {
      hit = true;
      if (dPool <= dRock && dPool <= dUpperW) hitType = 3;
      else if (dUpperW <= dRock) hitType = 4;
      else hitType = 1;
      break;
    }

    tPrev = t;
    float localMul = mix(0.82, stepMul, band(18.0, 75.0, t));
    float minStep = hitEps * 0.33;
    t += clamp(dScene * localMul, minStep, 16.0);
  }
  if (!hit && t < FAR) {
    vec3 pEnd = eye + t * rd;
    float dEnd = mapTerrainEx(pEnd, hitUndercut, hitCap, hitBoulder);
    if (dEnd < 0.65) {
      hit = true;
      hitType = 1;
    }
  }

  if (hit) {
    float a = tPrev, b = t;
    for (int k = 0; k < 5; k++) {
      float mid = 0.5 * (a + b);
      vec3 pm = eye + mid * rd;
      float uT, cT, bT;
      float dR = mapTerrainEx(pm, uT, cT, bT);

      float dP = (pm.z < 47.0 && abs(pm.x) < 22.0) ? (pm.y - lowerWaterY(pm.xz, phase)) : 999.0;
      float dU=headwater(pm,rd);
      if (min(dR, min(dP, dU)) > 0.0) a = mid;
      else b = mid;
    }
    t = b;
    vec3 pf = eye + t * rd;
    float dR = mapTerrainEx(pf, hitUndercut, hitCap, hitBoulder);

    float dP = (pf.z < 47.0 && abs(pf.x) < 22.0) ? (pf.y - lowerWaterY(pf.xz, phase)) : 999.0;
    float dU=headwater(pf,rd);
    if (dP <= dR + 0.02 && dP <= dU + 0.02) hitType = 3;
    else if (dU <= dR + 0.02) hitType = 4;
    else hitType = 1;
  }

  VegHit vh;
  traceVegetation(eye, rd, hit ? t : FAR, vh);
  bool hitVeg = (vh.species >= 0.0 && vh.t < (hit ? t : FAR));
  float tSolid = hitVeg ? vh.t : (hit ? t : FAR);

  vec3 color = sky(rd, sun, phase);

  if (hitVeg) {
    vec3 p = eye + vh.t * rd;
    float vis = calcShadow(p + vec3(0.0, 0.35, 0.0), sun);
    float nd = sat(dot(vh.N, sun));
    float backLit = pow(sat(dot(rd, sun)), 3.0) * 0.45 * vis;
    color = vh.albedo * (skyAmb * (0.58 + 0.42 * vh.N.y) + sunCol * (nd * vis + backLit));

    if (uDebug == 1) {
      color = vec3(0.18, 0.72, 0.34) * (0.5 + 0.5 * nd);
    } else if (uDebug == 2) {
      color = vec3(0.12, 0.94, 0.36) * (0.55 + 0.45 * vh.age);
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.001, t / uResolution.y);

    if (hitType == 1) {
      float eps = max(0.006, footprint * 0.58);
      vec3 N = calcTerrainNormal(p, eps);
      vec3 albedo = rockMaterial(p, N, hitUndercut, hitCap, hitBoulder, footprint);

      float fade = 1.0 - band(0.026, 0.11, footprint);
      if (fade > 0.01) {
        vec3 b=p*vec3(9.5,13.5,9.5);
        vec3 bump=vec3(vnoise3(b),vnoise3(b+23.),vnoise3(b-17.))-.5;
        N=normalize(N+fade*(.44+.33*hitBoulder)*bump);
      }

      float vis = calcShadow(p + N * 0.25, sun);
      float nd = max(dot(N, sun), 0.0);
      float poolGlow = (1.0 - band(10.0, 38.0, length(p.xz - vec2(0.0, 34.0)))) *
                       (1.0 - band(4.0, 22.5, p.y)) * (0.52 + 0.48 * sat(-N.y + 0.4));
      vec3 bounceCol = vec3(0.14, 0.32, 0.35) * poolGlow * 0.92 + vec3(.113,.129,.14);
      float ao = sat(0.46 + 0.54 * N.y) * (1.0 - 0.26 * hitUndercut);
      float contact=sat(mapTerrainFast(p+N*.46)/.196);
      float hollow=sat(mapTerrainFast(p+N*2.)/.84);
      vec3 illum = skyAmb * ao + bounceCol + sunCol * nd * vis;
      color = albedo * illum * (.33+.37*contact+.30*hollow);

      float wetZone = sat(hitUndercut + (1.0 - band(0.0, 2.0, p.y)) + (1.0 - band(14.0, 28.0, length(p.xz - vec2(0.0, 36.0)))) * 0.65);
      vec3 hv = normalize(sun - rd);
      color += sunCol * pow(max(dot(N, hv), 0.0), 54.0) * (.016 + .084 * wetZone) * vis;

      if (uDebug == 1) {
        float shade = 0.44 + 0.56 * max(dot(N, sun), 0.0);
        vec3 baseD = vec3(0.36, 0.42, 0.48);
        baseD = mix(baseD, vec3(0.95, 0.68, 0.12), hitCap);
        float isLip = hitCap * (1.0 - band(5.5, 9.5, abs(p.x))) * (1.0 - band(1.5, 5.5, abs(p.z - lipZ(p.x))));
        baseD = mix(baseD, vec3(1.0, 0.96, 0.42), isLip);
        baseD = mix(baseD, vec3(0.72, 0.14, 0.88), sat(hitUndercut * 1.15));
        baseD = mix(baseD, vec3(0.88, 0.38, 0.16), hitBoulder);
        color = baseD * shade;
      } else if (uDebug == 2) {
        float elevLine = 1.0 - band(0.0, 0.14, abs(fract(p.y / 2.5) - 0.5) * 2.5);
        vec3 normCol = N * 0.5 + 0.5;
        color = mix(normCol * 0.80, vec3(0.05, 0.05, 0.06), elevLine * 0.65);
        float overhang = band(0.02, -0.25, N.y);
        color = mix(color, vec3(1.0, 0.18, 0.72), overhang * 0.75);
      }
    } else {
      float p0 = fract(phase);
      float p1 = fract(phase + 0.5);
      float wb = sq(sin(PI*p0));
      float vis = calcShadow(p + vec3(0.0, 0.25, 0.0), sun);

      vec3 wn;
      float foam = 0.0;
      float depth = 2.4;

      if (hitType == 3) {
        vec2 relB = p.xz - vec2(0.0, 36.2);
        float boilR = length(relB);
        vec2 outDir = (boilR > 0.1) ? (relB / boilR) : vec2(0.0, -1.0);
        vec2 flowDir = mix(vec2(0.0, -1.0), outDir, band(4.0, 16.0, p.z));
        vec2 u0 = p.xz * 1.48 - flowDir * p0 * 4.6;
        vec2 u1 = p.xz * 1.48 - flowDir * p1 * 4.6 + vec2(5.1, 3.7);
        float r0 = fbm3(u0) - 0.5;
        float r1 = fbm3(u1) - 0.5;
        float rx0 = fbm3(u0 + vec2(0.18, 0.0)) - 0.5;
        float rx1 = fbm3(u1 + vec2(0.18, 0.0)) - 0.5;
        float rz0 = fbm3(u0 + vec2(0.0, 0.18)) - 0.5;
        float rz1 = fbm3(u1 + vec2(0.0, 0.18)) - 0.5;
        float ringWave = 0.09 * cos(boilR * 2.2 - TAU * phase * 2.0) * exp(-boilR * 0.085);
        wn = normalize(vec3(mix(rx1 - r1, rx0 - r0, wb) * .72 + outDir.x * ringWave,
                            1.0,
                            mix(rz1 - r1, rz0 - r0, wb) * .72 + outDir.y * ringWave));

        // Aerated white water strictly from hydraulic turbulence (impact boil, radial eddies, outlet riffle) — NO glowing shoreline foam ring!
        float boilFoam = exp(-sq((boilR+2.4*mix(r1,r0,wb)) / 7.9));
        float swirl=mix(fbm3(u1+3.*r1),fbm3(u0+3.*r0),wb);
        float radialStreaks = band(.58,.73,swirl*.74+.26*mix(r1+.5,r0+.5,wb)) *
                              (exp(-sq(boilR / 15.0)) * 0.85 + exp(-sq((p.z - 7.5) / 5.5)) * 0.55);
        foam = sat(boilFoam * (.12+1.68*swirl) + radialStreaks);
        depth = max(0.05, 4.6 * exp(-sq(boilR / 14.0)) + 0.85);
      } else {
        vec2 u0 = vec2(p.x * 1.58, p.z * 1.13 + p0 * 10.8);
        vec2 u1 = vec2(p.x * 1.58 + 3.1, p.z * 1.13 + p1 * 10.8);
        float r0 = fbm3(u0) - 0.5;
        float r1 = fbm3(u1) - 0.5;
        float rx0 = fbm3(u0 + vec2(0.2, 0.0)) - 0.5;
        float rx1 = fbm3(u1 + vec2(0.2, 0.0)) - 0.5;
        wn = normalize(vec3(mix(rx1 - r1, rx0 - r0, wb) * 1.65,
                            1.0,
                            0.18 * cos(p.z * 1.5 + TAU * phase * 2.0) + mix(r1, r0, wb) * 0.75));
        float rapids = band(0.48, 0.80, mix(fbm3(u1 * 1.4), fbm3(u0 * 1.4), wb));
        float lipAccel = band(50.0, 44.6, p.z);
        foam = sat(lipAccel * (.13+.28*band(.29,.76,mix(r1,r0,wb)+.5)) + rapids * (0.24 + 0.42 * lipAccel));
        depth = 1.25;
      }

      // True refracted underwater raymarch into the actual 3D terrain SDF!
      // Reveals submerged boulder skirts, cobble toe shelves & riverbed continuously through shallow Beer-Lambert water!
      vec3 refr = normalize(refract(rd, wn, 0.75));
      float subT = 0.08;
      float uSub = 0.0, cSub = 0.0, bSub = 0.0;
      bool hitSub = false;
      for (int si = 0; si < 14; si++) {
        vec3 sp = p + refr * subT;
        float ds = mapTerrainEx(sp, uSub, cSub, bSub);
        if (ds <= 0.03) {
          hitSub = true;
          break;
        }
        subT += clamp(ds * 1.25, 0.08, 0.85);
        if (subT > 6.0) break;
      }
      float pathDepth = hitSub ? subT : 5.5;
      vec3 subCol = vec3(.016,.082,.084) * (skyAmb * 1.35 + sunCol * (0.24 + 0.59 * vis));
      if (hitSub) {
        vec3 sp = p + refr * subT;
        vec3 sN = calcTerrainNormal(sp, max(0.06, footprint * 1.1));
        vec3 sAlb = rockMaterial(sp, sN, uSub, cSub, bSub, footprint * 1.5);
        float caust = 0.85 + 0.28 * vnoise(sp.xz * 2.4 + wn.xz * 3.5) * (1.0 - band(0.4, 2.8, pathDepth));
        float sNd = max(dot(sN, sun), 0.0);
        subCol = sAlb * (skyAmb * (0.48 + 0.52 * sN.y) + sunCol * sNd * vis * caust);
      }

      vec3 refl = reflect(rd, wn);
      vec3 reflected = mix(vec3(.09,.115,.12),sky(refl,sun,phase),band(.12,.66,refl.y));
      float rt = 0.8;
      for (int ri = 0; ri < 28; ri++) {
        vec3 rp = p + refl * rt;
        if (rp.y > 46.0) break;
        float uT, cT, bT;
        float dr = mapTerrainEx(rp, uT, cT, bT);
        if (dr < 0.22) {
          vec3 rn = calcTerrainNormal(rp, 0.45);
          reflected = rockMaterial(rp, rn, uT, cT, bT, footprint * 2.5) *
                      (skyAmb * (0.48 + 0.52 * rn.y) + sunCol * max(0.0, dot(rn, sun)) * 0.85);
          break;
        }
        rt += clamp(dr * 0.9, 0.55, 8.0);
        if (rt > 80.0) break;
      }

      // Physical wavelength-dependent Beer-Lambert underwater transmission + smooth zero-depth shoreline fade!
      // Broad reflected cascade broken up by capillary slopes
      if(hitType==3 && refl.z>.01){
        vec3 a=p+refl*max(0.,(39.-p.z)/refl.z);
        reflected=mix(reflected,vec3(.67,.79,.83),band(6.,2.,abs(a.x))*band(24.,19.,a.y)*band(-.5,1.,a.y));
      }
      vec3 transW = exp(-pathDepth * vec3(1.10, 0.40, 0.34));
      vec3 deepTint = vec3(.016,.082,.084) * (skyAmb * 1.35 + sunCol * (0.36 + 0.60 * vis));
      vec3 waterBody = subCol * transW + deepTint * (1.0 - transW);

      float edgeSoft = band(0.04, 0.55, pathDepth);
      float fres = (0.036 + 0.71 * pow(1.0 - sat(dot(-rd, wn)), 5.0)) * (0.25 + 0.75 * edgeSoft);
      float spec = pow(max(dot(refl, sun), 0.0), 260.0) * vis * 1.65 * edgeSoft;
      color = mix(waterBody, reflected * (0.52 + 0.27 * vis), fres) + sunCol * spec;
      vec3 foamCol = vec3(0.92, 0.95, 0.98) * (skyAmb * 0.95 + sunCol * (0.14 + 0.44 * vis));
      // Modulate foam by edgeSoft so zero glowing foam ring forms at shallow quiet margins!
      color = mix(color, foamCol, sat(foam * 0.84 * band(0.15, 0.75, pathDepth)));
      color = mix(subCol, color, band(0.02, 0.22, pathDepth));
      if(hitType==4)color=mix(color,vec3(.175,.397,.422)*(.62+foam),.66*band(48.,44.8,p.z));

      if (uDebug == 1) {
        float boilR = length(p.xz - vec2(0.0, 36.2));
        float wave = 0.55 + 0.45 * cos(boilR * 1.6 - TAU * phase * 2.0);
        color = mix(vec3(0.06, 0.48, 0.72), vec3(0.96, 1.0, 1.0), sat(exp(-sq(boilR / 7.5)) + wave * 0.35));
      } else if (uDebug == 2) {
        color = vec3(0.08, 0.42, 0.85) * (0.55 + 0.45 * sat(depth / 4.0));
      }
    }
  } else if (uDebug == 2) {
    color = vec3(0.14, 0.16, 0.20);
  }

  tSolid=torrent(eye,rd,tSolid,phase,color);
  // --- Volumetric Beer-Lambert Recirculating Spray Plume Strictly Bounded by Terrain & tSolid ---
  vec2 spBounds = raySphere(eye, rd, vec3(0.0, 6.5, 36.5), 24.5);
  float tNear = max(0.25, spBounds.x);
  float tFar  = min(tSolid, spBounds.y);
  if (tFar > tNear) {
    int vSteps = uReference ? 84 : 64;
    float dt = (tFar - tNear) / float(vSteps);

    float trans = 1.0;
    vec3 mistAccum = vec3(0.0);
    float diagRecirc = 0.0;
    float diagOpt = 0.0;

    float cosTheta = dot(rd, sun);
    float g = 0.58;
    float hg = (1.0 - g * g) / (4.0 * PI * pow(max(1.0 + g * g - 2.0 * g * cosTheta, 0.05), 1.5));
    float phaseScatter = 0.46 + 1.55 * sat(hg);

    float tv = tNear + 0.5 * dt;
    for (int s = 0; s < 84; s++) {
      if (s >= vSteps || tv >= tFar || trans < 0.02) break;
      vec3 vp = eye + tv * rd;
      float vUp;
      float dens = sampleSprayDensity(vp, phase, vUp);
      if (dens > 0.0001) {
        float sunVis = sat(0.32 + 0.68 * band(-0.5, 4.0, mapTerrainFast(vp + sun * 5.5)));
        float dummyUp;
        float sunDens = sampleSprayDensity(vp + sun * 3.8, phase, dummyUp);
        float beerSun = exp(-sunDens * 5.8) * sunVis;

        vec3 mistCol = skyAmb * .87 + sunCol * beerSun * phaseScatter * .56;
        if (uLightMode == 1) dens *= 0.55;
        float stepExt = exp(-dens * dt);
        mistAccum += trans * (1.0 - stepExt) * mistCol;
        diagRecirc += trans * (1.0 - stepExt) * vUp;
        diagOpt += trans * (1.0 - stepExt);
        trans *= stepExt;
      }
      tv += dt;
    }

    if (uDebug == 0) {
      color = color * trans + mistAccum;
    } else if (uDebug == 1) {
      vec3 vCol = mix(vec3(0.10, 0.85, 0.95), vec3(0.18, 0.98, 0.42), sat(diagRecirc / max(diagOpt, 0.01)));
      color = mix(color, vCol, sat(diagOpt * 1.35));
    } else if (uDebug == 2) {
      color = mix(color, vec3(1.0, 0.92, 0.35), sat(diagOpt * 1.45));
    }
  }

  if (uDebug == 0 && (hit || hitVeg)) {
    float haze=1.-exp(-tSolid/1470.-max(tSolid-58.,0.)/175.);
    vec3 fogCol = mix(sky(vec3(rd.x, 0.05, rd.z), sun, phase) * 0.92, vec3(0.68, 0.78, 0.84), 0.25);
    color = mix(color, fogCol, haze);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  if (uLightMode == 1) {
    float lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(lum);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1) {
    outCol = vec3(outCol.r);
  }
  return outCol;
}
void main(){
  vec2 offset=vec2(.23,.24);
  vec3 a=renderScene(gl_FragCoord.xy-offset);
  vec3 b=renderScene(gl_FragCoord.xy+offset);
  fragColor=vec4(.5*(a+b),1.);
}
