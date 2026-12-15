#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-29-spruce-ice-lake
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Winter boreal spruce basin surrounding a fractured black-ice lake under low golden-peach alpenglow.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;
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
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

const float UNIT = 5.0, FAR = 760.0, SLOPE = 2.7, HAZE = 480.0;
const vec3 EYE = vec3(-24., 1.43, -26.);
const vec3 LOOK = vec3(12., 3.8, 13.);
const vec3 CLOSE = vec3(-17.9, .76, -22.1);
const vec3 CLOOK = vec3(-15.8, .11, -19.95);
const vec3 REVERSE = vec3(22., 5., 23.);
const vec3 RLOOK = vec3(-6.0, 3.0, -8.0);
// Low Nordic winter alpenglow sun painting warm peach-gold across snow peaks and spruce tops.
const vec3 SUN = vec3(-.48,.235,.87);

float shore(vec2 p) {
  vec2 a = (p - vec2(4., 3.)) * vec2(.76, 1.);
  vec2 local=p-EYE.xz;
  float point=9.*exp(-sq((local.x-.1)/3.7)-sq((local.y-9.)/6.));
  return point+length(a) - 29. + 3.4 * sin(p.x * .125) + 2.4 * n(p * .19);
}
// Partly buried glacial erratics. The wind piles snow behind the broken faces.
float erratic(vec2 a, vec2 center, vec2 radius, float angle,float top){
  vec2 e=vec2(cos(angle),sin(angle));
  vec2 d=a-center;
  vec2 p=vec2(dot(d,e),dot(d,vec2(-e.y,e.x)))/radius;
  float edge=max(max(abs(p.x+.21*p.y),abs(p.y-.12*p.x)),.76*abs(p.x-p.y));
  float joint=.23*fb(a*4.3)+.047*fb(a*23.);
  edge=mix(edge,length(p),.38)+.12*abs(p.x+.7*p.y);
  edge+=.13*(fb(a*2.)-.5);
  return top+.084*p.x-.13*p.y-1.23*max(0.,edge-.66+joint)-.15*abs(p.y+.24)+.43*joint;
}
float blocks(vec2 a){
  return max(max(erratic(a,vec2(3.92,6.58),vec2(1.72,1.12),-.39,1.65),
                 erratic(a,vec2(4.96,6.04),vec2(.93,.88),1.78,1.02)),
             max(erratic(a,vec2(3.32,6.68),vec2(1.12,.8),1.46,1.75),
                 erratic(a,vec2(4.86,6.84),vec2(.81,.64),-.34,.73)));
}
float substrate(vec2 p) {
  float s = shore(p);
  float base = -.48-.45*exp(-sq((p.x+19.)/3.)-sq((p.y+21.)/3.)) + band(-2.2, 6.2, s) * (1.45 + 2.2 * fb(p * .15)) +
               band(4.5, 64., s) * (4. + 10. * fb(p * .034));
  if(s<55.){
    vec2 foot=p-EYE.xz-vec2(1.15,8.3);
    float depression=dot(foot,foot);
    base+=.125*exp(-sq((foot.x-.42)/.55)-sq(foot.y/.43))-.145*exp(-depression*9.);
    vec2 a=p-EYE.xz;
    if(length(a-vec2(5.,6.))<4.7){
      base+=(1.-band(1.9,3.,length(a-vec2(5.,6.))))*(.032*(fb(a*6.)-.5)+.097*(fb(a*vec2(.92,3.))-.5));
      base=max(base,blocks(a));
    }
    return base;
  }
  vec2 r=vec2(dot(p,vec2(.8,-.6)),dot(p,vec2(.6,.8)));
  vec2 w=r+22.*(vec2(fb(r*.028),fb(r*.019+9.))-.5);
  // An offset hanging cirque cuts the front of the high divide.
  float crest=w.x+.27*(w.y-218.);
  float spur=max(0.,min(68.-.32*abs(crest-92.),88.-1.34*abs(crest-80.))-.74*abs(w.y-218.));
  spur=max(spur, max(0.,48.-1.14*abs(crest-36.)-.88*abs(w.y-238.)));
  spur*=1.-.49*exp(-sq((crest-78.)/21.)-sq((w.y-188.)/24.));
  float teeth=abs(2.*fb(w*vec2(.043,.013))-1.);
  float peaks=band(65.,152.,s)*(12.+42.*fb(p*.012)+spur*(.81+.28*teeth)+12.*teeth);
  if(peaks>25.){
    vec2 fault=vec2(r.x+.43*r.y,r.y-.17*r.x);
    float slope=band(25.,73.,peaks);
    float rib=abs(2.*fb(fault*vec2(.064,.019)+.88*fb(r*.041))-1.);
    float incision=1.-abs(2.*n(fault*vec2(.19,.059)+rib)-1.);
    peaks+=slope*(9.*(rib-.45)-2.6*incision+1.45*(fb(fault*.51)-.5));
  }
  return base + peaks;
}
float height(vec2 p) { return max(.16, substrate(p)); }

float scour(vec2 q){
  vec2 wind=R*q;
  vec2 a=wind*vec2(.21,.48);
  a+=.8*(fb(q*.54)-.5);
  return band(.585,.685,.61*fb(a)+.22*fb(a*3.3)+.085*n(a*14.)+.085*fb(q*27.)+.26*band(-6.,1.,shore(q))-.056*band(.3,.68,fb(q*2.)));
}
vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float y = p.y;
  float s = shore(q);
  float land = band(.04, .34, y - .16);
  float drift = fb(q * vec2(.24, .095));
  float rim = band(-13., -1., s);

  // Deep translucent dark-teal boreal black ice with frost bubbles and intersecting thermal cracks
  vec3 deepIce = mix(vec3(.004, .038, .071), vec3(.037, .19, .26), rim * .45 + .12 * drift);
  vec2 a=q-EYE.xz;
  float shear=.38*(n(a*.81)-.5)+.063*(n(a*4.)-.5)+.023*(n(a*15.)-.5);
  shear+=.25*abs(a.y-6.3)-.17*abs(a.y-7.1)-.08*abs(a.y-5.1);
  float x=a.x-8., z=a.y-5.8;
  float line=z-.68*x-.32*abs(x+1.)+.43*abs(x-2.)+shear;
  float d=abs(line);
  float echo=abs(line-.042-.095*n(q*3.));
  float fork=abs(x+.24*z-.26*abs(z)+shear*.54)+max(0.,-.38-z);
  float chip=abs(z+.71*x+.36+shear*.36)+max(0.,abs(x-1.)-1.08);
  float width=.004+min(.036,px*.47);
  float cracks=(.76*exp(-d/width)+.21*exp(-d/.094)+.48*exp(-fork/width)+.4*exp(-chip/width))
               *(.53+.47*n(q*5.))*(1.-band(-3.,1.,s));
  cracks+=.27*exp(-echo/(width*.56))*band(.33,.67,fb(q*1.8));
  float splinter=abs(z+.23*x-.39*abs(x+.6)+.48*shear+.35);
  cracks+=.26*exp(-splinter/(.006+px*.38))*(1.-band(.45,2.9,abs(x+.1)));
  vec3 ice = mix(deepIce, vec3(.47, .81, .94), sat(cracks * .89));
  float slip=.011+.052*n(q*3.);
  float inner=abs(line+slip);
  float facet=band(.28,.74,n(q*vec2(54.,21.)));
  ice+=vec3(.38,.74,.83)*(exp(-inner/width)*(.23+.58*facet)
      +.34*band(-slip-width,-slip,line)*(1.-band(0.,width,line))*facet);
  float dust = scour(q);
  // Bubble rafts in successive freeze layers.
  float raft=band(.51,.65,fb(q*2.2)+.24*exp(-d/.23)+.14*(fb(q*9.)-.5));
  for(int i=0;i<3;i++){
    float scale=11.+12.*float(i);
    // Each freeze layer traps air in separate, oblique patches.
    vec2 layer=i==0?R*q:(i==1?transpose(R)*q:q);
    vec2 cell=(layer+.026*vec2(n(q*6.),n(q*4.+.3)))*scale+float(i)*16.;
    vec2 id=floor(cell);
    float r=length((fract(cell)-.24-.52*hash2(id))*vec2(.96,1.17));
    float radius=.023+.19*sq(hash(id-13.));
    float aa=max(.014,px*scale*.64);
    float disk=(1.-band(radius-aa,radius+aa,r))*(.46+.54*band(.0,radius,r));
    ice+=vec3(.21,.36,.40)*disk*min(1.,radius/aa)*raft;
  }
  float aeolian=fb((R*q)*vec2(6.,35.)+1.6*fb(q*4.));
  float rime=band(.27,.75,aeolian*.59+.41*n(q*102.));
  ice = mix(ice, vec3(.69, .81, .91)*(.77+.35*rime), dust * .93);

  // Wind-sculpted alpine snow with exposed dark granite on steep distant mountain faces
  vec3 snow = mix(vec3(.72, .80, .88), vec3(.94, .96, .98), drift);
  float ledge=fb(vec2(q.x-q.y*.4,y+.31*q.x+.16*q.y)*vec2(.17,.66));
  float rockFace=(1.-band(.43,.74,N.y+.42*(ledge-.5)+.11*N.x))*band(18.,46.,y);
  vec3 granite = mix(vec3(.042,.054,.069),vec3(.22,.191,.17),ledge);
  vec3 landCol = mix(snow, granite, rockFace * .90);
  if(length(a-vec2(5.,6.))<4.7 && blocks(a)>=y-.002){
    vec2 joint=vec2(a.x+.53*a.y,y+.38*a.x);
    float crust=fb(joint*29.)+.35*n(joint*155.);
    float keep=band(.48,.77,N.y+.21*(crust-.68)+.26*(fb(joint*4.)-.5));
    float split=abs(fract(joint.y*4.1+.32*fb(joint*7.))-.5);
    crust*=.48+.52*band(.0,.088,split);
    landCol=mix(vec3(.076,.077,.083)*(.31+1.12*crust)+.068*band(.87,1.,crust),snow,keep);
  }
  return mix(ice, landCol, land);
}

float phase(){return fract(uTime/3.);}
float veil(vec2 q){
  return .64*fb(q*.68)+.24*fb(q*2.4+3.)+.12*n(q*8.5);
}
float cloudField(vec2 q){
  float a=phase(), b=fract(a+.5);
  vec2 speed=vec2(.44,.073);
  return mix(veil(q-speed*(a-.5)),veil(q-speed*(b-.5)),.5+.5*cos(6.2831853*a));
}
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  // Crisp sub-arctic cobalt zenith into rose-peach winter alpenglow horizon
  vec3 zenith = vec3(.029, .116, .24);
  vec3 horizon = vec3(2.06, 1.03, .48);
  vec3 c = mix(horizon, zenith, band(.039,.479,y));
  c += vec3(.72, .38, .18) * pow(s, 4.5) * (1. - .55 * sat(y));

  vec2 q = v.xz / (y + .065);
  q = R * q * vec2(.72, 1.40) + vec2(58., 1.);
  q*=vec2(1.84,1.98);
  q.y+=.65*fb(q*.69);
  float cloud=cloudField(q);
  float cLit=cloudField(q+.105*sun.xz);
  float vapor = band(.405, .635, cloud) * band(.01, .16, y);
  float lit = sat(.36 + 2.6 * (cloud - cLit) + .45 * pow(s, 2.));
  vec3 cShadow = vec3(.118, .21, .34);
  vec3 cSun = vec3(1.72, .91, .43);
  c = mix(c, mix(cShadow, cSun, lit), vapor * (.27+.64*band(-.1,.68,v.x-.38*v.z)));
  c += vec3(.65, .38, .18) * pow(s, 24.) + vec3(2.8, 2.1, 1.45) * band(.9996, .99995, s);
  return c;
}

// Snow-laden boreal spruce bough sprays: deep evergreen underside, heavy snow pillows on upper boughs.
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
  float stride = max(.009, (mid + halfSpan - nearT) / 11.);
  for (int j = 0; j < 12; j++) {
    if (at >= farT)
      break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = pos.xz * 1.35 + pos.y * vec2(.45, -.68);
    float clump = .60 * n(field * 1.8 + seed * 13.) + .40 * n((pos.xy + pos.z * .4) * 5.0 + seed);
    float micro = (1. - band(29., 85., at)) * (.56*n(field * 27.2)+.44*n((pos.xy+pos.z*.28)*vec2(118.,43.)) - .5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = .5 + .5 * cos(az * 7. + seed * 7. + 1.8 * radial.y);
    float droop = radial.y + .28 * rH * rH - .10;
    float fill = 1. - rH * rH * (1.+.46*max(0.,-radial.y)) - 1.9 * droop * droop - .44 * (1. - fan) * rH;
    if (fill > .12 + (clump - .44) * 1.45 + micro * 1.31) {
      found = true;
      leaves = clump + .52 * micro;
      break;
    }
    at += stride;
  }
  if (!found)
    return;

  vec3 g = radial / radii;
  g.y -= dot(lean, g.xz);
  vec3 gN = normalize(g);
  vec2 f = pos.xz + pos.y * vec2(.47, -.73);
  norm = normalize(gN + 2.1 * vec3(n(f * 5.1 + 8.) - .5, n(pos.xy * 5.2) - .45, n(f * 4.7 + 19.) - .5));
  float outer = sat(.55 * length(radial) + .45 * (radial.y * .5 + .5));
  vec3 needleCol = albedo * (.50 + .82 * sat(leaves) + .24 * n(pos.xy * 11.5 + pos.z * 2.1));
  // Realistic snow mantle resting specifically on upward-facing outer bough pads
  float snowCap = band(.045, .57, .72 * gN.y + .28 * norm.y + .28 * (leaves - .46)) * band(.16, .60, outer)*(.34+.65*band(.22,.7,n(center.xz*.21+vec2(4.,9.))));
  vec3 snowCol = vec3(.86, .90, .95) * (.82 + .20 * leaves);
  pigment = mix(needleCol, snowCol, snowCap);
  occl = sat(.26 + .74 * outer);
  matId = snowCap > .5 ? 3 : 2;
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
  vec2 rings = vec2(angle * 18., pos.y * .45);
  float furrow = band(.38, .65, .62 * n(rings) + .38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(.08, 0)) - n(rings - vec2(.08, 0))) * 4.0);
  pigment = bark * (.34 + .78 * furrow + .22 * n(pos.xy * 4. + pos.z));
  occl = .52 + .48 * furrow;
  matId = 1;
  t = at;
}

float corridor(vec2 root){
  float east=dot(root,vec2(.8,-.6)), north=dot(root,vec2(.6,.8));
  float run=abs(east-12.-.17*north-8.*sin(north*.077));
  return band(8.,25.,north)*(1.-band(3.,12.,run));
}
float contact(vec2 q, float y) {
  float sd=length(q-EYE.xz-vec2(1.15,8.3));
  if(sd<1.65)return .99*exp(-sd*1.55);
  vec2 id = floor(q / 5.3);
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .065 + .87 * rand) * 5.3;
  float gap=corridor(root);
  float stand = (.68*n(root * .048 + 8.)+.32*n(root*.116))*(1.-gap*.95);
  float age=band(.27,.71,n(root*.071+15.)*.7+.3*seed);
  float h = (2.6 + (5.+10.*stand) * seed)*(.74+.45*n(root*.064))*(1.-.44*gap);
  h*=.53+.53*age;
  float glade = band(3., 7., length(root - EYE.xz))*band(4.,9.,length(root-REVERSE.xz));
  float prob = band(1.4, 5.4, shore(root)) * (.09 + 1.05 * band(.28, .51, stand)) * glade*(1.-.95*gap);
  if (hash(id + 57.) >= prob*(1.-band(22.,45.,y)))
    return 0.;
  float reach = min(2.55, h * .235);
  float d = length(q - root);
  return (1. - band(.12 * reach, reach, d)) * (.77 + .23 * n(q * 1.5));
}

void visitStand(vec3 o, vec3 v, vec2 id, inout float t, inout vec3 norm, inout vec3 pigment,
                inout int matId, inout float occl) {
  vec2 rand = hash2(id + 13.);
  float seed = hash(id + 31.);
  vec2 root = (id + .065 + .87 * rand) * 5.3;
  bool sap=all(equal(id,vec2(-5,-4)));
  if(sap)root=EYE.xz+vec2(1.15,8.3);
  vec2 rel = root - o.xz;
  float vv = dot(v.xz, v.xz), proj = dot(rel, v.xz) / max(vv, .0000001);
  float boundR = 4.32;
  float ds = boundR * boundR - dot(rel - proj * v.xz, rel - proj * v.xz);
  if (ds < 0.)
    return;
  float reach = sqrt(ds / max(vv, .0000001));
  float start = max(0., proj - reach), end = min(t, proj + reach);
  if (start > end || start > 225.0)
    return;

  float gap=corridor(root);
  float stand = (.68*n(root * .048 + 8.)+.32*n(root*.116))*(1.-gap*.95);
  float age=band(.27,.71,n(root*.071+15.)*.7+.3*seed);
  float h = (2.6 + (5.+10.*stand) * seed)*(.74+.45*n(root*.064))*(1.-.44*gap);
  h*=.53+.53*age;
  float glade = band(3., 7., length(root - EYE.xz))*band(4.,9.,length(root-REVERSE.xz));
  float prob = band(1.4, 5.4, shore(root)) * (.09 + 1.05 * band(.28, .51, stand)) * glade*(1.-.95*gap);
  if (hash(id + 57.) >= prob && !sap)
    return;

  if(sap)h=9.7;else h*=.94;
  float base = height(root);
  if(!sap && hash(id+57.)>=prob*(1.-band(22.,45.,base)))return;
  float low = o.y + v.y * start, high = o.y + v.y * end;
  if (min(low, high) < base + h * 1.13 && max(low, high) > base - .48) {
    vec3 origin = vec3(root.x, base, root.y);
    float w = sap?2.05:min(2.10,h*(.13+.12*rand.x))*(.92+.24*age);
    vec3 bark = vec3(.10, .068, .048);
    vec3 leaf = mix(vec3(.022, .054, .051), vec3(.035, .084, .071), stand);
    float exposure=band(5.,28.,base)*(.22+.78*n(root*.085));
    vec3 tip=origin+vec3((seed-.5)*.4+h*.073*exposure,h,(rand.y-.5)*.72);
    limb(o, v, origin - vec3(0, .45, 0), tip, min(h*.017,.08 + .17 * seed), .016, bark, t, norm, pigment, matId,
         occl);

    float crown=sap?.083:.048+.41*rand.y*age*stand;
    float loss=band(.38,.83,n(root*.104+11.));
    float whorls=sap?74.:floor(38.+29.*age+17.*rand.y);
    float at=clamp(proj,0.,t);
    float z=(o.y+v.y*at-base)/h;
    float radius=w*max(.1,1.25-z);
    if(length(rel-at*v.xz)>radius*1.46+.42)return;
    for(int j=0;j<74;j++){
      float b=hash(id+float(j));
      if(float(j)>=whorls)break;
      float u=(float(j)+b)/whorls;
      if(!sap && hash(vec2(floor(u*13.),seed+15.))<.21*loss) continue;
      if(!sap && hash(vec2(floor(u*9.),seed))<.35*exposure)continue;
      float by=mix(crown,1.,u);
      float len=w*(1.-.96*u)*(.52+.67*b);
      if(abs(z-by)*h>len*(1.+abs(v.y)*2.)+.38)continue;
      float ang=float(j)*(2.18+.42*rand.x)+seed*6.28+b*1.56;
      vec2 side=vec2(cos(ang),sin(ang));
      if(sap){
        float loading=band(.25,.76,n(vec2(u*6.,ang*.03)));
        len*=.86+.23*loading+.12*side.x;
      }
      if(!sap)len*=mix(1.,.48+.44*side.x,exposure)*(1.-.26*rand.y);
      vec3 joint=mix(origin,tip,by);
      vec3 endP=joint+vec3(side.x*len,-len*(.07+.32*b+.29*loss-.24*u),side.y*len);
      if(sap||length(root-REVERSE.xz)<21.||length(root-EYE.xz)<19.){
        vec3 mid=mix(joint,endP,.55)-vec3(0,.114*len,0);
        limb(o,v,joint,mid,.023*(1.-u)+.005,.012,bark,t,norm,pigment,matId,occl);
        limb(o,v,mid,endP,.012,.004,bark,t,norm,pigment,matId,occl);
        vec2 across=vec2(-side.y,side.x);
        for(int m=0;m<19;m++){
          float a=(float(m)+.55*hash(vec2(j,m+71)))/19., r=hash(id+vec2(j,m));
          float spread=(.06+.255*len)*(1.-a)*((m%2==0)?1.:-1.);
          float f=.09+.9*a;
          vec3 twig=f<.55?mix(joint,mid,f/.55):mix(mid,endP,(f-.55)/.45);
          vec3 attach=twig;
          twig.xz+=across*spread*(.45+.32*r);
          twig.y+=.12*(r-.5);
          if(sap)limb(o,v,attach,twig,.008,.003,bark,t,norm,pigment,matId,occl);
          float size=(.023+.132*len)*(1.-.56*a)*(.54+.79*r);
          part(o,v,twig,vec3(size,.57*size+.014,size),side*.22,leaf,r,t,norm,pigment,matId,occl);
          vec3 elbow=twig;
          twig.xz+=across*spread*.46+side*size*.74;
          twig.y-=size*(.32+.48*r);
          if(sap){
            limb(o,v,elbow,twig,.004,.002,bark,t,norm,pigment,matId,occl);
            for(int k=0;k<4;k++){
              float g=hash(vec2(j*17+m,k));
              vec2 fan=side*(g-.43)+across*((k%2==0)?1.:-1.)*.62;
              vec3 sprig=twig+size*vec3(fan.x*.69,.13-.93*g,fan.y*.69);
              limb(o,v,twig,sprig,.0025,.001,leaf,t,norm,pigment,matId,occl);
              part(o,v,sprig,vec3(.19,.41+g*.44,.19)*size,-fan*.84,leaf,g+11.,t,norm,pigment,matId,occl);
            }
          }
          part(o,v,twig,vec3(size*.39,size*(.45+.74*r),size*.39),-side*(.15+.61*r),leaf,r+4.,t,norm,pigment,matId,occl);
        }
        continue;
      }
      for(int k=0;k<3;k++){
        float f=.21+.37*float(k);
        vec3 spray=mix(joint,endP,f);
        float size=len*(.395-.16*f)+.053;
        part(o,v,spray,vec3(size,.64*size+.06,size),side*.42,leaf,
           seed+u+f,t,norm,pigment,matId,occl);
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
  const float cell = 5.3;
  vec2 dir = vec2(v.x < 0. ? -1. : 1., v.z < 0. ? -1. : 1.) * max(abs(v.xz), vec2(.00001));
  vec2 id = floor(o.xz / cell), sg = sign(dir),
       next = ((id + step(vec2(0), sg)) * cell - o.xz) / dir, delta = cell / abs(dir);
  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      visitStand(o, v, id + vec2(k, j), t, norm, pigment, matId, occl);
  for (int j = 0; j < 72; j++) {
    float entry = min(next.x, next.y);
    if (entry >= min(t, 225.0))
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

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}


uniform int uCamMode,uLightMode;
// Sparse falling crystals on world-aligned depth slices, periodic in the direction of travel.
float flurry(vec3 o,vec3 v,float stop,float pixel){
  vec2 axis=vec2(.6,.8),side=vec2(.8,-.6);
  float dz=dot(axis,v.xz), z=dot(o.xz-EYE.xz,axis);
  if(abs(dz)<.01)return 0.;
  float cover=0.;
  for(int i=0;i<18;i++){
    float k=float(i), plane=2.2+k*(.64+.079*k);
    float t=(plane-z)/dz;
    if(t<.2||t>stop)continue;
    vec3 p=o+t*v;
    float ph=phase(), a=6.2831853*ph;
    float span=1.56+1.53*hash(vec2(k,3.));
    vec2 q=vec2(dot(p.xz,side),p.y)/span;
    float wind=.43+.13*sin(k*.72);
    q.x+=wind*q.y-.084*sin(a+k*.37+q.y*.53)-.034*sin(2.*a+.78*k);
    q.y+=ph;
    vec2 id=floor(q);
    vec2 seed=vec2(id.x,k+92.);
    vec2 d=(fract(q)-.18-.64*hash2(seed))*span;
    d.x-=wind*d.y;
    float radius=.003+.011*sq(hash(seed+51.));
    float w=max(radius,t*pixel*.94);
    cover+=exp(-dot(d,d*vec2(1.,.63))/(w*w))*min(1.,radius/w)*(.43+.57*hash(seed+11.))*band(0.,.38,stop-t);
  }
  return sat(cover);
}
vec3 sampleBasin(vec2 coord) {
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
  vec2 uv = (2. * coord - uResolution) / uResolution.y;
  vec3 v = normalize(f + (uCamMode==1?.26:.50) * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 ? vec3(.8, .17, .4) : SUN);

  if(uLightMode==2)sun=normalize(vec3(.96,.11,-.15));
  if(uLightMode==3)sun=normalize(vec3(.18,.21,.94));
  vec3 rayStart=eye,rayDir=v;float stop=FAR;
  vec3 under=vec3(0);
  float fres=0.;
  for(int ray=0;ray<2;ray++){
  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 165.0;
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

  vec3 sunCol = uLight == 1 ? vec3(1.5, 1.48, 1.44) : vec3(5.2, 2.18, .87);
  vec3 skyAmb = vec3(.154, .286, .452);
  vec3 bounceCol = vec3(.14, .18, .26);

  vec3 color = hit?vec3(0.):sky(v, sun);
  if (hit) {
    for (int i = 0; i < 12; i++) {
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
    float footprint = max(.0001, (uCamMode==1?.52:1.)*t / uResolution.y);
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);
    float well = contact(q, ground);
    if(length(q-EYE.xz-vec2(5.,6.))<4.2){
      for(int j=0;j<6;j++){
        vec2 dir=vec2(cos(float(j)*2.4),sin(float(j)*2.4));
        well+=.071*band(.03,.31,height(q+dir*.34)-ground);
      }
    }

    albedo = mix(albedo, vec3(.10, .12, .11), band(.72, .96, well) * .72);

    float grain = fb(q / (UNIT * .026));
    float bumpScale = UNIT * .024;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .22 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .86 + .23 * grain;
    if(ground>.17){
      float crust=fb(q*vec2(3.,8.)+3.*fb(q*.83));
      normal=normalize(normal+vec3(.16*(crust-.5),0.,.23*(grain-.5))*(1.-band(.03,.22,footprint)));
    }

    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 72; i++) {
      vec3 a = p + sun * reach;
      if(a.y>ceiling||reach>450.)break;
      float g = a.y - height(a.xz)+.004;
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach=reach*1.105+.065;
    }
    float treeDist, tocc;
    vec3 treeN, treeC;
    int tmat;
    float ridgeVisibility=vis;
    if (vis > .01 && trees(p + normal * max(.08, e * .65), sun, 44., treeDist, treeN, treeC, tmat, tocc))
      vis *= .18;

    if(t<16. && ground>.18 && ray==0){
      float shade=0.;
      for(int j=0;j<9;j++){
        float phi=float(j)*2.4;
        vec3 dir=normalize(sun+.007*sqrt(float(j))*vec3(sin(phi),cos(phi),0.));
        if(trees(p+normal*.024,dir,17.,treeDist,treeN,treeC,tmat,tocc))shade+=1./9.;
      }
      vis=mix(ridgeVisibility*(1.-.84*shade),vis,band(9.,16.,t));
    }
    float nd = max(dot(normal, sun), 0.);
    vec3 illum = skyAmb * (.48 + .52 * normal.y) * (1. - .64 * well) +
                 bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis*(1.-well);
    color = albedo * illum;

    // Subtle crystalline snow sparkle on sunlit snowbanks
    float snowMask = band(.05, .35, substrate(q) - .16);
    vec3 halfV = normalize(sun - v);
    float glint = pow(max(dot(normal, halfV), 0.), 48.) * band(.84, .98, n(q * 18. + v.xz * 6.)) *
                  vis * snowMask * .65;
    color += sunCol * glint;

    if(ray==0 && substrate(q)<.164){
      float dust=scour(q);
      fres=(.032+.64*pow(1.-abs(v.y),4.8))*(1.-dust);
    }
    float haze = 1. - exp(-t / HAZE*(1.-.15*band(28.,86.,ground)));
    float lakeMist = (1. - exp(-t / 89.)) * exp(-max(0., ground - .5) * .24) * .33;
    vec3 fogCol = mix(vec3(.23, .386, .59), vec3(1.15,.63,.43), .12);
    color = mix(color, fogCol, sat(haze + lakeMist));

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
    if(ray==0)stop=treeDist;
    fres=ray==0?0.:fres;
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .30) / 1.30);
    float shadow = .45+.55*band(1.8,14.,pos.y);
    for (int j = 1; j <= 27; j++) {
      float reach = float(j * j) * .59;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = .115;
        break;
      }
    }
    float shadeT, socc;
    vec3 shadeN, shadeC;
    int smat;
    if (treeDist>58.)shadow*=.34+.5*treeOccl;
    else if (trees(pos + treeN * .06 + sun * .1, sun, 26., shadeT, shadeN, shadeC, smat, socc))
      shadow *= .14;

    vec3 amb = skyAmb * (.73 + .27 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .7;
    float dTerm = treeMat == 2 ? wrapDiff : diffuse;
    color = treeC * (amb + shadow * sunCol * (.10 + .90 * dTerm) * treeOccl);

    float haze = 1. - exp(-treeDist / (HAZE*1.16));
    vec3 fogCol = mix(vec3(.23, .386, .59), vec3(1.15,.63,.43), .12);
    color = mix(color, fogCol, haze);

    if (uDebug == 1)
      color = treeN * .5 + .5;
    if (uDebug == 2)
      color = vec3(0., .5, treeDist / FAR);
  }

  if(ray==0)stop=min(stop,t);
  if(ray==1)under=mix(under,color*.68,fres);
  else under=color;
  if(ray==1||fres<.005||uDebug!=0) break;
  eye+=t*v;
  eye.y=.17;
  v=reflect(v,normalize(vec3(.006*(n(eye.xz*.9)-.5),1.,.005*(n(eye.xz*1.4)-.5))));
  }
  vec3 color=under;
  if (uDebug == 0)
    color = aces(mix(color,vec3(1.82,1.69,1.55),flurry(rayStart,rayDir,stop,(uCamMode==1?.52:1.)/uResolution.y)*.84)*1.12);
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  return max(color,0.);
}
void main(){
  // Fixed subpixel quadrature keeps the fine crown silhouettes stable.
  vec2 p=gl_FragCoord.xy;
  vec2 h=vec2(.24,-.21);
  vec3 c=uDebug!=0?sampleBasin(p):.5*(sampleBasin(p+h)+sampleBasin(p-h));
  fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
