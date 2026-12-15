#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-49-saltbush-gilgai
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// 2D grid traversal follows Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing" (1987).
// Voronoi 2nd-closest border distance follows Inigo Quilez, "Voronoi Edges" (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Semi-arid cracking-clay Vertosol gilgai plain: sunken flat-bottomed bare clay pans (crabholes)
// carved by hierarchical polygonal desiccation cracks, sloping sheet-wash runoff shelves, and raised
// self-mulching calcareous mounds (puffs), extending across an alluvial basin to stratified red-ochre
// mesas. Seasonal saltbush and bluebush (Atriplex / Maireana) instances root strictly to the
// microrelief via deterministic world-space spatial-cell instancing, varying crooked woody stems,
// knobby multi-pad leafy silhouettes, phenotype, and vigor across ecological bands.
// uDebug==1 reveals ecological bands & clay cracks; uDebug==2 contrasts neutral band isolines
// against unique per-instance categorical identities.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless dry-breeze shrub sway loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = seasonal dry-flush diversity; > 0.5 = drier late-summer amber flush
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up macro on cracking pan, shelf & saltbush
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain march + extended explicit-stem/crown near representation
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 740.0;
const float HAZE  = 933.0;
const float CELL  = 2.05; // obliquely rotated saltbush cell size (m); rays test whole crowns beyond cell edges
const float GILGAI_CELL = 9.2; // characteristic mound-to-pan gilgai spacing (m)

const mat2 ROT_DDA     = mat2(0.8910, 0.4540, -0.4540, 0.8910);
const mat2 ROT_DDA_INV = mat2(0.8910, -0.4540, 0.4540, 0.8910);

// Built-in camera presets (Y offsets added to local terrain elevation)
const vec3 EYE     = vec3(-1.70, 1.32, 19.65);
const vec3 LOOK    = vec3(2.8, -4.25, -24.0);
const vec3 CLOSE   = vec3(-0.40, 1.06, 18.26);
const vec3 CLOOK   = vec3(-4.75, -1.40, 11.1);
const vec3 REVERSE = vec3(9.5, 3.6, -20.0);
const vec3 RLOOK   = vec3(-1.5, 0.8, 20.0);

const vec3 SUN_HERO = vec3(-0.88, 0.33, 0.19);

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

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 ROT_GIL = mat2(0.8829, 0.4695, -0.4695, 0.8829);

float fb2(vec2 p) {
  return 0.67 * vnoise(p) + 0.33 * vnoise(R2 * p * 2.07 + vec2(11.3, -5.1));
}
float fb3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(R2 * p * 2.04 + vec2(13.7, -6.2))
       + 0.15 * vnoise(p * 4.17 - vec2(4.9, 8.3));
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

// Mask keeping gilgai clay microrelief strictly on the flat alluvial basin (zero dimples on distant rocky mesas!)
float alluvialPlainMask(vec2 p) {
  return 1.0 - band(120.0, 195.0, length(p - vec2(0.0, 20.0)));
}

// Gilgai microrelief field: returns vec2(bandVal, moundRelief)
// bandVal in [0, 1]: 0.0..0.32 = deeper bare cracking-clay pan, 0.32..0.66 = runoff shelf, 0.66..1.0 = raised puff mound.
vec2 gilgaiField(vec2 p) {
  vec2 warp = vec2(fb2(p * 0.065 + vec2(2.3, -4.1)) - 0.5,
                   fb2(p * 0.065 + vec2(-5.7, 3.8)) - 0.5) * 4.5 + .8*vec2(fb2(p*.42),fb2(p*.52+5.));
  warp*=mix(.57,1.,band(3.,9.,length(p-vec2(0.,14.))));
  vec2 q = (ROT_GIL * p + warp) / GILGAI_CELL;
  vec2 nCell = floor(q);
  vec2 f = q - nCell;

  vec2 mr = vec2(0.0);
  float md = 8.0;
  vec2 bestId = nCell;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      vec2 o = 0.20 + 0.60 * hash22(cid + vec2(9.1, -13.4));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; bestId = cid; }
    }
  }

  float dBorder = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      if (dot(cid - bestId, cid - bestId) < 0.01) continue;
      vec2 o = 0.20 + 0.60 * hash22(cid + vec2(9.1, -13.4));
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dBorder = min(dBorder, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }

  float rPan = sqrt(md);
  // Lengthen pans along local drainage and let weak rims merge.
  vec2 flow=normalize(vec2(.45,fb2(p*.027)*2.-1.));
  float catchment=fb2(.055*p+27.);
  rPan*=mix(.81,1.23,hash12(bestId+4.))*(1.09-.44*sq(dot(flow,mr)/max(.001,rPan)));
  rPan=mix(rPan,sqrt(md),max(1.-band(.0,.16,dBorder),1.-band(3.8,8.,length(p-vec2(0.,14.)))));
  float cellDepth = 0.64 + 0.76 * catchment;
  float moundCrest=1.-band(.014,.29,dBorder);
  // Round shared divides before the shelf slope is evaluated.
  rPan-=.044*sq(1.-sat(dBorder/.102));

  // Foreground hero pan & mound framing anchor
  vec2 basin=p-vec2(.0,13.2);
  basin.x+=.31*basin.y+.84*(fb2(p*.83)-.5);
  float dHeroPan=length(basin*vec2(1.07,.88));
  float heroPanPull = exp(-sq(dHeroPan / 3.4));
  float dHeroMound = length((p - vec2(-4.8, 12.0)) * vec2(0.95, 0.85));
  float heroMoundPush = exp(-sq(dHeroMound / 3.2));

  float bVal = sat(0.16 + 0.72 * band(0.16, 0.56, rPan) + 0.34 * moundCrest*band(.18,.60,catchment)
             + 0.23 * (fb2(p * 0.26 + vec2(6.1, -2.2)) - 0.5));
  bVal = sat(bVal - 0.73 * heroPanPull + 0.34 * heroMoundPush + .10*heroMoundPush*(fb2(p*1.48)-.5));

  float panFloor = -0.17 * cellDepth * (1.0 - band(0.14, 0.38, bVal));
  float shelfRise = 0.15 * band(0.26, 0.68, bVal);
  float puffDome  = 0.27 * band(0.60, 0.96, bVal) * (0.78 + 0.44 * fb2(p * 0.32 + vec2(-3.4, 5.1)));
  float relief = (panFloor + shelfRise + puffDome) * alluvialPlainMask(p);
  return vec2(bVal, relief);
}

// Hierarchical polygonal Vertosol desiccation cracks (Inigo Quilez exact Voronoi edge distance)
vec2 clayCrackField(vec2 p, float panWeight) {
  if (panWeight < 0.02) return vec2(0.0);

  vec2 w1 = 0.08 * vec2(vnoise(p * 1.9 + vec2(3.1, -1.7)) - 0.5,
                        vnoise(p * 1.9 + vec2(-4.2, 5.3)) - 0.5);
  vec2 q = (p + .63*vec2(fb2(p*.68),fb2(p*.82+15.))+w1*1.56+.047*vec2(fb2(p*9.),fb2(p*12.+2.))+.014*vec2(vnoise(p*52.),vnoise(p*48.+21.))) / 0.337;
  vec2 nc = floor(q);
  vec2 f = q - nc;

  vec2 mr = vec2(0.0), bestG = vec2(0.0);
  float md = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash22(nc + g + vec2(17.3, -8.1));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; bestG = g; }
    }
  }
  float dEdge = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      if (dot(g - bestG, g - bestG) < 0.01) continue;
      vec2 o = 0.14 + 0.72 * hash22(nc + g + vec2(17.3, -8.1));
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dEdge = min(dEdge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }

  float crackW = (.017+.048*panWeight)*(.16+1.43*fb2(p*2.6));
  float integrity=band(.19,.55,fb2(p*1.22)+.22*(fb2(p*14.)-.5));
  float primaryCrack = (1.0 - band(.002, crackW, dEdge))*integrity;
  float curlLip = exp(-sq((dEdge - crackW * 1.45) / 0.085)) * panWeight*integrity;

  // Secondary finer hairline crazing inside primary clay plates
  vec2 q2 = (R2 * (p+.017*vec2(fb2(p*19.),fb2(p*23.)))) / .122+hash22(nc+bestG);
  vec2 nc2 = floor(q2);
  vec2 f2 = q2 - nc2;
  float md2 = 8.0, dEdge2 = 8.0;
  vec2 mr2 = vec2(0.0), bg2 = vec2(0.0);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.18 + 0.64 * hash22(nc2 + g + vec2(-23.1, 41.7));
      vec2 r = g + o - f2;
      float d = dot(r, r);
      if (d < md2) { md2 = d; mr2 = r; bg2 = g; }
    }
  }
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      if (dot(g - bg2, g - bg2) < 0.01) continue;
      vec2 o = 0.18 + 0.64 * hash22(nc2 + g + vec2(-23.1, 41.7));
      vec2 r = g + o - f2;
      vec2 dr = r - mr2;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dEdge2 = min(dEdge2, 0.5 * (dot(r, r) - md2) * inversesqrt(dr2));
      }
    }
  }
  float fineCrack = (1.0 - band(0.006, 0.036, dEdge2)) * 0.47 * panWeight*band(.37,.67,fb2(p*2.1))*band(.02,.12,dEdge);
  return vec2(sat(max(primaryCrack * panWeight, fineCrack)), curlLip);
}

// Alluvial basin plain rising to stratified flat-topped red-ochre gibber mesas on the horizon
float macroHeight(vec2 p) {
  float plainUndul = 1.45 * fb3(p * 0.010 + vec2(1.7, -3.2)) + 0.48 * fb2(p * 0.030 + vec2(-4.5, 2.8));

  float d=length(p-vec2(0,20));
  if(d<148.)return plainUndul;
  float a=fb3(p*.011),b=fb3(p*.058);
  // Jointed cap retreats into a tilted spur. Gullying follows the local fall line.
  vec2 s=vec2(p.x+.32*p.y+139.,p.y+327.);
  float edge=min(length(s*vec2(1.24,.9))-84.,length((s+vec2(112,45))*vec2(.66,1.))-91.);
  float joint=fb3(p*.062)+.31*ridge2(p*.19);
  float foot=-edge+52.*(a-.5)+8.*(joint-.64);
  float channel=fb3(vec2(s.x*.070,s.y*.021)+.94*a+.53*b)+.24*ridge2(vec2(s.x*.37,s.y*.082));
  float colluvium=band(-106.,6.,foot+(6.+9.*a)*(channel-.6));
  float h=(13.+13.*a)*colluvium*colluvium+4.*band(-145.,-18.,foot);
  h+=band(-60.,-10.,foot)*(1.6*(channel-.56)+1.1*(b-.5));
  h+=band(-6.,.3,foot)*(5.+5.*a)+band(1.,5.,foot+2.*(channel-.5))*(4.+3.*a)
      +band(7.,11.,foot+4.*(b-.5))*4.+4.*a;
  h*=band(145.,258.,d);
  float far=band(312.,565.,d)*(8.+59.*fb3(p*.006)+6.*b);
  return plainUndul+band(148.,225.,d)*max(h,far);

}

float height(vec2 p) {
  if(length(p-vec2(0.,20.))>=195.)return macroHeight(p);
  vec2 g = gilgaiField(p);
  float panW = (1.0 - band(0.20, 0.52, g.x)) * alluvialPlainMask(p);
  float crackH = 0.0;
  if (panW > 0.02 && length(p - vec2(0.0, 12.0)) < 55.0) {
    vec2 ck = clayCrackField(p, panW);
    // Smoothly beveled desiccation clefts (prevents macro heightfield stair-stepping while preserving depth)
    crackH = -0.006 * ck.x + 0.0029 * ck.y + (.009*(fb2(p*6.)-.5)+.002*(vnoise(p*57.)-.5))*panW;
    crackH*=1.-band(32.,55.,length(p-vec2(0,12)));
  }
  float rubble=0.;
  if(panW>.02 && dot(p,p)<1400.){
    float spall=band(.54,.76,fb2(p*12.+4.));
    crackH+=panW*spall*.004*band(.38,.72,vnoise(p*86.))*(1.-band(25.,37.,length(p)));
  }
  if(g.x>.24 && dot(p,p)<10000.){
    float cov=band(.24,.76,g.x)*band(.22,.69,fb2(p*1.43));
    rubble=(1.-band(60.,99.,length(p)))*cov*(.026*(fb2(p*5.8)-.48)+.012*band(.55,.86,vnoise(p*23.)));
  }
  return macroHeight(p) + g.y + crackH+rubble;
}

int ecoBand(float bVal) {
  if (bVal < 0.32) return 0;
  if (bVal < 0.66) return 1;
  return 2;
}

struct Saltbush {
  vec2  rootXZ;
  float radius;
  float height;
  float vigor;    // 0 = absent
  int   bandId;   // 0 = pan-rim seedling, 1 = runoff shelf shrub, 2 = raised mound old-man saltbush
  int   pheno;    // 0 = silver-glaucous Atriplex, 1 = low gnarled bluebush, 2 = amber-olive ruby saltbush, 3 = gnarled deadwood
  float instId;   // unique per-instance categorical identity hash
  float seed;
  vec2  lean;
};

Saltbush getSaltbush(vec2 cellId) {
  Saltbush S;
  vec3 h = hash32(cellId + vec2(31.7, -19.2));
  vec2 jitter = 0.206 + 0.588 * h.xy;
  S.rootXZ = ROT_DDA_INV * ((cellId + jitter) * CELL);
  S.seed = h.z;
  S.instId = hash12(cellId * 1.91 + vec2(73.4, -41.9));
  S.lean = (hash22(cellId + vec2(-11.2, 53.7)) - 0.5) * 0.40;

  if (alluvialPlainMask(S.rootXZ) < 0.25) {
    S.vigor = 0.0; S.radius = 0.0; S.height = 0.0; S.bandId = 0; S.pheno = 0;
    return S;
  }

  vec2 g = gilgaiField(S.rootXZ);
  float bVal = g.x;
  S.bandId = ecoBand(bVal);

  float occProb = (bVal < 0.25) ? 0.0
                : (bVal < 0.32) ? 0.16
                : (bVal < 0.66) ? mix(0.42, 0.68, (bVal - 0.32) / 0.34)
                                : 0.53;

  // Keep foreground bare pan clear + prevent any shrub from clipping directly into the hero lens bottom edge
  if (length(S.rootXZ - vec2(0.0, 13.2)) < 2.4) occProb = 0.0;
  if (length(S.rootXZ - vec2(-2.2, 21.8)) < 2.6) occProb = 0.0;

  float colony=fb2(S.rootXZ*.117+vec2(2.,7.));
  occProb *=mix(.09,1.78,band(.31,.67,colony))*mix(.65,1.21,band(.2,.68,fb2(S.rootXZ*.049+8.)));
  float occHash = hash12(cellId * 1.43 + vec2(12.8, 67.1));
  if (occProb <= 0.0 || occHash >= occProb) {
    S.vigor = 0.0; S.radius = 0.0; S.height = 0.0; S.pheno = 0;
    return S;
  }

  S.vigor = sat(0.36 + 0.64 * hash12(cellId + vec2(-47.1, 8.6)));
  float phHash = hash12(cellId * 2.31 + vec2(19.5, 44.2));

  if (S.bandId == 2) {
    S.pheno = (phHash < 0.48) ? 0 : (phHash < 0.74) ? 1 : (phHash < 0.88) ? 2 : 3;
    S.radius = clamp(0.40 + 0.23 * S.vigor, 0.34, 0.63);
    S.height = 0.68 * ((S.pheno == 1) ? (0.44 + 0.30 * S.vigor) : (0.64 + 0.54 * S.vigor));
  } else if (S.bandId == 1) {
    S.pheno = (phHash < 0.34) ? 1 : (phHash < 0.68) ? 2 : (phHash < 0.88) ? 0 : 3;
    S.radius = clamp(0.28 + 0.24 * S.vigor, 0.24, 0.54);
    S.height = (S.pheno == 1) ? (0.26 + 0.24 * S.vigor) : (0.34 + 0.36 * S.vigor);
  } else {
    S.pheno = 2;
    S.radius = 0.18 + 0.10 * S.vigor;
    S.height = 0.16 + 0.12 * S.vigor;
  }
  float maturity=.40+.74*band(.17,.82,.52*colony+.48*S.vigor);
  S.radius*=maturity;
  S.height*=maturity*(.64+.62*S.instId);
  if(colony<.34 && S.seed<.63)S.pheno=3;
  if(distance(S.rootXZ,vec2(-3.,15.))<1.22){
    float age=band(14.6,15.95,S.rootXZ.y);
    S.radius=mix(.40,.73,age); S.height=mix(.38,.89,age);
    S.pheno=age>.5?0:1;
  }
  return S;
}

float outbackWind(vec2 p, float phase) {
  return 0.10 + 0.31 * sin(TAU * phase - p.x * 0.26 + p.y * 0.18)
              + 0.12 * sin(2.0 * TAU * phase - p.x * 0.46 - p.y * 0.32);
}

vec3 sky(vec3 v, vec3 sun, float neutralMix, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.029, 0.185, 0.405);
  vec3 horizon = mix(vec3(0.78, 0.73, 0.65), vec3(0.94, 0.77, 0.55), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y*2.67), 0.44));
  c += vec3(0.48, 0.30, 0.13) * pow(s, 5.5) * (1.0 - 0.56 * sat(y));

  vec2 q=v.xz/(y+.086)*vec2(1.05,1.12);
  q+=vec2(4.7,2.3);
  // Two advected samples crossfade at matching phase endpoints.
  vec2 drift=vec2(.072,-.016);
  vec2 qa=q-drift*phase,qb=qa+drift;
  float wt=band(.0,1.,phase);
  float broad=mix(fb3(qa*.71),fb3(qb*.71),wt);
  float fleecy=mix(fb3(qa*3.1+3.*broad)+.32*fb3(qa*9.),
                    fb3(qb*3.1+3.*broad)+.32*fb3(qb*9.),wt);
  float cl=.72*broad+.28*fleecy;
  float edge=mix(fb3(qa*17.1+fleecy),fb3(qb*17.1+fleecy),wt);
  cl+=.067*(edge-.5);
  vec3 light=mix(vec3(.39,.46,.56),vec3(1.65,1.44,1.21),band(.44,.88,fleecy+.14*edge-.20*broad));
  c=mix(c,light,band(.595,.704,cl)*band(.028,.15,y)*.86);

  if (neutralMix < 0.5) {
    c += vec3(0.58, 0.38, 0.16) * pow(s, 26.0) + vec3(3.0, 2.4, 1.6) * band(0.9995, 0.99994, s);
  } else {
    c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)) * 0.92);
  }
  return c;
}

vec3 saltbushColor(int pheno, float seed, float outer, float openAmt) {
  if (pheno == 0) {
    // Silvery-glaucous Old-Man / Bladder Saltbush (Atriplex): cool sage-glaucous foliage clearly distinct from red clay
    vec3 core  = vec3(0.075, 0.125, 0.105);
    vec3 leaf  = mix(vec3(0.138, 0.218, 0.157), vec3(0.26, 0.388, 0.337), seed);
    vec3 fruit = mix(vec3(0.50, 0.46, 0.32), vec3(0.54, 0.42, 0.25), openAmt);
    vec3 top   = mix(leaf, fruit, band(0.58, 0.94, seed) * 0.34 * outer);
    return mix(core, mix(top,vec3(.43,.325,.15),.52*openAmt), band(0.14, 0.84, outer));
  } else if (pheno == 1) {
    // Frosty Pearl Bluebush (Maireana sedifolia): luminous cool silver-blue-cyan knotted velvet tufts
    vec3 core = vec3(0.085, 0.145, 0.165);
    vec3 blue = mix(vec3(0.18, 0.27, 0.24), vec3(0.31, 0.42, 0.385), seed);
    return mix(core, blue, band(0.12, 0.84, outer));
  } else if (pheno == 2) {
    // Seasonal Ruby / Copperburr Saltbush: rich olive-sage foliage with warm bronze-olive tips (clearly separate from ochre clay!)
    vec3 olive  = mix(vec3(0.095, 0.175, 0.075), vec3(0.20, 0.30, 0.12), seed);
    vec3 bronze = mix(vec3(0.34, 0.28, 0.10), vec3(0.46, 0.30, 0.12), sat(seed + 0.35 * openAmt));
    return mix(olive, bronze, sat(0.22 + 0.64 * openAmt + 0.28 * outer));
  } else {
    // Senescent gnarled saltbush: weathered bleached-silver twigs with sparse cool grey-sage surviving tufts
    vec3 wood = mix(vec3(0.26, 0.24, 0.21), vec3(0.44, 0.42, 0.38), seed);
    vec3 tuft = vec3(0.18, 0.24, 0.18);
    return mix(wood, tuft, band(0.48, 0.88, outer) * 0.55);
  }
}

void terrainMaterial(vec3 p, inout vec3 N, float px, float openAmt, float litterApron,
                     out vec3 albedo, out float rough, out float crackVis) {
  vec2 q = p.xz;
  float plainM = alluvialPlainMask(q);
  vec2 g = gilgaiField(q);
  float bVal = sat(g.x+.41*(fb2(q*3.8)-.5)+.16*(vnoise(q*31.)-.5));

  float panW   = (1.0 - band(0.24, 0.56, bVal)) * plainM;
  float shelfW = band(0.24, 0.44, bVal) * (1.0 - band(0.56, 0.76, bVal)) * plainM;
  float moundW = band(0.58, 0.82, bVal) * plainM;

  float mFade = 1.0 - band(0.009, 0.064, px);
  vec2 ck = clayCrackField(q, panW + 0.32 * shelfW)*(1.-band(.014,.058,px));
  crackVis = ck.x;

  float fine  = fb3(q * 1.45 + vec2(4.2, -3.1));
  float crumb = fb3(q * 8.5 + vec2(-2.1, 7.4));
  float grit  = vnoise(q * 28.0 + vec2(6.4, -3.9));

  // Band 0: Bare cracking clay pan (sun-baked cool grey-taupe mineral smectite crust, dark shadowed desiccation clefts)
  vec3 panCrust  = mix(vec3(0.27, 0.16, 0.11), vec3(0.55, 0.43, 0.34), 0.02 + 0.57 * fine+.31*crumb+.24*(grit-.3));
  vec3 crackDark = vec3(0.042, 0.030, 0.024);
  float stain=band(.31,.68,fb2(q*.84+7.)+.18*(crumb-.5));
  float flakes=band(.54,.76,fb2(q*12.+4.))*band(.38,.72,vnoise(q*86.));
  panCrust*=.72+.33*stain+.31*flakes*mFade;
  panCrust+=vec3(.095,.102,.098)*band(.52,.82,grit)*stain*mFade;
  vec3 panCol    = mix(panCrust, crackDark, ck.x * 0.76);
  panCol         = mix(panCol, vec3(0.75, 0.71, 0.64), ck.y * 0.085);

  // Band 1: Runoff shelf (warm iron-ochre clay with pale calcic sheet-wash streaks & finer crazing)
  float washStreaks = ridge2(ROT_GIL * q * vec2(1.8, 0.65) + vec2(1.4 * fb2(q * 0.6), 0.0));
  vec3 shelfClay  = mix(vec3(0.42, 0.22, 0.12), vec3(0.58, 0.36, 0.21), fine);
  vec3 siltStreak = vec3(0.66, 0.55, 0.43);
  vec3 shelfCol   = mix(shelfClay, siltStreak, band(0.56, 0.86, washStreaks) * 0.44);
  shelfCol        = mix(shelfCol, crackDark, ck.x * 0.58);

  // Band 2: Raised calcareous puff mound (deep terracotta-ochre friable self-mulching clay + fine calcic grit & gibber)
  vec3 puffClay = mix(vec3(0.32, 0.130, 0.064), vec3(0.50, 0.23, 0.112), 0.50 * fine + 0.50 * crumb);
  float crumbCrack = 1.0 - band(0.08, 0.36, ridge2(q * 7.2 + vec2(3.1, -2.4)));
  float fineGrit = vnoise(q * 42.0 + vec2(-4.1, 7.2));
  float calcFleck = band(0.76, 0.90, vnoise(q * 19.0 + vec2(3.1, 9.2)) * fineGrit) * mFade;
  float gibFleck  = band(0.74, 0.89, vnoise(q * 15.0 + vec2(-8.4, 2.7)) * (1.0 - fineGrit)) * mFade;
  vec3 moundCol = puffClay * (0.78 + 0.36 * grit) * (1.0 - 0.28 * crumbCrack * mFade);
  moundCol      = mix(moundCol, vec3(0.68, 0.62, 0.52), calcFleck * 0.62);
  moundCol      = mix(moundCol, vec3(0.11, 0.068, 0.052), gibFleck * 0.68);

  vec3 clayCol = mix(panCol, shelfCol, band(0.26, 0.42, bVal));
  clayCol      = mix(clayCol, moundCol, band(0.60, 0.76, bVal));

  // Basal saltbush root-collar apron: wind-trapped pale dry leaf litter, fallen twigs & dark organic humus
  // grounding every shrub root visibly into the gilgai shelf & puff mound!
  if (litterApron > 0.01) {
    float twigMat = ridge2(q * 16.0 + vec2(3.4, -2.1));
    vec3 dryLitter = mix(vec3(0.24, 0.17, 0.11), vec3(0.44, 0.37, 0.26), 0.55 * grit + 0.45 * twigMat);
    clayCol = mix(clayCol, dryLitter, sat(litterApron * 0.78));
  }

  // Seamless far-field alluvial shrubland continuity calibrated to match DDA saltbush + clay average luminance
  float distCam = length(q - vec2(0.0, 20.0));
  float farPlain = band(80.0, 140.0, distCam) * plainM;
  float farShrubD = band(0.36, 0.72, bVal) * band(0.34, 0.74, fb2(q * 0.38 + vec2(5.1, -2.3)));
  vec3 farBushCol = mix(vec3(0.24, 0.30, 0.27), vec3(0.34, 0.24, 0.13), band(0.42, 0.76, fb2(q * 0.08 + vec2(1.0, 4.0)) + 0.25 * openAmt));
  clayCol = mix(clayCol, farBushCol, farShrubD * farPlain * 0.55);

  // Distant stratified flat-topped red-ochre gibber mesas & breakaway escarpments (zero gilgai!)
  float mesaMask = (1.0 - plainM) * band(1.8, 8.5, p.y);
  float mesaStrata = ridge2(vec2(q.x * 0.025, p.y * 0.58 + 0.45 * fb2(q * 0.035)));
  float mesaVarnish = ridge2(vec2(q.x * 0.065 + q.y * 0.03, p.y * 0.08));
  vec3 mesaRed = mix(vec3(0.34, 0.12, 0.06), vec3(0.505, 0.215, 0.105), mesaStrata);
  float bedding=p.y+.017*q.x+1.22*fb2(q*.042);
  float cap=fb3(vec2(.12*q.x+.06*q.y,bedding*1.2));
  mesaRed *= (.43+.34*mesaVarnish+.66*cap);
  mesaRed=mix(mesaRed,vec3(.67,.34,.18),.47*band(.66,.86,cap));
  vec3 talusOchre = mix(vec3(0.42, 0.20, 0.10), vec3(0.56, 0.30, 0.15), fine);
  vec3 rangeCol = mix(talusOchre, mesaRed, band(0.42, 0.84, mesaMask));
  clayCol = mix(clayCol, rangeCol, (1.0 - plainM) * 0.94);

  // Crisp micro-normals: sharp clay cracks on pans, earthy friable crumbs on mounds
  float epsC = 0.014;
  if (mFade > 0.02 && (panW + 0.32 * shelfW) > 0.05) {
    float cx = clayCrackField(q + vec2(epsC, 0.0), panW + 0.32 * shelfW).x - ck.x;
    float cz = clayCrackField(q + vec2(0.0, epsC), panW + 0.32 * shelfW).x - ck.x;
    N = normalize(N + vec3(cx, 0.0, cz) * (0.10 * mFade));
  }
  float c1 = vnoise(q * 18.0) - 0.5;
  float c2 = vnoise(q * 18.0 + vec2(5.1, -3.7)) - 0.5;
  N = normalize(N + vec3(c1, 0.0, c2) * (0.16 * moundW + 0.14 * shelfW+.075*panW) * mFade);

  float clasts=band(.48,.8,bVal)*band(.53,.79,vnoise(q*23.))*band(.22,.69,fb2(q*1.43));
  clayCol=mix(clayCol,mix(vec3(.14,.057,.044),vec3(.64,.44,.22),crumb),clasts);
  float grain=fb2(q*112.);
  float weather=band(.24,.68,bVal)*band(.20,.76,fb2(q*2.6));
  float att=1.-band(.004,.032,px);
  N=normalize(N+vec3(grain-.5,0,vnoise(q*83.)-.5)*(.19+.53*weather)*att);
  albedo = clayCol*(1.+(grain-.5)*(.33+.58*weather)*att);
  rough = mix(0.95, 0.96, moundW);
  rough = mix(rough, 0.96, ck.x);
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

bool rayStem(vec3 ro, vec3 rd, vec3 a, vec3 b, float r0, float r1, float lo, float hi,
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
  float B = dot(ocP, rdP);
  float rMid = 0.5 * (r0 + r1);
  float C = dot(ocP, ocP) - rMid * rMid;
  float disc = B * B - A * C;
  if (disc < 0.0) return false;
  float at = (-B - sqrt(disc)) / A;
  if (at < lo || at >= min(hi, bestT)) return false;
  float h = ocAx + at * rdAx;
  if (h < 0.0 || h > L) return false;
  vec3 pt = ro + rd * at;
  vec3 cp = a + ax * h;
  if (length(pt - cp) > mix(r0, r1, h / L) * 1.15) return false;
  bestT = at;
  bestN = normalize(pt - cp);
  return true;
}

// Explicit gnarled dryland saltbush & bluebush intersection:
// Crooked pale-grey woody basal trunks + crooked bearing limbs with fine lateral sprays
// with crisp scurfy micro-silhouette breakup and real sky gaps (never smooth fuzzy balls!).
bool intersectSaltbush(vec3 ro, vec3 rd, vec3 rootPos, Saltbush S, float wind, float openAmt,
                       float tNear, float tFar, bool refMode, float lodW,
                       out float hitT, out vec3 hitN, out vec3 hitCol, out float hitOcc, out bool hitWood, out float cov) {
  hitT = tFar;
  hitN = vec3(0.0, 1.0, 0.0);
  hitCol = vec3(0.32);
  hitOcc = 0.7;
  hitWood = false;
  cov = 0.0;

  // Connected crown hierarchy. Each shoot fans out from a bearing limb.
  bool found=false;
  vec3 root=rootPos-vec3(0,.012,0);
  float H=S.height,R=S.radius;
  vec3 wood=vec3(.098,.067,.047)*(.76+.51*S.seed);
  vec3 drift=vec3(1.,.0,-.43)*wind*H*.24;
  float pixel=max(.0006,(tNear+S.radius)*(uCamMode==1?.79:.98)/uResolution.y);
  if(rayStem(ro,rd,rootPos-vec3(0,.08,0),rootPos+vec3(0,.041,0),R*.038,R*.038,tNear,tFar,hitT,hitN)){
    hitCol=wood; hitOcc=.5; hitWood=true;found=true; cov=1.;
  }
  for(int j=0;j<14;j++){
    float k=float(j);
    vec3 h=hash32(vec2(S.instId*64.,k+31.));
    float a=S.seed*TAU+k*2.39996+.91*h.x;
    vec3 dir=vec3(cos(a),0,sin(a));
    float damage=band(.34,.76,fb2(S.rootXZ*.29+dir.xz*.65));
    float exposure=dot(dir.xz,vec2(.92,-.39));
    float spread=(.15+.62*h.y)*(.62+.48*damage)*(1.+.23*exposure);
    float lift=(.37+.47*h.z)*(1.19-.60*spread)*(.57+.61*damage)*(1.-.24*exposure);
    vec3 knee=root+dir*R*spread*(.31+.45*h.x)+vec3(-dir.z,0,dir.x)*(.22*h.z-.11)*R+vec3(0,H*(.14+.22*h.z),0)+.09*drift;
    vec3 tip=rootPos+dir*R*spread+vec3(S.lean.x*.23,lift,S.lean.y*.23)*H+drift*lift*lift;
    if(tNear<(refMode?44.:28.)){
      // The woody leader bows from an upright butt into the exposed fork.
      vec3 butt=root+vec3(.045*dir.x*R,H*(.14+.062*h.y),.045*dir.z*R);
      vec3 last=root;
      bool woodHit=false;
      for(int seg=1;seg<=6;seg++){
        float t=float(seg)/6.;
        vec3 joint=mix(mix(root,butt,t),mix(knee,tip,t),t);
        joint+=vec3(dir.z,0.,-dir.x)*R*(h.z-.5)*sin(TAU*t)*.073;
        float thick=R*mix(.017,.005,t);
        vec3 lap=normalize(joint-last)*thick*.42;
        if(rayStem(ro,rd,last-lap,joint+lap,thick,thick,tNear,tFar,hitT,hitN))woodHit=true;
        last=joint;
      }
      if(woodHit){
        hitCol=wood*(.61+.43*h.z); hitOcc=.49; hitWood=true; found=true; cov=1.;
      }
    }
    if((S.pheno==3 && h.x<.68)||damage<.07)continue;
    vec3 rel=tip-ro;
    vec3 off=rel-rd*dot(rd,rel);
    if(dot(off,off)>sq(.57*max(R,H)))continue;
    int n=tNear<23.?15:9;
    for(int m=0;m<15;m++){
      if(m>=n)break;
      vec3 b=hash32(vec2(S.seed*47.+k*1.7,float(m)+9.));
      vec3 end=mix(tip,knee,.39*b.z*b.z)+vec3((b.x-.5)*R*.58,(b.y-.48)*H*.48,(b.z-.5)*R*.58)
          +drift*(b.y-.42)*.43;
      float fork=(3.+floor(3.*b.x))/6.;
      vec3 butt=root+vec3(.045*dir.x*R,H*(.14+.062*h.y),.045*dir.z*R);
      vec3 base=mix(mix(root,butt,fork),mix(knee,tip,fork),fork)
               +vec3(dir.z,0.,-dir.x)*R*(h.z-.5)*sin(TAU*fork)*.073;
      if(tNear<12. && rayStem(ro,rd,base,end,.003,.003,tNear,tFar,hitT,hitN)){
         hitCol=wood; hitOcc=.71;hitWood=true;found=true;cov=1.;
      }
      float size=(.06+.09*b.x)*(n==9?1.22:1.);
      vec3 rad=vec3(R,H*.88,R)*size;
      float lo,hi;
      if(!rayEllipsoid(ro,rd,end,tNear<(refMode?36.:21.)?rad*1.40+.079:rad,lo,hi)||lo>=hitT||hi<tNear)continue;
      vec3 local=ro+rd*lo-end;
      float leaf=.55;
      float alpha=.94;
      if(tNear<(refMode?36.:21.)){
        // Small groups of flattened, ascending leaf blades on each spray.
        bool blade=false;
        float nearest=hitT;
        for(int l=0;l<24;l++){
          vec3 h3=hash32(vec2(b.y*74.+float(l),b.z*68.+12.));
          float node=(float(l)+h3.z)/24.;
          vec3 shoot=normalize(end-base+vec3(0,.016,0));
          float angle=float(l)*2.40+TAU*b.x+2.7*h3.y;
          vec3 axis=normalize(.46*shoot+vec3(cos(angle),h3.y-.37,sin(angle))+
                              vec3(0,.39*node,0)+drift*.72);
          float len=min(.030,rad.x*.44+.006)*(.60+.64*h3.x)*(.78+.40*node);
          vec3 c=mix(end,base,(.22+.36*b.y)*node)+axis*len*.83;
          vec3 diff=c-ro;
          float along=dot(diff,rd);
          vec3 lateral=diff-rd*along;
          float width=len*(.21+.23*h3.z)+pixel*.32;
          vec3 face=normalize(cross(axis,vec3(-sin(angle),h3.x-.52,cos(angle))));
          float kappa=1.-sq(width/len);
          float flatness=sq(width/(.35*width+.64*pixel));
          vec3 metric=rd-kappa*dot(axis,rd)*axis+flatness*dot(face,rd)*face;
          float denom=dot(metric,rd);
          float dt=dot(lateral,metric)/denom;
          vec3 q=rd*dt-lateral;
          float d=sqrt(max(0.,dot(q,q)-kappa*sq(dot(q,axis))+flatness*sq(dot(q,face))));
          if(d>width+.51*pixel)continue;
          dt-=sqrt(max(0.,width*width-d*d)/denom);
          if(along+dt>nearest || along+dt<tNear)continue;
          if(blade && d>width+.18*pixel)continue;
          nearest=along+dt;blade=true;
          alpha=1.-band(width-.85*pixel,width+.85*pixel,d);
          q=rd*dt-lateral;
          hitN=normalize(.36*axis+(q-kappa*dot(q,axis)*axis+flatness*dot(face,q)*face)/width+vec3(0,.48,0));
          leaf=.22+.52*h3.z+.37*b.y-.21*node;
        }
        if(!blade)continue;
        lo=nearest;
      }else {
         leaf=fb2((local.xy+local.z*.63)*34.+b.xy*13.);
         if(leaf<.30)continue;
         hitN=normalize(local/(rad*rad)*rad.x+vec3(b.z-.5,leaf-.25,b.y-.5)*2.4);
      }
      hitT=lo;hitWood=false;found=true;
      hitOcc=.24+.73*sat(lift+b.y*.28+.2*dot(dir,normalize(SUN_HERO)));
      hitCol=saltbushColor(S.pheno,S.seed,hitOcc,openAmt)*(.48+.62*leaf);
      cov=.54+.46*alpha;
    }
  }
  return found;
}

struct BushHit {
  bool  hit;
  float t;
  vec3  normal;
  vec3  albedo;
  float occl;
  float cov;
  int   bandId;
  int   pheno;
  float instId;
  bool  isWood;
  float lodW;
};

BushHit traceSaltbush(vec3 ro, vec3 rd, float maxT, float phase, float openAmt, bool refMode) {
  BushHit B;
  B.hit = false; B.t = maxT; B.normal = vec3(0.0, 1.0, 0.0); B.albedo = vec3(0.0);
  B.occl = 1.0; B.cov = 0.0; B.bandId = 0; B.pheno = 0; B.instId = 0.0; B.isWood = false; B.lodW = 0.0;

  float lodNear = refMode ? 52.0 : 24.0;
  float lodFar  = refMode ? 96.0 : 62.0;
  float tLim = min(maxT, 118.0);
  if (ro.y > 14.0 && rd.y >= 0.0) return B;
  if (tLim <= 0.05) return B;

  vec2 roR = ROT_DDA * (ro.xz + rd.xz * 0.05);
  vec2 rdR = ROT_DDA * rd.xz;
  vec2 cell = floor(roR / CELL);
  vec2 stepDir = sign(rdR);
  vec2 invRd = 1.0 / (abs(rdR) + vec2(1e-6));
  vec2 tDelta = CELL * invRd;
  vec2 nextBnd = (cell + step(0.0, rdR)) * CELL;
  vec2 tMax = (nextBnd - roR) / (rdR + vec2(sign(rdR.x + 1e-7) * 1e-6, sign(rdR.y + 1e-7) * 1e-6));
  if (abs(rdR.x) < 1e-5) tMax.x = 1e6;
  if (abs(rdR.y) < 1e-5) tMax.y = 1e6;

  float tCell = 0.05;
  int maxCells = refMode ? 76 : 60;

  for (int stepIdx = 0; stepIdx < 76; stepIdx++) {
    if (stepIdx >= maxCells || tCell >= min(tLim, B.t)+.72) break;

    Saltbush S = getSaltbush(cell);
    if (S.vigor > 0.001) {
      float rootY = height(S.rootXZ);
      vec3 rootPos = vec3(S.rootXZ.x, rootY, S.rootXZ.y);
      vec3 domC = rootPos + vec3(S.lean.x * S.height * 0.25, 0.50 * S.height, S.lean.y * S.height * 0.25);
      vec3 domR = vec3(S.radius * 1.6, S.height * 1.03, S.radius * 1.6);

      float e0, e1;
      if (rayEllipsoid(ro, rd, domC, domR, e0, e1)) {
        float tNear = max(0.05, e0);
        float tFar  = min(min(tLim, B.t), e1);
        if (tFar > tNear) {
          float lodW = band(lodNear, lodFar, tNear);
          float wind = outbackWind(S.rootXZ, phase);
          float hT, hO, hCov;
          vec3 hN, hC;
          bool hWood;
          if (intersectSaltbush(ro, rd, rootPos, S, wind, openAmt, tNear, tFar, refMode, lodW,
                                hT, hN, hC, hO, hWood, hCov)) {
            float farFade = 1.0 - band(86.0, 118.0, hT);
            float effCov = hCov * farFade;
            if (hT < B.t && effCov > 0.14) {
              B.hit = true; B.t = hT; B.normal = hN; B.albedo = hC; B.occl = hO;
              B.cov = effCov; B.bandId = S.bandId; B.pheno = S.pheno;
              B.instId = S.instId; B.isWood = hWood; B.lodW = lodW;
            }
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
  return B;
}

// Local shrub cast shadow + basal root-collar AO + trapped leaf-litter apron on gilgai shelves
vec3 saltbushShadowAndContact(vec3 p, vec3 sun) {
  float sh = 1.0;
  float contact = 1.0;
  float litter = 0.0;
  vec2 baseCell = floor((ROT_DDA * p.xz) / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      Saltbush S = getSaltbush(baseCell + vec2(float(i), float(j)));
      if (S.vigor <= 0.001 || distance(S.rootXZ,p.xz)>2.46) continue;
      vec2 rel = p.xz - S.rootXZ;
      float r2 = dot(rel, rel);
      // Tight dark root-collar shadow + broader drip-line contact AO
      float tightRoot = exp(-r2 / (0.14 * S.radius * S.radius + 0.01));
      float dripAO    = exp(-r2 / (0.72 * S.radius * S.radius + 0.03));
      contact = min(contact, 1.0 - 0.45 * tightRoot - 0.38 * dripAO);
      // Organic wind-trapped dry saltbush leaf-litter & twig apron around root base
      float apronNoise = 0.65 + 0.70 * vnoise(p.xz * 7.5 + S.rootXZ);
      litter = max(litter, exp(-r2 / (0.85 * S.radius * S.radius + 0.04)) * apronNoise);

      float rootY = height(S.rootXZ);
      vec3 domC = vec3(S.rootXZ.x + S.lean.x * S.height * 0.25, rootY + 0.50 * S.height,
                       S.rootXZ.y + S.lean.y * S.height * 0.25);
      vec3 domR = vec3(S.radius * 1.42, S.height * 1.1, S.radius * 1.42);
      float e0, e1;
      domC.xz+=vec2(1.,-.43)*outbackWind(S.rootXZ,fract(uTime/3.))*S.height*.105;
      if (rayEllipsoid(p + vec3(0.0, 0.03, 0.0), sun, domC, domR, e0, e1)) {
        float chord = max(0.0, e1 - max(0.02, e0));
        if(length(p.xz)<38.){
          chord=0.;
          vec3 rootPos=vec3(S.rootXZ.x,rootY,S.rootXZ.y);
          float R=S.radius,H=S.height;
          vec3 drift=vec3(1.,0.,-.43)*outbackWind(S.rootXZ,fract(uTime/3.))*H*.24;
          for(int l=0;l<14;l++){
            float k=float(l);
            vec3 h=hash32(vec2(S.instId*64.,k+31.));
            float a=S.seed*TAU+k*2.39996+.91*h.x;
            vec3 dir=vec3(cos(a),0,sin(a));
            float damage=band(.34,.76,fb2(S.rootXZ*.29+dir.xz*.65));
            if((S.pheno==3 && h.x<.68)||damage<.07)continue;
            float exposure=dot(dir.xz,vec2(.92,-.39));
            float spread=(.15+.62*h.y)*(.62+.48*damage)*(1.+.23*exposure);
            float lift=(.37+.47*h.z)*(1.19-.60*spread)*(.57+.61*damage)*(1.-.24*exposure);
            vec3 tip=rootPos+dir*R*spread+vec3(S.lean.x*.23,lift,S.lean.y*.23)*H+drift*lift*lift;
            vec3 diff=mix(tip,rootPos,.064)-p;
            float depth=dot(diff,sun);
            float miss=length(diff-sun*max(0.,depth));
            chord+=.32*(1.-band(.13*R,.48*R,miss))*band(0.,.12,depth);
          }
        }
        float porosity=fb2(p.xz*11.+sun.xz*p.y*15.);
        sh *= exp(-(1.-band(1.94,2.44,length(rel)))*chord * (S.pheno == 3 ? 1.1 : 3.9)*band(.13,.61,porosity));
      }
    }
  }
  return vec3(sat(sh), sat(contact), sat(litter));
}

vec3 instanceColor(float id) {
  float h = fract(id * 11.618034);
  return clamp(0.52 + 0.45 * cos(TAU * h + vec3(0.0, 2.094, 4.188)), 0.06, 0.98);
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
  float fovScale = (camSel == 1) ? 0.392 : 0.455;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_HERO);
  if (lightMode == 1)      sun = normalize(vec3(-0.62, 0.56, -0.55));
  else if (lightMode == 2) sun = normalize(vec3(-0.89, 0.13, -0.44));
  else if (lightMode == 3) sun = normalize(vec3(0.18, 0.19, -0.96));
  else if (uLight == 1)    sun = normalize(vec3(-0.28, 0.90, -0.34));

  vec3 sunCol = neutral          ? vec3(1.55)
              : lightMode == 2   ? vec3(2.48, 1.54, 0.84)
              : lightMode == 3   ? vec3(2.26, 1.70, 1.16)
              : uLight == 1      ? vec3(1.92, 1.88, 1.78)
                                 : vec3(2.57, 2.02, 1.45);
  vec3 skyAmb = neutral          ? vec3(0.32)
              : lightMode == 2   ? vec3(0.18, 0.27, 0.44)
                                 : vec3(0.22, 0.33, 0.51);
  vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.32, 0.19, 0.10);

  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 84.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 940 : 790;
  float stepMul = uReference ? 0.54 : 0.96;
  for (int i = 0; i < 940; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if(t>105. && t<143. && gap>.15){lo=t;t+=min(1.4,gap*.9);continue;}
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float hitEps = max(0.002, t * 0.0010);
    float minStep = max(0.46 * hitEps, t * 0.0052 * band(50.0, 130.0, t) * band(0.06, 0.28, gap));
    float bound = gap / (0.20 + max(0.0, -v.y) + (uReference ? 2.1 : 1.45) * length(v.xz));
    t += max(minStep, min(bound * stepMul*(t>148. && gap<12.?.42:1.), max(0.72, t * 0.038)));
  }

  vec3 color = sky(v, sun, neutral ? 1.0 : 0.0, phase);
  float terrainT = FAR;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m; else t = m;
    }
    terrainT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float e = max(0.007, footprint * 1.35);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 sc = (t < 88.0) ? saltbushShadowAndContact(p, sun) : vec3(1.0, 1.0, 0.0);

    vec3 albedo;
    float rough, crackVis;
    terrainMaterial(p, normal, footprint, openAmt, sc.z, albedo, rough, crackVis);

    float vis = 1.0;
    float reach = max(.06,footprint*1.45);
    vec3 shOrg = p + normal * max(.03,.95*footprint)+vec3(0,footprint*.54,0);
    for (int i = 0; i < 36; i++) {
      vec3 a = shOrg + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 7.5 * g / reach);
      if (vis < 0.01 || reach > 70.0) break;
      reach += clamp(g * 0.55, 0.04 + 0.02 * reach, 0.45 + 0.16 * reach);
    }
    vis = sat(vis) * sc.x;
    float contactAO = sc.y;

    float nd = max(dot(normal, sun), 0.0);
    float crackAO = (1.0 - 0.38 * crackVis) * contactAO;
    vec3 illum = (skyAmb * (0.46 + 0.54 * normal.y) + bounceCol * (0.50 - 0.50 * normal.y)) * crackAO
               + sunCol * nd * vis * (1.0 - 0.22 * crackVis);
    vec3 groundCol = albedo * illum;

    vec3 hV = normalize(sun - v);
    float specPow = mix(42.0, 14.0, rough);
    float specGain = mix(0.24, 0.05, rough);
    groundCol += sunCol * pow(max(dot(normal, hV), 0.0), specPow) * vis * band(0.0, 0.12, nd) * specGain;

    float haze = 1.0 - exp(-t / HAZE-.21*band(26.,115.,t)-.20*band(88.,392.,t)-.52*band(335.,600.,t));
    vec3 fogCol = mix(vec3(.438,.525,.68), sky(vec3(v.x, 0.03, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.78, 0.27);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(groundCol, fogCol, haze);

    if (uDebug == 1) {
      float plainM = alluvialPlainMask(q);
      vec2 g = gilgaiField(q);
      int bId = ecoBand(g.x);
      vec3 bCol = (bId == 0) ? vec3(0.14, 0.30, 0.78)
                : (bId == 1) ? vec3(0.90, 0.68, 0.16)
                             : vec3(0.14, 0.74, 0.42);
      bCol = mix(vec3(0.55, 0.34, 0.24), bCol, plainM); // distant mesa rock clearly distinct from alluvial gilgai
      bCol = mix(bCol, vec3(0.10, 0.96, 0.96), crackVis * 0.92);
      float iso = ((1.0 - band(0.0, 0.018, abs(g.x - 0.32))) + (1.0 - band(0.0, 0.018, abs(g.x - 0.66)))) * plainM;
      bCol = mix(bCol, vec3(0.98, 0.98, 0.98), sat(iso) * 0.75);
      color = bCol * (0.55 + 0.45 * sat(nd + 0.25));
    } else if (uDebug == 2) {
      float plainM = alluvialPlainMask(q);
      vec2 g = gilgaiField(q);
      float reliefTone = 0.24 + 0.32 * g.x * plainM;
      vec3 base = vec3(reliefTone * 0.95, reliefTone * 0.92, reliefTone * 0.88);
      float iso = ((1.0 - band(0.0, 0.018, abs(g.x - 0.32))) + (1.0 - band(0.0, 0.018, abs(g.x - 0.66)))) * plainM;
      float contour = 1.0 - band(0.0, 0.055, abs(fract(p.y * 2.0) - 0.5));
      base = mix(base, vec3(0.08, 0.10, 0.12), crackVis * 0.65);
      base = mix(base, vec3(0.96, 0.96, 0.96), sat(iso) * 0.85);
      base = mix(base, vec3(0.65, 0.72, 0.82), contour * 0.28);
      color = base * (0.58 + 0.42 * sat(nd + 0.25));
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.06, 0.08, 0.11);
  }

  BushHit B = traceSaltbush(eye, v, terrainT, phase, openAmt, uReference);
  if (B.hit) {
    vec3 pos = eye + v * B.t;
    float wrapDiff = sat((dot(B.normal, sun) + 0.32) / 1.32);

    float sh = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 0.78;
      vec3 a = pos + sun * r;
      if (a.y < height(a.xz)) { sh = 0.22; break; }
    }
    sh *= mix(0.60, 1.0, B.occl);

    float rimFres = pow(max(1.0 - max(dot(B.normal, -v), 0.0), 1e-6), 2.8);
    float velvet = B.isWood ? 0.0 : (rimFres * (B.pheno <= 1 ? 0.065 : 0.038) * (0.35 + 0.65 * sh));
    vec3 velvetTint = neutral ? vec3(0.65) : vec3(0.76, 0.84, 0.82);

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.2);
    float sssGain = (lightMode == 3) ? 0.68 : 0.16;
    vec3 sss = B.albedo * (neutral ? vec3(0.40) : vec3(1.18, 1.12, 0.76)) * backLit * (0.30 + 0.70 * sh) * sssGain * (B.isWood ? 0.0 : 1.0);

    vec3 amb = skyAmb * (0.50 + 0.50 * B.normal.y) * B.occl + bounceCol * (0.50 - 0.50 * B.normal.y) * 0.85;
    vec3 bushCol = B.albedo * (amb + sunCol * sh * (0.105 + 0.895 * wrapDiff) * B.occl) + velvetTint * velvet * sunCol * 0.42 + sss;

    float haze = 1.0 - exp(-B.t / HAZE-.21*band(26.,115.,B.t));
    vec3 fogCol = mix(vec3(.438,.525,.68), sky(vec3(v.x, 0.03, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.78, 0.27);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    bushCol = mix(bushCol, fogCol, haze);

    if (uDebug == 1) {
      vec3 bCol = (B.bandId == 0) ? vec3(0.32, 0.58, 0.96)
                : (B.bandId == 1) ? vec3(0.98, 0.76, 0.22)
                                  : vec3(0.18, 0.90, 0.52);
      if (B.isWood) bCol *= 0.46;
      bushCol = bCol * (0.48 + 0.52 * B.occl);
    } else if (uDebug == 2) {
      vec3 iCol = instanceColor(B.instId);
      if (B.isWood) iCol *= 0.36;
      bushCol = iCol * (0.50 + 0.50 * B.occl);
    }

    color = mix(color, bushCol, B.cov);
  }

  if (uDebug == 0) {
    color = aces(color * 1.06);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }

  fragColor = vec4(outCol, 1.0);
}
