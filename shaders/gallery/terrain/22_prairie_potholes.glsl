#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-22-prairie-potholes
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Spring prairie potholes: irregular glacial kettle sloughs, dense emergent sedge/cattail margins,
// sky-reflecting meltwater ponds, and undulating Northern Plains till knolls.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform float uTime;
uniform int uCamMode,uLightMode;
float phase;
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

const float UNIT = 6.0, FAR = 1100.0, SLOPE = 2.1, HAZE = 490.0;
const vec3 EYE=vec3(1,3.18,-6), LOOK=vec3(0,.32,14);
const vec3 CLOSE=vec3(-.55,1.64,-4), CLOOK=vec3(2.5,.08,7);
const vec3 REVERSE=vec3(17,10,47),RLOOK=vec3(-6,0,7);
const vec3 SUN=vec3(-.255,.158,1.);
// Melt-out hollows in a rolling till sheet
float hollow(vec2 p, vec2 center, vec2 radii,float shear){
 vec2 d=p-center;
 d.x+=shear*d.y;
 d/=radii;
 return exp(-dot(d,d));
}
float bed(vec2 p){
 vec2 q=p+4.*(vec2(fb3(.13*p),fb3(.11*p+11.))-.5);
 float bowl=4.3*hollow(q,vec2(4,11),vec2(14,17),-.22)
   +2.4*hollow(q,vec2(-9,17),vec2(8,6),.58)
   +3.8*hollow(q,vec2(-17,43),vec2(19,10),-.45)
   +4.8*hollow(q,vec2(22,61),vec2(15,14),.6);
 float drift=fb3(R*p*.021+2.);
 float relief=2.1+4.2*drift+1.3*(fb3(p*.067)-.5);
 relief+=band(38.,130.,length(p))*(26.*(fb3(p*.008+7.)-.36)+4.*(drift-.5));
 // Low spill saddle and a smaller melt-out pocket on its far side.
 relief-=2.65*hollow(q,vec2(-1,35),vec2(14,7),.42)
        +1.5*hollow(q,vec2(-3,25),vec2(7,8),-.33)
        +1.36*hollow(q,vec2(8,6),vec2(4,6),.7);
 relief+=1.94*hollow(q,vec2(-5,13),vec2(5,2.2),.3)
        +1.78*hollow(q,vec2(6,11),vec2(2.5,6),-.61);
 return relief+2.35*hollow(q,vec2(9,18),vec2(3.9,9),-.65)+1.47*hollow(q,vec2(-4,3),vec2(4,8),.65)-bowl+.23*(fb(p*.84)-.5);
}
float height(vec2 p) { return max(2.4, bed(p)); }

vec3 material(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float h = bed(q) - 2.4;
  float patchiness=fb3(q*.44+5.);
  float tufts=fb3(q*2.7);
  float leaf=.5+(n(q*vec2(16.,9.))-.5)*(1.-band(.018,.08,px));
  float wet=h+.65*(patchiness-.5)+.3*(tufts-.5);
  float live=band(.19,.69,fb3(q*.108)+.3*(patchiness-.5)-.16*N.x-.125*h);
  float marsh=1.-band(.15,.64,wet);
  vec3 dry=mix(vec3(.19,.104,.039),vec3(.48,.335,.15),patchiness);
  vec3 upland=mix(dry,vec3(.13,.211,.049),live);
  vec3 rush=mix(vec3(.075,.093,.027),vec3(.30,.202,.079),band(.32,.68,patchiness));
  vec3 grass=mix(upland,rush,marsh);
  return mix(vec3(.045,.033,.025),grass,band(-.01,.14,h))*(.42+.72*tufts+.46*leaf);
}

// Wind advects two overlapping cloud exposures, faded at the wrap.
float vapor(vec2 p,float z){
 vec2 q=vec2(p.x+.38*p.y,p.y*1.59)*1.43+vec2(1.1,5.3)+.38*vec2(n(p*3.),n(p*4.+1.));
 float deck=.65*n(q*.51)+.35*n(q*1.34+z*.05);
 float billow=.84*fb(q*3.+vec2(.65,-.27)*z)+.16*fb3(q*10.+vec2(1.4,-.45)*z);
 return sat((deck+.77*(billow-.5)-.53-.26*z*z)*9.);
}
vec3 atmosphere(vec3 v,vec3 sun,bool reflection){
 float y=max(v.y,.001), s=sat(dot(v,sun));
 vec3 air=mix(vec3(1.32,.86,.63),vec3(.044,.165,.39),band(.01,.46,y));
 air+=vec3(1.1,.54,.27)*pow(s,11.)+vec3(4.,1.92,.54)*pow(s,95.)+(reflection?vec3(8.,5.,2.)*pow(s,3700.):vec3(45.,30.,15.)*band(.99996,.99998,s));
 if(reflection){
   float deck=fb(vec2(v.x*2.,v.y*5.)+vec2(2.,3.));
   vec3 shadow=mix(vec3(.075,.134,.223),vec3(.85,.58,.38),deck);
   return mix(air,shadow,band(.155,.40,y)*(.93-.41*deck));
 }
 if(y<.022)return air;
 vec3 sum=vec3(0);float tr=1.;
 for(int i=0;i<32;i++){
   float z=float(i)/31.;
   vec2 p=v.xz/(y+.045)*(1.+z*.05);
   float a=phase/6.2831853;
   vec2 wind=vec2(.029,.004);
   p+=vec2(.003*cos(phase+z*3.),.001*sin(phase));
   float d=mix(vapor(p-a*wind,z),vapor(p+(1.-a)*wind,z),band(0.,1.,a));
   float sh=vapor(p+sun.xz*.065,z+.15);
   float light=sat(.19+z+.58*(d-sh));
   vec3 cloud=mix(vec3(.105,.104,.167),vec3(2.7,1.52,.76),light*light);
   float op=d*.185;
   sum+=tr*op*cloud; tr*=1.-op;
   if(tr<.02)break;
 }
 return mix(air,air*tr+sum,band(.065,.23,y));
}

vec3 sky(vec3 v,vec3 s){return atmosphere(v,s,false);}

// Intersect rooted fans on jittered rows. Include adjacent cells for leaning tips.
void herbs(vec3 eye,vec3 ray,vec3 sun,vec3 direct,vec3 ambient,
           float dist,float visibility,float nearClip,float farClip,inout vec3 color){
 if(length(ray.xz)<.001)return;
 if(dist>100.){
   if((eye.y>5.4 && ray.y>-.048) || nearClip>12. || (eye.y>6.2 && ray.y>=0.) || ray.y>.18)return;
   dist=12.;
 }
 bool swapAxis=abs(ray.x)>abs(ray.z);
 vec2 d=swapAxis?ray.zx:ray.xz, o=swapAxis?eye.zx:eye.xz;
 vec2 side=normalize(vec2(ray.z,-ray.x));
 float pitch=.172;
 float start=max(.01,dist-12.);
 float row=floor(o.y/pitch);
 vec3 sum=vec3(0); float through=1.;
 for(int j=0;j<148;j++,row+=sign(d.y)){
   if(j==74)row=floor((o.y+start*d.y)/pitch);
   float at=((row+.5)*pitch-o.y)/d.y;
   if(j<74 && row==floor((o.y+start*d.y)/pitch)) {j=73;continue;}
   if(j>=74 && at<start-.18)continue;
   if(at>dist+.42 || through<.015)break;
   float cell=floor((o.x+at*d.x)/pitch);
   for(int k=-2;k<=2;k++){
     vec2 id=vec2(cell+float(k),row);
     if(swapAxis)id=id.yx;
     vec2 root=pitch*(id+.06+.88*hash2(id+5.));
     float t=dot(root-eye.xz,ray.xz)/dot(ray.xz,ray.xz);
     if(t>min(dist+.015,farClip) || t<nearClip)continue;
     float x=dot(root-eye.xz,side);
     if(abs(x)>.352)continue;
     float base=bed(root),h=base-2.4;
     if(h<-.39)continue;
     float seed=hash(id+7.);
     float colony=.74*fb3(root*.76)+.26*n(root*.29+18.);
     float pool=fb3(R*root*vec2(.29,.66)+3.);
     float reed=(1.-band(.08,.48,abs(h+.065)))*band(.27,.67,colony+.53*(pool-.5));
     float injury=band(.49,.78,n(root*1.57+7.)+.33*(seed-.5));
     if(h<-.06 && reed<.26+seed*.31)continue;
     float stand=n(root*.49+32.);
     float lodged=band(.46,.83,stand+.21*(seed-.5));
     float tall=(1.-lodged*(.26+.37*seed))*(.27+.42*colony+1.27*reed)*(.63+.6*seed)*(1.-.34*injury);
     float y=eye.y+t*ray.y-base+.028;
     if(y<0. || y>1.12*tall)continue;
     float exposure=mix(.34+.66*band(.31,.61,fb3(root*.032+7.)),visibility,band(8.,16.,t));
     float gust=.068*sin(phase-root.x*.84-root.y*.27)+.026*sin(phase*2.+seed*2.-root.x);
     float aa=max(.001,t*.86/uResolution.y);
     // Fade the foot into soil and thin out the low sward below water.
     float foot=band(-.002,.034,y)*band(-.34,-.025,h+.17*reed);
     float understorey=1.-band(6.,15.,t);
     float willowShade=hollow(root,vec2(8.3,11.7),vec2(2.3,4.3),.27);
     float shade=(1.-.49*willowShade)*(.215+.785*band(.0,.92,y/tall))*(.65+.4*pool+.21*seed);
     vec3 leaf=mix(vec3(.062,.162,.031),vec3(.43,.247,.081),band(.41,.78,seed*.41+.34*colony+.14*reed+.21*injury));
     for(int l=0;l<23;l++){
       if(l>=15 && understorey==0.)break;
       vec2 a=hash2(id+float(l)*11.3);
       bool spike=l==0 && reed>.57 && hash(id+21.)>.71+.22*lodged+.13*injury && seed>.31;
       float u=y/(tall*(spike?.73+.38*a.y:l>=15?.16+.29*a.y:.36+.60*a.y));
       if(u>1.)continue;
       float curl=hash(id*2.4+float(l));
       float bend=(a.x-.5)*(spike?.29:.27+.23*curl);
       float damage=injury*band(.51,.83,curl);
       float offset=x+bend*(.18+u*u*(.48+.49*a.y))+(.087*(pool-.5)+.098*damage)*u+(.017+.059*lodged+gust*(.59+.24*reed))*tall*u*u*side.x;
       float width=(.005+.008*a.y)*(1.-.94*u);
       width*=.72+.39*abs(cos(a.x*7.+u*(1.+a.y*3.)));
       if(!spike)offset+=(.047*sin((3.3+curl*2.)*u+a.x*5.)*(1.-.71*reed)+.052*damage*band(.57,.69,u))*u;
       float fray=spike?mix(n(vec2(153.*u+seed*83.,offset*289.+seed*64.)),.5,band(.002,.007,aa)):.5;
       float head=spike?band(.70+.10*a.x,.74+.10*a.x,u)*(1.-band(.937,.972,u)):0.;
       if(spike)width=.004+.014*head*(.55+.49*seed+.16*fray);
       float slope=abs(2.*bend*u+.18*curl)/max(.05,tall*(l>=15?.27:.61));
       float filterWidth=aa*sqrt(1.+slope*slope);
       float cover=(1.-band(max(0.,width-filterWidth),width+filterWidth,abs(offset)))*min(1.,1.55*width/filterWidth);
       cover*=(1.-band(36.,96.,t))*foot*(l>=15?understorey:1.);
       float crease=offset/max(.0001,width);
       float light=.25+.46*a.x+.23*curl+.19*clamp(crease,-1.,1.)*a.y;
       light+=.15*exp(-crease*crease*24.)*max(0.,1.-aa/width);
       vec3 tint=mix(leaf*(.44+.78*a.y)*(.75+.49*stand),vec3(.113,.043,.015)*(.31+.46*fray+.54*band(.003,.016,abs(offset))),head);
       if(!spike)tint=mix(tint,vec3(.41,.295,.126),.39*band(.68,1.,u+.24*lodged));
       vec3 blade=shade*tint*(ambient+direct*light*(.34+.66*exposure));
       float distant=band(22.,76.,t);
       blade=mix(blade,vec3(.355,.291,.232),.39*distant);
       sum+=through*cover*mix(blade,color,distant*.74);
       through*=1.-cover;
     }
   }
 }
 color=sum+color*through;
}

// Sparse basket willows on the sheltered point. Project woody axes and
// successive whorls of budding branchlets at their actual rooting depth.
float limb(vec2 p,vec2 axis,float radius,float aa){
 float t=sat(dot(p,axis)/dot(axis,axis));
 float r=radius*(1.-.72*t);
 return (1.-band(r-aa,r+aa,length(p-axis*t)))*min(1.,r/aa);
}
void copse(vec3 eye,vec3 ray,float limit,bool mirror,inout vec3 c){
 if(length(ray.xz)<.01)return;
 vec2 side=normalize(vec2(ray.z,-ray.x));
 for(int i=0;i<4;i++){
  vec2 root=i==0?vec2(6.,13.):i==1?vec2(7.,14.):i==2?vec2(9.,15.):vec2(10.,15.);
  float t=dot(root-eye.xz,ray.xz)/dot(ray.xz,ray.xz);
  if(t<.1 || t>limit)continue;
  float x=dot(eye.xz-root,side);
  if(abs(x)>4.)continue;
  float scale=i==1?.86:i==0?.42:i==2?.59:.36;
  vec2 q=vec2(x,eye.y+ray.y*t-bed(root))/scale;
  if(q.y<-.1||q.y>5.8||abs(q.x)>3.)continue;
  float aa=max(.002,t/uResolution.y/scale)*(mirror?2.:.86);
  float wood=0.,leaf=0.;
  float grain=mirror?.46:fb((q-vec2(.028*sin(phase+root.x)*band(.8,3.,q.y),0.))*vec2(9.,6.)+float(i));
  for(int j=0;j<8;j++){
   vec2 id=vec2(i,j);
   vec2 a=hash2(id+3.);
   vec2 trunk=vec2((a.x-.46)*1.43,1.14+a.y*1.51);
   wood=max(wood,limb(q,trunk,.069,aa));
   for(int k=0;k<6;k++){
    vec2 b=hash2(id+float(k)*17.+5.);
    vec2 joint=trunk*(.51+.091*float(k));
    vec2 branch=vec2((b.x-.5)*1.73+.56*trunk.x,.6+1.24*b.y);
    wood=max(wood,limb(q-joint,branch,.027,aa));
    vec2 tip=q-joint-branch;
    vec2 fork=vec2(.36*(a.y-.54)+.24*branch.x,.44*b.y+.18);
    wood=max(wood,limb(tip+branch*.23,fork,.014,aa));
    wood=max(wood,limb(tip+branch*.46,vec2(-fork.x,fork.y*.89),.012,aa));
    tip.x-=.29*tip.y+.041*sin(phase+root.x)*b.x;
    float tuft=length(tip*vec2(1.6,1.1))-.42*b.x;
    leaf=max(leaf,band(.14,.66,grain*1.48-1.16*tuft-.18));
   }
  }
  float opacity=max(wood,leaf)*(mirror?.8:1.);
  vec3 bark=vec3(.035,.021,.014);
  vec3 green=mix(vec3(.043,.047,.021),vec3(.29,.214,.058),band(.37,.84,grain+.036*q.y-.035*q.x));
  c=mix(c,mix(bark,green,leaf*(1.-.63*wood))+.022,opacity);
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

void main() {
  phase=6.2831853*fract(uTime/3.);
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
  vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(uLight == 1 || uLightMode==1 ? vec3(.32, .94, -.34)
                                   : uLight == 2 || uLightMode==2 ? vec3(.82, .17, .42) : uLightMode==3 ? vec3(-.3,.23,1) : SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 90.0;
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

  vec3 sunCol = uLight == 1 || uLightMode==1 ? vec3(1.55, 1.50, 1.38) : vec3(3.7, 2.03, .94);
  vec3 skyAmb = vec3(.23, .34, .50);
  vec3 bounceCol = vec3(.14, .16, .06);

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
        fade * .22 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .87 + .20 * grain + .11 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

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
    float nd = max(dot(normal, sun), 0.);
    vis*=.34+.66*band(.31,.61,fb3(q*.032+7.));
    vec3 illum = skyAmb * (.45 + .55 * normal.y) + bounceCol * (.5 - .5 * normal.y) + sunCol * nd * vis;
    color = albedo * illum * mix(.28,1.,band(4.,24.,t));

    // Mirror-like spring melt potholes with wind-sheltered capillary ripples & peat-tannin depth
    float depth = 2.4 - bed(q);
    if (depth > 0.) {
      float windFade = band(.04, .45, depth) * (1. - band(60., 350., t));
      float shelter=fb3(q*vec2(.17,.42)+.15*R*q);
      float fetch=windFade*(.08+.78*band(.29,.72,shelter));
      vec2 w=R*q+vec2(.41*n(.81*q),.32*n(.95*q+6.));
      float smear=footprint/max(.10,-v.y);
      vec2 wave=vec2(0);
      for(int i=0;i<7;i++){
        float j=float(i);
        vec2 block=w*vec2(1.7,1.22)+j*13.;
        vec2 direction=vec2(6.+3.7*j,2.*sin(2.4*j)-2.);
        float carrier=dot(w,direction)+4.6*n(block)-phase*(3.+j);
        float tilt=.61*sin(carrier)+.39*sin(1.27*(dot(w,direction)+4.6*n(block))-phase*(4.+j)+4.3*n(block*2.1));
        wave+=tilt*normalize(vec2(direction.x*cos(.173*j)-direction.y*sin(.173*j),direction.y*cos(.173*j)+direction.x*sin(.173*j)))*(.08+.91*band(.22,.8,n(block*.58+11.)))
                *(1.-band(.05,.34,smear*(.62+.24*j)));
        w=mat2(.985,-.172,.172,.985)*w;
      }
      wave=transpose(R)*wave;
      vec3 wn=normalize(vec3(.026*wave.x*fetch,1.,.03*wave.y*fetch));
      vec3 reflDir=reflect(v,wn);
      vec3 env=atmosphere(reflDir,sun,true);
      float blocked=0.;
      float reachR=.12;
      for(int j=0;j<28;j++){
        vec3 r=p+reflDir*reachR;
        float soil=bed(r.xz);
        float edge=(1.-band(.04,.43,abs(soil-2.36)))*band(.36,.68,.74*fb3(r.xz*.76)+.26*n(r.xz*.29+18.));
        float freeboard=r.y-soil-(.14+.58*edge)*(.69+.56*n(r.xz*2.5))*band(2.18,2.42,soil);
        blocked=max(blocked,1.-band(-.18,.26+.05*reachR,freeboard));
        if(blocked>.99 || reachR>80.) break;
        reachR+=max(.12+.075*reachR,freeboard*.8);
      }
      env=mix(env,vec3(.118,.083,.054)*(.24+1.3*fb3(q*vec2(3.,.56))),blocked);
      copse(p,reflDir,80.,true,env);
      float align=sat(dot(reflDir,sun));
      float glint=(1.-blocked)*(pow(align,290.)*1.2+pow(align,9700.)*4.8);
      float path = depth / max(.62, -refract(v, wn, .75).y);
      vec3 trans = exp(-path * vec3(2.2, 1.5, 1.35));
      vec3 bedCol = mix(vec3(.008, .041, .057), vec3(.084, .069, .026), trans);
      float fres = .024 + .90 * pow(1. - sat(dot(-v, wn)), 5.);
      vec3 waterCol = mix(bedCol * (skyAmb + sunCol * .45 * vis), env, fres*.74) + sunCol * glint * .35;
      color = mix(color, waterCol, band(0., .10, depth));
    }

    float haze = 1. - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(.43, .50, .69), sky(vec3(v.x, .03, v.z), sun) * .88, .62);
    color = mix(color, fogCol, haze);

    if(uDebug==0){
      // Sort the sward around the willow stand, including its near slope.
      vec2 delta=vec2(7.5,14.)-eye.xz;
      float plane=dot(delta,v.xz)/max(.0001,dot(v.xz,v.xz));
      if(plane>0. && plane<t+4. && length(delta-v.xz*plane)<6.){
        herbs(eye,v,sun,sunCol,skyAmb,t,vis,plane,FAR,color);
        copse(eye,v,t,false,color);
        herbs(eye,v,sun,sunCol,skyAmb,min(t,plane),vis,.01,plane,color);
      }else herbs(eye,v,sun,sunCol,skyAmb,t,vis,.01,FAR,color);
    }
    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  if (!hit && uDebug==0){
    copse(eye,v,FAR,false,color);
    herbs(eye,v,sun,sunCol,skyAmb,FAR,1.,.01,12.,color);
  }
  if (uDebug == 0)
    color = aces(color * 1.06);
  if(uLightMode==1) color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  fragColor = vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}
