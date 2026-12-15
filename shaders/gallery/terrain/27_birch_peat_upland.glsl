#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-27-birch-peat-upland
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Blanket peat slumps into dark incised hags with tannin bog pools; golden autumn silver birches
// root along the heather-clad peat shoulders under low northern sun.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime, uWindStrength;
uniform vec2 uWindHeading; // world XZ; zero uses the prevailing west-to-east gust
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
uniform int uCamMode,uLightMode;
// Loop is always three seconds, including hosts without a loop switch.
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

const float UNIT = 6.0, FAR = 880.0, SLOPE = 2.8, HAZE = 199.0;
const vec3 EYE=vec3(.45,2.85,25.8),LOOK=vec3(-1.22,4.12,0.);
const vec3 CLOSE=vec3(.15,1.92,14.95),CLOOK=vec3(4.36,2.94,4.);
const vec3 REVERSE=vec3(-2.5,3.26,-15.),RLOOK=vec3(2.,1.7,12.);
const vec3 SUN=vec3(-.69,.42,-.59);
float hagAxis(float z){ return -1.2+1.64*sin(.23*z)+.058*z+1.42*exp(-sq((z-16.)/3.7)); }
float hag(vec2 p){return abs(p.x-hagAxis(p.y));}
float bogWater(vec2 p){return 0.;}
float bedrock(vec2 p){
 float r=length(p);
 float d=hag(p)+2.4*(fb(p*.39)-.5);
 float pool=1.-band(6.,12.,abs(p.y-9.));
 float edge=d-1.62-2.55*pool-.94*exp(-sq((p.y-16.)/4.));
 float slump=fb(R*p*1.6);
 edge+=.68*(slump-.5)+6.*band(37.,67.,r);
 float low=1.7*(fb(p*.088)-.5)-.34;
 low-=.76*exp(-sq((p.y-16.)/4.7)-sq((p.x+.5)/3.8));
 float bank=(.7+1.8*n(p*.16))*band(-.29,1.10,edge);
 // Slid sod blocks remain at the toe of the eroded face.
 float toe=band(.48,.73,fb(p*1.26+3.))*exp(-sq((edge+.46)/.72));
 bank+=.47*toe+.14*(n(p*5.5)-.5)*exp(-edge*edge);
 float rise=band(5.,60.,r)*(1.+5.*fb(p*.034));
 float hills=band(63.,252.,r)*(41.*sq(fb(p*.009))+11.*ridge(p*.014)+21.*exp(-sq((p.x-4.)/46.)-sq((p.y+242.)/84.))
    +53.*exp(-sq((p.x+116.+.42*(p.y+330.))/85.)-sq((p.y+330.)/64.))
    +16.*exp(-sq((p.x+82.)/33.)-sq((p.y+339.)/41.))
    +4.*(ridge(p*.053)-.64));
 return low+bank+rise+hills+(1.-band(21.,76.,r))*((.038+.28*band(.33,.71,n(p*.21+8.))+.12*exp(-sq(edge/1.2)))*(fb(p*vec2(1.23,.81)+.62*slump)-.5)+.061*(n(p*5.4)-.5));
}
float height(vec2 p) { return max(bedrock(p), bogWater(p)); }

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;

  float moor = .54 * fb(q * .42) + .46 * ridge(q * vec2(2.1, 1.3));
  float fine = fb(q * 2.2);

  // Dark rich chocolate-black fibrous exposed peat in the incised hag walls
  vec3 wetPeat = mix(vec3(.028, .020, .016), vec3(.078, .052, .034), fine);
  // Autumn highland moorland: heather purple-russet, copper bracken, golden moor-grass, sphagnum moss
  vec3 heather = mix(vec3(.133, .032, .049), vec3(.28, .096, .044), moor);
  vec3 bracken = mix(vec3(.24, .115, .028), vec3(.42, .23, .052), fb(q * .18 + 3.));
  vec3 sphagnum = mix(vec3(.037, .095, .031), vec3(.148, .215, .058), fine);

  vec3 upland = mix(heather, bracken, band(.32, .68, fb(q * .065 + 7.)));
  upland = mix(upland, sphagnum, band(.43, .68, n(q * .095)) * (.43+.57*moor));

  // Exposed steep peat scarps stay dark fibrous peat; flat upper shoulders wear heather/bracken
  float shoulder=band(.06,.54,p.y)*band(.48,.84,N.y);
  vec3 col = mix(wetPeat, upland, shoulder);
  // Damp darkening near bog water level
  float damp = 1. - band(0., .45, p.y - bogWater(q));
  col *= mix(1., .52, damp);
  vec2 peatUV=vec2(q.y-.37*q.x,p.y*2.2+.22*n(q*3.));
  float fiber=fb(peatUV*7.)-.5;
  float moss=fb(q*14.);
  col=mix(col,mix(vec3(.082,.045,.019),vec3(.26,.218,.071),moss),shoulder*band(.38,.67,fb(q*.9+3.))*.72);
  col*=1.+(1.-band(.012,.045,px))*(moss-.5)*1.4;
  col*=1.+(1.-band(.012,.065,px))*((1.-shoulder)*1.28*fiber+shoulder*.83*(n(q*32.)-.5));
  return col;
}

// Advect fine scud across the slower broad cloud mass. Blend out
// each parcel before its travel resets.
float drift(vec2 q,float t){
  return n((q-vec2(.19,.04)*t)*9.5);
}
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.012,.095,.242);
  vec3 horizon = vec3(.75,.83,.91);
  vec3 c = mix(horizon, zenith, pow(sat(y), .31));
  c += vec3(.52, .32, .12) * pow(s, 5.5) * (1. - .55 * sat(y));
  vec2 q = v.xz / (y + .062);
  q = R * q * vec2(.82,1.17)+vec2(32.,7.);
  float a=6.2831853*fract(uTime/3.);
  q+=.32*vec2(fb(q*1.6),fb(q*2.+17.));
  float age=fract(uTime/3.),other=fract(age+.5);
  float scud=mix(drift(q,age),drift(q,other),.5+.5*cos(a));
  float cloud = .64 * fb(q * 1.05) + .24 * fb(q * 2.8 + 4.) + .12 * scud;
  float cLit = .64 * fb((q + sun.xz * .12) * 1.05) + .24 * fb((q + sun.xz * .12) * 2.8 + 4.);
  cloud+=.14*(fb(q*7.8)-.5)+.06*(fb(q*19.)-.5);
  float vapor = band(.39,.635,cloud) * band(.01, .16, y);
  float lit = sat(.84 - 2.65*(cloud-cLit)+.17*s-.54*cloud);
  vec3 cDark = vec3(.113,.164,.26);
  vec3 cLight = vec3(1.92,1.54,1.13);
  c = mix(c, mix(cDark, cLight, lit), vapor * .90);
  c += vec3(.58, .36, .14) * pow(s, 26.) + vec3(2.8, 2.2, 1.5) * band(.9996, .99995, s);
  return c;
}

// Per-shoot foliage in rest space, sheared with the growing axis.
float phase(){return 6.28318530718*fract(uTime/3.);}
vec2 wind(){return length(uWindHeading)>.0001?normalize(uWindHeading):normalize(vec2(1.,.35));}
// With no override the scene plays a moderate breeze.
float force(){return uWindStrength==0.?.74:sat(uWindStrength);}
void part(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 lean, vec3 albedo, float seed,
          inout float t, inout vec3 norm, inout vec3 pigment, inout int matId, inout float occl) {
  vec3 p = o - center, dir = v;
  p.xz -= lean * p.y;
  dir.xz -= lean * dir.y;
  vec3 a = dir / radii, b = p / radii;
  float aa = dot(a, a), bb = dot(a, b);
  vec3 residual=b-a*(bb/aa); float d=aa*(1.-dot(residual,residual));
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
  float stride = max(.017, (mid + halfSpan - nearT) / 9.);
  for (int j = 0; j < 10; j++) {
    if (at >= farT)
      break;
    radial = b + at * a;
    pos = p + dir * at + seed*3.;
    vec2 field = pos.xz * 1.2 + pos.y * vec2(.45, -.68);
    float clump = .60 * n(field * 1.75 + seed * 13.) + .40 * n((pos.xy + pos.z * .42) * 5.0 + seed);
    float micro = (1. - band(36., 105., at)) *
      (.62*n((pos.xy+pos.z*vec2(.42,-.55))*32.)+.58*n(field*44.)-.6);
    float fill = 1. - dot(radial, radial);
    if (clump + .53 * micro < (.50 + .065 * (1. - fill)) &&
        fill > .56 + (clump - .43) * 1.19 + micro * 1.13) {
      found = true;
      leaves = clump + .54 * micro;
      break;
    }
    at += stride;
  }
  if (!found)
    return;

  vec3 g = radial / radii;
  g.y -= dot(lean, g.xz);
  vec2 f = pos.xz + pos.y * vec2(.47, -.73);
  norm = normalize(normalize(g) + vec3(0., .22, 0.) +
                   2.2 * vec3(n(f * 15.1 + 8.) - .5, n(pos.xy * 16.4) - .45, n(f * 14.7 + 19.) - .5));
  float outer = sat(.55 * length(radial) + .45 * (radial.y * .5 + .5));
  pigment = mix(albedo * .52, albedo * vec3(1.22, 1.16, .88), outer) *
            (.58 + .78 * sat(leaves) + .24 * n(pos.xy * 11.5 + pos.z * 2.1));
  occl = sat(.32 + .68 * outer);
  matId = 2;
  t = at;
}

// Silver birch papery white bark with dark horizontal lenticel bands and dark fissured trunk base.
void limb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark, float baseY,
          inout float t, inout vec3 norm, inout vec3 pigment, inout int matId, inout float occl) {
  vec3 axis = tip - foot;
  float L = length(axis);
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r;
  float closest=-b/(abs(a)<.000001?.000001:a);
  vec3 residual=ox+closest*dx;
  float disc=a*(sq(r+closest*k*dy)-dot(residual,residual));
  if (disc <= 0. || abs(a) < .000001)
    return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= .015 || at >= t || y < 0. || y > L)
    return;
  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  float angle = atan(az.z, az.x+1.e-8);
  // Characteristic horizontal dark lenticels on white birch bark
  float lenticel = band(.62, .80, n(vec2(angle * 1.21 + n(pos.xz) * .8, pos.y * 28.)));
  float darkBase = 1. - band(.15, 1.92, pos.y - baseY + 1.45*(fb(vec2(angle*6.,pos.y*1.5))-.5));
  vec2 rings = vec2(angle * 16., pos.y * .45);
  float furrow = band(.38, .65, .6 * n(rings) + .4 * n(rings * 2.5));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(.08, 0)) - n(rings - vec2(.08, 0))) * 2.8);
  vec3 whiteBark = mix(bark, vec3(.14, .11, .09), lenticel * .78);
  vec3 basalBark = vec3(.075, .062, .052) * (.6 + .6 * furrow);
  pigment = mix(whiteBark, basalBark, darkBase * .88) * (.82 + .22 * furrow);
  occl = .65 + .35 * (1. - darkBase * .5);
  matId = 1;
  t = at;
}

bool recruits(vec2 id,vec2 root,float seed,bool mainTree,out float stand,out float exposure,out float h){
  stand = .75 * n(root * .031 + 8.) + .25 * hash(id + 76.);
  exposure=band(.35,.68,n(root*.053+2.))*band(8.,19.,-root.x);
  h = (1.-.54*exposure)*(2.8 + 8.4 * seed)*(1.-.42*band(22.,78.,length(root)));
  float glade = band(19.,26.,length(root-EYE.xz));
  float prob = (.018 + .94 * band(.47, .68, stand)) * (1.-band(52.,107.,length(root))) * band(1.6, 4.8, hag(root)) * glade;
  if(root.x< -6. && root.y<1.)prob=max(prob,band(.37,.63,n(root*.056+4.))*band(8.,17.,-root.x)*(1.-band(39.,71.,length(root))));
  // Regeneration concentrated in a lee pocket on the right-hand shoulder.
  float pocket=exp(-sq((root.x+19.)/11.)-sq((root.y+15.)/16.));
  if(root.x< -6.) {
    prob=max(prob*.36,pocket*1.85);
    h*=.34+.53*pocket+.19*hash(id+3.);
    if(root.x< -18. && root.y> -9.)prob=0.;
    if(hag(root)<4.4)prob=0.;
    exposure=max(exposure,1.-pocket);
  }
  if(root.x>4. && root.x<15. && root.y> -34. && root.y<0.)prob=0.;
  if(root.x< -8. && root.y<0. && hash(id+72.)<.12)prob=0.;
  if (!mainTree && (hash(id + 57.) >= prob || length(root-EYE.xz)<20. || length(root-vec2(6.,-6.))<11.))
    return false;
  return true;
}

float contact(vec2 q, float y) {
  vec2 id = floor(q / 10.2);
  vec2 rand = hash2(id + 13.);
  float seed = all(equal(id,vec2(0)))?.69:hash(id + 31.);
  bool mainTree=all(equal(id,vec2(0)));
  vec2 root = mainTree?vec2(6.5,5.):(id + .18 + .64 * rand) * 10.2;
  float stand,exposure,h;
  if(!recruits(id,root,seed,mainTree,stand,exposure,h))
    return 0.;
  float reach = min(2., h * .28);
  float d = length(q - root);
  return (1. - band(.12 * reach, reach, d)) * (.77 + .23 * n(q * 1.5));
}

// Propagating gust and second harmonic.
vec2 birchCrownBend(vec2 root,vec2 id,float h){
 float a=phase()-.36*dot(root,wind());
 return h*force()*wind()*(.019*sin(a)+.006*sin(2.*a+hash(id)*3.));
}
void visitStandPose(bool moving, vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  vec2 rand = hash2(id + 13.);
  float seed = all(equal(id,vec2(0)))?.69:hash(id + 31.);
  bool mainTree=all(equal(id,vec2(0)));
  vec2 root = mainTree?vec2(6.5,5.):(id + .18 + .64 * rand) * 10.2;
  vec2 rel = root - o.xz;
  float vv = dot(v.xz, v.xz), proj = dot(rel, v.xz) / max(vv, .0000001);
  float boundR = 10.2 * .92;
  float ds = boundR * boundR - dot(rel - proj * v.xz, rel - proj * v.xz);
  if (ds < 0.)
    return;
  float reach = sqrt(ds / max(vv, .0000001));
  float start = max(0., proj - reach), end = min(t, proj + reach);
  if (start > end || start > 215.0)
    return;

  float stand,exposure,h;
  if(!recruits(id,root,seed,mainTree,stand,exposure,h))
    return;

  float base = height(root);
  float low = o.y + v.y * start, high = o.y + v.y * end;
  if (min(low, high) < base + h * 1.32 + .6 && max(low, high) > base - 2.50) {
    vec3 origin = vec3(root.x, base, root.y);
    float w = (1.-.32*exposure)*10.2 * .26 * (1.-.34*band(22.,78.,length(root))) * (.46 + .98 * sqrt(seed));
    vec3 bark = vec3(.83, .81, .75);
    // Luminous autumn birch gold, amber-copper, and occasional late lime-gold
    vec3 leaf = mix(vec3(.68,.243,.013), vec3(.99,.664,.061), sat(stand + .30 * (seed - .42)));
    if(!mainTree){
      w*=.53+.47*band(1.,7.,h);
      leaf*=vec3(.49+.34*rand.x,.35+.45*rand.x,.76);
    }
    if (hash(id + 91.) > .82)
      leaf = vec3(.42,.144,.023); // occasional rowan/copper accent

    vec2 bend = mainTree?vec2(-.086,.082):(rand - .5) * .228+exposure*vec2(.071,.018);
    float r = h * .019;
    vec3 baseP = origin - vec3(bend.x*.55/.22, .55, bend.y*.55/.22);
    vec3 join = origin + vec3(bend.x * h, h * .22, bend.y * h);
    limb(o, v, baseP, join+normalize(join-baseP)*r*.37, r * 1.24, r * .62, bark, base, t, norm, pigment, matId, occl);
    vec3 leader = join + vec3(bend.x * h * -.65, h * .46, bend.y * h * .34);
    limb(o, v, join-normalize(leader-join)*r*.42, leader, r * .68, r * .12, bark, base, t, norm, pigment, matId, occl);
    // Characteristic twin/multi-stem mountain birch fork on ~45% of trees
    vec3 twin = join + vec3(-bend.x * h * -.84, h * .39, -bend.y * h * .55 - .4);
      if (seed > .52 && start < 110.) {
      limb(o, v, join-normalize(twin-join)*r*.42, twin, r * .52, r * .10, bark, base, t, norm, pigment, matId, occl);
    }

    vec2 crownBend=moving ? birchCrownBend(root,id,h) : vec2(0.);
    int arms = start < 85. ? (mainTree?15:8+int(rand.x*7.)) : 8;
    for (int j = 0; j < 15; j++) {
      if (j >= arms)
        break;
      float z = float(j), u = (z + .4) / float(arms);
      float az = z * 2.399 + seed * 5.1 + .65 * hash(id + z);
      vec2 side = vec2(cos(az), sin(az)), perp = vec2(-side.y, side.x);
      float f = hash(id - z + 9.);
      float cy = h * (.395 + .51 * u + .118 * f);
      float arm =
          w*(.91+.65*hash(id+z*7.31)) * (.78 + .24 * sin(az + seed)) * (.58 + .38 * f) * (1. - .36 * u) * (.68 + .32 * seed);
      if(mainTree){
        cy+=h*(.134*exp(-sq((u-.78)/.122))-.107*f);
        arm*=.78+.39*f;
        if(u>.9)arm*=.56;
      }
      vec3 joint = mix(join,seed>.52 && j%3==1 && start<110.?twin:leader,u);
      vec3 elbow =
          joint + vec3(side.x * arm * .52+.16*perp.x, (cy - joint.y + base) * (.42+.28*f), side.y * arm * .52+.16*perp.y);
      vec3 tip = joint + vec3(side.x * arm, cy+base-joint.y, side.y * arm);
      if(moving) {
        tip.xz += crownBend*(.55+.45*u);
        elbow.xz += crownBend*(.12+.12*u);
      }
      if(start<75.)part(o,v,tip,vec3(.36,.48,.37)*w*.31,side*.23,leaf,seed+z,t,norm,pigment,matId,occl);
      if (start < 95.) {
        limb(o, v, joint, elbow, r * .28, r * .12, bark * .48, base - 5., t, norm, pigment, matId,
             occl);
        vec3 spur=mix(elbow,tip,.53)+vec3(.115*perp.x,.125*f,.115*perp.y);
        limb(o,v,elbow,spur,r*.136,.015,bark*.29,base-5.,t,norm,pigment,matId,occl);
        limb(o, v, spur, tip, .016, .007, bark*.23, base - 5., t, norm, pigment, matId, occl);
      }
      int sprays = start < 75. ? 7 : 3;
      for (int k = 0; k < 7; k++) {
        if (k >= sprays)
          break;
        float K = float(k);
        vec2 bud=hash2(id+vec2(z,K)*13.71);
        vec3 endP = mix(elbow, tip, .17 + 1.07*bud.x);
        endP.y-=h*.056*bud.y*bud.y;
        endP.xz+=wind()*.022*force()*sin(phase()*3.+z+K*.77);
        endP.xz += perp * (bud.y-.5)*arm*1.51;
        endP.y += h * .098 * (hash(id - z - K*3.37) - .5);
        float node=bud.x*.81;
        vec3 fork=mix(elbow,tip,node)+vec3(.115*perp.x,.125*f,.115*perp.y)*min(node/.53,(1.-node)/.47);
        vec3 crook=mix(fork,endP,.56)+vec3(side.x,.94,side.y)*(.04+.13*bud.y);
        if(start<80.)limb(o,v,fork,crook,r*.106,.011,bark*.21,base-5.,t,norm,pigment,matId,occl);
        if (start < 80.)
          limb(o, v, crook, endP, .012, .005, bark*.18, base - 5., t, norm, pigment, matId, occl);
        vec3 radii = (.41+.55*hash(bud*28.))*vec3(w * (.13 + .07 * f), h * .063 * (.65 + .49 * f), w * (.135 + .046 * seed));
        if(start<65.){
          part(o,v,crook,radii*vec3(.75,.83,.82),side*.35,leaf*.69,seed+K-z,t,norm,pigment,matId,occl);
        }
        if(start<40. && bud.x>.23){
          vec3 tail=endP+vec3(side.x*.21,-h*(.034+.095*bud.x),side.y*.21);
          tail.xz+=crownBend*.29;
          limb(o,v,endP,tail,.009,.003,bark*.17,base,t,norm,pigment,matId,occl);
          part(o,v,tail,radii*vec3(.32,.62,.33),-side*.14,leaf*.84,seed+K*11.+z,t,norm,pigment,matId,occl);
          part(o,v,mix(endP,tail,.56),radii*vec3(.48,1.22,.51),-side*.28,leaf*.93,seed+K+z,t,norm,pigment,matId,occl);
        }
        part(o, v, endP, radii, side * (.02+.45*bud.y), leaf * (.74 + .59 * hash(id + z * .7 + K)), seed + K + z*1.37, t,
             norm, pigment, matId, occl);
      }
    }
    // Young birch saplings & bog-myrtle shrubs on neighboring hummocks
    if (!mainTree && hash(id+55.)>.32 && start < 105. && hag(root)>6.) {
      vec2 off = (hash2(id-9.)-.5)*6.;
      vec2 q = root + off;
      float y = height(q);
      vec3 foot = vec3(q.x, y - .16, q.y);
      float ht = min(h*.72,(1.5 + 3.4 * rand.y) * .88);
      vec3 top = foot + vec3(off.x * .25, ht, off.y * .20);
      limb(o, v, foot, top, .035 + ht * .020, .014, bark, y, t, norm, pigment, matId, occl);
      for (int k = 0; k < 4; k++) {
        float z = float(k);
        vec2 side = vec2(cos(z * 2.4 + seed), sin(z * 2.4 + seed));
        vec3 joint = mix(foot, top, .32 + .12 * z);
        vec3 endP = joint + vec3(side.x * (.48 + .10 * z), ht * .32, side.y * (.46 + .1 * z));
        if(moving) endP.xz += crownBend*(ht/h)*(.4+.12*z);
        limb(o,v,joint,endP,.028,.006,bark*.25,y,t,norm,pigment,matId,occl);
        part(o, v, endP, vec3(.52 + .12 * rand.x, ht * .21, .50), side * .38,
             leaf * (.62 + .28 * rand.y), seed + z, t, norm, pigment, matId, occl);
      }
    }
  }
}

void visitStand(vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  visitStandPose(true,o,v,id,t,norm,pigment,matId,occl);
}

bool trees(vec3 o, vec3 v, float limit, out float t, out vec3 norm, out vec3 pigment,
           out int matId, out float occl) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  matId = 1;
  occl = 1.;
  const float cell = 10.2;
  vec2 dir = vec2(v.x < 0. ? -1. : 1., v.z < 0. ? -1. : 1.) * max(abs(v.xz), vec2(.00001));
  vec2 id = floor(o.xz / cell), sg = sign(dir),
       next = ((id + step(vec2(0), sg)) * cell - o.xz) / dir, delta = cell / abs(dir);
  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitStand(o, v, id + vec2(k, j), t, norm, pigment, matId, occl);
  for (int j = 0; j < 68; j++) {
    float entry = min(next.x, next.y);
    if (entry >= min(t, 215.0))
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

// Golden moor-grass & heather tussocks on the drier peat banks.
void herbs(vec3 eye, vec3 ray, vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 p, vec3 normal, float dist,
           float visibility, inout vec3 color) {
  if (dist > 36.)
    return;
  const float pitch = .153;
  float span = min(5.2, .72 / max(.12, -dot(ray, normal)));
  float start = max(.01, dist - span);
  vec3 from = eye + ray * start;
  vec2 grid = R * from.xz, travel = R * ray.xz;
  vec2 id = floor(grid / pitch);
  vec2 dir =
      vec2(travel.x < 0. ? -1. : 1., travel.y < 0. ? -1. : 1.) * max(vec2(.00001), abs(travel));
  vec2 stepT = pitch / abs(dir);
  vec2 next = ((id + step(vec2(0), dir)) * pitch - grid) / dir;
  float first = dist - start;
  vec3 best = color;
  // Walk one major-axis slice at a time, including adjacent roots.
  // The crown of a bent tussock may cross its root cell boundary.
  bool major=abs(dir.x)>abs(dir.y);
  vec2 across=major?vec2(0.,1.):vec2(1.,0.);

  float stepAlong=major?stepT.x:stepT.y;
  float crossAt=major?next.x:next.y;

  for (int stepIdx = 0; stepIdx < 37; stepIdx++) {
    float midAt=crossAt-.5*stepAlong;
    vec2 middle=floor((grid+midAt*dir)/pitch);
    for(int k=-3;k<=3;k++){
    id=middle+float(k)*across;
    float seed = hash(id + 23.);
    vec2 cellCenter = transpose(R) * ((id + .065 + .87 * hash2(id)) * pitch);
    float dSide=dot(R*cellCenter-grid,normalize(vec2(-dir.y,dir.x)));
    if(abs(dSide)>.255 || seed<.085)continue;
    float g=bedrock(cellCenter);
    vec2 lateral=normalize(vec2(-dir.y,dir.x));
    lateral=transpose(R)*lateral;
    float alongRay=dot(cellCenter-from.xz,ray.xz)/max(.00001,dot(ray.xz,ray.xz));
    float tuft=.55*fb(cellCenter*1.5)+.45*n(cellCenter*.82+6.);
    float humid=1.-band(.05,.68,g);
    float sedge=band(.35,.73,n(cellCenter*1.34+33.))*humid;
    tuft*=.76+.32*band(.12,.71,n(cellCenter*.61))+.26*sedge;
    float len=(.071+.64*sq(tuft)+.02*humid)*(.46+.91*seed)*(1.-band(17.,35.,dist));
    float above=from.y+alongRay*ray.y-g;
    if(g>.018 && above>-.054 && above<len+.04 && tuft+seed*.45>.41+.24*humid && alongRay>0. && alongRay<first){
      float tilt=abs(bedrock(cellCenter+vec2(.12,0.))-g)+abs(bedrock(cellCenter+vec2(0.,.12))-g);
      float colonize=1.-band(.08,.28,tilt);
      len*=colonize;
      float sway=force()*dot(wind(),lateral)*(.15+.21*sin(phase()-.86*dot(cellCenter,wind())+seed*.6));
      float delta=dot(cellCenter-from.xz,lateral);
      float lodge=band(.39,.68,fb(cellCenter*.79+5.));
      float lay=(tuft-.51)*.74+lodge*.18+.68*(seed-.5);
      float fan=.47+1.23*hash(id+2.);
      float bronze=band(.25,.74,fb(cellCenter*.48)+humid*.34);
      for(int j=0;j<22;j++){
        vec2 a=hash2(id+float(j)*3.71);
        float rootOffset=(a.x-.5)*.073;
        float u=(above+rootOffset*ray.y+.015*a.y)/(max(len,.0001)*(.32+.68*a.y));
        if(u>1. || u<0.)continue;
        float x=delta+(a.x-.5)*(.054+min(.33,len*fan*u*(.87+u)))+min(len,.22)*(sway+lay)*u*u;
        x+=.023*sin(4.*u+a.y*7.)*u+.058*(a.y-.5)*u*u;
        x=delta+.234*tanh((x-delta)*4.27);
        float head=band(.84,.95,u)*(1.-band(.96,1.,u))*step(.88,a.y)*sedge*band(.25,.72,seed);
        float w=(.0024+.0031*seed)*(1.-.92*u)+.008*head;
        float aa=.63*(start+alongRay)/uResolution.y;
        float cov=band(-aa,aa,w-abs(x))*min(1.,w/aa*1.5);
        if(cov<.01)continue;

        first=alongRay;
        vec3 straw=mix(vec3(.24,.05,.024),vec3(.62,.351,.12),bronze);
        straw=mix(straw,vec3(.53,.396,.217),head);
        best=mix(best,straw*(.5+a.y)*(.085+u*1.26)*(skyAmb+sunCol*(.04+.5*visibility*colonize)*(.46+a.x)),cov);
      }
    }
    }
    if(crossAt>first+.35)break;
    crossAt+=stepAlong;
  }
  color = best;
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
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode==1) {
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
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * pixel - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 || uLightMode==2 ? vec3(.8, .17, .4) : uLightMode==3 ? vec3(.12,.26,-1.) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float crest=0.,clearance=.58; float grade = 0.0, ceiling = 152.0;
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
    if(t>1. && t<20. && gap<clearance && p.y>.62){crest=t;clearance=gap;}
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

  vec3 sunCol = uLight == 1 ? vec3(1.5, 1.46, 1.38) : vec3(2.25, 1.54, .92);
  vec3 skyAmb = vec3(.286,.379,.485);
  vec3 bounceCol = vec3(.14, .09, .05);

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
    float e = max(UNIT * .00185, footprint * 1.45);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    // Blend horizontal moss with vertical cut peat. Fibres follow
    // deposition surfaces, with local tears in the wet face.
    float scarp=1.-band(.48,.88,normal.y);
    vec2 cutFace=vec2(q.y+.39*q.x,p.y+.084*fb(q*3.));
    vec2 cutZ=vec2(q.x-.25*q.y,cutFace.y);
    float aspect=band(.19,.84,abs(normal.z));
    float seam=mix(fb(cutFace*vec2(3.6,22.)),fb(cutZ*vec2(3.6,22.)),aspect);
    float torn=mix(fb(cutFace*vec2(32.,39.)),fb(cutZ*vec2(32.,39.)),aspect);
    albedo=mix(albedo,vec3(.089,.046,.022)*(.18+.96*seam+.7*torn),scarp*.77);
    float grain=mix(fb(q/(UNIT*.026)),fb(cutFace*vec2(5.,14.)),scarp);
    float flakes=fb(cutFace*vec2(11.,19.))-.5;
    normal=normalize(normal+scarp*vec3(flakes*.5,(seam-.5)*1.48+(torn-.5)*1.7,flakes*.48));
    float bumpScale = UNIT * .024;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .25 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo*=1.+scarp*(.39+flakes*.88+1.48*(torn-.5));
    albedo *= .42 + 1.04 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 64; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .25 + UNIT * .032);
    }
    float treeDist, tocc;
    vec3 treeN, treeC;
    int tmat;
    if (vis > .01 && trees(p + normal * max(.08, e * .65), sun, 44., treeDist, treeN, treeC, tmat, tocc))
      vis *= .20;

    float nd = max(dot(normal, sun), 0.);
    vis*=.41+.59*band(.29,.52,fb((q+sun.xz*(12.-p.y))*.026+3.));
    float shelter = contact(q, ground);
    albedo*=1.-.35*shelter;
    vec3 illum = skyAmb * (.45 + .55 * normal.y) * (1. - .64 * shelter) +
                 bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis;
    color = albedo * illum;
    // Low blue skylight reflected by sodden fibres just above the meniscus.
    color+=scarp*(1.-band(.0,.62,p.y))*vec3(.008,.013,.019)*(.5+grain);

    // Dark mirror-like tannin peat bog water inside the incised hag channel
    float depth = max(0., bogWater(q) - bedrock(q));
    if (depth > 0.) {
      float a=phase();
      float rip=sin(dot(q,wind())*29.-a*4.+fb(q*1.82)*5.);
      rip+=.53*sin(dot(q,R*wind())*47.-a*5.+n(q*3.)*3.);
      rip*=force()*band(.05,.27,depth)*(.32+.89*n(q*1.2))*(1.-band(.012,.035,footprint));
      rip+=.42*sin(dot(q,wind())*13.-a*2.+fb(q*.7)*4.)*force();
      vec3 wn = normalize(vec3(.009 * rip, 1., .006*(n(q*5.)-.5)+.005*rip));
      float fres = .095 + .91 * pow(1. - sat(dot(-v, wn)), 5.);
      vec3 reflected=reflect(v,wn);
      vec3 refl=sky(reflected,sun)*.84;
      float rt,ra;vec3 rn,rc;int rm;
      if(trees(p,reflected,42.,rt,rn,rc,rm,ra))refl=rc*(skyAmb+.35*sunCol);
      for(int k=1;k<36;k++){
        float reach=.029*float(k*k);
        if(reach>=rt)break;
        vec3 rp=p+reach*reflected;
        if(bedrock(rp.xz)>rp.y){refl=vec3(.075,.043,.025)*(.65+.75*n(rp.xz*3.));break;}
      }
      refl=mix(refl,vec3(.15,.14,.13),.14+.18*band(.012,.034,footprint));
      float path = depth / max(.55, -refract(v, wn, .75).y);
      // Deep tea-colored peat water absorbs rapidly into rich mahogany-black
      vec3 bogTint = color * exp(-path * vec3(5.5, 9.2, 14.0));
      vec3 waterCol = mix(bogTint, refl, fres);
      color = mix(color, waterCol, band(0., .04, depth));
    }
    {
      herbs(eye, v, sun, sunCol, skyAmb, p, normal, t, vis, color);
    }

    float haze = 1. - exp(-t / HAZE);
    float valMist = (1. - exp(-t / 150.)) * exp(-max(0., ground - 15.) * .10) * .28;
    vec3 fogCol = mix(vec3(.128,.235,.38), sky(vec3(v.x, .04, v.z), sun) * .72, .28);
    fogCol+=vec3(.148,.135,.114)*band(124.,404.,t); color = mix(color, fogCol, sat(haze + valMist*.74)*.90);

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  float treeDist, treeOccl = 1.;
  vec3 treeN, treeC;
  int treeMat = 1;
  if (trees(eye, v, hit ? t : FAR, treeDist, treeN, treeC, treeMat, treeOccl)) {
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .36) / 1.36);
    float shadow = 1.;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * .88;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = .16;
        break;
      }
    }
    float shadeT, socc;
    vec3 shadeN, shadeC;
    int smat;
    if (trees(pos + treeN * .06 + sun * .1, sun, 28., shadeT, shadeN, shadeC, smat, socc))
      shadow *= .32;

    // Glowing golden backlit birch leaf translucency
    float backLit = pow(sat(dot(v, sun)), 2.8) * (treeMat == 2 ? 1. : 0.);
    vec3 sss = treeC * vec3(1.14,.91,.48) * backLit * (.5 + .50 * shadow) * 1.1;
    vec3 amb = skyAmb * (.58 + .42 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .7;
    float dTerm = treeMat == 2 ? wrapDiff : diffuse;
    color = treeC * (amb + shadow * sunCol * (.10 + .90 * dTerm) * treeOccl) + sss;

    float haze = 1. - exp(-treeDist / HAZE);
    color*=mix(1.,.67,band(22.,44.,treeDist));
    vec3 fogCol = mix(vec3(.128,.235,.38), sky(vec3(v.x, .04, v.z), sun) * .72, .28);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = treeN * .5 + .5;
    if (uDebug == 2)
      color = vec3(0., .5, treeDist / FAR);
  }

  if(crest>0. && t>crest+2.){
    vec3 bank=eye+v*crest;
    herbs(eye,v,sun,sunCol,skyAmb,bank,vec3(0,1,0),crest+1.,.58,color);
  }
  if (uDebug == 0)
    color = aces(color * 1.15);
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  return color;
}
void main(){
  vec2 p=gl_FragCoord.xy;
  vec3 c=vec3(0.);
  for(int j=0;j<3;j++){
    vec2 off=j==0?vec2(-.32,-.21):j==1?vec2(.30,-.15):vec2(.02,.36);
    c+=sampleScene(p+off);
  }
  fragColor=vec4(pow(max(c/3.,0.),vec3(1./2.2)),1.);
}
