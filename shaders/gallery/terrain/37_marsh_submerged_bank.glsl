#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-37-marsh-submerged-bank
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Salt-marsh submerged bank tile fixture: intertidal ebb-tidal mudbank shoal (-0.10 m) transitioning
// between a narrow North tidal creek inlet (-0.86 m) and a broad South open-water estuary mouth (-0.62 m)
// while a continuous curved deep thalweg keeps drainage unobstructed. Submerged at test tide (+0.18 m),
// emerging as glistening rippled wet mudflats at low tide (-0.24 m).
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uTide, uTime;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

// ---- Shared analytic salt-marsh tile contract (31, 32, 33) ----
const float TILE_HALF     = 16.0;  // canonical tile domain [-16, +16]^2 m
const float EDGE_BLEND    = 4.5;   // C2 interior breakup fade margin (m)
const float CH_FLOOR_W    = 0.70;  // channel flat thalweg half-width (m)
const float CH_HALF_W     = 4.60;  // channel bank crest half-width (m)
const float OW_FLOOR_W    = 6.50;  // open-water socket flat floor half-width (m)
const float OW_HALF_W     = 12.50; // open-water socket bank taper half-width (m)
const float H_BED         = -0.86; // channel thalweg elevation (m)
const float H_OPEN        = -0.62; // open-water basin bed elevation (m)
const float H_SHOAL       = -0.10; // intertidal submerged mudbank shelf elevation (m)
const float H_BANK        = 0.86;  // salt-marsh plain elevation (m)
const float W_TEST        = 0.18;  // reference test-tide water elevation (m)
const float W_AMP         = 0.42;  // tide swing for uTide in [-1, 1]

const float UNIT = 23.0, FAR = 900.0, SLOPE = 2.8, HAZE = 138.0, WAVE = 0.80, WDEPTH = 0.49;
const vec3 WATERC  = vec3(0.009, 0.071, 0.092);
const vec3 EYE     = vec3(9.35, 5.95, -13.8);
const vec3 LOOK    = vec3(1.1, 0.15, -0.6);
const vec3 CLOSE   = vec3(8.6, 2.65, -10.6);
const vec3 CLOOK   = vec3(5.1, .19, -4.2);
const vec3 REVERSE = vec3(14.5, 9.2, 26.5);
const vec3 RLOOK   = vec3(-0.5, 0.30, -8.0);
const vec3 SUN     = vec3(-0.89, 0.37, 0.28);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float band(float a, float b, float x) { return smoothstep(a, b, x); }
float smoother(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// David Hoskins, Hash without Sine (MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
float fb(vec2 p) {
  return 0.54 * n(p) + 0.27 * n(R * p * 2.03 + 17.0) + 0.13 * n(p * 4.19 - 8.0) +
         0.06 * n(R * p * 8.37);
}
float fb2(vec2 p) {
  return 0.67 * n(p) + 0.33 * n(R * p * 2.07 + 13.0);
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

float tilePerimeterDist(vec2 p) {
  vec2 d = abs(p) - vec2(TILE_HALF);
  float outD = length(max(d, 0.0));
  float inD  = min(max(d.x, d.y), 0.0);
  return abs(outD + inD);
}
float breakupWindow(vec2 p) {
  return smoother(0.0, EDGE_BLEND, tilePerimeterDist(p));
}
float tileInteriorWindow(vec2 p) {
  vec2 d = max(vec2(TILE_HALF) - abs(p), 0.0);
  return smoother(0.0, EDGE_BLEND, d.x) * smoother(0.0, EDGE_BLEND, d.y);
}

float water(vec2 p) {
  return W_TEST + W_AMP * clamp(uTide, -1.0, 1.0);
}

// Compute the estuary funnel and organic submerged ebb-tidal mudbank shoal shelf.
// Guarantees exact boundary match:
//   S (z = -16): openProfile(abs(x))   with dh/dz = 0
//   N (z = +16): channelProfile(abs(x)) with dh/dz = 0
//   W/E (x = +/-16): H_BANK (+0.86 m)  with dh/dx = 0
void bankField(vec2 p, out float baseH, out float shoalW, out float dRel, out float halfW) {
  float v = smoother(-11.5, 11.5, p.y); // 0 at South open-water -> 1 at North channel
  float winIn = tileInteriorWindow(p);

  float bayOut = 0.0;
  float bayMeander = 0.0;
  if (p.y < -TILE_HALF) {
    bayOut = smoother(TILE_HALF, TILE_HALF + 64.0, -p.y);
    float bM = smoother(TILE_HALF, TILE_HALF + 16.0, -p.y);
    bayMeander = (4.5 * sin(0.038 * (p.y + TILE_HALF)) +
                  (bM > 0.0001 ? 2.8 * (fb(p * 0.032 + 2.0) - 0.5) : 0.0)) * bM;
  }
  float nAxis = 0.0;
  if (p.y > TILE_HALF) {
    float nOut = smoother(TILE_HALF, TILE_HALF + 8.0, p.y);
    nAxis = (3.4 * sin(0.062 * (p.y - TILE_HALF)) +
             (nOut > 0.0001 ? 1.4 * (fb(p * 0.044 + 4.0) - 0.5) : 0.0)) * nOut;
  }

  float cxIn = (v > 0.0001 && v < 0.9999)
      ? -2.6 * sin(3.14159265 * v) * smoother(0.0, 0.25, v) * smoother(1.0, 0.75, v)
      : 0.0;
  float cx = cxIn + nAxis + bayMeander;

  float floorW = mix(OW_FLOOR_W, CH_FLOOR_W, v) + 18.0 * bayOut;
  halfW        = mix(OW_HALF_W,  CH_HALF_W,  v) + 26.0 * bayOut;
  float bedH   = mix(H_OPEN,     H_BED,      v) - 0.10 * bayOut;

  float bankWarp = 0.0;
  if (winIn > 0.0001) {
    bankWarp = (fb(p * 0.11 + vec2(3.7, 8.2)) - 0.5) * 1.5 * winIn;
  }
  float xRel = abs(p.x - cx + bankWarp * smoother(0.35, 0.95, abs(p.x - cx) / max(halfW, 1.0)));
  // Recesses where the peat cap has fractured, restricted to sloping banks.
  float edge=band(floorW+.1,halfW,xRel)*(1.-band(halfW,halfW+1.,xRel));
  if(edge>.001){
    vec2 k=p+fb2(.8*p);
    float notch=band(.39,.73,fb2(k*vec2(.41,.92)));
    float scarp=band(.34,.67,fb2(p*.55+8.));
    float bite=1.-band(.22,1.0,length((p-vec2(8.45,-8.8)+.7*(fb2(p)-.5))*vec2(.42,.82)));
    xRel+=edge*breakupWindow(p)*(.46-1.08*notch+mix(.04,.14,scarp)*(fb(k*1.7)-.5)-1.25*bite);
  }
  dRel = xRel;

  // Lateral scour where a minor runnel drains through the right levee.
  float cut=abs(p.y+6.3-.42*(p.x-7.)-.41*sin(2.*p.x)-.32*(fb2(3.*p)-.5));
  float chute=(1.-band(.08,.87,cut))*band(5.,7.,p.x)*(1.-band(9.,11.,p.x));
  float funnel = mix(bedH, H_BANK, smoother(floorW, halfW, xRel));

  shoalW = 0.0;
  if (winIn > 0.0001) {
    vec2 sp = p + winIn * vec2(fb(p * 0.16 + vec2(2.1, 6.4)) - 0.5,
                               fb(p * 0.16 + vec2(8.3, 1.5)) - 0.5) * 2.4;
    float spineX = 3.6 - 0.19 * sp.y+.65*sin(sp.y*.63);
    float along = clamp((sp.y + 10.4) / 14.8, 0.0, 1.0);
    float widthEnv = sin(3.14159265 * along);
    float dShelf = abs(sp.x - spineX) / max(2.1 + 3.5 * widthEnv, 0.5);
    float endEnv = smoother(-11.2, -7.8, sp.y) * (1.0 - smoother(1.8, 6.2, sp.y));
    // Washout along the lee margin of the lobe.
    float slot=abs(sp.x-4.1+.4*sp.y+.42*sin(sp.y*1.21));
    float wash=(1.-band(.025,1.01,slot+.33*(fb2(sp*2.)-.5)))*band(-10.,-7.,sp.y)*(1.-band(-5.,-1.,sp.y));
    float mainShoal = (1.-.35*wash)* (1.0 - smoother(0.30, 1.02, dShelf)) * endEnv;

    float westSpineX = -6.0 + 0.18 * (sp.y + 7.5);
    float dWest = length((sp - vec2(westSpineX, -7.2)) / vec2(2.8, 5.4));
    float westSpit = (1.0 - smoother(0.28, 1.0, dWest)) * 0.78;

    float dThalweg = abs(p.x - (cx - 0.7));
    float thalwegClear = smoother(1.85, 3.65, dThalweg);
    shoalW = sat(max(mainShoal, westSpit) * thalwegClear * winIn);
  } else if (p.y < -24.0) {
    float bayBarMask = smoother(24.0, 44.0, -p.y) * (1.0 - smoother(10.0, 30.0, abs(p.x - bayMeander)));
    if (bayBarMask > 0.0001) {
      shoalW = band(0.46, 0.72, fb(p * vec2(0.055, 0.085) + vec2(1.4, 3.1))) * bayBarMask * 0.58;
    }
  }

  funnel-=winIn*chute*.71*band(.06,.54,funnel);
  float targetShoal = max(funnel, H_SHOAL);
  baseH = mix(funnel, min(targetShoal, H_BANK), shoalW);
  // Where the native bank rises through the bar it is peat, not deposited sand.
  shoalW*=1.-band(-.12,.095,funnel);
}

float height(vec2 p) {
  float base, shoalW, dRel, halfW;
  bankField(p, base, shoalW, dRel, halfW);
  float bWin = breakupWindow(p);
  if (bWin <= 0.0001) return base;

  float delta = 0.0;
  if (shoalW > 0.0001) {
    // Organic bifurcating ebb-tidal megaripples (irregular cross-current meander, crest bounded <= -0.02 m)
    float nRip = fb2(p * 0.26 + vec2(1.4, 3.8));
    float rp = p.y * 3.1 + 0.65 * p.x + 3.4 * nRip + 1.15 * sin(p.x * 0.85 - p.y * 0.38);
    float asymWave = sin(rp) + 0.35 * sin(2.0 * rp - 0.6);
    float patchEnv = 0.49 + 0.50 * fb2(p * 0.38 + vec2(5.0, 2.0));
    delta += (0.041 * asymWave * patchEnv + 0.037 * (fb2(p * 0.95) - 0.5)) * shoalW;
  }

  float bankBand = smoother(halfW * 0.56, halfW * 0.84, dRel) *
                   (1.0 - smoother(halfW * 0.92, halfW + 2.0, dRel));
  if (bankBand > 0.0001) {
    float nSlump = fb2(p * 0.44 + vec2(6.3, 2.1));
    vec2 peat=p+vec2(.13*fb2(4.*p),.19*fb2(R*p*3.));
    float block=band(.36,.57,fb2(peat*vec2(2.7,2.1)));
    float terrace = .22*(block-.51)*band(-.06,.36,base)*(1.-band(.56,.85,base));
    float rills = (ridge2(p * vec2(0.95, 1.45) + vec2(2.0, 5.0)) - 0.54) * 0.065;
    float fissure=band(.52,.79,fb2(p*vec2(3.,6.)));
    delta += (1.-.93*shoalW)*((nSlump - 0.5) * .24 + terrace + rills+(.22+.78*band(.34,.6,n(.7*p)))*(-.056*fissure+.071*(fb2(12.*peat)-.5))) * bankBand;
  }

  float plainMask = smoother(halfW * 0.88, halfW + 1.5, dRel);
  if (plainMask > 0.0001) {
    delta += (0.21 * (fb2(p * 0.22) - 0.48) + 0.14 * (fb2(p * 0.88) - 0.5)) * plainMask;
  }

  // Tidal pans and abandoned channels beyond the analytic collar
  float outer=max(abs(p.x),abs(p.y));
  if(outer>16. && dRel>halfW-.9){
    vec2 k=p+7.*vec2(fb2(p*.082),fb2(.06*p+17.));
    float branch=abs(k.y-22.-6.*sin(.19*k.x)-.45*k.x);
    float pan=fb(k*vec2(.032,.065)+2.7);
    float basin=max(1.-band(1.1,4.6,branch),band(.51,.69,pan));
    delta-=1.41*basin*band(16.,22.,outer)*band(halfW-.9,halfW+2.,dRel);
  }
  if(base>.47)delta+=.102*band(.47,.81,base)*(fb2(p*4.)-.46);
  return base + bWin * delta;
}

// World-space micro-detail height for crisp close-up mud & submerged silt-ripple normals
float microBankHeight(vec2 q, float ground, float level, float shoalW) {
  float mudMask = 1.0 - band(0.42, 0.72, ground);
  float rp = q.y * 4.4 + 1.05 * q.x + 3.2 * fb2(q * 0.34) + 1.0 * sin(q.x * 0.9 - q.y * 0.4);
  float shoalRip = (sin(rp) + 0.35 * sin(2.0 * rp - 0.7)) * 0.85 * shoalW;
  float bankRunnel = ((ridge2(q * vec2(3.6, 3.1) + vec2(4.0, 2.0)) - 0.5) * 0.65 +
                      sin(q.x * 5.2 + q.y * 4.4 + 3.0 * fb2(q * 0.65)) * 0.30) * (1.0 - shoalW * 0.7);
  return (shoalRip + bankRunnel) * mudMask;
}

vec3 material(vec3 p, vec3 N, float px, out float outWet, out float outShoal) {
  float f = fb(p.xz * 1.9);
  float fFine = fb(p.xz * 7.8 + vec2(2.4, 6.1));
  float wrack = fb(p.xz * 0.14 + vec2(3.0, 1.0));
  float base, shoalW, dRel, halfW;
  bankField(p.xz, base, shoalW, dRel, halfW);
  outShoal = shoalW;
  float level = water(p.xz);
  float aboveW = p.y - level;

  float tussock = fb(p.xz * 2.6 + vec2(1.5, 4.7));
  float grass = band(.46,.69,p.y+.53*(tussock-.5)-.35*(1.-N.y));
  vec3 cordgrass = mix(vec3(0.072, 0.122, 0.032), vec3(0.39, 0.29, 0.082), sat(wrack * 0.85 + 0.35 * (tussock - 0.45) + 0.14 * (fFine - 0.5)));
  vec3 glasswort = mix(vec3(0.24, 0.092, 0.044), vec3(0.33, 0.135, 0.058), fFine);
  vec3 sward = mix(cordgrass, glasswort, band(0.52, 0.78, fb(p.xz * 0.11 + 4.0) + 0.15 * (tussock - 0.5)) * 0.50);

  // Capillary wet-to-dry intertidal mudbank gradient
  float capWave = 0.08 * (fb(p.xz * 2.4 + vec2(5.0, 1.0)) - 0.5);
  float capWet = 1.0 - band(0.0, 0.34, aboveW + capWave);
  float dampZone = 1.0 - band(0.14, 0.62, aboveW + capWave * 1.4);
  outWet = sat(capWet * 0.85 + dampZone * 0.25) * (1.0 - grass * 0.92);

  vec3 wetSilt = mix(vec3(0.042, 0.036, 0.026), vec3(0.098, 0.080, 0.054), f * 0.7 + 0.3 * fFine);
  vec3 dryMud  = mix(vec3(0.145, 0.118, 0.082), vec3(0.245, 0.198, 0.132), f * 0.65 + 0.35 * fFine);
  vec3 darkMud = mix(dryMud, wetSilt, sat(capWet * 0.82 + dampZone * 0.32));

  // Warm golden-ochre estuarine sand/silt bars with organic bifurcating megaripple contrast on the submerged shoal
  float nRip = fb2(p.xz * 0.26 + vec2(1.4, 3.8));
  float rp = p.z * 3.1 + 0.65 * p.x + 3.4 * nRip + 1.15 * sin(p.x * 0.85 - p.z * 0.38);
  float patchEnv = 0.49 + 0.50 * fb2(p.xz * 0.38 + vec2(5.0, 2.0));
  float ripCrest = sat(0.5 + 0.40 * (sin(rp) + 0.35 * sin(2.0 * rp - 0.6)) * patchEnv);
  vec3 troughSilt = vec3(0.16, 0.135, 0.082);
  vec3 crestSand  = vec3(0.86, 0.598, 0.275);
  vec3 shoalSilt  = mix(troughSilt, crestSand, sat(0.37 * fb(p.xz * 1.3 + vec2(2.0, 5.0)) + 0.53 * ripCrest + .22*(ridge2(p.xz*vec2(2.,6.)+n(p.xz))-.43)));
  vec3 mud = mix(darkMud, shoalSilt, shoalW * 0.92);

  vec3 baseCol = mix(mud, sward*mix(.43,.88,band(.27,.74,tussock)), grass);
  // Tidal wrack line along marsh shoulder
  float wrackBand = band(0.42, 0.56, p.y + 0.06 * (f - 0.5)) * (1.0 - band(0.60, 0.74, p.y + 0.06 * (f - 0.5)));
  float wrackClump = band(0.46, 0.76, fb(p.xz * 1.65 + vec2(11.0, 3.0)) + 0.25 * (fFine - 0.5));
  return mix(baseCol, mix(vec3(0.28, 0.22, 0.12), vec3(0.44, 0.36, 0.21), fFine), wrackBand * wrackClump * 0.58);
}

float blades(vec2 q, float px) {
  float clump = fb(q * 2.4);
  float fineFade = 1.0 - band(0.006, 0.085, px);
  vec2 b1 = vec2(q.x + 0.38 * q.y, q.y - 0.18 * q.x) * vec2(34.0, 12.0);
  vec2 b2 = (R * q) * vec2(22.0, 28.0);
  float tuft = (n(b1 + 2.4 * clump) - 0.5) * 0.55 + (n(b2 + 1.8 * clump) - 0.5) * 0.45;
  return tuft * (0.45 + 0.9 * clump) * fineFade;
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = (uLight == 1) ? vec3(0.12, 0.30, 0.58) : vec3(0.043, 0.158, 0.315);
  vec3 warmH  = (uLight == 2) ? vec3(1.14, 0.72, 0.42) : vec3(0.93, 0.94, 0.95);
  vec3 coolH  = (uLight == 1) ? vec3(0.76, 0.84, 0.90) : vec3(0.68, 0.76, 0.82);
  vec3 horizon = mix(coolH, warmH, pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.32));
  c += vec3(0.28, 0.23, 0.21) * pow(s, 6.0) * (1.0 - 0.55 * sat(y));
  vec2 q = v.xz / (y + 0.055);
  float gust=6.2831853*fract(uTime/3.);
  q+=.022*vec2(sin(gust),cos(gust));
  q = R * q * vec2(0.72, 1.40) + vec2(32.0, 9.0);
  float cloud = 0.68 * fb(q * 0.74) + 0.22 * fb(q * 3.1) + 0.10 * n(q * 11.0);
  float vapor = band(0.392, 0.635, cloud) * band(0.012, 0.106, y);
  vec3 cDark = mix(vec3(0.26, 0.34, 0.46), vec3(0.74, 0.64, 0.56), pow(s, 2.5));
  vec3 cLit = (uLight == 1) ? vec3(1.22, 1.22, 1.18) : vec3(1.32, 1.10, 0.84);
  c = mix(c, mix(cDark, cLit, band(0.45, 0.68, cloud) * (0.55 + 0.45 * (s * s))), vapor * 0.90);
  c += vec3(0.70, 0.48, 0.22) * pow(s, 24.0) + vec3(3.2, 2.5, 1.7) * band(0.99965, 0.99995, s);
  // Angular extent of distant low barrier islands in the sea mist.
  vec2 coast=normalize(v.xz+vec2(.000001,0.));
  float bluff=.001+.041*band(.39,.82,fb(coast*3.+2.))+.005*fb(coast*41.);
  float spit=.001+.017*band(.33,.8,fb(coast*7.+11.))+.005*fb(coast*116.);
  c=mix(c,vec3(.426,.532,.612),.53*(1.-band(bluff-.002,bluff+.002,v.y)));
  c=mix(c,vec3(.22,.318,.354),.42*(1.-band(spit-.001,spit+.001,v.y)));
  return c;
}

// Stephen Hill, ACES fitted transform (Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

float arrowMask(vec2 p, vec2 center, vec2 dir) {
  vec2 perp = vec2(-dir.y, dir.x);
  vec2 rel = p - center;
  float along = dot(rel, dir);
  float across = abs(dot(rel, perp));
  float shaft = step(-1.8, along) * step(along, 0.4) * step(across, 0.35);
  float head  = step(0.2, along) * step(along, 2.0) * step(across, (2.0 - along) * 0.72);
  return max(shaft, head);
}

vec3 debugTopology(vec2 q, float ground, float level) {
  float clearance = ground - level;
  vec3 c;
  if (clearance < -0.45)       c = vec3(0.05, 0.19, 0.48);
  else if (clearance < 0.0)    c = vec3(0.12, 0.72, 0.76);
  else if (clearance < 0.45)   c = vec3(0.74, 0.56, 0.28);
  else                         c = vec3(0.28, 0.48, 0.24);

  float contour = abs(fract(ground * 4.0 + 0.5) - 0.5);
  c *= 0.88 + 0.12 * smoothstep(0.04, 0.12, contour);

  float pDist = tilePerimeterDist(q);
  float inTile = step(max(abs(q.x), abs(q.y)), TILE_HALF);
  float collarZone = (1.0 - smoothstep(EDGE_BLEND - 0.25, EDGE_BLEND, pDist)) * inTile;
  float hatch = 0.5 + 0.5 * sin((q.x + q.y) * 3.2);
  c = mix(c, vec3(0.85, 0.90, 0.95), collarZone * (0.14 + 0.08 * hatch));

  float rail = 1.0 - smoothstep(0.14, 0.28, pDist);
  c = mix(c, vec3(0.98, 0.98, 0.96), rail);

  float aN = arrowMask(q, vec2(0.0, TILE_HALF), vec2(0.0, -1.0));
  float bS = step(abs(q.y + TILE_HALF), 0.75) * step(abs(q.x), OW_FLOOR_W);
  float mW = 1.0 - smoothstep(0.8, 1.15, length(q - vec2(-TILE_HALF, 0.0)));
  float mE = 1.0 - smoothstep(0.8, 1.15, length(q - vec2( TILE_HALF, 0.0)));

  c = mix(c, vec3(0.15, 0.85, 1.00), aN);
  c = mix(c, vec3(0.22, 0.52, 1.00), bS * 0.85);
  c = mix(c, vec3(0.88, 0.72, 0.42), max(mW, mE));

  c *= mix(0.68, 1.0, inTile);
  return c;
}

// Intersect rooted fans on world-space cross sections, back to front.
vec3 spartina(vec3 col,vec3 p,vec3 v,float px,float phase,vec3 sun){
 float range=px*uResolution.y;
 if(range>58.||abs(v.z)<.14)return col;
 px=min(px,.014+range*.00088);
 float dir=sign(v.z);

 float start=floor(p.z*dir*8.)+1.5;
 for(int i=0;i<22;i++){
   float z=(start-float(i))*.125*dir;
   z+=.105*(hash(vec2(z,67.))-.5);
   // Displace root contours laterally across each stand.
   z+=.022*(2.*n(vec2(7.,z*4.)) - 1.);
   float d=(z-p.z)/v.z;
   vec3 a=p+v*d;
   if(a.y>1.89)break;
   if(a.y<.32||d>.0001||d< -2.42/abs(v.z))continue;
   float offset=hash(vec2((start-float(i))*dir,8.));
   float x=floor(a.x*6.+offset)-offset;
   for(int j=-1;j<=1;j++){
    vec2 id=vec2(x+float(j),(start-float(i))*dir);
    float h=hash(id+23.);
    vec2 root=vec2((id.x+.2+.6*h)/6.,z);
    float side=a.x-root.x;
    if(abs(side)>.176)continue;
    float g=height(root);
    if(g<.39||a.y<g-.025)continue;
    float patchA=fb2(root*1.3);
    float colony=fb2(root*.64+4.);
    float health=band(.38,.78,g+.37*(patchA-.5)+.34*(colony-.49));
    float damage=band(.4,.69,fb2(root*vec2(1.4,.71)+6.)+.15*(patchA-.5));
    if(health<.27 || hash(id+5.)<.03+.38*damage)continue;
    float litter=band(.4,.72,fb2(root*vec2(.43,1.1)+7.));
    float len=(.13+.28*h+.17*patchA)*(1.-.47*damage)*health*(.72+.53*colony)*(1.-.59*litter);
    float y=(a.y-g)/max(.005,len);
    float shelter=band(.018,.175,len)*band(.36,.74,g);
    if(y>1.03)continue;
    float wind=.17*(colony-.57)+.078*(h-.5)+.029*sin(phase+root.x*1.6+root.y*.9+patchA*3.);
    float edge=0.,lit=0.;
    for(int l=0;l<12;l++){
      float r=hash(id+float(l)*1.791);
      float lean=(hash(id+float(l)*3.81+8.)-.5)*(.035+.12*patchA)*(.62+.86*h);
      float u=max(0.,y)/(.23+.75*r);
      float dist=abs(side-lean*(.065+u*(.25+.67*u))-wind*y*(.23+.77*y)-.058*(patchA-.5)*sin(3.1*u));
      float blade=min(1.,.009/px)*(1.-band(.0,.0055+px*.72,dist+.004*u))*(1.-band(.88,1.,u));
      if(blade>edge){edge=blade;lit=r;}
    }
    vec3 grass=mix(vec3(.064,.138,.072),vec3(.47,.325,.154),band(.4,.85,.64*patchA+.41*fb2(root*.26)+h*.14));
    grass=mix(grass,vec3(.22,.097,.046),.69*band(.53,.74,colony+.1*h));
    grass*= (.42+.58*shelter)*(.083+1.22*max(0.,y)+.24*lit+.21*litter)*(.5+.66*h)*vec3(1.12,1.,.82)*(.46+.65*band(.56,.91,g)+.2*sun.y);
    col=mix(col,grass,edge*(1.-band(.018,.072,px))*(1.-band(24.,58.,range))*band(-.02,.02,a.y-water(root))*band(-.06,.06,y));
   }
 }
 return col;
}
uniform int uCamMode,uLightMode;
void main() {
  float phase=6.2831853*fract(uTime/3.);
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode==1) {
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
  } else {
    float floorY = max(height(eye.xz), water(eye.xz));
    eye.y = max(eye.y, floorY + 0.75);
  }
  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + 0.50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLightMode==3?vec3(-.4,.24,1.):uLightMode==2?vec3(1.,.12,.3):uLight == 1 ? vec3(0.32, 0.90, -0.30)
                                   : uLight == 2 ? vec3(0.84, 0.16, 0.48) : SUN);

  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  float ceiling = 1.35;
  float above = eye.y - ceiling;
  if (above > 0.0)
    t = v.y < -1e-4 ? above / (-v.y) : FAR + 1.0;

  int maxSteps = uReference ? 900 : 420;
  float slopeBound = uReference ? SLOPE * 1.65 : SLOPE;
  for (int i = 0; i < 900; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.02 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    gap = p.y - max(height(p.xz), water(p.xz));
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt = (uReference ? 0.5 : 1.0) * max(0.012, t * 0.00165);
    float safeSt = gap / (0.16 + max(0.0, -v.y) + slopeBound * length(v.xz));
    t += max(minSt, min(safeSt, FAR * 0.014));
  }

  vec3 sunCol = uLight == 1 ? vec3(1.62, 1.58, 1.48)
                            : uLight == 2 ? vec3(2.55, 1.48, 0.76) : vec3(2.15, 1.86, 1.46);
  vec3 skyAmb = uLight == 1 ? vec3(0.30, 0.38, 0.50) : vec3(0.25, 0.35, 0.49);
  vec3 color = sky(v, sun);

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * 0.5;
      vec3 p = eye + m * v;
      if (p.y > max(height(p.xz), water(p.xz))) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q), level = water(q), depth = max(0.0, level - ground);
    float footprint = max(0.0001, t / uResolution.y);
    float e = max(0.007, footprint * 0.72);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    if (uDebug == 1) {
      float ndg = max(dot(normal, sun), 0.0);
      float hemi = 0.25 + 0.75 * normal.y;
      float slopeInk = 1.0 - 0.38 * (1.0 - normal.y);
      float contour = 1.0 - 0.18 * (1.0 - smoothstep(0.03, 0.09, abs(fract(ground * 3.0 + 0.5) - 0.5)));
      float gVal = (0.14 * hemi + 0.72 * ndg) * slopeInk * contour;
      if (depth > 0.0) {
        float wShade = mix(0.42, 0.10, 1.0 - exp(-depth / 0.45));
        float rim = 1.0 - smoothstep(0.0, 0.09, depth);
        gVal = mix(wShade, gVal, rim * 0.65) + 0.09 * rim;
      }
      float haze = 1.0 - exp(-t / (HAZE * 0.85));
      gVal = mix(gVal, 0.66, haze * 0.55);
      color = vec3(clamp(gVal, 0.04, 0.94));
    } else if (uDebug == 2) {
      vec3 dCol = debugTopology(q, ground, level);
      float nd = 0.55 + 0.45 * max(dot(normal, sun), 0.0);
      float haze = 1.0 - exp(-t / (HAZE * 1.2));
      color = mix(dCol * nd, vec3(0.14, 0.18, 0.22), haze * 0.45);
    } else {
      float wetMask = 0.0, shoalMask = 0.0;
      vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint, wetMask, shoalMask);
      float grain = fb(q / (UNIT * 0.024));
      float bumpScale = UNIT * 0.020;
      vec2 b = q / bumpScale + vec2(p.y / bumpScale * 0.55, 0.0);
      float fade = 1.0 - band(0.10, 0.80, footprint / bumpScale);

      float me = max(0.016, footprint * 1.1);
      float mx = microBankHeight(q + vec2(me, 0.0), ground, level, shoalMask) -
                 microBankHeight(q - vec2(me, 0.0), ground, level, shoalMask);
      float mz = microBankHeight(q + vec2(0.0, me), ground, level, shoalMask) -
                 microBankHeight(q - vec2(0.0, me), ground, level, shoalMask);
      float microFade = 1.0 - band(0.015, 0.14, footprint);
      vec3 swardBump = vec3(n(b + 0.1) - n(b - 0.1), 0.0, n(b + vec2(0.1, -0.1)) - n(b - vec2(0.1, -0.1)));
      normal = normalize(normal + fade * 0.22 * swardBump + microFade * 0.34 * vec3(-mx, 0.0, -mz));

      float peat=.56*fb2((q+vec2(.53,-.41)*p.y)*44.)+.44*ridge2(vec2(q.x-q.y,p.y*3.+.36*fb2(q*4.))*18.);
      normal=normalize(normal+vec3(peat-.5,0.,fb2(q*43.+p.y*9.)-.5)*.61*wetMask*microFade*exp(-21.*depth));
      albedo*=1.+(peat-.5)*1.76*band(.13,.32,ground)*(1.-band(.55,.76,ground));
      albedo *= 0.72 + 0.39 * grain + .55*(fb(q*12.+p.y*3.)-.5) + 0.13 * (n(b * 6.5) - 0.5) * (1.0 - band(0.02, 0.16, footprint / bumpScale));
      albedo *= 1.0 + 0.78 * blades(q, footprint) * band(0.50, 0.80, p.y);

      float vis = 1.0;
      float reach = 0.22;
      for (int i = 0; i < 48; i++) {
        vec3 a = p + sun * reach;
        if (a.y > ceiling + 0.04) break;
        float g = a.y - height(a.xz);
        vis = min(vis, sat(0.5 + g / (0.055 + reach * 0.055)));
        if (vis < 0.001) break;
        reach += clamp(g * 0.58, reach * 0.10 + 0.07, reach * 0.26 + 0.65);
      }
      float nd = max(dot(normal, sun), 0.0);
      vec3 illum = skyAmb * (0.44 + 0.56 * normal.y) + sunCol * nd * vis;
      color = albedo * illum;

      // Glossy wet intertidal mud & exposed shoal specular sheen (shadow-aware)
      vec3 hv = normalize(sun - v);
      float mudSpec = pow(max(dot(normal, hv), 0.0), mix(36.0, 96.0, wetMask));
      float mudFres = 0.03 + 0.45 * pow(1.0 - sat(dot(-v, normal)), 4.0);
      vec3 mudSkyRefl = sky(reflect(v, normal), sun);
      vec3 wetMudColor = color + sunCol * mudSpec * wetMask * vis * .102 +
                         mudSkyRefl * mudFres * wetMask * (0.10 + 0.12 * vis);
      float swardBack = band(0.52, 0.84, ground) * pow(sat(dot(v, sun)), 3.2) * vis;
      wetMudColor += albedo * vec3(1.2, .94, 0.4) * swardBack * 0.50;
      color = wetMudColor;

      if (depth > 0.0) {
        float w1=dot(q,vec2(2.3,5.8))+phase*3.+6.*fb2(q*.7);
        float w2=dot(q,vec2(-6.,13.))+phase*4.+7.*fb2(q*1.2);
        vec2 tilt=vec2(.005,.013)*cos(w1)+vec2(-.006,.012)*cos(w2);
        vec2 flow=q*vec2(2.9,8.3)+1.4*fb2(q*.83);
        for(int i=0;i<2;i++){
          float a=fract(uTime/3.+.5*float(i));
          vec2 k=flow+vec2(1.4,6.)*a+float(i)*31.;
          float wt=.5-.5*cos(6.2831853*a);
          tilt+=wt*(vec2(n(k),n(k+27.))-.5)*vec2(.092,.18);
          tilt+=wt*(vec2(n(k*2.7),n(k*2.7+23.))-.5)*vec2(.08,.137)*(1.-band(.006,.046,footprint));
        }
        tilt*=mix(.52,1.16,band(.01,.24,depth))*(.81+.38*fb2(q*.72));
        tilt*=1.-.92*band(.043,.23,min(footprint,t/640.)/max(.055,-v.y));
        vec3 wn=normalize(vec3(tilt.x,1.,tilt.y));
        vec3 refl = reflect(v, wn);
        // Angular average of low, broken cloud and distant banks in rough water.
        vec3 reflected=mix(vec3(.44,.535,.60),sky(refl,sun),band(.038,.22,refl.y));
        float cover=0.;
        for(int i=0;i<10;i++){
          float r=.16*pow(1.58,float(i));
          vec3 a=p+refl*r;
          if(a.y>1.55)break;
          cover=max(cover,band(-.08-.056*r,.12+.064*r,height(a.xz)-a.y)*(1.-band(.91,1.54,a.y)));
        }
        reflected=mix(reflected,vec3(.078,.072,.044),cover);


        // Rich Beer-Lambert shallow silt transmission over the -0.10 m submerged mudbank shoal!
        float fres = (0.045 + 0.82 * pow(1.0 - sat(dot(-v, wn)), 5.0)) * mix(0.42, 1.0, band(0.03, 0.39, depth));
        float caust = (.16 + .84*band(.23,.83,cos(w2)*sin(w1)+tilt.y*7.)) * exp(-depth * 2.8) * vis;
        // Refract shallow sand detail through the moving surface.
        vec3 under=refract(v,wn,.751);
        vec2 bed=q+under.xz*depth/max(.48,-under.y);
        // Oblique current ripples divide where the secondary wave train overtakes.
        vec2 bar=bed+vec2(.22,.29)*fb2(bed*1.21);
        bar.y+=.35*sin(.91*bed.x+.48*bed.y)+.15*fb2(3.*bed);
        bar.x+=.22*sin(bed.y*1.31);
        float rip=bar.y*26.+bar.x*4.+3.*fb2(bar*1.76);
        float second=bar.y*39.-bar.x*8.+4.*fb2(bar*1.08+4.);
        float crossbed=mix(sin(rip)+.33*sin(2.*rip),sin(second),band(.34,.73,fb2(bar*1.14)));
        float scour=band(.44,.68,fb2(bar*vec2(1.8,.52)+3.1));
        float sand=fb2(bed*vec2(4.8,11.));
        float fleck=(n(bed*29.)-.5)*(1.-band(.009,.032,footprint));
        float relief=(.225*crossbed+.21*fleck)*(.07+.93*scour)*(1.-band(.012,.053,footprint))+.24*(sand-.5)-.27*(1.-scour);
        vec3 bedColor = (albedo * illum) * (0.864 + 0.55 * caust+relief*shoalMask);
        vec3 shallowTint = vec3(0.077, 0.211, 0.165) * (skyAmb + sunCol * 0.50);
        vec3 deepTint    = WATERC * (skyAmb + sunCol * 0.34);
        vec3 waterBody   = mix(shallowTint, deepTint, 1.0 - exp(-depth / 0.46));
        vec3 refracted   = mix(bedColor, waterBody, 1.0 - exp(-depth / WDEPTH));
        float crestShimmer = (1.-band(0.05, 0.32, depth)) * band(0.0, 0.05, depth) * 0.017;
        vec3 waterCol = mix(refracted, reflected * (0.51 + 0.49 * vis), fres) +
                        sunCol * pow(max(dot(refl, sun), 0.0), 440.0) * vis * .98 +
                        vec3(0.86, 0.90, 0.86) * crestShimmer;
        color = mix(wetMudColor, waterCol, band(0.0, 0.055, depth));
      }

      // Traverse the canopy independently of the first ground hit.
      // This also catches projecting tips over the next reach of water.
      if(v.y<-.024 && t<85.){
        float entry=max(0.,(eye.y-1.57)/(-v.y));
        float term=min(t,(eye.y-.31)/(-v.y));
        if(term>entry && entry<55.){
          float span=2.42/max(abs(v.z),.14);
          for(int layer=3;layer>=0;layer--){
            float end=term-float(layer)*span;
            if(end<=entry)continue;
            color=spartina(color,eye+v*end,v,max(.0001,end/uResolution.y),phase,sun);
          }
        }
      }
      float haze = 1.0 - exp(-max(0.,t-6.) / HAZE);
      color = mix(color, mix(vec3(.48,.585,.66),vec3(.86,.795,.706),pow(sat(dot(v,sun)),5.)), haze);
      color=mix(color,sky(v,sun),band(105.,390.,t));
    }
  } else if (uDebug == 1) {
    float gSky = mix(0.72, 0.36, pow(sat(max(v.y, 0.0)), 0.55));
    color = vec3(gSky);
  } else if (uDebug == 2) {
    color = mix(vec3(0.14, 0.18, 0.22), vec3(0.08, 0.11, 0.15), sat(v.y * 2.5));
  }

  if (uDebug == 0)
    color = aces(color * 1.05);
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  fragColor = vec4(pow(max(color, 0.0), vec3(1.0 / 2.2)), 1.0);
}
