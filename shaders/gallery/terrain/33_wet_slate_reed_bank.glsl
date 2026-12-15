#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-33-wet-slate-reed-bank
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Wind spring and gust deformation adapted from common/wind.glsl.
// Reflection virtual hit depth diagnostic inspired by 0beqz/realism-effects (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Wet dark cleaved slate bank beside a still/rippled reflective pool showing a bright sky break,
// with wind-swaying reeds arching across the reflected sky patch.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the static hero frame):
//   uView      : 0=static hero, 1=strafe along bank, 2=wind-only (static camera),
//                3=disocclusion sweep past foreground slate ledge, 4=abrupt camera cut
//   uLight     : 0=hero dramatic sky-break, 1=bright overcast/daylight, 2=grazing slate rim,
//                3=neutral grayscale (strict R==G==B)
//   uLightMode : 1=neutral grayscale (strict R==G==B, aliases uLight==3)
//   uCamMode   : 1=macro/close-up on wet slate meniscus & reed stems when uView==0
//   uDebug     : 0=raw beauty, 1=world normals, 2=linear depth + reflection virtual hit depth,
//                3=feature IDs (sky/slate/water/reed), 4=foliage rest-vs-deformed offset,
//                5=neutral grayscale (strict R==G==B)
uniform vec2 uResolution;
uniform float uTime, uWindStrength;
uniform vec2 uWindHeading; // world XZ; zero uses cross-bank gust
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
float fb2(vec2 p) { return .65 * n(p) + .35 * n(R * p * 2.07 + 11.3); }
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

// Flat-topped tilted angular cleaved slate slabs (Voronoi tilted planes, no puffy domes)
float slateSlabs(vec2 p, float scale) {
  vec2 g = R * p / scale;
  vec2 id = floor(g), f = g - id;
  float d1 = 8., d2 = 8., h = 0.;
  vec2 bestR = vec2(0.), bestId = id;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 o = vec2(float(i), float(j));
      vec2 cid = id + o;
      vec2 r = o + .18 + .64 * hash2(cid) - f;
      float d = dot(r, r);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        bestR = r;
        bestId = cid;
        h = hash(cid + 7.3);
      } else if (d < d2) {
        d2 = d;
      }
    }
  }
  float edge = sqrt(d2) - sqrt(d1);
  // Flat tilted cleavage plane per fractured slate slab with crisp chamfered fracture joints
  vec2 tilt = (hash2(bestId + 19.1) - .5) * .38 + vec2(-.12,-.055);
  float planeH = (.22 + .78 * h) + dot(-bestR, tilt);

  return mix(.19,planeH,min(1.,edge*10.));
}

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
  float flutter = smoothstep(.15, .75, load + .25 * strength);
  return vec3(strength * (.22 + .95 * bend),
              .16 * load + .45 * flutter * sin(8. * phase + flutterPhase - .55),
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
  float cycles = mod(seconds, 3. * period) / period - dot(restAnchorWorld, waveVector);
  float envelope = .84 + .16 * cos(6.28318530718 * cycles);
  float lag = .035 * (windTrait(persistentID, 0u) - .5);
  float flutterPhase = 6.28318530718 * windTrait(persistentID, 1u);
  vec3 response = windResponse((cycles - lag) * period, period,
                               clamp(intensity, 0., 1.) * envelope, flutterPhase);
  response.x *= mix(.82, 1.18, windTrait(persistentID, 2u));
  response.yz *= mix(.75, 1.25, windTrait(persistentID, 3u));
  return response;
}

const float WATER_Y = 0.0, FAR = 140.0, SLOPE = 5.2, HAZE = 480.0;
const vec3 EYE = vec3(1.12, 1.07, -4.25);
const vec3 LOOK = vec3(0.12, 0.02, 4.2);
const vec3 CLOSE = vec3(1.02,.52,-2.68);
const vec3 CLOOK = vec3(-.22,.12,-.65);
const vec3 CUT_B_EYE = vec3(-1.45, 1.45, 5.4);
const vec3 CUT_B_LOOK = vec3(0.35, 0.24, -0.4);
// Low golden-ivory sun gleaming through a dramatic break in dark slate storm clouds.
const vec3 SUN = normalize(vec3(.036,.155,.98));

// Sinuous slate shoreline and stepped bedding cleavage shelves.

float shoreX(float z){
 return -.65+.33*sin(1.37*z+.65)+.48*sin(.63*z+1.8)-.65*smoothstep(4.,9.,z);
}
float bedrock(vec2 p){
 float b=shoreX(p.y)-p.x;
 vec2 nose=(p-vec2(-.48,-1.95))*vec2(.77,1.95);
 float tongue=1.-max(abs(nose.y+.28*nose.x),max(abs(nose.x-.15*nose.y),dot(nose,vec2(.9,-.83))));
 b=max(b,tongue*.89);
 if(b<-.80 || p.y>12.)return -.44;
 // Inclined fracture fronts, offset at transverse joints.
 vec2 st=mat2(.88,-.475,.475,.88)*p;
 vec2 q=st+.018*vec2(n(p*8.),n(p*11.))+.007*vec2(n(p*36.),n(p*32.+7.));
 float split=q.y+.16*n(q*.9)+.063*n(q*3.2);
 // Stagger cross joints where one cleavage sheet slips over another.
 float span=split*2.37+.72*n(st*1.19)+.19*n(st*3.);
 float course=floor(span), f=fract(span);
 float drift=hash(vec2(course,15.));
 float joint=(q.x+(.11+.41*drift)*split+.17*n(q*1.7))*(.72+.95*drift)+drift*6.;
 float cut=floor(joint);
 float opening=band(.0,.024,.5-abs(fract(joint)-.5));
 float scale=hash(vec2(course,cut));
 float lip=band(.0,.049+.062*scale,f)*(1.-band(.88+.084*drift,1.,f));
 float fall=lip*(.18-.083*f)*(.39+.96*scale);
 float chip=slateSlabs(q*vec2(.42,1.33),.26);
 float ragged=band(.35,.8,fb2(st*2.));
 b+=.29*(fb(st*vec2(1.8,4.))-.5)+.055*(n(p*19.)-.5);
 float decay=band(.04,.63,.56-b+.39*(ragged-.5));
 float spall=slateSlabs(q*vec2(1.,2.2),.21);
 float relief=fall*opening*(1.-.72*decay)+chip*(.019+.093*ragged+.071*decay)
             +spall*(.006+.054*decay)+.012*n(q*vec2(7.,38.));
 return mix(-.44,min(.68,b*.18)-.099+relief+.11*(n(p*1.6)-.5),band(-.62,-.02,b))-.9*band(8.,12.,p.y);
}
float height(vec2 p){return max(0.,bedrock(p));}
// High-contrast moody slate-blue storm sky with a bright luminous cloud break reflected on water.
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  float phase=6.2831853*mod(uTime,3.)/3.;
  vec2 q=v.xz/(y+.12)*vec2(1.56,1.)+vec2(5.,9.);
  // Feathered low scud crossing a broader layer. Match the advected fields at wrap.
  float u=phase/6.2831853;
  vec2 shift=vec2(.138,.027);
  float low=mix(fb(q*2.48-shift*u),fb(q*2.48+shift*(1.-u)),band(.0,1.,u));
  float cloud=.83*fb(q)+.28*low+.098*fb(q*8.)+.061*fb(q*18.);
  float glow=pow(s,18.);
  float cover=band(.38,.89, cloud+.34*y-.21*pow(s,53.));
  vec3 c=mix(vec3(.7,.99,1.31),vec3(.15,.32,.55),band(.03,.45,y));
  c+=vec3(1.26,1.09,.67)*glow;
  c=mix(c,vec3(.055,.085,.112)*(.63+1.04*low)+vec3(.22,.21,.18)*glow,cover);
  c+=vec3(3.3,2.1,.79)*pow(s,128.)+vec3(2.,1.4,.8)*band(.9994,.99999,s);
  return c;
}


// Intersect distant belts on concentric shores. Angular height varies with azimuth.
vec3 sound(vec3 o, vec3 v,vec3 sun,out float depth){
 vec3 c=sky(v,sun);
 depth=FAR;
 vec2 d=v.xz/max(length(v.xz),.0001);
 for(int i=0;i<3;i++){
  float j=float(i), radius=46.+j*39.;
  float b=dot(o.xz,d);
  float t=(sqrt(max(.01,b*b+radius*radius-dot(o.xz,o.xz)))-b)/max(.001,length(v.xz));
  vec3 p=o+t*v;
  vec2 r=p.xz/radius;
  float a=r.x;
  float h=.023+.067*j+.079*(fb(r*7.+j*13.)-.5)+.022*(fb(r*30.+j)-.5);
  h+=.115*band(.08,.56,a)*float(i==0)-.088*exp(-sq((a+.018)*5.))+.072*exp(-sq((a+.43)*9.))*float(i==2);
  // A low exposed rock bench on the nearest point, sheltered woodland behind.
  float wood=band(.37,.68,fb2(r*13.+5.6*j))*(1.-.38*j);
  float point=band(.115,.28,a)*(1.-band(.33,.48,a));
  if(i==0){
    h+=.027*point+.032*band(.28,.32,a)*(1.-band(.35,.39,a))-.023*band(.46,.55,a);
    wood*=1.-point; h+=point*.019*(fb(r*90.)-.5);
  }
  if(i==2)h+=.056*max(0.,1.-abs(a+.47)*11.)-.028*band(.2,.6,a);
  float y=p.y/radius;
  h+=wood*.018*(.33+.67*fb(r*(236.+j*160.)));

  float stand=0.;
  if(i==0 && a>.12){
    float habitat=band(.13,.29,a)*(1.-.88*point)*band(.24,.66,n(r*29.));
    for(int k=0;k<3;k++){
      float site=a*(97.+47.*float(k))+float(k)*23.;
      vec2 size=hash2(vec2(floor(site),float(k)));
      float radial=abs(fract(site)-.23-.54*size.x);
      float taper=1.-radial*(1.81+.8*size.y);
      float needling=n(vec2(a*867.,y*665.));
      stand=max(stand,(.005+.022*size.y)*taper*habitat+.006*(needling-.6));
    }
  }
  if(y<h+stand+.002*(n(r*347.)-.5) && y>-.0001){
    vec2 q=vec2(a,y);
    // Broken buttresses slope down into the sound. Valley fog deepens below the shoulders.
    float bend=(fb2(q*16.+j)-.5)*.021+.007*(fb(q*84.)-.5);
    vec2 slope=vec2(a+.51*y*sign(a+.1)+bend,y);
    float spur=fb(slope*vec2(17,11)+j*23.);
    float rib=fb(slope*vec2(57,37)+spur*3.5);
    float cleft=band(.31,.69,rib*.39+.48*spur+.13*fb(q*110.));
    float crown=fb(q*vec2(390.,214.)+rib*4.);
    float tree=wood*band(.16,.58,crown)*band(.0,.015,y);
    float high=band(.003,.086,y);
    vec3 rock=mix(vec3(.016,.031,.036),vec3(.12,.135,.135),.72*cleft+.24*rib);
    rock=mix(rock,vec3(.023,.047,.039)*(.49+crown),tree);
    rock*=.65+.42*high;
    if(i==0){
      float cliff=point*band(.0,.009,y)*(1.-wood);
      float flake=fb(vec2(a*130.+y*87.,y*45.)+2.*rib);
      float fault=band(.4,.61,flake+.32*(crown-.5));
      rock=mix(rock,vec3(.118,.117,.101)*(.34+.58*fault)*(.42+.52*spur),cliff);
    }
    rock=mix(rock,vec3(.011,.028,.027)*(.62+crown),band(-.022,.001,y-h)*band(.12,.26,a)*float(i==0));
    float fog=exp(-max(y,0.)*(18.+17.*spur));
    float air=.036+.147*j+.185*fog;
    vec3 scatter=vec3(.32,.49,.66)+vec3(.86,.69,.42)*pow(sat(dot(v,sun)),14.);
    c=mix(rock,scatter,air);
    depth=t;
    break;
  }
 }
 return c;
}
void reedStem(vec3 o, vec3 v, vec2 rootXZ, float H, float leanX, float leanZ, float seed,
              float seconds, float windAmp, inout float t, inout vec3 norm, inout vec3 pigment,
              inout int hitId, inout vec3 restOff) {
  float rootY = bedrock(rootXZ);
  vec3 origin = vec3(rootXZ.x, rootY - .05, rootXZ.y);
  vec2 heading = any(notEqual(uWindHeading, vec2(0.))) ? normalize(uWindHeading)
                                                       : normalize(vec2(.92, .38));
  float flutter = 0.;
  vec2 bendXZ = vec2(0.);
  if (windAmp > 0.) {
    vec3 gust = windInstanceSample(seconds, 3., windAmp, origin, vec3(heading.x, 0., heading.y) / 9.0,
                                   uint(seed * 997. + 17.));
    bendXZ = (.166 * H) * (heading * gust.x + .32 * vec2(-heading.y, heading.x) * gust.y);
    flutter = gust.z;
  }

  vec3 restTip = origin + vec3(leanX, H * .95, leanZ);
  vec3 defTip = restTip + vec3(bendXZ.x, -.09 * length(bendXZ), bendXZ.y);
  vec3 bMid = .5 * (origin + defTip);
  float bRad = H * .87 + .41;
  vec3 q0 = o - bMid;
  float proj = dot(q0, v);
  if (proj * proj - (dot(q0, q0) - bRad * bRad) < 0.)
    return;

  // 6-segment graceful whip-arching reed culm (smooth curve + natural tip droop)
  vec3 prevD = origin;
  for (int s = 1; s <= 6; s++) {
    float u = float(s) / 6.0;
    float uPrev = float(s - 1) / 6.0;
    float uArch = pow(u, 1.85);
    float uDroop = -.08 * H * pow(u, 3.0) * (1. + .35 * length(vec2(leanX, leanZ)));
    float uBend = smoothstep(0., 1., u);
    vec3 curR = origin + vec3(leanX * uArch, H * u + uDroop, leanZ * uArch);
    vec3 disp = vec3(bendXZ.x * uBend, -.09 * length(bendXZ) * uBend, bendXZ.y * uBend);
    vec3 curD = curR + disp;

    vec3 axis = curD - prevD;
    float L = length(axis);
    if (L > .001) {
      axis /= L;
      vec3 q = o - prevD;
      float oy = dot(q, axis), dy = dot(v, axis);
      vec3 ox = q - oy * axis, dx = v - dy * axis;
      float r0 = mix(.0065,.0035, uPrev), r1 = mix(.0065,.0035, u);
      float pad = .00053 * length(o - prevD);
      float k = (r1 - r0) / L, r = max(r0, pad) + k * oy;
      float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r, c = dot(ox, ox) - r * r;
      float disc = b * b - a * c;
      if (disc > 0. && abs(a) > 1e-6) {
        float at = (-b - sqrt(disc)) / a;
        float y = oy + dy * at;
        if (at > .015 && at < t && y >= 0. && y <= L) {
          t = at;
          vec3 az = normalize(ox + dx * at);
          norm = normalize(az - k * axis);
          float fracU = uPrev + (y / L) / 6.0;
          vec3 baseStem = mix(vec3(.034,.044,.009), vec3(.158,.095,.028), fracU);
          float nodeRing = exp(-abs(fract(fracU * 5.) - .5) * 26.);
          pigment = mix(baseStem, vec3(.06, .05, .022), nodeRing * .62);
          hitId = 3;
          float uh = smoothstep(0., 1., clamp(fracU, 0., 1.));
          restOff = vec3(bendXZ.x * uh, -.09 * length(bendXZ) * uh, bendXZ.y * uh);
        }
      }
    }
    prevD = curD;
  }


  // Leaves on rotating vertical planes. Attach to the actual piecewise culm.
  for(int b=0;b<8;b++){
    float B=float(b), k=hash(vec2(seed*17.,B));
    bool head=b==7;
    if(head && hash(vec2(seed,1.))<.36)continue;
    float vigour=hash(vec2(seed,42.));
    float injury=hash(vec2(seed+3.,B+17.));
    if(!head && injury<.22*(1.-vigour))continue;
    float u=head?1.:.076+(.081+.031*vigour)*B+.091*k;
    float a=floor(u*6.)/6., h=fract(u*6.);
    float arch=mix(pow(a,1.85),pow(a+.16666667,1.85),h);
    float sag=mix(a*a*a,pow(a+.16666667,3.),h);
    float bend=mix(band(0.,1.,a),band(0.,1.,a+.16666667),h);
    vec3 off=vec3(bendXZ.x,-.09*length(bendXZ),bendXZ.y);
    vec3 attach=origin+vec3(leanX*arch,H*(u-.08*sag*(1.+.35*length(vec2(leanX,leanZ)))),leanZ*arch)+off*bend;
    float ang=head?.42*sin(seed*11.):seed*26.+B*(2.59+.56*vigour)+k*.93;
    vec2 axis=vec2(cos(ang),sin(ang));
    vec2 plane=vec2(-axis.y,axis.x);
    float den=dot(v.xz,plane);
    if(abs(den)<.015)continue;
    float at=dot((attach-o).xz,plane)/den;
    if(at<.015||at>=t)continue;
    vec3 delta=o+v*at-attach;
    float x=dot(delta.xz,axis), y=delta.y;
    float L=H*(head?.11+.103*k:.17+.23*k);
    if(!head)L*=(.45+.86*hash(vec2(seed,B+136.)))*(.68+.45*vigour);
    float f=(head?y:x)/L;
    if(f<0.||f>1.)continue;
    float bias=head?leanX*1.8/H+bendXZ.x/H+.14:.12+.96*hash(vec2(B,seed))+.36*u;
    float age=1.-u;
    float curve=head?.22+.29*k:.153+age*age*1.46+.68*k+.058*flutter;
    float crease=.28+.39*injury;
    float kink=max(0.,f-crease);
    if(!head && injury<.27 && f>.37+1.91*injury)continue;
    float w=(head?x:y)-L*f*(bias+(head?curve:-curve)*f);
    if(!head){
      w+=L*(kink*(.54-.47*vigour)+.024*f*sin(9.*f+seed*33.+flutter*.41));
    }
    float r=head?L*(.118+.108*k)*pow(max(.0001,sin(3.14159*pow(f,.75))),.84):.009*(.62+.58*k)*(1.-f*f)*(.74+.24*cos(f*(4.+7.*k)+seed));
    if(!head)r+=.0015*band(.31,.74,f)*(1.-band(.88,1.,f));
    float tufts=1.;
    if(head){
      // Sub-branches fan up from a curved central rachis.
      float side=w<0.?7.:0.;
      vec2 fibre=vec2(31.*(f-1.53*abs(w)/L)+side,w*52.);
      tufts=.14+.73*n(fibre+seed*17.)+.49*n(2.7*fibre+8.);
      r*=.38+.92*n(fibre*.37);
      r=max(.0016*(1.-f),r);
    }
    if(abs(w)>r*((head?.12:.28)+tufts))continue;
    t=at; hitId=3;
    float across=w/max(.0001,r);
    norm=head?normalize(vec3(across,.14,-1.)):normalize(vec3(axis.x*(2.*curve*f-bias)+plane.x*across,1.,axis.y*(2.*curve*f-bias)+plane.y*across));
    if(dot(norm,v)>0.)norm=-norm;
    pigment=head?mix(vec3(.076,.028,.012),vec3(.69,.4,.154),sat(tufts*(.47+.68*abs(across)))):
      mix(vec3(.042,.066,.012),vec3(.235,.133,.028),band(.33,1.,k+.24*f))*(.69+.45*abs(across)+.41*exp(-abs(across)*14.))*(.82+.34*injury);
    restOff=off*bend;
  }
}
bool traceReeds(vec3 o, vec3 v, float limit, float seconds, float windAmp, out float t,
                out vec3 norm, out vec3 pigment, out vec3 restOff) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  restOff = vec3(0);
  int hitId = 0;

  // Tight bounding box around the reed bank clump arching over the bright reflected sky patch
  vec3 bMin = vec3(-3.5,-1.,-1.65), bMax = vec3(2.75,3.3,7.7);
  vec3 invV = 1. / mix(v,vec3(1e-7),lessThan(abs(v),vec3(1e-7)));
  vec3 t0 = (bMin - o) * invV, t1 = (bMax - o) * invV;
  vec3 tMin = min(t0, t1), tMax = max(t0, t1);
  float tEnter = max(max(tMin.x, tMin.y), tMin.z);
  float tExit = min(min(tMax.x, tMax.y), tMax.z);
  if (tExit < max(.015, tEnter) || tEnter >= limit)
    return false;

  for (int i=0;i<49;i++){
    float I=float(i);
    vec2 h=hash2(vec2(I,15.41));
    float rz=i<20?.14+.92*h.y:i<32?1.69+.41*h.y:4.32+1.84*h.y;
    float rx=shoreX(rz)+mix(-.12,.26,h.x)+(i>=32?.06:0.);
    float H=(.54+1.39*hash(vec2(I,31.7)))*(i<20?1.:i<32?.47:.7);
    float leanX=H*(-.19+.5*hash(vec2(I,97.)));
    float leanZ=H*(h.y-.5)*.36;
    // Persistent seed for shape and wind response.
    float s1=h.x;
    reedStem(o, v, vec2(rx, rz), H, leanX, leanZ, s1 + I * .13, seconds, windAmp, t, norm,
             pigment, hitId, restOff);
  }
  return hitId == 3;
}

bool marchBedrock(vec3 o, vec3 v, float maxDist, int stepCap, out float t, out float lo) {
  t = 0.;
  lo = 0.;
  if (v.y < -.002 && o.y > WATER_Y)
    maxDist = min(maxDist, (o.y - WATER_Y) / -v.y + .05);
  int maxSteps = uReference ? min(520, stepCap * 2) : stepCap;
  for (int i = 0; i < 520; i++) {
    if(i>=maxSteps || t>maxDist){
      if(v.y<-.001 && o.y>0. && -o.y/v.y<=maxDist){
        t=-o.y/v.y;lo=t;return true;
      }
      return false;
    }
    vec3 p = o + t * v;
    if((p.z>12. && v.z>=0.)||(p.x>1.5 && v.x>=0.)){
       if(v.y>=0.)return false;
       t=-o.y/v.y;
       lo=t;
       return t<=maxDist;
    }
    float gap = p.y - height(p.xz);
    if(p.x>1.3 && v.x<0. && gap>.0){t+=min((p.x-1.2)/(-v.x),gap/max(.01,-v.y));continue;}
    if (gap <= 0.)
      return true;
    lo = t;
    float minStep = max(.0015, t * .00045) * (uReference ? .45 : 1.0);
    t += max(minStep, min(gap / (.22 + max(0., -v.y) + SLOPE * length(v.xz)), maxDist * .09));
  }
  return false;
}

vec3 slateNormal(vec3 p, float t) {
  vec2 q = p.xz;
  float footprint = max(.0001, t / uResolution.y);
  float e = max(.0017, footprint * .74);
  vec2 dx = vec2(e, 0.);
  float hx = bedrock(q + dx) - bedrock(q - dx), hz = bedrock(q + dx.yx) - bedrock(q - dx.yx);
  vec3 N = normalize(vec3(-hx, 2. * e, -hz));
  float bumpScale = .055;
  float fade = 1. - band(.12, .85, footprint / bumpScale);
  // Non-periodic cleaved slate micro-grain along bedding strike
  vec2 b = vec2(dot(q, vec2(1.45, -.52)) / bumpScale + p.y * 1.4,
                dot(q, vec2(.52, 1.45)) / (bumpScale * 2.8));
  float gX = fb2(b + vec2(.08, 0.)) - fb2(b - vec2(.08, 0.));
  float gZ = fb2(b + vec2(0., .08)) - fb2(b - vec2(0., .08));
  // Exfoliation on steep broken faces varies along strike and through depth.
  vec2 joint=vec2(dot(p.xz,vec2(.79,.61))*21.,(p.y+.14*p.z-.11*p.x)*92.);
  float face=1.-band(.15,.78,N.y);
  float split=fb2(joint+fb2(q*11.)*2.)-.5;
  vec2 grit=vec2(p.x+.46*p.y,p.z-.49*p.y);
  float rough=.094+.164*n(grit*12.);
  N=normalize(N+rough*(vec3(n(grit*104.),n(grit*170.),n(grit*153.+38.))-.5)*fade);
  N=normalize(N+face*vec3(.27*split,.31*split,.23*(n(joint*.63)-.5)));
  vec3 res = normalize(N + fade * .22 * vec3(gX * .9 + gZ * .3, 0., -gX * .35 + gZ * .85));

  return normalize(res);
}

vec3 shadeSlate(vec3 p, vec3 N, vec3 v, vec3 sun, vec3 sunCol, vec3 skyAmb) {
  vec2 q = p.xz;
  vec2 axis=vec2(p.x*.86+p.z*.52,p.z*.86-p.x*.52);
  vec2 face=axis+vec2(p.y*.51,p.y*1.31);
  float weather=fb(face*4.6);
  float chip=n(face*116.)*.6+.4*n(face*243.);
  float bedding=p.y+axis.y*.23+axis.x*.082+.009*fb(face*11.);
  float split=fb2(vec2(axis.x*9.,bedding*88.));
  float lamina=band(.49,.71,fb2(vec2(axis.x*15.,bedding*151.)))*(1.-band(.24,.79,N.y));
  float joint=abs(axis.x+.28*axis.y+.067*fb(face*13.)+.32*n(face*2.1)+.86);
  float vein=(1.-band(.001,.008,joint))*band(.16,.54,weather);
  vec3 drySlate=mix(vec3(.047,.065,.087),vec3(.109,.118,.124),band(.23,.77,weather));
  drySlate*=.47+.75*split+.77*chip;
  drySlate+=vec3(.058,.059,.06)*lamina*(.38+chip)+vein*vec3(.28,.23,.18);
  float wet=1.-band(.11,.52,p.y+.29*(weather-.5));
  vec3 wetSlate=drySlate*(1.-.28*wet);
  float moss=band(.52,.73,weather+.52*(chip-.5))*band(.37,.76,N.y)*band(.09,.21,p.y);
  wetSlate=mix(wetSlate,vec3(.097,.104,.041)*(.13+1.47*chip),moss);
  float shade=1.,ao=0.;
  for(int i=0;i<7;i++){
    float r=.018*exp2(float(i)*.86);
    float gap=p.y+sun.y*r-bedrock(q+sun.xz*r);
    shade=min(shade,band(-.08,.18,(gap+.007)/r));
    if(i<5) ao+=sat((bedrock(q+N.xz*r)-p.y)/r)*.115+.065*sat(-gap/r);
  }
  float grain=split*.37+chip*.63;
  float nd = max(dot(N, sun), 0.);
  vec3 env = sky(reflect(v, N), sun);
  float mineralBreak = .42 + .58 * grain;
  float fres = (mix(.031, .125, wet) + mix(.08, .39, wet) * pow(1. - sat(dot(-v, N)), 4.5)) *
               mix(.55, 1.0, mineralBreak);
  vec3 hv = normalize(sun - v);
  float spec = pow(max(dot(N, hv), 0.), mix(36., 86., wet)) * mix(.09, .57, wet) * mineralBreak;
  // Skylight from the long cloud opening on smooth, recently splashed facets.
  vec3 r=reflect(v,N);
  float sheen=band(.28,.81,N.y)*wet*wet*band(.04,.39,r.y)*exp(-6.*sq(r.x-.07)-4.*sq(r.y-.33));
  env+=vec3(1.42,1.35,1.16)*sheen;
  vec3 diff = wetSlate * (skyAmb * (.53 + .47 * N.y) + sunCol * nd * shade);
  return (1.-min(.64,ao))* (mix(diff, env * (.54 + .98 * wet)*band(-.04,.32,reflect(v,N).y), fres * (.53+.47*shade)*(.21+.79*band(.12,.68,N.y))) + sunCol * spec*shade);
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec3 sampleBank(vec2 coord) {
  int viewMode = (uView == 0 && uCamMode == 1) ? 5 : uView;
  bool neutralGray = (uLight == 3 || uLightMode == 1 || uDebug == 5);
  float windAmp = uWindStrength > 0. ? clamp(uWindStrength, 0., 1.)
                                     : .68;

  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) {
    // Strafe preset
    float s = .55 + .75 * sin(uTime * 2.0943951);
    eye = EYE + vec3(s, 0., .15 * cos(uTime * 2.0943951));
    look = LOOK + vec3(.35 * s, 0., 0.);
  } else if (viewMode == 3) {
    // Disocclusion preset: sweeps past foreground slate spur
    float u = .5 - .5 * cos(uTime * 2.0943951);
    eye = mix(vec3(-.15, .58, -2.95), vec3(1.35, .86, -3.45), u);
    look = vec3(.05, .36, 3.6);
  } else if (viewMode == 4) {
    // Cut preset: jumps between hero view and reverse/bank cut
    bool cutB = (fract(uTime / 3.0) >= .5);
    if (cutB) {
      eye = CUT_B_EYE;
      look = CUT_B_LOOK;
    }
  } else if (viewMode == 5) {
    // Macro close-up
    eye = CLOSE;
    look = CLOOK;
  }

  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * coord - uResolution) / uResolution.y;
  vec3 v = normalize(f + .52 * (uv.x * right + uv.y * up));

  vec3 sun = normalize(uLight == 1 ? vec3(.38, .82, .42)
                                   : uLight == 2 || uLightMode==2 ? vec3(.88, .18, .44) : uLightMode==3 ? vec3(-.41,.115,1.) : SUN);
  vec3 sunCol = uLight == 1 ? vec3(1.45, 1.42, 1.36) : vec3(2.20, 1.62, 1.02);
  vec3 skyAmb = vec3(.64,.83,1.11);

  float t = FAR, lo = 0.;
  bool hitGround = marchBedrock(eye, v, FAR, 380, t, lo);
  if (hitGround) {
    for (int i = 0; i < 8; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
  } else {
    t = FAR;
  }

  float rT;
  vec3 rN, rCol, rOff;
  bool hitReed = traceReeds(eye, v, t, mod(uTime,3.), windAmp, rT, rN, rCol, rOff);

  float distant; vec3 color = sound(eye,v,sun,distant);
  vec3 worldN = distant<FAR ? normalize(vec3(-v.x,.24,-v.z)) : vec3(0.);
  int featureId = distant<FAR ? 1 : 0; // 0=sky, 1=slate, 2=water(sky refl), 3=reed, 4=water(geom refl)
  float primDepth = hitReed ? rT : min(t,distant);
  float reflVirtDepth = 0.;
  bool isWater = false;

  if (hitReed) {
    featureId = 3;
    worldN = rN;
    float viewSun = sat(dot(v, sun));
    float wrap = sat((dot(rN, sun) + .38) / 1.38);
    vec3 sss = rCol * vec3(.95,.81,.34) * pow(viewSun, 2.6) * 1.05;
    vec3 rim = sunCol * pow(1. - abs(dot(v, rN)), 2.5) * pow(viewSun, 1.4) * .045;
    color = rCol * (skyAmb * (.55 + .45 * rN.y) + sunCol * wrap * .85) + sss + rim;
    color*=.37+.63*band(.04,1.29,(eye+rT*v).y);
    float haze = 1. - exp(-rT / HAZE);
    color = mix(color, sky(vec3(v.x, .04, v.z), sun) * .85, haze);
  } else if (hitGround && t<distant) {
    vec3 p = eye + t * v;
    float bedY = bedrock(p.xz);
    float depth = max(0., WATER_Y - bedY);
    if (depth > .001) {
      isWater = true;
      featureId = 2;
      // Gentle coherent long-wavelength water ripples so reed reflections stay unbroken
      float phase=6.2831853*mod(uTime,3.)/3.;
      vec2 w=p.xz;
      float field=n(w*.83);
      float footprint=t*t/max(550.,uResolution.y)+t/uResolution.y;
      // A secondary train crossing the longer, oblique wind waves.
      vec2 waves=vec2(.0);
      float shoal=band(.01,.18,depth);
      float gust=n(w*1.65+vec2(.17*cos(phase),.11*sin(phase)));
      float crossWind=cos(dot(w,vec2(-34.,17.))+4.*field+gust*2.-6.*phase);
      waves+=vec2(-.76,.38)*crossWind*(1.-band(.03,.098,footprint))*(.32+.72*gust);
      for(int j=0;j<7;j++){
        float i=float(j);
        float k=2.9*exp2(.82*i);
        vec2 dir=normalize(vec2(.88*cos(i*4.+.4),.76+.38*sin(i)));
        float fade=1.-band(.7,4.,k*footprint);
        waves+=dir*fade*(.48+.044*i)*cos(dot(w,dir)*k-phase*floor(.5+sqrt(k*9.8)*.47746)+field*(i+1.));
      }
      float ripAmp=(.005+.015*windAmp)*(.28+.88*field+.31*gust)*(.23+.77*shoal);
      vec3 wn=normalize(vec3(waves.x*ripAmp,1.,waves.y*ripAmp));
      worldN = wn;
      vec3 reflDir = reflect(v, wn);
      reflDir.y=max(.0001,reflDir.y);

      float rtG, rLo;
      bool rHitG = marchBedrock(p + wn * .003, reflDir, 45., 110, rtG, rLo);
      if (!rHitG)
        rtG = 45.;
      float rtR;
      vec3 rRN, rRC, rROff;
      bool rHitR = traceReeds(p + wn * .003, reflDir, rtG, mod(uTime,3.), windAmp, rtR, rRN, rRC, rROff);

      vec3 reflCol = sound(p,reflDir,sun,reflVirtDepth); if(reflVirtDepth<FAR)featureId=4;
      if (rHitR) {
        featureId = 4;
        reflVirtDepth = rtR;
        // Natural backlit + sky-lit reed reflection (rich olive-amber rather than pitch-black razor lines)
        float rViewSun = sat(dot(reflDir, sun));
        float rWrap = sat((dot(rRN, sun) + .40) / 1.40);
        vec3 rSss = rRC * vec3(1.35, 1.12, .45) * pow(rViewSun, 2.4) * .80;
        reflCol = rRC * (skyAmb * (.65 + .35 * rRN.y) + sunCol * rWrap * .75) + rSss;
      } else if (rHitG) {
        featureId = 4;
        reflVirtDepth = rtG;
        vec3 rp = p + wn * .003 + rtG * reflDir;
        vec3 rSN = slateNormal(rp, t + rtG);
        reflCol = shadeSlate(rp, rSN, reflDir, sun, sunCol, skyAmb);
      }

      float fres = .025 + .94 * pow(1. - sat(dot(-v, wn)), 4.6);
      // View the submerged edge through the air/water interface.
      vec3 waterBase=vec3(.018,.047,.052);
      if(t<6. && p.x<1.52){
        vec3 through=refract(v,wn,.7502);
        float l=.0, prev=.0;
        for(int k=0;k<17;k++){
          vec3 z=p+l*through;
          float gap=z.y-bedrock(z.xz);
          if(gap<.0)break;
          prev=l; l+=max(.004,.46*gap);
        }
        for(int k=0;k<4;k++){
          float m=.5*(l+prev);
          vec3 z=p+m*through;
          if(z.y>bedrock(z.xz))prev=m;else l=m;
        }
        vec3 floorPos=p+l*through;
        vec3 sn=slateNormal(floorPos,t+l);
        float sand=fb2(floorPos.xz*29.);
        vec3 bedCol=mix(vec3(.037,.043,.039),vec3(.132,.119,.084),sand*sand)*(.27+.52*sn.y);
        waterBase=mix(waterBase,bedCol,exp(-l*vec3(4.,2.9,2.4))*(1.-band(4.,6.,t))*(1.-band(.98,1.52,p.x)));
      }
      color = mix(waterBase, reflCol, fres);
      color*=.71+.29*band(.0,.05,depth);
      color+=vec3(.074,.079,.07)*exp(-depth*123.)*(.3+.7*field);
      color += sunCol * pow(max(dot(reflDir, sun), 0.), 630.) * .36;
    } else {
      featureId = 1;
      worldN = slateNormal(p, t);
      color = shadeSlate(p, worldN, v, sun, sunCol, skyAmb);
    }
    float haze = 1. - exp(-min(24.,t) / HAZE);
    color = mix(color, sky(vec3(v.x, .04, v.z), sun) * .85, sat(haze));
  }

  // Diagnostic modes
  if (uDebug == 1) {
    vec3 nOut = featureId > 0 ? (worldN * .5 + .5) : vec3(0.);
    return nOut;
  }
  if (uDebug == 2) {
    // Linear depth (R) + reflection virtual hit depth (G) + reflection/feature validity (B)
    float dLin = featureId > 0 ? sat(primDepth / 30.0) : 0.0;
    float dRefl = isWater ? sat((primDepth + reflVirtDepth) / 60.0) : 0.0;
    float flag = isWater ? 1.0 : (featureId == 3 ? .55 : (featureId == 1 ? .22 : 0.05));
    return vec3(dLin,dRefl,flag);
  }
  if (uDebug == 3) {
    // Feature IDs: 0=sky, 1=slate bank, 2=water(sky reflection), 3=reed, 4=water(reed/slate reflection)
    if (featureId == 1)
      color = vec3(.62, .42, .22);
    else if (featureId == 2)
      color = vec3(.14, .78, .92);
    else if (featureId == 4)
      color = vec3(.08, .44, .70);
    else if (featureId == 3)
      color = vec3(.34, .92, .28);
    else
      color = vec3(.08, .12, .26);
    return color;
  }
  if (uDebug == 4) {
    // Foliage rest-vs-deformed correspondence offset on reeds
    if (featureId == 3)
      color = clamp(.5 + rOff * 3.8, 0., 1.);
    else
      color = vec3(.06, .06, .08);
    return color;
  }

  color = aces(color * 1.12);
  if (neutralGray) {
    float l = dot(color, vec3(.2126, .7152, .0722));
    color = vec3(l);
  }
  return color;
}
void main(){
  if(uDebug>0 && uDebug<5){fragColor=vec4(sampleBank(gl_FragCoord.xy),1.);return;}
  vec3 sum=vec3(0.);
  vec2 o=vec2(.375,.125);
  for(int i=0;i<4;i++){
    sum+=sampleBank(gl_FragCoord.xy+o);
    o=vec2(-o.y,o.x);
  }
  fragColor=vec4(pow(max(sum*.25,0.),vec3(1./2.2)),1.);
}
