#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-64-tombolo-wave-shadow
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Twin-pocket beach and island tombolo formed by opposing wave shadows and diffraction.
// Steep, craggy intact bedrock headlands, rolling coastal hinterland hills, and a peaked
// cliffed offshore island frame twin curved pocket beaches; opposing ocean swell diffracts
// around both island shoulders, shoals over submerged crescentic sandbars with visible
// wavelength compression, and converges in the leeward wave shadow to build a flared cuspate
// sand tombolo with glistening wet swash margins without flattening the rocky headlands.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = mean tide (slender neck + turquoise shoals); > 0.5 = low spring tide bar exposure (-0.95 m)
uniform int uLightMode;   // 0 = Hero/uLight, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero headland overlook, 1 = Close-up tombolo neck & opposing swash
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (island flank looking back toward mainland headlands)
uniform int uLight;       // 0 = Default sun, 1 = High sun, 2 = Grazing sun (when uLightMode == 0)
uniform int uDebug;       // 0 = Beauty, 1 = Opposing wave shadow & diffracted crests, 2 = Shoaling bathymetry & bar exposure
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 1600.0;
const float HAZE = 4100.0;

// Island diffraction pivot tips (west and east rocky shoulders of the offshore tied island)
const vec2 TIP_W = vec2(-35.0, 94.0);
const vec2 TIP_E = vec2( 42.0, 96.0);

// Camera presets (world metres, +Y up)
const vec3 EYE     = vec3(-71., 81., -46.);
const vec3 LOOK    = vec3(-6., 1., 36.);
const vec3 CLOSE   = vec3(-14., 9.6, -7.);
const vec3 CLOOK   = vec3(3., .2, 16.);
const vec3 REVERSE = vec3(48.0, 44.0, 78.0);
const vec3 RLOOK   = vec3(-6.0, 5.5, -38.0);

// Sun directions
const vec3 SUN_HERO    = vec3(0.91, 0.48, 0.139);
const vec3 SUN_HIGH    = vec3(0.32, 0.88, -0.34);
const vec3 SUN_GRAZING = vec3(0.92, 0.14, -0.36);
const vec3 SUN_BACKLIT = vec3(-0.18, 0.23, 0.95);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return a<b ? smoothstep(a,b,x) : 1.0-smoothstep(b,a,x); }

float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float smax(float a, float b, float k) {
  return -smin(-a, -b, k);
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);

float fbm(vec2 p) {
  float s = 0.54 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -9.4);
  s += 0.27 * vnoise(p);
  p = R2 * p * 2.05 + vec2(-11.3, 14.7);
  s += 0.13 * vnoise(p);
  p = R2 * p * 2.02 + vec2(5.9, -13.2);
  s += 0.06 * vnoise(p);
  return s;
}

float fbm2(vec2 p) {
  return 0.66 * vnoise(p) + 0.34 * vnoise(R2 * p * 2.07 + vec2(13.2, -7.8));
}

// C1-smooth geological ridge (prevents sharp polygonal abs() crease lines across cliff faces!)
float sridge(float x) {
  float d = 2.0 * x - 1.0;
  return 1.0 - sqrt(d * d + 0.045);
}

float ridge2(vec2 p) {
  return sridge(fbm2(p));
}

float ridge3(vec2 p) {
  float r = 0.56 * sridge(vnoise(p));
  p = R2 * p * 2.07 + vec2(8.3, -4.9);
  r += 0.29 * sridge(vnoise(p));
  p = R2 * p * 2.04 + vec2(-6.7, 11.2);
  r += 0.15 * sridge(vnoise(p));
  return r;
}

float animPhase() {
  return fract(uTime / 3.0) * TAU;
}

float tideDatum() {
  return uOpen > 0.5 ? -0.95 : 0.0;
}

// --- Opposing Wave-Shadow & Diffraction Energy Model ---
void evalWaveShadow(vec2 p, out float eWest, out float eEast, out float shadowCalm) {
  vec2 dW = p - TIP_W;
  float angW = atan(dW.x, max(-dW.y, 1.0));
  float leeMaskW = band(110.0, 84.0, p.y);
  eWest = mix(1.0, 1.0 - band(-0.18, 0.70, angW), leeMaskW);
  eWest *= mix(1.0, 0.72 + 0.28 * exp(-max(-dW.y, 0.0) / 145.0), leeMaskW);

  vec2 dE = p - TIP_E;
  float angE = atan(-dE.x, max(-dE.y, 1.0));
  float leeMaskE = band(112.0, 86.0, p.y);
  eEast = mix(1.0, 1.0 - band(-0.18, 0.70, angE), leeMaskE);
  eEast *= mix(1.0, 0.72 + 0.28 * exp(-max(-dE.y, 0.0) / 145.0), leeMaskE);

  float headShelterW = 1.0 - 0.34 * exp(-sq(length((p - vec2(-44.0, -44.0)) / vec2(26.0, 22.0))));
  float headShelterE = 1.0 - 0.34 * exp(-sq(length((p - vec2( 48.0, -40.0)) / vec2(26.0, 22.0))));
  eWest *= headShelterW;
  eEast *= headShelterE;

  float totalE = max(eWest, eEast);
  float opposingBalance = 1.0 - sat(abs(eWest - eEast) * 1.45);
  float corridorZ = band(-82.0, -44.0, p.y) * (1.0 - band(70.0, 100.0, p.y));
  shadowCalm = sat((1.0 - totalE * 0.92) * 0.72 + opposingBalance * (1.0 - 0.5 * (eWest + eEast)) * 0.65) * corridorZ;
}

// Sculpt craggy coastal bedrock headlands with broad connected shoulders, wave-cut rock-platform toes,
// and bold justified sea cliffs (NEVER pinched witch-hat tips or disconnected cookie-cutter cliff cuts!)
float rockyMassif(float signedDist, vec2 p, float baseCliffH, float peakH, float seed) {
  vec2 fault=mat2(.91,.41,-.41,.91)*p;
  float joints=fbm(fault*vec2(.105,.043)+seed);
  signedDist+=11.*(joints-.5)+2.5*(ridge3(fault*vec2(.21,.078))-.66);
  float inside = max(-signedDist, 0.0);
  // Broad submerged-to-intertidal wave-cut rock platform & boulder reef toe extending 14 m seaward of the cliff foot
  float reefToe   = band(18.0, -2.0, signedDist) * (7.2 + 1.4 * fbm2(p * 0.08 + seed));
  // Bold true sea-cliff wall rising from the rock-platform toe up to broad connected coastal shoulders
  float cliffWall = band(4.5, -15.5, signedDist) * baseCliffH;

  float fineCrag   = fbm(p * 0.088 + vec2(-seed * 1.3, seed));
  // Broad rounded-craggy upland shoulder profile (saturates smoothly into wide connected ridges, zero narrow pinched peak!)
  float shoulder = peakH * (1.0 - exp(-inside * 0.036)) * (0.72 + 0.28 * fbm(p * 0.028 + vec2(seed, -seed * 0.7)));
  float cliffFace = 4.0 * band(6.0, -10.0, signedDist) * (1.0 - band(-6.0, -24.0, signedDist));
  float buttress = cliffFace * (2.4 * (fineCrag - 0.48) + 1.10 * (ridge2(p * 0.16 + seed) - 0.5));
  float ramp=band(18.,2.,signedDist)*band(-13.,-2.,signedDist);
  float scree=band(.28,.76,fbm(fault*.19+seed))*ramp;
  float talus=(2.4+4.1*ridge2(fault*.38))*scree;
  return -9.4 + reefToe + cliffWall + shoulder + buttress*.68+talus;
}

// --- Intact High-Relief Craggy Bedrock Headlands, Rolling Mainland Hinterland & Broad-Shouldered Offshore Island ---
// Broken slabs are embedded in the beach and wave-cut shelf.
float slab(vec2 p){
  vec2 cell=floor(p);
  float a=hash(cell),b=hash(cell+81.);
  vec2 d=fract(p)-.5+.27*(vec2(a,b)-.5);
  float phi=1.8*(hash(cell+38.)-.5);
  d=mat2(cos(phi),sin(phi),-sin(phi),cos(phi))*d;
  d.y*=1.15+.74*b;
  float skin=max(max(abs(d.x),abs(d.y)),.72*abs(d.x+d.y));
  float radius=.12+.194*a;
  return max(0.,min((radius-skin)*3.6,radius+.25*d.y-.42*d.x));
}
float bedrockHeight(vec2 p) {
  float macro = fbm2(p * 0.015);
  float seaFloor = -5.6 - 5.2 * band(-40.0, 155.0, p.y) - 0.9 * (macro - 0.5);

  // 1. West Mainland Headland (broad connected rocky shoulders + wave-cut reef toe framing West pocket bay)
  vec2 qW = p - vec2(-98.0, -72.0);
  float dW = length(qW * vec2(0.76, 0.84)) - 42.0 + 8.0 * (macro - 0.5);
  float noseW = length((p - vec2(-62.0, -24.0)) * vec2(1.02, 0.74)) - 17.0 + 4.0 * (macro - 0.5);
  float headW = rockyMassif(smin(dW, noseW, 16.0), p, 16.5, 22.0, 1.4);

  // 2. East Mainland Headland (bold steep craggy promontory with broad rocky coastal shoulder)
  vec2 qE = p - vec2(96.0, -64.0);
  float dE = length(qE * vec2(0.74, 0.84)) - 45.0 + 8.0 * (fbm2(p * 0.016 + 4.0) - 0.5);
  float noseE = length((p - vec2(60.0, -16.0)) * vec2(0.98, 0.74)) - 19.0 + 4.0 * (macro - 0.5);
  float headE = rockyMassif(smin(dE, noseE, 16.0), p, 17.5, 24.0, 4.7);

  // 3. Curved Mainland Back-Bay Coastal Cliff Wall + Rolling Coastal Hinterland Hills
  float coveLine = -76.0 - 15.0 * exp(-sq(p.x / 54.0)) + 7.5 * (macro - 0.5);
  float dBack = p.y - coveLine;
  float backCliff = rockyMassif(dBack, p, 15.5, 19.0, 8.2);
  float inlandFactor = band(-92.0, -240.0, p.y);
  float inlandHills = inlandFactor * (22.0 * fbm(p * 0.0045 + vec2(3.1, -2.2)) +
                                      28.0 * ridge3(p * 0.0052 + vec2(-4.4, 1.7)) +
                                      10.0 * band(-180.0, -450.0, p.y));
  backCliff += inlandHills;

  // 4. Broad-Shouldered Cliffed Offshore Tied Island at (4, 102) with connected western/eastern rocky toes & broad ridge crown
  vec2 qI = p - vec2(4.0, 102.0);
  float angI = atan(qI.y, qI.x+1e-6);
  float islR = 34.5 + 7.5 * sin(angI * 2.0 + 0.4) + 3.2 * cos(angI * 3.0 - 0.5) + 5.0 * (macro - 0.5);
  // Broad connected rocky shoulder spurs extending West-NW and East-SE so the island anchors naturally into the sea
  float dIslCore = length(qI * vec2(0.82, 1.12)) - islR;
  float dWestToe = length((p - vec2(-34.0, 114.0)) * vec2(0.72, 1.05)) - 18.0 + 3.0 * (macro - 0.5);
  float dEastToe = length((p - vec2( 46.0, 109.0)) * vec2(0.75, 1.02)) - 10.5 + 3.0 * (macro - 0.5);
  float dIsl = smin(dIslCore, smin(dWestToe, dEastToe, 14.0), 16.0);
  float island = rockyMassif(dIsl, p, 8.5, 26.0, 11.5);
  // Broad asymmetric headland ridge crown (twin broad connected coastal shoulders — zero pinched tip!)
  float knollW = 14.6 * exp(-sq(length((p - vec2(-12.0, 105.0)) / vec2(19.0, 24.0))));
  float knollE = 4.8 * exp(-sq(length((p - vec2( 16.0, 102.0)) / vec2(26.0, 19.0))));
  float ridgeCrown = smax(knollW, knollE, 2.2) * (0.78 + 0.28 * fbm(p * 0.030 + vec2(1.2, 2.7)));
  island += (ridgeCrown+10.*(fbm(p*.067)-.5)) * band(8.0, -10.0, dIslCore);
  // Broad leeward rocky talus apron strictly localized to the southern island toe (never lifting bay seabed!)
  float leeApron = 3.2 * exp(-sq(length((p - vec2(4.0, 74.0)) / vec2(26.0, 11.0)))) * (0.6 + 0.4 * fbm2(p * 0.11));
  island += leeApron * band(18.0, -2.0, dIslCore);
  // A weakened shear zone cuts across the western end of a resistant cap.
  float cut=p.x+.38*(p.y-94.)+21.+4.*(fbm(p*.083)-.5);
  island-=13.*exp(-sq(cut/6.3))*band(-2.,15.,island);
  float cap=22.+.14*(p.x+7.)+3.*fbm(p*.06);
  island=smin(cap,island,5.);
  float spur=length((p-vec2(21.,74.))*vec2(.75,1.4))-10.;
  island=smax(island,rockyMassif(spur,p,10.,12.,8.),2.);
  island-=4.*band(9.,-11.,p.x)*band(87.,69.,p.y);

  // 5. Connected Seaward Rock Reef & Skerry Buttress off NW shoulder (broad base, never a floating smooth gumdrop)
  float dStack = length((p - vec2(-69.0, 120.0)) * vec2(0.85, 0.95)) - 10.5 + 2.6 * (ridge2(p * 0.075) - 0.5);
  float stack = rockyMassif(dStack, p, 12.0, 6.0, 15.1);

  float rock = max(seaFloor, headW);
  rock = max(rock, headE);
  rock = max(rock, backCliff);
  rock = max(rock, island);
  rock = max(rock, stack);

  // Crisp fractured geological crag micro-relief on steep rock outcrops
  float cragNear = 1.0 - band(-140.0, -260.0, p.y);
  // Dipping beds erode at different rates. Offset each contact along strike.
  float dip=rock+.36*p.x-.16*p.y+1.7*fbm2(p*.105);
  float exposure=band(-1.,4.,rock)*cragNear*band(-230.,-85.,p.y);
  float ledge=(.78*(ridge2(vec2(dot(p,vec2(.54,.85))*.43,dip*.8))-.56)
    +1.55*(fbm2(p*.68)-.5)+1.5*(ridge2(p*.27)-.6))*exposure;
  float cover=band(-200.,-90.,p.y)*band(8.,16.,rock)*band(.23,.48,fbm(p*.099+7.));
  float hummock=cover*(.24+.53*band(.32,.72,fbm2(p*1.85))+.29*ridge2(p*4.));
  return rock + ledge*(1.-.86*cover)+hummock*.64;
}

// --- Depositional Sand Body: Cuspate Tombolo Neck + Twin Pocket Beaches + Submerged Shoaling Bars ---
float depositionalSandHeight(vec2 p, float eW, float eE, float shadowCalm) {
  float macro = fbm2(p * 0.025 + vec2(3.1, -2.4));
  float fine  = fbm2(p * 0.11);

  float z=p.y;
  float spineX=1.5+5.7*sin((z-6.)*.059)-.085*(z-15.)+2.6*(macro-.5);
  float dx=length(vec2(p.x-spineX,2.));
  float neck=5.6+mix(.0075,.0045,band(4.,40.,z))*sq(z-15.)+3.6*(macro-.5)+3.7*exp(-sq((z-58.)/9.));
  float edge=neck-dx;
  edge+=.84*(fbm2(vec2(.14*p.x,.36*p.y))-.5);
  edge+=band(32.,68.,z)*band(0.,-7.,p.x)*5.;
  float crown=.82+.85*band(4.,-32.,z)+.44*shadowCalm;
  float shoulder=smin(edge,0.,2.);
  float neckH=crown*(1.-exp(-smax(edge,0.,2.)*.16))+.135*shoulder;
  neckH-=.078*exp(-sq(edge/2.))*fbm2(p*.73);
  float pocket=(-40.-z+.003*sq(min(abs(p.x),70.)))*.12;
  float sandH=smax(neckH,pocket,2.);
  sandH=smin(sandH,2.4+macro,.9);
  sandH=min(sandH,(79.-z)*.24);
  float shoal=exp(-sq((edge+13.+5.*macro)/5.))*band(-46.,0.,z)*band(69.,28.,z);
  sandH+=shoal*(1.45-.55*abs(eW-eE))+.19*(fine-.5)+.28*(macro-.5);
  sandH=max(sandH,-8.);
  return sandH;
}

float swashDeposit(vec2 p,float h){
  float west=band(1.,-4.,p.x);
  float pocket=fbm(p*vec2(.22,.114)+6.);
  float fan=band(.27,.71,pocket+.27*west);
  float height=h+.31*(fbm(p*.42)-.5)+.38*(pocket-.5);
  float ridge=.47+.24*west+.17*(fbm(p*.12)-.5);
  return band(.13+.24*fan,.015,abs(height-ridge))*fan*
         band(.26,.64,fbm(R2*p*vec2(.72,.31))+west*.12);
}
float shingle(vec2 p){
  vec2 q=p+.13*vec2(fbm(p*2.),fbm(p*2.+8.));
  float cobbles=slab(q*1.62);
  float grit=slab(R2*q*4.35+9.);
  float stones=slab(R2*R2*q*2.8);
  float size=band(.31,.65,fbm(p*.67));
  return max(cobbles*size*1.63,max(1.24*stones,.89*grit))+.26*fbm(p*9.);
}

struct TomboloData {
  float h;
  float rockH;
  float sandH;
  float sandMask;
  float eWest;
  float eEast;
  float shadowCalm;
  float grassMask;
};

TomboloData evalTombolo(vec2 p) {
  TomboloData td;
  evalWaveShadow(p, td.eWest, td.eEast, td.shadowCalm);
  td.rockH = bedrockHeight(p);
  td.sandH = depositionalSandHeight(p, td.eWest, td.eEast, td.shadowCalm);

  // Soft sedimentary fillet (0.33 m) where sand banks gently up rocky toes while preserving 100% of steep upper cliff relief
  float apron=band(-7.,-.7,td.rockH)*band(5.,.3,td.rockH);
  float fall=apron*band(.29,.65,fbm(p*.17))*(1.-band(10.,22.,td.sandH));
  if(fall>.005){
    float rubble=max(6.7*slab(R2*p/4.9),2.1*slab(p/1.9+41.));
    float toe=td.sandH-.56+fall*(rubble+.48*ridge2(p*1.42));
    td.rockH=mix(td.rockH,max(td.rockH,toe),band(.015,.28,fall));
  }
  td.h=smax(td.rockH,td.sandH,.33);
  td.sandMask = band(-.22, .13, td.sandH - td.rockH);

  // Sparse coastal marram grass tufts rooted on widest dry upper sand berms (above 1.08 m)
  float dryBerm = band(1.03, 1.39, td.sandH) * td.sandMask;
  vec2 dune=R2*p*vec2(.73,1.32)+1.3*fbm2(.52*p);
  float grassClump=band(.36,.6,fbm(p*.18+vec2(5.,-3.))+.29*(fbm(dune)-.5));
  td.grassMask=dryBerm*grassClump*(.36+.92*fbm(dune*2.8));
  float tufts=band(.28,.76,fbm2(dune*1.25));
  td.h+=td.grassMask*(.15+.36*tufts+.13*ridge2(dune*2.1))+.046*dryBerm*fbm(p*5.);
  // Swash sorts coarse shingle into patchy strands below the dune foot.
  float strand=swashDeposit(p,td.sandH)*td.sandMask;
  td.h+=strand*.071*band(.14,.78,shingle(p));
  return td;
}

float terrainHeight(vec2 p) {
  return evalTombolo(p).h;
}

// --- Opposing Diffracted & Shoaling Ocean Wave Field (Seamless 3.0s Loop) ---
struct WaveField {
  float elev;
  float crestLine;
  float shoalRatio;
  float breaker;
  vec2  grad;
};

WaveField evalWaves(vec2 p, float seabed, float eW, float eE) {
  WaveField wf;
  float datum = tideDatum();
  float depth = max(0.12, datum - seabed);
  float ph = animPhase();

  // Linear-theory shoaling wavelength compression: L / L0 = tanh((k0 * h)^0.75)
  float k0 = 0.447;
  float kh = max(k0 * depth, 0.04);
  float shoalRatio = clamp(tanh(pow(kh, 0.75)), 0.30, 1.0);
  wf.shoalRatio = shoalRatio;
  float shoalCompress = 1.0 + 1.48 * (1.0 - shoalRatio);

  float rPlanar = (112.0 - p.y) + 0.14 * p.x;
  float rW = length(p - TIP_W);
  float rE = length(p - TIP_E);

  float leeBlend = band(108.0, 82.0, p.y);
  float distW = mix(rPlanar, 20.0 + rW, leeBlend);
  float distE = mix(rPlanar, 18.0 + rE, leeBlend);

  // Multi-directional oceanic wave-group packets (eliminates horizon grating offshore!)
  float groupW = 0.12 + 0.88 * fbm2(p * 0.015 + vec2(1.4, -2.7));
  float groupE = 0.12 + 0.88 * fbm2(p * 0.015 + vec2(-3.1, 4.2));
  float warp = 7.8 * (fbm(p * 0.028) - 0.5)+1.43*(fbm2(p*.112)-.5);

  // Accumulate additional phase only over the final shallow approach.
  // Crests swing shore-parallel over the banks. Match phase near z=32.
  float along=band(74.,7.,p.y);
  float bent=along*.78;
  distW=mix(distW,95.+.92*p.x-.46*(p.y-32.),bent);
  distE=mix(distE,94.-.86*p.x-.54*(p.y-32.),bent);
  float delay=2.85*(1.-shoalRatio);
  float refraction=1.-shoalRatio;
  float interference=sin(dot(p,vec2(.31,-.29))+2.*warp-ph);
  float argW=distW*k0+delay+warp-ph+.62*refraction*interference;
  float argE=distE*k0+delay+warp*.9-ph+.45*refraction*sin(.52*p.x-.21*p.y-ph);
  float crossOff = sin(p.y * -0.17 - p.x * 0.18 + 3.2 * fbm2(p * 0.022) - ph) * (1.0 - leeBlend * 0.65);

  float shoalAmp = (0.72 + 0.55 * (1.0 - shoalRatio)) * band(0.05, 0.75, depth);
  float wW = sin(argW) * eW * mix(groupW, 1.0, 1.0 - shoalRatio);
  float wE = sin(argE) * eE * mix(groupE, 1.0, 1.0 - shoalRatio);
  float cW = pow(sat(0.5 + 0.5 * sin(argW)), 5.2) * sqrt(eW);
  float cE = pow(sat(0.5 + 0.5 * sin(argE)), 5.2) * sqrt(eE);

  float crossHarm = 0.24 * sin(argW * 2.0 + 0.42 * p.x - ph) * eW +
                    0.24 * sin(argE * 2.0 - 0.42 * p.x - ph) * eE;

  float swashZone = 1.0 - band(0.15, 2.2, depth);
  float swash=.19*swashZone*(wW+wE+.48);
  wf.elev=(.225*(wW+wE)+.055*crossOff+.045*crossHarm)*shoalAmp+swash;
  wf.crestLine = sat(max(cW * (.39+groupW), cE * (.34+groupE)) * 1.32);

  vec2 dirW = mix(normalize(vec2(0.14, -1.0)), normalize(p - TIP_W + vec2(1e-4)), leeBlend);
  vec2 dirE = mix(normalize(vec2(0.14, -1.0)), normalize(p - TIP_E + vec2(1e-4)), leeBlend);
  dirW=mix(dirW,vec2(.92,-.46),bent);
  dirE=mix(dirE,vec2(-.86,-.54),bent);
  float kEff = k0 * (0.72 + 0.28 * shoalCompress);
  vec2 gOff = vec2(-0.18, -0.17) * cos(p.y * -0.17 - p.x * 0.18 + 3.2 * fbm2(p * 0.022) - ph) * 0.07 * (1.0 - leeBlend * 0.65);
  wf.grad = (dirW * cos(argW) * eW * groupW + dirE * cos(argE) * eE * groupE) * (0.225 * kEff * shoalAmp) + gOff * shoalAmp;

  float breakDepth = band(0.04, 0.50, depth) * (1.0 - band(0.85, 2.55, depth));
  float energySum = sat(0.65 * (eW + eE));
  float foamCrest = band(0.44, 0.92, wf.crestLine + 0.22 * (1.0 - shoalRatio));
  wf.breaker = sat(breakDepth * foamCrest * (0.95 + 0.35 * energySum));
  return wf;
}

float waterHeight(vec2 p) {
  TomboloData td = evalTombolo(p);
  WaveField wf = evalWaves(p, td.h, td.eWest, td.eEast);
  return tideDatum() + wf.elev;
}

// Bright coastal Atlantic/Pacific maritime sky with sunlit cumulus clouds
vec3 skyColor(vec3 rd, vec3 sunDir, vec3 sunCol) {
  float y = max(0.001, rd.y);
  float s = max(dot(rd, sunDir), 0.0);
  float ph = animPhase();

  vec3 zenith  = vec3(0.046, 0.21, 0.43);
  vec3 horizon = mix(vec3(.65,.78,.85), vec3(0.92, 0.81, 0.68), pow(s, 2.6));
  if (uLightMode == 2) {
    zenith  = vec3(0.065, 0.16, 0.36);
    horizon = mix(vec3(0.54, 0.64, 0.74), vec3(1.06, 0.70, 0.38), pow(s, 2.1));
  } else if (uLightMode == 3) {
    zenith  = vec3(0.075, 0.18, 0.38);
    horizon = mix(vec3(0.56, 0.68, 0.78), vec3(1.14, 0.78, 0.46), pow(s, 1.9));
  }
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.48));
  col += sunCol * 0.18 * pow(s, 7.0) * (1.0 - 0.55 * sat(y));

  vec2 q = rd.xz / (y + 0.065);
  q = R2 * q * vec2(0.70, 1.30) + vec2(26.0, -12.0);
  vec2 drift = vec2(0.019 * sin(ph), 0.006 * cos(ph));
  float cl = 0.63 * fbm(q * 0.64 + drift) + 0.26 * fbm(q * 2.3 - drift * 1.4) + 0.11 * vnoise(q * 7.5);
  float clMask = band(0.435, 0.67, cl) * band(0.015, 0.17, y);
  float clLit = band(0.45, 0.70, cl + 0.09 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.36, 0.46, 0.58), vec3(0.64, 0.60, 0.58), pow(s, 2.3));
  vec3 cBright = mix(vec3(0.98, 0.99, 1.02), sunCol * 0.75, 0.34 + 0.36 * pow(s, 2.0));
  col = mix(col, mix(cShadow, cBright, clLit), clMask * 0.84);

  col += sunCol * (0.24 * pow(s, 24.0) + 0.58 * band(0.9985, 0.9999, s));
  return col;
}

// ACES fitted filmic tonemap (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840,
                       0.35458, 0.90834, 0.13383,
                       0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327,
                      -0.53108,  1.10813, -0.07276,
                      -0.07367, -0.00605,  1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Crisp coastal bedrock cliffs + detailed foreground turf/heather + warm shell sand & wet swash sheen
void evalMaterial(vec3 p, vec3 N, TomboloData td, float px, float datum,
                  out vec3 albedo, out float wetMask, out vec3 microN) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.030);
  float med   = fbm(q * 0.18);
  float fine  = fbm(q * 0.95);
  float detailFade = 1.0 - band(0.05, 0.75, px);

  // 1. Craggy coastal bedrock cliffs (deep mineral grey-brown gneiss + vertical fractures + warm iron weathering)
  vec2 seam=vec2(dot(q,vec2(.54,.85)),p.y+.36*q.x-.16*q.y+1.7*fbm2(q*.105));
  float strata=fbm(seam*vec2(.58,1.05)+.95*fbm(q*.45));
  float crack=ridge2(seam*vec2(1.5,2.3));
  float vJoint=fbm(vec2(q.x-q.y*.4,p.y*.45+q.y*.23)*2.);
  vec3 cliffDark = vec3(0.078, 0.086, 0.102);
  vec3 cliffWarm = vec3(0.32, 0.265, 0.205);
  vec3 cliffRust = vec3(0.29, 0.195, 0.12);
  vec3 rock = mix(cliffDark, cliffWarm, 0.54 * med + 0.24 * strata + 0.22 * vJoint);
  rock = mix(rock, cliffRust, band(0.56, 0.84, fbm(q * 0.11 + vec2(p.y * 0.08, 3.0))) * 0.42);
  rock*=.45+.74*crack;
  rock*=.62+.48*band(.29,.66,strata+.4*(vJoint-.5));
  rock*=.53+.47*band(.48,3.8,p.y+med);

  // Spray-zone yellow-ochre coastal lichen on lower-mid cliff ledges
  float sprayLich = band(3.2, 9.0, p.y) * (1.0 - band(13.0, 19.5, p.y)) * band(0.54, 0.80, med);
  rock = mix(rock, vec3(0.40, 0.33, 0.13), sprayLich * 0.34);

  // Textured coastal cliff turf, dark heather, golden gorse & scattered stone outcrops on upper shoulders
  float turfNoise = fbm(q * 0.08 + 7.0);
  float turfMask = band(6.8, 14.5, p.y + 2.2 * (macro - 0.5)) * band(0.46, 0.77, N.y) *
                   (1.0 - band(0.76, 0.92, crack) * 0.55);
  vec3 turf = mix(vec3(0.064, 0.150, 0.040), vec3(0.180, 0.228, 0.058), 0.50 * med + 0.50 * fine);
  vec3 heather = mix(vec3(0.22, 0.145, 0.060), vec3(0.32, 0.22, 0.078), fine);
  turf = mix(turf, heather, band(0.44, 0.74, turfNoise) * 0.58);
  // Coastal gorse & tussock micro-contrast so foreground headland never looks soft!
  float gorse = band(0.68, 0.86, fbm(q * 0.16 - 4.0)) * band(9.0, 22.0, p.y);
  turf = mix(turf, vec3(0.42, 0.34, 0.065), gorse * 0.45);
  turf *= 0.82 + 0.34 * fbm2(q * 2.4) * detailFade;
  turf*=.50+.92*vnoise(q*4.5)+.32*(fine-.5);
  turf*=vec3(.74,.71,.63);
  turf*=.55+.85*ridge2(q*5.7);
  turf=mix(vec3(.104,.137,.052)*(.45+macro),turf,band(.62,.15,px));
  vec3 headlandMat = mix(rock, turf, turfMask);

  // 2. Depositional tombolo & twin pocket-beach sand (warm golden-cream shell sand + fine aeolian/wave ripples)

  vec3 drySand = mix(vec3(0.60, 0.425, 0.245), vec3(0.86, 0.69, 0.46), 0.55 * med + 0.45 * fine);
  drySand *= 0.88 + 0.18 * fine;

  // Sparse coastal marram grass tufts rooted on the widest dry sand berm crests
  vec3 marram = mix(vec3(.044,.066,.016),vec3(.26,.21,.075),band(.26,.79,med+.65*(fine-.5)));
  drySand*=.89+.22*mix(.5,fbm(q*7.2),band(.19,.03,px));
  vec3 sandMat = mix(drySand, marram, sat(td.grassMask * 1.33));

  float wrack=swashDeposit(q,td.sandH);
  float gravel=band(.14,.42,shingle(q))*sqrt(wrack);
  sandMat=mix(sandMat,mix(vec3(.082,.063,.047),vec3(.49,.43,.35),vnoise(q*5.)),gravel);
  albedo = mix(headlandMat, sandMat, td.sandMask);

  // Continuous wet substrate transition from submerged sandbars/rock platforms -> glistening wet swash apron -> dry sand
  float swashLimit = datum + 0.83 + 0.33 * (med - 0.5);
  wetMask = (1.0 - band(datum - 0.25, swashLimit, p.y)) * (1.0 - td.grassMask);
  vec3 wetTint = mix(vec3(0.46, 0.47, 0.49), vec3(0.44, 0.39, 0.31), td.sandMask);
  albedo *= mix(vec3(1.0), wetTint, wetMask);

  // Crisp fractured cliff cleavage & rock micro-normals (adds real tactile granite/gneiss crunch!)
  vec3 bump = vec3(0.0);
  if (detailFade > 0.01) {
    vec2 bp = q * 1.15 + vec2(p.y * 0.55, -p.y * 0.30);
    float b0 = fbm(bp);
    vec2 rGrad = vec2(fbm(bp + vec2(0.14, 0.0)) - b0, fbm(bp + vec2(0.0, 0.14)) - b0);
    float rockWeight = mix(2.2, 0.48+td.grassMask*1.1, td.sandMask) * mix(1.0, 0.42, turfMask);
    bump += vec3(rGrad.x, 0.0, rGrad.y) * (rockWeight * detailFade);
    // Secondary fine stone/tussock grit on close foreground headland
    vec2 fp = q * 3.4;
    float f0 = vnoise(fp);
    bump += vec3(vnoise(fp + vec2(0.15, 0.0)) - f0, 0.0, vnoise(fp + vec2(0.0, 0.15)) - f0) *
            (0.45 * (1.0 - band(0.03, 0.28, px)) * (1.0 - td.sandMask));
  }
  microN = normalize(N + bump);
}

// uDebug == 1: Opposing Wave Shadows, Diffraction Arcs & Shoaling Crest Diagnostic
vec3 shadeDebug1(vec3 p, vec3 N, TomboloData td, WaveField wf, bool isWater) {
  float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(0.62, 0.68, -0.40))));
  if (isWater) {
    float waveE = sat(0.58 * (td.eWest + td.eEast));
    vec3 cShadow  = vec3(0.10, 0.12, 0.44);
    vec3 cDiffr   = vec3(0.08, 0.62, 0.78);
    vec3 cExposed = vec3(0.92, 0.46, 0.14);
    vec3 col = mix(cShadow, cDiffr, band(0.15, 0.58, waveE));
    col = mix(col, cExposed, band(0.55, 0.94, waveE));
    col = mix(col, vec3(0.32, 0.24, 0.74), td.shadowCalm * 0.45);
    float crest = mix(band(0.44, 0.88, wf.crestLine),.19,band(180.,420.,length(p.xz)));
    col = mix(col, vec3(1.0, 0.96, 0.72), crest * 0.86);
    col = mix(col, vec3(0.85, 1.0, 1.0), wf.breaker * 0.65);
    return col;
  } else {
    vec3 rockCol = vec3(0.46, 0.49, 0.54) * (0.72 + 0.48 * band(0.0, 38.0, p.y));
    vec3 sandCol = vec3(0.94, 0.76, 0.34);
    vec3 col = mix(rockCol, sandCol, td.sandMask) * shade;
    float contactLine = exp(-sq((td.sandH - td.rockH) / 0.48));
    col = mix(col, vec3(0.98, 0.98, 1.0), contactLine * 0.80);
    return col;
  }
}

// uDebug == 2: Bathymetry, Shoaling Index & Tidal Bar-Exposure Diagnostic
vec3 shadeDebug2(vec3 p, vec3 N, TomboloData td, WaveField wf, float datum, float t) {
  float shade = 0.48 + 0.52 * sat(dot(N, normalize(vec3(0.58, 0.72, -0.38))));
  float bed = td.h;
  vec3 col;
  if (td.sandMask < 0.48 && bed > 0.35) {
    col = mix(vec3(0.56, 0.38, 0.30), vec3(0.78, 0.64, 0.48), band(2.0, 38.0, bed)) * shade;
    float rockCont = 1.0 - band(0.06, 0.18, abs(fract(bed / 5.0 + 0.5) - 0.5) * 5.0);
    col = mix(col, vec3(0.95, 0.92, 0.88), rockCont * 0.45);
  } else if (bed > 0.35) {
    col = vec3(0.96, 0.80, 0.28) * shade;
  } else if (bed > -0.95) {
    col = vec3(0.18, 0.84, 0.58) * (0.72 + 0.28 * shade);
  } else if (bed > -4.2) {
    col = mix(vec3(0.12, 0.58, 0.84), vec3(0.10, 0.28, 0.66), band(-0.95, -4.2, bed));
    float shoalLine = 1.0 - band(0.015, 0.045, abs(fract(wf.shoalRatio * 6.0 + 0.5) - 0.5) / 6.0);
    col = mix(col, vec3(0.82, 0.98, 1.0), shoalLine * 0.52);
  } else {
    col = vec3(0.07, 0.14, 0.36);
  }
  float shoreLine = exp(-sq((bed - datum) / 0.22));
  col = mix(col, vec3(1.0, 1.0, 1.0), shoreLine * 0.88);
  float gx = 1.0 - band(0.15, 0.45, abs(fract(p.x / 20.0 + 0.5) - 0.5) * 20.0);
  float gz = 1.0 - band(0.15, 0.45, abs(fract(p.z / 20.0 + 0.5) - 0.5) * 20.0);
  float grid = max(gx, gz) * (1.0 - band(220.0, 680.0, t));
  col = mix(col, vec3(0.94, 0.96, 0.98), grid * 0.22);
  return col;
}

void main() {
  vec3 eye = EYE, look = LOOK;
  int viewSel = uView;
  if (viewSel == 0 && uCamMode == 1) viewSel = 1;
  if (viewSel == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (viewSel == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(fwd, abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0)));
  vec3 up = cross(right, fwd);
  eye += uSlide * right;
  if (length(uEye - uTarget) <= 0.001) {
    float floorY = max(terrainHeight(eye.xz), tideDatum() + 0.4) + 1.5;
    eye.y = max(eye.y, floorY);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 rd = normalize(fwd + (viewSel==0?.47:.51) * (uv.x * right + uv.y * up));

  vec3 sunDir = normalize(SUN_HERO);
  vec3 sunCol = vec3(2.25, 2.00, 1.62);
  vec3 skyAmb = vec3(0.28, 0.42, 0.60);
  if (uLightMode == 0) {
    if (uLight == 1) {
      sunDir = normalize(SUN_HIGH);
      sunCol = vec3(2.15, 2.10, 1.98);
      skyAmb = vec3(0.32, 0.46, 0.64);
    } else if (uLight == 2) {
      sunDir = normalize(SUN_GRAZING);
      sunCol = vec3(2.60, 1.68, 0.98);
      skyAmb = vec3(0.24, 0.35, 0.52);
    }
  } else if (uLightMode == 1) {
    sunDir = normalize(vec3(0.70, 0.45, -0.55));
    sunCol = vec3(2.05);
    skyAmb = vec3(0.36);
  } else if (uLightMode == 2) {
    sunDir = normalize(SUN_GRAZING);
    sunCol = vec3(2.65, 1.64, 0.96);
    skyAmb = vec3(0.24, 0.34, 0.50);
  } else if (uLightMode == 3) {
    sunDir = normalize(SUN_BACKLIT);
    sunCol = vec3(2.55, 1.82, 1.14);
    skyAmb = vec3(0.26, 0.36, 0.52);
  }

  float ceiling = 86.0;
  float datum = tideDatum();
  float t = 0.0, tPrev = 0.0;
  bool hit = false;
  if (eye.y > ceiling) {
    if (rd.y < -1e-4) t = (ceiling - eye.y) / rd.y;
    else t = FAR + 1.0;
  }

  int maxSteps = uReference ? 480 : 280;
  float stepScale = uReference ? 0.30 : 0.46;
  for (int i = 0; i < 480; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    TomboloData ground=evalTombolo(p.xz);
    float sy=max(ground.h,p.y>datum+.96 ? datum+.92 : datum+evalWaves(p.xz,ground.h,ground.eWest,ground.eEast).elev);
    float gap = p.y - sy;
    if (gap <= 0.003 * (1.0 + 0.025 * t)) {
      hit = true;
      break;
    }
    tPrev = t;
    float dtMin = (uReference ? 0.018 : 0.029) + t * (uReference ? 0.0008 : 0.0013);
    float dt = max(dtMin, min(gap * stepScale, 12.0));
    t += dt;
  }

  vec3 col = skyColor(rd, sunDir, sunCol);

  if (hit) {
    float lo = tPrev, hi = t;
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + hi);
      vec3 pm = eye + m * rd;
      TomboloData probe=evalTombolo(pm.xz);
      if (pm.y > max(probe.h, datum+evalWaves(pm.xz,probe.h,probe.eWest,probe.eEast).elev)) lo = m;
      else hi = m;
    }
    t = hi;
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float footprint = max(0.001, t / uResolution.y);

    TomboloData td = evalTombolo(q);
    WaveField wf = evalWaves(q, td.h, td.eWest, td.eEast);
    float wY = datum + wf.elev;
    float depth = max(0.0, wY - td.h);
    bool isWater = depth > 0.004;

    float eps = max(0.023, footprint * 0.72);
    float hx = terrainHeight(q + vec2(eps, 0.0)) - terrainHeight(q - vec2(eps, 0.0));
    float hz = terrainHeight(q + vec2(0.0, eps)) - terrainHeight(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    if (uDebug == 1) {
      col = shadeDebug1(p, N, td, wf, isWater);
    } else if (uDebug == 2) {
      col = shadeDebug2(p, N, td, wf, datum, t);
    } else {
      float vis = 1.0;
      float reach = max(0.6, footprint * 2.2);
      for (int i = 0; i < 34; i++) {
        vec3 sp = p + sunDir * reach;
        if (sp.y > ceiling) break;
        float g = sp.y - terrainHeight(sp.xz);
        vis = min(vis, sat(0.5 + g / (0.22 + reach * 0.055)));
        if (vis < 0.005) { vis = 0.0; break; }
        reach += clamp(g * 0.55, 0.5 + reach * 0.08, 7.5 + reach * 0.22);
      }

      vec3 albedo, microN;
      float wet = 0.0;
      evalMaterial(vec3(q.x, td.h, q.y), N, td, footprint, datum, albedo, wet, microN);

      float ndl = max(dot(microN, sunDir), 0.0);
      float cavity=0.;
      if(!isWater){
        vec2 ax=vec2(max(.42,footprint*4.),0.);
        cavity=sat((terrainHeight(q+ax)+terrainHeight(q-ax)+terrainHeight(q+ax.yx)+terrainHeight(q-ax.yx)-4.*td.h)/ax.x*.32);
      }
      float hemi = 0.56 + 0.44 * microN.y;
      vec3 illum = skyAmb * hemi + sunCol * ndl * vis;
      col = albedo * illum*(1.-.56*cavity);

      // Glistening wet sand mirror-film sky reflection & solar sheen along active swash margins
      if (wet > 0.02) {
        vec3 H = normalize(sunDir - rd);
        float specPow = mix(46.0, 128.0, td.sandMask);
        col += sunCol * pow(max(dot(microN, H), 0.0), specPow) * wet * vis * 0.52;
        float wetFres = (0.04 + 0.45 * pow(1.0 - sat(dot(-rd, microN)), 4.0)) * wet * td.sandMask;
        col = mix(col, skyColor(reflect(rd, microN), sunDir, sunCol) * 0.72, wetFres * 0.55);
      }

      if (isWater) {
        float ph = animPhase();
        // Damp wave slope right at depth -> 0 so shallow lapping film never creates a sharp normal jump!
        float depthCalm = band(0.0, 0.35, depth);
        float ampWave = (1.0 - band(0.14, 0.54, footprint)) * (0.62 + 0.38 * (1.0 - wf.shoalRatio)) * depthCalm;
        float ampChop = (1.0 - band(.45, 2.3, footprint/max(.12,-rd.y))) * depthCalm;
        vec2 cap = vec2(
          vnoise(q * 0.55 + vec2(sin(ph), cos(ph)) * 0.45) - vnoise(q * 0.55 + vec2(0.18, 0.0) + vec2(sin(ph), cos(ph)) * 0.45),
          vnoise(q * 0.58 + vec2(cos(ph), -sin(ph)) * 0.45) - vnoise(q * 0.58 + vec2(0.0, 0.18) + vec2(cos(ph), -sin(ph)) * 0.45)
        );
        vec2 oceanUV = R2 * q * 0.11 + vec2(0.32 * sin(ph), -0.24 * cos(ph));
        vec2 chopG = vec2(
          fbm2(oceanUV + vec2(0.16, 0.0)) - fbm2(oceanUV),
          fbm2(oceanUV + vec2(0.0, 0.16)) - fbm2(oceanUV)
        );
        vec3 wn = normalize(vec3(-wf.grad.x * 1.25 * ampWave + 0.32 * cap.x * ampWave + 0.47 * chopG.x * ampChop,
                                 1.0,
                                 -wf.grad.y * 1.25 * ampWave + 0.32 * cap.y * ampWave + 0.47 * chopG.y * ampChop));

        // Short wind seas, damped in the lee and filtered by sample width.
        vec2 wind=vec2(0.);
        vec2 axis=vec2(.83,-.56);
        float k=2.2;
        float projected=footprint/max(.11,-rd.y);
        vec2 bend=vec2(fbm(q*.34),fbm(R2*q*.46));
        for(int j=0;j<6;j++){
          float f=float(j);
          vec2 side=vec2(axis.y,-axis.x);
          vec2 cell=vec2(dot(q,axis),dot(q,side))*k*vec2(.29,.13);
          float arg=dot(q,axis)*k-ph*(2.+floor(f*.77));
          vec2 packet=vec2(vnoise(cell+bend),vnoise(cell+37.-bend))-.5;
          float slope=dot(packet,vec2(sin(arg),cos(arg)));
          float filterWidth=k*mix(footprint,projected,abs(dot(normalize(rd.xz+1.e-6),axis)));
          wind+=axis*slope*band(3.,.52,filterWidth);
          axis=R2*axis;
          k*=1.53;
        }
        float fetch=(.38+.83*fbm2(.086*q))*(1.-.44*td.shadowCalm);
        wn=normalize(wn+vec3(wind.x,0.,wind.y)*.185*fetch*depthCalm);
        vec3 refr = refract(rd, wn, 1.0 / 1.333);
        float pathLen = depth / max(0.38, -refr.y);
        vec2 bedUV = q + refr.xz * min(pathLen, 8.0);
        TomboloData substrate=evalTombolo(bedUV);
        float bedH = substrate.h;
        float truePath = max(.57*pathLen, (wY - bedH) / max(0.38, -refr.y));

        // Seamless shallow transmission: at depth -> 0, refracted wet sand/rock equals exact wet-side substrate col!
        vec3 tr = exp(-truePath * vec3(1.25, .46, .36));
        float caust = sq(ridge2(bedUV * 0.45 + vec2(0.35 * sin(ph), 0.35 * cos(ph))));
        vec3 refrBed = mix(vec3(0.14, 0.135, 0.125), vec3(0.58, 0.50, 0.31), substrate.sandMask) *
                       (skyAmb * 0.85 + sunCol * max(0.18, sunDir.y) * vis) *
                       (0.86 + 0.28 * caust * exp(-0.24 * truePath));
        float weed=band(.41,.64,fbm(bedUV*.21)+.36*(fbm(bedUV*.067)-.5))*band(1.,2.5,truePath);
        refrBed*=1.-.68*weed;
        vec3 bedCol = mix(col, refrBed, band(0.0, 0.48, depth));
        vec3 volShallow = vec3(.004,.214,.19);
        vec3 volMid     = vec3(.002,.073,.096);
        vec3 volDeep    = vec3(0.003, 0.034, 0.069);
        vec3 waterVol   = mix(volShallow, volMid, band(1.0, 4.2, truePath));
        waterVol        = mix(waterVol, volDeep, band(3.8, 9.8, truePath));
        vec3 underCol = bedCol*tr+waterVol*(1.-tr);
        underCol*=mix(vec3(.52,.68,.79),vec3(1.),vis);

        underCol*=.79+.46*max(0.,dot(wn,sunDir));
        vec3 reflDir = reflect(rd, wn);
        vec3 reflSky = mix(vec3(.42,.58,.71),skyColor(reflDir,sunDir,sunCol),.32);
        float windGust = 0.78 + 0.22 * fbm2(q * vec2(0.025, 0.055) + vec2(0.2 * sin(ph), 0.0));
        // Ramp Fresnel smoothly over shallow film depth & pixel footprint (eliminates hard waterline cut!)
        float filmRamp = band(0.0, max(0.28, footprint * 1.05), depth);
        float fres = (0.032 + 0.86 * pow(1.0 - sat(dot(-rd, wn)), 4.6)) * windGust * filmRamp;
        vec3 wCol = mix(underCol, reflSky * (0.45 + 0.42 * vis), fres);
        wCol += sunCol * pow(max(dot(reflDir, sunDir), 0.0), 320.0) * vis * 0.98 * filmRamp;

        // Scale-dependent, wave-energy-driven surf ONLY on active shoaling wave crests & breaking surges
        // (ZERO universal painted foam rim around headlands or sheltered wave-shadow coastlines!)
        float foamTex = fbm(q * 0.62 + vec2(0.4 * sin(ph), 0.4 * cos(ph)));
        float foamWeb = ridge2(q * 1.15 - vec2(0.35 * cos(ph), 0.35 * sin(ph)));
        float waveEnergy = sat(0.65 * (td.eWest + td.eEast)) * (1.0 - td.shadowCalm * 0.65);
        float surfScale = 1.0 - band(0.35, 1.85, footprint);
        // Translucent lacy foam only where diffracted crests break on sandbar shoals (depth 0.12..1.6 m)
        float swashLace = band(0.06, 0.26, depth) * (1.0 - band(0.32, 1.25, depth)) *
                          pow(sat(foamWeb), 1.9) * band(0.36, 0.72, foamTex + 0.22 * wf.crestLine) *
                          waveEnergy * td.sandMask * 0.78;
        float shoalCrest = band(0.28, 0.78, depth) * (1.0 - band(1.8, 4.2, depth)) *
                           pow(sat(wf.crestLine), 2.5) * band(0.34, 0.74, foamTex) * waveEnergy * 0.65;
        float surfBand = wf.breaker * band(0.38, 0.85, foamTex + 0.28 * wf.crestLine) * waveEnergy;
        // Exposed seaward cliff surge patches only where incident swell directly strikes outer headlands
        float exposedSplash = (1.0 - td.sandMask) * band(0.55, 0.92, waveEnergy) *
                              band(0.10, 0.45, depth) * (1.0 - band(0.55, 1.85, depth)) *
                              band(0.50, 0.80, foamTex + 0.26 * wf.crestLine) * 0.58;
        float wash=(1.-band(.035,.21,depth))*band(.0,.045,depth)*(.26+.73*wf.crestLine)*band(.32,.77,foamTex+.3*foamWeb+.23*wf.crestLine);
        float lace=fbm(R2*q*vec2(2.6,1.3)+.63*wf.grad+.14*vec2(sin(ph),cos(ph)));
        float packet=band(.22,.71,foamTex*.57+.43*lace+.25*(fbm2(q*.16)-.5));
        float shoreBreak=band(.04,.18,depth)*band(1.24,.33,depth)*wf.crestLine;
        float foamMask=sat((wash*.91+shoreBreak*packet*1.45+swashLace+shoalCrest+surfBand*(.42+2.65*packet)+exposedSplash)*surfScale);
        float bubbles=fbm(q*4.9+wf.grad*2.7+.21*vec2(sin(ph),cos(ph)));
        foamMask*=mix(1.,band(.18,.61,bubbles+.2*lace),band(.21,.04,footprint));
        foamMask*=mix(.19,1.,band(.32,.66,lace+.17*foamWeb));
        vec3 foamCol = vec3(1.05, 1.10, 1.13) * (skyAmb * 0.68 + sunCol * 0.42 * vis);
        wCol = mix(wCol, foamCol, foamMask);

        // Wavelength- & footprint-aware shallow edge coverage (eliminates hard land/water cut!)
        float edgeCov = band(0.0, max(0.075, footprint * 0.56), depth);
        col = mix(col, wCol, edgeCov);
      }

      float haze = 1.0 - exp(-t / HAZE);
      float seaMist = (1.0 - band(-1.0, 18.0, p.y)) * (1.0 - exp(-t / 620.0)) * 0.22;
      vec3 fogCol = mix(vec3(0.52, 0.65, 0.76), skyColor(vec3(rd.x, 0.04, rd.z), sunDir, sunCol) * 0.88, 0.58);
      col = mix(col, fogCol, sat(haze + seaMist));
    }
  } else if (rd.y < 0.0 && uDebug == 0) {
    float openT = (datum - eye.y) / rd.y;
    float fres = 0.024 + 0.91 * pow(1.0 - sat(-rd.y), 5.0);
    vec3 deep = mix(vec3(0.008, 0.058, 0.168), skyColor(reflect(rd, vec3(0.0, 1.0, 0.0)), sunDir, sunCol), fres);
    vec3 fogCol = skyColor(vec3(rd.x, 0.035, rd.z), sunDir, sunCol) * 0.88;
    col = mix(deep, fogCol, 1.0 - exp(-openT / HAZE));
  }

  // Headlands beyond the local tracing range subtend a small grazing angle.
  if(rd.y>-.14 && uDebug==0 && (!hit || (t>100. && ((eye+t*rd).y<datum+2. || rd.z>.1)))){
    col=mix(col,skyColor(vec3(rd.x,.003,rd.z),sunDir,sunCol),band(-.14,-.028,rd.y)*band(.03,.0,rd.y)*(hit ? band(105.,270.,t):1.));
    float a=dot(rd.xz,vec2(.78,-.61));
    float peninsula=band(.17,.64,a)*band(.97,.61,a);
    float outer=band(.09,.55,a)*(.035+.096*fbm(vec2(a*10.,81.)));
    col=mix(col,vec3(.405,.502,.59),band(outer+.002,outer-.002,rd.y)*band(-.025,.001,rd.y)*band(.002,.014,outer)*(hit?band(300.,590.,t):1.)*.66);
    float h=peninsula*(.028+.073*fbm(vec2(a*14.,31.))+.009*ridge2(vec2(a*96.,12.)));
    float haze=band(-.034,.001,rd.y)*(hit ? band(350.,600.,t):1.);
    col=mix(col,vec3(.24,.347,.43),band(h+.001,h-.001,rd.y)*haze*band(.0,.01,h)*.78);
  }
  if (uDebug == 0) {
    col = aces(col * 1.10);
  }
  col = pow(max(col, 0.0), vec3(1.0 / 2.2));

  if (uLightMode == 1 && uDebug == 0) {
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = vec3(lum);
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
