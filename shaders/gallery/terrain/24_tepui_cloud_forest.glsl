#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-24-tepui-cloud-forest
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// A jointed quartzite tepui sheds a hanging waterfall into a lush montane cloud forest.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
uniform float uTime;
uniform int uCamMode, uLightMode;
float phase;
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
  return .52 * n(p) + .26 * n(R * p * 2.03 + 17.1) + .14 * n(p * 4.19 - 8.3) +
         .08 * n(R * p * 8.37 + 3.1);
}
float fb3(vec2 p) {
  return .58 * n(p) + .28 * n(R * p * 2.05 + 11.2) + .14 * n(p * 4.13 - 4.7);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

const float UNIT = 9.0, FAR = 1200.0, SLOPE = 3.5, HAZE = 1120.0;
const vec3 EYE=vec3(-34.,38.,-126.), LOOK=vec3(21.,48.,-10.);
const vec3 CLOSE=vec3(-21.,49.,-62.), CLOOK=vec3(4.,52.,-10.);
const vec3 REVERSE=vec3(85.,45.,-101.), RLOOK=vec3(4.,48.,-12.);
// Warm golden equatorial cross-light raking the quartzite bastions & waterfall.
const vec3 SUN = vec3(-0.74, 0.45, -0.50);

// Fault-bounded front, receding along the eastern spur.
float edge(vec2 p){
  float x=p.x;
  float front=-8.-13.*band(8.,65.,-x)+21.*band(17.,59.,x)
              -10.*exp(-sq((x-32.)/10.))+5.*(n(p*.056)-.5);
  return max(front-p.y,max(abs(x+21.)-89.+.24*abs(p.y-31.),p.y-101.));
}
float chute(vec2 p){return abs(p.x-5.-1.4*sin((p.y+8.)*.091));}
float height(vec2 p){
  float d=edge(p);
  float hills=0.;
  if(length(p)>175.){
    float r=length(p);
    hills=band(175.,330.,r)*(54.*ridge(p*.006)+
      69.*band(.41,.63,fb(p*.004+21.))*band(305.,430.,r)
      +56.*band(470.,780.,r)+17.*fb(p*.042));
  }
  float bank=15.*exp(-sq((p.x+39.)/11.)-sq((p.y+101.)/14.));
  float brush=0.;
  if(p.y< -37. && length(p)<170.) brush=band(-5.,10.,-p.y-37.)*(1.-band(145.,170.,length(p)))*
        (1.55*fb(p*.68)+.54*n(p*2.2));
  return hills+bank+brush+2.+10.*fb(p*.029)+16.*exp(-sq(d/25.))+6.*fb(p*.12)
        -10.*exp(-sq((p.x-6.)/15.)-sq((p.y+21.)/22.));
}
float terrain(vec3 p){
  vec2 q=p.xz;
  float base=p.y-height(q);
  if(length(q)>175.) return base;
  float d=edge(q);
  if(d>18.)return min(base,d-12.);
  float x=p.x+.024*p.y;
  vec2 a=vec2(x+.37*p.z,p.z-.13*x);
  // Bedding breaks displace the upper joint set. Less competent bands recess.
  float layer=p.y+.048*x+.42*n(q*.19);
  float fault=band(49.,51.,layer+3.*n(q*.085));
  float resistant=band(62.,63.,layer)-band(67.,69.,layer);
  a+=vec2(3.8,-1.4)*fault;
  // Cross-cutting fractures terminate at the slip plane.
  vec2 slab=a+vec2(-.055,.018)*layer;
  float joint=abs(n(slab*.087)-.48);
  float breakage=band(.3,.72,fb(vec2(a.x*.039,layer*.057)+4.));
  float wear=fb3(vec2(.053*x+.047*p.z,.071*p.y));
  float scar=(1.+4.*breakage)*exp(-joint*24.)+1.*abs(2.*n(slab*.33)-1.);
  float bedding=n(vec2(p.y*.32+.014*x,x*.026));
  float cut=scar+6.*(n(a*.055)-.52)+.84*band(.23,.78,bedding)+
    (.55+1.24*breakage)*fb3(vec2(x+.31*p.z,p.y)*vec2(.75,1.1))+2.9*wear-2.7;
  float cap=77.+5.*fb(q*.14)+2.*band(14.,40.,-x)-6.*exp(-sq((p.x+41.)/5.))-12.*band(32.,62.,x);
  float control=(1.-band(1.48,4.5,abs(p.x-5.)))*band(56.,74.,p.y);
  float ledge=(1.-fault)*1.6-1.8*resistant*band(.17,.76,wear);
  float recess=8.*exp(-sq((p.x+30.+.14*p.y)/7.))*band(36.,54.,layer);
  // A detached spur left by headward retreat and a deep amphitheatre west of the lip.
  recess+=14.*exp(-sq((x+13.)/9.))*band(21.,47.,layer)-9.*exp(-sq((x+26.)/5.));
  cap-=7.*exp(-sq((x+24.)/6.));
  // Cross beds shear off in plates on the west abutment. Use a
  // single-valued fracture profile there to keep the flakes rooted.
  float west=(1.-band(2.,9.,abs(x+2.)))*(1.-band(6.,14.,abs(p.z+8.)));
  float lamina=layer+.31*n(vec2(x*.83,p.y*.27));
  float plate=n(vec2(lamina*.43,x*.16))+ .31*fb3(vec2(x*.61,lamina*1.85));
  float relief=1.42*band(.43,.85,plate)+.54*n(vec2(x*1.2,layer*2.1));
  cut=mix(cut,relief+3.2*n(vec2(.24*x,layer*.065))-.9,west);
  float face=mix(d+cut+ledge+recess,-8.-p.z,control)+.072*(p.y-74.);
  cap=mix(cap,74.+.06*(p.z+8.),(1.-band(1.4,3.4,chute(q))));
  return min(base,max(p.y-cap,face));
}

// Ballistic hanging waterfall leaving the notched sandstone lip with wind-blown mist veil.
bool fallingSheet(vec3 o, vec3 v, float limit, out float t, out float alpha) {
  float lipZ = -8.;
  float lipX=5.,top=74.015;
  float dz = o.z - lipZ;
  float A = .22 * v.z * v.z, B = v.y + .44 * dz * v.z, C = o.y - top + .22 * dz * dz;
  float disc = B * B - 4. * A * C;
  t = limit;
  alpha = 0.;
  if (disc < 0. || A < .00001)
    return false;
  for (int k = 0; k < 2; k++) {
    float at = (-B + (k == 0 ? -1. : 1.) * sqrt(disc)) / (2. * A);
    if (at <= .01 || at >= t)
      continue;
    vec3 p = o + v * at;
    float drop = top - p.y;
    if (p.z > lipZ || p.y < 3. || drop < 0.)
      continue;
    // Launch speed sqrt(g/.44), flight time from downstream displacement.
    float flight=(lipZ-p.z)/4.722;
    float a=phase-2.0943951*flight;
    // Expansion and loss of coherence with fall time. Taper the
    // core as velocity increases and spray separates in the shear layer.
    float wind=band(4.,61.,drop);
    float stream=p.x-lipX-.046*drop-.009*drop*sin(a+.3);
    float lateral=stream/(1.+.045*drop);
    float tick=fract(uTime/3.-flight/3.);
    vec2 spray=vec2(lateral*5.4+.45*sin(2.*a+lateral),tick*21.);
    float strand=mix(fb(spray),fb(spray-vec2(0.,21.)),band(0.,1.,tick));
    float surge=.5+.5*sin(3.*a+1.2*sin(2.*a)+lateral*5.);
    float spread=1.1-.51*wind+.94*(strand-.5)+.15*surge;
    float core=1.-band(.36*spread,spread+.32,abs(lateral));
    float split=.82*exp(-sq((lateral-.41-.13*sin(a+drop*.054))/(.106+.15*wind)));
    float veil=exp(-sq((lateral-.7)/.84))*wind;
    float cover=core*(1.-split)*(.34+strand+.38*surge)*(1.-.69*wind)
        +veil*(.04+.51*band(.32,.73,strand));
    if (cover < .001)
      continue;
    t = at;
    alpha = sat(cover);
  }
  return t < limit;
}

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float y = p.y;
  // Roraima pink-ochre Precambrian quartzite with horizontal bedding bands & dark vertical algae stains
  float bed = fb(vec2(y * .48 + q.x * .03, q.y * .10));
  float fineBed = n(vec2(y * 2.2, q.x * .08 + q.y * .08));
  vec3 pinkQuartz = vec3(.315,.166,.117);
  vec3 warmOchre = vec3(.22,.143,.108);
  vec3 darkSlate = vec3(.075, .062, .054);
  vec3 rock = mix(darkSlate, mix(warmOchre, pinkQuartz, fineBed), .25 + .75 * bed);
  // Dark vertical rainwater / cyanobacteria drip streaks down cliff face
  float streak = band(.48, .82, fb(vec2(q.x * .24 + q.y * .24, y * .022)));
  float cliffMask = 1. - band(.35, .78, N.y);
  rock *= mix(1., .36, streak * cliffMask * .82);
  // Lush montane moss & bromeliad carpet on horizontal ledges, summit plateau, and talus apron
  float cover = band(.48, .82, N.y) * band(.14, .56, fb(q * .14));
  vec3 jungleFloor = mix(vec3(.024, .078, .028), vec3(.082, .148, .036), fb(q * .42));
  // Richer velvety moss right on the tepui summit & upper ledges
  vec3 summitMoss = mix(vec3(.048, .112, .032), vec3(.145, .178, .045), fb(q * .35));
  vec3 veg = mix(jungleFloor, summitMoss, band(48., 68., y));
  vec2 wall=vec2(q.x+.54*q.y,y);
  float fissure=fb(wall*vec2(1.2,.115)+.24*fb(wall*.74));
  fissure=mix(fissure,fb(vec2(q.y,y)*vec2(1.3,.26)),N.x*N.x*.77);
  float stain=band(.44,.69,fissure+.18*streak);
  float crust=fb(wall*vec2(1.1,2.8));
  rock*=mix(vec3(1.22,1.09,.94),vec3(.21,.27,.34),stain)*(.52+crust);
  // Seepage down the plunge alcove and black biological films on old faces
  float runoff=exp(-sq((q.x-5.-.03*(74.-y))/4.6))*band(39.,68.,y);
  float rind=band(.33,.65,fb(vec2(.13*q.x+.071*q.y,y*.029)+.18*crust));
  rock*=mix(vec3(1.),vec3(.23,.30,.40),sat(runoff+.68*rind));
  rock*=.55+.5*band(.24,.61,bed+.15*crust);
  cover=max(cover,band(.20,.58,N.y+crust*.27)*band(.39,.64,fissure));
  if(q.y< -37. && y<42.){
    cover=max(cover,band(37.,54.,-q.y)*.98);
    veg*=.45+.88*fb(q*2.8);
  }
  cover=max(cover,band(140.,200.,length(q))*.94);
  return mix(rock, veg, cover);
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  // Deep tropical azure zenith to warm humid turquoise-gold horizon
  vec3 zenith = vec3(.038,.186,.315);
  vec3 horizon = vec3(.66, .78, .82);
  vec3 c = mix(horizon, zenith, pow(sat(1.6*y), .42));
  c += vec3(.48, .32, .14) * pow(s, 5.5) * (1. - .55 * sat(y));
  // Sculpted equatorial cumulus decks with silver-gold sunlit tops & cool blue-violet undersides
  // A broken, low trade-cloud deck with a bank rising over the eastern saddle.
  vec2 q=v.xz/(.22+y)*1.65+vec2(-3.,8.);
  float f=fract(uTime/3.);
  vec2 drift=vec2(.053, .014);
  vec2 b=q-f*drift;
  float base=mix(fb(b),fb(b+drift),band(0.,1.,f));
  vec2 curl=.46*vec2(base,fb(q+7.));
  float tuft=mix(fb(4.1*(b+curl)),fb(4.1*(b+drift+curl)),band(0.,1.,f));
  float bank=.28*exp(-sq((v.x-.77)/.32)-sq((y-.24)/.17));
  float vapor=base+.47*tuft+bank-.48*y;
  float cover=band(.52,.78,vapor+.12*(fb(q*16.)-.5));
  float rim=band(.38,.94,vapor+.84*(base-fb(q+.29*sun.xz))+.74*y-.24);
  vec3 cloud=mix(vec3(.265,.36,.45),vec3(2.1,1.86,1.58),rim);
  c=mix(c,cloud,cover);
  return c;
}

// Feathery layered tropical cloud-forest umbrella crown with sunlit emerald tips & deep core.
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
  int samples=nearT<67.?19:12;
  float stride=max(.025,(mid+halfSpan-nearT)/float(samples-1));
  for (int j = 0; j < 19; j++) {
    if(j>=samples)break;
    if (at >= farT)
      break;
    radial = b + at * a;
    pos = o + v * at;
    vec3 local=pos-center;
    vec2 field=vec2(local.x-.37*local.z,local.y+.62*local.z);
    float clump=.55*n(field*1.85+seed*11.)+.45*n((local.zy+local.x*vec2(.38,-.6))*4.7+seed);
    float micro=(1.-band(46.,174.,at))*(n(field*vec2(10.,17.))-.5);
    float rH = length(radial.xz);

    float lobe=n(radial.xz*(1.6+fract(seed)*1.9)+seed+radial.y*.56);
    float fill = 1. - dot(radial, radial) - .47 * (1. - lobe) * rH;
    if (fill > .24 + (clump - .45) * 1.25 + micro * .91) {
      found = true;
      leaves = clump + .48 * micro;
      break;
    }
    at += stride;
  }
  if (!found)
    return;

  vec3 g = radial / radii;
  g.y -= dot(lean, g.xz);
  vec3 leafPos=pos-center;
  vec2 f=vec2(leafPos.x-.31*leafPos.z,leafPos.y+.61*leafPos.z)+seed*9.;
  norm = normalize(normalize(g) + vec3(0., .32, 0.) +
                   1.37 * vec3(n(f * 3.8 + 8.) - .5, n(leafPos.zy * 4.2) - .5, n(f * 3.5 + 19.) - .5));
  float cluster=fb(f*5.);
  float tips=(1.-band(32.,80.,at))*band(.54,.8,n(f*vec2(9.,19.)));
  cluster+=.36*tips;
  float outer = sat(.55 * length(radial) + .45 * (radial.y * .5 + .5));
  vec3 tipCol = albedo * vec3(1.30, 1.38, .84);
  pigment = mix(albedo * .48, tipCol, outer) * (.38+.36*sat(leaves)+1.15*cluster);
  occl = sat(.26 + .74 * outer);
  matId = 2;
  t = at;
}

void limb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark, inout float t,
          inout vec3 norm, inout vec3 pigment, inout int matId, inout float occl) {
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
  float angle = atan(az.z, az.x);
  vec2 rings = vec2(angle * 14. + 1.2 * n(pos.xz * .6), pos.y * .7);
  float furrow = band(.38, .66, .6 * n(rings) + .4 * n(rings * 2.5));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(.08, 0)) - n(rings - vec2(.08, 0))) * 3.2);
  pigment = bark * (.36 + .75 * furrow);
  occl = .55 + .45 * furrow;
  matId = 1;
  t = at;
}

float contact(vec2 q, float y) {
  vec2 id = floor(q / 9.5);
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root=(id+.08+.84*rand)*9.5;
  root+=1.15*(vec2(n(root*.073),n(root*.047+17.))-.5);
  float h = 10. + 15. * seed;
  float prob = band(1.5, 8.5, edge(root)) * (.88 + .12 * n(root * .055));
  if (hash(id + 57.) >= prob)
    return 0.;
  float reach = 6.5;
  float d = length(q - root);
  return (1. - band(.12 * reach, reach, d)) * (.78 + .22 * n(q * 1.4));
}

void visitStand(vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root=(id+.08+.84*rand)*9.5;
  root+=1.15*(vec2(n(root*.073),n(root*.047+17.))-.5);
  vec2 rel = root - o.xz;
  float vv = dot(v.xz, v.xz), proj = dot(rel, v.xz) / max(vv, .0000001);
  float boundR = 9.5 * .96;
  float ds = boundR * boundR - dot(rel - proj * v.xz, rel - proj * v.xz);
  if (ds < 0.)
    return;
  float reach = sqrt(ds / max(vv, .0000001));
  float start = max(0., proj - reach), end = min(t, proj + reach);
  if (start > end || start > 300.0)
    return;
  float stand = n(root * .032 + 8.);
  float age=band(.24,.81,stand);
  float hollow=exp(-sq((root.x-7.-.28*(root.y+30.))/11.));
  float exposure=band(.36,.74,n(root*.057+14.));
  float emergent=band(.68,.89,seed)*exposure;
  float h=(5.+(8.+6.*age)*seed+6.*emergent)*(1.-.44*hollow);
  float prob = band(1.5, 8.5, edge(root)) * (.90 + .10 * n(root * .055));
  if (hash(id + 57.) >= prob)
    return;

  if(length(root)>172.)return;
  float base = height(root);
  if(length(root-vec2(6.,-24.))<13.)return;
  float low = o.y + v.y * start, high = o.y + v.y * end;
  if (min(low, high) < base + h * 1.42 && max(low, high) > base - .55) {
    vec3 origin = vec3(root.x, base, root.y);
    // Broad spreading emergent tropical umbrella crowns for lush canopy closure
    float w=(3.6+1.72*stand)*(.65+.55*sqrt(seed));
    vec3 bark = mix(vec3(.12, .088, .052), vec3(.18, .145, .095), hash(id + 7.));
    // Rich tropical palette: deep jade, vibrant canopy emerald, warm sunlit chartreuse-olive
    vec3 leafA = vec3(.017,.055,.044);
    vec3 leafB = vec3(.056,.124,.058);
    vec3 leafC = vec3(.163,.179,.064);
    vec3 leaf = mix(mix(leafA, leafB, stand), leafC, band(.54,.93,.53*hash(id+41.)+.38*exposure+.12*age));

    vec2 bend = (rand - .5) * .17;
    float r = h * .022;
    vec3 baseP = origin - vec3(0., .7, 0.);
    vec3 join = origin + vec3(bend.x * h, h * .34, bend.y * h);
    if (start < 220.) {
      limb(o, v, baseP, join, r * 1.28, r * .62, bark, t, norm, pigment, matId, occl);
    }
    vec3 leader = join + vec3(bend.x * h * .28, h * .42, bend.y * h * .28);
    if (start < 220.) {
      limb(o, v, join, leader, r * .68, r * .14, bark, t, norm, pigment, matId, occl);
    }

    float habit=n(root*.072+3.);
    float damage=exposure*band(.32,.8,hash(id+98.));
    int arms = 5+int(3.99*habit);
    for (int j = 0; j < 8; j++) {
      if (j >= arms)
        break;
      float z = float(j), u = (z + .35) / float(arms);
      float az = z * 2.399 + seed * 5.1 + .55 * hash(id + z);
      vec2 side = vec2(cos(az), sin(az)), perp = vec2(-side.y, side.x);
      float f = hash(id - z + 9.);
      float gap=damage*band(.1,.89,-side.x+.45*side.y);
      float cy=h*(.51+.37*u+.13*f+.10*stand+.12*habit-.14*gap);
      float arm = w*(.45+.46*f)*(1.-.26*u)*(1.-.65*gap)*(.83+.2*habit);
      vec3 joint = mix(join, leader, u);
      vec3 elbow =
          joint + vec3(side.x * arm * .58, (cy - joint.y + base) * .45, side.y * arm * .58);
      vec3 tip = origin + vec3(side.x * arm, cy, side.y * arm);
      if (start < 185.) {
        limb(o, v, joint, elbow, r * .44, r * .20, bark * .92, t, norm, pigment, matId, occl);
        limb(o, v, elbow, tip, r * .21, .020, bark, t, norm, pigment, matId, occl);
      }
      int sprays = start < 115. ? 3 : 2;
      for (int k = 0; k < 3; k++) {
        if (k >= sprays)
          break;
        float K = float(k);
        vec3 endP = mix(elbow, tip, .58 + .20 * K);
        endP.xz += perp * (K - 1.0) * arm * .39;
        float wind=phase-.17*endP.x-.08*endP.z;
        endP.x+=.029*sin(wind)+.010*sin(2.*wind+K);
        endP.y += h * .079 * (hash(id - z - K) - .5);
        if(start<92.)limb(o,v,elbow,endP,r*.117,.014,bark,t,norm,pigment,matId,occl);
        // Broad, slightly flattened tropical canopy cushions that knit together
        vec3 radii = vec3(w * (.29+.18*f+.08*habit), h * (.041+.073*f+.043*(1.-habit)), w * (.28+.14*seed+.07*habit));
        part(o, v, endP, radii, side*(.12+.28*habit), leaf * (.68 + .55 * hash(id + z * .7 + K)), seed + K, t,
             norm, pigment, matId, occl);
      }
    }
    // Lower understory palm/shrub mound to fill ground gaps into lush rainforest carpet
    if (start < 200.) {
      vec3 underC = origin + vec3(bend.x * 2.5, h * .24, bend.y * 2.5);
      part(o, v, underC, vec3(w * .93, h * .28, w * .93), vec2(0.), leaf * .76, seed + 4.3, t, norm,
           pigment, matId, occl);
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
  const float cell = 9.5;
  vec2 dir = vec2(v.x < 0. ? -1. : 1., v.z < 0. ? -1. : 1.) * max(abs(v.xz), vec2(.00001));
  vec2 id = floor(o.xz / cell), sg = sign(dir),
       next = ((id + step(vec2(0), sg)) * cell - o.xz) / dir, delta = cell / abs(dir);
  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitStand(o, v, id + vec2(k, j), t, norm, pigment, matId, occl);
  for (int j = 0; j < 78; j++) {
    float entry = min(next.x, next.y);
    if (entry >= min(t, 300.0) || (v.y>=0. && o.y+entry*v.y>58.))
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

// Volumetric equatorial cloud-belt ribbons wrapping the tepui waist + waterfall mist plume.
vec3 cloudBelt(vec3 eye, vec3 v, float maxT, vec3 sun, vec3 background) {
  float startT = 28.;
  float endT = min(maxT, 340.);
  if (endT <= startT)
    return background;
  float cosT = dot(v, sun);
  float g = .62;
  float hg = (1. - g * g) / (4. * 3.14159 * pow(max(.06, 1. + g * g - 2. * g * cosT), 1.5));
  vec3 sunWarm = vec3(1.38, 1.06, .72);
  vec3 mistAmb = vec3(.22,.36,.49);

  vec3 accum = vec3(0);
  float trans = 1.;
  const int STEPS = 24;
  float dt = (endT - startT) / float(STEPS);
  for (int i = 0; i < STEPS; i++) {
    float s = startT + (float(i) + .5) * dt;
    vec3 p = eye + v * s;
    float dEdge = edge(p.xz);
    // Mist ribbon clinging around the tepui's mid-cliff waist (y ~ 26-44m)
    float lift=fb3(p.xz*.042+6.);
    float waist=exp(-sq((p.y-24.-19.*lift)/(3.4+5.*lift)) -sq((dEdge-9.)/27.));
    waist*=band(.24,.69,n(p.xz*.024+17.)+.18*lift);
    vec2 q=vec2(p.x+.51*p.z,p.y)*vec2(.037,.108);
    float f=fract(uTime/3.);
    q+=.54*vec2(n(q*1.6),n(q*1.4+4.));
    float wisps=band(.36,.68,mix(fb(q-vec2(.48*f,0)),fb(q-vec2(.48*(f-1.),0)),band(0.,1.,f)));
    float dens = waist * wisps * .037;
    // Humid spray plume billowing at the foot of the hanging waterfall
    float plume = exp(-sq((p.x - 10.) / 10.) - sq((p.z + 24.) / 10.) - sq((p.y - 18.) / 13.));
    plume+=.13*exp(-sq((p.x-7.)/5.)-sq((p.z+19.)/5.)-sq((p.y-36.)/16.));
    dens += plume * (.024 + .068 * wisps);
    // Valley mist low over distant rainforest
    float valley = exp(-sq((p.y - 14.) / 10.)) * band(110., 260., s) *.004 * wisps;
    dens += valley;

    vec3 scatter=mix(vec3(.20,.315,.405),mistAmb+sunWarm*(.34+1.15*hg),
        band(.14,.87,wisps+.25*band(25.,50.,p.y)));
    if(trans<.02) break;
    float ext = exp(-dens * dt);
    accum += trans * scatter * (1. - ext);
    trans *= ext;
  }
  return accum+trans*background;
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec3 sampleScene(vec2 pixel) {
  phase=6.2831853*fract(uTime/3.);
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
  vec2 uv = (2. * pixel - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 ? vec3(.82, .18, .42) : SUN);

  if(uLightMode==2) sun=normalize(vec3(-1.,.15,-.12));
  if(uLightMode==3) sun=normalize(vec3(.45,.44,.9));
  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 270.0;
  float rise = v.y - grade * v.z;
  float above = eye.y - grade * eye.z - ceiling;
  if (above > 0.)
    t = rise < 0. ? above / -rise : FAR + 1.;
  for (int i = 0; i < 2200; i++) {
    steps = i;
    if (t > FAR)
      break;
    vec3 p = eye + t * v;
    if(length(p.xz)<174. && p.y>96.){
      lo=t;
      t+=min(175.-length(p.xz),(p.y-95.)/max(.001,-v.y));
      continue;
    }
    if (p.y - grade * p.z > ceiling + .01 && rise >= 0.) {
      t = FAR + 1.;
      break;
    }
    gap = terrain(p);
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    if(length(p.xz)>180.){t+=max(t*.003,gap*.42)*(uReference?.55:1.);continue;}
    t += max((uReference ? .45 : 1.) *
                 max(UNIT * .0015, t * .00075),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1499)
      break;
  }

  vec3 sunCol = uLight == 1 ? vec3(1.55, 1.50, 1.40) : vec3(2.28,1.84,1.39);
  vec3 skyAmb = vec3(.31,.41,.54);
  vec3 bounceCol = vec3(.14, .13, .08);

  vec3 color = sky(v, sun);
  float primaryT = FAR;

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (terrain(p)>0.)
        lo = m;
      else
        t = m;
    }
    primaryT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground=p.y;
    float footprint=max(.0001,t/uResolution.y);
    float e=max(.025,footprint*.74);
    vec2 h=vec2(e,0.);
    vec3 normal=normalize(vec3(terrain(p+h.xyy)-terrain(p-h.xyy),
      terrain(p+h.yxy)-terrain(p-h.yxy),terrain(p+h.yyx)-terrain(p-h.yyx))+vec3(0.,.000001,0.));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    // Project the grain along all three axes. Limit relief to the tangent plane.
    vec3 w=normal*normal;
    vec3 b=p*vec3(3.75,5.7,3.75);
    float fade=1.-band(.085,.27,footprint);
    if(fade>0.){
      vec3 chips=vec3(n(b.zy),n(b.xz),n(b.xy));
      float stone=dot(chips,w);
      vec3 flake=vec3(n(b.zy+13.),n(b.xz+17.),n(b.xy+29.))-.5;
      vec3 tangent=flake-normal*dot(flake,normal);
      normal=normalize(normal+fade*.68*tangent);
      float pits=dot(vec3(n(b.zy*2.17),n(b.xz*2.17),n(b.xy*2.17)),w);
      albedo*=1.+fade*(.71*(stone-.5)+.52*(pits-.5)*(1.-band(.06,.16,footprint)));
    }
    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 64; i++) {
      vec3 a = p + sun * reach;
      float g = terrain(a);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      if(t>300. && i>12)break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .25 + UNIT * .032);
    }
    float treeDist, tocc;
    vec3 treeN, treeC;
    int tmat;
    if (p.y<49. && length(q)<172. && vis > .01 && trees(p + normal * max(.08, e * .65), sun, 38., treeDist, treeN, treeC, tmat, tocc))
      vis *= .20;

    float nd = max(dot(normal, sun), 0.);
    float shelter = contact(q, ground);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) * (1. - .62 * shelter) +
                 bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis;
    color = albedo * illum;

    float bedWet =
        (1. - band(.46, 2.8, chute(q))) * band(-56., -38., q.y) * (1. - band(1., 7., q.y));
    color = mix(color, vec3(.036,.039,.038) * (.60 + .55 * vis), bedWet * (.38 + .42 * normal.y));

    // Distant tropical aerial perspective (cool turquoise-azure humidity)
    float haze = 1. - exp(-t / HAZE - max(0.,t-192.)*.0021);
    vec3 fogCol = mix(vec3(.155,.31,.43),vec3(.48,.61,.69),band(275.,1100.,t));
    if(t>350.) fogCol=mix(fogCol,sky(v,sun),band(610.,1130.,t));
    color = mix(color, fogCol, max(haze,band(870.,1199.,t)));

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  float waterT, waterAlpha;
  if (fallingSheet(eye, v, hit ? t : FAR, waterT, waterAlpha)) {
    vec3 pos = eye + waterT * v;
    float advect=phase+.44353*(pos.z+8.);
    float strand=.67*fb(pos.xy*vec2(3.,.12)+vec2(.2*cos(advect),sin(advect)))+.33*(.5+.5*sin(advect*4.+pos.x*3.));
    vec3 white = mix(vec3(.19,.33,.44),vec3(2.15,2.47,2.63), strand);
    if (uDebug == 0)
      color = mix(color, white*(.76+.24*band(-.12,.45,-sun.z)), waterAlpha);
    if (uDebug == 2)
      color = vec3(0., 1., waterT / FAR);
    t = waterT;
    primaryT = mix(primaryT,waterT,band(0.,.34,waterAlpha));
    hit = true;
  }

  float treeDist, treeOccl = 1.;
  vec3 treeN, treeC;
  int treeMat = 1;
  if (trees(eye, v, hit ? t : FAR, treeDist, treeN, treeC, treeMat, treeOccl)) {
    primaryT = treeDist;
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .35) / 1.35);
    float shadow = 1.;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * .95;
      vec3 a = pos + sun * reach;
      if (terrain(a)<0.) {
        shadow = .15;
        break;
      }
    }
    float shadeT, socc;
    vec3 shadeN, shadeC;
    int smat;
    if (trees(pos + treeN * .06 + sun * .14, sun, 22., shadeT, shadeN, shadeC, smat, socc))
      shadow *= .27;

    float backLit = pow(sat(dot(v, sun)), 3.0) * (treeMat == 2 ? 1. : 0.);
    vec3 sss = treeC * vec3(1.5, 1.85, .55) * backLit * (.35 + .65 * shadow) * .95;
    vec3 amb = skyAmb * (.52 + .48 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .6;
    float dTerm = treeMat == 2 ? wrapDiff : diffuse;
    color = treeC * (amb + shadow * sunCol * (.08 + .92 * dTerm) * treeOccl) + sss;

    float haze = 1. - exp(-treeDist / HAZE);
    vec3 fogCol = mix(vec3(.155,.31,.43),vec3(.48,.61,.69),band(275.,1100.,t));
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = treeN * .5 + .5;
    if (uDebug == 2)
      color = vec3(0., .5, treeDist / FAR);
  }

  if (uDebug == 0) {
    color = cloudBelt(eye, v, primaryT, sun,color);
    color = aces(color * 1.15);
  }
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  return pow(max(color,0.),vec3(1./2.2));
}

void main(){
  vec2 pixel=gl_FragCoord.xy;
  int count=(uDebug==0 && (pixel.y<uResolution.y*.80 || uView!=0 || uCamMode==1))?3:1;
  vec3 c=vec3(0.);
  for(int i=0;i<3;i++){
    if(i>=count)break;
    vec2 delta=i==0?vec2(0.):(i==1?vec2(.32,.26):vec2(-.32,-.26));
    c+=sampleScene(pixel+delta);
  }
  c/=float(count);
  fragColor=vec4(c,1.);
}
