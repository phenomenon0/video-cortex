#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-21-chalk-coombes
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Spring English chalk downs: convergent dry coombes, weathered chalk scree scars,
// grazing lynchet terraces, cloud-dappled turf, and wildflower-strewn hollows.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform float uTime;
uniform int uCamMode, uLightMode;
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

const float UNIT = 7.0, FAR = 1550.0, SLOPE = 2.8, HAZE = 715.0;
const vec3 EYE = vec3(-50., 1.085, -60.);
const vec3 LOOK = vec3(29., 17., 88.);
const vec3 CLOSE = vec3(-50., .78, -60.);
const vec3 CLOOK = vec3(-48.7, 1.04, -57.);
const vec3 REVERSE = vec3(-64.0, 13.0, 84.0);
const vec3 RLOOK = vec3(0.0, 3.0, 0.0);
// Crisp low-mid spring morning sun raking across the chalk coombe flanks.
const vec3 SUN = vec3(-.82,.405,.32);

float axis(float z){return 24.*sin(z*.016)+5.*sin(.043*z+.6)+.36*max(z-100.,0.);}
float hollow(vec2 p){return abs(p.x-axis(p.y));}
float hill(vec2 p,vec2 c,vec2 r){vec2 d=(p-c)/r;return exp(-dot(d,d));}
float pathDist(vec2 q){
 return abs(q.x-axis(q.y)-7.-3.2*sin(q.y*.068)-1.6*sin(.121*q.y+1.)-1.67*fb(q*.169)-.34*fb(q*.5));
}
float wound(vec2 p){
 if(p.x<0.||p.y< -35.||p.y>138.)return 0.;
 vec2 q=p-vec2(48.,44.);
 q.x+=.16*q.y+1.8*(fb3(p*.17)-.5);
 float scarp=hill(q,vec2(1,6),vec2(4.1,16));
 float slip=hill(q,vec2(-5,-9),vec2(6,5));
 float spur=hill(q,vec2(-6,21),vec2(3,11));
 return (scarp+.64*slip+.82*spur+.57*hill(q,vec2(5.,-5.),vec2(2.,5.)))*
  (1.-.74*hill(q,vec2(1.,10.),vec2(5.,3.)))*(.63+.72*fb3(p*.18));
}
// Thorn scrub above the grazed floor, in broken stands on the margins.
float scrub(vec2 p){
 if(p.y< -39.)return 0.;
 float d=hollow(p);
 float habitat=band(13.,23.,d)*(1.-band(44.,68.,d))*(1.-band(.035,.24,wound(p)))*band(-39.,-12.,p.y);
 if(habitat<.01)return 0.;
 float bank=hill(p,vec2(38,12),vec2(29,36));
 float group=fb3(R*p*.041+1.6)+.19*(n(p*.173)-.5)-.155*bank;
 if(group<.49)return 0.;
 // Interlocking crowns on the edges of ungrazed ground.
 vec2 b=p+1.74*vec2(n(p*.52),n(p*.34+1.));
 vec2 cell=floor(b*.55);
 float h=0.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
    vec2 id=cell+vec2(i,j);
    vec2 r=hash2(id);
    vec2 u=b*.55-id-.15-.7*r;
    float radius=.32+.59*hash(id+22.);
    float cap=sat(1.-dot(u,u)/(radius*radius));
    h=max(h,sqrt(cap)*(.29+1.43*r.x));
 }
 float under=band(.49,.62,group)*(.46+.55*n(p*.76));
 return habitat*(under+band(.516,.68,group)*h)*(.38+.88*fb3(b*1.08)+.31*n(p*4.));
}
float height(vec2 p){
 float z=p.y, d=hollow(p);
 float bed=12.-10.*smoothstep(-70.,180.,z)+4.*n(p*.017);
 float neck=1.-.72*hill(p,vec2(-45,100),vec2(55,32));
 float flank=(26.+10.*n(p*.009))*neck*(1.-exp(-sq(d/64.)));
 float brow=22.*hill(p,vec2(72,74),vec2(44,72))+8.*hill(p,vec2(53,38),vec2(21,35));
 float h=bed+flank+brow+29.*hill(p,vec2(-52,-58),vec2(23,31));
 h+=smoothstep(180.,380.,z)*(26.*fb3(p*.005)+7.*sin(z*.021)+32.*hill(p,vec2(-180,430),vec2(195,84)));
  h-=17.*hill(p,vec2(-20.,169.),vec2(110.,68.)); // Shallow abandoned grazing ledges on the gentler east shoulder.
 float tread=hill(p,vec2(77.,-3.),vec2(29.,28.))*band(13.,31.,d);
 h+=tread*.19*sin(h*1.49+1.7*fb3(p*.048));
 float cut=wound(p);
 float rubble=cut==0.?0.:fb3(vec2(p.x-.35*p.y,p.y*.47)*1.48);
 h-=1.1*hill(p,vec2(-47.,-57.),vec2(3.4,2.7));
 return h+scrub(p)-cut*(4.5+1.38*(rubble-.5)+1.63*ridge(p*vec2(.23,.29)))-.038*(1.-band(80.,126.,p.y))*(1.-band(.23,1.,pathDist(p)))+1.45*fb3(p*.064)+.115*n(p*.71);
}
// Soft drifting spring cumulus cloud shadows cast across the rolling downs.
float cloudShadow(vec2 q, vec3 sun) {
  vec2 cp = (q-vec2(2.7,.83)*sin(6.2831853*fract(uTime/3.)-.006*q.x)) * .0038 + sun.xz * .22 + vec2(1.4, -0.8);
  float c = .65 * fb3(cp) + .35 * n(cp * 2.4 + 4.1);
  return mix(1.0, .24, band(.435, .63, c) * band(28., 140., length(q - EYE.xz)));
}

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float h = hollow(q);
  float meadow = fb(q * .12);
  float patchN = fb3(q * .032 + 5.7);
  float shelter = 1. - band(6., 38., h);

  // Rich English downland turf: deep emerald sheltered hollows to sunlit lime-olive crests
  vec3 deepTurf = vec3(.042, .112, .022);
  vec3 lushTurf = vec3(.137,.238,.049);
  vec3 warmCrest = vec3(.253,.291,.081);
  vec3 grass = mix(deepTurf, lushTurf, sat(.35 + .65 * meadow));
  grass = mix(grass, warmCrest, band(.41, .79, patchN+.12*N.x) * (1. - .6 * shelter));
  // Drought on sunny banks, damp soil and deep loam below.
  float bank=band(5.,30.,h)*band(-.15,.64,-N.x);
  float dry=band(.39,.72,patchN*.43+.29*meadow+.28*bank+.19*(1.-N.y));
  grass=mix(grass,vec3(.385,.32,.088),.48*dry);
  float grazing=fb3(q*vec2(.19,.41)+.86*meadow);
  grass*=.76+.5*grazing;
  grass *= .82 + .26 * n(q * .085) + .16 * n(R * q * vec2(.85, 3.2));

  // Worn sheep/footpath chalk ribbons & exposed creamy-white chalk scree scars on steep flanks
  // A steep shrub edge is not exposed bedrock.
  float steep = band(.16, .295, 1. - N.y)*band(.002,.12,wound(q));
  float chalkNoise = fb(q * .22 + vec2(0., p.y * .15));
  float scar = band(.34,.62,wound(q)*.61+.36*steep+.49*(chalkNoise-.55)+.13*(ridge(q*.79)-.5))*(.21+.79*band(.03,.155,1.-N.y));
  float edge=pathDist(q);
  float scuff=fb3(vec2(q.x*1.45,q.y*.7));
  grass=mix(grass,vec3(.28,.249,.106),(.24+.49*scuff)*(1.-band(.18,1.12,edge))*(1.-band(68.,124.,q.y)));
  float wear=(1.-band(80.,150.,q.y))*(.31+.82*fb(q*.31)) * (1.-band(.053,.22+.21*scuff+px,edge+.36*(chalkNoise-.5)+.29*(scuff-.5)));
  float apron=hill(q,vec2(35.,33.),vec2(9.,13.))*band(.36,.71,fb3(q*.63));
  float scree = steep * band(.55, .82, ridge(q * .68)) * .45;
  vec3 chalk = mix(vec3(.58, .55, .44), vec3(.84, .81, .70), fb(q * 1.4));
  vec3 chalkSoil = mix(vec3(.28, .225, .16), chalk, band(.25, .65, chalkNoise));
  grass = mix(grass, chalkSoil, sat(scar + .63*apron + scree*.44+wear*.62));

  // Flint seams and fractured faces along the tilted chalk beds.
  float layer=p.y+.14*q.y+.39*n(q*.95);
  float joint=band(.75,.99,n(vec2(layer*1.3,q.y*.29)));
  grass*=1.-scar*.42*joint;
  float canopy=scrub(q);
 grass*=1.+(1.-band(.19,.7,px))*(.24+.56*scar)*(fb3(vec2(q.x+p.y,q.y-p.y)*2.)-.5);
 vec3 twig=mix(vec3(.049,.095,.026),vec3(.103,.182,.047),band(.12,3.8,canopy)*(.4+.87*fb(q*2.)));
 vec2 leafUV=vec2(q.x+p.y*.39,q.y+p.y);
 float tips=fb3(leafUV*2.8);
 twig=mix(twig,vec3(.23,.32,.076),.18*band(.48,.77,tips)*band(.2,1.3,canopy));
 twig*=.62+1.01*tips;
 twig+=vec3(.34,.32,.24)*(1.-.88*band(.055,.23,px))*band(.56,.8,n(q*.37))*band(.5,.77,fb3(leafUV*2.9));
 grass*=.61+.39*band(0.,.22,abs(canopy-.22));
 return mix(grass,twig,band(.016,.26,canopy));
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  // Crisp English spring azure sky with soft silver-blue coastal horizon
  vec3 zenith = vec3(.041, .204, .456);
  vec3 horizon = vec3(.70, .80, .88);
  vec3 c = mix(horizon, zenith, pow(sat(y*2.7), .56));
  c += vec3(.40, .28, .14) * pow(s, 7.) * (1. - .5 * sat(y));

  // Wind across a low bank. Separate the shaded base and sunlit towers.
  vec2 q=vec2(atan(v.x*.877-v.z*.48,v.z*.877+v.x*.48),y)*vec2(4.2,7.9)+vec2(1.54,6.8);
  float phase=fract(uTime/3.);
  vec2 travel=vec2(.055,.005);
  float a=band(0.,1.,phase);
  vec2 w=q-phase*travel;
  float h=mix(fb(w),fb(w+travel),a);
  float mid=mix(fb(w*3.12),fb((w+travel)*3.12),a);
  float fine=mix(fb3(w*10.34),fb3((w+travel)*10.34),a);
  float vapor=h+.37*(mid-.5)+.264*(fine-.5)+.016*sin(17.*q.x-6.283185*phase+mid*9.);
  float base=.05+.024*n(q*2.);
  float cover=band(.445,.585,vapor-.22*band(.13,.34,y))*band(base-.031,base+.019,y);
  float light=band(-.01,.30,y-base+.12*(mid-.5)+.05*(fine-.5)+.51*(.59-vapor));
  vec3 cloud=mix(vec3(.69,.735,.85),vec3(3.1,2.86,2.49),light);
  c=mix(c,cloud,cover*(1.-band(11.,13.,abs(q.x-1.54))));
  return c;
}

bool acrossX;
// Traverse vertical meadow sections in world space, front to back.
// Each section carries fans of tapering leaves and occasional flowering stems.
void herbs(vec3 eye, vec3 ray, vec3 sun, float dist, inout vec3 color) {
 if(ray.y>.18)return;
 float phase=6.2831853*fract(uTime/3.);
 bool lateral=acrossX;
 vec2 d=lateral?ray.zx:ray.xz, o=lateral?eye.zx:eye.xz;
 if(abs(d.y)<.0001)return;
 float pitch=.059;
 float row=floor(o.y/pitch)+step(0.,d.y);
 vec4 acc=vec4(0);
 for(int j=0;j<188;j++,row+=sign(d.y)){
   float t=(row*pitch-o.y)/d.y;
   if(t>min(11.,dist)||acc.a>.994)break;
   vec2 q=o+d*t;
   float y=eye.y+ray.y*t;
   vec2 site=lateral?q.yx:q;
   float base=height(site);
   if(y-base>1.54||y-base<-.35)continue;


   float jitter=hash(vec2(row,3.));
   float spacing=.14+.067*hash(vec2(row,6.));
   float a=q.x/spacing+jitter;
   float aa=max(.0008,1.03*t/uResolution.y);
   for(int l=-2;l<=2;l++){
    vec2 id=vec2(floor(a)+float(l),row);
    vec2 seed=hash2(id);
    float dx=(a-id.x-.24-.52*seed.x)*spacing;
    if(abs(dx)>.301)continue;
    vec2 foot=vec2((id.x+.24+.52*seed.x-jitter)*spacing,row*pitch);
    float h=y-height(lateral?foot.yx:foot);
    if(h<-.004)continue;
    float patchiness=fb3(foot*.87);
    float wind=.043*sin(phase-foot.x*1.82-foot.y*.73)+.011*sin(phase*2.+foot.y*3.1-foot.x*3.7);
    float zone=n(foot*1.39+45.);
    float stand=band(.22,.76,n(foot*.67+1.36));
    float size=(.153+.23*seed.y)*(.62+.86*patchiness)*(.74+.55*stand);
    float flush=band(.34,.73,n(foot*1.19+8.37));
    float straw=band(.46,.79,n(foot*1.56));
    for(int k=0;k<13;k++){
     vec2 r=hash2(id+float(k)*32.61+4.);

     bool flower=k==0 && seed.y>.9-.33*flush && patchiness>.35 && stand>.21;
     float species=.83*zone+.17*r.x;
     bool violet=species<.37, gold=species>.60;
     float tall=flower?size*(violet?.95:1.07+.66*r.x):size*(k<8?.52+.67*r.y:.25+.36*r.y);
     float u=max(0.,h/tall);
     if(u>1.22||(!flower&&u>1.))continue;
     float bend=(r.x-.5)*(flower?.128:k<8?.245:min(.24,tall*1.75));
     float flex=flower?min(u,.988):u;
     float x=dx-(flower?0.:.024*sin(3.14*flex)*sin(32.*r.y+flex*3.))-(bend+wind*min(tall,.68)*2.05+.012)*flex*flex-.062*(r.x-.5);
     float width=flower?.0024:(k<8?.005:.008)*(1.1-u)*(.52+r.y);
     // The pixel footprint crosses a wider span of x on curled blade tips.
     float arg=32.*r.y+3.*flex;
     float curl=flower?0.:.024*(3.14*cos(3.14*flex)*sin(arg)+3.*sin(3.14*flex)*cos(arg));
     float slope=(curl+2.*flex*(bend+wind*min(tall,.68)*2.05+.012))/tall;
     float filterW=aa*sqrt(1.+slope*slope);
     float alpha=min(1.,width/filterW)*(1.-band(width-filterW,width+filterW,abs(x)))*(1.-band(.965,1.,u));
     vec3 c=mix(vec3(.022,.048,.012),vec3(.38,.46,.092),sat(u)*(.2+.88*hash(id+float(k)*23.4)));
     c=mix(c,vec3(.45,.297,.085)*(.25+.75*sat(u)),straw*band(.4,.91,r.y));
     float rib=(1.-smoothstep(.0,.32,abs(x)/max(width,.0001)))*band(.6,2.,width/filterW);
     c*=vec3(.84,.93,1.08)*(.26+.86*sat(u))*(.79+.34*r.y+.21*rib+.22*clamp(x/max(.004,width),-1.,1.));
     float rim=sq(sat(dot(ray,sun)));
     float transmission=.66+.50*sun.y+.22*sat(-sun.x)+.48*rim*sat(u);
     c*=mix(vec3(.83,.91,1.12),vec3(1.08,1.02,.83),sat(transmission-.28))*transmission;
     if(flower && u>.78){
      // The bloom attaches at the stem endpoint as a rigid tilted disc.
      float tip=dx-(bend+wind*min(tall,.68)*2.05+.012)*sq(.988)-.062*(r.x-.5);
      vec2 b=vec2(tip,(h-tall*.988)+(r.y-.5)*1.2*tip);
      float angle=atan(b.y,b.x+.00001);
      float yaw=r.y*9.+wind*3.;
      float foreshorten=(violet?.98:1.02)+r.y*1.42;
      float radial=length(b*vec2(1.,foreshorten));
      float count=violet?5.:gold?8.:floor(11.+6.*r.y);
      float scale=(.52+.77*r.x)*(violet?.72:gold?.85:1.);
      float radius=scale*(.02+.006*(1.-band(.001,.005,aa))*cos(count*angle+yaw+.5*sin(angle*4.))+.003*sin(3.*angle+seed.x*18.)+.0018*cos(7.*angle+seed.y*32.));
      float bloom=1.-band(radius-aa,radius+aa,radial);
      vec3 petals=violet?vec3(.45,.21,.78):!gold?vec3(1.48,1.38,1.17):vec3(1.65,.83,.04);
      float pleat=cos(count*angle+yaw+.5*sin(angle*4.))*(1.-band(.001,.005,aa));
      petals*= (.56+.34*r.y+13.*b.y-6.*b.x)*(.83+.17*pleat);
      petals*=(.72+.28*transmission);
      petals*=.63+.53*band(.005,.021,radial/scale);
      vec3 pollen=mix(vec3(.43,.13,.009),vec3(1.52,.72,.034),sat(.49+60.*(b.y-b.x)+.105*pleat+.46*(n(b*860.+seed*22.)-.5)*(1.-band(.0009,.002,aa))));
      c=mix(c,mix(pollen,petals,band(.004-aa,.006+aa,radial/scale)),bloom/max(.001,max(alpha,bloom)));
      alpha=max(alpha,bloom);
     }
     alpha*=1.-band(6.,11.,t);
     acc+=(1.-acc.a)*alpha*vec4(c,1.);
    }
   }
 }
 color=color*(1.-acc.a)+acc.rgb;
}
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

void main() {
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode == 1) {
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
  acrossX=abs(f.x)>abs(f.z);
  eye += uSlide * right;
  vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + .47 * (uv.x * right + uv.y * up));
  int light = uLightMode!=0 ? uLightMode : uLight;
  vec3 sun = normalize(light == 1 ? vec3(.32, .94, -.34)
                                   : light == 2 ? vec3(.82, .17, .42) : light==3 ? vec3(.2,.34,1.) : SUN);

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
                 max(UNIT * .0015, t * (i < (uReference ? 920 : 460) ? .00068 : .003)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1499)
      break;
  }

  vec3 sunCol = light == 1 ? vec3(1.55, 1.50, 1.38) : vec3(2.65,2.12,1.46);
  vec3 skyAmb = vec3(.229,.331,.506);
  vec3 bounceCol = vec3(.14, .17, .07);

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
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    float grain = fb(q / (UNIT * .027));
    float bumpScale = UNIT * .025;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .24 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .87 + .20 * grain + .11 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 39; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .36 + UNIT * .032);
    }
    float cShad = light == 1 ? 1. : cloudShadow(q, sun);
    float nd = max(dot(normal, sun), 0.);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) + bounceCol * (.5 - .5 * normal.y) +
                 sunCol * nd * vis * cShad;
    color = albedo * illum;
    // Skylight diffused through outer twigs, with local occlusion under the crown.
    float leaf=band(.1,.64,scrub(q));
    color+=leaf*albedo*(.13+.32*n(q*2.+p.y));

    // Soft English spring aerial perspective
    float haze = 1. - exp(-t / HAZE*(.68+.54*band(140.,410.,t)));
    vec3 fogCol = mix(vec3(.212,.371,.625), sky(vec3(v.x, .035, v.z), sun) * .85, .46);
    color = mix(color, fogCol, haze);

    if (uDebug == 0)
      herbs(eye,v,sun,t,color);

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  if (uDebug == 0)
    color = aces(color * 1.06);
  if(uLightMode==1) color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  fragColor = vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}
