#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-20-avalanche-runout
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Alpine rock-avalanche (sturzstrom): fresh arcuate headwall scar, chute, and blocky debris tongue.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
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
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x),
             f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .54 * n(p) + .27 * n(R * p * 2.03 + 17.) + .13 * n(p * 4.19 - 8.) + .06 * n(R * p * 8.37);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

const float UNIT = 30.0, FAR = 1500.0, SLOPE = 4.9, HAZE = 2900.;
const vec3 EYE = vec3(143., 94., -268.);
const vec3 LOOK = vec3(-13., 68., -9.);
const vec3 CLOSE = vec3(15., 20.5, -157.);
const vec3 CLOOK = vec3(3., 12., -140.);
const vec3 REVERSE = vec3(-12., 204., 147.);
const vec3 RLOOK = vec3(-14.0, 22.3183231, -100.0);
// Crisp alpine side-sun highlighting the blocky runout tongue and fresh fractured headwall scar
const vec3 SUN = vec3(.87, .49, -.35);

float axis(float z) { return 12. * sin(.017 * z) + .095 * z; }
float mass(vec2 p) {
 float z=p.y,x=p.x-axis(z)+5.*sin(.047*z);
 float margin=fb(p*.056);
 float w=19.+22.*(1.-band(-114.,-21.,z))+9.*band(29.,93.,z);
 float a=length(vec2((x-4.*sin(z*.092))/w,min(z+116.+.23*x,0.)/48.));
 a=min(a,length((p-vec2(-27.,-151.))/vec2(19.,22.)));
 float b=length((p-vec2(16.,-112.))/vec2(26.,32.));
 float d=min(a,b)+.28*(margin-.5)+.077*(n(R*p*.42)-.5);
 return (1.-band(.53,1.13,d))*(1.-band(17.,65.,z));
}
float scar(vec2 p) {
  vec2 a = (p - vec2(axis(109.), 116.)) / vec2(34., 47.);
  float failure = length(a) + .15 * (fb(p * .052) - .5) + .07 * sin(.14 * p.x + .065 * p.y);
  return (1. - band(.62, 1.07, failure)) * band(29., 86., p.y);
}
float substrate(vec2 p) {
 float x=p.x,z=p.y;
 float spur=fb(p*vec2(.016,.006)+.9);
 float back=z+68.*(spur-.5)+.15*x;
 float peak= max(0.,1.-abs(x+53.)*.004-abs(z-195.)*.007);
 float cliff=band(4.,165.,back)*(88.+94.*peak+65.*(spur-.4));
 float side=band(41.,184.,abs(x-axis(z))+32.*(spur-.5));
 // Intersecting joint sets widen where the ridge breaks toward the valley.
 float fold=fb(p*.032);
 vec2 joint=vec2(x+.37*z+13.*fold,z-.48*x);
 float rock=ridge(joint*vec2(.063,.019));
 float ledge=abs(fract((z+.22*x+11.*fold)*.041)-.5);
 float breakage=band(.31,.68,spur)*(1.-band(.04,.24,ledge));
 float divide=band(127.,399.,-x);
 float saddle=max(0.,1.-abs(x+392.+.64*(z-118.))*.0047-abs(z-118.)*.0046);
 float arete=max(0.,1.-abs(x+103.+.29*(z-144.))*.024-abs(z-144.)*.012);
 float cut=band(.05,.9,scar(p));
 float buttress=arete*(18.+26.*rock)+saddle*(52.+54.*ridge(R*p*vec2(.029,.008))+12.*rock);
 float bedding=z+.51*x+13.*fold+22.*spur;
 float slip=band(.24,.7,n(p*.026))*band(33.,122.,z)*(1.-band(170.,278.,z));
 buttress+=slip*(16.*band(81.,89.,bedding)-10.*band(115.,140.,bedding)
              -7.*band(139.,143.,bedding)+6.*ridge(vec2(bedding*.09,x*.031)));
 float face=abs(x-.36*z+24.+9.*fold);
 buttress+=band(21.,97.,z)*(1.-band(144.,184.,z))*(6.*band(7.,25.,face)-3.5*cut);

 float farRidge=band(392.,735.,length(p))*(21.+68.*ridge(p*.004)+57.*fb(p*.009)+175.*max(0.,1.-abs(p.y-471.+.28*p.x)/363.)+72.*band(870.,1180.,length(p)));
 return 2.+buttress+cliff*(1.-.86*divide)*(1.-band(310.,630.,length(p)))+side*(21.+23.*spur)*(1.-.8*divide)+11.*fb(p*.022)+farRidge
   +band(8.,95.,z)*((11.-5.*divide-3.*slip)*rock+4.*ridge(p*.113)+1.65*ridge(p*.26)-4.4*breakage)-10.5*scar(p)-20.*exp(-sq((x-axis(z))/32.)-sq((z-82.)/68.));
}
float clast(vec2 q){
 vec2 i=floor(q);
 float seed=hash(i),r=hash(i+13.);
 vec2 d=fract(q)-.5+.23*(vec2(r,hash(i-8.))-.5);
 float a=6.2831853*seed;
 vec2 v=mat2(cos(a),sin(a),-sin(a),cos(a))*d;
 float profile=max(max(abs(v.x)*1.3,abs(v.y)*(.91+.62*r)),max(abs(v.x*.8+v.y*.77),abs(v.y*.85-v.x)));
 float top=min(.125+(.51*r-.13)*v.x-.19*v.y,.187-.34*v.x+.24*v.y);
 // Spalled corners and a partial through-joint on brittle blocks.
 float plane=v.x+(.94*seed-.62)*v.y+.23*r-.12;
 float fissure=1.-band(.001,.014+.027*seed,abs(plane));
 top-=.062*fissure*band(.04,.28,v.y+.19*r)*band(.36,.7,seed);
 top=min(top,.31-v.x*(1.-r)-.68*v.y);
 return (1.-band(.452,.5,max(abs(fract(q.x)-.5),abs(fract(q.y)-.5))))*max(0.,min(top,(.209+.135*seed-profile)*1.48))*(.46+.95*r);
}
float chips(vec2 p) {
 return .83*clast(R*R*p/.74)+.47*clast(R*p/.39)+.21*clast(p/.173);
}
float scrub(vec2 p){
 float drainage=abs(p.x+74.+13.*sin(.043*p.y)+19.*(fb(p*.037)-.5));
 float cover=fb(p*.046+3.5)+.14*(n(p*.27)-.5)-.41*(1.-band(1.,13.,drainage));
 return band(.34,.64,cover)*band(.22,.52,fb(.023*p.yx+8.)+.14*cover)*band(29.,68.,abs(p.x-axis(p.y)))*(1.-band(0.,54.,p.y));
}
float crown(vec2 q){
 vec2 i=floor(q),uv=fract(q)-.5;
 float r=hash(i-.23),age=n(i*.39),wind=n(i*.17-2.);
 vec2 d=uv+.36*(vec2(r,hash(i+4.))-.5);
 d.x*=.87+.44*hash(i+7.);
 float limb=n(q*13.)*.58+.42*n(q.yx*23.);
 float side=length(d+vec2(.055,-.021)*(wind-.42));
 float radius=.17+.14*age+.09*r;
 float taper=side/radius;
 float tip=mix(1.-taper,1.-taper*taper,.68*wind);
 tip=min(tip,.55+.63*hash(i+17.));
 float h=max(0.,tip+(.42+.29*wind)*(limb-.51));
 float edge=1.-band(.34,.5,max(abs(uv.x),abs(uv.y)));
 return h*edge*(.21+.98*r)*(.37+.86*age);
}
// Coarse raft fragments stand proud of fines. Overlaps expose the upper envelope.
float blocks(vec2 p,float heap,float quarry){
 vec2 f=p+.45*(vec2(n(.31*p),n(.21*p-7.))-.5);
 float b=max(15.*clast(R*f/12.4)*quarry,9.*clast(R*R*p/7.7)*band(.4,.68,heap));
 return max(b,max(5.4*clast(f/4.1),2.25*clast(R*p/1.55)));
}
float height(vec2 p){
 float m=mass(p),h=substrate(p);
 if(m>0.){
   vec2 flow=vec2(p.x-axis(p.y),p.y);
   vec2 shunt=vec2(n(.108*p),n(.078*p-7.))-.5;
   float heap=fb(R*(flow+7.*shunt)*vec2(.054,.063));
   float quarry=band(.31,.69,n(flow*.058));
   float slabs=blocks(p,heap,quarry);
   float front=1.-band(.19,.86,m);
   h+=m*(2.75+6.8*sq(heap)+.89*ridge(R*p*.29));
   h+=band(.002,.46,m)*(slabs*(1.13+.44*front)+max(1.32*chips(p),.11*ridge(p*2.6))*(1.-.94*band(.04,.38,slabs))+.046*ridge(R*p*4.8)*band(.09,.6,slabs));
 }
 if(p.y<54. && m<.01){
    float cover=scrub(p);
    vec2 bank=p+1.76*vec2(n(p*.09),n(p*.13+12.));
    float lee=band(.26,.67,fb(p*.033+8.6));
    float old=5.7*crown(R*bank/5.3)*lee;
    float young=3.32*crown(R*R*bank/2.88)*(1.-.53*lee);
    float brush=1.62*ridge(p*.75)+.49*ridge(R*p*2.);
    h+=cover*(1.-band(.0,.01,m))*(max(old,young)+brush);
 }
 return h+.26 * ridge(p * .15);
}
vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float m = mass(q), fresh = scar(q);
  vec2 f=q+.45*(vec2(n(.31*q),n(.21*q-7.))-.5);
  vec2 flow=vec2(q.x-axis(q.y),q.y);
  vec2 shunt=vec2(n(.108*q),n(.078*q-7.))-.5;
  float heap=fb(R*(flow+7.*shunt)*vec2(.054,.063));
  vec2 a=R*f/12.4,b=R*R*q/7.7,c=f/4.1,d=R*q/1.55;
  float ha=15.*clast(a)*band(.31,.69,n(flow*.058)),hb=9.*clast(b)*band(.4,.68,heap);
  float hc=5.4*clast(c),hd=2.25*clast(d);
  float slab=max(max(ha,hb),max(hc,hd));
  float id=hash(floor(slab==ha?a:slab==hb?b:slab==hc?c:d)+.15);
  // Freshly fractured pale limestone/granite bedrock in the detachment scar & megaclasts
  float rockBed = fb(vec2(p.y * .14 + p.x * .038, p.z * .062));
  vec3 weatheredRock = mix(vec3(.082,.09,.108), vec3(.29,.282,.262), rockBed);
  vec3 freshRock = mix(vec3(.38, .35, .30), vec3(.62, .57, .48), rockBed);
  vec3 parent = mix(weatheredRock, freshRock, sat(fresh * 1.27+.26*band(.15,.65,scar(q+vec2(3.,16.)))));

  // Dusty crushed rock-flour matrix + angular pale fractured boulders in the debris tongue
  vec3 matrix = mix(vec3(.105,.088,.076), vec3(.47,.40,.31), fb(q * .55));
  vec3 debris;

  // Undisturbed alpine meadow & dark conifer-krummholz patches on valley flanks
  float krumm = band(.48, .78, fb(q * .12 + 4.2)) * band(.55, .88, N.y) * (1. - band(95., 145., p.y));
  vec3 meadow = mix(vec3(.032,.065,.036), vec3(.29,.235,.074), band(.23,.79,fb(q*.041)+.35*(fb(q*.29)-.5)));
  vec3 pine = vec3(.028, .062, .028);
  vec3 slope = mix(meadow, pine, krumm * .75);

  vec2 stone=vec2(.78*p.x+.61*p.z,.86*p.y+.34*p.z-.33*p.x);
  vec2 crossJoint=vec2(.73*p.x-.64*p.z,p.y+.39*p.x);
  float grit=.41*fb(stone*9.2)+.32*fb(crossJoint*13.6)+.27*n(stone*41.);
  float chip=chips(q);
  vec3 lith=mix(vec3(.103,.109,.123),vec3(.409,.37,.317),band(.03,.92,id));
  lith=mix(lith,vec3(.27,.186,.13),.55*band(.61,.75,fb(stone*.87+id)));
  float fault=abs(dot(p,normalize(vec3(1.-id*1.7,.21+.42*id,-.69)))+fb(stone*3.1)*.19);
  float crack=1.-band(.0,.008+.41*px,abs(fract(fault*(.28+.35*id)+id)-.5));
  float fleck=fb(stone*3.1+fb(crossJoint*2.7));
  lith*=.52+.94*fleck;
  lith*=1.-.46*crack*band(.31,.57,fleck)*(1.-band(.02,.099,px));
  debris=mix(matrix*1.05,vec3(.13,.117,.109)+.25*hash(floor(R*R*q/.74)),band(.01,.087,chip));
  debris=mix(debris,lith,band(.012,.146,slab));
  debris*=mix(.35+1.29*grit,1.,band(.02,.2,px));
  debris*=mix(.77,1.,band(.0,.068,max(slab,chip)));
  float seam=fb(vec2(.16*p.x+.23*p.z,.49*p.y-.18*p.x)+.57*fb(stone*.48));
  parent*=.46+.69*fb(stone*1.33)+.40*band(.21,.68,seam);
  parent*=1.-.28*band(.59,.72,fb(stone*vec2(.6,.05)));

  float stand=scrub(q)*(1.-band(.0,.01,m));
  float pocket=fb(q*.23)+.21*(n(q*2.36)-.5);
  slope*=.42+.73*fb(q*1.33)+.41*pocket;
  slope=mix(slope,vec3(.155,.14,.103),band(.63,.79,pocket)*band(.04,.34,1.-N.y));
  vec3 col = mix(mix(slope, parent, sat(.95 * fresh + band(.12, .38, 1. - N.y))), debris, band(.02,.21,m));
  // Sheltered alpine snow patches high on the upper ridges above the detachment scar
  float snow = band(161., 231., p.y) * band(.52, .82, N.y) * band(.32, .65, fb(q * .06 + 2.));
  col = mix(col, vec3(.86, .90, .95), snow * (1. - .8 * m));
  return mix(col,mix(vec3(.021,.043,.035),vec3(.14,.192,.072),fb(.17*q)*(.52+.67*N.y))*(.36+1.32*grit),band(.065,.59,stand));
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.016,.114,.268);
  vec3 horizon = vec3(.52,.69,.86);
  vec3 c = mix(horizon, zenith, pow(sat(y), .39));
  c += vec3(.42, .29, .14) * pow(s, 7.) * (1. - .55 * sat(y));
  float drift=fract(uTime/3.);
  vec2 q = v.xz / (y + .055);
  q = R * q * vec2(.72, 1.40) + vec2(60., 20.);
  vec2 wind=vec2(.095,.017);
  vec2 r=q-wind*drift, s2=q-wind*fract(drift+.5)+vec2(.003,-.008);
  float cloud=mix(.72*fb(s2*.76)+.28*fb(s2*3.1),.72*fb(r*.76)+.28*fb(r*3.1),sq(sin(3.14159265*drift)));
  float vapor = band(.46, .70, cloud) * band(.01, .16, y);
  vec3 cCol = mix(vec3(.64, .70, .78), vec3(1.12, 1.06, .96), band(.46, .68, cloud));
  c = mix(c, cCol, vapor * .86);
  return c + vec3(.48, .33, .16) * pow(s, 28.) + vec3(2.9, 2.3, 1.65) * band(.9996, .99995, s);
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

// Dust entrained in the chute. Crossfade successive parcels after 3 seconds.
float volumeNoise(vec3 p){
 vec3 i=floor(p),r=fract(p);
 vec2 q=p.xy+vec2(37.,71.)*i.z;
 return mix(n(q),n(q+vec2(37.,71.)),r.z*r.z*(3.-2.*r.z));
}
float billow(vec3 p,float age){
 // Slower wake above the rubble, lofting downwind at the top.
 vec3 q=(p+vec3(-7.,-12.,59.)*age)*.084;
 vec3 bend=vec3(volumeNoise(q*.89),volumeNoise(q.yzx+7.),volumeNoise(q.zxy-13.));
 q+=1.13*(bend-.5);
 return .52*volumeNoise(q)+.28*volumeNoise(q.zxy*2.17)+.14*volumeNoise(q.yzx*4.24)+.06*volumeNoise(q*7.8);
}
vec3 dust(vec3 c,vec3 eye,vec3 v,float t,vec3 sun){
 float phase=fract(uTime/3.);
 float next=fract(phase+.5);
 float w=sq(sin(phase*3.14159265));
 vec3 mid=vec3(2.,28.,12.);
 float k=dot(mid-eye,v);
 float h=116.*116.-dot(eye+k*v-mid,eye+k*v-mid);
 if(h<=0.)return c;
 float start=max(0.,k-sqrt(h)), end=min(t,k+sqrt(h));
 if(end<=start)return c;
 // Anchor samples to the plume centre plane so adjacent rock depths
 // truncate the same integral instead of rescaling the sample lattice.
 float ds=1.08;
 start=max(0.,k+floor((start-k)/ds)*ds);
 float trans=1.;
 vec3 light=vec3(0.);
 for(int j=0;j<218;j++){
   float along=start+float(j)*ds;
   if(along>=end)break;
   float stepSize=min(ds,end-along);
   vec3 p=eye+v*(along+.5*stepSize);
   if(abs(p.x)>68.||p.z>91.||p.z< -75.)continue;
   float bed=mix(8.+.008*sq(max(p.z,0.)),substrate(p.xz),.37+.63*band(18.,60.,p.z));
   float y=p.y-bed-5.;
   float d=p.x-axis(p.z)-.32*y+6.*sin(p.z*.105);
   float width=10.+12.*(1.-band(-31.,32.,p.z));
   float f=exp(-sq(d/width)-sq((y-6.)/10.)-sq((p.z-9.)/41.));
   f+=.74*exp(-sq((d+6.)/7.)-sq((y-2.)/7.)-sq((p.z-49.)/16.));
   f+=.6*exp(-sq((d-14.)/11.)-sq((y-20.)/9.)-sq((p.z+28.)/14.));
   f+=.43*exp(-sq((d-13.)/10.)-sq((y-14.)/9.)-sq((p.z+16.)/23.));
   if(f<.00001)continue;
   float b=mix(billow(p+vec3(8.,-4.,7.),next),billow(p,phase),w);
   // A faster, denser packet overruns the slowly settling wake.
   float front=p.z-38.+91.*phase;
   float roll=p.z-16.+73.*next;
   float wake=exp(-sq(roll/9.)-sq((y-11.-next*9.)/9.)-sq((d+3.)/13.))*(1.-w);
   vec3 towardLight=p+sun*6.;
   float shade=mix(volumeNoise((towardLight+vec3(8.,-4.,7.)+vec3(-7.,-12.,59.)*next)*.084),
                   volumeNoise((towardLight+vec3(-7.,-12.,59.)*phase)*.084),w);
   float shielding=band(.32,.82,shade)*f*1.41;

   float cloud=exp(-sq(front/10.)-sq((y-10.-phase*5.)/10.)-sq((d-7.)/18.))*w;
   float alpha=1.-exp(-stepSize*band(.00001,.002,f)*(.11*f*band(.424,.673,b)+(.31*cloud+.18*wake)*band(.37,.62,b)));
   vec3 lit=mix(vec3(.13,.14,.16),vec3(1.57,1.32,1.03),band(1.,24.,y+34.*b+8.*sun.y+.37*d-22.));
   float direct=band(-.42,.26,-sun.z);
   lit*=mix(vec3(.31,.38,.5),vec3(1.),direct);
   light+=lit*trans*alpha*exp(-shielding);
   trans*=1.-alpha;
   if(trans<.02)break;
 }
 return light+trans*c;
}
vec3 render(vec2 coord) {
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uCamMode==1 && uView==0)) {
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
  }
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * coord - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(.32, .94, -.34) : uLightMode==3 ? vec3(-.42,.34,.85) : uLight == 2 || uLightMode==2 ? vec3(.89, .218, -.154) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 598.;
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
    t += max((uReference ? .4 : .64) *
                 max(UNIT * .0015, t * (i < (uReference ? 920 : 460) ? .0015 : .005)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1499)
      break;
  }

  vec3 sunCol = uLight == 1 ? vec3(1.52, 1.48, 1.38) : vec3(2.88, 2.38, 1.87);
  vec3 skyAmb = vec3(.29, .41, .61);
  vec3 bounceCol = vec3(.28, .24, .18);

  vec3 color = sky(v, sun);
  if (hit) {
    for (int i = 0; i < 7; i++) {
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
    float e = max(UNIT * .00037, footprint * (.76+.43*band(285.,805.,t)));
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    float grain = fb(q / (UNIT * .027));
    float bumpScale = UNIT * .025;
    vec2 b = vec2(.84*p.x-.5*p.z,.71*p.y+.44*p.z) / (bumpScale*.101);
    float fade = 1. - band(.025, .16, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .65 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .88 + .20 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float vis = 1.;
    float reach = max(.055,footprint*1.35);
    for (int i = 0; i < 64; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (.06 + reach * .081)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .094 + .048, reach * .25 + UNIT * .032);
    }
    float nd = max(dot(normal, sun), 0.);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) +
                 bounceCol * (.55 - .45 * normal.y) * (.55 + .45 * vis) + sunCol * nd * vis;
    float cavity=0.;
    for(int j=0;j<6;j++){
      float a=float(j)*2.4;
      float rad=.29*exp2(float(j)*.91);
      vec2 dir=vec2(cos(a),sin(a));
      cavity+=sat((height(q+dir*rad)-ground)/rad*.72-.045);
    }
    color = albedo * illum*exp(-.35*cavity);

    float inversion=1.-band(24.,174.,ground);
    float haze = 1. - exp(-t / HAZE*(.43+(3.89+2.16*inversion)*band(275.,1020.,t)));
    vec3 fogCol = mix(vec3(.31, .49, .73), mix(vec3(.39,.54,.73),vec3(.69,.75,.78),inversion), .55);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  if (uDebug == 0)
    color = aces(dust(color,eye,v,t,sun) * .87);
  if(uLightMode==1) color=vec3(dot(color,vec3(.213,.715,.072)));
  return pow(max(color, 0.), vec3(1. / 2.2));
}
void main(){
 vec2 q=gl_FragCoord.xy;
 vec2 d=vec2(.24,-.21);
 fragColor=vec4(uDebug==0 ? .5*(render(q+d)+render(q-d)) : render(q),1.);
}
