#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-23-redwood-ravine
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Summer coastal redwoods flanking a mossy bedrock cascade in humid Pacific light.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode, uLightMode;
float phase;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .52 * n(p) + .26 * n(R * p * 2.03 + 17.1) + .14 * n(p * 4.17 - 8.3) +
         .08 * n(R * p * 8.41 + 3.7);
}
float fb3(vec2 p) {
  return .58 * n(p) + .28 * n(R * p * 2.07 + 11.4) + .14 * n(p * 4.21 - 5.2);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

// Fast angular fractured boulder relief (2x2 jittered Voronoi, only evaluated on near banks).
float boulder(vec2 p, float scale) {
  vec2 g = R * p / scale;
  vec2 id = floor(g), f = fract(g);
  float d1 = 8., d2 = 8., h = 0.;
  for (int j = 0; j <= 1; j++) {
    for (int i = 0; i <= 1; i++) {
      vec2 o = vec2(float(i), float(j)) - step(f, vec2(.5));
      vec2 r = o + .18 + .64 * hash2(id + o) - f;
      float d = dot(r, r);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        h = hash(id + o + 7.3);
      } else if (d < d2) {
        d2 = d;
      }
    }
  }
  float edge = sqrt(d2) - sqrt(d1);
  float dome = max(0., 1. - d1 * (1.88+.78*h));
  float crag = .74 + .26 * ridge(p * (2.4 / scale) + h * 9.);
  return band(.03, .40, edge) * min(.78+.31*h,pow(dome,.42+.58*h)) * crag * (.45 + .55 * h);
}

const float UNIT = 4.0, FAR = 320.0, SLOPE = 5.2, HAZE = 82.0;
const vec3 EYE = vec3(-2.79, 1.95, -14.6);
const vec3 LOOK = vec3(1.1, .65, 22.0);
const vec3 CLOSE = vec3(-3.9, 1.15, -11.5);
const vec3 CLOOK = vec3(0.6, 2.0, 12.0);
const vec3 REVERSE = vec3(8.5, 8.8, 36.0);
const vec3 RLOOK = vec3(-1.2, 2.4, -9.0);
// Cross-backlit coastal sun slicing diagonally across the waterfall, mossy log, and trunks.
const vec3 SUN = vec3(-0.62, 0.52, 0.58);

float axis(vec2 p) { return 2.6 * sin(.135 * p.y) + 1.6 * sin(.068 * p.y + .55); }
float channel(vec2 p) { return abs(p.x - axis(p)); }
float thalweg(vec2 p) {
  // Clamped: the sun-shadow march samples kilometres away, where tanh overflows on some backends.
  if(p.y>7.6 || (p.y<2.8 && p.y>-9.7) || p.y< -13.3)
    return 1.75*tanh(clamp(p.y*.055,-10.,10.))+3.85*step(7.6,p.y)+1.05*step(-9.7,p.y);
  return 1.75 * tanh(clamp(p.y * .055, -10., 10.)) + 2.44 * band(5.04,6.57,p.y+.41*sin(p.x*2.)+.17*sin(p.x*4.5)+.32*(fb3(p*2.)-.5)) +
         1.41 * band(3.56,4.63,p.y-.24*sin(p.x*3.6)+.43*(fb3(p*2.7)-.5)) +
         1.05 * band(-12.55,-10.4,p.y+.42*(fb3(p*1.8)-.5)+.26*sin(p.x*4.));
}

float bedrock(vec2 p) {
  float d = channel(p) * (1.-.22*exp(-sq((p.y-4.)/4.)));
  float side = band(.75, 19., d);
  float shelf = .38 * sin(thalweg(p) * 2.2 + fb3(p * .14) * 3.5) * band(1.8, 9., d);
  float bankMask = band(.45, 3.6, d) * (1. - band(7.5, 16., d));
  float rockLarge = 0., rockMed = 0.;
  // Debris fans follow breaks in the resistant beds. Separate size
  // populations and allow the colluvial mantle to bury older blocks.
  float fan=band(.32,.71,n(p*.224+3.4)+.24*(n(p*.74)-.5));
  float exposed=band(.9,3.8,d);
  vec2 folded=p+exposed*(vec2(.55,-.87)*(n(p*.39)-.48)+vec2(.13,.34)*(n(p*.95)-.4));
  if (d < 15.5 && p.y > -26. && p.y < 52.) {
    rockLarge=boulder(folded,2.35)*(.28+.81*bankMask*fan)*mix(1.,.4+.74*fan,exposed);
    rockLarge+=bankMask*(1.-fan)*.87*ridge(folded*vec2(.42,.19));
    rockMed=boulder(folded+vec2(3.1,-1.7),.85)*(.16+.26*bankMask)*mix(1.,.19+fan,exposed);
  }
  float ridgeBack = 24. * band(48., 112., p.y) * (.55 + .45 * fb(p * .022));
  // Erosion undercuts the lip faster than it lowers the two shoulders.
  float ledge = mix(thalweg(p), -.65+5.95*band(-3.,14.,p.y+3.*sin(.6*p.x))+
     2.1*(fb3(p*.52)-.45),band(1.25,7.2,d));
  float talus=band(1.4,3.,d)*(1.-band(6.,14.,d));
  ledge+=talus*(.55*ridge(p*.94)+(.08+.41*fan)*boulder(folded+1.2,1.4)+(.026+.114*fan)*boulder(folded,.39)-.26);
  float floorY= max(ledge,thalweg(p)-.55+1.31*band(1.5,3.4,d)) - .34 + side * (3.5 + 7.1 * fb(p * .10)) + 7.2 * band(18., 54., d) +
         shelf + .32 * fb(p * .58) + rockLarge + rockMed + ridgeBack;
  // Grooves continue down the drop to the plunge pool, in bedrock coordinates.
  if(p.y>1.9 && p.y<8.5){
    float lip=band(1.9,4.15,p.y)*(1.-band(6.45,8.5,p.y));
    float x=p.x+.21*sin(p.y*2.3)+.105*sin(p.y*3.+p.x)+.055*sin(p.x*7.+p.y*3.);
    float slot=min(abs(x-3.85)-1.22+.24*exp(-sq((p.y-5.83)*3.)),min(abs(x-2.13)-.52,abs(x-1.31)-.21));
    slot=max(slot,.11-abs(x-3.45)-.21*band(4.55,6.56,p.y));
    slot-=.36*(1.-band(4.23,5.16,p.y));
    // Break the sheet against a tilted remnant of the lower sill.
    slot+=.72*exp(-sq((x-4.08)*3.3)-sq((p.y-4.57)*2.1))
         +.49*exp(-sq((x-2.21)*4.8)-sq((p.y-5.26)*3.))
         +.24*(fb3(vec2(x*7.,p.y*2.))-.5);
    slot=min(slot,.65*abs(p.x-1.79)-.266);
    slot-=.36*exp(-sq((p.y-5.36)*2.3)-sq((p.x-3.)*2.));
    slot+=.21*(fb3(vec2(p.x*12.,p.y*5.))-.5);
    float rock=thalweg(p)+.13+.84*clamp(slot,-.56,1.5)+.22*(fb3(p*4.)-.5);
    floorY=mix(floorY,mix(rock,max(floorY,rock),band(.04,.55,slot)),lip);
  }
  // Resistant, jointed ribs emerge on the steeper left cut. Gravel apron
  // on the inner bend, drowned within the faster central thread.
  if(d<11. && p.y<14.){
    vec2 joint=vec2(p.x-.42*p.y,p.y+.34*p.x);
    float cut=band(1.45,4.8,axis(p)-p.x)*(1.-band(7.,11.,d))*band(-7.,2.,p.y)*(1.-band(10.,14.,p.y));
    float fissure=abs(n(joint*vec2(1.23,.44))-.44);
    floorY+=cut*(1.18*band(.01,.25,fissure)+.29*ridge(joint*2.)-.51);
    float beach=band(.52,1.3,d)*(1.-band(2.6,4.4,d))*band(-16.,-12.,p.y)*(1.-band(-7.,-3.,p.y));
    if(beach>.001){
      vec2 bars=joint+vec2(.14,.04)*n(p*2.);
      floorY+=beach*(.148*boulder(bars,.53)+.047*boulder(bars,.194)+.028*ridge(p*13.)-.022);
    }
  }
  return floorY;
}
// Two overlapping parcels, retired at zero weight. Travel is downstream (-Z).
float flow(vec2 uv, float run) {
  float a=phase/6.2831853, b=fract(a+.5);
  return mix(fb3(uv+vec2(0.,a*run)),fb3(uv+vec2(0.,b*run)+13.),
             .5+.5*cos(phase));
}
float stage(vec2 p) {
  float drop1 = band(4.0, 7.0, p.y);
  float drop2 = band(-12.0, -8.8, p.y);
  float ripple = .032 * sin(p.y * 2.1 + .6 * sin(p.x * 3.4));
  return thalweg(p) - .03 + ripple * (1. - .6 * (drop1 * (1. - drop1) + drop2 * (1. - drop2)));
}
float height(vec2 p) { return max(bedrock(p), stage(p)); }

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float d = channel(q);
  float rockH = (d < 15.5 && q.y > -26. && q.y < 52.) ? boulder(q, 2.35) : 0.;
  vec3 w=abs(N);
  vec2 face=w.y>max(w.x,w.z)?q:(w.x>w.z?p.zy:p.xy);
  face+=.046*vec2(n(face*5.),n(face*6.+21.));
  float fine = fb(face * 2.4);
  float tufts=fb3(face*24.)-.5;
  float split=fb3(face*vec2(2.,8.)+fine*1.8);

  float micro = n(R * q * 9.5);
  float grit=fb3(face*68.)-.5;
  float fracture=abs(fb3(face*vec2(3.8,2.1)+fine)-.47);
  float seam=1.-band(.002,.028,fracture);
  vec3 wetStone = mix(vec3(.042, .048, .050), vec3(.125, .122, .108), fine);
  vec3 dryStone = mix(vec3(.095, .092, .084), vec3(.195, .178, .148), fine);
  float aboveWater = p.y - stage(q);
  float damp = 1. - band(0., .75, aboveWater);
  vec3 stone = mix(dryStone, wetStone * .68, damp);

  // Rich redwood forest duff: deep cinnamon-umber needles, dark humus, subtle twigs
  vec3 humus = vec3(.048, .030, .017);
  vec3 needleLit = vec3(.145, .072, .031);
  vec3 duffCol = mix(humus, needleLit, .35 + .55 * fb(R * q * vec2(4.2, 2.3)) + .18 * (micro - .5));

  // Velvety Pacific Northwest emerald moss on upward-facing boulders & damp banks
  float mossMask=band(.23,.57,fb(face*.84)+.57*tufts+.27*(split-.5))*
      band(.09,.54,N.y+.23*tufts)*band(.02,.39,aboveWater);
  vec3 mossCol=mix(vec3(.023,.061,.021),vec3(.172,.25,.046),sat(fine+.94*tufts));
  stone*= (1.+.92*grit-.44*seam)*(.5+split)*(.52+fine)*(.87+.58*tufts);
  float duffMask = band(1.15, 4.2, d) * (1. - band(.22, .52, rockH)) * band(.42, .78, N.y);
  vec3 base = mix(stone, duffCol, duffMask);
  base = mix(base, mossCol, mossMask);
  base *= mix(1., .52, damp * band(.0, 2.2, d));
  return base;
}

float drift(vec2 uv,float run){
  float a=phase/6.2831853,b=fract(a+.5);
  return mix(fb3(uv+vec2(0.,a*run)),fb3(uv+vec2(0.,b*run)),.5+.5*cos(phase));
}
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.10, .24, .44);
  vec3 horizon = vec3(.66, .76, .80);
  vec3 c = mix(horizon, zenith, pow(sat(y), .52));
  c += vec3(.42, .30, .16) * pow(s, 6.) * (1. - .55 * sat(y));
  vec2 q = v.xz / (y + .065);
  q = R * q * vec2(.68, 1.35) + vec2(42., 7.);
  // A narrow sliver of marine cloud passes the opening.
  float cloud=.66*drift(q*1.15,.106)+.25*drift(q*2.9+5.,.267)+.09*drift(q*9.5,.875);
  float vapor = band(.43, .76, cloud) * band(.01, .18, y);
  vec3 cloudDark = mix(vec3(.48, .56, .64), vec3(.72, .70, .66), pow(s, 3.));
  vec3 cloudLit = vec3(1.18, 1.08, .92);
  vec3 cloudCol = mix(cloudDark, cloudLit, band(.42, .68, cloud) * (.55 + .45 * pow(s, 2.)));
  c = mix(c, cloudCol, vapor * .88);
  c += vec3(.55, .38, .18) * pow(s, 28.) + vec3(2.8, 2.3, 1.65) * band(.99965, .99995, s);
  return c;
}

// Feathery, porous coastal redwood bough sprays inside a flattened sheared ellipsoid.
void part(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 lean, vec3 albedo, float seed,
          inout float t, inout vec3 norm, inout vec3 pigment, inout int matId, inout float occl) {
  vec3 p = o - center, dir = v;
  p.xz -= lean * p.y;
  dir.xz -= lean * dir.y;
  vec3 a = dir / radii, b = p / radii;
  float aa = dot(a, a), bb = dot(a, b);
  float d = bb * bb - aa * (dot(b, b) - 1.);
  if (d <= 0.)
    return;
  float mid = -bb / aa, halfSpan = sqrt(d) / aa;
  float nearT = max(.015, mid - halfSpan), farT = min(t, mid + halfSpan);
  if (farT <= nearT)
    return;

  float at = nearT;
  vec3 radial = b + at * a, pos = o + at * v;
  float leaves = 0.;
  bool found = false;
  float stride = max(.022, (mid + halfSpan - nearT) / 13.);
  for (int j = 0; j < 14; j++) {
    if (at >= farT)
      break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = pos.xz * 1.45 + pos.y * vec2(.35, -.42);
    float clump = .56 * n(field * 1.9 + seed * 13.7) + .44 * n((pos.xy + pos.z * .55) * 5.6 + seed * 5.);
    float needle = (1. - band(24., 102., at)) * (n(field * 14.5 + pos.y * 4.2) - .5);
    needle+=.68*(n(pos.xy*vec2(11.,24.)+pos.z*12.)-.5)*(1.-band(18.,54.,at));
    float rHoriz = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = .5 + .5 * cos(az * (5.+floor(5.*fract(seed))) + seed * 9.3 + 2.4 * radial.y + 1.8 * rHoriz);
    float droop = radial.y + .30 * rHoriz * rHoriz - .12;
    float fill = 1. - rHoriz * rHoriz - 1.58 * droop * droop;
    fill -= .52 * (1. - fan) * rHoriz;
    float thresh = .46 + (clump - .46) * 1.38 + needle * .79;
    if (fill > thresh) {
      found = true;
      leaves = clump + .85 * needle;
      break;
    }
    at += stride;
  }
  if (!found)
    return;

  vec3 g = radial / radii;
  g.y -= dot(lean, g.xz);
  vec2 f = pos.xz + pos.y * vec2(.41, -.63);
  norm = normalize(normalize(g) + vec3(0., .25, 0.) +
                   1.95 * vec3(n(f * 5.2 + 8.) - .5, n(pos.xy * 4.5) - .5, n(f * 4.8 + 19.) - .5));
  float outer = sat(length(radial) * .85 + .15 * radial.y);
  vec3 tipCol = albedo * vec3(1.22, 1.35, .88);
  pigment = mix(albedo * .58, tipCol, outer) * (.55 + .85 * sat(leaves));
  occl = sat(.25 + .75 * outer);
  matId = 2;
  t = at;
}

// Deeply fluted fibrous coastal redwood bark on tapered trunk/bough segments.
void limb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark, float baseY,
          inout float t, inout vec3 norm, inout vec3 pigment, inout int matId, inout float occl) {
  vec3 axis = tip - foot;
  float L = length(axis);
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r, c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0. || abs(a) < .000001)
    return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= .015 || at >= t || y < 0. || y > L)
    return;

  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  vec3 tang = normalize(cross(axis, az));
  vec3 knot = abs(axis.y)>.9 ? vec3(1,0,0) : vec3(0,1,0);
  vec3 around=normalize(cross(axis,knot));
  float angle=atan(dot(az,around),dot(az,cross(around,axis)));
  float along=baseY< -90.?y*2.65:pos.y;
  float scale=baseY< -90.?8.:mix(5.,23.,band(.1,1.45,r0));
  vec2 rings=vec2(angle*scale,along*.82);
  rings.x+=2.5*n(rings*.3)+.52*n(rings*1.76);
  // Flakes split across the grain. Pockets of wet bark darken below a scar.
  vec2 rind=vec2(angle*max(.081,r0)*9.,along*1.8);
  rind.x+=.59*n(rind*.76);
  float plates=fb3(rind*vec2(1.51,2.1));
  float splitEdge=abs(plates-.49);
  float splitShade=band(.008,.079,splitEdge);
  float flake=n(rings*vec2(5.6,4.))+ .38*n(rings*vec2(13.,11.));
  float furrow=.67*n(rings)+.33*n(rings*vec2(2.6,1.9));
  float ridgeVal=band(.19,.61,furrow+.22*(flake-.6));
  float dSplit=n(rings+.13)-n(rings-.13);
  norm=normalize(az-k*axis+tang*(dSplit*3.+.41*(flake-.64)));
  vec3 fissure=bark*.32;
  vec3 fibrous=bark*vec3(1.16,1.03,.94);
  pigment=mix(fissure,fibrous,ridgeVal)*(.48+.83*flake);
  vec2 fiberUV=rings*vec2(16.,9.)+vec2(flake*1.1,0.);
  float fiber=n(fiberUV);
  float weather=fb3(rind*vec2(.59,.86));
  float pores=n(pos.xy*62.+pos.z*33.);
  float scab=band(.51,.69,weather+.19*(pores-.5));
  pigment=mix(pigment,vec3(.084,.071,.048)*(.35+plates),scab*.67);
  pigment*=mix(1.,(.57+.49*splitShade)*(.54+plates)*(.64+.69*pores),1.-band(14.,36.,at));
  pigment*=mix(.55+.91*fiber,1.,band(9.,34.,at));

  float aboveBase = pos.y - baseY;
  float baseMoss = (1. - band(.2, 2.2, aboveBase)) * band(.36, .70, n(pos.xz * 1.9 + pos.y * .8));
  pigment = mix(pigment, vec3(.052, .105, .026), baseMoss * .65);
  occl = .45 + .55 * ridgeVal;
  matId = 1;
  t = at;
}

// Sword ferns (Polystichum munitum): gracefully arched fronds with tapered pinnae & backlit tips.
bool ferns(vec3 o, vec3 v, float limit, out float t, out vec3 norm, out vec3 pigment) {
  t = min(limit, 36.);
  float cap = t;
  vec2 sg = sign(v.xz + vec2(1e-9)), inv = sg / max(abs(v.xz), vec2(.00001));
  const float cell = 1.56;
  vec2 id = floor(o.xz / cell), next = ((id + step(vec2(0), sg)) * cell - o.xz) * inv;
  float entry = 0.;
  for (int i = 0; i < 48; i++) {
    if (entry >= t)
      break;
    float seed = hash(id + 19.);
    vec2 root = (id + .45 + .10 * hash2(id + 14.)) * cell;
    float g = bedrock(root), end = min(t, min(next.x, next.y));
    float lo = o.y + v.y * entry, hi = o.y + v.y * end;
    if (seed > .025 + .28 * n(root * .31) && g > min(stage(root)+.12,thalweg(root)+.1) && min(lo, hi) < g + 1.35 &&
        max(lo, hi) > g - .35) {
      vec3 p = o - vec3(root.x, g - .035, root.y);
      for (int j = 0; j < 14; j++) {
        float z = float(j);
        float angle = z * 2.399 + 6.28 * seed + 1.23 * hash(id + z + 4.);
        vec2 d = vec2(cos(angle), sin(angle)), side = vec2(-d.y, d.x);
        float vigor=.54+.36*hash(id+2.);
        float age=hash(id+z*1.33);
        if(age<.18 && seed<.62) continue;
        float arch=hash(id+z*2.78+7.)*(.58+.46*hash(id+2.3));
        float wind=.018*sin(phase+root.y*.9+root.x+z*.21)+.004*sin(2.*phase+z);
        float len=vigor*(.72-.38*arch+.05*hash(id+z)+wind);
        float h=vigor*(.32+.74*arch)*(.64+.48*hash(id-z));
        float bend=1.02+(.73+.52*hash(id+z))*(1.-arch)+wind;
        float r = dot(p.xz, d) / len, dr = dot(v.xz, d) / len;
        float A = bend * h * dr * dr, B = v.y - h * dr * (1.98 - 2.*bend * r),
              C = p.y - h * r * (1.98 - bend * r);
        float ds = B * B - 4. * A * C;
        if (ds < 0.)
          continue;
        for (int k = 0; k < 2; k++) {
          float at = A < .000001 ? -C / (abs(B) > .00001 ? B : .00001)
                                 : (-B + (k == 0 ? -1. : 1.) * sqrt(ds)) / (2. * A);
          float u = r + dr * at;
          if (at <= .012 || at >= t || u < 0. || u > 1.)
            continue;
          float lateral = dot(p.xz + v.xz * at, side);
          float vane=u*(15.+9.*arch)+.46*u*u-abs(lateral)*(7.+5.*age)+.17*sign(lateral);
          float blade=hash(id+vec2(floor(vane+.5)+z,sign(lateral)));
          float pinna=abs(fract(vane+.5)-.5);
          float width = (.036+.028*hash(id-z))*(.72+.4*blade) * vigor * pow(max(0.,sin(3.14159 * pow(u,.83))), .64) * (.88 + .24 * seed);
          if (abs(lateral) > max(.003, width * (1. - band(.11, .467, pinna))))
            continue;
          t = at;
          norm = normalize(
              vec3(-d.x * h * (1.98 - 2.*bend * u) / len, 1., -d.y * h * (1.98 - 2.*bend * u) / len) +
              vec3(side.x, .0, side.y) * sign(lateral) * (.15+.34*blade+.24*sin(u*14.+z)));
          pigment = mix(vec3(.018, .062, .016), vec3(.17, .31, .057), .12 + .54*u + .23*arch)*(.35+.61*hash(id+z)+.45*pinna)*(.49+.7*u);
          pigment*=.71+.37*blade+.23*band(.0,.22,pinna);
          if(age>.86) pigment*=mix(vec3(1.),vec3(1.38,.68,.38),band(.58,.99,u));
          pigment+=vec3(.071,.073,.015)*(1.-band(.001,.004,abs(lateral)));
        }
      }
    }
    if (next.x < next.y) {
      entry = next.x;
      next.x += cell * abs(inv.x);
      id.x += sg.x;
    } else {
      entry = next.y;
      next.y += cell * abs(inv.y);
      id.y += sg.y;
    }
  }
  return t < cap;
}

float contact(vec2 q, float y) {
  vec2 id = floor(q / 11.5);
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .16 + .68 * rand) * 11.5;
  float h = 12. + 40. * seed * seed;
  float prob = band(1.9, 5.2, channel(root)) * (.48 + .52 * band(.18, .66, n(root * .065)));
  if (hash(id + 57.) >= prob)
    return 0.;
  float reach = min(5.2, h * .34);
  float d = length(q - root);
  return (1. - band(.10 * reach, reach, d)) * (.78 + .22 * n(q * 1.4));
}

void visitStand(vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .16 + .68 * rand) * 11.5;
  vec2 rel = root - o.xz;
  float vv = dot(v.xz, v.xz), proj = dot(rel, v.xz) / max(vv, .0000001);
  float boundR = 11.5 * .88;
  float ds = boundR * boundR - dot(rel - proj * v.xz, rel - proj * v.xz);
  if (ds < 0.)
    return;
  float reach = sqrt(ds / max(vv, .0000001));
  float start = max(0., proj - reach), end = min(t, proj + reach);
  if (start > end || start > 185.0)
    return;
  float stand = n(root * .035 + 8.);
  float h = 12. + 40. * seed * seed;
  float prob = band(1.9, 5.2, channel(root)) * (.48 + .52 * band(.18, .66, n(root * .065)));
  if (hash(id + 57.) >= prob)
    return;

  float base = bedrock(root);
  float low = o.y + v.y * start, high = o.y + v.y * end;
  if (min(low, high) < base + h * 1.12 && max(low, high) > base - .55) {
    vec3 origin = vec3(root.x, base, root.y);
    float age = seed * seed;
    vec2 lean = (rand - .5) * .055;
    vec3 trunk = vec3(lean.x, 1., lean.y);
    float radius = h * (.017 + .015 * age);
    vec3 bark = mix(vec3(.135, .062, .032), vec3(.265, .112, .048), hash(id + 3.));
    vec3 leaf = mix(vec3(.022, .072, .026), vec3(.062, .135, .042), stand);

    limb(o, v, origin - trunk * (1.2 + radius), origin + trunk * h * .15, radius * 1.46,
         radius * .88, bark, base, t, norm, pigment, matId, occl);
    limb(o, v, origin + trunk * h * .148, origin + trunk * h, radius * .88, .055, bark, base, t,
         norm, pigment, matId, occl);

    if (start < 48.) {
      for (int j = 0; j < 9; j++) {
        float a = seed * 9. + float(j) * .698 + .32 * hash(id + float(j));
        vec2 shift = vec2(cos(a), sin(a)) * radius * (1.2+.48*hash(id+a));
        vec2 endRoot = root + shift;
        float rootY=bedrock(endRoot);
        if(rootY>base+radius*.75)continue;
        limb(o, v, vec3(endRoot.x,rootY-.68,endRoot.y),
             origin + trunk * ((1.42+1.85*hash(id+a))*radius), radius * .19, radius*.41, bark * .78, base, t, norm, pigment,
             matId, occl);
      }
    }
    if (start < 52.) {
      for (int j = 0; j < 3; j++) {
        float f = float(j);
        float a = f * 2.35 + seed * 17.;
        vec3 joint = origin + trunk * h * (.14 + .10 * f + .06 * seed);
        vec3 kicked = joint + vec3(cos(a) * 1.35, .15 - .25 * f, sin(a) * 1.35);
        limb(o, v, joint, kicked, .13, .038, bark * .70, base - 9., t, norm, pigment, matId, occl);
      }
    }

    float lower = .085 + .43 * age+.19*hash(id+44.);
    float storm=hash(id-7.);
    float aspect=6.28*hash(id+22.);
    int count = start < 72. ? 29 : 18;
    for (int j = 0; j < 29; j++) {
      if (j >= count)
        break;
      float bud=hash(id+float(j)*1.82);
      float u = (float(j) + .92*bud) / float(count);
      float a = seed * 6.28 + 2.399 * float(j)+1.7*(bud-.5);
      vec2 side = vec2(cos(a), sin(a));
      float injury=band(.34,.83,cos(a-aspect)+.63*sin(u*12.+seed*9.))*storm;
      float groupU=u+.042*sin(13.*u+seed*31.)+.023*(bud-.5);
      float whorl = h * (lower + (.995 - lower) * groupU);
      float len = (2.6 + 3.4 * age) * (1. - .72 * u) * (.68 + .38 * hash(id + float(j)));
      float exposed=band(.08,.94,cos(a-aspect))*storm;
      len*=.71+.69*hash(id+float(j)*.35)-.35*exposed-.37*injury;
      if(injury>.58 && bud<.6)continue;
      if(u<.46 && cos(a+seed*26.)>.28 && bud<.78)len*=.34;
      vec3 joint = origin + trunk * whorl;
      float droopY = mix(-.31,.39,u)+.48*(bud-.5)-.32*injury;
      vec3 elbow = joint + vec3(side.x * len * .54, len * droopY * .55, side.y * len * .54);
      vec3 endP = joint + vec3(side.x * len, len * (droopY + .18 * u), side.y * len);
      if (start < 78.) {
        limb(o, v, joint, elbow, .039 + .074 * (1. - u), .046, bark, base - 9., t, norm, pigment,
             matId, occl);
        limb(o, v, elbow, endP, .049, .012, bark, base - 9., t, norm, pigment, matId, occl);
      }
      vec2 perp = vec2(-side.y, side.x);
      int sprays = start < 68. ? 6 : 3;
      for (int k = 0; k < 6; k++) {
        if (k >= sprays)
          break;
        float twig=hash(id+vec2(float(k),float(j)*2.71));
        float f = (float(k) + .83*twig) / float(sprays);
        vec3 sprig = mix(elbow, endP, f);
        vec2 off = perp * len * ((.11+.19*twig)*sin(4.7*float(k)+seed*3.));
        sprig.xz += off;
        sprig.y += len*.39*(hash(id+f+u)-.55);
        float spread=(.42+.73*twig)*(1.-.49*injury);
        vec3 rr = vec3(len*.46+.17,len*(.091+.164*bud)+.114,len*.41+.15)*spread;
        if(start<43. && k%2==1)
          limb(o,v,mix(elbow,endP,f*.76),sprig,.027,.006,bark,base-9.,t,norm,pigment,matId,occl);
        part(o, v, sprig, rr, side * (1.75*bud-.92), leaf, seed + f * 1.7 + u, t, norm, pigment, matId, occl);
      }
    }
  }
}

bool trees(vec3 o, vec3 v, float limit, out float t, out vec3 norm, out vec3 pigment,
           out int matId, out float occl) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  matId = 1;
  occl = 1.;
  const float cell = 11.5;
  vec2 dir = vec2(v.x < 0. ? -1. : 1., v.z < 0. ? -1. : 1.) * max(abs(v.xz), vec2(.00001));
  vec2 id = floor(o.xz / cell), sg = sign(dir),
       next = ((id + step(vec2(0), sg)) * cell - o.xz) / dir, delta = cell / abs(dir);
  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitStand(o, v, id + vec2(k, j), t, norm, pigment, matId, occl);
  for (int j = 0; j < 72; j++) {
    float entry = min(next.x, next.y);
    if (entry >= min(t, 185.0))
      break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++)
        visitStand(o, v, id + vec2(sg.x, float(k)), t, norm, pigment, matId, occl);
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++)
        visitStand(o, v, id + vec2(float(k), sg.y), t, norm, pigment, matId, occl);
    }
  }
  return t < limit;
}

// Fast canopy gap transmittance for volumetric sunbeams through the cathedral ravine.
float canopySun(vec3 p, vec3 sun) {
  float dCh = channel(p.xz);
  float hApprox = thalweg(p.xz) + band(.75, 19., dCh) * 10.5;
  float hCanopy = max(2., hApprox + 22. - p.y);
  vec2 cp = p.xz + sun.xz * (hCanopy / max(.22, sun.y));
  float shafts = band(.34, .68, fb3(cp * .085 + vec2(1.7, -2.3)));
  return mix(.14, 1., shafts);
}

// Volumetric humid Pacific ravine mist & golden-hour sunbeams (kept clear in foreground!).
vec3 ravineMist(vec3 eye, vec3 v, float maxT, vec3 sun) {
  float startT = 6.0;
  float endT = min(maxT, 145.);
  if (endT <= startT)
    return vec3(0);
  float cosT = dot(v, sun);
  float g = .66;
  float hg = (1. - g * g) / (4. * 3.14159 * pow(max(.05, 1. + g * g - 2. * g * cosT), 1.5));
  vec3 sunWarm = vec3(1.28, .90, .50);
  vec3 mistAmb = vec3(.16, .27, .34);

  vec3 accum = vec3(0);
  float trans = 1.;
  const int STEPS = 37;
  float dt = (endT - startT) / float(STEPS);
  for (int i = 0; i < STEPS; i++) {
    float s = startT + (float(i) + .5) * dt;
    vec3 p = eye + v * s;
    float dCh = channel(p.xz);
    float gndApprox = thalweg(p.xz) + band(.75, 19., dCh) * 9.5;
    float above = max(0., p.y - gndApprox);
    float distRamp = band(10., 38., s);
    float dens = distRamp * (.0018 + .0038 * exp(-dCh * .12)) * exp(-above * .048);
    dens += .009 * exp(-sq((p.z - 5.2) / 3.8) - sq(dCh / 4.2)) * exp(-above * .22);
    float lit = canopySun(p, sun);
    vec2 sunfoot=p.xz-p.y*sun.xz/sun.y;
    float gap=exp(-sq((sunfoot.x-5.8)*.38)-sq((sunfoot.y+2.)*.21));
    lit+=19.*gap*band(.32,.71,fb3(sunfoot*.82));
    float window=exp(-sq((sunfoot.x-8.)*.61)-sq((sunfoot.y+.6)*.35));
    lit+=17.*window*band(.35,.64,fb3(sunfoot*1.45));
    dens+=.048*exp(-sq((p.z-3.32)*.69)-sq((p.y-1.96)*.81)-sq((p.x-3.6)*.58));
    vec3 scatter = mistAmb + sunWarm * lit * (.28 + 1.35 * hg);
    float ext = exp(-dens * dt);
    accum += trans * scatter * (1. - ext);
    trans *= ext;
  }
  return accum;
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec3 scene(vec2 samplePoint) {
  phase=6.2831853*fract(uTime/3.);
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode==1) {
    eye = CLOSE;
    look = uCamMode==1?vec3(3.,-.95,6.):CLOOK;
  }
  if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * samplePoint - uResolution) / uResolution.y;
  vec3 v = normalize(f + (uCamMode==1?.304:.498) * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 || uLightMode==2 ? vec3(.82, .19, .45) : uLightMode==3 ? vec3(.1,.39,1.) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 122.0;
  float rise = v.y - grade * v.z;
  float above = eye.y - grade * eye.z - ceiling;
  if (above > 0.)
    t = rise < 0. ? above / -rise : FAR + 1.;
  for (int i = 0; i < 2200; i++) {
    steps = i;
    if (t > FAR)
      break;
    vec3 p = eye + t * v;
    if (p.y - grade * p.z > ceiling + .01 && rise >= 0.) {
      t = FAR + 1.;
      break;
    }
    gap = p.y - height(p.xz);
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    t += max((uReference ? .45 : 1.) *
                 max(UNIT * .0015, t * (i < (uReference ? 920 : 460) ? .0015 : .005)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1499)
      break;
  }

  vec3 sunCol = uLight == 1 ? vec3(1.55, 1.50, 1.38) : vec3(2.25, 1.64, 1.05);
  vec3 skyAmb = vec3(.39, .49, .56);
  vec3 bounceCol = vec3(.21, .162, .09);

  vec3 color = sky(v, sun);
  float primaryT = FAR;

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
    primaryT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    float footprint = max(.0001, t / uResolution.y);
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    float grain = fb(q / (UNIT * .025));
    float bumpScale = UNIT * .009;
    vec2 b = (abs(normal.x)>normal.y?p.zy:q)/bumpScale;
    float fade = 1. - band(.16, .94, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .81 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .86 + .22 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float vis = 1.;
    float reach = UNIT * .015;
    vec2 pa = vec2(-2.95, -1.8), pb = vec2(5.85, 1.1);
    vec3 aLog = vec3(pa.x, bedrock(pa) - .79, pa.y), bLog = vec3(pb.x, bedrock(pb) - .31, pb.y);
    float shadeLog = 18.;
    vec3 ln, lc;
    int lm = 1;
    float locc = 1.;
    limb(p + normal * .055, sun, aLog, bLog, .36, .24, vec3(.1), -99., shadeLog, ln, lc, lm, locc);
    if (shadeLog < 18.)
      vis = .20;
    for (int i = 0; i < 64; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .25 + UNIT * .032);
    }
    float treeDist, ft, tocc;
    vec3 treeN, treeC, fnorm, fc;
    int tmat;
    if (ferns(p + normal * .026, sun, 2.6, ft, fnorm, fc))
      vis *= .42;
    if (vis > .01 && trees(p + normal * max(.08, e * .65), sun, 48., treeDist, treeN, treeC, tmat, tocc))
      vis *= .16;

    float nd = max(dot(normal, sun), 0.);
    float shelter = contact(q, ground);
    vec3 illum = skyAmb * (.56 + .52 * normal.y) * (1. - .68 * shelter) +
                 bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis * .64;
    float hollow=0.;
    for(int i=0;i<7;i++){
      float ang=2.4*float(i);
      float span=.056+.028*float(i*i);
      vec2 dir=vec2(cos(ang),sin(ang));
      float rise=height(q+span*dir)-ground;
      hollow+=sat((rise*normal.y+span*dot(normal.xz,dir))/span);
    }
    float window=band(.37,.75,fb3((q-p.y*sun.xz/sun.y)*.68));
    vec3 bounce=vec3(.79,.59,.31)*window*normal.y*band(.06,.48,ground-stage(q));
    color=albedo*(illum+bounce)*exp(-.29*hollow);

    float damp = 1. - band(0., .85, ground - stage(q));
    vec3 halfV = normalize(sun - v);
    float spec = pow(max(dot(normal, halfV), 0.), 42.) * damp * vis * .19;
    color += sunCol * spec;

    float depth = max(0., stage(q) - bedrock(q));
    if (depth > 0.) {
      float lateral=q.x-axis(q);
      float slope=1.-normal.y;
      float chute=band(.04,.36,slope);
      float along=q.y+.82*p.y;
      vec2 creek=vec2(lateral,along);
      float riffle=flow(creek*vec2(3.4,6.5),13.);
      float ripple=flow(creek*vec2(6.4,10.6),12.);
      float lace=flow(creek*vec2(22.,32.),23.);
      float capillary=flow(creek*vec2(43.,52.),31.);
      float smallWave=((lace-.5)+.38*(capillary-.5))*(1.-.78*band(.005,.024,footprint));
      vec3 wn=normalize(normal+vec3(.26*(riffle-.5)+.13*smallWave,0.,.34*(ripple-.5)+.18*smallWave));
      float fres = .03 + .85 * pow(1. - sat(dot(-v, wn)), 5.);
      vec3 reflDir = reflect(v, wn);
      vec3 reflEnv = mix(vec3(.028, .055, .035), sky(reflDir, sun) * (.66+.65*fb3(reflDir.xz*13.+reflDir.y*26.)), band(.06, .42, reflDir.y)*(1.-band(.14,.64,abs(reflDir.x-.14))));
      float glint = pow(max(dot(reflDir, sun), 0.), 160.) * vis * 2.2;
      float path = depth / max(.62, -refract(v, wn, .75).y);
      vec3 water = mix(vec3(.012,.051,.044)+color * exp(-path * vec3(2.4, 1.45, 1.35)), reflEnv, fres) + sunCol * glint * .35;
      float spray=flow(vec2(q.x*24.+riffle,along*4.4),23.);
      float strand=flow(vec2(q.x*10.+.45*riffle,along*3.15),18.);
      float sheet=n(vec2(q.x*8.+.39*sin(q.y*2.),q.y*.46));
      float boil=exp(-sq((q.y-3.94)/1.65))+exp(-sq((q.y+12.9)/1.24));
      spray=.67*spray+.33*lace;
      float edge=(1.-band(.0,.09,depth))*band(.01,.055,depth);
      float froth=sat(.58*edge*band(.28,.69,ripple+smallWave)+(chute*band(.18,.74,.65*strand+.35*sheet+.43*(spray-.5)+.29*smallWave)+
                      boil*band(.35,.79,riffle+.26*(ripple-.5)+.32*smallWave)+
                      .36*band(.64,.89,ripple)*band(.03,.12,depth)));
      vec3 foamCol = vec3(.78, .84, .86) * (skyAmb * 1.55 + sunCol * (.28 + .72 * vis) * .55);
      color = mix(color, mix(water, foamCol*(.24+1.15*spray+.38*smallWave)*(.65+.35*vis), froth), band(0., .055, depth));
    }

    float haze = 1. - exp(-max(0., t - 12.) / HAZE);
    vec3 fogCol = mix(vec3(.12, .245, .295), sky(vec3(v.x, .04, v.z), sun) * .55, .21);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  float treeDist, fernT, treeOccl = 1.;
  vec3 treeN, treeC, fernN, fernC;
  int treeMat = 1;
  float limit = hit ? t : FAR;
  bool woody = trees(eye, v, limit, treeDist, treeN, treeC, treeMat, treeOccl);

  vec2 pa = vec2(-2.95, -1.8), pb = vec2(5.85, 1.1);
  vec3 A = vec3(pa.x, bedrock(pa) - .79, pa.y), B = vec3(pb.x, bedrock(pb) - .31, pb.y);
  float old = treeDist;
  // Damp decaying wood supports separate cushions on the upper surface.
  if(dot(v,.5*(A+B)-eye)>-5.){
    for(int j=0;j<35;j++){
      float f=(float(j)+.87*hash(vec2(float(j),6.)))/35.;
      float size=hash(vec2(f,12.));
      if(size<.19+.47*band(.34,.59,n(vec2(f*13.,2.))))continue;
      vec3 bud=mix(A,B,f);
      bud.y+=mix(.32,.205,f);
      bud.z+=.27*(hash(vec2(f,7.))-.5);
      part(eye,v,bud,vec3(.13+.32*size,.036+.119*size,.14+.17*size),vec2(.1),
           vec3(.091,.156,.025),f,treeDist,treeN,treeC,treeMat,treeOccl);
    }
    if(treeDist<old)woody=true;
    old=treeDist;
  }
  for(int j=0;j<6;j++){
    float k=float(j);
    vec3 fork=mix(A,B,j<4?.236+.036*k:.78+.075*(k-4.));
    vec3 tip=fork+vec3(-.68+.94*hash(vec2(k,4.)),j==2?.91:.14+.42*hash(vec2(k,6.)),sin(k*4.)*.96);
    if(j==2){
      vec3 split=mix(fork,tip,.68);
      limb(eye,v,split,split+vec3(.31,.15,-.14),.056,.017,vec3(.12,.065,.04),-99.,treeDist,treeN,treeC,treeMat,treeOccl);
    }
    limb(eye,v,fork,tip,j==2?.119:.063,.019,vec3(.115,.061,.032),-99.,treeDist,treeN,treeC,treeMat,treeOccl);
  }
  limb(eye, v, A, B, .36, .24, vec3(.145, .072, .036), -99., treeDist, treeN, treeC, treeMat, treeOccl);
  if (treeDist < old) {
    woody = true;
    vec3 logPos = eye + treeDist * v;
    float mossCap = band(.30,.81, treeN.y+.68*(fb3(logPos.xy*8.)-.5)) * band(.14, .57, fb(logPos.xz * 4.4)+.42*(n(logPos.xy*37.)-.5));
    treeC = mix(treeC, vec3(.124,.191,.035)*(.29+fb3(logPos.xy*25.)+.46*n(logPos.xz*46.)), mossCap * .94);
    treeMat = mossCap > .5 ? 2 : 1;
  }

  bool fern = ferns(eye, v, woody ? treeDist : limit, fernT, fernN, fernC);
  if (fern || woody) {
    if (fern) {
      treeDist = fernT;
      treeN = fernN;
      treeC = fernC;
      treeMat = 2;
      treeOccl = .85;
    }
    primaryT = treeDist;
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .35) / 1.35);
    float shadow = 1.;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * .88;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = .14;
        break;
      }
    }
    float shadowT, socc;
    vec3 sn, sc;
    int smat;
    if (trees(pos + sun * .12 + treeN * .05, sun, 44., shadowT, sn, sc, smat, socc))
      shadow *= .26;

    float backLit = pow(sat(dot(v, sun)), 3.2) * (treeMat == 2 ? 1. : 0.);
    vec3 sss = treeC * vec3(1.55, 1.95, .65) * backLit * (.35 + .65 * shadow) * 1.15;
    float rim = (.35+.65*treeOccl)*pow(1. - sat(dot(-v, treeN)), 3.5) * pow(sat(dot(v, sun)), 2.0) * (treeMat == 1 ? .45 : .25);
    vec3 amb = skyAmb * (.55 + .45 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .7;
    amb+=vec3(.75,.59,.25)*band(.37,.75,fb3((pos.xz-pos.y*sun.xz/sun.y)*.68))*max(0.,treeN.y);
    float dTerm = treeMat == 2 ? wrapDiff : diffuse;
    color = treeC * (amb + (.25+.78*band(.29,.67,fb3((pos.xz-pos.y*sun.xz/sun.y)*.92)))*shadow * sunCol * (.08 + .92 * dTerm) * treeOccl) + sss +
            sunCol * rim * shadow * .35;

    float haze = 1. - exp(-max(0., treeDist - 12.) / HAZE);
    vec3 fogCol = mix(vec3(.12, .245, .295), sky(vec3(v.x, .04, v.z), sun) * .55, .21);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = treeN * .5 + .5;
    if (uDebug == 2)
      color = vec3(0., .5, treeDist / FAR);
  }

  if (uDebug == 0) {
    color += ravineMist(eye, v, primaryT, sun);
    color = aces(color * 1.43+vec3(.0025,.003,.0035));
  }
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  return pow(max(color,0.),vec3(1./2.2));
}

void main(){
  vec3 sum=vec3(0.);
  for(int i=0;i<3;i++){
    vec2 offset=i==0?vec2(-.31,-.23):i==1?vec2(.32,-.1):vec2(-.01,.33);
    sum+=scene(gl_FragCoord.xy+offset);
  }
  fragColor=vec4(sum/3.,1.);
}
