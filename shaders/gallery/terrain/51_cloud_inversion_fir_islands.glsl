#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-51-cloud-inversion-fir-islands
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Height-bounded inversion fog integration to terrain/canopy depth, montane fir island
// drainage geomorphology, and independent density vs. crown-coverage diagnostics derived originally.
precision highp float;
precision highp int;

// Temperature-inversion cloud sea flooding montane drainages beneath forested fir islands.
// Height-bounded stratocumulus fog integrates strictly to terrain and canopy depth while dense
// montane fir stands emerge on ridge spurs and vanish down incised drainages.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = baseline inversion lid (56.5m); > 0.5 = rising inversion lid (+5.5m)
uniform int uView;        // 0 = hero overlook, 1 = close mist shoreline & emerging firs, 2 = reverse across drainage
uniform int uCamMode;     // 0 = hero framing, 1 = close shoreline macro (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = golden dawn cross-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default dawn sun, 1 = high daylight, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = independent fog density vs. crown coverage, 2 = placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain traversal, 204-step fog integration, & extended fir proxy LOD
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
float hash3(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float n3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n00 = mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x);
  float n10 = mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x);
  float n01 = mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x);
  float n11 = mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x);
  return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}
const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
float fb3(vec2 p) {
  return 0.56 * n(p) + 0.29 * n(R * p * 2.04 + vec2(13.7, -5.2)) +
         0.15 * n(p * 4.17 - vec2(7.1, 11.3));
}
float fb(vec2 p) {
  return 0.52 * n(p) + 0.26 * n(R * p * 2.03 + vec2(17.1, -8.3)) +
         0.14 * n(p * 4.19 - vec2(8.3, 4.1)) + 0.08 * n(R * p * 8.37 + vec2(3.1, 9.7));
}
float ridge(vec2 p) {
  float v = 2.0 * fb(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.003);
}
// Broad-crested C2 montane massif multifractal (geologically plausible broad ridges, never sawtooth tips)
float mountainCrag(vec2 p) {
  float acc = 0.0;
  float amp = 0.55;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    float v = 1.0 - sqrt(s * s + 0.032);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(9.4, -6.2);
    amp *= 0.46;
  }
  return acc;
}

const float FAR = 1080.0;
const float SLOPE = 3.8;
const float HAZE = 880.0;
const float CELL = 4.65;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
const vec3 EYE     = vec3(-29., 27., -67.);
const vec3 LOOK    = vec3(46., 83., 96.);
const vec3 CLOSE   = vec3(31., 18., -1.);
const vec3 CLOOK   = vec3(62., -2., 44.);
const vec3 REVERSE = vec3(56.0, 18.0, 112.0);
const vec3 RLOOK   = vec3(-26.0, -10.0, -36.0);
// Low golden dawn sun skimming across the cloud sea from right-front-east
const vec3 SUN_DEF = vec3(0.667, 0.148, 0.91);

// Broad, connected montane ridge-and-spur islands separated by mist-flooded dendritic drainages,
// framed by sweeping broad-shouldered alpine massifs on BOTH forward (+Z) and reverse (-Z) horizons
// (zero isolated cones, pinched tips, or sawtooth skyline triangles!).
float height(vec2 p) {
  vec2 wp=p+vec2(10.*(n(p*.042)-.5),15.*(n(R*p*.026)-.5));
  float crest=wp.y-120.-.32*wp.x;
  float h=18.+52.*exp(-sq((wp.x+44.+.58*(wp.y+55.))/64.)-sq((wp.y+55.)/46.))+13.*exp(-sq((wp.x+25.)/27.)-sq((wp.y+63.)/22.));
  h+=22.*exp(-sq((wp.x+39.)/31.)-sq((wp.y+18.)/33.));
  h+=31.*exp(-sq((wp.x-79.)/58.)-sq((wp.y-37.)/32.));
  h+=exp(-sq(crest/49.))*(24.+27.*exp(-sq((wp.x-39.)/39.))+14.*exp(-sq((wp.x-99.)/25.))+36.*exp(-sq((wp.x+92.)/47.))-13.*exp(-sq((wp.x+5.+crest*.32)/16.)));
  // Oblique side drainage, resistant bedrock rib and apron below the prow.
  vec2 r=vec2(wp.x-.43*crest,crest);
  h-=9.*exp(-sq((r.x-61.)/15.)-sq((r.y+18.)/27.));
  h+=4.*exp(-sq((r.x-41.)/19.)-sq((r.y+12.)/34.))+19.*exp(-sq((r.x-29.)/26.)-sq((r.y+47.)/39.));
  h+=11.*exp(-sq((r.x-74.)/24.)-sq((r.y+37.)/33.));
  h+=36.*exp(-sq((wp.x+15.)/69.)-sq((wp.y-226.)/47.));
  h+=9.*exp(-sq((r.x-56.-r.y*.19)/23.)-sq((r.y+58.)/33.));
  h+=4.*n(wp*.056)+2.*n(R*p*.18);
  float joint=n(R*p*vec2(.29,.14));
  h+=band(43.,69.,h)*(2.25*band(.33,.67,joint)+.86*n(p*.57)-1.6);
  if(abs(p.y)>255.){
    vec2 m=p*vec2(.0035,.005);
    h+=band(255.,490.,abs(p.y))*(26.+44.*mountainCrag(m)+29.*n(m*.82)+9.*ridge(m*2.3)+36.*exp(-sq((p.x+124.)/162.))-29.*exp(-sq((p.x-169.)/142.))+band(520.,755.,abs(p.y))*(27.+89.*n(m*.7)+35.*ridge(m*.83)));
  }
  return h;
}

float terrainSlope(vec2 q) {
  float d = 3.5;
  float hx = height(q + vec2(d, 0.0)) - height(q - vec2(d, 0.0));
  float hz = height(q + vec2(0.0, d)) - height(q - vec2(0.0, d));
  return length(vec2(hx, hz)) / (2.0 * d);
}

// Inversion lid height field (sculpted stratocumulus billow pillows with cyclic harmonic drift).
float inversionLid(vec2 q, float baseLid, float windWave) {
  float s1 = sin(windWave), c1 = cos(windWave);
  // The stable cold pool is stretched along the drainage. Entrained air
  // roughens its exposed margins and leaves quiet patches in the lee.
  vec2 d=vec2(1.18*s1+.33*c1,.79*c1);
  vec2 sh=R*(q+d);
  float shear=fb3(sh*.023+2.);
  sh.y+=18.*(shear-.5);
  float bank=fb3(sh*vec2(.009,.028)+vec2(7.,1.));
  float ripple=fb3(sh*vec2(.046,.107)-4.);
  float wave=13.*(bank-.47)+3.8*(shear-.5)+
             mix(1.7,6.6,band(.31,.71,shear))*(ripple-.5);
  return baseLid + wave;
}

// Height-bounded inversion fog density at world point p.
// Sharp thermal capping inversion top + sculpted stratocumulus pillows + valley drainage pooling.
float fogDensity(vec3 p, float baseLid, float windWave, float terrainH) {
  float lid = inversionLid(p.xz, baseLid, windWave);
  float belowLid = lid - p.y;
  if (belowLid < -4.) return 0.0;

  // Wisps of clear air entrained into the cap, strongest on its downwind edge.
  float s1=sin(windWave),c1=cos(windWave);
  vec3 eddy=p*vec3(.31,.53,.41)-vec3(.38*s1,.18*c1,.21*c1);
  float fray=n3(eddy+.72*n3(eddy*.51))-.5;
  float topProfile = band(-3., 1.85, belowLid+fray*3.2);
  float agl = p.y - terrainH;
  float groundContact = band(-0.6, 1.5, agl);

  // Overlapping parcels advected east. The inactive parcel resets at zero weight.
  float f=windWave/TAU,g=fract(f+.5);
  vec3 q=p*vec3(.084,.185,.146)+.79*n3(p*.084)+.34*n3(p*.19);
  vec3 flow=vec3(.94,.14,-.24);
  float blend=.5-.5*cos(windWave);
  vec3 qa=q-f*flow,qb=q-g*flow+9.;
  float lod=1.-band(45.,195.,length(p.xz));
  float a=n3(qa)+.56*mix(.5,n3(qa*2.22),.28+.72*lod)+.28*mix(.5,n3(qa*4.7),lod);
  float b=n3(qb)+.56*mix(.5,n3(qb*2.22),.28+.72*lod)+.28*mix(.5,n3(qb*4.7),lod);
  float cloudCell=mix(b,a,blend)/1.84;
  float depthMix = band(0.8, 7.5, belowLid);
  float wispyTop = band(.39,.69, cloudCell + 0.31 * depthMix);
  float drainagePool = 1.0 + 0.85 * (1.-band(baseLid-14.,baseLid+1.5,terrainH));

  return topProfile * groundContact * wispyTop * drainagePool * 0.208;
}

// Integrate height-bounded inversion fog strictly over [tNear, min(tFar, tStop)].
// Returns rgb = in-scattered light, a = transmittance T = exp(-tau), plus outTau for diagnostics.
vec4 integrateInversionFog(vec3 eye, vec3 v, float tStop, vec3 sun, vec3 sunCol, vec3 skyAmb,
                           float baseLid, float windWave, int lightMode, out float outTau) {
  outTau = 0.0;
  float ceilY = baseLid + 13.;
  float floorY = 6.;

  float tNear = 0.5;
  float tFar = min(tStop, FAR);
  if (abs(v.y) > 1e-5) {
    float tA = (ceilY - eye.y) / v.y;
    float tB = (floorY - eye.y) / v.y;
    tNear = max(tNear, min(tA, tB));
    tFar  = min(tFar, max(tA, tB));
  } else {
    if (eye.y > ceilY || eye.y < floorY) return vec4(0.0, 0.0, 0.0, 1.0);
  }
  if (tFar <= tNear) return vec4(0.0, 0.0, 0.0, 1.0);

  // Dual-lobe Henyey-Greenstein phase for glowing silver-gold dawn cloud sea
  float cosT = dot(v, sun);
  float g1 = 0.60;
  float hg1 = (1.0 - g1 * g1) / (4.0 * PI * pow(max(1.0 + g1 * g1 - 2.0 * g1 * cosT, 0.02), 1.5));
  float g2 = -0.22;
  float hg2 = (1.0 - g2 * g2) / (4.0 * PI * pow(max(1.0 + g2 * g2 - 2.0 * g2 * cosT, 0.05), 1.5));
  float phaseHG = mix(hg2, hg1, 0.72) * 2.5 + 0.44;

  int steps = uReference ? 204 : 176;

  float T = 1.0;
  vec3 lightAcc = vec3(0.0);
  float tauAcc = 0.0;

  // Physically grounded stratocumulus scatter: warm silver-pewter/violet troughs (never neon blue!)
  // transitioning to luminous dawn cream-gold on sunlit cloud pillows.
  vec3 coolTrough = (lightMode == 1) ? vec3(0.38) : vec3(.48,.465,.437);
  vec3 warmTop    = (lightMode == 1) ? vec3(0.96) : (lightMode == 3 ? vec3(1.52, 1.02, 0.68) : vec3(1.28, 1.08, .91));

  float tCur = tNear;
  for (int i = 0; i < 204; i++) {
    if (i >= steps || tCur >= tFar || T < 0.02) break;

    float dt=min(tFar-tCur,(uReference?.84:1.)*min(9.,.5+.006*tCur));
    float tm=tCur+.5*dt;
    tCur+=dt;
    vec3 p = eye + v * tm;
    float h = height(p.xz);
    float d = fogDensity(p, baseLid, windWave, h);
    if (d > 1e-4) {
      float stepTau = d * dt;
      tauAcc += stepTau;

      // Two-tap directional sunlight self-shadowing across stratocumulus pillows
      float dSun1 = fogDensity(p + sun * 3.5, baseLid, windWave, h);
      float dSun2 = fogDensity(p + sun * 10., baseLid, windWave, h);
      float cloudBeer = exp(-(dSun1 * 7.0 + dSun2 * 5.0));

      // Smooth soft-penumbra mountain-island shadow cast gently across the cloud sea
      float islandShadow = 1.0;
      for (int sIdx = 1; sIdx <= 4; sIdx++) {
        float sd = float(sIdx*sIdx) * 7.5;
        vec3 pM = p + sun * sd;
        float clearH = pM.y - height(pM.xz);
        islandShadow = min(islandShadow, sat(0.5 + (clearH-6.) / (7. + sd * .125)));
      }
      islandShadow = mix(0.036, 1.0, islandShadow);

      float lidFrac = sat(1.0 - (baseLid + 4.5 - p.y) / 11.5);
      float powder = 1.0 - exp(-stepTau * 4.8);
      float sunVis = cloudBeer * islandShadow * (0.23 + 0.77 * lidFrac);

      // Subtle warm sky-scattered ambient fills cloud valleys realistically (eliminates baby-blue tint)
      vec3 ambFill = coolTrough * mix(skyAmb * 1.9, vec3(0.42, 0.40, 0.44), lightMode == 1 ? 1.0 : 0.45);
      vec3 scatter = mix(ambFill,
                         warmTop * sunCol * (0.30 + 0.60 * phaseHG),
                         sat(sunVis * (0.8 + 0.2 * powder)));
      float stepT = exp(-stepTau);
      lightAcc += T * scatter * (1.0 - stepT);
      T *= stepT;
    }
  }
  outTau = tauAcc;
  return vec4(lightAcc, T);
}

// Montane forest island ground materials: fractured dark basalt/granite ledges, mossy needle duff,
// shoreline condensation darkening, and alpine snow dusting on far horizon peaks.
vec3 terrainMaterial(vec3 p, vec3 N, float px, float baseLid) {
  vec2 q = p.xz;
  float y = p.y;
  float macro = fb(q * 0.050 + vec2(2.1, -1.7));
  float fine=.6*n3(p*.71)+.4*n3(p*3.6);
  float rck   = ridge(q * 0.24 + vec2(1.1, 2.8));

  vec3 rockDark  = vec3(0.065, 0.072, 0.088);
  vec3 rockLight = vec3(.39,.32,.26);
  float strata=n3(p*vec3(.35,.71,.38)+.55*macro);
  float crevice  = band(0.64, 0.88, ridge(q * 0.36 + vec2(2.3, -1.9)));
  vec3 rock = mix(rockDark, rockLight, 0.04 + 0.64 * fine + 0.12 * rck + 0.34 * strata);
  rock *= mix(1.0, 0.54, crevice);

  // Rich damp montane moss, bracken fern & deep evergreen needle duff
  vec3 moss = mix(vec3(0.028, 0.078, 0.036), vec3(0.105, 0.148, 0.052), fine);
  vec3 duff = mix(vec3(0.078, 0.058, 0.036), vec3(0.15, 0.108, 0.056), macro);
  vec3 floorCol = mix(duff, moss, band(0.28, 0.70, macro));

  // Mist-soaked shoreline condensation darkening right near the inversion interface
  float mistWet = exp(-sq((y - baseLid) / 9.5));
  floorCol *= mix(1.0, 0.62, mistWet);

  // Exposed rocky outcrops on steep island cliffs + slope-dependent scree aprons below upper cliffs
  float screeZone = band(68.0, 96.0, y) * (1.0 - band(118.0, 145.0, y)) *
                    band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 screeCol = mix(vec3(0.18, 0.175, 0.165), vec3(0.32, 0.305, 0.285), fine);
  rock = mix(rock, screeCol, screeZone * 0.72);
  float vegMask = band(0.52, 0.86, N.y) * (1.0 - band(90.0, 118.0, y)) * (1.0 - 0.50 * band(0.62, 0.86, rck));
  vec3 col = mix(rock, floorCol, vegMask * 0.88);

  if(abs(q.y)>255.) col=mix(col,vec3(.044,.067,.082),.83*band(255.,430.,abs(q.y)));
  float farSnow = band(179.0, 232.0, y) * band(0.56, 0.84, N.y + 0.16 * (macro - 0.5));
  col = mix(col, vec3(0.84, 0.88, 0.94), farSnow * 0.88);
  return col;
}

vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(.075,.265,.56);
  vec3 horizon = vec3(1.25, .83, .49);
  vec3 sunGlow = vec3(1.4, .66, .29);

  if (lightMode == 1) {
    zenith = vec3(0.14);
    horizon = vec3(0.76);
    sunGlow = vec3(0.28);
  } else if (lightMode == 2) {
    zenith = vec3(0.042, 0.11, 0.28);
    horizon = vec3(0.84, 0.58, 0.42);
    sunGlow = vec3(1.12, 0.48, 0.16);
  } else if (lightMode == 3) {
    zenith = vec3(0.052, 0.13, 0.32);
    horizon = vec3(0.88, 0.66, 0.46);
    sunGlow = vec3(1.22, 0.58, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y*2.9), 0.54));
  c += sunGlow * pow(s, 4.5) * (1.0 - 0.55 * sat(y));

  float wAng = TAU * phase;
  vec2 q = v.xz / (y + 0.085) + vec2(0.12 * sin(wAng), 0.08 * cos(wAng));
  vec2 qw = R * q * vec2(0.65, 1.35) + vec2(32.0, 9.0);
  float cl = 0.62 * fb(qw * 0.68) + 0.26 * fb(qw * 2.2 + vec2(4.1, -2.2)) + 0.12 * n(qw * 7.2);
  float vapor = band(0.52, 0.78, cl) * band(0.02, 0.22, y);
  vec3 cCol = (lightMode == 1) ? vec3(0.82) : mix(vec3(0.54, 0.52, 0.64), vec3(1.34, 0.96, 0.68), sat(0.4 + 0.6 * pow(s, 2.0)));
  c = mix(c, cCol, vapor * 0.64);

  vec3 discCol = (lightMode == 1) ? vec3(1.6) : vec3(2.8, 2.0, 1.3);
  c += sunGlow * 1.45 * pow(s, 48.0)+sunGlow*1.95*pow(s,430.) + discCol * band(0.999984, 0.999994, s);
  return c;
}

void firTrunk(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol, float baseH,
              inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
              inout float occl, inout float hitRootH, inout float crownCov) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0.0 || abs(a) < 1e-6) return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= t || y < 0.0 || y > L) return;

  vec3 az = normalize(ox + dx * at + vec3(1e-6));
  vec3 pos = o + v * at;
  float ang = atan(az.z, az.x);
  vec2 rings = vec2(ang * 16.0, pos.y * 0.45);
  float furrow = band(0.36, 0.66, 0.62 * n(rings) + 0.38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * 3.6);
  pigment = barkCol * (0.36 + 0.76 * furrow + 0.18 * n(pos.xy * 4.0 + pos.z));
  occl = 0.52 + 0.48 * furrow;
  matId = 1;
  hitRootH = baseH;
  crownCov = sat(crownCov + 0.95);
  t = at;
}

struct FirSpec {
  vec2 root;
  float baseH;
  float height;
  float width;
  float seed;
  bool valid;
};

FirSpec evalFirCell(vec2 id) {
  FirSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(23.1, 59.7));
  float seed = hash(id + vec2(81.3, 14.9));
  vec2 root = (id + 0.08 + 0.84 * rnd) * CELL;

  // Keep camera overlooks open without blocking foreground sightlines
  float camClear = band(12.0, 18.0, length(root - EYE.xz)) *
                   band(7.5, 12.5, length(root - CLOSE.xz)) *
                   band(10.0, 16.0, length(root - REVERSE.xz));
  if (camClear < 0.15) return s;

  float h0 = height(root);
  // Dense montane fir belt spanning WELL BELOW and ABOVE INV_TOP (32..100m) across every drainage!
  if (h0 < 32.0 || h0 > 100.0) return s;

  float sl = terrainSlope(root);
  if (sl > 1.85) return s;

  float stand = fb3(root * 0.026 + vec2(4.2, -1.9));
  float scar=band(.45,.73,n(R*root*vec2(.032,.078)+8.))*band(.3,1.2,sl);
  float prob = (1.-.86*scar)*(.52 + .53 * band(0.20, 0.66, stand)) *
               band(32.0, 40.0, h0) * (1.0 - band(90.0, 100.0, h0)) *
               (1.0 - band(1.0, 1.58, sl)) * camClear;
  if (hash(id + vec2(47.3, 93.1)) >= prob) return s;

  float shelter=n(root*.052+15.);
  float age=band(.24,.82,.65*stand+.35*shelter);
  float exposure=band(.51,1.5,sl)*band(47.,83.,h0);
  if(shelter<.17 && seed<.65)return s;
  // Lush tall montane alpine firs: 11..21m tall with full conical tiered crowns
  float h = (10.5 + 10.5 * sq(seed)) * (0.80 + 0.26 * band(34.0, 68.0, h0));
  float w = (2.6 + 1.35 * seed) * (0.86 + 0.22 * stand);

  s.root = root;
  s.baseH = h0;
  s.height=h*(.67+.55*age-.29*exposure-.19*scar)*(.84+.28*hash(id-43.));
  s.width=min(3.68,w*(.48+.52*hash(id+9.)+.32*age-.25*exposure));
  s.seed = seed;
  s.valid = true;
  return s;
}

void visitFirCell(vec3 o, vec3 v, vec2 id, float windWave, float maxDist,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout float hitRootH, inout float crownCov) {
  vec2 cellC = (id + 0.5) * CELL;
  vec2 relC = cellC - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.72;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || length(relC) > maxDist) return;

  FirSpec s = evalFirCell(id);
  if (!s.valid) return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.14 + 0.7 || max(lowY, highY) < s.baseH - 0.8) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  float sway = (0.004 + 0.008 * s.seed) * sin(windWave + s.root.x * 0.08 + s.root.y * 0.06);
  vec3 tip = origin + vec3((s.seed - 0.5) * 1.22 + sway + .79*band(56.,80.,s.baseH)*n(s.root*.047), s.height, (hash(id + 5.0) - 0.5) * 0.91 + sway * 0.5);

  vec3 barkCol = vec3(0.095, 0.068, 0.052);
  vec3 needleCol = mix(vec3(0.014, 0.038, 0.034), vec3(0.042, 0.066, 0.044), s.seed);

  firTrunk(o, v, origin - vec3(0.0, 0.55, 0.0), tip, 0.045 + 0.008 * s.height, 0.020,
           barkCol, s.baseH, t, norm, pigment, matId, occl, hitRootH, crownCov);


  // Intersect a leaning cylinder, then resolve branch fans in stem space.
  vec2 lean=(tip.xz-origin.xz)/s.height;
  vec2 a=o.xz-origin.xz-lean*(o.y-origin.y), b=v.xz-lean*v.y;
  float mid=-dot(a,b)/max(dot(b,b),1.e-7);
  vec2 offset=a+b*mid;
  float chord=s.width*s.width-dot(offset,offset);
  if(chord<=0.)return;
  float span=sqrt(chord/max(dot(b,b),1.e-7));
  float st=max(.02,mid-span), en=min(mid+span,t);
  float stride=max(.035,(en-st)/53.);
  float skirt=.06+.34*hash(id+45.)+.11*band(56.,85.,s.baseH);
  float ragged=n(s.root*.089);
  for(int i=0;i<54;i++){
    float at=st+float(i)*stride;
    if(at>=en)break;
    float y=o.y-origin.y+at*v.y;
    float u=(y/s.height-skirt)/(1.-skirt);
    if(u<0.||u>1.)continue;
    vec2 r=a+b*at;
    float rad=length(r);
    float width=s.width*(.019+.96*pow(max(.0,1.-u),.71+.36*s.seed))*(.56+.44*band(.0,.18,u));
    if(rad>width)continue;
    float level=y+rad*(.35+.42*ragged-.66*u)-.16*rad*rad/s.width;
    float az=atan(r.y,r.x+.00001);
    float whorl=level*(1.04+.66*s.seed)+s.seed*31.+.29*sin(3.*az+level)+.22*sin(5.*az-level*.73)+.69*n(vec2(level*.83,s.seed*35.));
    float fan=n3(vec3(cos(az)*2.9,sin(az)*2.9,level*1.42)+s.seed*24.);
    float spray=n3(vec3(r*5.1,level*9.)+s.seed*77.);
    float tuft=n3(vec3(r*14.,level*20.)+s.seed*17.);
    float loss=band(.41,.76,ragged)*band(.12,.47,r.x)*(.31+.65*n(s.root+y*.37));
    float fanAxis=cos(az*floor(5.+5.*s.seed)+s.seed*71.+floor(whorl+.5)*2.4);
    float whorlMask=band(-.68,.94,cos(whorl*TAU+.88*fan));
    float reach=.17-loss+.37*fan+(.19+.19*fanAxis)*whorlMask+.125*whorlMask
                +.70*(spray-.5)+.63*(tuft-.5);
    if(rad>width*reach)continue;
    norm=normalize(vec3(r.x,.15+rad*(.33+.45*sin(whorl*TAU)),r.y)+.65*vec3(spray-.5,tuft-.5,fan-.5));
    pigment=needleCol*(.65+tuft*.45+u*.21)*(.93+.89*spray)*mix(vec3(.73,.95,1.12),vec3(1.32,1.02,.79),ragged);
    occl=.45+.32*u+.35*rad/width;
    t=at; matId=2;hitRootH=s.baseH;crownCov=1.;return;
  }
}

bool traceFirs(vec3 o, vec3 v, float limit, float windWave, float maxDist,
               out float t, out vec3 norm, out vec3 pigment, out int matId,
               out float occl, out float hitRootH, out float crownCov) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitRootH = 0.0;
  crownCov = 0.0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitFirCell(o, v, id + vec2(float(k), float(j)), windWave, maxDist,
                   t, norm, pigment, matId, occl, hitRootH, crownCov);
    }
  }

  int maxSteps = uReference ? 105 : 96;
  for (int j = 0; j < 105; j++) {
    if (j >= maxSteps) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxDist)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitFirCell(o, v, id + vec2(sg.x, float(k)), windWave, maxDist,
                     t, norm, pigment, matId, occl, hitRootH, crownCov);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitFirCell(o, v, id + vec2(float(k), sg.y), windWave, maxDist,
                     t, norm, pigment, matId, occl, hitRootH, crownCov);
      }
    }
  }
  return t < limit;
}

// Continuous distant fir canopy coverage field on ridge islands beyond DDA proxy range (> 210m)
float distantCanopyCoverage(vec2 q, float h, vec3 N) {
  float belt = band(27.0, 36.0, h) * (1.0 - band(84.0, 98.0, h));
  float slopeOk = band(0.52, 0.86, N.y);
  float stand = 0.62 + 0.38 * band(0.20, 0.70, fb3(q * 0.026 + vec2(4.2, -1.9)));
  float crowns = band(0.20, 0.76, fb3(q * 0.28 + vec2(1.7, -3.4)));
  return sat(belt * slopeOk * stand * (0.62 + 0.38 * crowns));
}

// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT)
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

vec3 sampleScene(vec2 pixel) {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float baseLid = 56.5 + 5.5 * sat(uOpen);

  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;

  vec3 eye = EYE;
  vec3 look = LOOK;
  if (effView == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (effView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }

  bool customCam = length(uEye - uTarget) > 0.001;
  if (customCam) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    // Keep macro close-up cleanly perched above the mist shoreline looking over emerging crowns
    if (effView == 1) {
      eye.y = max(eye.y, baseLid + 19.);
      look.y = baseLid + 2.5;
    } else {
      if(effView==2) look.y += height(look.xz);
    }
  }

  vec3 f = normalize(look - eye);
  vec3 worldUp = abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
  vec3 right = normalize(cross(worldUp, f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) {
    eye.y = max(eye.y, height(eye.xz) + 1.8);
  }

  vec2 uv = (2.0 * pixel - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(f + (effView==1?.31:.365) * (uv.x * right + uv.y * up));

  int effLightMode = uLightMode;
  vec3 sun = SUN_DEF;
  if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sun = vec3(0.92, 0.14, -0.36);
  } else if (effLightMode == 3) {
    sun = vec3(0.24, 0.18, 0.95);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(0.32, 0.85, 0.42);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.35, 1.62, 1.04);
  vec3 skyAmb    = vec3(0.26, 0.39, 0.55);
  vec3 bounceCol = vec3(0.26, 0.24, 0.22);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.55, 1.44, 0.78);
    skyAmb = vec3(0.19, 0.28, 0.48);
    bounceCol = vec3(0.24, 0.19, 0.16);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.65, 1.56, 0.84);
    skyAmb = vec3(0.24, 0.33, 0.52);
    bounceCol = vec3(0.28, 0.22, 0.18);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 300.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = uReference ? 640 : 400;
  float slopeK = uReference ? SLOPE * 1.45 : SLOPE;
  for (int i = 0; i < 640; i++) {
    if (i >= maxTerrainSteps) break;
    steps = i;
    if (t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minS = (uReference ? 0.55 : 1.0) * max(0.022, t * (i < 170 ? 0.0022 : 0.0058));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);
  float distCov = 0.0;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
    solidT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    p.y = ground;
    terrainP = p;

    float footprint = max(0.0002, t / max(uResolution.y, 1.0));
    float e = max(0.018, footprint * 0.74);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    vec3 albedo = terrainMaterial(p, normal, footprint, baseLid);

    // Distant montane fir canopy cover on far islands beyond DDA cutoff (> 225m)
    float dCov = distantCanopyCoverage(q, ground, normal);
    float farBlend = band(185.0, 255.0, t);
    distCov = dCov * farBlend;
    vec3 farFirCol = mix(vec3(0.015, 0.050, 0.042), vec3(0.042, 0.082, 0.054), fb3(q * 0.16));
    albedo = mix(albedo, farFirCol, distCov * 0.90);

    // Crisp multi-scale rock/moss micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.30);
    float fade2 = 1.0 - band(0.03, 0.28, footprint / 0.09);
    vec2 b1 = (q+p.y*vec2(.49,.73)) * 3.4;
    vec2 b2 = R * (q+p.y*vec2(.78,-.53)) * 13.0;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)), 0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)), 0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.48 * microN1 + fade2 * 0.36 * microN2);
    albedo *= 0.82 + 0.32 * mix(0.5, fb3(q * 2.4), fade1) + 0.12 * (n(q * 18.0) - 0.5) * fade2;

    // Fracture relief follows the rock in three dimensions even on the steep face.
    float rockMask=(1.-band(.47,.82,terrainN.y))*(1.-band(225.,390.,t));
    if(rockMask>.01){
      vec3 rp=p*vec3(.87,1.58,1.12);
      rp.x+=rp.y*.24;
      vec3 dd=vec3(.17,0.,0.);
      vec3 grad=vec3(n3(rp+dd.xyy)-n3(rp-dd.xyy),
                     n3(rp+dd.yxy)-n3(rp-dd.yxy),
                     n3(rp+dd.yyx)-n3(rp-dd.yyx));
      normal=normalize(normal+rockMask*grad*2.25);
      float seam=abs(n3(rp*.56)-.49);
      albedo*=mix(1.,(.64+.46*band(.0,.085,seam))*(.65+.71*n3(rp*2.8)),rockMask);
    }
    float vis = 1.0;
    float reach = 0.24;
    for (int i = 0; i < 44; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.05 + reach * 0.055)));
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.56, reach * 0.10 + 0.06, reach * 0.26 + 0.55);
    }

    if (vis > 0.05 && t < 185.0 && ground > baseLid - 6.0) {
      float st, socc, srh, scov;
      vec3 sn, sc;
      int smat;
      if (traceFirs(p + normal * max(0.10, e * 0.7), sun, 42.0, windWave, 44.0,
                    st, sn, sc, smat, socc, srh, scov)) {
        vis *= 0.22;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    float seaBounce = exp(-max(0.0, ground - baseLid) * 0.045) * (0.45 - 0.35 * normal.y);
    vec3 seaBounceCol = (effLightMode == 1) ? vec3(0.24) : vec3(0.32, 0.28, 0.26);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 seaBounceCol * seaBounce +
                 sunCol * nd * vis;
    color = albedo * illum;

    // Elevation-attenuated atmospheric depth above inversion sea: preserves crisp sunlit distant peak forms!
    float altAtten = exp(-max(0.0, ground - baseLid) * 0.012);
    float haze = mix(.54,1.25,band(285.,850.,t))*(1.0 - exp(-t / (HAZE * 1.15))) * (0.80 + 0.42 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.58) : vec3(.125,.23,.34),
                      sky(vec3(v.x, 0.03, v.z), sun, effLightMode, phase) * 0.54, 0.16);
    float glare=pow(sat(dot(v,sun)),27.);
    color = mix(color, fogCol, sat(haze));
    color+=sunCol*glare*(.009+.31*band(250.,900.,solidT));
  }

  // Trace deterministic 3D DDA montane fir proxies in front of terrain hit
  float firMaxDist = uReference ? 319.0 : 301.0;
  float firT, firOccl = 1.0, firRootH = 0.0, nearCrownCov = 0.0;
  vec3 firN, firC;
  int firMat = 1;
  bool firHit = traceFirs(eye, v, solidT, windWave, firMaxDist,
                          firT, firN, firC, firMat, firOccl, firRootH, nearCrownCov);

  vec3 hitPos = terrainP;
  if (firHit) {
    solidT = firT;
    vec3 pos = eye + v * firT;
    hitPos = pos;
    float nd = dot(firN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.30) / 1.30);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.25;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if (shadow > 0.25 && firT < 155.0) {
      float st, socc, srh, scov;
      vec3 sn, sc;
      int smat;
      if (traceFirs(pos + firN * 0.08 + sun * 0.14, sun, 24.0, windWave, 26.0,
                    st, sn, sc, smat, socc, srh, scov)) {
        shadow *= 0.49;
      }
    }

    float backScatter = pow(sat(dot(v,sun)), 6.) * (firMat == 2 ? .62*band(.64,1.12,firOccl) : .035);
    float seaBounce = exp(-max(0.0, pos.y - baseLid) * 0.065);
    vec3 seaTint = (effLightMode == 1) ? vec3(0.22) : vec3(0.32, 0.27, 0.24);
    vec3 amb = skyAmb * (0.54 + 0.46 * firN.y) * firOccl +
               bounceCol * (0.50 - 0.50 * firN.y) * 0.68 +
               seaTint * seaBounce * 0.55;
    float dTerm = (firMat == 2) ? wrapDiff : diff;
    color = firC * (amb + shadow * sunCol * (0.083 + 1.77 * dTerm + backScatter) * firOccl);

    float altAtten = exp(-max(0.0, pos.y - baseLid) * 0.012);
    float haze = .54*(1.0 - exp(-firT / (HAZE * 1.15))) * (0.80 + 0.42 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.58) : vec3(.125,.23,.34),
                      sky(vec3(v.x, 0.03, v.z), sun, effLightMode, phase) * 0.54, 0.16);
    float glare=pow(sat(dot(v,sun)),27.);
    color = mix(color, fogCol, sat(haze));
    color+=sunCol*glare*(.009+.31*band(250.,900.,solidT));
  }

  // Integrate height-bounded inversion cloud sea strictly up to solidT = min(terrainT, firT)
  float fogTau = 0.0;
  vec4 invFog = integrateInversionFog(eye, v, solidT, sun, sunCol, skyAmb,
                                      baseLid, windWave, effLightMode, fogTau);
  float fogOpacity = 1.0 - invFog.a;
  color = color * invFog.a + invFog.rgb;

  float totalCrownCov = sat(max(nearCrownCov, distCov));

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: INDEPENDENT Fog Optical Density vs. Fir Crown Coverage Diagnostic.
    vec3 bg = vec3(0.05, 0.07, 0.11);
    vec3 fogDiag = mix(bg, vec3(0.06, 0.74, 0.96), pow(sat(fogOpacity), 0.78));
    float isoTau = 0.0;
    isoTau = max(isoTau, 1.0 - band(0.04, 0.11, abs(fogTau - 0.5)));
    isoTau = max(isoTau, 1.0 - band(0.06, 0.16, abs(fogTau - 1.5)));
    isoTau = max(isoTau, 1.0 - band(0.10, 0.24, abs(fogTau - 3.0)));
    fogDiag = mix(fogDiag, vec3(0.95, 0.98, 1.0), isoTau * 0.72 * band(0.05, 0.25, fogOpacity));

    float surfY = firHit ? hitPos.y : (hit ? terrainP.y : 999.0);
    bool submerged = (surfY <= baseLid + 0.5);
    vec3 crownCol = submerged ? vec3(0.22, 0.95, 0.42) : vec3(0.98, 0.48, 0.12);
    if (hit && !firHit) {
      float rel = 0.12 + 0.18 * sat(terrainN.y);
      fogDiag = max(fogDiag, vec3(rel, rel * 0.96, rel * 1.05));
    }
    color = mix(fogDiag, mix(fogDiag * 0.45 + crownCol * 0.75, crownCol, submerged ? 0.58 : 0.88),
                totalCrownCov * (submerged ? 0.85 : 0.94));

    if (hit || firHit) {
      float lidLine = 1.0 - band(0.30, 0.85, abs(surfY - baseLid));
      color = mix(color, vec3(1.0, 0.90, 0.18), lidLine * 0.92);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    if (firHit) {
      vec3 idCol = (firMat == 1) ? vec3(0.76, 0.42, 0.18)
                                 : (hitPos.y > baseLid ? vec3(0.18, 0.86, 0.34) : vec3(0.14, 0.82, 0.78));
      color = idCol * (0.45 + 0.55 * sat(firN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      FirSpec fs = evalFirCell(cid);
      float rootRing = 0.0;
      if (fs.valid) {
        float rd = length(terrainP.xz - fs.root);
        rootRing = 1.0 - band(0.24, 0.44, abs(rd - 0.72));
      }
      vec3 landBand = (terrainP.y < baseLid) ? vec3(0.14, 0.34, 0.72) : vec3(0.42, 0.52, 0.36);
      if (distCov > 0.25) landBand = mix(landBand, vec3(0.74, 0.28, 0.76), distCov);
      float stepLoad = float(steps) / float(maxTerrainSteps);
      color = landBand * (0.50 + 0.50 * sat(terrainN.y)) + vec3(stepLoad * 0.35, 0.0, 0.0);
      color = mix(color, vec3(0.95), gridEdge * 0.42 * (1.0 - band(100.0, 235.0, solidT)));
      color = mix(color, vec3(1.0, 0.24, 0.10), rootRing * 0.90);
      float lidLine = 1.0 - band(0.30, 0.80, abs(terrainP.y - baseLid));
      color = mix(color, vec3(1.0, 0.92, 0.22), lidLine * 0.85);
    } else {
      color = vec3(0.08, 0.10, 0.14);
    }
  }

  if (uDebug == 0) {
    color = aces(color * 1.10);
  }
  color = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (effLightMode == 1 && uDebug == 0) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  return color;
}

void main(){
  vec3 c=vec3(0.);
  for(int i=0;i<2;i++){
    c+=sampleScene(gl_FragCoord.xy+(float(i)-.5)*vec2(.47,-.56));
  }
  fragColor=vec4(.5*c,1.);
}
