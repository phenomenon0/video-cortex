#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-07-braided-outwash
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Braided glacial outwash plain: milky turquoise meltwater weaving around wet slate gravel bars.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .54 * n(p) + .27 * n(R * p * 2.03 + 17.) + .13 * n(p * 4.19 - 8.) +
         .06 * n(R * p * 8.37);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8., c = 9., k = 0.;
  for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(i, j);
      float h = hash(id);
      vec2 v = id + .12 + .76 * vec2(h, hash(id + 37.)) - p;
      float d = dot(v, v);
      if (d < a) {
        c = a;
        a = d;
        k = h;
      } else
        c = min(c, d);
    }
  return vec3(sqrt(a), sqrt(c) - sqrt(a), k);
}

const float UNIT = 32., FAR = 1350., SLOPE = 2.8, HAZE = 565., WAVE = 1.15, WDEPTH = 0.48;
// Glacial rock-flour milky turquoise-cyan water
const vec3 WATERC = vec3(.034,.144,.157);
const vec3 EYE = vec3(-24, 22, 44);
const vec3 LOOK = vec3(6, 0, -65);
const vec3 CLOSE = vec3(-6.45, 1.37, 24.45);
const vec3 CLOOK = vec3(-3, -.32, 21);
const vec3 REVERSE = vec3(38, 9, 140);
const vec3 RLOOK = vec3(-5, 0, -29);
const vec3 SUN = vec3(-.86,.63,-.40);

// Signed bed elevations of the trunk, distributaries and abandoned chutes.
vec3 threadAt(float z,float k){
  float h=k*13.37, a=abs(k);
  float x=9.*sin(.031*z)+4.*sin(.077*z)+7.2*k+
    19.*(n(vec2(z*.022,h))-.5)+8.*sin(z*.052+k*1.85);
  float pulse=n(vec2(z*.047+30.,h+1.));
  float order=a<.5?1.:a<1.5?.38:a<2.5?.19:.12;
  if(k<-.5 && k>-1.5)x+=5.6*exp(-.009*(z-29.)*(z-29.));
  float w=(.56+5.8*order)*(.46+1.22*pulse);
  if(k>1.5 && k<2.5)w*=1.+1.4*exp(-.016*(z-22.)*(z-22.));
  float scour=.13+.81*order+.32*(n(vec2(z*.033,h+15.))-.5);
  if(a>1.5)scour-=.36*band(.28,.68,n(vec2(z*.017,h-4.)));
  return vec3(x,w,scour);
}
float braid(vec2 p){
  float x=p.x-3.4*(fb(p*vec2(.21,.12))-.5);
  // A chute cutting across the inside bar rejoins the main thread below the bend.
  float crossBar=abs(x-(8.+1.43*(p.y-9.)+.9*sin(.38*p.y)));
  float bed=.49-.93*(1.-band(.12,2.61+.89*sin(.51*p.y),crossBar))*band(-15.,-8.,p.y)*(1.-band(13.,19.,p.y));
  for(int i=-3;i<=3;i++){
    vec3 c=threadAt(p.y,float(i));
    float u=(x-c.x)/c.y;
    float d=abs(u);
    float side=sign(u)*(n(vec2(p.y*.043,float(i)+8.))-.5);
    bed=min(bed,mix(-c.z,.51,band(.12,1.58+side,d)));
  }
  // Relict low-water grooves and a medial shoal
  float swale=abs(fb(p*vec2(.23,.054)+7.)-.46);
  bed-=.22*(1.-band(.014,.16,swale))*(1.-band(23.,36.,abs(p.x)))*band(.23,.57,fb(p*.16))*band(.04,.39,bed);
  vec2 m=(p-vec2(5.5,16.))/vec2(3.4,8.);
  m.x-=.84*m.y;
  return bed+1.12*(1.-band(.12,1.26,length(m)+.53*(fb(p*.47)-.5)));
}
vec2 current(vec2 p){
  p.x-=3.4*(fb(p*vec2(.21,.12))-.5);
  float slope=0.,sum=0.;
  for(int i=-3;i<=3;i++){
    float k=float(i);
    vec3 c=threadAt(p.y,k);
    float d=(p.x-c.x)/c.y;
    float w=max(.01,c.z)/(.21+d*d*d*d);
    slope+=w*(threadAt(p.y+.5,k).x-threadAt(p.y-.5,k).x);
    sum+=w;
  }
  float dist=abs(p.x-(8.+1.43*(p.y-9.)+.9*sin(.38*p.y)));
  float branch=(1.-band(.12,2.61+.89*sin(.51*p.y),dist))*band(-15.,-8.,p.y)*(1.-band(13.,19.,p.y));
  return normalize(vec2(mix(slope/sum,1.43+.342*cos(.38*p.y),branch),1.));
}
// Two overlapping parcels, with zero weight at each reseed.
vec3 parcel(vec2 p,vec2 dir,float t,float px){
  vec2 r=p-3.18*(t-.5)*dir;

  float eddy=fb(r*1.61);
  eddy=mix(eddy,fb(r*vec2(3.7,1.25)),.37);
  eddy=mix(eddy,.5,band(.08,.54,px));
  vec2 rip=R*r*4.7+1.42*eddy;
  float detail=1.-band(.035,.19,px);
  float chop=(n(rip)-.5)*detail;
  chop+=.31*(n(rip*1.83)-.5)*(1.-band(.012,.06,px));
  return vec3(eddy-.5,chop+(n(r*2.9)-.5)*.64,
       band(.61,.84,eddy+.42*chop)*(.43+.57*detail));
}
float grade(vec2 p) { return -.012 * p.y; }
// Randomly offset flattened clasts, contained within staggered cells.
vec2 cobble(vec2 p,float scale){
  vec2 a=R*p/scale;
  a+=.49*vec2(n(a*.61),n(a*.52+6.));
  a.x+=hash(vec2(floor(a.y),13.));
  vec2 id=floor(a);
  float h=hash(id+4.);
  if(hash(id-17.)<.19)return vec2(0.);
  vec2 f=fract(a)-.5-.15*(vec2(hash(id),hash(id-5.))-.5);
  f.x+=f.y*(hash(id+11.)-.5)*.93;
  f*=vec2(1.+1.12*hash(id+21.),1.+.54*hash(id-43.));
  float r=.143+.204*h;
  f+=.066*vec2(n(p*27.),n(p*29.+8.))-.033;
  float cap=max(0.,min(r*r-dot(f,f),r*(1.53*r-abs(f.x+.52*f.y)-.54*f.y)));
  cap=min(cap,max(0.,r*(.47*r+.38*f.x-.26*f.y)));
  return vec2(scale*(.21+.49*hash(id+18.))*sqrt(cap),h);
}
// Coarse lag on scoured low bars. Sand buries most of the clasts on old crests.
float sorting(vec2 q){
  return band(.31,.62,fb(q*vec2(.48,.19))+.26*(fb(q*vec2(1.3,.53))-.5));
}
vec2 shingle(vec2 q,float lag){
  vec2 c=cobble(q,.235), boulder=cobble(q,.57), pebble=cobble(R*q,.104);
  c.x*=.24+.91*lag;
  boulder.x*=lag*lag*1.52;
  pebble.x*=1.08-.27*lag;
  if(boulder.x>c.x)c=boulder;
  if(pebble.x>c.x)c=pebble;
  return c;
}
vec3 camera;
float height(vec2 p) {
  float d = braid(p), bank = abs(p.x - 9. * sin(.042 * p.y));
  float bars=.47+d+.43*(fb(p*vec2(.44,.115))-.5)+.29*(fb(p*.092)-.5);
  float side=sign(p.x);
  float toe=bank - 16.*(fb(p*.036)-.5)-9.*sin(.024*p.y+side);
  float terrace=1.08*band(32.,42.,toe)+2.7*band(42.,62.,toe);
  float flank=0.;
  if(bank>29.) {
    vec2 r=vec2(abs(p.x),p.y+side*630.);
    float spur=fb(r*.009);
    float apron=toe-52.-53.*(spur-.4);
    vec2 g=vec2(r.x*.020,r.y*.037+.35*n(r*.06));
    float ribs=ridge(g);
    float rise=side>0.?.37:1.07;
    flank=rise*band(0.,135.,apron)*(15.+81.*spur+22.*ribs)+
       band(0.,49.,apron)*(7.*ridge(g*2.1)+2.8*ridge(p*.22));
    // Resistant remnant above a talus ramp
    vec2 h=(p-vec2(89.,-119.))/vec2(58.,109.);
    h.x+=.18*h.y;
    float scarp=1.-length(h)+.24*(fb(p*vec2(.061,.031))-.5)+.09*(ridge(p*.28)-.5);
    float split=abs(h.y-.19+.39*h.x+.09*ridge(p*.12));
    scarp-=.21*(1.-band(.04,.31,split));
    float crown=5.+12.*band(.04,.27,split)+10.*ridge(g*.76)-9.*h.y;
    float stack=band(-.15,.5,scarp)*9.+band(.08,.75,scarp)*crown;
    stack+=band(.01,.46,scarp)*(2.7*ridge(p*.206)+1.45*ridge(p*.49)+.61*ridge(p*1.17));
    flank=max(flank,stack*band(29.,49.,bank));
  }
  // Hanging cirque beyond the braid belt
  if(p.y < -240.) {
    vec2 m=R*p*.008;
    float mass=max(107.-.56*abs(p.x-101.)-.51*abs(p.y+713.),112.-.59*abs(p.x+133.)-.42*abs(p.y+545.));
    float ribs=87.*(ridge(m)-.58)+31.*(ridge(m*2.9)-.5)+12.*(ridge(m*6.)-.5);
    flank=max(flank,max(0.,mass+ribs)* (1.-band(-430.,-240.,p.y)));
  }
  float bed=-.53+bars+terrace+flank+.12*fb(p*1.2);
  float px=length(p-camera.xz)/uResolution.y;
  if(bed>.55 && bed<45.){
    float heath=band(.55,1.89,bed)*(1.-band(14.,45.,bed))*band(.32,.69,fb(p*.22));
    bed+=heath*(.28*ridge(p*1.7)+.28*fb(p*3.6)+.29*fb(p*.95));
  }
  if(bed<2. && bed>-.23){
    float lag=sorting(p);
    float stones=shingle(p,lag).x;
    if(px<.028)stones=max(stones,cobble(p*R,.053).x*(1.-band(.009,.028,px)));
    bed+=mix(stones,.014,band(.026,.17,px))*band(-.23,-.05,bed)*(1.-band(.7,2.,bed));
  }
  return grade(p)+bed;
}
float water(vec2 p) { return grade(p); }

vec3 material(vec3 p, vec3 N, float px) {
  float lift = p.y - grade(p.xz);
  float grain = mix(fb(p.xz * 2.8),.5,band(.04,.35,px));
  // Dark basaltic-slate outwash cobbles & lighter dry silt-dusted shingle bars
  vec3 darkShingle = vec3(.091,.089,.094);
  vec3 dryGravel = vec3(.26, .226, .19);
  vec3 gravel = mix(darkShingle, dryGravel, grain);
  float wet = 1. - band(.0, .18, lift + .10 * (grain - .5));
  // Golden-olive subalpine willow/sedge scrub on stable raised terraces
  float scrub = band(.58, 2., lift) * band(.34, .62, fb(p.xz * .22));
  vec3 scrubCol = mix(vec3(.022,.040,.012), vec3(.182,.139,.053), fb(p.xz * .09));
  vec3 stone=mix(vec3(.052,.059,.072),vec3(.24,.215,.193),fb(vec2(p.z,p.x+.76*p.y)*.31));
  vec2 face=vec2(p.z+.53*p.x,p.y+.14*p.z-.18*p.x);
  float seams=fb(face*vec2(.46,1.83)+1.7*fb(face*.3));
  stone*=mix(1.,.39+1.27*seams,1.-band(.26,1.15,px));
  float turf=band(.57,.95,N.y+.4*(fb(p.xz*.075)-.5))* (1.-band(43.,83.,lift));
  float snow=band(78.,104.,lift+96.*(N.y-.65)+39.*(fb(p.xz*.075)-.5));
  scrubCol*=.56+.71*fb(p.xz*2.4)+.19*scrub;
  turf*=band(.19,.53,fb(p.xz*.19)+.21*scrub);
  return mix(mix(gravel*(1.-.27*wet),mix(stone,scrubCol,turf),band(.65,2.3,lift+.57*(grain-.5))),vec3(.95,1.,1.15),snow);
}

float clasts(vec2 q, float diameter, float px) {
  vec3 c = cells(q / diameter);
  float support = 1. - band(.16, .43, c.x);
  return (support * (.4 + c.z) * (.48 + .52 * n(q / diameter * 4.)) - .17) *
         (1. - band(.12, .9, px / diameter));
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.047,.155,.31);
  vec3 horizon = mix(vec3(.68, .77, .84), vec3(.96, .82, .64), pow(s, 2.8));
  vec3 c = mix(horizon, zenith, pow(sat(y), .48));
  c += vec3(.48, .33, .16) * pow(s, 7.) * (1. - .55 * sat(y));
  vec2 q = v.xz / (y + .055);
  q = R * q * vec2(1.21,2.7) + vec2(26.,12.);
  float t=fract(uTime/3.);
  vec2 drift=vec2(.084,.024);
  vec2 qa=q-drift*(t-.5),qb=q+vec2(.036,-.012)-drift*(fract(t+.5)-.5);
  float cloud=mix(.68*fb(qb*.76)+.22*fb(qb*3.1)+.10*n(qb*11.),
                  .68*fb(qa*.76)+.22*fb(qa*3.1)+.10*n(qa*11.),.5-.5*cos(6.2831853*t));
  cloud+=.067*(fb(q*17.)-.5);
  float vapor = band(.408,.64,cloud) * band(.01, .15, y);
  vec3 cDark = mix(vec3(.284,.35,.46), vec3(.72, .68, .64), pow(s, 3.));
  vec3 cLit = vec3(1.62,1.5,1.31);
  c = mix(c, mix(cDark, cLit, band(.46, .68, cloud) * (.55 + .45 * pow(s, 2.))), vapor * .90);
  c += vec3(.60, .42, .20) * pow(s, 28.) + vec3(3.0, 2.4, 1.7) * band(.99965, .99995, s);
  return c;
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec3 render(vec2 pixel) {
  camera=vec3(0);
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uView==0 && uCamMode==1)) {
    eye = CLOSE;
    look = CLOOK;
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
  camera=eye;
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  camera=eye;
  vec2 uv = (2. * pixel - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLightMode==3 ? vec3(.22,.32,-1.) : uLightMode==2 ? vec3(-1,.24,.17) : uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 ? vec3(.8, .17, .4) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float gradeV = -.012, ceiling = 370.;
  float rise = v.y - gradeV * v.z;
  float above = eye.y - gradeV * eye.z - ceiling;
  if (above > 0.)
    t = rise < 0. ? above / -rise : FAR + 1.;
  for (int i = 0; i < 2400; i++) {
    steps = i;
    if (t > FAR)
      break;
    vec3 p = eye + t * v;
    if (p.y - gradeV * p.z > ceiling + .01 && rise >= 0.) {
      t = FAR + 1.;
      break;
    }
    gap = p.y - max(height(p.xz), water(p.xz));
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    t += max((uReference ? .45 : 1.) *
                 max( .009, t * (i < (uReference ? 920 : 460) ? .0015 : .0075)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1799)
      break;
  }

  vec3 sunCol = uLight == 1 ? vec3(1.55, 1.50, 1.38) : vec3(2.99,2.45,1.86);
  vec3 skyAmb = vec3(.226,.309,.431);
  vec3 color = sky(v, sun);

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > max(height(p.xz), water(p.xz)))
        lo = m;
      else
        t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q), level = water(q), depth = max(0., level - ground);
    float footprint = max(.0001, t / uResolution.y);
    float e = max( .005, footprint * .84);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);
    float grain = fb((q+vec2(.39,-.56)*p.y) / (UNIT * .027));
    float bumpScale = UNIT * .025;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .24 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *=
        .88 + .19 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));
    if(ground-level<2.3){
      vec3 base=albedo;
      float lag=sorting(q);
      vec2 c=shingle(q,lag);
      vec2 grit=cobble(q*R,.053);
      if(grit.x*(1.-band(.009,.028,footprint))>c.x)c=grit;
      float flake=fb((q+p.y*vec2(.63,-.76))*47.);
      float stone=band(.001,.011,c.x);
      float tint=hash(vec2(floor(c.y*735.),1));
      vec3 chip=mix(vec3(.24,.31,.38),vec3(1.36,1.21,1.08),tint*tint);
      albedo*=mix(vec3(.65+.64*clasts(q,.043,footprint)),chip,stone);
      float silt=band(.09,.38,ground-level)*band(.31,.69,fb(q*vec2(.32,.116)));
      albedo=mix(albedo,vec3(.27,.236,.191),.52*silt*(1.-.74*stone));
      float sand=mix(n((q+vec2(.36,-.41)*p.y)*176.),.5,band(.002,.011,footprint));
      float seam=abs(fb(vec2(q.x*75.,(q.y+.55*q.x+p.y)*134.))-.43);
      float vein=(1.-band(.003,.015,footprint))*stone*band(.62,.91,tint)*(1.-band(.008,.07,seam));
      albedo*=.45+flake*.73+.38*sand+.47*vein;
      albedo*=mix(vec3(1.19,1.13,1.03),vec3(.51,.61,.73),lag*(1.-.48*stone));
      albedo*=.71+.29*band(.001,.008,c.x);

      float resolved=1.-band(.019,.112,footprint);
      albedo=mix(base,mix(base*(.66+.72*silt),albedo,resolved),1.-band(.74,2.3,ground-level));
      normal=normalize(normal+resolved*(.34-.22*stone)*vec3(flake-.5,0.,n(q*61.)-.5));
    }

    float vis = 1.;
    float reach =  max(.012,footprint*.8);
    for (int i = 0; i < 64; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (.013 + reach * .08)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .13 + .013, reach * .25 + UNIT * .032);
    }
    vis *= .19+.81*band(.35,.566,fb(q*.011+vec2(7.,3.))+.13*band(60.,120.,p.y));
    float nd = max(dot(normal, sun), 0.);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) + sunCol * nd * vis;
    color = albedo * illum;
    // Wet gravel sheen near waterline
    float wet = 1. - band(.02, .48, ground - level);
    vec3 hv = normalize(sun - v);
    color += sunCol * pow(max(dot(normal, hv), 0.), 42.) * wet * vis * .055;

    if (depth > 0.) {
      vec2 flow=current(q);
      float fast=band(.015,.69,depth);
      float run=.53+.94*fast+.25*(fb(q*.19)-.5);
      float phase=fract(uTime/3.);
      vec3 a=parcel(q,flow*run,phase,footprint);
      // Offset the second realization to avoid a half-period repeat.
      vec3 b=parcel(q+vec2(6.73,-3.29),flow*run,fract(phase+.5),footprint);
      vec3 swell=mix(b,a,.5-.5*cos(6.2831853*phase));
      swell.y*=1.-band(.042,.20,footprint);
      float riffle=(.17+.83*(1.-fast))*band(.012,.14,depth)*band(.26,.62,fb(q*.47))*(1.-band(.09,.5,footprint));
      vec2 tilt=(flow*swell.y+flow.yx*vec2(1,-1)*swell.x)*(.195+.58*riffle);
      vec3 wn=normalize(vec3(tilt.x,1.,tilt.y+.012));
      vec3 refl = reflect(v, wn);
      vec3 reflected = mix(vec3(.085,.136,.19),sky(refl,sun),band(.06,.28,refl.y-.23*abs(refl.x)));
      float fres = .072 + .86 * pow(1. - sat(dot(-v, wn)), 5.);
      vec3 glacialBody = mix(vec3(.144,.188,.164),WATERC,band(.05,.85,depth+.54*(fb(q*.24)-.5))) * (skyAmb * 1.15 + sunCol * (.35 + .65 * vis) * .65);
      color = mix(mix(color * .91, glacialBody, 1. - exp(-depth / .21)),
                  reflected * (.65 + .35 * vis), fres) +
              sunCol * pow(max(dot(refl, sun), 0.), 550.) * vis * 1.1;
      color *= 1.+swell.x*.55+.18*swell.y;
      color+=vec3(.019,.028,.027)*band(.38,.69,fb(q*vec2(.86,.23)));
      color+=vec3(.72,.86,.91)*swell.z*riffle*1.22*(.29+.64*vis);
      color = mix(albedo * illum * .70, color, band(0., WDEPTH * .10, depth));
    }
    float haze = 1. - exp(-t / HAZE*(.66+.62*band(110.,530.,t)));
    color = mix(color, vec3(.402,.516,.607) * (1.-.55*band(.04,.4,v.y)), haze);
    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 900.), sat(depth / .21), t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);
  if (uDebug == 0)
    color = aces(color * 1.06);
  if(uLightMode==1)color=vec3(dot(color,vec3(.213,.715,.072)));
  return pow(max(color,0.),vec3(1./2.2));
}

void main(){
  vec2 delta=vec2(.248,.179);
  vec3 c=render(gl_FragCoord.xy-delta);
  c+=render(gl_FragCoord.xy+delta);
  fragColor=vec4(.5*c,1.);
}
