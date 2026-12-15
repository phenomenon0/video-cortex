#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-32-backlit-tree-stand
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Wind spring and gust deformation adapted from common/wind.glsl.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Sparse upland stand of three wind-sculpted trees on a heather-and-moorgrass slope,
// backlit by low golden sun with visible sky gaps through and between the crowns.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the static hero frame):
//   uView      : 0=hero uphill stand (locked for wind study),
//                1=close-up on trunk/bough fork & backlit leaves,
//                2=reverse uphill look-back down the slope,
//                3=wind-only static hero camera
//   uLight     : 0=low golden backlight, 1=high daylight, 2=grazing side light, 3=neutral grayscale
//   uLightMode : 1=neutral grayscale (strict R==G==B, aliases uLight==3)
//   uCamMode   : 1=macro/close-up when uView==0 (aliases uView==1)
//   uDebug     : 0=beauty, 1=silhouette/coverage + sky-gap mask, 2=world normals,
//                3=tree instance/part IDs, 4=neutral grayscale (strict R==G==B)
uniform vec2 uResolution;
uniform float uTime, uWindStrength;
uniform vec2 uWindHeading; // world XZ; zero uses prevailing west-to-east gust
uniform int uView, uLight, uDebug, uLightMode, uCamMode;
uniform float uSlide;      // lateral camera translation in metres
uniform bool uReference;   // finer primary traversal for intersection checks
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
  vec2 i = floor(p), f = p - i;
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .52 * n(p) + .26 * n(R * p * 2.03 + 17.1) + .14 * n(p * 4.19 - 8.3) +
         .08 * n(R * p * 8.37 + 3.1);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

// Inlined subset of common/wind.glsl for standalone shader hosts.
float windSpringHarmonic(float phase, float k) {
  float ratio = k / 3.35;
  float realPart = 1. - ratio * ratio;
  float loss = 2. * .24 * ratio;
  return (realPart * cos(k * phase) + loss * sin(k * phase)) / (realPart * realPart + loss * loss);
}
vec3 windResponse(float seconds, float period, float intensity, float flutterPhase) {
  float strength = clamp(intensity, 0., 1.);
  if (strength == 0. || period <= 0.)
    return vec3(0.);
  float phase = 6.28318530718 * (mod(seconds, period) / period);
  float gust = .5 - .5 * cos(phase);
  gust *= gust;
  gust *= gust;
  float bend = (35. - 56. * windSpringHarmonic(phase, 1.) + 28. * windSpringHarmonic(phase, 2.) -
                8. * windSpringHarmonic(phase, 3.) + windSpringHarmonic(phase, 4.)) /
               128.;
  float load = strength * gust;
  float flutter = smoothstep(.18, .76, load);
  return vec3(strength * bend, .16 * load + .43 * flutter * sin(8. * phase + flutterPhase - .55),
              flutter * sin(8. * phase + flutterPhase - 1.18));
}
float windTrait(highp uint id, highp uint stream) {
  highp uint x = id * 747796405u + stream * 2891336453u + 1u;
  x ^= x >> 16u;
  x *= 2246822519u;
  x ^= x >> 13u;
  x *= 3266489917u;
  x ^= x >> 16u;
  return float(x >> 8u) / 16777216.;
}
vec3 windInstanceSample(float seconds, float period, float intensity, vec3 restAnchorWorld,
                        vec3 waveVector, highp uint persistentID) {
  if (period <= 0. || intensity <= 0.)
    return vec3(0.);
  float cycles = mod(seconds, period) / period - dot(restAnchorWorld, waveVector);
  float envelope = .84 + .16 * cos(6.28318530718 * cycles);
  float lag = .035 * (windTrait(persistentID, 0u) - .5);
  float flutterPhase = 6.28318530718 * windTrait(persistentID, 1u);
  vec3 response = windResponse((cycles - lag) * period, period,
                               clamp(intensity, 0., 1.) * envelope, flutterPhase);
  response.x *= mix(.82, 1.18, windTrait(persistentID, 2u));
  response.yz *= mix(.75, 1.25, windTrait(persistentID, 3u));
  return response;
}

const float UNIT = 4.0, FAR = 420.0, SLOPE = 2.4, HAZE = 260.0;
const vec3 EYE = vec3(0.1, 1.62, -10.7);
const vec3 LOOK = vec3(.22, 4.22, 6.2);
const vec3 CLOSE = vec3(-2.91, 3.21, -.02);
const vec3 CLOOK = vec3(-3.68, 4.37, 3.2);
const vec3 REVERSE = vec3(5.7, 6.68, 26.3);
const vec3 RLOOK = vec3(-0.2, 5.31, 4.5);
// Low golden backlight sun sitting behind the stand near the left upland saddle.
const vec3 SUN = vec3(-.012, .233, .98);

// Undulating upland slope rising gently behind the 3-tree stand with an asymmetric moorland
// shoulder on the right and an open golden saddle on the left so crowns silhouette against sky.
float height(vec2 p) {
  float slope = .145 * clamp(p.y, -25., 34.) + .045 * clamp(p.x, -25., 35.);
  float crest = band(20., 62., p.y) * 2.4 - band(46., 140., p.y) * 4.2;
  float mounds = 1.85 * fb(p * .052 + 1.3) + .46 * fb(p * .24);
  float rockOutcrop = .62 * ridge(p * .16 + 3.1) * band(5., 26., length(p - vec2(5., 10.)));
  float distRidge = band(70., 210., p.y) * (12.0 * sq(fb(p * .012)) + 5.5 * ridge(p * .020)) *
                    (.55 + .65 * band(-20., 60., p.x));
  // Subtle mossy root-mound swells around the 3 tree bases so trunks root organically into slope
  float mound = 0.;
  vec2 d0 = p - vec2(-2.95, 3.2), d1 = p - vec2(4.15, 5.8), d2 = p - vec2(2.92, 11.4);
  mound += .22 * exp(-dot(d0, d0) * 1.35) * (.8 + .2 * cos(3. * atan(d0.y, d0.x) + 1.1));
  mound += .20 * exp(-dot(d1, d1) * 1.45) * (.8 + .2 * cos(3. * atan(d1.y, d1.x) + 2.5));
  mound += .24 * exp(-dot(d2, d2) * 1.25) * (.8 + .2 * cos(3. * atan(d2.y, d2.x) + 3.8));
  float fall=band(11.,39.,p.y);
  return slope + crest + mounds + rockOutcrop + mound - fall*10. + distRidge*.42;
}

vec3 material(vec3 p, vec3 N) {
  vec2 q = p.xz;
  float fine = fb(q * 2.1);
  float patchN = fb(q * .14 + 4.2);
  vec3 heather = mix(vec3(.11, .052, .052), vec3(.21, .098, .058), fb(q * .45));
  vec3 moorGrass = mix(vec3(.15, .135, .040), vec3(.31, .24, .062), fine);
  vec3 moss = mix(vec3(.065, .118, .030), vec3(.16, .19, .048), fine);
  vec3 slateRock = mix(vec3(.082, .086, .092), vec3(.15, .155, .162), ridge(q * .9));

  vec3 col = mix(moorGrass, heather, band(.36, .72, patchN));
  col = mix(col, moss, band(.50, .80, n(q * .11 + 9.)) * .72);
  float rockMask = (1. - band(.62, .88, N.y)) * band(.38, .75, fb(q * .32));
  col = mix(col, slateRock, rockMask * .85);
  return col;
}

float rootContactAO(vec2 q) {
  float ao = 1.0;
  vec2 r0 = vec2(-2.95, 3.2), r1 = vec2(4.15, 5.8), r2 = vec2(2.92, 11.4);
  ao = min(ao, band(.18, 1.55, length(q - r0)));
  ao = min(ao, band(.18, 1.45, length(q - r1)));
  ao = min(ao, band(.18, 1.65, length(q - r2)));
  return mix(.38, 1.0, ao);
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = sat(dot(v, sun));
  vec3 zenith = vec3(.022, .118, .242);
  vec3 horizon = mix(vec3(.62, .68, .74), vec3(.98, .74, .44), pow(s, 8.));
  vec3 c = mix(horizon, zenith, pow(sat(y), .46));
  c += vec3(.72, .42, .14) * pow(s, 19.0) * (1. - .52 * sat(y));

  vec2 q = v.xz / (y + .068);
  q.y+=.48*q.x; q = q * vec2(2.45, 5.55) + vec2(32., 18.);
  q+=1.45*vec2(fb(q*.71),fb(q*.5+9.));
  float phase=fract(uTime/3.);
  q.x-=.047*phase;
  float cloud = .62 * fb(q * .85) + .26 * fb(q * 2.5 + 3.4) + .12 * n(q * 8.0);
  float cLit = .62 * fb((q + sun.xz * .11) * .85) + .26 * fb((q + sun.xz * .11) * 2.5 + 3.4);
  q.x+=.047;
  cloud=mix(cloud,.62*fb(q*.85)+.26*fb(q*2.5+3.4)+.12*n(q*8.),band(0.,1.,phase));
  cLit=mix(cLit,.62*fb((q+sun.xz*.11)*.85)+.26*fb((q+sun.xz*.11)*2.5+3.4),band(0.,1.,phase));
  cloud+=.16*(mix(fb((q-vec2(.047,0.))*12.),fb(q*12.),band(0.,1.,phase))-.5);
  float vapor = band(.425, .626, cloud) * band(.015, .18, y);
  float lit = sat(.11 + 2.75 * (cLit-cloud+.13) + .28 * pow(s, 2.));
  vec3 cDark = mix(vec3(.38, .44, .55), vec3(.192, .152, .174), pow(s, 2.2));
  vec3 cLight = vec3(1.91, 1.23, .61);
  c = mix(c, mix(cDark, cLight, lit), vapor * .86);
  c += vec3(1.25,.63,.18)*pow(s,58.)+vec3(2.1,1.32,.47)*pow(s,804.) + vec3(4.2, 3.85, 2.95) * band(.99984, .99994, s);
  // Distant folded escarpments in angular coordinates with aerial extinction.
  float a=atan(v.x,abs(v.z)+.0001)+3.2*band(-.6,.6,-v.z);
  for(int j=0;j<3;j++){
    float z=float(j);
    vec2 X=vec2(a*4.6+z*8.3,23.+z);
    float spine=.151-.045*z+.155*(fb(X)-.45)+.067*sin(a*5.+z*3.)
        +.021*fb(X*6.)+.007*fb(X*17.);
    float depth=spine-v.y;
    float rock=fb(X*4.+vec2(depth*7.,depth*19.));
    rock+=.27*(fb(X*22.+vec2(depth*54.,depth*39.))-.5)+.48*(fb(vec2(a*52.+depth*72.,depth*8.)+z)-.5);
    vec3 hill=mix(vec3(.016,.039,.075),vec3(.149,.156,.154),rock);
    vec3 air=mix(vec3(.36,.46,.61),vec3(1.61,.764,.255),pow(s,24.));
    c=mix(c,mix(hill,air,.71-.273*z+depth*1.36),band(-.0016,.0016,depth));
  }
  return c;
}

// Analytical tapered wood limb (trunk, fork, primary bough, connected twig).
void limb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark, float baseY, float seed,
          int treeIdx, bool shadowOnly, inout float t, inout vec3 norm, inout vec3 pigment,
          inout int matId, inout int hitTree, inout float occl) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < .001)
    return;
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r, c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0. || abs(a) < 1e-6)
    return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  float capPad = min(L * .21, max(r0, r1) * .36);
  if (at <= .015 || at >= t || y < -capPad || y > L + capPad)
    return;

  t = at;
  matId = 1;
  hitTree = treeIdx;
  if (shadowOnly)
    return;

  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  float hAbove=max(0.,pos.y-baseY);
  float darkBase=1.-band(.08,1.35,hAbove);
  // Short growth plates and fine fissures in rest space.
  if(r0<.103){
    vec3 localX=normalize(cross(axis,vec3(.01,.02,1.)));
    pos=vec3(dot(az,localX)*r0,y+seed,dot(az,cross(axis,localX))*r0);
  }
  vec2 coord=vec2(pos.x+.64*pos.z,pos.y+.19*pos.z);
  vec2 rings=coord*vec2(35.,9.)+vec2(pos.z*14.,.0);
  rings+=vec2(.84,.48)*fb(coord*15.)+.38*n(coord*76.);
  float fissure=band(.59,.79,n(rings)+.16*(n(rings*3.)-.5));
  float plate=.18+.62*fb(rings*1.45)+.23*n(coord*175.)-.35*fissure;
  float lenticel=band(.63,.85,n(coord*vec2(14.,108.)+.98*n(coord*19.)));
  float lichen=band(.51,.73,fb(coord*6.)+.18*(n(coord*97.)-.5));
  float collarMoss = (1. - band(.05, .85, hAbove)) * band(.38, .72, n(pos.xz * 4.5 + pos.y * 3.));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis +
                   tang * (n(rings + vec2(.14, 0.)) - n(rings - vec2(.14, 0.))) * .22 +
                   axis * (n(rings + vec2(0., .14)) - n(rings - vec2(0., .14))) * .38);
  vec3 darkFurrow = bark * .09;
  vec3 ridgeBark = mix(bark * 1.23, vec3(.32,.41,.19), lichen * .72);
  vec3 upperCol = mix(darkFurrow, ridgeBark, max(.0,plate)) * (1. - .72 * lenticel);
  vec3 basalCol = mix(vec3(.075, .062, .050) * (.55 + .55 * plate), vec3(.085, .135, .042), collarMoss * .65);
  pigment = mix(upperCol, basalCol, darkBase * .88) * (.80 + .22 * n(pos.xy * 4.2 + pos.z));
  occl = (.76 + .24 * plate) * mix(1.0, .62, 1. - band(.0, .65, hAbove));
}

// Rooted shoots with spiral phyllotaxis
// Cull against the axis before intersecting individual leaf planes.
void spray(vec3 o, vec3 v, vec3 baseShoot, vec3 center, vec3 crownCenter, float crownRad, vec3 radii, vec2 lean,
           vec3 leafBase, float seed, float flutter, int treeIdx, bool shadowOnly, inout float t,
           inout vec3 norm, inout vec3 pigment, inout int matId, inout int hitTree, inout float occl,
           inout bool inHull) {
  vec3 q=o-mix(baseShoot,center,.64);
  float mid=-dot(q,v),rad=radii.x*1.23+.37*length(center-baseShoot);
  if(mid+rad<.01 || mid-rad>t || dot(q,q)-mid*mid>rad*rad)return;
  inHull=true;
  for(int j=0;j<34;j++){
    float J=float(j);
    vec2 r=hash2(vec2(seed*31.,J+7.));
    float phi=seed*19.+J*2.4+r.x+.11*flutter;
    vec3 axis=normalize(vec3(cos(phi)+lean.x,2.*r.y-(treeIdx==0?1.04:.66),sin(phi)+lean.y));
    vec3 side=normalize(cross(axis,vec3(0,1,0)));
    float twist=3.*r.x+.21*flutter*sin(J+seed);
    side=side*cos(twist)+cross(side,axis)*sin(twist);
    vec3 shoot=o-mix(baseShoot,center,.15+.85*(J+r.y)/34.);
    float L=radii.x*(.41+.58*r.x);
    vec3 delta=shoot;
    float along=dot(axis,v), inv=1./max(1.e-6,1.-along*along);
    float x=clamp((dot(delta,axis)-dot(v,delta)*along)*inv,0.,L);
    vec3 dd=delta-x*axis;
    float at=-dot(v,dd);
    float radius=min(.124,L*.255);
    float dist=length(dd+v*at);
    if(dist>radius || at<.01 || at>t+radius)continue;
    if(dist<.004*(1.-.73*x/L)&&at<t){
      t=at;matId=1;hitTree=treeIdx;
      if(shadowOnly)return;
      norm=-v; pigment=vec3(.125,.061,.025);occl=.68;
    }
    for(int m=0;m<13;m++){
      float node=float(m);
      vec2 trait=hash2(vec2(node+J*17.,seed*25.));
      if(trait.y<.07+.24*(1.-r.y))continue;
      float root=(.096+(node+.73*trait.x)*.070)*L;
      float size=min(.119,L*.247)*(.53+.47*trait.y);
      if(abs(root-x)*sqrt(1./inv)>size)continue;
      float spin=node*2.45+trait.x*1.4+.27*flutter*sin(node+seed);
      vec3 outDir=cos(spin)*side+sin(spin)*cross(axis,side);
      vec3 A=normalize(outDir+axis*(.09+1.46*trait.x)-vec3(0,.28,0));
      vec3 B=normalize(cross(A,axis)+outDir*(trait.y-.5));
      vec3 N=normalize(cross(A,B)); B=cross(N,A);
      float den=dot(N,v);
      if(abs(den)<.001)continue;
      vec3 local=shoot-root*axis;
      float d=-dot(local,N)/den;
      if(d<.01||d>=t)continue;
      vec3 pt=(local+d*v)/size;
      float u=dot(pt,A);
      if(u<0.||u>1.)continue;
      float w=dot(pt,B)-.12*sin(3.14*u)*(trait.x-.5);
      float width=.012+.376*sin(3.14159*pow(max(0.,u-.09)/.91,.71))*(1.+.083*sin(u*54.));
      if(abs(w)>width)continue;
      t=d;matId=2;hitTree=treeIdx;
      if(shadowOnly)return;
      norm=normalize(-sign(den)*N+B*(1.4*w+.17*sign(w))+A*(u-.5)*.81);
      float outer=sat(length(center-crownCenter)/crownRad);
      occl=(.33+.67*outer)*(.61+.39*root/L);
      float ribs=exp(-24.*abs(w))+.34*pow(abs(cos((u-.72*abs(w))*21.)),9.);
      pigment=leafBase*vec3(.79+.37*trait.y,.48+.53*r.y,.62)*(.66+.5*trait.x+.19*ribs);
    }
  }
}

void treeSpec(int idx, out vec2 rootXZ, out float H, out float W, out float seed, out vec2 lean,
              out vec3 bark, out vec3 leafCol) {
  if (idx == 0) {
    // Left-foreground wind-sculpted upland birch/oak with twin fork
    rootXZ = vec2(-2.95, 3.2);
    H = 8.05;
    W = 3.86;
    seed = .27;
    lean = vec2(-.142, .05);
    bark = vec3(.52, .48, .43);
    leafCol = vec3(.706, .49, .064);
  } else if (idx == 1) {
    // Right-midground companion tree leaning gently right to open a crisp central sky gap
    rootXZ = vec2(4.15, 5.8);
    H = 6.35;
    W = 2.85;
    seed = .63;
    lean = vec2(.21, .04);
    bark = vec3(.44, .40, .35);
    leafCol = vec3(.64, .31, .042);
  } else {
    // Center-uphill sentinel rising behind the gap
    rootXZ = vec2(2.92, 11.4);
    H = 8.12;
    W = 3.3;
    seed = .89;
    lean = vec2(.03, .08);
    bark = vec3(.56, .52, .46);
    leafCol = vec3(.51, .325, .056);
  }
}

vec2 treeWindGust(vec2 rootXZ, int idx, float seconds, float windAmp, out float flutter) {
  flutter = 0.;
  if (windAmp <= 0.)
    return vec2(0.);
  vec2 heading = any(notEqual(uWindHeading, vec2(0.))) ? normalize(uWindHeading)
                                                       : normalize(vec2(1., .32));
  vec3 gust = windInstanceSample(seconds, 3.0, windAmp, vec3(rootXZ.x, 0., rootXZ.y),
                                 vec3(heading.x, 0., heading.y) / 15.0, uint(idx + 1) * 733u);
  flutter = .66*gust.z;
  return heading * gust.x + .28 * vec2(-heading.y, heading.x) * gust.y;
}

vec3 spinePoint(vec3 a,vec3 b,float u,float s){
  return mix(a,b,u)+vec3(.21*sin(7.*u+6.*s),0.,.18*cos(9.*u+s))*sin(3.14159*u);
}
bool trees(vec3 o, vec3 v, float limit, float seconds, float windAmp, bool shadowOnly,
           out float t, out vec3 norm, out vec3 pigment, out int matId, out int hitTree,
           out float occl, out bool inHull) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  matId = 0;
  hitTree = -1;
  occl = 1.;
  inHull = false;

  for (int i = 0; i < 3; i++) {
    vec2 rootXZ, lean;
    float H, W, seed;
    vec3 bark, leafCol;
    treeSpec(i, rootXZ, H, W, seed, lean, bark, leafCol);

    float base = height(rootXZ);
    vec3 origin = vec3(rootXZ.x, base, rootXZ.y);
    float flutter;
    vec2 gustVec = treeWindGust(rootXZ, i, seconds, windAmp, flutter);
    vec2 crownBend = .052 * H * gustVec;

    // Conservative bounding sphere culling around the tree (padded for wind sway)
    vec3 bCenter = origin + vec3(lean.x * H * .35 + crownBend.x * .5, H * .56,
                                 lean.y * H * .35 + crownBend.y * .5);
    float bRad = max(H * .85, W * 1.45) + length(crownBend) + .85;
    vec3 q = o - bCenter;
    float bProj = dot(q, v);
    float disc = bProj * bProj - (dot(q, q) - bRad * bRad);
    if (disc < 0.)
      continue;
    float sdisc = sqrt(disc);
    float tNear = -bProj - sdisc, tFar = -bProj + sdisc;
    if (tFar < .015 || tNear >= t)
      continue;

    float r = H * .026;
    // Smooth 5-segment exponential root-collar flare (seamless curve, no struts or cone seams)
    vec3 join = origin + vec3(lean.x * H * .81, H * .29, lean.y * H * .56);
    vec3 leader = join + vec3(lean.x * H * -.39 + crownBend.x * .48, H * .45,
                              lean.y * H * .44 + crownBend.y * .48);
    vec3 prevP = origin - vec3(0., .24, 0.);
    float prevR = r * 1.63;
    for (int ts = 1; ts <= 10; ts++) {
      float u = float(ts) / 10.0;
      float curve = sin(u * 4.8) * .022 * H * (1.-u);
      vec3 curP = mix(origin, join, u) + vec3(curve * sign(lean.x + .01), 0., curve * .4);
      float curR = r * (.68 + .81 * pow(1. - u, 2.2));
      limb(o, v, prevP, curP, prevR, curR, bark, base, seed, i, shadowOnly, t, norm, pigment,
           matId, hitTree, occl);
      prevP = curP;
      prevR = curR;
    }
    for(int l=0;l<6;l++){
      float a=float(l)/6., b=a+1./6.;
      limb(o,v,spinePoint(join,leader,a,seed),spinePoint(join,leader,b,seed),
          r*(.68-.55*a),r*(.68-.55*b),bark,base,seed,i,shadowOnly,t,norm,pigment,matId,hitTree,occl);
    }
    // Each arm carries lateral fans, rising from a shared crooked scaffold.
    vec3 crownCtr = mix(join,leader,.77);
    float crownRad = W;
    for(int j=0;j<15;j++){
      if(i==1 && (j==3||j==9||j==12))continue;
      float z=float(j),u=(z+.14+.69*hash(vec2(z,seed+4.)))/15.;
      if(i==0)u=pow(u,1.34);
      if(i==2)u=sqrt(u);
      float f=hash(vec2(seed*17.,z+3.));
      float az=z*2.39996+seed*6.28+1.51*f;
      vec2 side=vec2(cos(az),sin(az)),perp=vec2(-side.y,side.x);
      float arm=W*(.55+.46*f)*(1.-.59*u*u);
      float seg=floor(6.*u);
      vec3 joint=mix(spinePoint(join,leader,seg/6.,seed),spinePoint(join,leader,(seg+1.)/6.,seed),fract(6.*u));
      vec3 tip=joint+vec3(side.x*arm,H*(.105+.12*u+.068*f),side.y*arm);
      tip.xz+=vec2(1.38,.12)*u+crownBend*(.29+.23*u);
      if(i==1){
        tip.x+=.82*u+.31;
        tip.y-=.63*u+.43*max(0.,-side.x);
        tip.xz+=side*.43*max(side.x,0.);
      }
      if(i==2){
        tip.xz=mix(joint.xz,tip.xz,.64);
        tip.y+=.68*u;
      }
      if(i==0){
        tip.y-=.71*(1.-u)*max(.0,-side.x);
        tip.x+=.49*(1.-u);
      }
      vec3 elbow=mix(joint,tip,.35+.26*f);
      elbow.xz+=perp*(f-.5)*.77;
      elbow.y+=1.18*(hash(vec2(z,seed))-.16);
      elbow.xz=mix(joint.xz,elbow.xz,.79);
      float thick=r*(.405-.31*u)*(1.+.32*(f-.5));
      limb(o,v,joint,elbow,thick,.54*thick,bark,base,seed+z,i,shadowOnly,t,norm,pigment,matId,hitTree,occl);
      vec3 bend=mix(elbow,tip,.51)+vec3(perp.x*.28,.73*(f-.4),perp.y*.28);
      float radius=.27*thick+.006;
      limb(o,v,elbow,bend,.54*thick,radius,bark,base,seed+z,i,shadowOnly,t,norm,pigment,matId,hitTree,occl);
      limb(o,v,bend,tip,radius,.009,bark,base,seed+z+1.,i,shadowOnly,t,norm,pigment,matId,hitTree,occl);
      for(int k=0;k<5;k++){
        float K=float(k),g=hash(vec2(z+seed,K+13.));
        vec3 subBase=k<2?mix(elbow,bend,K*.5):mix(bend,tip,K*.5-1.);
        vec2 off=side*(.19+.37*g)+perp*((k%2==0?1.:-1.)*(.25+.63*g));
        vec3 endP=subBase+vec3(off.x,.10+.71*hash(vec2(K,z+seed)),off.y);
        float pendant=(i==0?.84:i==1?.43:.09)*(1.-u)*g;
        endP.y-=pendant*(.54+K*.28);
        if(i==1&&side.x<-.44)endP=mix(subBase,endP,.24+.73*g);
        endP.xz+=crownBend*.15;
        limb(o,v,subBase,endP,.022,.008,bark,base,seed+K,i,shadowOnly,t,norm,pigment,matId,hitTree,occl);
        vec3 radii=vec3(.72,.79,.69)*(.75+.5*g);
        if(i==1 && ((side.x<-.44 && (j<8||g<.48)) || (j<5 && k<3)))continue;
        if(i==1)radii*=1.13;
        if(i==2)radii*=.74;
        if(i==0)radii*=.90+.47*g;
        if(i==0&&j<6&&g<.29)continue;
        spray(o, v, subBase, endP, crownCtr, crownRad, radii, side * .25 + crownBend * .08,
              leafCol * (.76 + .32 * hash(vec2(z + K, seed * 31.))), seed + z * .3721 + K * .5149,
              flutter, i, shadowOnly, t, norm, pigment, matId, hitTree, occl, inHull);
      }
    }
  }
  return t < limit;
}

// Traverse rooted clumps in the grazing layer, including above the skyline.
void heath(vec3 eye,vec3 ray,vec3 sun,float start,float stop,float strength,inout vec3 color){
  if(start>min(27.,stop))return;
  vec2 dir=R*ray.xz;
  if(length(dir)<.02)return;
  vec2 side=normalize(vec2(-dir.y,dir.x));
  vec2 hd=length(uWindHeading)>.001?normalize(uWindHeading):normalize(vec2(1,.32));
  const float pitch=.146;
  vec2 grid=R*eye.xz/pitch;
  vec2 entry=grid+dir*start/pitch,id=floor(entry);
  vec2 safe=mix(vec2(-1),vec2(1),step(vec2(0),dir))*max(abs(dir),vec2(.0001));
  vec2 dt=pitch/abs(safe),next=(id+step(vec2(0),safe)-entry)*pitch/safe;
  float first=min(stop,27.);
  // Scan complete strips so blades can cross cell boundaries.
  bool major=abs(dir.x)>abs(dir.y);
  vec2 stepId=major?vec2(sign(dir.x),0):vec2(0,sign(dir.y));
  vec2 crossId=abs(stepId.yx);
  float inc=major?dt.x:dt.y;
  float mid=start+(major?next.x:next.y)-.5*inc;
  for(int j=0;j<187;j++){
    vec2 row=floor(grid+dir*mid/pitch);
    mid+=inc;
    if(mid>first+.66)break;
    for(int neighbor=-3;neighbor<=3;neighbor++){
    id=row+crossId*float(neighbor);
    vec2 center=(id+.06+.88*hash2(id))*pitch;
    vec2 rel=center-grid*pitch;
    float at=dot(rel,dir)/dot(dir,dir);
    if(at>.04 && at<first && abs(dot(rel,side))<.39){
      vec2 q=transpose(R)*center;
      float elevation=eye.y+ray.y*at;
      float slope=.145*clamp(q.y,-25.,34.)+.045*clamp(q.x,-25.,35.);
      if(elevation>slope+4.55)continue;
      float drainage=band(.23,.76,fb(q*vec2(.48,.19)+vec2(.19*q.y,8.)));
      float patchiness=.54*n(q*.76+14.)+.46*drainage;
      float seed=hash(id+9.);
      float heathPatch=band(.515,.76,.62*n(q*1.48+1.6)+.38*fb(q*.64)-.66*(drainage-.51));
      float h=(.151+.327*seed*seed)*(1.-.21*heathPatch)*(.41+1.02*patchiness)*(1.-band(17.,27.,at));
      if(abs(dot(rel,side))>.05+.78*h)continue;
      float y=eye.y+ray.y*at-height(q);
      if(y>0. && y<h){
        float phase=6.2831853*fract(uTime/3.)-dot(q,hd)*.42;
        float breeze=strength*(.146-.17*cos(phase)+.057*sin(2.*phase+seed*3.))*dot(side,R*hd);
        float x=-dot(rel,side);
        float vis=.066+.934*band(.27,.69,n(q*.42));
        // Trunk umbra widens in the penumbra across the downslope meadow.
        for(int a=0;a<3;a++){
          vec2 root=a==0?vec2(-2.95,3.2):a==1?vec2(4.15,5.8):vec2(2.92,11.4);
          vec2 toward=root-q;
          float run=dot(toward,normalize(sun.xz));
          float rise=run*(sun.y/length(sun.xz)-.121);
          float d=length(toward+vec2((a==0?-.21:.13)*rise,0.)-normalize(sun.xz)*run);
          vis*=1.-.94*(1.-band(.11,.38+.028*max(run,0.),d))*band(-.19,.04,run)*(1.-band(2.3,5.,rise));
          vis*=mix(.33,1.,band(.12,1.34,length(toward)));
        }
        for(int b=0;b<15;b++){
          vec2 r=hash2(id+float(b)*7.3);
          float u=y/(h*(.45+.55*r.x));
          if(u>=1.)continue;
          float lean=(r.y-.5)*(.66+.58*seed)+.22*(patchiness-.54);
          float stalk=step(.84,r.x)*(1.-heathPatch);
          lean*=1.-.56*stalk;
          float offset=lean*(.119+h*u*(.22+.56*u+.16*seed))+h*u*u*breeze;
          float d=abs(x-offset);
          float flowers=band(.22,.67,hash(id+vec2(37.,float(b))));
          float bloom=heathPatch*flowers*band(.46,.69,u)*(1.-band(.84,1.,u))*(.53+.47*r.x);
          float ear=(1.-heathPatch)*step(.91,r.x)*band(.73,.82,u)*(1.-band(.91,1.,u));
          float width=(.003+.003*seed+.003*band(14.,21.,at))*(1.-.94*u)+(.004*ear+.009*bloom)*(.72+.28*sin(u*174.+r.y*7.));
          float aa=max(.0008,.50*at/uResolution.y);
          float cover=(1.-band(width-aa,width+aa,d))*min(1.,width/aa);
          if(cover<.01)continue;
          vec3 blade=mix(vec3(.103,.052,.041),vec3(.37,.246,.058),band(.21,.62,patchiness+.24*(r.y-.5)));
          blade=mix(blade,mix(vec3(.141,.026,.042),vec3(.427,.127,.197),r.y),bloom);
          blade+=ear*vec3(.21,.135,.068);
          vec3 lit=blade*(.245+u*u*1.68)*(.52+r.x)*(vec3(.134,.212,.345)+vis*vec3(1.19,.81,.42));
          color=mix(color,lit+vec3(.0016*at),cover*(1.-band(17.,27.,at)));
          if(cover>.29)first=at;
        }
      }
    }
    }
  }
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec4 sampleStand(vec2 pixel) {
  int viewMode = (uView == 0 && uCamMode == 1) ? 1 : uView;
  bool neutralGray = (uLight == 3 || uLightMode == 1 || uDebug == 4);
  float windAmp = uWindStrength > 0. ? clamp(uWindStrength, 0., 1.) : .76;

  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (viewMode == 2) {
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
  vec2 uv = (2. * pixel - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));

  vec3 sun = normalize(uLight == 1 ? vec3(.38, .82, .42)
                                   : (uLight == 2 || uLightMode==2) ? vec3(.86, .16, .48) : uLightMode==3 ? vec3(-.3,.36,1.) : SUN);
  vec3 sunCol = uLight == 1 ? vec3(1.55, 1.50, 1.42) : vec3(2.35, 1.56, .88);
  vec3 skyAmb = vec3(.31, .407, .56);
  vec3 bounceCol = vec3(.14, .10, .055);

  float meadow=FAR;
  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int maxSteps = uReference ? 720 : 380;
  for (int i = 0; i < 720; i++) {
    if (i >= maxSteps || t > FAR)
      break;
    vec3 p = eye + t * v;
    gap = p.y - height(p.xz);
    if(gap<1.28 && t<28.)meadow=min(meadow,max(.0,lo-.55));
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    float minStep = max(.0018, t * .0012) * (uReference ? .45 : 1.0);
    t += max(minStep, min(gap / (.22 + max(0., -v.y) + SLOPE * length(v.xz)), FAR * .018));
  }

  vec3 color = sky(v, sun);
  if(hit && t>65.)hit=false;
  vec3 groundNormal = vec3(0., 1., 0.);
  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    float footprint = max(.0001, t / uResolution.y);
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal);

    float grain = fb(q / (UNIT * .026));
    float bumpScale = UNIT * .024;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .24 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    groundNormal = normal;
    albedo *= .86 + .22 * grain;

    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 48; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .25 + UNIT * .032);
    }
    float stDist, stOccl;
    vec3 stN, stC;
    int stMat, stTree;
    bool stHull;
    if (vis > .01 && trees(p + normal * max(.05, e * .65), sun, 38., mod(uTime,3.), windAmp, true, stDist,
                           stN, stC, stMat, stTree, stOccl, stHull))
      vis *= .18;

    float nd = max(dot(normal, sun), 0.);
    float rContact = rootContactAO(q);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) * rContact + bounceCol * (.5 - .5 * normal.y) +
                 sunCol * nd * vis;
    float litter=fb(q*vec2(46.,19.));
    color = albedo * illum * (.26+.78*litter) * vec3(.89,.75,.68);


    float haze = 1. - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(.40, .46, .52), sky(normalize(vec3(v.x, .04, v.z)), sun) * .84, .65);
    color = mix(color, fogCol, sat(haze*2.2));
  }

  float treeDist, treeOccl = 1.;
  vec3 treeN, treeC;
  int treeMat = 0, hitTree = -1;
  bool inHull = false;
  bool treeHit = trees(eye, v, hit ? t : FAR, mod(uTime,3.), windAmp, false, treeDist, treeN, treeC,
                       treeMat, hitTree, treeOccl, inHull);
  if (treeHit) {
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .40) / 1.40);
    float shadow = 1.;
    for (int j = 1; j <= 5; j++) {
      float reach = float(j * j) * .82;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = .22;
        break;
      }
    }
    float shT, shOccl;
    vec3 shN, shC;
    int shMat, shTree;
    bool shHull;
    if (trees(pos + treeN * .04 + sun * .08, sun, 24., mod(uTime,3.), windAmp, true, shT, shN, shC, shMat,
              shTree, shOccl, shHull))
      shadow *= treeMat==1?.51:.265;

    // Low golden backlit leaf translucency + golden rim contrasting against deep shaded inner crown
    float viewSun = sat(dot(v, sun));
    float fres = pow(1. - abs(dot(v, treeN)), 3.2);
    float outerRim = smoothstep(.35, .95, treeOccl);
    float backLit = pow(viewSun, 3.2) * (treeMat == 2 ? outerRim : 0.);
    backLit*=.32+1.16*abs(dot(treeN,sun));
    vec3 sss = treeC * vec3(1.90, 1.20, .30) * backLit * (.13 + .87 * shadow) * 1.48;
    vec3 rim = sunCol * fres * pow(viewSun, 1.6) * (treeMat == 2 ? .52 * outerRim : .08) *
               (.25 + .75 * shadow);
    vec3 amb = skyAmb * (.42 + .58 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .60;
    float dTerm = treeMat == 2 ? (wrapDiff * .65 + .35 * diffuse) : diffuse;
    color = treeC * (amb + shadow * sunCol * (.06 + .94 * dTerm) * treeOccl) + sss + rim;

    float haze = 1. - exp(-treeDist / HAZE);
    vec3 fogCol = mix(vec3(.40, .46, .52), sky(normalize(vec3(v.x, .04, v.z)), sun) * .84, .65);
    color = mix(color, fogCol, haze);
  }

  heath(eye,v,sun,meadow,treeHit?treeDist:(hit?t:FAR),windAmp,color);
  // Diagnostic modes
  if (uDebug == 1) {
    // Reference silhouette/coverage mask + sky-gap mask:
    //   R=tree silhouette, G=foliage/wood mask, B=sky-gap mask (bright cyan inside canopy hull)
    if (treeHit) {
      color = treeMat == 2 ? vec3(1.0, .92, .05) : vec3(1.0, .35, .05);
    } else if (!hit) {
      color = inHull ? vec3(.05, .82, 1.0) : vec3(.02, .06, .36);
    } else {
      color = vec3(.14, .14, .14);
    }
    return vec4(color,1.);
  }
  if (uDebug == 2) {
    // World normals from procedural geometry
    vec3 nOut = treeHit ? (treeN * .5 + .5) : (hit ? (groundNormal * .5 + .5) : vec3(0.));
    return vec4(nOut,1.);
  }
  if (uDebug == 3) {
    // Tree instance / part IDs
    if (treeHit) {
      if (hitTree == 0)
        color = treeMat == 2 ? vec3(.95, .64, .18) : vec3(.75, .20, .18);
      else if (hitTree == 1)
        color = treeMat == 2 ? vec3(.22, .85, .62) : vec3(.18, .42, .85);
      else
        color = treeMat == 2 ? vec3(.68, .92, .24) : vec3(.62, .24, .78);
    } else if (hit) {
      color = vec3(.22, .24, .20);
    } else {
      color = vec3(.06, .08, .12);
    }
    return vec4(color,1.);
  }

  color+=vec3(.53,.249,.079)*exp(-length(v-sun)*9.);
  color = aces(color * 1.14);
  if (neutralGray) {
    float l = dot(color, vec3(.2126, .7152, .0722));
    color = vec3(l);
  }
  return vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}

void main(){
  vec4 sum=vec4(0.);
  int count=uDebug==0||uDebug==4?4:1;
  vec2 offset=count==1?vec2(0.):vec2(.375,.125);
  for(int i=0;i<count;i++){
    sum+=sampleStand(gl_FragCoord.xy+offset);
    offset=vec2(-offset.y,offset.x);
  }
  fragColor=sum/float(count);
}
