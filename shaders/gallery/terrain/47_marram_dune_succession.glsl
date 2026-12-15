#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-47-marram-dune-succession
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// 2D grid traversal follows Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing" (1987).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Coastal foredune succession transect: intertidal North Sea surf and beach wrack -> pioneer
// marram tussocks (Ammophila arenaria) with windward deflation scour hollows and streamlined
// leeward sand-capture shadow tails -> active marram foredune crest -> stabilized grey hind-dunes.
// World-space deterministic spatial-cell instancing on an obliquely rotated multi-tuft lattice
// (eliminating Cartesian grid rows) transitions smoothly from explicit ray-intersected 3D arched
// grass blades near the camera to a coverage-preserving spiky directional aggregate proxy at
// distance (extended near-field explicit blade range & finer march in uReference).
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless coastal wind & swash loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = hero low-tide transect; > 0.5 = higher swash surge & wind gust
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up macro on pioneer marram & sand capture
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain march + extended explicit-blade near representation
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 620.0;
const float HAZE  = 325.0;
const float CELL  = 2.52; // obliquely rotated multi-tuft colony cell (m); eliminates grid rows
const vec2  WIND_DIR  = vec2(0.866, -0.500); // prevailing onshore wind blowing inland (+X) & obliquely north (-Z)
const vec2  WIND_PERP = vec2(0.500, 0.866);

// Oblique ~27 deg lattice rotation (orthogonal matrix: inverse = transpose) so placement never forms X/Z rows
const mat2 ROT_GRID     = mat2(0.8910, 0.4540, -0.4540, 0.8910);
const mat2 ROT_GRID_INV = mat2(0.8910, -0.4540, 0.4540, 0.8910);

// Built-in camera presets (Y offsets added to local terrain elevation)
const vec3 EYE     = vec3(7.92, 1.34, 28.74);
const vec3 LOOK    = vec3(-2., -5.1, -24.0);
const vec3 CLOSE   = vec3(7.04, 1.12, 28.58);
const vec3 CLOOK   = vec3(8.38, .365, 26.32);
const vec3 REVERSE = vec3(25.0, 5.4, -14.0);
const vec3 RLOOK   = vec3(4.5, 1.2, 24.0);

const vec3 SUN_HERO = vec3(-0.86, 0.249, -0.44);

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
float fb2(vec2 p) {
  return 0.67 * vnoise(p) + 0.33 * vnoise(R2 * p * 2.07 + vec2(11.3, -5.1));
}
float fb3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(R2 * p * 2.04 + vec2(13.7, -6.2))
       + 0.15 * vnoise(p * 4.17 - vec2(4.9, 8.3));
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

// Sinuous coastline contour: returns world X of mean swash line for world Z = z
float shoreX(float z) {
  // Curves gently inland in the distance and sweeps out to a distant coastal headland on the far bay
  float curve = -47.*exp(-sq((z+242.)/56.)) + 13.*sin(z*.017)*band(60.,145.,abs(z));
  float bayHead = -11.*band(140.,250.,-z);
  return -6.0 + 3.1 * sin(z * 0.036 + 0.3) + 1.4 * cos(z * 0.082 - 0.8) + curve + bayHead;
}

float coastDist(vec2 p) {
  return p.x - shoreX(p.y);
}

// A founder can spread up to two daughter crowns inside a shared cell.
struct Tussock {
  vec2  rootXZ;
  float radius;
  float height;
  float vigor;    // 0 = absent
  float age;      // 0 = pioneer tuft, 0.5 = vigorous foredune, 1 = old stabilized grey-dune clump
  float seed;
};

Tussock getTussockSub(vec2 cellId, int subIdx) {
  Tussock T;
  T.vigor = 0.0; T.radius = 0.0; T.height = 0.0; T.age = 0.0; T.seed = 0.0; T.rootXZ = vec2(0.0);

  vec3 h = hash32(cellId + vec2(19.3 + 47.1 * float(subIdx), -7.1 - 29.3 * float(subIdx)));
  // Founders use the interior forty percent.
  vec2 uvCell = 0.30 + 0.40 * h.xy;
  if (subIdx > 0) {
    // Keep satellite tuft offset naturally from primary clump inside same safe interior
    vec2 h0 = 0.30 + 0.40 * hash32(cellId + vec2(19.3, -7.1)).xy;
    float run=fb2(cellId*.35+4.);
    float inland=band(11.,19.,coastDist(ROT_GRID_INV*((cellId+h0)*CELL)));
    float angle=mix(TAU*h.y,4.7*run+1.9*(h.y-.5)+3.14*float(subIdx),inland);
    uvCell=clamp(h0+mix(.12+.27*h.x,.095+.326*h.x*h.x,inland)*vec2(cos(angle),sin(angle)),.18,.82);
  }
  vec2 gridPos = (cellId + uvCell) * CELL;
  T.rootXZ = ROT_GRID_INV * gridPos;
  T.seed = h.z;

  float s = coastDist(T.rootXZ);
  if (s < 4.2) return T;

  // Patchy natural colonization colonies + open wind-scoured blowout corridors
  float colony  = fb2(T.rootXZ * 0.072 + vec2(4.2, -1.9));
  float clPatch = fb2(T.rootXZ * 0.16 + vec2(-6.3, 9.1));
  float blowout = band(0.56, 0.78, fb2(T.rootXZ * 0.044 + vec2(-9.1, 6.4))) * band(11.0, 23.0, s) * (1.0 - band(26.0, 38.0, s));

  float pioneerBand = band(4.3, 8.6, s);
  float crestBoost  = band(10.0, 17.5, s) * (1.0 - 0.30 * band(28.0, 46.0, s));
  float density = pioneerBand * (0.44 + 1.05 * crestBoost + 0.32 * (colony - 0.35) + 0.18 * (clPatch - 0.5)) * (1.0 - 0.76 * blowout);
  vec2 cut=T.rootXZ-vec2(10.,18.);
  float channel=cut.y+.51*cut.x+1.15*sin(.32*cut.x);
  float stripped=exp(-sq(channel/2.35)-sq(cut.x/8.))*band(6.,12.,s);
  float group=band(.27,.66,colony*.58+clPatch*.42);
  density *= mix(.31,1.65,group)+.38*band(12.,15.,s);
  if(subIdx>0)density*=mix(.31,1.,crestBoost)*(.94-.08*float(subIdx))*(.4+group);
  if(subIdx>=2 && s<8.2)return T; // pioneers are isolated; foredunes coalesce into multi-tuft colonies!

  // Maintain a stand on the shoulder of the middle ridge
  if (subIdx == 0 && length(T.rootXZ - vec2(8.8, 13.6)) < 2.6) density = max(density, 0.94);
  if (subIdx == 1 && length(T.rootXZ - vec2(9.4, 14.5)) < 2.6) density = max(density, 0.85);

  float occHash = hash12(cellId * (1.37 + 0.51 * float(subIdx)) + vec2(51.2, 23.7));
  density*=1.-.68*stripped;
  density*=1.+.35*band(12.,16.,s)*group;
  if (occHash > density) return T;

  T.vigor = sat(0.28 + 0.72 * hash12(cellId + vec2(3.7 + 13.0 * float(subIdx), 91.4)));
  T.age   = sat((s - 5.0) / 30.0 + 0.24 * (colony - 0.5));
  float sizeVar = mix(0.52, 1.14, hash12(cellId * 1.93 + vec2(-17.4 + 21.0 * float(subIdx), 41.2)));
  float subMul = subIdx>0 ? .44+.5*h.y : 1.;
  float sizeScale = mix(0.62, 1.04, band(4.8, 15.0, s)) * mix(1.0, 0.84, band(28.0, 48.0, s)) * sizeVar * subMul;

  T.radius = clamp((0.34 + 0.36 * T.vigor) * sizeScale, 0.22, 0.74);
  T.height = (0.40 + 0.62 * T.vigor) * mix(0.70, 1.15, band(5.0, 16.0, s)) * mix(1.0, 0.78, band(29.0, 52.0, s)) * mix(0.76, 1.12, sizeVar * 0.85) * mix(1.0, 0.82, min(1.,float(subIdx)));
  float damage=band(.46,.75,fb2(T.rootXZ*.38+3.7));
  T.height*=mix(.68,1.13,subMul)*(1.-.38*damage);
  T.radius*=1.-.22*damage;
  T.height*=1.-.31*stripped;
  T.radius*=1.-.32*stripped;
  T.radius*=1.+.26*crestBoost*group;
  T.height*=1.+.16*crestBoost*group;
  return T;
}

// Aeolian sand-capture (streamlined whaleback leeward nebkha shadow tail) and windward scour hollow.
// Returns vec3(heightDelta, signedTransport, rootContactAO)
vec3 clumpSandTransport(vec2 p) {
  float s = coastDist(p);
  if (s < 1.8 || s > 42.0) return vec3(0.0, 0.0, 0.0);

  vec2 pRot = ROT_GRID * p;
  vec2 baseCell = floor(pRot / CELL);
  float dH = 0.0;
  float sig = 0.0;
  float rootAO = 0.0;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 cid = baseCell + vec2(float(i), float(j));
      // Newly spread shoots share the older two crowns’ sand catchment.
      for (int sub = 0; sub < 2; sub++) {
        Tussock T = getTussockSub(cid, sub);
        if (T.vigor <= 0.001) continue;

        vec2 rel = p - T.rootXZ;
        float d2 = dot(rel, rel);
        if (d2 > 10.5) continue;

        float along  = dot(rel, WIND_DIR);
        if(abs(dot(rel,WIND_PERP))>3.8*max(T.radius,.26)) continue;
        float crossW = dot(rel, WIND_PERP);
        float r = max(T.radius, 0.26);

        // Soft basal contact shadow under emerging grass stems for grounded terrain contact
        rootAO = max(rootAO, exp(-d2 / (0.68 * r * r + 0.025)) * (0.48 + 0.32 * T.vigor));

        // 1. Broad, gently sloped basal sand cushion (flattened nebkha pedestal — never a sharp cone!)
        float core = exp(-sq(along / (1.35 * r)) - sq(crossW / (1.15 * r)));

        // 2. Elongated streamlined leeward shadow-dune tail tapering smoothly downwind along WIND_DIR
        float tailLen = r * (3.6 + 1.4 * T.vigor);
        float uLee = sat((along + 0.25 * r) / tailLen);
        float tailWidth = r * mix(1.02, 0.16, pow(uLee, 0.85));
        float leeMask = band(-0.35 * r, 0.30 * r, along) * sq(1.0 - uLee);
        float tailRidge = exp(-sq(crossW / max(tailWidth, 0.12))) * leeMask;
        // Crisp aeolian leeward crest spine
        float spine = exp(-abs(crossW) / (0.48 * tailWidth + 0.06)) * leeMask * 0.24;

        // 3. Windward horseshoe deflation scour crescent eroded ahead of clump base
        float uWind = along + 1.05 * r;
        float scour = exp(-sq(uWind / (0.68 * r)) - sq(crossW / (1.10 * r)))
                    * (1.0 - band(-0.15 * r, 0.32 * r, along));

        float mobile = band(3.8, 7.2, s) * (1.0 - 0.68 * band(23.0, 38.0, s));
        float gain = (0.077 + 0.116 * T.vigor) * mobile;

        dH  += gain * (0.64 * core + 0.92 * tailRidge + spine - 0.56 * scour);
        sig += (0.90 * tailRidge + 0.42 * core - 1.22 * scour) * mobile;
      }
    }
  }
  return vec3(.48*tanh(dH/.48), clamp(sig, -1.0, 1.0), sat(rootAO));
}

float macroHeight(vec2 p) {
  float s = coastDist(p);

  float beachSlope = mix(0.068, 0.042, band(-12.0, 5.0, s)) * s + 0.10;
  float berm = 0.22 * band(1.0, 4.4, s) * (1.0 - band(6.2, 11.5, s))
             * (0.75 + 0.25 * sin(p.y * 0.18 + 2.4 * fb2(p * 0.08)));

  float embryo = band(3.4, 12.5, s) * (1.0 - band(19.0, 30.0, s))
               * (0.45 + 0.90 * fb3(p * 0.092 + vec2(2.1, -3.4)));

  float ridgeBell = exp(-sq((s - 21.5 + 2.3*sin(p.y*.14)+2.*(fb2(p*.11)-.5)) / 8.8));
  float blowoutCut = band(0.56, 0.82, fb2(p * 0.042 + vec2(-9.1, 6.4)));
  float foredune = ridgeBell * (4.3 + 3.4 * fb3(p * 0.032 + vec2(7.3, 1.8))) * (1.0 - 0.48 * blowoutCut);

  float hindMask = band(21.0, 36.0, s);
  float hindDunes = hindMask * (3.6 + 5.6 * fb3(p * 0.022 + vec2(-4.2, 11.0))
                  + 2.4 * ridge2(p * 0.036 + vec2(3.5, -7.2)));

  // Distant coastal headland & rolling dune cape sweeping around the far bay on the horizon
  float distHeadland = band(105.0, 234.0, length(p - vec2(22.0, -45.0)))
                     * band(-1.0, 52.0, s)
                     * (27.0 * sq(fb3(p * 0.0068 + vec2(1.4, -2.8))) + 8.5 * ridge2(p * 0.011));

  float h = max(-1.8, beachSlope) + berm + embryo + foredune + hindDunes + distHeadland;
  h += (0.57*band(2.,8.,s)+band(10.,16.,s)*1.22) * fb3(p * 0.22)+.22*(fb2(p*1.27)-.5)*band(9.,16.,s) * band(2.0, 8.5, s);
  vec2 hollow=p-vec2(10.,18.);
  float side=hollow.y+.51*hollow.x+1.15*sin(.32*hollow.x)+1.1*(fb2(p*.23)-.5);
  float fetch=exp(-sq(hollow.x/8.))*band(5.,14.,s);
  h+=fetch*(1.04*exp(-sq((side+6.)/4.9))-1.52*exp(-sq(side/4.4)));
  return h;
}

float height(vec2 p) {
  return macroHeight(p) + clumpSandTransport(p).x;
}

float wrackMask(vec2 p) {
  float s = coastDist(p);
  float center = 2.55 + 0.90 * sin(p.y * 0.21 + 1.8 * fb2(p * 0.11))
               + 0.45 * (fb2(p * 0.35 + vec2(1.7, 5.2)) - 0.5);
  float bandEnv = exp(-sq((s - center) / 0.98));
  float upper = 0.44 * exp(-sq((s - (center + 2.05)) / 0.56));
  float clump = band(0.30, 0.72, fb3(p * vec2(1.4, 0.55) + vec2(3.1, -2.4)));
  float strands = band(0.40, 0.75, ridge2(p * vec2(3.8, 1.35) + vec2(0.0, 1.5 * fb2(p * 0.8))));
  return sat((bandEnv + upper) * (0.44 * clump + 0.80 * strands));
}

float windWave(vec2 p, float phase, float gustBoost) {
  float wave1 = sin(TAU * phase - dot(p, WIND_DIR) * 0.52 + 0.8 * sin(p.y * 0.07));
  float wave2 = 0.45 * sin(2.0 * TAU * phase - dot(p, WIND_DIR) * 0.48 + 1.7);
  float steady = 0.47 + 0.18 * gustBoost;
  return steady + (0.38 + 0.14 * gustBoost) * (0.68 * wave1 + 0.32 * wave2);
}

float seaLevel(vec2 p, float phase, float openAmt) {
  float s = coastDist(p);
  float swash = 0.068 * sin(TAU * phase - s * 0.85 + 0.5 * sin(p.y * 0.18))
              + 0.026 * sin(2.0 * TAU * phase - s * 1.9 - p.y * 0.25);
  float swell = 0.075 * sin(TAU * phase - s * 0.32 + 0.3 * fb2(p * 0.12)) * band(1.,14.,-s);
  // Damp distant wave displacement smoothly so the far sea horizon is razor-clean with zero speckles
  float farDamp = 1.0 - band(70.0, 234.0, length(p - vec2(0.0, 25.0)));
  return 0.06 + 0.16 * openAmt + (swash + swell) * band(-1.8,1.5,-s) * farDamp;
}

vec3 sky(vec3 v, vec3 sun, float neutralMix, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.015, 0.146, 0.342);
  vec3 horizon = mix(vec3(0.68, 0.76, 0.82), vec3(0.92, 0.78, 0.58), pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y*1.85), 0.44));
  c += vec3(0.24, 0.16, 0.08) * pow(s, 5.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.115);
  q = R2 * q * vec2(1.1, .91) + vec2(13.7, -17.4);
  q += .29*vec2(fb3(q*2.),fb3(q*2.+4.));
  // Two overlapping three-second advection intervals preserve the cloud bank.
  vec2 flow=(R2*WIND_DIR)*.47;
  float w=band(.0,1.,phase);
  // Advect the detail over two overlapping intervals with a smooth loop boundary.
  float wisps=mix(fb3(q*11.-phase*flow),fb3(q*11.+(1.-phase)*flow),w);
  float cl1 = 0.54 * fb3(q * 0.62)+.08*wisps + 0.26 * fb3(q * 1.95 + vec2(4.1, -2.3)) + 0.12 * vnoise(q * 6.8);
  float clL = 0.62 * fb3((q + sun.xz * 0.13) * 0.62) + 0.26 * fb3((q + sun.xz * 0.13) * 1.95 + vec2(4.1, -2.3));
  float billow=fb3(q*4.4+wisps*.6);
  cl1+=.21*(billow-.47)+.09*(mix(fb3(q*23.-phase*flow*2.),fb3(q*23.+(1.-phase)*flow*2.),w)-.5);
  float vapor = band(.45,.595, cl1+.046-.29*y) * band(0.008, 0.087, y);
  float lit = sat(0.28 + 2.35 * (cl1 - clL) + 0.32 * pow(s, 2.0));
  vec3 cShadow = vec3(0.134, 0.201, 0.278);
  vec3 cLight  = vec3(1.22, 1.12, 0.95);
  c = mix(c, mix(cShadow, cLight, lit), vapor * 0.96);

  if (neutralMix < 0.5) {
    c += vec3(0.58, 0.38, 0.18) * pow(s, 24.0) + vec3(2.8, 2.3, 1.7) * band(0.9995, 0.99994, s);
  } else {
    c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)) * 0.92);
  }
  return c;
}

void terrainMaterial(vec3 p, inout vec3 N, float px, float seaY,
                     out vec3 albedo, out float roughness, out float foamMask, out float contactAO) {
  vec2 q = p.xz;
  float s = coastDist(q);
  float wBand = wrackMask(q);
  vec3 transp = clumpSandTransport(q);
  contactAO = 1.0 - 0.85 * transp.z;

  float alongW = dot(q, WIND_DIR);
  float acrossW = dot(q, WIND_PERP);
  float rippleWarp = 7.8 * fb3(q * 0.7) + 2.9 * sin(acrossW * 1.7)+7.*transp.y+4.*fb2(q*1.4);
  float ripplePhase=32.*alongW+rippleWarp;
  float tongue=fb2(vec2(1.8*alongW,.8*acrossW)+vec2(.2,4.));
  ripplePhase+=3.6*tongue+1.2*sin(13.*alongW+4.*acrossW);
  float dryMask = band(1.8, 5.2, s) * (1.0 - band(24.0, 38.0, s));
  float duneFlow=fb2(q*.88+vec2(17.,3.));
  dryMask*=.33+.67*band(.33,.63,duneFlow);
  ripplePhase+=6.*fb2(vec2(acrossW*1.31,alongW*.73));
  float nyqRipple = 1.0 - band(0.012, 0.064, px);
  dryMask*=band(.32,.61,fb2(q*.74))*(1.-transp.z);
  float ripple = sin(ripplePhase) * dryMask * nyqRipple;
  float rippleDeriv = cos(ripplePhase) * dryMask * nyqRipple;

  float microFade = 1.0 - band(0.029, 0.14, px);
  // Multi-scale Nyquist-filtered quartz sand grain micro-texture & mineral sorting
  // Clearly separates loose crystalline mineral sand grains from fibrous matte marram grass!
  float grainFade = 1.0 - band(0.004, 0.017, px);
  float sorting=fb2(vec2(13.*alongW,4.*acrossW)+2.7*fb2(q*2.));
  float fines=(vnoise(q*205.+vec2(31.,7.))-.5)*(1.-band(.002,.0055,px));
  float grainA = vnoise(q * 38.0 + vec2(4.1, -2.7));
  float grainB = vnoise(q * 88.0 + vec2(-9.3, 6.4));
  float grainSpec = grainA * 0.55 + grainB * 0.45;
  // Dark heavy-mineral / tiny broken shell grains concentrate subtly in ripple troughs
  float troughMask = sat(-ripple * 0.5 + 0.5);
  float darkFleck = band(0.70, 0.88, grainB) * (0.45 + 0.55 * troughMask) * grainFade * dryMask;
  float quartzFleck = band(0.74, 0.91, grainA) * grainFade * dryMask;

  vec2 ripGrad = WIND_DIR * (-.107 * rippleDeriv*(1.+.6*sin(ripplePhase)));
  float g1 = vnoise(q * 7.2) - 0.5;
  float g2 = vnoise(q * 7.2 + vec2(3.1, -1.7)) - 0.5;
  float grX = (vnoise(q * 88.0 + vec2(-8.9, 6.4)) - grainB) * grainFade;
  float grZ = (vnoise(q * 88.0 + vec2(-9.3, 6.8)) - grainB) * grainFade;
  N = normalize(N + vec3(ripGrad.x + 0.052 * g1 * microFade + 0.121 * grX, 0.0,
                         ripGrad.y + 0.052 * g2 * microFade + 0.121 * grZ));

  float wetHeight = p.y - seaY;
  float wet = (1.0 - band(0.0, 0.44, wetHeight)) * (1.0 - band(2.8, 5.5, s));

  float sandVar = fb3(q * 0.18 + vec2(1.2, -3.4));
  vec3 wetSandCol = mix(vec3(0.14, 0.125, 0.102), vec3(0.23, 0.20, 0.158), sandVar);
  // Warm golden-ivory quartz dune sand with crisp grain variation & mineral sorting
  vec3 drySandCol = mix(vec3(0.395, 0.266, 0.143), vec3(0.76, 0.66, 0.49), 0.40 + 0.44 * sandVar + 0.16 * sat(transp.y));
  drySandCol = mix(drySandCol, vec3(0.36, 0.30, 0.21), sat(-transp.y) * 0.50);
  drySandCol = mix(drySandCol, vec3(0.32, 0.27, 0.20), darkFleck * 0.48);
  drySandCol = mix(drySandCol, vec3(0.86, 0.80, 0.66), quartzFleck * 0.22);
  // Subtle dry straw litter collar right around marram root crown
  drySandCol = mix(drySandCol, vec3(0.38, 0.31, 0.19), transp.z * 0.92);
  drySandCol *= (1.0 + 0.012 * ripple) * (1.+.42*fines+.075*(grainSpec-.5)*grainFade+.08*(sorting-.5)*microFade);

  vec3 baseSand = mix(drySandCol, wetSandCol, wet);

  // Beach wrack line: dark kelp ribbons, driftwood sticks, scattered cockle shells
  float wrackTex = fb3(q * 3.8 + vec2(5.2, -1.4));
  vec3 kelpCol = mix(vec3(0.042, 0.036, 0.020), vec3(0.14, 0.10, 0.044), wrackTex);
  float shellSpeck = band(0.83, 0.93, vnoise(q * 16.5 + vec2(2.3, 8.1))) * (1.0 - band(0.03, 0.16, px));
  float driftTwig  = band(0.75, 0.88, ridge2(q * vec2(5.5, 2.2) + vec2(4.0, -3.0))) * (1.0 - band(0.04, 0.20, px));
  vec3 wrackCol = mix(kelpCol, vec3(0.46, 0.41, 0.34), driftTwig * 0.65);
  wrackCol = mix(wrackCol, vec3(0.76, 0.72, 0.64), shellSpeck * 0.85);
  if (wBand > 0.02) {
    float bump = (wrackTex - 0.5) * wBand * 0.44 * microFade;
    N = normalize(N + vec3(bump, 0.0, (vnoise(q * 8.2) - 0.5) * wBand * 0.40 * microFade));
  }
  vec3 col = mix(baseSand, wrackCol, wBand * 0.94);

  // Stabilized grey / fixed dune back crust & dune-heath vegetation
  float stabZone = band(22.0, 34.0, s);
  float mossPatch = fb3(q * 0.22 + vec2(-3.1, 4.7));
  float marramMat = fb3(q * 0.75 + vec2(7.4, -2.1));
  vec3 greyLichen = mix(vec3(0.24, 0.26, 0.22), vec3(0.38, 0.39, 0.32), mossPatch);
  vec3 oliveHeath = mix(vec3(0.09, 0.14, 0.075), vec3(0.21, 0.23, 0.12), marramMat);
  vec3 redFescue  = mix(vec3(0.24, 0.17, 0.095), vec3(0.36, 0.27, 0.15), mossPatch);
  vec3 fixedCover = mix(greyLichen, oliveHeath, band(0.32, 0.70, mossPatch));
  fixedCover = mix(fixedCover, redFescue, band(0.50, 0.80, fb2(q * 0.11 + vec2(2.0, -5.0))) * 0.55);

  float coverFrac = stabZone * band(0.46, 0.84, N.y) * band(0.18, 0.58, mossPatch + 0.34 * stabZone);
  float foreduneFarCover = band(10., 14., s+2.*transp.z) * (1.0 - stabZone) * band(0.23, 0.53, fb2(q * 0.18 + vec2(4.2, -1.9))+.29*(marramMat-.5)+.23*transp.z)
                         * band(0.63, 0.87, N.y) * 0.96;
  vec3 farMarramTint = mix(vec3(0.16, 0.21, 0.12), vec3(0.38, 0.34, 0.19), marramMat);
  col = mix(col, farMarramTint, foreduneFarCover*(.64+.36*fb2(q*12.)));
  col = mix(col, fixedCover, coverFrac * 0.92);

  foamMask = exp(-sq((wetHeight - 0.015) / 0.048)) * band(-1.2,.8,-s) * band(0.25, 0.75, fb3(q * 1.8));
  col = mix(col, vec3(0.84, 0.86, 0.88), foamMask * 0.60);

  albedo = col;
  roughness = mix(0.85, 0.16, wet * (1.0 - 0.65 * wBand));
  roughness = mix(roughness, 0.94, coverFrac);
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

// Project short curved leaf sections onto the plane perpendicular to the ray.
// Integrate subpixel blade area and weight front leaves preferentially.
vec3 observer;
float shadowFootprint=0.;
float coverage;
bool casting=false;
bool intersectExplicitBlades(vec3 ro, vec3 rd, vec3 rootPos,Tussock T,float wind,float tNear,float tFar,bool refMode,out float bestT,out vec3 bestN,out vec3 bestCol,out float bestOcc){
 vec3 sum=vec3(0), ns=vec3(0);
 float weight=0.,os=0.,ts=0.,density=0.;
 float dist=length(rootPos-ro);
 float range=length(rootPos-observer);
 float px=casting?.006+dist*.008+shadowFootprint*1.2:max(.0004,1.37*dist/uResolution.y);
 int count=range<5.?238:range<11.?130:range<23.?85:46;
 int steps=casting?6:dist<5.?13:dist<11.?7:4;
 for(int j=0;j<238;j++){
  if(j>=count)break;
  vec3 k=hash32(vec2(float(j)+.31,T.seed*319.));
  vec3 m=hash32(k.xy*87.3);
  float sector=T.seed*TAU;
  float angle=k.x*TAU+.52*sin(TAU*k.x-sector)+.26*sin(3.*TAU*k.x+sector);
  float torn=smoothstep(.36,.98,cos(angle+sector))*(.33+.67*m.x);
  vec2 radial=vec2(cos(angle),sin(angle));
  bool spike=float(j)<(12.*T.seed*T.seed) && T.vigor>.52;
  bool spent=!spike && m.z>.75-.13*torn;
  float spread=spike?.19:mix(k.y,sqrt(k.y),T.seed);
  float skirt=spike?0.:band(.61,.96,spread);
  float h=T.height*mix(1.,.48,band(.76,.95,m.z)*band(.3,.88,T.seed))*(spike?1.07+.19*m.x:.51+.55*k.z);
  if(spent){spread=1.;skirt=1.;h=T.height*(.09+.37*k.y);}
  h*=1.-.47*torn;
  vec2 base=radial*T.radius*(spent?.53:.57*m.z);
  vec3 a=rootPos+vec3(base.x,-.38,base.y)-ro;
  vec2 reach=radial*T.radius*(.16+.74*spread-.45*skirt)+WIND_DIR*h*wind*(.59+.48*m.y);
  vec3 b=vec3(radial.x*T.radius*(.11+.72*skirt),h*(1.04+spread*.68)+.59,radial.y*T.radius*(.11+.72*skirt));
  if(spent)b.xz*=1.55;
  b.xz+=vec2(-radial.y,radial.x)*T.radius*(m.y-.5)*.92;
  if(spent)reach-=WIND_DIR*.22*T.radius;
  vec3 c=vec3(reach.x,-.21-h*(1.38*spread+.29*skirt+.13+wind*.17),reach.y);
  if(spent)c.y-=.046+.15*m.x;
  // Keep the full arch inside the traversal cell including gust extremes.
  vec2 uv=fract(ROT_GRID*T.rootXZ/CELL);
  vec2 lim=CELL*min(uv,1.-uv)-.033;
  vec2 span;
  vec2 bend=WIND_DIR*h*(.59+.48*m.y);
  vec2 calm=base+b.xz+radial*T.radius*(.16+.74*spread-.45*skirt);
  span=max(abs(ROT_GRID*base),max(abs(ROT_GRID*(base+.5*b.xz)),max(abs(ROT_GRID*calm),abs(ROT_GRID*(calm+1.16*bend)))));
  vec2 scale=lim/max(span,vec2(.001));
  float fit=clamp(min(scale.x,scale.y),.1,1.);
  a.xz+=(fit-1.)*base;
  b.xz*=fit;c.xz*=fit;
  // Reject rays outside the quadratic control hull in ray-normal space.
  vec3 p0=a-rd*dot(rd,a),p1=b-rd*dot(rd,b),p2=c-rd*dot(rd,c);
  vec3 end=p0+p1+p2,ctrl=p0+.5*p1;
  vec3 lower=min(p0,min(ctrl,end)),upper=max(p0,max(ctrl,end));
  float pad=.011*(238./float(count))+.5*px;
  if(any(greaterThan(lower,vec3(pad)))||any(lessThan(upper,vec3(-pad))))continue;
  vec3 from=a;
  float alpha=0.,dep=0.,f=0.;
  vec3 tangent=vec3(0,1,0);
  for(int i=1;i<=13;i++){
   if(i>steps)break;
   float u=float(i)/float(steps);
   vec3 to=a+u*(b+u*c),seg=to-from;
   vec3 proj=seg-dot(rd,seg)*rd;
   float q=sat(-dot(from,proj)/max(dot(proj,proj),1.e-10));
   vec3 pt=from+q*seg;
   float t=dot(rd,pt);
   float v=u+(q-1.)/float(steps);
   float w=spike?.00135+(.005+.00095*sin(v*156.+k.z*9.))*band(.8,.86,v)*(1.-band(.95,1.,v)):(.0018+.0027*m.x)*(1.-.95*v*v);
   w*=pow(238./float(count),.76);
   float d=length(pt-rd*t);
   float cov=sat(.5+(w-d)/px)*min(1.,2.*w/px);
   if(cov>alpha && t>.01 && t<tFar){alpha=cov;dep=t;f=v;tangent=b+2.*v*c;}
   from=to;
  }
  if(alpha<=0.)continue;
  if(casting){
    density+=alpha;
    if(density>4.)break;
    continue;
  }
  float wt=alpha*exp(9.*(dist-dep));
  vec3 crossBlade=vec3(-radial.y,0,radial.x);
  float twist=.9*sin(5.*f+TAU*m.x);
  vec3 n=normalize(cross(tangent,crossBlade)+twist*crossBlade*length(tangent));
  n=faceforward(n,rd,n);
  float dry=spike?band(.78,.83,f):band(.52,.95,spread*.53+m.y*.43+T.age*.17+.17*f+.1*skirt);
  if(spent)dry=1.;
  vec3 leaf=mix(vec3(.025,.124,.064),vec3(.244,.416,.122),m.x);
  leaf=mix(leaf,vec3(.48,.354,.174)*(1.+.38*m.x),dry);
  if(spike)leaf*=1.-.15*sin(157.*f+19.*k.x)*band(.8,.86,f);
  else leaf*=.90+.16*sin(14.*f+9.*k.x);
  sum+=wt*leaf*(.45+.62*f);
  ns+=wt*n;os+=wt*(.12+.87*f);ts+=wt*dep;weight+=wt;density+=alpha;
 }
 coverage=1.-exp(-1.49*density);
 bestT=ts/max(weight,1.e-9);bestN=normalize(ns+vec3(0,1.e-9,0));
 bestCol=sum/max(weight,1.e-9);bestOcc=os/max(weight,1.e-9);
 return density>0.;
}

// Coverage-preserving spiky splayed-fountain aggregate proxy calibrated to match explicit blades
bool intersectCoverageProxy(vec3 ro, vec3 rd, vec3 rootPos, Tussock T, float wind, float tNear, float tFar,
                            out float proxyT, out vec3 proxyN, out vec3 proxyCol, out float proxyOcc, out float proxyCov) {
  proxyCov = 0.0;
  proxyT = tFar;
  proxyN = vec3(0.0, 1.0, 0.0);
  proxyCol = vec3(0.24, 0.26, 0.14);
  proxyOcc = 0.56;

  float spanT = tFar - tNear;
  if (spanT <= 0.005) return false;

  const int NS = 7;
  float ds = spanT / float(NS);
  float trans = 1.0;
  float wSum = 0.0, tAcc = 0.0, oAcc = 0.0;
  vec3 nAcc = vec3(0.0), cAcc = vec3(0.0);

  for (int k = 0; k < NS; k++) {
    float tk = tNear + (float(k) + 0.45) * ds;
    vec3 p = ro + rd * tk;
    vec3 rel = p - rootPos;
    float hFrac = rel.y / max(T.height, 0.1);
    if (hFrac < -0.02 || hFrac > 1.04) continue;

    // Per-tussock asymmetrical splayed-fountain silhouette matching explicit archetype diversity
    float leanMag = 0.24 + 0.36 * hash12(T.rootXZ * 0.73 + vec2(T.seed * 19.0, 5.3));
    vec2 xz = rel.xz - WIND_DIR * ((wind * 0.34 + leanMag * 0.32) * T.height * sq(sat(hFrac)));
    float rHoriz = length(xz) / max(T.radius, 0.1);
    float ang = atan(xz.y, xz.x + 1e-5);

    float flareR = mix(0.26, 1.02, pow(sat(hFrac * 1.25), 0.55));
    float rawRays = 0.46 * (0.5 + 0.5 * sin(ang * (10.0 + 5.0 * T.seed) + T.seed * TAU + 2.6 * hFrac))
                  + 0.36 * (0.5 + 0.5 * cos(ang * 17.0 - T.seed * 19.0 - 3.2 * hFrac))
                  + 0.18 * vnoise(vec2(ang * 7.5 + T.seed * 13.0, hFrac * 10.0));
    float asymLobe = 0.72 + 0.38 * cos(ang - T.seed * TAU);
    float rays = pow(sat(rawRays), 1.50);
    float topTaper = 1.0 - 0.80 * sq(max(0.0, hFrac - 0.42) / 0.58);
    float maxR = flareR * asymLobe * (0.50 + 0.70 * rays) * max(0.05, topTaper);
    float hollowCore = band(0.14, 0.46, rHoriz) + (1.0 - band(0.28, 0.62, hFrac));

    float shell = (maxR - rHoriz) * sat(hollowCore) * (0.26 + 1.38 * rays);
    if (shell <= 0.03) continue;

    float sigma = (4.0 + 2.2 * T.vigor) * shell / max(T.radius, 0.28);
    float dAlpha = 1.0 - exp(-sigma * ds);
    float w = trans * dAlpha;

    vec2 radDir = xz / (length(xz) + 1e-4);
    vec3 outN = normalize(vec3(radDir.x * 0.72, 0.44 + 0.48 * (1.0 - hFrac), radDir.y * 0.72)
              + 0.62 * vec3(vnoise(p.xz * 16.0) - 0.5, 0.18 * (rays - 0.5), vnoise(p.xz * 16.0 + 7.1) - 0.5));

    // Matched cool glaucous-green interior + warm golden-straw tips clearly separated from quartz sand
    float tipFrac = sat(0.45 * rHoriz + 0.55 * hFrac);
    vec3 innerGreen = mix(vec3(0.055, 0.135, 0.068), vec3(0.125, 0.215, 0.115), rays);
    vec3 outerStraw = mix(vec3(0.34, 0.29, 0.14), vec3(0.52, 0.43, 0.21), sat(0.28 + 0.42 * T.age + 0.34 * rays));
    vec3 col = mix(innerGreen, outerStraw, band(0.32, 0.86, tipFrac));
    col *= (0.46 + 0.54 * band(0.0, 0.48, hFrac));

    tAcc += w * tk; nAcc += w * outN; cAcc += w * col; oAcc += w * sat(0.18 + 0.82 * tipFrac);
    wSum += w;
    trans *= (1.0 - dAlpha);
    if (trans < 0.05) break;
  }

  proxyCov = sat(1.0 - trans);
  if (proxyCov < 0.20 || wSum <= 1e-4) return false;

  proxyT = tAcc / wSum; proxyN = normalize(nAcc); proxyCol = cAcc / wSum; proxyOcc = oAcc / wSum;
  return true;
}

struct GrassHit {
  bool  hit;
  float t;
  vec3  normal;
  vec3  albedo;
  float occl;
  float lodW;
  float cov;
  float seed;
  vec2  rootXZ;
};

// 2D Amanatides-Woo DDA traversal in obliquely rotated lattice space (evaluates up to 4 clustered sub-tussocks/cell)
GrassHit traceTussocks(vec3 ro, vec3 rd, float maxT, float phase, float gustBoost, bool refMode) {
  GrassHit G;
  G.hit = false; G.t = maxT; G.normal = vec3(0.0, 1.0, 0.0); G.albedo = vec3(0.0);
  G.occl = 1.0; G.lodW = 0.0; G.cov = 0.0; G.seed = 0.0; G.rootXZ = vec2(0.0);

  float tLim = min(maxT, 150.0);
  if (ro.y > 22.0 && rd.y >= 0.0) return G;
  if (tLim <= 0.05) return G;

  float lodNear = refMode ? 50.0 : 22.0;
  float lodFar  = refMode ? 80.0 : 44.0;

  // Transform ray XZ into the obliquely rotated lattice frame for exact DDA stepping
  vec2 roR = ROT_GRID * (ro.xz + rd.xz * 0.05);
  vec2 rdR = ROT_GRID * rd.xz;

  vec2 cell = floor(roR / CELL);
  vec2 stepDir = sign(rdR);
  vec2 invRd = 1.0 / (abs(rdR) + vec2(1e-6));
  vec2 tDelta = CELL * invRd;
  vec2 nextBnd = (cell + step(0.0, rdR)) * CELL;
  vec2 tMax = (nextBnd - roR) / (rdR + vec2(sign(rdR.x + 1e-7) * 1e-6, sign(rdR.y + 1e-7) * 1e-6));
  if (abs(rdR.x) < 1e-5) tMax.x = 1e6;
  if (abs(rdR.y) < 1e-5) tMax.y = 1e6;

  float tCell = 0.05;
  int maxCells = refMode ? 62 : 48;

  for (int stepIdx = 0; stepIdx < 62; stepIdx++) {
    if (stepIdx >= maxCells || tCell >= min(tLim, G.t)) break;

    for (int sub = 0; sub < 3; sub++) {
      Tussock T = getTussockSub(cell, sub);
      if (T.vigor <= 0.001) continue;

      float rootY = height(T.rootXZ);
      float wind = windWave(T.rootXZ, phase, gustBoost)*(1.-.21*T.age);
      vec3 rootPos = vec3(T.rootXZ.x, rootY, T.rootXZ.y);

      vec3 domCenter = rootPos + vec3(WIND_DIR.x * wind * 0.22 * T.height, 0.44 * T.height, WIND_DIR.y * wind * 0.22 * T.height);
      vec3 domRad = vec3(T.radius * 2.13+.12, T.height * 1.38+.105, T.radius * 2.13+.12);

      float e0, e1;
      if (rayEllipsoid(ro, rd, domCenter, domRad, e0, e1)) {
        float tNear = max(0.05, e0);
        float tFar  = min(min(tLim, G.t), e1);
        if (tFar > tNear) {
          float lodW = band(lodNear, lodFar, tNear);

          bool bHit = false;
          float bT = tFar, bO = 0.65;
          vec3 bN = vec3(0.0, 1.0, 0.0), bC = vec3(0.25);
          if (lodW < 0.98) {
            bHit = intersectExplicitBlades(ro, rd, rootPos, T, wind, tNear, tFar, refMode, bT, bN, bC, bO);
          }

          bool pHit = false;
          float pT = tFar, pO = 0.65, pCov = 0.0;
          vec3 pN = vec3(0.0, 1.0, 0.0), pC = vec3(0.25);
          if (lodW > 0.02) {
            pHit = intersectCoverageProxy(ro, rd, rootPos, T, wind, tNear, tFar, pT, pN, pC, pO, pCov);
          }

          if (lodW <= 0.02 && bHit) {
            if(G.hit){
              float behind=G.cov*(1.-coverage);
              float w=behind/max(.0001,behind+coverage);
              bC=mix(bC,G.albedo,w);
              bO=mix(bO,G.occl,w);
              bN=normalize(mix(bN,G.normal,w)+vec3(.00001));
              coverage+=behind;
            }
            G.hit = true; G.t = bT; G.normal = bN; G.albedo = bC; G.occl = bO;
            G.lodW = 0.0; G.cov = coverage; G.seed = T.seed; G.rootXZ = T.rootXZ;
          } else if (lodW >= 0.98 && pHit) {
            if (pT < G.t) {
              G.hit = true; G.t = pT; G.normal = pN; G.albedo = pC; G.occl = pO;
              G.lodW = 1.0; G.cov = pCov; G.seed = T.seed; G.rootXZ = T.rootXZ;
            }
          } else if (bHit || pHit) {
            float useT = (bHit && pHit) ? mix(bT, pT, lodW) : (bHit ? bT : pT);
            float covEff = bHit ? mix(coverage, max(pCov, 0.58), lodW) : pCov * lodW;
            if (covEff > 0.20 && useT < G.t) {
              G.hit = true; G.t = useT;
              G.normal = (bHit && pHit) ? normalize(mix(bN, pN, lodW)) : (bHit ? bN : pN);
              G.albedo = (bHit && pHit) ? mix(bC, pC, lodW) : (bHit ? bC : pC);
              G.occl   = (bHit && pHit) ? mix(bO, pO, lodW) : (bHit ? bO : pO);
              G.lodW = lodW; G.cov = sat(covEff); G.seed = T.seed; G.rootXZ = T.rootXZ;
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
  return G;
}

float tussockShadow(vec3 p, vec3 sun, float phase, float gustBoost) {
  float sh = 1.0;
  vec2 baseCell = floor((ROT_GRID * p.xz) / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 cid = baseCell + vec2(float(i), float(j));
      for (int sub = 0; sub < 3; sub++) {
        Tussock T = getTussockSub(cid, sub);
        if (T.vigor <= 0.001) continue;
        vec2 delta=T.rootXZ-p.xz;
        if(abs(dot(delta,vec2(-sun.z,sun.x)))>T.radius*2.13+.12)continue;
        float rootY = height(T.rootXZ);
        float wind = windWave(T.rootXZ, phase, gustBoost)*(1.-.21*T.age);
        vec3 domC = vec3(T.rootXZ.x + WIND_DIR.x * wind * 0.16 * T.height, rootY + 0.42 * T.height,
                         T.rootXZ.y + WIND_DIR.y * wind * 0.16 * T.height);
        vec3 domR = vec3(T.radius * 2.13+.12, T.height * 1.34+.08, T.radius * 2.13+.12);
        float e0, e1;
        if (rayEllipsoid(p + vec3(0.0, 0.03, 0.0), sun, domC, domR, e0, e1)) {
          float bt,bo;vec3 bn,bc;
          casting=true;
          if(intersectExplicitBlades(p+vec3(0,.003,0),sun,vec3(T.rootXZ.x,rootY,T.rootXZ.y),T,wind,.01,e1,false,bt,bn,bc,bo))
            sh*=1.-.90*coverage;
          casting=false;
        }
      }
    }
  }
  return sat(sh);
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
  observer=eye;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (camSel == 1) ? 0.40 : 0.58;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_HERO);
  if (lightMode == 1)      sun = normalize(vec3(-0.62, 0.56, -0.55));
  else if (lightMode == 2) sun = normalize(vec3(-0.88, 0.14, -0.45));
  else if (lightMode == 3) sun = normalize(vec3(0.28, 0.21, -0.94));
  else if (uLight == 1)    sun = normalize(vec3(-0.34, 0.86, -0.38));

  vec3 sunCol = neutral          ? vec3(1.55)
              : lightMode == 2   ? vec3(2.45, 1.52, 0.84)
              : lightMode == 3   ? vec3(2.25, 1.68, 1.15)
              : uLight == 1      ? vec3(1.86, 1.82, 1.74)
                                 : vec3(2.42, 1.86, 1.27);
  vec3 skyAmb = neutral          ? vec3(0.32)
              : lightMode == 2   ? vec3(0.17, 0.27, 0.44)
                                 : vec3(0.163, 0.263, 0.414);
  vec3 bounceCol = neutral ? vec3(0.18) : vec3(0.24, 0.20, 0.14);

  float t = 0.0, lo = 0.0;
  bool hit = false;
  bool hitSea = false;
  float ceiling = 84.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 680 : 440;
  float stepMul = uReference ? 0.48 : 0.82;
  for (int i = 0; i < 680; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float inland=coastDist(p.xz);
    float hSurf=seaLevel(p.xz,phase,openAmt);
    if(inland>=-4.){
      float base=macroHeight(p.xz);
      float deposit=p.y-base>.85?.48:clumpSandTransport(p.xz).x;
      hSurf=max(hSurf,base+deposit);
    }
    float gap = p.y - hSurf;
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float hitEps = max(0.004, t * 0.0010);
    float minStep = max(0.36 * hitEps, t * 0.0030 * band(70.0, 180.0, t) * band(0.08, 0.30, gap));
    float bound = gap / (0.24 + max(0.0, -v.y) + (uReference ? 2.4 : 1.75) * length(v.xz));
    if(inland< -5.) {
      t+=max(minStep,min(-.34*inland,gap/(max(.001,-v.y)+.25*(1.-band(72.,270.,t)))));
      continue;
    }
    t += max(minStep, min(bound * stepMul, max(0.26, t * 0.036)));
  }

  vec3 color = sky(v, sun, neutral ? 1.0 : 0.0, phase);
  float terrainT = FAR;
  vec3 groundCol = color;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      float hS = max(height(pm.xz), seaLevel(pm.xz, phase, openAmt));
      if (pm.y > hS) lo = m; else t = m;
    }
    terrainT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float hTerr = height(q);
    float hSea  = seaLevel(q, phase, openAmt);
    hitSea = (hSea >= hTerr - 0.002);

    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float e = max(0.013, footprint * 1.6);

    if (hitSea) {
      float s = coastDist(q);
      // Attenuate wave normals smoothly with distance so the far sea horizon is silky-clean (zero speckles)
      float waveFade = 1.0 - band(26.0, 95.0, t);
      vec2 wq = q * 0.65 + vec2(0.0, 0.2 * sin(TAU * phase));
      float w1 = fb3(wq * 1.4 + vec2(0.45 * sin(TAU * phase), 0.35 * cos(TAU * phase)));
      float w2 = fb3(wq * 3.8 - vec2(0.35 * cos(TAU * phase), 0.45 * sin(TAU * phase)));
      float shoreRipple = cos(TAU * phase - s * 1.65 + 1.8 * fb2(q * 0.14)) * band(-16.0, -0.5, s);
      vec3 wN = normalize(vec3(
        (0.097 * (w1 - 0.5) + 0.08 * (w2 - 0.5) + 0.09 * shoreRipple) * waveFade,
        1.0,
        (0.097 * (w2 - 0.5) - 0.035 * (w1 - 0.5)) * waveFade
      ));
      float depth = max(0.0, hSea - hTerr);
      vec3 refl = sky(reflect(v, wN), sun, neutral ? 1.0 : 0.0, phase);
      float fres = 0.03 + 0.32 * pow(max(1.0 - max(dot(wN, -v), 0.0), 1e-6), 4.6);

      vec3 deepSea = vec3(0.009, 0.072, 0.129);
      vec3 shallow = vec3(0.028, 0.194, 0.196);
      vec3 waterBody = mix(shallow, deepSea, band(0.02, 0.85, depth));

      float surfWave = band(0.45, 0.92, sin(TAU * phase - s * 1.15 + 5.3 * fb2(q * 0.19)+.65*fb2(q*1.2)));
      float foam = band(0.48, 0.78, fb3(q * 1.6 + vec2(0.0, 0.3 * sin(TAU * phase))))
                 * (exp(-depth * 4.5) * 0.95 + surfWave * band(1.2,12.,-s)*(1.-band(15.,36.,-s)) * 0.65) * waveFade;

      // Refraction exposes the same wet sand and shell flecks through the swash.
      // A thin film picks up reflection continuously as its thickness increases.
      vec3 transmitted = waterBody * (skyAmb + sunCol * 0.52);
      float film = band(0.0, 0.16 + min(0.10, footprint * 0.2), depth);
      if (depth < 1.65) {
        vec3 refracted = refract(v, wN, 1.0 / 1.333);
        float opticalPath = depth / max(0.28, -refracted.y);
        vec2 bedXZ = q + refracted.xz * opticalPath;
        vec3 bed = vec3(bedXZ.x, height(bedXZ), bedXZ.y);
        float bx = height(bedXZ + vec2(e, 0.0)) - height(bedXZ - vec2(e, 0.0));
        float bz = height(bedXZ + vec2(0.0, e)) - height(bedXZ - vec2(0.0, e));
        vec3 bedN = normalize(vec3(-bx, 2.0 * e, -bz));
        vec3 sediment;
        float bedRough, bedFoam, bedAO;
        terrainMaterial(bed, bedN, footprint, hSea, sediment, bedRough, bedFoam, bedAO);
        vec3 bedLit = sediment * (skyAmb * bedAO + sunCol * max(dot(bedN, sun), 0.0));
        vec3 pass = exp(-opticalPath * vec3(2.4, 1.5, 1.1)) * (1.0 - band(1.05, 1.65, depth));
        transmitted = mix(transmitted, bedLit, pass);
      }
      vec3 hV = normalize(sun - v);
      float spec = pow(max(dot(wN, hV), 0.0), 140.0) * 1.45 * waveFade;
      groundCol = mix(transmitted, refl, fres * film) + sunCol * spec * film * (1.0 - 0.6 * foam);
      groundCol = mix(groundCol, vec3(0.82, 0.86, 0.88) * (skyAmb + sunCol * 0.62), sat(foam*1.32 + exp(-depth*15.)*(.11+.77*fb2(q*4.)) + .78*surfWave*band(.28,.69,fb2(q*2.4)+.28*(fb2(q*6.)-.5))*band(0.,.14,depth)*(1.-band(.2,.76,depth))));
    } else {
      float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
      float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
      vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

      vec3 albedo;
      float rough, foamM, contactAO;
      terrainMaterial(p, normal, footprint, hSea, albedo, rough, foamM, contactAO);

      float vis = 1.0;
      float reach = 0.06;
      vec3 shOrg = p + normal * 0.03;
      for (int i = 0; i < 40; i++) {
        vec3 a = shOrg + sun * reach;
        float g = a.y - height(a.xz);
        if (g <= 0.0) { vis = 0.0; break; }
        vis = min(vis, 7.5 * g / reach);
        if (vis < 0.01 || reach > 75.0) break;
        reach += clamp(g * 0.55, 0.04 + 0.02 * reach, 0.45 + 0.16 * reach);
      }
      vis = sat(vis);
      if (vis > 0.02 && t < 115.0) {
        shadowFootprint=footprint;
        vis *= tussockShadow(p, sun, phase, openAmt);
      }

      float nd = max(dot(normal, sun), 0.0);
      vec3 illum = (skyAmb * (0.44 + 0.56 * normal.y) + bounceCol * (0.50 - 0.50 * normal.y)) * contactAO
                 + sunCol * nd * vis * (0.19 + 0.81 * contactAO);
      groundCol = albedo * illum;

      vec3 hV = normalize(sun - v);
      float specPow = mix(96.0, 26.0, rough);
      float specGain = mix(0.42, 0.09, rough);
      float spec = pow(max(dot(normal, hV), 0.0), specPow) * vis * band(0.0, 0.12, nd) * specGain;
      // Crisp dry quartz sand grain specular sparkle (strictly gated on dry sand, absent on grass)
      float qSparkle = band(0.72, 0.92, vnoise(q * 34.0)) * band(0.68, 0.90, vnoise(q * 74.0 + 5.1));
      float glint = pow(max(dot(normal, hV), 0.0), 64.0)
                  * qSparkle * (1.0 - band(0.015, 0.14, footprint))
                  * band(2.2, 5.8, coastDist(q)) * (1.0 - band(24.0, 34.0, coastDist(q))) * vis * 0.75;
      groundCol += sunCol * (spec + glint);

      if (rough < 0.65) {
        float fres = 0.04 + 0.96 * pow(max(1.0 - max(dot(normal, -v), 0.0), 1e-6), 4.5);
        vec3 refl = sky(reflect(v, normal), sun, neutral ? 1.0 : 0.0, phase);
        groundCol = mix(groundCol, refl, fres * (1.0 - rough) * 0.65*(1.-band(.25,.65,rough)));
      }
    }

    // Smooth coastal atmospheric haze + horizon sea-sky blend near FAR
    float haze = 1.0 - exp(-t / HAZE);
    if (hitSea) haze = max(haze, band(350.0, FAR * 0.99, t));
    vec3 fogCol = mix(vec3(0.64, 0.71, 0.76), sky(vec3(v.x, 0.032, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.90, 0.68);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(groundCol, fogCol, haze);

    if (uDebug == 1) {
      float s = coastDist(q);
      vec3 tr = clumpSandTransport(q);
      vec3 zCol = hitSea   ? vec3(0.06, 0.24, 0.56)
                : s < 1.8  ? vec3(0.14, 0.52, 0.76)
                : s < 4.4  ? vec3(0.54, 0.32, 0.10)
                : s < 14.5 ? vec3(0.86, 0.72, 0.24)
                : s < 26.5 ? vec3(0.24, 0.64, 0.34)
                           : vec3(0.46, 0.40, 0.64);
      zCol = mix(zCol, vec3(0.32, 0.14, 0.04), wrackMask(q) * 0.75);
      zCol = mix(zCol, vec3(0.10, 0.92, 0.96), sat(tr.y * 1.45) * 0.85);
      zCol = mix(zCol, vec3(0.96, 0.22, 0.10), sat(-tr.y * 1.65) * 0.88);
      vec3 gN = normalize(vec3(-(height(q+vec2(e,0))-height(q-vec2(e,0))), 2.0*e, -(height(q+vec2(0,e))-height(q-vec2(0,e)))));
      color = zCol * (0.55 + 0.45 * sat(dot(gN, sun) + 0.25));
    } else if (uDebug == 2) {
      vec2 cf = fract((ROT_GRID * q) / CELL);
      float cellLine = 1.0 - band(0.0, 0.024, min(min(cf.x, 1.0 - cf.x), min(cf.y, 1.0 - cf.y)));
      float contour = 1.0 - band(0.0, 0.055, abs(fract(p.y * 1.0) - 0.5));
      float shade = hitSea ? 0.22 : (0.30 + 0.50 * sat(p.y / 9.0));
      vec3 base = hitSea ? vec3(0.10, 0.16, 0.24) : vec3(shade * 0.88, shade * 0.86, shade * 0.82);
      base = mix(base, vec3(0.95, 0.95, 0.95), contour * 0.42 * (1.0 - float(hitSea)));
      base = mix(base, vec3(0.20, 0.55, 0.85), cellLine * 0.40 * band(3.5, 6.0, coastDist(q)));
      color = base;
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.06, 0.08, 0.11);
  }

  GrassHit G = traceTussocks(eye, v, terrainT, phase, openAmt, uReference);
  if (G.hit) {
    vec3 pos = eye + v * G.t;
    float wrapDiff = sat((dot(G.normal, sun) + 0.40) / 1.40);

    float sh = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 0.72;
      vec3 a = pos + sun * r;
      if (a.y < height(a.xz)) { sh = 0.20; break; }
    }
    sh *= mix(0.62, 1.0, G.occl);

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.4);
    float sssGain = (lightMode == 3) ? 1.35 : 0.72;
    vec3 sss = G.albedo * (neutral ? vec3(0.45) : vec3(1.22, 1.36, 0.54)) * backLit * (0.30 + 0.70 * sh) * sssGain;

    vec3 hV = normalize(sun - v);
    float bSpec = pow(max(dot(G.normal, hV), 0.0), 28.0) * sh * 0.20;

    vec3 amb = skyAmb * (0.48 + 0.52 * G.normal.y) * G.occl + bounceCol * (0.50 - 0.50 * G.normal.y) * 0.80;
    vec3 grassCol = G.albedo * (amb + sunCol * sh * (0.12 + 0.88 * wrapDiff) * G.occl) + sss + sunCol * bSpec;

    float haze = 1.0 - exp(-G.t / HAZE);
    vec3 fogCol = mix(vec3(0.64, 0.71, 0.76), sky(vec3(v.x, 0.032, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.90, 0.68);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    grassCol = mix(grassCol, fogCol, haze);

    if (uDebug == 1) {
      float s = coastDist(G.rootXZ);
      vec3 gDiag = mix(vec3(0.55, 0.96, 0.22), vec3(0.12, 0.78, 0.48), band(6.0, 22.0, s));
      gDiag = mix(gDiag, vec3(0.36, 0.56, 0.52), band(26.0, 40.0, s));
      grassCol = gDiag * (0.45 + 0.55 * G.occl);
    } else if (uDebug == 2) {
      vec3 nearC = vec3(0.12, 0.92, 0.32);
      vec3 midC  = vec3(0.96, 0.84, 0.14);
      vec3 farC  = vec3(0.90, 0.20, 0.84);
      vec3 lodC  = G.lodW < 0.5 ? mix(nearC, midC, G.lodW * 2.0) : mix(midC, farC, (G.lodW - 0.5) * 2.0);
      grassCol = lodC * (0.48 + 0.52 * G.occl);
    }

    color = mix(color, grassCol, G.cov);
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
