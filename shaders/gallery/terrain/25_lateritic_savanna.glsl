#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-25-lateritic-savanna
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Late-afternoon East African savanna: red lateritic seasonal washes, fluted termite mounds,
// golden-ochre tallgrass, and flat-topped umbrella acacias under towering equatorial cumulus.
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

const float UNIT = 6.0, FAR = 760.0, SLOPE = 2.1, HAZE = 435.0;
const vec3 EYE = vec3(11.48, 2.29, 35.8);
const vec3 LOOK = vec3(6.55, 4.11, 11.);
const vec3 CLOSE = vec3(11.05, 2.12, 31.29);
const vec3 CLOOK = vec3(13.83, .20, 24.9);
const vec3 REVERSE = vec3(-20.0, 5.5, -35.0);
const vec3 RLOOK = vec3(12.0, 2.2, 26.0);
// Golden late-afternoon savanna sun casting dramatic warm light across acacia crowns and grass.
const vec3 SUN = vec3(-.87,.48,-.34);

float wash(vec2 p) {
  float bend=sin(p.y*.059);
  float channel=p.x-7.*bend-p.y*.125+.49*sin(p.y*.62)+.91*sin(p.y*.21+1.);
  float w1=abs(channel)*(.86+.39*n(p*.21));
  float w2 = abs(p.x + .60 * p.y + 6. * sin(p.y * .044)) + max(0., -p.y) * .32;
  return max(0.,min(w1,w2)+.83*(fb(p*.48)-.48)+.28*(n(p*2.6)-.5));
}
float nest(vec2 p,float scale){
  p/=scale;
  vec2 r=p+vec2(.14,-.08);
  p+=.036*(vec2(n(p*5.),n(p*4.+9.))-.5);
  r=p+vec2(.14,-.08);
  float a=atan(r.y,r.x+.00001);
  float d=length(r*vec2(.78,1.))*(.92+.12*sin(7.*a)+.11*sin(4.*a+1.));
  float core=1.01*exp(-5.5*d*d)+.66*exp(-1.23*d*d);
  float buttress=1.32*exp(-7.*dot(p-vec2(.42,.1),p-vec2(.42,.1)));
  vec2 rib=(p-vec2(-.65,.21))*vec2(1.,1.65);
  vec2 spur=(p-vec2(.14,.53))*vec2(1.58,.87);
  float apron=.56*exp(-2.6*dot(rib,rib))+.69*exp(-3.2*dot(spur,spur));
  float turret=.59*exp(-37.*dot(r,r));
  float crust=.84+.31*fb(p*3.1)+.059*n(p*18.);
  return scale*(max(core,buttress)+.26*min(core,buttress)+turret+apron)*crust;
}
float mound(vec2 p){
  if(length(p-vec2(13.86,24.9))<4.)return nest(p-vec2(13.86,24.9),1.05);
  vec2 id=floor(p/19.);
  vec2 c=(id+.22+.56*hash2(id))*19.;
  if(length(p-c)>3.8||hash(id+17.)<.79||wash(c)<4.2)return 0.;
  float colony=n(c*.034+13.);
  if(colony<.28||length(c-vec2(39.,-169.))<53.)return 0.;
  vec2 local=p-c;
  float az=hash(id+3.)*6.283+colony;
  local=mat2(cos(az),sin(az),-sin(az),cos(az))*local;
  float life=hash(id+23.);
  float scale=.38+.60*hash(id-1.);
  local*=vec2(.78+.33*life,1.09-.23*life);
  float spire=nest(local,scale);
  float eroded=scale*.73*exp(-dot(local,local)*1.22);
  return mix(eroded,min(spire,scale*(.83+1.32*life)),band(.18,.91,life)*(.38+.87*colony));
}
// Resistant gravel lenses left by waning sheet flow
float gravel(vec2 p,float pitch){
  vec2 id=floor(p/pitch);
  vec2 q=fract(p/pitch)-.23-.54*hash2(id+8.);
  float a=hash(id+19.);
  float k=dot(q,q)+1.19*(hash(id-1.)-.5)*q.x*q.y;
  return pitch*(.038+.063*a)*sqrt(max(0.,1.-k/(.012+.039*a)))*band(.34,.69,a);
}
float height(vec2 p) {
  // Broad undulating savanna plain + distant blue-haze kopje ridges on horizon
  float kopje = length(p)<95.?0.:band(95., 260., length(p)) * (20.*sq(fb(p*.007))+8.*ridge(p*.013)+22.*band(.39,.72,fb(p*.004+13.)));
  float w=wash(p);
  float bed=11.5*fb(p*.016)+.32*n(p*.33);
  float alluvium=(1.-band(1.,9.,w))*(1.-band(35.,96.,abs(p.y)));
  bed=mix(bed,min(bed,4.89-.029*p.y+.11*n(p*.43)),.55*alluvium);
  float cut=band(.26,.76,n(p*.32+7.));
  float bank=band(.59+.56*cut,2.71-.58*cut,w);
  float relief=.61*bank+.16*bank*(1.-bank)*(2.*fb(p*2.)-1.);
  if(w<3.)relief+=(1.-band(2.,3.,w))*(.043*fb(p*6.)+
     band(.27,.61,n(p*1.3))*gravel(p,.265)+gravel(R*p,.099)+
     1.36*gravel(R*p+9.,.55)*band(.38,.65,fb(p*1.57+3.)));
  // Weathered residual ridge with two exposed granite shoulders
  vec2 r=(p-vec2(39.,-169.))*vec2(.025,.034);
  float hill=max(0.,1.-dot(r,r)*.54);
  float knoll=max(0.,1.-length((r+vec2(.83,.07))*vec2(1.7,1.)));
  float rock=hill>0.?hill*(3.+9.*band(.29,.83,hill+.32*(fb(p*.081)-.51))+
                3.*fb(p*.19)):0.; rock+=11.*knoll;
  return kopje+bed+relief+mound(p)+rock;
}

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float w = wash(q);
  float m = mound(q);
  float grass = band(1.12, 3.82, w) * (1. - band(.05, .36, m)) * band(.14, .54, fb(q * .082));

  // Iron-rich terracotta red-ochre lateritic soil & dry wash sand
  vec3 laterite = mix(vec3(.24, .068, .024), vec3(.48, .175, .052), fb(q * .62));
  vec3 washSand = mix(vec3(.24,.073,.032), vec3(.52,.208,.095), fb(q * 1.4));
  vec3 dirt = mix(washSand, laterite, band(.2, 1.8, w));

  // Sun-cured golden Serengeti grassland with subtle green seasonal flush
  float tuft = .65*fb(q * vec2(2.4, 1.05))+.35*n(q*vec2(.77,.41)+1.37);
  vec3 dryGold = vec3(.57,.355,.095);
  vec3 greenFlush = vec3(.145, .195, .042);
  vec3 stalk = mix(greenFlush, dryGold, sat(.44+.44*tuft+.83*(fb(q*.17)-.44)));
  float lag=band(.002,.021,gravel(R*q+9.,.55)*band(.38,.65,fb(q*1.57+3.)));
  dirt=mix(dirt,mix(vec3(.097,.054,.035),vec3(.39,.22,.119),n(q*7.)),lag*(1.-band(2.,3.,w)));
  float armoring=band(.012,.025,gravel(q,.265)*band(.27,.61,n(q*1.3)));
  dirt=mix(dirt,vec3(.165,.059,.032),armoring*(1.-band(.008,.04,px)));
  dirt*=.58+.74*fb(vec2(q.x*9.,q.y*4.)+fb(q*2.));
  dirt=mix(dirt,vec3(.39,.129,.052)*(.61+.73*fb(q*9.+p.y)+.2*n(q*53.)),band(.05,.27,m));
  vec3 soil=mix(dirt, stalk * (.46 + .54 * tuft), grass);
  float stone=(1.-band(.65,.93,N.y))*band(9.,16.,p.y);
  vec2 block=vec2(q.x+q.y*.42,p.y+.08*q.x);
  soil*=1.-.24*(1.-band(.004,.021,px))*grass*band(.31,.62,tuft);
  return mix(soil,vec3(.24,.162,.117)*(.42+fb(block*.65)+.28*n(block*2.)),stone);
}

float cloudField(vec2 p){
  p+=.13*vec2(fb(p*3.),fb(p*4.+8.));
  float deck=.6*fb(p*vec2(.84,1.17))+.27*fb(p*2.2+5.)+.13*fb(p*6.8);
  // Warm rising lobes share a shallow, cooler condensation base.
  float tower=exp(-dot((p-vec2(16.51,1.29))*vec2(1.1,1.5),(p-vec2(16.51,1.29))*vec2(1.1,1.5)));
  return deck-.469-.134*max(p.y-.52,0.)-.86*max(.64-p.y,0.)+.206*tower;
}
vec3 sky(vec3 v,vec3 sun){
  float y=max(.0,v.y), glare=sat(dot(v,sun));
  vec3 skyBlue=mix(vec3(.89,.73,.57),vec3(.044,.207,.47),band(.0,.445,y));
  skyBlue+=vec3(1.3,.84,.49)*pow(glare,9.);
  if(y<.058)return skyBlue;
  float a=atan(v.x,-v.z+.00001);
  if(v.z>0.)a=mix(a,v.x,band(0.,.66,v.z));
  float phase=6.2831853*fract(uTime/3.);
  vec2 p=vec2(a*4.8+18.98,y*4.96);
  // Two advected samples exchange weight while the hidden one resets.
  float tick=fract(uTime/3.);
  vec2 a0=p+vec2(.062,.013)*(tick-.5), a1=p+vec2(.062,.013)*(fract(tick+.5)-.5);
  float blend=.5+.5*cos(phase);
  float d=mix(cloudField(a0),cloudField(a1),blend);
  vec2 offset=vec2(sun.x*.27,.23);
  float light=mix(cloudField(a0+offset),cloudField(a1+offset),blend);
  float glow=band(-.073,.30,(d-light)*1.14+.21*(p.y-1.15)-.48*d);
  vec3 vapor=mix(vec3(.246,.308,.433),vec3(3.45,2.79,1.96),glow);
  return mix(skyBlue,vapor,band(-.043,.031,d)*band(.058,.18,y));
}

// Flat-topped airy umbrella acacia canopy sprays.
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
  float stride = max(.025, (mid + halfSpan - nearT) / 8.);
  for (int j = 0; j < 12; j++) {
    if (at >= farT)
      break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = pos.xz * 1.35 + pos.y * vec2(.45, -.65);
    float clump = .60 * n(field * 1.8 + seed * 13.) + .40 * n((pos.xy + pos.z * .4) * 5.2 + seed);
    float micro = (1. - band(38., 115., at)) * (n(field * 13.0) - .5);
    float fill = 1. - dot(radial, radial);
    if (fill > .56+1.2*(clump-.5)+1.1*micro && clump+.63*micro<.53) {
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
  norm = normalize(normalize(g) + vec3(0., .28, 0.) +
                   2.2 * vec3(n(f * 5.1 + 8.) - .5, n(pos.xy * 5.4) - .45, n(f * 4.7 + 19.) - .5));
  float outer = sat(.45 * length(radial) + .55 * (radial.y * .5 + .5));
  pigment = mix(albedo * .48, albedo * vec3(1.25, 1.28, .85), outer) *
            (.56 + .78 * sat(leaves) + .24 * n(pos.xy * 11.8 + pos.z * 2.1));
  occl = sat(.28 + .72 * outer);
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
  float angle = atan(az.z, az.x+.000001)+.039*fb(pos.xy*2.+pos.z);
  vec2 rings = vec2(angle * 6.+.84*fb(pos.xy*3.+pos.z), pos.y * 2.47);
  float furrow = band(.38, .65, .62 * n(rings) + .38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(.08, 0)) - n(rings - vec2(.08, 0))) * 4.0);
  pigment = bark * (.49 + .63 * furrow + .22 * n(pos.xy * 4. + pos.z));
  occl = .52 + .48 * furrow;
  matId = 1;
  t = at;
}

float contact(vec2 q, float y) {
  vec2 id = floor(q / 21.0);
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .18 + .64 * rand) * 21.0;
  if(all(equal(id,vec2(0)))) return 0.;
  float stand = .75 * n(root * .031 + 8.) + .25 * hash(id + 76.);
  float h = 2.1 + 8.5 * seed;
  float prob = (.086 + .55 * band(.33, .68, stand)) * band(1.6, 5., wash(root));
  if (hash(id + 57.) >= prob)
    return 0.;
  float reach = min(8.2, h * .55);
  float d = length(q - root);
  return (1. - band(.12 * reach, reach, d)) * (.77 + .23 * n(q * 1.5));
}

void visitStand(vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .18 + .64 * rand) * 21.0;
  bool veteran=all(equal(id,vec2(0))); if(veteran){root=vec2(-.38,10.6);seed=.87;rand=vec2(.83,.7);}
  vec2 rel = root - o.xz;
  float vv = dot(v.xz, v.xz), proj = dot(rel, v.xz) / max(vv, .0000001);
  float boundR = 21.0 * .82;
  float ds = boundR * boundR - dot(rel - proj * v.xz, rel - proj * v.xz);
  if (ds < 0.)
    return;
  float reach = sqrt(ds / max(vv, .0000001));
  float start = max(0., proj - reach), end = min(t, proj + reach);
  if (start > end || start > 295.0)
    return;

  float stand = .75 * n(root * .031 + 8.) + .25 * hash(id + 76.);
  float h = 2.1 + 8.5 * seed;
  float prob = (.086 + .55 * band(.33, .68, stand)) * band(1.6, 5., wash(root));
  if (!veteran && hash(id + 57.) >= prob) return;
  if(!veteran && root.x>15. && root.x<32. && root.y>-35. && root.y<1.)return;
  float age=hash(id+47.);
  bool scrub=!veteran && (age<.4 || seed<.32);
  if(scrub) h*=.39+.33*age;
  if(!veteran)h*=.69+.53*age;
  if(!veteran && root.y<5. && root.y>-80. && root.x>12. && root.x<34.)h*=.59;

  float base = height(root);
  if(base>13. && abs(height(root+vec2(1.,.5))-base)>.37)return;
  float low = o.y + v.y * start, high = o.y + v.y * end;
  if (min(low, high) < base + h * 1.46 && max(low, high) > base - .50) {
    vec3 origin = vec3(root.x, base, root.y);
    // Iconic wide, flat-topped umbrella acacia spread
    float w = 21.0 * (veteran?.36:.32) * (.34 + .73 * sqrt(seed))*(scrub?.72:1.);
    vec3 bark = vec3(.193, .133, .088);
    vec3 leaf = mix(vec3(.077,.114,.026),vec3(.309,.34,.088), stand);

    vec2 bend = (rand - .5) * .29;
    float r = h * (veteran?.039:.033);
    vec3 baseP = origin - vec3(0., .55, 0.);
    vec3 join = origin + vec3(bend.x*h,h*(scrub?.095:.14+.23*rand.y),bend.y*h);
    vec3 knee=mix(baseP,join,.54)+vec3(-.67,0.,.12)*r;
    limb(o,v,baseP,knee+vec3(0,r*.32,0),r*1.54,r*.86,bark,t,norm,pigment,matId,occl);
    limb(o, v, knee-vec3(0,r*.22,0), join+vec3(0,r*.48,0), r * .9, r * .66, bark, t, norm, pigment, matId, occl);
    vec3 leader = join + vec3(-bend.x * h * .95, h * .33, bend.y * h * .30);
    limb(o, v, join-vec3(0,r*.28,0), leader, r * .70, r * .14, bark, t, norm, pigment, matId, occl);

    int arms = start < 90. ? (scrub?5:8) : 6;
    for (int j = 0; j < 10; j++) {
      if (j >= arms)
        break;
      float z = float(j), u = (z + .4) / float(arms);
      float az = z * 2.399 + seed * 5.1 + .65 * hash(id + z);
      vec2 side = vec2(cos(az), sin(az)), perp = vec2(-side.y, side.x);
      float f = hash(id - z + 9.);
      // Flat umbrella crown table around 0.78–0.92 of tree height
      float cy=h*(.73+.165*u+.1*f+.032*side.y);
      if(!veteran)cy+=h*(age-.5)*(.29*side.x+.15*f);
      if (!veteran && age>.65 && side.x>.35 && f<.58)continue;
      if(scrub)cy*=.72+.4*f;
      if(veteran && j==4)cy*=.97;
      float arm = w * (.47 + .72 * f) * (1. - .32 * u) * (.70 + .30 * seed);
      vec3 joint = mix(join-vec3(0,r*.28,0), leader, u*u);
      vec3 elbow =
          joint + vec3(side.x * arm * .49+perp.x*(f-.5), (cy - joint.y + base) * (.24+.48*f), side.y * arm * .49+perp.y*(f-.5));
      vec3 tip = origin + vec3(side.x * arm, cy, side.y * arm);
      if (start < 296.) {
        vec3 crook=mix(joint,elbow,.48);
        crook.xz+=.72*perp*(f-.5)-side*.18;
        crook.y+=.33*(f-.32);
        limb(o,v,joint,mix(joint,crook,1.09),r*(.71-.43*u),r*.35,bark,t,norm,pigment,matId,occl);
        limb(o,v,mix(crook,elbow,-.09),mix(crook,elbow,1.09),r*.37,r*.21,bark,t,norm,pigment,matId,occl);
        limb(o, v, mix(elbow,tip,-.045), tip, r * .26, .018, bark, t, norm, pigment, matId, occl);
      }
      int sprays = start < 80. ? 4 : 2;
      for (int k = 0; k < 4; k++) {
        if (k >= sprays)
          break;
        float K = float(k);
        vec3 endP = mix(elbow, tip, .62 + .13 * K);
        endP.xz += perp * (K - 1.5) * arm * .24;
        endP.y += h * .116 * (hash(id - z - K) - .5);
        if(start<72.){
          vec3 fork=mix(elbow,endP,.51+.21*hash(id+z+K));
          fork.xz+=side*(.62*K-.9)*.42;
          fork.y-=.14+.28*f;
          limb(o,v,elbow,mix(elbow,fork,1.04),r*.16,r*.084,bark,t,norm,pigment,matId,occl);
          limb(o,v,mix(fork,endP,-.05),endP,r*.091,.012,bark,t,norm,pigment,matId,occl);
          vec3 spur=mix(fork,endP,.74);
          spur.xz+=perp*.49;
          limb(o,v,fork,spur,r*.059,.007,bark,t,norm,pigment,matId,occl);
        }
        // Flat horizontal pancake sprays for unmistakable Vachellia tortilis silhouette
        vec3 radii = vec3(w * (.123 + .17 * f+.06*hash(id+z+K)), h * (scrub?.16:.057) * (.75 + .38 * f), w * (.21 + .08 * seed));
        part(o, v, endP, radii, side * .22, leaf * (.66 + .60 * hash(id + z * .7 + K)), seed + K, t,
             norm, pigment, matId, occl);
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
  const float cell = 21.0;
  vec2 dir = vec2(v.x < 0. ? -1. : 1., v.z < 0. ? -1. : 1.) * max(abs(v.xz), vec2(.00001));
  vec2 id = floor(o.xz / cell), sg = sign(dir),
       next = ((id + step(vec2(0), sg)) * cell - o.xz) / dir, delta = cell / abs(dir);
  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitStand(o, v, id + vec2(k, j), t, norm, pigment, matId, occl);
  for (int j = 0; j < 68; j++) {
    float entry = min(next.x, next.y);
    if (entry >= min(t, 295.0))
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

// Golden sun-cured savanna grass tussocks swaying in the warm breeze.
void herbs(vec3 eye, vec3 ray, vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 p, vec3 normal, float dist,
           float visibility, inout vec3 color) {
  if(ray.y>.33)return;
  vec2 d=normalize(ray.xz+vec2(.000001)), side=vec2(-d.y,d.x);
  float vz=max(.001,length(ray.xz));
  bool swapAxis=abs(d.x)>abs(d.y);
  vec2 dr=swapAxis?d.yx:d, org=swapAxis?eye.zx:eye.xz;
  const float pitch=.30;
  float phase=6.2831853*fract(uTime/3.);
  float stop=min(37.,dist+.32);
  float cell=floor((org.y+dr.y*stop*vz)/pitch);
  for(int j=0;j<128;j++){
    float depth=((cell+.5)*pitch-org.y)/dr.y;
    if(depth<0.)break;
    // Reject rows high above the grass layer before visiting individual roots.
    if(eye.y+ray.y*depth/vz>14. && length(eye.xz)+depth<94.){cell-=sign(dr.y);continue;}
    vec2 line=eye.xz+d*depth;
    if(length(line)<92. && eye.y+ray.y*depth/vz>max(6.6,11.5*fb(line*.016)+2.73)){cell-=sign(dr.y);continue;}
    float column=floor((org.x+depth*dr.x)/pitch);
    for(int l=-1;l<=1;l++){
      vec2 id=vec2(column+float(l),cell);
      if(swapAxis)id=id.yx;
      vec2 jitter=vec2(hash(id+3.),hash(id.yx+vec2(12.2,16.7)));
      vec2 root=(id+.015+.97*jitter)*pitch;
      vec2 off=root-eye.xz;
      float x=-dot(off,side),t=dot(off,d)/vz;
      if(t<.01||t>dist+.12||abs(x)>.49)continue;
      float a=hash(id+23.),wet=wash(root);
      float patchiness=fb(root*vec2(.77,.41)+1.37);
      float vigour=band(.21,.72,patchiness);
      if(wet<1.24+.79*hash(id+1.71)-.48*vigour||mound(root)>.14||hash(id-17.)<.24*(1.-vigour))continue;
      float g=height(root), y=eye.y+ray.y*t-g;
      float h=min(.88,(.24+.65*a)*(.55+.73*vigour))*band(.87,2.14,wet);
      if(y<-.04||y>h*1.23)continue;
      float rootGap=length(p.xz-root);
      color*=1.-.32*(1.-band(.025,.09+.15*h,rootGap))*(1.-band(12.,26.,t))*band(0.,.2,h);
      float wave=phase-root.x*1.22+root.y*.56+n(root*.47)*3.+.42*(a-.5);
      float wind=.073+.142*sin(wave)+.053*sin(2.*wave+a);
      float rake=(n(root*1.32)-.5)*.47;
      float cured=band(.27,.68,n(root*.45+18.)+.21*a);
      vec3 gold=mix(vec3(.36,.323,.067),vec3(.9,.565,.182),cured);
      float px=1.43*t/uResolution.y;
      // Contact of the root mat is independent of moving blade tips.
      float alpha=0.;
      vec3 tuft=vec3(0.);
      for(int b=0;b<21;b++){
        vec2 k=vec2(hash(id+float(b)*vec2(11.3,7.04)),hash(id.yx+float(b)*vec2(-1.9,4.57)+3.31));
        float u=(y+.023)/max(.008,h*(.32+.76*k.y+.16*(hash(id+float(b)*4.15)-.5)));
        u=max(0.,u);
        if(u>1.)continue;
        float lean=(k.x-.5)*(1.26-.67*k.y)+.31*(a-.5)+rake;
        float basal=.082*(hash(id+float(b)*5.45)-.5)*(1.-.77*u);
        float arc=.238*sin(u*3.14)*(k.x-.5)+.115*(k.y-.5)*sin(u*(3.15+1.9*k.x));
        float gap=abs(x-basal-(.41*tanh(h*(lean*(.118+.47*u+.412*u*u)+arc+side.x*wind*u*u)/.41)));
        float head=band(.915,.996,k.y)*band(.31,.66,n(root*.69+3.))*band(.72,.89,u);
        float width=(.0037+.0056*a)*(1.-.86*u)+head*(.005+.003*sin(u*(87.+k.x*35.)+k.x))*(1.-band(.94,1.,u));
        float mask=sat(.5+(width-gap)/px)*min(1.,2.*width/px);
        vec3 straw=mix(vec3(.145,.078,.022),gold,sat(.08+.83*u+.23*k.x));
        vec3 lit=(straw+head*vec3(.21,.18,.12))*(skyAmb*.77+sunCol*mix(visibility,.8,band(.0,.28,y)*.86)*(.18+.69*k.x))*(.28+.87*u);
        tuft=mix(tuft,lit,mask);
        alpha+=mask*(1.-alpha);
      }
      color+= (tuft-color*alpha)*(1.-band(17.,37.,t))*band(-.04,.04,y);
    }
    cell-=sign(dr.y);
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

vec3 landscape(vec2 sampleAt) {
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
  vec2 uv = (2. * sampleAt - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLightMode==2?vec3(-1,.15,.14):uLightMode==3?vec3(.1,.32,-1):uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 ? vec3(.8, .17, .4) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 84.0;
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

  vec3 sunCol = uLight == 1 ? vec3(1.5, 1.46, 1.38) : vec3(2.78, 1.96, 1.14);
  vec3 skyAmb = vec3(.30,.39,.57);
  vec3 bounceCol = vec3(.22, .12, .05);

  float shade=.88;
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
    float e = max(UNIT * .00095, footprint * .89);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    float grain = fb(q / (UNIT * .026));
    float bumpScale = UNIT * .024;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .67 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .86 + .22 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float nestSkin=band(.03,.24,mound(q));
    if(nestSkin>0.){
      vec2 wall=vec2(dot(q,vec2(.81,-.58)),p.y)+.27*q;
      vec2 face=vec2(q.y-.35*q.x,p.y+.36*q.x);
      float pore=.58*fb(wall*65.+fb(wall*10.))+.42*fb(face*51.);
      float voids=band(.59,.74,fb(face*9.+wall*.22)+.35*(pore-.5));
      float clay=fb(wall*13.+p.z);
      float wear=band(.56,.76,clay)*band(.42,.62,pore);
      float resolved=1.-band(.009,.056,footprint);
      albedo=mix(albedo,vec3(.418,.136,.062)*(.72+.55*clay),nestSkin);
      albedo*=mix(1.,max(.16,.23+1.67*pore-.56*wear+.43*(clay-.5)-.56*voids),nestSkin*resolved);
      normal=normalize(normal+nestSkin*resolved*vec3(1.36*(pore-.5),.84*(clay-.52),.87*(n(face*54.)-.5)));
    }
    float vis = 1.-.78*band(.39,.665,fb(q*vec2(.012,.025)+9.))*(.41+.59*band(12.,48.,length(q-vec2(10.,31.))));
    float reach = UNIT * .009;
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
    if (vis > .01 && trees(p + normal * max(.08, e * .65), sun, 55., treeDist, treeN, treeC, tmat, tocc))
      vis *= mix(.18,.58,band(1.,16.,treeDist));

    float nd = max(dot(normal, sun), 0.);
    float shelter = max(contact(q, ground),1.-band(.2,3.9,length(q-vec2(-.38,10.6))));
    vec3 illum = skyAmb * (.45 + .55 * normal.y) * (1. - .64 * shelter) +
                 bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis;
    // Root mat and small-scale sky occlusion next to raised gravel.
    if(t<24.){
      float ao=0.;
      for(int j=0;j<5;j++){
        float az=1.25664*float(j);
        vec2 off=vec2(sin(az),cos(az))*.084;
        ao+=sat((height(q+off)-ground)*13.);
      }
      illum*=1.-.091*ao*(1.-band(12.,24.,t));
    }
    color = albedo * illum; shade=vis;


    float haze = 1. - exp(-t / HAZE-.94*band(145.,315.,t));
    vec3 fogCol = mix(vec3(.25,.34,.49),vec3(.86,.63,.44),.21);
    color = mix(color, fogCol, haze);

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
    float shadow = 1.-.63*band(.39,.665,fb(pos.xz*vec2(.012,.025)+9.));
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
    if (trees(pos + treeN * .06 + sun * .1, sun, 30., shadeT, shadeN, shadeC, smat, socc))
      shadow *= .32;

    float backLit = pow(sat(dot(v, sun)), 3.0) * (treeMat == 2 ? 1. : 0.);
    vec3 sss = treeC * vec3(1.55, 1.50, .55) * backLit * (.35 + .65 * shadow) * 1.05;
    vec3 amb = skyAmb * (.55 + .45 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .8;
    float dTerm = treeMat == 2 ? wrapDiff : diffuse;
    color = treeC * (amb + shadow * sunCol * (.10 + .90 * dTerm) * treeOccl) + sss;


    float haze = 1. - exp(-treeDist / HAZE-.94*band(145.,315.,treeDist));
    vec3 fogCol = mix(vec3(.25,.34,.49),vec3(.86,.63,.44),.21);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = treeN * .5 + .5;
    if (uDebug == 2)
      color = vec3(0., .5, treeDist / FAR);
  }

  if(uDebug==0){
    herbs(eye,v,sun,sunCol,skyAmb,eye+v*treeDist,treeN,treeDist,shade,color);
  }
  if (uDebug == 0)
    color = aces(color * 1.12);
  if(uLightMode==1)color=vec3(dot(color,vec3(.21,.72,.07)));
  return color;
}

void main(){
  vec2 pixel=gl_FragCoord.xy;
  vec3 c=landscape(pixel);
  // Additional subpixel coverage at high-contrast silhouettes.
  float coverage=band(.032,.119,max(length(dFdx(c)),length(dFdy(c))));
  if(uDebug==0 && coverage>0.){
    c=mix(c,(c+landscape(pixel+vec2(.28,-.34))+landscape(pixel-vec2(.28,-.34)))/3.,coverage);
  }
  fragColor=vec4(pow(max(c,0.),vec3(1./2.2)),1.);
}
