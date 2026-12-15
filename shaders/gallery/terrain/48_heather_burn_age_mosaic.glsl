#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-48-heather-burn-age-mosaic
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// 2D grid traversal follows Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing" (1987).
// Voronoi 2nd-closest border distance follows Inigo Quilez, "Voronoi Edges" (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Rolling gritstone moorland with rotational heather (Calluna vulgaris) burn-age mosaic:
// non-axis-aligned domain-warped Voronoi burn patches using a normalized 9-cell soft-Voronoi
// partition of unity (eliminating triple-junction cliffs while producing ragged fire-edge clump
// mixing), angular horizontally bedded Millstone Grit crags, four distinct age-driven canopy
// profiles (charred pioneer regrowth -> compact building cushions -> billowing mature purple-russet
// woody domes -> collapsed senescent mats with pale-lichen & golden Molinia gaps), and an obliquely
// rotated near-field DDA pass intersecting explicit 3D floral heather sprigs, charred stick-stubs,
// and swaying gap grass (extended in uReference).
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s moorland breeze and cloud drift; hero at t = 1.2)
uniform float uOpen;      // 0.0 = late-summer peak purple bloom; > 0.5 = late-autumn russet flush
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up macro on fire-edge mixing & crown profiles
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain march + extended explicit near-field 3D sprig/crown detail
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 1650.0;
const float HAZE  = 670.0;

const float PATCH_SCALE = 16.8; // mean organic burn-patch span (m)

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 ROT_MOSAIC = mat2(0.8387, 0.5446, -0.5446, 0.8387); // ~33 deg oblique non-axis-aligned frame
const mat2 ROT_DDA     = mat2(0.891006524, 0.4539905, -0.4539905, 0.891006524);


// Built-in camera presets (Y offsets added to local terrain elevation)
const vec3 EYE     = vec3(-5.0, 1.97, 26.0);
const vec3 LOOK    = vec3(3.5, 0.45, -34.0);
const vec3 CLOSE   = vec3(-3.2, 0.79, 22.5);
const vec3 CLOOK   = vec3(-1.28, -1.04, 14.2);
const vec3 REVERSE = vec3(13.5, 6.4, -26.0);
const vec3 RLOOK   = vec3(-4.5, 2.0, 22.0);

const vec3 SUN_HERO = vec3(0.845, 0.39, -0.37);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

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
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fb2(vec2 p) {
  return 0.67 * vnoise(p) + 0.33 * vnoise(R2 * p * 2.07 + vec2(11.3, -5.1));
}
float fb3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(R2 * p * 2.04 + vec2(13.7, -6.2))
       + 0.15 * vnoise(p * 4.17 - vec2(4.9, 8.3));
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

vec3 cushionVoronoi(vec2 p) {
  vec2 n = floor(p);
  vec2 f = p - n;
  float md1 = 8.0, md2 = 8.0;
  vec2 bestId = n;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      vec2 o = 0.16 + 0.68 * hash22(cid + vec2(13.1, -7.7));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md1) { md2 = md1; md1 = d; bestId = cid; }
      else if (d < md2) { md2 = d; }
    }
  }
  return vec3(sqrt(md1), sqrt(md2) - sqrt(md1), hash12(bestId + vec2(41.7, 19.3)));
}

float beckDist(vec2 p) {
  float axisZ = -20.0 + 7.2 * sin(p.x * 0.044 + 0.6) + 3.0 * cos(p.x * 0.11 - 0.4);
  return abs(p.y - axisZ);
}

// Angular, horizontally bedded & vertically fractured Millstone Grit crags with natural heather-tucked aprons
float gritstoneElevation(vec2 p, out float rockMask, out float jointCrack) {
  vec2 q1 = (p - vec2(-7.32, 10.2)) * vec2(0.68, 1.25);
  q1.y+=.24*q1.x+.43*(fb2(p*.93)-.5);
  vec2 bed=abs(q1+1.38*(fb2(p*.44)-.5));
  float env1=1.-band(.9,4.05,max(bed.x,bed.y)+.31*min(bed.x,bed.y));
  // A cap bed with a low detached slab beyond a collapsed joint.
  env1*=.51+.49*band(-2.,-.45,q1.x);
  env1*=1.-.38*band(1.2,1.88,q1.x+.35*q1.y);
  vec2 slab=abs(q1-vec2(3.6,1.4)+.34*(fb2(p*.8)-.5));
  env1=max(env1,.43*(1.-band(.55,1.65,max(slab.x,slab.y*1.48))));

  vec2 q2 = (p - vec2(24.0, -56.0)) * vec2(0.45, 0.90);
  float env2 = sat(1.0 - length(q2 + 1.8 * (fb2(p * 0.18) - 0.5)) / 10.5);

  vec2 q3 = (p - vec2(-22.0, -68.0)) * vec2(0.40, 0.92);
  float env3 = sat(1.0 - length(q3 + 2.2 * (fb2(p * 0.16) - 0.5)) / 12.5);

  float broken=fb2(p*.114);
  float ledge=band(.16,.62,env3)*(.72+.28*broken)*band(.2,.48,broken);
  float rawEnv=max(env1*2.13,max(env2*1.2,ledge*4.67));

  if(rawEnv<=0.){rockMask=0.;jointCrack=0.;return 0.;}
  vec3 jv = cushionVoronoi(ROT_MOSAIC * p * 0.48 + 0.25 * vec2(fb2(p * 0.7), fb2(p * 0.7 + 5.2)));
  jointCrack = 1.0 - band(0.008, 0.055, jv.y);

  float blockH = rawEnv * (.82+.22*(jv.z-.45)*band(.0,.13,jv.y)+.16*(fb2(p*.68)-.5));
  float stepH = .58;
  float dip=.067*p.x+.023*p.y+.11*fb2(.62*p);
  float k = (blockH+dip) / stepH;
  float terrace = (floor(k) + smoothstep(0.225, 0.78, fract(k))) * stepH;
  terrace=mix(terrace-dip,blockH,.35);
  terrace+=band(.15,.75,blockH)*(.32*(fb2(p*1.3)-.5)+.073*(fb2(p*6.)-.5));
  float cragRough = (0.085 * fb3(p * 1.65) + 0.048 * ridge2(p * 3.8)) * band(0.14, 0.52, rawEnv);
  // Subtle mossy talus apron lifting the perimeter so the crag merges organically without a recessed moat
  float apron = 0.048 * band(0.04, 0.34, rawEnv) * (1.0 - band(0.42, 0.75, rawEnv));
  float outcropH = max(0.0, terrace*band(.0,.16,rawEnv) + cragRough + apron - .17 * jointCrack * band(0.18, 0.62, rawEnv));

  float totalH=outcropH;

  rockMask = sat(band(.055,.734,outcropH));
  return totalH;
}

// Map Voronoi cell coordinates to deterministic 4-stage burn age in [0, 1]
int cellStage(vec2 cid) {
  if (all(equal(cid,vec2(0,-1)))) return 1;
  float h = hash12(cid * 1.13 + vec2(27.4, -19.8));
  if(length(cid-vec2(0.,1.))<.1 || length(cid-vec2(-1.,0.))<.1)return 2;
  return int(clamp(floor(h * 4.0), 0.0, 3.0));
}

// Normalized local soft-Voronoi weights, with a surviving flowering stand near the grit.
// Completely eliminates Voronoi triple-junction height cliffs while creating ragged organic
// fire-edge clump mixing without axis-aligned tiling!
struct BurnMosaic {
  vec4  stageW;    // exact partition-of-unity weights (sum == 1.0) for stages 0, 1, 2, 3
  int   domStage;  // dominant stage (0=pioneer, 1=building, 2=mature, 3=senescent)
  float domId;     // dominant Voronoi patch hash in [0, 1]
  float edgeDist;  // local margin estimate (m)
  bool  mixedEdge; // true inside ragged fire-edge mixing zone
};

BurnMosaic sampleBurnMosaic(vec2 p) {
  vec2 pShift = p + vec2(6.5, 4.5);
  vec2 qRot = ROT_MOSAIC * pShift * vec2(1.0, 0.55);
  // Multi-scale domain warp + crisp bush-clump fire-creep tongues along patch margins
  vec2 warp = vec2(
    fb3(p * 0.022 + vec2(3.1, -7.4)) - 0.5,
    fb3(p * 0.022 + vec2(-8.7, 5.2)) - 0.5
  ) * 17.5
  + vec2(
    fb2(p * 0.088 + vec2(11.2, 2.8)) - 0.5,
    fb2(p * 0.088 + vec2(-4.5, 9.6)) - 0.5
  ) * 4.8
  + vec2(
    fb2(p * 0.28 + vec2(-7.1, 14.3)) - 0.5,
    fb2(p * 0.28 + vec2(13.4, -5.8)) - 0.5
  ) * 2.4
  + vec2(
    fb2(p * 0.72 + vec2(5.4, -9.2)) - 0.5,
    fb2(p * 0.72 + vec2(-12.1, 3.7)) - 0.5
  ) * 1.05;

  // Historic strips on the accessible shoulder run across the fall line.
  float bank=band(1.,19.,-p.y)*(1.-band(92.,265.,-p.y));
  vec2 bench=mat2(.92,.392,-.392,.92)*p;
  bench.y+=6.1*(fb2(p*.053)-.5);
  vec2 strips=bench*vec2(.53,1.68)+vec2(6.,13.)+.71*warp;
  vec2 q=mix(qRot+warp,strips,bank)/PATCH_SCALE;
  vec2 nCell = floor(q);
  vec2 f = q - nCell;

  float md=8.,second=8.;
  vec2 bestId=nCell, runner=nCell;
  vec4 accW=vec4(0);
  float wSum=0.;
  for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
    vec2 id=nCell+vec2(i,j);
    vec2 r=id-nCell+.14+.72*hash22(id+vec2(5.3,-11.7))-f;
    float d=length(r);
    if(d<md){second=md;runner=bestId;md=d;bestId=id;}
    else if(d<second){second=d;runner=id;}
    float w=exp(-34.*d);
    int st=cellStage(id);if(st==0)accW.x+=w;else if(st==1)accW.y+=w;else if(st==2)accW.z+=w;else accW.w+=w;
    wSum+=w;
  }
  vec2 sep=runner-bestId+.72*(hash22(runner+vec2(5.3,-11.7))-hash22(bestId+vec2(5.3,-11.7)));
  float dBorder=.5*(second*second-md*md)/max(.01,length(sep));
  BurnMosaic M;
  M.stageW = accW / max(wSum, 1e-20);
  float margin=length((p-vec2(-5.,23.))*vec2(.72,1.))-6.5+3.*(fb2(p*.32)-.5);
  float stand=1.-band(0.,2.,margin);
  dBorder=mix(dBorder,min(1.,abs(margin-1.)/PATCH_SCALE),1.-band(2.,3.,margin));
  M.stageW=mix(M.stageW,vec4(0,0,1,0),stand);
  M.domStage=stand>.5?2:cellStage(bestId);
  M.domId = stand>.5?.315:hash12(bestId + vec2(31.4, 17.8));
  M.edgeDist = dBorder * PATCH_SCALE;
  M.mixedEdge = (M.edgeDist < 3.8);
  return M;
}

struct CanopySample {
  float canopyH;
  vec4  stageW;
  int   domStage;
  float domId;
  float cushionRim;
  float senGap;
  float edgeDist;
  bool  mixedEdge;
};

// Smooth interlocking 4-stage heather canopy profile (blended ages on the fire margins)
CanopySample sampleCanopy(vec2 p, float rockMask) {
  CanopySample C;
  BurnMosaic M = sampleBurnMosaic(p);
  C.stageW    = M.stageW;
  C.domStage  = M.domStage;
  C.domId     = M.domId;
  C.edgeDist  = M.edgeDist;
  C.mixedEdge = M.mixedEdge;

  float billow1   = fb3(p * 0.72 + vec2(3.4, -2.1));
  float billow2   = fb3(p * 2.15 + vec2(-5.2, 6.8));
  float sprigFine = fb2(p * 7.8 + vec2(1.9, -4.7));

  float shelter=band(-.16,.16,fb2(p*.029+vec2(.24,.06))-fb2(p*.029-vec2(.24,.06)));
  float growMask = (.62+.38*shelter)* (1.0 - rockMask) * band(1.0, 3.2, beckDist(p));

  // Stage 0: Pioneer regrowth (low charred peat + sparse spiky shoots)
  float tuft0 = band(0.46, 0.78, billow1 * 0.65 + billow2 * 0.35);
  float h0 = 0.095 * tuft0 * (0.65 + 0.35 * billow2);
  float rim0 = tuft0 * (0.55 + 0.45 * sprigFine);

  // Stage 1: Building cushion heather (tight compact rounded olive-rose cushions)
  float rim1 = sat(0.35 + 0.65 * billow2 + 0.22 * (billow1 - 0.5));
  float h1=.071+.227*band(.24,.69,billow2*.48+.52*billow1)+.043*sprigFine;

  // Stage 2: Mature woody heather (tall billowing plush plum-purple crowns)
  float rim2 = sat(0.28 + 0.52 * billow1 + 0.36 * billow2);
  float wild=1.-band(7.,15.,length(p-vec2(-5.,23.)));
  float h2=.13+mix(.4,.166,wild)*band(.18,.76,billow1*.6+billow2*.4)+.074*sprigFine;

  // Stage 3: Senescent heather (shaggy woody mats sloping naturally into pale-lichen & Molinia gaps)
  float gapNoise = fb3(p * 0.44 + vec2(7.3, -4.1)) + 0.20 * (billow2 - 0.5);
  float rawGap = band(0.39, 0.84, gapNoise) * growMask;
  float rim3 = sat(0.25 + 0.55 * billow1 + 0.34 * billow2) * (1.0 - 0.75 * rawGap);
  float shaggyH = 0.32 + 0.21 * sat(0.25 + 0.55 * billow1 + 0.34 * billow2) + 0.05 * sprigFine;
  float h3 = mix(shaggyH+.19*(billow1-.5), 0.19, smoothstep(0.08, 0.92, rawGap));

  vec4 hVec = vec4(h0, h1, h2, h3);
  vec4 rVec = vec4(rim0, rim1, rim2, rim3);
  C.canopyH    = dot(M.stageW, hVec) * growMask;
  C.cushionRim = dot(M.stageW, rVec);
  C.senGap     = M.stageW.w * rawGap;
  return C;
}

float substrateHeight(vec2 p, out float rockMask, out float jointCrack) {
  float d=-p.y;
  float slopeBack=10.*band(-5.,124.,d)*(1.-band(130.,250.,d))
                +band(230.,540.,d)*(22.+39.*fb3(p*.0045))
                +band(630.,950.,d)*(80.+43.*fb3(p*.003));
  float foreSlope=4.*band(-8.,32.,p.y);
  float broadHills=9.*fb3(p*.0115+vec2(2.4,-1.8))+2.5*fb3(p*.036)
     +10.*exp(-sq((p.x+43.+d*.17)/61.)-sq((d-88.)/59.))
     -12.*exp(-sq((p.x-55.)/42.)-sq((d-110.)/95.));
  float horizonHills=band(88.,400.,length(p))*(32.*fb3(p*.008)+12.*ridge2(p*.01));
  // A deeply incised headwater below a west-dipping shoulder.
  float spur=p.x+.32*d+10.*(fb2(p*.021)-.5);
  broadHills+=band(8.,64.,d)*(12.*exp(-sq((spur+24.)/54.)-sq((d-95.)/76.))
      -16.*exp(-sq((spur-65.)/57.)-sq((d-172.)/96.)));
  horizonHills+=band(155.,380.,d)*(39.*exp(-sq((p.x+.12*d)/157.)-sq((d-446.)/136.))
      +32.*exp(-sq((p.x-365.)/142.)-sq((d-695.)/172.)));
  float bd = beckDist(p);
  float beckCut = -0.73 * (1.0 - band(1.4, 7.6, bd)) * (0.75 + 0.25 * fb2(p * 0.14));
  float peatMicro = 0.18 * fb2(p * 0.28) * band(2.0, 7.0, bd);

  float rockH = gritstoneElevation(p, rockMask, jointCrack);
  // Low weathered shoulders carry a stony soil mantle into the heather.
  rockH+=.071*rockMask*(1.-rockMask);
  return broadHills + slopeBack + foreSlope + horizonHills + beckCut + peatMicro + rockH;
}

float height(vec2 p) {
  float rockMask, jointCrack;
  float subH = substrateHeight(p, rockMask, jointCrack);
  if(length(p)>240.)return subH+.29;
  CanopySample C=sampleCanopy(p,rockMask);
  return subH+mix(C.canopyH,.29,band(130.,240.,length(p)));
}

float cloudDapple(vec2 p) {
  return mix(.58,1.28,band(.25,.72,fb3(p*.016+3.9)));
}
float moorWind(vec2 p, float phase) {
  return 0.085 + 0.226 * sin(TAU * phase - p.x * 0.84 - p.y * 0.55)
              + 0.08 * sin(2.0 * TAU * phase - p.x * 0.48 + p.y * 0.26);
}

vec3 sky(vec3 v, vec3 sun, float neutralMix, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.074, 0.170, 0.355);
  vec3 horizon = mix(vec3(0.78, 0.87, 0.95), vec3(0.90, 0.75, 0.56), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.255));
  c += vec3(0.48, 0.31, 0.14) * pow(s, 5.2) * (1.0 - 0.52 * sat(y));

  // Low cumulus bank, denser toward the head of the valley.
  vec2 q=vec2(8.5*v.x,19.*v.y)+vec2(27.,4.);
  // Advect two overlapping windows. At each reset that window has zero weight.
  float mist=0.,edge=0.;
  for(int i=0;i<2;i++){
    float t=fract(phase+.5*float(i));
    vec2 a=q-vec2(.129,.009)*(t-.5);
    float w=.5-.5*cos(TAU*t);
    vec2 b=a+.47*vec2(fb3(a*1.55),fb2(a*1.65+7.));
    mist+=w*(.56*fb3(b)+.28*fb3(b*3.)+.12*fb3(b*8.)+.04*fb2(b*20.));
    edge+=w*fb3(b+vec2(-.12,.25));
  }
  float vapor=band(.35,.596,mist-.039*(q.x-27.))*band(.116,.29,y)*.82;
  float lit=sat(.32+2.75*(mist-edge)+.18*s);
  c=mix(c*vec3(.84,.97,1.12),mix(vec3(.29,.341,.452),vec3(1.55,1.41,1.28),lit),vapor);
  if (neutralMix < 0.5) {
    c += vec3(0.56, 0.36, 0.16) * pow(s, 25.0) + vec3(2.8, 2.2, 1.6) * band(0.9995, 0.99994, s);
  } else {
    c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)) * 0.92);
  }
  return c;
}

void terrainMaterial(vec3 p, inout vec3 N, float px, float openAmt,
                     out vec3 albedo, out float rough, out float rockM, out CanopySample C) {
  vec2 q = p.xz;
  float jointCrack;
  gritstoneElevation(q, rockM, jointCrack);
  C = sampleCanopy(q, rockM);

  float fine  = fb3(q * 2.1 + vec2(3.1, -4.7));
  float micro = fb3(q * 8.4 + vec2(-1.8, 5.4));
  float sprig = vnoise(q * 24.0 + vec2(1.4, -6.2));
  float mFade = 1.0 - band(0.013, 0.13, px);
  micro=mix(.5,micro,mFade);
  sprig=mix(.5,sprig,1.-band(.01,.057,px));
  fine=mix(.5,fine,1.-band(.07,.35,px));

  // Stage 0 albedo: charred dark fibrous peat, grey mineral ash grit, vibrant fresh lime-olive young shoots
  vec3 charPeat = mix(vec3(0.028, 0.022, 0.019), vec3(0.082, 0.060, 0.042), fine);
  vec3 youngTip = mix(vec3(0.11, 0.14, 0.044), vec3(0.26, 0.28, 0.07), sprig);
  vec3 c0 = mix(charPeat, vec3(0.24, 0.22, 0.19), band(0.64, 0.88, fine) * 0.44);
  c0 = mix(c0, youngTip, band(0.03, 0.11, C.canopyH) * (0.74 + 0.26 * micro));

  // Stage 1 albedo: lush dense emerald-olive building cushions with crisp rose-magenta buds
  vec3 deepOlive = mix(vec3(0.084, 0.083, 0.031), vec3(0.22, 0.214, 0.063), C.cushionRim);
  vec3 roseBud   = mix(vec3(0.42, 0.135, 0.26), vec3(0.36, 0.17, 0.085), openAmt);
  vec3 c1 = mix(deepOlive, roseBud, band(0.46, 0.86, C.cushionRim * (0.62 + 0.58 * micro)) * 0.46) * (0.72 + 0.48 * sprig);

  // Stage 2 albedo: lush billowing imperial plum-purple & crimson-russet mature woody heather
  vec3 plum   = mix(vec3(0.12, 0.032, 0.085), vec3(0.31, 0.097, 0.251), 0.42 * fine + 0.58 * sprig);
  vec3 russet = mix(vec3(0.30, 0.120, 0.058), vec3(0.48, 0.21, 0.085), fine);
  vec3 crown2 = mix(plum, russet, sat(0.18 + 0.66 * openAmt + 0.18 * (micro - 0.5)));
  vec3 c2 = mix(vec3(0.046, 0.032, 0.028), crown2, band(0.23, 0.53, C.canopyH)) * (0.76 + 0.46 * sprig);

  vec2 matUV=q+vec2(-.16,.25)*p.y;
  float leaves=mix(fb2(matUV*vec2(111.,84.)),.5,band(.003,.014,px));
  float spray=fb3(matUV*27.+2.*fine);
  c2=mix(c2,mix(vec3(.019,.014,.012),mix(vec3(.034,.031,.016),crown2,band(.59,.92,spray)),band(.22,.73,leaves)),1.-band(.005,.046,px));
  // Stage 3 albedo: gnarled dark mahogany-umber woody rim + crisp pale silvery Cladonia lichen & golden Molinia gaps
  vec3 woodyMat = mix(vec3(0.068, 0.044, 0.034), vec3(0.19, 0.102, 0.088), C.cushionRim * (0.6 + 0.4 * sprig));
  vec3 oldMauve = mix(vec3(0.25, 0.115, 0.165), vec3(0.30, 0.155, 0.08), openAmt);
  vec3 outerRim = mix(woodyMat, oldMauve, band(0.48, 0.86, C.cushionRim) * 0.54);
  vec3 lichen   = mix(vec3(0.21, 0.19, 0.13), vec3(0.33, 0.32, 0.24), micro);
  vec3 molinia  = mix(vec3(0.32, 0.20, 0.066), vec3(0.62, 0.49, 0.20), fine);
  vec3 gapFloor = mix(lichen, molinia, band(0.36, 0.74, fb2(q * 1.15 + vec2(-3.2, 1.8))));
  gapFloor = mix(vec3(0.075, 0.056, 0.042), gapFloor, band(0.18, 0.50, micro));
  vec3 c3 = mix(outerRim, gapFloor, band(0.04, 0.62, C.senGap / max(C.stageW.w, 0.15)));

  // Exact partition-of-unity blend with subtle dark charred-litter margin along fire-edge transitions
  float heath=band(.26,.69,fb3(q*.094+5.)+.19*(fine-.5));
  c1*=.41+.78*heath;
  c0=mix(c0,vec3(.122,.083,.051),heath*.59);
  c2*=.57+.57*heath;
  vec3 moorCol = C.stageW.x * c0 + C.stageW.y * c1 + C.stageW.z * c2 + C.stageW.w * c3;
  float unmanaged=band(110.,350.,length(q));
  moorCol=mix(moorCol,mix(vec3(.071,.044,.041),vec3(.245,.16,.058),band(.36,.72,fb3(q*.027)+.25*(heath-.5))),unmanaged*.88);
  float straw=band(.45,.71,fb3(q*vec2(.25,.46))+.32*(fine-.5)+.22*(micro-.5));
  moorCol=mix(moorCol,vec3(.316,.189,.049)*(.53+fine),straw*(.71*C.stageW.y+.32*C.stageW.w));
  float edgeEntropy = 1.0 - max(max(C.stageW.x, C.stageW.y), max(C.stageW.z, C.stageW.w));
  float charMargin = band(0.12, 0.45, edgeEntropy) * band(0.42, 0.76, micro);
  moorCol = mix(moorCol, vec3(0.055, 0.042, 0.034), charMargin * 0.48);

  // Wet peat beck channel with emerald sphagnum moss margins
  float bd = beckDist(q);
  float beckMask = 1.0 - band(1.0, 4.2, bd);
  vec3 sphagnum = mix(vec3(0.10, 0.21, 0.048), vec3(0.24, 0.34, 0.068), micro);
  vec3 wetPeat  = mix(vec3(0.038, 0.030, 0.024), vec3(0.075, 0.055, 0.038), fine);
  moorCol = mix(moorCol, mix(wetPeat, sphagnum, band(0.75, 2.5, bd)), beckMask * 0.88);

  float rush=(1.-band(.75,5.7,bd+4.*(fb2(q*.45)-.5)))*band(.22,.74,fine+.24*micro);
  moorCol=mix(moorCol,vec3(.335,.221,.074)*(.48+sprig),rush);
  // Coarse fractured Millstone Grit sandstone: warm buff quartz grit, iron-stained bands, pale lichen crusts
  vec2 face=vec2(q.x*.89-q.y*.46,p.y+.045*q.x)+.052*fb2(q*6.2+p.y);
  float crust=fb3(face*5.8+.5*fb2(q*5.));
  float strata = ridge2(vec2(q.x * 0.5 + q.y * 0.35, p.y * 4.2 + 0.4 * fb2(q * 0.6)));
  float gritGrain = vnoise(face * 32.0 + vec2(3.4, -7.1));
  vec3 gritDark = vec3(0.147, 0.137, 0.133);
  vec3 gritBuff = mix(vec3(0.29, 0.25, 0.20), vec3(0.47, 0.40, 0.30), 0.55 * crust + 0.45 * gritGrain);
  vec3 gritIron = vec3(0.42, 0.27, 0.15);
  vec3 gritLich = vec3(0.48, 0.53, 0.40);
  vec3 rockCol  = mix(gritDark, gritBuff, 0.32 + 0.68 * band(0.40, 0.84, N.y));
  rockCol       = mix(rockCol, gritIron, band(0.46, 0.80, fb2(q * 0.65 + 4.0)) * 0.46);
  rockCol       = mix(rockCol, gritLich, band(0.56, 0.82, crust) * band(0.65, 0.92, N.y) * 0.62);
  rockCol      *= (0.72 + 0.36 * strata) * (1.0 - 0.65 * jointCrack);

  float chips=fb2(face*vec2(22.,53.));
  float flake=fb3(face*vec2(3.8,16.)+crust*1.22);
  rockCol=mix(rockCol,vec3(.28,.21,.13),band(.47,.69,flake)*.42);
  rockCol*=.54+.58*crust+.27*chips;
  rockCol=mix(rockCol,vec3(.46,.478,.322),band(.59,.721,crust+.17*(chips-.5))*.94);
  rockCol*=.24+.63*flake+.52*chips;
  float s1 = vnoise(q * 15.0) - 0.5;
  float s2 = vnoise(q * 15.0 + vec2(5.1, -3.7)) - 0.5;
  float s3 = vnoise(q * 36.0) - 0.5;
  float rPit1 = fb3(face * 4.2 + vec2(2.3, -1.7)) - 0.5;
  float rPit2 = fb3(face * 9.5 + vec2(-4.1, 3.8)) - 0.5;
  vec3 heathBump = vec3(s1 + 0.55 * s3, 0.0, s2 - 0.55 * s3) * (0.85 * mFade * (1.0 - 0.55 * C.senGap));
  vec3 rockBump  = vec3(strata - 0.5 + 0.5 * jointCrack + 0.6 * rPit1, 0.0, (micro - 0.5) + 0.6 * rPit2) * (0.45 * mFade);
  N = normalize(N + mix(heathBump, rockBump+vec3(chips-.5,flake-.5,crust-.5)*.51*mFade, rockM));

  albedo = mix(moorCol, rockCol, band(.026,.84,rockM+.19*rockM*(chips-.5)));
  rough  = mix(0.94, 0.62, rockM);
  rough  = mix(rough, 0.32, (1.0 - band(0.2, 1.3, bd)) * (1.0 - rockM));
}

bool rayEllipsoid(vec3 ro, vec3 rd, vec3 center, vec3 rad, out float t0, out float t1) {
  vec3 oc = (ro - center) / rad;
  vec3 dv = rd / rad;
  float a = dot(dv, dv);
  float b = dot(oc, dv);
  float c = dot(oc, oc) - 1.0;
  float disc = b * b - a * c;
  if (disc <= 0.0) return false;
  float sqD = sqrt(disc);
  t0 = (-b - sqD) / a;
  t1 = (-b + sqD) / a;
  return t1 > 0.0;
}

bool rayTwig(vec3 ro, vec3 rd, vec3 a, vec3 b, float r0, float r1, float lo, float hi,
             inout float bestT, inout vec3 bestN) {
  vec3 ba = b - a;
  float L = length(ba);
  if (L < 1e-4) return false;
  vec3 ax = ba / L;
  vec3 oc = ro - a;
  float rdAx = dot(rd, ax);
  float ocAx = dot(oc, ax);
  vec3 rdP = rd - rdAx * ax;
  vec3 ocP = oc - ocAx * ax;
  float A = dot(rdP, rdP);
  if (A < 1e-6) return false;

  float h=clamp((ocAx-rdAx*dot(ocP,rdP)/A)/L,0.,1.);
  float at=dot(a+h*ba-ro,rd);
  if(at<lo||at>=min(hi,bestT))return false;
  vec3 cp=a+h*ba;
  float r=mix(r0,r1,h);
  vec3 offset=ro+rd*at-cp;
  float delta=r*r-dot(offset,offset);
  if(delta<=0.)return false;
  at-=sqrt(delta);
  vec3 pt=ro+at*rd;
  bestT = at;
  bestN = normalize(pt - cp);
  return true;
}

// Explicit near-field 3D heather crown plumes, burnt pioneer sticks & golden Molinia gap-grass
// on an obliquely rotated DDA lattice so foreground silhouettes read as rich woody moorland bushes!
struct SprigHit {
  bool  hit;
  float t;
  vec3  normal;
  vec3  albedo;
  float occl;
  int   stage;
  bool  isGapGrass;
  bool  isMixedEdge;
  float lodW;
};

SprigHit traceHeatherSprigs(vec3 ro, vec3 rd, float maxT, float phase, float openAmt, bool refMode, bool under) {
  SprigHit S;
  S.hit = false; S.t = maxT; S.normal = vec3(0.0, 1.0, 0.0); S.albedo = vec3(0.0);
  S.occl = 1.0; S.stage = 0; S.isGapGrass = false; S.isMixedEdge = false; S.lodW = 0.0;

  float CELL=under?.285:.59;
  mat2 grid=under?mat2(.8,-.6,.6,.8):mat2(.70710678,.70710678,-.70710678,.70710678);
  float lodNear = refMode ? 18. : 9.;
  float lodFar  = refMode ? 25. : 15.;
  if(under){lodNear=4.2;lodFar=6.9;}
  float tLim = min(maxT, lodFar);
  if (tLim <= 0.05) return S;

  vec2 roR = grid * (ro.xz + rd.xz * 0.05);
  vec2 rdR = grid * rd.xz;

  vec2 cell = floor(roR / CELL);
  vec2 stepDir = sign(rdR);
  vec2 invRd = 1.0 / (abs(rdR) + vec2(1e-6));
  vec2 tDelta = CELL * invRd;
  vec2 nextBnd = (cell + step(0.0, rdR)) * CELL;
  vec2 tMax = (nextBnd - roR) / (rdR + vec2(sign(rdR.x + 1e-7) * 1e-6, sign(rdR.y + 1e-7) * 1e-6));
  if (abs(rdR.x) < 1e-5) tMax.x = 1e6;
  if (abs(rdR.y) < 1e-5) tMax.y = 1e6;

  if(ro.y+min(0.,rd.y)*tLim>height(ro.xz)+1.2 && ro.z>20. && abs(ro.x)<9.)return S;
  float tCell = 0.05;
  int maxCells = refMode ? 64 : 44;

  for (int stepIdx = 0; stepIdx < 64; stepIdx++) {
    if (stepIdx >= maxCells || tCell >= min(tLim, S.t)) break;

    vec3 h = hash32(cell + vec2(23.1, -17.9));
    vec2 drift=(h.xy-.5)*(under?.132:.309);
    vec2 gridPos = (cell+.5)*CELL+drift;
    vec2 rootXZ = transpose(grid) * gridPos;

    float rockM, jointC;

    float subH = substrateHeight(rootXZ, rockM, jointC);
    if (rockM < 0.32 && beckDist(rootXZ) > 1.2) {
      CanopySample C = sampleCanopy(rootXZ, rockM);
      float rootY = subH + C.canopyH;
      vec3 rootPos = vec3(rootXZ.x, rootY, rootXZ.y);
      float wind = moorWind(rootXZ, phase)*(.72+.54*h.z);

      // Stochastic stage pick weighted by C.stageW so explicit 3D sprigs mix naturally across fire edges!
      float pick = hash12(cell * 1.91 + vec2(41.2, -13.7));
      int st = (pick < C.stageW.x) ? 0
             : (pick < C.stageW.x + C.stageW.y) ? 1
             : (pick < C.stageW.x + C.stageW.y + C.stageW.z) ? 2 : 3;

      bool inGap = (st == 3 && C.senGap > 0.30);
      float vigor=band(.24,.74,fb2(rootXZ*.72)+.21*(C.cushionRim-.5));
      float flush=band(.28,.72,fb2(rootXZ*1.17+14.)+.14*(h.y-.5));
      float hSpan=(inGap?.43:.298)*(.38+.46*h.z+.36*vigor+.16*flush)*(under?.68:1.);
      float e0,e1;
      if(rayEllipsoid(ro,rd,rootPos+vec3(0,.09,0),under?vec3(.191,.46,.191):vec3(.338,.73,.338),e0,e1)){
        float tNear=max(.01,e0),tFar=min(S.t,e1);
        if(tFar>tNear){
          float bestT=tFar;
          vec3 bestN=vec3(0,1,0),bestC=vec3(0);
          float bestO=.6;
          bool found=false,gapGrass=inGap;
          int count=int((under?25.:39.)*(.23+.68*vigor+.41*h.x+.17*flush));
          for(int j=0;j<58;j++){
            if(j>=count)break;
            vec3 seed=hash32(cell*4.3+vec2(17.7,float(j)*2.71));
            vec2 spoke=seed.xy-.5;
            vec3 a=rootPos+vec3(spoke.x*.088,-.092,spoke.y*.088);
            float rise=(.28+.72*seed.z)*hSpan*(st==2?1.:.74);
            vec2 lean=spoke*(under?.189:.38)+vec2(wind*rise*.53,.05*(vigor-.5));
            float limit=.5*CELL-(under?.035:.049);
            lean=transpose(grid)*(clamp(drift+grid*lean,-limit,limit)-drift);
            lean*=min(1.,(under?.101:.204)/max(.001,length(lean)));
            vec3 b=rootPos+vec3(lean.x,rise,lean.y);
            bool charred=st==0 && seed.x<.66;
            float rad=inGap?.0026:charred?.0037:.0034;
            vec3 leaf=st==1||st==0?vec3(.18,.22,.047):mix(vec3(.125,.142,.042),vec3(.18,.073,.021),openAmt);
            if(inGap)leaf=vec3(.52,.33,.088);
            if(charred)leaf=vec3(.038,.032,.031);
            if(rayTwig(ro,rd,a,b,rad,.0018,tNear,bestT,bestT,bestN)){
              found=true;
              float tip=band(-.04,rise,ro.y+bestT*rd.y-rootPos.y);
              bestC=mix(vec3(.04,.024,.014),leaf,tip);
              bestO=.32+.55*tip;
            }
            if(inGap||charred)continue;
            // Basal leaf fans emerge at a shallower angle than the flowering tips.
            vec3 axis=b-a;
            if(under && seed.y>.29){
              vec3 axil=a+.37*axis;
              vec3 tip=axil+vec3(.082*(seed.z-.5),.058+.046*seed.x,.081*(seed.y-.5));
              vec2 limitXZ=grid*tip.xz-gridPos+drift;
              tip.xz=transpose(grid)*(gridPos-drift+clamp(limitXZ,-.135,.135));
              if(rayTwig(ro,rd,axil,tip,.0068,.0013,tNear,bestT,bestT,bestN)){
                found=true;
                bestC=leaf*(.43+.72*seed.z);
                bestO=.46;
              }
            }
            float t0=dot(a-ro,rd);
            vec3 lateral=cross(rd,axis);
            if(abs(dot(lateral,a-ro))>.085*length(lateral)||t0>bestT+.43)continue;
            vec3 floret=mix(mix(vec3(.39,.076,.267),vec3(.74,.322,.622),.48*seed.y+.52*h.z),vec3(.4,.135,.049),openAmt);
            for(int k=0;k<6;k++){
              vec3 f=hash32(seed.xy*64.+float(k)*7.9);
              float t=.055+.85*(float(k)+.65*f.y)/5.65;
              vec3 fork=a+axis*t;
              vec3 endPt=fork+vec3(f.x-.5,.48+f.z*.57,f.y-.5)*(.097-.053*t)*(under?.73:1.);
              bool bloom=st==2 && k>=2 && seed.z>(under?.78-.4*flush:.69-.2*vigor-.43*flush);
              if(rayTwig(ro,rd,fork,endPt,bloom?.0022:.004,bloom?.0007:.0011,tNear,bestT,bestT,bestN)){
                found=true;
                float bud=f.y;
                bestC=(bloom?mix(leaf,floret,.38):leaf)*(.54+.6*f.x)*(.72+.42*bud);
                bestO=.29+.68*t;
              }
              // Separate bells on alternating sides of the raceme.
              vec3 stem=endPt-fork;
              vec3 across=cross(rd,stem);
              float len2=max(1.e-10,dot(across,across));
              if(bloom && sq(dot(across,ro-fork))<.000055*len2){
                float u=dot(cross(rd,ro-fork),across)/len2;
                int m=int(clamp(floor(u*8.),1.,7.));
                for(int l=-1;l<=1;l++){
                  int id=m+l;
                  if(id<1||id>8)continue;
                  float g=float(id);
                  float theta=g*2.62+f.x*19.;
                  float hBud=(g-.28*f.y)*.125;
                  vec3 at=fork+stem*hBud;
                  vec3 side=vec3(cos(theta),.67+f.x,sin(theta));
                  float size=(.0046-.0017*hBud)*(.77+.41*f.z);
                  if(rayTwig(ro,rd,at,at+size*side,size*.55,size*.88,tNear,bestT,bestT,bestN)){
                    found=true;
                    bestC=floret*(.42+.56*hBud+.27*f.y)*(.63+.47*flush);
                    bestO=.38+.56*t;
                  }
                }
              }
            }
          }
          if (found && bestT < S.t) {
            S.hit = true; S.t = bestT; S.normal = bestN; S.albedo = bestC; S.occl = bestO;
            S.stage = st; S.isGapGrass = gapGrass; S.isMixedEdge = C.mixedEdge;
            S.lodW = band(lodNear, lodFar, bestT);
          }
        }
      }
    }

    if (tMax.x < tMax.y) {
      tCell = tMax.x; tMax.x += tDelta.x; cell.x += stepDir.x;
    } else {
      tCell = tMax.y; tMax.y += tDelta.y; cell.y += stepDir.y;
    }
  }
  return S;
}

vec3 idColor(float id) {
  float a = TAU * fract(id * 7.618034);
  return 0.52 + 0.42 * cos(a + vec3(0.0, 2.094, 4.188));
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

void main() {
  float phase = fract(uTime / 3.0);
  float openAmt = sat(uOpen);
  int lightMode = (uLightMode != 0) ? uLightMode : (uLight == 2 ? 2 : 0);
  bool neutral = (lightMode == 1);

  vec3 eye = EYE, look = LOOK;
  int camSel = uView;
  if (camSel == 0 && uCamMode == 1) camSel = 1;
  if (camSel == 1) { eye = CLOSE;   look = CLOOK; }
  if (camSel == 2) { eye = REVERSE; look = RLOOK; }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y  += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (camSel == 1) ? 0.44 : 0.414;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_HERO);
  if (lightMode == 1)      sun = normalize(vec3(-0.60, 0.58, -0.55));
  else if (lightMode == 2) sun = normalize(vec3(-0.88, 0.14, -0.45));
  else if (lightMode == 3) sun = normalize(vec3(0.20, 0.20, -0.96));
  else if (uLight == 1)    sun = normalize(vec3(-0.30, 0.88, -0.36));

  vec3 sunCol = neutral          ? vec3(1.55)
              : lightMode == 2   ? vec3(2.45, 1.50, 0.82)
              : lightMode == 3   ? vec3(2.25, 1.66, 1.12)
              : uLight == 1      ? vec3(1.88, 1.84, 1.76)
                                 : vec3(2.55, 1.99, 1.43);
  vec3 skyAmb = neutral          ? vec3(0.32)
              : lightMode == 2   ? vec3(0.18, 0.26, 0.42)
                                 : vec3(0.34, 0.41, 0.56);
  vec3 bounceCol = neutral ? vec3(0.18) : vec3(0.22, 0.15, 0.14);

  // Robust terrain raymarch (sufficient budget & adaptive far minimum step so grazing valley rays never leak sky)
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 270.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 1152 : 960;
  float stepMul = uReference ? 0.46 : .94;
  for (int i = 0; i < 1152; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= max(.001,t*.00036)) { hit = true; break; }
    lo = t;
    float hitEps = max(0.001, t * 0.00036);
    float minStep = max(0.42 * hitEps, t * 0.0026 * band(24.0, 85.0, t) * band(0.06, 0.28, gap));
    float bound = gap / (0.22 + max(0.0, -v.y) + (uReference ? 2.4 : 1.75) * length(v.xz));
    // Grazing rays can run along a crest for hundreds of iterations.
    // Once close to exhaustion advance by a fraction of a pixel along the ray.
    if(i>380)minStep=max(minStep,max(.008,t*.00072));
    float nearSlab=1.-band(5.,8.,length(p.xz-vec2(-6.,10.)));
    t += max(minStep, min(bound*stepMul*(1.-.54*nearSlab), mix(max(.55,t*.065),.16,nearSlab)));
  }

  vec3 color = sky(v, sun, neutral ? 1.0 : 0.0, phase);
  float terrainT = FAR;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)+max(.001,m*.00036)) lo = m; else t = m;
    }
    terrainT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float e = max(0.015, footprint * 1.33);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 albedo;
    float rough, rockM;
    CanopySample C;
    terrainMaterial(p, normal, footprint, openAmt, albedo, rough, rockM, C);

    float vis = 1.0;
    float reach = .051;
    vec3 shOrg = p + normal * (.035+.065*band(38.,170.,t));
    for (int i = 0; i < 42; i++) {
      vec3 a = shOrg + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 7.5 * g / reach);
      if (vis < 0.01 || reach > 95.0) break;
      reach += clamp(g * 0.52, 0.05 + 0.02 * reach, 0.50 + 0.16 * reach);
    }
    vis = mix(sat(vis),.62,band(48.,255.,t)*.56);
    float dapple = neutral ? 1.0 : cloudDapple(q)*(.77+.48*band(.17,.7,fb2(q*.041+1.)));

    float cushionAO = mix(0.51 + 0.49 * C.cushionRim, 1.0, sat(rockM + C.senGap));
    float nd = max(dot(normal, sun), 0.0);
    float wrapNd = mix(sat((dot(normal, sun) + 0.25) / 1.25), nd, rockM);

    vec3 illum = (skyAmb * (0.45 + 0.55 * normal.y) + bounceCol * (0.50 - 0.50 * normal.y)) * cushionAO
               + sunCol * wrapNd * vis * dapple * (0.72 + 0.28 * cushionAO);
    vec3 groundCol = albedo * illum;

    vec3 hV = normalize(sun - v);
    float specPow = mix(48.0, 16.0, rough);
    float specGain = mix(.24,.014,rough)*(.94-.63*rockM);
    groundCol += sunCol * pow(max(dot(normal, hV), 0.0), specPow) * vis * dapple * band(0.0, 0.12, nd) * specGain;

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.4);
    float sssGain = (lightMode == 3) ? 0.85 : 0.28;
    groundCol += albedo * (neutral ? vec3(0.30) : vec3(1.25, 0.80, 0.92)) * backLit * vis * dapple * sssGain * (1.0 - rockM) * C.cushionRim;

    float haze = 1.0 - exp(-t / HAZE * (.48+1.24*band(130.,690.,t)));
    vec3 fogCol = mix(vec3(.262,.395,.612), sky(vec3(v.x, 0.035, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.91, 0.37);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(groundCol, fogCol, haze);

    if (uDebug == 1) {
      // Mechanism-specific diagnostic: blended stage weights + cyan senescent gaps + white organic fire edges
      vec3 sCol = C.stageW.x * vec3(0.92, 0.28, 0.12)
                + C.stageW.y * vec3(0.22, 0.82, 0.28)
                + C.stageW.z * vec3(0.72, 0.18, 0.86)
                + C.stageW.w * vec3(0.92, 0.74, 0.16);
      sCol = mix(sCol, vec3(0.08, 0.94, 0.96), sat(C.senGap * 1.45) * 0.92);
      sCol = mix(sCol, vec3(0.42, 0.45, 0.50), rockM * 0.92);
      float edgeBand = 1.0 - band(0.0, 0.95, C.edgeDist);
      sCol = mix(sCol, vec3(0.98, 0.98, 0.98), edgeBand * 0.65);
      color = sCol * (0.50 + 0.50 * sat(nd + 0.25)) * (0.75 + 0.25 * cushionAO);
    } else if (uDebug == 2) {
      vec3 pCol = idColor(C.domId) * 0.78;
      float edgeLine = 1.0 - band(0.0, 0.70, C.edgeDist);
      float contour = 1.0 - band(0.0, 0.055, abs(fract(p.y * 0.5) - 0.5));
      pCol = mix(pCol, vec3(0.98, 0.98, 0.98), edgeLine * 0.85);
      pCol = mix(pCol, vec3(0.10, 0.12, 0.15), contour * 0.45);
      pCol = mix(pCol, vec3(0.95, 0.42, 0.14), rockM * 0.82);
      color = pCol * (0.55 + 0.45 * sat(nd + 0.25));
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.06, 0.08, 0.11);
  }

  // Stratify only the leafy layer, holding the ground intersection fixed.
  vec3 baseColor=color;
  vec3 resolved=vec3(0.);
  vec3 central=v;
  int samples=terrainT<16. ? 4:1;
  for(int sampleId=0;sampleId<4;sampleId++){
    if(sampleId>=samples)break;
    color=baseColor;
    vec2 offset=sampleId==0?vec2(-.375,.125):sampleId==1?vec2(.125,.375):sampleId==2?vec2(.375,-.125):vec2(-.125,-.375);
    v=samples==1?central:normalize(central+(right*offset.x+up*offset.y)*2.*fovScale/uResolution.y);
  SprigHit S = traceHeatherSprigs(eye, v, terrainT, phase, openAmt, uReference,false);
  if(terrainT<14.){SprigHit U=traceHeatherSprigs(eye,v,min(terrainT,S.t),phase,openAmt,uReference,true);if(U.hit && U.t<S.t)S=U;}
  if (S.hit) {
    vec3 pos = eye + v * S.t;
    float wrapDiff = sat((dot(S.normal, sun) + 0.42) / 1.42);
    float dapple = neutral ? 1.0 : cloudDapple(pos.xz);

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.2);
    float sssGain = (lightMode == 3) ? .86 : .29;
    vec3 sss = S.albedo * (neutral ? vec3(0.35) : vec3(1.30, 0.95, 0.82)) * backLit * sssGain;

    vec3 amb = skyAmb * (0.50 + 0.50 * S.normal.y) * S.occl + bounceCol * 0.40;
    float facing=band(.18,.8,S.occl);
    vec3 spCol=S.albedo*(amb+sunCol*dapple*(.112+.89*wrapDiff)*S.occl)*(.61+.49*facing)+sss*facing;

    float haze = 1.0 - exp(-S.t / HAZE);
    vec3 fogCol = mix(vec3(.262,.395,.612), sky(vec3(v.x, 0.035, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.91, 0.37);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    spCol = mix(spCol, fogCol, haze);

    if (uDebug == 1) {
      vec3 sCol = S.isGapGrass ? vec3(0.10, 0.96, 0.96)
                : (S.stage == 0) ? vec3(0.98, 0.34, 0.14)
                : (S.stage == 1) ? vec3(0.24, 0.92, 0.32)
                : (S.stage == 2) ? vec3(0.80, 0.24, 0.96)
                                 : vec3(0.98, 0.80, 0.20);
      spCol = sCol * (0.52 + 0.48 * S.occl);
    } else if (uDebug == 2) {
      vec3 lodC = mix(vec3(0.14, 0.95, 0.36), vec3(0.94, 0.22, 0.84), S.lodW);
      if (S.isMixedEdge) lodC = mix(lodC, vec3(0.98, 0.92, 0.16), 0.50);
      spCol = lodC * (0.52 + 0.48 * S.occl);
    }

    color = mix(color, spCol, 1.0 - smoothstep(0.68, 1.0, S.lodW));
  }

    resolved+=color;
  }
  color=resolved/float(samples);
  if (uDebug == 0) {
    color = aces(color * 1.08);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }

  fragColor = vec4(outCol, 1.0);
}
