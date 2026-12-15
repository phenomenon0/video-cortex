#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-40-mangrove-prop-root-creek
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT):
//   https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT):
//   https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Intertidal creek bathymetry, saline elevation-band recruitment model, branching prop-root arch
// geometry, and mirror-water reflection traversal are original derivations for this study.
precision highp float;
precision highp int;

// Tropical red-mangrove (Rhizophora) tidal creek at golden low tide:
// instanced branching prop-root arches rooted across saline intertidal elevation bands,
// glistening exposed mudbanks, and mirror-calm brackish creek water reflecting root vaults & canopies.
// World coordinates in metres; +Y up; low-tide water plane at y = 0.00 m.
//
// Uniforms (uResolution alone renders the hero frame):
//   uView      : 0=hero skiff-level creek vista, 1=close-up on branching prop-root arches & mudbank,
//                2=reverse look downstream around creek bend
//   uCamMode   : 1=macro close-up (aliases uView==1 when uView==0 and no custom uEye/uTarget)
//   uEye,uTarget: custom world camera in metres when distinct
//   uSlide     : lateral camera offset in metres
//   uLight     : 0=warm golden-hour estuary sun, 1=high tropical midday, 2=low grazing side light
//   uLightMode : 0=hero, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug     : 0=beauty, 1=inundation depth vs saline recruitment elevation bands & tidal contours,
//                2=prop-root arch hierarchy (primary/secondary forks), instance IDs & root anchors
//   uTime      : elapsed seconds (3.0 s seamless capillary-ripple & humid breeze loop)
//   uReference : finer terrain/water traversal & extended secondary prop-root forks + mirror reflections
uniform vec2 uResolution;
uniform float uTime, uSlide, uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode;
uniform bool uReference;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return a<b?smoothstep(a,b,x):1.-smoothstep(b,a,x); }

// David Hoskins, Hash without Sine (MIT)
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
vec3 hash32(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yxz + 33.33);
  return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);
float fbm4(vec2 p) {
  return 0.52 * vnoise(p) + 0.26 * vnoise(ROT * p * 2.03 + 17.1) +
         0.14 * vnoise(p * 4.19 - 8.3) + 0.08 * vnoise(ROT * p * 8.37 + 3.1);
}
float fbm3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(ROT * p * 2.05 + 11.7) +
         0.15 * vnoise(p * 4.13 - 5.2);
}

// Scene scale & elevation constants (metres, +Y up, low-tide water level = 0.00 m)
const float UNIT = 4.5;
const float FAR = 760.0;
const float SLOPE = 1.24;
const float HAZE = 124.0;
const float WATER_Y = 0.0;
const float HIGH_TIDE_Y = 0.44;
const float WDEPTH = 0.46;
const float TREE_CELL = 4.6;

// Camera presets: world Y added on top of max(height, WATER_Y) when uEye == uTarget
const vec3 EYE_HERO = vec3(-3.21, .88, -19.1);
const vec3 LOOK_HERO = vec3(1.72, 1.32, -7.0);
const vec3 EYE_CLOSE = vec3(-2.95, .78, -17.4);
const vec3 LOOK_CLOSE = vec3(1.22, 1.00, -14.09);
const vec3 EYE_REV = vec3(4.5, 1.51, 44.0);
const vec3 LOOK_REV = vec3(-1.5, 1.25, -14.0);
const vec3 SUN_HERO = vec3(.021, .315, .93);

// Sinuous tidal mangrove creek channel with a broad exposed low-tide mud pointbar & side rills
float creekDistance(vec2 p, out float sideRill, out float bankSide) {
  vec2 wp = p + vec2(2.0 * (fbm3(p * 0.042) - 0.5), 1.8 * (fbm3(p * 0.038 + 6.4) - 0.5));
  // Main sinuous creek axis winding gently from foreground around a right-hand bend then opening to estuary
  float axis = 5.8 * sin(wp.y * 0.052 + 0.35) + 2.4 * sin(wp.y * 0.115 - 0.9);
  float dx = wp.x - axis;
  bankSide = dx; // >0 is the right-hand accreting mud pointbar
  // Channel widens gracefully toward distant estuarine bay (z > 120 m)
  float halfW = 4.6 + 1.4 * sin(wp.y * 0.068 + 1.1) + 18.0 * band(95.0, 240.0, wp.y);
  float mainCh = abs(dx) / halfW;

  // Shallow intertidal side tributary creek branching right behind the foreground mudbank
  float branchAxis = wp.y - (26.0 + 0.36 * wp.x + 3.2 * sin(wp.x * 0.11));
  float branch = abs(branchAxis) / (2.4 + 0.06 * max(0.0, wp.x)) + (1.-band(-4.,3.,dx)) * 1.4;
  // Secondary drainage rills incised across exposed intertidal mudbars
  float rillPhase = wp.y * 0.42 + 2.2 * sin(wp.x * 0.24);
  sideRill = abs(fract(rillPhase * 0.16) - 0.5) * 2.0;

  return min(mainCh, branch + 0.18);
}

// Fine tidal current ripples & silt micro-bars shared identically above AND below clear shallows
float mudRippleField(vec2 p) {
  vec2 q = p + 0.85 * vec2(fbm3(p * 0.35) - 0.5, fbm3(p * 0.35 + 4.2) - 0.5);
  float r1 = sin(q.x * 3.8 + q.y * 1.1 + 1.6 * vnoise(q * 0.95));
  float r2 = sin(q.x * 7.6 - q.y * 2.3 + 2.0 * vnoise(q * 1.8 + 3.1)) * 0.42;
  return (r1 + r2) * 0.016;
}

// Estuarine bathymetry & saline elevation bands (metres relative to WATER_Y = 0.00 m)
float height(vec2 p) {
  float rill, bankSide;
  float cd = creekDistance(p, rill, bankSide);

  // Broad, gently shelving submerged mud toe (strongest on the right-hand accreting pointbar!)
  // Thalweg (-1.02 m) -> shallow submerged mud apron (-0.30..0.00 m) -> irregular wet mudbank (0.00..0.38 m) -> terrace
  float rightApron = band(-1.5, 4.5, bankSide);
  float cdToe = cd + 0.28 * (fbm4(p * 0.13 + vec2(1.7, -3.4)) - 0.46) +
                0.12 * (fbm3(p * 0.34 + vec2(-2.1, 5.2)) - 0.5);
  // Gently graded submerged mud shelf so waterline is a wide irregular mud-to-shallows gradient, never a hard cut
  float shelfSpan = mix(1.38, 1.72, rightApron);
  float channelProfile = -1.02 +
                         0.80 * band(0.24, 0.92, cdToe) +
                         0.44 * band(0.68, shelfSpan, cdToe) +
                         0.94 * band(shelfSpan - 0.24, shelfSpan + 1.15, cdToe);

  // Scalloped low-tide mud tongues, shallow silt bars & intertidal drainage runnels crossing y = 0.00 m
  float barNoise = 0.24 * (fbm4(p * 0.068 + vec2(2.3, -1.7)) - 0.44) +
                   0.10 * (fbm3(p * 0.22 + vec2(6.1, 2.8)) - 0.5) * band(0.42, 1.55, cd);
  float mudRill = (1.0 - band(0.05, 0.30, rill)) * 0.09 * band(0.62, 1.65, cd) * (1.0 - band(1.85, 2.75, cd));
  float ripples = mudRippleField(p) * band(0.35, 0.85, cd) * (1.0 - band(1.65, 2.45, cd));
  float microMud = (.033*(fbm3(p*3.2)-.5)+.14*(fbm3(p*1.3+38.)-.51))*band(.7,1.3,cd) + 0.065 * fbm3(p * 0.42) + ripples - mudRill;

  // Gentle inland supratidal rise away from creek + distant hazy coastal headland hills (+Z & -Z)
  float inlandBerm = 1.45 * band(2.2, 5.2, cd) * (0.65 + 0.55 * fbm3(p * 0.028));
  float estuaryOpen = band(125.0, 265.0, p.y) * (1.0 - band(28.0, 115.0, abs(p.x - 10.0)));
  if(abs(p.y)<129.)return channelProfile+barNoise+microMud+inlandBerm-.85*estuaryOpen;
  float farHills = band(235.0, 560.0, p.y) * (36.0 * sq(fbm3(p * 0.0055 + 2.1)) + 16.0 * fbm3(p * 0.012));
  farHills *= 0.45 + 0.55 * band(35.0, 150.0, abs(p.x - 18.0));
  float southHills = band(130.,440.,-p.y) * (30.0 * sq(fbm3(p * 0.0062 + 7.4)) + 12.0 * fbm3(p * 0.014));

  float h = channelProfile + barNoise + microMud + inlandBerm - 0.85 * estuaryOpen + farHills + southHills;
  return h;
}

// High-contrast categorical palette for per-instance diagnostics
vec3 categoricalHue(float h) {
  float a = h * TAU;
  return clamp(0.52 + 0.44 * cos(a + vec3(0.0, 2.094, 4.189)), 0.0, 1.0);
}

// ============================================================================
// SALINE ELEVATION-BAND MANGROVE RECRUITMENT & INSTANCE MODEL
// ============================================================================
float recruitmentSuitability(float elev) {
  // Pioneers tolerate shallow low-tide inundation (-0.14..0.06 m) via tall stilt roots;
  // optimal red-mangrove (Rhizophora) recruitment band sits at +0.06..1.15 m;
  // inland back-mangrove canopy continues gently into upper berm up to ~1.95 m so banks stay lush.
  float wetEdge = band(-0.14, 0.14, elev);
  float dryEdge = 1.0 - band(1.22, 2.05, elev);
  return wetEdge * dryEdge;
}

struct MangroveInst {
  bool valid;
  vec2 cellId;
  float seed;
  vec2 root;
  float base;         // mud elevation at tree root (m)
  float stiltH;       // height of elevated trunk collar above mud (m)
  float stiltSpread;  // radial reach of arching prop-root skirt (m)
  float totalH;       // total tree height above mud (m)
  float crownR;       // lush tropical canopy radius (m)
  float zoneFrac;     // 0 = creekside wading fringe (tall wide stilts), 1 = upper saline terrace
  vec3 leafCol;
  vec3 barkDry;
  vec3 barkWet;
};

MangroveInst getMangrove(vec2 id) {
  MangroveInst mg;
  mg.valid = false;
  vec3 rnd = hash32(id + vec2(43.7, 19.3));
  vec2 root = (id + 0.09 + 0.82 * rnd.xy) * TREE_CELL;
  // Irregular cohorts occupy levees left by previous tidal channels.
  float exposure=vnoise(root*.087+33.);
  root += .62*(vec2(exposure,vnoise(root*.11))-.5);

  // Keep camera boat-channel sightlines clear around hero, close, and reverse eyes
  float camClear = band(5.5, 10.5, length(root - EYE_HERO.xz)) *
                   band(3.2, 6.2, length(root - EYE_CLOSE.xz)) *
                   band(5.0, 9.5, length(root - EYE_REV.xz));
  camClear=max(camClear,0.55);

  bool elder=all(equal(id,vec2(0,-4))); if(elder) root=vec2(1.35,-14.8);
  float base = height(root);
  float suit = recruitmentSuitability(base);
  if (!elder && suit <= 0.04) return mg;

  // Slight organic clumpiness along mudbars & creek bends
  float patchD = 0.55 + .84 * exposure;
  float prob = sat(suit * patchD * camClear * 0.94);
  if (!elder && rnd.z >= prob) return mg;

  mg.valid = true;
  mg.cellId = id;
  mg.seed = hash12(id + vec2(113.2, 67.9));
  mg.root = root;
  mg.base = base;

  // Physiological zonation across the saline elevation band:
  // Creekside fringe (-0.12..0.48 m) -> tall, wide-striding prop-root arch cathedrals wading into creek;
  // Upper saline terrace (0.50..1.35 m) -> taller canopy, tighter shorter stilts.
  mg.zoneFrac = sat((base + 0.12) / 1.15);
  float grove=fbm3(root*.102+3.);
  float age = sat(.03+.48*mg.seed+.79*(grove-.21)+.45*exposure);
  float opening=1.-band(.26,.62,exposure);
  float damage=opening*band(.38,.82,rnd.y);
  mg.stiltH = mix(1.78, 0.78, mg.zoneFrac) * (0.80 + 0.40 * age);
  mg.stiltSpread = mix(2.78, 1.35, mg.zoneFrac) * (0.78 + 0.40 * age);
  mg.totalH = mix(4.9, 9.0, mg.zoneFrac * 0.65 + 0.35 * age) * (0.56 + 0.40 * hash12(id + 201.0)+.45*grove);
  mg.crownR = (1.62 + 1.92 * age) * (0.84 + 0.30 * hash12(id + 257.0));
  mg.totalH*=.67+.57*age-.41*damage;
  mg.totalH=max(mg.stiltH+1.1,mg.totalH);
  mg.crownR*=.76+.33*age-.29*damage;
  if(elder){mg.seed=.94; mg.stiltH=2.25;mg.stiltSpread=3.1;mg.totalH=8.5;}

  // Glossy tropical emerald-olive red-mangrove foliage + rich reddish-mahogany upper bark vs dark wet intertidal stilts
  vec3 deepEmerald = vec3(0.026, 0.095, 0.032);
  vec3 sunlitOlive = vec3(0.068, 0.145, 0.036);
  vec3 warmJade = vec3(0.034, 0.115, 0.044);
  mg.leafCol = mix(mix(deepEmerald, warmJade, hash12(id + 307.0)), sunlitOlive, 0.45 * mg.zoneFrac + 0.30 * rnd.x);
  mg.barkDry = mix(vec3(0.21, 0.105, 0.062), vec3(0.29, 0.145, 0.082), rnd.y);
  mg.barkWet = vec3(.041,.039,.027); // deep wet olive-ebony tidal stain contrasting sharply against sunlit mud & mirror water
  return mg;
}

// ============================================================================
// BRANCHING PROP-ROOT ARCH & UPPER LIMB INTERSECTION
// ============================================================================
// Intersects a tapered wood/root frustum with authentic tidal-zone wet staining below HIGH_TIDE_Y
float tissue(vec3 p){
  float z=floor(p.z), f=fract(p.z);
  vec2 uv=p.xy+vec2(17.,47.)*z;
  return mix(vnoise(uv),vnoise(uv+vec2(17.,47.)),f*f*(3.-2.*f));
}
void intersectRootSeg(vec3 o, vec3 v, vec3 aPt, vec3 bPt, float r0, float r1,
                      vec3 barkDry, vec3 barkWet, float seed, int partClass,
                      inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                      inout float occl, inout float wetMask, inout int hitPart) {
  vec3 axis = bPt - aPt;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;
  vec3 q = o - aPt;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L;
  float r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  float at=t;
  vec3 az=axis;
  if(disc>0. && abs(a)>1e-6){
    float d=(-b-sqrt(disc))/a;
    float y=oy+dy*d;
    if(d>.002 && d<t && y>=0. && y<=L){at=d;az=normalize(ox+dx*d);}
  }
  // Seal the proximal joint with a rounded cambium shoulder.
  float h=dot(q,v);
  vec3 miss=q-v*h;
  float cap=r0*r0-dot(miss,miss);
  if(cap>0.){
    float d=-h-sqrt(cap);
    if(d>.002 && d<at){at=d;az=normalize(q+d*v);}
  }
  if(at>=t)return;
  vec3 pos = o + v * at;
  // Bark fissures follow the growth direction with patches of raised lenticels.
  float blotch=tissue(pos*6.6);
  float resolve=1.-band(.41,1.5,at*100./uResolution.y);
  float flake=mix(.5,tissue(pos*97.),resolve);
  vec3 fibres=pos*vec3(58.,7.,58.)+blotch*2.4;
  float split=band(.6,.81,tissue(fibres))*band(.29,.64,blotch);
  float grain=.66*tissue(pos*vec3(32.,11.,32.)+blotch*2.)+.34*tissue(pos*55.);
  float tideJitter=.19*(blotch-.5)+.035*(flake-.5);
  float tidalWet=1.-band(.31,.50,pos.y+tideJitter);
  float crust=band(.52,.76,flake*.61+blotch*.39)*(1.-band(.06,.24,abs(pos.y-.29)));
  float pore=band(.74,.86,flake)*band(.36,.69,grain);
  float detail=1.-band(7.,25.,at);
  norm=normalize(az-k*axis+detail*(cross(axis,az)*(grain-.5-.41*split)*1.35+
                vec3(flake-.5,blotch-.5,grain-.5)*.54));
  albedo=mix(barkDry*vec3(.77,.99,1.19),barkWet,tidalWet*.92);
  albedo*=(1.-.56*resolve*split)*mix(.43,1.55,band(.19,.81,grain*.42+blotch*.58))*(1.+detail*(flake-.5)*.66);
  albedo=mix(albedo,vec3(.39,.36,.26),detail*(crust*.46+pore*.25));
  occl=(.70+.3*grain)*mix(.46,1.,band(.0,1.15,pos.y));
  wetMask = tidalWet;
  matId = 1; // mangrove bark / prop root
  hitPart = partClass; // 1 = trunk/limb, 2 = primary prop arch, 3 = secondary prop fork
  t = at;
}

// Glossy leathery tropical mangrove foliage dome cluster
void intersectMangroveFoliage(vec3 o, vec3 v, vec3 center, vec3 radii, vec3 leafBase,
                              float seed, float crownU, float tauP, bool fastPass,
                              inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                              inout float occl, inout float wetMask, inout int hitPart) {
  vec3 p = o - center;
  vec3 a = v / radii;
  vec3 b = p / radii;
  float aa = dot(a, a);
  float bb = dot(a, b);
  float d = bb * bb - aa * (dot(b, b) - 1.0);
  if (d <= 0.0) return;
  float mid = -bb / aa;
  float halfSpan = sqrt(d) / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  float leaves = 0.0;
  bool found = false;
  int steps = fastPass ? 6 : 11;
  float stride = max(0.025, (mid + halfSpan - nearT) / float(steps));
  float flutter = 0.017 * sin(2.0 * tauP + seed * TAU + center.x * 0.35);

  for (int j = 0; j < 11; j++) {
    if (j >= steps || at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = (pos.xz-center.xz) * 1.85 + pos.y * vec2(0.52, -0.70);
    float clump = 0.50 * vnoise(field * 2.1 + seed * 13.0) +
                  0.32 * vnoise((pos.xy + pos.z * 0.45) * 5.8 + seed * 7.0) +
                  0.18 * vnoise((pos.zy - pos.x * 0.38) * 12.2 + seed * 3.0);
    vec3 local=pos-center;
    float leafBlade = tissue(local*vec3(12.,29.,13.)+flutter);
    float micro = (1.0 - band(12.0, 44.0, at)) * (leafBlade - 0.5);
    float r2 = dot(radial, radial);
    float ang = atan(radial.z, radial.x);
    float lobe = 0.31 * cos(ang * 5.0 + seed * 11.0) + 0.22 * sin(ang * 7.0 - seed * 5.0);
    float fill = .68+.19*band(14.,47.,at) - 1.22*r2 + .54*lobe * length(radial)
                 + .95*(tissue(local*2.16+seed*20.)-.5);
    if (fill > (fastPass?.39:.52) + (clump - 0.45) * 1.44 + micro * (fastPass?.76:1.46)) {
      found = true;
      leaves = clump + 0.45 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 gN = normalize(radial / radii);
  vec2 f = pos.xz + pos.y * vec2(0.52, -0.68);
  // Crisp individual overlapping mangrove leaf-facet normals (prevents wide plastic blobs!)
  vec3 leafN = vec3(vnoise(f * 13.5 + 8.0 + flutter) - 0.5,
                    vnoise(pos.xy * 14.0) - 0.44,
                    vnoise(f * 12.8 + 19.0 - flutter) - 0.5);
  norm = normalize(gN + 3.3 * leafN);
  float outer = sat(0.50 * length(radial) + 0.50 * (radial.y * 0.5 + 0.5));
  float fineLeaf = tissue((pos-center)*vec3(13.,33.,13.));
  // Rich sunlit tropical green leaves with crisp olive-gold sunlit shoots
  vec3 shootCol = mix(leafBase * 0.62, leafBase * vec3(1.52, 1.46, 0.86), band(0.45, 0.92, outer) * 0.52);
  albedo = shootCol * (0.52 + 1.08 * sat(leaves) + 0.64 * fineLeaf);
  occl = sat(0.42 + 0.58 * outer) * (0.58 + 0.42 * crownU);
  // Store crisp per-leaf waxy specular glint mask in wetMask for foliage (matId == 2)
  wetMask = band(0.58, 0.90, fineLeaf) * band(0.35, 0.85, outer);
  matId = 2; // waxy tropical mangrove foliage
  hitPart = 4; // canopy
  t = at;
}

// Evaluates one mangrove instance: branching prop-root arches rooted to actual mud height + upper limbs + canopy
void visitMangroveCell(vec3 o, vec3 v, vec2 id, float maxRange, float tauP, bool fastPass, bool refDetail,
                       inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                       inout float occl, inout float wetMask, inout vec3 diag1, inout vec3 diag2) {
  vec2 cell=(id+.5)*TREE_CELL-o.xz;
  vec2 nearest=cell-v.xz*clamp(dot(cell,v.xz)/max(dot(v.xz,v.xz),.00001),0.,min(t,maxRange));
  if(dot(nearest,nearest)>72.)return;
  MangroveInst mg = getMangrove(id);
  if (!mg.valid) return;

  // Conservative bounding cylinder covering wide-striding prop-root arches & overhanging crown
  vec2 rel = mg.root - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float boundR = max(mg.crownR * 1.82, mg.stiltSpread * 1.76) + .89;
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float reach = sqrt(ds / max(vv, 1e-6));
  float startT = max(0.0, proj - reach);
  float endT = min(t, proj + reach);
  if (startT > endT || startT > maxRange) return;

  float y0 = o.y + v.y * startT;
  float y1 = o.y + v.y * endT;
  if (min(y0, y1) > mg.base + mg.totalH * 1.36 || max(y0, y1) < mg.base - 0.9) return;

  // Upper canopy gentle coastal breeze (prop roots remain rigidly anchored in mud!)
  float wPhase = tauP - dot(mg.root, vec2(0.05, 0.035)) + mg.seed * TAU;
  vec2 sway = vec2(sin(wPhase) + 0.25 * sin(2.0 * wPhase + 1.0),
                   0.5 * cos(wPhase + 0.6)) * (0.0015 * mg.totalH);

  vec3 origin = vec3(mg.root.x, mg.base, mg.root.y);
  vec3 collar = origin + vec3(0.0, mg.stiltH, 0.0);
  vec2 lean=vec2(cos(mg.seed*9.),sin(mg.seed*9.))*(.25+1.53*mg.seed)*min(mg.totalH/6.,1.);
  bool old=all(equal(id,vec2(0,-4)));
  if(old)lean=vec2(-1.43,.61);
  vec2 crook=old?vec2(0.):lean*.37;
  collar.xz+=crook;
  vec3 trunkTop=origin+vec3(lean.x+sway.x*.5,mg.totalH*.72,lean.y+sway.y*.5);

  float prevT = t;
  int hitPart = 0;

  // Central elevated stem (begins slightly below collar and rises into branching crown)
  float rTrunk = 0.105 + 0.145 * mg.seed;
  intersectRootSeg(o,v,origin+vec3(0,startT<(fastPass?52.:(refDetail?115.:62.))?.36*mg.stiltH:-.18,0),collar,rTrunk*.51,rTrunk*.86,mg.barkDry,mg.barkWet,mg.seed,1,
                    t,norm,albedo,matId,occl,wetMask,hitPart);
  intersectRootSeg(o,v,collar,trunkTop,rTrunk*.89,rTrunk*.35,mg.barkDry,mg.barkWet,mg.seed,1,
                    t,norm,albedo,matId,occl,wetMask,hitPart);
  // A fluted lower bole divides into uneven short braces above the sediment.
  if(min(y0,y1)<collar.y && length(rel)<29.){
    for(int j=0;j<5;j++){
      float f=float(j);
      vec3 h=hash32(id+f*13.7+66.);
      float a=mg.seed*13.+f*2.4+h.y*.82;
      vec2 d=vec2(cos(a),sin(a)), side=vec2(d.y,-d.x);
      vec2 dest=mg.root+d*mg.stiltSpread*(.16+.38*h.y);
      vec3 start=mix(origin+vec3(0,.36*mg.stiltH,0),collar,.06+h.x*.84);
      vec3 last=start;
      float R=rTrunk*(.27+.31*h.z);
      float floorY=min(-.19,mg.base-.36);
      for(int k=1;k<=6;k++){
        float u=float(k)/6.;
        vec2 x=mix(start.xz,dest,pow(u,.74)) + side*(.31*h.x*sin(5.*u)*sin(PI*u));
        vec3 pt=vec3(x.x,mix(start.y,floorY,u)+.08*sin(8.*u+a),x.y);
        intersectRootSeg(o,v,last,pt,R*(1.16-.66*u),R*(1.05-.66*u),mg.barkDry,mg.barkWet,mg.seed,2,
                        t,norm,albedo,matId,occl,wetMask,hitPart);
        last=pt;
      }
    }
  }
  // Branching prop-root arch cathedral!
  float archDetailDist = refDetail ? 115.0 : 62.0;
  float forkDetailDist = refDetail ? 92.0 : 46.0;
  if (min(y0,y1)<mg.base+mg.stiltH*1.45 && startT < (fastPass ? 52.0 : archDetailDist)) {
    int nArches = 6+int(floor(5.*mg.seed));
    bool doForks = length(rel)<(refDetail?forkDetailDist:23.);
    for (int a = 0; a < 10; a++) {
      if (a >= nArches) break;
      float fa = float(a);
      float ang = fa * (TAU / float(nArches)) + mg.seed * TAU + 0.51 * sin(fa * 2.3 + mg.seed * 9.0);
      if(!old)ang+=.58*sin(ang+1.2*mg.root.x)+.28*(hash12(id+fa)-.5);
      if(old && a==6)ang=3.48;
      if(old && a==7)ang=4.68;
      vec2 rDir = vec2(cos(ang), sin(ang));
      vec2 rPerp = vec2(-rDir.y, rDir.x);

      // Attachment point on lower trunk collar (tiered heights create authentic tangled arch cathedrals)
      float attachH = mg.stiltH * (0.35 + 0.64 * hash12(id + vec2(fa * 7.1, 3.3)));
      float reachR = mg.stiltSpread * (0.49 + 0.53 * hash12(id + vec2(fa * 11.7, 9.1)));
      if(old && a==1)attachH=2.05;
      if(old && a==6){attachH=1.90;reachR=2.69;}
      if(old && a==7){attachH=1.11;reachR=1.87;}
      if(!old)reachR*=.71+.41*band(.0,1.5,-sign(mg.root.x)*rDir.x+.6);
      if(old && a==2)attachH=.81;
      if(a==0 || a==3 || a==5){
        attachH=mg.stiltH*(.35+.12*hash12(id+fa));
        reachR*=.48;
      }
      if(old && a==4){attachH=1.25;reachR*=1.18;}
      vec3 p0 = origin + vec3(rDir.x * rTrunk * 0.31, attachH, rDir.y * rTrunk * 0.31);

      p0.xz+=crook*sat((attachH/mg.stiltH-.36)/.64);
      // Foot XZ lands on actual local mud terrain height (so arches step down sloping banks into water!)
      vec2 footXZ = mg.root + rDir * reachR;
      float footY = length(rel)<14.?height(footXZ):min(-.18,mg.base-.4);
      vec3 p3 = vec3(footXZ.x, footY - 0.18, footXZ.y);

      float vigor=hash12(id+vec2(fa*13.3,5.1)); if(old && a==6)vigor=.84;
      float rRoot=(.028+.062*vigor)*(.71+.65*mg.seed)*(reachR<1.4?1.38:1.);
      vec3 prev=p0, fork=p0;
      float rad0=rRoot*1.42;
      int count=length(rel)<15.?11:4;
      for(int k=1;k<=11;k++){
        if(k>count)break;
        float u=float(k)/float(count);
        vec2 x=mix(p0.xz,footXZ,sin(u*1.54))+
           rPerp*sin(PI*u)*(.63*(vigor-.5)+.126*sin(7.*u+fa));
        vec3 cur=vec3(x.x,mix(p0.y,p3.y,pow(u,1.24+vigor*1.55))+(.63*vigor-.46)*sin(PI*u),x.y);
        float rad=rRoot*(1.4-.85*sqrt(u)+.068*sin(u*12.+fa));
        intersectRootSeg(o,v,prev,cur,rad0,rad,mg.barkDry,mg.barkWet,mg.seed+fa,2,
             t,norm,albedo,matId,occl,wetMask,hitPart);
        if(k==int(float(count)*(.25+.47*hash12(id+fa*3.4))))fork=cur;
        // Small shells accrete in packed colonies on repeatedly wetted wood.
        if(old && cur.y<.46 && prev.y>.04 && length(cross(prev-o,v))<.73 && !fastPass){
          vec3 axis=normalize(cur-prev);
          vec3 U=normalize(cross(axis,vec3(1,0,0))), V=cross(axis,U);
          for(int b=0;b<26;b++){
            vec3 rand=hash32(vec2(float(b)+fa*23.,float(k)));
            float phi=rand.y*TAU;
            float R=.005+.012*rand.z;
            vec3 dir=cos(phi)*U+sin(phi)*V;
            vec3 pt=mix(prev,cur,rand.x)+dir*(mix(rad0,rad,rand.x)-R*.22);
            if(abs(pt.y-.23)>.16 || tissue(pt*14.)<.41)continue;
            float d=dot(pt-o,v);
            vec3 h=o+d*v-pt;
            float det=R*R-dot(h,h);
            if(det>0. && d>.025 && d-sqrt(det)<t){
              t=d-sqrt(det);norm=normalize(h-v*sqrt(det));
              albedo=mix(vec3(.043,.045,.029),vec3(.39,.33,.22),rand.x);
              albedo*=1.-.76*band(.78,.94,dot(norm,dir));
              hitPart=2;matId=1;wetMask=.38;occl=.61;
            }
          }
        }
        prev=cur;rad0=rad;
      }
      if(doForks && (vigor>.17 || old)){
        vec2 end=footXZ+rDir*(.08+1.18*vigor)+rPerp*(hash12(id+fa*19.1)-.5)*2.71;
        if(old && a==6)end=footXZ+vec2(-.41,.91);
        if(old && a==7)end=footXZ+vec2(.61,-1.15);
        float bed=length(rel)<14.?height(end)-.17:-.35;
        prev=fork;rad0=rRoot*.68;
        for(int k=1;k<=8;k++){
          float u=float(k)*.125;
          vec2 x=mix(fork.xz,end,sin(u*1.5))+.063*rDir*sin(6.283*u);
          vec3 cur=vec3(x.x,mix(fork.y,bed,u*u)-.15*sin(u*PI),x.y);
          float rad=rRoot*(.62-.39*u);
          if(k==5 && length(rel)<15. && vigor>.24 && cur.y>.16){
            vec2 toe=cur.xz+rPerp*(.89-vigor*1.74)+rDir*.34;
            vec3 last=cur;
            for(int l=1;l<=5;l++){
              float g=float(l)*.2;
              vec2 coord=mix(cur.xz,toe,sin(g*1.57))+.057*sin(g*PI)*rDir;
              vec3 pt=vec3(coord.x,mix(cur.y,min(bed,-.24),pow(g,1.47)),coord.y);
              intersectRootSeg(o,v,last,pt,rad*(.78-.41*g),rad*(.70-.41*g),mg.barkDry,mg.barkWet,mg.seed,3,
                t,norm,albedo,matId,occl,wetMask,hitPart);
              last=pt;
            }
          }
          intersectRootSeg(o,v,prev,cur,rad0,rad,mg.barkDry,mg.barkWet,mg.seed+fa,3,
             t,norm,albedo,matId,occl,wetMask,hitPart);
          prev=cur;rad0=rad;
        }
      }
    }
    // Young recruits in gaps on the upper intertidal shelf.
    if (length(rel)<(refDetail?28.:17.)) {
      for (int pn = 0; pn < 19; pn++) {
        float fp = float(pn);
        float pang = fp * 1.13 + mg.seed * 19.0;
        float prad = mg.stiltSpread * (0.72 + 0.68 * hash12(id + vec2(fp * 5.3, 41.0)));
        vec2 pXZ = mg.root + vec2(cos(pang), sin(pang)) * prad;
        float pY = height(pXZ);
        if (pY > .014 && pY < .61 && vnoise(pXZ*.82)>.39) {
          float pH = 0.12 + 0.43 * hash12(id + vec2(fp * 9.7, 17.0));
          intersectRootSeg(o, v, vec3(pXZ.x, pY - 0.06, pXZ.y), vec3(pXZ.x + 0.11 * sin(pang), pY + pH, pXZ.y + 0.02 * cos(pang)),
                           0.014, 0.005, mg.barkDry * 0.75, mg.barkWet, mg.seed + fp * 0.3, 3,
                           t, norm, albedo, matId, occl, wetMask, hitPart);
          vec3 shoot=vec3(pXZ.x+.11*sin(pang),pY+pH,pXZ.y+.02*cos(pang));
          for(int li=0;li<5;li++){
            float phi=pang+float(li)*2.43;
            vec3 dir=normalize(vec3(cos(phi),.17+.45*sin(phi*4.)+.12*sin(tauP+pang),sin(phi)));
            vec3 side=normalize(cross(dir,vec3(0,1,0)));
            vec3 n=cross(side,dir);
            vec3 base=mix(shoot,vec3(pXZ.x,pY-.06,pXZ.y),float(li)*.056);
            float d=dot(base-o,n)/(dot(v,n)+.000001);
            if(d>.001 && d<t){
              vec3 diff=o+v*d-base;
              vec2 st=vec2(dot(diff,dir)/.09-1.,dot(diff,side)/.038);
              if(dot(st,st)+.26*abs(st.x*st.y)<1.){
                t=d;norm=normalize(n+side*st.y*.46+dir*st.x*.19);
                albedo=mix(vec3(.057,.155,.018),vec3(.34,.39,.046),.45+.35*cos(phi)+.17*exp(-abs(st.y)*22.));
                occl=.8;wetMask=.36;matId=2;hitPart=4;
              }
            }
          }
        }
      }
    }
  }

  // Low epicormic limb in the light gap. Opposite blades grow in pairs
  // along each new shoot, with older foliage drooping at the base.
  if(old && max(y0,y1)>origin.y+1.55 && min(y0,y1)<origin.y+3.45){
    vec3 stem=mix(collar,trunkTop,.19);
    vec3 elbow=stem+vec3(-.83,-.62,-.29);
    vec3 tip=elbow+vec3(-1.03,.13,-.25);
    intersectRootSeg(o,v,stem,elbow,.071,.036,mg.barkDry,mg.barkWet,mg.seed,1,
                     t,norm,albedo,matId,occl,wetMask,hitPart);
    intersectRootSeg(o,v,elbow,tip,.037,.012,mg.barkDry,mg.barkWet,mg.seed,1,
                     t,norm,albedo,matId,occl,wetMask,hitPart);
    for(int j=0;j<11;j++){
      float f=float(j);
      vec3 h=hash32(vec2(f+13.,92.));
      vec3 base=mix(elbow,tip,f*.10);
      vec3 top=base+vec3(-.24-h.x*.49,h.y*.85-.4,h.z-.5);
      top.x+=.023*sin(tauP+h.y*3.);
      intersectRootSeg(o,v,base,top,.014,.003,mg.barkDry,mg.barkWet,mg.seed,1,
                         t,norm,albedo,matId,occl,wetMask,hitPart);
      if(length(cross(top-o,v))>.71)continue;
      for(int i=0;i<12;i++){
        float u=float(i/2)*.2;
        vec3 start=mix(base,top,.57+.43*u);
        float a=h.z*TAU+float(i/2)*1.61+PI*float(i%2);
        vec3 dir=normalize(vec3(cos(a)-.26,u*.89-.48+.34*sin(a*5.+f)+.105*sin(2.*tauP+f),sin(a)));
        vec3 side=normalize(cross(dir,vec3(.2*h.x,1.,.27*h.y)));
        vec3 n=cross(side,dir);
        float d=dot(start-o,n)/(dot(v,n)+.000001);
        if(d<.001 || d>t)continue;
        vec3 dp=o+v*d-start;
        vec2 st=vec2(dot(dp,dir)/(.055+.039*h.x)-1.,dot(dp,side)/(.021+.014*h.y));
        if(dot(st,st)+.25*abs(st.x*st.y)>1.)continue;
        t=d;norm=normalize(n+side*.42*st.y+dir*.44*st.x);
        albedo=mix(vec3(.025,.12,.048),vec3(.139,.242,.049),u*u*(.42+.48*h.x))*(.79+.39*h.z+.29*exp(-abs(st.y)*13.));
        occl=.77;wetMask=.69;matId=2;hitPart=4;
      }
    }
  }
  // Lush evergreen mangrove canopy clusters
  int nCanopy = length(rel)<55.?5+int(4.*mg.seed):5;
  if(max(y0,y1)>mg.base+mg.stiltH) for (int c = 0; c < 8; c++) {
    if (c >= nCanopy) break;
    float fc = float(c);
    float u = (fc + 0.30) / float(nCanopy);
    vec3 bud=hash32(id+vec2(fc*4.3,33.));
    float ang = fc * 2.39996 + mg.seed * TAU + bud.y-.5;
    float sp = (.65+.45*bud.y)*mg.crownR * (0.25 + 0.72 * sin(sat(u * 0.85 + 0.15) * PI)) * (0.68 + 0.34 * hash12(id + fc * 7.7));
    vec3 cPos = origin + vec3(cos(ang) * sp + sway.x * (0.5 + 0.5 * u),
                              mg.stiltH + (mg.totalH - mg.stiltH) * (0.078 + 0.71 * u+.21*bud.x),
                              sin(ang) * sp + sway.y * (0.5 + 0.5 * u));
    cPos.xz+=lean*(.32+.53*u);
    float rSc = (0.48 + 0.42 * (1.0 - 0.35 * u)) * (0.82 + 0.28 * hash12(id + fc * 13.3));
    vec3 rad = vec3(mg.crownR * 0.61, (mg.totalH - mg.stiltH) * 0.21, mg.crownR * 0.61) * rSc;
    rad*=vec3(.84+.5*bud.z,.66+.55*bud.y,.68+.58*bud.x);
    if(length(rel)<85.){
      vec3 base=mix(collar,trunkTop,.05+.79*u);
      vec3 elbow=mix(base,cPos,.56)+vec3(.28*sin(ang),-.12-.31*bud.y,.33*cos(ang));
      intersectRootSeg(o,v,base,elbow,rTrunk*.46,rTrunk*.25,mg.barkDry,mg.barkWet,mg.seed,1,
                   t,norm,albedo,matId,occl,wetMask,hitPart);
      intersectRootSeg(o,v,elbow,cPos,rTrunk*.26,rTrunk*.052,mg.barkDry,mg.barkWet,mg.seed,1,
                   t,norm,albedo,matId,occl,wetMask,hitPart);
    }
    // Lateral sprays on a common fruiting branch, with holes on the exposed side.
    int sprays=length(rel)<24.?3:1;
    for(int b=0;b<3;b++){
      if(b>=sprays)break;
      float k=float(b);
      vec3 off=k==0.?vec3(0.):vec3(cos(ang+2.2*k),.77*sin(ang+k*2.),sin(ang+2.2*k))*.68;
      vec3 extent=rad*(sprays==1?1.31:b==0?.89:.45+.32*bud.z);
      if(b>0){
        vec3 join=cPos;
        intersectRootSeg(o,v,join,cPos+off*rad,rTrunk*.12,.006,mg.barkDry,mg.barkWet,mg.seed,1,
                   t,norm,albedo,matId,occl,wetMask,hitPart);
      }
      intersectMangroveFoliage(o,v,cPos+off*rad,extent,mg.leafCol*mix(vec3(.69,.87,.98),vec3(1.62,1.28,.76),bud.x),mg.seed+fc*.29+k,u,tauP,fastPass,
                             t, norm, albedo, matId, occl, wetMask, hitPart);
    }
  }

  if (t < prevT) {
    // Diagnostic 1 (Inundation vs Recruitment): Highlight prop-root arches vividly over muted olive crowns
    if (hitPart == 2) diag1 = vec3(0.98, 0.44, 0.14);      // coral-orange = primary prop-root arch
    else if (hitPart == 3) diag1 = vec3(0.98, 0.90, 0.18); // bright gold = secondary forked prop root
    else if (hitPart == 1) diag1 = vec3(0.76, 0.52, 0.36); // warm tan = elevated trunk
    else diag1 = vec3(0.16, 0.34, 0.18) * (0.65 + 0.35 * occl); // muted olive canopy

    // Diagnostic 2 (Prop-Root Architecture & Instance IDs): Distinct per-instance color + magenta/cyan arches
    float idHue = fract(hash12(mg.cellId * 1.67 + vec2(29.3, 83.1)));
    vec3 instCol = categoricalHue(idHue);
    if (hitPart == 2) diag2 = vec3(0.96, 0.18, 0.72);      // vivid magenta = primary prop-root arch
    else if (hitPart == 3) diag2 = vec3(0.14, 0.94, 0.96); // luminous cyan = secondary prop-root fork
    else if (hitPart == 1) diag2 = mix(instCol, vec3(0.95), 0.35);
    else diag2 = instCol * (0.68 + 0.32 * occl);
  }
}

bool traceMangroves(vec3 o, vec3 v, float limit, float maxRange, float tauP, bool fastPass, bool refDetail,
                    out float t, out vec3 norm, out vec3 albedo, out int matId,
                    out float occl, out float wetMask, out vec3 diag1, out vec3 diag2) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  albedo = vec3(0.0);
  matId = 2;
  occl = 1.0;
  wetMask = 0.0;
  diag1 = vec3(0.0);
  diag2 = vec3(0.0);

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / TREE_CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * TREE_CELL - o.xz) / dir;
  vec2 delta = TREE_CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitMangroveCell(o, v, id + vec2(float(k), float(j)), maxRange, tauP, fastPass, refDetail,
                        t, norm, albedo, matId, occl, wetMask, diag1, diag2);
    }
  }

  int maxCells = fastPass ? 20 : 54;
  for (int stepIdx = 0; stepIdx < 54; stepIdx++) {
    if (stepIdx >= maxCells || (fastPass && maxRange<=28. && t<limit)) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxRange)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitMangroveCell(o, v, id + vec2(sg.x, float(k)), maxRange, tauP, fastPass, refDetail,
                          t, norm, albedo, matId, occl, wetMask, diag1, diag2);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitMangroveCell(o, v, id + vec2(float(k), sg.y), maxRange, tauP, fastPass, refDetail,
                          t, norm, albedo, matId, occl, wetMask, diag1, diag2);
      }
    }
  }
  return t < limit;
}

// Local mud-contact ambient occlusion & anchor-ring highlight beneath nearby mangrove prop-root skirts
void mangroveGroundFootprint(vec2 q, out float ao, out float anchorRing) {
  vec2 cid = floor(q / TREE_CELL);
  ao = 0.0;
  anchorRing = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      MangroveInst mg = getMangrove(cid + vec2(float(i), float(j)));
      if (!mg.valid) continue;
      float d = length(q - mg.root);
      ao = max(ao, (1.0 - band(0.35 * mg.stiltSpread, 1.35 * mg.stiltSpread, d)) * 0.62);
      anchorRing = max(anchorRing, 1.0 - band(0.08, 0.24, abs(d - mg.stiltSpread * 0.88)));
    }
  }
}

// Humid golden-hour tropical estuarine sky
vec3 skyColor(vec3 v, vec3 sun, float tauP) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(.05,.24,.46);
  vec3 horizon = mix(vec3(0.72, 0.80, 0.82), vec3(1.48, 0.94, 0.51), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.44));
  c += vec3(0.65, 0.38, 0.14) * pow(s, 4.8) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = ROT * q * vec2(0.68, 1.35) + vec2(19.0, 11.0);
  vec2 drift = vec2(0.009 * sin(tauP), 0.004 * cos(tauP));
  float cl = 0.60 * fbm4(q * 0.68 + drift) + 0.28 * fbm3(q * 2.3 + 4.1) + 0.12 * vnoise(q * 8.2);
  float clLit = 0.60 * fbm4((q + sun.xz * 0.11) * 0.68 + drift) + 0.28 * fbm3((q + sun.xz * 0.11) * 2.3 + 4.1);
  float vapor = band(0.46, 0.69, cl) * band(0.015, 0.18, y);
  float lit = sat(0.46 + 1.9 * (cl - clLit) + 0.44 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.42, 0.48, 0.58), vec3(0.72, 0.62, 0.54), pow(s, 2.4));
  vec3 cLit = vec3(1.32, 1.10, 0.82);
  c = mix(c, mix(cShadow, cLit, lit), vapor * 0.86);
  c += vec3(0.66, 0.42, 0.18) * pow(s, 24.0) + vec3(2.1, 1.65, 1.05) * band(.99974, .99992, s);
  return c;
}

// Intertidal estuarine mud & rippled silt (continuous across exposed wet mud toe and submerged shallows!)
vec3 mudMaterial(vec3 p, vec3 N, float px, out float mudWetness) {
  vec2 q = p.xz;
  float f = fbm4(q * 0.42);
  float detailFade = 1.0 - band(0.02, 0.22, px);

  // Tidal silt ripples & drainage runnels shared identically above and below waterline
  float rip = 0.5 + 0.5 * sin(q.x * 3.8 + q.y * 1.1 + 1.6 * vnoise(q * 0.95));
  float rill = vnoise(q * vec2(2.6, 0.85) + 1.8 * fbm3(q * 0.28));
  float puddle = band(0.56, 0.78, fbm3(q * 0.42 + 4.1)) * (1.0 - band(0.02, 0.52, p.y - WATER_Y));
  float microSilt = vnoise(q * 11.5) * detailFade;

  // Smooth C1 capillary wetness gradient: reaches 1.0 seamlessly at y = 0.00 m (no dark cliff at waterline!)
  float elevAbove = max(0.0, p.y - WATER_Y);
  float capillary = exp(-elevAbove / 0.22);
  float wetBand = sat((1.0 - band(0.02, 0.76, elevAbove + 0.14 * (f - 0.5))) + 0.52 * puddle);
  mudWetness = sat(max(wetBand, capillary));

  // Rippled estuarine silt/mud tones: dark saturated olive-umber right at waterline & submerged bed
  vec3 satSilt = mix(vec3(0.056, 0.052, 0.038), vec3(0.118, 0.104, 0.074), 0.55 * f + 0.25 * rill + 0.20 * rip);
  vec3 biofilm = vec3(0.088, 0.112, 0.044);
  satSilt = mix(satSilt, biofilm, band(0.44, 0.80, fbm3(q * 0.24 + 4.3)) * 0.44);
  vec3 dryMud = mix(vec3(0.185, 0.158, 0.118), vec3(0.275, 0.232, 0.168), f * 0.8 + 0.2 * rip);
  vec3 mud = mix(dryMud, satSilt, wetBand);
  // Continuous capillary saturation darkening in the lowest 0..18 cm above waterline so submerged bed matches smoothly!
  mud *= mix(1.0, 0.78, capillary) * (0.86 + 0.26 * microSilt * (0.65 + 0.35 * rip));

  // Fallen yellowed mangrove leaves & twigs drifted along the upper mud wrack line
  float wrack = band(0.66, 0.86, vnoise(q * 4.2 + 2.1)) * band(0.22, 0.68, elevAbove) * detailFade;
  mud = mix(mud, vec3(0.22, 0.15, 0.055), wrack * 0.52);

  // Upper supratidal coastal berm: saltwort, tropical fern/sedge & leaf litter
  float bermMask = band(0.95, 1.55, p.y + 0.22 * (f - 0.5));
  vec3 sedge = mix(vec3(0.055, 0.108, 0.036), vec3(0.165, 0.155, 0.058), fbm3(q * 0.55));
  vec3 leafLitter = vec3(0.20, 0.13, 0.046);
  float fallen = band(0.54, 0.82, vnoise(q * 5.4)) * detailFade;
  vec3 bermCol = mix(sedge, leafLitter, fallen * 0.42);

  vec3 col = mix(mud, bermCol, bermMask);

  // Distant coastal mangrove fringe & tropical hills beyond explicit DDA range
  float distHills = band(110.0, 215.0, length(q - EYE_HERO.xz)) * band(0.04, 0.75, p.y);
  vec3 jungleHill = mix(vec3(0.028, 0.088, 0.038), vec3(0.056, 0.125, 0.048), fbm3(q * 0.04));
  col = mix(col, jungleHill, distHills * 0.90);
  return col;
}

// Stephen Hill ACES fitted transform (MIT)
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
  float tauP = TAU * phase;

  vec3 eye = EYE_HERO;
  vec3 look = LOOK_HERO;
  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;
  if (effView == 1) {
    eye = EYE_CLOSE;
    look = LOOK_CLOSE;
  } else if (effView == 2) {
    eye = EYE_REV;
    look = LOOK_REV;
  }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += max(height(eye.xz), WATER_Y);
    look.y += max(height(look.xz), WATER_Y);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;
  eye.y = max(eye.y, max(height(eye.xz), WATER_Y) + 0.65);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(fwd + 0.545 * (uv.x * right + uv.y * up));

  // Lighting modes
  vec3 sunDir = SUN_HERO;
  vec3 sunCol = vec3(4.15, 2.54, 1.16);
  vec3 skyAmb = vec3(0.37, 0.49, 0.65);
  vec3 bounceCol = vec3(0.25, 0.22, 0.16);
  if (uLight == 1) {
    sunDir = vec3(0.24, 0.92, 0.31);
    sunCol = vec3(1.80, 1.76, 1.66);
  } else if (uLight == 2 || uLightMode == 2) {
    sunDir = vec3(0.88, 0.16, 0.44);
    sunCol = vec3(2.45, 1.50, 0.84);
    skyAmb = vec3(0.20, 0.30, 0.46);
  }
  if (uLightMode == 3) {
    sunDir = vec3(0.16, 0.20, 0.96);
    sunCol = vec3(2.55, 1.64, 0.90);
    skyAmb = vec3(0.22, 0.32, 0.48);
  }
  vec3 sun = normalize(sunDir);

  // Primary terrain + low-tide water surface raymarch
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = (abs(eye.z)<80. && v.y>.33)?4.8:46.;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxSteps = uReference ? 1100 : 640;
  for (int i = 0; i < 1100; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) {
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
    float stepScale = uReference ? 0.45 : 1.0;
    float minS = stepScale * max(UNIT * 0.0016, t * (i < (uReference ? 460 : 250) ? 0.0016 : 0.0052));
    float safeS = min(gap / (0.18 + max(0.0, -v.y) + (uReference ? SLOPE * 1.6 : SLOPE) * length(v.xz)), FAR * 0.014);
    t += max(minS, safeS);
  }

  vec3 color = skyColor(v, sun, tauP);
  float maxForestRange = uReference ? 185.0 : 108.0;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > max(height(pm.xz), WATER_Y)) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float groundY = height(q);
    float depth = max(0.0, WATER_Y - groundY);
    float footprint = max(0.0001, t / max(uResolution.y, 1.0));
    float e = max(UNIT * 0.0014, footprint * 0.72);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    float mudWetness;
    vec3 albedo = mudMaterial(vec3(q.x, groundY, q.y), normal, footprint, mudWetness);
    float rootAO, anchorRing;
    if (t < 95.0) {
      mangroveGroundFootprint(q, rootAO, anchorRing);
    } else {
      rootAO = 0.0;
      anchorRing = 0.0;
    }

    // Wet mud micro-relief & drainage runnel sheen
    float bumpScale = UNIT * .024;
    vec2 bq = q / bumpScale;
    float fade = 1.0 - band(0.10, 0.78, footprint / bumpScale);
    normal = normalize(normal + fade * 0.29 * vec3(vnoise(bq + 0.12) - vnoise(bq - 0.12), 0.0,
                                                   vnoise(bq + vec2(0.12, -0.12)) - vnoise(bq - vec2(0.12, -0.12))));

    // Terrain self-shadow + mangrove canopy shadow
    float vis = 1.0;
    float reach = UNIT * 0.022;
    for (int i = 0; i < 32; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (UNIT * 0.005 + reach * 0.06)));
      if (vis < 0.01) break;
      reach += clamp(g * 0.58, reach * 0.12 + UNIT * 0.008, reach * 0.30 + UNIT * 0.05);
    }
    if (vis > 0.05 && t < 115.0) {
      float st, socc, swet;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceMangroves(p + normal * max(0.011, e * 0.7), sun, 28.0, 28.0, tauP, true, false,
                         st, sn, sa, sm, socc, swet, sd1, sd2)) {
        float pen = band(1.5, 18.0, st);
        vis *= sat(0.055 + 0.15 * pen + 0.09 * vnoise(q * 1.8));
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.84 * rootAO) +
                 bounceCol * (0.5 - 0.5 * normal.y) + sunCol * nd * vis * (1.0 - 0.30 * rootAO);
    color = albedo * illum;

    // Glistening exposed wet intertidal mudbank sheen (continuous thin-film edge reflection right into the waterline!)
    vec3 wetEnvEdge = skyColor(reflect(v, normal), sun, tauP);
    float wetFresEdge = (0.035 + 0.36 * pow(1.0 - sat(dot(-v, normal)), 3.9)) * mudWetness;
    vec3 hvMud = normalize(sun - v);
    float wetSpecMud = pow(max(dot(normal, hvMud), 0.0), 38.0) * mudWetness * vis * 0.55;
    vec3 exposedWetCol = mix(color, wetEnvEdge * (0.24 + 0.66 * vis), wetFresEdge * 0.36) + sunCol * wetSpecMud;
    if (depth <= 0.0005) {
      color = exposedWetCol;
    }

    // Clear graded shallow mud-toe transitioning smoothly into mirror-calm brackish low-tide creek water!
    if (depth > 0.0005) {
      // Silky directional low-tide capillary swells (amplitude damps smoothly toward 0 at very shallow mud-toe!)
      // Crossed gravity wave trains with shorter, wind-driven capillary crests.
      // Harmonics close on three seconds. Attenuate by projected pixel size.
      float projected=footprint/max(.015,-v.y);
      vec2 bend=vec2(fbm3(q*.53),fbm3(q*.92+4.))-.5;
      vec2 wq=q+.32*bend;
      float fetch=band(.003,.21,depth)*(.76+.88*bend.y);
      vec2 slope=vec2(0.);
      for(int wi=0;wi<9;wi++){
        float f=float(wi);
        vec2 h=hash22(vec2(f+73.,36.));
        vec2 k=normalize(vec2(h.x*1.64-.76,wi==2?-.81:1.));
        float freq=5.2*exp2(f*.49);
        float phase=dot(k,wq)*freq-floor(sqrt(freq*9.81)*.477+.5)*tauP+h.y*TAU;
        slope+=k*(sin(phase)+.16*sin(2.*phase))*(1.-band(.81,3.6,projected*freq))*(.0095-.00062*f);
      }
      vec3 wn=normalize(vec3(slope.x*fetch,1.,slope.y*fetch));

      vec3 refl = reflect(v, wn);
      vec3 reflCol = skyColor(refl, sun, tauP);
      float reflLimit = uReference ? 120.0 : 88.0;

      // Reflect opposite mudbanks / coastal hills via refined bounded raymarch
      vec3 reflOrg = p + vec3(0.0, 0.004, 0.0);
      float rtTerr = 0.042, rtLo = 0.0;
      bool rHitTerr = false;
      for (int i = 0; i < 42; i++) {
        if (rtTerr > reflLimit) break;
        vec3 rp = reflOrg + refl * rtTerr;
        if (rp.y > 22.0 && refl.y > 0.0) break;
        float rg = rp.y - height(rp.xz);
        if (rg <= 0.0) {
          rHitTerr = true;
          break;
        }
        rtLo = rtTerr;
        rtTerr += max(.048, rg * 0.58);
      }
      if (rHitTerr) {
        for (int b = 0; b < 3; b++) {
          float rm = 0.5 * (rtTerr + rtLo);
          vec3 rpm = reflOrg + refl * rm;
          if (rpm.y > height(rpm.xz)) rtLo = rm;
          else rtTerr = rm;
        }
        vec3 rp = reflOrg + refl * rtTerr;
        float rWet;
        vec3 rAlb = mudMaterial(rp, vec3(0.0, 1.0, 0.0), footprint * 2.0, rWet);
        reflCol = mix(rAlb * (skyAmb * 0.85 + sunCol * 0.42), reflCol, 1.0 - exp(-rtTerr / HAZE));
      }

      // Reflect mangrove prop-root arches & emerald canopies in the mirror creek!
      float rtTree, rOcc, rWet;
      vec3 rNorm, rAlb, rd1, rd2;
      int rMat;
      float treeReflRange = min(rHitTerr ? rtTerr : reflLimit, uReference ? 115.0 : 84.0);
      if (t < 135.0 &&
          traceMangroves(p + vec3(0.0, 0.002, 0.0), refl, treeReflRange, treeReflRange, tauP, !uReference, uReference,
                         rtTree, rNorm, rAlb, rMat, rOcc, rWet, rd1, rd2)) {
        float rDiff = sat((dot(rNorm, sun) + 0.30) / 1.30);
        vec3 rTreeLit = rAlb * (skyAmb * (0.55 + 0.45 * rNorm.y) * rOcc + sunCol * (0.046 + 0.42 * rDiff) * rOcc);
        reflCol = mix(rTreeLit, skyColor(vec3(refl.x, 0.04, refl.z), sun, tauP) * 0.88, 1.0 - exp(-rtTree / HAZE));
      }

      // Refracted view into clear shallows revealing the EXACT SAME rippled mud/silt bed below!
      vec3 refrV = refract(v, wn, 0.75);
      float bedDist = min(depth / max(-refrV.y, 0.24), 1.4);
      vec2 bedXZ = q + refrV.xz * bedDist;
      float bedY = height(bedXZ);
      float bedDepth = max(0.0, WATER_Y - bedY);
      float bedHx = height(bedXZ + dx) - height(bedXZ - dx);
      float bedHz = height(bedXZ + dx.yx) - height(bedXZ - dx.yx);
      vec3 bedN = normalize(vec3(-bedHx, 2.0 * e, -bedHz));
      vec2 bedBq = bedXZ / bumpScale;
      bedN = normalize(bedN + fade * 0.29 * vec3(vnoise(bedBq + 0.12) - vnoise(bedBq - 0.12), 0.0,
                                                 vnoise(bedBq + vec2(0.12, -0.12)) - vnoise(bedBq - vec2(0.12, -0.12))));
      float bedWet;
      vec3 bedAlb = mudMaterial(vec3(bedXZ.x, bedY, bedXZ.y), bedN, footprint, bedWet);
      // Gentle shallow-water sunlight refraction shimmer across the submerged rippled silt
      float caustic = 1.0 + 0.14 * sin(bedXZ.x * 5.2 + bedXZ.y * 3.8 + tauP) * exp(-bedDepth * 4.0) * vis;
      vec3 bedIllum = skyAmb * (0.48 + 0.52 * bedN.y) * (1.0 - 0.48 * rootAO) +
                      bounceCol * (0.5 - 0.5 * bedN.y) + sunCol * max(dot(bedN, sun), 0.0) * vis * caustic * (1.0 - 0.25 * rootAO);
      vec3 bedCol = bedAlb * bedIllum;

      // Graded RGB Beer-Lambert optical extinction through clear amber-olive shallows into deep tannin creek
      vec3 tanninWater = vec3(.015,.075,.061) * (skyAmb + sunCol * .095 * (.38+.62*vis));
      vec3 transmittance = exp(-bedDepth * vec3(5.9, 4.8, 6.3));
      vec3 refrCol = mix(tanninWater, bedCol, transmittance);

      // Smoothly grade from exposed wet-mud edge reflection into deep-creek mirror reflection (ZERO razor shoreline cut!)
      float fresMirror = 0.085 + 0.85 * pow(1.0 - sat(dot(-v, wn)), 3.9);
      float edgeCalm = band(0.0, 0.085, depth);
      float effFres = mix(wetFresEdge * 0.36, fresMirror, edgeCalm);
      vec3 effRefl = mix(wetEnvEdge * (0.24 + 0.66 * vis), reflCol, band(0.0, 0.065, depth));
      effRefl=mix(effRefl,vec3(.31,.32,.265),.54*band(.042,.46,projected));
      vec3 waterCol = mix(refrCol, effRefl, effFres) +
                      sunCol * mix(wetSpecMud, pow(max(dot(refl, sun), 0.0), 1850.0) * (.15+.85*vis) * .89, edgeCalm);
      // Ultra-smooth 0..3 cm meniscus feather matching exposedWetCol identically at depth = 0
      color = mix(exposedWetCol, waterCol, band(0.0, 0.035, depth));
    }

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(.175,.295,.365), skyColor(vec3(v.x, 0.04, v.z), sun, tauP) * 0.77, 0.51);
    color = mix(color, fogCol, haze);

    // Terrain diagnostic views
    if (uDebug == 1) {
      // INUNDATION DEPTH vs SALINE RECRUITMENT ELEVATION BANDS
      float suit = recruitmentSuitability(groundY);
      vec3 deepInund = vec3(0.07, 0.18, 0.48);    // deep submerged creek (no recruitment)
      vec3 shallowInund = vec3(0.10, 0.68, 0.78); // shallow pioneer wading fringe (-0.10..0.04 m)
      vec3 optimalRecruit = mix(vec3(0.14, 0.62, 0.24), vec3(0.56, 0.86, 0.22), sat(groundY / 0.85)); // exposed saline recruitment band
      vec3 supraBerm = vec3(0.68, 0.42, 0.18);    // dry upper berm above recruitment band

      vec3 bandCol;
      if (groundY < -0.10) {
        float bathy = 1.0 - band(0.03, 0.09, abs(fract(groundY * 4.0) - 0.5));
        bandCol = mix(deepInund, vec3(0.18, 0.36, 0.72), bathy * 0.55);
      } else if (groundY < 0.04) {
        bandCol = mix(deepInund, shallowInund, band(-0.10, 0.02, groundY));
      } else {
        bandCol = mix(supraBerm, optimalRecruit, band(0.12, 0.65, suit));
      }
      bandCol *= 0.68 + 0.32 * normal.y;
      // Crisp bright white shoreline contour at WATER_Y = 0.00 m
      float waterLine = 1.0 - band(0.012, 0.038, abs(groundY - WATER_Y));
      // Crisp bright gold high-tide stain contour at HIGH_TIDE_Y = 0.44 m
      float highTideLine = 1.0 - band(0.014, 0.042, abs(groundY - HIGH_TIDE_Y));
      bandCol = mix(bandCol, vec3(0.98, 0.98, 1.0), waterLine * 0.95);
      bandCol = mix(bandCol, vec3(1.0, 0.86, 0.18), highTideLine * 0.90);
      color = bandCol;
    } else if (uDebug == 2) {
      // Clean neutral elevation contours + root-anchor rings so magenta/cyan prop-root arches pop
      float contour = 1.0 - band(0.03, 0.10, abs(fract(groundY * 2.5) - 0.5));
      vec3 bg = depth > 0.001 ? vec3(0.11, 0.17, 0.25) : vec3(0.22, 0.22, 0.23) * (0.62 + 0.38 * normal.y);
      bg = mix(bg, vec3(0.46, 0.48, 0.52), contour * 0.45);
      float shoreLine = 1.0 - band(0.012, 0.035, abs(groundY - WATER_Y));
      bg = mix(bg, vec3(0.72, 0.85, 0.95), shoreLine * 0.75);
      bg = mix(bg, vec3(0.98, 0.98, 0.98), anchorRing * 0.88);
      color = bg;
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.12, 0.14, 0.18);
  }

  // Primary mangrove prop-root & canopy intersection
  float mT, mOccl, mWet;
  vec3 mNorm, mAlb, mDiag1, mDiag2;
  int mMat;
  if (traceMangroves(eye, v, hit ? t : FAR, maxForestRange, tauP, false, uReference,
                     mT, mNorm, mAlb, mMat, mOccl, mWet, mDiag1, mDiag2)) {
    vec3 pos = eye + v * mT;
    float diffuse = max(0.0, dot(mNorm, sun));
    float wrapDiff = sat((dot(mNorm, sun) + 0.34) / 1.34);
    float backTrans = mMat == 2 ? pow(sat(dot(v, sun)), 2.8) * (0.30 + 0.65 * mOccl) : 0.0;

    float shadow = 1.0;
    if (mT < 110.0) {
      float st, socc, swet;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceMangroves(pos + mNorm * 0.07 + sun * 0.10, sun, 18.0, 18.0, tauP, true, false,
                         st, sn, sa, sm, socc, swet, sd1, sd2)) {
        shadow *= 0.19;
      }
    }

    // Warm upward reflection bounce from sunlit creek water onto the underside of overhanging prop-root vaults!
    float waterBounce = exp(-max(0.0, pos.y - WATER_Y) * 0.55) * sat(-mNorm.y * 0.5 + 0.5);
    vec3 creekGlow = vec3(0.28, 0.24, 0.17) * waterBounce;

    vec3 amb = skyAmb * (0.52 + 0.48 * mNorm.y) * mOccl + bounceCol * (0.5 - 0.5 * mNorm.y) + creekGlow;
    float dTerm = mMat == 2 ? wrapDiff : diffuse;
    vec3 hv = normalize(sun - v);
    // Crisp per-leaf waxy tropical sparkle + wet intertidal prop-root specular!
    float spec = mMat == 2 ? pow(max(dot(mNorm, hv), 0.0), 48.0) * mWet * 0.22
                           : pow(max(dot(mNorm, hv), 0.0), 38.0) * mWet * 0.105;

    vec3 treeCol = mAlb * (amb + shadow * sunCol * (0.046 + 0.954 * dTerm) * mOccl) +
                   mAlb * sunCol * vec3(1.4, 1.5, 0.6) * backTrans * shadow * 0.39 +
                   sunCol * spec * shadow;

    float haze = 1.0 - exp(-mT * band(2.,30.,mT) / HAZE);
    vec3 fogCol = mix(vec3(.175,.295,.365), skyColor(vec3(v.x, 0.04, v.z), sun, tauP) * 0.77, 0.51);
    color = mix(treeCol, fogCol, haze);

    if (uDebug == 1) {
      float shade = 0.56 + 0.44 * sat(dot(mNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = mDiag1 * shade;
    } else if (uDebug == 2) {
      float shade = 0.58 + 0.42 * sat(dot(mNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = mDiag2 * shade;
    }
  }

  // Tone mapping & strict neutral grayscale contract
  if (uDebug == 0) {
    color = aces(color * 1.08);
    color = vec3(.0017,.0021,.0023)+color*.997;
  }
  vec3 srgb = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
    srgb = vec3(g);
  }
  fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
